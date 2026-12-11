// Memory 生命周期策略（docs/PersonalIntelligenceLoopArchitecture.md §5.4 / §6.4 / §6.6）。
// 纯函数：HAR 存储模型与公共 MemoryRecord 之间的语义映射、合并键、有效期判断与冲突优先级。
// 显式表达和用户纠正优先于行为推断；新的推断与现存记忆冲突时并存等待确认，绝不静默覆盖。

import { MemoryConfirmation, MemoryStatus } from '@personal-intelligence/core';
import { PI_CONFIRMATION_NONE, PI_CONFIRMATION_POLICY_CONFIRMED, PI_CONFIRMATION_USER_CONFIRMED,
  PI_CONFIRMATION_USER_CORRECTED, PI_FORMATION_EXPLICIT, PI_FORMATION_EVIDENCE_INFERRED, PI_FORMATION_STATE_DERIVED,
  PI_MEMORY_ACTIVE, PI_MEMORY_AWAITING_CONFIRMATION, PI_MEMORY_EPISODIC, PI_MEMORY_GOAL, PI_MEMORY_IDENTITY,
  PI_MEMORY_INVALIDATED, PI_MEMORY_PATTERN, PI_MEMORY_PREFERENCE, PI_MEMORY_STATE, PI_MEMORY_SUPERSEDED } from '../contracts/PiContractValues';
import type { PiMemoryCandidateInput } from '../contracts/PiContractTypes';

export const PI_STATE_FACT_PREFIX: string = 'state:';
export const PI_EPISODIC_FACT_PREFIX: string = 'episodic:';
export const PI_LEGACY_PREDICATE: string = 'index.statement';

export const PI_CONFLICT_INCOMING_WINS: string = 'incoming_wins';
export const PI_CONFLICT_KEEP_EXISTING: string = 'keep_existing';
export const PI_CONFLICT_NEEDS_CONFIRMATION: string = 'needs_confirmation';

/** 由 HAR 记忆类型与事实键还原六类记忆；未带类型前缀的旧事实视为情景记忆。 */
export function piMemoryTypeOf(coreType: string, factKey: string): string {
  if (coreType === 'profile') return PI_MEMORY_IDENTITY;
  if (coreType === 'preference') return PI_MEMORY_PREFERENCE;
  if (coreType === 'goal') return PI_MEMORY_GOAL;
  if (coreType === 'behavior_pattern') return PI_MEMORY_PATTERN;
  if (factKey.startsWith(PI_STATE_FACT_PREFIX)) return PI_MEMORY_STATE;
  if (factKey.startsWith(PI_EPISODIC_FACT_PREFIX)) return PI_MEMORY_EPISODIC;
  return PI_MEMORY_EPISODIC;
}

export function piPredicateOf(factKey: string): string {
  const separator = factKey.indexOf(':');
  if (piIsTypedFactKey(factKey) && separator > 0) return factKey.substring(separator + 1);
  return PI_LEGACY_PREDICATE;
}

/** 领域形成的记忆以"记忆类型:"开头；旧索引事实的事实键是外部 ID，不遵循该约定。 */
export function piIsTypedFactKey(factKey: string): boolean {
  const prefixes: string[] = ['identity:', 'preference:', 'goal:', 'state:', 'pattern:', 'episodic:'];
  for (let i = 0; i < prefixes.length; i++) {
    if (factKey.startsWith(prefixes[i])) return true;
  }
  return false;
}

export function piFormationModeOf(coreConfirmation: string, memoryType: string): string {
  // 状态记忆始终由事件或其它记忆推导而来，即使它同时带有用户的确认。
  if (memoryType === PI_MEMORY_STATE) return PI_FORMATION_STATE_DERIVED;
  if (coreConfirmation === MemoryConfirmation.Explicit || coreConfirmation === MemoryConfirmation.Confirmed) {
    return PI_FORMATION_EXPLICIT;
  }
  return PI_FORMATION_EVIDENCE_INFERRED;
}

export function piConfirmationOf(coreConfirmation: string): string {
  if (coreConfirmation === MemoryConfirmation.Confirmed) return PI_CONFIRMATION_USER_CONFIRMED;
  if (coreConfirmation === MemoryConfirmation.Explicit) return PI_CONFIRMATION_USER_CORRECTED;
  if (coreConfirmation === MemoryConfirmation.Inferred) return PI_CONFIRMATION_POLICY_CONFIRMED;
  return PI_CONFIRMATION_NONE;
}

export function piMemoryStatusOf(coreStatus: string, pending: boolean): string {
  if (pending) return PI_MEMORY_AWAITING_CONFIRMATION;
  if (coreStatus === MemoryStatus.Active) return PI_MEMORY_ACTIVE;
  if (coreStatus === MemoryStatus.Superseded) return PI_MEMORY_SUPERSEDED;
  return PI_MEMORY_INVALIDATED;
}

export function piIsMemoryExpired(validUntil: string | undefined, now: string): boolean {
  return validUntil !== undefined && Date.parse(validUntil) <= Date.parse(now);
}

/** 返回冲突处理结论；`existingExplicit` 表示现存记忆来自用户的明确表达或纠正。 */
export function piResolveConflict(incoming: PiMemoryCandidateInput, existingExplicit: boolean): string {
  if (incoming.confirmation === PI_CONFIRMATION_USER_CORRECTED || incoming.confirmation === PI_CONFIRMATION_USER_CONFIRMED) {
    return PI_CONFLICT_INCOMING_WINS;
  }
  if (existingExplicit) return PI_CONFLICT_KEEP_EXISTING;
  return PI_CONFLICT_NEEDS_CONFIRMATION;
}

