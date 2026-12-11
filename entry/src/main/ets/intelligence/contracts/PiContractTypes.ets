// 个人智能闭环的公共逻辑契约（docs/PersonalIntelligenceLoopArchitecture.md §5 / §8 / §9）。
// 本层只包含类型与它们之间的语义，不依赖 HAR、平台 API、页面或任何业务模块。
// 这些类型是跨模块的逻辑视图；持久化仍落在 PersonalIntelligence HAR 与宿主既有存储。

import { PI_CANDIDATE_CANDIDATE, PI_SENSITIVITY_ORDINARY } from './PiContractValues';

// —— Source 与授权（§5.1）——

export interface PiSource {
  sourceId: string;
  subjectId: string;
  sourceKind: string;
  namespace: string;
  externalId: string;
  observedAt: string;
  occurredAt: string;
  collectedBy: string;
  subjectRef: string;
  contentHash: string;
  purposes: string[];
  status: string;
  revision: number;
  createdAt: string;
  updatedAt: string;
}

// —— Evidence（§5.2）——

export interface PiEvidence {
  evidenceId: string;
  sourceId: string;
  locator: string;
  evidenceRole: string;
  extractionConfidence: number;
  observedAt: string;
  available: boolean;
}

// —— LifeEvent 写入契约：领域适配器把业务记录映射成它 ——

export interface PiEventInput {
  namespace: string;
  idempotencyKey: string;
  domain: string;
  eventType: string;
  subjectRef: string;
  actorRef: string;
  content: string;
  occurredAt: string;
  recordedAt: string;
  confidence: number;
  sensitivity: string;
  purposes: string[];
  payloadVersion: number;
  payload: string;
  objectRefs: string[];
}

// —— LifeEvent（§5.3）——

export interface PiLifeEvent {
  eventId: string;
  userId: string;
  domain: string;
  eventType: string;
  actorRef: string;
  subjectRef: string;
  objectRefs: string[];
  occurredAt: string;
  recordedAt: string;
  payloadVersion: number;
  payload: string;
  evidenceIds: string[];
  confidence: number;
  attribution: string;
  status: string;
  idempotencyKey: string;
  revision: number;
}

export interface PiEventQuery {
  domain: string;
  limit: number;
  since?: string;
}

export interface PiEventPage {
  items: PiLifeEvent[];
}

export interface PiEvidenceQuery {
  ids: string[];
}

export interface PiEvidencePage {
  items: PiEvidence[];
}

// —— 记忆候选：Memory Service.createCandidate 的输入，也是领域形成规则的输出 ——

export interface PiMemoryCandidateInput {
  memoryType: string;
  domain: string;
  subjectRef: string;
  predicate: string;
  contextKey: string;
  value: string;
  content: string;
  formationMode: string;
  confirmation: string;
  confidence: number;
  validFrom: string;
  validUntil?: string;
  sensitivity: string;
  purposes: string[];
  derivation: string;
}

// —— MemoryRecord（§5.4）——

export interface PiMemoryRecord {
  memoryId: string;
  userId: string;
  memoryType: string;
  domain: string;
  subjectRef: string;
  predicate: string;
  contextKey: string;
  value: string;
  content: string;
  formationMode: string;
  status: string;
  confidence: number;
  confirmation: string;
  evidenceIds: string[];
  dependencyMemoryIds: string[];
  validFrom: string;
  validUntil?: string;
  sensitivity: string;
  allowedPurposes: string[];
  derivation: string;
  revision: number;
}

export interface PiMemoryQuery {
  purpose: string;
  domains: string[];
  memoryTypes: string[];
  limit: number;
  cursor?: string;
}

export interface PiMemoryPage {
  items: PiMemoryRecord[];
  nextCursor?: string;
  asOf: string;
}

export interface PiPendingMemory {
  candidateId: string;
  memoryType: string;
  domain: string;
  content: string;
  predicate: string;
  contextKey: string;
  value: string;
  evidenceIds: string[];
  relatedIds: string[];
  validFrom: string;
  validUntil?: string;
}

// —— Goal（§5.5）：goal 类型记忆的结构化扩展 ——

export interface PiGoal {
  goalId: string;
  domain: string;
  goalKind: string;
  title: string;
  desiredOutcome: string;
  status: string;
  startAt?: string;
  targetAt?: string;
  progress: string;
  evidenceIds: string[];
  linkedEventIds: string[];
  contextKey: string;
  payload: string;
  revision: number;
  updatedAt: string;
}

// —— Personal Profile 投影（§5.6）——

export interface PiProfileAttribute {
  profileKey: string;
  domain: string;
  memoryType: string;
  typedValue: string;
  confidence: number;
  evidenceMemoryIds: string[];
  allowedPurposes: string[];
  validAt: string;
  expiresAt?: string;
  projectionVersion: string;
}

// —— 主动服务候选（§8.4）——

export interface PiCandidateAction {
  kind: string;
  label: string;
  message?: string;
}

export interface PiUtilityFactors {
  need: number;
  serviceValue: number;
  confidence: number;
  timingFit: number;
  interruptionCost: number;
  repetitionPenalty: number;
  sensitivityPenalty: number;
}

/** 与 PersonalIntelligence HAR 评分维度一一对应，供核心排序使用。 */
export interface PiScoreFactors {
  relevance: number;
  utility: number;
  confidence: number;
  urgency: number;
  timing: number;
  interruptionCost: number;
}

export interface PiProactiveCandidate {
  candidateId: string;
  strategyId: string;
  strategyKind: string;
  domain: string;
  scenarioId: string;
  deliveryDomain: string;
  serviceKind: string;
  title: string;
  desc: string;
  reason: string;
  subjectKey: string;
  dedupeKey: string;
  topic: string;
  evidenceIds: string[];
  /** 解析前的宿主侧证据引用（如餐食、信号、索引事件）；经环境解析后才成为核心证据 ID。 */
  evidenceRefs: string[];
  /** 与 evidenceRefs 一一对应的人类可读依据（例如一餐的食物、保存的行程），用于卡片展示；不含模型内部评分。 */
  evidenceLabels: string[];
  intentScore: number;
  relevance: number;
  urgency: number;
  sensitivity: string;
  userConfirmed: boolean;
  factors: PiUtilityFactors;
  reasonCodes: string[];
  createdAt: string;
  validFrom: string;
  expiresAt: string;
  status: string;
  revision: number;
  actions?: PiCandidateAction[];
  agentId?: string;
  message?: string;
}

export interface PiEvaluationPolicy {
  domain: string;
  minIntent: number;
  minRelevance: number;
  minUtility: number;
  quietStartHour: number;
  quietEndHour: number;
  interruptionCost: number;
  sensitivityPenalty: number;
}

export interface PiEvaluationResult {
  candidate: PiProactiveCandidate;
  stage: string;
  reason: string;
  passed: boolean;
  utility: number;
  scores: PiScoreFactors;
  shadow: boolean;
}

// —— 触发与策略（§8.1 / §9.4）——

export interface PiTrigger {
  kind: string;
  scenarioId: string;
  firedAt: string;
  payload: string;
}

export interface PiTriggerContext {
  trigger: PiTrigger;
  now: string;
  domain: string;
  events: PiLifeEvent[];
  memories: PiMemoryRecord[];
  goals: PiGoal[];
  profile: PiProfileAttribute[];
}

export interface PiProactiveStrategy {
  id: string;
  kind: string;
  domain: string;
  version: string;
  mode: string;
  policy: PiEvaluationPolicy;
  match(trigger: PiTrigger): boolean;
  evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]>;
}

// —— 内部变更通知（§4.1 / §10）——

export interface PiChange {
  kind: string;
  userId: string;
  domain: string;
  objectId: string;
  occurredAt: string;
  reason: string;
}

/** 首期主动服务的默认因素：规则候选自带证据，未声明效用时按中性档处理。 */
export function piNeutralUtilityFactors(): PiUtilityFactors {
  const factors: PiUtilityFactors = { need: 1, serviceValue: 1, confidence: 1, timingFit: 1,
    interruptionCost: 0, repetitionPenalty: 0, sensitivityPenalty: 0 };
  return factors;
}

export function piEmptyReasonCodes(): string[] {
  const codes: string[] = [];
  return codes;
}

/** 新候选的公共缺省值；策略只需覆盖自己关心的字段。 */
export function piBaseCandidate(strategyId: string, strategyKind: string, domain: string, now: string): PiProactiveCandidate {
  const candidate: PiProactiveCandidate = { candidateId: '', strategyId: strategyId, strategyKind: strategyKind,
    domain: domain, scenarioId: domain, deliveryDomain: domain, serviceKind: 'open_agent', title: '', desc: '',
    reason: '', subjectKey: '', dedupeKey: '', topic: '', evidenceIds: [], evidenceRefs: [], evidenceLabels: [], intentScore: 1, relevance: 1, urgency: 0.5,
    sensitivity: PI_SENSITIVITY_ORDINARY, userConfirmed: true,
    factors: piNeutralUtilityFactors(), reasonCodes: piEmptyReasonCodes(), createdAt: now, validFrom: now,
    expiresAt: now, status: PI_CANDIDATE_CANDIDATE, revision: 1 };
  return candidate;
}
