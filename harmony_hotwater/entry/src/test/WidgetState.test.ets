import { describe, expect, it } from '@ohos/hypium'
import { FormState } from '../main/ets/common/WaterFeedback'
import { refreshWidgetBalance } from '../main/ets/common/WidgetSettlement'
import { HotWaterPayload } from '../main/ets/common/HotWaterPayload'
import { DashboardSnapshot, PendingSettlement } from '../main/ets/common/HotWaterModels'

export default function widgetStateTest() {
  describe('widgetState', () => {
    it('showsOnlyDisplayDataOnTheHomeScreen', 0, () => {
      const snapshot = new DashboardSnapshot()
      snapshot.isDeviceOnline = true
      snapshot.balanceLabel = '26.80'
      snapshot.userLabel = 'private'
      snapshot.locationLabel = 'private'
      snapshot.orderNo = 'private'
      const card = FormState.from(snapshot, new Date(2026, 0, 1, 8, 6))
      expect(card.statusText).assertEqual('设备空闲')
      expect(card.balance).assertEqual('26.80')
      expect(card.updated).assertEqual('08:06')
      expect(JSON.stringify(card).includes('private')).assertFalse()
    })

    it('keepsCloseAvailableWhenAnActiveDeviceGoesOffline', 0, () => {
      const snapshot = new DashboardSnapshot()
      snapshot.hasCachedOrder = true
      snapshot.isDeviceOnline = true
      expect(FormState.from(snapshot).statusTone).assertEqual('active')
      snapshot.isDeviceOnline = false
      const card = FormState.from(snapshot)
      expect(card.opened).assertTrue()
      expect(card.statusText).assertEqual('待确认')
      expect(card.statusTone).assertEqual('error')
      expect(card.startedAt).assertEqual(0)
    })

    it('separatesUnknownOccupiedOfflineAndUnconfiguredStates', 0, () => {
      const snapshot = new DashboardSnapshot()
      expect(FormState.from(snapshot).statusText).assertEqual('待确认')
      snapshot.isDeviceBusyByOther = true
      expect(FormState.from(snapshot).statusText).assertEqual('设备占用')
      snapshot.isDeviceOnline = false
      expect(FormState.from(snapshot).statusText).assertEqual('离线')
      const reset = new FormState()
      expect(reset.statusText).assertEqual('待配置')
      expect(reset.opened).assertFalse()
      expect(reset.balance).assertEqual('--')
      expect(reset.alias).assertEqual('')
    })

    it('stopsTheTimerWithoutReplacingTheLastBalanceDuringSettlement', 0, () => {
      const state = FormState.settling()
      expect(state.statusText).assertEqual('结算中')
      expect(state.opened).assertFalse()
      expect(state.startedAt).assertEqual(0)
      expect(JSON.stringify(state).includes('"balance"')).assertFalse()
    })

    it('waitsForTheClosedOrderAndPublishesOnlyTheSettledWallet', 0, async () => {
      const record = new PendingSettlement()
      record.recordId = 42
      const unrelated = new PendingSettlement()
      unrelated.recordId = 12
      const delays: number[] = []
      const result = await refreshWidgetBalance(42, () => true, async () => {
        const snapshot = new DashboardSnapshot()
        if (delays.length === 1) throw new Error('offline')
        if (delays.length === 2) snapshot.balanceLabel = '20.00'
        if (delays.length === 4) snapshot.balanceLabel = '24.37'
        return snapshot
      }, async () => delays.length < 4 ? [record, unrelated] : [unrelated],
        async (ms: number) => { delays.push(ms) })
      expect(delays.join(',')).assertEqual('350,900,1800,3200')
      expect(result?.balanceLabel).assertEqual('24.37')
    })

    it('stopsOnTheFirstSettledBalanceIncludingZero', 0, async () => {
      let checks = 0
      const result = await refreshWidgetBalance(9, () => true, async () => {
        checks++
        const snapshot = new DashboardSnapshot()
        snapshot.balanceLabel = '0.00'
        return snapshot
      }, async (): Promise<PendingSettlement[]> => [], async () => {})
      expect(checks).assertEqual(1)
      expect(result?.balanceLabel).assertEqual('0.00')
    })

    it('rejectsAResultSupersededDuringTheRequest', 0, async () => {
      let current = true
      const result = await refreshWidgetBalance(7, () => current, async () => {
        current = false
        const snapshot = new DashboardSnapshot()
        snapshot.balanceLabel = '18.20'
        return snapshot
      }, async (): Promise<PendingSettlement[]> => [], async () => {})
      expect(result === null).assertTrue()
    })

    it('leavesSlowSettlementsToBackgroundSyncAndDoesNotRetryExpiredCredentials', 0, async () => {
      let checks = 0
      const result = await refreshWidgetBalance(7, () => true, async () => {
        checks++
        return new DashboardSnapshot()
      }, async (): Promise<PendingSettlement[]> => [], async () => {})
      expect(result === null).assertTrue()
      expect(checks).assertEqual(4)
      let expired = false
      try {
        await refreshWidgetBalance(7, () => true, async (): Promise<DashboardSnapshot> => {
          checks++
          throw new Error(HotWaterPayload.CREDENTIAL_EXPIRED_MESSAGE)
        }, async (): Promise<PendingSettlement[]> => [], async () => {})
      } catch (error) {
        expired = HotWaterPayload.isCredentialExpiredError(error)
      }
      expect(expired).assertTrue()
      expect(checks).assertEqual(5)
    })

    it('usesOnlyTheFavoriteOfTheBoundHeater', 0, () => {
      const favorites = '[{"code":"a","label":"一楼"},{"code":"b","label":" 四楼浴室 "}]'
      expect(FormState.favorite(favorites, 'b')).assertEqual('四楼浴室')
      expect(FormState.favorite(favorites, 'c')).assertEqual('')
      expect(FormState.favorite('bad json', 'b')).assertEqual('')
    })
  })
}
