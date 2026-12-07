import { LocationSharePort } from '../bridge/LocationSharePort'
import {
  buildBaiduMarkerUri,
  buildGeoPlaceUri,
  isValidMapHandoffPoint,
  isValidPetalPoint
} from '../common/derive/mapHandoff'

// 位置分享域控制器：校验坐标、选择系统导航/花瓣/百度/geo 出口。
// 不 import AbilityKit / MapKit；系统调用经 LocationSharePort，失败提示经回调。
export class LocationShareController {
  private port: LocationSharePort | null = null

  attach(port: LocationSharePort): void {
    this.port = port
  }

  private requirePort(): LocationSharePort {
    const port = this.port
    if (port === null) throw new Error('LocationShareController not attached')
    return port
  }

  launchRoute(name: string, latitude: number, longitude: number, onUnavailable: () => void): void {
    if (!isValidMapHandoffPoint(latitude, longitude)) return
    this.requirePort().startNavigationPanel(name, latitude, longitude, onUnavailable)
  }

  // vendor = 'petal' | 'baidu' | 'other'
  launchPlace(vendor: string, name: string, latitude: number, longitude: number,
    onUnavailable: () => void): void {
    if (!isValidMapHandoffPoint(latitude, longitude)) return
    if (vendor === 'petal') {
      if (!isValidPetalPoint(latitude, longitude)) {
        onUnavailable()
        return
      }
      this.requirePort().openPetalPlace(name, latitude, longitude, onUnavailable)
      return
    }
    if (vendor === 'baidu') {
      this.requirePort().openUri(buildBaiduMarkerUri(name, latitude, longitude),
        'Baidu Maps place details', onUnavailable)
      return
    }
    this.requirePort().openUri(buildGeoPlaceUri(name, latitude, longitude),
      'system place chooser', onUnavailable)
  }
}
