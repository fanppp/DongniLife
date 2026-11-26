import { CORE_SCHEMA_VERSION, createSqlRecommendationEventRuntime, createSqlOutboxDispatcher } from '@personal-intelligence/core';
import type { SqlDatabase, RecommendationService, RecommendationEventRuntime, OutboxDispatcher, OutboxEvent } from '@personal-intelligence/core';
import { IntelligenceSession } from './IntelligenceSession';
import type { IntelligenceCrypto } from './IntelligenceMemory';

export interface IntelligencePumpResult { published: number; completed: number; }
export class IntelligenceEventPump {
  private readonly dispatcher: OutboxDispatcher;
  private readonly events: RecommendationEventRuntime;
  private readonly session: IntelligenceSession;
  private readonly generation: number;
  private readonly clock: () => string;
  private constructor(dispatcher: OutboxDispatcher,
    events: RecommendationEventRuntime,
    session: IntelligenceSession,
    generation: number,
    clock: () => string) { this.dispatcher = dispatcher; this.events = events; this.session = session; this.generation = generation; this.clock = clock; }
  static async open(database: SqlDatabase, session: IntelligenceSession, crypto: IntelligenceCrypto,
    recommendations: RecommendationService, clock: () => string): Promise<IntelligenceEventPump> {
    const generation = session.capture();
    const events = await createSqlRecommendationEventRuntime({ database, consumerId: 'dongnilife-recommendations-v1',
      leaseMs: 30000, nextLeaseToken: (): string => crypto.nextId(), digestPayload: (content: string): string => crypto.hash(content), recommendations });
    const dispatcher = await createSqlOutboxDispatcher({ database, leaseMs: 30000, nextLeaseToken: (): string => crypto.nextId(),
      publisher: { publish: async (event: OutboxEvent): Promise<void> => {
        session.assert(generation, event.userId);
        await events.consume({ schemaVersion: CORE_SCHEMA_VERSION, event });
      } } });
    return new IntelligenceEventPump(dispatcher, events, session, generation, clock);
  }
  async flush(): Promise<IntelligencePumpResult> {
    this.session.assert(this.generation);
    const result: IntelligencePumpResult = { published: 0, completed: 0 };
    for (let round = 0; round < 10; round++) {
      const dispatched = await this.dispatcher.dispatch({ schemaVersion: CORE_SCHEMA_VERSION, now: this.clock(), limit: 100 });
      const processed = await this.events.process({ schemaVersion: CORE_SCHEMA_VERSION, now: this.clock(), limit: 100 });
      if (dispatched.failed > 0 || processed.failed > 0) throw new Error('个人记忆事件处理失败，将在下次同步重试');
      result.published += dispatched.published; result.completed += processed.completed;
      if (dispatched.published < 100 && processed.completed < 100) break;
    }
    return result;
  }
}
