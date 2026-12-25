import { describe, it, expect } from '@ohos/hypium'
import { DownloadProgress, GiteeUpdateRepository, harmonyPackageName, hasHapStructure, isHarmonyPackageUrl,
  UpdateCheckState } from '../main/ets/common/AppUpdate'
import { settledCharge, DigitWheel } from '../main/ets/common/CloseBalance'
import { ConsumptionRecord, PendingSettlement } from '../main/ets/common/HotWaterModels'

const ROOT = 'https://gitee.com/Solbrilo/quzhi-campus-third-party/releases/download/'

function release(version: string, draft: boolean = false, preview: boolean = false): Object {
  const name = harmonyPackageName(version)
  const link = ROOT + 'v' + version + '/' + name
  return JSON.parse('{"tag_name":"v' + version + '","draft":' + draft + ',"prerelease":' + preview +
    ',"assets":[{"name":"' + name + '","browser_download_url":"' + link + '"}]}')
}

export default function updateBalanceTest() {
  describe('updateAndBalance', () => {
    it('tracksReceivedBytesWithoutGuessingUnknownTotals', 0, () => {
      const unknown = new DownloadProgress(524288)
      expect(unknown.total).assertEqual(0)
      expect(unknown.sizeLabel()).assertEqual('已下载 0.50 MB')
      const part = new DownloadProgress(3145728, 8388608)
      expect(part.percent).assertEqual(37)
      expect(part.sizeLabel()).assertEqual('3.00 / 8.00 MB')
    })

    it('reservesFullProgressForTheVerifiedPackageAndResetsOnRetry', 0, () => {
      expect(new DownloadProgress(2048, 2048).percent).assertEqual(99)
      expect(new DownloadProgress(2048, 2048, true).percent).assertEqual(100)
      expect(new DownloadProgress().percent).assertEqual(0)
    })

    it('selectsOnlyNewerPublishedHapsAndKeepsTheDownloadUrl', 0, () => {
      const repo = new GiteeUpdateRepository()
      const result = repo.selectUpdate([release('3.1.0', true), release('5.0.0', false, true),
        release('2.10.0'), release('2.9.0'), release('6.0.0-beta')], '2.9.0')
      expect(result.state).assertEqual(UpdateCheckState.UPDATE_AVAILABLE)
      expect(result.update?.versionName).assertEqual('2.10.0')
      expect(result.update?.packageUrl).assertEqual(ROOT + 'v2.10.0/hotwater-harmony-v2.10.0.hap')
      expect(repo.selectUpdate([release('2.3.1'), release('1.6.0')], '2.3.1').state)
        .assertEqual(UpdateCheckState.UP_TO_DATE)
    })

    it('rejectsWrongAssetsOrUntrustedLinks', 0, () => {
      const link = ROOT + 'v3.0.0/hotwater-harmony-v3.0.0.hap'
      expect(isHarmonyPackageUrl(link + '?download=1', '3.0.0')).assertTrue()
      expect(isHarmonyPackageUrl(link.replace('https:', 'http:'), '3.0.0')).assertFalse()
      expect(isHarmonyPackageUrl(link.replace('gitee.com', 'example.org'), '3.0.0')).assertFalse()
      expect(isHarmonyPackageUrl(link, '3.1.0')).assertFalse()
      const wrong = JSON.parse(JSON.stringify(release('3.0.0')).replace('harmony-v3.0.0.hap', 'android-v3.0.0.apk')) as Object
      expect(new GiteeUpdateRepository().selectUpdate([wrong], '2.3.1').state).assertEqual(UpdateCheckState.NO_RELEASE)
    })

    it('checksThePackageDirectoryBeforeSaving', 0, () => {
      const data = new ArrayBuffer(30 + 46 * 2 + 11 + 15 + 22)
      const view = new DataView(data)
      view.setUint32(0, 0x04034b50, true)
      let offset = 30
      for (let name of ['module.json', 'ets/modules.abc']) {
        view.setUint32(offset, 0x02014b50, true)
        view.setUint16(offset + 28, name.length, true)
        for (let i = 0; i < name.length; i++) view.setUint8(offset + 46 + i, name.charCodeAt(i))
        offset += 46 + name.length
      }
      view.setUint32(offset, 0x06054b50, true)
      view.setUint32(offset + 12, offset - 30, true)
      view.setUint32(offset + 16, 30, true)
      expect(hasHapStructure(data)).assertTrue()
      expect(hasHapStructure(data.slice(0, data.byteLength - 1))).assertFalse()
      view.setUint8(76, 0)
      expect(hasHapStructure(data)).assertFalse()
      expect(hasHapStructure(new ArrayBuffer(3))).assertFalse()
    })

    it('onlyShowsTheMatchingVerifiedChargeWhenTheWalletHasSettled', 0, () => {
      const record = new ConsumptionRecord()
      record.id = 42
      record.consumptionYuan = 1.005
      const pending = new PendingSettlement()
      pending.recordId = 42
      expect(settledCharge(42, '8.00', [], [record])).assertEqual('')
      record.settlementVerified = true
      expect(settledCharge(42, '--', [], [record])).assertNull()
      expect(settledCharge(42, '8.00', [pending], [record])).assertNull()
      expect(settledCharge(43, '8.00', [], [record])).assertEqual('')
      pending.recordId = 41
      expect(settledCharge(42, '8.00', [pending], [record])).assertEqual('¥1.01')
      record.consumptionYuan = 0
      expect(settledCharge(42, '8.00', [], [record])).assertEqual('¥0.00')
      record.consumptionYuan = 0.003
      expect(settledCharge(42, '8.00', [], [record])).assertEqual('< ¥0.01')
    })

    it('keepsRollingForwardAndStopsOnTheExactDigit', 0, () => {
      for (let at of [0.05, 0.62, 3.15]) {
        for (let target = 0; target < 10; target++) {
          const wheel = new DigitWheel(target, 9)
          const start = wheel.position(at)
          const end = wheel.stop(at, target)
          expect(Math.abs(wheel.position(at) - start) < 0.0001).assertTrue()
          let last = start
          let smooth = true
          for (let t = at; t < end; t += 0.016) {
            const value = wheel.position(t)
            smooth = smooth && value >= last - 0.00001 && value - last <= 0.21
            last = value
          }
          expect(smooth).assertTrue()
          expect(wheel.position(end + 0.1) % 10).assertEqual(target)
        }
      }
    })
  })
}
