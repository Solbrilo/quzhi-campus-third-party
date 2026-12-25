import { PaletteColors } from '../common/Theme'
import { ColorMetrics, LengthMetrics, SegmentButtonV2ItemOptions, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI'
import { LightMaterial } from '../common/LightMaterial'

@Component
export struct ChoiceBar {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop labels: string[]
  @Prop selected: number
  @Prop firstDisabled: boolean = false
  changed: (index: number) => void = () => {}

  build() {
    TabSegmentButtonV2({
      items: new SegmentButtonV2Items(this.labels.map((label: string, i: number): SegmentButtonV2ItemOptions => {
        return { text: label, enabled: i !== 0 || !this.firstDisabled }
      })),
      selectedIndex: this.selected,
      $selectedIndex: (index: number) => {
        if (index !== this.selected && (index !== 0 || !this.firstDisabled)) this.changed(index)
      },
      itemFontColor: ColorMetrics.resourceColor(this.colors.secondary),
      itemSelectedFontColor: ColorMetrics.resourceColor(this.colors.accent),
      itemSelectedBackgroundColor: ColorMetrics.resourceColor(this.colors.soft),
      buttonBackgroundColor: ColorMetrics.resourceColor(this.colors.control),
      itemSelectedFontWeight: FontWeight.Bold,
      itemFontSize: LengthMetrics.fp(14),
      itemSelectedFontSize: LengthMetrics.fp(14),
      buttonMinHeight: LengthMetrics.vp(40)
    }).width('100%')
  }
}

@Component
export struct PageHeading {
  @StorageProp('waterColors') colors: PaletteColors = new PaletteColors()
  @Prop title: string
  back: () => void = () => {}
  @StorageProp('appearanceMaterialType') material: string = 'adaptive'

  build() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_backward')).fontSize(22).fontColor([this.colors.primary])
      }.width(48).height(48).backgroundColor(this.colors.card)
      .attributeModifier(new LightMaterial(this.material, true)).accessibilityText('返回').onClick(this.back)
      Text(this.title).fontSize(26).fontWeight(FontWeight.Bold).fontColor(this.colors.primary).layoutWeight(1)
    }.width('100%')
  }
}
