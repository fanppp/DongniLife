// Proactive Intelligence 引擎（docs/PersonalIntelligenceLoopArchitecture.md §8 / §9.3）。
// 接收触发、事件、记忆、目标与 Profile，生成有证据的服务候选：候选生成 → 证据解析 → 去重 →
// 五阶段评估 → 投递。引擎只产出结构化候选，不执行 Agent 工具，也不直接操作界面。
// 新策略经领域注册表进入引擎；引擎本身不包含任何领域规则。

import type { PiEvaluationPolicy, PiEvaluationResult, PiProactiveCandidate, PiProactiveStrategy, PiTrigger, PiTriggerContext } from '../contracts/PiContractTypes';
import { PI_CANDIDATE_ELIGIBLE, PI_REASON_DUPLICATE, PI_REASON_OK, PI_REASON_SHADOW,
  PI_STRATEGY_MODE_SHADOW } from '../contracts/PiContractValues';
import { PiDomainRegistry } from '../domains/PiDomainAdapter';
import { piDefaultEvaluationPolicy, piEvaluateCandidate } from './PiScoring';
import type { PiEvaluationEnvironment } from './PiScoring';

export interface PiDeliveryInput {
  candidate: PiProactiveCandidate;
  result: PiEvaluationResult;
}

export interface PiEngineOutcome {
  matched: number;
  generated: number;
  delivered: number;
  suppressed: number;
  shadowed: number;
}

/** 引擎运行所需的宿主能力；生产实现位于平台适配层，测试可用内存实现。 */
export interface PiProactiveEnvironment {
  context: (domain: string, trigger: PiTrigger, now: string) => Promise<PiTriggerContext>;
  resolveEvidence: (candidate: PiProactiveCandidate) => Promise<string[]>;
  /** 用户是否开启了某领域的主动服务。 */
  allows: (domain: string) => boolean;
  /** 用户的记忆是否获准用于该领域的个性化推荐。 */
  purposeAllowed: (domain: string) => boolean;
  /** 同一主题近期是否已曝光（降低效用）。 */
  isRepeated: (topic: string) => Promise<boolean>;
  /** 用户是否对同一主题给出过"不感兴趣"且仍在冷却期（直接抑制）。 */
  isCoolingDown: (topic: string) => Promise<boolean>;
  deliver: (inputs: PiDeliveryInput[]) => Promise<void>;
  record: (result: PiEvaluationResult) => void;
}

export function piEmptyCandidates(): PiProactiveCandidate[] {
  const candidates: PiProactiveCandidate[] = [];
  return candidates;
}

export class ProactiveEngine {
  private readonly strategies: PiProactiveStrategy[];
  private readonly environment: PiProactiveEnvironment;

  constructor(registry: PiDomainRegistry, environment: PiProactiveEnvironment, extra: PiProactiveStrategy[] = piEmptyStrategies()) {
    this.environment = environment;
    this.strategies = extra.slice();
    const registered = registry.strategies();
    for (let i = 0; i < registered.length; i++) this.strategies.push(registered[i]);
    const ids: string[] = [];
    for (let i = 0; i < this.strategies.length; i++) {
      if (ids.indexOf(this.strategies[i].id) >= 0) throw new Error('Proactive strategy already registered: ' + this.strategies[i].id);
      ids.push(this.strategies[i].id);
    }
  }

  async onTrigger(trigger: PiTrigger, now: string, canContinue: () => boolean = (): boolean => true): Promise<PiEngineOutcome> {
    const outcome: PiEngineOutcome = { matched: 0, generated: 0, delivered: 0, suppressed: 0, shadowed: 0 };
    if (!canContinue()) return outcome;
    const contexts = new Map<string, PiTriggerContext>();
    const policies = new Map<string, PiEvaluationPolicy>();
    const modes = new Map<string, string>();
    // 同一去重键只保留意图分最高的一条：多个策略就同一服务给出候选时不会重复打扰。
    const unique = new Map<string, PiProactiveCandidate>();
    const keys: string[] = [];
    for (let i = 0; i < this.strategies.length; i++) {
      const strategy = this.strategies[i];
      if (!strategy.match(trigger)) continue;
      outcome.matched += 1;
      if (!canContinue()) break;
      let context = contexts.get(strategy.domain);
      if (context === undefined) {
        context = await this.environment.context(strategy.domain, trigger, now);
        contexts.set(strategy.domain, context);
      }
      const candidates = await strategy.evaluate(context);
      for (let j = 0; j < candidates.length; j++) {
        const candidate = candidates[j];
        const evidenceIds = await this.environment.resolveEvidence(candidate);
        if (evidenceIds.length === 0) continue;
        candidate.evidenceIds = evidenceIds;
        outcome.generated += 1;
        const current = unique.get(candidate.dedupeKey);
        if (current !== undefined) {
          outcome.suppressed += 1;
          if (candidate.intentScore <= current.intentScore) {
            // 落选的重复候选同样留下审计原因码。
            this.environment.record(piDuplicateResult(candidate));
            continue;
          }
          this.environment.record(piDuplicateResult(current));
        }
        if (!keys.includes(candidate.dedupeKey)) keys.push(candidate.dedupeKey);
        unique.set(candidate.dedupeKey, candidate);
        policies.set(candidate.dedupeKey, strategy.policy);
        modes.set(candidate.dedupeKey, strategy.mode);
      }
    }
    const inputs: PiDeliveryInput[] = [];
    keys.sort();
    for (let i = 0; i < keys.length; i++) {
      const candidate = unique.get(keys[i]);
      if (candidate === undefined) continue;
      if (!canContinue()) break;
      const policy = policies.get(keys[i]) ?? strategyFallbackPolicy();
      const evaluation: PiEvaluationEnvironment = { now: now,
        domainServiceEnabled: this.environment.allows(candidate.domain),
        purposeAllowed: this.environment.purposeAllowed(candidate.domain),
        repeated: await this.environment.isRepeated(candidate.topic),
        coolingDown: await this.environment.isCoolingDown(candidate.topic) };
      const result = piEvaluateCandidate(candidate, policy, evaluation);
      if (!result.passed) {
        this.environment.record(result);
        outcome.suppressed += 1;
        continue;
      }
      if (modes.get(keys[i]) === PI_STRATEGY_MODE_SHADOW) {
        // shadow 模式只记录决策原因码、分值与证据数量，不投递给用户。
        result.shadow = true;
        result.reason = PI_REASON_SHADOW;
        this.environment.record(result);
        outcome.shadowed += 1;
        continue;
      }
      candidate.status = PI_CANDIDATE_ELIGIBLE;
      candidate.reasonCodes = [PI_REASON_OK];
      inputs.push({ candidate: candidate, result: result });
    }
    if (inputs.length > 0) {
      await this.environment.deliver(inputs);
      outcome.delivered = inputs.length;
    }
    return outcome;
  }
}

function piDuplicateResult(candidate: PiProactiveCandidate): PiEvaluationResult {
  const result: PiEvaluationResult = { candidate: candidate, stage: 'dedupe', reason: PI_REASON_DUPLICATE, passed: false,
    utility: 0, scores: { relevance: 0, utility: 0, confidence: 0, urgency: 0, timing: 0, interruptionCost: 0 },
    shadow: false };
  return result;
}

function piEmptyStrategies(): PiProactiveStrategy[] {
  const strategies: PiProactiveStrategy[] = [];
  return strategies;
}

function strategyFallbackPolicy(): PiEvaluationPolicy {
  return piDefaultEvaluationPolicy('');
}
