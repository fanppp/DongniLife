## Why

旅行规划以聊天回复呈现一次性状态。后台任务进入失败、待补充或成功之后，旧卡仍可能显示「正在规划」。必去地点从需求输入到排程校验使用不同标识，重复输入、真实复访和调度错误可能产生相似的用户提示。

## What Changes

- 确认需求时持久化任务和输入快照，立即返回任务 ID，后台执行并持续写入状态。
- 首页、主聊天和旅行 Agent 通过同一个任务编号查看实时进度，使用结构化操作确认、取消、补充及重试。
- 分离景点身份与访问实例，合并重复约束，保留真实预约和明确复访，使用完整行程校验结果。
- 以空必去列表作为正常规划输入。按旅行侧重点主动发现景点和餐饮，候选不足时补查，餐厅查询失败时保留可用路线。
- 兼容旧卡和旧任务，加入运行轨迹与故障回归场景。

## Capabilities

### New Capabilities

- `travel-planning-lifecycle` 持久任务、进度读取与动作语义。
- `travel-visit-integrity` 必去地点归一化、访问实例排程与诊断。
- `travel-autonomous-planning` 景点发现、逐日路线和餐饮补全。

## Impact

涉及 TravelPlanningService、TravelTask、TravelPlanStoreAdapter、任务执行适配器、旅行卡和首页入口，以及 PlanningBrief、TravelPlanningPipeline、TripScheduler。方案沿用端内运行和现有 TaskManager。
