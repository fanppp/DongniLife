export interface ImageEncodingPort {
  encodeUri(uri: string): Promise<string>;
}
