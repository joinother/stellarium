import { I18n } from './I18n'
import { StartupPoint, StartupStarAppearance, startupParticle, startupDepthPoint, startupReleasePoint, startupAppearance, startupSeed, startupEase } from './StartupStarGeometry'
import { STARTUP_GATHER_MS, STARTUP_REVEAL_MS, STARTUP_BG_NORMAL, STARTUP_BG_NIGHT, STARTUP_TITLE_COLORS_NORMAL, STARTUP_TITLE_COLORS_NIGHT } from './StartupStarGeometry'
import {
  GUEREINS_LAUNCH_ALT_RAD,
  GUEREINS_LAUNCH_FOV_DEG,
  StartupHorizonPoint,
  StartupLandscapeProp
} from './GuereinsStartupProps'
import { getStartupLandscapeDataset, StartupLandscapeDataset } from './StartupLandscapeCatalog'
import { buildMistTerrainMesh, MistTerrainMeshData } from './MistStartupTerrain'
import { FrameCallback } from '@kit.ArkUI'
import hilog from '@ohos.hilog'
import { notifyStartupCanvasReady } from '../common/PrivacyStartup'
import { AstroColors } from '../state/StellariumTheme'

const STARTUP_HOMING_MS: number = 1450
const STARTUP_PROP_WINDOW_MS: number = 9600
const STARTUP_PROP_DURATION_MS: number = 2450

interface LiveStarTarget {
  u: number
  v: number
  mag: number
  color: string
  radius: number
  brightness: number
}

interface HomingStarAssignment {
  starIndex: number
  role: 'star' | 'sun'
  startX: number
  startY: number
  ctrlX: number
  ctrlY: number
  targetX: number
  targetY: number
  startRadius: number
  targetRadius: number
  targetColor: string
  targetBrightness: number
  delayFrac: number
}

interface ProjectedVertex {
  x: number
  y: number
}

interface CachedPropGeometry {
  baseXs: number[]
  baseYs: number[]
  topYs: number[]
  minX: number
  maxX: number
  maxHeightPx: number
  propW: number
  visible: boolean
}

function smoothstep(edge0: number, edge1: number, x: number): number {
  const t = clamp01((x - edge0) / Math.max(0.0001, edge1 - edge0))
  return t * t * (3 - 2 * t)
}

function spectralBucketIndex(hex: string): number {
  if (!hex || hex.length < 7) return 1
  const r = parseInt(hex.slice(1, 3), 16)
  const g = parseInt(hex.slice(3, 5), 16)
  const b = parseInt(hex.slice(5, 7), 16)
  if (!Number.isFinite(r) || !Number.isFinite(g) || !Number.isFinite(b)) return 1
  if (b - r >= 28) return 0 // blue-white
  if (r - b >= 75) return 3 // warm orange-amber
  if (r - b >= 22) return 2 // pale gold
  return 1 // crisp white
}

interface ParsedSkyTargets {
  isDaytime: boolean
  sunU: number
  sunV: number
  sunOnScreen: boolean
  landscapeId: string
  groundVisible: boolean
  stars: LiveStarTarget[]
}

class StartupFirstFrame extends FrameCallback {
  onIdle(_timeLeft: number): void { notifyStartupCanvasReady() }
}

function clamp01(value: number): number {
  return value < 0 ? 0 : (value > 1 ? 1 : value)
}

function solarGravityEase(u: number): number {
  const t = clamp01(u)
  // Non-linear gravitational pull: weightless slow start -> accelerating orbital whip plunging into the Sun!
  return 0.05 * t + 0.95 * Math.pow(t, 3.15)
}

function starDockEase(u: number): number {
  const t = clamp01(u)
  // Non-linear docking deceleration: lively launch -> feather-soft zero-overshoot lock onto real star pixel
  return 1 - Math.pow(1 - t, 3.35)
}

function wingOpenAngle(localU: number, startAngleRad: number): number {
  if (localU <= 0) return startAngleRad
  if (localU >= 1) return 0
  const open = 1 - Math.pow(1 - Math.min(localU / 0.68, 1), 3)
  const post = Math.max(0, (localU - 0.56) / 0.44)
  const wobble = Math.sin(post * 10.5) * Math.exp(-post * 4.5) * 0.14 * clamp01((localU - 0.46) / 0.22)
  return Math.max(0, startAngleRad * (1 - open) + wobble)
}

function accordionFoldAngle(progress: number): number {
  if (progress <= 0) return 0
  if (progress >= 1) return Math.PI * 0.5
  // Fast mechanical strut push reaching upright at ~56%, followed by damped cardboard rebound wobble
  const rise = 1 - Math.pow(1 - Math.min(progress / 0.56, 1), 3)
  const post = Math.max(0, (progress - 0.44) / 0.56)
  const wobble = Math.sin(post * 11.5) * Math.exp(-post * 4.2) * 0.17 * clamp01((progress - 0.34) / 0.22)
  return Math.max(0, Math.min(Math.PI * 0.58, rise * Math.PI * 0.5 + wobble))
}

function projectStereographicAltAz(azOffRad: number, altRad: number, width: number, height: number): ProjectedVertex {
  const cosAlt = Math.cos(altRad)
  const wx = cosAlt * Math.cos(azOffRad)
  const wy = -cosAlt * Math.sin(azOffRad)
  const wz = Math.sin(altRad)

  const camCos = Math.cos(GUEREINS_LAUNCH_ALT_RAD)
  const camSin = Math.sin(GUEREINS_LAUNCH_ALT_RAD)

  // Camera view basis: forward = (camCos, 0, camSin), right = (0, -1, 0), up = (-camSin, 0, camCos)
  const forward = wx * camCos + wz * camSin
  const right = -wy
  const up = -wx * camSin + wz * camCos

  const denom = Math.max(0.05, 0.5 * (1 + forward))
  const f = 1 / denom
  const diameter = Math.min(width, height)
  const halfFovRad = GUEREINS_LAUNCH_FOV_DEG * Math.PI / 360
  const pixelPerRad = 0.5 * diameter / (2 * Math.tan(halfFovRad * 0.5))
  return {
    x: width * 0.5 + right * f * pixelPerRad,
    y: height * 0.5 - up * f * pixelPerRad
  }
}

@Component
export struct StartupSky {
  @Prop nightMode: boolean = false
  @Watch('refreshTitle') @StorageLink('i18nLang') private language: string = ''
  @Watch('updateMotion') @StorageLink('stellariumStartupForeground') private foreground: boolean = true
  @StorageLink('stellariumStartupSkyReady') private skyPrepared: boolean = false
  @StorageLink('stellariumPrivacyNativeStartupAllowed') private nativeStartupAllowed: boolean = false
  @Watch('onSkyTargetsJsonChanged') @StorageLink('stellariumStartupSkyTargetsJson') private skyTargetsJson: string = ''
  @StorageLink('stellariumStartupLandscapeMode') private startupLandscapeMode: string = 'guereins'
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private targets: StartupPoint[] = []
  private backgroundAppearance: StartupStarAppearance[] = []
  private letterGroups: number[] = []
  private timer: number = -1
  private elapsed: number = 0
  private assemblyElapsed: number = 0
  private releaseElapsed: number = 0
  private releaseStarted: boolean = false
  private lastTick: number = 0
  private ready: boolean = false
  private coverReleased: boolean = false
  private artComplete: boolean = false
  private title: string = 'Stellarium'
  private fontSize: number = 44
  private canvasWidth: number = 0
  private canvasHeight: number = 0
  private parsedTargets: ParsedSkyTargets | null = null
  private homingAssignments: HomingStarAssignment[] = []
  private homingAssignedMask: Uint8Array = new Uint8Array(900)
  private homingInitialized: boolean = false
  private releaseStartElapsed: number = 0
  private domeSweepStartElapsed: number = -1
  private cachedProjW: number = -1
  private cachedProjH: number = -1
  private cachedProjMode: string = ''
  private cachedDataset: StartupLandscapeDataset | null = null
  private cachedHorizonPts: ProjectedVertex[] = []
  private cachedPropGeoms: CachedPropGeometry[] = []
  private cachedMistMeshW: number = -1
  private cachedMistMeshH: number = -1
  private cachedMistMesh: MistTerrainMeshData | null = null
  private bgColorGroups: number[] = []
  private bgColorPalette: string[] = []

  aboutToDisappear(): void {
    this.ready = false
    this.stopMotion()
  }

  private onSkyTargetsJsonChanged(): void {
    if (!this.skyTargetsJson || this.skyTargetsJson.length === 0) return
    try {
      const raw = JSON.parse(this.skyTargetsJson) as Record<string, Object>
      if (raw['ok'] !== true) return
      const starsRaw = raw['stars'] as Array<Array<Object>> | undefined
      const stars: LiveStarTarget[] = []
      if (Array.isArray(starsRaw)) {
        for (let i = 0; i < starsRaw.length; i++) {
          const entry = starsRaw[i]
          if (!Array.isArray(entry) || entry.length < 4) continue
          const u = Number(entry[0])
          const v = Number(entry[1])
          const mag = Number(entry[2])
          const color = String(entry[3])
          if (!Number.isFinite(u) || !Number.isFinite(v) || !Number.isFinite(mag)) continue
          const brightNorm = clamp01((5.8 - mag) / 6.8)
          stars.push({
            u,
            v,
            mag,
            color: color.startsWith('#') ? color : '#E9EEFA',
            radius: 0.72 + Math.pow(brightNorm, 1.55) * 2.45,
            brightness: 0.34 + brightNorm * 0.66
          })
        }
      }
      this.parsedTargets = {
        isDaytime: raw['isDaytime'] === true,
        sunU: Number.isFinite(Number(raw['sunU'])) ? Number(raw['sunU']) : 0.5,
        sunV: Number.isFinite(Number(raw['sunV'])) ? Number(raw['sunV']) : 0.35,
        sunOnScreen: raw['sunOnScreen'] === true,
        landscapeId: typeof raw['landscapeId'] === 'string' ? (raw['landscapeId'] as string) : 'guereins',
        groundVisible: raw['groundVisible'] !== false,
        stars
      }
      if (this.releaseStarted && !this.homingInitialized) {
        this.releaseElapsed = 0
        this.releaseStartElapsed = this.elapsed
        this.buildHomingAssignments()
      }
    } catch (_e) {}
  }

  private buildHomingAssignments(): void {
    if (this.homingInitialized || this.canvasWidth < 20 || this.canvasHeight < 20) return
    if (this.parsedTargets === null || this.backgroundAppearance.length < 900) return
    this.homingInitialized = true
    this.homingAssignments = []
    this.homingAssignedMask = new Uint8Array(900)

    const w = this.canvasWidth
    const h = this.canvasHeight
    const freezeElapsed = this.releaseStartElapsed > 0 ? this.releaseStartElapsed : this.elapsed

    const driftPosX: number[] = new Array(900)
    const driftPosY: number[] = new Array(900)
    for (let idx = 0; idx < 900; idx++) {
      const pt = startupDepthPoint(idx + 1800, w, h, freezeElapsed, 0)
      driftPosX[idx] = pt.x
      driftPosY[idx] = pt.y
    }

    const used = new Uint8Array(900)
    const liveStars = this.parsedTargets.stars

    if (this.parsedTargets.isDaytime) {
      // 1. Keep real daytime-visible bright stars/planets docking cleanly to their 1:1 real daytime coordinates!
      const maxDayStars = Math.min(liveStars.length, 76)
      for (let tIdx = 0; tIdx < maxDayStars; tIdx++) {
        const target = liveStars[tIdx]
        if (target.mag > 3.65 && tIdx >= 28) break
        const tx = target.u * w
        const ty = target.v * h
        let bestIdx = -1
        let bestDistSq = 1e18
        for (let idx = 0; idx < 900; idx++) {
          if (used[idx] !== 0) continue
          const dx = driftPosX[idx] - tx
          const dy = driftPosY[idx] - ty
          const d2 = dx * dx + dy * dy
          if (d2 < bestDistSq) {
            bestDistSq = d2
            bestIdx = idx
          }
        }
        if (bestIdx < 0) break
        used[bestIdx] = 1
        this.homingAssignedMask[bestIdx] = 1
        const sx = driftPosX[bestIdx]
        const sy = driftPosY[bestIdx]
        const dx = tx - sx
        const dy = ty - sy
        const curveSign = (tIdx % 2 === 0 ? 1 : -1) * (0.12 + startupSeed(bestIdx, 21) * 0.14)
        this.homingAssignments.push({
          starIndex: bestIdx,
          role: 'star',
          startX: sx,
          startY: sy,
          ctrlX: (sx + tx) * 0.5 - dy * curveSign,
          ctrlY: (sy + ty) * 0.5 + dx * curveSign,
          targetX: tx,
          targetY: ty,
          startRadius: this.backgroundAppearance[bestIdx].radius,
          targetRadius: target.radius * 0.92,
          targetColor: this.nightMode ? '#FF7252' : target.color,
          targetBrightness: target.brightness * 0.86,
          delayFrac: (tIdx / Math.max(1, maxDayStars)) * 0.16 + startupSeed(bestIdx, 22) * 0.08
        })
      }

      // 2. Pull 92 stratified golden starlight motes along non-linear gravitational spiral paths into the real Sun!
      const sunX = this.parsedTargets.sunU * w
      const sunY = this.parsedTargets.sunV * h
      const horizonCutoffY = h * 0.72
      const diag = Math.max(1, Math.hypot(w, h))
      let picked = 0
      for (let i = 0; i < 900 && picked < 92; i++) {
        const idx = (i * 7 + 3) % 900
        if (used[idx] !== 0) continue
        const sx = driftPosX[idx]
        const sy = driftPosY[idx]
        if (sy > horizonCutoffY || sx < -10 || sx > w + 10 || sy < -10) continue
        const dx = sunX - sx
        const dy = sunY - sy
        const dist = Math.hypot(dx, dy)
        if (dist < 20) continue
        const swirl = 0.26 + (startupSeed(idx, 19) - 0.32) * 0.42
        const tier = startupSeed(idx, 23)
        const targetR = tier > 0.78 ? (1.85 + (tier - 0.78) * 3.0) : (tier > 0.38 ? 1.2 : 0.76)
        const targetB = tier > 0.78 ? 1.0 : (tier > 0.38 ? 0.82 : 0.60)
        used[idx] = 1
        this.homingAssignedMask[idx] = 1
        this.homingAssignments.push({
          starIndex: idx,
          role: 'sun',
          startX: sx,
          startY: sy,
          ctrlX: (sx + sunX) * 0.5 - dy * swirl,
          ctrlY: (sy + sunY) * 0.5 + dx * swirl,
          targetX: sunX,
          targetY: sunY,
          startRadius: this.backgroundAppearance[idx].radius,
          targetRadius: targetR,
          targetColor: this.nightMode ? '#FF8864' : (tier > 0.72 ? '#FFF9E6' : (tier > 0.35 ? '#FFE6B3' : '#FFD488')),
          targetBrightness: targetB,
          // Staggered organic cascade: closer motes ignite the solar tide first, outer motes whip in behind
          delayFrac: clamp01((dist / diag) * 0.20 + startupSeed(idx, 20) * 0.16)
        })
        picked++
      }
      return
    }

    // Nighttime: pair wandering stars on screen to nearest REAL Stellarium star targets!
    const liveCount = Math.min(liveStars.length, 360)
    if (liveCount === 0) return

    for (let tIdx = 0; tIdx < liveCount; tIdx++) {
      const target = liveStars[tIdx]
      const tx = target.u * w
      const ty = target.v * h
      let bestIdx = -1
      let bestDistSq = 1e18
      // Scan stride to find nearest available wandering star cleanly in O(N)
      for (let idx = 0; idx < 900; idx++) {
        if (used[idx] !== 0) continue
        const dx = driftPosX[idx] - tx
        const dy = driftPosY[idx] - ty
        const d2 = dx * dx + dy * dy
        if (d2 < bestDistSq) {
          bestDistSq = d2
          bestIdx = idx
        }
      }
      if (bestIdx < 0) break
      used[bestIdx] = 1
      this.homingAssignedMask[bestIdx] = 1
      const sx = driftPosX[bestIdx]
      const sy = driftPosY[bestIdx]
      const dx = tx - sx
      const dy = ty - sy
      const curveSign = (tIdx % 2 === 0 ? 1 : -1) * (0.14 + startupSeed(bestIdx, 21) * 0.16)
      this.homingAssignments.push({
        starIndex: bestIdx,
        role: 'star',
        startX: sx,
        startY: sy,
        ctrlX: (sx + tx) * 0.5 - dy * curveSign,
        ctrlY: (sy + ty) * 0.5 + dx * curveSign,
        targetX: tx,
        targetY: ty,
        startRadius: this.backgroundAppearance[bestIdx].radius,
        targetRadius: target.radius,
        targetColor: this.nightMode ? '#FF6644' : target.color,
        targetBrightness: target.brightness,
        delayFrac: (tIdx / liveCount) * 0.18 + startupSeed(bestIdx, 22) * 0.08
      })
    }
  }

  private refreshTitle(): void {
    this.title = I18n.getLanguage() === 'zh_CN' ? '星象仪' :
      I18n.getLanguage() === 'zh_TW' || I18n.getLanguage() === 'zh_HK' ? '星象儀' : 'Stellarium'
    if (!I18n.getLanguage().startsWith('zh')) {
      try {
        this.title = this.getUIContext().getHostContext()?.resourceManager.getStringSync($r('app.string.QAbility_label').id) || 'Stellarium'
      } catch (_error) {}
    }
    if (this.ready) this.prepareLetters()
  }

  private prepareLetters(): void {
    if (this.canvasWidth < 1 || this.canvasHeight < 1) return
    const maskWidth = 640
    const maskHeight = 120
    const mask = new OffscreenCanvas(maskWidth, maskHeight)
    const pen = mask.getContext('2d', new RenderingContextSettings(true))
    pen.font = '400 72px sans-serif'
    const measured = Math.max(1, pen.measureText(this.title).width)
    const maskFont = Math.min(72, 580 / measured * 72)
    pen.font = `400 ${maskFont}px sans-serif`
    pen.textAlign = 'center'
    pen.textBaseline = 'middle'
    pen.fillStyle = AstroColors.starPoint
    pen.fillText(this.title, maskWidth / 2, maskHeight / 2)
    const pixels = pen.getImageData(0, 0, maskWidth, maskHeight)
    const scale = Math.min((this.canvasWidth - 48) / maskWidth, 1.1)
    this.fontSize = maskFont * scale
    const candidates: StartupPoint[] = []
    let seed = 1779033703
    for (let sample = 1; sample <= 30000 && candidates.length < 900; sample++) {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
      const horizontal = seed / 4294967296
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
      const vertical = seed / 4294967296
      const column = Math.floor(horizontal * pixels.width)
      const row = Math.floor(vertical * pixels.height)
      if (pixels.data[(row * pixels.width + column) * 4 + 3] > 160) {
        candidates.push({ x: this.canvasWidth / 2 + (horizontal - 0.5) * maskWidth * scale,
          y: this.canvasHeight / 2 + (vertical - 0.5) * maskHeight * scale })
      }
    }
    const skip = Math.max(1, Math.ceil(candidates.length / 900))
    const sampled = candidates.filter((_point: StartupPoint, index: number): boolean => index % skip === 0)
    if (sampled.length > 0) {
      let minimumX = this.canvasWidth
      let maximumX = 0
      let minimumY = this.canvasHeight
      let maximumY = 0
      sampled.forEach((point: StartupPoint) => {
        minimumX = Math.min(minimumX, point.x)
        maximumX = Math.max(maximumX, point.x)
        minimumY = Math.min(minimumY, point.y)
        maximumY = Math.max(maximumY, point.y)
      })
      const fit = Math.min(Math.min(this.canvasWidth * 0.62, 500) / Math.max(1, maximumX - minimumX),
        Math.min(70, this.canvasHeight * 0.12) / Math.max(1, maximumY - minimumY))
      this.targets = sampled.map((point: StartupPoint): StartupPoint => ({
        x: this.canvasWidth / 2 + (point.x - (minimumX + maximumX) / 2) * fit,
        y: this.canvasHeight * 0.42 + (point.y - (minimumY + maximumY) / 2) * fit
      }))
    } else this.targets = []
    this.letterGroups = this.targets.map((_point: StartupPoint, index: number): number => {
      const weight = startupSeed(index, 10)
      return weight < 0.35 ? 0 : weight < 0.68 ? 1 : weight < 0.83 ? 2 :
        weight < 0.91 ? 3 : weight < 0.98 ? 4 : 5
    })
    this.draw()
  }

  private stopMotion(): void {
    if (this.timer >= 0) clearInterval(this.timer)
    this.timer = -1
  }

  private updateMotion(): void {
    this.stopMotion()
    if (!this.ready || !this.foreground) return
    this.lastTick = Date.now()
    this.timer = setInterval(() => {
      const now = Date.now()
      const step = Math.min(100, now - this.lastTick)
      this.elapsed += step
      if (!this.nativeStartupAllowed) {
        this.lastTick = now
        this.draw()
        return
      }
      if (!this.skyPrepared && this.assemblyElapsed < STARTUP_GATHER_MS) {
        this.assemblyElapsed += Math.min(step, 33)
        this.lastTick = now
        this.draw()
        return
      }
      this.assemblyElapsed += step
      // The homing/reveal waits for the sky gate; it is the hand-off signal
      // ("resources ready, enter the main UI"), so it must not run on a timer
      // decoupled from actual readiness.
      if (this.skyPrepared && !this.releaseStarted && this.assemblyElapsed >= STARTUP_GATHER_MS) {
        this.releaseStarted = true
        this.releaseStartElapsed = this.elapsed
        if (this.buildHomingAssignments !== undefined) {
          this.buildHomingAssignments()
        }
      }
      if (this.releaseStarted) this.releaseElapsed += step
      this.lastTick = now
      this.draw()
      // Publish artComplete once wandering stars finish flying home into real coordinates
      // (with a 350ms grace window for getStartupSkyTargets to arrive from native bridge).
      const hasTargets = this.parsedTargets !== null && this.parsedTargets !== undefined
      const graceDone = this.releaseElapsed >= 350
      const homingDone = hasTargets ? (this.releaseElapsed >= STARTUP_HOMING_MS) : graceDone
      if (!this.artComplete && this.releaseStarted && homingDone) {
        this.artComplete = true
        hilog.info(0, 'StellariumStartup', '[startup] title-released activeMs=%{public}d', this.elapsed)
        AppStorage.setOrCreate('stellariumStartupArtComplete', true)
      }
    }, 16)
  }

  private updateDomeSweepTrigger(homingU: number): void {
    if (this.domeSweepStartElapsed >= 0) return
    if (this.startupLandscapeMode === 'mist' || this.startupLandscapeMode === 'none') {
      if (this.elapsed >= 5800 || homingU >= 0.14) {
        this.domeSweepStartElapsed = this.elapsed
      }
      return
    }
    const dataset = this.cachedDataset !== null && this.cachedProjMode === this.startupLandscapeMode
      ? this.cachedDataset
      : getStartupLandscapeDataset(this.startupLandscapeMode)
    const props = dataset.props
    if (props.length === 0) {
      if (this.elapsed >= 4800 || homingU >= 0.14) {
        this.domeSweepStartElapsed = this.elapsed
      }
      return
    }
    let minVisibleP = 1.0
    for (let i = 0; i < props.length; i++) {
      const prop = props[i]
      // Check all props inside the visible cold-launch horizontal field of view
      if (prop.az1Deg < -58 || prop.az0Deg > 66) continue
      const p = this.propProgress(prop, homingU)
      if (p < minVisibleP) minVisibleP = p
    }
    if (minVisibleP >= 0.94 || homingU >= 0.14) {
      this.domeSweepStartElapsed = this.elapsed
    }
  }

  private drawPlanetariumDome(pen: CanvasRenderingContext2D, homingU: number): void {
    pen.globalAlpha = 1
    const w = this.canvasWidth
    const h = this.canvasHeight
    if (w < 40 || h < 40) return

    this.updateDomeSweepTrigger(homingU)

    const domeEnter = startupEase((this.elapsed - 400) / 1400)
    if (domeEnter <= 0.002) return
    const domeOut = 1 - startupEase((homingU - 0.58) / 0.40)
    if (domeOut <= 0.002) return

    const unfold = startupEase((this.elapsed - 650) / 3000)
    const breath = 0.88 + 0.12 * Math.sin(this.elapsed * 0.002)
    const alphaScale = domeEnter * domeOut * breath

    const lineRgb = this.nightMode ? '196, 56, 42' : '118, 166, 232'
    const glowRgb = this.nightMode ? '140, 32, 22' : '58, 102, 178'
    const flashCoreRgb = this.nightMode ? '255, 138, 98' : '216, 238, 255'
    const flashAuraRgb = this.nightMode ? '230, 72, 48' : '128, 186, 255'

    // Subtle dark-stage horizon backlight band directly behind the unfolding Guereins cutouts
    const centerHorizon = projectStereographicAltAz(0, 0.062, w, h)
    const bandTop = Math.max(0, centerHorizon.y - h * 0.24)
    const bandBottom = Math.min(h, centerHorizon.y + 24)
    const hGrad = pen.createLinearGradient(0, bandTop, 0, bandBottom)
    hGrad.addColorStop(0, `rgba(${glowRgb}, 0)`)
    hGrad.addColorStop(0.65, `rgba(${glowRgb}, ${(0.09 * alphaScale).toFixed(4)})`)
    hGrad.addColorStop(0.95, `rgba(${glowRgb}, ${(0.17 * alphaScale).toFixed(4)})`)
    hGrad.addColorStop(1, `rgba(${glowRgb}, 0)`)
    pen.globalAlpha = 1
    pen.fillStyle = hGrad
    pen.fillRect(0, bandTop, w, bandBottom - bandTop)

    // True Stereographic altitude dome rings (15, 30, 45, 60 deg)
    const altRings: number[] = [60, 45, 30, 15]
    for (let r = 0; r < altRings.length; r++) {
      const altDeg = altRings[r]
      const ringReveal = startupEase((unfold - r * 0.16) / 0.32)
      if (ringReveal <= 0.005) continue
      const altRad = altDeg * Math.PI / 180
      pen.beginPath()
      let started = false
      for (let s = -28; s <= 28; s++) {
        const azRad = (s * 2.5) * Math.PI / 180
        const pt = projectStereographicAltAz(azRad, altRad, w, h)
        if (!started) {
          pen.moveTo(pt.x, pt.y)
          started = true
        } else {
          pen.lineTo(pt.x, pt.y)
        }
      }
      pen.lineWidth = 0.85
      pen.strokeStyle = `rgba(${lineRgb}, ${(0.115 * ringReveal * alphaScale).toFixed(4)})`
      pen.stroke()
    }

    // Collect visible vertical meridian indices from RIGHT (+m) to LEFT (-m) so the flash sweep
    // starts immediately at the rightmost visible rib and flows cleanly across to the leftmost rib!
    const visibleMeridians: number[] = []
    for (let m = 4; m >= -4; m--) {
      const samplePt = projectStereographicAltAz((m * 15) * Math.PI / 180, 26 * Math.PI / 180, w, h)
      if (samplePt.x >= -12 && samplePt.x <= w + 12) {
        visibleMeridians.push(m)
      }
    }

    // Restrained azimuth meridian ribs descending from zenith to the curved horizon,
    // with a calm, unhurried right-to-left shimmer wave bridging landscape completion -> star readiness.
    const minAltDeg = Math.max(0, 70 * (1 - unfold))
    const sweepElapsed = this.domeSweepStartElapsed >= 0 ? (this.elapsed - this.domeSweepStartElapsed) : -1
    const ribStaggerMs = 210
    const ribFlashDurMs = 780
    const singleSweepMs = Math.max(1, visibleMeridians.length - 1) * ribStaggerMs + ribFlashDurMs
    const cyclePeriodMs = singleSweepMs + 700
    const activeWaveMs = sweepElapsed >= 0 ? (sweepElapsed % cyclePeriodMs) : -1

    for (let idx = 0; idx < visibleMeridians.length; idx++) {
      const m = visibleMeridians[idx]
      const azRad = (m * 15) * Math.PI / 180
      pen.beginPath()
      let started = false
      for (let s = 0; s <= 18; s++) {
        const altDeg = 70 - (70 - minAltDeg) * (s / 18)
        const pt = projectStereographicAltAz(azRad, altDeg * Math.PI / 180, w, h)
        if (!started) {
          pen.moveTo(pt.x, pt.y)
          started = true
        } else {
          pen.lineTo(pt.x, pt.y)
        }
      }
      const major = m % 2 === 0
      pen.lineWidth = major ? 1.0 : 0.7
      pen.strokeStyle = `rgba(${lineRgb}, ${((major ? 0.13 : 0.08) * alphaScale).toFixed(4)})`
      pen.stroke()

      // Soft, slow right-to-left shimmer envelope for this vertical meridian line
      if (activeWaveMs >= 0) {
        const localMs = activeWaveMs - idx * ribStaggerMs
        if (localMs > 0 && localMs < ribFlashDurMs) {
          const u = localMs / ribFlashDurMs
          // Velvety symmetric bell pulse (gentle rise & lingering fade, never harsh)
          const flash = Math.pow(Math.sin(u * Math.PI), 1.55)
          const fAlpha = flash * domeOut
          if (fAlpha > 0.008) {
            // 1. Subtle soft aura along the vertical rib
            pen.lineWidth = major ? 2.6 : 2.1
            pen.strokeStyle = `rgba(${flashAuraRgb}, ${(0.085 * fAlpha).toFixed(4)})`
            pen.stroke()
            // 2. Restrained luminous highlight along the vertical rib
            pen.lineWidth = major ? 1.25 : 0.95
            pen.strokeStyle = `rgba(${flashCoreRgb}, ${(0.24 * fAlpha).toFixed(4)})`
            pen.stroke()
          }
        }
      }
    }
  }

  private propProgress(prop: StartupLandscapeProp, homingU: number): number {
    // Staggered unfolding throughout the loading wait (~1.1s -> ~8.7s)
    const startMs = 1100 + prop.delay * STARTUP_PROP_WINDOW_MS
    const timeProgress = clamp01((this.elapsed - startMs) / STARTUP_PROP_DURATION_MS)
    if (!this.releaseStarted) return timeProgress
    // When engine finishes early, accelerate any remaining props smoothly so all lock upright before handoff
    const finishBoost = startupEase(homingU / 0.62)
    return Math.max(timeProgress, finishBoost)
  }

  private fillPaperFacet(pen: CanvasRenderingContext2D, faceLight: number): void {
    const fl = clamp01(faceLight)
    if (this.nightMode) {
      const r = Math.round(12 + fl * 98)
      const g = Math.round(4 + fl * 26)
      const b = Math.round(4 + fl * 20)
      pen.fillStyle = `rgb(${r}, ${g}, ${b})`
    } else {
      const r = Math.round(6 + fl * 78)
      const g = Math.round(9 + fl * 108)
      const b = Math.round(16 + fl * 158)
      pen.fillStyle = `rgb(${r}, ${g}, ${b})`
    }
    pen.fill()
  }

  private drawHingedAccordionProp(
    pen: CanvasRenderingContext2D,
    prop: StartupLandscapeProp,
    baseXs: number[],
    baseYs: number[],
    topYs: number[],
    maxHeightPx: number,
    propW: number,
    p: number,
    homingU: number
  ): void {
    const n = baseXs.length
    const folds = prop.foldStyle === 'hinge1' ? 1 : Math.max(2, Math.min(4, prop.folds))
    const stripMaxH = maxHeightPx / folds
    const midIdx = Math.floor(n / 2)
    const midBaseX = baseXs[midIdx]
    const midBaseY = baseYs[midIdx]

    // Precompute per-strip hinge angles, stacked vertical heights, and Z-fold horizontal shear
    const stripSin: number[] = new Array(folds)
    const stripCos: number[] = new Array(folds)
    const cumHeightBottom: number[] = new Array(folds)
    const cumHeightTop: number[] = new Array(folds)
    const shearBottom: number[] = new Array(folds)
    const shearTop: number[] = new Array(folds)

    let accH = 0
    let accShear = 0
    const staggerStep = folds === 1 ? 0 : (folds === 2 ? 0.16 : 0.11)
    for (let k = 0; k < folds; k++) {
      const delayK = k * staggerStep
      const localU = clamp01((p - delayK) / Math.max(0.28, 1 - (folds - 1) * staggerStep))
      const theta = accordionFoldAngle(localU)
      const sT = Math.sin(theta)
      const cT = Math.max(0, Math.cos(theta))
      stripSin[k] = sT
      stripCos[k] = cT
      cumHeightBottom[k] = accH
      accH += stripMaxH * sT
      cumHeightTop[k] = accH
      shearBottom[k] = accShear
      const zDir = (k % 2 === 0) ? 1 : -1
      const shearAmp = folds === 1 ? Math.min(maxHeightPx * 0.36, 14) : (folds === 2 ? Math.min(stripMaxH * 0.92, 24) : Math.min(stripMaxH * 0.78, 20))
      accShear += zDir * cT * shearAmp
      shearTop[k] = accShear
    }

    // 1. Mechanical push struts tailored to fold count (1 central rod for hinge1, V-struts for zfold2, X-scissor for zfold3/4)
    const activeFolding = p > 0.02 && p < 0.985
    if (activeFolding) {
      const strutAlpha = Math.sin(clamp01(p) * Math.PI) * (1 - homingU * 0.65)
      if (strutAlpha > 0.02) {
        const strutRgb = this.nightMode ? '220, 82, 58' : '152, 192, 242'
        const anchorY = midBaseY + Math.min(18, maxHeightPx * 0.30)
        const jointK = Math.min(folds - 1, Math.max(0, folds - 2))
        const jointY = midBaseY - cumHeightTop[jointK] * (folds === 1 ? 0.62 : 1.0)
        const jointX = midBaseX + shearTop[jointK] * (folds === 1 ? 0.62 : 1.0)

        pen.strokeStyle = `rgba(${strutRgb}, ${(0.56 * strutAlpha).toFixed(4)})`
        pen.lineWidth = 1.35
        pen.beginPath()
        if (folds === 1) {
          // Single angled push rod for rigid single-flap pop-up
          pen.moveTo(midBaseX + propW * 0.16, anchorY)
          pen.lineTo(jointX, jointY)
          pen.stroke()
          pen.fillStyle = `rgba(${strutRgb}, ${(0.78 * strutAlpha).toFixed(4)})`
          pen.beginPath()
          pen.arc(jointX, jointY, 2.0, 0, Math.PI * 2)
          pen.fill()
        } else {
          const leftAnchorX = midBaseX - propW * 0.32
          const rightAnchorX = midBaseX + propW * 0.32
          const leftJointX = jointX - propW * 0.16
          const rightJointX = jointX + propW * 0.16
          pen.moveTo(leftAnchorX, anchorY)
          pen.lineTo(leftJointX, jointY)
          pen.moveTo(rightAnchorX, anchorY)
          pen.lineTo(rightJointX, jointY)
          if (folds >= 3) {
            pen.moveTo(leftAnchorX + propW * 0.06, anchorY - 3)
            pen.lineTo(rightJointX, jointY + 3)
            pen.moveTo(rightAnchorX - propW * 0.06, anchorY - 3)
            pen.lineTo(leftJointX, jointY + 3)
          }
          pen.stroke()
          pen.fillStyle = `rgba(${strutRgb}, ${(0.78 * strutAlpha).toFixed(4)})`
          pen.beginPath()
          pen.arc(leftJointX, jointY, 2.0, 0, Math.PI * 2)
          pen.arc(rightJointX, jointY, 2.0, 0, Math.PI * 2)
          pen.fill()
        }
      }
    }

    // 2. Draw horizontal accordion strips rooted seamlessly along the EXACT curved meadow baseYs[i]
    for (let k = 0; k < folds; k++) {
      const sT = stripSin[k]
      if (sT <= 0.02) continue
      const cT = stripCos[k]
      const v0 = k / folds
      const v1 = (k + 1) / folds
      const hBot = cumHeightBottom[k]
      const hTop = cumHeightTop[k]
      const shBot = shearBottom[k]
      const shTop = shearTop[k]
      const trapAmt = folds === 1 ? 0.14 : 0.10
      const trapBot = 1 - (k % 2 === 0 ? 0.0 : trapAmt * cT)
      const trapTop = 1 - (k % 2 === 0 ? trapAmt * cT : 0.0)
      const rootSink = k === 0 ? 2.2 : 0.0

      let anyInside = false
      pen.beginPath()
      for (let i = 0; i < n; i++) {
        const colH = Math.max(0, baseYs[i] - topYs[i])
        const colNorm = colH / Math.max(1, maxHeightPx)
        const clampedTop = Math.max(v0, Math.min(v1, colNorm))
        if (clampedTop > v0 + 0.002) anyInside = true
        const fracInStrip = (clampedTop - v0) / (v1 - v0)
        const yVal = baseYs[i] + rootSink * (1 - fracInStrip) - (hBot + (hTop - hBot) * fracInStrip)
        const shVal = shBot + (shTop - shBot) * fracInStrip
        const trap = trapBot + (trapTop - trapBot) * fracInStrip
        const xVal = midBaseX + (baseXs[i] - midBaseX) * trap + shVal
        if (i === 0) pen.moveTo(xVal, yVal)
        else pen.lineTo(xVal, yVal)
      }
      if (!anyInside) continue
      for (let i = n - 1; i >= 0; i--) {
        const xVal = midBaseX + (baseXs[i] - midBaseX) * trapBot + shBot
        const yVal = baseYs[i] + rootSink - hBot
        pen.lineTo(xVal, yVal)
      }
      pen.closePath()

      const isUpFace = (k % 2 === 0)
      const faceLight = folds === 1
        ? Math.pow(cT, 0.82) * 0.92
        : (isUpFace ? Math.pow(cT, 0.85) : Math.pow(cT, 1.9) * 0.12)
      this.fillPaperFacet(pen, faceLight)

      // Crisp fold-crease lines along horizontal fold hinges (skip k==0 ground seam so there is never a flat bar)
      if (cT > 0.03) {
        const creaseRgb = this.nightMode ? '236, 96, 68' : '176, 214, 255'
        if (k > 0) {
          pen.strokeStyle = `rgba(${creaseRgb}, ${(0.62 * cT).toFixed(4)})`
          pen.lineWidth = folds === 2 ? 1.25 : 1.0
          pen.beginPath()
          let started = false
          for (let i = 0; i < n; i++) {
            const colNorm = Math.max(0, baseYs[i] - topYs[i]) / Math.max(1, maxHeightPx)
            if (colNorm < v0 + 0.01) continue
            const xVal = midBaseX + (baseXs[i] - midBaseX) * trapBot + shBot
            const yVal = baseYs[i] - hBot
            if (!started) {
              pen.moveTo(xVal, yVal)
              started = true
            } else {
              pen.lineTo(xVal, yVal)
            }
          }
          if (started) pen.stroke()
        }
        // Subtle top rim highlight while single-flap or top strip is tilted
        if (k === folds - 1) {
          pen.strokeStyle = `rgba(${creaseRgb}, ${(0.40 * cT).toFixed(4)})`
          pen.lineWidth = 0.9
          pen.beginPath()
          let rimStarted = false
          for (let i = 0; i < n; i++) {
            const colNorm = Math.max(0, baseYs[i] - topYs[i]) / Math.max(1, maxHeightPx)
            const clampedTop = Math.max(v0, Math.min(v1, colNorm))
            const fracInStrip = (clampedTop - v0) / (v1 - v0)
            const yVal = baseYs[i] - (hBot + (hTop - hBot) * fracInStrip)
            const shVal = shBot + (shTop - shBot) * fracInStrip
            const trap = trapBot + (trapTop - trapBot) * fracInStrip
            const xVal = midBaseX + (baseXs[i] - midBaseX) * trap + shVal
            if (!rimStarted) {
              pen.moveTo(xVal, yVal)
              rimStarted = true
            } else {
              pen.lineTo(xVal, yVal)
            }
          }
          if (rimStarted) pen.stroke()
        }
      }
    }

    // Subtle cutout cottage window silhouettes when prop is a house
    if (prop.kind === 'house' && p > 0.45) {
      const winAlpha = clamp01((p - 0.45) / 0.35) * (1 - homingU * 0.7) * 0.30
      if (winAlpha > 0.02) {
        const winW = Math.max(2.5, propW * 0.14)
        const winH = Math.max(3.0, maxHeightPx * 0.22)
        const winY = midBaseY - cumHeightTop[folds - 1] * 0.52
        pen.fillStyle = this.nightMode ? `rgba(180, 60, 40, ${winAlpha.toFixed(4)})` : `rgba(110, 155, 220, ${winAlpha.toFixed(4)})`
        pen.fillRect(midBaseX - propW * 0.22, winY, winW, winH)
        pen.fillRect(midBaseX + propW * 0.08, winY, winW, winH)
      }
    }
  }

  private drawWingRiseProp(
    pen: CanvasRenderingContext2D,
    baseXs: number[],
    baseYs: number[],
    topYs: number[],
    maxHeightPx: number,
    p: number,
    homingU: number,
    horizonPts: ProjectedVertex[]
  ): void {
    const w = this.canvasWidth
    const n = baseXs.length
    const idxL = Math.max(2, Math.floor((n - 1) * 0.28))
    const idxR = Math.min(n - 3, Math.ceil((n - 1) * 0.72))
    const hingeLX = baseXs[idxL]
    const hingeRX = baseXs[idxR]
    const midIdx = Math.floor(n / 2)

    // Phase 1 (0.0 -> 0.54): bush rises vertically straight up out of the curved meadow slot!
    const liftU = clamp01(p / 0.54)
    const liftBase = 1 - Math.pow(1 - liftU, 3)
    const liftBounce = p > 0.44 ? Math.sin((p - 0.44) * 14) * Math.exp(-(p - 0.44) * 6.5) * 0.05 : 0
    const dropY = Math.max(0, (1 - (liftBase + liftBounce)) * (maxHeightPx + 8))

    // Phase 2 (0.34 -> 1.0): left and right wings unfold horizontally outward around vertical creases!
    const startAng = 2.68 // ~154 deg folded inward across center spine
    const angL = wingOpenAngle(clamp01((p - 0.32) / 0.62), startAng)
    const angR = wingOpenAngle(clamp01((p - 0.38) / 0.62), startAng)

    // Clip cleanly ABOVE the exact curved Stereographic meadow so the bush slides out of the ground!
    pen.save()
    pen.beginPath()
    pen.moveTo(-20, -20)
    pen.lineTo(w + 20, -20)
    for (let s = horizonPts.length - 1; s >= 0; s--) {
      pen.lineTo(horizonPts[s].x, horizonPts[s].y + 2.0)
    }
    pen.closePath()
    pen.clip()

    // Vertical hydraulic lift piston rod behind center spine while rising
    if (p > 0.02 && p < 0.88) {
      const rodAlpha = Math.sin(clamp01(p / 0.88) * Math.PI) * (1 - homingU * 0.7) * 0.55
      if (rodAlpha > 0.02) {
        const rodRgb = this.nightMode ? '220, 82, 58' : '152, 192, 242'
        pen.strokeStyle = `rgba(${rodRgb}, ${rodAlpha.toFixed(4)})`
        pen.lineWidth = 1.6
        pen.beginPath()
        pen.moveTo(baseXs[midIdx], baseYs[midIdx] + 4)
        pen.lineTo(baseXs[midIdx], topYs[midIdx] + dropY + maxHeightPx * 0.25)
        pen.stroke()
      }
    }

    const drawCenterSpine = (): void => {
      pen.beginPath()
      for (let i = idxL; i <= idxR; i++) {
        const x = baseXs[i]
        const y = topYs[i] + dropY
        if (i === idxL) pen.moveTo(x, y)
        else pen.lineTo(x, y)
      }
      for (let i = idxR; i >= idxL; i--) {
        pen.lineTo(baseXs[i], baseYs[i] + dropY + 4)
      }
      pen.closePath()
      const spineLight = (1 - liftU) * 0.35 + Math.max(Math.sin(angL), Math.sin(angR)) * 0.16
      this.fillPaperFacet(pen, spineLight)
    }

    const drawWing = (isLeft: boolean, ang: number): void => {
      const i0 = isLeft ? 0 : idxR
      const i1 = isLeft ? idxL : (n - 1)
      const hingeX = isLeft ? hingeLX : hingeRX
      const cosA = Math.cos(ang)
      const sinA = Math.sin(ang)
      pen.beginPath()
      for (let i = i0; i <= i1; i++) {
        const dx = baseXs[i] - hingeX
        const x = hingeX + dx * cosA
        const yLift = sinA * Math.abs(dx) * 0.24
        const y = topYs[i] + dropY - yLift
        if (i === i0) pen.moveTo(x, y)
        else pen.lineTo(x, y)
      }
      for (let i = i1; i >= i0; i--) {
        const dx = baseXs[i] - hingeX
        const x = hingeX + dx * cosA
        const yLift = sinA * Math.abs(dx) * 0.08
        const y = baseYs[i] + dropY + 4 - yLift
        pen.lineTo(x, y)
      }
      pen.closePath()
      // Swinging cardboard wing catches bright side-raking light around 90 deg, settles to dark silhouette at 0 deg!
      const wingLight = Math.pow(Math.abs(sinA), 0.72) * (isLeft ? 0.92 : 0.68) + (ang > Math.PI * 0.5 ? 0.22 : 0)
      this.fillPaperFacet(pen, wingLight)

      // Crisp vertical fold-crease highlight along the vertical wing hinge while folding/unfolding
      if (ang > 0.05) {
        const hingeIdx = isLeft ? idxL : idxR
        const creaseRgb = this.nightMode ? '236, 96, 68' : '180, 218, 255'
        const creaseAlpha = clamp01(ang / 1.4) * 0.70
        pen.strokeStyle = `rgba(${creaseRgb}, ${creaseAlpha.toFixed(4)})`
        pen.lineWidth = 1.15
        pen.beginPath()
        pen.moveTo(hingeX, topYs[hingeIdx] + dropY)
        pen.lineTo(hingeX, baseYs[hingeIdx] + dropY + 2)
        pen.stroke()
      }
    }

    // Painter's order: draw center spine first, then wings on top when folded inward (ang > 90 deg) or swinging open
    drawCenterSpine()
    drawWing(true, angL)
    drawWing(false, angR)

    pen.restore()
  }

  private drawBookOpenProp(
    pen: CanvasRenderingContext2D,
    baseXs: number[],
    baseYs: number[],
    topYs: number[],
    maxHeightPx: number,
    p: number,
    homingU: number,
    horizonPts: ProjectedVertex[]
  ): void {
    const w = this.canvasWidth
    const n = baseXs.length
    const midIdx = Math.floor(n / 2)
    const spineX = baseXs[midIdx]

    // Rises vertically out of the curved meadow while folded like a V-shaped book, then opens flat!
    const liftU = clamp01(p / 0.50)
    const liftEase = 1 - Math.pow(1 - liftU, 3)
    const dropY = Math.max(0, (1 - liftEase) * (maxHeightPx + 6))
    const bookAng = wingOpenAngle(clamp01((p - 0.24) / 0.76), 1.38) // ~79 deg -> 0 deg
    const cosA = Math.cos(bookAng)
    const sinA = Math.sin(bookAng)

    pen.save()
    pen.beginPath()
    pen.moveTo(-20, -20)
    pen.lineTo(w + 20, -20)
    for (let s = horizonPts.length - 1; s >= 0; s--) {
      pen.lineTo(horizonPts[s].x, horizonPts[s].y + 2.0)
    }
    pen.closePath()
    pen.clip()

    // Draw Left Leaf (lit) & Right Leaf (shadowed contrast) opening from the vertical center spine
    for (let side = 0; side < 2; side++) {
      const i0 = side === 0 ? 0 : midIdx
      const i1 = side === 0 ? midIdx : (n - 1)
      pen.beginPath()
      for (let i = i0; i <= i1; i++) {
        const dx = baseXs[i] - spineX
        const x = spineX + dx * cosA
        const yLift = sinA * Math.abs(dx) * 0.22
        const y = topYs[i] + dropY - yLift
        if (i === i0) pen.moveTo(x, y)
        else pen.lineTo(x, y)
      }
      for (let i = i1; i >= i0; i--) {
        const dx = baseXs[i] - spineX
        const x = spineX + dx * cosA
        const yLift = sinA * Math.abs(dx) * 0.06
        const y = baseYs[i] + dropY + 4 - yLift
        pen.lineTo(x, y)
      }
      pen.closePath()
      const leafLight = side === 0 ? Math.pow(sinA, 0.78) * 0.94 : Math.pow(sinA, 1.45) * 0.26
      this.fillPaperFacet(pen, leafLight)
    }

    // Crisp glowing center spine crease while opening
    if (bookAng > 0.04) {
      const creaseRgb = this.nightMode ? '236, 96, 68' : '180, 218, 255'
      const creaseAlpha = clamp01(bookAng / 1.1) * 0.74 * (1 - homingU * 0.6)
      pen.strokeStyle = `rgba(${creaseRgb}, ${creaseAlpha.toFixed(4)})`
      pen.lineWidth = 1.25
      pen.beginPath()
      pen.moveTo(spineX, topYs[midIdx] + dropY)
      pen.lineTo(spineX, baseYs[midIdx] + dropY + 2)
      pen.stroke()
    }

    pen.restore()
  }

  private ensureProjectionCache(): StartupLandscapeDataset {
    const w = this.canvasWidth
    const h = this.canvasHeight
    const mode = this.startupLandscapeMode
    if (this.cachedDataset !== null && this.cachedProjW === w && this.cachedProjH === h && this.cachedProjMode === mode && this.cachedHorizonPts.length > 0) {
      return this.cachedDataset
    }
    this.cachedProjW = w
    this.cachedProjH = h
    this.cachedProjMode = mode
    const dataset = getStartupLandscapeDataset(mode)
    this.cachedDataset = dataset

    const hCount = dataset.baseHorizon.length
    this.cachedHorizonPts = new Array(hCount)
    for (let s = 0; s < hCount; s++) {
      const hp: StartupHorizonPoint = dataset.baseHorizon[s]
      this.cachedHorizonPts[s] = projectStereographicAltAz(hp.azDeg * Math.PI / 180, hp.altRad, w, h)
    }

    const pCount = dataset.props.length
    this.cachedPropGeoms = new Array(pCount)
    for (let idx = 0; idx < pCount; idx++) {
      const prop = dataset.props[idx]
      const n = prop.topAlts.length
      const baseXs: number[] = new Array(n)
      const baseYs: number[] = new Array(n)
      const topYs: number[] = new Array(n)
      let minX = w + 100
      let maxX = -100
      let maxHeightPx = 0
      for (let i = 0; i < n; i++) {
        const frac = i / Math.max(1, n - 1)
        const azDeg = prop.az0Deg + (prop.az1Deg - prop.az0Deg) * frac
        const azRad = azDeg * Math.PI / 180
        const basePt = projectStereographicAltAz(azRad, prop.baseAlts[i], w, h)
        const topPt = projectStereographicAltAz(azRad, prop.topAlts[i], w, h)
        baseXs[i] = basePt.x
        baseYs[i] = basePt.y
        topYs[i] = topPt.y
        if (basePt.x < minX) minX = basePt.x
        if (basePt.x > maxX) maxX = basePt.x
        const colH = basePt.y - topPt.y
        if (colH > maxHeightPx) maxHeightPx = colH
      }
      this.cachedPropGeoms[idx] = {
        baseXs,
        baseYs,
        topYs,
        minX,
        maxX,
        maxHeightPx,
        propW: Math.max(8, maxX - minX),
        visible: !(maxX < -30 || minX > w + 30 || maxHeightPx < 3)
      }
    }
    return dataset
  }

  private drawSingleOrigamiProp(
    pen: CanvasRenderingContext2D,
    prop: StartupLandscapeProp,
    geom: CachedPropGeometry,
    p: number,
    homingU: number,
    horizonPts: ProjectedVertex[]
  ): void {
    // Stay cleanly tucked inside the curved meadow until the prop begins unfolding (ZERO straight floating lines!)
    if (p <= 0.008 || !geom.visible) return
    pen.globalAlpha = 1
    if (prop.foldStyle === 'wing_rise') {
      this.drawWingRiseProp(pen, geom.baseXs, geom.baseYs, geom.topYs, geom.maxHeightPx, p, homingU, horizonPts)
    } else if (prop.foldStyle === 'book_open') {
      this.drawBookOpenProp(pen, geom.baseXs, geom.baseYs, geom.topYs, geom.maxHeightPx, p, homingU, horizonPts)
    } else {
      this.drawHingedAccordionProp(pen, prop, geom.baseXs, geom.baseYs, geom.topYs, geom.maxHeightPx, geom.propW, p, homingU)
    }
  }

  private drawAccordionLandscapeStage(pen: CanvasRenderingContext2D, homingU: number): void {
    pen.globalAlpha = 1
    const w = this.canvasWidth
    const h = this.canvasHeight
    if (w < 40 || h < 40) return
    if (this.parsedTargets !== null && !this.parsedTargets.groundVisible) return

    const dataset = this.ensureProjectionCache()
    const horizonPts = this.cachedHorizonPts
    const hCount = horizonPts.length

    // 1. Continuous curved dark ground plane (100% opaque — cleanly occludes below-horizon stars!)
    pen.beginPath()
    for (let s = 0; s < hCount; s++) {
      if (s === 0) pen.moveTo(horizonPts[s].x, horizonPts[s].y)
      else pen.lineTo(horizonPts[s].x, horizonPts[s].y)
    }
    pen.lineTo(w + 24, h + 24)
    pen.lineTo(-24, h + 24)
    pen.closePath()
    pen.fillStyle = this.nightMode ? '#120303' : '#05070C'
    pen.fill()

    // Subtle curved fold contour line (follows exact Stereographic curve, dissolves smoothly at handoff)
    const hLineAlpha = (1 - homingU * 0.88) * 0.22
    if (hLineAlpha > 0.01) {
      const lineRgb = this.nightMode ? '196, 56, 42' : '118, 166, 232'
      pen.beginPath()
      for (let s = 0; s < hCount; s++) {
        if (s === 0) pen.moveTo(horizonPts[s].x, horizonPts[s].y)
        else pen.lineTo(horizonPts[s].x, horizonPts[s].y)
      }
      pen.lineWidth = 0.95
      pen.strokeStyle = `rgba(${lineRgb}, ${hLineAlpha.toFixed(4)})`
      pen.stroke()
    }

    // 2. Individually segmented origami props for the active landscape with 6 varied fold styles!
    const props = dataset.props
    for (let i = 0; i < props.length; i++) {
      const prop = props[i]
      const p = this.propProgress(prop, homingU)
      this.drawSingleOrigamiProp(pen, prop, this.cachedPropGeoms[i], p, homingU, horizonPts)
    }
  }

  private drawDaytimeSolarIgnition(pen: CanvasRenderingContext2D, homingU: number): void {
    if (this.parsedTargets === null || !this.parsedTargets.isDaytime) return
    if (homingU < 0.14) return
    const w = this.canvasWidth
    const h = this.canvasHeight
    const sunX = this.parsedTargets.sunU * w
    const sunY = this.parsedTargets.sunV * h
    pen.globalAlpha = 1

    // Phase 1 (0.14 -> 0.68): Awakening warm solar corona seed absorbing the incoming golden starlight wisps!
    if (homingU < 0.72) {
      const seedU = startupEase((homingU - 0.14) / 0.52)
      const seedR = 14 + seedU * Math.min(w, h) * 0.16
      const seedGrad = pen.createRadialGradient(sunX, sunY, 1, sunX, sunY, seedR)
      if (this.nightMode) {
        seedGrad.addColorStop(0, `rgba(255, 160, 120, ${(0.88 * seedU).toFixed(4)})`)
        seedGrad.addColorStop(0.28, `rgba(235, 86, 54, ${(0.42 * seedU).toFixed(4)})`)
        seedGrad.addColorStop(1, 'rgba(180, 30, 20, 0)')
      } else {
        seedGrad.addColorStop(0, `rgba(255, 254, 248, ${(0.92 * seedU).toFixed(4)})`)
        seedGrad.addColorStop(0.24, `rgba(255, 232, 178, ${(0.48 * seedU).toFixed(4)})`)
        seedGrad.addColorStop(0.58, `rgba(255, 210, 138, ${(0.14 * seedU).toFixed(4)})`)
        seedGrad.addColorStop(1, 'rgba(255, 200, 120, 0)')
      }
      pen.fillStyle = seedGrad
      pen.beginPath()
      pen.arc(sunX, sunY, seedR, 0, Math.PI * 2)
      pen.fill()
    }

    // Phase 2 (0.62 -> 1.0): Smooth radial solar bloom transitioning cleanly into luminous clear daytime sky-blue!
    if (homingU >= 0.62) {
      const burst = startupEase((homingU - 0.62) / 0.38)
      const maxR = Math.hypot(w, h) * (0.20 + burst * 1.18)
      const grad = pen.createRadialGradient(sunX, sunY, 2, sunX, sunY, maxR)
      if (this.nightMode) {
        grad.addColorStop(0, `rgba(255, 120, 80, ${(0.96 * burst).toFixed(4)})`)
        grad.addColorStop(0.38, `rgba(210, 52, 34, ${(0.66 * burst).toFixed(4)})`)
        grad.addColorStop(1, 'rgba(180, 30, 20, 0)')
      } else {
        grad.addColorStop(0, `rgba(255, 254, 248, ${(0.98 * burst).toFixed(4)})`)
        grad.addColorStop(0.22, `rgba(246, 248, 255, ${(0.86 * burst).toFixed(4)})`)
        grad.addColorStop(0.58, `rgba(148, 192, 242, ${(0.72 * burst).toFixed(4)})`)
        grad.addColorStop(1, `rgba(92, 146, 214, ${(0.52 * burst).toFixed(4)})`)
      }
      pen.fillStyle = grad
      pen.fillRect(0, 0, w, h)
    }
  }

  private ensureMistTerrainMesh(): MistTerrainMeshData | null {
    const w = this.canvasWidth
    const h = this.canvasHeight
    if (w < 40 || h < 40) return null
    if (this.cachedMistMesh !== null && this.cachedMistMeshW === w && this.cachedMistMeshH === h) {
      return this.cachedMistMesh
    }
    this.cachedMistMeshW = w
    this.cachedMistMeshH = h
    this.cachedMistMesh = buildMistTerrainMesh(w, h)
    return this.cachedMistMesh
  }

  private drawMistDotMatrixStage(pen: CanvasRenderingContext2D, homingU: number): void {
    pen.globalAlpha = 1
    const w = this.canvasWidth
    const h = this.canvasHeight
    const mesh = this.ensureMistTerrainMesh()
    if (mesh === null) return

    const t = this.elapsed * 0.001
    const rings = mesh.rings
    const cols = mesh.cols
    const total = rings * cols

    // 1. 100% OPAQUE exact 1:1 Mist Mountain outer silhouette from Frame 0 (t = 0)
    //    -> ZERO stars ever appear in the mountain/wave region, and ZERO gap to the mountain edge!
    const skyLen = mesh.skylineXs.length
    pen.beginPath()
    for (let s = 0; s < skyLen; s++) {
      if (s === 0) pen.moveTo(mesh.skylineXs[s], mesh.skylineYs[s])
      else pen.lineTo(mesh.skylineXs[s], mesh.skylineYs[s])
    }
    pen.lineTo(w + 24, h + 24)
    pen.lineTo(-24, h + 24)
    pen.closePath()
    pen.fillStyle = this.nightMode ? '#120303' : '#05070C'
    pen.fill()

    // Subtle atmospheric horizon mist glow hugging the exact mountain ridge crest
    const rimAlpha = (1 - startupEase(homingU / 0.72)) * 0.16
    if (rimAlpha > 0.006) {
      const rimGrad = pen.createLinearGradient(0, h * 0.58, 0, h * 0.72)
      const rimRgb = this.nightMode ? '160, 48, 36' : '74, 124, 198'
      rimGrad.addColorStop(0, `rgba(${rimRgb}, ${rimAlpha.toFixed(4)})`)
      rimGrad.addColorStop(1, `rgba(${rimRgb}, 0)`)
      pen.fillStyle = rimGrad
      pen.fill()
    }

    // 2. Smooth unified fade-in on startup (0.35s -> 1.95s) & dot -> 3D terrain mesh -> live Mist Mountain!
    const enterFade = startupEase((this.elapsed - 350) / 1600)
    const dotExitFade = 1 - startupEase((homingU - 0.16) / 0.50)
    const waveAlpha = enterFade * dotExitFade
    const meshGrow = homingU > 0.005 ? startupEase(homingU / 0.42) : 0
    const meshExitFade = 1 - startupEase((homingU - 0.54) / 0.44)
    const meshAlpha = enterFade * meshGrow * meshExitFade
    if (waveAlpha <= 0.005 && meshAlpha <= 0.005) return

    // 3. Compute animated 3D mountain vertices: during loading, gentle slow flowing wave rides the real 3D slopes;
    //    as homing begins, wave smoothly settles to 0 so every vertex locks 1:1 onto the REAL Mist Mountain surface!
    const waveSettle = 1 - startupEase(homingU / 0.46)
    const curX: number[] = new Array(total)
    const curY: number[] = new Array(total)
    const waveCrest: number[] = new Array(total)

    for (let r = 0; r < rings; r++) {
      const rNorm = r / (rings - 1) // 0 = far horizon mountain, 1 = near foreground slope
      // Keep the farthest horizon ring gently tethered so it hugs the skyline tightly even while flowing
      const amp = (4.0 + Math.pow(rNorm, 1.15) * 15.0) * (h / 900) * waveSettle
      const rowOff = r * cols
      for (let c = 0; c < cols; c++) {
        const idx = rowOff + c
        const u = c / (cols - 1)
        const primary = Math.sin(u * Math.PI * 2.5 - t * 0.62 + r * 0.46)
        const secondary = Math.cos(u * Math.PI * 1.4 - t * 0.36 - r * 0.28)
        curX[idx] = mesh.xs[idx]
        curY[idx] = mesh.ys[idx] - (primary * 0.68 + secondary * 0.32) * amp
        waveCrest[idx] = (primary + 1.0) * 0.5
      }
    }

    // 4. Back-to-front 3D Painter's Render of the REAL Mist Mountain Terrain (FAR ring 0 -> NEAR ring rings-1)!
    //    Opaque dark terrain strips occlude back-ridge lines behind foreground peaks so the 3D mountain
    //    silhouette & overlapping ridges look 100% genuine — zero see-through flat checkerboard!
    const meshRgb = this.nightMode ? '204, 74, 56' : '116, 174, 240'
    const crestRgb = this.nightMode ? '236, 108, 84' : '164, 210, 255'
    const dotColor = this.nightMode ? '#C44A3A' : '#74AAE6'

    for (let r = 0; r < rings; r++) {
      const rNorm = r / (rings - 1)
      const rowOff = r * cols
      const isCrest = mesh.isCrestRing[r]

      // 4A. Occlude background terrain behind this 3D mountain layer (depth-shaded dark mountain fill)
      if (r > 0) {
        pen.beginPath()
        for (let c = 0; c < cols; c++) {
          const idx = rowOff + c
          if (c === 0) pen.moveTo(curX[idx], curY[idx])
          else pen.lineTo(curX[idx], curY[idx])
        }
        pen.lineTo(w + 30, h + 30)
        pen.lineTo(-30, h + 30)
        pen.closePath()
        // Subtle depth-stepped mountain shading matching real Mist Mountain layers (distant slightly lighter mist -> near darker)
        const mistStep = (1 - rNorm) * 0.38
        if (this.nightMode) {
          const rr = Math.round(16 + mistStep * 14)
          const gg = Math.round(4 + mistStep * 4)
          const bb = Math.round(4 + mistStep * 4)
          pen.fillStyle = `rgb(${rr}, ${gg}, ${bb})`
        } else {
          const rr = Math.round(5 + mistStep * 11)
          const gg = Math.round(7 + mistStep * 16)
          const bb = Math.round(13 + mistStep * 26)
          pen.fillStyle = `rgb(${rr}, ${gg}, ${bb})`
        }
        pen.globalAlpha = 1
        pen.fill()
      }

      // 4B. Wireframe mesh edges on THIS mountain layer (growing smoothly outward from the dots!)
      if (meshAlpha > 0.006) {
        const rowDelay = rNorm * 0.24
        const segP = startupEase((homingU - rowDelay * 0.55) / 0.34)
        if (segP > 0.01) {
          const depthAlpha = 0.42 + 0.58 * (1 - Math.abs(rNorm - 0.5) * 0.65)
          // Slope rib lines connecting THIS ring r back to ring r-1 (drawn behind ring r's ridge line!)
          if (r > 0) {
            const prevOff = (r - 1) * cols
            pen.strokeStyle = `rgba(${meshRgb}, ${(0.22 * depthAlpha * meshAlpha).toFixed(4)})`
            pen.lineWidth = 0.78
            pen.beginPath()
            for (let c = 0; c < cols; c++) {
              const i0 = prevOff + c
              const i1 = rowOff + c
              // Only draw visible front-facing slope ribs (where near ring sits below far ring on screen)
              if (curY[i1] < curY[i0] - 2) continue
              const ax = curX[i0]
              const ay = curY[i0]
              const bx = ax + (curX[i1] - ax) * segP
              const by = ay + (curY[i1] - ay) * segP
              pen.moveTo(ax, ay)
              pen.lineTo(bx, by)
            }
            pen.stroke()
          }

          // Contour ridge line connecting (r, c) -> (r, c+1) along the exact 3D mountain contour!
          pen.strokeStyle = isCrest
            ? `rgba(${crestRgb}, ${(0.52 * meshAlpha).toFixed(4)})`
            : `rgba(${meshRgb}, ${(0.30 * depthAlpha * meshAlpha).toFixed(4)})`
          pen.lineWidth = isCrest ? 1.25 : 0.85
          pen.beginPath()
          for (let c = 0; c < cols - 1; c++) {
            const i0 = rowOff + c
            const i1 = i0 + 1
            const ax = curX[i0]
            const ay = curY[i0]
            const bx = ax + (curX[i1] - ax) * segP
            const by = ay + (curY[i1] - ay) * segP
            pen.moveTo(ax, ay)
            pen.lineTo(bx, by)
          }
          pen.stroke()
        }
      }

      // 4C. Flowing translucent-blue round dots sitting directly on THIS 3D mountain layer (ZERO flickering!)
      if (waveAlpha > 0.006) {
        const dotBaseR = (1.15 + Math.pow(rNorm, 1.15) * 1.45) * (isCrest ? 1.16 : 0.96)
        const rowAlpha = (isCrest ? 0.32 : 0.21) * (0.65 + 0.35 * rNorm) * waveAlpha
        pen.fillStyle = dotColor
        pen.globalAlpha = rowAlpha
        pen.beginPath()
        for (let c = 0; c < cols; c++) {
          const idx = rowOff + c
          const px = curX[idx]
          const py = curY[idx]
          if (px < -8 || px > w + 8 || py > h + 8) continue
          const rad = dotBaseR * (0.82 + 0.30 * waveCrest[idx])
          pen.moveTo(px + rad, py)
          pen.arc(px, py, rad, 0, Math.PI * 2)
        }
        pen.fill()
      }
    }

    // 4D. Crisp top-most outer mountain skyline edge highlight during wireframe mesh phase (ZERO edge gap!)
    if (meshAlpha > 0.008) {
      pen.strokeStyle = `rgba(${crestRgb}, ${(0.48 * meshAlpha).toFixed(4)})`
      pen.lineWidth = 1.2
      pen.beginPath()
      for (let s = 0; s < skyLen; s++) {
        if (s === 0) pen.moveTo(mesh.skylineXs[s], mesh.skylineYs[s])
        else pen.lineTo(mesh.skylineXs[s], mesh.skylineYs[s])
      }
      pen.stroke()
    }
  }

  private drawBatchedBackgroundStars(
    pen: CanvasRenderingContext2D,
    hasHoming: boolean,
    homingU: number,
    freezeElapsed: number,
    reveal: number
  ): void {
    if (this.bgColorPalette.length === 0) return
    const w = this.canvasWidth
    const h = this.canvasHeight
    const isDay = hasHoming && this.parsedTargets !== null && this.parsedTargets.isDaytime
    const sunX = isDay && this.parsedTargets !== null ? this.parsedTargets.sunU * w : w * 0.5
    const sunY = isDay && this.parsedTargets !== null ? this.parsedTargets.sunV * h : h * 0.3
    const diag = Math.max(1, Math.hypot(w, h))

    const xs: number[] = new Array(900)
    const ys: number[] = new Array(900)
    const fadeTier: Uint8Array = new Uint8Array(900) // 0 = invisible, 1..4 = quantized organic dissolve tiers
    let anyVisible = false

    for (let index = 0; index < 900; index++) {
      if (hasHoming && this.homingAssignedMask[index] !== 0) continue
      const pt = startupDepthPoint(index + 1800, w, h, freezeElapsed, hasHoming ? 0 : reveal)
      let starFade = 1 - reveal * 0.35
      if (hasHoming) {
        // Staggered organic per-star dissolve (in daytime, washes outward from the awakening Sun like real twilight!)
        let startDelay = startupSeed(index, 25) * 0.34
        if (isDay) {
          const distNorm = Math.hypot(pt.x - sunX, pt.y - sunY) / diag
          startDelay = distNorm * 0.28 + startupSeed(index, 25) * 0.26
        }
        const fadeDur = 0.36 + startupSeed(index, 26) * 0.24
        const localFadeU = clamp01((homingU - startDelay) / fadeDur)
        starFade = 1 - starDockEase(localFadeU)
      }
      if (starFade <= 0.04) continue
      xs[index] = pt.x
      ys[index] = pt.y
      fadeTier[index] = starFade > 0.74 ? 4 : (starFade > 0.48 ? 3 : (starFade > 0.24 ? 2 : 1))
      anyVisible = true
    }
    if (!anyVisible) return

    // 1. Batched soft halos for bright drifting stars (only highest visibility tiers)
    pen.fillStyle = this.nightMode ? '#FF6644' : '#DDE8FF'
    pen.globalAlpha = hasHoming ? 0.045 : 0.065
    pen.beginPath()
    for (let index = 0; index < 900; index++) {
      if (fadeTier[index] < 3) continue
      const r = this.backgroundAppearance[index].radius
      if (r <= 1.35) continue
      const hr = r * 2.9
      pen.moveTo(xs[index] + hr, ys[index])
      pen.arc(xs[index], ys[index], hr, 0, Math.PI * 2)
    }
    pen.fill()

    const pulse = 0.90 + 0.10 * Math.sin(this.elapsed * 0.0022)
    if (!hasHoming) {
      // Loading drift phase: group by authentic star color palette (~5 fill calls!)
      const paletteLen = this.bgColorPalette.length
      for (let g = 0; g < paletteLen; g++) {
        pen.fillStyle = this.bgColorPalette[g]
        pen.globalAlpha = 0.72 * pulse
        pen.beginPath()
        for (let index = 0; index < 900; index++) {
          if (fadeTier[index] === 0 || this.bgColorGroups[index] !== g) continue
          const r = this.backgroundAppearance[index].radius
          pen.moveTo(xs[index] + r, ys[index])
          pen.arc(xs[index], ys[index], r, 0, Math.PI * 2)
        }
        pen.fill()
      }
    } else {
      // Homing twilight dissolve phase: 4 smooth opacity tiers so stars dissolve individually & organically (only 4 fill calls!)
      const tierAlpha: number[] = [0, 0.14, 0.34, 0.56, 0.76]
      pen.fillStyle = this.nightMode ? '#FF6644' : '#DCE7FA'
      for (let tier = 1; tier <= 4; tier++) {
        pen.globalAlpha = tierAlpha[tier] * pulse
        pen.beginPath()
        for (let index = 0; index < 900; index++) {
          if (fadeTier[index] !== tier) continue
          const r = this.backgroundAppearance[index].radius
          pen.moveTo(xs[index] + r, ys[index])
          pen.arc(xs[index], ys[index], r, 0, Math.PI * 2)
        }
        pen.fill()
      }
    }
  }

  private drawBatchedHomingStars(pen: CanvasRenderingContext2D, homingU: number): void {
    const count = this.homingAssignments.length
    if (count === 0) return

    const x0: number[] = new Array(count)
    const y0: number[] = new Array(count)
    const x1: number[] = new Array(count)
    const y1: number[] = new Array(count)
    const x2: number[] = new Array(count)
    const y2: number[] = new Array(count)
    const x3: number[] = new Array(count)
    const y3: number[] = new Array(count)
    const rads: number[] = new Array(count)
    const visTrail: Uint8Array = new Uint8Array(count) // 1 = star docking trail, 2 = golden solar gravity trail
    const aliveRole: Uint8Array = new Uint8Array(count) // 0 = dead, 1 = docking real star, 2 = solar wisp

    let sunSpeedSum = 0
    let sunTrailCount = 0
    let starSpeedSum = 0
    let starTrailCount = 0

    for (let i = 0; i < count; i++) {
      const a = this.homingAssignments[i]
      const isSunMote = a.role === 'sun'
      const flightSpan = isSunMote ? 0.72 : 0.88
      const localU = clamp01((homingU - a.delayFrac) / Math.max(0.24, flightSpan - a.delayFrac))

      if (isSunMote) {
        if (localU >= 0.99) continue
        aliveRole[i] = 2
        // TRUE NON-LINEAR GRAVITATIONAL ACCELERATION: slow drift -> accelerating whip plunge into Sun!
        const e0 = solarGravityEase(localU)
        const iv0 = 1 - e0
        x0[i] = iv0 * iv0 * a.startX + 2 * iv0 * e0 * a.ctrlX + e0 * e0 * a.targetX
        y0[i] = iv0 * iv0 * a.startY + 2 * iv0 * e0 * a.ctrlY + e0 * e0 * a.targetY

        const melt = 1 - clamp01((localU - 0.86) / 0.14) * 0.55
        rads[i] = (a.startRadius + (a.targetRadius - a.startRadius) * e0) * melt

        // Velocity-proportional curved trail: short gentle spark at start -> long curved streak as it whips into Sun!
        const velFactor = Math.pow(localU, 1.35) * (1 - clamp01((localU - 0.90) / 0.10) * 0.6)
        if (velFactor > 0.06 && a.targetRadius >= 0.92) {
          visTrail[i] = 2
          sunSpeedSum += velFactor
          sunTrailCount++
          const span = 0.035 + 0.145 * Math.pow(localU, 1.25)
          const e1 = solarGravityEase(Math.max(0, localU - span * 0.25))
          const e2 = solarGravityEase(Math.max(0, localU - span * 0.58))
          const e3 = solarGravityEase(Math.max(0, localU - span))
          const iv1 = 1 - e1
          const iv2 = 1 - e2
          const iv3 = 1 - e3
          x1[i] = iv1 * iv1 * a.startX + 2 * iv1 * e1 * a.ctrlX + e1 * e1 * a.targetX
          y1[i] = iv1 * iv1 * a.startY + 2 * iv1 * e1 * a.ctrlY + e1 * e1 * a.targetY
          x2[i] = iv2 * iv2 * a.startX + 2 * iv2 * e2 * a.ctrlX + e2 * e2 * a.targetX
          y2[i] = iv2 * iv2 * a.startY + 2 * iv2 * e2 * a.ctrlY + e2 * e2 * a.targetY
          x3[i] = iv3 * iv3 * a.startX + 2 * iv3 * e3 * a.ctrlX + e3 * e3 * a.targetX
          y3[i] = iv3 * iv3 * a.startY + 2 * iv3 * e3 * a.ctrlY + e3 * e3 * a.targetY
        }
      } else {
        aliveRole[i] = 1
        // TRUE NON-LINEAR DOCKING DECELERATION: lively glide -> feather-soft lock onto exact 1:1 real star!
        const e0 = starDockEase(localU)
        const iv0 = 1 - e0
        x0[i] = iv0 * iv0 * a.startX + 2 * iv0 * e0 * a.ctrlX + e0 * e0 * a.targetX
        y0[i] = iv0 * iv0 * a.startY + 2 * iv0 * e0 * a.ctrlY + e0 * e0 * a.targetY

        const lockGlint = localU >= 0.84 ? Math.sin(clamp01((localU - 0.84) / 0.16) * Math.PI) * 0.38 : 0
        rads[i] = a.startRadius + (a.targetRadius - a.startRadius) * e0 + lockGlint * 0.70

        const dockVel = Math.pow(1 - localU, 1.45) * clamp01(localU / 0.14)
        if (dockVel > 0.06 && a.targetRadius > 1.15) {
          visTrail[i] = 1
          starSpeedSum += dockVel
          starTrailCount++
          const span = 0.075 * (0.45 + 0.55 * dockVel)
          const e1 = starDockEase(Math.max(0, localU - span * 0.28))
          const e2 = starDockEase(Math.max(0, localU - span * 0.62))
          const e3 = starDockEase(Math.max(0, localU - span))
          const iv1 = 1 - e1
          const iv2 = 1 - e2
          const iv3 = 1 - e3
          x1[i] = iv1 * iv1 * a.startX + 2 * iv1 * e1 * a.ctrlX + e1 * e1 * a.targetX
          y1[i] = iv1 * iv1 * a.startY + 2 * iv1 * e1 * a.ctrlY + e1 * e1 * a.targetY
          x2[i] = iv2 * iv2 * a.startX + 2 * iv2 * e2 * a.ctrlX + e2 * e2 * a.targetX
          y2[i] = iv2 * iv2 * a.startY + 2 * iv2 * e2 * a.ctrlY + e2 * e2 * a.targetY
          x3[i] = iv3 * iv3 * a.startX + 2 * iv3 * e3 * a.ctrlX + e3 * e3 * a.targetX
          y3[i] = iv3 * iv3 * a.startY + 2 * iv3 * e3 * a.ctrlY + e3 * e3 * a.targetY
        }
      }
    }

    pen.lineCap = 'round'
    pen.lineJoin = 'round'

    // 1A. Batched 3-pass curved golden gravity ribbons (role === 'sun')
    if (sunTrailCount > 0) {
      const amp = clamp01((sunSpeedSum / sunTrailCount) * 1.45)
      pen.strokeStyle = this.nightMode ? '#E86848' : '#FFD486'
      pen.lineWidth = 3.2
      pen.globalAlpha = 0.085 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 2) continue
        pen.moveTo(x3[i], y3[i])
        pen.lineTo(x2[i], y2[i])
        pen.lineTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()

      pen.strokeStyle = this.nightMode ? '#FF9470' : '#FFEBBE'
      pen.lineWidth = 1.65
      pen.globalAlpha = 0.22 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 2) continue
        pen.moveTo(x2[i], y2[i])
        pen.lineTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()

      pen.strokeStyle = this.nightMode ? '#FFC2A8' : '#FFF9E8'
      pen.lineWidth = 0.78
      pen.globalAlpha = 0.48 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 2) continue
        pen.moveTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()
    }

    // 1B. Batched 3-pass curved starlight docking ribbons (role === 'star')
    if (starTrailCount > 0) {
      const amp = clamp01((starSpeedSum / starTrailCount) * 1.6)
      pen.strokeStyle = this.nightMode ? '#E86848' : '#A8CCFF'
      pen.lineWidth = 2.1
      pen.globalAlpha = 0.065 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 1) continue
        pen.moveTo(x3[i], y3[i])
        pen.lineTo(x2[i], y2[i])
        pen.lineTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()

      pen.strokeStyle = this.nightMode ? '#FF9470' : '#D8EBFF'
      pen.lineWidth = 1.1
      pen.globalAlpha = 0.16 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 1) continue
        pen.moveTo(x2[i], y2[i])
        pen.lineTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()

      pen.strokeStyle = this.nightMode ? '#FFC2A8' : '#FFFFFF'
      pen.lineWidth = 0.62
      pen.globalAlpha = 0.34 * amp
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (visTrail[i] !== 1) continue
        pen.moveTo(x1[i], y1[i])
        pen.lineTo(x0[i], y0[i])
      }
      pen.stroke()
    }

    // 2A. Draw real docking stars (both nighttime stars AND daytime-visible bright stars/planets!)
    const starPalette: string[] = this.nightMode
      ? ['#FF6644', '#FF7855', '#FF6644', '#E84C32']
      : ['#9EC8FF', '#F2F6FF', '#FFE4A8', '#FF9854']

    pen.fillStyle = this.nightMode ? '#FF6644' : '#D8E8FF'
    pen.globalAlpha = 0.14
    pen.beginPath()
    for (let i = 0; i < count; i++) {
      if (aliveRole[i] !== 1 || rads[i] <= 1.2) continue
      const hr = rads[i] * 2.7
      pen.moveTo(x0[i] + hr, y0[i])
      pen.arc(x0[i], y0[i], hr, 0, Math.PI * 2)
    }
    pen.fill()

    for (let b = 0; b < 4; b++) {
      pen.fillStyle = starPalette[b]
      pen.globalAlpha = 0.88
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (aliveRole[i] !== 1) continue
        if (spectralBucketIndex(this.homingAssignments[i].targetColor) !== b) continue
        const r = rads[i]
        pen.moveTo(x0[i] + r, y0[i])
        pen.arc(x0[i], y0[i], r, 0, Math.PI * 2)
      }
      pen.fill()
    }

    pen.fillStyle = this.nightMode ? '#FFB49A' : '#FFFFFF'
    pen.globalAlpha = 0.92
    pen.beginPath()
    for (let i = 0; i < count; i++) {
      if (aliveRole[i] !== 1 || rads[i] < 1.55) continue
      const cr = rads[i] * 0.56
      pen.moveTo(x0[i] + cr, y0[i])
      pen.arc(x0[i], y0[i], cr, 0, Math.PI * 2)
    }
    pen.fill()

    // 2B. Draw daytime golden solar motes with soft glow + 4-point diamond star cross-glints
    let anySunMote = false
    for (let i = 0; i < count; i++) {
      if (aliveRole[i] === 2) { anySunMote = true; break }
    }
    if (anySunMote) {
      pen.fillStyle = this.nightMode ? '#FF7A56' : '#FFE2A6'
      pen.globalAlpha = 0.10
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (aliveRole[i] !== 2) continue
        const hr = rads[i] * 3.4
        pen.moveTo(x0[i] + hr, y0[i])
        pen.arc(x0[i], y0[i], hr, 0, Math.PI * 2)
      }
      pen.fill()

      pen.fillStyle = this.nightMode ? '#FFA482' : '#FFF1CC'
      pen.globalAlpha = 0.32
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (aliveRole[i] !== 2) continue
        const mr = rads[i] * 1.65
        pen.moveTo(x0[i] + mr, y0[i])
        pen.arc(x0[i], y0[i], mr, 0, Math.PI * 2)
      }
      pen.fill()

      pen.fillStyle = this.nightMode ? '#FFD4C2' : '#FFFFFF'
      pen.globalAlpha = 0.90
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (aliveRole[i] !== 2) continue
        const cr = Math.max(0.55, rads[i] * 0.78)
        pen.moveTo(x0[i] + cr, y0[i])
        pen.arc(x0[i], y0[i], cr, 0, Math.PI * 2)
      }
      pen.fill()

      pen.strokeStyle = this.nightMode ? '#FFCCB8' : '#FFFDF5'
      pen.lineWidth = 0.75
      pen.globalAlpha = 0.58
      pen.beginPath()
      for (let i = 0; i < count; i++) {
        if (aliveRole[i] !== 2 || rads[i] < 1.60) continue
        const arm = rads[i] * 2.9
        pen.moveTo(x0[i] - arm, y0[i])
        pen.lineTo(x0[i] + arm, y0[i])
        pen.moveTo(x0[i], y0[i] - arm)
        pen.lineTo(x0[i], y0[i] + arm)
      }
      pen.stroke()
    }
  }

  private draw(): void {
    const pen = this.context
    const reveal = this.skyPrepared ? startupEase(this.releaseElapsed / STARTUP_REVEAL_MS) : 0
    const homingU = this.releaseStarted ? clamp01(this.releaseElapsed / STARTUP_HOMING_MS) : 0

    pen.globalAlpha = 1
    pen.fillStyle = this.nightMode ? STARTUP_BG_NIGHT : STARTUP_BG_NORMAL
    pen.fillRect(0, 0, this.canvasWidth, this.canvasHeight)

    // Smoothly match Stellarium's deep nighttime sky luminance during star homing for a zero-seam handoff
    if (!this.nightMode && this.releaseStarted && (this.parsedTargets === null || !this.parsedTargets.isDaytime)) {
      const skyMatch = startupEase((homingU - 0.15) / 0.78)
      if (skyMatch > 0.005) {
        pen.fillStyle = `rgba(3, 5, 10, ${(skyMatch * 0.85).toFixed(4)})`
        pen.fillRect(0, 0, this.canvasWidth, this.canvasHeight)
      }
    }

    // 1. Restrained Stereographic planetarium dome wireframe behind stars & props
    this.drawPlanetariumDome(pen, homingU)

    // 2. Wandering stars during loading -> staggered organic dissolve + non-linear gravity/docking ribbons!
    const hasHoming = this.releaseStarted && this.homingInitialized && this.homingAssignments.length > 0
    const freezeElapsed = hasHoming && this.releaseStartElapsed > 0 ? this.releaseStartElapsed : this.elapsed

    this.drawBatchedBackgroundStars(pen, hasHoming, homingU, freezeElapsed, reveal)
    if (hasHoming) {
      this.drawBatchedHomingStars(pen, homingU)
    }

    // 3. Landscape stage: 3D Mist Mountain dot-to-mesh field, OR segmented origami cutouts for ALL 16 landscapes!
    // Drawn before the star-formed title so tall canopies (like `trees`) occlude below-horizon stars cleanly
    // while keeping the glowing title effortlessly legible!
    if (this.startupLandscapeMode === 'mist') {
      this.drawMistDotMatrixStage(pen, homingU)
    } else if (this.startupLandscapeMode !== 'none') {
      this.drawAccordionLandscapeStage(pen, homingU)
    }

    // 4. Signature star-formed title in upper vault (dissolves cleanly as stars fly home).
    // Clip above the curved ground baseline so early scattered title particles never leak below the horizon!
    const colors: string[] = this.nightMode ? STARTUP_TITLE_COLORS_NIGHT : STARTUP_TITLE_COLORS_NORMAL
    const radii: number[] = [0.32, 0.5, 0.8, 0.5, 0.65, 1.1]
    const brightness: number[] = [0.4, 0.65, 0.85, 0.6, 0.7, 0.95]
    const emphasis = startupEase(this.assemblyElapsed / STARTUP_GATHER_MS)
    const titleFade = hasHoming ? (1 - startupEase(homingU / 0.46)) : (1 - reveal * 0.25)
    if (titleFade > 0.005) {
      const clipToSky = this.startupLandscapeMode !== 'none' && this.startupLandscapeMode !== 'mist' && this.cachedHorizonPts.length > 1
      if (clipToSky) {
        pen.save()
        pen.beginPath()
        pen.moveTo(-20, -20)
        pen.lineTo(this.canvasWidth + 20, -20)
        for (let s = this.cachedHorizonPts.length - 1; s >= 0; s--) {
          pen.lineTo(this.cachedHorizonPts[s].x, this.cachedHorizonPts[s].y)
        }
        pen.closePath()
        pen.clip()
      }
      for (let group = 0; group < 6; group++) {
        pen.fillStyle = colors[group]
        pen.globalAlpha = Math.min(1, brightness[group] + emphasis * 0.2) * titleFade
        pen.beginPath()
        const radius = radii[group] * (1 + emphasis * 0.5)
        for (let index = 0; index < this.targets.length; index++) {
          if (this.letterGroups[index] !== group) continue
          const assembled = startupParticle(index, this.targets[index], this.canvasWidth, this.canvasHeight,
            this.elapsed, this.assemblyElapsed)
          const point = startupReleasePoint(index, assembled, this.canvasWidth, this.canvasHeight, hasHoming ? homingU : reveal)
          pen.moveTo(point.x + radius, point.y)
          pen.arc(point.x, point.y, radius, 0, Math.PI * 2)
        }
        pen.fill()
      }
      if (clipToSky) {
        pen.restore()
      }
    }
    if (this.targets.length === 0) {
      pen.globalAlpha = 0.7 * titleFade
      pen.font = `300 ${this.fontSize}px sans-serif`
      pen.textAlign = 'center'
      pen.textBaseline = 'middle'
      pen.fillText(this.title, this.canvasWidth / 2, this.canvasHeight * 0.42)
    }

    // 5. Daytime solar ignition corona & bloom centered on exact real Sun position
    this.drawDaytimeSolarIgnition(pen, homingU)

    pen.globalAlpha = 1
  }

  build() {
    Canvas(this.context)
      .width('100%').height('100%').backgroundColor(this.nightMode ? STARTUP_BG_NIGHT : STARTUP_BG_NORMAL)
      .accessibilityText(this.title)
      .onReady(() => {
        this.backgroundAppearance = []
        this.bgColorPalette = []
        this.bgColorGroups = new Array(900)
        for (let index = 0; index < 900; index++) {
          const app = startupAppearance(index, this.nightMode)
          this.backgroundAppearance.push(app)
          let pIdx = this.bgColorPalette.indexOf(app.color)
          if (pIdx < 0) {
            pIdx = this.bgColorPalette.length
            this.bgColorPalette.push(app.color)
          }
          this.bgColorGroups[index] = pIdx
        }
        this.ready = true
        this.canvasWidth = this.context.width
        this.canvasHeight = this.context.height
        this.refreshTitle()
        this.updateMotion()
        if (!this.coverReleased) {
          this.coverReleased = true
          this.getUIContext().postFrameCallback(new StartupFirstFrame())
        }
      })
      .onAreaChange((_old: Area, area: Area) => {
        this.canvasWidth = Number(area.width)
        this.canvasHeight = Number(area.height)
        this.cachedProjW = -1
        this.cachedMistMeshW = -1
        if (this.ready) this.prepareLetters()
      })
  }
}
