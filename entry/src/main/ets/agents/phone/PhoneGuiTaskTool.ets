import { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { buildQwenTaskHandoff } from '../../domain/home/HomeTaskSuggestion';

// 主 Agent 的手机 GUI 工具（参考 mobiinfra-oh 的 MobileGuiTaskTool）：
// 模型给出任务描述，用户确认后由云端 Agent 操作本机应用完成。
// 本文件只定义工具契约与返回协议；确认弹窗和执行链路经 PhoneGuiTaskPort 注入。

export const MOBILE_GUI_TASK_TOOL_NAME: string = 'run_mobile_gui_task';
export const PHONE_GUI_TASK_DEFAULT_MAX_STEPS: number = 20;
export const PHONE_GUI_TASK_MAX_STEPS_LIMIT: number = 50;

type PhoneGuiTaskJsonValue = Object | string | number | boolean | null;

export interface PhoneGuiTaskRequest {
  task: string;
  maxSteps: number;
}

export interface PhoneGuiTaskRunResult {
  ok: boolean;
  status: string;
  errorCode: string;
  error: string;
  recoverable: boolean;
  summary: string;
  returnedToApp: boolean;
  targetApp: string;
  packageName: string;
  actions: string[];
}

// 工具只负责组织参数和结果：人工确认由 Harness 在任务启动前统一完成，工具本身不弹确认框。
export interface PhoneGuiTaskPort {
  run: (request: PhoneGuiTaskRequest) => Promise<PhoneGuiTaskRunResult>;
  cancel: () => void;
  // 手机任务比普通模型调用耗时得多：用它延长本轮对话的时限，覆盖等待用户确认的时间。
  extendDeadline?: (durationMs: number) => boolean;
}

// 等待用户确认弹窗的时长上限；确认后的执行阶段由页面层让对话跟随任务的剩余时限。
export const PHONE_GUI_TASK_CONFIRM_WAIT_MS: number = 5 * 60 * 1000;

export interface PhoneGuiTaskToolResponse {
  ok: boolean;
  status: string;
  summary?: string;
  returned_to_app?: boolean;
  target_app?: string;
  package_name?: string;
  actions?: string[];
  error_code?: string;
  error?: string;
  recoverable?: boolean;
}

interface PhoneGuiTaskArguments {
  task?: string;
  max_steps?: number;
}

interface PhoneGuiTaskSchemaField {
  type: string;
  description: string;
}

interface PhoneGuiTaskToolProperties {
  task: PhoneGuiTaskSchemaField;
  max_steps: PhoneGuiTaskSchemaField;
}

interface PhoneGuiTaskToolParameters {
  type: string;
  description: string;
  properties: PhoneGuiTaskToolProperties;
  required: string[];
  additionalProperties: boolean;
}

export interface PhoneGuiTaskArgumentValidation {
  ok: boolean;
  request: PhoneGuiTaskRequest;
  errorCode: string;
  error: string;
}

const PHONE_GUI_TASK_CONFIRMATION_CANCELLED_CODE: string = 'user_cancelled';

export function phoneGuiTaskRunResult(ok: boolean, status: string, errorCode: string, error: string,
  recoverable: boolean, summary: string = '', returnedToApp: boolean = false, targetApp: string = '',
  packageName: string = '', actions: string[] = []): PhoneGuiTaskRunResult {
  let result: PhoneGuiTaskRunResult = {
    ok: ok,
    status: status,
    errorCode: errorCode,
    error: error,
    recoverable: recoverable,
    summary: summary,
    returnedToApp: returnedToApp,
    targetApp: targetApp,
    packageName: packageName,
    actions: actions
  };
  return result;
}

export function createPhoneGuiTaskTool(port: PhoneGuiTaskPort): ChatTool {
  let tool: ChatTool = {
    name: MOBILE_GUI_TASK_TOOL_NAME,
    description: '让云端 Agent 实际操作本机 App 来完成用户要求的一件事（如打开、搜索、查看、比价、选购），执行前会弹窗请用户确认。' +
      '这是你操作手机的唯一途径：用户要在某个 App 里完成具体操作，或要把需求交给千问 App 时，必须调用本工具，' +
      '不能只用文字给出步骤、建议，也不能声称已经操作。每次新的手机操作请求都要重新调用，之前做过的不算这次已做。' +
      '不适用：只是咨询、解释、闲聊或征求建议；查询本 App 已记录的记忆和事件；记录餐食、行程等由子智能体负责的数据——这些用各自的工具，不要操作手机。',
    parameters: phoneGuiTaskToolParameters(),
    strict: false,
    // 手机任务由步数上限和对话总时限约束，不适用对话运行时默认的 30 秒工具级超时。
    timeoutMs: 0,
    terminalResultMessage: phoneGuiTaskTerminalResultMessage,
    execute: async (argsText: string, _context: ChatToolExecutionContext): Promise<string> => {
      let validation = normalizePhoneGuiTaskArguments(argsText);
      if (!validation.ok) {
        return phoneGuiTaskToolResponse(phoneGuiTaskRunResult(false, 'failed', 'invalid_arguments',
          validation.error, false));
      }
      // 聊天被取消时同步停止手机操作，避免对话已停、手机仍在继续点按。
      if (_context.cancellation !== undefined) _context.cancellation.throwIfCancelled();
      let unsubscribe: () => void = (): void => {};
      if (_context.cancellation !== undefined) {
        unsubscribe = _context.cancellation.onCancel((): void => port.cancel());
      }
      try {
        // 人工确认由 Harness 在任务启动前统一完成（未获确认的任务不会启动）；
        // 等待确认可能较久，先延长本轮对话的时限，执行阶段再跟随任务的剩余时限。
        if (port.extendDeadline !== undefined) port.extendDeadline(PHONE_GUI_TASK_CONFIRM_WAIT_MS);
        let runResult: PhoneGuiTaskRunResult;
        try {
          runResult = await port.run(validation.request);
        } catch (e) {
          let err = e as Error;
          return phoneGuiTaskToolResponse(phoneGuiTaskRunResult(false, 'failed', 'phone_task_failed',
            '手机 GUI 任务执行失败：' + err.message, true));
        }
        // 等待确认期间对话可能已被停止：此时不再把结果交给模型。
        if (_context.cancellation !== undefined) _context.cancellation.throwIfCancelled();
        return phoneGuiTaskToolResponse(runResult);
      } finally {
        unsubscribe();
      }
    }
  };
  return tool;
}

export function phoneGuiTaskToolParameters(): Object {
  let properties: PhoneGuiTaskToolProperties = {
    task: stringSchema('根据用户需要下发执行的手机 GUI 任务，写成一句明确的操作目标并带上用户已说明的条件。' +
      '例如“在淘宝搜索300元以内的通勤背包，不下单”。'),
    max_steps: numberSchema('可选的最大执行步数。非正数回退默认值 20，超过 50 时截断为 50。')
  };
  let schema: PhoneGuiTaskToolParameters = {
    type: 'object',
    description: '执行一个需要手机 GUI 操作的高层任务。',
    properties: properties,
    required: ['task'],
    additionalProperties: false
  };
  return schema as Object;
}

export function normalizePhoneGuiTaskArguments(argsText: string): PhoneGuiTaskArgumentValidation {
  try {
    let text = argsText.trim().length === 0 ? '{}' : argsText.trim();
    let parsed = parseJsonCompat<PhoneGuiTaskJsonValue>(text);
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('Tool arguments must be a JSON object.');
    }
    let args = parsed as PhoneGuiTaskArguments;
    assertAllowedFields(parsed);
    let task = readRequiredStringField(args.task, 'task');
    if (task.length === 0) {
      throw new Error('task 不能为空。');
    }
    let accepted: PhoneGuiTaskArgumentValidation = {
      ok: true,
      request: { task: task, maxSteps: readMaxSteps(args.max_steps) },
      errorCode: '',
      error: ''
    };
    return accepted;
  } catch (e) {
    let err = e as Error;
    let rejected: PhoneGuiTaskArgumentValidation = {
      ok: false,
      request: { task: '', maxSteps: PHONE_GUI_TASK_DEFAULT_MAX_STEPS },
      errorCode: 'invalid_arguments',
      error: err.message
    };
    return rejected;
  }
}

export function phoneGuiTaskToolResponse(result: PhoneGuiTaskRunResult): string {
  let response: PhoneGuiTaskToolResponse = {
    ok: result.ok,
    status: result.status,
    returned_to_app: result.returnedToApp
  };
  if (result.summary.length > 0) { response.summary = result.summary; }
  if (result.targetApp.length > 0) {
    response.target_app = result.targetApp;
    response.package_name = result.packageName;
    response.actions = result.actions.slice(0, 30);
  }
  if (!result.ok) {
    response.error_code = result.errorCode;
    response.error = result.error;
    response.recoverable = result.recoverable;
  }
  return stringifyJsonCompat(response as Object);
}

/**
 * 用户明确拒绝或取消手机操作时，阻止 ReAct 继续请求模型并再次弹出确认框。
 * 仅处理用户意图型终止状态；HDC、模型连接等技术问题仍允许聊天模型决定是否重试或给出替代建议。
 */
export function phoneGuiTaskTerminalResultMessage(content: string): string | null {
  try {
    let response = parseJsonCompat<PhoneGuiTaskToolResponse>(content);
    if (response === null) { return null; }
    if (response.status === 'rejected' || response.error_code === 'user_rejected') {
      return '已按您的选择拒绝执行手机 GUI 任务。';
    }
    if (response.status === 'cancelled' || response.error_code === PHONE_GUI_TASK_CONFIRMATION_CANCELLED_CODE) {
      return '已取消手机 GUI 任务，未继续执行任何手机操作。';
    }
  } catch (e) {
    // 非本工具的终止协议，按普通结果继续处理。
  }
  return null;
}

/**
 * 主聊天 system prompt 的手机操作路由块：告诉模型何时调用 run_mobile_gui_task。
 */
export function buildPhoneGuiRoutingPromptBlock(): string {
  return '# 手机操作工具\n' +
    '用户要求在手机 App 里完成一件具体的事（如在淘宝搜索或购买商品、点外卖、查询车票、打开或查看某个应用），' +
    '或希望把需求交给千问 App 处理时，必须调用 run_mobile_gui_task 工具，不要只回复操作步骤、建议或卡片。' +
    '只说了目标时（例如“淘宝购买华为Mate 80 Pro”）也直接调用工具，由用户在确认弹窗中决定是否执行。' +
    'task 写成一句明确的目标，带上用户已说明的条件（平台、商品、数量、预算等）。' +
    '\n你本人不能直接操作手机，只有 run_mobile_gui_task 工具能操作。没有调用这个工具并拿到它的返回结果之前，' +
    '不能说你已经打开、搜索、查看、下单、发送或完成了任何手机操作，也不能把历史对话中“已完成”的说法当成本次已经完成的依据。' +
    '用户每次提出新的手机操作需求，都必须重新调用工具，即使之前做过同样的操作。' +
    '\n调用后 App 会弹窗请用户确认，确认后才会操作手机；用户拒绝或取消时本轮会终止，不要再发起同一任务。\n' +
    '购买、下单、支付、转账、发送消息类任务，除非用户明确要求完成，否则在 task 里写明停止点（如"不下单""不支付""不发送"），只做到用户要求的那一步。\n' +
    '需要交给千问时，task 写成：' + buildQwenTaskHandoff('<需求>') + '。\n' +
    '工具返回 ok=true 表示手机操作已按任务执行完成，回答时以返回的 target_app 和 actions 为准，' +
    '不要超出任务范围宣称已下单、已支付或已发送；ok=false 时如实说明 error 里的原因（如未配置手机 HDC 或云端模型），不要宣称已完成。';
}

function assertAllowedFields(args: Object): void {
  let allowed: string[] = ['task', 'max_steps'];
  let keys = Object.keys(args);
  for (let i = 0; i < keys.length; i++) {
    let key = keys[i];
    if (allowed.indexOf(key) < 0) {
      throw new Error('Unsupported run_mobile_gui_task argument: ' + key);
    }
  }
}

function readRequiredStringField(value: string | undefined, key: string): string {
  if (value === undefined) {
    return '';
  }
  if (typeof value !== 'string') {
    throw new Error(key + ' must be a string.');
  }
  return value.trim();
}

function readMaxSteps(value: number | undefined): number {
  // 非正数回退默认值；过大值截断到上限，避免后续执行器被异常步数拖慢。
  if (value === undefined) {
    return PHONE_GUI_TASK_DEFAULT_MAX_STEPS;
  }
  if (typeof value !== 'number' || !isFinite(value)) {
    throw new Error('max_steps must be a number.');
  }
  let normalized = Math.floor(value);
  if (normalized <= 0) {
    return PHONE_GUI_TASK_DEFAULT_MAX_STEPS;
  }
  if (normalized > PHONE_GUI_TASK_MAX_STEPS_LIMIT) {
    return PHONE_GUI_TASK_MAX_STEPS_LIMIT;
  }
  return normalized;
}

function stringSchema(description: string): PhoneGuiTaskSchemaField {
  let schema: PhoneGuiTaskSchemaField = {
    type: 'string',
    description: description
  };
  return schema;
}

function numberSchema(description: string): PhoneGuiTaskSchemaField {
  let schema: PhoneGuiTaskSchemaField = {
    type: 'number',
    description: description
  };
  return schema;
}
