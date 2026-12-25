import { PaletteColors, Theme } from '../common/Theme'
import { billPeriods, filterBillEntries, toggleBillGroupCollapsed } from '../common/BillPresentation'
import { RecentDiagnostics, DiagnosticEvent } from '../common/RecentDiagnostics'
import { ChoiceBar } from './NativeControls'
import { PanelMaterial } from '../common/LightMaterial'
import { common } from '@kit.AbilityKit'
import { CampusSession, BillResult, readable } from '../common/CampusClient'
import { CampusBill, billTotal, DEFAULT_WATER_PRICE, parseWaterPrice } from '../common/CampusData'
import { HotWaterStore } from '../common/HotWaterStore'

@Component
export struct ServerBills {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop @Watch('load') signedIn: boolean = false
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  @StorageProp('waterTheme') theme: Theme = new Theme()
  @State price: number = DEFAULT_WATER_PRICE
  @State priceDraft: string = ''
  @State priceKey: string = ''
  @State editingPrice: boolean = false
  @State savingPrice: boolean = false
  @State priceError: string = ''
  @State yearly: boolean = false
  @State collapsed: string[] = []
  @State summaryClosed: boolean = false
  login: () => void = () => {}
  private session: CampusSession = new CampusSession()
  private now: Date = new Date()
  @State year: number = new Date().getFullYear()
  @State month: number = new Date().getMonth() + 1
  @State result: BillResult = new BillResult()
  @State busy: boolean = false
  @State error: string = ''

  aboutToAppear(): void {
    this.load()
  }

  aboutToDisappear(): void {
    this.session.cancel()
  }

  private async load(): Promise<void> {
    this.session.cancel()
    const session = new CampusSession()
    this.session = session
    this.editingPrice = false
    this.priceKey = ''
    this.busy = this.signedIn
    this.collapsed = []
    this.summaryClosed = false
    this.error = ''
    this.result = new BillResult()
    if (!this.signedIn) return
    try {
      const store = new HotWaterStore(this.getUIContext().getHostContext() as common.Context)
      await session.load(store)
      const key = 'bill_water_price_' + session.config.projectId
      const saved = await store.option(key)
      if (!session.current()) return
      this.price = parseWaterPrice(saved) || DEFAULT_WATER_PRICE
      this.priceKey = key
      const result = await session.bills(this.year, this.yearly ? 0 : this.month)
      if (!session.current()) return
      result.list = filterBillEntries(result.list, this.year, this.yearly ? 0 : this.month)
      this.result = result
      if (result.missing.length) {
        RecentDiagnostics.record(DiagnosticEvent.BILLS_ERROR)
        this.error = result.missing.join('、') + ' 月未同步，汇总仅含已取得的账单'
      }
    } catch (error) {
      if (session.current()) this.error = readable(error)
    } finally {
      if (this.session === session) this.busy = false
    }
  }

  private async savePrice(): Promise<void> {
    const next = parseWaterPrice(this.priceDraft)
    const session = this.session
    if (!next || this.savingPrice || !this.priceKey) return
    if (!session.current()) {
      this.priceError = '账号已更新，请重新打开账单'
      return
    }
    this.savingPrice = true
    try {
      const store = new HotWaterStore(this.getUIContext().getHostContext() as common.Context)
      await store.setOption(this.priceKey, String(next), () => session.current())
      if (session.current()) {
        this.price = next
        this.editingPrice = false
      } else if (session === this.session) {
        this.priceError = '账号已更新，请重新打开账单'
      }
    } catch (error) {
      this.priceError = '保存失败，请稍后重试'
    } finally {
      this.savingPrice = false
    }
  }

  @Builder
  private PriceEditor() {
    Column({ space: 12 }) {
      Text('按学校保存在本机，仅用于估算各账期的用水量，不影响实际扣款。')
        .fontSize(14).fontColor(this.colors.secondary)
      Text('水价（元/升）').fontSize(14).fontColor(this.colors.primary).fontWeight(FontWeight.Medium)
      TextInput({ text: this.priceDraft, placeholder: String(DEFAULT_WATER_PRICE) })
        .type(InputType.NUMBER_DECIMAL).height(48).fontSize(18).fontColor(this.colors.primary)
        .backgroundColor(this.colors.input).caretColor(this.colors.accent).enabled(!this.savingPrice)
        .onChange((value: string) => {
          this.priceDraft = value
          this.priceError = ''
        })
      if (!parseWaterPrice(this.priceDraft) || this.priceError) {
        Text(this.priceError || '请输入正数，整数和小数部分各最多 6 位').fontSize(12).fontColor(this.colors.error)
      }
      Button('恢复默认水价').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent)
        .enabled(!this.savingPrice).onClick(() => {
          this.priceDraft = String(DEFAULT_WATER_PRICE)
          this.priceError = ''
        })
      Row({ space: 12 }) {
        Button('取消').layoutWeight(1).height(46).backgroundColor(this.colors.soft).fontColor(this.colors.accent)
          .enabled(!this.savingPrice).onClick(() => this.editingPrice = false)
        Button('保存').layoutWeight(1).height(46).backgroundColor(this.colors.accent).fontColor(this.colors.onAccent)
          .enabled(!this.savingPrice && parseWaterPrice(this.priceDraft) > 0).onClick(() => this.savePrice())
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(20)
  }

  @Builder
  private PriceRow() {
    Row() {
      Text('水价  ' + this.price + ' 元/升').layoutWeight(1).fontColor(this.colors.secondary).fontSize(13)
      Text('修改水价').fontSize(13).fontColor(this.colors.accent).fontWeight(FontWeight.Medium)
    }.width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 }).borderRadius(14)
    .backgroundColor('#16' + this.colors.accent.slice(1))
    .onClick(() => {
      this.priceDraft = String(this.price)
      this.priceError = ''
      this.editingPrice = true
    })
    .bindSheet($$this.editingPrice, this.PriceEditor(), {
      title: { title: '修改水价' }, height: SheetSize.FIT_CONTENT, showClose: true, dragBar: true
    })
  }

  private options(year: boolean): SelectOption[] {
    const list: SelectOption[] = []
    const end = year ? this.now.getFullYear() - 2010 : this.year === this.now.getFullYear() ? this.now.getMonth() + 1 : 12
    for (let i = year ? 0 : 1; i <= end; i++) {
      list.push({ value: year ? (this.now.getFullYear() - i) + '年' : i + '月' })
    }
    return list
  }

  @Builder
  private Picker(year: boolean) {
    Column({ space: 2 }) {
      Text(year ? '年份' : '月份').fontSize(11).fontColor(this.colors.secondary).margin({ left: 12 })
      Select(this.options(year)).width('100%').backgroundColor(Color.Transparent).font({ size: 14 }).fontColor(this.colors.primary)
        .value(year ? this.year + '年' : this.month + '月')
        .selected(year ? this.now.getFullYear() - this.year : this.month - 1)
        .selectedOptionFontColor(this.colors.accent).selectedOptionBgColor(this.colors.soft)
        .onSelect((index: number) => {
          if (year) {
            this.year = this.now.getFullYear() - index
            if (!index) this.month = Math.min(this.month, this.now.getMonth() + 1)
          } else {
            this.month = index + 1
          }
          this.load()
        })
    }.layoutWeight(1).padding({ top: 10, bottom: 2 }).alignItems(HorizontalAlign.Start)
    .backgroundColor('#16' + this.colors.accent.slice(1)).borderRadius(14)
  }

  @Builder
  private Metric(label: string, value: string) {
    Column({ space: 6 }) {
      Text(label).fontSize(12).fontColor(this.colors.secondary)
      Text(value).fontWeight(FontWeight.Bold).fontSize(19).minFontSize(12).maxFontSize(19).maxLines(2)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  private toggle(period: string = ''): void {
    this.getUIContext().animateTo({ duration: this.theme.motion ? 260 : 0, curve: Curve.EaseInOut }, () => {
      if (period) this.collapsed = toggleBillGroupCollapsed(this.collapsed, period)
      else this.summaryClosed = !this.summaryClosed
    })
  }

  @Builder
  private Arrow(period: string = '') {
    SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(16).fontColor([this.colors.secondary])
      .rotate({ angle: (period ? this.collapsed.includes(period) : this.summaryClosed) ? -90 : 0 })
  }

  @Builder
  private Summary() {
    Column({ space: 16 }) {
      Row() {
        Text(this.year + (this.yearly ? '年度汇总' : '年' + this.month + '月汇总')).fontSize(16)
          .fontWeight(FontWeight.Medium).layoutWeight(1)
        this.Arrow()
      }.width('100%').accessibilityText(this.summaryClosed ? '展开账单汇总' : '收起账单汇总')
      .onClick(() => this.toggle())
      if (!this.summaryClosed) {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            this.Metric('金额合计', billTotal(this.result.list, false))
            this.Metric('消费笔数', this.result.list.length + ' 笔')
            this.Metric('用水量合计', billTotal(this.result.list, true, this.price))
          }.width('100%')
          if (this.result.list.some((b: CampusBill) => b.milliYuan < 0)) {
            Text(this.result.list.filter((b: CampusBill) => b.milliYuan < 0).length + ' 笔金额待同步，暂未计入合计')
              .fontColor(this.colors.secondary).fontSize(12)
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })))
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start).clip(true)
    .attributeModifier(new PanelMaterial(this.material, this.colors))
  }

  @Builder
  private Group(period: string, list: CampusBill[]) {
    Column({ space: 14 }) {
      Row() {
        Column({ space: 6 }) {
          Text(period.slice(0, 4) + '年' + Number(period.slice(5)) + '月').fontSize(16).fontWeight(FontWeight.Medium)
          Text(list.length + ' 笔 · ' + billTotal(list, false) + ' · ' + billTotal(list, true, this.price))
            .fontSize(12).fontColor(this.colors.secondary)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.Arrow(period)
      }.width('100%').accessibilityText((this.collapsed.includes(period) ? '展开' : '收起') + period + ' 账单明细')
      .onClick(() => this.toggle(period))
      if (!this.collapsed.includes(period)) {
        Column({ space: 14 }) {
          ForEach(list, (item: CampusBill) => {
            Divider().color(this.colors.border)
            Row({ space: 6 }) {
              Text(item.title).fontWeight(FontWeight.Medium).fontSize(16).layoutWeight(1)
              Text(billTotal([item], false)).fontWeight(FontWeight.Bold).fontSize(18).fontColor(this.colors.error)
            }.width('100%')
            Text(item.date).fontSize(12).fontColor(this.colors.secondary)
            Text('用水量：' + billTotal([item], true, this.price)).fontSize(13).fontColor(this.colors.accent)
            if (item.order) {
              Text('订单：' + item.order).fontSize(12).fontColor(this.colors.secondary)
            }
          }, (item: CampusBill) => item.id)
        }.width('100%').alignItems(HorizontalAlign.Start)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })))
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start).clip(true)
    .attributeModifier(new PanelMaterial(this.material, this.colors))
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text('账单').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.colors.primary)
        Blank()
        if (this.signedIn) {
          Button('刷新').fontSize(14).height(44).borderRadius(16).fontColor(this.colors.accent)
            .backgroundColor(this.colors.card).enabled(!this.busy).onClick(() => this.load())
        }
      }.width('100%')
      if (!this.signedIn || this.error.includes('登录')) {
        Column({ space: 12 }) {
          Text(this.signedIn ? '登录已失效' : '登录后查看账单').fontSize(18).fontWeight(FontWeight.Bold)
          Text(this.signedIn ? '请重新登录趣智校园，继续查看和同步账单。' : '登录趣智校园后，你的用水账单将在这里显示。')
            .fontSize(14).fontColor(this.colors.secondary)
          Button(this.signedIn ? '重新登录' : '去登录').backgroundColor(this.colors.accent).fontColor(this.colors.onAccent).width('100%').onClick(() => this.login())
        }.width('100%').padding(20).alignItems(HorizontalAlign.Start).attributeModifier(new PanelMaterial(this.material, this.colors))
      } else {
        Column({ space: 12 }) {
          ChoiceBar({ labels: ['月账单', '年汇总'], selected: this.yearly ? 1 : 0,
            changed: (index: number) => {
              this.yearly = index === 1
              this.load()
            } })
          Row({ space: 8 }) {
            this.Picker(true)
            if (!this.yearly) {
              this.Picker(false)
            }
          }.width('100%')
          if (this.priceKey) {
            this.PriceRow()
          }
        }.width('100%').padding(14).attributeModifier(new PanelMaterial(this.material, this.colors))
        if (this.busy) {
          Row({ space: 12 }) {
            LoadingProgress().width(22).height(22).color(this.colors.accent)
            Text('正在同步服务器账单…').fontSize(13).fontColor(this.colors.secondary)
          }
        }
        if (this.error) {
          Text(this.error).fontSize(13).fontColor(this.colors.error)
        }
        if (this.result.list.length) {
          this.Summary()
          ForEach(billPeriods(this.result.list), (key: string) => {
            this.Group(key, this.result.list.filter((b: CampusBill) => b.period === key))
          }, (key: string) => key + ':' + this.price)
        } else if (!this.busy && !this.error) {
          Text('本期暂无消费记录').padding(20).width('100%').fontColor(this.colors.secondary)
            .attributeModifier(new PanelMaterial(this.material, this.colors))
        }
      }
    }.padding({ bottom: 140 }).width('100%')
  }
}
