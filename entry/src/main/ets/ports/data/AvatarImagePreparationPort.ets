export interface AvatarImagePreparationPort {
  prepare(mode: string, sourceImage: string): Promise<string>;
}
