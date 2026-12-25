import { PaletteColors } from '../common/Theme'
import { ChoiceBar } from './NativeControls'
import { PanelMaterial } from '../common/LightMaterial'

interface DemoImage {
  label: string
  ratio: number
  detail: Resource
  full: Resource
  darkDetail: Resource
  darkFull: Resource
}

const SHOTS: DemoImage[] = [
  { label: '使用码与浴室空闲情况', ratio: 630 / 296,
    detail: $r('app.media.whats_new_modes_detail'), full: $r('app.media.whats_new_modes'),
    darkDetail: $r('app.media.whats_new_modes_dark_detail'), darkFull: $r('app.media.whats_new_modes_dark') },
  { label: '热水开关与已绑定的设备', ratio: 630 / 198,
    detail: $r('app.media.whats_new_home_detail'), full: $r('app.media.whats_new_home'),
    darkDetail: $r('app.media.whats_new_home_dark_detail'), darkFull: $r('app.media.whats_new_home_dark') },
  { label: '常用设备与收藏入口', ratio: 486 / 301,
    detail: $r('app.media.whats_new_favorites_detail'), full: $r('app.media.whats_new_favorites'),
    darkDetail: $r('app.media.whats_new_favorites_dark_detail'), darkFull: $r('app.media.whats_new_favorites_dark') },
  { label: '余额旁的本次扣款', ratio: 362 / 135,
    detail: $r('app.media.whats_new_receipt_detail'), full: $r('app.media.whats_new_receipt'),
    darkDetail: $r('app.media.whats_new_receipt_dark_detail'), darkFull: $r('app.media.whats_new_receipt_dark') }
]

@Component
export struct Highlights {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @StorageProp('appearanceDark') dark: boolean = false
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'
  @Prop version: string
  @Prop motion: boolean = true
  close: () => void = () => {}
  @State index: number = 0
  @State mode: number = 0
  @State enlarged: boolean = false
  private pager: SwiperController = new SwiperController()
  private titles: string[] = ['两种用水方式', '收藏常用热水器', '关水后看扣款']
  private icons: Resource[] = [$r('sys.symbol.drop'), $r('sys.symbol.heart'), $r('sys.symbol.list_square_bill')]
  private descriptions: string[] = [
    '在热水器上输入使用码即可用水，无需绑定。还能按楼层查看浴室空闲情况。',
    '绑定热水器后，在首页轻点开关即可用水。绑定设备和开关热水都需要联网。',
    '收藏当前热水器，给它起个好记的名字。下次换楼层时，点「切换设备」就能找到它。',
    '关水后，余额会滚动到结算后的金额，旁边会短暂显示本次扣款。学校结算可能有延迟。'
  ]
  private paths: string[] = ['设置 → 显示与外观 → 首页显示双模式', '用水 → 热水开关 → 切换设备',
    '用水 → 可用余额 → 本次扣款']

  private shot(page: number): number {
    return page === 0 ? this.mode : page + 1
  }

  @Builder
  private FullImage() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.dark ? SHOTS[this.shot(this.index)].darkFull : SHOTS[this.shot(this.index)].full)
        .width('100%').height('100%').objectFit(ImageFit.Contain)
        .accessibilityText(SHOTS[this.shot(this.index)].label)
      Row() {
        Blank()
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([Color.White])
        }.width(44).height(44).backgroundColor('#99000000').accessibilityText('关闭全图')
        .onClick(() => this.enlarged = false)
      }.width('100%').align(Alignment.TopEnd).height('100%').alignItems(VerticalAlign.Top)
    }.width('100%').height('100%').padding({ top: 48, bottom: 24, left: 12, right: 12 })
    .backgroundColor('#F0000000').onClick(() => this.enlarged = false)
  }

  build() {
    Column({ space: 12 }) {
      Text('沐芳 · ' + this.version).width('100%').fontSize(13).fontColor(this.colors.secondary)
      Swiper(this.pager) {
        ForEach(this.titles, (title: string, i: number) => {
          Scroll() {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                SymbolGlyph(this.icons[i]).fontSize(19).fontColor([this.colors.accent])
                Text(title).fontWeight(FontWeight.Bold).fontSize(18).fontColor(this.colors.primary).layoutWeight(1)
                Button('示例全图').fontSize(12).height(36).padding({ left: 10, right: 10 })
                  .fontColor(this.colors.accent).backgroundColor(this.colors.soft)
                  .onClick(() => this.enlarged = true)
              }.width('100%')
              if (i === 0) {
                ChoiceBar({ labels: ['使用码', '热水开关'], selected: this.mode, changed: (v: number) => this.mode = v })
              }
              Image(this.dark ? SHOTS[this.shot(i)].darkDetail : SHOTS[this.shot(i)].detail)
                .width('100%').aspectRatio(SHOTS[this.shot(i)].ratio).objectFit(ImageFit.Contain)
                .border({ width: 1, color: this.colors.border, radius: 16 }).clip(true)
                .accessibilityText(SHOTS[this.shot(i)].label + '，点击查看全图')
                .onClick(() => this.enlarged = true)
              Text(this.descriptions[this.shot(i)]).fontSize(14).lineHeight(21).fontColor(this.colors.secondary)
              Text(this.paths[i]).fontSize(12).fontColor(this.colors.accent)
            }.alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 12, left: 16, right: 16 }).width('100%')
          }.width('100%').align(Alignment.Top).attributeModifier(new PanelMaterial(this.material, this.colors))
        })
      }.loop(false).itemSpace(18).indicator(false).layoutWeight(1).width('100%')
      .onChange((i: number) => this.index = i)
      Text((this.index + 1) + ' / ' + this.titles.length).fontSize(12).fontColor(this.colors.secondary)
      Button(this.index === this.titles.length - 1 ? '太棒啦！' : '下一项')
        .width('100%').height(48).buttonStyle(ButtonStyleMode.NORMAL).fontColor(this.colors.accent).onClick(() => {
          if (this.index === this.titles.length - 1) this.close()
          else this.pager.changeIndex(this.index + 1, this.motion)
        })
    }.width('100%').height('100%').padding({ left: 20, right: 20, bottom: 24 })
    .bindContentCover($$this.enlarged, this.FullImage(), ModalTransition.DEFAULT)
  }
}
