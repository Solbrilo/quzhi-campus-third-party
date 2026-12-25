import { POST_CLOSE_DELAYS } from './CloseBalance'
import { DashboardSnapshot, PendingSettlement } from './HotWaterModels'
import { HotWaterPayload } from './HotWaterPayload'

function pause(ms: number): Promise<void> {
  return new Promise<void>((resolve) => { setTimeout(() => resolve(), ms) })
}

// Only query status and settlement. This task never issues a device command or holds the workflow lock while waiting.
export async function refreshWidgetBalance(recordId: number, current: () => boolean,
  check: () => Promise<DashboardSnapshot>, pending: () => Promise<PendingSettlement[]>,
  wait: (ms: number) => Promise<void> = pause): Promise<DashboardSnapshot | null> {
  if (recordId <= 0) return null
  for (const delay of POST_CLOSE_DELAYS) {
    if (!current()) return null
    await wait(delay)
    if (!current()) return null
    try {
      const snapshot = await check()
      if (!current()) return null
      if (snapshot.hasCachedOrder) return snapshot
      if (snapshot.balanceLabel === '--') continue
      const records = await pending()
      if (!current()) return null
      if (!records.some((item: PendingSettlement) => item.recordId === recordId)) return snapshot
    } catch (error) {
      if (HotWaterPayload.isCredentialExpiredError(error)) throw error as Error
      // A temporary query failure leaves the close result and the persisted background job intact.
    }
  }
  return null
}
