import { isSatellitePassInLiveWindow } from './satellitePass'

// 天象卡片 / 通知 / 推送落地路由的纯解析与时间决策。
// 宿主只负责面板、桥调用与 UI 状态；本模块不发桥、不碰 store。

export interface CalendarCardRoute {
  panel: string
  kind: string
  landingSource: string
  target: string
  observerPlanet: string
  routePlanet: string
  landingTitle: string
  eventId: string
  eventAtIso: string
  eventAtMs: number
  targetJd: number
  tab: number
  positionMode: number
  hasEventAt: boolean
}

export function parseCalendarCardRoute(raw: string): CalendarCardRoute | null {
  let parsed: Object
  try {
    parsed = JSON.parse(raw) as Object
  } catch (_e) {
    return null
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return null
  const route = parsed as Record<string, Object>
  const panel = String(route['panel'] ?? '').trim()
  const kind = typeof route['kind'] === 'string' ? String(route['kind']).trim() : ''
  const landingSource = typeof route['landingSource'] === 'string' ? String(route['landingSource']).trim() : ''
  const rawTarget = typeof route['target'] === 'string' ? String(route['target']).trim() : ''
  const rawRoutePlanet = typeof route['observerPlanet'] === 'string' ? String(route['observerPlanet']).trim() : ''
  const isSunFocusRoute = rawRoutePlanet.toLowerCase() === 'sun'
  const target = rawTarget.length > 0 ? rawTarget : (isSunFocusRoute ? 'Sun' : '')
  const routePlanet = isSunFocusRoute ? 'Earth' : rawRoutePlanet
  const landingTitle = typeof route['landingTitle'] === 'string' ? String(route['landingTitle']).trim() : ''
  const eventId = typeof route['eventId'] === 'string' ? String(route['eventId']).trim() : ''
  const eventAtIso = typeof route['eventAt'] === 'string' ? String(route['eventAt']) : ''
  const eventAtMs = new Date(eventAtIso).getTime()
  const rawJd = route['jd'] === undefined ? NaN : Number(route['jd'])
  const targetJd = Number.isFinite(rawJd) && rawJd > 0 ? rawJd
    : (Number.isFinite(eventAtMs) ? eventAtMs / 86400000 + 2440587.5 : NaN)
  const tab = route['tab'] === undefined ? NaN : Number(String(route['tab']))
  const positionMode = route['positionMode'] === undefined ? NaN : Number(String(route['positionMode']))
  return {
    panel: panel,
    kind: kind,
    landingSource: landingSource,
    target: target,
    observerPlanet: rawRoutePlanet,
    routePlanet: routePlanet,
    landingTitle: landingTitle,
    eventId: eventId,
    eventAtIso: eventAtIso,
    eventAtMs: eventAtMs,
    targetJd: targetJd,
    tab: tab,
    positionMode: positionMode,
    hasEventAt: route['eventAt'] !== undefined
  }
}

export function isCalendarSatelliteTransitKind(kind: string): boolean {
  return kind === 'satellite-solar-transit' || kind === 'satellite-lunar-transit' ||
    kind === 'satellite-planet-transit'
}

export function isCalendarOccultationKind(kind: string): boolean {
  return kind === 'lunar-occultation' || kind === 'lunar-planet-occultation' ||
    kind === 'planet-star-occultation' || kind === 'planet-satellite-occultation' ||
    kind === 'asteroid-occultation' || kind === 'unknown-occultation'
}

// 卡片/通知/推送路由的卫星目标：eventId 前缀或纯数字 target 中的 NORAD 编号。
export function calendarRouteSatelliteId(eventId: string, target: string): string {
  const match = /^(?:satellite-pass-|pass:|occl:satellite-[a-z]+-transit:[^:]+:)(\d+)(?:[-:]|$)/.exec(eventId)
  if (match) return match[1]
  return /^\d+$/.test(target) ? target : ''
}

export function calendarRouteCardinalAltAz(target: string): string {
  if (target === 'North') return '180|18|0.8'
  if (target === 'East') return '90|18|0.8'
  if (target === 'South') return '0|18|0.8'
  if (target === 'West') return '270|18|0.8'
  return ''
}

export interface CalendarLandingTiming {
  isNotificationLanding: boolean
  targetMs: number
  notificationExpired: boolean
  satInLiveWindow: boolean
  nearLiveNow: boolean
  shouldShiftTime: boolean
}

// 时间决策：过期不倒退时间；实时窗口/±5 分钟内保持实时；否则才跳转。
export function decideCalendarLandingTiming(
  landingSource: string,
  isSatelliteLanding: boolean,
  hasValidTargetJd: boolean,
  targetJd: number,
  eventAtMs: number,
  nowMs: number,
  satStartMs?: number,
  satEndMs?: number
): CalendarLandingTiming {
  const isNotificationLanding = landingSource === 'reminder' || landingSource === 'push' ||
    (landingSource.length === 0 && isSatelliteLanding)
  const targetMs = Number.isFinite(eventAtMs)
    ? eventAtMs
    : (hasValidTargetJd ? (targetJd - 2440587.5) * 86400000 : NaN)
  const deltaMs = Number.isFinite(targetMs) ? targetMs - nowMs : NaN
  const expiredGraceMs = isSatelliteLanding ? 10 * 60 * 1000 : 15 * 60 * 1000
  const notificationExpired = isNotificationLanding && (
    (satEndMs !== undefined && Number.isFinite(satEndMs) && nowMs > satEndMs + 2 * 60 * 1000) ||
    (satEndMs === undefined && Number.isFinite(deltaMs) && deltaMs < -expiredGraceMs)
  )
  const satInLiveWindow = isSatelliteLanding && !notificationExpired &&
    isSatellitePassInLiveWindow(nowMs, targetMs, satStartMs, satEndMs)
  const nearLiveWindowMs = 5 * 60 * 1000
  const nearLiveNow = satInLiveWindow || (Number.isFinite(deltaMs) && Math.abs(deltaMs) < nearLiveWindowMs)
  const shouldShiftTime = hasValidTargetJd && !notificationExpired && !nearLiveNow
  return {
    isNotificationLanding: isNotificationLanding,
    targetMs: targetMs,
    notificationExpired: notificationExpired,
    satInLiveWindow: satInLiveWindow,
    nearLiveNow: nearLiveNow,
    shouldShiftTime: shouldShiftTime
  }
}
