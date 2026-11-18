import { stableUnique } from '../datamanager/DataManagerUtils';
import { recExtractNutritionTags, recExtractPreferenceTags } from './RecTags';
import {
  REC_EVIDENCE_EVENT_PREFIX,
  REC_EVIDENCE_MEAL_PREFIX
} from './RecEvidence';
import { RecContext, RecSafeContext } from './RecTypes';

// 脱敏边界（设计稿 §6.1 + 实施注意清单第1条）。
// toSafeContext 是所有外发模型请求（Jev decide 的 state、LLM 请求体）的唯一入口。
// 硬约束：丢弃所有原文文本、原始经纬度、姓名；只产出餐段/标签/位置语义标签/ref字符串/计数。
// 原文（meals[].text、profileLines、eatEvents[].summary）只在此函数内部被"读取以抽标签"，
// 绝不进入返回的 RecSafeContext。

/**
 * 从端侧 RecContext 派生可外发的 RecSafeContext。
 * 唯一的数据收窄点：任何要发给模型的 state 都必须由此产出。
 */
export function recToSafeContext(ctx: RecContext): RecSafeContext {
  // 营养标签：从餐食原文抽取（抽取后原文丢弃）
  let mealTexts: string[] = [];
  for (let i = 0; i < ctx.meals.length; i++) {
    mealTexts.push(ctx.meals[i].text);
  }
  let nutritionTags = recExtractNutritionTags(mealTexts);

  // 偏好标签：从画像白名单行抽取
  let preferenceTags = recExtractPreferenceTags(ctx.profileLines);

  // 证据 ref：只保留字符串 ref，不含 label（label 是人话原文，不外发）
  let evidenceRefs: string[] = [];
  for (let i = 0; i < ctx.meals.length; i++) {
    evidenceRefs.push(REC_EVIDENCE_MEAL_PREFIX + ctx.meals[i].id);
  }
  for (let i = 0; i < ctx.eatEvents.length; i++) {
    evidenceRefs.push(REC_EVIDENCE_EVENT_PREFIX + ctx.eatEvents[i].eventId);
  }

  let safe: RecSafeContext = {
    scenarioId: ctx.scenarioId,
    timeSlot: ctx.timeSlot,
    nutritionTags: stableUnique(nutritionTags),
    preferenceTags: stableUnique(preferenceTags),
    locationLabel: ctx.locationLabel, // 已是语义标签，无坐标
    evidenceRefs: stableUnique(evidenceRefs),
    mealCount: ctx.meals.length
  };
  return safe;
}

/**
 * 脱敏拒绝测试用：断言 SafeContext 的 JSON 不含任何给定原文子串。
 * 返回命中的敏感子串列表（空 = 通过）。
 */
export function recSafeContextLeaks(safe: RecSafeContext, sensitiveSubstrings: string[]): string[] {
  let json = recSafeContextToJson(safe);
  let leaked: string[] = [];
  for (let i = 0; i < sensitiveSubstrings.length; i++) {
    let needle = sensitiveSubstrings[i];
    if (needle.length > 0 && json.indexOf(needle) >= 0) {
      leaked.push(needle);
    }
  }
  return leaked;
}

// SafeContext → JSON（手动拼接，字段白名单固定；供外发 state 构造与脱敏测试）。
export function recSafeContextToJson(safe: RecSafeContext): string {
  let parts: string[] = [];
  parts.push('"scenarioId":' + jsonString(safe.scenarioId));
  parts.push('"timeSlot":' + jsonString(safe.timeSlot));
  parts.push('"nutritionTags":' + jsonArray(safe.nutritionTags));
  parts.push('"preferenceTags":' + jsonArray(safe.preferenceTags));
  parts.push('"locationLabel":' + jsonString(safe.locationLabel));
  parts.push('"evidenceRefs":' + jsonArray(safe.evidenceRefs));
  parts.push('"mealCount":' + safe.mealCount.toString());
  return '{' + parts.join(',') + '}';
}

function jsonString(value: string): string {
  return '"' + value.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
}

function jsonArray(values: string[]): string {
  let items: string[] = [];
  for (let i = 0; i < values.length; i++) {
    items.push(jsonString(values[i]));
  }
  return '[' + items.join(',') + ']';
}
