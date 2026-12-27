// 引擎夜间模式事件端口：平台适配器（bridge/ohos/HostNightModeEventPort）订阅
// 引擎 visionNightModeChanged 推送；ArkTS 侧不直接触碰 NAPI。
export interface NightModeEventPort {
  register(callback: (night: boolean, revision: number) => void): boolean
  clear(): void
}
