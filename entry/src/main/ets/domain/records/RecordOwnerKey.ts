export interface RecordOwnerIdentity { subjectGroupId: string; subjectId: string; }
export function recordOwnerKey(identity: RecordOwnerIdentity): string {
  if (!identity.subjectGroupId.trim() || !identity.subjectId.trim()) throw new Error('缺少记录归属身份');
  return JSON.stringify([identity.subjectGroupId, identity.subjectId]);
}
