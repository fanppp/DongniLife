// 一次手机操作执行细节：kind 为 screenshot（完成一次截图）、decision（得到一次模型决策）或 action（下发一次动作）。
// 两个执行引擎（AgentLoopRunner、WorkflowRunner）在对应位置回调，手机能力据此向 Harness 上报步骤事件。
export interface AgentStepNotice {
  kind: string;
  action: string;
  detail: string;
}

export type AgentStepListener = (step: AgentStepNotice) => void;
