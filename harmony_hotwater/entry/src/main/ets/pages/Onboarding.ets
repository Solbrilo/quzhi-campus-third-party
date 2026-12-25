import { PaletteColors } from '../common/Theme'
import { Devices } from '../components/Devices'
import { Highlights } from '../components/Highlights'
import { bundleManager, common } from '@kit.AbilityKit'
import { accessibility } from '@kit.AccessibilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { vibrator } from '@kit.SensorServiceKit'
import window from '@ohos.window'
import { DeviceScanner } from '../components/DeviceScanner'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'
import { HotWaterStore } from '../common/HotWaterStore'
import { OnboardingQuoteMotion } from '../common/OnboardingQuoteMotion'
import { OnboardingResumeGate, OnboardingResumeTarget } from '../common/OnboardingResumeGate'
import { OnboardingStore } from '../common/OnboardingStore'
import { QrCodeParser } from '../common/QrCodeParser'
import { LoginForm } from '../components/LoginForm'

enum OnboardingStage {
  QUOTE = 0,
  LOGIN = 1,
  SCANNER = 2,
  COMPLETE = 3
}

class BuildIdentity {
  versionCode: number = 0
  installTime: number = 0
}

@Entry
@Component
struct Onboarding {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  private store?: HotWaterStore
  private onboardingStore?: OnboardingStore
  private currentVersionCode: number = 0
  private currentInstallTime: number = 0
  private resumeTarget: OnboardingResumeTarget = OnboardingResumeTarget.LOGIN
  private initialStateLoadGeneration: number = 0
  private flowGeneration: number = 0
  private quoteAnimationGeneration: number = 0
  private quoteTimers: number[] = []
  private resumeQuoteOnShow: boolean = false
  private animationReduceSubscribed: boolean = false
  private animationReduceCallback: (enabled: boolean) => void = (enabled: boolean): void => {
    this.handleAnimationReduceStateChange(enabled)
  }
  private quoteOneText: string = '沐芳莫弹冠，'
  private quoteTwoText: string = '浴兰莫振衣。'

  @StorageProp('statusBarHeight') statusBarHeight: number = 0
  @StorageProp('bottomSafeHeight') bottomSafeHeight: number = 0
  @StorageProp('appearanceDark') @Watch('setupImmersiveWindow') dark: boolean = false
  @State stage: number = OnboardingStage.QUOTE
  @State pageVisible: boolean = true
  @State busy: boolean = false
  @State binding: boolean = false
  @State finishing: boolean = false
  @State scanVisible: boolean = false
  @State upgrade: boolean = false
  @State highlights: boolean = false
  @State version: string = ''
  @State initialStateLoaded: boolean = false
  @State finishStatus: string = ''
  @State manualSnCode: string = ''
  @State manualSnCodeError: string = ''
  @State animationReduceEnabled: boolean = false
  @State quoteOneOpacity: number = 0
  @State quoteOneTranslateY: number = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
  @State quoteTwoOpacity: number = 0
  @State quoteTwoTranslateY: number = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
  @State authorOpacity: number = 0
  @State authorTranslateY: number = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
  @State completeOpacity: number = 0
  @State completeScale: number = 0.9

  aboutToAppear(): void {
    this.pageVisible = true
    this.initialStateLoaded = false
    this.resumeTarget = OnboardingResumeTarget.LOGIN
    this.flowGeneration++
    const context = this.getUIContext().getHostContext() as common.Context
    this.store = new HotWaterStore(context)
    this.onboardingStore = new OnboardingStore(context)
    this.loadInitialState()
    this.prepareMotion()
    this.setupImmersiveWindow()
  }

  aboutToDisappear(): void {
    this.pageVisible = false
    this.initialStateLoadGeneration++
    this.flowGeneration++
    this.resumeQuoteOnShow = false
    this.busy = false
    this.binding = false
    this.finishing = false
    this.clearQuoteTimers()
    this.unsubscribeAnimationReduceStateChange()
  }

  onPageShow(): void {
    this.pageVisible = true
    this.flowGeneration++
    this.setupImmersiveWindow()
    const shouldResumeQuote = this.resumeQuoteOnShow && this.stage === OnboardingStage.QUOTE
    this.resumeQuoteOnShow = false
    if (shouldResumeQuote) {
      this.animateQuote()
    }
  }

  onPageHide(): void {
    this.resumeQuoteOnShow = this.stage === OnboardingStage.QUOTE
    this.pageVisible = false
    this.flowGeneration++
    this.busy = false
    this.binding = false
    this.finishing = false
    this.clearQuoteTimers()
  }

  onBackPress(): boolean {
    if (this.busy || this.binding || this.finishing) {
      return true
    }
    if (this.stage === OnboardingStage.LOGIN) {
      this.goToStage(OnboardingStage.QUOTE)
      return true
    }
    if (this.stage === OnboardingStage.SCANNER) {
      if (this.scanVisible) {
        this.scanVisible = false
        return true
      }
      this.goToStage(OnboardingStage.LOGIN)
      return true
    }
    if (this.stage === OnboardingStage.COMPLETE) {
      this.goToStage(OnboardingStage.SCANNER)
      return true
    }
    return false
  }

  private async setupImmersiveWindow(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const win = await window.getLastWindow(context)
      const dark = this.dark
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00FFFFFF',
        statusBarContentColor: dark ? '#F2F7FF' : '#11213B',
        navigationBarColor: '#00FFFFFF',
        navigationBarContentColor: dark ? '#F2F7FF' : '#11213B'
      })
    } catch (error) {
    }
  }

  private async loadInitialState(): Promise<void> {
    const loadGeneration = ++this.initialStateLoadGeneration
    try {
      const identity = await this.readCurrentBuildIdentity()
      if (loadGeneration !== this.initialStateLoadGeneration) {
        return
      }
      this.currentVersionCode = identity.versionCode
      this.currentInstallTime = identity.installTime
      this.upgrade = await this.onboardingStore?.isUpgrade(identity.installTime) ?? false
    } catch (error) {
      if (loadGeneration !== this.initialStateLoadGeneration) {
        return
      }
      this.currentVersionCode = 0
      this.currentInstallTime = 0
    }
    if (!this.store) {
      this.initialStateLoaded = true
      return
    }
    try {
      const config = await this.store.loadConfig()
      if (loadGeneration !== this.initialStateLoadGeneration) {
        return
      }
      this.resumeTarget = OnboardingResumeGate.resolve(config)
    } catch (error) {
      if (loadGeneration === this.initialStateLoadGeneration) {
        this.resumeTarget = OnboardingResumeTarget.LOGIN
      }
    } finally {
      if (loadGeneration === this.initialStateLoadGeneration) {
        this.initialStateLoaded = true
      }
    }
  }

  private startOnboarding(): void {
    if (!this.initialStateLoaded || this.busy || this.finishing || !this.pageVisible ||
      this.stage !== OnboardingStage.QUOTE) {
      return
    }
    if (this.resumeTarget === OnboardingResumeTarget.COMPLETE) {
      this.finishOnboarding()
      return
    }
    if (this.resumeTarget === OnboardingResumeTarget.SCANNER) {
      this.goToStage(OnboardingStage.SCANNER)
      return
    }
    this.goToStage(OnboardingStage.LOGIN)
  }

  private async readCurrentBuildIdentity(): Promise<BuildIdentity> {
    const bundleInfo = await bundleManager.getBundleInfoForSelf(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
    )
    this.version = bundleInfo.versionName
    const identity = new BuildIdentity()
    const versionCode = Number(bundleInfo.versionCode)
    const installTime = Number(bundleInfo.installTime)
    identity.versionCode = Number.isFinite(versionCode) && versionCode > 0 ? versionCode : 0
    identity.installTime = Number.isFinite(installTime) && installTime > 0 ? installTime : 0
    return identity
  }

  private prepareMotion(): void {
    try {
      this.animationReduceEnabled = accessibility.isAnimationReduceEnabledSync()
    } catch (error) {
      this.animationReduceEnabled = false
    }
    this.subscribeAnimationReduceStateChange()
    if (this.pageVisible && this.stage === OnboardingStage.QUOTE) {
      this.animateQuote()
    }
  }

  private subscribeAnimationReduceStateChange(): void {
    if (this.animationReduceSubscribed) {
      return
    }
    try {
      accessibility.onAnimationReduceStateChange(this.animationReduceCallback)
      this.animationReduceSubscribed = true
    } catch (error) {
      this.animationReduceSubscribed = false
    }
  }

  private unsubscribeAnimationReduceStateChange(): void {
    if (!this.animationReduceSubscribed) {
      return
    }
    try {
      accessibility.offAnimationReduceStateChange(this.animationReduceCallback)
    } catch (error) {
    } finally {
      this.animationReduceSubscribed = false
    }
  }

  private handleAnimationReduceStateChange(enabled: boolean): void {
    if (enabled === this.animationReduceEnabled) {
      return
    }
    this.animationReduceEnabled = enabled
    if (this.pageVisible && this.stage === OnboardingStage.QUOTE) {
      this.animateQuote()
    }
  }

  private motionDuration(baseDuration: number): number {
    return this.animationReduceEnabled ? 0 : baseDuration
  }

  private clearQuoteTimers(): void {
    this.quoteAnimationGeneration++
    for (let index = 0; index < this.quoteTimers.length; index++) {
      clearTimeout(this.quoteTimers[index])
    }
    this.quoteTimers = []
  }

  private isQuoteAnimationCurrent(animationGeneration: number): boolean {
    return this.pageVisible &&
      this.stage === OnboardingStage.QUOTE &&
      animationGeneration === this.quoteAnimationGeneration
  }

  private revealQuoteSentence(quoteIndex: number, animationGeneration: number): void {
    if (!this.isQuoteAnimationCurrent(animationGeneration)) {
      return
    }
    this.getUIContext().animateTo({
      duration: this.motionDuration(OnboardingQuoteMotion.SENTENCE_DURATION_MILLIS),
      curve: Curve.EaseOut
    }, () => {
      if (quoteIndex === 1) {
        this.quoteOneOpacity = 1
        this.quoteOneTranslateY = 0
      } else {
        this.quoteTwoOpacity = 1
        this.quoteTwoTranslateY = 0
      }
    })
  }

  private revealQuoteAuthor(animationGeneration: number): void {
    if (!this.isQuoteAnimationCurrent(animationGeneration)) {
      return
    }
    this.getUIContext().animateTo({
      duration: this.motionDuration(OnboardingQuoteMotion.AUTHOR_DURATION_MILLIS),
      curve: Curve.EaseOut
    }, () => {
      this.authorOpacity = 1
      this.authorTranslateY = 0
    })
  }

  private triggerQuoteHaptic(animationGeneration: number): void {
    if (this.animationReduceEnabled || !this.isQuoteAnimationCurrent(animationGeneration)) {
      return
    }
    try {
      vibrator.startVibration({
        type: 'preset',
        effectId: 'haptic.effect.hard',
        count: 1
      }, {
        usage: 'touch'
      }, (error: BusinessError) => {
        if (error) {
          this.triggerQuoteHapticFallback(animationGeneration)
        }
      })
    } catch (error) {
      this.triggerQuoteHapticFallback(animationGeneration)
    }
  }

  private triggerQuoteHapticFallback(animationGeneration: number): void {
    if (this.animationReduceEnabled || !this.isQuoteAnimationCurrent(animationGeneration)) {
      return
    }
    try {
      vibrator.startVibration({
        type: 'time',
        duration: 30
      }, {
        usage: 'touch'
      }, (_error: BusinessError) => {
      })
    } catch (error) {
    }
  }

  private animateQuote(): void {
    this.clearQuoteTimers()
    const animationGeneration = this.quoteAnimationGeneration
    this.quoteOneOpacity = 0
    this.quoteOneTranslateY = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
    this.quoteTwoOpacity = 0
    this.quoteTwoTranslateY = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
    this.authorOpacity = 0
    this.authorTranslateY = OnboardingQuoteMotion.ENTRY_TRANSLATE_Y
    if (this.animationReduceEnabled) {
      this.quoteOneOpacity = 1
      this.quoteOneTranslateY = 0
      this.quoteTwoOpacity = 1
      this.quoteTwoTranslateY = 0
      this.authorOpacity = 1
      this.authorTranslateY = 0
      return
    }

    this.quoteTimers.push(setTimeout(() => {
      this.revealQuoteSentence(1, animationGeneration)
    }, this.motionDuration(OnboardingQuoteMotion.INITIAL_DELAY_MILLIS)))

    const firstQuoteComplete = OnboardingQuoteMotion.firstSentenceCompleteAtMillis()
    this.quoteTimers.push(setTimeout(() => {
      this.triggerQuoteHaptic(animationGeneration)
    }, this.motionDuration(firstQuoteComplete)))

    const secondQuoteStart = OnboardingQuoteMotion.secondSentenceStartAtMillis()
    this.quoteTimers.push(setTimeout(() => {
      this.revealQuoteSentence(2, animationGeneration)
    }, this.motionDuration(secondQuoteStart)))

    const secondQuoteComplete = OnboardingQuoteMotion.secondSentenceCompleteAtMillis()
    this.quoteTimers.push(setTimeout(() => {
      this.triggerQuoteHaptic(animationGeneration)
    }, this.motionDuration(secondQuoteComplete)))
    this.quoteTimers.push(setTimeout(() => {
      this.revealQuoteAuthor(animationGeneration)
      this.triggerQuoteHaptic(animationGeneration)
    }, this.motionDuration(OnboardingQuoteMotion.authorStartAtMillis())))
  }

  private animateComplete(): void {
    this.completeOpacity = 0
    this.completeScale = 0.9
    if (this.animationReduceEnabled) {
      this.completeOpacity = 1
      this.completeScale = 1
      return
    }
    const timer = setTimeout(() => {
      if (!this.pageVisible || this.stage !== OnboardingStage.COMPLETE) {
        return
      }
      this.getUIContext().animateTo({ duration: this.motionDuration(520), curve: Curve.EaseOut }, () => {
        this.completeOpacity = 1
        this.completeScale = 1
      })
    }, this.motionDuration(80))
    this.quoteTimers.push(timer)
  }

  private goToStage(target: OnboardingStage): void {
    this.scanVisible = false
    this.clearQuoteTimers()
    this.getUIContext().animateTo({
      duration: this.motionDuration(300),
      curve: Curve.EaseInOut
    }, () => {
      this.stage = target
      if (target === OnboardingStage.QUOTE) {
        this.animateQuote()
      } else if (target === OnboardingStage.COMPLETE) {
        this.animateComplete()
      }
    })
  }

  private isFlowCurrent(generation: number, expectedStage: OnboardingStage): boolean {
    return this.pageVisible && generation === this.flowGeneration && this.stage === expectedStage
  }

  private async bindSnCode(snCode: string): Promise<boolean> {
    if (!this.store || this.binding || !this.pageVisible || this.stage !== OnboardingStage.SCANNER) {
      return false
    }
    this.binding = true
    const generation = this.flowGeneration
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    const configMutationGeneration = ConfigFlowBridge.markConfigMutationStarted()
    try {
      const config = await this.store.loadConfig()
      if (!this.isFlowCurrent(generation, OnboardingStage.SCANNER)) {
        return false
      }
      config.snCode = snCode
      const persisted = await this.store.saveConfig(
        config,
        (): boolean => ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) &&
          configMutationGeneration === ConfigFlowBridge.getConfigMutationGeneration()
      )
      if (!persisted || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
        configMutationGeneration !== ConfigFlowBridge.getConfigMutationGeneration()) {
        return false
      }
      if (this.isFlowCurrent(generation, OnboardingStage.SCANNER)) {
        this.goToStage(OnboardingStage.COMPLETE)
      }
      return true
    } catch (error) {
      if (this.isFlowCurrent(generation, OnboardingStage.SCANNER)) {
        this.getUIContext().getPromptAction().showToast({ message: '设备码保存失败，请重试' })
      }
      return false
    } finally {
      if (this.pageVisible && generation === this.flowGeneration) {
        this.binding = false
      }
    }
  }

  private submitManualSnCode(): void {
    if (this.binding || this.finishing || this.stage !== OnboardingStage.SCANNER) {
      return
    }
    const normalized = QrCodeParser.normalizeSnCode(this.manualSnCode)
    if (normalized === null) {
      this.manualSnCodeError = '请输入 12 位十六进制 snCode'
      return
    }
    this.manualSnCode = normalized
    this.manualSnCodeError = ''
    this.bindSnCode(normalized)
  }

  private async finishOnboarding(): Promise<void> {
    if (!this.onboardingStore || this.finishing || !this.pageVisible) {
      return
    }
    this.finishing = true
    this.finishStatus = ''
    const generation = this.flowGeneration
    try {
      let versionCode = this.currentVersionCode
      if (versionCode <= 0 || this.currentInstallTime <= 0) {
        const identity = await this.readCurrentBuildIdentity()
        versionCode = identity.versionCode
        this.currentInstallTime = identity.installTime
      }
      if (versionCode <= 0) {
        throw new Error('无法读取当前应用版本')
      }
      await this.onboardingStore.markCompleted(versionCode, this.currentInstallTime)
      this.currentVersionCode = versionCode
      if (!this.pageVisible || generation !== this.flowGeneration) {
        return
      }
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/Index' })
    } catch (error) {
      if (this.pageVisible && generation === this.flowGeneration) {
        this.finishStatus = '暂时无法完成引导，请重试'
        this.getUIContext().getPromptAction().showToast({ message: this.finishStatus })
      }
    } finally {
      if (this.pageVisible && generation === this.flowGeneration) {
        this.finishing = false
      }
    }
  }

  @Builder
  private BackButton(onClick: () => void): void {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.chevron_backward'))
        .fontSize(23)
        .fontColor([this.colors.primary])
    }
    .width(48)
    .height(48)
    .backgroundColor(this.colors.card)
    .enabled(!this.busy && !this.binding && !this.finishing)
    .accessibilityText('返回')
    .onClick(onClick)
  }

  @Builder
  private VerticalText(text: string, fontSize: number): void {
    Column() {
      ForEach(text.split(''), (character: string, index: number) => {
        Text(character === '，' ? '︐' : character === '。' ? '︒' : character)
          .width(42)
          .height(index === text.length - 1 ? 24 : 42)
          .textAlign(TextAlign.Center)
          .fontSize(index === text.length - 1 ? 20 : fontSize)
          .fontFamily('serif')
          .fontWeight(FontWeight.Medium)
          .fontColor(text === this.quoteOneText && index < 2 ? this.colors.accent : this.colors.primary)
      }, (character: string, index: number) => `${index}-${character}`)
    }
    .width(42)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private AuthorMark(): void {
    Column({ space: 9 }) {
      Divider()
        .vertical(true)
        .height(34)
        .strokeWidth(1)
        .color(this.colors.secondary)

      Column({ space: 2 }) {
        ForEach('李白︽沐浴子︾'.split(''), (character: string) => {
          Text(character)
            .width(22)
            .height(22)
            .textAlign(TextAlign.Center)
            .fontSize(14)
            .fontWeight(FontWeight.Regular)
            .fontColor(this.colors.secondary)
        }, (character: string, index: number) => `${index}-${character}`)
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width(22)
    .alignItems(HorizontalAlign.Center)
    .opacity(this.authorOpacity)
    .translate({ y: this.authorTranslateY })
  }

  @Builder
  private QuotePage(): void {
    Column() {
      Text('沐芳').fontSize(13).letterSpacing(3).fontColor(this.colors.secondary).margin({ top: 14 })
      Stack({ alignContent: Alignment.Center }) {
        Row({ space: 12 }) {
          Column() {
            this.AuthorMark()
          }
          .margin({ top: 46, right: 10 })

          Column() {
            Column() {
              this.VerticalText(this.quoteTwoText, 30)
            }
            .opacity(this.quoteTwoOpacity)
            .translate({ y: this.quoteTwoTranslateY })
          }


          Column() {
            Column() {
              this.VerticalText(this.quoteOneText, 30)
            }
            .opacity(this.quoteOneOpacity)
            .translate({ y: this.quoteOneTranslateY })
          }

        }
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .layoutWeight(1)

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.chevron_backward')).fontSize(18).rotate({ angle: 180 })
          Text(this.upgrade ? '看看新变化' : '快速开始').fontSize(16).fontWeight(FontWeight.Medium)
        }
      }
        .width('100%')
        .height(52)
        .backgroundColor(this.colors.card)
        .margin({ top: 12 })
        .enabled(this.initialStateLoaded && !this.busy && !this.finishing)
        .onClick(() => {
          if (this.upgrade) this.highlights = true
          else this.startOnboarding()
        })
        .bindSheet($$this.highlights, this.Features(), {
          title: { title: '这一版，更顺手' }, height: SheetSize.LARGE, showClose: true,
          onDisappear: () => this.startOnboarding()
        })
    }
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({
      duration: this.motionDuration(300),
      curve: Curve.EaseOut
    }))
  }

  @Builder
  private Features() {
    Highlights({ version: this.version, motion: !this.animationReduceEnabled, close: () => this.highlights = false })
  }

  @Builder
  private ScannerPage(): void {
    Column() {
      Row({ space: 14 }) {
        this.BackButton(() => {
          if (this.scanVisible) this.scanVisible = false
          else this.goToStage(OnboardingStage.LOGIN)
        })
        Text('绑定你的热水器')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.primary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (!this.scanVisible) {
        Text('蓝牙用于查找附近设备，绑定和开关热水需要联网。使用码用户可跳过绑定。')
          .fontSize(14).fontColor(this.colors.secondary).margin({ top: 16, bottom: 16 })
        Devices({ onboarding: true, scan: () => this.scanVisible = true,
          select: (code: string) => this.bindSnCode(code) }).layoutWeight(1).enabled(!this.binding)
        Button('扫码配对').width('100%').height(52).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent)
          .enabled(!this.binding).onClick(() => this.scanVisible = true)
      } else {
        Blank()
        if (this.pageVisible) {
          DeviceScanner({
            onScanned: (snCode: string) => this.bindSnCode(snCode)
          })
        }

        Column({ space: 6 }) {
          Row({ space: 10 }) {
            TextInput({ text: this.manualSnCode, placeholder: '手动输入 12 位 snCode' })
              .layoutWeight(1)
              .height(48)
              .maxLength(32)
              .type(InputType.Normal)
              .fontSize(15)
              .fontColor(this.colors.primary)
              .placeholderColor(this.colors.secondary)
              .backgroundColor(this.colors.input)
              .borderRadius(16)
              .enabled(!this.binding && !this.finishing)
              .onChange((value: string) => {
                this.manualSnCode = value
                this.manualSnCodeError = ''
              })

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(22)
                .fontColor([this.colors.primary])
            }
            .width(48)
            .height(48)
            .backgroundColor(this.colors.soft)
            .enabled(!this.binding && !this.finishing && this.manualSnCode.trim().length > 0)
            .accessibilityText('确认设备码')
            .onClick(() => this.submitManualSnCode())
          }
          .width('100%')

          if (this.manualSnCodeError.length > 0) {
            Text(this.manualSnCodeError)
              .fontSize(12)
              .fontColor(this.colors.error)
              .width('100%')
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 300 })
        .margin({ top: 10 })

        Blank()
      }
      Button(this.finishing ? '正在进入' : '跳过绑定，进入首页').width('100%').margin({ top: 8 })
        .type(ButtonType.Capsule)
        .height(48)
        .backgroundColor(this.colors.input)
        .fontColor(this.colors.secondary)
        .enabled(!this.binding && !this.finishing)
        .onClick(() => this.finishOnboarding())
    }
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({
      duration: this.motionDuration(300),
      curve: Curve.EaseOut
    }))
  }

  @Builder
  private CompletePage(): void {
    Column({ space: 24 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(36)
          .fontColor([this.colors.accent])
      }
      .width(72)
      .height(72)
      .enabled(false)
      .backgroundColor(this.colors.card)

      Text('恭喜你，完成配置！')
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.primary)

      if (this.finishStatus.length > 0) {
        Text(this.finishStatus)
          .fontSize(13)
          .fontColor(this.colors.error)
      }

      Button(this.finishing ? '正在进入' : '立即开始')
        .type(ButtonType.Capsule)
        .width('100%')
        .height(52)
        .backgroundColor(this.colors.accent)
        .fontColor(this.colors.onAccent)
        .enabled(!this.finishing)
        .margin({ top: 10 })
        .onClick(() => this.finishOnboarding())
    }
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .opacity(this.completeOpacity)
    .scale({ x: this.completeScale, y: this.completeScale })
    .transition(TransitionEffect.OPACITY.animation({
      duration: this.motionDuration(300),
      curve: Curve.EaseOut
    }))
  }

  build() {
    WithTheme({ theme: this.colors.nativeTheme() }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.stage === OnboardingStage.QUOTE) {
          this.QuotePage()
        } else if (this.stage === OnboardingStage.LOGIN) {
          LoginForm({ busy: $busy, active: this.pageVisible, onboarding: true,
            back: () => this.goToStage(OnboardingStage.QUOTE), next: () => this.goToStage(OnboardingStage.SCANNER) })
        } else if (this.stage === OnboardingStage.SCANNER) {
          this.ScannerPage()
        } else {
          this.CompletePage()
        }
      }
      .width('100%')
      .height('100%')
      .padding({
        left: 20,
        right: 20,
        top: 18 + this.statusBarHeight,
        bottom: 18 + this.bottomSafeHeight
      })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .backgroundColor(this.colors.background)
    }
  }
}
