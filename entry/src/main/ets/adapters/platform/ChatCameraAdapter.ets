import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileUri } from '@kit.CoreFileKit';
import fs from '@ohos.file.fs';
import { ChatCameraPort } from '../../ports/platform/ChatCameraPort';

export class ChatCameraAdapter implements ChatCameraPort {
  private readonly context: common.Context;
  constructor(context: common.Context) { this.context = context; }

  async capture(filesDir: string): Promise<string | null> {
    if (filesDir.length === 0) throw new Error('文件目录未初始化');
    let savePath = filesDir + '/chat-camera-' + Date.now().toString() + '.jpg';
    try {
      let file = fs.openSync(savePath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      let saveUri: string;
      try { saveUri = fileUri.getUriFromPath(savePath); }
      finally { fs.closeSync(file); }
      let profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK,
        saveUri: saveUri
      };
      let result = await cameraPicker.pick(this.context, [cameraPicker.PickerMediaType.PHOTO], profile);
      if (result.resultCode !== 0 || result.mediaType !== cameraPicker.PickerMediaType.PHOTO) {
        this.removeCapture(savePath);
        return null;
      }
      let fallbackUri = profile.saveUri === undefined ? saveUri : profile.saveUri;
      return result.resultUri.trim().length > 0 ? result.resultUri : fallbackUri;
    } catch (error) {
      this.removeCapture(savePath);
      throw error as Error;
    }
  }

  private removeCapture(path: string): void {
    try { fs.unlinkSync(path); } catch (_error) {}
  }
}
