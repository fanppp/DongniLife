import { common } from '@kit.AbilityKit';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { dataManagerWarn } from '../../datamanager/DataManagerLog';
import { RecSignal } from '../../recommend/RecTypes';
import { RecSignals, REC_SIGNALS_FILE_TRIP } from '../../recommend/RecSignals';
import { TripProbeObservation, TripProbePoint, TripProbePort } from '../../services/recommend/TripProbeService';
import { RecLocationService } from '../../utils/RecLocationService';
import { AmapPoiSearch } from '../../utils/AmapPoiSearch';
import { AppLogger } from '../../utils/AppLogger';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export class TripProbeAdapter implements TripProbePort {
  private readonly filesDir: string;
  private readonly storage: DataManagerStorage;
  private readonly context: () => common.UIAbilityContext;
  private readonly key: () => string;
  constructor(filesDir: string, storage: DataManagerStorage, context: () => common.UIAbilityContext,
    key: () => string) {
    this.filesDir = filesDir;
    this.storage = storage;
    this.context = context;
    this.key = key;
  }
  enabled(): boolean { return this.filesDir.length > 0 && RecLocationService.isEnabled(this.filesDir); }
  loadSignals(): RecSignal[] { return new RecSignals(this.filesDir, this.storage, REC_SIGNALS_FILE_TRIP).load(Date.now()); }
  async probe(signals: RecSignal[], canContinue?: () => boolean, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<TripProbeObservation> {
    let result = await RecLocationService.probe({ context: this.context(), filesDir: this.filesDir,
      amapKey: this.key(), hasActiveTripSignal: RecLocationService.hasActiveTripSignal(signals), nowMs: Date.now(),
      canContinue: canContinue, cancellation: cancellation, resources: resources });
    let point: TripProbePoint | null = null;
    if (result.amapPoint !== null) {
      point = { latitude: result.amapPoint.latitude, longitude: result.amapPoint.longitude };
    }
    let observation: TripProbeObservation = { ok: result.ok, throttled: result.throttled, label: result.label,
      hasTransition: result.transition !== null, city: result.city, amapPoint: point };
    return observation;
  }
  search(latitude: number, longitude: number, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<string[]> {
    return AmapPoiSearch.searchAroundNames(latitude, longitude, 3000, 3, this.key(), cancellation, resources);
  }
  save(signal: RecSignal): void { new RecSignals(this.filesDir, this.storage, REC_SIGNALS_FILE_TRIP).add(signal); }
  now(): Date { return new Date(); }
  warn(message: string, error?: Error): void {
    if (error === undefined) dataManagerWarn(message);
    else AppLogger.warnCause('RecService', message, error);
  }
}
