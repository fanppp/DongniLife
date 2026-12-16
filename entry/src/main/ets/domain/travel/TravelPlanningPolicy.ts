export const MUST_VISIT_SCORE: number = 1000;
export const OPTIONAL_VISIT_SCORE: number = 40;
/** 可选地点的主题命中用户兴趣时的加分。 */
export const INTEREST_MATCH_BONUS: number = 15;
/** 攻略推荐的可选地点的加分：让行程先安排攻略里值得去的地方，再用地图热度的结果补足。 */
export const GUIDE_RECOMMENDED_BONUS: number = 25;
/** 坏天气那天，室内可选地点的加分：雨雪天优先安排博物馆和展馆。 */
export const BAD_WEATHER_INDOOR_BONUS: number = 20;
/** 可选地点的评分加分：满分 5 分相当于这么多分，评分越高的地点越优先。 */
export const RATING_FULL_SCORE_BONUS: number = 12;
export const RATING_SCALE: number = 5;
/** 地点被排在不适合时段时的扣分：适合傍晚看的夜景尽量排到晚上。 */
export const PERIOD_MISMATCH_PENALTY: number = 30;
/** 上午最晚开始、傍晚最早开始的时刻，用来判断一个地点排在了哪个时段。 */
export const AFTERNOON_START: string = '12:00';
export const EVENING_START: string = '17:30';
/** 各节奏的建议景点数量，用于计算超过建议数量的评分代价。 */
export const PACE_OPTIONAL_LIMITS: Record<string, number> = { relaxed: 2, balanced: 3, packed: 5 };
export const DEFAULT_OPTIONAL_LIMIT: number = 3;
/** 每分钟路上时间的扣分，用来在同样多的地点之间少绕路。 */
export const TRAVEL_MINUTE_PENALTY: number = 0.05;
/** 必去点每比当天活动开始时间晚 1 分钟的扣分：晚排两小时的代价超过多安排一个可选点。 */
export const MUST_LATENESS_PENALTY_PER_MINUTE: number = 0.5;
/**
 * 在地图给出的路线时间上额外留出的缓冲：步行按比例多留一些；公交和打车还要等车、进出站，
 * 另加固定时间并且路上时间不少于 20 分钟。
 */
export const WALKING_ROUTE_BUFFER_RATIO: number = 1.25;
export const MOTORISED_ROUTE_BUFFER_MINUTES: number = 15;
export const MOTORISED_ROUTE_MIN_MINUTES: number = 20;
/** 使用机动车方式的交通方式；其余方式按步行处理。 */
export const MOTORISED_MODES: string[] = ['public', 'taxi', 'drive'];
/** 路上时间向上取整到的分钟粒度。 */
export const ROUTE_ROUNDING_MINUTES: number = 5;

export const DEFAULT_VISIT_MINUTES: number = 90;
/** 攻略参考给出的停留时间的允许范围（分钟）。 */
export const MIN_VISIT_MINUTES: number = 30;
export const MAX_VISIT_MINUTES: number = 240;
/** 同名地点有多个匹配时，最多列出几个候选供用户选择（与卡片按钮数上限一致）。 */
export const AMBIGUOUS_PLACE_CHOICES: number = 4;
/** 每个城市最多到地图上核实多少个攻略推荐的地点，控制一次规划的高德调用量。 */
export const MAX_GUIDE_VERIFICATIONS_PER_CITY: number = 8;
/**
 * 可选地点的最低高德评分（满分 5）。按地图热度或兴趣找到的地点没有评分或低于 4.5 分的不采用；
 * 某个城市这样的地点不足 3 个时，放宽到 4.0 分补足。攻略推荐的地点评分要求略宽。
 */
export const MIN_OPTIONAL_RATING: number = 4.5;
export const RELAXED_MIN_OPTIONAL_RATING: number = 4.0;
export const MIN_OPTIONAL_PER_CITY: number = 3;
export const MIN_GUIDE_RATING: number = 4.0;
/** 安排用餐：以用餐前所在地点为中心找附近的餐厅。 */
export const MEAL_SEARCH_RADIUS_METERS: number = 1000;
/** 附近找不到评分合格的餐厅时，把搜索半径放宽到的米数。 */
export const MEAL_WIDE_SEARCH_RADIUS_METERS: number = 3000;
/** 餐厅的最低高德评分；附近没有达到的餐厅时保留原来的用餐时间，不指定餐厅。 */
export const MIN_RESTAURANT_RATING: number = 4.0;
/** 每一餐最多提供给攻略参考挑选的餐厅数。 */
export const RESTAURANT_CANDIDATE_COUNT: number = 8;
export const ARRIVAL_EXIT_MINUTES = 15;
export const TRAIN_DEPARTURE_BUFFER_MINUTES = 45;
export const FLIGHT_DEPARTURE_BUFFER_MINUTES = 120;
export const LAST_MINUTE_OF_DAY = 24 * 60 - 1;
export const NIGHT_ARRIVAL_MINUTES = 22 * 60;
export const OVERNIGHT_REST_MINUTES = 10 * 60;
