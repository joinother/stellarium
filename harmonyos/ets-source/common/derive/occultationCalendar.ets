// Saved occultation forecast condition snapshots, schema validation and pure calendar projection.
// All local; no network/NAPI/UI/store dependencies so Node tests can execute it directly.
import type { OccultationForecastItem } from '../../pages/StellariumTypes'
import type {
  OccultationCalendarCondition,
  OccultationCalendarEntry,
  OccultationCalendarFile,
  OccultationCalendarHiddenEvent,
  OccultationCalendarMatch,
  OccultationCalendarMeta,
  OccultationCalendarObserver,
  OccultationCalendarResult,
  OccultationCalendarSnapshot
} from '../types/OccultationCalendarTypes'
import type { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'
import type { OccultationForecastSourceInfo } from './occultationResultView'
import {
  occultationForecastTitle,
  occultationResultText
} from './occultationResultView'
import { occultationUtcToken } from './occultationEvents'

export const OCCULTATION_CALENDAR_SCHEMA_VERSION: number = 1
export const OCCULTATION_CALENDAR_FILE_NAME: string = 'occultation_calendar_v1.json'
export const OCCULTATION_CALENDAR_MAX_ENTRIES: number = 12
export const OCCULTATION_CALENDAR_MAX_SINGLE_ENTRIES: number = 40
export const OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS: number = 200
export const OCCULTATION_CALENDAR_MAX_ITEMS: number = 120
export const OCCULTATION_EVENT_MATCH_WINDOW_SEC: number = 1800
export const OCCULTATION_CALENDAR_MAX_FILE_BYTES: number = 8 * 1024 * 1024
export const OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID: string = 'auto-lunar-bright'
export const OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG: number = 3.0
export const OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS: number = 30
export const OCCULTATION_CALENDAR_AUTO_LUNAR_MIN_ALT: number = 10
export const OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_SUN_ALT: number = -6
export const OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_DISTANCE_KM: number = 300

export const OCCULTATION_FORECAST_KINDS: Array<string> = [
  'lunar-occultation',
  'lunar-planet-occultation',
  'planet-star-occultation',
  'planet-satellite-occultation',
  'asteroid-occultation',
  'unknown-occultation'
]

export function isOccultationForecastKind(kind: string): boolean {
  return OCCULTATION_FORECAST_KINDS.indexOf(kind.trim().toLowerCase()) >= 0
}

function clampFinite(value: number, fallback: number, min: number, max: number): number {
  if (!Number.isFinite(value)) return fallback
  return Math.min(max, Math.max(min, value))
}

function trimmedString(value: string | undefined, fallback: string): string {
  if (typeof value !== 'string') return fallback
  const clean = value.trim()
  return clean.length > 0 ? clean : fallback
}

function slugKey(value: string): string {
  const lower = value.trim().toLowerCase()
  let out = ''
  let lastDash = false
  for (let i = 0; i < lower.length; i++) {
    const code = lower.charCodeAt(i)
    const ok = (code >= 48 && code <= 57) || (code >= 97 && code <= 122)
    if (ok) {
      out += lower.charAt(i)
      lastDash = false
    } else if (!lastDash && out.length > 0) {
      out += '-'
      lastDash = true
    }
  }
  while (out.length > 0 && out.endsWith('-')) out = out.slice(0, out.length - 1)
  return out.length > 0 ? out : 'target'
}

export function occultationItemExactJd(item: OccultationForecastItem): number {
  if (typeof item.maxJd === 'number' && Number.isFinite(item.maxJd) && item.maxJd > 0) return item.maxJd
  if (typeof item.jd === 'number' && Number.isFinite(item.jd) && item.jd > 0) return item.jd
  return NaN
}

function occultationItemKindKey(item: OccultationForecastItem): string {
  return trimmedString(item.kind, 'lunar-occultation').trim().toLowerCase()
}

function occultationItemTargetSlug(item: OccultationForecastItem): string {
  return slugKey((item.target ?? '').trim())
}

function occultationItemOcculterSlug(item: OccultationForecastItem): string {
  return slugKey((item.occulter ?? '').trim())
}

export function occultationEventIdentityKey(item: OccultationForecastItem): string {
  const jd = occultationItemExactJd(item)
  const second = Number.isFinite(jd) ? Math.round(jd * 86400) : 0
  return `${occultationItemKindKey(item)}|${occultationItemTargetSlug(item)}|` +
    `${occultationItemOcculterSlug(item)}|${second}`
}

export function occultationEventSamePhysical(left: OccultationForecastItem,
  right: OccultationForecastItem): boolean {
  if (occultationForecastPhysicalId(left) === occultationForecastPhysicalId(right)) return true
  if (occultationEventIdentityKey(left) === occultationEventIdentityKey(right)) return true
  if (occultationItemKindKey(left) !== occultationItemKindKey(right)) return false
  if (occultationItemTargetSlug(left) !== occultationItemTargetSlug(right)) return false
  if (occultationItemOcculterSlug(left) !== occultationItemOcculterSlug(right)) return false
  const leftJd = occultationItemExactJd(left)
  const rightJd = occultationItemExactJd(right)
  if (!Number.isFinite(leftJd) || !Number.isFinite(rightJd)) return false
  return Math.abs(leftJd - rightJd) * 86400 <= OCCULTATION_EVENT_MATCH_WINDOW_SEC
}

export function occultationHiddenEventForItem(item: OccultationForecastItem,
  hiddenAt: number = Date.now()): OccultationCalendarHiddenEvent {
  const jd = occultationItemExactJd(item)
  const event: OccultationCalendarHiddenEvent = {
    physicalId: occultationForecastPhysicalId(item),
    identityKey: occultationEventIdentityKey(item),
    kind: occultationItemKindKey(item),
    targetKey: occultationItemTargetSlug(item),
    occulterKey: occultationItemOcculterSlug(item),
    jd: Number.isFinite(jd) && jd > 0 ? jd : 0,
    hiddenAt: Number.isFinite(hiddenAt) && hiddenAt > 0 ? Math.round(hiddenAt) : Date.now()
  }
  return event
}

export function normalizeOccultationHiddenEvent(
  raw: OccultationCalendarHiddenEvent | undefined
): OccultationCalendarHiddenEvent | undefined {
  if (raw === undefined || raw === null) return undefined
  const physicalId = typeof raw.physicalId === 'string' ? raw.physicalId.trim() : ''
  const identityKey = typeof raw.identityKey === 'string' ? raw.identityKey.trim() : ''
  if (physicalId.length === 0 && identityKey.length === 0) return undefined
  const jd = typeof raw.jd === 'number' && Number.isFinite(raw.jd) && raw.jd > 0 ? raw.jd : 0
  const hiddenAt = typeof raw.hiddenAt === 'number' && Number.isFinite(raw.hiddenAt) && raw.hiddenAt > 0
    ? Math.round(raw.hiddenAt) : Date.now()
  const normalized: OccultationCalendarHiddenEvent = {
    physicalId: physicalId,
    identityKey: identityKey,
    kind: typeof raw.kind === 'string' ? raw.kind.trim() : '',
    targetKey: typeof raw.targetKey === 'string' ? raw.targetKey.trim() : '',
    occulterKey: typeof raw.occulterKey === 'string' ? raw.occulterKey.trim() : '',
    jd: jd,
    hiddenAt: hiddenAt
  }
  return normalized
}

export function occultationHiddenMatchesItem(hidden: OccultationCalendarHiddenEvent,
  item: OccultationForecastItem): boolean {
  if (hidden.physicalId.length > 0 && hidden.physicalId === occultationForecastPhysicalId(item)) return true
  if (hidden.identityKey.length > 0 && hidden.identityKey === occultationEventIdentityKey(item)) return true
  if (hidden.kind.length > 0 && hidden.kind !== occultationItemKindKey(item)) return false
  if (hidden.targetKey.length > 0 && hidden.targetKey !== occultationItemTargetSlug(item)) return false
  if (hidden.occulterKey.length > 0 && hidden.occulterKey !== occultationItemOcculterSlug(item)) return false
  const itemJd = occultationItemExactJd(item)
  if (hidden.jd <= 0 || !Number.isFinite(itemJd) || itemJd <= 0) return false
  return Math.abs(hidden.jd - itemJd) * 86400 <= OCCULTATION_EVENT_MATCH_WINDOW_SEC
}

export function occultationItemMatchesHidden(item: OccultationForecastItem,
  hiddenEvents: Array<OccultationCalendarHiddenEvent>): boolean {
  if (!Array.isArray(hiddenEvents) || hiddenEvents.length === 0) return false
  for (let i = 0; i < hiddenEvents.length; i++) {
    if (occultationHiddenMatchesItem(hiddenEvents[i], item)) return true
  }
  return false
}

export function isOccultationSingleEventEntry(entry: OccultationCalendarEntry): boolean {
  return entry.singleEvent === true
}

export function occultationSingleEntryId(item: OccultationForecastItem): string {
  return 'single-occ-' + occultationConditionHash(occultationEventIdentityKey(item))
}

function buildSingleOccultationCondition(base: OccultationCalendarCondition,
  exactJd: number): OccultationCalendarCondition | undefined {
  const raw: OccultationCalendarCondition = {
    observer: base.observer,
    fromJd: exactJd,
    toJd: exactJd + 1,
    days: 1,
    predictorKind: base.predictorKind,
    occulter: base.occulter,
    targetType: base.targetType,
    magLimit: base.magLimit,
    minAltitudeDeg: base.minAltitudeDeg,
    maxSunAltitudeDeg: base.maxSunAltitudeDeg,
    maxDistanceKm: base.maxDistanceKm,
    minDurationSec: base.minDurationSec,
    minDiameterKm: base.minDiameterKm,
    minDropMag: base.minDropMag,
    objectQuery: base.objectQuery,
    kindFilter: base.kindFilter,
    localVisibleOnly: false,
    sourceMode: base.sourceMode
  }
  return normalizeOccultationCalendarCondition(raw)
}

export function buildOccultationCalendarSingleEntry(item: OccultationForecastItem,
  baseCondition: OccultationCalendarCondition, baseResult: OccultationCalendarResult,
  name: string, now: number = Date.now()): OccultationCalendarEntry | undefined {
  const exactJd = occultationItemExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return undefined
  const condition = buildSingleOccultationCondition(baseCondition, exactJd)
  if (condition === undefined) return undefined
  const fingerprint = 'single|' + occultationEventIdentityKey(item)
  const stamp = Number.isFinite(now) && now > 0 ? Math.round(now) : Date.now()
  const result: OccultationCalendarResult = {
    resultId: occultationResultId(fingerprint, stamp),
    generatedAt: stamp,
    sourceKind: trimmedString(baseResult.sourceKind, 'local-predict'),
    provider: trimmedString(baseResult.provider, ''),
    product: trimmedString(baseResult.product, ''),
    version: trimmedString(baseResult.version, ''),
    license: trimmedString(baseResult.license, ''),
    attribution: trimmedString(baseResult.attribution, ''),
    updatedAt: trimmedString(baseResult.updatedAt, ''),
    eventCount: 1,
    truncated: false,
    lastSuccessAt: stamp,
    items: [cloneOccultationCalendarItem(item)]
  }
  const cleanName = name.trim()
  const entry: OccultationCalendarEntry = {
    schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
    id: occultationSingleEntryId(item),
    name: cleanName.length > 0 ? cleanName : '单条导入',
    includeInCalendar: true,
    autoSync: false,
    windowMode: 'fixed',
    singleEvent: true,
    condition: condition,
    result: result,
    fingerprint: fingerprint,
    updatedAt: stamp
  }
  return entry
}

export function occultationEventIncludedInCalendar(entries: Array<OccultationCalendarEntry>,
  hiddenEvents: Array<OccultationCalendarHiddenEvent>, item: OccultationForecastItem): boolean {
  if (!Array.isArray(entries)) return false
  if (occultationItemMatchesHidden(item, hiddenEvents)) return false
  const exactJd = occultationItemExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return false
  for (let e = 0; e < entries.length; e++) {
    const entry = entries[e]
    if (entry === undefined || entry === null) continue
    if (entry.includeInCalendar !== true) continue
    if (trimmedString(entry.condition.observer.planet, 'Earth').toLowerCase() !== 'earth') continue
    const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
    for (let i = 0; i < items.length; i++) {
      const stored = items[i]
      if (stored === undefined || stored === null) continue
      if (!Number.isFinite(occultationItemExactJd(stored))) continue
      if (occultationEventSamePhysical(stored, item)) return true
    }
  }
  return false
}

export function sortAndCapOccultationCalendarEntries(
  entries: Array<OccultationCalendarEntry>): Array<OccultationCalendarEntry> {
  const autoEntries: Array<OccultationCalendarEntry> = []
  const normalEntries: Array<OccultationCalendarEntry> = []
  const singleEntries: Array<OccultationCalendarEntry> = []
  const source = Array.isArray(entries) ? entries.slice() : []
  source.sort((a: OccultationCalendarEntry, b: OccultationCalendarEntry) => b.updatedAt - a.updatedAt)
  for (let i = 0; i < source.length; i++) {
    const entry = source[i]
    const isAuto = entry.id === OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID || entry.autoSync === true
    if (isAuto) autoEntries.push(entry)
    else if (isOccultationSingleEventEntry(entry)) singleEntries.push(entry)
    else normalEntries.push(entry)
  }
  return autoEntries
    .concat(normalEntries.slice(0, OCCULTATION_CALENDAR_MAX_ENTRIES))
    .concat(singleEntries.slice(0, OCCULTATION_CALENDAR_MAX_SINGLE_ENTRIES))
}

export function occultationForecastPhysicalId(item: OccultationForecastItem): string {
  const explicit = (item.id ?? '').trim()
  if (explicit.length > 0) return explicit
  const kind = trimmedString(item.kind, 'lunar-occultation')
  const target = slugKey(trimmedString(item.target, 'target'))
  const occulter = slugKey(trimmedString(item.occulterId ?? item.occulter, 'occulter'))
  const jd = occultationItemExactJd(item)
  return `occl:${kind}:${target}:${occulter}:${occultationUtcToken(jd)}`
}

export function normalizeOccultationCalendarObserver(
  observer: OccultationCalendarObserver | undefined
): OccultationCalendarObserver | undefined {
  if (observer === undefined || observer === null) return undefined
  if (typeof observer.latitude !== 'number' || !Number.isFinite(observer.latitude) ||
    observer.latitude < -90 || observer.latitude > 90) return undefined
  if (typeof observer.longitude !== 'number' || !Number.isFinite(observer.longitude) ||
    observer.longitude < -180 || observer.longitude > 180) return undefined
  const altitudeM = typeof observer.altitudeM === 'number' && Number.isFinite(observer.altitudeM)
    ? clampFinite(observer.altitudeM, 0, -500, 30000) : 0
  const planet = trimmedString(observer.planet, 'Earth')
  const label = typeof observer.label === 'string' ? observer.label.trim() : ''
  const normalized: OccultationCalendarObserver = {
    planet: planet,
    latitude: observer.latitude,
    longitude: observer.longitude,
    altitudeM: altitudeM
  }
  if (label.length > 0) normalized.label = label
  return normalized
}

export function normalizeOccultationCalendarCondition(
  condition: OccultationCalendarCondition
): OccultationCalendarCondition | undefined {
  if (condition === undefined || condition === null) return undefined
  const observer = normalizeOccultationCalendarObserver(condition.observer)
  if (observer === undefined) return undefined
  if (typeof condition.fromJd !== 'number' || !Number.isFinite(condition.fromJd) || condition.fromJd <= 0) return undefined
  if (typeof condition.toJd !== 'number' || !Number.isFinite(condition.toJd) || condition.toJd <= condition.fromJd) return undefined
  const sourceMode = trimmedString(condition.sourceMode, 'local-predict') === 'imported-forecast'
    ? 'imported-forecast' : 'local-predict'
  return {
    observer: observer,
    fromJd: condition.fromJd,
    toJd: condition.toJd,
    days: clampFinite(condition.days, 30, 1, 180),
    predictorKind: trimmedString(condition.predictorKind, 'lunar-occultation'),
    occulter: trimmedString(condition.occulter, 'moon'),
    targetType: trimmedString(condition.targetType, 'star'),
    magLimit: clampFinite(condition.magLimit, 10, 0, 15),
    minAltitudeDeg: clampFinite(condition.minAltitudeDeg, 10, -90, 90),
    maxSunAltitudeDeg: clampFinite(condition.maxSunAltitudeDeg, -6, -90, 90),
    maxDistanceKm: clampFinite(condition.maxDistanceKm, 300, 10, 5000),
    minDurationSec: clampFinite(condition.minDurationSec, 0, 0, 100000),
    minDiameterKm: clampFinite(condition.minDiameterKm, 0, 0, 100000),
    minDropMag: clampFinite(condition.minDropMag, 0, 0, 30),
    objectQuery: typeof condition.objectQuery === 'string' ? condition.objectQuery.trim() : '',
    kindFilter: trimmedString(condition.kindFilter, 'all'),
    localVisibleOnly: condition.localVisibleOnly === true,
    sourceMode: sourceMode
  }
}

function normalizeOccultationItems(rawItems: Array<OccultationForecastItem>): Array<OccultationForecastItem> {
  const items: Array<OccultationForecastItem> = []
  if (!Array.isArray(rawItems)) return items
  for (let i = 0; i < rawItems.length && items.length < OCCULTATION_CALENDAR_MAX_ITEMS; i++) {
    const item = rawItems[i]
    if (item === undefined || item === null || typeof item !== 'object') continue
    if (!Number.isFinite(occultationItemExactJd(item))) continue
    items.push(cloneOccultationCalendarItem(item))
  }
  return items
}

export function normalizeOccultationCalendarResult(
  result: OccultationCalendarResult
): OccultationCalendarResult | undefined {
  if (result === undefined || result === null) return undefined
  const items = normalizeOccultationItems(Array.isArray(result.items) ? result.items : [])
  const generatedAt = typeof result.generatedAt === 'number' && Number.isFinite(result.generatedAt) &&
    result.generatedAt > 0 ? result.generatedAt : Date.now()
  const normalized: OccultationCalendarResult = {
    resultId: trimmedString(result.resultId, occultationResultId('saved', generatedAt)),
    generatedAt: generatedAt,
    sourceKind: trimmedString(result.sourceKind, 'local-predict'),
    provider: typeof result.provider === 'string' ? result.provider.trim() : '',
    product: typeof result.product === 'string' ? result.product.trim() : '',
    version: typeof result.version === 'string' ? result.version.trim() : '',
    license: typeof result.license === 'string' ? result.license.trim() : '',
    attribution: typeof result.attribution === 'string' ? result.attribution.trim() : '',
    updatedAt: typeof result.updatedAt === 'string' ? result.updatedAt.trim() : '',
    eventCount: items.length,
    truncated: result.truncated === true,
    items: items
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

export function occultationConditionFingerprint(condition: OccultationCalendarCondition): string {
  const obs = condition.observer
  return [
    trimmedString(obs.planet, 'Earth').toLowerCase(),
    obs.latitude.toFixed(4),
    obs.longitude.toFixed(4),
    obs.altitudeM.toFixed(1),
    condition.predictorKind.trim().toLowerCase(),
    condition.occulter.trim().toLowerCase(),
    condition.targetType.trim().toLowerCase(),
    condition.magLimit.toFixed(2),
    condition.minAltitudeDeg.toFixed(1),
    condition.maxSunAltitudeDeg.toFixed(1),
    condition.maxDistanceKm.toFixed(0),
    condition.minDurationSec.toFixed(1),
    condition.minDiameterKm.toFixed(1),
    condition.minDropMag.toFixed(2),
    condition.objectQuery.trim().toLowerCase(),
    condition.kindFilter.trim().toLowerCase(),
    condition.localVisibleOnly ? '1' : '0',
    condition.sourceMode,
    condition.days.toFixed(1)
  ].join('|')
}

export function occultationResultId(fingerprint: string, generatedAt: number): string {
  const prefix = fingerprint.length > 0 ? fingerprint.substring(0, 12) : 'condition'
  return `occ-res-${prefix}-${Math.max(0, Math.round(generatedAt))}`
}

export function occultationConditionHash(fingerprint: string): string {
  let hash = 2166136261
  for (let i = 0; i < fingerprint.length; i++) {
    hash ^= fingerprint.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return (hash >>> 0).toString(16)
}

export function normalizeOccultationCalendarEntry(
  entry: OccultationCalendarEntry
): OccultationCalendarEntry | undefined {
  if (entry === undefined || entry === null) return undefined
  if (entry.schemaVersion !== OCCULTATION_CALENDAR_SCHEMA_VERSION) return undefined
  if (typeof entry.id !== 'string' || entry.id.trim().length === 0) return undefined
  const condition = normalizeOccultationCalendarCondition(entry.condition)
  const result = normalizeOccultationCalendarResult(entry.result)
  if (condition === undefined || result === undefined) return undefined
  const id = entry.id.trim()
  const isSingle = entry.singleEvent === true
  const isAuto = !isSingle && (id === OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID || entry.autoSync === true)
  let fingerprint = trimmedString(entry.fingerprint, '')
  if (fingerprint.length === 0) {
    if (isSingle && result.items.length > 0) {
      fingerprint = 'single|' + occultationEventIdentityKey(result.items[0])
    } else {
      fingerprint = occultationConditionFingerprint(condition)
    }
  }
  const normalized: OccultationCalendarEntry = {
    schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
    id: id,
    name: trimmedString(entry.name, isAuto ? '月掩亮星（≤3 等，自动）' : (isSingle ? '单条导入' : '掩星预报')),
    includeInCalendar: entry.includeInCalendar !== false,
    autoSync: isAuto,
    windowMode: isAuto || entry.windowMode === 'rolling' ? 'rolling' : 'fixed',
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

function parseCondition(raw: Record<string, Object>): OccultationCalendarCondition | undefined {
  const obs = asRecord(raw['observer'])
  if (obs === undefined) return undefined
  const label = stringField(obs, 'label', '')
  const observer: OccultationCalendarObserver = {
    planet: stringField(obs, 'planet', 'Earth'),
    latitude: numberField(obs, 'latitude', NaN),
    longitude: numberField(obs, 'longitude', NaN),
    altitudeM: numberField(obs, 'altitudeM', 0)
  }
  if (label.length > 0) observer.label = label
  const condition: OccultationCalendarCondition = {
    observer: observer,
    fromJd: numberField(raw, 'fromJd', NaN),
    toJd: numberField(raw, 'toJd', NaN),
    days: numberField(raw, 'days', 30),
    predictorKind: stringField(raw, 'predictorKind', 'lunar-occultation'),
    occulter: stringField(raw, 'occulter', 'moon'),
    targetType: stringField(raw, 'targetType', 'star'),
    magLimit: numberField(raw, 'magLimit', 10),
    minAltitudeDeg: numberField(raw, 'minAltitudeDeg', 10),
    maxSunAltitudeDeg: numberField(raw, 'maxSunAltitudeDeg', -6),
    maxDistanceKm: numberField(raw, 'maxDistanceKm', 300),
    minDurationSec: numberField(raw, 'minDurationSec', 0),
    minDiameterKm: numberField(raw, 'minDiameterKm', 0),
    minDropMag: numberField(raw, 'minDropMag', 0),
    objectQuery: stringField(raw, 'objectQuery', ''),
    kindFilter: stringField(raw, 'kindFilter', 'all'),
    localVisibleOnly: boolField(raw, 'localVisibleOnly', false),
    sourceMode: stringField(raw, 'sourceMode', 'local-predict') === 'imported-forecast'
      ? 'imported-forecast' : 'local-predict'
  }
  return normalizeOccultationCalendarCondition(condition)
}

function parseResult(raw: Record<string, Object>): OccultationCalendarResult | undefined {
  const rawItemsRaw = raw['items']
  const rawItems: Array<OccultationForecastItem> = []
  if (Array.isArray(rawItemsRaw)) {
    const src = rawItemsRaw as Array<Object>
    for (let i = 0; i < src.length && rawItems.length < OCCULTATION_CALENDAR_MAX_ITEMS; i++) {
      const obj = asRecord(src[i])
      if (obj !== undefined) rawItems.push(obj as Object as OccultationForecastItem)
    }
  }
  const result: OccultationCalendarResult = {
    resultId: stringField(raw, 'resultId', ''),
    generatedAt: numberField(raw, 'generatedAt', 0),
    sourceKind: stringField(raw, 'sourceKind', 'local-predict'),
    provider: stringField(raw, 'provider', ''),
    product: stringField(raw, 'product', ''),
    version: stringField(raw, 'version', ''),
    license: stringField(raw, 'license', ''),
    attribution: stringField(raw, 'attribution', ''),
    updatedAt: stringField(raw, 'updatedAt', ''),
    eventCount: numberField(raw, 'eventCount', rawItems.length),
    truncated: boolField(raw, 'truncated', false),
    items: rawItems
  }
  const lastSuccessAt = numberField(raw, 'lastSuccessAt', 0)
  if (lastSuccessAt > 0) result.lastSuccessAt = lastSuccessAt
  const lastAttemptError = stringField(raw, 'lastAttemptError', '')
  if (lastAttemptError.length > 0) result.lastAttemptError = lastAttemptError
  if (boolField(raw, 'stale', false)) result.stale = true
  return normalizeOccultationCalendarResult(result)
}

export function parseSavedOccultationEntry(raw: Object): OccultationCalendarEntry | undefined {
  const rec = asRecord(raw)
  if (rec === undefined) return undefined
  const condition = parseCondition(asRecord(rec['condition']) ?? {})
  const result = parseResult(asRecord(rec['result']) ?? {})
  if (condition === undefined || result === undefined) return undefined
  const windowModeRaw = stringField(rec, 'windowMode', 'fixed')
  const entry: OccultationCalendarEntry = {
    schemaVersion: numberField(rec, 'schemaVersion', 0),
    id: stringField(rec, 'id', ''),
    name: stringField(rec, 'name', ''),
    includeInCalendar: boolField(rec, 'includeInCalendar', true),
    autoSync: boolField(rec, 'autoSync', false),
    windowMode: windowModeRaw === 'rolling' ? 'rolling' : 'fixed',
    singleEvent: boolField(rec, 'singleEvent', false),
    condition: condition,
    result: result,
    fingerprint: stringField(rec, 'fingerprint', ''),
    updatedAt: numberField(rec, 'updatedAt', 0)
  }
  return normalizeOccultationCalendarEntry(entry)
}

export function parseSavedOccultationFile(rawText: string): OccultationCalendarFile | undefined {
  if (typeof rawText !== 'string' || rawText.trim().length === 0) return undefined
  let parsed: Object | undefined = undefined
  try {
    parsed = JSON.parse(rawText) as Object
  } catch (_err) {
    return undefined
  }
  const rec = asRecord(parsed)
  if (rec === undefined) return undefined
  if (numberField(rec, 'schemaVersion', 0) !== OCCULTATION_CALENDAR_SCHEMA_VERSION) return undefined
  const rawEntries = rec['entries']
  if (!Array.isArray(rawEntries)) return undefined
  const src = rawEntries as Array<Object>
  const byId: Map<string, OccultationCalendarEntry> = new Map<string, OccultationCalendarEntry>()
  for (let i = 0; i < src.length; i++) {
    const entry = parseSavedOccultationEntry(src[i])
    if (entry === undefined) continue
    const prev = byId.get(entry.id)
    if (prev === undefined || entry.updatedAt >= prev.updatedAt) byId.set(entry.id, entry)
  }
  const entries = sortAndCapOccultationCalendarEntries(Array.from(byId.values()))
  return {
    schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
    autoLunarEnabled: boolField(rec, 'autoLunarEnabled', true),
    entries: entries,
    hiddenEvents: parseOccultationHiddenEvents(rec['hiddenEvents']),
    updatedAt: numberField(rec, 'updatedAt', 0)
  }
}

function parseOccultationHiddenEvents(raw: Object | undefined): Array<OccultationCalendarHiddenEvent> {
  const out: Array<OccultationCalendarHiddenEvent> = []
  if (!Array.isArray(raw)) return out
  const src = raw as Array<Object>
  for (let i = 0; i < src.length && out.length < OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS; i++) {
    const rec = asRecord(src[i])
    if (rec === undefined) continue
    const hidden = normalizeOccultationHiddenEvent({
      physicalId: stringField(rec, 'physicalId', ''),
      identityKey: stringField(rec, 'identityKey', ''),
      kind: stringField(rec, 'kind', ''),
      targetKey: stringField(rec, 'targetKey', ''),
      occulterKey: stringField(rec, 'occulterKey', ''),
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

export function cloneOccultationCalendarItem(item: OccultationForecastItem): OccultationForecastItem {
  return JSON.parse(JSON.stringify(item)) as Object as OccultationForecastItem
}

export function cloneOccultationCalendarEntry(entry: OccultationCalendarEntry): OccultationCalendarEntry {
  return JSON.parse(JSON.stringify(entry)) as Object as OccultationCalendarEntry
}

export function occultationSiteMatchesObserver(observer: OccultationCalendarObserver | undefined,
  currentLatitude?: number, currentLongitude?: number, currentAltitudeM?: number): boolean {
  if (observer === undefined) return false
  if (currentLatitude === undefined || currentLongitude === undefined) return false
  if (!Number.isFinite(currentLatitude) || !Number.isFinite(currentLongitude)) return false
  if (Math.abs(observer.latitude - currentLatitude) > 0.05) return false
  if (Math.abs(observer.longitude - currentLongitude) > 0.05) return false
  if (typeof observer.altitudeM !== 'number' || !Number.isFinite(observer.altitudeM)) return false
  if (currentAltitudeM !== undefined && Number.isFinite(currentAltitudeM) &&
    Math.abs(observer.altitudeM - currentAltitudeM) > 500) return false
  return true
}

export function buildAutoLunarCondition(observer: OccultationCalendarObserver, fromJd: number,
  toJd?: number): OccultationCalendarCondition {
  const cleanObserver = normalizeOccultationCalendarObserver(observer)
  const effectiveObserver: OccultationCalendarObserver = cleanObserver !== undefined
    ? cleanObserver
    : { planet: 'Earth', latitude: 0, longitude: 0, altitudeM: 0 }
  const from = Number.isFinite(fromJd) && fromJd > 0 ? fromJd : 2460000.5
  const to = toJd !== undefined && Number.isFinite(toJd) && toJd > from
    ? toJd : from + OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS
  return {
    observer: effectiveObserver,
    fromJd: from,
    toJd: to,
    days: OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS,
    predictorKind: 'lunar-occultation',
    occulter: 'moon',
    targetType: 'star',
    magLimit: OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG,
    minAltitudeDeg: OCCULTATION_CALENDAR_AUTO_LUNAR_MIN_ALT,
    maxSunAltitudeDeg: OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_SUN_ALT,
    maxDistanceKm: OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_DISTANCE_KM,
    minDurationSec: 0,
    minDiameterKm: 0,
    minDropMag: 0,
    objectQuery: '',
    kindFilter: 'all',
    localVisibleOnly: true,
    sourceMode: 'local-predict'
  }
}

export function occultationSourceInfoFromResult(result: OccultationCalendarResult): OccultationForecastSourceInfo {
  return {
    provider: result.provider,
    product: result.product,
    version: result.version,
    license: result.license,
    attribution: result.attribution,
    updatedAt: result.updatedAt
  }
}

function savedSiteLabel(observer: OccultationCalendarObserver, language: string): string {
  const label = (observer.label ?? '').trim()
  if (label.length > 0) return label
  if (language.toLowerCase().startsWith('zh')) {
    return `${observer.latitude.toFixed(2)}°, ${observer.longitude.toFixed(2)}°`
  }
  return `${observer.latitude.toFixed(2)}°, ${observer.longitude.toFixed(2)}°`
}

function occultationSavedBody(meta: OccultationCalendarMeta, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  const names = meta.entryNames.length > 0 ? meta.entryNames.join(' / ') : meta.entryName
  const site = savedSiteLabel(meta.condition.observer, language)
  const partsZh: Array<string> = []
  const partsEn: Array<string> = []
  if (names.length > 0) {
    partsZh.push(`条件「${names}」`)
    partsEn.push(`Condition "${names}"`)
  }
  if (meta.siteBound) {
    if (meta.savedAtCurrentSite) {
      partsZh.push(meta.localVisible ? `按当前观测地 ${site} 计算 · 本地可见` : `按当前观测地 ${site} 计算 · 本地不可见`)
      partsEn.push(meta.localVisible
        ? `computed for current site ${site} · locally visible`
        : `computed for current site ${site} · not locally visible`)
    } else {
      partsZh.push(meta.localVisible
        ? `按保存观测地 ${site} 计算 · 保存地点可见`
        : `按保存观测地 ${site} 计算 · 保存地点不可见`)
      partsEn.push(meta.localVisible
        ? `computed for saved site ${site} · visible at saved site`
        : `computed for saved site ${site} · not visible at saved site`)
    }
  } else {
    partsZh.push(`导入预报（${site}）`)
    partsEn.push(`imported forecast (${site})`)
    partsZh.push(meta.localVisible ? '预报标注本地可见（未在本机重算）' : '预报未标注本地可见')
    partsEn.push(meta.localVisible
      ? 'forecast marks local visible (not recomputed on device)'
      : 'forecast does not mark local visible')
  }
  const item = meta.item
  if (item.durationSec !== undefined && Number.isFinite(item.durationSec) && item.durationSec > 0) {
    partsZh.push(`持续 ${item.durationSec.toFixed(1)} 秒`)
    partsEn.push(`duration ${item.durationSec.toFixed(1)} s`)
  }
  if (item.targetMag !== undefined && Number.isFinite(item.targetMag)) {
    partsZh.push(`目标星等 ${item.targetMag.toFixed(1)}`)
    partsEn.push(`target mag ${item.targetMag.toFixed(1)}`)
  }
  if (meta.provider.length > 0 || meta.version.length > 0) {
    const srcZh = meta.provider + (meta.version.length > 0 ? ' · ' + meta.version : '')
    const srcEn = meta.provider + (meta.version.length > 0 ? ' · ' + meta.version : '')
    partsZh.push(`来源 ${srcZh}`)
    partsEn.push(`source ${srcEn}`)
  }
  if (meta.stale === true) {
    partsZh.push('预报已更新，需重新计算')
    partsEn.push('forecast updated; recompute recommended')
  }
  return zh ? partsZh.join('；') + '。' : partsEn.join('; ') + '.'
}

export function occultationCalendarMetaSummaryLines(meta: OccultationCalendarMeta,
  language: string = 'zh'): Array<string> {
  const zh = language.toLowerCase().startsWith('zh')
  const lines: Array<string> = []
  const names = meta.entryNames.length > 0 ? meta.entryNames.join(' / ') : meta.entryName
  if (names.length > 0) {
    lines.push((zh ? '条件「' : 'Condition "') + names + (zh ? '」' : '"'))
  }
  const site = savedSiteLabel(meta.condition.observer, language)
  if (meta.siteBound) {
    if (meta.savedAtCurrentSite) {
      lines.push(zh
        ? `按当前观测地 ${site} 计算 · ${meta.localVisible ? '当前观测地可见' : '当前观测地不可见'}`
        : `Computed for current site ${site} · ${meta.localVisible ? 'visible here' : 'not visible here'}`)
    } else {
      lines.push(zh
        ? `按保存观测地 ${site} 计算 · ${meta.localVisible ? '保存地点可见' : '保存地点不可见'}`
        : `Computed for saved site ${site} · ${meta.localVisible ? 'visible at saved site' : 'not visible at saved site'}`)
    }
  } else {
    lines.push(zh
      ? `导入预报（${site}）· ${meta.localVisible ? '预报标注本地可见（未在本机重算）' : '预报未标注本地可见'}`
      : `Imported forecast (${site}) · ${meta.localVisible ? 'marked locally visible (not recomputed)' : 'not marked locally visible'}`)
  }
  const sourceParts: Array<string> = []
  if (meta.provider.length > 0) sourceParts.push(meta.provider)
  if (meta.product.length > 0) sourceParts.push(meta.product)
  if (meta.version.length > 0) sourceParts.push(meta.version)
  if (sourceParts.length > 0) {
    lines.push((zh ? '来源：' : 'Source: ') + sourceParts.join(' · ') +
      (meta.updatedAt.length > 0 ? ' · ' + meta.updatedAt : ''))
  }
  if (meta.license.length > 0) lines.push((zh ? '许可：' : 'License: ') + meta.license)
  if (meta.attribution.length > 0) lines.push((zh ? '署名：' : 'Attribution: ') + meta.attribution)
  if (meta.stale === true) lines.push(zh ? '预报已更新，需重新计算。' : 'Forecast updated; recompute recommended.')
  return lines
}

export function occultationCalendarEventFromSavedItem(
  entry: OccultationCalendarEntry,
  item: OccultationForecastItem,
  language: string,
  currentLatitude?: number,
  currentLongitude?: number,
  currentAltitudeM?: number
): AstronomyCalendarEvent | undefined {
  const exactJd = occultationItemExactJd(item)
  if (!Number.isFinite(exactJd) || exactJd <= 0) return undefined
  const at = Math.round((exactJd - 2440587.5) * 86400000)
  if (!Number.isFinite(at)) return undefined
  const kind = trimmedString(item.kind, 'lunar-occultation')
  const physicalId = occultationForecastPhysicalId(item)
  const observer = entry.condition.observer
  const savedAtCurrentSite = occultationSiteMatchesObserver(observer,
    currentLatitude, currentLongitude, currentAltitudeM)
  const localVisible = item.localVisible === true
  const siteBound = entry.condition.sourceMode === 'local-predict'
  const meta: OccultationCalendarMeta = {
    physicalId: physicalId,
    entryId: entry.id,
    entryName: entry.name,
    entryNames: [entry.name],
    condition: entry.condition,
    item: item,
    localVisible: localVisible,
    targetMag: item.targetMag,
    savedAtCurrentSite: savedAtCurrentSite,
    siteBound: siteBound,
    generatedAt: entry.result.generatedAt,
    sourceMode: entry.condition.sourceMode,
    provider: entry.result.provider,
    product: entry.result.product,
    version: entry.result.version,
    license: entry.result.license,
    attribution: entry.result.attribution,
    updatedAt: entry.result.updatedAt
  }
  if (entry.result.stale === true) meta.stale = true
  const event: AstronomyCalendarEvent = {
    id: physicalId,
    kind: kind,
    title: occultationForecastTitle(item, language),
    at: at,
    jd: exactJd,
    body: '',
    target: (item.target ?? '').trim(),
    panel: 'astro',
    tab: 11,
    timeScale: 'UT',
    observerPlanet: 'Earth',
    localVisible: localVisible,
    occultation: meta
  }
  event.body = occultationSavedBody(meta, language)
  return event
}

export function mergeOccultationConditionName(target: AstronomyCalendarEvent, name: string): void {
  const meta = target.occultation
  if (meta === undefined) return
  const clean = name.trim()
  if (clean.length === 0) return
  if (meta.entryNames.indexOf(clean) < 0) meta.entryNames.push(clean)
  if (meta.entryName.length === 0) meta.entryName = clean
}

export function calendarEventsFromSavedOccultations(
  entries: Array<OccultationCalendarEntry>,
  rangeStartMs: number,
  rangeEndMs: number,
  language: string,
  currentLatitude?: number,
  currentLongitude?: number,
  currentAltitudeM?: number,
  hiddenEvents: Array<OccultationCalendarHiddenEvent> = []
): Array<AstronomyCalendarEvent> {
  const events: Array<AstronomyCalendarEvent> = []
  const byId: Map<string, AstronomyCalendarEvent> = new Map<string, AstronomyCalendarEvent>()
  const bySecondKey: Map<string, AstronomyCalendarEvent> = new Map<string, AstronomyCalendarEvent>()
  if (!Array.isArray(entries) || entries.length === 0) return events
  for (let e = 0; e < entries.length; e++) {
    const entry = entries[e]
    if (entry === undefined || entry === null) continue
    if (entry.includeInCalendar !== true) continue
    if (trimmedString(entry.condition.observer.planet, 'Earth').toLowerCase() !== 'earth') continue
    const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      if (item === undefined || item === null) continue
      if (occultationItemMatchesHidden(item, hiddenEvents)) continue
      const candidate = occultationCalendarEventFromSavedItem(entry, item, language,
        currentLatitude, currentLongitude, currentAltitudeM)
      if (candidate === undefined) continue
      if (!Number.isFinite(rangeStartMs) || candidate.at < rangeStartMs || candidate.at >= rangeEndMs) continue
      const idKey = candidate.id
      const meta = candidate.occultation
      let secondKey = idKey
      if (meta !== undefined) {
        secondKey = occultationEventIdentityKey(item)
      }
      const existing = byId.get(idKey) ?? bySecondKey.get(secondKey)
      if (existing === undefined) {
        events.push(candidate)
        byId.set(idKey, candidate)
        bySecondKey.set(secondKey, candidate)
        continue
      }
      mergeOccultationConditionName(existing, entry.name)
      const existingMeta = existing.occultation
      const candidateMeta = candidate.occultation
      if (existingMeta !== undefined && candidateMeta !== undefined) {
        const existingRank = (existingMeta.localVisible ? 2 : 0) + (existingMeta.savedAtCurrentSite ? 1 : 0)
        const candidateRank = (candidateMeta.localVisible ? 2 : 0) + (candidateMeta.savedAtCurrentSite ? 1 : 0)
        if (candidateRank > existingRank) {
          for (let n = 0; n < existingMeta.entryNames.length; n++) {
            mergeOccultationConditionName(candidate, existingMeta.entryNames[n])
          }
          const idx = events.indexOf(existing)
          if (idx >= 0) events[idx] = candidate
          byId.set(idKey, candidate)
          bySecondKey.set(secondKey, candidate)
        }
      }
    }
  }
  for (let i = 0; i < events.length; i++) {
    const ev = events[i]
    if (ev.occultation !== undefined) ev.body = occultationSavedBody(ev.occultation, language)
  }
  events.sort((left: AstronomyCalendarEvent, right: AstronomyCalendarEvent) =>
    left.at - right.at || left.id.localeCompare(right.id))
  return events
}

export function findSavedOccultationMatch(entries: Array<OccultationCalendarEntry>, eventId: string,
  preferredEntryId: string = ''): OccultationCalendarMatch | undefined {
  const clean = eventId.trim()
  if (clean.length === 0 || !Array.isArray(entries)) return undefined
  if (preferredEntryId.length > 0) {
    for (let e = 0; e < entries.length; e++) {
      const entry = entries[e]
      if (entry.id !== preferredEntryId) continue
      const items = entry.result.items
      for (let i = 0; i < items.length; i++) {
        const item = items[i]
        if (item.id === clean || occultationForecastPhysicalId(item) === clean) {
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
      if (item.id === clean || occultationForecastPhysicalId(item) === clean) {
        return { entry: entry, item: item }
      }
    }
  }
  return undefined
}

export function buildOccultationCalendarEntry(id: string, name: string, includeInCalendar: boolean,
  autoSync: boolean, windowMode: 'fixed' | 'rolling', condition: OccultationCalendarCondition,
  snapshot: OccultationCalendarSnapshot): OccultationCalendarEntry {
  const fingerprint = occultationConditionFingerprint(condition)
  return {
    schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
    id: id,
    name: name,
    includeInCalendar: includeInCalendar,
    autoSync: autoSync,
    windowMode: windowMode,
    condition: condition,
    result: snapshot.result,
    fingerprint: fingerprint,
    updatedAt: Date.now()
  }
}

export function defaultOccultationCalendarName(condition: OccultationCalendarCondition, language: string): string {
  if (condition.predictorKind === 'lunar-occultation') {
    return occultationResultText(language, '月掩恒星预报', 'Lunar occultation forecast')
  }
  if (condition.predictorKind === 'lunar-planet-occultation') {
    return occultationResultText(language, '月掩行星预报', 'Lunar planet occultation forecast')
  }
  if (condition.predictorKind === 'planet-star-occultation') {
    return occultationResultText(language, '行星掩恒星预报', 'Planet-star occultation forecast')
  }
  if (condition.predictorKind === 'planet-satellite-occultation') {
    return occultationResultText(language, '行星掩卫星预报', 'Planet-satellite occultation forecast')
  }
  if (condition.predictorKind === 'asteroid-occultation') {
    return occultationResultText(language, '小行星掩星预报', 'Asteroid occultation forecast')
  }
  return occultationResultText(language, '掩星预报', 'Occultation forecast')
}
