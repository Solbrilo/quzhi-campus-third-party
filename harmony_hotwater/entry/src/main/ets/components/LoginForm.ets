import { PaletteColors } from '../common/Theme'
import type common from '@ohos.app.ability.common'
import { ChoiceBar } from './NativeControls'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'
import { HotWaterStore } from '../common/HotWaterStore'
import { QzxyLoginClient, QZXY_LOGIN_CLIENT_VERSION } from '../common/QzxyLoginClient'
import { RuntimeDeviceInfoResolver } from '../common/RuntimeDeviceInfoResolver'
import { RecentDiagnostics, DiagnosticEvent } from '../common/RecentDiagnostics'

@Component
export struct LoginForm {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop @Watch('visibilityChanged') active: boolean = true
  @Prop onboarding: boolean = false
  @Link busy: boolean
  back: () => void = () => {}
  next: () => void = () => {}
  private store?: HotWaterStore
  private client: QzxyLoginClient = new QzxyLoginClient()
  private pageVisible: boolean = false
  private loginGeneration: number = 0
  @State sms: boolean = true
  @State sending: boolean = false
  @State saving: boolean = false
  @State remaining: number = 0
  private timer: number = -1
  private deadline: number = 0

  private countdown(): void {
    clearTimeout(this.timer)
    this.remaining = Math.max(0, Math.ceil((this.deadline - Date.now()) / 1000))
    if (this.remaining > 0 && this.pageVisible) {
      this.timer = setTimeout(() => this.countdown(), 1000)
    }
  }

  private async sendCode(): Promise<void> {
    if (!this.pageVisible || !this.sms || !this.canEdit() || this.deadline > Date.now()) return
    const phone = this.telephone.trim()
    const generation = ++this.loginGeneration
    this.sending = true
    this.statusText = ''
    try {
      await this.client.sendCode(phone)
      if (generation !== this.loginGeneration) return
      this.deadline = Date.now() + 60000
      this.countdown()
      this.statusText = '验证码已发送'
    } catch (error) {
      if (generation === this.loginGeneration) {
        this.reportError(QzxyLoginClient.displayError(error) || '发送失败，请稍后重试')
      }
    } finally {
      if (generation === this.loginGeneration) this.sending = false
    }
  }

  @State telephone: string = ''
  @State password: string = ''
  @State statusText: string = ''
  @State signedIn: boolean = false
  private phoneEdited: boolean = false

  private canEdit(): boolean {
    return !this.busy && !this.sending && !this.signedIn
  }

  private updatePhone(value: string): void {
    if (!this.pageVisible || !this.canEdit()) return
    const phone = value.replace(/[^0-9]/g, '').slice(0, 11)
    if (phone === this.telephone) return
    this.phoneEdited = true
    this.telephone = phone
    this.password = ''
    this.statusText = ''
  }

  private updateCredential(value: string, sms: boolean): void {
    if (!this.pageVisible || !this.canEdit() || sms !== this.sms) return
    this.password = sms ? value.replace(/[^0-9]/g, '').slice(0, 6) : value
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message })
    } catch (error) {
      // The status remains visible even when the window cannot show a toast.
    }
  }

  private reportError(message: string): void {
    this.statusText = message
    this.toast(message)
  }

  aboutToAppear(): void {
    this.pageVisible = true
    const context = this.getUIContext().getHostContext() as common.Context
    this.store = new HotWaterStore(context)
    const generation = ++this.loginGeneration
    this.loadTelephone(generation)
  }

  private visibilityChanged(): void {
    this.pageVisible = this.active
    if (this.active) {
      this.countdown()
    } else {
      this.clearLogin()
    }
  }

  aboutToDisappear(): void {
    this.pageVisible = false
    this.clearLogin()
  }

  private clearLogin(): void {
    clearTimeout(this.timer)
    this.sending = false
    this.saving = false
    this.loginGeneration++
    this.password = ''
    this.busy = false
  }

  private async loadTelephone(generation: number): Promise<void> {
    if (!this.store) {
      return
    }
    try {
      const config = await this.store.loadConfig()
      if (this.pageVisible && generation === this.loginGeneration && !this.phoneEdited && !this.telephone) {
        this.telephone = config.telephone
      }
    } catch (error) {
    }
  }

  private finishLogin(): void {
    try {
      if (this.onboarding) this.next()
      else this.back()
    } catch (error) {
      this.statusText = '登录已保存，请点击继续'
    }
  }

  private async login(): Promise<void> {
    if (!this.store || !this.pageVisible || !this.canEdit()) {
      return
    }
    const phone = this.telephone.trim()
    const sms = this.sms
    const credential = sms ? this.password.trim() : this.password
    if (phone.length === 0 || credential.length === 0) {
      this.statusText = '请输入趣智校园手机号和登录凭据'
      return
    }
    const generation = ++this.loginGeneration
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    const mutation = ConfigFlowBridge.getConfigMutationGeneration()
    const active = (): boolean => this.pageVisible && generation === this.loginGeneration
    this.busy = true
    this.statusText = ''
    try {
      RecentDiagnostics.record(DiagnosticEvent.LOGIN_REQUEST)
      const result = sms ? await this.client.loginSms(phone, credential) :
        await this.client.login(phone, credential, 'harmonyos', QZXY_LOGIN_CLIENT_VERSION)
      if (!active()) return
      this.saving = true
      RecentDiagnostics.record(DiagnosticEvent.LOGIN_SAVE)
      const existing = await QzxyLoginClient.bounded(this.store.loadConfig(), 5000, '读取本机配置超时，请重试')
      if (!active()) return
      if (!ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration) ||
        mutation !== ConfigFlowBridge.getConfigMutationGeneration()) {
        this.reportError('账号配置已改变，请重新登录')
        return
      }
      const config = RuntimeDeviceInfoResolver.enrichConfig(result.mergeInto(existing))
      const persisted = await this.store.applyQzxyLogin(config, dataClearGeneration, active)
      if (!persisted || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration)) {
        if (active()) this.reportError('账号配置已改变，请重新登录')
        return
      }
      RecentDiagnostics.record(DiagnosticEvent.LOGIN_SAVED)
      if (!this.onboarding) ConfigFlowBridge.markLoginConfigChanged()
      if (!active()) return
      this.signedIn = true
      this.statusText = config.snCode.length > 0 ? '登录成功，账号和设备配置已保存' : '登录成功，请继续绑定热水器'
    } catch (error) {
      if (active()) {
        this.reportError(this.saving ? '本机配置暂时无法保存，请稍后重试' :
          QzxyLoginClient.displayError(error) || '登录请求未完成，请稍后重试')
        RecentDiagnostics.record(this.saving ? DiagnosticEvent.LOGIN_SAVE_ERROR : DiagnosticEvent.LOGIN_ERROR)
      }
      return
    } finally {
      if (active()) {
        this.password = ''
        this.saving = false
        this.busy = false
      }
    }
    // Release the parent page's back guard before requesting navigation.
    if (!this.onboarding) this.toast(this.statusText)
    this.finishLogin()
  }

  private skipLogin(): void {
    if (this.busy || !this.pageVisible) {
      return
    }
    if (this.onboarding) {
      this.next()
      return
    }
    ConfigFlowBridge.markLoginSkipped()
    this.password = ''
    this.statusText = ''
    try {
      this.getUIContext().getPromptAction().showToast({
        message: '已跳过登录，可在配置页导入或补充配置'
      })
      this.getUIContext().getRouter().back()
    } catch (error) {
      this.statusText = '已跳过登录，请返回配置页导入或补充配置'
    }
  }

  @Builder
  private InputField(inputType: InputType): void {
    Column({ space: 6 }) {
      Text(inputType === InputType.PhoneNumber ? '手机号' : '密码')
        .fontSize(12)
        .fontColor(this.colors.secondary)
      // Read @State inside the TextInput update callback. Builder arguments retain their initial values.
      TextInput({ text: inputType === InputType.PhoneNumber ? this.telephone : this.password,
        placeholder: inputType === InputType.PhoneNumber ? '趣智校园手机号' : '趣智校园密码' })
        .type(inputType)
        .enabled(this.canEdit())
        .showPasswordIcon(inputType === InputType.Password)
        .height(52)
        .fontSize(15)
        .fontColor(this.colors.primary)
        .placeholderColor(this.colors.secondary)
        .backgroundColor(this.colors.input)
        .borderRadius(16)
        .padding({ left: 16, right: 16 })
        .onChange((text: string) => {
          if (inputType === InputType.PhoneNumber) this.updatePhone(text)
          else this.updateCredential(text, false)
        })
    }
    .width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      Column({ space: 28 }) {
        Row({ space: 14 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_backward'))
              .fontSize(23)
              .fontColor([this.colors.primary])
          }
          .width(48)
          .height(48)
          .backgroundColor(this.colors.card)
          .enabled(!this.busy)
          .accessibilityText('返回')
          .onClick(() => this.back())

          Column({ space: 3 }) {
            Text('登录趣智校园')
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.primary)
            Text('连接你的校园账号')
              .fontSize(14)
              .fontColor(this.colors.secondary)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: 14 }) {
          ChoiceBar({ labels: ['验证码登录', '密码登录'], selected: this.sms ? 0 : 1,
            changed: (index: number) => {
              if (!this.canEdit() || this.sms === (index === 0)) return
              this.sms = index === 0
              this.password = ''
              this.statusText = ''
            } }).enabled(this.canEdit())
          this.InputField(InputType.PhoneNumber)
          if (this.sms) {
            Column({ space: 6 }) {
              Text('短信验证码').fontSize(12).fontColor(this.colors.secondary)
              Row({ space: 4 }) {
                TextInput({ text: this.password, placeholder: '请输入验证码' }).type(InputType.Number)
                  .layoutWeight(1).height(52).maxLength(6).fontSize(15).backgroundColor(Color.Transparent)
                  .enabled(this.canEdit())
                  .onChange((v: string) => this.updateCredential(v, true))
                Button(this.sending ? '发送中' : this.remaining ? this.remaining + 's' : '获取验证码')
                  .buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).fontSize(12).height(40).width(100).borderRadius(16)
                  .enabled(this.canEdit() && !this.remaining && /^1[3-9][0-9]{9}$/.test(this.telephone))
                  .onClick(() => this.sendCode())
              }.width('100%').padding({ right: 6 }).backgroundColor(this.colors.input).borderRadius(16)
            }.width('100%').alignItems(HorizontalAlign.Start)
          } else {
            this.InputField(InputType.Password)
          }

          if (this.statusText.length > 0) {
            Text(this.statusText)
              .fontSize(13)
              .fontColor(this.signedIn || this.statusText === '验证码已发送' ? this.colors.accent : this.colors.error)
              .width('100%')
          }

          Button(this.signedIn ? '继续' : this.saving ? '正在保存登录信息' : this.busy ? '正在登录' : '登录')
            .type(ButtonType.Capsule)
            .width('100%')
            .height(52)
            .backgroundColor(this.colors.accent)
            .fontColor(this.colors.onAccent)
            .enabled(this.signedIn || (this.canEdit() && this.telephone.trim().length > 0 &&
              (this.sms ? this.password.length === 6 && /^1[3-9][0-9]{9}$/.test(this.telephone) : this.password.length > 0)))
            .onClick(() => {
              if (this.signedIn) this.finishLogin()
              else this.login()
            })

          Button('跳过登录')
            .type(ButtonType.Capsule)
            .width('100%')
            .height(46)
            .backgroundColor(this.colors.input)
            .fontColor(this.colors.secondary)
            .enabled(!this.busy && !this.signedIn)
            .onClick(() => this.skipLogin())
          Text(this.sms ? '验证码只用于本次登录。未注册的手机号将由趣智校园创建账号。' : '密码只用于本次登录，不会保存在设备中。')
            .width('100%').fontSize(12).fontColor(this.colors.secondary)
        }
        .width('100%')
        .padding(20)
        .borderRadius(24)
        .backgroundColor(this.colors.card)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 1, color: this.colors.border, style: BorderStyle.Solid })
      }.width('100%').constraintSize({ maxWidth: 520 }).padding({ top: 12, bottom: 12 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
  }
}
