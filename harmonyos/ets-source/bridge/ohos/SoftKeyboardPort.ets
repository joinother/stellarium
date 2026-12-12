import { common } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { BusinessError } from '@kit.BasicServicesKit'
import hilog from '@ohos.hilog'

// 软键盘高度是平台窗口事件；宿主只消费高度，不在页面里直接持有 window.Window。
export class HostSoftKeyboardPort {
  private win: window.Window | undefined = undefined
  private listener: ((height: number) => void) | null = null
  private onHeightChange: ((height: number) => void) | null = null

  watch(context: common.Context | undefined, onHeightChange: (height: number) => void): void {
    this.onHeightChange = onHeightChange
    if (this.win !== undefined || context === undefined) return
    window.getLastWindow(context).then((win: window.Window) => {
      this.win = win
      this.listener = (height: number): void => {
        if (this.onHeightChange !== null) this.onHeightChange(height)
      }
      try {
        win.on('keyboardHeightChange', this.listener)
      } catch (error) {
        hilog.warn(0x0000, 'StellariumArkUI', 'keyboard watcher register failed: %{public}s', String(error))
      }
    }).catch((error: BusinessError) => {
      // 窗口尚未就绪时保留空引用，打开记录/编辑弹窗时会再次尝试注册。
      this.win = undefined
      hilog.warn(0x0000, 'StellariumArkUI', 'keyboard watcher window unavailable: %{public}s', error.message)
    })
  }

  dispose(): void {
    const listener = this.listener
    if (this.win !== undefined && listener !== null) {
      try {
        this.win.off('keyboardHeightChange', listener)
      } catch (error) {
        hilog.warn(0x0000, 'StellariumArkUI', 'keyboard watcher unregister failed: %{public}s', String(error))
      }
    }
    this.win = undefined
    this.listener = null
    this.onHeightChange = null
  }
}
