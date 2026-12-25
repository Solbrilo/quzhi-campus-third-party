import { ConsumptionRecord, PendingSettlement } from './HotWaterModels'

export const CHARGE_DURATION_MS = 4500
export const POST_CLOSE_DELAYS: number[] = [350, 900, 1800, 3200]

// null means the wallet or this particular settlement is still pending.
// An empty label ends the animation without guessing a debit from a wallet delta.
export function settledCharge(id: number, balance: string, pending: PendingSettlement[],
  records: ConsumptionRecord[]): string | null {
  if (!id) return ''
  if (balance === '--' || pending.some((item: PendingSettlement) => item.recordId === id)) return null
  const record = records.find((item: ConsumptionRecord) => item.id === id)
  if (!record?.settlementVerified || !Number.isFinite(record.consumptionYuan) || record.consumptionYuan < 0) return ''
  const milli = Math.round(record.consumptionYuan * 1000)
  if (milli > 0 && milli < 10) return '< ¥0.01'
  return '¥' + (Math.round(milli / 10) / 100).toFixed(2)
}

// Same integrated smoothstep velocity curve and stagger as Android DigitWheel.
// Position is in digit heights, time is in seconds.
export class DigitWheel {
  private speed: number
  private ramp: number = 0.62
  private start: number
  private brakeAt: number = 0
  private braking: number = 0
  private end: number = 0

  constructor(place: number, start: number) {
    this.speed = 12.5 - Math.min(Math.max(place, 0), 8) * 0.3
    this.start = start
  }

  private distance(seconds: number, duration: number): number {
    const t = Math.min(1, Math.max(0, seconds / duration))
    return this.speed * duration * t * t * t * (1 - 0.5 * t)
  }

  position(time: number): number {
    if (this.braking && time >= this.brakeAt) {
      return this.end - this.distance(this.brakeAt + this.braking - time, this.braking)
    }
    return this.start + this.distance(time, this.ramp) + this.speed * Math.max(0, time - this.ramp)
  }

  stop(time: number, target: number): number {
    const at = Math.max(this.ramp, time)
    const from = this.position(at)
    const minimum = from + this.speed * 0.32
    this.end = target + 10 * Math.ceil((minimum - target) / 10)
    const travel = (this.end - from) / this.speed
    this.braking = Math.min(1.04, 2 * travel)
    this.brakeAt = at + travel - this.braking / 2
    return this.brakeAt + this.braking
  }
}
