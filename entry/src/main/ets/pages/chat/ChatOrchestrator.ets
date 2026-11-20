import { AgentRuntime } from '../../agent-core/runtime/AgentRuntime';
import { AgentRuntimeSpec, AgentRunResult, RuntimeMessage } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentRunService } from '../../services/agent/AgentRunService';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { PluginHost } from '../../agent-core/runtime/AgentPlugin';
import { RuntimeObservability } from '../../agent-core/observability/RuntimeObservability';
import { CloudModelPortAdapter, NoopSessionRuntimeAdapter } from '../../harness/AgentRuntimeAdapters';
import { CloudModelClient, CloudModelConfig } from '../../utils/CloudModelClient';
import { FileStorePort } from '../../agent-core/ports/AgentPorts';
import { AgentSession } from '../../agent-core/session/AgentSession';

export interface ChatOrchestratorEvent {
  kind: string;
  content?: string;
  toolName?: string;
  argumentsText?: string;
}

export interface ChatOrchestratorRunOptions {
  modelClient: CloudModelClient;
  config: CloudModelConfig;
  messages: RuntimeMessage[];
  requestText: string;
  scope: AgentScope;
  imageDataUrls?: string[];
  spec: AgentRuntimeSpec;
  onEvent: (event: ChatOrchestratorEvent) => void;
  onPluginError?: (message: string) => void;
  fileStore?: FileStorePort;
}

/** Main-chat runtime adapter. UI state remains outside this class. */
export class ChatOrchestrator {
  private runService: AgentRunService;

  constructor(runService: AgentRunService) { this.runService = runService; }

  async run(options: ChatOrchestratorRunOptions): Promise<AgentRunResult> {
    let observability = new RuntimeObservability(options.fileStore, 'observability');
    let runtime = new AgentRuntime({
      model: new CloudModelPortAdapter(options.modelClient, (): CloudModelConfig => options.config),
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
      emit: (event): void => {
        let mappedEvent: ChatOrchestratorEvent = { kind: event.kind, content: event.content,
          toolName: event.toolName, argumentsText: event.argumentsText };
        options.onEvent(mappedEvent);
      }
    });
    return this.runService.runPrepared(runtime, options.messages,
      { text: options.requestText, scope: options.scope, imageDataUrls: options.imageDataUrls }, options.spec);
  }
}
