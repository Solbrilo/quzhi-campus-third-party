import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit'
import { HotWaterRepository } from '../common/HotWaterRepository'
import { HotWaterStore } from '../common/HotWaterStore'
import { HotWaterPayload } from '../common/HotWaterPayload'
import { scheduleSettlement } from '../common/SettlementJob'
import { FormState, WaterFeedback } from '../common/WaterFeedback'

export default class SettlementAbility extends WorkSchedulerExtensionAbility {
  private ticket: number = 0

  onWorkStart(work: workScheduler.WorkInfo): void {
    this.sync(++this.ticket)
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    this.ticket++
  }

  private async sync(ticket: number): Promise<void> {
    const store = new HotWaterStore(this.context)
    try {
      const config = await store.loadConfig()
      const pending = await store.loadPendingSettlements()
      if (ticket !== this.ticket) return
      if (!config.isComplete() || !pending.length) {
        scheduleSettlement(false)
        return
      }
      const result = await new HotWaterRepository(store).check(config)
      if (ticket === this.ticket) await WaterFeedback.cards(FormState.from(result.snapshot), false, store)
    } catch (error) {
      if (ticket === this.ticket && HotWaterPayload.isCredentialExpiredError(error)) {
        scheduleSettlement(false)
      }
    }
  }
}
