// 卫星凌日/掩星详情页内嵌地图预览：自然地貌底图 + 统一掩凌覆盖物（带形/中心线/边界/不确定区/昼夜线/观测点）。
// 轻点打开 CalendarEclipsePetalModal 全屏交互地图（筛选/图层/点选重算）。离线可用，不联网。
import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { OccultationGeoPoint } from '../../common/derive/occultationEvents'
import {
  OccultationMapOverlay,
  OccultationOverlayPolygon,
  OccultationOverlayPolyline,
  splitOccultationRingAtDateline
} from '../../common/derive/occultationMap'
import { calendarText } from '../../state/AstronomyCalendarText'
import { buildMapGeodesicCircle } from '../../common/derive/mapGeometry'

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

function orderedPolygons(polygons: Array<OccultationOverlayPolygon>): Array<OccultationOverlayPolygon> {
  const copy: Array<OccultationOverlayPolygon> = polygons.slice()
  copy.sort((left: OccultationOverlayPolygon, right: OccultationOverlayPolygon) =>
    left.zIndex - right.zIndex)
  return copy
}

function orderedLines(lines: Array<OccultationOverlayPolyline>): Array<OccultationOverlayPolyline> {
  const copy: Array<OccultationOverlayPolyline> = lines.slice()
  copy.sort((left: OccultationOverlayPolyline, right: OccultationOverlayPolyline) =>
    left.zIndex - right.zIndex)
  return copy
}

function occultationPreviewClampLat(v: number): number {
  return v < -89.5 ? -89.5 : (v > 89.5 ? 89.5 : v)
}

function occultationPreviewCircle(centerLatDeg: number, centerLonDeg: number,
  radiusKm: number, segments: number): Array<OccultationGeoPoint> {
  return buildMapGeodesicCircle(centerLatDeg, centerLonDeg, radiusKm, segments, 89.5)
}

@Component
export struct OccultationMapPreview {
  @Prop @Watch('onPreviewOverlayChanged') mapOverlay: OccultationMapOverlay | undefined = undefined
  @Prop @Watch('onObserverChanged') observerLat: number = 39.9
  @Prop @Watch('onObserverChanged') observerLon: number = 116.4
  @Prop language: string = 'zh'
  @Prop showOpenHint: boolean = true
  @State private c: ThemeSlots = DEFAULT_SLOTS
  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)
  private drawnOverlay: OccultationMapOverlay | undefined = undefined
  private drawnOverlayValid: boolean = false
  private drawnObserverKey: string = ''
  onOpen?: () => void

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawOverlay(true)
  }

  onPreviewOverlayChanged(): void {
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawOverlay()
  }

  onObserverChanged(): void {
    if (this.ctx.width > 2 && this.ctx.height > 2) this.drawOverlay()
  }

  private sameDrawnInputs(): boolean {
    const key = this.observerLat.toFixed(4) + '|' + this.observerLon.toFixed(4)
    return this.drawnOverlayValid && this.drawnOverlay === this.mapOverlay && this.drawnObserverKey === key
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private drawOverlay(force: boolean = false): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    if (!force && this.sameDrawnInputs()) return
    this.drawnOverlay = this.mapOverlay
    this.drawnOverlayValid = true
    this.drawnObserverKey = this.observerLat.toFixed(4) + '|' + this.observerLon.toFixed(4)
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
      const polygons = orderedPolygons(overlay.polygons)
      for (let p = 0; p < polygons.length; p++) {
        const polygon = polygons[p]
        if (polygon.points.length < 3) continue
        ctx.fillStyle = occultationPreviewColorAlpha(polygon.fillColor)
        ctx.beginPath()
        for (let i = 0; i < polygon.points.length; i++) {
          const x = ((polygon.points[i].longitude + 180) / 360) * w
          const y = ((90 - occultationPreviewClampLat(polygon.points[i].latitude)) / 180) * h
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
      const drawLines = (lines: Array<OccultationOverlayPolyline>): void => {
        for (let l = 0; l < lines.length; l++) {
          const line = lines[l]
          if (line.points.length < 2) continue
          ctx.strokeStyle = occultationPreviewColorAlpha(line.color)
          ctx.lineWidth = Math.max(1, line.width * 0.75)
          ctx.lineCap = 'round'
          ctx.lineJoin = 'round'
          if (line.dashed) ctx.setLineDash([5, 4])
          else ctx.setLineDash([])
          ctx.beginPath()
          for (let i = 0; i < line.points.length; i++) {
            const x = ((line.points[i].longitude + 180) / 360) * w
            const y = ((90 - occultationPreviewClampLat(line.points[i].latitude)) / 180) * h
            if (i === 0) ctx.moveTo(x, y)
            else ctx.lineTo(x, y)
          }
          ctx.stroke()
          ctx.setLineDash([])
        }
      }
      drawLines(orderedLines(overlay.terminator))
      drawLines(orderedLines(overlay.polylines))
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
        const parts = splitOccultationRingAtDateline(ring)
        ctx.fillStyle = 'rgba(255, 105, 205, 0.13)'
        ctx.strokeStyle = 'rgba(255, 135, 220, 0.90)'
        ctx.lineWidth = 1.8
        for (let s = 0; s < parts.length; s++) {
          const seg = parts[s]
          if (seg.length < 3) continue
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

      if (this.showOpenHint) {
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
