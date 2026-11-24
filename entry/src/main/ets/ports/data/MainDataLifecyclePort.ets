import { ModelStreamActivity } from '../../datamanager/ModelStreamActivity';
import { ChatToolRegistry } from '../../utils/ChatToolRegistry';

export abstract class MainDataLifecyclePort {
  abstract initialize(filesDir: string, registry: ChatToolRegistry): void;
  abstract isReady(): boolean;
  abstract cancelSync(): void;
  abstract modelActivities(startedAt: number): ModelStreamActivity[];
  abstract shouldRemindToSync(now: number, firstOpenedAt: string): boolean;
  abstract isAvatarProfileSnapshotUnchanged(): boolean;
}
