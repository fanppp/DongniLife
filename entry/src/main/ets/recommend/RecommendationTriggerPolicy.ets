import { RecTrigger, REC_TRIGGER_MEAL_LOGGED, REC_TRIGGER_EXPRESS_DETECTED,
  REC_TRIGGER_TRIP_PLANNED, REC_TRIGGER_TIME_WINDOW } from './RecTypes';
import { recIsMealSlot, recTimeSlotOf } from './RecTime';
import { MEAL_SCENARIO_ID } from './meal/MealScenario';
import { EXPRESS_SCENARIO_ID } from './express/ExpressScenario';
import { TRIP_SCENARIO_ID } from './trip/TripScenario';

export function buildRecommendationTriggers(now: Date): RecTrigger[] {
  let nowIso = now.toISOString();
  let triggers: RecTrigger[] = [
    { kind: REC_TRIGGER_MEAL_LOGGED, scenarioId: MEAL_SCENARIO_ID, firedAt: nowIso, payload: '' },
    { kind: REC_TRIGGER_EXPRESS_DETECTED, scenarioId: EXPRESS_SCENARIO_ID, firedAt: nowIso, payload: '' },
    { kind: REC_TRIGGER_TRIP_PLANNED, scenarioId: TRIP_SCENARIO_ID, firedAt: nowIso, payload: '' }
  ];
  if (recIsMealSlot(recTimeSlotOf(now))) {
    triggers.push({ kind: REC_TRIGGER_TIME_WINDOW, scenarioId: MEAL_SCENARIO_ID, firedAt: nowIso, payload: '' });
  }
  return triggers;
}
