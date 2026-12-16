import type { TravelJourneyView } from '../../domain/travel/TravelJourneyView';

// 首页“我的旅程”依赖的旅游规划能力。页面只经这个端口读取旅程、取消或重试规划，
// 不直接接触规划服务、存储或 Harness。

export interface TravelJourneyPort {
  /** 当前账号的旅程：需求、规划进度和攻略步骤；账号不可用时返回空列表。 */
  list(): Promise<TravelJourneyView[]>;
  /** 取消一次进行中的攻略规划。返回需要提示用户的原因，成功时为空字符串。 */
  cancel(taskId: string): Promise<string>;
  /** 重试一次失败的攻略规划。返回需要提示用户的原因，成功时为空字符串。 */
  retry(taskId: string): Promise<string>;
  dismissFailed(taskId: string): Promise<string>;
}
