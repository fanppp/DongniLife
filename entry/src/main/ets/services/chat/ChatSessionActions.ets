import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatSessionSummary } from '../../domain/chat/ChatSessionTypes';
import { ChatSessionCommandResult, MainChatSessionViewModel } from './MainChatSessionViewModel';

export interface ChatSessionActionBindings {
  isBusy: () => boolean;
  isCurrent: () => boolean;
  publish: (state: ChatSessionViewState) => void;
  closeDrawer: () => void;
  notify: (message: string, duration: number) => void;
  confirmDelete: (session: ChatSessionSummary) => Promise<boolean>;
}

export class ChatSessionActions {
  private readonly sessions: MainChatSessionViewModel;
  private readonly ui: ChatSessionActionBindings;
  constructor(sessions: MainChatSessionViewModel, ui: ChatSessionActionBindings) {
    this.sessions = sessions;
    this.ui = ui;
  }

  private accept(result: ChatSessionCommandResult, action: string): boolean {
    if (result.status === 'busy') {
      this.ui.notify('当前会话正在处理，暂不能' + action + '。请等待任务结束后再试。', 1800);
      return false;
    }
    if (result.status === 'cancelled' || result.status === 'unchanged') return false;
    this.ui.publish(result.state);
    return true;
  }

  create(mode: string): void {
    let result = this.sessions.createChecked(mode, this.ui.isBusy);
    if (!this.accept(result, '新建会话')) return;
    if (result.status !== 'created') { this.ui.notify('新建会话失败', 1500); return; }
    this.ui.closeDrawer();
  }

  select(sessionId: string): void {
    let result = this.sessions.selectChecked(sessionId, this.ui.isBusy);
    if (!this.accept(result, '切换会话')) return;
    if (result.status !== 'selected') { this.ui.notify('会话文件不存在，已从列表移除', 1500); return; }
    this.ui.closeDrawer();
  }

  switchMode(mode: string): void {
    let result = this.sessions.switchModeChecked(mode, this.ui.isBusy);
    if (!this.accept(result, '切换模式')) return;
    if (result.status !== 'switched') { this.ui.notify('切换模式失败', 1500); return; }
    this.ui.closeDrawer();
  }

  async delete(sessionId: string): Promise<void> {
    let result = await this.sessions.deleteWithConfirmation(sessionId, this.ui.confirmDelete, this.ui.isCurrent, this.ui.isBusy);
    if (!this.ui.isCurrent() || !this.accept(result, '删除会话')) return;
    if (result.status !== 'deleted') { this.ui.notify('删除会话失败', 1500); return; }
    this.ui.notify('会话已删除', 1500);
  }

  rename(sessionId: string, title: string): boolean {
    let result = this.sessions.renameChecked(sessionId, title, this.ui.isBusy);
    if (!this.accept(result, '重命名会话')) return false;
    if (result.status === 'empty') { this.ui.notify('名称不能为空', 1400); return false; }
    if (result.status !== 'renamed') { this.ui.notify('重命名会话失败', 1500); return false; }
    this.ui.notify('会话已重命名', 1500);
    return true;
  }

  togglePinned(sessionId: string): void {
    let result = this.sessions.togglePinnedChecked(sessionId, this.ui.isBusy);
    if (!this.accept(result, '置顶会话')) return;
    if (result.status !== 'pinned' && result.status !== 'unpinned') {
      this.ui.notify('会话置顶状态更新失败', 1500); return;
    }
    this.ui.notify(result.status === 'unpinned' ? '已取消置顶' : '已置顶', 1500);
  }
}
