import { CloudLogPort } from '../../ports/chat/CloudLogPort';
import { buildCloudOutputLog } from '../../utils/CloudLogOutput';
import { formatAgentTraceLog } from './AgentTraceFormatter';

export interface CloudLogProjection {
  output: string;
  trace: string;
}

export class CloudLogViewModel {
  private readonly port: CloudLogPort;
  constructor(port: CloudLogPort) { this.port = port; }

  append(current: string, message: string, replace: boolean): CloudLogProjection | null {
    if (!this.port.isEnabled()) return null;
    this.port.log(message);
    let line = `[${this.port.timestamp()}] ${message}`;
    let output = buildCloudOutputLog(current, line, replace, 60000);
    this.port.publish(output);
    return { output: output, trace: formatAgentTraceLog(message) };
  }
}
