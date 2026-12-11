// 餐食业务记录变化的下游观察者（依赖倒置）。
// 餐食存储只依赖本端口，不依赖个人智能闭环；规范事件的发布由平台层的观察者实现完成。

import { MealRecord } from './MealModels';

export interface HealthMealRecordObserver {
  saved(filesDir: string, record: MealRecord, corrected: boolean): Promise<void>;
  removed(filesDir: string, recordId: string): Promise<void>;
}
