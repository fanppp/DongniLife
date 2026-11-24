import { ChatRunControlPort } from '../../ports/model/ChatRunControlPort';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';

export class ChatRunControlAdapter implements ChatRunControlPort {
  private static nextInstanceId: number = 0;
  private readonly gateway: MainCloudGateway;
  private readonly instanceId: string;
  constructor(gateway: MainCloudGateway) {
    this.gateway = gateway;
    this.instanceId = new Date().getTime().toString() + '-' + (++ChatRunControlAdapter.nextInstanceId).toString();
  }
  createOperationId(generation: number): string { return 'main-' + this.instanceId + '-' + generation.toString(); }
  cancelOperation(operationId: string): void { this.gateway.cancelOperation(operationId); }
  finishOperation(operationId: string): void {
    if (!this.gateway.finishOperation(operationId)) throw new Error('request group remains active');
  }
  onOperationDrained(operationId: string, listener: () => void): void {
    if (this.gateway.onOperationDrained !== undefined) this.gateway.onOperationDrained(operationId, listener);
  }
  revokeAll(): void { this.gateway.cancelActiveRequests(); }
}
