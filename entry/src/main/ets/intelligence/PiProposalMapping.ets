// 主动引擎候选 → 投递提案的映射。纯函数，不依赖平台 API，
// 使"场景候选 → 引擎评估 → 投递网关 → 卡片"这条链路可以在没有设备的环境里用真实核心代码验证。

import type { PiDeliveryInput } from './proactive/ProactiveEngine';
import type { IntelligenceProposal } from './IntelligenceRecommendations';

export function piProposalOf(input: PiDeliveryInput): IntelligenceProposal {
  const candidate = input.candidate;
  const proposal: IntelligenceProposal = {
    key: candidate.candidateId.substring(candidate.strategyId.length + 1),
    scenarioId: candidate.scenarioId, domain: candidate.deliveryDomain, title: candidate.title, desc: candidate.desc,
    reason: candidate.reason, evidenceIds: candidate.evidenceIds.slice(), expiresAt: candidate.expiresAt,
    actions: candidate.actions, strategyId: candidate.strategyId, strategyKind: candidate.strategyKind,
    dedupeKey: candidate.dedupeKey, intentScore: candidate.intentScore, scores: input.result.scores,
    reasonCodes: candidate.reasonCodes.slice(), topic: candidate.topic,
    evidenceLabels: candidate.evidenceLabels.length === 0 ? undefined : candidate.evidenceLabels };
  return proposal;
}
