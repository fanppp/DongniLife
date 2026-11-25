import { ChatAttachmentAddResult, ChatAttachmentViewModel } from './ChatAttachmentViewModel';

export interface ChatAttachmentActionBindings {
  filesDir: () => string;
  publish: (uris: string[]) => void;
  notify: (message: string, duration: number) => void;
  report: (message: string, error: Error) => void;
}

export class ChatAttachmentActions {
  private readonly attachments: ChatAttachmentViewModel;
  private readonly bindings: ChatAttachmentActionBindings;
  constructor(attachments: ChatAttachmentViewModel, bindings: ChatAttachmentActionBindings) {
    this.attachments = attachments;
    this.bindings = bindings;
  }
  invalidate(): void { this.attachments.invalidateSelection(); }
  clear(): string[] { return this.attachments.clear(); }
  async takePhoto(): Promise<void> { await this.capture('拍照', async (): Promise<ChatAttachmentAddResult | null> =>
    await this.attachments.takePhoto(this.bindings.filesDir())); }
  async pickPhotos(): Promise<void> { await this.capture('相册', async (): Promise<ChatAttachmentAddResult | null> =>
    await this.attachments.pickPhotos()); }
  private async capture(source: string, operation: () => Promise<ChatAttachmentAddResult | null>): Promise<void> {
    if (this.attachments.remaining() <= 0) {
      this.bindings.notify('最多支持 ' + String(this.attachments.limit()) + ' 张图片附件', 1600);
      return;
    }
    try {
      let result = await operation();
      if (result === null || !this.attachments.isCurrentResult(result) || result.pickedCount === 0) return;
      if (result.addedCount <= 0) {
        this.bindings.notify('最多支持 ' + String(result.limit) + ' 张图片附件', 1600); return;
      }
      this.bindings.publish(result.uris);
      let hint = result.addedCount < result.pickedCount ? '，已达到最多 ' + String(result.limit) + ' 张' : '';
      this.bindings.notify('已添加' + String(result.addedCount) + '张' + source + '图片，将随下一条消息发送' + hint, 1800);
    } catch (error) {
      let failure = error as Error;
      this.bindings.report(source + ' image attachment failed', failure);
      this.bindings.notify(source + '失败：' + failure.message, 1800);
    }
  }
}
