import type { TravelMapPort, TravelWeatherDay } from './TravelPlanningPipeline';
import { weatherAdvice } from './TravelPlanningPipeline';
import type { TripPlan, TripPlanDay, TripStep } from './TripPlan';

interface ForecastRecord extends TravelWeatherDay {
  fetchedAt: number;
  source: string;
}

export interface TravelWeatherState {
  forecasts: ForecastRecord[];
  alerted: string[];
}

const HOUR = 3600000;
const localDate = (now: number): string => new Date(now + 8 * HOUR).toISOString().slice(0, 10);

function recent(state: TravelWeatherState, day: TripPlanDay, now: number): ForecastRecord | undefined {
  return state.forecasts.find(f => f.date === day.date && f.city === day.city &&
    f.fetchedAt <= now && now - f.fetchedAt < 6 * HOUR);
}

function affected(plan: TripPlan, day: TripPlanDay): TripStep[] {
  return plan.steps.filter(s => s.date === day.date && s.city === day.city && !s.completed && !s.skipped &&
    (s.kind === 'visit' || s.kind === 'reservation') && s.indoor === false);
}

function risk(f: ForecastRecord): string {
  const sky = (f.dayWeather ?? f.text) + (f.nightWeather ?? '');
  return /雷|冰雹|暴雨/.test(sky) ? '强对流或暴雨' : /雪/.test(sky) ? '降雪' : /雨/.test(sky) ? '降雨' :
    (f.dayTemp ?? 0) >= 35 ? '高温' : '';
}

function alternative(plan: TripPlan, day: TripPlanDay): string {
  const indoor = plan.steps.find(s => s.indoor && s.city === day.city && s.date > day.date &&
    !s.completed && !s.skipped && !s.required && !s.locked && s.kind === 'visit' && s.bookingState !== 'confirmed');
  return indoor ? '室内备选「' + indoor.title + '」，调换前请核对开放时间、预约和路程。' :
    '后续行程中没有可调换的同城室内景点。';
}

export function withTravelWeather(plan: TripPlan, state: TravelWeatherState, now: number): TripPlan {
  if (plan.status !== 'confirmed' || !plan.days) return plan;
  return { ...plan, days: plan.days.map(day => {
    if (day.date < localDate(now)) return day;
    const f = recent(state, day, now);
    if (!f) return { ...day, weather: '天气待更新', advice: '' };
    const names = affected(plan, day).map(s => s.title);
    const advice = risk(f) && names.length ? risk(f) + '可能影响' + names.join('、') + '。' +
      alternative(plan, day) : weatherAdvice(f);
    return { ...day, weather: f.text + ' · ' + f.source, advice };
  }) };
}

async function forecast(map: TravelMapPort, city: string): Promise<TravelWeatherDay[]> {
  let timer = -1;
  try {
    return await Promise.race([map.forecast(city), new Promise<TravelWeatherDay[]>(resolve => {
      timer = setTimeout(() => resolve([]), 4000);
    })]);
  } catch {
    return [];
  } finally {
    if (timer >= 0) clearTimeout(timer);
  }
}

export async function collectTravelWeather(plans: TripPlan[], state: TravelWeatherState, now: number,
  map: TravelMapPort, force: boolean): Promise<ForecastRecord[]> {
  const cities = new Set<string>();
  const start = localDate(now);
  const end = localDate(now + 48 * HOUR);
  for (const plan of plans) {
    for (const day of plan.days ?? []) {
      if (day.city && day.date >= start && day.date <= end && (force || !recent(state, day, now))) cities.add(day.city);
    }
  }
  const results: ForecastRecord[] = [];
  await Promise.all(Array.from(cities).map(async city => {
    for (const day of await forecast(map, city)) {
      if (day.city === city && day.date >= start && day.date <= end && day.text && day.text !== '暂无当日预报') {
        results.push({ ...day, source: '高德天气', fetchedAt: now });
      }
    }
  }));
  return results;
}

export function updateTravelWeather(state: TravelWeatherState, records: ForecastRecord[], plans: TripPlan[],
  now: number): string[] {
  const alerts: string[] = [];
  state.forecasts = state.forecasts.filter(f => f.date >= localDate(now));
  for (const record of records) {
    const index = state.forecasts.findIndex(f => f.city === record.city && f.date === record.date);
    if (index < 0) state.forecasts.push(record);
    else if (state.forecasts[index].fetchedAt <= record.fetchedAt) state.forecasts[index] = record;
  }
  state.alerted = state.alerted.filter(k => k.split('|')[2] >= localDate(now));
  for (const plan of plans) {
    const tripId = plan.briefId || 'plan:' + plan.id;
    for (const day of plan.days ?? []) {
      const f = recent(state, day, now);
      if (!f) continue;
      const prefix = [tripId, day.city, day.date].join('|') + '|';
      const previous = state.alerted;
      state.alerted = previous.filter(k => !k.startsWith(prefix));
      if (!risk(f)) continue;
      for (const step of affected(plan, day)) {
        const key = prefix + risk(f) + '|' + step.id;
        state.alerted.push(key);
        if (!previous.includes(key)) alerts.push(day.date + ' ' + day.city + '有' + risk(f) +
          '，可能影响「' + step.title + '」。' + alternative(plan, day));
      }
    }
  }
  return alerts;
}
