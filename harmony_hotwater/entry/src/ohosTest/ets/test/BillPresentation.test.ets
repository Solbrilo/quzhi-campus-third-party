import { describe, it, expect } from '@ohos/hypium'
import { billPeriods, filterBillEntries, toggleBillGroupCollapsed } from '../../../main/ets/common/BillPresentation'
import { parseBills, uniqueBills, billTotal } from '../../../main/ets/common/CampusData'
import { ConsumptionRecord } from '../../../main/ets/common/HotWaterModels'
import { HotWaterStore } from '../../../main/ets/common/HotWaterStore'

function makeRecord(
  id: number,
  endedAtMillis: number,
  consumptionYuan: number,
  usageDurationMillis: number,
  settlementVerified: boolean = true
): ConsumptionRecord {
  const record = new ConsumptionRecord()
  record.id = id
  record.endedAtMillis = endedAtMillis
  record.consumptionYuan = consumptionYuan
  record.usageDurationMillis = usageDurationMillis
  record.settlementVerified = settlementVerified
  return record
}

export default function billPresentationTest() {
  describe('billPresentation', () => {
    it('usesCampusDatesAndFallsBackToTheRequestedPeriod', 0, () => {
      const entries = uniqueBills(parseBills(JSON.parse('[{"consumeDate":"2026-02-01"},{"consumeDate":"2026-01-31"},{}]'),
        '2026-02'))
      expect(entries[0].period).assertEqual('2026-02')
      expect(filterBillEntries(entries, 2026, 2).length).assertEqual(2)
      expect(billPeriods(entries).join(',')).assertEqual('2026-02,2026-01')
    })

    it('keepsEveryMonthWhenSwitchingToAnnualScope', 0, () => {
      const entries = parseBills(JSON.parse('[{"consumeDate":"2025-12-20"},{"consumeDate":"2026-06-20"},' +
        '{"consumeDate":"2026-07-20"},{"consumeDate":"2026-08-20"}]'), '2026-08')
      expect(filterBillEntries(entries, 2026, 8).length).assertEqual(1)
      const annual = filterBillEntries(entries, 2026, 0)
      expect(annual.length).assertEqual(3)
      expect(billPeriods(annual).join(',')).assertEqual('2026-08,2026-07,2026-06')
    })

    it('estimatesWaterFromTotalMilliYuan', 0, () => {
      const entries = parseBills(JSON.parse('[{"consumeMoney":"0.004","waterStr":"500mL"},' +
        '{"consumeMoney":"1.006"},{"consumeMoney":"0"}]'), '2026-05')
      expect(billTotal(entries, false)).assertEqual('¥ 1.01')
      expect(billTotal(entries, true)).assertEqual('约 37.407 L')
    })

    it('maintainsCollapsedMonthsWithoutDuplicates', 0, () => {
      const keys = toggleBillGroupCollapsed(['2026-04', '2026-04'], '2026-05')
      expect(keys.join(',')).assertEqual('2026-04,2026-05')
      expect(toggleBillGroupCollapsed(keys, '2026-05').join(',')).assertEqual('2026-04')
    })

    it('retainsTheNewestTwelveHundredRecordsByEndTimeThenId', 0, () => {
      const records: ConsumptionRecord[] = []
      const endedAtMillis = new Date(2026, 4, 20, 12, 0).getTime()
      for (let id = 1; id <= 1202; id++) {
        records.push(makeRecord(id, endedAtMillis, 1, 0))
      }
      const normalized = HotWaterStore.normalizeConsumptionRecords(records)

      expect(normalized.length).assertEqual(1200)
      expect(normalized[0].id).assertEqual(1202)
      expect(normalized[1199].id).assertEqual(3)
    })
  })
}
