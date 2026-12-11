// 场景候选的排序信号（docs/PersonalIntelligenceLoopArchitecture.md §8.3）。
// 既有规则场景只产出"展示什么卡片"，这里从端侧上下文为它们推导可解释的排序信号：
// 证据数量、与当前时机的贴合程度、时间上的紧迫程度和服务的价值。全部是确定性规则，不调用模型。

import { piClamp01 } from './PiScoring';

export interface PiScenarioSignalInfo {
  id: string;
  kind: string;
  time: string;
  detectedAt: string;
}

export interface PiScenarioSignalInput {
  scenarioId: string;
  candidateId: string;
  evidenceCount: number;
  timeSlot: string;
  signals: PiScenarioSignalInfo[];
}

export interface PiScenarioSignals {
  relevance: number;
  urgency: number;
  timingFit: number;
  serviceValue: number;
}

const MEAL_SLOTS: string[] = ['breakfast', 'lunch', 'dinner', 'late'];
const HOUR_MS: number = 60 * 60 * 1000;
const DAY_MS: number = 24 * HOUR_MS;

function signalOf(input: PiScenarioSignalInput, prefix: string): PiScenarioSignalInfo | undefined {
  if (!input.candidateId.startsWith(prefix)) return undefined;
  const id = input.candidateId.substring(prefix.length);
  for (let i = 0; i < input.signals.length; i++) {
    if (input.signals[i].id === id) return input.signals[i];
  }
  return undefined;
}

function baseSignals(evidenceCount: number): PiScenarioSignals {
  // 证据越多越可信：一条记录为 0.8，两条及以上为 1。
  const signals: PiScenarioSignals = { relevance: piClamp01(0.6 + 0.2 * Math.min(evidenceCount, 2)), urgency: 0.5,
    timingFit: 1, serviceValue: 0.7 };
  return signals;
}

/** 餐食：只在饭点贴合；提醒记录当餐比一般饮食建议更及时。 */
function piMealSignals(input: PiScenarioSignalInput): PiScenarioSignals {
  const signals = baseSignals(input.evidenceCount);
  signals.timingFit = MEAL_SLOTS.indexOf(input.timeSlot) >= 0 ? 1 : 0.6;
  if (input.candidateId.indexOf('log-this-meal') >= 0) { signals.urgency = 0.8; signals.serviceValue = 0.8; }
  else if (input.candidateId.indexOf('record-meal') >= 0) { signals.urgency = 0.6; signals.serviceValue = 0.9; }
  else { signals.urgency = 0.5; signals.serviceValue = 0.6; }
  return signals;
}

/** 快递：取件提醒越新越紧迫，随时间衰减。 */
function piExpressSignals(input: PiScenarioSignalInput, nowMs: number): PiScenarioSignals {
  const signals = baseSignals(input.evidenceCount);
  signals.serviceValue = 0.8;
  const signal = signalOf(input, 'express-');
  const detected = signal === undefined ? 0 : Date.parse(signal.detectedAt);
  const ageMs = Number.isFinite(detected) ? nowMs - detected : 0;
  signals.urgency = ageMs <= 6 * HOUR_MS ? 1 : ageMs <= 24 * HOUR_MS ? 0.8 : ageMs <= 48 * HOUR_MS ? 0.6 : 0.4;
  return signals;
}

/** 行程：在途最紧迫，明天出发次之，行前提醒按距离出发的天数递减。 */
function piTripSignals(input: PiScenarioSignalInput, nowMs: number): PiScenarioSignals {
  const signals = baseSignals(input.evidenceCount);
  signals.serviceValue = 0.9;
  if (input.candidateId.startsWith('trip-in-')) { signals.urgency = 1; signals.serviceValue = 0.8; return signals; }
  if (input.candidateId.startsWith('trip-home-')) { signals.urgency = 0.8; signals.serviceValue = 0.8; return signals; }
  const signal = signalOf(input, 'trip-pre-');
  const start = signal === undefined ? 0 : new Date(signal.time.split('~')[0] + 'T00:00:00').getTime();
  if (!Number.isFinite(start)) return signals;
  const days = (start - nowMs) / DAY_MS;
  signals.urgency = days < 1 ? 1 : days < 2 ? 0.8 : 0.6;
  return signals;
}

export function piScenarioSignals(input: PiScenarioSignalInput, now: string): PiScenarioSignals {
  const nowMs = Date.parse(now);
  if (input.scenarioId === 'meal') return piMealSignals(input);
  if (input.scenarioId === 'express') return piExpressSignals(input, nowMs);
  if (input.scenarioId === 'trip') return piTripSignals(input, nowMs);
  return baseSignals(input.evidenceCount);
}
