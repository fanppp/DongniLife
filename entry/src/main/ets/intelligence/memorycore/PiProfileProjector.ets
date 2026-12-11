// Personal Profile 投影（docs/PersonalIntelligenceLoopArchitecture.md §5.6 / §6.6）。
// Profile 不是第七类记忆，而是由当前有效的六类记忆生成的可重算投影：每个属性都带证据、置信度、
// 适用用途、有效时间与投影版本。纯函数，输入变化即可整体重算；模型上下文只能经用途过滤后的投影组装。

import { PI_MEMORY_ACTIVE } from '../contracts/PiContractValues';
import type { PiMemoryRecord, PiProfileAttribute } from '../contracts/PiContractTypes';
import { piIsMemoryExpired } from './PiMemoryLifecycle';

export const PI_PROFILE_PROJECTION_VERSION: string = '1';

interface PiProfileAccumulator {
  latest: PiMemoryRecord;
  evidenceMemoryIds: string[];
  confidence: number;
}

export function piProjectProfile(memories: PiMemoryRecord[], domain: string, purpose: string,
  now: string): PiProfileAttribute[] {
  const byKey = new Map<string, PiProfileAccumulator>();
  const keys: string[] = [];
  for (let i = 0; i < memories.length; i++) {
    const memory = memories[i];
    if (memory.domain !== domain || memory.status !== PI_MEMORY_ACTIVE) continue;
    if (memory.allowedPurposes.indexOf(purpose) < 0 || piIsMemoryExpired(memory.validUntil, now)) continue;
    const profileKey = memory.memoryType + ':' + memory.predicate + ':' + memory.contextKey;
    const current = byKey.get(profileKey);
    if (current === undefined) {
      keys.push(profileKey);
      const accumulator: PiProfileAccumulator = { latest: memory, evidenceMemoryIds: [memory.memoryId],
        confidence: memory.confidence };
      byKey.set(profileKey, accumulator);
      continue;
    }
    // 同一属性有多条记忆：取最近开始有效的值，证据合并，置信度取最高。
    if (memory.validFrom > current.latest.validFrom) current.latest = memory;
    if (current.evidenceMemoryIds.indexOf(memory.memoryId) < 0) current.evidenceMemoryIds.push(memory.memoryId);
    current.confidence = Math.max(current.confidence, memory.confidence);
  }
  const attributes: PiProfileAttribute[] = [];
  keys.sort();
  for (let i = 0; i < keys.length; i++) {
    const accumulator = byKey.get(keys[i]);
    if (accumulator === undefined) continue;
    const attribute: PiProfileAttribute = { profileKey: keys[i], domain: domain,
      memoryType: accumulator.latest.memoryType, typedValue: accumulator.latest.value,
      confidence: accumulator.confidence, evidenceMemoryIds: accumulator.evidenceMemoryIds.slice(),
      allowedPurposes: accumulator.latest.allowedPurposes.slice(), validAt: now,
      expiresAt: accumulator.latest.validUntil, projectionVersion: PI_PROFILE_PROJECTION_VERSION };
    attributes.push(attribute);
  }
  return attributes;
}
