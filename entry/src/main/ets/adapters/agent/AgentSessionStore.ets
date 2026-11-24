import { ChatMessage, CHAT_MESSAGE_KIND_CHAT } from '../../domain/chat/ChatSessionTypes';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AgentSessionStore as AdapterSessionStore } from './AgentAdapterTypes';
import { fileIo } from '@kit.CoreFileKit';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { AtomicTextWriter } from './AtomicTextWriter';

// 扩展 Agent 会话存储（设计稿 §4.3/D3）：沙箱内 sessions/main.json 滚动单会话。
// 会话隔离的实现点之一——每个扩展 Agent 的会话在自己的沙箱目录里，
// 与主聊天会话（ChatSessionStorage 全局命名空间）互不可见。
// 消息结构与主聊天同为 ChatMessage（D1：无转换层）；只产生 kind=chat。

const SESSION_FILE = 'sessions/main.json';
const ASSETS_DIR = 'assets';

interface AgentSessionFile {
  schemaVersion: number;
  sequence: number;
  messages: ChatMessage[];
  entries: AgentSessionPersistedEntry[];
}

interface AgentSessionPersistedEntry {
  sequence: number;
  type: string;
  createdAt: number;
  message?: ChatMessage;
  payload?: Object;
}

function emptySessionFile(): AgentSessionFile {
  return { schemaVersion: 2, sequence: 0, messages: [], entries: [] };
}

// 对齐主聊天已验证的 fileIoOpenTarget：只剥 file:/// （三斜杠=真实文件路径），
// datashare URI（file://media/...）原样保留交给 fileIo.open（系统走 URI 授权）。
// export 供评测回归（曾把 file://media 误剥成 media/ 导致 no such file）。
export function fileIoOpenTarget(uri: string): string {
  let normalized = uri.trim();
  if (normalized.startsWith('file:///')) {
    return normalized.substring('file://'.length);
  }
  return normalized;
}

function fileNameFromPath(path: string): string {
  let slashIndex = path.lastIndexOf('/');
  return slashIndex >= 0 ? path.substring(slashIndex + 1) : path;
}

export class SandboxSessionStore implements AdapterSessionStore {
  private static pending: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private sandbox: AgentSandbox;
  private idSeq: number = 0;

  constructor(sandbox: AgentSandbox) {
    this.sandbox = sandbox;
  }

  nextMessageId(prefix: string): string {
    this.idSeq += 1;
    return prefix + '-' + new Date().getTime().toString() + '-' + this.idSeq.toString();
  }

  async loadHistory(): Promise<ChatMessage[]> {
    return await this.serialize<ChatMessage[]>(async (): Promise<ChatMessage[]> => {
    let file = this.readSessionFile();
    let messages = file.messages.slice();
    // v1 files only contained messages. Normalize them into the append-only
    // envelope on first read so restart/replay keeps a stable sequence.
    if (file.schemaVersion !== 2) {
      file = this.migrateLegacyFile(file);
      await this.writeFile(file);
    }
    // 崩溃恢复（§4.1a）：加载即清洗尾部空 assistant 占位。
    while (messages.length > 0) {
      let tail = messages[messages.length - 1];
      if (tail.role === 'assistant' && tail.kind === CHAT_MESSAGE_KIND_CHAT && tail.content.trim().length === 0) {
        messages.pop();
      } else {
        break;
      }
    }
    return messages;
    });
  }

  sessionExists(): boolean {
    return true; // 扩展会话随沙箱常驻，无"会话被删"路径
  }

  /** 归档图片到沙箱 assets/（§4.4 uris 路径）。任一失败抛错=发送失败，不允许丢图照发。 */
  async adoptImages(uris: string[]): Promise<string[]> {
    let adopted: string[] = [];
    try {
    for (let i = 0; i < uris.length; i++) {
      let uri = uris[i].trim();
      if (uri.length === 0) {
        throw new Error('第' + (i + 1).toString() + '张图片路径为空');
      }
      // 文件名取自 URI 末段（datashare URI 也适用）；取不到则用时间戳兜底。
      let fileName = fileNameFromPath(uri);
      if (fileName.length === 0 || fileName.indexOf('.') < 0) {
        fileName = 'image-' + new Date().getTime().toString() + '-' + i.toString() + '.jpg';
      }
      let relative = ASSETS_DIR + '/' + this.uniqueAssetName(fileName);
      let target = this.sandbox.resolve(relative);
      await this.copyFile(uri, target);
      adopted.push('file://' + target);
    }
    return adopted;
    } catch (error) {
      await this.discardAdoptedImages(adopted);
      throw error as Error;
    }
  }

  async discardAdoptedImages(paths: string[]): Promise<void> {
    let directory = this.sandbox.resolve(ASSETS_DIR);
    let prefix = 'file://' + directory + '/';
    for (let i = 0; i < paths.length; i++) {
      if (!paths[i].startsWith(prefix)) throw new Error('invalid adopted image path');
      let name = paths[i].substring(prefix.length);
      if (name.length === 0 || name === '.' || name === '..' || name.indexOf('/') >= 0 || name.indexOf('\\') >= 0) {
        throw new Error('invalid adopted image path');
      }
      let path = this.sandbox.resolve(ASSETS_DIR + '/' + name);
      this.sandbox.storageRef().removeFile(path);
      if (this.sandbox.storageRef().exists(path)) throw new Error('adopted image cleanup failed');
    }
  }

  private uniqueAssetName(fileName: string): string {
    if (!this.sandbox.exists(ASSETS_DIR + '/' + fileName)) {
      return fileName;
    }
    let dotIndex = fileName.lastIndexOf('.');
    let baseName = dotIndex > 0 ? fileName.substring(0, dotIndex) : fileName;
    let extension = dotIndex > 0 ? fileName.substring(dotIndex) : '';
    let suffix = 1;
    while (true) {
      let candidate = baseName + '-' + suffix.toString() + extension;
      if (!this.sandbox.exists(ASSETS_DIR + '/' + candidate)) {
        return candidate;
      }
      suffix += 1;
    }
  }

  private async copyFile(sourceUri: string, targetPath: string): Promise<void> {
    this.sandbox.storageRef().ensureDir(this.sandbox.resolve(ASSETS_DIR));
    let sourceFile: fileIo.File | null = null;
    let targetFile: fileIo.File | null = null;
    let copied: boolean = false;
    try {
      // source 用 fileIoOpenTarget（datashare URI 原样、file:/// 剥前缀），系统走 URI 授权。
      sourceFile = await fileIo.open(fileIoOpenTarget(sourceUri), fileIo.OpenMode.READ_ONLY);
      targetFile = await fileIo.open(targetPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      // stat 用 fd（datashare URI 不能按路径 stat）。单次读满 size，与主聊天 copyFile 一致。
      let stat = await fileIo.stat(sourceFile.fd);
      let buffer = new ArrayBuffer(stat.size);
      await fileIo.read(sourceFile.fd, buffer);
      await fileIo.write(targetFile.fd, buffer);
      copied = true;
    } finally {
      if (targetFile !== null) {
        try {
          await fileIo.close(targetFile);
        } catch (e) {
        }
      }
      if (sourceFile !== null) {
        try {
          await fileIo.close(sourceFile);
        } catch (e) {
        }
      }
      if (!copied && targetFile !== null) {
        this.sandbox.storageRef().removeFile(targetPath);
        if (this.sandbox.storageRef().exists(targetPath)) throw new Error('adopted image cleanup failed');
      }
    }
  }

  private async persist(messages: ChatMessage[]): Promise<void> {
    let previous = this.readSessionFile();
    let entries: AgentSessionPersistedEntry[] = previous.entries === undefined ? [] : previous.entries.slice();
    let sequence = previous.sequence === undefined ? entries.length : previous.sequence;
    let aligned = entries.length === messages.length;
    if (aligned) {
      for (let i = 0; i < messages.length; i++) {
        let persisted = entries[i].message;
        if (persisted === undefined || persisted.id !== messages[i].id) {
          aligned = false;
          break;
        }
      }
    }
    if (!aligned) {
      entries = [];
    }
    while (entries.length < messages.length) {
      let message = messages[entries.length];
      sequence += 1;
      entries.push({ sequence: sequence, type: 'message',
        createdAt: message.createdAt, message: message });
    }
    let file: AgentSessionFile = { schemaVersion: 2, sequence: sequence,
      messages: messages, entries: entries };
    await this.writeFile(file);
  }

  private async writeFile(file: AgentSessionFile): Promise<void> {
    await AtomicTextWriter.write(this.sandbox.storageRef(), this.sandbox.resolve(SESSION_FILE),
      stringifyJsonCompat(file as Object, 2) + '\n');
  }

  private serialize<T>(action: () => Promise<T>): Promise<T> {
    let key = this.sandbox.resolve(SESSION_FILE);
    let previous = SandboxSessionStore.pending.get(key);
    let ready = previous === undefined ? Promise.resolve() : previous;
    let work = ready.then(action);
    let tail = work.then((): void => {}, (_error: Error): void => {});
    SandboxSessionStore.pending.set(key, tail);
    return work.finally((): void => {
      if (SandboxSessionStore.pending.get(key) === tail) SandboxSessionStore.pending.delete(key);
    });
  }

  async appendUser(message: ChatMessage): Promise<void> {
    await this.serialize<void>(async (): Promise<void> => {
    let messages = this.loadRaw();
    messages.push(message);
    await this.persist(messages);
    });
  }

  async appendAssistant(message: ChatMessage): Promise<string> {
    return await this.serialize<string>(async (): Promise<string> => {
    let messages = this.loadRaw();
    messages.push(message);
    await this.persist(messages);
    return message.id;
    });
  }

  async updateAssistant(messageId: string, content: string, trace: string[], thinking: string): Promise<void> {
    await this.serialize<void>(async (): Promise<void> => {
    let messages = this.loadRaw();
    for (let i = 0; i < messages.length; i++) {
      if (messages[i].id === messageId) {
        messages[i].content = content;
        messages[i].trace = trace.slice();
        messages[i].thinkingContent = thinking;
        break;
      }
    }
    await this.persist(messages);
    });
  }

  async deleteMessage(messageId: string): Promise<void> {
    await this.serialize<void>(async (): Promise<void> => {
    let messages = this.loadRaw().filter((item: ChatMessage): boolean => item.id !== messageId);
    await this.persist(messages);
    });
  }

  async clear(): Promise<void> {
    await this.serialize<void>(async (): Promise<void> => { await this.persist([]); });
  }

  // 原样加载（不清洗占位）：写路径要看见自己刚 append 的占位。
  private loadRaw(): ChatMessage[] {
    let file = this.readSessionFile();
    return file.messages.slice();
  }

  private readSessionFile(): AgentSessionFile {
    let content = this.sandbox.readTextForUpdate(SESSION_FILE);
    if (content === null) return emptySessionFile();
    let file: AgentSessionFile | null = null;
    try { file = parseJsonCompat<AgentSessionFile | null>(content); }
    catch (_error) { throw new Error('agent session is unreadable'); }
    if (file === null || !Array.isArray(file.messages)) throw new Error('agent session is unreadable');
    if (file.schemaVersion !== undefined && file.schemaVersion !== 1 && file.schemaVersion !== 2) {
      throw new Error('unsupported agent session version');
    }
    if (file.schemaVersion === 2 && (!Array.isArray(file.entries) || !Number.isSafeInteger(file.sequence) || file.sequence < 0)) {
      throw new Error('agent session is unreadable');
    }
    return file;
  }

  private migrateLegacyFile(file: AgentSessionFile): AgentSessionFile {
    let messages = file.messages === undefined ? [] : file.messages.slice();
    let entries: AgentSessionPersistedEntry[] = [];
    for (let i = 0; i < messages.length; i++) {
      entries.push({ sequence: i + 1, type: 'message', createdAt: messages[i].createdAt,
        message: messages[i] });
    }
    return { schemaVersion: 2, sequence: entries.length, messages: messages, entries: entries };
  }
}
