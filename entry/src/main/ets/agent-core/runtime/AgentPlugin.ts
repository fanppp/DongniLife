import { AgentScope } from './AgentScope';
import { CancellationToken } from './CancellationToken';

export interface AgentRunInput {
  text: string;
  messages: Object[];
}

export interface AgentToolCallInput {
  toolCallId: string;
  toolName: string;
  argumentsText: string;
}

export interface AgentToolCallOutput {
  content: string;
  success: boolean;
  terminal: boolean;
}

export type PluginFailureMode = 'fail-open' | 'fail-closed';

export interface AgentPluginContext {
  scope: AgentScope;
  cancellation: CancellationToken;
}

export interface AgentPlugin {
  readonly id: string;
  readonly failureMode: PluginFailureMode;
  beforeRun?(input: AgentRunInput, context: AgentPluginContext): Promise<AgentRunInput | void>;
  beforeContext?(messages: Object[], context: AgentPluginContext): Promise<Object[] | void>;
  beforeToolCall?(call: AgentToolCallInput, context: AgentPluginContext): Promise<AgentToolCallInput | void>;
  afterToolCall?(call: AgentToolCallInput, result: AgentToolCallOutput,
    context: AgentPluginContext): Promise<AgentToolCallOutput | void>;
  afterRun?(result: Object, context: AgentPluginContext): Promise<void>;
  onError?(error: Error, context: AgentPluginContext): Promise<void>;
  dispose?(context: AgentPluginContext): Promise<void>;
}

export interface PluginFailureHandler {
  onPluginError(plugin: AgentPlugin, phase: string, error: Error): void;
}

export class PluginHost {
  private plugins: AgentPlugin[];
  private failureHandler: PluginFailureHandler;

  constructor(plugins: AgentPlugin[], failureHandler: PluginFailureHandler) {
    this.plugins = plugins.slice();
    this.failureHandler = failureHandler;
  }

  async beforeRun(input: AgentRunInput, context: AgentPluginContext): Promise<AgentRunInput> {
    let current = input;
    for (let i = 0; i < this.plugins.length; i++) {
      let plugin = this.plugins[i];
      if (plugin.beforeRun === undefined) {
        continue;
      }
      try {
        let next = await plugin.beforeRun(current, context);
        if (next !== undefined) {
          current = next as AgentRunInput;
        }
      } catch (error) {
        this.handle(plugin, 'beforeRun', error as Error);
      }
    }
    return current;
  }

  async beforeContext(messages: Object[], context: AgentPluginContext): Promise<Object[]> {
    return this.applyMessages('beforeContext', messages, context);
  }

  async beforeToolCall(call: AgentToolCallInput, context: AgentPluginContext): Promise<AgentToolCallInput> {
    let current = call;
    for (let i = 0; i < this.plugins.length; i++) {
      let plugin = this.plugins[i];
      if (plugin.beforeToolCall === undefined) {
        continue;
      }
      try {
        let next = await plugin.beforeToolCall(current, context);
        if (next !== undefined) {
          current = next as AgentToolCallInput;
        }
      } catch (error) {
        this.handle(plugin, 'beforeToolCall', error as Error);
      }
    }
    return current;
  }

  async afterToolCall(call: AgentToolCallInput, result: AgentToolCallOutput,
    context: AgentPluginContext): Promise<AgentToolCallOutput> {
    let current = result;
    for (let i = this.plugins.length - 1; i >= 0; i--) {
      let plugin = this.plugins[i];
      if (plugin.afterToolCall === undefined) {
        continue;
      }
      try {
        let next = await plugin.afterToolCall(call, current, context);
        if (next !== undefined) {
          current = next as AgentToolCallOutput;
        }
      } catch (error) {
        this.handle(plugin, 'afterToolCall', error as Error);
      }
    }
    return current;
  }

  async afterRun(result: Object, context: AgentPluginContext): Promise<void> {
    for (let i = this.plugins.length - 1; i >= 0; i--) {
      let plugin = this.plugins[i];
      if (plugin.afterRun === undefined) {
        continue;
      }
      try {
        await plugin.afterRun(result, context);
      } catch (error) {
        this.handle(plugin, 'afterRun', error as Error);
      }
    }
  }

  async onError(error: Error, context: AgentPluginContext): Promise<void> {
    for (let i = this.plugins.length - 1; i >= 0; i--) {
      let plugin = this.plugins[i];
      if (plugin.onError === undefined) {
        continue;
      }
      try {
        await plugin.onError(error, context);
      } catch (pluginError) {
        this.handle(plugin, 'onError', pluginError as Error);
      }
    }
  }

  async dispose(context: AgentPluginContext): Promise<void> {
    for (let i = this.plugins.length - 1; i >= 0; i--) {
      let plugin = this.plugins[i];
      if (plugin.dispose === undefined) {
        continue;
      }
      try {
        await plugin.dispose(context);
      } catch (error) {
        this.handle(plugin, 'dispose', error as Error);
      }
    }
  }

  private async applyMessages(phase: string, messages: Object[], context: AgentPluginContext): Promise<Object[]> {
    let current = messages;
    for (let i = 0; i < this.plugins.length; i++) {
      let plugin = this.plugins[i];
      let handler = plugin.beforeContext;
      if (handler === undefined) {
        continue;
      }
      try {
        let next = await handler(current, context);
        if (next !== undefined) {
          current = next as Object[];
        }
      } catch (error) {
        this.handle(plugin, phase, error as Error);
      }
    }
    return current;
  }

  private handle(plugin: AgentPlugin, phase: string, error: Error): void {
    this.failureHandler.onPluginError(plugin, phase, error);
    if (plugin.failureMode === 'fail-closed') {
      throw error;
    }
  }
}
