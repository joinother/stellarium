import { curves, Theme } from '@kit.ArkUI'
import { abilityAccessCtrl, bundleManager } from '@kit.AbilityKit'
import { geoLocationManager } from '@kit.LocationKit'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { connection } from '@kit.NetworkKit'
import { AsyncCallback, BusinessError } from '@ohos.base'
import { I18n } from '../../pages/I18n'
import { inverseMapPoint, MapPoint } from '../../pages/MapCoordinate'
import { LivePlaceMatch } from '../../state/LocationStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// Interactive inline terrain map inside the Location panel.
//
// Users can freely pan & zoom right inside the card:
//   - A sleek center-fixed pin lifts while dragging and springs down on release;
//   - While dragging, the map resolves the live place name offline (<0.1ms) and
//     streams throttled coordinate previews to Stellarium so the background sky
//     moves smoothly in real time;
//   - On cameraIdle, the pin drops, commits the exact WGS84 position, and
//     optionally refines the local admin name once via reverse geocoding;
//   - The top-right fullscreen button opens the full-screen 3D globe picker.
const PREVIEW_DEFAULT_ZOOM: number = 5.5
const PREVIEW_MIN_ZOOM: number = 2
const PREVIEW_MAX_ZOOM: number = 16
const MAP_LOAD_TIMEOUT_MS: number = 12000
const DRAG_PREVIEW_THROTTLE_MS: number = 55

function isLikelyMainlandChina(lat: number, lon: number): boolean {
  return lat >= 18.0 && lat <= 54.0 && lon >= 73.0 && lon <= 136.0
}

@Component
export struct LocationOverviewCard {
  @Prop @Watch('onInputChanged') planet: string = 'Earth'
  @Prop @Watch('onInputChanged') latitude: number = 0
  @Prop @Watch('onInputChanged') longitude: number = 0
  @Prop @Watch('onInputChanged') texture: string = ''
  @Prop @Watch('onInputChanged') onlineAllowed: boolean = false
  // True while the full-screen picker is open: unmount the panel map so two
  // native map surfaces are never alive at the same time.
  @Prop @Watch('onInputChanged') suspended: boolean = false
  @Prop @Watch('onInputChanged') source: string = 'named'
  @Prop previewHeight: number = 250
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private measuredWidth: number = 320
  @State private mapStarted: boolean = false
  @State private mapReady: boolean = false
  @State private mapFailed: boolean = false
  @State private pinLifted: boolean = false
  @State private livePlaceLabel: string = ''
  @State private isGlobePhase: boolean = false
  onOpen: () => void = () => {}
  describePoint: (latitude: number, longitude: number, planet: string) => LivePlaceMatch =
    (latitude: number, longitude: number, _planet: string): LivePlaceMatch => ({
      found: false,
      rawName: '',
      displayName: latitude.toFixed(2) + ', ' + longitude.toFixed(2),
      countryName: '',
      label: latitude.toFixed(2) + ', ' + longitude.toFixed(2),
      altitude: 0,
      distanceKm: Number.MAX_VALUE
    })
  onDragPreview: (latitude: number, longitude: number, altitude: number, rawName: string, displayLabel: string) => void =
    () => {}
  onDragCommit: (latitude: number, longitude: number, altitude: number, rawName: string, displayLabel: string,
    onRefinedLabel: (refined: string) => void) => void = () => {}
  onMapInteracting: (interacting: boolean) => void = () => {}

  private controller?: map.MapComponentController
  private themeNight: boolean = false
  private lastModeKey: string = ''
  private timeoutId: number = -1
  private syncSeq: number = 0
  private syncTimerId: number = -1
  private currentZoom: number = PREVIEW_DEFAULT_ZOOM
  private userDragging: boolean = false
  private programmaticMove: boolean = false
  private programmaticResetTimerId: number = -1
  private lastDragPreviewMs: number = 0
  private dragCommitSeq: number = 0
  private hasUserCommit: boolean = false
  private lastUserCommitLat: number = 0
  private lastUserCommitLon: number = 0
  private interactingReported: boolean = false

  private options: mapCommon.MapOptions = {
    position: { target: { latitude: 0, longitude: 0 }, zoom: PREVIEW_DEFAULT_ZOOM },
    mapType: mapCommon.MapType.STANDARD,
    sphereEnabled: true,
    minZoom: PREVIEW_MIN_ZOOM,
    maxZoom: PREVIEW_MAX_ZOOM,
    scrollGesturesEnabled: true,
    zoomGesturesEnabled: true,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    zoomControlsEnabled: false,
    compassControlsEnabled: false,
    myLocationControlsEnabled: false,
    scaleControlsEnabled: false
  }

  private callback: AsyncCallback<map.MapComponentController> = (error: BusinessError,
    controller: map.MapComponentController): void => {
    if (error) {
      this.onMapError()
      return
    }
    if (!this.mapStarted) return
    this.controller = controller
    const events = controller.getEventManager()
    events.on('mapLoad', () => { void this.onMapLoad() })
    events.on('error', (_error: BusinessError) => { this.onMapError() })
    events.on('cameraMoveStart', (reason: number) => { this.handleCameraMoveStart(reason) })
    events.on('cameraMove', () => { this.handleCameraMove() })
    events.on('cameraChange', (position: mapCommon.LatLng) => { this.handleCameraChange(position) })
    events.on('cameraIdle', () => { this.handleCameraIdle() })
  }

  onWillApplyTheme(theme: Theme): void {
    const next = slotsFromTheme(theme)
    const nightChanged = next.isNight !== this.c.isNight
    this.c = next
    this.themeNight = next.isNight
    this.options.dayNightMode = next.isNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
    if (nightChanged) this.applyMapNightMode()
  }

  aboutToAppear(): void {
    this.lastModeKey = this.modeKey()
    this.refreshLivePlaceLabel(this.latitude, this.longitude)
    this.prepareMap()
  }

  aboutToDisappear(): void {
    this.clearTimeout()
    this.clearProgrammaticResetTimer()
    if (this.syncTimerId >= 0) {
      clearTimeout(this.syncTimerId)
      this.syncTimerId = -1
    }
    this.syncSeq += 1
    this.dragCommitSeq += 1
    this.userDragging = false
    this.pinLifted = false
    this.programmaticMove = false
    this.mapStarted = false
    try {
      this.controller?.setMyLocationEnabled(false)
    } catch (_error) {
      // Ignore if map controller was already torn down.
    }
    this.controller = undefined
    this.setInteracting(false)
  }

  private setInteracting(active: boolean): void {
    if (this.interactingReported === active) return
    this.interactingReported = active
    this.onMapInteracting(active)
  }

  private clearProgrammaticResetTimer(): void {
    if (this.programmaticResetTimerId >= 0) {
      clearTimeout(this.programmaticResetTimerId)
      this.programmaticResetTimerId = -1
    }
  }

  private markProgrammaticMove(): void {
    this.programmaticMove = true
    this.clearProgrammaticResetTimer()
    // Fallback reset in case MapKit skips cameraIdle for a no-op moveCamera.
    this.programmaticResetTimerId = setTimeout(() => {
      this.programmaticResetTimerId = -1
      this.programmaticMove = false
    }, 650)
  }

  private refreshLivePlaceLabel(latitude: number, longitude: number): LivePlaceMatch {
    const match = this.describePoint(latitude, longitude, this.planet)
    this.livePlaceLabel = match.label
    return match
  }

  private onInputChanged(): void {
    const key = this.modeKey()
    if (key !== this.lastModeKey) {
      this.lastModeKey = key
      this.userDragging = false
      this.pinLifted = false
      this.hasUserCommit = false
      this.refreshLivePlaceLabel(this.latitude, this.longitude)
      this.prepareMap()
      return
    }
    if (this.userDragging) {
      return
    }
    if (this.hasUserCommit &&
      Math.abs(this.latitude - this.lastUserCommitLat) < 0.001 &&
      Math.abs(this.longitude - this.lastUserCommitLon) < 0.001) {
      this.hasUserCommit = false
      return
    }
    this.hasUserCommit = false
    this.refreshLivePlaceLabel(this.latitude, this.longitude)
    // 离线/弱网超时失败后，不再随每次坐标更新反复重建 MapComponent（避免持续转圈 12 秒）。
    if (this.mapFailed) {
      return
    }
    if (this.mapReady) {
      this.scheduleSync()
    }
  }

  // 合并同一事件循环内的 lat/lon/source 多属性变更，避免并发多次 rectifyCoordinate 与 moveCamera。
  private scheduleSync(): void {
    if (this.syncTimerId >= 0) {
      clearTimeout(this.syncTimerId)
    }
    this.syncTimerId = setTimeout(() => {
      this.syncTimerId = -1
      void this.syncPoint()
    }, 16)
  }

  private hasNetwork(): boolean {
    try {
      return connection.hasDefaultNetSync()
    } catch (_error) {
      return true
    }
  }

  private onlineMode(): boolean {
    return this.planet === 'Earth' && this.onlineAllowed && !this.suspended && this.hasNetwork()
  }

  private modeKey(): string {
    return this.planet + '|' + (this.onlineAllowed ? '1' : '0') + '|' + (this.suspended ? '1' : '0')
  }

  private clearTimeout(): void {
    if (this.timeoutId >= 0) {
      clearTimeout(this.timeoutId)
      this.timeoutId = -1
    }
  }

  private prepareMap(): void {
    this.clearTimeout()
    this.clearProgrammaticResetTimer()
    this.mapReady = false
    this.mapFailed = false
    this.userDragging = false
    this.pinLifted = false
    this.programmaticMove = false
    this.controller = undefined
    this.currentZoom = PREVIEW_DEFAULT_ZOOM
    this.options.position = {
      target: { latitude: this.latitude, longitude: this.longitude },
      zoom: PREVIEW_DEFAULT_ZOOM
    }
    this.options.dayNightMode = this.themeNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO
    if (!this.onlineMode()) {
      this.mapStarted = false
      return
    }
    this.mapStarted = true
    this.timeoutId = setTimeout(() => {
      if (this.mapReady) return
      this.mapFailed = true
      this.mapStarted = false
      this.controller = undefined
    }, MAP_LOAD_TIMEOUT_MS)
  }

  private async onMapLoad(): Promise<void> {
    if (!this.mapStarted) return
    this.clearTimeout()
    this.mapFailed = false
    this.applyMapNightMode()
    // 先完成国内 GCJ02 纠偏与移镜，再显露地图，避免打开瞬间从 WGS84 闪跳到 GCJ02。
    await this.syncPoint(true)
    if (!this.mapStarted) return
    this.refreshLivePlaceLabel(this.latitude, this.longitude)
    this.mapReady = true
    void this.enableMyLocationBlueDot()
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

  // 若用户已授予位置权限，则在地球小地图上开启华为地图原生「我的位置」蓝点（绝不弹权限框，也不抢镜头）。
  private async enableMyLocationBlueDot(): Promise<void> {
    if (this.planet !== 'Earth' || !this.mapStarted || !this.hasGrantedLocationPermission()) return
    const controller = this.controller
    if (!controller) return
    try {
      await controller.setMyLocationStyle({
        displayType: mapCommon.MyLocationDisplayType.TRACK_ROTATE
      })
      controller.setMyLocationEnabled(true)
      try {
        controller.setMyLocationControlsEnabled(false)
      } catch (_ctrlErr) {
        // Optional control toggle.
      }
    } catch (_error) {
      try {
        controller.setMyLocationEnabled(true)
        controller.setMyLocationControlsEnabled(false)
      } catch (_fallbackErr) {
        return
      }
    }
    try {
      if (!geoLocationManager.isLocationEnabled()) return
      try {
        const lastLoc = geoLocationManager.getLastLocation()
        if (this.mapStarted && this.controller === controller &&
          Number.isFinite(lastLoc.latitude) && Number.isFinite(lastLoc.longitude)) {
          controller.setMyLocation(lastLoc)
        }
      } catch (_lastErr) {
        // No cached fix yet; fall through to quick single fix.
      }
      const freshLoc = await geoLocationManager.getCurrentLocation({
        locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED,
        locatingTimeoutMs: 5000
      })
      if (this.mapStarted && this.controller === controller &&
        Number.isFinite(freshLoc.latitude) && Number.isFinite(freshLoc.longitude)) {
        controller.setMyLocation(freshLoc)
      }
    } catch (_locErr) {
      // Keep native my-location layer enabled even if single fix times out.
    }
  }

  private onMapError(): void {
    if (!this.mapStarted) return
    this.clearTimeout()
    this.clearProgrammaticResetTimer()
    this.mapReady = false
    this.mapFailed = true
    this.mapStarted = false
    this.userDragging = false
    this.pinLifted = false
    this.controller = undefined
  }

  private applyMapNightMode(): void {
    const controller = this.controller
    if (!controller) return
    try {
      if (typeof controller.setDayNightMode !== 'function') return
      controller.setDayNightMode(this.themeNight ? mapCommon.DayNightMode.NIGHT : mapCommon.DayNightMode.AUTO)
    } catch (_error) {
      // Keep the current style.
    }
  }

  // WGS84 -> 地图显示坐标系（国内自动叠加 GCJ02 偏移，海外保持 WGS84）。
  private async toMapCoordinate(latitude: number, longitude: number): Promise<mapCommon.LatLng> {
    const point: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
    if (this.planet !== 'Earth') return point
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

  // 拖动过程中的快速同步反算（无异步等待，保证星图与实时地名零卡顿跟随）。
  private fastMapToWgs84(position: mapCommon.LatLng): mapCommon.LatLng {
    if (this.planet !== 'Earth' || !isLikelyMainlandChina(position.latitude, position.longitude)) {
      return position
    }
    try {
      const candidate: MapPoint = inverseMapPoint(position, (point: MapPoint): MapPoint =>
        map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, point))
      return { latitude: candidate.latitude, longitude: candidate.longitude }
    } catch (_error) {
      return position
    }
  }

  // 拖动结束后的精确反算（经 rectifyCoordinate 校验，准确区分国内 GCJ02 与海外 WGS84）。
  private async toWgs84(position: mapCommon.LatLng): Promise<mapCommon.LatLng> {
    if (this.planet !== 'Earth') return position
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
        return { latitude: candidate.latitude, longitude: candidate.longitude }
      }
    } catch (_error) {
      // Fall through to the raw coordinate.
    }
    return position
  }

  private async syncPoint(allowBeforeReady: boolean = false): Promise<void> {
    if (!this.mapStarted || (!this.mapReady && !allowBeforeReady)) return
    if (this.userDragging) return
    const controller = this.controller
    if (!controller) return
    const seq = ++this.syncSeq
    const point = await this.toMapCoordinate(this.latitude, this.longitude)
    if (seq !== this.syncSeq || !this.mapStarted || this.controller !== controller || this.userDragging) return
    try {
      const targetZoom = allowBeforeReady ? PREVIEW_DEFAULT_ZOOM : this.currentZoom
      this.markProgrammaticMove()
      controller.moveCamera(map.newCameraPosition({ target: point, zoom: targetZoom }))
    } catch (_error) {
      this.programmaticMove = false
      this.clearProgrammaticResetTimer()
    }
    this.applyMapNightMode()
  }

  private handleCameraMoveStart(reason: number): void {
    if (!this.mapReady) return
    // reason 1 = user gesture, 2 = gesture inertia/control animation, 3 = developer moveCamera
    if (reason === 1 || reason === 2) {
      this.programmaticMove = false
      this.clearProgrammaticResetTimer()
      this.dragCommitSeq += 1
      this.userDragging = true
      this.pinLifted = true
    }
  }

  private handleCameraMove(): void {
    if (!this.mapReady || this.programmaticMove) return
    const controller = this.controller
    if (!controller) return
    try {
      const cam = controller.getCameraPosition()
      if (Number.isFinite(cam.zoom)) {
        this.currentZoom = cam.zoom
        this.isGlobePhase = cam.zoom < 4.0
      }
      this.processLiveDragTarget(cam.target)
    } catch (_error) {
      // Ignore transient camera read failures.
    }
  }

  private handleCameraChange(position: mapCommon.LatLng): void {
    if (!this.mapReady || this.programmaticMove) return
    this.processLiveDragTarget(position)
  }

  private processLiveDragTarget(rawTarget: mapCommon.LatLng): void {
    if (!Number.isFinite(rawTarget.latitude) || !Number.isFinite(rawTarget.longitude)) return
    if (!this.userDragging) {
      this.dragCommitSeq += 1
      this.userDragging = true
      this.pinLifted = true
    }
    const clampedLat = Math.max(-85, Math.min(85, rawTarget.latitude))
    let wrappedLon = rawTarget.longitude
    while (wrappedLon > 180) wrappedLon -= 360
    while (wrappedLon < -180) wrappedLon += 360
    const wgs = this.fastMapToWgs84({ latitude: clampedLat, longitude: wrappedLon })
    const match = this.refreshLivePlaceLabel(wgs.latitude, wgs.longitude)

    const now = Date.now()
    if (now - this.lastDragPreviewMs >= DRAG_PREVIEW_THROTTLE_MS) {
      this.lastDragPreviewMs = now
      this.onDragPreview(wgs.latitude, wgs.longitude, match.altitude, match.rawName, match.label)
    }
  }

  private handleCameraIdle(): void {
    if (!this.mapReady) return
    if (this.programmaticMove) {
      this.programmaticMove = false
      this.clearProgrammaticResetTimer()
      return
    }
    if (!this.userDragging) return
    this.userDragging = false
    this.pinLifted = false
    const controller = this.controller
    if (!controller) return
    try {
      const cam = controller.getCameraPosition()
      if (Number.isFinite(cam.zoom)) {
        this.currentZoom = cam.zoom
        this.isGlobePhase = cam.zoom < 4.0
      }
      void this.finalizeUserDrag(cam.target)
    } catch (_error) {
      // Ignore if map was torn down mid-gesture.
    }
  }

  private async finalizeUserDrag(rawTarget: mapCommon.LatLng): Promise<void> {
    if (!Number.isFinite(rawTarget.latitude) || !Number.isFinite(rawTarget.longitude)) return
    const commitSeq = ++this.dragCommitSeq
    const clampedLat = Math.max(-85, Math.min(85, rawTarget.latitude))
    let wrappedLon = rawTarget.longitude
    while (wrappedLon > 180) wrappedLon -= 360
    while (wrappedLon < -180) wrappedLon += 360
    const wgs = await this.toWgs84({ latitude: clampedLat, longitude: wrappedLon })
    if (commitSeq !== this.dragCommitSeq || this.userDragging || !this.mapStarted) return
    const match = this.refreshLivePlaceLabel(wgs.latitude, wgs.longitude)
    this.hasUserCommit = true
    this.lastUserCommitLat = wgs.latitude
    this.lastUserCommitLon = wgs.longitude
    this.onDragCommit(wgs.latitude, wgs.longitude, match.altitude, match.rawName, match.label,
      (refined: string) => {
        if (commitSeq === this.dragCommitSeq && !this.userDragging && refined.length > 0) {
          this.livePlaceLabel = refined
        }
      })
  }

  private zoomByDelta(deltaZoom: number): void {
    const controller = this.controller
    if (!controller || !this.mapReady) return
    try {
      const cam = controller.getCameraPosition()
      const baseZoom = Number.isFinite(cam.zoom) ? cam.zoom : this.currentZoom
      const nextZoom = Math.max(PREVIEW_MIN_ZOOM, Math.min(PREVIEW_MAX_ZOOM, baseZoom + deltaZoom))
      if (Math.abs(nextZoom - baseZoom) < 0.01) return
      this.currentZoom = nextZoom
      this.isGlobePhase = nextZoom < 4.0
      this.markProgrammaticMove()
      controller.moveCamera(map.newCameraPosition({ target: cam.target, zoom: nextZoom }))
    } catch (_error) {
      this.programmaticMove = false
      this.clearProgrammaticResetTimer()
    }
  }

  private handleAxisZoom(event: AxisEvent): void {
    if (!this.mapReady) return
    if (event.action === AxisAction.CANCEL || event.action === AxisAction.END) return
    const vertical = event.getVerticalAxisValue()
    if (!Number.isFinite(vertical) || Math.abs(vertical) < 0.01) return
    // Positive vertical scroll (wheel down / trackpad pinch-out) zooms out toward 3D globe.
    const step = Math.max(-1.2, Math.min(1.2, -vertical * 0.035))
    this.zoomByDelta(step)
  }

  private badgeText(): ResourceStr {
    if (this.mapReady) {
      if (this.isGlobePhase) return I18n.isChineseLanguage() ? '3D 地球' : '3D Globe'
      return I18n.t('map_surface_online')
    }
    if (this.planet === 'Earth') return I18n.t('map_preview_offline')
    return I18n.t('map_preview_planet')
  }

  private pinLeft(): number {
    const w = this.measuredWidth > 0 ? this.measuredWidth : 320
    const x = (this.longitude + 180) / 360 * w - 11
    return Math.max(0, Math.min(w - 22, Math.round(x)))
  }

  private pinTop(): number {
    const y = (90 - this.latitude) / 180 * this.previewHeight - 29
    return Math.max(0, Math.min(this.previewHeight - 29, Math.round(y)))
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // Coordinate-grid backdrop stays underneath Petal Map while it loads or when offline,
      // avoiding any uncertified offline world-map raster.
      if (this.planet === 'Earth') {
        Stack({ alignContent: Alignment.Center }) {
          Row().width('100%').height('100%').backgroundColor(this.c.bg)
          Row().width('100%').height(0.5).backgroundColor(this.c.border)
          Column().width(0.5).height('100%').backgroundColor(this.c.border)
        }
          .width('100%').height('100%')
          .hitTestBehavior(HitTestMode.None)
      } else if (this.texture.length > 0) {
        Image($rawfile('stellarium/textures/' + this.texture))
          .width('100%').height('100%').objectFit(ImageFit.Fill)
          .sourceSize({ width: 1240, height: 620 })
          .hitTestBehavior(HitTestMode.None)
      } else {
        Text(I18n.t('m_planet_map_unavailable')).fontSize(12).fontColor(this.c.sub)
          .width('76%').textAlign(TextAlign.Center)
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.mapStarted && !this.mapFailed) {
        MapComponent({ mapOptions: this.options, mapCallback: this.callback })
          .width('100%').height('100%')
      }
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(this.mapReady ? this.c.mapNightTint : this.c.nightMask)
        .hitTestBehavior(HitTestMode.None)

      // Center-fixed interactive pin for live Petal Map dragging:
      // lifts while dragging and drops onto the exact center target dot when released.
      if (this.mapReady) {
        Stack({ alignContent: Alignment.Center }) {
          // Ground shadow under the pin tip
          Row()
            .width(this.pinLifted ? 6 : 10)
            .height(this.pinLifted ? 2.5 : 4)
            .borderRadius(4)
            .backgroundColor('#000000')
            .opacity(this.pinLifted ? 0.22 : 0.42)
            .animation({ duration: 180, curve: Curve.EaseOut })
          // Precision target dot visible while pin is lifted during drag
          Row()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.source === 'gps' ? '#1E88E5' : '#E53935')
            .opacity(this.pinLifted ? 0.92 : 0.0)
            .animation({ duration: 140, curve: Curve.EaseOut })
          // Compact center pin (22 x 29 vp; bottom tip sits exactly on center when y = -14.5)
          Image(this.source === 'gps' ? $r('app.media.ic_map_pin_blue') : $r('app.media.ic_map_pin_red'))
            .width(22)
            .height(29)
            .objectFit(ImageFit.Contain)
            .translate({ x: 0, y: this.pinLifted ? -23.5 : -14.5 })
            .scale({ x: this.pinLifted ? 1.08 : 1.0, y: this.pinLifted ? 1.08 : 1.0 })
            .animation({
              duration: this.pinLifted ? 140 : 280,
              curve: this.pinLifted ? Curve.EaseOut : curves.springMotion(0.30, 0.70)
            })
        }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      } else {
        // Offline / non-Earth graticule labels & compact pin; tap opens full-screen picker.
        Text('N').fontSize(10).fontColor(this.c.sub).position({ x: 6, y: 4 })
          .hitTestBehavior(HitTestMode.None)
        Text('S').fontSize(10).fontColor(this.c.sub).position({ x: 6, y: this.previewHeight - 16 })
          .hitTestBehavior(HitTestMode.None)
        Text('90°W').fontSize(10).fontColor(this.c.tertiary)
          .position({ x: 4, y: Math.round(this.previewHeight / 2) - 4 })
          .hitTestBehavior(HitTestMode.None)
        Text('90°E').fontSize(10).fontColor(this.c.tertiary)
          .position({ x: Math.max(40, this.measuredWidth - 32), y: Math.round(this.previewHeight / 2) - 4 })
          .hitTestBehavior(HitTestMode.None)
        Image(this.source === 'gps' ? $r('app.media.ic_map_pin_blue') : $r('app.media.ic_map_pin_red'))
          .width(22).height(29)
          .position({ x: this.pinLeft(), y: this.pinTop() })
          .hitTestBehavior(HitTestMode.None)
        Row()
          .width('100%').height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => { this.onOpen() })
      }

      // Top-left map mode badge
      Text(this.badgeText())
        .fontSize(10).fontColor(this.c.text)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .backgroundColor(this.c.panelGlassStrong)
        .borderRadius(UI_RADIUS_PILL)
        .position({ x: 8, y: 8 })
        .hitTestBehavior(HitTestMode.None)

      // Bottom-center live place name pill (updates continuously while dragging!)
      if (this.mapReady && this.livePlaceLabel.length > 0) {
        Stack({ alignContent: Alignment.Bottom }) {
          Row({ space: 5 }) {
            if (this.pinLifted) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.c.accent)
            }
            Text(this.livePlaceLabel)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(120, this.measuredWidth - 44) })
          }
            .alignItems(VerticalAlign.Center)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .backgroundColor(this.c.panelGlassStrong)
            .border({ width: 0.5, color: this.pinLifted ? this.c.accent : this.c.border })
            .borderRadius(UI_RADIUS_PILL)
            .margin({ bottom: 8 })
        }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      }

      if (this.mapStarted && !this.mapReady && !this.mapFailed) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Row() {
            LoadingProgress().width(14).height(14).color(this.c.sub)
          }
            .width(24).height(24).justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.panelGlassStrong)
            .borderRadius(UI_RADIUS_PILL)
            .margin({ right: 8, bottom: 8 })
        }
          .width('100%').height('100%')
          .hitTestBehavior(HitTestMode.None)
      }

      // Top-right fullscreen button + compact +/- zoom pill (so users can effortlessly
      // pull back to the 3D Earth globe or zoom into cities on touch or PC).
      Stack({ alignContent: Alignment.TopEnd }) {
        Column({ space: 6 }) {
          Row() {
            Image($r('app.media.ic_fullscreen')).width(15).height(15)
              .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
          }
            .width(30).height(30)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.c.panelGlassStrong)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_CONTROL)
            .accessibilityText(I18n.t('map_open_fullscreen'))
            .onClick(() => { this.onOpen() })
          if (this.mapReady) {
            Column() {
              Row() {
                Text('+').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.c.text)
              }
                .width(30).height(26).justifyContent(FlexAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.zoomByDelta(1.2) })
              Row().width(18).height(0.5).backgroundColor(this.c.border)
              Row() {
                Text('−').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.c.text)
              }
                .width(30).height(26).justifyContent(FlexAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.zoomByDelta(-1.2) })
            }
              .width(30)
              .backgroundColor(this.c.panelGlassStrong)
              .border({ width: 0.5, color: this.c.border })
              .borderRadius(UI_RADIUS_CONTROL)
          }
        }
          .margin({ top: 8, right: 8 })
      }
        .width('100%').height('100%')
        .zIndex(4)
        .hitTestBehavior(HitTestMode.Transparent)
    }
      .width('100%')
      .height(this.previewHeight)
      .clip(true)
      .backgroundColor(this.c.mediaCard)
      .border({ width: 1, color: this.c.border })
      .borderRadius(UI_RADIUS_CONTROL)
      .margin({ top: 10 })
      .id('observer-planet-map')
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const w = Number(newVal.width)
        if (Number.isFinite(w) && w > 40 && Math.abs(w - this.measuredWidth) > 0.5) {
          this.measuredWidth = w
        }
      })
      .onAxisEvent((event: AxisEvent) => {
        this.handleAxisZoom(event)
      })
      .onTouch((event: TouchEvent) => {
        if (!this.mapReady) return
        if (event.type === TouchType.Down) {
          this.setInteracting(true)
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.setInteracting(false)
        }
      })
      .onHover((isHover: boolean) => {
        if (!this.mapReady) {
          this.setInteracting(false)
          return
        }
        this.setInteracting(isHover)
      })
  }
}
