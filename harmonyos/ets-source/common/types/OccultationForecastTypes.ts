// Occultation forecast and contact types shared by ArkTS screens and pure TS derive/test modules.
import type { OccultationGeoJsonPoint } from './SatelliteTransitTypes'

// —— 掩凌事件（阶段 B/C）：卫星凌日/凌月走廊与月掩/小行星掩星预报 ——
export interface OccultationForecastItem {
  id?: string
  kind?: string
  title?: string
  target?: string
  occulter?: string
  jd?: number
  maxJd?: number
  targetRaDeg?: number
  targetDecDeg?: number
  targetMag?: number
  dropMag?: number
  durationSec?: number
  rank?: number
  uncertaintyKm?: number
  widthKm?: number
  grazeWidthKm?: number
  occulterDiameterKm?: number
  occulterDistanceAu?: number
  occulterRaDeg?: number
  occulterDecDeg?: number
  occulterRaRateDegPerHour?: number
  occulterDecRateDegPerHour?: number
  bestPoint?: OccultationGeoJsonPoint
  centralPath?: number[][]
  northLimit?: number[][]
  southLimit?: number[][]
  grazeNorth?: number[][]
  grazeSouth?: number[][]
  uncertaintyPolygon?: number[][]
  supportsLocalRecompute?: boolean
  geometryAvailable?: boolean
  confidence?: string
  revision?: string
  note?: string
  sourceKind?: string
  targetId?: string
  occulterId?: string
  ingressJd?: number
  egressJd?: number
  separationArcsec?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  moonIllumination?: number
  moonElongationDeg?: number
  contactPaDeg?: number
  cuspAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyOffsetPositionAngleDeg?: number
  minimumSeparationDeg?: number
  observerAltitudeM?: number
  nearGraze?: boolean
  grazeCandidate?: boolean
  localVisible?: boolean
  subLunarLatDeg?: number
  subLunarLonDeg?: number
  subTargetLatDeg?: number
  subTargetLonDeg?: number
  subSolarLatDeg?: number
  subSolarLonDeg?: number
  dataEpoch?: string
  occulterMag?: number
  occulterName?: string
  occulterAngularDiameterArcsec?: number
  targetAngularDiameterArcsec?: number
  maxDurationSec?: number
  bandWidthKm?: number
  distanceToCenterKm?: number
  inBand?: boolean
  inBandVisible?: boolean
  diameterKnown?: boolean
  diameterSource?: string
  dataEpochAgeDays?: number
}

export interface LocalOccultationPredictSource {
  provider?: string
  product?: string
  version?: string
  license?: string
  attribution?: string
}

export interface LocalOccultationPredictResponse {
  ok?: boolean
  error?: string
  cancelled?: boolean
  pending?: boolean
  progress?: number
  total?: number
  completed?: number
  unit?: string
  kind?: string
  count?: number
  events?: Array<OccultationForecastItem>
  source?: LocalOccultationPredictSource
  revision?: string
  dataEpoch?: string
  limbModel?: string
  elapsedMs?: number
  networkUsed?: boolean
  requestId?: string
  generatedAt?: string
}

export interface OccultationPredictorIndexInfo {
  available?: boolean
  count?: number
  magLimit?: number
  epochJd?: number
  version?: number
  format?: string
  file?: string
  indexVersion?: string
  ephemeris?: string
  limbModel?: string
  knownDiameterCount?: number
  estimatedDiameterCount?: number
  epochJdMin?: number
  epochJdMax?: number
  coverageFromJd?: number
  coverageToJd?: number
  notes?: string
  sha256?: string
  error?: string
  source?: LocalOccultationPredictSource
}

export interface OccultationPredictorStatusResponse {
  ok?: boolean
  error?: string
  networkUsed?: boolean
  lunar?: OccultationPredictorIndexInfo
  sky?: OccultationPredictorIndexInfo
  lunarIndex?: OccultationPredictorIndexInfo
  skyIndex?: OccultationPredictorIndexInfo
  asteroid?: OccultationPredictorIndexInfo
  asteroidPack?: OccultationPredictorIndexInfo
  lunarPlanets?: OccultationPredictorIndexInfo
  planetSatellites?: OccultationPredictorIndexInfo
  planetStars?: OccultationPredictorIndexInfo
}

export interface OccultationForecastLocalResult {
  ok?: boolean
  error?: string
  eventId?: string
  eventKind?: string
  localRecompute?: boolean
  limitedData?: boolean
  supportsLocalRecompute?: boolean
  inBand?: boolean
  bandKnown?: boolean
  inUncertainty?: boolean
  uncertaintyKnown?: boolean
  distanceToCenterKm?: number
  geometricTransit?: boolean
  aboveHorizon?: boolean
  localVisible?: boolean
  maxJd?: number
  ingressJd?: number
  egressJd?: number
  durationSec?: number
  separationDeg?: number
  targetAltitudeDeg?: number
  moonAltitudeDeg?: number
  sunAltitudeDeg?: number
  moonIllumination?: number
  moonElongationDeg?: number
  moonAngularRadiusDeg?: number
  moonLimbModel?: string
  daylightHint?: string
  occulterAngularRadiusDeg?: number
  occulterDiameterKm?: number
  chordKm?: number
  dropMag?: number
  forecastDurationSec?: number
  forecastDropMag?: number
  rank?: number
  note?: string
  elapsedMs?: number
}

export interface OccultationImportFailure {
  index?: number
  id?: string
  reason?: string
}

export interface OccultationForecastListResponse {
  ok?: boolean
  error?: string
  revision?: string
  provider?: string
  product?: string
  license?: string
  attribution?: string
  updatedAt?: string
  lastFileName?: string
  count?: number
  total?: number
  events?: Array<OccultationForecastItem>
}

export interface OccultationImportResponse {
  ok?: boolean
  error?: string
  added?: number
  updated?: number
  removed?: number
  unchanged?: number
  failedCount?: number
  total?: number
  remaining?: number
  revision?: string
  provider?: string
  product?: string
  license?: string
  attribution?: string
  updatedAt?: string
  events?: Array<OccultationForecastItem>
  failed?: Array<OccultationImportFailure>
}

export type OccultationContactRole =
  'penumbralStart' | 'exteriorIngress' | 'interiorIngress' | 'disappearance' | 'ingress' |
  'greatest' | 'interiorEgress' | 'egress' | 'exteriorEgress' | 'reappearance' | 'penumbralEnd'

export interface OccultationContact {
  role: OccultationContactRole
  jd: number
  visible?: boolean
  quality?: string
}

export interface OccultationContactSet {
  scope: string
  siteKey?: string
  contacts: Array<OccultationContact>
}

export interface OccultationGenericProbe {
  title: string
  lines: Array<string>
  visible: boolean
  eventId?: string
  kind?: string
  contacts?: Array<OccultationContact>
  eventContacts?: Array<OccultationContact>
  eventKind?: string
  eventSubtype?: string
  siteKey?: string
}
