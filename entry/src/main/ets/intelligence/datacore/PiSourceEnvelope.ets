// 来源信封（docs/PersonalIntelligenceLoopArchitecture.md §5.1 / §10.1）。
// 信封是 Data Core 写入 PersonalIntelligence HAR 的 Source 内容，也是 Evidence 回到来源的稳定引用。
// 两种编码并存：
//   - 旧观察格式（v0）：既有 indexed-events / scenario-* 命名空间正在使用的编码。保持逐字节不变，
//     升级后既有来源的指纹与证据 ID 不变，不会触发重导入或卡片重复投递。
//   - 类型化格式（v1）：领域事件使用，携带来源类型、事件类型、主体、置信度、敏感度、用途授权与 payload 版本。
// 未知版本或非法字段一律解码失败：来源保持可追踪，但不会进入 active Memory 或推荐。

import { SourceType } from '@personal-intelligence/core';
import { PI_CONTRACT_SCHEMA_VERSION, PI_PURPOSES, PI_SENSITIVITY_ORDINARY, PI_SENSITIVITY_SENSITIVE,
  PI_SOURCE_KIND_HEALTH_AGENT, PI_SOURCE_KIND_INDEX, PI_SOURCE_KIND_SCENARIO_EVIDENCE, PI_SOURCE_KIND_SYSTEM,
  PI_SOURCE_KIND_TRAVEL_AGENT, PI_SOURCE_KIND_USER_ACTION, PI_SUBJECT_OTHER, PI_SUBJECT_SELF, PI_SUBJECT_UNKNOWN } from '../contracts/PiContractValues';
import type { PiEventInput } from '../contracts/PiContractTypes';

export const PI_INDEX_NAMESPACE: string = 'indexed-events';

export interface PiSourceEnvelopeV1 {
  schemaVersion: number;
  namespace: string;
  key: string;
  sourceKind: string;
  coreSourceType: string;
  domain: string;
  eventType: string;
  subjectRef: string;
  content: string;
  occurredAt: string;
  confidence: number;
  sensitivity: string;
  purposes: string[];
  evidenceOnly: boolean;
  payloadVersion: number;
  payload: string;
}

/** 与 IntelligenceObservation 字段一致的旧观察格式；逐字段拷贝，不做结构化类型假设。 */
export interface PiLegacyObservation {
  key: string;
  content: string;
  domain: string;
  occurredAt: string;
  sensitive: boolean;
  eventType?: string;
  evidenceOnly?: boolean;
}

export interface PiEnvelopeDecode {
  ok: boolean;
  envelope: PiSourceEnvelopeV1;
  reason: string;
}

interface PiRawEnvelope {
  schemaVersion?: number;
  namespace?: string;
  key?: string;
  sourceKind?: string;
  coreSourceType?: string;
  domain?: string;
  eventType?: string;
  subjectRef?: string;
  content?: string;
  occurredAt?: string;
  confidence?: number;
  sensitive?: boolean;
  sensitivity?: string;
  purposes?: string[];
  evidenceOnly?: boolean;
  payloadVersion?: number;
  payload?: string;
}

const SUBJECTS: string[] = [PI_SUBJECT_SELF, PI_SUBJECT_OTHER, PI_SUBJECT_UNKNOWN];
const SENSITIVITIES: string[] = [PI_SENSITIVITY_ORDINARY, 'personal', PI_SENSITIVITY_SENSITIVE];

function isIso(value: string): boolean {
  return Number.isFinite(Date.parse(value)) && new Date(value).toISOString() === value;
}

function validPurposes(purposes: string[]): boolean {
  if (purposes.length === 0) return false;
  for (let i = 0; i < purposes.length; i++) {
    if (PI_PURPOSES.indexOf(purposes[i]) < 0) return false;
  }
  return true;
}

export function piCoreSourceTypeOf(sourceKind: string): string {
  if (sourceKind === PI_SOURCE_KIND_USER_ACTION) return SourceType.UserAction;
  if (sourceKind === 'calendar') return SourceType.Calendar;
  return SourceType.Agent;
}

export class PiSourceEnvelope {
  /** 旧观察格式：主体默认为本人（上游映射器已过滤他人事实），用途按既有行为全部放开。 */
  static fromLegacy(observation: PiLegacyObservation, namespace: string): PiSourceEnvelopeV1 {
    const envelope: PiSourceEnvelopeV1 = { schemaVersion: 0, namespace: namespace, key: observation.key,
      sourceKind: namespace === PI_INDEX_NAMESPACE ? PI_SOURCE_KIND_INDEX : PI_SOURCE_KIND_SCENARIO_EVIDENCE,
      coreSourceType: SourceType.Agent, domain: observation.domain, eventType: observation.eventType ?? '',
      subjectRef: PI_SUBJECT_SELF, content: observation.content, occurredAt: observation.occurredAt, confidence: 1,
      sensitivity: observation.sensitive ? PI_SENSITIVITY_SENSITIVE : PI_SENSITIVITY_ORDINARY, purposes: PI_PURPOSES.slice(),
      evidenceOnly: observation.evidenceOnly === true, payloadVersion: 0, payload: '' };
    return envelope;
  }

  static fromEvent(input: PiEventInput): PiSourceEnvelopeV1 {
    const envelope: PiSourceEnvelopeV1 = { schemaVersion: PI_CONTRACT_SCHEMA_VERSION, namespace: input.namespace,
      key: input.idempotencyKey, sourceKind: piSourceKindOf(input.domain), coreSourceType: SourceType.Agent,
      domain: input.domain, eventType: input.eventType, subjectRef: input.subjectRef, content: input.content,
      occurredAt: input.occurredAt, confidence: input.confidence, sensitivity: input.sensitivity, purposes: input.purposes.slice(),
      evidenceOnly: false, payloadVersion: input.payloadVersion, payload: input.payload };
    return envelope;
  }

  static encode(envelope: PiSourceEnvelopeV1): string {
    return JSON.stringify(envelope);
  }

  static toEventInput(envelope: PiSourceEnvelopeV1, recordedAt: string): PiEventInput {
    const input: PiEventInput = { namespace: envelope.namespace, idempotencyKey: envelope.key, domain: envelope.domain,
      eventType: envelope.eventType, subjectRef: envelope.subjectRef, actorRef: PI_SUBJECT_SELF, content: envelope.content,
      occurredAt: envelope.occurredAt, recordedAt: recordedAt, confidence: envelope.confidence,
      sensitivity: envelope.sensitivity, purposes: envelope.purposes.slice(), payloadVersion: envelope.payloadVersion,
      payload: envelope.payload, objectRefs: [] };
    return input;
  }

  static decode(content: string, namespace: string): PiEnvelopeDecode {
    const failed: PiEnvelopeDecode = { ok: false, envelope: PiSourceEnvelope.blank(), reason: '' };
    let raw: PiRawEnvelope;
    try { raw = JSON.parse(content) as PiRawEnvelope; } catch (_) { failed.reason = 'malformed_json'; return failed; }
    if (raw === null || typeof raw !== 'object') { failed.reason = 'malformed_json'; return failed; }
    if (raw.schemaVersion === undefined) return PiSourceEnvelope.decodeLegacy(raw, namespace);
    if (raw.schemaVersion !== PI_CONTRACT_SCHEMA_VERSION) { failed.reason = 'unsupported_schema_version'; return failed; }
    if (typeof raw.namespace !== 'string' || !raw.namespace.trim() || (namespace.length > 0 && raw.namespace !== namespace) ||
      typeof raw.key !== 'string' || !raw.key.trim() || typeof raw.sourceKind !== 'string' || !raw.sourceKind.trim() ||
      typeof raw.domain !== 'string' || !raw.domain.trim() || typeof raw.eventType !== 'string' ||
      typeof raw.subjectRef !== 'string' || SUBJECTS.indexOf(raw.subjectRef) < 0 ||
      typeof raw.content !== 'string' || !raw.content.trim() || typeof raw.occurredAt !== 'string' || !isIso(raw.occurredAt) ||
      typeof raw.confidence !== 'number' || !Number.isFinite(raw.confidence) || raw.confidence < 0 || raw.confidence > 1 ||
      typeof raw.sensitivity !== 'string' || SENSITIVITIES.indexOf(raw.sensitivity) < 0 ||
      !Array.isArray(raw.purposes) || !validPurposes(raw.purposes) ||
      typeof raw.payloadVersion !== 'number' || !Number.isSafeInteger(raw.payloadVersion) || raw.payloadVersion < 0 ||
      typeof raw.payload !== 'string') {
      failed.reason = 'invalid_typed_envelope';
      return failed;
    }
    const envelope: PiSourceEnvelopeV1 = { schemaVersion: PI_CONTRACT_SCHEMA_VERSION, namespace: raw.namespace, key: raw.key,
      sourceKind: raw.sourceKind, coreSourceType: piCoreSourceTypeOf(raw.sourceKind), domain: raw.domain,
      eventType: raw.eventType, subjectRef: raw.subjectRef, content: raw.content, occurredAt: raw.occurredAt,
      confidence: raw.confidence, sensitivity: raw.sensitivity, purposes: raw.purposes.slice(),
      evidenceOnly: raw.evidenceOnly === true, payloadVersion: raw.payloadVersion, payload: raw.payload };
    const decoded: PiEnvelopeDecode = { ok: true, envelope: envelope, reason: '' };
    return decoded;
  }

  private static decodeLegacy(raw: PiRawEnvelope, namespace: string): PiEnvelopeDecode {
    const failed: PiEnvelopeDecode = { ok: false, envelope: PiSourceEnvelope.blank(), reason: 'invalid_legacy_envelope' };
    if (typeof raw.key !== 'string' || !raw.key.trim() || typeof raw.content !== 'string' || !raw.content.trim() ||
      typeof raw.domain !== 'string' || !raw.domain.trim() || typeof raw.occurredAt !== 'string' || !isIso(raw.occurredAt) ||
      typeof raw.sensitive !== 'boolean') return failed;
    const observation: PiLegacyObservation = { key: raw.key, content: raw.content, domain: raw.domain,
      occurredAt: raw.occurredAt, sensitive: raw.sensitive };
    if (typeof raw.eventType === 'string') observation.eventType = raw.eventType;
    if (raw.evidenceOnly !== undefined) observation.evidenceOnly = raw.evidenceOnly === true;
    const decoded: PiEnvelopeDecode = { ok: true, envelope: PiSourceEnvelope.fromLegacy(observation, namespace), reason: '' };
    return decoded;
  }

  private static blank(): PiSourceEnvelopeV1 {
    const envelope: PiSourceEnvelopeV1 = { schemaVersion: 0, namespace: '', key: '', sourceKind: '', coreSourceType: '',
      domain: '', eventType: '', subjectRef: PI_SUBJECT_UNKNOWN, content: '', occurredAt: '', confidence: 0,
      sensitivity: PI_SENSITIVITY_ORDINARY, purposes: [], evidenceOnly: true, payloadVersion: 0, payload: '' };
    return envelope;
  }
}

function piSourceKindOf(domain: string): string {
  if (domain === 'health') return PI_SOURCE_KIND_HEALTH_AGENT;
  if (domain === 'travel') return PI_SOURCE_KIND_TRAVEL_AGENT;
  return PI_SOURCE_KIND_SYSTEM;
}
