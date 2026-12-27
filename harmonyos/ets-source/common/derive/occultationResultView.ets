// 掩凌结果展示共用派生（纯函数）：天体计算列表/详情、天象日历与搜索卡片共用同一套
// 标题、示意图参数、状态标签、指标与详情文本，避免日历端重复实现或与计算结果分叉。
// 不读写 store、不 import UI/NAPI，可被 Node 测试直接执行。
import {
  OccultationForecastItem,
  OccultationForecastLocalResult,
  SatelliteTransitItem,
  OccultationContact,
  LocalOccultationPredictResponse
} from '../../pages/StellariumTypes'
import {
  OccultationEventSource,
  occultationEventFromForecast,
  occultationEventFromSatelliteTransit
} from './occultationEvents'
import { localizedSatelliteDisplayName } from './satelliteNames'
import { occultationKindLabel } from './occultationMap'
import {
  forecastDetailLines,
  occultationFormatClock,
  occultationFormatDateTime,
  occultationFormatDuration,
  satelliteTransitDetailLines
} from './occultationFormat'

export interface OccultationForecastSourceInfo {
  provider: string
  product: string
  version: string
  license: string
  attribution: string
  updatedAt: string
}

export interface OccultationResultDiagramSpec {
  kind: string
  targetKind: string
  separationDeg: number
  targetDiameterArcsec: number
  satelliteDiameterArcsec: number
  occulterDiameterArcsec: number
  localVisible: boolean
  eventJd: number
  skyTrackPaDeg: number
  skyOffsetPaDeg: number
  seed: number
  diagramKey: string
}

export interface OccultationResultView {
  sourceKind: 'forecast' | 'satellite'
  id: string
  kind: string
  title: string
  kindLabel: string
  jd: number
  dateTimeText: string
  statusLabel: string
  statusColor: string
  statusBg: string
  diagram: OccultationResultDiagramSpec
  metrics: Array<string>
  localVisible: boolean
}

export interface OccultationResultPlaceLookup {
  describePlace(lat: number, lon: number): string
}

export function emptyOccultationResultView(): OccultationResultView {
  const diagram: OccultationResultDiagramSpec = {
    kind: '',
    targetKind: 'sun',
    separationDeg: -1,
    targetDiameterArcsec: 0,
    satelliteDiameterArcsec: 0,
    occulterDiameterArcsec: 0,
    localVisible: false,
    eventJd: 0,
    skyTrackPaDeg: -1,
    skyOffsetPaDeg: -1,
    seed: 1,
    diagramKey: ''
  }
  return {
    sourceKind: 'forecast',
    id: '',
    kind: '',
    title: '',
    kindLabel: '',
    jd: 0,
    dateTimeText: '',
    statusLabel: '',
    statusColor: '#A9E9BC',
    statusBg: 'rgba(123,214,148,0.18)',
    diagram: diagram,
    metrics: [],
    localVisible: false
  }
}

export function occultationResultText(language: string, zh: string, en: string): string {
  return language.toLowerCase().startsWith('zh') ? zh : en
}

export function isLunarOccultationKind(kind: string | undefined): boolean {
  return kind === 'lunar-occultation' || kind === 'lunar-planet-occultation'
}

export function bodyDisplayName(name: string, language: string): string {
  const clean = name.trim()
  if (clean.length === 0) return clean
  if (!language.toLowerCase().startsWith('zh')) return clean
  const key = clean.toLowerCase()
  if (key === 'mercury') return '水星'
  if (key === 'venus') return '金星'
  if (key === 'mars') return '火星'
  if (key === 'jupiter') return '木星'
  if (key === 'saturn') return '土星'
  if (key === 'uranus') return '天王星'
  if (key === 'neptune') return '海王星'
  if (key === 'pluto') return '冥王星'
  if (key === 'io') return '木卫一'
  if (key === 'europa') return '木卫二'
  if (key === 'ganymede') return '木卫三'
  if (key === 'callisto') return '木卫四'
  if (key === 'mimas') return '土卫一'
  if (key === 'enceladus') return '土卫二'
  if (key === 'tethys') return '土卫三'
  if (key === 'dione') return '土卫四'
  if (key === 'rhea') return '土卫五'
  if (key === 'titan') return '土卫六'
  if (key === 'hyperion') return '土卫七'
  if (key === 'iapetus') return '土卫八'
  if (key === 'miranda') return '天卫五'
  if (key === 'ariel') return '天卫一'
  if (key === 'umbriel') return '天卫二'
  if (key === 'titania') return '天卫三'
  if (key === 'oberon') return '天卫四'
  if (key === 'triton') return '海卫一'
  if (key === 'proteus') return '海卫八'
  if (key === 'phobos') return '火卫一'
  if (key === 'deimos') return '火卫二'
  if (key === 'charon') return '冥卫一'
  return clean
}

export function defaultOccultationForecastSourceInfo(predictorKind: string): OccultationForecastSourceInfo {
  const kind = predictorKind.trim().toLowerCase()
  let provider = 'local-lunar-ephemeris'
  let version = 'hip-gaia3-bundled|elp82|mean-limb'
  let attribution = 'ESA/Gaia/DPAC; Hipparcos; ELP2000-82B'
  if (kind === 'asteroid-occultation') {
    provider = 'local-asteroid-nbody'
    version = 'asteroid-pack-v1|nbody'
  } else if (kind === 'lunar-planet-occultation') {
    provider = 'local-planet-ephemeris'
    version = 'lunar-planet-v1|elp82|mean-limb'
  } else if (kind === 'planet-satellite-occultation') {
    provider = 'local-planet-satellites'
    version = 'planet-satellite-v1|planet-moons'
  } else if (kind === 'planet-star-occultation') {
    provider = 'local-planet-star-ephemeris'
    version = 'planet-star-v1|vsop87|hip-gaia3-bundled'
    attribution = 'VSOP87; Stellarium hip_gaia3 catalog (ESA/Gaia/DPAC; Hipparcos)'
  }
  return {
    provider: provider,
    product: 'Stellarium local occultation predictor',
    version: version,
    license: 'bundled catalog terms',
    attribution: attribution,
    updatedAt: ''
  }
}

export function normalizeOccultationForecastSourceInfo(raw: LocalOccultationPredictResponse,
  predictorKind: string): OccultationForecastSourceInfo {
  const fallback = defaultOccultationForecastSourceInfo(predictorKind)
  const source = raw.source
  const sourceProvider = source !== undefined && source.provider !== undefined && source.provider.length > 0
    ? source.provider : ''
  const sourceProduct = source !== undefined && source.product !== undefined && source.product.length > 0
    ? source.product : ''
  const sourceVersion = source !== undefined && source.version !== undefined && source.version.length > 0
    ? source.version : ''
  const sourceLicense = source !== undefined && source.license !== undefined && source.license.length > 0
    ? source.license : ''
  const sourceAttribution = source !== undefined && source.attribution !== undefined && source.attribution.length > 0
    ? source.attribution : ''
  const rawRevision = typeof raw.revision === 'string' && raw.revision.length > 0 ? raw.revision : ''
  const generatedAt = typeof raw.generatedAt === 'string' ? raw.generatedAt : ''
  return {
    provider: sourceProvider.length > 0 ? sourceProvider : fallback.provider,
    product: sourceProduct.length > 0 ? sourceProduct : fallback.product,
    version: rawRevision.length > 0 ? rawRevision : (sourceVersion.length > 0 ? sourceVersion : fallback.version),
    license: sourceLicense.length > 0 ? sourceLicense : fallback.license,
    attribution: sourceAttribution.length > 0 ? sourceAttribution : fallback.attribution,
    updatedAt: generatedAt
  }
}

export function occultationEventSourceFromInfo(info: OccultationForecastSourceInfo): OccultationEventSource {
  return {
    provider: info.provider.length > 0 ? info.provider : 'local-ephemeris',
    product: info.product.length > 0 ? info.product : 'Occultation forecast',
    version: info.version.length > 0 ? info.version : 'ohos',
    license: info.license.length > 0 ? info.license : 'source license not specified',
    attribution: info.attribution.length > 0 ? info.attribution : 'Occultation forecast'
  }
}

function forecastSkyTrackPa(item: OccultationForecastItem): number {
  if (item.skyTrackPositionAngleDeg !== undefined && Number.isFinite(item.skyTrackPositionAngleDeg) &&
    item.skyTrackPositionAngleDeg >= 0) {
    let pa = item.skyTrackPositionAngleDeg % 360.0
    if (pa < 0) pa += 360.0
    return pa
  }
  if (item.kind === 'lunar-occultation' || item.kind === 'lunar-planet-occultation') return 90.0
  if (item.kind === 'planet-satellite-occultation') {
    return item.contactPaDeg !== undefined && Number.isFinite(item.contactPaDeg) ? item.contactPaDeg : 90.0
  }
  const raRate = item.occulterRaRateDegPerHour ?? 0
  const decRate = item.occulterDecRateDegPerHour ?? 0
  if (!Number.isFinite(raRate) || !Number.isFinite(decRate) ||
    Math.abs(raRate) + Math.abs(decRate) < 1e-9) {
    return 90.0
  }
  const dec = (item.targetDecDeg ?? 0) * Math.PI / 180.0
  const east = raRate * Math.cos(dec)
  let pa = Math.atan2(east, decRate) * 180.0 / Math.PI
  while (pa < 0) pa += 360.0
  while (pa >= 360.0) pa -= 360.0
  return pa
}

export function occultationDiagramSeed(id: string): number {
  let hash = 17
  for (let i = 0; i < id.length; i++) {
    hash = (hash * 31 + id.charCodeAt(i)) % 9973
  }
  return hash
}

export function occultationForecastTitle(item: OccultationForecastItem, language: string = 'zh'): string {
  if ((item.title ?? '').trim().length > 0) return String(item.title)
  const zh = language.toLowerCase().startsWith('zh')
  if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
    const occulter = bodyDisplayName(item.occulter ?? '', language)
    const target = bodyDisplayName(item.target ?? '', language)
    return zh ? occulter + '掩' + target : occulter + ' occults ' + target
  }
  if (item.kind === 'asteroid-occultation') {
    return occultationResultText(language, '小行星掩 ', 'Asteroid occ. ') + bodyDisplayName(item.target ?? '', language)
  }
  if (isLunarOccultationKind(item.kind)) {
    return occultationResultText(language, '月掩 ', 'Lunar occ. ') + bodyDisplayName(item.target ?? '', language)
  }
  const target = bodyDisplayName(item.target ?? '', language)
  return target.length > 0 ? target : occultationResultText(language, '掩星事件', 'Occultation event')
}

export function occultationForecastKindLabel(item: OccultationForecastItem, language: string = 'zh'): string {
  return occultationKindLabel(item.kind ?? 'lunar-occultation', language)
}

export function occultationForecastStatusLabel(item: OccultationForecastItem, language: string = 'zh'): string {
  if (item.kind === 'asteroid-occultation') {
    if (item.inBand === true) {
      return item.localVisible === true
        ? occultationResultText(language, '带内可见', 'In band')
        : occultationResultText(language, '带内低空', 'In band, low')
    }
    const distance = item.distanceToCenterKm ?? 0
    return occultationResultText(language, '带外 · 距中心线 ', 'Off band · ') + distance.toFixed(0) + ' km'
  }
  if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
    return item.localVisible === true
      ? occultationResultText(language, '本地可见', 'Local visible')
      : occultationResultText(language, '本地不可见', 'Below horizon')
  }
  if (item.kind === 'lunar-planet-occultation') {
    if (item.localVisible === false) return occultationResultText(language, '全球可见', 'Globally visible')
    return item.nearGraze === true
      ? occultationResultText(language, '近掠候选', 'Near-graze')
      : occultationResultText(language, '月掩行星', 'Planet')
  }
  if (item.localVisible === false) return occultationResultText(language, '全球可见', 'Globally visible')
  return item.nearGraze === true
    ? occultationResultText(language, '近掠候选', 'Near-graze')
    : occultationResultText(language, '本地可见', 'Local visible')
}

export function occultationForecastStatusColor(item: OccultationForecastItem): string {
  if (item.kind === 'asteroid-occultation') return item.inBand === true ? '#A9E9BC' : '#FFD59A'
  if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
    return item.localVisible === true ? '#A9E9BC' : '#FFD59A'
  }
  if (item.localVisible === false) return '#9ADBFF'
  return item.nearGraze === true ? '#FFD59A' : '#A9E9BC'
}

export function occultationForecastStatusBg(item: OccultationForecastItem): string {
  if (item.kind === 'asteroid-occultation') {
    return item.inBand === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
  }
  if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
    return item.localVisible === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
  }
  if (item.localVisible === false) return 'rgba(120,180,255,0.18)'
  return item.nearGraze === true ? 'rgba(255,193,103,0.18)' : 'rgba(123,214,148,0.18)'
}

export function occultationSatelliteStatusLabel(item: SatelliteTransitItem, language: string = 'zh'): string {
  return item.localVisible === true
    ? occultationResultText(language, '当前位置可见', 'Visible here')
    : occultationResultText(language, '近旁经过', 'Close pass')
}

export function occultationSatelliteStatusColor(item: SatelliteTransitItem): string {
  return item.localVisible === true ? '#A9E9BC' : '#FFD59A'
}

export function occultationSatelliteStatusBg(item: SatelliteTransitItem): string {
  return item.localVisible === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
}

export function occultationSatelliteTitle(item: SatelliteTransitItem, language: string = 'zh'): string {
  const target = (item.target ?? item.subtype ?? '').trim().toLowerCase()
  const kind = item.kind ?? ''
  const zh = language.toLowerCase().startsWith('zh')
  const rawName = (item.satelliteName ?? '').trim()
  const englishName = (item.satelliteEnglishName ?? item.satelliteName ?? '').trim()
  const catalogId = (item.satelliteId ?? item.occulter ?? '').trim()
  const fallback = item.title ?? occultationResultText(language, '卫星', 'Satellite')
  const localized = localizedSatelliteDisplayName(rawName, englishName, catalogId, zh)
  const name = localized.length > 0 ? localized : fallback
  if (kind === 'satellite-solar-transit' || target === 'sun' || target === 'solar') {
    return zh ? name + ' 凌日' : name + ' solar transit'
  }
  if (kind === 'satellite-lunar-transit' || target === 'moon' || target === 'lunar') {
    return zh ? name + ' 凌月' : name + ' lunar transit'
  }
  const namesZh: Record<string, string> = {
    'mercury': '水星', 'venus': '金星', 'mars': '火星', 'jupiter': '木星', 'saturn': '土星'
  }
  const namesEn: Record<string, string> = {
    'mercury': 'Mercury', 'venus': 'Venus', 'mars': 'Mars', 'jupiter': 'Jupiter', 'saturn': 'Saturn'
  }
  const targetZh = namesZh[target] ?? target
  const targetEn = namesEn[target] ?? target
  return zh ? name + ' 凌' + targetZh : name + ' ' + targetEn + ' transit'
}

export function occultationForecastDiagramSpec(item: OccultationForecastItem,
  language: string = 'zh'): OccultationResultDiagramSpec {
  const kind = item.kind ?? 'lunar-occultation'
  let targetKind = 'star'
  if (kind === 'lunar-occultation') targetKind = 'star'
  else if (kind === 'lunar-planet-occultation') targetKind = (item.target ?? '').trim().toLowerCase()
  else if (kind === 'planet-satellite-occultation' || kind === 'planet-star-occultation') {
    targetKind = (item.occulter ?? '').trim().toLowerCase()
  }
  let targetDiameter = 0
  let satelliteDiameter = 0
  let occulterDiameter = 0
  if (kind === 'planet-satellite-occultation') {
    targetDiameter = item.occulterAngularDiameterArcsec ?? 0
    satelliteDiameter = item.targetAngularDiameterArcsec ?? 0
  } else if (kind === 'lunar-planet-occultation') {
    targetDiameter = item.targetAngularDiameterArcsec ?? 0
  } else if (kind === 'lunar-occultation' || kind === 'planet-star-occultation') {
    occulterDiameter = item.occulterAngularDiameterArcsec ?? 0
  }
  if (kind === 'lunar-occultation' || kind === 'lunar-planet-occultation' ||
    kind === 'planet-star-occultation') {
    occulterDiameter = item.occulterAngularDiameterArcsec ?? 0
  }
  let separation = -1
  if (item.minimumSeparationDeg !== undefined && Number.isFinite(item.minimumSeparationDeg)) {
    separation = item.minimumSeparationDeg
  } else if (item.separationArcsec !== undefined && Number.isFinite(item.separationArcsec)) {
    separation = item.separationArcsec / 3600.0
  }
  const id = item.id ?? ''
  return {
    kind: kind,
    targetKind: targetKind,
    separationDeg: separation,
    targetDiameterArcsec: targetDiameter,
    satelliteDiameterArcsec: satelliteDiameter,
    occulterDiameterArcsec: occulterDiameter,
    localVisible: item.localVisible !== false,
    eventJd: item.jd ?? 0,
    skyTrackPaDeg: forecastSkyTrackPa(item),
    skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
    seed: occultationDiagramSeed(id),
    diagramKey: id + ':forecast:' + language
  }
}

export function occultationSatelliteDiagramSpec(item: SatelliteTransitItem,
  language: string = 'zh'): OccultationResultDiagramSpec {
  const id = item.id ?? ''
  return {
    kind: item.kind ?? '',
    targetKind: item.target ?? 'sun',
    separationDeg: item.separationDeg ?? -1,
    targetDiameterArcsec: item.targetAngularDiameterArcsec ?? 0,
    satelliteDiameterArcsec: item.angularDiameterArcsec ?? 0,
    occulterDiameterArcsec: 0,
    localVisible: item.localVisible === true,
    eventJd: item.maxJd ?? item.jd ?? 0,
    skyTrackPaDeg: item.skyTrackPositionAngleDeg ?? -1,
    skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
    seed: occultationDiagramSeed(id),
    diagramKey: id + ':' + (item.localVisible === true ? '1' : '0') + ':' +
      (item.separationDeg ?? -1).toFixed(4) + ':' + (item.skyTrackPositionAngleDeg ?? -1).toFixed(3) + ':' +
      (item.skyOffsetPositionAngleDeg ?? -1).toFixed(3) + ':' +
      (item.targetAngularDiameterArcsec ?? 0).toFixed(3) + ':' +
      (item.angularDiameterArcsec ?? 0).toFixed(3) + ':' + (item.revision ?? '') + ':' + language
  }
}

export function occultationSatelliteCardTiming(item: SatelliteTransitItem, language: string = 'zh'): string {
  if (item.durationSec !== undefined && item.durationSec > 0) {
    return occultationResultText(language, '持续 ', 'Dur ') + occultationFormatDuration(item.durationSec)
  }
  if (item.separationDeg !== undefined) {
    return occultationResultText(language, '距目标 ', 'Sep ') + item.separationDeg.toFixed(2) + '°'
  }
  return ''
}

export function occultationSatelliteHeroSummary(item: SatelliteTransitItem, language: string = 'zh'): string {
  const diameter = occultationResultText(language, '卫星角直径 ', 'Satellite diameter ') +
    (item.angularDiameterArcsec ?? 0).toFixed(1) + '″'
  if (item.durationSec !== undefined && item.durationSec > 0) {
    return occultationResultText(language, '持续 ', 'Duration ') +
      occultationFormatDuration(item.durationSec) + ' · ' + diameter
  }
  if (item.separationDeg !== undefined) {
    return occultationResultText(language, '当前地点未穿目标视面 · 最小角距 ',
      'No transit at current site · min separation ') + item.separationDeg.toFixed(2) + '° · ' + diameter
  }
  return diameter
}

function forecastMetrics(item: OccultationForecastItem, language: string): Array<string> {
  const metrics: Array<string> = []
  if (item.durationSec !== undefined) {
    metrics.push(occultationResultText(language, '预报时长 ', 'Dur ') + occultationFormatDuration(item.durationSec))
  }
  if (item.dropMag !== undefined) metrics.push('Δm ' + item.dropMag.toFixed(1))
  if (item.uncertaintyKm !== undefined) metrics.push('±' + item.uncertaintyKm.toFixed(0) + ' km')
  if (item.targetAltitudeDeg !== undefined) {
    metrics.push(occultationResultText(language, '高度 ', 'Alt ') + item.targetAltitudeDeg.toFixed(0) + '°')
  }
  if (item.sourceKind === 'local' && isLunarOccultationKind(item.kind) && item.moonIllumination !== undefined) {
    metrics.push(occultationResultText(language, '月面 ', 'Moon ') + (item.moonIllumination * 100).toFixed(0) + '%')
  }
  if (item.sourceKind === 'local' && item.kind === 'asteroid-occultation') {
    if (item.bandWidthKm !== undefined) {
      metrics.push(occultationResultText(language, '带宽 ', 'Width ') + item.bandWidthKm.toFixed(0) + ' km')
    }
    if (item.maxDurationSec !== undefined && item.maxDurationSec > 0) {
      metrics.push(occultationResultText(language, '最长 ', 'Max ') + occultationFormatDuration(item.maxDurationSec))
    }
  }
  if (item.rank !== undefined) metrics.push('Rank ' + item.rank.toFixed(0))
  return metrics
}

function satelliteMetrics(item: SatelliteTransitItem, language: string): Array<string> {
  const metrics: Array<string> = []
  const timing = occultationSatelliteCardTiming(item, language)
  if (timing.length > 0) metrics.push(timing)
  metrics.push('⌀ ' + (item.angularDiameterArcsec ?? 0).toFixed(1) + '″')
  if (item.nearestDistanceKm !== undefined) metrics.push(Math.max(0, item.nearestDistanceKm).toFixed(0) + ' km')
  return metrics
}

export function occultationResultViewFromForecast(item: OccultationForecastItem,
  language: string = 'zh'): OccultationResultView {
  const id = item.id ?? ''
  return {
    sourceKind: 'forecast',
    id: id,
    kind: item.kind ?? 'lunar-occultation',
    title: occultationForecastTitle(item, language),
    kindLabel: occultationForecastKindLabel(item, language),
    jd: item.jd ?? 0,
    dateTimeText: occultationFormatDateTime(item.jd),
    statusLabel: item.sourceKind === 'local' ? occultationForecastStatusLabel(item, language) : '',
    statusColor: occultationForecastStatusColor(item),
    statusBg: occultationForecastStatusBg(item),
    diagram: occultationForecastDiagramSpec(item, language),
    metrics: forecastMetrics(item, language),
    localVisible: item.localVisible !== false
  }
}

export function occultationResultViewFromSatellite(item: SatelliteTransitItem,
  language: string = 'zh'): OccultationResultView {
  return {
    sourceKind: 'satellite',
    id: item.id ?? '',
    kind: item.kind ?? '',
    title: occultationSatelliteTitle(item, language),
    kindLabel: occultationKindLabel(item.kind ?? '', language),
    jd: item.jd ?? 0,
    dateTimeText: occultationFormatDateTime(item.jd),
    statusLabel: occultationSatelliteStatusLabel(item, language),
    statusColor: occultationSatelliteStatusColor(item),
    statusBg: occultationSatelliteStatusBg(item),
    diagram: occultationSatelliteDiagramSpec(item, language),
    metrics: satelliteMetrics(item, language),
    localVisible: item.localVisible === true
  }
}

export function occultationForecastDiagramSpecForView(view: OccultationResultView): OccultationResultDiagramSpec {
  return view.diagram
}

export function occultationForecastContacts(item: OccultationForecastItem,
  language: string = 'zh', source?: OccultationEventSource): Array<OccultationContact> {
  const event = occultationEventFromForecast(item, language, source)
  return event.contacts !== undefined ? event.contacts : []
}

export function occultationSatelliteContacts(item: SatelliteTransitItem,
  language: string = 'zh'): Array<OccultationContact> {
  const event = occultationEventFromSatelliteTransit(item, language)
  return event.contacts !== undefined ? event.contacts : []
}

export function occultationForecastDetailTextLines(item: OccultationForecastItem, language: string = 'zh',
  source?: OccultationForecastSourceInfo): Array<string> {
  const lines: Array<string> = []
  const base = forecastDetailLines(item, language)
  for (let i = 0; i < base.length; i++) lines.push(base[i])
  if (item.sourceKind === 'local') {
    if (item.ingressJd !== undefined && item.egressJd !== undefined) {
      const pointLike = item.kind === 'lunar-occultation' || item.kind === 'asteroid-occultation' ||
        item.kind === 'planet-star-occultation'
      const startLabel = pointLike
        ? occultationResultText(language, '掩始 D：', 'Disappears (D): ')
        : (item.kind === 'lunar-planet-occultation'
          ? occultationResultText(language, '掩始外切：', 'Exterior ingress: ')
          : occultationResultText(language, '掩始：', 'Ingress: '))
      const endLabel = pointLike
        ? occultationResultText(language, '掩终 R：', 'Reappears (R): ')
        : (item.kind === 'lunar-planet-occultation'
          ? occultationResultText(language, '掩终外切：', 'Exterior egress: ')
          : occultationResultText(language, '掩终：', 'Egress: '))
      lines.push(startLabel + occultationFormatDateTime(item.ingressJd) +
        ' · ' + endLabel + occultationFormatDateTime(item.egressJd))
    }
    if (item.localVisible !== undefined) {
      lines.push(item.localVisible === true
        ? occultationResultText(language, '当前观测点本地可见（已按站点高度与太阳高度筛选）。',
          'Locally visible from the current site (filtered by site altitude and sun altitude).')
        : occultationResultText(language, '当前观测点不满足本地可见条件。',
          'Not locally visible from the current site.'))
    }
    if (item.targetAltitudeDeg !== undefined) {
      lines.push(occultationResultText(language, '目标高度：', 'Target altitude: ') +
        item.targetAltitudeDeg.toFixed(1) + '°' +
        (item.sunAltitudeDeg !== undefined
          ? ' · ' + occultationResultText(language, '太阳高度：', 'Sun altitude: ') +
            item.sunAltitudeDeg.toFixed(1) + '°' : '') +
        (item.moonAltitudeDeg !== undefined
          ? ' · ' + occultationResultText(language, '月亮高度：', 'Moon altitude: ') +
            item.moonAltitudeDeg.toFixed(1) + '°' : ''))
    }
    if (item.moonIllumination !== undefined) {
      lines.push(occultationResultText(language, '月面照亮：', 'Moon illumination: ') +
        (item.moonIllumination * 100).toFixed(1) + '%' +
        (item.separationArcsec !== undefined
          ? ' · ' + occultationResultText(language, '最小角距：', 'Min separation: ') +
            item.separationArcsec.toFixed(1) + '″' : '') +
        (item.contactPaDeg !== undefined
          ? ' · ' + occultationResultText(language, '接触 PA：', 'Contact PA: ') +
            item.contactPaDeg.toFixed(1) + '°' : ''))
    }
    if (item.nearGraze === true) {
      if (isLunarOccultationKind(item.kind)) {
        lines.push(occultationResultText(language, '近掠候选：平均月缘下需月球边缘地形确认。',
          'Near-graze candidate: mean limb; lunar limb terrain is needed to confirm.'))
      } else if (item.kind === 'planet-star-occultation' || item.kind === 'planet-satellite-occultation') {
        lines.push(occultationResultText(language, '近掠候选：几何圆盘模型下仅掠行星边缘（未计行星环与大气）。',
          'Near-graze candidate: planet geometric disk only (rings/atmosphere not modelled).'))
      } else {
        lines.push(occultationResultText(language, '近掠候选：受几何与数据精度限制，需进一步观测确认。',
          'Near-graze candidate: further observation is needed to confirm.'))
      }
    }
    if (item.kind === 'lunar-planet-occultation') {
      lines.push(occultationResultText(language, '月球遮掩行星：接触时刻按月球平均月缘与行星视圆盘外切计算。',
        'Moon occults planet: contacts use the lunar mean limb and the planet disk external tangent.'))
      if (item.targetAngularDiameterArcsec !== undefined) {
        lines.push(occultationResultText(language, '行星视直径：', 'Planet angular diameter: ') +
          item.targetAngularDiameterArcsec.toFixed(1) + '″' +
          (item.separationArcsec !== undefined
            ? ' · ' + occultationResultText(language, '最小角距：', 'Min separation: ') +
              item.separationArcsec.toFixed(1) + '″' : ''))
      }
    }
    if (item.kind === 'planet-satellite-occultation') {
      lines.push(occultationResultText(language, '行星遮掩其卫星：卫星从行星背后经过；采用几何圆盘模型（未计行星环与大气）。',
        'Planet occults its satellite: the moon passes behind the planet disk; geometric disk model (rings/atmosphere not modelled).'))
      const bits: Array<string> = []
      if (item.separationArcsec !== undefined) {
        bits.push(occultationResultText(language, '最小角距 ', 'Min separation ') +
          item.separationArcsec.toFixed(1) + '″')
      }
      if (item.occulterAngularDiameterArcsec !== undefined) {
        bits.push(occultationResultText(language, '行星视直径 ', 'Planet ⌀ ') +
          item.occulterAngularDiameterArcsec.toFixed(1) + '″')
      }
      if (item.targetAngularDiameterArcsec !== undefined) {
        bits.push(occultationResultText(language, '卫星视直径 ', 'Moon ⌀ ') +
          item.targetAngularDiameterArcsec.toFixed(1) + '″')
      }
      if (bits.length > 0) lines.push(bits.join(' · '))
    }
    if (item.kind === 'planet-star-occultation') {
      lines.push(occultationResultText(language, '行星遮掩恒星：恒星从行星视圆盘背后经过；采用几何圆盘模型（未计行星环与大气）。',
        'Planet occults a star: the star passes behind the planet disk; geometric disk model (rings/atmosphere not modelled).'))
      const bits: Array<string> = []
      if (item.separationArcsec !== undefined) {
        bits.push(occultationResultText(language, '最小角距 ', 'Min separation ') +
          item.separationArcsec.toFixed(1) + '″')
      }
      if (item.occulterAngularDiameterArcsec !== undefined) {
        bits.push(occultationResultText(language, '行星视直径 ', 'Planet ⌀ ') +
          item.occulterAngularDiameterArcsec.toFixed(1) + '″')
      }
      if (item.targetMag !== undefined) {
        bits.push(occultationResultText(language, '恒星视星等 ', 'Star mag ') + item.targetMag.toFixed(1))
      }
      if (bits.length > 0) lines.push(bits.join(' · '))
    }
    if (item.kind === 'asteroid-occultation') {
      const occulterName = item.occulterName ?? item.occulter ?? '--'
      lines.push(occultationResultText(language, '掩星体：', 'Occulter: ') + occulterName +
        (item.occulterDiameterKm !== undefined
          ? occultationResultText(language, ' · 直径 ', ' · D ') + item.occulterDiameterKm.toFixed(1) + ' km' : '') +
        (item.diameterKnown === true
          ? occultationResultText(language, '（已知）', ' (known)')
          : occultationResultText(language, '（H/albedo 估计，已知直径缺失）', ' (H/albedo estimate; diameter unknown)')) +
        (item.occulterMag !== undefined ? ' · V ' + item.occulterMag.toFixed(1) : ''))
      lines.push(occultationResultText(language, '带宽：', 'Band width: ') + (item.bandWidthKm ?? 0).toFixed(0) + ' km' +
        (item.maxDurationSec !== undefined
          ? occultationResultText(language, ' · 中心最长时长：', ' · max central duration: ') +
            occultationFormatDuration(item.maxDurationSec) : '') +
        (item.dropMag !== undefined ? ' · Δm ' + item.dropMag.toFixed(2) : ''))
      if (item.distanceToCenterKm !== undefined) {
        lines.push(occultationResultText(language, '站点距中心线：', 'Site distance to centerline: ') +
          item.distanceToCenterKm.toFixed(0) + ' km' +
          (item.inBand === true
            ? occultationResultText(language, ' · 带内', ' · in band')
            : occultationResultText(language, ' · 带外', ' · off band')))
      }
      if (item.inBand === false) {
        lines.push(occultationResultText(language, '站点位于带外，本地点未见掩星；仅给出近旁带位置参考。',
          'Site is outside the band: no occultation here, shown as a close-band reference only.'))
      }
      lines.push(occultationResultText(language, '形状/误差：等效圆；数据包未提供可靠 σ，不显示概率或 Rank。',
        'Shape/uncertainty: equivalent circle; no reliable sigma in the pack, so no probability or Rank is shown.'))
      if (item.dataEpochAgeDays !== undefined) {
        lines.push(occultationResultText(language, '数据历元年龄：', 'Data epoch age: ') +
          item.dataEpochAgeDays.toFixed(0) + occultationResultText(language, ' 天', ' days'))
      }
    }
    if (item.dataEpoch !== undefined && item.dataEpoch.length > 0) {
      lines.push(occultationResultText(language, '数据版本：', 'Data epoch: ') + item.dataEpoch)
    }
  }
  if (source !== undefined) {
    if (source.provider.length > 0 || source.product.length > 0) {
      lines.push(occultationResultText(language, '来源：', 'Source: ') + source.provider +
        (source.product.length > 0 ? ' · ' + source.product : ''))
    }
    if (source.version.length > 0) {
      lines.push(occultationResultText(language, '数据版本：', 'Revision: ') + source.version +
        (source.updatedAt.length > 0 ? ' · ' + source.updatedAt : ''))
    }
    if (source.license.length > 0) {
      lines.push(occultationResultText(language, '许可：', 'License: ') + source.license)
    }
    if (source.attribution.length > 0) {
      lines.push(occultationResultText(language, '署名：', 'Attribution: ') + source.attribution)
    }
  }
  return lines
}

function satelliteOrbitSourceText(item: SatelliteTransitItem, language: string): string {
  const raw = (item.propagationSource ?? '').trim().toLowerCase()
  const propagationSource = raw.length > 0 ? raw : (item.oemActive === true ? 'oem' : 'tle')
  if (propagationSource === 'oem' || propagationSource === 'hybrid') {
    const oemSource = (item.oemSource ?? '').trim().length > 0
      ? (item.oemSource ?? '').trim() : (item.oemOriginator ?? '').trim()
    const frame = (item.oemFrame ?? '').trim()
    const timeSystem = (item.oemTimeSystem ?? '').trim()
    const validUntil = (item.oemValidUntilUtc ?? '').trim()
    const label = propagationSource === 'hybrid'
      ? occultationResultText(language, 'OEM 高精度 + TLE 回退', 'OEM high precision + TLE fallback')
      : occultationResultText(language, 'OEM 高精度', 'OEM high precision')
    let text = label
    if (oemSource.length > 0) text += ' · ' + oemSource
    if (frame.length > 0 || timeSystem.length > 0) {
      text += ' · ' + (frame.length > 0 ? frame : 'EME2000') +
        (timeSystem.length > 0 ? '/' + timeSystem : '')
    }
    if (validUntil.length > 0) text += occultationResultText(language, ' · 有效至 ', ' · valid until ') + validUntil
    return text
  }
  return occultationResultText(language, '本地 TLE / SGP4', 'Local TLE / SGP4')
}

export function occultationSatelliteDetailTextLines(item: SatelliteTransitItem, language: string = 'zh',
  placeLookup?: OccultationResultPlaceLookup): Array<string> {
  const lines: Array<string> = []
  const base = satelliteTransitDetailLines(item, language)
  for (let i = 0; i < base.length; i++) lines.push(base[i])
  if ((item.satelliteId ?? '').length > 0) {
    lines.push(occultationResultText(language, 'NORAD 编号 ', 'NORAD ID ') + String(item.satelliteId) +
      occultationResultText(language, '   轨道数据：', '   Orbit data: ') + satelliteOrbitSourceText(item, language))
  }
  const best = item.bestPoint
  if (best !== undefined) {
    const bestLat = best.latitude ?? NaN
    const bestLon = best.longitude ?? NaN
    if (Number.isFinite(bestLat) && Number.isFinite(bestLon)) {
      const place = placeLookup !== undefined ? placeLookup.describePlace(bestLat, bestLon) : ''
      lines.push(occultationResultText(language, '最近走廊点 ', 'Nearest corridor point ') +
        bestLat.toFixed(2) + '°, ' + bestLon.toFixed(2) + '°' + (place.length > 0 ? ' · ' + place : ''))
    }
  }
  if (item.localVisible !== undefined) {
    lines.push(item.localVisible === true
      ? occultationResultText(language, '当前观测点位于可见带内，可直接本地观看。',
        'Current site lies inside the visible band; local viewing is possible.')
      : occultationResultText(language, '当前观测点未穿目标视面；可前往最近走廊点或移动观测点。',
        'Current site does not transit the target; go to the nearest corridor point or move the observer.'))
  }
  return lines
}

export function occultationForecastLocalSummary(local: OccultationForecastLocalResult | undefined,
  language: string = 'zh'): Array<string> {
  if (local === undefined) return []
  if (local.ok !== true) {
    return [local.error ?? occultationResultText(language, '本地重算失败', 'Local recompute failed')]
  }
  const lines: Array<string> = []
  if (local.limitedData === true) {
    lines.push(local.eventKind === 'planet-satellite-occultation'
      ? occultationResultText(language, '本机预报不重算该类型接触时刻：仅给出当前地点可见性。',
        'Local contacts are not recomputed for this event type; showing visibility only.')
      : occultationResultText(language, '预报缺少轨道/星位参数：仅给出可见性与带内位置。',
        'Forecast lacks orbital/star data: visibility and band position only.'))
  } else if (local.geometricTransit === true) {
    lines.push(occultationResultText(language, '本地掩始 ', 'Local D ') + occultationFormatClock(local.ingressJd) +
      '   ' + occultationResultText(language, '掩终 ', 'R ') + occultationFormatClock(local.egressJd) +
      occultationResultText(language, '   持续 ', '   duration ') + occultationFormatDuration(local.durationSec))
  } else {
    lines.push(occultationResultText(language, '该地点本地不掩（最小角距 ', 'No occultation at this site (min separation ') +
      (local.separationDeg ?? 0).toFixed(3) + '°)')
  }
  return lines
}
