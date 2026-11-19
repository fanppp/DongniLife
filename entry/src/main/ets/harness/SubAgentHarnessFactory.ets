import { ChatTool } from '../utils/ChatToolRegistry';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { formatLocalDateKey, localWeekdayLabel } from '../utils/DateUtils';
import { cachedUserProfilePromptBlock } from '../utils/UserProfilePrompt';
import { SubAgentSandbox } from '../agents/SubAgentSandbox';
import { SubAgentMemory } from '../agents/SubAgentMemory';
import { SubAgentSpec, SubAgentToolEnv } from '../agents/SubAgentTypes';
import { createMemoryTools } from '../agents/SubAgentMemoryTools';
import { SubAgentSessionStore } from './SubAgentSessionStore';
import { AuditEventSubscriber } from './AuditEventSubscriber';
import { AuditWriter, SandboxAuditWriter } from './AuditWriter';
import { AgentEventLog } from './AgentEventLog';
import { AgentHarness } from './AgentHarness';
import {
  AgentDeps,
  AgentSpec,
  AgentToolEnv
} from './AgentHarnessTypes';

// 子 Agent harness 工厂（设计稿 §4.3）：把现有 SubAgentSpec（systemPrompt 与领域
// 工具的单一来源，HealthAgentSpec/TravelAgentSpec 不动）装配成 AgentHarness 实例。
// 隔离在此实现（用户铁律：harness 一套，会话/记忆/权限隔离）：
// - 会话：SubAgentSessionStore → 沙箱 sessions/main.json（与主聊天会话互不可见）
// - 记忆：SubAgentMemory → 沙箱 memory/memory.json（每 agent 独立）
// - 审计：SandboxAuditWriter → 沙箱 audit/（事件订阅者，终态唯一提交）
// - 权限/文件：SubAgentSandbox 路径校验（所有写都被 resolve 拦在沙箱内）
// 每个子 Agent 一个常驻实例（§4.6），audit/log 订阅者在构造时注册一次。

export interface SubAgentHarnessBundle {
  harness: AgentHarness;
  sandbox: SubAgentSandbox;
  memory: SubAgentMemory;
  sessionStore: SubAgentSessionStore;
  auditSubscriber: AuditEventSubscriber;
}

export interface SubAgentHarnessOptions {
  // 评测注入 FailingAuditWriter 用（§4.6）；缺省=沙箱文件写。
  auditWriter?: AuditWriter;
}

export function createSubAgentHarness(subSpec: SubAgentSpec, storage: DataManagerStorage,
  filesDir: string, depsBase: AgentDeps, options?: SubAgentHarnessOptions): SubAgentHarnessBundle {
  let sandbox = new SubAgentSandbox(filesDir, subSpec.id, storage);
  sandbox.ensureBaseDirs();
  sandbox.storageRef().ensureDir(sandbox.resolve('sessions'));
  let memory = new SubAgentMemory(sandbox);
  let sessionStore = new SubAgentSessionStore(sandbox);
  let auditWriter: AuditWriter = options !== undefined && options.auditWriter !== undefined ?
    options.auditWriter : new SandboxAuditWriter(sandbox);
  let auditSubscriber = new AuditEventSubscriber(auditWriter, memory);

  let spec: AgentSpec = {
    id: subSpec.id,
    displayName: subSpec.displayName,
    description: subSpec.description,
    // 与原 SubAgentRunner.buildSystemPrompt 同构：spec prompt + 日期 + 记忆摘要 + 用户资料块
    systemPromptProvider: (): string => buildSubAgentSystemPrompt(subSpec, memory),
    createTools: (env: AgentToolEnv): ChatTool[] => {
      let tools: ChatTool[] = createMemoryTools(memory);
      // 领域工具沿用现有 SubAgentSpec.createTools（单一来源）；env 适配为 SubAgentToolEnv
      // （audit 字段仅供旧接口签名，领域工具实际不用它——审计已走事件订阅者）。
      let legacyEnv: SubAgentToolEnv = {
        sandbox: sandbox,
        memory: memory,
        log: env.log,
        filesDir: env.filesDir
      };
      let domainTools = subSpec.createTools(legacyEnv);
      for (let i = 0; i < domainTools.length; i++) {
        tools.push(domainTools[i]);
      }
      return tools;
    },
    sessionStore: sessionStore,
    contextPolicy: 'truncate',
    truncateMaxTurns: 40,
    streamReply: false,
    enableThinking: subSpec.enableThinking,
    maxIterations: subSpec.maxIterations,
    maxTokens: subSpec.maxTokens,
    persistErrorAsMessage: false
  };

  let harness = new AgentHarness(spec, depsBase);
  // 订阅者注册一次（跨 run 复用，agent_start 时重置内部状态）：
  harness.subscribe((event): void => { auditSubscriber.onEvent(event); });
  let eventLog = new AgentEventLog();
  harness.subscribe((event): void => { eventLog.onEvent(event); });

  return {
    harness: harness,
    sandbox: sandbox,
    memory: memory,
    sessionStore: sessionStore,
    auditSubscriber: auditSubscriber
  };
}

// 与原 SubAgentRunner.buildSystemPrompt 完全同构（记忆隔离：只注入本 agent 的摘要）。
export function buildSubAgentSystemPrompt(subSpec: SubAgentSpec, memory: SubAgentMemory): string {
  let now = new Date();
  let dateLine = '当前日期: ' + formatLocalDateKey(now) + '，' + localWeekdayLabel(now) + '。';
  let digest = memory.promptDigest();
  let memoryBlock = digest.length > 0 ? '\n\n# 你的长期记忆（仅本助手可见）\n' + digest : '';
  let userProfileBlock = cachedUserProfilePromptBlock();
  let profileSection = userProfileBlock.length > 0 ? '\n\n' + userProfileBlock : '';
  return subSpec.systemPrompt + '\n\n' + dateLine + memoryBlock + profileSection;
}
