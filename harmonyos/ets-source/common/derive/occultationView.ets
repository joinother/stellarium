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

export type OccultationViewTimeMode = 'static' | 'animated'
export type OccultationViewSiteMode = 'stay' | 'event-best' | 'map-point'

export interface OccultationViewRequest {
  eventId: string
  eventKind: string
  eventTitle: string
  phase: OccultationJumpPhase
  jd: number
  timeMode: OccultationViewTimeMode
  preRollDays: number
  siteMode: OccultationViewSiteMode
  latitude: number
  longitude: number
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
  timeMode?: OccultationViewTimeMode
  siteMode?: OccultationViewSiteMode
  latitude?: number
  longitude?: number
  placeLabel?: string
  satelliteTrajectory?: boolean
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
  timeMode: OccultationViewTimeMode, overrides?: OccultationViewOverrides): OccultationViewRequest | undefined {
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
  const target = plan.target
  return {
    eventId: event.id,
    eventKind: event.kind,
    eventTitle: event.title.length > 0 ? event.title : plan.label,
    phase: phase,
    jd: jd,
    timeMode: timeMode,
    preRollDays: plan.preRollDays,
    siteMode: siteMode,
    latitude: lat,
    longitude: lon,
    placeLabel: placeLabel,
    target: target,
    selectType: plan.selectType,
    selectId: plan.selectId,
    fovDeg: plan.fovDeg,
    isSolar: plan.isSolar,
    satelliteTrajectory: satellite,
    restoreLocationOnExit: moving,
    bannerTitle: bannerTitleFor(event.title.length > 0 ? event.title : plan.label, placeLabel, moving)
  }
}

function viewFromEvent(event: OccultationEvent, localOnly: boolean, timeMode: OccultationViewTimeMode,
  overrides?: OccultationViewOverrides, language: string = 'zh'): OccultationViewRequest | undefined {
  const plan = occultationJumpPlanForEvent(event, localOnly, language)
  if (!plan.valid) return undefined
  const phase = cleanPhase(overrides?.phase, 'max')
  const jd = overrides?.jd !== undefined ? overrides.jd : occultationJumpJd(plan, phase)
  return requestFromPlan(event, plan, jd, timeMode, overrides)
}

export function occultationViewFromEclipse(e: EclipseItem, localOnly: boolean, label: string,
  timeMode: OccultationViewTimeMode = 'animated'): OccultationViewRequest | undefined {
  const plan = occultationJumpPlan(e, localOnly, label)
  if (!plan.valid) return undefined
  const event = occultationEventFromEclipse(e, 'zh')
  return requestFromPlan(event, plan, plan.jd, timeMode, { phase: 'max' })
}

export function occultationViewFromPlanetaryTransit(item: PlanetaryTransitItem, localOnly: boolean = false,
  phase: string = 'max'): OccultationViewRequest | undefined {
  const event = occultationEventFromPlanetaryTransit(item, 'zh')
  return viewFromEvent(event, localOnly, 'animated', { phase: cleanPhase(phase, 'max') }, 'zh')
}

export function occultationViewFromForecast(item: OccultationForecastItem, localOnly: boolean,
  phase: string = 'start', sourceOverride?: OccultationEventSource,
  language: string = 'zh'): OccultationViewRequest | undefined {
  const event = occultationEventFromForecast(item, language, sourceOverride)
  return viewFromEvent(event, localOnly, 'animated', { phase: cleanPhase(phase, 'start') }, language)
}

export function occultationViewFromSatellite(item: SatelliteTransitItem, localOnly: boolean,
  currentLatitude: number, currentLongitude: number,
  language: string = 'zh'): OccultationViewRequest | undefined {
  const event = occultationEventFromSatelliteTransit(item, language)
  const plan = occultationJumpPlanForEvent(event, localOnly, language)
  if (!plan.valid) return undefined
  const moving = plan.moveObserver
  const lat = moving ? plan.latitude : currentLatitude
  const lon = moving ? plan.longitude : currentLongitude
  const request = requestFromPlan(event, plan, plan.jd, 'static', {
    phase: 'max',
    siteMode: moving ? 'event-best' : 'stay',
    latitude: Number.isFinite(lat) ? lat : plan.latitude,
    longitude: Number.isFinite(lon) ? lon : plan.longitude,
    placeLabel: moving ? plan.placeLabel : '',
    satelliteTrajectory: true
  })
  return request
}

// 面板地图“模拟此地观测”统一入口：静态事件时刻 + 点选地点，卫星显示轨迹。
export function occultationViewFromMapSelection(event: OccultationEvent, latitude: number, longitude: number,
  placeLabel: string, language: string = 'zh'): OccultationViewRequest | undefined {
  const plan = occultationJumpPlanForEvent(event, true, language)
  if (!plan.valid) return undefined
  const satellite = isSatelliteKind(event.kind)
  const jd = satellite ? plan.jd : (plan.startJd > 0 ? plan.startJd : plan.jd)
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const target = plan.selectName.length > 0 ? plan.selectName : plan.target
  const safePlace = placeLabel.trim()
  return {
    eventId: event.id,
    eventKind: event.kind,
    eventTitle: event.title,
    phase: satellite ? 'max' : 'start',
    jd: jd,
    timeMode: 'static',
    preRollDays: plan.preRollDays,
    siteMode: 'map-point',
    latitude: latitude,
    longitude: longitude,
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

// 日月食地图“模拟此地食相/食甚”静态请求。
export function occultationViewFromEclipseMap(latitude: number, longitude: number, placeLabel: string,
  jd: number, target: string, isSolar: boolean): OccultationViewRequest | undefined {
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const safePlace = placeLabel.trim()
  return {
    eventId: '',
    eventKind: isSolar ? 'solar-eclipse' : 'lunar-eclipse',
    eventTitle: safePlace.length > 0 ? safePlace : (isSolar ? 'Solar Eclipse' : 'Lunar Eclipse'),
    phase: 'max',
    jd: jd,
    timeMode: 'static',
    preRollDays: 0,
    siteMode: 'map-point',
    latitude: latitude,
    longitude: longitude,
    placeLabel: safePlace,
    target: target,
    selectType: 'Planet',
    selectId: target,
    fovDeg: isSolar ? 4.5 : 2.6,
    isSolar: isSolar,
    satelliteTrajectory: false,
    restoreLocationOnExit: true,
    bannerTitle: bannerTitleFor(safePlace, safePlace, false)
  }
}

// 兼容旧控制器 hook 参数（日月食/掩星/行星凌日查看）。
export function occultationViewFromLegacyParams(jd: number, label: string, target: string, isSolar: boolean,
  moveObserver: boolean, latitude: number, longitude: number, placeLabel: string,
  preRollDays: number = 1.0, selectType: string = '', selectId: string = '',
  fovDeg: number = 0): OccultationViewRequest | undefined {
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const moving = moveObserver
  const safePlace = placeLabel.trim()
  const satellite = selectType === 'Satellite'
  return {
    eventId: '',
    eventKind: satellite ? 'satellite-solar-transit' : (isSolar ? 'solar-eclipse' : 'lunar-eclipse'),
    eventTitle: label,
    phase: 'max',
    jd: jd,
    timeMode: 'animated',
    preRollDays: preRollDays,
    siteMode: moving ? 'event-best' : 'stay',
    latitude: latitude,
    longitude: longitude,
    placeLabel: moving ? safePlace : '',
    target: target,
    selectType: selectType,
    selectId: selectId,
    fovDeg: fovDeg > 0 ? fovDeg : (isSolar ? 4.5 : 2.6),
    isSolar: isSolar,
    satelliteTrajectory: satellite,
    restoreLocationOnExit: moving,
    bannerTitle: bannerTitleFor(label, safePlace, moving)
  }
}
