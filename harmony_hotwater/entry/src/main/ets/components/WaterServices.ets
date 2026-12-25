import { PaletteColors } from '../common/Theme'
import { common } from '@kit.AbilityKit'
import { Pay } from '@cashier_alipay/cashiersdk'
import { CampusSession, CampusError, readable } from '../common/CampusClient'
import { BathDevice, JsonRow, PackageOption, field, parseBath, parsePackages, row, rows, validCode } from '../common/CampusData'
import { HotWaterStore } from '../common/HotWaterStore'
import { LightMaterial } from '../common/LightMaterial'

@Component
export struct WaterServices {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop kind: string
  @Prop preview: boolean = false
  @Prop balance: string = '--'
  openBath: () => void = () => {}
  @State manageCode: boolean = false
  refresh: () => void = () => {}
  login: () => void = () => {}
  private session: CampusSession = new CampusSession()
  @State busy: boolean = false
  @State notice: string = ''
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  @State bathNotice: string = ''
  @State rooms: JsonRow[] = []
  @State room: number = 0
  @State floor: number = 0
  @State devices: BathDevice[] = []
  @State summary: string = ''
  @State info: JsonRow = {}
  @State code: string = ''
  @State candidate: string = ''
  @State seconds: number = 0
  @State quota: string = ''
  private deadline: number = 0
  private timer: number = -1
  @State packages: PackageOption[] = []
  @State selected: string = ''
  @State submitted: boolean = false

  aboutToAppear(): void {
    this.run('load')
  }

  aboutToDisappear(): void {
    this.session.cancel()
    clearTimeout(this.timer)
  }

  private async run(action: string): Promise<void> {
    if (this.busy) return
    const loadingBath = this.kind === '浴室余位' && !this.manageCode
    this.busy = true
    if (loadingBath) this.bathNotice = ''
    else this.notice = ''
    try {
      if (action === 'load') {
        await this.session.load(new HotWaterStore(this.getUIContext().getHostContext() as common.Context))
      }
      if (loadingBath) await this.bath(action)
      else if (this.kind === '余额充值') await this.recharge(action)
      else await this.useCode(action)
    } catch (error) {
      if (this.session.current()) {
        if (loadingBath) this.bathNotice = readable(error)
        else this.notice = this.submitted ? '支付结果未确认，请先刷新余额并核对支付宝账单。' : readable(error)
      }
    } finally {
      if (this.session.current()) this.busy = false
    }
  }

  private async bath(action: string): Promise<void> {
    this.devices = []
    this.summary = ''
    this.floor = 0
    if (action === 'load') {
      this.room = 0
      this.rooms = rows(await this.session.data('/device/bath/list/area', { 'areaId': '' }))
        .filter((item: JsonRow) => Number(item['bathroomId']) > 0)
    }
    if (!this.rooms.length) return
    const data = row(await this.session.data('/device/reservation/bath/rank',
      { 'myRankFlag': '1', 'bathroomId': field(this.rooms[this.room], 'bathroomId') }))
    this.devices = parseBath(data)
    const free = field(data, 'spareNumber') || String(this.devices.filter((d: BathDevice) => d.state === 0).length)
    const using = field(data, 'usingNumber') || String(this.devices.filter((d: BathDevice) => d.state === 1).length)
    this.summary = '空闲 ' + free + '   ·   使用中 ' + using + '   ·   排队 ' + (field(data, 'bookingNumber') || '0')
    if (Number(data['rankNo']) > 0) this.summary += '   我的排位 ' + field(data, 'rankNo')
  }

  private tick(): void {
    clearTimeout(this.timer)
    this.seconds = Math.max(0, Math.ceil((this.deadline - Date.now()) / 1000))
    if (this.seconds) this.timer = setTimeout(() => this.tick(), 1000)
    else this.candidate = ''
  }

  private async useCode(action: string): Promise<void> {
    const path = '/account/useCode/new'
    if (action === 'generate') {
      const data = row(await this.session.data(path + '/generate', {}, true))
      this.candidate = validCode(data, true)
      this.quota = field(data, 'remainTimes')
      this.deadline = Date.now() + 180000
      this.tick()
      return
    }
    if (action === 'claim') {
      if (!this.candidate || Date.now() >= this.deadline || Number(this.info['resetAvailability']) === 0) {
        throw new CampusError('候选码已失效，请重新获取')
      }
      await this.session.data(path + '/set', { 'useCode': this.candidate }, true)
      this.candidate = ''
    }
    if (action === 'toggle') {
      await this.session.data(path + '/status/update',
        { 'useCodeStatus': Number(this.info['useCodeStatus']) === 1 ? '0' : '1' }, true)
    }
    this.info = {}
    this.code = ''
    const data = row(await this.session.data(path))
    this.code = validCode(data, false)
    this.info = data
  }

  private async recharge(action: string): Promise<void> {
    if (action === 'pay') {
      const plan = this.packages.find((p: PackageOption) => p.id === this.selected)
      if (!plan || this.submitted) return
      this.submitted = true
      const order = await this.session.recharge(plan.amount)
      this.session.check()
      // The system launch dialog can be cancelled without any SDK callback.
      this.notice = '请在支付宝完成支付，返回后刷新余额核对到账。'
      this.busy = false
      const result = await new Pay().pay(order, true)
      if (!this.session.current()) return
      const status = result.get('resultStatus')
      this.notice = status === '6001' ? '已取消支付' : status === '9000' ?
        '支付宝支付成功，请以实际余额为准' : '支付结果待核实，请先核对支付宝账单'
      this.refresh()
      return
    }
    this.selected = ''
    this.packages = []
    const mode = row(await this.session.data('/settlement/recharge/pay/mode'))
    const ways = mode['payWay']
    if (!Array.isArray(ways) || !(ways as Object[]).some((v: Object) => String(v) === '2')) {
      throw new CampusError('学校暂未开放支付宝充值')
    }
    this.summary = field(mode, 'noSaveMessage')
    this.packages = parsePackages(await this.session.data('/settlement/recharge/package/list'))
    if (this.packages.length) this.selected = this.packages[0].id
    if (!this.packages.length) this.notice = '学校暂无可用套餐'
  }

  private roomName(item: JsonRow): string {
    return (field(item, 'areaName') + ' ' + (field(item, 'bathroomName') || '浴室 ' + field(item, 'bathroomId'))).trim()
  }

  private roomOptions(): SelectOption[] {
    return this.rooms.map((item: JsonRow): SelectOption => ({ value: this.roomName(item) }))
  }

  private floors(): number[] {
    return Array.from(new Set<number>([0].concat(this.devices.map((d: BathDevice) => d.floor))))
      .sort((a: number, b: number) => a - b)
  }

  @Builder
  private DeviceGrid() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(this.preview ? this.devices.slice(0, 8) :
        this.devices.filter((d: BathDevice) => !this.floor || d.floor === this.floor), (d: BathDevice) => {
        Column({ space: 5 }) {
          Stack() {
            Circle().width(44).height(44).fill(d.state === 0 ? '#20109563' : this.colors.input)
            SymbolGlyph($r('sys.symbol.drop')).fontSize(22)
              .fontColor([d.state === 0 ? this.colors.success : this.colors.secondary])
          }
          Text(d.name).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(13)
          if (!this.preview) {
            Text((d.state === 0 ? '空闲' : d.state === 1 ? '使用中' : '未知') + (d.queue ? ' · ' + d.queue + ' 人' : ''))
              .fontSize(12).fontColor(this.colors.secondary)
          }
        }.width('25%').padding({ top: 8, bottom: 8 })
        .accessibilityText(d.name + (d.state === 0 ? ' 空闲' : d.state === 1 ? ' 使用中' : ' 未知'))
      })
    }.width('100%')
  }

  @Builder
  private Bath() {
    Column({ space: 12 }) {
      Row() {
        Text('浴室设备').fontSize(this.preview ? 14 : 18).fontWeight(FontWeight.Medium)
          .fontColor(this.preview ? this.colors.secondary : this.colors.primary)
        Blank()
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(19).fontColor([this.colors.accent])
        }.width(38).height(38).backgroundColor('#18' + this.colors.accent.slice(1)).accessibilityText('刷新浴室')
        .enabled(!this.busy).onClick(() => this.run(this.rooms.length ? 'rank' : 'load'))
      }.width('100%')
      if (this.preview) {
        Text(this.rooms.length ? this.roomName(this.rooms[this.room]) : '浴室状态')
          .fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      } else if (this.rooms.length) {
        Select(this.roomOptions()).value(this.roomName(this.rooms[this.room])).selected(this.room)
          .enabled(!this.busy).selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
          .onSelect((index: number) => {
            this.room = index
            this.run('rank')
          })
      }
      if (this.busy && !this.manageCode) {
        Text('正在查询浴室…').fontSize(13).fontColor(this.colors.secondary)
      } else if (this.bathNotice) {
        if (this.bathNotice.includes('登录')) {
          Text(this.bathNotice).fontSize(14)
          Button('重新登录').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).onClick(() => this.login())
        } else {
          Text(this.preview ? '设备状态暂不可用，仍可查看使用码。' : this.bathNotice)
            .fontSize(13).fontColor(this.colors.secondary)
        }
      } else if (!this.devices.length) {
        Text(this.preview ? '暂无设备信息，仍可查看使用码。' :
          (this.rooms.length ? '当前浴室暂无设备信息' : '学校暂未提供浴室信息'))
          .fontSize(13).fontColor(this.colors.secondary)
      } else {
        Text(this.summary).fontSize(14).fontWeight(FontWeight.Medium)
        if (!this.preview && this.floors().length > 1) {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.floors(), (n: number) => {
                Button(n ? n + ' 层' : '全部').height(36)
                  .backgroundColor(n === this.floor ? this.colors.accent : this.colors.soft)
                  .fontColor(n === this.floor ? this.colors.onAccent : this.colors.accent)
                  .onClick(() => this.floor = n)
              })
            }
          }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          Text('楼层按设备编号推测，实际状态以现场为准。').fontSize(12).fontColor(this.colors.secondary)
        }
        this.DeviceGrid()
      }
      if (this.preview) {
        Button('查看各层设备').width('100%').height(46).fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(this.colors.accent).backgroundColor('#18' + this.colors.accent.slice(1))
          .onClick(() => this.openBath())
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(this.colors.radius)
    .backgroundColor(this.colors.card).attributeModifier(new LightMaterial(this.material))
  }

  @Builder
  private Codes() {
    Text('在热水器键盘输入 8 位数字即可用水，请勿向他人透露。').fontSize(14)
    if (Object.keys(this.info).length) {
      Row() {
        Text(this.code ? this.code.slice(0, 4) + ' ' + this.code.slice(4) : '暂未领取')
          .fontSize(30).fontWeight(FontWeight.Bold).layoutWeight(1)
        Button(Number(this.info['useCodeStatus']) === 1 ? '关闭使用码' : '开启使用码')
          .buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).enabled(!this.busy).onClick(() => this.run('toggle'))
      }.width('100%')
      Text(field(this.info, 'useCodeAutoCloseConfigDescription')).fontSize(13)
      if (this.candidate) {
        Text('候选码 ' + this.candidate + '  ·  ' + this.seconds + ' 秒后过期').fontSize(18)
        Row({ space: 12 }) {
          Button('放弃').buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).onClick(() => this.candidate = '')
          Button('确认领取').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).onClick(() => {
            AlertDialog.show({ title: '更换使用码？', message: '确认领取后，原码将失效。',
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '领取', action: () => this.run('claim') } })
          })
        }.enabled(!this.busy)
      }
      Text(Number(this.info['resetAvailability']) === 0 ? field(this.info, 'resetAvailabilityWarMark') || '今日不可换码' :
        this.quota ? '今日剩余 ' + this.quota + ' 次' : '每天最多换 20 次，领取前原码有效').fontSize(13)
      Button(this.candidate ? '换一个' : '预览新码').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).width('100%')
        .enabled(!this.busy && this.quota !== '0' && Number(this.info['resetAvailability']) !== 0)
        .onClick(() => this.run('generate'))
    }
  }

  @Builder
  private Packages() {
    Text('余额 ¥' + this.balance).fontSize(14).fontColor(this.colors.secondary)
    Row() {
      Text('选择金额').fontSize(15)
      Blank()
      SymbolGlyph($r('sys.symbol.wallet')).fontColor([this.colors.accent]).fontSize(16)
      Text('  支付宝').fontSize(14)
    }.width('100%')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(this.packages, (p: PackageOption) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 3 }) {
            Text('¥' + p.amount).fontWeight(FontWeight.Bold).fontSize(21).minFontSize(14).maxFontSize(21).maxLines(1)
              .fontColor(this.selected === p.id ? this.colors.accent : this.colors.primary)
            if (p.bonus) {
              Text('赠 ' + p.bonus).fontSize(12)
            }
          }
        }.width('30.33%').margin('1.5%').height(64).borderRadius(18)
        .backgroundColor(this.selected === p.id ? '#28' + this.colors.accent.slice(1) : this.colors.card)
        .border({ width: 1.5, radius: 18, color: this.selected === p.id ? this.colors.accent : Color.Transparent })
        .enabled(!this.busy && !this.submitted).onClick(() => this.selected = p.id)
      })
    }.width('100%')
    if (this.summary) {
      Text(this.summary).fontSize(13)
    }
    if (this.packages.length && !this.submitted) {
      Button('支付宝充值 ¥' + (this.packages.find((p: PackageOption) => p.id === this.selected)?.amount || ''))
        .width('100%').height(52).margin({ top: 24 }).backgroundColor(this.colors.card)
        .fontColor(this.colors.primary).enabled(!!this.selected && !this.busy).onClick(() => this.run('pay'))
    }
    Row() {
      Text('付款后自动更新余额').fontSize(12).fontColor(this.colors.secondary).layoutWeight(1)
      Button('刷新余额').fontSize(13).buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent)
        .enabled(!this.busy).onClick(() => this.refresh())
    }.width('100%')
  }

  @Builder
  private Status() {
    if (this.busy) {
      LoadingProgress().width(32).height(32)
    }
    if (this.notice) {
      Text(this.notice).fontSize(14)
      if (this.notice.includes('登录')) {
        Button('重新登录').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).onClick(() => this.login())
      } else if (!this.submitted) {
        Button('重试').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).enabled(!this.busy)
          .onClick(() => this.run(this.manageCode ? 'query' : 'load'))
      }
    }
  }

  @Builder
  private CodeSheet() {
    Scroll() {
      Column({ space: 16 }) {
        this.Codes()
        this.Status()
      }.width('100%').padding({ left: 22, right: 22, bottom: 42, top: 12 })
    }.width('100%')
  }

  build() {
    Column() {
      if (this.preview) {
        this.Bath()
      } else if (this.kind === '使用码') {
        this.CodeSheet()
      } else if (this.kind === '浴室余位') {
        Scroll() {
          Column({ space: 16 }) {
            Row() {
              Text('我的使用码').fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
              Button('管理').buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).enabled(!this.busy)
                .onClick(() => {
                  this.manageCode = true
                  this.run('query')
                })
            }.width('100%').padding(16).borderRadius(this.colors.radius).backgroundColor(this.colors.card)
            .bindSheet($$this.manageCode, this.CodeSheet(), {
              title: { title: '使用码' }, height: SheetSize.MEDIUM, detents: [SheetSize.MEDIUM, SheetSize.LARGE],
              onDisappear: () => {
                this.code = ''
                this.candidate = ''
                this.info = {}
                this.notice = ''
                clearTimeout(this.timer)
              }
            })
            this.Bath()
          }.width('100%').padding({ bottom: 24 })
        }.width('100%').align(Alignment.Top).scrollBar(BarState.Off)
      } else {
        Scroll() {
          Column({ space: 16 }) {
            this.Packages()
            this.Status()
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 22, right: 22, bottom: 28 })
        }.width('100%')
      }
    }.width('100%')
  }
}
