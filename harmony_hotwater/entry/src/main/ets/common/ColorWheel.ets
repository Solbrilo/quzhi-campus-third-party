import { colorChannels, rgbHex } from './Theme'

export const WHEEL_RADIUS: number = 98
export const WHEEL_CENTER: number = WHEEL_RADIUS + 11 // Leave room for the handle at full saturation.

export class Hsv {
  hue: number = 0
  saturation: number = 0
  brightness: number = 1

  constructor(hex: string) {
    const c = colorChannels(hex)
    const max = Math.max(c[0], c[1], c[2])
    const delta = max - Math.min(c[0], c[1], c[2])
    this.brightness = max / 255
    if (!delta) return
    this.saturation = delta / max
    const sector = max === c[0] ? (c[1] - c[2]) / delta :
      max === c[1] ? 2 + (c[2] - c[0]) / delta : 4 + (c[0] - c[1]) / delta
    this.hue = (sector * 60 + 360) % 360
  }

  pick(x: number, y: number): void {
    const dx = x - WHEEL_CENTER
    const dy = y - WHEEL_CENTER
    const distance = Math.sqrt(dx * dx + dy * dy)
    if (distance > 0) this.hue = (Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360
    this.saturation = Math.min(1, distance / WHEEL_RADIUS)
  }

  offsetX(): number {
    return WHEEL_RADIUS * this.saturation * Math.cos(this.hue * Math.PI / 180)
  }

  offsetY(): number {
    return WHEEL_RADIUS * this.saturation * Math.sin(this.hue * Math.PI / 180)
  }

  hex(value: number = this.brightness): string {
    const c = value * this.saturation
    const x = c * (1 - Math.abs((this.hue / 60) % 2 - 1))
    const m = value - c
    const rgb = [[c, x, 0], [x, c, 0], [0, c, x], [0, x, c], [x, 0, c], [c, 0, x]][Math.floor(this.hue / 60) % 6]
    return rgbHex((rgb[0] + m) * 255, (rgb[1] + m) * 255, (rgb[2] + m) * 255)
  }
}
