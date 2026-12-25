import { AnimatorResult } from '@kit.ArkUI'
import { DigitWheel } from '../common/CloseBalance'
import { PaletteColors } from '../common/Theme'

@Component
export struct BalanceAmount {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop balance: string
  @Prop previous: string
  @Prop @Watch('sync') waiting: boolean
  @Prop @Watch('sync') motion: boolean
  @Prop charge: string
  @State rolling: boolean = false
  @State available: number = 0
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private player?: AnimatorResult
  private wheels: DigitWheel[] = []
  private ready: boolean = false
  private finish: number = 0
  private target: string = ''

  aboutToDisappear(): void {
    this.ready = false
    this.stop()
  }

  private stop(): void {
    const active = this.player
    this.player = undefined
    active?.cancel()
    this.rolling = false
  }

  private sync(): void {
    if (!this.ready) return
    if (!this.motion) {
      this.stop()
      return
    }
    if (!this.waiting) return // The next frame reads the final balance after all props update.
    this.stop()
    this.finish = 0
    this.target = this.previous === '--' ? '0.00' : this.previous
    this.wheels = this.target.split('').reverse().map((digit: string, place: number) =>
      new DigitWheel(place, Number(digit) || 0))
    const player = this.getUIContext().createAnimator({
      duration: 60000, easing: 'linear', delay: 0, fill: 'none',
      direction: 'normal', iterations: 1, begin: 0, end: 60
    })
    player.onFrame = (seconds: number) => {
      if (this.player !== player) return
      if (!this.waiting && !this.finish) {
        if (this.balance === '--') {
          this.stop()
          return
        }
        this.target = this.balance
        for (let i = 0; i < this.target.length; i++) {
          const digit = this.target[this.target.length - 1 - i]
          if (digit === '.') continue
          if (!this.wheels[i]) this.wheels[i] = new DigitWheel(i, 0)
          this.finish = Math.max(this.finish, this.wheels[i].stop(seconds, Number(digit)))
        }
      }
      if (this.finish && (seconds >= this.finish || this.balance !== this.target)) {
        this.stop()
        return
      }
      this.draw(seconds)
    }
    player.onFinish = () => {
      if (this.player === player) this.rolling = false
    }
    this.player = player
    this.rolling = true
    player.play()
  }

  private draw(time: number): void {
    const c = this.canvas
    c.clearRect(0, 0, c.width, c.height)
    c.fillStyle = this.colors.primary
    c.textBaseline = 'middle'
    c.font = 'bold 34vp sans-serif'
    const size = Math.min(34, 34 * c.width / Math.max(1, c.measureText('¥ ' + this.target).width))
    c.font = 'bold ' + size + 'vp sans-serif'
    c.fillText('¥ ', 0, c.height / 2)
    let x = c.measureText('¥ ').width
    const width = c.measureText('0').width
    for (let i = 0; i < this.target.length; i++) {
      if (this.target[i] === '.') {
        c.fillText('.', x, c.height / 2)
        x += c.measureText('.').width
        continue
      }
      const phase = this.wheels[this.target.length - 1 - i].position(time)
      const first = Math.floor(phase)
      const y = (0.5 - (phase - first)) * c.height
      c.fillText(String(first % 10), x, y)
      c.fillText(String((first + 1) % 10), x, y + c.height)
      x += width
    }
  }

  private amountWidth(): number {
    // Currency, space and decimal separator, followed by the tabular digits.
    return 42 + Math.max(0, this.balance.length - 1) * 20
  }

  private compact(): boolean {
    return this.available < this.amountWidth() + 6 + Math.max(54, this.charge.length * 8 + 12)
  }

  @Builder
  private Badge(compact: boolean) {
    Column() {
      if (!compact) {
        Text('本次扣款').fontSize(10).lineHeight(12).fontColor(this.colors.secondary)
      }
      Text((compact ? '扣 ' : '') + this.charge).fontColor(this.colors.accent).fontSize(12)
        .fontWeight(FontWeight.Bold).maxLines(1).lineHeight(15)
    }.padding({ left: 6, right: 6, top: compact ? 0 : 2, bottom: compact ? 0 : 2 })
    .borderRadius(8).backgroundColor(this.colors.soft).accessibilityText('本次扣款 ' + this.charge)
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: -8 }))
      .animation({ duration: this.motion ? 180 : 0 }))
  }

  build() {
    Column({ space: 2 }) {
      Row({ space: 6 }) {
        Text('可用余额').fontSize(11).lineHeight(15).fontColor(this.colors.secondary)
        if (this.charge && this.compact()) {
          this.Badge(true)
        }
      }
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Start }) {
          Text(this.waiting ? '结算中' : '¥ ' + this.balance).fontSize(34).fontWeight(FontWeight.Bold)
            .minFontSize(16).maxFontSize(34).maxLines(1).fontColor(this.colors.primary).opacity(this.rolling ? 0 : 1)
          Canvas(this.canvas).width('100%').height(42).opacity(this.rolling ? 1 : 0)
            .onReady(() => {
              this.ready = true
              this.sync()
            })
        }.height(42).width(this.charge && !this.compact() ? this.amountWidth() : '100%').clip(true)
        .accessibilityGroup(true).accessibilityText(this.waiting ? '结算中' : '余额 ' + this.balance + ' 元')
        if (this.charge && !this.compact()) {
          this.Badge(false)
        }
      }.width('100%').justifyContent(FlexAlign.Start)
    }.width('100%').alignItems(HorizontalAlign.Start)
    .onAreaChange((_old: Area, area: Area) => this.available = Number(area.width))
  }
}
