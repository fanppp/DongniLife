export interface ChatRunControlPort {
  createOperationId(generation: number): string;
  cancelOperation(operationId: string): void;
  finishOperation(operationId: string): void;
  onOperationDrained?(operationId: string, listener: () => void): void;
  revokeAll(): void;
}
