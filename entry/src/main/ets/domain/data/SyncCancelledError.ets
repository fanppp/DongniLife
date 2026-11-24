export class SyncCancelledError extends Error {
  constructor() {
    super('同步已取消');
    this.name = 'SyncCancelledError';
  }
}
