import { Theme } from '@kit.ArkUI'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { image } from '@kit.ImageKit'
import { connection } from '@kit.NetworkKit'
import { AsyncCallback, BusinessError } from '@ohos.base'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import {
  ReentryFlightEventInfo,
  ReentrySimulationData,
  ReentryTrajectoryPoint,
  formatReentryPhaseLabel,
  formatReentryTMinus
} from '../../state/SpacecraftReentryTypes'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// 载人飞船返回舱 3D 球面弹道地图弹窗（花瓣地图 3D 卫星地球 + 凌空 390km 俯冲再入弧线 + 650km 火流星可见走廊 + 离线降级）
const PETAL_TIMEOUT_MS: number = 12000

function createDotMarkerPixelMap(r: number, g: number, b: number, size: number = 28): image.PixelMap | undefined {
  const buf = new ArrayBuffer(size * size * 4)
  const out = new Uint8Array(buf)
  const cx = (size - 1) * 0.5
  const outerR = size * 0.44
  const innerR = size * 0.30
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const dist = Math.hypot(x - cx, y - cx)
      const off = (y * size + x) * 4
      if (dist <= innerR) {
        out[off] = r; out[off + 1] = g; out[off + 2] = b; out[off + 3] = 255
      } else if (dist <= outerR) {
        out[off] = 255; out[off + 1] = 255; out[off + 2] = 255; out[off + 3] = 235
      } else if (dist <= outerR + 2.2) {
        const alpha = Math.round(110 * (1 - (dist - outerR) / 2.2))
        out[off] = r; out[off + 1] = g; out[off + 2] = b; out[off + 3] = Math.max(0, alpha)
      }
    }
  }
  try {
    return image.createPixelMapSync(buf, {
      size: { width: size, height: size },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL,
      editable: false
    })
  } catch (_e) {
    return undefined
  }
}

@Component
export struct ReentryPetalGlobeModal {
  @Prop simulation: ReentrySimulationData | undefined = undefined
  @Prop language: string = 'zh'
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  onPreviewInSky: (useBestVantage: boolean) => void = () => {}
  onClose: () => void = () => {}

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private usePetalMode: boolean = true
  @State private petalStarted: boolean = false
  @State private petalReady: boolean = false
  @State private petalFailed: boolean = false
  @State private isSatelliteType: boolean = true
  @State private showCorridor: boolean = true
  @State private scrubSec: number = -610
  @State private scrubPlaying: boolean = false

  private controller: map.MapComponentController | undefined = undefined
  private polylineRefs: map.MapPolyline[] = []
  private polygonRefs: map.MapPolygon[] = []
  private circleRefs: map.MapCircle[] = []
  private markerRefs: map.Marker[] = []
  private timeoutId: number = -1
  private playTimerId: number = -1
  private alive: boolean = true

  private arcSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private arcCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.arcSettings)
  private arcW: number = 0
  private arcH: number = 0

  private offSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private offCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.offSettings)
  private offW: number = 0
  private offH: number = 0

  private mapOptions: mapCommon.MapOptions = {
    position: {
      target: { latitude: 40.2, longitude: 95.5 },
      zoom: 4.4,
      tilt: 46,
      bearing: 0
    },
    mapType: mapCommon.MapType.SATELLITE,
    sphereEnabled: true,
    compassControlsEnabled: false,
    zoomControlsEnabled: false,
    scaleControlsEnabled: false,
    myLocationControlsEnabled: false
  }

  private mapCallback: AsyncCallback<map.MapComponentController> = (err: BusinessError, ctrl: map.MapComponentController) => {
    if (!this.alive) return
    if (err || !ctrl) {
      this.onPetalError()
      return
    }
    this.controller = ctrl
    try {
      ctrl.on('mapLoad', () => { this.onPetalLoad() })
      ctrl.on('cameraMove', () => { this.redraw3dOverlay() })
      ctrl.on('cameraIdle', () => { this.redraw3dOverlay() })
    } catch (_e) {}
    this.onPetalLoad()
  }

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  aboutToAppear(): void {
    this.alive = true
    if (this.simulation) {
      this.scrubSec = Math.round(this.simulation.summary.peakPlasmaSec)
    }
    const netOk = this.onlineMapAllowed && this.hasNetwork()
    if (netOk) {
      this.usePetalMode = true
      this.startPetalMap()
    } else {
      this.usePetalMode = false
    }
  }

  aboutToDisappear(): void {
    this.alive = false
    this.stopScrubPlayback()
    this.clearTimeoutSafe()
    this.clearOverlays()
    this.controller = undefined
  }

  private hasNetwork(): boolean {
    try {
      return connection.hasDefaultNetSync()
    } catch (_e) {
      return true
    }
  }

  private clearTimeoutSafe(): void {
    if (this.timeoutId >= 0) {
      clearTimeout(this.timeoutId)
      this.timeoutId = -1
    }
  }

  private stopScrubPlayback(): void {
    this.scrubPlaying = false
    if (this.playTimerId >= 0) {
      clearInterval(this.playTimerId)
      this.playTimerId = -1
    }
  }

  private toggleScrubPlay(): void {
    if (this.scrubPlaying) {
      this.stopScrubPlayback()
      return
    }
    this.scrubPlaying = true
    if (this.scrubSec >= -20) this.scrubSec = -1050
    this.playTimerId = setInterval(() => {
      if (!this.alive || !this.scrubPlaying) {
        this.stopScrubPlayback()
        return
      }
      this.scrubSec += 12
      if (this.scrubSec > 0) this.scrubSec = -1050
      this.redrawActiveOverlay()
    }, 80)
  }

  private clearOverlays(): void {
    for (let i = 0; i < this.polylineRefs.length; i++) {
      try { this.polylineRefs[i].remove() } catch (_e) {}
    }
    for (let i = 0; i < this.polygonRefs.length; i++) {
      try { this.polygonRefs[i].remove() } catch (_e) {}
    }
    for (let i = 0; i < this.circleRefs.length; i++) {
      try { this.circleRefs[i].remove() } catch (_e) {}
    }
    for (let i = 0; i < this.markerRefs.length; i++) {
      try { this.markerRefs[i].remove() } catch (_e) {}
    }
    this.polylineRefs = []
    this.polygonRefs = []
    this.circleRefs = []
    this.markerRefs = []
  }

  private computeOverviewCamera(): mapCommon.CameraPosition {
    const sim = this.simulation
    if (!sim) {
      return { target: { latitude: 40.2, longitude: 95.5 }, zoom: 4.2, tilt: 45, bearing: 0 }
    }
    const midLat = (sim.landingSite.latDeg * 0.55 + sim.summary.peakPlasmaLatDeg * 0.45)
    const midLon = (sim.landingSite.lonDeg * 0.55 + sim.summary.peakPlasmaLonDeg * 0.45)
    return {
      target: { latitude: midLat, longitude: midLon },
      zoom: 4.3,
      tilt: 48,
      bearing: 0
    }
  }

  private startPetalMap(): void {
    this.clearTimeoutSafe()
    this.clearOverlays()
    this.petalReady = false
    this.petalFailed = false
    this.controller = undefined
    this.mapOptions.position = this.computeOverviewCamera()
    this.mapOptions.mapType = this.isSatelliteType ? mapCommon.MapType.SATELLITE : mapCommon.MapType.TERRAIN
    this.mapOptions.sphereEnabled = true
    this.petalStarted = true
    this.timeoutId = setTimeout(() => {
      if (!this.alive || this.petalReady) return
      this.onPetalError()
    }, PETAL_TIMEOUT_MS)
  }

  private onPetalError(): void {
    this.clearTimeoutSafe()
    this.clearOverlays()
    this.petalReady = false
    this.petalFailed = true
    this.petalStarted = false
    this.usePetalMode = false
    this.controller = undefined
    this.redrawOfflineMap()
  }

  private async onPetalLoad(): Promise<void> {
    if (!this.alive || !this.controller) return
    this.clearTimeoutSafe()
    this.petalReady = true
    this.petalFailed = false
    const ctrl = this.controller
    try {
      await ctrl.setSphereMapEnabled(true, {
        sunLightEnabled: true,
        cityLightEnabled: true,
        animateDuration: 450
      })
    } catch (_e1) {
      try { ctrl.setSphereEnabled(true, 450) } catch (_e2) {}
    }
    try {
      ctrl.setMapType(this.isSatelliteType ? mapCommon.MapType.SATELLITE : mapCommon.MapType.TERRAIN)
    } catch (_e) {}
    await this.renderPetalOverlays()
    this.redraw3dOverlay()
  }

  private async renderPetalOverlays(): Promise<void> {
    const ctrl = this.controller
    const sim = this.simulation
    if (!this.alive || !ctrl || !sim) return
    this.clearOverlays()

    // 1. Sub-spacecraft ground track polyline
    if (sim.trajectory.length >= 2) {
      const groundPts: mapCommon.LatLng[] = []
      for (let i = 0; i < sim.trajectory.length; i += 2) {
        groundPts.push({ latitude: sim.trajectory[i].lat, longitude: sim.trajectory[i].lon })
      }
      const last = sim.trajectory[sim.trajectory.length - 1]
      groundPts.push({ latitude: last.lat, longitude: last.lon })
      try {
        const line = await ctrl.addPolyline({
          points: groundPts,
          color: 0xAA62CEFF,
          width: 4,
          geodesic: true,
          zIndex: 5
        })
        this.polylineRefs.push(line)
      } catch (_e) {}
    }

    // 2. 650 km Ground Visibility Corridor polygon (warm translucent gold)
    if (this.showCorridor && Array.isArray(sim.visibilityCorridor) && sim.visibilityCorridor.length >= 3) {
      const polyPts: mapCommon.LatLng[] = []
      for (let i = 0; i < sim.visibilityCorridor.length; i++) {
        polyPts.push({ latitude: sim.visibilityCorridor[i][0], longitude: sim.visibilityCorridor[i][1] })
      }
      try {
        const poly = await ctrl.addPolygon({
          points: polyPts,
          fillColor: 0x33FFB830,
          strokeColor: 0xCCFFBF47,
          strokeWidth: 3,
          zIndex: 6
        })
        this.polygonRefs.push(poly)
      } catch (_e) {}
    }

    // 3. Landing site bullseye circle (30 km recovery radius) + marker
    try {
      const circle = await ctrl.addCircle({
        center: { latitude: sim.landingSite.latDeg, longitude: sim.landingSite.lonDeg },
        radius: 35000,
        fillColor: 0x383CE886,
        strokeColor: 0xEE3CE886,
        strokeWidth: 3,
        zIndex: 8
      })
      this.circleRefs.push(circle)
    } catch (_e) {}

    const landIcon = createDotMarkerPixelMap(60, 232, 134, 30)
    if (landIcon) {
      try {
        const m = await ctrl.addMarker({
          position: { latitude: sim.landingSite.latDeg, longitude: sim.landingSite.lonDeg },
          icon: landIcon,
          title: this.isZh() ? sim.landingSite.nameZh : sim.landingSite.nameEn,
          zIndex: 10
        })
        this.markerRefs.push(m)
      } catch (_e) {}
    }

    // 4. Observer marker (blue)
    const obsIcon = createDotMarkerPixelMap(90, 212, 255, 24)
    if (obsIcon) {
      try {
        const m = await ctrl.addMarker({
          position: { latitude: sim.observer.latDeg, longitude: sim.observer.lonDeg },
          icon: obsIcon,
          title: this.t('观测点', 'Observer'),
          zIndex: 9
        })
        this.markerRefs.push(m)
      } catch (_e) {}
    }
  }

  private project3d(proj: map.Projection, lat: number, lon: number, altMeters: number): mapCommon.MapPoint | undefined {
    try {
      if (altMeters > 10) {
        return proj.toScreenLocation({ latitude: lat, longitude: lon }, altMeters)
      }
      return proj.toScreenLocation({ latitude: lat, longitude: lon })
    } catch (_e) {
      try {
        return proj.toScreenLocation({ latitude: lat, longitude: lon })
      } catch (_e2) {
        return undefined
      }
    }
  }

  private sampleAtTime(tSec: number): ReentryTrajectoryPoint | undefined {
    const sim = this.simulation
    if (!sim || sim.trajectory.length === 0) return undefined
    let best = sim.trajectory[0]
    let bestDiff = Math.abs(best.t - tSec)
    for (let i = 1; i < sim.trajectory.length; i++) {
      const d = Math.abs(sim.trajectory[i].t - tSec)
      if (d < bestDiff) {
        bestDiff = d
        best = sim.trajectory[i]
      }
    }
    return best
  }

  private redrawActiveOverlay(): void {
    if (this.usePetalMode && this.petalReady) {
      this.redraw3dOverlay()
    } else {
      this.redrawOfflineMap()
    }
  }

  private redraw3dOverlay(): void {
    const ctrl = this.controller
    const sim = this.simulation
    if (!ctrl || !sim || this.arcW <= 10 || this.arcH <= 10) return
    const ctx = this.arcCtx
    const w = this.arcW
    const h = this.arcH
    ctx.clearRect(0, 0, w, h)

    let proj: map.Projection | undefined = undefined
    try { proj = ctrl.getProjection() } catch (_e) { return }
    if (!proj) return

    let camLat = sim.landingSite.latDeg
    let camLon = sim.landingSite.lonDeg
    let camZoom = 4.3
    try {
      const cp = ctrl.getCameraPosition()
      if (cp && cp.target) { camLat = cp.target.latitude; camLon = cp.target.longitude }
      if (cp && Number.isFinite(cp.zoom)) camZoom = cp.zoom
    } catch (_e) {}

    const dpr = vp2px(1) > 0 ? vp2px(1) : 1
    const toVpX = (px: number): number => px / dpr
    const toVpY = (py: number): number => py / dpr

    const deg2rad = Math.PI / 180
    const sinCamLat = Math.sin(camLat * deg2rad)
    const cosCamLat = Math.cos(camLat * deg2rad)
    const isFront = (lat: number, lon: number, altKm: number): boolean => {
      if (camZoom >= 6.0) return true
      const cosAng = sinCamLat * Math.sin(lat * deg2rad) +
        cosCamLat * Math.cos(lat * deg2rad) * Math.cos((lon - camLon) * deg2rad)
      return cosAng >= Math.max(0.16, 0.26 - altKm * 0.00018)
    }

    const effAltM = (altKm: number): number => (camZoom >= 7.5 ? Math.min(altKm, 22) : Math.min(altKm, 420)) * 1000
    const maxJump = w * 0.38

    // 1. 3D Elevated Diving Reentry Arc + vertical altitude ribs
    let prevX = 0, prevY = 0, hasPrev = false
    for (let i = 0; i < sim.trajectory.length; i++) {
      const pt = sim.trajectory[i]
      if (!isFront(pt.lat, pt.lon, pt.altKm)) { hasPrev = false; continue }
      const spAir = this.project3d(proj, pt.lat, pt.lon, effAltM(pt.altKm))
      const spGnd = this.project3d(proj, pt.lat, pt.lon, 0)
      if (!spAir) { hasPrev = false; continue }
      const x = toVpX(spAir.positionX)
      const y = toVpY(spAir.positionY)
      if (!Number.isFinite(x) || !Number.isFinite(y) || x < -100 || x > w + 100 || y < -100 || y > h + 100) {
        hasPrev = false
        continue
      }

      // Altitude curtain rib down to ground
      if (spGnd && i % 6 === 0 && pt.altKm > 4) {
        const gx = toVpX(spGnd.positionX), gy = toVpY(spGnd.positionY)
        if (Math.hypot(x - gx, y - gy) < h * 0.5) {
          ctx.beginPath()
          ctx.moveTo(gx, gy)
          ctx.lineTo(x, y)
          ctx.strokeStyle = pt.pl > 0.08 ? 'rgba(255, 168, 52, 0.30)' : 'rgba(98, 206, 255, 0.22)'
          ctx.lineWidth = 1.0
          ctx.stroke()
        }
      }

      if (hasPrev && Math.hypot(x - prevX, y - prevY) < maxJump) {
        if (pt.pl > 0.06) {
          // Outer incandescent orange glow
          ctx.beginPath()
          ctx.moveTo(prevX, prevY)
          ctx.lineTo(x, y)
          ctx.strokeStyle = `rgba(255, 118, 24, ${(0.28 + 0.52 * pt.pl).toFixed(2)})`
          ctx.lineWidth = 5.5 + 6.5 * pt.pl
          ctx.stroke()

          // Inner gold-white plasma core
          ctx.beginPath()
          ctx.moveTo(prevX, prevY)
          ctx.lineTo(x, y)
          ctx.strokeStyle = `rgba(255, ${Math.round(212 + 40 * pt.pl)}, ${Math.round(120 + 115 * pt.pl)}, 0.96)`
          ctx.lineWidth = 2.0 + 2.0 * pt.pl
          ctx.stroke()
        } else if (pt.ph === 'chute') {
          ctx.beginPath()
          ctx.moveTo(prevX, prevY)
          ctx.lineTo(x, y)
          ctx.strokeStyle = 'rgba(230, 244, 255, 0.88)'
          ctx.lineWidth = 2.2
          ctx.stroke()
        } else {
          ctx.beginPath()
          ctx.moveTo(prevX, prevY)
          ctx.lineTo(x, y)
          ctx.strokeStyle = 'rgba(98, 206, 255, 0.78)'
          ctx.lineWidth = 2.2
          ctx.stroke()
        }
      }
      prevX = x
      prevY = y
      hasPrev = true
    }

    // 2. Milestone callouts on 3D arc
    ctx.font = 'bold 10px sans-serif'
    ctx.textAlign = 'left'
    for (let i = 0; i < sim.events.length; i++) {
      const ev: ReentryFlightEventInfo = sim.events[i]
      if (ev.code !== 'ENTRY_INTERFACE' && ev.code !== 'PEAK_PLASMA' && ev.code !== 'MAIN_CHUTE' && ev.code !== 'TOUCHDOWN') continue
      if (!isFront(ev.latDeg, ev.lonDeg, ev.altKm)) continue
      const sp = this.project3d(proj, ev.latDeg, ev.lonDeg, effAltM(ev.altKm))
      if (!sp) continue
      const ex = toVpX(sp.positionX), ey = toVpY(sp.positionY)
      if (ex < 10 || ex > w - 10 || ey < 10 || ey > h - 10) continue
      ctx.beginPath()
      ctx.arc(ex, ey, ev.code === 'PEAK_PLASMA' ? 5 : 3.5, 0, Math.PI * 2)
      ctx.fillStyle = ev.code === 'PEAK_PLASMA' ? '#FFD452' : (ev.code === 'TOUCHDOWN' ? '#3CE886' : '#8BE2FF')
      ctx.fill()
      ctx.fillStyle = 'rgba(255, 250, 238, 0.94)'
      ctx.fillText(this.isZh() ? ev.labelZh : ev.labelEn, ex + 8, ey - 4)
    }

    // 3. Live Scrubbed Capsule Fireball Position
    const cur = this.sampleAtTime(this.scrubSec)
    if (cur && isFront(cur.lat, cur.lon, cur.altKm)) {
      const sp = this.project3d(proj, cur.lat, cur.lon, effAltM(cur.altKm))
      if (sp) {
        const cx = toVpX(sp.positionX), cy = toVpY(sp.positionY)
        const rad = cur.pl > 0.08 ? (14 + 14 * cur.pl) : 10
        const g = ctx.createRadialGradient(cx, cy, 1, cx, cy, rad)
        if (cur.pl > 0.08) {
          g.addColorStop(0, 'rgba(255, 255, 245, 1.0)')
          g.addColorStop(0.35, 'rgba(255, 198, 66, 0.92)')
          g.addColorStop(1, 'rgba(255, 92, 16, 0.0)')
        } else {
          g.addColorStop(0, 'rgba(240, 252, 255, 1.0)')
          g.addColorStop(0.5, 'rgba(90, 212, 255, 0.75)')
          g.addColorStop(1, 'rgba(90, 212, 255, 0.0)')
        }
        ctx.fillStyle = g
        ctx.beginPath()
        ctx.arc(cx, cy, rad, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  private redrawOfflineMap(): void {
    const sim = this.simulation
    if (!sim || this.offW <= 10 || this.offH <= 10) return
    const ctx = this.offCtx
    const w = this.offW
    const h = this.offH
    ctx.clearRect(0, 0, w, h)

    // Compute regional bounding box covering plasma corridor + landing site + observer
    let minLat = sim.landingSite.latDeg - 8
    let maxLat = sim.landingSite.latDeg + 8
    let minLon = sim.landingSite.lonDeg - 16
    let maxLon = sim.landingSite.lonDeg + 10
    for (let i = 0; i < sim.trajectory.length; i++) {
      const p = sim.trajectory[i]
      if (p.t < -1100) continue
      if (p.lat < minLat) minLat = p.lat
      if (p.lat > maxLat) maxLat = p.lat
      if (p.lon < minLon) minLon = p.lon
      if (p.lon > maxLon) maxLon = p.lon
    }
    minLat -= 4; maxLat += 4; minLon -= 5; maxLon += 5

    const xOfLon = (lon: number): number => ((lon - minLon) / Math.max(1, maxLon - minLon)) * w
    const yOfLat = (lat: number): number => (1 - (lat - minLat) / Math.max(1, maxLat - minLat)) * h

    // Deep space-ocean backdrop
    ctx.fillStyle = '#09111F'
    ctx.fillRect(0, 0, w, h)

    // Graticule grid
    ctx.strokeStyle = 'rgba(135, 168, 212, 0.14)'
    ctx.lineWidth = 0.8
    ctx.font = '9px sans-serif'
    ctx.fillStyle = 'rgba(165, 190, 224, 0.6)'
    for (let lat = Math.ceil(minLat / 5) * 5; lat <= maxLat; lat += 5) {
      const y = yOfLat(lat)
      ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke()
      ctx.fillText(`${lat}°${lat >= 0 ? 'N' : 'S'}`, 6, y - 3)
    }
    for (let lon = Math.ceil(minLon / 10) * 10; lon <= maxLon; lon += 10) {
      const x = xOfLon(lon)
      ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, h); ctx.stroke()
      ctx.fillText(`${lon}°E`, x + 3, h - 6)
    }

    // 650 km visibility corridor polygon
    if (this.showCorridor && sim.visibilityCorridor.length >= 3) {
      ctx.beginPath()
      ctx.moveTo(xOfLon(sim.visibilityCorridor[0][1]), yOfLat(sim.visibilityCorridor[0][0]))
      for (let i = 1; i < sim.visibilityCorridor.length; i++) {
        ctx.lineTo(xOfLon(sim.visibilityCorridor[i][1]), yOfLat(sim.visibilityCorridor[i][0]))
      }
      ctx.closePath()
      ctx.fillStyle = 'rgba(255, 184, 48, 0.16)'
      ctx.fill()
      ctx.strokeStyle = 'rgba(255, 191, 71, 0.55)'
      ctx.lineWidth = 1.2
      ctx.stroke()
    }

    // Reentry trajectory curve
    for (let i = 1; i < sim.trajectory.length; i++) {
      const p0 = sim.trajectory[i - 1], p1 = sim.trajectory[i]
      if (p1.t < -1250) continue
      const x0 = xOfLon(p0.lon), y0 = yOfLat(p0.lat)
      const x1 = xOfLon(p1.lon), y1 = yOfLat(p1.lat)
      if (Math.abs(x1 - x0) > w * 0.5) continue
      const pl = Math.max(p0.pl, p1.pl)
      ctx.beginPath()
      ctx.moveTo(x0, y0)
      ctx.lineTo(x1, y1)
      if (pl > 0.06) {
        ctx.strokeStyle = `rgba(255, ${Math.round(160 + 85 * pl)}, 42, 0.95)`
        ctx.lineWidth = 3.2 + 2.8 * pl
      } else {
        ctx.strokeStyle = 'rgba(98, 206, 255, 0.78)'
        ctx.lineWidth = 2.0
      }
      ctx.stroke()
    }

    // Landing site bullseye
    const lx = xOfLon(sim.landingSite.lonDeg), ly = yOfLat(sim.landingSite.latDeg)
    ctx.beginPath(); ctx.arc(lx, ly, 7, 0, Math.PI * 2)
    ctx.fillStyle = 'rgba(60, 232, 134, 0.32)'; ctx.fill()
    ctx.strokeStyle = '#3CE886'; ctx.lineWidth = 1.6; ctx.stroke()
    ctx.fillStyle = '#B8FFD6'; ctx.font = 'bold 11px sans-serif'
    ctx.fillText(this.isZh() ? sim.landingSite.nameZh : sim.landingSite.nameEn, lx + 10, ly + 4)

    // Current scrubbed capsule
    const cur = this.sampleAtTime(this.scrubSec)
    if (cur) {
      const cx = xOfLon(cur.lon), cy = yOfLat(cur.lat)
      const g = ctx.createRadialGradient(cx, cy, 1, cx, cy, 14)
      g.addColorStop(0, '#FFFFFF')
      g.addColorStop(0.4, '#FFC24A')
      g.addColorStop(1, 'rgba(255, 100, 20, 0)')
      ctx.fillStyle = g
      ctx.beginPath(); ctx.arc(cx, cy, 14, 0, Math.PI * 2); ctx.fill()
    }
  }

  private currentScrubTelemetry(): string {
    const cur = this.sampleAtTime(this.scrubSec)
    if (!cur) return ''
    return `${this.t('高度', 'Alt')} ${cur.altKm.toFixed(0)} km · ${cur.v.toFixed(1)} km/s`
  }

  private currentScrubPhase(): string {
    const cur = this.sampleAtTime(this.scrubSec)
    return cur ? formatReentryPhaseLabel(cur.ph, this.isZh()) : ''
  }

  private currentScrubInPlasma(): boolean {
    const cur = this.sampleAtTime(this.scrubSec)
    return cur !== undefined && cur.pl > 0.08
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // Base 3D Petal Globe or Offline Map
      if (this.usePetalMode && this.petalStarted) {
        Stack() {
          MapComponent({ mapOptions: this.mapOptions, mapCallback: this.mapCallback })
            .width('100%').height('100%')

          Canvas(this.arcCtx)
            .width('100%').height('100%')
            .hitTestBehavior(HitTestMode.None)
            .onAreaChange((_oldVal: Area, newVal: Area) => {
              this.arcW = Number(newVal.width)
              this.arcH = Number(newVal.height)
              this.redraw3dOverlay()
            })
            .onReady(() => { this.redraw3dOverlay() })
        }.width('100%').height('100%')
      } else {
        Canvas(this.offCtx)
          .width('100%').height('100%')
          .onAreaChange((_oldVal: Area, newVal: Area) => {
            this.offW = Number(newVal.width)
            this.offH = Number(newVal.height)
            this.redrawOfflineMap()
          })
          .onReady(() => { this.redrawOfflineMap() })
      }

      // Top overlay bar
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.simulation ? (this.isZh() ? this.simulation.titleZh : this.simulation.titleEn) : this.t('返回舱弹道地图', 'Reentry Trajectory'))
            .fontSize(15).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.simulation) {
            Text(
              `${this.isZh() ? this.simulation.landingSite.nameZh : this.simulation.landingSite.nameEn} · ` +
              `${this.t('倾角', 'Inc')} ${this.simulation.inclinationDeg.toFixed(1)}° · ` +
              `${this.t('可见走廊半径', 'Corridor')} 650 km`
            )
              .fontSize(11).fontColor('rgba(218, 232, 250, 0.85)')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)

        if (this.usePetalMode) {
          Text(this.isSatelliteType ? this.t('地形图', 'Terrain') : this.t('卫星地球', 'Satellite'))
            .fontSize(11).fontColor('#FFFFFF')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor('rgba(15, 23, 38, 0.78)').borderRadius(UI_RADIUS_PILL)
            .onClick(() => {
              this.isSatelliteType = !this.isSatelliteType
              try {
                this.controller?.setMapType(this.isSatelliteType ? mapCommon.MapType.SATELLITE : mapCommon.MapType.TERRAIN)
              } catch (_e) {}
            })
        }

        Text('✕')
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
          .width(34).height(34).textAlign(TextAlign.Center)
          .backgroundColor('rgba(15, 23, 38, 0.82)').borderRadius(17)
          .onClick(() => { this.onClose() })
      }
        .width('100%')
        .padding({ left: 16, right: 16, top: 44, bottom: 10 })
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: [['rgba(6, 10, 18, 0.88)', 0.0], ['rgba(6, 10, 18, 0.0)', 1.0]]
        })

      // Bottom interactive reentry trajectory scrubber & Sky Replay CTA
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text(formatReentryTMinus(this.scrubSec))
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFBF47')
          Text(this.currentScrubPhase())
            .fontSize(11).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(this.currentScrubInPlasma() ? 'rgba(255, 148, 36, 0.35)' : 'rgba(90, 212, 255, 0.25)')
            .borderRadius(UI_RADIUS_PILL)
          Blank().layoutWeight(1)
          Text(this.currentScrubTelemetry())
            .fontSize(11).fontColor('rgba(225, 236, 252, 0.9)')
        }.width('100%')

        Row({ space: 8 }) {
          Text(this.scrubPlaying ? '⏸' : '▶')
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor('#0C1320')
            .width(32).height(32).textAlign(TextAlign.Center)
            .backgroundColor('#FFBF47').borderRadius(16)
            .onClick(() => { this.toggleScrubPlay() })

          Slider({ value: this.scrubSec, min: -1200, max: 0, step: 5 })
            .layoutWeight(1)
            .selectedColor('#FFB830')
            .trackColor('rgba(255,255,255,0.2)')
            .onChange((val: number) => {
              this.scrubSec = Math.round(val)
              this.redrawActiveOverlay()
            })

          Text(this.t('星图火流星复刻 ▶', 'Replay in Sky ▶'))
            .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#0C1320')
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor('#6AD5FF').borderRadius(UI_RADIUS_PILL)
            .onClick(() => {
              const needVantage = this.simulation !== undefined && !this.simulation.summary.plasmaVisibleFromObserver
              this.onClose()
              this.onPreviewInSky(needVantage)
            })
        }.width('100%').alignItems(VerticalAlign.Center)
      }
        .width('94%').constraintSize({ maxWidth: 560 })
        .padding({ left: 14, right: 14, top: 10, bottom: 12 })
        .backgroundColor('rgba(9, 15, 26, 0.88)')
        .border({ width: 0.8, color: 'rgba(255, 191, 71, 0.3)' })
        .borderRadius(UI_RADIUS_CARD)
        .position({ x: '3%', y: '100%' })
        .translate({ y: -118 })
    }
      .width('100%').height('100%').backgroundColor('#060A12')
  }
}
