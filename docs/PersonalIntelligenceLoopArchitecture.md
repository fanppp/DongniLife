# 懂你 Life 个人智能闭环架构与实施计划

> 文档状态：架构提案  
> 更新日期：2026-12-10  
> 适用范围：Data Core、Memory Core、Personal Intelligence Loop、Proactive Intelligence，以及旅游与健康首期领域接入  
> 目标读者：产品、HarmonyOS 应用研发、Agent/模型研发、测试与隐私评审

## 1. 文档目的

本文把懂你 Life 从个人记忆和场景推荐扩展为 Personal Intelligence System 的目标，转化为可落地的架构和实施计划。核心是持续完成以下循环：

```text
用户输入或授权数据
  → 形成可信来源、证据与生活事件
  → 提炼或更新个人记忆
  → 推导当前状态、目标进展和规律
  → 识别服务机会并评估时机与打扰成本
  → 在首页或桌面卡片提供可解释建议
  → 接收用户反馈与任务结果
  → 更新事件、记忆和后续决策
```

本方案以旅游和健康为首期业务领域。旅游用于验证意图、目标、计划和行程状态闭环。健康首期聚焦饮食记录、营养信息、用户表达的饮食偏好和经用户确认的生活目标，不涉及疾病诊断、用药或治疗决策。公共数据、记忆和主动服务机制应支持后续增加购物、餐饮、社交等领域，而不要求新增领域另建一套个人画像或存储系统。

本文是目标架构与路线提案，不等同于现有代码能力清单。当前能力事实以 [系统现状](SYSTEM_STATUS.md)、[PersonalIntelligence 接入说明](PersonalIntelligenceIntegration.md) 和对应实现为准。

## 2. 产品目标与设计原则

### 2.1 用户价值

懂你 Life 应能够记住用户确认过的重要生活信息，理解旅游计划与健康记录的变化，在用户需要时给出可解释、可忽略、可纠正的帮助，并根据反馈调整后续服务。

用户体验按四种能力逐步形成：

| 能力 | 对用户的含义 | 旅游示例 | 健康示例 |
|---|---|---|---|
| Remember | 记住经确认的经历、偏好、目标与状态 | 记录用户确认的目的地、日期和同行安排 | 记录用户确认的一餐及食物、时间和营养估算来源 |
| Understand | 关联事件并理解当前生活状态 | 区分正在考虑的城市、已确认行程和已经结束的旅行 | 区分单次餐食、明确饮食禁忌与一段时间内的饮食趋势 |
| Anticipate | 发现合理的后续需求 | 出发前检查行程信息是否完整，提出准备清单建议 | 根据用户设置的目标和记录提供适时的饮食回顾 |
| Act | 帮助用户完成下一步 | 将用户同意的建议交给旅游 Agent 制定草案 | 将用户同意的建议交给健康 Agent 查询或整理记录 |

首期主动服务落在首页推荐和桌面服务卡片。建议可以引导进入旅游或健康 Agent，或创建可编辑的草稿任务。发生预订、支付、发送、删除等外部副作用的执行能力不属于首期闭环。

### 2.2 架构原则

1. **来源和使用授权分离**：允许某个来源被读取，不自动授予该信息进入任意记忆或用于任意推荐的权利。
2. **事实、推断、目标和预测分开表达**：浏览或收藏可形成行为事件，不能直接等同稳定偏好、正式目标或已发生的生活事实。
3. **每个认知结论有证据**：Memory、画像属性、状态估计、主动服务候选均可追溯到来源或其上游记忆。
4. **端侧确定性治理**：身份、授权、数据归属、去重、删除、生命周期、推荐资格和用户确认由确定性服务负责。模型只协助解析、抽取和自然语言组织。
5. **领域规则可插拔**：公共契约保持稳定，旅游与健康用领域注册项扩展事件语义、记忆提炼、有效期与触发策略。
6. **分级置信与确认**：明确表达可形成高优先级候选；行为推导要积累证据；敏感或高影响推断需用户确认或限制用途。
7. **主动服务克制**：没有合格证据、授权、时机或可用动作的候选不展示。用户拒绝、完成和关闭均影响后续服务。
8. **可纠正、可撤回、可删除**：删除来源后撤销派生结论并重算画像、推荐和状态；显式纠正优先于模型推断。
9. **本地优先与最小暴露**：首先使用本机数据与规则。模型请求只包含完成当前任务所必需的上下文，敏感原文不进入推荐排序请求。

## 3. 现状与目标差距

### 3.1 仓库中可复用的基础

- PersonalIntelligence HAR 已接入本地身份会话、来源导入、事件处理、Memory 查询、来源删除、推荐投递、证据资格检查、反馈、撤销和 Outbox/Inbox 重试。身份边界要求当前有效的本机账号主体，缺少身份时运行时不可用。
- `IntelligenceMemory` 是宿主对 HAR 的适配入口，负责把宿主观察映射成来源并调用导入、处理、查询和删除能力。目前普通观察主要映射为通用 Fact，领域记忆类型和生命周期策略尚未形成统一的宿主契约。
- `IntelligenceDataAdapter` 将完整索引快照同步进 PersonalIntelligence。映射器包含聊天主体归属保护，不能将对话中他人的事实写成当前用户事实。
- 推荐接入已经通过证据读取和资格校验、推荐投递、反馈及冷却机制形成可复用基础。宿主还保留餐食、快递和行程场景适配。
- 旅游 Agent 已有结构化行程信号写入路径。分享意图与 Agent 工具可以复用同一个行程写入实现。
- 健康 Agent 已支持餐食保存、查询、重复确认和营养信息补全。饮食记录有明确的用户确认交互。
- 首页主动服务、桌面卡片、分享解析、日历、图库和聊天均已存在不同程度的实现，但数据语义、长期记忆提炼和领域状态之间仍需统一定义。

### 3.2 主要差距

1. 同一生活事实可能同时存在于旧 daily-log/index、Agent 沙箱、行程或餐食专用存储和 HAR 中。需要确立业务记录与个人认知的归属及明确的映射关系。
2. 当前宿主 Observation 映射不足以表达六类认知记忆、用户确认状态、证据集合、有效期、依赖关系和冲突。
3. 现有画像由资料卡或索引整理产生，尚未成为可重算、可解释、具备证据与时效的公共投影。
4. 推荐系统有场景候选、展示、反馈和资格控制，但缺少统一的目标、状态、规律和潜在意图信号契约。
5. 现有领域推荐评分适配不是完整的个性化决策模型。需要把资格过滤、意图判断、相关性、时机、价值和打扰成本分开。
6. 更新和删除必须从来源一路传导到派生记忆、Profile、主动候选、已投递卡片及其证据解释。
7. GUI 行为采集运行时尚未接回，Qwen 专用联调未完成。两个能力不作为首期架构或业务验收的前置条件。

## 4. 总体架构与模块边界

Personal Intelligence Loop 是运行机制，贯穿 Data Core 和 Memory Core，不作为第三套个人数据存储。Proactive Intelligence 是该闭环中的决策模块，负责发现和排序服务机会，不直接访问第三方 App 或执行具有外部副作用的任务。

```mermaid
flowchart LR
  subgraph Sources[数据来源]
    Share[系统分享与附件]
    Chat[对话与用户确认]
    Calendar[日历]
    Health[健康 Agent 记录]
    Travel[旅游 Agent 记录]
    Future[后续授权来源]
  end

  subgraph DataCore[Data Core：可信生活数据]
    Registry[Source Registry 与授权]
    Evidence[Source 与 Evidence]
    Extract[解析与结构化]
    Events[规范化 LifeEvent]
    Audit[采集任务与审计]
  end

  subgraph MemoryCore[Memory Core：个人认知]
    Formation[候选提炼与确认]
    Records[六类 Memory Record]
    Lifecycle[融合、冲突、时效、撤回]
    Profile[可重算 Personal Profile]
  end

  subgraph Proactive[Proactive Intelligence]
    Trackers[Goal、State、Pattern Tracker]
    Intent[Intent 与 Opportunity Detector]
    Evaluate[资格、时机、价值与打扰评估]
    Queue[候选与投递状态]
  end

  subgraph Experience[服务体验]
    Home[首页]
    Card[桌面卡片]
    Feedback[查看依据与反馈]
    Agent[旅游 / 健康 Agent]
  end

  Sources --> Registry --> Evidence --> Extract --> Events
  Events --> Formation --> Records --> Lifecycle --> Profile
  Events --> Trackers
  Records --> Trackers
  Profile --> Intent
  Trackers --> Intent --> Evaluate --> Queue
  Queue --> Home
  Queue --> Card
  Home --> Feedback
  Card --> Feedback
  Feedback --> Lifecycle
  Feedback --> Agent
  Agent --> Events
```

### 4.1 Data Core：个人数据的可信入口

Data Core 回答“发生了什么、来源是什么、主体是谁、证据在哪里”。它管理来源登记、采集授权范围、原始证据引用、结构化观察、LifeEvent、数据更新与撤回、采集任务审计和同步状态。

Data Core 可以调用 OCR、解析器或模型提取候选字段，但必须保存提取器及版本、字段置信度、来源定位和解析状态。它不负责决定长期偏好，不负责把模型结论直接授权给某个 Agent，也不管理 Agent 的外部动作。

核心职责：

- 注册用户主动分享、对话、日历、健康/旅游业务记录及未来来源，并维护每个来源的授权用途与撤销状态。
- 统一 Source、Evidence 和 LifeEvent 的标识、时间、主体、来源、更新版本、删除状态与幂等键。
- 区分事件发生时间、用户观察时间、系统采集时间和处理时间。
- 明确事件主体、行为发起者、数据拥有者与采集操作者。系统代查历史订单时，不能把代查时间误认为订单发生时间。
- 把分析得到的结构化结果保存为可校验字段，并保留回溯原始证据的稳定引用。
- 对完整快照同步和增量变更使用不同契约。截断分页不能作为权威快照执行缺失删除。
- 发布可重试的 `SourceChanged`、`EventCreated`、`EventUpdated`、`SourceRetracted` 等内部变更通知。

### 4.2 Memory Core：个人认知及生命周期

Memory Core 回答“这些事件对用户意味着什么，目前还是否成立”。它消费经过归一化的事件和明确表达，管理记忆候选、确认、融合、冲突、有效期、派生依赖、证据查询、撤回与重算。

Memory Core 不绑定某个 Agent。主 Agent、旅游 Agent、健康 Agent、推荐系统和用户数据管理界面通过同一个 Memory Service 的授权接口访问所需记忆。

六类记忆以同一基础记录和 `memoryType` 表达，不要求六张彼此独立的主表。领域扩展字段由受版本控制的领域 payload 承载。

| 类型 | 表达内容 | 旅游例子 | 健康例子 |
|---|---|---|---|
| `identity` | 稳定个人资料及关系 | 用户常驻城市，需有可信来源 | 用户确认的个人饮食约束，仅在授权场景使用 |
| `preference` | 喜好、回避、预算、选择习惯 | 偏好慢节奏行程、明确预算范围 | 不吃某种食物、明确偏好的口味 |
| `goal` | 用户表达或确认的目标、意图、进度 | 计划去某城市旅行，状态为考虑中或规划中 | 用户设定的饮食记录或营养改善目标 |
| `state` | 当前有效状态或进行中事务 | 行程目的地、日期、预订状态、准备进度 | 当前饮食记录周期或目标进度 |
| `pattern` | 多次记录支持的重复规律 | 在用户授权且有足够数据时推导旅行偏好规律 | 汇总一段时间内的饮食选择分布 |
| `episodic` | 有时间和上下文的具体经历 | 已完成的旅行及相关人物、地点 | 某日记录的一餐及其上下文 |

Personal Profile 是由当前有效的六类记忆生成的投影，不是独立记忆类别。Profile 每个属性都要包含生成时间、证据引用、置信度、适用场景和有效状态，以便增量更新和按证据重算。

预测值属于派生结果，可通过 `state` 或带有预测来源标记的领域投影表达。它不扩展六类记忆的顶层分类，也不能伪装成已验证事实。预测必须保留输入记忆、计算规则/模型版本、预测时间窗和不确定性。

### 4.3 Proactive Intelligence：主动机会决策

Proactive Intelligence 接收事件、记忆、Profile 和当前应用上下文，生成有证据的服务候选。它执行资格判断、意图或场景判断、当前相关性判断、时机评估、打扰成本评估、重复过滤、冷却与排序，并把可投递建议交给首页和桌面卡片。

它不负责存储原始证据或长期记忆，不直接执行 GUI，不调用下单、支付、发信等交易动作。需要执行的建议通过 Agent Runtime 转成可预览任务，并按工具授权和用户确认流程执行。

### 4.4 Agent 与体验层

旅游、健康等 Agent 提供领域理解和任务能力。它们使用 Memory Service 查询或提交候选，不直接改写 Data Core 存储或跳过用户确认。首页和卡片只呈现有效候选与反馈入口。卡片进程继续以只读快照和反馈动作作为目标交互模式，不执行重模型推理。

## 5. 公共数据模型

以下是逻辑契约，用于明确跨模块语义。它不是要求一次性增加同名数据库表。具体字段应映射到 PersonalIntelligence HAR 已有 DTO、宿主持久层和现有业务模型，重复能力优先复用。

### 5.1 Source 与授权

`Source` 表示某个授权来源中的一个可追踪采集对象或业务记录。

```text
Source
  sourceId
  userId / subjectId
  sourceType              share | conversation | calendar | health_agent | travel_agent | gui | system
  sourceNamespace         来源内稳定命名空间
  externalId              来源内稳定对象 ID
  observedAt              系统观察时间
  occurredAt              来源声明的事件时间，可为空且带时间精度
  collectedBy             user | assistant | system
  subjectRef              本事件主体，必须能够表达 self / other / unknown
  contentRef              原始内容或受保护内容的引用
  contentHash
  extractorId / version
  authorizationRefs
  status                  active | processing | failed | retracted
  revision
  createdAt / updatedAt
```

授权至少区分采集范围与用途范围。用途以可扩展 scope 表达，例如 `store_evidence`、`create_event`、`derive_memory`、`personalize_recommendation`、`share_with_agent`。健康数据使用额外的敏感级别和用途限制。授权撤回后，相关数据源停止进入后续处理，现存派生对象按依赖关系撤回或重算。

### 5.2 Evidence

`Evidence` 是 Event 或 Memory 回到 Source 的引用。Evidence 可指向图片中的区域、文档页码、对话消息 ID、日历项或健康/旅游业务记录，不应为了引用而复制完整敏感原文。

```text
Evidence
  evidenceId
  sourceId
  locator                 消息 ID、字段路径、附件 ID 或页面锚点
  excerptRef              可选的受保护短摘录引用
  evidenceRole            supports | contradicts | context
  extractionConfidence
  observedAt
  available               来源仍可访问且未撤回
```

### 5.3 LifeEvent

LifeEvent 是 Data Core 对用户生活中一个可追溯事件的规范化表达。一个 Source 可产生零个、一个或多个事件。多个 Source 也可支持同一事件，需通过事件关联/去重关系表达。

```text
LifeEvent
  eventId
  userId
  domain                  travel | health | food | calendar | other 等注册领域
  eventType               由领域注册表定义的稳定类型
  actorRef                行为发起者
  subjectRef              事件主体
  objectRefs              领域对象引用
  occurredAt              时间值 + precision + timezone
  recordedAt
  placeRef                可空或脱敏地点引用
  attributes              版本化领域属性
  evidenceIds[]
  confidence
  attribution             self | other | unknown
  status                  active | corrected | retracted
  idempotencyKey
  revision
```

必须保留行为语义。例如 `travel.search`、`travel.save_place`、`travel.trip_confirmed` 是不同事件。浏览城市信息只说明发生了浏览行为，不等价于用户计划出行。`health.meal_logged` 与模型估算的营养字段也要分别保留来源和估算标记。

### 5.4 Memory Record

```text
MemoryRecord
  memoryId
  userId
  memoryType              identity | preference | goal | state | pattern | episodic
  domain                  可扩展领域注册 ID
  subjectRef
  predicate               稳定关系或属性名
  value                   类型化公共值或领域 payload 引用
  formationMode           explicit | evidence_inferred | state_derived
  status                  candidate | awaiting_confirmation | active | superseded | invalidated
  confidence              0..1，须与 formationMode 一并解释
  confirmation            none | user_confirmed | user_corrected | policy_confirmed
  evidenceIds[]
  dependencyMemoryIds[]   派生记忆依赖
  validFrom / validUntil
  sensitivity             ordinary | personal | sensitive
  allowedPurposes[]       该记忆获准参与的用途
  supersedesMemoryId
  derivation              rule/model ID、版本和输入快照 hash
  createdAt / updatedAt
  revision
```

约束：

- `explicit` 表示用户明确提供。用户确认的稳定偏好可直接成为 active，但仍须允许后续修改。
- `evidence_inferred` 表示从多次或多源行为推导。默认先处于 candidate，达到领域规则的最小证据数后可成为低风险 active 记忆或等待确认。它不得仅凭单次弱行为成为长期偏好。
- `state_derived` 表示由事件或其他记忆按规则推导出的状态或预测。它必须记录依赖和计算版本，在依赖变化时失效并重算。
- 置信度用于表达证据支持程度，不替代敏感度、授权和用户确认状态。
- `validUntil` 按记忆语义和领域规则决定。短期意图、行程状态可在日期后失效。明确长期偏好不能仅因短期未提及而自动消失。

### 5.5 Goal 与状态机

Goal 是 `goal` 类型记忆的结构化扩展，不另设与 Memory 不一致的事实来源。

```text
GoalPayload
  goalKind
  title
  desiredOutcome
  constraints[]
  startAt / targetAt
  status                  candidate | confirmed | planning | active | paused | completed | abandoned | expired
  progress                可选的类型化领域进度
  linkedEventIds[]
  linkedTaskIds[]
  nextReviewAt
```

模型从行为推测出的潜在目标先作为意图候选，不直接写为 `confirmed` Goal。用户确认后，Goal Tracker 才建立正式状态机并向领域 Agent 暴露为可推进目标。

### 5.6 Personal Profile 投影

Profile 按用户、领域、用途生成，不拼接成不可追踪的长文本。

```text
ProfileAttribute
  profileKey
  domain
  typedValue
  confidence
  evidenceMemoryIds[]
  allowedPurposes[]
  validAt
  expiresAt
  projectionVersion
```

模型上下文只能经 Profile/Memory Query 的用途过滤和最小化组装，不应直接读取完整记忆数据库。

## 6. 记忆形成与生命周期

### 6.1 Memory Formation Pipeline

```mermaid
flowchart TD
  A[来源接入与授权校验] --> B[解析结构化字段]
  B --> C[主体归属与时间归一]
  C --> D[事件分类、去重与证据绑定]
  D --> E[按领域规则生成记忆候选]
  E --> F[检查授权、敏感级别、证据和置信门槛]
  F --> G{形成策略}
  G -->|用户明确表达| H[创建显式候选或已确认记忆]
  G -->|多证据推导| I[累积候选与观察窗口]
  G -->|状态推导| J[计算带依赖的派生记忆]
  H --> K[融合、冲突处理与版本化]
  I --> K
  J --> K
  K --> L[更新 Memory、Profile 与主动决策事件]
  L --> M[查询、纠正、撤销、删除与重算]
```

### 6.2 阶段职责与实现选择

| 阶段 | 主要职责 | 推荐实现 |
|---|---|---|
| 来源接入 | 身份、授权、幂等、来源注册 | 确定性代码与源适配器 |
| 解析 | OCR、网页/文件解析、领域字段提取 | 解析器、OCR、可插拔模型 |
| 主体与时间 | 当前用户归属、事件时间与采集时间分离 | 规则校验，歧义保留 unknown 并请求确认 |
| 事件归一 | 类型映射、事件关联、去重、Evidence 绑定 | 稳定规则，模型只给候选分类 |
| 候选生成 | 提取偏好、目标、状态、情景候选 | 领域规则加可选 LLM 抽取 |
| 记忆融合 | 同键更新、冲突、置信与版本 | 确定性策略，冲突时保留并标记 |
| 规律学习 | 重复度、时间窗口、最小样本 | 本地统计优先，可替换算法 |
| 主动决策 | 候选资格、时机、价值、抑制 | 可解释规则与可校准打分 |

模型输出必须进入 schema 校验和证据白名单校验。无法验证的事实不写入 active 记忆。模型超时或不可用时，来源和确定性事件仍可保存，记忆候选与主动生成按安全默认降级。

### 6.3 候选评估与确认策略

| 形成模式 | 示例 | 默认处理 | 可用范围 |
|---|---|---|---|
| 显式表达 | “我不吃香菜”“我计划去成都” | 解析后保留原始表达证据；高影响或歧义字段要求确认 | 符合用途授权的记忆查询和服务 |
| 证据推导 | 多次浏览、收藏或记录同类偏好 | 先形成短期候选；达到领域定义的样本数、来源多样性和时间跨度后再提升 | 候选阶段仅用于低打扰、近期相关的建议 |
| 状态推导 | 旅游行程到期、记录周期进度 | 由确定性规则计算并标记派生来源和有效期 | 仅用于匹配该状态的任务或推荐 |

初始置信度应由领域规则配置，并通过离线评测校准，不在公共协议里写死为全领域通用阈值。健康相关推断对推荐用途采取更严格的确认与授权策略。

### 6.4 融合、冲突和修正

- 对 `subject + domain + predicate + contextKey` 建立可配置的合并键。领域可覆盖上下文定义，例如“旅行预算”要按币种、行程或时间范围区分。
- 明确表达或用户纠正具有最高决策优先级。纠正旧记忆时创建新版本，旧版本标记 `superseded` 并保留必要审计关系。
- 与现存记忆冲突的新推断先并存为 candidate 或冲突状态，不静默覆盖。
- Consolidate 将多条支持同一结论的证据归并到一个记忆投影，原始事件仍保留。
- Update 以新证据修订当前有效值，并保留版本和证据。
- Invalidate 在事实过期、用户撤销或来源失效时将记忆移出在线查询。
- Recompute 在证据、规则或依赖变化时重算派生记忆和 Profile。

### 6.5 删除与“不再记住”

删除需区分删除单条认知结论、撤回来源授权和删除源数据。删除记忆时，系统需要记录不再由同一组证据自动重建该结论的用户决定，或按产品选择同时撤回相关源事实。新的独立证据可以重新触发候选，但不得静默恢复用户已删除的同一结论。

来源撤回或删除按依赖图处理：

```text
Source 撤回
  → Evidence 不再可用
  → 关联 LifeEvent 撤回或降级
  → 派生 Memory 失效并重算
  → Profile 属性重算
  → 引用失效证据的主动候选撤回
  → 已投递卡片不可继续确认，保留必要审计状态
```

对于一个记忆仍有其他独立有效证据的情况，删除一条来源只移除该证据并重算置信度，不应无条件删除整个记忆。

### 6.6 生命周期策略

生命周期是领域注册策略，不以统一线性衰减应用于所有记忆。

| 内容类型 | 生命周期建议 | 失效或复核事件 |
|---|---|---|
| 长期偏好、身份事实 | 长期有效，保留来源与更新时间 | 用户纠正、来源撤回、明确复核结果 |
| 短期兴趣或潜在意图 | 观察窗口与衰减由领域策略配置 | 超出观察期、用户否认、目标转化或放弃 |
| 旅游候选目标 | 随近期证据累计，确认后转正式 Goal | 用户确认、否认、日期过期或行程完成 |
| 已确认行程状态 | 有效至行程结束及合理回访窗口 | 变更、取消、完成、日期过期 |
| 单次餐食 Episodic | 作为历史事件保留，按用户管理策略删除 | 用户删除、来源删除或数据保留期限到期 |
| Profile/Pattern | 投影或统计结果按证据窗口重算 | 新记录、证据删除、规则版本更新 |

## 7. 旅游与健康领域设计

公共架构先提供稳定的 `Source`、`Evidence`、`LifeEvent`、`MemoryRecord`、`Goal`、Profile、Recommendation Candidate 和反馈契约。领域以注册项扩展事件类型、payload schema、敏感度、记忆提炼规则、生命周期和主动触发器。

```text
DomainRegistry
  domainId
  schemaVersion
  eventTypes[]
  memoryPredicates[]
  candidateFormationRules[]
  lifecyclePolicies[]
  sensitivityPolicy
  goalStatePolicy
  proactiveStrategies[]
  profileProjectors[]
```

新增领域应实现以上扩展点并通过公共契约测试。新领域不能自行绕过来源授权、证据验证、删除传播、推荐资格和反馈状态机。

### 7.1 旅游领域

#### 事件类型建议

| 事件 | 语义 | 初始来源 |
|---|---|---|
| `travel.content_viewed` | 查看旅游内容 | 用户主动分享或将来授权采集 |
| `travel.place_searched` | 搜索目的地或景点 | 分享内容、Agent 任务结果或将来授权采集 |
| `travel.place_saved` | 收藏地点或攻略 | 授权来源或用户分享 |
| `travel.transport_considered` | 查询交通方案 | 用户主动输入或授权查询结果 |
| `travel.booking_observed` | 观察到预订记录 | 用户分享、日历或经授权只读任务 |
| `travel.trip_proposed` | 系统形成潜在旅行意图 | 多条关联事件推导 |
| `travel.trip_confirmed` | 用户确认旅游计划 | Travel Agent `save_trip` 或用户明确确认 |
| `travel.trip_changed` | 日期、目的地或约束发生变更 | Agent 更新或用户修正 |
| `travel.trip_started/completed/cancelled` | 旅程状态迁移 | 用户确认、日历/任务结果或有授权的状态来源 |

#### 旅游 Memory/Goal 扩展字段

```text
TravelGoalPayload
  destinationRef
  dateRange
  travelersRef[]          可选，需确认主体与分享范围
  budgetRange             可选，币种和精度明确
  interests[]
  constraints[]
  bookingStatus[]         unknown | considering | observed | confirmed
  itineraryRefs[]
```

潜在旅行意图应按目的地实体、事件时间窗、行为类型多样性和近期性聚合。单次搜索只形成行为事件。多次行为产生 `candidateGoal`。用户确认后才进入 planning/active。确认的 `save_trip` 继续走现有 `TripSignalWriter` 单一路径，同时新增规范化事件和记忆投影，不另建第二个行程事实源。

#### 旅游主动服务

- Goal-driven：已确认行程但缺少用户关心的规划信息时，建议进入旅游 Agent 补充计划。
- State-driven：行程临近、日期改变或计划存在未确认关键字段时，提供一次性提醒。
- Pattern-driven：只在用户授权且样本足够后，利用已确认行程与反馈调整行程节奏、内容类型偏好。
- Opportunity-driven：持续关注一个目的地的多类行为形成候选意图，询问用户是否要开始规划。
- 用户已建立同一目的地和日期范围的旅行桌面、已否认该意图、已取消行程或已有同一有效卡片时，抑制重复建议。

#### 旅游验收例

1. 用户分享攻略并保存。系统创建来源与内容证据、`content_viewed` 或 `place_saved` 事件，不创建已确认行程。
2. 用户在多个时间点查看同一城市的攻略、景点和交通信息。Intent Detector 生成带证据的候选旅游目标，提供一次“是否需要开始规划”的卡片。
3. 用户确认后创建 Goal，并由旅游 Agent 生成可编辑计划。用户确认目的地和日期后复用 `save_trip` 写入现有行程信号。
4. 用户修改日期或目的地时，旧状态和关联候选更新，旧卡片失效，不能继续提交为有效反馈。
5. 用户删除某条攻略分享后，系统移除对应证据并重算候选。若仍有其他独立证据，候选按剩余证据重新评估。

### 7.2 健康领域

首期健康范围聚焦饮食记录和一般性生活习惯，不推导临床判断、疾病或医疗处置。

#### 事件类型建议

| 事件 | 语义 | 初始来源 |
|---|---|---|
| `health.meal_observed` | 从图片/文本识别到可能的一餐，尚未记入用户账本 | 用户主动输入或分享 |
| `health.meal_logged` | 用户确认并保存的一餐 | 健康 Agent `save_meal` 成功结果 |
| `health.meal_corrected` | 用户修改食物、时间、份量或营养字段 | `save_meal` 更新路径 |
| `health.nutrition_estimated` | 字段由模型或规则估算 | 与餐食事件关联并标明估算来源 |
| `health.preference_expressed` | 用户明确表达饮食偏好或回避 | 对话确认或资料编辑 |
| `health.goal_created/updated/completed` | 饮食记录或生活习惯目标变化 | 用户明确确认 |
| `health.meal_pattern_observed` | 在受限时间窗口统计的饮食模式 | 多条已确认餐食事件聚合 |

#### 健康 Memory 扩展字段

```text
MealEpisodicPayload
  mealRecordRef
  eatenAt
  category
  foods[]
  quantities[]           可选，保留原始单位与归一值
  nutrition[]            每个营养值标记 user | estimate | source
  correctionRefs[]

HealthGoalPayload
  goalKind               meal_logging | nutrition_awareness | user_defined_lifestyle
  target
  period
  userConstraints[]
  status
```

餐食专用存储继续作为餐食业务记录的权威写入路径。`save_meal` 成功后由适配器发布事件，Memory Core 创建与餐食记录关联的 Episodic 记忆及符合条件的候选。Memory Core 不复制一份可独立编辑的餐食账本，不允许出现记录更新时间、营养补全或删除状态不一致。

营养字段必须区分用户提供、模型估算和外部来源。估算值不能被转写为用户明确陈述。模型估算若缺少份量或来源依据，应保留不确定性，不能用于高影响的主动判断。

#### 健康主动服务

- Goal-driven：用户确认饮食记录目标后，健康 Agent 可以展示进度或按用户设置的周期提供回顾。
- State-driven：只根据用户确认的记录和目标状态更新进度。不得以缺少记录推断用户没有进食。
- Pattern-driven：对多条确认餐食记录进行时间窗口统计，提供可检查的总结。样本数量未达到注册策略时不生成规律记忆。
- Opportunity-driven：根据用户近期明确询问或反复记录的主题提供健康 Agent 入口，不推断疾病或医疗风险。
- 用户暂停目标、关闭相关主动服务、纠正餐食或撤销授权后，立即更新进度、候选和推荐。

#### 健康验收例

1. 用户发餐食图片，先形成 `meal_observed` 和解析证据。用户确认后调用现有 `save_meal`。
2. `save_meal` 返回成功后，生成可追溯的 `meal_logged` 事件和 Episodic 记忆。重复确认使用餐食记录 ID 保证幂等，不生成重复事件。
3. 用户补充营养信息时，只更新对应业务记录并发布 `meal_corrected` 或 `nutrition_estimated` 变更，画像和周期总结按需重算。
4. 多次记录只形成带时间窗口、样本数与证据集合的饮食模式候选。单次餐食不变成稳定偏好。
5. 用户明确说“不吃香菜”时，创建显式偏好候选。消歧后可形成长期偏好，并支持查看证据、纠正和删除。
6. 用户删除餐食记录后，该记录关联证据撤回，统计重新计算，引用旧证据的卡片不能继续展示。

### 7.3 领域扩展约定

每个领域注册项必须定义：

- 稳定的 `domainId`、schema version 和可识别事件类型。
- 主体归属规则、敏感级别和允许用途。
- 领域属性 schema、单位/时区/实体归一规则。
- 记忆候选生成、最低证据要求、用户确认等级和生命周期。
- 目标状态机及可接受的外部事件。
- 派生状态的依赖关系和重算方式。
- 可用主动触发器、硬性抑制条件和可执行的服务入口。
- 契约测试、事件样例和删除/修正样例。

未知领域、未知事件版本或非法 payload 应保持原始来源可追踪，但不能进入 active Memory 或推荐。Schema 升级通过显式版本迁移完成，禁止静默解释未知字段。

## 8. Proactive Intelligence 决策机制

### 8.1 四类触发策略

| 策略 | 判断依据 | 旅游应用 | 健康应用 |
|---|---|---|---|
| Goal-driven | 已确认目标、阶段、阻塞项、下一步 | 行程规划缺少用户需要确认的信息 | 记录目标到达用户设置的回顾时间 |
| State-driven | 当前有效状态、截止时间、状态变化 | 临近行程、目的地或日期变更 | 用户确认记录更新后的目标进度 |
| Pattern-driven | 具有重复性、样本门槛和稳定窗口的规律 | 已确认旅行反馈形成的偏好 | 确认餐食记录形成的时间/类别汇总 |
| Opportunity-driven | 近期关联行为形成的潜在意图或可服务机会 | 多类成都旅行信号形成待确认意图 | 用户近期重复关注某个饮食记录主题 |

四类策略共用一个引擎和统一候选接口，不要求每种策略独立部署 Agent。

### 8.2 潜在意图评分

首期使用可解释的确定性评分，不引入序列神经网络作为依赖。每条行为按领域策略赋权并考虑时间衰减和主体/实体匹配：

```text
intentScore = sum(weight(eventType) * recency(eventTime) * evidenceQuality)
              * entityConsistency
              * behaviorDiversity
              - conflictPenalty
```

其中 `recency` 随观察时间递减。权重、窗口和阈值放入领域策略配置并用评测集校准。输出包含分项原因、输入事件 ID、生成时间和过期时间。意图分数不直接作为用户确认的替代。

旅游示例中，攻略搜索、景点收藏、交通查询和住宿查询围绕同一个目的地聚合时，可以提高候选意图的证据多样性。若事件主体不确定、属于他人、跨越不相关日期或与已确认取消状态冲突，应降低或抑制候选。

### 8.3 五阶段投递判断

| 阶段 | 需要回答的问题 | 失败处理 |
|---|---|---|
| Eligibility | 用户是否授权此数据用途，领域是否允许此类服务 | 不创建投递候选，记录原因码 |
| Intent | 是否有足够证据表明存在目标或需求 | 保留观察或候选，不打扰用户 |
| Relevance | 服务是否匹配当前记忆、目标或状态 | 丢弃低相关候选 |
| Timing | 当前是否在有效窗口、免打扰与界面状态是否合适 | 延迟或等待下次首页/卡片刷新 |
| Utility | 当前价值是否高于打扰和重复成本 | 抑制、冷却或降低优先级 |

排序可采用：

```text
utility = P(need) * serviceValue * confidence * timingFit
          - interruptionCost
          - repetitionPenalty
          - sensitivityPenalty
```

该表达是评分架构，不要求将所有因子视作精确概率。首期应先执行确定性硬过滤，再以可解释规则排序。首页推荐适合低中断服务。桌面卡片复用已投递候选快照，不在卡片进程重新进行高成本推理。

### 8.4 候选与投递状态

```text
candidate → eligible → delivered →
  accepted | dismissed | completed | snoozed | expired | withdrawn
```

候选至少包括：`candidateId`、`strategyId`、`domain`、`serviceKind`、`title/action`、`evidenceIds`、`intentScore`、`utilityFactors`、`createdAt`、`expiresAt`、`dedupeKey` 和状态版本。

- 同一 Goal、同一状态变化和同一证据集合生成稳定去重键。
- 用户 dismiss 进入按场景或主题定义的冷却，不影响无关领域。
- 用户 completed 消费对应一次性任务或状态信号，并更新相关记忆/Goal。
- 用户 accepted 应创建明确的 Agent 草稿任务或导航动作。不能把 accepted 解释为授权交易。
- 候选证据被删除、授权撤销、时间过期或源业务状态变化时，立即撤回旧候选。
- 每条候选可查看人类可理解的依据，内部保存实际证据 ID 和决策原因码。

### 8.5 首页与桌面卡片

- 复用现有首页推荐、PersonalIntelligence 投递/反馈及桌面卡片展示能力，逐步让新决策引擎成为共同候选来源。
- 卡片只读取当前用户有效的投影快照。权限变化或会话失效时，清空相应缓存。
- 卡片动作携带 `candidateId + expectedRevision + action`，服务端/本地核心在提交时重新检查投递资格和证据有效性。
- 推荐的依据入口展示“由于哪些已记录的行程/目标/餐食记录”，不向用户暴露不必要的原文或模型内部评分。
- 提供关闭某领域主动服务、关闭个性化推荐、查看/修改/删除相关记忆的管理入口。

## 9. 核心服务接口

接口以宿主对 HAR 的适配层为边界。实现时先核对 PersonalIntelligence HAR 1.0.2 的公开 DTO 与能力，缺少的能力通过向后兼容的宿主适配或明确版本升级补足，不在调用方伪造 HAR 已具备的能力。

### 9.1 Data Core 契约

```typescript
interface DataCoreService {
  registerSource(input: SourceInput): Promise<SourceResult>;
  ingestEvidence(input: EvidenceInput): Promise<EvidenceResult>;
  upsertEvents(input: LifeEventInput[]): Promise<EventChangeResult>;
  retractSource(request: SourceRetraction): Promise<RetractionResult>;
  queryEvents(request: EventQuery): Promise<EventPage>;
  getEvidence(request: EvidenceQuery): Promise<EvidencePage>;
}
```

核心行为约束：写入具备幂等键；来源更新生成 revision；完整快照才可表达权威删除；撤回操作触发下游重算事件；查询必须执行用户身份、授权、有效状态和用途过滤。

### 9.2 Memory Service 契约

```typescript
interface MemoryService {
  query(request: MemoryQuery): Promise<MemoryPage>;
  createCandidate(input: MemoryCandidateInput): Promise<MemoryResult>;
  confirm(request: MemoryConfirmationRequest): Promise<MemoryResult>;
  correct(request: MemoryCorrection): Promise<MemoryResult>;
  invalidate(request: MemoryInvalidation): Promise<MemoryResult>;
  getEvidence(request: MemoryEvidenceRequest): Promise<EvidenceResult>;
  rebuild(request: MemoryRebuildRequest): Promise<RebuildResult>;
}
```

`MemoryQuery` 必须带 `purpose`、领域过滤、当前用户会话和分页快照时间。Agent 不能以省略 purpose 的通用请求读取所有敏感记忆。变更请求以 revision 做乐观并发检查，重复确认和重试必须幂等。

### 9.3 Proactive Intelligence 契约

```typescript
interface ProactiveIntelligenceService {
  onDataChange(change: IntelligenceChange): Promise<void>;
  evaluate(request: TriggerEvaluationRequest): Promise<EvaluationResult>;
  listDeliveries(request: DeliveryQuery): Promise<DeliveryPage>;
  submitFeedback(request: RecommendationFeedback): Promise<FeedbackResult>;
  retractInvalid(request: InvalidCandidateQuery): Promise<RetractionResult>;
}
```

引擎只产出结构化候选，不执行 Agent 工具。候选写入、HAR 评估/投递和宿主 UI 投影需要维持一致事务边界，或者使用可重放 Outbox 确保失败可恢复。反馈事件以 recommendation ID、状态版本、用户主体和幂等键写入。

### 9.4 Domain Adapter 契约

```typescript
interface PersonalIntelligenceDomainAdapter {
  definition(): DomainDefinition;
  mapBusinessRecord(record: DomainBusinessRecord): LifeEventInput[];
  formCandidates(events: LifeEvent[], memories: MemoryRecord[]): MemoryCandidateInput[];
  updateGoals(change: IntelligenceChange): Promise<GoalChange[]>;
  evaluateTriggers(context: DomainTriggerContext): Promise<ProactiveCandidate[]>;
  lifecyclePolicy(): DomainLifecyclePolicy;
}
```

旅游和健康适配器可以读取各自业务模型，但必须经公共适配器发布事件。领域 Agent 的私有沙箱记忆可以保留对话工作上下文，不作为个人认知的唯一权威来源。

## 10. 数据流、重试与失败处理

### 10.1 正常数据流

1. Data Source Adapter 校验当前会话、来源状态、采集授权和目标用途。
2. 原始证据引用与来源 envelope 幂等写入，敏感原文按现有安全边界保存。
3. Extractor 产生结构化字段。字段保留时间精度、主体和提取置信度。
4. Event Normalizer 校验主体、行为语义、事件时间、去重和证据引用。
5. Event Store 提交事件及 Outbox 变更。
6. Memory Formation 依据 Domain Registry 形成候选，执行授权、证据、冲突和确认门槛。
7. Memory 生命周期服务更新记录与 Profile 投影。
8. Proactive Intelligence 消费变更，重算受影响的 Goal/State/Pattern/Intent 与候选。
9. 推荐核心执行证据检查、评分、去重、冷却和投递。首页/卡片读取同一候选状态。
10. 用户反馈产生幂等变更，更新候选及领域状态，并进入下一次闭环。

### 10.2 事务与一致性

- 单个来源和对应 Source/Event Outbox 写入在可用的本地数据库事务内完成。
- 跨 HAR 与宿主业务存储无法形成原子事务时，使用 Outbox/Inbox、幂等键、重试状态和可重放处理器达成最终一致。
- 反馈投递资格、证据读取和卡片投影按现有 PersonalIntelligence 接入要求保持事务一致，或通过 expected revision 防止旧卡片提交。
- 删除操作先使来源和证据不可用于新查询/投递，再异步清理派生投影。清理期间 UI 不应继续展示使用已撤回证据的候选。
- 长时间重算保存处理游标、schema/rule version 和输入快照 hash，防止半途失败后把新旧版本混合为一个结果。

### 10.3 降级和恢复

| 故障 | 处理行为 |
|---|---|
| 用户身份无效或切换账号 | 立即停止写入、查询和投递，关闭会话并清理用户缓存 |
| 来源未授权或授权撤回 | 拒绝新采集；撤回关联处理任务并重算下游 |
| OCR/模型不可用 | 保留来源和原始证据状态，确定性提取可继续，未验证字段不升级为事实 |
| HAR/数据库暂时失败 | 记录 Outbox 待重试，不丢弃来源变更，不显示未提交成功状态 |
| 领域 payload 版本未知或非法 | 保存可回溯的来源失败状态，隔离事件，不形成 active memory 或服务候选 |
| 规则版本升级 | 选择性重算受影响投影，保留版本和输入指纹，避免全量无差别重写 |
| 推荐候选过期或证据变化 | 提交时重新验证，撤回过期卡片并给 UI 返回明确失效状态 |
| 主动引擎不可用 | 记录与查询能力继续工作，暂停新投递，已有有效卡片按资格检查处理 |

## 11. 隐私、权限与用户控制

### 11.1 授权模型

授权对象包含用户、来源、数据类别、目的、有效期、操作模式和撤销时间。至少将以下能力分别授权：

- 采集或读取某来源。
- 保存原始证据或结构化记录。
- 从记录推导个人记忆。
- 将记忆用于某领域 Agent 上下文。
- 将记忆用于推荐或主动服务。
- 在用户确认后执行某类工具动作。

授权 GUI 查看订单不等于允许将订单用于所有偏好推断。用户允许分享一张行程截图，也不等于允许后台持续读取旅游 App。

### 11.2 敏感数据处理

- 健康记录按敏感数据处理，默认仅在健康领域用途内查询和展示。
- 身份、家庭关系、健康、精确位置、消费及订单等字段按领域策略限制 Profile 和推荐用途。
- 发往云模型的内容经过用途过滤和最小化。主动候选排序优先使用端侧数值特征、脱敏标签和证据 ID。
- 审计存储主体范围、操作类型、授权版本、状态变化、hash 与耗时。除非产品交互明确需要，不复制完整图片、对话或健康原文进入审计。
- 用户可以查看记忆内容、记忆依据、允许用途、有效期和来源状态，并执行纠正、删除或关闭领域服务。

### 11.3 Data Core 不变量

1. `occurredAt` 不得以采集时间静默代填。确实只能近似时必须带时间精度和推断来源。
2. `subjectRef=other` 或 `unknown` 的事件不能默认形成当前用户的 identity/preference 事实。
3. 一次浏览、搜索、收藏不能直接形成稳定偏好或确认目标。
4. 业务 Agent 查询历史记录的动作不得被记录为用户此刻执行了原业务行为。
5. 推荐候选的 evidence ID 必须属于当前用户、当前有效授权和候选允许用途。
6. 用户拒绝只影响相应策略、主题或时间窗口，不推断为对所有相邻服务的永久拒绝。
7. 撤销来源后，不得在缓存、卡片、Profile 或 Agent prompt 中继续使用已经撤销的证据。

## 12. 评测、观测和质量指标

评测集应覆盖旅游与健康领域，包含正例、边界例、主体错误、缺失时间、来源重复、用户纠正、来源撤回、授权撤销、模型不可用和规则升级。

| 模块 | 指标 | 建议的评测方法 |
|---|---|---|
| 来源采集 | 成功率、字段完整率、重复率、错误主体率 | 固定来源样本和幂等重放 |
| Event Normalizer | 事件分类、主体归属、时间解析、去重精度 | 旅游/餐食标注集，错误主体作为阻断项 |
| Memory Formation | Precision、误记率、漏记率、证据覆盖率 | 人工标注候选与证据，区分显式/推导/派生 |
| Lifecycle | 更新、冲突、失效、重算正确率 | 变更序列与删除传播测试 |
| Memory Retrieval | Recall@K、Precision@K、证据命中率、越权率 | 按 purpose 与领域做授权矩阵测试 |
| Profile | 属性准确率、证据完整率、过时率 | 对比底层有效记忆生成的投影 |
| Goal/State | 目标确认率、状态迁移准确率、过期识别率 | 旅游规划和健康目标状态机用例 |
| Pattern | 最小样本遵守率、规律精度、窗口准确率 | 少于阈值时断言不形成规律 |
| Proactive | 需求候选 Precision、采纳率、完成率、重复率 | 影子评估加小流量用户反馈 |
| 用户控制 | 删除传播时延、撤权生效时延、旧卡片拒绝率 | 端到端删除/撤权测试 |
| 运行质量 | 重试恢复率、事件积压、投递延迟、崩溃率 | 本地审计指标和故障注入 |

优先观察三个产品指标：记忆准确率（Memory Precision）、后续任务改善度（Memory Utility）和主动服务采纳/拒绝比例（Proactive Acceptance 与负反馈率）。仅增加记忆数量不视为闭环成功。

### 12.1 影子评估与上线观测

主动规则上线前先以 shadow mode 消费事件，只记录匿名化决策原因码、证据数量、候选分值和抑制原因，不投递给用户。对照人工标注集通过后，再在首页低打扰位置启用。观察候选采纳、dismiss、重复投递、过期撤回和用户主动关闭指标，按旅游与健康分别调整参数。

审计不得记录模型完整内部推理。保留规则版本、输入事件/记忆 ID、白名单决策特征、结果状态和耗时，确保能解释决策且不过度复制个人数据。

## 13. 实施路线

执行顺序以端到端最小闭环为原则，同时完成完整三模块目标设计。GUI 运行时恢复、Qwen 专项接入和跨应用交易执行不作为 P1-P3 的阻塞依赖。

### P0：契约与现状盘点

**目标**：把现有旧采集、健康业务记录、旅游信号和 PersonalIntelligence HAR 的存储归属、ID、更新、删除和授权逐一映射。

**工作项**：

- 对 HAR 1.0.2 DTO、公开入口及已覆盖能力建立宿主契约映射。
- 盘点 daily-log/index、Agent 沙箱、餐食存储、行程信号和 HAR 中各对象的权威写入口。
- 固定 Source、Evidence、LifeEvent、Memory、Goal、Profile、Candidate 的逻辑 schema 与版本策略。
- 制定旅游和健康领域注册定义与事件样例。
- 定义用户删除单条认知记忆时的“禁止自动重建”语义和 UI 控制入口。

**验收**：接口/字段映射表覆盖两领域；每个业务记录明确唯一权威写入路径；所有删除与变更路径均有来源及下游对象清单。

### P1：统一事件与记忆形成基础

**目标**：以现有 HAR 为 Memory 和推荐治理基础，建立领域类型清晰且证据可追溯的公共适配路径。

**工作项**：

- 扩展宿主 Intelligence Observation 映射，携带来源类型、事件类型、主体、事件时间、置信度、敏感度、用途授权、evidence-only 标记与 schema version。
- 为健康 `save_meal` 成功/修改和旅游 `save_trip` 成功/修改发布规范事件，并使用业务记录 ID 保证幂等。
- 建立 Memory Candidate 管线，支持六种 `memoryType`、三种 formation mode、候选状态、证据集合与确认操作。
- 提供用户可查询、确认、纠正、查看证据、失效和删除的最小 Memory Service/UI 路径。
- 明确业务事实与认知记忆的投影关系，Agent 沙箱会话记忆不自动导入个人 Memory。
- 接入 Source/Memory 变更事件和可重试处理，删除先阻断证据使用，再重算投影。

**验收**：用户确认一餐后能查询到一条指向餐食记录和原始输入证据的 Episodic Memory；用户确认行程后能查询到正确主体、目的地和日期的 Goal/State；任一记录重复同步不产生重复事件或记忆。

### P2：旅游与健康认知闭环

**目标**：支持偏好、目标、状态、情景记忆的创建、更新、冲突和重算，并动态生成 Profile。

**工作项**：

- 实现旅游领域 Registry：搜索/收藏等行为事件、潜在旅游意图、Goal 状态机、行程变更和结束。
- 实现健康领域 Registry：餐食 Episodic、用户明确饮食 Preference、健康生活 Goal、营养估算来源及纠正。
- 为行为推导定义每类事件权重、实体一致性、证据多样性、观察窗口、最小样本和过期规则。
- 建立偏好与目标冲突处理，明确表达和用户纠正优先于行为推断。
- 建立 Profile Projector，按领域和用途生成带证据 ID、有效时间和投影版本的属性。
- 实现数据更新、用户纠正、来源撤回、单项删除与依赖重算。

**验收**：多条旅游行为可以产生带证据的候选意图，但单次浏览不会生成正式 Goal；用户确认后 Goal 进入 planning；多条已确认餐食可产生带时间窗口的模式候选，少于最小样本时不生成 Pattern；用户纠正偏好后 Profile 和后续查询立即反映新版本。

### P3：Proactive Intelligence 与体验投递

**目标**：把统一认知用于受控的目标、状态、规律和机会驱动服务。

**工作项**：

- 建立公共触发契约和 Goal/State/Pattern/Opportunity 四类策略注册机制。
- 实现资格、意图、相关性、时机、价值/打扰评估及原因码。
- 建立候选幂等、去重、冷却、拒绝反馈、完成消费、失效撤回和投递历史。
- 复用 PersonalIntelligence HAR 推荐资格、证据、投递和 Feedback 服务；更新适配评分，使其接收真实可解释的候选因素。
- 首页和桌面卡片使用同一候选状态，提交动作时重新校验证据、授权和 revision。
- 先 shadow 运行并与人工标注对比，再逐步投递旅游与健康低打扰建议。

**验收**：持续旅游信号可产生一次候选并在确认后转正式 Goal；已确认行程触发行前建议且日期变更后旧建议撤回；健康周期回顾只基于用户确认记录和目标；重复曝光、dismiss 冷却、completed 消费和删除后撤回均符合状态机。

### P4：扩展来源与自动化能力

**目标**：在公共架构稳定后扩展采集与执行。

**工作项**：

- 恢复 GUI 工作流运行时，从一个只读来源和有限字段清单开始。
- 每次 GUI 工作流分别生成 Task Record 和 Observation Record，保留操作者、授权范围、步骤审计与事件发生时间。
- 评估 Qwen 专用模型适配，按文本、流式、工具调用和图像任务逐项验收。
- 引入更多领域 Registry 与事件样例。
- 如需交易或外部副作用，增加专门执行策略、预览、明确授权、二次确认、幂等、执行后核验与审计。

**验收**：只读工作流不能误触写入操作；助手代查订单不能形成当前购买事件；权限撤销停止后续采集并传播撤回；外部动作只有在用户对该动作明确确认后执行，并有可核对结果。

### 阶段依赖图

```mermaid
flowchart LR
  P0[P0 契约盘点] --> P1[P1 统一事件与记忆基础]
  P1 --> P2[P2 旅游/健康认知]
  P2 --> P3[P3 主动引擎与投递]
  P3 --> P4[P4 新来源与执行扩展]
  HAR[现有 HAR 接入] --> P1
  Meal[现有餐食记录] --> P1
  Trip[现有行程写入] --> P1
  GUI[GUI 运行时恢复] -. 独立扩展 .-> P4
  Qwen[Qwen 专项联调] -. 可选模型扩展 .-> P4
```

## 14. 测试策略

### 14.1 单元与领域契约测试

- 每个领域事件 schema 的字段校验、未知版本拒绝和稳定 ID。
- 事件主体 `self/other/unknown` 的归属规则。
- 事件发生时间、采集时间、时区和日期精度的解析。
- 领域记忆候选门槛、显式确认、模式最小样本、TTL 与冲突优先级。
- `candidate`、`active`、`superseded`、`invalidated` 之间的合法状态迁移。
- Goal 状态机和推荐状态机的非法迁移拒绝。
- 评分分项、硬过滤、冷却、重复和效用排序的确定性样例。

### 14.2 PersonalIntelligence 集成测试

- Source 导入幂等、更新撤回旧来源、删除证据、重试和 Outbox 恢复。
- HAR 服务端/本地 Subject 隔离、账号切换、会话失效和跨用户访问拒绝。
- Memory 查询用途过滤、分页快照、失效证据过滤和 Evidence 查询。
- 推荐投递时证据仍有效、事务提交与 UI 投影一致、反馈重复幂等。
- 旧卡片 revision 提交、来源撤回后反馈拒绝、撤销负反馈后候选恢复规则。

### 14.3 端到端验收场景

1. **旅游潜在意图**：导入多条同城旅游行为，检查行为事件、候选 Goal、证据说明、用户确认和正式状态流转。
2. **旅游已确认行程**：`save_trip` 后建议行前服务，用户改日期后旧候选失效且新候选幂等生成。
3. **健康餐食**：图片/文字解析、用户确认、`save_meal`、结构化事件、Memory 查询及证据回溯。
4. **营养估算与纠正**：用户值和 estimate 来源区分，更新后重算 Profile，不修改原始输入证据。
5. **偏好冲突**：明确偏好与多次行为推断相冲突时，明确表达占优并留下冲突来源。
6. **主体误判**：分享或对话内容涉及他人时，不形成当前用户的偏好或健康事实。
7. **证据删除**：删除一条证据后移除关联引用并重算，删除唯一证据后撤回记忆和卡片。
8. **删除记忆抑制**：用户删除某结论后，同一旧证据重放不能自动恢复该结论。
9. **授权撤回**：分别撤回存储、个性化和 Agent 使用权限，验证对应处理、查询、缓存与投递停止。
10. **低质量触发**：单次浏览、不确定地点、未知主体、低样本餐食均不主动打扰。
11. **频控和用户反馈**：dismiss 冷却仅影响关联策略，completed 消费一次性候选，重复刷新不重复曝光。
12. **模型不可用**：确定性来源、事件写入仍可完成，不生成未经验证记忆，不阻塞已有查询。

### 14.4 项目级验证

每阶段至少运行 PersonalIntelligence 宿主集成测试、契约测试、架构层依赖检查、ArkTS 检查、DevEco 构建和对应的设备走查。HarmonyOS 设备测试、真实身份服务端联调和外部模型 endpoint 联调必须分别记录，不以构建通过代替设备/服务验收。

## 15. 模块责任矩阵

| 能力 | Data Core | Memory Core | Proactive Intelligence | 领域 Agent / 体验 |
|---|---|---|---|---|
| 来源授权和身份检查 | 负责 | 消费授权结果 | 消费用途决策 | 发起用户交互 |
| 原始证据引用和事件 | 负责 | 查询和引用 | 按 ID 消费 | 提供业务结果 |
| 记忆候选与确认 | 提供事件和证据 | 负责 | 不负责 | 展示确认或纠正入口 |
| Profile | 提供输入事件 | 负责投影 | 读取用途受限属性 | 按需展示或用于 Agent 上下文 |
| 目标推进 | 保存相关事件 | 存 Goal 与版本 | 识别服务机会 | 旅游/健康 Agent 执行专业任务 |
| 推荐资格和投递 | 提供证据有效状态 | 提供认知信号 | 负责决策与候选生命周期 | 展示及回传反馈 |
| GUI 或外部动作 | 保存任务观察和审计 | 不直接执行 | 只提议机会 | Agent Runtime 按授权、审批和策略执行 |
| 删除和撤回 | 撤回来源、事件与引用 | 传播到记忆和 Profile | 撤回候选和卡片 | 清除相关缓存或会话上下文 |

## 16. 关键决策记录

| 决策 | 结论 | 原因 |
|---|---|---|
| Personal Intelligence Loop 是否新增独立数据存储 | 否 | 闭环是处理机制，继续复用 HAR 和宿主既有业务存储 |
| Profile 是否第七类记忆 | 否 | Profile 是由六类 Memory 生成并可重算的投影 |
| 预测是否作为新记忆类型 | 否 | 预测作为派生 State/领域投影，保存依赖、有效窗口与不确定性 |
| 六类记忆是否对应六套数据库 | 否 | 以共享 Memory Record 和类型化 payload 承载 |
| 首期业务领域 | 旅游、健康 | 与现有 Travel Agent、行程信号、Health Agent 和餐食记录路径匹配 |
| 行为推断是否自动成为正式目标 | 否 | 行为证据生成候选，用户确认后创建正式 Goal |
| 业务记录与 Memory 的权威关系 | 业务记录保持专业域权威写入，Memory 引用其事件形成认知 | 防止行程或餐食双账本漂移 |
| 主动服务首期入口 | 首页与桌面卡片 | 复用现有推荐体验与反馈机制 |
| 主动引擎是否执行动作 | 否 | 执行仍由 Agent Runtime、工具策略和用户确认负责 |
| GUI 与 Qwen 是否为首期依赖 | 否 | 先用分享、对话、日历和现有旅游/健康记录闭合核心模型 |

## 17. 风险与缓解

| 风险 | 影响 | 缓解措施 |
|---|---|---|
| 旧 daily-log/index、业务记录和 HAR 同时保存相似文本 | 形成重复事实、更新删除不一致 | P0 建立权威写入口和 ID 映射，Memory 引用业务记录，不做隐式双写 |
| 把浏览或搜索当成用户确定意图 | 误记目标并造成打扰 | 保留行为事件语义，使用候选目标、时间窗口和用户确认 |
| 健康估算被当成用户事实 | Profile 和建议失真 | 营养字段记录 user/estimate/source，限制用途并显示依据 |
| 删除只清 UI 不清下游 | 卡片或 Agent 继续使用已删信息 | 用依赖图和撤回事件传播，提交时重新检查证据 |
| 不同领域规则相互污染 | 统一分数或 TTL 不适用 | Domain Registry 独立配置权重、阈值、有效期和敏感策略 |
| HAR 现有 API 无法表达新语义 | 宿主和核心职责不清 | P0 做 DTO/API 映射。确需扩展时升级 HAR 并记录版本，不在适配层隐式模拟 |
| 主动候选过多 | 降低信任和卡片质量 | 先 shadow 评估，实施频控、去重、拒绝学习和价值阈值 |
| 后台数据源不可用 | 方案过度依赖未接回能力 | 以现有分享、对话、日历和业务 Agent 作为首批来源 |

## 18. 首期交付判断

当以下条件全部满足时，懂你 Life 才可以称为完成首期 Personal Intelligence Loop：

1. 旅游与健康记录都能通过公共 Source/Evidence/Event 契约进入认知链路，并保留原业务权威来源。
2. 六类记忆可以通过共享模型表达，偏好、目标和状态的形成策略有领域配置。
3. 显式记忆、行为推导候选、派生状态能区分来源和确认等级。
4. Profile 可以根据有效 Memory 增量生成，且可按证据删除和规则版本重算。
5. 主动引擎覆盖 Goal、State、Pattern、Opportunity 四类触发，并具备授权过滤、去重、时机、冷却和反馈闭环。
6. 首页与桌面卡片对同一候选状态保持一致，所有建议都能解释证据并在提交时重新验权。
7. 用户可查看、纠正、删除、撤权和关闭领域主动服务，删除和撤权能传播到 Profile、候选和已投递卡片。
8. 旅游意图和健康饮食样例的端到端、删除、授权和故障恢复测试通过。
9. 记忆精确率、证据覆盖率、主动服务采纳/拒绝和重复投递等指标有可重复评测集和基线。

满足以上条件后，后续增加领域主要工作应落在新 Domain Registry、业务 Adapter、事件 schema、Lifecycle Policy 和 Trigger Strategy 上，沿用公共身份、授权、证据、查询、删除、投递和反馈机制。
