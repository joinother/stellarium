// 位置分享出口（宿主实现）：系统导航面板、Petal Maps 地点详情与通用深链。
// 控制器只做坐标校验与厂商选择，不 import AbilityKit / MapKit。
export interface LocationSharePort {
  // startAbilityByType('navigation') 系统路线规划面板。
  startNavigationPanel(name: string, latitude: number, longitude: number, onUnavailable: () => void): void
  // Petal Maps POI 详情；坐标按 WGS84 传入。
  openPetalPlace(name: string, latitude: number, longitude: number, onUnavailable: () => void): void
  // 通用 ohos.want.action.viewData 深链（百度 / geo:）。
  openUri(uri: string, tag: string, onUnavailable: () => void): void
}
