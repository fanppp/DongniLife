import { PageCleanupAction, runPageCleanup } from '../../domain/home/PageCleanup';
import { PageResourceActions, PageResourcePort } from '../../ports/home/PageResourcePort';

export class PageResourceCoordinator implements PageResourcePort {
  private readonly actions: PageResourceActions;
  private pendingSettle: Promise<boolean> | null = null;
  private lastSettleClean: boolean = true;
  constructor(actions: PageResourceActions) { this.actions = actions; }

  private run(phase: string, actions: PageCleanupAction[]): void {
    runPageCleanup(actions, (name: string, error: Error): void => this.actions.report(phase, name, error));
  }

  private async settleOne(name: string, settle: () => Promise<boolean>): Promise<boolean> {
    let failure: Error = new Error('resource_cleanup_incomplete');
    try {
      if (await settle()) return true;
    } catch (error) {
      failure = error as Error;
    }
    try { this.actions.report('settle', name, failure); } catch (_error) {}
    return false;
  }

  private async settleBatch(): Promise<boolean> {
    let results = await Promise.all([this.settleOne('chat', this.actions.settleChat),
      this.settleOne('sync', this.actions.settleSync), this.settleOne('avatar', this.actions.settleAvatar),
      this.settleOne('voice', this.actions.settleVoice), this.settleOne('share', this.actions.settleShare),
      this.settleOne('home', this.actions.settleHome), this.settleOne('recommendation', this.actions.settleRecommendation),
      this.settleOne('agent', this.actions.settleAgent)]);
    return results[0] && results[1] && results[2] && results[3] && results[4] && results[5] && results[6] && results[7];
  }

  private queueSettle(): Promise<boolean> {
    let prior = this.pendingSettle;
    let pending = prior === null ? Promise.resolve().then((): Promise<boolean> => this.settleBatch()) :
      prior.then((): Promise<boolean> => this.settleBatch());
    this.pendingSettle = pending;
    pending.then((clean: boolean): void => {
      if (this.pendingSettle === pending) {
        this.lastSettleClean = clean;
        this.pendingSettle = null;
      }
    });
    return pending;
  }

  settleKnown(): Promise<boolean> {
    if (this.pendingSettle === null) this.queueSettle();
    return this.waitForPendingCleanup();
  }

  async waitForPendingCleanup(): Promise<boolean> {
    let pending = this.pendingSettle;
    if (pending === null) return this.lastSettleClean;
    let clean = await pending;
    while (this.pendingSettle !== null && this.pendingSettle !== pending) {
      pending = this.pendingSettle;
      clean = await pending;
    }
    return clean;
  }

  hide(): void {
    let a = this.actions;
    this.queueSettle();
    this.run('hide', [
      { name: 'share-navigation', run: a.shareHide }, { name: 'recommendation', run: a.recommendationHide },
      { name: 'sync-readiness', run: a.readiness }, { name: 'sync-operation', run: a.syncInvalidate },
      { name: 'mail', run: a.mail }, { name: 'data-sync', run: a.dataSync }, { name: 'avatar', run: a.avatar },
      { name: 'profile-share', run: a.profileCancel }, { name: 'home-ai', run: a.homeCancel },
      { name: 'chat', run: a.chatHide === undefined ? a.chatCancel : a.chatHide }, { name: 'voice', run: a.voice }, { name: 'sync-timer', run: a.syncTimer },
      { name: 'agent', run: a.agentCancel },
      { name: 'status-bar', run: a.statusBar }, { name: 'home-timer', run: a.homeTimer }
    ]);
  }

  dispose(): void {
    let a = this.actions;
    this.queueSettle();
    this.run('dispose', [
      { name: 'share-navigation', run: a.shareDispose }, { name: 'sync-readiness', run: a.readiness },
      { name: 'avatar', run: a.avatar }, { name: 'recommendation', run: a.recommendationDispose },
      { name: 'profile-share-cancel', run: a.profileCancel }, { name: 'profile-share', run: a.profileDispose },
      { name: 'chat-stream', run: a.chatStream }, { name: 'home', run: a.homeDispose },
      { name: 'avatar-foreground', run: a.avatarForeground }, { name: 'sync', run: a.syncDispose },
      { name: 'mail', run: a.mail }, { name: 'data-sync', run: a.dataSync }, { name: 'chat', run: a.chatDispose },
      { name: 'sync-timer', run: a.syncTimer }, { name: 'home-timer', run: a.homeTimer },
      { name: 'voice', run: a.voice }, { name: 'knock-share', run: a.knockShare }, { name: 'agent', run: a.agentDispose }
    ]);
  }

  accountChanged(allowed: boolean): void {
    let a = this.actions;
    if (!allowed) this.queueSettle();
    this.run('account', [{ name: 'sync-readiness', run: a.readiness }]);
    if (allowed) return;
    this.run('account', [
      { name: 'sync', run: a.syncInvalidate }, { name: 'mail', run: a.mail }, { name: 'data-sync', run: a.dataSync },
      { name: 'avatar', run: a.avatar }, { name: 'profile-share', run: a.profileCancel },
      { name: 'home-ai', run: a.homeCancel }, { name: 'chat', run: a.chatCancel },
      { name: 'chat-revoke', run: a.chatRevoke }, { name: 'voice', run: a.voice }, { name: 'agent', run: a.agentCancel }
    ]);
  }
}
