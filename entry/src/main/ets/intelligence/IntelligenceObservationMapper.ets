import type { IndexedEvent } from '../domain/data/IndexedEvent';
import type { IntelligenceObservation } from './IntelligenceMemory';

export function indexedIntelligenceObservations(events: IndexedEvent[]): IntelligenceObservation[] {
  const observations: IntelligenceObservation[] = [];
  events.forEach((event: IndexedEvent): void => {
    // Only self-attributed chat facts may become personal facts, even if the user participated in the conversation.
    if (event.chat_attribution !== undefined && (!event.chat_attribution.user_involved || event.chat_attribution.subject !== 'self')) return;
    const date = new Date(event.event_date + 'T00:00:00+08:00');
    if (!Number.isFinite(date.getTime())) throw new Error('Invalid indexed event date');
    observations.push({ key: event.event_id, content: event.normalized_fact || event.summary,
      domain: event.domains.length > 0 ? event.domains[0] : 'other', occurredAt: date.toISOString(),
      sensitive: event.domains.indexOf('health') >= 0 });
  });
  return observations;
}
