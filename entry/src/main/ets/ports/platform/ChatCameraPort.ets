export interface ChatCameraPort {
  capture(filesDir: string): Promise<string | null>;
}
