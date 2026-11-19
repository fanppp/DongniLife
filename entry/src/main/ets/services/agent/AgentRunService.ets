import { AgentRuntime } from '../../agent-core/runtime/AgentRuntime';
import { AgentRunRequest, AgentRunResult, AgentRuntimeSpec, RuntimeMessage } from '../../agent-core/runtime/AgentRuntimeTypes';

// UI/ViewModel-facing service. Runtime remains platform-independent.
export class AgentRunService {
  async runPrepared(runtime: AgentRuntime, messages: RuntimeMessage[], request: AgentRunRequest,
    spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    return runtime.runPrepared(messages, request, spec);
  }
}
