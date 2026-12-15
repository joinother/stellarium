// 掩凌事件统一视图模型与纯派生助手（阶段 A 底座）。
//
// 现有日/月食仍由 AstroStore/AstroCalcController 的既有链路计算与缓存；本模块只提供
// 事件适配、查询过滤、跳转计划与地图图层描述，不读写 store、不发桥、不 import UI/NAPI。
// 后续卫星凌日/月掩/小行星掩星事件可直接复用同一模型。
import { EclipseItem, PlanetaryTransitItem } from '../../pages/StellariumTypes'
import { CalendarEclipseMapData } from '../../state/AstronomyCalendarEvent'
import { astroEclipseIsEarth, astroEclipseSubtype, astroEclipseTitle } from './astroEclipse'

export type OccultationEventKind =
  'solar-eclipse' | 'lunar-eclipse' | 'planetary-transit' |
  'satellite-solar-transit' | 'satellite-lunar-transit' |
  'lunar-occultation' | 'asteroid-occultation'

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
  supportsLocalRecompute: boolean
  source: OccultationEventSource
  revision: string
  confidence: string
  legacyKind: string
  legacyJd: number
}

export interface OccultationEventQuery {
  fromJd?: number
  toJd?: number
  kinds?: Array<string>
  observerPlanet?: string
  localVisibleOnly?: boolean
  limit?: number
}

export interface OccultationNativeEclipseQuery {
  supported: boolean
  requestKind: string
  months: number
  jd: number
  unsupportedKinds: Array<string>
}

export interface OccultationJumpPlan {
  valid: boolean
  jd: number
  label: string
  target: string
  isSolar: boolean
  moveObserver: boolean
  latitude: number
  longitude: number
  placeLabel: string
  fovDeg: number
  preRollDays: number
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
  const event: OccultationEvent = {
    id: occultationEclipseId(e),
    kind: isSolar ? 'solar-eclipse' : 'lunar-eclipse',
    subtype: astroEclipseSubtype(e),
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
  return event
}

export function occultationEventFromPlanetaryTransit(t: PlanetaryTransitItem, language: string = 'zh'): OccultationEvent {
  const jd = t.jd ?? 0
  const zh = language.toLowerCase().startsWith('zh')
  const planet = t.planet !== undefined && t.planet.length > 0 ? t.planet : (zh ? '行星' : 'Planet')
  const observerPlanet = t.observerPlanet !== undefined && t.observerPlanet.length > 0 ? t.observerPlanet : 'Earth'
  const token = occultationUtcToken(jd)
  const key = planet.trim().toLowerCase().replace(/\s+/g, '-') || 'planet'
  const event: OccultationEvent = {
    id: 'occl:planetary-transit:sun:' + key + ':' + token,
    kind: 'planetary-transit',
    subtype: '',
    title: zh ? (planet + '凌日') : (planet + ' transit'),
    jdUtc: jd,
    observerPlanet: observerPlanet,
    target: 'Sun',
    occulter: planet,
    localVisible: t.localVisible === true,
    magnitude: t.magnitude,
    localMax: t.middle,
    localAltitude: t.sunAltitude,
    geometryAvailable: false,
    supportsLocalRecompute: false,
    source: transitSource(),
    revision: 'local|' + (Number.isFinite(jd) ? jd.toFixed(6) : '0'),
    confidence: 'high',
    legacyKind: 'planetary-transit',
    legacyJd: jd
  }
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
  const cols = data.cols ?? 0
  const rows = data.rows ?? 0
  const geometry: OccultationEventGeometry = {
    kind: data.kind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse',
    hasGrid: typeof data.grid === 'string' && data.grid.length > 0,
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
    geometryAvailable: true,
    geometry: geometry,
    supportsLocalRecompute: event.supportsLocalRecompute,
    source: event.source,
    revision: event.revision,
    confidence: event.confidence,
    legacyKind: event.legacyKind,
    legacyJd: event.legacyJd
  }
  if (event.bestPoint !== undefined) updated.bestPoint = event.bestPoint
  return updated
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
      valid: false, jd: jd, label: title, target: target, isSolar: isSolar,
      moveObserver: false, latitude: 0, longitude: 0, placeLabel: '',
      fovDeg: isSolar ? 4.5 : 2.6, preRollDays: 1.0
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
    label: title,
    target: target,
    isSolar: isSolar,
    moveObserver: moveObserver,
    latitude: latitude,
    longitude: longitude,
    placeLabel: placeLabel,
    fovDeg: isSolar ? 4.5 : 2.6,
    preRollDays: 1.0
  }
}

export function occultationSkipMessage(language: string): string {
  if (language.toLowerCase().startsWith('zh')) {
    return '该事件无可用本地点或非地球观测点，保持当前地点。'
  }
  return 'No usable local site for this event; keeping the current location.'
}
