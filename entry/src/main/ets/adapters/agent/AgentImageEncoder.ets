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
      pixelMap = await imageSource.createPixelMap();
      packer = image.createImagePacker();
      let data = await packer.packToData(pixelMap, {
        format: 'image/jpeg',
        quality: 90
      });
      let helper = new util.Base64Helper();
      return 'data:image/jpeg;base64,' + helper.encodeToStringSync(new Uint8Array(data));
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
