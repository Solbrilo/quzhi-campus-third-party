import { RecentDiagnostics, DiagnosticEvent } from '../main/ets/common/RecentDiagnostics'
import { describe, it, expect } from '@ohos/hypium'
import {
  FeedbackCategory,
  FeedbackClient,
  FeedbackSubmitState
} from '../main/ets/common/FeedbackClient'

export default function feedbackClientTest() {
  describe('feedbackClient', () => {
    it('serializesOnlyContractFields', 0, () => {
      const json = FeedbackClient.buildPayload(
        '1.4.1',
        FeedbackCategory.BUG,
        'user@example.com',
        '余额没有刷新'
      )
      const payload = JSON.parse(json) as Record<string, Object>
      const keys = Object.keys(payload).sort().join(',')
      expect(keys).assertEqual('appVersion,category,email,message,platform,schemaVersion')
      expect(String(payload['platform'])).assertEqual('harmonyos')
      expect(String(payload['category'])).assertEqual('bug')
      expect(String(payload['email'])).assertEqual('user@example.com')
    })

    it('attachesOnlyRecentFixedCodesWhenRequested', 0, () => {
      RecentDiagnostics.clear()
      RecentDiagnostics.record(DiagnosticEvent.START, 0)
      RecentDiagnostics.record(DiagnosticEvent.REFRESH, 900000)
      const snapshot = RecentDiagnostics.snapshot(26, 902000)
      expect(snapshot).assertEqual('API 26\n-2s REFRESH')
      const json = FeedbackClient.buildPayload('2.3.1', FeedbackCategory.BUG, 'user@example.com', '测试', snapshot)
      expect(String((JSON.parse(json) as Record<string, Object>)['diagnostics'])).assertEqual(snapshot)
      for (let i = 0; i < 41; i++) RecentDiagnostics.record(DiagnosticEvent.SCAN, 902000 + i)
      expect(RecentDiagnostics.snapshot(26, 903000).split('\n').length).assertEqual(41)
      RecentDiagnostics.clear()
      expect(RecentDiagnostics.snapshot(26, 903000)).assertEqual('API 26')
    })

    it('formatsFixedOutcomesAndSeparatesLogValidationFromMessageErrors', 0, () => {
      RecentDiagnostics.clear()
      RecentDiagnostics.record(DiagnosticEvent.OPEN, 0)
      RecentDiagnostics.record(DiagnosticEvent.SUCCESS, 4000)
      RecentDiagnostics.record(DiagnosticEvent.CLOSE, 890000)
      RecentDiagnostics.record(DiagnosticEvent.PENDING, 891000)
      RecentDiagnostics.record(DiagnosticEvent.HTTP_ERROR, 892000)
      RecentDiagnostics.record(DiagnosticEvent.NETWORK_ERROR, 893000)
      RecentDiagnostics.record(DiagnosticEvent.SETTLED, 900000)
      expect(RecentDiagnostics.snapshot(26, 900000)).assertEqual(
        'API 26\n-900s OPEN\n-896s SUCCESS\n-10s CLOSE\n-9s PENDING\n-8s HTTP_ERROR\n-7s NETWORK_ERROR\n-0s SETTLED')
      RecentDiagnostics.clear()
      const rejected = FeedbackClient.mapResponse(422, '{"error":{"code":"invalid_diagnostics"}}', '')
      expect(rejected.message.includes('诊断日志')).assertTrue()
    })

    it('countsUnicodeCodePoints', 0, () => {
      expect(FeedbackClient.countUnicodeCharacters('😀好')).assertEqual(2)
      expect(FeedbackClient.validationError('😀')).assertEqual('请至少填写 2 个字。')
      expect(FeedbackClient.validationError('😀好')).assertEqual('')
    })

    it('requiresAValidContactEmail', 0, () => {
      expect(FeedbackClient.emailValidationError('')).assertEqual('请填写联系邮箱。')
      expect(FeedbackClient.emailValidationError('not-an-email')).assertEqual('请输入有效的联系邮箱。')
      expect(FeedbackClient.emailValidationError('user@example.com')).assertEqual('')
    })

    it('returnsFeedbackIdOnCreated', 0, () => {
      const result = FeedbackClient.mapResponse(
        201,
        '{"ok":true,"feedbackId":"fb_test_123"}',
        ''
      )
      expect(result.state).assertEqual(FeedbackSubmitState.SUCCESS)
      expect(result.feedbackId).assertEqual('fb_test_123')
    })

    it('onlyConfirmsCreatedFeedbackWithAValidReceipt', 0, () => {
      const id = 'fb_20261223_1234567890abcdef'
      const created = FeedbackClient.mapResponse(201, JSON.stringify({ ok: true, feedbackId: id }), '')
      expect(created.state).assertEqual(FeedbackSubmitState.SUCCESS)
      expect(created.feedbackId).assertEqual(id)
      for (const body of ['{"ok":true}', '{"feedbackId":"  "}', '{"feedbackId":{}}',
        '{"ok":false,"feedbackId":"invalid"}', 'invalid']) {
        const result = FeedbackClient.mapResponse(201, body, '')
        expect(result.state).assertEqual(FeedbackSubmitState.FAILED)
        expect(result.feedbackId).assertEqual('')
      }
      expect(FeedbackClient.mapResponse(422, '{"feedbackId":"invalid"}', '').feedbackId).assertEqual('')
    })

    it('parsesRetryAfter', 0, () => {
      expect(FeedbackClient.parseRetryAfter('75', 0)).assertEqual(75)
      const now = Date.parse('Fri, 15 Jan 2027 08:00:30 GMT')
      expect(FeedbackClient.parseRetryAfter('Fri, 15 Jan 2027 08:01:00 GMT', now)).assertEqual(30)
    })
  })
}
