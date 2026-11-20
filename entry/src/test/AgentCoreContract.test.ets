import { describe, it, expect } from '@ohos/hypium';
import { AgentScope } from '../main/ets/agent-core/runtime/AgentScope';
import { ReplayModelPort, RecordedModelExchange, InMemoryRunRecorder, stableTextHash } from '../main/ets/agent-core/observability/RunRecorder';
import { ModelRequest } from '../main/ets/agent-core/ports/AgentPorts';
import { CircuitBreaker } from '../main/ets/agent-core/orchestration/CircuitBreaker';
import { withTimeout } from '../main/ets/agent-core/orchestration/Timeout';
import { MigrationChain, SchemaMigration, VersionedDocument } from '../main/ets/agent-core/orchestration/SchemaMigration';
import { RuntimeMetricsSink } from '../main/ets/agent-core/observability/MetricsSink';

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

    it('replays model exchanges deterministically', async () => {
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

    it('closes an in-memory recording by run scope', async () => {
      let scope = new AgentScope({ agentId: 'test', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'a', runId: 'record-run', permissionScope: 'test' });
      let recorder = new InMemoryRunRecorder();
      let request: ModelRequest = { model: 'fake', messages: [], tools: [], maxTokens: 1, temperature: 0 };
      await recorder.record({ sequence: 1, request: request,
        response: { content: 'ok', finishReason: 'stop', toolCalls: [] } }, scope);
      await recorder.finish({ schemaVersion: 1, agentId: 'test', runId: scope.runId,
        promptHash: stableTextHash('hello'), exchanges: [], createdAt: 1 }, scope);
      let record = recorder.getRecord(scope.runId);
      expect(record).assertNotNull();
      expect(record!.exchanges.length).assertEqual(1);
      expect(stableTextHash('hello')).assertEqual(stableTextHash('hello'));
    });

    it('opens circuit after threshold failures', async () => {
      let breaker = new CircuitBreaker({ failureThreshold: 2, openDurationMs: 1000 });
      let failed = async (): Promise<string> => { throw new Error('failure'); };
      try { await breaker.execute(failed); } catch (_error) { }
      try { await breaker.execute(failed); } catch (_error) { }
      expect(breaker.currentState).assertEqual('open');
    });

    it('rejects timed out operation', async () => {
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

    it('migrates versioned documents through a chain', () => {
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

    it('collects runtime event metrics by kind and tool', () => {
      let sink = new RuntimeMetricsSink();
      let scope = new AgentScope({ agentId: 'metrics', userId: 'u', sessionNamespace: 's',
        memoryNamespace: 'm', auditNamespace: 'a', runId: 'metrics-run', permissionScope: 'test' });
      sink.onEvent({ kind: 'tool_start', scope: scope, iteration: 1, toolName: 'search' });
      sink.onEvent({ kind: 'tool_end', scope: scope, iteration: 1, toolName: 'search', success: true });
      expect(sink.count('tool_start')).assertEqual(1);
      expect(sink.toolCount('search')).assertEqual(1);
    });
  });
}
