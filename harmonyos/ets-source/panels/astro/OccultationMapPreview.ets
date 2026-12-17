// 卫星凌日/掩星详情页内嵌地图预览：自然地貌底图 + 统一掩凌覆盖物（带形/中心线/边界/不确定区/昼夜线/观测点）。
// 轻点打开 CalendarEclipsePetalModal 全屏交互地图（筛选/图层/点选重算）。离线可用，不联网。
import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { OccultationGeoPoint } from '../../common/derive/occultationEvents'
import { OccultationMapOverlay, OccultationOverlayPolyline } from '../../common/derive/occultationMap'
import { calendarText } from '../../state/AstronomyCalendarText'

function occultationPreviewColorAlpha(color: string): string {
  const clean = color.startsWith('#') ? color.slice(1) : color
  if (clean.length === 8) {
    const a = parseInt(clean.slice(0, 2), 16)
    const r = parseInt(clean.slice(2, 4), 16)
    const g = parseInt(clean.slice(4, 6), 16)
    const b = parseInt(clean.slice(6, 8), 16)
    if (Number.isNaN(a) || Number.isNaN(r) || Number.isNaN(g) || Number.isNaN(b)) return 'rgba(0,0,0,0)'
    return 'rgba(' + r.toString() + ',' + g.toString() + ',' + b.toString() + ',' + (a / 255).toFixed(3) + ')'
  }
  if (clean.length === 6) {
    const r = parseInt(clean.slice(0, 2), 16)
    const g = parseInt(clean.slice(2, 4), 16)
    const b = parseInt(clean.slice(4, 6), 16)
    if (Number.isNaN(r) || Number.isNaN(g) || Number.isNaN(b)) return 'rgba(0,0,0,0)'
    return 'rgb(' + r.toString() + ',' + g.toString() + ',' + b.toString() + ')'
  }
  return 'rgba(0,0,0,0)'
}

function occultationPreviewSplit(points: Array<OccultationGeoPoint>): Array<Array<OccultationGeoPoint>> {
  const segments: Array<Array<OccultationGeoPoint>> = []
  let current: Array<OccultationGeoPoint> = []
  let prevLon = 0
  let hasPrev = false
  for (let i = 0; i < points.length; i++) {
    const pt = points[i]
    if (hasPrev && Math.abs(pt.longitude - prevLon) > 90) {
      if (current.length >= 2) segments.push(current)
      current = []
    }
    current.push(pt)
    prevLon = pt.longitude
    hasPrev = true
  }
  if (current.length >= 2) segments.push(current)
  return segments
}

function occultationPreviewClampLat(v: number): number {
  return v < -89.5 ? -89.5 : (v > 89.5 ? 89.5 : v)
}

function occultationPreviewCircle(centerLatDeg: number, centerLonDeg: number,
  radiusKm: number, segments: number): Array<OccultationGeoPoint> {
  const earthRadiusKm = 6371.0
  const angDist = Math.max(1e-7, Math.min(0.35, radiusKm / earthRadiusKm))
  const deg2rad = Math.PI / 180
  const lat1 = centerLatDeg * deg2rad
  const lon1 = centerLonDeg * deg2rad
  const sinLat1 = Math.sin(lat1)
  const cosLat1 = Math.cos(lat1)
  const sinD = Math.sin(angDist)
  const cosD = Math.cos(angDist)
  const pts: Array<OccultationGeoPoint> = []
  for (let i = 0; i < segments; i++) {
    const brng = (i / segments) * Math.PI * 2
    const lat2 = Math.asin(Math.max(-1, Math.min(1,
      sinLat1 * cosD + cosLat1 * sinD * Math.cos(brng))))
    const lon2 = lon1 + Math.atan2(Math.sin(brng) * sinD * cosLat1,
      cosD - sinLat1 * Math.sin(lat2))
    let lonDeg = lon2 / deg2rad
    while (lonDeg > 180) lonDeg -= 360
    while (lonDeg < -180) lonDeg += 360
    pts.push({
      latitude: Math.max(-89.5, Math.min(89.5, lat2 / deg2rad)),
      longitude: lonDeg
    })
  }
  return pts
}

@Component
export struct OccultationMapPreview {
  @Prop @Watch('onPreviewOverlayChanged') mapOverlay: OccultationMapOverlay | undefined = undefined
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS
  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)
  onOpen?: () => void

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawOverlay()
  }

  onPreviewOverlayChanged(): void {
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawOverlay()
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private drawOverlay(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    ctx.clearRect(0, 0, w, h)
    ctx.fillStyle = this.c.isNight ? 'rgba(14, 10, 12, 0.22)' : 'rgba(130, 152, 182, 0.16)'
    ctx.fillRect(0, 0, w, h)
    ctx.strokeStyle = this.c.isNight ? 'rgba(255,140,120,0.10)' : 'rgba(255,255,255,0.14)'
    ctx.lineWidth = 0.6
    ctx.beginPath()
    ctx.moveTo(0, h * 0.5)
    ctx.lineTo(w, h * 0.5)
    ctx.moveTo(w * 0.5, 0)
    ctx.lineTo(w * 0.5, h)
    ctx.stroke()

    const overlay = this.mapOverlay
    if (overlay !== undefined) {
      for (let p = 0; p < overlay.polygons.length; p++) {
        const polygon = overlay.polygons[p]
        const segments = occultationPreviewSplit(polygon.points)
        ctx.fillStyle = occultationPreviewColorAlpha(polygon.fillColor)
        for (let s = 0; s < segments.length; s++) {
          const seg = segments[s]
          if (seg.length < 2) continue
          ctx.beginPath()
          for (let i = 0; i < seg.length; i++) {
            const x = ((seg[i].longitude + 180) / 360) * w
            const y = ((90 - occultationPreviewClampLat(seg[i].latitude)) / 180) * h
            if (i === 0) ctx.moveTo(x, y)
            else ctx.lineTo(x, y)
          }
          ctx.closePath()
          ctx.fill()
          if (polygon.strokeWidth > 0) {
            ctx.strokeStyle = occultationPreviewColorAlpha(polygon.strokeColor)
            ctx.lineWidth = Math.max(0.8, polygon.strokeWidth * 0.75)
            ctx.stroke()
          }
        }
      }
      const drawLines = (lines: Array<OccultationOverlayPolyline>): void => {
        for (let l = 0; l < lines.length; l++) {
          const line = lines[l]
          ctx.strokeStyle = occultationPreviewColorAlpha(line.color)
          ctx.lineWidth = Math.max(1, line.width * 0.75)
          ctx.lineCap = 'round'
          ctx.lineJoin = 'round'
          if (line.dashed) ctx.setLineDash([5, 4])
          else ctx.setLineDash([])
          const segments = occultationPreviewSplit(line.points)
          for (let s = 0; s < segments.length; s++) {
            const seg = segments[s]
            if (seg.length < 2) continue
            ctx.beginPath()
            for (let i = 0; i < seg.length; i++) {
              const x = ((seg[i].longitude + 180) / 360) * w
              const y = ((90 - occultationPreviewClampLat(seg[i].latitude)) / 180) * h
              if (i === 0) ctx.moveTo(x, y)
              else ctx.lineTo(x, y)
            }
            ctx.stroke()
          }
          ctx.setLineDash([])
        }
      }
      drawLines(overlay.terminator)
      drawLines(overlay.polylines)
      for (let m = 0; m < overlay.markers.length; m++) {
        const marker = overlay.markers[m]
        const mx = ((marker.point.longitude + 180) / 360) * w
        const my = ((90 - occultationPreviewClampLat(marker.point.latitude)) / 180) * h
        ctx.beginPath()
        ctx.arc(mx, my, Math.max(4.2, w * 0.011), 0, Math.PI * 2)
        ctx.fillStyle = 'rgba(255, 213, 79, 0.26)'
        ctx.fill()
        ctx.strokeStyle = 'rgba(255, 224, 130, 0.90)'
        ctx.lineWidth = Math.max(0.9, w * 0.0018)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(mx, my, Math.max(2.4, w * 0.007), 0, Math.PI * 2)
        ctx.fillStyle = 'rgba(255, 213, 79, 0.58)'
        ctx.fill()
        ctx.strokeStyle = 'rgba(255, 255, 255, 0.95)'
        ctx.lineWidth = Math.max(1.0, w * 0.0022)
        ctx.stroke()
      }
    }

    if (overlay !== undefined && overlay.observerRadiusKm > 0 &&
      Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      const ring = occultationPreviewCircle(this.observerLat, this.observerLon,
        overlay.observerRadiusKm, 72)
      if (ring.length >= 3) {
        const loop = ring.slice()
        loop.push(ring[0])
        const segments = occultationPreviewSplit(loop)
        ctx.fillStyle = 'rgba(255, 105, 205, 0.13)'
        ctx.strokeStyle = 'rgba(255, 135, 220, 0.90)'
        ctx.lineWidth = 1.8
        for (let s = 0; s < segments.length; s++) {
          const seg = segments[s]
          if (seg.length < 2) continue
          ctx.beginPath()
          for (let i = 0; i < seg.length; i++) {
            const x = ((seg[i].longitude + 180) / 360) * w
            const y = ((90 - occultationPreviewClampLat(seg[i].latitude)) / 180) * h
            if (i === 0) ctx.moveTo(x, y)
            else ctx.lineTo(x, y)
          }
          ctx.closePath()
          ctx.fill()
          ctx.stroke()
        }
      }
    }

    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      const px = ((this.observerLon + 180) / 360) * w
      const py = ((90 - this.observerLat) / 180) * h
      // Single small site dot; the only ring on the map is the configured visible radius.
      ctx.beginPath()
      ctx.arc(px, py, Math.max(2.6, w * 0.007), 0, Math.PI * 2)
      ctx.fillStyle = this.c.isNight ? '#FF9470' : '#4DA6FF'
      ctx.fill()
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        Image($rawfile('stellarium/textures/earth_cmap.png'))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Fill)
          .saturate(this.c.isNight ? 0.15 : 0.35)
          .brightness(this.c.isNight ? 0.45 : 1.18)
          .contrast(0.88)
          .accessibilityLevel('no')
        Canvas(this.ctx)
          .width('100%')
          .height('100%')
          .onReady(() => { this.drawOverlay() })
      }
      .width('100%')
      .aspectRatio(2.0)
      .clip(true)

      Text(this.t('轻点打开全屏地图 ↗', 'Tap for full map ↗'))
        .fontSize(10)
        .fontColor(this.c.text)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .backgroundColor(this.c.isNight ? 'rgba(26, 7, 5, 0.80)' : 'rgba(10, 14, 24, 0.72)')
        .border({ width: 0.6, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
        .margin({ right: 8, bottom: 8 })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .borderRadius(UI_RADIUS_CARD)
    .clip(true)
    .border({ width: 0.8, color: this.c.border })
    .id('occultation-map-preview')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => {
      if (this.onOpen !== undefined) this.onOpen()
    })
  }
}
