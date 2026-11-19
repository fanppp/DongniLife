# 截图意图分发设计（Intent Routing）v0.2 · 已开工

> 2026-11-19。档位：简化实现 + codex 一轮窄审（用户定）。
> 窄审结论"还需修改+5条清单"，v0.2 已逐条落实（ShareIntent 完整定义 / uid 稳定键 /
> TripSignalWriter 抽取位置 / 验收走 assemble 公开路径 / express 行为变化保留说明），
> 按轮数封顶约定直接开工。
> 目标：截图分享进来后，除了"存为事实/建待办"，还能**识别出多个意图**
> （行程/快递/食物…），每个意图在结果页给出一张"建议卡"，用户点确认才执行
> 对应动作（写行程信号 / 取件提醒 / 记入健康助手）。

## 一、白话版：用户会看到什么变化

现在：分享一张高铁票截图 → 分析页显示摘要+领域标签 → 用户只能选
"仅本次查看 / 保存为事实 / 创建待办"三档，行程信息变成一段文字混进记忆。

改后：同一张截图 → 分析页在原有内容下方多出一个「识别到的意图」区：

```
┌ 识别到 1 个可执行意图 ────────────────┐
│ 🧳 行程                                │
│ 杭州 · 11-22 ~ 11-24                   │
│ 建议：交给旅游助手（行前提醒+到达推荐） │
│            [忽略]  [确认添加]           │
└────────────────────────────────────────┘
```

点「确认添加」→ 行程信号落盘（和聊天里让旅游助手 save_trip 完全同一条路），
行前提醒/在途推荐立刻可用。一张截图可能同时出多张建议卡
（例：酒店确认单 = 行程 + 将来的支付意图）。不点就不执行（半自动，Q2=B）。

## 二、现状与错位点

| 现状 | 问题 |
|---|---|
| ShareInsightService 输出 `todo`（单个）+ `structured`（6 个扁平字段）+ `domains`（5 个标签） | 无"意图"概念；一张图只能携带一个 todo；structured.travel 是自由文本，没人消费 |
| ShareMemoryWriter.maybeWriteExpressSignal：保存时 if(todo.type=='pickup' \|\| order 非空) 落 express 信号 | 意图处理硬编码在 writer 里，加一种意图就要改 writer（违反配置驱动铁律） |
| ShareResultPage 领域 chips 点击 → subAgentPlaceholder toast | PRD 8.5 第⑥步"分发子 Agent"是占位 |
| travel executeSaveTrip 绑死 SubAgentToolEnv（memory/filesDir） | 分享链路无法复用，逻辑要抽纯函数 |
| meal 场景 parseMeals 靠 MEAL_KEYWORDS 关键词扫 health memory 文本 | food 意图只要按含关键词格式写 health memory 即可零改动接通推荐 |

## 三、架构：意图 → 处理器注册表（照 RecScenario 模式）

```
ShareInsightService（模型多输出一个 intents[] 数组）
        │
        ▼
ShareIntentRouter（新，utils/）
  ├─ INTENT_HANDLERS: ShareIntentHandler[]   ← 单一注册表（可扩展铁律）
  │    ├─ TripIntentHandler    （本期）
  │    ├─ ExpressIntentHandler （本期，收编 maybeWriteExpressSignal）
  │    └─ FoodIntentHandler    （本期）
  ├─ buildProposals(result, insight): ShareIntentProposal[]
  │    每个 handler 认领自己的 intent，产出一张建议卡（或 null）
  └─ execute(proposal): Promise<string>       ← 用户点确认后调用，返回 toast 文案
        │
        ▼
ShareResultPage 新增「识别到的意图」区（建议卡列表，确认/忽略）
```

### 3.1 类型（全部命名 interface，ArkTS 严格模式）

```ts
// 模型输出的单条意图（JSON 侧，宽松解析）
interface ShareIntentRaw {
  type?: string;          // 'trip' | 'express' | 'food' | （预留更多）
  confidence?: number;    // 0~1，端侧只做 <0.5 丢弃
  detail?: string;        // 一句话摘要（展示用，端侧不解析）
  fields?: Record<string, Object>; // 专项字段，各 handler 自己认领
}

// 端侧校验后的意图（ShareInsight.intents 元素；type 已在白名单内）
interface ShareIntent {
  type: string;
  confidence: number;
  detail: string;
  fields: Record<string, string>; // 逐字段 stringOf 固化，下游不再碰 Object
}

// ShareInsight 增加一个字段（其余不动）：
intents: ShareIntent[]    // 端侧校验后的意图列表，按 confidence 降序，最多 3 条
// createEmptyShareInsight() 补 intents: []；fallbackShareInsight 不产出意图（恒空）。

// handler 接口（注册表扩展点）
interface ShareIntentHandler {
  intentType: string;                                   // 'trip' 等
  buildProposal(result: GalleryAnalysisResult,
                insight: ShareInsight): ShareIntentProposal | null;
  execute(filesDir: string,
          proposal: ShareIntentProposal): Promise<string>; // 返回 toast 文案
}

// 建议卡（UI 与 execute 之间的唯一载体；fields 已在 build 期校验固化）
interface ShareIntentProposal {
  uid: string;          // 页内稳定唯一键 = result.id + '#' + intentType + '#' + 装配序号，
                        // buildProposals 一次生成后不再变化；忽略=从展示数组移除该 uid，
                        // 不影响其余 uid（防重复执行只认 uid，不认可变 index）
  intentType: string;
  title: string;        // '行程' / '快递取件' / '饮食记录'
  summary: string;      // '杭州 · 11-22 ~ 11-24'
  actionLabel: string;  // '确认添加' 按钮文案
  fields: Record<string, string>;  // handler 自己读写，端侧固化后不再过模型
}
```

### 3.2 模型 prompt 增量（ShareInsightService.buildPrompt 追加一段）

```
- intents：截图里可执行的结构化意图，数组，最多 3 条，按把握程度降序。每条：
  {"type":"trip|express|food","confidence":0~1,"detail":"一句话","fields":{...}}
  type=trip 时 fields 给 {"destination":"标准城市名","start_date":"YYYY-MM-DD","end_date":"YYYY-MM-DD 或空"}（车票/机票/酒店确认单）；
  type=express 时 fields 给 {"station":"驿站/地点","pickup_code":"取件码 或空","picked_up":true/false}（快递单/取件通知；已取件的不输出此意图）；
  type=food 时 fields 给 {"meal":"早餐|午餐|晚餐|宵夜 或空","foods":"食物简述","time":"YYYY-MM-DD HH:mm 或空"}（外卖订单/餐厅小票/食物照片）；
  没有可执行意图给空数组。不确定就降低 confidence，不要编造字段。
```

端侧解析纪律（照 domains 白名单模式）：type 不在注册表已登记的 intentType 集合内 → 丢弃；
confidence 非数字或 <0.5 → 丢弃；fields 逐字段 stringOf 提取，缺关键字段的意图由
handler.buildProposal 返回 null 兜底丢弃（如 trip 缺 destination 或 start_date）。
模型不可用时 fallbackShareInsight 的 intents 恒为空数组（不做规则猜测，保持现有兜底哲学）。

### 3.3 三个处理器

**TripIntentHandler**
- buildProposal：校验 fields.destination/start_date，end_date 空则 = start_date；
  start_date 早于昨天 → null。summary = `destination · start~end`。
- execute：调抽出的纯函数 `saveTripSignal(filesDir, destination, startDate, endDate): Promise<string>`。
- **抽取位置（审稿第3条）**：新建 `agents/travel/TripSignalWriter.ets`，从 TravelAgentSpec.ets
  迁出 `isValidLocalDate`、`localDateKey`、`DATE_PATTERN`、`DESTINATION_MAX_LENGTH` 及
  executeSaveTrip 的信号+记忆写入主体，全部 export。函数语义 = 现 executeSaveTrip 全流程
  （校验 → buildTripSignalId → consumeOverlapping 先删后加 → add 信号 → **travel 沙箱
  memory.add('行程：…')**，记忆写入是函数的一部分不可省——审稿明确点名）。
  TravelAgentSpec.executeSaveTrip 改为薄壳：parseJsonCompat 参数 + 调 saveTripSignal +
  ok/error payload 包装；TripIntentHandler.execute 直接调 saveTripSignal。
  **分享链路和聊天链路写信号是同一条代码路径**，杜绝双实现漂移。
- 沙箱 memory 写法（在 TripSignalWriter 内）：`new SubAgentSandbox(filesDir, 'travel', storage)` +
  `new SubAgentMemory(sandbox)`（真实构造签名已核实：Sandbox(filesDir, agentId, storage)；
  memory.add 自带串行队列，跨实例最终一致即可——推荐管线读的是信号文件不是 memory）。

**ExpressIntentHandler**
- buildProposal：picked_up==true → null（"一定是未取件"的端侧校验，双保险：prompt 也
  要求已取件不输出）。summary = station（+取件码尾注）。
- execute：落 RecSignal kind='express'（place=station, order=structured.order, time），
  与现有 maybeWriteExpressSignal 同款字段。**收编**：删除 ShareMemoryWriter 里的
  maybeWriteExpressSignal 专写分支，保存主流程不再自动落 express 信号——统一改为
  意图确认制（用户点「确认添加」才落）。⚠ 行为变化：原来"保存为事实/待办"会顺带触发
  取件推荐，改后需要用户多点一次意图卡确认；换来的是语义干净（推荐只来自明确意图）。
  快递意图卡默认与三档保存按钮并列展示，不点保存也能单独确认意图（execute 不依赖 save）。

**FoodIntentHandler**
- buildProposal：fields.foods 为空 → null。meal 空则端侧按 fields.time 或截图时间猜
  （recGuessMealSlot 现成），summary = `午餐 · 黄焖鸡米饭`。
- execute：写 health 沙箱 memory 一条：
  `用户用餐记录：{meal} 吃了 {foods}（来源：截图分享 {time}）`
  ——刻意含 '用餐记录'/'吃了' 关键词，meal 场景 MEAL_KEYWORDS 现有解析直接命中，
  饭点推荐/营养标签规则零改动接通。source='main'。
- ⚠ 餐段猜定的诚实边界：`SubAgentMemory.add` 的 createdAt 固定为写入时刻、不可覆盖，
  而 MealScenario 用 `recGuessMealSlot(entry.createdAt)` 猜餐段——晚上确认一张午餐截图
  会被猜成宵夜段，"本餐未记录"规则可能在错误的餐段生效。本期接受（fields.meal 已写进
  文本供人读），根治属 T9 结构化餐食（记录带真实餐次时间戳），不在本期扩 SubAgentMemory API。
- 边界：只记文本，不做照片→结构化餐食（那是 T9/D 块）；不碰健康数值。

### 3.4 ShareResultPage UI 增量

- 每个 item（截图）的分析卡下方新增 `IntentCards(item)` @Builder：
  ForEach(item.proposals) 渲染建议卡（title/summary/actionLabel + 忽略/确认两按钮）；
  proposals 为空则整区不渲染（空态零打扰）。
- 状态：`executedUids: string[]` + `dismissedUids: string[]`，键一律用 proposal.uid
  （buildProposals 装配期一次生成的稳定键，见 §3.1；忽略/确认只按 uid 增删状态，
  不依赖可变列表 index——审稿第2条）。确认后卡片切换为"已添加 ✓"态并禁用按钮，
  防重复执行；「忽略」按 uid 隐藏卡片。
- 确认执行为 async，execute 抛错 → toast '执行失败：…'，卡片保留可重试。
- 敏感内容（insight.sensitive）不影响意图卡展示，但 execute 前同样过
  hasSensitiveUnconfirmed 的既有确认流（复用 showSensitiveConfirm 模式，一次确认对
  本页所有意图生效——sensitiveConfirmed 已有页级状态）。
- 现有三档保存按钮、DomainChips 全部不动；subAgentPlaceholder 保留（领域 chips 点击
  仍是轻提示，意图卡才是执行入口）。

### 3.5 接线与装配

- ShareInsightService.analyze 多解析 intents（同一次模型调用，无新增网络请求）。
- ShareResultPage 分析完成后调 `ShareIntentRouter.buildProposals(result, insight)`
  挂到 item.proposals（新 @State 数组，与 items 并行）。
- Router 装配：模块级常量数组 `INTENT_HANDLERS`（3 个 handler 实例），
  `ShareIntentRouter` 静态方法遍历之——新意图 = 新 handler 文件 + 数组加一行。
- execute 需要 filesDir：页面已有 this.filesDir（现传给 ShareMemoryWriter），直接透传。

## 四、隐私与既有纪律

- intents 的 detail/summary 是端侧展示与落信号文件用，**不外发**（同 express 现状：
  place/order/取件码只进信号文件与推荐池 UI）。
- 唯一新增外发面 = ShareInsightService 本来就发的那次 chatPlanner 调用（输入仍是
  图库分析摘要+OCR，无变化）；意图识别搭现有调用顺风车，不新开模型请求。
- 信号文件 TTL/消费语义全部沿用 RecSignals 现状（express 3 天、trip 随返程日）。

## 五、分期与验收

本期（B）：intents 解析 + Router/三 handler + 结果页意图卡 + saveTripSignal 抽函数
+ 收编 maybeWriteExpressSignal。
不做（明确出圈）：payment/collection/health_metric/list 意图（等各自存储立项）、
全自动执行、意图卡进桌面卡片（T5 一起）、食物照片结构化（T9）。

验收矩阵（node harness 可跑纯逻辑段）：
1. 模型输出 3 意图（trip 0.9 + express 0.8 + food 0.4）→ 解析后 intents 长度 2（food 被 confidence 门槛丢弃），按降序。
2. 未知 type='payment' → 丢弃；fields 缺 destination 的 trip → buildProposal null。
3. trip execute → 信号文件出现 kind='trip' 且 consumeOverlapping 生效（重叠旧信号被删）；与聊天 save_trip 走同一函数（单实现断言：改一处两条链路行为一致）。
4. express picked_up=true → null；false → execute 落信号，字段与旧 maybeWriteExpressSignal 输出等价。
5. food execute → health memory 追加含 '吃了' 关键词条目；经 MealScenario 公开路径验证：
   assemble(deps, trigger) 后 ctx.meals 含该条（parseMeals 是 private，harness 不直接调——审稿第4条）。
6. fallbackShareInsight（模型不可用）→ intents=[]，页面意图区不渲染。
7. 装机走查：分享高铁票截图 → 意图卡出现 → 确认 → 首页 trip_planned 推荐出现；
   分享外卖订单截图 → food 卡 → 确认 → 智能体页 health 记忆可见该条 → 饭点 meal 推荐触发。

## 六、开放问题（窄审重点）

1. execute 失败的部分成功语义：trip execute = 信号+memory 两步，信号成功 memory 失败
   算成功吗？（倾向：算成功，toast 提示；信号是推荐数据源，memory 只是展示）
2. 同一截图重复分享 → 重复意图卡 → 重复 execute：trip 靠 consumeOverlapping 幂等，
   express 信号 id=result.id 幂等（add 同 id 覆盖），food memory 会追加重复条目——
   可接受还是需要去重？（倾向：可接受，用户自己点的确认）
3. confidence 门槛 0.5 是否合适。
