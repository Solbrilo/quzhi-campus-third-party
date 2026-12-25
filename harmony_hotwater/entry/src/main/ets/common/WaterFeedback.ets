import { notificationManager } from '@kit.NotificationKit'
import { formProvider, formBindingData } from '@kit.FormKit'
import { common } from '@kit.AbilityKit'
import { DashboardSnapshot, OperationResult } from './HotWaterModels'
import { HotWaterStore } from './HotWaterStore'
import { ConfigFlowBridge } from './ConfigFlowBridge'

export class FormState {
  statusText: string = '待配置'
  statusTone: string = 'idle'
  balance?: string = '--'
  alias: string = ''
  updated: string = ''
  opened: boolean = false
  startedAt: number = 0
  busySince: number = 0
  dimension?: number

  static settling(): FormState {
    const state = new FormState()
    state.statusText = '结算中'
    state.statusTone = 'settling'
    // FormKit merges partial updates. Leave the displayed balance untouched until the wallet catches up.
    state.balance = undefined
    return state
  }

  static from(snapshot: DashboardSnapshot, now: Date = new Date()): FormState {
    const state = new FormState()
    state.balance = snapshot.balanceLabel
    state.opened = snapshot.hasCachedOrder
    state.updated = now.getHours().toString().padStart(2, '0') + ':' + now.getMinutes().toString().padStart(2, '0')
    if (snapshot.isDeviceOnline === false) {
      state.statusText = state.opened ? '待确认' : '离线'
      state.statusTone = 'error'
    } else if (state.opened) {
      state.statusText = '正在使用'
      state.statusTone = 'active'
    } else if (snapshot.isDeviceBusyByOther) {
      state.statusText = '设备占用'
      state.statusTone = 'occupied'
    } else if (snapshot.isDeviceOnline === true || snapshot.remoteNoActiveOrderConfirmed) {
      state.statusText = '设备空闲'
      state.statusTone = 'ready'
    } else {
      state.statusText = '待确认'
      state.statusTone = 'unknown'
    }
    return state
  }

  static favorite(raw: string, code: string): string {
    if (!code) return ''
    try {
      const items = JSON.parse(raw) as Record<string, string>[]
      const item = items.find((entry: Record<string, string>) => entry['code'] === code)
      if (item && typeof item['label'] === 'string') return item['label'].trim()
    } catch (error) {
      // Bad favorite data must not hide the balance or the close action.
    }
    return ''
  }
}

export class WaterFeedback {
  private static last: string = ''
  private static sequence: number = 0

  static async cards(state: FormState, force: boolean = false, store?: HotWaterStore,
    requestedId: string = '', valid: () => boolean = () => true): Promise<void> {
    if (!valid()) return
    const ticket = ++WaterFeedback.sequence
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    const current = (): boolean => valid() && ticket === WaterFeedback.sequence &&
      ConfigFlowBridge.isDataClearGenerationCurrent(clear) && mutation === ConfigFlowBridge.getConfigMutationGeneration()
    try {
      const ids = new Map<string, number>()
      // A newly added card may not yet appear in the list of running forms.
      if (requestedId) ids.set(requestedId, 0)
      try {
        const forms = await formProvider.getPublishedRunningFormInfos()
        for (const form of forms) ids.set(form.formId, form.dimension)
      } catch (error) {
        WaterFeedback.last = ''
      }
      if (!current() || !ids.size) return
      if (store && state.statusTone !== 'idle') {
        const config = await store.loadConfig()
        if (!config.isComplete()) {
          state = new FormState()
        } else {
          const key = 'favorites_' + config.projectId + '_' + config.userId + '_' + config.accountId
          state.alias = FormState.favorite(await store.option(key, '[]'), config.snCode)
          if (state.statusTone === 'active') {
            state.startedAt = (await store.loadUsageSession())?.startedAtMillis ?? 0
          }
        }
      }
      const key = JSON.stringify(state)
      if (!current() || (!force && WaterFeedback.last === key)) return
      let complete = true
      for (const id of Array.from(ids.keys())) {
        if (!current()) return
        state.dimension = ids.get(id) || undefined
        try {
          await formProvider.updateForm(id, formBindingData.createFormBindingData(state))
        } catch (error) {
          complete = false
        }
      }
      if (current()) WaterFeedback.last = complete ? key : ''
    } catch (error) {
      WaterFeedback.last = ''
    }
  }

  static async enable(ctx: common.UIAbilityContext): Promise<boolean> {
    try {
      if (!await notificationManager.isNotificationEnabled()) {
        await notificationManager.requestEnableNotification(ctx)
      }
      return await notificationManager.isNotificationEnabled()
    } catch (error) {
      return false
    }
  }

  static async cancel(): Promise<void> {
    try {
      await notificationManager.cancel(701)
    } catch (error) {}
  }

  static async publish(store: HotWaterStore, result: OperationResult): Promise<void> {
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    try {
      if (await store.option('notify') !== '1' || !await notificationManager.isNotificationEnabled()) return
      if (!ConfigFlowBridge.isDataClearGenerationCurrent(clear) ||
        mutation !== ConfigFlowBridge.getConfigMutationGeneration()) return
      await notificationManager.publish({
        id: 701,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: '沐芳 · ' + result.title, text: result.summary.split('\n')[0] }
        }
      })
    } catch (error) {
      // System notification choices do not affect the outcome of a water command.
    }
  }
}
