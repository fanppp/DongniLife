import { StartupConsentCallbacks } from '../../ports/data/StartupConsentPort';

export interface HomeStartupCallbacks {
  isCurrent: () => boolean;
  isAllowed: () => boolean;
  ready: () => void;
  refreshSuggestions: () => Promise<void>;
  refreshComfort: () => Promise<void>;
}

export interface StartupConsentAvailability {
  visible: boolean;
  hasFilesDir: boolean;
  onboarding: boolean;
  reminderVisible: boolean;
  syncing: boolean;
  syncFailed: boolean;
  reminderRequested: boolean;
  servicesReady: boolean;
  dataReady: boolean;
}

export interface StartupConsentLifecycle {
  isCurrent: () => boolean;
  foregroundEpoch: () => number;
  canPublish: () => boolean;
  lifecycleChanged: () => boolean;
  retry: () => void;
  reminder: () => void;
  failed: () => void;
}

export class HomeStartupViewModel {
  private autoStarted: boolean = false;
  private readyValue: boolean = false;
  private consentEpoch: number = -1;
  private consentPending: boolean = false;
  private consentGeneration: number = 0;
  private readonly consentRunner: ((callbacks: StartupConsentCallbacks, isCurrent: () => boolean) => Promise<void>) | null;

  constructor(consentRunner: ((callbacks: StartupConsentCallbacks, isCurrent: () => boolean) => Promise<void>) | null = null) {
    this.consentRunner = consentRunner;
  }

  runConsent(callbacks: StartupConsentCallbacks, isCurrent: () => boolean): Promise<void> {
    if (this.consentRunner === null) throw new Error('Startup consent is not configured');
    return this.consentRunner(callbacks, isCurrent);
  }

  resetAutoStart(): void { this.autoStarted = false; }
  servicesReady(): boolean { return this.readyValue; }
  hide(): void { this.readyValue = false; }

  beginConsent(epoch: number, availability: StartupConsentAvailability): boolean {
    if (!availability.visible || !availability.hasFilesDir || availability.onboarding ||
      availability.reminderVisible || availability.syncing || availability.syncFailed ||
      availability.reminderRequested || !availability.servicesReady || !availability.dataReady ||
      this.consentPending || this.consentEpoch === epoch) return false;
    this.consentEpoch = epoch;
    this.consentPending = true;
    return true;
  }

  finishConsent(epoch: number, lifecycleChanged: boolean): string {
    this.consentEpoch = lifecycleChanged ? -1 : epoch;
    this.consentPending = false;
    return lifecycleChanged ? 'retry' : 'reminder';
  }

  resetConsent(): void {
    this.consentGeneration++;
    this.consentEpoch = -1;
    this.consentPending = false;
  }

  async requestConsent(epoch: number, availability: StartupConsentAvailability, callbacks: StartupConsentCallbacks,
    lifecycle: StartupConsentLifecycle): Promise<void> {
    if (!this.beginConsent(epoch, availability)) return;
    let generation = this.consentGeneration;
    try {
      await this.runConsent(callbacks, (): boolean =>
        generation === this.consentGeneration && lifecycle.isCurrent());
    } catch (_error) {
      if (generation === this.consentGeneration) lifecycle.failed();
    } finally {
      if (generation !== this.consentGeneration) return;
      let publish = lifecycle.canPublish();
      let next = this.finishConsent(lifecycle.foregroundEpoch(), publish && lifecycle.lifecycleChanged());
      if (publish) {
        if (next === 'retry') lifecycle.retry();
        else lifecycle.reminder();
      }
    }
  }

  async start(callbacks: HomeStartupCallbacks): Promise<void> {
    await Promise.resolve();
    if (!callbacks.isCurrent()) return;
    this.readyValue = true;
    callbacks.ready();
    if (!callbacks.isCurrent() || !callbacks.isAllowed() || this.autoStarted) return;
    this.autoStarted = true;
    let suggestions = callbacks.refreshSuggestions();
    if (!callbacks.isCurrent()) { await suggestions; return; }
    await Promise.all([suggestions, callbacks.refreshComfort()]);
  }
}
