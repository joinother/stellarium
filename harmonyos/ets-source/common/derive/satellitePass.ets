import { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'

// 卫星过境提醒的纯判定：实时观测窗口、升起提示、最近过境选择、试看卡与跳转 JD。
// 宿主只负责 UI 状态与桥调用，数值/边界全部在此单测。

// 实时观测窗口：正在过境中，或距升起 ≤ 15 分钟 / 距最高点 ≤ 20 分钟；
// 结束后保留 10 分钟宽限。窗口内保持真实实时星空，不快进仿真时间。
export function isSatellitePassInLiveWindow(
  nowMs: number,
  peakOrAtMs: number,
  satStartMs?: number,
  satEndMs?: number
): boolean {
  const leadBeforeStartMs = 15 * 60 * 1000
  const leadBeforePeakMs = 20 * 60 * 1000
  const graceAfterPeakMs = 10 * 60 * 1000
  const startMs = satStartMs !== undefined && Number.isFinite(satStartMs) && satStartMs > 0 ? satStartMs : NaN
  const endMs = satEndMs !== undefined && Number.isFinite(satEndMs) && satEndMs > 0 ? satEndMs : NaN
  if (Number.isFinite(startMs) && Number.isFinite(endMs) && endMs >= startMs) {
    return nowMs >= startMs - leadBeforeStartMs && nowMs <= endMs
  }
  if (Number.isFinite(startMs)) {
    const deltaStart = startMs - nowMs
    return deltaStart <= leadBeforeStartMs && deltaStart >= -graceAfterPeakMs
  }
  if (Number.isFinite(peakOrAtMs)) {
    const deltaPeak = peakOrAtMs - nowMs
    return deltaPeak <= leadBeforePeakMs && deltaPeak >= -graceAfterPeakMs
  }
  return false
}

export function satelliteLiveRisingHint(nowMs: number, satStartMs: number | undefined,
  peakOrAtMs: number | undefined, chinese: boolean): string {
  const refMs = satStartMs !== undefined && Number.isFinite(satStartMs) && satStartMs > nowMs
    ? satStartMs
    : (peakOrAtMs !== undefined && Number.isFinite(peakOrAtMs) && peakOrAtMs > nowMs ? peakOrAtMs : NaN)
  if (Number.isFinite(refMs)) {
    const mins = Math.max(1, Math.round((refMs - nowMs) / 60000))
    return chinese
      ? `该卫星约 ${mins} 分钟后升起，当前显示实时星空（已开启轨道线并定位目标）`
      : `Satellite rises in ~${mins} min; showing live sky with orbit line on and target centered`
  }
  return chinese
    ? '该卫星即将升起，当前显示实时星空（已开启轨道线并定位目标）'
    : 'Satellite rising soon; showing live sky with orbit line on and target centered'
}

// 30 分钟窗口内最近的一颗过境；已被用户忽略的条目在非 live 状态下跳过。
export function pickUpcomingSatellitePass(events: AstronomyCalendarEvent[], nowMs: number,
  dismissedId: string, liveViewEventId: string, windowMs: number = 30 * 60 * 1000):
  AstronomyCalendarEvent | undefined {
  let soonest: AstronomyCalendarEvent | undefined = undefined
  for (const ev of events) {
    if (ev.kind !== 'satellite-pass') continue
    const startMs = ev.satStartAt ?? ev.at
    const endMs = ev.satEndAt ?? (ev.at + 5 * 60 * 1000)
    if (endMs <= nowMs) continue
    if (startMs - nowMs > windowMs) continue
    if (ev.id === dismissedId && liveViewEventId !== ev.id) continue
    if (soonest === undefined || startMs < (soonest.satStartAt ?? soonest.at)) {
      soonest = ev
    }
  }
  return soonest
}

// 试看卡：优先取 1 小时内真实过境，否则构造一条 4 分 35 秒后的中国空间站样例。
export function buildSatellitePassPreview(events: AstronomyCalendarEvent[], nowMs: number,
  chinese: boolean): AstronomyCalendarEvent {
  const realSoon = events.find((ev: AstronomyCalendarEvent) => {
    if (ev.kind !== 'satellite-pass') return false
    const startMs = ev.satStartAt ?? ev.at
    const endMs = ev.satEndAt ?? (startMs + 360000)
    return endMs > nowMs && startMs - nowMs <= 60 * 60 * 1000
  })
  if (realSoon !== undefined) return realSoon
  const riseMs = nowMs + (4 * 60 + 35) * 1000
  const durSec = 360
  const endMs = riseMs + durSec * 1000
  const peakMs = riseMs + Math.round(durSec * 500)
  return {
    id: 'satellite-pass-48274-preview',
    kind: 'satellite-pass',
    title: chinese ? '中国空间站 天宫' : 'Tiangong CSS',
    at: peakMs,
    jd: peakMs / 86400000 + 2440587.5,
    body: chinese ? '西北升起 · 过顶仰角 72° · 东南落下' : 'Rises NW · Peak 72° · Sets SE',
    target: 'CSS (TIANHE)',
    panel: 'satellites',
    tab: 0,
    satCatalogId: '48274',
    satArchetype: 'station',
    satMaxAlt: 72,
    satVisible: true,
    satDurationSec: durSec,
    satAzimuthSummary: chinese ? '西北 308° → 东南 132°' : 'NW 308° → SE 132°',
    satStartAt: riseMs,
    satEndAt: endMs,
    satStartAz: 308,
    satEndAz: 132,
    satMag: -3.2
  }
}

// 详情卡「预演过境」跳转：升起后 25% 处，便于卫星已在地平线上方。
export function satellitePassJumpJd(startJD: number, peakJD: number, endJD: number): number {
  const start = Number.isFinite(startJD) ? startJD : 0
  const peak = Number.isFinite(peakJD) ? peakJD : 0
  const end = Number.isFinite(endJD) ? endJD : 0
  if (start > 0 && peak > start) return start + (peak - start) * 0.25
  if (peak > 0) return peak
  if (start > 0) return start
  if (end > 0) return end
  return 0
}
