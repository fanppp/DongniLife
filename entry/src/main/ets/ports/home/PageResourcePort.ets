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
  // 页面隐藏时的聊天处理；未提供时等同于 chatCancel。长时间运行且需要离开页面的工具（如操作手机）可借此保留对话。
  chatHide?: () => void;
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
