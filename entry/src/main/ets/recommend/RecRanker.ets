import { RecCandidate, RecFeedbackDocument, RecPoolItem } from './RecTypes';

// 排序去重（设计稿 §7.1）。纯函数，可评测。
// 粗排：餐段贴合 > 证据数 > 新近度；冷却 topic 跳过（跳过后允许空池）；同标题/同 topic 去重。

export interface RecRankInput {
  candidate: RecCandidate;
  slotFit: number;      // 0-1，候选 topic 与当前餐段的贴合度（场景给出）
  recencyMs: number;    // 证据的新近度（越大越新）
}

export interface RecRankResult {
  items: RecPoolItem[];
  cooldownFiltered: string[]; // 被冷却跳过的 topic（审计用）
}

const SCORE_W_SLOT_FIT: number = 100;
const SCORE_W_EVIDENCE: number = 10;
const RECENCY_HALF_LIFE_MS: number = 24 * 60 * 60 * 1000; // 1 天

/**
 * 粗排打分（端侧规则，确定性）：
 *   score = 餐段贴合*100 + 证据数*10 + 新近度衰减(0-10)
 * useful 反馈提权（+5/次，封顶+15）。
 */
export function recCoarseScore(input: RecRankInput, usefulCount: number): number {
  let recencyScore = 0;
  if (input.recencyMs > 0) {
    let ageMs = Date.now() - input.recencyMs;
    if (ageMs < 0) { ageMs = 0; }
    recencyScore = 10 * Math.pow(0.5, ageMs / RECENCY_HALF_LIFE_MS);
  }
  let usefulBonus = Math.min(15, usefulCount * 5);
  return input.slotFit * SCORE_W_SLOT_FIT + input.candidate.evidence.length * SCORE_W_EVIDENCE +
    recencyScore + usefulBonus;
}

/** topic 是否冷却中。 */
export function recIsTopicCooling(topic: string, fb: RecFeedbackDocument, nowMs: number): boolean {
  for (let i = 0; i < fb.entries.length; i++) {
    let entry = fb.entries[i];
    if (entry.topic === topic && entry.cooldownUntil.length > 0) {
      let until = new Date(entry.cooldownUntil).getTime();
      if (!isNaN(until) && until > nowMs) { return true; }
    }
  }
  return false;
}

function usefulCountOf(topic: string, fb: RecFeedbackDocument): number {
  for (let i = 0; i < fb.entries.length; i++) {
    if (fb.entries[i].topic === topic) { return fb.entries[i].usefulCount; }
  }
  return 0;
}

/**
 * 排序 + 冷却过滤 + 去重（同 topic 只留最高分一条；同标题去重）。
 * 冷却 topic 跳过后允许结果为空（§7.1 空池契约）。
 */
export function recRankAndFilter(inputs: RecRankInput[], fb: RecFeedbackDocument,
  nowMs: number, nowIso: string, expiresAtOf: (candidate: RecCandidate) => string): RecRankResult {
  let cooldownFiltered: string[] = [];
  let scored: ScoredItem[] = [];
  let seenTopics: string[] = [];
  let seenTitles: string[] = [];

  for (let i = 0; i < inputs.length; i++) {
    let input = inputs[i];
    let topic = input.candidate.topic;
    if (recIsTopicCooling(topic, fb, nowMs)) {
      if (cooldownFiltered.indexOf(topic) < 0) { cooldownFiltered.push(topic); }
      continue;
    }
    if (seenTopics.indexOf(topic) >= 0) { continue; }
    let title = input.candidate.title;
    if (title.length === 0 || seenTitles.indexOf(title) >= 0) { continue; }
    let score = recCoarseScore(input, usefulCountOf(topic, fb));
    scored.push({ input: input, score: score });
    seenTopics.push(topic);
    seenTitles.push(title);
  }

  scored.sort((a: ScoredItem, b: ScoredItem): number => b.score - a.score);

  let items: RecPoolItem[] = [];
  for (let i = 0; i < scored.length; i++) {
    let candidate = scored[i].input.candidate;
    items.push({
      candidate: candidate,
      score: scored[i].score,
      createdAt: nowIso,
      expiresAt: expiresAtOf(candidate),
      state: ''
    });
  }
  return { items: items, cooldownFiltered: cooldownFiltered };
}

interface ScoredItem {
  input: RecRankInput;
  score: number;
}
