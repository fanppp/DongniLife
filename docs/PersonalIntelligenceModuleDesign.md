# 个人智能闭环模块设计

> 依据：[PersonalIntelligenceLoopArchitecture.md](PersonalIntelligenceLoopArchitecture.md)（目标架构与实施计划）  
> 状态：模块骨架与两条实时链路（健康餐食、旅游行程）已接通并通过自动化验证；主动领域策略以 shadow 模式运行  
> 更新日期：2026-12-10  
> 范围：`entry/src/main/ets/intelligence/` 及其与旅游、健康业务写入路径的接线。`agent-core` 未做任何修改。

## 1. 设计结论

架构文档把懂你 Life 的个人认知拆成 Data Core、Memory Core、Proactive Intelligence 三个模块，外加可插拔的领域注册表。本次重设计把它们落成 `intelligence/` 下的五个内层模块，原 `intelligence/` 根目录保留为平台层。

| 决策 | 结论 |
|---|---|
| 是否新增一套个人数据存储 | 否。来源、事件、记忆、目标状态机、推荐投递与反馈仍全部落在 PersonalIntelligence HAR 的表与既有宿主表；宿主只增加一个按身份分区的事件日志文件 |
| 领域规则放在哪里 | 领域适配器（`domains/`）。Data Core、Memory Core、主动引擎都不含任何旅游或健康规则 |
| 既有来源是否需要迁移 | 否。旧观察格式逐字节保留，既有来源的指纹与证据 ID 不变 |
| 主动引擎是否执行动作 | 否。引擎只产出结构化候选，投递继续走 HAR 的资格、证据、投递与反馈服务 |
| agent-core 是否改动 | 否。`agent-core` 不依赖闭环，闭环也不修改运行时 |

## 2. 模块结构与依赖方向

```mermaid
flowchart TB
    UI[首页 / 桌面卡片 / Agent 工具] --> Platform
    subgraph Platform[平台层：intelligence 根目录]
        Runtime[HarmonyIntelligenceRuntime] 
        Gateway[IntelligenceMemory：HAR 网关]
        Delivery[IntelligenceRecommendations：投递与反馈]
        Adapter[IntelligenceRecommendationAdapter]
        Publisher[PiDomainEventPublisher]
    end
    Platform --> Proactive[proactive：主动机会决策]
    Platform --> MemoryCore[memorycore：个人认知与生命周期]
    Platform --> DataCore[datacore：可信生活数据]
    Proactive --> MemoryCore
    MemoryCore --> DataCore
    DataCore --> Domains[domains：领域注册表]
    Proactive --> Domains
    Domains --> Contracts[contracts：公共契约]
    DataCore --> Contracts
    MemoryCore --> Contracts
    Proactive --> Contracts
    Gateway -. HAR .-> HAR[(PersonalIntelligence HAR 1.0.2)]
```

依赖只能向内指向契约。`tools/check-intelligence-layers.mjs` 把这条规则做成门禁：

| 规则 | 约束 |
|---|---|
| PI-LAYER-001 | 五个内层模块不得依赖页面、服务、Agent、宿主存储或平台 API |
| PI-LAYER-002 | 只有 Data Core、Memory Core 可以直接引用 HAR |
| PI-LAYER-003 | 平台层不得依赖页面 |
| PI-LAYER-004 | 每一层只能依赖它内侧的层 |
| PI-LAYER-005 | Agent 模块不得直接引用 HAR |
| PI-LAYER-006 | 业务服务只能引用身份会话，经端口与闭环连接 |

| 目录 | 文件 | 职责 |
|---|---|---|
| `contracts/` | `PiContractValues` `PiContractTypes` | Source、Evidence、LifeEvent、MemoryRecord、Goal、Profile、候选与变更通知的逻辑类型，以及稳定的标识常量。零外部依赖 |
| `datacore/` | `PiSourceEnvelope` `PiDataCoreService` `PiEventJournal` | 来源信封编解码与校验、幂等发布与撤回、事件和证据查询、运行时不可用时的事件登记与重放 |
| `memorycore/` | `PiMemoryFormation` `PiMemoryLifecycle` `PiMemoryReadModel` `PiMemoryService` `PiGoalTracker` `PiProfileProjector` | 记忆形成管线、生命周期策略、Memory Service、Goal 状态机、Profile 投影 |
| `proactive/` | `PiScoring` `ProactiveEngine` `PiScenarioStrategy` | 意图评分、五阶段投递判断、主动引擎，以及既有规则场景接入引擎的桥 |
| `domains/` | `PiDomainAdapter` `PiDomainCatalog` `travel/PiTravelDomain` `health/PiHealthDomain` | 领域注册契约、默认注册表、旅游与健康领域 |
| 根目录（平台层） | `HarmonyIntelligenceRuntime` `IntelligenceMemory` `IntelligenceRecommendations` `IntelligenceRecommendationAdapter` `PiDomainEventPublisher` 等 | 身份与存储装配、HAR 网关、投递适配、面向业务代码的发布入口 |

## 3. 各模块要点

### Data Core

- **两种写入契约**。完整快照走 `IntelligenceMemory.reconcile`，调用方必须提供权威全量；单条或增量走 `PiDataCoreService.publish` 与 `retract`，以业务记录 ID 作为幂等键。
- **来源信封**。类型化信封携带来源种类、事件类型、主体、发生时间、置信度、敏感级别、用途授权和 payload 版本。未知版本或非法字段解码失败，来源不会进入记忆或推荐。
- **主体归属**。主体不是本人的事件按原主体记录，但 HAR 不会为它生成当前用户的记忆。
- **事件日志**。业务存储与 HAR 之间没有原子事务。运行时未打开时事件先登记到按身份分区的日志，下一次刷新由 `drain()` 重放；失败的条目保留重试，不阻塞其余条目，日志条目上限为 200。

### Memory Core

- **形成管线**。`PiMemoryFormation` 是 HAR 源处理管线的抽取实现：解析信封、归一主体与时间、登记事件，再调用领域适配器生成记忆候选。授权、敏感级别、冲突处理和版本化仍由 HAR 完成。
- **六类记忆**。以 HAR 的记忆类型加事实键前缀表达，不建六张表。
- **Memory Service**。查询必须声明用途；确认、拒绝和"不再记住"都调用 HAR 服务，决策证据是一次用户操作来源。
- **Goal Tracker**。状态机使用 HAR 的 LifePlan 服务。只有用户确认的事件才建立正式状态机，载荷由对应的 goal 记忆承载。
- **Profile**。纯函数投影，每次按当前有效记忆重算，带证据、置信度、用途和投影版本。

### Proactive Intelligence

- **引擎**。流程为候选生成、证据解析、按去重键合并、五阶段评估、投递。同一去重键只保留意图分最高的一条。
- **五阶段评估**。资格、意图、相关性、时机、效用，任一阶段失败都给出原因码。
- **评分进入核心排序**。评估得到的六个维度写入提案，HAR 排序读取这些维度；旧提案没有评分时沿用原先的中性档。
- **场景排序信号**。`PiScenarioSignals` 从端侧上下文为既有场景的候选推导相关性、紧迫度、时机贴合和服务价值：饭点内更贴合、出发越近越紧迫、取件提醒越新越紧迫、证据越多越可信。
- **主题冷却**。用户对某张卡片选择"不感兴趣"后，同一话题的其它卡片立即隐藏，并在 24 小时内不再投递；撤销后恢复。HAR 原有的同类抑制继续生效。
- **变化触发**。业务记录保存、修改或删除后，发布入口会通知推荐适配器立即重新决策，不必等界面刷新。
- **决策审计**。每次评估写入一条记录，只含策略、阶段、原因码、分值和证据数量，保存在 `dongni_pi_decisions`，每个用户保留最近 500 条。
- **shadow 模式**。领域策略默认只记录决策，不投递。
- **场景桥**。既有餐食、快递、行程场景不改动，经 `PiScenarioStrategy` 进入引擎。

### 领域注册表

每个领域适配器定义事件类型、payload 校验、记忆形成规则、Goal 指令、有效期和主动策略。新增领域时只新增一个适配器，并在 `PiDomainCatalog` 登记一次。

## 4. 与 HAR 的契约映射

| 公共契约 | HAR 1.0.2 落点 | 说明 |
|---|---|---|
| Source | `pi_sources` 加宿主导入台账 `dongni_pi_imports` | 来源类型映射到 HAR 的 `SourceType` |
| Evidence | `pi_memory_evidence`、来源状态 | 证据只引用来源，不复制原文 |
| LifeEvent | `pi_memory_events` | 事件 ID 为"来源 ID:领域事件类型"，完整事件类型可从 ID 还原 |
| MemoryRecord | `pi_memory_facts` | 敏感度与用途按领域注册策略推导，不另存元数据 |
| 六类记忆 | identity→Profile、preference→Preference、goal→Goal、pattern→BehaviorPattern、state 与 episodic→Fact 加事实键前缀 | |
| 形成方式 | 显式或用户确认→Confirmed，用户纠正→Explicit，推导→Inferred | |
| 形成门槛 | HAR 写入策略与待确认记忆 | 推导出的健康候选因敏感且未经确认而进入待确认 |
| Goal 状态机 | `LifePlanService` | 来源撤回时 HAR 自动移除只以它为证据的 Goal |
| 候选投递与反馈 | HAR 推荐运行时与 `dongni_pi_proposals`、`dongni_pi_cards` | |

## 5. 已接通的数据链路

```text
save_meal / 分享记餐 / 餐食编辑
  → HealthMealService 保存业务记录（餐食账本的唯一权威写入）
  → 通知 HealthMealRecordObserver（组合根登记 PiHealthRecordObserver）
  → PiDomainEventPublisher → Data Core（键 meal:<记录 ID>）
  → Memory Core 形成情景记忆
  → 删除餐食时撤回来源，关联记忆随之失效

save_trip / 分享行程
  → TripSignalWriter 保存行程信号
  → PiDomainEventPublisher → Data Core（键 trip:<行程 ID>）
  → Memory Core 形成 Goal 与 State 记忆，Goal Tracker 建立状态机
  → 被覆盖的旧行程：先迁移 Goal 状态，再撤回其来源

首页刷新，或业务记录发生变化
  → IntelligenceRecommendationAdapter 重放事件日志、推进 Goal 状态
  → ProactiveEngine：既有场景投递，领域策略在 shadow 模式下记录决策
```

未接通的来源（浏览、搜索、收藏等行为事件、对话中的饮食偏好、健康目标）已经在领域适配器中定义了事件类型和处理规则，但产品里还没有产生这些事件的入口。

### 推荐卡片的六个阶段

| 阶段 | 现在怎么做 | 位置 |
|---|---|---|
| 触发 | 首页刷新时按餐食、快递、行程触发，另有分享识别和定位探测。餐食或行程记录保存、修改、删除后会立即再触发一次。 | `RecommendationTriggerPolicy`、`PiDomainEventPublisher` |
| 候选 | 既有三个场景的规则候选，加上旅游、健康的四个领域策略（只记录不投递）。 | `PiScenarioStrategy`、`domains/` |
| 过滤 | 丢弃没有证据或已过期的候选；同一服务只保留一条；按领域开关和用途授权做资格检查；处于冷却期的话题直接抑制。HAR 继续负责证据有效性、同类抑制和重复判断。 | `ProactiveEngine`、`PiScoring` |
| 排序 | 场景候选按证据数、时机贴合、紧迫度和服务价值得到各自不同的得分，HAR 按得分排序后投递。 | `PiScenarioSignals`、`IntelligenceRecommendations` |
| 展示 | 首页只有一个"此刻推荐"区块：推荐卡片在上，原来"猜你喜欢"的三条建议在下；没有推荐卡片时直接显示这几条建议，区块不会消失。卡片显示标题、说明、原因，以及"依据：…"一行可读说明。桌面卡片只显示标题和说明，不带证据。 | `HomePage`、`IntelligenceRecommendationAdapter` |
| 反馈 | 有用、不感兴趣、已完成、撤销走原路径。不感兴趣触发话题冷却；已完成的同一张卡不再投递，可撤销。 | `IntelligenceRecommendations` |

阈值、免打扰时段、领域开关和个性化授权目前都是默认值：阈值不拦截，免打扰未启用，开关全部打开。

## 6. 扩展方式

**新增领域（以购物为例）**

1. 在 `domains/` 新增 `PiShoppingDomain`，实现 `PiDomainAdapter`。
2. 在 `PiDomainCatalog` 登记一次。
3. 业务写入路径通过 `PiDomainEventPublisher` 发布 `PiDomainBusinessRecord`。
4. 为新领域补充契约测试和删除、修正样例。

**让 shadow 策略上线**：把策略的 `mode` 改为 `live`，并确认候选的 `scenarioId`、`deliveryDomain` 与 `evidenceIds` 已正确设置。投递不需要其他改动。

**接入领域开关或个性化授权设置**：在组合根构造 `IntelligenceRecommendationAdapter` 时传入 `PiProactiveOptions.domainEnabled`，并替换 `purposeAllowed` 的默认实现。

## 7. 不变量的落实

| 架构文档 §11.3 | 落实位置 |
|---|---|
| 发生时间不得用采集时间代填 | 来源信封分别携带 `occurredAt` 与 `recordedAt` |
| 他人或未知主体的事件不形成本人事实 | `PiMemoryFormation` 按 `subjectRef` 登记事件，HAR 不为其生成记忆 |
| 单次浏览、搜索、收藏不形成稳定偏好或目标 | 这些事件类型不产生记忆候选；意图评分要求至少 3 条、2 类行为 |
| 推荐候选的证据必须属于当前用户且有效 | 候选证据由 HAR 资格检查校验，解析不到证据的候选直接丢弃 |
| 来源撤回后不得继续使用 | 撤回经 HAR 删除服务传播到记忆、Goal 与推荐 |

## 8. 验证

```powershell
node tools/run_contract_tests.mjs
node tools/check-intelligence-layers.mjs
node --experimental-transform-types --loader ./tools/personal-intelligence-loader.mjs --test tools/test_personal_intelligence.mjs
node --experimental-transform-types --loader ./tools/personal-intelligence-loader.mjs --test tools/test_personal_intelligence_loop.mjs
devecocli check arkts <改动的 .ets 文件>
devecocli build --modules entry
```

2026-12-10 结果：

| 检查 | 结果 |
|---|---|
| 契约测试 | 591/591，含新增的 `PI-LOOP-01` |
| 个人智能闭环分层门禁 | 0 违规 |
| 既有个人智能集成测试 | 21/21 |
| 新增闭环集成测试 | 17/17，覆盖餐食、行程、主体归属、事件重放、待确认与不再记住、Profile、意图评分、五阶段评估、引擎、场景排序信号、话题冷却和决策审计 |
| `test_health_meal_service.mjs` | 4/4 |
| ArkTS 静态检查 | 改动文件 0 错误 |
| 完整构建 | 成功，生成 signed HAP |

说明：

- `test_personal_intelligence.mjs` 在本次改动之前无法加载，原因是 HAR 网关经由推荐类型依赖到平台 API。解除该耦合后恢复通过。
- `test_health_entrypoints.mjs`、`test_health_meal_tools.mjs`、`test_meal_records.mjs` 在本次改动之前就有失败项，与闭环无关，本次未处理。
- 设备上的运行验证尚未执行。

## 9. 架构文档完成情况

对照架构文档第 13 节的实施路线逐项核对。"已完成"指有代码并通过自动化验证；"部分"指只完成了一部分；"未做"指没有开始。

### P0 契约与现状盘点

| 工作项 | 状态 | 说明 |
|---|---|---|
| HAR DTO 与能力映射 | 已完成 | 见第 4 节 |
| 各对象的权威写入口盘点 | 部分 | 餐食、行程、索引已明确；Agent 沙箱记忆没有写入盘点 |
| 公共逻辑 schema 与版本策略 | 已完成 | 信封带版本号，未知版本被拒绝 |
| 旅游与健康领域定义与事件样例 | 已完成 | 领域适配器与集成测试 |
| "禁止自动重建"的语义与界面入口 | 部分 | 语义已实现；界面入口未做 |

### P1 统一事件与记忆形成基础

| 工作项 | 状态 | 说明 |
|---|---|---|
| 观察映射携带类型化字段 | 部分 | 领域事件使用类型化信封；索引、对话、日历仍用旧格式 |
| `save_meal`、`save_trip` 发布规范事件 | 已完成 | 幂等，支持修改和删除撤回 |
| Memory Candidate 管线 | 已完成 | 六类记忆、三种形成方式、待确认与确认 |
| 最小 Memory Service 与界面 | 部分 | 服务层与"个人记忆"页面已覆盖查询、确认、忽略、不再记住、证据和用途展示；纠正和单条失效未做 |
| 业务事实与认知记忆的投影关系 | 已完成 | 业务记录是权威写入，Agent 沙箱记忆不导入 |
| 变更事件与可重试处理 | 已完成 | 事件日志重放；删除先阻断证据 |

P1 验收的三条都已通过自动化测试。

### P2 旅游与健康认知闭环

| 工作项 | 状态 | 说明 |
|---|---|---|
| 旅游领域 Registry | 部分 | 行程确认、变更、取消、Goal 状态机和时间推进已完成；行为事件没有采集入口 |
| 健康领域 Registry | 部分 | 餐食情景记忆、纠正、营养来源标记已完成；饮食偏好和健康目标的规则已定义，但没有产生这些事件的入口 |
| 行为推导的权重与门槛 | 部分 | 旅游意图的权重、窗口和最小样本已定义；健康饮食模式不会自动从餐食记忆聚合 |
| 偏好与目标的冲突处理 | 部分 | 合并与待确认由 HAR 完成；"明确表达优先于推断"只有策略函数，没有接入管线 |
| Profile Projector | 已完成 | |
| 更新、纠正、撤回、单项删除与依赖重算 | 部分 | 更新、撤回、"不再记住"已完成；纠正命令和派生记忆重算未做 |

P2 验收中，"单次浏览不生成 Goal"和"少于最小样本不生成 Pattern"已通过测试。以下三条未达成：用户确认意图后 Goal 进入规划中、多条餐食自动产生模式候选、纠正偏好后 Profile 反映新版本。

### P3 Proactive Intelligence 与体验投递

| 工作项 | 状态 | 说明 |
|---|---|---|
| 触发契约与四类策略 | 已完成 | 四类策略都已实现，处于只记录不投递的状态 |
| 五阶段评估与原因码 | 已完成 | 免打扰时段可以配置，尚未启用 |
| 幂等、去重、冷却、反馈、失效撤回、投递历史 | 部分 | 幂等、去重、话题冷却、失效撤回、投递历史已有；"稍后提醒"没有界面 |
| 复用 HAR 并接入真实评分 | 部分 | 评分通路和场景排序信号已接入；领域策略尚未投递 |
| 首页与桌面卡片使用同一状态 | 已完成 | 反馈提交时会重新校验 |
| shadow 运行并与人工标注对比 | 部分 | 决策审计已落库；标注评测集未建 |

### P4 扩展来源与自动化能力

未开始，包括 GUI 工作流运行时、Qwen 适配、更多领域和外部动作执行。架构文档说明这些不是首期闭环的前置条件。

### 其它章节中未完成的项

| 架构文档位置 | 内容 | 现状 |
|---|---|---|
| §8.5 | 关闭某领域主动服务、关闭个性化推荐、查看和删除记忆的管理入口 | "我的"页已有"个人记忆"入口，可查看、确认、忽略和删除记忆；关闭领域服务与个性化推荐仍没有界面 |
| §9.1 | 显式的来源登记与授权范围 | 来源按命名空间隐式登记，用途写在信封里 |
| §9.2 | `createCandidate`、`correct`、`rebuild` | 未做；当前两个领域的纠正通过修改业务记录完成 |
| §11.1 | 用户可配置的授权设置 | 用途已定义并在查询时生效，用户不能修改 |
| §12 | 评测指标与评测集 | 未做 |
| §14.3 | 12 个端到端验收场景 | 健康餐食、主体误判、证据删除、删除记忆抑制、低质量触发、频控和反馈这六个场景各覆盖了一部分；旅游潜在意图只在后台策略层验证，没有经过界面；其余未做 |

### 依赖外部条件的事项

| 事项 | 阻塞原因 |
|---|---|
| 单条记忆失效 | HAR 1.0.2 没有公开导出记忆删除执行器。现在靠撤回来源让派生记忆失效 |
| 意图确认后转为正式 Goal | 需要一个让用户确认候选意图的界面；现有"个人记忆"页只确认记忆候选，不处理意图候选 |
| 行为事件进入意图评分 | 需要分享解析或授权采集来产生浏览、搜索、收藏事件 |
| 设备验证 | 尚未在设备上运行验证 |
