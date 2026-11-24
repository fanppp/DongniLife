import { RecommendationPort } from '../../ports/recommend/RecommendationPort';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { RecSignal, REC_TRIGGER_LOCATION_FENCE } from '../../recommend/RecTypes';
import { TripFencePayload, TRIP_SCENARIO_ID, emptyTripFencePayload, normalizeCityName,
  stringifyTripFencePayload } from '../../recommend/trip/TripScenario';

export interface TripProbePoint { latitude: number; longitude: number; }
export interface TripProbeObservation {
  ok: boolean;
  throttled: boolean;
  label: string;
  hasTransition: boolean;
  city: string;
  amapPoint: TripProbePoint | null;
}
export interface TripProbePort {
  enabled(): boolean;
  loadSignals(): RecSignal[];
  probe(signals: RecSignal[], canContinue?: () => boolean, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<TripProbeObservation>;
  search(latitude: number, longitude: number, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<string[]>;
  save(signal: RecSignal): void;
  now(): Date;
  warn(message: string, error?: Error): void;
}

export class TripProbeService {
  private inFlight: boolean = false;
  private readonly port: TripProbePort;
  constructor(port: TripProbePort) { this.port = port; }

  private async emit(service: RecommendationPort, payload: TripFencePayload, canContinue?: () => boolean): Promise<void> {
    await service.onTrigger({ kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID,
      firedAt: this.port.now().toISOString(), payload: stringifyTripFencePayload(payload) }, canContinue);
  }

  async run(service: RecommendationPort, canContinue?: () => boolean, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<void> {
    if (canContinue !== undefined && !canContinue()) return;
    if (this.inFlight || !this.port.enabled()) return;
    this.inFlight = true;
    try {
      let signals = this.port.loadSignals();
      let probe = await this.port.probe(signals, canContinue, cancellation, resources);
      if (canContinue !== undefined && !canContinue()) return;
      if (!probe.ok || probe.throttled) return;
      if (probe.hasTransition) {
        let payload = emptyTripFencePayload();
        payload.fenceLabel = probe.label;
        payload.fenceChanged = true;
        await this.emit(service, payload, canContinue);
      }
      for (let i = 0; i < signals.length; i++) {
        if (canContinue !== undefined && !canContinue()) return;
        let signal = signals[i];
        if (signal.kind !== 'trip') continue;
        let city = signal.arrivedCity ?? '';
        let pois = signal.arrivedPois ?? [];
        if (signal.arrived === true) {
          if (city.length === 0 || pois.length === 0) {
            this.port.warn('trip arrival state incomplete, skip re-fire: ' + signal.id);
            continue;
          }
        } else {
          if (probe.city.length === 0 || probe.amapPoint === null ||
            normalizeCityName(probe.city) !== normalizeCityName(signal.place)) continue;
          try { pois = await this.port.search(probe.amapPoint.latitude, probe.amapPoint.longitude, cancellation, resources); }
          catch (error) {
            if (canContinue !== undefined && !canContinue()) return;
            this.port.warn('trip searchAround failed', error as Error); continue;
          }
          if (canContinue !== undefined && !canContinue()) return;
          if (pois.length === 0) continue;
          city = normalizeCityName(signal.place);
          let arrived: RecSignal = { id: signal.id, kind: signal.kind, place: signal.place, order: signal.order,
            time: signal.time, detectedAt: signal.detectedAt, ttlDays: signal.ttlDays, arrived: true,
            arrivedCity: city, arrivedPois: pois };
          this.port.save(arrived);
        }
        let payload = emptyTripFencePayload();
        payload.fenceLabel = probe.label;
        payload.arrivedCity = city;
        payload.pois = pois;
        await this.emit(service, payload, canContinue);
      }
    } catch (error) {
      if (canContinue === undefined || canContinue()) this.port.warn('trip probe chain failed', error as Error);
    } finally {
      this.inFlight = false;
    }
  }
}
