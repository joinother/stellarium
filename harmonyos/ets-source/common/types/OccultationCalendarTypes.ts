// Saved occultation forecast snapshots for the astronomy calendar (schema v1).
// Pure data contracts shared by the saved store, projection, calendar overlay and node tests.
import type { OccultationForecastItem } from './OccultationForecastTypes'

export interface OccultationCalendarObserver {
  planet: string
  latitude: number
  longitude: number
  altitudeM: number
  label?: string
}

export interface OccultationCalendarCondition {
  observer: OccultationCalendarObserver
  fromJd: number
  toJd: number
  days: number
  predictorKind: string
  occulter: string
  targetType: string
  magLimit: number
  minAltitudeDeg: number
  maxSunAltitudeDeg: number
  maxDistanceKm: number
  minDurationSec: number
  minDiameterKm: number
  minDropMag: number
  objectQuery: string
  kindFilter: string
  localVisibleOnly: boolean
  sourceMode: 'local-predict' | 'imported-forecast'
}

export interface OccultationCalendarResult {
  resultId: string
  generatedAt: number
  sourceKind: string
  provider: string
  product: string
  version: string
  license: string
  attribution: string
  updatedAt: string
  eventCount: number
  truncated: boolean
  items: Array<OccultationForecastItem>
  lastSuccessAt?: number
  lastAttemptError?: string
  stale?: boolean
}

export interface OccultationCalendarEntry {
  schemaVersion: number
  id: string
  name: string
  includeInCalendar: boolean
  autoSync?: boolean
  windowMode?: 'fixed' | 'rolling'
  singleEvent?: boolean
  condition: OccultationCalendarCondition
  result: OccultationCalendarResult
  fingerprint: string
  updatedAt: number
}

export interface OccultationCalendarHiddenEvent {
  physicalId: string
  identityKey: string
  kind: string
  targetKey: string
  occulterKey: string
  jd: number
  hiddenAt: number
}

export interface OccultationCalendarFile {
  schemaVersion: number
  autoLunarEnabled?: boolean
  entries: Array<OccultationCalendarEntry>
  hiddenEvents?: Array<OccultationCalendarHiddenEvent>
  updatedAt?: number
}

export interface OccultationCalendarSnapshot {
  name?: string
  condition: OccultationCalendarCondition
  result: OccultationCalendarResult
}

export interface OccultationCalendarMeta {
  physicalId: string
  entryId: string
  entryName: string
  entryNames: Array<string>
  condition: OccultationCalendarCondition
  item: OccultationForecastItem
  localVisible: boolean
  targetMag?: number
  savedAtCurrentSite: boolean
  siteBound: boolean
  generatedAt: number
  sourceMode: string
  provider: string
  product: string
  version: string
  license: string
  attribution: string
  updatedAt: string
  stale?: boolean
}

export interface OccultationCalendarMatch {
  entry: OccultationCalendarEntry
  item: OccultationForecastItem
}
