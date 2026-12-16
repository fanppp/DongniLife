import { TaskConfirmationDecision, TaskConfirmationPort, TaskRequest } from '../../agent-core/task/TaskManager';
import { PageDialogService } from '../../utils/PageDialogService';

// 手机任务的人工确认。由 Harness 在任务启动前调用；未获同意的任务不会启动，也不会占用手机。
// 首页执行面板和任务页上的“开始/运行”按钮本身就是在用户看过任务内容后的明确操作，不再重复弹窗；
// 聊天中的任务由模型生成，用户还没有看过，必须逐次确认。
// 旅游规划任务由用户在需求确认卡上点击“开始规划”确认，不再弹出手机操作的确认框。
export class TaskConfirmationAdapter implements TaskConfirmationPort {
  needsConfirmation(request: TaskRequest): boolean {
    return request.source === 'chat' && request.kind !== 'travel_plan';
  }

  async confirm(request: TaskRequest): Promise<TaskConfirmationDecision> {
    let steps = request.maxSteps === undefined ? 15 : request.maxSteps;
    try {
      return await PageDialogService.confirmPhoneGuiTask(request.goal, steps) ? 'approved' : 'rejected';
    } catch (e) {
      // 弹窗被关闭或显示失败：按未确认处理，任务不启动。
      return 'dismissed';
    }
  }
}
