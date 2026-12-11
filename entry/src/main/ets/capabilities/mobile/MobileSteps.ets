import { AgentStepNotice } from '../../utils/AgentStepNotice';
import { TaskExecutionContext, TaskStepNotice } from '../../agent-core/task/TaskManager';

// 把执行引擎上报的一次执行细节转成 Harness 的步骤事件并上报；未知类型忽略。
export function reportEngineStep(context: TaskExecutionContext, step: AgentStepNotice): void {
  if (step.kind === 'screenshot') {
    let screenshot: TaskStepNotice = { kind: 'screenshot' };
    context.emitStep(screenshot);
    return;
  }
  if (step.kind === 'decision') {
    let decision: TaskStepNotice = { kind: 'decision', action: step.action };
    context.emitStep(decision);
    return;
  }
  if (step.kind === 'action') {
    let action: TaskStepNotice = { kind: 'action', action: step.action, detail: step.detail };
    context.emitStep(action);
  }
}
