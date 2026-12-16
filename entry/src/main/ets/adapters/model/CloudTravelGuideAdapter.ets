import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { CloudModelConfig, cloudPlannerApiKey } from '../../ports/model/CloudModelConfig';
import type { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import type { TravelGuidePort, TravelGuideRequest, TravelGuideSuggestion, TravelMealPick,
  TravelMealRequest } from '../../domain/travel/TravelPlanningPipeline';
import { parseTravelGuideSuggestions, parseTravelMealPick, travelGuideRequestText, travelMealRequestText } from '../../domain/travel/TravelGuideSuggestions';

// 攻略参考（设计 §5：模型提供主题标签和停留建议；做法参考 FloatTrip 的候选标注和餐厅推荐）。
// 请主聊天配置的 Planner 模型像整理攻略一样列出值得去的地点，带上类别、停留时间、适合时段和推荐理由；
// 再从地图找到的附近餐厅里为每一天挑出午餐和晚餐。推荐只是线索：地点都会到高德上核实，查不到的不排进行程。

/**
 * 给攻略参考的要求（参考 FloatTrip 的候选标注）：只列有把握真实存在的地点，先选游客普遍会去的，
 * 再按用户兴趣补充；不列车站、道路、住宅和写字楼；不附带任何固定样例，地点全部来自模型对目的地的了解。
 */
const TRAVEL_GUIDE_SYSTEM_PROMPT: string =
  '你是一名熟悉各地目的地的旅行攻略编辑。用户要去某个城市停留几天，' +
  '请像整理一份可靠攻略那样，列出值得写进逐日行程的地点。\n' +
  '要求：\n' +
  '- candidateNames 有地图候选时优先标注这些地点。仅在候选覆盖不足时补充可供地图核验的地点。不要生成用户必去约束、日期、时刻、开放时间或路线。\n' +
  '- 只列出你确信真实存在、并且位于该城市的地点；不确定的不要写，不要编造。\n' +
  '- 先选到访这座城市的游客普遍会去的地点，再按用户的兴趣补充；用户明确回避的不要列入。\n' +
  '- 不要列入车站、道路、住宅、写字楼等游客不会专程前往的地点，也不要列入餐厅（用餐会另外安排）。\n' +
  '- 同行有老人或儿童时，优先轻松、步行少的地点。\n' +
  '- 地点名称写常用的完整名称，便于在地图上查到。\n' +
  '- 只输出一个 JSON 数组。每项包含以下字段：' +
  'name（地点名称）、topic（两到六个字的类别，按地点的实际内容填写）、' +
  'dwellMinutes（建议停留的分钟数，30 到 360 之间，普通景点通常 60 到 180）、' +
  'minimumDwellMinutes（仍能体验主要内容的最短停留分钟数，不得大于 dwellMinutes）、' +
  'representativeness（该地点对本次旅行的代表性，0 到 1）、' +
  'preferredPeriod（最适合到访的时段：any 不限、morning 上午、afternoon 下午、evening 傍晚和夜间；' +
  '看夜景、夜市、灯光秀这类填 evening）、indoor（是否主要在室内：true 或 false）、' +
  'reason（不超过三十字的推荐理由，结合所在区域、出行季节、兴趣和同行人需求）。' +
  '按住宿区域附近成组推荐。少走路时减少爬坡和跨区。每个景点只给整体游览时长，勿列内部设施或游玩顺序。';
const TRAVEL_GUIDE_USER_PROMPT: string = '请为下面这次行程列出值得安排的地点，停留天数少时取较少的地点，只输出 JSON 数组：\n';
/**
 * 从地图候选中推荐符合偏好的餐厅，实际选择还要接受排程核查。
 */
const TRAVEL_MEAL_SYSTEM_PROMPT: string =
  '你是本地美食推荐专家。请从给出的候选餐厅里，为这一天的午餐和晚餐各挑选 1 家最合适的，' +
  '综合考虑评分、人均消费、餐厅类别与用户的用餐偏好；候选里带有与用户兴趣相近的餐厅时优先选它，' +
  '用户明确回避的不要选。餐厅名必须严格复制候选列表里的写法，不能自己编造。' +
  '没有符合明确饮食要求的候选时留空字符串。午餐和晚餐尽量选择不同的餐厅。' +
  '只输出一个 JSON 对象，不要解释，格式：{"lunch":"餐厅名或空字符串","dinner":"餐厅名或空字符串"}';
/** 每次请求的运行标识前缀，取消规划任务时据此取消这次模型请求。 */
const OPERATION_PREFIX: string = 'travel-guide-';

export class CloudTravelGuideAdapter implements TravelGuidePort {
  private readonly gateway: MainCloudGateway;
  private readonly config: () => CloudModelConfig;
  private activeOperationId: string = '';

  constructor(gateway: MainCloudGateway, config: () => CloudModelConfig) {
    this.gateway = gateway;
    this.config = config;
  }

  async suggest(request: TravelGuideRequest): Promise<TravelGuideSuggestion[]> {
    const text = await this.ask(TRAVEL_GUIDE_SYSTEM_PROMPT, TRAVEL_GUIDE_USER_PROMPT + travelGuideRequestText(request));
    return parseTravelGuideSuggestions(text);
  }

  async pickMeals(request: TravelMealRequest): Promise<TravelMealPick> {
    const lunchNames = request.lunch.map((option): string => option.name);
    const dinnerNames = request.dinner.map((option): string => option.name);
    const text = await this.ask(TRAVEL_MEAL_SYSTEM_PROMPT, travelMealRequestText(request));
    return parseTravelMealPick(text, lunchNames, dinnerNames);
  }

  /** 取消正在进行的攻略参考请求；规划任务被取消时由规划管线调用。 */
  cancel(): void {
    if (this.activeOperationId.length === 0) return;
    this.gateway.cancelOperation(this.activeOperationId);
  }

  /** 向模型请求一次结构化的结果；没有配置模型时返回空文本，由调用方按无推荐处理。 */
  private async ask(systemPrompt: string, userPrompt: string): Promise<string> {
    const config = this.config();
    // 没有配置模型时不提供攻略参考，规划会退回按地图热度安排地点。
    if (config.plannerBaseUrl.trim().length === 0 || cloudPlannerApiKey(config).length === 0) return '';
    const messages: CloudChatMessage[] = [
      { role: 'system', content: systemPrompt },
      { role: 'user', content: userPrompt }
    ];
    const operationId = OPERATION_PREFIX + new Date().getTime().toString();
    this.activeOperationId = operationId;
    try {
      return await this.gateway.chatPlannerMessages(messages, config, operationId);
    } finally {
      if (this.activeOperationId === operationId) this.activeOperationId = '';
    }
  }
}
