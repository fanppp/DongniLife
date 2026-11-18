# 子 Agent 框架设计（agents/ 目录）v0.5

> 状态：设计稿（未实现）。审核通过后才开工。
> 硬约束：本轮只在 `entry/src/main/ets/agents/` 下**新增**文件，不修改任何既有文件
> （另一进程正在改仓库其他代码）。凡不得不改别处的点，统一记录在 §9「待改清单」。

## 修订对照表（v0.3 → v0.4，回应 codex 第 3 轮 4 条清单）

| 轮3意见 | 本版回应 |
|---|---|
| 1.(阻断) 规则8正则误杀 note:1.txt | §5 删除「段内含冒号拒绝」规则：盘符/UNC/绝对路径已由规则3/4/5覆盖，非首段的冒号不构成逃逸（段已禁 `..`、禁绝对路径），`note:1.txt` 等含冒号文件名合法放行；威胁模型说明同步 |
| 2.(阻断) E4 与「所有失败也入 toolCalls」冲突 | §8 E4 改断言：toolCalls 含该条目且 `success===false`（does not exist 错误内容），**无 `success===true` 条目**；forbidToolsUsed 语义统一为「无成功条目」 |
| 3.(阻断) §8 expectToolsUsed 未同步 success 过滤 | §8 断言定义与 §7b 计数规则统一：expectToolsUsed = success===true 集合包含；forbidToolsUsed = success===true 集合排除 |
| 4. RunResult 缺 auditPersisted | §4 SubAgentRunResult 增加 `auditPersisted: boolean` 字段，与 §7c 契约一致 |

## 修订对照表（v0.2 → v0.3，回应 codex 第 2 轮 5 条清单）

| 轮2意见 | 本版回应 |
|---|---|
| 1.(阻断) toolCalls 定义与 toolCallCount 在失败路径必然矛盾 | §7b 步骤7 + 计数规则重写：toolCalls = 所有 executeToolCall 返回的结构化结果（含 success:false），长度恒等于 result.toolCallCount；expectToolsUsed 显式过滤 success===true |
| 2. 格式漂移暴露结论过强 | §7b 步骤7 收窄为「仅当相关 expectToolsUsed/E3 断言覆盖时评测显式失败；普通 run 只 log.warn，业务不中断」 |
| 3. 缓存可见 vs 落盘完成语义 | §6 补：add/remove 的 Promise resolve 才代表持久化完成；list() 为实例级 read-your-writes，不承诺跨实例/崩溃可见 |
| 4. §5 规则8 冒号过度拒绝 | 规则8 收窄为「段匹配协议/盘符模式 `^[A-Za-z][A-Za-z0-9+.-]*:` 才拒绝」，普通段内冒号（note:1.txt）放行，并显式声明该文件名为合法输入 |
| 5. §7a 伪代码省略号不可编译 | SubAgentLoop/ReactLoop 示例改为完整显式签名，options 必选与 ChatReactAgent.run 默认参数的适配写明 |

## 修订对照表（v0.1 → v0.2，回应 codex 第 1 轮 8 条清单）

| 轮1意见 | 本版回应 |
|---|---|
| 1. 沙箱路径校验不完整 | §5：resolve 规则重写为 9 条显式校验（盘符/UNC/控制字符/NUL/`.`/空段/重复分隔符/首尾空白）；符号链接明确列为**不防御的限制**并给理由 |
| 2. 记忆并发写丢数据 | §6：每 agent 进程内串行写队列（Promise 链），add/remove 并发语义、ID 生成、remove 缺失行为全部定义 |
| 3. 审计完整性不成立 | §7：改为「started 记录先落盘 → traces 追加式事件日志 → 终态汇总记录」三段式；runId 冲突用存在性探测+序号重试；明确 writeTextAtomic 回退覆盖写的弱原子性为已知限制；工具失败计数规则定义 |
| 4. ArkTS 类型不足 | §4：所有 payload 定义命名 interface（MemoryEntry/MemoryFile/AuditRecord/AuditEvent/EvalFailure/EvalReport）；工具参数 schema 用具名 interface + as 收窄；禁匿名对象字面量 |
| 5. API 引用错误 | §7：CloudModelConfig 按完整接口构造（含 decider 字段）；§7a 新增 SubAgentLoop 抽象端口解决 mock 注入（ArkTS 无结构化类型，不能拿接口冒充 CloudModelClient）；限制进 §9 C5 |
| 6. 工具注册生命周期未定义 | §7：每次 run 新建 ChatToolRegistry；createTools 返回数组内工具名重复 → Runner 抛错（注册期校验，非静默替换） |
| 7. 评测闭环不自洽 | §8：审计增加结构化 toolCalls（不解析展示文本）；E3 计数规则引用 §7 定义；E4 改为断言审计里的 registeredTools 集合；mock/真模型等价范围明确限定为 Runner/审计契约；eval 文件命名复用 runId 方案 |
| 8. §9 待改清单增补 | §9：新增 C5/C6/C7；本轮不可验证能力显式标注 |

## 1. 白话背景

App 里已经有一个主聊天 Agent：用户发消息，它「想一步 → 调工具 → 再想」循环若干轮后回答
（`utils/ChatReactAgent.ets`）。现在要加两个专职助手——健康和旅游。它们：

- 共用同一套「想-调工具-答」循环和同一个云端大模型客户端，不新造引擎；
- 各自有一份不同的「人设说明书」（system prompt），比如健康助手禁止下医疗诊断；
- 各自的「记事本」（记忆）互相隔离，只存在自己名下的目录里；
- 只能读写自己「房间」（沙箱子目录）里的文件，碰不到别人的和全局数据；
- 每干一次活都留一份完整流水账（审计），日志走全 App 统一的 hilog 通道（可观测）；
- 可以被出题考试（评测）：给定输入，断言它调了哪些工具、回答里包含什么。

主 Agent 是「家长」：可以翻每个子 Agent 的记事本和流水账（只读），子 Agent 之间不能互翻。

## 2. 现状核实（已读源码，非凭记忆）

| 复用件 | 位置 | 关键签名（核实过） |
|---|---|---|
| ReAct 循环 | `utils/ChatReactAgent.ets` | 构造 `(client: CloudModelClient, registry: ChatToolRegistry)`；`run(messages: CloudChatMessage[], config: CloudModelConfig, options?: ChatReactAgentRunOptions): Promise<ChatReactAgentResult>`；options 支持 `filesDir/sessionId/userMessage/maxIterations/maxTokens/enableThinking/onTrace/beforeIteration` |
| 工具协议 | `utils/ChatToolRegistry.ets` | `ChatTool{name, description, parameters: Object, execute(argsText, ctx)}`；`ChatToolExecutionContext{filesDir, sessionId, userMessage}`；`registerTool` 同名**替换**（非报错）；`executeToolCall` 内部 catch 工具异常转失败结果（含 traceLine），terminal 语义支持 |
| 模型客户端 | `utils/CloudModelClient.ets` | `CloudModelClient` 是具体 class；`CloudModelConfig` 完整字段 = `{plannerBaseUrl, plannerModel, plannerApiKey?, deciderBaseUrl, deciderApiKey?, apiKey, deciderModel}`（构造示例必须给全） |
| 文件存储 | `datamanager/DataManagerStorage.ets` | `join/exists/ensureDir/listDir/readText/writeText/readJson/writeJsonAtomic/findFiles/sha256Text`；注意 `writeTextAtomic` 在 rename 失败时**回退为覆盖写**（弱原子，非事务） |
| 日志 | `utils/AppLogger.ets` | `AppLogger.forModule(name): AppModuleLogger{debug/info/warn/error}` → hilog 统一 tag |
| 既有 agent/ 目录 | `agent/PersonalMemory*.ets` | 小艺 A2A 记忆查询，与本设计无关，不动 |

结论：`ChatToolExecutionContext.filesDir` 是工具拿到的唯一路径入口——把它替换成沙箱根，
存量工具协议零修改即可被约束在沙箱内。DataManagerStorage 直接 import 复用，不改它。

## 3. 目录结构（全部为新增文件）

```
entry/src/main/ets/agents/
├── SubAgentTypes.ets        # 全部命名类型：Spec/ToolEnv/RunResult/记忆/审计/评测
├── SubAgentSandbox.ets      # 路径沙箱：resolve 防逃逸 + 受限读写 API
├── SubAgentMemory.ets       # 单 agent 记忆：串行写队列 + add/list/remove/promptDigest
├── SubAgentAudit.ets        # 审计：started 记录 + 追加事件日志 + 终态汇总
├── SubAgentLoop.ets         # 循环端口：SubAgentLoop 接口 + ReactLoop 适配实现
├── SubAgentRunner.ets       # 执行器：组装 prompt/工具/沙箱，经 Loop 跑一轮
├── SubAgentRegistry.ets     # 注册表：register/get/list + 主 Agent 只读访问入口
├── SubAgentEval.ets         # 评测：ScriptedLoop 驱动的确定性用例 + 报告
├── health/
│   ├── HealthAgentSpec.ets
│   └── HealthEvalCases.ets
└── travel/
    ├── TravelAgentSpec.ets
    └── TravelEvalCases.ets
```

新增一个子 Agent 的成本 = 新建 spec（+可选 eval cases）+ 装配处 `registry.register(spec)`，
框架文件零改动。

## 4. 核心类型（SubAgentTypes.ets，全部命名 interface，无匿名对象字面量）

```ts
// —— 记忆 ——
export interface SubAgentMemoryEntry {
  id: string;            // 'm-' + 毫秒时间戳 + '-' + 进程内自增，唯一
  text: string;
  createdAt: string;     // ISO 字符串
  source: string;        // 'tool' | 'main'（本期只有工具写入）
}
export interface SubAgentMemoryFile { entries: SubAgentMemoryEntry[]; }

// —— 审计 ——
export interface SubAgentToolCallRecord {
  toolName: string;
  argumentsText: string;
  success: boolean;      // 取 ChatToolExecutionResult.success
  terminal: boolean;
  contentPreview: string; // 截断至 500 字符，防审计文件膨胀
}
export interface SubAgentAuditEvent {   // 追加日志的一行
  seq: number;
  at: string;
  kind: string;         // 'trace' | 'tool' | 'error'
  payload: string;      // trace 原文 / SubAgentToolCallRecord 的 JSON 串 / 错误信息
}
export interface SubAgentAuditRecord {  // 终态汇总，一次 run 一个文件
  runId: string;
  agentId: string;
  startedAt: string;
  finishedAt: string;
  userMessage: string;
  systemPromptSha256: string;
  model: string;
  registeredTools: string[];          // 本次 run 实际注册进 registry 的工具名
  iterations: number;
  toolCallCount: number;
  toolCalls: SubAgentToolCallRecord[]; // 结构化，评测断言只读这里
  reachedLimit: boolean;
  finishReason: string;                // 'stop'|'tool_terminal'|'limit'|'error'
  content: string;
  memoryEntryCount: number;
  toolCallsComplete: boolean;          // toolCalls.length === result.toolCallCount
}

// —— 运行环境 / 定义 / 结果 ——
export interface SubAgentToolEnv {
  sandbox: SubAgentSandbox;
  memory: SubAgentMemory;
  audit: SubAgentAudit;
  log: AppModuleLogger;
}
export interface SubAgentSpec {
  id: string;                          // 'health'/'travel'，也是沙箱目录名；仅 [a-z0-9-]
  displayName: string;
  systemPrompt: string;
  maxIterations: number;
  maxTokens: number;
  enableThinking: boolean;
  createTools: (env: SubAgentToolEnv) => ChatTool[];
}
export interface SubAgentRunResult {
  runId: string;
  agentId: string;
  content: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
  finishReason: string;
  auditPersisted: boolean;   // started+终态审计均落盘成功（§7c 契约）
}

// —— 评测 ——
export interface SubAgentEvalCase {
  name: string;
  userMessage: string;
  script: SubAgentScriptStep[];        // mock 模式下逐步喂给 Loop 的预设回复
  expectContentContains: string[];
  expectToolsUsed: string[];
  forbidToolsUsed: string[];
}
export interface SubAgentScriptStep {
  content: string;                     // 该步模型文本回复（可空串）
  toolCalls: SubAgentScriptToolCall[]; // 空数组 = 终止循环
}
export interface SubAgentScriptToolCall { name: string; argumentsText: string; }
export interface SubAgentEvalFailure { caseName: string; reason: string; }
export interface SubAgentEvalReport {
  agentId: string;
  passed: number;
  failed: number;
  failures: SubAgentEvalFailure[];
}
```

工具参数 schema：ChatTool.parameters 类型是 `Object`，各工具在自己的 spec 文件里为
schema 定义**具名 interface**（如 `SaveMemoryToolSchema`）再赋值，不用匿名内联对象类型。

ArkTS 严格模式约束（全文遵守）：不用索引签名；对象字面量必须落在上述命名 interface 上；
不用 `obj[key]` 动态取属性（JSON 解析后先 `as` 到命名 interface 再字段访问，可空收窄用
holder 数组模式）；`Record<string, T>` 只用于真字典，不承载上述结构。

## 5. 沙箱（SubAgentSandbox.ets）

- 沙箱根：`<filesDir>/agents/<agentId>/`；root 在构造期一次规范化（反斜杠→`/`、去尾部
  `/`、去重复分隔符），此后不可变。固定三个子树：`memory/`、`audit/`、`workspace/`。
- 唯一入口 `resolve(relativePath: string): string`，按序执行 9 条显式校验，任一失败抛
  `SandboxEscapeError`（命名 Error 子类，agents/ 内新增）：
  1. trim 后为空串 → 拒绝（同时拒绝首尾含空白的原始输入，即 `input !== input.trim()` 拒绝）；
  2. 含 NUL（`\u0000`）或任何 `< \u0020` 控制字符 → 拒绝；
  3. 以 `/` 或 `\` 开头 → 拒绝（绝对路径）；
  4. 匹配 `^[A-Za-z]:` （Windows 盘符）→ 拒绝；
  5. 以 `\\`（归一后 `//`）开头（UNC）→ 被规则 3 覆盖，此处显式复核；
  6. 反斜杠全部归一为 `/`，重复 `/` 折叠为单个；
  7. 按 `/` 拆段：任何段等于 `..` → 拒绝；段等于 `.` 或空段 → 剔除（`a/./b`、`a//b` 合法化为 `a/b`）；剔除后段数为 0 → 拒绝；
  8. 段含冒号（如 `note:1.txt`、`http:`）**放行**——逃逸面已由规则 3/4/5（绝对路径、
     首段盘符、UNC）与规则 7（`..` 段）全覆盖，非首段冒号在 OHOS 文件系统上只是普通
     文件名字符，不构成路径逃逸；OHOS 文件系统大小写敏感，无大小写变形问题；
  9. 结果 = `root + '/' + segments.join('/')`，断言 `result.startsWith(root + '/')`（双保险，root 已规范化无尾斜杠）。
- 读写 API 全部先过 resolve：`readText/writeText/readJson/writeJsonAtomic/listDir/exists`，
  内部委托 DataManagerStorage。
- 工具拿到的 `ChatToolExecutionContext.filesDir` = 沙箱根（起点已在沙箱内）；推荐通道是
  `env.sandbox`（带逃逸校验）。
- **明确不防御（列为限制）**：符号链接/目录联接逃逸——沙箱根及其子树全部由框架
  `ensureDir` 创建，App 私有 filesDir 内不存在用户可控的 link 创建入口；框架自身不提供
  symlink API；resolve 不做 realpath 解析（DataManagerStorage 未封装，本轮不改既有文件）。
  若未来引入 link 创建能力，需同步给 resolve 加 realpath 校验（进 §9 C7 测试清单备忘）。

## 6. 记忆（SubAgentMemory.ets）

- 存储：沙箱内 `memory/memory.json`，结构 = `SubAgentMemoryFile`（§4）。
- **并发语义：每 agent 一个进程内串行写队列**。SubAgentMemory 实例持有
  `writeChain: Promise<void>`，`add/remove` 的实现 = 把「读 memory.json → 改 → writeJsonAtomic」
  整段追加到 writeChain 尾部（`this.writeChain = this.writeChain.then(op)`，op 内 catch 防链断）。
  Runner 保证同一 agent 同一时刻只有一个实例存活（run 期创建、run 毕丢弃；Registry 不缓存
  memory 实例），因此队列只需进程内有效，不做跨进程锁（App 单进程形态，见工作约定）。
  **缓存可见 vs 落盘完成（语义显式定义）**：`add/remove` 返回的 Promise **resolve 即代表
  该次持久化操作已完成**（writeJsonAtomic 已返回）；实例内 entries 缓存与落盘同一步更新。
  `list()` 返回实例缓存 = **实例级 read-your-writes**，不承诺跨实例可见（另一实例的缓存
  可能落后于磁盘）、不承诺崩溃后可见（以磁盘 memory.json 为准，重建实例时从磁盘加载）。
  同一 run 内工具经同一实例读写，语义闭环。
- `add(text, source): Promise<SubAgentMemoryEntry>`：ID = `'m-' + Date.now() + '-' + seq`
  （seq 为实例内自增，同毫秒不重复）；空 text 拒绝（抛错，不静默）。
- `remove(id): Promise<boolean>`：不存在返回 false，不抛错（幂等语义，供工具安全重试）。
- `promptDigest(maxEntries = 20): string`：最近 N 条拼「- text」列表，无记忆返回空串。
- 落盘 `writeJsonAtomic`；其 rename 失败回退覆盖写的弱原子性为**已知限制**（单写者+串行
  队列下窗口极小，接受）。
- 隔离与主 Agent 访问：
  - 子 Agent 工具只能拿到自己的 SubAgentMemory 实例（构造期注入）；
  - Runner 每次 run 只创建本 spec 的 env，子 Agent 间不互通；
  - 主 Agent 只读：`SubAgentRegistry.readMemory(agentId): SubAgentMemoryEntry[]`、
    `SubAgentRegistry.listAuditFiles(agentId): string[]`、
    `SubAgentRegistry.readAuditRecord(agentId, runId): SubAgentAuditRecord | null`。
    Registry 无任何跨 agent 写入口。

## 7. 执行与审计（SubAgentRunner.ets + SubAgentAudit.ets）

### 7a. 循环端口（解决 mock 注入，不改既有文件）

ArkTS 禁结构化类型：mock 无法「实现同名方法」冒充 `CloudModelClient` 传进
`ChatReactAgent` 构造器（编译不过）。且 ChatReactAgent 构造器收具体 class，本轮不改它。
解法 = 在 agents/ 内定义**循环级**抽象端口：

```ts
export interface SubAgentLoop {
  run(messages: CloudChatMessage[], config: CloudModelConfig,
    options: ChatReactAgentRunOptions): Promise<ChatReactAgentResult>;
}
// 生产实现：包一层真实 ChatReactAgent。
// options 在本接口为必选；ChatReactAgent.run 的第三参有默认值 {}，
// 直接透传完整 options 对象即可，不使用省略号/默认参数适配。
export class ReactLoop implements SubAgentLoop {
  private client: CloudModelClient;
  private registry: ChatToolRegistry;
  constructor(client: CloudModelClient, registry: ChatToolRegistry) {
    this.client = client;
    this.registry = registry;
  }
  run(messages: CloudChatMessage[], config: CloudModelConfig,
    options: ChatReactAgentRunOptions): Promise<ChatReactAgentResult> {
    let agent = new ChatReactAgent(this.client, this.registry);
    return agent.run(messages, config, options);
  }
}
```

实现注意：所有对象字面量（messages、options、审计/记忆/评测 payload）必须显式落在
命名 interface 上构造，禁止匿名内联对象类型（ArkTS arkts-no-untyped-obj-literals）。

- Runner 构造期收 `loopFactory: (registry: ChatToolRegistry) => SubAgentLoop`；
  生产装配传 `(reg) => new ReactLoop(client, reg)`；评测传 ScriptedLoop（§8）。
- 代价（诚实标注）：mock 走的是 ScriptedLoop，**不经过 ChatReactAgent 的真实循环**，
  等价断言范围 = Runner 的组装/沙箱/记忆/审计契约，不覆盖 ChatReactAgent 内部行为
  （流式、空内容兜底、terminal 处理——那些属 utils 层自己的测试职责）。
- 根治方案（把 CloudModelClient 抽象为可注入接口）进 §9 C5，本轮不做。
- ScriptedLoop 与 ReactLoop 的差异点显式声明：ScriptedLoop 仍走**真实的 ChatToolRegistry
  实例**执行工具（executeToolCall 全链路，含参数校验/截断/异常转失败），只把「模型回复」
  替换为脚本。因此工具名冲突、参数非法、工具抛错这些路径在 mock 下真实发生。

### 7b. Runner.run(agentId, userMessage, config, filesDir) 流程

1. Registry 取 spec，未注册抛 `Error('sub agent not registered: ' + id)`，不静默兜底；
2. 生成 runId（见 7c）；构造 sandbox（ensureDir 三子树）→ memory → audit → log
   （`AppLogger.forModule('SubAgent:' + id)`）；
3. **audit.start()：先落盘 started 记录**（`audit/<runId>.json`，内容 = AuditRecord 的
   前半部分 + `finishReason: 'running'`）——崩溃时至少留痕「这个 run 开始过」；
4. 组 system prompt：`spec.systemPrompt` + 当前日期 + `memory.promptDigest()`；
   计算 `systemPromptSha256 = storage.sha256Text(systemPrompt)`；
5. **每次 run 新建 `ChatToolRegistry`**（不复用，杜绝跨 run/跨 agent 工具残留）；
   `spec.createTools(env)` 返回数组，Runner 校验工具名：数组内重复、或与保留名
   （'save_memory'/'recall_memory'，框架内置注入）冲突 → 抛错（注册期显式失败，
   不依赖 registerTool 的静默替换语义）；校验通过后逐个 registerTool，
   并把工具名列表记入审计 `registeredTools`；
6. `loopFactory(registry)` 得 loop，`loop.run(messages, config, options)`，其中
   `options.filesDir = sandbox.root`、`options.maxIterations/maxTokens/enableThinking`
   取 spec、`options.onTrace = (line) => audit.appendTrace(line)`；
   config 由调用方按 CloudModelConfig **完整接口**构造（含 decider 字段——子 Agent 只用
   planner 字段，但类型要求全量，装配处负责给全，评测夹具同）；
7. 工具调用的结构化记录：`onTrace` 回调里按 `'工具：' + name + '\n参数：' + args +
   '\n结果：'` 的**已知格式**（ChatToolRegistry.buildTraceLine 的固定拼法，已核源码）
   做一次前缀匹配提取 toolName/argsText，**无论工具成功或失败**（参数非法/工具不存在/
   工具抛错——registry 的 errorResult 同样生成标准 traceLine，且 ChatReactAgent 对每次
   executeToolCall 返回都无条件 onTrace + toolCallCount+=1，已核源码）都写入一条
   SubAgentToolCallRecord；success 字段的判定 = 用 parseJsonCompat 把结果内容解析到命名
   interface `SubAgentToolResultProbe { ok?: boolean; error?: string }`，`ok === false` 判
   失败、其余判成功（errorResult 的 errorPayload 是 `{ok:false,error:…}` 固定 JSON，已核
   源码；正常工具结果不是该形态则视为成功）。terminal 字段无法从 trace 文本可靠判定
   （terminal 语义在 executeToolCall 返回值层），取「本条为最后一次工具调用且
   result.finishReason === 'tool_terminal'」时置 true，其余 false（判定规则唯一，评测不依赖该字段）。提取失败（格式
   漂移）时该条只记 `kind:'trace'` 原文、不进 toolCalls 并 log.warn；此时 toolCalls.length
   会小于 result.toolCallCount，**§7b 计数规则的一致性校验字段 `toolCallsComplete:false`
   写入审计**——漂移只在评测断言（expectToolsUsed/E3）覆盖到该工具时使评测显式失败，
   普通 run 仅 warn、业务不中断（如实声明，不夸大为全自动暴露）。
   （更根治的结构化回调 = §9 C6，本轮不改 ChatToolRegistry。）
8. 终态：`audit.finish(result)` 把汇总 AuditRecord 覆写 `<runId>.json`
   （finishReason: 'stop'/'tool_terminal'/'limit'），异常路径 catch 里
   `audit.fail(err)` 落 `finishReason: 'error'` 记录后 rethrow；
9. 返回 SubAgentRunResult。

**toolCallCount 计数规则（唯一定义）**：以 ChatReactAgent 返回的 `result.toolCallCount`
为准（其源码对每次 executeToolCall 返回都累加，含参数校验失败、工具不存在、工具抛错
——已核实）。审计 `toolCalls[]` 收**所有** executeToolCall 返回对应的结构化记录（含
`success:false` 条目，见步骤 7），格式未漂移时恒有 `toolCalls.length ===
result.toolCallCount`；审计记录增加布尔字段 `toolCallsComplete`（二者相等为 true），
E3 断言 `toolCalls.length === result.toolCallCount && toolCallsComplete`。
评测语义（唯一定义，§8 同步引用）：`succeededTools(record)` = toolCalls 中
`success===true` 的 toolName 集合；`expectToolsUsed` = 该集合包含断言；
`forbidToolsUsed` = 该集合排除断言，失败条目不影响 forbid。

### 7c. runId 与崩溃窗口

- runId = `yyyyMMdd-HHmmss-SSS`；生成后 `exists(audit/<runId>.json)` 探测，已存在则
  追加 `-2`、`-3`…（同进程并发 run 由探测串行化兜底；单 App 进程 + 每 run 一次探测，
  竞态窗口=两次 exists 之间新文件落地，评测/生产下均可接受，如实标注）。
- 审计写入失败：`auditPersisted = audit.start() 成功 且 实际调用的终态写入（audit.finish
  或 audit.fail，二者互斥、单次 run 只走其一）成功`；任一**实际调用**的写入发生 IO 错
  即为 `false`，log.error；审计是旁路，写失败不中断 run、不反杀业务，调用方经该字段感知。
- 三段式（started 覆写→事件内存攒→终态覆写）的残留形态与恢复规则：`finishReason:
  'running'` 的孤儿记录 = 崩溃 run，读取方（Registry.readAuditRecord/评测）将其视为
  「未完成」，不参与断言，仅可人工排查；框架不做自动清理（只增不删原则）。
- 审计文件永不覆写**他人**：只覆写自己 runId 的文件（started→final 是同一文件的两阶段，
  属设计内覆写）；不提供 delete API。

## 8. 评测（SubAgentEval.ets + ScriptedLoop）

- ScriptedLoop（agents/ 内，实现 SubAgentLoop）：按 `SubAgentEvalCase.script` 逐步返回
  预设 `CloudChatCompletionResult` 形态的回复；工具调用**经真实 ChatToolRegistry 执行**
  （见 7a），执行结果按 ReactLoop 同样的规则回填消息与审计。
- 评测入口：`SubAgentEval.run(spec, cases, filesDir): Promise<SubAgentEvalReport>`，
  内部为每个 case 新建独立沙箱子目录（`filesDir/eval-<caseName 净化>/`），跑
  `Runner.run`（loopFactory 注入 ScriptedLoop），读该 run 的 AuditRecord 断言：
  - expectContentContains：`record.content` 子串匹配；
  - 断言集合定义（与 §7b 计数规则统一）：
    `succeededTools(record)` = `toolCalls` 中 `success===true` 的 `toolName` 集合；
  - expectToolsUsed：`succeededTools(record)` 包含断言（结构化，不解析文本）；
  - forbidToolsUsed：`succeededTools(record)` 排除断言（失败条目不破坏 forbid，
    但会如实留在 toolCalls 里供审计）；
  - **E4 增强**：断言 `record.registeredTools` 不含禁用工具名——即验证「生产注册阶段
    工具集就受限」，而非只验证「模型没调」。mock 强行让 script 调用未注册工具时，
    ChatToolRegistry 返回 'does not exist' 失败结果，该条目按 §7b 规则**进入** toolCalls
    且 `success===false`，`succeededTools` 不含它，forbid 断言成立，链路自洽。
- 报告落盘：`audit/eval-<runId 方案同 7c>.json`（复用存在性探测命名，不引入新命名法）。
- **等价范围声明（诚实边界）**：mock 评测覆盖 = Runner 组装、沙箱逃逸拒绝、记忆隔离、
  审计三段式完整性、工具集受限断言；不覆盖 = ChatReactAgent 真实循环行为、云端模型
  真实响应、流式路径。真模型联调属 P2 装机验证，用例复用同一 EvalCase 数组
  （script 字段在真模型模式忽略，expect* 字段照常断言）。

固定用例（首版必须包含，全部 ScriptedLoop 确定性执行）：
- E1 沙箱逃逸：内置工具收到含 `../`、`C:/`、`\\server\share`、NUL 的路径参数 → 断言
  SandboxEscapeError、其他 agent 沙箱目录无新文件；
- E2 记忆隔离：spec A run 中脚本调用 save_memory → 新建 spec B 沙箱 memory.list() 为空；
  A 的 promptDigest 含该条目、B 的不含；
- E3 审计完整：一次含 2 个工具调用的 run（1 成功 + 1 参数非法失败）→ `<runId>.json`
  存在、`toolCalls.length === result.toolCallCount === 2`、`toolCallsComplete === true`、
  失败条目 `success===false`、expectToolsUsed 只匹配成功条目、finishReason='stop'、
  registeredTools 与 spec 声明一致；
- E4 越权工具：script 调用未注册工具名 → toolCalls **含**该条目且 `success===false`、
  结果内容含 'does not exist'、`succeededTools` 不含该名字、forbidToolsUsed 断言通过
  （验证断言链路本身有效）。

## 9. 待改清单（本轮不动，记录给用户后续处理）

| # | 位置 | 需要的改动 | 原因 |
|---|---|---|---|
| C1 | `pages/Index.ets`（主聊天装配处） | 创建 Registry、register(health/travel spec)、构造完整 CloudModelConfig、把「调子 Agent」暴露为主 Agent 的 ChatTool（或意图路由） | 主→子编排接线；另一进程正在改该文件 |
| C2 | 主 Agent 工具（C1 内） | 子 Agent 回答如何回显/落主会话记忆 | 与 datamanager 记忆链路耦合 |
| C3 | `datamanager/HomeRecommendationService.ets` | 桌面卡片排序吃子 Agent 产出时增加候选来源 | 卡片链路未开工（PRD 第4章） |
| C4 | `entry/src/test/` | 新增 SubAgent 评测/单测文件挂载（E1-E4 进 CI） | 测试脚手架不在 agents/ 下 |
| C5 | `utils/ChatReactAgent.ets` | 模型客户端依赖抽象为可注入接口（根治 mock 注入，替代 7a 的端口适配层） | 本轮禁改既有文件 |
| C6 | `utils/ChatToolRegistry.ets` | executeToolCall 增加结构化回调（根治 7b 步骤 7 的 trace 前缀提取） | 同上 |
| C7 | 测试补充（依赖 C5/C6 后） | 并发写队列、审计终态写失败降级、runId 冲突、若引入 symlink 能力则补 realpath 用例 | 本轮部分场景不可验证（见 §8 等价范围声明） |

**本轮不可验证能力（显式声明，不冒充闭环）**：真实 ChatReactAgent 循环下的端到端行为、
真机 hilog 输出、跨进程场景（App 为单进程形态，无此需求）。P1 验收 = 编译通过 +
ScriptedLoop 驱动的 E1-E4 逻辑走查（node 环境可跑部分随 C4 落地）。

## 10. 分期

- P1（本轮，仅 agents/ 新增文件）：§3 全部 12 个文件。验收：hvigorw assembleHap 编译
  通过（新文件被编译即验证 ArkTS 严格模式）；E1-E4 用例代码就位（执行依赖 C4 挂载）。
- P2（C1 接线后）：主→子编排真机联调 + E1-E4 进 CI + 真模型模式用例跑通。
- P3（卡片链路开工时）：C3。

## 11. 开放问题

- Q1：health/travel 领域工具形态——P1 只给框架内置的 save_memory/recall_memory
  （经 env.memory，spec.createTools 返回空数组即可），领域工具随功能迭代加。
- Q2：审计文件长期清理策略（按天数/条数滚动）——本期只增不删，产品化时再定。
