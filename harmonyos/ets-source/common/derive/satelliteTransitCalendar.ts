// Saved satellite-transit condition snapshots, schema validation and pure calendar projection.
// Phase 1: all local, no network/NAPI/UI/store dependencies so Node tests can execute it directly.

import type {
  SatelliteTransitItem,
  SatelliteTransitSourceStatus
} from '../types/SatelliteTransitTypes'
import type {
  SatelliteTransitHiddenEvent,
  SatelliteTransitSavedCondition,
  SatelliteTransitSavedEntry,
  SatelliteTransitSavedFile,
  SatelliteTransitSavedMatch,
  SatelliteTransitSavedObserver,
  SatelliteTransitSavedResult,
  SatelliteTransitSavedSite
} from '../types/SatelliteTransitSavedTypes'
import type {
  AstronomyCalendarEvent,
  SatelliteTransitCalendarMeta
} from '../../state/AstronomyCalendarEvent'
import { localizedSatelliteDisplayName } from './satelliteNames'

export const SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION: number = 1
export const SATELLITE_TRANSIT_SAVED_FILE_NAME: string = 'satellite_transit_saved_v1.json'
export const SATELLITE_TRANSIT_SAVED_MAX_ENTRIES: number = 20
export const SATELLITE_TRANSIT_SAVED_MAX_SINGLE_ENTRIES: number = 40
export const SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS: number = 200
export const SATELLITE_TRANSIT_SAVED_MAX_ITEMS: number = 60
export const SATELLITE_TRANSIT_EVENT_MATCH_WINDOW_SEC: number = 600
export const SATELLITE_TRANSIT_AUTO_ENTRY_ID: string = 'auto-current'
// 天象日历自动计算的人造卫星凌掩预报最多覆盖 5 天；手动扫描/保存仍可按设置最多 15 天。
export const SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS: number = 5
export const SATELLITE_TRANSIT_KINDS: Array<string> = [
  'satellite-solar-transit',
  'satellite-lunar-transit',
  'satellite-planet-transit'
]

export function isSatelliteTransitKind(kind: string): boolean {
  return kind === 'satellite-solar-transit' || kind === 'satellite-lunar-transit' ||
    kind === 'satellite-planet-transit'
}

export function satelliteTransitTargetKey(item: SatelliteTransitItem): string {
  let raw = (item.target ?? item.subtype ?? '').trim().toLowerCase()
  if (raw === 'lunar') raw = 'moon'
  if (raw === 'solar') raw = 'sun'
  const kind = (item.kind ?? '').trim()
  if (raw.length === 0) {
    if (kind === 'satellite-lunar-transit') return 'moon'
    if (kind === 'satellite-solar-transit') return 'sun'
  }
  if (raw === 'moon' || raw === 'sun' || raw === 'mercury' || raw === 'venus' ||
    raw === 'mars' || raw === 'jupiter' || raw === 'saturn') return raw
  if (raw.length > 0) return raw
  return 'sun'
}

export function satelliteTransitKindForTarget(targetKey: string): string {
  if (targetKey === 'moon') return 'satellite-lunar-transit'
  if (targetKey === 'sun') return 'satellite-solar-transit'
  return 'satellite-planet-transit'
}

export function satelliteTransitKindForItem(item: SatelliteTransitItem): string {
  const kind = (item.kind ?? '').trim()
  if (isSatelliteTransitKind(kind)) return kind
  return satelliteTransitKindForTarget(satelliteTransitTargetKey(item))
}

export function satelliteTransitTargetLabel(targetKey: string, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (targetKey === 'sun') return zh ? '太阳' : 'Sun'
  if (targetKey === 'moon') return zh ? '月亮' : 'Moon'
  if (targetKey === 'mercury') return zh ? '水星' : 'Mercury'
  if (targetKey === 'venus') return zh ? '金星' : 'Venus'
  if (targetKey === 'mars') return zh ? '火星' : 'Mars'
  if (targetKey === 'jupiter') return zh ? '木星' : 'Jupiter'
  if (targetKey === 'saturn') return zh ? '土星' : 'Saturn'
  return targetKey.length > 0 ? targetKey.charAt(0).toUpperCase() + targetKey.slice(1) : (zh ? '太阳' : 'Sun')
}

export function satelliteTransitTargetEnglish(targetKey: string): string {
  if (targetKey === 'sun') return 'Sun'
  if (targetKey === 'moon') return 'Moon'
  if (targetKey.length === 0) return 'Sun'
  return targetKey.charAt(0).toUpperCase() + targetKey.slice(1)
}

export function satelliteTransitJdToUtcToken(jd: number): string {
  if (!Number.isFinite(jd) || jd <= 0) return 'unknown'
  const date = new Date(Math.round((jd - 2440587.5) * 86400000))
  const yyyy = date.getUTCFullYear().toString().padStart(4, '0')
  const mm = (date.getUTCMonth() + 1).toString().padStart(2, '0')
  const dd = date.getUTCDate().toString().padStart(2, '0')
  const hh = date.getUTCHours().toString().padStart(2, '0')
  const mi = date.getUTCMinutes().toString().padStart(2, '0')
  const ss = date.getUTCSeconds().toString().padStart(2, '0')
  return `${yyyy}${mm}${dd}T${hh}${mi}${ss}Z`
}

export function satelliteTransitPhysicalId(item: SatelliteTransitItem): string {
  const explicit = (item.id ?? '').trim()
  if (explicit.length > 0) return explicit
  const kind = satelliteTransitKindForItem(item)
  const target = satelliteTransitTargetKey(item)
  const satId = (item.satelliteId ?? item.occulter ?? 'unknown').trim()
  const jd = item.jd ?? item.maxJd ?? item.local?.maxJd ?? 0
  return `occl:${kind}:${target}:${satId}:${satelliteTransitJdToUtcToken(jd)}`
}

export function satelliteTransitExactJd(item: SatelliteTransitItem): number {
  const maxJd = item.maxJd
  if (typeof maxJd === 'number' && Number.isFinite(maxJd) && maxJd > 0) return maxJd
  const localMax = item.local?.maxJd
  if (typeof localMax === 'number' && Number.isFinite(localMax) && localMax > 0) return localMax
  const jd = item.jd
  if (typeof jd === 'number' && Number.isFinite(jd) && jd > 0) return jd
  return NaN
}

function satelliteTransitItemSatId(item: SatelliteTransitItem): string {
  return (item.satelliteId ?? item.occulter ?? '').trim()
}

export function satelliteTransitEventIdentityKey(item: SatelliteTransitItem): string {
  const kind = satelliteTransitKindForItem(item)
  const targetKey = satelliteTransitTargetKey(item)
  const satId = satelliteTransitItemSatId(item)
  const jd = satelliteTransitExactJd(item)
  const second = Number.isFinite(jd) ? Math.round(jd * 86400) : 0
  return `${kind}|${targetKey}|${satId}|${second}`
}

export function satelliteTransitSamePhysicalEvent(left: SatelliteTransitItem,
  right: SatelliteTransitItem): boolean {
  if (satelliteTransitPhysicalId(left) === satelliteTransitPhysicalId(right)) return true
  if (satelliteTransitEventIdentityKey(left) === satelliteTransitEventIdentityKey(right)) return true
  if (satelliteTransitKindForItem(left) !== satelliteTransitKindForItem(right)) return false
  if (satelliteTransitTargetKey(left) !== satelliteTransitTargetKey(right)) return false
  if (satelliteTransitItemSatId(left) !== satelliteTransitItemSatId(right)) return false
  const leftJd = satelliteTransitExactJd(left)
  const rightJd = satelliteTransitExactJd(right)
  if (!Number.isFinite(leftJd) || !Number.isFinite(rightJd)) return false
  return Math.abs(leftJd - rightJd) * 86400 <= SATELLITE_TRANSIT_EVENT_MATCH_WINDOW_SEC
}

export function satelliteTransitHiddenEventForItem(item: SatelliteTransitItem,
  hiddenAt: number = Date.now()): SatelliteTransitHiddenEvent {
  const jd = satelliteTransitExactJd(item)
  const event: SatelliteTransitHiddenEvent = {
    physicalId: satelliteTransitPhysicalId(item),
    identityKey: satelliteTransitEventIdentityKey(item),
    kind: satelliteTransitKindForItem(item),
    targetKey: satelliteTransitTargetKey(item),
    satelliteId: satelliteTransitItemSatId(item),
    jd: Number.isFinite(jd) && jd > 0 ? jd : 0,
    hiddenAt: Number.isFinite(hiddenAt) && hiddenAt > 0 ? Math.round(hiddenAt) : Date.now()
  }
  return event
}

export function normalizeSatelliteTransitHiddenEvent(
  raw: SatelliteTransitHiddenEvent | undefined
): SatelliteTransitHiddenEvent | undefined {
  if (raw === undefined || raw === null) return undefined
  const physicalId = typeof raw.physicalId === 'string' ? raw.physicalId.trim() : ''
  const identityKey = typeof raw.identityKey === 'string' ? raw.identityKey.trim() : ''
  if (physicalId.length === 0 && identityKey.length === 0) return undefined
  const jd = typeof raw.jd === 'number' && Number.isFinite(raw.jd) && raw.jd > 0 ? raw.jd : 0
  const hiddenAt = typeof raw.hiddenAt === 'number' && Number.isFinite(raw.hiddenAt) && raw.hiddenAt > 0
    ? Math.round(raw.hiddenAt) : Date.now()
  const normalized: SatelliteTransitHiddenEvent = {
    physicalId: physicalId,
    identityKey: identityKey,
    kind: typeof raw.kind === 'string' ? raw.kind.trim() : '',
    targetKey: typeof raw.targetKey === 'string' ? raw.targetKey.trim() : '',
    satelliteId: typeof raw.satelliteId === 'string' ? raw.satelliteId.trim() : '',
    jd: jd,
    hiddenAt: hiddenAt
  }
  return normalized
}

export function satelliteTransitHiddenMatchesItem(hidden: SatelliteTransitHiddenEvent,
  item: SatelliteTransitItem): boolean {
  if (hidden.physicalId.length > 0 && hidden.physicalId === satelliteTransitPhysicalId(item)) return true
  if (hidden.identityKey.length > 0 && hidden.identityKey === satelliteTransitEventIdentityKey(item)) return true
  if (hidden.kind.length > 0 && hidden.kind !== satelliteTransitKindForItem(item)) return false
  if (hidden.targetKey.length > 0 && hidden.targetKey !== satelliteTransitTargetKey(item)) return false
  if (hidden.satelliteId.length > 0 && hidden.satelliteId !== satelliteTransitItemSatId(item)) return false
  const itemJd = satelliteTransitExactJd(item)
  if (hidden.jd <= 0 || !Number.isFinite(itemJd) || itemJd <= 0) return false
  return Math.abs(hidden.jd - itemJd) * 86400 <= SATELLITE_TRANSIT_EVENT_MATCH_WINDOW_SEC
}

export function satelliteTransitItemMatchesHidden(item: SatelliteTransitItem,
  hiddenEvents: Array<SatelliteTransitHiddenEvent>): boolean {
  if (!Array.isArray(hiddenEvents) || hiddenEvents.length === 0) return false
  for (let i = 0; i < hiddenEvents.length; i++) {
    if (satelliteTransitHiddenMatchesItem(hiddenEvents[i], item)) return true
  }
  return false
}

export function isSatelliteTransitSingleEventEntry(entry: SatelliteTransitSavedEntry): boolean {
  return entry.singleEvent === true
}

function satelliteTransitStableHash(value: string): string {
  let hash = 2166136261
  for (let i = 0; i < value.length; i++) {
    hash ^= value.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return (hash >>> 0).toString(16)
}

export function satelliteTransitSingleEntryId(item: SatelliteTransitItem): string {
  return 'single-sat-' + satelliteTransitStableHash(satelliteTransitEventIdentityKey(item))
}

export function buildSatelliteTransitSingleEntry(item: SatelliteTransitItem,
  observer: SatelliteTransitSavedObserver, name: string, now: number = Date.now(),
  radiusKm?: number): SatelliteTransitSavedEntry | undefined {
  const exactJd = satelliteTransitExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return undefined
  const normalizedObserver = normalizeSatelliteTransitObserver(observer)
  if (normalizedObserver === undefined) return undefined
  const satId = satelliteTransitItemSatId(item)
  const condition: SatelliteTransitSavedCondition = {
    observer: normalizedObserver,
    fromJd: exactJd,
    toJd: exactJd + 1,
    satellites: satId.length > 0 ? [satId] : [],
    targets: [satelliteTransitTargetKey(item)],
    customIds: '',
    radiusKm: typeof radiusKm === 'number' && Number.isFinite(radiusKm)
      ? Math.max(0, Math.min(2000, radiusKm)) : 0,
    days: 1,
    minAltitudeDeg: 0,
    localVisibleOnly: false
  }
  const fingerprint = 'single|' + satelliteTransitEventIdentityKey(item)
  const stamp = Number.isFinite(now) && now > 0 ? Math.round(now) : Date.now()
  const result: SatelliteTransitSavedResult = {
    resultId: satelliteTransitResultId(fingerprint, stamp),
    generatedAt: stamp,
    sourceKind: 'single-event',
    warnings: [],
    skippedSatellites: [],
    eventCount: 1,
    truncated: false,
    lastSuccessAt: stamp,
    items: [cloneSatelliteTransitItem(item)]
  }
  const cleanName = name.trim()
  const entry: SatelliteTransitSavedEntry = {
    schemaVersion: SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
    id: satelliteTransitSingleEntryId(item),
    name: cleanName.length > 0 ? cleanName : '单条导入',
    includeInCalendar: true,
    autoSync: false,
    windowMode: 'fixed',
    autoUpdate: false,
    singleEvent: true,
    condition: condition,
    result: result,
    fingerprint: fingerprint,
    updatedAt: stamp
  }
  return entry
}

export function satelliteTransitEventIncludedInCalendar(entries: Array<SatelliteTransitSavedEntry>,
  hiddenEvents: Array<SatelliteTransitHiddenEvent>, item: SatelliteTransitItem): boolean {
  if (!Array.isArray(entries)) return false
  if (satelliteTransitItemMatchesHidden(item, hiddenEvents)) return false
  const exactJd = satelliteTransitExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return false
  for (let e = 0; e < entries.length; e++) {
    const entry = entries[e]
    if (entry === undefined || entry === null) continue
    if (entry.includeInCalendar !== true) continue
    if ((entry.condition.observer.planet ?? 'Earth').trim().toLowerCase() !== 'earth') continue
    const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
    for (let i = 0; i < items.length; i++) {
      const stored = items[i]
      if (stored === undefined || stored === null) continue
      if (!Number.isFinite(satelliteTransitExactJd(stored))) continue
      if (satelliteTransitSamePhysicalEvent(stored, item)) return true
    }
  }
  return false
}

export function sortAndCapSatelliteTransitSavedEntries(
  entries: Array<SatelliteTransitSavedEntry>): Array<SatelliteTransitSavedEntry> {
  const autoEntries: Array<SatelliteTransitSavedEntry> = []
  const normalEntries: Array<SatelliteTransitSavedEntry> = []
  const singleEntries: Array<SatelliteTransitSavedEntry> = []
  const source = Array.isArray(entries) ? entries.slice() : []
  source.sort((a: SatelliteTransitSavedEntry, b: SatelliteTransitSavedEntry) =>
    b.updatedAt - a.updatedAt)
  for (let i = 0; i < source.length; i++) {
    const entry = source[i]
    const isAuto = entry.id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || entry.autoSync === true
    if (isAuto) autoEntries.push(entry)
    else if (isSatelliteTransitSingleEventEntry(entry)) singleEntries.push(entry)
    else normalEntries.push(entry)
  }
  return autoEntries
    .concat(normalEntries.slice(0, SATELLITE_TRANSIT_SAVED_MAX_ENTRIES))
    .concat(singleEntries.slice(0, SATELLITE_TRANSIT_SAVED_MAX_SINGLE_ENTRIES))
}

export function satelliteTransitArchetype(catalogId: string, name: string): string {
  const cid = catalogId.trim()
  const hay = name.toLowerCase()
  if (cid === '25544' || hay.includes('iss') || hay.includes('zarya') || hay.includes('国际空间站')) return 'iss'
  if (cid === '48274' || hay.includes('css') || hay.includes('tianhe') || hay.includes('tiangong') ||
    hay.includes('天宫') || hay.includes('中国空间站')) return 'tiangong'
  if (cid === '20580' || hay.includes('hst') || hay.includes('hubble') || hay.includes('哈勃')) return 'telescope'
  if (hay.includes('noaa') || hay.includes('landsat') || hay.includes('aqua') || hay.includes('terra') ||
    hay.includes('sentinel') || hay.includes('风云')) return 'earth_obs'
  if (hay.includes('iridium') || hay.includes('intelsat') || hay.includes('天链')) return 'comms'
  return 'constellation'
}

export function satelliteTransitConditionFingerprint(condition: SatelliteTransitSavedCondition): string {
  const sats = condition.satellites.slice().sort().join(',')
  const targets = condition.targets.slice().sort().join(',')
  const obs = condition.observer
  return [
    (obs.planet || 'Earth').trim().toLowerCase(),
    obs.latitude.toFixed(4),
    obs.longitude.toFixed(4),
    obs.altitudeM.toFixed(1),
    condition.fromJd.toFixed(6),
    condition.toJd.toFixed(6),
    sats,
    targets,
    condition.customIds.trim(),
    condition.radiusKm.toFixed(1),
    condition.days.toFixed(3),
    condition.minAltitudeDeg.toFixed(1),
    condition.localVisibleOnly ? '1' : '0'
  ].join('|')
}

export function satelliteTransitSourceFingerprint(
  satellites?: Array<SatelliteTransitSourceStatus>,
  items?: Array<SatelliteTransitItem>
): string {
  const parts: Array<string> = []
  const sats = satellites !== undefined ? satellites.slice() : []
  sats.sort((a: SatelliteTransitSourceStatus, b: SatelliteTransitSourceStatus) =>
    (a.satelliteId ?? '').localeCompare(b.satelliteId ?? ''))
  for (let i = 0; i < sats.length; i++) {
    const s = sats[i]
    parts.push([
      'S', s.satelliteId ?? '', s.tleEpoch ?? '',
      s.oemAvailable === true ? '1' : '0', s.oemActiveNow === true ? '1' : '0',
      s.oemSource ?? '', s.oemOriginator ?? '', s.oemFrame ?? '', s.oemTimeSystem ?? '',
      s.oemValidFromUtc ?? '', s.oemValidUntilUtc ?? '',
      typeof s.oemPoints === 'number' ? s.oemPoints.toString() : '',
      typeof s.oemSegments === 'number' ? s.oemSegments.toString() : '',
      s.oemUserImported === true ? '1' : '0'
    ].join(':'))
  }
  if (items !== undefined && items.length > 0) {
    const revisions: Array<string> = []
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      const rev = [
        item.satelliteId ?? '', item.revision ?? '', item.propagationSource ?? '',
        item.oemSource ?? '', item.oemValidFromUtc ?? '', item.oemValidUntilUtc ?? '',
        typeof item.oemCatalogEpoch === 'number' ? item.oemCatalogEpoch.toString() : '',
        item.tleEpoch ?? ''
      ].join(':')
      revisions.push(rev)
    }
    revisions.sort()
    for (let i = 0; i < revisions.length; i++) parts.push('R:' + revisions[i])
  }
  return parts.length > 0 ? 'v1#' + parts.join(';') : 'v1#empty'
}

export function satelliteTransitResultId(fingerprint: string, generatedAt: number): string {
  const prefix = fingerprint.length > 0 ? fingerprint.substring(0, 12) : 'condition'
  return `res-${prefix}-${Math.max(0, Math.round(generatedAt))}`
}

function clampFinite(value: number, fallback: number, min: number, max: number): number {
  if (!Number.isFinite(value)) return fallback
  return Math.min(max, Math.max(min, value))
}

export function normalizeSatelliteTransitObserver(observer: SatelliteTransitSavedObserver): SatelliteTransitSavedObserver | undefined {
  if (observer === undefined || observer === null) return undefined
  if (typeof observer.latitude !== 'number' || !Number.isFinite(observer.latitude) ||
    observer.latitude < -90 || observer.latitude > 90) return undefined
  if (typeof observer.longitude !== 'number' || !Number.isFinite(observer.longitude) ||
    observer.longitude < -180 || observer.longitude > 180) return undefined
  const altitudeM = typeof observer.altitudeM === 'number' && Number.isFinite(observer.altitudeM)
    ? clampFinite(observer.altitudeM, 0, -500, 30000) : 0
  const planet = (observer.planet ?? 'Earth').trim()
  const label = observer.label !== undefined ? observer.label.trim() : ''
  const normalized: SatelliteTransitSavedObserver = {
    planet: planet.length > 0 ? planet : 'Earth',
    latitude: observer.latitude,
    longitude: observer.longitude,
    altitudeM: altitudeM
  }
  if (label.length > 0) normalized.label = label
  return normalized
}

export function normalizeSatelliteTransitCondition(
  condition: SatelliteTransitSavedCondition
): SatelliteTransitSavedCondition | undefined {
  if (condition === undefined || condition === null) return undefined
  const observer = normalizeSatelliteTransitObserver(condition.observer)
  if (observer === undefined) return undefined
  if (typeof condition.fromJd !== 'number' || !Number.isFinite(condition.fromJd) || condition.fromJd <= 0) return undefined
  if (typeof condition.toJd !== 'number' || !Number.isFinite(condition.toJd) || condition.toJd <= condition.fromJd) return undefined
  const satellites = Array.isArray(condition.satellites) ? condition.satellites.filter((v: string) => typeof v === 'string').slice() : []
  const targets = Array.isArray(condition.targets) ? condition.targets.filter((v: string) => typeof v === 'string').slice() : []
  return {
    observer: observer,
    fromJd: condition.fromJd,
    toJd: condition.toJd,
    satellites: satellites,
    targets: targets,
    customIds: typeof condition.customIds === 'string' ? condition.customIds : '',
    radiusKm: clampFinite(condition.radiusKm, 50, 0, 2000),
    days: clampFinite(condition.days, 15, 0.25, 15),
    minAltitudeDeg: clampFinite(condition.minAltitudeDeg, 0, 0, 90),
    localVisibleOnly: condition.localVisibleOnly === true
  }
}

export function normalizeSatelliteTransitResult(
  result: SatelliteTransitSavedResult
): SatelliteTransitSavedResult | undefined {
  if (result === undefined || result === null) return undefined
  const rawItems = Array.isArray(result.items) ? result.items : []
  const items: Array<SatelliteTransitItem> = []
  for (let i = 0; i < rawItems.length && items.length < SATELLITE_TRANSIT_SAVED_MAX_ITEMS; i++) {
    const item = rawItems[i]
    if (item !== undefined && item !== null && typeof item === 'object') {
      items.push(item)
    }
  }
  const warnings: Array<string> = []
  if (Array.isArray(result.warnings)) {
    for (let i = 0; i < result.warnings.length; i++) {
      if (typeof result.warnings[i] === 'string') warnings.push(result.warnings[i])
    }
  }
  const skipped: Array<string> = []
  if (Array.isArray(result.skippedSatellites)) {
    for (let i = 0; i < result.skippedSatellites.length; i++) {
      if (typeof result.skippedSatellites[i] === 'string') skipped.push(result.skippedSatellites[i])
    }
  }
  const generatedAt = typeof result.generatedAt === 'number' && Number.isFinite(result.generatedAt) && result.generatedAt > 0
    ? result.generatedAt : Date.now()
  const normalized: SatelliteTransitSavedResult = {
    resultId: typeof result.resultId === 'string' && result.resultId.length > 0
      ? result.resultId : satelliteTransitResultId('saved', generatedAt),
    generatedAt: generatedAt,
    sourceKind: typeof result.sourceKind === 'string' && result.sourceKind.length > 0 ? result.sourceKind : 'local-scan',
    warnings: warnings,
    skippedSatellites: skipped,
    eventCount: items.length,
    truncated: result.truncated === true || warnings.indexOf('scan-truncated') >= 0,
    items: items
  }
  if (typeof result.sourceFingerprint === 'string' && result.sourceFingerprint.length > 0) {
    normalized.sourceFingerprint = result.sourceFingerprint
  }
  if (typeof result.lastSuccessAt === 'number' && Number.isFinite(result.lastSuccessAt) && result.lastSuccessAt > 0) {
    normalized.lastSuccessAt = result.lastSuccessAt
  }
  if (typeof result.lastAttemptError === 'string' && result.lastAttemptError.length > 0) {
    normalized.lastAttemptError = result.lastAttemptError
  }
  if (result.stale === true) normalized.stale = true
  return normalized
}

export function normalizeSatelliteTransitSavedEntry(
  entry: SatelliteTransitSavedEntry
): SatelliteTransitSavedEntry | undefined {
  if (entry === undefined || entry === null) return undefined
  if (entry.schemaVersion !== SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION) return undefined
  if (typeof entry.id !== 'string' || entry.id.trim().length === 0) return undefined
  const condition = normalizeSatelliteTransitCondition(entry.condition)
  const result = normalizeSatelliteTransitResult(entry.result)
  if (condition === undefined || result === undefined) return undefined
  const id = entry.id.trim()
  const isSingle = entry.singleEvent === true
  const isAuto = !isSingle && (id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || entry.autoSync === true)
  let fingerprint = typeof entry.fingerprint === 'string' && entry.fingerprint.length > 0
    ? entry.fingerprint : ''
  if (fingerprint.length === 0) {
    if (isSingle && result.items.length > 0) {
      fingerprint = 'single|' + satelliteTransitEventIdentityKey(result.items[0])
    } else {
      fingerprint = satelliteTransitConditionFingerprint(condition)
    }
  }
  const normalized: SatelliteTransitSavedEntry = {
    schemaVersion: SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
    id: id,
    name: typeof entry.name === 'string' && entry.name.trim().length > 0
      ? entry.name.trim() : (isAuto ? '自动同步' : (isSingle ? '单条导入' : '卫星凌掩条件')),
    includeInCalendar: entry.includeInCalendar !== false,
    autoSync: isAuto,
    windowMode: isAuto || entry.windowMode === 'rolling' ? 'rolling' : 'fixed',
    autoUpdate: !isSingle && entry.autoUpdate === true,
    condition: condition,
    result: result,
    fingerprint: fingerprint,
    updatedAt: typeof entry.updatedAt === 'number' && Number.isFinite(entry.updatedAt) && entry.updatedAt > 0
      ? entry.updatedAt : Date.now()
  }
  if (isSingle) {
    normalized.windowMode = 'fixed'
    normalized.singleEvent = true
  }
  return normalized
}

function asRecord(value: Object | undefined): Record<string, Object> | undefined {
  if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) return undefined
  return value as Record<string, Object>
}

function stringField(rec: Record<string, Object>, key: string, fallback: string): string {
  const value = rec[key]
  return typeof value === 'string' ? value : fallback
}

function numberField(rec: Record<string, Object>, key: string, fallback: number): number {
  const value = rec[key]
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback
}

function boolField(rec: Record<string, Object>, key: string, fallback: boolean): boolean {
  const value = rec[key]
  return typeof value === 'boolean' ? value : fallback
}

function stringArrayField(rec: Record<string, Object>, key: string): Array<string> {
  const out: Array<string> = []
  const value = rec[key]
  if (!Array.isArray(value)) return out
  const src = value as Array<Object>
  for (let i = 0; i < src.length; i++) {
    if (typeof src[i] === 'string') out.push(String(src[i]))
  }
  return out
}

function parseCondition(raw: Record<string, Object>): SatelliteTransitSavedCondition | undefined {
  const obs = asRecord(raw['observer'])
  if (obs === undefined) return undefined
  const label = stringField(obs, 'label', '')
  const observer: SatelliteTransitSavedObserver = {
    planet: stringField(obs, 'planet', 'Earth'),
    latitude: numberField(obs, 'latitude', NaN),
    longitude: numberField(obs, 'longitude', NaN),
    altitudeM: numberField(obs, 'altitudeM', 0)
  }
  if (label.length > 0) observer.label = label
  const condition: SatelliteTransitSavedCondition = {
    observer: observer,
    fromJd: numberField(raw, 'fromJd', NaN),
    toJd: numberField(raw, 'toJd', NaN),
    satellites: stringArrayField(raw, 'satellites'),
    targets: stringArrayField(raw, 'targets'),
    customIds: stringField(raw, 'customIds', ''),
    radiusKm: numberField(raw, 'radiusKm', 50),
    days: numberField(raw, 'days', 15),
    minAltitudeDeg: numberField(raw, 'minAltitudeDeg', 0),
    localVisibleOnly: boolField(raw, 'localVisibleOnly', false)
  }
  return normalizeSatelliteTransitCondition(condition)
}

function parseResult(raw: Record<string, Object>): SatelliteTransitSavedResult | undefined {
  const rawItemsRaw = raw['items']
  const items: Array<SatelliteTransitItem> = []
  if (Array.isArray(rawItemsRaw)) {
    const src = rawItemsRaw as Array<Object>
    for (let i = 0; i < src.length && items.length < SATELLITE_TRANSIT_SAVED_MAX_ITEMS; i++) {
      const obj = asRecord(src[i])
      if (obj !== undefined) items.push(obj as Object as SatelliteTransitItem)
    }
  }
  const result: SatelliteTransitSavedResult = {
    resultId: stringField(raw, 'resultId', ''),
    generatedAt: numberField(raw, 'generatedAt', 0),
    sourceKind: stringField(raw, 'sourceKind', 'local-scan'),
    warnings: stringArrayField(raw, 'warnings'),
    skippedSatellites: stringArrayField(raw, 'skippedSatellites'),
    eventCount: numberField(raw, 'eventCount', items.length),
    truncated: boolField(raw, 'truncated', false),
    items: items
  }
  const sourceFingerprint = stringField(raw, 'sourceFingerprint', '')
  if (sourceFingerprint.length > 0) result.sourceFingerprint = sourceFingerprint
  const lastSuccessAt = numberField(raw, 'lastSuccessAt', 0)
  if (lastSuccessAt > 0) result.lastSuccessAt = lastSuccessAt
  const lastAttemptError = stringField(raw, 'lastAttemptError', '')
  if (lastAttemptError.length > 0) result.lastAttemptError = lastAttemptError
  if (boolField(raw, 'stale', false)) result.stale = true
  return normalizeSatelliteTransitResult(result)
}

export function parseSavedSatelliteTransitEntry(raw: Object): SatelliteTransitSavedEntry | undefined {
  const rec = asRecord(raw)
  if (rec === undefined) return undefined
  const condition = parseCondition(asRecord(rec['condition']) ?? {})
  const result = parseResult(asRecord(rec['result']) ?? {})
  if (condition === undefined || result === undefined) return undefined
  const windowModeRaw = stringField(rec, 'windowMode', 'fixed')
  const entry: SatelliteTransitSavedEntry = {
    schemaVersion: numberField(rec, 'schemaVersion', 0),
    id: stringField(rec, 'id', ''),
    name: stringField(rec, 'name', ''),
    includeInCalendar: boolField(rec, 'includeInCalendar', true),
    autoSync: boolField(rec, 'autoSync', false),
    windowMode: windowModeRaw === 'rolling' ? 'rolling' : 'fixed',
    autoUpdate: boolField(rec, 'autoUpdate', false),
    singleEvent: boolField(rec, 'singleEvent', false),
    condition: condition,
    result: result,
    fingerprint: stringField(rec, 'fingerprint', ''),
    updatedAt: numberField(rec, 'updatedAt', 0)
  }
  return normalizeSatelliteTransitSavedEntry(entry)
}

export function parseSavedSatelliteTransitFile(rawText: string): SatelliteTransitSavedFile | undefined {
  if (typeof rawText !== 'string' || rawText.trim().length === 0) return undefined
  let parsed: Object | undefined = undefined
  try {
    parsed = JSON.parse(rawText) as Object
  } catch (_err) {
    return undefined
  }
  const rec = asRecord(parsed)
  if (rec === undefined) return undefined
  if (numberField(rec, 'schemaVersion', 0) !== SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION) return undefined
  const rawEntries = rec['entries']
  if (!Array.isArray(rawEntries)) return undefined
  const src = rawEntries as Array<Object>
  const byId: Map<string, SatelliteTransitSavedEntry> = new Map<string, SatelliteTransitSavedEntry>()
  for (let i = 0; i < src.length; i++) {
    const entry = parseSavedSatelliteTransitEntry(src[i])
    if (entry === undefined) continue
    byId.set(entry.id, entry)
  }
  const entries = sortAndCapSatelliteTransitSavedEntries(Array.from(byId.values()))
  return {
    schemaVersion: SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
    autoSyncEnabled: boolField(rec, 'autoSyncEnabled', true),
    entries: entries,
    hiddenEvents: parseSatelliteTransitHiddenEvents(rec['hiddenEvents']),
    updatedAt: numberField(rec, 'updatedAt', 0)
  }
}

function parseSatelliteTransitHiddenEvents(raw: Object | undefined): Array<SatelliteTransitHiddenEvent> {
  const out: Array<SatelliteTransitHiddenEvent> = []
  if (!Array.isArray(raw)) return out
  const src = raw as Array<Object>
  for (let i = 0; i < src.length && out.length < SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS; i++) {
    const rec = asRecord(src[i])
    if (rec === undefined) continue
    const hidden = normalizeSatelliteTransitHiddenEvent({
      physicalId: stringField(rec, 'physicalId', ''),
      identityKey: stringField(rec, 'identityKey', ''),
      kind: stringField(rec, 'kind', ''),
      targetKey: stringField(rec, 'targetKey', ''),
      satelliteId: stringField(rec, 'satelliteId', ''),
      jd: numberField(rec, 'jd', 0),
      hiddenAt: numberField(rec, 'hiddenAt', 0)
    })
    if (hidden === undefined) continue
    let duplicate = false
    for (let j = 0; j < out.length; j++) {
      if (out[j].physicalId === hidden.physicalId && out[j].identityKey === hidden.identityKey) {
        duplicate = true
        break
      }
    }
    if (!duplicate) out.push(hidden)
  }
  return out
}

export function cloneSatelliteTransitItem(item: SatelliteTransitItem): SatelliteTransitItem {
  return JSON.parse(JSON.stringify(item)) as Object as SatelliteTransitItem
}

export function cloneSatelliteTransitSavedEntry(entry: SatelliteTransitSavedEntry): SatelliteTransitSavedEntry {
  return JSON.parse(JSON.stringify(entry)) as Object as SatelliteTransitSavedEntry
}

export function savedTransitSiteMatchesObserver(site: SatelliteTransitSavedSite | undefined,
  currentLatitude?: number, currentLongitude?: number, currentAltitudeM?: number): boolean {
  if (site === undefined) return false
  if (currentLatitude === undefined || currentLongitude === undefined) return false
  if (!Number.isFinite(currentLatitude) || !Number.isFinite(currentLongitude)) return false
  if (Math.abs(site.latitude - currentLatitude) > 0.05) return false
  if (Math.abs(site.longitude - currentLongitude) > 0.05) return false
  if (typeof site.altitudeM !== 'number' || !Number.isFinite(site.altitudeM)) return false
  if (currentAltitudeM !== undefined && Number.isFinite(currentAltitudeM) &&
    Math.abs(site.altitudeM - currentAltitudeM) > 500) return false
  return true
}

export function savedTransitItemMatchesObserver(event: AstronomyCalendarEvent,
  currentLatitude?: number, currentLongitude?: number, currentAltitudeM?: number): boolean {
  const meta = event.satelliteTransit
  if (meta === undefined) return false
  if (meta.localVisible !== true) return false
  if (meta.savedAtCurrentSite === true) return true
  return savedTransitSiteMatchesObserver(meta.savedSite, currentLatitude, currentLongitude, currentAltitudeM)
}

function formatSavedSiteLabel(site: SatelliteTransitSavedSite | undefined, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (site === undefined) return zh ? '保存地点' : 'saved site'
  const label = (site.label ?? '').trim()
  if (label.length > 0) return label
  return `${site.latitude.toFixed(3)}°, ${site.longitude.toFixed(3)}°, ${Math.round(site.altitudeM)} m`
}

function satelliteTransitSourceLabel(source: string | undefined, oemActive: boolean | undefined, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  const raw = (source ?? '').trim().toLowerCase()
  if (raw === 'oem' || (raw.length === 0 && oemActive === true)) return 'OEM'
  if (raw === 'hybrid') return zh ? 'OEM + TLE 混合' : 'OEM + TLE hybrid'
  if (raw === 'tle' || raw.length === 0) return 'TLE/SGP4'
  return raw.toUpperCase()
}

function satelliteTransitConfidenceLabel(confidence: string | undefined, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  const raw = (confidence ?? 'medium').trim().toLowerCase()
  if (raw === 'high') return zh ? '高' : 'high'
  if (raw === 'low') return zh ? '低' : 'low'
  return zh ? '中' : 'medium'
}

function savedTransitTitle(satName: string, targetKey: string, zh: boolean): string {
  if (targetKey === 'sun') return zh ? `${satName} 凌日` : `${satName} solar transit`
  if (targetKey === 'moon') return zh ? `${satName} 凌月` : `${satName} lunar transit`
  const targetZh = satelliteTransitTargetLabel(targetKey, 'zh')
  const targetEn = satelliteTransitTargetLabel(targetKey, 'en')
  return zh ? `${satName} 凌${targetZh}` : `${satName} ${targetEn} transit`
}

function savedTransitBody(meta: SatelliteTransitCalendarMeta, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  const conditionNames = meta.conditionNames.length > 0 ? meta.conditionNames.join(' / ') : meta.conditionName
  const siteLabel = formatSavedSiteLabel(meta.savedSite, language)
  const sourceLabel = satelliteTransitSourceLabel(meta.propagationSource, meta.oemActive, language)
  const confidence = satelliteTransitConfidenceLabel(meta.confidence, language)
  const visibility = meta.localVisible
    ? (meta.savedAtCurrentSite
      ? (zh ? '当前观测地可见' : 'visible from the current site')
      : (zh ? '保存地点可见' : 'visible from the saved site'))
    : (zh ? '保存地点未见凌' : 'no transit at the saved site')
  const partsZh: Array<string> = []
  const partsEn: Array<string> = []
  partsZh.push(`条件「${conditionNames}」`)
  partsEn.push(`Condition "${conditionNames}"`)
  partsZh.push(`按保存地点 ${siteLabel} 计算 · ${visibility}`)
  partsEn.push(`computed for saved site ${siteLabel} · ${visibility}`)
  if (meta.durationSec !== undefined && Number.isFinite(meta.durationSec) && meta.durationSec > 0) {
    partsZh.push(`持续 ${meta.durationSec.toFixed(1)} 秒`)
    partsEn.push(`duration ${meta.durationSec.toFixed(1)} s`)
  }
  if (meta.targetAltitudeDeg !== undefined && Number.isFinite(meta.targetAltitudeDeg)) {
    partsZh.push(`目标高度 ${meta.targetAltitudeDeg.toFixed(1)}°`)
    partsEn.push(`target altitude ${meta.targetAltitudeDeg.toFixed(1)}°`)
  }
  partsZh.push(`来源 ${sourceLabel} · 置信度 ${confidence}`)
  partsEn.push(`source ${sourceLabel} · confidence ${confidence}`)
  if (meta.stale === true) {
    partsZh.push('星历已更新，需重新计算')
    partsEn.push('ephemeris updated; recompute recommended')
  }
  if (meta.targetKey === 'sun') {
    partsZh.push('观测太阳请使用合格滤光设备，禁止肉眼直视')
    partsEn.push('Use certified solar filters; never view the Sun with naked eyes')
  }
  return zh ? partsZh.join('；') + '。' : partsEn.join('; ') + '.'
}

export function satelliteTransitCalendarEventFromSavedItem(
  entry: SatelliteTransitSavedEntry,
  item: SatelliteTransitItem,
  language: string,
  currentLatitude?: number,
  currentLongitude?: number,
  currentAltitudeM?: number
): AstronomyCalendarEvent | undefined {
  const exactJd = satelliteTransitExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return undefined
  const at = Math.round((exactJd - 2440587.5) * 86400000)
  if (!Number.isFinite(at)) return undefined
  const zh = language.toLowerCase().startsWith('zh')
  const kind = satelliteTransitKindForItem(item)
  const targetKey = satelliteTransitTargetKey(item)
  const targetEnglish = satelliteTransitTargetEnglish(targetKey)
  const targetLabel = satelliteTransitTargetLabel(targetKey, language)
  const satId = (item.satelliteId ?? item.occulter ?? '').trim()
  const satRawName = (item.satelliteName ?? '').trim()
  const satEnglishName = (item.satelliteEnglishName ?? item.satelliteName ?? '').trim()
  const satName = satRawName.length > 0 ? satRawName : (satId.length > 0 ? satId : (item.title ?? (zh ? '卫星' : 'Satellite')))
  const satDisplayNameRaw = localizedSatelliteDisplayName(satRawName, satEnglishName, satId, zh)
  const satDisplayName = satDisplayNameRaw.length > 0 ? satDisplayNameRaw : satName
  const physicalId = satelliteTransitPhysicalId(item)
  const observer = entry.condition.observer
  const savedSite: SatelliteTransitSavedSite = {
    latitude: observer.latitude,
    longitude: observer.longitude,
    altitudeM: observer.altitudeM
  }
  if (observer.label !== undefined && observer.label.trim().length > 0) savedSite.label = observer.label.trim()
  const durationSec = typeof item.durationSec === 'number' && Number.isFinite(item.durationSec)
    ? item.durationSec
    : (typeof item.local?.durationSec === 'number' && Number.isFinite(item.local.durationSec) ? item.local.durationSec : undefined)
  const ingressRaw = item.ingressJd ?? item.local?.ingressJd
  const egressRaw = item.egressJd ?? item.local?.egressJd
  let ingressAt: number | undefined = undefined
  let egressAt: number | undefined = undefined
  if (typeof ingressRaw === 'number' && Number.isFinite(ingressRaw) && ingressRaw > 0) {
    ingressAt = Math.round((ingressRaw - 2440587.5) * 86400000)
  }
  if (typeof egressRaw === 'number' && Number.isFinite(egressRaw) && egressRaw > 0) {
    egressAt = Math.round((egressRaw - 2440587.5) * 86400000)
  }
  const meta: SatelliteTransitCalendarMeta = {
    physicalId: physicalId,
    conditionId: entry.id,
    conditionName: entry.name,
    conditionNames: [entry.name],
    satelliteId: satId,
    satelliteName: satName,
    targetKey: targetKey,
    targetLabel: targetLabel,
    ingressAt: ingressAt,
    egressAt: egressAt,
    durationSec: durationSec,
    localVisible: item.localVisible === true,
    targetAltitudeDeg: typeof item.targetAltitudeDeg === 'number' && Number.isFinite(item.targetAltitudeDeg)
      ? item.targetAltitudeDeg : (typeof item.local?.targetAltitudeDeg === 'number' ? item.local.targetAltitudeDeg : undefined),
    sunAltitudeDeg: typeof item.sunAltitudeDeg === 'number' && Number.isFinite(item.sunAltitudeDeg)
      ? item.sunAltitudeDeg : (typeof item.local?.sunAltitudeDeg === 'number' ? item.local.sunAltitudeDeg : undefined),
    separationDeg: typeof item.separationDeg === 'number' && Number.isFinite(item.separationDeg)
      ? item.separationDeg : undefined,
    propagationSource: item.propagationSource,
    oemActive: item.oemActive,
    confidence: item.confidence,
    generatedAt: entry.result.generatedAt,
    geometryAvailable: item.geometryAvailable === true,
    savedSite: savedSite,
    savedAtCurrentSite: savedTransitSiteMatchesObserver(savedSite, currentLatitude, currentLongitude, currentAltitudeM),
    revision: item.revision,
    oemCatalogEpoch: item.oemCatalogEpoch,
    resultItem: item
  }
  if (typeof entry.condition.radiusKm === 'number' && Number.isFinite(entry.condition.radiusKm)) {
    meta.radiusKm = Math.max(0, entry.condition.radiusKm)
  }
  if (entry.result.stale === true) meta.stale = true
  const event: AstronomyCalendarEvent = {
    id: physicalId,
    kind: kind,
    title: savedTransitTitle(satDisplayName, targetKey, zh),
    at: at,
    jd: exactJd,
    body: '',
    target: targetEnglish,
    panel: 'astro',
    tab: 10,
    timeScale: 'UT',
    subtype: targetKey,
    observerPlanet: 'Earth',
    satCatalogId: satId,
    satArchetype: satelliteTransitArchetype(satId, satName),
    satVisible: item.localVisible === true,
    satDurationSec: durationSec,
    satStartAt: ingressAt,
    satEndAt: egressAt,
    satelliteTransit: meta
  }
  event.body = savedTransitBody(meta, language)
  return event
}

export function mergeSavedTransitConditionName(target: AstronomyCalendarEvent, name: string): void {
  const meta = target.satelliteTransit
  if (meta === undefined) return
  const clean = name.trim()
  if (clean.length === 0) return
  if (meta.conditionNames.indexOf(clean) < 0) meta.conditionNames.push(clean)
  if (meta.conditionName.length === 0) meta.conditionName = clean
}

export function calendarEventsFromSavedSatelliteTransits(
  entries: Array<SatelliteTransitSavedEntry>,
  rangeStartMs: number,
  rangeEndMs: number,
  language: string,
  currentLatitude?: number,
  currentLongitude?: number,
  currentAltitudeM?: number,
  localVisibleOnly: boolean = false,
  requireCurrentSite: boolean = false,
  hiddenEvents: Array<SatelliteTransitHiddenEvent> = []
): Array<AstronomyCalendarEvent> {
  const events: Array<AstronomyCalendarEvent> = []
  const byId: Map<string, AstronomyCalendarEvent> = new Map<string, AstronomyCalendarEvent>()
  const bySecondKey: Map<string, AstronomyCalendarEvent> = new Map<string, AstronomyCalendarEvent>()
  if (!Array.isArray(entries) || entries.length === 0) return events
  for (let e = 0; e < entries.length; e++) {
    const entry = entries[e]
    if (entry === undefined || entry === null) continue
    if (entry.includeInCalendar !== true) continue
    if ((entry.condition.observer.planet ?? 'Earth').trim().toLowerCase() !== 'earth') continue
    const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      if (item === undefined || item === null) continue
      if (satelliteTransitItemMatchesHidden(item, hiddenEvents)) continue
      if (localVisibleOnly && item.localVisible !== true) continue
      const candidate = satelliteTransitCalendarEventFromSavedItem(entry, item, language,
        currentLatitude, currentLongitude, currentAltitudeM)
      if (candidate === undefined) continue
      if (requireCurrentSite && candidate.satelliteTransit !== undefined &&
        candidate.satelliteTransit.savedAtCurrentSite !== true) continue
      if (!Number.isFinite(rangeStartMs) || candidate.at < rangeStartMs || candidate.at >= rangeEndMs) continue
      const idKey = candidate.id
      const meta = candidate.satelliteTransit
      let secondKey = idKey
      if (meta !== undefined) {
        secondKey = satelliteTransitEventIdentityKey(item)
      }
      const existing = byId.get(idKey) ?? bySecondKey.get(secondKey)
      if (existing === undefined) {
        events.push(candidate)
        byId.set(idKey, candidate)
        bySecondKey.set(secondKey, candidate)
        continue
      }
      mergeSavedTransitConditionName(existing, entry.name)
      const existingMeta = existing.satelliteTransit
      const candidateMeta = candidate.satelliteTransit
      if (existingMeta !== undefined && candidateMeta !== undefined &&
        existingMeta.localVisible !== true && candidateMeta.localVisible === true) {
        // Prefer the locally visible snapshot when the same physical event came from
        // multiple saved conditions; keep merged condition names on the replacement.
        for (let n = 0; n < existingMeta.conditionNames.length; n++) {
          mergeSavedTransitConditionName(candidate, existingMeta.conditionNames[n])
        }
        const idx = events.indexOf(existing)
        if (idx >= 0) events[idx] = candidate
        byId.set(idKey, candidate)
        bySecondKey.set(secondKey, candidate)
      }
    }
  }
  for (let i = 0; i < events.length; i++) {
    const ev = events[i]
    if (ev.satelliteTransit !== undefined) ev.body = savedTransitBody(ev.satelliteTransit, language)
  }
  events.sort((left: AstronomyCalendarEvent, right: AstronomyCalendarEvent) =>
    left.at - right.at || left.id.localeCompare(right.id))
  return events
}

export function findSavedTransitMatch(entries: Array<SatelliteTransitSavedEntry>, eventId: string,
  preferredConditionId: string = ''): SatelliteTransitSavedMatch | undefined {
  const clean = eventId.trim()
  if (clean.length === 0 || !Array.isArray(entries)) return undefined
  if (preferredConditionId.length > 0) {
    for (let e = 0; e < entries.length; e++) {
      const entry = entries[e]
      if (entry.id !== preferredConditionId) continue
      const items = entry.result.items
      for (let i = 0; i < items.length; i++) {
        const item = items[i]
        if (item.id === clean || satelliteTransitPhysicalId(item) === clean) {
          return { entry: entry, item: item }
        }
      }
    }
  }
  for (let e = 0; e < entries.length; e++) {
    const entry = entries[e]
    const items = entry.result.items
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      if (item.id === clean || satelliteTransitPhysicalId(item) === clean) {
        return { entry: entry, item: item }
      }
    }
  }
  return undefined
}

export function listSavedTransitConditions(entries: Array<SatelliteTransitSavedEntry>): Array<string> {
  const names: Array<string> = []
  for (let i = 0; i < entries.length; i++) {
    if (entries[i].includeInCalendar && entries[i].name.trim().length > 0) names.push(entries[i].name.trim())
  }
  return names
}

export interface SatelliteTransitSavedRecomputeWindow {
  rolling: boolean
  fromJd: number
  toJd: number
  days: number
}

// 自动重算（滚动自动条目，或星历更新自动触发的固定条目）最多覆盖 5 天；
// 用户手动重算固定条目保持最多 15 天。自动触发的固定条目同样把 toJd 收敛到 5 天窗口内。
export function satelliteTransitSavedRecomputeWindow(rolling: boolean, autoTriggered: boolean,
  nowJd: number, conditionFromJd: number, conditionToJd: number, conditionDays: number): SatelliteTransitSavedRecomputeWindow {
  const requestedDays = Number.isFinite(conditionDays) ? conditionDays : 15
  const maxDays = rolling || autoTriggered ? SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS : 15
  const days = Math.max(0.25, Math.min(maxDays, requestedDays))
  if (rolling) {
    const from = Number.isFinite(nowJd) && nowJd > 0 ? nowJd : 0
    const out: SatelliteTransitSavedRecomputeWindow = { rolling: true, fromJd: from, toJd: from + days, days: days }
    return out
  }
  const from = Number.isFinite(conditionFromJd) && conditionFromJd > 0 ? conditionFromJd : nowJd
  const to = autoTriggered || !Number.isFinite(conditionToJd) || conditionToJd <= from
    ? from + days : conditionToJd
  const out: SatelliteTransitSavedRecomputeWindow = { rolling: false, fromJd: from, toJd: to, days: days }
  return out
}
