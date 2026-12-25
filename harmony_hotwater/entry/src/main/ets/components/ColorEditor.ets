import { PaletteColors } from '../common/Theme'
import { Hsv } from '../common/ColorWheel'

const SWATCHES: string[] = ['#F0F4F8', '#15232D', '#EAF1E8', '#3674AE', '#2C7762', '#9B4729', '#70529D']

@Component
export struct ColorEditor {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop label: string
  @Prop @Watch('sync') value: string
  changed: (hex: string) => void = () => {}
  @State expanded: boolean = false
  @State manual: boolean = false
  @State text: string = ''
  @State invalid: boolean = false
  @State hsv: Hsv = new Hsv('#FFFFFF')
  private last: string = ''

  aboutToAppear(): void {
    this.sync()
  }

  private sync(): void {
    if (this.last === this.value) return
    this.hsv = new Hsv(this.value)
    this.last = this.value
    this.text = this.value
    this.invalid = false
  }

  private publish(): void {
    this.text = this.hsv.hex()
    this.invalid = false
    if (this.text === this.last) return
    this.last = this.text
    this.changed(this.text)
  }

  private pick(x: number, y: number): void {
    const dx = x - 98
    const dy = y - 98
    this.hsv.hue = (Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360
    this.hsv.saturation = Math.min(1, Math.sqrt(dx * dx + dy * dy) / 98)
    this.publish()
  }

  @Builder
  private Wheel() {
    Stack() {
      Column().width(196).height(196).sweepGradient({ center: ['50%', '50%'], colors: [
        ['#FF0000', 0], ['#FFFF00', 1 / 6], ['#00FF00', 2 / 6], ['#00FFFF', 0.5],
        ['#0000FF', 4 / 6], ['#FF00FF', 5 / 6], ['#FF0000', 1]
      ] }).borderRadius(98).clip(true)
      Column().width(196).height(196).borderRadius(98)
        .radialGradient({ center: ['50%', '50%'], radius: 98, colors: [['#FFFFFFFF', 0], ['#00FFFFFF', 1]] })
      Circle().width(196).height(196).fill(Color.Black).opacity(1 - this.hsv.brightness)
      Circle().width(18).height(18).fill(this.value).stroke(Color.White).strokeWidth(2)
        .shadow({ radius: 4, color: '#88000000' })
        .translate({ x: 98 * this.hsv.saturation * Math.cos(this.hsv.hue * Math.PI / 180),
          y: 98 * this.hsv.saturation * Math.sin(this.hsv.hue * Math.PI / 180) })
    }.width(196).height(196).alignSelf(ItemAlign.Center)
    .accessibilityText('色轮，环绕选择色相，向中心减小饱和度')
    .priorityGesture(GestureGroup(GestureMode.Exclusive,
      PanGesture({ distance: 1 }).onActionUpdate((e: GestureEvent) => {
        if (e.fingerList.length) this.pick(e.fingerList[0].localX, e.fingerList[0].localY)
      }),
      TapGesture().onAction((e: GestureEvent) => {
        if (e.fingerList.length) this.pick(e.fingerList[0].localX, e.fingerList[0].localY)
      })
    ))
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.label).fontWeight(FontWeight.Medium).layoutWeight(1)
        Column().width(28).height(28).backgroundColor(this.value).borderRadius(8)
          .border({ width: 1, color: '#552F3740' })
        Button(this.expanded ? '收起选色' : '更多颜色').buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(this.colors.accent).onClick(() => this.expanded = !this.expanded)
      }.width('100%')
      if (this.expanded) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(SWATCHES, (color: string) => {
              Button({ type: ButtonType.Circle }) {
                Circle().width(27).height(27).fill(color).stroke('#552F3740').strokeWidth(1)
              }.width(40).height(40).backgroundColor(Color.Transparent).accessibilityText(this.label + ' ' + color)
              .border({ width: 2, radius: 20, color: color === this.value ? this.colors.accent : Color.Transparent })
              .onClick(() => this.changed(color))
            })
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
        this.Wheel()
        Row({ space: 8 }) {
          Text('明度').fontSize(13).fontColor(this.colors.secondary)
          Slider({ value: this.hsv.brightness, min: 0, max: 1, step: 0.005 }).layoutWeight(1)
            .trackColor(new LinearGradient([{ color: Color.Black, offset: 0 }, { color: this.hsv.hex(1), offset: 1 }]))
            .selectedColor(Color.Transparent).blockColor(this.value).blockBorderColor(Color.White).blockBorderWidth(2)
            .onChange((n: number) => {
              this.hsv.brightness = n
              this.publish()
            })
        }.width('100%')
        Button(this.manual ? '收起色值' : '输入色值').buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(this.colors.accent).onClick(() => this.manual = !this.manual)
        if (this.manual) {
          TextInput({ text: this.text, placeholder: this.label + ' · HEX' }).maxLength(7)
            .caretColor(this.colors.accent).onChange((s: string) => {
              this.text = s
              this.invalid = !/^#?[0-9a-fA-F]{6}$/.test(s)
              if (!this.invalid) this.changed('#' + s.replace('#', '').toUpperCase())
            })
          if (this.invalid) {
            Text('请输入六位颜色代码，例如 #3674AE').fontColor(this.colors.error).fontSize(12)
          }
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
