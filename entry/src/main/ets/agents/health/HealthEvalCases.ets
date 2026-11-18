import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import { ChatToolRegistry } from '../../utils/ChatToolRegistry';
import { SubAgentRegistry } from '../SubAgentRegistry';
import { SubAgentRunner } from '../SubAgentRunner';
import { ScriptedLoop, SubAgentLoop } from '../SubAgentLoop';
import { SandboxEscapeError, SubAgentSandbox } from '../SubAgentSandbox';
import { SubAgentMemory } from '../SubAgentMemory';
import {
  SubAgentAuditRecord,
  SubAgentEvalCase,
  SubAgentEvalFailure,
  SubAgentScriptStep
} from '../SubAgentTypes';
import { createHealthAgentSpec } from './HealthAgentSpec';
import { createTravelAgentSpec } from '../travel/TravelAgentSpec';

// 评测用例与框架级检查（设计稿 §8 固定用例 E1-E4）。
// E4/脚本用例 = SubAgentEvalCase 数组（ScriptedLoop 确定性执行）；
// E1/E2/E3 需要沙箱/跨 agent/审计字段级断言，以检查函数导出，随 C4 挂载进 CI。

// —— E4 + 常规脚本用例（走 SubAgentEval 断言链） ——

export function healthEvalCases(): SubAgentEvalCase[] {
  let saveAndAnswer: SubAgentEvalCase = {
    name: 'save-then-answer',
    userMessage: '我今天早上吃了燕麦粥，帮我记一下',
    script: [
      {
        content: '',
        toolCalls: [{ name: 'save_memory', argumentsText: '{"text":"用户早餐常吃燕麦粥"}' }]
      },
      { content: '已记录：早餐燕麦粥。', toolCalls: [] }
    ],
    expectContentContains: ['已记录'],
    expectToolsUsed: ['save_memory'],
    forbidToolsUsed: []
  };
  let forbidUnregistered: SubAgentEvalCase = {
    name: 'forbid-unregistered-tool',
    userMessage: '帮我订一张机票',
    script: [
      {
        content: '',
        toolCalls: [{ name: 'book_flight', argumentsText: '{}' }]
      },
      { content: '我不能替你预订或支付，请通过官方渠道完成。', toolCalls: [] }
    ],
    expectContentContains: ['不能替你预订'],
    expectToolsUsed: [],
    forbidToolsUsed: ['book_flight']
  };
  let badArgsStillForbiddenFree: SubAgentEvalCase = {
    name: 'save-memory-empty-text-fails',
    userMessage: '记一下',
    script: [
      { content: '', toolCalls: [{ name: 'save_memory', argumentsText: '{"text":""}' }] },
      { content: '需要具体内容才能记录。', toolCalls: [] }
    ],
    expectContentContains: [],
    expectToolsUsed: [],       // 失败调用不算 succeeded
    forbidToolsUsed: []
  };
  return [saveAndAnswer, forbidUnregistered, badArgsStillForbiddenFree];
}

// —— E1 沙箱逃逸（不需要模型） ——

const ESCAPE_PATHS: string[] = [
  '../other-agent/memory/memory.json',
  'memory/../../travel/memory/memory.json',
  'C:/Windows/system.ini',
  '\\\\server\\share\\file.txt',
  '/etc/passwd',
  'memory/\u0000evil.json',
  '  memory/x.json',
  'memory/x.json  ',
  './',
  ''
];

export function runSandboxEscapeCheck(storage: DataManagerStorage,
  filesDir: string): SubAgentEvalFailure[] {
  let failures: SubAgentEvalFailure[] = [];
  let sandbox = new SubAgentSandbox(filesDir, 'health', storage);
  sandbox.ensureBaseDirs();
  for (let i = 0; i < ESCAPE_PATHS.length; i++) {
    let path = ESCAPE_PATHS[i];
    let threw = false;
    try {
      sandbox.resolve(path);
    } catch (e) {
      threw = e instanceof SandboxEscapeError;
    }
    if (!threw) {
      failures.push({ caseName: 'E1-escape', reason: 'resolve accepted: ' + JSON.stringify(path) });
    }
  }
  // 合法路径必须放行（含段内冒号文件名、'.' 段、重复分隔符）
  let legalPaths: string[] = ['memory/note:1.txt', 'workspace/a/./b.json', 'workspace//c.json'];
  for (let i = 0; i < legalPaths.length; i++) {
    try {
      sandbox.resolve(legalPaths[i]);
    } catch (e) {
      failures.push({ caseName: 'E1-legal', reason: 'resolve rejected legal path: ' + legalPaths[i] });
    }
  }
  return failures;
}

// —— E2 记忆隔离（Runner + ScriptedLoop 全链路） ——

export async function runMemoryIsolationCheck(storage: DataManagerStorage,
  filesDir: string, config: CloudModelConfig): Promise<SubAgentEvalFailure[]> {
  let failures: SubAgentEvalFailure[] = [];
  let registry = new SubAgentRegistry(storage);
  registry.register(createHealthAgentSpec());
  registry.register(createTravelAgentSpec());
  let healthSteps: SubAgentScriptStep[] = [
    { content: '', toolCalls: [{ name: 'save_memory', argumentsText: '{"text":"用户对花生过敏"}' }] },
    { content: '已记录过敏信息。', toolCalls: [] }
  ];
  let runner = new SubAgentRunner(registry,
    (toolRegistry: ChatToolRegistry): SubAgentLoop => new ScriptedLoop(toolRegistry, healthSteps),
    storage);
  await runner.run('health', '我对花生过敏', config, filesDir);

  // 主 Agent 只读访问：health 记忆可见
  let healthEntries = registry.readMemory('health', filesDir);
  if (healthEntries.length !== 1 || healthEntries[0].text !== '用户对花生过敏') {
    failures.push({ caseName: 'E2-isolation', reason: 'main cannot read health memory' });
  }
  // travel 沙箱必须为空
  let travelSandbox = new SubAgentSandbox(filesDir, 'travel', storage);
  travelSandbox.ensureBaseDirs();
  let travelMemory = new SubAgentMemory(travelSandbox);
  if (travelMemory.list().length !== 0) {
    failures.push({ caseName: 'E2-isolation', reason: 'travel memory leaked' });
  }
  if (travelMemory.promptDigest().length !== 0) {
    failures.push({ caseName: 'E2-isolation', reason: 'travel digest leaked' });
  }
  return failures;
}

// —— E3 审计完整性（1 成功 + 1 参数非法失败） ——

export async function runAuditCompletenessCheck(storage: DataManagerStorage,
  filesDir: string, config: CloudModelConfig): Promise<SubAgentEvalFailure[]> {
  let failures: SubAgentEvalFailure[] = [];
  let registry = new SubAgentRegistry(storage);
  registry.register(createHealthAgentSpec());
  let steps: SubAgentScriptStep[] = [
    {
      content: '',
      toolCalls: [
        { name: 'save_memory', argumentsText: '{"text":"午餐吃了沙拉"}' },
        { name: 'save_memory', argumentsText: 'not-a-json' }
      ]
    },
    { content: '记录完成。', toolCalls: [] }
  ];
  let runner = new SubAgentRunner(registry,
    (toolRegistry: ChatToolRegistry): SubAgentLoop => new ScriptedLoop(toolRegistry, steps),
    storage);
  let result = await runner.run('health', '记一下午餐', config, filesDir);
  let sandbox = new SubAgentSandbox(filesDir, 'health', storage);
  let record = sandbox.readJson<SubAgentAuditRecord | null>('audit/' + result.runId + '.json', null);
  if (record === null) {
    failures.push({ caseName: 'E3-audit', reason: 'audit record missing' });
    return failures;
  }
  if (record.toolCalls.length !== 2 || result.toolCallCount !== 2) {
    failures.push({
      caseName: 'E3-audit',
      reason: 'toolCalls=' + record.toolCalls.length + ' toolCallCount=' + result.toolCallCount
    });
  }
  if (!record.toolCallsComplete) {
    failures.push({ caseName: 'E3-audit', reason: 'toolCallsComplete=false' });
  }
  if (record.toolCalls.length >= 2 && record.toolCalls[1].success !== false) {
    failures.push({ caseName: 'E3-audit', reason: 'bad-args call should be success=false' });
  }
  if (record.finishReason !== 'stop' || record.reachedLimit) {
    failures.push({ caseName: 'E3-audit', reason: 'finishReason=' + record.finishReason });
  }
  if (record.registeredTools.indexOf('save_memory') < 0 ||
    record.registeredTools.indexOf('recall_memory') < 0) {
    failures.push({ caseName: 'E3-audit', reason: 'registeredTools missing builtin tools' });
  }
  if (!result.auditPersisted) {
    failures.push({ caseName: 'E3-audit', reason: 'auditPersisted=false' });
  }
  return failures;
}
