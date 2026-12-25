import { describe, expect, it } from '@ohos/hypium'
import { activityDay, ActivityPeriod } from '../main/ets/common/AnonymousActivity'

export default function activityTest() {
  describe('anonymousActivity', () => {
    it('usesBeijingDayAcrossYearBoundary', 0, () => {
      expect(activityDay(Date.UTC(2026, 11, 31, 15, 59, 59))).assertEqual('2026-12-31')
      expect(activityDay(Date.UTC(2026, 11, 31, 16))).assertEqual('2027-01-01')
    })

    it('reusesTokensAcrossRetriesAndVersionChanges', 0, () => {
      const first = ActivityPeriod.restore('', '2026-12-23', 10, () => 'a'.repeat(64))
      const retry = ActivityPeriod.restore(JSON.stringify(first), first.period, 10, () => 'b'.repeat(64))
      expect(retry.token).assertEqual(first.token)
      expect(retry.acknowledged).assertEqual('')
      first.acknowledged = '2.3.1'
      const upgraded = ActivityPeriod.restore(JSON.stringify(first), first.period, 10, () => 'b'.repeat(64))
      expect(upgraded.acknowledged).assertEqual('2.3.1')
      expect(upgraded.payload('2.4.0')).assertEqual('{"day":"2026-12-23","token":"' + first.token + '","version":"2.4.0"}')
    })

    it('rotatesDailyAndMonthlyTokensAndForgetsPreviousInstalls', 0, () => {
      const daily = ActivityPeriod.restore('', '2026-12-23', 10, () => 'a'.repeat(64))
      daily.acknowledged = '2.3.1'
      const raw = JSON.stringify(daily)
      const next = ActivityPeriod.restore(raw, '2026-12-24', 10, () => 'b'.repeat(64))
      const restored = ActivityPeriod.restore(raw, daily.period, 11, () => 'c'.repeat(64))
      const monthly = ActivityPeriod.restore('', '2026-12', 10, () => 'd'.repeat(64))
      expect(next.token).assertEqual('b'.repeat(64))
      expect(restored.token).assertEqual('c'.repeat(64))
      expect(next.acknowledged).assertEqual('')
      expect(monthly.payload('2.3.1')).assertEqual('{"month":"2026-12","token":"' + monthly.token + '","version":"2.3.1"}')
      expect(ActivityPeriod.restore(JSON.stringify(monthly), '2027-01', 10, () => 'e'.repeat(64)).token)
        .assertEqual('e'.repeat(64))
    })
  })
}
