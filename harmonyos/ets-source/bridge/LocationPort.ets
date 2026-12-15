// 位置能力端口：以纯接口提供定位权限申请、当前位置获取与持久化观测点读写语义，
// 使位置域控制器（capability/LocationController）无需 import 定位/权限/preferences 模块。
// 宿主在 aboutToAppear 注入具名实现 HostLocationPort（MainWindowNativeNode.ets）。

// 一次定位结果（对应 geoLocationManager.getCurrentLocation 的 latitude/longitude/altitude；
// altitude 非有限值时由适配器映射为 0）。
export interface LocationFix {
  latitude: number
  longitude: number
  altitude: number
  // 水平精度（米），用于在状态行展示。
  accuracy?: number
  // 垂直精度（米）。0/缺省表示该次定位没有可用的海拔分量（室内/网络定位常见）。
  altitudeAccuracy?: number
  // 系统位置时间戳（毫秒），用于判断 getLastLocation() 缓存是否足够新鲜。
  timeStamp?: number
}

// 逆地理编码结果。displayName 是唯一用于界面/持久化的名称：最小行政区
// （adminLevel5 起逐级回退到 adminLevel1/locality/city）；cityName 只用于
// 匹配离线城市海拔，不能作为最终显示名。
export interface ReverseGeocodePlace {
  displayName: string
  cityName: string
}

export interface LocationPort {
  // 申请定位权限（abilityAccessCtrl.requestPermissionsFromUser +
  // APPROXIMATELY_LOCATION / LOCATION）。
  // 'precise' = 精确位置已授权；'approximate' = 仅模糊位置；'denied' = 均未授权。
  // 海拔来自 GNSS，只有精确位置权限可用。
  requestLocationPermissions(): Promise<string>
  // 静默检查是否已具备精确位置权限（checkAccessTokenSync），绝不触发权限弹窗。
  hasPreciseLocationPermission?(): boolean
  // 零功耗读取系统最近一次已知位置缓存（geoLocationManager.getLastLocation）；不可用返回 null。
  getLastLocation?(): LocationFix | null
  // 取当前位置（geoLocationManager.getCurrentLocation：SingleLocationRequest、
  // PRIORITY_ACCURACY、10s 超时；需要精确位置权限才能拿到海拔）。
  getCurrentLocation(): Promise<LocationFix>
  // 快速单次定位（PRIORITY_LOCATING_SPEED、4s 超时）：首帧快速锁定坐标或静默刷新用。
  getQuickCurrentLocation?(): Promise<LocationFix>
  // 启动前台低功耗大位移位置监听（geoLocationManager.on('locationChange')）。
  startLocationWatch?(minDistanceMeters: number, minIntervalSec: number, onFix: (fix: LocationFix) => void): void
  // 停止前台位置监听（geoLocationManager.off('locationChange')）。
  stopLocationWatch?(): void
  // 统一的 Map Kit 逆地理编码：同时返回最小行政区显示名和离线海拔匹配用的城市名。
  // 实现内部受 METERED_MAP_APIS_ENABLED 控制；失败/超时返回空字段，由调用方保留离线兜底。
  reverseGeocodePlace(latitude: number, longitude: number): Promise<ReverseGeocodePlace>
  // 仅取最小行政区显示名的兼容入口（内部调用 reverseGeocodePlace）。
  reverseGeocodePlaceName(latitude: number, longitude: number): Promise<string>
  // 系统位置服务逆地理编码（geoLocationManager.getAddressesFromLocation）：
  // 返回县一级行政区名（subLocality，空则 locality），用于观测记录地点快照。
  // 需 isGeocoderAvailable() 为真；离线/不支持/失败返回空串，不抛错。
  reverseGeocodeCountyName?(latitude: number, longitude: number): Promise<string>
  // 读持久化观测点 JSON（@ohos.data.preferences，store 名 LOCATION_STORE，key 'location'；失败返回 ''）。
  readObserverLocation(): Promise<string>
  // 写持久化观测点 JSON（同上；失败只记一条 warn，不抛）。
  writeObserverLocation(json: string): Promise<void>
  // 读/写已保存位置与最近使用 JSON（同一 preferences store，key 'savedLocations'）。
  readSavedLocations(): Promise<string>
  writeSavedLocations(json: string): Promise<void>
}
