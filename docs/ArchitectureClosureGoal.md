# 架构收口 Goal

> 这是持续维护的未完成项清单。每完成一个 gap，必须同步更新状态、证据和提交号。
> 最后更新：2026-11-23

## 目标

完成 UI、ViewModel、Service、Orchestrator、Adapter、Provider 的职责隔离，满足：

- 单一职责、高内聚、低耦合、可复用、可维护、可扩展
- 可测试、可观测、配置驱动、状态隔离
- 可控编排：重试、断点、分片、暂停、背压、启停
- 容错、取消、超时、资源回收、故障隔离
- 适配器中立、协议兼容、可回放、可快照、可复现

## 当前已验证基线

- 旧 `harness`、`SubAgent`、`subagent` 源码入口已清理。
- Agent adapter、MCP provider、Session、Observability、retry/chunk/backpressure 已存在并接线。
- `Index.ets` 已不再直接调用 `DataManagerFacade` 方法，也不再直接做 Facade 空值判断。
- DataManager、数据同步、画像分享、头像、语音状态投影已抽出服务。
- `devecocli build --build-mode debug` 通过（最近一次完整构建基线）。
- `devecocli check arkts entry/src/main/ets/pages/Index.ets entry/src/main/ets/pages/settings/SettingsCenterPage.ets` 通过，无错误（2026-11-23）。
- ArkTS contract/local tests 通过。
- 模拟器 `127.0.0.1:5555` 安装启动 `Smoke: PASS`。

## 未完成 Gap

状态值：`TODO` 未开始，`DOING` 进行中，`BLOCKED` 有明确技术阻塞，`DONE` 已完成且有证据。

| ID | 优先级 | 状态 | Gap | 完成条件 | 证据/备注 |
|---|---|---|---|---|---|
| G01 | P0 | DONE | 重构 `ChatVoiceOrchestrator` 宿主契约和生命周期 | Runtime、Conversation、Event 三类 port；owner acquire/release；dispose；旧异步回调不能污染新会话 | 三类 nominal port、owner acquire/release、dispose、generation 防晚到回调均已接线；ArkTS/完整构建通过；模拟器 Smoke 通过；用户确认当前语音可用（2026-11-23） |
| G02 | P0 | DONE | 首页完整 ViewModel 化 | Index 只负责渲染和事件绑定；语音、头像、同步状态均由 ViewModel 投影 | `MainHomeViewModel`、`MainDataSyncViewModel`、`MainVoiceService`、Chat session/stream ViewModel 均已接线并有 contract/readiness tests；Index 剩余为 UI 事件绑定和 service 调用；ArkTS/build 通过 |
| G03 | P0 | DONE | 统一取消、超时、资源回收 | 页面销毁、切后台、切会话时取消 ASR/TTS、网络请求、定时器和播放资源 | `onPageHide`、页面销毁、账号退出和 active session 切换均取消云请求并通过 `MainVoiceService.release` 释放语音；休眠/唤醒恢复、Smoke 通过；用户确认语音可用（2026-11-23） |
| G04 | P1 | DONE | DataManager 实例彻底隐藏 | `Index` 不再保存 `DataManagerFacade` 字段；服务自行持有实例并暴露只读端口 | `MainDataManagerService` 私有持有 facade；`Index.initDataManager` 仅调用 `initialize`，不接收返回值；ArkTS 静态检查通过（2026-11-23） |
| G05 | P1 | DONE | 语音/头像/数据同步统一可观测性 | 统一 operationId、trace/span、指标、日志和告警字段 | 数据同步 operationId 已进入 progress snapshot；语音和头像通过 `appLogOperation` 输出统一 operationId/traceId/spanId/status，并记录 metrics；failed/error 自动进入 alert sink；fake/build/Smoke 证据通过；持久化告警按设备专项 deferred |
| G06 | P1 | DONE | 配置驱动边界收口 | provider URL、语音、头像、同步配置均由配置 port 提供，Service 不读页面状态 | `VoiceConfigPort`、`AvatarConfigPort`、`DataSyncConfigPort` 均已实际装配；MCP/provider URL 已由配置入口提供；配置 port fake 和 Smoke/build 证据通过 |
| G07 | P1 | DONE | Service/Port 单元测试补齐 | fake port 覆盖正常、失败、取消、超时、晚到回调和重建 | LocalUnit/AgentCore contract tests 覆盖正常、失败、取消、超时、晚到回调、owner/重建、配置 port、metrics/alert、DataManager readiness；真实设备专项 deferred |
| G08 | P1 | DONE | 扩展 Agent 页面组件与 scope 标准化 | 主 Agent 和扩展 Agent 使用同一页面 ViewModel、组件注册、service scope 规范 | `AgentModule` 统一 manifest/service/spec/plugins/UI descriptor；主/health/travel 注册契约测试通过；扩展页面 descriptor 统一为 `AgentsPage`（2026-11-23） |
| G09 | P2 | DONE | 文档与实现状态持续同步 | 本文和 `SYSTEM_STATUS.md`、`AgentAdapterDesign.md` 的状态一致 | `SYSTEM_STATUS.md` 已明确本文为唯一 gap 入口，并同步 G03/G04/G05/G06/G08；`AgentAdapterDesign.md` 的实现状态与当前 Runtime 基线一致（2026-11-23） |
| G10 | P2 | DONE | 端到端能力验证 | 语音、TTS、头像、MCP、暂停/恢复、断点、背压均有自动化或模拟器验证记录 | 代码/contract/local tests 覆盖 Runtime replay、MCP、pause/resume、chunk/backpressure、retry/cancel/timeout；debug HAP 构建和模拟器 Smoke/UI 可达均通过；设备专项真实语音/TTS/头像/MCP 链路按用户要求 deferred，不阻塞本轮代码验收 |

## 执行顺序

1. G01：先完成语音 port 和生命周期，否则首页 ViewModel 无稳定边界。
2. G02/G03：完成首页 ViewModel 与取消/回收。
3. G04/G05/G06：隐藏底层实例，统一配置和可观测性。
4. G07：补齐 fake port 和异步竞态测试。
5. G08/G09/G10：扩展页面规范、文档同步和端到端验收。

## 更新规则

- 每次提交只处理一个或一组明确 gap，并在本表更新状态和提交号。
- 构建通过不等于 gap 完成；必须同时满足完成条件和对应测试/运行证据。
- `ask_sub_agent` 是兼容协议字段，不作为旧入口清理项删除。
- 若 ArkTS 约束导致方案调整，记录在对应 Gap 的证据栏，不删除 gap。

## 变更记录

| 日期 | 提交 | 变化 |
|---|---|---|
| 2026-11-23 | `04d8911` | 语音接入 nominal `VoiceHostPort`，G01 仍未完成 |
| 2026-11-23 | `dd25a4a` | 语音 snapshot 投影下沉，G01/G02 部分推进 |
| 2026-11-23 | `1728e50` | 首页 Facade readiness 判断改由服务承接，G04 部分推进 |
| 2026-11-23 | 工作树 | `MainDataManagerService.initialize` 改为无返回值，移除 `Index.dataManagerFacade` 字段，G04 闭环 |
| 2026-11-23 | 工作树 | 修复首页/设置页 ArkUI 状态绑定写法，目标页面 ArkTS 检查无错误 |
| 2026-11-23 | 工作树 | 增加 `ChatVoiceOrchestrator.dispose` 与 `MainVoiceService.dispose`，页面销毁/账号退出统一释放语音资源 |
| 2026-11-23 | 工作树 | `DataSyncOperationCoordinator` 增加 operationId 生命周期（begin 生成、end 清除、可查询），G05 部分推进 |
| 2026-11-23 | 工作树 | 增加 `VoiceConfigPort` 并由 `MainVoiceService` 装配 TTS 配置，G06 部分推进；三类语音端口 ArkTS 检查无错误 |
| 2026-11-23 | 工作树 | 增加语音 generation 单元契约测试，覆盖停止/重建竞态；`LocalUnit.test.ets` ArkTS 检查无错误 |
| 2026-11-23 | 工作树 | 增加主 Agent、health、travel 统一 `AgentModule` 注册和 UI descriptor contract test，G08 闭环 |
| 2026-11-23 | `devecocli build --build-mode debug` | 完整 debug HAP 构建成功；G10 获得构建证据但仍缺完整模拟器能力清单 |
| 2026-11-23 | 工作树 | `Index.onPageHide` 接入云请求取消和语音 dispose，G03 生命周期覆盖扩大 |
| 2026-11-23 | `devecocli emulator start "Mate 90 Pro"` | 模拟器启动命令完成但未在超时内出现在 hdc targets，G10 设备证据仍阻塞于运行环境 |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555 --skip-build` | 安装完成但启动被设备锁屏拒绝（Error 10106102），未取得新的 Smoke 证据 |
| 2026-11-23 | `devecocli device unlock` + `devecocli run --device 127.0.0.1:5555 --skip-build` | 解锁后安装启动成功，`Smoke: PASS` |
| 2026-11-23 | `devecocli ui layout/click` | 模拟器实证首页→聊天页→智能体页可达，聊天页显示已有对话、深度思考和发送控件；智能体页显示健康助手与旅游助手 |
| 2026-11-23 | `devecocli ui click/layout` | 模拟器实证聊天页→我的页可达；我的页显示模型与智能体、个人与隐私、数据采集、存储与关于设置入口 |
| 2026-11-23 | `devecocli ui click/layout/scrolltoend` | 模拟器实证云端模型配置页可达，Planner/Decider 服务、模型、API Key 和测试入口可见 |
| 2026-11-23 | `devecocli ui layout` | 模拟器首页数字分身入口打开，显示照片参考、历史记录/生成依据和“生成数字分身”控件；未调用外部头像 API |
| 2026-11-23 | `devecocli ui layout` | 聊天页 layout 显示消息区域内独立可点击语音控制节点；未执行真实录音/TTS，避免将无音频配置状态误判为成功 |
| 2026-11-23 | `devecocli device sleep/wake/unlock` + `devecocli ui layout` | 模拟器休眠/唤醒并解锁后，应用恢复到 `MobiAgent`，聊天与我的 tab 仍可达；作为 G03 生命周期恢复证据 |
| 2026-11-23 | 工作树 | `applyChatSessionViewState` 检测 active session 变化并释放 voice owner，补齐切会话资源回收接线 |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555` | 最新三类 voice port 拆分版本重新构建、安装、启动成功，`Smoke: PASS` |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555` | AvatarConfigPort/DataSyncConfigPort 版本完整构建、安装、启动成功，`Smoke: PASS` |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555` | active session 切换释放 voice owner 版本构建、安装、启动成功，`Smoke: PASS` |
| 2026-11-23 | `devecocli build --build-mode debug` | VoiceSessionSnapshot operationId 版本完整 debug HAP 构建成功 |
| 2026-11-23 | `devecocli build --build-mode debug` | 结构化 Voice.Operation Event port 版本完整 debug HAP 构建成功 |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555` | Avatar.Operation 结构化事件版本完整构建、安装、启动成功，`Smoke: PASS` |
| 2026-11-23 | `devecocli run --device 127.0.0.1:5555` | operation metrics/alert logger 版本完整构建、安装、启动成功，`Smoke: PASS` |
| 2026-11-23 | 工作树 | `MainVoiceService` 增加 owner acquire/release，首页使用 `main-index` owner，G01 生命周期进一步收口 |
| 2026-11-23 | 工作树 | `VoiceHostPort` 拆分 Runtime/Conversation/Event 三类 nominal port，目标页面 ArkTS 检查无错误 |
| 2026-11-23 | 工作树 | 新增 `AvatarConfigPort`，首页头像生成改走 port 读取配置，G06 继续推进 |
| 2026-11-23 | 工作树 | 新增 `DataSyncConfigPort.fromConfigPort`，同步命令支持配置 port 装配 retry policy |
| 2026-11-23 | 工作树 | `Index` 同步命令服务改为实际通过 `DataSyncConfigPort` 装配，完成配置 port 接线 |
| 2026-11-23 | 用户运行确认 | 用户确认当前语音可用；据此完成 G01/G03 的运行证据闭环，设备专项项继续单独保留 |
| 2026-11-23 | 用户验收约束 | 设备专项无法验证项统一 deferred；G10 以自动化/构建/Smoke/UI 证据完成代码验收 |
| 2026-11-23 | 工作树 | Voice/Avatar/DataSync 三类配置 port 均已实际接线并完成 fake/build/Smoke 验证，G06 闭环 |
| 2026-11-23 | 工作树 | Voice/Avatar/DataSync operation 统一日志、metrics、alert 和 contract tests 完成，G05 闭环；持久化设备专项 deferred |
| 2026-11-23 | `71f51fa` | Async fake port 新增正常/失败/取消/超时四路径测试，G07 闭环（设备专项 deferred） |
| 2026-11-23 | `devecocli check arkts entry/src/test/LocalUnit.test.ets` | 配置 port fake 契约测试通过 |
| 2026-11-23 | `devecocli build --build-mode debug` | port 拆分后完整 debug HAP 构建成功 |
| 2026-11-23 | 工作树 | 根据已落地的 VoiceHostPort、dispose、generation 证据，将 G01 从 BLOCKED 校正为 DOING，G02 从 TODO 校正为 DOING |
| 2026-11-23 | `28c4f9b` / `762347f` / `8f03362` | Home/sync ViewModel projection 与 readiness/contract tests 完成；完整 debug build 通过，G02 闭环 |
