// 快捷面板滚轮/触屏阻尼：累积量、阈值判定、280ms 回弹定时器与触摸起点。
// 像素阻尼值由宿主状态承载，经 hooks 写入；展开/收起的动画与持久化仍在宿主。
export interface QuickPanelInteractionHostHooks {
  expanded(): boolean
  candidateAtTop(): boolean
  setDampOffset(value: number): void
  setDampProgress(value: number): void
  commitExpanded(expanded: boolean): void
  snapBack(): void
}

function clampValue(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value))
}

function rubberBand(raw: number, maxSpan: number, coeff: number): number {
  if (raw <= 0) return 0
  return maxSpan * (1 - Math.exp(-raw / coeff))
}

export class QuickPanelInteractionController {
  private hooks: QuickPanelInteractionHostHooks
  private wheelAccum: number = 0
  private wheelResetTimer: number = -1
  private touchActive: boolean = false
  private touchStartY: number = 0
  private touchSnapped: boolean = false

  constructor(hooks: QuickPanelInteractionHostHooks) {
    this.hooks = hooks
  }

  // 取消防抖/回弹计时与累积量，不改动当前阻尼显示。
  cancelPending(): void {
    if (this.wheelResetTimer >= 0) {
      clearTimeout(this.wheelResetTimer)
      this.wheelResetTimer = -1
    }
    this.wheelAccum = 0
  }

  resetImmediate(): void {
    this.cancelPending()
    this.touchActive = false
    this.touchSnapped = false
  }

  // 滚轮/触控板结束：直接回弹。
  endAxis(): void {
    this.hooks.snapBack()
  }

  handleAxis(vertical: number): void {
    if (!Number.isFinite(vertical) || Math.abs(vertical) < 0.001) return
    const EXPAND_THRESHOLD = 42
    const COLLAPSE_THRESHOLD = 52
    if (!this.hooks.expanded()) {
      if (vertical > 0) {
        this.wheelAccum += vertical
        const progress = clampValue(this.wheelAccum / EXPAND_THRESHOLD, 0, 1)
        if (this.wheelAccum >= EXPAND_THRESHOLD) {
          this.hooks.commitExpanded(true)
          return
        }
        this.hooks.setDampOffset(rubberBand(this.wheelAccum * 0.65, 28, 30))
        this.hooks.setDampProgress(progress)
        this.scheduleReset()
      } else if (this.wheelAccum > 0) {
        this.hooks.snapBack()
      }
      return
    }
    // 展开态：候选区在顶部且继续向上回滚时给反向阻尼，越过阈值收起。
    if (vertical < 0 && this.hooks.candidateAtTop()) {
      this.wheelAccum += Math.abs(vertical)
      if (this.wheelAccum >= COLLAPSE_THRESHOLD) {
        this.hooks.commitExpanded(false)
        return
      }
      this.hooks.setDampOffset(-rubberBand(this.wheelAccum * 0.45, 22, 28))
      this.scheduleReset()
    } else if (vertical > 0 && this.wheelAccum > 0) {
      this.hooks.snapBack()
    }
  }

  touchDown(y: number): void {
    this.touchActive = true
    this.touchStartY = y
    this.touchSnapped = false
  }

  touchMove(y: number): void {
    if (!this.touchActive || this.touchSnapped) return
    const dy = y - this.touchStartY
    if (!this.hooks.expanded() && dy < -6) {
      const raw = -dy - 6
      if (raw >= 44) {
        this.touchSnapped = true
        this.hooks.commitExpanded(true)
        return
      }
      this.hooks.setDampOffset(rubberBand(raw, 28, 34))
      this.hooks.setDampProgress(clampValue(raw / 44, 0, 1))
    } else if (this.hooks.expanded() && dy > 10 && this.hooks.candidateAtTop()) {
      const raw = dy - 10
      if (raw >= 52) {
        this.touchSnapped = true
        this.hooks.commitExpanded(false)
        return
      }
      this.hooks.setDampOffset(-rubberBand(raw, 22, 34))
    }
  }

  touchEnd(): void {
    this.touchActive = false
    if (!this.touchSnapped) {
      this.hooks.snapBack()
    }
    this.touchSnapped = false
  }

  private scheduleReset(): void {
    if (this.wheelResetTimer >= 0) clearTimeout(this.wheelResetTimer)
    this.wheelResetTimer = setTimeout(() => {
      this.wheelResetTimer = -1
      this.hooks.snapBack()
    }, 280) as number
  }
}
