export class RecordSaveCancelledError extends Error {
  constructor() { super('已取消本次记录'); this.name = 'RecordSaveCancelledError'; }
}
