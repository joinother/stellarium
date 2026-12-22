import { LengthMetrics, Theme, display } from '@kit.ArkUI'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { connection } from '@kit.NetworkKit'
import { AsyncCallback, BusinessError } from '@ohos.base'
import hilog from '@ohos.hilog'
import { inverseMapPoint, MapPoint } from '../../pages/MapCoordinate'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyCalendarEvent, CalendarEclipseMapData, EclipseLocalProbeResult } from '../../state/AstronomyCalendarEvent'
import { calendarText } from '../../state/AstronomyCalendarText'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PANEL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { MapHeaderRow, MapToolIconButton } from '../../common/ui/MapChrome'
import { FULLSCREEN_MAP_MAX_ZOOM, FULLSCREEN_MAP_MIN_ZOOM, MapDialogLayout, defaultMapDialogLayout, mapChromePadding, mapChromeSafeInset } from '../../common/derive/mapChrome'
import { MapLegendItem, eclipseMapTopPanelModel, genericMapTopPanelModel, MapTopPanelModel } from '../../common/derive/mapPresentation'
import { tintMatrixFor } from '../../common/ui/IconTint'
import {
  buildLunarEclipseVectorLayers,
  buildSolarEclipseVectorLayersForMap,
  GeoPoint,
  SolarVectorLayers
} from './EclipseContourBuilder'
import { OccultationEvent, OccultationGeoPoint, occultationEventFromCalendarMap, occultationGeometryFromMap, occultationMapLayers } from '../../common/derive/occultationEvents'
import { OccultationMapLayerFlags, OccultationMapOverlay, OccultationOverlayPolygon, OccultationOverlayPolyline, dashedGeodesicRuns } from '../../common/derive/occultationMap'
import { occultationFormatClock, occultationFormatDateTime } from '../../common/derive/occultationFormat'
import { OccultationContact, OccultationContactRole, occultationContactLabel, occultationContactsSorted } from '../../common/derive/occultationContacts'
import { OccultationContactStrip } from '../../common/ui/OccultationContactStrip'
import { OccultationGenericProbe } from '../../pages/StellariumTypes'
import { LocalGlobeMapSupport } from '../location/LocalGlobeMapSupport'

// 日食 / 月食全屏 3D 地球交互沙盘地图（花瓣地图 3D 球面矢量图层；离线使用本地地球贴图 3D 球体）：
// 1. 全量采用矢量 MapPolygon / MapPolyline / MapCircle 渲染偏食区、≥50% 深偏食区、真实物理宽度全食/环食带
//    与最佳食甚点半透明圆形信标，在 3D 地球仪全景与城市街道级缩放下 100% 同步清晰贴合球面；
// 2. 在线/离线均支持轻点任意位置按贝塞尔几何秒算该地食况（含设备时区 + 当地估算时刻对照），并一键临时试看；
// 3. 宽屏（PC/平板）采用四角轻悬浮布局（左下食况卡、右下操作与图例、左上标题与切图），把中央完整 3D 地球留给视野；
// 4. 离线或无网络时复用地图选点同款 LocalGlobeMapSupport：MapType.NONE + 本地地球贴图 3D 球体 + 2D Mercator 贴图。

const PETAL_TIMEOUT_MS: number = 12000
const DEG2RAD: number = Math.PI / 180

function clamp(v: number, lo: number, hi: number): number {
  return v < lo ? lo : (v > hi ? hi : v)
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

function overlayPointsToLatLngs(points: Array<OccultationGeoPoint>): mapCommon.LatLng[] {
  const out: mapCommon.LatLng[] = []
  for (let i = 0; i < points.length; i++) {
    out.push({ latitude: clamp(points[i].latitude, -84.5, 84.5), longitude: points[i].longitude })
  }
  return out
}

// MapKit 折线不支持虚线段样式：按固定长度把虚线拆成多段短折线绘制。
// 虚线段必须与源折线使用同一测地/平面插值方式，否则窄带边界会偏离填充带。
function dashedOverlayRuns(points: Array<OccultationGeoPoint>, geodesic: boolean, dashDeg: number = 2.0,
  gapDeg: number = 1.4): Array<Array<mapCommon.LatLng>> {
  const geoRuns = dashedGeodesicRuns(points, geodesic, dashDeg, gapDeg)
  const out: Array<Array<mapCommon.LatLng>> = []
  for (let i = 0; i < geoRuns.length; i++) out.push(overlayPointsToLatLngs(geoRuns[i]))
  return out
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
  @Prop localGlobeAllowed: boolean = false
  // 大屏设备：与位置选点一致，以面板尺寸的小窗显示事件地图；手机为全屏。
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  onQueryEclipseAtLocation?: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => Promise<EclipseLocalProbeResult | undefined>
  onDescribePlace?: (lat: number, lon: number) => string
  onSimulateEclipseAtLocation?: (event: OccultationEvent, lat: number, lon: number, label: string, targetJd: number) => void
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
  onSimulateGenericAtLocation?: (lat: number, lon: number, label: string, targetJd: number) => void

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @StorageLink('stellariumScreenSafeTopPixels') private screenSafeTopPixels: number = 0
  @StorageLink('stellariumScreenSafeBottomPixels') private screenSafeBottomPixels: number = 0
  @State private isWideLayout: boolean = false
  @State private localGlobe: boolean = false
  @State private petalStarted: boolean = false
  @State private petalReady: boolean = false
  @State private petalFailed: boolean = false

  @State private probedLat: number = NaN
  @State private probedLon: number = NaN
  @State private probedLabel: string = ''
  @State private probing: boolean = false
  @State private probeResult: EclipseLocalProbeResult | undefined = undefined
  @State private genericProbe: OccultationGenericProbe | undefined = undefined
  @State private selectedPhaseId: string = 'greatest'
  @State private genericDetailExpanded: boolean = false
  @State private topPanelHeight: number = 0
  @State private mapLayerType: string = 'standard'
  @State private mapLayerMenuOpen: boolean = false
  @State private observerPlaceLabel: string = ''

  private localGlobeSupport: LocalGlobeMapSupport = new LocalGlobeMapSupport()
  private localGlobePending: boolean = false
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
  private lastGenericProbeKey: string = ''
  private genericOverlayRenderSeq: number = 0
  private mapClickArmedAt: number = 0

  private mapOptions: mapCommon.MapOptions = {
    position: { target: { latitude: 35.0, longitude: 105.0 }, zoom: 2.6 },
    mapType: mapCommon.MapType.STANDARD,
    sphereEnabled: true,
    dayNightMode: mapCommon.DayNightMode.AUTO,
    minZoom: FULLSCREEN_MAP_MIN_ZOOM,
    maxZoom: FULLSCREEN_MAP_MAX_ZOOM,
    scrollGesturesEnabled: true,
    zoomGesturesEnabled: true,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    zoomControlsEnabled: false,
    compassControlsEnabled: true,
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
      // 在线底图不可用时自动切换到本地地球贴图 3D 球体；已就绪后的瞬态瓦片告警忽略。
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
            if (this.localGlobe) {
              void this.localGlobeSupport.sync2DOverlay(controller, cam.zoom)
            }
          }
        }
      } catch (_e) {}
    })
    events.on('mapClick', (pos: mapCommon.LatLng) => {
      void this.handleMapClick('mapClick', pos)
    })
    events.on('mapLongClick', (pos: mapCommon.LatLng) => {
      void this.handleMapClick('mapLongClick', pos)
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
    }
  }

  aboutToAppear(): void {
    this.alive = true
    // 打开全屏地图的那次触摸可能穿透到刚创建的 MapComponent，短时间忽略
    // 首帧内的点击，避免把打开动作误当成地图选点（在天空区域会得到 0,0）。
    this.mapClickArmedAt = Date.now() + 500
    if (this.isDialogMode()) {
      // 与位置选点一致：小窗模式使用紧凑布局，不按整机屏幕宽度判断宽屏。
      this.isWideLayout = false
    } else {
      try {
        const disp = display.getDefaultDisplaySync()
        const vpW = this.getUIContext().px2vp(disp.width)
        this.isWideLayout = vpW >= 720
      } catch (_e) {
        this.isWideLayout = false
      }
    }
    if (this.onDescribePlace !== undefined &&
      Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      this.observerPlaceLabel = this.onDescribePlace(this.observerLat, this.observerLon).trim()
    }
    this.localGlobeSupport.configure('Earth')
    this.startPetalMap()
    if (this.genericOverlay !== undefined) {
      this.genericDetailExpanded = false
      this.probeGenericActivePlaceIfNeeded()
    }
  }

  aboutToDisappear(): void {
    this.alive = false
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.localGlobeSupport.remove2DOverlay()
    this.localGlobePending = false
    this.petalStarted = false
    this.controller = undefined
  }

  private isDialogMode(): boolean {
    const layout = this.mapDialog
    return layout.dialogMode === true && layout.panelWidth > 0 && layout.panelHeight > 0
  }

  private safeTop(): number {
    const inset = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    return mapChromeSafeInset(inset, this.isDialogMode())
  }

  private safeBottom(): number {
    const inset = this.getUIContext().px2vp(Math.max(0, this.screenSafeBottomPixels))
    return mapChromeSafeInset(inset, this.isDialogMode())
  }

  private topPanelModel(): MapTopPanelModel {
    if (this.genericOverlay !== undefined) {
      return genericMapTopPanelModel(this.genericOverlay.subtitle,
        occultationFormatDateTime(this.genericOverlay.selectedJd),
        this.genericFilters, this.genericFilter)
    }
    return eclipseMapTopPanelModel(this.mapData?.kind ?? 'solar', this.language)
  }

  private legendItems(): Array<MapLegendItem> {
    return this.topPanelModel().legend
  }

  private genericEventTimeText(): string {
    if (this.genericOverlay === undefined) return ''
    const text = occultationFormatDateTime(this.genericOverlay.selectedJd)
    return text === '--' ? '' : text
  }

  private applyMapPadding(): void {
    const controller = this.controller
    if (!controller) return
    const topInset = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    const bottomInset = this.getUIContext().px2vp(Math.max(0, this.screenSafeBottomPixels))
    const padding = mapChromePadding(topInset, bottomInset, this.isDialogMode(), this.isWideLayout,
      this.genericOverlay !== undefined, this.topPanelModel().kind,
      this.topPanelHeight > 0 ? this.topPanelHeight : undefined)
    const left = Math.round(this.getUIContext().vp2px(padding.left))
    const top = Math.round(this.getUIContext().vp2px(padding.top))
    const right = Math.round(this.getUIContext().vp2px(padding.right))
    const bottom = Math.round(this.getUIContext().vp2px(padding.bottom))
    try {
      controller.setPadding({ left: left, top: top, right: right, bottom: bottom })
    } catch (_e) {
      // Padding is best-effort; map controls still work.
    }
  }

  private mapSurfaceLabel(): string {
    if (this.petalFailed) return this.t('地图不可用', 'Map unavailable')
    if (this.localGlobe) return this.t('离线地球', 'Offline globe')
    return this.t('花瓣地图', 'Petal Maps')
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
    this.genericOverlayRenderSeq++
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
        zoom: clamp(generic.zoom, FULLSCREEN_MAP_MIN_ZOOM, FULLSCREEN_MAP_MAX_ZOOM)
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
    this.localGlobeSupport.remove2DOverlay()
    this.petalReady = false
    this.petalFailed = false
    this.localGlobePending = false
    this.controller = undefined
    if (!this.onlineMapAllowed && !this.localGlobeAllowed) {
      this.localGlobe = false
      this.petalStarted = false
      this.petalFailed = true
      return
    }
    const online = this.canUsePetalOnline()
    this.localGlobe = !online
    const initCam = this.computeInitialCamera()
    this.mapOptions.position = initCam
    this.mapOptions.mapType = online ? mapCommon.MapType.STANDARD : mapCommon.MapType.NONE
    this.currentTarget = initCam.target
    this.currentZoom = initCam.zoom
    this.mapOptions.dayNightMode = this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
    this.petalStarted = true
    this.timeoutId = setTimeout(() => {
      if (!this.alive || this.petalReady) return
      this.onPetalError()
    }, PETAL_TIMEOUT_MS)
  }

  private failMap(): void {
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.localGlobeSupport.remove2DOverlay()
    this.petalReady = false
    this.petalFailed = true
    this.petalStarted = false
    this.localGlobe = false
    this.localGlobePending = false
    this.controller = undefined
  }

  private retryMap(): void {
    this.clearPetalTimeout()
    this.clearPetalOverlays()
    this.localGlobeSupport.remove2DOverlay()
    this.petalReady = false
    this.petalFailed = false
    this.petalStarted = false
    this.localGlobe = false
    this.localGlobePending = false
    this.controller = undefined
    this.timeoutId = setTimeout(() => {
      if (this.alive) this.startPetalMap()
    }, 50)
  }

  private onPetalError(): void {
    if (!this.alive || this.localGlobePending) return
    if (this.localGlobe || !this.controller) {
      this.failMap()
      return
    }
    // 在线 Petal 底图失败（断网 / 无 AGC 配置 / 模拟器无在线服务）时，保留
    // Map Kit 相机与点击管线，改用本地地球贴图继续显示 3D 球体与掩凌带。
    void this.enableLocalGlobeFallback()
  }

  private async enableLocalGlobeFallback(): Promise<void> {
    const controller = this.controller
    if (!controller || !this.alive || this.localGlobePending || this.localGlobe || this.petalFailed) return
    this.localGlobePending = true
    this.clearPetalTimeout()
    const context = this.getUIContext().getHostContext()
    if (!context) {
      this.localGlobePending = false
      this.failMap()
      return
    }
    const error = await this.localGlobeSupport.enableOfflineGlobe(
      controller, context, $r('app.media.space_starfield'))
    if (!this.alive || this.controller !== controller) {
      this.localGlobePending = false
      return
    }
    this.localGlobePending = false
    if (error.length > 0) {
      this.failMap()
      return
    }
    this.localGlobe = true
    await this.finishPetalReady(controller)
  }

  private async finishPetalReady(controller: map.MapComponentController): Promise<void> {
    if (!this.alive || this.controller !== controller) return
    this.petalReady = true
    this.petalFailed = false
    try {
      controller.setDayNightMode(this.c.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO)
    } catch (_e) {}
    this.applyMapPadding()
    await this.renderPetalOverlays()
    if (this.genericOverlay !== undefined && this.genericOverlay.observerRadiusKm > 0) {
      await this.fitObserverRadius(controller)
    }
    if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
      await this.updateProbeMarker(this.probedLat, this.probedLon)
    }
  }

  private async toMapCoordinate(latitude: number, longitude: number): Promise<mapCommon.LatLng> {
    const point: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
    if (this.localGlobe) return point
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
    const controller = this.controller
    if (!controller) return
    if (this.localGlobe) {
      const context = this.getUIContext().getHostContext()
      if (!context) {
        this.failMap()
        return
      }
      const error = await this.localGlobeSupport.applySphereTexture(
        controller, context, $r('app.media.space_starfield'))
      if (!this.alive || this.controller !== controller) return
      if (error.length > 0) {
        this.failMap()
        return
      }
    }
    await this.finishPetalReady(controller)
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
    if (this.petalReady && this.controller !== undefined) {
      void this.renderPetalOverlays()
    }
    const selectedChanged = overlay.selectedEventId !== this.lastGenericSelectedId
    const radiusChanged = overlay.observerRadiusKm !== this.lastGenericRadiusKm
    if (selectedChanged) {
      this.lastGenericSelectedId = overlay.selectedEventId
      this.genericProbe = undefined
      this.genericDetailExpanded = false
      this.selectedPhaseId = 'greatest'
      this.probeGenericActivePlaceIfNeeded()
    }
    this.lastGenericRadiusKm = overlay.observerRadiusKm
    if (!selectedChanged && !(radiusChanged && overlay.observerRadiusKm > 0)) return
    if (!this.petalReady || this.controller === undefined) return
    if (overlay.observerRadiusKm > 0 && Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      void this.fitObserverRadius(this.controller)
    } else if (overlay.focus !== undefined) {
      this.movePetalCamera(overlay.focus.latitude, overlay.focus.longitude, overlay.zoom)
    }
  }

  private async renderGenericOverlayPetal(controller: map.MapComponentController): Promise<void> {
    const overlay = this.genericOverlay
    if (overlay === undefined || !this.alive) return
    const seq = this.genericOverlayRenderSeq
    const stale = (): boolean => !this.alive || this.controller !== controller || seq !== this.genericOverlayRenderSeq
    const polygons = overlay.polygons.slice()
    polygons.sort((left: OccultationOverlayPolygon, right: OccultationOverlayPolygon) =>
      left.zIndex - right.zIndex)
    for (let p = 0; p < polygons.length; p++) {
      const polygon = polygons[p]
      if (polygon.points.length < 3) continue
      if (stale()) return
      try {
        const poly = await controller.addPolygon({
          points: overlayPointsToLatLngs(polygon.points),
          fillColor: argbFromOverlayColor(polygon.fillColor),
          strokeColor: argbFromOverlayColor(polygon.strokeColor),
          strokeWidth: polygon.strokeWidth,
          geodesic: polygon.geodesic,
          clickable: false,
          zIndex: polygon.zIndex
        })
        if (stale()) {
          try { poly.remove() } catch (_e) {}
          return
        }
        this.polygons.push(poly)
      } catch (_err) {}
    }
    const allLines: Array<OccultationOverlayPolyline> = overlay.terminator.concat(overlay.polylines)
    allLines.sort((left: OccultationOverlayPolyline, right: OccultationOverlayPolyline) =>
      left.zIndex - right.zIndex)
    for (let i = 0; i < allLines.length; i++) {
      const line = allLines[i]
      if (line.points.length < 2) continue
      if (stale()) return
      const pts = overlayPointsToLatLngs(line.points)
      const runs = line.dashed ? dashedOverlayRuns(line.points, line.geodesic) : [pts]
      for (let r = 0; r < runs.length; r++) {
        if (runs[r].length < 2) continue
        if (stale()) return
        try {
          const core = await controller.addPolyline({
            points: runs[r],
            color: argbFromOverlayColor(line.color),
            width: line.width,
            geodesic: line.geodesic,
            clickable: false,
            zIndex: line.zIndex
          })
          if (stale()) {
            try { core.remove() } catch (_e) {}
            return
          }
          this.polylines.push(core)
        } catch (_err) {}
      }
    }
    for (let m = 0; m < overlay.markers.length; m++) {
      const marker = overlay.markers[m]
      if (stale()) return
      await this.addBestPointMarker(controller, marker.point.latitude, marker.point.longitude, marker.zIndex)
    }
    if (overlay.observerRadiusKm > 0 && Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      try {
        const center = await this.toMapCoordinate(this.observerLat, this.observerLon)
        if (stale()) return
        const radiusCircle = await controller.addCircle({
          center: center,
          radius: overlay.observerRadiusKm * 1000.0,
          fillColor: 0x24FF66CC,
          strokeColor: 0xF0FF8ADF,
          strokeWidth: 6,
          clickable: false,
          zIndex: 12
        })
        if (stale()) {
          try { radiusCircle.remove() } catch (_e) {}
          return
        }
        this.circles.push(radiusCircle)
      } catch (_err) {}
    }
    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      try {
        const pt = await this.toMapCoordinate(this.observerLat, this.observerLon)
        if (stale()) return
        const observerMarker = await controller.addMarker({
          position: pt,
          icon: $r('app.media.ic_map_pin_blue'),
          zIndex: 18,
          clickable: false
        })
        if (stale()) {
          try { observerMarker.remove() } catch (_e) {}
          return
        }
        this.observerMarkerRef = observerMarker
      } catch (_err) {}
    }
  }

  // 最佳观测点/食甚点：只保留中心固定尺寸圆形金色信标图标，不绘制外扩光环，避免遮挡底图与误解。
  // MapCircle 在花瓣 3D 球面模式下不显示，故用 MapMarker；图标可点击，点击等同点选该最佳观测点。
  // 中心沿用覆盖物 WGS84 坐标域，确保与带形/中心线相对位置一致。
  private async addBestPointMarker(controller: map.MapComponentController, lat: number, lon: number,
    zIndex: number = 16): Promise<void> {
    if (!this.alive || this.controller !== controller) return
    const center: mapCommon.LatLng = { latitude: clamp(lat, -85, 85), longitude: lon }
    try {
      const marker = await controller.addMarker({
        position: center,
        icon: $r('app.media.ic_best_point_gold'),
        anchorU: 0.5,
        anchorV: 0.5,
        zIndex: zIndex,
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
    this.currentZoom = clamp(zoom, FULLSCREEN_MAP_MIN_ZOOM, FULLSCREEN_MAP_MAX_ZOOM)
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
    const nextZoom = clamp(this.currentZoom + delta, FULLSCREEN_MAP_MIN_ZOOM, FULLSCREEN_MAP_MAX_ZOOM)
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
    if (this.petalReady) {
      this.stepPetalZoom(delta)
    }
  }

  private genericProbeKey(eventId: string, lat: number, lon: number): string {
    return eventId + '|' + lat.toFixed(4) + ',' + lon.toFixed(4)
  }

  // 静默探测当前活动地点（初始为当前观测点）：只更新“此地观测”数据，不自动展开详情面板。
  private probeGenericActivePlaceIfNeeded(force: boolean = false): void {
    const overlay = this.genericOverlay
    if (overlay === undefined || this.onProbeGeneric === undefined) return
    const lat = this.activeLat()
    const lon = this.activeLon()
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return
    const key = this.genericProbeKey(overlay.selectedEventId, lat, lon)
    if (!force && key === this.lastGenericProbeKey && (this.genericProbe !== undefined || this.probing)) return
    this.lastGenericProbeKey = key
    void this.probeLocation(lat, lon, false, 4.8, '', false)
  }

  private async clickToWgs84(position: mapCommon.LatLng): Promise<mapCommon.LatLng> {
    // 本地地球贴图是 WGS84，点击无需反算；在线花瓣地图在中国大陆返回 GCJ-02，
    // 与地点选点全屏地图共用同一套 rectifyCoordinate 反算与往返校验。
    if (this.localGlobe) return position
    let candidate: MapPoint = position
    try {
      candidate = inverseMapPoint(position, (point: MapPoint): MapPoint =>
        map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, point))
    } catch (_error) {
      candidate = position
    }
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) return position
      const points = await map.rectifyCoordinate(context, [{
        coordinateType: mapCommon.CoordinateType.WGS84,
        location: candidate
      }])
      if (points && points.length > 0 &&
        points[0].coordinateType === mapCommon.CoordinateType.GCJ02 &&
        Math.abs(points[0].location.latitude - position.latitude) < 0.00002 &&
        Math.abs(points[0].location.longitude - position.longitude) < 0.00002) {
        return candidate
      }
    } catch (_error) {
      // Fall through to the original map coordinate.
    }
    return position
  }

  private async handleMapClick(kind: string, position: mapCommon.LatLng): Promise<void> {
    if (!this.alive || Date.now() < this.mapClickArmedAt) return
    if (!position || !Number.isFinite(position.latitude) || !Number.isFinite(position.longitude)) return
    const wgs = await this.clickToWgs84(position)
    hilog.info(0x0000, 'StellariumArkUI',
      '[eclipse-map] %{public}s raw=%{public}s,%{public}s wgs=%{public}s,%{public}s',
      kind, position.latitude.toFixed(4), position.longitude.toFixed(4),
      wgs.latitude.toFixed(4), wgs.longitude.toFixed(4))
    if (!Number.isFinite(wgs.latitude) || !Number.isFinite(wgs.longitude)) return
    await this.probeLocation(wgs.latitude, wgs.longitude, false)
  }

  private async probeLocation(lat: number, lon: number, animateToSpot: boolean, targetZoom: number = 5.2,
    labelOverride: string = '', expandDetail: boolean = true): Promise<void> {
    const cleanLat = clamp(lat, -89.5, 89.5)
    let cleanLon = lon
    while (cleanLon > 180) cleanLon -= 360
    while (cleanLon < -180) cleanLon += 360

    const seq = ++this.probeSeq
    this.probedLat = cleanLat
    this.probedLon = cleanLon
    this.selectedPhaseId = 'greatest'
    this.mapLayerMenuOpen = false
    if (this.genericOverlay !== undefined) {
      this.lastGenericProbeKey = this.genericProbeKey(this.genericOverlay.selectedEventId, cleanLat, cleanLon)
      if (expandDetail) this.genericDetailExpanded = true
    }
    this.probing = true
    const described = labelOverride.length > 0
      ? labelOverride
      : (this.onDescribePlace !== undefined ? this.onDescribePlace(cleanLat, cleanLon).trim() : '')
    this.probedLabel = described.length > 0 ? described : formatCoordShort(cleanLat, cleanLon)

    if (this.petalReady) {
      if (animateToSpot) {
        const pt = await this.toMapCoordinate(cleanLat, cleanLon)
        if (!this.alive || seq !== this.probeSeq) return
        this.movePetalCamera(pt.latitude, pt.longitude, targetZoom)
      }
      void this.updateProbeMarker(cleanLat, cleanLon)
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
          this.selectedPhaseId = 'interiorEgress'
        } else if (res.visC2 === true && typeof res.c2At === 'number' && res.c2At > 0) {
          this.selectedPhaseId = 'interiorIngress'
        } else if (res.visEnd === true && typeof res.c4At === 'number' && res.c4At > 0) {
          this.selectedPhaseId = 'exteriorEgress'
        } else if (res.visStart === true && typeof res.c1At === 'number' && res.c1At > 0) {
          this.selectedPhaseId = 'exteriorIngress'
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
    if (this.petalReady && this.controller !== undefined) {
      await this.fitObserverRadius(this.controller)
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

  private probeEventKind(): string {
    const res = this.probeResult
    return res !== undefined && res.kind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse'
  }

  private probeEventSubtype(): string {
    const res = this.probeResult
    if (res === undefined) return ''
    return res.type
  }

  private probeContacts(): Array<OccultationContact> {
    const res = this.probeResult
    if (res === undefined || !res.visible) return []
    const toJd = (ms: number | undefined): number =>
      ms !== undefined && Number.isFinite(ms) && ms > 0 ? ms / 86400000 + 2440587.5 : 0
    const items: Array<OccultationContact> = []
    const push = (role: OccultationContactRole, ms: number | undefined): void => {
      const jd = toJd(ms)
      if (jd > 0) items.push({ role: role, jd: jd })
    }
    if (res.kind === 'solar') {
      push('exteriorIngress', res.c1At)
      if (res.type === 'total' || res.type === 'annular') {
        push('interiorIngress', res.c2At)
        push('interiorEgress', res.c3At)
      }
      push('greatest', res.maxAt)
      push('exteriorEgress', res.c4At)
    } else {
      push('exteriorIngress', res.c1At)
      push('interiorIngress', res.c2At)
      push('greatest', res.maxAt)
      push('interiorEgress', res.c3At)
      push('exteriorEgress', res.c4At)
    }
    return occultationContactsSorted(items)
  }

  private selectedPhaseRole(): OccultationContactRole {
    return this.selectedPhaseId as OccultationContactRole
  }

  private selectedPhaseContact(): OccultationContact | undefined {
    const role = this.selectedPhaseRole()
    const contacts = this.probeContacts()
    for (let i = 0; i < contacts.length; i++) {
      if (contacts[i].role === role) return contacts[i]
    }
    return undefined
  }

  private selectedPhaseLabel(): string {
    const contact = this.selectedPhaseContact()
    const role: OccultationContactRole = contact !== undefined ? contact.role : 'greatest'
    return occultationContactLabel(role, this.probeEventKind(), this.probeEventSubtype(), this.language)
  }

  private selectedPhaseAtMs(): number {
    const res = this.probeResult
    if (res === undefined) return 0
    const contact = this.selectedPhaseContact()
    if (contact !== undefined) return Math.round((contact.jd - 2440587.5) * 86400000)
    return res.maxAt
  }

  private selectedSimulateJD(): number {
    const res = this.probeResult
    if (res === undefined) return this.event?.jd ?? 0
    const contact = this.selectedPhaseContact()
    if (contact !== undefined && contact.role !== 'greatest') return contact.jd
    return res.maxJD
  }

  // 通用掩凌地图（掩星/卫星/行星凌日）统一接触时刻：本地重算完成后优先使用
  // 本地接触（含不可见标记），否则临时回退事件自带接触时刻。
  private genericDisplayContacts(): Array<OccultationContact> {
    const probe = this.genericProbe
    if (!this.probing && probe !== undefined) {
      return probe.contacts !== undefined ? probe.contacts : []
    }
    const overlay = this.genericOverlay
    return overlay !== undefined && overlay.selectedContacts !== undefined ? overlay.selectedContacts : []
  }

  private genericContactEventKind(): string {
    const probe = this.genericProbe
    const overlay = this.genericOverlay
    if (!this.probing && probe !== undefined && probe.eventKind !== undefined && probe.eventKind.length > 0) {
      return probe.eventKind
    }
    if (overlay !== undefined) return overlay.selectedEventKind
    return probe !== undefined && probe.eventKind !== undefined ? probe.eventKind : ''
  }

  private genericContactEventSubtype(): string {
    const probe = this.genericProbe
    const overlay = this.genericOverlay
    if (!this.probing && probe !== undefined && probe.eventSubtype !== undefined && probe.eventSubtype.length > 0) {
      return probe.eventSubtype
    }
    if (overlay !== undefined) return overlay.selectedEventSubtype
    return probe !== undefined && probe.eventSubtype !== undefined ? probe.eventSubtype : ''
  }

  private selectedGenericContact(): OccultationContact | undefined {
    const contacts = this.genericDisplayContacts()
    if (contacts.length === 0) return undefined
    let fallback: OccultationContact | undefined = undefined
    for (let i = 0; i < contacts.length; i++) {
      const contact = contacts[i]
      if (contact.role === this.selectedPhaseId) return contact
      if (fallback === undefined && contact.role === 'greatest') fallback = contact
    }
    return fallback !== undefined ? fallback : contacts[0]
  }

  private selectedGenericRole(): string {
    const contact = this.selectedGenericContact()
    return contact !== undefined ? contact.role : this.selectedPhaseId
  }

  private selectedGenericLabel(): string {
    const contact = this.selectedGenericContact()
    if (contact === undefined) return ''
    return occultationContactLabel(contact.role, this.genericContactEventKind(),
      this.genericContactEventSubtype(), this.language)
  }

  private selectedGenericSummary(): string {
    const contact = this.selectedGenericContact()
    if (contact === undefined) return ''
    const invisible = contact.visible === false ? this.t(' · 不可见', ' · not visible') : ''
    return this.selectedGenericLabel() + invisible + ' ' + occultationFormatClock(contact.jd)
  }

  private genericSimulateLabel(): string {
    const label = this.selectedGenericLabel()
    if (label.length === 0) return this.t('模拟此地观测 ↗', 'Simulate here ↗')
    return this.t(`模拟此地${label} ↗`, `Simulate ${label} Here ↗`)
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
      const contact = this.selectedGenericContact()
      const targetJd = contact !== undefined ? contact.jd : 0
      this.onSimulateGenericAtLocation(lat, lon, this.activePlaceLabel(), targetJd)
      return
    }
    const res = this.probeResult
    if (res === undefined || !res.visible || !Number.isFinite(this.probedLat) || !Number.isFinite(this.probedLon)) return
    const targetJd = this.selectedSimulateJD()
    if (!Number.isFinite(targetJd) || targetJd <= 0) return
    const event = occultationEventFromCalendarMap(this.event, this.mapData, this.language)
    if (event === undefined) return
    if (this.onSimulateEclipseAtLocation !== undefined) {
      this.onSimulateEclipseAtLocation(event, this.probedLat, this.probedLon, this.probedLabel, targetJd)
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
    if (layer === 'dayNight') return this.t('可见区/昼夜线', 'Visibility / day-night')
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
    return !this.localGlobe && this.petalReady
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
          Text(this.genericEventTimeText().length > 0 ? this.genericEventTimeText() : this.genericOverlay.subtitle)
            .fontSize(14.5).fontWeight(FontWeight.Medium).fontColor(this.c.text)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.genericEventTimeText().length > 0) {
            Text(this.genericOverlay.subtitle)
              .fontSize(11).fontColor(this.c.sub).maxLines(1)
          }
          Row({ space: 4 }) {
            Row() {
              Image($r('app.media.ic_back')).width(16).height(16)
                .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
            }
              .width(32).height(32).justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
              .backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { if (this.onSelectGenericEvent !== undefined) this.onSelectGenericEvent(-1) })
            Row() {
              Image($r('app.media.ic_back')).width(16).height(16)
                .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
                .rotate({ angle: 180 })
            }
              .width(32).height(32).justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
              .backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { if (this.onSelectGenericEvent !== undefined) this.onSelectGenericEvent(1) })
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(5), cross: LengthMetrics.vp(5) } }) {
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
        }.width('100%')
      }
        .width('100%')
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
          Text(this.t('离线地球底图无需切换', 'Offline globe uses the local Earth texture'))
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
        MapToolIconButton({
          icon: $r('app.media.ic_recenter'),
          iconSize: 18,
          buttonId: 'occultation-map-reset-observer-btn',
          a11yLabel: this.t('定位当前地点', 'Locate current site'),
          onTap: () => { void this.recenterToObserver() }
        })
      }
        .id('occultation-map-reset-observer')
      Row() {
        MapToolIconButton({
          icon: $r('app.media.ic_layers'),
          iconSize: 18,
          active: this.mapLayerMenuOpen,
          buttonId: 'occultation-map-layers-btn',
          a11yLabel: this.t('图层', 'Layers'),
          onTap: () => { this.mapLayerMenuOpen = !this.mapLayerMenuOpen }
        })
      }
        .id('occultation-map-layers')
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
          .onClick(() => {
            const next = !this.genericDetailExpanded
            this.genericDetailExpanded = next
            if (next && this.genericProbe === undefined && !this.probing) {
              this.probeGenericActivePlaceIfNeeded(true)
            }
          })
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
              if (this.genericDisplayContacts().length > 0) {
                Row() {
                  Text(this.t('接触时刻（设备时区）', 'Contacts (device time)'))
                    .fontSize(10).fontColor(this.c.sub)
                  Blank()
                  Text(this.selectedGenericSummary())
                    .fontSize(10).fontColor(this.c.sub)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }.width('100%').alignItems(VerticalAlign.Center)
              }
              OccultationContactStrip({
                contacts: this.genericDisplayContacts(),
                eventKind: this.genericContactEventKind(),
                eventSubtype: this.genericContactEventSubtype(),
                language: this.language,
                selectedRole: this.selectedGenericRole(),
                selectable: true,
                referenceJd: this.genericOverlay.selectedJd,
                dense: true,
                onSelect: (role: string) => { this.selectedPhaseId = role }
              })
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
          Button(this.genericSimulateLabel(), { type: ButtonType.Capsule })
            .id('occultation-map-simulate-here')
            .layoutWeight(1).height(38).fontSize(12).fontWeight(FontWeight.Medium)
            .fontColor(this.c.onAccent)
            .backgroundColor(this.c.accent)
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
        .borderRadius(UI_RADIUS_PANEL)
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
            .padding({ left: 18, bottom: this.safeBottom() + 12 })
            .hitTestBehavior(HitTestMode.Transparent)
          Blank().hitTestBehavior(HitTestMode.None)
          Column({ space: 8 }) {
            this.genericMapSideTools()
          }
            .padding({ right: 18, bottom: this.safeBottom() + 12 })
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
          .padding({ left: 12, right: 12, bottom: this.safeBottom() + 8 })
          .alignItems(HorizontalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
      }
    }
  }

  @Builder
  legendContent() {
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(12), cross: LengthMetrics.vp(6) } }) {
      ForEach(this.legendItems(), (item: MapLegendItem) => {
        Row({ space: 4 }) {
          if (item.shape === 'bar') {
            Row().width(11).height(4).borderRadius(2).backgroundColor(item.color)
          } else if (item.shape === 'dot') {
            Row().width(8).height(8).borderRadius(4).backgroundColor(item.color)
              .border({
                width: item.borderColor.length > 0 ? 1.2 : 0,
                color: item.borderColor.length > 0 ? item.borderColor : Color.Transparent
              })
          } else {
            Row().width(9).height(9).borderRadius(2).backgroundColor(item.color)
              .border({
                width: item.borderColor.length > 0 ? 0.8 : 0,
                color: item.borderColor.length > 0 ? item.borderColor : Color.Transparent
              })
          }
          Text(item.label).fontSize(11).fontColor(this.c.text)
        }
      }, (item: MapLegendItem) => item.key)
    }.width('100%')
  }

  // 顶部唯一玻璃卡：返回/标题/副标题 +（图例 或 事件切换/筛选）全部位于同一 panelGlassStrong 内。
  @Builder
  topGlassPanel() {
    Column({ space: 8 }) {
      MapHeaderRow({
        title: this.headerTitleText(),
        subtitle: this.mapSurfaceLabel(),
        onBack: () => { this.onClose() }
      })
      if (this.genericOverlay !== undefined) {
        this.genericControlsBar()
      } else {
        this.legendContent()
      }
    }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(28)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
      .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const height = Number(newArea.height)
        if (Number.isFinite(height) && height > 0 && Math.abs(height - this.topPanelHeight) > 0.5) {
          this.topPanelHeight = height
          this.applyMapPadding()
        }
      })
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

      if (this.petalReady) {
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
  eclipseSideTools() {
    Column({ space: 8 }) {
      if (this.hasGreatestPoint()) {
        MapToolIconButton({
          icon: $r('app.media.ic_best_point_gold'),
          iconSize: 20,
          buttonId: 'eclipse-map-best-point',
          a11yLabel: this.mapData?.kind === 'lunar'
            ? this.t('月下中心', 'Sub-lunar center') : this.t('最佳观测点', 'Greatest eclipse'),
          onTap: () => { void this.flyToGreatest() }
        })
      }
      MapToolIconButton({
        icon: $r('app.media.ic_recenter'),
        iconSize: 18,
        buttonId: 'eclipse-map-my-location',
        a11yLabel: this.t('我的位置', 'My location'),
        onTap: () => { void this.recenterToObserver() }
      })
      if (this.petalReady) {
        Row() {
          Row() {
            Text('−').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          }
            .width(36).height(34).justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.stepPetalZoom(-1.1) })
          Row().width(0.6).height(16).backgroundColor(this.c.border)
          Row() {
            Text('+').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          }
            .width(36).height(34).justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.stepPetalZoom(1.1) })
        }
          .backgroundColor(this.c.panelGlassStrong)
          .backdropBlur(22)
          .border({ width: 0.5, color: this.c.border })
          .borderRadius(UI_RADIUS_PILL)
          .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
      }
    }.alignItems(HorizontalAlign.End)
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
          .padding(0)
          .fontSize(12)
          .fontColor(this.c.sub)
          .backgroundColor(this.c.soft)
          .accessibilityText(this.t('清除选点', 'Clear selected point'))
          .onClick(() => {
            this.probedLat = NaN
            this.probedLon = NaN
            this.probeResult = undefined
            this.genericProbe = undefined
            if (this.probeMarkerRef !== undefined) {
              try { this.probeMarkerRef.remove() } catch (_e) {}
              this.probeMarkerRef = undefined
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

          OccultationContactStrip({
            contacts: this.probeContacts(),
            eventKind: this.probeEventKind(),
            eventSubtype: this.probeEventSubtype(),
            language: this.language,
            selectedRole: this.selectedPhaseId,
            selectable: true,
            referenceJd: this.probeResult.maxJD,
            dense: true,
            onSelect: (role: string) => { this.selectedPhaseId = role }
          })
        }

        if ((this.probeResult.visible && this.onSimulateEclipseAtLocation !== undefined) ||
          this.onOpenExternalMap !== undefined) {
          Row({ space: 8 }) {
            if (this.probeResult.visible && this.onSimulateEclipseAtLocation !== undefined) {
              Button(this.t(`模拟此地${this.selectedPhaseLabel()} ↗`, `Simulate ${this.selectedPhaseLabel()} Here ↗`),
                { type: ButtonType.Capsule })
                .id('eclipse-map-simulate-here')
                .layoutWeight(1)
                .height(38)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c.onAccent)
                .backgroundColor(this.c.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.triggerSimulateHere() })
            }
            if (this.onOpenExternalMap !== undefined) {
              Button(this.t('地图与导航', 'Maps & navigation'), { type: ButtonType.Capsule })
                .id('eclipse-map-external-nav')
                .layoutWeight(1)
                .height(38)
                .fontSize(12.5)
                .fontColor(this.c.text)
                .backgroundColor(this.c.soft)
                .border({ width: 0.5, color: this.c.border })
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.triggerExternalMap() })
            }
          }.width('100%')
        }
      }
    }
      .width(this.isWideLayout ? 364 : '100%')
      .constraintSize({ maxWidth: 400 })
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(28)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
      .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
  }

  @Builder
  emptyGuideCard() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.genericOverlay !== undefined
          ? this.t('轻点地球任意位置，重算该点本地掩凌情况', 'Tap anywhere on the globe to recompute local circumstances')
          : this.t('轻点地球任意位置，查询当地食况并模拟观看', 'Tap anywhere on the globe to inspect & simulate'))
          .fontSize(12)
          .fontColor(this.c.text)
          .layoutWeight(1)
      }.width('100%')
      if (this.onOpenExternalMap !== undefined) {
        Button(this.t('地图与导航', 'Maps & navigation'), { type: ButtonType.Capsule })
          .id('eclipse-map-external-nav-empty')
          .width('100%')
          .height(36)
          .fontSize(12.5)
          .fontColor(this.c.text)
          .backgroundColor(this.c.soft)
          .border({ width: 0.5, color: this.c.border })
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.triggerExternalMap() })
      }
    }
      .width(this.isWideLayout ? 320 : '100%')
      .constraintSize({ maxWidth: 400 })
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor(this.overlayBg())
      .backdropBlur(20)
      .border({ width: 0.7, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
  }

  @Builder
  mapContent() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.petalStarted && !this.petalFailed) {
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
            Text(this.localGlobe
              ? this.t('正在加载离线地球底图…', 'Loading offline Earth globe…')
              : this.t('正在加载花瓣地图 3D 地球底图…', 'Loading Petal Maps 3D Globe…'))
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
      } else if (this.petalFailed) {
        Column() {
          Blank()
          Column({ space: 10 }) {
            Text(this.t('地图暂不可用', 'Map unavailable')).fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.c.text).textAlign(TextAlign.Center).width('100%')
            Text(this.t('请检查网络、地图服务与隐私设置后重试。', 'Check network, map service and privacy settings, then retry.'))
              .fontSize(11).fontColor(this.c.sub).textAlign(TextAlign.Center).width('100%')
            Button(this.t('重试', 'Retry')).fontSize(12).margin({ top: 4 })
              .onClick(() => { this.retryMap() })
          }
            .width('100%')
            .padding(16)
            .backgroundColor(this.overlayBgStrong())
            .border({ width: 0.6, color: this.c.border })
            .borderRadius(UI_RADIUS_CARD)
          Blank()
        }
          .width('100%')
          .height('100%')
          .padding({ left: 24, right: 24, top: 96, bottom: 80 })
      }

      // 夜间遮罩：覆盖在底图之上、控件之下，保护暗适应（与地点选点地图一致）。
      if (this.c.isNight) {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor(this.c.mapNightTint)
          .hitTestBehavior(HitTestMode.None)
      }

      // 顶部悬浮栏：与地图选点界面共用 MapHeaderRow 大底框；图例/事件切换/筛选均在同一玻璃卡内部。
      Column() {
        this.topGlassPanel()
      }
        .width('100%')
        .padding({ left: 18, right: 18, top: this.safeTop() })

      if (this.genericOverlay !== undefined) {
        this.genericBottomOverlay()
      } else if (this.isWideLayout) {
        // 宽屏左下角：食况模拟卡（或轻提示卡）；右下角：最佳点/我的位置/缩放图标列
        Column() {
          if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
            this.probeInspectorCard()
          } else {
            this.emptyGuideCard()
          }
        }
          .position({ x: 18, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
          .padding({ bottom: this.safeBottom() + 12 })

        Column() {
          this.eclipseSideTools()
        }
          .alignItems(HorizontalAlign.End)
          .position({ x: '100%', y: '100%' })
          .markAnchor({ x: '100%', y: '100%' })
          .padding({ right: 18, bottom: this.safeBottom() + 12 })
      } else {
        // 竖屏手机：右侧图标列 + 底部全宽卡片，保留系统手势区安全边距
        Column({ space: 8 }) {
          Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
          Row() {
            Blank()
            Column({ space: 8 }) {
              this.eclipseSideTools()
            }
          }
            .width('100%')
            .hitTestBehavior(HitTestMode.Transparent)
          Column() {
            if (Number.isFinite(this.probedLat) && Number.isFinite(this.probedLon)) {
              this.probeInspectorCard()
            } else {
              this.emptyGuideCard()
            }
          }.width('100%').alignItems(HorizontalAlign.Center)
        }
          .width('100%')
          .height('100%')
          .padding({ left: 12, right: 12, bottom: this.safeBottom() + 8 })
          .alignItems(HorizontalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
      }
    }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageBg())
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.isDialogMode()) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.mapContent()
        }
        .width(this.mapDialog.panelWidth)
        .height(this.mapDialog.panelHeight)
        .position({ x: this.mapDialog.panelLeft, y: this.mapDialog.panelTop })
        .borderRadius(24)
        .clip(true)
        .shadow({ radius: 28, color: 'rgba(0, 0, 0, 0.42)', offsetX: 0, offsetY: 10 })
        .id('event-map-dialog-window')
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          if (this.isWideLayout) this.isWideLayout = false
          this.applyMapPadding()
        })
      } else {
        this.mapContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isDialogMode() ? Color.Transparent : this.pageBg())
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      if (this.isDialogMode()) return
      const width = Number(newArea.width)
      if (!Number.isFinite(width) || width <= 0) return
      const wide = width >= 720
      if (wide !== this.isWideLayout) {
        this.isWideLayout = wide
        this.applyMapPadding()
      }
    })
  }
}
