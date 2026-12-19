// 位置域控制器：负责设备定位、层级城市选点、观测星球切换与观测点持久化/启动恢复。
//
// 不 import NAPI/UI：权限 / 定位 / preferences 经 LocationPort；桥命令经 CommandPort；
// 跨域 store 写（SessionToolStore 的 observerPlanet、位置头部三 @State）经
// LocationHostHooks 具名回注；观测点草稿与请求中标志由控制器自持。
import hilog from '@ohos.hilog'
import { I18n } from '../pages/I18n'
import { StellariumBridgeResponse, HierCity, ObservationLogEntry } from '../pages/StellariumTypes'
import { observationEntryCoordinate, observationPlanEntryLocationName } from '../common/derive/observingPlan'
import { ObserverLocationRecord } from '../pages/MainWindowModels'
import { approximateTimeZoneDisplay, quickLocationLabel } from '../common/derive/labels'
import { CommandPort } from '../bridge/CommandPort'
import { LocationFix, LocationPort } from '../bridge/LocationPort'
import { LocationPickerStore } from '../state/LocationPickerStore'
import { LocationStore } from '../state/LocationStore'
import { SessionToolStore } from '../state/SessionToolStore'

// 宿主生命周期 / UI / 跨域写注入（控制器不触碰 UI 与宿主私有 @State / 他 store 写）。
export interface LocationHostHooks {
  flashHint(text: ResourceStr): void
  refreshState(): void
  // 观测点信息回读（宿主侧 this.locationPickerStore.loadObserverInfo(true)）。
  loadObserverInfo(): void
  // 观测星球写 SessionToolStore.observerPlanet（跨域共享；控制器只读该 store，写经 hooks）。
  setObserverPlanetCrossStore(name: string): void
  // 同步星象文化观测纬度（避免每次定位后额外发一次 getObserverInfo 往返）。
  setSkyCultureObserverLatitude?: (latitude: number) => void
  // 位置头部三 @State（locationText / coordinateText / altitudeText）回注。
  // coordsChanged=false 表示仅补充逆地理编码地名，不应重复触发桌面卡片与通知订阅重算。
  setLocationTexts(location: string, coordinate: string, altitude: string, coordsChanged?: boolean): void
  // 观测点变化后让今晚天象缓存失效，并在可见时按新坐标重算。
  refreshTonightData(): void
  // GPS 门禁（宿主保留：privacyNativeStartupAllowed / applicationInForeground / hasCurrentPrivacyConsent）。
  privacyAllowed(): boolean
  inForeground(): boolean
  hasPrivacyConsent(): boolean
}

// 即时选点排队项：快速连续点选时只保留最后一次，避免 observerPlanetPending
// 期间的新点选被直接丢弃。
interface PendingPickedLocation {
  name: string
  latitude: number
  longitude: number
  altitude: number
  source: string
  refineName: boolean
}

interface PickedRefineTarget {
  latitude: number
  longitude: number
  refineName: boolean
}

interface PendingRefinedPick {
  latitude: number
  longitude: number
  name: string
  source: string
}

export class LocationController {
  private port: CommandPort
  private locationPort: LocationPort
  private pickerStore: LocationPickerStore
  private locationStore: LocationStore
  private sessionToolStore: SessionToolStore
  private hooks: LocationHostHooks
  // 请求中标志：草稿字段随控制器走（不入 @Observed store）。
  private deviceLocationRequestInProgress: boolean = false
  // 静默自动定位检查进行中标志（启动 / 回前台），避免并发重复请求。
  private silentAutoRefreshInProgress: boolean = false
  // 上次静默位置校验时间戳（回前台 10 分钟冷却，避免频繁切 App 耗电）。
  private lastSilentRefreshAt: number = 0
  // 前台大位移监听是否已注册（Plan 3）。
  private foregroundWatchActive: boolean = false
  // 后台 GNSS 海拔精修序号：仅当快速定位无海拔时静默补一次，过时或用户改点后自动丢弃。
  private altitudeRefineRequestId: number = 0
  // 上次室内/无卫星 GNSS 海拔精修失败的时间戳（5 分钟冷却，避免室内反复拉起 10s GNSS 耗电）。
  private lastAltitudeRefineFailAt: number = 0
  // 本次 GPS 定位没有可用的垂直分量；commitLocation 用它替换“已同步”状态。
  private gpsAltitudeUnavailable: boolean = false
  // GPS 定位后异步反查的最小行政区名称，追加在 “GPS” 标签后；过期请求序号。
  private gpsNameRequestId: number = 0
  // 地图点选名称精修的请求序号；新点选会丢弃旧结果。
  private mapNameRequestId: number = 0
  // 即时选点排队：快速连续点选时只保留最后一次，待当前 observer 提交结束后再应用。
  private pendingPickedLocation: PendingPickedLocation | null = null
  // 最近一次地图点选是否要求逆地理精修名称；提交回包按坐标匹配后使用。
  private lastPickedRefine: PickedRefineTarget | null = null
  // 已同步给引擎的精修名称，避免地图侧/控制器侧重复发同坐标改名请求。
  private lastSyncedMapName: string = ''
  private lastSyncedMapLatitude: number = 0
  private lastSyncedMapLongitude: number = 0
  // 逆地理名称可能比 observer 提交先返回；此时只暂存，提交完成后再写入，
  // 避免 commitLocation 用回退名称把精修结果覆盖掉。
  private pendingRefinedPickedName: PendingRefinedPick | null = null
  // 启动恢复为地球 + GPS 自动跟随模式时，在首帧提交后静默检查一次位移（Plan 2）。
  private restoreAutoRefreshPending: boolean = false
  // 切去外星前记住地球的最后观测点（经纬度/海拔/名称/来源），切回地球时完整恢复，不再被外星 0 m 覆盖。
  private hasLastEarthLocation: boolean = false
  private lastEarthName: string = ''
  private lastEarthLatitude: number = 39.9042
  private lastEarthLongitude: number = 116.4074
  private lastEarthAltitude: number = 44
  private lastEarthSource: string = 'named'
  private lastEarthGpsDetail: string = ''
  // Earth altitude bounds; non-Earth sites keep the offline place value (often 0).
  private static readonly EARTH_ALTITUDE_MIN: number = -500
  private static readonly EARTH_ALTITUDE_MAX: number = 9000
  // 自动定位策略阈值（Plan 1/2/3）：位移 >= 3km 或海拔变化 >= 100m 才静默更新星图；
  // 回前台冷却 10 分钟；系统最后已知位置缓存 30 分钟内免唤醒定位；室内水平精度 > 35m 或 5 分钟内失败过则跳过 GNSS 海拔精修；
  // 前台低功耗监听 5km / 300s。
  private static readonly AUTO_UPDATE_MIN_DISTANCE_M: number = 3000
  private static readonly AUTO_UPDATE_MIN_ALTITUDE_DELTA_M: number = 100
  private static readonly AUTO_REFRESH_COOLDOWN_MS: number = 10 * 60 * 1000
  private static readonly CACHED_LAST_LOCATION_MAX_AGE_MS: number = 30 * 60 * 1000
  private static readonly INDOOR_ACCURACY_SKIP_GNSS_M: number = 35
  private static readonly ALTITUDE_REFINE_FAIL_COOLDOWN_MS: number = 5 * 60 * 1000
  private static readonly WATCH_DISTANCE_INTERVAL_M: number = 5000
  private static readonly WATCH_TIME_INTERVAL_S: number = 300

  constructor(
    port: CommandPort,
    locationPort: LocationPort,
    pickerStore: LocationPickerStore,
    locationStore: LocationStore,
    sessionToolStore: SessionToolStore,
    hooks: LocationHostHooks
  ) {
    this.port = port
    this.locationPort = locationPort
    this.pickerStore = pickerStore
    this.locationStore = locationStore
    this.sessionToolStore = sessionToolStore
    this.hooks = hooks
  }

  // 切换在线地图提供方：'offline' 用内建坐标输入，'huawei' 用 MapKit 在线选点。
  // 切到在线需隐私同意 + 前台；状态经 AppStorage 发布给 getLocationMapState 命令。
  setLocationMapProvider(provider: string): void {
    if (provider !== 'offline' && provider !== 'huawei') return
    if (provider === 'huawei' && (this.sessionToolStore.observerPlanet !== 'Earth' || !this.hooks.privacyAllowed() || !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent())) return
    this.locationStore.locationMapProvider = provider
    AppStorage.setOrCreate('stellariumLocationMapState', JSON.stringify({
      ok: true, provider: provider, phase: provider === 'offline' ? 'ready' : 'requested',
      error: '', operation: '', observerCoordinateSystem: 'WGS84'
    }))
  }

  // 大洲选择（清空下级层级，纯 store 写）。
  selectContinent(c: string): void {    this.pickerStore.hierContinent = c
    this.pickerStore.hierCountry = ''
    this.pickerStore.hierRegion = ''
    this.pickerStore.hierCity = ''
  }

  // 国家选择（清空下级层级，纯 store 写）。
  selectCountry(country: string): void {
    this.pickerStore.hierCountry = country
    this.pickerStore.hierRegion = ''
    this.pickerStore.hierCity = ''
  }

  // 地区选择（清空城市，纯 store 写）。
  selectRegion(r: string): void {
    this.pickerStore.hierRegion = r
    this.pickerStore.hierCity = ''
  }

  // 城市选择并立即落地（层级城市经纬度取自 store）。
  selectCityByName(name: string): void {
    this.pickerStore.hierCity = name
    const found = this.pickerStore.hierCities(this.sessionToolStore.observerPlanet).find((c: HierCity) => c.n === name)
    if (found) {
      // Auto-apply the selected city immediately
      this.setLocation(found.n, found.la, found.lo, found.al, this.pickerStore.locationPlanet(found))
    }
  }

  // 设备定位（GPS：隐私门禁 → 权限 → 快速首帧定位 → setLocation → 若缺海拔再静默精修）。
  // 4 处门禁（初始 + 权限后 + 定位后）经 hooks；权限/定位经 LocationPort。
  async useDeviceLocation(): Promise<void> {
    // GPS fixes and GNSS altitude are Earth-only. Other bodies must use the
    // offline place altitude (usually 0).
    if (this.sessionToolStore.observerPlanet !== 'Earth') return
    if (this.deviceLocationRequestInProgress || !this.hooks.privacyAllowed() ||
      !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent()) return
    this.deviceLocationRequestInProgress = true
    this.pickerStore.deviceLocating = true
    hilog.info(0x0000, 'StellariumArkUI', 'useDeviceLocation() called')
    this.pickerStore.locationPickerStatus = I18n.t('m_req_location_perm')
    try {
      const permission = await this.locationPort.requestLocationPermissions()
      if (!this.hooks.privacyAllowed() || !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent()) return
      if (permission !== 'precise') {
        this.pickerStore.locationPickerStatus = I18n.t(permission === 'approximate'
          ? 'm_gps_precise_required' : 'm_gps_unavailable')
        // There is no public API to open the app's permission page; show the
        // system-settings instruction without adding a snackbar action.
        this.hooks.flashHint(I18n.t('loc_gps_denied_settings'))
        return
      }
      this.pickerStore.locationPickerStatus = I18n.t('m_getting_location')
      // 优先走快速融合定位（PRIORITY_LOCATING_SPEED，~0.4-1s 响应），避免室内在 PRIORITY_ACCURACY 下干等 10 秒。
      let current: LocationFix
      if (this.locationPort.getQuickCurrentLocation !== undefined) {
        try {
          current = await this.locationPort.getQuickCurrentLocation()
        } catch (_quickErr) {
          current = await this.locationPort.getCurrentLocation()
        }
      } else {
        current = await this.locationPort.getCurrentLocation()
      }
      if (!this.hooks.privacyAllowed() || !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent()) return
      const altitude = Number.isFinite(current.altitude) ? current.altitude : 0
      // Wireless/indoor fixes often report altitude 0 with altitudeAccuracy 0.
      // Keep the position but tell the user that the vertical component is absent.
      // Undefined accuracy (older location stacks) is treated as usable.
      this.gpsAltitudeUnavailable = current.altitudeAccuracy !== undefined && current.altitudeAccuracy <= 0
      let status: string = this.gpsAltitudeUnavailable
        ? I18n.t('m_gps_altitude_unavailable') : I18n.t('m_device_loc_synced')
      if (current.accuracy !== undefined && current.accuracy > 0) {
        status += ' · ' + I18n.t('loc_gps_accuracy').replace('%s', Math.round(current.accuracy).toString())
      }
      if (current.altitudeAccuracy !== undefined && current.altitudeAccuracy > 0) {
        status += ' · ' + I18n.t('loc_gps_altitude_accuracy').replace('%s', Math.round(current.altitudeAccuracy).toString())
      }
      this.pickerStore.locationPickerStatus = status
      this.pickerStore.locationSource = 'gps'
      this.lastSilentRefreshAt = Date.now()
      // Clear the old admin name; commitLocation starts the enrichment only
      // after the observer coordinates are actually committed, so a fast
      // reverse-geocode can never be dropped by the pickerAtLocation race.
      this.pickerStore.gpsPlaceDetail = ''
      // Commit coordinates once via setLocation -> commitLocation (avoid double map move).
      this.setLocation(I18n.t('m_current_location'), current.latitude, current.longitude, altitude, 'Earth', false, 'gps')
      this.pickerStore.locationPickMode = 'map'
      this.pickerStore.hierContinent = ''
      this.pickerStore.hierCountry = ''
      this.pickerStore.hierRegion = ''
      this.pickerStore.hierCity = ''
      // 如果快速定位未返回有效 GNSS 海拔，仅在疑似室外（水平精度 <= 35m）且不在失败冷却期内时，
      // 静默补一次高精度 GNSS 海拔精修；室内弱信号直接跳过，避免反复空跑 10s GNSS 射频耗电。
      const likelyIndoor = current.accuracy !== undefined &&
        current.accuracy > LocationController.INDOOR_ACCURACY_SKIP_GNSS_M
      const inRefineCooldown = this.lastAltitudeRefineFailAt > 0 &&
        (Date.now() - this.lastAltitudeRefineFailAt) < LocationController.ALTITUDE_REFINE_FAIL_COOLDOWN_MS
      // 单次定位只发出这一次快速定位；仅当用户显式开启「移动定位」时才在后台补查
      // 高精度 GNSS 海拔，避免关闭开关时仍有隐藏的持续 GPS 调用。
      if (this.pickerStore.gpsAutoFollowEnabled && this.gpsAltitudeUnavailable &&
        this.locationPort.getQuickCurrentLocation !== undefined &&
        !likelyIndoor && !inRefineCooldown) {
        const refineId = ++this.altitudeRefineRequestId
        void this.refineGpsAltitudeInBackground(refineId)
      } else if (this.gpsAltitudeUnavailable && likelyIndoor) {
        hilog.info(0x0000, 'StellariumArkUI', '[gps] skip GNSS altitude refine indoors (acc=%{public}sm)',
          Math.round(current.accuracy ?? 0).toString())
      }
    } catch (err) {
      const errMsg: string = err instanceof Error ? err.message : JSON.stringify(err)
      hilog.warn(0x0000, 'StellariumArkUI', 'device location failed: %{public}s', errMsg)
      this.pickerStore.locationPickerStatus = I18n.t('m_gps_unavailable')
    } finally {
      this.deviceLocationRequestInProgress = false
      this.pickerStore.deviceLocating = false
    }
  }

  // 快速定位若缺少垂直海拔，后台静默做一次高精度 GNSS 补查；只有拿到有效海拔且仍在 GPS 自动跟随模式时才更新。
  private async refineGpsAltitudeInBackground(requestId: number): Promise<void> {
    try {
      const accurate = await this.locationPort.getCurrentLocation()
      if (requestId !== this.altitudeRefineRequestId) return
      if (!this.isGpsAutoTrackEligible()) return
      if (accurate.altitudeAccuracy === undefined || accurate.altitudeAccuracy <= 0 || !Number.isFinite(accurate.altitude)) {
        this.lastAltitudeRefineFailAt = Date.now()
        return
      }
      this.lastAltitudeRefineFailAt = 0
      const dist = LocationController.distanceMeters(
        this.pickerStore.locationPickerLatitude, this.pickerStore.locationPickerLongitude,
        accurate.latitude, accurate.longitude)
      const altDelta = Math.abs(Math.round(accurate.altitude) - this.pickerStore.locationPickerAltitude)
      if (dist >= 50 || altDelta >= 5) {
        this.gpsAltitudeUnavailable = false
        this.setLocation(I18n.t('m_current_location'), accurate.latitude, accurate.longitude, accurate.altitude, 'Earth', true, 'gps')
      }
    } catch (_err) {
      // 室内无 GNSS 信号属正常现象，记入冷却并静默保留快速定位结果。
      this.lastAltitudeRefineFailAt = Date.now()
    }
  }

  // Plan 1 门禁：仅在「地球 + GPS 来源 + 用户已开启移动定位 + 隐私已同意 + 前台」下允许自动位置更新。
  // 用户一旦手动选了城市/地图点或切离地球，自动跟踪立刻停止，绝不覆盖手动位置。
  private isGpsAutoTrackEligible(): boolean {
    return this.sessionToolStore.observerPlanet === 'Earth' &&
      this.pickerStore.locationSource === 'gps' &&
      this.pickerStore.gpsAutoFollowEnabled &&
      this.hooks.privacyAllowed() &&
      this.hooks.inForeground() &&
      this.hooks.hasPrivacyConsent()
  }

  // 移动定位开关：默认关闭；开启后仅在 GPS 来源 + 地球 + 隐私/前台允许时启动低功耗监听。
  // 关闭时立即注销前台监听并丢弃后台海拔精修结果，后续不再有任何自动 GPS 调用。
  setGpsAutoFollow(enabled: boolean): void {
    this.pickerStore.gpsAutoFollowEnabled = enabled
    if (!enabled) {
      this.altitudeRefineRequestId += 1
      this.restoreAutoRefreshPending = false
      this.stopForegroundLocationWatch()
      return
    }
    if (!this.isGpsAutoTrackEligible()) return
    this.syncForegroundLocationWatch()
    void this.refreshLocationSilentlyIfMoved('foreground')
  }

  // 球面 Haversine 距离（米），用于判断位移是否超过 3 km 阈值。
  private static distanceMeters(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const toRad = Math.PI / 180
    const dLat = (lat2 - lat1) * toRad
    const dLon = (lon2 - lon1) * toRad
    const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos(lat1 * toRad) * Math.cos(lat2 * toRad) *
      Math.sin(dLon / 2) * Math.sin(dLon / 2)
    return 6371000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)))
  }

  // Plan 2：冷启动恢复后 / 应用切回前台时静默检测位置变化。
  // 绝不弹权限框（先 checkAccessTokenSync）；10 分钟冷却；仅位移 >= 3km 或有效海拔差 >= 100m 时更新。
  async refreshLocationSilentlyIfMoved(reason: 'startup' | 'foreground'): Promise<void> {
    if (!this.isGpsAutoTrackEligible()) return
    if (this.deviceLocationRequestInProgress || this.silentAutoRefreshInProgress ||
      this.sessionToolStore.observerPlanetPending) return
    const now = Date.now()
    if (reason === 'foreground' && this.lastSilentRefreshAt > 0 &&
      now - this.lastSilentRefreshAt < LocationController.AUTO_REFRESH_COOLDOWN_MS) {
      this.syncForegroundLocationWatch()
      return
    }
    if (this.locationPort.hasPreciseLocationPermission === undefined ||
      !this.locationPort.hasPreciseLocationPermission()) {
      return
    }
    this.silentAutoRefreshInProgress = true
    this.lastSilentRefreshAt = now
    try {
      // 优先零功耗读取系统最近已知位置缓存：30 分钟内的新鲜缓存直接用于位移判定，省去一次定位唤醒。
      const lastKnown = this.locationPort.getLastLocation !== undefined
        ? this.locationPort.getLastLocation()
        : null
      if (lastKnown !== null && lastKnown.timeStamp !== undefined && lastKnown.timeStamp > 0) {
        const ageMs = now - lastKnown.timeStamp
        if (ageMs >= 0 && ageMs <= LocationController.CACHED_LAST_LOCATION_MAX_AGE_MS) {
          if (this.isGpsAutoTrackEligible() && !this.sessionToolStore.observerPlanetPending) {
            this.applyAutoTrackedFixIfMoved(lastKnown, reason + '-cached')
          }
          return
        }
      }
      const fix = this.locationPort.getQuickCurrentLocation !== undefined
        ? await this.locationPort.getQuickCurrentLocation()
        : await this.locationPort.getCurrentLocation()
      if (!this.isGpsAutoTrackEligible() || this.sessionToolStore.observerPlanetPending) return
      this.applyAutoTrackedFixIfMoved(fix, reason)
    } catch (_err) {
      // 静默刷新失败不打扰用户，保留上次已持久化位置。
    } finally {
      this.silentAutoRefreshInProgress = false
      this.syncForegroundLocationWatch()
    }
  }

  // Plan 3：前台低功耗大位移监听（5km / 300s）。后台、离开地球或切手动位置时立刻注销，零后台耗电。
  syncForegroundLocationWatch(): void {
    if (this.locationPort.startLocationWatch === undefined || this.locationPort.stopLocationWatch === undefined) return
    const shouldWatch = this.isGpsAutoTrackEligible() &&
      this.locationPort.hasPreciseLocationPermission !== undefined &&
      this.locationPort.hasPreciseLocationPermission()
    if (!shouldWatch) {
      this.stopForegroundLocationWatch()
      return
    }
    if (this.foregroundWatchActive) return
    this.foregroundWatchActive = true
    this.locationPort.startLocationWatch(
      LocationController.WATCH_DISTANCE_INTERVAL_M,
      LocationController.WATCH_TIME_INTERVAL_S,
      (fix: LocationFix) => {
        if (!this.isGpsAutoTrackEligible() || this.sessionToolStore.observerPlanetPending) return
        this.applyAutoTrackedFixIfMoved(fix, 'watch')
      }
    )
    hilog.info(0x0000, 'StellariumArkUI', '[gps] foreground location watch started (5km/300s)')
  }

  stopForegroundLocationWatch(): void {
    if (!this.foregroundWatchActive) return
    this.foregroundWatchActive = false
    if (this.locationPort.stopLocationWatch !== undefined) {
      this.locationPort.stopLocationWatch()
    }
    hilog.info(0x0000, 'StellariumArkUI', '[gps] foreground location watch stopped')
  }

  // 宿主生命周期通知：切后台立即停监听；回前台时若处于地球 GPS 跟随模式则静默校验一次并恢复监听。
  onApplicationForegroundChanged(foreground: boolean): void {
    if (!foreground) {
      this.stopForegroundLocationWatch()
      return
    }
    if (this.isGpsAutoTrackEligible()) {
      void this.refreshLocationSilentlyIfMoved('foreground')
    }
  }

  private applyAutoTrackedFixIfMoved(fix: LocationFix, reason: string): void {
    if (!Number.isFinite(fix.latitude) || !Number.isFinite(fix.longitude)) return
    const distM = LocationController.distanceMeters(
      this.pickerStore.locationPickerLatitude, this.pickerStore.locationPickerLongitude,
      fix.latitude, fix.longitude)
    const hasValidAlt = fix.altitudeAccuracy !== undefined && fix.altitudeAccuracy > 0 && Number.isFinite(fix.altitude)
    const altDeltaM = hasValidAlt ? Math.abs(Math.round(fix.altitude) - this.pickerStore.locationPickerAltitude) : 0
    if (distM < LocationController.AUTO_UPDATE_MIN_DISTANCE_M &&
      altDeltaM < LocationController.AUTO_UPDATE_MIN_ALTITUDE_DELTA_M) {
      return
    }
    const nextAlt = hasValidAlt ? fix.altitude : this.pickerStore.locationPickerAltitude
    this.gpsAltitudeUnavailable = !hasValidAlt && this.pickerStore.locationPickerAltitude === 0
    hilog.info(0x0000, 'StellariumArkUI',
      '[gps] auto-update(%{public}s) moved %{public}dm altDelta=%{public}dm',
      reason, Math.round(distM), Math.round(altDeltaM))
    this.pickerStore.gpsPlaceDetail = ''
    this.setLocation(I18n.t('m_current_location'), fix.latitude, fix.longitude, nextAlt, 'Earth', true, 'gps')
  }

  // GPS label enrichment: reverse-geocode the fix and append the smallest
  // administrative division after "GPS". Triggered by commitLocation() after
  // the observer coordinates are committed; stale requests are dropped by
  // gpsNameRequestId. The shared port applies METERED_MAP_APIS_ENABLED.
  private async resolveGpsPlaceName(latitude: number, longitude: number, requestId: number): Promise<void> {
    if (!this.hooks.privacyAllowed() || !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent()) return
    try {
      const detail = (await this.locationPort.reverseGeocodePlace(latitude, longitude)).displayName
      if (requestId !== this.gpsNameRequestId) return
      if (detail.length === 0 || this.pickerStore.locationSource !== 'gps') return
      // Only label/save when the picker still points at the fix that was queried;
      // restoring old records resolves after the observer commit.
      if (!this.pickerAtLocation(latitude, longitude)) return
      this.pickerStore.gpsPlaceDetail = detail
      // The engine's StelLocation.name is what appendObservationEntry snapshots.
      // Without this silent same-coordinate rename, every GPS record would be
      // saved as the generic "当前位置" even though the panel shows `GPS · <place>`.
      this.pickerStore.locationPickerName = detail
      this.syncGpsPlaceNameToEngine(detail, latitude, longitude)
      // Persist the specific name so restart restores it instead of "当前位置".
      void this.saveObserverLocationToStorage()
      if (this.hasLastEarthLocation) {
        this.lastEarthGpsDetail = detail
      }
      // 仅补充行政区名称，坐标未变：coordsChanged=false，不重复触发桌面卡片重算与通知对账！
      this.hooks.setLocationTexts(
        quickLocationLabel('gps',
          this.pickerStore.locationDisplayName(this.pickerStore.locationPickerName), 'Earth', detail) + ' · ' + this.sessionToolStore.observerPlanetLabel('Earth'),
        this.locationStore.formatDegrees(this.pickerStore.locationPickerLatitude, 'N', 'S') + ' / ' +
          this.locationStore.formatDegrees(this.pickerStore.locationPickerLongitude, 'E', 'W'),
        this.pickerStore.locationPickerAltitude.toFixed(0) + ' m',
        false)
    } catch (_error) {
      // Keep the GPS-only label if the reverse geocoder is unavailable.
    }
  }

  // GPS 逆地理精修完成后，把具体行政区名同步到引擎 StelLocation.name。
  // appendObservationEntry 直接序列化 core 当前地点；若不同步，所有 GPS 记录
  // 都只会写入“当前位置”。坐标不变，静默提交，且 gpsPlaceDetail 已非空，
  // commitLocation 不会再次触发逆地理。
  private syncGpsPlaceNameToEngine(name: string, latitude: number, longitude: number): void {
    if (name.length === 0 || this.pickerStore.locationSource !== 'gps') return
    if (this.sessionToolStore.observerPlanetPending) return
    this.setLocation(name, latitude, longitude, this.pickerStore.locationPickerAltitude,
      'Earth', true, 'gps')
  }

  private pickerAtLocation(latitude: number, longitude: number): boolean {
    return Math.abs(this.pickerStore.locationPickerLatitude - latitude) < 1e-6 &&
      Math.abs(this.pickerStore.locationPickerLongitude - longitude) < 1e-6
  }

  applyPickerLocation(): void {
    // 来源沿用 picker 暂存值（GPS / 地图点选各自设过）；其余经本路径应用的场景默认 named。
    this.setLocation(this.pickerStore.locationPickerName, this.pickerStore.locationPickerLatitude, this.pickerStore.locationPickerLongitude, this.pickerStore.locationPickerAltitude, this.sessionToolStore.observerPlanet, false, this.pickerStore.locationSource)
  }

  // 全屏地图即时选点：静默提交（不弹成功提示、不写最近使用）。若上一次
  // observer 提交仍在途，只保留最新一次，结束后自动补发，避免快速连点被丢弃。
  applyPickedLocation(name: string, latitude: number, longitude: number,
    altitude: number, source: string, refineName: boolean = false): void {
    // A new pick invalidates any in-flight GPS name; a fresh fix must not
    // reuse the previous point's admin division.
    this.gpsNameRequestId += 1
    this.mapNameRequestId += 1
    this.lastPickedRefine = { latitude, longitude, refineName }
    this.lastSyncedMapName = ''
    this.pickerStore.gpsPlaceDetail = ''
    if (this.sessionToolStore.observerPlanetPending) {
      this.pendingPickedLocation = { name, latitude, longitude, altitude, source, refineName }
      return
    }
    this.setLocation(name, latitude, longitude, altitude, this.sessionToolStore.observerPlanet, true, source)
  }

  private flushPendingPickedLocation(): void {
    const pending = this.pendingPickedLocation
    if (pending === null) return
    this.pendingPickedLocation = null
    this.applyPickedLocation(pending.name, pending.latitude, pending.longitude,
      pending.altitude, pending.source, pending.refineName)
  }

  // 地图点选后的异步名称精修：只更新名称/标题/持久化，不再次移动观测点。
  // 坐标容差和 source 校验沿用此前被移除的拖动提交逻辑，防止旧结果覆盖新选点。
  refinePickedLocation(latitude: number, longitude: number, name: string, source: string): void {
    if (source !== 'map' || name.length === 0) return
    if (this.sessionToolStore.observerPlanetPending) {
      this.pendingRefinedPickedName = { latitude, longitude, name, source }
      return
    }
    this.applyRefinedPickedLocation(latitude, longitude, name, source)
  }

  private applyRefinedPickedLocation(latitude: number, longitude: number, name: string, source: string): void {
    if (this.pickerStore.locationSource !== 'map') return
    if (Math.abs(this.pickerStore.locationPickerLatitude - latitude) > 0.005 ||
      Math.abs(this.pickerStore.locationPickerLongitude - longitude) > 0.005) return
    if (this.pickerStore.locationPickerName === name) return
    hilog.info(0x0000, 'StellariumArkUI',
      '[location] refined map name=%{public}s lat=%{public}s lon=%{public}s',
      name, latitude.toString(), longitude.toString())
    this.pickerStore.locationPickerName = name
    if (this.hasLastEarthLocation) this.lastEarthName = name
    void this.saveObserverLocationToStorage()
    const planet = this.sessionToolStore.observerPlanet
    this.hooks.setLocationTexts(
      quickLocationLabel('map', this.pickerStore.locationDisplayName(name), planet) + ' · ' +
        this.sessionToolStore.observerPlanetLabel(planet),
      this.locationStore.formatDegrees(this.pickerStore.locationPickerLatitude, 'N', 'S') + ' / ' +
        this.locationStore.formatDegrees(this.pickerStore.locationPickerLongitude, 'E', 'W'),
      this.pickerStore.locationPickerAltitude.toFixed(0) + ' m',
      false)
    // The engine's getState/getObserverInfo still holds the fallback city name
    // we sent with the immediate commit. Push the refined name with a silent
    // same-coordinate setObserverPlanet so the live title and observing-record
    // snapshots agree with the panel and with the next restart.
    if (this.sessionToolStore.observerPlanetPending) return
    if (this.lastSyncedMapName === name &&
      Math.abs(this.lastSyncedMapLatitude - latitude) < 1e-6 &&
      Math.abs(this.lastSyncedMapLongitude - longitude) < 1e-6) return
    this.lastSyncedMapName = name
    this.lastSyncedMapLatitude = latitude
    this.lastSyncedMapLongitude = longitude
    this.syncRefinedMapNameToEngine(name, latitude, longitude)
  }

  private syncRefinedMapNameToEngine(name: string, latitude: number, longitude: number): void {
    // Never let this internal rename trigger another reverse-geocode pass.
    this.lastPickedRefine = null
    this.setLocation(name, latitude, longitude, this.pickerStore.locationPickerAltitude,
      this.sessionToolStore.observerPlanet, true, 'map')
  }

  private flushPendingRefinedPickedName(): void {
    const pending = this.pendingRefinedPickedName
    if (pending === null) return
    this.pendingRefinedPickedName = null
    this.applyRefinedPickedLocation(pending.latitude, pending.longitude, pending.name, pending.source)
  }

  // 提交后的地图名称兜底：如果最终提交名仍是离线最近城市名，说明地图侧
  // 异步精修没有落地（离线底图、请求被丢弃或点选排队），这里再走一次同一
  // 公共逆地理入口。只在名称确实等于离线兜底时触发，不会覆盖搜索结果 POI 名。
  private async resolveMapPlaceName(latitude: number, longitude: number, requestId: number): Promise<void> {
    if (!this.hooks.privacyAllowed() || !this.hooks.inForeground() || !this.hooks.hasPrivacyConsent()) return
    try {
      const place = await this.locationPort.reverseGeocodePlace(latitude, longitude)
      if (requestId !== this.mapNameRequestId) return
      if (this.pickerStore.locationSource !== 'map') return
      if (!this.pickerAtLocation(latitude, longitude)) return
      if (place.displayName.length === 0) return
      this.applyRefinedPickedLocation(latitude, longitude, place.displayName, 'map')
    } catch (_error) {
      // Keep the offline nearest-city fallback.
    }
  }

  setLocation(name: string, latitude: number, longitude: number, altitude: number,
    planet: string = 'Earth', silent: boolean = false, source: string = 'named',
    onComplete?: () => void): void {
    if (this.sessionToolStore.observerPlanetPending) {
      if (onComplete !== undefined) onComplete()
      return
    }
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || !Number.isFinite(altitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
      if (onComplete !== undefined) onComplete()
      return
    }
    const targetPlanet = planet.length > 0 ? planet : 'Earth'
    const isPlanetChange = targetPlanet !== this.sessionToolStore.observerPlanet
    if (source !== 'gps') {
      // A non-GPS apply invalidates any in-flight GPS name enrichment or altitude refinement.
      this.gpsNameRequestId += 1
      this.altitudeRefineRequestId += 1
      this.pickerStore.gpsPlaceDetail = ''
      this.stopForegroundLocationWatch()
    }
    // Earth altitude is editable in the panel; keep it in a sane range. Other
    // bodies keep the offline place altitude (often 0).
    const normalizedAltitude = targetPlanet === 'Earth'
      ? Math.max(LocationController.EARTH_ALTITUDE_MIN,
        Math.min(LocationController.EARTH_ALTITUDE_MAX, Math.round(altitude)))
      : altitude
    this.sessionToolStore.observerPlanetPending = true
    if (isPlanetChange) {
      this.sessionToolStore.observerPlanetSwitching = true
      this.sessionToolStore.observerPlanetTarget = targetPlanet
    }
    const complete = (response: StellariumBridgeResponse): void => {
      this.sessionToolStore.observerPlanetPending = false
      this.sessionToolStore.observerPlanetSwitching = false
      this.sessionToolStore.observerPlanetTarget = ''
      if (response.ok !== true) {
        if (!silent) {
          this.hooks.flashHint(I18n.t('loc_apply_failed'))
        }
        this.hooks.loadObserverInfo()
        this.pendingRefinedPickedName = null
        if (onComplete !== undefined) onComplete()
        this.flushPendingPickedLocation()
        return
      }
      const appliedName = response.locationName ?? name
      const appliedLat = response.latitude ?? latitude
      const appliedLon = response.longitude ?? longitude
      const appliedAlt = response.altitude ?? normalizedAltitude
      const appliedPlanet = response.planetName ?? targetPlanet
      this.commitLocation(appliedName, appliedLat, appliedLon, appliedAlt, appliedPlanet, source)
      // A reverse-geocoded name may have arrived while this commit was in
      // flight; apply it before the next queued pick so it cannot be lost.
      this.flushPendingRefinedPickedName()
      this.hooks.refreshState()
      // setObserverPlanet 回包已含最新坐标/星球/名称，无需再发一次多余的 getObserverInfo 触发二次地图跳动。
      if (this.hooks.setSkyCultureObserverLatitude !== undefined) {
        this.hooks.setSkyCultureObserverLatitude(appliedLat)
      }
      if (!silent) {
        this.locationStore.recordRecentLocation(appliedName, appliedLat, appliedLon, appliedAlt, appliedPlanet)
        this.hooks.flashHint(I18n.t('i0073').replace('%s', this.pickerStore.locationDisplayName(appliedName)))
      }
      if (onComplete !== undefined) onComplete()
      this.flushPendingPickedLocation()
    }
    this.port.requestWhenReady('setObserverPlanet',
      `${targetPlanet}|${latitude}|${longitude}|${Math.round(normalizedAltitude)}|${name.replace(/\|/g, ' ')}`,
      complete, complete, 0, silent ? 120 : 24, 80)
  }

  // 日月食最佳点/沙盘试看与返回原观测点：由引擎回包同步 picker、快捷面板标题、
  // 位置面板与今晚天象数据，但不写持久化常用观测点、不写最近地点、不弹提示。
  // 修复“跳转地点后快捷面板名称没有随动”：此前宿主直接下发 setObserverPlanet，
  // locationText / locationPickerStore 只在后续 getState 才可能被间接刷新。
  applyTransientObserverLocation(name: string, latitude: number, longitude: number, altitude: number,
    planet: string = 'Earth', source: string = 'named', gpsDetail: string = '',
    onComplete?: () => void): void {
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || !Number.isFinite(altitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
      if (onComplete !== undefined) onComplete()
      return
    }
    const targetPlanet = planet.length > 0 ? planet : 'Earth'
    const cleanName = name.replace(/\|/g, ' ').trim() || 'Eclipse Site'
    const safeSource = source.length > 0 ? source : 'named'
    const safeDetail = gpsDetail.replace(/\|/g, ' ').trim()
    this.pickerStore.gpsPlaceDetail = safeSource === 'gps' ? safeDetail : ''
    const payload = `${targetPlanet}|${latitude}|${longitude}|${Math.round(altitude)}|${cleanName}`
    const complete = (response: StellariumBridgeResponse): void => {
      if (response.ok === true) {
        const appliedName = response.locationName ?? cleanName
        const appliedLat = response.latitude ?? latitude
        const appliedLon = response.longitude ?? longitude
        const appliedAlt = response.altitude ?? Math.round(altitude)
        const appliedPlanet = response.planetName ?? targetPlanet
        this.commitLocation(appliedName, appliedLat, appliedLon, appliedAlt,
          appliedPlanet, safeSource, false, false)
        this.hooks.refreshState()
      }
      if (onComplete !== undefined) onComplete()
    }
    this.port.requestWhenReady('setObserverPlanet', payload, complete, complete, 0, 24, 80)
  }

  private commitLocation(name: string, latitude: number, longitude: number, altitude: number, targetPlanet: string, source: string,
    persist: boolean = true, updateLastEarth: boolean = true): void {
    const planetChanged = targetPlanet !== this.sessionToolStore.observerPlanet
    const status = source === 'gps' && this.gpsAltitudeUnavailable
      ? I18n.t('m_gps_altitude_unavailable') : I18n.t('m_synced_to_sky')
    this.pickerStore.setPickerLocation(name, latitude, longitude, altitude, status)
    this.gpsAltitudeUnavailable = false
    this.pickerStore.locationSource = source
    if (targetPlanet === 'Earth' && updateLastEarth) {
      this.hasLastEarthLocation = true
      this.lastEarthName = name
      this.lastEarthLatitude = latitude
      this.lastEarthLongitude = longitude
      this.lastEarthAltitude = altitude
      this.lastEarthSource = source
      this.lastEarthGpsDetail = source === 'gps' ? (this.pickerStore.gpsPlaceDetail ?? '') : ''
    }
    this.hooks.setObserverPlanetCrossStore(targetPlanet)
    if (planetChanged) {
      this.pickerStore.hierContinent = ''
      this.pickerStore.hierCountry = ''
      this.pickerStore.hierRegion = ''
      this.pickerStore.hierCity = ''
      this.locationStore.locSearchQuery = ''
      this.locationStore.searchLocations('')
      if (targetPlanet !== 'Earth') this.setLocationMapProvider('offline')
    }
    if (persist) this.saveObserverLocationToStorage()
    const planetDisplay = this.sessionToolStore.observerPlanetLabel(targetPlanet)
    // 位置变了，位置面板的今晚天象（月出/日落/行星可见性）必须按新坐标重算。
    this.hooks.refreshTonightData()
    this.hooks.setLocationTexts(
        quickLocationLabel(source, this.pickerStore.locationDisplayName(name), targetPlanet,
          source === 'gps' ? (this.pickerStore.gpsPlaceDetail ?? '') : '') + ' · ' + planetDisplay,
      this.locationStore.formatDegrees(latitude, 'N', 'S') + ' / ' + this.locationStore.formatDegrees(longitude, 'E', 'W'),
      altitude.toFixed(0) + ' m',
      true)
    this.pickerStore.observerTimeZone = targetPlanet === 'Earth' ? approximateTimeZoneDisplay(longitude) : I18n.t('tz_system')
    // GPS admin-name enrichment starts only after the observer commit, so the
    // picker coordinates/source already match the queried fix. A persisted
    // detail skips the call; legacy records without detail are filled here.
    // This also removes the old parallel resolve/setLocation race that could
    // discard a fast reverse-geocode result.
    if (persist && source === 'gps' && targetPlanet === 'Earth' &&
      (this.pickerStore.gpsPlaceDetail ?? '').length === 0) {
      const requestId = ++this.gpsNameRequestId
      void this.resolveGpsPlaceName(latitude, longitude, requestId)
    }
    // 地图点按/坐标输入提交后，无论地图侧精修是否落地，控制器再用同一
    // 公共逆地理入口补查一次；搜索结果/命名地点（refineName=false）不覆盖
    // 用户选中的 POI 名称。
    if (persist && source === 'map' && targetPlanet === 'Earth' && this.pickerStore.locationSource === 'map') {
      const target = this.lastPickedRefine
      if (target !== null && target.refineName &&
        Math.abs(target.latitude - latitude) < 0.005 &&
        Math.abs(target.longitude - longitude) < 0.005) {
        const requestId = ++this.mapNameRequestId
        void this.resolveMapPlaceName(latitude, longitude, requestId)
      }
    }
    // Plan 1 & 3：仅在「地球 + GPS 模式 + 移动定位开关开启」下维持前台低功耗大位移监听；
    // 切手动位置、离地或关闭开关立刻停止并复位开关，绝不覆盖手动位置。
    if (targetPlanet === 'Earth' && source === 'gps') {
      if (this.restoreAutoRefreshPending && this.pickerStore.gpsAutoFollowEnabled) {
        this.restoreAutoRefreshPending = false
        void this.refreshLocationSilentlyIfMoved('startup')
      } else if (this.pickerStore.gpsAutoFollowEnabled) {
        this.syncForegroundLocationWatch()
      } else {
        this.restoreAutoRefreshPending = false
        this.stopForegroundLocationWatch()
      }
    } else {
      this.pickerStore.gpsAutoFollowEnabled = false
      this.restoreAutoRefreshPending = false
      this.stopForegroundLocationWatch()
    }
  }

  // 切换观测星球（本 store 只读 observerPlanet，写经 hooks）。
  // 切离地球前记住地球坐标与海拔；切回地球时完整恢复，避免被外星 0 m 覆盖。
  setObserverPlanet(name: string): void {
    if (name === this.sessionToolStore.observerPlanet) return
    if (this.sessionToolStore.observerPlanet === 'Earth') {
      this.hasLastEarthLocation = true
      this.lastEarthName = this.pickerStore.locationPickerName
      this.lastEarthLatitude = this.pickerStore.locationPickerLatitude
      this.lastEarthLongitude = this.pickerStore.locationPickerLongitude
      this.lastEarthAltitude = this.pickerStore.locationPickerAltitude
      this.lastEarthSource = this.pickerStore.locationSource
      this.lastEarthGpsDetail = this.pickerStore.gpsPlaceDetail ?? ''
    }
    if (name === 'Earth' && this.hasLastEarthLocation) {
      this.pickerStore.gpsPlaceDetail = this.lastEarthSource === 'gps' ? this.lastEarthGpsDetail : ''
      this.setLocation(this.lastEarthName, this.lastEarthLatitude, this.lastEarthLongitude,
        this.lastEarthAltitude, 'Earth', false, this.lastEarthSource)
      return
    }
    const altitude = name === 'Earth' ? this.pickerStore.locationPickerAltitude : 0
    this.setLocation(I18n.t('custom_location'), this.pickerStore.locationPickerLatitude,
      this.pickerStore.locationPickerLongitude, altitude, name, false, 'map')
  }

  syncObserverFromNative(): void {
    this.port.requestInteractive('getObserverInfo', '', (response: StellariumBridgeResponse) => {
      if (response.ok !== true || response.latitude === undefined || response.longitude === undefined) return
      const planet: string = response.planet ?? 'Earth'
      const source: string = planet === 'Earth' ? this.pickerStore.locationSource : 'map'
      const name: string = response.name ?? I18n.t('custom_location')
      const altitude: number = response.altitude ?? 0
      this.commitLocation(name, response.latitude, response.longitude, altitude, planet, source)
      this.hooks.refreshState()
      this.hooks.loadObserverInfo()
    })
  }

  // 构造记录后经 LocationPort 落盘（preferences 错误处理在适配器）。
  async saveObserverLocationToStorage(): Promise<void> {
    const rec: ObserverLocationRecord = {
      name: this.pickerStore.locationPickerName,
      latitude: this.pickerStore.locationPickerLatitude,
      longitude: this.pickerStore.locationPickerLongitude,
      altitude: this.pickerStore.locationPickerAltitude,
      planet: this.sessionToolStore.observerPlanet,
      source: this.pickerStore.locationSource,
      detail: this.pickerStore.locationSource === 'gps' ? (this.pickerStore.gpsPlaceDetail ?? '') : ''
    }
    await this.locationPort.writeObserverLocation(JSON.stringify(rec))
  }

  // 经 LocationPort 读持久化 JSON（失败返回 ''）。
  async readObserverLocationStorage(): Promise<string> {
    return await this.locationPort.readObserverLocation()
  }

  // 历史观测记录地点回填：坐标匹配当前 GPS 精修点时用行政区名，否则用
  // 离线最近城市；不发起网络请求。返回空串表示没有可用地名。
  resolveObservationLocationName(latitude: number, longitude: number): string {
    if (this.pickerStore.locationSource === 'gps' &&
      this.pickerStore.gpsPlaceDetail.length > 0 &&
      Math.abs(this.pickerStore.locationPickerLatitude - latitude) < 0.001 &&
      Math.abs(this.pickerStore.locationPickerLongitude - longitude) < 0.001) {
      return this.pickerStore.gpsPlaceDetail
    }
    const place = this.locationStore.altitudeForPoint(latitude, longitude, 'Earth')
    return place.found && place.name.length > 0
      ? this.pickerStore.locationDisplayName(place.name) : ''
  }

  // 分享图地点：按主记录坐标逆地理编码；隐私未授权/离线/超时回退记录地点名。
  resolveObservationShareLocation(entry: ObservationLogEntry,
    onDone: (name: string) => void): void {
    const fallback = observationPlanEntryLocationName(entry)
    if (!this.hooks.hasPrivacyConsent()) {
      onDone(fallback)
      return
    }
    const latitude = observationEntryCoordinate(entry.location, 5, 'N', 'S')
    const longitude = observationEntryCoordinate(entry.location, 6, 'E', 'W')
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
      onDone(fallback)
      return
    }
    let settled = false
    let timer: number = -1
    const finish = (name: string): void => {
      if (settled) return
      settled = true
      if (timer >= 0) clearTimeout(timer)
      onDone(name.length > 0 ? name : fallback)
    }
    // 底图纠偏或 Map Kit 查询卡住时也要在分享看门狗前收口。
    timer = setTimeout(() => { finish(fallback) }, 5000) as number
    this.locationPort.reverseGeocodePlace(latitude, longitude).then((place) => {
      finish(place.displayName.trim())
    }).catch(() => { finish(fallback) })
  }

  // 启动恢复持久化观测点并静默重建。
  async restoreObserverLocation(): Promise<void> {
    const json = await this.readObserverLocationStorage()
    if (json.length === 0) {
      // 没有持久化观测点时引擎仍在地球；仍需把记住的地球地景应用到默认地景之后。
      this.requestSavedEarthLandscapeRestore()
      return
    }
    let rec: ObserverLocationRecord | undefined = undefined
    try {
      rec = JSON.parse(json) as ObserverLocationRecord
    } catch (e) {
      this.requestSavedEarthLandscapeRestore()
      return
    }
    if (rec === undefined || !Number.isFinite(rec.latitude) || !Number.isFinite(rec.longitude)) {
      this.requestSavedEarthLandscapeRestore()
      return
    }
    const planet = typeof rec.planet === 'string' && rec.planet.length > 0 ? rec.planet : 'Earth'
    const name = typeof rec.name === 'string' && rec.name.length > 0 ? rec.name : I18n.t('m_current_location')
    const altitude = Number.isFinite(rec.altitude) ? rec.altitude : 0
    // 来源随观测点持久化；旧记录没有该字段时回落 named（按名称显示）。
    const source = typeof rec.source === 'string' && rec.source.length > 0 ? rec.source : 'named'
    // GPS altitude is Earth-only; discard old non-Earth GPS records.
    const restoredAltitude = planet !== 'Earth' && source === 'gps' ? 0 : altitude
    // GPS admin name is persisted with the record. Older records lack it;
    // commitLocation() fills it after the observer commit, like a live fix.
    const detail = typeof rec.detail === 'string' ? rec.detail : ''
    this.pickerStore.gpsPlaceDetail = source === 'gps' ? detail : ''
    this.restoreAutoRefreshPending = source === 'gps' && planet === 'Earth'
    // 持久化里 GPS 的 name 可能仍是“当前位置”，detail 才是具体行政区；
    // 启动恢复必须把 detail 写进引擎，否则重启后新建记录又回到“当前位置”。
    const engineName = source === 'gps' && planet === 'Earth' && detail.length > 0 ? detail : name
    hilog.info(0x0000, 'StellariumArkUI', '[location] restoring persisted observer location')
    this.setLocation(engineName, rec.latitude, rec.longitude, restoredAltitude, planet, true, source)
    // 非地球记录会在随后的 setObserverPlanet 中由自动匹配覆盖，这里无需判断 planet。
    this.requestSavedEarthLandscapeRestore()
  }

  // 启动兜底：引擎已加载默认地景（盖兰）后，应用用户记住的地球地景。
  // 命令自身会判断当前是否在地球；无记录或记录损坏时也安全。
  private requestSavedEarthLandscapeRestore(): void {
    this.port.requestWhenReady('restoreSavedEarthLandscape', '', () => {})
  }
}
