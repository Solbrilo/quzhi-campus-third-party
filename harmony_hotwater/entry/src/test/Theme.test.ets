import { describe, expect, it } from '@ohos/hypium'
import { Theme, PaletteColors, CUSTOM, COLORS, PALETTES } from '../main/ets/common/Theme'
import { Hsv, WHEEL_CENTER, WHEEL_RADIUS } from '../main/ets/common/ColorWheel'

export default function themeTest() {
  describe('theme', () => {
    it('matchesPaletteOrderAndAnimationChoices', 0, () => {
      expect(PALETTES.join(',')).assertEqual('澄空,青屿,暮紫,暖砂,潮汐,余晖,墨序,自定义')
      const t = new Theme()
      for (let i = 0; i < CUSTOM; i++) {
        t.palette = i
        expect(new PaletteColors(t).accent).assertEqual(COLORS[i])
        expect(t.effect).assertEqual([0, 0, 0, 0, 1, 2, 3][i])
        expect(new PaletteColors(t, true).accent === COLORS[i]).assertFalse()
      }
    })

    it('restoresCustomColorsAndCropIndependentlyOfPreset', 0, () => {
      const t = Theme.parse('{"accent":"#3A67B3","image":"wallpaper_123.jpg","zoom":2,"x":20,"radius":31}')
      expect(t.palette).assertEqual(CUSTOM)
      t.customAccent = '#9B4729'
      t.animation = 4
      t.palette = 6
      const restored = Theme.parse(JSON.stringify(t))
      expect(restored.radius).assertEqual(12)
      expect(restored.effect).assertEqual(3)
      restored.palette = CUSTOM
      expect(restored.customAccent).assertEqual('#9B4729')
      expect(restored.image).assertEqual('wallpaper_123.jpg')
      expect(restored.radius).assertEqual(31)
      expect(restored.x).assertEqual(20)
      expect(restored.effect).assertEqual(4)
    })

    it('migratesOlderThemesAndBoundsCustomControls', 0, () => {
      expect(Theme.parse('{"accent":"#007665"}').palette).assertEqual(1)
      expect(Theme.parse('{"accent":"#abcdef"}').customAccent).assertEqual('#ABCDEF')
      const t = Theme.parse('{"palette":7,"corner":42,"blur":35,"cardBlur":80,"image":"../invalid","x":50}')
      expect(t.corner).assertEqual(36)
      expect(t.blur).assertEqual(24)
      expect(t.glass).assertEqual(1)
      expect(t.image).assertEqual('')
      expect(t.x).assertEqual(0)
      expect(Theme.parse('not-json').palette).assertEqual(0)
    })

    it('keepsLightAndDarkAccentTextReadable', 0, () => {
      const t = new Theme()
      t.palette = CUSTOM
      t.customAccent = '#000000'
      expect(new PaletteColors(t, true).accent === '#000000').assertFalse()
      t.customAccent = '#FFFFFF'
      expect(new PaletteColors(t, false).accent === '#FFFFFF').assertFalse()
      t.background = '#EAF1E8'
      expect(new PaletteColors(t, false).background).assertEqual('#EAF1E8')
      expect(new PaletteColors(t, true).background === '#EAF1E8').assertFalse()
    })

    it('matchesAndroidDarkSurfacesAndText', 0, () => {
      const t = new Theme()
      const sky = new PaletteColors(t, true)
      expect(sky.background).assertEqual('#0C1625')
      expect(sky.card).assertEqual('#EB2C3035')
      expect(sky.primary).assertEqual('#F2F7FF')
      expect(sky.secondary).assertEqual('#A9B7CE')
      expect(sky.accent).assertEqual('#AFC4FF')
      expect(sky.softText).assertEqual('#D9E8FF')
      const bases = ['#0C1625', '#111E1C', '#1A1726', '#221C17', '#0D2029', '#281A17', '#191D1B']
      bases.forEach((bg: string, i: number) => {
        t.palette = i
        const colors = new PaletteColors(t, true)
        expect(colors.name).assertEqual(PALETTES[i])
        expect(colors.background).assertEqual(bg)
        expect(colors.end === colors.background).assertEqual(i !== 4 && i !== 5)
      })
    })

    it('matchesClockwiseWheelStopsAndClampsOutsideDrags', 0, () => {
      const color = new Hsv('#FFFFFF')
      const stops = ['#FF0000', '#FFFF00', '#00FF00', '#00FFFF', '#0000FF', '#FF00FF']
      stops.forEach((hex: string, i: number) => {
        const angle = i * Math.PI / 3
        color.pick(WHEEL_CENTER + 120 * Math.cos(angle), WHEEL_CENTER + 120 * Math.sin(angle))
        expect(color.hex()).assertEqual(hex)
        expect(Math.abs(color.offsetX() - WHEEL_RADIUS * Math.cos(angle)) < 0.001).assertTrue()
        expect(Math.abs(color.offsetY() - WHEEL_RADIUS * Math.sin(angle)) < 0.001).assertTrue()
      })
    })

    it('keepsHueAndSelectionWhenBrightnessIsZero', 0, () => {
      const color = new Hsv('#000000')
      color.pick(WHEEL_CENTER, WHEEL_CENTER - WHEEL_RADIUS / 2)
      expect(color.hex()).assertEqual('#000000')
      expect(color.hex(1)).assertEqual('#BF80FF')
      expect(color.hue).assertEqual(270)
      expect(color.saturation).assertEqual(0.5)
      color.pick(WHEEL_CENTER, WHEEL_CENTER)
      expect(color.hex(1)).assertEqual('#FFFFFF')
      expect(color.hue).assertEqual(270)
      expect(color.saturation).assertEqual(0)
    })

    it('roundTripsColorWheelAndHex', 0, () => {
      COLORS.concat(['#000000', '#FFFFFF', '#555555', '#B11C35']).forEach((color: string) => {
        expect(new Hsv(color).hex()).assertEqual(color)
      })
    })
  })
}
