// Memory Formation Pipeline（docs/PersonalIntelligenceLoopArchitecture.md §6.1 / §6.2）。
// 这是 PersonalIntelligence HAR 源处理管线的宿主抽取实现：
//   来源接入 → 解析结构化字段 → 主体归属与时间归一 → 事件分类与证据绑定 → 按领域规则生成记忆候选
// HAR 在其事务内继续执行授权、敏感级别、证据和确认门槛、冲突处理与版本化，本层不重复这些治理逻辑。
// 主体不是本人的事件只保留为事件记录，永不形成当前用户的 identity / preference 事实。

import { CORE_SCHEMA_VERSION, EvidenceAssertion, MemoryConfirmation, MemoryEventType, MemoryType } from '@personal-intelligence/core';
import type { ExtractedEventDto, ExtractedEvidenceDto, ExtractedFactDto, ExtractionSourceDto,
  SourceAdmissionDecisionDto } from '@personal-intelligence/core';
import { PI_CONFIRMATION_USER_CONFIRMED, PI_CONFIRMATION_USER_CORRECTED, PI_MEMORY_GOAL, PI_MEMORY_IDENTITY,
  PI_MEMORY_PATTERN, PI_MEMORY_PREFERENCE, PI_PURPOSE_DERIVE_MEMORY, PI_PURPOSE_STORE_EVIDENCE,
  PI_SENSITIVITY_ORDINARY, PI_SUBJECT_OTHER, PI_SUBJECT_SELF, PI_SUBJECT_UNKNOWN } from '../contracts/PiContractValues';
import type { PiMemoryCandidateInput } from '../contracts/PiContractTypes';
import { PiDomainRegistry } from '../domains/PiDomainAdapter';
import type { PiDomainEvent } from '../domains/PiDomainAdapter';
import { PiSourceEnvelope } from '../datacore/PiSourceEnvelope';
import type { PiSourceEnvelopeV1 } from '../datacore/PiSourceEnvelope';

export interface PiSourceExtraction {
  events(source: ExtractionSourceDto): ExtractedEventDto[];
  facts(event: ExtractedEventDto): ExtractedFactDto[];
  admission(source: ExtractionSourceDto, fact: ExtractedFactDto): SourceAdmissionDecisionDto;
}

const LEGACY_CONTEXT_KEY: string = 'dongnilife-observation-v1';
const LEGACY_FACT_SUFFIX: string = ':fact';
const OBSERVED_EVENT_SUFFIX: string = ':observed';

export function piCoreMemoryTypeOf(memoryType: string): MemoryType {
  if (memoryType === PI_MEMORY_IDENTITY) return MemoryType.Profile;
  if (memoryType === PI_MEMORY_PREFERENCE) return MemoryType.Preference;
  if (memoryType === PI_MEMORY_GOAL) return MemoryType.Goal;
  if (memoryType === PI_MEMORY_PATTERN) return MemoryType.BehaviorPattern;
  return MemoryType.Fact;
}

export class PiMemoryFormation implements PiSourceExtraction {
  private readonly registry: PiDomainRegistry;
  private readonly warn: (message: string) => void;
  // HAR 按"事件 → 事实"顺序抽取；事实抽取只能拿到事件，这里暂存来源信封并在取出后立即删除。
  private readonly pending: Map<string, ExtractionSourceDto> = new Map<string, ExtractionSourceDto>();

  constructor(registry: PiDomainRegistry, warn: (message: string) => void = (): void => {}) {
    this.registry = registry;
    this.warn = warn;
  }

  events(source: ExtractionSourceDto): ExtractedEventDto[] {
    const decoded = PiSourceEnvelope.decode(source.content, '');
    if (!decoded.ok) {
      // 未知版本或非法 payload：来源保持可追踪，但不产生事件、记忆或服务候选。
      this.warn('PersonalIntelligence source quarantined: ' + decoded.reason + ' ' + source.id);
      return [];
    }
    const envelope = decoded.envelope;
    const typed = envelope.schemaVersion >= 1;
    // 类型化的"仅证据"来源（例如用户的记忆操作）只需要被处理并保留为可引用的证据，不产生事件。
    if (typed && envelope.evidenceOnly) return [];
    const adapter = typed ? this.registry.forDomain(envelope.domain) : undefined;
    if (typed && (adapter === undefined || !adapter.accepts(envelope.eventType, envelope.payloadVersion))) {
      this.warn('PersonalIntelligence event quarantined: ' + envelope.domain + '/' + envelope.eventType + ' ' + source.id);
      return [];
    }
    let type = MemoryEventType.SourceRecorded;
    if (adapter !== undefined) type = adapter.coreEventType(envelope.eventType) as MemoryEventType;
    else if (envelope.eventType.length > 0) type = envelope.eventType as MemoryEventType;
    const event: ExtractedEventDto = { schemaVersion: CORE_SCHEMA_VERSION,
      id: source.id + (typed ? ':' + envelope.eventType : OBSERVED_EVENT_SUFFIX), type: type, domain: envelope.domain,
      subjectId: this.subjectIdOf(source.userId, envelope.subjectRef), occurredAt: source.occurredAt,
      recordedAt: source.recordedAt, evidenceIds: [source.id], confidence: envelope.confidence };
    if (envelope.subjectRef === PI_SUBJECT_SELF) this.pending.set(source.id, source);
    return [event];
  }

  facts(event: ExtractedEventDto): ExtractedFactDto[] {
    const sourceId = event.evidenceIds.length === 1 ? event.evidenceIds[0] : '';
    const source = this.pending.get(sourceId);
    this.pending.delete(sourceId);
    if (source === undefined) throw new Error('Missing source extraction envelope');
    const decoded = PiSourceEnvelope.decode(source.content, '');
    if (!decoded.ok || decoded.envelope.evidenceOnly) return [];
    const envelope = decoded.envelope;
    if (envelope.schemaVersion < 1) return [this.legacyFact(source, envelope)];
    const adapter = this.registry.forDomain(envelope.domain);
    if (adapter === undefined || !adapter.accepts(envelope.eventType, envelope.payloadVersion)) return [];
    const domainEvent: PiDomainEvent = { eventId: event.id, eventType: envelope.eventType,
      payloadVersion: envelope.payloadVersion, payload: envelope.payload, occurredAt: source.occurredAt,
      recordedAt: source.recordedAt, subjectRef: envelope.subjectRef, confidence: envelope.confidence,
      evidenceIds: [source.id], idempotencyKey: envelope.key, objectRefs: [envelope.key] };
    const inputs = adapter.formCandidates(domainEvent);
    const facts: ExtractedFactDto[] = [];
    for (let i = 0; i < inputs.length; i++) {
      const fact = this.toFact(inputs[i], source, i);
      if (fact !== null) facts.push(fact);
    }
    return facts;
  }

  admission(source: ExtractionSourceDto, fact: ExtractedFactDto): SourceAdmissionDecisionDto {
    const decoded = PiSourceEnvelope.decode(source.content, '');
    if (!decoded.ok || decoded.envelope.schemaVersion < 1) {
      // 旧观察格式保持既有行为：敏感观察一律等待确认。
      const legacy: SourceAdmissionDecisionDto = { schemaVersion: CORE_SCHEMA_VERSION, observationIds: [source.id],
        storageAuthorized: true, sensitive: decoded.ok ? decoded.envelope.sensitivity !== PI_SENSITIVITY_ORDINARY : true,
        sensitiveConfirmed: false, explicitlyDenied: false };
      return legacy;
    }
    const envelope = decoded.envelope;
    const deriveAllowed = envelope.purposes.indexOf(PI_PURPOSE_DERIVE_MEMORY) >= 0;
    const confirmed = fact.confirmation === MemoryConfirmation.Confirmed || fact.confirmation === MemoryConfirmation.Explicit;
    const decision: SourceAdmissionDecisionDto = { schemaVersion: CORE_SCHEMA_VERSION, observationIds: [source.id],
      storageAuthorized: deriveAllowed && envelope.purposes.indexOf(PI_PURPOSE_STORE_EVIDENCE) >= 0,
      sensitive: envelope.sensitivity !== PI_SENSITIVITY_ORDINARY, sensitiveConfirmed: confirmed, explicitlyDenied: !deriveAllowed };
    return decision;
  }

  private legacyFact(source: ExtractionSourceDto, envelope: PiSourceEnvelopeV1): ExtractedFactDto {
    const evidence: ExtractedEvidenceDto = { sourceId: source.id, confidence: 1 };
    const fact: ExtractedFactDto = { schemaVersion: CORE_SCHEMA_VERSION, id: source.id + LEGACY_FACT_SUFFIX,
      subjectId: source.userId, type: MemoryType.Fact, domain: envelope.domain, content: envelope.content,
      confirmation: MemoryConfirmation.Inferred, evidence: [evidence], factKey: source.externalId,
      contextKey: LEGACY_CONTEXT_KEY, value: envelope.content, validFrom: source.occurredAt };
    return fact;
  }

  /** 领域候选 → HAR 事实。用户确认或纠正的候选携带主体断言；推导类候选保持 Inferred 并交给 HAR 的确认门槛。 */
  private toFact(input: PiMemoryCandidateInput, source: ExtractionSourceDto, index: number): ExtractedFactDto | null {
    let confirmation = MemoryConfirmation.Inferred;
    let assertion: EvidenceAssertion | undefined = undefined;
    let confirmationSourceId: string | undefined = undefined;
    if (input.confirmation === PI_CONFIRMATION_USER_CONFIRMED) {
      confirmation = MemoryConfirmation.Confirmed;
      assertion = EvidenceAssertion.Confirmed;
    } else if (input.confirmation === PI_CONFIRMATION_USER_CORRECTED) {
      confirmation = MemoryConfirmation.Explicit;
      assertion = EvidenceAssertion.Explicit;
    }
    if (assertion !== undefined) confirmationSourceId = source.id;
    if (input.validUntil !== undefined && !(Date.parse(input.validUntil) > Date.parse(input.validFrom))) {
      this.warn('PersonalIntelligence candidate dropped: invalid validity ' + input.predicate);
      return null;
    }
    const evidence: ExtractedEvidenceDto = { sourceId: source.id, confidence: input.confidence, assertion: assertion,
      actorId: assertion === undefined ? undefined : source.userId };
    const fact: ExtractedFactDto = { schemaVersion: CORE_SCHEMA_VERSION, id: source.id + ':m:' + index.toString(),
      subjectId: source.userId, type: piCoreMemoryTypeOf(input.memoryType), domain: input.domain, content: input.content,
      confirmation: confirmation, confirmationSourceId: confirmationSourceId, evidence: [evidence],
      factKey: input.memoryType + ':' + input.predicate, contextKey: input.contextKey, value: input.value,
      validFrom: input.validFrom, validUntil: input.validUntil };
    return fact;
  }

  private subjectIdOf(userId: string, subjectRef: string): string {
    if (subjectRef === PI_SUBJECT_SELF) return userId;
    return 'subject:' + (subjectRef === PI_SUBJECT_OTHER ? PI_SUBJECT_OTHER : PI_SUBJECT_UNKNOWN);
  }
}
