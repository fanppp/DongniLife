# 推荐模块设计（recommend/）v0.5

> 状态：设计稿（未实现）。codex 审核通过后才开工。
> 本文档描述「懂你 Life」的核心推荐功能：基于用户已积累的数据（截图、行程、餐食、位置），
> 在合适的时机主动推荐合适的内容。

## 修订对照表（v0.4 → v0.5，回应 codex 第 4 轮 2 条清单）

| 轮4意见 | 本版回应 |
|---|---|
| 1. "模板文案不入外发请求"未写成完整约束 | §6.1 增「模板产物隔离约束」独立条：模板候选及其 title/desc/reason/槽位值均为端侧产物，仅允许端侧展示与落池，绝不作为 Jev/LLM 请求字段发送 |
| 2. 验收缺"外发 payload 不含模板原文"断言 | §10 验收②增断言：外发请求 payload 不含模板候选 title/desc/reason 原文，只含 RecSafeContext 字段 |

## 修订对照表（v0.3 → v0.4，回应 codex 第 3 轮 4 条清单）

| 轮3意见 | 本版回应 |
|---|---|
| 1.(阻断) contextHash 含"被候选引用的 event ID"→与"hash 判重决定是否生成候选"形成循环 | §7.1 改为**装配阶段预计算**：hash 只用装配即确定的信号（本餐段 meal ID 集合 + 装配进来的 eat 候选事件 ID 全集 + 白名单画像 key/value hash）；"排除无关事件"靠限定装配范围实现，不靠候选回报；无循环。§5 RecContext.contextHash 注释同步 |
| 2. §5 与 §7.1 contextHash 字段说明不一致 | §5 RecContext.contextHash 注释改为与 §7.1 预计算定义一致 |
| 3. ruleCandidates"永远≥0条"与空池契约矛盾 | §5.4 删除该表述，改"规则阶段可产出候选；冷却过滤后允许为空" |
| 4. "沙拉→清淡"依赖同义词表但未落表 | §6.1 同义词映射表显式加入 '沙拉'→['蔬菜','清淡']；模板文案明确"仅端侧展示/落池，不入外发请求" |

## 修订对照表（v0.2 → v0.3，回应 codex 第 2 轮 5 条清单）

| 轮2意见 | 本版回应 |
|---|---|
| 1. 幂等键含无关字段会重复生成 | §7.1 contextHash 输入收窄为「本餐段 meal ID 集合 + 被候选引用的 event ID + 参与规则的画像 key/value hash」；排除无关画像行与无关事件；加"同餐段已成功生成则非信号字段变化不重算"门槛 |
| 2. 跨午夜与键定义矛盾 | §7.1 引入 nightBusinessDate（21:00 起始日）纳入幂等键；断言 23:59→00:01 只保留一条夜宵推荐 |
| 3. 脱敏抽取规则是黑箱 | §6.1 定义完整抽取协议：固定白名单标签表(NUTRITION_TAGS/PREFERENCE_TAGS)+归一化+否定词处理("不吃辣"→avoid:辣 而非 辣)+未命中丢弃+确定性示例与拒绝示例，全部纯端侧可测试 |
| 4. RecContextProvider 未定义（编译阻断） | §5.4 match 签名改为 `match(trigger: RecTrigger): RecTrigger \| null`；补 SubAgentMemoryEntry 导入来源(agents/SubAgentMemory)；接口以真实 ArkTS 编译探针验收（P1 验收①） |
| 5. 冷却空池契约未闭合 | §7.1 明确策略：冷却 topic 跳过后**允许该餐段空池**，审计记 `cooldown_filtered`；删除"永远有结果"表述，改为"规则候选保底产出候选，冷却可过滤为空" |

## 修订对照表（v0.1 → v0.2，回应 codex 第 1 轮 9 条清单）

| 轮1意见 | 本版回应 |
|---|---|
| 1. 触发器缺幂等/并发锁，比较数量会漏触发 | §7.1：幂等键 = `scenarioId+timeSlot+localDate+contextHash`；RecService 串行化触发；health memory 用**条目 ID 集合 hash** 不比较数量；补跨午夜边界用例 |
| 2. 过期/反馈模型不完整 | §7.1/§8：所有 load/write/feedback 入口先 prune `expiresAt<=now`；反馈累计移到 `feedback.json`（主题/次数/冷却截止），池项只留当前展示状态；明确 useful/completed 解除冷却 + 重复反馈去重 |
| 3. 证据引用协议前后不一致 | §5/§7.1：统一为 `meal-<memoryId>`/`event-<eventId>`/`profile-<domainKey>`；新写命名解析器 `resolveRecEvidence` + 白名单严格校验；明确「复用 HomeTaskSuggestion 的避重/证据校验思想，但解析器与 ref 协议是新写」；LLM 返回缺失/越界/重复/无证据 → 整批回退模板 |
| 4. IndexService API 名写错（不存在 queryEvents） | §3.2/§7.1/C3 全部改为 `DataManagerFacade.queryIndexedEvents(QueryOptions)`（已核实 Facade:321 / IndexService.query:981）；构造完整 QueryOptions（domains:['eat']+日期范围+limit）；结果映射为命名 `RecEventSummary[]`，禁隐式转换 |
| 5. health memory 读取语义不明 | §5/§7.1：写明 `registry.readMemory('health', filesDir): SubAgentMemoryEntry[]`；空数组**不等于**"无新记录"，仍参与 hash；逐条解析，失败丢弃并审计，不让整次触发失败 |
| 6. ArkTS 决策契约语义不一致 | §5/§6：DecisionQuestion 拆为命名 choice/score/noul 三类（options 仅 choice 有）；score 定义整数 1-5 范围；`available()` 只表配置态，`decide()` 抛错/超时，编排层统一 Jev→Rule 回退；所有模型响应先落命名 response interface |
| 7. "LocationLabel 唯一脱敏出口"承诺错误 | §6/§8：删除该承诺；新增 `RecSafeContext` 作为**所有外发模型请求前**的唯一脱敏边界（只含餐段/营养标签/匿名偏好标签/哈希引用，无原文无坐标无姓名）；原文仅端侧模板用；审计只存白名单字段+hash+长度+模型状态+证据ref，**不存 state 全文**；加脱敏拒绝测试 |
| 8. Jev 纳入 P1 验收不可行 | §6/§10：P1 只验收 RuleDecisionClient + 可注入 FakeJevClient；真实 Jev 联调移到"网络可达时"的独立验收项；默认构建不因 key/网络缺失改变行为 |
| 9. "零框架改动"表述夸大 | §4/§7.2/§7.3：撤销该表述；扩展点定义为 `RecScenario` 注册表/工厂接口，RecService 只消费统一接口；明确新增场景仍需注册 + 数据源适配，**核心管线不改** |

## 1. 白话背景

用户平时用 App 攒下了很多生活数据：分享的快递截图、和健康助手记的每一餐、和旅游助手
排好的行程、日历里的安排、照片里的位置。推荐模块要做的事就一句话——

**在合适的时机，把这些数据变成一条"现在对你有用"的建议。**

比如：
- 中午 12 点，用户上午记过早餐吃了燕麦 → 推荐「午餐换个蛋白质多的，你上周记的那家轻食」；
- 用户分享过一张快递取件码截图 → 下班时段提醒「回家路上顺路取快递」；
- 用户和旅游助手排好了周末去成都 → 周五推荐「成都这几天有雨，室内景点备选」。

每条推荐都必须**说得出依据**（来自哪条记录），用户可以反馈"有用/没用/已完成"，
反馈会影响下次还推不推。

## 2. 用户已拍板的决策（2026-11-18 会话）

| 决策点 | 结论 |
|---|---|
| 范围与节奏 | 统一推荐管线，覆盖三类场景；**P1 先跑通「多餐饮食」**（不依赖定位、health memory 已有、最快出结果） |
| 位置信号 | **实时定位要申请**（geoLocationManager + LOCATION 权限，P3）；经纬度反查城市、到家/离家围栏 |
| 呈现 | **首页推荐流 + 桌面主动卡片都要**（桌面卡片 = P4，FormExtensionAbility 未开工） |
| Agent 产出反哺 | 推荐模块**只读** agent memory 作为上下文信号，生成仍由推荐管线负责 |
| 决策引擎 | **端侧规则优先**（围栏/关键词触发、粗排），仅排序精排用 Jev/LLM |
| Jev | 用户想用（快）。核实：本机 API 不可达 + 云端 + 隐私冲突 → 做成可插拔后端，不绑死（§6） |
| 交付 | 设计文档 + P1 代码一次性交付，审核通过直接开工 |

## 3. 现状核实（已读源码，非凭记忆）

### 3.1 已有两套"推荐"，都不是本设计的触发式推荐

| 现有机制 | 位置 | 做什么 | 与本设计的关系 |
|---|---|---|---|
| 待办推荐 | `datamanager/HomeRecommendationService.ets`(598行) | todo/deadline 驱动增量推荐；input_hash 复用、prune、source_event_ids 溯源 | 保留不动；是"提醒"非"推荐"；长期可收编为本管线一个场景 |
| 任务猜测 | `pages/home/HomeTaskSuggestion.ets`(602行) | 喂近期记录+画像给 planner，产 3 条带 category/evidence_refs/qwen_task 建议；有避重 + 位置型证据校验(`resolveSuggestionEvidence` 用 `record-N/profile-N`) | **思想复用**（避重、证据必须引用真实上下文、校验不过整批丢弃）；但其 ref 是位置型，本设计改用 ID 型 ref，解析器**新写**，不复用其函数 |

**结论：本设计新增第三种范式——信号触发式推荐**，新目录 `recommend/`，不修改上述两服务。

### 3.2 数据侧现状（API 名已逐一核实）

- **事件查询**：`DataManagerFacade.queryIndexedEvents(options: QueryOptions): QueryResult`
  （Facade:321 → IndexService.query:981，已核实；**不存在** `queryEvents` 这个名字）。
  `QueryOptions` 字段：`keywords/keywordOperator?/domains/entities/date/month/startDate/
  endDate/workflowSceneIds/limit`（DataManagerTypes:331）。`QueryResult.events: IndexedEvent[]`。
- `IndexedEvent`：带 `domains`(eat/wear/live/travel/work/other)、`keywords`、`entities`、
  `todo`、`calendar{start,end}`、`image_paths`、`summary`、`normalized_fact`、`event_date`。
- 用户资料：`UserProfileStore`（字段定义驱动 `USER_PROFILE_FIELDS`），homePlace/workPlace
  带高德经纬度；`UserProfilePrompt.cachedUserProfilePromptBlock()` 可无 Context 取画像块。
- 子 Agent 记忆：`agents/` 框架已落地（commit fa648b7），`SubAgentRegistry.readMemory(
  agentId: string, filesDir: string): SubAgentMemoryEntry[]`（未知 agent 返回空数组，已核实）；
  `SubAgentMemoryEntry{id, text, createdAt, source}`。
- 高德：`utils/AmapPoiSearch.ets` **只有关键词搜索**（place/text），无周边(around)、无反地理
  编码(regeocode)——P3 扩展。
- **无实时定位**：全仓无 geoLocationManager/LOCATION 权限——P3 新增。
- 截图分享链路：module.json5 已注册 sendData；`ShareInsightService`/`ShareMemoryWriter`
  （commit 6c7c05d）负责截图→洞察→写记忆。快递单识别可作为其分类结果之一触发推荐（P2）。

### 3.3 决策引擎 Jev 核实结论（实测 + 资料）

- Jev（TypeSafe AI）：非自回归**决策模型**，输入 state(文本/JSON) + 类型化 questions
  （choice/score/noul），返回带校准概率的决策；70-500ms、按输入计费。
- **实测硬事实（2026-11-18 本机）**：`curl POST https://api.typesafe.ai/v1/systemone`
  连接超时（HTTP=000）——开发机网络不可达；纯云端、无端侧版本、需 API key。
- 官方承认弱点：数字/日期/对抗性内容判断弱；只给概率不给理由（黑箱）。
- **架构结论**：Jev 契合"快速决策"，但①网络/key 未验证 ②第三方云端与 App"敏感数据
  不出端"基调冲突。故做成**可插拔决策后端**（§6），默认端侧规则，Jev 为可选精排后端，
  且只送脱敏语义标签，原始经纬度/记忆原文/姓名永不出端。

## 4. 总体架构：五段管线

```
信号 → 触发器 → 上下文装配 → 候选生成 → 排序去重 → 推荐池(落盘) → 呈现
        Trigger    Context      Generate    Rank        Store        Present
        (端侧规则)  (只读)       (规则兜底    (粗排规则    (pool.json   (首页流
                                +LLM文案)    +可选精排)   +feedback)   P1/桌面卡P4)
```

- **触发器**：明确信号事件（餐食更新/快递截图/行程确定/进入围栏/饭点时间窗）。端侧规则
  判定，不耗模型调用。经幂等键 + 串行化避免重复触发（§7.1）。
- **上下文装配**：按场景只取所需（画像饮食偏好、health memory 餐食、eat 域近期事件、
  位置语义标签）。全部只读，产出 `RecContext`（含原文，仅端侧可见）。
- **脱敏边界**：`RecContext` → `RecSafeContext`（§6.1）。**任何外发模型（Jev/LLM）请求
  只能携带 RecSafeContext**，原文只在端侧模板生成时使用。
- **候选生成**：端侧规则先产结构化候选（无模型依赖；冷却过滤后允许为空），LLM 生成
  文案与理由（失败回退模板文案）。每条候选带 evidence（ID 型 ref 指向真实记忆条目/事件）。
- **排序去重**：端侧规则粗排（时间窗/新近度/领域匹配）→ 可选精排（决策模型 score，默认
  关）→ 去重（同标题不重复、被 dismissed 主题按 feedback.json 冷却、与待办推荐避撞）。
- **推荐池**：`pool.json` 落盘，**首页与桌面卡片读同一份快照**（"算好存着，卡片只读"）。
- **呈现**：P1 首页推荐流；P4 桌面卡片（FormExt 读池渲染，反馈经 postCardAction 回写）。

### 4.1 目录结构（全部新增，模式对齐 agents/）

```
entry/src/main/ets/recommend/
├── RecTypes.ets          # 全部命名类型：Trigger/Context/SafeContext/Candidate/PoolItem/
│                         #   Feedback/Scenario/Decision 抽象
├── RecEvidence.ets       # ID 型证据协议：resolveRecEvidence 解析器 + 白名单校验（新写）
├── RecStore.ets          # pool.json + feedback.json + audit/ 持久化（复用 DataManagerStorage）
├── RecDecision.ets       # IDecisionModelClient 抽象 + RuleDecisionClient(端侧默认)
│                         #   + JevClient(可插拔,配置门控) + FakeJevClient(测试注入)
├── RecRanker.ets         # 粗排规则 + 去重 + 反馈冷却（纯函数，可评测）
├── RecService.ets        # 编排器：串行触发 → 装配 → 脱敏 → 生成 → 排序 → 写池；消费 RecScenario
├── LocationLabel.ets     # 位置语义化：经纬度 → 在家/在公司/离家Xkm/在某市（端侧脱敏层）
│                         #   P1 恒返回 ''（无定位权限），P3 接入 geoLocationManager
└── meal/
    └── MealScenario.ets  # P1 场景：实现 RecScenario（触发器匹配+上下文装配+生成+模板兜底）
```

**扩展点 = `RecScenario` 接口 + 注册表**（§5.4）。新增场景 = 写一个 Scenario 实现 + 在
装配处 `register`；**核心管线（RecService/Store/Ranker/Decision）不改**。但诚实说明：
新增场景仍需实现接口方法 + 可能需要数据源适配（如 P2 改 ShareInsightService、P3 加定位
权限），**不是"零框架改动"**——是"核心管线零改动 + 场景需注册与数据源适配"。

## 5. 核心类型（RecTypes.ets，全部命名 interface）

```ts
// —— 触发 ——
export interface RecTrigger {
  kind: string;            // 'meal_logged'|'time_window'|'express_detected'|'trip_planned'
                           // |'location_fence'|'manual_refresh'
  scenarioId: string;      // 'meal'|'express'|'trip'
  firedAt: string;         // ISO
  payload: string;         // 场景自定义 JSON 串（如 time_window 的 '{"slot":"lunch"}'）
}

// —— 端侧上下文（含原文，仅端侧可见，永不外发） ——
export interface RecMealEntry {
  id: string;              // health memory 条目 id（证据 ref 用）
  text: string;
  createdAt: string;
  slotGuess: string;       // 端侧按 createdAt 时刻猜的餐段
}
export interface RecEventSummary {   // IndexedEvent 映射后的命名结构（禁隐式转换）
  eventId: string;
  date: string;
  summary: string;         // 已 compact，端侧可读
  domains: string[];
  keywords: string[];
}
export interface RecContext {
  scenarioId: string;
  now: string;
  timeSlot: string;        // 'breakfast'|'lunch'|'dinner'|'late'|'non-meal'（端侧判定）
  localDate: string;       // yyyy-MM-dd（幂等键用）
  profileLines: string[];  // 画像中饮食相关行（原文，端侧）
  meals: RecMealEntry[];   // health memory 解析出的餐食（最近 N 条）
  eatEvents: RecEventSummary[];  // eat 域近期事件（queryIndexedEvents 映射）
  locationLabel: string;   // LocationLabel 产出（P1 恒 ''；脱敏语义标签，绝无原始坐标）
  // 装配阶段预计算（§7.1）：本餐段 meal ID 集合 + 装配进来的 eat 候选事件 ID 全集
  //   + 白名单画像 key/value hash。只含装配即确定的信号，不依赖候选生成，无循环。
  contextHash: string;
}

// —— 脱敏上下文（唯一可外发形态，见 §6.1） ——
export interface RecSafeContext {
  scenarioId: string;
  timeSlot: string;        // 餐段标签
  nutritionTags: string[]; // 端侧规则从原文抽的营养/品类标签（如 '高蛋白','外卖','蔬菜'）
  preferenceTags: string[];// 匿名偏好标签（去姓名去地址，如 '清淡','不吃辣'）
  locationLabel: string;   // 语义标签（在家/在公司/某市），无坐标
  evidenceRefs: string[];  // 仅 ref 字符串（meal-<id>/event-<id>/profile-<key>），无原文
  mealCount: number;       // 计数，不含内容
}

// —— 候选与证据 ——
export interface RecEvidence {
  ref: string;             // 'meal-<memoryId>'|'event-<eventId>'|'profile-<domainKey>'
  label: string;           // 人话："你中午记的沙拉"（端侧生成，不外发）
}
export interface RecCandidate {
  id: string;
  scenarioId: string;
  title: string;           // ≤20字
  desc: string;            // ≤60字
  reason: string;          // ≤20字
  topic: string;           // 主题键（反馈冷却用，如 'light-meal'|'takeout-reduce'）
  evidence: RecEvidence[]; // ≥1，必须通过白名单校验
  category: string;        // 复用 HomeTaskSuggestion 的 category 词表
  generatedBy: string;     // 'rule-template'|'llm'（诚实标注）
}

// —— 池 ——
export interface RecPoolItem {
  candidate: RecCandidate;
  score: number;           // 粗排分；精排开启时覆写
  createdAt: string;
  expiresAt: string;       // 餐段结束即过期
  state: string;           // ''|'useful'|'dismissed'|'completed'（当前展示状态，累计在 feedback.json）
}
export interface RecPoolDocument {
  generated_at: string;
  scenario_hashes: Record<string, string>;  // 每场景 contextHash，未变不重生成
  items: RecPoolItem[];
}

// —— 反馈累计（主题级，跨候选持久） ——
export interface RecFeedbackEntry {
  topic: string;
  usefulCount: number;
  dismissCount: number;
  completedCount: number;
  cooldownUntil: string;   // '' 或 ISO；dismissed 达阈值置 7 天后
  lastAt: string;
}
export interface RecFeedbackDocument {
  entries: RecFeedbackEntry[];
}

// —— 决策模型抽象（与生成模型 CloudModelClient 刻意分离，两套契约不混用） ——
export type RecDecisionQuestion =
  RecChoiceQuestion | RecScoreQuestion | RecNoulQuestion;
export interface RecChoiceQuestion { kind: 'choice'; name: string; prompt: string; options: string[]; }
export interface RecScoreQuestion  { kind: 'score';  name: string; prompt: string; }  // 档位固定 1-5
export interface RecNoulQuestion   { kind: 'noul';   name: string; prompt: string; }
export interface RecDecisionAnswer {
  name: string;
  value: string;           // choice:选中项; score:'1'-'5'; noul:'yes'|'no'
  confidence: number;      // 0-1（Jev 校准概率；Rule 后端固定 1.0/0.0）
}
export interface IDecisionModelClient {
  decide(state: string, questions: RecDecisionQuestion[]): Promise<RecDecisionAnswer[]>;
  available(): boolean;    // 仅表配置态（key/baseUrl 是否齐备），不代表网络可用
}
```

### 5.4 场景扩展点（RecScenario）

```ts
// 依赖导入（写明来源，回应编译阻断意见）：
//   SubAgentMemoryEntry ← '../agents/SubAgentMemory'
//   RecTrigger/RecContext/... ← './RecTypes'（同文件）
export interface RecScenario {
  id: string;
  // 判断本次信号是否归本场景处理；返回 null 表示不处理
  match(trigger: RecTrigger): RecTrigger | null;
  // 装配端侧上下文（只读数据源）
  assemble(deps: RecScenarioDeps, trigger: RecTrigger): Promise<RecContext>;
  // 端侧规则候选：规则阶段可产出候选；经冷却过滤后允许为空（空则该餐段不出推荐，见 §7.1）
  ruleCandidates(ctx: RecContext): RecCandidate[];
  // 可选：LLM 生成 prompt（返回 null 表示该场景纯规则，不调模型）
  llmPrompt(safe: RecSafeContext): string | null;
  // 候选过期时间（餐段结束等）
  expiresAt(ctx: RecContext, candidate: RecCandidate): string;
}
// 场景装配所需依赖（由 RecService 注入，场景不直接 new 数据源）
export interface RecScenarioDeps {
  filesDir: string;
  readHealthMemory: () => SubAgentMemoryEntry[];
  queryEatEvents: (days: number, limit: number) => RecEventSummary[];
  profileLines: () => string[];
  locationLabel: () => string;
  now: () => Date;
}
```

RecService 只消费 `RecScenario` 统一接口；新增场景实现该接口 + `register`。

**时钟单源约束（实现期补充）**：RecService 构造器接受可选 `clock: () => number`
（默认 `Date.now`，真机行为不变）。池 prune、幂等判断、反馈去重全部走同一时钟；
测试注入与 `deps.now()` 一致的固定时钟，消除"场景用模拟时间、Store 用真实时间"
的时间源混用（node 评测实跑中暴露并已修复：模拟午餐 12:30 写入的 expiresAt=14:00
被真实当前时间 prune 掉，导致 idem-reuse 误判）。

ArkTS 严格模式约束（同 agents/）：无索引签名、无匿名对象字面量、JSON 解析先落命名
interface（禁止 `as` 后直接取字段）、Record 只用于真字典、可空收窄用 holder 数组模式、
联合类型用 discriminated `kind` 字段收窄。

## 6. 决策层 + 脱敏（端侧规则优先，Jev 可插拔）

### 6.1 脱敏边界（回应意见7：删除"唯一出口"错误承诺）

`RecContext` 含原文（画像行、记忆文本、事件摘要）——**这些可能含姓名/地址/健康敏感内容**。
因此脱敏不是 LocationLabel 一处的职责，而是**所有外发模型请求前的统一关口**：

- `toSafeContext(ctx: RecContext): RecSafeContext`（RecService 内，唯一外发前调用点）：
  只保留餐段、端侧抽取的营养标签、匿名偏好标签、位置语义标签、证据 ref 字符串、计数；
  **丢弃所有原文文本、原始经纬度、姓名**。
- **标签抽取协议（纯端侧、确定性、可测试，回应"黑箱"意见）**：
  - 固定白名单词表：`NUTRITION_TAGS = ['高蛋白','蔬菜','水果','碳水','外卖','堂食','自制',
    '辛辣','油炸','清淡','甜食','咖啡因','酒精']`；`PREFERENCE_TAGS = ['不吃辣','素食',
    '清淡口味','重口味','不吃香菜','乳糖不耐','减脂期']`（两表随代码版本化，扩充走 PR）。
  - 匹配：对 meal text / profileLines 做**小写归一 + 全半角归一**后子串匹配；
    版本化同义词映射表 `SYNONYM_TAGS`（随代码版本化，扩充走 PR），至少含：
    '麻辣烫'/'火锅'/'川菜'→['辛辣']；'沙拉'→['蔬菜','清淡']；'鸡胸肉'/'牛肉'/'鸡蛋'→['高蛋白']；
    '外卖'/'美团'/'饿了么'→['外卖']；'炸鸡'/'薯条'→['油炸']；'奶茶'/'咖啡'→['咖啡因']；
    '啤酒'/'红酒'→['酒精']；'蛋糕'/'甜点'→['甜食']。示例"沙拉加鸡胸肉"→['蔬菜','清淡','高蛋白']
    即由本表产出，示例与协议一致。
  - **否定词处理**：命中前先查否定前缀窗（'不','别','少','忌','讨厌','不吃' 紧邻标签词
    左侧 2 字符内）→ 产出 `avoid:<标签>`（如 '不吃辣' → 'avoid:辛辣'），**绝不产出正向标签**；
    同一标签正负同时命中 → 两者都丢弃（冲突保守）。
  - 未命中白名单 → 丢弃，不造新标签；偏好标签只允许来自画像字段白名单（hobbies/
    personality/oneLineIntro），其他字段不参与。
  - 确定性示例（进评测）：'中午吃了麻辣香锅' → ['辛辣','外卖'?否(无外卖词)→['辛辣']]；
    '我不吃辣' → ['avoid:辛辣']；'沙拉加鸡胸肉' → ['蔬菜','高蛋白','清淡']；
    拒绝示例：'和张三在福田吃了饭' → []（人名地名不在白名单，全部丢弃）。
- **模板产物隔离约束（完整表述，回应意见1）**：端侧规则候选（`ruleCandidates` 产出的
  `RecCandidate`）及其 `title`/`desc`/`reason`/槽位值，全部是**端侧产物**，只允许两种去向：
  ① 端侧 UI 展示；② 落 `pool.json`。**绝不作为任何外发模型（Jev `decide` 的 state、
  LLM 生成的请求体）的字段发送。** LLM 润色路径的唯一输入是 `RecSafeContext`
  （只含标签/ref/计数），其输出文案落回 `RecCandidate` 时同样只用于展示与落池。
  即：外发请求体 = `f(RecSafeContext)`，与模板候选文案物理隔离，无数据流交叉。
- Jev 与 LLM 的请求体**只能由 RecSafeContext 构造**；LLM 文案生成需要的"具体内容"由
  端侧规则候选先确定（title/desc 来自模板槽位，槽位值取自端侧白名单标签），LLM 只润色
  不新增事实。原文（记忆文本/画像行）**仅端侧模板生成时读取，绝不进请求体**。
- 脱敏拒绝测试（进评测）：构造含姓名/经纬度/健康词的 RecContext，断言 toSafeContext 输出
  的 JSON **不包含**这些原文子串（对 profileLines、meals[].text、eatEvents[].summary 逐一
  断言）。

### 6.2 决策后端与回退链

```
精排请求(RecSafeContext 构造 state)
  → JevClient.available()? ──是──> decide()（超时3s）──抛错/超时──┐
        │否                                                        ↓
        └────────────────────────────> RuleDecisionClient（端侧规则分，永远可用）
```

- **默认（P1）**：RuleDecisionClient——纯端侧规则打分（餐段贴合/证据数/新近度），
  零网络、确定性可评测。
- **JevClient（可选，配置门控）**：`recommend_jev_api_key` + baseUrl 非空才 `available()=true`。
  state 仅由 RecSafeContext 构造；每条候选一个 `RecScoreQuestion`(1-5)；超时 3s；
  `decide()` 失败/超时**抛错**，编排层 catch → 静默回退 RuleDecisionClient 并记审计
  （`decisionBackend:'rule-fallback'`）。数字/日期比较一律留端侧规则层（Jev 弱项）。
  **P1 不接真实网络**：用 FakeJevClient（可注入，返回预设分）验证回退链与契约，真实 Jev
  联调移到"网络可达 + 有 key"的独立验收项（§10）。默认构建不因 key/网络缺失改变行为。
- **CloudLlmDecisionClient**：暂不实现，接口留位（决策层不与生成层 planner 混用）。

## 7. 三个场景（P1 详设，P2/P3 纲要）

### 7.1 P1 多餐饮食（meal）——本轮实现

**触发器**（两个，全端侧，经幂等键去重）：
1. `time_window`：首页可见时判断餐段（早5-10/午10-14/晚16-21/夜宵21-2）；餐段内触发。
2. `meal_logged`：首页刷新时对比 health memory 的**条目 ID 集合 hash** 与池内
   `scenario_hashes['meal']`，有新增/删除/替换（ID 集合变化即触发，**不比较数量**，
   避免"删一条加一条数量不变"漏触发）→ 触发。

**幂等键**（回应意见1/2）：`meal + timeSlot + businessDate + contextHash`。
- **businessDate**（夜宵跨午夜修正）：非夜宵段 = localDate；夜宵段(21:00-次日2:00) =
  **nightBusinessDate = 21:00 起始日**（00:30 的 firedAt 归属前一天）。23:59 与次日 00:01
  同属一个夜宵 businessDate → 同一幂等键 → 只保留一条推荐（评测用例断言）。
- **contextHash 装配阶段预计算**（回应循环依赖阻断：hash 只用**装配即确定**的信号，
  不依赖候选生成结果，故无"hash 判重 ↔ 候选生成"循环）：
  ① 本餐段相关的 meal 条目 **ID 集合**（排序拼接，不含 text）；
  ② 装配进来的 eat **候选事件 ID 全集**（`queryIndexedEvents` 限定 domains:['eat'] +
  近 N 天 + limit 返回的事件 ID，排序拼接）——"排除无关事件"靠**限定装配范围**
  （只装 eat 域近 N 天）实现，不靠"候选引用了哪些"回报；
  ③ 参与规则的画像白名单字段 **key/value hash**（hobbies/personality/oneLineIntro，
  排除姓名/地址等无关字段）。
  三者均在 assemble 阶段算出 → 写入 RecContext.contextHash → 再用于幂等判重与候选生成，
  顺序单向无环。无关画像行、装配范围外事件变化不进 hash → 同餐段内不触发重算。
- **已生成门槛**：池内存在本键的有效（未过期未 dismissed）推荐时，直接复用，不重算。
- RecService 维护 `inFlight: Set<string>` 串行化同键触发，防同步生成跨刷新周期重复。

**上下文装配**（deps 注入，回应意见4/5）：
- health memory：`registry.readMemory('health', filesDir)` → 逐条解析餐食（端侧关键词
  早餐/午餐/晚餐/吃了/喝了）→ 取最近 6 条；**解析失败逐条丢弃并审计**，不使整次触发失败；
  空数组是合法状态（仍参与 contextHash，不被当作"跳过"）。
- eat 事件：`facade.queryIndexedEvents({domains:['eat'], startDate, endDate, limit, ...})`
  → 映射为 `RecEventSummary[]`（命名结构，非隐式转换）。
- 画像行：从 `cachedUserProfilePromptBlock()` 取饮食相关行（端侧过滤）。

**生成**：
1. 端侧规则候选（保底产出候选；经冷却过滤后可能为空，见排序契约）：按餐段 + 近期餐食
   营养缺口出模板候选（如连续两餐外卖 → topic='takeout-reduce'，「今晚自己做一顿？」，
   模板+槽位，槽位值**只取自端侧白名单标签**，不回填记忆原文进外发链路——模板文案本身
   端侧生成可含原文，因为不经过模型；LLM 润色路径只见 SafeContext）。
2. LLM 文案（增强，可选）：`toSafeContext` 脱敏后喂 planner（CloudModelClient.chatCompletion
   非流式），要求输出命名 response interface `RecLlmResponse{recommendations: RecLlmItem[]}`，
   每项含 `evidence_refs`（ID 型）。**`resolveRecEvidence`（新写）严格校验**：每个 ref 必须
   命中白名单（当前 context 的真实 meal id / event id / profile key）；缺失/越界/重复/无证据
   → **整批丢弃**回退模板候选（复用 HomeTaskSuggestion 的"校验不过整批回退"思想，但
   ref 协议与解析器是新写，不复用其位置型 `resolveSuggestionEvidence`）。

**排序与冷却空池契约**（回应意见5）：规则粗排（餐段贴合 > 证据数 > 新近度）；
冷却中的 topic 跳过——**跳过后允许该餐段空池**（不硬凑低质推荐），审计记
`cooldown_filtered: <topic>`；"规则候选保底"的准确含义 = 保底产出**候选**，
冷却过滤后可能为零，UI 侧「此刻推荐」section 空池时整块隐藏（不显示空态占位）。
P1 精排关闭。

**出池与过期**（回应意见2）：每餐段最多 1 条在池；`expiresAt` = 餐段结束时刻；
**load/write/feedback 每个入口先 prune `expiresAt<=now`**（三处统一调用 RecStore.prune）。

**呈现**：首页新增「此刻推荐」section，数据源 = RecService 池快照，卡片复用
HomeRecommendationLayout 风格，反馈按钮三态（有用/不感兴趣/完成）。

**反馈闭环**（回应意见2）：卡片反馈 → `RecStore.recordFeedback(topic, kind)`：
- 写 `feedback.json` 累计（按 topic）：useful/dismiss/completed 计数 + lastAt；
- `dismissCount` 达 2 → `cooldownUntil = now+7d`；`useful`/`completed` → **清除冷却**
  （解除降权）；
- **重复反馈去重**：同一 (topic, poolItem.id, kind) 在 1 分钟内重复点击只记一次；
- 池项 `state` 只存当前展示状态，累计历史以 feedback.json 为准；
- 下次排序读 feedback.json：冷却中 topic 跳过，高 useful topic 提权。

### 7.2 P2 快递取件（express）——已实现（2026-11-18）

实际落地与纲要的差异（如实记录）：
- **无需改 ShareInsightService**：勘察发现其 todo.type 词表已含 `pickup`，structured 已提取
  place/order/time——分类能力现成。C4 实际改动点为 `ShareMemoryWriter.save`（保存记忆时
  若 `todo.type==='pickup'` 或 structured.order 非空，落一条 RecSignal 到
  `recommend/signals/express.json`，文件持久化防 App 重启丢信号，TTL 3 天惰性清理）。
- 触发接线：①分享保存 → 现有 AppStorage 信箱（SHARE_MEMORY_SAVE_REQUEST_KEY）→ Index
  `triggerExpressRecommendation()`；②首页可见 refreshMomentRecommendations 也发
  express_detected（幂等键含信号 id 集合，重复触发复用）。
- `ExpressScenario` 实现 RecScenario 接口注册进 RecService——**验证了扩展点**：meal 框架
  代码零改动。接口新增可选 `onFeedback` 钩子：completed 反馈时消费对应信号（一次性语义）。
- 候选：每信号一条「取快递」提醒，desc 含驿站+取件码原文（端侧产物仅展示/落池）；
  证据 ref = `signal-<id>`（RecEvidence 白名单已扩展 signal- 前缀）。P2 不调 LLM。
- 评测（ExpressEvalCases，node harness 实跑全过）：信号存储 add/更新/consume/TTL；
  端到端触发→池内推荐含驿站/取件码→证据 ref 正确→SafeContext 无原文泄露→幂等复用；
  completed → 信号被消费。

### 7.3 P3 行程位置（trip）——纲要

触发：travel memory 出现结构化行程要点（目的地+日期）→ `trip_planned`；实时定位进入/离开
家/公司围栏（LocationLabel 端侧 haversine，阈值 300m）→ `location_fence`；到达目的地城市
（经纬度 regeocode 反查城市 == 行程目的地）。生成：行前提醒、在途推荐（高德 place/around）、
到家联动。**需数据源适配**：LOCATION 权限（module.json5 + 首次弹窗）、高德 regeocode/around
扩展、LocationLabel 实现（C5/C6）。

## 8. 存储与审计（RecStore.ets）

```
<filesDir>/recommend/
├── pool.json          # RecPoolDocument（原子写；首页/桌面卡片共同读；读前 prune）
├── feedback.json      # RecFeedbackDocument（主题级累计，串行写队列）
└── audit/
    └── <runId>.json   # 每次生成一份（只增不删）
```

**审计内容（回应意见7：不存 state 全文）**：每次生成记录 = 触发器 kind/scenarioId、
contextHash、**RecSafeContext 的字段白名单摘要**（各标签数组长度 + hash，不含原文）、
决策后端（rule/jev/rule-fallback）+ 耗时、候选列表（title/topic/generatedBy/evidence refs）、
最终池、脱敏拒绝测试是否通过。**不存 RecContext 原文、不存决策 state 全文**——只存
白名单字段、hash、长度、模型状态、证据 ref。可回查"这条推荐为什么出现、用了什么信号"，
但不留敏感原文。runId 命名 + 存在性探测复用 agents/ 审计方案；写失败置 persisted 标记
不反杀业务（同 SubAgentAudit 旁路原则）。

复用 `DataManagerStorage`（join/ensureDir/readJson/writeJsonAtomic）；feedback.json 走
串行写队列（同 SubAgentMemory）；pool.json 是唯一事实源，呈现层只读。

## 9. 呈现层

- **P1 首页**：HomePage 新增「此刻推荐」section（C1），数据源 = RecService 池快照；
  卡片复用 HomeRecommendationLayout；反馈三态按钮。与现有"待办推荐""任务猜测"做视觉
  分区（首页最多三个推荐区，P1 先分区，Q4 评估长期融合）。
- **P4 桌面卡片**：FormExtensionAbility onUpdateForm 只读 pool.json 渲染（毫秒级，卡片
  进程不跑模型——"算好存着"）；卡片按钮 postCardAction → FormExt 写 feedback.json →
  App 侧下次刷新同步进池。依赖 FormExt 开工（独立里程碑）。

## 10. 分期与验收

| 期 | 内容 | 验收 |
|---|---|---|
| **P1（本轮）** | recommend/ 全框架 + meal 场景 + 首页呈现 + 反馈闭环 + RuleDecisionClient + **FakeJevClient（可注入，验回退链）** + 脱敏 toSafeContext | ①编译通过（探针确认 recommend/ 真进 ArkTS 编译图）；②确定性评测用例全绿：contextHash 装配阶段预计算（不依赖候选，验证无循环）、幂等键去重
  （含"无关画像行变化不重算"）、夜宵 nightBusinessDate 跨午夜单条断言、meal ID 集合触发
  （删一增一数量不变仍触发）、证据白名单校验（越界整批回退）、标签抽取协议（SYNONYM_TAGS
  命中/否定词 avoid/正负冲突双丢弃/拒绝示例）、过期 prune、反馈冷却/解除/去重、冷却
  空池 + cooldown_filtered 审计、**脱敏拒绝测试**（姓名/坐标/健康原文不出现在
  SafeContext JSON）、**外发 payload 隔离断言**（Jev decide 的 state 与 LLM 请求体
  不含任何 RecCandidate 的 title/desc/reason 原文，仅含 RecSafeContext 字段）、
  Jev→Rule 回退；③真机走查：记一餐→饭点首页出推荐→点反馈→池与 feedback 变化 |
| P2 | express 场景 + ShareMemoryWriter 信号落盘 + Index 触发（**已完成**） | 评测实跑全过；装机走查待设备 |
| P3 | LOCATION 权限 + LocationLabel 实现 + trip 场景 + 高德 regeocode/around | 围栏/目的地城市触发真机实测 |
| P4 | 桌面卡片呈现（FormExtensionAbility） | 卡片读池渲染 + 反馈回写实测 |
| **独立项** | 真实 Jev 联调 | 网络可达 + 配置 key 后，JevClient 真实 score 精排，超时回退 Rule 实测（不阻塞 P1-P4） |

## 11. 待改清单（涉及既有文件，实现时逐条执行）

| # | 位置 | 改动 | 期 |
|---|---|---|---|
| C1 | `pages/home/HomePage.ets` | 新增「此刻推荐」section + 数据源接线 | P1 |
| C2 | `pages/Index.ets` | RecService 初始化（filesDir/facade/registry/config 注入）+ 首页可见时触发 time_window/meal_logged 检查 | P1 |
| C3 | —（无需改） | eat 域查询用现成 `DataManagerFacade.queryIndexedEvents(QueryOptions)`，无需新增方法 | — |
| C4 | `utils/ShareMemoryWriter.ets`（实际，非 ShareInsightService） | pickup/order 信号落 RecSignals | P2 已完成 |
| C5 | `module.json5` + 权限申请流程 | LOCATION 权限 | P3 |
| C6 | `utils/AmapPoiSearch.ets` | 扩展 regeocode + place/around | P3 |
| C7 | FormExtensionAbility + form_config | 桌面卡片 | P4 |
| C8 | `agents/SubAgentRunner.ets`（可选） | run 完成回调 → 事件推送式触发（替代轮询） | P2+ |

**本轮（P1）不可验证能力（显式声明，不冒充闭环）**：真实 Jev 网络调用（本机不可达）、
实时定位（无权限，P3）、桌面卡片（FormExt 未开工，P4）。P1 验收以 RuleDecisionClient +
FakeJevClient + 确定性评测用例为准。

## 11.5 实施注意清单（codex 第5轮"可以开工"附带，编码时逐条遵守）

1. `toSafeContext` 是所有外发模型请求的唯一入口。
2. Jev `decide` 的 state 只能从 RecSafeContext 构造。
3. LLM 请求体只能从 RecSafeContext 构造，禁止传入 RecCandidate、模板字符串或原文。
4. title/desc/reason/槽位值只允许进入 UI 和 pool.json。
5. LLM 返回文案回填 RecCandidate 后，不得再次进入任何外发请求。
6. 请求构造层禁止接收或引用 RecCandidate 对象（函数签名层面杜绝隐式数据流交叉）。
7. 测试用唯一哨兵字符串覆盖候选 title/desc/reason/槽位值，断言 Jev state 与 LLM payload 均不含。
8. 断言外发 payload 只含 RecSafeContext 白名单字段，不混入 RecContext 原文/姓名/地址/坐标/健康文本。
9. 审计不保存完整 Jev state 或 LLM payload（只存 hash/长度/状态）。

## 12. 开放问题

- Q1：LLM 文案生成时机——P1 定"触发时同步生成"（首页刷新等待 ≤3s，超时出模板候选）；
  真机若卡顿改后台生成 + 池就绪后刷新 UI。
- Q2：meal_logged 轮询频率——P1 定"首页每次可见检查一次"，够用零额外功耗；P2+ 可换 C8 事件推送。
- Q3：Jev key 存放——走 env→rawfile 注入（同 MiniXiaoyi 已验证），不入库。
- Q4：与 HomeTaskSuggestion/HomeRecommendationService 融合时机——并行至 P3，届时评估收编
  为同一管线的场景（避免首页三个推荐区打架，P1 先视觉分区）。
