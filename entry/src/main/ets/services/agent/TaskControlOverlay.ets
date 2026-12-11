import { ComponentContent, OverlayManager } from '@kit.ArkUI';
import { UIContext } from '@kit.ArkUI';
import { AppLogger } from '../../utils/AppLogger';
import { TaskControlBarState, buildTaskControlBar } from '../../components/TaskControlBar';

// 用 OverlayManager 在本应用窗口的页面之上显示手机任务控制条。
// 它只在用户回到本应用时可见：任务执行中目标应用在前台，本窗口被盖住。
export class TaskControlOverlay {
  readonly barState: TaskControlBarState = new TaskControlBarState();
  private readonly uiContext: () => UIContext;
  private content: ComponentContent<TaskControlBarState> | null = null;

  constructor(uiContext: () => UIContext) {
    this.uiContext = uiContext;
  }

  private overlay(): OverlayManager {
    return this.uiContext().getOverlayManager();
  }

  show(): void {
    if (this.content !== null) {
      return;
    }
    try {
      let content = new ComponentContent<TaskControlBarState>(this.uiContext(),
        wrapBuilder<[TaskControlBarState]>(buildTaskControlBar), this.barState);
      this.overlay().addComponentContent(content);
      this.content = content;
    } catch (e) {
      AppLogger.warnCause('TaskControl', 'cannot show the task control bar', e as Error);
    }
  }

  hide(): void {
    let content = this.content;
    if (content === null) {
      return;
    }
    this.content = null;
    try {
      this.overlay().removeComponentContent(content);
    } catch (e) {
      AppLogger.warnCause('TaskControl', 'cannot hide the task control bar', e as Error);
    }
    content.dispose();
  }

  /** 按 Harness 的任务状态刷新：没有任务时收起控制条。 */
  sync(goal: string, paused: boolean): void {
    if (goal.length === 0) {
      this.hide();
      this.barState.goal = '';
      this.barState.busy = false;
      return;
    }
    this.barState.goal = goal;
    this.barState.paused = paused;
    this.barState.busy = false;
    this.show();
  }

  setBusy(busy: boolean): void {
    this.barState.busy = busy;
  }
}
