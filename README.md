# 懂你 Life（DongniLife）

> 懂你的生活，也懂你下一步。

基于 HarmonyOS 的个人 AI 助手第一版。以**本地 Memory** 为核心：按用户授权收集、整理、检索个人记忆，在桌面提供主动建议，并通过云端模型对话与图片理解辅助生活安排。

## 第一版范围

PersonalIntelligence HAR 接入分支已接入 Memory、推荐与 Feedback 服务。当前直接使用已登录的华为账号作为本地稳定身份；服务端身份验证后续再接入。接入方式与验证结果见 [接入说明](docs/PersonalIntelligenceIntegration.md)。

- 本地个人记忆（`entry/src/main/ets/datamanager`）：事件采集、索引、整合、推荐、数字分身
- 个人记忆 Agent 扩展能力（`entry/src/main/ets/agent`，`PersonalMemoryAgentAbility`）：按授权查询本机记忆
- 主对话（云端模型 + ReAct + 记忆查询工具）、图片附件理解
- 首页主动卡片与建议、足迹汇总、图库分析、日历、邮件、语音、设置中心
- 系统分享面板接收截图、隐私授权与数据管理

## 第一版不包含（已从工程中物理移除）

- 手机 GUI 自动化（selfhdc / AgentActionParser / WorkflowRunner / MobileGuiTask / 浮窗）
- 远程 Codex、PC companion、bridge、PC Server 连接
- 本地端侧大模型推理（MNN / HiAI / NPU 及模型下载、本地聊天模式）
- 微信自动采集（依赖 GUI 滑动）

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

底部 4 个 tab：首页 / 汇总 / 聊天 / 我的（`pages/main/MainTabConfig.ets`）。
`pages/Index.ets` 为主入口，串联各业务页面与本地 Memory。

## 说明

`tools/` 下是从上游 `mobiinfra-oh` 工程裁剪、剔除无关能力时使用的脚本，保留以便复现裁剪过程。
