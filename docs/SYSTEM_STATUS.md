# 懂你 Life · 系统现状与待做清单

> 更新：2026-11-18（commit b25b49d 后）。本文档只描述**当前代码真实状态**；
> 设计过程稿见 `docs/SubAgentsDesign.md`、`docs/RecommendationDesign.md`（含审核记录），
> 产品范围见 `docs/PRODUCT_REQUIREMENTS_V1.md`。

## 一、系统全景（现在的 App 长什么样）

鸿蒙 AI 助手 App（`com.dongni.life`，单 HAP，全云端模型）。用户日常用它：分享截图、
和主 Agent 聊天、看首页提醒/推荐、管理个人资料。系统按授权采集日程/图库/聊天等数据，
整理成个人记忆（datamanager），在此之上长出三层智能能力：

```
┌────────────────────────────────────────────────────────────┐
│  呈现层：4+1 Tab（首页/汇总/聊天/智能体/我的）                 │
│          首页「此刻推荐」· 智能体页（子Agent列表+记忆+审计）     │
├────────────────────────────────────────────────────────────┤
│  智能层                                                     │
│   ├─ 主 Agent（ChatReactAgent ReAct 循环，聊天页）            │
│   ├─ 子 Agent 框架 agents/（health/travel，沙箱隔离）         │
│   └─ 推荐管线 recommend/（触发式推荐，meal+express 场景）      │
├────────────────────────────────────────────────────────────┤
│  数据层：datamanager/（daily-log→索引→画像→待办推荐）          │
│          UserProfileStore（手填资料卡，字段定义驱动）           │
│          SubAgentMemory（各子Agent私有记忆，沙箱内）            │
└────────────────────────────────────────────────────────────┘
```

## 二、各模块现状

### 2.1 子 Agent 框架（`entry/src/main/ets/agents/`，13 文件）✅ 已实现已接线

- **架构**：复用主聊天的 ChatReactAgent harness，经 `SubAgentLoop` 端口注入
  （生产 ReactLoop / 评测 ScriptedLoop）。`SubAgentSpec` 是唯一扩展点：
  新子 Agent = 一个 spec 文件 + 装配处 register。
- **隔离**：每 Agent 沙箱 `<filesDir>/agents/<id>/{memory,audit,workspace}`，
  `resolve()` 九条防逃逸校验；记忆串行写队列；子 Agent 间不互通，
  主 Agent 经 Registry 只读访问（readMemory/listAuditFiles/readAuditRecord）。
- **可观测/可审计**：三段式审计（started 先落盘→事件→终态），结构化 toolCalls，
  失败也留痕；hilog 统一走 AppLogger。
- **可评测**：ScriptedLoop 确定性用例 E1-E4（沙箱逃逸/记忆隔离/审计完整/越权工具），
  代码就位（执行挂载属 C4 待办）。
- **已接线**（commit 1b18432）：
  - 功能1：底部第5个 Tab「智能体」→ AgentsPage 列表（名称/能力/记忆数/任务数）→
    详情页看该 Agent 的记忆条目（进餐/旅游记录）与审计流水。
  - 功能2：主→子自动路由 = `ask_sub_agent` 工具注册进主 Agent 工具表，
    主 Agent 在 ReAct 循环里自主决定转交健康/旅游任务。
- **边界**：health/travel 领域工具集为空（只有内置 save_memory/recall_memory），
  领域工具随功能迭代加。

### 2.2 推荐管线（`entry/src/main/ets/recommend/`，15 文件）✅ P1+P2 已实现已接线

- **管线**：信号→触发器→上下文装配→脱敏→候选生成→排序去重→推荐池→呈现。
  `RecScenario` 是扩展点（P2 express 接入时 meal 框架零改动，已验证）。
- **P1 多餐饮食（meal）**：饭点 time_window + meal_logged（health memory ID集合hash）
  触发；4 条端侧规则（外卖偏多/本餐未记录/辛辣偏多/蛋白不足）；首页「此刻推荐」
  section（空池隐藏）+ 三态反馈（有用/不感兴趣/完成）→ 主题级冷却
  （dismissed×2→7天，useful/completed 解除，1分钟去重）。
- **P2 快递取件（express）**：分享截图保存时识别 pickup/order → RecSignals 文件
  持久化（TTL 3天）→ 触发「取快递」推荐（desc 含驿站+取件码，证据 ref=signal-<id>）；
  completed 反馈消费信号（一次性语义，onFeedback 钩子）。
- **幂等**：`scenario+timeSlot+businessDate+contextHash` 键；contextHash 装配期
  预计算（无循环）；夜宵跨午夜归 21:00 起始日；RecService 单一可注入时钟。
- **隐私（硬纪律，已评测验证）**：`RecSafeContext` 是所有外发模型请求唯一形态；
  toSafeContext 丢弃原文/坐标/姓名；标签抽取协议 = 白名单词表 + SYNONYM_TAGS +
  否定窗（"不吃辣"→avoid:辛辣）+ 正负冲突双丢弃；审计只存白名单摘要；
  模板文案（title/desc/reason）仅端侧展示与落池，绝不外发。
- **决策层**：端侧规则粗排（P1/P2 精排关闭）；`IDecisionModelClient` 抽象 +
  RuleDecisionClient（默认）+ JevClient（配置门控，未启用）+ FakeJevClient（测试）；
  Jev→Rule 回退链已评测验证。

### 2.3 用户画像（现状答复，无代码变更）

- **两条来源**：① 手填资料卡（UserProfileStore 字段定义驱动，含家/工作地经纬度，
  可信度最高）；② 系统推断画像（ConsolidationService 整理 daily-log →
  IndexService.loadProfileMarkdown）。
- **消费**：合流进 system prompt 注入**所有**模型入口（主聊天/小艺A2A/情绪陪伴/
  子Agent/首页推荐/此刻推荐管线，UserProfilePrompt 公共模块）。
- **已知缺口**：系统推断画像无 UI 展示页（用户看不全"完整画像"，只能看手填一半）。

### 2.4 验证现状（诚实边界）

- **编译**：hvigorw assembleHap BUILD SUCCESSFUL 0 error，signed hap 产出；
  每次都用探针实验确认新文件真进 ArkTS 编译图（防"未引用不编译"假绿）。
- **逻辑评测**：node harness（tsc 编 CJS + fs/crypto 真桩）**实跑**：
  agents E1-E4 + recommend pure/decision-fallback/integration-meal/integration-express
  全过（TOTAL FAILURES: 0）。评测中发现并修复的真 bug：时钟源混用（RecService
  内部 Date.now 与场景注入时间不一致导致幂等误判）。
- **装机实测：未做**。无真机、模拟器未运行、无已配置 AVD 镜像（需用户在 DevEco
  Device Manager GUI 创建并启动）。以下链路仅编译+逻辑验证，未经真机：
  智能体 Tab 交互、ask_sub_agent 真实模型路由、此刻推荐 UI 展示与反馈点击、
  快递分享→信号→推荐全链路。
- **Jev**：本机实测 api.typesafe.ai 不可达（HTTP=000，2026-11-18）；真实联调 =
  独立验收项（需网络可达 + API key，key 走 env→rawfile 注入不入库）。

## 三、待做清单（按优先级）

### 3.1 近期（等设备/等确认）

| # | 事项 | 依赖 | 说明 |
|---|---|---|---|
| T1 | **装机实测**：子Agent Tab/路由 + 此刻推荐 + 快递链路 | 用户启动模拟器或连真机 | 走查剧本：记一餐→饭点出推荐→反馈→池变化；分享快递截图→取件推荐→完成→信号消费；聊天发健康任务→ask_sub_agent 转交→子Agent沙箱有记忆与审计 |
| T2 | E1-E4 + recommend 评测挂进 `entry/src/test/`（CI 化） | hvigor test 脚手架确认 | 评测代码已就位（agents/health/HealthEvalCases、recommend/*EvalCases），差 test 入口挂载 |
| T3 | 完整画像展示页（堵 §2.3 缺口） | 需用户确认做不做 | 把 loadProfileMarkdown 的系统推断画像呈现给用户，与手填资料页并列或合并 |

### 3.2 推荐管线后续期（设计稿已定，见 RecommendationDesign §10）

| # | 事项 | 依赖 |
|---|---|---|
| T4 | P3 行程位置场景（trip）：LOCATION 权限申请 + LocationLabel 实现（haversine 围栏已写好待接）+ 高德 regeocode/place-around 扩展 + travel memory 结构化行程要点 | module.json5 权限 + 用户授权流程 |
| T5 | P4 桌面主动卡片：FormExtensionAbility + form_config（整个未开工），onUpdateForm 只读 pool.json，postCardAction 反馈回写 | PRD 第4章里程碑 |
| T6 | Jev 真实联调（配置门控已留好） | 网络可达 + API key |
| T7 | LLM 文案润色启用（llmPrompt 接口已留位，P1/P2 纯端侧模板） | 真机体验评估后决定 |
| T8 | 首页三推荐区（待办/此刻/猜你喜欢）长期融合评估 | P3 后 |

### 3.3 子 Agent 框架后续（设计稿 SubAgentsDesign §9）

| # | 事项 | 说明 |
|---|---|---|
| T9 | health 领域工具（饮食照片分析→结构化餐食） | 现在餐食靠关键词解析 memory 文本，照片分析可提升信号质量 |
| T10 | travel 行程结构化（目的地+日期落成 RecSignal 或结构化 memory） | P3 trip 场景的前置 |
| T11 | ChatReactAgent/ChatToolRegistry 依赖抽象（C5/C6） | 根治 mock 注入与 trace 文本解析，非紧急 |
| T12 | 子 Agent run 完成事件推送（替代首页轮询检查 meal_logged） | 非紧急 |

### 3.4 工程债备忘

- Index.ets 已 4100+ 行，推荐/子Agent 接线都在里面；再长下去应考虑把
  recService/subAgentRegistry 装配抽成独立 controller 类。
- 审计与信号文件只增不删（设计如此），产品化时需要清理策略（按天数滚动）。
- `docs/PRODUCT_REQUIREMENTS_V1.md` 的六支柱中：桌面卡片（第4章）未开工、
  位置/剪切板采集未开工、分享链路已通但推荐联动是 P2 才补上的。

## 四、Git 近况（本轮工作）

```
b25b49d 推荐模块 P2：快递取件场景（express）
12e637b 推荐模块 P1：多餐饮食场景 + 首页「此刻推荐」
1b18432 接入子 Agent：智能体 Tab + 主 Agent 自动路由（功能1/2）
fa648b7 新增子 Agent 框架（agents/）          ← 从混合 commit 拆出
6c7c05d 补齐资料卡改版+截图分享洞察层           ← 另一会话的工作
e02606c 用户资料抽成公共可变区，全模型入口注入    ← 另一会话的工作
```

分支 master，无 remote（纯本地）。备份分支 `backup-before-split-c51630f`
（拆分前快照，确认无误后可删）。
