import type { IntelligenceCard } from './IntelligenceRecommendations';

const NO_FEEDBACK: string = '';

/**
 * 反馈入口同时接受两种条目标识：卡片 id（核心库的推荐 id）和候选标识（proposal.key，首页卡片把它作为条目 id 传回）。
 * 同一候选标识对应多张卡片时优先取尚未反馈的那张。
 */
export function findFeedbackCard(cards: IntelligenceCard[], poolItemId: string): IntelligenceCard | undefined {
  const byCardId = cards.find((card: IntelligenceCard): boolean => card.id === poolItemId);
  if (byCardId !== undefined) return byCardId;
  const byKey = cards.filter((card: IntelligenceCard): boolean => card.proposal.key === poolItemId);
  const open = byKey.find((card: IntelligenceCard): boolean => card.state === NO_FEEDBACK);
  return open ?? byKey[0];
}
