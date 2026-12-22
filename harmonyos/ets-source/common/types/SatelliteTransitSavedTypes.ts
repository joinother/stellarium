// Saved satellite-transit condition + result snapshot schema (Phase 1, schema v1).
// Pure data contracts shared by the saved store, projection, calendar overlay and node tests.
import type { SatelliteTransitItem } from './SatelliteTransitTypes'

export interface SatelliteTransitSavedObserver {
  planet: string
  latitude: number
  longitude: number
  altitudeM: number
  label?: string
}

export interface SatelliteTransitSavedSite {
  latitude: number
  longitude: number
  altitudeM: number
  label?: string
}

export interface SatelliteTransitSavedCondition {
  observer: SatelliteTransitSavedObserver
  fromJd: number
  toJd: number
  satellites: Array<string>
  targets: Array<string>
  customIds: string
  radiusKm: number
  days: number
  minAltitudeDeg: number
  localVisibleOnly: boolean
}

export interface SatelliteTransitSavedResult {
  resultId: string
  generatedAt: number
  sourceKind: string
  warnings: Array<string>
  skippedSatellites: Array<string>
  eventCount: number
  truncated: boolean
  sourceFingerprint?: string
  lastSuccessAt?: number
  lastAttemptError?: string
  stale?: boolean
  items: Array<SatelliteTransitItem>
}

export interface SatelliteTransitSavedEntry {
  schemaVersion: number
  id: string
  name: string
  includeInCalendar: boolean
  autoSync?: boolean
  windowMode?: 'fixed' | 'rolling'
  autoUpdate?: boolean
  singleEvent?: boolean
  condition: SatelliteTransitSavedCondition
  result: SatelliteTransitSavedResult
  fingerprint: string
  updatedAt: number
}

export interface SatelliteTransitHiddenEvent {
  physicalId: string
  identityKey: string
  kind: string
  targetKey: string
  satelliteId: string
  jd: number
  hiddenAt: number
}

export interface SatelliteTransitSavedFile {
  schemaVersion: number
  autoSyncEnabled?: boolean
  entries: Array<SatelliteTransitSavedEntry>
  hiddenEvents?: Array<SatelliteTransitHiddenEvent>
  updatedAt?: number
}

export interface SatelliteTransitSavedMatch {
  entry: SatelliteTransitSavedEntry
  item: SatelliteTransitItem
}
