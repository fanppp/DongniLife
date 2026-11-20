# P3 行程位置推荐（trip 场景）设计稿 v0.4

> 状态：设计稿（未实现）。codex 审核「可以开工」后才编码。
> 母设计 `docs/RecommendationDesign.md` §7.3 的详设展开；系统现状见 `docs/SYSTEM_STATUS.md`。
> 本文所有「现状」断言均已 grep 源码核实（2026-11-18，commit f060c66）。

## 修订对照表（v0.3 → v0.4，回应 codex 第 3 轮 4 条清单）

| # | 上轮意见 | 本版落实 |
|---|---|---|
| 1（阻断） | 目的地变更生成新 id 信号，旧信号 arrived=true+pois 仍在，分支B 反复补发旧城市 R2（stale） | §9：save_trip 落新信号**前**先 `consumeOverlapping(newStart, newEnd)`——删除 trip.json 中日期区间与新区间重叠的其它 id 旧信号（RecSignals 新方法，纯 fs 无网络）；「同区间改目的地」= 旧信号被删+新信号落盘，语义即覆盖 |
| 2 | 评测补「改目的地」用例 | §10 新增 supersede-stale：旧信号 arrived=true+pois → save_trip 新目的地（区间重叠）→ 断言旧信号被删、分支B 不再补发旧城市、新信号正常走分支A |
| 3 | 分支B 终止条件补全 | §7.4：分支B 终止 = 信号不存在（R2 completed consume / save_trip 覆盖删除 / TTL 过期清理，三者都走同一「信号没了就不补发」判定）——分支B 的前提本来就是「读到该信号」，信号删除即天然终止，无额外状态 |
| 4 | arrived=true 但 arrivedCity 空的防线 | §7.4：分支B 条件收紧为 `arrived==true && arrivedCity 非空 && arrivedPois 非空`；不满足 → 不补发不构造 R2（历史/异常信号静默跳过+warn）；R2 规则同步要求 payload.arrivedCity 非空 |

## 修订对照表（v0.2 → v0.3，回应 codex 第 2 轮 4 条清单）

| # | 上轮意见 | 本版落实 |
|---|---|---|
| 1（阻断） | 崩溃补发不成立：arrived=true 后 payload 未持久化，恢复时拿不到 arrivedCity/pois；放宽反查又会每次重复调高德 | §5.1/§7.4 重设计：**到达结果整体持久化进信号**（`arrivedCity?`+`arrivedPois?` 字段）；probe step4 双分支——arrived==false 才 searchAround 并一次 add 落盘全部到达字段；arrived==true 直接用信号内持久化字段构造 payload 补发触发（**零网络**，RecService contextHash 幂等 reused 兜底重复补发）；R2 completed → consume 删信号 → 补发自然终止 |
| 2 | 关开关与进行中 probe 的交叉写回 | §6：RecLocationService 增静态 `generation` 计数；clearCache/关开关 bump generation；probe 每个写回点（缓存/基线/lastSuccessProbeAt）先校验 generation 未变，变了丢弃写回 |
| 3 | arrived 合并下沉 RecSignals.add | §5.2：add 内做存储层不变量合并——`arrived = 旧true||新true`；`arrivedCity/arrivedPois` 新值非空取新、否则保留旧；save_trip 侧**删除**读旧值逻辑（无竞态）；评测直接覆盖 add 合并行为 |
| 4 | §9 内部 new DataManagerStorage 标注临时 | §9：已标注「临时兼容方案」（DataManagerStorage 无状态、filesDir 由 env 传入，与宿主同一目录口径）；依赖注入化记入 §12 遗留 |

## 修订对照表（v0.1 → v0.2，回应 codex 第 1 轮 10 条清单）

| # | 上轮意见 | 本版落实 |
|---|---|---|
| 1 | 三类触发并发/乱序幂等 | §7.4 重写：单入口串行探测链（await 顺序执行）；到达标记持久化在信号 `arrived` 字段（条件更新，失败不标记自然重试）；R3 只由「持久化基线且新鲜」的迁移触发 |
| 2 | Q1 不借 order 存 arrived | §5.1：RecSignal 增可选 `arrived?: boolean`（默认 false），order 不再复用 |
| 3 | Q2 重启丢基线漏触发不可接受 | §6：lastLabel+updatedAt+schemaVersion 持久化 `recommend/location-state.json`；基线 24h 内才产迁移，过旧只重建基线 |
| 4 | Q3 城市名全等不够 | §7.3：canonical 归一化（normalizeCityName 规则表）+ 归一化后全等；明确不做包含匹配；别名不匹配→R2 不出（宁缺毋滥），§10 评测覆盖归一化规则表 |
| 5 | Q4 降级要用户可见文案 | §8：位置开关下加固定说明文案（精确不可用→围栏失效、城市级仍可用），不暴露坐标 |
| 6 | Q5 节流改明确产品边界 | §4-D2/§13：写死「到达感知非实时，最大延迟=用户下次打开首页的间隔+节流窗」；节流计时用 lastSuccessProbeAt，失败不阻塞下次重试 |
| 7 | RecSignals 兼容细节 | §5.2：fileName 只接受两个模块级常量（非自由路径）；ttlDays 校验收敛 [1,60]、非法回落默认 3；TTL 语义统一 = detectedAt + ttlDays×24h；trip 信号 ttlDays 由 save_trip 按 endDate+1 天折算后写入（文档与实现同一口径）；express 零变化 |
| 8 | AgentAdapterToolEnv.filesDir 完整迁移 | §9：接口 + Runner 构造（env.filesDir = 宿主 filesDir，非 sandbox.root，理由：信号文件在沙箱外）+ travel/health createTools 签名 + 全部评测构造点，清单列出 |
| 9 | ArkTS 验收条件写死 | 新增 §11.5 实施注意清单（命名 interface/逐字段类型检查/闭包收窄/保留字/默认参数与 ?? 以 DevEco 编译为准） |
| 10 | 隐私不能只靠 llmPrompt null | §5.3/§10：事实核查——现有 RecService.runPipeline **根本不调用 llmPrompt**（llmUsed 恒 false，P1 起 LLM 生成未启用），trip 无新增外发路径；评测加硬断言：SafeContext JSON 不含 destination/arrivedCity/pois 原文（recSafeContextLeaks）+ trip 场景 llmPrompt() 必须返回 null（防未来启用 LLM 生成时误接）；审计侧 title/desc 已有 summarizeText 20/60 字截断（现成），无界写入不存在 |

## 1. 白话背景

用户和旅游助手聊完，定下来「周五去杭州玩两天」。App 应该记住这件事，然后在三个时刻帮上忙：

1. **出发前**（周四晚/周五早）：提醒「明天去杭州，车票证件充电器别忘」；
2. **到了杭州**：给一条在途建议，附近有什么值得去的（用高德周边搜索拿真实 POI 名）；
3. **回到家**：如果明天还有行程，提醒收拾行李；行程结束就不打扰。

要做到这些，App 需要知道用户现在在哪。这就是 P3 的两块地基：

- **定位能力**：申请系统定位权限，拿到当前经纬度，端侧算出「在家/在公司/离家3km」这种
  语义标签（围栏数学 P1 已写好，见 `recommend/LocationLabel.ets` 的 `recFenceLabel`，恒未被调用）；
- **行程数据**：旅游子 Agent 现在只会把行程记成自由文本 memory（`save_memory`），
  机器读不出「目的地+日期」。要给旅游子 Agent 加一个 `save_trip` 工具，把行程落成
  **结构化信号**（和 P2 快递信号同一套 `RecSignals` 存储），推荐管线才有数据源（= 待办 T10）。

然后 trip 成为推荐管线的第三个场景（`RecScenario` 实现），meal/express 框架零改动——
这正是 P2 已验证过的扩展方式。

## 2. 现状核实（全部 grep 过源码）

| 事实 | 出处 |
|---|---|
| `RecSignal{id,kind,place,order,time,detectedAt}`，kind 目前只有 'express' | `recommend/RecTypes.ets:32-39` |
| `RecSignals` 硬编码文件 `recommend/signals/express.json` + 常量 TTL 3 天（判定 = nowMs - detectedAt > TTL） | `recommend/RecSignals.ets:9-10,41` |
| 围栏数学已写好未接线：`recHaversineMeters`/`recFenceLabel`（半径 300m，返回 在家/在公司/离家Xkm，绝不返回坐标）；Index 接的是占位 `recLocationLabelP1()` 恒 '' | `recommend/LocationLabel.ets:15-53`、`pages/Index.ets:188,1827` |
| 家/工作地已带高德坐标：`UserProfileValue{text,latitude,longitude}`，`userProfileValueHasCoordinate` 现成 | `utils/UserProfileStore.ets:9-13,54-56` |
| 高德 regeocode（含 city）**已有实现**：`GalleryReverseGeocoder.reverse` = WGS84→高德坐标 convert + `geocode/regeo` extensions=all，返回记录含城市 | `utils/gallery/GalleryReverseGeocoder.ets:13-26` |
| 高德 place/text 已有；**place/around 没有** | `utils/AmapPoiSearch.ets:5` |
| 高德 key 配置链路现成：设置页「高德 Web 服务 Key」→ `configuredEndpointSecretOrDefault(galleryAmapWebKey, DEFAULT_GALLERY_AMAP_WEB_KEY)` | `pages/settings/SettingsCenterPage.ets:903`、`UserProfilePage.ets:121` |
| SDK：`geoLocationManager.getCurrentLocation(request?)` 单次定位，`@permission ohos.permission.APPROXIMATELY_LOCATION`（user_grant）；精确 `LOCATION`（user_grant + system_basic，普通签名要 ACL，DevEco 自动签名的 debug profile 会按 module.json5 声明自动生成 ACL 列表）；`isLocationEnabled()` 查系统定位开关 | `@ohos.geoLocationManager.d.ts:429-503`（本机 SDK 已核） |
| 权限申请范式现成：`abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, permissions)`（日历/麦克风/MEDIA_LOCATION 三处已用） | `utils/calendar/CalendarMemoryService.ets:70-75` 等 |
| 触发范式现成：P2 = 数据落盘 → AppStorage 信箱 → Index `triggerExpressRecommendation()` 构造 RecTrigger → `recService.onTrigger` | `pages/Index.ets:2650-2664` |
| `RecScenario.ruleCandidates(ctx)` 是**同步**方法；`assemble` 异步但 `RecScenarioDeps` 全是同步回调 → 场景内不能发网络请求 | `recommend/RecTypes.ets:238-253` |
| **RecService.runPipeline 不调用 llmPrompt**（llmUsed 恒 false；LLM 文案生成 P1 起就未启用，接口留位） | `recommend/RecService.ets:127-204` |
| travel 子 Agent `createTools` 返回 `[]`；`AgentAdapterToolEnv` 现无 filesDir 字段，但 `AgentRuntimeTarget.run(agentId,...,filesDir)` 入参有宿主 filesDir，且 `options.filesDir = sandbox.root`（两者不同值） | `agents/travel/TravelAgentSpec.ets:27`、`agents/AgentRuntimeTarget.ets:78-114`、`services/agent/AgentTypes.ets:52-57` |
| 分享洞察已有 `structured.travel` 自由文本字段，但无日期解析 | `utils/ShareMemoryWriter.ets:78` |
| 首页可见时已有节流入口 `refreshMomentRecommendations()`（onPageShow + 切 Home tab） | `pages/Index.ets:2712,2927` |
| 采集设置页现成（各项独立开关），PRD 要求位置采集可独立关闭 | `pages/settings/SettingsCenterPage.ets`（CollectionForm* 控件族） |

## 3. 范围

**本轮做（P3 = T4 + T10）：**

1. C5：LOCATION 权限声明 + 申请流程 + 采集设置「位置服务」独立开关（默认关）+ 降级说明文案；
2. `RecLocationService`（新）：单次定位 → 端侧围栏标签（接活 `recFenceLabel`）→ 城市反查
   （复用 GalleryReverseGeocoder）→ 围栏迁移检测（**基线持久化**，见 §6）；
3. C6：`AmapPoiSearch.searchAround`（place/around，目的地城市在途 POI 用）；
4. T10：travel 子 Agent `save_trip` 工具 → 行程落结构化 trip 信号（RecSignals 泛化）；
5. `TripScenario`（recommend/trip/，第三个场景）：trip_planned / location_fence 两类触发，
   端侧模板候选（行前提醒 / 在途推荐 / 到家联动）；
6. Index 接线：deps.locationLabel 换真实缓存标签；首页可见时串行探测链 + 触发；
7. TripEvalCases：node adapter 评测（§10 矩阵）。

**本轮不做（诚实声明，防范围蔓延）：**

- 持续后台定位 / `on('locationChange')` 订阅（功耗与权限复杂度高；只在首页可见时单次定位）；
- 分享截图 `structured.travel` → trip 信号（自由文本日期解析不可靠）；
- 行前天气提醒（无天气数据源）；
- meal/express 场景对 locationLabel 的规则增强（标签自然流入 ctx，规则不改）；
- 桌面卡片呈现（P4）。

**产品边界（用户预期，写死）**：到达感知**非实时**。定位只在 App 首页可见时发生，
「到达目的地城市」的最大感知延迟 = 用户到达后下次打开 App 首页的间隔 + 10 分钟节流窗。
无后台定位能力（三方 App 持续定位权限不在本轮申请范围），不承诺即时到达提醒。

## 4. 数据流（一图流）

```
travel 子 Agent 对话 ──save_trip 工具──▶ consumeOverlapping(删区间重叠旧信号)
                                       ──▶ RecSignals(trip.json, arrived=false)
                                            │ AppStorage 信箱（P2 同款）
                                            ▼
首页可见 ──▶ recTripProbeChain()（单入口，await 串行，§7.4）
   │ step1 信箱有新信号? → onTrigger(trip_planned) → R1 行前提醒
   │ step2 RecLocationService.probe():
   │   ①节流(距上次成功<10min→缓存) ②开关/系统定位检查 ③权限检查(不弹窗)
   │   ④getCurrentLocation(单次,超时8s) ⑤recFenceLabel(家/公司坐标来自 UserProfileStore)
   │   ⑥迁移检测(vs 持久化基线,§6) ⑦条件城市反查(有活跃信号且不在家/公司)
   │ step3 迁移事件? → onTrigger(location_fence, payload{fenceLabel}) → R3 到家联动
   │ step4 到达处理(双分支,§7.4): arrived!=true 且 canonical城市==目的地
   │   → searchAround(top3) → 一次 add 落盘{arrived,arrivedCity,arrivedPois}
   │   → onTrigger(location_fence, payload{fenceLabel,arrivedCity,pois}) → R2 在途推荐
   │   arrived==true 且 arrivedPois 非空 → 零网络用持久化字段补发同款触发(崩溃恢复)
   ▼
RecService.onTrigger（幂等/串行/脱敏/审计——核心管线零改动）
   ▼
TripScenario: match → assemble(读 trip 信号+payload 解析+locationLabel)
   → ruleCandidates(端侧模板,同步纯函数) → 池 → 首页「此刻推荐」
```

**关键决策 D1（网络调用的位置）**：`ruleCandidates` 同步、`deps` 全同步，所以 regeocode/around
两个网络调用放在 **probe 链**（Index 侧异步编排层），产物经 `trigger.payload`（命名 interface
`TripFencePayload`）传入场景。场景本身零网络、纯函数可评测。

**关键决策 D2（定位节流）**：不做后台订阅。probe 仅在首页可见时执行；节流键 =
`lastSuccessProbeAt`（**成功**定位的时间，进程内）；距上次成功 <10 分钟直接用缓存标签。
失败（超时/无权限/开关关）**不更新** lastSuccessProbeAt，下次首页可见即重试，无退避惩罚。
App 重启后进程内节流清零，但迁移基线是持久化的（§6），不会产生假迁移。

**关键决策 D3（精确 vs 模糊定位）**：申请 `APPROXIMATELY_LOCATION` + `LOCATION` 两个
（module.json5 声明，DevEco 自动签名生成 ACL）。运行时只调 `getCurrentLocation`：
用户给精确就用精确；只给模糊（城市级）→ 300m 围栏判不出在家/在公司，`recFenceLabel`
只会给「离家Xkm」或空——接受降级，不加补偿逻辑；设置页有用户可见说明文案（§8）。
城市级到达判断模糊定位够用。

## 5. 类型与存储变更

### 5.1 RecTypes.ets（增量，全部向后兼容）

```ts
// 触发 kind 新增（常量）
export const REC_TRIGGER_TRIP_PLANNED: string = 'trip_planned';
export const REC_TRIGGER_LOCATION_FENCE: string = 'location_fence';

export interface RecSignal {
  id: string;
  kind: string;       // 'express' | 'trip'
  place: string;      // express:驿站 / trip:目的地城市名（canonical，§7.3）
  order: string;      // express:取件码 / trip:''（不用，语义不复用）
  time: string;       // express:截图时间提示 / trip:'2026-11-20~2026-11-22'（start~end ISO 日期）
  detectedAt: string;
  ttlDays?: number;   // 新增可选；缺省/非法 → 3（express 行为零变化）。TTL 语义统一：
                      //   detectedAt + ttlDays×24h（与现有 load() 判定同一公式，只是天数可变）
  arrived?: boolean;  // 新增可选；trip 专用到达标记，缺省 false（旧信号/express 天然 false）
  arrivedCity?: string; // 新增可选；到达时 canonical 反查城市（持久化，崩溃恢复零网络，§7.4）
  arrivedPois?: string[]; // 新增可选；到达时 searchAround top3 名称（同上；端侧原文只进模板）
}
```

- trip 信号 `id` = `'trip-' + startDate.replace(/-/g,'') + '-' + sha256(destination+'|'+start+'|'+end).slice(0,8)`：
  同行程重复保存 → 同 id → `RecSignals.add` 现成「同 id 更新」语义幂等覆盖。
  **到达状态合并是存储层不变量，下沉在 `RecSignals.add` 内**（§5.2，回应上轮清单#3）：
  save_trip 写新信号一律 arrived=false/无到达字段，add 合并旧值——save_trip 侧不读旧值，无竞态。
- `ttlDays` 写入侧：save_trip 按 `ceil((endDate+1天 - detectedAt)/86400000)` 折算，
  clamp 到 [1,60]；读取侧（RecSignals.load）再 clamp 一次（非法值回落 3），双保险。
- `time` 字段复用承载日期区间是刻意选择：不加新字段，序列化零改动；trip 场景自己解析
  `'a~b'`（解析失败该信号丢弃并 warn，不炸整次触发——沿用 meal 对 memory 的容错纪律）。

### 5.2 RecSignals.ets（三处小改）

```ts
// 受控文件名：模块级常量二选一，不接受自由路径（防路径注入/误写）
export const REC_SIGNALS_FILE_EXPRESS: string = 'recommend/signals/express.json'; // 默认，现值不变
export const REC_SIGNALS_FILE_TRIP: string = 'recommend/signals/trip.json';

constructor(filesDir, storage, fileName: string = REC_SIGNALS_FILE_EXPRESS)
// 实现内校验：fileName 必须 === 两常量之一，否则 throw（编程错误早暴露）

// load(): 每条信号 ttl = (typeof signal.ttlDays === 'number' && signal.ttlDays >= 1
//         && signal.ttlDays <= 60) ? signal.ttlDays : SIGNAL_TTL_DAYS
//         过期判定公式不变：nowMs - detectedAt > ttl×24h

// add(): 同 id 更新分支内做到达状态不变量合并（存储层职责，回应第2轮清单#3）：
//   merged.arrived     = old.arrived === true || incoming.arrived === true
//   merged.arrivedCity = incoming.arrivedCity 非空 ? incoming : old.arrivedCity
//   merged.arrivedPois = incoming.arrivedPois 非空数组 ? incoming : old.arrivedPois
//   （其余字段 place/order/time/detectedAt/ttlDays 取 incoming——重存行程以新为准）
//   express 信号这些字段恒 undefined/false，合并逻辑对其行为零影响。

// consumeOverlapping(startDate, endDate, exceptId): 新增（回应第3轮清单#1）
//   删除本文件内 time 区间与 [startDate,endDate] 重叠、且 id != exceptId
//   的所有信号（区间解析失败的信号不动）。save_trip 专用；trip.json 之外不调用。
```

express 现有调用点（ShareMemoryWriter/ExpressScenario/Index/评测）零改动（默认参数）。

### 5.3 TripFencePayload（新，recommend/trip/TripScenario.ets 内）

```ts
export interface TripFencePayload {
  fenceLabel: string;      // '在家'|'在公司'|'离家3km'|''（语义标签，无坐标）
  fenceChanged: boolean;   // 本次是否迁移事件（R3 只对 true 生效）
  arrivedCity: string;     // canonical 归一化后的当前城市（''=未反查/失败）
  pois: string[];          // 到达时 place/around top3 名称（端侧原文，只进模板不外发）
}
```

trigger.payload = `JSON.stringify(TripFencePayload)`；trip_planned 触发 payload=''。
解析：`JSON.parse` 后**逐字段类型检查**落命名 interface（ArkTS 纪律，§11.5），
任何字段缺失/类型错 → 整个 payload 按空值处理（fenceChanged=false, arrivedCity='', pois=[]）。

**payload 隐私边界（v0.2 加硬）**：
- 事实：现有 RecService.runPipeline 不调用 llmPrompt、不做任何外发（llmUsed 恒 false）；
  trip 场景 `llmPrompt()` 返回 null 且评测断言之——未来若启用 LLM 生成，trip 场景不会
  静默接入（返回 null = 走模板），接入必须改场景代码 + 过脱敏评测。
- arrivedCity/pois/destination 只出现在：候选 title/desc（端侧展示+落池，summarizeText
  20/60 字截断现成）、审计 RecAuditItem.title（同一截断值）。**不进 SafeContext**
  （recToSafeContext 只读 meals/profileLines/eatEvents/locationLabel/evidenceRefs，
  signals 本来就不进——已核 RecSafe.ets:19-49）；评测用 recSafeContextLeaks 断言
  destination/arrivedCity/pois 原文零命中。
- 坐标：只在 probe 内部（getCurrentLocation 产物 → recFenceLabel/高德 regeo），
  绝不进 trigger/payload/ctx/池/审计任何一层。

## 6. RecLocationService（新文件 recommend/RecLocationService.ets）

职责单一：**把「当前在哪」变成「语义标签 + 围栏迁移事件」**。放 recommend/ 下（推荐管线
专属，不做通用 utils，防止被别处误用绕过脱敏纪律）。

```ts
export interface RecFenceTransition {
  fromLabel: string;   // 上次标签（''=基线缺失）
  toLabel: string;     // 本次标签
  at: string;          // ISO
}

// 持久化基线（回应上轮清单#3：重启不漏到家联动，也不误报）
export interface RecLocationState {   // recommend/location-state.json
  schemaVersion: number;  // = 1；不认识的版本 → 视为无基线
  lastLabel: string;
  updatedAt: string;      // ISO
}

export interface RecProbeResult {
  ok: boolean;              // 定位是否成功
  label: string;            // recFenceLabel 产物（失败时 = 缓存/''）
  transition: RecFenceTransition | null;
  city: string;             // canonical 城市名（仅条件反查时有值）
}

export class RecLocationService {
  // 单例（进程内）：lastSuccessProbeAt、cachedLabel 内存态；基线走文件
  static async probe(ctx, opts): Promise<RecProbeResult>
  static cachedLabel(): string       // deps.locationLabel 同步读；开关关闭时返回 ''
  static clearCache(): void          // 设置页关开关时调用
}
```

probe 内部顺序（全部失败安全，任何一步异常 → ok:false，绝不 throw 到调用方）：

1. 节流：`now - lastSuccessProbeAt < 10min` → 返回缓存（ok:true, transition:null, city:''）；
2. 开关：设置「位置服务」关 或 `isLocationEnabled()` false → ok:false 跳过；
3. 权限：checkAccessToken(APPROXIMATELY_LOCATION) 未授权 → ok:false 跳过
   （**probe 不弹授权窗**，弹窗只发生在用户打开设置开关那一刻，§8）；
4. `getCurrentLocation({priority: 定位优先级, scenario: 'unset', timeoutMs: 8000})` 单次定位；
   失败 → ok:false（不更新 lastSuccessProbeAt，下次可见重试）；
5. 读 UserProfileStore 家/公司坐标 → `recFenceLabel`（P1 写好的函数首次接活）；
6. **迁移检测（持久化基线）**：读 location-state.json：
   - 无文件/schemaVersion 不认识/lastLabel=='' → 只写基线，不产迁移；
   - `now - updatedAt > 24h` → 基线过旧（用户可能长期出差回来），只重建基线，不产迁移
     （防「长期离线后首次定位在家」误报到家联动）；
   - 基线新鲜且 label != lastLabel → 产出 transition{fromLabel:lastLabel, toLabel:label}；
   - 无论是否迁移，成功定位后都更新基线（lastLabel=label, updatedAt=now）并写盘
     （writeJsonAtomic 现成）；写盘失败 → warn，本次仍返回 transition（下次基线还是旧值，
     最坏重复一次迁移事件——R3 幂等由 contextHash+池内去重兜底，可接受）；
7. 更新内存 cachedLabel/lastSuccessProbeAt；
8. 城市反查（条件执行）：存在未过期且 arrived==false 的 trip 信号、且当前标签不是
   在家/在公司 → `GalleryReverseGeocoder.reverse(lat,lng,amapKey)` 取 city →
   normalizeCityName → result.city。坐标只发高德（与图库 EXIF 反查同一既有口径），
   绝不进任何 LLM 请求。反查失败 → city:''（到达判定本次跳过，下次重试）。

`cachedLabel()` 供 Index 的 `deps.locationLabel` 同步消费——meal/express 的 ctx.locationLabel
从恒 '' 变成真实语义标签，它们的规则不改。

**失效代际保护（回应上轮清单#2）**：RecLocationService 持静态 `generation: number`；
`clearCache()`（设置页关开关时调用）先 `generation += 1` 再清缓存/删基线文件。probe 入口
记下 `myGen = generation`，**每个写回点**（更新 cachedLabel/lastSuccessProbeAt/写基线文件）
先校验 `myGen === generation`，不等则丢弃写回直接返回——防止「关开关瞬间有 probe 在途，
完成后把旧标签/旧基线写回来」。probe 是 await 串行的 async 函数，代际检查在每个 await 之后
的写回前做，无锁需求。

## 7. TripScenario（新目录 recommend/trip/）

```
recommend/trip/TripScenario.ets    # 场景 + TripFencePayload + normalizeCityName + parseTripTime
recommend/trip/TripEvalCases.ets   # 评测
```

### 7.1 match

`scenarioId==='trip'` 且 kind ∈ {trip_planned, location_fence}。

### 7.2 assemble

- 读 trip 信号（RecSignals trip.json；parseTripTime 容错解析 time='a~b'，坏信号丢弃+warn）；
- 解析 trigger.payload → TripFencePayload（逐字段类型检查，失败=空 payload，§5.3）；
- ctx：signals=trip 信号；locationLabel=deps.locationLabel()；timeSlot/businessDate 照常
  （trip 不依赖餐段，timeSlot 参与幂等键是管线统一行为，不改）；
- **contextHash** = sha256('trip-ctx-v2' + 信号(id:place:time:arrived)排序拼接 +
  fenceLabel + fenceChanged + arrivedCity + pois 排序拼接)。
  同一状态重复触发 → hash 同 → RecService 幂等复用（管线现成）；
  fenceChanged 进 hash：迁移事件与稳态触发天然不同 key，不会互相顶掉。

### 7.3 ruleCandidates（端侧模板，3 条规则，同步纯函数）

**城市 canonical 归一化（normalizeCityName，纯函数，规则表进评测）**：
trim → 全角转半角 → 去尾缀「市/特别行政区/地区/自治州/盟」→ 转小写（英文别名场景）。
到达判定 = `normalizeCityName(arrivedCity) === normalizeCityName(signal.place)` 全等；
**不做包含/模糊匹配**（上轮清单#4：宁可漏报不误报——模型在 save_trip 填别名导致不匹配时，
R2 不出，用户仍可看到 R1 行前提醒；save_trip 的 schema description 会写明「填标准城市名，
如：杭州」引导模型）。save_trip 侧不调网络做 adcode 校验（保持工具同步落盘、零外部依赖；
adcode 方案记入 §12 遗留，等产品化阶段有真实误判案例再上）。

| 规则 | 条件 | 候选 | topic |
|---|---|---|---|
| R1 行前提醒 | 存在信号 startDate ∈ {今天, 明天} 且 arrived!=true | title「出发去{place}」desc 今天→「车票证件充电器，出发前过一遍」/明天→「明天出发，今晚收拾好行李」 reason「你的行程安排」 evidence=[signal-<id>] | `trip-pre-<signalId>` |
| R2 在途推荐 | payload.arrivedCity 非空且与信号 place canonical 全等 且 pois 非空 | title「到{place}了」 desc「附近可以去：{poi1}、{poi2}」 reason「你正在旅行中」 evidence=[signal-<id>] | `trip-in-<signalId>` |
| R3 到家联动 | payload.fenceChanged==true 且 fenceLabel=='在家' 且 存在信号 startDate==明天 | title「到家了」 desc「明天要去{place}，行李收拾好了吗」 reason「明天有行程」 evidence=[signal-<signalId>] | `trip-home-<signalId>` |

- 每信号最多出 1 条（按 R2 > R3 > R1 优先序：已到目的地时行前提醒无意义；到家联动优先于
  下一程行前提醒——同分时 RecRanker 池内只留 1 条，MAX_ITEMS_PER_SCENARIO=1 现成）；
- desc/title 过 summarizeText 20/60 截断（现成）；
- expiresAt：R1 = startDate 当天 23:59 本地；R2 = min(endDate+1天, now+72h)；R3 = 今天 23:59。
  过期由 RecStore.loadPool 现成 prune；
- onFeedback：**仅 R2**（topic 前缀 `trip-in-`）completed → `RecSignals(trip).consume([signalId])`
  （行程结束一次性语义）；R1/R3 completed 不消费（行程未走完，R2 还要用）；
- llmPrompt：返回 null（评测断言，§5.3）。

### 7.4 触发探测链（Index 侧 recTripProbeChain，单入口串行）

回应上轮清单#1——**并发与乱序的幂等边界**：

- **单入口**：只挂在 `refreshMomentRecommendations()`（首页可见）一处；函数级互斥
  （`tripProbeInFlight` 布尔，进行中直接 return——与 momentRecRefreshing 同款纪律）。
  App 单 UI 实例，不存在多入口并发。
- **链内 await 串行**（step1→4 顺序执行，见 §4 图），每步的 onTrigger 也是 await
  （RecService 内部再按幂等键去重，双保险）。
- **trip_planned 先到、到达事件后到**：正常时序。R1 出后，到达时 payload 变化 →
  contextHash 变 → 管线重跑 → R2 顶替 R1（同 scenario 池内替换，现成语义）。
- **step4 到达处理（双分支，崩溃恢复零网络——回应上轮清单#1）**：
  对每个未过期 trip 信号：
  - **分支A：arrived != true**（首次到达判定）：若 canonical(probe.city) === canonical(place)，
    ① searchAround(top3) ② **一次 `RecSignals.add`** 落盘 {arrived:true, arrivedCity:place,
    arrivedPois:[pois]}（合并语义见 §5.2）③ 落盘成功后才 onTrigger(location_fence,
    payload{fenceLabel, fenceChanged:false, arrivedCity, pois}) → R2。
    searchAround 失败/空 → 不落盘 arrived、不触发（下次首页可见自然重试，最坏重复一次高德调用）。
    落盘失败（add throw）→ 不触发（下次重试）；
  - **分支B：arrived == true 且 arrivedCity 非空 且 arrivedPois 非空**（崩溃恢复 / 重复
    probe；三条件缺一 → 静默跳过+warn，历史/异常信号不补发，回应第3轮清单#4）：
    **不再调网络**，直接用信号内持久化的 arrivedCity/arrivedPois 构造同款 payload 补发
    onTrigger → R2。重复补发由 RecService contextHash 幂等 reused=true 吸收（同信号同
    payload → hash 同 → 池内已有 R2 则复用不重写）。
    **分支B 终止条件（回应第3轮清单#3）**：分支B 的前提是「本次 probe 读到了该信号」——
    信号消失即终止，三条消失路径同一判定：① R2 completed → onFeedback consume 删除；
    ② save_trip 覆盖（consumeOverlapping，§9）删除；③ TTL 过期 load 惰性清理。
    无额外通知状态。
- **为什么崩溃恢复成立**：到达结果（arrivedCity+arrivedPois）已随 arrived=true 同一次 add
  持久化在信号里——崩溃后重启，probe 读到 arrived==true 且有 pois，走分支B 零网络补发；
  不存在「arrived=true 但拿不到 city/pois」的状态（三字段同一次原子写）。
- **迁移 vs 到达同一次 probe**：step3 先发迁移触发（payload arrivedCity='', pois=[]），
  step4 再发到达触发（payload 全量）——两次 onTrigger 的 contextHash 不同，各自幂等；
  顺序固定（串行链），无竞态。
- **到家联动防误报**：R3 要求 `fenceChanged==true`，而 fenceChanged 只在 §6 步骤6
  「持久化基线新鲜且标签变化」时为 true——首次基线、过旧基线都不产迁移（上轮清单#3）。

## 8. 权限与开关（C5）

- module.json5 requestPermissions 增两条：`ohos.permission.APPROXIMATELY_LOCATION`、
  `ohos.permission.LOCATION`，reason 用新字符串资源 `reason_for_location`
  （「用于判断你是否到家/到达行程目的地，仅在首页可见时单次定位；坐标只用于本机判断与
  高德地图城市反查，不发送给大模型」），usedScene when:'inuse'；
- 采集设置页新增「位置服务」开关（CollectionFormSwitch 现成控件族），**默认关**；
  打开时 `requestPermissionsFromUser(ctx, [APPROXIMATELY_LOCATION, LOCATION])`：
  - 两个都授权 → 开关持久化开；
  - 只授权模糊（authResults 对应 LOCATION 拒绝）→ 开关仍开，但开关下方显示**固定降级
    说明文案**（上轮清单#5）：「未获得精确定位：到家/离家围栏提醒不可用，行程城市级
    到达推荐仍可用」——不暴露坐标、不动态拼接权限细节；
  - 模糊也拒绝 → 开关回弹关 + toast「未获得定位授权，位置相关推荐不可用」；
- 关掉开关 = probe 第 2 步跳过 + `RecLocationService.clearCache()`（cachedLabel 归 ''）
  + 删除 location-state.json 基线（下次开启重新建基线，防关期间搬家/出差造成陈旧迁移）。

## 9. T10：travel 子 Agent `save_trip` 工具

**AgentAdapterToolEnv.filesDir 迁移清单（上轮清单#8，编译接缝全列出）**：

| 文件 | 改动 |
|---|---|
| `services/agent/AgentTypes.ets` | `AgentAdapterToolEnv` 增 `filesDir: string`（**宿主 filesDir**，非 sandbox.root——信号文件 `recommend/signals/trip.json` 在沙箱外，sandbox.resolve 九条防逃逸会拒绝越界路径） |
| `agents/AgentRuntimeTarget.ets` | env 构造处（:100-105）增 `filesDir: filesDir`（run 入参现成） |
| `agents/travel/TravelAgentSpec.ets` | createTools 实装 save_trip（用 env.filesDir） |
| `agents/health/HealthAgentSpec.ets` | createTools 签名不变（`_env` 已忽略），零改动 |
| `agents/health/HealthEvalCases.ets`、`agents/travel/TravelEvalCases.ets`、`agents/RuntimeContractTest.ets` | 评测中所有构造 AgentAdapterToolEnv/mock env 的点补 filesDir 字段（编码时 grep `AgentAdapterToolEnv` 全量核对） |

**save_trip 工具定义**：

- name `save_trip`；parameters（JSON Schema，命名 interface 构造，仿 AgentRuntimeTarget
  saveMemoryParams 现成写法）：`destination`(string,必填,「标准城市名，如：杭州」)、
  `start_date`(string,必填,YYYY-MM-DD)、`end_date`(string,可选,默认=start_date)；
- execute（异步）：
  1. parseJsonCompat 落命名 interface `SaveTripArgs`，逐字段校验：日期格式
     `/^\d{4}-\d{2}-\d{2}$/` + Date 合法性 + end>=start + start >= 今天-1 天；
     坏参数返回 `{ok:false,error:'...'}` 文本让模型自纠（框架 errorPayload 同款）；
  2. destination trim 后非空且 ≤20 字（超长拒绝，防池内文案爆炸）；
  3. 构造 RecSignal{kind:'trip', place:destination, time:'start~end',
     ttlDays:clamp(ceil((end+1d-detectedAt)/1d),1,60)}——**不写 arrived/到达字段**
     （到达状态合并是 RecSignals.add 的存储层不变量，§5.2；工具侧不读旧值，无竞态）；
  4. **覆盖旧行程（回应第3轮清单#1）**：`recSignals.consumeOverlapping(start, end, signalId)`
     ——先删除日期区间重叠的其它 id 旧信号（含 arrived=true 的旧目的地信号，杜绝分支B
     补发旧城市 stale R2），再 `add(signal)` 落新信号。顺序固定：先删后加；
     add 抛错时旧信号已删——可接受（下次 save_trip 重试即恢复；比「旧信号残留补发
     错误城市」的代价小）；
  5. `env.memory.add('行程：'+destination+' '+start+'~'+end, 'tool')` 留人读记忆
     （智能体页可见，与结构化信号同源）；
  6. AppStorage 信箱 `AppStorage.setOrCreate('recTripSignalPending', true)`（P2 同款）；
  7. 返回 `{ok:true, id:signalId}`。
- travel systemPrompt 追加一句：「用户确定行程（目的地+日期）后，必须调用 save_trip
  保存；目的地填标准城市名。」
- storage：env 现无 DataManagerStorage——save_trip 内部 `new DataManagerStorage()`
  （无状态工具类，ShareMemoryWriter.save 同款用法，已核 :17），**不给 env 加 storage 字段**
  （最小改动面）。**诚实标注：这是临时兼容方案**（回应上轮清单#4）——绕过依赖注入、
  降低测试替换能力；DataManagerStorage 本身无状态、filesDir 由 env 传入（与宿主同一目录
  口径），行为无风险。依赖注入化（storage 进 AgentAdapterToolEnv 或注入 RecSignals 工厂）
  记入 §12 遗留，与 T11（ChatReactAgent 依赖抽象）同批处理。

主 Agent 路由（ask_sub_agent）现成：用户聊天说「帮我记一下周五去杭州」→ 主 Agent 转
travel → travel 调 save_trip → 信号落盘 → 首页可见时出 R1。

## 10. 评测矩阵（TripEvalCases，node adapter 实跑）

| 用例 | 断言 |
|---|---|
| fence-baseline-init | 无基线首次 probe → 只写基线不产迁移；location-state.json 落盘含 schemaVersion/lastLabel/updatedAt |
| fence-transition | 基线新鲜，标签 在家→离家2km→在家 产出 2 次迁移（fromLabel/toLabel 正确） |
| fence-stale-baseline | 基线 updatedAt 距今 25h → 只重建基线不产迁移 |
| fence-schema-unknown | schemaVersion=99 → 视为无基线 |
| normalize-city | 「杭州市」==「杭州」；「香港特别行政区」==「香港」；全角/空格/英文大小写；「杭州市」!=「绍兴」（不误报） |
| trip-signal-ttl | ttlDays=5 → detectedAt+4天在、+6天清；ttlDays=0/99/undefined → 回落 3 天；express 信号（无 ttlDays）3 天行为回归不变 |
| signal-file-guard | RecSignals 传第三文件名 → throw |
| arrived-persist | RecSignals.add 合并不变量：旧 arrived=true + 新 arrived=false → 合并后 true；arrivedCity/arrivedPois 新值空 → 保留旧值；express 信号无这些字段行为零变化 |
| payload-parse | 合法 JSON→字段齐；坏 JSON/缺字段/类型错→空 payload 不 throw |
| r1-pre-trip | 明天出发信号 → R1 title/desc/evidence(ref=signal-<id>) 正确；arrived=true → 不出 R1 |
| r2-arrived | arrivedCity canonical 匹配 + pois 非空 → R2；pois 空 → 无候选；城市不匹配 → 无候选 |
| r3-home | fenceChanged=true + fenceLabel=在家 + 明天有行程 → R3；fenceChanged=false → 不出；无行程 → 不出 |
| rule-priority | 同信号同时满足 R1/R2 → 只出 R2 |
| feedback-consume | R2 completed → 信号被消费；R1/R3 completed → 信号仍在 |
| idempotency | 同 payload 同信号重复触发 → contextHash 相同 → RecService reused=true；fenceChanged 不同 → hash 不同 |
| desensitize | SafeContext JSON 不含 destination/arrivedCity/pois 原文（recSafeContextLeaks）；TripScenario.llmPrompt(任意 safe) === null |
| expire | R1 = startDate 23:59；R2 = min(endDate+1d, now+72h)（固定时钟断言） |
| crash-recovery | 信号 arrived=true+arrivedCity/arrivedPois 非空 → step4 分支B 用持久化字段构造 payload（断言零网络：adapter 里 searchAround 桩调用计数为 0）；重复补发 → RecService reused=true；arrived=true 但 arrivedCity 空 → 不补发（第3轮清单#4 防线） |
| supersede-stale | 旧信号 arrived=true+city=杭州+pois → consumeOverlapping 后 save 新目的地（区间重叠）→ 断言旧信号被删、分支B 不补发旧城市 R2、新信号正常走分支A；区间不重叠的旧信号不受影响 |
| generation-guard | probe 在途 clearCache（bump generation）→ 写回被丢弃：cachedLabel 保持 ''、基线文件不重建（可注入桩时钟+手动 bump 评测） |

评测环境：沿用 P1/P2 node adapter（tsc 编 CJS + fs/crypto 真桩）。geoLocationManager/
高德网络不进评测（probe 的定位与网络段真机验证；迁移检测/状态文件/归一化/规则/幂等
全部是纯函数或 fs 可桩，评测覆盖）。P1/P2 既有评测全量回归。

## 11. 待改清单

| # | 文件 | 改动 | 量级 |
|---|---|---|---|
| 1 | `entry/src/main/module.json5` + `resources/base/element/string.json` | 2 权限 + reason 字符串 | 小 |
| 2 | `recommend/RecTypes.ets` | 2 trigger 常量 + RecSignal.ttlDays?/arrived?/arrivedCity?/arrivedPois? | 小 |
| 3 | `recommend/RecSignals.ets` | 受控 fileName 常量 + per-signal TTL clamp + add 到达字段合并 + consumeOverlapping | 小 |
| 4 | `recommend/RecLocationService.ets` | **新**：probe/cachedLabel/持久化基线迁移检测/城市反查编排 | 中 |
| 5 | `utils/AmapPoiSearch.ets` | + searchAround（place/around，仿 search 同构） | 小 |
| 6 | `recommend/trip/TripScenario.ets` | **新**：场景 + TripFencePayload + normalizeCityName + parseTripTime | 中 |
| 7 | `recommend/trip/TripEvalCases.ets` | **新**：§10 矩阵 | 中 |
| 8 | `agents/travel/TravelAgentSpec.ets` | + save_trip 工具 + prompt 一句 | 中 |
| 9 | `services/agent/AgentTypes.ets` + `AgentRuntimeTarget.ets` + 评测 env 构造点 | AgentAdapterToolEnv.filesDir（§9 迁移清单） | 小 |
| 10 | `pages/Index.ets` | initRecService 注册 trip；deps.locationLabel 换 cachedLabel；recTripProbeChain 串行链 + 信箱消费 | 中 |
| 11 | `pages/settings/SettingsCenterPage.ets` | 「位置服务」开关 + 权限申请 + 降级文案 + 关时 clearCache/删基线 | 小 |

核心管线（RecService/RecStore/RecRanker/RecSafe/RecDecision/RecTime/RecTags）：**零改动**。

### 11.5 实施注意清单（编码时逐条遵守）

1. ArkTS 严格模式：TripFencePayload/RecLocationState/SaveTripArgs/RecProbeResult 全部
   命名 interface；`JSON.parse`/`parseJsonCompat` 产物**逐字段类型检查**后才使用，
   禁止 `as` 后直接取字段；无索引签名、无匿名对象字面量；
2. 闭包内可空值先赋局部常量再收窄（Index 触发链里 recService/storage 判空，P2 已有范式
   `let svc: RecService = service`）；
3. 避开 Object 保留字做成员名（valueOf/toString 等，skill 已知坑）；
4. `fileName` 默认参数与 `ttlDays ?? 3` 写法以 DevEco 实际编译为准（ArkTS 对 ?? 与默认
   参数支持已有仓内先例：CalendarMemoryPolicy.ets:134 等，但每处新用法过编译确认）；
5. write_file/patch 脱敏器会打 `apiKey:`/`Bearer ` 字面量——含 key 引用的 .ets 写完
   `grep '\*\*\*\|\.\.\.'` 验证（skill 已知坑，本仓踩过两次）；
6. FrostedPage/Scroll、LazyForEach、@Builder 传参等 UI 坑本轮不涉及（无新页面，设置页
   用现成控件族）；
7. 新文件接线后必须探针实验验证真进编译图（pitfall 31：未接线 = 假绿）；
8. 评测 adapter 里 fs 真桩、时钟固定注入（RecService 构造器 clock 参数现成）；
9. 高德 searchAround 仿 search 同构：命名 interface 解析、status!=='1' throw、
   AppRequests.createHttp/destroyHttp try-finally（AmapPoiSearch 现成纪律）；
10. save_trip 的日期校验用「本地日」口径（与 recBusinessDate 同源），避免 UTC 偏移
    导致「明天」判定错位；
11. `consumeOverlapping` 区间重叠判定用**闭区间**（start<=otherEnd && end>=otherStart），
    相邻行程（前一段 endDate == 后一段 startDate）算重叠——同一时间只允许一个行程语义；
    codex 收口轮要求写明边界口径；
12. `consumeOverlapping` + `add` 非事务：实现保持「先删后加」固定顺序，任何一步失败都
    可整体重试（save_trip 幂等：同参数重调 = 同 id add 覆盖）；
13. 分支A 落盘的 `arrivedCity` 用 **canonical 归一化后的值**（与 R2 比较口径一致，
    崩溃恢复分支B 直接可用）。

## 12. 遗留（记录不实施）

- save_trip 的 storage 依赖注入化（§9 临时方案的完全体，与 T11 同批）；
- adcode 级城市标识（上轮清单#4 的完全体）：save_trip 时经 place/text 反查 adcode 落信号，
  到达判定比 adcode——引入工具内网络调用与失败分支，P3 不做；等真实误判案例再上；
- 后台持续定位/地理围栏系统能力（FenceExtensionAbility 是系统 API，三方不可用）；
- 分享截图 structured.travel → trip 信号（日期解析不可靠）；
- LLM 文案润色（T7，全场景统一开关，非 trip 专属）。

## 13. 验收（本轮，设备离线）

1. `hvigorw assembleHap` BUILD SUCCESSFUL 0 error，signed hap 产出，探针实验确认新文件
   真进编译图；
2. node adapter 实跑 §10 矩阵全过（TOTAL FAILURES: 0），P1/P2/agents 既有评测回归全过；
3. 装机实测**留待办**（设备离线，用户已确认），进 T1 走查剧本：权限弹窗（精确/模糊/拒绝
   三分支文案）、真机定位→围栏标签→meal/express ctx 带标签、save_trip→行前提醒、
   到达城市→searchAround→在途推荐、completed→信号消费、关开关→clearCache+基线删除；
4. 产品边界已在 §3 写死（到达感知非实时），验收与文档口径一致。
