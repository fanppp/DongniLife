import { describe, it, expect } from '@ohos/hypium';
import { AgentScope } from '../main/ets/agent-core/runtime/AgentScope';
import { ReplayModelPort, RecordedModelExchange, InMemoryRunRecorder, stableTextHash, ReplaySnapshot } from '../main/ets/agent-core/observability/RunRecorder';
import { ModelRequest } from '../main/ets/agent-core/ports/AgentPorts';
import { CircuitBreaker } from '../main/ets/agent-core/orchestration/CircuitBreaker';
import { withTimeout } from '../main/ets/agent-core/orchestration/Timeout';
import { MigrationChain, SchemaMigration, VersionedDocument } from '../main/ets/agent-core/orchestration/SchemaMigration';
import { VersionedDocumentStore } from '../main/ets/agent-core/orchestration/VersionedDocumentStore';
import { RuntimeMetricsSink } from '../main/ets/agent-core/observability/MetricsSink';
import { RuntimeObservability } from '../main/ets/agent-core/observability/RuntimeObservability';
import { FileStorePort } from '../main/ets/agent-core/ports/AgentPorts';
import { BackpressureGate, splitIntoChunks } from '../main/ets/agent-core/orchestration/ChunkPlan';
import { McpToolCatalog, StaticMcpProvider } from '../main/ets/agent-core/plugins/mcp/McpProvider';
import { RuntimeTool, RuntimeToolResult } from '../main/ets/agent-core/runtime/AgentRuntimeTypes';
import { CancellationToken } from '../main/ets/agent-core/runtime/CancellationToken';
import { HttpMcpProvider, parseMcpResponse } from '../main/ets/adapters/mcp/HttpMcpProvider';
import { AgentSession } from '../main/ets/agent-core/session/AgentSession';
import { AgentSessionMessage, AgentSessionStore } from '../main/ets/agent-core/session/AgentSessionTypes';
import { AgentModuleRegistry } from '../main/ets/agent-core/module/AgentModule';
import { MainAgentModule } from '../main/ets/agents/main/MainAgentModule';
import { HealthAgentModule } from '../main/ets/agents/health/HealthAgentModule';
import { TravelAgentModule } from '../main/ets/agents/travel/TravelAgentModule';

class MemoryFiles implements FileStorePort {
  values: Map<string, string> = new Map<string, string>();
  failWrites: boolean = false;
  async read(path: string): Promise<string | null> { return this.values.has(path) ? this.values.get(path)! : null; }
  async write(path: string, content: string): Promise<void> {
    if (this.failWrites) throw new Error('write failed');
    this.values.set(path, content);
  }
  async writeAtomic(path: string, content: string): Promise<void> { await this.write(path, content); }
  async exists(path: string): Promise<boolean> { return this.values.has(path); }
  async delete(path: string): Promise<void> { this.values.delete(path); }
}

class MemorySessionStore implements AgentSessionStore {
  messages: AgentSessionMessage[] = [];
  async load(): Promise<AgentSessionMessage[]> { return this.messages.slice(); }
  async append(message: AgentSessionMessage): Promise<void> { this.messages.push(message); }
  async replace(messages: AgentSessionMessage[]): Promise<void> { this.messages = messages.slice(); }
}

export default function agentCoreContractTest() {
  describe('agentCoreContract', () => {
    it('isolates scope namespaces and derives trace id', 0, () => {
      let scope = new AgentScope({
        agentId: 'health', userId: 'user-a', sessionNamespace: 's-health',
        memoryNamespace: 'm-health', auditNamespace: 'a-health', runId: 'run-1',
        permissionScope: 'health.read'
      });
      expect(scope.traceId).assertEqual('run-1');
      expect(scope.sessionNamespace).assertEqual('s-health');
      expect(scope.memoryNamespace).assertEqual('m-health');
    });

    it('registers main and extension agents through one module contract', 0, () => {
      let registry = new AgentModuleRegistry();
      let main = new MainAgentModule();
      let health = new HealthAgentModule();
      let travel = new TravelAgentModule();
      registry.register(main);
      registry.register(health);
      registry.register(travel);
      expect(registry.list().length).assertEqual(3);
      expect(main.createUiDescriptor().routeName.length > 0).assertTrue();
      expect(health.createUiDescriptor().entryType).assertEqual('HealthAgentPage');
      expect(travel.createUiDescriptor().entryType).assertEqual('TravelAgentPage');
    });

    it('keeps ordered session entries and compaction boundaries', 0, async () => {
      let store = new MemorySessionStore();
      let session = new AgentSession(store, {
        agentId: 'main', userId: 'u', namespace: 'session/main', sessionId: 's1', schemaVersion: 1
      });
      await session.append({ role: 'user', content: 'one', createdAt: 1 });
      await session.append({ role: 'assistant', content: 'two', createdAt: 2 });
      expect(session.entrySnapshot().length).assertEqual(2);
      expect(session.entrySnapshot()[1].sequence).assertEqual(2);
      await session.compact('summary', 1);
      expect(session.snapshot().length).assertEqual(1);
      expect(session.entrySnapshot()[2].type).assertEqual('compaction');
      expect(session.entrySnapshot()[2].sequence).assertEqual(3);
    });

    it('replays model exchanges deterministically', 0, async () => {
      let request: ModelRequest = {
        model: 'fake', messages: [], tools: [], maxTokens: 32, temperature: 0
      };
      let exchange: RecordedModelExchange = {
        sequence: 1, request: request,
        response: { content: 'replayed', finishReason: 'stop', toolCalls: [] }
      };
      let replay = new ReplayModelPort([exchange]);
      let response = await replay.complete(request);
      expect(response.content).assertEqual('replayed');
      expect(response.finishReason).assertEqual('stop');
    });

    it('rejects replay snapshots with an incompatible schema', 0, () => {
      let snapshot: ReplaySnapshot = { schemaVersion: 2, exchanges: [] };
      let rejected = false;
      try { ReplayModelPort.fromSnapshot(snapshot, 1); } catch (_error) { rejected = true; }
      expect(rejected).assertTrue();
    });

    it('splits output and applies a bounded backpressure gate', 0, async () => {
      let chunks = splitIntoChunks('abcdef', { chunkSize: 2, maxBuffered: 1 });
      expect(chunks.length).assertEqual(3);
      let gate = new BackpressureGate(1);
      await gate.acquire();
      let released = false;
      let pending = gate.acquire().then((): void => { released = true; });
      await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 0); });
      expect(released).assertFalse();
      gate.release();
      await pending;
      expect(released).assertTrue();
      gate.release();
    });

    it('loads and validates a static MCP provider', 0, async () => {
      let tool: RuntimeTool = {
        definition: { name: 'local_lookup', description: 'local lookup', parameters: {} },
        execute: async (_callId: string, _args: string, _token: CancellationToken): Promise<RuntimeToolResult> => {
          return { content: 'ok', success: true, terminal: true };
        }
      };
      let catalog = new McpToolCatalog([new StaticMcpProvider({ id: 'builtin', version: '1', capabilities: [] }, [tool])]);
      let scope = new AgentScope({ agentId: 'mcp', userId: 'u', sessionNamespace: 's', memoryNamespace: 'm', auditNamespace: 'a', runId: 'r', permissionScope: 'test' });
      let tools = await catalog.listTools(scope);
      expect(tools.length).assertEqual(1);
      expect(tools[0].definition.name).assertEqual('local_lookup');
    });

    it('parses MCP streamable HTTP SSE data frames', 0, () => {
      let response = parseMcpResponse('event: message\ndata: {"jsonrpc":"2.0","result":{"ok":true}}\n\n');
      expect((response.result as Record<string, Object>)['ok']).assertEqual(true);
    });

    it('rejects a non-HTTP MCP endpoint at configuration time', 0, () => {
      let rejected = false;
      try { new HttpMcpProvider({ endpoint: 'https://model/chat/completions', apiKey: '', id: 'm', version: '1' }); }
      catch (_error) { rejected = true; }
      expect(rejected).assertFalse();
      rejected = false;
      try { new HttpMcpProvider({ endpoint: 'model://chat', apiKey: '', id: 'm', version: '1' }); }
      catch (_error) { rejected = true; }
      expect(rejected).assertTrue();
    });

    it('closes an in-memory recording by run scope', 0, async () => {
      let scope = new AgentScope({ agentId: 'test', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'a', runId: 'record-run', permissionScope: 'test' });
      let recorder = new InMemoryRunRecorder();
      let request: ModelRequest = { model: 'fake', messages: [], tools: [], maxTokens: 1, temperature: 0 };
      await recorder.record({ sequence: 1, request: request,
        response: { content: 'ok', finishReason: 'stop', toolCalls: [] } }, scope);
      await recorder.finish({ schemaVersion: 1, agentId: 'test', runId: scope.runId,
        promptHash: stableTextHash('hello'), exchanges: [], createdAt: 1 }, scope);
      let record = recorder.getRecord(scope.runId);
      expect(record !== null).assertTrue();
      expect(record!.exchanges.length).assertEqual(1);
      expect(stableTextHash('hello')).assertEqual(stableTextHash('hello'));
    });

    it('opens circuit after threshold failures', 0, async () => {
      let breaker = new CircuitBreaker({ failureThreshold: 2, openDurationMs: 1000 });
      let failed = async (): Promise<string> => { throw new Error('failure'); };
      try { await breaker.execute(failed); } catch (_error) { }
      try { await breaker.execute(failed); } catch (_error) { }
      expect(breaker.currentState).assertEqual('open');
    });

    it('rejects timed out operation', 0, async () => {
      let slow = async (): Promise<string> => new Promise<string>((resolve): void => {
        setTimeout((): void => resolve('late'), 50);
      });
      let timedOut = false;
      try {
        await withTimeout(slow, 1, 'test timeout');
      } catch (_error) {
        timedOut = true;
      }
      expect(timedOut).assertTrue();
    });

    it('migrates versioned documents through a chain', 0, () => {
      let migration: SchemaMigration = {
        fromVersion: 1,
        toVersion: 2,
        migrate: (document: VersionedDocument): VersionedDocument => {
          return { schemaVersion: 2, value: document['value'] };
        }
      };
      let chain = new MigrationChain([migration]);
      let result = chain.migrate({ schemaVersion: 1, value: 'legacy' }, 2);
      expect(result.schemaVersion).assertEqual(2);
      expect(result['value']).assertEqual('legacy');
    });

    it('loads and rewrites legacy documents through the versioned store', 0, async () => {
      let files = new MemoryFiles();
      await files.write('legacy.json', JSON.stringify({ schemaVersion: 1, value: 'old' }));
      let migration: SchemaMigration = {
        fromVersion: 1, toVersion: 2,
        migrate: (document: VersionedDocument): VersionedDocument => {
          return { schemaVersion: 2, value: document['value'] };
        }
      };
      let store = new VersionedDocumentStore(files, new MigrationChain([migration]), 2);
      let loaded = await store.load('legacy.json');
      expect(loaded!.schemaVersion).assertEqual(2);
      let saved = JSON.parse((await files.read('legacy.json'))!) as VersionedDocument;
      expect(saved.schemaVersion).assertEqual(2);
      expect(saved['value']).assertEqual('old');
    });

    it('collects runtime event metrics by kind and tool', 0, () => {
      let sink = new RuntimeMetricsSink();
      let scope = new AgentScope({ agentId: 'metrics', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'a', runId: 'metrics-run', permissionScope: 'test' });
      sink.onEvent({ kind: 'tool_start', scope: scope, iteration: 1, toolName: 'search' });
      sink.onEvent({ kind: 'tool_end', scope: scope, iteration: 1, toolName: 'search', success: true });
      expect(sink.count('tool_start')).assertEqual(1);
      expect(sink.toolCount('search')).assertEqual(1);
    });

    it('assembles observability sinks and redacts persisted event data', 0, async () => {
      let files = new MemoryFiles();
      let observability = new RuntimeObservability(files, 'obs', {
        redact: (value: string): string => value.replace('secret', '[redacted]')
      });
      let scope = new AgentScope({ agentId: 'health', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'audit', runId: 'run-observe', permissionScope: 'test' });
      observability.onEvent({ kind: 'error', scope: scope, iteration: 1, error: 'secret failure', content: 'secret output' });
      await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 0); });
      let persisted = files.values.get('obs/audit/traces/run-observe.jsonl') || '';
      expect(persisted.indexOf('secret')).assertEqual(-1);
      expect(observability.alerts.list().length).assertEqual(1);
      expect(observability.metrics.count('error')).assertEqual(1);
    });

    it('isolates observability persistence failures from event delivery', 0, async () => {
      let files = new MemoryFiles();
      files.failWrites = true;
      let observability = new RuntimeObservability(files, 'obs');
      let scope = new AgentScope({ agentId: 'health', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'a', runId: 'run-fail-write', permissionScope: 'test' });
      observability.onEvent({ kind: 'turn_start', scope: scope, iteration: 1 });
      await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 0); });
      expect(observability.metrics.count('turn_start')).assertEqual(1);
    });
  });
}
