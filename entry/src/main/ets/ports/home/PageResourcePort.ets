export interface PageResourcePort {
  hide(): void;
  dispose(): void;
  accountChanged(allowed: boolean): void;
  settleKnown(): Promise<boolean>;
  waitForPendingCleanup(): Promise<boolean>;
}

export interface PageResourceActions {
  shareHide: () => void; shareDispose: () => void; recommendationHide: () => void; recommendationDispose: () => void;
  readiness: () => void; syncInvalidate: () => void; syncDispose: () => void; mail: () => void; dataSync: () => void;
  avatar: () => void; profileCancel: () => void; profileDispose: () => void; homeCancel: () => void; homeDispose: () => void;
  chatCancel: () => void; chatDispose: () => void; chatRevoke: () => void; chatStream: () => void;
  voice: () => void; syncTimer: () => void; homeTimer: () => void; statusBar: () => void;
  avatarForeground: () => void; knockShare: () => void;
  settleChat: () => Promise<boolean>; settleSync: () => Promise<boolean>; settleAvatar: () => Promise<boolean>;
  settleVoice: () => Promise<boolean>;
  settleShare: () => Promise<boolean>;
  settleHome: () => Promise<boolean>;
  settleRecommendation: () => Promise<boolean>;
  agentCancel: () => void; agentDispose: () => void; settleAgent: () => Promise<boolean>;
  report: (phase: string, name: string, error: Error) => void;
}
