// 掩凌事件统一视图模型与纯派生助手（阶段 A 底座）。
//
// 现有日/月食仍由 AstroStore/AstroCalcController 的既有链路计算与缓存；本模块只提供
// 事件适配、查询过滤、跳转计划与地图图层描述，不读写 store、不发桥、不 import UI/NAPI。
// 后续卫星凌日/月掩/小行星掩星事件可直接复用同一模型。
import { EclipseItem, PlanetaryTransitItem, SatelliteTransitItem, OccultationForecastItem, OccultationGeoJsonPoint, OccultationBandGeometryRaw, OccultationContact, OccultationContactRole } from '../../pages/StellariumTypes'
import { AstronomyCalendarEvent, CalendarEclipseMapData } from '../../state/AstronomyCalendarEvent'
import { astroEclipseIsEarth, astroEclipseSubtype, astroEclipseTitle } from './astroEclipse'
import { localizedSatelliteDisplayName } from './satelliteNames'
import { occultationContact, occultationContactsOrUndefined } from './occultationContacts'
import { OCCULTATION_PREDICTOR_KIND_ASTEROID_STAR, OCCULTATION_PREDICTOR_KIND_LUNAR_PLANET, OCCULTATION_PREDICTOR_KIND_LUNAR_STAR, OCCULTATION_PREDICTOR_KIND_PLANET_SATELLITE, OCCULTATION_PREDICTOR_KIND_PLANET_STAR } from './occultationTaxonomy'

// 凌掩事件跳转采用小视场特写：太阳事件 4.5°，月亮/行星/掩星事件 2.6°。
export const OCCULTATION_SOLAR_VIEW_FOV_DEG: number = 4.5
export const OCCULTATION_LUNAR_VIEW_FOV_DEG: number = 2.6

export type OccultationEventKind =
  'solar-eclipse' | 'lunar-eclipse' | 'planetary-transit' |
  'satellite-solar-transit' | 'satellite-lunar-transit' | 'satellite-planet-transit' |
  'lunar-occultation' | 'lunar-planet-occultation' | 'planet-satellite-occultation' |
  'planet-star-occultation' | 'asteroid-occultation' | 'unknown-occultation'

export interface OccultationGeoPoint {
  latitude: number
  longitude: number
}

export interface OccultationEventSource {
  provider: string
  product: string
  version: string
  license: string
  attribution: string
}

export interface OccultationEventGeometry {
  kind: string
  hasGrid: boolean
  cols: number
  rows: number
  centralPath: Array<OccultationGeoPoint>
  centralNorth: Array<OccultationGeoPoint>
  centralSouth: Array<OccultationGeoPoint>
  greatest?: OccultationGeoPoint
  subLunarPoints: Array<OccultationGeoPoint>
}

export interface OccultationBandGeometry {
  centralPath: Array<OccultationGeoPoint>
  north: Array<OccultationGeoPoint>
  south: Array<OccultationGeoPoint>
  grazeNorth: Array<OccultationGeoPoint>
  grazeSouth: Array<OccultationGeoPoint>
  uncertaintyPolygon: Array<OccultationGeoPoint>
}

export interface OccultationEvent {
  id: string
  kind: OccultationEventKind
  subtype: string
  title: string
  jdUtc: number
  observerPlanet: string
  target: string
  occulter: string
  localVisible?: boolean
  magnitude?: number
  localMagnitude?: number
  localMax?: string
  localAltitude?: number
  bestPoint?: OccultationGeoPoint
  geometryAvailable: boolean
  geometry?: OccultationEventGeometry
  bands?: OccultationBandGeometry
  angularDiameterArcsec?: number
  durationSec?: number
  ingressJd?: number
  egressJd?: number
  maxJd?: number
  bestJd?: number
  contacts?: Array<OccultationContact>
  targetAngularDiameterArcsec?: number
  occulterAngularDiameterArcsec?: number
  tleAgeDays?: number
  propagationSource?: string
  oemAvailable?: boolean
  oemActive?: boolean
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
  rank?: number
  uncertaintyKm?: number
  dropMag?: number
  satelliteId?: string
  targetId?: string
  occulterId?: string
  supportsLocalRecompute: boolean
  source: OccultationEventSource
  revision: string
  confidence: string
  legacyKind: string
  legacyJd: number
  sourceKind?: string
  nearGraze?: boolean
  moonIllumination?: number
  separationArcsec?: number
  targetAltitudeDeg?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  contactPaDeg?: number
  skyTrackPositionAngleDeg?: number
  skyOffsetPositionAngleDeg?: number
  minimumSeparationDeg?: number
  observerAltitudeM?: number
  observerLatitude?: number
  observerLongitude?: number
  oemCatalogEpoch?: number
  dataEpoch?: string
  subLunarLatDeg?: number
  subLunarLonDeg?: number
  subTargetLatDeg?: number
  subTargetLonDeg?: number
  subSolarLatDeg?: number
  subSolarLonDeg?: number
}

export interface OccultationEventQuery {
  fromJd?: number
  toJd?: number
  kinds?: Array<string>
  observerPlanet?: string
  localVisibleOnly?: boolean
  limit?: number
  latitude?: number
  longitude?: number
  altKm?: number
  travelRadiusKm?: number
  satellites?: Array<string>
  targets?: Array<string>
}

export interface OccultationNativeEclipseQuery {
  supported: boolean
  requestKind: string
  months: number
  jd: number
  unsupportedKinds: Array<string>
}

export type OccultationJumpPhase = 'start' | 'end' | 'max'

export interface OccultationJumpPlan {
  valid: boolean
  jd: number
  startJd: number
  endJd: number
  label: string
  target: string
  isSolar: boolean
  moveObserver: boolean
  latitude: number
  longitude: number
  altitudeM: number
  placeLabel: string
  fovDeg: number
  selectType: string
  selectId: string
  selectName: string
}

function eclipseSource(): OccultationEventSource {
  return {
    provider: 'stellar-local-ephemeris',
    product: 'Stellarium solar/lunar eclipse',
    version: 'ohos',
    license: 'local-calculation',
    attribution: 'Stellarium'
  }
}

function transitSource(): OccultationEventSource {
  return {
    provider: 'stellar-local-ephemeris',
    product: 'Stellarium planetary transit',
    version: 'ohos',
    license: 'local-calculation',
    attribution: 'Stellarium'
  }
}

export function occultationUtcToken(jd: number): string {
  if (!Number.isFinite(jd) || jd <= 0) return '0'
  const ms = (jd - 2440587.5) * 86400000
  if (!Number.isFinite(ms)) return '0'
  try {
    const iso = new Date(ms).toISOString()
    return iso.replace(/-/g, '').replace(/:/g, '').replace(/\.\d{3}Z$/, 'Z')
  } catch (_err) {
    return '0'
  }
}

export function occultationJdFromId(id: string): number {
  const match = /^occl:[^:]+:[^:]+:[^:]+:(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(id.trim())
  if (match === null) return NaN
  const year = Number(match[1])
  const month = Number(match[2]) - 1
  const day = Number(match[3])
  const hour = Number(match[4])
  const minute = Number(match[5])
  const second = Number(match[6])
  const ms = Date.UTC(year, month, day, hour, minute, second)
  if (!Number.isFinite(ms)) return NaN
  return ms / 86400000 + 2440587.5
}

export function occultationEclipseId(e: EclipseItem): string {
  const jd = e.jd ?? 0
  const isSolar = e.kind !== 'lunar'
  const kind = isSolar ? 'solar-eclipse' : 'lunar-eclipse'
  const targetKey = isSolar ? 'sun' : 'moon'
  const earth = astroEclipseIsEarth(e)
  const occulterKey = earth ? (isSolar ? 'moon' : 'earth-shadow') :
    ((e.observerPlanet ?? 'earth').trim().toLowerCase().replace(/\s+/g, '-') || 'earth')
  return 'occl:' + kind + ':' + targetKey + ':' + occulterKey + ':' + occultationUtcToken(jd)
}

export function occultationEventFromEclipse(e: EclipseItem, language: string = 'zh'): OccultationEvent {
  const jd = e.jd ?? 0
  const isSolar = e.kind !== 'lunar'
  const earth = astroEclipseIsEarth(e)
  const target = isSolar ? 'Sun' : 'Moon'
  const occulter = isSolar ? 'Moon' : 'Earth shadow'
  const observerPlanet = e.observerPlanet !== undefined && e.observerPlanet.length > 0 ? e.observerPlanet : 'Earth'
  const localVisible = isSolar
    ? e.localVisible === true
    : (e.visibility !== undefined && e.visibility !== '不可见')
  let bestPoint: OccultationGeoPoint | undefined = undefined
  if (earth && isSolar && e.centralLat !== undefined && e.centralLng !== undefined &&
    Number.isFinite(e.centralLat) && Number.isFinite(e.centralLng) &&
    e.centralLat >= -90 && e.centralLat <= 90 && e.centralLng >= -180 && e.centralLng <= 180) {
    bestPoint = { latitude: e.centralLat, longitude: e.centralLng }
  }
  const subtype = astroEclipseSubtype(e)
  const contacts: Array<OccultationContact> = []
  if (isSolar) {
    const c1 = occultationContact('exteriorIngress', e.firstContactJd)
    const c2 = occultationContact('interiorIngress', e.secondContactJd)
    const greatest = occultationContact('greatest', e.greatestJd ?? e.jd, e.localVisible === true)
    const c3 = occultationContact('interiorEgress', e.thirdContactJd)
    const c4 = occultationContact('exteriorEgress', e.lastContactJd)
    if (c1 !== undefined) contacts.push(c1)
    if (c2 !== undefined) contacts.push(c2)
    if (greatest !== undefined) contacts.push(greatest)
    if (c3 !== undefined) contacts.push(c3)
    if (c4 !== undefined) contacts.push(c4)
  } else {
    const p1 = occultationContact('penumbralStart', e.penumbralStartJd)
    const u1 = occultationContact('exteriorIngress', e.firstContactJd)
    const u2 = occultationContact('interiorIngress', e.secondContactJd)
    const greatest = occultationContact('greatest', e.greatestJd ?? e.jd)
    const u3 = occultationContact('interiorEgress', e.thirdContactJd)
    const u4 = occultationContact('exteriorEgress', e.lastContactJd)
    const p4 = occultationContact('penumbralEnd', e.penumbralEndJd)
    if (p1 !== undefined) contacts.push(p1)
    if (u1 !== undefined) contacts.push(u1)
    if (u2 !== undefined) contacts.push(u2)
    if (greatest !== undefined) contacts.push(greatest)
    if (u3 !== undefined) contacts.push(u3)
    if (u4 !== undefined) contacts.push(u4)
    if (p4 !== undefined) contacts.push(p4)
  }
  const sortedContacts = occultationContactsOrUndefined(contacts)
  const event: OccultationEvent = {
    id: occultationEclipseId(e),
    kind: isSolar ? 'solar-eclipse' : 'lunar-eclipse',
    subtype: subtype,
    title: astroEclipseTitle(e, language),
    jdUtc: jd,
    observerPlanet: observerPlanet,
    target: target,
    occulter: occulter,
    localVisible: localVisible,
    magnitude: e.magnitude,
    localMagnitude: e.localMagnitude,
    localMax: e.localMax,
    localAltitude: isSolar ? e.localSunAltitude : e.localMoonAltitude,
    geometryAvailable: false,
    supportsLocalRecompute: earth && Number.isFinite(jd) && jd > 0,
    source: eclipseSource(),
    revision: 'local|' + (Number.isFinite(jd) ? jd.toFixed(6) : '0'),
    confidence: earth ? 'high' : 'medium',
    legacyKind: isSolar ? 'solar' : 'lunar',
    legacyJd: jd
  }
  if (bestPoint !== undefined) event.bestPoint = bestPoint
  if (sortedContacts !== undefined) event.contacts = sortedContacts
  return event
}

function planetaryTransitSearchId(planet: string): string {
  const clean = planet.trim()
  const lower = clean.toLowerCase()
  if (lower === 'mercury' || clean === '水星') return 'Mercury'
  if (lower === 'venus' || clean === '金星') return 'Venus'
  if (lower === 'earth' || clean === '地球') return 'Earth'
  if (lower === 'mars' || clean === '火星') return 'Mars'
  if (lower === 'jupiter' || clean === '木星') return 'Jupiter'
  if (lower === 'saturn' || clean === '土星') return 'Saturn'
  if (lower === 'uranus' || clean === '天王星') return 'Uranus'
  if (lower === 'neptune' || clean === '海王星') return 'Neptune'
  return clean
}

export function occultationEventFromPlanetaryTransit(t: PlanetaryTransitItem, language: string = 'zh'): OccultationEvent {
  const jd = t.jd ?? 0
  const zh = language.toLowerCase().startsWith('zh')
  const planet = t.planet !== undefined && t.planet.length > 0 ? t.planet : (zh ? '行星' : 'Planet')
  const observerPlanet = t.observerPlanet !== undefined && t.observerPlanet.length > 0 ? t.observerPlanet : 'Earth'
  const token = occultationUtcToken(jd)
  const searchId = planetaryTransitSearchId(planet)
  const key = searchId.trim().toLowerCase().replace(/\s+/g, '-') || 'planet'
  const firstJd = t.firstContactJd !== undefined && Number.isFinite(t.firstContactJd) && t.firstContactJd > 0
    ? t.firstContactJd : 0
  const lastJd = t.lastContactJd !== undefined && Number.isFinite(t.lastContactJd) && t.lastContactJd > 0
    ? t.lastContactJd : 0
  const contacts: Array<OccultationContact> = []
  const c1 = occultationContact('exteriorIngress', t.firstContactJd, t.firstContactVisible)
  const c2 = occultationContact('interiorIngress', t.secondContactJd, t.secondContactVisible)
  const greatest = occultationContact('greatest', t.middleJd ?? t.jd, t.middleVisible)
  const c3 = occultationContact('interiorEgress', t.thirdContactJd, t.thirdContactVisible)
  const c4 = occultationContact('exteriorEgress', t.lastContactJd, t.lastContactVisible)
  if (c1 !== undefined) contacts.push(c1)
  if (c2 !== undefined) contacts.push(c2)
  if (greatest !== undefined) contacts.push(greatest)
  if (c3 !== undefined) contacts.push(c3)
  if (c4 !== undefined) contacts.push(c4)
  const sortedContacts = occultationContactsOrUndefined(contacts)
  const eventId = (t.id ?? '').trim().length > 0 ? (t.id ?? '').trim()
    : 'occl:planetary-transit:sun:' + key + ':' + token
  const event: OccultationEvent = {
    id: eventId,
    kind: 'planetary-transit',
    subtype: '',
    title: zh ? (planet + '凌日') : (planet + ' transit'),
    jdUtc: jd,
    observerPlanet: observerPlanet,
    target: 'Sun',
    occulter: planet,
    occulterId: searchId,
    targetId: 'sun',
    localVisible: t.localVisible === true,
    magnitude: t.magnitude,
    localMax: t.middle,
    localAltitude: t.sunAltitude,
    durationSec: t.durationMin !== undefined && Number.isFinite(t.durationMin) ? t.durationMin * 60 : undefined,
    ingressJd: firstJd > 0 ? firstJd : undefined,
    egressJd: lastJd > 0 ? lastJd : undefined,
    maxJd: t.middleJd !== undefined && Number.isFinite(t.middleJd) && t.middleJd > 0 ? t.middleJd : jd,
    minimumSeparationDeg: t.minimumSeparation,
    skyOffsetPositionAngleDeg: t.skyOffsetPositionAngleDeg,
    skyTrackPositionAngleDeg: t.skyTrackPositionAngleDeg,
    targetAngularDiameterArcsec: t.targetAngularDiameterArcsec,
    occulterAngularDiameterArcsec: t.occulterAngularDiameterArcsec,
    subSolarLatDeg: t.subSolarLatDeg,
    subSolarLonDeg: t.subSolarLonDeg,
    geometryAvailable: false,
    supportsLocalRecompute: false,
    source: transitSource(),
    revision: 'local|' + (Number.isFinite(jd) ? jd.toFixed(6) : '0'),
    confidence: 'high',
    legacyKind: 'planetary-transit',
    legacyJd: jd
  }
  if (sortedContacts !== undefined) event.contacts = sortedContacts
  return event
}

export function occultationEventsFromEclipses(items: Array<EclipseItem>, language: string = 'zh'): Array<OccultationEvent> {
  const events: Array<OccultationEvent> = []
  for (let i = 0; i < items.length; i++) {
    events.push(occultationEventFromEclipse(items[i], language))
  }
  return events
}

export function occultationEventsFromPlanetaryTransits(items: Array<PlanetaryTransitItem>,
  language: string = 'zh'): Array<OccultationEvent> {
  const events: Array<OccultationEvent> = []
  for (let i = 0; i < items.length; i++) {
    events.push(occultationEventFromPlanetaryTransit(items[i], language))
  }
  return events
}

function occultationGeoPoints(raw: Array<Array<number>> | undefined): Array<OccultationGeoPoint> {
  const points: Array<OccultationGeoPoint> = []
  if (!Array.isArray(raw)) return points
  for (let i = 0; i < raw.length; i++) {
    const pt = raw[i]
    if (!Array.isArray(pt) || pt.length < 2) continue
    const latitude = Number(pt[0])
    const longitude = Number(pt[1])
    if (Number.isFinite(latitude) && Number.isFinite(longitude)) {
      points.push({ latitude: latitude, longitude: longitude })
    }
  }
  return points
}

export function occultationGeometryFromMap(data: CalendarEclipseMapData | undefined): OccultationEventGeometry {
  if (data === undefined) {
    return {
      kind: '',
      hasGrid: false,
      cols: 0,
      rows: 0,
      centralPath: [],
      centralNorth: [],
      centralSouth: [],
      subLunarPoints: []
    }
  }
  const centralPath = occultationGeoPoints(data.centralPath)
  const centralNorth = occultationGeoPoints(data.centralNorth)
  const centralSouth = occultationGeoPoints(data.centralSouth)
  const subLunarPoints = occultationGeoPoints(data.subLunarPoints)
  const hasBesselField = Array.isArray(data.besselSamples) && data.besselSamples.length > 0
  const cols = data.cols ?? (hasBesselField ? 360 : 0)
  const rows = data.rows ?? (hasBesselField ? 180 : 0)
  const geometry: OccultationEventGeometry = {
    kind: data.kind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse',
    hasGrid: (typeof data.grid === 'string' && data.grid.length > 0) || hasBesselField,
    cols: cols,
    rows: rows,
    centralPath: centralPath,
    centralNorth: centralNorth,
    centralSouth: centralSouth,
    subLunarPoints: subLunarPoints
  }
  if (data.kind === 'solar') {
    if (data.greatestLat !== undefined && data.greatestLon !== undefined &&
      Number.isFinite(data.greatestLat) && Number.isFinite(data.greatestLon)) {
      geometry.greatest = { latitude: data.greatestLat, longitude: data.greatestLon }
    } else if (centralPath.length > 0) {
      const mid = centralPath[Math.floor(centralPath.length / 2)]
      geometry.greatest = { latitude: mid.latitude, longitude: mid.longitude }
    }
  } else if (subLunarPoints.length > 0) {
    const mid = subLunarPoints[Math.floor(subLunarPoints.length / 2)]
    geometry.greatest = { latitude: mid.latitude, longitude: mid.longitude }
  }
  return geometry
}

export function occultationMapLayers(data: CalendarEclipseMapData | undefined): Array<string> {
  const layers: Array<string> = []
  if (data === undefined) return layers
  const geometry = occultationGeometryFromMap(data)
  if (data.kind === 'solar') {
    if (geometry.hasGrid && geometry.cols >= 8 && geometry.rows >= 4) {
      layers.push('partial-fill')
      layers.push('deep-partial-fill')
    }
    if (geometry.centralNorth.length >= 2 && geometry.centralSouth.length >= 2) {
      layers.push('umbra-corridor')
    } else if (geometry.centralPath.length >= 2) {
      layers.push('centerline')
    }
    if (geometry.greatest !== undefined) layers.push('greatest')
  } else {
    if (geometry.subLunarPoints.length > 0) {
      layers.push('lunar-visible')
      layers.push('lunar-full-visible')
      layers.push('lunar-sublunar')
    }
  }
  return layers
}

export function occultationEventWithGeometry(event: OccultationEvent,
  data: CalendarEclipseMapData | undefined): OccultationEvent {
  if (data === undefined) return event
  const geometry = occultationGeometryFromMap(data)
  const updated: OccultationEvent = {
    id: event.id,
    kind: event.kind,
    subtype: event.subtype,
    title: event.title,
    jdUtc: event.jdUtc,
    observerPlanet: event.observerPlanet,
    target: event.target,
    occulter: event.occulter,
    localVisible: event.localVisible,
    magnitude: event.magnitude,
    localMagnitude: event.localMagnitude,
    localMax: event.localMax,
    localAltitude: event.localAltitude,
    bestPoint: event.bestPoint,
    geometryAvailable: true,
    geometry: geometry,
    bands: event.bands,
    angularDiameterArcsec: event.angularDiameterArcsec,
    durationSec: event.durationSec,
    ingressJd: event.ingressJd,
    egressJd: event.egressJd,
    maxJd: event.maxJd,
    bestJd: event.bestJd,
    contacts: event.contacts,
    targetAngularDiameterArcsec: event.targetAngularDiameterArcsec,
    occulterAngularDiameterArcsec: event.occulterAngularDiameterArcsec,
    tleAgeDays: event.tleAgeDays,
    propagationSource: event.propagationSource,
    oemAvailable: event.oemAvailable,
    oemActive: event.oemActive,
    oemSource: event.oemSource,
    oemOriginator: event.oemOriginator,
    oemFrame: event.oemFrame,
    oemTimeSystem: event.oemTimeSystem,
    oemValidFromUtc: event.oemValidFromUtc,
    oemValidUntilUtc: event.oemValidUntilUtc,
    oemPoints: event.oemPoints,
    oemSegments: event.oemSegments,
    oemUserImported: event.oemUserImported,
    rank: event.rank,
    uncertaintyKm: event.uncertaintyKm,
    dropMag: event.dropMag,
    satelliteId: event.satelliteId,
    targetId: event.targetId,
    occulterId: event.occulterId,
    supportsLocalRecompute: event.supportsLocalRecompute,
    source: event.source,
    revision: event.revision,
    confidence: event.confidence,
    legacyKind: event.legacyKind,
    legacyJd: event.legacyJd,
    sourceKind: event.sourceKind,
    nearGraze: event.nearGraze,
    moonIllumination: event.moonIllumination,
    separationArcsec: event.separationArcsec,
    targetAltitudeDeg: event.targetAltitudeDeg,
    sunAltitudeDeg: event.sunAltitudeDeg,
    moonAltitudeDeg: event.moonAltitudeDeg,
    contactPaDeg: event.contactPaDeg,
    skyTrackPositionAngleDeg: event.skyTrackPositionAngleDeg,
    skyOffsetPositionAngleDeg: event.skyOffsetPositionAngleDeg,
    minimumSeparationDeg: event.minimumSeparationDeg,
    observerAltitudeM: event.observerAltitudeM,
    observerLatitude: event.observerLatitude,
    observerLongitude: event.observerLongitude,
    oemCatalogEpoch: event.oemCatalogEpoch,
    dataEpoch: event.dataEpoch,
    subLunarLatDeg: event.subLunarLatDeg,
    subLunarLonDeg: event.subLunarLonDeg,
    subTargetLatDeg: event.subTargetLatDeg,
    subTargetLonDeg: event.subTargetLonDeg,
    subSolarLatDeg: event.subSolarLatDeg,
    subSolarLonDeg: event.subSolarLonDeg
  }
  return updated
}

export function occultationEventFromCalendarMap(event: AstronomyCalendarEvent | undefined,
  data: CalendarEclipseMapData | undefined, language: string = 'zh'): OccultationEvent | undefined {
  if (event === undefined || !Number.isFinite(event.jd) || event.jd <= 0) return undefined
  const isSolar = data?.kind === 'solar' || event.kind === 'solar-eclipse'
  const kind: OccultationEventKind = isSolar ? 'solar-eclipse' : 'lunar-eclipse'
  const target = isSolar ? 'Sun' : 'Moon'
  const occulter = isSolar ? 'Moon' : 'Earth shadow'
  const geometry = data !== undefined ? occultationGeometryFromMap(data) : undefined
  const base: OccultationEvent = {
    id: 'occl:' + kind + ':' + (isSolar ? 'sun' : 'moon') + ':' +
      (isSolar ? 'moon' : 'earth-shadow') + ':' + occultationUtcToken(event.jd),
    kind: kind,
    subtype: event.subtype ?? '',
    title: event.title,
    jdUtc: event.jd,
    observerPlanet: 'Earth',
    target: target,
    occulter: occulter,
    localVisible: event.localVisible,
    geometryAvailable: data !== undefined,
    geometry: geometry,
    supportsLocalRecompute: true,
    source: eclipseSource(),
    revision: 'local|' + event.jd.toFixed(6),
    confidence: 'high',
    legacyKind: isSolar ? 'solar' : 'lunar',
    legacyJd: event.jd
  }
  if (geometry !== undefined && geometry.greatest !== undefined) base.bestPoint = geometry.greatest
  return base
}

export function occultationEventMatchesTypeFilter(event: OccultationEvent, typeFilter: number): boolean {
  if (typeFilter === 1) return event.subtype === 'total'
  if (typeFilter === 2) return event.subtype === 'annular'
  if (typeFilter === 3) return event.subtype === 'partial'
  if (typeFilter === 4) return event.subtype === 'penumbral'
  return true
}

export function occultationEclipseMatchesFilter(e: EclipseItem, typeFilter: number,
  localVisibleOnly: boolean): boolean {
  const event = occultationEventFromEclipse(e, 'zh')
  if (!occultationEventMatchesTypeFilter(event, typeFilter)) return false
  if (localVisibleOnly && event.localVisible !== true) return false
  return true
}

function kindListIncludes(kinds: Array<string> | undefined, name: string): boolean {
  if (kinds === undefined || kinds.length === 0) return false
  for (let i = 0; i < kinds.length; i++) {
    if (kinds[i].trim().toLowerCase() === name) return true
  }
  return false
}

export function queryOccultationEvents(events: Array<OccultationEvent>,
  query: OccultationEventQuery): Array<OccultationEvent> {
  const fromJd = query.fromJd !== undefined && Number.isFinite(query.fromJd) ? query.fromJd : 0
  const toJd = query.toJd !== undefined && Number.isFinite(query.toJd) ? query.toJd : 0
  const kinds: Array<string> = query.kinds !== undefined ? query.kinds : []
  const hasKinds = kinds.length > 0
  const observer = query.observerPlanet !== undefined ? query.observerPlanet.trim().toLowerCase() : ''
  const selected: Array<OccultationEvent> = []
  for (let i = 0; i < events.length; i++) {
    const event = events[i]
    if (fromJd > 0 && event.jdUtc < fromJd) continue
    if (toJd > 0 && event.jdUtc > toJd) continue
    if (hasKinds) {
      let matched = false
      for (let k = 0; k < kinds.length; k++) {
        const raw = kinds[k].trim().toLowerCase()
        const normalized = raw === 'solar' ? 'solar-eclipse' : (raw === 'lunar' ? 'lunar-eclipse' : raw)
        if (normalized === event.kind) {
          matched = true
          break
        }
      }
      if (!matched) continue
    }
    if (query.localVisibleOnly === true && event.localVisible !== true) continue
    if (observer.length > 0 && event.observerPlanet.trim().toLowerCase() !== observer) continue
    selected.push(event)
  }
  selected.sort((left: OccultationEvent, right: OccultationEvent) => left.jdUtc - right.jdUtc ||
    left.id.localeCompare(right.id))
  const limit = query.limit !== undefined && Number.isFinite(query.limit) && query.limit > 0
    ? Math.floor(query.limit) : 100
  return selected.slice(0, limit)
}

export function occultationNativeEclipseQuery(query: OccultationEventQuery): OccultationNativeEclipseQuery {
  const kinds: Array<string> = query.kinds !== undefined ? query.kinds : []
  const explicit = kinds.length > 0
  const unsupportedKinds: Array<string> = []
  let wantSolar = !explicit
  let wantLunar = !explicit
  if (explicit) {
    for (let i = 0; i < kinds.length; i++) {
      const raw = kinds[i].trim().toLowerCase()
      if (raw === 'solar-eclipse' || raw === 'solar') {
        wantSolar = true
      } else if (raw === 'lunar-eclipse' || raw === 'lunar') {
        wantLunar = true
      } else {
        unsupportedKinds.push(kinds[i])
      }
    }
  }
  if (!wantSolar && !wantLunar) {
    return { supported: false, requestKind: 'solar', months: 1, jd: 0, unsupportedKinds: unsupportedKinds }
  }
  const requestKind = wantSolar && wantLunar ? 'all' : (wantSolar ? 'solar' : 'lunar')
  const fromJd = query.fromJd !== undefined && Number.isFinite(query.fromJd) && query.fromJd > 0 ? query.fromJd : 0
  const toJd = query.toJd !== undefined && Number.isFinite(query.toJd) && query.toJd > 0 ? query.toJd : 0
  let months = 12
  if (fromJd > 0 && toJd > fromJd) {
    months = Math.ceil((toJd - fromJd) / 29.0) + 2
  } else if (fromJd > 0 && toJd <= 0) {
    months = 12
  } else if (toJd > 0) {
    months = 12
  }
  if (!Number.isFinite(months) || months < 1) months = 1
  if (months > 60) months = 60
  return {
    supported: true,
    requestKind: requestKind,
    months: months,
    jd: fromJd,
    unsupportedKinds: unsupportedKinds
  }
}

export function occultationJumpPlan(e: EclipseItem, localOnly: boolean, label: string): OccultationJumpPlan {
  const jd = e.jd ?? 0
  const isSolar = e.kind === 'solar'
  const target = isSolar ? 'Sun' : 'Moon'
  const title = label.length > 0 ? label : astroEclipseTitle(e, 'zh')
  if (!Number.isFinite(jd) || jd <= 0) {
    return {
      valid: false, jd: jd, startJd: jd, endJd: jd, label: title, target: target, isSolar: isSolar,
      moveObserver: false, latitude: 0, longitude: 0, altitudeM: 0, placeLabel: '',
      fovDeg: isSolar ? 4.5 : 2.6,
      selectType: 'Planet', selectId: target, selectName: target
    }
  }
  let moveObserver = false
  let latitude = 0
  let longitude = 0
  let placeLabel = ''
  if (isSolar && !localOnly && astroEclipseIsEarth(e)) {
    const bestLat = e.centralLat
    const bestLon = e.centralLng
    if (bestLat !== undefined && bestLon !== undefined &&
      Number.isFinite(bestLat) && Number.isFinite(bestLon) &&
      bestLat >= -90 && bestLat <= 90 && bestLon >= -180 && bestLon <= 180) {
      moveObserver = true
      latitude = bestLat
      longitude = bestLon
      placeLabel = '最佳观测点'
    }
  }
  return {
    valid: true,
    jd: jd,
    startJd: jd,
    endJd: jd,
    label: title,
    target: target,
    isSolar: isSolar,
    moveObserver: moveObserver,
    latitude: latitude,
    longitude: longitude,
    altitudeM: 0,
    placeLabel: placeLabel,
    fovDeg: isSolar ? 4.5 : 2.6,
    selectType: 'Planet',
    selectId: target,
    selectName: target
  }
}

export function occultationSkipMessage(language: string): string {
  if (language.toLowerCase().startsWith('zh')) {
    return '该事件无可用本地点或非地球观测点，保持当前地点。'
  }
  return 'No usable local site for this event; keeping the current location.'
}


// —— 阶段 B/C：卫星凌日/凌月与掩星预报适配到统一事件模型 ——
function rawPointToGeoPoint(raw: OccultationGeoJsonPoint | undefined): OccultationGeoPoint | undefined {
  if (raw === undefined) return undefined
  const latitude = Number(raw.latitude)
  const longitude = Number(raw.longitude)
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return undefined
  return { latitude: latitude, longitude: longitude }
}

function rawPathToGeoPoints(path: Array<Array<number>> | undefined): Array<OccultationGeoPoint> {
  const points: Array<OccultationGeoPoint> = []
  if (!Array.isArray(path)) return points
  for (let i = 0; i < path.length; i++) {
    const pt = path[i]
    if (!Array.isArray(pt) || pt.length < 2) continue
    const latitude = Number(pt[0])
    const longitude = Number(pt[1])
    if (Number.isFinite(latitude) && Number.isFinite(longitude)) {
      points.push({ latitude: latitude, longitude: longitude })
    }
  }
  return points
}

export function occultationBandsFromRaw(raw: OccultationBandGeometryRaw | undefined): OccultationBandGeometry {
  return {
    centralPath: rawPathToGeoPoints(raw?.centralPath),
    north: rawPathToGeoPoints(raw?.north ?? raw?.northLimit),
    south: rawPathToGeoPoints(raw?.south ?? raw?.southLimit),
    grazeNorth: rawPathToGeoPoints(raw?.grazeNorth),
    grazeSouth: rawPathToGeoPoints(raw?.grazeSouth),
    uncertaintyPolygon: rawPathToGeoPoints(raw?.uncertaintyPolygon)
  }
}

function rawSourceToSource(raw: Record<string, Object> | undefined, fallbackProvider: string,
  fallbackProduct: string): OccultationEventSource {
  return {
    provider: raw !== undefined && raw['provider'] !== undefined ? String(raw['provider']) : fallbackProvider,
    product: raw !== undefined && raw['product'] !== undefined ? String(raw['product']) : fallbackProduct,
    version: raw !== undefined && raw['version'] !== undefined ? String(raw['version']) : 'ohos',
    license: raw !== undefined && raw['license'] !== undefined ? String(raw['license']) : 'local-calculation',
    attribution: raw !== undefined && raw['attribution'] !== undefined ? String(raw['attribution']) : 'Stellarium'
  }
}

function satelliteTargetZh(key: string): string {
  if (key === 'sun') return '太阳'
  if (key === 'moon') return '月亮'
  if (key === 'mercury') return '水星'
  if (key === 'venus') return '金星'
  if (key === 'mars') return '火星'
  if (key === 'jupiter') return '木星'
  if (key === 'saturn') return '土星'
  return key
}

function satelliteTargetEnglish(key: string): string {
  if (key === 'sun') return 'Sun'
  if (key === 'moon') return 'Moon'
  if (key === 'mercury') return 'Mercury'
  if (key === 'venus') return 'Venus'
  if (key === 'mars') return 'Mars'
  if (key === 'jupiter') return 'Jupiter'
  if (key === 'saturn') return 'Saturn'
  return key.length > 0 ? key.charAt(0).toUpperCase() + key.slice(1) : 'Sun'
}

export function occultationEventFromSatelliteTransit(item: SatelliteTransitItem,
  language: string = 'zh'): OccultationEvent {
  const zh = language.toLowerCase().startsWith('zh')
  let targetRaw = (item.target ?? item.subtype ?? '').trim().toLowerCase()
  if (targetRaw === 'lunar') targetRaw = 'moon'
  if (targetRaw === 'solar') targetRaw = 'sun'
  const explicitKind = (item.kind ?? '').trim()
  let isLunar = targetRaw === 'moon' || explicitKind === 'satellite-lunar-transit'
  let isSolar = targetRaw === 'sun' || explicitKind === 'satellite-solar-transit'
  if (targetRaw.length === 0) {
    if (explicitKind === 'satellite-lunar-transit') targetRaw = 'moon'
    else if (explicitKind === 'satellite-solar-transit') targetRaw = 'sun'
    else targetRaw = 'sun'
  }
  const isPlanet = !isLunar && !isSolar
  const kind: OccultationEventKind = isLunar ? 'satellite-lunar-transit'
    : (isSolar ? 'satellite-solar-transit' : 'satellite-planet-transit')
  const targetDisplay = isLunar ? 'Moon' : (isSolar ? 'Sun' : satelliteTargetEnglish(targetRaw))
  // Jump/preview must use the exact local maximum (maxJd/local.maxJd), never the
  // second-rounded display/id timestamp in item.jd.
  const exactJd = item.maxJd ?? item.local?.maxJd ?? item.jd ?? NaN
  const jd = Number.isFinite(exactJd) ? exactJd : Number(item.jd ?? NaN)
  const bestJd = typeof item.bestJd === 'number' && Number.isFinite(item.bestJd) && item.bestJd > 0
    ? item.bestJd : undefined
  const localSite = item.localSite
  const siteAltM = localSite !== undefined && typeof localSite.altKm === 'number' && Number.isFinite(localSite.altKm)
    ? localSite.altKm * 1000.0
    : (typeof item.observerAltitudeM === 'number' && Number.isFinite(item.observerAltitudeM) ? item.observerAltitudeM : undefined)
  const geometryRaw = item.geometry
  const bands = occultationBandsFromRaw({
    centralPath: geometryRaw?.centralPath,
    north: geometryRaw?.north ?? geometryRaw?.northLimit,
    south: geometryRaw?.south ?? geometryRaw?.southLimit,
    uncertaintyPolygon: geometryRaw?.uncertaintyPolygon,
    bestPoint: geometryRaw?.bestPoint
  })
  const satelliteName = (item.satelliteName ?? '').trim()
  const satelliteEnglishName = (item.satelliteEnglishName ?? item.satelliteName ?? '').trim()
  const satelliteId = (item.satelliteId ?? item.occulter ?? '').trim()
  const satelliteDisplayName = localizedSatelliteDisplayName(satelliteName, satelliteEnglishName, satelliteId, zh)
  const satLabel = satelliteDisplayName.length > 0 ? satelliteDisplayName
    : (satelliteName.length > 0 ? satelliteName
      : (satelliteId.length > 0 ? satelliteId : (item.title ?? 'Satellite')))
  let title = ''
  if (zh) {
    if (isLunar) title = satLabel + ' 凌月'
    else if (isSolar) title = satLabel + ' 凌日'
    else if (isPlanet) title = satLabel + ' 凌' + satelliteTargetZh(targetRaw)
    else title = satLabel + ' 凌' + satelliteTargetZh(targetRaw)
  } else {
    if (isLunar) title = satLabel + ' lunar transit'
    else if (isSolar) title = satLabel + ' solar transit'
    else title = satLabel + ' ' + targetDisplay + ' transit'
  }
  const bestPoint = rawPointToGeoPoint(item.bestPoint) ?? rawPointToGeoPoint(geometryRaw?.bestPoint)
  const maxJd = item.maxJd ?? item.local?.maxJd ?? (Number.isFinite(jd) ? jd : undefined)
  const roundJd = item.jd ?? maxJd
  const contacts: Array<OccultationContact> = []
  const greatestContact = occultationContact('greatest', maxJd, item.local?.localVisible)
  if (greatestContact !== undefined) contacts.push(greatestContact)
  const sortedContacts = occultationContactsOrUndefined(contacts)
  const subtype = isLunar ? 'lunar' : (isSolar ? 'solar' : (targetRaw.length > 0 ? targetRaw : 'planet'))
  const event: OccultationEvent = {
    id: (item.id ?? '').trim(),
    kind: kind,
    subtype: subtype,
    title: title,
    jdUtc: Number.isFinite(jd) ? jd : occultationJdFromId(item.id ?? ''),
    observerPlanet: (item.observerPlanet ?? 'Earth').trim(),
    target: targetDisplay,
    occulter: satelliteName.length > 0 ? satelliteName : (satelliteId.length > 0 ? satelliteId : 'Satellite'),
    localVisible: item.localVisible,
    bestPoint: bestPoint,
    geometryAvailable: item.geometryAvailable === true || bands.centralPath.length > 0 || bands.north.length > 0,
    bands: bands,
    angularDiameterArcsec: item.angularDiameterArcsec,
    durationSec: item.local?.durationSec ?? item.durationSec,
    maxJd: maxJd,
    bestJd: bestJd,
    observerLatitude: localSite !== undefined && typeof localSite.latitude === 'number' ? localSite.latitude : undefined,
    observerLongitude: localSite !== undefined && typeof localSite.longitude === 'number' ? localSite.longitude : undefined,
    observerAltitudeM: siteAltM,
    oemCatalogEpoch: item.oemCatalogEpoch,
    targetAngularDiameterArcsec: item.targetAngularDiameterArcsec,
    tleAgeDays: item.tleAgeDays,
    propagationSource: item.propagationSource,
    oemAvailable: item.oemAvailable,
    oemActive: item.oemActive,
    oemSource: item.oemSource,
    oemOriginator: item.oemOriginator,
    oemFrame: item.oemFrame,
    oemTimeSystem: item.oemTimeSystem,
    oemValidFromUtc: item.oemValidFromUtc,
    oemValidUntilUtc: item.oemValidUntilUtc,
    oemPoints: item.oemPoints,
    oemSegments: item.oemSegments,
    oemUserImported: item.oemUserImported,
    satelliteId: satelliteId,
    occulterId: satelliteId,
    supportsLocalRecompute: item.supportsLocalRecompute === true,
    source: rawSourceToSource(item.source, 'local-tle-sgp4', 'Stellarium satellite transit'),
    revision: item.revision ?? 'tle-geom-1',
    confidence: item.confidence ?? 'medium',
    legacyKind: 'satellite',
    legacyJd: typeof roundJd === 'number' && Number.isFinite(roundJd) ? roundJd : 0
  }
  if (sortedContacts !== undefined) event.contacts = sortedContacts
  return event
}

export function occultationEventsFromSatelliteTransits(items: Array<SatelliteTransitItem>,
  language: string = 'zh'): Array<OccultationEvent> {
  const events: Array<OccultationEvent> = []
  for (let i = 0; i < items.length; i++) {
    events.push(occultationEventFromSatelliteTransit(items[i], language))
  }
  return events
}

function forecastConfidence(item: OccultationForecastItem, kind: string): string {
  const explicit = (item.confidence ?? '').trim().toLowerCase()
  if (explicit.length > 0) return explicit
  const rank = item.rank
  if (rank !== undefined && Number.isFinite(rank)) {
    if (rank >= 80) return 'high'
    if (rank >= 50) return 'medium'
    return 'low'
  }
  return (kind === 'lunar-occultation' || kind === 'lunar-planet-occultation' ||
    kind === 'planet-satellite-occultation' || kind === 'planet-star-occultation') ? 'medium' : 'low'
}

function forecastSupportsLocalRecompute(item: OccultationForecastItem, isLunar: boolean): boolean {
  const hasStar = item.targetRaDeg !== undefined && Number.isFinite(item.targetRaDeg) &&
    item.targetDecDeg !== undefined && Number.isFinite(item.targetDecDeg)
  if (!hasStar) return false
  if (isLunar) return true
  return item.occulterRaDeg !== undefined && Number.isFinite(item.occulterRaDeg) &&
    item.occulterDecDeg !== undefined && Number.isFinite(item.occulterDecDeg) &&
    item.occulterRaRateDegPerHour !== undefined && Number.isFinite(item.occulterRaRateDegPerHour) &&
    item.occulterDecRateDegPerHour !== undefined && Number.isFinite(item.occulterDecRateDegPerHour) &&
    item.occulterDiameterKm !== undefined && Number.isFinite(item.occulterDiameterKm) &&
    item.occulterDistanceAu !== undefined && Number.isFinite(item.occulterDistanceAu)
}

function localizedOcculterName(name: string, language: string): string {
  if (!language.toLowerCase().startsWith('zh')) return name
  switch (name.trim().toLowerCase()) {
    case 'mercury': return '水星'
    case 'venus': return '金星'
    case 'earth': return '地球'
    case 'mars': return '火星'
    case 'jupiter': return '木星'
    case 'saturn': return '土星'
    case 'uranus': return '天王星'
    case 'neptune': return '海王星'
    default: return name
  }
}

export function occultationEventFromForecast(item: OccultationForecastItem, language: string = 'zh',
  sourceOverride?: OccultationEventSource): OccultationEvent {
  const zh = language.toLowerCase().startsWith('zh')
  const rawKind = (item.kind ?? '').trim().toLowerCase()
  const isLunar = rawKind === OCCULTATION_PREDICTOR_KIND_LUNAR_STAR || rawKind === 'lunar' || rawKind === 'moon'
  const isLunarPlanet = rawKind === OCCULTATION_PREDICTOR_KIND_LUNAR_PLANET || rawKind === 'lunar-planet'
  const isPlanetSatellite = rawKind === OCCULTATION_PREDICTOR_KIND_PLANET_SATELLITE || rawKind === 'planet-satellite'
  const isPlanetStar = rawKind === OCCULTATION_PREDICTOR_KIND_PLANET_STAR || rawKind === 'planet-star'
  const isAsteroid = rawKind === OCCULTATION_PREDICTOR_KIND_ASTEROID_STAR || rawKind === 'asteroid'
  const knownKind = isLunar || isLunarPlanet || isPlanetSatellite || isPlanetStar || isAsteroid
  const kind: OccultationEventKind = isLunar ? 'lunar-occultation'
    : (isLunarPlanet ? 'lunar-planet-occultation'
      : (isPlanetSatellite ? 'planet-satellite-occultation'
        : (isPlanetStar ? 'planet-star-occultation'
          : (isAsteroid ? 'asteroid-occultation' : 'unknown-occultation'))))
  const jd = Number(item.jd ?? NaN)
  const target = (item.target ?? '').trim()
  const targetLabel = target.length > 0 ? target : (zh ? '目标星' : 'Target star')
  const occulterFallback = isLunar || isLunarPlanet ? 'Moon'
    : (isPlanetStar || isPlanetSatellite ? (zh ? '行星' : 'Planet')
      : (isAsteroid ? 'Asteroid' : (zh ? '遮掩体' : 'Occulter')))
  const occulter = (item.occulter ?? occulterFallback).trim()
  const occulterDisplay = isPlanetStar || isPlanetSatellite
    ? localizedOcculterName(occulter, language) : occulter
  const fallbackTitle = isLunar || isLunarPlanet
    ? (zh ? ('月掩 ' + targetLabel) : ('Lunar occultation of ' + targetLabel))
    : (isPlanetStar
      ? (zh ? (occulterDisplay + '掩 ' + targetLabel) : (occulter + ' occults ' + targetLabel))
      : (isPlanetSatellite
        ? (zh ? (occulterDisplay + '掩 ' + targetLabel) : (occulter + ' occults ' + targetLabel))
        : (isAsteroid
          ? (zh ? ('小行星掩 ' + targetLabel) : ('Asteroid occultation of ' + targetLabel))
          : targetLabel)))
  const title = (item.title ?? '').trim().length > 0 ? String(item.title) : fallbackTitle
  const bands = occultationBandsFromRaw({
    centralPath: item.centralPath,
    northLimit: item.northLimit,
    southLimit: item.southLimit,
    grazeNorth: item.grazeNorth,
    grazeSouth: item.grazeSouth,
    uncertaintyPolygon: item.uncertaintyPolygon,
    bestPoint: item.bestPoint
  })
  const bestPoint = rawPointToGeoPoint(item.bestPoint)
  const source = sourceOverride !== undefined ? sourceOverride : rawSourceToSource(undefined, 'local-import', 'Occultation forecast')
  const maxJd = item.maxJd !== undefined && Number.isFinite(item.maxJd) && item.maxJd > 0
    ? item.maxJd : (Number.isFinite(jd) && jd > 0 ? jd : undefined)
  const contacts: Array<OccultationContact> = []
  if (knownKind) {
    if (isLunar || isAsteroid || isPlanetStar) {
      const disappearance = occultationContact('disappearance', item.ingressJd)
      const greatest = occultationContact('greatest', maxJd)
      const reappearance = occultationContact('reappearance', item.egressJd)
      if (disappearance !== undefined) contacts.push(disappearance)
      if (greatest !== undefined) contacts.push(greatest)
      if (reappearance !== undefined) contacts.push(reappearance)
    } else {
      const exteriorIngress = occultationContact('exteriorIngress', item.ingressJd)
      const greatest = occultationContact('greatest', maxJd)
      const exteriorEgress = occultationContact('exteriorEgress', item.egressJd)
      if (exteriorIngress !== undefined) contacts.push(exteriorIngress)
      if (greatest !== undefined) contacts.push(greatest)
      if (exteriorEgress !== undefined) contacts.push(exteriorEgress)
    }
  }
  const sortedContacts = occultationContactsOrUndefined(contacts)
  const event: OccultationEvent = {
    id: (item.id ?? '').trim(),
    kind: kind,
    subtype: isLunar ? 'lunar' : (isLunarPlanet ? 'planet' : (isPlanetSatellite ? 'planet-satellite' : (isPlanetStar ? 'planet-star' : (isAsteroid ? 'asteroid' : 'unknown')))),
    title: title,
    jdUtc: Number.isFinite(jd) ? jd : occultationJdFromId(item.id ?? ''),
    observerPlanet: 'Earth',
    target: targetLabel,
    occulter: occulter,
    bestPoint: bestPoint,
    geometryAvailable: item.geometryAvailable === true || bands.centralPath.length > 0 ||
      bands.north.length > 0 || bands.uncertaintyPolygon.length > 0,
    bands: bands,
    rank: item.rank,
    uncertaintyKm: item.uncertaintyKm,
    dropMag: item.dropMag,
    durationSec: item.durationSec,
    ingressJd: item.ingressJd,
    egressJd: item.egressJd,
    maxJd: maxJd,
    targetAngularDiameterArcsec: item.targetAngularDiameterArcsec,
    occulterAngularDiameterArcsec: item.occulterAngularDiameterArcsec,
    targetId: item.targetId,
    occulterId: item.occulterId,
    supportsLocalRecompute: !knownKind ? false
      : (item.sourceKind === 'local' ? false
        : ((isLunarPlanet || isPlanetSatellite || isPlanetStar) ? false
          : (item.supportsLocalRecompute === true || forecastSupportsLocalRecompute(item, isLunar)))),
    source: source,
    revision: (item.revision ?? '').trim().length > 0 ? String(item.revision) : (source.version.length > 0 ? source.version : 'forecast-1'),
    confidence: forecastConfidence(item, kind),
    legacyKind: rawKind.length > 0 ? rawKind : kind,
    legacyJd: Number.isFinite(jd) ? jd : 0,
    sourceKind: item.sourceKind,
    localVisible: item.localVisible,
    nearGraze: item.nearGraze === true,
    moonIllumination: item.moonIllumination,
    separationArcsec: item.separationArcsec,
    targetAltitudeDeg: item.targetAltitudeDeg,
    sunAltitudeDeg: item.sunAltitudeDeg,
    moonAltitudeDeg: item.moonAltitudeDeg,
    contactPaDeg: item.contactPaDeg,
    skyTrackPositionAngleDeg: item.skyTrackPositionAngleDeg,
    skyOffsetPositionAngleDeg: item.skyOffsetPositionAngleDeg,
    minimumSeparationDeg: item.minimumSeparationDeg ?? (item.separationArcsec !== undefined && Number.isFinite(item.separationArcsec)
      ? item.separationArcsec / 3600 : undefined),
    observerAltitudeM: item.observerAltitudeM,
    dataEpoch: item.dataEpoch,
    subLunarLatDeg: item.subLunarLatDeg,
    subLunarLonDeg: item.subLunarLonDeg,
    subTargetLatDeg: item.subTargetLatDeg,
    subTargetLonDeg: item.subTargetLonDeg,
    subSolarLatDeg: item.subSolarLatDeg,
    subSolarLonDeg: item.subSolarLonDeg
  }
  if (sortedContacts !== undefined) event.contacts = sortedContacts
  return event
}

export function occultationEventsFromForecasts(items: Array<OccultationForecastItem>,
  language: string = 'zh', sourceOverride?: OccultationEventSource): Array<OccultationEvent> {
  const events: Array<OccultationEvent> = []
  for (let i = 0; i < items.length; i++) {
    events.push(occultationEventFromForecast(items[i], language, sourceOverride))
  }
  return events
}

export function occultationEventStartJd(event: OccultationEvent): number {
  const contacts = event.contacts
  if (contacts !== undefined && contacts.length > 0) {
    let first = contacts[0].jd
    for (let i = 1; i < contacts.length; i++) {
      if (contacts[i].jd < first) first = contacts[i].jd
    }
    if (Number.isFinite(first) && first > 0) return first
  }
  const ingress = event.ingressJd
  if (ingress !== undefined && Number.isFinite(ingress) && ingress > 0) return ingress
  const jd = event.jdUtc
  if (!Number.isFinite(jd) || jd <= 0) return 0
  return jd
}

export function occultationEventEndJd(event: OccultationEvent): number {
  const contacts = event.contacts
  if (contacts !== undefined && contacts.length > 0) {
    let last = contacts[0].jd
    for (let i = 1; i < contacts.length; i++) {
      if (contacts[i].jd > last) last = contacts[i].jd
    }
    if (Number.isFinite(last) && last > 0) return last
  }
  const egress = event.egressJd
  if (egress !== undefined && Number.isFinite(egress) && egress > 0) return egress
  const jd = event.jdUtc
  if (!Number.isFinite(jd) || jd <= 0) return 0
  return jd
}

export function occultationJumpJd(plan: OccultationJumpPlan, phase: OccultationJumpPhase = 'max'): number {
  if (!plan.valid) return 0
  if (phase === 'start') return plan.startJd > 0 ? plan.startJd : plan.jd
  if (phase === 'end') return plan.endJd > 0 ? plan.endJd : plan.jd
  return plan.jd
}

export function occultationIsGloballyVisible(event: OccultationEvent): boolean {
  if (event.kind === 'lunar-occultation' || event.kind === 'lunar-planet-occultation') {
    return Number.isFinite(event.jdUtc) && event.jdUtc > 0
  }
  if (event.kind === 'asteroid-occultation' || event.kind === 'planet-satellite-occultation' ||
    event.kind === 'planet-star-occultation' || event.kind === 'planetary-transit') {
    return Number.isFinite(event.jdUtc) && event.jdUtc > 0
  }
  if (event.kind.startsWith('satellite-')) {
    return event.geometryAvailable === true
  }
  return event.localVisible === true || event.bestPoint !== undefined || event.geometryAvailable === true
}

export function occultationVisibilityHint(event: OccultationEvent, language: string = 'zh'): string {
  if (!occultationIsGloballyVisible(event)) return ''
  if (event.localVisible !== false) return ''
  const zh = language.toLowerCase().startsWith('zh')
  if (event.kind === 'lunar-occultation' || event.kind === 'lunar-planet-occultation') {
    return zh ? '全球可见（当前地点不可见：目标位于地平线下或太阳高度不满足观测条件）'
      : 'Globally visible; not visible at this site (target below horizon or sun too high)'
  }
  if (event.kind === 'planetary-transit') {
    return zh ? '全球可见（当前地点太阳位于地平线下，可前往可见地点）'
      : 'Globally visible; the Sun is below the horizon at this site (view from a visible site)'
  }
  if (event.kind === 'asteroid-occultation' || event.kind === 'planet-satellite-occultation' ||
    event.kind === 'planet-star-occultation') {
    return zh ? '全球可见（当前地点不在可见带内或目标位于地平线下）'
      : 'Globally visible; this site is outside the visibility band or below the horizon'
  }
  return zh ? '全球可见（当前地点不可见）' : 'Globally visible; not visible at this site'
}

export function occultationJumpPlanForEvent(event: OccultationEvent, localOnly: boolean,
  language: string = 'zh'): OccultationJumpPlan {
  const zh = language.toLowerCase().startsWith('zh')
  const jd = event.jdUtc
  if (!Number.isFinite(jd) || jd <= 0) {
    return { valid: false, jd: 0, startJd: 0, endJd: 0, label: '', target: '', isSolar: false, moveObserver: false,
      latitude: 0, longitude: 0, altitudeM: 0, placeLabel: '', fovDeg: 2.6,
      selectType: '', selectId: '', selectName: '' }
  }
  const isSatellite = event.kind === 'satellite-solar-transit' || event.kind === 'satellite-lunar-transit' ||
    event.kind === 'satellite-planet-transit'
  const isLunarOccultation = event.kind === 'lunar-occultation' || event.kind === 'lunar-planet-occultation'
  const isLunarPlanet = event.kind === 'lunar-planet-occultation'
  const isLunarStar = event.kind === 'lunar-occultation'
  const isPlanetSatellite = event.kind === 'planet-satellite-occultation'
  const isPlanetStar = event.kind === 'planet-star-occultation'
  const isAsteroid = event.kind === 'asteroid-occultation'
  const isUnknownOccultation = event.kind === 'unknown-occultation'
  const isPlanetaryTransit = event.kind === 'planetary-transit'
  const best = event.bestPoint
  const bestValid = best !== undefined && Number.isFinite(best.latitude) && Number.isFinite(best.longitude) &&
    best.latitude >= -90 && best.latitude <= 90 && best.longitude >= -180 && best.longitude <= 180
  const target = isSatellite
    ? (event.kind === 'satellite-solar-transit' ? 'Sun'
      : (event.kind === 'satellite-lunar-transit' ? 'Moon' : (event.target.length > 0 ? event.target : 'Moon')))
    : (isLunarOccultation ? 'Moon'
      : (isPlanetSatellite || isPlanetStar ? (event.occulter.length > 0 ? event.occulter : event.target)
        : (isAsteroid ? '' : (event.target.length > 0 ? event.target : 'Moon'))))
  const isSolar = target === 'Sun'
  const moveObserver = !localOnly && bestValid && !isLunarOccultation && !isPlanetSatellite
  // Satellite jumps must pair the jump epoch with the same site: corridor jumps
  // use the exact corridor center epoch (bestJd); local/view-stay uses exact maxJd.
  let jumpJd = jd
  if (isSatellite) {
    const localExact = typeof event.maxJd === 'number' && Number.isFinite(event.maxJd) && event.maxJd > 0
      ? event.maxJd : jd
    if (moveObserver) {
      jumpJd = typeof event.bestJd === 'number' && Number.isFinite(event.bestJd) && event.bestJd > 0
        ? event.bestJd : localExact
    } else {
      jumpJd = localExact
    }
  }
  const altitudeM = typeof event.observerAltitudeM === 'number' && Number.isFinite(event.observerAltitudeM)
    ? Math.max(0, event.observerAltitudeM) : 0
  let placeLabel = ''
  if (moveObserver) {
    if (isSatellite) placeLabel = zh ? '最近走廊点' : 'Nearest corridor point'
    else if (isAsteroid) placeLabel = zh ? '预报中心点' : 'Forecast center'
    else if (isPlanetStar) placeLabel = zh ? '预报中心点' : 'Forecast center'
    else placeLabel = zh ? '最佳观测点' : 'Best site'
  }
  const fovDeg = isSatellite ? (isSolar ? OCCULTATION_SOLAR_VIEW_FOV_DEG : OCCULTATION_LUNAR_VIEW_FOV_DEG)
    : (isLunarOccultation || isPlanetSatellite || isPlanetStar || isAsteroid || isUnknownOccultation
      ? OCCULTATION_LUNAR_VIEW_FOV_DEG : OCCULTATION_SOLAR_VIEW_FOV_DEG)
  // Simulate/jump selection targets the smaller body: the occulted star/planet/moon,
  // or the satellite itself for artificial transits.
  let selectType = ''
  let selectId = ''
  let selectName = ''
  if (isSatellite) {
    selectType = 'Satellite'
    selectId = (event.satelliteId ?? '').trim().length > 0
      ? (event.satelliteId ?? '').trim()
      : ((event.occulterId ?? '').trim().length > 0 ? (event.occulterId ?? '').trim() : event.occulter)
    selectName = event.occulter.length > 0 ? event.occulter : selectId
  } else if (isPlanetaryTransit) {
    selectType = 'Planet'
    const rawId = (event.occulterId ?? '').trim()
    selectId = rawId.length > 0 ? rawId : event.occulter
    selectName = event.occulter.length > 0 ? event.occulter : selectId
  } else if (isLunarPlanet) {
    selectType = 'Planet'
    const rawId = (event.targetId ?? '').trim()
    const clean = rawId.startsWith('planet:') ? rawId.slice(7) : rawId
    selectId = event.target.length > 0 ? event.target : clean
    selectName = selectId
  } else if (isPlanetSatellite) {
    selectType = 'Planet'
    const rawId = (event.targetId ?? '').trim()
    const clean = rawId.startsWith('moon:') ? rawId.slice(5) : rawId
    const fallback = clean.length > 0 ? clean.charAt(0).toUpperCase() + clean.slice(1) : ''
    selectId = event.target.length > 0 ? event.target : fallback
    selectName = selectId
  } else if (isLunarStar || isAsteroid || isPlanetStar) {
    selectType = 'Star'
    const rawId = (event.targetId ?? '').trim()
    selectId = rawId.length > 0 ? rawId : event.target
    selectName = event.target.length > 0 ? event.target : selectId
  } else if (event.target.length > 0) {
    selectType = 'Planet'
    selectId = event.target
    selectName = event.target
  }
  const startJd = occultationEventStartJd(event)
  const endJd = occultationEventEndJd(event)
  return {
    valid: true,
    jd: jumpJd,
    startJd: startJd > 0 ? startJd : jumpJd,
    endJd: endJd > 0 ? endJd : jumpJd,
    label: event.title,
    target: target,
    isSolar: isSolar,
    moveObserver: moveObserver,
    latitude: bestValid && best !== undefined ? best.latitude : 0,
    longitude: bestValid && best !== undefined ? best.longitude : 0,
    altitudeM: altitudeM,
    placeLabel: placeLabel,
    fovDeg: fovDeg,
    selectType: selectType,
    selectId: selectId,
    selectName: selectName
  }
}
