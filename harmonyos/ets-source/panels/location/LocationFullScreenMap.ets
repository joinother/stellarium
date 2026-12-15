import { Theme } from '@kit.ArkUI'
import { abilityAccessCtrl, bundleManager } from '@kit.AbilityKit'
import { geoLocationManager } from '@kit.LocationKit'
import { map, mapCommon, MapComponent, site } from '@kit.MapKit'
import { image } from '@kit.ImageKit'
import { connection } from '@kit.NetworkKit'
import { AsyncCallback, BusinessError } from '@ohos.base'
import hilog from '@ohos.hilog'
import { I18n } from '../../pages/I18n'
import { LocationStore, OfflinePlaceAltitude } from '../../state/LocationStore'
import { HierCity, LocSearchItem } from '../../pages/StellariumTypes'
import { LocationPort } from '../../bridge/LocationPort'
import { inverseMapPoint, MapPoint } from '../../pages/MapCoordinate'
import { LOCATION_ZH_NAMES } from '../../common/location/names_zh'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { METERED_MAP_APIS_ENABLED } from '../../common/config/OhosFeatureFlags'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { UI_RADIUS_CONTROL, UI_RADIUS_PANEL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { HostViirsBortlePort } from '../../bridge/ohos/ViirsBortlePort'
import { HostNightWindowWeatherPort, NwGridFetchOutcome } from '../../bridge/ohos/NightWindowWeatherPort'

// 外星观测点标签：白字黑描边，任何底色上都可读。
const PLACE_LABEL_COLOR: number = 0xFFFFFFFF
const PLACE_LABEL_STROKE_COLOR: number = 0xFF000000
const PLACE_LABEL_FONT_SIZE: number = 12
// 标签底边到标记圆点的距离，以及估算标签占用矩形的留白。
const PLACE_LABEL_ICON_GAP_PX: number = 14
const PLACE_LABEL_PADDING_PX: number = 8
// 3D 球面上超过这个角距的地点位于球体背面，不显示标签。
const PLACE_GLOBE_VISIBLE_ANGLE_DEG: number = 84
// 点按圆点附近也算选中该地点。图标本身只有几十像素，44 vp 更接近可点范围。
const PLACE_TAP_RADIUS_VP: number = 44

interface PlaceLabelRect {
  left: number
  top: number
  right: number
  bottom: number
}

interface MapApiSearchResult {
  name: string
  address: string
  cityName: string
  latitude: number
  longitude: number
  mapLatitude: number
  mapLongitude: number
  source: string
}

function surfaceTexturePath(planet: string, mapTexture: string): string {
  // Earth's offline globe uses the colour surface map, not the flat political
  // world map. Non-Earth bodies use their tex_map PNG; obs_*.jpg are observer
  // diagrams (planet plus moon orbits), not equirectangular surface maps.
  if (planet === 'Earth') return 'stellarium/textures/earth_cmap.png'
  if (planet === 'Moon') return 'stellarium/textures/moon_4k.jpg'
  if (/^[a-zA-Z0-9_.-]+\.(png|jpg|jpeg)$/i.test(mapTexture)) {
    return 'stellarium/textures/' + mapTexture
  }
  return ''
}

// The 3D globe consumes an equirectangular texture; a 2D ImageOverlay is
// stretched in Web Mercator. Use a pre-warped square texture for the 2D phase
// so features stay aligned when Map Kit switches to 2D at zoom >= 4.
function mercatorMapPath(planet: string, mapTexture: string): string {
  if (planet === 'Earth') return 'stellarium/textures/earth_cmap_mercator.jpg'
  if (planet === 'Moon') return 'stellarium/textures/moon_4k_mercator.jpg'
  if (/^[a-zA-Z0-9_.-]+\.(png|jpg|jpeg)$/i.test(mapTexture)) {
    const base = mapTexture.replace(/\.(png|jpg|jpeg)$/i, '')
    return 'stellarium/textures/' + base + '_mercator.jpg'
  }
  return ''
}

// Bodies with a reliable global surface map. Minor bodies such as Eris have a
// texture that is not suitable for a detailed 2D picker; keep them on the 3D
// globe only instead of letting Map Kit switch to a distorted 2D overlay.
function supports2DMap(planet: string): boolean {
  return ['Earth', 'Moon', 'Mars', 'Venus', 'Mercury',
    'Jupiter', 'Saturn', 'Uranus', 'Neptune'].includes(planet)
}

// Full-screen location picker built directly on Map Kit. There is no raster
// fallback: when Map Kit cannot provide a usable surface (missing planet
// texture, an HMS Map service without setSphereMapEnabled, privacy or
// foreground gate), the picker shows a retryable error instead of silently
// switching to a flat image.
//
// The layout is map-first: the Map Kit globe stays full-bleed and the search /
// action UI is overlaid. Phones use a floating search bar and a bottom action
// card; tablets use a left side panel and pad the map camera away from it.
@Component
export struct LocationFullScreenMap {
  @ObjectLink locationStore: LocationStore
  @Prop observerPlanet: string = 'Earth'
  @Prop latitude: number = 0
  @Prop longitude: number = 0
  @Prop mapTexture: string = ''
  @Prop mapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop expandedLayout: boolean = false
  // 平板/折叠屏双边布局：以面板尺寸的浮动弹窗显示，右侧星空保持可见，
  // 选定地点后不自动关闭，便于即时预览星图变化。
  @Prop dialogMode: boolean = false
  @Prop skyWidth: number = 0
  @Prop skyHeight: number = 0
  @Prop altitude: number = 0
  @Prop altitudeSource: string = ''
  @Prop @Watch('onAppliedLocationNameChanged') locationName: string = ''
  locationPort?: LocationPort
  viirsBortlePort?: HostViirsBortlePort
  nightWindowWeatherPort?: HostNightWindowWeatherPort
  // 外星观测点：Moon 任务地点、Mars/Venus/Titan/Bennu 着陆点等离线地点。
  // 用普通字段而非 @Prop：全屏地图按星球挂载/卸载，切星球时组件会重建，
  // 避免每次宿主 build 深拷贝整份地点数组。
  namedPlaces: HierCity[] = []
  placeLabel: (name: string) => string = (name: string) => name
  @StorageLink('stellariumScreenSafeTopPixels') private screenSafeTopPixels: number = 0
  @StorageLink('stellariumScreenSafeBottomPixels') private screenSafeBottomPixels: number = 0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  // Updated from onWillApplyTheme so the map style follows the same palette as
  // the surrounding chrome, including a cold start in night mode.
  private themeNight: boolean = false
  @State private mapStarted: boolean = false
  @State private mapReady: boolean = false
  @State private mapFailed: boolean = false
  @State private mapErrorText: string = ''
  // 弹窗模式下实际画布尺寸（vp），用于地名标签投影与省略边界判断。
  @State private measuredWidth: number = 0
  @State private measuredHeight: number = 0
  @State private loading: boolean = false
  @State private localGlobe: boolean = false
  private localGlobePending: boolean = false
  @State private draftLat: number = 0
  @State private draftLon: number = 0
  @State private hasDraft: boolean = true
  @State private selectedName: string = ''
  @State private selectedAltitude: number = 0
  @State private selectedAltitudeSource: string = 'none'
  @State private altitudeResolving: boolean = false
  @State private gpsBusy: boolean = false
  @State private gpsMessage: string = ''
  @State private layerMenuOpen: boolean = false
  @State private mapLayerType: string = 'standard'
  // 地球模式观星指数热力图（与「今夜星」同源：VIIRS 离线光害 × 实时 4×4 云量/天气网格）。
  @State private stargazingHeatmapOn: boolean = true
  @State private heatmapBusy: boolean = false
  @State private heatmapModeLabel: string = ''
  @State private searchQuery: string = ''
  // 经纬度直接定位（WGS84）：支持十进制度与度分秒两种输入。
  @State private coordOpen: boolean = false
  @State private coordMode: string = 'decimal'
  @State private coordLatText: string = ''
  @State private coordLonText: string = ''
  @State private coordLatDeg: string = ''
  @State private coordLatMin: string = ''
  @State private coordLatSec: string = ''
  @State private coordLonDeg: string = ''
  @State private coordLonMin: string = ''
  @State private coordLonSec: string = ''
  @State private coordLatSouth: boolean = false
  @State private coordLonWest: boolean = false
  @State private coordError: string = ''
  @State private petalResults: Array<MapApiSearchResult> = []
  @State private petalState: string = 'idle'
  @State private resultsOpen: boolean = false
  @State private mapLat: number = 0
  @State private mapLon: number = 0
  private globeTexturePath: string = ''
  private initialZoomValue: number = 4
  private selectedPointSource: string = 'map'
  private recenterZoomed: boolean = false
  private nameRequestId: number = 0
  private gpsHasFix: boolean = false
  private gpsLat: number = 0
  private gpsLon: number = 0
  private gpsAlt: number = 0
  private searchRequestId: number = 0
  private searchTimer: number = -1
  private lastMapPadding: string = ''
  private controller?: map.MapComponentController
  private marker?: map.Marker
  private gpsHitMarker?: map.Marker
  private placeMarkers: Array<map.Marker> = []
  private placeMarkerIds: Array<string> = []
  private placeMarkerPlaces: Array<HierCity> = []
  private placeMarkerLabels: Array<string> = []
  // 当前选中的地点标签始终优先显示，其余按地点库顺序贪心避让。
  private selectedPlaceIndex: number = -1
  // onMapLoad 与 local-globe fallback 都可能触发标记同步；用序号取消旧的一轮。
  private placeMarkerSyncId: number = 0
  private planetSurfaceOverlay?: map.ImageOverlay
  private heatmapOverlays: Array<map.ImageOverlay> = []
  private heatmapPixelMaps: Array<image.PixelMap> = []
  private heatmapSeq: number = 0
  private heatmapFetchTimer: number = -1
  private heatmapWorldActive: boolean = false
  private heatmapSwLat: number = 0
  private heatmapNeLat: number = 0
  private heatmapSwLon: number = 0
  private heatmapNeLon: number = 0
  private cachedGrid: NwGridFetchOutcome | null = null
  private cachedGridAt: number = 0
  private lastAvgDark: number = 82
  private timeoutId: number = -1
  private options: mapCommon.MapOptions = {
    position: { target: { latitude: 0, longitude: 0 }, zoom: 2 },
    mapType: mapCommon.MapType.STANDARD,
    sphereEnabled: true,
    minZoom: 2,
    maxZoom: 20,
    rotateGesturesEnabled: true,
    tiltGesturesEnabled: true,
    myLocationControlsEnabled: false,
    zoomControlsEnabled: false
  }
  private callback: AsyncCallback<map.MapComponentController> = (error: BusinessError,
    controller: map.MapComponentController): void => {
    if (error) {
      this.fallback(I18n.t('map_unavailable_hint'))
      return
    }
    this.controller = controller
    const events = controller.getEventManager()
    events.on('mapLoad', () => { this.onMapLoad() })
    events.on('error', (error: BusinessError) => { this.onMapError(error) })
    events.on('cameraIdle', () => {
      this.syncPlanet2DOverlay()
      this.refreshPlaceLabelVisibility()
      void this.refreshStargazingHeatmap(false)
    })
    events.on('mapClick', (position: mapCommon.LatLng) => { this.handleMapClick(position) })
    events.on('myLocationClick', (position: mapCommon.LatLng) => { this.onGpsDotClick(position) })
    events.on('markerClick', (marker: map.Marker) => { this.onMapMarkerClick(marker) })
  }
  onPick: (latitude: number, longitude: number, altitude: number, name: string, source: string,
    refineName: boolean) => void = () => {}
  // Post-commit name refinement (smallest admin division); the host updates
  // the already-applied label/persistence without sending another observer move.
  onPickRefined: (latitude: number, longitude: number, name: string, source: string) => void =
    (latitude: number, longitude: number, name: string, source: string) => {}
  // 星象仪 → 地图：把选中的地球坐标交给仿系统大弹窗（规划路线 / 查看地点）。
  onShare: (latitude: number, longitude: number, name: string) => void =
    (latitude: number, longitude: number, name: string) => {}
  onClose: () => void = () => {}
  planetLabel: (en: string) => string = (en: string) => en
  contextOf: (item: LocSearchItem) => string = () => ''

  onWillApplyTheme(theme: Theme): void {
    const next = slotsFromTheme(theme)
    const nightChanged = next.isNight !== this.c.isNight
    this.c = next
    this.themeNight = next.isNight
    // App day mode follows the system dark mode through DayNightMode.AUTO;
    // the app's red night mode forces NIGHT and adds the red wash.
    if (nightChanged) this.applyMapNightMode()
  }

  private effectiveDayNightMode(): mapCommon.DayNightMode {
    return this.themeNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
  }

  private applyMapNightMode(): void {
    const mode = this.effectiveDayNightMode()
    this.options.dayNightMode = mode
    const controller = this.controller
    if (!controller) return
    try {
      // Older HMS map services in emulator images may not expose the setter.
      if (typeof controller.setDayNightMode !== 'function') return
      controller.setDayNightMode(mode)
    } catch (_error) {
      // Keep the current style; the red night wash still protects dark vision.
    }
  }

  aboutToAppear(): void {
    this.draftLat = this.latitude
    this.draftLon = this.longitude
    this.mapLat = this.latitude
    this.mapLon = this.longitude
    this.hasDraft = true
    this.selectedName = this.locationName
    // GPS altitude is Earth-only. On other bodies the picker starts at 0 and
    // only an offline place selected from search may supply another value.
    this.selectedAltitude = this.observerPlanet === 'Earth' ? this.altitude : 0
    this.selectedAltitudeSource = this.observerPlanet === 'Earth'
      ? (this.altitudeSource === 'gps' ? 'gps' : (this.altitudeSource === 'named' ? 'city' : 'none'))
      : 'none'
    this.selectedPointSource = this.altitudeSource === 'gps' ? 'gps'
      : (this.altitudeSource === 'named' ? 'named' : 'map')
    this.globeTexturePath = surfaceTexturePath(this.observerPlanet, this.mapTexture)
    // If the picker opens on a named site, keep its label at the top of the
    // declutter order.
    this.selectedPlaceIndex = -1
    if (this.observerPlanet !== 'Earth' && this.locationName.length > 0) {
      for (let i = 0; i < this.namedPlaces.length; i += 1) {
        if (this.placeLabel(this.namedPlaces[i].n) === this.locationName) {
          this.selectedPlaceIndex = i
          break
        }
      }
    }
    this.clearSearchState()
    this.prepareMap()
  }

  // The controller may refine the applied map name after the shared reverse
  // geocode. Reflect it in the card only while the draft is still that point.
  private onAppliedLocationNameChanged(): void {
    if (this.observerPlanet !== 'Earth') return
    const name = this.locationName.trim()
    if (name.length === 0) return
    if (Math.abs(this.draftLat - this.latitude) > 0.005 ||
      Math.abs(this.draftLon - this.longitude) > 0.005) return
    this.selectedName = name
  }

  // Set up the Map Kit surface. Retry re-enters this method after remounting
  // MapComponent, so network state and options are re-evaluated.
  private prepareMap(): void {
    const online = this.mapAllowed && this.hasOnlineNetwork()
    hilog.info(0x0000, 'StellariumArkUI',
      '[full-map] start allowed=%{public}s localAllowed=%{public}s online=%{public}s planet=%{public}s',
      this.mapAllowed.toString(), this.localGlobeAllowed.toString(),
      online.toString(), this.observerPlanet)
    if (!this.mapAllowed && !this.localGlobeAllowed) {
      this.fallback(I18n.t('map_unavailable_privacy'))
      return
    }
    // Reuse the Map Kit globe/camera/click pipeline for every body. Earth uses
    // Petal when the online map is allowed and a network exists; otherwise the
    // local Earth texture (the Moon path) keeps the picker usable offline. The
    // online search path is independent of the surface.
    this.localGlobe = this.observerPlanet === 'Earth' && !online
    this.options.mapType = (this.observerPlanet === 'Earth' && online)
      ? mapCommon.MapType.STANDARD : mapCommon.MapType.NONE
    this.options.dayNightMode = this.effectiveDayNightMode()
    // Map Kit switches to 2D at zoom >= 4. Minor bodies without a reliable
    // global map stay on the 3D globe; they never enter the 2D renderer.
    this.options.maxZoom = this.maxZoom()
    // 地球在线模式以区域尺度（zoom 6）开启，直接叠加含实时云量的观星指数热力图；仍可随时缩小至 3D 球面。
    this.initialZoomValue = (this.observerPlanet === 'Earth' && online)
      ? 6 : (supports2DMap(this.observerPlanet) ? 4 : 3)
    this.options.position = {
      target: { latitude: this.latitude, longitude: this.longitude },
      zoom: this.initialZoomValue
    }
    this.lastMapPadding = ''
    this.mapFailed = false
    this.mapErrorText = ''
    this.mapStarted = true
    this.loading = true
    this.timeoutId = setTimeout(() => { this.onMapTimeout() }, 15000)
  }

  private onMapTimeout(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] timeout ready=%{public}s local=%{public}s',
      this.mapReady.toString(), this.localGlobe.toString())
    if (this.mapReady) return
    if (this.observerPlanet === 'Earth' && !this.localGlobe && this.controller) {
      this.enableLocalGlobe()
      return
    }
    this.fallback(I18n.t('map_unavailable_timeout'))
  }

  aboutToDisappear(): void {
    this.clearTimeout()
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer)
      this.searchTimer = -1
    }
    this.searchRequestId += 1
    this.gpsRefineSeq += 1
    try {
      this.controller?.setMyLocationEnabled(false)
    } catch (_error) {
      // Ignore if my-location layer was never enabled or controller is already torn down.
    }
    try {
      this.planetSurfaceOverlay?.remove()
      this.gpsHitMarker?.remove()
    } catch (_error) {
      // The controller may already be torn down with the MapComponent.
    }
    this.cancelNamedPlaceMarkers()
    this.clearStargazingHeatmap()
    this.planetSurfaceOverlay = undefined
    this.gpsHitMarker = undefined
    this.controller = undefined
    this.marker = undefined
    this.locationStore.searchLocations('')
  }

  private clearTimeout(): void {
    if (this.timeoutId >= 0) {
      clearTimeout(this.timeoutId)
      this.timeoutId = -1
    }
  }

  private fallback(reason: string): void {
    this.clearTimeout()
    this.mapStarted = false
    this.mapReady = false
    this.loading = false
    this.localGlobe = false
    this.localGlobePending = false
    this.mapFailed = true
    this.mapErrorText = reason
    try {
      this.controller?.setMyLocationEnabled(false)
    } catch (_error) {
      // Ignore if my-location layer was never enabled.
    }
    try {
      this.planetSurfaceOverlay?.remove()
      this.gpsHitMarker?.remove()
    } catch (_error) {
      // The controller may already be torn down with the MapComponent.
    }
    this.cancelNamedPlaceMarkers()
    this.clearStargazingHeatmap()
    this.planetSurfaceOverlay = undefined
    this.gpsHitMarker = undefined
    this.controller = undefined
    this.marker = undefined
    this.lastMapPadding = ''
  }

  // Remount MapComponent: ArkUI does not recreate it when mapStarted flips off
  // and on in the same state update, so defer the restart by one frame.
  private retryMap(): void {
    // Keep the error card visible while MapComponent unmounts; prepareMap
    // clears mapFailed and raises it again only if the retry also fails.
    this.clearTimeout()
    this.mapReady = false
    this.mapStarted = false
    this.localGlobe = false
    this.localGlobePending = false
    this.timeoutId = setTimeout(() => { this.prepareMap() }, 50)
  }

  private async onMapLoad(): Promise<void> {
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] mapLoad local=%{public}s',
      this.localGlobe.toString())
    this.mapReady = true
    this.loading = false
    this.clearTimeout()
    this.applyMapNightMode()
    if (this.observerPlanet !== 'Earth' || this.localGlobe) {
      const error = await this.applySphereTexture()
      hilog.info(0x0000, 'StellariumArkUI',
        '[full-map] mapLoad texture error=%{public}s', error)
      if (error.length > 0) {
        this.fallback(I18n.t(error))
        return
      }
    }
    this.applyMapPadding()
    await this.placeInitialPoint()
    await this.syncNamedPlaceMarkers()
    if (this.observerPlanet === 'Earth' && !this.localGlobe) {
      void this.autoShowMyLocationBlueDot()
    }
    if (this.observerPlanet === 'Earth') {
      void this.refreshStargazingHeatmap(false)
    }
  }

  private hasGrantedLocationPermission(): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION)
      const tokenId = bundleInfo.appInfo.accessTokenId
      const atManager = abilityAccessCtrl.createAtManager()
      const precise = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.LOCATION') ===
        abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED
      const approx = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.APPROXIMATELY_LOCATION') ===
        abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED
      return precise || approx
    } catch (_error) {
      return false
    }
  }

  // 打开全屏地球地图时，若用户已授权定位则静默显示华为地图原生蓝点（不弹权限框、不移动当前镜头）。
  private async autoShowMyLocationBlueDot(): Promise<void> {
    if (this.observerPlanet !== 'Earth' || this.localGlobe || !this.mapReady) return
    if (!this.hasGrantedLocationPermission()) return
    const controller = this.controller
    if (!controller) return
    await this.enableMyLocationLayer()
    try {
      if (!geoLocationManager.isLocationEnabled()) return
      try {
        const lastLoc = geoLocationManager.getLastLocation()
        if (this.mapReady && this.controller === controller &&
          Number.isFinite(lastLoc.latitude) && Number.isFinite(lastLoc.longitude)) {
          controller.setMyLocation(lastLoc)
          if (!this.gpsHasFix) {
            this.gpsHasFix = true
            this.gpsLat = lastLoc.latitude
            this.gpsLon = lastLoc.longitude
            this.gpsAlt = Number.isFinite(lastLoc.altitude) ? lastLoc.altitude : 0
          }
        }
      } catch (_lastErr) {
        // Fall through to quick single fix.
      }
      const freshLoc = await geoLocationManager.getCurrentLocation({
        locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED,
        locatingTimeoutMs: 5000
      })
      if (this.mapReady && this.controller === controller &&
        Number.isFinite(freshLoc.latitude) && Number.isFinite(freshLoc.longitude)) {
        controller.setMyLocation(freshLoc)
        this.gpsHasFix = true
        this.gpsLat = freshLoc.latitude
        this.gpsLon = freshLoc.longitude
        this.gpsAlt = Number.isFinite(freshLoc.altitude) ? freshLoc.altitude : 0
      }
    } catch (_locErr) {
      // Keep native my-location layer enabled even if single fix times out.
    }
  }

  private onMapError(error: BusinessError): void {
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] error code=%{public}s local=%{public}s',
      error.code.toString(), this.localGlobe.toString())
    // The online Petal base map failed (airplane mode, no AGC profile, or an
    // emulator without a Map Kit surface). Keep Map Kit's camera/gesture/click
    // pipeline and paint the local Earth texture on its globe instead.
    if (this.observerPlanet === 'Earth' && !this.localGlobe) {
      this.enableLocalGlobe()
      return
    }
    this.fallback(I18n.t('map_unavailable_hint'))
  }

  // Offline Earth surface: the Moon path. MapType.NONE + coverageImage keeps
  // Map Kit's sphere/camera/mapClick pipeline and needs no network.
  private async enableLocalGlobe(): Promise<void> {
    if (this.localGlobe || this.localGlobePending) return
    const controller = this.controller
    if (!controller || this.observerPlanet !== 'Earth') {
      this.fallback(I18n.t('map_unavailable_hint'))
      return
    }
    this.localGlobePending = true
    this.clearTimeout()
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] local globe start')
    try {
      controller.setMapType(mapCommon.MapType.NONE)
    } catch (_error) {
      hilog.info(0x0000, 'StellariumArkUI', '[full-map] setMapType(NONE) failed')
      this.localGlobePending = false
      this.fallback(I18n.t('map_unavailable_hint'))
      return
    }
    const error = await this.applySphereTexture()
    this.localGlobePending = false
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] local globe error=%{public}s', error)
    if (error.length > 0) {
      this.fallback(I18n.t(error))
      return
    }
    this.localGlobe = true
    this.mapReady = true
    this.loading = false
    this.applyMapPadding()
    await this.placeInitialPoint()
    await this.syncNamedPlaceMarkers()
    if (this.observerPlanet === 'Earth') {
      void this.refreshStargazingHeatmap(false)
    }
  }

  // Returns an I18n key describing why the globe texture could not be applied,
  // or an empty string on success. This is the only surface for offline Earth
  // and non-Earth bodies; there is no flat-image fallback.
  private async applySphereTexture(): Promise<string> {
    const controller = this.controller
    if (!controller) return 'map_unavailable_hint'
    // setSphereMapEnabled arrived with Map Kit 26.0.0. Some emulator images
    // ship an older com.huawei.hms.mapservice even when the OS API level is 26,
    // so gate on the runtime method instead of the compile SDK.
    if (typeof controller.setSphereMapEnabled !== 'function') {
      hilog.info(0x0000, 'StellariumArkUI',
        '[full-map] setSphereMapEnabled unavailable in the installed Map service')
      return 'map_unavailable_sdk'
    }
    if (this.globeTexturePath.length === 0) return 'map_unavailable_texture'
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) return 'map_unavailable_hint'
      const bytes = await context.resourceManager.getRawFileContent(this.globeTexturePath)
      const source = image.createImageSource(bytes.buffer as ArrayBuffer)
      const pixelMap = await source.createPixelMap()
      // The starfield is decoration: decode failures must not take the globe
      // down with them, so fall back to Map Kit's own background.
      let starSource: image.ImageSource | undefined = undefined
      let starPixelMap: image.PixelMap | undefined = undefined
      try {
        const starBytes = await context.resourceManager.getMediaContent($r('app.media.space_starfield'))
        starSource = image.createImageSource(starBytes.buffer as ArrayBuffer)
        starPixelMap = await starSource.createPixelMap()
      } catch (_starError) {
        hilog.info(0x0000, 'StellariumArkUI', '[full-map] starfield decode failed')
        starPixelMap = undefined
      }
      try {
        const params: mapCommon.SphereParams = {
          sunLightEnabled: false,
          cityLightEnabled: false,
          animateDuration: 0,
          coverageImage: pixelMap
        }
        // Map Kit paints this image behind the 3D sphere. Without it the
        // offline globe (MapType.NONE) floats on the empty-map background
        // instead of a night sky. Online Petal maps keep their own globe.
        if (starPixelMap !== undefined) params.backgroundImage = starPixelMap
        await controller.setSphereMapEnabled(true, params)
        return ''
      } finally {
        if (starPixelMap !== undefined) starPixelMap.release()
        if (starSource !== undefined) starSource.release()
        pixelMap.release()
        source.release()
      }
    } catch (error) {
      hilog.info(0x0000, 'StellariumArkUI',
        '[full-map] sphere texture failed: %{public}s', (error as Error).message ?? String(error))
      return 'map_unavailable_texture'
    }
  }

  // Map Kit switches from the 3D globe to the 2D Mercator map around zoom 4.
  // coverageImage only paints the globe; without a 2D overlay the empty
  // MapType.NONE map shows its green background. Add the same planet texture as
  // a 2D ImageOverlay at/after the transition and remove it when back on globe.
  private async syncPlanet2DOverlay(): Promise<void> {
    const controller = this.controller
    if (!controller || !this.mapReady) return
    // Online Earth uses Petal's own 2D base map; only the offline local globe
    // needs the generated Mercator overlay.
    if (this.observerPlanet === 'Earth' && !this.localGlobe) return
    if (!supports2DMap(this.observerPlanet)) {
      if (this.planetSurfaceOverlay) {
        this.planetSurfaceOverlay.remove()
        this.planetSurfaceOverlay = undefined
      }
      return
    }
    try {
      const zoom = controller.getCameraPosition().zoom
      if (zoom >= 4) {
        if (this.planetSurfaceOverlay) return
        this.planetSurfaceOverlay = await controller.addImageOverlay({
          bounds: {
            southwest: { latitude: -85.0511, longitude: -180 },
            northeast: { latitude: 85.0511, longitude: 180 }
          },
          image: mercatorMapPath(this.observerPlanet, this.mapTexture),
          transparency: 0,
          clickable: false
        })
      } else if (this.planetSurfaceOverlay) {
        this.planetSurfaceOverlay.remove()
        this.planetSurfaceOverlay = undefined
      }
    } catch (_error) {
      // Keep the globe surface; the user can still pick on the visible globe.
    }
  }

  private clearStargazingHeatmap(): void {
    this.heatmapSeq += 1
    if (this.heatmapFetchTimer >= 0) {
      clearTimeout(this.heatmapFetchTimer)
      this.heatmapFetchTimer = -1
    }
    for (const ov of this.heatmapOverlays) {
      try { ov.remove() } catch (_e) {}
    }
    this.heatmapOverlays = []
    for (const pm of this.heatmapPixelMaps) {
      try { pm.release() } catch (_e) {}
    }
    this.heatmapPixelMaps = []
    this.heatmapWorldActive = false
    this.heatmapSwLat = 0
    this.heatmapNeLat = 0
    this.heatmapSwLon = 0
    this.heatmapNeLon = 0
    this.heatmapBusy = false
  }

  private toggleStargazingHeatmap(): void {
    this.layerMenuOpen = false
    this.stargazingHeatmapOn = !this.stargazingHeatmapOn
    if (!this.stargazingHeatmapOn) {
      this.clearStargazingHeatmap()
      this.heatmapModeLabel = ''
    } else {
      void this.refreshStargazingHeatmap(false)
    }
  }

  private heatmapBoundsContain(
    bSwLat: number, bNeLat: number, bSwLon: number, bNeLon: number,
    vLatMin: number, vLatMax: number, vLonMin: number, vLonMax: number
  ): boolean {
    if (bNeLat <= bSwLat || bNeLon <= bSwLon) return false
    const mLat = (bNeLat - bSwLat) * 0.08
    const mLon = (bNeLon - bSwLon) * 0.08
    return vLatMin >= (bSwLat + mLat) && vLatMax <= (bNeLat - mLat)
      && vLonMin >= (bSwLon + mLon) && vLonMax <= (bNeLon - mLon)
  }

  // 原子替换热力图贴图（先贴新图再删旧图并释放旧 PixelMap，避免缩放/平移闪烁和显存泄漏）。
  private async commitHeatmapOverlays(
    ctrl: map.MapComponentController,
    specs: Array<mapCommon.ImageOverlayParams>,
    pms: Array<image.PixelMap>,
    isWorld: boolean,
    swLat: number, neLat: number, swLon: number, neLon: number
  ): Promise<void> {
    if (!this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) {
      for (const pm of pms) {
        try { pm.release() } catch (_e) {}
      }
      return
    }
    const added: Array<map.ImageOverlay> = []
    try {
      for (const sp of specs) {
        added.push(await ctrl.addImageOverlay(sp))
      }
    } catch (_err) {
      for (const ov of added) {
        try { ov.remove() } catch (_e) {}
      }
      for (const pm of pms) {
        try { pm.release() } catch (_e) {}
      }
      return
    }
    const oldOvs = this.heatmapOverlays
    const oldPms = this.heatmapPixelMaps
    this.heatmapOverlays = added
    this.heatmapPixelMaps = pms
    this.heatmapWorldActive = isWorld
    this.heatmapSwLat = swLat
    this.heatmapNeLat = neLat
    this.heatmapSwLon = swLon
    this.heatmapNeLon = neLon
    for (const ov of oldOvs) {
      try { ov.remove() } catch (_e) {}
    }
    for (const pm of oldPms) {
      try { pm.release() } catch (_e) {}
    }
  }

  private async refreshStargazingHeatmap(forceWeather: boolean): Promise<void> {
    const ctrl = this.controller
    const weatherPort = this.nightWindowWeatherPort
    if (this.observerPlanet !== 'Earth' || !this.mapReady || !ctrl || !weatherPort) return
    if (!this.stargazingHeatmapOn) {
      this.clearStargazingHeatmap()
      return
    }
    const viirsPort = this.viirsBortlePort ?? null
    try {
      const cam = ctrl.getCameraPosition()
      if (!Number.isFinite(cam.zoom) || cam.zoom < 3.95) {
        // 3D 球面阶段清除 2D 热力贴图，避免在球面上产生投影错位。
        if (this.heatmapOverlays.length > 0 || this.heatmapBusy) {
          this.clearStargazingHeatmap()
        }
        this.heatmapModeLabel = '放大显示热力图'
        return
      }
      const proj = ctrl.getProjection()
      const region = proj.getVisibleRegion()
      const lats: Array<number> = [
        region.farLeft.latitude, region.farRight.latitude,
        region.nearLeft.latitude, region.nearRight.latitude
      ]
      const lons: Array<number> = [
        region.farLeft.longitude, region.farRight.longitude,
        region.nearLeft.longitude, region.nearRight.longitude
      ]
      let visLatMin = lats[0]
      let visLatMax = lats[0]
      let visLonMin = lons[0]
      let visLonMax = lons[0]
      for (let i = 1; i < 4; i++) {
        visLatMin = Math.min(visLatMin, lats[i])
        visLatMax = Math.max(visLatMax, lats[i])
        visLonMin = Math.min(visLonMin, lons[i])
        visLonMax = Math.max(visLonMax, lons[i])
      }
      const visLatSpan = Math.max(0.05, visLatMax - visLatMin)
      const visSpanKm = visLatSpan * 111
      const isGlobalScale = (cam.zoom <= 4.3) || (visSpanKm > 4200)
        || (visLonMax - visLonMin > 130) || (visLonMax <= visLonMin)

      if (isGlobalScale) {
        if (this.heatmapWorldActive && this.heatmapOverlays.length === 2) {
          this.heatmapModeLabel = '全球暗夜 · 放大看云量'
          return
        }
        const seq = ++this.heatmapSeq
        if (this.heatmapFetchTimer >= 0) {
          clearTimeout(this.heatmapFetchTimer)
          this.heatmapFetchTimer = -1
        }
        this.heatmapBusy = true
        const westPm = await weatherPort.renderHeatmapPixelMap(
          null, -85.05, 85.05, -180, 0, viirsPort, 256, 256, this.lastAvgDark, 0)
        const eastPm = await weatherPort.renderHeatmapPixelMap(
          null, -85.05, 85.05, 0, 180, viirsPort, 256, 256, this.lastAvgDark, 0)
        if (seq !== this.heatmapSeq || !this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) {
          try { westPm.release() } catch (_e) {}
          try { eastPm.release() } catch (_e) {}
          return
        }
        const westSpec: mapCommon.ImageOverlayParams = {
          bounds: {
            southwest: { latitude: -85.05, longitude: -180 },
            northeast: { latitude: 85.05, longitude: 0 }
          },
          image: westPm,
          zIndex: 5,
          clickable: false
        }
        const eastSpec: mapCommon.ImageOverlayParams = {
          bounds: {
            southwest: { latitude: -85.05, longitude: 0 },
            northeast: { latitude: 85.05, longitude: 180 }
          },
          image: eastPm,
          zIndex: 5,
          clickable: false
        }
        await this.commitHeatmapOverlays(ctrl, [westSpec, eastSpec], [westPm, eastPm],
          true, -85.05, 85.05, -180, 180)
        this.heatmapBusy = false
        this.heatmapModeLabel = '全球暗夜 · 放大看云量'
        return
      }

      // 区域模式 1：当前贴图已完整覆盖视口且清晰度足够，零重载。
      const ovLatSpan = this.heatmapNeLat - this.heatmapSwLat
      if (!forceWeather && !this.heatmapWorldActive && this.heatmapOverlays.length > 0
        && this.heatmapBoundsContain(this.heatmapSwLat, this.heatmapNeLat, this.heatmapSwLon, this.heatmapNeLon,
          visLatMin, visLatMax, visLonMin, visLonMax)
        && ovLatSpan <= visLatSpan * 3.2) {
        return
      }

      // 区域模式 2：视口仍在 10 分钟缓存气象网格内，端侧毫秒重绘高清子图（0 网络请求）。
      const cacheFresh = this.cachedGrid !== null && this.cachedGrid.ok
        && (Date.now() - this.cachedGridAt < 10 * 60 * 1000)
      if (!forceWeather && cacheFresh && this.cachedGrid !== null
        && this.heatmapBoundsContain(
          this.cachedGrid.swLat, this.cachedGrid.neLat, this.cachedGrid.swLon, this.cachedGrid.neLon,
          visLatMin, visLatMax, visLonMin, visLonMax)) {
        const seq = ++this.heatmapSeq
        if (this.heatmapFetchTimer >= 0) {
          clearTimeout(this.heatmapFetchTimer)
          this.heatmapFetchTimer = -1
        }
        const subPadLat = visLatSpan * 0.25
        const subPadLon = Math.max(0.05, visLonMax - visLonMin) * 0.25
        const subSwLat = Math.max(this.cachedGrid.swLat, visLatMin - subPadLat)
        const subNeLat = Math.min(this.cachedGrid.neLat, visLatMax + subPadLat)
        const subSwLon = Math.max(this.cachedGrid.swLon, visLonMin - subPadLon)
        const subNeLon = Math.min(this.cachedGrid.neLon, visLonMax + subPadLon)
        const pmLocal = await weatherPort.renderHeatmapPixelMap(
          this.cachedGrid, subSwLat, subNeLat, subSwLon, subNeLon,
          viirsPort, 128, 128, this.lastAvgDark, 0.08)
        if (seq !== this.heatmapSeq || !this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) {
          try { pmLocal.release() } catch (_e) {}
          return
        }
        const spec: mapCommon.ImageOverlayParams = {
          bounds: {
            southwest: { latitude: subSwLat, longitude: subSwLon },
            northeast: { latitude: subNeLat, longitude: subNeLon }
          },
          image: pmLocal,
          zIndex: 5,
          clickable: false
        }
        await this.commitHeatmapOverlays(ctrl, [spec], [pmLocal], false, subSwLat, subNeLat, subSwLon, subNeLon)
        this.heatmapModeLabel = this.cachedGrid.stale ? '含实时云量（缓存）' : '含实时云量'
        return
      }

      // 区域模式 3：外扩 +35% 先立即出 VIIRS 暗夜预览，再防抖拉取 4×4 实时气象网格并热替换。
      const seq = ++this.heatmapSeq
      const padLat = visLatSpan * 0.35
      const padLon = Math.max(0.05, visLonMax - visLonMin) * 0.35
      const reqLatMin = Math.max(-82, visLatMin - padLat)
      const reqLatMax = Math.min(82, visLatMax + padLat)
      const reqLonMin = Math.max(-179.5, visLonMin - padLon)
      const reqLonMax = Math.min(179.5, visLonMax + padLon)

      const previewPm = await weatherPort.renderHeatmapPixelMap(
        null, reqLatMin, reqLatMax, reqLonMin, reqLonMax,
        viirsPort, 128, 128, this.lastAvgDark, 0.08)
      if (seq !== this.heatmapSeq || !this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) {
        try { previewPm.release() } catch (_e) {}
        return
      }
      const previewSpec: mapCommon.ImageOverlayParams = {
        bounds: {
          southwest: { latitude: reqLatMin, longitude: reqLonMin },
          northeast: { latitude: reqLatMax, longitude: reqLonMax }
        },
        image: previewPm,
        zIndex: 5,
        clickable: false
      }
      await this.commitHeatmapOverlays(ctrl, [previewSpec], [previewPm], false, reqLatMin, reqLatMax, reqLonMin, reqLonMax)

      const canFetchOnline = this.mapAllowed && !this.localGlobe && this.hasOnlineNetwork() && weatherPort.isConfigured()
      if (!canFetchOnline) {
        this.heatmapBusy = false
        this.heatmapModeLabel = '离线光害'
        return
      }

      if (this.heatmapFetchTimer >= 0) {
        clearTimeout(this.heatmapFetchTimer)
        this.heatmapFetchTimer = -1
      }
      this.heatmapBusy = true
      this.heatmapModeLabel = '同步实时云量…'
      const centerLat = (reqLatMin + reqLatMax) * 0.5
      const centerLon = (reqLonMin + reqLonMax) * 0.5
      const cosLat = Math.max(0.25, Math.cos(centerLat * Math.PI / 180))
      const spanKm = Math.max(120, Math.min(4800,
        Math.max((reqLatMax - reqLatMin) * 111, (reqLonMax - reqLonMin) * 111 * cosLat)))

      this.heatmapFetchTimer = setTimeout(() => {
        this.heatmapFetchTimer = -1
        void this.fetchAndPaintWeatherGrid(ctrl, weatherPort, viirsPort, centerLat, centerLon, spanKm, seq)
      }, 450)
    } catch (err) {
      this.heatmapBusy = false
      hilog.warn(0x0000, 'StellariumArkUI', '[full-map] heatmap error: %{public}s', String(err))
    }
  }

  private async fetchAndPaintWeatherGrid(
    ctrl: map.MapComponentController,
    weatherPort: HostNightWindowWeatherPort,
    viirsPort: HostViirsBortlePort | null,
    centerLat: number,
    centerLon: number,
    spanKm: number,
    seq: number
  ): Promise<void> {
    try {
      const grid = await weatherPort.fetchGrid(centerLat, centerLon, spanKm, 4, viirsPort)
      if (seq !== this.heatmapSeq || !this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) return
      if (!grid.ok || grid.points.length < grid.n * grid.n) {
        this.heatmapBusy = false
        this.heatmapModeLabel = '离线光害'
        return
      }
      let darkSum = 0
      let darkCnt = 0
      for (const pt of grid.points) {
        if (pt.ok) {
          darkSum += pt.darkScore
          darkCnt++
        }
      }
      if (darkCnt > 0) this.lastAvgDark = Math.max(10, Math.min(95, darkSum / darkCnt))
      this.cachedGrid = grid
      this.cachedGridAt = Date.now()
      const pm = await weatherPort.renderHeatmapPixelMap(
        grid, grid.swLat, grid.neLat, grid.swLon, grid.neLon,
        viirsPort, 144, 144, this.lastAvgDark, 0.08)
      if (seq !== this.heatmapSeq || !this.mapReady || this.controller !== ctrl || !this.stargazingHeatmapOn) {
        try { pm.release() } catch (_e) {}
        return
      }
      const spec: mapCommon.ImageOverlayParams = {
        bounds: {
          southwest: { latitude: grid.swLat, longitude: grid.swLon },
          northeast: { latitude: grid.neLat, longitude: grid.neLon }
        },
        image: pm,
        zIndex: 5,
        clickable: false
      }
      await this.commitHeatmapOverlays(ctrl, [spec], [pm], false, grid.swLat, grid.neLat, grid.swLon, grid.neLon)
      this.heatmapBusy = false
      this.heatmapModeLabel = grid.stale ? '含实时云量（缓存）' : '含实时云量'
      hilog.info(0x0000, 'StellariumArkUI',
        '[full-map] heatmap live grid ready n=%{public}d span=%{public}dkm avgDark=%{public}d',
        grid.n, Math.round(spanKm), Math.round(this.lastAvgDark))
    } catch (_err) {
      if (seq === this.heatmapSeq) {
        this.heatmapBusy = false
        this.heatmapModeLabel = '离线光害'
      }
    }
  }

  private async toWgs84(position: mapCommon.LatLng): Promise<mapCommon.LatLng> {
    // The local Earth globe is a WGS84 texture, so its clicks need no inverse
    // GCJ02 correction. Only the online Petal base map does.
    if (this.observerPlanet !== 'Earth' || this.localGlobe) return position
    let candidate: MapPoint = position
    try {
      candidate = inverseMapPoint(position, (point: MapPoint): MapPoint =>
        map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, point))
    } catch (_error) {
      candidate = position
    }
    // rectifyCoordinate only supports WGS84 -> GCJ02. Feed the candidate as
    // WGS84 and verify that it comes back to the clicked map coordinate; this
    // distinguishes a mainland GCJ02 click from an overseas WGS84 click.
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

  // WGS84 -> the coordinate system the map data uses. In mainland China this
  // adds the GCJ02 offset; overseas it returns the original point. Marker and
  // camera positions must use this form, never the raw WGS84 draft.
  private async toMapCoordinate(latitude: number, longitude: number): Promise<mapCommon.LatLng> {
    const point: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
    if (this.observerPlanet !== 'Earth' || this.localGlobe) return point
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) return point
      const points = await map.rectifyCoordinate(context, [{
        coordinateType: mapCommon.CoordinateType.WGS84,
        location: point
      }])
      if (points && points.length > 0) return points[0].location
    } catch (_error) {
      // Fall back to the raw point if the SDK cannot rectify it.
    }
    return point
  }

  private async handleMapClick(position: mapCommon.LatLng): Promise<void> {
    if (!this.mapReady) return
    // Map Kit only fires markerClick inside the small icon bounds. A tap on the
    // empty space around a dot or on its label lands here; snap it to the
    // nearest named site so the interaction matches a much larger touch target.
    const nearbyPlace = this.nearestPlaceAt(position)
    if (nearbyPlace >= 0) {
      this.selectedPlaceIndex = nearbyPlace
      await this.chooseNamedPlace(this.placeMarkerPlaces[nearbyPlace])
      this.refreshPlaceLabelVisibility()
      return
    }
    const point = await this.toWgs84(position)
    this.selectedPointSource = 'map'
    this.selectedPlaceIndex = -1
    // Let the reverse geocoder name the picked point (street/community/town)
    // instead of leaving the generic "自定义位置" label.
    await this.setDraft(point.latitude, point.longitude, position, undefined,
      undefined, undefined, undefined, true, 'map', true)
    this.refreshPlaceLabelVisibility()
  }

  // 返回点按位置附近（屏幕 44 vp 内）最近的外星观测点；没有则 -1。
  // 只考虑当前可见半球与屏幕范围内的地点，避免选到球体背面。
  private nearestPlaceAt(position: mapCommon.LatLng): number {
    if (this.observerPlanet === 'Earth' || this.placeMarkers.length === 0) return -1
    const controller = this.controller
    if (!controller) return -1
    let projection: map.Projection
    let camera: mapCommon.CameraPosition
    try {
      projection = controller.getProjection()
      camera = controller.getCameraPosition()
    } catch (_error) {
      return -1
    }
    let tap: mapCommon.MapPoint
    try {
      tap = projection.toScreenLocation(position)
    } catch (_error) {
      return -1
    }
    const radiusPx = this.getUIContext().vp2px(PLACE_TAP_RADIUS_VP)
    const radiusSquared = radiusPx * radiusPx
    const globeMode = this.labelGlobeMode(camera.zoom)
    let bestIndex = -1
    let bestDistance = radiusSquared
    for (let i = 0; i < this.placeMarkers.length; i += 1) {
      let markerPosition: mapCommon.LatLng
      try {
        markerPosition = this.placeMarkers[i].getPosition()
      } catch (_error) {
        continue
      }
      if (globeMode && this.angularDistanceDeg(camera.target.latitude, camera.target.longitude,
        markerPosition.latitude, markerPosition.longitude) > PLACE_GLOBE_VISIBLE_ANGLE_DEG) {
        continue
      }
      let screen: mapCommon.MapPoint
      try {
        screen = projection.toScreenLocation(markerPosition)
      } catch (_error) {
        continue
      }
      const dx = screen.positionX - tap.positionX
      const dy = screen.positionY - tap.positionY
      const distance = dx * dx + dy * dy
      if (distance < bestDistance) {
        bestDistance = distance
        bestIndex = i
      }
    }
    return bestIndex
  }

  private async setDraft(latitude: number, longitude: number,
    mapPoint?: mapCommon.LatLng, name?: string, altitude?: number,
    altitudeSource?: string, preferredCity?: string, resolveName: boolean = false,
    commitSource: string = '', refineName: boolean = false): Promise<void> {
    this.recenterZoomed = false
    this.gpsMessage = ''
    this.draftLat = latitude
    this.draftLon = longitude
    this.hasDraft = true
    if (name !== undefined && name.length > 0) {
      this.selectedName = name
    } else if (resolveName) {
      // Offline city placeholder; the async reverse geocoder replaces it with
      // the smallest administrative division (adminLevel5 first).
      this.selectedName = I18n.t('custom_location')
    }
    if (altitude !== undefined) {
      this.altitudeResolving = false
      this.selectedAltitude = Math.round(altitude)
      this.selectedAltitudeSource = altitudeSource ??
        (this.observerPlanet === 'Earth' ? 'city' : 'offline')
    } else if (this.observerPlanet === 'Earth') {
      // Immediate picks must not wait for the metered reverse-geocode call.
      // Resolve the offline city/nearest-place altitude synchronously; only the
      // display name is refined asynchronously after the commit.
      this.altitudeResolving = false
      let result: OfflinePlaceAltitude = { found: false, altitude: 0, name: '' }
      if (preferredCity !== undefined && preferredCity.length > 0) {
        result = this.locationStore.altitudeForCityName(preferredCity, 'Earth', latitude, longitude)
      }
      if (!result.found) {
        result = this.locationStore.altitudeForPoint(latitude, longitude, 'Earth')
      }
      if (result.found) {
        this.selectedAltitude = Math.round(result.altitude)
        this.selectedAltitudeSource = 'city'
        if (resolveName && (this.selectedName === '' || this.selectedName === I18n.t('custom_location')) &&
          result.name.length > 0) {
          this.selectedName = result.name
        }
      } else {
        this.selectedAltitude = 0
        this.selectedAltitudeSource = 'unknown'
      }
    } else {
      // Other bodies always use 0 unless an offline place supplied a value.
      this.altitudeResolving = false
      this.selectedAltitude = 0
      this.selectedAltitudeSource = 'none'
    }
    // Commit before awaiting the map marker: Map Kit IPC must never delay the
    // observer update or the immediate sky change.
    if (commitSource.length > 0) this.commitDraft(commitSource, refineName)
    const point = mapPoint ?? await this.toMapCoordinate(latitude, longitude)
    this.mapLat = point.latitude
    this.mapLon = point.longitude
    const controller = this.controller
    if (!controller) return
    const icon = this.markerIcon()
    try {
      if (this.marker) {
        this.marker.setPosition(point)
        await this.marker.setIcon(icon)
      } else {
        // The selected-point pin must not swallow taps: non-clickable markers
        // let the map click reach the nearby-place hit test below.
        this.marker = await controller.addMarker({ position: point, icon: icon, clickable: false })
      }
    } catch (_error) {
      // Keep the draft even if the marker layer is unavailable.
    }
  }

  // Commit the current draft as the observer location. Earth altitude/name are
  // already resolved synchronously in setDraft(); only the smallest-admin
  // division name is refined asynchronously (one shared Map Kit call).
  private commitDraft(source: string, refineName: boolean): void {
    let name = this.selectedName.trim()
    if (name.length === 0 || name === I18n.t('custom_location')) {
      if (this.observerPlanet === 'Earth') {
        const fallback = this.locationStore.altitudeForPoint(this.draftLat, this.draftLon, 'Earth')
        if (fallback.found && fallback.name.length > 0) name = fallback.name
      }
    }
    if (name.length === 0) name = I18n.t('custom_location')
    this.onPick(this.draftLat, this.draftLon, this.selectedAltitude, name, source, refineName)
    if (refineName) {
      const requestId = ++this.nameRequestId
      void this.resolveCommittedName(this.draftLat, this.draftLon, requestId)
    }
  }

  // Post-commit name refinement: update the card and the already-applied
  // label/persistence through onPickRefined. Never sends a second observer
  // command and never changes the committed altitude.
  private async resolveCommittedName(latitude: number, longitude: number,
    requestId: number): Promise<void> {
    if (this.observerPlanet !== 'Earth') return
    // Reverse geocoding needs foreground + privacy consent, but not the online
    // Petal basemap/native startup gate: an offline local globe can still use
    // Map Kit's address service. The port applies the metered feature switch.
    if (!this.localGlobeAllowed) return
    const port = this.locationPort
    if (port === undefined) return
    try {
      const place = await port.reverseGeocodePlace(latitude, longitude)
      if (requestId !== this.nameRequestId) return
      if (this.observerPlanet !== 'Earth') return
      if (Math.abs(this.draftLat - latitude) > 1e-6 || Math.abs(this.draftLon - longitude) > 1e-6) return
      if (place.displayName.length === 0) return
      hilog.info(0x0000, 'StellariumArkUI',
        '[full-map] reverse name=%{public}s lat=%{public}s lon=%{public}s',
        place.displayName, latitude.toString(), longitude.toString())
      this.selectedName = place.displayName
      this.onPickRefined(latitude, longitude, place.displayName, 'map')
    } catch (_error) {
      // Keep the offline nearest-city fallback if reverse geocoding is unavailable.
    }
  }

  private gpsRefineSeq: number = 0

  private async applyGpsFixToMap(latitude: number, longitude: number, altitude: number,
    accuracy?: number, altitudeAccuracy?: number, moveCamera: boolean = true,
    updateSelection: boolean = true): Promise<void> {
    this.gpsHasFix = true
    this.gpsLat = latitude
    this.gpsLon = longitude
    this.gpsAlt = Number.isFinite(altitude) ? altitude : 0
    let msg = ''
    if (accuracy !== undefined && accuracy > 0) {
      msg = I18n.t('loc_gps_accuracy').replace('%s', Math.round(accuracy).toString())
    }
    if (altitudeAccuracy !== undefined && altitudeAccuracy > 0) {
      msg += (msg.length > 0 ? ' · ' : '') +
        I18n.t('loc_gps_altitude_accuracy').replace('%s', Math.round(altitudeAccuracy).toString())
    }
    this.gpsMessage = msg
    const point = await this.toMapCoordinate(latitude, longitude)
    if (moveCamera) {
      this.focusMap(point, this.locateZoom())
    }
    void this.enableMyLocationLayer()
    await this.ensureGpsHitMarker()
    // Background refreshes only update the blue dot; they must never steal a
    // selection the user made elsewhere in the map.
    if (!updateSelection) return
    // Explicit GPS locate/blue-dot pick: apply immediately, no confirm button.
    this.selectedPointSource = 'gps'
    await this.setDraft(latitude, longitude, point, I18n.t('m_current_location'), this.gpsAlt,
      'gps', undefined, false, 'gps', false)
    this.recenterZoomed = false
  }

  // GPS is Earth-only. Instant two-stage fix:
  //   1) If already authorized and a blue-dot / system cached fix exists, fly to it
  //      immediately (< 50ms) and refresh quietly in the background;
  //   2) Otherwise use fast PRIORITY_LOCATING_SPEED first instead of blocking 5-10s
  //      on indoor GNSS PRIORITY_ACCURACY.
  private async useGps(): Promise<void> {
    if (this.observerPlanet !== 'Earth' || this.gpsBusy) return
    const port = this.locationPort
    if (!port) {
      this.gpsMessage = I18n.t('m_gps_unavailable')
      return
    }
    this.gpsBusy = true
    this.gpsMessage = ''
    const refineSeq = ++this.gpsRefineSeq
    try {
      if (!this.hasGrantedLocationPermission()) {
        const permission = await port.requestLocationPermissions()
        if (permission !== 'precise' && permission !== 'approximate') {
          this.gpsMessage = I18n.t('loc_gps_denied_settings')
          return
        }
      }

      // Stage 1: Instant jump from already-known blue dot or OS cached last location.
      let instantLat = Number.NaN
      let instantLon = Number.NaN
      let instantAlt = 0
      let instantAcc: number | undefined = undefined
      if (this.gpsHasFix && Number.isFinite(this.gpsLat) && Number.isFinite(this.gpsLon)) {
        instantLat = this.gpsLat
        instantLon = this.gpsLon
        instantAlt = this.gpsAlt
      } else {
        try {
          if (geoLocationManager.isLocationEnabled()) {
            const cached = geoLocationManager.getLastLocation()
            if (Number.isFinite(cached.latitude) && Number.isFinite(cached.longitude)) {
              instantLat = cached.latitude
              instantLon = cached.longitude
              instantAlt = Number.isFinite(cached.altitude) ? cached.altitude : 0
              instantAcc = cached.accuracy
            }
          }
        } catch (_cachedErr) {
          // No cached fix; proceed to live fast fix.
        }
      }

      if (Number.isFinite(instantLat) && Number.isFinite(instantLon)) {
        await this.applyGpsFixToMap(instantLat, instantLon, instantAlt, instantAcc, undefined, true)
        this.gpsBusy = false
        // Quiet background refresh: if user actually moved > 80m or altitude was missing, update smoothly.
        void this.refreshGpsFixInBackground(port, instantLat, instantLon, instantAlt, refineSeq)
        return
      }

      // Stage 2: Fast speed-priority fix first (avoids 5-10s indoor GNSS stall on PC/indoor phones).
      const fix = port.getQuickCurrentLocation !== undefined
        ? await port.getQuickCurrentLocation().catch(() => port.getCurrentLocation())
        : await port.getCurrentLocation()
      if (!Number.isFinite(fix.latitude) || !Number.isFinite(fix.longitude)) {
        this.gpsMessage = I18n.t('m_gps_unavailable')
        return
      }
      await this.applyGpsFixToMap(fix.latitude, fix.longitude, fix.altitude, fix.accuracy, fix.altitudeAccuracy, true)
    } catch (_error) {
      this.gpsMessage = I18n.t('m_gps_unavailable')
    } finally {
      this.gpsBusy = false
    }
  }

  private async refreshGpsFixInBackground(port: LocationPort, baseLat: number, baseLon: number,
    baseAlt: number, refineSeq: number): Promise<void> {
    try {
      const fresh = port.getQuickCurrentLocation !== undefined
        ? await port.getQuickCurrentLocation()
        : await port.getCurrentLocation()
      if (refineSeq !== this.gpsRefineSeq || !this.mapReady) return
      if (!Number.isFinite(fresh.latitude) || !Number.isFinite(fresh.longitude)) return
      const movedDeg = Math.hypot(fresh.latitude - baseLat, fresh.longitude - baseLon)
      const altImproved = baseAlt === 0 && Number.isFinite(fresh.altitude) && Math.abs(fresh.altitude) > 0.5
      if (movedDeg > 0.0008 || altImproved) {
        const wasGpsSelection = this.selectedPointSource === 'gps'
        await this.applyGpsFixToMap(fresh.latitude, fresh.longitude, fresh.altitude,
          fresh.accuracy, fresh.altitudeAccuracy, movedDeg > 0.003 && wasGpsSelection, wasGpsSelection)
      }
    } catch (_err) {
      // Keep the instant fix if background refresh times out.
    }
  }

  private async enableMyLocationLayer(): Promise<void> {
    const controller = this.controller
    if (!controller) return
    try {
      // TRACK_ROTATE: continuous location; the blue dot follows and rotates
      // with the device direction but does not move the camera by itself.
      await controller.setMyLocationStyle({
        displayType: mapCommon.MyLocationDisplayType.TRACK_ROTATE
      })
      controller.setMyLocationEnabled(true)
      // The app has its own GPS button; hide Map Kit's redundant lower-right
      // my-location control while keeping the blue heading dot layer.
      try {
        controller.setMyLocationControlsEnabled(false)
      } catch (_controlError) {
        // The control icon is optional.
      }
    } catch (_error) {
      try {
        controller.setMyLocationEnabled(true)
        controller.setMyLocationControlsEnabled(false)
      } catch (_fallbackError) {
        // Older Map services may not expose the my-location layer.
      }
    }
  }

  // The default my-location dot is small and its tap target is tight. Add a
  // nearly transparent 96px marker over it so tapping the blue dot is reliable;
  // the marker has no visible effect on the dot's original size.
  private async ensureGpsHitMarker(): Promise<void> {
    const controller = this.controller
    if (!controller || !this.gpsHasFix) return
    const position = await this.toMapCoordinate(this.gpsLat, this.gpsLon)
    if (this.gpsHitMarker) {
      try {
        this.gpsHitMarker.setPosition(position)
      } catch (_error) {
        // Keep the existing hit marker if the map rejects the update.
      }
      return
    }
    try {
      this.gpsHitMarker = await controller.addMarker({
        position: position,
        icon: $r('app.media.ic_gps_hit'),
        anchorU: 0.5,
        anchorV: 0.5,
        clickable: true,
        zIndex: 1
      })
    } catch (_error) {
      // The myLocationClick event remains as the fallback.
    }
  }

  private onMapMarkerClick(marker: map.Marker): void {
    let clickedId = ''
    try {
      clickedId = marker.getId()
    } catch (_error) {
      return
    }
    if (clickedId.length === 0) return
    const gpsMarker = this.gpsHitMarker
    if (gpsMarker) {
      let hitId = ''
      try {
        hitId = gpsMarker.getId()
      } catch (_error) {
        hitId = ''
      }
      if (hitId.length > 0 && clickedId === hitId) {
        this.onGpsDotClick({ latitude: this.gpsLat, longitude: this.gpsLon })
        return
      }
    }
    const index = this.placeMarkerIds.indexOf(clickedId)
    if (index >= 0) {
      this.selectedPlaceIndex = index
      this.chooseNamedPlace(this.placeMarkerPlaces[index])
      this.refreshPlaceLabelVisibility()
    }
  }

  // 点按外星观测点标签：把该地点设为待应用选点，主标记与底部操作卡同步更新；
  // 用户再按“选此点”即可应用（与地图点选、GPS 蓝点行为一致）。
  private async chooseNamedPlace(place: HierCity): Promise<void> {
    const point = await this.toMapCoordinate(place.la, place.lo)
    this.selectedPointSource = 'named'
    await this.setDraft(place.la, place.lo, point, this.placeLabel(place.n), place.al,
      this.observerPlanet === 'Earth' ? 'city' : 'offline', undefined, false, 'named', false)
    this.focusMap(point)
  }

  private async onGpsDotClick(position: mapCommon.LatLng): Promise<void> {
    if (this.observerPlanet !== 'Earth') return
    let latitude = position.latitude
    let longitude = position.longitude
    let altitude: number | undefined = undefined
    if (this.gpsHasFix) {
      latitude = this.gpsLat
      longitude = this.gpsLon
      // The GPS dot always reports the GNSS altitude and marks it as GPS,
      // even when it is 0 or when the fix has no vertical accuracy.
      altitude = this.gpsAlt
    } else {
      const wgs = await this.toWgs84(position)
      latitude = wgs.latitude
      longitude = wgs.longitude
    }
    const point = await this.toMapCoordinate(latitude, longitude)
    this.selectedPointSource = 'gps'
    await this.setDraft(latitude, longitude, point, I18n.t('m_current_location'), altitude,
      altitude !== undefined ? 'gps' : undefined, undefined, false, 'gps', false)
  }

  // The current observer location is the initial draft. Place it once the map
  // controller reports mapLoad so the user always sees where they are.
  private async placeInitialPoint(): Promise<void> {
    const controller = this.controller
    if (!controller) return
    const point = await this.toMapCoordinate(this.draftLat, this.draftLon)
    this.mapLat = point.latitude
    this.mapLon = point.longitude
    const icon = this.markerIcon()
    try {
      if (this.marker) {
        this.marker.setPosition(point)
        await this.marker.setIcon(icon)
      } else {
        // The selected-point pin must not swallow taps: non-clickable markers
        // let the map click reach the nearby-place hit test below.
        this.marker = await controller.addMarker({ position: point, icon: icon, clickable: false })
      }
      controller.moveCamera(map.newCameraPosition({
        target: point,
        zoom: this.initialZoomValue
      }))
      if (this.initialZoomValue >= 4 && (this.observerPlanet !== 'Earth' || this.localGlobe)) {
        this.syncPlanet2DOverlay()
      }
    } catch (_error) {
      // Keep the draft even if the marker or camera update fails.
    }
  }

  // 外星观测点的标记与名称标签。Map Kit 的 Marker.annotations 承载标签文字；
  // 旧版地图服务不支持时回退为普通 title 标记（点按后仍可选取该地点）。
  private async syncNamedPlaceMarkers(): Promise<void> {
    const controller = this.controller
    if (!controller) return
    const syncId = ++this.placeMarkerSyncId
    this.removeNamedPlaceMarkers()
    if (this.observerPlanet === 'Earth' || this.namedPlaces.length === 0) return
    // 非地球天体无需走 WGS84→GCJ02 异步纠偏；按每批 12 个并发添加标记，缩短外星全屏地图标记出图耗时。
    const BATCH_SIZE = 12
    for (let start = 0; start < this.namedPlaces.length; start += BATCH_SIZE) {
      if (syncId !== this.placeMarkerSyncId || this.controller !== controller) return
      const end = Math.min(this.namedPlaces.length, start + BATCH_SIZE)
      const tasks: Array<Promise<map.Marker | undefined>> = []
      const labels: Array<string> = []
      for (let placeIndex = start; placeIndex < end; placeIndex += 1) {
        const place = this.namedPlaces[placeIndex]
        const point: mapCommon.LatLng = { latitude: place.la, longitude: place.lo }
        const label = this.placeLabel(place.n)
        labels.push(label)
        tasks.push(this.addNamedPlaceMarker(controller, point, label, placeIndex))
      }
      const created = await Promise.all(tasks)
      if (syncId !== this.placeMarkerSyncId || this.controller !== controller) {
        for (const m of created) {
          if (m !== undefined) {
            try { m.remove() } catch (_e) {}
          }
        }
        return
      }
      for (let i = 0; i < created.length; i += 1) {
        const placeMarker = created[i]
        if (placeMarker === undefined) continue
        let placeId = ''
        try {
          placeId = placeMarker.getId()
        } catch (_error) {
          placeId = ''
        }
        if (placeId.length === 0) {
          try { placeMarker.remove() } catch (_e) {}
          continue
        }
        this.placeMarkers.push(placeMarker)
        this.placeMarkerIds.push(placeId)
        this.placeMarkerPlaces.push(this.namedPlaces[start + i])
        this.placeMarkerLabels.push(labels[i])
      }
    }
    this.refreshPlaceLabelVisibility()
  }

  private async addNamedPlaceMarker(
    controller: map.MapComponentController,
    point: mapCommon.LatLng,
    label: string,
    placeIndex: number
  ): Promise<map.Marker | undefined> {
    try {
      return await controller.addMarker({
        position: point,
        icon: $r('app.media.ic_map_dot'),
        anchorU: 0.5,
        anchorV: 0.5,
        clickable: true,
        zIndex: 5,
        priority: placeIndex,
        collisionRule: mapCommon.CollisionRule.NONE,
        annotations: [{
          content: label,
          color: PLACE_LABEL_COLOR,
          fontSize: PLACE_LABEL_FONT_SIZE,
          strokeColor: PLACE_LABEL_STROKE_COLOR,
          strokeWidth: 2
        }],
        annotationPosition: mapCommon.TextPosition.TOP,
        showIcon: true,
        title: label
      })
    } catch (_error) {
      try {
        return await controller.addMarker({
          position: point,
          icon: $r('app.media.ic_map_dot'),
          anchorU: 0.5,
          anchorV: 0.5,
          clickable: true,
          zIndex: 5,
          title: label
        })
      } catch (_fallbackError) {
        return undefined
      }
    }
  }

  private cancelNamedPlaceMarkers(): void {
    this.placeMarkerSyncId += 1
    this.removeNamedPlaceMarkers()
  }

  private removeNamedPlaceMarkers(): void {
    for (const placeMarker of this.placeMarkers) {
      try {
        placeMarker.remove()
      } catch (_error) {
        // The controller may already be torn down with the MapComponent.
      }
    }
    this.placeMarkers = []
    this.placeMarkerIds = []
    this.placeMarkerPlaces = []
    this.placeMarkerLabels = []
  }

  // 标签避让：Map Kit 自带的 Marker 碰撞只保证标记图标不重叠，注释文字仍可能
  // 互相压住。这里用 Projection 把每个地点投到屏幕坐标，按优先级（当前选中
  // 地点最优先，其次地点库顺序）贪心保留不重叠的标签，其余只隐藏文字、保留圆点。
  // 3D 球面模式下先剔除背面的地点，避免背面标签投到正面。
  private refreshPlaceLabelVisibility(): void {
    const controller = this.controller
    if (!controller || this.placeMarkers.length === 0) return
    let projection: map.Projection
    let camera: mapCommon.CameraPosition
    try {
      projection = controller.getProjection()
      camera = controller.getCameraPosition()
    } catch (_error) {
      return
    }
    const viewWidth = this.dialogMode && this.measuredWidth > 0 ? this.measuredWidth : this.skyWidth
    const viewHeight = this.dialogMode && this.measuredHeight > 0 ? this.measuredHeight : this.skyHeight
    const widthPx = this.getUIContext().vp2px(viewWidth > 0 ? viewWidth : 1)
    const heightPx = this.getUIContext().vp2px(viewHeight > 0 ? viewHeight : 1)
    const globeMode = this.labelGlobeMode(camera.zoom)
    const labelHeight = PLACE_LABEL_FONT_SIZE + PLACE_LABEL_PADDING_PX
    const accepted: Array<PlaceLabelRect> = []
    const order: Array<number> = []
    if (this.selectedPlaceIndex >= 0 && this.selectedPlaceIndex < this.placeMarkers.length) {
      order.push(this.selectedPlaceIndex)
    }
    for (let i = 0; i < this.placeMarkers.length; i += 1) {
      if (i !== this.selectedPlaceIndex) order.push(i)
    }
    let visibleCount = 0
    for (const markerIndex of order) {
      const marker = this.placeMarkers[markerIndex]
      let visible = true
      let position: mapCommon.LatLng = { latitude: 0, longitude: 0 }
      try {
        position = marker.getPosition()
      } catch (_error) {
        visible = false
      }
      if (visible && globeMode &&
        this.angularDistanceDeg(camera.target.latitude, camera.target.longitude,
          position.latitude, position.longitude) > PLACE_GLOBE_VISIBLE_ANGLE_DEG) {
        visible = false
      }
      let rect: PlaceLabelRect = { left: 0, top: 0, right: 0, bottom: 0 }
      if (visible) {
        let screen: mapCommon.MapPoint = { positionX: 0, positionY: 0 }
        try {
          screen = projection.toScreenLocation(position)
        } catch (_error) {
          visible = false
        }
        if (visible) {
          const label = markerIndex < this.placeMarkerLabels.length
            ? this.placeMarkerLabels[markerIndex] : ''
          const width = this.placeLabelWidthPx(label)
          const left = screen.positionX - width / 2
          const top = screen.positionY - PLACE_LABEL_ICON_GAP_PX - labelHeight
          if (screen.positionX < -80 || screen.positionX > widthPx + 80 ||
            screen.positionY < -40 || screen.positionY > heightPx + 40) {
            visible = false
          } else {
            rect = { left: left, top: top, right: left + width, bottom: top + labelHeight }
            for (const other of accepted) {
              if (this.labelRectsOverlap(rect, other)) {
                visible = false
                break
              }
            }
          }
        }
      }
      if (visible) {
        accepted.push(rect)
        visibleCount += 1
      }
      this.setPlaceAnnotationVisible(marker, visible)
    }
    hilog.info(0x0000, 'StellariumArkUI',
      '[full-map] place labels visible=%{public}d/%{public}d zoom=%{public}f globe=%{public}s',
      visibleCount, this.placeMarkers.length, camera.zoom, globeMode.toString())
  }

  private labelGlobeMode(zoom: number): boolean {
    // Map Kit switches to the 2D renderer at zoom >= 4 for bodies with a
    // Mercator overlay; minor bodies stay on the 3D globe at every zoom.
    if (this.observerPlanet !== 'Earth' && !supports2DMap(this.observerPlanet)) return true
    return zoom < 4
  }

  private angularDistanceDeg(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const rad = Math.PI / 180
    const dLat = (lat2 - lat1) * rad
    const dLon = (lon2 - lon1) * rad
    const sinLat = Math.sin(dLat / 2)
    const sinLon = Math.sin(dLon / 2)
    const a = sinLat * sinLat +
      Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * sinLon * sinLon
    return 2 * Math.asin(Math.min(1, Math.sqrt(a))) / rad
  }

  private placeLabelWidthPx(label: string): number {
    let units = 0
    for (let i = 0; i < label.length; i += 1) {
      // CJK / full-width glyphs occupy roughly one em; Latin glyphs ~0.58 em.
      units += label.charCodeAt(i) >= 0x2E80 ? 1 : 0.58
    }
    return units * PLACE_LABEL_FONT_SIZE + PLACE_LABEL_PADDING_PX
  }

  private labelRectsOverlap(a: PlaceLabelRect, b: PlaceLabelRect): boolean {
    const gap = 2
    return a.left < b.right + gap && a.right + gap > b.left &&
      a.top < b.bottom + gap && a.bottom + gap > b.top
  }

  private setPlaceAnnotationVisible(marker: map.Marker, visible: boolean): void {
    try {
      // setAnnotationVisible arrived with Map Kit 5.1.1; hide the whole marker
      // on older services so overlapping labels still cannot stack up.
      if (typeof marker.setAnnotationVisible === 'function') {
        marker.setAnnotationVisible(visible)
      } else {
        marker.setVisible(visible)
      }
    } catch (_error) {
      // Keep the marker as-is if the installed map service rejects the call.
    }
  }

  private recenter(): void {
    const controller = this.controller
    if (!controller) return
    // Earth: first tap recenters at the picker zoom, second tap zooms to a
    // navigation/location scale (15). Tapping again returns to the overview.
    // Other bodies keep a single global-view recenter.
    const earth = this.observerPlanet === 'Earth'
    const zoom = earth && this.recenterZoomed ? this.locateZoom() : this.initialZoomValue
    if (earth) this.recenterZoomed = !this.recenterZoomed
    const point: mapCommon.LatLng = { latitude: this.mapLat, longitude: this.mapLon }
    try {
      controller.moveCamera(map.newCameraPosition({
        target: point,
        zoom: Math.min(zoom, this.maxZoom())
      }))
    } catch (_error) {
      // Keep the current camera if the SDK rejects the update.
    }
  }

  private maxZoom(): number {
    return supports2DMap(this.observerPlanet) ? 20 : 3
  }

  private mapLayerAvailable(): boolean {
    return this.observerPlanet === 'Earth' && !this.localGlobe && this.mapReady
  }

  private setMapLayerType(type: string): void {
    if (type !== 'standard' && type !== 'terrain' && type !== 'satellite') return
    hilog.info(0x0000, 'StellariumArkUI', '[full-map] layer type=%{public}s', type)
    this.layerMenuOpen = false
    this.mapLayerType = type
    const controller = this.controller
    if (!controller) return
    try {
      const targetType = type === 'satellite'
        ? mapCommon.MapType.SATELLITE
        : (type === 'terrain' ? mapCommon.MapType.TERRAIN : mapCommon.MapType.STANDARD)
      controller.setMapType(targetType)
      // A map-type switch can reset the style; re-apply the day/night mode.
      this.applyMapNightMode()
      // The topographic layer is only rendered at zoom 5..14.
      if (type === 'terrain') {
        const camera = controller.getCameraPosition()
        if (camera.zoom <= 5) {
          controller.moveCamera(map.newCameraPosition({ target: camera.target, zoom: 6 }))
        }
      }
    } catch (_error) {
      // Keep the current base map if the service rejects the type.
    }
  }

  // 统一“定位/聚焦到当前点”的放大级别入口：与“当前位置”栏大/小切换的大级别一致。
  // 搜索结果仍用 focusMap 的默认区域级别，避免每次搜索都贴到街道。
  private locateZoom(): number {
    if (this.observerPlanet === 'Earth') return 15
    return supports2DMap(this.observerPlanet) ? 5 : 3
  }

  private focusMap(point: mapCommon.LatLng, zoomOverride?: number): void {
    const controller = this.controller
    if (!controller) return
    const target = zoomOverride ?? (this.observerPlanet === 'Earth'
      ? 6 : (supports2DMap(this.observerPlanet) ? 5 : 3))
    const effectiveZoom = Math.min(target, this.maxZoom())
    try {
      controller.moveCamera(map.newCameraPosition({
        target: point,
        zoom: effectiveZoom
      }))
      hilog.info(0x0000, 'StellariumArkUI', '[full-map] focus zoom=%{public}s target=%{public}s,%{public}s',
        effectiveZoom.toString(), point.latitude.toString(), point.longitude.toString())
    } catch (_error) {
      // Keep the current camera if the SDK rejects the update.
    }
  }

  private scheduleSearch(): void {
    if (this.searchTimer >= 0) clearTimeout(this.searchTimer)
    const query = this.searchQuery.trim()
    this.resultsOpen = query.length > 0
    if (query.length === 0) {
      this.searchRequestId += 1
    this.gpsRefineSeq += 1
      this.clearResultLists()
      return
    }
    this.searchTimer = setTimeout(() => { this.runSearch(query) }, 300)
  }

  private async runSearch(query: string): Promise<void> {
    const requestId = ++this.searchRequestId
    this.searchOffline(query)
    // Petal text search is a metered Map Kit API; the build flag keeps the
    // offline results visible without issuing the server call.
    if (this.onlineSearchAllowed()) {
      await this.searchPetal(query, requestId)
    }
  }

  private onlineSearchAllowed(): boolean {
    return METERED_MAP_APIS_ENABLED && this.mapAllowed &&
      this.observerPlanet === 'Earth' && this.hasOnlineNetwork()
  }

  private searchOffline(query: string): void {
    // Pass the observer planet explicitly: the picker's prop is the source of
    // truth and does not depend on when the host's observer hook settles.
    this.locationStore.searchLocations(query, this.observerPlanet)
  }

  // 批量把花瓣 POI 返回的 GCJ02 坐标反算为 WGS84（单次 IPC 替代最多 20 次串行 rectifyCoordinate）。
  private async batchToWgs84(positions: Array<mapCommon.LatLng>): Promise<Array<mapCommon.LatLng>> {
    if (positions.length === 0 || this.observerPlanet !== 'Earth' || this.localGlobe) return positions
    const candidates: Array<mapCommon.LatLng> = positions.map((pos: mapCommon.LatLng): mapCommon.LatLng => {
      try {
        return inverseMapPoint(pos, (point: MapPoint): MapPoint =>
          map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, point))
      } catch (_error) {
        return pos
      }
    })
    try {
      const context = this.getUIContext().getHostContext()
      if (!context) return positions
      const req = candidates.map((loc: mapCommon.LatLng): mapCommon.CoordinateLatLng => ({
        coordinateType: mapCommon.CoordinateType.WGS84,
        location: loc
      }))
      const verified = await map.rectifyCoordinate(context, req)
      if (verified && verified.length === positions.length) {
        return positions.map((pos: mapCommon.LatLng, i: number): mapCommon.LatLng => {
          const v = verified[i]
          if (v.coordinateType === mapCommon.CoordinateType.GCJ02 &&
            Math.abs(v.location.latitude - pos.latitude) < 0.00002 &&
            Math.abs(v.location.longitude - pos.longitude) < 0.00002) {
            return candidates[i]
          }
          return pos
        })
      }
    } catch (_error) {
      // Fall through to raw positions.
    }
    return positions
  }

  private async searchPetal(query: string, requestId: number): Promise<void> {
    if (!this.onlineSearchAllowed() || requestId !== this.searchRequestId) return
    this.petalState = 'loading'
    this.petalResults = []
    try {
      const result = await site.searchByText({
        query: query,
        language: I18n.isChineseLanguage() ? 'zh' : 'en'
      })
      if (!this.onlineSearchAllowed() || requestId !== this.searchRequestId) return
      const sites = result.sites === undefined ? [] : result.sites
      const validSites = sites.filter((s) => s.location !== undefined).slice(0, 20)
      const wgsPoints = await this.batchToWgs84(validSites.map((s) => s.location!))
      if (!this.onlineSearchAllowed() || requestId !== this.searchRequestId) return
      const mapped: Array<MapApiSearchResult> = []
      for (let i = 0; i < validSites.length; i += 1) {
        const item = validSites[i]
        const point = wgsPoints[i]
        const loc = item.location!
        const component = item.addressComponent
        mapped.push({
          name: item.name ?? item.formatAddress ?? query,
          address: item.formatAddress ?? '',
          cityName: component.locality ?? component.adminLevel2 ??
            component.adminLevel3 ?? component.adminLevel1 ?? '',
          latitude: point.latitude,
          longitude: point.longitude,
          mapLatitude: loc.latitude,
          mapLongitude: loc.longitude,
          source: 'petal'
        })
      }
      if (!this.onlineSearchAllowed() || requestId !== this.searchRequestId) return
      this.petalResults = mapped
      this.petalState = mapped.length > 0 ? 'ok' : 'empty'
    } catch (_error) {
      if (!this.onlineSearchAllowed() || requestId !== this.searchRequestId) return
      this.petalState = 'error'
    }
  }

  private clearResultLists(): void {
    this.petalResults = []
    this.petalState = 'idle'
    this.locationStore.searchLocations('')
  }

  private clearSearchState(): void {
    this.searchQuery = ''
    this.resultsOpen = false
    this.clearResultLists()
  }

  private clearSearch(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer)
      this.searchTimer = -1
    }
    this.searchRequestId += 1
    this.gpsRefineSeq += 1
    this.searchQuery = ''
    this.resultsOpen = false
    this.clearResultLists()
  }

  private toggleCoordinateInput(): void {
    this.coordOpen = !this.coordOpen
    if (!this.coordOpen) {
      this.coordError = ''
      this.hideKeyboard()
    }
  }

  // 十进制度输入：输入框只填度数，半球由末尾 N/S、E/W 按钮切换。
  private parseDecimalCoordinate(raw: string, negative: boolean): number {
    let text = raw.trim().split('°').join('').split(' ').join('')
    if (text.length === 0) return Number.NaN
    const value = Number(text)
    if (!Number.isFinite(value)) return Number.NaN
    return negative ? -Math.abs(value) : Math.abs(value)
  }

  private setCoordMode(mode: string): void {
    if (mode !== 'decimal' && mode !== 'dms') return
    this.coordMode = mode
    this.coordError = ''
  }

  // 度分秒输入：度、分、秒分开输入，单位由 UI 标注；半球由 N/S、E/W 按钮切换。
  private parseDmsCoordinate(degText: string, minText: string, secText: string, negative: boolean): number {
    if (degText.trim().length === 0) return Number.NaN
    const deg = Number(degText.trim())
    const min = minText.trim().length > 0 ? Number(minText.trim()) : 0
    const sec = secText.trim().length > 0 ? Number(secText.trim()) : 0
    if (!Number.isFinite(deg) || !Number.isFinite(min) || !Number.isFinite(sec)) return Number.NaN
    if (!Number.isInteger(deg) || deg < 0 || min < 0 || min >= 60 || sec < 0 || sec >= 60) return Number.NaN
    const magnitude = deg + min / 60 + sec / 3600
    return negative ? -magnitude : magnitude
  }

  private async applyCoordinateInput(): Promise<void> {
    let latitude: number
    let longitude: number
    if (this.coordMode === 'dms') {
      latitude = this.parseDmsCoordinate(this.coordLatDeg, this.coordLatMin, this.coordLatSec, this.coordLatSouth)
      longitude = this.parseDmsCoordinate(this.coordLonDeg, this.coordLonMin, this.coordLonSec, this.coordLonWest)
    } else {
      latitude = this.parseDecimalCoordinate(this.coordLatText, this.coordLatSouth)
      longitude = this.parseDecimalCoordinate(this.coordLonText, this.coordLonWest)
    }
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
      this.coordError = I18n.t('map_coord_invalid')
      return
    }
    this.coordError = ''
    const point = await this.toMapCoordinate(latitude, longitude)
    this.selectedPointSource = 'map'
    await this.setDraft(latitude, longitude, point, undefined, undefined, undefined, undefined, true, 'map', true)
    this.focusMap(point, this.locateZoom())
    this.coordOpen = false
    this.resultsOpen = false
    this.clearResultLists()
    this.hideKeyboard()
  }

  private searchBusy(): boolean {
    return this.petalState === 'loading' || this.locationStore.locSearching
  }

  private async chooseApiResult(item: MapApiSearchResult): Promise<void> {
    const point: mapCommon.LatLng = {
      latitude: item.mapLatitude,
      longitude: item.mapLongitude
    }
    this.selectedPointSource = 'map'
    await this.setDraft(item.latitude, item.longitude, point, item.name, undefined,
      undefined, item.cityName, false, 'map', false)
    this.focusMap(point)
    this.resultsOpen = false
    this.clearResultLists()
    this.hideKeyboard()
  }

  private async chooseLocalResult(item: LocSearchItem): Promise<void> {
    const point = await this.toMapCoordinate(item.lat, item.lon)
    this.selectedPointSource = 'named'
    await this.setDraft(item.lat, item.lon, point, item.displayName ?? item.name, item.alt,
      this.observerPlanet === 'Earth' ? 'city' : 'offline', undefined, false, 'named', false)
    this.focusMap(point)
    this.resultsOpen = false
    this.clearResultLists()
    this.hideKeyboard()
  }

  private hideKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus()
    } catch (_error) {
      // The IME may already be closed.
    }
  }

  private hasOnlineNetwork(): boolean {
    try {
      return connection.hasDefaultNetSync()
    } catch (_error) {
      // Without the network-info permission we assume online and let the map
      // error/timeout fall back to the local globe.
      return true
    }
  }

  private safeTop(): number {
    // The floating dialog already sits inside the window safe area.
    if (this.dialogMode) return 12
    const inset = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    // The app is immersive and the emulator reports a 0 top inset; keep a
    // status-bar-height margin so the title never sits under the status bar.
    return Math.max(inset, 24) + 8
  }

  private safeBottom(): number {
    if (this.dialogMode) return 12
    const inset = this.getUIContext().px2vp(Math.max(0, this.screenSafeBottomPixels))
    // Reserve the bottom gesture / Xiaoyi bar even when the system bar is
    // hidden and the reported inset is 0.
    return Math.max(inset, 24) + 8
  }

  private sidePanelWidth(): number {
    const width = this.skyWidth > 0 ? this.skyWidth : 900
    return Math.max(304, Math.min(344, width * 0.30))
  }

  private applyMapPadding(): void {
    const controller = this.controller
    if (!controller) return
    // On wide screens the corner cards float over the globe instead of an opaque
    // full-height curtain, so keep balanced padding to center the 3D globe cleanly.
    const left = Math.round(this.getUIContext().vp2px(16))
    const top = Math.round(this.getUIContext().vp2px(
      this.safeTop() + (this.expandedLayout && !this.dialogMode ? 16 : 116)))
    const right = Math.round(this.getUIContext().vp2px(16))
    const bottom = Math.round(this.getUIContext().vp2px(
      this.safeBottom() + (this.expandedLayout && !this.dialogMode ? 16 : 140)))
    const key = left + ',' + top + ',' + right + ',' + bottom
    if (key === this.lastMapPadding) return
    this.lastMapPadding = key
    try {
      controller.setPadding({ left: left, top: top, right: right, bottom: bottom })
    } catch (_error) {
      // Padding is best-effort; the map still works without it.
    }
  }

  private displaySelectedName(): string {
    const raw = this.selectedName.trim()
    if (raw.length === 0) return I18n.t('map_selected_point')
    if (I18n.isChineseLanguage()) {
      const zh = LOCATION_ZH_NAMES[raw]
      if (zh !== undefined && zh.length > 0) return zh
    }
    return raw
  }

  private surfaceLabel(): string {
    if (this.mapFailed) return I18n.t('map_surface_unavailable')
    if (this.localGlobe) return I18n.t('map_surface_globe')
    if (this.mapReady) {
      return this.observerPlanet === 'Earth'
        ? I18n.t('map_surface_online')
        : I18n.t('map_surface_planet')
    }
    return I18n.t('map_loading_short')
  }

  private searchPlaceholder(): string {
    if (this.observerPlanet === 'Earth') return I18n.t('map_search_placeholder')
    return I18n.t('map_search_planet_placeholder').replace('{planet}', this.planetLabel(this.observerPlanet))
  }

  // GPS-selected points use a blue pin; map/search picks keep the red pin.
  private markerIcon(): Resource {
    return this.selectedPointSource === 'gps'
      ? $r('app.media.ic_map_pin_blue')
      : $r('app.media.ic_map_pin_red')
  }

  private formatCoordinates(latitude: number, longitude: number): string {
    const ns = latitude >= 0 ? 'N' : 'S'
    const ew = longitude >= 0 ? 'E' : 'W'
    return Math.abs(latitude).toFixed(4) + '°' + ns + ' / ' +
      Math.abs(longitude).toFixed(4) + '°' + ew
  }

  // Coordinates, altitude and the altitude source share one line in the bottom
  // action card, e.g. "29.1439°N / 89.2803°E · 86 m · GPS". On the online
  // Petal map the label shows the map (GCJ02) coordinate, matching the marker
  // and the GPS dot; the draft itself stays WGS84 for the pick result.
  private pointDetailLine(): string {
    const onOnlineMap = this.observerPlanet === 'Earth' && !this.localGlobe
    let line = onOnlineMap
      ? this.formatCoordinates(this.mapLat, this.mapLon)
      : this.formatCoordinates(this.draftLat, this.draftLon)
    const altitude = this.altitudeText()
    if (altitude.length > 0) line += ' · ' + altitude
    return line
  }

  private altitudeText(): string {
    if (this.observerPlanet !== 'Earth') {
      // Non-Earth: always 0 unless an offline place supplied another value.
      let text = this.selectedAltitude.toFixed(0) + ' m'
      if (this.selectedAltitudeSource === 'offline') {
        text += ' · ' + I18n.t('map_altitude_offline')
      }
      return text
    }
    if (this.altitudeResolving) return I18n.t('map_altitude_resolving')
    if (this.selectedAltitudeSource === 'unknown') return I18n.t('map_altitude_unknown')
    let text = this.selectedAltitude.toFixed(0) + ' m'
    if (this.selectedAltitudeSource === 'gps') {
      text += ' · ' + I18n.t('map_altitude_gps')
    } else if (this.selectedAltitudeSource === 'city') {
      text += ' · ' + I18n.t('map_altitude_city')
    }
    return text
  }

  @Builder
  mapLayer() {
    if (this.mapStarted) {
      MapComponent({ mapOptions: this.options, mapCallback: this.callback })
        .width('100%').height('100%')
    }
  }

  @Builder
  coordModeChip(mode: string, label: string) {
    Text(label)
      .fontSize(10)
      .fontColor(this.coordMode === mode ? this.c.onAccent : this.c.sub)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .backgroundColor(this.coordMode === mode ? this.c.accent : this.c.soft)
      .borderRadius(UI_RADIUS_PILL)
      .id(mode === 'decimal' ? 'location-coord-mode-decimal' : 'location-coord-mode-dms')
      .accessibilityText(label)
      .onClick(() => { this.setCoordMode(mode) })
  }

  // 度分秒行：度/分/秒分开输入，单位 °′″ 固定在输入框之间，用户只填数字；
  // 半球由末尾 N/S 或 E/W 按钮切换。
  @Builder
  dmsRow(isLatitude: boolean) {
    Row({ space: 4 }) {
      Text(isLatitude ? I18n.t('map_coord_lat_short') : I18n.t('map_coord_lon_short'))
        .fontSize(9).fontColor(this.c.tertiary).width(26)
      TextInput({ text: isLatitude ? this.coordLatDeg : this.coordLonDeg, placeholder: '0' })
        .layoutWeight(1).height(32).fontSize(12).type(InputType.NUMBER_DECIMAL)
        .backgroundColor(this.c.input).fontColor(this.c.text).placeholderColor(this.c.tertiary)
        .border({ width: 0.5, color: this.c.inputBorder }).borderRadius(UI_RADIUS_CONTROL)
        .id(isLatitude ? 'location-coord-lat-deg' : 'location-coord-lon-deg')
        .onChange((value: string) => {
          if (isLatitude) this.coordLatDeg = value
          else this.coordLonDeg = value
          this.coordError = ''
        })
      Text('°').fontSize(12).fontColor(this.c.sub)
      TextInput({ text: isLatitude ? this.coordLatMin : this.coordLonMin, placeholder: '0' })
        .layoutWeight(1).height(32).fontSize(12).type(InputType.NUMBER_DECIMAL)
        .backgroundColor(this.c.input).fontColor(this.c.text).placeholderColor(this.c.tertiary)
        .border({ width: 0.5, color: this.c.inputBorder }).borderRadius(UI_RADIUS_CONTROL)
        .id(isLatitude ? 'location-coord-lat-min' : 'location-coord-lon-min')
        .onChange((value: string) => {
          if (isLatitude) this.coordLatMin = value
          else this.coordLonMin = value
          this.coordError = ''
        })
      Text('′').fontSize(12).fontColor(this.c.sub)
      TextInput({ text: isLatitude ? this.coordLatSec : this.coordLonSec, placeholder: '0' })
        .layoutWeight(1).height(32).fontSize(12).type(InputType.NUMBER_DECIMAL)
        .backgroundColor(this.c.input).fontColor(this.c.text).placeholderColor(this.c.tertiary)
        .border({ width: 0.5, color: this.c.inputBorder }).borderRadius(UI_RADIUS_CONTROL)
        .id(isLatitude ? 'location-coord-lat-sec' : 'location-coord-lon-sec')
        .onChange((value: string) => {
          if (isLatitude) this.coordLatSec = value
          else this.coordLonSec = value
          this.coordError = ''
        })
      Text('″').fontSize(12).fontColor(this.c.sub)
      Text(isLatitude ? (this.coordLatSouth ? 'S' : 'N') : (this.coordLonWest ? 'W' : 'E'))
        .fontSize(10).fontColor(this.c.text).width(26).height(32).textAlign(TextAlign.Center)
        .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
        .id(isLatitude ? 'location-coord-lat-hemi' : 'location-coord-lon-hemi')
        .onClick(() => {
          if (isLatitude) this.coordLatSouth = !this.coordLatSouth
          else this.coordLonWest = !this.coordLonWest
          this.coordError = ''
        })
    }
      .width('100%')
  }

  // Unified floating header + search card (single clean frosted glass surface,
  // zero nested borders; search results expand smoothly underneath only while typing).
  @Builder
  floatingHeaderCard() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row() {
          Image($r('app.media.ic_back')).width(16).height(16)
            .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
        }
          .width(32).height(32).justifyContent(FlexAlign.Center)
          .backgroundColor(this.c.soft)
          .borderRadius(UI_RADIUS_PILL)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.onClose() })
          .accessibilityText(I18n.t('map_close'))
        Text(this.planetLabel(this.observerPlanet))
          .fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.c.text).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.surfaceLabel())
          .fontSize(10).fontColor(this.c.sub)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor(this.c.soft)
          .borderRadius(UI_RADIUS_PILL)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Blank()
      }
        .width('100%').alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Image($r('app.media.ic_search')).width(15).height(15)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.c.sub))
        TextInput({ text: this.searchQuery, placeholder: this.searchPlaceholder() })
          .layoutWeight(1).height(36).fontSize(13)
          .backgroundColor(Color.Transparent).fontColor(this.c.text).placeholderColor(this.c.tertiary)
          .onChange((value: string) => {
            this.searchQuery = value
            this.scheduleSearch()
          })
          .onSubmit(() => {
            if (this.searchTimer >= 0) clearTimeout(this.searchTimer)
            const query = this.searchQuery.trim()
            this.resultsOpen = query.length > 0
            if (query.length > 0) this.runSearch(query)
          })
        if (this.searchQuery.length > 0) {
          Row() {
            Image($r('app.media.ic_close')).width(13).height(13)
              .supportSvg2(true).colorFilter(tintMatrixFor(this.c.sub))
          }
            .width(26).height(26).justifyContent(FlexAlign.Center)
            .onClick(() => { this.clearSearch() })
            .accessibilityText(I18n.t('map_search_clear'))
        }
        if (this.searchBusy()) {
          LoadingProgress().width(15).height(15).color(this.c.accent)
        }
        // 小型经纬度入口：紧跟在搜索输入框后，不额外占用一整行。
        Row() {
          Text(I18n.t('map_coord_toggle')).fontSize(10)
            .fontColor(this.coordOpen ? this.c.onAccent : this.c.sub)
        }
          .height(28).padding({ left: 7, right: 7 })
          .backgroundColor(this.coordOpen ? this.c.accent : this.c.soft)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('location-coord-toggle')
          .accessibilityText(I18n.t('map_coord_toggle'))
          .onClick(() => { this.toggleCoordinateInput() })
      }
        .width('100%').height(38).padding({ left: 10, right: 6 })
        .backgroundColor(this.c.input)
        .border({ width: 0.5, color: this.c.inputBorder })
        .borderRadius(UI_RADIUS_CONTROL)

      if (this.coordOpen) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(I18n.t('map_coord_wgs84')).fontSize(9).fontColor(this.c.tertiary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.c.soft)
              .borderRadius(3)
            Blank()
            this.coordModeChip('decimal', I18n.t('map_coord_decimal'))
            this.coordModeChip('dms', I18n.t('map_coord_dms'))
          }
            .width('100%')
          if (this.coordMode === 'dms') {
            this.dmsRow(true)
            this.dmsRow(false)
          } else {
            Row({ space: 4 }) {
              Text(I18n.t('map_coord_lat_short')).fontSize(9).fontColor(this.c.tertiary).width(26)
              TextInput({ text: this.coordLatText, placeholder: '0' })
                .layoutWeight(1).height(32).fontSize(12).type(InputType.NUMBER_DECIMAL)
                .backgroundColor(this.c.input).fontColor(this.c.text).placeholderColor(this.c.tertiary)
                .border({ width: 0.5, color: this.c.inputBorder }).borderRadius(UI_RADIUS_CONTROL)
                .id('location-coord-lat')
                .onChange((value: string) => { this.coordLatText = value; this.coordError = '' })
              Text('°').fontSize(12).fontColor(this.c.sub)
              Text(this.coordLatSouth ? 'S' : 'N')
                .fontSize(10).fontColor(this.c.text).width(26).height(32).textAlign(TextAlign.Center)
                .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
                .id('location-coord-lat-hemi')
                .onClick(() => { this.coordLatSouth = !this.coordLatSouth; this.coordError = '' })
            }
              .width('100%')
            Row({ space: 4 }) {
              Text(I18n.t('map_coord_lon_short')).fontSize(9).fontColor(this.c.tertiary).width(26)
              TextInput({ text: this.coordLonText, placeholder: '0' })
                .layoutWeight(1).height(32).fontSize(12).type(InputType.NUMBER_DECIMAL)
                .backgroundColor(this.c.input).fontColor(this.c.text).placeholderColor(this.c.tertiary)
                .border({ width: 0.5, color: this.c.inputBorder }).borderRadius(UI_RADIUS_CONTROL)
                .id('location-coord-lon')
                .onChange((value: string) => { this.coordLonText = value; this.coordError = '' })
              Text('°').fontSize(12).fontColor(this.c.sub)
              Text(this.coordLonWest ? 'W' : 'E')
                .fontSize(10).fontColor(this.c.text).width(26).height(32).textAlign(TextAlign.Center)
                .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
                .id('location-coord-lon-hemi')
                .onClick(() => { this.coordLonWest = !this.coordLonWest; this.coordError = '' })
            }
              .width('100%')
          }
          Row({ space: 8 }) {
            Text(this.coordError.length > 0 ? this.coordError :
              (this.coordMode === 'dms' ? I18n.t('map_coord_dms_hint') : I18n.t('map_coord_hint')))
              .fontSize(9).fontColor(this.coordError.length > 0 ? this.c.accent : this.c.tertiary)
              .layoutWeight(1).maxLines(3)
            Button(I18n.t('map_coord_apply'))
              .height(30).fontSize(12)
              .padding({ left: 14, right: 14 })
              .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
              .borderRadius(UI_RADIUS_CONTROL)
              .id('location-coord-apply')
              .onClick(() => { void this.applyCoordinateInput() })
          }
            .width('100%')
        }
          .width('100%')
          .padding({ top: 2 })
      }

      if (this.resultsOpen && this.searchQuery.trim().length > 0) {
        this.resultsPanel()
      }
    }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(28)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
      .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
  }

  @Builder
  topBar() {
    Row({ space: 8 }) {
      Row() {
        Image($r('app.media.ic_back')).width(18).height(18)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
      }
        .width(40).height(40).justifyContent(FlexAlign.Center)
        .backgroundColor(this.c.panelGlassStrong)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.onClose() })
        .accessibilityText(I18n.t('map_close'))
      Column({ space: 1 }) {
        Text(this.planetLabel(this.observerPlanet)).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.c.text).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.surfaceLabel()).fontSize(10).fontColor(this.c.sub)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }
        .layoutWeight(1).height(40).justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 14, right: 14 })
        .backgroundColor(this.c.panelGlassStrong)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_PILL)
    }
      .width('100%')
  }

  @Builder
  resultsPanel() {
    Scroll() {
      Column({ space: 4 }) {
        if (this.observerPlanet === 'Earth' && this.petalState === 'loading') {
          Row({ space: 8 }) {
            LoadingProgress().width(16).height(16).color(this.c.accent)
            Text(I18n.t('map_search_loading')).fontSize(11).fontColor(this.c.sub)
          }
            .width('100%').padding(8)
        }
        if (this.observerPlanet === 'Earth' && this.petalResults.length > 0) {
          Text(I18n.t('map_search_online_section')).fontSize(10).fontColor(this.c.tertiary)
            .width('100%').padding({ left: 4, top: 4, bottom: 2 })
          ForEach(this.petalResults, (item: MapApiSearchResult) => {
            Row({ space: 8 }) {
              Column() {
                Text(item.name).fontSize(12).fontColor(this.c.text).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                if (item.address.length > 0) {
                  Text(item.address).fontSize(10).fontColor(this.c.sub).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                }
              }
                .layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text(I18n.t('map_search_online_badge')).fontSize(8).fontColor(this.c.onAccent)
                .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                .backgroundColor(this.c.accent).borderRadius(3)
            }
              .width('100%').padding(8).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_CONTROL)
              .onClick(() => { this.chooseApiResult(item) })
          }, (item: MapApiSearchResult) =>
            item.mapLatitude.toString() + ',' + item.mapLongitude.toString() + item.name)
        }
        if (this.observerPlanet === 'Earth' && this.petalState === 'error') {
          Text(I18n.t('map_search_local_hint')).fontSize(9).fontColor(this.c.sub)
            .width('100%').padding({ left: 4, top: 2 })
        }
        if (this.locationStore.locSearchResults.length > 0) {
          Text(this.observerPlanet === 'Earth'
            ? I18n.t('map_search_offline_section')
            : I18n.t('map_search_offline_section') + ' · ' + this.planetLabel(this.observerPlanet))
            .fontSize(10).fontColor(this.c.tertiary)
            .width('100%').padding({ left: 4, top: 4, bottom: 2 })
          ForEach(this.locationStore.locSearchResults, (item: LocSearchItem) => {
            Row({ space: 8 }) {
              Column() {
                Text(item.displayName ?? item.name).fontSize(12).fontColor(this.c.text)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                Text(this.contextOf(item)).fontSize(10).fontColor(this.c.sub)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }
                .layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text(I18n.t('map_search_offline_badge')).fontSize(8).fontColor(this.c.text)
                .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                .backgroundColor(this.c.softStrong).borderRadius(3)
            }
              .width('100%').padding(8).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_CONTROL)
              .onClick(() => { this.chooseLocalResult(item) })
          }, (item: LocSearchItem) => item.name + item.lat.toString() + item.planet)
        }
        if (!this.searchBusy() && this.petalResults.length === 0 &&
          this.locationStore.locSearchResults.length === 0) {
          Text(I18n.t('map_search_no_results')).fontSize(11).fontColor(this.c.sub)
            .width('100%').padding(10)
        }
      }
        .width('100%').padding({ top: 4, bottom: 4 })
    }
      .width('100%')
      .constraintSize({ maxHeight: this.expandedLayout && !this.dialogMode ? 360 : 236 })
      .scrollBar(BarState.Off)
  }

  // 当前选点直接打开仿系统大弹窗；坐标与名称在点按时取自草稿点。
  private shareSelected(): void {
    const name = this.displaySelectedName()
    this.onShare(this.draftLat, this.draftLon, name)
  }

  @Builder
  actionCard() {
    Column({ space: 10 }) {
      // Tapping the selected place summary recenter-flies the camera back to the red pin,
      // replacing the duplicate recenter button that previously sat above GPS.
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Text(this.displaySelectedName())
            .fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(this.c.text).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          Text(this.pointDetailLine())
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
        .accessibilityText(I18n.t('map_view_selected'))
        .onClick(() => {
          this.layerMenuOpen = false
          this.recenter()
        })
      if (this.observerPlanet === 'Earth') {
        Row({ space: 8 }) {
          Button(I18n.t('loc_map_actions'))
            .fontSize(12).height(38)
            .layoutWeight(1)
            .padding({ left: 14, right: 14 })
            .backgroundColor(this.c.soft)
            .fontColor(this.c.text)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_CONTROL)
            .id('loc-open-map-selected')
            .onClick(() => { this.shareSelected() })
        }
          .width('100%')
      }
    }
      .width('100%').padding(14)
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(28)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
      .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
  }

  @Builder
  layerOption(type: string, label: string) {
    Row({ space: 6 }) {
      if (this.mapLayerType === type) {
        Image($r('app.media.ic_check')).width(12).height(12)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.c.accent))
      }
      Text(label).fontSize(11).fontColor(this.c.text)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
    }
      .width('100%').height(30).padding({ left: 8, right: 8 })
      .borderRadius(UI_RADIUS_CONTROL)
      .backgroundColor(this.mapLayerType === type ? this.c.softStrong : Color.Transparent)
      .onClick(() => { this.setMapLayerType(type) })
  }

  // Bottom-right floating tools: GPS locate (crosshair, Earth only) and map
  // layer switcher (online Petal only). Recentering on the red pin lives in
  // the selected-place card header so the corner never shows two location icons.
  @Builder
  mapSideTools() {
    Row({ space: 8 }) {
      if (this.observerPlanet === 'Earth' && this.stargazingHeatmapOn && this.nightWindowWeatherPort !== undefined) {
        Row({ space: 6 }) {
          Text('差').fontSize(9.5).fontColor('#FF7A59').fontWeight(FontWeight.Medium)
          Row()
            .width(46).height(6).borderRadius(3)
            .linearGradient({
              direction: GradientDirection.Right,
              colors: [['#D8432E', 0.0], ['#E8892B', 0.25], ['#D9B62B', 0.5], ['#A8C256', 0.75], ['#4CAF50', 1.0]]
            })
          Text('极佳').fontSize(9.5).fontColor('#4CD995').fontWeight(FontWeight.Medium)
          if (this.heatmapModeLabel.length > 0) {
            Text('· ' + this.heatmapModeLabel)
              .fontSize(9.5)
              .fontColor(this.c.sub)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.c.panelGlassStrong)
          .backdropBlur(22)
          .border({ width: 0.5, color: this.c.border })
          .borderRadius(UI_RADIUS_PILL)
          .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
      }
      Blank().hitTestBehavior(HitTestMode.None)
      Column({ space: 8 }) {
        if (this.layerMenuOpen && this.mapLayerAvailable()) {
          Column({ space: 2 }) {
            Text(I18n.t('map_layer_title')).fontSize(10).fontColor(this.c.sub)
              .width('100%').padding({ left: 8, top: 2, bottom: 2 })
            this.layerOption('standard', I18n.t('map_layer_standard'))
            this.layerOption('terrain', I18n.t('map_layer_terrain'))
            this.layerOption('satellite', I18n.t('map_layer_satellite'))
          }
            .width(136).padding(6)
            .backgroundColor(this.c.panelGlassStrong)
            .backdropBlur(26)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_CONTROL)
            .shadow({ radius: 20, color: this.c.shadowSoft, offsetX: 0, offsetY: 8 })
        }
        if (this.observerPlanet === 'Earth' && this.nightWindowWeatherPort !== undefined) {
          Row({ space: 5 }) {
            if (this.heatmapBusy) {
              LoadingProgress().width(13).height(13).color(this.c.accent)
            } else {
              Row()
                .width(8).height(8).borderRadius(4)
                .backgroundColor(this.stargazingHeatmapOn ? '#4CD995' : this.c.tertiary)
            }
            Text('观星图')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.stargazingHeatmapOn ? this.c.accent : this.c.text)
          }
            .height(34)
            .padding({ left: 10, right: 10 })
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.panelGlassStrong)
            .backdropBlur(22)
            .border({ width: this.stargazingHeatmapOn ? 1 : 0.5, color: this.stargazingHeatmapOn ? this.c.accent : this.c.border })
            .borderRadius(UI_RADIUS_PILL)
            .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.toggleStargazingHeatmap() })
            .accessibilityText('观星指数热力图')
        }
        if (this.observerPlanet === 'Earth') {
          Row() {
            if (this.gpsBusy) {
              LoadingProgress().width(18).height(18).color(this.c.sub)
            } else {
              Image($r('app.media.ic_recenter')).width(18).height(18)
                .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
            }
          }
            .width(40).height(40).justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.panelGlassStrong)
            .backdropBlur(22)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_PILL)
            .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .opacity(this.gpsBusy ? 0.6 : 1)
            .onClick(() => {
              if (!this.gpsBusy) {
                this.layerMenuOpen = false
                this.useGps()
              }
            })
            .accessibilityText(I18n.t('map_gps_locate'))
        }
        if (this.mapLayerAvailable()) {
          Row() {
            Image($r('app.media.ic_layers')).width(18).height(18)
              .supportSvg2(true)
              .colorFilter(tintMatrixFor(this.mapLayerType === 'standard' ? this.c.text : this.c.accent))
          }
            .width(40).height(40).justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.panelGlassStrong)
            .backdropBlur(22)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_PILL)
            .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.layerMenuOpen = !this.layerMenuOpen })
            .accessibilityText(I18n.t('map_layer_title'))
        }
        if (this.gpsMessage.length > 0) {
          Text(this.gpsMessage).fontSize(9).fontColor(this.c.sub)
            .width(160).maxLines(2).textAlign(TextAlign.End)
        }
      }
        .alignItems(HorizontalAlign.End)
    }
      .width('100%').margin({ bottom: 14 })
      .alignItems(VerticalAlign.Bottom)
      .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  loadingLayer() {
    Stack() {
      Row({ space: 8 }) {
        LoadingProgress().width(18).height(18).color(this.c.sub)
        Text(I18n.t('map_loading')).fontSize(11).fontColor(this.c.sub)
      }
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(this.c.panelGlassStrong)
        .borderRadius(UI_RADIUS_PILL)
    }
      .width('100%').height('100%')
      .alignContent(Alignment.Center)
      .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  mapUnavailableLayer() {
    Column() {
      this.topBar()
      Blank()
      Column({ space: 10 }) {
        Text(I18n.t('map_unavailable_title')).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.c.text).textAlign(TextAlign.Center).width('100%')
        Text(this.mapErrorText).fontSize(11).fontColor(this.c.sub)
          .textAlign(TextAlign.Center).width('100%')
        Text(I18n.t('map_unavailable_hint')).fontSize(10).fontColor(this.c.tertiary)
          .textAlign(TextAlign.Center).width('100%')
        Button(I18n.t('map_retry')).fontSize(12).margin({ top: 4 })
          .onClick(() => { this.retryMap() })
      }
        .width('100%').padding(16)
        .backgroundColor(this.c.panelGlassStrong)
        .border({ width: 1, color: this.c.border })
        .borderRadius(UI_RADIUS_CONTROL)
      Blank()
    }
      .width('100%').height('100%')
      .padding({ left: 16, right: 16, top: this.safeTop(), bottom: this.safeBottom() })
  }

  @Builder
  phoneOverlay() {
    Column() {
      this.floatingHeaderCard()
      Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
      this.mapSideTools()
      this.actionCard()
    }
      .width('100%').height('100%')
      .padding({ left: 12, right: 12, top: this.safeTop(), bottom: this.safeBottom() })
      .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  tabletOverlay() {
    // Floating corner cards directly over the full-bleed 3D globe:
    //   - Top-left: compact header + search card (expands only when searching)
    //   - Bottom-left: selected point & single-row action card
    //   - Bottom-right: floating recenter / GPS / layer map tools
    Row() {
      Column() {
        this.floatingHeaderCard()
        Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
        this.actionCard()
      }
        .width(this.sidePanelWidth()).height('100%')
        .padding({ left: 18, top: this.safeTop() + 14, bottom: this.safeBottom() + 14 })
        .hitTestBehavior(HitTestMode.Transparent)

      Stack({ alignContent: Alignment.BottomEnd }) {
        Column() {
          this.mapSideTools()
        }
          .padding({ right: 18, bottom: this.safeBottom() })
          .hitTestBehavior(HitTestMode.Transparent)
      }
        .layoutWeight(1).height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
    }
      .width('100%').height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.mapLayer()
      // Red night-mode wash over every map surface (Petal, local globe,
      // non-Earth globe). Chrome is above it, so buttons keep their theme
      // colors and the map still receives every gesture.
      if (this.c.isNight && !this.mapFailed) {
        Row()
          .width('100%').height('100%')
          .backgroundColor(this.c.mapNightTint)
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.mapFailed) {
        this.mapUnavailableLayer()
      } else {
        if (this.expandedLayout && !this.dialogMode) {
          this.tabletOverlay()
        } else {
          this.phoneOverlay()
        }
        if (this.loading) {
          this.loadingLayer()
        }
      }
    }
      .width('100%').height('100%')
      .backgroundColor(this.c.mediaCard)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width = Number(newArea.width)
        const height = Number(newArea.height)
        if (width > 0) this.measuredWidth = width
        if (height > 0) this.measuredHeight = height
        this.applyMapPadding()
      })
      .onAxisEvent((event: AxisEvent) => {
        if (!this.mapReady || !this.controller) return
        if (event.action === AxisAction.CANCEL || event.action === AxisAction.END) return
        const vertical = event.getVerticalAxisValue()
        if (!Number.isFinite(vertical) || Math.abs(vertical) < 0.01) return
        try {
          const cam = this.controller.getCameraPosition()
          const baseZoom = Number.isFinite(cam.zoom) ? cam.zoom : this.initialZoomValue
          const step = Math.max(-1.2, Math.min(1.2, -vertical * 0.035))
          const nextZoom = Math.max(2, Math.min(this.maxZoom(), baseZoom + step))
          if (Math.abs(nextZoom - baseZoom) >= 0.01) {
            this.controller.moveCamera(map.newCameraPosition({ target: cam.target, zoom: nextZoom }))
          }
        } catch (_error) {
          // Ignore transient camera errors.
        }
      })
  }
}
