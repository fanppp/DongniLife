import { CORE_SCHEMA_VERSION, createSqlRecommendationRuntime, SqlRecommendationEvidenceReader, FeedbackType } from '@personal-intelligence/core';
import type { PiCandidateAction as ProposalAction, PiScoreFactors } from './contracts/PiContractTypes';
import type { SqlDatabase, SqlSession, SqlValue, SqlRecommendationRuntime, RecommendationCandidate,
  EvidenceProjection, ScoreDimensions, CandidateTimingContext, RecommendationCommitDecision, RecommendationService, PendingRecommendationPageDto } from '@personal-intelligence/core';
import { IntelligenceSession } from './IntelligenceSession';
import type { IntelligenceCrypto } from './IntelligenceMemory';

export interface IntelligenceProposal {
  key: string; scenarioId: string; domain: string; title: string; desc: string; reason: string;
  evidenceIds: string[]; expiresAt: string;
  /** 卡片按钮（候选声明的，随 proposal 持久化，到 UI 原样渲染）。 */
  actions?: ProposalAction[];
  // Proactive Intelligence 的可解释决策因素：策略、去重键、意图分、五阶段评分与原因码。
  strategyId?: string; strategyKind?: string; dedupeKey?: string; intentScore?: number;
  scores?: PiScoreFactors; reasonCodes?: string[];
  // 冷却话题与人类可读依据：话题用于"不感兴趣"后的主题冷却，依据随卡片展示。
  topic?: string; evidenceLabels?: string[];
}
export interface IntelligenceCard { id: string; proposal: IntelligenceProposal; createdAt: string; state: string; feedbackEpoch?: number; feedbackAt?: string; }
interface IntelligenceJsonRow { document: string; }
interface IntelligenceCardRow { id: string; document: string; }

/** 话题冷却窗口：用户对某话题表示"不感兴趣"后，同一话题在窗口内不再投递。 */
const TOPIC_COOLDOWN_MS: number = 24 * 60 * 60 * 1000;

// Nested core operations share the outer transaction: core state and host UI projection commit together.
class IntelligenceScopedDatabase implements SqlDatabase {
  private readonly tx: SqlSession;
  constructor(tx: SqlSession) { this.tx = tx; }
  execute(sql: string, params: SqlValue[]): Promise<number> { return this.tx.execute(sql, params); }
  query<T>(sql: string, params: SqlValue[]): Promise<T[]> { return this.tx.query<T>(sql, params); }
  transaction<T>(work: (tx: SqlSession) => Promise<T>): Promise<T> { return work(this.tx); }
}

function piValidScores(scores: PiScoreFactors): boolean {
  const values: number[] = [scores.relevance, scores.utility, scores.confidence, scores.urgency, scores.timing,
    scores.interruptionCost];
  for (let i = 0; i < values.length; i++) {
    if (!Number.isFinite(values[i]) || values[i] < 0 || values[i] > 1) return false;
  }
  return true;
}

export class IntelligenceRecommendations {
  private cards: IntelligenceCard[] = [];
  private historyCards: IntelligenceCard[] = [];
  private readonly unsubscribe: () => void;
  private readonly db: SqlDatabase;
  private readonly session: IntelligenceSession;
  private readonly generation: number;
  private readonly userId: string;
  private readonly crypto: IntelligenceCrypto;
  private readonly clock: () => string;
  private constructor(db: SqlDatabase,
    session: IntelligenceSession,
    generation: number,
    userId: string,
    crypto: IntelligenceCrypto,
    clock: () => string) {
    this.db = db;
    this.session = session;
    this.generation = generation;
    this.userId = userId;
    this.crypto = crypto;
    this.clock = clock;
    this.unsubscribe = session.onInvalidate((): void => { this.cards = []; this.historyCards = []; });
  }
  static async open(db: SqlDatabase, session: IntelligenceSession, crypto: IntelligenceCrypto,
    clock: () => string): Promise<IntelligenceRecommendations> {
    const value = new IntelligenceRecommendations(db, session, session.capture(), session.require().subjectId, crypto, clock);
    try {
      await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_proposals (user_id TEXT NOT NULL, scenario_id TEXT NOT NULL, item_key TEXT NOT NULL, document TEXT NOT NULL, PRIMARY KEY (user_id, item_key))', []);
      await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_cards (user_id TEXT NOT NULL, id TEXT NOT NULL, document TEXT NOT NULL, PRIMARY KEY (user_id, id))', []);
      await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_feedback_requests (user_id TEXT NOT NULL, recommendation_id TEXT NOT NULL, kind TEXT NOT NULL, PRIMARY KEY (user_id, recommendation_id, kind))', []);
      await value.runtime(db);
      await value.refresh();
      return value;
    } catch (error) { value.dispose(); throw error as Error; }
  }

  private async runtime(database: SqlDatabase): Promise<SqlRecommendationRuntime> {
    const userId = this.userId;
    const allowed = (user: string): boolean => { this.session.assert(this.generation, user); return true; };
    const evidence = new SqlRecommendationEvidenceReader();
    return createSqlRecommendationRuntime({ database, ids: { next: (): string => this.crypto.nextId() },
      strategies: [{ generate: async (user: string, now: string): Promise<RecommendationCandidate[]> => {
        allowed(user);
        const rows = await database.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ?', [user]);
        const completed = await database.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_cards WHERE user_id = ?', [user]);
        const completedKeys = completed.map((row: IntelligenceJsonRow): IntelligenceCard => JSON.parse(row.document) as IntelligenceCard)
          .filter((card: IntelligenceCard): boolean => card.state === 'completed' || card.state === 'dismissed').map((card: IntelligenceCard): string => JSON.stringify([card.proposal.scenarioId, card.proposal.key]));
        return rows.map((row: IntelligenceJsonRow): IntelligenceProposal => JSON.parse(row.document) as IntelligenceProposal)
          .filter((proposal: IntelligenceProposal): boolean => Date.parse(proposal.expiresAt) > Date.parse(now) && !completedKeys.includes(JSON.stringify([proposal.scenarioId, proposal.key])))
          .map((proposal: IntelligenceProposal): RecommendationCandidate => ({ userId: user, domain: proposal.domain,
            recommendationType: proposal.scenarioId, itemKey: this.proposalKey(proposal),
            title: proposal.title, evidenceIds: proposal.evidenceIds, validUntil: proposal.expiresAt }));
      } }],
      // The core's transactional guard reads persisted negative feedback before every save and delivery.
      feedbackHistory: { load: async (): Promise<[]> => [] },
      evidence: { load: async (user: string, ids: string[]): Promise<EvidenceProjection[]> => {
        allowed(user); return database.transaction((tx: SqlSession): Promise<EvidenceProjection[]> => evidence.load(tx, user, ids));
      } }, permission: { allowed: async (user: string): Promise<boolean> => allowed(user) },
      transactionPermission: { allowed: async (_tx: SqlSession, candidate: RecommendationCandidate): Promise<boolean> => allowed(candidate.userId) },
      context: { resolve: async (tx: SqlSession, candidate: RecommendationCandidate, now: string): Promise<RecommendationCommitDecision> => {
        allowed(candidate.userId);
        const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ? AND item_key = ?', [userId, candidate.itemKey]);
        if (rows.length !== 1) return { allowed: false };
        const proposal = JSON.parse(rows[0].document) as IntelligenceProposal;
        return { allowed: proposal.title === candidate.title && Date.parse(proposal.expiresAt) > Date.parse(now) &&
          proposal.evidenceIds.length === candidate.evidenceIds.length && proposal.evidenceIds.every((id: string): boolean => candidate.evidenceIds.includes(id)) };
      } }, timing: { get: async (candidate: RecommendationCandidate, now: string): Promise<CandidateTimingContext> =>
        ({ completed: false, windows: [{ start: now, end: candidate.validUntil }] }) },
      // 评分来自 Proactive Intelligence 的五阶段评估；旧提案没有评分时沿用中性档。
      scorer: { score: async (candidate: RecommendationCandidate): Promise<ScoreDimensions> => this.scoresOf(database, userId, candidate) },
      weights: { relevance: 1, utility: 1, confidence: 1, urgency: 1, timing: 1, interruptionCost: 1 },
      suppression: { threshold: 2, observationWindowMs: 604800000, cooldownMs: 604800000 },
      feedbackTasks: { verify: async (): Promise<void> => { throw new Error('Unexpected task association'); },
        complete: async (): Promise<void> => { throw new Error('Unexpected task association'); } },
      feedbackAccess: { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => allowed(user) },
      decisionFingerprint: this.crypto.fingerprint,
      audit: { nextId: (): string => this.crypto.nextId(), strategies: [{ id: 'dongnilife-scenarios', version: '1' }],
        access: { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => allowed(user) } } });
  }
  private async scoresOf(database: SqlDatabase, userId: string, candidate: RecommendationCandidate): Promise<ScoreDimensions> {
    const neutral: ScoreDimensions = { relevance: 1, utility: 1, confidence: 1, urgency: 0.5, timing: 1, interruptionCost: 0 };
    const rows = await database.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ? AND item_key = ?', [userId, candidate.itemKey]);
    if (rows.length !== 1) return neutral;
    const scores = (JSON.parse(rows[0].document) as IntelligenceProposal).scores;
    if (scores === undefined) return neutral;
    return { relevance: scores.relevance, utility: scores.utility, confidence: scores.confidence,
      urgency: scores.urgency, timing: scores.timing, interruptionCost: scores.interruptionCost };
  }

  async coreService(): Promise<RecommendationService> { this.session.assert(this.generation); return (await this.runtime(this.db)).recommendations; }
  private proposalKey(proposal: IntelligenceProposal): string {
    // 身份只取"这张卡是关于什么的"：场景 + topic + 证据。desc/reason 是每次生成的文案
    // （营养总结的建议句每次措辞都不同），参与 hash 会让同一张卡每次记录后都变成"新推荐"重复投递
    // （真机实锤：3 张"记一餐"卡、4 张"加点蛋白质"卡都是这么来的）。文案更新走快照刷新。
    return JSON.stringify([proposal.scenarioId, proposal.key, this.crypto.hash(JSON.stringify([
      proposal.domain, proposal.title, proposal.evidenceIds.slice().sort()]))]);
  }
  /** 把 state 为空（已投递未反馈）的卡的 proposal 换成 proposals 表里同 item_key 的最新版本；
   *  同一 topic 的多张未反馈卡只保留最新一张（历史 bug 产物：desc 参与 key 导致每次记录都重复投递）。 */
  private async refreshDeliveredCardSnapshots(tx: SqlSession, now: string): Promise<void> {
    const rows = await tx.query<IntelligenceJsonRow>('SELECT id, document FROM dongni_pi_cards WHERE user_id = ?', [this.userId]);
    // 先按 (scenarioId, key) 分组，组内只留 createdAt 最新且未反馈的那张，其余未反馈的删掉
    const latestByTopic = new Map<string, string>();
    const parsed: IntelligenceCard[] = [];
    for (const row of rows) {
      const card = JSON.parse(row.document) as IntelligenceCard;
      parsed.push(card);
      if (card.state !== '') continue;
      const topic = JSON.stringify([card.proposal.scenarioId, card.proposal.key]);
      const current = latestByTopic.get(topic);
      if (current === undefined || card.createdAt > current) latestByTopic.set(topic, card.createdAt);
    }
    const removed = new Set<string>();
    for (const card of parsed) {
      if (card.state !== '') continue;
      const topic = JSON.stringify([card.proposal.scenarioId, card.proposal.key]);
      if (latestByTopic.get(topic) !== card.createdAt) removed.add(card.id);
      // 过期的未反馈卡直接清掉，不在表里堆积
      if (!(Date.parse(card.proposal.expiresAt) > Date.parse(now))) removed.add(card.id);
    }
    for (const id of removed) await tx.execute('DELETE FROM dongni_pi_cards WHERE user_id = ? AND id = ?', [this.userId, id]);
    for (const card of parsed) {
      if (card.state !== '' || removed.has(card.id)) continue; // 已反馈的卡保留当时快照，不再改写
      const latest = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ? AND item_key = ?',
        [this.userId, this.proposalKey(card.proposal)]);
      if (latest.length !== 1) continue;
      const proposal = JSON.parse(latest[0].document) as IntelligenceProposal;
      if (JSON.stringify(proposal) === JSON.stringify(card.proposal)) continue;
      const next: IntelligenceCard = { id: card.id, proposal, createdAt: card.createdAt, state: card.state,
        feedbackEpoch: card.feedbackEpoch, feedbackAt: card.feedbackAt };
      await tx.execute('INSERT OR REPLACE INTO dongni_pi_cards VALUES (?, ?, ?)', [this.userId, card.id, JSON.stringify(next)]);
    }
  }
  private async currentProposal(tx: SqlSession, card: IntelligenceCard): Promise<IntelligenceProposal | undefined> {
    const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ? AND item_key = ?',
      [this.userId, this.proposalKey(card.proposal)]);
    return rows.length === 1 ? JSON.parse(rows[0].document) as IntelligenceProposal : undefined;
  }

  async evaluate(scenarioId: string, proposals: IntelligenceProposal[]): Promise<void> {
    this.session.assert(this.generation);
    const now = this.clock();
    const keys = new Set<string>();
    for (const proposal of proposals) {
      if (proposal.scenarioId !== scenarioId || !proposal.key.trim() || keys.has(proposal.key) ||
        !proposal.domain.trim() || !proposal.title.trim() || !Number.isFinite(Date.parse(proposal.expiresAt)) ||
        new Date(proposal.expiresAt).toISOString() !== proposal.expiresAt || proposal.evidenceIds.length === 0 ||
        new Set<string>(proposal.evidenceIds).size !== proposal.evidenceIds.length ||
        (proposal.scores !== undefined && !piValidScores(proposal.scores)) ||
        (proposal.evidenceLabels !== undefined && proposal.evidenceLabels.length !== proposal.evidenceIds.length))
        throw new Error('Invalid recommendation proposal');
      keys.add(proposal.key);
    }
    await this.db.transaction(async (tx: SqlSession): Promise<void> => {
      await tx.execute('DELETE FROM dongni_pi_proposals WHERE user_id = ? AND scenario_id = ?', [this.userId, scenarioId]);
      // 冷却期内的话题不再进入投递：用户对它表示过"不感兴趣"，同一话题的其它卡片也不应出现。
      const cooling = await this.readCoolingTopics(tx, now);
      for (const proposal of proposals) {
        if (proposal.topic !== undefined && cooling.indexOf(proposal.topic) >= 0) continue;
        await tx.execute('INSERT INTO dongni_pi_proposals VALUES (?, ?, ?, ?)',
        [this.userId, scenarioId, this.proposalKey(proposal), JSON.stringify(proposal)]);
      }
      const runtime = await this.runtime(new IntelligenceScopedDatabase(tx));
      await runtime.recommendations.evaluate({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, now });
      // 已投递且未反馈的卡：proposal 快照同步为本次最新（身份 id/key/state 不变，只更新内容）。
      // 否则卡是投递那一刻的冻结副本——文案/按钮永远不更新（真机实锤：actions 修了但旧卡没按钮）。
      await this.refreshDeliveredCardSnapshots(tx, now);
      let cursor: string | undefined;
      do {
        const pending: PendingRecommendationPageDto = await runtime.recommendations.getPending({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, now, limit: 100, cursor });
        for (const item of pending.items) {
          const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_proposals WHERE user_id = ? AND item_key = ?', [this.userId, item.itemKey]);
          if (rows.length !== 1) throw new Error('Recommendation presentation missing');
          await runtime.recommendations.deliver({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, recommendationId: item.id, occurredAt: now });
          const card: IntelligenceCard = { id: item.id, proposal: JSON.parse(rows[0].document) as IntelligenceProposal, createdAt: now, state: '' };
          await tx.execute('INSERT OR REPLACE INTO dongni_pi_cards VALUES (?, ?, ?)', [this.userId, card.id, JSON.stringify(card)]);
        }
        cursor = pending.nextCursor;
      } while (cursor !== undefined);
    });
    await this.refresh();
  }

  async feedback(id: string, kind: string): Promise<void> {
    this.session.assert(this.generation);
    const type = kind === 'useful' ? FeedbackType.Accepted : kind === 'dismissed' ? FeedbackType.Rejected :
      kind === 'completed' ? FeedbackType.Completed : kind === 'undo' ? FeedbackType.Undone : undefined;
    if (type === undefined) throw new Error('Invalid feedback kind');
    await this.db.transaction(async (tx: SqlSession): Promise<void> => {
      const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_cards WHERE user_id = ? AND id = ?', [this.userId, id]);
      if (rows.length !== 1) throw new Error('Recommendation not found');
      const card = JSON.parse(rows[0].document) as IntelligenceCard;
      if (kind === 'undo' && card.state === '') return;
      const epoch = card.feedbackEpoch ?? 0;
      const action = epoch === 0 ? kind : kind + '@' + epoch.toString();
      const previous = await tx.query<IntelligenceJsonRow>('SELECT kind AS document FROM dongni_pi_feedback_requests WHERE user_id = ? AND recommendation_id = ? AND kind = ?', [this.userId, id, action]);
      if (previous.length > 0) return;
      const current = await this.currentProposal(tx, card);
      if (kind !== 'undo' && (current === undefined || Date.parse(current.expiresAt) <= Date.parse(this.clock()) ||
        Date.parse(card.proposal.expiresAt) <= Date.parse(this.clock()))) throw new Error('推荐已更新，请刷新后重试');
      const runtime = await this.runtime(new IntelligenceScopedDatabase(tx));
      await runtime.recommendations.submitFeedback({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, recommendationId: id,
        requestId: JSON.stringify(['dongni-feedback-v1', id, action]), type, occurredAt: this.clock() });
      card.state = kind === 'undo' ? '' : kind;
      card.feedbackAt = this.clock();
      if (kind === 'undo') card.feedbackEpoch = epoch + 1;
      await tx.execute('UPDATE dongni_pi_cards SET document = ? WHERE user_id = ? AND id = ?', [JSON.stringify(card), this.userId, id]);
      if (kind === 'dismissed') await this.hideSiblings(tx, card);
      await tx.execute('INSERT INTO dongni_pi_feedback_requests VALUES (?, ?, ?)', [this.userId, id, action]);
    });
    await this.refresh();
  }

  async refresh(): Promise<void> {
    this.session.assert(this.generation);
    const cards = await this.db.transaction(async (tx: SqlSession): Promise<IntelligenceCard[]> => {
      const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_cards WHERE user_id = ?', [this.userId]);
      const result: IntelligenceCard[] = [];
      const runtime = await this.runtime(new IntelligenceScopedDatabase(tx));
      const history: IntelligenceCard[] = [];
      for (const row of rows) {
        const card = JSON.parse(row.document) as IntelligenceCard;
        if (card.state.length > 0) history.push(card);
        if (card.state === 'dismissed' || card.state === 'completed' || Date.parse(card.proposal.expiresAt) <= Date.parse(this.clock())) continue;
        const current = await this.currentProposal(tx, card);
        if (current === undefined || Date.parse(current.expiresAt) <= Date.parse(this.clock())) continue;
        // A refresh may shorten this delivery, but must never renew an expired delivery ID.
        card.proposal.expiresAt = new Date(Math.min(Date.parse(card.proposal.expiresAt), Date.parse(current.expiresAt))).toISOString();
        const candidate: RecommendationCandidate = { userId: this.userId, domain: current.domain,
          recommendationType: current.scenarioId, itemKey: this.proposalKey(current), title: current.title,
          evidenceIds: current.evidenceIds, validUntil: current.expiresAt };
        if (!await runtime.isEligible(candidate, this.clock())) continue;
        result.push(card);
      }
      this.session.assert(this.generation);
      this.historyCards = history.sort((a: IntelligenceCard, b: IntelligenceCard): number => Date.parse(b.feedbackAt ?? b.createdAt) - Date.parse(a.feedbackAt ?? a.createdAt));
      return result;
    });
    this.session.assert(this.generation); this.cards = cards;
  }
  historyItems(): IntelligenceCard[] {
    try { this.session.assert(this.generation); } catch (_) { this.historyCards = []; }
    return this.historyCards.map((card: IntelligenceCard): IntelligenceCard => JSON.parse(JSON.stringify(card)) as IntelligenceCard);
  }
  items(): IntelligenceCard[] {
    try { this.session.assert(this.generation); } catch (_) { this.cards = []; }
    return this.cards.filter((card: IntelligenceCard): boolean => Date.parse(card.proposal.expiresAt) > Date.parse(this.clock()))
      .map((card: IntelligenceCard): IntelligenceCard => JSON.parse(JSON.stringify(card)) as IntelligenceCard);
  }
  /** 冷却期内的话题：用户对它给出过"不感兴趣"，且距反馈不足一个冷却窗口。撤销反馈后不再冷却。 */
  async coolingTopics(now: string): Promise<string[]> {
    return this.db.transaction<string[]>((tx: SqlSession): Promise<string[]> => this.readCoolingTopics(tx, now));
  }
  private async readCoolingTopics(tx: SqlSession, now: string): Promise<string[]> {
    const rows = await tx.query<IntelligenceJsonRow>('SELECT document FROM dongni_pi_cards WHERE user_id = ?', [this.userId]);
    const nowMs = Date.parse(now);
    const topics: string[] = [];
    for (const row of rows) {
      const card = JSON.parse(row.document) as IntelligenceCard;
      const topic = card.proposal.topic;
      if (card.state !== 'dismissed' || topic === undefined || topic.length === 0 || topics.indexOf(topic) >= 0) continue;
      const at = Date.parse(card.feedbackAt ?? card.createdAt);
      if (Number.isFinite(at) && nowMs - at < TOPIC_COOLDOWN_MS) topics.push(topic);
    }
    return topics;
  }
  /** 用户对某主题表示"不感兴趣"后，同一主题其它尚未反馈的卡片一起隐藏；撤销后在下次评估时恢复。 */
  private async hideSiblings(tx: SqlSession, dismissed: IntelligenceCard): Promise<void> {
    const topic = dismissed.proposal.topic;
    if (topic === undefined || topic.length === 0) return;
    const rows = await tx.query<IntelligenceCardRow>('SELECT id, document FROM dongni_pi_cards WHERE user_id = ?', [this.userId]);
    for (const row of rows) {
      if (row.id === dismissed.id) continue;
      const other = JSON.parse(row.document) as IntelligenceCard;
      if (other.state === '' && other.proposal.topic === topic) {
        await tx.execute('DELETE FROM dongni_pi_cards WHERE user_id = ? AND id = ?', [this.userId, row.id]);
      }
    }
  }
  dispose(): void { this.cards = []; this.historyCards = []; this.unsubscribe(); }
}
