import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit'
import { geoLocationManager } from '@kit.LocationKit'
import { map, mapCommon, site } from '@kit.MapKit'
import preferences from '@ohos.data.preferences'
import hilog from '@ohos.hilog'
import { LocationPort, LocationFix, ReverseGeocodePlace } from '../LocationPort'
import { LOCATION_STORE } from '../../common/types/MainWindowModels'
import { smallestAdminDivision } from '../../common/location/ReverseGeocodeName'
import { METERED_MAP_APIS_ENABLED } from '../../common/config/OhosFeatureFlags'
import { I18n } from '../../capability/I18n'

export class HostLocationPort implements LocationPort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private locationWatchCallback: ((loc: geoLocationManager.Location) => void) | null = null
  // 同一坐标可能同时被地图侧和控制器侧精修；短时间内复用结果，避免重复请求。
  private reverseCacheKey: string = ''
  private reverseCacheAt: number = 0
  private reverseCache: ReverseGeocodePlace = { displayName: '', cityName: '' }

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) {
      throw new Error('HostLocationPort not configured')
    }
    return factory()
  }

  hasPreciseLocationPermission(): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION)
      const tokenId = bundleInfo.appInfo.accessTokenId
      const atManager = abilityAccessCtrl.createAtManager()
      const status = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.LOCATION')
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED
    } catch (_err) {
      return false
    }
  }

  async requestLocationPermissions(): Promise<string> {
    const context = this.context()
    const atManager = abilityAccessCtrl.createAtManager()
    const permissions: Array<Permissions> = [
      'ohos.permission.APPROXIMATELY_LOCATION',
      'ohos.permission.LOCATION'
    ]
    const permissionResult = await atManager.requestPermissionsFromUser(context, permissions)
    const results = permissionResult.authResults
    hilog.info(0x0000, 'StellariumArkUI', '[gps] permission results=%{public}s',
      JSON.stringify(results))
    // The second entry is precise LOCATION and is required for GNSS altitude.
    if (results.length > 1 && results[1] === 0) return 'precise'
    if (results.length > 0 && results[0] === 0) return 'approximate'
    return 'denied'
  }

  getLastLocation(): LocationFix | null {
    try {
      const last = geoLocationManager.getLastLocation()
      if (!Number.isFinite(last.latitude) || !Number.isFinite(last.longitude)) return null
      const altitude = Number.isFinite(last.altitude) ? last.altitude : 0
      const timeStamp = Number.isFinite(last.timeStamp) ? last.timeStamp : 0
      return {
        latitude: last.latitude,
        longitude: last.longitude,
        altitude,
        accuracy: last.accuracy,
        altitudeAccuracy: last.altitudeAccuracy,
        timeStamp
      }
    } catch (_err) {
      return null
    }
  }

  async getCurrentLocation(): Promise<LocationFix> {
    // Use the single-fix accuracy priority rather than the old
    // DAILY_LIFE_SERVICE request: the low-power path may return a
    // network-derived fix whose altitude is 0 or absent. GNSS is allowed to
    // take a little longer here because the location panel waits explicitly.
    const current = await geoLocationManager.getCurrentLocation({
      locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_ACCURACY,
      locatingTimeoutMs: 10000,
      needPoi: false
    })
    const altitude = Number.isFinite(current.altitude) ? current.altitude : 0
    hilog.info(0x0000, 'StellariumArkUI',
      '[gps] fix lat=%{public}s lon=%{public}s alt=%{public}s altAcc=%{public}s acc=%{public}s',
      current.latitude.toString(), current.longitude.toString(), altitude.toString(),
      current.altitudeAccuracy === undefined ? 'unknown' : current.altitudeAccuracy.toString(),
      current.accuracy.toString())
    return {
      latitude: current.latitude,
      longitude: current.longitude,
      altitude,
      accuracy: current.accuracy,
      altitudeAccuracy: current.altitudeAccuracy
    }
  }

  async getQuickCurrentLocation(): Promise<LocationFix> {
    const current = await geoLocationManager.getCurrentLocation({
      locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED,
      locatingTimeoutMs: 4000,
      needPoi: false
    })
    const altitude = Number.isFinite(current.altitude) ? current.altitude : 0
    hilog.info(0x0000, 'StellariumArkUI',
      '[gps] quick-fix lat=%{public}s lon=%{public}s alt=%{public}s altAcc=%{public}s acc=%{public}s',
      current.latitude.toString(), current.longitude.toString(), altitude.toString(),
      current.altitudeAccuracy === undefined ? 'unknown' : current.altitudeAccuracy.toString(),
      current.accuracy.toString())
    return {
      latitude: current.latitude,
      longitude: current.longitude,
      altitude,
      accuracy: current.accuracy,
      altitudeAccuracy: current.altitudeAccuracy
    }
  }

  startLocationWatch(minDistanceMeters: number, minIntervalSec: number, onFix: (fix: LocationFix) => void): void {
    this.stopLocationWatch()
    const request: geoLocationManager.LocationRequest = {
      priority: geoLocationManager.LocationRequestPriority.LOW_POWER,
      scenario: geoLocationManager.LocationRequestScenario.DAILY_LIFE_SERVICE,
      timeInterval: Math.max(60, Math.round(minIntervalSec)),
      distanceInterval: Math.max(500, Math.round(minDistanceMeters)),
      maxAccuracy: 0
    }
    const cb = (loc: geoLocationManager.Location): void => {
      const altitude = Number.isFinite(loc.altitude) ? loc.altitude : 0
      onFix({
        latitude: loc.latitude,
        longitude: loc.longitude,
        altitude,
        accuracy: loc.accuracy,
        altitudeAccuracy: loc.altitudeAccuracy
      })
    }
    try {
      geoLocationManager.on('locationChange', request, cb)
      this.locationWatchCallback = cb
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gps] startLocationWatch failed: %{public}s', JSON.stringify(err))
    }
  }

  stopLocationWatch(): void {
    if (this.locationWatchCallback === null) return
    const cb = this.locationWatchCallback
    this.locationWatchCallback = null
    try {
      geoLocationManager.off('locationChange', cb)
    } catch (_err) {
      // Ignore already-unregistered errors.
    }
  }

  // 系统位置服务逆地理编码（仅观测记录地点快照使用）：返回县一级行政区名。
  // getAddressesFromLocation 的联网由系统位置服务代理，应用侧无需 INTERNET 权限；
  // 设备离线、Geocoder 不可用或调用失败时静默返回空串，由调用方回退本地城市库。
  async reverseGeocodeCountyName(latitude: number, longitude: number): Promise<string> {
    try {
      if (!geoLocationManager.isGeocoderAvailable()) return ''
      // 逆地理编码由系统位置服务代理网络查询；GPS 首次分享时服务可能长时间不 settle。
      // 4s 超时后按失败处理，由调用方回退本地城市库（§16.2.1）。
      let timedOut = false
      const timeout = new Promise<geoLocationManager.GeoAddress[]>((resolve) => {
        setTimeout(() => {
          timedOut = true
          resolve([])
        }, 4000)
      })
      const addresses = await Promise.race([
        geoLocationManager.getAddressesFromLocation({
          latitude: latitude,
          longitude: longitude,
          maxItems: 1,
          locale: I18n.isChineseLanguage() ? 'zh' : 'en'
        }),
        timeout
      ])
      if (timedOut) {
        hilog.warn(0x0000, 'StellariumArkUI', '[observing] county geocode timed out after 4000ms')
        return ''
      }
      if (addresses.length === 0) return ''
      const first = addresses[0]
      const county = first.subLocality !== undefined && first.subLocality !== null ? first.subLocality.trim() : ''
      if (county.length > 0) return county
      const locality = first.locality !== undefined && first.locality !== null ? first.locality.trim() : ''
      return locality
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing] county geocode failed: %{public}s', JSON.stringify(err))
      return ''
    }
  }

  // The single Map Kit reverse-geocode entry point for location picks and GPS.
  // GPS/map picks are WGS84; Map Kit expects the map (GCJ02) coordinate in the
  // mainland, so rectify first. displayName is always the smallest admin
  // division (adminLevel5 → ... → city); cityName is only an altitude hint.
  // The metered/feature switch is checked here so no picker path can bypass it.
  async reverseGeocodePlace(latitude: number, longitude: number): Promise<ReverseGeocodePlace> {
    const empty: ReverseGeocodePlace = { displayName: '', cityName: '' }
    if (!METERED_MAP_APIS_ENABLED) return empty
    const cacheKey = latitude.toFixed(5) + ',' + longitude.toFixed(5) + ',' +
      (I18n.isChineseLanguage() ? 'zh' : 'en')
    if (cacheKey === this.reverseCacheKey && Date.now() - this.reverseCacheAt < 60000) {
      return this.reverseCache
    }
    let timer: number = -1
    try {
      let mapPoint: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
      try {
        const points = await map.rectifyCoordinate(this.context(), [{
          coordinateType: mapCommon.CoordinateType.WGS84,
          location: mapPoint
        }])
        if (points && points.length > 0) mapPoint = points[0].location
      } catch (_error) {
        // Overseas points are already WGS84-compatible; keep the raw point.
      }
      // Weak networks can leave the server promise pending indefinitely; keep
      // the label refinement bounded like the system geocoder's 4s timeout.
      const timeout = new Promise<null>((resolve) => {
        timer = setTimeout(() => { resolve(null) }, 4000)
      })
      const reverse = await Promise.race([
        site.reverseGeocode({
          location: mapPoint,
          radius: 1000,
          language: I18n.isChineseLanguage() ? 'zh' : 'en'
        }),
        timeout
      ])
      if (timer >= 0) {
        clearTimeout(timer)
        timer = -1
      }
      if (reverse === null) {
        hilog.warn(0x0000, 'StellariumArkUI', '[location] reverse geocode timed out after 4000ms')
        return empty
      }
      const component = reverse.addressComponent
      const displayName = smallestAdminDivision(component)
      hilog.info(0x0000, 'StellariumArkUI',
        '[location] reverse admin=%{public}s/%{public}s/%{public}s/%{public}s/%{public}s ' +
        'sub=%{public}s/%{public}s locality=%{public}s -> %{public}s',
        component.adminLevel5 ?? '', component.adminLevel4 ?? '', component.adminLevel3 ?? '',
        component.adminLevel2 ?? '', component.adminLevel1 ?? '',
        component.subLocality2 ?? '', component.subLocality1 ?? '',
        component.locality ?? '', displayName)
      const result: ReverseGeocodePlace = {
        displayName: displayName,
        cityName: component.locality ?? component.adminLevel2 ??
          component.adminLevel3 ?? component.adminLevel1 ?? ''
      }
      if (result.displayName.length > 0) {
        this.reverseCacheKey = cacheKey
        this.reverseCacheAt = Date.now()
        this.reverseCache = result
      }
      return result
    } catch (_error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[location] reverse geocode failed')
      return empty
    } finally {
      if (timer >= 0) clearTimeout(timer)
    }
  }

  // Compatibility wrapper used by older callers/tests; new code uses the
  // combined result so cityName and displayName share one server request.
  async reverseGeocodePlaceName(latitude: number, longitude: number): Promise<string> {
    return (await this.reverseGeocodePlace(latitude, longitude)).displayName
  }

  async readObserverLocation(): Promise<string> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      return (await store.get('location', '')) as string
    } catch (e) {
      return ''
    }
  }

  async writeObserverLocation(json: string): Promise<void> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      await store.put('location', json)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save observer location failed: %{public}s', String(e))
    }
  }

  async readSavedLocations(): Promise<string> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      return (await store.get('savedLocations', '')) as string
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'read saved locations failed: %{public}s', String(e))
      return ''
    }
  }

  async writeSavedLocations(json: string): Promise<void> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      await store.put('savedLocations', json)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save saved locations failed: %{public}s', String(e))
    }
  }
}
