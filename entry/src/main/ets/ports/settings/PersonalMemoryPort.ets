// 个人记忆页面的端口：页面与 ViewModel 只认识这些类型，不接触 PersonalIntelligence HAR 或运行时。

export interface PersonalMemoryItem {
  memoryId: string;
  memoryType: string;
  domain: string;
  content: string;
  confirmation: string;
  sensitivity: string;
  allowedPurposes: string[];
  /** ISO 时间；为空字符串表示长期有效。 */
  validUntil: string;
  evidenceCount: number;
  /** 记忆开始有效的时间（ISO）。 */
  validFrom: string;
}

export interface PersonalMemoryPendingItem {
  candidateId: string;
  memoryType: string;
  domain: string;
  content: string;
  evidenceCount: number;
}

export interface PersonalMemoryGoalItem {
  goalId: string;
  domain: string;
  title: string;
  status: string;
  startAt: string;
  targetAt: string;
  evidenceCount: number;
}

export interface PersonalMemoryEvidenceItem {
  sourceId: string;
  available: boolean;
}

export interface PersonalMemorySnapshot {
  /** 记忆服务是否可用；不可用时 message 说明原因。 */
  available: boolean;
  message: string;
  memories: PersonalMemoryItem[];
  pending: PersonalMemoryPendingItem[];
  goals: PersonalMemoryGoalItem[];
}

export interface PersonalMemoryPort {
  load(): Promise<PersonalMemorySnapshot>;
  confirm(candidateId: string): Promise<void>;
  reject(candidateId: string): Promise<void>;
  /** 不再记住某条结论：同一条结论不会由同一组证据自动恢复。 */
  forget(memoryId: string): Promise<void>;
  evidence(memoryId: string): Promise<PersonalMemoryEvidenceItem[]>;
}
