import { summarizeText } from '../../datamanager/DataManagerUtils';
import { recBusinessDate, recIsMealSlot } from '../RecTime';
import { REC_EVIDENCE_SIGNAL_PREFIX } from '../RecEvidence';
import {
  RecCandidate,
  RecContext,
  RecEvidence,
  RecEventSummary,
  RecScenario,
  RecScenarioDeps,
  RecSignal,
  RecSafeContext,
  RecTrigger,
  REC_TRIGGER_EXPRESS_DETECTED,
  REC_TRIGGER_TIME_WINDOW
} from '../RecTypes';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { RecSignals } from '../RecSignals';

// P2 场景：快递取件（设计稿 §7.2）。
// 触发：分享链路识别出 pickup 信号 → express_detected；叠加饭点 time_window（顺路取件）。
// 生成：端侧规则候选（取件提醒 + 顺路建议）；证据 = signal-<id>（指向分享的快递截图）。
// 反馈：completed 时消费信号（一次性语义，onFeedback 钩子）。
// 诚实标注：place/order 是端侧原文，只进池与 UI 展示，绝不外发（本场景 P2 不调 LLM）。

export const EXPRESS_SCENARIO_ID: string = 'express';
const EXPRESS_TTL_HOURS: number = 72; // 信号 3 天内有效（与 RecSignals TTL 对齐）

export class ExpressScenario implements RecScenario {
  id: string = EXPRESS_SCENARIO_ID;
  private storage: DataManagerStorage;
  private filesDirProvider: () => string;

  constructor(storage: DataManagerStorage, filesDirProvider: () => string) {
    this.storage = storage;
    this.filesDirProvider = filesDirProvider;
  }

  match(trigger: RecTrigger): RecTrigger | null {
    if (trigger.scenarioId !== EXPRESS_SCENARIO_ID) { return null; }
    if (trigger.kind === REC_TRIGGER_EXPRESS_DETECTED || trigger.kind === REC_TRIGGER_TIME_WINDOW) {
      return trigger;
    }
    return null;
  }

  async assemble(deps: RecScenarioDeps, trigger: RecTrigger): Promise<RecContext> {
    let now = deps.now();
    let signals = deps.readSignals();
    // contextHash 装配阶段预计算：信号 id 集合 + 时段 + 业务日期
    let contextHash = this.computeContextHash(signals, deps.filesDir);
    return {
      scenarioId: EXPRESS_SCENARIO_ID,
      now: now.toISOString(),
      timeSlot: '', // 快递不依赖餐段
      businessDate: recBusinessDate(now),
      profileLines: [],
      meals: [],
      eatEvents: [],
      signals: signals,
      locationLabel: deps.locationLabel(),
      contextHash: contextHash
    };
  }

  private computeContextHash(signals: RecSignal[], filesDir: string): string {
    let ids: string[] = [];
    for (let i = 0; i < signals.length; i++) {
      ids.push(signals[i].id + ':' + signals[i].order + ':' + signals[i].place);
    }
    ids.sort();
    return this.storage.sha256Text('express-ctx-v1\u001e' + ids.join('\u001f'));
  }

  /** 端侧规则候选：每个未处理信号一条取件提醒。冷却过滤后允许为空。 */
  ruleCandidates(ctx: RecContext): RecCandidate[] {
    let candidates: RecCandidate[] = [];
    for (let i = 0; i < ctx.signals.length && i < 5; i++) {
      let signal = ctx.signals[i];
      if (signal.kind !== 'express') { continue; }
      let title = '取快递';
      let desc = this.buildDesc(signal);
      let reason = this.buildReason(ctx, signal);
      let evidence: RecEvidence[] = [
        { ref: REC_EVIDENCE_SIGNAL_PREFIX + signal.id, label: '你分享的快递截图' }
      ];
      candidates.push({
        id: 'express-' + signal.id,
        scenarioId: EXPRESS_SCENARIO_ID,
        title: summarizeText(title, 20),
        desc: summarizeText(desc, 60),
        reason: summarizeText(reason, 20),
        topic: 'express-' + signal.id, // 每信号独立主题，冷却互不影响
        evidence: evidence,
        category: 'life',
        generatedBy: 'rule-template'
      });
    }
    return candidates;
  }

  private buildDesc(signal: RecSignal): string {
    let parts: string[] = [];
    if (signal.place.length > 0) { parts.push(signal.place); }
    if (signal.order.length > 0) { parts.push('取件码 ' + signal.order); }
    if (parts.length === 0) { return '有个快递待取，记得留意取件信息。'; }
    return parts.join('，') + '，记得取件。';
  }

  private buildReason(ctx: RecContext, _signal: RecSignal): string {
    // 饭点/下班时段 → 顺路提示；否则普通提示
    if (recIsMealSlot(ctx.timeSlot)) { return '顺路取一下'; }
    return '分享的快递截图';
  }

  /** P2 纯端侧模板，不调 LLM（place/order 是原文，不外发）。 */
  llmPrompt(_safe: RecSafeContext): string | null {
    return null;
  }

  expiresAt(ctx: RecContext, _candidate: RecCandidate): string {
    return new Date(new Date(ctx.now).getTime() + EXPRESS_TTL_HOURS * 60 * 60 * 1000).toISOString();
  }

  /** completed 反馈 → 消费对应信号（一次性语义）。 */
  onFeedback: (kind: string, candidate: RecCandidate) => void = (kind: string, candidate: RecCandidate): void => {
    if (kind !== 'completed') { return; }
    // candidate.id = 'express-<signalId>'
    let signalId = candidate.id.startsWith('express-') ? candidate.id.substring('express-'.length) : '';
    if (signalId.length === 0) { return; }
    let signals = new RecSignals(this.filesDirProvider(), this.storage);
    signals.consume([signalId]);
  };
}
