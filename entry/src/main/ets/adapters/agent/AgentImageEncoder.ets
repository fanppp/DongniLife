import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { ImageEncodingPort } from '../../ports/platform/ImageEncodingPort';

// 图片编码器（设计稿 §4.4）：URI→jpeg data URL 的唯一编码点，从 Index 原样抽出。
// UI 边界传 uris，adapter 步 0' 调本模块；转发路径（dataUrls）不经过这里（零重编码）。

function fileIoOpenTarget(uri: string): string {
  let normalized = uri.trim();
  if (normalized.startsWith('file:///')) {
    return normalized.substring('file://'.length);
  }
  return normalized;
}

export class AgentImageEncoder implements ImageEncodingPort {
  encodeUri(uri: string): Promise<string> { return AgentImageEncoder.encodeUri(uri); }
  static async encodeUri(uri: string): Promise<string> {
    let imageFile: fileIo.File | null = null;
    let imageSource: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      imageFile = await fileIo.open(fileIoOpenTarget(uri), fileIo.OpenMode.READ_ONLY);
      imageSource = image.createImageSource(imageFile.fd);
      const info = await imageSource.getImageInfo();
      if (info.size.width <= 0 || info.size.height <= 0) throw new Error('图片尺寸无效，请重新选择');
      const ratio = Math.min(1, 2048 / Math.max(info.size.width, info.size.height));
      let width = Math.max(1, Math.round(info.size.width * ratio));
      let height = Math.max(1, Math.round(info.size.height * ratio));
      packer = image.createImagePacker();
      // Bound both decoded memory and transport size. Multiple full-resolution
      // phone photos otherwise turn a small chat into tens of MB of base64.
      for (let attempt = 0; attempt < 8; attempt++) {
        pixelMap = await imageSource.createPixelMap({ desiredSize: { width, height } });
        for (const quality of [80, 65, 50]) {
          const data = await packer.packToData(pixelMap, { format: 'image/jpeg', quality });
          if (data.byteLength <= 256 * 1024) {
            const helper = new util.Base64Helper();
            return 'data:image/jpeg;base64,' + helper.encodeToStringSync(new Uint8Array(data));
          }
        }
        await pixelMap.release(); pixelMap = null;
        width = Math.max(1, Math.round(width * 0.75));
        height = Math.max(1, Math.round(height * 0.75));
      }
      throw new Error('图片压缩后仍过大，请裁剪后重试');
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (e) {
        }
      }
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (e) {
        }
      }
      if (imageSource !== null) {
        try {
          await imageSource.release();
        } catch (e) {
        }
      }
      if (imageFile !== null) {
        try {
          await fileIo.close(imageFile);
        } catch (e) {
        }
      }
    }
  }
}
