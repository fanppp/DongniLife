import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { GalleryAnalysisResult } from './gallery/GalleryTypes';
import { ShareInsight, ShareIntent, SHARE_INTENT_TRIP, SHARE_INTENT_EXPRESS, SHARE_INTENT_FOOD } from './ShareInsightService';
import { saveTripSignal, isValidLocalDate } from '../agents/travel/TripSignalWriter';
import { RecSignals, REC_SIGNALS_FILE_EXPRESS } from '../recommend/RecSignals';
import { RecSignal } from '../recommend/RecTypes';
import { SubAgentSandbox } from '../agents/SubAgentSandbox';
import { SubAgentMemory } from '../agents/SubAgentMemory';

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
}

export interface ShareIntentHandler {
  intentType: string;
  buildProposal(result: GalleryAnalysisResult, intent: ShareIntent,
    uid: string): ShareIntentProposal | null;
  execute(filesDir: string, proposal: ShareIntentProposal): Promise<string>;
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
    if (station.length === 0 && pickupCode.length === 0) { return null; }
    let fields: Record<string, string> = {
      'station': station,
      'pickup_code': pickupCode
    };
    let summary = station.length > 0 ? station : '快递待取';
    if (pickupCode.length > 0) { summary += ' · 取件码 ' + pickupCode; }
    return {
      uid: uid, intentType: this.intentType, title: '快递取件',
      summary: summary, actionLabel: '添加取件提醒', fields: fields
    };
  }

  async execute(filesDir: string, proposal: ShareIntentProposal): Promise<string> {
    let storage = new DataManagerStorage();
    let signal: RecSignal = {
      // uid 含装配期 result.id，同图重复确认走 add 同 id 覆盖（幂等）
      id: proposal.uid,
      kind: 'express',
      place: fieldOf(proposal.fields, 'station'),
      // ExpressScenario.buildDesc 把 order 当取件码展示（'取件码 '+order）——字段映射对齐
      order: fieldOf(proposal.fields, 'pickup_code'),
      time: '',
      detectedAt: new Date().toISOString()
    };
    new RecSignals(filesDir, storage, REC_SIGNALS_FILE_EXPRESS).add(signal);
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
      'meal': meal, 'foods': foods, 'time': time
    };
    let summary = (meal.length > 0 ? meal + ' · ' : '') + foods;
    return {
      uid: uid, intentType: this.intentType, title: '饮食记录',
      summary: summary, actionLabel: '记给健康助手', fields: fields
    };
  }

  async execute(filesDir: string, proposal: ShareIntentProposal): Promise<string> {
    let meal = fieldOf(proposal.fields, 'meal');
    let foods = fieldOf(proposal.fields, 'foods');
    let time = fieldOf(proposal.fields, 'time');
    // 刻意含 '吃了' 关键词：meal 场景 MEAL_KEYWORDS 现有解析直接命中（设计稿 §3.3）
    let text = '用户用餐记录：' + (meal.length > 0 ? meal : '这一餐') + ' 吃了 ' + foods +
      '（来源：截图分享' + (time.length > 0 ? ' ' + time : '') + '）';
    let storage = new DataManagerStorage();
    let sandbox = new SubAgentSandbox(filesDir, 'health', storage);
    sandbox.ensureBaseDirs();
    await new SubAgentMemory(sandbox).add(text, 'main');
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
        if (proposal !== null) { proposals.push(proposal); }
      }
    }
    return proposals;
  }

  /** 用户点确认后执行；返回 toast 文案。未知 intentType 抛错（编程错误早暴露）。 */
  static async execute(filesDir: string, proposal: ShareIntentProposal): Promise<string> {
    for (let h = 0; h < INTENT_HANDLERS.length; h++) {
      if (INTENT_HANDLERS[h].intentType === proposal.intentType) {
        return INTENT_HANDLERS[h].execute(filesDir, proposal);
      }
    }
    throw new Error('unknown intent type: ' + proposal.intentType);
  }
}
