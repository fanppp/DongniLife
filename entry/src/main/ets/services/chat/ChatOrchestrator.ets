import { AgentRuntime } from '../../agent-core/runtime/AgentRuntime';
import { AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentRunService } from '../agent/AgentRunService';
import { PluginHost } from '../../agent-core/runtime/AgentPlugin';
import { RuntimeObservability } from '../../agent-core/observability/RuntimeObservability';
import { CloudModelPortAdapter, NoopSessionRuntimeAdapter } from '../../adapters/agent/AgentRuntimeAdapters';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import { AgentSession } from '../../agent-core/session/AgentSession';
import { HttpMcpProvider } from '../../adapters/mcp/HttpMcpProvider';
import { McpToolCatalog } from '../../agent-core/plugins/mcp/McpProvider';

import { ChatOrchestratorEvent, ChatOrchestratorPort, ChatOrchestratorRunOptions } from '../../ports/chat/ChatOrchestratorPort';

/** Main-chat runtime adapter. UI state remains outside this class. */
export class ChatOrchestrator extends ChatOrchestratorPort {
  private runService: AgentRunService;

  constructor(runService: AgentRunService) { super(); this.runService = runService; }

  async run(options: ChatOrchestratorRunOptions): Promise<AgentRunResult> {
    let observability = new RuntimeObservability(options.fileStore, 'observability');
    let mcpCatalog: McpToolCatalog | undefined = undefined;
    let mcpEndpoint = options.config.mcpBaseUrl === undefined ? '' : options.config.mcpBaseUrl.trim();
    if (mcpEndpoint.length > 0) {
      mcpCatalog = new McpToolCatalog([new HttpMcpProvider({
        endpoint: mcpEndpoint,
        apiKey: options.config.mcpApiKey === undefined ? '' : options.config.mcpApiKey,
        id: 'configured-http', version: '1.0.0'
      })]);
    }
    let runtime = new AgentRuntime({
      model: new CloudModelPortAdapter(options.modelClient, (): CloudModelConfig => options.config, options.scope.runId),
      session: new AgentSession(new NoopSessionRuntimeAdapter(), {
        agentId: options.scope.agentId, userId: options.scope.userId,
        namespace: options.scope.sessionNamespace, sessionId: options.scope.runId, schemaVersion: 1
      }),
      pluginHost: new PluginHost([], {
        onPluginError: (_plugin, _phase, error): void => {
          if (options.onPluginError !== undefined) options.onPluginError(error.message);
        }
      }),
      eventSinks: observability.sinks(),
      mcpCatalog: mcpCatalog,
      emit: (event): void => {
        let mappedEvent: ChatOrchestratorEvent = { kind: event.kind, content: event.content,
          toolName: event.toolName, argumentsText: event.argumentsText };
        options.onEvent(mappedEvent);
      }
    });
    if (options.cancellation !== undefined && options.cancellation.cancelled) throw new Error('已取消本次回复。');
    let pending = this.runService.runPrepared(runtime, options.messages,
      { text: options.requestText, scope: options.scope, imageDataUrls: options.imageDataUrls, imagePaths: options.imagePaths }, options.spec);
    let unsubscribe: () => void = (): void => {};
    if (options.cancellation !== undefined) unsubscribe = options.cancellation.subscribe((): void => runtime.cancel());
    try { return await pending; } finally { unsubscribe(); }
  }
}
