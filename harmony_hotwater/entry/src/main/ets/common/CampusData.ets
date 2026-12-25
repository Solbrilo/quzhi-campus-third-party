export type JsonRow = Record<string, Object>

export function row(value: Object): JsonRow {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('服务器数据格式异常')
  return value as JsonRow
}

export function rows(value: Object): JsonRow[] {
  if (value === null) return []
  if (!Array.isArray(value)) throw new Error('未获取到完整列表')
  return (value as Object[]).map((item: Object) => row(item))
}

export function field(obj: JsonRow, key: string): string {
  const value = obj[key]
  return typeof value === 'number' || typeof value === 'string' ? String(value).trim() : ''
}

export const DEFAULT_WATER_PRICE: number = 0.027

// Yuan per liter. Zero signals invalid input and is never stored as a price.
export function parseWaterPrice(input: string): number {
  const text = input.trim()
  if (!/^(?:[0-9]{1,6}(?:[.][0-9]{1,6})?|[.][0-9]{1,6})$/.test(text)) return 0
  return Number(text)
}

// Round once after summing the original milli-yuan amounts. Use integer price units
// so a half-milliliter rounds up consistently with Android.
export function estimatedWater(milliYuan: number, price: number = DEFAULT_WATER_PRICE): string {
  const microYuanPerLiter = Math.round(price * 1000000)
  if (!Number.isSafeInteger(milliYuan) || milliYuan < 0 ||
    !Number.isSafeInteger(microYuanPerLiter) || microYuanPerLiter <= 0) return '待同步'
  const milliLiters = Math.round(milliYuan * 1000000 / microYuanPerLiter)
  if (!Number.isSafeInteger(milliLiters)) return '待同步'
  return '约 ' + milliLiters / 1000 + ' L'
}

export class CampusBill {
  period: string = ''
  id: string = ''
  order: string = ''
  date: string = ''
  title: string = ''
  milliYuan: number = -1
}

export function parseBills(value: Object, month: string): CampusBill[] {
  let data = value
  if (data !== null && !Array.isArray(data)) data = row(data)['list'] ?? row(data)['records']
  return rows(data).map((item: JsonRow, index: number) => {
    const dto = item['consumeBillDTO'] ? row(item['consumeBillDTO']) : item
    const bill = new CampusBill()
    bill.date = field(dto, 'consumeDate') || month
    const period = bill.date.match(/^(\d{4})[-/年](\d{1,2})(?:[-/月\s]|$)/) ||
      bill.date.match(/^(\d{4})(\d{2})(?:\d{2}(?:\d{6})?)?$/)
    bill.period = period && Number(period[2]) >= 1 && Number(period[2]) <= 12 ?
      period[1] + '-' + period[2].padStart(2, '0') : month
    bill.title = field(dto, 'description') || '热水消费'
    bill.order = field(dto, 'orderNo') || field(item, 'orderNo')
    bill.id = (bill.order || field(dto, 'orderId') || month + '|' + index) + '|' + bill.date
    const amount = field(dto, 'consumeMoney')
    const milli = Math.round(Number(amount) * 1000)
    if (/^\d+(?:\.\d{1,3}0*)?$/.test(amount) && Number.isSafeInteger(milli)) bill.milliYuan = milli
    return bill
  })
}

export function uniqueBills(input: CampusBill[]): CampusBill[] {
  const seen = new Set<string>()
  return input.filter((item: CampusBill) => {
    if (seen.has(item.id)) return false
    seen.add(item.id)
    return true
  }).sort((a: CampusBill, b: CampusBill) => b.date.replace(/\D/g, '').localeCompare(a.date.replace(/\D/g, '')))
}

export function billTotal(list: CampusBill[], water: boolean, price: number = DEFAULT_WATER_PRICE): string {
  let sum = 0
  let known = 0
  list.forEach((bill: CampusBill) => {
    const n = bill.milliYuan
    if (n >= 0) {
      sum += n
      known++
    }
  })
  if (!known || !Number.isSafeInteger(sum)) return '待同步'
  const value = water ? estimatedWater(sum, price) : '¥ ' + (sum / 1000).toFixed(sum % 10 ? 3 : 2)
  return value + (known < list.length ? '（部分）' : '')
}

export class BathDevice {
  name: string = ''
  number: number = -1
  state: number = -1
  queue: number = 0
  floor: number = 0
}

export function parseBath(data: JsonRow): BathDevice[] {
  const floors = new Set<number>()
  const devices = rows(data['deviceList'] ?? []).map((item: JsonRow) => {
    const device = new BathDevice()
    device.name = field(item, 'deviceName') || field(item, 'deviceId')
    device.state = Number(field(item, 'isUse') || '-1')
    device.queue = Number(field(item, 'rankCount') || '0')
    const digits = device.name.match(/\d+/)
    if (digits) {
      const n = Number(digits[0])
      device.number = n
      device.floor = Math.max(1, Math.floor(n / 100))
      if (n < 100 || (n % 100 >= 1 && n % 100 <= 9)) floors.add(device.floor)
    }
    return device
  }).filter((d: BathDevice) => !!d.name).sort((a: BathDevice, b: BathDevice) => a.number - b.number)
  devices.forEach((d: BathDevice) => {
    if (!floors.has(d.floor)) d.floor = 0
  })
  return devices
}

export function validCode(data: JsonRow, candidate: boolean): string {
  const code = field(data, 'useCode')
  if ((candidate || code) && !/^\d{8}$/.test(code)) throw new Error('使用码格式异常，请刷新')
  return code
}

export function normalizeAmount(raw: string): string {
  return /^\d{1,7}(\.\d{1,2})?$/.test(raw) && Number(raw) >= 0.01 && Number(raw) <= 10000 ? String(Number(raw)) : ''
}

export class PackageOption {
  id: string = ''
  amount: string = ''
  bonus: string = ''
}

export function parsePackages(data: Object): PackageOption[] {
  const seen = new Set<string>()
  const result: PackageOption[] = []
  rows(data).forEach((item: JsonRow) => {
    const p = new PackageOption()
    p.id = field(item, 'typeId')
    p.amount = normalizeAmount(field(item, 'amount'))
    p.bonus = normalizeAmount(field(item, 'givenMoney'))
    if (/^\d+$/.test(p.id) && p.amount && !seen.has(p.id)) {
      result.push(p)
      seen.add(p.id)
    }
  })
  return result
}

export function orderInfo(data: Object): string {
  const info = typeof data === 'string' ? data : row(data)['orderInfo']
  if (typeof info !== 'string' || /^\s*https?:/i.test(info) || !/(^|&)sign=[^&]+/.test(info)) {
    throw new Error('未收到有效支付宝订单，请先核对账单')
  }
  return info
}
