import { ModelToolCall } from '../ports/AgentPorts';

/** Canonical transcript message shared by every Agent. */
export interface AgentSessionMessage {
  role: string;
  content: string;
  imageDataUrls?: string[];
  imagePaths?: string[];
  toolCalls?: ModelToolCall[];
  toolCallId?: string;
  createdAt?: number;
  metadata?: Object;
}

export interface AgentSessionEntry {
  sequence: number;
  type: 'message' | 'compaction' | 'custom';
  createdAt: number;
  message?: AgentSessionMessage;
  payload?: Object;
}

/** Persistence boundary; implementations may be JSONL, ChatSessionStorage, or sandbox-backed. */
export interface AgentSessionStore {
  load(): Promise<AgentSessionMessage[]>;
  append(message: AgentSessionMessage): Promise<void>;
  replace(messages: AgentSessionMessage[]): Promise<void>;
}

export interface AgentSessionEvent {
  type: 'loaded' | 'entry_appended' | 'replaced' | 'compacted';
  sessionId: string;
  sequence: number;
}

export interface AgentSessionDescriptor {
  agentId: string;
  userId: string;
  namespace: string;
  sessionId: string;
  schemaVersion: number;
}
