// 个人智能闭环公共契约常量（docs/PersonalIntelligenceLoopArchitecture.md §5 / §7 / §8）。
// 全部是稳定字符串标识：可持久化、可跨进程与跨版本比较。已发布的取值不得改写。

export const PI_CONTRACT_SCHEMA_VERSION: number = 1;

// —— 领域 ——

export const PI_DOMAIN_TRAVEL: string = 'travel';
export const PI_DOMAIN_HEALTH: string = 'health';

// —— 来源种类（Source.sourceType）——

export const PI_SOURCE_KIND_SHARE: string = 'share';
export const PI_SOURCE_KIND_CONVERSATION: string = 'conversation';
export const PI_SOURCE_KIND_CALENDAR: string = 'calendar';
export const PI_SOURCE_KIND_HEALTH_AGENT: string = 'health_agent';
export const PI_SOURCE_KIND_TRAVEL_AGENT: string = 'travel_agent';
export const PI_SOURCE_KIND_INDEX: string = 'index';
export const PI_SOURCE_KIND_SCENARIO_EVIDENCE: string = 'scenario_evidence';
export const PI_SOURCE_KIND_USER_ACTION: string = 'user_action';
export const PI_SOURCE_KIND_SYSTEM: string = 'system';

// —— 主体与采集者 ——

export const PI_SUBJECT_SELF: string = 'self';
export const PI_SUBJECT_OTHER: string = 'other';
export const PI_SUBJECT_UNKNOWN: string = 'unknown';

export const PI_COLLECTED_BY_USER: string = 'user';
export const PI_COLLECTED_BY_ASSISTANT: string = 'assistant';
export const PI_COLLECTED_BY_SYSTEM: string = 'system';

// —— 来源状态 ——

export const PI_SOURCE_ACTIVE: string = 'active';
export const PI_SOURCE_PROCESSING: string = 'processing';
export const PI_SOURCE_FAILED: string = 'failed';
export const PI_SOURCE_RETRACTED: string = 'retracted';

// —— 证据角色 ——

export const PI_EVIDENCE_SUPPORTS: string = 'supports';
export const PI_EVIDENCE_CONTRADICTS: string = 'contradicts';
export const PI_EVIDENCE_CONTEXT: string = 'context';

// —— 敏感级别 ——

export const PI_SENSITIVITY_ORDINARY: string = 'ordinary';
export const PI_SENSITIVITY_PERSONAL: string = 'personal';
export const PI_SENSITIVITY_SENSITIVE: string = 'sensitive';

// —— 用途授权（可扩展 scope）——

export const PI_PURPOSE_STORE_EVIDENCE: string = 'store_evidence';
export const PI_PURPOSE_CREATE_EVENT: string = 'create_event';
export const PI_PURPOSE_DERIVE_MEMORY: string = 'derive_memory';
export const PI_PURPOSE_PERSONALIZE_RECOMMENDATION: string = 'personalize_recommendation';
export const PI_PURPOSE_SHARE_WITH_AGENT: string = 'share_with_agent';
export const PI_PURPOSE_MANAGE_MEMORY: string = 'manage_memory';

export const PI_PURPOSES: string[] = [PI_PURPOSE_STORE_EVIDENCE, PI_PURPOSE_CREATE_EVENT, PI_PURPOSE_DERIVE_MEMORY,
  PI_PURPOSE_PERSONALIZE_RECOMMENDATION, PI_PURPOSE_SHARE_WITH_AGENT, PI_PURPOSE_MANAGE_MEMORY];

// —— 事件状态 ——

export const PI_EVENT_ACTIVE: string = 'active';
export const PI_EVENT_CORRECTED: string = 'corrected';
export const PI_EVENT_RETRACTED: string = 'retracted';

// —— 六类记忆 ——

export const PI_MEMORY_IDENTITY: string = 'identity';
export const PI_MEMORY_PREFERENCE: string = 'preference';
export const PI_MEMORY_GOAL: string = 'goal';
export const PI_MEMORY_STATE: string = 'state';
export const PI_MEMORY_PATTERN: string = 'pattern';
export const PI_MEMORY_EPISODIC: string = 'episodic';

export const PI_MEMORY_TYPES: string[] = [PI_MEMORY_IDENTITY, PI_MEMORY_PREFERENCE, PI_MEMORY_GOAL, PI_MEMORY_STATE,
  PI_MEMORY_PATTERN, PI_MEMORY_EPISODIC];

// —— 形成方式 ——

export const PI_FORMATION_EXPLICIT: string = 'explicit';
export const PI_FORMATION_EVIDENCE_INFERRED: string = 'evidence_inferred';
export const PI_FORMATION_STATE_DERIVED: string = 'state_derived';

// —— 记忆状态 ——

export const PI_MEMORY_CANDIDATE: string = 'candidate';
export const PI_MEMORY_AWAITING_CONFIRMATION: string = 'awaiting_confirmation';
export const PI_MEMORY_ACTIVE: string = 'active';
export const PI_MEMORY_SUPERSEDED: string = 'superseded';
export const PI_MEMORY_INVALIDATED: string = 'invalidated';

// —— 确认状态 ——

export const PI_CONFIRMATION_NONE: string = 'none';
export const PI_CONFIRMATION_USER_CONFIRMED: string = 'user_confirmed';
export const PI_CONFIRMATION_USER_CORRECTED: string = 'user_corrected';
export const PI_CONFIRMATION_POLICY_CONFIRMED: string = 'policy_confirmed';

// —— Goal 状态机 ——

export const PI_GOAL_CANDIDATE: string = 'candidate';
export const PI_GOAL_CONFIRMED: string = 'confirmed';
export const PI_GOAL_PLANNING: string = 'planning';
export const PI_GOAL_ACTIVE: string = 'active';
export const PI_GOAL_PAUSED: string = 'paused';
export const PI_GOAL_COMPLETED: string = 'completed';
export const PI_GOAL_ABANDONED: string = 'abandoned';
export const PI_GOAL_EXPIRED: string = 'expired';

// —— 主动服务策略 ——

export const PI_STRATEGY_GOAL: string = 'goal';
export const PI_STRATEGY_STATE: string = 'state';
export const PI_STRATEGY_PATTERN: string = 'pattern';
export const PI_STRATEGY_OPPORTUNITY: string = 'opportunity';

export const PI_STRATEGY_MODE_LIVE: string = 'live';
export const PI_STRATEGY_MODE_SHADOW: string = 'shadow';

// —— 五阶段投递判断 ——

export const PI_STAGE_ELIGIBILITY: string = 'eligibility';
export const PI_STAGE_INTENT: string = 'intent';
export const PI_STAGE_RELEVANCE: string = 'relevance';
export const PI_STAGE_TIMING: string = 'timing';
export const PI_STAGE_UTILITY: string = 'utility';

// —— 决策原因码（审计只记录原因码，不记录原文）——

export const PI_REASON_OK: string = 'ok';
export const PI_REASON_PURPOSE_NOT_AUTHORIZED: string = 'purpose_not_authorized';
export const PI_REASON_DOMAIN_SERVICE_DISABLED: string = 'domain_service_disabled';
export const PI_REASON_SENSITIVE_NOT_CONFIRMED: string = 'sensitive_not_confirmed';
export const PI_REASON_INSUFFICIENT_EVIDENCE: string = 'insufficient_evidence';
export const PI_REASON_LOW_INTENT: string = 'low_intent';
export const PI_REASON_LOW_RELEVANCE: string = 'low_relevance';
export const PI_REASON_OUTSIDE_WINDOW: string = 'outside_window';
export const PI_REASON_QUIET_HOURS: string = 'quiet_hours';
export const PI_REASON_LOW_UTILITY: string = 'low_utility';
export const PI_REASON_DUPLICATE: string = 'duplicate';
export const PI_REASON_COOLING_DOWN: string = 'cooling_down';
export const PI_REASON_SHADOW: string = 'shadow';

// —— 候选与投递状态 ——

export const PI_CANDIDATE_CANDIDATE: string = 'candidate';
export const PI_CANDIDATE_ELIGIBLE: string = 'eligible';
export const PI_CANDIDATE_DELIVERED: string = 'delivered';
export const PI_CANDIDATE_ACCEPTED: string = 'accepted';
export const PI_CANDIDATE_DISMISSED: string = 'dismissed';
export const PI_CANDIDATE_COMPLETED: string = 'completed';
export const PI_CANDIDATE_SNOOZED: string = 'snoozed';
export const PI_CANDIDATE_EXPIRED: string = 'expired';
export const PI_CANDIDATE_WITHDRAWN: string = 'withdrawn';

// —— 内部变更通知 ——

export const PI_CHANGE_SOURCE_CHANGED: string = 'source.changed';
export const PI_CHANGE_EVENT_CREATED: string = 'event.created';
export const PI_CHANGE_EVENT_UPDATED: string = 'event.updated';
export const PI_CHANGE_SOURCE_RETRACTED: string = 'source.retracted';
export const PI_CHANGE_MEMORY_CHANGED: string = 'memory.changed';
export const PI_CHANGE_GOAL_CHANGED: string = 'goal.changed';

// —— 领域事件写入的命名空间（业务记录 ID 即幂等键）——

export const PI_NAMESPACE_HEALTH_AGENT: string = 'health-agent';
export const PI_NAMESPACE_TRAVEL_AGENT: string = 'travel-agent';

/** 首期动作集合：主动引擎只提议，不执行具有外部副作用的动作。 */
export const PI_SERVICE_KIND_OPEN_AGENT: string = 'open_agent';
export const PI_SERVICE_KIND_DRAFT_TASK: string = 'draft_task';
