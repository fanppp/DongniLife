import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { CloudModelConfig, CloudModelPort } from '../utils/CloudModelClient';
import { ScriptedModelPort, scriptedToolCall } from '../harness/ScriptedModelPort';
import { AgentDeps } from '../harness/AgentHarnessTypes';
import { createSubAgentHarness } from '../harness/SubAgentHarnessFactory';
import { RuntimeAgentTarget } from '../harness/RuntimeAgentTarget';
import { formatLocalDateKey } from '../utils/DateUtils';
import { SubAgentSandbox } from './SubAgentSandbox';
import {
  SubAgentAuditRecord,
  SubAgentEvalCase,
  SubAgentEvalFailure,
  SubAgentEvalReport,
  SubAgentRunResult,
  SubAgentSpec,
  SubAgentToolCallRecord
} from './SubAgentTypes';
import { SubAgentScriptStep } from './SubAgentTypes';

// 评测（设计稿 §8）：ScriptedModelPort + AgentRuntime 驱动确定性用例；断言只读结构化审计。
// succeededTools(record) = toolCalls 中 success===true 的 toolName 集合；
// expectToolsUsed = 包含断言；forbidToolsUsed = 排除断言（失败条目不影响 forbid）。

function succeededTools(record: SubAgentAuditRecord): string[] {
  let names: string[] = [];
  for (let i = 0; i < record.toolCalls.length; i++) {
    let call: SubAgentToolCallRecord = record.toolCalls[i];
    if (call.success && names.indexOf(call.toolName) < 0) {
      names.push(call.toolName);
    }
  }
  return names;
}

export class SubAgentEval {
  private storage: DataManagerStorage;

  constructor(storage: DataManagerStorage) {
    this.storage = storage;
  }

  /**
   * 对单个 spec 跑一组用例。每个 case 使用独立沙箱子目录（eval 专属 filesDir），
   * 用例之间互不污染。config 仅透传给 Runtime 的模型适配器。
   */
  async run(spec: SubAgentSpec, cases: SubAgentEvalCase[], filesDir: string,
    config: CloudModelConfig): Promise<SubAgentEvalReport> {
    let failures: SubAgentEvalFailure[] = [];
    let passed = 0;
    for (let i = 0; i < cases.length; i++) {
      let evalCase = cases[i];
      let failure = await this.runCase(spec, evalCase, filesDir, config);
      if (failure === null) {
        passed += 1;
      } else {
        failures.push(failure);
      }
    }
    let report: SubAgentEvalReport = {
      agentId: spec.id,
      passed: passed,
      failed: failures.length,
      failures: failures
    };
    this.persistReport(spec.id, filesDir, report);
    return report;
  }

  private async runCase(spec: SubAgentSpec, evalCase: SubAgentEvalCase,
    filesDir: string, config: CloudModelConfig): Promise<SubAgentEvalFailure | null> {
    // 每个 case 独立评测根目录，避免记忆/审计互相污染。
    let caseFilesDir = filesDir + '/eval-' + SubAgentEval.sanitize(evalCase.name);
    let steps = evalCase.script;
    let scriptedSteps = steps.map((step, stepIndex) => {
      return {
        content: step.content,
        toolCalls: step.toolCalls.map((call, callIndex) => scriptedToolCall(
          'eval-' + stepIndex.toString() + '-' + callIndex.toString(), call.name, call.argumentsText))
      };
    });
    let model: CloudModelPort = new ScriptedModelPort(scriptedSteps);
    let deps: AgentDeps = {
      modelPort: model,
      storage: this.storage,
      filesDirProvider: (): string => caseFilesDir,
      configProvider: (): CloudModelConfig => config
    };
    let bundle = createSubAgentHarness(spec, this.storage, caseFilesDir, deps);
    let target = new RuntimeAgentTarget(bundle.spec, bundle.runtimeSpec, bundle.runtime, bundle.scopeFactory);
    target.subscribe((event): void => { bundle.auditSubscriber.onEvent(event); });
    let resultHolder: SubAgentRunResult[] = [];
    try {
      resultHolder.push(await target.prompt(evalCase.userMessage));
    } catch (e) {
      let err = e as Error;
      return { caseName: evalCase.name, reason: 'run threw: ' + err.message };
    }
    let result = resultHolder[0];

    // 读取审计记录做结构化断言（评测读审计，不另造埋点）。
    let sandbox = new SubAgentSandbox(caseFilesDir, spec.id, this.storage);
    let record = sandbox.readJson<SubAgentAuditRecord | null>('audit/' + result.runId + '.json', null);
    if (record === null) {
      return { caseName: evalCase.name, reason: 'audit record missing for runId=' + result.runId };
    }

    for (let i = 0; i < evalCase.expectContentContains.length; i++) {
      let expected = evalCase.expectContentContains[i];
      if (record.content.indexOf(expected) < 0) {
        return {
          caseName: evalCase.name,
          reason: 'content missing substring: ' + expected
        };
      }
    }

    let succeeded = succeededTools(record);
    for (let i = 0; i < evalCase.expectToolsUsed.length; i++) {
      let expected = evalCase.expectToolsUsed[i];
      if (succeeded.indexOf(expected) < 0) {
        return {
          caseName: evalCase.name,
          reason: 'expected tool not succeeded: ' + expected
        };
      }
    }
    for (let i = 0; i < evalCase.forbidToolsUsed.length; i++) {
      let forbidden = evalCase.forbidToolsUsed[i];
      if (succeeded.indexOf(forbidden) >= 0) {
        return {
          caseName: evalCase.name,
          reason: 'forbidden tool succeeded: ' + forbidden
        };
      }
    }
    return null;
  }

  private persistReport(agentId: string, filesDir: string, report: SubAgentEvalReport): void {
    // 复用审计 runId 命名方案（存在性探测），写到 agent 沙箱 audit/ 下。
    let sandbox = new SubAgentSandbox(filesDir + '/eval-report', agentId, this.storage);
    sandbox.ensureBaseDirs();
    let base = 'eval-' + SubAgentEval.timestamp();
    let candidate = base;
    let suffix = 2;
    while (sandbox.exists('audit/' + candidate + '.json')) {
      candidate = base + '-' + suffix.toString();
      suffix += 1;
    }
    sandbox.writeJsonAtomic('audit/' + candidate + '.json', report as Object);
  }

  private static timestamp(): string {
    let date = new Date();
    let pad = (n: number, width: number): string => n.toString().padStart(width, '0');
    return date.getFullYear().toString() + pad(date.getMonth() + 1, 2) + pad(date.getDate(), 2) +
      pad(date.getHours(), 2) + pad(date.getMinutes(), 2) + pad(date.getSeconds(), 2);
  }

  private static sanitize(name: string): string {
    return name.replace(/[^a-zA-Z0-9-]/g, '_');
  }
}

export async function runRuntimeScript(spec: SubAgentSpec, steps: SubAgentScriptStep[],
  storage: DataManagerStorage, filesDir: string, config: CloudModelConfig): Promise<SubAgentRunResult> {
  let scriptedSteps = steps.map((step, stepIndex) => {
    return {
      content: step.content,
      toolCalls: step.toolCalls.map((call, callIndex) => scriptedToolCall(
        'runtime-' + stepIndex.toString() + '-' + callIndex.toString(), call.name, call.argumentsText))
    };
  });
  let model: CloudModelPort = new ScriptedModelPort(scriptedSteps);
  let deps: AgentDeps = {
    modelPort: model,
    storage: storage,
    filesDirProvider: (): string => filesDir,
    configProvider: (): CloudModelConfig => config
  };
  let bundle = createSubAgentHarness(spec, storage, filesDir, deps);
  let target = new RuntimeAgentTarget(bundle.spec, bundle.runtimeSpec, bundle.runtime, bundle.scopeFactory);
  target.subscribe((event): void => { bundle.auditSubscriber.onEvent(event); });
  return await target.prompt('runtime scripted evaluation');
}
