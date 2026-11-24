# Index 全量解耦重构方案

> 状态：设计审核中（3 轮审核后冻结）
> 目标：把 `pages/Index.ets` 降级为 UI Shell，使首页、聊天、语音、同步、头像、推荐、分享、Agent 和设置都通过 ViewModel、UseCase、Port 和 Adapter 工作。
> 范围：`entry/src/main/ets/pages/Index.ets` 及其直接或间接拥有的业务状态、外部副作用和模型调用。
> 设备专项：真实语音/TTS、头像 API、MCP、定位和 DevEco Testing 暂时 deferred，不阻塞代码结构、单元测试、contract tests 和构建验收。

## 1. 结论先行

当前 `Index.ets` 不是单纯页面，而是以下角色的混合体：

| 角色 | 当前表现 | 解耦后的归属 |
|---|---|---|
| UI Shell | Tab、页面组件、路由、状态栏 | `Index.ets` |
| 页面状态 | `@State`、`@StorageLink`、loading/error/progress | Page ViewModel |
| 大模型客户端 | `CloudModelClient` 直接创建和调用 | `CloudModelPort` + Adapter |
| 聊天编排 | session、context、stream、thinking、图片、取消 | `MainChatViewModel` + `MainChatService` + `ChatOrchestrator` |
| 同步编排 | startup、calendar、mail、retry、progress、timer | `MainDataSyncViewModel` + `DataSyncUseCase` |
| 头像业务 | 图片编码、profile snapshot、生成、缓存 | `MainAvatarViewModel` + `AvatarUseCase` |
| 首页 AI | task suggestion、comfort、summary | 独立 Home UseCase/ViewModel |
| 推荐业务 | scenario、trigger、location、feedback | `RecommendationViewModel` + `RecommendationCoordinator` |
| 分享业务 | intent、画像分析、session、文件、stream | `MainShareViewModel` + `ShareUseCase` |
| Agent 装配 | module、scope、workspace、route | `MainAgentViewModel` + `AgentCompositionService` |
| 平台副作用 | 文件、相机、图片、网络、加密、通知、窗口 | Platform Ports/Adapters |
| 资源生命周期 | timer、stream、HTTP、ASR、TTS、播放器 | `PageResourceScope` |

彻底解耦的定义不是“多建几个 Service”，而是以下不变量全部成立：

1. `Index.ets` 不创建业务 Service、Provider、Adapter、Client、Storage 或 Port 实现。
2. `Index.ets` 不读取或写入业务文件、数据库、session、memory、audit、配置和模型请求。
3. `Index.ets` 不实现 prompt、JSON 解析、重试、超时、取消、上下文压缩、图片编码和业务规则。
4. 页面状态只能来自 ViewModel snapshot；业务动作只能调用 ViewModel command。
5. Service 只依赖 Port；Adapter 只实现 Port；UI 不知道具体实现。
6. 所有异步操作属于一个 Scope/run，取消、超时、错误、正常结束都会释放资源。
7. 所有业务 operation 都有 operationId、traceId、spanId、metrics 和 alert 语义。

## 2. 当前耦合清单

### 2.1 大模型直接耦合

`Index.ets` 当前仍直接持有 `CloudModelClient` 并调用：

- `chatCompletionText`
- `chatPlanner`
- `chatPlannerMessages`
- `cancelActiveRequests`

涉及主聊天上下文压缩、Planner 测试、首页任务建议、情绪支持、推荐辅助请求和取消请求。

重构后页面不能 import `CloudModelClient`、`CloudModelConfig` 或 `CloudChatMessage` 的传输实现。所有模型请求必须经过：

```text
ViewModel -> UseCase/Service -> CloudModelPort -> CloudModelClientAdapter
```

### 2.2 状态耦合

`Index` 当前拥有聊天、语音、同步、头像、推荐、分享、Agent、设置和多个 timer/generation/epoch 状态。状态必须按领域拆分，页面只保留：

- 当前 tab
- 当前路由/设置 section
- 各 ViewModel 的只读 snapshot
- UI 临时动画或展开状态

业务 loading、error、progress、operationId、active run、session 和资源句柄不得由 Index 作为唯一 owner。

### 2.3 平台 API 耦合

Index 当前直接或间接触达网络、文件、相机、图片、加密、通知、窗口、路由等平台 API。平台调用必须下沉到 Port/Adapter：

| Port | 责任 |
|---|---|
| `CloudModelPort` | 对话、流式、Planner、取消 |
| `FileStorePort` | 文件读写、删除、目录和原子写 |
| `ImagePort` | 图片读取、压缩、data URL、URI |
| `CameraPort` | 相机拍摄和临时文件 |
| `CryptoPort` | 加密、摘要、编码 |
| `NotificationPort` | 通知发布和取消 |
| `NavigationPort` | 路由和返回 |
| `WindowPort` | 状态栏、窗口生命周期 |
| `ClockPort` | 当前时间、定时器、可测试时钟 |
| `OperationEventPort` | 日志、metrics、trace、alert |

### 2.4 生命周期耦合

页面当前处理 `aboutToAppear/onPageShow/onPageHide/aboutToDisappear`，同时控制聊天、语音、同步、推荐、分享和多个 timer。重构后使用：

```text
PageResourceScope
  ├─ CloudRequestHandle
  ├─ VoiceHandle
  ├─ TimerHandle
  ├─ StreamHandle
  ├─ OperationHandle
  └─ ChildRunHandle
```

所有 handle 在 `scope.close()` 中释放，页面只发送 `show/hide/dispose` 生命周期事件。

## 3. 目标架构

```text
ArkUI Pages
  -> Page ViewModels
    -> UseCases / Domain Services
      -> Agent Runtime / Orchestrators
        -> Domain Ports
          -> Platform Adapters / Provider Adapters
```

推荐目录：

```text
main/ets/
  pages/
    Index.ets                         # 纯 UI Shell
  viewmodels/
    MainPageViewModel.ets
    MainChatViewModel.ets
    MainHomeViewModel.ets
    MainDataSyncViewModel.ets
    MainVoiceViewModel.ets
    MainAvatarViewModel.ets
    MainRecommendationViewModel.ets
    MainShareViewModel.ets
    MainAgentViewModel.ets
    MainSettingsViewModel.ets
  usecases/
    chat/
    home/
    sync/
    avatar/
    recommendation/
    share/
    agent/
  ports/
    model/
    storage/
    media/
    platform/
    observability/
  adapters/
    model/
    platform/
    storage/
  composition/
    MainCompositionRoot.ets
  agent-core/
```

## 4. Page Shell 契约

`MainCompositionRoot` 是唯一允许 `new` 具体 Service/Adapter/Provider 的位置。ViewModel 构造函数只接收 nominal Port 或 UseCase 接口，禁止接收 `CloudModelClient`、`DataManagerService`、Harmony context 或页面对象。所有跨层 DTO 必须是领域无平台类型，禁止把 ArkUI/Event/HTTP response 类型穿过 Port。

`Index.ets` 最终只允许做四件事：

```ts
@Entry
@Component
struct Index {
  @State tab: MainTabIndex = MainTabIndex.Home;
  private readonly vm: MainPageViewModel = MainCompositionRoot.createPageViewModel();

  aboutToAppear(): void { this.vm.onShow(); }
  onPageShow(): void { this.vm.onForeground(); }
  onPageHide(): void { this.vm.onBackground(); }
  aboutToDisappear(): void { this.vm.dispose(); }

  build(): void {
    // 只渲染 vm.snapshot()，并绑定 UI 事件到 vm.commands。
  }
}
```

禁止事项：

- 禁止 `new CloudModelClient()`、`new DataManagerFacade()`、`new RecService()`、`new MainAvatarService()` 等业务实例。
- 禁止直接调用模型、文件、图片、相机、加密、同步、推荐和分享实现。
- 禁止拼接 prompt、解析模型 JSON、执行 retry/timeout/cancel。
- 禁止在页面中保存 session/memory/audit/files 的业务对象。

## 5. ViewModel 划分

### 5.1 `MainPageViewModel`

负责组合页面各领域 ViewModel，暴露统一 snapshot 和生命周期：

```ts
interface MainPageSnapshot {
  tab: MainTabIndex;
  home: HomeSnapshot;
  chat: ChatSnapshot;
  sync: SyncSnapshot;
  voice: VoiceSnapshot;
  avatar: AvatarSnapshot;
  recommendations: RecommendationSnapshot;
  share: ShareSnapshot;
  agents: AgentSnapshot;
  settings: SettingsSnapshot;
}
```

### 5.2 `MainChatViewModel`

拥有：session snapshot、messages、stream display、thinking、attachment、error、busy、cancel state。

调用：`MainChatService.send/cancel/selectSession/deleteSession/renameSession/switchMode`。

不拥有：CloudModelClient、文件 API、模型配置细节和 prompt 规则。

### 5.3 `MainHomeViewModel`

拥有：home profile、collections、avatar projection、task suggestion、comfort concern。

调用：`HomeQueryService`、`HomeTaskSuggestionUseCase`、`HomeComfortUseCase`、`MainAvatarViewModel`。

### 5.4 `MainDataSyncViewModel`

拥有：sync snapshot、operationId、progress、retry/error、source readiness。

调用：`DataSyncUseCase.start/retry/cancel`，不直接调用 Calendar/Mail/DataManager。

### 5.5 其他 ViewModel

| ViewModel | 下沉内容 |
|---|---|
| `MainVoiceViewModel` | voice snapshot、toggle、play、replay、owner lifecycle |
| `MainAvatarViewModel` | 参考图、生成、foreground、版本和错误 |
| `MainRecommendationViewModel` | scenario、trigger、pool、feedback、location probe |
| `MainShareViewModel` | share intent、proposal、确认、分析和 stream |
| `MainAgentViewModel` | module directory、overview、route、scope |
| `MainSettingsViewModel` | section、配置编辑、配置保存、返回栈 |

## 6. UseCase/Service 边界

每个 UseCase 只处理一个业务目的，不同时拥有 UI 状态和平台资源。

### 6.1 Chat

拆分为：

- `ChatSendUseCase`
- `ChatContextUseCase`
- `ChatSessionUseCase`
- `ChatAttachmentUseCase`
- `ChatStreamUseCase`
- `ChatCancellationUseCase`

### 6.2 Home AI

- `TaskSuggestionUseCase`
- `EmotionalSupportUseCase`
- `HomeProfileQueryUseCase`

### 6.3 Sync

- `SyncCommandUseCase`
- `StartupSyncUseCase`
- `SourceReadinessUseCase`
- `SyncReminderUseCase`

### 6.4 Avatar/Recommendation/Share

分别拆分生成、缓存、推荐协调、位置探测、分享意图、分享分析和结果持久化，不能由同一个页面方法串联全部流程。

## 7. Cloud Model Port

定义平台无关接口：

```ts
interface CloudModelPort {
  complete(request: CloudModelRequest, scope: OperationScope): Promise<CloudModelResponse>;
  stream(request: CloudModelRequest, callbacks: CloudStreamCallbacks,
    scope: OperationScope): Promise<CloudModelResponse>;
  cancel(operationId: string): void;
}
```

生产实现为 `CloudModelClientAdapter`，测试使用 `ScriptedCloudModelPort` / `ReplayCloudModelPort`。

所有 Planner、主聊天、摘要、任务建议、情绪支持和推荐模型调用必须经过该 Port。`Index.ets` 禁止 import `CloudModelClient`。

## 8. OperationScope 和资源治理

每次业务操作生成不可变 scope：

```ts
interface OperationScope {
  operationId: string;
  traceId: string;
  spanId: string;
  parentOperationId?: string;
  agentId: string;
  userId: string;
  sessionNamespace: string;
  auditNamespace: string;
  resources: ResourceScope;
}
```

### 8.0.1 可执行 Scope API

```ts
type OperationPolicy = 'continue' | 'pause' | 'cancel';
type OperationTerminal = 'success' | 'failed' | 'cancelled' | 'timed_out';

interface ClockPort { nowMs(): number; setTimer(delayMs: number, fn: () => void): TimerHandle; }
interface TimerHandle { cancel(): void; }
interface ResourceRegistry {
  register(handle: DisposableHandle): void;
  activeCount(): number;
  closeAll(): Promise<void>;
}
interface DisposableHandle { name: string; close(): Promise<void>; }
interface EventGate {
  accept(event: OperationEvent): boolean;
  finish(terminal: OperationTerminal): boolean;
}
interface OperationHandle {
  readonly scope: OperationScope;
  start(): void;
  createChild(kind: string, policy: OperationPolicy): OperationHandle;
  finish(terminal: OperationTerminal, error?: OperationError): Promise<boolean>;
  cancel(reason: string): Promise<boolean>;
  timeout(): Promise<boolean>;
}

interface OperationEvent {
  operationId: string; traceId: string; spanId: string; generation: number; seq: number;
  kind: string; at: number; terminal?: OperationTerminal;
}
interface PortRequest { operationId: string; deadlineAt: number; cancellationToken: CancellationToken; }
interface CancellationToken { isCancelled(): boolean; onCancel(listener: () => void): void; }
interface PortHandle { operationId: string; generation: number; requestId: string; }
interface OperationError { code: string; retryable: boolean; userMessage: string; cause?: Error; }
```

`OperationScope` 必须由 `OperationScopeFactory.create(input, clock)` 创建；`createChild` 自动继承 user/agent/session/audit namespace，生成新的 operationId/traceId/spanId，并登记到父 scope。`finish/cancel/timeout` 都通过同一个 `EventGate.finish`，返回 `false` 表示终态已提交，禁止二次提交。`activeCount()` 在终态完成前必须等于 0，资源关闭失败也必须继续关闭其他资源并记录 `dispose_error`。

### 8.1 Scope 状态机

每个 scope 必须严格经过：

```text
created -> running -> {succeeded | failed | cancelled | timed_out}
```

终态不可逆、只能提交一次。`close()` 必须幂等；任何资源注册发生在 `running`，任何终态之后的注册都立即释放并拒绝执行。页面 scope 是父 scope，run scope 是子 scope，切 session/切 tab/页面销毁时按父子关系级联取消。

`OperationHandle` 必须实现单向状态转换和唯一终态提交：`start -> success|failed|cancelled|timed_out`；`retry` 创建新的 child operationId，不能复用原 handle。资源释放顺序固定为 child run -> stream/player -> network -> timer -> scope，任何一步失败只记录 `dispose_error`，不得阻止其余资源释放。

### 8.2 Deadline 与取消契约

`OperationScope` 必须包含 `deadlineAt` 和 `CancellationToken`。Port 契约必须显式支持：

```ts
interface CancellablePort {
  start(request: PortRequest, scope: OperationScope): Promise<PortHandle>;
  cancel(handle: PortHandle, reason: string): Promise<void>;
  close(handle: PortHandle): Promise<void>;
}
```

`PortHandle` 必须绑定 operationId、generation 和底层请求；Port 返回结果必须携带同一 handle，Adapter 不得只接收裸字符串 operationId。`PortRequest` 必须携带 deadline 和 cancellation token。`ClockPort` 是唯一时间来源，禁止在 UseCase/Adapter 直接调用 `Date.now()` 或平台 timer。

超时不是只在 Promise 外层 `race`；Adapter 必须把 token/deadline 传到底层 HTTP、ASR、TTS、播放器和文件流，并验证底层请求确实停止。超时终态统一为 `timed_out`，不得被后续成功/失败回调覆盖。

### 8.3 迟到事件和去重

每个事件至少包含 `operationId/traceId/seq/generation`。订阅者维护最后消费的 generation/seq；旧 generation、重复 seq、已终态 operation 的事件直接丢弃。所有 UI 投影和审计写入都必须幂等。

`EventGate` 是唯一事件入口，负责状态检查、seq 去重和终态闸门；ViewModel、审计、metrics、trace、alert 都只能订阅 Gate，禁止各自实现一套竞态判断。

### 8.4 前后台策略

必须按 `OperationPolicy` 声明策略：`continue`、`pause` 或 `cancel`。默认：语音、页面流式聊天、播放器为 `cancel`；可恢复同步为 `pause`；持久化任务才允许 `continue`。`onPageHide` 不得隐式改变策略，必须由 `PageResourceScope` 执行已声明策略并发出结构化事件。

暂停必须保存版本化 checkpoint/resumeToken；恢复只能在同一 user/agent/session namespace 且 token 未过期时执行。取消和超时不得自动 retry，retry 必须由 UseCase 根据 `retryable` 错误策略创建新 operation。

要求：

- 正常、失败、取消、超时都必须结束 operation。
- `finally` 中关闭 timer、HTTP、stream、ASR、TTS、播放器和 child run。
- operation 结束后晚到回调必须被 generation/token 拒绝。
- operationId 不得跨用户、跨 Agent、跨 session 复用。

### 8.5 生命周期竞态测试

每个异步 Port 至少覆盖：开始后立即取消、取消后晚到成功、超时后晚到失败、重复 cancel、dispose 后回调、切 session、前后台切换、父 scope 取消子 scope、资源 close 重入；断言终态唯一、资源计数归零、旧事件不更新新 snapshot。

## 9. 依赖规则和静态门禁

允许方向：

```text
UI -> ViewModel -> UseCase/Service -> Port <- Adapter/Provider
```

禁止方向：

- UI -> Adapter/Provider
- UI -> Facade/Storage/File API
- Service -> Page/UI State
- Core -> ETS/Harmony API
- Port -> Adapter
- Adapter -> Page
- Domain -> CloudModelClient

CI 静态门禁：

1. `Index.ets` 不得出现 `CloudModelClient`、`DataManagerFacade`、`fileIo`、`fs`、`camera`、`cryptoFramework`、`http`。
2. `Index.ets` 不得出现 `chatCompletion`、`chatPlanner`、`cancelActiveRequests`、`JSON.parse`、`retry`、`setInterval` 业务调用。
3. `agent-core` 不得 import `.ets` 页面、Harmony API 或具体 Adapter。
4. `services` 不得 import `pages/Index`。
5. 每个 ViewModel 必须有 fake port contract test。
6. 每个 operation 必须有取消、超时、失败、晚到回调测试。

门禁脚本首个实现提交必须包含：

```text
tools/check-index-dependencies.mjs
tools/check-layer-dependencies.mjs
tools/check-single-composition-root.mjs
tools/architecture-allowlist.json
```

allowlist 只能允许明确的迁移兼容文件，并要求每项包含 owner、过期版本和删除 issue；过期 allowlist 使 CI 失败。

## 10. 迁移阶段

### 10.0 迁移安全原则

迁移采用 strangler pattern，不做一次性大搬迁：旧路径和新路径先并存，由 feature flag 选择执行路径；同一输入可在 shadow mode 同时运行新路径但只提交旧路径结果，逐字段比较 snapshot、事件序列和终态。每个阶段必须具备一键回滚 flag，禁止在没有回滚路径时删除旧实现。session、checkpoint、audit 和 event schema 必须带版本号，旧版本通过 migration chain 读取并回写，未知字段必须忽略。

Feature flag 必须采用版本化记录：

```ts
interface MigrationFlag {
  id: string; owner: string; introducedVersion: string; expiresAt: string;
  rollbackFlag: string; removalCommit: string; defaultValue: boolean;
}
```

每个 flag 必须有 owner、过期日期、回滚 flag 和删除提交号；过期或缺字段的 flag 使 CI 失败。每个迁移阶段必须保留旧路径可运行的 rollback test 和 shadow diff artifact。

### P0：建立门禁和组合根

- 建立 `MainCompositionRoot`。
- 建立 `CloudModelPort`、`OperationScope`、`PageResourceScope`。
- 先加入依赖方向扫描，暂时只报告不阻断。

### P1：清理大模型直接调用

- 抽出 `CloudModelPort` 和 Adapter。
- 把 Index 中所有 `CloudModelClient` 调用迁入 Chat/Home/Recommendation/Share UseCase。
- 增加 Scripted/Replay fake。
- 清理 Index 的 model config 和 cancel 逻辑。

入口门禁：P1 完成后 `rg "CloudModelClient|chatCompletion|chatPlanner|cancelActiveRequests" entry/src/main/ets/pages/Index.ets` 必须无结果。

### P2：完成 ChatViewModel

- session、context、attachment、stream、thinking、compression 全部搬出。
- Index 只绑定 ChatPage props 和 commands。
- 覆盖取消后再发、session 切换、模型失败、摘要复用、图片输入。

### P3：完成 Sync/Avatar/Home

- 同步命令、startup、reminder、progress 全部归 ViewModel/UseCase。
- 头像、任务建议、情绪支持归 Home ViewModel。
- 页面不再构造业务配置。

### P4：完成 Recommendation/Share/Agent/Settings

- 每个域拥有独立 ViewModel 和 UseCase。
- 统一 scope、operation、resource lifecycle。

### P5：删除兼容层

- 删除 Index 中所有业务 helper。
- 删除直接平台 API import。
- 开启所有静态门禁为阻断。
- 完成架构验收矩阵后才宣布彻底解耦。

每个阶段必须记录 feature flag、shadow 对比结果、回滚验证和旧数据 migration 结果；没有这些证据不得删除旧路径。

## 11. 测试与验收矩阵

### 静态结构

- Index 依赖扫描通过。
- agent-core/Service/Port 方向扫描通过。
- 每个业务域只有一个 composition root 实例创建点。

实际门禁命令必须落地为可执行脚本：

```text
node tools/check-index-dependencies.mjs
node tools/check-layer-dependencies.mjs
node tools/check-single-composition-root.mjs
```

脚本必须支持 allowlist、输出违规文件/行号，并在 CI 违规时返回非零退出码；禁止只依赖人工 `rg`。

### 单元与 contract

- Chat/Sync/Voice/Avatar/Recommendation/Share/Agent ViewModel fake port 测试。
- 正常、失败、取消、超时、重入、晚到回调和重建。
- 流式/非流式结果一致。
- operation metrics/alert/trace 字段完整。

测试矩阵必须有稳定 ID、文件和命令：

| ID | 范围 | 必测内容 | 门禁 |
|---|---|---|---|
| VM-01 | ViewModel | 正常/失败/取消/超时/重建 | 全部通过 |
| PORT-01 | Port | fake 替换、协议错误、重试、超时 | 全部通过 |
| RACE-01 | Scope | 迟到事件、重复终态、父子取消、close 重入 | 终态恰好一次 |
| RES-01 | ResourceScope | timer/stream/http/player 资源归零 | `activeResources=0` |
| REPLAY-01 | Replay | 固定 clock/id/model 后结果和 tool sequence 一致 | 逐字段相等 |
| MIG-01 | Migration | 旧 session/checkpoint/event 读取和回写 | schema 版本正确 |
| SEC-01 | Security | secret 脱敏、默认 deny、路径沙箱、MCP 权限 | 拒绝用例通过 |
| PERF-01 | Concurrency | global/user/agent 并发、队列、背压、busy | 无泄漏/无死锁 |

执行入口必须统一，例如：

```text
devecocli check arkts entry/src/test/AgentCoreContract.test.ets entry/src/test/LocalUnit.test.ets
devecocli build --build-mode debug
node tools/run-contract-tests.mjs
```

### Runtime

- debug HAP 构建成功。
- 无设备条件下 contract/local/replay 测试全部通过。
- 设备专项（语音/TTS/头像/MCP/定位）作为 deferred 验收，不阻塞结构收口。

`deferred` 只表示设备专项未执行，不得伪装成代码能力已被设备证明。发布验收必须分成两个 gate：

- `CODE_GATE`：静态门禁、unit/contract/replay、构建和 fake port 全绿后通过。
- `DEVICE_GATE`：真实设备语音/TTS/头像/MCP/定位专项；当前可标记 deferred，但发布前必须单独补齐。

### 最终验收标准

只有同时满足以下条件，才能把“彻底解耦”标为完成：

- `Index.ets` 只剩 UI Shell、路由、ViewModel 绑定和生命周期转发。
- 所有模型访问经过 `CloudModelPort`。
- 所有平台副作用经过 Port/Adapter。
- 所有业务状态归属 ViewModel/Service，不由页面独占。
- 所有 operation 具备 scope、取消、超时、资源回收和可观测字段。
- 所有关键 Service 可用 fake port 独立测试。
- 静态门禁阻断通过。
- 完整 build、contract tests、local tests 和 replay tests 通过。

## 12. 审核记录

本设计必须经过 3 轮独立子 Agent 审核：

| 轮次 | 关注点 | 状态 |
|---|---|---|
| Round 1 | 依赖方向、模块边界、Index 责任 | 已完成，发现依赖门禁/CompositionRoot/Port 契约缺口 |
| Round 2 | 生命周期、取消、资源、可观测性 | 已完成，补入 OperationHandle/EventGate/Clock/ResourceRegistry 契约 |
| Round 3 | 测试、迁移、门禁、可执行性 | 已完成，方案通过为蓝图；代码 IMPLEMENTATION_GATE 尚未通过 |

每轮审核必须产出：问题、严重级别、修订动作、未决风险。三轮审核已完成；本文可以冻结为重构蓝图，但在 `IMPLEMENTATION_GATE` 通过前不得声称项目代码已彻底解耦。

### Round 1 初审发现（待修订后复审）

- 生命周期审核：补充 Scope 状态机、deadline/cancellation、页面/运行层级、真实 I/O 取消、前后台策略、迟到事件去重和竞态测试矩阵。
- 测试/迁移审核：补充 strangler/shadow/feature flag/回滚/schema migration、真实静态扫描器、稳定测试 ID、资源/并发/回放/安全门禁，以及 CODE_GATE/DEVICE_GATE 分层。
- 依赖审核：待收到独立结论后补充；重点检查 Port 是否仍泄漏 Adapter 类型、Composition Root 是否唯一、ViewModel 是否反向依赖页面和具体实现。

## 13. 第一轮审核修订：运行控制必须是状态机

`OperationScope` 不是一组可选字段，而是一个有严格终态的不变量：

```text
created -> running -> {succeeded | failed | cancelled | timed_out}
```

规则：

- 终态只能提交一次；重复 `finish/cancel/timeout/error` 必须被丢弃并计数。
- `CancellationToken`、deadline 和 parent scope 必须贯穿所有 child operation。
- cancel-before-start、cancel-in-flight、cancel-after-finish 语义必须不同且可测试。
- timeout 必须调用底层 Port 的 abort/cancel，禁止只用 `Promise.race` 留下后台请求。
- 取消后禁止 retry；retry 必须受最大次数、deadline、指数退避、jitter 和熔断器约束。
- 每次 retry 创建 attempt span，沿用 parent trace，不复用 attempt operationId。
- scope close 后所有 callback 必须 no-op；事件带 `seq/eventId`，终态后事件拒绝并去重。

Page scope 与 Run scope 分层：

```text
PageResourceScope
  └─ OperationScope (one per command/run)
       ├─ Cloud request
       ├─ Timer/stream
       ├─ Voice/Media handle
       └─ Child agent/tool run
```

页面隐藏策略必须显式声明：前台切后台默认 cancel 可取消操作；可恢复任务使用 checkpoint/pause；页面真正销毁执行 dispose；账号退出执行全局 revoke。所有策略使用 generation + sessionId 校验回调。

## 14. 第一轮审核修订：迁移必须可回滚

每个迁移阶段采用 strangler 方案：旧路径和新路径由 feature flag 控制，支持按用户/Agent/页面灰度。

阶段门禁：

| 阶段 | 进入条件 | 退出条件 | 回滚触发 |
|---|---|---|---|
| Chat Port | fake/replay 通过 | stream/non-stream 字段一致、取消无泄漏 | 任一终态不一致或资源泄漏 |
| Chat ViewModel | Port adapter 稳定 | golden snapshot 和旧路径 dual-run 一致 | 内容、tool sequence、session 持久化差异 |
| Sync/Avatar | config port 可替换 | 正常/失败/取消/超时 fake 全过 | 页面状态与 ViewModel snapshot 不一致 |
| Full Shell | 所有域 ViewModel 可注入 | Index 依赖扫描零违规 | 任一 UI 关键流程回归 |

兼容要求：

- session、event、checkpoint、replay snapshot 使用 schemaVersion 和 MigrationChain。
- 旧数据先读兼容格式，迁移成功后原子回写；迁移失败保留原文并记录告警。
- 双跑期间只允许新路径写入副作用，旧路径只能 shadow/read-only。
- 每一阶段保留旧入口，连续两个验收窗口通过后才删除兼容层。

## 15. 第一轮审核修订：静态门禁和测试必须可执行

新增 `tools/index_boundary_scan.ps1`（或等价 Node 工具），输出违规文件、行号、规则 ID，并以非零码阻断 CI。

最小规则：

```text
IDX-001 Index 禁止 import CloudModelClient/DataManagerFacade/FileStore/Adapter
IDX-002 Index 禁止直接 new 业务 Service/Provider/Client
IDX-003 Index 禁止调用 chatCompletion/chatPlanner/cancelActiveRequests
IDX-004 Index 禁止 fileIo/fs/camera/image/crypto/http 业务调用
IDX-005 Service 禁止 import pages/Index
IDX-006 agent-core 禁止 import ETS/Harmony/Page/Adapter
```

允许例外必须写入同目录 allowlist，并包含责任人、过期日期和理由；默认拒绝未知例外。

测试门禁必须能直接运行：

| Gate | 命令 | 通过标准 |
|---|---|---|
| Boundary | `pwsh tools/index_boundary_scan.ps1` | 违规数为 0 |
| ArkTS | `devecocli check arkts entry/src/test/AgentCoreContract.test.ets entry/src/test/LocalUnit.test.ets` | error 为 0 |
| Build | `devecocli build --build-mode debug` | BUILD SUCCESSFUL |
| Contract | `AgentCoreContract.test.ets` | failures 为 0 |
| Local | `LocalUnit.test.ets` | failures 为 0 |
| Replay | Scripted/Replay model suites | content/tool sequence/finishReason 完全一致 |

必须增加 page hide/foreground race、cancel-before-start、cancel-vs-success、timeout abort、retry cancellation、child cleanup、late callback after dispose 的测试 ID，并断言 timer/stream/plugin/child resource 数量归零。

设备专项 deferred 的定义：代码验收完成、设备验收单独记录 owner/依赖/到期日，不得把 deferred 写成代码 gap 已失败，也不得用 deferred 掩盖静态门禁失败。

## 16. 第二轮审核修订：具体实现契约

### 16.1 Composition Root

所有业务实现只能在 `composition/MainCompositionRoot.ets` 创建。`Index.ets` 不得出现以下构造：

```text
MainDataManagerService
MainHomeViewModel
MainDataSyncViewModel
MainSourceSyncService
DataSyncProgressProjector/Policy/Command/Lifecycle
AgentRunService
MainChatRunService
CloudModelClient
ChatToolRegistry
RecService
ProfileShare*Service
```

Composition Root 负责创建 Port、Adapter、UseCase、ViewModel 和 Page VM，并返回一个不可变 `MainPageBundle`。Page VM 的依赖只接受 nominal Port，不接受另一个具体 Service。

### 16.2 Nominal Port 边界

至少定义并使用以下接口，禁止以具体类替代：

```ts
class DataQueryPort { /* loadHome/loadCollections/loadProfile */ }
class AvatarDataPort { /* avatar snapshot/storage operations */ }
class CloudModelPort { /* complete/stream/cancel */ }
class SourceSyncPort { /* calendar/mail/startup */ }
class SessionPort { /* load/append/replace/compact */ }
class OperationEventPort { /* start/progress/end/error */ }
```

`MainAvatarService`、`MainHomeViewModel`、`MainDataSyncViewModel` 等不得直接接收 `MainDataManagerService`；它们只能接收对应 Port。生产实现由 Composition Root 适配，fake 实现由测试注入。

### 16.3 OperationHandle

`OperationScope` 必须由可执行的 `OperationHandle` 实现，而不是只有 interface：

```ts
interface OperationHandle {
  readonly operationId: string;
  readonly traceId: string;
  readonly state: OperationState;
  readonly deadlineAt: number;
  readonly cancellation: CancellationToken;
  readonly resources: ResourceRegistry;
  abort(reason: 'cancelled' | 'timeout' | 'disposed'): Promise<void>;
  finish(result: 'succeeded' | 'failed'): Promise<boolean>;
}
```

`finish` 和 `abort` 必须幂等，只有第一次终态提交返回 `true`。`ResourceRegistry` 必须提供 `register/unregister/activeCount/closeAll`；close 顺序为 child run → stream/HTTP → timer → media/plugin。释放失败进入 alert，但不能阻止其他资源继续释放；activeCount 非零时 operation 不能报告 clean success。

### 16.4 可取消 Port

模型、文件、媒体和同步 Port 的异步方法返回 `OperationHandle` 或绑定到 handle；`cancel(operationId)` 不能只设置标记。Adapter 必须中断底层 HTTP/stream/engine，覆盖：

- cancel-before-start：不创建副作用；
- cancel-in-flight：底层请求中断且 Promise 以 cancelled 结束；
- cancel-after-finish：no-op；
- timeout：调用同一 abort 通道；
- scope close：级联 abort child handles，禁止 detach。

### 16.5 前后台优先级

策略顺序固定为：

1. `aboutToDisappear`：dispose；
2. 账号退出/权限撤回：revoke + cancel；
3. tab 切换：按 operation policy 选择 continue/pause/cancel，不默认销毁；
4. `onPageHide`：默认 cancel，只有声明 `resumable=true` 且已有 checkpoint/resumeToken 才 pause；
5. `onPageShow`：只 resume 一次，检查 generation/sessionId，禁止双跑。

### 16.6 事件 Gate

所有业务事件必须使用 `EventEnvelope{eventId,operationId,traceId,seq,at,payloadVersion}`。`EventGate` 负责递增 seq、去重 eventId、拒绝终态后的事件和 scope close 后的 callback；订阅者异常隔离，不得改变 operation 终态。

## 17. 第二轮审核修订：迁移和测试的可执行映射

### 17.1 Feature flags 和回滚

固定 flags：

```text
architecture.mainChatViewModelV1
architecture.compositionRootV1
architecture.syncViewModelV1
architecture.shareViewModelV1
```

来源：debug 使用 `PersistentStorage`，生产使用 versioned config port。每个 flag 必须记录 owner、启用日期、rollback 条件和删除版本。dual-run 只允许 shadow/read-only，禁止双写副作用。

### 17.2 测试映射

| ID | 文件/入口 | 最小断言 |
|---|---|---|
| PORT-01 | `entry/src/test/LocalUnit.test.ets` | fake Port 可替换，Service 不依赖具体实现 |
| VM-01 | `entry/src/test/LocalUnit.test.ets` | ViewModel snapshot 字段完整、command 状态转移正确 |
| RACE-01 | `entry/src/test/LocalUnit.test.ets` | cancel-vs-success 只有一个终态 |
| RACE-02 | `entry/src/test/LocalUnit.test.ets` | dispose 后晚到 callback 无效 |
| RES-01 | `entry/src/test/AgentCoreContract.test.ets` | ResourceRegistry activeCount 最终为 0 |
| REPLAY-01 | `entry/src/test/AgentCoreContract.test.ets` | replay content/tool sequence/finishReason 完全一致 |
| MIG-01 | `entry/src/test/AgentCoreContract.test.ets` | 旧 session/checkpoint/event/config 迁移，未知字段忽略 |
| SEC-01 | `entry/src/test/AgentCoreContract.test.ets` | redaction、sandbox、default-deny、secret 不出 sink |
| PERF-01 | `entry/src/test/LocalUnit.test.ets` | max retry/deadline/concurrency/backpressure 不越界 |
| BOUNDARY-01 | `tools/index_boundary_scan.ps1` | 违规数为 0 |

现阶段仓库中尚不存在 `tools/index_boundary_scan.ps1`、ResourceRegistry 全量 fake 和 MIG/PERF 套件；这些是实施阶段必须先落地的代码交付物，不能把规划命令当成已通过的门禁。

### 17.3 数值预算

默认预算必须配置化并有测试断言：单 operation deadline 120s，最大 retry 3 次，指数退避 250ms/500ms/1s + jitter，global/user/agent 并发分别为 4/2/1，stream buffer 上限 32 chunks，operation 结束 activeResources 必须为 0。

## 18. 第三轮审核入口

第三轮必须只审以下冻结问题：

- Index 是否仍能绕过 Composition Root 或直接访问具体实现；
- OperationHandle/ResourceRegistry/EventGate 是否足以证明终态唯一和资源归零；
- 迁移 flags、回滚、schema migration 和测试映射是否能由团队直接执行；
- deferred 设备专项是否与 CODE_GATE/RELEASE_GATE 分离，且有 owner/expiry/exit criteria。

## 19. 第三轮审核修订：冻结前的唯一运行契约

前文的 `OperationScope` interface 仅保留为概念说明；实现必须统一使用下面唯一的 `OperationHandle`，不得同时维护两套生命周期模型。

```ts
type OperationState = 'created' | 'running' | 'succeeded' | 'failed' | 'cancelled' | 'timed_out' | 'closed';
type BackgroundMode = 'continue' | 'pause' | 'cancel';

interface OperationPolicy {
  backgroundMode: BackgroundMode;
  resumable: boolean;
  checkpointRequired: boolean;
  deadlineMs: number;
  maxAttempts: number;
}

interface OperationHandle<T> {
  readonly operationId: string;
  readonly traceId: string;
  readonly parentOperationId?: string;
  readonly ownerId: string;
  readonly state: OperationState;
  readonly deadlineAt: number;
  readonly cancellation: CancellationToken;
  readonly resources: ResourceRegistry;
  readonly result: Promise<T>;
  start(): boolean;
  createChild<U>(ownerId: string, policy: OperationPolicy): OperationHandle<U>;
  abort(reason: 'cancelled' | 'timeout' | 'disposed'): Promise<boolean>;
  finishSuccess(value: T): Promise<boolean>;
  finishFailure(error: Error): Promise<boolean>;
  close(): Promise<boolean>;
}
```

非法转移必须返回 `false` 且不改变状态：`created->finish`、终态重复提交、`closed->任何操作`、`cancelled->retry`。`finishSuccess/finishFailure` 在 `activeCount>0` 时不能报告 clean success：先执行 `close()`；若资源全部释放则提交目标终态，否则提交 `failed` 并发出 `resource_leak` alert。`close()` 幂等，释放异常聚合后继续释放其他资源。

`CancellablePort` 统一为：

```ts
interface CancellablePort<Request, Result> {
  start(request: Request, handle: OperationHandle<Result>): Promise<Result>;
  abort(handle: OperationHandle<Result>): Promise<void>;
}
```

`handle.result` 是唯一业务结果 Promise；Adapter 必须把 abort 传到底层 I/O，不能脱离 handle 私自启动后台任务。

`ResourceRegistry` 最低 API：

```ts
register(ownerId: string, resource: DisposableResource): ResourceLease;
unregister(leaseId: string): boolean;
createChild(ownerId: string): ResourceRegistry;
activeCount(): number;
closeAll(): Promise<ResourceCloseReport>;
```

子 Registry 由父 Registry 持有，父关闭时按 child → stream/I/O → timer → media/plugin 顺序级联关闭；无 `detach` API。`ClockPort.monotonicNow()` 和 `SchedulerPort` 必须注入，所有 deadline/timeout 测试禁止读取系统时间。

`EventGate` 最低 API：

```ts
constructor(handle: OperationHandle<unknown>, clock: ClockPort);
emit(payload: OperationEventPayload): EventEnvelope | null;
accept(envelope: EventEnvelope): boolean;
close(): void;
```

EventGate 负责生成唯一 `eventId/seq`、绑定 operation/parent trace、拒绝终态后事件和 scope close 后事件，并对重复 eventId 去重。

## 20. 第三轮审核修订：实现门禁、Flag 和 Release Gate

文档不能以规划中的文件代替验收。以下交付物是 `IMPLEMENTATION_GATE`，全部落地、编译、测试通过前，方案不得标为“彻底解耦完成”：

| 交付物 | 必须存在 | 验收 |
|---|---|---|
| `composition/MainCompositionRoot.ets` | 唯一业务实例装配点 | Index 无业务 `new` |
| nominal Data/Model/Sync/Avatar Ports | Service 不接收具体 Service | fake Port 注入通过 |
| `OperationHandle`/`ResourceRegistry`/`EventGate` | 可执行状态和资源契约 | RACE/RES/PERF 全过 |
| `tools/index_boundary_scan.mjs` | 跨平台静态扫描器 | exit code 0 且违规为 0 |
| MIG fixtures/comparator | 旧 session/checkpoint/config/event 兼容 | MIG-01 全过 |
| PERF/RACE suites | 数值预算有实际断言 | PERF-01/RACE-01 全过 |

统一使用 Node 入口，PowerShell 只作为 Windows 包装器，不再混用未实现的命令：

```text
node tools/index_boundary_scan.mjs
node tools/run_contract_tests.mjs
node tools/check_local_test_results.mjs
```

`check_local_test_results.mjs` 校验 Hypium 原始结果中的两个必需测试套件、逐项状态及汇总；CI 应在执行 Local Test 后运行，并传入本次测试开始时间（Unix 毫秒）作为第二个参数，以拒绝旧报告。第一个参数为报告路径；默认路径为 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`。`hvigorw test` 的退出码不能替代该检查。

固定 feature flag 元数据：

| Flag | Owner | Enable date | Rollback | Remove after |
|---|---|---|---|---|
| `architecture.compositionRootV1` | Architecture | 迁移开始日 | 任一 Index boundary violation | P5+2 release windows |
| `architecture.mainChatViewModelV1` | Chat | Chat P2 通过日 | golden/dual-run 差异 | P5+2 release windows |
| `architecture.syncViewModelV1` | Data | Sync P3 通过日 | progress/resource 差异 | P5+2 release windows |
| `architecture.shareViewModelV1` | Share | Share P4 通过日 | proposal/side-effect 差异 | P5+2 release windows |

设备 deferred 只影响 `RELEASE_GATE`，不影响 `CODE_GATE`：

| Deferred item | Owner | Expiry | Exit criteria | Release command |
|---|---|---|---|---|
| 真实语音/TTS | Voice owner | 下一设备可用窗口 | ASR/TTS/cancel/switch 通过 | `release-gate --device voice` |
| 头像真实 API | Avatar owner | 下一 API key 可用窗口 | success/failure/timeout/cleanup 通过 | `release-gate --device avatar` |
| MCP/定位 | Platform owner | 下一网络/权限窗口 | handshake/location/policy 通过 | `release-gate --device platform` |

`CODE_GATE` 必须在无设备环境独立全绿；`RELEASE_GATE` 在发布前必须清空 deferred 清单，不能无限期延长。

## 21. 三轮审核最终结论

三轮子 Agent 审核结论一致：本文现在是一份可执行的彻底解耦蓝图，但当前代码尚未满足 `IMPLEMENTATION_GATE`。明确的下一步不是继续扩充页面 helper，而是先落地 CompositionRoot、nominal Ports、OperationHandle/ResourceRegistry/EventGate、跨平台 boundary scanner 和测试 runner，再按 P0-P5 迁移并逐阶段回滚验证。
