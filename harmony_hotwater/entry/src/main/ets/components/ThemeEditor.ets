import { common } from '@kit.AbilityKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { effectKit } from '@kit.ArkGraphics2D'
import { Theme, CUSTOM, PALETTES, ThemeCommit, PaletteColors, ANIMATIONS, rgbHex } from '../common/Theme'
import { WaterRing } from './WaterRing'
import { ColorEditor } from './ColorEditor'
import { LightMaterial } from '../common/LightMaterial'

@Component
export struct ThemeEditor {
  @Link draft: Theme
  @Link editing: boolean
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  @State busy: boolean = false
  @State note: string = ''
  @State closed: number[] = []
  private paletteScroll: Scroller = new Scroller()
  private saveTimer: number = -1
  @StorageProp('appearanceDark') dark: boolean = false
  @State phoneWidth: number = 180
  @Prop greeting: string = '早上好！'
  private commit: ThemeCommit = new ThemeCommit()
  private ctx?: common.Context
  private alive: boolean = true
  private startX: number = 0
  private startY: number = 0
  private scaleStart: number = 1

  aboutToAppear(): void {
    this.ctx = this.getUIContext().getHostContext() as common.Context
  }

  aboutToDisappear(): void {
    this.alive = false
    if (this.saveTimer !== -1) this.persist()
  }

  private persist(): void {
    clearTimeout(this.saveTimer)
    this.saveTimer = -1
    if (!this.ctx) return
    this.commit.save(this.ctx, this.draft).catch(() => {
      if (this.alive) this.note = '主题未能保存，请稍后重试'
    })
  }

  private scheduleSave(): void {
    clearTimeout(this.saveTimer)
    this.saveTimer = setTimeout(() => this.persist(), 160)
  }

  private resetCrop(): void {
    this.draft.zoom = 1
    this.draft.x = 0
    this.draft.y = 0
  }

  private async choose(): Promise<void> {
    if (!this.ctx || this.busy) return
    this.busy = true
    this.note = ''
    const ctx = this.ctx
    let pending = ''
    try {
      const picker = new photoAccessHelper.PhotoViewPicker()
      const selected = await picker.select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1 })
      if (!selected.photoUris.length || !this.alive) return
      const sourceFile = await fs.open(selected.photoUris[0], fs.OpenMode.READ_ONLY)
      const src = image.createImageSource(sourceFile.fd)
      try {
        const size = (await src.getImageInfo()).size
        const factor = Math.min(1, 2048 / Math.max(size.width, size.height))
        const pixels = await src.createPixelMap({ desiredSize: {
          width: Math.max(1, Math.round(factor * size.width)), height: Math.max(1, Math.round(factor * size.height))
        } })
        const packer = image.createImagePacker()
        try {
          const color = await (await effectKit.createColorPicker(pixels)).getMainColor()
          if (!this.alive) return
          const file = 'wallpaper_' + Date.now() + '.jpg'
          pending = file
          const out = await fs.open(ctx.filesDir + '/' + file, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY)
          try {
            await packer.packToFile(pixels, out.fd, { format: 'image/jpeg', quality: 88 })
          } finally {
            await fs.close(out)
          }
          if (!this.alive || !this.editing) return
          this.draft.image = file
          this.draft.background = rgbHex(color.red, color.green, color.blue)
          this.resetCrop()
          pending = ''
          this.persist()
        } finally {
          await pixels.release()
          await packer.release()
        }
      } finally {
        await src.release()
        await fs.close(sourceFile)
      }
    } catch (error) {
      this.note = '图片读取失败，请选择其他图片'
    } finally {
      this.busy = false
      if (pending) await Theme.clearImage(ctx, pending).catch(() => {})
    }
  }

  @Builder
  private Control(title: string, max: number, change: (n: number) => void) {
    Column({ space: 3 }) {
      Text(title === '圆角' ? '圆角 · ' + Math.round(this.draft.corner) : title === '卡片模糊度' ?
        '卡片模糊度 · ' + Math.round(this.draft.cardBlur / 32 * 100) + '%' : title).fontSize(13).fontColor(this.colors.secondary)
      Slider({ value: title === '圆角' ? this.draft.corner : title === '卡片模糊度' ? this.draft.cardBlur : this.draft.blur,
        min: 0, max: max, step: 1 }).width('100%')
        .selectedColor(this.colors.accent).blockColor(this.colors.accent)
        .onChange((n: number) => {
          change(n)
          this.scheduleSave()
        })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private PreviewTab(icon: Resource, label: string) {
    Column({ space: 1 }) {
      SymbolGlyph(icon).fontSize(this.phoneWidth * 0.055)
        .fontColor([label === '用水' ? this.colors.accent : this.colors.secondary])
      Text(label).fontSize(this.phoneWidth * 0.032).fontColor(label === '用水' ? this.colors.accent : this.colors.secondary)
    }.layoutWeight(1)
  }

  @Builder
  private Phone() {
    Stack() {
      Column().width('100%').height('100%')
        .linearGradient({ angle: 155, colors: [[this.colors.background, 0], [this.colors.background, 0.52],
          [this.colors.end, 1]] })
      if (this.draft.palette === CUSTOM && this.draft.image) {
        Image('file://' + this.ctx?.filesDir + '/' + this.draft.image).objectFit(ImageFit.Cover)
          .width('100%').height('100%').blur(this.draft.blur * this.phoneWidth / 390)
          .opacity(this.dark ? 0.66 : 0.91)
          .scale({ x: this.draft.zoom, y: this.draft.zoom })
          .translate({ x: this.draft.x + '%', y: this.draft.y + '%' })
        Column().width('100%').height('100%').linearGradient({ angle: 180,
          colors: [[(this.dark ? '#94' : '#61') + this.colors.background.slice(1), 0], [Color.Transparent, 0.5],
            [(this.dark ? '#A3' : '#66') + this.colors.background.slice(1), 1]] })
      }
      Column({ space: this.phoneWidth * 0.027 }) {
        Row() {
          Text('9:41').fontSize(this.phoneWidth * 0.031)
          Blank()
          Circle().width(this.phoneWidth * 0.023).height(this.phoneWidth * 0.023).fill('#15191E')
          Blank()
          Text('5G  ▰').fontSize(this.phoneWidth * 0.03)
        }.width('100%')
        Row() {
          Text(this.greeting).fontSize(this.phoneWidth * 0.078).fontWeight(FontWeight.Bold).layoutWeight(1)
          SymbolGlyph($r('sys.symbol.bell')).fontSize(this.phoneWidth * 0.06).fontColor([this.colors.primary]).padding(this.phoneWidth * 0.03)
            .backgroundColor(this.colors.card).borderRadius(40)
        }.width('100%')
        Text('●  已连接').fontSize(this.phoneWidth * 0.035).fontColor(this.colors.success)
        Column({ space: this.phoneWidth * 0.024 }) {
          Row({ space: this.phoneWidth * 0.04 }) {
            Column() {
              Text('可用余额').fontSize(this.phoneWidth * 0.034)
              Text('¥ 26.80').fontSize(this.phoneWidth * 0.09).fontWeight(FontWeight.Bold)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            SymbolGlyph($r('sys.symbol.wallet')).fontSize(this.phoneWidth * 0.055).fontColor([this.colors.onAccent])
              .padding(this.phoneWidth * 0.025).borderRadius(24).backgroundColor(this.colors.accent)
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(this.phoneWidth * 0.055).fontColor([this.colors.accent])
          }.width('100%')
          Text('热水已关闭').fontSize(this.phoneWidth * 0.032)
          Row() {
            Text('设备：301 宿舍热水器').fontSize(this.phoneWidth * 0.032).layoutWeight(1)
            Text('切换设备').fontSize(this.phoneWidth * 0.032).fontColor(this.colors.accent)
          }.width('100%')
          Text('账号：演示账号').fontSize(this.phoneWidth * 0.032)
        }.padding(this.phoneWidth * 0.04).width('100%').alignItems(HorizontalAlign.Start)
        .backgroundColor(this.colors.card).borderRadius(this.draft.radius * this.phoneWidth / 390)
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { scale: this.draft.glass })
        Stack() {
          if (this.editing) {
            WaterRing({ effect: this.draft.effect, ink: this.colors.accent, diameter: this.phoneWidth * 0.74,
              motion: this.draft.motion })
          }
          Text('开').width(this.phoneWidth * 0.58).height(this.phoneWidth * 0.58).textAlign(TextAlign.Center)
            .fontSize(this.phoneWidth * 0.15).fontWeight(FontWeight.Bold).fontColor(this.colors.softText)
            .backgroundColor(this.colors.power)
            .borderRadius(this.draft.powerCorner * this.phoneWidth / 390)
            .border({ width: 1, color: '#38' + this.colors.accent.slice(1), radius: this.draft.powerCorner * this.phoneWidth / 390 })
            .shadow({ radius: 14, color: '#45' + this.colors.accent.slice(1), offsetY: 3 })
        }.width('100%').layoutWeight(1)
        Row() {
          this.PreviewTab($r('sys.symbol.drop'), '用水')
          this.PreviewTab($r('sys.symbol.list_square_bill'), '账单')
          this.PreviewTab($r('sys.symbol.gearshape'), '设置')
        }.alignSelf(ItemAlign.Center).width('91%').height(this.phoneWidth * 0.14).borderRadius(30)
        .backgroundColor(this.colors.card)
      }.width('100%').height('100%').alignItems(HorizontalAlign.Start).padding(this.phoneWidth * 0.05)
      .hitTestBehavior(HitTestMode.None)
    }.width(this.phoneWidth).height(this.phoneWidth * 2.16).clip(true).borderRadius(this.phoneWidth * 0.095)
    .border({ width: this.phoneWidth * 0.02, color: '#15191E', radius: this.phoneWidth * 0.095 })
    .backgroundColor(this.colors.background)
      .gesture(GestureGroup(GestureMode.Parallel,
        PanGesture().onActionStart(() => {
          this.startX = this.draft.x
          this.startY = this.draft.y
        }).onActionUpdate((e: GestureEvent) => {
          if (!this.editing || !this.draft.image) return
          const limit = (this.draft.zoom - 1) * 50
          this.draft.x = Math.max(-limit, Math.min(limit, this.startX + e.offsetX * 100 / this.phoneWidth))
          this.draft.y = Math.max(-limit, Math.min(limit, this.startY + e.offsetY * 100 / (this.phoneWidth * 2.16)))
          this.scheduleSave()
        }),
        PinchGesture().onActionStart(() => this.scaleStart = this.draft.zoom)
          .onActionUpdate((e: GestureEvent) => {
            if (!this.editing || !this.draft.image) return
            this.draft.zoom = Math.max(1, Math.min(4, this.scaleStart * e.scale))
            const limit = (this.draft.zoom - 1) * 50
            this.draft.x = Math.max(-limit, Math.min(limit, this.draft.x))
            this.draft.y = Math.max(-limit, Math.min(limit, this.draft.y))
            this.scheduleSave()
          })
      ))
  }

  private isSelected(index: number, palette: boolean): boolean {
    return (palette ? this.draft.palette : this.draft.animation) === index
  }

  @Builder
  private Chip(name: string, index: number, palette: boolean) {
    Button(name).fontSize(15).height(46).borderRadius(20).padding({ left: 16, right: 16 })
      .fontWeight(this.isSelected(index, palette) ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.isSelected(index, palette) || !palette ? this.colors.accent : this.colors.primary)
      .backgroundColor(this.isSelected(index, palette) ? this.colors.soft : this.colors.card)
      .border({ width: 1, radius: 20, color: this.isSelected(index, palette) ? this.colors.accent : Color.Transparent })
      .onClick(() => {
        if (palette) this.draft.palette = index
        else {
          this.draft.animation = index
          this.draft.motion = true
        }
        this.persist()
      })
  }

  @Builder
  private Palettes() {
    Scroll(this.paletteScroll) {
      Row({ space: 8 }) {
        ForEach(PALETTES, (name: string, index: number) => {
          this.Chip(name, index, true)
        })
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
    .onAppear(() => {
      if (this.draft.palette > 2) this.paletteScroll.scrollTo({ xOffset: (this.draft.palette - 1) * 70, yOffset: 0 })
    })
    Text(this.draft.description).fontSize(13).fontColor(this.colors.secondary)
    if (this.draft.palette === CUSTOM) {
      Button('编辑自定义主题').width('100%').height(50).fontSize(15)
        .backgroundColor(this.colors.accent).fontColor(this.colors.onAccent)
        .onClick(() => this.editing = true)
    }
  }

  @Builder
  private Section(title: string, index: number) {
    Column({ space: 12 }) {
      Row() {
        Text(title).fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(16).fontColor([this.colors.secondary])
          .rotate({ angle: this.closed.includes(index) ? -90 : 0 })
      }.width('100%').height(32).onClick(() => {
        this.closed = this.closed.includes(index) ? this.closed.filter((n: number) => n !== index) : this.closed.concat([index])
      })
      if (!this.closed.includes(index)) {
        if (index === 0) {
          Button(this.busy ? '正在处理图片…' : '选择背景图片').width('100%').height(48)
            .fontColor(this.colors.onAccent).backgroundColor(this.colors.accent)
            .enabled(!this.busy).onClick(() => this.choose())
          if (this.draft.image) {
            Button('使用背景颜色').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent)
              .onClick(() => {
                this.draft.image = ''
                this.resetCrop()
                this.persist()
              })
            Text('在上方手机中拖动图片，双指缩放').fontSize(13).fontColor(this.colors.secondary)
            Button('重置构图').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent).onClick(() => {
              this.resetCrop()
              this.persist()
            })
            this.Control('模糊度', 24, (n: number) => this.draft.blur = n)
          }
          ColorEditor({ label: this.draft.image ? '图片协调底色' : '背景颜色', value: this.draft.background,
            changed: (color: string) => {
              this.draft.background = color
              this.scheduleSave()
            } })
        } else if (index === 1) {
          ColorEditor({ label: '主题色', value: this.draft.customAccent, changed: (color: string) => {
            this.draft.customAccent = color
            this.scheduleSave()
          } })
          this.Control('圆角', 36, (n: number) => this.draft.corner = n)
          this.Control('卡片模糊度', 32, (n: number) => this.draft.cardBlur = n)
        } else {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(ANIMATIONS, (name: string, i: number) => {
                this.Chip(name, i, false)
              })
            }
          }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
          Text('图片仅保存在本机。构图、模糊和颜色均实时预览。').fontSize(12).fontColor(this.colors.secondary)
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(this.colors.radius)
    .backgroundColor(this.colors.card).attributeModifier(new LightMaterial(this.material))
  }

  build() {
    Column({ space: 14 }) {
      Stack() {
        this.Phone()
      }.width('100%').layoutWeight(this.editing ? 48 : 75)
      .onAreaChange((old: Area, area: Area) => {
        this.phoneWidth = Math.max(1, Math.min(Number(area.width), Number(area.height) / 2.16))
      })
      Column({ space: 10 }) {
        if (this.note) {
          Text(this.note).fontColor(this.colors.error).fontSize(13)
        }
        if (this.editing) {
          Row() {
            Text('自定义主题').fontWeight(FontWeight.Bold).layoutWeight(1)
            Button('完成').buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(this.colors.accent)
              .onClick(() => this.editing = false)
          }.width('100%')
          Scroll() {
            Column({ space: 14 }) {
              this.Section('背景', 0)
              this.Section('卡片与控件', 1)
              this.Section('开关动效', 2)
            }.width('100%').padding({ bottom: 16 })
          }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
        } else {
          Scroll() {
            Column({ space: 14 }) {
              this.Palettes()
            }.width('100%').alignItems(HorizontalAlign.Start)
          }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
        }
      }.width('100%').layoutWeight(this.editing ? 52 : 25).constraintSize({ minHeight: 150 })
    }.width('100%').height('100%')
  }
}
