import { RecentDiagnostics } from './RecentDiagnostics'
import { http } from '@kit.NetworkKit'
import { HotWaterConfig } from './HotWaterModels'
import { HotWaterPayload } from './HotWaterPayload'
import { ConfigFlowBridge } from './ConfigFlowBridge'
import { HotWaterStore } from './HotWaterStore'
import { QzxyLoginClient } from './QzxyLoginClient'
import { JsonRow, field, row, parseBills, CampusBill, uniqueBills, normalizeAmount, orderInfo } from './CampusData'

const API = 'https://v3-api.china-qzxy.cn'
const NOTICES = 'https://nebularive.top/api/hotwater-notices'
type Fields = Record<string, string>

export class CampusError extends Error {}

export function readable(error: Object): string {
  return error instanceof CampusError ? error.message : '连接失败或数据不完整，请稍后重试'
}

// Only display fixed descriptions and short numeric codes, never raw server messages.
export function bathErrorMessage(payload: JsonRow): string {
  const reason = field(payload, 'errorMessage') || field(payload, 'message') || field(payload, 'msg')
  const code = field(payload, 'errorCode')
  const suffix = /^-?\d{1,5}$/.test(code) && code !== '0' ? '（错误码 ' + code + '）' : ''
  if (/未开放|未开通|未启用|暂无浴室|没有浴室/.test(reason)) return '学校暂未开放浴室查询'
  if (/参数|必填/.test(reason)) return '浴室查询参数未通过校验' + suffix
  if (/版本|升级/.test(reason)) return '浴室服务要求更新客户端' + suffix
  return '暂时无法查询浴室设备，请稍后刷新' + suffix
}

async function request(url: string, body: string, project: string, json: boolean): Promise<JsonRow> {
  const headers: Fields = { 'Accept': 'application/json' }
  if (body) headers['Content-Type'] = json ? 'application/json' : 'application/x-www-form-urlencoded;charset=UTF-8'
  if (project) {
    headers['Config-Project'] = project
    headers['Config-Keys'] = 'module_list,advertise_type,question_list,service_phone_list,banner_list_app,activity_list_app,aliCard_popup_config'
  }
  const client = http.createHttp()
  try {
    const response = await RecentDiagnostics.trackHttp(client.request(url, {
      method: body ? http.RequestMethod.POST : http.RequestMethod.GET,
      extraData: body || undefined, header: headers, usingCache: false, maxRedirects: 0,
      connectTimeout: 10000, readTimeout: 15000, maxLimit: 2000000, expectDataType: http.HttpDataType.STRING
    }))
    const raw = String(response.result)
    if (!json && HotWaterPayload.isCredentialExpiredResponse(raw, response.responseCode)) {
      throw new CampusError('凭证已过期，请重新登录')
    }
    if (response.responseCode < 200 || response.responseCode >= 300) throw new CampusError('服务暂不可用，请稍后再试')
    const payload = row(JSON.parse(raw) as Object)
    const bathQuery = url.startsWith(API + '/device/bath/') || url.startsWith(API + '/device/reservation/bath/')
    const success = payload['success'] === true || (bathQuery && payload['success'] === 'true')
    if (!json && (!success || Number(payload['errorCode'] ?? 0) !== 0)) {
      if (bathQuery) throw new CampusError(bathErrorMessage(payload))
      if (Number(payload['errorCode']) === 79) throw new CampusError('今日换码次数已用完，请明天再来')
      throw new CampusError('请求未获确认，请检查信息后刷新')
    }
    return payload
  } finally {
    client.destroy()
  }
}

export class CampusSession {
  config: HotWaterConfig = new HotWaterConfig()
  private mutation: number = ConfigFlowBridge.getConfigMutationGeneration()
  private clear: number = ConfigFlowBridge.getDataClearGeneration()
  private alive: boolean = true

  async load(store: HotWaterStore): Promise<void> {
    this.config = await store.loadConfig()
    this.check()
  }

  cancel(): void {
    this.alive = false
  }

  current(): boolean {
    return this.alive && this.mutation === ConfigFlowBridge.getConfigMutationGeneration() &&
      ConfigFlowBridge.isDataClearGenerationCurrent(this.clear)
  }

  check(): void {
    if (!this.current()) throw new CampusError('账号已更新，请重新打开')
  }

  async notices(body: string = ''): Promise<JsonRow> {
    this.check()
    const result = await request(NOTICES + (body ? '/response' : ''), body, '', true)
    this.check()
    return result
  }

  async data(path: string, extra: Fields = {}, post: boolean = false): Promise<Object> {
    this.check()
    const c = this.config
    if (!c.hasAccount()) throw new CampusError('请先登录趣智校园')
    const values: Fields = {
      'projectId': String(c.projectId), 'userId': String(c.userId), 'accountId': String(c.accountId),
      'loginCode': c.loginCode, 'phoneSystem': 'harmonyos'
    }
    if (path === '/device/bath/list/area' || path === '/device/reservation/bath/rank') {
      values['phoneSystem'] = c.phoneSystem || 'harmonyos'
    }
    if (!path.startsWith('/user/') && path !== '/account/wallet/money') values['telephone'] = c.telephone
    const simple = path === '/project/push/list' || path === '/device/info/mac'
    if (!simple) values['telPhone'] = c.telephone
    if (path !== '/project/push/list') values['version'] = '6.5.28'
    Object.keys(extra).forEach((k: string) => values[k] = extra[k])
    const encoded = Object.keys(values).map((k: string) => k + '=' + encodeURIComponent(values[k])).join('&')
    const project = path.startsWith('/settlement/') || path.startsWith('/order/') ||
      path === '/project/push/list' || path === '/account/wallet/money' ? '' : String(c.projectId)
    const response = await request(API + path + (post ? '' : '?' + encoded), post ? encoded : '', project, false)
    this.check()
    return response['data']
  }

  async recharge(amount: string): Promise<string> {
    const c = this.config
    if (!amount || normalizeAmount(amount) !== amount) throw new CampusError('请选择有效的套餐')
    const signature = QzxyLoginClient.md5Hex('loginCode' + c.loginCode + 'payWay2rechargeMoney' +
      amount + 'telPhone' + c.telephone + 'sign-kailu=')
    return orderInfo(await this.data('/settlement/alipay/recharge/balance',
      { 'rechargeMoney': amount, 'payWay': '2', 'signature': signature }, true))
  }

  async bills(year: number, month: number): Promise<BillResult> {
    const result = new BillResult()
    const end = month || (year === new Date().getFullYear() ? new Date().getMonth() + 1 : 12)
    for (let n = end; n >= (month || 1); n--) {
      this.check()
      const key = year + '-' + String(n).padStart(2, '0')
      try {
        const data = await this.data('/order/query/account/bill/list', { 'month': key, 'billRequestType': '2' })
        result.list = result.list.concat(parseBills(data, key))
      } catch (error) {
        if (!this.config.hasAccount() || HotWaterPayload.isCredentialExpiredError(error)) throw error as Error
        result.missing.push(n)
      }
    }
    result.list = uniqueBills(result.list)
    return result
  }
}

export class BillResult {
  list: CampusBill[] = []
  missing: number[] = []
}
