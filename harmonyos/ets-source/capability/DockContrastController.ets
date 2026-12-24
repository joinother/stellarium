import { DockBackdropPort } from '../bridge/DockBackdropPort'
import {
  DOCK_TONE_TRANSITION_MS,
  DockBackdropTone,
  DockContrastMode,
  DockToneDecision,
  clampDockLuminance,
  easeDockToneBlend,
  resolveDockDisplayTone,
  smoothDockLuminance,
  stepDockTone
} from '../common/derive/dockContrast'

// 宿主只提供当前 Dock 布局数值（vp），控制器自行换算归一化采样矩形并经端口下发。
export interface DockContrastHostHooks {
  skyWidth(): number
  skyHeight(): number
  dockLeft(): number
  dockTop(): number
  dockWidth(): number
  dockHeight(): number
}

const POLL_INTERVAL_MS: number = 250
const TRANSITION_STEP_MS: number = 16
const DEFAULT_THRESHOLD: number = 55
const STORAGE_MODE: string = 'dockContrastMode'
const STORAGE_THRESHOLD: string = 'dockContrastThreshold'
const STORAGE_LUMA: string = 'dockBackdropLuma'
const STORAGE_TONE: string = 'dockResolvedTone'
const STORAGE_TONE_FROM: string = 'dockToneFrom'
const STORAGE_TONE_TO: string = 'dockToneTo'
const STORAGE_TONE_PROGRESS: string = 'dockToneProgress'

export class DockContrastController {
  private port: DockBackdropPort
  private hooks: DockContrastHostHooks
  private timer: number = -1
  private transitionTimer: number = -1
  private smoothedLuma: number = -1
  private decision: DockToneDecision = {
    tone: DockBackdropTone.Dark,
    pendingTone: DockBackdropTone.Dark,
    pendingCount: 0
  }
  private lastMode: DockContrastMode = DockContrastMode.Auto
  private lastTone: number = -1
  private lastLuma: number = -1
  private lastRectKey: string = ''
  // 配色过渡：from→to 经平滑曲线插值，切换中途反向时从当前视觉位置折返。
  private displayTarget: DockBackdropTone = DockBackdropTone.Dark
  private transitionFrom: DockBackdropTone = DockBackdropTone.Dark
  private transitionTo: DockBackdropTone = DockBackdropTone.Dark
  private transitionLinear: number = 1
  private transitionStartMs: number = 0
  private lastFromValue: number = -1
  private lastToValue: number = -1
  private lastProgress: number = -1

  constructor(port: DockBackdropPort, hooks: DockContrastHostHooks) {
    this.port = port
    this.hooks = hooks
  }

  start(): void {
    if (this.timer >= 0) return
    this.stopTransitionTimer()
    this.displayTarget = DockBackdropTone.Dark
    this.transitionFrom = DockBackdropTone.Dark
    this.transitionTo = DockBackdropTone.Dark
    this.transitionLinear = 1
    this.publishTransition(true)
    AppStorage.setOrCreate(STORAGE_TONE, this.decision.tone === DockBackdropTone.Light ? 1 : 0)
    AppStorage.setOrCreate(STORAGE_LUMA, 0)
    this.tick()
    this.timer = setInterval(() => {
      this.tick()
    }, POLL_INTERVAL_MS)
  }

  stop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer)
      this.timer = -1
    }
    this.stopTransitionTimer()
  }

  private currentMode(): DockContrastMode {
    const raw = AppStorage.get<number>(STORAGE_MODE) ?? 0
    if (raw === DockContrastMode.ForceDarkBackdrop) return DockContrastMode.ForceDarkBackdrop
    if (raw === DockContrastMode.ForceLightBackdrop) return DockContrastMode.ForceLightBackdrop
    return DockContrastMode.Auto
  }

  private currentThreshold(): number {
    const raw = AppStorage.get<number>(STORAGE_THRESHOLD) ?? DEFAULT_THRESHOLD
    return Number.isFinite(raw) ? clampDockLuminance(raw) : DEFAULT_THRESHOLD
  }

  private updateSampleRect(): void {
    const skyWidth = this.hooks.skyWidth()
    const skyHeight = this.hooks.skyHeight()
    if (!(skyWidth > 0) || !(skyHeight > 0)) return
    const left = this.hooks.dockLeft()
    const top = this.hooks.dockTop()
    const width = this.hooks.dockWidth()
    const height = this.hooks.dockHeight()
    if (!(width > 0) || !(height > 0)) return
    const nx = left / skyWidth
    const ny = top / skyHeight
    const nw = width / skyWidth
    const nh = height / skyHeight
    const key = [nx.toFixed(4), ny.toFixed(4), nw.toFixed(4), nh.toFixed(4)].join(',')
    if (key === this.lastRectKey) return
    this.lastRectKey = key
    this.port.setSampleRect(nx, ny, nw, nh)
  }

  private publishLuma(value: number): void {
    const rounded = Math.round(clampDockLuminance(value) * 10) / 10
    if (rounded === this.lastLuma) return
    this.lastLuma = rounded
    AppStorage.setOrCreate(STORAGE_LUMA, rounded)
  }

  private publishTone(tone: DockBackdropTone): void {
    const value = tone === DockBackdropTone.Light ? 1 : 0
    if (value === this.lastTone) return
    this.lastTone = value
    AppStorage.setOrCreate(STORAGE_TONE, value)
  }

  private currentLinear(): number {
    if (this.transitionTimer < 0) return 1
    const elapsed = Date.now() - this.transitionStartMs
    if (!(elapsed > 0)) return 0
    return Math.max(0, Math.min(1, elapsed / DOCK_TONE_TRANSITION_MS))
  }

  private publishTransition(force: boolean): void {
    const fromValue = this.transitionFrom === DockBackdropTone.Light ? 1 : 0
    const toValue = this.transitionTo === DockBackdropTone.Light ? 1 : 0
    const progress = Math.round(easeDockToneBlend(this.transitionLinear) * 1000) / 1000
    if (force || fromValue !== this.lastFromValue) {
      this.lastFromValue = fromValue
      AppStorage.setOrCreate(STORAGE_TONE_FROM, fromValue)
    }
    if (force || toValue !== this.lastToValue) {
      this.lastToValue = toValue
      AppStorage.setOrCreate(STORAGE_TONE_TO, toValue)
    }
    if (force || progress !== this.lastProgress) {
      this.lastProgress = progress
      AppStorage.setOrCreate(STORAGE_TONE_PROGRESS, progress)
    }
  }

  private stopTransitionTimer(): void {
    if (this.transitionTimer >= 0) {
      clearInterval(this.transitionTimer)
      this.transitionTimer = -1
    }
  }

  private startTransitionTimer(): void {
    if (this.transitionTimer >= 0) return
    this.transitionTimer = setInterval(() => {
      this.stepTransition()
    }, TRANSITION_STEP_MS)
  }

  private stepTransition(): void {
    const linear = this.currentLinear()
    if (linear >= 1) {
      this.transitionFrom = this.transitionTo
      this.transitionLinear = 1
      this.publishTransition(false)
      this.stopTransitionTimer()
      return
    }
    this.transitionLinear = linear
    this.publishTransition(false)
  }

  private updateDisplayTone(target: DockBackdropTone): void {
    if (target === this.displayTarget) return
    const previousTarget = this.displayTarget
    this.displayTarget = target
    if (this.transitionTimer >= 0) {
      // 二色空间内目标反转：交换起止并从当前视觉进度折返，避免跳色。
      const currentLinear = this.currentLinear()
      this.transitionFrom = this.transitionTo
      this.transitionTo = target
      this.transitionLinear = 1 - currentLinear
      this.transitionStartMs = Date.now() - Math.round(this.transitionLinear * DOCK_TONE_TRANSITION_MS)
    } else {
      this.transitionFrom = previousTarget
      this.transitionTo = target
      this.transitionLinear = 0
      this.transitionStartMs = Date.now()
    }
    this.publishTransition(true)
    this.startTransitionTimer()
  }

  private tick(): void {
    this.updateSampleRect()
    const mode = this.currentMode()
    const threshold = this.currentThreshold()

    if (mode !== DockContrastMode.Auto) {
      // 强制模式跳过采样与平滑，直接给出目标色调。
      this.smoothedLuma = -1
      this.lastMode = mode
      this.decision = stepDockTone(this.decision, -1, threshold, mode)
      this.publishTone(this.decision.tone)
      this.updateDisplayTone(resolveDockDisplayTone(mode, this.decision.tone))
      return
    }

    if (this.lastMode !== DockContrastMode.Auto) {
      // 退出强制模式：从当前色调继续按迟滞判断，避免先跳回深色再切回。
      this.smoothedLuma = -1
      this.decision = {
        tone: this.decision.tone,
        pendingTone: this.decision.tone,
        pendingCount: 0
      }
    }
    this.lastMode = mode

    const raw = this.port.readLuma()
    if (Number.isFinite(raw) && raw >= 0) {
      this.smoothedLuma = smoothDockLuminance(this.smoothedLuma, raw)
      this.decision = stepDockTone(this.decision, this.smoothedLuma, threshold, mode)
      this.publishLuma(raw)
    }
    this.publishTone(this.decision.tone)
    this.updateDisplayTone(resolveDockDisplayTone(mode, this.decision.tone))
  }
}
