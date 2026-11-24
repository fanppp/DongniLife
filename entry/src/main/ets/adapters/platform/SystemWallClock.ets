import { WallClockPort } from '../../ports/platform/WallClockPort';

export class SystemWallClock implements WallClockPort {
  nowMs(): number { return Date.now(); }
}
