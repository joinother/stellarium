import { common } from '@kit.AbilityKit'
import { mapCommon, petalMaps } from '@kit.MapKit'
import hilog from '@ohos.hilog'
import { LocationSharePort } from '../LocationSharePort'
import { wgs84ToGcj02Point } from '../../common/location/LocationShareLink'

// 宿主 → LocationSharePort 的具名适配器：系统导航 / Petal Maps / 通用深链。
export class HostLocationSharePort implements LocationSharePort {
  private contextFactory: (() => common.UIAbilityContext) | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) throw new Error('HostLocationSharePort not configured')
    return factory()
  }

  startNavigationPanel(name: string, latitude: number, longitude: number, onUnavailable: () => void): void {
    const gcj = wgs84ToGcj02Point(latitude, longitude)
    const wantParam: Record<string, Object> = {
      'sceneType': 1,
      'destinationName': name,
      'destinationLatitude': gcj[0],
      'destinationLongitude': gcj[1],
      'vehicleType': 0
    }
    const abilityStartCallback: common.AbilityStartCallback = {
      onError: (code: number, callbackName: string, message: string): void => {
        hilog.warn(0x0000, 'StellariumArkUI',
          `[location-map] navigation panel failed: ${code} ${callbackName} ${message}`)
        onUnavailable()
      }
    }
    this.context().startAbilityByType('navigation', wantParam, abilityStartCallback).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[location-map] opened system route-planning app panel')
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] navigation panel unavailable: ${error.message}`)
      onUnavailable()
    })
  }

  openPetalPlace(name: string, latitude: number, longitude: number, onUnavailable: () => void): void {
    petalMaps.openMapPoiDetail(this.context(), {
      destinationPosition: { latitude: latitude, longitude: longitude },
      destinationName: name,
      coordinateType: mapCommon.CoordinateType.WGS84
    }).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[location-map] opened Petal Maps place details')
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] Petal Maps place details unavailable: ${error.message}`)
      onUnavailable()
    })
  }

  openUri(uri: string, tag: string, onUnavailable: () => void): void {
    this.context().startAbility({
      action: 'ohos.want.action.viewData',
      uri: uri
    }).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', `[location-map] opened ${tag}`)
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] ${tag} unavailable: ${error.message}`)
      onUnavailable()
    })
  }
}
