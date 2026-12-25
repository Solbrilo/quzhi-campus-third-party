class WidgetStorageInit {
  statusText: string = '待配置'
  statusTone: string = 'idle'
  balance: string = '--'
  alias: string = ''
  updated: string = ''
  opened: boolean = false
  startedAt: number = 0
  busySince: number = 0
  dimension: number = 2
}

const widgetStorage: LocalStorage = new LocalStorage(new WidgetStorageInit())

@Entry(widgetStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('statusText') statusText: string = '待配置'
  @LocalStorageProp('statusTone') statusTone: string = 'idle'
  @LocalStorageProp('balance') balance: string = '--'
  @LocalStorageProp('alias') alias: string = ''
  @LocalStorageProp('updated') updated: string = ''
  @LocalStorageProp('opened') opened: boolean = false
  @LocalStorageProp('startedAt') startedAt: number = 0
  @LocalStorageProp('busySince') busySince: number = 0
  @LocalStorageProp('dimension') dimension: number = 2
  @State heightVp: number = 168
  @State now: number = Date.now()
  private timer: TextTimerController = new TextTimerController()

  private configured(): boolean {
    return this.statusTone !== 'idle'
  }

  private busy(): boolean {
    return this.busySince > 0 && this.now - this.busySince < 180000
  }

  private timing(): boolean {
    return this.statusTone === 'active' && this.startedAt > 0 && !this.busy()
  }

  private dot(): ResourceColor {
    if (this.busy()) return $r('app.color.widget_muted')
    if (this.statusTone === 'active') return $r('app.color.widget_using')
    if (this.statusTone === 'ready') return $r('app.color.widget_idle')
    if (this.statusTone === 'occupied') return $r('app.color.widget_occupied')
    if (this.statusTone === 'error') return $r('app.color.widget_offline')
    return $r('app.color.widget_muted')
  }

  private label(): string {
    if (this.busy()) return '处理中'
    if (this.dimension !== 1) return this.statusText + (this.dimension >= 3 && this.alias ? '  ·  ' + this.alias : '')
    if (!this.configured()) return '未配置'
    if (this.statusTone === 'active') return '用水中'
    if (this.statusTone === 'occupied') return '占用'
    if (this.statusTone === 'ready') return '空闲'
    return this.statusText
  }

  private meta(): string {
    if (this.busy()) return '请稍候'
    if (!this.configured()) return '登录并绑定设备'
    if (this.statusTone === 'settling') return '等待余额更新'
    if (this.statusTone === 'error' || this.statusTone === 'unknown') return '请刷新确认'
    return this.updated ? this.updated + ' 更新' : ''
  }

  private elapsed(): string {
    const seconds = Math.max(0, Math.floor((this.now - this.startedAt) / 1000))
    const hours = Math.floor(seconds / 3600)
    const minutes = Math.floor(seconds / 60) % 60
    return (hours > 0 ? hours + ':' : '') + (minutes < 10 ? '0' : '') + minutes +
      ':' + (seconds % 60 < 10 ? '0' : '') + seconds % 60
  }

  private home(config: boolean = false): void {
    postCardAction(this, {
      action: 'router', abilityName: 'EntryAbility', params: { widgetAction: config ? 'config' : 'home' }
    })
  }

  private request(action: string): void {
    if (this.busy()) return
    if (!this.configured()) {
      this.home(action !== 'close')
      return
    }
    postCardAction(this, { action: 'message', params: { widgetAction: action } })
  }

  @Builder
  private Header() {
    Row({ space: 6 }) {
      Row().width(8).height(8).borderRadius(4).backgroundColor(this.dot())
      Text(this.label()).layoutWeight(1).fontSize(this.dimension === 4 ? 15 : 12)
        .fontColor($r('app.color.widget_ink')).fontWeight(FontWeight.Medium)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Image($r('app.media.widget_refresh')).width(32).height(32).padding(6)
        .backgroundColor($r('app.color.widget_control')).borderRadius(16)
        .border({ width: 1, color: $r('app.color.widget_edge') })
        .accessibilityText('刷新余额和设备状态').opacity(this.busy() ? 0.6 : 1)
        .onClick(() => this.request('refresh'))
    }.width('100%').height(32).padding({ left: 4 })
  }

  @Builder
  private Balance() {
    Column() {
      if (this.heightVp >= 145) {
        Text(this.statusTone === 'settling' ? '上次余额' : '可用余额').fontSize(this.dimension === 4 ? 14 : 11).maxLines(1)
          .fontColor($r('app.color.widget_muted'))
      }
      Text('¥ ' + this.balance).width('100%').maxLines(1).fontWeight(FontWeight.Bold)
        .height(this.dimension === 4 ? 54 : this.heightVp < 145 ? 24 : 32)
        .fontSize(this.dimension === 4 ? 42 : 27).minFontSize(12).maxFontSize(this.dimension === 4 ? 42 : 27)
        .textAlign(this.dimension === 3 ? TextAlign.Start : TextAlign.Center)
        .fontColor($r('app.color.widget_ink'))
    }.width(this.dimension === 3 ? '48%' : '100%').alignItems(this.dimension === 3 ? HorizontalAlign.Start : HorizontalAlign.Center)
  }

  @Builder
  private Metadata() {
    Column() {
      if (this.timing()) {
        if (this.dimension === 4 || (this.dimension === 3 && this.heightVp >= 155)) {
          Text('本次用水时长').fontSize(this.dimension === 4 ? 13 : 11)
            .fontColor($r('app.color.widget_muted')).maxLines(1)
        }
        Text((this.dimension === 2 ? '已用水 ' : '') + this.elapsed())
          .fontColor($r('app.color.widget_control_ink')).width('100%').maxLines(1)
          .textAlign(this.dimension === 3 ? TextAlign.End : TextAlign.Center)
          .fontSize(this.dimension === 2 ? 12 : this.dimension === 3 ? 26 : 28)
          .minFontSize(10).maxFontSize(this.dimension === 2 ? 12 : this.dimension === 3 ? 26 : 28)
          .height(this.dimension === 2 ? 16 : 32)
      } else {
        Text(this.meta()).fontColor($r('app.color.widget_muted')).maxLines(1)
          .fontSize(this.dimension === 4 ? 15 : this.dimension === 3 ? 13 : 11)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.width(this.dimension === 3 ? '48%' : '100%').alignItems(this.dimension === 3 ? HorizontalAlign.End : HorizontalAlign.Center)
  }

  @Builder
  private Track() {
    Stack({ alignContent: Alignment.Start }) {
      Row() {
        Text(this.busy() ? '稍候' : !this.configured() ? '去配置' : this.opened ? '关热水' : '开热水')
          .width('50%').height('100%').textAlign(TextAlign.Center)
          .fontSize(15).minFontSize(10).maxFontSize(15).maxLines(1).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_action_text'))
          .onClick(() => this.request(this.opened ? 'close' : 'open'))
      }.width('100%').height('100%').justifyContent(this.opened ? FlexAlign.Start : FlexAlign.End)
      Row({ space: 4 }) {
        Text(this.dimension === 1 ? this.label() : '主页')
          .fontSize(13).minFontSize(10).maxFontSize(13).maxLines(1).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_ink'))
        if (this.dimension === 1) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(this.dot())
        }
      }.width('50%').height('100%').justifyContent(FlexAlign.Center)
      .borderRadius(48).backgroundColor($r('app.color.widget_thumb'))
      .translate({ x: this.opened ? '100%' : '0%' }).animation({ duration: 220, curve: Curve.EaseOut })
      .accessibilityText(this.label() + '，打开应用').onClick(() => this.home())
    }.width('100%').height(this.dimension === 1 ? '100%' : Math.max(34, Math.min(54, this.heightVp * 0.26)))
    .padding(3).borderRadius(48)
    .linearGradient({ direction: GradientDirection.RightBottom, colors: [
      [this.opened ? $r('app.color.widget_stop_start') : $r('app.color.widget_active_start'), 0],
      [this.opened ? $r('app.color.widget_stop_end') : $r('app.color.widget_active_end'), 1]
    ] })
  }

  @Builder
  private Action(open: boolean) {
    Text(this.busy() ? '处理中' : !this.configured() ? (open ? '去配置' : '打开应用') :
      (open ? '开启热水' : '关闭热水'))
      .layoutWeight(1).height('100%').textAlign(TextAlign.Center).fontWeight(FontWeight.Bold)
      .maxLines(1).fontSize(14).minFontSize(10).maxFontSize(14)
      .fontColor(open !== this.opened ? $r('app.color.widget_action_text') : $r('app.color.widget_control_ink'))
      .borderRadius(48).border({ width: open === this.opened ? 1 : 0, color: $r('app.color.widget_edge') })
      .linearGradient({ direction: GradientDirection.RightBottom, colors: [
        [open === this.opened ? $r('app.color.widget_control') :
          (open ? $r('app.color.widget_active_start') : $r('app.color.widget_stop_start')), 0],
        [open === this.opened ? $r('app.color.widget_control') :
          (open ? $r('app.color.widget_active_end') : $r('app.color.widget_stop_end')), 1]
      ] }).opacity(this.busy() ? 0.65 : 1)
      .onClick(() => this.request(open ? 'open' : 'close'))
  }

  build() {
    Stack() {
      Column() {
        if (this.dimension !== 1) {
          this.Header()
          if (this.dimension === 3) {
            Row() {
              this.Balance()
              this.Metadata()
            }.width('100%').layoutWeight(1).justifyContent(FlexAlign.SpaceBetween).padding({ left: 4, right: 4 })
          } else {
            Column({ space: this.dimension === 4 ? 14 : 1 }) {
              this.Balance()
              if (this.dimension === 4 || this.heightVp >= 174) {
                this.Metadata()
              }
            }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          }
        }
        if (this.dimension <= 2) {
          this.Track()
        } else {
          Row({ space: 8 }) {
            this.Action(true)
            this.Action(false)
          }.width('100%').height(this.heightVp < 150 ? 36 : 42)
        }
      }.width('100%').height(this.dimension === 1 ? Math.min(68, this.heightVp) : '100%')
      .padding(this.dimension === 1 ? 4 : this.dimension === 2 ? 9 : 12)
      .linearGradient({ direction: GradientDirection.RightBottom, colors: [
        [$r('app.color.widget_surface_top'), 0], [$r('app.color.widget_surface_bottom'), 1]
      ] })
      .border({ width: 1, color: $r('app.color.widget_edge') }).borderRadius(this.dimension === 1 ? 52 : 26)
      .onClick(() => this.home())

      if ((this.timing() && (this.dimension >= 3 || (this.dimension === 2 && this.heightVp >= 174))) || this.busy()) {
        // Use the native timer only as a tick source. Resume from the persisted start, including on API 23.
        TextTimer({ controller: this.timer }).format('mm:ss').width(1).height(1).opacity(0)
          .onTimer(() => this.now = Date.now())
          .onAppear(() => {
            this.now = Date.now()
            this.timer.start()
          })
      }
    }.width('100%').height('100%').onSizeChange((_old: SizeOptions, size: SizeOptions) => {
      if (Number(size.height) > 0) this.heightVp = Number(size.height)
    })
  }
}
