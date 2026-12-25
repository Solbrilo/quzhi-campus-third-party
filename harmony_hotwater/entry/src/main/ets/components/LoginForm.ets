import { PaletteColors } from '../common/Theme'
import type common from '@ohos.app.ability.common'
import { ChoiceBar } from './NativeControls'
import { ConfigFlowBridge } from '../common/ConfigFlowBridge'
import { HotWaterStore } from '../common/HotWaterStore'
import { QzxyLoginClient, QZXY_LOGIN_CLIENT_VERSION } from '../common/QzxyLoginClient'
import { RuntimeDeviceInfoResolver } from '../common/RuntimeDeviceInfoResolver'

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
    if (this.sending || this.busy || this.deadline > Date.now()) return
    const generation = ++this.loginGeneration
    this.sending = true
    this.statusText = ''
    try {
      await this.client.sendCode(this.telephone.trim())
      if (generation !== this.loginGeneration) return
      this.deadline = Date.now() + 60000
      this.countdown()
      this.statusText = '验证码已发送'
    } catch (error) {
      if (generation === this.loginGeneration) this.statusText = '发送失败，请核对手机号或稍后重试'
    } finally {
      if (generation === this.loginGeneration) this.sending = false
    }
  }

  @State telephone: string = ''
  @State password: string = ''
  @State statusText: string = ''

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
      if (this.pageVisible && generation === this.loginGeneration) {
        this.telephone = config.telephone
      }
    } catch (error) {
    }
  }

  private async login(): Promise<void> {
    if (!this.store || this.busy || !this.pageVisible) {
      return
    }
    if (this.telephone.trim().length === 0 || this.password.length === 0) {
      this.statusText = '请输入趣智校园手机号和登录凭据'
      return
    }
    this.busy = true
    this.statusText = ''
    const generation = ++this.loginGeneration
    const dataClearGeneration = ConfigFlowBridge.getDataClearGeneration()
    try {
      const result = this.sms ? await this.client.loginSms(this.telephone.trim(), this.password.trim()) :
        await this.client.login(
        this.telephone.trim(),
        this.password,
        'harmonyos',
        QZXY_LOGIN_CLIENT_VERSION
      )
      if (!this.pageVisible || generation !== this.loginGeneration) {
        return
      }
      const existing = await this.store.loadConfig()
      if (!this.pageVisible || generation !== this.loginGeneration) {
        return
      }
      const config = RuntimeDeviceInfoResolver.enrichConfig(result.mergeInto(existing))
      const persisted = await this.store.applyQzxyLogin(config, dataClearGeneration)
      if (!persisted || !ConfigFlowBridge.isDataClearGenerationCurrent(dataClearGeneration)) {
        return
      }
      if (this.onboarding) {
        if (this.pageVisible && generation === this.loginGeneration) this.next()
        return
      }
      ConfigFlowBridge.markLoginConfigChanged()
      this.password = ''
      if (!this.pageVisible || generation !== this.loginGeneration) {
        return
      }
      try {
        this.getUIContext().getPromptAction().showToast({
          message: config.snCode.length > 0 ? '登录成功，账号和设备配置已保存' :
            '登录成功，请继续绑定热水器'
        })
        this.getUIContext().getRouter().back()
      } catch (navigationError) {
        this.statusText = '登录已保存，请返回配置页继续操作'
      }
    } catch (error) {
      if (this.pageVisible && generation === this.loginGeneration) {
        this.password = ''
        this.statusText = QzxyLoginClient.displayError(error) || '登录请求未完成，请稍后重试'
      }
    } finally {
      if (this.pageVisible && generation === this.loginGeneration) {
        this.password = ''
        this.busy = false
      }
    }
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
  private InputField(label: string, value: string, placeholder: string,
    inputType: InputType, onChange: (value: string) => void): void {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(12)
        .fontColor(this.colors.secondary)
      TextInput({ text: value, placeholder: placeholder })
        .type(inputType)
        .enabled(!this.busy && !this.sending)
        .showPasswordIcon(inputType === InputType.Password)
        .height(52)
        .fontSize(15)
        .fontColor(this.colors.primary)
        .placeholderColor(this.colors.secondary)
        .backgroundColor(this.colors.input)
        .borderRadius(16)
        .padding({ left: 16, right: 16 })
        .onChange((text: string) => onChange(text))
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
              if (this.busy || this.sending) return
              this.sms = index === 0
              this.password = ''
              this.statusText = ''
            } }).enabled(!this.busy && !this.sending)
          this.InputField('手机号', this.telephone, '趣智校园手机号', InputType.PhoneNumber,
            (value: string) => {
              this.loginGeneration++
              this.telephone = value.replace(/[^0-9]/g, '').slice(0, 11)
              this.password = ''
            })
          if (this.sms) {
            Column({ space: 6 }) {
              Text('短信验证码').fontSize(12).fontColor(this.colors.secondary)
              Row({ space: 4 }) {
                TextInput({ text: this.password, placeholder: '请输入验证码' }).type(InputType.Number)
                  .layoutWeight(1).height(52).maxLength(6).fontSize(15).backgroundColor(Color.Transparent)
                  .enabled(!this.busy && !this.sending).onChange((v: string) => this.password = v.replace(/[^0-9]/g, ''))
                Button(this.sending ? '发送中' : this.remaining ? this.remaining + 's' : '获取验证码')
                  .buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).fontSize(12).height(40).width(100).borderRadius(16)
                  .enabled(!this.busy && !this.sending && !this.remaining && /^1[3-9][0-9]{9}$/.test(this.telephone))
                  .onClick(() => this.sendCode())
              }.width('100%').padding({ right: 6 }).backgroundColor(this.colors.input).borderRadius(16)
            }.width('100%').alignItems(HorizontalAlign.Start)
          } else {
            this.InputField('密码', this.password, '趣智校园密码', InputType.Password,
              (value: string) => this.password = value)
          }

          if (this.statusText.length > 0) {
            Text(this.statusText)
              .fontSize(13)
              .fontColor(this.colors.error)
              .width('100%')
          }

          Button(this.busy ? '正在登录' : '登录')
            .type(ButtonType.Capsule)
            .width('100%')
            .height(52)
            .backgroundColor(this.colors.accent)
            .fontColor(this.colors.onAccent)
            .enabled(!this.busy && !this.sending && this.telephone.trim().length > 0 &&
              (this.sms ? this.password.length === 6 && /^1[3-9][0-9]{9}$/.test(this.telephone) : this.password.length > 0))
            .onClick(() => this.login())

          Button('跳过登录')
            .type(ButtonType.Capsule)
            .width('100%')
            .height(46)
            .backgroundColor(this.colors.input)
            .fontColor(this.colors.secondary)
            .enabled(!this.busy)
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
