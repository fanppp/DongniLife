// 餐段时间窗与业务日期（设计稿 §7.1）。纯函数，无副作用，可确定性评测。
// 夜宵段跨午夜：businessDate 归属 21:00 起始日，保证 23:59 与次日 00:01 同一幂等键。

export const REC_SLOT_BREAKFAST: string = 'breakfast';
export const REC_SLOT_LUNCH: string = 'lunch';
export const REC_SLOT_DINNER: string = 'dinner';
export const REC_SLOT_LATE: string = 'late';
export const REC_SLOT_NON_MEAL: string = 'non-meal';

// 餐段边界（小时，[start, end)）。夜宵跨午夜特殊处理。
const BREAKFAST_START: number = 5;
const BREAKFAST_END: number = 10;
const LUNCH_START: number = 10;
const LUNCH_END: number = 14;
const DINNER_START: number = 16;
const DINNER_END: number = 21;
const LATE_START: number = 21;      // 21:00 起
const LATE_END: number = 2;         // 至次日 02:00

export function recTimeSlotOf(date: Date): string {
  let hour = date.getHours();
  if (hour >= BREAKFAST_START && hour < BREAKFAST_END) { return REC_SLOT_BREAKFAST; }
  if (hour >= LUNCH_START && hour < LUNCH_END) { return REC_SLOT_LUNCH; }
  if (hour >= DINNER_START && hour < DINNER_END) { return REC_SLOT_DINNER; }
  if (hour >= LATE_START || hour < LATE_END) { return REC_SLOT_LATE; }
  return REC_SLOT_NON_MEAL;
}

export function recIsMealSlot(slot: string): boolean {
  return slot === REC_SLOT_BREAKFAST || slot === REC_SLOT_LUNCH ||
    slot === REC_SLOT_DINNER || slot === REC_SLOT_LATE;
}

function pad2(n: number): string {
  return n.toString().padStart(2, '0');
}

export function recLocalDateKey(date: Date): string {
  return date.getFullYear().toString() + '-' + pad2(date.getMonth() + 1) + '-' + pad2(date.getDate());
}

/**
 * 业务日期：夜宵段（21:00-次日02:00）归属 21:00 起始日。
 * 00:30 的 firedAt 业务日 = 前一天；23:59 = 当天。二者同属一个夜宵 businessDate。
 */
export function recBusinessDate(date: Date): string {
  let hour = date.getHours();
  if (hour < LATE_END) {
    // 凌晨 0-2 点：归属前一天
    let previous = new Date(date.getTime() - 24 * 60 * 60 * 1000);
    return recLocalDateKey(previous);
  }
  return recLocalDateKey(date);
}

/**
 * 餐段结束时刻（ISO）。用于候选 expiresAt。
 * 夜宵段结束 = 次日 02:00。
 */
export function recSlotEnd(date: Date, slot: string): string {
  let base = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  if (slot === REC_SLOT_BREAKFAST) { base.setHours(BREAKFAST_END, 0, 0, 0); }
  else if (slot === REC_SLOT_LUNCH) { base.setHours(LUNCH_END, 0, 0, 0); }
  else if (slot === REC_SLOT_DINNER) { base.setHours(DINNER_END, 0, 0, 0); }
  else if (slot === REC_SLOT_LATE) {
    // 21 点后 → 次日 02:00；凌晨 0-2 点 → 当日 02:00
    if (date.getHours() >= LATE_START) {
      base = new Date(base.getTime() + 24 * 60 * 60 * 1000);
    }
    base.setHours(LATE_END, 0, 0, 0);
  } else {
    // 非餐段：1 小时后过期（兜底）
    return new Date(date.getTime() + 60 * 60 * 1000).toISOString();
  }
  return base.toISOString();
}

/** 按 createdAt 时刻猜餐段（用于 RecMealEntry.slotGuess）。 */
export function recGuessMealSlot(isoCreatedAt: string): string {
  let date = new Date(isoCreatedAt);
  if (isNaN(date.getTime())) { return REC_SLOT_NON_MEAL; }
  return recTimeSlotOf(date);
}
