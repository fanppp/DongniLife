// 主动决策审计（docs/PersonalIntelligenceLoopArchitecture.md §8.4 / §12.1）。
// 每次评估都留下一条可查询的记录：策略、阶段、原因码、分值与证据数量。
// 不记录标题、描述、证据原文或模型内部推理，保证决策可解释且不过度复制个人数据。
// shadow 模式的领域策略依赖这些记录做上线前的对照评估。

import type { SqlDatabase, SqlSession } from '@personal-intelligence/core';
import type { PiEvaluationResult } from './contracts/PiContractTypes';

/** 每个用户保留的最近决策记录数，超出后丢弃最旧的记录。 */
export const PI_DECISION_RETENTION: number = 500;

export interface PiDecisionRecord {
  id: string;
  at: string;
  strategyId: string;
  strategyKind: string;
  domain: string;
  stage: string;
  reason: string;
  shadow: boolean;
  /** 通过全部阶段并交给投递；不代表一定新投递了一张卡片。 */
  passed: boolean;
  intentScore: number;
  utility: number;
  relevance: number;
  confidence: number;
  urgency: number;
  timing: number;
  interruptionCost: number;
  evidenceCount: number;
}

interface PiDecisionRow { document: string; }

export class PiDecisionLog {
  private readonly db: SqlDatabase;
  private readonly userId: string;
  private readonly nextId: () => string;
  private readonly clock: () => string;

  private constructor(db: SqlDatabase, userId: string, nextId: () => string, clock: () => string) {
    this.db = db; this.userId = userId; this.nextId = nextId; this.clock = clock;
  }

  static async open(db: SqlDatabase, userId: string, nextId: () => string,
    clock: () => string): Promise<PiDecisionLog> {
    await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_decisions (user_id TEXT NOT NULL, id TEXT NOT NULL, ' +
      'at TEXT NOT NULL, document TEXT NOT NULL, PRIMARY KEY (user_id, id))', []);
    return new PiDecisionLog(db, userId, nextId, clock);
  }

  async record(result: PiEvaluationResult, passed: boolean): Promise<void> {
    const candidate = result.candidate;
    const record: PiDecisionRecord = { id: this.nextId(), at: this.clock(), strategyId: candidate.strategyId,
      strategyKind: candidate.strategyKind, domain: candidate.domain, stage: result.stage, reason: result.reason,
      shadow: result.shadow, passed: passed, intentScore: candidate.intentScore, utility: result.scores.utility,
      relevance: result.scores.relevance, confidence: result.scores.confidence, urgency: result.scores.urgency,
      timing: result.scores.timing, interruptionCost: result.scores.interruptionCost,
      evidenceCount: candidate.evidenceIds.length };
    const userId = this.userId;
    const retention = PI_DECISION_RETENTION;
    await this.db.transaction(async (tx: SqlSession): Promise<void> => {
      await tx.execute('INSERT INTO dongni_pi_decisions VALUES (?, ?, ?, ?)', [userId, record.id, record.at,
        JSON.stringify(record)]);
      await tx.execute('DELETE FROM dongni_pi_decisions WHERE user_id = ? AND id NOT IN (SELECT id FROM ' +
        'dongni_pi_decisions WHERE user_id = ? ORDER BY at DESC, id DESC LIMIT ?)', [userId, userId, retention]);
    });
  }

  /** 最近的决策记录，按时间倒序。 */
  async recent(limit: number): Promise<PiDecisionRecord[]> {
    const rows = await this.db.query<PiDecisionRow>('SELECT document FROM dongni_pi_decisions WHERE user_id = ? ' +
      'ORDER BY at DESC, id DESC LIMIT ?', [this.userId, Math.max(1, Math.min(Math.floor(limit), PI_DECISION_RETENTION))]);
    const records: PiDecisionRecord[] = [];
    for (let i = 0; i < rows.length; i++) records.push(JSON.parse(rows[i].document) as PiDecisionRecord);
    return records;
  }
}
