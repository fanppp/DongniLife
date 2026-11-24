export interface CloudLogPort {
  isEnabled(): boolean;
  timestamp(): string;
  publish(output: string): void;
  log(message: string): void;
}
