// 事件日志的文件载体（平台层）：按身份分区、原子写入。只依赖宿主的文件存储，不进入 Node 集成测试的加载路径；
// Data Core 本身只依赖 PiJournalStore 端口。

import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import type { PiJournalStore } from './datacore/PiEventJournal';

export function piEventJournalPath(storage: DataManagerStorage, filesDir: string, ownerScope: string): string {
  return storage.join(filesDir, 'intelligence', storage.sha256Text(ownerScope), 'event-journal.json');
}

export class PiFileJournalStore implements PiJournalStore {
  private readonly storage: DataManagerStorage;
  private readonly path: string;

  constructor(storage: DataManagerStorage, path: string) {
    this.storage = storage;
    this.path = path;
  }

  load(): string { return this.storage.readText(this.path, ''); }

  save(content: string): void {
    this.storage.ensureDir(this.storage.dirname(this.path));
    this.storage.writeTextAtomic(this.path, content);
  }
}
