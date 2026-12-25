import { AnimatorResult } from '@kit.ArkUI'

@Component
export struct WaterRing {
  @Prop @Watch('restart') effect: number
  @Prop ink: string
  @Prop diameter: number = 288
  @Prop motion: boolean = true
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private player?: AnimatorResult
  private ready: boolean = false

  aboutToDisappear(): void {
    this.ready = false
    this.player?.cancel()
  }

  private restart(): void {
    if (!this.ready) return
    this.player?.cancel()
    this.draw(0.35)
    if (!this.motion) return
    const player = this.getUIContext().createAnimator({
      duration: this.effect === 1 ? 2100 : 1600, easing: 'linear', delay: 0,
      fill: 'none', direction: 'normal', iterations: -1, begin: 0, end: 1
    })
    player.onFrame = (phase: number) => {
      if (this.ready) this.draw(phase)
    }
    this.player = player
    player.play()
  }

  private arc(radius: number, opacity: number, width: number, angle: number = 0, length: number = 2 * Math.PI): void {
    const c = this.canvas
    c.beginPath()
    c.globalAlpha = opacity
    c.lineWidth = width
    c.arc(0, 0, radius, angle, angle + length)
    c.stroke()
  }

  private stroke(x: number, y: number, endX: number, endY: number, opacity: number, width: number): void {
    const c = this.canvas
    c.beginPath()
    c.globalAlpha = opacity
    c.lineWidth = width
    c.moveTo(x, y)
    c.lineTo(endX, endY)
    c.stroke()
  }

  private draw(phase: number): void {
    const c = this.canvas
    const turn = 2 * Math.PI
    c.clearRect(0, 0, c.width, c.height)
    c.save()
    c.translate(c.width / 2, c.height / 2)
    c.scale(c.width / 288, c.height / 288)
    c.strokeStyle = this.ink
    c.lineCap = 'round'
    if (this.effect === 1) {
      for (let i = 0; i < 3; i++) {
        const wave = (phase + i / 3) % 1
        this.arc(117 + wave * 25, (1 - wave) * 0.4, 2)
      }
    } else if (this.effect === 2) {
      c.rotate(phase * turn / 12)
      for (let i = 0; i < 24; i++) {
        const ray = 0.5 + 0.5 * Math.sin((i / 24 - phase) * turn)
        this.stroke(131, 0, 135 + ray * 7, 0, 0.16 + ray * 0.5, 3)
        c.rotate(turn / 24)
      }
    } else if (this.effect === 3) {
      for (let i = 0; i < 4; i++) {
        this.stroke(-83, -141, 83, -141, 0.14, 1)
        this.arcCorner()
        this.stroke(-16, -141, 16, -141, 0.85 - ((phase + i / 4) % 1) * 0.7, 3)
        c.rotate(turn / 4)
      }
    } else if (this.effect === 4) {
      this.arc(132, 0.2, 1)
      this.arc(135, 1, 2, phase * turn, 0.91)
      c.rotate(phase * turn / 8)
      for (let i = 0; i < 32; i++) {
        this.stroke(131, 0, 140, 0, i % 4 === 0 ? 0.8 : 0.35, i % 4 === 0 ? 3 : 1.5)
        c.rotate(turn / 32)
      }
    } else {
      const rotation = phase * turn - Math.sin(phase * turn) * 0.7
      for (let i = 0; i < 10; i++) {
        this.arc(129, 0.26 + 0.1 * Math.sin(phase * turn), 9, rotation + i * turn / 10, 0.32)
      }
    }
    c.restore()
  }

  private arcCorner(): void {
    this.canvas.beginPath()
    this.canvas.arc(83, -83, 58, -Math.PI / 2, 0)
    this.canvas.stroke()
  }

  build() {
    Canvas(this.canvas).width(this.diameter).height(this.diameter).hitTestBehavior(HitTestMode.None)
      .onReady(() => {
        this.ready = true
        this.restart()
      })
  }
}
