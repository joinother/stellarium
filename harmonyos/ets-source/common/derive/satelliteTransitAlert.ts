// Satellite transit/pass alert priority (Phase 1): local-visible occultation transits
// override same-satellite passes in overlapping windows, for both the in-app popup and
// the existing local notification/subscription candidate selection.
import { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'
import { isSatelliteTransitKind, savedTransitSiteMatchesObserver } from './satelliteTransitCalendar'

export interface SatelliteAlertObserver {
  latitude: number
  longitude: number
  altitudeM?: number
}

export const SATELLITE_ALERT_PRIORITY_TOLERANCE_MS: number = 2 * 60 * 1000

export interface SatelliteAlertWindow {
  startMs: number
  endMs: number
  peakMs: number
  satelliteId: string
}

function eventSatelliteId(event: AstronomyCalendarEvent): string {
  const fromEvent = (event.satCatalogId ?? '').trim()
  if (fromEvent.length > 0) return fromEvent
  const meta = event.satelliteTransit
  return meta !== undefined ? (meta.satelliteId ?? '').trim() : ''
}

export function isLocalSatelliteTransitAlertEligible(event: AstronomyCalendarEvent,
  observer?: SatelliteAlertObserver): boolean {
  if (!isSatelliteTransitKind(event.kind)) return false
  const meta = event.satelliteTransit
  if (meta === undefined) return false
  if (meta.localVisible !== true) return false
  if (observer !== undefined) {
    if (!Number.isFinite(observer.latitude) || !Number.isFinite(observer.longitude)) return false
    return savedTransitSiteMatchesObserver(meta.savedSite, observer.latitude, observer.longitude, observer.altitudeM)
  }
  return meta.savedAtCurrentSite !== false
}

export function satelliteTransitAlertWindow(event: AstronomyCalendarEvent): SatelliteAlertWindow | undefined {
  if (!isSatelliteTransitKind(event.kind)) return undefined
  if (!Number.isFinite(event.at)) return undefined
  const meta = event.satelliteTransit
  const peakMs = Math.round(event.at)
  const ingress = meta !== undefined ? meta.ingressAt : undefined
  const egress = meta !== undefined ? meta.egressAt : undefined
  const durationSec = meta !== undefined && typeof meta.durationSec === 'number' && Number.isFinite(meta.durationSec)
    ? meta.durationSec : (typeof event.satDurationSec === 'number' && Number.isFinite(event.satDurationSec) ? event.satDurationSec : 0)
  const fallbackHalf = Math.max(500, Math.round(durationSec * 1000 / 2))
  let startMs = typeof ingress === 'number' && Number.isFinite(ingress) ? Math.round(ingress) : peakMs - fallbackHalf
  let endMs = typeof egress === 'number' && Number.isFinite(egress) ? Math.round(egress) : peakMs + fallbackHalf
  if (event.satStartAt !== undefined && Number.isFinite(event.satStartAt) && typeof ingress !== 'number') {
    startMs = Math.min(startMs, Math.round(event.satStartAt))
  }
  if (event.satEndAt !== undefined && Number.isFinite(event.satEndAt) && typeof egress !== 'number') {
    endMs = Math.max(endMs, Math.round(event.satEndAt))
  }
  if (endMs < peakMs) endMs = peakMs
  if (startMs > peakMs) startMs = peakMs
  return { startMs: startMs, endMs: endMs, peakMs: peakMs, satelliteId: eventSatelliteId(event) }
}

export function satellitePassAlertWindow(event: AstronomyCalendarEvent): SatelliteAlertWindow | undefined {
  if (event.kind !== 'satellite-pass' || !Number.isFinite(event.at)) return undefined
  const peakMs = Math.round(event.at)
  const startMs = typeof event.satStartAt === 'number' && Number.isFinite(event.satStartAt)
    ? Math.round(event.satStartAt) : peakMs
  const endMs = typeof event.satEndAt === 'number' && Number.isFinite(event.satEndAt)
    ? Math.round(event.satEndAt) : peakMs + 5 * 60 * 1000
  return { startMs: startMs, endMs: endMs, peakMs: peakMs, satelliteId: eventSatelliteId(event) }
}

export function satelliteTransitCoversPass(transit: AstronomyCalendarEvent,
  pass: AstronomyCalendarEvent, toleranceMs: number = SATELLITE_ALERT_PRIORITY_TOLERANCE_MS): boolean {
  if (!isSatelliteTransitKind(transit.kind) || pass.kind !== 'satellite-pass') return false
  const transitId = eventSatelliteId(transit)
  const passId = eventSatelliteId(pass)
  if (transitId.length === 0 || passId.length === 0 || transitId !== passId) return false
  const passWindow = satellitePassAlertWindow(pass)
  if (passWindow === undefined) return false
  return transit.at >= passWindow.startMs - toleranceMs && transit.at <= passWindow.endMs + toleranceMs
}

export function applySatelliteAlertPriority(events: AstronomyCalendarEvent[],
  observer?: SatelliteAlertObserver, nowMs: number = Date.now()): AstronomyCalendarEvent[] {
  const eligibleTransits: AstronomyCalendarEvent[] = []
  const seenTransit: Set<string> = new Set<string>()
  for (let i = 0; i < events.length; i++) {
    const event = events[i]
    if (event === undefined || event === null) continue
    if (!isSatelliteTransitKind(event.kind)) continue
    if (!isLocalSatelliteTransitAlertEligible(event, observer)) continue
    const window = satelliteTransitAlertWindow(event)
    if (window === undefined || window.endMs <= nowMs) continue
    const key = event.id.trim().length > 0 ? event.id : `${event.kind}:${window.satelliteId}:${window.peakMs}`
    if (seenTransit.has(key)) continue
    seenTransit.add(key)
    eligibleTransits.push(event)
  }
  const out: AstronomyCalendarEvent[] = []
  for (let i = 0; i < events.length; i++) {
    const event = events[i]
    if (event === undefined || event === null) continue
    if (isSatelliteTransitKind(event.kind)) {
      if (!isLocalSatelliteTransitAlertEligible(event, observer)) continue
      const window = satelliteTransitAlertWindow(event)
      if (window === undefined || window.endMs <= nowMs) continue
      const key = event.id.trim().length > 0 ? event.id : `${event.kind}:${window.satelliteId}:${window.peakMs}`
      // Keep only the first occurrence of each physical transit id.
      let first = true
      for (let j = 0; j < out.length; j++) {
        if (out[j].id === event.id && isSatelliteTransitKind(out[j].kind)) {
          first = false
          break
        }
      }
      if (first || !seenTransit.has(key)) {
        out.push(event)
        seenTransit.add(key)
      }
      continue
    }
    if (event.kind === 'satellite-pass') {
      let covered = false
      for (let t = 0; t < eligibleTransits.length; t++) {
        if (satelliteTransitCoversPass(eligibleTransits[t], event)) {
          covered = true
          break
        }
      }
      if (covered) continue
    }
    out.push(event)
  }
  return out
}

// Unified in-app alert selection: qualifying local-visible transits override same-satellite
// passes; dismissed transits still suppress covered passes until they expire. When no
// qualifying transit exists, the original satellite-pass popup remains unchanged.
export function pickUpcomingSatelliteAlert(events: AstronomyCalendarEvent[], nowMs: number,
  dismissedId: string, liveViewEventId: string, windowMs: number = 30 * 60 * 1000,
  observer?: SatelliteAlertObserver): AstronomyCalendarEvent | undefined {
  const qualifyingTransits: AstronomyCalendarEvent[] = []
  const seenTransit: Set<string> = new Set<string>()
  for (let i = 0; i < events.length; i++) {
    const ev = events[i]
    if (ev === undefined || ev === null || !isSatelliteTransitKind(ev.kind)) continue
    if (!isLocalSatelliteTransitAlertEligible(ev, observer)) continue
    const window = satelliteTransitAlertWindow(ev)
    if (window === undefined || window.endMs <= nowMs) continue
    const key = ev.id.trim().length > 0 ? ev.id : `${ev.kind}:${window.satelliteId}:${window.peakMs}`
    if (seenTransit.has(key)) continue
    seenTransit.add(key)
    qualifyingTransits.push(ev)
  }
  let soonest: AstronomyCalendarEvent | undefined = undefined
  let soonestStart = 0
  let soonestIsTransit = false
  for (let i = 0; i < events.length; i++) {
    const ev = events[i]
    if (ev === undefined || ev === null) continue
    if (ev.kind === 'satellite-pass') {
      let covered = false
      for (let t = 0; t < qualifyingTransits.length; t++) {
        if (satelliteTransitCoversPass(qualifyingTransits[t], ev)) {
          covered = true
          break
        }
      }
      if (covered) continue
      const window = satellitePassAlertWindow(ev)
      if (window === undefined) continue
      if (window.endMs <= nowMs) continue
      if (window.startMs - nowMs > windowMs) continue
      if (ev.id === dismissedId && liveViewEventId !== ev.id) continue
      if (soonest === undefined || window.startMs < soonestStart) {
        soonest = ev
        soonestStart = window.startMs
        soonestIsTransit = false
      }
    } else if (isSatelliteTransitKind(ev.kind)) {
      if (!isLocalSatelliteTransitAlertEligible(ev, observer)) continue
      const window = satelliteTransitAlertWindow(ev)
      if (window === undefined || window.endMs <= nowMs) continue
      if (window.peakMs - nowMs > windowMs) continue
      if (ev.id === dismissedId) continue
      if (soonest === undefined || window.startMs < soonestStart ||
        (window.startMs === soonestStart && !soonestIsTransit)) {
        soonest = ev
        soonestStart = window.startMs
        soonestIsTransit = true
      }
    }
  }
  return soonest
}

export function satelliteAlertEndMs(event: AstronomyCalendarEvent | undefined): number {
  if (event === undefined) return 0
  if (isSatelliteTransitKind(event.kind)) {
    const window = satelliteTransitAlertWindow(event)
    return window !== undefined ? window.endMs : event.at
  }
  if (event.kind === 'satellite-pass') {
    const window = satellitePassAlertWindow(event)
    return window !== undefined ? window.endMs : event.at
  }
  return event.at
}
