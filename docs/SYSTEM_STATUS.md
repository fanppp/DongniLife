# 懂你 Life · 系统现状与待做清单

> 更新：2026-11-19（截图意图分发落地后）。本文档只描述**当前代码真实状态**；
> 设计过程稿见 `docs/AgentAdapterDesign.md`、`docs/RecommendationDesign.md`、
> `docs/TripScenarioDesign.md`（P3 详设，含 codex 4 轮审核记录）、
> `docs/IntentRoutingDesign.md`（意图分发，一轮窄审），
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
│   ├─ 扩展 Agent 框架 agents/（health/travel，沙箱隔离）         │
│   └─ 推荐管线 recommend/（触发式推荐，meal+express 场景）      │
├────────────────────────────────────────────────────────────┤
│  数据层：datamanager/（daily-log→索引→画像→待办推荐）          │
│          UserProfileStore（手填资料卡，字段定义驱动）           │
│          AgentMemory（各子Agent私有记忆，沙箱内）            │
└────────────────────────────────────────────────────────────┘
```

## 二、各模块现状

### 2.1 扩展 Agent 框架（`entry/src/main/ets/agents/`，13 文件）✅ 已实现已接线

- **架构**：复用主聊天的 ChatReactAgent adapter，经 `AgentLoop` 端口注入
  （生产 ReactLoop / 评测 ScriptedLoop）。`AgentModule` 是唯一扩展点：
  新扩展 Agent = 一个 AgentModule 文件 + 装配处 register。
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
- **边界**：health 领域工具集为空（只有内置 save_memory/recall_memory）；travel 已有
  `save_trip` 领域工具（P3，行程落结构化信号），领域工具随功能迭代加。

### 2.2 推荐管线（`entry/src/main/ets/recommend/`，17 文件）✅ P1+P2+P3 已实现已接线

- **管线**：信号→触发器→上下文装配→脱敏→候选生成→排序去重→推荐池→呈现。
  `RecScenario` 是扩展点（P2 express、P3 trip 接入时 meal 框架零改动，已验证）。
- **P1 多餐饮食（meal）**：饭点 time_window + meal_logged（health memory ID集合hash）
  触发；4 条端侧规则（外卖偏多/本餐未记录/辛辣偏多/蛋白不足）；首页「此刻推荐」
  section（空池隐藏）+ 三态反馈（有用/不感兴趣/完成）→ 主题级冷却
  （dismissed×2→7天，useful/completed 解除，1分钟去重）。
- **P2 快递取件（express）**：分享截图保存时识别 pickup/order → RecSignals 文件
  持久化（TTL 3天）→ 触发「取快递」推荐（desc 含驿站+取件码，证据 ref=signal-<id>）；
  completed 反馈消费信号（一次性语义，onFeedback 钩子）。
- **P3 行程位置（trip，2026-11-19 落地）**：travel 扩展 Agent `save_trip` 工具落结构化
  行程信号（`recommend/signals/trip.json`，含 ttlDays/arrived/arrivedCity/arrivedPois）；
  三触发（trip_planned 首页恒发 / location_fence 围栏迁移 / location_fence 到达城市）；
  三条端侧规则 R1 行前提醒 / R2 在途推荐（高德 place/around top3 POI）/ R3 到家联动，
  优先序 R2>R3>R1，每信号≤1条；仅 R2 completed 消费信号。**网络/定位放 probe 探测层**
  （RecScenarioDeps 全同步，场景内零网络），产物经 `trigger.payload`（TripFencePayload）
  传入；崩溃恢复靠到达结果随 arrived=true 同一次 add 原子持久化，分支B 零网络补发；
  改目的地用 `consumeOverlapping`（闭区间）先删重叠旧信号，杜绝旧城市 stale 补发。
  详设 `docs/TripScenarioDesign.md`（codex 4 轮到「可以开工」）。
- **幂等**：`scenario+timeSlot+businessDate+contextHash` 键；contextHash 装配期
  预计算（无循环）；夜宵跨午夜归 21:00 起始日；RecService 单一可注入时钟。
- **隐私（硬纪律，已评测验证）**：`RecSafeContext` 是所有外发模型请求唯一形态；
  toSafeContext 丢弃原文/坐标/姓名；标签抽取协议 = 白名单词表 + SYNONYM_TAGS +
  否定窗（"不吃辣"→avoid:辛辣）+ 正负冲突双丢弃；审计只存白名单摘要；
  模板文案（title/desc/reason）仅端侧展示与落池，绝不外发。**P3 trip 目的地/城市/POI
  原文同样只进池与 UI，不进 SafeContext（recToSafeContext 不读 signals，已核实）；
  trip 场景 llmPrompt 恒 null（评测断言），坐标只发高德做城市反查/周边搜索。**
- **决策层**：端侧规则粗排（P1/P2/P3 精排关闭）；`IDecisionModelClient` 抽象 +
  RuleDecisionClient（默认）+ JevClient（配置门控，未启用）+ FakeJevClient（测试）；
  Jev→Rule 回退链已评测验证。

### 2.2b 截图意图分发（`utils/ShareIntentRouter.ets` 等）✅ 新增（本轮）

- **多意图提取**：ShareInsightService 模型输出增 `intents[]`（type/confidence/detail/fields），
  端侧白名单（trip/express/food）+ confidence≥0.5 门槛 + 降序取前 3；模型不可用 fallback 恒空。
  搭现有 chatPlanner 调用顺风车，零新增网络请求。
- **意图→处理器注册表**（照 RecScenario 模式）：`INTENT_HANDLERS` 数组 = 单一扩展点，
  新意图 = 新 handler + 数组加一行。半自动：结果页出「建议卡」，用户点确认才 execute。
- **三处理器**：
  - trip → `agents/travel/TripSignalWriter.ets` 的 `saveTripSignal`（从 executeSaveTrip
    抽出的单一实现：校验+consumeOverlapping+落信号+travel 沙箱记忆；聊天 save_trip
    工具改为薄壳调同一函数，两条链路同一代码路径）。
  - express → 端侧校验 picked_up≠true 才出卡；execute 落 express 信号
    （place=驿站, order=取件码）。**收编**：ShareMemoryWriter 不再自动落快递信号，
    统一改为意图确认制（行为变化：保存为事实/待办不再顺带触发取件推荐）。
  - food → 写 health 沙箱记忆 `用户用餐记录：… 吃了 …`，含 MEAL_KEYWORDS 关键词，
    meal 场景推荐零改动接通。诚实边界：AgentMemory.createdAt=写入时刻，
    餐段猜定可能偏移（晚上确认午餐截图会被猜成宵夜段），根治属 T9 结构化餐食。
- **UI**：ShareResultPage 每张截图卡下 `IntentCards` 区（title/summary/忽略/确认按钮，
  已执行→"已添加 ✓"禁用），状态一律按 proposal.uid（装配期稳定键）增删，
  敏感内容过既有 showAlertDialog 确认流。
- **验证**：node adapter `devecocli check arkts`（新增）实跑
  pure/integration 两套全过（验收矩阵 1-6：门槛/白名单/降序/uid/信号落盘/
  consumeOverlapping/express 字段/food→MealScenario.assemble 公开路径消费/fallback 空）；
  trip adapter 五套回归全过 TOTAL FAILURES:0；assembleHap BUILD SUCCESSFUL+signed hap
  （编译期 warning 落在 ShareResultPage 新代码行 = 编译图证据）。**装机未测**（设备离线）→ 并入 T1。

### 2.2c 定位服务（`utils/RecLocationService.ets` + `recommend/LocationLabel.ets`）✅ P3 新增

- **单次定位**：`geoLocationManager.getCurrentLocation`（首页可见时，10 分钟节流，8s 超时，
  失败安全不 throw）；不做后台订阅/持续定位（三方 App 功耗与权限边界，产品边界见设计稿 §3）。
- **围栏语义化**：`recFenceLabel`（P1 写好的 haversine 300m 围栏首次接活）→ 在家/在公司/离家Xkm；
  家/公司坐标取自 UserProfileStore（资料卡手填的高德经纬度）。
- **迁移检测**：持久化基线 `recommend/location-state.json`（schemaVersion+lastLabel+updatedAt）；
  基线新鲜(≤24h)且标签变化才产 transition（首次/过旧/未知版本只重建基线，防长期离线误报到家）。
- **失效代际**：关「位置服务」开关 → bump generation + 清缓存 + 删基线；在途 probe 写回前
  校验代际，防旧值回灌。
- **权限**：module.json5 声明 APPROXIMATELY_LOCATION + LOCATION；设置页「位置服务」开关
  （采集设置内，默认关）打开时 requestPermissionsFromUser；只授权模糊 → 降级文案（围栏失效、
  城市级到达仍可用）。
- **城市反查**：复用 GalleryReverseGeocoder（WGS84→高德 convert + regeo），仅在有活跃 trip
  信号且不在家/公司时执行（省配额）；到达判定用 normalizeCityName canonical 全等（非包含匹配）。

### 2.3 用户画像（现状答复，无代码变更）

- **两条来源**：① 手填资料卡（UserProfileStore 字段定义驱动，含家/工作地经纬度，
  可信度最高）；② 系统推断画像（ConsolidationService 整理 daily-log →
  IndexService.loadProfileMarkdown）。
- **消费**：合流进 system prompt 注入**所有**模型入口（主聊天/小艺A2A/情绪陪伴/
  子Agent/首页推荐/此刻推荐管线，UserProfilePrompt 公共模块）。
- **已知缺口**：系统推断画像无 UI 展示页（用户看不全"完整画像"，只能看手填一半）。

### 2.4 验证现状（诚实边界）

- **编译**：hvigorw assembleHap BUILD SUCCESSFUL 0 error，signed hap 产出（33MB，
  entry-default-signed.hap，2026-11-19）。P3 编译图证据：首次构建曾**因 SettingsCenterPage
  内 P3 新代码的 3 个 ArkTS 错误而 FAIL**（PermissionRequestResult 命名空间/any 联合类型），
  修复后才转绿——错误定位在新文件内即证明编译器真进入了 P3 代码（Index.ets 有 18 处
  TripScenario/RecLocationService 引用，新文件均在可达 import 图内）。
- **逻辑评测**：node adapter（tsc 编 CJS + fs/crypto 真桩）**实跑**（工具 `devecocli build --build-mode debug`）：
  recommend 五套 pure-meal/integration-meal/integration-express/pure-trip/integration-trip
  全过（TOTAL FAILURES: 0，本轮实跑输出）。P3 评测覆盖围栏基线/迁移/过旧/未知版本、
  城市归一化、信号 TTL/到达字段合并/consumeOverlapping、payload 逐字段解析、R1/R2/R3 规则与优先序、
  反馈消费、幂等复用、SafeContext 脱敏（目的地/城市/POI 零泄漏）、过期时间、代际保护。
  meal+express 回归同跑全过（证明 P3 改的共享 RecSignals/RecTypes 未破坏 P1/P2）。
  注：P3 给 AgentAdapterToolEnv 加了 filesDir 字段、travel 加 save_trip 工具；agents E1-E4
  评测不直接构造 env（走 Runner），未受签名变更影响，但本轮未重跑 agents 套件（仅 recommend 五套）。
  历史发现并修复的真 bug：时钟源混用（RecService 内部 Date.now 与场景注入时间不一致导致幂等误判）。
- **装机实测（T1，2026-11-19 真机 4DV0224B07017774 走查）**：已验证 ✅：
  App 安装启动零 JS_ERROR；智能体 Tab（health 记忆4条/任务4次、travel 列表+详情页记忆/审计/聊天区渲染）；
  此刻推荐 meal 卡「加点蛋白质？」真实出卡，点「不感兴趣」→ feedback.json(dismissCount=1)+
  feedback-log(kind=dismissed)+pool item state='dismissed' 全部落盘（60s 去重窗挡住连点，符合设计）；
  **聊天 save_trip→saveTripSignal 抽取后复用**：发"明天去杭州出差"→trip 信号落盘
  (place=杭州,time=2026-11-20~2026-11-22,ttlDays=4)+travel 沙箱记忆(source='tool')；
  **首页 trip R1 行前提醒**「出发去杭州/明天出发今晚收拾行李」出卡；
  **截图分享→trip 意图卡**：分享高铁票截图→「识别到的意图/上海·11-25/交给旅游助手」卡渲染→
  点确认→「已添加 ✓」+信号落盘+travel 记忆（与聊天链路同一 saveTripSignal）；
  **express 负面用例**：分享菜鸟包裹截图（内容含"已从驿站取出"=已取件）→意图卡正确不出；
  consumeOverlapping 正确性：杭州(11-20~22)与上海(11-25)日期不重叠，两信号共存未误删。
  未验证（本轮条件不具备）：LOCATION 权限弹窗三分支+真机定位围栏（用户未开位置服务开关）、
  到达城市→高德 regeo/place-around 在途推荐（人不在目的地城市）、express 意图卡正面用例
  （未分享未取件截图）、ask_sub_agent 主聊天真实模型转交（历史链路，未重测）。
  测试数据已清理（trip 信号/travel 记忆/相册测试图/meal dismiss 反馈）。
- **Jev**：本机实测 api.typesafe.ai 不可达（HTTP=000，2026-11-18）；真实联调 =
  独立验收项（需网络可达 + API key，key 走 env→rawfile 注入不入库）。
- **P3 网络依赖诚实边界**：高德 place/around、regeocode、getCurrentLocation 均需真机+
  网络+权限，adapter 内不打桩这些（纯逻辑段全评测，网络/定位段留真机验收）。

## 三、待做清单（按优先级）

### 3.1 近期（等设备/等确认）

| # | 事项 | 依赖 | 说明 |
|---|---|---|---|
| T1 | ~~**装机实测**~~ ✅ **主体已走查**（2026-11-19 真机，详见 §2.4）：智能体Tab/此刻推荐反馈落盘/聊天save_trip/trip行前提醒/**截图分享trip意图卡→确认→信号落盘**/express已取件负面用例 均通过。残留待验：LOCATION权限三分支+定位围栏（需开位置服务开关）、到达城市在途推荐（需人在目的地）、express意图卡正面用例（分享未取件截图） | 用户配合开开关/换地点/分享未取件图 | — |
| T2 | E1-E4 + recommend 评测挂进 `entry/src/test/`（CI 化） | hvigor test 脚手架确认 | 评测代码已就位（agents/health/HealthEvalCases、recommend/*EvalCases、trip/TripEvalCases）；node adapter（devecocli build --build-mode debug）已能实跑，差 hvigor test 入口挂载 |
| T3 | 完整画像展示页（堵 §2.3 缺口） | 需用户确认做不做 | 把 loadProfileMarkdown 的系统推断画像呈现给用户，与手填资料页并列或合并 |

### 3.2 推荐管线后续期（设计稿已定，见 RecommendationDesign §10）

| # | 事项 | 依赖 |
|---|---|---|
| ~~T4~~ | ✅ **P3 行程位置场景（trip）已落地**（2026-11-19，详设 TripScenarioDesign.md）：LOCATION 权限 + RecLocationService（定位/围栏/迁移）+ 高德 place/around + trip 场景三规则 | 装机实测见 T1 |
| T5 | P4 桌面主动卡片：FormExtensionAbility + form_config（整个未开工），onUpdateForm 只读 pool.json，postCardAction 反馈回写 | PRD 第4章里程碑 |
| T6 | Jev 真实联调（配置门控已留好） | 网络可达 + API key |
| T7 | LLM 文案润色启用（llmPrompt 接口已留位，P1/P2/P3 纯端侧模板） | 真机体验评估后决定 |
| T8 | 首页三推荐区（待办/此刻/猜你喜欢）长期融合评估 | P3 后 |
| T13 | P3 遗留（TripScenarioDesign §12）：save_trip storage 依赖注入化、adcode 级城市标识（替代 canonical 字符串全等）（分享截图→trip 信号已由意图分发落地，见 §2.2b） | 产品化阶段按需 |

### 3.3 Agent adapter 后续（设计稿 AgentAdapterDesign §9）

| # | 事项 | 说明 |
|---|---|---|
| T9 | health 领域工具（饮食照片分析→结构化餐食） | 现在餐食靠关键词解析 memory 文本，照片分析可提升信号质量 |
| ~~T10~~ | ✅ **travel 行程结构化已落地**（P3，save_trip 工具→结构化 trip 信号） | 已作为 P3 trip 场景的数据源接通 |
| T11 | ChatReactAgent/ChatToolRegistry 依赖抽象（C5/C6）+ save_trip 的 storage 注入化（T13 同批） | 根治 mock 注入与 trace 文本解析，非紧急 |
| T12 | 扩展 Agent run 完成事件推送（替代首页轮询检查 meal_logged） | 非紧急 |

### 3.4 工程债备忘

- Index.ets 已 4200+ 行，推荐/子Agent/定位探测链接线都在里面；再长下去应考虑把
  recService/agentRegistry/recTripProbeChain 装配抽成独立 controller 类。
- 审计与信号文件只增不删（设计如此）；trip 信号有 TTL 惰性清理，但审计/product化时仍需清理策略（按天数滚动）。
- `docs/PRODUCT_REQUIREMENTS_V1.md` 的六支柱中：桌面卡片（第4章）未开工、
  **位置采集已开工（P3 定位服务，独立开关+权限）**、剪切板采集未开工、分享链路已通且推荐联动 P2/P3 已补。

## 四、架构收口同步（2026-11-23）

架构缺口统一以 [`ArchitectureClosureGoal.md`](ArchitectureClosureGoal.md) 为跟踪入口；`Index` 全量解耦的目标架构、迁移阶段、实现门禁和三轮子 Agent 审核记录见 [`IndexDecouplingRefactorPlan.md`](IndexDecouplingRefactorPlan.md)。本文不重复维护独立状态。

## 五、Git 近况（本轮工作）

```
11b608f 子Agent路由与聊天（主聊天路由指引+图片透传+智能体页聊天）
6ba0f66 推荐模块 P3：行程位置场景（trip）+ 定位服务 + save_trip 工具
f060c66 新增系统现状文档：模块全景/验证边界/待做清单
b25b49d 推荐模块 P2：快递取件场景（express）
12e637b 推荐模块 P1：多餐饮食场景 + 首页「此刻推荐」
1b18432 接入扩展 Agent：智能体 Tab + 主 Agent 自动路由（功能1/2）
fa648b7 新增扩展 Agent 框架（agents/）
6c7c05d 补齐资料卡改版+截图分享洞察层
e02606c 用户资料抽成公共可变区，全模型入口注入
```

分支 master，无 remote（纯本地）。备份分支 `backup-before-split-c51630f`
（拆分前快照，确认无误后可删）。
