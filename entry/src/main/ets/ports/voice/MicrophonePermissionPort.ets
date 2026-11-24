export interface MicrophonePermissionPort {
  request(): Promise<boolean>;
}
