import type { DuplicateRecordCancellation, DuplicateRecordRequest } from '../../domain/records/DuplicateRecordModels';
import type { ExpressRecord, ExpressRecordDraft } from '../../domain/records/ExpressRecordPolicy';
import { expressSummary, findExpressMatches } from '../../domain/records/ExpressRecordPolicy';

export interface ExpressRecordPersistence {
  read(): ExpressRecord[];
  commit(record: ExpressRecord): void;
}

export interface ExpressRecordSaveResult {
  status: 'saved' | 'existing' | 'cancelled';
  id: string;
}

type ExpressRecordConfirm = (request: DuplicateRecordRequest, cancellation?: DuplicateRecordCancellation) => Promise<boolean>;

export class ExpressRecordStore {
  private persistence: ExpressRecordPersistence;
  private confirm: ExpressRecordConfirm;
  private now: () => number;

  constructor(persistence: ExpressRecordPersistence, confirm: ExpressRecordConfirm, now: () => number = Date.now) {
    this.persistence = persistence;
    this.confirm = confirm;
    this.now = now;
  }

  async save(draft: ExpressRecordDraft, isCurrent: () => boolean = (): boolean => true,
    cancellation?: DuplicateRecordCancellation): Promise<ExpressRecordSaveResult> {
    const cancelled: ExpressRecordSaveResult = { status: 'cancelled', id: '' };
    const canSave = (): boolean => isCurrent() && cancellation?.isCancelled !== true;
    if (!canSave()) { return cancelled; }
    const pending: ExpressRecordDraft = {
      sourceKey: draft.sourceKey, station: draft.station.trim(), pickupCode: draft.pickupCode.trim(),
      trackingNumber: draft.trackingNumber?.trim(), imagePath: draft.imagePath, imageHash: draft.imageHash
    };
    if (pending.sourceKey.trim().length === 0 || expressSummary(pending).length === 0) {
      throw new Error('缺少快递记录来源或取件信息');
    }
    let approvedSnapshot = '';
    while (canSave()) {
      const records = this.persistence.read();
      const existing = records.find((record: ExpressRecord): boolean => record.sourceKey === pending.sourceKey);
      if (existing !== undefined) { return { status: 'existing', id: existing.id }; }
      const nowMs = this.now();
      const matches = findExpressMatches(records, pending, nowMs);
      const snapshot = JSON.stringify(matches);
      if (matches.length > 0 && approvedSnapshot !== snapshot) {
        const request: DuplicateRecordRequest = {
          title: '可能重复记录', matches, draftSummary: expressSummary(pending)
        };
        if (!await this.confirm(request, cancellation)) { return cancelled; }
        approvedSnapshot = snapshot;
        continue;
      }
      const record: ExpressRecord = {
        id: pending.sourceKey, sourceKey: pending.sourceKey, recordedAt: new Date(nowMs).toISOString(),
        status: '待取件', station: pending.station, pickupCode: pending.pickupCode,
        trackingNumber: pending.trackingNumber, imagePath: pending.imagePath, imageHash: pending.imageHash
      };
      this.persistence.commit(record);
      return { status: 'saved', id: record.id };
    }
    return cancelled;
  }
}
