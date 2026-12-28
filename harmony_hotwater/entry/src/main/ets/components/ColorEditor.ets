import { PaletteColors } from '../common/Theme'
import { Hsv, WHEEL_CENTER, WHEEL_RADIUS } from '../common/ColorWheel'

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

  private pick(event: GestureEvent): void {
    const finger = event.fingerList[0]
    if (!finger) return
    this.hsv.pick(finger.localX, finger.localY)
    this.publish()
  }

  @Builder
  private Wheel() {
    Stack({ alignContent: Alignment.Center }) {
      // Full-brightness HSV disk, red at 3 o'clock, hue clockwise, saturation = distance / radius.
      Image($r('app.media.hsv_wheel')).width(WHEEL_RADIUS * 2).height(WHEEL_RADIUS * 2)
        .objectFit(ImageFit.Fill).draggable(false).hitTestBehavior(HitTestMode.None)
      Stack({ alignContent: Alignment.Center }) {
        Column().width(21).height(21).borderRadius(11).backgroundColor('#55000000')
        Column().width(18).height(18).borderRadius(9).backgroundColor(this.hsv.hex())
          .border({ width: 2, color: Color.White, radius: 9 })
      }.translate({ x: this.hsv.offsetX(), y: this.hsv.offsetY() })
      .hitTestBehavior(HitTestMode.None)
    }.width(WHEEL_CENTER * 2).height(WHEEL_CENTER * 2).alignSelf(ItemAlign.Center)
    .accessibilityText('色轮，环绕选择色相，向中心减小饱和度')
    .priorityGesture(GestureGroup(GestureMode.Exclusive,
      PanGesture({ distance: 1 }).onActionStart((e: GestureEvent) => this.pick(e))
        .onActionUpdate((e: GestureEvent) => this.pick(e)),
      TapGesture().onAction((e: GestureEvent) => this.pick(e))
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
                Column().width(27).height(27).borderRadius(14).backgroundColor(color)
                  .border({ width: 1, color: '#552F3740', radius: 14 })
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
