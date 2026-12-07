import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit'
import { geoLocationManager } from '@kit.LocationKit'
import { map, mapCommon, site } from '@kit.MapKit'
import preferences from '@ohos.data.preferences'
import hilog from '@ohos.hilog'
import { LocationPort, LocationFix } from '../LocationPort'
import { LOCATION_STORE } from '../../common/types/MainWindowModels'
import { smallestAdminDivision } from '../../common/location/ReverseGeocodeName'
import { I18n } from '../../capability/I18n'

export class HostLocationPort implements LocationPort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private locationWatchCallback: ((loc: geoLocationManager.Location) => void) | null = null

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

  // GPS is WGS84; Map Kit reverse geocoding expects the map (GCJ02) coordinate
  // in the mainland. Rectify first, then take only the smallest admin division.
  async reverseGeocodePlaceName(latitude: number, longitude: number): Promise<string> {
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
      const reverse = await site.reverseGeocode({
        location: mapPoint,
        radius: 1000,
        language: I18n.isChineseLanguage() ? 'zh' : 'en'
      })
      return smallestAdminDivision(reverse.addressComponent)
    } catch (_error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gps] reverse geocode failed')
      return ''
    }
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
