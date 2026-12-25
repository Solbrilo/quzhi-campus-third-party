import { workScheduler } from '@kit.BackgroundTasksKit'

const JOB: workScheduler.WorkInfo = {
  workId: 702,
  bundleName: 'cn.qzxy.hotwater.hm',
  abilityName: 'SettlementAbility',
  networkType: workScheduler.NetworkType.NETWORK_TYPE_ANY,
  isPersisted: true,
  repeatCycleTime: 30 * 60 * 1000,
  isRepeat: true
}

export function scheduleSettlement(needed: boolean): void {
  try {
    if (needed) workScheduler.startWork(JOB)
    else workScheduler.stopWork(JOB, true)
  } catch (error) {
    // Duplicate jobs or an unavailable scheduler do not block foreground reconciliation.
  }
}
