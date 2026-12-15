import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { WeightRecordStore } from './WeightRecordStore';
import type { WeightRecordPersistence } from './WeightRecordStore';
import { validateWeightMeasurement } from '../../domain/health/WeightModels';
import type { WeightChanges, WeightRecord, WeightRecordDocument, WeightSaveInput } from '../../domain/health/WeightModels';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { encodeUtf8Compat } from '../../utils/TextEncodingCompat';
import { recordOwnerKey } from '../../domain/records/RecordOwnerKey';

const HEALTH_RECORDS_DIRECTORY: string = 'health-records';
const WEIGHT_LEDGER_FILE: string = 'weights.json';
const PENDING_FILE_SUFFIX: string = '.pending';
const JSON_INDENT_SPACES: number = 2;
const WEIGHT_RECORDS_REVISION_KEY: string = 'healthWeightRecordsRevision';
const INSTANCE_KEY_SEPARATOR: string = ':';

class WeightFilePersistence implements WeightRecordPersistence {
  private readonly storage: DataManagerStorage;
  private readonly path: string;
  private readonly check: () => void;
  constructor(storage: DataManagerStorage, path: string, check: () => void) {
    this.storage = storage; this.path = path; this.check = check;
  }
  load(): WeightRecordDocument {
    this.check();
    const raw = this.storage.readTextForUpdate(this.path);
    if (raw === null) return { records: [], deletedSourceKeys: [] };
    return parseJsonCompat<WeightRecordDocument>(raw);
  }
  save(document: WeightRecordDocument, assertOperation: () => void = (): void => {}): void {
    this.check(); assertOperation();
    const temporary = this.path + PENDING_FILE_SUFFIX;
    this.storage.ensureDir(this.storage.dirname(this.path));
    this.storage.prepareExternalWrite(this.path);
    const bytes = encodeUtf8Compat(stringifyJsonCompat(document as Object, JSON_INDENT_SPACES));
    const file = fileIo.openSync(temporary, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      try {
        if (fileIo.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) throw new Error('体重记录写入不完整');
        fileIo.fsyncSync(file.fd);
      } finally { fileIo.closeSync(file); }
      this.check(); assertOperation();
      fileIo.renameSync(temporary, this.path);
      this.storage.invalidateExternalWrite(this.path);
    } catch (error) {
      try { fileIo.unlinkSync(temporary); } catch (_) {}
      throw error as Error;
    }
  }
}

/** Account-scoped weight ledger: health-records/<ownerHash>/weights.json, written serially and replaced atomically. */
export class WeightRecordService {
  private static readonly instances: Map<string, WeightRecordService> = new Map<string, WeightRecordService>();
  private readonly filesDir: string;
  private readonly check: () => void;
  private readonly store: WeightRecordStore;

  constructor(filesDir: string, storage: DataManagerStorage, scope: string, check: () => void) {
    this.filesDir = filesDir; this.check = check;
    const root = storage.join(filesDir, HEALTH_RECORDS_DIRECTORY, storage.sha256Text(scope));
    this.store = new WeightRecordStore(new WeightFilePersistence(storage, storage.join(root, WEIGHT_LEDGER_FILE), check),
      (): Date => new Date(), (): string => util.generateRandomUUID(true), check);
  }
  static forDirectory(filesDir: string): WeightRecordService {
    const identity = personalIntelligenceSession.require();
    const revision = personalIntelligenceSession.capture();
    const scope = recordOwnerKey(identity);
    const key = filesDir + INSTANCE_KEY_SEPARATOR + scope + INSTANCE_KEY_SEPARATOR + revision.toString();
    let service = WeightRecordService.instances.get(key);
    if (service === undefined) {
      service = new WeightRecordService(filesDir, new DataManagerStorage(), scope,
        (): void => personalIntelligenceSession.assert(revision, identity.subjectId));
      WeightRecordService.instances.set(key, service);
    }
    return service;
  }
  async list(): Promise<WeightRecord[]> { this.check(); return this.store.list(); }
  snapshot(): WeightRecord[] { this.check(); return this.store.list(); }

  async save(input: WeightSaveInput, cancellation?: CancellationToken): Promise<WeightRecord | null> {
    const guard = (): void => { this.check(); if (cancellation !== undefined) cancellation.throwIfCancelled(); };
    const record = await this.store.save(input, guard);
    if (record !== null) this.changed();
    return record;
  }
  async update(id: string, version: number, changes: WeightChanges, cancellation?: CancellationToken): Promise<WeightRecord> {
    const guard = (): void => { this.check(); if (cancellation !== undefined) cancellation.throwIfCancelled(); };
    const record = await this.store.update(id, version, validateWeightMeasurement(changes.kg, changes.measuredAt, changes.note), guard);
    this.changed();
    return record;
  }
  async remove(id: string, cancellation?: CancellationToken): Promise<void> {
    const guard = (): void => { this.check(); if (cancellation !== undefined) cancellation.throwIfCancelled(); };
    if (!await this.store.remove(id, guard)) throw new Error('体重记录已不存在');
    this.changed();
  }
  private changed(): void {
    AppStorage.setOrCreate<number>(WEIGHT_RECORDS_REVISION_KEY,
      (AppStorage.get<number>(WEIGHT_RECORDS_REVISION_KEY) ?? 0) + 1);
  }
}
