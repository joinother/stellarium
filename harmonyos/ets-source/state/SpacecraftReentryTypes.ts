// Controlled spacecraft re-entry simulation & live sky fireball replay contracts.
// Mirrors JSON emitted by C++ RocketLaunchMgr (getReentryCatalog / simulateSpacecraftReentry / setReentryPreview).

export interface ReentryLandingSiteInfo {
  id: string
  nameZh: string
  nameEn: string
  regionZh: string
  regionEn: string
  latDeg: number
  lonDeg: number
  altM: number
  isOcean: boolean
  bestVantageNameZh: string
  bestVantageNameEn: string
  bestVantageLatDeg: number
  bestVantageLonDeg: number
}

export interface ReentrySpacecraftInfo {
  id: string // shenzhou | crew_dragon | soyuz | tianzhou
  nameZh: string
  nameEn: string
  stationCode: string
  defaultInclinationDeg?: number
  hasCompanionBreakup: boolean
  companionNameZh: string
  companionNameEn: string
  summaryZh: string
  summaryEn: string
}

export interface ReentryMissionPresetInfo {
  id: string
  titleZh: string
  titleEn: string
  badgeZh: string
  badgeEn: string
  spacecraftId: string
  landingSiteId: string
  landingTimeUtc: string
  ascendingPass: boolean
  isLiveFeed?: boolean
  spacecraftDisplayName?: string
  descriptionZh: string
  descriptionEn: string
}

export interface ReentryCatalogData {
  ok: boolean
  landingSites: ReentryLandingSiteInfo[]
  spacecraft: ReentrySpacecraftInfo[]
  presets: ReentryMissionPresetInfo[]
}

export interface ReentryObserverInfo {
  latDeg: number
  lonDeg: number
  altM: number
  sunAltDeg: number
  sunAzDeg: number
  twilightStage: string
  distanceToLandingKm: number
  minDistanceToPlasmaKm: number
}

export interface ReentrySimulationSummary {
  visibleFromObserver: boolean
  plasmaVisibleFromObserver: boolean
  firstVisibleSec: number
  lastVisibleSec: number
  maxAltDeg: number
  maxAltSec: number
  maxAltAzDeg: number
  peakPlasmaSec: number
  peakPlasmaAltKm: number
  peakPlasmaLatDeg: number
  peakPlasmaLonDeg: number
  peakPlasmaAzDeg: number
  peakPlasmaAltDeg: number
  peakVisualMag: number
  viewingScore: number
  viewingGrade: string // excellent | good | fair | distant | invisible
  viewingGradeZh: string
  viewingGradeEn: string
  viewingAdviceZh: string
  viewingAdviceEn: string
}

export interface ReentryFlightEventInfo {
  code: string
  labelZh: string
  labelEn: string
  tSec: number
  latDeg: number
  lonDeg: number
  altKm: number
  speedKmS: number
  azDeg: number
  altDeg: number
  rangeKm: number
}

export interface ReentryTrajectoryPoint {
  t: number
  ph: string // deorbit | entry | plasma | chute | landed
  lat: number
  lon: number
  altKm: number
  v: number
  gd: number
  pl: number
  az: number
  alt: number
  rng: number
  hor: number
  vis: boolean
  mag: number
  cLat?: number
  cLon?: number
  cAltKm?: number
  cAz?: number
  cAlt?: number
  cPl?: number
}

export interface ReentrySimulationData {
  ok: boolean
  error?: string
  simulationId: string
  titleZh: string
  titleEn: string
  landingTimeUtc: string
  landingJd: number
  timeOffsetMin: number
  inclinationDeg: number
  approachHeadingDeg: number
  ascendingPass: boolean
  computeMs: number
  landingSite: ReentryLandingSiteInfo
  spacecraft: ReentrySpacecraftInfo
  observer: ReentryObserverInfo
  summary: ReentrySimulationSummary
  events: ReentryFlightEventInfo[]
  visibilityCorridor: number[][] // [lat, lon]
  trajectory: ReentryTrajectoryPoint[]
}

export interface ReentrySimulationRequest {
  presetId?: string
  spacecraftId?: string
  landingSiteId?: string
  landingTimeUtc?: string
  ascendingPass?: boolean
  timeOffsetMin?: number
  observerLatDeg?: number
  observerLonDeg?: number
  observerAltM?: number
  titleZh?: string
  titleEn?: string
  includeFullTrack?: boolean
  activatePreview?: boolean
  autoPlay?: boolean
  speed?: number
  followCapsule?: boolean
  startTimeSec?: number
}

export interface ReentryPreviewState {
  ok?: boolean
  active: boolean
  playing: boolean
  followCapsule: boolean
  timeSec: number
  speed: number
  loopStartSec: number
  loopEndSec: number
  simulationId?: string
  titleZh?: string
  titleEn?: string
  minTimeSec?: number
  maxTimeSec?: number
  phase?: string
  altKm?: number
  speedKmS?: number
  azDeg?: number
  altDeg?: number
  plasmaIntensity?: number
  rangeKm?: number
}

export interface ReentrySimHost {
  loadCatalog(onDone: (catalog: ReentryCatalogData | undefined) => void): void
  runSimulation(req: ReentrySimulationRequest, onDone: (sim: ReentrySimulationData | undefined) => void): void
  previewInSky(sim: ReentrySimulationData, useBestVantage: boolean): void
}

export function formatReentryTMinus(tSec: number): string {
  const absSec = Math.max(0, Math.round(Math.abs(tSec)))
  const min = Math.floor(absSec / 60)
  const sec = absSec % 60
  const mStr = min < 10 ? `0${min}` : `${min}`
  const sStr = sec < 10 ? `0${sec}` : `${sec}`
  return tSec <= -0.5 ? `T-${mStr}:${sStr}` : `T+00:00`
}

export function formatReentryPhaseLabel(phase: string, isZh: boolean): string {
  if (phase === 'plasma') return isZh ? '黑障火流星' : 'Plasma Fireball'
  if (phase === 'entry') return isZh ? '切入大气层' : 'Atmospheric Entry'
  if (phase === 'chute') return isZh ? '开伞降落' : 'Parachute Descent'
  if (phase === 'landed') return isZh ? '已着陆' : 'Touchdown'
  return isZh ? '离轨滑行' : 'Deorbit Coast'
}

export function formatCompassBearing(azDeg: number, isZh: boolean): string {
  const dirsZh: string[] = ['北', '东北', '东', '东南', '南', '西南', '西', '西北']
  const dirsEn: string[] = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW']
  const idx = Math.round(((azDeg % 360 + 360) % 360) / 45) % 8
  return isZh ? dirsZh[idx] : dirsEn[idx]
}
