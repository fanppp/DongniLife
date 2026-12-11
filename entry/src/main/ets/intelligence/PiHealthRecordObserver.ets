// 餐食记录 → 规范事件的平台层桥接：把餐食业务存储的变化经公共领域适配器交给 Data Core。
// 餐食账本仍是餐食事实的唯一权威写入路径；这里只发布"记录已保存 / 已删除"及其幂等键。

import { HealthMealRecordObserver } from '../domain/health/HealthMealRecordObserver';
import type { MealRecord } from '../domain/health/MealModels';
import { PI_NAMESPACE_HEALTH_AGENT } from './contracts/PiContractValues';
import { piMealContextKey, piMealRecord } from './domains/health/PiHealthDomain';
import { PiDomainEventPublisher } from './PiDomainEventPublisher';

export class PiHealthRecordObserver implements HealthMealRecordObserver {
  async saved(filesDir: string, record: MealRecord, corrected: boolean): Promise<void> {
    await PiDomainEventPublisher.publishRecord(filesDir, piMealRecord(record.id, record.eatenAt, record.category,
      record.foods.map((food): string => food.name), record.foods.map((food): string => food.nutritionSource),
      record.updatedAt, corrected));
  }

  async removed(filesDir: string, recordId: string): Promise<void> {
    await PiDomainEventPublisher.retract(filesDir, PI_NAMESPACE_HEALTH_AGENT, piMealContextKey(recordId));
  }
}
