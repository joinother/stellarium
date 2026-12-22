// 统一事件查看请求（纯派生层）：所有“查看/模拟”入口先转成 OccultationViewRequest，
// 由宿主单一执行器统一处理时间、地点、对象选择、视场、卫星轨迹和落地横幅。
// 不读写 store，不依赖 ArkUI/NAPI。
import { EclipseItem, PlanetaryTransitItem, SatelliteTransitItem, OccultationForecastItem } from '../../pages/StellariumTypes'
import {
  OccultationEvent,
  OccultationEventSource,
  OccultationJumpPhase,
  OccultationJumpPlan,
  occultationEventFromEclipse,
  occultationEventFromForecast,
  occultationEventFromPlanetaryTransit,
  occultationEventFromSatelliteTransit,
  occultationJumpJd,
  occultationJumpPlan,
  occultationJumpPlanForEvent
} from './occultationEvents'

export type OccultationViewSiteMode = 'stay' | 'event-best' | 'map-point'

export interface OccultationViewRequest {
  eventId: string
  eventKind: string
  eventTitle: string
  phase: OccultationJumpPhase
  jd: number
  siteMode: OccultationViewSiteMode
  latitude: number
  longitude: number
  altitudeM: number
  placeLabel: string
  target: string
  selectType: string
  selectId: string
  fovDeg: number
  isSolar: boolean
  satelliteTrajectory: boolean
  restoreLocationOnExit: boolean
  bannerTitle: string
}

interface OccultationViewOverrides {
  phase?: OccultationJumpPhase
  jd?: number
  siteMode?: OccultationViewSiteMode
  latitude?: number
  longitude?: number
  altitudeM?: number
  placeLabel?: string
  satelliteTrajectory?: boolean
  bannerTitle?: string
}

function bannerTitleFor(eventTitle: string, placeLabel: string, moving: boolean): string {
  if (moving && placeLabel.length > 0 && eventTitle.length > 0) return eventTitle + ' · ' + placeLabel
  if (eventTitle.length > 0) return eventTitle
  return placeLabel
}

function cleanPhase(phase: string | undefined, fallback: OccultationJumpPhase): OccultationJumpPhase {
  if (phase === 'start' || phase === 'max' || phase === 'end') return phase
  return fallback
}

function isSatelliteKind(kind: string): boolean {
  return kind === 'satellite-solar-transit' || kind === 'satellite-lunar-transit' ||
    kind === 'satellite-planet-transit'
}

function requestFromPlan(event: OccultationEvent, plan: OccultationJumpPlan, jd: number,
  overrides?: OccultationViewOverrides): OccultationViewRequest | undefined {
  if (!plan.valid || !Number.isFinite(jd) || jd <= 0) return undefined
  const phase = cleanPhase(overrides?.phase, 'max')
  const satellite = overrides?.satelliteTrajectory !== undefined
    ? overrides.satelliteTrajectory : isSatelliteKind(event.kind)
  const defaultSite: OccultationViewSiteMode = plan.moveObserver ? 'event-best' : 'stay'
  const siteMode = overrides?.siteMode !== undefined ? overrides.siteMode : defaultSite
  const moving = siteMode !== 'stay'
  const lat = overrides?.latitude !== undefined ? overrides.latitude : plan.latitude
  const lon = overrides?.longitude !== undefined ? overrides.longitude : plan.longitude
  const placeLabel = overrides?.placeLabel !== undefined ? overrides.placeLabel
    : (moving ? plan.placeLabel : '')
  const altitudeM = overrides?.altitudeM !== undefined ? overrides.altitudeM : plan.altitudeM
  const target = plan.target
  const title = bannerTitleFor(event.title.length > 0 ? event.title : plan.label, placeLabel, moving)
  return {
    eventId: event.id,
    eventKind: event.kind,
    eventTitle: event.title.length > 0 ? event.title : plan.label,
    phase: phase,
    jd: jd,
    siteMode: siteMode,
    latitude: lat,
    longitude: lon,
    altitudeM: altitudeM,
    placeLabel: placeLabel,
    target: target,
    selectType: plan.selectType,
    selectId: plan.selectId,
    fovDeg: plan.fovDeg,
    isSolar: plan.isSolar,
    satelliteTrajectory: satellite,
    restoreLocationOnExit: moving,
    bannerTitle: overrides?.bannerTitle !== undefined ? overrides.bannerTitle : title
  }
}

function viewFromEvent(event: OccultationEvent, localOnly: boolean,
  overrides?: OccultationViewOverrides, language: string = 'zh'): OccultationViewRequest | undefined {
  const plan = occultationJumpPlanForEvent(event, localOnly, language)
  if (!plan.valid) return undefined
  const phase = cleanPhase(overrides?.phase, 'max')
  const jd = overrides?.jd !== undefined ? overrides.jd : occultationJumpJd(plan, phase)
  return requestFromPlan(event, plan, jd, overrides)
}

export function occultationViewFromEclipse(e: EclipseItem, localOnly: boolean,
  label: string): OccultationViewRequest | undefined {
  const plan = occultationJumpPlan(e, localOnly, label)
  if (!plan.valid) return undefined
  const event = occultationEventFromEclipse(e, 'zh')
  return requestFromPlan(event, plan, plan.jd, { phase: 'max' })
}

export function occultationViewFromPlanetaryTransit(item: PlanetaryTransitItem, localOnly: boolean = false,
  phase: string = 'max'): OccultationViewRequest | undefined {
  const event = occultationEventFromPlanetaryTransit(item, 'zh')
  return viewFromEvent(event, localOnly, { phase: cleanPhase(phase, 'max') }, 'zh')
}

export function occultationViewFromForecast(item: OccultationForecastItem, localOnly: boolean,
  phase: string = 'start', sourceOverride?: OccultationEventSource,
  language: string = 'zh'): OccultationViewRequest | undefined {
  const event = occultationEventFromForecast(item, language, sourceOverride)
  return viewFromEvent(event, localOnly, { phase: cleanPhase(phase, 'start') }, language)
}

export interface OccultationSatelliteViewSite {
  latitude: number
  longitude: number
  altitudeM?: number
  placeLabel?: string
}

export function occultationViewFromSatellite(item: SatelliteTransitItem, localOnly: boolean,
  currentLatitude: number, currentLongitude: number,
  language: string = 'zh', currentAltitudeM: number = 0,
  savedSite?: OccultationSatelliteViewSite): OccultationViewRequest | undefined {
  const event = occultationEventFromSatelliteTransit(item, language)
  const plan = occultationJumpPlanForEvent(event, localOnly, language)
  if (!plan.valid) return undefined
  const moving = plan.moveObserver
  let lat = moving ? plan.latitude : currentLatitude
  let lon = moving ? plan.longitude : currentLongitude
  let altitudeM = moving ? plan.altitudeM : (Number.isFinite(currentAltitudeM) ? Math.max(0, currentAltitudeM) : 0)
  let placeLabel = moving ? plan.placeLabel : ''
  if (!moving && savedSite !== undefined) {
    const siteLat = savedSite.latitude
    const siteLon = savedSite.longitude
    if (Number.isFinite(siteLat) && Number.isFinite(siteLon) && siteLat >= -90 && siteLat <= 90 &&
      siteLon >= -180 && siteLon <= 180) {
      lat = siteLat
      lon = siteLon
      if (typeof savedSite.altitudeM === 'number' && Number.isFinite(savedSite.altitudeM)) {
        altitudeM = Math.max(0, savedSite.altitudeM)
      }
      if (savedSite.placeLabel !== undefined && savedSite.placeLabel.length > 0) {
        placeLabel = savedSite.placeLabel
      }
    }
  }
  // When the saved site differs from the current observer, recompute local maxJd
  // upstream (controller) and pass the latest item; here the exact time is used.
  const request = requestFromPlan(event, plan, plan.jd, {
    phase: 'max',
    siteMode: moving ? 'event-best' : 'stay',
    latitude: Number.isFinite(lat) ? lat : plan.latitude,
    longitude: Number.isFinite(lon) ? lon : plan.longitude,
    altitudeM: altitudeM,
    placeLabel: placeLabel,
    satelliteTrajectory: true
  })
  return request
}

// Saved-condition / calendar transit preview: explicitly choose the saved site and exact
// local transit epoch (latest OEM/TLE computed by the caller) without moving to the corridor.
export function occultationViewForSavedTransit(item: SatelliteTransitItem,
  site: OccultationSatelliteViewSite, language: string = 'zh', exactJd: number = 0,
  placeLabel: string = ''): OccultationViewRequest | undefined {
  const event = occultationEventFromSatelliteTransit(item, language)
  const plan = occultationJumpPlanForEvent(event, true, language)
  if (!plan.valid) return undefined
  if (!Number.isFinite(site.latitude) || !Number.isFinite(site.longitude) ||
    site.latitude < -90 || site.latitude > 90 || site.longitude < -180 || site.longitude > 180) return undefined
  const eventJd = typeof event.maxJd === 'number' && Number.isFinite(event.maxJd) && event.maxJd > 0
    ? event.maxJd : event.jdUtc
  const jd = Number.isFinite(exactJd) && exactJd > 0 ? exactJd : eventJd
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const rawLabel = placeLabel.trim().length > 0 ? placeLabel.trim()
    : ((site.placeLabel ?? '').trim().length > 0 ? (site.placeLabel ?? '').trim()
      : (language.toLowerCase().startsWith('zh') ? '保存地点' : 'Saved site'))
  const altitudeM = typeof site.altitudeM === 'number' && Number.isFinite(site.altitudeM)
    ? Math.max(0, site.altitudeM) : 0
  return requestFromPlan(event, plan, jd, {
    phase: 'max',
    siteMode: 'map-point',
    latitude: site.latitude,
    longitude: site.longitude,
    altitudeM: altitudeM,
    placeLabel: rawLabel,
    satelliteTrajectory: true,
    bannerTitle: bannerTitleFor(event.title, rawLabel, true)
  })
}

// 面板地图“模拟此地观测”统一入口：与事件查看共用时间过渡 + 点选地点，卫星显示轨迹。
// targetJd 非 0 时用于日月食/行星凌日地图选中的具体接触阶段时刻。
export function occultationViewFromMapSelection(event: OccultationEvent, latitude: number, longitude: number,
  placeLabel: string, language: string = 'zh', targetJd: number = 0): OccultationViewRequest | undefined {
  const plan = occultationJumpPlanForEvent(event, true, language)
  if (!plan.valid) return undefined
  const satellite = isSatelliteKind(event.kind)
  const requestedJd = Number.isFinite(targetJd) && targetJd > 0 ? targetJd : 0
  const jd = requestedJd > 0 ? requestedJd
    : (satellite ? plan.jd : (plan.startJd > 0 ? plan.startJd : plan.jd))
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const target = plan.selectName.length > 0 ? plan.selectName : plan.target
  const safePlace = placeLabel.trim()
  return {
    eventId: event.id,
    eventKind: event.kind,
    eventTitle: event.title,
    phase: 'max',
    jd: jd,
    siteMode: 'map-point',
    latitude: latitude,
    longitude: longitude,
    altitudeM: 0,
    placeLabel: safePlace,
    target: target,
    selectType: plan.selectType,
    selectId: plan.selectId,
    fovDeg: plan.fovDeg,
    isSolar: plan.isSolar,
    satelliteTrajectory: satellite,
    restoreLocationOnExit: true,
    bannerTitle: bannerTitleFor(event.title, safePlace, true)
  }
}
