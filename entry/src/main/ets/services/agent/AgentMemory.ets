import { AgentSandbox } from './AgentSandbox';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';
export { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';

// 单 agent 记忆（设计稿 §6）：每 agent 一个进程内串行写队列；
// add/remove 的 Promise resolve 即代表持久化完成；
// list() 为实例级 read-your-writes，不承诺跨实例/崩溃可见。

export interface AgentMemoryFile {
  entries: AgentMemoryEntry[];
}

const MEMORY_FILE_RELATIVE_PATH = 'memory/memory.json';
const DEFAULT_PROMPT_DIGEST_ENTRIES = 20;

function emptyMemoryFile(): AgentMemoryFile {
  return { entries: [] };
}

export class AgentMemory {
  private sandbox: AgentSandbox;
  private entries: AgentMemoryEntry[] = [];
  private loaded: boolean = false;
  private seq: number = 0;
  private writeChain: Promise<void> = Promise.resolve();

  constructor(sandbox: AgentSandbox) {
    this.sandbox = sandbox;
  }

  private ensureLoaded(): void {
    if (this.loaded) {
      return;
    }
    let file = this.sandbox.readJson<AgentMemoryFile>(MEMORY_FILE_RELATIVE_PATH, emptyMemoryFile());
    this.entries = file.entries.slice();
    this.loaded = true;
  }

  private enqueue(op: () => Promise<void>): Promise<void> {
    // 串行写队列：整段「读-改-原子写」排在链尾；op 内 catch 防链断。
    let next = this.writeChain.then(async (): Promise<void> => {
      try {
        await op();
      } catch (e) {
        // 持久化失败向本次调用的 Promise 传播（reject），但不毒化后续队列。
        throw e as Error;
      }
    });
    // 链上吞掉错误，保证后续 op 仍能执行；错误由 next 交给当次调用者。
    this.writeChain = next.catch((): void => {});
    return next;
  }

  async add(text: string, source: string): Promise<AgentMemoryEntry> {
    let trimmed = text.trim();
    if (trimmed.length === 0) {
      throw new Error('memory entry text must not be empty');
    }
    this.seq += 1;
    let entry: AgentMemoryEntry = {
      id: 'm-' + Date.now().toString() + '-' + this.seq.toString(),
      text: trimmed,
      createdAt: new Date().toISOString(),
      source: source
    };
    await this.enqueue(async (): Promise<void> => {
      this.ensureLoaded();
      this.entries.push(entry);
      let file: AgentMemoryFile = { entries: this.entries.slice() };
      this.sandbox.writeJsonAtomic(MEMORY_FILE_RELATIVE_PATH, file as Object);
    });
    return entry;
  }

  async remove(id: string): Promise<boolean> {
    let removedHolder: boolean[] = [false];
    await this.enqueue(async (): Promise<void> => {
      this.ensureLoaded();
      let before = this.entries.length;
      this.entries = this.entries.filter((entry: AgentMemoryEntry): boolean => entry.id !== id);
      removedHolder[0] = this.entries.length < before;
      if (removedHolder[0]) {
        let file: AgentMemoryFile = { entries: this.entries.slice() };
        this.sandbox.writeJsonAtomic(MEMORY_FILE_RELATIVE_PATH, file as Object);
      }
    });
    return removedHolder[0];
  }

  /** 实例级快照（read-your-writes）；未加载时从磁盘加载。 */
  list(): AgentMemoryEntry[] {
    this.ensureLoaded();
    return this.entries.slice();
  }

  promptDigest(maxEntries: number = DEFAULT_PROMPT_DIGEST_ENTRIES): string {
    let entries = this.list();
    if (entries.length === 0) {
      return '';
    }
    let start = Math.max(0, entries.length - maxEntries);
    let lines: string[] = [];
    for (let i = start; i < entries.length; i++) {
      lines.push('- ' + entries[i].text);
    }
    return lines.join('\n');
  }
}
