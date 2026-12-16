# 国内旅行助手 V1 实施计划

> **For agentic workers:** Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**目标** 用户能在混聊数月后找回同一次国内旅行，获得按景点排布、能赶上返程的日程，并在变化发生时只调整受影响的安排。

**架构** 沿用 PlanningBrief、TravelTask、TripPlan 和现有账号存储。旅行档案连接这些对象，服务统一校验目标和版本。模型负责提取需求与推荐，地图提供事实，端侧负责排程、冲突检查和提交。

**技术栈** HarmonyOS、ArkTS、TypeScript、现有高德适配器、Node 测试加载器。

**依据** [原设计](../specs/2026-12-14-travel-planning-design.md) 和 [在途重构](../../../openspec/changes/refactor-travel-planning-lifecycle/tasks.md)。本文细化原设计第 2 节的歧义处理。旧清单勾选与进展说明有出入，按代码和复测结果判断完成度。

## 全局约束

- 仅国内游。一个景点的一次访问占一个连续时段，保留整体预计停留时长和用户指定时长。景区内路线、项目、场馆顺序和分项时长不进入模型输出、数据结构或界面。交通、用餐、休息、住宿接驳单独占时。
- 筹备期可跨月，单次行程沿用 1 至 30 天。日期未定可保存意向，正式排程沿用城市、日期、分段和来返时间检查。缺项一次只追问一项。
- 只记录用户告知的预订、同行需求和待办。首版不接自动购票、订单抓取、持续定位、跨领域事项平台或境外数据源。
- 账号隔离。对话、首页和详情共用应用服务。任务取消、行程取消、删除记录分别处理。保留旧版数据可读性。未知的开放时间、票务、路程、天气或费用必须标注，不能伪造确定性。

## 交付顺序

| 里程碑 | 任务 | 用户可以验收的结果 |
|---|---|---|
| A 可靠续接 | 1、2 | 同聊多趟、同城多趟、跨月重启都能选对，选不准不写入 |
| B 可执行攻略 | 3、4、5 | 有推荐依据，能看懂每段路、当天强度、最晚离开时间和待核实项 |
| C 行前与行中 | 6、7 | 天气变化有提示，迟到后可预览局部调整并撤回 |
| 发布 | 8 | 自动化、设备、真实地图三个层次均有验收记录 |

按 1→2、3→4→5 两条顺序推进，6 依赖 2 和 5，7 依赖 2、4、5，最后联调。下文源文件相对 `entry/src/main/ets/`，测试路径相对仓库根。每项先增加失败断言，用对应命令确认失败原因，完成后重跑至通过，按任务单独提交。示例为拟新增的接口或断言，夹具使用固定时间和模拟地图。

```powershell
# P 排程
node --loader ./tools/personal-intelligence-loader.mjs tools/test_travel_planning.mjs
# S 服务
node --loader ./tools/personal-intelligence-loader.mjs tools/test_travel_planning_service.mjs
```

### 1. 先修复目标误选

修改 `domain/travel/TravelTargeting.ts`、`domain/travel/TravelPlanningService.ts`、`agents/travel/TravelTools.ets`、`agents/travel/TravelAgentModule.ets`。测试 S。

- [ ] 把已复现的成都、杭州例子写入服务测试。再覆盖失效 ID 加改标题、明确城市无匹配、同城两份、旧版本按钮。记录前后两份攻略、绑定和任务数，要求歧义或失效时均不变。

```ts
const result = resolveTravelTarget({sessionId:'s',now:'2026-12-15',want:'plan',
  referenced:true,mention:'成都'}, ['成都','杭州'].map((city,i) => ({
    kind:'plan',id:city,planId:city,briefId:'b'+i,taskId:'',title:city,cities:[city],
    startDate:'2027-02-01',endDate:'2027-02-03',status:'confirmed',
    updatedAt:'2026-12-10',sessionId:i===1?'s':'other'})))
assert.equal(result.kind,'found')
assert.equal(result.target.planId,'成都')
```

- [ ] 为修改工具补齐 referenced、mention、日期等线索，透传至服务。用户明示条件先过滤，若与卡片或 ID 冲突则澄清。明确条件检索全部未删除记录，30 天只用于无明确条件的近期建议。仅在连续讨论且对象唯一时沿用绑定。
- [ ] 修改 revise 的空结果分支，定位失败直接返回，禁止回退。核查 update、publish、cancel、retry 的同类路径。多份候选以城市、日期、同行人和状态展示，点击后重新检验账号和版本。显式新建始终独立。
- [ ] 跑 S。确认「之前那份」有两份候选时零写入，选择成都后只改变成都。单独提交定位修复。

### 2. 跨月保存与恢复旅行

新增 `domain/travel/TravelTrip.ts`，修改 `adapters/agent/TravelPlanStoreAdapter.ets`、`domain/travel/TravelPlanningService.ts`、`domain/travel/TravelJourneyView.ts`、`pages/home/HomeTravelSection.ets` 和任务 1 的工具。测试 S。

- [ ] 固定时钟前进 90 天并重建服务。创建两趟成都游，中间插入工作话题，断言按「带父母那次」唯一找回，未选择前不改变当前对象。切换账号后候选为空。
- [ ] 按账号持久化以下最小索引。新需求沿用稳定 briefId 作为 tripId，旧攻略缺少 brief 时使用带 plan 前缀的稳定键，补建需求时保留原键。重复迁移按已有映射去重，禁止按城市合并。

```ts
interface TravelTrip {
  tripId:string
  briefId?:string
  planId?:string
  companions:string[]
  decisions:string[]
  pending:string[]
  updatedAt:string
}
```

- [ ] 由关联对象推导筹备、规划中、已确认、行中、结束、取消。绑定只表达当前焦点。混聊后模糊修改有多个合理对象必须选择。待选列表绑定原请求和候选版本，插入其他问题后孤立的「第二个」需重新核实。
- [ ] 首页按旅行聚合需求、任务与攻略，展示已定事项、下一件待办和继续入口。取消保留历史并停止提醒，删除清除索引及绑定。跑 S，检查重启不复活、失败任务可清理、查看不重复提交。单独提交档案和续接。

### 3. 按目的地和偏好选择景点

修改 `domain/travel/TravelPlaceFacts.ts`、`domain/travel/TravelPlanningPipeline.ts`、`adapters/model/CloudTravelGuideAdapter.ets`、`tools/fixtures/travel-planning-fixtures.mjs`。测试 P。

- [ ] 用同名异地、同一景点多来源、山区景点、县域少数据和带父母少走路五组输入验证。多来源指向同一 POI 且无明确复访时，断言 `assert.equal(visits.length, 1)`。用户指定 180 分钟时，断言 `assert.equal(visits[0].dwellMinutes, 180)`。
- [ ] 先按城市、区域、季节、同行需求和兴趣提出候选，再按地图城市和 POI 核验。沿用两阶段归并，入口和内部设施只作接驳参考。预约要求、开放时段、室内外属性和整体时长保留来源，冲突时优先保护用户明确约束。
- [ ] 预约状态区分未知、需预约、用户已确认、已知不可用。可选不可用点剔除，必去点不可用列出冲突。搜索不足时扩大同城分类检索，仍不足保留空档并解释。跑 P，检查推荐理由与偏好一致，单独提交候选改进。

### 4. 让每日路线走得通

修改 `domain/travel/TripScheduler.ts`、`domain/travel/TravelPlanningPipeline.ts`、`domain/travel/PlanningBrief.ts`、`adapters/platform/AmapTravelMapAdapter.ets`、`agents/travel/TravelTools.ets`。测试 P。

- [ ] 构造同样三个景点、两条可行线路，计入酒店和午餐后分别需 70、145 分钟。其余条件相同时断言 `assert.equal(totalRouteMinutes, 70)`。再让近路穿过闭馆时段，要求换路线或报告冲突。
- [ ] 先固定车次、预约、用户锁定项和用餐窗口，按区域组合其余景点。对可行解比较往返耗时、折返、换乘和连续活动负担。用户可指定每日景点间步行上限和休息时段，数据不全时提示无法核实。景区内部步行不计入已知总量。
- [ ] 餐厅选定后重查前后路段，超时先换餐厅再移除可选点。公交末班、山路和自驾停车信息未知时标注风险。跨城车次待定不能把暂估时间显示为已确认。校验费用区分已知、估算和未知。
- [ ] 跑 P，要求零重叠、零已知闭馆违规、锁定项不丢、必去放不下给出原因。复测公交与地铁备选线路保存后仍可见，单独提交排程改进。

### 5. 计算首末日和行李接驳

修改 `domain/travel/TravelPlanningPolicy.ts`、`domain/travel/TravelPlanningPipeline.ts`、`domain/travel/TravelJourneyView.ts`、`domain/travel/TravelText.ts`、`pages/travel/TravelPlanPage.ets`。测试 P、S。

- [ ] 夹具设定 16 点航班、候机 120 分钟、酒店至机场 60 分钟、取行李 20 分钟、景点至酒店 30 分钟。断言末个景点最晚 12:10 结束，酒店最晚 13:00 离开。另测无需回酒店、23:30 抵达、当日往返及接驳地址缺失。
- [ ] 复用火车 45 分钟、飞机 120 分钟默认值，允许用户指定更长缓冲。接驳和行李只计一次，按明确的寄取路径计算。缺站点时给出待确认项，禁止输出精确的安全出发承诺。

```ts
function latestVisitEnd(departure:number, buffer:number, legs:number[], pickup:number):number {
  return departure - buffer - legs.reduce((a,b) => a+b, 0) - pickup
}
assert.equal(latestVisitEnd(960,120,[30,60],20),730)
```

- [ ] 使用跨日时间处理深夜到达，提示核对末班车和入住，避免次日过早出发。无可用时段时展示纯交通日。聊天和详情共用时间推算。跑 P、S，单独提交接驳逻辑。

### 6. 行前天气与提醒

新增 `domain/travel/TravelWeatherReview.ts`，修改 `domain/travel/TravelPlanningPipeline.ts`、`adapters/home/TravelJourneyAdapter.ets`、`recommend/trip/TripScenario.ets`。测试 P、S。

- [ ] 模拟提前两个月无预报，临行前出现降雨，再刷新两次。断言同一风险只提醒一次，已确认攻略 revision 不变。换城市、预报过期、网络超时、取消行程分别测试。
- [ ] 按城市和当地日期存储预报、获取时间和来源。打开行程、回到前台和已有行前触发时检查未来三天，建议缓存 6 小时，手动刷新可跳过缓存。无有效预报时显示待更新，保留原日程。首版不保证应用退出后准点唤醒。
- [ ] 用 `[tripId, city, date, risk, affectedStepId].join('|')` 去重，风险解除时清理。标出受影响的户外景点和室内备选，无可行替代时说明原因。取消或删除后停止触发。跑 P、S，单独提交天气复核。

### 7. 行中调整与回退

修改 `domain/travel/TripPlan.ts`、`domain/travel/TravelPlanningService.ts`、`domain/travel/TravelPlanningPipeline.ts`、`adapters/agent/TravelPlanStoreAdapter.ets`、`agents/travel/TravelTools.ets`、`pages/travel/TravelPlanPage.ets`。测试 P、S。

- [ ] 固定第三天 11:00，第一站已完成，第二站跳过，15:00 有已预约景点。模拟「今天累了，下午少去一个」，验证前两天、已完成记录、预约和第四天保持不变。加入两台入口同时确认旧草稿的版本冲突用例。
- [ ] 以用户报告的时间和地点作为重排起点。缺位置且影响赶车时追问。冻结已完成、已跳过、已锁定和返程节点。只重算受影响日期及相邻接驳，合并后复核整趟。冲突无解时给出取舍选项。
- [ ] 展示变动前后时间、删减原因和新增路程。用户确认前只保存草稿。按 `draft.baseRevision === current.revision` 校验，发布时保留上一版快照。撤回生成新修订并复核最新执行状态，避免恢复过期安排。跑 P、S，单独提交局部调整。

### 8. 发布验收

新增 `docs/superpowers/plans/domestic-travel-v1-acceptance.md` 记录构建号、设备、模拟时间、样例输入、期望与实测、失败证据。实施阶段逐项填写。

- [ ] 跑 P、S，记录新增和原有用例通过数。重测取消晚回调、重启恢复、旧天气失败记录删除、查看进度零新任务。完成 HarmonyOS 签名构建并在真机验证。
- [ ] 真机在主聊天创建成都和杭州两趟，穿插工作对话，回旅游助手修改成都，从首页检查杭州未变化。复测同城不同日期、过期卡片、选择后重启。
- [ ] 实查北京预约景点、重庆公共交通、黄山单景点、川渝跨城、县域稀疏数据、三亚雨天六组。每组记录地图原始耗时及展示差异。对不可验证的末班、票务和开放信息检查用户提示。
- [ ] 通过条件为零误写、零丢失锁定项、零已知时间冲突、零未经确认覆盖，所有未知关键事实有提示。任一失败先修复并复测对应场景。提交验收记录。
