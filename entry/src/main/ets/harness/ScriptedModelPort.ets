import {
  CloudChatCompletionOptions,
  CloudChatCompletionResult,
  CloudChatCompletionStreamCallbacks,
  CloudChatMessage,
  CloudModelPort,
  CloudToolCall,
  CloudToolCallFunction
} from '../utils/CloudModelClient';

// 评测替身（设计稿 §4.7）：按脚本步骤实现 CloudModelPort，替代 ScriptedLoop 的
// 循环级替身——评测覆盖 loop 全链路（ChatReactAgent 真跑）。
// 一致性约束（§8）：同一脚本步骤同时驱动 chatCompletion（直接返回完整结果）与
// chatCompletionStream（content 按 delta 切片回调后返回同一个结果对象），
// 保证 ChatReactAgent.requestCompletion 的 stream/非 stream 分叉读到同一数据源。
// 取消模拟：hangOnStep 指定的步骤永不 resolve，直到 cancelActiveRequests 被调
// （reject），供 harness.abort 链路评测。

export interface ScriptedStep {
  content: string;
  toolCalls: CloudToolCall[];
}

export interface ScriptedModelPortOptions {
  streamChunkSize?: number;  // 流式切片大小，缺省 8 字符
  hangOnStep?: number;       // 第几步（0 起）挂起等待 cancel，缺省不挂起
}

export class ScriptedModelPort implements CloudModelPort {
  private steps: ScriptedStep[];
  private cursor: number = 0;
  private chunkSize: number;
  private hangOnStep: number;
  private cancelRequested: boolean = false;
  private pendingRejects: Array<(err: Error) => void> = [];
  streamCallCount: number = 0;
  nonStreamCallCount: number = 0;

  constructor(steps: ScriptedStep[], options?: ScriptedModelPortOptions) {
    this.steps = steps;
    this.chunkSize = options !== undefined && options.streamChunkSize !== undefined &&
      options.streamChunkSize > 0 ? options.streamChunkSize : 8;
    this.hangOnStep = options !== undefined && options.hangOnStep !== undefined ? options.hangOnStep : -1;
  }

  chatCompletion(options: CloudChatCompletionOptions): Promise<CloudChatCompletionResult> {
    this.nonStreamCallCount += 1;
    if (this.cursor === this.hangOnStep) {
      return this.hangUntilCancelled();
    }
    return Promise.resolve(this.nextResult());
  }

  chatCompletionStream(options: CloudChatCompletionOptions,
    callbacks: CloudChatCompletionStreamCallbacks): Promise<CloudChatCompletionResult> {
    this.streamCallCount += 1;
    if (this.cursor === this.hangOnStep) {
      return this.hangUntilCancelled();
    }
    let result = this.nextResult();
    if (callbacks.onContentDelta !== undefined) {
      let content = result.content;
      for (let i = 0; i < content.length; i += this.chunkSize) {
        let end = Math.min(i + this.chunkSize, content.length);
        callbacks.onContentDelta(content.substring(i, end));
      }
    }
    return Promise.resolve(result);
  }

  cancelActiveRequests(): void {
    this.cancelRequested = true;
    let rejects = this.pendingRejects.slice();
    this.pendingRejects = [];
    for (let i = 0; i < rejects.length; i++) {
      rejects[i](new Error('request cancelled by client'));
    }
  }

  wasCancelRequested(): boolean {
    return this.cancelRequested;
  }

  private hangUntilCancelled(): Promise<CloudChatCompletionResult> {
    return new Promise<CloudChatCompletionResult>((_resolve, reject) => {
      if (this.cancelRequested) {
        reject(new Error('request cancelled by client'));
        return;
      }
      this.pendingRejects.push(reject);
    });
  }

  // 同一步骤构造唯一结果对象：流式与非流式返回同构数据（§8 一致性断言的前提）。
  private nextResult(): CloudChatCompletionResult {
    let stepIndex = this.cursor;
    this.cursor += 1;
    if (stepIndex >= this.steps.length) {
      let exhausted: CloudChatCompletionResult = {
        content: '脚本步骤已用尽。',
        toolCalls: [],
        finishReason: 'stop',
        assistantMessage: { role: 'assistant', content: '脚本步骤已用尽。' }
      };
      return exhausted;
    }
    let step = this.steps[stepIndex];
    let assistantMessage: CloudChatMessage = {
      role: 'assistant',
      content: step.content,
      tool_calls: step.toolCalls.length > 0 ? step.toolCalls : undefined
    };
    let result: CloudChatCompletionResult = {
      content: step.content,
      toolCalls: step.toolCalls.slice(),
      finishReason: step.toolCalls.length > 0 ? 'tool_calls' : 'stop',
      assistantMessage: assistantMessage
    };
    return result;
  }
}

export function scriptedToolCall(id: string, name: string, argsJson: string): CloudToolCall {
  let fn: CloudToolCallFunction = { name: name, arguments: argsJson };
  return {
    id: id,
    type: 'function',
    function: fn
  };
}
