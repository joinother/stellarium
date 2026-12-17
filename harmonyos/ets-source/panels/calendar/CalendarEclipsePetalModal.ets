import { Theme, display } from '@kit.ArkUI'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { connection } from '@kit.NetworkKit'
import { AsyncCallback, BusinessError } from '@ohos.base'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyCalendarEvent, CalendarEclipseMapData, EclipseLocalProbeResult } from '../../state/AstronomyCalendarEvent'
import { calendarText } from '../../state/AstronomyCalendarText'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { tintMatrixFor } from '../../common/ui/IconTint'
import {
  buildLunarEclipseVectorLayers,
  buildSolarEclipseVectorLayersForMap,
  GeoPoint,
  SolarVectorLayers
} from './EclipseContourBuilder'
import { OccultationGeoPoint, occultationGeometryFromMap, occultationMapLayers } from '../../common/derive/occultationEvents'
import { OccultationMapLayerFlags, OccultationMapOverlay } from '../../common/derive/occultationMap'
import { OccultationGenericProbe } from '../../pages/StellariumTypes'

// 日食 / 月食全屏 3D 地球交互沙盘地图（花瓣地图 3D 球面矢量图层 + 离线全球平图双态无缝回退）：
// 1. 全量采用矢量 MapPolygon / MapPolyline / MapCircle 渲染偏食区、≥50% 深偏食区、真实物理宽度全食/环食带
//    与最佳食甚点半透明圆形信标，在 3D 地球仪全景与城市街道级缩放下 100% 同步清晰贴合球面；
// 2. 在线/离线均支持轻点任意位置按贝塞尔几何秒算该地食况（含设备时区 + 当地估算时刻对照），并一键临时试看；
// 3. 宽屏（PC/平板）采用四角轻悬浮布局（左下食况卡、右下操作与图例、左上标题与切图），把中央完整 3D 地球留给视野。

const PETAL_TIMEOUT_MS: number = 12000
const DEG2RAD: number = Math.PI / 180

interface PhaseChipItem {
  id: string
  labelZh: string
  labelEn: string
  atMs: number
}

function clamp(v: number, lo: number, hi: number): number {
  return v < lo ? lo : (v > hi ? hi : v)
}

function formatClockHHMM(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) return '--:--'
  const d = new Date(ms)
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}

function formatApproxLocalClock(ms: number, lonDeg: number): string {
  if (!Number.isFinite(ms) || ms <= 0 || !Number.isFinite(lonDeg)) return ''
  const approxTzHours = Math.round(lonDeg / 15)
  const shifted = new Date(ms + approxTzHours * 3600000)
  return `${String(shifted.getUTCHours()).padStart(2, '0')}:${String(shifted.getUTCMinutes()).padStart(2, '0')}`
}

function deviceTzLabel(): string {
  const offsetMin = -new Date().getTimezoneOffset()
  const sign = offsetMin >= 0 ? '+' : '-'
  const absMin = Math.abs(offsetMin)
  const h = Math.floor(absMin / 60)
  const m = absMin % 60
  return m === 0 ? `UTC${sign}${h}` : `UTC${sign}${h}:${String(m).padStart(2, '0')}`
}

function formatEventDateShort(ms: number | undefined): string {
  if (ms === undefined || !Number.isFinite(ms) || ms <= 0) return ''
  const d = new Date(ms)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

function formatDurationText(sec: number, zh: boolean): string {
  const s = Math.max(0, Math.round(sec))
  if (s <= 0) return ''
  const mins = Math.floor(s / 60)
  const rem = s % 60
  if (mins > 0) {
    return zh ? `${mins}分${rem > 0 ? rem + '秒' : ''}` : `${mins}m ${rem}s`
  }
  return zh ? `${rem}秒` : `${rem}s`
}

function formatCoordShort(lat: number, lon: number): string {
  const ns = lat >= 0 ? 'N' : 'S'
  const ew = lon >= 0 ? 'E' : 'W'
  return `${Math.abs(lat).toFixed(2)}°${ns}, ${Math.abs(lon).toFixed(2)}°${ew}`
}

function splitCentralPathSegments(path: number[][]): mapCommon.LatLng[][] {
  const segments: mapCommon.LatLng[][] = []
  let current: mapCommon.LatLng[] = []
  let prevLon = 0
  for (let i = 0; i < path.length; i++) {
    const pt = path[i]
    const lat = clamp(pt[0] ?? 0, -84.5, 84.5)
    const lon = pt[1] ?? 0
    if (current.length > 0 && Math.abs(lon - prevLon) > 90) {
      if (current.length >= 2) segments.push(current)
      current = []
    }
    current.push({ latitude: lat, longitude: lon })
    prevLon = lon
  }
  if (current.length >= 2) segments.push(current)
  return segments
}

function splitCorridorPolygons(north: number[][], south: number[][]): mapCommon.LatLng[][] {
  const count = Math.min(north.length, south.length)
  if (count < 2) return []
  const polygons: mapCommon.LatLng[][] = []
  let segNorth: mapCommon.LatLng[] = []
  let segSouth: mapCommon.LatLng[] = []
  let prevLon = 0
  const flush = (): void => {
    if (segNorth.length >= 2 && segSouth.length >= 2) {
      const ring: mapCommon.LatLng[] = segNorth.slice()
      for (let k = segSouth.length - 1; k >= 0; k--) {
        ring.push(segSouth[k])
      }
      polygons.push(ring)
    }
    segNorth = []
    segSouth = []
  }
  for (let i = 0; i < count; i++) {
    const nPt = north[i]
    const sPt = south[i]
    const nLat = clamp(nPt[0] ?? 0, -84.5, 84.5)
    const nLon = nPt[1] ?? 0
    const sLat = clamp(sPt[0] ?? 0, -84.5, 84.5)
    const sLon = sPt[1] ?? 0
    if (Math.abs(nLon - sLon) > 90) {
      flush()
      continue
    }
    const midLon = 0.5 * (nLon + sLon)
    if (segNorth.length > 0 && Math.abs(midLon - prevLon) > 90) {
      flush()
    }
    segNorth.push({ latitude: nLat, longitude: nLon })
    segSouth.push({ latitude: sLat, longitude: sLon })
    prevLon = midLon
  }
  flush()
  return polygons
}

function buildObserverRadiusRing(centerLatDeg: number, centerLonDeg: number,
  radiusKm: number, segments: number = 96): GeoPoint[] {
  if (!Number.isFinite(radiusKm) || radiusKm <= 0) return []
  const earthRadiusKm = 6371.0
  const angDist = Math.max(1e-7, Math.min(0.35, radiusKm / earthRadiusKm))
  const deg2rad = Math.PI / 180
  const lat1 = clamp(centerLatDeg, -84.0, 84.0) * deg2rad
  const lon1 = centerLonDeg * deg2rad
  const sinLat1 = Math.sin(lat1)
  const cosLat1 = Math.cos(lat1)
  const sinD = Math.sin(angDist)
  const cosD = Math.cos(angDist)
  const pts: GeoPoint[] = []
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
      latitude: Math.max(-84.8, Math.min(84.8, lat2 / deg2rad)),
      longitude: clamp(lonDeg, -180, 180)
    })
  }
  return pts
}

function geoPointsToLatLngs(pts: GeoPoint[]): mapCommon.LatLng[] {
  const out: mapCommon.LatLng[] = []
  for (let i = 0; i < pts.length; i++) {
    out.push({ latitude: pts[i].latitude, longitude: pts[i].longitude })
  }
  return out
}

function argbFromOverlayColor(color: string): number {
  const clean = color.startsWith('#') ? color.slice(1) : color
  const value = parseInt(clean, 16)
  if (Number.isNaN(value)) return 0
  // MapKit expects ARGB; 6-digit RRGGBB colors must stay opaque instead of gaining alpha 00.
  if (clean.length === 6) return (0xFF000000 | value) >>> 0
  return value >>> 0
}

function rgbaFromOverlayColor(color: string): string {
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

function splitOverlayPolyline(points: Array<OccultationGeoPoint>): mapCommon.LatLng[][] {
  const segments: mapCommon.LatLng[][] = []
  let current: mapCommon.LatLng[] = []
  let prevLon = 0
  for (let i = 0; i < points.length; i++) {
    const lat = clamp(points[i].latitude, -84.5, 84.5)
    const lon = points[i].longitude
    if (current.length > 0 && Math.abs(lon - prevLon) > 90) {
      if (current.length >= 2) segments.push(current)
      current = []
    }
    current.push({ latitude: lat, longitude: lon })
    prevLon = lon
  }
  if (current.length >= 2) segments.push(current)
  return segments
}

function splitOverlayRing(points: Array<OccultationGeoPoint>): mapCommon.LatLng[][] {
  const segments: mapCommon.LatLng[][] = []
  let current: mapCommon.LatLng[] = []
  let prevLon = 0
  for (let i = 0; i < points.length; i++) {
    const lat = clamp(points[i].latitude, -84.5, 84.5)
    const lon = points[i].longitude
    if (current.length > 0 && Math.abs(lon - prevLon) > 90) {
      if (current.length >= 3) segments.push(current)
      current = []
    }
    current.push({ latitude: lat, longitude: lon })
    prevLon = lon
  }
  if (current.length >= 3) segments.push(current)
  return segments
}

@Component
export struct CalendarEclipsePetalModal {
  @Prop event: AstronomyCalendarEvent | undefined = undefined
  @Prop mapData: CalendarEclipseMapData | undefined = undefined
  @Prop language: string = 'zh'
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  onQueryEclipseAtLocation?: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => Promise<EclipseLocalProbeResult | undefined>
  onDescribePlace?: (lat: number, lon: number) => string
  onSimulateEclipseAtLocation?: (lat: number, lon: number, label: string, jd: number, target: string, isSolar: boolean) => void
  onClose: () => void = () => {}
  // 阶段 B/C：通用掩凌带地图覆盖物（卫星走廊/月掩/小行星掩星）；与日/月食地图共用同一全屏模态。
  @Prop @Watch('onGenericOverlayChanged') genericOverlay: OccultationMapOverlay | undefined = undefined
  @Prop genericLayerFlags: OccultationMapLayerFlags | undefined = undefined
  @Prop genericFilters: Array<string> = []
  @Prop genericFilter: string = 'all'
  onProbeGeneric?: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  onSelectGenericEvent?: (direction: number) => void
  onSetGenericFilter?: (filter: string) => void
  onToggleGenericLayer?: (layer: string) => void
  onOpenExternalMap?: (name: string, latitude: number, longitude: number) => void
  onSimulateGenericAtLocation?: (lat: number, lon: number, label: string) => void

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private isWideLayout: boolean = false
  @State private usePetalMode: boolean = true
  @State private petalStarted: boolean = false
  @State private petalReady: boolean = false
  @State private petalFailed: boolean = false
  @State private zoomScale: number = 1.0
  @State private baseZoomScale: number = 1.0
  @State private panX: number = 0
  @State private panY: number = 0
  @State private basePanX: number = 0
  @State private basePanY: number = 0

  @State private probedLat: number = NaN
  @State private probedLon: number = NaN
  @State private probedLabel: string = ''
  @State private probing: boolean = false
  @State private probeResult: EclipseLocalProbeResult | undefined = undefined
  @State private genericProbe: OccultationGenericProbe | undefined = undefined
  @State private selectedPhaseId: string = 'max'
  @State private genericDetailExpanded: boolean = false
  @State private mapLayerType: string = 'standard'
  @State private mapLayerMenuOpen: boolean = false
  @State private observerPlaceLabel: string = ''

  private offlineSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private offlineCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.offlineSettings)
  private offlineCanvasWidth: number = 0
  private offlineCanvasHeight: number = 0
  private controller?: map.MapComponentController
  private observerMarkerRef?: map.Marker
  private probeMarkerRef?: map.Marker
  private bestPointMarkers: map.Marker[] = []
  private bestPointMarkerIds: string[] = []
  private bestPointMarkerCoords: number[][] = []
  private solarLayersCache: SolarVectorLayers | undefined = undefined
  private solarLayersCacheSamples: number[][] | undefined = undefined
  private polylines: map.MapPolyline[] = []
  private polygons: map.MapPolygon[] = []
  private circles: map.MapCircle[] = []
  private timeoutId: number = -1
  private alive: boolean = true
  private probeSeq: number = 0
  private currentZoom: number = 3.0
  private currentTarget: mapCommon.LatLng = { latitude: 35.0, longitude: 105.0 }
  private lastWheelZoomAt: number = 0
  private lastGenericSelectedId: string = ''
  private lastGenericRadiusKm: number = -1

  private mapOptions: mapCommon.MapOptions = {
    position: { target: { latitude: 35.0, longitude: 105.0 }, zoom: 2.6 },
    mapType: mapCommon.MapType.STANDARD,
    sphereEnabled: true,
    dayNightMode: mapCommon.DayNightMode.AUTO,
    minZoom: 1,
    maxZoom: 14,
    scrollGesturesEnabled: true,
    zoomGesturesEnabled: true,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    zoomControlsEnabled: false,
    compassControlsEnabled: false,
    myLocationControlsEnabled: false,
    scaleControlsEnabled: false
  }

  private mapCallback: AsyncCallback<map.MapComponentController> = (error: BusinessError,
    controller: map.MapComponentController): void => {
    if (error || !this.alive || !this.petalStarted) {
      this.onPetalError()
      return
    }
    this.controller = controller
    const events = controller.getEventManager()
    events.on('mapLoad', () => { void this.onPetalLoad() })
    events.on('error', (_err: BusinessError) => {
      // 地图已加载完成后的瞬态瓦片告警不回退为离线平图，避免打断正在交互的 3D 地球
      if (!this.petalReady) {
        this.onPetalError()
      }
    })
    events.on('cameraIdle', () => {
      try {
        const cam = controller.getCameraPosition()
        if (cam && cam.target) {
          this.currentTarget = cam.target
          if (typeof cam.zoom === 'number' && Number.isFinite(cam.zoom)) {
            this.currentZoom = cam.zoom
          }
        }
      } catch (_e) {}
    })
    events.on('mapClick', (pos: mapCommon.LatLng) => {
      if (pos && Number.isFinite(pos.latitude) && Number.isFinite(pos.longitude)) {
        void this.probeLocation(pos.latitude, pos.longitude, false)
      }
    })
    events.on('mapLongClick', (pos: mapCommon.LatLng) => {
      if (pos && Number.isFinite(pos.latitude) && Number.isFinite(pos.longitude)) {
        void this.probeLocation(pos.latitude, pos.longitude, false)
      }
    })
    events.on('markerClick', (marker: map.Marker) => {
      let clickedId = ''
      try {
        clickedId = marker.getId()
      } catch (_e) {
        return
      }
      if (clickedId.length === 0) return
      const index = this.bestPointMarkerIds.indexOf(clickedId)
      if (index < 0 || index >= this.bestPointMarkerCoords.length) return
      const coords = this.bestPointMarkerCoords[index]
      if (!Number.isFinite(coords[0]) || !Number.isFinite(coords[1])) return
      // 点击最佳观测点图标等同点选该位置：更新选点信息卡并可直接模拟此地食况。
      void this.probeLocation(coords[0], coords[1], false, 5.2, this.bestPointLabel())
    })
  }

  onWillApplyTheme(theme: Theme): void {
    const prevNight = this.c.isNight
    this.c = slotsFromTheme(theme)
    if (prevNight !== this.c.isNight) {
      this.mapOptions.dayNightMode = this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
      if (this.petalReady && this.controller) {
        try {
          this.controller.setDayNightMode(this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO)
        } catch (_e) {}
        void this.renderPetalOverlays()
      }
      if (!this.usePetalMode || this.petalFailed) {
        this.drawOfflineCanvas()
      }
    }
  }

  aboutToAppear(): void {
    this.alive = true
    try {
      const disp = display.getDefaultDisplaySync()
      const vpW = this.getUIContext().px2vp(disp.width)
      this.isWideLayout = vpW >= 720
    } catch (_e) {
      this.isWideLayout = false
    }
    if (this.onDescribePlace !== undefined &&
      Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      this.observerPlaceLabel = this.onDescribePlace(this.observerLat, this.observerLon).trim()
    }
    const canPetal = this.canUsePetalOnline()
    this.usePetalMode = canPetal
    if (canPetal) {
      this.startPetalMap()
    }
  }

  aboutToDisappear(): void {
    this.alive = false
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.petalStarted = false
    this.controller = undefined
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private overlayBg(): string {
    return this.c.isNight ? 'rgba(26, 7, 5, 0.86)' : 'rgba(10, 15, 26, 0.82)'
  }

  private overlayBgStrong(): string {
    return this.c.isNight ? 'rgba(26, 7, 5, 0.92)' : 'rgba(10, 15, 26, 0.88)'
  }

  private overlayBgSoft(): string {
    return this.c.isNight ? 'rgba(26, 7, 5, 0.80)' : 'rgba(10, 15, 26, 0.78)'
  }

  private overlayPageBg(): string {
    return this.c.isNight ? 'rgba(20, 4, 4, 0.96)' : 'rgba(6, 9, 16, 0.96)'
  }

  private overlayLoadingBg(): string {
    return this.c.isNight ? 'rgba(22, 5, 4, 0.90)' : 'rgba(8, 12, 20, 0.88)'
  }

  private pageBg(): string {
    return this.c.isNight ? '#120303' : '#060910'
  }

  private headerTitleText(): string {
    if (this.genericOverlay !== undefined) return this.genericOverlay.title
    const rawTitle = this.event?.title?.trim() ?? (this.mapData?.kind === 'lunar' ? this.t('月食', 'Lunar Eclipse') : this.t('日食', 'Solar Eclipse'))
    const dateStr = formatEventDateShort(this.event?.at)
    return dateStr.length > 0 ? `${rawTitle} · ${dateStr}` : rawTitle
  }

  private hasNetwork(): boolean {
    try {
      return connection.hasDefaultNetSync()
    } catch (_err) {
      return true
    }
  }

  private canUsePetalOnline(): boolean {
    return this.onlineMapAllowed && this.hasNetwork()
  }

  private clearPetalTimeout(): void {
    if (this.timeoutId >= 0) {
      clearTimeout(this.timeoutId)
      this.timeoutId = -1
    }
  }

  private clearPetalOverlays(): void {
    if (this.observerMarkerRef !== undefined) {
      try { this.observerMarkerRef.remove() } catch (_e) {}
      this.observerMarkerRef = undefined
    }
    if (this.probeMarkerRef !== undefined) {
      try { this.probeMarkerRef.remove() } catch (_e) {}
      this.probeMarkerRef = undefined
    }
    for (let i = 0; i < this.bestPointMarkers.length; i++) {
      try { this.bestPointMarkers[i].remove() } catch (_e) {}
    }
    this.bestPointMarkers = []
    this.bestPointMarkerIds = []
    this.bestPointMarkerCoords = []
    for (let i = 0; i < this.polylines.length; i++) {
      try { this.polylines[i].remove() } catch (_e) {}
    }
    this.polylines = []
    for (let i = 0; i < this.polygons.length; i++) {
      try { this.polygons[i].remove() } catch (_e) {}
    }
    this.polygons = []
    for (let i = 0; i < this.circles.length; i++) {
      try { this.circles[i].remove() } catch (_e) {}
    }
    this.circles = []
  }

  private solarLayersFor(data: CalendarEclipseMapData): SolarVectorLayers {
    const samples = data.besselSamples
    if (samples !== undefined && samples.length > 0) {
      if (this.solarLayersCache === undefined || this.solarLayersCacheSamples !== samples) {
        this.solarLayersCache = buildSolarEclipseVectorLayersForMap(data)
        this.solarLayersCacheSamples = samples
      }
      return this.solarLayersCache
    }
    return buildSolarEclipseVectorLayersForMap(data)
  }

  private hasGreatestPoint(): boolean {
    const data = this.mapData
    if (data?.kind === 'solar') {
      if (typeof data.greatestLat === 'number' && typeof data.greatestLon === 'number' &&
        Number.isFinite(data.greatestLat) && Number.isFinite(data.greatestLon)) {
        return true
      }
      return Array.isArray(data.centralPath) && data.centralPath.length > 0
    }
    return Array.isArray(data?.subLunarPoints) && (data?.subLunarPoints?.length ?? 0) > 0
  }

  private greatestPointCoords(): [number, number] | undefined {
    const geometry = occultationGeometryFromMap(this.mapData)
    const point = geometry.greatest
    return point === undefined ? undefined : [point.latitude, point.longitude]
  }

  private radiusZoom(radiusKm: number): number {
    const safe = Math.max(0.5, radiusKm)
    return clamp(Math.log2(24000 / safe), 2, 13.5)
  }

  private computeInitialCamera(): mapCommon.CameraPosition {
    const generic = this.genericOverlay
    const obsValid = Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)
    if (generic !== undefined) {
      this.lastGenericSelectedId = generic.selectedEventId
      this.lastGenericRadiusKm = generic.observerRadiusKm
      if (generic.observerRadiusKm > 0 && obsValid) {
        return {
          target: { latitude: clamp(this.observerLat, -84, 84), longitude: this.observerLon },
          zoom: this.radiusZoom(generic.observerRadiusKm)
        }
      }
    }
    if (generic !== undefined && generic.focus !== undefined) {
      return {
        target: { latitude: clamp(generic.focus.latitude, -84, 84), longitude: generic.focus.longitude },
        zoom: clamp(generic.zoom, 1, 14)
      }
    }
    const data = this.mapData
    const greatest = this.greatestPointCoords()
    if (data?.kind === 'lunar') {
      if (this.event?.localVisible === true && obsValid && Math.abs(this.observerLat) < 68) {
        return {
          target: { latitude: clamp(this.observerLat * 0.65, -42, 42), longitude: this.observerLon },
          zoom: 2.0
        }
      }
      if (greatest !== undefined) {
        return {
          target: { latitude: clamp(greatest[0], -42, 42), longitude: greatest[1] },
          zoom: 2.0
        }
      }
    }
    if (greatest !== undefined) {
      return {
        target: { latitude: clamp(greatest[0], -58, 58), longitude: greatest[1] },
        zoom: 2.4
      }
    }
    if (obsValid) {
      return {
        target: { latitude: clamp(this.observerLat, -60, 60), longitude: this.observerLon },
        zoom: 2.6
      }
    }
    return { target: { latitude: 25, longitude: 105 }, zoom: 2.4 }
  }

  private startPetalMap(): void {
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.petalReady = false
    this.petalFailed = false
    this.controller = undefined
    const initCam = this.computeInitialCamera()
    this.mapOptions.position = initCam
    this.currentTarget = initCam.target
    this.currentZoom = initCam.zoom
    this.mapOptions.dayNightMode = this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
    if (!this.canUsePetalOnline()) {
      this.petalStarted = false
      this.petalFailed = true
      this.usePetalMode = false
      return
    }
    this.petalStarted = true
    this.timeoutId = setTimeout(() => {
      if (!this.alive || this.petalReady) return
      this.onPetalError()
    }, PETAL_TIMEOUT_MS)
  }

  private onPetalError(): void {
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.petalReady = false
    this.petalFailed = true
    this.petalStarted = false
    this.usePetalMode = false
    this.controller = undefined
  }

  private async toMapCoordinate(latitude: number, longitude: number): Promise<mapCommon.LatLng> {
    const point: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) return point
      const points = await map.rectifyCoordinate(context, [{
        coordinateType: mapCommon.CoordinateType.WGS84,
        location: point
      }])
      if (points && points.length > 0) return points[0].location
    } catch (_err) {
      // Fallback to raw WGS84 outside mainland China
    }
    return point
  }

  private async onPetalLoad(): Promise<void> {
    if (!this.alive || !this.petalStarted) return
    this.clearPetalTimeout()
    this.petalReady = true
    this.petalFailed = false
    const controller = this.controller
    if (!controller) return
    try {
      controller.setDayNightMode(this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO)
    } catch (_e) {}
    await this.renderPetalOverlays()
    if (this.genericOverlay !== undefined && this.genericOverlay.observerRadiusKm > 0) {
      await this.fitObserverRadius(controller)
    }
    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
      await this.updateProbeMarker(this.probedLat, this.probedLon)
    }
  }

  private async renderPetalOverlays(): Promise<void> {
    const controller = this.controller
    const data = this.mapData
    if (!this.alive || !controller || (data === undefined && this.genericOverlay === undefined)) return
    this.clearPetalOverlays()
    if (this.genericOverlay !== undefined) {
      await this.renderGenericOverlayPetal(controller)
      return
    }
    if (data === undefined) return
    const layerIds = occultationMapLayers(data)
    const hasLayer = (id: string): boolean => layerIds.indexOf(id) >= 0

    // 1. 纯矢量偏食区 / 月食可见区图层（八分球面无缝填充，100% 贴合 3D 地球仪且具备正确球面背面遮挡，
    //    杜绝极区反转、假闭合线与 MapPolyline 背面穿透）。图层开关由统一事件图层计划驱动。
    if (hasLayer('partial-fill') || hasLayer('deep-partial-fill')) {
      const vec = this.solarLayersFor(data)
      // 外层偏食区（>0%）：柔和深靛影面（无内部切缝边），在陆地与海洋上清晰勾勒偏食边界
      if (hasLayer('partial-fill')) {
        for (let i = 0; i < vec.partial.fillPolygons.length; i++) {
          if (!this.alive || this.controller !== controller) return
          try {
            const poly = await controller.addPolygon({
              points: geoPointsToLatLngs(vec.partial.fillPolygons[i]),
              fillColor: this.c.isNight ? 0x487C2A1E : 0x56162F56,
              strokeColor: 0x00000000,
              strokeWidth: 0,
              geodesic: false,
              clickable: false,
              zIndex: 4
            })
            this.polygons.push(poly)
          } catch (_err) {}
        }
      }
      // 中层深偏食区（≥50%）：暖琥珀影面（无内部切缝边），自然过渡到中心全食/环食带
      if (hasLayer('deep-partial-fill')) {
        for (let i = 0; i < vec.deepPartial.fillPolygons.length; i++) {
          if (!this.alive || this.controller !== controller) return
          try {
            const poly = await controller.addPolygon({
              points: geoPointsToLatLngs(vec.deepPartial.fillPolygons[i]),
              fillColor: this.c.isNight ? 0x58C44A2C : 0x5EFF7B24,
              strokeColor: 0x00000000,
              strokeWidth: 0,
              geodesic: false,
              clickable: false,
              zIndex: 6
            })
            this.polygons.push(poly)
          } catch (_err) {}
        }
      }
    } else if (hasLayer('lunar-visible')) {
      const vec = buildLunarEclipseVectorLayers(data.subLunarPoints ?? [])
      if (hasLayer('lunar-visible')) {
        for (let i = 0; i < vec.visible.fillPolygons.length; i++) {
          if (!this.alive || this.controller !== controller) return
          try {
            const poly = await controller.addPolygon({
              points: geoPointsToLatLngs(vec.visible.fillPolygons[i]),
              fillColor: this.c.isNight ? 0x44B84830 : 0x48D9784E,
              strokeColor: 0x00000000,
              strokeWidth: 0,
              geodesic: false,
              clickable: false,
              zIndex: 4
            })
            this.polygons.push(poly)
          } catch (_err) {}
        }
      }
      if (hasLayer('lunar-full-visible')) {
        for (let i = 0; i < vec.fullVisible.fillPolygons.length; i++) {
          if (!this.alive || this.controller !== controller) return
          try {
            const poly = await controller.addPolygon({
              points: geoPointsToLatLngs(vec.fullVisible.fillPolygons[i]),
              fillColor: this.c.isNight ? 0x62D63E28 : 0x64CE4A2E,
              strokeColor: 0x00000000,
              strokeWidth: 0,
              geodesic: false,
              clickable: false,
              zIndex: 6
            })
            this.polygons.push(poly)
          } catch (_err) {}
        }
      }
    }

    if (!this.alive || this.controller !== controller) return

    // 2. 真实物理宽度的全食带/环食带走廊多边形（Polygon）
    if (hasLayer('umbra-corridor') && Array.isArray(data.centralNorth) && Array.isArray(data.centralSouth)) {
      const rings = splitCorridorPolygons(data.centralNorth, data.centralSouth)
      for (let i = 0; i < rings.length; i++) {
        try {
          const poly = await controller.addPolygon({
            points: rings[i],
            fillColor: this.c.isNight ? 0x8CFF5722 : 0x8CFF3D00,
            strokeColor: 0xEEFFD180,
            strokeWidth: 2,
            geodesic: true,
            clickable: false,
            zIndex: 8
          })
          this.polygons.push(poly)
        } catch (_err) {}
      }
    }

    if (!this.alive || this.controller !== controller) return

    // 3. 日食中心轴线回退（仅当旧数据缺少真实物理宽度走廊时启用，避免 MapPolyline 在球面背面透视）
    if (hasLayer('centerline') && Array.isArray(data.centralPath)) {
      const segments = splitCentralPathSegments(data.centralPath)
      for (let i = 0; i < segments.length; i++) {
        const seg = segments[i]
        try {
          const core = await controller.addPolyline({
            points: seg,
            color: this.c.isNight ? 0xF0FFAB91 : 0xFFFF5722,
            width: 6.5,
            geodesic: true,
            clickable: false,
            zIndex: 10
          })
          this.polylines.push(core)
        } catch (_err) {}
      }
    }

    if (!this.alive || this.controller !== controller) return

    // 4. 最佳食甚点半透明圆形信标（MapCircle 真圆，避免多边形折面与不透明黄色遮挡底图）
    const greatest = this.greatestPointCoords()
    if (greatest !== undefined && (hasLayer('greatest') || hasLayer('lunar-sublunar'))) {
      await this.addBestPointMarker(controller, greatest[0], greatest[1])
    }

    if (!this.alive || this.controller !== controller) return

    // 5. 当前观测位置蓝点（含境内 GCJ-02 纠偏）
    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      try {
        const pt = await this.toMapCoordinate(this.observerLat, this.observerLon)
        if (!this.alive || this.controller !== controller) return
        this.observerMarkerRef = await controller.addMarker({
          position: pt,
          icon: $r('app.media.ic_map_pin_blue'),
          zIndex: 18,
          clickable: false
        })
      } catch (_err) {}
    }
  }

  private onGenericOverlayChanged(): void {
    if (!this.alive) return
    const overlay = this.genericOverlay
    if (overlay === undefined) return
    if (this.usePetalMode && this.petalReady) {
      void this.renderPetalOverlays()
    } else {
      this.drawOfflineCanvas()
    }
    const selectedChanged = overlay.selectedEventId !== this.lastGenericSelectedId
    const radiusChanged = overlay.observerRadiusKm !== this.lastGenericRadiusKm
    if (selectedChanged) {
      this.lastGenericSelectedId = overlay.selectedEventId
      this.genericProbe = undefined
      this.genericDetailExpanded = false
    }
    this.lastGenericRadiusKm = overlay.observerRadiusKm
    if (!selectedChanged && !(radiusChanged && overlay.observerRadiusKm > 0)) return
    if (overlay.observerRadiusKm > 0 && Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      if (this.usePetalMode && this.petalReady && this.controller !== undefined) {
        void this.fitObserverRadius(this.controller)
      } else {
        this.drawOfflineCanvas()
      }
    } else if (overlay.focus !== undefined) {
      if (this.usePetalMode && this.petalReady) {
        this.movePetalCamera(overlay.focus.latitude, overlay.focus.longitude, overlay.zoom)
      } else {
        this.drawOfflineCanvas()
      }
    }
  }

  private async renderGenericOverlayPetal(controller: map.MapComponentController): Promise<void> {
    const overlay = this.genericOverlay
    if (overlay === undefined || !this.alive) return
    for (let p = 0; p < overlay.polygons.length; p++) {
      const polygon = overlay.polygons[p]
      const rings = splitOverlayRing(polygon.points)
      for (let r = 0; r < rings.length; r++) {
        if (!this.alive || this.controller !== controller) return
        try {
          const poly = await controller.addPolygon({
            points: rings[r],
            fillColor: argbFromOverlayColor(polygon.fillColor),
            strokeColor: argbFromOverlayColor(polygon.strokeColor),
            strokeWidth: polygon.strokeWidth,
            geodesic: true,
            clickable: false,
            zIndex: 6
          })
          this.polygons.push(poly)
        } catch (_err) {}
      }
    }
    const drawPolyline = async (points: Array<OccultationGeoPoint>, color: string,
      width: number, zIndex: number): Promise<void> => {
      const segments = splitOverlayPolyline(points)
      for (let i = 0; i < segments.length; i++) {
        if (!this.alive || this.controller !== controller) return
        try {
          const core = await controller.addPolyline({
            points: segments[i],
            color: argbFromOverlayColor(color),
            width: width,
            geodesic: true,
            clickable: false,
            zIndex: zIndex
          })
          this.polylines.push(core)
        } catch (_err) {}
      }
    }
    for (let i = 0; i < overlay.polylines.length; i++) {
      const line = overlay.polylines[i]
      await drawPolyline(line.points, line.color, line.width, 10)
    }
    for (let i = 0; i < overlay.terminator.length; i++) {
      const line = overlay.terminator[i]
      await drawPolyline(line.points, line.color, line.width, 8)
    }
    for (let m = 0; m < overlay.markers.length; m++) {
      const marker = overlay.markers[m]
      if (!this.alive || this.controller !== controller) return
      await this.addBestPointMarker(controller, marker.point.latitude, marker.point.longitude)
    }
    if (overlay.observerRadiusKm > 0 && Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      try {
        const center = await this.toMapCoordinate(this.observerLat, this.observerLon)
        if (!this.alive || this.controller !== controller) return
        const radiusCircle = await controller.addCircle({
          center: center,
          radius: overlay.observerRadiusKm * 1000.0,
          fillColor: 0x24FF66CC,
          strokeColor: 0xF0FF8ADF,
          strokeWidth: 6,
          clickable: false,
          zIndex: 12
        })
        this.circles.push(radiusCircle)
      } catch (_err) {}
    }
    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      try {
        const pt = await this.toMapCoordinate(this.observerLat, this.observerLon)
        if (!this.alive || this.controller !== controller) return
        this.observerMarkerRef = await controller.addMarker({
          position: pt,
          icon: $r('app.media.ic_map_pin_blue'),
          zIndex: 18,
          clickable: false
        })
      } catch (_err) {}
    }
  }

  // 最佳观测点/食甚点：只保留中心固定尺寸圆形金色信标图标，不绘制外扩光环，避免遮挡底图与误解。
  // MapCircle 在花瓣 3D 球面模式下不显示，故用 MapMarker；图标可点击，点击等同点选该最佳观测点。
  // 中心沿用覆盖物 WGS84 坐标域，确保与带形/中心线相对位置一致。
  private async addBestPointMarker(controller: map.MapComponentController, lat: number, lon: number): Promise<void> {
    if (!this.alive || this.controller !== controller) return
    const center: mapCommon.LatLng = { latitude: clamp(lat, -85, 85), longitude: lon }
    try {
      const marker = await controller.addMarker({
        position: center,
        icon: $r('app.media.ic_best_point_gold'),
        anchorU: 0.5,
        anchorV: 0.5,
        zIndex: 16,
        clickable: true
      })
      let markerId = ''
      try {
        markerId = marker.getId()
      } catch (_e) {
        markerId = ''
      }
      this.bestPointMarkers.push(marker)
      this.bestPointMarkerIds.push(markerId)
      this.bestPointMarkerCoords.push([center.latitude, center.longitude])
    } catch (_err) {}
  }

  private bestPointLabel(): string {
    if (this.genericOverlay !== undefined) return this.t('最佳观测点', 'Best point')
    return this.mapData?.kind === 'lunar' ? this.t('月下中心', 'Sub-lunar') : this.t('最佳观测点', 'Greatest')
  }

  private async updateProbeMarker(lat: number, lon: number): Promise<void> {
    const controller = this.controller
    if (!this.alive || !controller || !this.petalReady) return
    if (this.probeMarkerRef !== undefined) {
      try { this.probeMarkerRef.remove() } catch (_e) {}
      this.probeMarkerRef = undefined
    }
    try {
      const pt = await this.toMapCoordinate(lat, lon)
      if (!this.alive || this.controller !== controller) return
      this.probeMarkerRef = await controller.addMarker({
        position: pt,
        icon: $r('app.media.ic_map_pin_red'),
        zIndex: 25,
        clickable: false
      })
    } catch (_err) {}
  }

  private buildObserverRadiusBounds(center: mapCommon.LatLng,
    radiusKm: number): mapCommon.LatLngBounds | undefined {
    if (!(radiusKm > 0) || !Number.isFinite(center.latitude) || !Number.isFinite(center.longitude)) return undefined
    const ring = buildObserverRadiusRing(center.latitude, center.longitude, radiusKm, 48)
    if (ring.length < 3) return undefined
    let minLat = 90
    let maxLat = -90
    let minLon = 180
    let maxLon = -180
    for (let i = 0; i < ring.length; i++) {
      if (ring[i].latitude < minLat) minLat = ring[i].latitude
      if (ring[i].latitude > maxLat) maxLat = ring[i].latitude
      if (ring[i].longitude < minLon) minLon = ring[i].longitude
      if (ring[i].longitude > maxLon) maxLon = ring[i].longitude
    }
    if (maxLon - minLon > 180) return undefined
    const latPad = Math.max((maxLat - minLat) * 0.12, 0.01)
    const lonPad = Math.max((maxLon - minLon) * 0.12, 0.01)
    return {
      northeast: {
        latitude: clamp(maxLat + latPad, -84.5, 84.5),
        longitude: Math.min(180, maxLon + lonPad)
      },
      southwest: {
        latitude: clamp(minLat - latPad, -84.5, 84.5),
        longitude: Math.max(-180, minLon - lonPad)
      }
    }
  }

  private async fitObserverRadius(controller: map.MapComponentController): Promise<boolean> {
    const generic = this.genericOverlay
    if (generic === undefined || !(generic.observerRadiusKm > 0)) return false
    if (!Number.isFinite(this.observerLat) || !Number.isFinite(this.observerLon)) return false
    const center = await this.toMapCoordinate(this.observerLat, this.observerLon)
    if (!this.alive || this.controller !== controller) return true
    const bounds = this.buildObserverRadiusBounds(center, generic.observerRadiusKm)
    if (bounds === undefined) {
      this.movePetalCamera(center.latitude, center.longitude, this.radiusZoom(generic.observerRadiusKm))
      return true
    }
    try {
      controller.moveCamera(map.newLatLngBounds(bounds, 36))
      this.currentTarget = center
      this.currentZoom = this.radiusZoom(generic.observerRadiusKm)
      return true
    } catch (_e) {
      this.movePetalCamera(center.latitude, center.longitude, this.radiusZoom(generic.observerRadiusKm))
      return true
    }
  }

  private movePetalCamera(lat: number, lon: number, zoom: number): void {
    const controller = this.controller
    if (!controller || !this.petalReady) return
    const target: mapCommon.LatLng = { latitude: clamp(lat, -84, 84), longitude: lon }
    this.currentTarget = target
    this.currentZoom = clamp(zoom, 1, 14)
    try {
      controller.animateCamera(map.newCameraPosition({ target: target, zoom: this.currentZoom }), 450)
    } catch (_e) {
      try {
        controller.moveCamera(map.newCameraPosition({ target: target, zoom: this.currentZoom }))
      } catch (_e2) {}
    }
  }

  private stepPetalZoom(delta: number): void {
    const controller = this.controller
    if (!controller || !this.petalReady) return
    try {
      const cam = controller.getCameraPosition()
      if (cam && cam.target) {
        this.currentTarget = cam.target
        if (typeof cam.zoom === 'number' && Number.isFinite(cam.zoom)) {
          this.currentZoom = cam.zoom
        }
      }
    } catch (_e) {}
    const nextZoom = clamp(this.currentZoom + delta, 1, 14)
    this.currentZoom = nextZoom
    try {
      controller.animateCamera(map.newCameraPosition({ target: this.currentTarget, zoom: nextZoom }), 180)
    } catch (_e) {
      try {
        controller.moveCamera(map.newCameraPosition({ target: this.currentTarget, zoom: nextZoom }))
      } catch (_e2) {}
    }
  }

  private handleWheelZoom(event: AxisEvent): void {
    const now = Date.now()
    if (now - this.lastWheelZoomAt < 50) return
    const v = event.getVerticalAxisValue()
    if (!Number.isFinite(v) || Math.abs(v) < 0.01) return
    this.lastWheelZoomAt = now
    const delta = v < 0 ? 0.85 : -0.85
    if (this.usePetalMode && this.petalReady) {
      this.stepPetalZoom(delta)
    } else {
      const next = clamp(this.zoomScale * (v < 0 ? 1.18 : 0.85), 1.0, 4.0)
      this.zoomScale = next
      if (next <= 1.02) {
        this.panX = 0
        this.panY = 0
      }
    }
  }

  private async probeLocation(lat: number, lon: number, animateToSpot: boolean, targetZoom: number = 5.2,
    labelOverride: string = ''): Promise<void> {
    const cleanLat = clamp(lat, -89.5, 89.5)
    let cleanLon = lon
    while (cleanLon > 180) cleanLon -= 360
    while (cleanLon < -180) cleanLon += 360

    const seq = ++this.probeSeq
    this.probedLat = cleanLat
    this.probedLon = cleanLon
    this.selectedPhaseId = 'max'
    this.mapLayerMenuOpen = false
    if (this.genericOverlay !== undefined) this.genericDetailExpanded = true
    this.probing = true
    const described = labelOverride.length > 0
      ? labelOverride
      : (this.onDescribePlace !== undefined ? this.onDescribePlace(cleanLat, cleanLon).trim() : '')
    this.probedLabel = described.length > 0 ? described : formatCoordShort(cleanLat, cleanLon)

    if (this.usePetalMode && this.petalReady) {
      if (animateToSpot) {
        const pt = await this.toMapCoordinate(cleanLat, cleanLon)
        if (!this.alive || seq !== this.probeSeq) return
        this.movePetalCamera(pt.latitude, pt.longitude, targetZoom)
      }
      void this.updateProbeMarker(cleanLat, cleanLon)
    } else {
      this.drawOfflineCanvas()
    }

    if (this.genericOverlay !== undefined) {
      this.genericProbe = undefined
      if (this.onProbeGeneric === undefined) {
        this.probing = false
        return
      }
      try {
        const res = await this.onProbeGeneric(cleanLat, cleanLon)
        if (!this.alive || seq !== this.probeSeq) return
        this.genericProbe = res
      } catch (_err) {
        if (this.alive && seq === this.probeSeq) this.genericProbe = undefined
      } finally {
        if (this.alive && seq === this.probeSeq) this.probing = false
      }
      return
    }
    const kind: 'solar' | 'lunar' = this.mapData?.kind === 'lunar' ? 'lunar' : 'solar'
    const seedJD = this.mapData?.greatestJD ?? this.event?.jd ?? 0
    if (this.onQueryEclipseAtLocation === undefined || !Number.isFinite(seedJD) || seedJD <= 0) {
      this.probing = false
      return
    }
    try {
      const res = await this.onQueryEclipseAtLocation(kind, seedJD, cleanLat, cleanLon)
      if (!this.alive || seq !== this.probeSeq) return
      this.probeResult = res
      // 月食带食月出/月落地区若食甚在地平线下，自动默认选中该地真正可见的阶段，避免一键模拟落到地平线以下
      if (res !== undefined && res.kind === 'lunar' && res.visible && res.visMax === false) {
        if (res.visC3 === true && typeof res.c3At === 'number' && res.c3At > 0) {
          this.selectedPhaseId = 'c3'
        } else if (res.visC2 === true && typeof res.c2At === 'number' && res.c2At > 0) {
          this.selectedPhaseId = 'c2'
        } else if (res.visEnd === true && typeof res.c4At === 'number' && res.c4At > 0) {
          this.selectedPhaseId = 'c4'
        } else if (res.visStart === true && typeof res.c1At === 'number' && res.c1At > 0) {
          this.selectedPhaseId = 'c1'
        }
      }
    } catch (_err) {
      if (!this.alive || seq !== this.probeSeq) return
      this.probeResult = undefined
    } finally {
      if (this.alive && seq === this.probeSeq) {
        this.probing = false
      }
    }
  }

  private async flyToGreatest(): Promise<void> {
    const pt = this.greatestPointCoords()
    if (pt === undefined) return
    await this.probeLocation(pt[0], pt[1], true, this.mapData?.kind === 'solar' ? 4.4 : 2.8, this.bestPointLabel())
  }

  private async recenterToObserver(): Promise<void> {
    if (!Number.isFinite(this.observerLat) || !Number.isFinite(this.observerLon)) return
    const generic = this.genericOverlay
    const fitRadius = generic !== undefined && generic.observerRadiusKm > 0
    await this.probeLocation(this.observerLat, this.observerLon, !fitRadius, 4.8)
    if (!fitRadius) return
    if (this.usePetalMode && this.petalReady && this.controller !== undefined) {
      await this.fitObserverRadius(this.controller)
    } else if (!this.usePetalMode || this.petalFailed) {
      this.drawOfflineCanvas()
    }
  }

  private triggerExternalMap(): void {
    if (this.onOpenExternalMap === undefined) return
    const hasProbe = Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)
    const lat = hasProbe ? this.probedLat : this.observerLat
    const lon = hasProbe ? this.probedLon : this.observerLon
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return
    const label = hasProbe && this.probedLabel.length > 0
      ? this.probedLabel
      : this.t('观测点', 'Observing site') + ' ' + formatCoordShort(lat, lon)
    this.onOpenExternalMap(label, lat, lon)
  }

  private phaseChipsForProbe(): PhaseChipItem[] {
    const res = this.probeResult
    if (res === undefined || !res.visible) return []
    const items: PhaseChipItem[] = []
    if (res.kind === 'solar') {
      if (typeof res.c1At === 'number' && res.c1At > 0) {
        items.push({ id: 'c1', labelZh: '初亏', labelEn: 'C1', atMs: res.c1At })
      }
      if (typeof res.c2At === 'number' && res.c2At > 0) {
        items.push({ id: 'c2', labelZh: '食既', labelEn: 'C2', atMs: res.c2At })
      }
      if (res.maxAt > 0) {
        items.push({ id: 'max', labelZh: '食甚', labelEn: 'Max', atMs: res.maxAt })
      }
      if (typeof res.c3At === 'number' && res.c3At > 0) {
        items.push({ id: 'c3', labelZh: '生光', labelEn: 'C3', atMs: res.c3At })
      }
      if (typeof res.c4At === 'number' && res.c4At > 0) {
        items.push({ id: 'c4', labelZh: '复圆', labelEn: 'C4', atMs: res.c4At })
      }
    } else {
      if (typeof res.c1At === 'number' && res.c1At > 0) {
        items.push({ id: 'c1', labelZh: '初亏', labelEn: 'U1', atMs: res.c1At })
      }
      if (typeof res.c2At === 'number' && res.c2At > 0) {
        items.push({ id: 'c2', labelZh: '食既', labelEn: 'U2', atMs: res.c2At })
      }
      if (res.maxAt > 0) {
        items.push({ id: 'max', labelZh: '食甚', labelEn: 'Max', atMs: res.maxAt })
      }
      if (typeof res.c3At === 'number' && res.c3At > 0) {
        items.push({ id: 'c3', labelZh: '生光', labelEn: 'U3', atMs: res.c3At })
      }
      if (typeof res.c4At === 'number' && res.c4At > 0) {
        items.push({ id: 'c4', labelZh: '复圆', labelEn: 'U4', atMs: res.c4At })
      }
    }
    return items
  }

  private selectedPhaseLabel(): string {
    const chips = this.phaseChipsForProbe()
    const match = chips.find((item: PhaseChipItem) => item.id === this.selectedPhaseId)
    if (match !== undefined) return this.isZh() ? match.labelZh : match.labelEn
    return this.t('食甚', 'Max')
  }

  private selectedPhaseAtMs(): number {
    const res = this.probeResult
    if (res === undefined) return 0
    const chips = this.phaseChipsForProbe()
    const match = chips.find((item: PhaseChipItem) => item.id === this.selectedPhaseId)
    return match !== undefined ? match.atMs : res.maxAt
  }

  private selectedSimulateJD(): number {
    const res = this.probeResult
    if (res === undefined) return this.event?.jd ?? 0
    if (this.selectedPhaseId === 'max') return res.maxJD
    const atMs = this.selectedPhaseAtMs()
    if (atMs > 0) return atMs / 86400000 + 2440587.5
    return res.maxJD
  }

  private probeTypeBadgeText(res: EclipseLocalProbeResult): string {
    if (!res.visible) return this.t('该地不可见', 'Not Visible')
    if (res.kind === 'lunar') {
      if (res.type === 'full') return this.t('全程可见', 'Full Eclipse')
      if (res.type === 'eclipse_rise') return this.t('带食月出', 'Eclipse at Rise')
      if (res.type === 'eclipse_set') return this.t('带食月落', 'Eclipse at Set')
      return this.t('月出/月落带食', 'Partial View')
    }
    if (res.type === 'total') return this.t('日全食', 'Total')
    if (res.type === 'annular') return this.t('日环食', 'Annular')
    return this.t('日偏食', 'Partial')
  }

  private probeTypeBadgeBg(res: EclipseLocalProbeResult): string {
    if (!res.visible) return 'rgba(120, 134, 158, 0.34)'
    if (res.kind === 'lunar') {
      if (res.type === 'full') return 'rgba(206, 74, 46, 0.90)'
      if (res.type === 'eclipse_rise') return 'rgba(226, 118, 48, 0.90)'
      if (res.type === 'eclipse_set') return 'rgba(176, 94, 138, 0.88)'
      return 'rgba(206, 74, 46, 0.84)'
    }
    if (res.type === 'total') return 'rgba(255, 72, 34, 0.90)'
    if (res.type === 'annular') return 'rgba(245, 130, 32, 0.90)'
    return 'rgba(56, 132, 244, 0.85)'
  }

  private probeMetricsSummary(res: EclipseLocalProbeResult): string {
    const zh = this.isZh()
    if (!res.visible) {
      return zh
        ? (res.kind === 'lunar'
          ? '该地点本次月食位于地平线下，点击红色或暖橙可见区试看。'
          : '该地点本次食相不可见，点击橙色食带或偏食阴影区试看。')
        : (res.kind === 'lunar'
          ? 'Moon is below the horizon here. Tap the shaded visibility zone.'
          : 'Not visible here. Tap the orange central band or shaded partial zone.')
    }
    const parts: string[] = []
    if (res.kind === 'solar') {
      if (res.type === 'total' || res.type === 'annular') {
        const dur = formatDurationText(res.durationSec, zh)
        if (dur.length > 0) {
          parts.push(zh
            ? `${res.type === 'total' ? '全食' : '环食'} ${dur}`
            : `${res.type === 'total' ? 'Totality' : 'Annularity'} ${dur}`)
        }
        parts.push(zh ? `食分 ${res.magnitude.toFixed(3)}` : `Mag ${res.magnitude.toFixed(3)}`)
      } else {
        parts.push(zh ? `最大食分 ${res.magnitude.toFixed(2)}` : `Mag ${res.magnitude.toFixed(2)}`)
        parts.push(zh ? `遮蔽 ${Math.round(res.obscuration * 100)}%` : `${Math.round(res.obscuration * 100)}% covered`)
      }
      parts.push(zh ? `食甚仰角 ${Math.round(res.sunAltAtMax)}°` : `Sun alt ${Math.round(res.sunAltAtMax)}°`)
    } else {
      if (typeof res.totalitySec === 'number' && res.totalitySec > 0) {
        const totDur = formatDurationText(res.totalitySec, zh)
        if (totDur.length > 0) {
          parts.push(zh ? `全食 ${totDur}` : `Totality ${totDur}`)
        }
      }
      parts.push(zh ? `食分 ${res.magnitude.toFixed(2)}` : `Mag ${res.magnitude.toFixed(2)}`)
      if (res.visMax === false) {
        parts.push(zh ? '食甚在地平线下' : 'Max below horizon')
      } else {
        parts.push(zh ? `食甚月高 ${Math.round(res.sunAltAtMax)}°` : `Moon alt ${Math.round(res.sunAltAtMax)}°`)
      }
    }
    return parts.join(' · ')
  }

  private triggerSimulateHere(): void {
    const overlay = this.genericOverlay
    if (overlay !== undefined) {
      if (overlay.empty || this.onSimulateGenericAtLocation === undefined) return
      const lat = this.activeLat()
      const lon = this.activeLon()
      if (!Number.isFinite(lat) || !Number.isFinite(lon)) return
      this.onSimulateGenericAtLocation(lat, lon, this.activePlaceLabel())
      return
    }
    const res = this.probeResult
    if (res === undefined || !res.visible || !Number.isFinite(this.probedLat) || !Number.isFinite(this.probedLon)) return
    const targetJd = this.selectedSimulateJD()
    if (!Number.isFinite(targetJd) || targetJd <= 0) return
    const isSolar = res.kind === 'solar'
    const target = isSolar ? 'Sun' : 'Moon'
    if (this.onSimulateEclipseAtLocation !== undefined) {
      this.onSimulateEclipseAtLocation(this.probedLat, this.probedLon, this.probedLabel, targetJd, target, isSolar)
    }
  }

  private drawEclipseFillPolygons(ctx: CanvasRenderingContext2D, w: number, h: number,
    polygons: Array<GeoPoint[]>, fill: string): void {
    if (polygons.length === 0) return
    ctx.fillStyle = fill
    for (let p = 0; p < polygons.length; p++) {
      const pts = polygons[p]
      if (pts.length < 3) continue
      ctx.beginPath()
      for (let i = 0; i < pts.length; i++) {
        const x = ((pts[i].longitude + 180) / 360) * w
        const y = ((90 - pts[i].latitude) / 180) * h
        if (i === 0) ctx.moveTo(x, y)
        else ctx.lineTo(x, y)
      }
      ctx.closePath()
      ctx.fill()
    }
  }

  private drawOfflineCanvas(): void {
    const ctx = this.offlineCtx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    this.offlineCanvasWidth = w
    this.offlineCanvasHeight = h
    ctx.clearRect(0, 0, w, h)
    const data = this.mapData
    if (data === undefined) {
      if (this.genericOverlay === undefined) return
      this.drawGenericOfflineCanvas(this.genericOverlay, ctx, w, h)
      this.drawOfflineObserverOverlay(ctx, w, h)
      return
    }

    ctx.fillStyle = this.c.isNight ? 'rgba(22, 8, 8, 0.34)' : 'rgba(130, 152, 182, 0.20)'
    ctx.fillRect(0, 0, w, h)

    if (data.kind === 'lunar' && Array.isArray(data.subLunarPoints) && data.subLunarPoints.length > 0) {
      const vec = buildLunarEclipseVectorLayers(data.subLunarPoints)
      this.drawEclipseFillPolygons(ctx, w, h, vec.visible.fillPolygons,
        this.c.isNight ? 'rgba(184, 72, 48, 0.27)' : 'rgba(217, 120, 78, 0.28)')
      this.drawEclipseFillPolygons(ctx, w, h, vec.fullVisible.fillPolygons,
        this.c.isNight ? 'rgba(214, 62, 40, 0.38)' : 'rgba(206, 74, 46, 0.39)')
    } else if (data.kind === 'solar') {
      const vec = this.solarLayersFor(data)
      this.drawEclipseFillPolygons(ctx, w, h, vec.partial.fillPolygons,
        this.c.isNight ? 'rgba(124, 42, 30, 0.28)' : 'rgba(22, 47, 86, 0.34)')
      this.drawEclipseFillPolygons(ctx, w, h, vec.deepPartial.fillPolygons,
        this.c.isNight ? 'rgba(196, 74, 44, 0.35)' : 'rgba(255, 123, 36, 0.37)')
      const path = data.centralPath ?? []
      if (path.length >= 2) {
        const drawPath = (strokeColor: string, widthPx: number): void => {
          ctx.strokeStyle = strokeColor
          ctx.lineWidth = widthPx
          ctx.lineCap = 'round'
          ctx.lineJoin = 'round'
          ctx.beginPath()
          let started = false
          let prevLon = 0
          for (let i = 0; i < path.length; i++) {
            const pt = path[i]
            const lat = pt[0] ?? 0
            const lon = pt[1] ?? 0
            const x = ((lon + 180) / 360) * w
            const y = ((90 - lat) / 180) * h
            if (!started || Math.abs(lon - prevLon) > 90) {
              ctx.moveTo(x, y)
              started = true
            } else {
              ctx.lineTo(x, y)
            }
            prevLon = lon
          }
          ctx.stroke()
        }
        drawPath(this.c.isNight ? 'rgba(255, 160, 130, 0.55)' : 'rgba(255, 224, 150, 0.55)', Math.max(4.0, w * 0.012))
        drawPath(this.c.isNight ? '#FF7043' : '#FF3D00', Math.max(2.2, w * 0.007))
      }
    }

    ctx.strokeStyle = this.c.isNight ? 'rgba(255,140,120,0.10)' : 'rgba(255,255,255,0.14)'
    ctx.lineWidth = 0.6
    ctx.beginPath()
    ctx.moveTo(0, h * 0.5)
    ctx.lineTo(w, h * 0.5)
    ctx.moveTo(w * 0.5, 0)
    ctx.lineTo(w * 0.5, h)
    ctx.stroke()

    const greatest = this.greatestPointCoords()
    if (greatest !== undefined) {
      const gx = ((greatest[1] + 180) / 360) * w
      const gy = ((90 - greatest[0]) / 180) * h
      ctx.beginPath()
      ctx.arc(gx, gy, Math.max(5.5, w * 0.015), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 213, 79, 0.26)'
      ctx.fill()
      ctx.strokeStyle = 'rgba(255, 224, 130, 0.90)'
      ctx.lineWidth = Math.max(1.0, w * 0.0020)
      ctx.stroke()
      ctx.beginPath()
      ctx.arc(gx, gy, Math.max(3.2, w * 0.009), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 213, 79, 0.58)'
      ctx.fill()
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.95)'
      ctx.lineWidth = Math.max(1.2, w * 0.0026)
      ctx.stroke()
    }

    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      const px = ((this.observerLon + 180) / 360) * w
      const py = ((90 - this.observerLat) / 180) * h
      ctx.beginPath()
      ctx.arc(px, py, Math.max(4.8, w * 0.014), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 255, 255, 0.92)'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(px, py, Math.max(3.4, w * 0.010), 0, Math.PI * 2)
      ctx.fillStyle = this.c.isNight ? '#FF6B4A' : '#2979FF'
      ctx.fill()
    }

    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
      const rx = ((this.probedLon + 180) / 360) * w
      const ry = ((90 - this.probedLat) / 180) * h
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(7.2, w * 0.020), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 82, 82, 0.30)'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(5.0, w * 0.014), 0, Math.PI * 2)
      ctx.fillStyle = '#FFFFFF'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(3.5, w * 0.010), 0, Math.PI * 2)
      ctx.fillStyle = '#FF3D00'
      ctx.fill()
    }
  }

  private drawGenericOfflineCanvas(overlay: OccultationMapOverlay, ctx: CanvasRenderingContext2D,
    w: number, h: number): void {
    const project = (point: OccultationGeoPoint): number[] => {
      return [((point.longitude + 180) / 360) * w, ((90 - clamp(point.latitude, -89.5, 89.5)) / 180) * h]
    }
    for (let p = 0; p < overlay.polygons.length; p++) {
      const polygon = overlay.polygons[p]
      const segments = splitOverlayPolyline(polygon.points)
      // splitOverlayPolyline drops one-point segments; bands always have >= 2 points per side.
      ctx.fillStyle = rgbaFromOverlayColor(polygon.fillColor)
      for (let s = 0; s < segments.length; s++) {
        const seg = segments[s]
        if (seg.length < 2) continue
        ctx.beginPath()
        for (let i = 0; i < seg.length; i++) {
          const x = ((seg[i].longitude + 180) / 360) * w
          const y = ((90 - clamp(seg[i].latitude, -89.5, 89.5)) / 180) * h
          if (i === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.closePath()
        ctx.fill()
        if (polygon.strokeWidth > 0) {
          ctx.strokeStyle = rgbaFromOverlayColor(polygon.strokeColor)
          ctx.lineWidth = polygon.strokeWidth
          ctx.stroke()
        }
      }
    }
    const drawLine = (points: Array<OccultationGeoPoint>, color: string, width: number, dashed: boolean): void => {
      ctx.strokeStyle = rgbaFromOverlayColor(color)
      ctx.lineWidth = Math.max(1, width * 0.8)
      ctx.lineCap = 'round'
      ctx.lineJoin = 'round'
      if (dashed) ctx.setLineDash([6, 4])
      else ctx.setLineDash([])
      const segments = splitOverlayPolyline(points)
      for (let s = 0; s < segments.length; s++) {
        const seg = segments[s]
        if (seg.length < 2) continue
        ctx.beginPath()
        for (let i = 0; i < seg.length; i++) {
          const x = ((seg[i].longitude + 180) / 360) * w
          const y = ((90 - clamp(seg[i].latitude, -89.5, 89.5)) / 180) * h
          if (i === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.stroke()
      }
      ctx.setLineDash([])
    }
    for (let i = 0; i < overlay.terminator.length; i++) {
      const line = overlay.terminator[i]
      drawLine(line.points, line.color, line.width, line.dashed)
    }
    for (let i = 0; i < overlay.polylines.length; i++) {
      const line = overlay.polylines[i]
      drawLine(line.points, line.color, line.width, line.dashed)
    }
    for (let m = 0; m < overlay.markers.length; m++) {
      const pt = project(overlay.markers[m].point)
      ctx.beginPath()
      ctx.arc(pt[0], pt[1], Math.max(4.4, w * 0.011), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 213, 79, 0.26)'
      ctx.fill()
      ctx.strokeStyle = 'rgba(255, 224, 130, 0.90)'
      ctx.lineWidth = Math.max(0.9, w * 0.0018)
      ctx.stroke()
      ctx.beginPath()
      ctx.arc(pt[0], pt[1], Math.max(2.6, w * 0.007), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 213, 79, 0.58)'
      ctx.fill()
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.95)'
      ctx.lineWidth = Math.max(1.0, w * 0.0022)
      ctx.stroke()
    }
  }

  private drawOfflineObserverOverlay(ctx: CanvasRenderingContext2D, w: number, h: number): void {
    const generic = this.genericOverlay
    const obsFinite = Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)
    if (generic !== undefined && generic.observerRadiusKm > 0 && obsFinite) {
      const ring = buildObserverRadiusRing(this.observerLat, this.observerLon, generic.observerRadiusKm, 96)
      if (ring.length >= 3) {
        ctx.beginPath()
        for (let i = 0; i < ring.length; i++) {
          const x = ((ring[i].longitude + 180) / 360) * w
          const y = ((90 - clamp(ring[i].latitude, -89.5, 89.5)) / 180) * h
          if (i === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.closePath()
        ctx.fillStyle = 'rgba(255, 105, 205, 0.13)'
        ctx.fill()
        ctx.strokeStyle = 'rgba(255, 135, 220, 0.90)'
        ctx.lineWidth = 2.2
        ctx.stroke()
      }
    }
    if (obsFinite) {
      const px = ((this.observerLon + 180) / 360) * w
      const py = ((90 - this.observerLat) / 180) * h
      if (generic !== undefined) {
        // Single small site dot; the configured visible-radius ring is the only ring drawn.
        ctx.beginPath()
        ctx.arc(px, py, Math.max(2.8, w * 0.007), 0, Math.PI * 2)
        ctx.fillStyle = this.c.isNight ? '#FF9470' : '#4DA6FF'
        ctx.fill()
      } else {
        ctx.beginPath()
        ctx.arc(px, py, Math.max(4.8, w * 0.014), 0, Math.PI * 2)
        ctx.fillStyle = 'rgba(255, 255, 255, 0.92)'
        ctx.fill()
        ctx.beginPath()
        ctx.arc(px, py, Math.max(3.4, w * 0.010), 0, Math.PI * 2)
        ctx.fillStyle = this.c.isNight ? '#FF6B4A' : '#2979FF'
        ctx.fill()
      }
    }
    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
      const rx = ((this.probedLon + 180) / 360) * w
      const ry = ((90 - this.probedLat) / 180) * h
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(7.2, w * 0.020), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 82, 82, 0.30)'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(5.0, w * 0.014), 0, Math.PI * 2)
      ctx.fillStyle = '#FFFFFF'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(rx, ry, Math.max(3.5, w * 0.010), 0, Math.PI * 2)
      ctx.fillStyle = '#FF3D00'
      ctx.fill()
    }
  }

  private genericFilterLabel(filter: string): string {
    if (filter === 'solar') return this.t('仅太阳', 'Solar only')
    if (filter === 'lunar') return this.t('仅月亮', 'Lunar only')
    if (filter === 'asteroid') return this.t('仅小行星', 'Asteroid only')
    if (filter === 'planet') return this.t('仅行星', 'Planet only')
    if (filter === 'selected') return this.t('仅选中', 'Selected only')
    return this.t('全部', 'All')
  }

  private genericLayerLabel(layer: string): string {
    if (layer === 'centerline') return this.t('中心线', 'Center line')
    if (layer === 'bounds') return this.t('南北界', 'Limits')
    if (layer === 'uncertainty') return this.t('不确定区', 'Uncertainty')
    if (layer === 'dayNight') return this.t('昼夜线', 'Day/night')
    return layer
  }

  private genericLayerActive(layer: string): boolean {
    const flags = this.genericLayerFlags
    if (flags === undefined) return true
    if (layer === 'centerline') return flags.centerlines
    if (layer === 'bounds') return flags.bounds
    if (layer === 'uncertainty') return flags.uncertainty
    if (layer === 'dayNight') return flags.dayNight
    return true
  }

  private activeLat(): number {
    return Number.isFinite(this.probedLat) ? this.probedLat : this.observerLat
  }

  private activeLon(): number {
    return Number.isFinite(this.probedLon) ? this.probedLon : this.observerLon
  }

  private activePlaceLabel(): string {
    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon) && this.probedLabel.length > 0) {
      return this.probedLabel
    }
    if (this.observerPlaceLabel.length > 0) return this.observerPlaceLabel
    const lat = this.activeLat()
    const lon = this.activeLon()
    if (Number.isFinite(lat) && Number.isFinite(lon)) {
      return this.t('当前观测点', 'Current site') + ' ' + formatCoordShort(lat, lon)
    }
    return this.t('当前观测点', 'Current site')
  }

  private activePlaceCoords(): string {
    const lat = this.activeLat()
    const lon = this.activeLon()
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return '--'
    return formatCoordShort(lat, lon)
  }

  private async recenterActivePlace(): Promise<void> {
    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
      await this.probeLocation(this.probedLat, this.probedLon, true, 4.8)
    } else {
      await this.recenterToObserver()
    }
  }

  private mapLayerAvailable(): boolean {
    return this.usePetalMode && this.petalReady
  }

  private setMapLayerType(type: string): void {
    if (type !== 'standard' && type !== 'terrain' && type !== 'satellite') return
    this.mapLayerMenuOpen = false
    this.mapLayerType = type
    const controller = this.controller
    if (!controller || !this.petalReady) return
    try {
      const targetType = type === 'satellite'
        ? mapCommon.MapType.SATELLITE
        : (type === 'terrain' ? mapCommon.MapType.TERRAIN : mapCommon.MapType.STANDARD)
      controller.setMapType(targetType)
      controller.setDayNightMode(this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO)
      if (type === 'terrain') {
        const camera = controller.getCameraPosition()
        if (camera.zoom <= 5) {
          controller.moveCamera(map.newCameraPosition({ target: camera.target, zoom: 6 }))
        }
      }
    } catch (_err) {}
  }

  private mapLayerTypeLabel(type: string): string {
    if (type === 'terrain') return this.t('地形地图', 'Terrain map')
    if (type === 'satellite') return this.t('卫星地图', 'Satellite map')
    return this.t('标准地图', 'Standard map')
  }

  @Builder
  genericControlsBar() {
    if (this.genericOverlay !== undefined) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text(this.genericOverlay.subtitle)
            .fontSize(11.5).fontColor(this.c.text)
          Text(this.t('点选地图重算本地情况', 'Tap the map to recompute locally'))
            .fontSize(10.5).fontColor(this.c.sub).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 4 }) {
            Text('‹').fontSize(18).fontColor(this.c.text)
              .width(32).height(32).textAlign(TextAlign.Center)
              .backgroundColor(this.overlayBgStrong()).borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { if (this.onSelectGenericEvent !== undefined) this.onSelectGenericEvent(-1) })
            Text('›').fontSize(18).fontColor(this.c.text)
              .width(32).height(32).textAlign(TextAlign.Center)
              .backgroundColor(this.overlayBgStrong()).borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { if (this.onSelectGenericEvent !== undefined) this.onSelectGenericEvent(1) })
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        Scroll() {
          Row({ space: 5 }) {
            ForEach(this.genericFilters, (filter: string) => {
              Text(this.genericFilterLabel(filter))
                .id('occultation-map-filter-' + filter)
                .fontSize(10.5)
                .fontColor(this.genericFilter === filter ? this.c.onAccent : this.c.sub)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .backgroundColor(this.genericFilter === filter ? this.c.accent : this.overlayBgSoft())
                .borderRadius(UI_RADIUS_PILL)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => {
                  if (this.onSetGenericFilter !== undefined) this.onSetGenericFilter(filter)
                })
            }, (filter: string) => filter)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      }
        .width('100%')
        .constraintSize({ maxWidth: 520 })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(this.overlayBgSoft())
        .backdropBlur(18)
        .border({ width: 0.6, color: this.c.border })
        .borderRadius(UI_RADIUS_CARD)
    }
  }

  private genericSimulateEnabled(): boolean {
    const overlay = this.genericOverlay
    return overlay !== undefined && !overlay.empty && this.onSimulateGenericAtLocation !== undefined
  }

  @Builder
  genericLayerMenu() {
    if (this.genericOverlay !== undefined) {
      Column({ space: 2 }) {
        Text(this.t('地图类型', 'Map type'))
          .fontSize(10).fontColor(this.c.sub).width('100%').padding({ left: 8, top: 2, bottom: 2 })
        if (this.mapLayerAvailable()) {
          ForEach(['standard', 'terrain', 'satellite'], (type: string) => {
            Row({ space: 6 }) {
              if (this.mapLayerType === type) {
                Image($r('app.media.ic_check')).width(12).height(12)
                  .supportSvg2(true).colorFilter(tintMatrixFor(this.c.accent))
              }
              Text(this.mapLayerTypeLabel(type)).fontSize(11).fontColor(this.c.text)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }
              .width('100%').height(30).padding({ left: 8, right: 8 })
              .borderRadius(UI_RADIUS_CONTROL)
              .backgroundColor(this.mapLayerType === type ? this.c.softStrong : Color.Transparent)
              .id('occultation-map-layer-type-' + type)
              .onClick(() => { this.setMapLayerType(type) })
          }, (type: string) => type + (this.mapLayerType === type ? ':1' : ':0'))
        } else {
          Text(this.t('离线平图无需底图切换', 'Offline flat map uses its built-in surface'))
            .fontSize(10).fontColor(this.c.sub).padding({ left: 8, right: 8, top: 4, bottom: 4 })
        }
        Row().width('100%').height(0.5).backgroundColor(this.c.border).margin({ top: 4, bottom: 4 })
        Text(this.t('掩凌图层', 'Overlay layers'))
          .fontSize(10).fontColor(this.c.sub).width('100%').padding({ left: 8, top: 2, bottom: 2 })
        ForEach(['centerline', 'bounds', 'uncertainty', 'dayNight'], (layer: string) => {
          Row({ space: 6 }) {
            if (this.genericLayerActive(layer)) {
              Image($r('app.media.ic_check')).width(12).height(12)
                .supportSvg2(true).colorFilter(tintMatrixFor(this.c.accent))
            }
            Text(this.genericLayerLabel(layer)).fontSize(11).fontColor(this.c.text).layoutWeight(1)
          }
            .width('100%').height(30).padding({ left: 8, right: 8 })
            .borderRadius(UI_RADIUS_CONTROL)
            .backgroundColor(this.genericLayerActive(layer) ? this.c.softStrong : Color.Transparent)
            .id('occultation-map-layer-' + layer)
            .onClick(() => { if (this.onToggleGenericLayer !== undefined) this.onToggleGenericLayer(layer) })
        }, (layer: string) => layer + (this.genericLayerActive(layer) ? ':1' : ':0'))
      }
        .width(156).padding(6)
        .backgroundColor(this.c.panelGlassStrong)
        .backdropBlur(26)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_CONTROL)
        .shadow({ radius: 20, color: this.c.shadowSoft, offsetX: 0, offsetY: 8 })
    }
  }

  @Builder
  genericMapSideTools() {
    Column({ space: 8 }) {
      if (this.mapLayerMenuOpen && this.genericOverlay !== undefined) {
        this.genericLayerMenu()
      }
      Row() {
        Image($r('app.media.ic_recenter')).width(18).height(18)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
      }
        .width(40).height(40).justifyContent(FlexAlign.Center)
        .backgroundColor(this.c.panelGlassStrong)
        .backdropBlur(22)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
        .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
        .id('occultation-map-reset-observer')
        .accessibilityText(this.t('定位当前地点', 'Locate current site'))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { void this.recenterToObserver() })
      Row() {
        Image($r('app.media.ic_layers')).width(18).height(18)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.mapLayerMenuOpen ? this.c.accent : this.c.text))
      }
        .width(40).height(40).justifyContent(FlexAlign.Center)
        .backgroundColor(this.c.panelGlassStrong)
        .backdropBlur(22)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
        .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
        .id('occultation-map-layers')
        .accessibilityText(this.t('图层', 'Layers'))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.mapLayerMenuOpen = !this.mapLayerMenuOpen })
    }.alignItems(HorizontalAlign.End)
  }

  @Builder
  genericBottomCard() {
    if (this.genericOverlay !== undefined) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text(this.activePlaceLabel())
              .fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.c.text).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.activePlaceCoords())
              .fontSize(11.5).fontColor(this.c.sub).width('100%').maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
            .layoutWeight(1).alignItems(HorizontalAlign.Start)
          Row() {
            Image($r('app.media.ic_location')).width(15).height(15)
              .supportSvg2(true).colorFilter(tintMatrixFor(this.c.sub))
          }
            .width(30).height(30).justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.soft)
            .borderRadius(UI_RADIUS_PILL)
        }
          .width('100%').alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .id('occultation-map-view-selected')
          .accessibilityText(this.t('查看当前选点', 'View selected point'))
          .onClick(() => { void this.recenterActivePlace() })

        Row().width('100%').height(0.5).backgroundColor(this.c.border)

        Row() {
          Text(this.t('此地观测', 'At this site'))
            .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          Blank()
          Text(this.activePlaceLabel())
            .fontSize(10.5).fontColor(this.c.sub).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '62%' })
          Text(this.genericDetailExpanded ? '▾' : '▸')
            .fontSize(12).fontColor(this.c.sub).margin({ left: 6 })
        }
          .width('100%').alignItems(VerticalAlign.Center)
          .id('occultation-map-detail-toggle')
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.genericDetailExpanded = !this.genericDetailExpanded })
        if (this.genericDetailExpanded) {
          Scroll() {
            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(this.activePlaceCoords())
                  .fontSize(10.5).fontColor(this.c.sub)
                if (this.genericProbe !== undefined && !this.probing) {
                  Text(this.genericProbe.visible === true
                    ? this.t('本地可见', 'Visible here') : this.t('本地不可见', 'Not visible here'))
                    .fontSize(10).fontWeight(FontWeight.Medium)
                    .fontColor(this.c.onAccent)
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .backgroundColor(this.genericProbe.visible === true ? this.c.accent : this.c.softStrong)
                    .borderRadius(UI_RADIUS_PILL)
                }
              }.alignItems(VerticalAlign.Center).width('100%')
              if (this.probing) {
                Row({ space: 8 }) {
                  LoadingProgress().width(16).height(16).color(this.c.accent)
                  Text(this.t('正在重算该地本地情况…', 'Recomputing local circumstances…'))
                    .fontSize(12).fontColor(this.c.sub)
                }.width('100%').alignItems(VerticalAlign.Center)
              } else if (this.genericProbe !== undefined) {
                Text(this.genericProbe.title)
                  .fontSize(12.5).fontWeight(FontWeight.Medium)
                  .fontColor(this.genericProbe.visible ? this.c.text : this.c.sub)
                  .width('100%')
                ForEach(this.genericProbe.lines, (line: string, index: number) => {
                  Text(line)
                    .fontSize(11)
                    .lineHeight(11 * 1.5)
                    .fontColor(this.c.sub)
                    .width('100%')
                }, (line: string, index: number) => 'map-p:' + index.toString() + ':' + line)
              } else {
                Text(this.t('轻点地图任意位置，重算该点本地掩凌情况', 'Tap anywhere on the map to recompute local circumstances'))
                  .fontSize(11).fontColor(this.c.sub).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)
          }
            .width('100%')
            .constraintSize({ maxHeight: this.isWideLayout ? 220 : 180 })
            .scrollBar(BarState.Off)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .backgroundColor(this.c.soft)
            .borderRadius(UI_RADIUS_CONTROL)
            .border({ width: 0.6, color: this.c.border })
            .id('occultation-map-detail-card')
        }

        Row({ space: 8 }) {
          Button(this.t('模拟此地观测 ↗', 'Simulate here ↗'), { type: ButtonType.Capsule })
            .id('occultation-map-simulate-here')
            .layoutWeight(1).height(38).fontSize(12.5).fontWeight(FontWeight.Medium)
            .fontColor(this.c.isNight ? this.c.onAccent : '#09111E')
            .backgroundColor(this.c.isNight ? this.c.accent : '#FFD54F')
            .enabled(this.genericSimulateEnabled())
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.triggerSimulateHere() })
          Button(this.t('地图与导航', 'Maps & navigation'), { type: ButtonType.Capsule })
            .id('occultation-map-external-nav')
            .layoutWeight(1).height(38).fontSize(12.5).fontColor(this.c.text)
            .backgroundColor(this.c.soft)
            .border({ width: 0.5, color: this.c.border })
            .enabled(this.onOpenExternalMap !== undefined)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.triggerExternalMap() })
        }
          .width('100%')
          .id('occultation-map-external-nav-quick')
      }
        .width(this.isWideLayout ? 400 : '100%')
        .constraintSize({ maxWidth: 460 })
        .padding(14)
        .backgroundColor(this.c.panelGlassStrong)
        .backdropBlur(28)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_CARD)
        .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
    }
  }

  @Builder
  genericBottomOverlay() {
    if (this.genericOverlay !== undefined) {
      if (this.isWideLayout) {
        Row() {
          Column({ space: 8 }) {
            this.genericBottomCard()
          }
            .width(400)
            .padding({ left: 18, bottom: 16 })
            .hitTestBehavior(HitTestMode.Transparent)
          Blank().hitTestBehavior(HitTestMode.None)
          Column({ space: 8 }) {
            this.genericMapSideTools()
          }
            .padding({ right: 18, bottom: 16 })
            .hitTestBehavior(HitTestMode.Transparent)
        }
          .width('100%').height('100%')
          .alignItems(VerticalAlign.Bottom)
          .hitTestBehavior(HitTestMode.Transparent)
      } else {
        Column({ space: 8 }) {
          Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
          Row() {
            Blank()
            Column({ space: 8 }) {
              this.genericMapSideTools()
            }
          }
            .width('100%')
            .hitTestBehavior(HitTestMode.Transparent)
          this.genericBottomCard()
        }
          .width('100%').height('100%')
          .padding({ left: 12, right: 12, bottom: 14 })
          .alignItems(HorizontalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
      }
    }
  }

  private switchMode(toPetal: boolean): void {
    if (toPetal === this.usePetalMode) return
    if (toPetal) {
      if (!this.canUsePetalOnline()) return
      this.usePetalMode = true
      this.startPetalMap()
    } else {
      this.clearPetalTimeout()
      this.clearPetalOverlays()
      this.petalStarted = false
      this.petalReady = false
      this.controller = undefined
      this.usePetalMode = false
    }
  }

  @Builder
  legendPill() {
    Row({ space: 10 }) {
      if (this.mapData?.kind === 'lunar') {
        Row({ space: 4 }) {
          Row().width(9).height(9).borderRadius(2).backgroundColor('#CE4A2E')
          Text(this.t('全程可见', 'Full')).fontSize(11).fontColor(this.c.text)
        }
        Row({ space: 4 }) {
          Row().width(9).height(9).borderRadius(2).backgroundColor('#DE7A52')
          Text(this.t('带食月出/落', 'Rise/Set')).fontSize(11).fontColor(this.c.text)
        }
      } else {
        Row({ space: 4 }) {
          Row().width(11).height(4).borderRadius(2).backgroundColor('#FF4500')
          Text(this.t('全食/环食带', 'Central')).fontSize(11).fontColor(this.c.text)
        }
        Row({ space: 4 }) {
          Row().width(9).height(9).borderRadius(2).backgroundColor('rgba(255, 130, 48, 0.72)')
            .border({ width: 0.8, color: '#FFB870' })
          Text(this.t('≥50% 深偏食', '≥50%')).fontSize(11).fontColor(this.c.text)
        }
        Row({ space: 4 }) {
          Row().width(9).height(9).borderRadius(2).backgroundColor('rgba(34, 62, 108, 0.78)')
            .border({ width: 0.8, color: '#7CB8FF' })
          Text(this.t('偏食区', 'Partial')).fontSize(11).fontColor(this.c.text)
        }
      }
      Row({ space: 4 }) {
        Row().width(8).height(8).borderRadius(4).backgroundColor('#FFD54F')
        Text(this.mapData?.kind === 'lunar' ? this.t('月下中心', 'Zenith') : this.t('最佳点', 'Max'))
          .fontSize(11).fontColor(this.c.text)
      }
      Row({ space: 4 }) {
        Row().width(8).height(8).borderRadius(4).backgroundColor('#2979FF')
          .border({ width: 1.2, color: '#FFFFFF' })
        Text(this.t('当前', 'You')).fontSize(11).fontColor(this.c.text)
      }
    }
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .backgroundColor(this.overlayBg())
      .backdropBlur(20)
      .border({ width: 0.6, color: this.c.border })
      .borderRadius(UI_RADIUS_PILL)
  }

  @Builder
  quickActionsBar() {
    Row({ space: 8 }) {
      if (this.hasGreatestPoint()) {
        Row({ space: 5 }) {
          Text('★').fontSize(12).fontColor('#FFD54F')
          Text(this.mapData?.kind === 'lunar' ? this.t('月下中心', 'Sub-lunar') : this.t('最佳观测点', 'Greatest'))
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        }
          .height(34)
          .padding({ left: 12, right: 13 })
          .backgroundColor(this.overlayBgStrong())
          .backdropBlur(20)
          .border({ width: 0.7, color: 'rgba(255, 213, 79, 0.34)' })
          .borderRadius(UI_RADIUS_PILL)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { void this.flyToGreatest() })
      }

      Row({ space: 6 }) {
        Row().width(8).height(8).borderRadius(4).backgroundColor('#4096FF')
          .border({ width: 1.2, color: '#FFFFFF' })
        Text(this.t('我的位置', 'My Location')).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.text)
      }
        .height(34)
        .padding({ left: 12, right: 13 })
        .backgroundColor(this.overlayBgStrong())
        .backdropBlur(20)
        .border({ width: 0.7, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { void this.recenterToObserver() })

      if (this.usePetalMode && this.petalReady) {
        Row() {
          Row() {
            Text('−')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
          }
            .width(36)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.stepPetalZoom(-1.1) })
          Row().width(0.6).height(16).backgroundColor(this.c.border)
          Row() {
            Text('+')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
          }
            .width(36)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.stepPetalZoom(1.1) })
        }
          .backgroundColor(this.overlayBgStrong())
          .backdropBlur(20)
          .border({ width: 0.7, color: this.c.border })
          .borderRadius(UI_RADIUS_PILL)
      }
    }
      .alignItems(VerticalAlign.Center)
  }

  @Builder
  probeInspectorCard() {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.probedLabel)
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '66%' })
            if (this.probeResult !== undefined && !this.probing) {
              Text(this.probeTypeBadgeText(this.probeResult))
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .backgroundColor(this.probeTypeBadgeBg(this.probeResult))
                .borderRadius(UI_RADIUS_PILL)
            }
          }.alignItems(VerticalAlign.Center)
          Text(formatCoordShort(this.probedLat, this.probedLon))
            .fontSize(10.5)
            .fontColor(this.c.sub)
        }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

        Button('✕', { type: ButtonType.Circle })
          .width(28)
          .height(28)
          .fontSize(12)
          .fontColor(this.c.sub)
          .backgroundColor(this.c.soft)
          .onClick(() => {
            this.probedLat = NaN
            this.probedLon = NaN
            this.probeResult = undefined
            this.genericProbe = undefined
            if (this.probeMarkerRef !== undefined) {
              try { this.probeMarkerRef.remove() } catch (_e) {}
              this.probeMarkerRef = undefined
            }
            if (!this.usePetalMode || this.petalFailed) {
              this.drawOfflineCanvas()
            }
          })
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.probing) {
        Row({ space: 8 }) {
          LoadingProgress().width(16).height(16).color(this.c.accent)
          Text(this.t('正在按贝塞尔几何计算该地食况…', 'Computing local Besselian eclipse…'))
            .fontSize(12)
            .fontColor(this.c.sub)
        }.width('100%').alignItems(VerticalAlign.Center)
      } else if (this.probeResult !== undefined) {
        Text(this.probeMetricsSummary(this.probeResult))
          .fontSize(12)
          .fontColor(this.probeResult.visible ? this.c.text : this.c.sub)
          .width('100%')

        if (this.probeResult.visible) {
          Row() {
            Text(this.t(`设备时间 (${deviceTzLabel()})`, `Device time (${deviceTzLabel()})`))
              .fontSize(10)
              .fontColor(this.c.sub)
            Blank()
            if (this.selectedPhaseAtMs() > 0) {
              Text(this.t(
                `${this.selectedPhaseLabel()}当地约 ${formatApproxLocalClock(this.selectedPhaseAtMs(), this.probedLon)}`,
                `Local ~${formatApproxLocalClock(this.selectedPhaseAtMs(), this.probedLon)}`
              ))
                .fontSize(10)
                .fontColor(this.c.sub)
            }
          }.width('100%').alignItems(VerticalAlign.Center)

          Row({ space: 5 }) {
            ForEach(this.phaseChipsForProbe(), (chip: PhaseChipItem) => {
              Column({ space: 2 }) {
                Text(this.isZh() ? chip.labelZh : chip.labelEn)
                  .fontSize(10)
                  .fontColor(this.selectedPhaseId === chip.id ? '#FFE082' : this.c.sub)
                Text(formatClockHHMM(chip.atMs))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.selectedPhaseId === chip.id ? '#FFF3C4' : this.c.sub)
              }
                .padding({ left: 6, right: 6, top: 5, bottom: 5 })
                .backgroundColor(this.selectedPhaseId === chip.id
                  ? 'rgba(255, 213, 79, 0.18)'
                  : this.c.soft)
                .border({
                  width: this.selectedPhaseId === chip.id ? 1.1 : 0.6,
                  color: this.selectedPhaseId === chip.id ? '#FFD54F' : this.c.border
                })
                .borderRadius(UI_RADIUS_CONTROL)
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.selectedPhaseId = chip.id })
            }, (chip: PhaseChipItem) => `${chip.id}:${chip.atMs}:${this.selectedPhaseId === chip.id ? 1 : 0}`)
          }.width('100%')

          if (this.onSimulateEclipseAtLocation !== undefined) {
            Button(this.t(`模拟此地${this.selectedPhaseLabel()} ↗`, `Simulate ${this.selectedPhaseLabel()} Here ↗`),
              { type: ButtonType.Capsule })
              .width('100%')
              .height(38)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.isNight ? this.c.onAccent : '#09111E')
              .backgroundColor(this.c.isNight ? this.c.accent : '#FFD54F')
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { this.triggerSimulateHere() })
          }
        }
      }
    }
      .width(this.isWideLayout ? 364 : '100%')
      .constraintSize({ maxWidth: 400 })
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(this.overlayBgStrong())
      .backdropBlur(24)
      .border({ width: 0.8, color: this.c.border })
      .borderRadius(UI_RADIUS_CARD)
  }

  @Builder
  emptyGuideCard() {
    Row({ space: 8 }) {
      Text(this.genericOverlay !== undefined
        ? this.t('轻点地球任意位置，重算该点本地掩凌情况', 'Tap anywhere on the globe to recompute local circumstances')
        : this.t('轻点地球任意位置，查询当地食况并模拟观看', 'Tap anywhere on the globe to inspect & simulate'))
        .fontSize(12)
        .fontColor(this.c.text)
        .layoutWeight(1)
    }
      .width(this.isWideLayout ? 320 : 'auto')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(this.overlayBg())
      .backdropBlur(20)
      .border({ width: 0.7, color: this.c.border })
      .borderRadius(UI_RADIUS_PILL)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.usePetalMode && this.petalStarted && !this.petalFailed) {
        Stack() {
          MapComponent({ mapOptions: this.mapOptions, mapCallback: this.mapCallback })
            .width('100%')
            .height('100%')
            .onAxisEvent((event: AxisEvent) => { this.handleWheelZoom(event) })
        }
          .width('100%')
          .height('100%')
          .onAxisEvent((event: AxisEvent) => { this.handleWheelZoom(event) })

        if (!this.petalReady) {
          Column({ space: 10 }) {
            LoadingProgress().width(28).height(28).color(this.c.accent)
            Text(this.t('正在加载花瓣地图 3D 地球底图…', 'Loading Petal Maps 3D Globe…'))
              .fontSize(12)
              .fontColor(this.c.text)
          }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(this.overlayLoadingBg())
            .hitTestBehavior(HitTestMode.None)
        }
      } else {
        Column({ space: 12 }) {
          Blank()
          Stack({ alignContent: Alignment.Center }) {
            Image($rawfile('stellarium/textures/earth_cmap.png'))
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Fill)
              .saturate(this.c.isNight ? 0.15 : 0.35)
              .brightness(this.c.isNight ? 0.45 : 1.18)
              .contrast(0.88)
              .accessibilityLevel('no')
              .hitTestBehavior(HitTestMode.None)
            Canvas(this.offlineCtx)
              .width('100%')
              .height('100%')
              .hitTestBehavior(HitTestMode.None)
              .onReady(() => { this.drawOfflineCanvas() })
          }
            .width('100%')
            .aspectRatio(2.0)
            .clip(true)
            .scale({ x: this.zoomScale, y: this.zoomScale })
            .translate({ x: this.panX, y: this.panY })
            .onAxisEvent((event: AxisEvent) => { this.handleWheelZoom(event) })
            .gesture(
              GestureGroup(GestureMode.Parallel,
                PinchGesture({ fingers: 2 })
                  .onActionStart(() => { this.baseZoomScale = this.zoomScale })
                  .onActionUpdate((ev: GestureEvent) => {
                    this.zoomScale = clamp(this.baseZoomScale * ev.scale, 1.0, 4.0)
                    if (this.zoomScale <= 1.02) { this.panX = 0; this.panY = 0 }
                  }),
                PanGesture({ fingers: 1 })
                  .onActionStart(() => { this.basePanX = this.panX; this.basePanY = this.panY })
                  .onActionUpdate((ev: GestureEvent) => {
                    if (this.zoomScale <= 1.02) return
                    const maxPan = 220 * (this.zoomScale - 1)
                    this.panX = clamp(this.basePanX + ev.offsetX, -maxPan, maxPan)
                    this.panY = clamp(this.basePanY + ev.offsetY, -maxPan * 0.6, maxPan * 0.6)
                  })
              )
            )
            .onClick((event: ClickEvent) => {
              const w = this.offlineCanvasWidth
              const h = this.offlineCanvasHeight
              if (w > 2 && h > 2) {
                const lon = (event.x / w) * 360 - 180
                const lat = 90 - (event.y / h) * 180
                void this.probeLocation(lat, lon, false)
              }
            })
          Text(this.t('轻点地图任意位置查询当地食况与模拟观看 · 双指或滚轮缩放',
            'Tap anywhere to inspect local eclipse & simulate · Pinch or scroll to zoom'))
            .fontSize(11.5)
            .fontColor(this.c.sub)
          Blank()
        }
          .width('100%')
          .height('100%')
          .padding({ left: 12, right: 12, top: 56, bottom: 110 })
          .backgroundColor(this.overlayPageBg())
          .onAxisEvent((event: AxisEvent) => { this.handleWheelZoom(event) })
      }

      // 夜间遮罩：覆盖在底图之上、控件之下，保护暗适应（与地点选点地图一致）。
      if (this.c.isNight) {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor(this.c.mapNightTint)
          .hitTestBehavior(HitTestMode.None)
      }

      // 顶部悬浮栏：左上标题 + 模式切换，右上关闭按钮
      Row({ space: 10 }) {
        Row({ space: 10 }) {
          Text(this.headerTitleText())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.canUsePetalOnline()) {
            Row().width(0.6).height(14).backgroundColor(this.c.border)
            Row({ space: 3 }) {
              Text(this.t('花瓣地图', 'Petal'))
                .fontSize(11.5)
                .fontWeight(this.usePetalMode ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.usePetalMode ? this.c.onAccent : this.c.sub)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(this.usePetalMode ? this.c.accent : Color.Transparent)
                .borderRadius(UI_RADIUS_PILL)
                .onClick(() => { this.switchMode(true) })
              Text(this.t('全球平图', 'Flat'))
                .fontSize(11.5)
                .fontWeight(!this.usePetalMode ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(!this.usePetalMode ? this.c.onAccent : this.c.sub)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(!this.usePetalMode ? this.c.accent : Color.Transparent)
                .borderRadius(UI_RADIUS_PILL)
                .onClick(() => { this.switchMode(false) })
            }
          }
        }
          .padding({ left: 14, right: 8, top: 5, bottom: 5 })
          .backgroundColor(this.overlayBg())
          .backdropBlur(20)
          .border({ width: 0.7, color: this.c.border })
          .borderRadius(UI_RADIUS_PILL)
          .alignItems(VerticalAlign.Center)

        Blank()

        Button('✕', { type: ButtonType.Circle })
          .width(38)
          .height(38)
          .fontSize(15)
          .fontColor(this.c.text)
          .backgroundColor(this.overlayBg())
          .border({ width: 0.7, color: this.c.border })
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.onClose() })
      }
        .width('100%')
        .padding({ left: 18, right: 18, top: this.isWideLayout ? 20 : 44 })
        .alignItems(VerticalAlign.Center)

      if (this.genericOverlay !== undefined) {
        Column() {
          this.genericControlsBar()
        }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 12, right: 12 })
          .position({ x: 0, y: this.isWideLayout ? 72 : 92 })
          .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.genericOverlay !== undefined) {
        this.genericBottomOverlay()
      } else if (this.isWideLayout) {
        // 宽屏左下角：食况模拟卡（或轻提示卡），把画面中央的 3D 地球完整留白
        Column() {
          if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
            this.probeInspectorCard()
          } else {
            this.emptyGuideCard()
          }
        }
          .position({ x: 20, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
          .padding({ bottom: 22 })

        // 宽屏右下角：图例 + 最佳点 / 我的位置 / 缩放统一收拢
        Column({ space: 8 }) {
          this.legendPill()
          this.quickActionsBar()
        }
          .alignItems(HorizontalAlign.End)
          .position({ x: '100%', y: '100%' })
          .markAnchor({ x: '100%', y: '100%' })
          .padding({ right: 20, bottom: 22 })
      } else {
        // 竖屏手机：底部居中紧凑叠排
        Column({ space: 8 }) {
          if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
            this.probeInspectorCard()
          } else {
            this.emptyGuideCard()
          }
          this.legendPill()
          this.quickActionsBar()
        }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 14, right: 14, bottom: 24 })
          .position({ x: 0, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
      }
    }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageBg())
  }
}
