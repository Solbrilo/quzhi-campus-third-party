import { deviceInfo } from '@kit.BasicServicesKit'
import { AnonymousActivity } from '../common/AnonymousActivity'
import { RecentDiagnostics } from '../common/RecentDiagnostics'
import bundleManager from '@ohos.bundle.bundleManager'
import { WaterFeedback, FormState } from '../common/WaterFeedback'
import { PaletteColors, Theme } from '../common/Theme'
import { DEFAULT_WATER_PRICE } from '../common/CampusData'
import type common from '@ohos.app.ability.common'
import { ConfigurationConstant, Want } from '@kit.AbilityKit'
import { OpenSource } from '../components/OpenSource'
import { ChoiceBar, PageHeading } from '../components/NativeControls'
import { LightMaterial, PanelMaterial } from '../common/LightMaterial'
import { hdsMaterial } from '@kit.UIDesignKit'
import {
  DownloadProgress,
  GiteeUpdateRepository,
  HarmonyReleaseLog,
  HarmonyUpdateInfo,
  UpdateDownload,
  ReleaseLogFetchResult,
  UpdateCheckState
} from '../common/AppUpdate'
import {
  AppAppearance,
  AppAppearanceStore,
  AppearanceMaterialLevel,
  AppearanceMaterialType,
  AppearanceThemeMode,
  publishAppearance
} from '../common/AppAppearance'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'
import {
  FeedbackCategory,
  FeedbackClient,
  FeedbackSubmitResult,
  FeedbackSubmitState
} from '../common/FeedbackClient'
import { FeedbackHistoryEntry, FeedbackHistoryStore } from '../common/FeedbackHistoryStore'
import { HotWaterStore } from '../common/HotWaterStore'
import { OnboardingStore } from '../common/OnboardingStore'

const PROJECT_REPOSITORY_URL: string = 'https://gitee.com/Solbrilo/quzhi-campus-third-party'
const SOLBRILO_URL: string = 'https://gitee.com/Solbrilo'
const NCYOIGG_URL: string = 'https://gitee.com/NCYOIGG'
const SOLBRILO_AVATAR_URL: string =
  'https://foruda.gitee.com/avatar/1746673105091619288/15502997_solbrilo_1746673105.png'
const NCYOIGG_AVATAR_URL: string =
  'https://foruda.gitee.com/avatar/1787055328183752892/14964913_lazyoigg_1787055328.png'

enum MoreScreen {
  HOME = 0,
  FEEDBACK = 1,
  PRIVACY = 2,
  CREDITS = 3,
  OPEN_SOURCE,
  CLEAR,
  THEME,
  FEATURES,
  CONFIG
}

@CustomDialog
@Component
struct FeedbackHistoryDialog {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  controller?: CustomDialogController
  entries: FeedbackHistoryEntry[] = []
  onClose: () => void = () => {
  }

  private categoryLabel(category: string): string {
    switch (category) {
      case FeedbackCategory.BUG:
        return '功能问题'
      case FeedbackCategory.SUGGESTION:
        return '功能建议'
      case FeedbackCategory.EXPERIENCE:
        return '使用体验'
      default:
        return '其他'
    }
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text('历史反馈')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.primary)
          .layoutWeight(1)
        Button('关闭')
          .height(36)
          .type(ButtonType.Capsule)
          .backgroundColor(this.colors.soft)
          .fontColor(this.colors.accent)
          .onClick(() => {
            this.getDialogController()?.close()
            this.onClose()
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.entries.length === 0) {
        Text('暂时没有已成功提交的反馈。')
          .fontSize(14)
          .fontColor(this.colors.secondary)
          .width('100%')
          .padding({ top: 24, bottom: 24 })
          .textAlign(TextAlign.Center)
      } else {
        Scroll() {
          Column({ space: 10 }) {
            ForEach(this.entries, (entry: FeedbackHistoryEntry) => {
              Column({ space: 6 }) {
                Text(FeedbackHistoryStore.formatTimestamp(entry.submittedAtMillis))
                  .fontSize(12)
                  .fontColor(this.colors.secondary)
                Text(`编号：${entry.feedbackId}`)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.primary)
                Text(`类型：${this.categoryLabel(entry.category)}`)
                  .fontSize(13)
                  .fontColor(this.colors.secondary)
                Text(`邮箱：${FeedbackHistoryStore.maskEmail(entry.email)}`)
                  .fontSize(13)
                  .fontColor(this.colors.secondary)
                Text(`内容：${entry.message}`)
                  .fontSize(13)
                  .fontColor(this.colors.primary)
              }
              .width('100%')
              .padding(12)
              .borderRadius(14)
              .backgroundColor(this.colors.input)
              .border({ width: 0.5, color: $r('app.color.input_border'), style: BorderStyle.Solid })
            }, (entry: FeedbackHistoryEntry) => entry.feedbackId)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('88%')
    .height('72%')
    .padding(20)
    .borderRadius(24)
    .backgroundColor(this.colors.card)
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })
  }
}

@CustomDialog
@Component
struct UpdateLogDialog {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  controller?: CustomDialogController
  entries: HarmonyReleaseLog[] = []
  currentVersionName: string = ''
  errorLabel: string = ''
  onClose: () => void = () => {
  }
  onRetry: () => void = () => {
  }
  @State expandedVersionNames: string[] = []
  @State initialExpansionResolved: boolean = false

  aboutToAppear(): void {
    if (this.initialExpansionResolved) {
      return
    }
    this.initialExpansionResolved = true
    // The repository sorts entries newest first. Prefer that entry so a stale installed
    // package cannot hide a newer release behind its own expanded item.
    let preferredVersion = ''
    if (this.entries.length > 0) {
      preferredVersion = this.entries[0].versionName
    }
    if (preferredVersion.length > 0) {
      this.expandedVersionNames = [preferredVersion]
    }
  }

  private isExpanded(versionName: string): boolean {
    return this.expandedVersionNames.indexOf(versionName) >= 0
  }

  private toggleVersion(versionName: string): void {
    const next: string[] = []
    const wasExpanded = this.isExpanded(versionName)
    for (let index = 0; index < this.expandedVersionNames.length; index++) {
      const item = this.expandedVersionNames[index]
      if (item !== versionName) {
        next.push(item)
      }
    }
    if (!wasExpanded) {
      next.push(versionName)
    }
    this.expandedVersionNames = next
  }

  private formatReleasedAt(value: string): string {
    const normalized = value.trim()
    if (normalized.length < 10) {
      return ''
    }
    return normalized.substring(0, 10)
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text('更新日志')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.primary)
          .layoutWeight(1)
        Button('关闭')
          .height(36)
          .type(ButtonType.Capsule)
          .backgroundColor(this.colors.soft)
          .fontColor(this.colors.accent)
          .onClick(() => {
            this.getDialogController()?.close()
            this.onClose()
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.errorLabel.length > 0) {
        Column({ space: 14 }) {
          Text(this.errorLabel)
            .fontSize(14)
            .lineHeight(21)
            .fontColor(this.colors.error)
            .width('100%')
          Button('重试')
            .width('100%')
            .type(ButtonType.Capsule)
            .backgroundColor(this.colors.soft)
            .fontColor(this.colors.accent)
            .onClick(() => {
              this.getDialogController()?.close()
              this.onClose()
              this.onRetry()
            })
        }
        .width('100%')
        .padding({ top: 24, bottom: 24 })
      } else if (this.entries.length === 0) {
        Text('暂时没有可显示的更新日志。')
          .fontSize(14)
          .fontColor(this.colors.secondary)
          .width('100%')
          .padding({ top: 24, bottom: 24 })
          .textAlign(TextAlign.Center)
      } else {
        Text('点击版本可展开查看详细更新内容。')
          .fontSize(12)
          .fontColor(this.colors.secondary)
          .width('100%')
        Scroll() {
          Column({ space: 10 }) {
            ForEach(this.entries, (entry: HarmonyReleaseLog) => {
              Column({ space: 0 }) {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: 10 }) {
                    Column({ space: 3 }) {
                      Text(`v${entry.versionName}`)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors.primary)
                      if (this.formatReleasedAt(entry.releasedAt).length > 0) {
                        Text(this.formatReleasedAt(entry.releasedAt))
                          .fontSize(12)
                          .fontColor(this.colors.secondary)
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    SymbolGlyph($r('sys.symbol.chevron_backward'))
                      .fontSize(18)
                      .fontColor([this.colors.secondary])
                      .rotate({
                        angle: this.isExpanded(entry.versionName) ? 270 : 180,
                        centerX: '50%',
                        centerY: '50%'
                      })
                      .animation({ duration: 180, curve: Curve.EaseInOut })
                  }
                  .width('100%')
                  .padding(12)
                }
                .width('100%')
                .padding(0)
                .backgroundColor(Color.Transparent)
                .borderRadius(0)
                .stateEffect(true)
                .onClick(() => {
                  this.toggleVersion(entry.versionName)
                })

                if (this.isExpanded(entry.versionName)) {
                  Column() {
                    Divider()
                      .width('100%')
                      .color($r('app.color.input_border'))
                      .strokeWidth(0.5)
                    Text(entry.releaseNotes.length > 0 ? entry.releaseNotes : '暂无更新说明。')
                      .fontSize(13)
                      .lineHeight(20)
                      .fontColor(this.colors.secondary)
                      .width('100%')
                      .padding(12)
                  }
                  .width('100%')
                  .transition(
                    TransitionEffect.OPACITY
                      .combine(TransitionEffect.translate({ x: 0, y: -6 }))
                      .animation({ duration: 180, curve: Curve.EaseOut })
                  )
                }
              }
              .width('100%')
              .clip(true)
              .borderRadius(14)
              .backgroundColor(this.colors.input)
              .border({ width: 0.5, color: $r('app.color.input_border'), style: BorderStyle.Solid })
            }, (entry: HarmonyReleaseLog) => entry.versionName)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('88%')
    .height('72%')
    .padding(20)
    .borderRadius(24)
    .backgroundColor(this.colors.card)
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })
  }
}

@Component
export struct SettingsPanel {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop account: string
  @Prop school: string
  @Prop signedIn: boolean
  @Prop locked: boolean
  @Prop dual: boolean
  @Link aboutVisible: boolean
  @BuilderParam feedbackSettings: () => void
  action: (name: string) => void = () => {}
  modeChanged: (value: boolean) => void = () => {}
  @State secondary: boolean = false
  private pendingSecondary: boolean = false
  @State collapsed: number[] = []
  private updateRepository: GiteeUpdateRepository = new GiteeUpdateRepository()
  private feedbackClient: FeedbackClient = new FeedbackClient()
  private appearanceStore?: AppAppearanceStore
  private hotWaterStore?: HotWaterStore
  private onboardingStore?: OnboardingStore
  private feedbackHistoryStore?: FeedbackHistoryStore
  private feedbackHistoryDialogController?: CustomDialogController
  private updateLogDialogController?: CustomDialogController
  private feedbackRequestGeneration: number = 0
  private updateLogRequestGeneration: number = 0
  private appearanceWriteGeneration: number = 0
  private appearanceSaveChain: Promise<void> = Promise.resolve()

  @State screen: MoreScreen = MoreScreen.HOME
  @State currentVersionLabel: string = ''
  @State checkingUpdate: boolean = false
  @State loadingUpdateLogs: boolean = false
  @State updateCheckState: UpdateCheckState = UpdateCheckState.IDLE
  @State updateStatusLabel: string = '通过 Gitee 已发行版本检查新版本。'
  @State update: HarmonyUpdateInfo = new HarmonyUpdateInfo()
  @State downloading: boolean = false
  @State saving: boolean = false
  @State downloadStatus: string = ''
  @State savedPackageName: string | null = null
  @State downloadProgress: DownloadProgress = new DownloadProgress()
  private download?: UpdateDownload
  private updateGeneration: number = 0
  @State themeMode: string = AppearanceThemeMode.SYSTEM
  @State materialType: string = AppearanceMaterialType.ADAPTIVE
  @State materialLevel: string = AppearanceMaterialLevel.ADAPTIVE
  @State immersiveMaterialSupported: boolean = false
  @State feedbackCategory: string = FeedbackCategory.BUG
  @State includeDiagnostics: boolean = false
  @State feedbackEmail: string = ''
  @State feedbackMessage: string = ''
  @State feedbackEmailErrorLabel: string = ''
  @State feedbackErrorLabel: string = ''
  @State feedbackStatusLabel: string = ''
  @State feedbackReceiptId: string = ''
  @State submittingFeedback: boolean = false
  @State feedbackHistory: FeedbackHistoryEntry[] = []
  @StorageProp('statusBarHeight') statusBarHeight: number = 0
  @State clearingAllInformation: boolean = false

  aboutToAppear(): void {
    this.immersiveMaterialSupported = this.supportsImmersiveMaterial()
    const context = this.getUIContext().getHostContext() as common.Context
    this.hotWaterStore = new HotWaterStore(context)
    this.onboardingStore = new OnboardingStore(context)
    this.loadCurrentVersion()
    this.loadAppearance()
    this.loadFeedbackHistory()
  }

  aboutToDisappear(): void {
    this.stopUpdate()
    this.feedbackRequestGeneration++
    this.updateLogRequestGeneration++
    this.feedbackClient.cancelActiveRequest()
    this.feedbackHistoryDialogController?.close()
    this.feedbackHistoryDialogController = undefined
    this.updateLogDialogController?.close()
    this.updateLogDialogController = undefined
  }

  private async initialize(): Promise<void> {
    const generation = this.updateGeneration
    await this.loadCurrentVersion()
    if (generation === this.updateGeneration && this.aboutVisible) this.checkForUpdates()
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

  private async checkForUpdates(): Promise<void> {
    if (this.downloading || this.saving) return
    const generation = ++this.updateGeneration
    this.checkingUpdate = true
    this.updateStatusLabel = '正在检查更新…'
    this.updateCheckState = UpdateCheckState.IDLE
    this.downloadStatus = ''
    this.savedPackageName = null
    this.update = new HarmonyUpdateInfo()
    try {
      const result = await this.updateRepository.check(this.currentVersionLabel)
      if (generation !== this.updateGeneration) return
      this.updateCheckState = result.state
      this.updateStatusLabel = result.message
      if (result.update) {
        this.update = result.update
      }
    } catch (error) {
      if (generation !== this.updateGeneration) return
      this.updateCheckState = UpdateCheckState.FAILED
      this.updateStatusLabel = '检查更新失败，请检查网络后重试。'
    } finally {
      if (generation === this.updateGeneration) this.checkingUpdate = false
    }
  }

  private stopUpdate(): void {
    this.updateGeneration++
    this.checkingUpdate = false
    this.download?.cancel()
    this.download = undefined
    this.downloading = false
    this.saving = false
    this.downloadProgress = new DownloadProgress()
    this.downloadStatus = ''
    this.savedPackageName = null
  }

  private showInstallGuide(): void {
    if (!this.aboutVisible || this.savedPackageName === null) return
    const file = this.savedPackageName ? '「' + this.savedPackageName + '」' : '刚保存的 .hap 文件'
    try {
      this.getUIContext().showAlertDialog({
        title: '如何更新沐芳',
        message: '1. 打开 HAP Store，选择「本地安装包」。\n\n' +
          '2. 进入刚才选择的保存位置，选中' + file + '。\n\n' +
          '3. 使用与当前版本相同的签名，按提示完成签名和安装。',
        confirm: { value: '知道了', fontColor: this.colors.accent, action: () => {} }
      })
    } catch (error) {
      // The guide can be opened again from the About sheet after the picker closes.
    }
  }

  private async downloadUpdate(): Promise<void> {
    if (this.saving || this.checkingUpdate || !this.update.packageUrl) return
    if (this.downloading) {
      this.stopUpdate()
      this.downloadStatus = '已取消下载。'
      return
    }
    const task = new UpdateDownload()
    this.download = task
    this.downloading = true
    this.downloadProgress = new DownloadProgress()
    this.downloadStatus = ''
    this.savedPackageName = null
    try {
      const data = await task.fetch(this.update, (progress: DownloadProgress) => {
        if (this.download === task && this.aboutVisible && this.downloading) this.downloadProgress = progress
      })
      if (this.download !== task || !this.aboutVisible) return
      this.downloading = false
      this.saving = true
      this.downloadStatus = '请选择保存位置并保留 .hap 后缀。'
      const name = await task.save(this.getUIContext().getHostContext() as common.Context, this.update.versionName, data)
      if (this.download !== task || !this.aboutVisible) return
      this.savedPackageName = name
      this.downloadStatus = name === null ? '已取消保存。' : '已保存安装包，请打开 HAP Store 签名安装。'
      if (name !== null) this.showInstallGuide()
    } catch (error) {
      if (this.download === task) {
        this.downloadStatus = this.saving ? '未能保存安装包，请重新选择可写位置。' : '未取得完整的鸿蒙安装包，请检查网络后重试。'
      }
    } finally {
      if (this.download === task) {
        this.download = undefined
        this.downloading = false
        this.saving = false
      }
    }
  }

  private async loadAppearance(): Promise<void> {
    const requestedGeneration = this.appearanceWriteGeneration
    try {
      const context = this.getUIContext().getHostContext() as common.Context
      this.appearanceStore = new AppAppearanceStore(context)
      const appearance = await this.appearanceStore.load()
      if (requestedGeneration !== this.appearanceWriteGeneration) {
        return
      }
      this.applyAppearanceState(appearance)
      publishAppearance(appearance)
    } catch (error) {
      // The app remains usable with the in-memory defaults when Preferences is unavailable.
    }
  }

  private applyAppearanceState(appearance: AppAppearance): void {
    this.themeMode = appearance.themeMode
    this.materialType = appearance.materialType === AppearanceMaterialType.IMMERSIVE &&
      !this.immersiveMaterialSupported
      ? AppearanceMaterialType.ADAPTIVE
      : appearance.materialType
    this.materialLevel = appearance.materialLevel
  }

  private persistAppearance(): void {
    const appearance = new AppAppearance()
    appearance.themeMode = this.themeMode
    appearance.materialType = this.materialType
    appearance.materialLevel = this.materialLevel
    const writeGeneration = ++this.appearanceWriteGeneration
    publishAppearance(appearance)
    this.applyApplicationColorMode(appearance.themeMode)
    this.appearanceSaveChain = this.appearanceSaveChain.then(async (): Promise<void> => {
      try {
        const context = this.getUIContext().getHostContext() as common.Context
        if (!this.appearanceStore) {
          this.appearanceStore = new AppAppearanceStore(context)
        }
        const savedAppearance = await this.appearanceStore.save(appearance)
        if (writeGeneration === this.appearanceWriteGeneration) {
          this.applyAppearanceState(savedAppearance)
          publishAppearance(savedAppearance)
        }
      } catch (error) {
        // Preferences failures should not undo an appearance change already applied for this session.
      }
    })
  }

  private updateThemeMode(themeMode: string): void {
    if (this.themeMode === themeMode) {
      return
    }
    this.themeMode = themeMode
    this.persistAppearance()
  }

  private updateMaterialType(materialType: string): void {
    if (materialType === AppearanceMaterialType.IMMERSIVE && !this.immersiveMaterialSupported) {
      return
    }
    if (this.materialType === materialType) {
      return
    }
    this.materialType = materialType
    this.persistAppearance()
  }

  private updateMaterialLevel(materialLevel: string): void {
    if (this.materialLevel === materialLevel) {
      return
    }
    this.materialLevel = materialLevel
    this.persistAppearance()
  }

  private selectThemeMode(index: number): void {
    const values = this.themeModeValues()
    if (index >= 0 && index < values.length) {
      this.updateThemeMode(values[index])
    }
  }

  private selectMaterialType(index: number): void {
    const values = this.materialTypeValues()
    if (index >= 0 && index < values.length) {
      this.updateMaterialType(values[index])
    }
  }

  private selectMaterialLevel(index: number): void {
    const values = this.materialLevelValues()
    if (index >= 0 && index < values.length) {
      this.updateMaterialLevel(values[index])
    }
  }

  private applyApplicationColorMode(themeMode: string): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      context.getApplicationContext().setColorMode(this.resolveColorMode(themeMode))
    } catch (error) {
      // Applying the system color mode is best-effort; AppStorage still updates the page state.
    }
  }

  private resolveColorMode(themeMode: string): ConfigurationConstant.ColorMode {
    if (themeMode === AppearanceThemeMode.DARK) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    }
    if (themeMode === AppearanceThemeMode.LIGHT) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
  }

  private supportsImmersiveMaterial(): boolean {
    try {
      const supportedTypes = hdsMaterial.getSystemMaterialTypes()
      return supportedTypes.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0
    } catch (error) {
      return false
    }
  }

  private openSecondaryPage(target: MoreScreen): void {
    if (target === MoreScreen.HOME) {
      this.aboutVisible = true
    } else if (target === MoreScreen.CLEAR) {
      if (!this.locked) this.confirmClearAllInformation()
    } else if (target === MoreScreen.THEME) {
      this.action('主题')
    } else {
      this.includeDiagnostics = false
      this.screen = target
      if (this.aboutVisible) {
        // Wait for the About sheet to close before opening another sheet or page.
        this.pendingSecondary = true
        this.aboutVisible = false
      } else {
        this.presentSecondary()
      }
    }
  }

  private presentSecondary(): void {
    if (this.screen === MoreScreen.FEATURES) this.action('这一版，更顺手')
    else if (this.screen === MoreScreen.CONFIG) this.action('配置')
    else this.secondary = true
  }

  private screenTitle(): string {
    switch (this.screen) {
      case MoreScreen.FEEDBACK:
        return '问题反馈'
      case MoreScreen.PRIVACY:
        return '隐私政策'
      case MoreScreen.OPEN_SOURCE:
        return '开源支持'
      case MoreScreen.CREDITS:
        return '制作者'
      default:
        return '更多'
    }
  }

  private async openExternalLink(uri: string): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: uri
      }
      await context.startAbility(want)
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法打开链接，请稍后再试。' })
    }
  }

  private async loadFeedbackHistory(): Promise<void> {
    try {
      if (!this.feedbackHistoryStore) {
        const context = this.getUIContext().getHostContext() as common.Context
        this.feedbackHistoryStore = new FeedbackHistoryStore(context)
      }
      this.feedbackHistory = await this.feedbackHistoryStore.load()
    } catch (error) {
      this.feedbackHistory = []
    }
  }

  private async saveFeedbackHistory(feedbackId: string, category: string, email: string,
    message: string): Promise<void> {
    if (!this.feedbackHistoryStore) {
      const context = this.getUIContext().getHostContext() as common.Context
      this.feedbackHistoryStore = new FeedbackHistoryStore(context)
    }
    const entry = new FeedbackHistoryEntry()
    entry.submittedAtMillis = Date.now()
    entry.feedbackId = feedbackId
    entry.category = category
    entry.email = email
    entry.message = message
    this.feedbackHistory = await this.feedbackHistoryStore.append(entry)
  }

  private confirmClearAllInformation(): void {
    if (this.submittingFeedback || this.clearingAllInformation) {
      return
    }
    AlertDialog.show({
      title: '清空所有信息',
      message: '将删除应用内保存的账号与设备配置、账单和操作记录、运行状态、反馈表单与反馈历史、外观设置及引导状态，且无法恢复。已提交到反馈服务的内容不会被撤回。',
      primaryButton: {
        value: '清空',
        action: () => {
          this.clearAllInformation()
        }
      },
      secondaryButton: {
        value: '取消',
        action: () => {
        }
      }
    })
  }

  private async clearAllInformation(): Promise<void> {
    if (this.clearingAllInformation) {
      return
    }
    this.clearingAllInformation = true
    this.stopUpdate()
    this.feedbackRequestGeneration++
    this.updateLogRequestGeneration++
    this.feedbackClient.cancelActiveRequest()
    try {
      const context = this.getUIContext().getHostContext() as common.Context
      if (!this.hotWaterStore) {
        this.hotWaterStore = new HotWaterStore(context)
      }
      if (!this.onboardingStore) {
        this.onboardingStore = new OnboardingStore(context)
      }
      if (!this.feedbackHistoryStore) {
        this.feedbackHistoryStore = new FeedbackHistoryStore(context)
      }
      if (!this.appearanceStore) {
        this.appearanceStore = new AppAppearanceStore(context)
      }
      // Invalidate stale store writers before waiting for unrelated appearance
      // persistence. The same generation is passed to clearAll below.
      const clearGeneration = ConfigFlowBridge.beginDataClear()
      AnonymousActivity.cancel()
      // Wait for a pending appearance write before deleting the store.
      await this.appearanceSaveChain
      const previousTheme = await Theme.load(this.hotWaterStore)
      await this.hotWaterStore.clearAll(clearGeneration)
      RecentDiagnostics.clear()
      await WaterFeedback.cancel()
      await WaterFeedback.cards(new FormState(), true)
      AppStorage.setOrCreate('waterTheme', new Theme())
      await Theme.clearImage(this.getUIContext().getHostContext() as common.Context, previousTheme.image)
      await this.feedbackHistoryStore.clear()
      await this.appearanceStore.clear()
      await this.onboardingStore.clear()

      const defaultAppearance = new AppAppearance()
      this.applyAppearanceState(defaultAppearance)
      publishAppearance(defaultAppearance)
      this.applyApplicationColorMode(AppearanceThemeMode.SYSTEM)
      ConfigFlowBridge.markDataCleared(clearGeneration)

      this.feedbackHistory = []
      this.feedbackEmail = ''
      this.feedbackMessage = ''
      this.feedbackCategory = FeedbackCategory.BUG
      this.feedbackEmailErrorLabel = ''
      this.feedbackErrorLabel = ''
      this.feedbackStatusLabel = ''
      this.feedbackReceiptId = ''
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/Onboarding' })
    } catch (error) {
      this.feedbackStatusLabel = '清空失败，请稍后重试。'
      this.feedbackReceiptId = ''
    } finally {
      this.clearingAllInformation = false
    }
  }

  private showFeedbackHistory(): void {
    this.feedbackHistoryDialogController?.close()
    const controller = new CustomDialogController({
      builder: FeedbackHistoryDialog({
        entries: this.feedbackHistory,
        onClose: () => {
          this.feedbackHistoryDialogController = undefined
        }
      }),
      cancel: () => {
        this.feedbackHistoryDialogController = undefined
      },
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true,
      maskColor: '#66000000'
    })
    this.feedbackHistoryDialogController = controller
    controller.open()
  }

  private async showUpdateLogs(): Promise<void> {
    if (this.loadingUpdateLogs) {
      return
    }
    const requestGeneration = ++this.updateLogRequestGeneration
    this.loadingUpdateLogs = true
    try {
      const result: ReleaseLogFetchResult = await this.updateRepository.listReleaseLogs()
      if (requestGeneration !== this.updateLogRequestGeneration) {
        return
      }
      this.openUpdateLogDialog(result.releases, result.success ? '' : result.message)
    } finally {
      if (requestGeneration === this.updateLogRequestGeneration) {
        this.loadingUpdateLogs = false
      }
    }
  }

  private openUpdateLogDialog(entries: HarmonyReleaseLog[], errorLabel: string): void {
    this.updateLogDialogController?.close()
    const controller = new CustomDialogController({
      builder: UpdateLogDialog({
        entries: entries,
        currentVersionName: this.currentVersionLabel,
        errorLabel: errorLabel,
        onClose: () => {
          this.updateLogDialogController = undefined
        },
        onRetry: () => {
          this.showUpdateLogs()
        }
      }),
      cancel: () => {
        this.updateLogDialogController = undefined
      },
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true,
      maskColor: '#66000000'
    })
    this.updateLogDialogController = controller
    controller.open()
  }

  private async submitFeedback(): Promise<void> {
    if (this.submittingFeedback) {
      return
    }
    const normalizedEmail = this.feedbackEmail.trim()
    const normalizedMessage = this.feedbackMessage.trim()
    const emailValidationMessage = FeedbackClient.emailValidationError(normalizedEmail)
    if (emailValidationMessage.length > 0) {
      this.feedbackEmailErrorLabel = emailValidationMessage
      this.feedbackErrorLabel = ''
      this.feedbackStatusLabel = ''
      this.feedbackReceiptId = ''
      return
    }
    const validationMessage = FeedbackClient.validationError(normalizedMessage)
    if (validationMessage.length > 0) {
      this.feedbackErrorLabel = validationMessage
      this.feedbackEmailErrorLabel = ''
      this.feedbackStatusLabel = ''
      this.feedbackReceiptId = ''
      return
    }
    const submittedCategory = this.feedbackCategory
    const requestGeneration = ++this.feedbackRequestGeneration
    this.submittingFeedback = true
    this.feedbackEmailErrorLabel = ''
    this.feedbackErrorLabel = ''
    this.feedbackStatusLabel = ''
    this.feedbackReceiptId = ''
    try {
      const diagnostics = this.includeDiagnostics ? RecentDiagnostics.snapshot(deviceInfo.sdkApiVersion) : undefined
      this.includeDiagnostics = false
      const result: FeedbackSubmitResult = await this.feedbackClient.submit(
        this.currentVersionLabel,
        submittedCategory,
        normalizedEmail,
        normalizedMessage,
        diagnostics
      )
      if (requestGeneration !== this.feedbackRequestGeneration) {
        return
      }
      if (result.state === FeedbackSubmitState.SUCCESS) {
        // A server receipt is final even when saving the local copy fails.
        this.feedbackReceiptId = result.feedbackId
        if (this.feedbackMessage.trim() === normalizedMessage && this.feedbackCategory === submittedCategory &&
          this.feedbackEmail.trim() === normalizedEmail) {
          this.feedbackMessage = ''
        }
        if (this.secondary && this.screen === MoreScreen.FEEDBACK) {
          try {
            this.getUIContext().showAlertDialog({
              title: '提交成功',
              message: '反馈编号：' + result.feedbackId,
              confirm: { value: '知道了', action: () => {} }
            })
          } catch (error) {
            // The inline receipt remains available while the page is being dismissed.
          }
        }
        try {
          await this.saveFeedbackHistory(result.feedbackId, submittedCategory, normalizedEmail, normalizedMessage)
        } catch (error) {
          if (requestGeneration === this.feedbackRequestGeneration) {
            this.feedbackStatusLabel = '本机未能保存历史记录，请复制上方编号，无需重复提交。'
          }
        }
      } else if (result.state === FeedbackSubmitState.RATE_LIMITED) {
        const waitHint = result.retryAfterSeconds >= 0
          ? `请等待 ${result.retryAfterSeconds} 秒后`
          : '请稍后'
        this.feedbackStatusLabel = `提交过于频繁，${waitHint}手动重试。反馈内容已保留。`
      } else if (result.state === FeedbackSubmitState.REJECTED) {
        this.feedbackErrorLabel = result.message
      } else {
        this.feedbackStatusLabel = result.message
      }
    } finally {
      if (requestGeneration === this.feedbackRequestGeneration) {
        this.submittingFeedback = false
      }
    }
  }

  private themeModeValues(): string[] {
    return [
      AppearanceThemeMode.SYSTEM,
      AppearanceThemeMode.LIGHT,
      AppearanceThemeMode.DARK
    ]
  }

  private themeModeIndex(): number {
    const index = this.themeModeValues().indexOf(this.themeMode)
    return index >= 0 ? index : 0
  }

  private materialTypeValues(): string[] {
    const values: string[] = [AppearanceMaterialType.ADAPTIVE]
    if (this.immersiveMaterialSupported) {
      values.push(AppearanceMaterialType.IMMERSIVE)
    }
    values.push(AppearanceMaterialType.NONE)
    return values
  }

  private materialTypeLabel(value: string): string {
    switch (value) {
      case AppearanceMaterialType.IMMERSIVE:
        return '沉浸'
      case AppearanceMaterialType.NONE:
        return '关闭'
      default:
        return '自适应'
    }
  }

  private materialTypeOptions(): SelectOption[] {
    const options: SelectOption[] = []
    const values = this.materialTypeValues()
    for (let index = 0; index < values.length; index++) {
      options.push({ value: this.materialTypeLabel(values[index]) })
    }
    return options
  }

  private materialTypeIndex(): number {
    const index = this.materialTypeValues().indexOf(this.materialType)
    return index >= 0 ? index : 0
  }

  private materialLevelValues(): string[] {
    return [
      AppearanceMaterialLevel.ADAPTIVE,
      AppearanceMaterialLevel.EXQUISITE,
      AppearanceMaterialLevel.GENTLE,
      AppearanceMaterialLevel.SMOOTH
    ]
  }

  private materialLevelOptions(): SelectOption[] {
    return [
      { value: '自适应' },
      { value: '精美' },
      { value: '轻柔' },
      { value: '流畅' }
    ]
  }

  private materialLevelLabel(): string {
    const labels: string[] = ['自适应', '精美', '轻柔', '流畅']
    const index = this.materialLevelValues().indexOf(this.materialLevel)
    return labels[index >= 0 ? index : 0]
  }

  private materialLevelIndex(): number {
    const index = this.materialLevelValues().indexOf(this.materialLevel)
    return index >= 0 ? index : 0
  }

  @Builder
  private navigationRow(icon: Resource, title: string, description: string, targetScreen: MoreScreen): void {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([this.colors.accent])
      }
      .width(38)
      .height(38)
      .borderRadius(13)
      .backgroundColor(this.colors.input)
      Column({ space: 4 }) {
        Text(title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
        Text(targetScreen === MoreScreen.THEME ? this.colors.name : description)
          .fontSize(12)
          .fontColor(this.colors.secondary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      SymbolGlyph($r('sys.symbol.chevron_backward'))
        .fontSize(18)
        .fontColor([this.colors.secondary])
        .rotate({ angle: 180, centerX: '50%', centerY: '50%' })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
    .onClick(() => {
      this.openSecondaryPage(targetScreen)
    })
  }

  @Builder
  private externalNavigationRow(icon: Resource, title: string, description: string, uri: string): void {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([this.colors.accent])
      }
      .width(38)
      .height(38)
      .borderRadius(13)
      .backgroundColor(this.colors.input)
      Column({ space: 4 }) {
        Text(title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
        Text(description)
          .fontSize(12)
          .fontColor(this.colors.secondary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      SymbolGlyph($r('sys.symbol.chevron_backward'))
        .fontSize(18)
        .fontColor([this.colors.secondary])
        .rotate({ angle: 180, centerX: '50%', centerY: '50%' })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
    .onClick(() => {
      this.openExternalLink(uri)
    })
  }

  @Builder
  private DownloadMeter(): void {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.downloadProgress.total > 0) {
          Text(this.downloadProgress.sizeLabel()).fontSize(13).fontColor(this.colors.secondary).layoutWeight(1)
          Text(this.downloadProgress.percent + '%').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.colors.accent)
        } else {
          LoadingProgress().width(18).height(18).color(this.colors.accent)
          Text(this.downloadProgress.received > 0 ? this.downloadProgress.sizeLabel() : '正在连接 Gitee…')
            .fontSize(13).fontColor(this.colors.secondary).layoutWeight(1)
        }
      }.width('100%')
      if (this.downloadProgress.total > 0) {
        Progress({ value: this.downloadProgress.percent, total: 100, type: ProgressType.Linear })
          .style({ strokeWidth: 7 }).width('100%')
          .color(this.colors.accent).backgroundColor(this.colors.soft)
          .accessibilityText('安装包下载进度 ' + this.downloadProgress.percent + '%')
      }
    }.width('100%')
  }

  @Builder
  private HomeContent(): void {
    Scroll() {
      Column({ space: 16 }) {
        Image($r('app.media.app_icon')).width(80).height(80).borderRadius(24)
        Text('沐芳').fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
        Text('Simplicity is the ultimate sophistication.').fontSize(12).fontColor(this.colors.secondary)
        Column({ space: 14 }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.info_circle')).fontSize(20).fontColor([this.colors.accent])
            Text('应用信息').fontSize(18).fontWeight(FontWeight.Bold)
          }.width('100%')
          Text(this.currentVersionLabel ? '当前版本 v' + this.currentVersionLabel : '正在读取当前版本…')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.accent)
          Row({ space: 12 }) {
            Text(this.updateStatusLabel)
              .fontSize(13)
              .fontColor(
                this.updateCheckState === UpdateCheckState.FAILED
                  ? this.colors.error
                  : (this.updateCheckState === UpdateCheckState.UPDATE_AVAILABLE
                    ? this.colors.accent
                    : this.colors.secondary)
              )
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.updateCheckState === UpdateCheckState.UPDATE_AVAILABLE) {
            if (this.savedPackageName !== null) {
              Row({ space: 10 }) {
                Button('重新下载').height(48).layoutWeight(1)
                  .fontColor(this.colors.accent).backgroundColor(this.colors.soft).onClick(() => this.downloadUpdate())
                Button('查看安装引导').height(48).layoutWeight(1.4)
                  .fontColor(this.colors.onAccent).backgroundColor(this.colors.accent).onClick(() => this.showInstallGuide())
              }.width('100%')
            } else {
              Button(this.downloading ? '取消下载' : this.saving ? '正在保存…' : '下载并保存安装包')
                .width('100%').height(48).fontColor(this.colors.onAccent).backgroundColor(this.colors.accent)
                .enabled(!this.saving).onClick(() => this.downloadUpdate())
            }
            if (this.downloading || this.saving) {
              this.DownloadMeter()
            }
            if (this.downloadStatus) {
              Row({ space: 8 }) {
                Text(this.downloadStatus).fontSize(13).fontColor(this.colors.secondary).layoutWeight(1)
              }.width('100%')
            }
            Text(this.update.releaseNotes.length > 0 ? this.update.releaseNotes : '暂无更新说明。')
              .fontSize(13)
              .fontColor(this.colors.secondary)
          }
          Button({ type: ButtonType.Normal }) {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.list_square_bill'))
                  .fontSize(19)
                  .fontColor([this.colors.accent])
              }
              .width(34)
              .height(34)
              .borderRadius(12)
              .backgroundColor(this.colors.input)
              Column({ space: 2 }) {
                Text(this.loadingUpdateLogs ? '正在加载更新日志...' : '更新日志')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.primary)
                Text('查看每个版本的更新内容')
                  .fontSize(12)
                  .fontColor(this.colors.secondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              SymbolGlyph($r('sys.symbol.chevron_backward'))
                .fontSize(18)
                .fontColor([this.colors.secondary])
                .rotate({ angle: 180, centerX: '50%', centerY: '50%' })
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          }
          .width('100%')
          .padding(0)
          .borderRadius(16)
          .backgroundColor(this.colors.input)
          .enabled(!this.loadingUpdateLogs)
          .stateEffect(true)
          .onClick(() => {
            this.showUpdateLogs()
          })

          this.navigationRow($r('sys.symbol.drop'), '查看新功能', '双模式、常用设备与关水扣款', MoreScreen.FEATURES)
          Button(this.checkingUpdate ? '正在检查...' : '检查更新').width('100%').height(48)
            .buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).enabled(!this.checkingUpdate && !this.downloading && !this.saving).onClick(() => this.checkForUpdates())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(18)
        .borderRadius(24)
        .backgroundColor(this.colors.card)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })

        Column({ space: 16 }) {
          this.navigationRow($r('sys.symbol.person_badge_gearshape'), '查看配置', '查看、编辑或导入导出账号与设备配置', MoreScreen.CONFIG)
          Divider()
          this.navigationRow(
            $r('sys.symbol.person_2'),
            '制作者',
            '参与开发与维护的成员',
            MoreScreen.CREDITS
          )
          this.externalNavigationRow(
            $r('sys.symbol.link'),
            '项目网站',
            '查看沐芳介绍与帮助',
            'https://nebularive.top/project-qzxy-hotwater.php'
          )
          this.navigationRow($r('sys.symbol.link'), '开源支持', '开源项目、作者与许可证', MoreScreen.OPEN_SOURCE)
          this.externalNavigationRow(
            $r('sys.symbol.link'),
            '项目仓库',
            '在 Gitee 查看源码与发布信息',
            PROJECT_REPOSITORY_URL
          )
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(18)
        .borderRadius(24)
        .backgroundColor(this.colors.card)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 30, bottom: 40 })
    }
    .scrollBar(BarState.Off)
    .height('100%')
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
    .transition(
      TransitionEffect.asymmetric(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 180, curve: Curve.EaseIn })
      )
    )
  }

  @Builder
  private FeedbackContent(): void {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 12 }) {
          Row() {
            Text('向我们反馈')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.primary)
              .layoutWeight(1)
            Button('查看历史反馈')
              .height(36)
              .type(ButtonType.Capsule)
              .backgroundColor(this.colors.soft)
              .fontColor(this.colors.accent)
              .enabled(!this.submittingFeedback)
              .onClick(() => {
                this.showFeedbackHistory()
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          Text('请选择类型')
            .fontSize(12)
            .fontColor(this.colors.secondary)
          Row({ space: 8 }) {
            this.feedbackCategoryButton(FeedbackCategory.BUG, '功能问题')
            this.feedbackCategoryButton(FeedbackCategory.SUGGESTION, '功能建议')
          }
          .width('100%')
          Row({ space: 8 }) {
            this.feedbackCategoryButton(FeedbackCategory.EXPERIENCE, '使用体验')
            this.feedbackCategoryButton(FeedbackCategory.OTHER, '其他')
          }
          .width('100%')
          Text('联系邮箱（必填）')
            .fontSize(12)
            .fontColor(
              this.feedbackEmailErrorLabel.length > 0
                ? this.colors.error
                : this.colors.secondary
            )
          TextInput({
            text: this.feedbackEmail,
            placeholder: 'name@example.com'
          })
            .width('100%')
            .height(48)
            .maxLength(254)
            .type(InputType.Email)
            .enabled(!this.submittingFeedback)
            .fontSize(15)
            .fontColor(this.colors.primary)
            .placeholderColor(this.colors.secondary)
            .backgroundColor(this.colors.input)
            .borderRadius(16)
            .border({
              width: this.feedbackEmailErrorLabel.length > 0 ? 1 : 0.5,
              color: this.feedbackEmailErrorLabel.length > 0
                ? this.colors.error
                : $r('app.color.input_border'),
              style: BorderStyle.Solid
            })
            .onChange((value: string) => {
              if (value === this.feedbackEmail) return
              this.feedbackEmail = value
              this.feedbackEmailErrorLabel = ''
              this.feedbackStatusLabel = ''
              this.feedbackReceiptId = ''
            })
          if (this.feedbackEmailErrorLabel.length > 0) {
            Text(this.feedbackEmailErrorLabel)
              .fontSize(12)
              .fontColor(this.colors.error)
          }
          Text('反馈内容')
            .fontSize(12)
            .fontColor(
              this.feedbackErrorLabel.length > 0
                ? this.colors.error
                : this.colors.secondary
            )
          TextArea({
            text: this.feedbackMessage,
            placeholder: '请描述遇到的问题或建议（2-2000 字）'
          })
            .width('100%')
            .height(140)
            .maxLength(2000)
            .enabled(!this.submittingFeedback)
            .fontSize(15)
            .fontColor(this.colors.primary)
            .placeholderColor(this.colors.secondary)
            .backgroundColor(this.colors.input)
            .borderRadius(16)
            .border({
              width: this.feedbackErrorLabel.length > 0 ? 1 : 0.5,
              color: this.feedbackErrorLabel.length > 0
                ? this.colors.error
                : $r('app.color.input_border'),
              style: BorderStyle.Solid
            })
            .onChange((value: string) => {
              if (value === this.feedbackMessage) return
              if (FeedbackClient.countUnicodeCharacters(value) <= 2000) {
                this.feedbackMessage = value
                this.feedbackErrorLabel = ''
                this.feedbackStatusLabel = ''
                this.feedbackReceiptId = ''
              }
            })
          Row() {
            if (this.feedbackErrorLabel.length > 0) {
              Text(this.feedbackErrorLabel)
                .fontSize(12)
                .fontColor(this.colors.error)
                .layoutWeight(1)
            } else {
              Blank()
            }
            Text(`${FeedbackClient.countUnicodeCharacters(this.feedbackMessage)}/2000`)
              .fontSize(12)
              .fontColor(this.colors.secondary)
          }
          .width('100%')
          Text('联系邮箱仅用于跟进本次反馈。请勿填写账号、手机号、学号、校园卡号、密码或 Token。')
            .fontSize(12)
            .fontColor(this.colors.secondary)
          Row({ space: 12 }) {
            Column({ space: 5 }) {
              Text('附带最近日志').fontSize(15)
              Text('仅本次提交。含系统 API 级别、最近 15 分钟内最多 40 条操作、网络错误及结算结果，不含账号、设备码或请求内容。')
                .fontSize(12).fontColor(this.colors.secondary)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.includeDiagnostics }).selectedColor(this.colors.accent)
              .enabled(!this.submittingFeedback).onChange((enabled: boolean) => this.includeDiagnostics = enabled)
          }.width('100%')
          if (this.feedbackReceiptId.length > 0) {
            Column({ space: 6 }) {
              Text('提交成功').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.colors.success)
              Text('反馈编号').fontSize(12).fontColor(this.colors.secondary)
              Text(this.feedbackReceiptId).fontSize(15).fontColor(this.colors.primary)
                .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
            }.width('100%').padding(14).borderRadius(16).backgroundColor(this.colors.soft)
          }
          if (this.feedbackStatusLabel.length > 0) {
            Text(this.feedbackStatusLabel).fontSize(13).fontColor(this.colors.error)
          }
          Button(this.submittingFeedback ? '正在提交...' : '提交反馈')
            .width('100%')
            .type(ButtonType.Capsule)
            .backgroundColor(this.colors.soft)
            .fontColor(this.colors.accent)
            .enabled(!this.submittingFeedback)
            .onClick(() => {
              this.submitFeedback()
            })
        }
        .width('100%')
        .padding(18)
        .borderRadius(24)
        .backgroundColor(this.colors.card)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })

      }
      .width('100%')
      .padding({ bottom: 20 })
    }
    .scrollBar(BarState.Off)
    .layoutWeight(1)
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
    .transition(
      TransitionEffect.asymmetric(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 180, curve: Curve.EaseIn })
      )
    )
  }

  @Builder
  private PolicySection(title: string, text: string) {
    Column({ space: 6 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
      Text(text).fontSize(14).lineHeight(22).fontColor(this.colors.secondary)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private PrivacyContent(): void {
    Scroll() {
      Column({ space: 18 }) {
        Text('更新于 2026 年 12 月 23 日').fontSize(12).fontColor(this.colors.secondary)
        this.PolicySection('适用范围',
          '本政策适用于沐芳鸿蒙版。沐芳是第三方校园热水工具，连接趣智校园提供的服务。你可以跳过登录，查看设置和系统公告。查询个人账单、管理使用码和操作热水器需要登录。')
        this.PolicySection('账号与校园服务',
          '登录、修改密码或更换手机号时，沐芳向趣智校园发送完成验证所需的信息。密码和短信验证码仅用于当次验证，不写入本机存储。' +
          '登录后，沐芳在本机保存手机号、账号及学校标识、登录凭据和设备配置，以维持登录并查询余额、账单、浴室状态和校园消息。进入前台时可能自动同步余额和消息。')
        this.PolicySection('用水与账单',
          '开关水时，沐芳向趣智校园发送账号凭据、设备编号和相关订单信息。为恢复用水状态和显示本次扣款，本机保留必要的订单、用水时间和结算记录。关水后，系统可能在联网时安排后台任务核对结算。' +
          '账单页展示趣智校园返回的消费记录。水价按学校保存在本机，默认每升 ' + DEFAULT_WATER_PRICE +
          ' 元，可在账单页修改。水价仅用于估算用水量，实际扣款以校园账单为准。')
        this.PolicySection('充值与支付',
          '选择套餐并确认充值后，沐芳向趣智校园申请充值订单，将支付订单交给支付宝 SDK，并在支付返回后查询余额。支付宝按其隐私政策处理支付所需的订单、设备和网络信息。沐芳不收集支付密码。')
        this.PolicySection('设备与权限',
          '扫码配对时申请相机权限，搜索附近热水器时申请蓝牙权限。选择设备后，会向趣智校园发送设备编号或蓝牙地址以查询设备。你也可以手动配置设备。' +
          '应用使用网络连接服务，读取机型和系统版本，并在系统允许时读取本机 Wi-Fi MAC 地址，用于显示和补全配置。')
        this.PolicySection('通知、桌面卡片与主题',
          '开启通知或振动后，沐芳会提示用水操作结果。桌面卡片可显示余额和设备状态。你可以在系统设置中管理权限，在桌面移除卡片。选择背景图片时，应用将所选图片的副本保存在本机，不上传图片。')
        this.PolicySection('消息、公告与更新',
          '校园消息来自趣智校园，系统公告来自项目网站 nebularive.top。应用在前台定期同步消息，并按公告推送时间和校园新消息显示弹窗。本机保存已读、提醒和回复状态。提交公告回复时，项目网站会收到公告编号和版本、所选选项、填写的文字及该公告专用的随机标识，用于去重和汇总。回复不会自动附带校园账号或手机号。版本检查和更新记录来自 Gitee。选择下载后，应用从 Gitee 获取鸿蒙安装包，使用系统文件选择器将其保存到你指定的位置，由你手动安装。')
        this.PolicySection('匿名使用统计',
          '应用打开或返回前台时，会向 nebularive.top 发送北京时间的日期或月份、应用版本和随机标识，用于汇总日活、月活和版本分布。日标识与月标识相互独立，到期更换。统计不含校园账号、手机号、设备码、硬件标识、用水记录或消费金额。网络恢复时会重试。')
        this.PolicySection('问题反馈',
          '提交反馈时，沐芳向项目网站 nebularive.top 发送联系邮箱、反馈类型、正文、系统平台和应用版本，便于排查问题和回复。本机最多保留最近 ' +
          FeedbackHistoryStore.MAX_ENTRIES + ' 条成功提交的反馈，包括邮箱、正文、类型、编号和时间。请勿在反馈或公告回复中填写密码、使用码或登录凭据。')
        this.PolicySection('可选诊断日志',
          '操作事件只在本次运行的内存中暂存。仅当你为本次反馈开启“附带最近日志”时，才会随反馈发送系统 API 级别、最近 15 分钟内最多 40 条操作事件及相对时间，例如设备绑定、开关水、结算、网络错误和请求结果。日志不含账号、设备码、订单号、请求正文或异常原文。')
        this.PolicySection('配置文件与备份',
          '导入配置时，沐芳会读取你选择的文件。导出的配置文件含手机号、登录凭据和设备信息，请妥善保管，切勿分享。应用支持系统备份与恢复，备份由鸿蒙系统设置管理。')
        this.PolicySection('删除数据与联系我们',
          '退出登录会移除本机登录凭据、当前设备绑定和用水记录，保留显示偏好。要删除本机账号、设备、结算记录、消息状态、匿名统计标识、反馈历史及主题等数据，请在设置中选择“清空所有信息”。' +
          '清空不会删除已导出的文件或已发送到服务端的数据。请自行删除导出文件。有关隐私或已提交反馈的删除请求，可通过“设置 → 问题反馈”联系项目维护者。校园账号和支付记录请联系相应服务方。')
      }.width('100%').alignItems(HorizontalAlign.Start).padding(18).borderRadius(this.colors.radius)
      .backgroundColor(this.colors.card).attributeModifier(new LightMaterial(this.materialType))
    }
    .scrollBar(BarState.Off)
    .layoutWeight(1)
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
    .transition(
      TransitionEffect.asymmetric(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 180, curve: Curve.EaseIn })
      )
    )
  }

  @Builder
  private creatorRow(name: string, uri: string, avatar: string): void {
    Row({ space: 14 }) {
      Image(avatar)
        .width(52)
        .height(52)
        .borderRadius(26)
      Column({ space: 4 }) {
        Text(name)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
        Text(uri)
          .fontSize(12)
          .fontColor(this.colors.accent)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text('›')
        .fontSize(26)
        .fontColor(this.colors.secondary)
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor(this.colors.input)
    .onClick(() => {
      this.openExternalLink(uri)
    })
  }

  @Builder
  private CreditsContent(): void {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 14 }) {
          Text('制作者')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.primary)
          Text('感谢每一位参与应用开发与维护的人。')
            .fontSize(14)
            .fontColor(this.colors.secondary)
          this.creatorRow('Solbrilo', SOLBRILO_URL, SOLBRILO_AVATAR_URL)
          this.creatorRow('NCYOIGG', NCYOIGG_URL, NCYOIGG_AVATAR_URL)
        }
        .width('100%')
        .padding(18)
        .borderRadius(24)
        .backgroundColor(this.colors.card)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })
      }
      .width('100%')
      .padding({ bottom: 20 })
    }
    .scrollBar(BarState.Off)
    .layoutWeight(1)
    .width('100%')
    .edgeEffect(EdgeEffect.Spring)
    .transition(
      TransitionEffect.asymmetric(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 260, curve: Curve.EaseOut }),
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))
          .animation({ duration: 180, curve: Curve.EaseIn })
      )
    )
  }

  @Builder
  private feedbackCategoryButton(value: string, label: string): void {
    Button(label)
      .layoutWeight(1)
      .height(42)
      .type(ButtonType.Capsule)
      .backgroundColor(
        this.feedbackCategory === value
          ? this.colors.soft
          : this.colors.card
      )
      .fontColor(
        this.feedbackCategory === value
          ? this.colors.accent
          : this.colors.secondary
      )
      .border({
        width: this.feedbackCategory === value ? 1 : 0,
        color: this.colors.accent,
        style: BorderStyle.Solid
      })
      .enabled(!this.submittingFeedback)
      .onClick(() => {
        if (value === this.feedbackCategory) return
        this.feedbackCategory = value
        this.feedbackStatusLabel = ''
        this.feedbackReceiptId = ''
      })
  }

  @Builder
  private CardTitle(label: string, index: number) {
    Row() {
      Text(label).fontSize(18).fontWeight(FontWeight.Bold).layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_backward')).fontSize(15).fontColor([this.colors.secondary])
        .rotate({ angle: this.collapsed.includes(index) ? 180 : -90 })
    }.width('100%').onClick(() => {
      this.getUIContext().animateTo({ duration: 240, curve: Curve.EaseOut }, () => {
        this.collapsed = this.collapsed.includes(index) ? this.collapsed.filter((i: number) => i !== index) :
          this.collapsed.concat([index])
      })
    })
  }

  @Builder
  private Profile() {
    Column({ space: 14 }) {
      this.CardTitle('账户信息', 0)
      if (!this.collapsed.includes(0)) {
        Row({ space: 10 }) {
          Column({ space: 5 }) {
            Text(this.signedIn ? this.account || '校园账户' : '尚未登录').fontSize(21).fontWeight(FontWeight.Bold)
            Text(this.signedIn ? this.school || '学校信息暂不可用' : '登录后同步校园信息')
              .fontSize(13).fontColor(this.colors.secondary)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button(this.signedIn ? '退出登录' : '登录').height(48).borderRadius(18)
            .fontSize(13).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent)
            .enabled(!this.locked).onClick(() => this.action(this.signedIn ? '退出登录' : '登录'))
        }.width('100%')
        if (this.signedIn) {
          Divider()
          Row({ space: 10 }) {
            Button('修改密码').buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).fontSize(13)
              .height(44).borderRadius(16).layoutWeight(1).onClick(() => this.action('修改密码'))
            Button('更换手机号').buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).fontSize(13)
              .height(44).borderRadius(16).layoutWeight(1).onClick(() => this.action('更换手机号'))
          }.width('100%').enabled(!this.locked)
        }
      }
    }.width('100%').padding(18).attributeModifier(new PanelMaterial(this.materialType, this.colors))
  }

  @Builder
  private AppearanceCard() {
    Column({ space: 14 }) {
      this.CardTitle('显示与外观', 1)
      if (!this.collapsed.includes(1)) {
        Row({ space: 12 }) {
          Column({ space: 6 }) {
            Text('首页显示双模式').fontWeight(FontWeight.Bold).fontSize(16)
            Text('查看浴室与使用码').fontSize(14).fontColor(this.colors.accent).padding({ top: 6, bottom: 6 })
              .onClick(() => this.action('浴室与使用码'))
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.dual }).selectedColor(this.colors.accent)
            .onChange((enabled: boolean) => this.modeChanged(enabled))
        }.width('100%')
        Divider()
        this.navigationRow($r('sys.symbol.paintpalette'), '主题', '', MoreScreen.THEME)
        Divider()
        Row() {
          Text('沉浸光感').fontSize(16).fontWeight(FontWeight.Bold).layoutWeight(1)
          Select(this.materialTypeOptions()).selected(this.materialTypeIndex())
            .value(this.materialTypeLabel(this.materialTypeValues()[this.materialTypeIndex()]))
            .selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
            .onSelect((i: number) => this.selectMaterialType(i))
        }.width('100%')
        if (this.materialType !== AppearanceMaterialType.NONE) {
          Row() {
            Text('材质等级').fontSize(14).fontColor(this.colors.secondary).layoutWeight(1)
            Select(this.materialLevelOptions()).selected(this.materialLevelIndex()).value(this.materialLevelLabel())
              .selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
              .onSelect((i: number) => this.selectMaterialLevel(i))
          }.width('100%')
        }
        Divider()
        Text('深浅色模式').fontWeight(FontWeight.Bold).fontSize(16)
        Text('选择应用显示模式').fontSize(13).fontColor(this.colors.secondary)
        ChoiceBar({ labels: ['跟随系统', '浅色', '深色'], selected: this.themeModeIndex(),
          changed: (i: number) => this.selectThemeMode(i) })
      }
    }.width('100%').padding(18).alignItems(HorizontalAlign.Start).attributeModifier(new PanelMaterial(this.materialType, this.colors))
  }

  @Builder
  private MoreActions() {
    Column({ space: 12 }) {
      this.navigationRow($r('sys.symbol.list_square_bill'), '问题反馈', '提交建议、查看已提交记录', MoreScreen.FEEDBACK)
      Divider()
      this.navigationRow($r('sys.symbol.lock_shield'), '隐私政策', '了解信息处理方式', MoreScreen.PRIVACY)
      Divider()
      this.navigationRow($r('sys.symbol.trash'), '清空所有信息', '删除本机保存的全部用户数据', MoreScreen.CLEAR)
      Divider()
      this.navigationRow($r('sys.symbol.info_circle'), '关于应用', '版本、配置与项目支持', MoreScreen.HOME)
    }.width('100%').padding(18).attributeModifier(new PanelMaterial(this.materialType, this.colors))
    // Keep the full-screen destination separate from the About sheet host.
    .bindContentCover($$this.secondary, this.Secondary(), ModalTransition.DEFAULT)
  }

  @Builder
  private Secondary() {
    Column({ space: 18 }) {
      PageHeading({ title: this.screenTitle(), back: () => this.secondary = false })
      if (this.screen === MoreScreen.FEEDBACK) {
        this.FeedbackContent()
      } else if (this.screen === MoreScreen.PRIVACY) {
        this.PrivacyContent()
      } else if (this.screen === MoreScreen.OPEN_SOURCE) {
        OpenSource({ open: (url: string) => this.openExternalLink(url) }).layoutWeight(1)
      } else {
        this.CreditsContent()
      }
    }.width('100%').height('100%').backgroundColor(this.colors.background)
    .padding({ left: 20, right: 20, top: this.statusBarHeight + 16, bottom: 20 })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  build() {
    Column({ space: 16 }) {
      this.Profile()
      this.AppearanceCard()
      Column({ space: 14 }) {
        this.CardTitle('振动与通知', 2)
        if (!this.collapsed.includes(2)) {
          this.feedbackSettings()
        }
      }.width('100%').padding(18).attributeModifier(new PanelMaterial(this.materialType, this.colors))
      this.MoreActions()
    }.width('100%').padding({ bottom: 124 })
    .bindSheet($$this.aboutVisible, this.HomeContent(), {
      backgroundColor: this.colors.overlay,
      height: SheetSize.LARGE, detents: [SheetSize.MEDIUM, SheetSize.LARGE], showClose: true, dragBar: true,
      onAppear: () => this.initialize(),
      onDisappear: () => {
        this.stopUpdate()
        if (this.pendingSecondary) {
          this.pendingSecondary = false
          this.presentSecondary()
        }
      }
    })
  }
}
