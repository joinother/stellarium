// 红光手电：窗口亮度写入串行链、拖动合并定时器与常亮开关。
// 窗口/亮度/持久化由宿主 hooks 执行；控制器只负责顺序与生命周期，避免旧请求后落地。
export interface RedLightHostHooks {
  isOn(): boolean
  setOn(on: boolean): void
  setBrightness(value: number): void
  applyWindow(enabled: boolean): Promise<void>
  applyBrightness(): Promise<void>
  persistBrightness(): void
  logFailure(message: string): void
}

export class RedLightController {
  private hooks: RedLightHostHooks
  private windowChain: Promise<void> = Promise.resolve()
  private brightnessTimer: number = -1

  constructor(hooks: RedLightHostHooks) {
    this.hooks = hooks
  }

  setEnabled(enabled: boolean): void {
    if (this.hooks.isOn() === enabled) return
    this.hooks.setOn(enabled)
    if (!enabled && this.brightnessTimer >= 0) {
      clearTimeout(this.brightnessTimer)
      this.brightnessTimer = -1
    }
    this.windowChain = this.windowChain
      .then(() => this.hooks.applyWindow(enabled))
      .catch((error: Error): void => {
        this.hooks.logFailure(`[red-light] window update failed: ${error.message}`)
      })
  }

  // 滑块结束/点击时持久化；拖动中以约 32ms 合并一次窗口亮度写入。
  changeBrightness(value: number, commit: boolean): void {
    this.hooks.setBrightness(Math.max(0.05, Math.min(1.0, value)))
    if (this.hooks.isOn()) this.scheduleBrightness()
    if (commit) this.hooks.persistBrightness()
  }

  private scheduleBrightness(): void {
    if (!this.hooks.isOn() || this.brightnessTimer >= 0) return
    this.brightnessTimer = setTimeout(() => {
      this.brightnessTimer = -1
      if (!this.hooks.isOn()) return
      this.windowChain = this.windowChain
        .then(() => this.hooks.applyBrightness())
        .catch((error: Error): void => {
          this.hooks.logFailure(`[red-light] brightness update failed: ${error.message}`)
        })
    }, 32) as number
  }

  // 页面销毁：先熄灭叠层状态，再按同一串行链恢复系统亮度/常亮。
  dispose(): void {
    if (this.brightnessTimer >= 0) {
      clearTimeout(this.brightnessTimer)
      this.brightnessTimer = -1
    }
    if (this.hooks.isOn()) {
      this.hooks.setOn(false)
      this.windowChain = this.windowChain
        .then(() => this.hooks.applyWindow(false))
        .catch((error: Error): void => {
          this.hooks.logFailure(`[red-light] dispose failed: ${error.message}`)
        })
    }
  }
}
