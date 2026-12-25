import http from '@ohos.net.http'
import { bundleManager, common } from '@kit.AbilityKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { buffer } from '@kit.ArkTS'
import { ConfigFlowBridge } from './ConfigFlowBridge'
import { HotWaterStore } from './HotWaterStore'

const COLLECTOR = 'https://nebularive.top/api/hotwater-activity'

export function activityDay(now: number): string {
  return new Date(now + 8 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

// Keep independent random tokens for the current day and month, never an account or device ID.
export class ActivityPeriod {
  period: string = ''
  token: string = ''
  acknowledged: string = ''
  installed: number = 0

  static restore(raw: string, period: string, installed: number, random: () => string): ActivityPeriod {
    const state = new ActivityPeriod()
    state.period = period
    state.installed = installed
    if (raw) {
      try {
        const previous = JSON.parse(raw) as ActivityPeriod
        if (previous.period === period && previous.installed === installed &&
          typeof previous.token === 'string' && /^[a-f0-9]{64}$/.test(previous.token)) {
          state.token = previous.token
          state.acknowledged = previous.acknowledged
          return state
        }
      } catch (error) {
        // Discard unreadable local state.
      }
    }
    state.token = random()
    return state
  }

  payload(version: string): string {
    if (this.period.length === 7) {
      return JSON.stringify({ month: this.period, token: this.token, version: version })
    }
    return JSON.stringify({ day: this.period, token: this.token, version: version })
  }
}

export class AnonymousActivity {
  private static running: boolean = false
  private static client?: http.HttpRequest

  static cancel(): void {
    const request = AnonymousActivity.client
    AnonymousActivity.client = undefined
    request?.destroy()
  }

  static async recordOpen(context: common.Context): Promise<void> {
    if (AnonymousActivity.running) return
    const generation = ConfigFlowBridge.getDataClearGeneration()
    const current = (): boolean => ConfigFlowBridge.isDataClearGenerationCurrent(generation)
    AnonymousActivity.running = true
    try {
      const info = await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      if (!current() || !/^\d{1,4}\.\d{1,4}\.\d{1,4}$/.test(info.versionName)) return
      const store = new HotWaterStore(context)
      const day = activityDay(Date.now())
      for (const period of [day, day.slice(0, 7)]) {
        if (!current()) return
        const monthly = period.length === 7
        const key = monthly ? 'activityMonth' : 'activityDay'
        const raw = await store.option(key)
        if (!current()) return
        const state = ActivityPeriod.restore(raw, period, info.installTime, (): string =>
          buffer.from(cryptoFramework.createRandom().generateRandomSync(32).data).toString('hex'))
        if (state.acknowledged === info.versionName) continue
        // Persist before sending so a lost response can be retried with the exact same token.
        if (JSON.stringify(state) !== raw) await store.setOption(key, JSON.stringify(state), current)
        if (!current()) return
        const ok = await AnonymousActivity.post(monthly, state.payload(info.versionName))
        if (ok && current()) {
          state.acknowledged = info.versionName
          await store.setOption(key, JSON.stringify(state), current)
        }
      }
    } catch (error) {
      // Retry on the next foreground or network recovery. Never block water controls.
    } finally {
      AnonymousActivity.running = false
    }
  }

  private static async post(monthly: boolean, body: string): Promise<boolean> {
    const client = http.createHttp()
    AnonymousActivity.client = client
    try {
      const result = await client.request(monthly ? COLLECTOR + '/monthly' : COLLECTOR, {
        method: http.RequestMethod.POST, extraData: body, usingCache: false, maxRedirects: 0,
        connectTimeout: 5000, readTimeout: 10000, maxLimit: 4096,
        header: { 'Content-Type': 'application/json', 'User-Agent': 'HotWater-AnonymousActivity/1' },
        expectDataType: http.HttpDataType.STRING
      })
      return result.responseCode === 200 && (JSON.parse(String(result.result)) as Record<string, Object>)['ok'] === true
    } finally {
      if (AnonymousActivity.client === client) AnonymousActivity.cancel()
    }
  }
}
