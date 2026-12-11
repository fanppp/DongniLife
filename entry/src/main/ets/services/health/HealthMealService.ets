import { fileIo } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { MealAttachment, MealDraft, MealFood, MealRecord, mealCategoryLabel } from '../../domain/health/MealModels';
import { MealDuplicateMatch, validateMealDraft } from '../../domain/health/MealPolicies';
import { MealRecordStore, MealRecordDocument, MealRecordPersistence, LegacyMealEntry } from './MealRecordStore';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { duplicateRecordConfirmation } from '../records/DuplicateRecordConfirmation';
import { DuplicateRecordPreview } from '../../domain/records/DuplicateRecordModels';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { recTimeSlotOf } from '../../recommend/RecTime';
import { recordOwnerKey } from '../../domain/records/RecordOwnerKey';
import { encodeUtf8Compat } from '../../utils/TextEncodingCompat';
import type { HealthMealRecordObserver } from '../../domain/health/HealthMealRecordObserver';

interface HealthLegacyMemory { entries: AgentMemoryEntry[]; }

class MealFilePersistence implements MealRecordPersistence {
  private readonly storage: DataManagerStorage;
  private readonly path: string;
  private readonly check: () => void;
  constructor(storage: DataManagerStorage, path: string, check: () => void) {
    this.storage = storage; this.path = path; this.check = check;
  }
  load(): MealRecordDocument {
    this.check();
    const raw = this.storage.readTextForUpdate(this.path);
    if (raw === null) return { records: [], deletedSourceKeys: [] };
    // A corrupt existing document must never be treated as an empty history.
    return parseJsonCompat<MealRecordDocument>(raw);
  }
  save(document: MealRecordDocument, assertOperation: () => void = (): void => {}): void {
    this.check(); assertOperation();
    const temporary = this.path + '.pending';
    this.storage.ensureDir(this.storage.dirname(this.path));
    this.storage.prepareExternalWrite(this.path);
    const bytes = encodeUtf8Compat(stringifyJsonCompat(document as Object, 2));
    const file = fileIo.openSync(temporary, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      try {
        if (fileIo.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) throw new Error('用餐记录写入不完整');
        fileIo.fsyncSync(file.fd);
      } finally { fileIo.closeSync(file); }
      this.check(); assertOperation();
      // Rename over the old file in one operation; never truncate or unlink the current history.
      fileIo.renameSync(temporary, this.path);
      this.storage.invalidateExternalWrite(this.path);
    } catch (error) {
      try { fileIo.unlinkSync(temporary); } catch (_) {}
      throw error as Error;
    }
  }
}

/** Shared by health tools, share actions and editable history; images outlive chat sessions. */
export class HealthMealService {
  private static readonly instances: Map<string, HealthMealService> = new Map<string, HealthMealService>();
  /** 餐食记录变化的下游观察者：由组合根在装配时登记，默认没有；餐食存储本身不依赖认知链路。 */
  private static observer: HealthMealRecordObserver | undefined = undefined;
  static observe(observer: HealthMealRecordObserver | undefined): void { HealthMealService.observer = observer; }
  private readonly storage: DataManagerStorage;
  private readonly root: string;
  private readonly filesDir: string;
  private readonly check: () => void;
  private readonly store: MealRecordStore;
  private migration: Promise<void> | undefined;
  private readonly pendingAssets: Map<string, number> = new Map<string, number>();
  private migrateLegacy: boolean;

  constructor(filesDir: string, storage: DataManagerStorage, scope: string, check: () => void, migrateLegacy: boolean = false) {
    this.filesDir = filesDir; this.storage = storage; this.check = check; this.migrateLegacy = migrateLegacy;
    this.root = storage.join(filesDir, 'health-records', storage.sha256Text(scope));
    this.store = new MealRecordStore(new MealFilePersistence(storage, storage.join(this.root, 'meals.json'), check),
      (): Date => new Date(), (): string => util.generateRandomUUID(true), check,
      (item: MealAttachment): MealAttachment => this.relocateMergedAttachment(item));
  }
  static forDirectory(filesDir: string): HealthMealService {
    const identity = personalIntelligenceSession.require();
    const revision = personalIntelligenceSession.capture();
    const scope = recordOwnerKey(identity);
    const key = filesDir + ':' + scope + ':' + revision.toString();
    let service = HealthMealService.instances.get(key);
    if (service !== undefined) return service;
    const storage = new DataManagerStorage();
    service = new HealthMealService(filesDir, storage, scope,
      (): void => personalIntelligenceSession.assert(revision, identity.subjectId));
    HealthMealService.instances.set(key, service);
    return service;
  }
  /** Call only after the existing legacy-data ownership guard succeeds. */
  static authorizeLegacyMigration(filesDir: string): void {
    const service = HealthMealService.forDirectory(filesDir);
    if (!service.migrateLegacy) { service.migrateLegacy = true; service.migration = undefined; }
  }
  /**
   * 身份漂移修复：把本机其它身份分区的餐食记录并进当前分区，然后删除旧分区。
   * 只认华为账号后，任何非当前分区都是历史孤儿（免登录设备身份留下的），合并后即清理，
   * 否则目录会一直"多份"。按 id/sourceKey/内容去重，删除标记跨分区生效，图片随迁。
   */
  async mergeOtherPartitions(): Promise<number> {
    this.check();
    const parent = this.storage.dirname(this.root);
    const currentName = this.storage.basename(this.root);
    const stale: string[] = [];
    const others: MealRecordDocument[] = [];
    for (const name of this.storage.listDir(parent)) {
      if (name === currentName || !/^[a-f0-9]{64}$/.test(name)) continue;
      const path = this.storage.join(parent, name, 'meals.json');
      const raw = this.storage.readTextForUpdate(path);
      if (raw === null || raw.length === 0) continue;
      try { others.push(parseJsonCompat<MealRecordDocument>(raw)); stale.push(this.storage.join(parent, name)); }
      catch (_) { /* 损坏的旧分区跳过，不影响当前分区 */ }
    }
    if (others.length === 0) return 0;
    const result = await this.store.mergePartitions(others);
    if (result.imported > 0) this.changed();
    // 合并成功落盘后才删旧目录；删除失败不影响已合并的数据。
    for (const dir of stale) this.storage.removeTree(dir);
    return result.imported;
  }
  private relocateMergedAttachment(item: MealAttachment): MealAttachment {
    const prefix = 'file://';
    const target = this.storage.join(this.root, 'images', item.hash + '.jpg');
    if (!item.path.startsWith(prefix) || !/^[a-f0-9]{64}$/.test(item.hash)) return { path: item.path, hash: item.hash };
    const source = item.path.substring(prefix.length);
    if (source === target) return { path: item.path, hash: item.hash };
    try {
      if (!this.storage.exists(target)) {
        const bytes = this.readImageBytes(source);
        if (bytes !== null) this.storage.writeBytesAtomic(target, bytes);
      }
      if (this.storage.exists(target)) return { path: prefix + target, hash: item.hash };
    } catch (_) { /* 复制失败保留原路径，记录本身不丢 */ }
    return { path: item.path, hash: item.hash };
  }
  private readImageBytes(path: string): Uint8Array | null {
    try {
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const size = fileIo.statSync(file.fd).size;
        if (size <= 0 || size > 20000000) return null;
        const buffer = new ArrayBuffer(size);
        if (fileIo.readSync(file.fd, buffer) !== size) return null;
        return new Uint8Array(buffer);
      } finally { fileIo.closeSync(file); }
    } catch (_) { return null; }
  }
  private async ready(): Promise<void> {
    this.check();
    if (this.migration === undefined) this.migration = this.importLegacy().catch((error: Error): void => {
      this.migration = undefined; throw error;
    });
    await this.migration; this.check();
    const imageRoot = this.storage.join(this.root, 'images');
    this.cleanupAssets(this.storage.listDir(imageRoot).filter((name: string): boolean => /^[a-f0-9]{64}\.jpg$/.test(name))
      .map((name: string): MealAttachment => ({ path: 'file://' + imageRoot + '/' + name, hash: name.substring(0, 64) })));
  }
  private async importLegacy(): Promise<void> {
    if (!this.migrateLegacy) return;
    const memory = this.storage.readJson<HealthLegacyMemory>(this.storage.join(this.filesDir, 'agents', 'health', 'memory', 'memory.json'), { entries: [] });
    const entries: LegacyMealEntry[] = [];
    for (const entry of memory.entries) {
      if (!entry.text.startsWith('用户用餐记录：') || !Number.isFinite(Date.parse(entry.createdAt))) continue;
      const matched = /吃了\s*(.+?)(?:[（(]来源|$)/.exec(entry.text);
      if (matched === null || matched[1].trim().length === 0) continue;
      const category = /早[餐饭]/.test(entry.text) ? 'breakfast' : /午[餐饭]/.test(entry.text) ? 'lunch' :
        /晚[餐饭]/.test(entry.text) ? 'dinner' : /夜宵|宵夜/.test(entry.text) ? 'late' : recTimeSlotOf(new Date(entry.createdAt));
      const foods = matched[1].split(/[、,，;；]/).filter((name: string): boolean => name.trim().length > 0)
        .map((name: string): MealFood => ({ name: name.trim(), portion: '', nutritionSource: 'unknown' }));
      if (foods.length === 0) continue;
      const draft: MealDraft = { category: category === 'non-meal' ? 'snack' : category,
        eatenAt: entry.createdAt, foods, attachments: [], source: 'legacy', sourceKey: 'legacy:' + entry.id,
        notes: '由旧记录迁移，用餐时间暂按原记录时间，请核对。原文：' + entry.text };
      try { entries.push({ id: entry.id, createdAt: entry.createdAt, draft: validateMealDraft(draft) }); }
      catch (_) { /* Preserve unstructured source text when it cannot be migrated honestly. */ }
    }
    await this.store.migrate(entries);
  }
  async list(): Promise<MealRecord[]> { await this.ready(); return this.store.list(); }
  snapshot(): MealRecord[] { this.check(); return this.store.list(); }

  async save(draft: MealDraft, imageUris: string[] = [], dataUrls: string[] = [], updateId?: string,
    cancellation?: CancellationToken): Promise<MealRecord | null> {
    await this.ready();
    const guard = (): void => { this.check(); if (cancellation !== undefined) cancellation.throwIfCancelled(); };
    guard();
    const old = updateId === undefined ? null : this.store.get(updateId);
    // Existing refs may only come from this record; tools cannot attach arbitrary paths.
    const retained = draft.attachments.map((attachment: MealAttachment): MealAttachment => {
      if (old === null || !old.attachments.some((item: MealAttachment): boolean => item.path === attachment.path && item.hash === attachment.hash)) {
        throw new Error('附件不属于当前用餐记录');
      }
      return { path: attachment.path, hash: attachment.hash };
    });
    const staged: MealAttachment[] = [];
    try {
      const inputs = imageUris.length > 0 ? imageUris : dataUrls;
      if (inputs.length + retained.length > 12) throw new Error('每餐最多保存12张图片');
      for (const input of inputs) { guard(); staged.push(this.adoptImage(input)); }
      const input: MealDraft = { category: draft.category, eatenAt: draft.eatenAt, foods: draft.foods,
        attachments: retained.concat(staged), source: draft.source, sourceKey: draft.sourceKey, notes: draft.notes };
      const record = await this.store.save(input, async (matches: MealDuplicateMatch[]): Promise<boolean> => {
        guard();
        const previews: DuplicateRecordPreview[] = matches.map((match: MealDuplicateMatch): DuplicateRecordPreview => ({
          id: match.record.id, title: match.record.foods.map((food: MealFood): string => food.name).join('、'),
          detail: mealCategoryLabel(match.record.category) + ' · ' + new Date(match.record.eatenAt).toLocaleString(), recordedAt: match.record.createdAt,
          imagePaths: match.record.attachments.map((attachment: MealAttachment): string => attachment.path), reason: match.reason }));
        const approved = await duplicateRecordConfirmation.request({ title: '可能重复记录', matches: previews }, cancellation);
        guard(); return approved;
      }, updateId, guard);
      guard();
      if (record !== null) {
        // 下游观察者据此发布规范事件（记录 ID 即幂等键，重复确认不会生成重复事件）。
        const observer = HealthMealService.observer;
        if (observer !== undefined) await observer.saved(this.filesDir, record, updateId !== undefined);
        this.changed();
      }
      return record;
    } finally {
      for (const asset of staged) this.releaseAsset(asset);
      if (old !== null) this.cleanupAssets(old.attachments);
    }
  }
  async remove(id: string, cancellation?: CancellationToken): Promise<void> {
    await this.ready(); const old = this.store.get(id);
    const guard = (): void => { this.check(); cancellation?.throwIfCancelled(); };
    if (!await this.store.remove(id, guard)) throw new Error('用餐记录已不存在');
    if (old !== null) this.cleanupAssets(old.attachments);
    // 下游观察者据此撤回该餐食的来源：关联的情景记忆随之失效。
    const observer = HealthMealService.observer;
    if (observer !== undefined) await observer.removed(this.filesDir, id);
    this.changed();
  }
  private changed(): void {
    AppStorage.setOrCreate<number>('healthMealRecordsRevision', (AppStorage.get<number>('healthMealRecordsRevision') ?? 0) + 1);
  }
  private adoptImage(uri: string): MealAttachment {
    let bytes: Uint8Array;
    if (uri.startsWith('data:image/')) {
      const match = /^data:image\/(jpeg|png|webp);base64,([A-Za-z0-9+/=\r\n]+)$/.exec(uri);
      if (match === null || uri.length > 28000000) throw new Error('图片内容格式或大小无效');
      bytes = new util.Base64Helper().decodeSync(match[2]);
    } else {
      const file = fileIo.openSync(uri.startsWith('file:///') ? uri.substring(7) : uri, fileIo.OpenMode.READ_ONLY);
      try {
        const size = fileIo.statSync(file.fd).size;
        if (size <= 0 || size > 20000000) throw new Error('图片大小必须在20MB以内');
        const buffer = new ArrayBuffer(size);
        if (fileIo.readSync(file.fd, buffer) !== size) throw new Error('读取图片不完整');
        bytes = new Uint8Array(buffer);
      } finally { fileIo.closeSync(file); }
    }
    if (bytes.length === 0 || bytes.length > 20000000) throw new Error('图片大小无效');
    const hash = cryptoFramework.createMd('SHA256'); hash.updateSync({ data: bytes });
    const fingerprint = Array.from(hash.digestSync().data).map((item: number): string => item.toString(16).padStart(2, '0')).join('');
    const path = this.storage.join(this.root, 'images', fingerprint + '.jpg');
    if (!this.storage.exists(path)) this.storage.writeBytesAtomic(path, bytes);
    const image: MealAttachment = { path: 'file://' + path, hash: fingerprint };
    this.pendingAssets.set(image.path, (this.pendingAssets.get(image.path) ?? 0) + 1);
    return image;
  }
  private releaseAsset(asset: MealAttachment): void {
    const count = (this.pendingAssets.get(asset.path) ?? 1) - 1;
    if (count > 0) this.pendingAssets.set(asset.path, count); else this.pendingAssets.delete(asset.path);
    this.cleanupAssets([asset]);
  }
  private cleanupAssets(assets: MealAttachment[]): void {
    // If the account became invalid, leave cleanup to a later authorized operation.
    let records: MealRecord[];
    try { records = this.store.list(); } catch (_) { return; }
    for (const asset of assets) {
      if (this.pendingAssets.has(asset.path) || records.some((record: MealRecord): boolean => record.attachments.some((item: MealAttachment): boolean => item.path === asset.path))) continue;
      const prefix = 'file://' + this.storage.join(this.root, 'images') + '/';
      if (asset.path.startsWith(prefix) && /^[a-f0-9]{64}\.jpg$/.test(asset.path.substring(prefix.length))) this.storage.removeFile(asset.path.substring(7));
    }
  }
}

personalIntelligenceSession.onInvalidate((): void => { duplicateRecordConfirmation.cancelAll(); });
