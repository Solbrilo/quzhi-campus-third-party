import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit'
import { Want } from '@kit.AbilityKit'
import { HotWaterStore } from '../common/HotWaterStore'
import { HotWaterRepository } from '../common/HotWaterRepository'
import { RuntimeDeviceInfoResolver } from '../common/RuntimeDeviceInfoResolver'
import { DashboardSnapshot, HotWaterConfig } from '../common/HotWaterModels'
import { refreshWidgetBalance } from '../common/WidgetSettlement'
import { HotWaterPayload } from '../common/HotWaterPayload'
import { FormState, WaterFeedback } from '../common/WaterFeedback'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'

class BusyPatch {
  busySince: number = Date.now()
}

export default class EntryFormAbility extends FormExtensionAbility {
  private running: boolean = false
  private requestGeneration: number = 0

  onAddForm(want: Want): formBindingData.FormBindingData {
    const state = new FormState()
    state.dimension = Number(want.parameters?.[formInfo.FormParam.DIMENSION_KEY]) || formInfo.FormDimension.Dimension_2_2
    const id = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '')
    if (id && id !== '0') this.execute(id, 'refresh')
    return formBindingData.createFormBindingData(state)
  }

  onUpdateForm(formId: string): void {
    this.execute(formId, 'refresh')
  }

  onFormEvent(formId: string, message: string): void {
    let action = ''
    try {
      const params = JSON.parse(message) as Record<string, Object>
      action = String(params['widgetAction'] ?? '')
    } catch (error) {
      action = message
    }
    if (action === 'open' || action === 'close' || action === 'refresh') this.execute(formId, action)
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY
  }

  private async syncClosedBalance(formId: string, recordId: number, config: HotWaterConfig,
    store: HotWaterStore, repository: HotWaterRepository, current: () => boolean): Promise<void> {
    try {
      const snapshot = await refreshWidgetBalance(recordId, current,
        async () => (await repository.check(config)).snapshot, () => store.loadPendingSettlements())
      if (!snapshot || !current()) return
      const stored = await store.loadConfig()
      if (!current() || !HotWaterConfig.hasSameRuntimeIdentity(stored, config) ||
        stored.loginCode !== config.loginCode || (await store.loadOrderNo()) !== snapshot.orderNo) return
      await WaterFeedback.cards(FormState.from(snapshot), true, store, formId, current)
    } catch (error) {
      if (current() && HotWaterPayload.isCredentialExpiredError(error)) {
        await WaterFeedback.cards(new FormState(), true, undefined, formId, current)
      }
    }
  }

  private async execute(formId: string, action: string): Promise<void> {
    // All sizes control the same device. Do not queue a second tap behind an in-flight command.
    if (this.running) return
    this.running = true
    const generation = ++this.requestGeneration
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    const current = (): boolean => generation === this.requestGeneration &&
      ConfigFlowBridge.isDataClearGenerationCurrent(clear) &&
      mutation === ConfigFlowBridge.getConfigMutationGeneration()
    const store = new HotWaterStore(this.context)
    try {
      const config = RuntimeDeviceInfoResolver.enrichConfig(await store.loadConfig())
      if (!current()) return
      if (!config.isComplete() || await store.isLoginCredentialExpired()) {
        if (current()) await WaterFeedback.cards(new FormState(), true, undefined, formId)
        return
      }
      if (!current()) return
      // Keep the confirmed switch position and balance until the repository returns.
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(new BusyPatch())).catch(() => {})
      if (!current()) return
      const repository = new HotWaterRepository(store)
      const result = action === 'refresh' ? await repository.check(config) :
        action === 'open' ? await repository.open(config) : await repository.close(config)
      if (!current()) return
      if (action !== 'refresh' || result.automaticClose) WaterFeedback.publish(store, result)
      const closed = (action === 'close' || result.automaticClose) && result.historyId > 0 &&
        !result.snapshot.hasCachedOrder
      const state = closed && result.snapshot.balanceLabel === '--' ? FormState.settling() :
        FormState.from(result.snapshot)
      await WaterFeedback.cards(state, true, store, formId, current)
      if (closed && current()) {
        // Let another tap supersede this read-only follow-up without blocking the card.
        this.syncClosedBalance(formId, result.historyId, config, store, repository, current)
      }
    } catch (error) {
      if (!current()) return
      if (HotWaterPayload.isCredentialExpiredError(error)) {
        await WaterFeedback.cards(new FormState(), true, undefined, formId)
        return
      }
      // A timeout may follow an accepted command. Keep a pending close accessible, never replay the tap.
      const snapshot = new DashboardSnapshot()
      snapshot.hasCachedOrder = !!(await store.loadOrderNo().catch(() => ''))
      snapshot.isDeviceOnline = false
      const state = FormState.from(snapshot)
      if (action !== 'refresh') state.statusText = '待确认'
      if (current()) await WaterFeedback.cards(state, true, store, formId)
    } finally {
      this.running = false
    }
  }
}
