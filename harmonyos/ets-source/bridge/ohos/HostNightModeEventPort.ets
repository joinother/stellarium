import { registerNightModeListener, clearNightModeListener } from 'libentry.so'
import { NightModeEventPort } from '../NightModeEventPort'

// OHOS 平台实现：libentry.so 用 NAPI thread-safe function 把 Qt 引擎的
// 夜间模式变化投递回 ArkTS UI 线程。旧 libentry.so 缺少导出时安全降级（返回 false）。
export class HostNightModeEventPort implements NightModeEventPort {
  register(callback: (night: boolean, revision: number) => void): boolean {
    try {
      return registerNightModeListener(callback) === true
    } catch (_error) {
      return false
    }
  }

  clear(): void {
    try {
      clearNightModeListener()
    } catch (_error) {
    }
  }
}
