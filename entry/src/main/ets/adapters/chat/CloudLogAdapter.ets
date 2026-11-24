import { CloudLogPort } from '../../ports/chat/CloudLogPort';
import { DebugSettings } from '../../utils/DebugSettings';
import { AppLogger } from '../../utils/AppLogger';

export class CloudLogAdapter implements CloudLogPort {
  isEnabled(): boolean { return DebugSettings.isEnabled(); }
  timestamp(): string { return new Date().toLocaleTimeString(); }
  publish(output: string): void { AppStorage.setOrCreate('cloudAgentLogs', output); }
  log(message: string): void { AppLogger.info('CloudAgent', message); }
}
