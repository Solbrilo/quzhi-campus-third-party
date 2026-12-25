import { resolveDarkMode } from '../main/ets/common/AppAppearance'
import { describe, expect, it } from '@ohos/hypium'
import { parseBills, uniqueBills, billTotal, estimatedWater, parseWaterPrice, parseBath, parsePackages, normalizeAmount, orderInfo,
  validCode, row } from '../main/ets/common/CampusData'
import { ConfigFlowBridge } from '../main/ets/common/ConfigFlowBridge'
import { bathErrorMessage, CampusSession } from '../main/ets/common/CampusClient'
import { announcements, nextPrompt, campusLetters, messageText, messageBody } from '../main/ets/common/Inbox'
import { HotWaterConfig } from '../main/ets/common/HotWaterModels'

export default function campusDataTest() {
  describe('campusData', () => {
    it('followsWindowAppearanceOnlyInSystemMode', 0, () => {
      expect(resolveDarkMode('dark', false)).assertTrue()
      expect(resolveDarkMode('light', true)).assertFalse()
      expect(resolveDarkMode('system', true)).assertTrue()
      expect(resolveDarkMode('system', false)).assertFalse()
    })

    it('allowsServicesWithoutHeaterButRequiresBindingForControl', 0, () => {
      const c = new HotWaterConfig()
      c.projectId = 1
      c.userId = 2
      c.accountId = 3
      c.loginCode = 'demo'
      c.telephone = 'demo'
      expect(c.hasAccount()).assertTrue()
      expect(c.isComplete()).assertFalse()
    })

    it('discardsLateResponsesAfterNewBindingOrClear', 0, () => {
      const stale = new CampusSession()
      ConfigFlowBridge.markConfigMutationStarted()
      const active = new CampusSession()
      expect(active.current()).assertTrue()
      expect(stale.current()).assertFalse()
      ConfigFlowBridge.beginDataClear()
      expect(active.current()).assertFalse()
      const pending = new CampusSession()
      pending.cancel()
      expect(pending.current()).assertFalse()
    })

    it('estimatesWaterFromTheAmountEvenWhenServerVolumeDiffers', 0, () => {
      const bills = parseBills(JSON.parse('[{"consumeBillDTO":{"orderId":1,"consumeMoney":"2.565","waterStr":"250mL"}},' +
        '{"orderId":2,"consumeMoney":"0.189"},{"orderId":3,"consumeMoney":"","water":"5L"}]'), '2026-01')
      expect(billTotal([bills[0]], true)).assertEqual('约 95 L')
      expect(billTotal([bills[1]], true)).assertEqual('约 7 L')
      expect(billTotal(bills, false)).assertEqual('¥ 2.754（部分）')
      expect(billTotal(bills, true)).assertEqual('约 102 L（部分）')
      expect(uniqueBills(bills.concat(bills)).length).assertEqual(3)
      expect(billTotal([bills[2]], false)).assertEqual('待同步')
      expect(billTotal([bills[2]], true)).assertEqual('待同步')
    })

    it('roundsWaterOnceAndDistinguishesZeroFromAnUnknownAmount', 0, () => {
      const bills = parseBills(JSON.parse('[{"consumeMoney":"0.013"},{"consumeMoney":"0.013"},{"consumeMoney":"0"}]'),
        '2026-02')
      expect(billTotal([bills[0]], true)).assertEqual('约 0.481 L')
      expect(billTotal(bills, true)).assertEqual('约 0.963 L')
      expect(billTotal([bills[2]], true)).assertEqual('约 0 L')
      expect(estimatedWater(-1)).assertEqual('待同步')
      expect(estimatedWater(Number.NaN)).assertEqual('待同步')
    })

    it('recalculatesWaterWithLocalPriceWithoutChangingMoney', 0, () => {
      const bills = parseBills(JSON.parse('[{"consumeMoney":"1"},{"consumeMoney":"0.5"},{"consumeMoney":""}]'), '2026-01')
      const price = parseWaterPrice(' 0.025000 ')
      expect(price).assertEqual(0.025)
      expect(billTotal([bills[0]], true, price)).assertEqual('约 40 L')
      expect(billTotal(bills, true, price)).assertEqual('约 60 L（部分）')
      expect(billTotal(bills, false, price)).assertEqual('¥ 1.50（部分）')
      expect(estimatedWater(275, parseWaterPrice('.0275'))).assertEqual('约 10 L')
      expect(estimatedWater(1, 0.016)).assertEqual('约 0.063 L')
      expect(estimatedWater(100, 0)).assertEqual('待同步')
      expect(estimatedWater(100, Number.NaN)).assertEqual('待同步')
    })

    it('rejectsInvalidWaterPrices', 0, () => {
      const invalid: string[] = ['', '0', '-1', 'NaN', '1e3', '0.0012345', '1.2.3', '1000000']
      invalid.forEach((input: string) => {
        expect(parseWaterPrice(input)).assertEqual(0)
      })
    })

    it('assignsBillPeriodsWithQueryFallback', 0, () => {
      const bills = parseBills(JSON.parse('[{"consumeDate":"2026-02-01 12:00:00"},{"consumeDate":"2026/3/8"},' +
        '{"consumeDate":"20260401120000"},{"consumeDate":"2026-13-01"},{}]'), '2026-01')
      expect(bills[0].period).assertEqual('2026-02')
      expect(bills[1].period).assertEqual('2026-03')
      expect(bills[2].period).assertEqual('2026-04')
      expect(bills[3].period).assertEqual('2026-01')
      expect(bills[4].period).assertEqual('2026-01')
    })

    it('keepsRawBathServiceMessagesAndIdentifiersOffScreen', 0, () => {
      expect(bathErrorMessage({ 'errorCode': 4004, 'errorMessage': 'private detail' }))
        .assertEqual('暂时无法查询浴室设备，请稍后刷新（错误码 4004）')
      expect(bathErrorMessage({ 'errorCode': '12345678901', 'message': '参数无效 private detail' }))
        .assertEqual('浴室查询参数未通过校验')
      expect(bathErrorMessage({ 'msg': '暂未开通此服务' })).assertEqual('学校暂未开放浴室查询')
    })

    it('keepsStrayRoomNumbersOutOfFloorFilters', 0, () => {
      const rooms = parseBath(row(JSON.parse('{"deviceList":[{"deviceName":"897号"},{"deviceName":"401号","isUse":0},{"deviceName":"417号","isUse":1}]}')))
      expect(rooms[0].floor).assertEqual(4)
      expect(rooms[1].floor).assertEqual(4)
      expect(rooms[2].floor).assertEqual(0)
      expect(rooms[2].state).assertEqual(-1)
    })

    it('preservesLeadingZeroesAndRejectsInvalidCodes', 0, () => {
      expect(validCode({ 'useCode': '01234567' }, true)).assertEqual('01234567')
      let failed = false
      try {
        validCode({ 'useCode': '12' }, true)
      } catch (error) {
        failed = true
      }
      expect(failed).assertTrue()
    })

    it('acceptsOnlyValidUniquePlansAndAppPayOrders', 0, () => {
      const options = parsePackages(JSON.parse('[{"typeId":1,"amount":"5.00"},{"typeId":1,"amount":"6"},{"typeId":2,"amount":0}]'))
      expect(options.length).assertEqual(1)
      expect(options[0].amount).assertEqual('5')
      expect(normalizeAmount('10000.01')).assertEqual('')
      expect(normalizeAmount('1e2')).assertEqual('')
      let rejected = false
      try {
        orderInfo('https://example.org/?sign=test')
      } catch (error) {
        rejected = true
      }
      expect(rejected).assertTrue()
    })

    it('keepsOnlyTheSummaryInTheListAndDeduplicatesByMessageRevision', 0, () => {
      const data: Object = JSON.parse('[{"pushId":"1","pushTime":"2026-12-20","pushTitle":"通知","pushContent":"摘要",' +
        '"fullContent":"<p>通知</p><p>发布日期：2026年12月20日</p><p>正文</p>"},' +
        '{"pushId":"1","pushTime":"2026-12-20"},{"pushId":"1","pushTime":"2026-12-21","pushContent":"更新"}]')
      const messages = campusLetters(data, 'project:account:user')
      expect(messages.length).assertEqual(2)
      expect(messages[0].summary).assertEqual('摘要')
      expect(messages[0].body).assertEqual('正文')
      expect(messages[0].key).assertEqual('project:account:user:1:2026-12-20')
      expect(messages[1].body).assertEqual('更新')
    })

    it('rendersNativeTextWithoutHtmlCodeOrRepeatedMetadata', 0, () => {
      const body = messageText('<head>title</head><style>css</style><script>skip\nthis</script>' +
        '<p>通知 2026/12/20 10:00</p>正文&nbsp;&amp;&nbsp;后续<br>通知')
      expect(messageBody(body, '通知', '2026-12-20T10:00:00')).assertEqual('正文 & 后续\n通知')
      expect(messageBody('通知正文', '通知', '2026-12-20')).assertEqual('通知正文')
      expect(messageBody('标题\n日期：2026-12-20', '标题', '2026-12-20')).assertEqual('')
    })

    it('keepsHistorySilentAndSeparatesDismissalFromReadState', 0, () => {
      const campus = campusLetters(JSON.parse('[{"pushId":"2"},{"pushId":"1"}]'), 'school')
      const known = [campus[1].key]
      expect(nextPrompt(campus, [], [], undefined, 0) === undefined).assertTrue()
      expect(nextPrompt(campus, [], [], known, 0)?.key).assertEqual(campus[0].key)
      expect(nextPrompt(campus, [], [campus[0].key], known, 0) === undefined).assertTrue()
      expect(nextPrompt(campus, [campus[0].key], [], known, 0) === undefined).assertTrue()
      expect(nextPrompt(campus, [], [], [], 0)?.key).assertEqual(campus[0].key)
    })

    it('respectsScheduledPushAndPrioritizesNewNoticeRevisionsUntilExpiry', 0, () => {
      const notice = announcements(row(JSON.parse('{"now":20,"notices":[{"id":"aaaaaaaaaaaaaaaaaaaaaaaa",' +
        '"revision":2,"starts":10,"pushes":22,"expires":25}]}')), 100)[0]
      const campus = campusLetters(JSON.parse('[{"pushId":"1"}]'), 'school')[0]
      const both = [campus, notice]
      expect(nextPrompt(both, [], [], [], 2099)?.key).assertEqual(campus.key)
      expect(nextPrompt(both, [], ['system:' + notice.id + ':1'], [], 2100)?.key).assertEqual(notice.key)
      expect(nextPrompt(both, [], [notice.key], [], 2100)?.key).assertEqual(campus.key)
      expect(nextPrompt(both, [notice.key], [], [], 2100)?.key).assertEqual(campus.key)
      expect(nextPrompt(both, [], [], [], 5100)?.key).assertEqual(campus.key)
    })

    it('filtersExpiredAnnouncementsUsingServerClock', 0, () => {
      const data = row(JSON.parse('{"now":20,"notices":[{"id":"aaaaaaaaaaaaaaaaaaaaaaaa","revision":1,"starts":10,"expires":20,"options":[]},' +
        '{"id":"bbbbbbbbbbbbbbbbbbbbbbbb","revision":2,"starts":20,"expires":30,"body":"<p>test</p>","options":[]}]}'))
      const messages = announcements(data, 100)
      expect(messages.length).assertEqual(1)
      expect(messages[0].body).assertEqual('test')
      expect(messages[0].deadline).assertEqual(10100)
    })
  })
}
