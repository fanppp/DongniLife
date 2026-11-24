import { CHAT_IMAGE_ATTACHMENT_MAX_COUNT, normalizeChatImageAttachments } from '../../domain/chat/ChatImagePolicy';
import { ChatCameraPort } from '../../ports/platform/ChatCameraPort';
import { PhotoPickerPort } from '../../ports/platform/PhotoPickerPort';

export interface ChatAttachmentAddResult {
  generation: number;
  revision: number;
  addedCount: number;
  pickedCount: number;
  limit: number;
  uris: string[];
}

export class ChatAttachmentViewModel {
  private pendingUris: string[] = [];
  private selectionGeneration: number = 0;
  private revision: number = 0;
  private readonly camera: () => ChatCameraPort;
  private readonly picker: PhotoPickerPort;

  constructor(camera: () => ChatCameraPort, picker: PhotoPickerPort) {
    this.camera = camera;
    this.picker = picker;
  }

  invalidateSelection(): void { this.selectionGeneration++; }
  isCurrentResult(result: ChatAttachmentAddResult): boolean {
    return result.generation === this.selectionGeneration && result.revision === this.revision;
  }

  async takePhoto(filesDir: string): Promise<ChatAttachmentAddResult | null> {
    if (this.remaining() <= 0) return this.add([]);
    let generation = this.selectionGeneration;
    try {
      let uri = await this.camera().capture(filesDir);
      if (generation !== this.selectionGeneration || uri === null) return null;
      return this.add([uri]);
    } catch (error) {
      if (generation !== this.selectionGeneration) return null;
      throw error as Error;
    }
  }

  async pickPhotos(): Promise<ChatAttachmentAddResult | null> {
    let remaining = this.remaining();
    if (remaining <= 0) return this.add([]);
    let generation = this.selectionGeneration;
    try {
      let uris = await this.picker.selectImageUris(remaining);
      if (generation !== this.selectionGeneration || uris.length === 0) return null;
      return this.add(uris);
    } catch (error) {
      if (generation !== this.selectionGeneration) return null;
      throw error as Error;
    }
  }

  snapshot(): string[] { return this.pendingUris.slice(); }
  limit(): number { return CHAT_IMAGE_ATTACHMENT_MAX_COUNT; }
  remaining(): number { return this.limit() - this.pendingUris.length; }
  clear(): string[] {
    this.invalidateSelection();
    this.pendingUris = [];
    return this.snapshot();
  }
  add(uris: string[]): ChatAttachmentAddResult {
    let picked = normalizeChatImageAttachments(uris);
    let previousCount = this.pendingUris.length;
    this.pendingUris = normalizeChatImageAttachments(this.pendingUris.concat(picked)).slice(0, this.limit());
    if (this.pendingUris.length !== previousCount) this.revision++;
    return {
      generation: this.selectionGeneration,
      revision: this.revision,
      addedCount: this.pendingUris.length - previousCount,
      pickedCount: picked.length,
      limit: this.limit(),
      uris: this.snapshot()
    };
  }
}
