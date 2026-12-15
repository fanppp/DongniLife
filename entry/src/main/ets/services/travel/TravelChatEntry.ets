import { publishAgentMessageIntent, publishAgentRouteIntent } from '../agent/AgentRouteIntent';

// 从首页或攻略页回到旅游助手的入口（设计 §7：主 Agent 和旅游 Agent 通过对应的任务或攻略引用提供同样的入口）。
// 这里只负责打开旅游助手的对话，并把这次操作的请求作为用户的第一句话发给它；
// 需求、任务和攻略的定位与校验仍由旅游助手里的规划服务完成。

export const TRAVEL_AGENT_ID: string = 'travel';

/** 发给旅游助手的第一句话：写明要做什么，并带上对象的编号，方便它准确定位。 */
const NEW_PLAN_MESSAGE: string = '我想做一份新的旅行攻略，请一步步帮我确认需求。';
const CONTINUE_BRIEF_MESSAGE_PREFIX: string = '继续完善我的旅行需求 ';
const CONTINUE_BRIEF_MESSAGE_SUFFIX: string = '，请告诉我接下来需要补充什么。';
const CHECK_PROGRESS_MESSAGE_PREFIX: string = '查看攻略规划进度 ';
const ADJUST_PLAN_MESSAGE_PREFIX: string = '我想调整攻略 ';
const ADJUST_PLAN_MESSAGE_SUFFIX: string = '，请先给我看当前的安排。';

export class TravelChatEntry {
  /** 首页“新建攻略”。 */
  static newPlan(): void {
    TravelChatEntry.open(NEW_PLAN_MESSAGE);
  }

  /** 需求还没有填完或规划被打断后，回到对话继续补充；带上需求编号，助手直接定位到这一份。 */
  static continueBrief(briefId: string): void {
    TravelChatEntry.open(CONTINUE_BRIEF_MESSAGE_PREFIX + briefId + CONTINUE_BRIEF_MESSAGE_SUFFIX);
  }

  /** 查看某一次规划的进度。 */
  static checkProgress(taskId: string): void {
    TravelChatEntry.open(CHECK_PROGRESS_MESSAGE_PREFIX + taskId);
  }

  /** 调整一份已经生成的攻略。 */
  static adjustPlan(planId: string): void {
    TravelChatEntry.open(ADJUST_PLAN_MESSAGE_PREFIX + planId + ADJUST_PLAN_MESSAGE_SUFFIX);
  }

  private static open(message: string): void {
    publishAgentRouteIntent(TRAVEL_AGENT_ID);
    publishAgentMessageIntent(TRAVEL_AGENT_ID, message);
  }
}
