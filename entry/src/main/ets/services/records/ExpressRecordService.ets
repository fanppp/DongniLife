import { fileIo as fs } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { DuplicateRecordCancellation, DuplicateRecordRequest } from '../../domain/records/DuplicateRecordModels';
import { ExpressRecord, ExpressRecordDraft } from '../../domain/records/ExpressRecordPolicy';
import { RecSignals } from '../../recommend/RecSignals';
import { DuplicateRecordConfirmation, duplicateRecordConfirmation } from './DuplicateRecordConfirmation';
import { ExpressRecordPersistence, ExpressRecordSaveResult, ExpressRecordStore } from './ExpressRecordStore';

const EXPRESS_ATTACHMENT_LIMIT = 32 * 1024 * 1024;
const EXPRESS_ATTACHMENT_DIR = 'recommend/express-images';

class ExpressRecordImage {
  bytes: Uint8Array;
  hash: string;

  constructor(bytes: Uint8Array, hash: string) {
    this.bytes = bytes;
    this.hash = hash;
  }
}

export class ExpressRecordService {
  private filesDir: string;
  private storage: DataManagerStorage;
  private ownerKey: string;
  private confirmation: DuplicateRecordConfirmation;

  constructor(filesDir: string, storage: DataManagerStorage, ownerKey: string = '',
    confirmation: DuplicateRecordConfirmation = duplicateRecordConfirmation) {
    this.filesDir = filesDir;
    this.storage = storage;
    this.ownerKey = ownerKey;
    this.confirmation = confirmation;
  }

  static dataDirectory(filesDir: string, storage: DataManagerStorage, ownerKey: string): string {
    return ownerKey.length === 0 ? filesDir : storage.join(filesDir, 'express-records', storage.sha256Text(ownerKey));
  }

  /** Caller must establish that this account owns the former shared store before importing it. */
  static importLegacy(filesDir: string, storage: DataManagerStorage, ownerKey: string): void {
    if (ownerKey.length === 0) { return; }
    const directory = ExpressRecordService.dataDirectory(filesDir, storage, ownerKey);
    new RecSignals(directory, storage).importLegacyExpress(new RecSignals(filesDir, storage), ownerKey, Date.now());
  }

  async save(draft: ExpressRecordDraft, isCurrent: () => boolean = (): boolean => true,
    cancellation?: DuplicateRecordCancellation): Promise<ExpressRecordSaveResult> {
    if (!isCurrent() || cancellation?.isCancelled === true) { return { status: 'cancelled', id: '' }; }
    const signals = new RecSignals(ExpressRecordService.dataDirectory(this.filesDir, this.storage, this.ownerKey), this.storage);
    const existing = signals.readExpressHistory(this.ownerKey)
      .find((record: ExpressRecord): boolean => record.sourceKey === draft.sourceKey);
    if (existing !== undefined) { return { status: 'existing', id: existing.id }; }
    const image = this.readImage(draft.imagePath ?? '');
    const pending: ExpressRecordDraft = {
      sourceKey: draft.sourceKey, station: draft.station, pickupCode: draft.pickupCode,
      trackingNumber: draft.trackingNumber, imageHash: image?.hash ?? draft.imageHash
    };
    const persistence: ExpressRecordPersistence = {
      read: (): ExpressRecord[] => signals.readExpressHistory(this.ownerKey),
      commit: (record: ExpressRecord): void => this.commit(signals, record, image)
    };
    const store = new ExpressRecordStore(persistence,
      (request: DuplicateRecordRequest, token?: DuplicateRecordCancellation): Promise<boolean> =>
        this.confirmation.request(request, token));
    return store.save(pending, isCurrent, cancellation);
  }

  private readImage(path: string): ExpressRecordImage | undefined {
    const sandboxPath = path.startsWith(this.filesDir + '/') && !path.includes('/../') && !path.endsWith('/..');
    if (!sandboxPath && !path.startsWith('file://')) { return undefined; }
    const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    let buffer: ArrayBuffer;
    try {
      const size = fs.statSync(file.fd).size;
      if (size <= 0 || size > EXPRESS_ATTACHMENT_LIMIT) { throw new Error('快递图片大小无效或超过 32 MB'); }
      buffer = new ArrayBuffer(size);
      if (fs.readSync(file.fd, buffer) !== size) { throw new Error('快递图片读取不完整'); }
    } finally {
      fs.closeSync(file);
    }
    const bytes = new Uint8Array(buffer);
    const digest = cryptoFramework.createMd('SHA256');
    digest.updateSync({ data: bytes });
    const hashBytes = digest.digestSync().data;
    let hash = '';
    for (const byte of hashBytes) { hash += byte.toString(16).padStart(2, '0'); }
    return new ExpressRecordImage(bytes, hash);
  }

  private commit(signals: RecSignals, record: ExpressRecord, image: ExpressRecordImage | undefined): void {
    let created = false;
    const directory = ExpressRecordService.dataDirectory(this.filesDir, this.storage, this.ownerKey);
    const imagePath = image === undefined ? '' : this.storage.join(directory, EXPRESS_ATTACHMENT_DIR, image.hash + '.img');
    try {
      if (image !== undefined) {
        if (!this.storage.exists(imagePath)) {
          created = true;
          this.storage.writeBytesAtomic(imagePath, image.bytes);
        }
        record.imagePath = imagePath;
      }
      signals.addExpressRecord(record, this.ownerKey);
    } catch (error) {
      if (created) { this.storage.removeFile(imagePath); }
      throw error as Error;
    }
  }
}
