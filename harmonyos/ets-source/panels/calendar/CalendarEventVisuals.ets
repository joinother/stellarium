import { Theme } from '@kit.ArkUI'
import { connection } from '@kit.NetworkKit'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyCalendarEvent, CalendarEclipseMapData, EclipseLocalProbeResult } from '../../state/AstronomyCalendarEvent'
import { calendarMoonElongationDeg, calendarPlanetName, calendarText } from '../../state/AstronomyCalendarText'
import { UI_RADIUS_CARD, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { CalendarEclipsePetalModal } from './CalendarEclipsePetalModal'

// 日食 / 月食全球可见区域地图卡片（基于真实贝塞尔食带网格与月下点球面几何绘制：
// 内嵌卡采用纯自然地貌 earth_cmap.png 离线秒开预览，点击全屏后在线态优先挂载华为花瓣地图支持缩放至城市查看，
// 离线/未授权/异常时无缝回退至双指缩放全球平图）。
@Component
export struct CalendarEclipseMapCard {
  @Prop event: AstronomyCalendarEvent | undefined = undefined
  @Prop mapData: CalendarEclipseMapData | undefined = undefined
  @Prop language: string = 'zh'
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  onQueryEclipseAtLocation?: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => Promise<EclipseLocalProbeResult | undefined>
  onDescribePlace?: (lat: number, lon: number) => string
  onSimulateEclipseAtLocation?: (lat: number, lon: number, label: string, jd: number, target: string, isSolar: boolean) => void
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private zoomOpen: boolean = false

  private inlineSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private inlineCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.inlineSettings)

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.inlineCtx.width > 2) {
      this.drawOverlay(this.inlineCtx)
    }
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private drawOverlay(ctx: CanvasRenderingContext2D): void {
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    ctx.clearRect(0, 0, w, h)
    const data = this.mapData
    if (data === undefined) return

    // 柔和的海洋与经纬格网润色层，使底图呈干净的制图质感
    ctx.fillStyle = this.c.isNight ? 'rgba(22, 8, 8, 0.34)' : 'rgba(130, 152, 182, 0.24)'
    ctx.fillRect(0, 0, w, h)

    if (data.kind === 'lunar' && Array.isArray(data.subLunarPoints) && data.subLunarPoints.length > 0) {
      this.drawLunarVisibility(ctx, w, h, data.subLunarPoints)
    } else if (data.kind === 'solar') {
      this.drawSolarVisibility(ctx, w, h, data)
    }

    // 经纬参考细线
    ctx.strokeStyle = this.c.isNight ? 'rgba(255,140,120,0.10)' : 'rgba(255,255,255,0.14)'
    ctx.lineWidth = 0.6
    ctx.beginPath()
    ctx.moveTo(0, h * 0.5)
    ctx.lineTo(w, h * 0.5)
    ctx.moveTo(w * 0.5, 0)
    ctx.lineTo(w * 0.5, h)
    ctx.stroke()

    // 当前观测位置蓝点（带白色外圈）
    if (Number.isFinite(this.observerLat) && Number.isFinite(this.observerLon)) {
      const px = ((this.observerLon + 180) / 360) * w
      const py = ((90 - this.observerLat) / 180) * h
      ctx.beginPath()
      ctx.arc(px, py, Math.max(4.8, w * 0.015), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 255, 255, 0.92)'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(px, py, Math.max(3.4, w * 0.011), 0, Math.PI * 2)
      ctx.fillStyle = this.c.isNight ? '#FF6B4A' : '#2979FF'
      ctx.fill()
    }
  }

  private drawLunarVisibility(ctx: CanvasRenderingContext2D, w: number, h: number, subPts: number[][]): void {
    const cols = 144
    const rows = 72
    const deg2rad = Math.PI / 180
    const n = subPts.length
    const sinSLat: number[] = []
    const cosSLat: number[] = []
    const sLonRad: number[] = []
    for (let i = 0; i < n; i++) {
      const pt = subPts[i]
      const latR = (pt[0] ?? 0) * deg2rad
      sinSLat.push(Math.sin(latR))
      cosSLat.push(Math.cos(latR))
      sLonRad.push((pt[1] ?? 0) * deg2rad)
    }
    const uStart = n >= 5 ? 1 : 0
    const uEnd = n >= 5 ? 3 : (n - 1)
    const midIdx = Math.floor(n / 2)

    for (let r = 0; r < rows; r++) {
      const y0 = Math.floor((r * h) / rows)
      const y1 = Math.floor(((r + 1) * h) / rows)
      const cellH = Math.max(1, y1 - y0)
      const latR = (90 - ((r + 0.5) / rows) * 180) * deg2rad
      const sinLat = Math.sin(latR)
      const cosLat = Math.cos(latR)
      for (let c = 0; c < cols; c++) {
        const lonR = (-180 + ((c + 0.5) / cols) * 360) * deg2rad
        let visCount = 0
        let mainVisCount = 0
        let midVis = false
        for (let k = 0; k < n; k++) {
          const sinAlt = sinLat * sinSLat[k] + cosLat * cosSLat[k] * Math.cos(lonR - sLonRad[k])
          if (sinAlt >= -0.008) {
            visCount++
            if (k >= uStart && k <= uEnd) mainVisCount++
            if (k === midIdx) midVis = true
          }
        }
        const mainTotal = uEnd - uStart + 1
        if (mainVisCount === mainTotal) {
          ctx.fillStyle = this.c.isNight ? 'rgba(220, 62, 42, 0.72)' : 'rgba(205, 86, 54, 0.70)'
        } else if (midVis || mainVisCount > 0) {
          ctx.fillStyle = this.c.isNight ? 'rgba(200, 74, 52, 0.44)' : 'rgba(218, 122, 88, 0.44)'
        } else if (visCount > 0) {
          ctx.fillStyle = this.c.isNight ? 'rgba(180, 82, 60, 0.24)' : 'rgba(224, 152, 124, 0.26)'
        } else {
          ctx.fillStyle = this.c.isNight ? 'rgba(20, 10, 12, 0.36)' : 'rgba(78, 104, 140, 0.34)'
        }
        const x0 = Math.floor((c * w) / cols)
        const x1 = Math.floor(((c + 1) * w) / cols)
        ctx.fillRect(x0, y0, Math.max(1, x1 - x0), cellH)
      }
    }
  }

  private drawSolarVisibility(ctx: CanvasRenderingContext2D, w: number, h: number, data: CalendarEclipseMapData): void {
    const cols = data.cols ?? 72
    const rows = data.rows ?? 36
    const grid = data.grid ?? ''
    if (grid.length === cols * rows) {
      for (let r = 0; r < rows; r++) {
        const y0 = Math.floor((r * h) / rows)
        const y1 = Math.floor(((r + 1) * h) / rows)
        const cellH = Math.max(1, y1 - y0)
        for (let c = 0; c < cols; c++) {
          const chCode = grid.charAt(r * cols + c)
          if (chCode === '0') continue
          if (chCode === '3') {
            ctx.fillStyle = this.c.isNight ? 'rgba(220, 72, 52, 0.68)' : 'rgba(30, 38, 52, 0.66)'
          } else if (chCode === '2') {
            ctx.fillStyle = this.c.isNight ? 'rgba(180, 60, 44, 0.48)' : 'rgba(54, 66, 86, 0.50)'
          } else {
            ctx.fillStyle = this.c.isNight ? 'rgba(150, 52, 38, 0.32)' : 'rgba(72, 86, 108, 0.36)'
          }
          const x0 = Math.floor((c * w) / cols)
          const x1 = Math.floor(((c + 1) * w) / cols)
          ctx.fillRect(x0, y0, Math.max(1, x1 - x0), cellH)
        }
      }
    }

    // 中心食带（全食带 / 环食带）平滑曲线，跨 180° 日界线自动断开
    const path = data.centralPath ?? []
    if (path.length >= 2) {
      const drawPath = (strokeColor: string, widthPx: number): void => {
        ctx.strokeStyle = strokeColor
        ctx.lineWidth = widthPx
        ctx.lineCap = 'round'
        ctx.lineJoin = 'round'
        ctx.beginPath()
        let started = false
        let prevLon = 0
        for (let i = 0; i < path.length; i++) {
          const pt = path[i]
          const lat = pt[0] ?? 0
          const lon = pt[1] ?? 0
          const x = ((lon + 180) / 360) * w
          const y = ((90 - lat) / 180) * h
          if (!started || Math.abs(lon - prevLon) > 90) {
            ctx.moveTo(x, y)
            started = true
          } else {
            ctx.lineTo(x, y)
          }
          prevLon = lon
        }
        ctx.stroke()
      }
      drawPath(this.c.isNight ? 'rgba(255, 160, 130, 0.55)' : 'rgba(255, 255, 255, 0.42)', Math.max(4.0, w * 0.012))
      drawPath(this.c.isNight ? '#FF7043' : '#FF5722', Math.max(2.2, w * 0.007))
    }

    // 最佳食甚中心点金色圆标
    if (typeof data.greatestLat === 'number' && typeof data.greatestLon === 'number' &&
      Number.isFinite(data.greatestLat) && Number.isFinite(data.greatestLon)) {
      const gx = ((data.greatestLon + 180) / 360) * w
      const gy = ((90 - data.greatestLat) / 180) * h
      ctx.beginPath()
      ctx.arc(gx, gy, Math.max(4.4, w * 0.013), 0, Math.PI * 2)
      ctx.fillStyle = 'rgba(255, 213, 79, 0.38)'
      ctx.fill()
      ctx.beginPath()
      ctx.arc(gx, gy, Math.max(2.6, w * 0.008), 0, Math.PI * 2)
      ctx.fillStyle = '#FFD54F'
      ctx.fill()
    }
  }

  private canOpenPetalMap(): boolean {
    if (!this.onlineMapAllowed) return false
    try {
      return connection.hasDefaultNetSync()
    } catch (_err) {
      return true
    }
  }

  @Builder
  mapCanvasLayer() {
    Stack({ alignContent: Alignment.Center }) {
      Image($rawfile('stellarium/textures/earth_cmap.png'))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Fill)
        .saturate(this.c.isNight ? 0.15 : 0.35)
        .brightness(this.c.isNight ? 0.45 : 1.18)
        .contrast(0.88)
        .accessibilityLevel('no')
      Canvas(this.inlineCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.drawOverlay(this.inlineCtx)
        })
    }
      .width('100%')
      .aspectRatio(2.0)
      .clip(true)
  }

  @Builder
  zoomModalBuilder() {
    CalendarEclipsePetalModal({
      event: this.event,
      mapData: this.mapData,
      language: this.language,
      observerLat: this.observerLat,
      observerLon: this.observerLon,
      earthMapUri: this.earthMapUri,
      onlineMapAllowed: this.onlineMapAllowed,
      onQueryEclipseAtLocation: this.onQueryEclipseAtLocation,
      onDescribePlace: this.onDescribePlace,
      onSimulateEclipseAtLocation: (lat: number, lon: number, label: string, jd: number, target: string, isSolar: boolean) => {
        this.zoomOpen = false
        if (this.onSimulateEclipseAtLocation !== undefined) {
          this.onSimulateEclipseAtLocation(lat, lon, label, jd, target, isSolar)
        }
      },
      onClose: () => { this.zoomOpen = false }
    })
  }

  build() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        this.mapCanvasLayer()
        Text(this.canOpenPetalMap()
          ? this.t('选点模拟食况 ↗', 'Explore & Simulate ↗')
          : this.t('点击选点模拟', 'Tap to explore'))
          .fontSize(10)
          .fontColor('#EEF3FC')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor('rgba(10, 14, 24, 0.72)')
          .borderRadius(UI_RADIUS_PILL)
          .margin({ right: 8, bottom: 8 })
          .hitTestBehavior(HitTestMode.None)
      }
        .width('100%')
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.8, color: this.c.border })
        .clip(true)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.zoomOpen = true })
        .bindContentCover(this.zoomOpen, this.zoomModalBuilder(), {
          modalTransition: ModalTransition.DEFAULT,
          onDisappear: () => { this.zoomOpen = false }
        })

      Row({ space: 12 }) {
        if (this.mapData?.kind === 'lunar') {
          Row({ space: 5 }) {
            Row().width(10).height(10).borderRadius(2).backgroundColor(this.c.isNight ? '#DC3E2A' : '#CD5636')
            Text(this.t('全程可见', 'Full eclipse')).fontSize(11).fontColor(this.c.sub)
          }
          Row({ space: 5 }) {
            Row().width(10).height(10).borderRadius(2).backgroundColor(this.c.isNight ? '#C84A34' : '#DA7A58')
            Text(this.t('月出/月落带食', 'Rise/set')).fontSize(11).fontColor(this.c.sub)
          }
        } else {
          Row({ space: 5 }) {
            Row().width(12).height(3).borderRadius(2).backgroundColor(this.c.isNight ? '#FF7043' : '#18202E')
            Text(this.t('中心食带', 'Central path')).fontSize(11).fontColor(this.c.sub)
          }
          Row({ space: 5 }) {
            Row().width(10).height(10).borderRadius(2).backgroundColor(this.c.isNight ? '#963426' : '#48566C')
            Text(this.t('日偏食区', 'Partial')).fontSize(11).fontColor(this.c.sub)
          }
        }
        Row({ space: 5 }) {
          Row().width(9).height(9).borderRadius(5).backgroundColor(this.c.isNight ? '#FF6B4A' : '#2979FF')
            .border({ width: 1.5, color: '#FFFFFF' })
          Text(this.t('当前位置', 'You')).fontSize(11).fontColor(this.c.sub)
        }
      }
        .width('100%')
        .padding({ left: 2, right: 2 })
    }
      .width('100%')
  }
}

// 行星大距（水星 / 金星东大距 & 西大距）黄道北极俯视轨道几何图：
// 采用星象仪专属深海蓝天文台目镜坐标风格，展示太阳、地球、内行星轨道及相切距角。
@Component
export struct CalendarElongationOrbitCard {
  @Prop planetName: string = 'Mercury'
  @Prop elongationDirection: string = 'east'
  @Prop separationDegrees: number = 22
  @Prop orbitRatio: number = 0.387
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS

  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.ctx.width > 2) {
      this.drawOrbit()
    }
  }

  private drawOrbit(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    ctx.clearRect(0, 0, w, h)

    // 星象仪专属天文台深空蓝底板（夜间模式自适应暗红）
    const bg = ctx.createRadialGradient(w * 0.5, h * 0.5, 4, w * 0.5, h * 0.5, w * 0.70)
    if (this.c.isNight) {
      bg.addColorStop(0, '#2B0A08')
      bg.addColorStop(1, '#100303')
    } else {
      bg.addColorStop(0, '#102442')
      bg.addColorStop(0.56, '#091529')
      bg.addColorStop(1, '#050B16')
    }
    ctx.fillStyle = bg
    ctx.fillRect(0, 0, w, h)

    const cx = w * 0.50
    const cy = h * 0.52

    // 精密光学十字坐标与刻度微线
    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 140, 120, 0.09)' : 'rgba(136, 186, 255, 0.10)'
    ctx.lineWidth = 0.7
    ctx.beginPath()
    ctx.moveTo(w * 0.06, cy)
    ctx.lineTo(w * 0.94, cy)
    ctx.moveTo(cx, h * 0.08)
    ctx.lineTo(cx, h * 0.92)
    ctx.stroke()

    const rxEarth = w * 0.38
    const ryEarth = h * 0.30
    const ratio = Math.max(0.32, Math.min(0.76, this.orbitRatio))
    const rxInner = rxEarth * ratio
    const ryInner = ryEarth * ratio

    // 轨道椭圆（外圈地球、内圈水星/金星）
    ctx.strokeStyle = this.c.isNight ? 'rgba(255,160,140,0.28)' : 'rgba(136, 188, 255, 0.34)'
    ctx.lineWidth = 1.15
    ctx.beginPath()
    ctx.ellipse(cx, cy, rxEarth, ryEarth, 0, 0, Math.PI * 2)
    ctx.stroke()

    ctx.strokeStyle = this.c.isNight ? 'rgba(255,190,160,0.46)' : 'rgba(176, 214, 255, 0.50)'
    ctx.beginPath()
    ctx.ellipse(cx, cy, rxInner, ryInner, 0, 0, Math.PI * 2)
    ctx.stroke()

    // 地球置于左下方视角，内行星位于对应东/西大距切点
    const earthAngle = Math.PI * 0.78
    const ex = cx + rxEarth * Math.cos(earthAngle)
    const ey = cy + ryEarth * Math.sin(earthAngle)
    const tangentOffset = Math.acos(ratio)
    const planetAngle = this.elongationDirection === 'west'
      ? (earthAngle - tangentOffset)
      : (earthAngle + tangentOffset)
    const px = cx + rxInner * Math.cos(planetAngle)
    const py = cy + ryInner * Math.sin(planetAngle)

    // 距角扇形微光
    ctx.fillStyle = this.c.isNight ? 'rgba(255, 160, 120, 0.10)' : 'rgba(124, 214, 255, 0.11)'
    ctx.beginPath()
    ctx.moveTo(ex, ey)
    ctx.lineTo(px, py)
    ctx.lineTo(cx, cy)
    ctx.closePath()
    ctx.fill()

    // 地球夜侧柔和影锥
    const dxSun = ex - cx
    const dySun = ey - cy
    const dNorm = Math.max(1, Math.hypot(dxSun, dySun))
    const ux = dxSun / dNorm
    const uy = dySun / dNorm
    const nx = -uy
    const ny = ux
    const earthR = Math.max(9, Math.min(14, h * 0.084))
    const shadowGrad = ctx.createLinearGradient(ex, ey, ex + ux * w * 0.20, ey + uy * w * 0.20)
    shadowGrad.addColorStop(0, 'rgba(3, 6, 14, 0.74)')
    shadowGrad.addColorStop(1, 'rgba(3, 6, 14, 0.0)')
    ctx.fillStyle = shadowGrad
    ctx.beginPath()
    ctx.moveTo(ex + nx * earthR * 0.90, ey + ny * earthR * 0.90)
    ctx.lineTo(ex + ux * w * 0.22 + nx * earthR * 1.35, ey + uy * w * 0.22 + ny * earthR * 1.35)
    ctx.lineTo(ex + ux * w * 0.22 - nx * earthR * 1.35, ey + uy * w * 0.22 - ny * earthR * 1.35)
    ctx.lineTo(ex - nx * earthR * 0.90, ey - ny * earthR * 0.90)
    ctx.closePath()
    ctx.fill()

    // 地球→行星 与 地球→太阳 距角参考虚线
    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 196, 172, 0.44)' : 'rgba(164, 220, 255, 0.56)'
    ctx.lineWidth = 1.0
    ctx.setLineDash([4, 4])
    ctx.beginPath()
    ctx.moveTo(ex, ey)
    ctx.lineTo(px, py)
    ctx.moveTo(ex, ey)
    ctx.lineTo(cx, cy)
    ctx.stroke()
    ctx.setLineDash([])

    // 中心太阳
    const sunR = Math.max(13, Math.min(19, h * 0.112))
    const sunGlow = ctx.createRadialGradient(cx, cy, sunR * 0.2, cx, cy, sunR * 2.5)
    sunGlow.addColorStop(0, this.c.isNight ? '#FFE0C2' : '#FFFDF2')
    sunGlow.addColorStop(0.38, this.c.isNight ? '#FF7A45' : '#FFD36E')
    sunGlow.addColorStop(0.70, this.c.isNight ? 'rgba(220,68,36,0.28)' : 'rgba(255,172,64,0.26)')
    sunGlow.addColorStop(1, 'rgba(255,140,40,0.0)')
    ctx.fillStyle = sunGlow
    ctx.beginPath()
    ctx.arc(cx, cy, sunR * 2.5, 0, Math.PI * 2)
    ctx.fill()
    ctx.fillStyle = this.c.isNight ? '#FFD8BA' : '#FFF8DC'
    ctx.beginPath()
    ctx.arc(cx, cy, sunR * 0.85, 0, Math.PI * 2)
    ctx.fill()

    // 地球
    const earthGrad = ctx.createRadialGradient(
      ex - ux * earthR * 0.45, ey - uy * earthR * 0.45, earthR * 0.15, ex, ey, earthR * 1.1)
    earthGrad.addColorStop(0, this.c.isNight ? '#D4806E' : '#8AC4FF')
    earthGrad.addColorStop(0.55, this.c.isNight ? '#6E261E' : '#2C5C9A')
    earthGrad.addColorStop(1, '#091224')
    ctx.fillStyle = earthGrad
    ctx.beginPath()
    ctx.arc(ex, ey, earthR, 0, Math.PI * 2)
    ctx.fill()

    // 内行星（水星银灰 / 金星暖金）
    const pR = Math.max(6, Math.min(9, h * 0.052))
    const dpNorm = Math.max(1, Math.hypot(px - cx, py - cy))
    const pux = (px - cx) / dpNorm
    const puy = (py - cy) / dpNorm
    const pGrad = ctx.createRadialGradient(
      px - pux * pR * 0.45, py - puy * pR * 0.45, pR * 0.1, px, py, pR * 1.15)
    if (this.planetName === 'Venus') {
      pGrad.addColorStop(0, this.c.isNight ? '#FFD2B5' : '#FFF0C4')
      pGrad.addColorStop(0.6, this.c.isNight ? '#964632' : '#C9A462')
      pGrad.addColorStop(1, '#26181A')
    } else {
      pGrad.addColorStop(0, this.c.isNight ? '#E8B8AC' : '#E2E8F2')
      pGrad.addColorStop(0.6, this.c.isNight ? '#763A32' : '#8590A4')
      pGrad.addColorStop(1, '#161B28')
    }
    ctx.fillStyle = pGrad
    ctx.beginPath()
    ctx.arc(px, py, pR, 0, Math.PI * 2)
    ctx.fill()

    // 右上角距角读数
    const degLabel = `${Math.round(this.separationDegrees)}°`
    ctx.font = 'bold 12px sans-serif'
    ctx.fillStyle = this.c.isNight ? 'rgba(255,210,190,0.88)' : 'rgba(186,226,255,0.92)'
    ctx.fillText(degLabel, w - 42, 22)
  }

  build() {
    Column({ space: 6 }) {
      Canvas(this.ctx)
        .width('100%')
        .aspectRatio(1.72)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.8, color: this.c.border })
        .clip(true)
        .onReady(() => { this.drawOrbit() })

      Text(calendarText(
        this.language,
        this.elongationDirection === 'west' ? '黄道北极俯视 · 西大距轨道几何' : '黄道北极俯视 · 东大距轨道几何',
        this.elongationDirection === 'west' ? 'North ecliptic view · Greatest western elongation' : 'North ecliptic view · Greatest eastern elongation'
      ))
        .fontSize(11)
        .fontColor(this.c.sub)
        .width('100%')
    }
      .width('100%')
  }
}

// 外行星冲日（火星 / 木星 / 土星 / 天王星 / 海王星）黄道北极俯视轨道几何图：
// 展示太阳、地球与外行星 180° 冲日直线排列及最近地心距构型。
@Component
export struct CalendarOppositionOrbitCard {
  @Prop planetName: string = 'Jupiter'
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS

  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.ctx.width > 2) {
      this.drawOrbit()
    }
  }

  private drawOrbit(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    ctx.clearRect(0, 0, w, h)

    // 星象仪专属天文台深空蓝底板
    const bg = ctx.createRadialGradient(w * 0.56, h * 0.50, 4, w * 0.50, h * 0.50, w * 0.72)
    if (this.c.isNight) {
      bg.addColorStop(0, '#2B0A08')
      bg.addColorStop(1, '#100303')
    } else {
      bg.addColorStop(0, '#102442')
      bg.addColorStop(0.56, '#091529')
      bg.addColorStop(1, '#050B16')
    }
    ctx.fillStyle = bg
    ctx.fillRect(0, 0, w, h)

    const cx = w * 0.56
    const cy = h * 0.52

    // 精密坐标微线
    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 140, 120, 0.09)' : 'rgba(136, 186, 255, 0.10)'
    ctx.lineWidth = 0.7
    ctx.beginPath()
    ctx.moveTo(w * 0.06, cy)
    ctx.lineTo(w * 0.94, cy)
    ctx.moveTo(cx, h * 0.08)
    ctx.lineTo(cx, h * 0.92)
    ctx.stroke()

    const rxOuter = w * 0.38
    const ryOuter = h * 0.30
    const innerScale = this.planetName === 'Mars' ? 0.62 : (this.planetName === 'Jupiter' ? 0.46 : 0.38)
    const rxEarth = rxOuter * innerScale
    const ryEarth = ryOuter * innerScale

    // 外行星与地球轨道椭圆
    ctx.strokeStyle = this.c.isNight ? 'rgba(255,160,140,0.34)' : 'rgba(136, 188, 255, 0.36)'
    ctx.lineWidth = 1.15
    ctx.beginPath()
    ctx.ellipse(cx, cy, rxOuter, ryOuter, 0, 0, Math.PI * 2)
    ctx.stroke()

    ctx.strokeStyle = this.c.isNight ? 'rgba(255,190,160,0.44)' : 'rgba(176, 214, 255, 0.48)'
    ctx.beginPath()
    ctx.ellipse(cx, cy, rxEarth, ryEarth, 0, 0, Math.PI * 2)
    ctx.stroke()

    // 太阳 → 地球 → 外行星 180° 冲日连线（向左下方延伸，视角立体平衡）
    const alignAngle = Math.PI * 0.87
    const ex = cx + rxEarth * Math.cos(alignAngle)
    const ey = cy + ryEarth * Math.sin(alignAngle)
    const px = cx + rxOuter * Math.cos(alignAngle)
    const py = cy + ryOuter * Math.sin(alignAngle)

    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 196, 172, 0.56)' : 'rgba(154, 222, 255, 0.64)'
    ctx.lineWidth = 1.15
    ctx.setLineDash([4, 4])
    ctx.beginPath()
    ctx.moveTo(cx, cy)
    ctx.lineTo(px, py)
    ctx.stroke()
    ctx.setLineDash([])

    // 太阳
    const sunR = Math.max(13, Math.min(18, h * 0.11))
    const sunGlow = ctx.createRadialGradient(cx, cy, sunR * 0.2, cx, cy, sunR * 2.5)
    sunGlow.addColorStop(0, this.c.isNight ? '#FFE0C2' : '#FFFDF2')
    sunGlow.addColorStop(0.38, this.c.isNight ? '#FF7A45' : '#FFD36E')
    sunGlow.addColorStop(0.72, this.c.isNight ? 'rgba(220,68,36,0.26)' : 'rgba(255,172,64,0.24)')
    sunGlow.addColorStop(1, 'rgba(255,140,40,0.0)')
    ctx.fillStyle = sunGlow
    ctx.beginPath()
    ctx.arc(cx, cy, sunR * 2.5, 0, Math.PI * 2)
    ctx.fill()
    ctx.fillStyle = this.c.isNight ? '#FFD8BA' : '#FFF8DC'
    ctx.beginPath()
    ctx.arc(cx, cy, sunR * 0.84, 0, Math.PI * 2)
    ctx.fill()

    // 地球（朝太阳侧亮蓝）
    const dNorm = Math.max(1, Math.hypot(ex - cx, ey - cy))
    const ux = (ex - cx) / dNorm
    const uy = (ey - cy) / dNorm
    const earthR = Math.max(6.5, Math.min(9.5, h * 0.056))
    const earthGrad = ctx.createRadialGradient(
      ex - ux * earthR * 0.45, ey - uy * earthR * 0.45, earthR * 0.12, ex, ey, earthR * 1.12)
    earthGrad.addColorStop(0, this.c.isNight ? '#D4806E' : '#8AC4FF')
    earthGrad.addColorStop(0.58, this.c.isNight ? '#6E261E' : '#2C5C9A')
    earthGrad.addColorStop(1, '#091224')
    ctx.fillStyle = earthGrad
    ctx.beginPath()
    ctx.arc(ex, ey, earthR, 0, Math.PI * 2)
    ctx.fill()

    // 外行星（按真实光谱色绘制，土星叠加细光环）
    const isGasGiant = this.planetName === 'Jupiter' || this.planetName === 'Saturn'
    const pR = Math.max(isGasGiant ? 9.5 : 7.5, Math.min(isGasGiant ? 13.5 : 10.5, h * (isGasGiant ? 0.078 : 0.062)))
    let hi = '#F0CAA0'
    let mid = '#B57B48'
    if (this.planetName === 'Mars') {
      hi = '#FF9A70'
      mid = '#C84B28'
    } else if (this.planetName === 'Saturn') {
      hi = '#F9E6B8'
      mid = '#C4A468'
    } else if (this.planetName === 'Uranus') {
      hi = '#A4F5FF'
      mid = '#48A8BD'
    } else if (this.planetName === 'Neptune') {
      hi = '#8AC0FF'
      mid = '#2D5EC4'
    }
    if (this.c.isNight) {
      hi = '#F0AE9E'
      mid = '#7A2E26'
    }
    if (this.planetName === 'Saturn') {
      ctx.strokeStyle = this.c.isNight ? 'rgba(240, 174, 158, 0.56)' : 'rgba(242, 220, 168, 0.72)'
      ctx.lineWidth = 2.0
      ctx.beginPath()
      ctx.ellipse(px, py, pR * 1.95, pR * 0.58, -0.32, 0, Math.PI * 2)
      ctx.stroke()
    }
    const pGrad = ctx.createRadialGradient(
      px - ux * pR * 0.42, py - uy * pR * 0.42, pR * 0.14, px, py, pR * 1.14)
    pGrad.addColorStop(0, hi)
    pGrad.addColorStop(0.60, mid)
    pGrad.addColorStop(1, '#0E1220')
    ctx.fillStyle = pGrad
    ctx.beginPath()
    ctx.arc(px, py, pR, 0, Math.PI * 2)
    ctx.fill()

    // 右上角 180° 冲日读数
    ctx.font = 'bold 12px sans-serif'
    ctx.fillStyle = this.c.isNight ? 'rgba(255,210,190,0.88)' : 'rgba(186,226,255,0.92)'
    ctx.fillText('180°', w - 46, 22)
  }

  private captionText(): string {
    const pZh = calendarPlanetName('zh', this.planetName)
    return calendarText(
      this.language,
      `黄道北极俯视 · ${pZh}冲日轨道几何（日—地—星近似共线）`,
      `North ecliptic view · ${this.planetName} opposition geometry (Sun–Earth–${this.planetName} alignment)`
    )
  }

  build() {
    Column({ space: 6 }) {
      Canvas(this.ctx)
        .width('100%')
        .aspectRatio(1.72)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.8, color: this.c.border })
        .clip(true)
        .onReady(() => { this.drawOrbit() })

      Text(this.captionText())
        .fontSize(11)
        .fontColor(this.c.sub)
        .width('100%')
    }
      .width('100%')
  }
}

// 超级满月 vs 远地点微满月 14% 视直径标尺对比卡片（基于本应用 NASA 4K 月球贴图离线渲染）
@Component
export struct CalendarSupermoonCompareCard {
  @Prop distanceKm: number = 0
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private captionText(): string {
    const distLabel = this.distanceKm > 0 ? Math.round(this.distanceKm).toLocaleString('en-US') : ''
    return calendarText(
      this.language,
      distLabel.length > 0
        ? `近地点满月（本次地月距约 ${distLabel} km）视直径较远地点满月大出约 14%，受光面积约增 30%。`
        : '近地点超级满月视直径较远地点微满月大出约 14%，月面受光面积增加约 30%。',
      distLabel.length > 0
        ? `Near perigee (~${distLabel} km), a supermoon spans ~14% wider and ~30% more disk area than an apogee micromoon.`
        : 'A perigee supermoon appears ~14% wider in diameter and ~30% larger in area than an apogee micromoon.'
    )
  }

  build() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Image($r('app.media.calendar_supermoon_compare'))
          .width('100%')
          .aspectRatio(2.25)
          .objectFit(ImageFit.Cover)
          .accessibilityLevel('no')
        if (this.c.isNight) {
          Row()
            .width('100%')
            .aspectRatio(2.25)
            .backgroundColor(this.c.nightMask)
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
        }
        Row() {
          Text(calendarText(this.language, '近地点超级满月', 'Perigee Supermoon'))
            .fontSize(10)
            .fontColor(this.c.isNight ? this.c.text : '#D8E7FF')
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
          Text(calendarText(this.language, '远地点微满月 (-14%)', 'Apogee Micromoon (-14%)'))
            .fontSize(10)
            .fontColor(this.c.isNight ? this.c.sub : '#9DB8DA')
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        }
          .width('100%')
          .padding({ left: 8, right: 8, bottom: 7, top: 14 })
          .linearGradient({
            angle: 180,
            colors: [['rgba(5,11,22,0.0)', 0.0], ['rgba(5,11,22,0.72)', 1.0]]
          })
      }
        .width('100%')
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.8, color: this.c.border })
        .clip(true)

      Text(this.captionText())
        .fontSize(11)
        .fontColor(this.c.sub)
        .width('100%')
    }
      .width('100%')
  }
}

interface SpectralBodyStyle {
  core: string
  halo: string
  radius: number
  spikes: boolean
}

function spectralStyleForBody(name: string, isNight: boolean): SpectralBodyStyle {
  if (isNight) {
    return {
      core: '#FFB8A4',
      halo: 'rgba(255, 112, 84, 0.55)',
      radius: (name === 'Venus' || name === 'Jupiter') ? 3.4 : 2.5,
      spikes: name === 'Venus' || name === 'Jupiter' || name === 'Antares' || name === 'Regulus' || name === 'Spica'
    }
  }
  switch (name) {
    case 'Mars':
      return { core: '#FF8A5C', halo: 'rgba(255, 96, 48, 0.62)', radius: 2.9, spikes: true }
    case 'Uranus':
      return { core: '#92F5FF', halo: 'rgba(64, 218, 240, 0.58)', radius: 2.3, spikes: false }
    case 'Neptune':
      return { core: '#7BB6FF', halo: 'rgba(58, 128, 255, 0.56)', radius: 2.2, spikes: false }
    case 'Mercury':
      return { core: '#F0F4FC', halo: 'rgba(182, 206, 242, 0.55)', radius: 2.4, spikes: false }
    case 'Venus':
      return { core: '#FFF9E8', halo: 'rgba(255, 224, 152, 0.68)', radius: 3.7, spikes: true }
    case 'Jupiter':
      return { core: '#FFEAC0', halo: 'rgba(244, 190, 108, 0.64)', radius: 3.4, spikes: true }
    case 'Saturn':
      return { core: '#F7E1A4', halo: 'rgba(218, 184, 102, 0.58)', radius: 2.8, spikes: true }
    case 'Antares':
      return { core: '#FF6B42', halo: 'rgba(235, 52, 28, 0.66)', radius: 2.9, spikes: true }
    case 'Aldebaran':
      return { core: '#FFB466', halo: 'rgba(242, 132, 46, 0.62)', radius: 2.8, spikes: true }
    case 'Regulus':
      return { core: '#B6DBFF', halo: 'rgba(102, 168, 255, 0.62)', radius: 2.7, spikes: true }
    case 'Spica':
      return { core: '#A8DAFF', halo: 'rgba(86, 172, 255, 0.64)', radius: 2.8, spikes: true }
    case 'Pollux':
      return { core: '#FFD692', halo: 'rgba(236, 162, 74, 0.60)', radius: 2.6, spikes: true }
    default:
      return { core: '#EEF5FF', halo: 'rgba(154, 198, 255, 0.56)', radius: 2.5, spikes: false }
  }
}

function conjunctionMoonSpriteResource(jd: number): Resource {
  const elong = calendarMoonElongationDeg(jd)
  const idx = Math.round(elong / 30) % 12
  switch (idx) {
    case 0: return $r('app.media.calendar_conj_moon_00')
    case 1: return $r('app.media.calendar_conj_moon_01')
    case 2: return $r('app.media.calendar_conj_moon_02')
    case 3: return $r('app.media.calendar_conj_moon_03')
    case 4: return $r('app.media.calendar_conj_moon_04')
    case 5: return $r('app.media.calendar_conj_moon_05')
    case 6: return $r('app.media.calendar_conj_moon_06')
    case 7: return $r('app.media.calendar_conj_moon_07')
    case 8: return $r('app.media.calendar_conj_moon_08')
    case 9: return $r('app.media.calendar_conj_moon_09')
    case 10: return $r('app.media.calendar_conj_moon_10')
    default: return $r('app.media.calendar_conj_moon_11')
  }
}

// 合相专属卡片（月合行星/亮星 & 双星相合）：
// 融合星象仪天文台目镜坐标与真实目视光谱色（火星橙红、天王星冰青、心宿二火红、轩辕十四/角宿一蓝白、木星暖金等），
// 并按合相 JD 实时匹配 12 帧 NASA 4K 真实月相透明精灵图。
@Component
export struct CalendarConjunctionCard {
  @Prop primary: string = 'Moon'
  @Prop secondary: string = 'Jupiter'
  @Prop jd: number = 2461000
  @Prop separationDegrees: number = 1.5
  @Prop dateText: string = ''
  @Prop title: string = ''
  @Prop detail: boolean = false
  @Prop remoteEnriched: boolean = false
  @Prop remoteBadge: string = ''
  @Prop panelFontSize: number = 14
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private moonPxX: number = -1
  @State private moonPxY: number = -1

  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    if (this.ctx.width > 2) {
      this.drawScene()
    }
  }

  private hasMoon(): boolean {
    return this.primary === 'Moon' || this.secondary === 'Moon'
  }

  private companionName(): string {
    return this.primary === 'Moon' ? this.secondary : this.primary
  }

  private drawGlowPoint(ctx: CanvasRenderingContext2D, x: number, y: number, body: string, scale: number): void {
    const style = spectralStyleForBody(body, this.c.isNight)
    const r = style.radius * scale
    // 外层柔和大气/光学星晕
    const halo = ctx.createRadialGradient(x, y, r * 0.25, x, y, r * 5.2)
    halo.addColorStop(0, style.core)
    halo.addColorStop(0.28, style.halo)
    halo.addColorStop(1, 'rgba(0, 0, 0, 0)')
    ctx.fillStyle = halo
    ctx.beginPath()
    ctx.arc(x, y, r * 5.2, 0, Math.PI * 2)
    ctx.fill()

    // 亮星/亮行星四向光学衍射芒
    if (style.spikes) {
      const spikeLen = r * 4.4
      ctx.strokeStyle = style.halo
      ctx.lineWidth = Math.max(0.7, 0.75 * scale)
      ctx.beginPath()
      ctx.moveTo(x - spikeLen, y)
      ctx.lineTo(x + spikeLen, y)
      ctx.moveTo(x, y - spikeLen)
      ctx.lineTo(x, y + spikeLen)
      ctx.stroke()
    }

    // 核心锐利星点
    ctx.fillStyle = style.core
    ctx.beginPath()
    ctx.arc(x, y, r, 0, Math.PI * 2)
    ctx.fill()
    ctx.fillStyle = '#FFFFFF'
    ctx.beginPath()
    ctx.arc(x, y, r * 0.48, 0, Math.PI * 2)
    ctx.fill()
  }

  private drawScene(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 2 || h <= 2) return
    ctx.clearRect(0, 0, w, h)

    const elong = calendarMoonElongationDeg(this.jd)
    const nearTwilight = this.hasMoon() && (elong < 46 || elong > 314)

    // 星象仪天文台深空底色（极细蛾眉月/残月合相带一抹克制的低空暮青光晕，保持整体家族统一）
    const bg = ctx.createLinearGradient(0, 0, w, h)
    if (this.c.isNight) {
      bg.addColorStop(0, '#1A0505')
      bg.addColorStop(1, '#2D0A09')
    } else if (nearTwilight) {
      bg.addColorStop(0, '#071020')
      bg.addColorStop(0.62, '#10223E')
      bg.addColorStop(1, '#1F2F4C')
    } else {
      bg.addColorStop(0, '#060D1A')
      bg.addColorStop(0.55, '#0B182E')
      bg.addColorStop(1, '#102340')
    }
    ctx.fillStyle = bg
    ctx.fillRect(0, 0, w, h)

    // 确定性微星背景（按事件 JD 播种，每张卡片星空各异）
    let seed = Math.abs(Math.floor(this.jd * 137.0)) % 999983 + 17
    const nextRand = (): number => {
      seed = (seed * 16807) % 2147483647
      return (seed - 1) / 2147483646
    }
    const starCount = this.detail ? 64 : 34
    for (let i = 0; i < starCount; i++) {
      const sx = nextRand() * w
      const sy = nextRand() * h
      const sr = 0.45 + Math.pow(nextRand(), 3.0) * 1.15
      const alpha = (0.14 + nextRand() * 0.42) * (this.detail ? 1.0 : (0.35 + 0.65 * Math.min(1, sx / (w * 0.55))))
      ctx.fillStyle = this.c.isNight
        ? `rgba(255, 168, 148, ${alpha.toFixed(2)})`
        : `rgba(210, 228, 255, ${alpha.toFixed(2)})`
      ctx.beginPath()
      ctx.arc(sx, sy, sr, 0, Math.PI * 2)
      ctx.fill()
    }

    // 合相中心锚点（列表右偏 78% 留白给标题，详情居中偏上 42%）
    const anchorX = this.detail ? w * 0.50 : w * 0.78
    const anchorY = this.detail ? h * 0.40 : h * 0.50
    const reticleR = this.detail ? h * 0.25 : h * 0.40

    // 天文台目镜同心圆与十字细刻度
    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 136, 118, 0.14)' : 'rgba(136, 188, 255, 0.14)'
    ctx.lineWidth = 0.8
    ctx.beginPath()
    ctx.arc(anchorX, anchorY, reticleR, 0, Math.PI * 2)
    ctx.stroke()

    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 136, 118, 0.08)' : 'rgba(136, 188, 255, 0.08)'
    ctx.beginPath()
    ctx.arc(anchorX, anchorY, reticleR * 1.48, 0, Math.PI * 2)
    ctx.stroke()

    // 4 个主方位短刻度
    ctx.strokeStyle = this.c.isNight ? 'rgba(255, 152, 132, 0.22)' : 'rgba(156, 206, 255, 0.22)'
    ctx.lineWidth = 0.9
    for (let k = 0; k < 4; k++) {
      const ang = k * Math.PI * 0.5
      const r0 = reticleR - 3
      const r1 = reticleR + 5
      ctx.beginPath()
      ctx.moveTo(anchorX + Math.cos(ang) * r0, anchorY + Math.sin(ang) * r0)
      ctx.lineTo(anchorX + Math.cos(ang) * r1, anchorY + Math.sin(ang) * r1)
      ctx.stroke()
    }

    // 柔和焦区光晕
    const focalGlow = ctx.createRadialGradient(anchorX, anchorY, 2, anchorX, anchorY, reticleR * 1.55)
    focalGlow.addColorStop(0, this.c.isNight ? 'rgba(190, 56, 42, 0.16)' : 'rgba(72, 134, 224, 0.18)')
    focalGlow.addColorStop(1, 'rgba(0, 0, 0, 0)')
    ctx.fillStyle = focalGlow
    ctx.beginPath()
    ctx.arc(anchorX, anchorY, reticleR * 1.55, 0, Math.PI * 2)
    ctx.fill()

    // 真实角距映射到视觉间距（0.2°..6° 柔和压缩）
    const sepClamped = Math.max(0.25, Math.min(6.0, Number.isFinite(this.separationDegrees) ? this.separationDegrees : 1.5))
    const sepRatio = 0.34 + 0.30 * Math.min(1, sepClamped / 5.0)
    const offset = reticleR * sepRatio
    const scale = this.detail ? 1.38 : 1.0

    if (this.hasMoon()) {
      // 月球由上层透明 RGBA 4K 精灵图叠加于 (moonX, moonY)，此处绘制月晕 + 伴星/行星真实光谱色
      const moonX = anchorX - offset * 0.42
      const moonY = anchorY + offset * 0.22
      const starX = anchorX + offset * 0.72
      const starY = anchorY - offset * 0.52

      if (Math.abs(this.moonPxX - moonX) > 0.5 || Math.abs(this.moonPxY - moonY) > 0.5) {
        this.moonPxX = moonX
        this.moonPxY = moonY
      }

      // 角距细虚线
      ctx.strokeStyle = this.c.isNight ? 'rgba(255, 176, 156, 0.26)' : 'rgba(166, 214, 255, 0.28)'
      ctx.lineWidth = 0.8
      ctx.setLineDash([2, 3])
      ctx.beginPath()
      ctx.moveTo(moonX, moonY)
      ctx.lineTo(starX, starY)
      ctx.stroke()
      ctx.setLineDash([])

      // 柔和月晕
      const mGlowR = this.detail ? 44 : 26
      const mGlow = ctx.createRadialGradient(moonX, moonY, mGlowR * 0.2, moonX, moonY, mGlowR)
      mGlow.addColorStop(0, this.c.isNight ? 'rgba(255, 138, 118, 0.24)' : 'rgba(176, 212, 255, 0.28)')
      mGlow.addColorStop(1, 'rgba(0, 0, 0, 0)')
      ctx.fillStyle = mGlow
      ctx.beginPath()
      ctx.arc(moonX, moonY, mGlowR, 0, Math.PI * 2)
      ctx.fill()

      this.drawGlowPoint(ctx, starX, starY, this.companionName(), scale)
    } else {
      // 双行星 / 行星与亮星合相（如 火星和天王星、水星和火星、金星和木星）
      const x1 = anchorX - offset * 0.54
      const y1 = anchorY + offset * 0.32
      const x2 = anchorX + offset * 0.56
      const y2 = anchorY - offset * 0.34

      ctx.strokeStyle = this.c.isNight ? 'rgba(255, 176, 156, 0.26)' : 'rgba(166, 214, 255, 0.28)'
      ctx.lineWidth = 0.8
      ctx.setLineDash([2, 3])
      ctx.beginPath()
      ctx.moveTo(x1, y1)
      ctx.lineTo(x2, y2)
      ctx.stroke()
      ctx.setLineDash([])

      this.drawGlowPoint(ctx, x1, y1, this.primary, scale * 1.12)
      this.drawGlowPoint(ctx, x2, y2, this.secondary, scale * 1.12)
    }

    // 详情页右上角标出精密角距读数
    if (this.detail && Number.isFinite(this.separationDegrees) && this.separationDegrees >= 0) {
      ctx.font = 'bold 11px sans-serif'
      ctx.fillStyle = this.c.isNight ? 'rgba(255, 206, 188, 0.78)' : 'rgba(176, 218, 255, 0.82)'
      ctx.fillText(`Δ ${this.separationDegrees.toFixed(2)}°`, w - 66, 22)
    }
  }

  private moonSpriteSize(): number {
    return this.detail ? 56 : 30
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      if (this.detail) {
        Canvas(this.ctx)
          .width('100%')
          .aspectRatio(1.65)
          .onReady(() => { this.drawScene() })
      } else {
        Canvas(this.ctx)
          .width('100%')
          .height(108)
          .onReady(() => { this.drawScene() })
      }

      if (this.hasMoon() && this.moonPxX > 0 && this.moonPxY > 0) {
        Image(conjunctionMoonSpriteResource(this.jd))
          .width(this.moonSpriteSize())
          .height(this.moonSpriteSize())
          .objectFit(ImageFit.Contain)
          .position({
            x: this.moonPxX - this.moonSpriteSize() * 0.5,
            y: this.moonPxY - this.moonSpriteSize() * 0.5
          })
          .zIndex(2)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }

      if (this.c.isNight) {
        if (this.detail) {
          Row().width('100%').aspectRatio(1.65).backgroundColor(this.c.nightMask)
            .zIndex(3)
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        } else {
          Row().width('100%').height(108).backgroundColor(this.c.nightMask)
            .zIndex(3)
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        }
      }

      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(this.dateText)
            .fontSize(this.panelFontSize - 2)
            .fontColor(this.c.isNight ? this.c.sub : '#C3CCDB')
          if (this.remoteEnriched) {
            Text(this.remoteBadge.length > 0 ? this.remoteBadge : calendarText(this.language, '观星攻略', 'Guide'))
              .fontSize(this.panelFontSize - 4)
              .fontColor(this.c.isNight ? this.c.text : '#E1B7FF')
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor(this.c.isNight ? this.c.softStrong : 'rgba(206,147,216,0.22)')
              .borderRadius(UI_RADIUS_PILL)
          }
        }.alignItems(VerticalAlign.Center)
        Text(this.title)
          .fontSize(this.panelFontSize + (this.detail ? 7 : 3))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.isNight ? this.c.text : '#F1F3F7')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).width('66%').padding(18).zIndex(4)
    }
      .width('100%')
      .borderRadius(UI_RADIUS_CARD)
      .clip(true)
  }
}
