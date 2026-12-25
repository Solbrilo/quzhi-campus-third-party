import { common } from '@kit.AbilityKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { HotWaterStore } from './HotWaterStore'
import { ConfigFlowBridge } from './ConfigFlowBridge'

const LEGACY_COLORS: string[] = ['#1667CC', '#007665', '#7854AF', '#995D27', '#006E91', '#BE4E34', '#404957']
export const COLORS: string[] = ['#3A67B3', '#246C5C', '#70529D', '#845B32', '#176C89', '#9B4729', '#3C4B45']
export const PALETTES: string[] = ['澄空', '青屿', '暮紫', '暖砂', '潮汐', '余晖', '墨序', '自定义']
export const CUSTOM = 7
export const ANIMATIONS: string[] = ['流转', '涟漪', '日晕', '刻度', '齿轮']
const DARK_COLORS = ['#AFC4FF', '#8DD9C2', '#CBB9F8', '#E8C199', '#8BD6EA', '#FFBA91', '#D6DDD8']
const LIGHT_BASE = ['#EAF2FF', '#ECF4EF', '#F2EEFA', '#F7F0E6', '#EDF6F8', '#FFF3E9', '#F1F3EF']
const DARK_BASE = ['#0C1625', '#111E1C', '#1A1726', '#221C17', '#0D2029', '#281A17', '#191D1B']

export function rgbHex(r: number, g: number, b: number): string {
  return '#' + [r, g, b].map((n: number) => Math.round(n).toString(16).padStart(2, '0')).join('').toUpperCase()
}

export function colorChannels(hex: string): number[] {
  return [1, 3, 5].map((i: number) => parseInt(hex.slice(i, i + 2), 16))
}

function linearRgb(color: string): number[] {
  return colorChannels(color).map((n: number) => {
    const c = n / 255
    return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
  })
}

function luminance(color: string): number {
  const v = linearRgb(color)
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
}

// Compose Color.lerp interpolates in Oklab. The final linear transform cancels
// between the two conversions, so interpolate the cube roots of LMS directly.
function lms(color: string): number[] {
  const v = linearRgb(color)
  return [Math.cbrt(0.4122214708 * v[0] + 0.5363325363 * v[1] + 0.0514459929 * v[2]),
    Math.cbrt(0.2119034982 * v[0] + 0.6806995451 * v[1] + 0.1073969566 * v[2]),
    Math.cbrt(0.0883024619 * v[0] + 0.2817188376 * v[1] + 0.6299787005 * v[2])]
}

function srgb(value: number): number {
  const v = Math.max(0, Math.min(1, value))
  return 255 * (v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055)
}

function blend(a: string, b: string, weight: number): string {
  const from = lms(a)
  const to = lms(b)
  const c = from.map((n: number, i: number) => Math.pow(n + (to[i] - n) * weight, 3))
  return rgbHex(srgb(4.0767416621 * c[0] - 3.3077115913 * c[1] + 0.2309699292 * c[2]),
    srgb(-1.2684380046 * c[0] + 2.6097574011 * c[1] - 0.3413193965 * c[2]),
    srgb(-0.0041960863 * c[0] - 0.7034186147 * c[1] + 1.707614701 * c[2]))
}

function alpha(color: string, opacity: number): string {
  return '#' + Math.round(opacity * 255).toString(16).padStart(2, '0').toUpperCase() + color.slice(1)
}

function within(value: number, min: number, max: number, fallback: number): number {
  return Number.isFinite(value) ? Math.min(max, Math.max(min, value)) : fallback
}

// Custom controls are retained even when a preset is active.
export class Theme {
  palette: number = 0
  customAccent: string = '#3674AE'
  background: string = '#F0F4F8'
  image: string = ''
  zoom: number = 1
  x: number = 0
  y: number = 0
  blur: number = 0
  corner: number = 24
  cardBlur: number = 16
  animation: number = 1
  motion: boolean = true

  get radius(): number {
    return this.palette === CUSTOM ? this.corner : [24, 24, 24, 24, 27.6, 20.4, 12][this.palette]
  }

  get glass(): number {
    return this.palette === CUSTOM ? this.cardBlur / 32 : 0.8
  }

  get powerCorner(): number {
    return [114, 114, 114, 114, 80, 104, 46, 114][this.palette]
  }

  get effect(): number {
    return this.palette === CUSTOM ? this.animation : [0, 0, 0, 0, 1, 2, 3][this.palette]
  }

  get description(): string {
    if (this.palette < 4) return '通透玻璃 · 轻盈流转'
    return ['海蓝 · 柔润轮廓 · 涟漪', '陶橙 · 温暖弧面 · 日晕', '石墨 · 利落线条 · 刻度',
      '让每一处都合你心意'][this.palette - 4]
  }

  static parse(raw: string): Theme {
    const theme = new Theme()
    if (!raw) return theme
    try {
      const data = JSON.parse(raw) as Record<string, Object>
      const legacy = data['palette'] === undefined
      const old = String(data['accent'] || '').toUpperCase()
      const preset = Math.max(COLORS.indexOf(old), LEGACY_COLORS.indexOf(old))
      const file = String(data['image'] || '')
      if (/^wallpaper_[0-9]+\.jpg$/.test(file)) theme.image = file
      theme.palette = legacy ? (theme.image || (preset < 0 && /^#[0-9A-F]{6}$/.test(old)) ? CUSTOM : Math.max(0, preset)) :
        Math.round(within(Number(data['palette']), 0, CUSTOM, 0))
      const color = legacy && theme.palette === CUSTOM ? old : String(data['customAccent'])
      if (/^#[0-9A-F]{6}$/i.test(color)) theme.customAccent = color.toUpperCase()
      const background = String(data['background'])
      if (/^#[0-9A-F]{6}$/i.test(background)) theme.background = background.toUpperCase()
      theme.corner = within(Number(data[legacy ? 'radius' : 'corner']), 0, 36, 24)
      theme.cardBlur = within(legacy ? Number(data['glass']) * 0.32 : Number(data['cardBlur']), 0, 32, 16)
      theme.blur = within(Number(data['blur']), 0, 24, 0)
      theme.zoom = within(Number(data['zoom']), 1, 4, 1)
      const limit = (theme.zoom - 1) * 50
      theme.x = within(Number(data['x']), -limit, limit, 0)
      theme.y = within(Number(data['y']), -limit, limit, 0)
      theme.animation = Math.round(within(Number(data['animation']), 0, ANIMATIONS.length - 1, 1))
      theme.motion = data['motion'] !== false
    } catch (error) {
      return new Theme()
    }
    return theme
  }

  static async load(store: HotWaterStore): Promise<Theme> {
    return Theme.parse(await store.option('theme'))
  }

  static async clearImage(ctx: common.Context, file: string): Promise<void> {
    if (!/^wallpaper_[0-9]+\.jpg$/.test(file)) return
    const path = ctx.filesDir + '/' + file
    if (await fs.access(path)) await fs.unlink(path)
  }
}

export class PaletteColors {
  accent: string
  onAccent: string
  background: string
  primary: string
  secondary: string
  soft: string
  card: string
  input: string
  radius: number
  glass: number

  name: string
  end: string
  power: string
  outer: string
  inner: string
  softText: string
  border: string
  success: string
  warning: string
  error: string
  control: string
  overlay: string

  constructor(theme: Theme = new Theme(), dark: boolean = false) {
    const i = theme.palette
    this.name = PALETTES[i]
    this.radius = theme.radius
    this.glass = theme.glass
    this.background = (dark ? DARK_BASE : LIGHT_BASE)[i] || theme.background
    this.accent = (dark ? DARK_COLORS : COLORS)[i] || theme.customAccent
    this.success = dark ? '#9AE4C5' : '#16724F'
    this.warning = dark ? '#FFD38A' : '#8A5200'
    this.error = dark ? '#FFB39C' : '#B84B36'
    if (i === 0) {
      this.primary = dark ? '#F2F7FF' : '#11213B'
      this.secondary = dark ? '#A9B7CE' : '#606D86'
      this.onAccent = dark ? '#11213B' : '#F7FAFF'
      this.card = dark ? '#EB2C3035' : '#99FFFFFF'
      this.control = dark ? '#E616202F' : '#80FFFFFF'
      this.overlay = dark ? '#F01B2A40' : '#8AFFFFFF'
      this.soft = dark ? '#263A5C' : '#D9E9FF'
      this.input = dark ? '#80243248' : '#50FFFFFF'
      this.outer = dark ? '#221B2A40' : '#22FFFFFF'
      this.inner = dark ? '#23314155' : '#46FFFFFF'
      this.softText = dark ? '#D9E8FF' : '#23457D'
      this.border = dark ? '#2854677E' : '#24416B9A'
    } else if (i === CUSTOM) {
      const bg = theme.background
      this.background = dark ? blend(bg, '#11161C', 0.84) :
        theme.image || luminance(bg) < 0.45 ? blend(bg, '#F9F8F5', 0.9) : bg
      const raw = theme.customAccent
      this.accent = dark && luminance(raw) < 0.38 ? blend(raw, '#FFFFFF', 0.48) :
        !dark && luminance(raw) > 0.45 ? blend(raw, '#17212C', 0.5) : raw
      this.primary = dark ? '#F4F6FA' : '#17212C'
      this.secondary = blend(this.primary, this.background, 0.28)
      this.onAccent = luminance(this.accent) > 0.45 ? '#14202A' : '#FFFFFF'
      const panel = blend(this.background, this.primary, 0.045)
      this.card = alpha(panel, 0.62)
      this.control = alpha(panel, 0.9)
      this.overlay = alpha(panel, 0.96)
      this.input = blend(this.background, this.accent, 0.1)
      this.soft = blend(this.background, this.accent, 0.12)
      this.softText = this.accent
      this.outer = alpha(this.accent, 0.07)
      this.inner = alpha(panel, 0.45)
      this.border = alpha(this.primary, 0.12)
    } else {
      const panel = blend(this.background, dark ? '#FFFFFF' : this.accent, dark ? 0.085 : 0.035)
      this.primary = blend(dark ? '#FFFFFF' : '#171B24', this.accent, 0.08)
      this.secondary = blend(this.primary, this.background, dark ? 0.32 : 0.35)
      this.onAccent = dark ? this.background : '#FFFFFF'
      this.card = alpha(panel, dark ? 0.9 : 0.74)
      this.control = alpha(panel, 0.8)
      this.overlay = alpha(panel, 0.94)
      this.soft = blend(this.background, this.accent, dark ? 0.15 : 0.12)
      this.softText = this.accent
      this.input = alpha(this.soft, 0.55)
      this.outer = alpha(this.soft, 0.16)
      this.inner = alpha(panel, 0.2)
      this.border = alpha(this.accent, 0.18)
    }
    this.end = i === 4 || i === 5 ? blend(this.background, this.accent, 0.09) : this.background
    this.power = blend(this.background, this.accent, 0.07)
  }

  nativeTheme(): CustomTheme {
    return { colors: { brand: this.accent, fontEmphasize: this.accent, iconEmphasize: this.accent,
      iconSubEmphasize: this.accent, backgroundEmphasize: this.accent, compBackgroundEmphasize: this.accent,
      warning: this.warning, alert: this.error, confirm: this.success,
      interactiveActive: this.accent, interactiveFocus: this.accent, fontPrimary: this.primary,
      fontSecondary: this.secondary, iconPrimary: this.primary, iconSecondary: this.secondary,
      fontOnPrimary: this.onAccent, iconOnPrimary: this.onAccent } }
  }
}

export function publishTheme(theme: Theme, dark: boolean): void {
  AppStorage.setOrCreate('waterColors', new PaletteColors(theme, dark))
}

export class ThemeCommit {
  private clear: number = ConfigFlowBridge.getDataClearGeneration()
  private static writes: Promise<void> = Promise.resolve()

  save(ctx: common.Context, theme: Theme): Promise<void> {
    const snapshot = JSON.stringify(theme)
    const image = theme.image
    const current = (): boolean => ConfigFlowBridge.isDataClearGenerationCurrent(this.clear)
    const task = ThemeCommit.writes.then(async () => {
      if (!current()) return
      const store = new HotWaterStore(ctx)
      const old = await Theme.load(store)
      await store.setOption('theme', snapshot, current)
      if (current() && old.image !== image) await Theme.clearImage(ctx, old.image)
    })
    ThemeCommit.writes = task.catch(() => {})
    return task
  }
}
