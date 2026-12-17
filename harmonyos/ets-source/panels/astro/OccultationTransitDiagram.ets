// 掩凌事件飞掠示意图（transit-finder 风格）：Canvas 绘制目标圆盘（太阳/月亮/行星/恒星）
// 与卫星/遮掩体飞掠轨迹。圆盘大小随目标视直径与相对角距缩放；月球按事发时刻绘制真实月相。
// 列表右侧图标与详情页题图共用；纯绘制，不访问网络或 store。
import {
  OccultationDiagramInput,
  OccultationDiagramModel,
  occultationDiagramModel
} from '../../common/derive/occultationDiagram'

@Component
export struct OccultationTransitDiagram {
  @Prop kind: string = ''
  @Prop targetKind: string = 'sun'
  @Prop separationDeg: number = -1
  @Prop targetDiameterArcsec: number = 0
  @Prop satelliteDiameterArcsec: number = 0
  @Prop localVisible: boolean = false
  @Prop eventJd: number = 0
  @Prop skyTrackPaDeg: number = -1
  @Prop skyOffsetPaDeg: number = -1
  @Prop seed: number = 1
  @Prop diagramHeight: number = 88
  @Prop diagramRadius: number = 10
  @Prop bleed: boolean = false
  @Prop showNorthBadge: boolean = false
  @Prop @Watch('onDiagramKeyChanged') diagramKey: string = ''
  @Prop nightMode: boolean = false
  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)

  onDiagramKeyChanged(): void {
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawScene()
  }

  private drawNorthBadge(ctx: CanvasRenderingContext2D, w: number, h: number): void {
    const r = Math.max(11.0, Math.min(14.0, h * 0.10))
    const cx = w - r - Math.max(8.0, r * 0.7)
    const cy = r + Math.max(8.0, r * 0.7)
    ctx.beginPath()
    ctx.arc(cx, cy, r, 0, Math.PI * 2)
    ctx.fillStyle = this.nightMode ? 'rgba(26, 6, 6, 0.72)' : 'rgba(10, 14, 28, 0.62)'
    ctx.fill()
    ctx.strokeStyle = this.nightMode ? 'rgba(240, 90, 70, 0.55)' : 'rgba(235, 240, 255, 0.48)'
    ctx.lineWidth = Math.max(0.8, r * 0.075)
    ctx.stroke()
    // Upward arrow (celestial north is always up in the diagram).
    ctx.beginPath()
    ctx.moveTo(cx, cy - r * 0.66)
    ctx.lineTo(cx + r * 0.30, cy - r * 0.02)
    ctx.lineTo(cx, cy - r * 0.17)
    ctx.lineTo(cx - r * 0.30, cy - r * 0.02)
    ctx.closePath()
    ctx.fillStyle = this.nightMode ? '#FF8A70' : '#F3F7FF'
    ctx.fill()
    ctx.font = 'bold ' + Math.max(8.0, r * 0.72).toFixed(1) + 'vp sans-serif'
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillStyle = this.nightMode ? '#FF8A70' : '#F3F7FF'
    ctx.fillText('N', cx, cy + r * 0.45)
  }

  private drawStars(ctx: CanvasRenderingContext2D, w: number, h: number, seed: number): void {
    for (let i = 0; i < 16; i++) {
      const a = Math.sin((i + 1) * 12.9898 + seed * 0.37) * 43758.5453
      const b = Math.sin((i + 1) * 78.233 + seed * 1.13) * 43758.5453
      const fx = a - Math.floor(a)
      const fy = b - Math.floor(b)
      const size = 0.55 + 0.75 * (((i * 7 + seed) % 5) / 5.0)
      ctx.beginPath()
      ctx.arc(fx * w, fy * h, size, 0, Math.PI * 2)
      ctx.fillStyle = this.nightMode
        ? (i % 3 === 0 ? 'rgba(255,150,130,0.62)' : 'rgba(220,110,92,0.42)')
        : (i % 3 === 0 ? 'rgba(230,238,255,0.62)' : 'rgba(196,210,245,0.42)')
      ctx.fill()
    }
  }

  private drawMoonLitPhase(ctx: CanvasRenderingContext2D, cx: number, cy: number,
    radius: number, illumination: number, waxing: boolean, color: string): void {
    const k = Math.max(0.0, Math.min(1.0, illumination))
    ctx.beginPath()
    if (waxing) {
      ctx.arc(cx, cy, radius, -Math.PI * 0.5, Math.PI * 0.5, false)
      if (k <= 0.5) {
        const rx = radius * (1.0 - 2.0 * k)
        if (rx > 0.05) ctx.ellipse(cx, cy, rx, radius, 0, Math.PI * 0.5, -Math.PI * 0.5, true)
        else ctx.lineTo(cx, cy - radius)
      } else {
        const rx = radius * (2.0 * k - 1.0)
        if (rx > 0.05) ctx.ellipse(cx, cy, rx, radius, 0, Math.PI * 0.5, Math.PI * 1.5, false)
        else ctx.lineTo(cx, cy - radius)
      }
    } else {
      ctx.arc(cx, cy, radius, Math.PI * 1.5, Math.PI * 0.5, true)
      if (k <= 0.5) {
        const rx = radius * (1.0 - 2.0 * k)
        if (rx > 0.05) ctx.ellipse(cx, cy, rx, radius, 0, Math.PI * 0.5, Math.PI * 1.5, false)
        else ctx.lineTo(cx, cy - radius)
      } else {
        const rx = radius * (2.0 * k - 1.0)
        if (rx > 0.05) ctx.ellipse(cx, cy, rx, radius, 0, Math.PI * 0.5, -Math.PI * 0.5, true)
        else ctx.lineTo(cx, cy - radius)
      }
    }
    ctx.closePath()
    ctx.fillStyle = color
    ctx.fill()
  }

  private drawScene(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    const input: OccultationDiagramInput = {
      kind: this.kind,
      targetKind: this.targetKind,
      separationDeg: this.separationDeg,
      targetDiameterArcsec: this.targetDiameterArcsec,
      satelliteDiameterArcsec: this.satelliteDiameterArcsec,
      localVisible: this.localVisible,
      eventJd: this.eventJd,
      skyTrackPaDeg: this.skyTrackPaDeg,
      skyOffsetPaDeg: this.skyOffsetPaDeg,
      seed: this.seed,
      nightMode: this.nightMode
    }
    const model: OccultationDiagramModel = occultationDiagramModel(input)
    const bg = ctx.createLinearGradient(0, 0, 0, h)
    bg.addColorStop(0, model.skyTop)
    bg.addColorStop(1, model.skyBottom)
    ctx.fillStyle = bg
    ctx.fillRect(0, 0, w, h)
    if (model.showStars) this.drawStars(ctx, w, h, Math.abs(Math.floor(this.seed)))

    const cx = this.bleed ? w * 0.82 : w * 0.5
    const cy = this.bleed ? h * 0.47 : h * 0.5
    const radius = Math.min(w, h) * model.diskRadiusRatio

    if (model.isLunar) {
      // Earthshine base disk + geometrically correct lit phase (crescent/gibbous/full).
      ctx.beginPath()
      ctx.arc(cx, cy, radius, 0, Math.PI * 2)
      ctx.fillStyle = model.diskShadowColor
      ctx.fill()
      const illum = model.moonIllumination
      if (illum >= 0.985) {
        ctx.beginPath()
        ctx.arc(cx, cy, radius, 0, Math.PI * 2)
        ctx.fillStyle = model.diskColor
        ctx.fill()
      } else if (illum > 0.015) {
        this.drawMoonLitPhase(ctx, cx, cy, radius, illum, model.moonWaxing, model.diskColor)
      }
      ctx.beginPath()
      ctx.arc(cx, cy, radius, 0, Math.PI * 2)
      ctx.strokeStyle = this.nightMode ? 'rgba(240,120,100,0.24)' : 'rgba(220,230,255,0.20)'
      ctx.lineWidth = Math.max(0.8, radius * 0.03)
      ctx.stroke()
    } else {
      ctx.beginPath()
      ctx.arc(cx, cy, radius * 1.14, 0, Math.PI * 2)
      ctx.fillStyle = model.glowColor
      ctx.fill()
      ctx.beginPath()
      ctx.arc(cx, cy, radius, 0, Math.PI * 2)
      ctx.fillStyle = model.diskColor
      ctx.fill()
      if (model.isPlanet) {
        ctx.beginPath()
        ctx.arc(cx - radius * 0.18, cy - radius * 0.22, radius * 0.42, 0, Math.PI * 2)
        ctx.fillStyle = 'rgba(255,255,255,0.22)'
        ctx.fill()
      } else if (model.isAsteroid) {
        ctx.beginPath()
        ctx.arc(cx + radius * 0.2, cy + radius * 0.1, radius * 0.95, 0, Math.PI * 2)
        ctx.fillStyle = 'rgba(20,24,42,0.92)'
        ctx.fill()
      }
    }

    const angleRad = model.trackAngleDeg * Math.PI / 180.0
    const dirX = Math.cos(angleRad)
    const dirY = Math.sin(angleRad)
    const normalX = -dirY
    const normalY = dirX
    const signedOffset = radius * model.trackOffsetRatio
    const closestX = cx + normalX * signedOffset
    const closestY = cy + normalY * signedOffset
    const halfLen = Math.max(w, h) * 0.85
    ctx.strokeStyle = model.trackColor
    ctx.lineWidth = Math.max(1.3, Math.min(w, h) * 0.014)
    ctx.lineCap = 'round'
    ctx.beginPath()
    ctx.moveTo(closestX - dirX * halfLen, closestY - dirY * halfLen)
    ctx.lineTo(closestX + dirX * halfLen, closestY + dirY * halfLen)
    ctx.stroke()

    const arrow = Math.max(2.8, Math.min(w, h) * 0.05 * model.satelliteMarkerScale)
    ctx.beginPath()
    ctx.moveTo(closestX + dirX * arrow * 1.55, closestY + dirY * arrow * 1.55)
    ctx.lineTo(closestX - dirX * arrow * 0.72 + normalX * arrow * 0.78,
      closestY - dirY * arrow * 0.72 + normalY * arrow * 0.78)
    ctx.lineTo(closestX - dirX * arrow * 0.72 - normalX * arrow * 0.78,
      closestY - dirY * arrow * 0.72 - normalY * arrow * 0.78)
    ctx.closePath()
    ctx.fillStyle = model.markerColor
    ctx.fill()
    if (model.isTransit) {
      ctx.beginPath()
      ctx.arc(closestX - dirX * arrow * 1.8, closestY - dirY * arrow * 1.8, arrow * 0.38, 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(245,248,255,0.76)'
      ctx.fill()
    }
    if (this.showNorthBadge) this.drawNorthBadge(ctx, w, h)
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(this.diagramHeight)
      .borderRadius(this.diagramRadius)
      .clip(true)
      .onReady(() => { this.drawScene() })
      .accessibilityLevel('no')
  }
}
