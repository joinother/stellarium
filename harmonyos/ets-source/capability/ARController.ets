// AR 实景观星与预研控制器。
//
// 一期真实 AR 链路：Camera Kit（后置相机预览）→ OH_NativeImage → OpenGL ES 外部纹理
// → hello.cpp 单通 GPU 亮度感知融合 + 复用现有 SensorController 姿态与罗盘偏置微调。
// 隐私边界：仅在用户主动点击开启 AR 实景时才申请相机权限；退后台或关闭时立即释放相机。
import { common } from '@kit.AbilityKit'
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'
import { CommandPort } from '../bridge/CommandPort'
import { ARStore } from '../state/ARStore'
import { GyroStore } from '../state/GyroStore'
import { StellariumBridgeResponse } from '../common/types/StellariumTypes'
import { ArCameraService, ArCameraStartOptions } from './ArCameraService'

const AR_RESTORE_SNAPSHOT_FILE: string = 'ar_sky_restore_v1.json'
const AR_CALIBRATION_FILE: string = 'ar_calibration_v1.json'
const AR_LOG_DOMAIN: number = 0x0000
const AR_LOG_TAG: string = 'StellariumArkUI'

interface ArCalibrationRecord {
  gyroOffsetAz?: number
  gyroOffsetAlt?: number
  userFovOverrideDeg?: number
  focusMode?: string
  exposureBias?: number
  sceneLighting?: string
  previewMode?: string
  revealProgress?: number
  skyBlend?: number
}

// AR 能力探测 / 模式切换回包。
export interface ArPreviewBridgeResponse extends StellariumBridgeResponse {
  previewShell?: boolean
  previewOnly?: boolean
}

// 宿主 → 控制器回注：UI 提示、隐私/前后台门控、陀螺仪开关与星图状态读写。
export interface ARHostHooks {
  flashHint(text: ResourceStr): void
  canStartCamera(): boolean
  abilityContext(): common.UIAbilityContext | undefined
  isGyroEnabled(): boolean
  enableGyroForAr(): void
  setArLowLatencyGyro(enabled: boolean): void
  readSkyRestoreState(): ArSkyRestoreSnapshot
  applySkyRestoreState(snapshot: ArSkyRestoreSnapshot): void
  onArCameraActiveChanged(active: boolean): void
}

export interface ArSkyRestoreSnapshot {
  atmosphere: boolean
  landscape: boolean
  mistHorizon: boolean
  fogEffect: boolean
  auroraEnabled: boolean
  projection: string
  fovDeg: number
}

export class ARController {
  private store: ARStore
  private gyroStore: GyroStore
  private port: CommandPort
  private hooks: ARHostHooks
  private savedSkyState: ArSkyRestoreSnapshot | null = null
  private resumeAfterForeground: boolean = false
  private interruptedRestoreChecked: boolean = false
  private calibrationLoaded: boolean = false
  private userFovOverrideDeg: number = 0
  private lastAlignHintMs: number = 0

  constructor(store: ARStore, gyroStore: GyroStore, port: CommandPort, hooks: ARHostHooks) {
    this.store = store
    this.gyroStore = gyroStore
    this.port = port
    this.hooks = hooks
  }

  private calibrationPath(): string {
    const ctx = this.hooks.abilityContext()
    if (ctx === undefined || typeof ctx.filesDir !== 'string' || ctx.filesDir.trim().length === 0) {
      return ''
    }
    return `${ctx.filesDir.trim()}/${AR_CALIBRATION_FILE}`
  }

  private loadCalibrationIfNeeded(): void {
    if (this.calibrationLoaded) return
    const path = this.calibrationPath()
    if (path.length === 0) return
    this.calibrationLoaded = true
    try {
      if (!fileIo.accessSync(path)) return
      const stat = fileIo.statSync(path)
      if (stat.size <= 0 || stat.size > 8192) return
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      try {
        const buf = new ArrayBuffer(stat.size)
        const n = fileIo.readSync(file.fd, buf)
        if (n <= 0) return
        const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf, 0, n))
        const rec = JSON.parse(text) as ArCalibrationRecord
        if (rec === null || typeof rec !== 'object') return
        if (typeof rec.gyroOffsetAz === 'number' && Number.isFinite(rec.gyroOffsetAz)) {
          this.gyroStore.gyroOffsetAz = Math.max(-45, Math.min(45, Math.round(rec.gyroOffsetAz * 10) / 10))
        }
        if (typeof rec.gyroOffsetAlt === 'number' && Number.isFinite(rec.gyroOffsetAlt)) {
          this.gyroStore.gyroOffsetAlt = Math.max(-25, Math.min(25, Math.round(rec.gyroOffsetAlt * 10) / 10))
        }
        if (typeof rec.userFovOverrideDeg === 'number' && Number.isFinite(rec.userFovOverrideDeg) &&
          rec.userFovOverrideDeg >= 15 && rec.userFovOverrideDeg <= 100) {
          this.userFovOverrideDeg = Math.round(rec.userFovOverrideDeg * 10) / 10
          this.store.arCameraFovDeg = this.userFovOverrideDeg
        }
        if (rec.focusMode === 'infinity' || rec.focusMode === 'auto') {
          this.store.arFocusMode = rec.focusMode
          this.store.arFocusStatusText = rec.focusMode === 'auto' ? '连续自动对焦' : '无穷远锁焦'
        }
        if (typeof rec.exposureBias === 'number' && Number.isFinite(rec.exposureBias)) {
          this.store.arExposureBias = Math.max(-4, Math.min(4, Math.round(rec.exposureBias * 10) / 10))
        }
        if (rec.sceneLighting === 'auto' || rec.sceneLighting === 'night' || rec.sceneLighting === 'day') {
          this.store.arSceneLighting = rec.sceneLighting
        }
        if (rec.previewMode === 'overlay' || rec.previewMode === 'portal' ||
          rec.previewMode === 'depth' || rec.previewMode === 'sky-only') {
          this.store.arPreviewMode = rec.previewMode
        }
        if (typeof rec.revealProgress === 'number' && Number.isFinite(rec.revealProgress)) {
          this.store.arRevealProgress = Math.max(0, Math.min(1, rec.revealProgress))
        }
        if (typeof rec.skyBlend === 'number' && Number.isFinite(rec.skyBlend)) {
          this.store.arSkyBlend = Math.max(0, Math.min(1, rec.skyBlend))
        }
      } finally {
        fileIo.closeSync(file.fd)
      }
    } catch (err) {
      hilog.warn(AR_LOG_DOMAIN, AR_LOG_TAG, '[ar-cal] load failed: %{public}s', String(err))
    }
  }

  private persistCalibration(): void {
    const path = this.calibrationPath()
    if (path.length === 0) return
    const rec: ArCalibrationRecord = {
      gyroOffsetAz: this.gyroStore.gyroOffsetAz,
      gyroOffsetAlt: this.gyroStore.gyroOffsetAlt,
      userFovOverrideDeg: this.userFovOverrideDeg,
      focusMode: this.store.arFocusMode,
      exposureBias: this.store.arExposureBias,
      sceneLighting: this.store.arSceneLighting,
      previewMode: this.store.arPreviewMode,
      revealProgress: Math.round(this.store.arRevealProgress * 1000) / 1000,
      skyBlend: Math.round(this.store.arSkyBlend * 1000) / 1000
    }
    try {
      const encoded = new util.TextEncoder().encodeInto(JSON.stringify(rec))
      const file = fileIo.openSync(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
      try {
        fileIo.writeSync(file.fd, encoded.buffer)
      } finally {
        fileIo.closeSync(file.fd)
      }
    } catch (err) {
      hilog.warn(AR_LOG_DOMAIN, AR_LOG_TAG, '[ar-cal] save failed: %{public}s', String(err))
    }
  }

  private restoreSnapshotPath(): string {
    const ctx = this.hooks.abilityContext()
    if (ctx === undefined || typeof ctx.filesDir !== 'string' || ctx.filesDir.trim().length === 0) {
      return ''
    }
    return `${ctx.filesDir.trim()}/${AR_RESTORE_SNAPSHOT_FILE}`
  }

  private persistRestoreSnapshot(snap: ArSkyRestoreSnapshot): void {
    const path = this.restoreSnapshotPath()
    if (path.length === 0) return
    try {
      const encoded = new util.TextEncoder().encodeInto(JSON.stringify(snap))
      const file = fileIo.openSync(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
      try {
        fileIo.writeSync(file.fd, encoded.buffer)
      } finally {
        fileIo.closeSync(file.fd)
      }
    } catch (err) {
      hilog.warn(AR_LOG_DOMAIN, AR_LOG_TAG, '[ar-restore] persist snapshot failed: %{public}s', String(err))
    }
  }

  private clearPersistedRestoreSnapshot(): void {
    const path = this.restoreSnapshotPath()
    if (path.length === 0) return
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path)
      }
    } catch (_err) {
      // Non-fatal
    }
  }

  private readPersistedRestoreSnapshot(): ArSkyRestoreSnapshot | null {
    const path = this.restoreSnapshotPath()
    if (path.length === 0) return null
    try {
      if (!fileIo.accessSync(path)) return null
      const stat = fileIo.statSync(path)
      if (stat.size <= 0 || stat.size > 8192) return null
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      try {
        const buf = new ArrayBuffer(stat.size)
        const n = fileIo.readSync(file.fd, buf)
        if (n <= 0) return null
        const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf, 0, n))
        const parsed = JSON.parse(text) as ArSkyRestoreSnapshot
        if (parsed === null || typeof parsed !== 'object') return null
        return {
          atmosphere: parsed.atmosphere === true,
          landscape: parsed.landscape === true,
          mistHorizon: parsed.mistHorizon === true,
          fogEffect: parsed.fogEffect === true,
          auroraEnabled: parsed.auroraEnabled === true,
          projection: typeof parsed.projection === 'string' ? parsed.projection : '',
          fovDeg: Number.isFinite(parsed.fovDeg) && parsed.fovDeg >= 5 && parsed.fovDeg <= 150 ? parsed.fovDeg : 60
        }
      } finally {
        fileIo.closeSync(file.fd)
      }
    } catch (_err) {
      return null
    }
  }

  private applyRestoreSnapshot(snap: ArSkyRestoreSnapshot): void {
    this.port.fire('setAtmosphereFlag', snap.landscape ? 'landscape|1' : 'landscape|0')
    this.port.fire('setActionChecked', snap.mistHorizon ? 'actionShow_MistHorizon|1' : 'actionShow_MistHorizon|0')
    this.port.fire('setAtmosphereFlag', snap.atmosphere ? 'atmosphere|1' : 'atmosphere|0')
    this.port.fire('setAtmosphereFlag', snap.fogEffect ? 'fog|1' : 'fog|0')
    this.port.fire('setSkyDisplaySetting', snap.auroraEnabled ? 'auroraEnabled|1' : 'auroraEnabled|0')
    if (snap.projection.length > 0) {
      this.port.fire('setProjectionType', snap.projection)
    }
    this.port.fire('setFOV', snap.fovDeg.toFixed(1))
    this.hooks.applySkyRestoreState(snap)
  }

  // 启动兜底：若上次处于 AR 实景模式时被强杀/异常退出，引擎可能仍停留在透视投影或隐藏地景，
  // 本次引擎就绪后自动读取磁盘快照无损还原原投影、视场与天空图层。
  restoreInterruptedArSkyStateIfNeeded(): void {
    if (this.interruptedRestoreChecked || this.store.arCameraActive || this.store.arCameraStarting) return
    this.interruptedRestoreChecked = true
    const persisted = this.readPersistedRestoreSnapshot()
    if (persisted === null) return
    this.clearPersistedRestoreSnapshot()
    this.applyRestoreSnapshot(persisted)
    hilog.info(AR_LOG_DOMAIN, AR_LOG_TAG, '[ar-restore] restored interrupted AR sky state projection=%{public}s fov=%{public}s',
      persisted.projection, persisted.fovDeg.toFixed(1))
  }

  // 探测本机真实相机与华为 AR Engine 硬件能力，并加载持久化 AR 校准参数。
  loadCapabilities(): void {
    this.loadCalibrationIfNeeded()
    const hw = ArCameraService.getInstance().probeHardware(this.hooks.abilityContext())
    this.store.arCameraSupported = hw.cameraCoreSupported
    this.store.arEngineSlamSupported = hw.arEngineSlam
    this.store.arEngineDepthSupported = hw.arEngineDepth
    this.store.arEngineMeshSupported = hw.arEngineMesh
    this.store.arHardwareSummary = hw.summaryZh

    this.port.requestInteractive('getARCapabilities', '', (r: StellariumBridgeResponse) => {
      const data = r as ArPreviewBridgeResponse
      if (!this.store.arCameraActive) {
        this.store.arPreviewStatus = data.previewShell === true
          ? '实景相机通道已就绪；开启后自动标定镜头 FOV、锁定无穷远焦并启用昼夜智能融合。'
          : 'AR 实景通道就绪。'
      }
    }, () => {
      if (!this.store.arCameraActive) {
        this.store.arPreviewStatus = '实景相机通道已就绪。'
      }
    })
  }

  async toggleArCamera(): Promise<void> {
    if (this.store.arCameraActive) {
      await this.disableArCamera(true)
    } else {
      await this.enableArCamera()
    }
  }

  async enableArCamera(): Promise<void> {
    if (this.store.arCameraActive || this.store.arCameraStarting) return
    if (!this.hooks.canStartCamera()) {
      this.hooks.flashHint('请先完成隐私同意并在前台使用 AR 实景观星')
      return
    }
    const ctx = this.hooks.abilityContext()
    if (ctx === undefined) {
      this.hooks.flashHint('无法获取应用上下文，暂不可开启相机')
      return
    }

    this.loadCalibrationIfNeeded()
    if (this.store.arPreviewMode === 'off') {
      this.store.arPreviewMode = 'depth'
    }

    this.store.arCameraStarting = true
    this.store.arPreviewStatus = '正在启动后置相机与 GPU 实景融合…'
    const startOpts: ArCameraStartOptions = {
      blend: this.store.arSkyBlend,
      baseFovDeg: this.userFovOverrideDeg > 0 ? this.userFovOverrideDeg : this.store.arCameraFovDeg,
      useAutoFov: this.userFovOverrideDeg <= 0,
      arMode: this.store.arPreviewMode,
      revealProgress: this.store.arRevealProgress,
      sceneLighting: this.store.arSceneLighting,
      focusMode: this.store.arFocusMode,
      exposureBias: this.store.arExposureBias,
      preferredZoomRatio: this.store.arZoomRatio
    }
    const res = await ArCameraService.getInstance().start(ctx, startOpts)
    this.store.arCameraStarting = false

    if (!res.ok) {
      this.store.arCameraActive = false
      this.store.arPreviewStatus = res.reason
      this.hooks.flashHint(res.reason)
      return
    }

    this.store.arOpticalFovAutoDeg = res.derivedBaseFovDeg
    this.store.arOpticalFovCalibrated = res.opticalCalibrated
    this.store.arEquivalentFocalMm = res.equivalentFocalMm
    this.store.arZoomRatio = res.zoomRatio
    this.store.arZoomPresets = res.zoomPresets
    this.store.arFocusStatusText = res.focusStatusText
    this.store.arExposureSupported = res.exposureSupported
    this.store.arExposureMin = res.exposureMin
    this.store.arExposureMax = res.exposureMax
    this.store.arExposureBias = res.exposureBias
    if (this.userFovOverrideDeg <= 0) {
      this.store.arCameraFovDeg = res.derivedBaseFovDeg
    }

    // 保存进入 AR 前的地景/大气/视场/投影状态（同步落盘，防止强杀或异常退出后残留透视投影）
    if (this.savedSkyState === null) {
      this.savedSkyState = this.hooks.readSkyRestoreState()
      this.persistRestoreSnapshot(this.savedSkyState)
    }
    // 彻底隐藏虚拟地景、雾山地平线、明亮大气、雾气与高开销极光层；
    // 切换至与真实针孔摄像头数学一致的中心透视投影（ProjectionPerspective）并同步镜头真实短边视场角。
    this.port.fire('setAtmosphereFlag', 'landscape|0')
    this.port.fire('setActionChecked', 'actionShow_MistHorizon|0')
    this.port.fire('setAtmosphereFlag', 'atmosphere|0')
    this.port.fire('setAtmosphereFlag', 'fog|0')
    this.port.fire('setSkyDisplaySetting', 'auroraEnabled|0')
    this.port.fire('setProjectionType', 'ProjectionPerspective')
    this.port.fire('setFOV', this.store.arCameraFovDeg.toFixed(1))

    // 开启 AR 超低延迟姿态通道（120Hz + 44ms 前瞻预测），并在未开陀螺仪时自动启用
    this.hooks.setArLowLatencyGyro(true)
    if (!this.hooks.isGyroEnabled()) {
      this.hooks.enableGyroForAr()
    }

    this.store.arCameraActive = true
    this.store.arPreviewStatus = res.reason
    this.port.fire('setARMode', this.store.arPreviewMode)
    this.port.fire('setARRevealProgress', this.store.arRevealProgress.toFixed(3))
    this.hooks.onArCameraActiveChanged(true)
    this.hooks.flashHint('AR 实景已开启 · 单指拖动对齐亮星 · 双指上下滑调融合')
  }

  async disableArCamera(restoreSky: boolean): Promise<void> {
    const wasActive = this.store.arCameraActive || ArCameraService.getInstance().isRunning()
    this.resumeAfterForeground = false
    this.store.arCameraActive = false
    this.store.arCameraStarting = false
    this.hooks.setArLowLatencyGyro(false)
    await ArCameraService.getInstance().stop()

    if (restoreSky && this.savedSkyState !== null) {
      const snap = this.savedSkyState
      this.savedSkyState = null
      this.clearPersistedRestoreSnapshot()
      this.applyRestoreSnapshot(snap)
    } else if (restoreSky) {
      this.clearPersistedRestoreSnapshot()
    }

    if (wasActive) {
      this.port.fire('setARMode', 'off')
      this.store.arPreviewStatus = 'AR 实景已关闭，相机资源已释放。'
      this.hooks.onArCameraActiveChanged(false)
    }
  }

  setSkyBlend(value: number): void {
    if (!Number.isFinite(value)) return
    const clamped = Math.max(0, Math.min(1, value))
    this.store.arSkyBlend = clamped
    ArCameraService.getInstance().updateBlend(clamped)
    this.persistCalibration()
  }

  setCameraFov(fovDeg: number): void {
    if (!Number.isFinite(fovDeg)) return
    const clamped = Math.max(20, Math.min(95, Math.round(fovDeg * 10) / 10))
    this.userFovOverrideDeg = clamped
    this.store.arCameraFovDeg = clamped
    ArCameraService.getInstance().updateBaseFov(clamped)
    if (this.store.arCameraActive) {
      this.port.fire('setFOV', clamped.toFixed(1))
    }
    this.persistCalibration()
  }

  resetAutoCameraFov(): void {
    this.userFovOverrideDeg = 0
    const autoFov = this.store.arCameraActive
      ? ArCameraService.getInstance().getDerivedFovForCurrentZoom()
      : this.store.arOpticalFovAutoDeg
    this.store.arCameraFovDeg = autoFov
    ArCameraService.getInstance().updateBaseFov(autoFov)
    if (this.store.arCameraActive) {
      this.port.fire('setFOV', autoFov.toFixed(1))
    }
    this.persistCalibration()
    this.hooks.flashHint(`已恢复自动光学视场角 ${autoFov.toFixed(1)}°`)
  }

  setZoomPreset(zoomRatio: number): void {
    if (!Number.isFinite(zoomRatio) || zoomRatio <= 0) return
    const res = ArCameraService.getInstance().setHardwareZoom(zoomRatio)
    this.store.arZoomRatio = res[0]
    this.store.arOpticalFovAutoDeg = res[1]
    this.userFovOverrideDeg = 0
    this.store.arCameraFovDeg = res[1]
    if (this.store.arCameraActive) {
      this.port.fire('setFOV', res[1].toFixed(1))
    }
    this.persistCalibration()
    this.hooks.flashHint(`镜头 ${res[0].toFixed(1)}× · 视场角 ${res[1].toFixed(1)}°`)
  }

  setFocusMode(mode: string): void {
    const next = mode === 'auto' ? 'auto' : 'infinity'
    this.store.arFocusMode = next
    this.store.arFocusStatusText = ArCameraService.getInstance().setFocusMode(next)
    this.persistCalibration()
    this.hooks.flashHint(this.store.arFocusStatusText)
  }

  setExposureBias(ev: number): void {
    if (!Number.isFinite(ev)) return
    const applied = ArCameraService.getInstance().setExposureBias(ev)
    this.store.arExposureBias = applied
    this.persistCalibration()
  }

  setSceneLighting(lighting: string): void {
    const next = (lighting === 'night' || lighting === 'day') ? lighting : 'auto'
    this.store.arSceneLighting = next
    ArCameraService.getInstance().updateCompositeMode(
      this.store.arPreviewMode,
      this.store.arRevealProgress,
      next
    )
    this.persistCalibration()
    const label = next === 'night' ? '夜空防反抠' : (next === 'day' ? '黄昏·白天剪影' : '智能昼夜自适应')
    this.hooks.flashHint('遮挡策略：' + label)
  }

  nudgeCompassOffset(deltaDeg: number): void {
    if (!Number.isFinite(deltaDeg)) return
    const next = Math.max(-45, Math.min(45, this.gyroStore.gyroOffsetAz + deltaDeg))
    this.gyroStore.gyroOffsetAz = Math.round(next * 10) / 10
    this.persistCalibration()
  }

  nudgeAltitudeOffset(deltaDeg: number): void {
    if (!Number.isFinite(deltaDeg)) return
    const next = Math.max(-25, Math.min(25, this.gyroStore.gyroOffsetAlt + deltaDeg))
    this.gyroStore.gyroOffsetAlt = Math.round(next * 10) / 10
    this.persistCalibration()
  }

  applyAlignDrag(deltaAzDeg: number, deltaAltDeg: number, dragging: boolean): void {
    if (Number.isFinite(deltaAzDeg) && deltaAzDeg !== 0) {
      const nextAz = Math.max(-45, Math.min(45, this.gyroStore.gyroOffsetAz + deltaAzDeg))
      this.gyroStore.gyroOffsetAz = Math.round(nextAz * 10) / 10
    }
    if (Number.isFinite(deltaAltDeg) && deltaAltDeg !== 0) {
      const nextAlt = Math.max(-25, Math.min(25, this.gyroStore.gyroOffsetAlt + deltaAltDeg))
      this.gyroStore.gyroOffsetAlt = Math.round(nextAlt * 10) / 10
    }
    const now = Date.now()
    if (!dragging) {
      this.persistCalibration()
      this.lastAlignHintMs = now
      const azTxt = (this.gyroStore.gyroOffsetAz >= 0 ? '+' : '') + this.gyroStore.gyroOffsetAz.toFixed(1) + '°'
      const altTxt = (this.gyroStore.gyroOffsetAlt >= 0 ? '+' : '') + this.gyroStore.gyroOffsetAlt.toFixed(1) + '°'
      this.hooks.flashHint(`已校准并保存 · 方位 ${azTxt} · 仰角 ${altTxt}`)
    } else if (now - this.lastAlignHintMs >= 260) {
      this.lastAlignHintMs = now
      const azTxt = (this.gyroStore.gyroOffsetAz >= 0 ? '+' : '') + this.gyroStore.gyroOffsetAz.toFixed(1) + '°'
      const altTxt = (this.gyroStore.gyroOffsetAlt >= 0 ? '+' : '') + this.gyroStore.gyroOffsetAlt.toFixed(1) + '°'
      this.hooks.flashHint(`星点对齐 · 方位 ${azTxt} · 仰角 ${altTxt}`)
    }
  }

  resetCompassOffset(): void {
    this.gyroStore.gyroOffsetAz = 0
    this.gyroStore.gyroOffsetAlt = 0
    this.persistCalibration()
    this.hooks.flashHint('方位与仰角校准已归零')
  }

  refreshDisplayRotation(): void {
    ArCameraService.getInstance().refreshRotation()
  }

  onApplicationForegroundChanged(foreground: boolean): void {
    if (!foreground) {
      if (this.store.arCameraActive) {
        this.resumeAfterForeground = true
        void this.disableArCamera(false)
      }
      return
    }
    if (this.resumeAfterForeground) {
      this.resumeAfterForeground = false
      void this.enableArCamera()
    }
  }

  cycleLiveMode(): void {
    const order = ['depth', 'overlay', 'portal', 'sky-only']
    const idx = order.indexOf(this.store.arPreviewMode)
    const next = order[(idx + 1) % order.length]
    this.setMode(next)
    const label = next === 'depth' ? '智能遮挡' : (next === 'overlay' ? '星空叠加' : (next === 'portal' ? '星穹门户' : '纯净星空'))
    this.hooks.flashHint('AR 模式：' + label)
  }

  // 切换 AR 实景四模式并即时同步至 GPU 单通着色器。
  setMode(mode: string): void {
    if (mode !== 'off' && mode !== 'overlay' && mode !== 'portal' && mode !== 'depth' && mode !== 'sky-only') return
    this.store.arPreviewMode = mode
    if (mode === 'sky-only' && this.store.arRevealProgress < 0.85) {
      this.store.arRevealProgress = 1
    }
    ArCameraService.getInstance().updateCompositeMode(
      mode,
      this.store.arRevealProgress,
      this.store.arSceneLighting
    )
    this.persistCalibration()
    this.port.requestInteractive('setARMode', mode, (r: StellariumBridgeResponse) => {
      const data = r as ArPreviewBridgeResponse
      if (!this.store.arCameraActive) {
        this.store.arPreviewStatus = data.previewOnly === true
          ? (mode === 'off' ? '已关闭 AR 模式。' : '已预设模式；点击上方「开启 AR 实景观星」即时生效。')
          : 'AR 模式已更新。'
      }
    }, () => {
      if (!this.store.arCameraActive) {
        this.store.arPreviewStatus = 'AR 模式已更新。'
      }
    })
  }

  // 调整门户展开 / 地景遮挡进度（0..1）；即时下发 GPU 着色器并同步桥状态。
  setRevealProgress(value: number): void {
    if (!Number.isFinite(value)) return
    const clamped = Math.max(0, Math.min(1, value))
    this.store.arRevealProgress = clamped
    ArCameraService.getInstance().updateCompositeMode(
      this.store.arPreviewMode,
      clamped,
      this.store.arSceneLighting
    )
    this.port.fire('setARRevealProgress', clamped.toFixed(3))
    this.persistCalibration()
  }
}
