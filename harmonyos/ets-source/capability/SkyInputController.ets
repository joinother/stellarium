// 天空输入控制器。
//
// 统一处理天空区域的鼠标 / 滚轮轴 / 点按序列 / 惯性，以及触屏主路径
// （dragFollowAlpha / emitFluidDrag / handleSkyTouch）。
//
// 可观测状态（触摸反馈点 skyTouchFeedback / skyTouchX/Y 等）与跨 handler 共用的手势归属标志
// （touchStartedOnUi / skyTouchActive / skyDragging / dockTouchActive）仍是宿主裸 @State / 私有字段，
// 由 build() 与 handleOverlayTouch / handleDockTouch / 详情定时器消费、控制器只经 hooks 读写；
// 控制器内保留纯逐帧/草稿字段（触摸采样 / 捏合 / 滤波），不入被观察 store。
//
// 不 import NAPI/UI（仅 ArkUI 事件类型与纯几何/数学 derive 模块）：桥 fire（dragView / zoomBy /
// panBy / beginSkyGesture / endPinch / startPanInertia / stopPanInertia / setActionChecked）经 CommandPort；
// 热路径 isUiPoint / skyZoomButtonAt / dockActionAt 与全部宿主保留动作（路由 setPanel/closePanel、
// zoomStep / moveToSelectedObject / 选中入口 / 详情刷新收放 / Dock 动作 / 陀螺退出 / 音乐开关 /
// 面板拖动落盘等）一律经 SkyInputHostHooks 具名回注。
import hilog from '@ohos.hilog'
import { CommandPort } from '../bridge/CommandPort'
import { NightModeStore } from '../state/NightModeStore'
import { ShellAction } from '../pages/StellariumTypes'
import { clamp, distance } from '../common/derive/astro'
import { touchWindowX, touchWindowY, panelTop, panelLeft, panelRight, isDockPoint, compactTopQuickY } from '../common/derive/geometry'

// 宿主 → 控制器回注。第一项 isUiPoint 属热路径，宿主保留实现。
export interface SkyInputHostHooks {
  isUiPoint(x: number, y: number): boolean
  flashHint(text: string): void
  skyWidth(): number
  skyHeight(): number
  navigationMouseEnabled(): boolean
  navigationMouseZoomEnabled(): boolean
  gyroscopeEnabled(): boolean
  stopGyroscope(updateStatus: boolean): void
  angleMeasureEnabled(): boolean
  measureAngleAt(x: number, y: number): void
  requestSkySelection(x: number, y: number, source: string): void
  clearSkySelectionFromDoubleTap(x: number, y: number): void
  zoomStep(factor: number): void
  setPanel(panel: string): void
  closePanel(): void
  moveToSelectedObject(): void
  centerSelectedObjectFromKeyboard(): void
  persistNightMode(): void
  modelImmersive(): boolean
  setModelImmersive(value: boolean): void
  // ── 触屏主路径（handleSkyTouch / emitFluidDrag）依赖的宿主状态与动作 ──
  // 布局 / 面板几何（宿主 @State，控制器只读）
  isExpandedLayout(): boolean
  isFoldHoverLayout(): boolean
  isFoldTabletLayout(): boolean
  panelVisible(): boolean
  panelWidth(): number
  panelOffsetX(): number
  panelOffsetY(): number
  edgeMargin(): number
  fovSliderValue(): number
  setFovSliderValue(value: number): void
  polarScopeVisible(): boolean
  compactDockWidthPercent(): number
  dockTop(): number
  dockHeight(): number
  // 文本输入框聚焦时，天空键盘处理器必须让位给输入法。
  keyboardTextInputFocused(): boolean
  compactTopQuickX(): number
  isCompactTopQuickPoint(x: number, y: number): boolean
  compactQuickIdAt?: (x: number, y: number) => string
  lastInfoWinCloseMs(): number
  // 手势归属标志（宿主裸字段，跨 handleOverlayTouch / Dock / 详情定时器共用）
  touchStartedOnUi(): boolean
  setTouchStartedOnUi(value: boolean): void
  skyTouchActive(): boolean
  setSkyTouchActive(value: boolean): void
  setSkyDragging(value: boolean): void
  dockTouchActive(): boolean
  setDockTouchActive(value: boolean): void
  // 触摸反馈点（保留 @State，宿主 build() 消费，控制器只写）
  skyTouchFeedback(): boolean
  setSkyTouchFeedback(value: boolean): void
  setSkyTouchPoint(x: number, y: number): void
  setSkyTouchPoint2(x: number, y: number): void
  skyTouchX2(): number
  skyTouchY2(): number
  setSkyTouchFeedbackMulti(value: boolean): void
  setCurrentFovText(text: string): void
  setPanelOffset(offsetX: number, offsetY: number): void
  // 宿主保留动作（选中 UI / 详情刷新 / 缩放按钮命中 / 面板拖动收尾等）
  cancelSelectedObjectUiChange(): void
  pauseDetailRefreshForSkyDrag(): void
  resumeDetailRefreshAfterSkyDrag(): void
  scheduleSelectedObjectForUiChange(delay: number): void
  scheduleSkyTextureStatusCheck(): void
  scheduleRecordingViewCheckpoint(delay: number): void
  resetPanelIdle(): void
  toggleMusic(): void
  musicHintText(): string
  toggleGyroscope(value: boolean): void
  skyZoomButtonAt(x: number, y: number): string
  dockActionAt(x: number, y: number): ShellAction | null
  activateDockAction(item: ShellAction): void
  requestFieldOfView(onResult: (fov: number) => void): void
  // 双指上下滑调整星点亮度（可选钩子，兼容旧单测桩）
  starBrightnessValue?: () => number
  onStarBrightnessChange?: (normalized: number, dragging: boolean) => void
  // 现实星等开启时星点亮度固定 1.0×，双指上下滑不再调节星点亮度（可选钩子，兼容旧单测桩）。
  starBrightnessGestureEnabled?: () => boolean
  arCameraActive?: () => boolean
  arSkyBlendValue?: () => number
  onArSkyBlendChange?: (value: number, dragging: boolean) => void
  onArAlignDrag?: (deltaAzDeg: number, deltaAltDeg: number, dragging: boolean) => void
  // 桌面端鼠标悬停星图微预览（只读 probeSelectAt，不改变选中态）。
  onSkyHoverMove?: (x: number, y: number) => void
  onSkyHoverClear?: () => void
}

// 星点亮度归一化值 b ∈ [0, 1]（默认 0.5 对应 Stellarium 默认 absoluteStarScale=1.0）
// 与 StelSkyDrawer 绝对星等缩放之间的对数可逆映射（星等呈对数感知；不改 relativeStarScale 以保持星等层次）。
export function starBrightnessToAbsoluteScale(normalized: number): number {
  const b = clamp(normalized, 0, 1)
  return b <= 0.5
    ? Math.pow(0.12, (0.5 - b) / 0.5)
    : Math.pow(4.0, (b - 0.5) / 0.5)
}

export function absoluteScaleToStarBrightness(scale: number): number {
  if (!Number.isFinite(scale) || scale <= 0) {
    return 0.5
  }
  return scale <= 1.0
    ? clamp(0.5 - 0.5 * (Math.log(Math.max(0.01, scale)) / Math.log(0.12)), 0, 0.5)
    : clamp(0.5 + 0.5 * (Math.log(scale) / Math.log(4.0)), 0.5, 1)
}

// 手势归属：Down 时由几何一次判定，Up/Cancel 时复位。取代会跨手势残留的
// touchStartedOnUi 全局标志与 `!skyTouchActive` 网关——归属不再依赖“上一手势是否漏清理”。
enum SkyGestureOwner { None, Sky, Ui, PanelDrag }

export class SkyInputController {
  private static readonly TWO_FINGER_NONE: number = 0
  private static readonly TWO_FINGER_UNDECIDED: number = 1
  private static readonly TWO_FINGER_PINCH: number = 2
  private static readonly TWO_FINGER_BRIGHTNESS: number = 3
  // 现实星等开启时，双指竖向平行滑动被识别但整体忽略，避免退化成捏合缩放。
  private static readonly TWO_FINGER_SUPPRESSED: number = 4
  // 点击防误触阈值：超长停驻、多指松手尾指回弹、屏幕边缘掌托误触均不触发点选。
  private static readonly MAX_TAP_DURATION_MS: number = 420
  private static readonly LONG_PRESS_LENS_MS: number = 380
  private static readonly MULTI_TOUCH_TAP_COOLDOWN_MS: number = 180
  private static readonly EDGE_PALM_GUARD_VP: number = 12
  private static readonly TAP_SLOP_VP: number = 16

  private commandPort: CommandPort
  private hooks: SkyInputHostHooks

  // ── 逐帧/草稿字段（留控制器，不入被观察 store）──
  private skyInertiaTimer: number = 0
  private lastSkyTapAt: number = 0
  private lastSkyTapX: number = 0
  private lastSkyTapY: number = 0

  // ── 触屏主路径（handleSkyTouch / emitFluidDrag）的草稿/逐帧字段 ──
  // 5 个共享字段已收归本类私有。
  private nativeSkyInertiaActive: boolean = false
  private dragVelocityX: number = 0
  private dragVelocityY: number = 0
  private dragVelocitySampleValid: boolean = false
  private pinchActive: boolean = false
  // 本次手势归属：Down 时一次判定，Up/Cancel 复位。
  private gestureOwner: SkyGestureOwner = SkyGestureOwner.None
  // 触摸/拖拽/捏合草稿。
  private touchStartX: number = 0
  private touchStartY: number = 0
  private touchLastX: number = 0
  private touchLastY: number = 0
  private touchDownMs: number = 0
  private lastMultiTouchEndMs: number = 0
  private touchMoved: boolean = false
  private pinchStartDistance: number = 0
  private pinchLastScale: number = 1
  private pinchCenterX: number = 0
  private pinchCenterY: number = 0
  private pinchStartFov: number = 60
  private pinchLastNativePushMs: number = 0
  private pinchNativePushPending: boolean = false
  // 双指手势歧义消解：捏合缩放 vs 双指上下滑调整星点亮度（满屏行程 1.5x 增益）
  private twoFingerMode: number = 0
  private twoFingerStartX0: number = 0
  private twoFingerStartY0: number = 0
  private twoFingerStartX1: number = 0
  private twoFingerStartY1: number = 0
  private twoFingerStartDist: number = 0
  private twoFingerStartCenterX: number = 0
  private twoFingerStartCenterY: number = 0
  private twoFingerBrightnessStart: number = 0.5
  private arBlendCached: number = 0.55
  private arAlignDragging: boolean = false
  private starBrightnessCached: number = 0.5
  private brightnessLastNativePushMs: number = 0
  private brightnessNativePushPending: boolean = false
  /** 缩放 FOV 读数与触摸反馈圈的 UI 节流时间戳，避免 120Hz 触控触发宿主根组件高频重排 */
  private lastFovHintMs: number = 0
  private lastFovUiPushMs: number = 0
  private lastFovUiText: string = ''
  private lastTouchFeedbackPushMs: number = 0
  private touchFeedbackMultiShown: boolean = false
  private longPressLensTimer: number = -1
  private longPressLensOwned: boolean = false
  private nativeDragActive: boolean = false
  private lastDragCommandMs: number = 0
  private dragFilteredX: number = 0
  private dragFilteredY: number = 0
  private dragLastRawX: number = 0
  private dragLastRawY: number = 0
  private dragLastSampleMs: number = 0
  private dragLogCount: number = 0
  // 面板标题栏拖动（仅 handleSkyTouch 使用；panelOffsetX/Y 仍是宿主 @State，经 hooks 读写）
  private panelDragging: boolean = false
  private panelDragStartX: number = 0
  private panelDragStartY: number = 0
  private panelDragStartOffsetX: number = 0
  private panelDragStartOffsetY: number = 0

  private mouseSkyPressed: boolean = false
  private mouseSkyMoved: boolean = false
  private mouseSkyStartX: number = 0
  private mouseSkyStartY: number = 0
  private mouseSkyLastX: number = 0
  private mouseSkyLastY: number = 0
  private mouseSkyLastSampleMs: number = 0
  private mouseRightPressed: boolean = false
  private mouseRightStartX: number = 0
  private mouseRightStartY: number = 0
  private lastPointerPositionMs: number = 0
  private axisOwner: SkyGestureOwner = SkyGestureOwner.None
  private axisPinchActive: boolean = false
  private axisChanged: boolean = false
  private axisPinchLastScale: number = 1
  private axisBoundaryLogCount: number = 0

  constructor(commandPort: CommandPort, _nightModeStore: NightModeStore, hooks: SkyInputHostHooks) {
    this.commandPort = commandPort
    this.hooks = hooks
  }

  private isSpectralLensActiveSafe(): boolean {
    try {
      return AppStorage.get<boolean>('stellariumSpectralLensActive') === true
    } catch (_) {
      return false
    }
  }

  private hasAppStorage(): boolean {
    try {
      AppStorage.get<boolean>('stellariumSpectralLensActive')
      return true
    } catch (_) {
      return false
    }
  }

  private cancelLongPressLensTimer(): void {
    if (this.longPressLensTimer >= 0) {
      clearTimeout(this.longPressLensTimer)
      this.longPressLensTimer = -1
    }
  }

  private scheduleLongPressLens(downX: number, downY: number): void {
    this.cancelLongPressLensTimer()
    this.longPressLensOwned = false
    if (!this.hasAppStorage()) return
    if (this.hooks.panelVisible() || this.hooks.polarScopeVisible() || this.hooks.angleMeasureEnabled()) return
    if (this.isSpectralLensActiveSafe()) return
    const skyW = Math.max(1, this.hooks.skyWidth())
    const skyH = Math.max(1, this.hooks.skyHeight())
    if (downX < SkyInputController.EDGE_PALM_GUARD_VP || downX > skyW - SkyInputController.EDGE_PALM_GUARD_VP ||
        downY < SkyInputController.EDGE_PALM_GUARD_VP) {
      return
    }
    this.longPressLensTimer = setTimeout(() => {
      this.longPressLensTimer = -1
      if (this.gestureOwner !== SkyGestureOwner.Sky || this.touchMoved || this.pinchActive ||
          this.twoFingerMode !== SkyInputController.TWO_FINGER_NONE) {
        return
      }
      const nx = clamp(downX / Math.max(1, this.hooks.skyWidth()), 0.12, 0.88)
      const ny = clamp(downY / Math.max(1, this.hooks.skyHeight()), 0.14, 0.80)
      this.longPressLensOwned = true
      this.touchMoved = true
      this.nativeDragActive = false
      this.hooks.setSkyTouchFeedback(false)
      this.hooks.setSkyTouchFeedbackMulti(false)
      this.resetSkyTapSequence()
      hilog.info(0x0000, 'StellariumArkUI', '[SpectralLens] long-press bloom at ' + nx.toFixed(3) + ',' + ny.toFixed(3))
      try {
        AppStorage.setOrCreate('stellariumSpectralLensLaunchX', nx)
        AppStorage.setOrCreate('stellariumSpectralLensLaunchY', ny)
        AppStorage.setOrCreate('stellariumSpectralLensBloomToken', Date.now())
        AppStorage.setOrCreate('stellariumSpectralLensActive', true)
      } catch (_) {
        // Node unit test environment without ArkUI AppStorage
      }
    }, SkyInputController.LONG_PRESS_LENS_MS)
  }

  // ── 宿主生命周期收口 ──
  // 唯一的定时器句柄 skyInertiaTimer 仅在 stopSkyInertia() 内被 clearInterval；
  stop(): void {
    this.cancelLongPressLensTimer()
    this.longPressLensOwned = false
    this.finishSkyAxis(true)
    this.finishSkyMouse(true)
    this.finishTwoFingerBrightness()
    this.twoFingerMode = SkyInputController.TWO_FINGER_NONE
    this.stopSkyInertia()
  }

  resetSkyTapSequence(): void {
    this.lastSkyTapAt = 0
  }

  private isSkyDoubleTap(x: number, y: number): boolean {
    const now = Date.now()
    const tapInterval = this.lastSkyTapAt > 0 ? now - this.lastSkyTapAt : 0
    const withinTime = this.lastSkyTapAt > 0 && tapInterval <= 360
    const withinDistance = distance(x, y, this.lastSkyTapX, this.lastSkyTapY) <= 28
    if (this.lastSkyTapAt > 0) {
      hilog.info(0x0000, 'StellariumArkUI', 'sky tap interval=' + tapInterval.toString() +
        'ms distance=' + distance(x, y, this.lastSkyTapX, this.lastSkyTapY).toFixed(1) +
        ' double=' + (withinTime && withinDistance).toString())
    }
    if (withinTime && withinDistance) {
      this.resetSkyTapSequence()
      return true
    }
    this.lastSkyTapAt = now
    this.lastSkyTapX = x
    this.lastSkyTapY = y
    return false
  }

  handleSkyTap(x: number, y: number, source: string = 'touch'): void {
    if (this.hooks.angleMeasureEnabled()) {
      this.hooks.measureAngleAt(x, y)
      return
    }
    if (this.isSkyDoubleTap(x, y)) {
      this.hooks.clearSkySelectionFromDoubleTap(x, y)
      return
    }
    this.hooks.requestSkySelection(x, y, source)
  }

  handleSkyMouse(event: MouseEvent): void {
    if (event.action === MouseAction.CANCEL) {
      this.mouseRightPressed = false
      this.hooks.onSkyHoverClear?.()
      this.finishSkyMouse(true)
      return
    }
    const x = event.x
    const y = event.y
    if (!Number.isFinite(x) || !Number.isFinite(y)) { return }
    if (event.action === MouseAction.Move) {
      if (!this.hooks.isUiPoint(x, y)) {
        const now = Date.now()
        if (now - this.lastPointerPositionMs >= 32) {
          this.lastPointerPositionMs = now
          this.commandPort.fire('setPointerPosition', Math.round(x).toString() + '|' + Math.round(y).toString())
        }
        if (!this.mouseSkyPressed && !this.mouseRightPressed) {
          this.hooks.onSkyHoverMove?.(x, y)
        }
      } else {
        this.hooks.onSkyHoverClear?.()
      }
    } else if (event.action === MouseAction.Press) {
      this.hooks.onSkyHoverClear?.()
    }
    if (!this.hooks.navigationMouseEnabled()) {
      this.mouseRightPressed = false
      this.finishSkyMouse(true)
      return
    }
    // 桌面端星图右键取消选中（经典 Stellarium 交互，不干扰 UI 区域与左键拖拽）。
    if (event.action === MouseAction.Press && event.button === MouseButton.Right) {
      this.mouseRightPressed = !this.mouseSkyPressed && !this.hooks.isUiPoint(x, y)
      this.mouseRightStartX = x
      this.mouseRightStartY = y
      return
    }
    if (event.action === MouseAction.Release && event.button === MouseButton.Right) {
      const wasPressed = this.mouseRightPressed
      this.mouseRightPressed = false
      if (wasPressed && !this.mouseSkyPressed && distance(x, y, this.mouseRightStartX, this.mouseRightStartY) <= 8 && !this.hooks.isUiPoint(x, y)) {
        this.resetSkyTapSequence()
        this.hooks.clearSkySelectionFromDoubleTap(x, y)
      }
      return
    }
    if (event.action === MouseAction.Press && event.button === MouseButton.Left) {
      this.mouseRightPressed = false
      this.finishSkyAxis(true)
      this.finishSkyMouse(true)
      this.mouseSkyPressed = !this.hooks.isUiPoint(x, y)
      if (!this.mouseSkyPressed) { this.resetSkyTapSequence() }
      this.mouseSkyMoved = false
      this.mouseSkyStartX = x
      this.mouseSkyStartY = y
      this.mouseSkyLastX = x
      this.mouseSkyLastY = y
      this.mouseSkyLastSampleMs = Date.now()
      this.dragVelocitySampleValid = false
      if (this.mouseSkyPressed) {
        this.stopSkyInertia()
        this.hooks.cancelSelectedObjectUiChange()
        this.commandPort.fire('beginSkyGesture')
        this.hooks.pauseDetailRefreshForSkyDrag()
      }
      return
    }
    if (event.action === MouseAction.Move && this.mouseSkyPressed) {
      if (event.pressedButtons !== undefined && event.pressedButtons.indexOf(MouseButton.Left) < 0) {
        this.finishSkyMouse(true)
        return
      }
      const moveDistance = distance(x, y, this.mouseSkyStartX, this.mouseSkyStartY)
      if (moveDistance > 3) {
        this.resetSkyTapSequence()
        if (!this.mouseSkyMoved && this.hooks.gyroscopeEnabled()) {
          this.hooks.stopGyroscope(true)
          this.hooks.flashHint('已退出陀螺仪')
        }
        this.mouseSkyMoved = true
        const now = Date.now()
        const dt = Math.max(1, now - this.mouseSkyLastSampleMs)
        const vx = (x - this.mouseSkyLastX) / dt
        const vy = (y - this.mouseSkyLastY) / dt
        this.dragVelocityX = this.dragVelocityX * 0.35 + vx * 0.65
        this.dragVelocityY = this.dragVelocityY * 0.35 + vy * 0.65
        this.dragVelocitySampleValid = dt >= 8 && dt <= 220
        this.commandPort.fire('dragView', Math.round(this.mouseSkyLastX).toString() + '|' +
          Math.round(this.mouseSkyLastY).toString() + '|' + Math.round(x).toString() + '|' + Math.round(y).toString())
        this.mouseSkyLastX = x
        this.mouseSkyLastY = y
        this.mouseSkyLastSampleMs = now
      }
      return
    }
    if (event.action === MouseAction.Release && event.button === MouseButton.Left && this.mouseSkyPressed) {
      if (!this.mouseSkyMoved && !this.hooks.isUiPoint(x, y)) {
        this.handleSkyTap(x, y, 'mouse')
      } else if (this.mouseSkyMoved) {
        if (Date.now() - this.mouseSkyLastSampleMs > 90) {
          this.dragVelocityX *= 0.35
          this.dragVelocityY *= 0.35
        }
        this.startSkyInertia()
      }
      this.finishSkyMouse(false)
    }
  }

  private finishSkyMouse(cancelled: boolean): void {
    if (!this.mouseSkyPressed) { return }
    this.mouseSkyPressed = false
    if (cancelled) {
      this.stopSkyInertia()
      this.resetSkyTapSequence()
    } else if (this.mouseSkyMoved) {
      this.hooks.scheduleRecordingViewCheckpoint(this.nativeSkyInertiaActive ? 1100 : 180)
    }
    this.mouseSkyMoved = false
    this.hooks.resumeDetailRefreshAfterSkyDrag()
  }

  private finishSkyAxis(cancelled: boolean): void {
    if (this.axisPinchActive) {
      this.commandPort.fire('endPinch')
      this.hooks.scheduleSkyTextureStatusCheck()
      this.hooks.requestFieldOfView((fov: number): void => {
        this.hooks.setFovSliderValue(fov)
        this.hooks.setCurrentFovText(fov.toFixed(1) + '°')
      })
    }
    if (this.axisOwner === SkyGestureOwner.Sky) {
      this.hooks.resumeDetailRefreshAfterSkyDrag()
      if (!cancelled && this.axisChanged) { this.hooks.scheduleRecordingViewCheckpoint(180) }
    }
    this.axisOwner = SkyGestureOwner.None
    this.axisPinchActive = false
    this.axisPinchLastScale = 1
    this.axisChanged = false
  }

  private skyAxisPinchScale(event: AxisEvent): number {
    let scale = event.axisPinch ?? 0
    if (!Number.isFinite(scale) || scale <= 0) {
      try { scale = event.getPinchAxisScaleValue() } catch (_) { scale = 0 }
    }
    return Number.isFinite(scale) && scale > 0 ? scale : 0
  }

  handleSkyAxis(event: AxisEvent): void {
    if (this.axisBoundaryLogCount < 32 &&
      (event.action === AxisAction.BEGIN || event.action === AxisAction.END || event.action === AxisAction.CANCEL)) {
      this.axisBoundaryLogCount += 1
      hilog.info(0x0000, 'StellariumArkUI',
        '[SKY_AXIS] sourceTool=%{public}d action=%{public}d pinch=%{public}s horizontal=%{public}s vertical=%{public}s x=%{public}s y=%{public}s owner=%{public}d ui=%{public}s',
        event.sourceTool, event.action, this.skyAxisPinchScale(event).toString(),
        event.getHorizontalAxisValue().toString(), event.getVerticalAxisValue().toString(),
        event.x.toString(), event.y.toString(), this.axisOwner, this.hooks.isUiPoint(event.x, event.y).toString())
    }
    if (event.action === AxisAction.CANCEL) {
      this.finishSkyAxis(true)
      return
    }
    const ending = event.action === AxisAction.END
    if (!ending && event.action !== AxisAction.BEGIN && event.action !== AxisAction.UPDATE) { return }
    if (event.action === AxisAction.BEGIN) {
      this.hooks.onSkyHoverClear?.()
      this.finishSkyAxis(true)
    }
    const x = event.x
    const y = event.y
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      if (ending) { this.finishSkyAxis(false) }
      return
    }
    const pinchScale = this.skyAxisPinchScale(event)
    const horizontal = event.getHorizontalAxisValue()
    const vertical = event.getVerticalAxisValue()
    const wheel = event.sourceTool === SourceTool.MOUSE ||
      (event.sourceTool === SourceTool.Unknown && Number.isFinite(event.scrollStep ?? 0) && (event.scrollStep ?? 0) > 0)
    if (wheel && pinchScale === 0 && !this.axisPinchActive) {
      if (ending) { this.finishSkyAxis(false); return }
      if (this.hooks.navigationMouseZoomEnabled() && !this.hooks.isUiPoint(x, y) &&
        Number.isFinite(vertical) && Math.abs(vertical) > 0.001) {
        this.stopSkyInertia()
        this.resetSkyTapSequence()
        this.hooks.cancelSelectedObjectUiChange()
        this.hooks.zoomStep(vertical > 0 ? 1.12 : 0.89)
      }
      return
    }
    if (event.sourceTool !== SourceTool.TOUCHPAD && event.sourceTool !== SourceTool.Unknown && !wheel) { return }
    if (this.axisOwner === SkyGestureOwner.None) {
      if (ending) { return }
      const disabled = !this.hooks.navigationMouseEnabled() && !this.hooks.navigationMouseZoomEnabled()
      this.axisOwner = disabled || this.hooks.isUiPoint(x, y) ? SkyGestureOwner.Ui : SkyGestureOwner.Sky
      if (this.axisOwner === SkyGestureOwner.Sky) {
        this.finishSkyMouse(true)
        this.stopSkyInertia()
        this.resetSkyTapSequence()
        this.hooks.cancelSelectedObjectUiChange()
        this.commandPort.fire('beginSkyGesture')
        this.hooks.pauseDetailRefreshForSkyDrag()
      }
    }
    if (this.axisOwner === SkyGestureOwner.Sky) {
      const dimensions = Math.max(1, Math.round(this.hooks.skyWidth())).toString() + '|' +
        Math.max(1, Math.round(this.hooks.skyHeight())).toString()
      if (pinchScale > 0 && this.hooks.navigationMouseZoomEnabled()) {
        const anchor = '|' + x.toFixed(2) + '|' + y.toFixed(2) + '|' + dimensions
        if (!this.axisPinchActive) {
          this.commandPort.fire('zoomBy', '1|1' + anchor)
          this.axisPinchActive = true
        }
        if (pinchScale !== this.axisPinchLastScale) {
          this.commandPort.fire('zoomBy', pinchScale.toString() + '|0' + anchor)
          this.axisPinchLastScale = pinchScale
          this.axisChanged = true
        }
      } else if (pinchScale === 0 && !this.axisPinchActive && this.hooks.navigationMouseEnabled() &&
        Number.isFinite(horizontal) && Number.isFinite(vertical) &&
        (Math.abs(horizontal) > 0.001 || Math.abs(vertical) > 0.001)) {
        if (this.hooks.gyroscopeEnabled()) {
          this.hooks.stopGyroscope(true)
          this.hooks.flashHint('已退出陀螺仪')
        }
        this.commandPort.fire('panBy', (-horizontal).toFixed(2) + '|' + (-vertical).toFixed(2) + '|' + dimensions)
        this.axisChanged = true
      }
    }
    if (ending) { this.finishSkyAxis(false) }
  }


  // The floating panel sits above the sky touch surface.  Keep its gestures
  // owned by ArkUI so a Slider/Scroll drag can never become a sky pan.
  stopSkyInertia(resetVelocity: boolean = true): void {
    if (this.skyInertiaTimer !== 0) {
      clearInterval(this.skyInertiaTimer)
      this.skyInertiaTimer = 0
    }
    if (this.nativeSkyInertiaActive) {
      this.commandPort.fire('stopPanInertia', '')
      this.nativeSkyInertiaActive = false
    }
    if (resetVelocity) {
      this.dragVelocityX = 0
      this.dragVelocityY = 0
    }
  }

  startSkyInertia(): void {
    // Do not discard the velocity sampled from the gesture that just ended.
    this.stopSkyInertia(false)
    const initialSpeed = Math.sqrt(this.dragVelocityX * this.dragVelocityX + this.dragVelocityY * this.dragVelocityY)
    if (initialSpeed < 0.05 || !this.dragVelocitySampleValid || this.pinchActive) {
      return
    }
    this.nativeSkyInertiaActive = true
    this.commandPort.fire('startPanInertia',
      this.dragVelocityX.toFixed(4) + '|' + this.dragVelocityY.toFixed(4))
  }

  // ── 触屏主路径（dragFollowAlpha / emitFluidDrag / handleSkyTouch）──
  // 宿主布局/几何/store 读数经 hooks 取，宿主保留动作经 hooks 调。

  private dragFollowAlpha(dtMs: number): number {
    // Keep only a light stabilizer. The previous low-pass values made the
    // camera visibly trail behind the finger, especially beside an open menu.
    const base = this.hooks.isFoldTabletLayout() ? 0.96 : (this.hooks.isExpandedLayout() ? 0.97 : 0.94)
    return clamp(1 - Math.pow(1 - base, Math.max(1, dtMs) / 16.67), 0.88, 0.995)
  }

  private emitFluidDrag(targetX: number, targetY: number, now: number, sampleVelocity: boolean = true): void {
    const dt = this.dragLastSampleMs > 0 ? Math.max(1, now - this.dragLastSampleMs) : 16
    const rawDx = targetX - this.dragLastRawX
    const rawDy = targetY - this.dragLastRawY
    // Physical Pads have a large, high-density canvas. A small gain keeps the
    // sky responsive without changing the geometry of the native renderer.
    const gain = this.hooks.isExpandedLayout() ? 1.35 : (this.hooks.isFoldHoverLayout() ? 1.34 : 1.36)
    if (sampleVelocity && this.dragLastSampleMs > 0 && dt >= 8 && dt <= 220) {
      const vx = rawDx * gain / dt
      const vy = rawDy * gain / dt
      this.dragVelocityX = this.dragVelocityX * 0.35 + vx * 0.65
      this.dragVelocityY = this.dragVelocityY * 0.35 + vy * 0.65
      this.dragVelocitySampleValid = true
    }
    this.dragLastRawX = targetX
    this.dragLastRawY = targetY
    this.dragLastSampleMs = now

    const alpha = this.dragFollowAlpha(dt)
    const desiredX = this.dragFilteredX + rawDx * gain
    const desiredY = this.dragFilteredY + rawDy * gain
    const nextX = this.dragFilteredX + (desiredX - this.dragFilteredX) * alpha
    const nextY = this.dragFilteredY + (desiredY - this.dragFilteredY) * alpha
    if (Math.abs(nextX - this.dragFilteredX) < 0.25 && Math.abs(nextY - this.dragFilteredY) < 0.25) {
      return
    }
    this.commandPort.fire('dragView',
      Math.round(this.dragFilteredX).toString() + '|' +
      Math.round(this.dragFilteredY).toString() + '|' +
      Math.round(nextX).toString() + '|' +
      Math.round(nextY).toString())
    this.dragFilteredX = nextX
    this.dragFilteredY = nextY
    this.touchLastX = nextX
    this.touchLastY = nextY
  }

  private currentStarBrightness(): number {
    if (this.hooks.starBrightnessValue) {
      this.starBrightnessCached = clamp(this.hooks.starBrightnessValue(), 0, 1)
    }
    return this.starBrightnessCached
  }

  private beginTwoFingerGesture(x0: number, y0: number, x1: number, y1: number): void {
    this.resetSkyTapSequence()
    this.nativeDragActive = false
    this.stopSkyInertia()
    this.twoFingerMode = SkyInputController.TWO_FINGER_UNDECIDED
    this.twoFingerStartX0 = x0
    this.twoFingerStartY0 = y0
    this.twoFingerStartX1 = x1
    this.twoFingerStartY1 = y1
    this.twoFingerStartDist = distance(x0, y0, x1, y1)
    this.twoFingerStartCenterX = (x0 + x1) / 2
    this.twoFingerStartCenterY = (y0 + y1) / 2
    this.twoFingerBrightnessStart = (this.hooks.arCameraActive !== undefined && this.hooks.arCameraActive())
      ? clamp(this.hooks.arSkyBlendValue !== undefined ? this.hooks.arSkyBlendValue() : 0.55, 0, 1)
      : this.currentStarBrightness()
    this.brightnessNativePushPending = false
    this.pinchCenterX = this.twoFingerStartCenterX
    this.pinchCenterY = this.twoFingerStartCenterY
  }

  private startPinchFrom(centerX: number, centerY: number, startDist: number): void {
    this.twoFingerMode = SkyInputController.TWO_FINGER_PINCH
    this.pinchCenterX = centerX
    this.pinchCenterY = centerY
    this.pinchStartDistance = Math.max(1, startDist)
    this.pinchStartFov = clamp(this.hooks.fovSliderValue() > 0 ? this.hooks.fovSliderValue() : 60, 4, 180)
    this.pinchActive = true
    this.pinchLastScale = 1
    this.pinchLastNativePushMs = Date.now()
    this.pinchNativePushPending = false
    this.commandPort.fire('zoomBy', '1|1|' + this.pinchCenterX.toFixed(2) + '|' +
      this.pinchCenterY.toFixed(2) + '|' + Math.round(this.hooks.skyWidth()).toString() + '|' +
      Math.round(this.hooks.skyHeight()).toString())
  }

  private pushStarBrightnessToNative(normalized: number): void {
    const absScale = starBrightnessToAbsoluteScale(normalized)
    this.commandPort.fire('setAbsoluteStarScale', absScale.toFixed(3))
  }

  // AR 天空抠像始终允许；普通星点亮度仅在关闭现实星等时可调。
  private starBrightnessGestureAllowed(): boolean {
    if (this.hooks.arCameraActive !== undefined && this.hooks.arCameraActive()) return true
    return this.hooks.starBrightnessGestureEnabled === undefined ||
      this.hooks.starBrightnessGestureEnabled()
  }

  private applyTwoFingerBrightness(centerY: number, forceFlush: boolean): void {
    // 防御：手势锁定后若现实星等被打开，立即停止继续写入亮度。
    if (!this.starBrightnessGestureAllowed()) return
    const travelHeight = Math.max(320, this.hooks.skyHeight())
    // 双指竖向平行滑动：AR 模式下实时调节天空抠像分界点；非 AR 模式下调节星点亮度
    const delta = ((this.twoFingerStartCenterY - centerY) / travelHeight) * 1.5
    const next = clamp(this.twoFingerBrightnessStart + delta, 0, 1)
    if (this.hooks.arCameraActive !== undefined && this.hooks.arCameraActive()) {
      this.arBlendCached = next
      if (this.hooks.onArSkyBlendChange !== undefined) {
        this.hooks.onArSkyBlendChange(next, true)
      }
      return
    }
    this.starBrightnessCached = next
    if (this.hooks.onStarBrightnessChange) {
      this.hooks.onStarBrightnessChange(next, true)
    }
    this.brightnessNativePushPending = true
    const now = Date.now()
    if (forceFlush || now - this.brightnessLastNativePushMs >= 32) {
      this.pushStarBrightnessToNative(next)
      this.brightnessLastNativePushMs = now
      this.brightnessNativePushPending = false
    }
  }

  private finishTwoFingerBrightness(): void {
    if (this.twoFingerMode !== SkyInputController.TWO_FINGER_BRIGHTNESS) {
      return
    }
    if (!this.starBrightnessGestureAllowed()) {
      this.brightnessNativePushPending = false
      return
    }
    if (this.hooks.arCameraActive !== undefined && this.hooks.arCameraActive()) {
      if (this.hooks.onArSkyBlendChange !== undefined) {
        this.hooks.onArSkyBlendChange(this.arBlendCached, false)
      }
      return
    }
    if (this.brightnessNativePushPending) {
      this.pushStarBrightnessToNative(this.starBrightnessCached)
      this.brightnessNativePushPending = false
    }
    if (this.hooks.onStarBrightnessChange) {
      this.hooks.onStarBrightnessChange(this.starBrightnessCached, false)
    }
  }

  handleSkyTouch(event: TouchEvent): void {
    if (event.source === SourceType.Mouse) { return }
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) {
      return
    }

    if (event.type === TouchType.Down) {
      // 单指已在天空按下后第二指紧接着落屏：保留天空归属，无缝转入双指手势歧义消解。
      if (this.gestureOwner === SkyGestureOwner.Sky && points.length >= 2) {
        this.touchMoved = true
        const x0 = touchWindowX(points[0])
        const y0 = touchWindowY(points[0])
        const x1 = touchWindowX(points[1])
        const y1 = touchWindowY(points[1])
        this.hooks.setSkyTouchFeedbackMulti(this.hooks.skyTouchFeedback())
        this.hooks.setSkyTouchPoint(x0, y0)
        this.hooks.setSkyTouchPoint2(x1, y1)
        if (this.twoFingerMode === SkyInputController.TWO_FINGER_NONE) {
          this.beginTwoFingerGesture(x0, y0, x1, y1)
        }
        return
      }
      this.hooks.onSkyHoverClear?.()
      this.finishSkyAxis(true)
      this.finishSkyMouse(true)
      this.stopSkyInertia()
      const allowTouchFeedback = !this.hooks.panelVisible()
      const downX = touchWindowX(points[0])
      const downY = touchWindowY(points[0])
      // Panel header drag detection (before isUiPoint sidebar check).
      // Panels are bottom-anchored on tablet, so header drag only exists in compact layouts.
      if (this.hooks.panelVisible() && !this.hooks.isExpandedLayout()) {
        const pl = panelLeft(this.hooks.isExpandedLayout(), this.hooks.skyWidth(), this.hooks.panelWidth(), this.hooks.panelOffsetX(), this.hooks.edgeMargin())
        const pr = panelRight(this.hooks.isExpandedLayout(), this.hooks.skyWidth(), this.hooks.panelWidth(), this.hooks.panelOffsetX(), this.hooks.edgeMargin())
        const pt = panelTop(this.hooks.edgeMargin(), this.hooks.panelOffsetY())
        if (downX >= pl && downX <= pr && downY >= pt && downY <= pt + 48) {
          this.gestureOwner = SkyGestureOwner.PanelDrag
          this.panelDragging = true
          this.panelDragStartX = downX
          this.panelDragStartY = downY
          this.panelDragStartOffsetX = this.hooks.panelOffsetX()
          this.panelDragStartOffsetY = this.hooks.panelOffsetY()
          return
        }
      }
      // 左侧非手势缩放按钮（+放大 / −缩小）：与右上角快捷区同理，XComponent 吞掉
      // ArkUI onClick，必须在 Down 上按坐标分派，否则点击会穿到星图变成 selectAt。
      const zoomHit = this.hooks.skyZoomButtonAt(downX, downY)
      if (zoomHit.length > 0) {
        this.resetSkyTapSequence()
        this.gestureOwner = SkyGestureOwner.None
        this.hooks.setTouchStartedOnUi(true)
        this.hooks.setSkyTouchFeedback(false)
        this.hooks.setSkyTouchActive(false)
        if (zoomHit === 'in') {
          hilog.info(0x0000, 'StellariumArkUI', '[DIAG] sky zoom in via handleSkyTouch')
          this.hooks.zoomStep(0.8)
        } else {
          hilog.info(0x0000, 'StellariumArkUI', '[DIAG] sky zoom out via handleSkyTouch')
          this.hooks.zoomStep(1.25)
        }
        return
      }
      if (isDockPoint(downX, downY, this.hooks.polarScopeVisible(), this.hooks.isExpandedLayout(), this.hooks.skyWidth(), this.hooks.skyHeight(), this.hooks.panelVisible(), this.hooks.panelWidth(), this.hooks.panelOffsetX(), this.hooks.edgeMargin(), this.hooks.compactDockWidthPercent(), this.hooks.dockTop(), this.hooks.dockHeight())) {
        this.resetSkyTapSequence()
        this.gestureOwner = SkyGestureOwner.None
        this.hooks.setDockTouchActive(true)
        this.hooks.setTouchStartedOnUi(true)
        this.hooks.setSkyTouchFeedback(false)
        this.hooks.setSkyTouchActive(false)
        return
      }
      if (this.hooks.isUiPoint(downX, downY)) {
        this.resetSkyTapSequence()
        this.gestureOwner = SkyGestureOwner.Ui
        this.hooks.setTouchStartedOnUi(true)
        // A UI touch must never inherit sky-drag ownership. This branch used to
        // set only touchStartedOnUi, unlike the dock branch below which also
        // clears the drag state: a gesture that began on the sky and lifted over
        // a panel left skyTouchActive set, so every later swipe *inside the panel*
        // cleared the "!skyTouchActive" gate in the move handler and panned the
        // star map along with the list.
        this.hooks.setSkyTouchFeedback(false)
        this.hooks.setSkyTouchActive(false)
        this.hooks.setSkyDragging(false)
        this.nativeDragActive = false
        // 右上角快捷按钮（陀螺仪/音频）：若 XComponent 兜底透传了触摸，按实际槽位路由。
        if (this.hooks.isCompactTopQuickPoint(downX, downY)) {
          let quickId = ''
          if (this.hooks.compactQuickIdAt !== undefined) {
            quickId = this.hooks.compactQuickIdAt(downX, downY)
          } else if (!this.hooks.isExpandedLayout()) {
            const qx = this.hooks.compactTopQuickX()
            const qy = compactTopQuickY()
            if (downX >= qx && downX <= qx + 44) {
              if (downY >= qy && downY <= qy + 44) quickId = 'gyro'
              else if (downY >= qy + 54 && downY <= qy + 54 + 44) quickId = 'audio'
            }
          }
          if (quickId === 'gyro') {
            hilog.info(0x0000, 'StellariumArkUI', '[DIAG] gyro tap via handleSkyTouch')
            this.hooks.resetPanelIdle()
            this.hooks.toggleGyroscope(!this.hooks.gyroscopeEnabled())
            return
          }
          if (quickId === 'audio') {
            hilog.info(0x0000, 'StellariumArkUI', '[DIAG] audio tap via handleSkyTouch')
            this.hooks.resetPanelIdle()
            this.hooks.toggleMusic()
            this.hooks.flashHint(this.hooks.musicHintText())
            return
          }
        }
        return
      }
      this.hooks.setSkyTouchActive(true)
      this.gestureOwner = SkyGestureOwner.Sky
      // 本次手势归属只由本次 Down 的几何决定。旧实现把 UI 归属存在全局的 touchStartedOnUi 里，
      // 而该手势的 Up 会被 `!skyTouchActive` 早退吞掉、来不及清理；残留的 true 会让下一次
      // 天空手势被误判为 UI——既不拖动也不点选。这里显式清零，禁止跨手势继承。
      this.hooks.setTouchStartedOnUi(false)
      this.hooks.setSkyDragging(true)
      this.hooks.cancelSelectedObjectUiChange()
      this.commandPort.fire('beginSkyGesture')
      this.hooks.pauseDetailRefreshForSkyDrag()
      this.touchStartX = downX
      this.touchStartY = downY
      this.touchLastX = this.touchStartX
      this.touchLastY = this.touchStartY
      this.touchDownMs = Date.now()
      this.touchMoved = false
      this.pinchActive = false
      this.twoFingerMode = SkyInputController.TWO_FINGER_NONE
      this.brightnessNativePushPending = false
      this.commandPort.fire('endPinch')
      this.nativeDragActive = false
      this.lastDragCommandMs = 0
      this.dragFilteredX = downX
      this.dragFilteredY = downY
      this.dragLastRawX = downX
      this.dragLastRawY = downY
      this.dragLastSampleMs = Date.now()
      this.dragVelocityX = 0
      this.dragVelocityY = 0
      this.dragVelocitySampleValid = false
      this.dragLogCount = 0
      this.hooks.setSkyTouchFeedback(allowTouchFeedback)
      this.hooks.setSkyTouchPoint(downX, downY)
      this.hooks.setSkyTouchFeedbackMulti(allowTouchFeedback && points.length >= 2)
      hilog.info(0x0000, 'StellariumArkUI', 'sky touch down at ' + Math.round(this.touchStartX).toString() + ',' + Math.round(this.touchStartY).toString() + ' sky=' + this.hooks.skyWidth().toString() + 'x' + this.hooks.skyHeight().toString())
      if (points.length >= 2) {
        this.cancelLongPressLensTimer()
        const x1 = touchWindowX(points[1])
        const y1 = touchWindowY(points[1])
        this.hooks.setSkyTouchPoint2(x1, y1)
        this.beginTwoFingerGesture(downX, downY, x1, y1)
      } else {
        this.scheduleLongPressLens(downX, downY)
      }
      return
    }

    if ((event.type === TouchType.Up || event.type === TouchType.Cancel) && this.hooks.dockTouchActive()) {
      const x = touchWindowX(points[0])
      const y = touchWindowY(points[0])
      this.hooks.setDockTouchActive(false)
      this.hooks.setTouchStartedOnUi(false)
      if (event.type === TouchType.Up) {
        const dockItem = this.hooks.dockActionAt(x, y)
        if (dockItem !== null) { this.hooks.activateDockAction(dockItem) }
      }
      return
    }
    if (this.gestureOwner !== SkyGestureOwner.Sky && this.gestureOwner !== SkyGestureOwner.PanelDrag) {
      // Ui / None 归属的手势：Move 忽略即可；Up/Cancel 清掉归属与拖动态，防跨手势残留。
      if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.gestureOwner = SkyGestureOwner.None
        this.nativeDragActive = false
        this.panelDragging = false
        this.hooks.setTouchStartedOnUi(false)
        this.hooks.setDockTouchActive(false)
        this.hooks.setSkyTouchFeedback(false)
        this.hooks.setSkyTouchFeedbackMulti(false)
        this.hooks.setSkyDragging(false)
        this.hooks.resumeDetailRefreshAfterSkyDrag()
      }
      return
    }

    if (event.type === TouchType.Move) {
      const x = touchWindowX(points[0])
      const y = touchWindowY(points[0])
      if (this.gestureOwner === SkyGestureOwner.PanelDrag) {
        this.hooks.setTouchStartedOnUi(false)
        this.hooks.setPanelOffset(this.panelDragStartOffsetX + (x - this.panelDragStartX),
          this.panelDragStartOffsetY + (y - this.panelDragStartY))
        return
      }
      const feedbackOn = this.hooks.skyTouchFeedback()
      const moveNow = Date.now()
      const shouldPushFeedback = feedbackOn && (moveNow - this.lastTouchFeedbackPushMs >= 33)
      if (points.length >= 2) {
        this.cancelLongPressLensTimer()
        this.longPressLensOwned = false
        const x1 = touchWindowX(points[1])
        const y1 = touchWindowY(points[1])
        if (feedbackOn) {
          if (!this.touchFeedbackMultiShown) {
            this.touchFeedbackMultiShown = true
            this.hooks.setSkyTouchFeedbackMulti(true)
            this.hooks.setSkyTouchPoint(x, y)
            this.hooks.setSkyTouchPoint2(x1, y1)
            this.lastTouchFeedbackPushMs = moveNow
          } else if (shouldPushFeedback) {
            this.hooks.setSkyTouchPoint(x, y)
            this.hooks.setSkyTouchPoint2(x1, y1)
            this.lastTouchFeedbackPushMs = moveNow
          }
        }
        const centerX = (x + x1) / 2
        const centerY = (y + y1) / 2
        this.pinchCenterX = centerX
        this.pinchCenterY = centerY
        this.nativeDragActive = false
        this.stopSkyInertia()
        this.touchMoved = true
        const currentDistance = distance(x, y, x1, y1)
        if (this.twoFingerMode === SkyInputController.TWO_FINGER_NONE) {
          this.beginTwoFingerGesture(x, y, x1, y1)
          return
        }
        if (this.twoFingerMode === SkyInputController.TWO_FINGER_UNDECIDED) {
          const dy0 = y - this.twoFingerStartY0
          const dy1 = y1 - this.twoFingerStartY1
          const centerDx = centerX - this.twoFingerStartCenterX
          const centerDy = centerY - this.twoFingerStartCenterY
          const distDelta = Math.abs(currentDistance - this.twoFingerStartDist)
          const evidence = Math.max(distDelta, Math.abs(centerDy), Math.abs(centerDx))
          if (evidence < 14) {
            return
          }
          // 双指同向竖向平行滑动（且竖向位移显著大于横向与间距变化）→ 锁定亮度调节；否则锁定捏合缩放。
          const sameVerticalDir = (dy0 * dy1) > 0 && Math.abs(dy0) >= 8 && Math.abs(dy1) >= 8
          if (sameVerticalDir &&
              Math.abs(centerDy) >= Math.abs(centerDx) * 1.15 &&
              Math.abs(centerDy) >= distDelta * 1.15) {
            // 现实星等开启时星点亮度固定 1.0×：识别为亮度手势但整体忽略。
            // AR 模式仍用同一手势调节天空抠像分界点，不受此限制。
            if (!this.starBrightnessGestureAllowed()) {
              this.twoFingerMode = SkyInputController.TWO_FINGER_SUPPRESSED
              return
            }
            this.twoFingerMode = SkyInputController.TWO_FINGER_BRIGHTNESS
            this.applyTwoFingerBrightness(centerY, true)
            return
          }
          this.startPinchFrom(centerX, centerY, Math.max(1, this.twoFingerStartDist))
          // 进入捏合分支后顺延更新当前帧缩放比，避免首帧顿挫
        }
        if (this.twoFingerMode === SkyInputController.TWO_FINGER_SUPPRESSED) {
          return
        }
        if (this.twoFingerMode === SkyInputController.TWO_FINGER_BRIGHTNESS) {
          this.applyTwoFingerBrightness(centerY, false)
          return
        }
        if (!this.pinchActive || this.pinchStartDistance <= 1) {
          this.startPinchFrom(centerX, centerY, currentDistance)
        } else {
          const scale = currentDistance / this.pinchStartDistance
          this.pinchLastScale = scale
          this.pinchNativePushPending = true
          // 8ms 推送节流配合 C++ s_pendingZoomCommand 最新值合并，保证 60-120fps 跟手无积压。
          if (moveNow - this.pinchLastNativePushMs >= 8) {
            this.commandPort.fire('zoomBy', scale.toString() + '|0|' + this.pinchCenterX.toFixed(2) + '|' +
              this.pinchCenterY.toFixed(2) + '|' + Math.round(this.hooks.skyWidth()).toString() + '|' +
              Math.round(this.hooks.skyHeight()).toString())
            this.pinchLastNativePushMs = moveNow
            this.pinchNativePushPending = false
          }
          // FOV 文本与滑块 @State 按 80ms 节流刷新，避免 120Hz 触控触发宿主全树重排。
          if (moveNow - this.lastFovUiPushMs >= 80) {
            const estimatedFov = clamp(this.pinchStartFov / Math.max(0.25, scale), 4, 180)
            const nextText = estimatedFov.toFixed(1) + '°'
            if (nextText !== this.lastFovUiText) {
              this.lastFovUiText = nextText
              this.hooks.setFovSliderValue(estimatedFov)
              this.hooks.setCurrentFovText(nextText)
            }
            this.lastFovUiPushMs = moveNow
          }
        }
        return
      }
      if (shouldPushFeedback) {
        this.hooks.setSkyTouchPoint(x, y)
        this.lastTouchFeedbackPushMs = moveNow
      }
      if (this.touchFeedbackMultiShown) {
        this.touchFeedbackMultiShown = false
        this.hooks.setSkyTouchFeedbackMulti(false)
      }
      // 双指手势中若先抬起一指，抑制残留单指移动，避免星图跳动。
      if (this.twoFingerMode !== SkyInputController.TWO_FINGER_NONE) {
        return
      }

      // 长按呼出多光谱透视镜后，手指不抬起直接滑动即实时拖动圆镜，不旋转底层星空。
      if (this.longPressLensOwned) {
        const nx = clamp(x / Math.max(1, this.hooks.skyWidth()), 0.12, 0.88)
        const ny = clamp(y / Math.max(1, this.hooks.skyHeight()), 0.14, 0.80)
        try {
          AppStorage.setOrCreate('stellariumSpectralLensLivePos', nx.toFixed(4) + '|' + ny.toFixed(4))
        } catch (_) {
          // ignore in Node test
        }
        return
      }

      const totalMove = distance(x, y, this.touchStartX, this.touchStartY)
      if (totalMove > 12) {
        this.cancelLongPressLensTimer()
      }
      // 阈值放宽到 16vp:uitest/mock 注入的触摸常有几像素位移,
      // 4vp 会把"轻点"误判成"拖动",导致 selectAt 不触发。
      if (totalMove > 16) {
        this.resetSkyTapSequence()
        this.hooks.cancelSelectedObjectUiChange()
        const inArCamera = this.hooks.arCameraActive !== undefined && this.hooks.arCameraActive()
        if (inArCamera && this.hooks.onArAlignDrag !== undefined) {
          // AR 实景模式下：单指拖动改为星点/日月零偏校准，不再误关陀螺仪和相机！
          if (!this.touchMoved) {
            this.arAlignDragging = true
            this.touchLastX = x
            this.touchLastY = y
          }
          this.touchMoved = true
        } else {
          // Manual panning and sensor tracking must never drive the native
          // camera together. Leave gyro mode on the first real sky drag, while
          // keeping taps and pinch zoom available without changing its state.
          if (!this.touchMoved && this.hooks.gyroscopeEnabled()) {
            this.hooks.stopGyroscope(true)
            this.hooks.flashHint('已退出陀螺仪')
          }
          this.touchMoved = true
        }
      }
      if (this.arAlignDragging && !this.hooks.touchStartedOnUi() && this.hooks.onArAlignDrag !== undefined) {
        const dx = x - this.touchLastX
        const dy = y - this.touchLastY
        this.touchLastX = x
        this.touchLastY = y
        const shortSide = Math.max(240, Math.min(this.hooks.skyWidth(), this.hooks.skyHeight()))
        const curFov = clamp(this.hooks.fovSliderValue() > 0 ? this.hooks.fovSliderValue() : 45, 10, 120)
        const degPerPx = curFov / shortSide
        // 右拖 dx>0 -> 方位偏置 +deg -> 虚拟星点随手指向右移动；下拖 dy>0 -> 仰角偏置 +deg -> 虚拟星点随手指向下移动。
        const deltaAz = clamp(dx * degPerPx * 0.85, -6, 6)
        const deltaAlt = clamp(dy * degPerPx * 0.85, -4, 4)
        if (Math.abs(deltaAz) > 0.005 || Math.abs(deltaAlt) > 0.005) {
          this.hooks.onArAlignDrag(deltaAz, deltaAlt, true)
        }
        return
      }
      // Ownership is decided on Down: only a gesture that actually started on the
      // sky may pan it. Relying on skyTouchActive alone let a stale flag drag the
      // sky from inside a panel, so the origin is now part of the condition.
      if (this.touchMoved && !this.hooks.touchStartedOnUi()) {
        this.nativeDragActive = true
        const now = Date.now()
        if (now - this.lastDragCommandMs >= 16) {
          if (this.dragLogCount < 5) {
            hilog.info(0x0000, 'StellariumArkUI', 'dragView dx=' + Math.round(x - this.touchLastX).toString() + ' dy=' + Math.round(y - this.touchLastY).toString() + ' throttle=' + (now - this.lastDragCommandMs).toString() + 'ms')
            this.dragLogCount += 1
          }
          this.emitFluidDrag(x, y, now)
          this.lastDragCommandMs = now
        }
      }
      return
    }

    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.cancelLongPressLensTimer()
      const wasLongPressLens = this.longPressLensOwned
      this.longPressLensOwned = false
      const owner = this.gestureOwner
      this.gestureOwner = SkyGestureOwner.None
      if (wasLongPressLens) {
        try {
          AppStorage.setOrCreate('stellariumSpectralLensLivePos', 'END|' + Date.now().toString())
        } catch (_) {
          // ignore in Node test
        }
        this.hooks.setSkyTouchActive(false)
        this.hooks.setSkyTouchFeedback(false)
        this.hooks.setSkyTouchFeedbackMulti(false)
        this.hooks.setSkyDragging(false)
        this.hooks.resumeDetailRefreshAfterSkyDrag()
        return
      }
      const x = touchWindowX(points[0])
      const y = touchWindowY(points[0])
      const endedOnUi = this.hooks.isUiPoint(x, y)
      const wasTwoFinger = this.twoFingerMode !== SkyInputController.TWO_FINGER_NONE
      const wasTwoFingerBrightness = this.twoFingerMode === SkyInputController.TWO_FINGER_BRIGHTNESS
      const recordingViewChanged = (this.touchMoved && !wasTwoFingerBrightness) || this.pinchActive
      if (owner === SkyGestureOwner.PanelDrag) {
        this.panelDragging = false
        this.hooks.scheduleSelectedObjectForUiChange(160)
        return
      }
      // owner === Sky：天空手势的抬起收尾（惯性 / 点选 / 结束捏合 / 亮度收尾 / 尾部清理 / 检查点）。
      const upNowMs = Date.now()
      if (wasTwoFinger || this.pinchActive) {
        this.lastMultiTouchEndMs = upNowMs
      }
      const wasArAlignDrag = this.arAlignDragging
      this.arAlignDragging = false
      if (wasArAlignDrag) {
        if (this.hooks.onArAlignDrag !== undefined) {
          this.hooks.onArAlignDrag(0, 0, false)
        }
      } else if (wasTwoFingerBrightness) {
        this.finishTwoFingerBrightness()
      } else if (this.nativeDragActive && event.type === TouchType.Up) {
        this.emitFluidDrag(x, y, upNowMs, false)
        this.startSkyInertia()
      } else if (event.type === TouchType.Cancel) {
        this.stopSkyInertia()
      } else if (!this.touchMoved && !this.pinchActive && !wasTwoFinger && !endedOnUi &&
          upNowMs - this.hooks.lastInfoWinCloseMs() > 320) {
        const tapDurationMs = this.touchDownMs > 0 ? upNowMs - this.touchDownMs : 0
        const upDrift = distance(x, y, this.touchStartX, this.touchStartY)
        const afterMultiTouchCooldown = this.lastMultiTouchEndMs === 0 ||
          (this.touchDownMs - this.lastMultiTouchEndMs) >= SkyInputController.MULTI_TOUCH_TAP_COOLDOWN_MS
        const skyW = this.hooks.skyWidth()
        const inPalmEdgeGuard = skyW > 64 && (
          this.touchStartX < SkyInputController.EDGE_PALM_GUARD_VP ||
          this.touchStartX > skyW - SkyInputController.EDGE_PALM_GUARD_VP ||
          this.touchStartY < SkyInputController.EDGE_PALM_GUARD_VP
        )
        if (tapDurationMs <= SkyInputController.MAX_TAP_DURATION_MS &&
            upDrift <= SkyInputController.TAP_SLOP_VP &&
            afterMultiTouchCooldown &&
            !inPalmEdgeGuard) {
          hilog.info(0x0000, 'StellariumArkUI', 'selectAt payload: ' +
            Math.round(this.touchStartX).toString() + '|' + Math.round(this.touchStartY).toString() + '|' +
            Math.round(skyW).toString() + '|' + Math.round(this.hooks.skyHeight()).toString())
          this.handleSkyTap(this.touchStartX, this.touchStartY, 'touch')
        }
      }
      if (this.pinchActive) {
        if (this.pinchNativePushPending) {
          this.commandPort.fire('zoomBy', this.pinchLastScale.toString() + '|0|' +
            this.pinchCenterX.toFixed(2) + '|' + this.pinchCenterY.toFixed(2) + '|' +
            Math.round(this.hooks.skyWidth()).toString() + '|' + Math.round(this.hooks.skyHeight()).toString())
        }
        this.commandPort.fire('endPinch')
        const finalFov = clamp(this.pinchStartFov / Math.max(0.25, this.pinchLastScale), 4, 180)
        const finalText = finalFov.toFixed(1) + '°'
        this.lastFovUiText = finalText
        this.hooks.setFovSliderValue(finalFov)
        this.hooks.setCurrentFovText(finalText)
        this.hooks.requestFieldOfView((fovDeg: number): void => {
          const synced = fovDeg.toFixed(1) + '°'
          this.lastFovUiText = synced
          this.hooks.setFovSliderValue(clamp(fovDeg, 4, 180))
          this.hooks.setCurrentFovText(synced)
        })
        this.hooks.scheduleSkyTextureStatusCheck()
      }
      this.twoFingerMode = SkyInputController.TWO_FINGER_NONE
      this.brightnessNativePushPending = false
      this.pinchActive = false
      this.pinchNativePushPending = false
      this.nativeDragActive = false
      this.touchFeedbackMultiShown = false
      this.lastTouchFeedbackPushMs = 0
      this.hooks.setSkyTouchActive(false)
      this.hooks.setSkyTouchFeedback(false)
      this.hooks.setSkyTouchFeedbackMulti(false)
      this.hooks.setSkyDragging(false)
      if (event.type === TouchType.Cancel) { this.resetSkyTapSequence() }
      this.hooks.resumeDetailRefreshAfterSkyDrag()
      if (event.type === TouchType.Up && recordingViewChanged) {
        this.hooks.scheduleRecordingViewCheckpoint(this.nativeSkyInertiaActive ? 1100 : 180)
      }
    }
  }
}
