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
  OccultationEventSource,
  occultationEventFromForecast,
  occultationJumpPlanForEvent
} from '../common/derive/occultationEvents'
import { forecastLocalLines } from '../common/derive/occultationFormat'

export interface OccultationPredictContext {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
}

interface LocalPredictRequestPayload {
  kind: string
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
  viewEventAtLocation(jd: number, label: string, target: string, isSolar: boolean, moveObserver: boolean,
    latitude: number, longitude: number, placeLabel: string, preRollDays: number,
    selectType?: string, selectId?: string): void
}

export class OccultationPredictController {
  private port: CommandPort
  private store: OccultationPredictStore
  private hooks: OccultationPredictHostHooks
  private loadSequence: number = 0
  private localSequence: number = 0
  private predictSequence: number = 0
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

  cancelLoad(): void {
    ++this.loadSequence
    this.store.forecastLoading = false
  }

  cancelLocal(): void {
    ++this.localSequence
    this.store.localLoading = false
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
      this.hooks.publishAstroPanelState()
    }, () => {
      this.store.dataIndexAvailable = false
      this.store.dataIndexError = '星表索引状态读取超时'
      this.hooks.publishAstroPanelState()
    })
  }

  private nativePredictKind(kind: string): string {
    if (kind === 'asteroid') return 'asteroid-occultation'
    if (kind === 'lunar-planet') return 'lunar-planet-occultation'
    if (kind === 'planet-satellite') return 'planet-satellite-occultation'
    return 'lunar-occultation'
  }

  setPredictKind(kind: string): void {
    const clean = kind.trim().toLowerCase()
    if (clean !== 'lunar' && clean !== 'lunar-planet' && clean !== 'asteroid' &&
      clean !== 'planet-satellite') return
    if (this.store.predictKind === clean) return
    if (this.store.localLoaded) {
      this.localCache.set(this.store.predictKind, {
        events: this.store.localData.slice(),
        provider: this.store.provider,
        product: this.store.product,
        revision: this.store.revision,
        license: this.store.license,
        attribution: this.store.attribution,
        updatedAt: this.store.updatedAt
      })
    }
    this.store.predictKind = clean
    this.store.predictError = ''
    const cached = this.localCache.get(clean)
    if (cached !== undefined) {
      this.store.localData = cached.events.slice()
      this.store.localLoaded = true
      this.store.useLocalResults = true
      this.store.provider = cached.provider
      this.store.product = cached.product
      this.store.revision = cached.revision
      this.store.license = cached.license
      this.store.attribution = cached.attribution
      this.store.updatedAt = cached.updatedAt
    } else {
      this.store.localData = []
      this.store.localLoaded = false
      this.store.useLocalResults = true
    }
    this.reconcileSelection()
    this.hooks.publishAstroPanelState()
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
    const payload: LocalPredictRequestPayload = {
      kind: this.nativePredictKind(this.store.predictKind),
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: context.altitudeM,
      fromJd: context.jd,
      toJd: context.jd + this.store.predictDays,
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
    this.store.predictRunning = true
    this.store.predictProgress = 0
    this.store.predictTotal = this.store.predictKind === 'asteroid' ? 0 : this.store.predictDays
    this.store.predictUnit = this.store.predictKind === 'asteroid' ? 'objects' : 'days'
    this.store.predictError = ''
    this.store.optionsOpen = false
    this.hooks.publishAstroPanelState()
    port.requestLongRunning('predictLocalOccultations', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.predictSequence) return
      this.store.predictRunning = false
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
      const providerFallback = this.store.predictKind === 'asteroid' ? 'local-asteroid-nbody'
        : (this.store.predictKind === 'lunar-planet' ? 'local-planet-ephemeris'
          : (this.store.predictKind === 'planet-satellite' ? 'local-planet-satellites' : 'local-lunar-ephemeris'))
      const versionFallback = this.store.predictKind === 'asteroid' ? 'asteroid-pack-v1|nbody'
        : (this.store.predictKind === 'lunar-planet' ? 'lunar-planet-v1|elp82|mean-limb'
          : (this.store.predictKind === 'planet-satellite' ? 'planet-satellite-v1|planet-moons' : 'lunar-stars-v1|elp82|mean-limb'))
      const provider = source !== undefined && source.provider !== undefined ? source.provider : providerFallback
      const product = source !== undefined && source.product !== undefined ? source.product : 'Stellarium local occultation predictor'
      const version = source !== undefined && source.version !== undefined ? source.version : versionFallback
      const license = source !== undefined && source.license !== undefined ? source.license : 'bundled catalog terms'
      const attribution = source !== undefined && source.attribution !== undefined
        ? source.attribution : 'ESA/Gaia/DPAC; Hipparcos; ELP2000-82B'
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
      this.store.predictRunning = false
      this.store.predictError = typeof failure.error === 'string' ? failure.error : '本机掩星预报超时'
      this.hooks.publishAstroPanelState()
    }, (progress: StellariumBridgeResponse) => {
      if (requestId !== this.predictSequence) return
      const raw = progress as Object as LocalOccultationPredictResponse
      if (typeof raw.progress === 'number') this.store.predictProgress = raw.progress
      if (typeof raw.total === 'number') this.store.predictTotal = raw.total
      if (raw.unit === 'objects') this.store.predictUnit = 'objects'
      this.store.predictRunning = true
      this.hooks.publishAstroPanelState()
    }, 600, () => requestId !== this.predictSequence)
  }

  cancelPredict(): void {
    ++this.predictSequence
    this.store.predictRunning = false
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
    port.requestInteractive('computeOccultationForecastLocal', JSON.stringify({
      eventId: eventId, latitude: context.latitude, longitude: context.longitude
    }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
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
      this.store.localLoading = false
      this.store.localError = typeof failure.error === 'string' ? failure.error : '掩星本地重算超时'
      this.hooks.publishAstroPanelState()
    })
  }

  jumpToItem(item: OccultationForecastItem, localOnly: boolean): void {
    const event = occultationEventFromForecast(item, 'zh', this.forecastSource())
    const plan = occultationJumpPlanForEvent(event, localOnly, 'zh')
    if (!plan.valid) return
    this.hooks.viewEventAtLocation(plan.jd, plan.label, plan.target, plan.isSolar, plan.moveObserver,
      plan.latitude, plan.longitude, plan.placeLabel, plan.preRollDays, plan.selectType, plan.selectId)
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
      if (filter === 'planet') continue
      if (filter === 'lunar' && kind !== 'lunar-occultation' && kind !== 'lunar-planet-occultation') continue
      if (filter === 'asteroid' && kind !== 'asteroid-occultation') continue
      if (filter === 'planet' && kind !== 'satellite-planet-transit' && kind !== 'planet-satellite-occultation') continue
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
    if (clean !== 'all' && clean !== 'lunar-occultation' && clean !== 'lunar-planet-occultation' &&
      clean !== 'asteroid-occultation' && clean !== 'planet-satellite-occultation') return
    if (this.store.kindFilter === clean) return
    this.store.kindFilter = clean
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

  probeLocalAt(latitude: number, longitude: number): Promise<OccultationGenericProbe | undefined> {
    return new Promise<OccultationGenericProbe | undefined>((resolve) => {
      const port = this.port
      if (port === null) { resolve(undefined); return }
      if (this.store.useLocalResults) { resolve(undefined); return }
      let item: OccultationForecastItem | undefined = undefined
      const list = this.store.forecastData
      for (let i = 0; i < list.length; i++) {
        if (list[i].id === this.store.selectedId) { item = list[i]; break }
      }
      if (item === undefined) { resolve(undefined); return }
      const eventId = item.id ?? ''
      const kind = item.kind ?? ''
      const targetName = item.target ?? ''
      port.requestInteractive('computeOccultationForecastLocal', JSON.stringify({
        eventId: eventId, latitude: latitude, longitude: longitude
      }), (r: StellariumBridgeResponse) => {
        const raw = r as Object as OccultationForecastLocalResult
        if (raw.ok !== true) { resolve(undefined); return }
        const titlePrefix = kind === 'lunar-occultation' ? '月掩 '
          : (kind === 'lunar-planet-occultation' ? '月掩行星 '
            : (kind === 'planet-satellite-occultation' ? '行星掩卫星 ' : '小行星掩 '))
        resolve({
          title: titlePrefix + targetName,
          lines: forecastLocalLines(raw, 'zh'),
          visible: raw.localVisible === true,
          eventId: eventId,
          kind: raw.eventKind
        })
      }, () => { resolve(undefined) })
    })
  }
}
