// AR 实景相机服务（Camera Kit → OH_NativeImage → OpenGL 外部纹理 GPU 单通融合）。
//
// 隐私与权限边界：
// 1. 仅在用户主动点击开启 AR 实景时才申请 ohos.permission.CAMERA（绝不在启动期静默申请）；
// 2. 相机预览帧只留在本地 GPU 纹理做实时合成，不拍照、不录像、不落盘、不上传；
// 3. 退后台、关闭 AR 或页面销毁时立即释放会话与 NativeImage 资源。
import { camera } from '@kit.CameraKit'
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit'
import { display } from '@kit.ArkUI'
import { BusinessError } from '@kit.BasicServicesKit'
import hilog from '@ohos.hilog'
import entry from 'libentry.so'

const LOG_DOMAIN = 0x0000
const LOG_TAG = 'StellariumArkUI'

interface NativeArProbeJson {
  nativeImage?: boolean
  arEngineLib?: boolean
  slam?: boolean
  depth?: boolean
  mesh?: boolean
  semantic?: boolean
}

export interface ArHardwareProbeResult {
  cameraCoreSupported: boolean
  arEngineSysCap: boolean
  nativeImageReady: boolean
  arEngineLibLoaded: boolean
  arEngineSlam: boolean
  arEngineDepth: boolean
  arEngineMesh: boolean
  arEngineSemantic: boolean
  backCameraCount: number
  summaryZh: string
}

export interface ArCameraStartResult {
  ok: boolean
  reason: string
  profileWidth: number
  profileHeight: number
  cameraAspect: number
  derivedBaseFovDeg: number
  opticalCalibrated: boolean
  equivalentFocalMm: number
  zoomRatio: number
  zoomPresets: number[]
  focusStatusText: string
  exposureSupported: boolean
  exposureMin: number
  exposureMax: number
  exposureBias: number
}

export interface ArCameraStartOptions {
  blend: number
  baseFovDeg: number
  useAutoFov: boolean
  arMode: string
  revealProgress: number
  sceneLighting: string
  focusMode: string
  exposureBias: number
  preferredZoomRatio: number
}

function encodeArMode(mode: string): number {
  if (mode === 'overlay') return 0
  if (mode === 'portal') return 1
  if (mode === 'sky-only') return 3
  return 2 // 'depth' (day/night adaptive occlusion)
}

function encodeSceneLighting(lighting: string): number {
  if (lighting === 'night') return 1
  if (lighting === 'day') return 2
  return 0 // 'auto'
}

function computePinholeFovForZoom(fov1xDeg: number, zoomRatio: number): number {
  const safeFov = Math.max(20, Math.min(100, fov1xDeg))
  const safeZoom = Math.max(0.35, Math.min(8.0, zoomRatio))
  const halfRad = (safeFov * 0.5) * Math.PI / 180
  const zoomedRad = Math.atan(Math.tan(halfRad) / safeZoom)
  const zoomedDeg = zoomedRad * 2 * 180 / Math.PI
  return Math.max(15, Math.min(100, Math.round(zoomedDeg * 10) / 10))
}

export class ArCameraService {
  private static instance: ArCameraService | null = null

  private cameraManager: camera.CameraManager | undefined = undefined
  private cameraInput: camera.CameraInput | undefined = undefined
  private previewOutput: camera.PreviewOutput | undefined = undefined
  private photoSession: camera.PhotoSession | undefined = undefined
  private previewWidth: number = 1920
  private previewHeight: number = 1080
  private cameraAspect: number = 16 / 9
  private running: boolean = false
  private currentBlend: number = 0.55
  private baseFovDeg: number = 45.0
  private base1xFovDeg: number = 45.0
  private currentZoomRatio: number = 1.0
  private zoomRangeMin: number = 1.0
  private zoomRangeMax: number = 1.0
  private currentArModeCode: number = 2
  private currentRevealProgress: number = 0.72
  private currentSceneLightingCode: number = 0
  private exposureMin: number = -2
  private exposureMax: number = 2
  private exposureSupported: boolean = false

  static getInstance(): ArCameraService {
    if (ArCameraService.instance === null) {
      ArCameraService.instance = new ArCameraService()
    }
    return ArCameraService.instance
  }

  isRunning(): boolean {
    return this.running
  }

  probeHardware(context?: common.UIAbilityContext): ArHardwareProbeResult {
    let cameraCore = false
    let arEngineSysCap = false
    try {
      cameraCore = canIUse('SystemCapability.Multimedia.Camera.Core')
    } catch (_err) {
      cameraCore = false
    }
    try {
      arEngineSysCap = canIUse('SystemCapability.AREngine.Core')
    } catch (_err) {
      arEngineSysCap = false
    }

    let nativeParsed: NativeArProbeJson = {}
    try {
      const raw = entry.probeArHardware()
      if (typeof raw === 'string' && raw.length > 0) {
        nativeParsed = JSON.parse(raw) as NativeArProbeJson
      }
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[ar-probe] native probe failed: %{public}s', String(err))
    }

    let backCameraCount = 0
    if (cameraCore && context !== undefined) {
      try {
        const mgr = camera.getCameraManager(context)
        const cams = mgr.getSupportedCameras()
        for (const cam of cams) {
          if (cam.cameraPosition === camera.CameraPosition.CAMERA_POSITION_BACK) {
            backCameraCount += 1
          }
        }
      } catch (_err) {
        // Ignore camera query failure before permission/initialization
      }
    }

    const slam = nativeParsed.slam === true
    const depth = nativeParsed.depth === true
    const mesh = nativeParsed.mesh === true
    const semantic = nativeParsed.semantic === true
    const nativeImageReady = nativeParsed.nativeImage === true
    const arEngineLibLoaded = nativeParsed.arEngineLib === true

    const arCaps: string[] = []
    if (slam) arCaps.push('SLAM')
    if (depth) arCaps.push('深度')
    if (mesh) arCaps.push('Mesh')
    if (semantic) arCaps.push('语义')

    const camPart = cameraCore
      ? (backCameraCount > 0 ? `后置相机就绪（${backCameraCount} 颗）` : '相机框架就绪')
      : '设备不支持相机框架'
    const arPart = arCaps.length > 0
      ? `AR Engine：支持 ${arCaps.join(' / ')}`
      : (arEngineSysCap || arEngineLibLoaded ? 'AR Engine：系统存在但本机未开放 SLAM/深度' : 'AR Engine：本机不支持（已启用全机型 Camera+陀螺仪通道）')

    const summaryZh = `${camPart} · ${arPart}`
    hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-probe] %{public}s', summaryZh)

    return {
      cameraCoreSupported: cameraCore,
      arEngineSysCap,
      nativeImageReady,
      arEngineLibLoaded,
      arEngineSlam: slam,
      arEngineDepth: depth,
      arEngineMesh: mesh,
      arEngineSemantic: semantic,
      backCameraCount,
      summaryZh
    }
  }

  private async requestCameraPermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager()
      const perms: Array<Permissions> = ['ohos.permission.CAMERA']
      const res = await atManager.requestPermissionsFromUser(context, perms)
      if (res.authResults !== undefined && res.authResults.length > 0 && res.authResults[0] === 0) {
        return true
      }
      return false
    } catch (err) {
      const bizErr = err as BusinessError
      hilog.error(LOG_DOMAIN, LOG_TAG, '[ar-camera] permission request error code=%{public}s msg=%{public}s',
        String(bizErr.code), String(bizErr.message))
      return false
    }
  }

  private pickBackCamera(cameras: Array<camera.CameraDevice>): camera.CameraDevice | undefined {
    let fallbackBack: camera.CameraDevice | undefined = undefined
    for (const dev of cameras) {
      if (dev.cameraPosition === camera.CameraPosition.CAMERA_POSITION_BACK) {
        if (dev.cameraType === camera.CameraType.CAMERA_TYPE_WIDE_ANGLE ||
          dev.cameraType === camera.CameraType.CAMERA_TYPE_DEFAULT) {
          return dev
        }
        if (fallbackBack === undefined) {
          fallbackBack = dev
        }
      }
    }
    return fallbackBack ?? (cameras.length > 0 ? cameras[0] : undefined)
  }

  private pickPreviewProfile(capability: camera.CameraOutputCapability): camera.Profile | undefined {
    const profiles = capability.previewProfiles
    if (profiles === undefined || profiles.length === 0) return undefined
    let best: camera.Profile | undefined = undefined
    let bestScore = -1
    for (const p of profiles) {
      if (p.format !== camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP) continue
      const w = p.size.width
      const h = p.size.height
      if (w < 640 || h < 480) continue
      // 优先选择 1280×720（720p）低延迟高流畅度流：相比 1080p 减少 55% GPU 纹理带宽与 ISP 帧延迟
      const pixels = w * h
      const targetPixels = 1280 * 720
      const distancePenalty = Math.abs(pixels - targetPixels) / targetPixels
      const ratioBonus = (Math.abs((w / h) - (16 / 9)) < 0.08 || Math.abs((w / h) - (4 / 3)) < 0.08) ? 0.5 : 0
      const score = 10 - distancePenalty + ratioBonus
      if (score > bestScore) {
        bestScore = score
        best = p
      }
    }
    return best ?? profiles[0]
  }

  private applyPreviewRotation(previewOut: camera.PreviewOutput): void {
    try {
      const displayRot = display.getDefaultDisplaySync().rotation
      const imgRot = displayRot * camera.ImageRotation.ROTATION_90
      const previewRot = previewOut.getPreviewRotation(imgRot)
      previewOut.setPreviewRotation(previewRot, false)
      const swapped = previewRot === camera.ImageRotation.ROTATION_90 ||
        previewRot === camera.ImageRotation.ROTATION_270
      const dispW = swapped ? this.previewHeight : this.previewWidth
      const dispH = swapped ? this.previewWidth : this.previewHeight
      if (dispW > 0 && dispH > 0) {
        this.cameraAspect = dispW / dispH
      }
      hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] rotation displayRot=%{public}d previewRot=%{public}d aspect=%{public}s',
        displayRot, previewRot, this.cameraAspect.toFixed(3))
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[ar-camera] setPreviewRotation skipped: %{public}s', String(err))
      if (this.previewWidth > 0 && this.previewHeight > 0) {
        this.cameraAspect = this.previewWidth / this.previewHeight
      }
    }
  }

  private makeFailResult(reason: string): ArCameraStartResult {
    return {
      ok: false,
      reason,
      profileWidth: 0,
      profileHeight: 0,
      cameraAspect: 1,
      derivedBaseFovDeg: this.baseFovDeg,
      opticalCalibrated: false,
      equivalentFocalMm: 0,
      zoomRatio: 1.0,
      zoomPresets: [1.0],
      focusStatusText: '未锁定',
      exposureSupported: false,
      exposureMin: -2,
      exposureMax: 2,
      exposureBias: 0
    }
  }

  private pushCompositeParams(enabled: boolean): void {
    entry.setArCameraComposite(
      enabled,
      this.currentBlend,
      this.cameraAspect,
      this.baseFovDeg,
      this.currentArModeCode,
      this.currentRevealProgress,
      this.currentSceneLightingCode
    )
  }

  private deriveOptical1xFov(backCam: camera.CameraDevice, session: camera.PhotoSession, minZoom: number): [number, number, boolean] {
    const eqList: number[] = []
    try {
      const eqArr = backCam.lensEquivalentFocalLength
      if (eqArr !== undefined && eqArr.length > 0) {
        for (const v of eqArr) {
          if (Number.isFinite(v) && v >= 10 && v <= 150) {
            eqList.push(v)
          }
        }
      }
    } catch (_err) {
      // Optional property on older devices
    }

    let eqFocalMm = 0
    if (eqList.length > 0) {
      if (minZoom > 0.25 && minZoom < 0.85) {
        // 多摄逻辑镜头（如 0.54x..10x）：优先选取落在主摄 1.0x 区间（20..36mm）的等效焦距；
        // 若数组仅上报超广角最小焦距（如 [13]mm），则按 eq1x = minEq / minZoom 折算到 1.0x 主摄焦距。
        let bestMain = 0
        let bestDiff = 999
        for (const v of eqList) {
          if (v >= 20 && v <= 36) {
            const diff = Math.abs(v - 25)
            if (diff < bestDiff) {
              bestDiff = diff
              bestMain = v
            }
          }
        }
        if (bestMain > 0) {
          eqFocalMm = bestMain
        } else if (eqList[0] < 20) {
          eqFocalMm = Math.max(20, Math.min(35, eqList[0] / minZoom))
        } else {
          eqFocalMm = eqList[0]
        }
      } else {
        eqFocalMm = eqList[0]
      }
    }

    if (eqFocalMm <= 0) {
      try {
        const fl = session.getFocalLength()
        if (Number.isFinite(fl) && fl >= 10 && fl <= 120) {
          eqFocalMm = (minZoom > 0.25 && minZoom < 0.85 && fl < 20)
            ? Math.max(20, Math.min(35, fl / minZoom))
            : fl
        } else if (Number.isFinite(fl) && fl > 1.2 && fl < 10) {
          // Physical focal length in mm on mobile 1/2.5"~1/1.5" sensor: estimate 35mm eq (~6.0x crop).
          eqFocalMm = Math.max(14, Math.min(35, fl * 6.0))
        }
      } catch (_err) {
      }
    }

    const previewRatio = this.previewWidth > 0 && this.previewHeight > 0
      ? Math.max(this.previewWidth, this.previewHeight) / Math.min(this.previewWidth, this.previewHeight)
      : (16 / 9)
    // 35mm full-frame (36×24mm): for 4:3/3:2 sensor short edge is ~24mm; 16:9 crop short edge is 36/(16/9) ≈ 20.25mm.
    const sensorShortMm = previewRatio >= 1.6 ? (36.0 / previewRatio) : 24.0

    if (eqFocalMm > 0) {
      const fovDeg = 2 * Math.atan((sensorShortMm * 0.5) / eqFocalMm) * 180 / Math.PI
      const clamped = Math.max(26, Math.min(92, Math.round(fovDeg * 10) / 10))
      hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] optical calibration rawEq=[%{public}s] minZoom=%{public}s -> eq1x=%{public}smm ratio=%{public}s shortMm=%{public}s -> fov1x=%{public}s°',
        eqList.join(','), minZoom.toFixed(2), eqFocalMm.toFixed(1), previewRatio.toFixed(2), sensorShortMm.toFixed(2), clamped.toFixed(1))
      return [clamped, Math.round(eqFocalMm * 10) / 10, true]
    }
    return [46.0, 0, false]
  }

  private buildZoomPresets(minZ: number, maxZ: number): number[] {
    const presets: number[] = []
    if (minZ <= 0.65) {
      presets.push(0.5)
    }
    const basePreset = (1.0 >= minZ && 1.0 <= maxZ) ? 1.0 : Math.round(minZ * 10) / 10
    if (presets.indexOf(basePreset) < 0) {
      presets.push(basePreset)
    }
    if (maxZ >= 2.0) {
      presets.push(2.0)
    }
    if (maxZ >= 3.0) {
      presets.push(3.0)
    }
    return presets.length > 0 ? presets : [1.0]
  }

  private applyFocusModeToSession(session: camera.PhotoSession, mode: string): string {
    if (mode === 'auto') {
      try {
        if (session.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO)) {
          session.setFocusMode(camera.FocusMode.FOCUS_MODE_CONTINUOUS_AUTO)
          return '连续自动对焦'
        }
      } catch (_err) {
      }
      return '自动对焦'
    }

    // 夜间观星首选：无穷远手动锁焦，彻底避免对准夜空时自动对焦反复拉风箱失焦。
    try {
      if (session.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_MANUAL)) {
        session.setFocusMode(camera.FocusMode.FOCUS_MODE_MANUAL)
        try {
          if (typeof session.isFocusDistanceSupported === 'function' && session.isFocusDistanceSupported()) {
            session.setFocusDistance(1.0)
            hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] focus locked to infinity (FOCUS_MODE_MANUAL + distance=1.0)')
            return '无穷远锁焦'
          }
        } catch (_distErr) {
        }
        hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] focus set to FOCUS_MODE_MANUAL')
        return '手动远焦锁定'
      }
    } catch (_manualErr) {
    }

    try {
      if (session.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_LOCKED)) {
        session.setFocusMode(camera.FocusMode.FOCUS_MODE_LOCKED)
        hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] focus set to FOCUS_MODE_LOCKED')
        return '焦点已锁定'
      }
    } catch (_lockErr) {
    }

    try {
      if (session.isFocusModeSupported(camera.FocusMode.FOCUS_MODE_AUTO)) {
        session.setFocusMode(camera.FocusMode.FOCUS_MODE_AUTO)
        return '单次对焦'
      }
    } catch (_autoErr) {
    }
    return '默认对焦'
  }

  async start(context: common.UIAbilityContext, opts: ArCameraStartOptions): Promise<ArCameraStartResult> {
    this.currentBlend = Math.max(0, Math.min(1, opts.blend))
    this.currentArModeCode = encodeArMode(opts.arMode)
    this.currentRevealProgress = Math.max(0, Math.min(1, opts.revealProgress))
    this.currentSceneLightingCode = encodeSceneLighting(opts.sceneLighting)
    if (Number.isFinite(opts.baseFovDeg) && opts.baseFovDeg >= 15 && opts.baseFovDeg <= 100) {
      this.baseFovDeg = opts.baseFovDeg
    }
    if (!canIUse('SystemCapability.Multimedia.Camera.Core')) {
      return this.makeFailResult('当前设备不支持相机能力')
    }

    const granted = await this.requestCameraPermission(context)
    if (!granted) {
      return this.makeFailResult('未授予相机权限，已保持纯陀螺仪星图模式')
    }

    await this.stop()

    try {
      const surfaceId = entry.createArCameraSurface()
      if (typeof surfaceId !== 'string' || surfaceId.length === 0) {
        return this.makeFailResult('无法创建 GPU 相机纹理通道')
      }

      const mgr = camera.getCameraManager(context)
      this.cameraManager = mgr
      const cameras = mgr.getSupportedCameras()
      const backCam = this.pickBackCamera(cameras)
      if (backCam === undefined) {
        await this.stop()
        return this.makeFailResult('未检测到可用后置摄像头')
      }

      const modes = mgr.getSupportedSceneModes(backCam)
      const sceneMode = modes.indexOf(camera.SceneMode.NORMAL_PHOTO) >= 0
        ? camera.SceneMode.NORMAL_PHOTO
        : (modes.length > 0 ? modes[0] : camera.SceneMode.NORMAL_PHOTO)

      const cap = mgr.getSupportedOutputCapability(backCam, sceneMode)
      const profile = this.pickPreviewProfile(cap)
      if (profile === undefined) {
        await this.stop()
        return this.makeFailResult('未找到可用的相机预览规格')
      }

      this.previewWidth = profile.size.width
      this.previewHeight = profile.size.height

      const camInput = mgr.createCameraInput(backCam)
      this.cameraInput = camInput
      await camInput.open()

      const previewOut = mgr.createPreviewOutput(profile, surfaceId)
      this.previewOutput = previewOut

      const session = mgr.createSession(sceneMode) as camera.PhotoSession
      this.photoSession = session

      session.beginConfig()
      session.addInput(camInput)
      session.addOutput(previewOut)
      await session.commitConfig()

      this.applyPreviewRotation(previewOut)

      // 优先锁定更高预览帧率区间，减少实景画面拖影与延迟
      try {
        const ranges = previewOut.getSupportedFrameRates()
        if (ranges !== undefined && ranges.length > 0) {
          let best = ranges[0]
          for (const r of ranges) {
            if (r.max > best.max || (r.max === best.max && r.min > best.min)) {
              best = r
            }
          }
          previewOut.setFrameRate(best.min, best.max)
          hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] frameRate range=%{public}d..%{public}d', best.min, best.max)
        }
      } catch (_fpsErr) {
        // Optional frame rate hint
      }

      // 1. 夜间防拉风箱：默认锁定无穷远焦点（可切回连续自动对焦）
      const focusStatusText = this.applyFocusModeToSession(session, opts.focusMode)

      // 2. 镜头变焦档位探测（先读 minZoom 以便准确折算多摄逻辑镜头 1.0x 主摄等效焦距）
      this.zoomRangeMin = 1.0
      this.zoomRangeMax = 1.0
      let appliedZoom = 1.0
      let zoomPresets: number[] = [1.0]
      try {
        const zRange = session.getZoomRatioRange()
        if (zRange !== undefined && zRange.length >= 2 &&
          Number.isFinite(zRange[0]) && Number.isFinite(zRange[1]) &&
          zRange[0] > 0 && zRange[1] >= zRange[0]) {
          this.zoomRangeMin = zRange[0]
          this.zoomRangeMax = zRange[1]
          zoomPresets = this.buildZoomPresets(zRange[0], zRange[1])
          const targetZoom = Number.isFinite(opts.preferredZoomRatio) && opts.preferredZoomRatio > 0
            ? opts.preferredZoomRatio : 1.0
          appliedZoom = Math.max(zRange[0], Math.min(zRange[1], targetZoom))
          session.setZoomRatio(appliedZoom)
          hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] zoomRange=%{public}s..%{public}s applied=%{public}s',
            zRange[0].toFixed(2), zRange[1].toFixed(2), appliedZoom.toFixed(2))
        }
      } catch (_zoomErr) {
      }
      this.currentZoomRatio = appliedZoom

      // 3. 光学 FOV 自动标定（优先 lensEquivalentFocalLength，其次 getFocalLength，按 minZoom 修正多摄超广角数组）
      const opticalInfo = this.deriveOptical1xFov(backCam, session, this.zoomRangeMin)
      this.base1xFovDeg = opticalInfo[0]
      const eqFocalMm = opticalInfo[1]
      const opticalCalibrated = opticalInfo[2]

      const derivedFovDeg = computePinholeFovForZoom(this.base1xFovDeg, appliedZoom)
      this.baseFovDeg = opts.useAutoFov ? derivedFovDeg : opts.baseFovDeg

      // 4. 画面曝光补偿（EV）探测与应用
      this.exposureSupported = false
      let appliedEv = 0
      try {
        const evRange = session.getExposureBiasRange()
        if (evRange !== undefined && evRange.length >= 2 &&
          Number.isFinite(evRange[0]) && Number.isFinite(evRange[1]) &&
          evRange[1] > evRange[0]) {
          this.exposureMin = Math.max(-4, Math.round(evRange[0] * 10) / 10)
          this.exposureMax = Math.min(4, Math.round(evRange[1] * 10) / 10)
          this.exposureSupported = true
          appliedEv = Math.max(this.exposureMin, Math.min(this.exposureMax, opts.exposureBias))
          session.setExposureBias(appliedEv)
          hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] exposureRange=%{public}s..%{public}s applied=%{public}s',
            this.exposureMin.toFixed(1), this.exposureMax.toFixed(1), appliedEv.toFixed(1))
        }
      } catch (_evErr) {
      }

      await session.start()
      this.running = true
      this.pushCompositeParams(true)

      const focalTag = eqFocalMm > 0 ? ` · ${Math.round(eqFocalMm)}mm 等效` : ''
      hilog.info(LOG_DOMAIN, LOG_TAG, '[ar-camera] started %{public}dx%{public}d aspect=%{public}s fov=%{public}s focus=%{public}s',
        this.previewWidth, this.previewHeight, this.cameraAspect.toFixed(3), this.baseFovDeg.toFixed(1), focusStatusText)

      return {
        ok: true,
        reason: `实景融合已开启（${this.previewWidth}×${this.previewHeight}${focalTag} · ${focusStatusText}）`,
        profileWidth: this.previewWidth,
        profileHeight: this.previewHeight,
        cameraAspect: this.cameraAspect,
        derivedBaseFovDeg: derivedFovDeg,
        opticalCalibrated,
        equivalentFocalMm: eqFocalMm,
        zoomRatio: appliedZoom,
        zoomPresets,
        focusStatusText,
        exposureSupported: this.exposureSupported,
        exposureMin: this.exposureMin,
        exposureMax: this.exposureMax,
        exposureBias: appliedEv
      }
    } catch (err) {
      const bizErr = err as BusinessError
      hilog.error(LOG_DOMAIN, LOG_TAG, '[ar-camera] start failed code=%{public}s msg=%{public}s',
        String(bizErr.code), String(bizErr.message))
      await this.stop()
      return this.makeFailResult(`相机启动失败（${String(bizErr.code ?? 'error')}），已安全回退纯星图`)
    }
  }

  updateBlend(blend: number): void {
    this.currentBlend = Math.max(0, Math.min(1, blend))
    if (this.running) {
      this.pushCompositeParams(true)
    }
  }

  updateBaseFov(baseFovDeg: number): void {
    if (!Number.isFinite(baseFovDeg)) return
    this.baseFovDeg = Math.max(15.0, Math.min(100.0, baseFovDeg))
    if (this.running) {
      this.pushCompositeParams(true)
    }
  }

  updateCompositeMode(arMode: string, revealProgress: number, sceneLighting: string): void {
    this.currentArModeCode = encodeArMode(arMode)
    if (Number.isFinite(revealProgress)) {
      this.currentRevealProgress = Math.max(0, Math.min(1, revealProgress))
    }
    this.currentSceneLightingCode = encodeSceneLighting(sceneLighting)
    if (this.running) {
      this.pushCompositeParams(true)
    }
  }

  setFocusMode(mode: string): string {
    const session = this.photoSession
    if (!this.running || session === undefined) {
      return mode === 'auto' ? '连续自动对焦' : '无穷远锁焦'
    }
    return this.applyFocusModeToSession(session, mode)
  }

  setExposureBias(ev: number): number {
    if (!Number.isFinite(ev)) return 0
    const clamped = Math.max(this.exposureMin, Math.min(this.exposureMax, Math.round(ev * 10) / 10))
    const session = this.photoSession
    if (this.running && session !== undefined && this.exposureSupported) {
      try {
        session.setExposureBias(clamped)
      } catch (_err) {
      }
    }
    return clamped
  }

  setHardwareZoom(zoomRatio: number): [number, number] {
    if (!Number.isFinite(zoomRatio) || zoomRatio <= 0) {
      return [this.currentZoomRatio, this.baseFovDeg]
    }
    const clampedZoom = Math.max(this.zoomRangeMin, Math.min(this.zoomRangeMax, zoomRatio))
    const session = this.photoSession
    if (this.running && session !== undefined) {
      try {
        session.setZoomRatio(clampedZoom)
      } catch (_err) {
      }
    }
    this.currentZoomRatio = clampedZoom
    this.baseFovDeg = computePinholeFovForZoom(this.base1xFovDeg, clampedZoom)
    if (this.running) {
      this.pushCompositeParams(true)
    }
    return [clampedZoom, this.baseFovDeg]
  }

  getDerivedFovForCurrentZoom(): number {
    return computePinholeFovForZoom(this.base1xFovDeg, this.currentZoomRatio)
  }

  refreshRotation(): void {
    if (!this.running || this.previewOutput === undefined) return
    this.applyPreviewRotation(this.previewOutput)
    this.pushCompositeParams(true)
  }

  async stop(): Promise<void> {
    this.running = false
    try {
      this.pushCompositeParams(false)
    } catch (_err) {
    }
    const session = this.photoSession
    this.photoSession = undefined
    if (session !== undefined) {
      try { await session.stop() } catch (_err) {}
      try { await session.release() } catch (_err) {}
    }
    const previewOut = this.previewOutput
    this.previewOutput = undefined
    if (previewOut !== undefined) {
      try { await previewOut.release() } catch (_err) {}
    }
    const camInput = this.cameraInput
    this.cameraInput = undefined
    if (camInput !== undefined) {
      try { await camInput.close() } catch (_err) {}
    }
    this.cameraManager = undefined
    try {
      entry.destroyArCameraSurface()
    } catch (_err) {
    }
  }
}
