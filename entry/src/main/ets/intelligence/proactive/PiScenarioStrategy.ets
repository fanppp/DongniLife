// 场景策略桥：把既有的端侧规则场景（餐食、快递、行程）接入 Proactive Intelligence 引擎。
// 场景继续负责"读哪些宿主数据、按模板生成什么卡片"，引擎统一负责证据解析、去重、五阶段评估与投递。
// 这是"让新决策引擎成为共同候选来源"的过渡适配：场景代码不改动，新领域规则以领域策略的形式并存。

import { PI_STRATEGY_MODE_LIVE, PI_STRATEGY_STATE } from '../contracts/PiContractValues';
import { piBaseCandidate } from '../contracts/PiContractTypes';
import type { PiCandidateAction, PiEvaluationPolicy, PiProactiveCandidate, PiProactiveStrategy, PiTrigger, PiTriggerContext } from '../contracts/PiContractTypes';
import type { RecCardAction, RecContext, RecEvidence, RecScenario, RecScenarioDeps, RecSignal, RecTrigger } from '../../recommend/RecTypes';
import { piDefaultEvaluationPolicy } from './PiScoring';
import { piScenarioSignals } from './PiScenarioSignals';
import type { PiScenarioSignalInfo, PiScenarioSignalInput } from './PiScenarioSignals';

export class PiScenarioStrategy implements PiProactiveStrategy {
  readonly id: string;
  readonly kind: string = PI_STRATEGY_STATE;
  readonly domain: string;
  readonly version: string = '1';
  readonly mode: string = PI_STRATEGY_MODE_LIVE;
  readonly policy: PiEvaluationPolicy = piDefaultEvaluationPolicy('');
  private readonly scenario: RecScenario;
  private readonly deps: () => RecScenarioDeps;
  private readonly deliveryDomain: string;
  private current: RecContext | undefined = undefined;

  constructor(scenario: RecScenario, deps: () => RecScenarioDeps, deliveryDomain: string) {
    this.scenario = scenario;
    this.deps = deps;
    this.deliveryDomain = deliveryDomain;
    this.id = 'scenario.' + scenario.id;
    this.domain = scenario.id;
    this.policy.domain = scenario.id;
  }

  match(trigger: PiTrigger): boolean {
    return this.scenario.match(this.recTrigger(trigger)) !== null;
  }

  async evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]> {
    const snapshot: RecContext = await this.scenario.assemble(this.deps(), this.recTrigger(context.trigger));
    this.current = snapshot;
    const candidates = this.scenario.ruleCandidates(snapshot);
    const mapped: PiProactiveCandidate[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i];
      const mappedCandidate = piBaseCandidate(this.id, this.kind, this.domain, context.now);
      mappedCandidate.candidateId = this.id + ':' + candidate.id;
      mappedCandidate.scenarioId = this.scenario.id;
      mappedCandidate.deliveryDomain = this.deliveryDomain;
      mappedCandidate.serviceKind = 'scenario_card';
      mappedCandidate.title = candidate.title;
      mappedCandidate.desc = candidate.desc;
      mappedCandidate.reason = candidate.reason;
      mappedCandidate.subjectKey = candidate.topic;
      mappedCandidate.dedupeKey = 'scenario:' + this.scenario.id + ':' + candidate.id;
      mappedCandidate.topic = this.scenario.id + ':' + candidate.topic;
      mappedCandidate.evidenceRefs = candidate.evidence.map((item: RecEvidence): string => item.ref);
      mappedCandidate.evidenceLabels = candidate.evidence.map((item: RecEvidence): string => item.label);
      // 排序信号：场景只负责"展示什么"，先后的区分来自端侧上下文的确定性规则。
      const signalInput: PiScenarioSignalInput = { scenarioId: this.scenario.id, candidateId: candidate.id,
        evidenceCount: candidate.evidence.length, timeSlot: snapshot.timeSlot, signals: this.signalInfos(snapshot) };
      const signals = piScenarioSignals(signalInput, context.now);
      mappedCandidate.relevance = signals.relevance;
      mappedCandidate.urgency = signals.urgency;
      mappedCandidate.factors.serviceValue = signals.serviceValue;
      mappedCandidate.factors.timingFit = signals.timingFit;
      mappedCandidate.expiresAt = this.scenario.expiresAt(snapshot, candidate);
      if (candidate.actions !== undefined) {
        const actions: PiCandidateAction[] = [];
        for (let j = 0; j < candidate.actions.length; j++) {
          const item: RecCardAction = candidate.actions[j];
          const action: PiCandidateAction = { kind: item.kind, label: item.label };
          if (item.message !== undefined) action.message = item.message;
          actions.push(action);
        }
        mappedCandidate.actions = actions;
      }
      mapped.push(mappedCandidate);
    }
    return mapped;
  }

  /** 本次触发装配的端侧上下文；宿主用它把候选的证据引用解析为核心证据 ID。 */
  lastSnapshot(): RecContext | undefined { return this.current; }

  private signalInfos(snapshot: RecContext): PiScenarioSignalInfo[] {
    const infos: PiScenarioSignalInfo[] = [];
    snapshot.signals.forEach((signal: RecSignal): void => {
      infos.push({ id: signal.id, kind: signal.kind, time: signal.time, detectedAt: signal.detectedAt });
    });
    return infos;
  }

  private recTrigger(trigger: PiTrigger): RecTrigger {
    const recTrigger: RecTrigger = { kind: trigger.kind, scenarioId: trigger.scenarioId, firedAt: trigger.firedAt,
      payload: trigger.payload };
    return recTrigger;
  }
}
