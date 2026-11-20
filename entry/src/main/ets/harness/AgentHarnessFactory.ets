import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { formatLocalDateKey, localWeekdayLabel } from '../utils/DateUtils';
import { cachedUserProfilePromptBlock } from '../utils/UserProfilePrompt';
import { AppLogger } from '../utils/AppLogger';
import { AgentSandbox } from '../services/agent/AgentSandbox';
import { AgentMemory } from '../services/agent/AgentMemory';
import { DomainAgentSpec, DomainAgentToolEnv } from '../services/agent/AgentTypes';
import { createMemoryTools } from '../services/agent/AgentMemoryTools';
import { SandboxSessionStore } from './AgentSessionStore';
import { AuditEventSubscriber } from './AuditEventSubscriber';
import { AuditWriter, SandboxAuditWriter } from './AuditWriter';
import { AgentRuntime } from '../agent-core/runtime/AgentRuntime';
import { AgentSession } from '../agent-core/session/AgentSession';
import { RuntimeObservability } from '../agent-core/observability/RuntimeObservability';
import { SandboxFileStoreAdapter } from './SandboxFileStoreAdapter';
import { AgentRuntimeSpec, RuntimeTool } from '../agent-core/runtime/AgentRuntimeTypes';
import { PluginHost } from '../agent-core/runtime/AgentPlugin';
import { MemoryPlugin } from '../agent-core/plugins/memory/MemoryPlugin';
import { AgentScopeFactory } from '../agent-core/module/AgentScopeFactory';
import { AgentModule } from '../agent-core/module/AgentModule';
import { CloudModelPortAdapter, ChatToolRuntimeAdapter, AgentSessionRuntimeAdapter } from './AgentRuntimeAdapters';
import { AgentMemoryPluginAdapter } from './AgentMemoryPluginAdapter';
import { HttpMcpProvider } from '../adapters/mcp/HttpMcpProvider';
import { McpToolCatalog } from '../agent-core/plugins/mcp/McpProvider';
import { SandboxCheckpointStore } from './SandboxCheckpointStore';
import {
  AgentDeps,
  AgentSpec,
  AgentToolEnv
} from './AgentHarnessTypes';

// 子 Agent harness 工厂（设计稿 §4.3）：把现有 DomainAgentSpec（systemPrompt 与领域
// 工具的单一来源，HealthAgentSpec/TravelAgentSpec 不动）装配成 AgentRuntime 实例。
// 隔离在此实现（用户铁律：harness 一套，会话/记忆/权限隔离）：
// - 会话：AgentSessionStore → 沙箱 sessions/main.json（与主聊天会话互不可见）
// - 记忆：AgentMemory → 沙箱 memory/memory.json（每 agent 独立）
// - 审计：SandboxAuditWriter → 沙箱 audit/（事件订阅者，终态唯一提交）
// - 权限/文件：AgentSandbox 路径校验（所有写都被 resolve 拦在沙箱内）
// 每个子 Agent 一个常驻实例（§4.6），audit/log 订阅者在构造时注册一次。

export interface AgentHarnessBundle {
  spec: AgentSpec;
  runtime: AgentRuntime;
  runtimeSpec: AgentRuntimeSpec;
  scopeFactory: AgentScopeFactory;
  sandbox: AgentSandbox;
  memory: AgentMemory;
  sessionStore: SandboxSessionStore;
  auditSubscriber: AuditEventSubscriber;
}

export interface AgentHarnessOptions {
  // 评测注入 FailingAuditWriter 用（§4.6）；缺省=沙箱文件写。
  auditWriter?: AuditWriter;
}

/**
 * Production module entry point. Domain modules own their runtime spec and
 * tools; this adapter only supplies the per-agent session, memory, sandbox,
 * audit and model ports shared by every agent.
 */
export function createAgentModuleHarness(module: AgentModule, storage: DataManagerStorage,
  filesDir: string, depsBase: AgentDeps, options?: AgentHarnessOptions): AgentHarnessBundle {
  let moduleScopeFactory = new AgentScopeFactory();
  let moduleScope = moduleScopeFactory.create({
    agentId: module.manifest.id,
    userId: 'local-user',
    sessionId: 'main',
    runId: 'module-bootstrap-' + new Date().getTime().toString()
  });
  let moduleSpec = module.createSpec(moduleScope);
  let legacySpec: DomainAgentSpec = {
    id: module.manifest.id,
    displayName: module.manifest.displayName,
    description: module.manifest.description,
    systemPrompt: moduleSpec.systemPrompt,
    maxIterations: moduleSpec.maxIterations,
    maxTokens: moduleSpec.maxTokens,
    enableThinking: false,
    createTools: (_env: DomainAgentToolEnv): ChatTool[] => []
  };
  let bundle = createAgentHarness(legacySpec, storage, filesDir, depsBase, options);
  // The runtime target consumes the module-owned canonical spec. Memory tools
  // remain supplied by the shared harness and are appended to module tools.
  let moduleRuntimeTools: RuntimeTool[] = moduleSpec.tools.slice();
  for (let i = 0; i < bundle.runtimeSpec.tools.length; i++) {
    let candidate = bundle.runtimeSpec.tools[i];
    let duplicate = moduleRuntimeTools.some((item: RuntimeTool): boolean =>
      item.definition.name === candidate.definition.name);
    if (!duplicate) moduleRuntimeTools.push(candidate);
  }
  bundle.runtimeSpec = {
    systemPrompt: buildAgentSystemPrompt(legacySpec, bundle.memory, false),
    model: moduleSpec.model,
    maxTokens: moduleSpec.maxTokens,
    temperature: moduleSpec.temperature,
    maxIterations: moduleSpec.maxIterations,
    stream: moduleSpec.stream,
    tools: moduleRuntimeTools,
    plugins: moduleSpec.plugins.slice()
  };
  bundle.spec.systemPromptProvider = (): string => buildAgentSystemPrompt(legacySpec, bundle.memory);
  return bundle;
}

export function createAgentHarness(subSpec: DomainAgentSpec, storage: DataManagerStorage,
  filesDir: string, depsBase: AgentDeps, options?: AgentHarnessOptions): AgentHarnessBundle {
  let sandbox = new AgentSandbox(filesDir, subSpec.id, storage);
  sandbox.ensureBaseDirs();
  sandbox.storageRef().ensureDir(sandbox.resolve('sessions'));
  let memory = new AgentMemory(sandbox);
  let sessionStore = new SandboxSessionStore(sandbox);
  let auditWriter: AuditWriter = options !== undefined && options.auditWriter !== undefined ?
    options.auditWriter : new SandboxAuditWriter(sandbox);
  let auditSubscriber = new AuditEventSubscriber(auditWriter, memory);

  let spec: AgentSpec = {
    id: subSpec.id,
    displayName: subSpec.displayName,
    description: subSpec.description,
    // 组装 Runtime system prompt：spec prompt + 日期 + 记忆摘要 + 用户资料块
    systemPromptProvider: (): string => buildAgentSystemPrompt(subSpec, memory),
    createTools: (env: AgentToolEnv): ChatTool[] => {
      let tools: ChatTool[] = createMemoryTools(memory);
      // 领域工具沿用现有 DomainAgentSpec.createTools（单一来源）；env 适配为 DomainAgentToolEnv
      // （audit 字段仅供旧接口签名，领域工具实际不用它——审计已走事件订阅者）。
      let legacyEnv: DomainAgentToolEnv = {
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

  // TS Runtime 兼容轨：复用同一个 model/session/tool 定义。生产入口切换前，
  // 旧 Harness 仍保留，便于逐项对比结果和回滚。
  let runtimeTools: RuntimeTool[] = [];
  let runtimeToolContext: ChatToolExecutionContext = {
    filesDir: filesDir,
    sessionId: 'main',
    userMessage: ''
  };
  let legacyTools = spec.createTools({ log: AppLogger.forModule('AgentRuntime:' + subSpec.id), filesDir: filesDir });
  for (let i = 0; i < legacyTools.length; i++) {
    runtimeTools.push(new ChatToolRuntimeAdapter(legacyTools[i], runtimeToolContext));
  }
  let runtimeSpec: AgentRuntimeSpec = {
    systemPrompt: buildAgentSystemPrompt(subSpec, memory, false),
    model: 'configured-planner',
    maxTokens: subSpec.maxTokens,
    temperature: 0,
    maxIterations: subSpec.maxIterations,
    stream: false,
    tools: runtimeTools,
    plugins: [new MemoryPlugin('memory:' + subSpec.id, new AgentMemoryPluginAdapter(memory))]
  };
  let runtimeObservability = new RuntimeObservability(new SandboxFileStoreAdapter(sandbox), 'observability');
  let configuredMcp: McpToolCatalog | undefined = undefined;
  let runtimeConfig = depsBase.configProvider();
  let mcpEndpoint = runtimeConfig.mcpBaseUrl === undefined ? '' : runtimeConfig.mcpBaseUrl.trim();
  if (mcpEndpoint.length > 0) {
    configuredMcp = new McpToolCatalog([new HttpMcpProvider({
      endpoint: mcpEndpoint,
      apiKey: runtimeConfig.mcpApiKey === undefined ? '' : runtimeConfig.mcpApiKey,
      id: 'configured-http', version: '1.0.0'
    })]);
  }
  let runtime = new AgentRuntime({
    model: new CloudModelPortAdapter(depsBase.modelPort, depsBase.configProvider),
    session: new AgentSession(new AgentSessionRuntimeAdapter(sessionStore), {
      agentId: subSpec.id, userId: 'local-user', namespace: sandbox.root,
      sessionId: 'main', schemaVersion: 1
    }),
    pluginHost: new PluginHost([], {
      onPluginError: (plugin, phase, error): void => {
        AppLogger.error('AgentRuntime', subSpec.id + ' plugin=' + plugin.id +
          ' phase=' + phase + ' error=' + error.message);
      }
    }),
    checkpointStore: new SandboxCheckpointStore(sandbox),
    mcpCatalog: configuredMcp,
    eventSinks: runtimeObservability.sinks(),
    emit: (event): void => {
      AppLogger.info('AgentRuntime', subSpec.id + ' event=' + event.kind +
        ' iteration=' + event.iteration.toString());
    }
  });
  let scopeFactory = new AgentScopeFactory();

  return {
    spec: spec,
    runtime: runtime,
    runtimeSpec: runtimeSpec,
    scopeFactory: scopeFactory,
    sandbox: sandbox,
    memory: memory,
    sessionStore: sessionStore,
    auditSubscriber: auditSubscriber
  };
}

// 记忆隔离：只注入当前 Agent 的摘要。
export function buildAgentSystemPrompt(subSpec: DomainAgentSpec, memory: AgentMemory,
  includeMemory: boolean = true): string {
  let now = new Date();
  let dateLine = '当前日期: ' + formatLocalDateKey(now) + '，' + localWeekdayLabel(now) + '。';
  let digest = memory.promptDigest();
  let memoryBlock = includeMemory && digest.length > 0 ? '\n\n# 你的长期记忆（仅本助手可见）\n' + digest : '';
  let userProfileBlock = cachedUserProfilePromptBlock();
  let profileSection = userProfileBlock.length > 0 ? '\n\n' + userProfileBlock : '';
  return subSpec.systemPrompt + '\n\n' + dateLine + memoryBlock + profileSection;
}
