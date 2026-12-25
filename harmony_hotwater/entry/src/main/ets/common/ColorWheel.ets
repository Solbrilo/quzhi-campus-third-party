import { colorChannels, rgbHex } from './Theme'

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

  hex(value: number = this.brightness): string {
    const c = value * this.saturation
    const x = c * (1 - Math.abs((this.hue / 60) % 2 - 1))
    const m = value - c
    const rgb = [[c, x, 0], [x, c, 0], [0, c, x], [0, x, c], [x, 0, c], [c, 0, x]][Math.floor(this.hue / 60) % 6]
    return rgbHex((rgb[0] + m) * 255, (rgb[1] + m) * 255, (rgb[2] + m) * 255)
  }
}
