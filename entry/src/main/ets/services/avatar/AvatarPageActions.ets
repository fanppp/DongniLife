import { MainAvatarViewModel } from './MainAvatarViewModel';
import { AvatarGenerationMode, AvatarHomeViewModel, AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';

export interface AvatarPageActionBindings {
  filesDir: () => string;
  ready: () => boolean;
  unchanged: () => boolean;
  confirmUnchanged: () => Promise<boolean>;
  config: () => AvatarProviderConfig;
  operation: (operationId: string, status: string) => void;
  generated: (avatar: AvatarHomeViewModel) => void;
  failure: (message: string) => void;
}

export class AvatarPageActions {
  private readonly avatar: MainAvatarViewModel;
  private readonly bindings: AvatarPageActionBindings;
  constructor(avatar: MainAvatarViewModel, bindings: AvatarPageActionBindings) { this.avatar = avatar; this.bindings = bindings; }
  invalidate(): void { this.avatar.invalidate(); }
  async saveReferencePhoto(sourceImage: string): Promise<string> {
    if (!this.bindings.ready()) throw new Error('数据管理服务未就绪');
    let result = await this.avatar.saveReferencePhoto(sourceImage, this.bindings.generated);
    return result.avatarReferencePhotoUri;
  }
  async generate(mode: AvatarGenerationMode, sourceImage: string): Promise<void> {
    if (!this.bindings.ready()) throw new Error('数据管理服务未就绪');
    let result = await this.avatar.runGeneration(mode, sourceImage, this.bindings.unchanged,
      this.bindings.confirmUnchanged, this.bindings.config, this.bindings.operation, this.bindings.generated);
    if (result.status === 'failed') {
      let message = result.error === null ? '未知错误' : result.error.message;
      this.bindings.failure(message);
      throw new Error(message);
    }
    if (result.status === 'cancelled') throw new Error('已取消生成');
    if (result.status === 'missing_key') throw new Error('缺少数字分身图片 API Key');
    if (result.status === 'not_ready') throw new Error('数据管理服务未就绪');
  }
}
