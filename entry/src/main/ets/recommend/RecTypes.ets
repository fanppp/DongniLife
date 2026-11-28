import { AgentMemoryEntry } from '../services/agent/AgentMemory';
import { NutritionSummary } from '../domain/health/NutritionSummary';

// 推荐模块全部命名类型（设计稿 docs/RecommendationDesign.md §5）。
// ArkTS 严格模式：无索引签名、无匿名对象字面量、JSON 解析先落命名 interface、
// 联合类型用判别字段 kind 收窄、Record 只用于真字典。

// —— 触发 ——

export interface RecTrigger {
  kind: string;      // 'meal_logged' | 'time_window' | 'express_detected' | 'trip_planned'
                     // | 'location_fence' | 'manual_refresh'
  scenarioId: string; // 'meal' | 'express' | 'trip'
  firedAt: string;   // ISO
  payload: string;   // 场景自定义 JSON 串（如 time_window 的 '{"slot":"lunch"}'）
}

export const REC_TRIGGER_MEAL_LOGGED: string = 'meal_logged';
export const REC_TRIGGER_TIME_WINDOW: string = 'time_window';
export const REC_TRIGGER_EXPRESS_DETECTED: string = 'express_detected';
export const REC_TRIGGER_TRIP_PLANNED: string = 'trip_planned';
export const REC_TRIGGER_LOCATION_FENCE: string = 'location_fence';
export const REC_TRIGGER_MANUAL_REFRESH: string = 'manual_refresh';

// —— 端侧上下文（含原文，仅端侧可见，永不外发） ——

export interface RecMealEntry {
  id: string;        // health memory 条目 id（证据 ref 用）
  text: string;
  createdAt: string;
  slotGuess: string; // 端侧按 createdAt 时刻猜的餐段
}

// 外部信号（P2 快递：分享链路识别出的取件信号；P3 行程：travel Agent save_trip 落盘）
export interface RecSignal {
  id: string;         // 稳定 id（分享结果 id / 行程哈希），幂等/证据 ref 用
  kind: string;       // 'express' | 'trip'
  place: string;      // express:驿站/地点 / trip:目的地城市名（canonical）——端侧原文，只进池与 UI，不外发
  order: string;      // express:取件码/订单号 / trip:''（语义不复用）
  time: string;       // express:截图中的时间提示 / trip:'YYYY-MM-DD~YYYY-MM-DD' 日期区间
  detectedAt: string; // ISO
  ttlDays?: number;   // 可选；缺省/非法 → 3 天（express 行为不变）。TTL = detectedAt + ttlDays×24h
  arrived?: boolean;  // trip 专用到达标记；缺省 false（旧信号/express 天然 false）
  arrivedCity?: string;   // trip 到达时 canonical 城市名（持久化，崩溃恢复零网络）
  arrivedPois?: string[]; // trip 到达时 place/around top3 名称（端侧原文只进模板）
}

// IndexedEvent 映射后的命名结构（禁隐式类型转换）
export interface RecEventSummary {
  eventId: string;
  date: string;
  summary: string;
  domains: string[];
  keywords: string[];
}

export interface RecContext {
  scenarioId: string;
  now: string;       // ISO
  timeSlot: string;  // 'breakfast' | 'lunch' | 'dinner' | 'late' | 'non-meal'
  businessDate: string; // 幂等键用；夜宵段归属 21:00 起始日（§7.1）
  profileLines: string[];   // 画像饮食相关行（原文，端侧）
  meals: RecMealEntry[];    // health memory 解析出的餐食（最近 N 条）
  eatEvents: RecEventSummary[];
  signals: RecSignal[];     // 外部信号（meal 场景恒为空；express 场景取件信号）
  locationLabel: string;    // P1 恒 ''；脱敏语义标签，绝无原始坐标
  // 装配阶段预计算（§7.1）：本餐段 meal ID 集合 + 装配进来的 eat 候选事件 ID 全集
  //   + 白名单画像 key/value hash。只含装配即确定的信号，不依赖候选生成，无循环。
  contextHash: string;
}

// —— 脱敏上下文（唯一可外发形态，§6.1） ——

export interface RecSafeContext {
  scenarioId: string;
  timeSlot: string;
  nutritionTags: string[];  // 端侧规则从原文抽取（白名单 + SYNONYM_TAGS）
  preferenceTags: string[]; // 匿名偏好标签（含 avoid: 前缀的负向标签）
  locationLabel: string;    // 语义标签，无坐标
  evidenceRefs: string[];   // 仅 ref 字符串，无原文
  mealCount: number;
}

// —— 候选与证据 ——

export interface RecEvidence {
  ref: string;   // 'meal-<memoryId>' | 'event-<eventId>' | 'profile-<domainKey>'
  label: string; // 人话："你中午记的沙拉"（端侧生成，不外发）
}

export interface RecCandidate {
  id: string;
  scenarioId: string;
  title: string;   // ≤20字
  desc: string;    // ≤60字
  reason: string;  // ≤20字
  topic: string;   // 主题键（反馈冷却用）
  evidence: RecEvidence[];
  category: string;
  generatedBy: string; // 'rule-template' | 'llm'
  /** 卡片自定义按钮（可选）。UI 按 kind 白名单渲染，不按 topic 写死；新场景要按钮只需在这里声明。 */
  actions?: RecCardAction[];
}

/**
 * RecCandidate 的唯一拷贝点（ArkTS 不允许对象 spread）。
 * 候选从场景到 UI 要穿过 proposal → RDB → pool item → view model 多层，每层都要复制候选；
 * 以前各处逐字段手抄，actions 就是这样连丢三次（proposal 组装 / toPoolItem / copyItem）。
 * 给 RecCandidate 加字段时只在这里补一行，所有复制点自动跟上。
 */
export function copyRecCandidate(c: RecCandidate): RecCandidate {
  let copy: RecCandidate = { id: c.id, scenarioId: c.scenarioId, title: c.title, desc: c.desc, reason: c.reason,
    topic: c.topic, evidence: c.evidence.map((value: RecEvidence): RecEvidence => ({ ref: value.ref, label: value.label })),
    category: c.category, generatedBy: c.generatedBy };
  if (c.actions !== undefined) copy.actions = c.actions.map((a: RecCardAction): RecCardAction => {
    let action: RecCardAction = { kind: a.kind, label: a.label };
    if (a.message !== undefined) action.message = a.message;
    return action;
  });
  return copy;
}

/** 推荐卡片按钮。kind 白名单由 UI 层解释（见 HomePage 的 REC_CARD_ACTION-kind 映射）。 */
export interface RecCardAction {
  kind: string;        // 'record_meal_photo' 拍照/相册记一餐 | 'record_meal_text' 打字记一餐 | 'open_chat' 发消息
  label: string;       // 按钮文案（≤8字）
  /** open_chat 用：点击后预填到输入框并发送的文本。 */
  message?: string;
}

// —— 推荐池 ——

export interface RecPoolItem {
  candidate: RecCandidate;
  score: number;
  createdAt: string;
  expiresAt: string;
  state: string;   // '' | 'useful' | 'dismissed' | 'completed'
}

export interface RecPoolDocument {
  generated_at: string;
  scenario_hashes: Record<string, string>;
  items: RecPoolItem[];
}

// —— 反馈累计（主题级，跨候选持久） ——

export interface RecFeedbackEntry {
  topic: string;
  usefulCount: number;
  dismissCount: number;
  completedCount: number;
  cooldownUntil: string; // '' 或 ISO
  lastAt: string;
}

export interface RecFeedbackDocument {
  entries: RecFeedbackEntry[];
}

export interface RecFeedbackRecord {
  topic: string;
  poolItemId: string;
  kind: string; // 'useful' | 'dismissed' | 'completed'
  at: string;
}

export interface RecFeedbackLogDocument {
  records: RecFeedbackRecord[];
}

export const REC_FEEDBACK_USEFUL: string = 'useful';
export const REC_FEEDBACK_DISMISSED: string = 'dismissed';
export const REC_FEEDBACK_COMPLETED: string = 'completed';
export const REC_FEEDBACK_COOLDOWN_DAYS: number = 7;
export const REC_FEEDBACK_COOLDOWN_THRESHOLD: number = 2;
export const REC_FEEDBACK_DEDUP_WINDOW_MS: number = 60000;

// —— 审计（不存 RecContext 原文、不存决策 state 全文） ——

export interface RecAuditSafeDigest {
  timeSlot: string;
  nutritionTagCount: number;
  preferenceTagCount: number;
  evidenceRefCount: number;
  mealCount: number;
  safeContextHash: string;
  locationLabelPresent: boolean;
}

export interface RecAuditItem {
  candidateId: string;
  title: string;      // 池内展示文案（端侧产物，非外发 payload）
  topic: string;
  generatedBy: string;
  evidenceRefs: string[];
}

export interface RecAuditRecord {
  runId: string;
  scenarioId: string;
  triggerKind: string;
  firedAt: string;
  idempotencyKey: string;
  contextHash: string;
  businessDate: string;
  safeDigest: RecAuditSafeDigest;
  decisionBackend: string; // 'rule' | 'jev' | 'rule-fallback' | 'none'
  decisionElapsedMs: number;
  cooldownFiltered: string[]; // 被冷却跳过的 topic
  candidates: RecAuditItem[];
  finalPoolCount: number;
  llmUsed: boolean;
  llmBatchDropped: boolean; // 证据校验不过整批回退
  desensitizeCheckPassed: boolean;
  generatedAt: string;
}

// —— 决策模型抽象（与生成模型 CloudModelClient 刻意分离，两套契约不混用） ——

export interface RecChoiceQuestion {
  kind: string;   // 'choice'
  name: string;
  prompt: string;
  options: string[];
}

export interface RecScoreQuestion {
  kind: string;   // 'score'；档位固定 1-5
  name: string;
  prompt: string;
}

export interface RecNoulQuestion {
  kind: string;   // 'noul'
  name: string;
  prompt: string;
}

export type RecDecisionQuestion = RecChoiceQuestion | RecScoreQuestion | RecNoulQuestion;

export const REC_DECISION_KIND_CHOICE: string = 'choice';
export const REC_DECISION_KIND_SCORE: string = 'score';
export const REC_DECISION_KIND_NOUL: string = 'noul';
export const REC_SCORE_MIN: number = 1;
export const REC_SCORE_MAX: number = 5;

export interface RecDecisionAnswer {
  name: string;
  value: string;    // choice: 选中项; score: '1'-'5'; noul: 'yes'|'no'
  confidence: number; // 0-1
}

export interface IDecisionModelClient {
  decide(state: string, questions: RecDecisionQuestion[]): Promise<RecDecisionAnswer[]>;
  available(): boolean; // 仅表配置态（key/baseUrl 齐备），不代表网络可用
}

// —— 场景扩展点（§5.4） ——
// 依赖导入来源：AgentMemoryEntry ← '../services/agent/AgentMemory'

export interface RecScenarioDeps {
  filesDir: string;
  readHealthMemory: () => AgentMemoryEntry[];
  queryEatEvents: (days: number, limit: number) => RecEventSummary[];
  readSignals: () => RecSignal[];   // 外部信号（express 用；meal 场景忽略）
  profileLines: () => string[];
  locationLabel: () => string;
  /** 营养状况总结（记录完成后 hook 算好的，这里只读文件不调模型）；没有/过期返回 null。 */
  readNutritionSummary: () => NutritionSummary | null;
  now: () => Date;
}

export interface RecScenario {
  id: string;
  // 判断本次信号是否归本场景处理；返回 null 表示不处理
  match(trigger: RecTrigger): RecTrigger | null;
  // 装配端侧上下文（只读数据源）
  assemble(deps: RecScenarioDeps, trigger: RecTrigger): Promise<RecContext>;
  // 端侧规则候选：规则阶段可产出候选；经冷却过滤后允许为空（§7.1）
  ruleCandidates(ctx: RecContext): RecCandidate[];
  // 可选 LLM 生成 prompt（返回 null 表示纯规则，不调模型）；入参只能是 RecSafeContext
  llmPrompt(safe: RecSafeContext): string | null;
  // 候选过期时间
  expiresAt(ctx: RecContext, candidate: RecCandidate): string;
  // 可选反馈钩子：RecService.recordFeedback 落池状态后按 scenarioId 路由调用。
  // express 用它在 completed 时消费信号（一次性信号语义）。
  onFeedback?: (kind: string, candidate: RecCandidate) => void;
}

// —— LLM 生成响应（命名 interface，禁止 as 后直接取字段） ——

export interface RecLlmItem {
  title?: string;
  desc?: string;
  reason?: string;
  topic?: string;
  category?: string;
  evidence_refs?: string[];
}

export interface RecLlmResponse {
  recommendations?: RecLlmItem[];
}

// —— 评测（设计稿 §10） ——

export interface RecEvalFailure {
  caseName: string;
  reason: string;
}

export interface RecEvalReport {
  scope: string; // 'pure' | 'integration' | 'decision'
  passed: number;
  failures: RecEvalFailure[];
}
