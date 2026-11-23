# Agent Adapter 统一底座设计（v0.4 · 可以开工）

> 状态：**codex 第 3 轮结论「修完 3 项后可以开工」，3 项已在 v0.4 落实，
> 编码纪律清单见 §8。可以开工。**

## 修订对照表（v0.3 → v0.4，对 codex 第 3 轮 3 阻断）

| # | 上轮意见 | 本版回应 |
|---|---|---|
| 1 | AuditWriter 接口要显式区分 start/append/finish/fail，失败注入点与 isPersisted 规则写清 | §4.6 接口改四方法（writeStart/writeAppend/writeFinish/writeFail），任一 false→仅 error 日志+isPersisted=false，不影响 run |
| 2 | 错误路径 agent_error+agent_end 双发→审计先 fail 再 finish，破坏"running→一个终态"不变量 | §4.6 新增"审计终态唯一性"：终态只由 agent_end 提交一次（'error'→writeFail，其余→writeFinish）；agent_error/run_cancelled 只做日志/UI；映射逻辑集中一个订阅者函数。§4.2 订阅者清单同步 |
| 3 | adoptImages(uris, sessionId) 与接口 adoptImages(uris) 签名不一致，sessionId 来源未定义 | 全文统一 `adoptImages(uris): Promise<string[]>`（§4.1a 步0'/§4.3/§4.4）：会话归属封装在 store 实例内（主 store 绑定 activeSessionId、子 store 绑定沙箱），删除所有 sessionId 参数 |
| — | codex 给出的开工前编码纪律清单 | 原文收录为 §8 |

## 修订对照表（v0.2 → v0.3，对 codex 第 2 轮 3 阻断 + 2 补充）

| # | 上轮意见 | 本版回应 |
|---|---|---|
| A | 图片 adopt 机制未闭环（谁归档 URI、何时写 imagePaths）；deepThinking 快照/节流持久化归属/会话校验时机/取消错误时定时器清理未定义 | §4.4 重写：prompt 入参改 `AgentImageAttachments{uris?, dataUrls?}`，adopt 收进 adapter（sessionStore.adoptImages 端口，主实现=ChatSessionStorage.adoptImageForSession，扩展实现=沙箱 assets/ 复制）；§4.1a 补步 0'（deepThinking 快照）、步 1'（会话存在性校验在占位前）、步 5/7/8/9 补节流持久化归属与定时器清理 |
| C | P1 双路径审计可能双写，缺唯一 owner 不变量 | §4.6 新增审计 owner 不变量：一次 run 恰好一个审计写入方（adapter 路径=adapter 审计订阅者；Runner 仅评测路径且 eval runId 前缀天然隔离）；P1 验收加"每 run 恰好一份 running→一份终态审计文件"断言 |
| E | 只读目录模拟写失败在鸿蒙沙箱不可操作 | §4.6 改可注入 `AuditWriter` 接口：P1 用 fake writer 在 start/append/finish/fail 指定阶段返回失败，断言 run 完成+isPersisted=false+仅 error 日志；真机只做真实 filesDir 烟测 |
| B | contentPreview 字段来源 | §4.2a 写明：contentPreview = content 截断（≤512 字符，复用 AgentAudit.contentPreview 现函数），不新增字段 |
| D | ScriptedModelPort 流式/非流式一致性 | §4.7 补约束：同一脚本同时实现 chatCompletion 与 chatCompletionStream（按 delta 切片回调），验收断言两条路径最终 content/finishReason/toolCalls 完全一致 |

## 修订对照表（v0.1 → v0.2，对 codex 第 1 轮 7 条最小清单）

| # | 上轮意见 | 本版回应 |
|---|---|---|
| 1 | §4.1 固定流程与主聊天现状不一致（context_notice/摘要游标/assistant 占位/thinking 解析/取消/崩溃重入未定义） | 重写 §4.1：逐步定义精确时序（含占位消息、notice、摘要持久化时机、thinking delta 契约、取消绑定、崩溃/重入/错误落盘语义），见 §4.1a 全序表 |
| 2 | 事件类型覆盖不足，无法替代 onTrace 反解析+三段式审计；ArkTS 判别联合有编译风险；订阅者异常未隔离 | §4.2 重写：具名 interface + `kind: string` 公共字段 + 显式 switch（不用 TS 判别联合）；补 thinking_update/tool_execution_start/run_cancelled/审计终态字段；补 ChatReactAgent 结构化回调改造（§4.2a）；订阅者异常隔离规则 |
| 3 | 图片契约错误：ctx.imageDataUrls 已是 data URL，prompt 又按 URI 二次编码 | §4.4 重写：全链路统一 **data URL 契约**，编码只发生在 UI 边界一次；ask_sub_agent 直传不重编码 |
| 4 | 实例生命周期/并发/registry 未定义；转发与直聊共用 session 但 audit 按 run 独立未闭合 | 新增 §4.6：registry 生命周期、实例复用、busy 互斥、session 共用 + audit per-run 语义（保留 running/finish/fail/写失败/孤儿跳过） |
| 5 | P1 一步删 Runner 改五处，无法独立构建 | §5 重写：P1 通过 adapters/agent 接入 agent-core Runtime；旧执行器已删除 |
| 6 | P2 直接动 Index 4300 行回归风险高 | P2 拆两步：先抽 ChatOrchestrator 中间层（行为不变），再切 adapter |
| 7 | O2 fake CloudModelClient 不可直接落地（具体 class） | §4.7 新增 CloudModelPort 具名接口 + 生产适配器；O2 关闭，验收含 fake 流式/thinking/tool call/取消 |
| — | 每期验收缺自动化最小项 | §5 每期补验收清单（冷启动恢复/取消后再发/模型错误/工具 terminal/摘要复用/图片转发/审计写失败） |

## 1. 先说白话：现在的问题是什么

用户在主聊天里发一张午饭照片，期望健康助手把这顿饭记下来；在「智能体」页里点进
健康助手，期望能像聊天一样连续对话、能发图片。现在做不到，不是因为缺功能代码，
而是因为**App 里有两套"跟大模型对话"的逻辑**：

- **主聊天**一套：会话怎么存、上下文太长怎么压缩、图片怎么编码塞进请求、回复怎么
  流式显示——全部写在 `pages/Index.ets`（4300 行）的私有方法里，只有主聊天自己能用。
- **扩展 Agent** 另一套：旧执行器已移除；所有 Agent 通过 adapters/agent 组合
  `[system, user]` 两条消息发给循环。它没有会话概念（聊完就丢）、没有图片入口、
  没有上下文压缩——因为它够不着主聊天那套东西。

用户的要求：**整个 App 只留一个底座**。循环（loop）、上下文（context）、工具
（tools）、记忆（memory）、会话（session）、可观测性，全部收进一个 adapter；
主 Agent 和扩展 Agent 都只是这个 adapter 的**实例**——差异只体现在配置
（system prompt、工具集、记忆存放处、会话命名空间），不体现在代码路径。
参考 pi（earendil-works/pi，原 badlogic/pi-mono）的 agent-core 思路。

## 2. pi 的思路与本项目映射

pi 的核心（读自 `packages/agent/src/types.ts` / `agent.ts`，2026-11）：

| pi 概念 | pi 做法 | 本项目映射 |
|---|---|---|
| Agent 类 | 持有 state，暴露 `prompt()`/`abort()`/`subscribe()` | `AgentTarget` 类，同样三件套 |
| 事件流 | `AgentEvent` 判别联合，UI/日志全是订阅者 | `AgentEvent`（ArkTS 具名 interface + kind 字段，§4.2） |
| transcript | 消息数组即会话，自定义消息经 convertToLlm 转换 | 复用 `ChatMessage`（kind=chat/task_trace/context_notice/voice）；现有 buildCloudContextMessages* 即 convertToLlm |
| session 持久化 | coding-agent 层 JSONL 落盘 | 复用 `ChatSessionStorage`（JSON 落盘），按 agent 命名空间隔离 |
| transformContext hook | 请求前裁剪/压缩 | 现有压缩管线（ChatContextBudget + Index summary 逻辑）搬进 AgentContextComposer |
| before/afterToolCall hooks | 拦截、审计、改写 | 扩展 Agent 审计改事件订阅者（§4.2/§4.6） |
| systemPrompt 动态组装 | transcript 头部 system message | 每轮实时拼（画像/路由块），收进 spec.systemPromptProvider |
| 工具 | AgentTool：schema/execute/terminate | 现有 `ChatTool` 已同构，不重造 |
| steering/followUp 队列 | 运行中注入 | **本期不做**，接口预留 |
| 并行工具执行 | toolExecution: parallel | **不做**，保持串行 |
| 扩展 Agent | 扩展/另开实例 | 扩展 Agent = 另一个 adapter 实例；Agent 间通过工具转发 |

**不采纳**（ArkTS/规模原因）：declaration merging、泛型工具参数、thinkingLevel
抽象（enableThinking 布尔够用）、Model 抽象层（CloudModelConfig 够用，
但模型客户端抽 CloudModelPort 接口，见 §4.7）。

## 3. 目标 / 非目标

**目标**
1. 新目录 `adapters/agent/`：一个 `AgentTarget` 类 + 事件类型 + 实例配置（spec）。
2. 扩展 Agent 完整迁移到 adapter：多轮会话持久化（沙箱内 sessions）、图片输入、
   审计/记忆变成事件订阅者——补齐用户两个抱怨（多轮、图片）。
3. 主聊天迁移到 adapter：上下文组装、循环调用、流式渲染、取消、持久化全部走
   adapter 事件，Index 只留 UI 状态映射。
4. 可观测性：hilog + trace + 审计统一从事件流出；新增 Agent = 写一份 spec +
   订阅事件，不改 adapter。
5. 每阶段构建绿、装机可测，不搞大爆炸重构。

**非目标（本期不做）**
- steering/followUp 运行中注入（预留接口）
- 并行工具执行
- 会话树/分支/rewind
- 语音、TTS、数字分身等主聊天周边迁移（保持现状，只动消息主链路）
- 分享面板"转给 Agent"占位（另行排期）

## 4. 架构

```
utils/CloudModelClient.ets      ← 模型层（不动；外面包 CloudModelPort 适配器）
utils/ChatReactAgent.ets        ← 循环层（改造：字符串回调→结构化回调，§4.2a）
utils/ChatToolRegistry.ets      ← 工具层（不动）
utils/ChatSessionStorage.ets    ← 会话存储（不动，按命名空间复用）

adapters/agent/                        ← 新底座
  AgentTargetTypes.ets         事件/spec/依赖 全部具名类型
  AgentTarget.ets              AgentTarget 类（唯一入口）
  AgentEventLog.ets             事件→hilog 通用订阅者
  AgentContextComposer.ets      systemPrompt 组装 + 上下文压缩（transformContext）
  AgentImageEncoder.ets         图片 URI→jpeg dataURL（从 Index 抽出，UI 边界唯一编码点）
  CloudModelPort.ets            模型端口接口 + CloudModelClientAdapter（生产实现）
  AgentTargetRegistry.ets      id→实例注册表（生命周期见 §4.6）

实例：
  主聊天   = AgentTarget(mainSpec)    session=ChatSessionStorage 全局命名空间,
                                        tools=query_events+ask_sub_agent+…,
                                        memory=datamanager 画像（只读注入 prompt）,
                                        压缩=开, 流式=开
  健康助手 = AgentTarget(healthSpec)  session=沙箱 sessions/, tools=save/recall_memory,
                                        memory=沙箱 memory.json, 压缩=截断式(D6)
  旅游助手 = AgentTarget(travelSpec)  同上 + save_trip
  ask_sub_agent 工具 = registry.get(id) → target.promptWithImageDataUrls(task, dataUrls)
```

### 4.1 AgentTarget 类（对外唯一 API）

```ts
export class AgentTarget {
  constructor(spec: AgentSpec, deps: AgentDeps)
  // deps: modelPort(CloudModelPort), storage, filesDirProvider, configProvider
  prompt(text: string, images?: AgentImageAttachments): Promise<AgentRunResult>
  // images 契约见 §4.4：{uris} 或 {dataUrls} 二选一
  abort(): void                    // 取消进行中的 run
  subscribe(listener: AgentEventListener): () => void
  get isBusy(): boolean
}
```

#### 4.1a prompt() 精确时序（全 App 唯一对话执行路径）

与现有主聊天链路（Index.sendCloudChatMessage + prepareCloudChatContext）逐项
对齐后的固定顺序。`S` = sessionStore，`E` = emit 事件：

| 步 | 动作 | 失败/分支语义 |
|---|---|---|
| 0 | busy 检查：`isBusy` 为真直接 throw（重入保护，§4.6）；置 busy=true，分配 runId；**快照本轮运行参数**：enableThinking=spec.enableThinking 且（主实例）本轮开始时读一次 UI 的 deepThinking 开关（chatDeepThinkingEnabled 现状语义：轮中切换不影响本轮）、流式节流定时器组初始化（归 adapter 持有的运行态，见步 6 注） | — |
| 0' | 图片附件处理（§4.4）：入参含 uris 时→`S.adoptImages(uris)`（无 sessionId 参数——会话归属封装在 store 实例内，主 store 绑定 activeSessionId，子 store 绑定沙箱）归档得 adoptedPaths→`AgentImageEncoder.encodeUri` 逐个编码得 dataUrls；入参含 dataUrls 时（ask_sub_agent 转发）→直接用，adoptedPaths=[]（转发不重复归档；子会话用户消息 imagePaths 留空，文本注明"[图片随主会话转交]"）。**uris 与 dataUrls 显式互斥：同时传入或图片数组含空串→直接 throw 拒绝** | 编码失败（坏 URI）→走步 9 错误路径，错误消息指明第几张图失败 |
| 1 | **会话存在性校验**（S.sessionExists()，主实例=现状"发起会话已不存在"校验；子实例恒真）→创建用户消息（imagePaths=adoptedPaths，data URL 不入 transcript）并 `S.appendUser` | 校验失败/append 失败→throw，busy 复位，不落 assistant |
| 2 | E `agent_start` | — |
| 3 | `systemPromptProvider()` 实时拼 system prompt | provider 抛错→走步 9 错误路径 |
| 4 | transformContext：加载历史→压缩判定。**摘要与游标的持久化时机=压缩真正发生后、发起模型请求前**（S.updateSummary(summary, untilMessageId, count)，与现状 updateChatContextSummaryForSession 一致）；若产生新压缩→E `context_compressed`，且由**订阅者**（主聊天 UI 订阅者）写 context_notice 消息——adapter 本体不写 notice（子 Agent spec 无 notice 订阅者，天然不写） | 摘要模型调用失败→沿用旧摘要继续（现状行为），不中断 |
| 5 | 组装本轮消息（system + 压缩后历史 + 当前用户消息多模态 content）；**创建 assistant 占位消息并 S.appendAssistant(空内容)**（与现状一致：占位先落盘） | — |
| 6 | E `turn_start`；调 ChatReactAgent.run，桥接结构化回调（§4.2a）：content delta→thinking 状态机分离→E `message_update`/`thinking_update`；tool start/end→E `tool_execution_*`；每次迭代前检查 aborted 标志（beforeIteration，现状语义）。**流式节流持久化**：message_update 同时喂 adapter 内部节流器（现有 scheduleCloudStreamMessageUpdate 语义：节流合并写 S.updateAssistant，防止每 delta 落盘）——节流器是 adapter 运行态私有件，取消/错误/正常结束时都必须 flush-or-clear（步 7/8/9） | — |
| 7 | 循环正常结束：先 flush 节流器，再以终稿内容（流式有 delta 用渲染合并结果，否则用 result.content）**S.updateAssistant(终稿+trace+thinking)**（立即最终持久化，现状 finishCloudStreamMessageUpdate 语义）；E `turn_end`、E `agent_end{content, finishReason, iterations, toolCallCount}`；busy 复位；返回 AgentRunResult | finishReason=tool_terminal 同样走本步（terminal 消息即终稿，现状语义） |
| 8 | 取消路径（abort() 被调）：`modelPort.cancelActiveRequests()` 销毁在途 HTTP + aborted 标志让 beforeIteration 抛错终止循环；clear 节流器；终稿=已流出的部分内容+"（已取消）"（现状 cancelledCloudChatContent 语义）→ S.updateAssistant 立即落盘；E `run_cancelled`、E `agent_end{finishReason:'cancelled'}`；busy 复位；**prompt 以 throw 结束**（调用方区分：catch 里查 finishReason/事件判断取消 vs 错误） | 取消与网络错误区分：aborted 标志为真→取消；否则→错误 |
| 9 | 错误路径：clear 节流器；spec.persistErrorAsMessage 为真→S.updateAssistant('[错误] '+message)（占位已存在则更新，不存在则 append，现状语义）；为假→若占位已创建则删除该占位（子 Agent：不留半截消息，审计记 fail）；E `agent_error{message}`、E `agent_end{finishReason:'error'}`；busy 复位；throw | — |

**崩溃恢复**：进程崩溃后 session 里可能残留空/半截 assistant 占位（现状同样
存在，行为不变）：主聊天加载会话时把 kind=chat 且 content 为空的尾部 assistant
消息按现状渲染（空泡）；子 Agent sessionStore.load 时**丢弃尾部空 assistant
占位**（子会话是滚动单会话，加载即清洗，规则写死在 AgentSessionStore）。
审计侧现状语义保留：running 状态的孤儿审计文件由读取方跳过（§4.6）。

**transcript 字段契约（D1 细化）**：全 App transcript 消息统一用现有
`ChatMessage` 全字段结构（id/role/kind/content/createdAt/trace/thinking/
imagePath/imagePaths/voiceMetadata/collapsed）。主聊天产生全部 kind；子 Agent
会话只产生 kind=chat 的 user/assistant 消息（无 task_trace/notice/voice——
子 Agent UI 不渲染这些 kind，存储结构一致故无需转换层）。convertToLlm
（buildCloudContextMessages*）对两类会话行为一致。

### 4.2 事件（可观测性唯一通道）

**ArkTS 形态**：不用 TS 判别联合。每种事件一个具名 interface，公共字段
`kind: string`（常量导出），消费方对 `AgentEventBase` 读 kind 后显式 switch +
字段窄化转型（`let e = event as ToolExecutionEndEvent`）。先用最小编译样例
（3 个事件类型 + switch）在 P1 第一步验证 ArkTS 严格模式可编译，再铺开全量
（O1 关闭方式）。

```ts
// 公共基字段（每个事件 interface 都显式含这四个字段，不用继承）
// kind: string; agentId: string; runId: string; at: number;

AgentEventKind 常量：
  'agent_start' | 'agent_end' | 'agent_error' | 'run_cancelled'
  | 'turn_start' | 'turn_end'
  | 'message_update'      // delta: string（可见文本增量，thinking 已分离）
  | 'thinking_update'     // delta: string（thinking 增量；<think> 标签解析状态机在 adapter 内，订阅者只见分离后的两路 delta）
  | 'tool_execution_start'// toolCallId, toolName, argumentsText
  | 'tool_execution_end'  // toolCallId, toolName, argumentsText, success, terminal, contentPreview(≤512字符截断), durationMs
  | 'context_compressed'  // originalEstimatedTokens, estimatedTokens, retainedRounds, summaryUpdated: boolean

AgentEndEvent 终态字段（审计/UI 共用）：
  content, finishReason('stop'|'tool_terminal'|'limit'|'cancelled'|'error'),
  iterations, toolCallCount, reachedLimit
```

**thinking 契约**：现有 parseChatStreamThinkingDelta 状态机（半截标签缓冲
pendingTag、开闭标签、最终合并）**整体搬入 adapter**（AgentTarget 私有），
订阅者收到的是已分离的 message_update/thinking_update 两路 delta +
agent_end 里的合并终稿——保证现有 UI 行为（折叠 thinking 块）不变。

**订阅者异常隔离**：emit 内部对每个 listener 单独 try/catch，异常只
AppLogger.error（带 agentId/runId/kind），**绝不影响循环与其他订阅者**。
订阅者按注册顺序同步调用；listener 必须是同步函数（异步需求自行 fire-and-
forget 并自理错误）。退订：subscribe 返回退订函数；emit 前拷贝 listener
快照，退订期间的在途 emit 仍会送达旧快照（与 pi 语义一致，规则写明）。

**订阅者清单**：
- 主聊天 UI 订阅者：message_update/thinking_update→流式渲染节流（现有
  ChatStreamDisplayPacer 归订阅者内部）；tool_execution_end→trace 折叠行；
  context_compressed→写 context_notice 消息；run_cancelled/agent_error→UI 状态。
- 子 Agent 审计订阅者（§4.6）：agent_start→audit writeStart（running 落盘）；
  tool_execution_*→writeAppend（结构化，无需反解析）；**agent_end→唯一终态
  提交**（finishReason='error'→writeFail，其余→writeFinish，§4.6 终态唯一性）；
  agent_error/run_cancelled 不写审计终态（只供日志/UI）。**审计写失败
  语义保留**：isPersisted 为假只 AppLogger.error，不中断 run（现状一致）。
- AgentEventLog：全事件→hilog（统一格式 tag=AgentTarget，含 agentId/runId/kind
  + 关键字段；替代散落的 appendCloudLog/dataManagerInfo 中属于对话链路的部分）。

#### 4.2a ChatReactAgent 结构化回调改造（事件的数据源）

现 onTrace 字符串（"工具：X\n参数：…\n结果：…"）信息不足且有格式漂移风险。
改造：RunOptions 增加结构化回调（与现有字符串回调并存，P3 删字符串版）：

```ts
onToolExecutionStart?: (toolCallId, toolName, argumentsText) => void;
onToolExecutionEnd?: (r: ChatToolStructuredEnd) => void;
// ChatToolStructuredEnd = 具名 interface：toolCallId/toolName/argumentsText/
// success/terminal/content（复用现有 ChatToolExecutionResult 已有字段）+ durationMs
```

ChatReactAgent 内部在 executeToolCall 前后调用（计时用 Date.now 差值）。
adapter 桥接成事件时：**contentPreview = content 前 512 字符截断（复用现有
AgentAudit.contentPreview 函数），不要求循环层新增字段**。
**AgentAudit.parseTraceLine 反解析在 P1 兼容层
期间保留，P3 随 Runner 一起删除。**

### 4.3 AgentSpec（实例差异全在配置）

```ts
export interface AgentSpec {
  id: string;                     // 'main' | 'health' | 'travel'
  displayName: string;
  systemPromptProvider: () => string;
  createTools: (env: AgentToolEnv) => ChatTool[];
  sessionStore: AgentSessionStore;
  contextPolicy: AgentContextPolicy;   // 'summary'(主:压缩+摘要) | 'truncate'(子:截断最旧轮) | 'none'
  streamReply: boolean;
  enableThinking: boolean;
  maxIterations: number;
  maxTokens: number;
  persistErrorAsMessage: boolean;
}

export interface AgentSessionStore {
  loadHistory(): ChatMessage[];             // 子实现加载时清洗尾部空占位（§4.1a）
  sessionExists(): boolean;                 // 步 1 校验（主=现状会话存在性检查；子=恒真）
  adoptImages(uris: string[]): Promise<string[]>;  // 归档图片 URI→本地持久路径（§4.4；主=ChatSessionStorage.adoptImageForSession，子=沙箱 assets/ 复制）
  appendUser(message: ChatMessage): void;
  appendAssistant(message: ChatMessage): string;   // 返回 messageId（占位）
  updateAssistant(messageId: string, content: string, trace: string[], thinking: string): void;
  deleteMessage(messageId: string): void;          // 子 Agent 错误路径清占位用
  updateSummary?(summary: string, untilMessageId: string, count: number): void; // 仅 summary 策略实例实现
  clear?(): void;                                   // 子 Agent"清空对话"
}
```

- 主实现 = ChatSessionStorage 委托（多会话由 UI 层选择 activeSessionId 后
  绑定到 store 实例）；子实现 = AgentSessionStore（沙箱 sessions/main.json，
  滚动单会话，轮数上限 40 轮超出丢最旧（O4 关闭：UI 提供"清空对话"）。
- 现有 AgentModule 的 RuntimeSpec/tools 与共享设施由 Agent module adapter 装配
  （领域模块自身返回 RuntimeSpec；共享 memory 工具由通用装配层
  createTools 注入，adapter 不感知沙箱细节）。

### 4.4 图片（adopt + data URL 契约，闭环版）

**两种入参形态，adapter 内部分支处理（步 0'）：**

```ts
export interface AgentImageAttachments {
  uris?: string[];        // 本地 URI（picker/相机/分享来的原始图）——UI 边界传这个
  dataUrls?: string[];    // 已编码 jpeg data URL——仅 ask_sub_agent 转发传这个
}
```

- **uris 路径（主聊天发送 / AgentsPage 发送）**：adapter 依次
  ① `S.adoptImages(uris)` 归档（**无 sessionId 参数**——会话归属封装在
  store 实例内部：主实现构造时绑定 activeSessionId（会话切换即换绑/重建
  store），委托现 `ChatSessionStorage.adoptImageForSession`；子实现绑定沙箱，
  复制到沙箱 `assets/`）；
  ② 对 adopted 路径逐个 `AgentImageEncoder.encodeUri`（现
  Index.imageUriToJpegDataUrl 原样搬出）得 dataUrls；
  ③ 用户消息 imagePaths=adoptedPaths 落 transcript（供 UI 缩略图与会话重载
  回看），dataUrls 只用于本轮请求与工具透传，不落盘（体积，现状一致）。
  **归档失败=发送失败**（步 0' 错误路径），不允许"图丢了消息照发"。
- **dataUrls 路径（ask_sub_agent 转发）**：直接用于多模态 content 与
  `ChatToolExecutionContext.imageDataUrls`，**零重编码零再归档**（图已在
  主会话归档过；子会话用户消息 imagePaths 留空，文本注明"[图片随主会话转交]"）。
- 多模态 content 组装=现 chatCloudUserContentWithImages 逻辑收编。
- 主聊天历史轮图片不进模型上下文（现状 attachCurrentImages 只注入当前轮），
  adapter 保持该策略。
- AgentsPage 输入栏加图片按钮：取图通道复用 Index 现有 picker（选图 URI 经
  回调传回页面），页面把 **uris** 交给 prompt（adopt+编码全在 adapter 内，
  UI 不碰编码）；气泡渲染 imagePaths 缩略图（复用 ChatMessageList 图渲染
  Builder）。

### 4.5 ask_sub_agent 变成实例转发

```ts
execute: async (argsText, ctx) => {
  let target = registry.get(agentId);            // AgentTargetRegistry
  if (target === null) return errorPayload('未知的子智能体');
  if (target.isBusy) return errorPayload('该子智能体正在处理其他任务');
  // data URL 直传（ctx.imageDataUrls 已是编码后形态，零重编码，§4.4）
  let result = await target.prompt(task, { dataUrls: ctx.imageDataUrls });
  return stringify({ok:true, agent_id, answer: result.content, run_id: result.runId});
}
```

- 转发的任务与用户在智能体页直聊的内容**写入同一个子会话**（沙箱
  sessions/main.json）——记忆/会话连续；但**每次 prompt 一个独立 runId、
  独立审计文件**（audit 粒度=run，不是 session，与现状一致）。
- 并发互斥：同一实例 isBusy 时转发直接返回错误载荷（不排队——现状也是
  单飞；主 Agent 循环会把错误呈现给用户）。
- 工具直接调用 Agent target，统一进入 agent-core Runtime。

### 4.6 实例生命周期 / 并发 / 审计一致性

- **Registry**：`AgentTargetRegistry` 在 Agent initialization 创建并持有
  （生命周期=App 进程）；main 实例在 P2 由 ChatOrchestrator 创建后注册。
  registry 只做 id→实例映射 + list，无跨实例写入口（与现 AgentRegistry
  只读纪律一致）。
- **实例复用**：每个 agentId 一个常驻实例（不 per-run 重建）；实例无状态
  字段跨 run 泄漏——busy 标志、当前 runId、abort 标志在每次 prompt 开始
  复位/分配（步 0），结束（含异常）必复位 busy（finally）。
- **并发规则**：单实例串行（busy 互斥，见 §4.5）；不同实例可并行
  （主聊天等 ask_sub_agent 返回时自身 busy，子实例另开 run——两者
  runId/审计/事件流各自独立，事件带 agentId 区分）。
- **审计语义保留**（现 AgentAdapter/AgentAudit 契约逐条映射）：
  - running 三段式：agent_start 时 audit.start() 先落盘 running 记录→
    agent_end 时 finish（终态+统计）→ agent_error 时 fail；
  - 崩溃孤儿：running 记录残留，读取方（AgentsPage/overviews）按现状跳过；
  - toolCallsComplete：结构化事件来源后恒真（不再有 trace 解析失败路径），
    字段保留、P3 评测断言改为验证"事件与 toolCalls 一一对应"；
  - systemPromptSha256/registeredTools/memoryEntryCount/userMessage/model：
    审计订阅者在 agent_start 时从 spec/env 读取（与现 Runner 相同来源）；
  - 写失败：isPersisted 假→AppLogger.error，不中断（现状一致）；
  - eval-* 前缀审计文件排除逻辑不变（评测 run 用独立 runId 前缀）。
- **审计 owner 唯一性不变量（P1 双路径防双写）**：一次 run 恰好绑定一个
  审计写入方。规则：
  - adapter/adapter 路径（ask_sub_agent 转发 + AgentsPage 直聊）：审计 owner
    = adapter 的审计事件订阅者；**构造 adapter 实例的 spec 装配处绝不给
    Runner 内联审计留调用点**——adapter 是"薄壳"：直接调 `instance.prompt()`，
    不经过 Runner.run（Runner 的内联审计代码只在 Runner.run 里执行，不被
    adapter 触达即不双写）；
  - 评测通过 Runtime contract tests 覆盖，不再保留旧执行器评测路径
    审计照常，且评测 runId 用 `eval-` 前缀（现状机制），与生产 run 天然隔离；
  - 结构性保证：`AgentRuntimeTarget` 只依赖 agent-core Runtime（它只依赖
    AgentTarget），Runner 也不 import adapter——两条路径无共享审计写入代码，
    "双写"在依赖图上不可能；
  - P1 验收断言：每次转发/直聊 run 后，沙箱 audit/ 目录恰好新增一份文件且
    终态非 running（node adapter 断言 + 真机 ls 抽查各一次）。
- **AuditWriter 可注入接口（写失败语义可测，替代只读目录方案）**：
  ```ts
  export interface AuditWriter {
    writeStart(record: AgentAuditRecord): boolean;    // running 首次落盘
    writeAppend(record: AgentAuditRecord): boolean;   // trace/toolCall 增量落盘
    writeFinish(record: AgentAuditRecord): boolean;   // 终态落盘（finish/fail 同一入口，record.finishReason 区分）
    writeFail(record: AgentAuditRecord): boolean;     // 异常终态落盘
  }
  ```
  任一方法返回 false（写失败）：审计订阅者只 AppLogger.error + 置
  isPersisted=false，**绝不影响 run 结果**（现状语义）。
  生产实现=沙箱文件写（现 AgentAudit 落盘逻辑拆到 writer）；评测/验收用
  `FailingAuditWriter`（构造时指定哪些阶段返回 false）。真机验收只做真实
  filesDir 烟测（正常写入路径），失败语义由 node adapter + FailingAuditWriter
  证明——不依赖鸿蒙沙箱改权限。
- **审计终态唯一性（第 3 轮阻断 2 修复）**：一次 run 的终态审计**只由
  `agent_end` 事件提交一次**（finishReason 映射：'error'→writeFail，其余→
  writeFinish）；`agent_error`/`run_cancelled` 事件只做日志与 UI，审计订阅者
  对其不写终态。审计终态映射逻辑集中在**一个订阅者函数**内，防止多处提交。

### 4.7 CloudModelPort（模型端口，O2 关闭）

```ts
export interface CloudModelPort {
  chatCompletion(options: CloudChatCompletionOptions): Promise<CloudChatCompletionResult>;
  chatCompletionStream(options: CloudChatCompletionOptions,
    callbacks: CloudChatCompletionStreamCallbacks): Promise<CloudChatCompletionResult>;
  cancelActiveRequests(): void;
}
```

- 生产实现 `CloudModelClientAdapter implements CloudModelPort`：三方法逐一
  委托 CloudModelClient 实例（组合不继承——ArkTS 下继承具体类覆盖方法不作
  先验假设，直接规避）。
- adapters/agent/ChatReactAgent 依赖 CloudModelPort 而非具体类。
- 评测 fake：`ScriptedModelPort implements CloudModelPort`——按脚本返回
  预设结果（含 toolCalls/流式 delta 切片/thinking 标签文本/可触发取消的
  永不 resolve + cancelActiveRequests 置标志），替代 ScriptedLoop 的循环级
  替身；评测覆盖 loop 全链路（比 ScriptedLoop 等价范围更大）。
  ScriptedLoop 保留到 P3 删除。
  **一致性约束（关键）**：同一脚本步骤必须同时驱动两个方法——
  `chatCompletion` 直接返回该步完整结果；`chatCompletionStream` 把同一步的
  content 按 delta 切片经 callbacks.onContentDelta 回调后返回**同一个**结果
  对象。这样 ChatReactAgent.requestCompletion 的 stream/非 stream 分叉
  （由是否提供 onContentDelta 决定）在 fake 下走的是同一脚本数据源。
- **验收**（P1）：在 node adapter（tools/build_*_adapter.py 现有打法）编译+实跑：
  ① fake 流式 delta；② thinking 标签分离；③ tool call 循环；
  ④ 取消（cancelActiveRequests 后 prompt 以 cancelled 终态结束）；
  ⑤ **流式/非流式一致性**：同一脚本分别经 stream=true / stream=false 两条路径
  跑，断言最终 content / finishReason / toolCalls 序列**逐字段相等**
  （证明 fake 未因分叉产生行为差异，O2/D 真正关闭）。

## 5. 迁移分期（每期独立构建绿+装机可测）

**P0 ArkTS 事件形态探针（半天）**
- 最小编译样例：3 个具名事件 interface + kind switch + as 窄化，进
  assembleHap 验证 ArkTS 严格模式可编译（O1 实证关闭）。样例并入 P1 正式代码。

**P1 adapter 核心 + 扩展 Agent 接入（统一 Agent 模块，不引入旧入口）**
- 新建 adapters/agent/ 7 文件（§4 清单，含 AuditWriter 接口）+ ChatReactAgent
  结构化回调（并存）+ AgentSessionStore + AgentsPage 聊天改走 adapter
  实例（多轮持久化+图片输入）。
- **旧执行器已删除**：`AgentRuntimeTarget` 是唯一生产执行目标
  （薄壳：保持 ask_sub_agent 原调用签名，内部**直接调
  `instance.prompt()`，不经过 Runner.run**，§4.6 owner 不变量）；
  ask_sub_agent 切到 adapter。审计写入方=adapter 审计事件订阅者
  （FailingAuditWriter 可注入）；Runner 内联审计只在评测路径执行。
  依赖图纪律：adapter 不 import Runner，Runner 不 import adapter。
- 验收（真机）：
  ① 智能体页多轮聊天，杀 App 重进会话仍在；
  ② 智能体页发饮食照片→健康助手记录（save_memory+session 图片消息，
  图片经 adopt 归档到沙箱 assets/）；
  ③ 主聊天发饮食照片→ask_sub_agent 转发→子会话与审计各有记录，data URL
  无二次编码（hilog 核对）；
  ④ node adapter：fake 五条实跑通过（流式/thinking/tool call/取消/
  流式非流式一致性，§4.7）；
  ⑤ 审计唯一性：每次转发/直聊 run 后沙箱 audit/ 恰好新增一份文件且终态
  非 running（node 断言+真机 ls 抽查）；
  ⑥ 自动化最小项（node adapter）：模型错误→子会话无半截占位+审计 fail；
  FailingAuditWriter 指定阶段写失败→run 照常完成+isPersisted=false+仅
  error 日志；busy 互斥→并发转发返回错误载荷。

**P2 主聊天迁移（两小步，各自构建绿）**
- P2a：抽 `ChatOrchestrator`（pages/chat/）——把 sendCloudChatMessage/
  prepareCloudChatContext/attachCurrentImages/stream 定时器组**原样搬移**
  （不改行为，Index 只留调用与 UI 状态映射）。装机回归主聊天全功能。
- P2b：ChatOrchestrator 内部切换为 mainSpec adapter 实例 + UI 订阅者
  （流式渲染/trace/notice/取消映射）；ChatOrchestrator 对 Index 的接口不变。
- 验收（真机回归清单）：流式+thinking 折叠、取消后再发送、取消与网络错误
  区分呈现、压缩触发+notice+摘要复用（二轮对话验证游标）、图片发送、
  会话切换/删除/重命名/置顶、task_trace 折叠、语音消息渲染、冷启动恢复
  （半截占位空泡现状行为）、模型错误落盘'[错误]'。

**P3 清理与评测迁移**
- 已删除旧执行器、ScriptedLoop、onTrace 字符串回调和 parseTraceLine；
  评测全量迁 ScriptedModelPort；AgentEventLog 覆盖对话链路全部 hilog；
  SYSTEM_STATUS.md/skill 档案更新；node adapter 回归全绿。

## 6. 关键决策记录

- **D1 transcript=ChatMessage 全字段**（v0.2 细化：子会话同结构、只产
  kind=chat；无转换层；字段契约见 §4.1a）。
- **D2 复用 ChatReactAgent 作循环**：adapter 是其上层装配器；循环层只做
  结构化回调增强，不改循环语义。
- **D3 会话命名空间隔离**：主=全局 sessions（现状），子=沙箱 sessions/；
  子会话不进主聊天会话列表。
- **D4 审计=事件订阅者**：三段式/孤儿/写失败语义逐条保留（§4.6）。
- **D5 不做运行中注入**：abort 保留（绑定 modelPort.cancelActiveRequests +
  aborted 标志双通道，§4.1a 步 8）；busy 互斥防重入。
- **D6 上下文策略分档**：主=summary（现有压缩管线原样收编）；子=truncate
  （40 轮上限丢最旧，不调摘要模型）。
- **D7 模型端口**：CloudModelPort 组合适配，不继承具体类（§4.7）。

## 7. 开放问题

- O1 事件 ArkTS 形态 → **P0 探针实证关闭**（§5 P0）。
- O2 评测迁移 → **CloudModelPort + ScriptedModelPort 关闭**（§4.7），
  P1 验收含四条 fake 实跑。
- O3 主聊天重入/取消竞态 → §4.1a 步 0/8 + busy finally 复位关闭；P2 验收
  含"取消后再次发送"。
- O4 子会话容量 → 40 轮截断 + UI 清空入口关闭（§4.3）。
- O5 Index 大文件回归风险 → P2 拆 a/b 两步 + ChatOrchestrator 中间层关闭（§5）。
- （新）O6 P2a 搬移 4300 行文件中 ~600 行私有方法的依赖梳理（@State 字段
  归属：哪些随 orchestrator 走、哪些留 Index 由订阅者回写）——P2a 开工前
  出字段清单再动手，不边搬边定。

## 8. 实施注意清单（codex 第 3 轮原文收录，编码时逐条遵守）

- 每个 run 只能有一个审计 owner，且只能有一次终态提交。
- `agent_end` 必须在正常、取消、错误三条路径都唯一发出；审计终态映射集中在一个订阅者函数内。
- `AuditWriter` 必须显式区分 start、append、finish、fail；所有 false 返回都只能记录错误、置 `isPersisted=false`，不得影响 run 结果。
- `AgentSessionStore` 的 `adoptImages` 签名在接口、主实现、子实现、adapter 调用处完全一致。
- `uris` 与 `dataUrls` 必须显式互斥：同时传入或都为空时直接拒绝。
- `dataUrls` 转发路径禁止重新编码、禁止再次归档；`uris` 路径必须先归档，归档失败不得继续发送。
- `deepThinking`、节流器、abort 标志、runId 必须按 run 初始化，并在 `finally` 中清理。
- 节流器在正常结束和取消路径必须 flush，在错误路径必须 clear。
- adapters/agent 只调用 agent-core Runtime，不存在旧 Runner 依赖。
- `Runner` 不得 import adapter；`eval-` runId 只能用于评测路径。
- P1 每个直聊/转发 run 都要断言：恰好一份审计文件，且最终状态不是 `running`。
- 流式与非流式 fake 必须读取同一脚本步骤，并逐字段比较 `content`、`finishReason`、`toolCalls`。
- `contentPreview` 只能由现有截断函数生成，不在循环层重复实现。
- ArkTS 事件类型先通过 P0 最小编译探针，再扩展全量事件。

> 注：清单第 5 条"都为空时直接拒绝"按语义修正为——**无图是合法调用**
> （纯文本 prompt），拒绝的只是"uris 与 dataUrls 同时非空"或"数组含空串"；
> §4.1a 步 0' 已按此写。此为本清单与正文的唯一解释性偏差，以正文为准。

## 9. 总体架构与架构验收标准（v0.5）

### 9.1 分层与依赖方向

统一底座采用 **TS 核心 Runtime + ETS 平台适配 + ETS UI/业务装配**：

```text
UI -> ViewModel -> AgentService/UseCase -> TS AgentRuntime
                                                     |
                                                     v
                                                   Ports
                                                     ^
                                                     |
                                      ETS HarmonyOS Platform Adapters
```

- `agent-core` 只使用 TypeScript、领域类型和端口接口，不依赖 ETS、HarmonyOS API、UI 或全局单例。
- ETS 适配器实现 `ModelPort/FileStore/Clock/Crypto/Permission/Logger/Metrics/Trace` 等端口。
- UI 不直接访问 Adapter、Session、Memory、文件或工具注册表。
- Agent Tool 与 UI 通过同一个 `AgentService` 复用业务规则。
- `AgentRuntime` 拆分为 `AgentLoop`、`AgentContextComposer`、`PluginHost`、`RunController` 和 `ResourceScope`。

推荐目录：

```text
main/ets/
  agent-core/                 # 纯 TS，平台无关
    runtime/ loop/ context/ ports/ events/ errors/
  agent-plugins/              # 纯 TS 插件协议与通用插件
    memory/ audit/ mcp/ policy/ replay/
  domain/                     # 纯 TS 领域规则和模型
  platform/                   # ETS HarmonyOS 适配器
  agents/                     # ETS AgentModule、Service、Tools、ViewModel、Page
  ui/                         # 通用 UI
```

### 9.2 AgentModule 与状态隔离

每个 Agent 通过 `AgentModule` 接入，模块只需提供 manifest、service、runtime spec、plugins 和 UI descriptor。
Adapter 实例按 `AgentScope` 创建，不能作为跨用户或跨 Agent 的全局可变实例。

每个 run 都创建不可变 Scope，绑定 `agentId/userId/sessionNamespace/memoryNamespace/auditNamespace/runId/traceId/parentRunId/permissionScope`；Runtime 事件从 Scope 自动补齐 traceId 和 parentRunId。
Session、Memory、Audit、Trace、Checkpoint、临时文件和子任务必须从 Scope 派生，禁止插件访问其他 Agent 的 namespace。

### 9.3 插件、编排和资源治理

插件生命周期统一为：`beforeRun -> beforeContext -> beforeTool -> afterTool -> afterRun/onError -> dispose`。
每个插件声明超时和失败策略（`fail-open` 或 `fail-closed`）。模型、工具、插件、MCP、子 Agent 分别配置 timeout、重试、熔断和 bulkhead。

运行控制必须支持 `start/pause/resume/cancel/retry`，并使用版本化 `Checkpoint/ResumeToken/ChunkPlan`。模型调用可注入 `CircuitBreaker`，在连续失败后进入 open/half-open 状态，避免重试风暴。所有 timer、stream、abort controller、plugin handle 和 child run 都由 `ResourceScope` 在 `finally` 中释放。

### 9.4 可观测、回放与安全

所有事件使用版本化 `EventEnvelope`，至少包含 `eventId/traceId/spanId/parentRunId/agentId/runId/seq/at/payloadVersion`；Runtime 已自动生成 eventId、seq 和 schemaVersion，sink 可据此去重和排序。
事件同时可投递给 Log、Metrics、Trace、Alert、Audit 和 Recorder sink；敏感信息在进入 sink 前统一脱敏。

RunRecorder 保存 prompt hash、manifest/plugin/tool 版本、模型请求响应、工具输入输出、clock/id seed 和 checkpoint schema version；ReplayModelPort 可复现同一 run。当前默认生产配置使用 NoopRunRecorder，录制器通过运行时依赖注入，接入持久化实现时必须执行脱敏、权限和生命周期策略。

权限通过 `CapabilityPolicy + ToolPermission + SandboxPort + SecretRedactor` 实现，MCP 和子 Agent 默认 deny。

### 9.5 架构验收标准

以下标准是合并和发布门禁，不以“代码存在”作为通过，必须有测试或运行证据：

| 目标 | 验收证据 |
|---|---|
| 职责清晰、单一职责 | TS Runtime、Loop、Context、PluginHost、Service、ViewModel 可独立替换；UI 无直接文件/Session/Memory 调用 |
| 高内聚、低耦合 | TS core 无 ETS 依赖；依赖方向检查通过；Agent Tool 与 UI 共享 Service |
| 可复用 | 同一 Runtime 至少运行 main/health/travel 三种 Agent |
| 可维护 | 新 Agent 不修改 Runtime；模块 manifest、版本和依赖可查询 |
| 可扩展 | 新 Agent 只新增 Module/Service/UI/Plugins 和一次注册 |
| 可测试 | TS core 可使用 fake ports 独立单测；Adapter 不需要真机即可覆盖 loop、取消、工具和错误 |
| 可观测 | 每个 run 有完整 trace 链路、指标、结构化日志和告警事件；敏感字段不出 sink |
| 配置驱动 | prompt、tools、plugins、MCP、权限、重试、并发和上下文策略来自 versioned spec |
| 状态隔离 | 并发 Agent、并发 user、并发 run 的 session/memory/audit/files 无交叉污染 |
| 可控编排 | retry、pause/resume、cancel、checkpoint、chunk plan 有自动化测试；禁止无限重试 |
| 容错与故障隔离 | 单个 tool/plugin/MCP/child Agent 失败不会拖垮其他 run；错误包含 code/retryable/userMessage |
| 资源自治 | 取消、错误、正常结束后 timer/stream/plugin/child run 资源归零 |
| 可移植、适配中立 | 替换 Model/File/Clock/Permission adapter 后 TS core 测试结果一致 |
| 回放与快照 | 录制的 run 可通过 ReplayModelPort 得到确定性结果；snapshot/checkpoint 可恢复 |
| 安全与权限 | 默认 deny、路径沙箱、secret 脱敏、memory 授权和 MCP 权限有拒绝测试 |
| 标准化集成 | AgentModule contract test、fake adapter、CI 构建和依赖方向检查可自动执行 |
| 向前兼容 | 旧 session/event/checkpoint 可 migration；未知事件字段可忽略 |
| 确定性 | 固定 clock/id/model replay 后 content、tool sequence、finishReason 一致 |
| 低接入成本 | 新 Agent 有模板、manifest 校验、`AgentModuleRuntimeFactory` 自动生成 Runtime/Spec/Service/UI bundle，能力缺失和参数错误提供友好 typed error |
| 性能与并发 | global/user/agent semaphore、队列、backpressure、busy/cancel 语义有压测和边界测试 |
| MCP 工具契约 | provider id/version 唯一、工具名非空且跨 provider 不重复；冲突在运行前失败并带 provider 诊断信息 |

### 9.6 迁移门禁

P0：TS ports/types/scope/errors/events/resource scope 可独立编译和单测。

P1：现有 Adapter 拆出 Runtime/Loop/Context/PluginHost，子 Agent 保持行为不变。

P2：主聊天切换到 `MainAgentModule`，`Index.ets` 只保留 UI 和 ViewModel 接线。

P3：Memory/Audit/Permission/MCP 插件化，健康和旅行 Agent 完成 Service/UI 分离。

P4：删除旧执行器；个人记忆已统一为 `PersonalMemoryAgentService`，通过 agent-core Runtime 执行。

P5：补齐 replay、checkpoint、retry、限流、migration、CI contract tests，全部验收标准通过后才移除兼容层。

### 9.7 当前实现状态（2026-11-23）

架构收口的逐项状态以 `docs/ArchitectureClosureGoal.md` 为唯一跟踪入口；
`SYSTEM_STATUS.md` 只保留基线和验证摘要，避免三份文档出现相互矛盾的 gap 状态。

已完成：TS Runtime/Loop/Context/PluginHost、不可变 AgentScope、Memory/MCP/Checkpoint/Retry/Concurrency 端口、模型 timeout 与 CircuitBreaker、可隔离的多事件 sink、主 Agent 与 health/travel 扩展 Agent 的 Runtime 接入、旧 LegacyRunner/LegacyLoop/AgentTarget 执行器删除，以及 `devecocli build --build-mode debug` 构建验证。

当前工作树静态扫描确认 `entry/src/main/ets/agent-core` 不依赖 `.ets`、页面、utils 或 adapter 适配层；设备测试因当前环境无连接设备，尚未执行 Hypium 真机用例。

2026-11-19 增加虚拟器回归证据：`Mate 90 Pro (127.0.0.1:5555)` 可安装并启动应用；首页、聊天页、深度思考开关、智能体列表（健康助手/旅游助手）均可打开，聊天输入和回复链路可工作。`devecocli verify appanalyzer` 未执行成功，原因是本机未安装 DevEco AppAnalyzer CLI。

已补齐：`FileRunRecorder` 通过 `FileStorePort` 按 audit namespace 持久化 run，并支持 SecretRedactor；`RuntimeMetricsSink` 提供事件和工具计数，均可作为 Runtime event sink 注入。

已补齐：`RuntimeObservability` 已接入主聊天、扩展 Agent、个人记忆 Agent 的 Runtime，
统一装配 Metrics、Trace、Alert，并通过注入的
`FileStorePort` 按 audit namespace 持久化 JSONL trace；写入前统一调用
`SecretRedactor`，底层 sink 和持久化异常不会反向影响 agent run。新增 contract
测试验证脱敏、trace 文件路径、告警和指标同时生效。主 Agent/扩展 Agent 的正式装配
入口仍由各平台启动代码注入该对象，核心层不依赖平台 API；主聊天已使用
`DataManagerFileStoreAdapter` 按会话目录持久化 trace，子 Agent 使用
`SandboxFileStoreAdapter` 持久化到隔离沙箱。

本轮新增：`StaticMcpProvider` 提供可验证的内置 MCP provider 实现，`HttpMcpProvider`
按 MCP JSON-RPC/Streamable HTTP 完成 initialize、tools/list、tools/call、鉴权和
session header，仍通过 `McpToolCatalog` 做 provider/tool 唯一性校验；
`AgentRuntime.pause()` 在迭代边界
请求暂停，复用已保存 checkpoint，`resume()` 从 checkpoint 继续；`ChunkPlan` 和
`BackpressureGate` 提供有界 chunk/backpressure 原语。页面侧已有
`ChatSessionController` 承担 session/service 边界；`ChatOrchestrator` 负责主聊天
Runtime 创建、事件桥接和执行，`MainAgentModule` 负责主 Agent 规格，
`ChatContextComposer` 负责上下文裁剪、摘要游标和超预算计算。Index 仅保留页面状态
映射、工具收集和流式渲染。

当前仅保留需要外部系统验证的运行态检查：

- MCP 真实握手：`HttpMcpProvider` 已实现；`CloudModelConfig` 已增加独立的
  `mcpBaseUrl/mcpApiKey` 持久化配置入口，设置页已提供 MCP Endpoint/API Key 编辑项。
  MCP provider 已由主聊天和领域 Agent 按 `mcpBaseUrl` 配置实际装配；真实握手仍需配置可访问的 MCP server。
- 主页面 ViewModel/Service 边界已闭环：`AgentRunService`、`ChatSessionController`、
  `ChatOrchestrator`、`ChatContextComposer` 和 `MainAgentModule` 分别承接运行、会话、
  编排、上下文和主 Agent 规格；Index 只保留 UI 状态映射、工具收集和流式渲染。
- `VersionedDocumentStore` 已接入通用旧文档读取迁移：读取时按 `schemaVersion`
  运行 `MigrationChain`，迁移后回写目标版本；真实生产数据批量迁移仍需实际数据清单。
- （已闭环）replay schema 校验：`ReplaySnapshot` 与 `ReplayModelPort.fromSnapshot`
  会拒绝不匹配的 schemaVersion，request fingerprint 继续校验请求确定性。
- DevEco Testing 专项服务：模拟器应用安装启动和 Smoke 已通过，但本机未安装
  DevEco Testing 客户端，无法执行 Hypium/内存/性能专项任务。

本轮证据：`devecocli build --build-mode debug` 成功，产物为
`entry/build/default/outputs/default/entry-default-signed.hap`；ArkTS 仅有既存警告，
无新增编译错误；`devecocli check arkts entry/src/test/AgentCoreContract.test.ets`
通过。已安装到 `Mate 90 Pro (127.0.0.1:5555)` 并启动，`Smoke: PASS`；
截图证据为 `artifacts/screenshots/mcp-runtime.png`。任何发布验收仍必须以 9.5 的
运行证据为准，不以接口或文档存在替代测试。

2026-11-20 追加运行证据：`devecocli device list` 发现 `Mate 90 Pro
(127.0.0.1:5555)`，`devecocli run --device 127.0.0.1:5555 --skip-build`
安装并启动 `com.dongni.life/EntryAbility` 成功，Smoke: PASS。
