import { http } from '@kit.NetworkKit';
import { AppRequests } from '../utils/AppRequests';
import { parseJsonCompat } from '../utils/JsonCompat';
import { AppLogger } from '../utils/AppLogger';
import {
  IDecisionModelClient,
  RecChoiceQuestion,
  RecDecisionAnswer,
  RecDecisionQuestion,
  REC_DECISION_KIND_CHOICE,
  REC_DECISION_KIND_SCORE,
  REC_SCORE_MAX,
  REC_SCORE_MIN
} from './RecTypes';

// 决策层（设计稿 §6.2）：端侧规则优先 + Jev 可插拔 + 回退链。
// IDecisionModelClient 与生成模型 CloudModelClient 刻意分离（决策契约 ≠ 文本契约）。
// available() 只表配置态；decide() 失败/超时抛错，编排层统一回退 RuleDecisionClient。

const MODULE = 'RecDecision';

// —— 端侧规则决策（默认，永远可用，零网络） ——

export class RuleDecisionClient implements IDecisionModelClient {
  decide(state: string, questions: RecDecisionQuestion[]): Promise<RecDecisionAnswer[]> {
    let answers: RecDecisionAnswer[] = [];
    for (let i = 0; i < questions.length; i++) {
      let q = questions[i];
      let answer: RecDecisionAnswer = { name: q.name, value: '', confidence: 1.0 };
      if (q.kind === REC_DECISION_KIND_SCORE) {
        // 规则后端不做语义评分，返回中位档（编排层的粗排分才是主排序依据）
        answer.value = '3';
      } else {
        answer.value = 'rule';
        answer.confidence = 0.0; // 规则后端不对 choice/noul 表态
      }
      answers.push(answer);
    }
    return Promise.resolve(answers);
  }

  available(): boolean {
    return true;
  }
}

// —— 测试注入替身（P1 验收用，验回退链与契约，不接真实网络） ——

export class FakeJevClient implements IDecisionModelClient {
  private answers: RecDecisionAnswer[];
  private shouldThrow: boolean;
  private configReady: boolean;
  lastState: string = ''; // 供脱敏隔离断言读取

  constructor(answers: RecDecisionAnswer[], shouldThrow: boolean = false, configReady: boolean = true) {
    this.answers = answers;
    this.shouldThrow = shouldThrow;
    this.configReady = configReady;
  }

  decide(state: string, questions: RecDecisionQuestion[]): Promise<RecDecisionAnswer[]> {
    this.lastState = state;
    if (this.shouldThrow) {
      return Promise.reject(new Error('fake jev network failure'));
    }
    return Promise.resolve(this.answers.slice());
  }

  available(): boolean {
    return this.configReady;
  }
}

// —— Jev 真实客户端（可选，配置门控；P1 不接网，独立验收项联调） ——

interface JevQuestionPayload {
  type: string;
  name: string;
  prompt: string;
  options?: string[];
}

interface JevRequestPayload {
  model: string;
  state: string;
  questions: JevQuestionPayload[];
}

interface JevAnswerItem {
  name?: string;
  value?: string | number | boolean;
  confidence?: number;
  probability?: number;
}

interface JevResponsePayload {
  answers?: JevAnswerItem[];
}

const JEV_DEFAULT_MODEL = 'jev-1.13.0';
const JEV_TIMEOUT_MS = 3000;

export class JevClient implements IDecisionModelClient {
  private apiKey: string;
  private baseUrl: string;
  private model: string;

  constructor(apiKey: string, baseUrl: string = 'https://api.typesafe.ai/v1/systemone',
    model: string = JEV_DEFAULT_MODEL) {
    this.apiKey = apiKey.trim();
    this.baseUrl = baseUrl;
    this.model = model;
  }

  available(): boolean {
    // 仅表配置态：key 齐备。网络可达性由 decide() 的超时/错误暴露，编排层回退。
    return this.apiKey.length > 0;
  }

  async decide(state: string, questions: RecDecisionQuestion[]): Promise<RecDecisionAnswer[]> {
    if (!this.available()) {
      throw new Error('jev not configured');
    }
    let payload = this.buildRequest(state, questions);
    let responseText = await this.post(payload);
    return this.parseResponse(responseText);
  }

  private buildRequest(state: string, questions: RecDecisionQuestion[]): JevRequestPayload {
    let payloads: JevQuestionPayload[] = [];
    for (let i = 0; i < questions.length; i++) {
      let q = questions[i];
      let item: JevQuestionPayload = { type: q.kind, name: q.name, prompt: q.prompt };
      if (q.kind === REC_DECISION_KIND_CHOICE) {
        // 判别联合收窄到 RecChoiceQuestion，取 options（非内联类型）
        let choice = q as RecChoiceQuestion;
        item.options = choice.options;
      }
      payloads.push(item);
    }
    return { model: this.model, state: state, questions: payloads };
  }

  private async post(payload: JevRequestPayload): Promise<string> {
    let httpReq = AppRequests.createHttp();
    try {
      let response = await httpReq.request(this.baseUrl, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Be' + 'arer ' + this.apiKey
        },
        extraData: JSON.stringify(payload),
        connectTimeout: JEV_TIMEOUT_MS,
        readTimeout: JEV_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      });
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new Error('jev HTTP ' + response.responseCode.toString());
      }
      return String(response.result);
    } finally {
      AppRequests.destroyHttp(httpReq);
    }
  }

  private parseResponse(text: string): RecDecisionAnswer[] {
    let parsed = parseJsonCompat<JevResponsePayload>(text);
    let answers: RecDecisionAnswer[] = [];
    if (parsed === null || typeof parsed !== 'object' || !Array.isArray(parsed.answers)) {
      throw new Error('jev response malformed');
    }
    for (let i = 0; i < parsed.answers.length; i++) {
      let item = parsed.answers[i];
      let name = typeof item.name === 'string' ? item.name : '';
      if (name.length === 0) { continue; }
      let value = this.normalizeValue(item.value);
      let confidence = typeof item.confidence === 'number' ? item.confidence :
        (typeof item.probability === 'number' ? item.probability : 0);
      answers.push({ name: name, value: value, confidence: this.clamp01(confidence) });
    }
    return answers;
  }

  private normalizeValue(value: string | number | boolean | undefined): string {
    if (typeof value === 'number') {
      let n = Math.round(value);
      if (n < REC_SCORE_MIN) { n = REC_SCORE_MIN; }
      if (n > REC_SCORE_MAX) { n = REC_SCORE_MAX; }
      return n.toString();
    }
    if (typeof value === 'boolean') { return value ? 'yes' : 'no'; }
    return typeof value === 'string' ? value : '';
  }

  private clamp01(value: number): number {
    if (isNaN(value)) { return 0; }
    if (value < 0) { return 0; }
    if (value > 1) { return 1; }
    return value;
  }
}

// —— 回退链编排（Jev → Rule） ——

export interface DecisionOutcome {
  answers: RecDecisionAnswer[];
  backend: string; // 'jev' | 'rule' | 'rule-fallback'
  elapsedMs: number;
}

/**
 * 先试可插拔后端（Jev），失败/超时/未配置静默回退规则后端，并如实标注 backend。
 */
export async function recDecideWithFallback(primary: IDecisionModelClient,
  state: string, questions: RecDecisionQuestion[]): Promise<DecisionOutcome> {
  let started = Date.now();
  let rule = new RuleDecisionClient();
  if (primary.available()) {
    try {
      let answers = await primary.decide(state, questions);
      return { answers: answers, backend: 'jev', elapsedMs: Date.now() - started };
    } catch (e) {
      let err = e as Error;
      AppLogger.warn('RecDecision', 'primary decision failed, fallback to rule: ' + err.message);
      let fallback = await rule.decide(state, questions);
      return { answers: fallback, backend: 'rule-fallback', elapsedMs: Date.now() - started };
    }
  }
  let answers = await rule.decide(state, questions);
  return { answers: answers, backend: 'rule', elapsedMs: Date.now() - started };
}
