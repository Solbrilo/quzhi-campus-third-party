import { PaletteColors } from './Theme'
import { deviceInfo } from '@kit.BasicServicesKit'
import { uiMaterial } from '@kit.ArkUI'

// Avoid invoking API 26 attributes on the API 23 compatibility path.
export class LightMaterial implements AttributeModifier<CommonAttribute> {
  private mode: string
  private touch: boolean
  private tint: string

  constructor(mode: string, touch: boolean = false, tint: string = '') {
    this.mode = mode
    this.touch = touch
    this.tint = tint
  }

  applyNormalAttribute(attr: CommonAttribute): void {
    if (deviceInfo.sdkApiVersion >= 26 && deviceInfo.apiAvailable('26.0.0')) {
      if (this.mode === 'none') {
        attr.systemMaterial(uiMaterial.Material.empty)
        return
      }
      attr.systemMaterial(new uiMaterial.ImmersiveMaterial({
        style: this.touch ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.REGULAR,
        materialColor: this.tint || Color.Transparent,
        interactive: this.touch, lightEffect: { color: undefined }, applyShadow: true
      }))
    }
  }
}

// Keep the same fallback, blur strength and native material for every panel.
export class PanelMaterial extends LightMaterial {
  private colors: PaletteColors

  constructor(mode: string, colors: PaletteColors) {
    super(mode)
    this.colors = colors
  }

  applyNormalAttribute(attr: CommonAttribute): void {
    attr.borderRadius(this.colors.radius)
      .backgroundColor(this.colors.card)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { scale: this.colors.glass })
    super.applyNormalAttribute(attr)
  }
}
