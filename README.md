# 懂你 Life（DongniLife）

> 懂你的生活，也懂你下一步。

基于 HarmonyOS 的个人 AI 助手。以**本地 Memory** 为核心：按用户授权收集、整理、检索个人记忆，在首页和桌面卡片提供主动建议，并通过云端模型对话与图片理解辅助生活安排。

## 第一版范围

PersonalIntelligence HAR 接入分支已接入 Memory、推荐与 Feedback 服务。当前直接使用已登录的华为账号作为本地稳定身份；服务端身份验证后续再接入。接入方式与验证结果见 [接入说明](docs/PersonalIntelligenceIntegration.md)。

- 本地个人记忆：`datamanager` 负责现有采集与索引，PersonalIntelligence HAR 提供可追溯记忆、推荐投递和反馈能力
- 个人记忆 Agent（`entry/src/main/ets/agents/personal-memory`）：按授权查询本机记忆
- 主对话（云端模型 + ReAct + 记忆查询工具）、图片附件理解
- 首页主动卡片与建议、足迹汇总、图库分析、日历、邮件、语音、设置中心
- 系统分享面板接收截图、隐私授权与数据管理

## 当前能力边界

- **手机 GUI 自动化尚未接回运行时**：当前保留工作流类型、存储和配置文件；Self-HDC、动作解析、WorkflowRunner 与聊天 GUI 任务执行链尚未接入。`D:\000agent\mobiinfra-oh` 中有可参考的实现，迁移与真机验证仍是后续工作，详见 [系统现状](docs/SYSTEM_STATUS.md)。
- **Qwen 尚未完成专用接入与联调**：当前云模型客户端支持可配置的 OpenAI 兼容服务地址；需针对目标 Qwen API 验证鉴权、模型参数、流式输出、工具调用和图像输入能力。
- 远程 Codex、PC companion、bridge、PC Server 连接
- 本地端侧大模型推理（MNN / HiAI / NPU 及模型下载、本地聊天模式）
- 后台自动读取第三方 App 行为；未来 GUI 采集将由用户主动触发并逐个平台验证

C++ 侧仅保留 `napi_stub.cpp` 空实现，`libentry.so` 不再承载本地推理。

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

主 Agent 和图片理解通过统一云模型客户端调用服务。Qwen 可作为后续兼容模型服务候选，但当前没有针对 Qwen 的专用 Provider 实现或端到端验收；配置成功也不代表图像、流式和工具调用均可用。GUI 自动化同样属于受控的可选能力，当前只完成参考工程调研，未在本项目启用执行。

## 说明

`tools/` 下是从上游 `mobiinfra-oh` 工程裁剪、剔除无关能力时使用的脚本，保留以便复现裁剪过程。
