import { AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';

export interface AvatarConfigPort {
  readonly read: () => AvatarProviderConfig;
  readonly onOperationEvent: (operationId: string, status: string) => void;
}
