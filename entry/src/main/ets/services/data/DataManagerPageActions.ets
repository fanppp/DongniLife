import { MainDataLifecyclePort } from '../../ports/data/MainDataLifecyclePort';
import { ModelStreamActivity } from '../../domain/data/ModelStreamActivity';

export class DataManagerPageActions {
  private readonly data: MainDataLifecyclePort;
  constructor(data: MainDataLifecyclePort) { this.data = data; }
  isReady(): boolean { return this.data.isReady(); }
  avatarProfileUnchanged(): boolean { return this.data.isAvatarProfileSnapshotUnchanged(); }
  modelActivities(startedAt: number): ModelStreamActivity[] {
    return this.data.modelActivities(startedAt);
  }
}
