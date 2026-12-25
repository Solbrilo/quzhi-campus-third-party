import http from '@ohos.net.http'
import { buffer } from '@kit.ArkTS'

export class FeedbackCategory {
  static readonly BUG: string = 'bug'
  static readonly SUGGESTION: string = 'suggestion'
  static readonly EXPERIENCE: string = 'experience'
  static readonly OTHER: string = 'other'
}

export enum FeedbackSubmitState {
  SUCCESS = 0,
  RATE_LIMITED = 1,
  REJECTED = 2,
  FAILED = 3
}

export class FeedbackSubmitResult {
  state: FeedbackSubmitState = FeedbackSubmitState.FAILED
  message: string = ''
  feedbackId: string = ''
  retryAfterSeconds: number = -1
}

class FeedbackPayload {
  diagnostics?: string
  schemaVersion: number = 1
  platform: string = 'harmonyos'
  appVersion: string = ''
  category: string = ''
  email: string = ''
  message: string = ''
}

export class FeedbackClient {
  private activeClient?: http.HttpRequest

  cancelActiveRequest(): void {
    if (this.activeClient) {
      this.activeClient.destroy()
      this.activeClient = undefined
    }
  }

  async submit(appVersion: string, category: string, email: string,
    message: string, diagnostics?: string): Promise<FeedbackSubmitResult> {
    const normalizedEmail = email.trim()
    const normalizedMessage = message.trim()
    const emailValidationMessage = FeedbackClient.emailValidationError(normalizedEmail)
    if (emailValidationMessage.length > 0) {
      const rejected = new FeedbackSubmitResult()
      rejected.state = FeedbackSubmitState.REJECTED
      rejected.message = emailValidationMessage
      return rejected
    }
    const validationMessage = FeedbackClient.validationError(normalizedMessage)
    if (validationMessage.length > 0) {
      const rejected = new FeedbackSubmitResult()
      rejected.state = FeedbackSubmitState.REJECTED
      rejected.message = validationMessage
      return rejected
    }

    const body = FeedbackClient.buildPayload(appVersion, category, normalizedEmail, normalizedMessage, diagnostics)
    if (buffer.from(body, 'utf-8').length > 8192) {
      const rejected = new FeedbackSubmitResult()
      rejected.state = FeedbackSubmitState.REJECTED
      rejected.message = '反馈总大小超过 8 KB，请缩短正文后重试。'
      return rejected
    }

    const client = http.createHttp()
    this.cancelActiveRequest()
    this.activeClient = client
    try {
      const response = await client.request(FEEDBACK_ENDPOINT, {
        method: http.RequestMethod.POST,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: 10000,
        header: {
          Accept: 'application/json',
          'Content-Type': 'application/json; charset=utf-8'
        },
        extraData: body
      })
      return FeedbackClient.mapResponse(
        response.responseCode,
        String(response.result),
        response.responseCode === 429 ? FeedbackClient.readRetryAfter(response.header) : ''
      )
    } catch (error) {
      const failed = new FeedbackSubmitResult()
      failed.state = FeedbackSubmitState.FAILED
      failed.message = '提交失败，请检查网络后手动重试。反馈内容已保留。'
      return failed
    } finally {
      if (this.activeClient === client) {
        client.destroy()
        this.activeClient = undefined
      }
    }
  }

  static countUnicodeCharacters(value: string): number {
    let count = 0
    let index = 0
    while (index < value.length) {
      const current = value.charCodeAt(index)
      if (current >= 0xD800 && current <= 0xDBFF && index + 1 < value.length) {
        const next = value.charCodeAt(index + 1)
        if (next >= 0xDC00 && next <= 0xDFFF) {
          index += 2
          count++
          continue
        }
      }
      index++
      count++
    }
    return count
  }

  static validationError(message: string): string {
    const length = FeedbackClient.countUnicodeCharacters(message)
    if (length < 2) {
      return '请至少填写 2 个字。'
    }
    if (length > 2000) {
      return '反馈内容不能超过 2000 个字。'
    }
    return ''
  }

  static emailValidationError(email: string): string {
    const normalized = email.trim()
    if (normalized.length === 0) {
      return '请填写联系邮箱。'
    }
    if (normalized.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalized)) {
      return '请输入有效的联系邮箱。'
    }
    return ''
  }

  static buildPayload(appVersion: string, category: string, email: string,
    message: string, diagnostics?: string): string {
    const payload = new FeedbackPayload()
    payload.appVersion = appVersion
    payload.category = category
    payload.email = email.trim()
    payload.message = message
    if (diagnostics) payload.diagnostics = diagnostics
    return JSON.stringify(payload)
  }

  static mapResponse(statusCode: number, responseBody: string, retryAfter: string,
    nowMillis: number = Date.now()): FeedbackSubmitResult {
    const result = new FeedbackSubmitResult()
    if (statusCode === 201) {
      try {
        const response = JSON.parse(responseBody) as Record<string, Object>
        const id = response['feedbackId']
        const feedbackId = typeof id === 'string' ? id.trim() : ''
        if (response['ok'] !== false && feedbackId.length > 0) {
          result.state = FeedbackSubmitState.SUCCESS
          result.feedbackId = feedbackId
          result.message = '提交成功。'
          return result
        }
      } catch (error) {
      }
      result.message = '服务器未返回有效反馈编号，反馈内容已保留。'
      return result
    }
    if (statusCode === 429) {
      result.state = FeedbackSubmitState.RATE_LIMITED
      result.retryAfterSeconds = FeedbackClient.parseRetryAfter(retryAfter, nowMillis)
      result.message = '提交过于频繁。'
      return result
    }
    if (statusCode === 422) {
      try {
        const body = JSON.parse(responseBody) as Record<string, Object>
        const reason = body['error'] as Record<string, Object>
        if (reason?.['code'] === 'invalid_diagnostics') {
          result.message = '诊断日志格式不受支持，请更新应用或关闭附带日志后重试。'
          return result
        }
      } catch (error) {
        // Keep the local validation message. Never render an arbitrary server response.
      }
    }
    switch (statusCode) {
      case 400:
      case 413:
      case 415:
      case 422:
        result.message = '反馈内容未通过校验，请检查后手动重试。'
        break
      case 403:
        result.message = '当前请求无法提交，请稍后手动重试。'
        break
      case 500:
      case 503:
        result.message = '反馈服务暂时不可用，内容已保留，请稍后手动重试。'
        break
      default:
        result.message = `提交失败（HTTP ${statusCode}），内容已保留，请稍后手动重试。`
    }
    return result
  }

  static parseRetryAfter(value: string, nowMillis: number = Date.now()): number {
    const normalized = value.trim()
    if (normalized.length === 0) {
      return -1
    }
    if (/^\d+$/.test(normalized)) {
      return Math.max(0, Number(normalized))
    }
    const retryAt = Date.parse(normalized)
    if (Number.isNaN(retryAt)) {
      return -1
    }
    return Math.ceil(Math.max(0, retryAt - nowMillis) / 1000)
  }

  private static readRetryAfter(headers: Object): string {
    const values = headers as Record<string, Object>
    const keys = Object.keys(values)
    for (let index = 0; index < keys.length; index++) {
      if (keys[index].toLowerCase() === 'retry-after') {
        return String(values[keys[index]] ?? '')
      }
    }
    return ''
  }
}

const FEEDBACK_ENDPOINT: string = 'https://nebularive.top/api/hotwater-feedback.php'
