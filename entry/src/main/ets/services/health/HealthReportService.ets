import { buildHealthReport, dateFromLocalKey, reportRange } from '../../domain/health/HealthReport';
import type { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { HealthMealService } from './HealthMealService';
import { WeightRecordService } from './WeightRecordService';

/** Reports are computed locally from the current ledgers on every call; the caller keeps the returned snapshot. */
export class HealthReportService {
  private constructor() {}

  static async report(filesDir: string, type: ReportPeriodType, anchor: string): Promise<HealthReport> {
    const identity = personalIntelligenceSession.require();
    const revision = personalIntelligenceSession.capture();
    const anchorDate = dateFromLocalKey(anchor) ?? new Date();
    const meals = await HealthMealService.forDirectory(filesDir).list();
    const weights = await WeightRecordService.forDirectory(filesDir).list();
    personalIntelligenceSession.assert(revision, identity.subjectId);
    return buildHealthReport(meals, weights, reportRange(type, anchorDate, new Date()));
  }
}
