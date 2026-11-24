export interface EntityMention { type: string; name: string; aliases: string[]; }
export interface IndexedEventTodo { type: string; deadline: string; text: string; agent_task: string; }
export interface ChatEventContext {
  source_refs?: string[]; policy: string; batch_ids: string[]; revision?: string;
  // Older indexes may not contain an input hash.
  input_hash?: string; complete: boolean;
}
export interface ChatPersonRef { kind: string; name: string; }
export interface ChatEventAttribution {
  subjects?: ChatPersonRef[]; action_owners?: ChatPersonRef[]; user_involved: boolean; subject: string;
  subject_name: string; action_owner: string; action_owner_name: string; status: string; evidence_source_refs: string[];
}
export interface CalendarEventMetadata { seriesKey: string; start: number; end: number; profileEnabled: boolean; }
export interface IndexedEvent {
  chat_context?: ChatEventContext; chat_attribution?: ChatEventAttribution; calendar?: CalendarEventMetadata;
  event_id: string; source_state_file: string; record_id: number; event_date: string; last_seen_date: string;
  summary: string; normalized_fact: string; tags: string[]; source_refs: string[]; sources: string[];
  workflow_scene_ids: number[]; image_paths: string[]; todo: IndexedEventTodo; keywords: string[]; domains: string[];
  entity_mentions: EntityMention[]; enrichment_method: string; entities: string[]; profile_domains: string[];
}
