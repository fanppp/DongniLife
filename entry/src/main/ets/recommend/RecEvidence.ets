import { RecCandidate, RecContext, RecEvidence, RecSignal } from './RecTypes';

// 证据协议（设计稿 §5/§7.1）。ID 型 ref：meal-<memoryId> / event-<eventId> / profile-<domainKey>。
// 新写解析器（不复用 HomeTaskSuggestion 的位置型 resolveSuggestionEvidence）。
// LLM 返回的 evidence_refs 必须命中白名单，缺失/越界/重复/无证据 → 整批回退模板。

export const REC_EVIDENCE_MEAL_PREFIX: string = 'meal-';
export const REC_EVIDENCE_EVENT_PREFIX: string = 'event-';
export const REC_EVIDENCE_PROFILE_PREFIX: string = 'profile-';
export const REC_EVIDENCE_SIGNAL_PREFIX: string = 'signal-';

/** 构造当前上下文的证据白名单：所有合法 ref → 人话 label。 */
export function recBuildEvidenceWhitelist(ctx: RecContext): Record<string, string> {
  let whitelist: Record<string, string> = {};
  for (let i = 0; i < ctx.meals.length; i++) {
    let meal = ctx.meals[i];
    whitelist[REC_EVIDENCE_MEAL_PREFIX + meal.id] = '你' + meal.slotGuess + '记的：' + meal.text;
  }
  for (let i = 0; i < ctx.eatEvents.length; i++) {
    let event = ctx.eatEvents[i];
    whitelist[REC_EVIDENCE_EVENT_PREFIX + event.eventId] = event.date + ' ' + event.summary;
  }
  for (let i = 0; i < ctx.signals.length; i++) {
    let signal = ctx.signals[i];
    let label = signal.kind === 'express' ? '你分享的快递截图' : '你的记录';
    whitelist[REC_EVIDENCE_SIGNAL_PREFIX + signal.id] = label;
  }
  // 画像作为整体一个 ref（domainKey 固定 'diet'）
  whitelist[REC_EVIDENCE_PROFILE_PREFIX + 'diet'] = '你的饮食画像';
  return whitelist;
}

export function recIsRefInWhitelist(ref: string, whitelist: Record<string, string>): boolean {
  return whitelist[ref] !== undefined;
}

/**
 * 校验并解析 LLM 返回的 evidence_refs。
 * 规则：每个 ref 必须命中白名单；去重；结果为空 → 校验失败（调用方整批回退）。
 * 返回 null 表示校验不通过。
 */
export function recResolveEvidence(refs: string[] | undefined,
  whitelist: Record<string, string>): RecEvidence[] | null {
  if (refs === undefined || !Array.isArray(refs) || refs.length === 0) {
    return null;
  }
  let seen: string[] = [];
  let result: RecEvidence[] = [];
  for (let i = 0; i < refs.length; i++) {
    let ref = typeof refs[i] === 'string' ? refs[i].trim() : '';
    if (ref.length === 0 || seen.indexOf(ref) >= 0) {
      continue; // 跳过空与重复（重复不算越界，去重即可）
    }
    if (!recIsRefInWhitelist(ref, whitelist)) {
      return null; // 越界 ref → 整批失败
    }
    seen.push(ref);
    result.push({ ref: ref, label: whitelist[ref] });
  }
  if (result.length === 0) {
    return null; // 全是空/重复 → 无有效证据 → 失败
  }
  return result;
}

/** 校验一条端侧模板候选的 evidence（模板候选也必须有 ≥1 条合法证据）。 */
export function recCandidateEvidenceValid(candidate: RecCandidate,
  whitelist: Record<string, string>): boolean {
  if (candidate.evidence.length === 0) { return false; }
  for (let i = 0; i < candidate.evidence.length; i++) {
    if (!recIsRefInWhitelist(candidate.evidence[i].ref, whitelist)) { return false; }
  }
  return true;
}
