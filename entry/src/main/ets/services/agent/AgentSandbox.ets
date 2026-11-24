import { DataManagerStorage } from '../../datamanager/DataManagerStorage';

// 路径沙箱（设计稿 §5）：resolve 按序执行显式校验，防路径逃逸；
// 读写 API 全部先过 resolve，内部委托 DataManagerStorage。
// 明确不防御：符号链接/目录联接（沙箱树全部由框架 ensureDir 创建，
// App 私有 filesDir 无用户可控 link 入口；框架不提供 symlink API）。

export class SandboxEscapeError extends Error {
  constructor(relativePath: string, rule: string) {
    super('sandbox path rejected [' + rule + ']: ' + relativePath);
    this.name = 'SandboxEscapeError';
  }
}

const DRIVE_PREFIX_PATTERN = /^[A-Za-z]:/;

export class AgentSandbox {
  readonly root: string;
  readonly memoryRoot: string;
  readonly auditRoot: string;
  readonly workspaceRoot: string;
  private storage: DataManagerStorage;

  constructor(filesDir: string, agentId: string, storage: DataManagerStorage) {
    this.storage = storage;
    this.root = AgentSandbox.normalizeRoot(storage.join(filesDir, 'agents', agentId));
    this.memoryRoot = this.root + '/memory';
    this.auditRoot = this.root + '/audit';
    this.workspaceRoot = this.root + '/workspace';
  }

  ensureBaseDirs(): void {
    this.storage.ensureDir(this.root);
    this.storage.ensureDir(this.memoryRoot);
    this.storage.ensureDir(this.auditRoot);
    this.storage.ensureDir(this.workspaceRoot);
  }

  private static normalizeRoot(path: string): string {
    let normalized = path.replace(/\\/g, '/').replace(/\/+/g, '/');
    while (normalized.length > 1 && normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /**
   * 相对路径 → 沙箱内绝对路径。任一校验失败抛 SandboxEscapeError。
   * 规则顺序与设计稿 §5 一致（规则 5 的 UNC 已被规则 3 覆盖，此处显式复核）。
   */
  resolve(relativePath: string): string {
    // 规则 1：空串或首尾空白
    if (relativePath.length === 0 || relativePath !== relativePath.trim()) {
      throw new SandboxEscapeError(relativePath, 'empty-or-untrimmed');
    }
    // 规则 2：NUL / 控制字符
    for (let i = 0; i < relativePath.length; i++) {
      if (relativePath.charCodeAt(i) < 0x20) {
        throw new SandboxEscapeError(relativePath, 'control-char');
      }
    }
    // 规则 3/5：以 / 或 \ 开头（绝对路径与 UNC）
    if (relativePath.startsWith('/') || relativePath.startsWith('\\')) {
      throw new SandboxEscapeError(relativePath, 'absolute-path');
    }
    // 规则 4：首段 Windows 盘符
    if (DRIVE_PREFIX_PATTERN.test(relativePath)) {
      throw new SandboxEscapeError(relativePath, 'drive-letter');
    }
    // 规则 6：分隔符归一 + 折叠
    let normalized = relativePath.replace(/\\/g, '/').replace(/\/+/g, '/');
    // 规则 7：按段校验
    let segments: string[] = [];
    let rawSegments = normalized.split('/');
    for (let i = 0; i < rawSegments.length; i++) {
      let segment = rawSegments[i];
      if (segment === '..') {
        throw new SandboxEscapeError(relativePath, 'parent-segment');
      }
      if (segment === '.' || segment.length === 0) {
        continue; // 剔除冗余段
      }
      segments.push(segment);
    }
    if (segments.length === 0) {
      throw new SandboxEscapeError(relativePath, 'no-effective-segment');
    }
    // 规则 8：段内冒号放行（逃逸面已被规则 3/4/7 覆盖）
    // 规则 9：拼接 + startsWith 双保险
    let result = this.root + '/' + segments.join('/');
    if (!result.startsWith(this.root + '/')) {
      throw new SandboxEscapeError(relativePath, 'prefix-assertion');
    }
    return result;
  }

  readText(relativePath: string, fallback: string = ''): string {
    return this.storage.readText(this.resolve(relativePath), fallback);
  }

  readTextForUpdate(relativePath: string): string | null {
    return this.storage.readTextForUpdate(this.resolve(relativePath));
  }

  writeText(relativePath: string, content: string): void {
    this.storage.writeText(this.resolve(relativePath), content);
  }

  readJson<T>(relativePath: string, fallback: T): T {
    return this.storage.readJson<T>(this.resolve(relativePath), fallback);
  }

  writeJsonAtomic(relativePath: string, payload: Object): void {
    this.storage.writeJsonAtomic(this.resolve(relativePath), payload);
  }

  listDir(relativePath: string): string[] {
    return this.storage.listDir(this.resolve(relativePath));
  }

  exists(relativePath: string): boolean {
    return this.storage.exists(this.resolve(relativePath));
  }

  /** 供审计/记忆直接以已校验的绝对路径操作（仅限 root 内部路径）。 */
  storageRef(): DataManagerStorage {
    return this.storage;
  }
}
