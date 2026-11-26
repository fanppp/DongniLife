import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { GalleryAnalysisResult } from './gallery/GalleryTypes';
import { ShareInsight, ShareIntent, SHARE_INTENT_TRIP, SHARE_INTENT_EXPRESS, SHARE_INTENT_FOOD } from './ShareInsightService';
import { saveTripSignal, isValidLocalDate } from '../agents/travel/TripSignalWriter';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { HealthMealService } from '../services/health/HealthMealService';
import { MealDraft, MealFood } from '../domain/health/MealModels';
import { canonicalMealTime } from '../domain/health/MealPolicies';
import { RecordSaveCancelledError } from '../domain/records/RecordSaveCancelledError';
import { personalIntelligenceSession } from '../intelligence/IntelligenceSession';
import { CancellationToken } from '../agent-core/runtime/CancellationToken';
import { recTimeSlotOf } from '../recommend/RecTime';
import { parseJsonCompat } from './JsonCompat';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';

// 截图意图分发（IntentRoutingDesign，docs/IntentRoutingDesign.md）：
// ShareInsightService 提取多意图 → 各 handler 认领产出建议卡（proposal）→
// 用户在分享结果页点「确认」才 execute（半自动）。
// 扩展点 = INTENT_HANDLERS 注册表：新意图 = 新 handler + 数组加一行。

export interface ShareIntentProposal {
  uid: string;          // 页内稳定唯一键（装配期一次生成，忽略/确认只认 uid）
  intentType: string;
  title: string;
  summary: string;
  actionLabel: string;
  fields: Record<string, string>;
  imageUri?: string;
}

export interface ShareIntentHandler {
  intentType: string;
  buildProposal(result: GalleryAnalysisResult, intent: ShareIntent,
    uid: string): ShareIntentProposal | null;
  execute(filesDir: string, proposal: ShareIntentProposal, cancellation?: CancellationToken): Promise<string>;
}

const DAY_MS = 24 * 60 * 60 * 1000;

function localDateKey(date: Date): string {
  let month = (date.getMonth() + 1).toString().padStart(2, '0');
  let day = date.getDate().toString().padStart(2, '0');
  return date.getFullYear().toString() + '-' + month + '-' + day;
}

function shortDate(iso: string): string {
  // 'YYYY-MM-DD' → 'MM-DD'（展示用，解析失败原样返回）
  if (/^\d{4}-\d{2}-\d{2}$/.test(iso)) { return iso.substring(5); }
  return iso;
}

function fieldOf(fields: Record<string, string>, key: string): string {
  let value = fields[key];
  return value === undefined ? '' : value;
}

// —— 行程：车票/机票/酒店确认单 → travel 信号（行前提醒/在途推荐） ——
class TripIntentHandler implements ShareIntentHandler {
  intentType: string = SHARE_INTENT_TRIP;

  buildProposal(_result: GalleryAnalysisResult, intent: ShareIntent,
    uid: string): ShareIntentProposal | null {
    let destination = fieldOf(intent.fields, 'destination');
    let startDate = fieldOf(intent.fields, 'start_date');
    if (destination.length === 0 || !isValidLocalDate(startDate)) { return null; }
    let endDate = fieldOf(intent.fields, 'end_date');
    if (endDate.length === 0) { endDate = startDate; }
    if (!isValidLocalDate(endDate) || endDate < startDate) { return null; }
    // 早于昨天的行程无法提醒，不出卡（saveTripSignal 同款校验，提前到装配期）
    let yesterdayKey = localDateKey(new Date(Date.now() - DAY_MS));
    if (startDate < yesterdayKey) { return null; }
    let fields: Record<string, string> = {
      'destination': destination,
      'start_date': startDate,
      'end_date': endDate
    };
    let summary = destination + ' · ' + shortDate(startDate) +
      (endDate === startDate ? '' : ' ~ ' + shortDate(endDate));
    return {
      uid: uid, intentType: this.intentType, title: '行程',
      summary: summary, actionLabel: '交给旅游助手', fields: fields
    };
  }

  async execute(filesDir: string, proposal: ShareIntentProposal): Promise<string> {
    await saveTripSignal(filesDir, fieldOf(proposal.fields, 'destination'),
      fieldOf(proposal.fields, 'start_date'), fieldOf(proposal.fields, 'end_date'));
    return '行程已添加，将为你提供行前提醒和到达推荐';
  }
}

// —— 快递：取件通知/快递单 → express 信号（取件推荐） ——
class ExpressIntentHandler implements ShareIntentHandler {
  intentType: string = SHARE_INTENT_EXPRESS;

  buildProposal(_result: GalleryAnalysisResult, intent: ShareIntent,
    uid: string): ShareIntentProposal | null {
    // 端侧校验"一定是未取件"（双保险：prompt 也要求已取件不输出此意图）
    if (fieldOf(intent.fields, 'picked_up') === 'true') { return null; }
    let station = fieldOf(intent.fields, 'station');
    let pickupCode = fieldOf(intent.fields, 'pickup_code');
    let trackingNumber = fieldOf(intent.fields, 'tracking_number');
    if (station.length === 0 && pickupCode.length === 0 && trackingNumber.length === 0) { return null; }
    let fields: Record<string, string> = {
      'station': station,
      'pickup_code': pickupCode, 'tracking_number': trackingNumber
    };
    let summary = station.length > 0 ? station : '快递待取';
    if (pickupCode.length > 0) { summary += ' · 取件码 ' + pickupCode; }
    if (trackingNumber.length > 0) { summary += ' · 运单 ' + trackingNumber; }
    return {
      uid: uid, intentType: this.intentType, title: '快递取件',
      summary: summary, actionLabel: '添加取件提醒', fields: fields
    };
  }

  async execute(filesDir: string, proposal: ShareIntentProposal, cancellation?: CancellationToken): Promise<string> {
    const revision = personalIntelligenceSession.capture();
    const identity = personalIntelligenceSession.require();
    const saved = await new ExpressRecordService(filesDir, new DataManagerStorage(), recordOwnerKey(identity)).save({
      sourceKey: proposal.uid, station: fieldOf(proposal.fields, 'station'), pickupCode: fieldOf(proposal.fields, 'pickup_code'),
      trackingNumber: fieldOf(proposal.fields, 'tracking_number'), imagePath: proposal.imageUri
    }, (): boolean => { personalIntelligenceSession.assert(revision, identity.subjectId); return true; }, cancellation);
    if (saved.status === 'cancelled') throw new RecordSaveCancelledError();
    return '取件提醒已添加';
  }
}

// —— 食物：外卖订单/小票/食物照片 → health 沙箱记忆（meal 推荐零改动接通） ——
class FoodIntentHandler implements ShareIntentHandler {
  intentType: string = SHARE_INTENT_FOOD;

  buildProposal(_result: GalleryAnalysisResult, intent: ShareIntent,
    uid: string): ShareIntentProposal | null {
    let foods = fieldOf(intent.fields, 'foods');
    if (foods.length === 0) { return null; }
    let meal = fieldOf(intent.fields, 'meal');
    let time = fieldOf(intent.fields, 'time');
    let fields: Record<string, string> = {
      'meal': meal, 'foods': foods, 'time': time, 'foods_json': fieldOf(intent.fields, 'foods_json')
    };
    let summary = (meal.length > 0 ? meal + ' · ' : '') + foods;
    return {
      uid: uid, intentType: this.intentType, title: '饮食记录',
      summary: summary, actionLabel: '记给健康助手', fields: fields
    };
  }

  async execute(filesDir: string, proposal: ShareIntentProposal, cancellation?: CancellationToken): Promise<string> {
    let meal = fieldOf(proposal.fields, 'meal');
    let foods = fieldOf(proposal.fields, 'foods');
    let time = fieldOf(proposal.fields, 'time');
    let items = foods.split(/[、,，;；]/).filter((name: string): boolean => name.trim().length > 0)
      .map((name: string): MealFood => ({ name: name.trim(), portion: '', nutritionSource: 'unknown' }));
    const structured = fieldOf(proposal.fields, 'foods_json');
    if (structured.length > 0) items = parseJsonCompat<MealFood[]>(structured);
    let eatenAt = new Date().toISOString();
    if (time.length > 0) eatenAt = canonicalMealTime(time.replace(' ', 'T'));
    let category = meal === '早餐' ? 'breakfast' : meal === '午餐' ? 'lunch' : meal === '晚餐' ? 'dinner' :
      (meal === '宵夜' || meal === '夜宵') ? 'late' : meal === '闲时' ? 'snack' : recTimeSlotOf(new Date(eatenAt));
    if (category === 'non-meal') category = 'snack';
    const draft: MealDraft = { category, eatenAt, foods: items, attachments: [], source: 'share', sourceKey: proposal.uid };
    const saved = await HealthMealService.forDirectory(filesDir).save(draft, proposal.imageUri === undefined ? [] : [proposal.imageUri], [], undefined, cancellation);
    if (saved === null) throw new RecordSaveCancelledError();
    return '已记入健康助手的饮食记录';
  }
}

// 注册表：新意图 = 新 handler 文件 + 这里加一行（可扩展铁律）
const INTENT_HANDLERS: ShareIntentHandler[] = [
  new TripIntentHandler(),
  new ExpressIntentHandler(),
  new FoodIntentHandler()
];

export class ShareIntentRouter {
  static buildProposals(result: GalleryAnalysisResult, insight: ShareInsight): ShareIntentProposal[] {
    let proposals: ShareIntentProposal[] = [];
    for (let i = 0; i < insight.intents.length; i++) {
      let intent = insight.intents[i];
      for (let h = 0; h < INTENT_HANDLERS.length; h++) {
        let handler = INTENT_HANDLERS[h];
        if (handler.intentType !== intent.type) { continue; }
        let uid = result.id + '#' + intent.type + '#' + i.toString();
        let proposal = handler.buildProposal(result, intent, uid);
        if (proposal !== null) { proposal.imageUri = result.uri; proposals.push(proposal); }
      }
    }
    return proposals;
  }

  /** 用户点确认后执行；返回 toast 文案。未知 intentType 抛错（编程错误早暴露）。 */
  static async execute(filesDir: string, proposal: ShareIntentProposal, cancellation?: CancellationToken): Promise<string> {
    for (let h = 0; h < INTENT_HANDLERS.length; h++) {
      if (INTENT_HANDLERS[h].intentType === proposal.intentType) {
        return INTENT_HANDLERS[h].execute(filesDir, proposal, cancellation);
      }
    }
    throw new Error('unknown intent type: ' + proposal.intentType);
  }
}
