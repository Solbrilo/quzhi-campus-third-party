import { CampusBill } from './CampusData'

export function filterBillEntries(entries: CampusBill[], year: number, month: number): CampusBill[] {
  const prefix = year + '-' + (month ? String(month).padStart(2, '0') : '')
  return entries.filter((bill: CampusBill) => bill.period.startsWith(prefix))
}

export function billPeriods(entries: CampusBill[]): string[] {
  return Array.from(new Set<string>(entries.map((bill: CampusBill) => bill.period))).sort().reverse()
}

export function toggleBillGroupCollapsed(collapsedKeys: string[], key: string): string[] {
  const updatedKeys: string[] = []
  let removed = false
  for (let index = 0; index < collapsedKeys.length; index++) {
    const candidate = collapsedKeys[index]
    if (candidate === key) {
      removed = true
      continue
    }
    if (updatedKeys.indexOf(candidate) < 0) {
      updatedKeys.push(candidate)
    }
  }
  if (!removed) {
    updatedKeys.push(key)
  }
  return updatedKeys
}
