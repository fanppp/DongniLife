# 懂你 Life（DongniLife）

> 懂你的生活，也懂你下一步。

基于 HarmonyOS 的个人 AI 助手。以**本地 Memory** 为核心：按用户授权收集、整理、检索个人记忆，在首页和桌面卡片提供主动建议，并通过云端模型对话与图片理解辅助生活安排。

## 第一版范围

PersonalIntelligence HAR 接入分支已接入 Memory、推荐与 Feedback 服务。当前直接使用已登录的华为账号作为本地稳定身份；服务端身份验证后续再接入。接入方式与验证结果见 [接入说明](docs/PersonalIntelligenceIntegration.md)。

- 本地个人记忆：`datamanager` 负责现有采集与索引，PersonalIntelligence HAR 提供可追溯记忆、推荐投递和反馈能力
- 个人记忆 Agent（`entry/src/main/ets/agents/personal-memory`）：按授权查询本机记忆
- 主对话（云端模型 + ReAct + 记忆查询工具）、图片附件理解
- 首页主动卡片与建议、足迹汇总、图库分析、日历、邮件、语音、设置中心
- 首页任务执行与对话中的手机操作：用户确认后由云端 Agent 操作本机应用，见[千问协同](#千问协同)和[在对话中操作手机](#在对话中操作手机)
- 系统分享面板接收截图、隐私授权与数据管理

## 当前能力边界

- **手机 GUI 自动化已接入代码，真机验证尚未完成**：首页任务执行、聊天工具 `run_mobile_gui_task` 和千问协同交接所需的手机自控、动作解析、确认与取消链路已从 `D:\000agent\mobiinfra-oh` 迁入，并通过构建与合约测试；端到端真机验收仍在进行。任务页的 WorkflowRunner、预置工作流和后台自动采集没有接入，详见 [系统现状](docs/SYSTEM_STATUS.md)。
- **Qwen 作为云模型服务的专用接入与联调尚未完成**：千问协同指把需求交给手机上的千问 App 处理；若要直接调用 Qwen 模型服务，当前云模型客户端支持可配置的 OpenAI 兼容服务地址，鉴权、模型参数、流式输出、工具调用和图像输入能力需按实际使用的服务逐项验证。
- 远程 Codex、PC companion、bridge、PC Server 连接
- 本地端侧大模型推理（MNN / HiAI / NPU 及模型下载、本地聊天模式）
- 后台自动读取第三方 App 行为；GUI 操作只由用户主动发起并逐次确认

C++ 侧仅保留 `napi_stub.cpp` 空实现，`libentry.so` 不再承载本地推理。

## 千问协同

首页「猜你喜欢」的每条推荐都可以点击「执行」，在弹出的面板中选择执行方式，并在下发前修改任务描述：

| 执行方式 | 行为 |
| --- | --- |
| 操控手机完成 | 云端 Agent 打开目标应用，按任务逐步操作，完成后回到懂你 Life |
| 千问协同完成 | 云端 Agent 只负责打开千问、在新对话中发送需求；消息发出后结束手机操作并停留在千问，后续由千问处理 |

只有适合交给千问的推荐（例如淘宝/天猫购物、饿了么外卖、飞猪/高德出行、公开知识问答与资讯查询）才会启用「千问协同完成」，其余推荐会说明原因并只提供手机执行。出行规划的千问需求最多 300 字，其余任务为一句话、最多 60 字。发送成功只代表完成交接，不会把购物、订餐等需求标记为已完成。

执行链路与 `mobiinfra-oh` 一致：手机通过本机无线调试端口控制自身，每一步由配置的云端 Decider 根据截图决策。使用前需要：

1. 按上游说明开启开发者模式与无线调试，并在「我的 → 手机 HDC」填写 IP 和端口，完成连接测试。
2. 在「我的 → 模型与智能体」配置云端 Planner 和 Decider；Decider 需要支持图片输入的模型。
3. 已登录华为账号；使用千问协同时，手机上已安装并登录千问。

执行期间屏幕上会出现浮窗，可暂停或终止任务；执行日志在开启 Debug 后显示。

### 在对话中操作手机

主 Agent 带有一个手机操作工具 `run_mobile_gui_task`（对应上游的聊天手机 GUI 任务）。在「聊天」页直接说出要在手机 App 里完成的事，例如“帮我在淘宝搜索 300 元以内的通勤背包，不下单”，主 Agent 会调用这个工具，执行链路与上面的「操控手机完成」相同。

1. 主 Agent 把需求整理成一句任务，先弹窗请你确认；点「拒绝」或关闭弹窗都不会操作手机，也不会再次发起。
2. 确认后由云端 Agent 打开对应应用逐步操作，完成后回到懂你 Life，并把实际操作的应用和动作返回给主 Agent，由它向你汇报。
3. 购物、下单、支付、转账、发送消息类需求，除非你明确要求完成，任务里会写明停止点（不下单、不支付、不发送）。
4. 对话的停止按钮和浮窗的「终止」都会立即停止手机操作。手机任务执行期间，这一轮对话的时限会自动延长，其他对话仍保持默认时限。

商品、数量、预算等条件不完整时，主 Agent 会先向你确认再操作。把需求交给千问 App 也可以通过对话提出，例如“用千问查一下……”。

相关实现位于 `agents/phone/PhoneGuiTaskTool.ets`（工具定义与确认流程）、`services/agent/PhoneAgentTaskRunner.ets`（任务入口）、`utils/selfhdc/`（手机自控）和 `utils/AgentLoopRunner.ets`（Agent 循环）。

## 构建

环境：DevEco Studio（本机 `D:\soft_installed\DevEco Studio`），HarmonyOS SDK。

```bash
export DEVECO_SDK_HOME="D:/soft_installed/DevEco Studio/sdk"
export PATH="/d/soft_installed/DevEco Studio/jbr/bin:$PATH"
"/d/soft_installed/DevEco Studio/tools/hvigor/bin/hvigorw.bat" \
  assembleHap --mode module -p module=entry@default -p product=default --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

签名材料在 `.sign/`（已 gitignore，含本机口令，勿入库）。

## 主壳结构

底部 5 个 tab：首页 / 汇总 / 聊天 / 智能体 / 我的（`pages/main/MainTabConfig.ets`）。另有鸿蒙桌面服务卡片入口。
`pages/Index.ets` 为主入口，串联各业务页面与本地 Memory。

## 云模型与后续扩展

主 Agent 和图片理解通过统一云模型客户端调用服务。Qwen 可作为后续兼容模型服务候选，但当前没有针对 Qwen 的专用 Provider 实现或端到端验收；配置成功也不代表图像、流式和工具调用均可用。手机 GUI 操作属于受控的可选能力：只在用户主动发起并确认后执行，每一步由确定性动作解析和校验后再下发到设备，模型输出不会直接变成 shell 命令。

## 说明

`tools/` 下是从上游 `mobiinfra-oh` 工程裁剪、剔除无关能力时使用的脚本，保留以便复现裁剪过程。
