import { ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { formatLocalDateKey, localWeekdayLabel } from '../../utils/DateUtils';
import { cachedUserProfilePromptBlock } from '../../utils/UserProfilePrompt';
import { AppLogger } from '../../utils/AppLogger';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AgentMemory } from '../../services/agent/AgentMemory';
import { createMemoryTools } from '../../services/agent/AgentMemoryTools';
import { createHealthMealTools, MEAL_RECEIPT_PREFIX } from '../../agents/health/HealthMealTools';
import { HealthReportToolPort, HealthWeightToolPort, MealHistoryEntry } from '../../agents/health/HealthMealTools';
import { mealSessionReceipt } from '../../agents/health/HealthMealReceipt';
import { photoTakenAtIso } from '../../domain/health/PhotoTime';
import type { WeightRecord } from '../../domain/health/WeightModels';
import type { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { WeightRecordService } from '../../services/health/WeightRecordService';
import { HealthReportService } from '../../services/health/HealthReportService';
import type { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { WeightSaveInput } from '../../domain/health/WeightModels';
import { chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { HealthMealService } from '../../services/health/HealthMealService';
import { SandboxSessionStore } from './AgentSessionStore';
import { AuditEventSubscriber } from './AuditEventSubscriber';
import { AuditWriter, SandboxAuditWriter } from './AuditWriter';
import { AgentRuntime } from '../../agent-core/runtime/AgentRuntime';
import { AgentSession } from '../../agent-core/session/AgentSession';
import { RuntimeObservability } from '../../agent-core/observability/RuntimeObservability';
import { FileRunRecorder } from '../../agent-core/observability/FileRunRecorder';
import { DefaultRetryPolicy } from '../../agent-core/orchestration/RetryPolicy';
import { CircuitBreaker } from '../../agent-core/orchestration/CircuitBreaker';
import { AGENT_MODEL_TIMEOUT_MS, AGENT_TOOL_TIMEOUT_MS, AGENT_RETRY_MAX_ATTEMPTS, AGENT_RETRY_INITIAL_DELAY_MS,
  AGENT_CIRCUIT_FAILURE_THRESHOLD, AGENT_CIRCUIT_OPEN_MS, AGENT_RUN_RECORDS_ROOT } from '../../config/AgentRuntimeConfig';
import { SandboxFileStoreAdapter } from './SandboxFileStoreAdapter';
import { AgentRuntimeSpec, RuntimeTool, copyAgentRuntimeSpec } from '../../agent-core/runtime/AgentRuntimeTypes';
import { PluginHost } from '../../agent-core/runtime/AgentPlugin';
import { MemoryPlugin } from '../../agent-core/plugins/memory/MemoryPlugin';
import { AgentScopeFactory } from '../../agent-core/module/AgentScopeFactory';
import { AgentModule } from '../../agent-core/module/AgentModule';
import { CloudModelPortAdapter, ChatToolRuntimeAdapter, AgentSessionRuntimeAdapter } from './AgentRuntimeAdapters';
import { AgentMemoryPluginAdapter } from './AgentMemoryPluginAdapter';
import { HttpMcpProvider } from '../mcp/HttpMcpProvider';
import { McpToolCatalog } from '../../agent-core/plugins/mcp/McpProvider';
import { SandboxCheckpointStore } from './SandboxCheckpointStore';
import {
  AgentDeps,
  AgentTargetSpec
} from './AgentAdapterTypes';

interface ModuleAdapterDefinition {
  id: string;
  displayName: string;
  description: string;
  systemPrompt: string;
}

// Agent module adapter: combines module-owned RuntimeSpec/tools with shared
// session, memory, audit, checkpoint and platform ports.
// 隔离在此实现（用户铁律：adapter 一套，会话/记忆/权限隔离）：
// - 会话：AgentSessionStore → 沙箱 sessions/main.json（与主聊天会话互不可见）
// - 记忆：AgentMemory → 沙箱 memory/memory.json（每 agent 独立）
// - 审计：SandboxAuditWriter → 沙箱 audit/（事件订阅者，终态唯一提交）
// - 权限/文件：AgentSandbox 路径校验（所有写都被 resolve 拦在沙箱内）
// 每个扩展 Agent 一个常驻实例（§4.6），audit/log 订阅者在构造时注册一次。

export interface AgentAdapterBundle {
  spec: AgentTargetSpec;
  runtime: AgentRuntime;
  runtimeSpec: AgentRuntimeSpec;
  /** Rebuilds the system prompt for the next run so the time block reflects the moment of the request. */
  refreshSystemPrompt: () => void;
  scopeFactory: AgentScopeFactory;
  sandbox: AgentSandbox;
  memory: AgentMemory;
  sessionStore: SandboxSessionStore;
  auditSubscriber: AuditEventSubscriber;
}

export interface AgentAdapterOptions {
  // 评测注入 FailingAuditWriter 用（§4.6）；缺省=沙箱文件写。
  auditWriter?: AuditWriter;
}

/**
 * Production module entry point. Domain modules own their runtime spec and
 * tools; this adapter only supplies the per-agent session, memory, sandbox,
 * audit and model ports shared by every agent.
 */
export function createAgentModuleAdapter(module: AgentModule, storage: DataManagerStorage,
  filesDir: string, depsBase: AgentDeps, options?: AgentAdapterOptions): AgentAdapterBundle {
  let moduleScopeFactory = new AgentScopeFactory();
  let moduleScope = moduleScopeFactory.create({
    agentId: module.manifest.id,
    userId: 'local-user',
    sessionId: 'main',
    runId: 'module-bootstrap-' + new Date().getTime().toString()
  });
  let moduleSpec = module.createSpec(moduleScope);
  let moduleDefinition: ModuleAdapterDefinition = {
    id: module.manifest.id,
    displayName: module.manifest.displayName,
    description: module.manifest.description,
    systemPrompt: moduleSpec.systemPrompt
  };
  let bundle = createModuleAdapter(moduleDefinition, moduleSpec.tools, moduleSpec, storage, filesDir, depsBase, options);
  // The runtime target consumes the module-owned canonical spec. Memory tools
  // remain supplied by the shared adapter and are appended to module tools.
  let moduleRuntimeTools: RuntimeTool[] = moduleSpec.tools.slice();
  for (let i = 0; i < bundle.runtimeSpec.tools.length; i++) {
    let candidate = bundle.runtimeSpec.tools[i];
    let duplicate = moduleRuntimeTools.some((item: RuntimeTool): boolean =>
      item.definition.name === candidate.definition.name);
    if (!duplicate) moduleRuntimeTools.push(candidate);
  }
  // 显式拷贝 module spec 的全部字段（ArkTS 不允许对象 spread），只覆盖宿主必须接管的三个。
  // 拷贝走 copyAgentRuntimeSpec（spec 字段的唯一拷贝点），不会各自漏字段。
  let passthrough: AgentRuntimeSpec = copyAgentRuntimeSpec(moduleSpec);
  passthrough.systemPrompt = buildAgentSystemPrompt(moduleDefinition.systemPrompt, bundle.memory, false);
  passthrough.tools = moduleRuntimeTools;
  passthrough.toolTimeoutMs = AGENT_TOOL_TIMEOUT_MS;
  bundle.runtimeSpec = passthrough;
  bundle.refreshSystemPrompt = (): void => {
    passthrough.systemPrompt = buildAgentSystemPrompt(moduleDefinition.systemPrompt, bundle.memory, false);
  };
  return bundle;
}

function createModuleAdapter(subSpec: ModuleAdapterDefinition, moduleTools: RuntimeTool[], moduleSpec: AgentRuntimeSpec,
  storage: DataManagerStorage,
  filesDir: string, depsBase: AgentDeps, options?: AgentAdapterOptions): AgentAdapterBundle {
  let sandbox = new AgentSandbox(filesDir, subSpec.id, storage);
  sandbox.ensureBaseDirs();
  sandbox.storageRef().ensureDir(sandbox.resolve('sessions'));
  let memory = new AgentMemory(sandbox);
  let sessionStore = new SandboxSessionStore(sandbox);
  let auditWriter: AuditWriter = options !== undefined && options.auditWriter !== undefined ?
    options.auditWriter : new SandboxAuditWriter(sandbox);
  let auditSubscriber = new AuditEventSubscriber(auditWriter, memory);

  let spec: AgentTargetSpec = {
    id: subSpec.id,
    displayName: subSpec.displayName,
    description: subSpec.description,
    sessionStore: sessionStore,
  };

  // Adapt the shared memory tools to the canonical Runtime tool port.
  let runtimeTools: RuntimeTool[] = [];
  let runtimeToolContext: ChatToolExecutionContext = {
    filesDir: filesDir,
    sessionId: 'main',
    userMessage: ''
  };
  let memoryTools = createMemoryTools(memory);
  if (subSpec.id === 'health') {
    // Legacy health memory is global. The structured service alone decides
    // whether the verified original owner may migrate those records.
    // 历史回调：点确认卡片那轮没有新图时，save_meal 回溯会话里最近带图的用户消息做附件。
    const weightPort: HealthWeightToolPort = {
      list: (): Promise<WeightRecord[]> => WeightRecordService.forDirectory(filesDir).list(),
      save: (input: WeightSaveInput, cancellation?: CancellationToken): Promise<WeightRecord | null> =>
        WeightRecordService.forDirectory(filesDir).save(input, cancellation) };
    const reportPort: HealthReportToolPort = {
      report: (type: ReportPeriodType, anchor: string): Promise<HealthReport> => HealthReportService.report(filesDir, type, anchor) };
    memoryTools = createHealthMealTools((): HealthMealService => HealthMealService.forDirectory(filesDir),
      async (): Promise<MealHistoryEntry[]> => {
        const messages = await sessionStore.loadHistory();
        return messages.map<MealHistoryEntry>((message): MealHistoryEntry => ({
          role: message.role, imagePaths: chatMessageImagePaths(message), mealReceipt: message.content.startsWith(MEAL_RECEIPT_PREFIX) }));
      }, mealSessionReceipt(sessionStore), {
        photoTakenAt: photoTakenAtIso,
        weight: (): HealthWeightToolPort => weightPort,
        report: (): HealthReportToolPort => reportPort
      });
  }
  for (let i = 0; i < memoryTools.length; i++) {
    runtimeTools.push(new ChatToolRuntimeAdapter(memoryTools[i], runtimeToolContext));
  }
  let runtimeSpec: AgentRuntimeSpec = {
    systemPrompt: buildAgentSystemPrompt(subSpec.systemPrompt, memory, false),
    model: 'configured-planner',
    maxTokens: moduleSpec.maxTokens,
    temperature: moduleSpec.temperature,
    maxIterations: moduleSpec.maxIterations,
    stream: moduleSpec.stream,
    tools: runtimeTools.concat(moduleTools),
    plugins: moduleSpec.plugins.concat([new MemoryPlugin('memory:' + subSpec.id, new AgentMemoryPluginAdapter(memory))]),
    toolTimeoutMs: AGENT_TOOL_TIMEOUT_MS
  };
  let runtimeObservability = new RuntimeObservability(new SandboxFileStoreAdapter(sandbox), 'observability');
  let sandboxFiles = new SandboxFileStoreAdapter(sandbox);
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
    concurrency: depsBase.concurrency,
    onCleanupBlocked: depsBase.onCleanupBlocked,
    mcpCatalog: configuredMcp,
    eventSinks: runtimeObservability.sinks(),
    // 韧性装配（此前实现了但未接线）：模型超时/重试/熔断 + 模型交互账本。
    // 熔断器按实例持有（每个 Agent 独立计失败），不跨 Agent 共享状态。
    modelTimeoutMs: AGENT_MODEL_TIMEOUT_MS,
    retryPolicy: new DefaultRetryPolicy(AGENT_RETRY_MAX_ATTEMPTS, AGENT_RETRY_INITIAL_DELAY_MS),
    circuitBreaker: new CircuitBreaker({ failureThreshold: AGENT_CIRCUIT_FAILURE_THRESHOLD, openDurationMs: AGENT_CIRCUIT_OPEN_MS }),
    recorder: new FileRunRecorder(sandboxFiles, AGENT_RUN_RECORDS_ROOT),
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
    auditSubscriber: auditSubscriber,
    refreshSystemPrompt: (): void => {}
  };
}

// 记忆隔离：只注入当前 Agent 的摘要。
export function buildAgentSystemPrompt(systemPrompt: string, memory: AgentMemory,
  includeMemory: boolean = true): string {
  let now = new Date();
  let pad = (value: number): string => value.toString().padStart(2, '0');
  // 日期+时刻都给：只给日期时模型写 eaten_at 只能瞎猜时刻，是「时间无效」的帮凶。
  let dateLine = '当前时间: ' + formatLocalDateKey(now) + ' ' + pad(now.getHours()) + ':' + pad(now.getMinutes()) +
    '，' + localWeekdayLabel(now) + '。';
  let digest = memory.promptDigest();
  let memoryBlock = includeMemory && digest.length > 0 ? '\n\n# 你的长期记忆（仅本助手可见）\n' + digest : '';
  let userProfileBlock = cachedUserProfilePromptBlock();
  let profileSection = userProfileBlock.length > 0 ? '\n\n' + userProfileBlock : '';
  return systemPrompt + '\n\n' + dateLine + memoryBlock + profileSection;
}
