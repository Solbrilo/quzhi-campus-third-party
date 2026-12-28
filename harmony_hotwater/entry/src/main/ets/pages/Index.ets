import { BalanceAmount } from '../components/BalanceAmount'
import { CHARGE_DURATION_MS, POST_CLOSE_DELAYS, settledCharge } from '../common/CloseBalance'
import { WaterRing } from '../components/WaterRing'
import { RecentDiagnostics, DiagnosticEvent } from '../common/RecentDiagnostics'
import { Highlights } from '../components/Highlights'
import common from '@ohos.app.ability.common'
import picker from '@ohos.file.picker'
import fs from '@ohos.file.fs'
import window from '@ohos.window'
import bundleManager from '@ohos.bundle.bundleManager'
import { LightMaterial } from '../common/LightMaterial'
import { FormState, WaterFeedback } from '../common/WaterFeedback'
import { ThemeEditor } from '../components/ThemeEditor'
import { SettingsPanel } from './About'
import { CampusSession } from '../common/CampusClient'
import { row, field } from '../common/CampusData'
import { ChoiceBar, PageHeading } from '../components/NativeControls'
import { PaletteColors, Theme, CUSTOM, publishTheme } from '../common/Theme'
import { Devices, Heater } from '../components/Devices'
import { AccountPanel } from '../components/AccountPanel'
import { Messages } from '../components/Messages'
import { Inbox, Letter } from '../common/Inbox'
import { ServerBills } from '../components/ServerBills'
import { WaterServices } from '../components/WaterServices'
import { QrCodeParser } from '../common/QrCodeParser'
import { buffer } from '@kit.ArkTS'
import { SymbolGlyphModifier } from '@kit.ArkUI'
import { vibrator } from '@kit.SensorServiceKit'
import { BlurStrategy, DividerMode, HdsTabs, hdsMaterial } from '@kit.UIDesignKit'
import {
  ConsumptionRecord,
  DashboardSnapshot,
  HotWaterConfig,
  RuntimeDeviceInfo
} from '../common/HotWaterModels'
import { HotWaterRepository } from '../common/HotWaterRepository'
import { HotWaterStore } from '../common/HotWaterStore'
import { HotWaterPayload } from '../common/HotWaterPayload'
import { LaunchActionBridge } from '../common/LaunchActionBridge'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'
import { HotWaterConfigTransfer } from '../common/HotWaterConfigTransfer'
import { RuntimeDeviceInfoResolver } from '../common/RuntimeDeviceInfoResolver'
import { GiteeUpdateRepository, UpdateCheckState } from '../common/AppUpdate'
import {
  AppearanceMaterialLevel,
  AppearanceMaterialType
} from '../common/AppAppearance'

const LOW_BALANCE_WARNING_YUAN: number = 5
const MAX_CONFIG_FILE_BYTES: number = 128 * 1024
const FOREGROUND_VALIDATION_MIN_INTERVAL_MS: number = 3000
const ACTIVE_STATE_SYNC_INTERVAL_MS: number = 30000

enum HomePage {
  OPERATIONS = 0,
  RECORDS = 1,
  CONFIG = 2
}

/**
 * Keeps the native TextInput value linked to the page state. Passing a plain
 * string to TextInput only supplies its initial value; the linked value is
 * required when a child route (such as login) updates the form externally.
 */
@Component
struct ConfigFieldInput {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Link text: string
  label: string = ''
  description: string = ''
  placeholder: string = ''
  inputType: InputType = InputType.Normal
  isSensitive: boolean = false
  onChange: (value: string) => void = (_value: string) => {
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
          .layoutWeight(1)
        Text(this.description)
          .fontSize(12)
          .fontColor(this.colors.secondary)
      }
      .width('100%')

      TextInput({ text: this.text!!, placeholder: this.placeholder })
        .type(this.inputType === InputType.Normal && this.isSensitive
          ? InputType.Password
          : this.inputType)
        .showPasswordIcon(this.isSensitive)
        .fontSize(16)
        .fontColor(this.colors.primary)
        .placeholderColor(this.colors.secondary)
        .backgroundColor(this.colors.input)
        .backgroundBlurStyle(BlurStyle.COMPONENT_REGULAR)
        .borderRadius(14)
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .border({
          width: 1,
          color: $r('app.color.input_border'),
          style: BorderStyle.Solid
        })
        .onChange((value: string) => {
          this.text = value
          this.onChange(value)
        })
    }
    .width('100%')
  }
}

@Entry
@Component
struct Index {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  private hostContext?: common.Context
  private store?: HotWaterStore
  private repository?: HotWaterRepository
  private updateRepository: GiteeUpdateRepository = new GiteeUpdateRepository()

  @State activePage: number = HomePage.OPERATIONS
  @State busy: boolean = false
  @State refreshingBalance: boolean = false
  @State liveStatus: string = '登录趣智校园以自动填充账号字段，再补充设备码。'

  @State balanceYuan: number = 0
  @State balanceLabel: string = '--'
  @State userLabel: string = '未导入账号'
  @State favoriteName: string = ''
  @State deviceName: string = '热水设备待刷新'
  @State locationLabel: string = '先完成配置再刷新'
  @State statusLabel: string = '当前配置还不完整。'
  @State hasCachedOrder: boolean = false
  @State deviceOnline: boolean | null = null
  @State usageStartedAtMillis: number = 0
  @State usageElapsedMillis: number = 0
  private usageTimerGeneration: number = 0
  private consumingLaunchAction: boolean = false
  @State pageVisible: boolean = false
  private initializationComplete: boolean = false
  private credentialExpiryPromptVisible: boolean = false
  private appliedDataClearGeneration: number = 0
  private postCloseRefreshGeneration: number = 0
  private activeStateSyncGeneration: number = 0
  private activeStateSyncTimer: number = -1
  private lastCredentialValidationAtMillis: number = 0
  @State currentVersionLabel: string = ''

  @State systemInfoLabel: string = 'HarmonyOS 设备'
  @State macAddressLabel: string = '系统已隐藏'

  @State projectIdText: string = ''
  @State userIdText: string = ''
  @State accountIdText: string = ''
  @State loginCodeText: string = ''
  @State telephoneText: string = ''
  @State snCodeText: string = ''
  @State configReloading: boolean = false
  @State configTransferBusy: boolean = false
  private snCodeFormDirty: boolean = false
  private snCodeEditGeneration: number = 0
  private configReloadGeneration: number = 0
  @State configSummary: string = '登录趣智校园会自动填充账号字段；首次使用仍需补充 snCode。'

  @State refreshIconAngle: number = 0
  @StorageProp('statusBarHeight') statusBarHeight: number = 0
  @StorageProp('bottomSafeHeight') bottomSafeHeight: number = 0
  @StorageProp('appearanceDark') @Watch('setupImmersiveWindow') dark: boolean = false
  @StorageProp('networkAvailable') networkAvailable: boolean = false
  @StorageProp('networkStatusKnown') networkStatusKnown: boolean = false
  @StorageProp('appearanceMaterialType') appearanceMaterialType: string =
    AppearanceMaterialType.ADAPTIVE
  @StorageProp('appearanceMaterialLevel') appearanceMaterialLevel: string =
    AppearanceMaterialLevel.ADAPTIVE
  @State immersiveMaterialSupported: boolean = false

  aboutToAppear(): void {
    RecentDiagnostics.record(DiagnosticEvent.START)
    this.pageVisible = true
    this.hostContext = this.getUIContext().getHostContext() as common.Context
    this.store = new HotWaterStore(this.hostContext)
    this.repository = new HotWaterRepository(this.store)
    this.immersiveMaterialSupported = this.supportsImmersiveMaterial()
    const completedDataClearGeneration = ConfigFlowBridge.getCompletedDataClearGeneration()
    if (completedDataClearGeneration > 0 &&
      completedDataClearGeneration !== this.appliedDataClearGeneration) {
      this.resetAfterDataCleared(completedDataClearGeneration)
    }
    this.loadPreferences()
    this.initialize()
    this.setupImmersiveWindow()
    this.scheduleActiveStateSync()
  }

  onPageShow(): void {
    this.hour = new Date().getHours()
    clearInterval(this.clockTimer)
    this.clockTimer = setInterval(() => {
      this.hour = new Date().getHours()
      if (this.initializationComplete && !this.messagePromptVisible && !this.syncingInbox) this.checkInbox()
    }, 60000)
    this.pageVisible = true
    const dataCleared = ConfigFlowBridge.consumeDataCleared()
    const completedDataClearGeneration = ConfigFlowBridge.getCompletedDataClearGeneration()
    if (dataCleared || (completedDataClearGeneration > 0 &&
      completedDataClearGeneration !== this.appliedDataClearGeneration)) {
      this.resetAfterDataCleared(completedDataClearGeneration)
      this.setupImmersiveWindow()
      return
    }
    this.loadPreferences()
    this.consumePendingLaunchAction()
    const loginSkipped = ConfigFlowBridge.consumeLoginSkipped()
    if (loginSkipped) {
      this.credentialExpiryPromptVisible = false
      this.liveStatus = '已跳过登录，可在配置页导入或补充配置。'
      this.switchPage(HomePage.CONFIG)
    }
    const pendingSnCode = ConfigFlowBridge.consumePendingSnCode()
    if (pendingSnCode.length > 0) {
      if (!this.showingPage || this.subpage !== '配置') this.openPage('配置')
      this.snCodeText = pendingSnCode
      this.snCodeFormDirty = true
      this.snCodeEditGeneration++
    }
    const loginConfigChanged = ConfigFlowBridge.consumeLoginConfigChanged()
    if (loginConfigChanged) {
      this.reloadConfigAfterLogin()
    } else if (this.initializationComplete && !loginSkipped) {
      if (this.closeId && this.settling) this.schedulePostCloseReconciliation()
      else this.refreshAfterForeground()
      if (!this.messagePromptVisible) this.checkInbox()
    }
    this.setupImmersiveWindow()
    this.scheduleActiveStateSync()
  }

  private resetAfterDataCleared(completedGeneration: number =
    ConfigFlowBridge.getCompletedDataClearGeneration()): void {
    if (completedGeneration > 0) {
      this.appliedDataClearGeneration = completedGeneration
    }
    this.configReloadGeneration++
    this.haptics = true
    this.notifications = false
    this.showTimer = true
    this.theme = new Theme()
    this.useCodeMode = false
    this.dual = true
    this.showingPage = false
    this.presenting = false
    this.usageTimerGeneration++
    this.stopActiveStateSync()
    this.busy = false
    this.refreshingBalance = false
    this.configReloading = false
    this.configTransferBusy = false
    this.initializationComplete = false
    this.credentialExpiryPromptVisible = false
    this.lastCredentialValidationAtMillis = 0
    this.applyConfigToForm(new HotWaterConfig())
    this.snCodeFormDirty = false
    this.configSummary = '登录趣智校园会自动填充账号字段；首次使用仍需补充 snCode。'
    this.applySnapshot(this.placeholderSnapshot(new HotWaterConfig()))
    this.activePage = HomePage.CONFIG
    this.liveStatus = '应用内信息已清空，请重新登录或导入配置。'
  }

  onPageHide(): void {
    clearInterval(this.clockTimer)
    this.pageVisible = false
    if (!this.messagePromptVisible) this.inbox?.cancel()
    this.postCloseRefreshGeneration++
    this.stopActiveStateSync()
  }

  aboutToDisappear(): void {
    this.pageVisible = false
    this.inbox?.cancel()
    this.resetCloseBalance()
    this.stopActiveStateSync()
    clearInterval(this.clockTimer)
  }

  private async setupImmersiveWindow(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const win = await window.getLastWindow(ctx)
      const isDarkMode = this.dark
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00FFFFFF',
        statusBarContentColor: isDarkMode ? '#F2F7FF' : '#11213B',
        navigationBarColor: '#00FFFFFF',
        navigationBarContentColor: isDarkMode ? '#F2F7FF' : '#11213B'
      })
    } catch (err) {
      // 降级处理
    }
  }

  private async initialize(): Promise<void> {
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    const configMutationGeneration = ConfigFlowBridge.getConfigMutationGeneration()
    await this.loadCurrentVersion()
    if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
      configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
      return
    }
    const runtimeInfo = RuntimeDeviceInfoResolver.resolve()
    this.applyRuntimeInfo(runtimeInfo)

    if (!this.store) {
      return
    }

    const config = RuntimeDeviceInfoResolver.enrichConfig(await this.store.loadConfig())
    if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
      configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
      return
    }
    const configSaved = await this.store.saveConfig(
      config,
      () => ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) &&
        configMutationGeneration === ConfigFlowBridge.getConfigMutationGeneration()
    )
    if (!configSaved || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
      configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
      return
    }
    this.applyConfigToForm(config)
    this.snCodeFormDirty = false
    this.applyConfigSummary(config)
    this.applySnapshot(this.placeholderSnapshot(config))

    if (await this.store.isLoginCredentialExpired()) {
      if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
        configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
        return
      }
      this.initializationComplete = true
      await this.handleCredentialExpired()
      this.checkForUpdates(true)
      return
    }

    const launchActionHandled = await this.consumePendingLaunchAction()
    if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
      configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
      return
    }
    if (config.hasAccount() && !launchActionHandled) {
      await this.refreshBalance(false)
      if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
        configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
        return
      }
    }
    this.initializationComplete = true
    this.checkForUpdates(true)
  }

  private applyRuntimeInfo(runtimeInfo: RuntimeDeviceInfo): void {
    this.systemInfoLabel = runtimeInfo.systemLabel
    this.macAddressLabel = runtimeInfo.macAddressLabel
  }

  private applySnapshot(snapshot: DashboardSnapshot): void {
    if (this.settling && !snapshot.hasCachedOrder && snapshot.balanceLabel === '--' &&
      !snapshot.isDeviceBusyByOther && snapshot.isDeviceOnline !== false) {
      WaterFeedback.cards(FormState.settling(), false, this.store)
    } else if (snapshot.balanceLabel !== '--' || snapshot.hasCachedOrder || snapshot.isDeviceOnline !== null) {
      WaterFeedback.cards(FormState.from(snapshot), false, this.store)
    }
    this.occupied = snapshot.isDeviceBusyByOther
    if (snapshot.hasCachedOrder) {
      this.useCodeMode = false
      this.resetCloseBalance()
    }
    this.balanceYuan = snapshot.balanceYuan
    this.balanceLabel = snapshot.balanceLabel
    this.userLabel = snapshot.userLabel
    this.deviceName = snapshot.deviceName
    this.locationLabel = snapshot.locationLabel
    this.hasCachedOrder = snapshot.hasCachedOrder
    this.deviceOnline = snapshot.isDeviceOnline
    this.statusLabel = snapshot.statusLabel
    this.syncUsageTimer()
    this.scheduleActiveStateSync()
  }

  private applyConfigToForm(config: HotWaterConfig): void {
    this.resetCloseBalance()
    this.unread = false
    this.checkInbox()
    this.updateProfile(config)
    this.projectIdText = config.projectId > 0 ? config.projectId.toString() : ''
    this.userIdText = config.userId > 0 ? config.userId.toString() : ''
    this.accountIdText = config.accountId > 0 ? config.accountId.toString() : ''
    this.loginCodeText = config.loginCode
    this.telephoneText = config.telephone
    this.snCodeText = config.snCode
  }

  private applyConfigSummary(config: HotWaterConfig): void {
    if (config.isComplete()) {
      this.configSummary = `配置已完成\n账号: ${HotWaterConfig.maskMiddle(config.telephone, 3, 4)}\nsnCode：已隐藏`
    } else {
      this.configSummary = '登录趣智校园会自动填充账号字段；首次使用仍需补充 snCode。'
    }
  }

  private placeholderSnapshot(config: HotWaterConfig): DashboardSnapshot {
    const snapshot = new DashboardSnapshot()
    snapshot.balanceLabel = '--'
    snapshot.userLabel = config.telephone.length > 0 ? HotWaterConfig.maskMiddle(config.telephone, 3, 4) : '未导入账号'
    snapshot.deviceName = '热水设备待刷新'
    snapshot.locationLabel = config.isComplete() ? '点刷新余额后自动识别宿舍位置' : '先完成配置后再自动识别'
    snapshot.statusLabel = config.isComplete() ? '当前没有缓存订单号，点击主按钮将尝试开热水。' : '当前配置还不完整。'
    snapshot.orderNo = ''
    snapshot.hasCachedOrder = false
    return snapshot
  }

  private async reloadConfigAfterLogin(): Promise<void> {
    if (!this.store) {
      return
    }
    const reloadGeneration = ++this.configReloadGeneration
    this.configReloading = true
    const pendingSnCode = this.snCodeText
    const pendingSnCodeDirty = this.snCodeFormDirty
    const pendingSnCodeGeneration = this.snCodeEditGeneration
    const pendingTelephone = this.telephoneText
    try {
      const config = RuntimeDeviceInfoResolver.enrichConfig(await this.store.loadConfig())
      if (reloadGeneration !== this.configReloadGeneration) {
        return
      }
      const snCodeWasEditedDuringReload = this.snCodeEditGeneration !== pendingSnCodeGeneration
      const snCodeToKeep = snCodeWasEditedDuringReload ? this.snCodeText : pendingSnCode
      const snCodeDirty = snCodeWasEditedDuringReload || pendingSnCodeDirty
      this.applyConfigToForm(config)
      this.snCodeText = ConfigFlowBridge.resolveSnCodeAfterLogin(
        snCodeToKeep,
        snCodeDirty,
        config.snCode,
        pendingTelephone,
        config.telephone
      )
      this.snCodeFormDirty = ConfigFlowBridge.hasPendingSnCodeAfterLogin(
        snCodeToKeep,
        snCodeDirty,
        config.snCode,
        pendingTelephone,
        config.telephone
      )
      config.snCode = this.snCodeText
      if (this.snCodeFormDirty) {
        this.configSummary = `设备码已回填，点击“保存配置”完成绑定。\n` +
          `账号: ${HotWaterConfig.maskMiddle(config.telephone, 3, 4)}\nsnCode：已隐藏`
      } else {
        this.applyConfigSummary(config)
      }

      const snapshot = this.placeholderSnapshot(config)
      const cachedOrderNo = await this.store.loadOrderNo()
      if (reloadGeneration !== this.configReloadGeneration) {
        return
      }
      if (cachedOrderNo.length > 0) {
        snapshot.orderNo = cachedOrderNo
        snapshot.hasCachedOrder = true
        snapshot.statusLabel = '已缓存活动订单，正在同步最新状态。'
      }
      this.applySnapshot(snapshot)
      if (config.hasAccount() && !this.snCodeFormDirty) {
        await this.refreshBalance(false, true)
      }
    } catch (error) {
      if (reloadGeneration === this.configReloadGeneration) {
        this.liveStatus = '登录配置已保存，但暂时无法刷新配置表单，请稍后重试。'
      }
    } finally {
      if (reloadGeneration === this.configReloadGeneration) {
        this.configReloading = false
      }
    }
  }

  private async importConfigFile(): Promise<void> {
    if (!this.hostContext || !this.store || this.configTransferBusy) {
      return
    }
    this.configTransferBusy = true
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    try {
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = ['JSON 配置文件|.json']
      options.maxSelectNumber = 1
      const documentPicker = new picker.DocumentViewPicker(this.hostContext)
      const uris = await documentPicker.select(options)
      if (!uris || uris.length === 0) {
        return
      }
      const parsedConfig = RuntimeDeviceInfoResolver.enrichConfig(
        HotWaterConfigTransfer.parse(this.readConfigTextFromUri(uris[0]))
      )
      const configMutationGeneration = ConfigFlowBridge.markConfigMutationStarted()
      const persisted = await this.store.saveConfig(
        parsedConfig,
        () => ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) &&
          configMutationGeneration === ConfigFlowBridge.getConfigMutationGeneration()
      )
      if (!persisted || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
        configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
        return
      }
      this.applyConfigToForm(parsedConfig)
      this.snCodeFormDirty = false
      this.applyConfigSummary(parsedConfig)
      this.applySnapshot(this.placeholderSnapshot(parsedConfig))
      this.liveStatus = '配置已导入。'
    } catch (error) {
      this.liveStatus = `导入配置失败：${String(error)}`
    } finally {
      this.configTransferBusy = false
    }
  }

  private async exportConfigFile(): Promise<void> {
    if (!this.hostContext || !this.store || this.configTransferBusy) {
      return
    }
    this.configTransferBusy = true
    try {
      const config = await this.store.loadConfig()
      const validationError = HotWaterConfigTransfer.validate(config)
      if (validationError.length > 0) {
        this.liveStatus = `配置不完整，暂时无法导出：${validationError}`
        return
      }
      const options = new picker.DocumentSaveOptions()
      options.newFileNames = [HotWaterConfigTransfer.generateFileName()]
      const documentPicker = new picker.DocumentViewPicker(this.hostContext)
      const uris = await documentPicker.save(options)
      if (!uris || uris.length === 0) {
        return
      }
      this.writeConfigTextToUri(
        uris[0],
        HotWaterConfigTransfer.serialize(config, Date.now(), this.currentVersionLabel)
      )
      this.liveStatus = '配置已导出。'
    } catch (error) {
      this.liveStatus = `导出配置失败：${String(error)}`
    } finally {
      this.configTransferBusy = false
    }
  }

  private readConfigTextFromUri(uri: string): string {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY)
    const bytesBuffer = new ArrayBuffer(16 * 1024)
    const chunks: Uint8Array[] = []
    let totalSize = 0
    try {
      while (true) {
        const readSize = fs.readSync(file.fd, bytesBuffer)
        if (readSize <= 0) {
          break
        }
        totalSize += readSize
        if (totalSize > MAX_CONFIG_FILE_BYTES) {
          throw new Error('配置文件过大，最多支持 128 KB')
        }
        const chunk = new Uint8Array(readSize)
        chunk.set(new Uint8Array(bytesBuffer, 0, readSize))
        chunks.push(chunk)
      }
      return buffer.concat(chunks, totalSize).toString('utf-8')
    } finally {
      fs.closeSync(file.fd)
    }
  }

  private writeConfigTextToUri(uri: string, value: string): void {
    const file = fs.openSync(
      uri,
      fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC
    )
    try {
      fs.writeSync(file.fd, value)
    } finally {
      fs.closeSync(file.fd)
    }
  }

  private syncUsageTimer(): void {
    const generation = ++this.usageTimerGeneration
    if (!this.hasCachedOrder || !this.store) {
      this.usageStartedAtMillis = 0
      this.usageElapsedMillis = 0
      return
    }
    this.store.loadUsageSession().then((session) => {
      if (generation !== this.usageTimerGeneration || !session || !this.hasCachedOrder) {
        if (generation !== this.usageTimerGeneration) {
          return
        }
        this.usageStartedAtMillis = 0
        this.usageElapsedMillis = 0
        return
      }
      this.usageStartedAtMillis = session.startedAtMillis
      this.usageElapsedMillis = Math.max(0, Date.now() - session.startedAtMillis)
      this.runUsageTimer(generation)
    })
  }

  private runUsageTimer(generation: number): void {
    if (generation !== this.usageTimerGeneration || !this.hasCachedOrder || this.usageStartedAtMillis <= 0) {
      return
    }
    setTimeout(() => {
      if (generation !== this.usageTimerGeneration || !this.hasCachedOrder || this.usageStartedAtMillis <= 0) {
        return
      }
      this.usageElapsedMillis = Math.max(0, Date.now() - this.usageStartedAtMillis)
      this.runUsageTimer(generation)
    }, 1000)
  }

  private scheduleActiveStateSync(): void {
    if (!this.pageVisible || !this.store || !this.hasCachedOrder) {
      this.stopActiveStateSync()
      return
    }
    if (this.activeStateSyncTimer >= 0) {
      return
    }
    const generation = this.activeStateSyncGeneration
    this.activeStateSyncTimer = setTimeout(async () => {
      this.activeStateSyncTimer = -1
      if (generation !== this.activeStateSyncGeneration || !this.pageVisible ||
        !this.store || !this.hasCachedOrder) {
        return
      }
      if (!this.busy && !this.refreshingBalance && !this.configReloading &&
        !this.credentialExpiryPromptVisible) {
        await this.refreshBalance(false)
      }
      if (generation === this.activeStateSyncGeneration && this.pageVisible &&
        this.hasCachedOrder) {
        this.scheduleActiveStateSync()
      }
    }, ACTIVE_STATE_SYNC_INTERVAL_MS)
  }

  private stopActiveStateSync(): void {
    this.activeStateSyncGeneration++
    if (this.activeStateSyncTimer >= 0) {
      clearTimeout(this.activeStateSyncTimer)
      this.activeStateSyncTimer = -1
    }
  }

  private formatUsageDuration(durationMillis: number): string {
    return ConsumptionRecord.formatDuration(durationMillis)
  }

  private async collectConfig(includeSnCodeDraft: boolean = false): Promise<HotWaterConfig> {
    const loaded = this.store ? await this.store.loadConfig() : new HotWaterConfig()
    const config = new HotWaterConfig()
    config.projectId = Number(this.projectIdText || '0')
    config.userId = Number(this.userIdText || '0')
    config.accountId = Number(this.accountIdText || '0')
    config.loginCode = this.loginCodeText.trim()
    config.telephone = this.telephoneText.trim()
    config.snCode = includeSnCodeDraft
      ? this.snCodeText.trim().replace(/:/g, '').toUpperCase()
      : loaded.snCode
    config.macAddress = loaded.macAddress
    config.phoneSystem = loaded.phoneSystem
    config.version = loaded.version
    return RuntimeDeviceInfoResolver.enrichConfig(config)
  }

  private async saveConfig(): Promise<void> {
    if (!this.store || this.configReloading) {
      return
    }
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    const configMutationGeneration = ConfigFlowBridge.markConfigMutationStarted()
    const config = await this.collectConfig(true)
    if (config.snCode && !QrCodeParser.normalizeSnCode(config.snCode)) {
      this.liveStatus = '请输入 12 位十六进制设备码'
      return
    }
    const persisted = await this.store.saveConfig(
      config,
      () => ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) &&
        configMutationGeneration === ConfigFlowBridge.getConfigMutationGeneration()
    )
    if (!persisted || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
      configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
      return
    }
    this.snCodeFormDirty = false
    this.applyConfigToForm(config)
    this.applyConfigSummary(config)
    this.showingPage = false
    this.liveStatus = '配置已保存。'
    this.switchPage(HomePage.OPERATIONS)
    this.applySnapshot(this.placeholderSnapshot(config))
    if (config.hasAccount()) {
      await this.refreshBalance(false)
    }
  }

  private switchPage(target: number): void {
    this.getUIContext()?.animateTo({
      duration: 350,
      curve: Curve.EaseInOut
    }, () => {
      this.activePage = target
    })
  }

  private triggerHaptic(duration: number = 35): void {
    if (!this.haptics) return
    vibrator.startVibration({ type: 'time', duration: duration }, { id: 0, usage: 'touch' })
      .catch(() => {
      })
  }

  private refreshAfterForeground(): void {
    const nowMillis = Date.now()
    if (!this.pageVisible || this.busy || this.refreshingBalance || this.configReloading ||
      this.credentialExpiryPromptVisible ||
      nowMillis - this.lastCredentialValidationAtMillis < FOREGROUND_VALIDATION_MIN_INTERVAL_MS) {
      return
    }
    this.refreshBalance(false)
  }

  private async handleCredentialExpired(): Promise<void> {
    if (this.credentialExpiryPromptVisible) {
      return
    }
    RecentDiagnostics.record(DiagnosticEvent.AUTH_EXPIRED)
    this.credentialExpiryPromptVisible = true
    this.resetCloseBalance()
    this.loginCodeText = ''
    this.signedIn = false
    WaterFeedback.cards(new FormState(), true)
    this.liveStatus = '凭证已过期，请重新登录。'
    try {
      await this.store?.invalidateLoginCredential()
    } catch (error) {
    }

    try {
      AlertDialog.show({
        title: '凭证已过期',
        message: '登录凭证已失效，请重新登录趣智校园。',
        autoCancel: false,
        primaryButton: {
          value: '重新登录',
          action: () => {
            this.credentialExpiryPromptVisible = false
            this.openLogin()
          }
        }
      })
    } catch (error) {
      this.credentialExpiryPromptVisible = false
      await this.openLogin()
    }
  }

  private resetCloseBalance(): void {
    this.postCloseRefreshGeneration++
    clearTimeout(this.closeTimer)
    this.closeId = 0
    this.charge = ''
    this.settling = false
    this.delayed = false
  }

  private beginCloseBalance(): void {
    this.resetCloseBalance()
    this.previousBalance = this.balanceLabel
    this.settling = true
    this.closeTimer = setTimeout(() => {
      if (this.settling) this.delayed = true
    }, 20000)
  }

  private async reconcileCloseBalance(): Promise<void> {
    const id = this.closeId
    if (!this.store || !id || !this.settling || this.hasCachedOrder) return
    const session = new CampusSession()
    try {
      const pending = await this.store.loadPendingSettlements()
      const records = await this.store.loadConsumptionRecords()
      if (!session.current() || this.closeId !== id || this.hasCachedOrder || !this.settling) return
      const charge = settledCharge(id, this.balanceLabel, pending, records)
      if (charge === null) return
      this.resetCloseBalance()
      if (charge) {
        RecentDiagnostics.record(DiagnosticEvent.SETTLED)
        this.charge = charge
        this.closeTimer = setTimeout(() => this.charge = '', CHARGE_DURATION_MS)
      }
    } catch (error) {
      // Reading a delayed settlement must never turn a successful close into a failed command.
    }
  }

  private schedulePostCloseReconciliation(): void {
    const generation = ++this.postCloseRefreshGeneration
    this.runPostCloseReconciliation(generation, 0)
  }

  private runPostCloseReconciliation(generation: number, attempt: number): void {
    setTimeout(async () => {
      if (generation !== this.postCloseRefreshGeneration || !this.pageVisible || this.busy ||
        this.hasCachedOrder || this.credentialExpiryPromptVisible || !this.settling) return
      await this.refreshBalance(false)
      if (generation !== this.postCloseRefreshGeneration || !this.pageVisible || !this.settling) return
      if (attempt + 1 < POST_CLOSE_DELAYS.length) {
        this.runPostCloseReconciliation(generation, attempt + 1)
      } else {
        this.delayed = true
      }
    }, POST_CLOSE_DELAYS[attempt])
  }

  private async refreshBalance(
    showStatus: boolean = true,
    allowDuringConfigReload: boolean = false
  ): Promise<void> {
    if (!this.repository || !this.store || this.busy || this.refreshingBalance ||
      (this.configReloading && !allowDuringConfigReload)) {
      return
    }
    const config = await this.store.loadConfig()
    if (!config.hasAccount()) {
      if (showStatus) this.openLogin()
      return
    }
    if (this.refreshingBalance || this.busy) return
    this.refreshingBalance = true
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const current = (): boolean => mutation === ConfigFlowBridge.getConfigMutationGeneration() &&
      ConfigFlowBridge.isDataClearGenerationCurrent(clear)
    this.lastCredentialValidationAtMillis = Date.now()
    RecentDiagnostics.record(DiagnosticEvent.REFRESH)
    this.runRefreshIconAnimation()
    if (showStatus) {
      this.liveStatus = '正在刷新余额…'
    }
    try {
      if (!config.isComplete()) {
        const balance = await this.repository.wallet(config)
        if (!current()) return
        this.balanceYuan = balance
        this.balanceLabel = balance.toFixed(2)
        const unbound = new FormState()
        unbound.balance = this.balanceLabel
        WaterFeedback.cards(unbound)
        RecentDiagnostics.record(DiagnosticEvent.SUCCESS)
        this.liveStatus = '余额已更新'
        return
      }
      const result = await this.repository.check(config)
      if (!current()) return
      if (result.automaticClose && result.historyId) {
        this.beginCloseBalance()
        this.closeId = result.historyId
      }
      this.applySnapshot(result.snapshot ?? this.placeholderSnapshot(config))
      RecentDiagnostics.record(result.snapshot.isDeviceBusyByOther || result.snapshot.isDeviceOnline === false
        ? DiagnosticEvent.WARNING : this.settling && this.balanceLabel === '--' ? DiagnosticEvent.PENDING : DiagnosticEvent.SUCCESS)
      await this.reconcileCloseBalance()
      if (!current()) return
      this.liveStatus = result.summary.split('\n')[0]
      if (result.automaticClose && result.usageDurationMillis >= 0) {
        if (this.store && current()) WaterFeedback.publish(this.store, result)
        this.schedulePostCloseReconciliation()
      }
    } catch (error) {
      if (!current()) return
      if (HotWaterPayload.isCredentialExpiredError(error)) {
        await this.handleCredentialExpired()
        return
      }
      RecentDiagnostics.record(DiagnosticEvent.ERROR)
      this.liveStatus = `刷新失败：${String(error)}`
    } finally {
      this.refreshingBalance = false
    }
  }

  private async toggleHotWater(skipLowBalanceWarning: boolean = false): Promise<void> {
    if (this.networkStatusKnown && !this.networkAvailable) {
      RecentDiagnostics.record(DiagnosticEvent.NETWORK_ERROR)
      this.getUIContext().getPromptAction().showToast({ message: '网络未连接，请联网后再试' })
      return
    }
    if (!this.repository || this.configReloading || this.busy || this.refreshingBalance) {
      return
    }
    const config = await this.store?.loadConfig()
    if (this.busy || this.refreshingBalance) return
    if (!config || !config.isComplete()) {
      this.switchPage(HomePage.CONFIG)
      this.liveStatus = '配置还不完整，请登录趣智校园或补全字段。'
      return
    }
    if (!skipLowBalanceWarning && this.shouldShowLowBalanceOpenWarning()) {
      this.showLowBalanceDialog()
      return
    }
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const current = (): boolean => ConfigFlowBridge.isDataClearGenerationCurrent(clear) &&
      ConfigFlowBridge.getConfigMutationGeneration() === mutation
    const closingHotWater = this.hasCachedOrder
    if (closingHotWater) this.beginCloseBalance()
    RecentDiagnostics.record(closingHotWater ? DiagnosticEvent.CLOSE : DiagnosticEvent.OPEN)
    this.postCloseRefreshGeneration++
    this.busy = true
    this.liveStatus = closingHotWater ? '正在关闭热水…' : '正在开启热水…'
    try {
      const result = closingHotWater ? await this.repository.close(config) : await this.repository.open(config)
      if (!current()) {
        if (closingHotWater) this.resetCloseBalance()
        return
      }
      const snapshot = result.snapshot
      if (snapshot.isDeviceBusyByOther || snapshot.isDeviceOnline === false) {
        RecentDiagnostics.record(DiagnosticEvent.WARNING)
      } else if (closingHotWater) {
        RecentDiagnostics.record(result.historyId ? DiagnosticEvent.PENDING : DiagnosticEvent.WARNING)
      } else {
        RecentDiagnostics.record(snapshot.hasCachedOrder ? DiagnosticEvent.SUCCESS : DiagnosticEvent.PENDING)
      }
      if (this.store) WaterFeedback.publish(this.store, result)
      if (closingHotWater && !result.historyId && result.snapshot.balanceLabel === '--') {
        result.snapshot.balanceYuan = this.balanceYuan
        result.snapshot.balanceLabel = this.balanceLabel
      }
      this.applySnapshot(result.snapshot ?? this.placeholderSnapshot(config))
      this.liveStatus = result.summary.split('\n')[0]
      if (!current()) return
      if (closingHotWater) {
        if (result.historyId && !this.hasCachedOrder) {
          this.closeId = result.historyId
          this.schedulePostCloseReconciliation()
        } else {
          this.resetCloseBalance()
        }
      } else if (this.settling && !this.hasCachedOrder) {
        this.schedulePostCloseReconciliation()
      }
    } catch (error) {
      if (closingHotWater) this.resetCloseBalance()
      if (!current()) return
      if (HotWaterPayload.isCredentialExpiredError(error)) {
        await this.handleCredentialExpired()
        return
      }
      RecentDiagnostics.record(DiagnosticEvent.ERROR)
      this.liveStatus = `操作失败：${String(error)}`
    } finally {
      this.busy = false
    }
  }

  private shouldShowLowBalanceOpenWarning(): boolean {
    return !this.hasCachedOrder &&
      this.balanceLabel !== '--' &&
      this.balanceYuan < LOW_BALANCE_WARNING_YUAN
  }

  private showLowBalanceDialog(): void {
    AlertDialog.show({
      title: '余额不足5元',
      message: '余额不足5元，建议通过支付宝进行充值。',
      primaryButton: {
        value: '继续开启热水',
        action: () => {
          this.toggleHotWater(true)
        }
      },
      secondaryButton: {
        value: '前往充值',
        action: () => {
          this.openAlipayForRecharge()
        }
      }
    })
  }

  private openAlipayForRecharge(): void {
    this.showPanel('余额充值')
  }

  private async selectHeater(code: string): Promise<void> {
    if (!this.store || this.busy || this.configReloading || !QrCodeParser.normalizeSnCode(code)) return
    this.configReloading = true
    this.presenting = false
    const generation = ConfigFlowBridge.markConfigMutationStarted()
    const clear = ConfigFlowBridge.getDataClearGeneration()
    const current = (): boolean => generation === ConfigFlowBridge.getConfigMutationGeneration() &&
      ConfigFlowBridge.isDataClearGenerationCurrent(clear)
    try {
      const config = await this.store.loadConfig()
      if (!config.hasAccount() || !current()) return
      config.snCode = code
      if (!await this.store.saveConfig(config, current) || !current()) return
      this.snCodeFormDirty = false
      this.applyConfigToForm(config)
      this.applyConfigSummary(config)
      this.applySnapshot(this.placeholderSnapshot(config))
      this.switchPage(HomePage.OPERATIONS)
      await this.refreshBalance(false, true)
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: '切换失败，请确认已关水并等待结算' })
    } finally {
      this.configReloading = false
    }
  }

  @State aboutVisible: boolean = false
  @State showingPage: boolean = false
  @State subpage: string = ''
  @State messageDetail: boolean = false
  @State signedIn: boolean = false
  @State bound: boolean = false
  @State dual: boolean = true
  @State accountName: string = ''
  @State school: string = ''
  @State hour: number = new Date().getHours()
  private clockTimer: number = -1
  private profileSession?: CampusSession

  private async updateProfile(config: HotWaterConfig): Promise<void> {
    this.profileSession?.cancel()
    this.signedIn = config.hasAccount()
    this.bound = config.isComplete()
    this.accountName = config.telephone ? HotWaterConfig.maskMiddle(config.telephone, 3, 4) : ''
    this.school = ''
    this.favoriteName = ''
    if (!this.store || !this.signedIn) return
    const session = new CampusSession()
    this.profileSession = session
    session.config = config
    try {
      const mode = await this.store.option('mode', this.bound ? 'heater' : 'code')
      if (!session.current()) return
      this.useCodeMode = mode === 'code' && !this.hasCachedOrder
      const key = 'favorites_' + config.projectId + '_' + config.userId + '_' + config.accountId
      const favorites = JSON.parse(await this.store.option(key, '[]')) as Heater[]
      if (!session.current()) return
      this.favoriteName = favorites.find((item: Heater) => item.code === config.snCode)?.label || ''
      const user = row(await session.data('/user/info'))
      if (!session.current()) return
      this.accountName = field(user, 'userName') || field(user, 'name') || field(user, 'nickName') || this.accountName
      const project = row(await session.data('/project/info/triple'))
      if (session.current()) this.school = field(project, 'projectName')
    } catch (error) {
      // The account panel can use the masked local profile while offline.
    }
  }

  private openPage(name: string): void {
    this.editingTheme = false
    this.messageDetail = false
    this.subpage = name
    this.getUIContext().animateTo({ duration: this.theme.motion ? 270 : 0, curve: Curve.EaseOut }, () => {
      this.showingPage = true
    })
  }

  private settingsAction(name: string): void {
    if (name === '登录') {
      this.openLogin()
    } else if (name === '退出登录') {
      AlertDialog.show({ title: '退出登录？', message: '将移除本机账号、设备配置和本机用水记录，显示设置会保留。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '退出登录', action: () => this.logout() } })
    } else if (name === '修改密码' || name === '更换手机号' || name === '这一版，更顺手') {
      this.showPanel(name)
    } else {
      this.openPage(name)
    }
  }

  private async logout(): Promise<void> {
    if (!this.repository || this.configReloading || this.busy || this.refreshingBalance) return
    this.configReloading = true
    try {
      if (!await this.repository.logout()) {
        this.getUIContext().getPromptAction().showToast({
          message: this.hasCachedOrder ? '正在用水，请先关水再退出' : '暂未确认关水，请联网刷新用水状态后再试'
        })
        return
      }
      this.postCloseRefreshGeneration++
      this.snCodeFormDirty = false
      this.credentialExpiryPromptVisible = false
      const config = new HotWaterConfig()
      this.applyConfigToForm(config)
      this.applyConfigSummary(config)
      this.applySnapshot(this.placeholderSnapshot(config))
      RecentDiagnostics.clear()
      this.liveStatus = '已退出登录'
      this.getUIContext().getPromptAction().showToast({ message: '已退出登录' })
      await WaterFeedback.cancel()
      await WaterFeedback.cards(new FormState(), true)
    } catch (error) {
      if (HotWaterPayload.isCredentialExpiredError(error)) {
        await this.handleCredentialExpired()
        return
      }
      this.getUIContext().getPromptAction().showToast({ message: '退出登录失败，请稍后重试' })
    } finally {
      this.configReloading = false
    }
  }

  @LocalBuilder
  private FeedbackSettings() {
    this.Setting('振动反馈', 'haptic', this.haptics)
    Divider()
    this.Setting('开关水通知', 'notify', this.notifications)
    Divider()
    this.Setting('显示用水计时', 'timer', this.showTimer)
  }

  @Builder
  private Subpage() {
    Column({ space: 16 }) {
      if (this.subpage !== '消息') {
        PageHeading({ title: this.subpage, back: () => this.onBackPress() })
      }
      if (this.subpage === '配置') {
        Scroll() {
          this.ConfigPage()
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
      } else if (this.subpage === '消息') {
        Messages({
          signedIn: this.signedIn, showingDetail: $messageDetail, motion: this.theme.motion,
          initialKey: this.messageKey, initialInbox: this.detailInbox,
          changed: (value: boolean) => this.unread = value,
          back: () => this.onBackPress(),
          login: () => {
            this.showingPage = false
            this.openLogin()
          }
        }).layoutWeight(1)
      } else if (this.subpage === '主题') {
        ThemeEditor({ greeting: this.greeting(), draft: $theme, editing: $editingTheme }).layoutWeight(1)
      } else if (this.subpage === '浴室与使用码') {
        WaterServices({ kind: '浴室余位', login: () => {
          this.showingPage = false
          this.openLogin()
        } }).layoutWeight(1)
      }
    }.width('100%').height('100%').padding({ left: 20, right: 20,
      top: this.statusBarHeight + 16, bottom: this.bottomSafeHeight + 8 })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .transition(TransitionEffect.translate({ x: '100%' }).animation({ duration: this.theme.motion ? 270 : 0, curve: Curve.EaseOut }))
  }

  private showPanel(name: string): void {
    if (this.busy || this.configReloading || this.configTransferBusy) return
    this.panel = name
    this.presenting = true
  }

  @Builder
  private Panel() {
    if (this.panel === '这一版，更顺手') {
      Highlights({ version: this.currentVersionLabel, motion: this.theme.motion, close: () => this.presenting = false })
    } else if (this.panel === '热水器') {
      Devices({
        renamed: (alias: string) => this.favoriteName = alias,
        configure: () => {
          this.presenting = false
          this.openPage('配置')
        },
        scan: () => {
          this.presenting = false
          this.openScanner()
        },
        select: (code: string) => this.selectHeater(code)
      })
    } else if (this.panel === '修改密码' || this.panel === '更换手机号') {
      AccountPanel({
        editPhone: this.panel === '更换手机号',
        login: () => {
          this.presenting = false
          this.openLogin()
        },
        updated: () => {
          this.presenting = false
          this.reloadConfigAfterLogin()
          this.openLoginAfterUpdate()
        }
      })
    } else {
      WaterServices({
        kind: this.panel,
        balance: this.balanceLabel,
        login: () => {
          this.presenting = false
          this.openLogin()
        },
        refresh: () => {
          this.presenting = false
          this.refreshBalance(true)
        }
      })
    }
  }

  private runRefreshIconAnimation(): void {
    if (!this.refreshingBalance) {
      return
    }
    this.getUIContext()?.animateTo({
      duration: 60,
      curve: Curve.Linear,
      onFinish: () => {
        this.runRefreshIconAnimation()
      }
    }, () => {
      this.refreshIconAngle += 18
    })
  }

  private async consumePendingLaunchAction(): Promise<boolean> {
    if (this.consumingLaunchAction) {
      return false
    }
    this.consumingLaunchAction = true
    let handled = false
    try {
      let action = LaunchActionBridge.consumePendingAction()
      while (action.length > 0) {
        handled = true
        await this.handleLaunchAction(action)
        action = LaunchActionBridge.consumePendingAction()
      }
    } finally {
      this.consumingLaunchAction = false
    }
    return handled
  }

  private async handleLaunchAction(action: string): Promise<void> {
    if (action === 'config') {
      this.openPage('配置')
      return
    }
    if (action === 'bills') {
      this.switchPage(HomePage.RECORDS)
    } else if (action === 'bath' || action === 'code') {
      if (action === 'bath') this.openPage('浴室与使用码')
      else this.showPanel('使用码')
    }
  }

  private async loadCurrentVersion(): Promise<void> {
    try {
      const bundleInfo = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
      )
      if (bundleInfo.versionName.length > 0) {
        this.currentVersionLabel = bundleInfo.versionName
      }
    } catch (error) {
      this.currentVersionLabel = ''
    }
  }

  private openAbout(): void {
    this.switchPage(HomePage.CONFIG)
    this.aboutVisible = true
  }

  private async checkForUpdates(showDialogWhenAvailable: boolean = false): Promise<void> {
    this.checkingStartupUpdate = true
    try {
      const result = await this.updateRepository.check(this.currentVersionLabel)
      if (showDialogWhenAvailable && result.state === UpdateCheckState.UPDATE_AVAILABLE && result.update) {
        if (await this.store?.option('ignoredVersion') !== result.update.versionName) {
          this.showUpdateAvailableDialog(result.update.versionName, result.update.releaseNotes)
        }
      }
    } catch (error) {
      // 启动检查失败时保持静默，用户可在关于页手动重试。
    } finally {
      this.checkingStartupUpdate = false
      this.showMessagePrompt()
    }
  }

  private showUpdateAvailableDialog(versionName: string, releaseNotes: string): void {
    const updateNotice = '在「关于应用」下载并保存安装包，再打开 HAP Store，选择本地安装包进行签名安装。'
    AlertDialog.show({
      onDidDisappear: () => this.updatePromptVisible = false,
      title: `已发布新版本 v${versionName}`,
      message: releaseNotes.length > 0 ? `${updateNotice}\n\n${releaseNotes}` : updateNotice,
      primaryButton: {
        value: '查看并下载',
        action: () => {
          this.openAbout()
        }
      },
      secondaryButton: {
        value: '忽略此版本',
        action: () => {
          this.store?.setOption('ignoredVersion', versionName, () => true)
        }
      }
    })
    this.updatePromptVisible = true
  }

  @State unread: boolean = false
  private inbox?: Inbox
  private detailInbox?: Inbox
  private messageKey: string = ''
  private syncingInbox: boolean = false
  private checkingStartupUpdate: boolean = false
  private updatePromptVisible: boolean = false
  private messagePromptVisible: boolean = false

  private openMessages(key: string = ''): void {
    this.messageKey = key
    this.detailInbox = key ? this.inbox : undefined
    if (!key) this.inbox?.cancel()
    this.inbox = undefined
    this.syncingInbox = false
    this.openPage('消息')
  }

  private showMessagePrompt(): void {
    const inbox = this.inbox
    if (!inbox || !this.initializationComplete || this.syncingInbox || !this.pageVisible ||
      this.messagePromptVisible || this.showingPage || this.aboutVisible || this.presenting ||
      this.checkingStartupUpdate || this.updatePromptVisible || this.credentialExpiryPromptVisible ||
      this.busy || this.configReloading || this.settling || this.delayed || this.hasCachedOrder) return
    const m = inbox.prompt()
    if (!m || (!m.revision && !this.signedIn)) return
    this.messagePromptVisible = true
    try {
      this.getUIContext().showAlertDialog({
        title: m.revision ? '系统公告' : '新校园消息',
        message: [m.title, m.time, m.summary.slice(0, 120)].filter((line: string) => !!line).join('\n\n'),
        onDidAppear: () => {
          inbox.rememberPrompt(m).catch(() => {})
        },
        onDidDisappear: () => this.messagePromptVisible = false,
        primaryButton: { value: '稍后查看', fontColor: this.colors.secondary, action: () => {} },
        secondaryButton: { value: '查看详情', fontColor: this.colors.accent, action: () => {
          if (!this.pageVisible || this.inbox !== inbox || !inbox.current()) return
          this.openMessages(m.revision && Date.now() >= m.deadline ? '' : m.key)
        } }
      })
    } catch (error) {
      this.messagePromptVisible = false
    }
  }

  private async checkInbox(): Promise<void> {
    this.inbox?.cancel()
    if (!this.store || !this.pageVisible || (this.showingPage && this.subpage === '消息')) return
    this.syncingInbox = true
    const inbox = new Inbox(this.store)
    this.inbox = inbox
    try {
      await inbox.load()
      if (this.inbox === inbox) this.unread = inbox.list.some((m: Letter) => !inbox.read.includes(m.key))
    } catch (error) {
      // An unavailable inbox should never block water control.
    } finally {
      if (this.inbox === inbox) {
        this.syncingInbox = false
        this.showMessagePrompt()
      }
    }
  }

  @State panel: string = ''
  @State presenting: boolean = false
  @State useCodeMode: boolean = false
  @State occupied: boolean = false
  @State haptics: boolean = true
  @State notifications: boolean = false
  @State showTimer: boolean = true
  @State previousBalance: string = '--'
  @State charge: string = ''
  @State settling: boolean = false
  @State delayed: boolean = false
  private closeId: number = 0
  private closeTimer: number = -1
  @StorageLink('waterTheme') @Watch('updatePalette') theme: Theme = new Theme()
  @State editingTheme: boolean = false

  private updatePalette(): void {
    publishTheme(this.theme, this.dark)
  }

  private async loadPreferences(): Promise<void> {
    if (!this.store) return
    const generation = ConfigFlowBridge.getDataClearGeneration()
    const dual = await this.store.option('dual', '1')
    const haptic = await this.store.option('haptic', '1')
    const notify = await this.store.option('notify')
    const timer = await this.store.option('timer', '1')
    if (!ConfigFlowBridge.isDataClearGenerationCurrent(generation)) return
    this.haptics = haptic === '1'
    this.notifications = notify === '1'
    this.showTimer = timer === '1'
    this.dual = dual === '1'
  }

  private connectionColor(): string {
    if (!this.networkAvailable || this.deviceOnline === false) return this.colors.error
    if (this.occupied) return this.colors.warning
    return this.hasCachedOrder ? this.ink() : this.colors.success
  }

  private greeting(): string {
    const hour = this.hour
    if (hour >= 5 && hour < 9) return '早上好！'
    if (hour >= 9 && hour < 12) return '上午好！'
    if (hour >= 12 && hour < 14) return '中午好！'
    if (hour >= 14 && hour < 18) return '下午好！'
    return '晚上好！'
  }

  private ink(): string {
    return this.colors.accent
  }

  private statusText(): string {
    if (!this.networkAvailable || this.deviceOnline === false) return '离线'
    if (this.occupied) return '设备占用中'
    return this.hasCachedOrder ? '正在使用' : '已连接'
  }

  @Builder
  private TopHeader(): void {
    Row() {
      Column({ space: 6 }) {
        Text(this.greeting()).fontSize(30).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
        Row({ space: 6 }) {
          Circle().width(8).height(8).fill(this.connectionColor())
          Text(this.statusText()).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.connectionColor())
        }.padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(18)
        .backgroundColor('#21' + this.connectionColor().slice(1))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Stack({ alignContent: Alignment.TopEnd }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.bell')).fontSize(23).fontColor([this.colors.primary])
        }.width(48).height(48).backgroundColor(this.colors.card)
        .attributeModifier(new LightMaterial(this.appearanceMaterialType, true))
        .accessibilityText(this.unread ? '有未读消息' : '消息').onClick(() => {
          this.openMessages()
        })
        if (this.unread) {
          Circle().width(9).height(9).fill('#CA4934').margin(3).hitTestBehavior(HitTestMode.None)
        }
      }
    }.width('100%').alignItems(VerticalAlign.Top)
    .padding({ top: this.statusBarHeight + 18, bottom: 22 })
  }

  private supportsImmersiveMaterial(): boolean {
    try {
      const supportedTypes = hdsMaterial.getSystemMaterialTypes()
      return supportedTypes.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0
    } catch (error) {
      return false
    }
  }

  private resolveBottomMaterialType(): hdsMaterial.MaterialType {
    if (this.appearanceMaterialType === AppearanceMaterialType.NONE) {
      return hdsMaterial.MaterialType.NONE
    }
    if (this.appearanceMaterialType === AppearanceMaterialType.IMMERSIVE &&
      this.immersiveMaterialSupported) {
      return hdsMaterial.MaterialType.IMMERSIVE
    }
    return hdsMaterial.MaterialType.ADAPTIVE
  }

  private resolveBottomMaterialLevel(): hdsMaterial.MaterialLevel {
    switch (this.appearanceMaterialLevel) {
      case AppearanceMaterialLevel.EXQUISITE:
        return hdsMaterial.MaterialLevel.EXQUISITE
      case AppearanceMaterialLevel.GENTLE:
        return hdsMaterial.MaterialLevel.GENTLE
      case AppearanceMaterialLevel.SMOOTH:
        return hdsMaterial.MaterialLevel.SMOOTH
      default:
        return hdsMaterial.MaterialLevel.ADAPTIVE
    }
  }

  private async openLoginAfterUpdate(): Promise<void> {
    this.getUIContext().getPromptAction().showToast({ message: '修改成功，请重新登录' })
    await this.getUIContext().getRouter().pushUrl({ url: 'pages/Login' })
  }

  private async openLogin(): Promise<void> {
    if (this.configReloading) {
      return
    }
    try {
      await this.getUIContext().getRouter().pushUrl({ url: 'pages/Login' })
    } catch (error) {
      this.liveStatus = '暂时无法打开登录页面。'
    }
  }

  private async openScanner(): Promise<void> {
    if (this.configReloading) {
      return
    }
    try {
      await this.getUIContext().getRouter().pushUrl({ url: 'pages/Scanner' })
    } catch (error) {
      this.liveStatus = '暂时无法打开扫码页面。'
    }
  }

  @Builder
  private BalanceCard() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          BalanceAmount({
            balance: this.balanceLabel, previous: this.previousBalance, waiting: this.settling, charge: this.charge,
            motion: this.theme.motion && this.pageVisible && this.activePage === HomePage.OPERATIONS &&
              !this.showingPage && !this.delayed
          })
          if (this.showTimer && this.hasCachedOrder && this.usageStartedAtMillis > 0) {
            Text('已用水 ' + this.formatUsageDuration(this.usageElapsedMillis)).fontSize(12).fontColor(this.ink())
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.wallet')).fontSize(21).fontColor([this.colors.onAccent])
        }.width(44).height(44).backgroundColor(this.colors.accent).accessibilityText('充值')
        .enabled(!this.busy && !this.configReloading).onClick(() => {
          this.triggerHaptic()
          this.openAlipayForRecharge()
        })
        Button({ type: ButtonType.Circle }) {
          if (this.refreshingBalance) {
            LoadingProgress().width(22).height(22).color(this.ink())
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(19).fontColor([this.ink()])
          }
        }.width(44).height(44).backgroundColor('#18' + this.ink().slice(1)).accessibilityText('刷新余额')
        .attributeModifier(new LightMaterial(this.appearanceMaterialType, true))
        .enabled(!this.refreshingBalance && !this.busy && !this.configReloading)
        .onClick(() => {
          this.triggerHaptic()
          this.refreshBalance(true)
        })
      }.width('100%').alignItems(VerticalAlign.Top)
      if (this.dual && this.signedIn) {
        ChoiceBar({ labels: ['使用码', '热水开关'], selected: this.codeActive() ? 0 : 1,
          firstDisabled: this.hasCachedOrder || this.busy,
          changed: (index: number) => this.selectMode(index === 0) })
      }
      if (this.codeActive()) {
        Row({ space: 8 }) {
          Text('无需蓝牙、定位或绑定热水器').fontSize(12).fontColor(this.colors.secondary).layoutWeight(1)
          Button('我的使用码').height(42).fontSize(13).fontWeight(FontWeight.Bold)
            .backgroundColor('#1A' + this.ink().slice(1)).fontColor(this.ink()).onClick(() => this.showPanel('使用码'))
        }.width('100%')
      } else {
        Text(this.displayStatus()).fontSize(10).fontColor(this.colors.primary)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 }).borderRadius(10).backgroundColor('#16' + this.ink().slice(1))
        Row({ space: 8 }) {
          Text('设备：' + (this.favoriteName || this.deviceName)).layoutWeight(1).fontSize(11).fontColor(this.colors.secondary)
          Button('切换设备').fontSize(12).height(36).fontColor(this.colors.softText).backgroundColor(this.colors.soft)
            .padding({ left: 12, right: 12 }).enabled(!this.busy).onClick(() => this.showPanel('热水器'))
        }.width('100%')
        Text('账号：' + this.userLabel).fontSize(11).fontColor(this.colors.secondary)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(this.theme.radius)
    .backgroundColor(this.colors.card)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { scale: this.theme.glass })
    .border({ width: 1, color: this.colors.border, radius: this.theme.radius })
    .attributeModifier(new LightMaterial(this.appearanceMaterialType))
  }

  private displayStatus(): string {
    if (!this.signedIn) return '登录后使用热水'
    if (!this.bound) return '请先绑定热水器'
    if (!this.busy && (this.liveStatus.startsWith('操作失败') || this.liveStatus.startsWith('刷新失败'))) {
      return this.liveStatus
    }
    if (this.delayed && this.settling && this.closeId) return '结算延迟，请稍后刷新余额'
    if (this.statusLabel === '当前没有缓存订单号，点击主按钮将尝试开热水。') return '热水已关闭'
    if (this.statusLabel === '已缓存订单号，点击主按钮将尝试关热水。') return '正在使用热水'
    return this.statusLabel
  }

  private codeActive(): boolean {
    return this.signedIn && this.dual && this.useCodeMode && !this.hasCachedOrder
  }

  private selectMode(code: boolean): void {
    if (code && (this.hasCachedOrder || this.busy)) return
    this.triggerHaptic()
    this.getUIContext().animateTo({ duration: this.theme.motion ? 260 : 0, curve: Curve.EaseOut }, () => {
      this.useCodeMode = code
    })
    this.store?.setOption('mode', code ? 'code' : 'heater', () => true)
  }

  private powerInk(): string {
    if (this.hasCachedOrder) return this.dark ? '#FFB4AB' : '#B3261E'
    return this.colors.softText
  }

  @Builder
  private PowerControl() {
    Stack() {
      Column().width(296).height(296).borderRadius(this.theme.powerCorner * 1.3)
        .backgroundColor(this.colors.outer)
      Column().width(266).height(266).borderRadius(this.theme.powerCorner * 1.3)
        .backgroundColor(this.colors.inner)
      if (this.busy) {
        WaterRing({ effect: this.theme.effect, ink: this.powerInk(), motion: this.theme.motion })
      }
      Button({ type: this.theme.powerCorner === 114 ? ButtonType.Circle : ButtonType.Normal }) {
        Column({ space: 8 }) {
          if (this.theme.palette >= 4 && this.theme.palette !== CUSTOM) {
            SymbolGlyph($r('sys.symbol.drop')).fontSize(28).fontColor([this.powerInk()])
          }
          Text(this.hasCachedOrder ? '关' : '开').fontSize(this.theme.palette === 6 ? 52 : 60)
            .fontWeight(this.theme.palette === 6 ? FontWeight.Lighter : FontWeight.Bold)
            .fontColor(this.powerInk())
        }
      }.width(228).height(228).borderRadius(this.theme.powerCorner)
      .backgroundColor(this.hasCachedOrder ? (this.dark ? '#542B2D' : '#FFE2DE') : this.colors.power)
      .border({ width: 2, color: (this.dark ? '#47' : '#29') + (this.hasCachedOrder ? this.colors.error : this.colors.accent).slice(1), radius: this.theme.powerCorner })
      .clip(true)
      .shadow({ radius: 24, color: '#45' + this.powerInk().slice(1), offsetY: 4 })
      .attributeModifier(new LightMaterial(this.appearanceMaterialType, true, '#18' + this.powerInk().slice(1)))
      .scale({ x: this.hasCachedOrder ? 0.96 : 1, y: this.hasCachedOrder ? 0.96 : 1 })
      .animation({ duration: this.theme.motion ? 320 : 0, curve: Curve.EaseOut })
      .enabled(!this.busy && !this.refreshingBalance && !this.configReloading)
      .accessibilityText(this.hasCachedOrder ? '关闭热水' : '开启热水')
      .onClick(() => {
        this.triggerHaptic(55)
        if (!this.signedIn) this.openLogin()
        else if (!this.bound) this.showPanel('热水器')
        else this.toggleHotWater()
      })
    }.width('100%').height(312)
  }

  @Builder
  private OperationsPage(): void {
    Column({ space: 18 }) {
      this.BalanceCard()
      if (this.codeActive()) {
        WaterServices({ kind: '浴室余位', preview: true, openBath: () => this.openPage('浴室与使用码'),
          login: () => this.openLogin() }).transition(TransitionEffect.OPACITY)
      } else {
        this.PowerControl()
      }
    }.width('100%').padding({ bottom: 110 + this.bottomSafeHeight })
  }

  private async setFeedback(key: string, value: boolean): Promise<void> {
    if (!this.store) return
    const clear = ConfigFlowBridge.getDataClearGeneration()
    if (key === 'notify' && value) {
      value = await WaterFeedback.enable(this.getUIContext().getHostContext() as common.UIAbilityContext)
      if (!value) this.getUIContext().getPromptAction().showToast({ message: '请在系统设置中允许通知' })
    }
    if (!ConfigFlowBridge.isDataClearGenerationCurrent(clear)) return
    if (key === 'haptic') this.haptics = value
    if (key === 'timer') this.showTimer = value
    if (key === 'notify') {
      this.notifications = value
      if (!value) WaterFeedback.cancel()
    }
    await this.store.setOption(key, value ? '1' : '0', () => ConfigFlowBridge.isDataClearGenerationCurrent(clear))
  }

  @Builder
  private Setting(label: string, key: string, enabled: boolean) {
    Row() {
      Text(label).layoutWeight(1).fontSize(16)
      Toggle({ type: ToggleType.Switch, isOn: enabled }).selectedColor(this.colors.accent)
        .onChange((value: boolean) => this.setFeedback(key, value))
    }.width('100%')
  }

  @Builder
  private ConfigPage(): void {
    Column({ space: 16 }) {
      Column({ space: 12 }) {
        Text('填写配置').fontSize(18).fontWeight(FontWeight.Bold).width('100%')
        Text('可在设置页登录以自动填写账号字段，也可以手动补全或扫码绑定设备。')
          .fontSize(13).fontColor(this.colors.secondary).width('100%')
        ConfigFieldInput({
          label: '项目 ID',
          description: 'projectId',
          text: $projectIdText,
          placeholder: 'projectId',
          inputType: InputType.NUMBER_PASSWORD,
          isSensitive: true,
        })
        ConfigFieldInput({
          label: '用户 ID',
          description: 'userId',
          text: $userIdText,
          placeholder: 'userId',
          inputType: InputType.NUMBER_PASSWORD,
          isSensitive: true,
        })
        ConfigFieldInput({
          label: '账户 ID',
          description: 'accountId',
          text: $accountIdText,
          placeholder: 'accountId',
          inputType: InputType.NUMBER_PASSWORD,
          isSensitive: true,
        })
        ConfigFieldInput({
          label: '登录凭据',
          description: 'loginCode',
          text: $loginCodeText,
          placeholder: 'loginCode',
          isSensitive: true,
        })
        ConfigFieldInput({
          label: '手机号',
          description: 'telephone',
          text: $telephoneText,
          placeholder: 'telephone',
          inputType: InputType.NUMBER_PASSWORD,
          isSensitive: true,
        })
        Row({ space: 10 }) {
          Column() {
            ConfigFieldInput({
              label: '设备序列号',
              description: 'snCode',
              text: $snCodeText,
              placeholder: 'snCode',
              isSensitive: true,
              onChange: (value: string) => {
                this.snCodeFormDirty = true
                this.snCodeEditGeneration++
              }
            })
          }
          .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.qrcode'))
              .fontSize(23)
              .fontColor([this.colors.primary])
          }
          .width(52)
          .height(52)
          .backgroundColor(this.colors.input)
          .enabled(!this.busy && !this.configReloading)
          .accessibilityText('扫描设备二维码')
          .onClick(() => this.openScanner())
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)

        Column({ space: 4 }) {
          Text('配置状态')
            .fontSize(12)
            .fontColor(this.colors.secondary)
          Text(this.configSummary)
            .fontSize(13)
            .fontColor(this.colors.secondary)
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(this.colors.input)

        Button('保存配置')
          .type(ButtonType.Capsule)
          .width('100%')
          .backgroundColor(this.colors.accent)
          .fontColor(this.colors.onAccent)
          .enabled(!this.busy && !this.configReloading && !this.configTransferBusy)
          .onClick(() => {
            this.triggerHaptic(40)
             this.saveConfig().catch((error: Error) => {
               this.getUIContext().getPromptAction().showToast({ message: '保存失败，请确认已关水并完成结算' })
             })
           })
        Row({ space: 12 }) {
          Button('导出配置')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(this.colors.soft)
            .fontColor(this.colors.accent)
            .enabled(!this.busy && !this.configReloading && !this.configTransferBusy)
            .onClick(() => {
              this.triggerHaptic()
              this.exportConfigFile()
            })

          Button('导入配置')
            .layoutWeight(1)
            .type(ButtonType.Capsule)
            .backgroundColor(this.colors.soft)
            .fontColor(this.colors.accent)
            .enabled(!this.busy && !this.configReloading && !this.configTransferBusy)
            .onClick(() => {
              this.triggerHaptic()
              this.importConfigFile()
            })
        }
        .width('100%')
       }
      .padding(18)
      .borderRadius(this.theme.radius)
      .backgroundColor(this.colors.card)
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK, { scale: this.theme.glass })
      .border({
        width: 1,
        color: this.colors.border,
        style: BorderStyle.Solid
      })
      .shadow({
        radius: 16,
        color: $r('app.color.card_shadow'),
        offsetX: 0,
        offsetY: 2
      })
      .margin({ left: 2, right: 2, top: 2, bottom: 2 })

      Column({ space: 8 }) {
        Text('设备信息')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.primary)

        Text('系统信息')
          .fontSize(12)
          .fontColor(this.colors.secondary)
          .margin({ top: 4 })
        Text(this.systemInfoLabel)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
        Text('本机 Wi-Fi MAC')
          .fontSize(12)
          .fontColor(this.colors.secondary)
          .margin({ top: 8 })
        Text(this.macAddressLabel)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
      }
      .width('100%')
      .padding(18)
      .borderRadius(this.theme.radius)
      .backgroundColor(this.colors.card)
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK, { scale: this.theme.glass })
      .border({
        width: 1,
        color: this.colors.border,
        style: BorderStyle.Solid
      })
      .shadow({
        radius: 16,
        color: $r('app.color.card_shadow'),
        offsetX: 0,
        offsetY: 2
      })
      .margin({ left: 2, right: 2, top: 2, bottom: 2 })
    }
    .width('100%')
    .padding({ bottom: 96 + this.bottomSafeHeight })
  }

  private handlePageChange(index: number): void {
    if (index !== this.activePage) {
      this.triggerHaptic()
    }
    this.activePage = index
  }

  @Builder
  private Backdrop() {
    Stack() {
      Column().width('100%').height('100%')
        .linearGradient({ angle: 155, colors: [[this.colors.background, 0], [this.colors.background, 0.52],
          [this.colors.end, 1]] })
      if (this.theme.palette === CUSTOM && this.theme.image && this.hostContext) {
        Image('file://' + this.hostContext.filesDir + '/' + this.theme.image)
          .width('100%').height('100%').objectFit(ImageFit.Cover).blur(this.theme.blur)
          .scale({ x: this.theme.zoom, y: this.theme.zoom })
          .translate({ x: this.theme.x + '%', y: this.theme.y + '%' })
          .opacity(this.dark ? 0.66 : 0.91)
        Column().width('100%').height('100%').linearGradient({ angle: 180,
          colors: [[(this.dark ? '#94' : '#61') + this.colors.background.slice(1), 0], [Color.Transparent, 0.5],
            [(this.dark ? '#A3' : '#66') + this.colors.background.slice(1), 1]] })
      }
    }.width('100%').height('100%').clip(true).backgroundColor(this.colors.background)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .hitTestBehavior(HitTestMode.None)
  }

  onBackPress(): boolean {
    if (!this.showingPage) return false
    if (this.subpage === '消息' && this.messageDetail) {
      this.messageDetail = false
      return true
    }
    if (this.subpage === '主题' && this.editingTheme) {
      this.editingTheme = false
      return true
    }
    this.showingPage = false
    this.detailInbox = undefined
    this.messageKey = ''
    return true
  }

  @Builder
  private HomeTabs() {
    HdsTabs({ index: this.activePage }) {
      TabContent() {
        Column() {
          this.TopHeader()
          Scroll() {
            this.OperationsPage()
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .layoutWeight(1)
          .width('100%')
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
        .padding({ left: 20, right: 20 })
      }
        .tabBar(
          BottomTabBarStyle.of({
            normal: new SymbolGlyphModifier($r('sys.symbol.drop')).fontColor([this.colors.secondary]),
            selected: new SymbolGlyphModifier($r('sys.symbol.drop')).fontColor([this.colors.accent])
          }, '用水')
            .layoutMode(LayoutMode.VERTICAL)
            .verticalAlign(VerticalAlign.Center)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .iconStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
            .labelStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
        )

      TabContent() {
        Column() {
          this.TopHeader()
          Scroll() {
            if (this.activePage === HomePage.RECORDS) {
              ServerBills({ signedIn: this.signedIn, login: () => this.openLogin() })
            }
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .layoutWeight(1)
          .width('100%')
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
        .padding({ left: 20, right: 20 })
      }
        .tabBar(
          BottomTabBarStyle.of({
            normal: new SymbolGlyphModifier($r('sys.symbol.list_square_bill')).fontColor([this.colors.secondary]),
            selected: new SymbolGlyphModifier($r('sys.symbol.list_square_bill')).fontColor([this.colors.accent])
          }, '账单')
            .layoutMode(LayoutMode.VERTICAL)
            .verticalAlign(VerticalAlign.Center)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .iconStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
            .labelStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
        )

      TabContent() {
        Column() {
          this.TopHeader()
          Scroll() {
            SettingsPanel({
              signedIn: this.signedIn, account: this.accountName, school: this.school, dual: this.dual,
              locked: this.busy || this.refreshingBalance || this.configReloading,
              aboutVisible: $aboutVisible, action: (name: string) => this.settingsAction(name),
              modeChanged: (enabled: boolean) => {
                this.dual = enabled
                this.store?.setOption('dual', enabled ? '1' : '0', () => true)
              },
              feedbackSettings: this.FeedbackSettings
            })
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .layoutWeight(1)
          .width('100%')
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
        .padding({ left: 20, right: 20 })
      }
        .tabBar(
          BottomTabBarStyle.of({
            normal: new SymbolGlyphModifier($r('sys.symbol.gearshape')).fontColor([this.colors.secondary]),
            selected: new SymbolGlyphModifier($r('sys.symbol.gearshape')).fontColor([this.colors.accent])
          }, '设置')
            .layoutMode(LayoutMode.VERTICAL)
            .verticalAlign(VerticalAlign.Center)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .iconStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
            .labelStyle({
              selectedColor: this.ink(),
              unselectedColor: this.colors.secondary
            })
        )
    }
    .bindSheet($$this.presenting, this.Panel(), {
      backgroundColor: this.colors.overlay,
      height: this.panel === '余额充值' ? SheetSize.MEDIUM : SheetSize.LARGE, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      title: { title: this.panel === '余额充值' ? '账户充值' : this.panel === '热水器' ? '切换设备' : this.panel }, showClose: true, dragBar: true
    })
    .vertical(false)
    .barPosition(BarPosition.End)
    .barMode(BarMode.Fixed)
    .barHeight(56)
    .barOverlap(true)
    .blurStrategy(BlurStrategy.ENABLE)
    .divider({ mode: DividerMode.NONE })
    .barFloatingStyle({
      barWidth: { smallWidth: 292, mediumWidth: 360, largeWidth: 378 },
      barSideMargin: 20,
      barBottomMargin: Math.max(22, this.bottomSafeHeight + 8),
      lightColor: this.colors.accent,
      gradientMask: {
        maskColor: this.colors.background,
        maskHeight: 92
      },
      systemMaterialEffect: {
        materialType: this.resolveBottomMaterialType(),
        materialLevel: this.resolveBottomMaterialLevel()
      },
      thermoCtrl: true,
      barOpacity: 0.96
    })
    .animationDuration(300)
    .onChange((index: number) => {
      this.handlePageChange(index)
    })
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .enabled(!this.showingPage)
    .visibility(this.showingPage ? Visibility.Hidden : Visibility.Visible)
  }

  build() {
    WithTheme({ theme: this.colors.nativeTheme() }) {
      Stack() {
        if (!this.showingPage || this.subpage !== '消息') {
          this.Backdrop()
        }
        this.HomeTabs()
        if (this.showingPage) {
          this.Subpage()
        }
      }.width('100%').height('100%').backgroundColor(this.colors.background)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
  }
}
