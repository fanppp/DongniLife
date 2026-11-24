import { ImageEncodingPort } from '../../ports/platform/ImageEncodingPort';
import { AvatarImagePreparationPort } from '../../ports/data/AvatarImagePreparationPort';

export class PrepareAvatarImageUseCase implements AvatarImagePreparationPort {
  private readonly encoder: ImageEncodingPort;

  constructor(encoder: ImageEncodingPort) { this.encoder = encoder; }

  async prepare(mode: string, sourceImage: string): Promise<string> {
    if (mode !== 'image_to_image') return '';
    let normalized = sourceImage.trim();
    if (normalized.length === 0) throw new Error('请先选择参考照片');
    if (normalized.startsWith('data:image/') || normalized.startsWith('http://') || normalized.startsWith('https://')) {
      return normalized;
    }
    return await this.encoder.encodeUri(normalized);
  }
}
