import fs from '@ohos.file.fs';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';

export class AtomicTextWriter {
  private static pending: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private static failedRollbacks: Set<string> = new Set<string>();

  static write(storage: DataManagerStorage, path: string, content: string): Promise<void> {
    return AtomicTextWriter.writeChecked(storage, path, content, (): boolean => true);
  }

  static writeChecked(storage: DataManagerStorage, path: string, content: string,
    check: () => boolean): Promise<void> {
    let previous = AtomicTextWriter.pending.get(path);
    let ready = previous === undefined ? Promise.resolve() : previous.catch((): void => {});
    let current = ready.then((): Promise<void> => {
      storage.invalidateExternalWrite(path);
      if (!check()) throw new Error('atomic_write_check_failed');
      return AtomicTextWriter.writeOnce(storage, path, content);
    });
    AtomicTextWriter.pending.set(path, current);
    return current.finally((): void => {
      if (AtomicTextWriter.pending.get(path) === current) AtomicTextWriter.pending.delete(path);
    });
  }

  private static writeOnce(storage: DataManagerStorage, path: string, content: string): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
      if (AtomicTextWriter.failedRollbacks.has(path)) {
        reject(new Error('atomic_rollback_unresolved'));
        return;
      }
      let parent = storage.dirname(path);
      if (parent.length > 0) storage.ensureDir(parent);
      storage.prepareExternalWrite(path);
      let atomic = new fs.AtomicFile(path);
      let started = false;
      let settled = false;
      let fail = (error: Error): void => {
        if (settled) return;
        settled = true;
        if (started) {
          try { atomic.failWrite(); }
          catch (_error) {
            AtomicTextWriter.failedRollbacks.add(path);
            error = new Error('atomic_rollback_failed');
          }
        }
        storage.invalidateExternalWrite(path);
        reject(error);
      };
      try {
        let stream = atomic.startWrite();
        started = true;
        stream.on('error', (): void => { fail(new Error('atomic_write_failed')); });
        let finish = (): void => {
          if (settled) return;
          try { atomic.finishWrite(); storage.invalidateExternalWrite(path); settled = true; resolve(); }
          catch (error) { fail(error as Error); }
        };
        if (content.length === 0) stream.end(undefined, 'utf8', finish);
        else stream.write(content, 'utf8', finish);
      } catch (error) { fail(error as Error); }
    });
  }
}
