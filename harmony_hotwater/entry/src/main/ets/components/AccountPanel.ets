import { PaletteColors } from '../common/Theme'
import { common } from '@kit.AbilityKit'
import { HotWaterStore } from '../common/HotWaterStore'
import { CampusSession, readable } from '../common/CampusClient'
import { field, row } from '../common/CampusData'
import { HotWaterConfig } from '../common/HotWaterModels'
import { QzxyLoginClient } from '../common/QzxyLoginClient'

@Component
export struct AccountPanel {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop editPhone: boolean = false
  login: () => void = () => {}
  updated: () => void = () => {}
  private store?: HotWaterStore
  private session: CampusSession = new CampusSession()
  private timer: number = -1
  private alive: boolean = true
  @State label: string = ''
  @State profile: string = ''
  @State action: number = 0
  @State old: string = ''
  @State next: string = ''
  @State phone: string = ''
  @State code: string = ''
  @State busy: boolean = false
  @State wait: number = 0
  @State status: string = ''

  aboutToAppear(): void {
    this.action = this.editPhone ? 2 : 0
    this.store = new HotWaterStore(this.getUIContext().getHostContext() as common.Context)
    this.load(this.store)
  }

  aboutToDisappear(): void {
    this.alive = false
    this.session.cancel()
    this.reset()
    clearInterval(this.timer)
  }

  private reset(): void {
    this.old = ''
    this.next = ''
    this.phone = ''
    this.code = ''
    this.status = ''
  }

  private async load(store: HotWaterStore): Promise<void> {
    try {
      await this.session.load(store)
      if (!this.session.config.hasAccount()) return
      this.label = HotWaterConfig.maskMiddle(this.session.config.telephone, 3, 4)
      const user = row(await this.session.data('/user/info'))
      const project = row(await this.session.data('/project/info/triple'))
      this.profile = (field(user, 'userName') || field(user, 'name') || field(user, 'nickName')) +
        '  ' + field(project, 'projectName')
    } catch (error) {
      if (this.session.current()) this.status = readable(error)
    }
  }

  private async send(): Promise<void> {
    if (this.wait || this.busy) return
    this.busy = true
    this.status = ''
    try {
      const phone = this.action === 2 ? this.phone : this.session.config.telephone
      await this.session.data('/user/verification/code/get', { 'telephone': phone,
        'secret': QzxyLoginClient.smsSecret(phone), 'typeId': this.action === 2 ? '5' : '2', 'platform': '1' })
      this.wait = 60
      this.timer = setInterval(() => {
        this.wait--
        if (this.wait <= 0) clearInterval(this.timer)
      }, 1000)
    } catch (error) {
      this.status = '未能发送验证码，请核对手机号后重试'
    } finally {
      this.busy = false
    }
  }

  private valid(): boolean {
    if (this.action !== 0 && !/^[0-9]{6}$/.test(this.code)) return false
    if (this.action === 2) return /^1[3-9][0-9]{9}$/.test(this.phone) && this.phone !== this.session.config.telephone
    return !!this.next.trim() && (this.action === 1 || !!this.old.trim())
  }

  private async update(): Promise<void> {
    if (this.busy || !this.store || !this.valid()) return
    this.busy = true
    try {
      await this.store.changeAccount(this.session.config, this.action === 2 ? this.phone : '', async () => {
        if (this.action === 2) {
          await this.session.data('/user/phone/update', { 'newTelephone': this.phone, 'code': this.code }, true)
        } else {
          const password = QzxyLoginClient.encodePassword(this.next)
          if (this.action === 1) {
            await this.session.data('/user/password/forget', { 'password': password, 'code': this.code }, true)
          } else {
            await this.session.data('/user/password/update',
              { 'password': password, 'oldPassword': QzxyLoginClient.encodePassword(this.old) }, true)
          }
        }
      })
      this.reset()
      if (this.alive) this.updated()
    } catch (error) {
      this.reset()
      this.status = '修改未确认，请结束用水并等待账单同步，再重新登录核对。'
    } finally {
      this.busy = false
    }
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(this.label || '请先登录').fontSize(24).fontWeight(FontWeight.Bold)
        Text(this.profile).fontSize(15)
        if (this.label) {
          Select([{ value: '修改密码' }, { value: '短信重置密码' }, { value: '更换手机号' }])
            .value(['修改密码', '短信重置密码', '更换手机号'][this.action]).selected(this.action)
            .selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
            .onSelect((i: number) => {
              this.reset()
              this.action = i
            })
          if (this.action === 2) {
            TextInput({ text: this.phone, placeholder: '新手机号' }).type(InputType.PhoneNumber)
              .maxLength(11).onChange((v: string) => this.phone = v)
          }
          if (this.action === 0) {
            TextInput({ text: this.old, placeholder: '当前密码' }).type(InputType.Password)
              .onChange((v: string) => this.old = v)
          } else {
            Row({ space: 8 }) {
              TextInput({ text: this.code, placeholder: '6 位验证码' }).type(InputType.Number)
                .layoutWeight(1).maxLength(6).onChange((v: string) => this.code = v)
              Button(this.wait ? this.wait + ' 秒' : '发送验证码').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).enabled(!this.wait).onClick(() => this.send())
            }
          }
          if (this.action !== 2) {
            TextInput({ text: this.next, placeholder: '新密码' }).type(InputType.Password)
              .onChange((v: string) => this.next = v)
          }
          Button('保存并重新登录').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).width('100%').enabled(this.valid()).onClick(() => {
            AlertDialog.show({ title: '确认修改账户？',
              message: this.action === 2 ? '更换号码后需要重新登录并绑定热水器。' : '修改后需要重新登录。',
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '确认修改', action: () => this.update() } })
          })
        }
        Text(this.status).fontSize(14)
        Button('登录其他账号').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => this.login())
      }.padding(24).width('100%').enabled(!this.busy)
    }.width('100%')
  }
}
