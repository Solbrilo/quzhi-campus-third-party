import { describe, expect, it } from '@ohos/hypium'
import { QzxyLoginClient } from '../../../main/ets/common/QzxyLoginClient'

// Exercise the native TextEncoder and CryptoArchitectureKit without sending any requests.
export default function loginEncodingTest() {
  describe('loginEncoding', () => {
    it('encodesUtf8AndPreparesSmsRepeatedlyInTheSameProcess', 0, () => {
      for (let i = 0; i < 16; i++) {
        expect(QzxyLoginClient.encodePassword('abc')).assertEqual('7D28E17F72')
        expect(QzxyLoginClient.encodePassword('沐芳💧')).assertEqual('BCA74CC18F')
        const sms = QzxyLoginClient.smsSecret('13800138000')
        expect(/^[0-9a-f]{32}$/.test(sms)).assertTrue()
        expect(sms.slice(-10)).assertEqual('ded9a847aa')
      }
    })
  })
}
