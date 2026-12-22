// Satellite transit types shared by ArkTS screens and pure TS derive/test modules.

export interface OccultationGeoJsonPoint {
  latitude?: number
  longitude?: number
}

export interface OccultationBandGeometryRaw {
  centralPath?: number[][]
  north?: number[][]
  south?: number[][]
  northLimit?: number[][]
  southLimit?: number[][]
  grazeNorth?: number[][]
  grazeSouth?: number[][]
  uncertaintyPolygon?: number[][]
  bestPoint?: OccultationGeoJsonPoint
}

export interface SatelliteTransitLocalResult {
  ok?: boolean
  error?: string
  geometricTransit?: boolean
  aboveHorizon?: boolean
  localVisible?: boolean
  maxJd?: number
  ingressJd?: number
  egressJd?: number
  durationSec?: number
  separationDeg?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  satelliteAltitudeDeg?: number
  satelliteAzimuthDeg?: number
  satelliteRangeKm?: number
  skyOffsetPositionAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyDirectionSource?: string
  satelliteAngularDiameterArcsec?: number
  targetAngularDiameterArcsec?: number
  transitRadiusDeg?: number
  satelliteLit?: boolean
  shadowState?: string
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
  oemCatalogEpoch?: number
  confidence?: string
  localRecompute?: boolean
  eventId?: string
  eventKind?: string
  elapsedMs?: number
}

export interface SatelliteTransitLocalSite {
  latitude?: number
  longitude?: number
  altKm?: number
}

export interface SatelliteTransitItem {
  id?: string
  kind?: string
  subtype?: string
  title?: string
  jd?: number
  maxJd?: number
  bestJd?: number
  localSite?: SatelliteTransitLocalSite
  observerAltitudeM?: number
  ingressJd?: number
  egressJd?: number
  observerPlanet?: string
  target?: string
  targetName?: string
  occulter?: string
  satelliteId?: string
  satelliteName?: string
  satelliteEnglishName?: string
  localVisible?: boolean
  bestPoint?: OccultationGeoJsonPoint
  nearestDistanceKm?: number
  durationSec?: number
  angularDiameterArcsec?: number
  separationDeg?: number
  transitRadiusDeg?: number
  targetAngularDiameterArcsec?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  satelliteAltitudeDeg?: number
  satelliteAzimuthDeg?: number
  satelliteSpeedKmS?: number
  satelliteRangeKm?: number
  skyOffsetPositionAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyDirectionSource?: string
  satelliteLit?: boolean
  shadowState?: string
  tleAgeDays?: number
  tleEpoch?: string
  tleEpochJD?: number
  propagationSource?: string
  oemAvailable?: boolean
  oemActive?: boolean
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemValidFromJd?: number
  oemValidUntilJd?: number
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
  oemImportedAt?: string
  oemCatalogEpoch?: number
  diameterM?: number
  sizeKnown?: boolean
  confidence?: string
  supportsLocalRecompute?: boolean
  geometryAvailable?: boolean
  geometry?: OccultationBandGeometryRaw
  local?: SatelliteTransitLocalResult
  source?: Record<string, Object>
  revision?: string
}

export interface SatelliteTransitSourceStatus {
  satelliteId?: string
  name?: string
  tleEpoch?: string
  tleEpochJD?: number
  oemAvailable?: boolean
  oemActiveNow?: boolean
  propagationSourceAtNow?: string
  confidenceAtNow?: string
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
}

export interface SatelliteTransitListResponse {
  ok?: boolean
  error?: string
  events?: Array<SatelliteTransitItem>
  satellites?: Array<SatelliteTransitSourceStatus>
  count?: number
  fromJd?: number
  toJd?: number
  generatedAt?: string
  site?: SatelliteTransitLocalSite
  hasSite?: boolean
  elapsedMs?: number
  warnings?: Array<string>
  skippedSatellites?: Array<string>
  skippedNoSizeCount?: number
}
