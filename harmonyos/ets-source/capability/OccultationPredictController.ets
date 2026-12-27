// 掩星计算控制器：本地掩星预报导入/读取、站点重算、筛选、详情/地图选中与跳转。
// 依赖 CommandPort 与 OccultationPredictStore（预报数据 + 共享事件 UI 状态）；
// 不 import ArkUI/@ohos/getUIContext，不接收完整 AstroStore；请求序号自持。
import {
  StellariumBridgeResponse,
  OccultationForecastItem,
  OccultationForecastListResponse,
  OccultationImportResponse,
  OccultationForecastLocalResult,
  OccultationGenericProbe,
  LocalOccultationPredictResponse,
  OccultationPredictorStatusResponse
} from '../pages/StellariumTypes'
import { CommandPort } from '../bridge/CommandPort'
import { OccultationPredictStore } from '../state/OccultationPredictStore'
import {
  OccultationCalendarCondition,
  OccultationCalendarObserver,
  OccultationCalendarResult,
  OccultationCalendarSnapshot
} from '../common/types/OccultationCalendarTypes'
import {
  OCCULTATION_CALENDAR_MAX_ITEMS,
  cloneOccultationCalendarItem,
  occultationConditionFingerprint,
  occultationResultId
} from '../common/derive/occultationCalendar'
import { defaultOccultationForecastSourceInfo } from '../common/derive/occultationResultView'
import { OccultationEvent, OccultationEventSource, occultationEventFromForecast } from '../common/derive/occultationEvents'
import { OccultationViewRequest, occultationViewFromForecast } from '../common/derive/occultationView'
import { forecastLocalLines } from '../common/derive/occultationFormat'
import { currentSystemJD } from '../common/derive/astro'
import { occultationContactsForOccultationKind } from '../common/derive/occultationContacts'
import {
  OccultationQuery,
  OccultationOcculter,
  OccultationTargetType,
  occultationQuery,
  occultationQueryFromLegacyKind
} from '../common/derive/occultationTaxonomy'
import { AstroWorkerCoordinator } from './AstroWorkerCoordinator'

export interface OccultationPredictContext {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
}

interface LocalPredictRequestPayload {
  kind: string
  occulter: string
  targetType: string
  latitude: number
  longitude: number
  altitudeM: number
  fromJd: number
  toJd: number
  magLimit: number
  minAltitudeDeg: number
  maxSunAltitudeDeg: number
  maxDistanceKm: number
  minDurationSec: number
  minDiameterKm: number
  minDropMag: number
  objectQuery: string
}

interface LocalCacheEntry {
  events: Array<OccultationForecastItem>
  provider: string
  product: string
  revision: string
  license: string
  attribution: string
  updatedAt: string
}

export interface OccultationPredictHostHooks {
  publishAstroPanelState(): void
  scrollAstroPanelToTop(): void
  currentContext(): OccultationPredictContext
  executeOccultationView(request: OccultationViewRequest): void
  currentLanguage?: () => string
  importOccultationSnapshot?: (snapshot: OccultationCalendarSnapshot) => void
  toggleOccultationEventInCalendar?: (snapshot: OccultationCalendarSnapshot) => void
  onPredictRunningChanged?: (running: boolean) => void
  workerCoordinator?: AstroWorkerCoordinator
}

const WORKER_FG_PREDICT: string = 'occultation-predict'
const WORKER_FG_FORECAST_LOCAL: string = 'occultation-forecast-local'
const WORKER_FG_PROBE_PREFIX: string = 'occultation-probe-'

export class OccultationPredictController {
  private port: CommandPort
  private store: OccultationPredictStore
  private hooks: OccultationPredictHostHooks
  private loadSequence: number = 0
  private localSequence: number = 0
  private predictSequence: number = 0
  private probeSequence: number = 0
  private activeProbeOwners: Array<string> = []
  private localCache: Map<string, LocalCacheEntry> = new Map()
  private cachedSiteKey: string = ''

  private currentSiteKey(): string {
    const context = this.hooks.currentContext()
    return context.latitude.toFixed(3) + '|' + context.longitude.toFixed(3) + '|' + context.altitudeM.toFixed(0)
  }

  private invalidateForSiteChange(): void {
    const key = this.currentSiteKey()
    if (this.cachedSiteKey.length === 0) { this.cachedSiteKey = key; return }
    if (this.cachedSiteKey === key) return
    this.cachedSiteKey = key
    this.localCache.clear()
    this.store.localData = []
    this.store.localLoaded = false
    this.store.useLocalResults = true
    this.store.predictError = ''
    this.store.importSummary = ''
    this.reconcileSelection()
  }

  constructor(port: CommandPort, store: OccultationPredictStore, hooks: OccultationPredictHostHooks) {
    this.port = port
    this.store = store
    this.hooks = hooks
  }

  private beginForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.beginForeground(owner)
  }

  private endForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.endForeground(owner)
  }

  private endProbeOwner(owner: string): void {
    this.activeProbeOwners = this.activeProbeOwners.filter((item: string) => item !== owner)
    this.endForeground(owner)
  }

  private setPredictRunning(running: boolean): void {
    const changed = this.store.predictRunning !== running
    this.store.predictRunning = running
    if (changed && this.hooks.onPredictRunningChanged !== undefined) {
      this.hooks.onPredictRunningChanged(running)
    }
  }

  saveCurrentToCalendar(name?: string): void {
    const items = this.store.filtered()
    if (items.length === 0) return
    const snapshot = this.calendarSnapshotForItems(items, name)
    if (this.hooks.importOccultationSnapshot !== undefined) {
      this.hooks.importOccultationSnapshot(snapshot)
    }
  }

  toggleEventInCalendar(item: OccultationForecastItem): void {
    if (this.hooks.toggleOccultationEventInCalendar === undefined) return
    const snapshot = this.calendarSnapshotForItems([item])
    this.hooks.toggleOccultationEventInCalendar(snapshot)
  }

  private calendarSnapshotForItems(items: Array<OccultationForecastItem>,
    name?: string): OccultationCalendarSnapshot {
    const context = this.hooks.currentContext()
    const observer: OccultationCalendarObserver = {
      planet: 'Earth',
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: Math.max(0, context.altitudeM)
    }
    const local = this.store.useLocalResults
    const sourceMode: 'local-predict' | 'imported-forecast' = local ? 'local-predict' : 'imported-forecast'
    const predictorKind = this.nativePredictKind(this.store.predictKind)
    const fallback = defaultOccultationForecastSourceInfo(predictorKind)
    const days = local
      ? Math.max(1, Math.min(180, Math.round(this.store.predictDays)))
      : 30
    const fromJd = currentSystemJD()
    const toJd = fromJd + days
    const condition: OccultationCalendarCondition = {
      observer: observer,
      fromJd: fromJd,
      toJd: toJd,
      days: days,
      predictorKind: predictorKind,
      occulter: local ? this.store.predictOcculter : (this.store.predictOcculter.length > 0 ? this.store.predictOcculter : 'moon'),
      targetType: local ? this.store.predictTargetType : (this.store.predictTargetType.length > 0 ? this.store.predictTargetType : 'star'),
      magLimit: local ? this.store.predictMagLimit : 10,
      minAltitudeDeg: local ? this.store.predictMinAltitudeDeg : 10,
      maxSunAltitudeDeg: local ? this.store.predictMaxSunAltitudeDeg : -6,
      maxDistanceKm: local ? this.store.predictMaxDistanceKm : 300,
      minDurationSec: local ? this.store.predictMinDurationSec : 0,
      minDiameterKm: local ? this.store.predictMinDiameterKm : 0,
      minDropMag: local ? this.store.predictMinDropMag : 0,
      objectQuery: local ? this.store.predictObjectQuery : '',
      kindFilter: this.store.kindFilter.length > 0 ? this.store.kindFilter : 'all',
      localVisibleOnly: this.store.localVisibleOnly,
      sourceMode: sourceMode
    }
    const provider = this.store.provider.length > 0
      ? this.store.provider : (local ? fallback.provider : 'local-import')
    const product = this.store.product.length > 0
      ? this.store.product : (local ? fallback.product : 'Occultation forecast')
    const version = this.store.revision.length > 0
      ? this.store.revision : (local ? fallback.version : 'ohos')
    const license = this.store.license.length > 0
      ? this.store.license : (local ? fallback.license : 'source license not specified')
    const attribution = this.store.attribution.length > 0
      ? this.store.attribution : (local ? fallback.attribution : 'Imported local forecast')
    const copied: Array<OccultationForecastItem> = []
    for (let i = 0; i < items.length && copied.length < OCCULTATION_CALENDAR_MAX_ITEMS; i++) {
      copied.push(cloneOccultationCalendarItem(items[i]))
    }
    const now = Date.now()
    const fingerprint = occultationConditionFingerprint(condition)
    const result: OccultationCalendarResult = {
      resultId: occultationResultId(fingerprint, now),
      generatedAt: now,
      sourceKind: sourceMode,
      provider: provider,
      product: product,
      version: version,
      license: license,
      attribution: attribution,
      updatedAt: this.store.updatedAt,
      eventCount: copied.length,
      truncated: items.length > copied.length,
      items: copied
    }
    const snapshot: OccultationCalendarSnapshot = {
      condition: condition,
      result: result
    }
    if (name !== undefined && name.trim().length > 0) snapshot.name = name.trim()
    return snapshot
  }

  cancelLoad(): void {
    ++this.loadSequence
    this.store.forecastLoading = false
  }

  cancelLocal(): void {
    ++this.localSequence
    this.store.localLoading = false
    this.endForeground(WORKER_FG_FORECAST_LOCAL)
  }

  setLocalVisibleOnly(enabled: boolean): void {
    if (this.store.localVisibleOnly === enabled) return
    this.store.localVisibleOnly = enabled
    // 掩星预报列表目前按 kind 筛选；本地可见字段留给后续本机预报结果使用。
    this.hooks.publishAstroPanelState()
  }

  loadDataStatus(): void {
    const port = this.port
    if (port === null) return
    port.requestInteractive('getOccultationPredictorDataStatus', '{}', (r: StellariumBridgeResponse) => {
      const raw = r as Object as OccultationPredictorStatusResponse
      if (raw.ok !== true) {
        this.store.dataIndexAvailable = false
        this.store.dataIndexError = typeof r.error === 'string' ? r.error : '星表索引状态读取失败'
        this.hooks.publishAstroPanelState()
        return
      }
      const lunar = raw.lunarIndex !== undefined ? raw.lunarIndex : raw.lunar
      if (lunar !== undefined) {
        this.store.dataIndexAvailable = lunar.available === true
        this.store.dataIndexCount = lunar.count ?? 0
        this.store.dataIndexMagLimit = lunar.magLimit ?? 0
        this.store.dataIndexVersion = lunar.indexVersion ?? lunar.file ?? lunar.source?.version ?? (lunar.version !== undefined ? lunar.version.toString() : '')
        this.store.dataIndexSha256 = lunar.sha256 ?? ''
        this.store.dataIndexLicense = lunar.source?.license ?? ''
        this.store.dataIndexAttribution = lunar.source?.attribution ?? ''
        this.store.dataIndexError = lunar.error ?? ''
      }
      const asteroid = raw.asteroidPack !== undefined ? raw.asteroidPack
        : (raw.asteroid !== undefined ? raw.asteroid : undefined)
      if (asteroid !== undefined) {
        this.store.asteroidPackAvailable = asteroid.available === true
        this.store.asteroidPackCount = asteroid.count ?? 0
        this.store.asteroidPackKnownDiameterCount = asteroid.knownDiameterCount ?? 0
        this.store.asteroidPackEstimatedDiameterCount = asteroid.estimatedDiameterCount ?? 0
        this.store.asteroidPackVersion = asteroid.indexVersion ?? ''
        this.store.asteroidPackSha256 = asteroid.sha256 ?? ''
        this.store.asteroidPackEpochJdMin = asteroid.epochJdMin ?? 0
        this.store.asteroidPackEpochJdMax = asteroid.epochJdMax ?? 0
        this.store.asteroidPackCoverageFromJd = asteroid.coverageFromJd ?? 0
        this.store.asteroidPackCoverageToJd = asteroid.coverageToJd ?? 0
        this.store.asteroidPackLicense = asteroid.source?.license ?? ''
        this.store.asteroidPackAttribution = asteroid.source?.attribution ?? ''
        this.store.asteroidPackError = asteroid.error ?? ''
      }
      const planetStars = raw.planetStars !== undefined ? raw.planetStars : raw.skyIndex
      if (planetStars !== undefined) {
        this.store.planetStarIndexAvailable = planetStars.available === true
        this.store.planetStarIndexCount = planetStars.count ?? 0
        this.store.planetStarIndexMagLimit = planetStars.magLimit ?? 0
        this.store.planetStarIndexVersion = planetStars.indexVersion ?? planetStars.file ??
          planetStars.source?.version ?? (planetStars.version !== undefined ? planetStars.version.toString() : '')
        this.store.planetStarIndexSha256 = planetStars.sha256 ?? ''
        this.store.planetStarIndexLicense = planetStars.source?.license ?? ''
        this.store.planetStarIndexAttribution = planetStars.source?.attribution ?? ''
        this.store.planetStarIndexError = planetStars.error ?? ''
      }
      this.hooks.publishAstroPanelState()
    }, () => {
      this.store.dataIndexAvailable = false
      this.store.dataIndexError = '星表索引状态读取超时'
      this.hooks.publishAstroPanelState()
    })
  }

  private nativePredictKind(kind: string): string {
    const query = occultationQueryFromLegacyKind(kind)
    return query !== undefined ? query.predictorKind : 'lunar-occultation'
  }

  private categoryOcculter(clean: string): OccultationOcculter | undefined {
    if (clean === 'moon') return 'moon'
    if (clean === 'planet') return 'planet'
    if (clean === 'asteroid') return 'asteroid'
    return undefined
  }

  private rememberedTargetType(occulter: OccultationOcculter): OccultationTargetType {
    if (occulter === 'moon') return this.store.predictMoonTargetType
    if (occulter === 'planet') return this.store.predictPlanetTargetType
    return 'star'
  }

  private activatePredictQuery(query: OccultationQuery): void {
    const store = this.store
    if (store.predictKind === query.predictorKind && store.predictOcculter === query.occulter &&
      store.predictTargetType === query.targetType) return
    const changedKind = store.predictKind !== query.predictorKind
    if (changedKind && store.localLoaded) {
      this.localCache.set(store.predictKind, {
        events: store.localData.slice(),
        provider: store.provider,
        product: store.product,
        revision: store.revision,
        license: store.license,
        attribution: store.attribution,
        updatedAt: store.updatedAt
      })
    }
    if (query.occulter === 'moon') store.predictMoonTargetType = query.targetType
    else if (query.occulter === 'planet') store.predictPlanetTargetType = query.targetType
    store.predictOcculter = query.occulter
    store.predictTargetType = query.targetType
    store.predictKind = query.predictorKind
    store.predictError = ''
    if (changedKind) {
      store.kindFilter = 'all'
      const cached = this.localCache.get(query.predictorKind)
      if (cached !== undefined) {
        store.localData = cached.events.slice()
        store.localLoaded = true
        store.useLocalResults = true
        store.provider = cached.provider
        store.product = cached.product
        store.revision = cached.revision
        store.license = cached.license
        store.attribution = cached.attribution
        store.updatedAt = cached.updatedAt
      } else {
        store.localData = []
        store.localLoaded = false
        store.useLocalResults = true
      }
      this.reconcileSelection()
    }
    this.hooks.publishAstroPanelState()
  }

  setPredictKind(kind: string): void {
    const clean = kind.trim().toLowerCase()
    if (clean.length === 0) return
    const category = this.categoryOcculter(clean)
    let query: OccultationQuery | undefined = undefined
    if (category !== undefined) {
      query = occultationQuery(category, this.rememberedTargetType(category))
    } else {
      query = occultationQueryFromLegacyKind(clean)
    }
    if (query === undefined) return
    this.activatePredictQuery(query)
  }

  setPredictTargetType(targetType: string): void {
    const clean = targetType.trim().toLowerCase()
    let target: OccultationTargetType | undefined = undefined
    if (clean === 'star' || clean === '恒星' || clean === 'stars') target = 'star'
    else if (clean === 'planet' || clean === '行星' || clean === 'planets') target = 'planet'
    else if (clean === 'satellite' || clean === '卫星' || clean === 'satellites') target = 'satellite'
    if (target === undefined) return
    const occulter = this.store.predictOcculter
    this.activatePredictQuery(occultationQuery(occulter, target))
  }

  applyPredictOptions(days: number, magLimit: number, minAltitudeDeg: number, maxSunAltitudeDeg: number,
    maxDistanceKm: number, minDurationSec: number, minDiameterKm: number, minDropMag: number, objectQuery: string): void {
    this.store.predictDays = Number.isFinite(days) ? Math.max(1, Math.min(180, Math.round(days))) : 30
    this.store.predictMagLimit = Number.isFinite(magLimit) ? Math.max(4, Math.min(12.5, magLimit)) : 10.0
    this.store.predictMinAltitudeDeg = Number.isFinite(minAltitudeDeg)
      ? Math.max(-90, Math.min(90, minAltitudeDeg)) : 10
    this.store.predictMaxSunAltitudeDeg = Number.isFinite(maxSunAltitudeDeg)
      ? Math.max(-90, Math.min(90, maxSunAltitudeDeg)) : -6
    this.store.predictMaxDistanceKm = Number.isFinite(maxDistanceKm) ? Math.max(10, Math.min(5000, maxDistanceKm)) : 300
    this.store.predictMinDurationSec = Number.isFinite(minDurationSec) ? Math.max(0, minDurationSec) : 0
    this.store.predictMinDiameterKm = Number.isFinite(minDiameterKm) ? Math.max(0, minDiameterKm) : 0
    this.store.predictMinDropMag = Number.isFinite(minDropMag) ? Math.max(0, minDropMag) : 0
    this.store.predictObjectQuery = objectQuery.trim()
    this.store.optionsOpen = false
    this.startPredict()
  }

  startPredict(): void {
    const port = this.port
    if (port === null) return
    this.invalidateForSiteChange()
    const context = this.hooks.currentContext()
    const fromJd = currentSystemJD()
    const predictorKind = this.nativePredictKind(this.store.predictKind)
    const payload: LocalPredictRequestPayload = {
      kind: predictorKind,
      occulter: this.store.predictOcculter,
      targetType: this.store.predictTargetType,
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: context.altitudeM,
      fromJd: fromJd,
      toJd: fromJd + this.store.predictDays,
      magLimit: this.store.predictMagLimit,
      minAltitudeDeg: this.store.predictMinAltitudeDeg,
      maxSunAltitudeDeg: this.store.predictMaxSunAltitudeDeg,
      maxDistanceKm: this.store.predictMaxDistanceKm,
      minDurationSec: this.store.predictMinDurationSec,
      minDiameterKm: this.store.predictMinDiameterKm,
      minDropMag: this.store.predictMinDropMag,
      objectQuery: this.store.predictObjectQuery
    }
    const requestId = ++this.predictSequence
    this.store.kindFilter = 'all'
    this.setPredictRunning(true)
    this.store.predictProgress = 0
    const asteroidKind = predictorKind === 'asteroid-occultation'
    this.store.predictTotal = asteroidKind ? 0 : this.store.predictDays
    this.store.predictUnit = asteroidKind ? 'objects' : 'days'
    this.store.predictError = ''
    this.store.optionsOpen = false
    this.hooks.publishAstroPanelState()
    this.beginForeground(WORKER_FG_PREDICT)
    port.requestLongRunning('predictLocalOccultations', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.predictSequence) return
      this.endForeground(WORKER_FG_PREDICT)
      this.setPredictRunning(false)
      const raw = r as Object as LocalOccultationPredictResponse
      if (raw.cancelled === true) {
        this.store.predictError = ''
        this.hooks.publishAstroPanelState()
        return
      }
      if (raw.ok !== true) {
        this.store.predictError = typeof r.error === 'string' ? r.error : '本机掩星预报失败'
        this.hooks.publishAstroPanelState()
        return
      }
      const list = Array.isArray(raw.events) ? raw.events as Array<OccultationForecastItem> : []
      for (let i = 0; i < list.length; i++) {
        list[i].sourceKind = 'local'
      }
      const source = raw.source
      let providerFallback = 'local-lunar-ephemeris'
      let versionFallback = 'hip-gaia3-bundled|elp82|mean-limb'
      let attributionFallback = 'ESA/Gaia/DPAC; Hipparcos; ELP2000-82B'
      if (predictorKind === 'asteroid-occultation') {
        providerFallback = 'local-asteroid-nbody'
        versionFallback = 'asteroid-pack-v1|nbody'
      } else if (predictorKind === 'lunar-planet-occultation') {
        providerFallback = 'local-planet-ephemeris'
        versionFallback = 'lunar-planet-v1|elp82|mean-limb'
      } else if (predictorKind === 'planet-satellite-occultation') {
        providerFallback = 'local-planet-satellites'
        versionFallback = 'planet-satellite-v1|planet-moons'
      } else if (predictorKind === 'planet-star-occultation') {
        providerFallback = 'local-planet-star-ephemeris'
        versionFallback = 'planet-star-v1|vsop87|hip-gaia3-bundled'
        attributionFallback = 'VSOP87; Stellarium hip_gaia3 catalog (ESA/Gaia/DPAC; Hipparcos)'
      }
      const provider = source !== undefined && source.provider !== undefined ? source.provider : providerFallback
      const product = source !== undefined && source.product !== undefined ? source.product : 'Stellarium local occultation predictor'
      const version = source !== undefined && source.version !== undefined ? source.version : versionFallback
      const license = source !== undefined && source.license !== undefined ? source.license : 'bundled catalog terms'
      const attribution = source !== undefined && source.attribution !== undefined
        ? source.attribution : attributionFallback
      this.store.localData = list
      this.store.localLoaded = true
      this.store.useLocalResults = true
      this.store.provider = provider
      this.store.product = product
      this.store.revision = raw.revision !== undefined ? raw.revision : version
      this.store.license = license
      this.store.attribution = attribution
      this.store.updatedAt = raw.generatedAt !== undefined ? raw.generatedAt : ''
      this.store.predictProgress = this.store.predictTotal
      this.store.predictError = ''
      this.store.importSummary = ''
      this.localCache.set(this.store.predictKind, {
        events: list.slice(),
        provider: provider,
        product: product,
        revision: this.store.revision,
        license: license,
        attribution: attribution,
        updatedAt: this.store.updatedAt
      })
      this.reconcileSelection()
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.predictSequence) return
      this.endForeground(WORKER_FG_PREDICT)
      this.setPredictRunning(false)
      this.store.predictError = typeof failure.error === 'string' ? failure.error : '本机掩星预报超时'
      this.hooks.publishAstroPanelState()
    }, (progress: StellariumBridgeResponse) => {
      if (requestId !== this.predictSequence) return
      const raw = progress as Object as LocalOccultationPredictResponse
      if (typeof raw.progress === 'number') this.store.predictProgress = raw.progress
      if (typeof raw.total === 'number') this.store.predictTotal = raw.total
      if (raw.unit === 'objects') this.store.predictUnit = 'objects'
      this.setPredictRunning(true)
      this.hooks.publishAstroPanelState()
    }, 600, () => requestId !== this.predictSequence)
  }

  cancelPredict(): void {
    ++this.predictSequence
    this.endForeground(WORKER_FG_PREDICT)
    this.setPredictRunning(false)
    this.store.predictError = ''
    this.hooks.publishAstroPanelState()
    const port = this.port
    if (port !== null) {
      port.requestInteractive('predictLocalOccultations', JSON.stringify({ cancel: true }), () => {}, () => {})
    }
  }

  private forecastSource(): OccultationEventSource {
    return {
      provider: this.store.provider || 'local-import',
      product: this.store.product || 'Occultation forecast',
      version: this.store.revision || 'ohos',
      license: this.store.license || 'source license not specified',
      attribution: this.store.attribution || 'Imported local forecast'
    }
  }

  private applyListMetadata(raw: OccultationForecastListResponse): void {
    this.store.revision = raw.revision ?? ''
    this.store.provider = raw.provider ?? ''
    this.store.product = raw.product ?? ''
    this.store.license = raw.license ?? ''
    this.store.attribution = raw.attribution ?? ''
    this.store.updatedAt = raw.updatedAt ?? ''
  }

  private reconcileSelection(): void {
    const visible = this.store.filtered()
    let stillThere = false
    for (let i = 0; i < visible.length; i++) {
      if (visible[i].id === this.store.selectedId) { stillThere = true; break }
    }
    if (!stillThere) {
      this.store.selectedId = visible.length > 0 ? (visible[0].id ?? '') : ''
      this.store.localResult = undefined
      this.store.localError = ''
    }
    if (visible.length === 0) this.store.extraDetailOpen = false
  }

  load(): void {
    const port = this.port
    if (port === null) return
    this.invalidateForSiteChange()
    this.loadDataStatus()
    if (this.store.localLoaded && this.store.useLocalResults) {
      this.reconcileSelection()
      this.hooks.publishAstroPanelState()
      return
    }
    const requestId = ++this.loadSequence
    this.store.forecastLoading = true
    this.store.forecastError = ''
    this.hooks.publishAstroPanelState()
    port.requestInteractive('getOccultationForecasts', '{}', (r: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      const raw = r as Object as OccultationForecastListResponse
      if (raw.ok === true) {
        const list = Array.isArray(raw.events) ? raw.events as Array<OccultationForecastItem> : []
        this.store.forecastData = list
        this.store.externalCount = typeof raw.total === 'number' ? raw.total : list.length
        this.store.forecastLoaded = true
        this.store.useLocalResults = false
        this.store.forecastError = ''
        this.applyListMetadata(raw)
        this.reconcileSelection()
      } else {
        this.store.forecastLoaded = true
        this.store.forecastError = typeof r.error === 'string' ? r.error : '读取本地掩星预报失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      this.store.forecastError = typeof failure.error === 'string' ? failure.error : '读取本地掩星预报超时'
      this.hooks.publishAstroPanelState()
    })
  }

  importContent(content: string, fileName: string): void {
    const port = this.port
    if (port === null) return
    this.store.forecastError = ''
    this.store.importSummary = ''
    const requestId = ++this.loadSequence
    this.store.forecastLoading = true
    this.hooks.publishAstroPanelState()
    port.requestInteractive('importOccultationData', JSON.stringify({ content: content, fileName: fileName }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      const raw = r as Object as OccultationImportResponse
      if (raw.ok === true) {
        const list = Array.isArray(raw.events) ? raw.events as Array<OccultationForecastItem> : []
        this.store.forecastData = list
        this.store.externalCount = typeof raw.total === 'number' ? raw.total : list.length
        this.store.forecastLoaded = true
        this.store.useLocalResults = false
        this.store.forecastError = ''
        this.applyListMetadata(raw)
        this.store.importSummary = '新增 ' + (raw.added ?? 0).toString() +
          ' · 更新 ' + (raw.updated ?? 0).toString() + ' · 移除 ' + (raw.removed ?? 0).toString() +
          ' · 未变 ' + (raw.unchanged ?? 0).toString() + ' · 校验失败 ' + (raw.failedCount ?? 0).toString()
        this.reconcileSelection()
      } else {
        this.store.forecastError = typeof r.error === 'string' ? r.error : '掩星预报导入失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      this.store.forecastError = typeof failure.error === 'string' ? failure.error : '掩星预报导入超时'
      this.hooks.publishAstroPanelState()
    })
  }

  removeImportedData(): void {
    const port = this.port
    if (port === null) return
    const requestId = ++this.loadSequence
    this.store.forecastLoading = true
    this.store.forecastError = ''
    this.hooks.publishAstroPanelState()
    port.requestInteractive('removeOccultationData', JSON.stringify({ all: true }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      const raw = r as Object as OccultationImportResponse
      if (raw.ok === true) {
        this.store.forecastData = []
        this.store.externalCount = 0
        this.store.forecastLoaded = true
        this.store.forecastError = ''
        this.store.importSummary = '已删除导入预报'
        this.store.useLocalResults = this.store.localLoaded && this.store.localData.length > 0
        if (!this.store.useLocalResults) {
          this.store.revision = ''
          this.store.provider = ''
          this.store.product = ''
          this.store.license = ''
          this.store.attribution = ''
          this.store.updatedAt = ''
        }
        this.reconcileSelection()
      } else {
        this.store.forecastError = typeof r.error === 'string' ? r.error : '删除导入预报失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.forecastLoading = false
      this.store.forecastError = typeof failure.error === 'string' ? failure.error : '删除导入预报超时'
      this.hooks.publishAstroPanelState()
    })
  }

  private selectedItem(): OccultationForecastItem | undefined {
    const list = this.store.filtered()
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.store.selectedId) return list[i]
    }
    return list.length > 0 ? list[0] : undefined
  }

  computeLocalForSelected(): void {
    const port = this.port
    if (port === null) return
    const item = this.selectedItem()
    if (item === undefined) return
    const eventId = item.id ?? ''
    const context = this.hooks.currentContext()
    this.store.selectedId = eventId
    const requestId = ++this.localSequence
    this.store.localLoading = true
    this.store.localError = ''
    this.store.localResult = undefined
    this.hooks.publishAstroPanelState()
    this.beginForeground(WORKER_FG_FORECAST_LOCAL)
    port.requestLongRunning('computeOccultationForecastLocal', JSON.stringify({
      eventId: eventId, latitude: context.latitude, longitude: context.longitude,
      altitudeM: context.altitudeM, altKm: context.altitudeM / 1000
    }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
      this.endForeground(WORKER_FG_FORECAST_LOCAL)
      this.store.localLoading = false
      const raw = r as Object as OccultationForecastLocalResult
      if (raw.ok === true) {
        this.store.localResult = raw
        this.store.localError = ''
      } else {
        this.store.localError = typeof r.error === 'string' ? r.error : '掩星本地重算失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
      this.endForeground(WORKER_FG_FORECAST_LOCAL)
      this.store.localLoading = false
      this.store.localError = typeof failure.error === 'string' ? failure.error : '掩星本地重算超时'
      this.hooks.publishAstroPanelState()
    }, (_progress: StellariumBridgeResponse) => {}, 240, () => requestId !== this.localSequence)
  }

  jumpToItem(item: OccultationForecastItem, localOnly: boolean, phase: string = 'start'): void {
    const request = occultationViewFromForecast(item, localOnly, phase, this.forecastSource(), this.language())
    if (request === undefined) return
    this.hooks.executeOccultationView(request)
  }

  selectEvent(eventId: string): void {
    this.store.selectedId = eventId
    this.store.localResult = undefined
    this.store.localError = ''
    this.hooks.publishAstroPanelState()
  }

  private mapIds(): Array<string> {
    const ids: Array<string> = []
    const filter = this.store.mapFilter
    const selected = this.store.selectedId
    const list = this.store.filtered()
    for (let i = 0; i < list.length; i++) {
      const id = list[i].id ?? ''
      if (id.length === 0) continue
      const kind = list[i].kind ?? ''
      if (filter === 'selected' && id !== selected) continue
      if (filter === 'solar') continue
      if (filter === 'lunar' && kind !== 'lunar-occultation' && kind !== 'lunar-planet-occultation') continue
      if (filter === 'asteroid' && kind !== 'asteroid-occultation') continue
      if (filter === 'planet' && kind !== 'planet-star-occultation' &&
        kind !== 'planet-satellite-occultation' && kind !== 'satellite-planet-transit') continue
      ids.push(id)
    }
    return ids
  }

  cycleEvent(direction: number): void {
    const list = this.mapIds()
    if (list.length === 0) return
    let index = 0
    for (let i = 0; i < list.length; i++) {
      if (list[i] === this.store.selectedId) { index = i; break }
    }
    const next = (index + (direction >= 0 ? 1 : -1) + list.length) % list.length
    this.selectEvent(list[next])
  }

  setKindFilter(filter: string): void {
    const clean = filter.trim().toLowerCase()
    let target = 'all'
    if (clean.length > 0 && clean !== 'all') {
      const query = occultationQueryFromLegacyKind(clean)
      if (query === undefined) return
      target = query.predictorKind
    }
    if (this.store.kindFilter === target) return
    this.store.kindFilter = target
    this.reconcileSelection()
    this.hooks.publishAstroPanelState()
  }

  openDetail(eventId: string): void {
    const cleanId = eventId.trim()
    let targetId = cleanId
    if (targetId.length === 0) {
      targetId = this.store.selectedId
      if (targetId.length === 0) {
        const list = this.store.filtered()
        targetId = list.length > 0 ? (list[0].id ?? '') : ''
      }
    }
    this.store.selectedId = targetId
    this.store.localResult = undefined
    this.store.localError = ''
    this.store.extraDetailOpen = true
    this.store.optionsOpen = false
    this.hooks.scrollAstroPanelToTop()
    this.hooks.publishAstroPanelState()
  }

  closeDetail(): void {
    if (!this.store.extraDetailOpen) return
    this.store.extraDetailOpen = false
    this.hooks.scrollAstroPanelToTop()
    this.hooks.publishAstroPanelState()
  }

  openOptions(): void {
    if (this.store.optionsOpen) return
    this.store.extraDetailOpen = false
    this.store.optionsOpen = true
    this.hooks.publishAstroPanelState()
  }

  closeOptions(): void {
    if (!this.store.optionsOpen) return
    this.store.optionsOpen = false
    this.hooks.publishAstroPanelState()
  }

  setMapFilter(filter: string): void {
    const clean = filter.trim().toLowerCase()
    if (clean !== 'all' && clean !== 'solar' && clean !== 'lunar' && clean !== 'asteroid' && clean !== 'planet' && clean !== 'selected') return
    this.store.mapFilter = clean
    this.hooks.publishAstroPanelState()
  }

  toggleMapLayer(layer: string): void {
    const clean = layer.trim().toLowerCase()
    if (clean === 'centerline' || clean === 'centerlines') {
      this.store.mapLayerCenterlines = !this.store.mapLayerCenterlines
    } else if (clean === 'bounds') {
      this.store.mapLayerBounds = !this.store.mapLayerBounds
    } else if (clean === 'uncertainty') {
      this.store.mapLayerUncertainty = !this.store.mapLayerUncertainty
    } else if (clean === 'daynight' || clean === 'day-night') {
      this.store.mapLayerDayNight = !this.store.mapLayerDayNight
    } else {
      return
    }
    this.hooks.publishAstroPanelState()
  }

  private language(): string {
    if (this.hooks.currentLanguage !== undefined) {
      const value = this.hooks.currentLanguage()
      if (value.length > 0) return value
    }
    return 'zh'
  }

  probeLocalAt(latitude: number, longitude: number, itemOverride?: OccultationForecastItem,
    sourceOverride?: OccultationEventSource): Promise<OccultationGenericProbe | undefined> {
    return new Promise<OccultationGenericProbe | undefined>((resolve) => {
      const port = this.port
      if (port === null) { resolve(undefined); return }
      const item = itemOverride !== undefined ? itemOverride : this.selectedItem()
      if (item === undefined) { resolve(undefined); return }
      const lang = this.language()
      const event: OccultationEvent = occultationEventFromForecast(item, lang,
        sourceOverride !== undefined ? sourceOverride : this.forecastSource())
      const eventId = item.id ?? ''
      const kind = event.kind
      const context = this.hooks.currentContext()
      const probeOwner = WORKER_FG_PROBE_PREFIX + (++this.probeSequence).toString()
      this.activeProbeOwners.push(probeOwner)
      this.beginForeground(probeOwner)
      port.requestLongRunning('computeOccultationForecastLocal', JSON.stringify({
        eventId: eventId, latitude: latitude, longitude: longitude,
        altitudeM: context.altitudeM, altKm: context.altitudeM / 1000
      }), (r: StellariumBridgeResponse) => {
        this.endProbeOwner(probeOwner)
        const raw = r as Object as OccultationForecastLocalResult
        if (raw.ok !== true) { resolve(undefined); return }
        const contacts = raw.limitedData === true || raw.geometricTransit !== true ? []
          : occultationContactsForOccultationKind(kind, raw.ingressJd,
            raw.maxJd !== undefined && Number.isFinite(raw.maxJd) && raw.maxJd > 0 ? raw.maxJd : event.jdUtc,
            raw.egressJd, raw.localVisible === true)
        const probe: OccultationGenericProbe = {
          title: event.title,
          lines: forecastLocalLines(raw, lang),
          visible: raw.localVisible === true,
          eventId: eventId,
          kind: event.kind,
          contacts: contacts,
          eventContacts: event.contacts,
          eventKind: event.kind,
          eventSubtype: event.subtype,
          siteKey: kind + '|' + eventId
        }
        resolve(probe)
      }, () => { this.endProbeOwner(probeOwner); resolve(undefined) }, (_progress: StellariumBridgeResponse) => {}, 240)
    })
  }
}
