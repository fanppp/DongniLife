import type { DuplicateRecordPreview } from './DuplicateRecordModels';

export interface ExpressRecordDraft {
  sourceKey: string;
  station: string;
  pickupCode: string;
  trackingNumber?: string;
  imagePath?: string;
  imageHash?: string;
}

export interface ExpressRecord extends ExpressRecordDraft {
  id: string;
  recordedAt: string;
  status: string;
}

export const EXPRESS_COMPARISON_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;

function normalizeExpressField(text: string): string {
  return text.normalize('NFKC').toLowerCase().replace(/\s/g, '').replace(/[\u2010-\u2015]/g, '-');
}

export function expressSummary(draft: ExpressRecordDraft): string {
  const parts: string[] = [];
  if (draft.station.length > 0) { parts.push(draft.station); }
  if (draft.pickupCode.length > 0) { parts.push('取件码 ' + draft.pickupCode); }
  if (draft.trackingNumber) { parts.push('运单号 ' + draft.trackingNumber); }
  return parts.join(' · ');
}

function expressMatchReason(old: ExpressRecord, draft: ExpressRecordDraft): string {
  const tracking = normalizeExpressField(draft.trackingNumber ?? '');
  if (tracking.length > 0 && tracking === normalizeExpressField(old.trackingNumber ?? '')) { return '运单号相同'; }
  if (draft.imageHash && draft.imageHash === old.imageHash) { return '图片内容相同'; }
  const pickup = normalizeExpressField(draft.pickupCode);
  if (pickup.length === 0 || pickup !== normalizeExpressField(old.pickupCode)) { return ''; }
  const station = normalizeExpressField(draft.station);
  const oldStation = normalizeExpressField(old.station);
  if (station.length === 0 || oldStation.length === 0) { return '取件码相同，有一条记录缺少驿站'; }
  if (station !== oldStation) { return '取件码相同，驿站不同'; }
  return '七天内取件码和驿站相同';
}

export function findExpressMatches(records: ExpressRecord[], draft: ExpressRecordDraft,
  nowMs: number): DuplicateRecordPreview[] {
  const matches: DuplicateRecordPreview[] = [];
  for (const record of records) {
    const age = nowMs - Date.parse(record.recordedAt);
    if (!Number.isFinite(age) || age < 0 || age > EXPRESS_COMPARISON_WINDOW_MS) { continue; }
    const reason = expressMatchReason(record, draft);
    if (reason.length === 0) { continue; }
    matches.push({
      id: record.id, title: '快递取件', detail: expressSummary(record) + ' · ' + record.status,
      recordedAt: record.recordedAt, reason, imagePaths: record.imagePath ? [record.imagePath] : []
    });
  }
  return matches.sort((first: DuplicateRecordPreview, second: DuplicateRecordPreview): number =>
    second.recordedAt.localeCompare(first.recordedAt) || first.id.localeCompare(second.id));
}
