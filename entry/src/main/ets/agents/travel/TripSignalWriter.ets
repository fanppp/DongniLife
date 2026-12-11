import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { RecSignals, REC_SIGNALS_FILE_TRIP, parseSignalDateRange } from '../../recommend/RecSignals';
import { RecSignal } from '../../recommend/RecTypes';
import { buildTripSignalId, computeTripTtlDays } from '../../recommend/trip/TripScenario';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AgentMemory } from '../../services/agent/AgentMemory';
import { PiDomainEventPublisher, PiRetraction } from '../../intelligence/PiDomainEventPublisher';
import { piTripCancelledRecord, piTripConfirmedRecord, piTripContextKey } from '../../intelligence/domains/travel/PiTravelDomain';
import { PI_NAMESPACE_TRAVEL_AGENT } from '../../intelligence/contracts/PiContractValues';

// 行程信号写入的单一实现（IntentRoutingDesign §3.3）：
// 聊天链路（travel Agent save_trip 工具）与截图分享链路（TripIntentHandler）
// 都调 saveTripSignal，杜绝双实现漂移。
// 语义 = 原 executeSaveTrip 全流程：校验 → 先删重叠旧信号 → 落信号 → travel 沙箱记忆
//   → 经公共领域适配器发布规范事件（PersonalIntelligenceLoopArchitecture §7.1）。

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const DESTINATION_MAX_LENGTH = 20;
const DAY_MS = 24 * 60 * 60 * 1000;

export function isValidLocalDate(text: string): boolean {
  if (!DATE_PATTERN.test(text)) { return false; }
  let parsed = new Date(text + 'T00:00:00');
  if (isNaN(parsed.getTime())) { return false; }
  // 回写校验：防 2026-02-31 这类溢出日期
  let month = (parsed.getMonth() + 1).toString().padStart(2, '0');
  let day = parsed.getDate().toString().padStart(2, '0');
  return parsed.getFullYear() + '-' + month + '-' + day === text;
}

function localDateKey(date: Date): string {
  let month = (date.getMonth() + 1).toString().padStart(2, '0');
  let day = date.getDate().toString().padStart(2, '0');
  return date.getFullYear() + '-' + month + '-' + day;
}

/**
 * 校验并保存一条行程（目的地 + 起止日期）。成功返回信号 id；参数非法抛 Error（message 可直接给用户看）。
 * endDate 传空串则视为当天往返（= startDate）。
 */
export async function saveTripSignal(filesDir: string, destination: string,
  startDate: string, endDate: string): Promise<string> {
  let dest = destination.trim();
  let start = startDate.trim();
  let end = endDate.trim();
  if (dest.length === 0 || dest.length > DESTINATION_MAX_LENGTH) {
    throw new Error('destination 必须为 1-' + DESTINATION_MAX_LENGTH.toString() + ' 字的标准城市名');
  }
  if (!isValidLocalDate(start)) {
    throw new Error('start_date 格式应为 YYYY-MM-DD 且是有效日期');
  }
  if (end.length === 0) { end = start; }
  if (!isValidLocalDate(end)) {
    throw new Error('end_date 格式应为 YYYY-MM-DD 且是有效日期');
  }
  if (end < start) {
    throw new Error('end_date 不能早于 start_date');
  }
  let nowMs = Date.now();
  let yesterdayKey = localDateKey(new Date(nowMs - DAY_MS));
  if (start < yesterdayKey) {
    throw new Error('start_date 早于昨天，无法用于行前/在途提醒');
  }
  let storage = new DataManagerStorage();
  let signalId = buildTripSignalId(dest, start, end, storage);
  let signal: RecSignal = {
    id: signalId,
    kind: 'trip',
    place: dest,
    order: '',
    time: start + '~' + end,
    detectedAt: new Date(nowMs).toISOString(),
    ttlDays: computeTripTtlDays(end, nowMs)
    // arrived/到达字段不写：合并是 RecSignals.add 的存储层不变量
  };
  let signals = new RecSignals(filesDir, storage, REC_SIGNALS_FILE_TRIP);
  // 先删后加（非事务，顺序固定，TripScenarioDesign §11.5-12）：
  // 覆盖日期区间重叠的旧行程（含旧目的地已到达信号，杜绝 stale 补发）
  let replaced = signals.consumeOverlapping(start, end, signalId);
  signals.add(signal);
  let sandbox = new AgentSandbox(filesDir, 'travel', storage);
  sandbox.ensureBaseDirs();
  await new AgentMemory(sandbox).add('行程：' + dest + ' ' + start + '~' + end, 'tool');
  // 无需 AppStorage 信箱：Index 首页可见时恒发 trip_planned（与 express_detected 同款，
  // RecService contextHash 幂等吸收重复）——比设计稿 §9-6 的信箱更简（实现期收敛）。

  // 规范事件经公共领域适配器进入 Data Core，行程 ID 即幂等键（PersonalIntelligenceLoopArchitecture §7.1）。
  // 被覆盖的旧行程：先迁移其 Goal 状态，再撤回来源使派生的记忆失效。发布失败不影响行程本身的保存。
  let recordedAt = new Date(nowMs).toISOString();
  for (let i = 0; i < replaced.length; i++) {
    let removed = replaced[i];
    let range = parseSignalDateRange(removed.time);
    let retraction: PiRetraction = { namespace: PI_NAMESPACE_TRAVEL_AGENT, key: piTripContextKey(removed.id) };
    await PiDomainEventPublisher.publishRecord(filesDir, piTripCancelledRecord(removed.id, removed.place,
      range === null ? start : range.start, range === null ? end : range.end, recordedAt), retraction);
  }
  await PiDomainEventPublisher.publishRecord(filesDir, piTripConfirmedRecord(signalId, dest, start, end, recordedAt, recordedAt));
  return signalId;
}
