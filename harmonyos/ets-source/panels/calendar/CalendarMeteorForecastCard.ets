import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import {
  AstronomyCalendarEvent,
  MeteorForecastPoint,
  MeteorShowerForecastResult
} from '../../state/AstronomyCalendarEvent'
import { calendarText } from '../../state/AstronomyCalendarText'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// 流星雨本地双曲线预报卡片：
// 1. 基于 Stellarium 内置 44 群非对称双坡度/洛伦兹模型 + IMO 标准公式 HR = ZHR·sin(alt)/r^(6.5-LM)，
//    同步融合太阳暮光、Krisciunas-Schaefer 月光天光亮度、人造光污染(Bortle)与辐射点实时仰角；
// 2. 虚线 = 理想暗空 ZHR，实线 = 本地实际预计可见 HR；支持「极大夜逐时 / 活跃期多日」双视图切换；
// 3. 支持 0ms 切换「当前天空 / 郊区暗空 / 顶级暗夜」对比，支持手指/鼠标滑动查点并一键跳转辐射点星空。

type SkyTier = 'current' | 'suburban' | 'dark'
type ChartMode = 'night' | 'multiday'

interface PlotCoords {
  x: number
  y: number
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`
}

function formatHHMM(atMs: number): string {
  if (!Number.isFinite(atMs) || atMs <= 0) return '--:--'
  const d = new Date(atMs)
  return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`
}

function formatMonthDay(atMs: number, zh: boolean): string {
  if (!Number.isFinite(atMs) || atMs <= 0) return ''
  const d = new Date(atMs)
  return zh ? `${d.getMonth() + 1}月${d.getDate()}日` : `${d.getMonth() + 1}/${d.getDate()}`
}

function formatMonthDayShort(atMs: number): string {
  if (!Number.isFinite(atMs) || atMs <= 0) return ''
  const d = new Date(atMs)
  return `${d.getMonth() + 1}/${d.getDate()}`
}

function formatRate(val: number): string {
  if (!Number.isFinite(val) || val <= 0.05) return '0'
  if (val < 1.0) return '<1'
  if (val < 10.0) return val.toFixed(1)
  return `${Math.round(val)}`
}

function azimuthToCompass(azDeg: number, zh: boolean): string {
  const norm = ((azDeg % 360) + 360) % 360
  const idx = Math.round(norm / 45) % 8
  if (zh) {
    const dirs: string[] = ['正北', '东北', '正东', '东南', '正南', '西南', '正西', '西北']
    return dirs[idx]
  }
  const dirsEn: string[] = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW']
  return dirsEn[idx]
}

function localizeParentBody(raw: string, zh: boolean): string {
  const s = raw.trim()
  if (s.length === 0 || !zh) return s
  const lower = s.toLowerCase()
  if (lower.includes('phaethon')) return '3200 法厄同小行星'
  if (lower.includes('swift-tuttle') || lower.includes('109p')) return '109P/斯威夫特-塔特尔彗星'
  if (lower.includes('halley') || lower.includes('1p')) return '1P/哈雷彗星'
  if (lower.includes('tempel-tuttle') || lower.includes('55p')) return '55P/坦普尔-塔特尔彗星'
  if (lower.includes('2003 eh1')) return '2003 EH1 小行星'
  if (lower.includes('thatcher')) return 'C/1861 G1 撒切尔彗星'
  if (lower.includes('giacobini-zinner') || lower.includes('21p')) return '21P/贾可比尼-秦诺彗星'
  if (lower.includes('tuttle') && lower.includes('8p')) return '8P/塔特尔彗星'
  if (lower.includes('encke') || lower.includes('2p')) return '2P/恩克彗星'
  if (lower.includes('machholz') || lower.includes('96p')) return '96P/麦克霍尔兹彗星'
  if (lower.includes('169p')) return '169P/NEAT 小行星'
  return s
}

function niceYAxisMax(rawMax: number): number {
  if (!Number.isFinite(rawMax) || rawMax <= 1) return 4
  const target = rawMax * 1.15
  if (target <= 4) return 4
  if (target <= 8) return 8
  if (target <= 12) return 12
  if (target <= 20) return 20
  if (target <= 40) return 40
  if (target <= 60) return 60
  if (target <= 80) return 80
  if (target <= 100) return 100
  if (target <= 120) return 120
  if (target <= 160) return 160
  if (target <= 200) return 200
  return Math.ceil(target / 40) * 40
}

@Component
export struct CalendarMeteorForecastCard {
  @Prop @Watch('onInputChanged') event: AstronomyCalendarEvent | undefined = undefined
  @Prop language: string = 'zh'
  @Prop @Watch('onInputChanged') observerLat: number = 39.9
  @Prop @Watch('onInputChanged') observerLon: number = 116.4
  @Prop @Watch('onInputChanged') bortleScale: number = 4
  onQueryMeteorForecast?: (showerCode: string, peakJD: number, lat: number, lon: number, bortle: number) => Promise<MeteorShowerForecastResult | undefined>
  onJumpToMeteorTime?: (jd: number, showerCode: string, targetName: string) => void

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private loading: boolean = false
  @State private forecast: MeteorShowerForecastResult | undefined = undefined
  @State private chartMode: ChartMode = 'night'
  @State private skyTier: SkyTier = 'current'
  @State private selectedIdx: number = -1

  private canvasSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSettings)
  private canvasW: number = 0
  private canvasH: number = 0
  private reqSeq: number = 0
  private alive: boolean = true
  private loadedKey: string = ''

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    this.redrawChart()
  }

  aboutToAppear(): void {
    this.alive = true
    void this.loadForecast(false)
  }

  aboutToDisappear(): void {
    this.alive = false
  }

  private onInputChanged(): void {
    void this.loadForecast(false)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private async loadForecast(force: boolean): Promise<void> {
    const ev = this.event
    const code = ev?.showerCode?.trim() ?? ''
    const jd = ev?.jd ?? 0
    if (code.length === 0 || !Number.isFinite(jd) || jd <= 0 || this.onQueryMeteorForecast === undefined) {
      this.forecast = undefined
      this.loading = false
      return
    }
    const lat = Number.isFinite(this.observerLat) ? this.observerLat : 39.9
    const lon = Number.isFinite(this.observerLon) ? this.observerLon : 116.4
    const bortle = Number.isFinite(this.bortleScale) ? Math.max(1, Math.min(9, Math.round(this.bortleScale))) : 4
    const key = `${code}|${jd.toFixed(4)}|${lat.toFixed(2)}|${lon.toFixed(2)}|${bortle}`
    if (!force && key === this.loadedKey && this.forecast !== undefined) {
      return
    }
    this.loadedKey = key
    const seq = ++this.reqSeq
    this.loading = true
    try {
      const res = await this.onQueryMeteorForecast(code, jd, lat, lon, bortle)
      if (!this.alive || seq !== this.reqSeq) return
      if (res !== undefined && res.ok === true) {
        this.forecast = res
        this.selectedIdx = this.findPeakIndexForActiveSeries(res, this.chartMode, this.skyTier)
      } else {
        this.forecast = undefined
      }
    } catch (_e) {
      if (!this.alive || seq !== this.reqSeq) return
      this.forecast = undefined
    } finally {
      if (this.alive && seq === this.reqSeq) {
        this.loading = false
        this.redrawChart()
      }
    }
  }

  private activeSeries(res?: MeteorShowerForecastResult, mode?: ChartMode): MeteorForecastPoint[] {
    const f = res ?? this.forecast
    if (f === undefined) return []
    const m = mode ?? this.chartMode
    return m === 'night' ? (f.nightSeries ?? []) : (f.multiDaySeries ?? [])
  }

  private hrForTier(pt: MeteorForecastPoint, tier?: SkyTier): number {
    const t = tier ?? this.skyTier
    if (t === 'dark') return pt.hrDark
    if (t === 'suburban') return pt.hrSub
    return pt.hr
  }

  private findPeakIndexForActiveSeries(res: MeteorShowerForecastResult, mode: ChartMode, tier: SkyTier): number {
    const arr = this.activeSeries(res, mode)
    if (arr.length === 0) return -1
    let bestI = Math.floor(arr.length / 2)
    let bestScore = -1
    for (let i = 0; i < arr.length; i++) {
      const p = arr[i]
      const v = this.hrForTier(p, tier)
      const score = v * 100 + p.hrDark
      if (score > bestScore) {
        bestScore = score
        bestI = i
      }
    }
    return bestI
  }

  private activePoint(): MeteorForecastPoint | undefined {
    const arr = this.activeSeries()
    if (arr.length === 0) return undefined
    const idx = this.selectedIdx >= 0 && this.selectedIdx < arr.length ? this.selectedIdx : Math.floor(arr.length / 2)
    return arr[idx]
  }

  private switchChartMode(next: ChartMode): void {
    if (next === this.chartMode) return
    this.chartMode = next
    if (this.forecast !== undefined) {
      this.selectedIdx = this.findPeakIndexForActiveSeries(this.forecast, next, this.skyTier)
    }
    this.redrawChart()
  }

  private switchSkyTier(next: SkyTier): void {
    if (next === this.skyTier) return
    this.skyTier = next
    this.redrawChart()
  }

  private handleScrubX(xVp: number): void {
    const arr = this.activeSeries()
    if (arr.length < 2 || this.canvasW <= 20) return
    const padL = 32
    const padR = 12
    const plotW = Math.max(10, this.canvasW - padL - padR)
    const frac = Math.max(0, Math.min(1, (xVp - padL) / plotW))
    const idx = Math.round(frac * (arr.length - 1))
    if (idx !== this.selectedIdx) {
      this.selectedIdx = idx
      this.redrawChart()
    }
  }

  private headlineSummaryText(): string {
    const f = this.forecast
    if (f === undefined) return ''
    const zh = this.isZh()
    if (f.isDaytimeShower) {
      return zh
        ? '该流星雨辐射点紧邻太阳，属于白昼流星雨；肉眼在夜空中几乎不可见，通常由射电/雷达监测。'
        : 'This radiant lies close to the Sun (a daytime meteor shower), making it virtually invisible to the naked eye.'
    }
    const nightArr = f.nightSeries ?? []
    const peakIdx = this.findPeakIndexForActiveSeries(f, 'night', this.skyTier)
    const pk = peakIdx >= 0 && peakIdx < nightArr.length ? nightArr[peakIdx] : undefined
    const rate = pk !== undefined ? this.hrForTier(pk) : f.bestHR
    const atMs = pk !== undefined ? pk.at : f.bestAt
    const radAlt = Math.round(pk !== undefined ? pk.radAlt : f.bestRadAlt)
    const radDir = azimuthToCompass(pk !== undefined ? pk.radAz : f.bestRadAz, zh)
    const moonAlt = pk !== undefined ? pk.moonAlt : f.bestMoonAlt
    const dateStr = formatMonthDay(atMs, zh)
    const timeStr = formatHHMM(atMs)
    const altBortle = f.altTierBortle ?? (f.bortle <= 2 ? 7 : 2)
    const tierNoteZh = this.skyTier === 'dark'
      ? (altBortle >= 6 ? `在市区天空(B${altBortle})下` : `在顶级暗夜(B${altBortle})下`)
      : (this.skyTier === 'suburban' ? '在郊区暗空(B4)下' : `在当前天空(B${f.bortle})下`)
    const tierNoteEn = this.skyTier === 'dark'
      ? (altBortle >= 6 ? `Under city skies (B${altBortle})` : `Under dark skies (B${altBortle})`)
      : (this.skyTier === 'suburban' ? 'Under suburban skies (B4)' : `At your current sky (B${f.bortle})`)

    if (rate < 0.4) {
      return zh
        ? `${tierNoteZh}本次流星雨本地预计每小时可见不足 1 颗（受辐射点仰角、月光或光污染限制），可尝试切换下方暗空档位查看郊外潜力。`
        : `${tierNoteEn}, fewer than 1 meteor/hr is expected here due to radiant altitude, moonlight, or light pollution. Try toggling darker skies below.`
    }
    const moonHintZh = moonAlt <= 0
      ? '，此时月亮在地平线下，无月光干扰'
      : (f.moonIllumPct >= 65 ? `，此时有 ${f.moonIllumPct}% 明月在空（仰角 ${Math.round(moonAlt)}°）`
        : (f.moonIllumPct >= 20 ? `，有轻微月光（${f.moonIllumPct}%）` : '，月光微弱'))
    const moonHintEn = moonAlt <= 0
      ? ' with no moonlight'
      : (f.moonIllumPct >= 65 ? ` under a ${f.moonIllumPct}% bright Moon`
        : (f.moonIllumPct >= 20 ? ` with mild moonlight (${f.moonIllumPct}%)` : ' with minimal moonlight'))
    return zh
      ? `${tierNoteZh}，本地最佳窗口约在 ${dateStr} ${timeStr}，预计每小时可见约 ${formatRate(rate)} 颗；辐射点位于${radDir}方向、仰角 ${radAlt}°${moonHintZh}。`
      : `${tierNoteEn}, peak local viewing is around ${dateStr} ${timeStr} (~${formatRate(rate)}/hr) with the radiant ${radAlt}° high in the ${radDir}${moonHintEn}.`
  }

  private drawSmoothPath(ctx: CanvasRenderingContext2D, pts: PlotCoords[]): void {
    if (pts.length === 0) return
    ctx.moveTo(pts[0].x, pts[0].y)
    if (pts.length === 2) {
      ctx.lineTo(pts[1].x, pts[1].y)
      return
    }
    for (let i = 0; i < pts.length - 1; i++) {
      const p0 = pts[Math.max(0, i - 1)]
      const p1 = pts[i]
      const p2 = pts[i + 1]
      const p3 = pts[Math.min(pts.length - 1, i + 2)]
      const cp1x = p1.x + (p2.x - p0.x) / 6
      const cp1y = p1.y + (p2.y - p0.y) / 6
      const cp2x = p2.x - (p3.x - p1.x) / 6
      const cp2y = p2.y - (p3.y - p1.y) / 6
      ctx.bezierCurveTo(cp1x, cp1y, cp2x, cp2y, p2.x, p2.y)
    }
  }

  private redrawChart(): void {
    const ctx = this.ctx
    const w = ctx.width
    const h = ctx.height
    if (w <= 4 || h <= 4) return
    this.canvasW = w
    this.canvasH = h
    ctx.clearRect(0, 0, w, h)

    const f = this.forecast
    const arr = this.activeSeries()
    if (f === undefined || arr.length < 2) return

    const padL = 32
    const padR = 12
    const padT = 22
    const padB = 26
    const plotW = Math.max(10, w - padL - padR)
    const plotH = Math.max(10, h - padT - padB)
    const n = arr.length

    // Find clean Y-axis upper bound covering both dashed ZHR and solid local HR
    let maxVal = 2.0
    for (let i = 0; i < n; i++) {
      if (arr[i].zhr > maxVal) maxVal = arr[i].zhr
      const hrV = this.hrForTier(arr[i])
      if (hrV > maxVal) maxVal = hrV
    }
    const yMax = niceYAxisMax(maxVal)
    const xOf = (i: number): number => padL + (i / (n - 1)) * plotW
    const yOf = (v: number): number => padT + plotH - (Math.max(0, Math.min(yMax, v)) / yMax) * plotH

    const isNightTheme = this.c.isNight

    // 1. Night-mode twilight & moonlight context bands
    if (this.chartMode === 'night') {
      const segW = plotW / (n - 1)
      for (let i = 0; i < n; i++) {
        const cx = xOf(i)
        const left = Math.max(padL, cx - segW * 0.5)
        const right = Math.min(padL + plotW, cx + segW * 0.5)
        const sunAlt = arr[i].sunAlt ?? -20
        if (sunAlt > -12) {
          ctx.fillStyle = isNightTheme ? 'rgba(180, 72, 48, 0.14)' : 'rgba(255, 184, 108, 0.10)'
          ctx.fillRect(left, padT, right - left, plotH)
        } else if (arr[i].moonAlt > 0 && f.moonIllumPct >= 15) {
          const alpha = 0.05 + (f.moonIllumPct / 100) * 0.10
          ctx.fillStyle = isNightTheme
            ? `rgba(220, 120, 96, ${alpha.toFixed(2)})`
            : `rgba(176, 206, 255, ${alpha.toFixed(2)})`
          ctx.fillRect(left, padT, right - left, plotH)
        }
      }
      // Subtle dusk / dawn / moonset labels at top edge
      const tStart = arr[0].at
      const tSpan = Math.max(1, arr[n - 1].at - tStart)
      const drawMarkerLabel = (ms: number | undefined, text: string, color: string): void => {
        if (ms === undefined || ms <= tStart || ms >= tStart + tSpan) return
        const mx = padL + ((ms - tStart) / tSpan) * plotW
        ctx.save()
        ctx.strokeStyle = color
        ctx.lineWidth = 0.8
        ctx.setLineDash([2, 3])
        ctx.beginPath()
        ctx.moveTo(mx, padT)
        ctx.lineTo(mx, padT + plotH)
        ctx.stroke()
        ctx.setLineDash([])
        ctx.font = '10.5px sans-serif'
        ctx.fillStyle = color
        ctx.textAlign = mx > padL + plotW - 44 ? 'right' : (mx < padL + 44 ? 'left' : 'center')
        ctx.fillText(text, mx, padT - 6)
        ctx.restore()
      }
      const duskColor = isNightTheme ? 'rgba(255, 160, 130, 0.72)' : 'rgba(255, 204, 128, 0.78)'
      const moonColor = isNightTheme ? 'rgba(240, 140, 120, 0.78)' : 'rgba(176, 212, 255, 0.82)'
      drawMarkerLabel(f.duskAt, this.t('入夜', 'Dark'), duskColor)
      drawMarkerLabel(f.dawnAt, this.t('破晓', 'Dawn'), duskColor)
      if (f.moonIllumPct >= 15) {
        if (f.moonSetAt !== undefined) drawMarkerLabel(f.moonSetAt, this.t('☾月落', '☾Set'), moonColor)
        if (f.moonRiseAt !== undefined) drawMarkerLabel(f.moonRiseAt, this.t('☾月出', '☾Rise'), moonColor)
      }
    }

    // 2. Horizontal gridlines & Y-axis ticks (always clean integer step intervals)
    const tickCount = (yMax % 4 === 0) ? 4 : ((yMax % 3 === 0) ? 3 : 2)
    ctx.font = '11px sans-serif'
    ctx.textAlign = 'right'
    for (let t = 0; t <= tickCount; t++) {
      const val = (yMax * t) / tickCount
      const y = yOf(val)
      ctx.strokeStyle = isNightTheme ? 'rgba(255, 140, 120, 0.14)' : 'rgba(255, 255, 255, 0.10)'
      ctx.lineWidth = 0.7
      ctx.beginPath()
      ctx.moveTo(padL, y)
      ctx.lineTo(padL + plotW, y)
      ctx.stroke()
      ctx.fillStyle = isNightTheme ? 'rgba(255, 180, 160, 0.78)' : 'rgba(186, 204, 232, 0.80)'
      ctx.fillText(`${Math.round(val)}`, padL - 6, y + 3.5)
    }

    // 3. Build curve coordinate arrays
    const zhrPts: PlotCoords[] = []
    const hrPts: PlotCoords[] = []
    for (let i = 0; i < n; i++) {
      const px = xOf(i)
      zhrPts.push({ x: px, y: yOf(arr[i].zhr) })
      hrPts.push({ x: px, y: yOf(this.hrForTier(arr[i])) })
    }

    // 4. Dashed curve: Theoretical Dark-Sky ZHR
    ctx.save()
    ctx.strokeStyle = isNightTheme ? 'rgba(255, 150, 130, 0.56)' : 'rgba(156, 192, 240, 0.58)'
    ctx.lineWidth = 1.5
    ctx.setLineDash([4, 4])
    ctx.beginPath()
    this.drawSmoothPath(ctx, zhrPts)
    ctx.stroke()
    ctx.setLineDash([])
    ctx.restore()

    // 5. Gradient fill + Solid curve: Local Observable HR
    const accentColor = isNightTheme ? '#FF7043' : (this.skyTier === 'dark' ? '#FFD54F' : '#4FC3F7')
    const grad = ctx.createLinearGradient(0, padT, 0, padT + plotH)
    if (isNightTheme) {
      grad.addColorStop(0, 'rgba(255, 112, 67, 0.42)')
      grad.addColorStop(1, 'rgba(255, 112, 67, 0.02)')
    } else if (this.skyTier === 'dark') {
      grad.addColorStop(0, 'rgba(255, 213, 79, 0.36)')
      grad.addColorStop(1, 'rgba(255, 213, 79, 0.02)')
    } else {
      grad.addColorStop(0, 'rgba(79, 195, 247, 0.38)')
      grad.addColorStop(1, 'rgba(79, 195, 247, 0.02)')
    }

    ctx.save()
    ctx.beginPath()
    this.drawSmoothPath(ctx, hrPts)
    ctx.lineTo(hrPts[n - 1].x, padT + plotH)
    ctx.lineTo(hrPts[0].x, padT + plotH)
    ctx.closePath()
    ctx.fillStyle = grad
    ctx.fill()

    ctx.strokeStyle = accentColor
    ctx.lineWidth = 2.4
    ctx.lineCap = 'round'
    ctx.lineJoin = 'round'
    ctx.beginPath()
    this.drawSmoothPath(ctx, hrPts)
    ctx.stroke()
    ctx.restore()

    // 6. Selected / peak vertical guide + glowing marker dots
    const selI = this.selectedIdx >= 0 && this.selectedIdx < n ? this.selectedIdx : Math.floor(n / 2)
    const sx = xOf(selI)
    const syHr = hrPts[selI].y
    const syZhr = zhrPts[selI].y

    ctx.save()
    ctx.strokeStyle = isNightTheme ? 'rgba(255, 190, 170, 0.40)' : 'rgba(255, 255, 255, 0.34)'
    ctx.lineWidth = 1.0
    ctx.beginPath()
    ctx.moveTo(sx, padT)
    ctx.lineTo(sx, padT + plotH)
    ctx.stroke()

    // Hollow dot on ZHR dashed curve
    ctx.beginPath()
    ctx.arc(sx, syZhr, 3.2, 0, Math.PI * 2)
    ctx.fillStyle = isNightTheme ? '#240E0C' : '#0D1524'
    ctx.fill()
    ctx.strokeStyle = isNightTheme ? 'rgba(255, 160, 140, 0.85)' : 'rgba(176, 208, 250, 0.88)'
    ctx.lineWidth = 1.5
    ctx.stroke()

    // Glowing halo + solid dot on local HR curve
    ctx.beginPath()
    ctx.arc(sx, syHr, 8.0, 0, Math.PI * 2)
    ctx.fillStyle = isNightTheme ? 'rgba(255, 112, 67, 0.28)' : (this.skyTier === 'dark' ? 'rgba(255, 213, 79, 0.28)' : 'rgba(79, 195, 247, 0.28)')
    ctx.fill()
    ctx.beginPath()
    ctx.arc(sx, syHr, 4.2, 0, Math.PI * 2)
    ctx.fillStyle = accentColor
    ctx.fill()
    ctx.strokeStyle = '#FFFFFF'
    ctx.lineWidth = 1.4
    ctx.stroke()
    ctx.restore()

    // 7. X-axis ticks
    ctx.font = '11px sans-serif'
    ctx.fillStyle = isNightTheme ? 'rgba(255, 180, 160, 0.82)' : 'rgba(186, 204, 232, 0.82)'
    const xTicks = this.chartMode === 'night' ? 5 : 5
    for (let k = 0; k < xTicks; k++) {
      const idx = Math.round((k / (xTicks - 1)) * (n - 1))
      const tx = xOf(idx)
      ctx.textAlign = k === 0 ? 'left' : (k === xTicks - 1 ? 'right' : 'center')
      const label = this.chartMode === 'night'
        ? formatHHMM(arr[idx].at)
        : formatMonthDayShort(arr[idx].at)
      ctx.fillText(label, tx, h - 7)
    }
  }

  private triggerJumpSelected(): void {
    const pt = this.activePoint()
    const ev = this.event
    if (pt === undefined || ev === undefined || this.onJumpToMeteorTime === undefined) return
    const code = ev.showerCode ?? ''
    const zhTitle = ev.title.replace(/极大$/, '').trim()
    const target = zhTitle.length > 0 ? zhTitle : (ev.target ?? '')
    this.onJumpToMeteorTime(pt.jd, code, target)
  }

  build() {
    Column({ space: 10 }) {
      // 顶栏：标题 + 模式切换（极大夜逐时 / 活跃期多日）
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.t('本地流星流量预报', 'Local Meteor Forecast'))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.c.text)
          if (this.forecast !== undefined) {
            Text(this.t('实线：本地预计可见 · 虚线：理想暗空 ZHR', 'Solid: local rate · Dashed: dark-sky ZHR'))
              .fontSize(10.5)
              .fontColor(this.c.sub)
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)

        if (this.forecast !== undefined && !this.forecast.isDaytimeShower) {
          Row({ space: 2 }) {
            Text(this.t('逐时', 'Hourly'))
              .fontSize(11)
              .fontWeight(this.chartMode === 'night' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.chartMode === 'night' ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.chartMode === 'night' ? this.c.accent : Color.Transparent)
              .borderRadius(UI_RADIUS_PILL)
              .onClick(() => { this.switchChartMode('night') })
            Text(this.t('多日', 'Multi-day'))
              .fontSize(11)
              .fontWeight(this.chartMode === 'multiday' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.chartMode === 'multiday' ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.chartMode === 'multiday' ? this.c.accent : Color.Transparent)
              .borderRadius(UI_RADIUS_PILL)
              .onClick(() => { this.switchChartMode('multiday') })
          }
            .padding(2)
            .backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
        }
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.loading && this.forecast === undefined) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.c.accent)
          Text(this.t('正在按本地经纬度与月相计算逐时流量…', 'Computing local hourly meteor rates…'))
            .fontSize(12)
            .fontColor(this.c.sub)
        }
          .width('100%')
          .height(92)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
      } else if (this.forecast !== undefined) {
        // 一句话实战结论
        Text(this.headlineSummaryText())
          .fontSize(12.5)
          .lineHeight(19)
          .fontColor(this.c.text)
          .width('100%')

        // 目录核心参数芯片（理论 ZHR / 速度 / 母体）
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start, alignItems: ItemAlign.Center }) {
          Text(this.forecast.zhrVarMin !== undefined && this.forecast.zhrVarMax !== undefined
            ? this.t(`理论 ZHR ${this.forecast.zhrVarMin}–${this.forecast.zhrVarMax}`, `ZHR ${this.forecast.zhrVarMin}–${this.forecast.zhrVarMax}`)
            : this.t(`理论 ZHR ${Math.round(this.forecast.peakZHR)}`, `Peak ZHR ${Math.round(this.forecast.peakZHR)}`))
            .fontSize(11)
            .fontColor(this.c.sub)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
            .margin({ right: 6, bottom: 4 })
          if (this.forecast.speedKmS > 0) {
            Text(this.t(`速度 ${this.forecast.speedKmS} km/s`, `${this.forecast.speedKmS} km/s`))
              .fontSize(11)
              .fontColor(this.c.sub)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
              .margin({ right: 6, bottom: 4 })
          }
          if (this.forecast.parentObj.length > 0) {
            Text(this.t('母体 ', 'Parent: ') + localizeParentBody(this.forecast.parentObj, this.isZh()))
              .fontSize(11)
              .fontColor(this.c.sub)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
              .margin({ right: 6, bottom: 4 })
          }
        }.width('100%')

        if (!this.forecast.isDaytimeShower) {
          // 选中点实时读数条（滑动/点击图表时联动刷新）
          if (this.activePoint() !== undefined) {
            Row({ space: 8 }) {
              Column({ space: 1 }) {
                Text(this.chartMode === 'night'
                  ? `${formatMonthDay(this.activePoint()!.at, this.isZh())} ${formatHHMM(this.activePoint()!.at)}`
                  : `${formatMonthDay(this.activePoint()!.at, this.isZh())} ${this.t('最佳', 'Best')} ${formatHHMM(this.activePoint()!.at)}`)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.c.text)
                Text(this.t(
                  `辐射点 ${azimuthToCompass(this.activePoint()!.radAz, true)} ${Math.round(this.activePoint()!.radAlt)}° · 暗空 ZHR ${formatRate(this.activePoint()!.zhr)}`,
                  `Radiant ${azimuthToCompass(this.activePoint()!.radAz, false)} ${Math.round(this.activePoint()!.radAlt)}° · ZHR ${formatRate(this.activePoint()!.zhr)}`))
                  .fontSize(10.5)
                  .fontColor(this.c.sub)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)

              Row({ space: 3 }) {
                Text(formatRate(this.hrForTier(this.activePoint()!)))
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.c.isNight ? '#FF8A65' : (this.skyTier === 'dark' ? '#FFD54F' : '#4FC3F7'))
                Text(this.t('颗/时', '/hr'))
                  .fontSize(11)
                  .fontColor(this.c.sub)
                  .margin({ top: 5 })
              }.alignItems(VerticalAlign.Center)
            }
              .width('100%')
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_CONTROL)
          }

          // 交互式双曲线画布（支持滑动与点击查点）
          Stack() {
            Canvas(this.ctx)
              .width('100%')
              .height(178)
              .onReady(() => {
                this.redrawChart()
              })
          }
            .width('100%')
            .height(178)
            .backgroundColor(this.c.isNight ? 'rgba(26, 10, 10, 0.56)' : 'rgba(8, 14, 26, 0.62)')
            .border({ width: 0.7, color: this.c.border })
            .borderRadius(UI_RADIUS_CONTROL)
            .onClick((ev: ClickEvent) => {
              this.handleScrubX(ev.x)
            })
            .onTouch((ev: TouchEvent) => {
              if (ev.touches.length > 0 && (ev.type === TouchType.Down || ev.type === TouchType.Move)) {
                this.handleScrubX(ev.touches[0].x)
              }
            })

          // 天空暗度模拟切换（0ms 即时对比去郊区能多看几倍流星）
          Row({ space: 6 }) {
            Text(this.t(`当前 (B${this.forecast.bortle})`, `Here (B${this.forecast.bortle})`))
              .fontSize(11)
              .fontWeight(this.skyTier === 'current' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.skyTier === 'current' ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(this.skyTier === 'current' ? this.c.accent : this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick(() => { this.switchSkyTier('current') })
            Text(this.t('郊区暗空 (B4)', 'Suburban (B4)'))
              .fontSize(11)
              .fontWeight(this.skyTier === 'suburban' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.skyTier === 'suburban' ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(this.skyTier === 'suburban' ? this.c.accent : this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick(() => { this.switchSkyTier('suburban') })
            Text((this.forecast.altTierBortle ?? (this.forecast.bortle <= 2 ? 7 : 2)) >= 6
              ? this.t(`市区光害 (B${this.forecast.altTierBortle ?? 7})`, `City (B${this.forecast.altTierBortle ?? 7})`)
              : this.t(`顶级暗夜 (B${this.forecast.altTierBortle ?? 2})`, `Dark Sky (B${this.forecast.altTierBortle ?? 2})`))
              .fontSize(11)
              .fontWeight(this.skyTier === 'dark' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.skyTier === 'dark' ? '#09111E' : this.c.sub)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(this.skyTier === 'dark' ? '#FFD54F' : this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick(() => { this.switchSkyTier('dark') })
          }.width('100%')

          // 一键跳转至当前选中时刻并锁定辐射点星空
          if (this.onJumpToMeteorTime !== undefined && this.activePoint() !== undefined) {
            Button(
              this.t(
                `前往 ${formatHHMM(this.activePoint()!.at)} 辐射点星空 ↗`,
                `View Radiant at ${formatHHMM(this.activePoint()!.at)} ↗`),
              { type: ButtonType.Capsule })
              .width('100%')
              .height(38)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.onAccent)
              .backgroundColor(this.c.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { this.triggerJumpSelected() })
          }
        }

        Text(this.t(
          '注：左右滑动曲线可查看任意时段；数值基于目录模型、辐射点仰角、月光与暮光估算，未计入云量与突发爆发。',
          'Slide along the chart to inspect any hour. Estimates combine catalog activity, radiant altitude, moonlight, and twilight (excludes weather/outbursts).'))
          .fontSize(10.5)
          .lineHeight(15)
          .fontColor(this.c.sub)
          .width('100%')
      }
    }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.soft)
      .border({ width: 0.8, color: this.c.border })
      .borderRadius(UI_RADIUS_CARD)
  }
}
