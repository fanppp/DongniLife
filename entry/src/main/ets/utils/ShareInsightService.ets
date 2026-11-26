import { AppLogger } from './AppLogger';
import { CloudModelConfig } from '../ports/model/CloudModelConfig';
import { MainCloudGateway } from '../ports/model/MainCloudGateway';
import { parseJsonCompat } from './JsonCompat';
import { GalleryAnalysisResult } from './gallery/GalleryTypes';

export interface ShareTodoSignal {
  type: string;
  deadline: string;
  text: string;
}

export interface ShareStructuredInfo {
  time: string;
  place: string;
  persons: string;
  amount: string;
  order: string;
  travel: string;
}

// 端侧校验后的单条可执行意图（IntentRoutingDesign §3.1）：
// type 已在注册表白名单内；fields 逐字段固化为 string，下游不再碰 Object。
export interface ShareIntent {
  type: string;          // 'trip' | 'express' | 'food'
  confidence: number;    // 0~1
  detail: string;        // 一句话摘要（展示用）
  fields: Record<string, string>;
}

// 截图分享洞察：在图库分析（摘要/分类/细节）之上，用云端文本模型提取
// 结构化信息、领域关联、敏感标记、下一步建议和待办信号（PRD 8.5 步骤 3-5）。
export interface ShareInsight {
  domains: string[];
  sensitive: boolean;
  nextSteps: string[];
  facts: string[];
  todo: ShareTodoSignal | null;
  structured: ShareStructuredInfo;
  intents: ShareIntent[];
  modelGenerated: boolean;
}

const DOMAIN_LABELS: string[] = ['健康', '旅游', '日程', '待办', '资料'];

// 意图类型白名单 = ShareIntentRouter 注册表登记的 intentType（IntentRoutingDesign §3.2）。
export const SHARE_INTENT_TRIP: string = 'trip';
export const SHARE_INTENT_EXPRESS: string = 'express';
export const SHARE_INTENT_FOOD: string = 'food';
const INTENT_TYPES: string[] = [SHARE_INTENT_TRIP, SHARE_INTENT_EXPRESS, SHARE_INTENT_FOOD];
const INTENT_MAX_COUNT: number = 3;
const INTENT_MIN_CONFIDENCE: number = 0.5;

export function createEmptyShareInsight(): ShareInsight {
  return {
    domains: [],
    sensitive: false,
    nextSteps: [],
    facts: [],
    todo: null,
    structured: { time: '', place: '', persons: '', amount: '', order: '', travel: '' },
    intents: [],
    modelGenerated: false
  };
}

// 模型不可用时的兜底：按图库分类映射领域关联。
export function fallbackShareInsight(result: GalleryAnalysisResult): ShareInsight {
  let insight = createEmptyShareInsight();
  let category = result.category;
  if (category === '餐饮' || category === '健康') { insight.domains.push('健康'); }
  if (category === '出行') { insight.domains.push('旅游', '日程'); }
  if (category === '聊天') { insight.domains.push('日程', '待办'); }
  if (category === '文档' || category === '工作') { insight.domains.push('待办'); }
  if (category === '购物') { insight.domains.push('待办'); }
  return insight;
}

export interface InsightIntentJson {
  type?: string;
  confidence?: number;
  detail?: string;
  fields?: Record<string, Object>;
}

interface InsightModelJson {
  domains?: string[];
  sensitive?: boolean;
  next_steps?: string[];
  facts?: string[];
  todo?: Record<string, Object>;
  intents?: InsightIntentJson[];
  time?: string;
  place?: string;
  persons?: string;
  amount?: string;
  order?: string;
  travel?: string;
}

export class ShareInsightService {
  static async analyze(result: GalleryAnalysisResult, config: CloudModelConfig,
    client: MainCloudGateway): Promise<ShareInsight> {
    let prompt = ShareInsightService.buildPrompt(result);
    try {
      let raw = await client.chatPlanner(prompt, config);
      let parsed = ShareInsightService.parse(raw);
      if (parsed !== null) {
        parsed.modelGenerated = true;
        return parsed;
      }
      AppLogger.warn('Share', 'insight model output unparsable, fallback');
    } catch (e) {
      AppLogger.warnCause('Share', 'insight model call failed, fallback', e as Error);
    }
    return fallbackShareInsight(result);
  }

  private static buildPrompt(result: GalleryAnalysisResult): string {
    let source = '标题：' + result.title +
      '\n分类：' + result.category +
      '\n摘要：' + result.summary;
    if (result.details.length > 0) {
      source += '\n细节：' + result.details.join('；');
    }
    if (result.ocrText.length > 0) {
      source += '\nOCR 文字（截断 2000 字）：' + result.ocrText.substring(0, 2000);
    }
    return '你是个人助手的截图理解模块。用户从系统分享了一张截图，图库分析器已给出初步结果：\n' + source + '\n\n' +
      '请基于以上内容输出一个紧凑 JSON 对象（不要 Markdown、不要解释、不要代码块），结构如下：\n' +
      '{"domains":[],"sensitive":false,"next_steps":[],"facts":[],"todo":null,"intents":[],' +
      '"time":"","place":"","persons":"","amount":"","order":"","travel":""}\n' +
      '字段说明：\n' +
      '- domains：内容关联的领域，只能从 ' + DOMAIN_LABELS.join('、') + ' 中选，可多选，无关联给空数组；\n' +
      '- sensitive：是否包含个人敏感资料（证件号、住址、病历、密码等），true/false；\n' +
      '- next_steps：给用户的一两条可执行下一步建议（简短中文）；\n' +
      '- facts：值得长期记住的事实（用户明确说过的信息才提取，不要推测），最多 5 条；\n' +
      '- todo：如果截图里有明确要办的事，给 {"type":"attend","deadline":"YYYY-MM-DD 或空","text":"要做的事"}；没有给 null。type 只能从 buy、pay、pickup、order、renew、book、repair、appointment、attend、plan、depart、check_in、reimburse、other 中选；\n' +
      '- intents：截图里可执行的结构化意图，数组，最多 3 条，按把握程度降序。每条：{"type":"trip|express|food","confidence":0.9,"detail":"一句话","fields":{...}}。' +
      'type=trip（车票/机票/酒店确认单/行程单）时 fields 给 {"destination":"标准城市名，如：杭州，不要区县或景点名","start_date":"YYYY-MM-DD","end_date":"YYYY-MM-DD 或空"}；' +
      'type=express（快递单/取件通知）时 fields 给 {"station":"驿站或地点","pickup_code":"取件码或空","tracking_number":"运单号或空","picked_up":"true 或 false"}，已取件的不输出此意图；' +
      'type=food（外卖订单/餐厅小票/食物照片）时 fields 给 {"meal":"早餐|午餐|晚餐|夜宵|闲时 或空","foods":"食物简述","time":"YYYY-MM-DD HH:mm 或空","foods_json":"JSON数组编码为字符串"}。foods_json每项包含name食物名、portion份量说明、可选calories热量kcal/protein蛋白质g/fat脂肪g/carbs碳水g，以及nutritionSource为user（明确标注数值）、estimate（估算）或unknown（无法判断，省略数值）。数值是该份食物总量，不把未知值填0，估算必须标estimate；' +
      '没有可执行意图给空数组。不确定就降低 confidence，不要编造字段；\n' +
      '- time/place/persons/amount/order/travel：从内容中提取的时间、地点、人物、金额、订单号、行程信息，字符串，没有给空字符串。';
  }

  private static parse(raw: string): ShareInsight | null {
    let text = raw.trim();
    let start = text.indexOf('{');
    let end = text.lastIndexOf('}');
    if (start < 0 || end <= start) { return null; }
    try {
      let json = parseJsonCompat<InsightModelJson>(text.substring(start, end + 1));
      let insight = createEmptyShareInsight();
      if (Array.isArray(json.domains)) {
        (json.domains as string[]).forEach((domain: string) => {
          if (DOMAIN_LABELS.indexOf(domain) >= 0 && insight.domains.indexOf(domain) < 0) {
            insight.domains.push(domain);
          }
        });
      }
      insight.sensitive = json.sensitive === true;
      if (Array.isArray(json.next_steps)) {
        insight.nextSteps = (json.next_steps as string[]).filter((item: string): boolean =>
          typeof item === 'string' && item.trim().length > 0).slice(0, 3);
      }
      if (Array.isArray(json.facts)) {
        insight.facts = (json.facts as string[]).filter((item: string): boolean =>
          typeof item === 'string' && item.trim().length > 0).slice(0, 5);
      }
      if (json.todo !== undefined && json.todo !== null && typeof json.todo === 'object') {
        let todoText = ShareInsightService.stringOf(json.todo, 'text');
        if (todoText.length > 0) {
          insight.todo = {
            type: ShareInsightService.stringOf(json.todo, 'type') || 'other',
            deadline: ShareInsightService.stringOf(json.todo, 'deadline'),
            text: todoText
          };
        }
      }
      insight.intents = ShareInsightService.parseIntents(json.intents);
      insight.structured = {
        time: ShareInsightService.stringOf(json as Record<string, Object>, 'time'),
        place: ShareInsightService.stringOf(json as Record<string, Object>, 'place'),
        persons: ShareInsightService.stringOf(json as Record<string, Object>, 'persons'),
        amount: ShareInsightService.stringOf(json as Record<string, Object>, 'amount'),
        order: ShareInsightService.stringOf(json as Record<string, Object>, 'order'),
        travel: ShareInsightService.stringOf(json as Record<string, Object>, 'travel')
      };
      return insight;
    } catch (e) {
      return null;
    }
  }

  private static stringOf(map: Record<string, Object>, key: string): string {
    let value = map[key];
    if (typeof value === 'string') { return value.trim(); }
    if (typeof value === 'number' || typeof value === 'boolean') { return String(value); }
    return '';
  }

  // 意图解析纪律（IntentRoutingDesign §3.2）：type 白名单 + confidence 门槛，
  // fields 逐字段 stringOf 固化；不合格整条丢弃，按 confidence 降序取前 INTENT_MAX_COUNT。
  // public：评测直调（ShareIntentEvalCases）。
  static parseIntents(raw: InsightIntentJson[] | undefined): ShareIntent[] {
    let intents: ShareIntent[] = [];
    if (!Array.isArray(raw)) { return intents; }
    for (let i = 0; i < raw.length; i++) {
      let item = raw[i];
      if (item === null || typeof item !== 'object') { continue; }
      let type = typeof item.type === 'string' ? item.type.trim() : '';
      if (INTENT_TYPES.indexOf(type) < 0) { continue; }
      let confidence = typeof item.confidence === 'number' ? item.confidence : NaN;
      if (isNaN(confidence) || confidence < INTENT_MIN_CONFIDENCE) { continue; }
      let fields: Record<string, string> = {};
      if (item.fields !== undefined && item.fields !== null && typeof item.fields === 'object') {
        let keys = Object.keys(item.fields);
        for (let k = 0; k < keys.length; k++) {
          fields[keys[k]] = ShareInsightService.stringOf(item.fields, keys[k]);
        }
      }
      let detail = typeof item.detail === 'string' ? item.detail.trim() : '';
      intents.push({ type: type, confidence: confidence, detail: detail, fields: fields });
    }
    intents.sort((a: ShareIntent, b: ShareIntent): number => b.confidence - a.confidence);
    return intents.slice(0, INTENT_MAX_COUNT);
  }
}
