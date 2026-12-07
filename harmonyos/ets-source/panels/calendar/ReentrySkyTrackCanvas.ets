import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import {
  ReentryFlightEventInfo,
  ReentrySimulationData,
  ReentryTrajectoryPoint,
  formatCompassBearing,
  formatReentryTMinus
} from '../../state/SpacecraftReentryTypes'
import { UI_RADIUS_CARD } from '../../common/ui/UiTokens'

// 2D 天穹方位-仰角再入轨迹图：清晰呈现飞船从地平线升起 → 黑障金色火流星 → 开伞落下的完整视觉弧线
@Component
export struct ReentrySkyTrackCanvas {
  @Prop @Watch('onSimChanged') simulation: ReentrySimulationData | undefined = undefined
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS

  private settings: RenderingContextSettings = new RenderingContextSettings(true)
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings)
  private canvasW: number = 0
  private canvasH: number = 0

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
    this.redraw()
  }

  private onSimChanged(): void {
    this.redraw()
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private redraw(): void {
    const sim = this.simulation
    if (!sim || this.canvasW <= 10 || this.canvasH <= 10) return
    const ctx = this.ctx
    const w = this.canvasW
    const h = this.canvasH

    ctx.clearRect(0, 0, w, h)

    // Deep night sky gradient background
    const bg = ctx.createLinearGradient(0, 0, 0, h)
    bg.addColorStop(0, '#070C18')
    bg.addColorStop(0.76, '#0E172A')
    bg.addColorStop(1, '#141D2D')
    ctx.fillStyle = bg
    ctx.fillRect(0, 0, w, h)

    const padL = 34
    const padR = 14
    const padT = 18
    const padB = 26
    const plotW = Math.max(40, w - padL - padR)
    const plotH = Math.max(40, h - padT - padB)

    // Collect visible / near-horizon trajectory points to determine azimuth window
    const visPts: ReentryTrajectoryPoint[] = []
    for (let i = 0; i < sim.trajectory.length; i++) {
      const p = sim.trajectory[i]
      if (p.alt > -3) visPts.push(p)
    }

    if (visPts.length < 2) {
      ctx.fillStyle = 'rgba(210, 224, 245, 0.72)'
      ctx.font = '12px sans-serif'
      ctx.textAlign = 'center'
      ctx.fillText(
        this.isZh()
          ? '当前位置处于地平线以下 · 可点击上方「切至最佳观测点」查看完整天穹火流星弧线'
          : 'Below local horizon · Tap Best Vantage above to preview the overhead fireball arc',
        w * 0.5,
        h * 0.5
      )
      return
    }

    // Unwrap azimuth continuously so trajectories crossing 360->0 don't jump
    const unwrappedAz: number[] = [visPts[0].az]
    for (let i = 1; i < visPts.length; i++) {
      let diff = visPts[i].az - visPts[i - 1].az
      while (diff > 180) diff -= 360
      while (diff < -180) diff += 360
      unwrappedAz.push(unwrappedAz[i - 1] + diff)
    }
    let minAz = unwrappedAz[0]
    let maxAz = unwrappedAz[0]
    let maxAlt = 25
    for (let i = 0; i < visPts.length; i++) {
      if (unwrappedAz[i] < minAz) minAz = unwrappedAz[i]
      if (unwrappedAz[i] > maxAz) maxAz = unwrappedAz[i]
      if (visPts[i].alt > maxAlt) maxAlt = visPts[i].alt
    }
    const azMargin = Math.max(12, (maxAz - minAz) * 0.14)
    minAz -= azMargin
    maxAz += azMargin
    const altCeiling = Math.min(90, Math.ceil((maxAlt + 8) / 15) * 15)

    const xOfAz = (azU: number): number => padL + ((azU - minAz) / Math.max(1, maxAz - minAz)) * plotW
    const yOfAlt = (altD: number): number => padT + plotH * (1 - Math.max(-2, Math.min(altCeiling, altD)) / altCeiling)

    // Elevation grid lines
    ctx.strokeStyle = 'rgba(148, 175, 215, 0.14)'
    ctx.lineWidth = 0.8
    ctx.font = '9px sans-serif'
    ctx.fillStyle = 'rgba(170, 190, 220, 0.65)'
    ctx.textAlign = 'right'
    const altStep = altCeiling <= 45 ? 15 : 30
    for (let a = 0; a <= altCeiling; a += altStep) {
      const y = yOfAlt(a)
      ctx.beginPath()
      ctx.moveTo(padL, y)
      ctx.lineTo(w - padR, y)
      ctx.stroke()
      ctx.fillText(`${a}°`, padL - 5, y + 3)
    }

    // Horizon line
    const yHor = yOfAlt(0)
    ctx.strokeStyle = 'rgba(90, 212, 255, 0.35)'
    ctx.lineWidth = 1.1
    ctx.beginPath()
    ctx.moveTo(padL, yHor)
    ctx.lineTo(w - padR, yHor)
    ctx.stroke()

    // Azimuth ticks along bottom
    ctx.textAlign = 'center'
    ctx.fillStyle = 'rgba(170, 190, 220, 0.72)'
    for (let k = 0; k <= 4; k++) {
      const azVal = minAz + ((maxAz - minAz) * k) / 4
      const x = xOfAz(azVal)
      const wrapped = ((azVal % 360) + 360) % 360
      ctx.fillText(`${Math.round(wrapped)}° ${formatCompassBearing(wrapped, this.isZh())}`, x, h - 8)
    }

    // Subtle companion service-module breakup streak (if present)
    ctx.lineWidth = 2.0
    for (let i = 1; i < visPts.length; i++) {
      const p0 = visPts[i - 1]
      const p1 = visPts[i]
      if (p0.cAz === undefined || p1.cAz === undefined || p0.cAlt === undefined || p1.cAlt === undefined) continue
      const cPl = Math.max(p0.cPl ?? 0, p1.cPl ?? 0)
      if (cPl < 0.05) continue
      // Map companion az relative to primary unwrapped az
      let d0 = p0.cAz - p0.az
      while (d0 > 180) d0 -= 360
      while (d0 < -180) d0 += 360
      let d1 = p1.cAz - p1.az
      while (d1 > 180) d1 -= 360
      while (d1 < -180) d1 += 360
      ctx.strokeStyle = `rgba(255, 118, 52, ${(0.28 + 0.52 * cPl).toFixed(2)})`
      ctx.beginPath()
      ctx.moveTo(xOfAz(unwrappedAz[i - 1] + d0), yOfAlt(p0.cAlt))
      ctx.lineTo(xOfAz(unwrappedAz[i] + d1), yOfAlt(p1.cAlt))
      ctx.stroke()
    }

    // Main reentry arc (color-graded cyan -> blazing gold-orange plasma -> white chute)
    for (let i = 1; i < visPts.length; i++) {
      const p0 = visPts[i - 1]
      const p1 = visPts[i]
      const x0 = xOfAz(unwrappedAz[i - 1])
      const y0 = yOfAlt(p0.alt)
      const x1 = xOfAz(unwrappedAz[i])
      const y1 = yOfAlt(p1.alt)
      const pl = Math.max(p0.pl, p1.pl)

      if (pl > 0.06) {
        // Outer warm plasma glow
        ctx.strokeStyle = `rgba(255, 132, 34, ${(0.22 + 0.48 * pl).toFixed(2)})`
        ctx.lineWidth = 4.5 + 5.5 * pl
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.stroke()

        // Bright golden-white fireball core
        ctx.strokeStyle = `rgba(255, ${Math.round(205 + 48 * pl)}, ${Math.round(105 + 125 * pl)}, ${(0.65 + 0.35 * pl).toFixed(2)})`
        ctx.lineWidth = 1.8 + 1.8 * pl
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.stroke()
      } else if (p1.ph === 'chute') {
        ctx.strokeStyle = 'rgba(225, 238, 255, 0.75)'
        ctx.lineWidth = 1.6
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.stroke()
      } else {
        ctx.strokeStyle = 'rgba(98, 206, 255, 0.62)'
        ctx.lineWidth = 1.8
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.stroke()
      }
    }

    // Highlight Peak Plasma Fireball Starburst
    let peakIdx = 0
    for (let i = 1; i < visPts.length; i++) {
      if (visPts[i].pl > visPts[peakIdx].pl) peakIdx = i
    }
    if (visPts[peakIdx].pl > 0.1) {
      const px = xOfAz(unwrappedAz[peakIdx])
      const py = yOfAlt(visPts[peakIdx].alt)
      const halo = ctx.createRadialGradient(px, py, 1, px, py, 16)
      halo.addColorStop(0, 'rgba(255, 253, 240, 1.0)')
      halo.addColorStop(0.35, 'rgba(255, 198, 72, 0.85)')
      halo.addColorStop(1, 'rgba(255, 102, 20, 0.0)')
      ctx.fillStyle = halo
      ctx.beginPath()
      ctx.arc(px, py, 16, 0, Math.PI * 2)
      ctx.fill()

      ctx.fillStyle = '#FFE8A3'
      ctx.font = 'bold 10px sans-serif'
      ctx.textAlign = px > w * 0.65 ? 'right' : 'left'
      const dx = px > w * 0.65 ? -12 : 12
      ctx.fillText(
        `${this.isZh() ? '峰值火流星' : 'Peak Fireball'} ${formatReentryTMinus(visPts[peakIdx].t)} (${visPts[peakIdx].altKm.toFixed(0)}km)`,
        px + dx,
        Math.max(padT + 10, py - 8)
      )
    }

    // Legend strip in top-left
    ctx.font = '9px sans-serif'
    ctx.textAlign = 'left'
    ctx.fillStyle = '#62CEFF'
    ctx.fillText(this.isZh() ? '● 再入切入' : '● Entry', padL + 4, 12)
    ctx.fillStyle = '#FFC24A'
    ctx.fillText(this.isZh() ? '● 黑障火流星' : '● Fireball', padL + 66, 12)
    if (sim.spacecraft.hasCompanionBreakup) {
      ctx.fillStyle = '#FF7634'
      ctx.fillText(this.isZh() ? '● 推进舱伴飞' : '● Module Breakup', padL + 138, 12)
    }
  }

  build() {
    Column({ space: 4 }) {
      Canvas(this.ctx)
        .width('100%')
        .height(168)
        .borderRadius(UI_RADIUS_CARD)
        .onAreaChange((_oldVal: Area, newVal: Area) => {
          this.canvasW = Number(newVal.width)
          this.canvasH = Number(newVal.height)
          this.redraw()
        })
        .onReady(() => {
          this.redraw()
        })
    }.width('100%')
  }
}
