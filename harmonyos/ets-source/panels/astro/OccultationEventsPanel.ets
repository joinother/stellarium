// 食凌现象扩展页（阶段 B/C）：卫星凌日/凌月走廊与本地掩星预报。
// 列表采用与天象日历相似的事件卡；点卡片进入详情页（内嵌地图预览 + 过境/预报详情 + 本地重算 + 跳转）。
// 搜寻参数统一收进弹窗式筛选器（参考桌面端「搜寻选项」布局：卫星/目标天体 chips、可见半径/天数/
// 轨道数据/数据版本行与高度角滑条）。全屏地图复用 CalendarEclipsePetalModal 的通用覆盖物模式。
import { LengthMetrics, Theme } from '@kit.ArkUI'
import {
  SatelliteTransitItem,
  OccultationForecastItem,
  OccultationGenericProbe
} from '../../pages/StellariumTypes'
import { SatelliteTransitStore } from '../../state/SatelliteTransitStore'
import { SatelliteTransitSavedStore } from '../../state/SatelliteTransitSavedStore'
import { SatelliteTransitSavedEntry } from '../../common/types/SatelliteTransitSavedTypes'
import { OccultationPredictStore } from '../../state/OccultationPredictStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../common/ui/UiTokens'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { ModalScrim } from '../../common/ui/ModalDialog'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../common/ui/UiTypography'
import { CalendarEclipsePetalModal } from '../calendar/CalendarEclipsePetalModal'
import { MapDialogLayout, defaultMapDialogLayout } from '../../common/derive/mapChrome'
import { OccultationMapPreview } from './OccultationMapPreview'
import { OccultationTransitDiagram } from './OccultationTransitDiagram'
import { OccultationContactStrip } from '../../common/ui/OccultationContactStrip'
import {
  OccultationContact,
  occultationContactsForOccultationKind,
  occultationContactsForSatellite
} from '../../common/derive/occultationContacts'
import { calendarText } from '../../state/AstronomyCalendarText'
import {
  OccultationEvent,
  OccultationEventSource,
  occultationEventFromForecast,
  occultationEventFromSatelliteTransit,
  occultationVisibilityHint
} from '../../common/derive/occultationEvents'
import { OccultationViewRequest, occultationViewFromMapSelection } from '../../common/derive/occultationView'
import {
  OccultationMapLayerFlags,
  OccultationMapOverlay,
  occultationConfidenceLabel,
  occultationKindLabel
} from '../../common/derive/occultationMap'
import { mapSceneController } from '../../capability/MapSceneController'
import {
  forecastDetailLines,
  forecastLocalLines,
  occultationFormatDateTime,
  occultationFormatDuration,
  satelliteLocalLines,
  satelliteTransitDetailLines
} from '../../common/derive/occultationFormat'
import {
  OccultationOcculter,
  OccultationTargetOption,
  OccultationTargetType,
  occultationOcculterLabel,
  occultationOcculters,
  occultationQuery,
  occultationTargetOptions,
  occultationTargetTypeLabel
} from '../../common/derive/occultationTaxonomy'

interface OccultationChoiceItem {
  key: string
  zh: string
  en: string
}

const OCCULTATION_SATELLITE_CHOICES: Array<OccultationChoiceItem> = [
  { key: '48274', zh: '中国空间站', en: 'Tiangong (CSS)' },
  { key: '25544', zh: '国际空间站', en: 'ISS' },
  { key: '20580', zh: '哈勃望远镜', en: 'Hubble' },
  { key: '53807', zh: 'BlueWalker 3', en: 'BlueWalker 3' },
  { key: 'custom', zh: '自定义 (TLE)', en: 'Custom (TLE)' }
]

// 可见半径挡位：1~10 公里每 1 公里；10~130 公里每 20 公里（10 已含在前段）；
// 另加 200/300/500 公里；默认 50 公里。
const OCCULTATION_VISIBLE_RADIUS_OPTIONS: Array<number> = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
  30, 50, 70, 90, 110, 130,
  200, 300, 500
]

const OCCULTATION_TARGET_CHOICES: Array<OccultationChoiceItem> = [
  { key: 'sun', zh: '太阳', en: 'Sun' },
  { key: 'moon', zh: '月亮', en: 'Moon' },
  { key: 'jupiter', zh: '木星', en: 'Jupiter' },
  { key: 'saturn', zh: '土星', en: 'Saturn' },
  { key: 'venus', zh: '金星', en: 'Venus' },
  { key: 'mars', zh: '火星', en: 'Mars' },
  { key: 'mercury', zh: '水星', en: 'Mercury' }
]

const OCCULTATION_SATELLITE_MAP_FILTERS: Array<string> = ['all', 'solar', 'lunar', 'planet', 'selected']
const OCCULTATION_FORECAST_MAP_FILTERS: Array<string> = ['all', 'lunar', 'planet', 'asteroid', 'selected']

export interface OccultationEventsHost {
  setOccultationLocalVisibleOnly: (enabled: boolean) => void
  loadSatelliteTransits: () => void
  loadOccultationForecasts: () => void
  pickOccultationForecast: () => void
  removeImportedForecastData: () => void
  openExternalMap: (name: string, latitude: number, longitude: number) => void
  executeOccultationView: (request: OccultationViewRequest) => void
  computeSatelliteLocal: () => void
  computeForecastLocal: () => void
  selectOccultationEvent: (id: string) => void
  cycleOccultationEvent: (direction: number) => void
  setOccultationMapFilter: (filter: string) => void
  toggleOccultationMapLayer: (layer: string) => void
  setOccultationMapOpen: (open: boolean) => void
  jumpToSatelliteTransit: (item: SatelliteTransitItem, localOnly: boolean) => void
  jumpToForecastEvent: (item: OccultationForecastItem, localOnly: boolean, phase?: string) => void
  probeOccultationLocalAt: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  describePlace: (lat: number, lon: number) => string
  applySatelliteSearchOptions: (satellites: Array<string>, targets: Array<string>, customIds: string,
    radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean) => void
  satelliteTransitSavedAction: (action: string, entryId: string, enabled: boolean) => void
  setOccultationForecastKindFilter: (filter: string) => void
  startLocalPredict: () => void
  cancelLocalPredict: () => void
  setPredictKind: (kind: string) => void
  setPredictTargetType: (targetType: string) => void
  applyPredictOptions: (days: number, magLimit: number, minAltitudeDeg: number, maxSunAltitudeDeg: number,
    maxDistanceKm: number, minDurationSec: number, minDiameterKm: number, minDropMag: number,
    objectQuery: string) => void
  openOccultationDetail: (eventId: string) => void
  closeOccultationDetail: () => void
  openOccultationOptions: () => void
  closeOccultationOptions: () => void
  openExternalUrl: (url: string) => void
}

function noopOccultationEventsHost(): OccultationEventsHost {
  return {
    setOccultationLocalVisibleOnly: () => {},
    loadSatelliteTransits: () => {},
    loadOccultationForecasts: () => {},
    pickOccultationForecast: () => {},
    removeImportedForecastData: () => {},
    openExternalMap: () => {},
    executeOccultationView: () => {},
    computeSatelliteLocal: () => {},
    computeForecastLocal: () => {},
    selectOccultationEvent: () => {},
    cycleOccultationEvent: () => {},
    setOccultationMapFilter: () => {},
    toggleOccultationMapLayer: () => {},
    setOccultationMapOpen: () => {},
    jumpToSatelliteTransit: () => {},
    jumpToForecastEvent: () => {},
    probeOccultationLocalAt: () => Promise.resolve(undefined),
    describePlace: () => '',
    applySatelliteSearchOptions: () => {},
    satelliteTransitSavedAction: () => {},
    setOccultationForecastKindFilter: () => {},
    startLocalPredict: () => {},
    cancelLocalPredict: () => {},
    setPredictKind: () => {},
    setPredictTargetType: () => {},
    applyPredictOptions: () => {},
    openOccultationDetail: () => {},
    closeOccultationDetail: () => {},
    openOccultationOptions: () => {},
    closeOccultationOptions: () => {},
    openExternalUrl: () => {}
  }
}

@Component
export struct OccultationEventsPanel {
  @ObjectLink satelliteStore: SatelliteTransitStore
  @ObjectLink satelliteTransitSavedStore: SatelliteTransitSavedStore
  @ObjectLink occultationStore: OccultationPredictStore
  @Prop language: string = 'zh'
  @Prop mode: string = 'satellite'
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  @Prop @Watch('onDetailOpenChanged') detailOpen: boolean = false
  @Prop @Watch('onOptionsOpenChanged') optionsOpen: boolean = false
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @StorageProp('stellariumMapSceneRevision') private mapSceneRevision: number = 0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private draftSats: Array<string> = []
  @State private draftTargets: Array<string> = []
  @State private draftCustomIds: string = ''
  @State private draftRadiusKm: number = 50
  @State private draftDays: number = 15
  @State private draftMinAltDeg: number = 0
  @State private draftLocalVisibleOnly: boolean = false
  @State private draftKindFilter: string = 'all'
  @State private draftPredictTargetType: string = 'star'
  @State private draftPredictDays: number = 30
  @State private draftPredictMagLimit: number = 10
  @State private draftPredictMinAltDeg: number = 10
  @State private draftPredictMaxSunAltDeg: number = -6
  @State private draftPredictMaxDistanceKm: number = 300
  @State private draftPredictMinDurationSec: number = 0
  @State private draftPredictMinDiameterKm: number = 0
  @State private draftPredictMinDropMag: number = 0
  @State private draftPredictObjectQuery: string = ''
  @State private expandedOptionRow: string = ''
  private satFilteredCacheBase: Array<SatelliteTransitItem> | undefined = undefined
  private satFilteredCacheLocalOnly: boolean = false
  private satFilteredCache: Array<SatelliteTransitItem> = []
  private forecastFilteredCacheBase: Array<OccultationForecastItem> | undefined = undefined
  private forecastFilteredCacheKind: string = ''
  private forecastFilteredCacheLocalOnly: boolean = false
  private forecastFilteredCache: Array<OccultationForecastItem> = []
  private satEventsCacheSource: Array<SatelliteTransitItem> | undefined = undefined
  private satEventsCacheLang: string = ''
  private satEventsCache: Array<OccultationEvent> = []
  private forecastEventsCacheSource: Array<OccultationForecastItem> | undefined = undefined
  private forecastEventsCacheLang: string = ''
  private forecastEventsCacheMeta: string = ''
  private forecastEventsCache: Array<OccultationEvent> = []
  private mapFlagsCacheKey: string = ''
  private mapFlagsCache: OccultationMapLayerFlags = {
    centerlines: true, bounds: true, uncertainty: true, dayNight: true
  }
  host: OccultationEventsHost = noopOccultationEventsHost()

  aboutToAppear(): void {
    if (this.optionsOpen) this.resetDraftFromStore()
  }

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private fs(base: number): number {
    return uiFontSize(base, this.readableUi, this.uiFontScale)
  }

  private ch(base: number): number {
    return uiControlHeight(base, this.readableUi, this.controlScale)
  }

  private pv(base: number): number {
    return uiChipPaddingV(base, this.controlScale)
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private isSatelliteMode(): boolean {
    return this.mode !== 'forecast'
  }

  private onDetailOpenChanged(): void {
    if (!this.detailOpen) this.host.setOccultationMapOpen(false)
  }

  private onOptionsOpenChanged(): void {
    if (this.optionsOpen) this.resetDraftFromStore()
    else this.expandedOptionRow = ''
  }

  private resetDraftFromStore(): void {
    this.draftSats = this.satelliteStore.selectedSats.slice()
    this.draftTargets = this.satelliteStore.targets.slice()
    this.draftCustomIds = this.satelliteStore.customIds
    this.draftRadiusKm = this.satelliteStore.radiusKm
    this.draftDays = this.satelliteStore.days
    this.draftMinAltDeg = this.satelliteStore.minAltitudeDeg
    this.draftLocalVisibleOnly = this.isSatelliteMode()
      ? this.satelliteStore.localVisibleOnly : this.occultationStore.localVisibleOnly
    this.draftKindFilter = this.occultationStore.kindFilter.length > 0
      ? this.occultationStore.kindFilter : 'all'
    this.draftPredictTargetType = this.occultationStore.predictTargetType
    this.draftPredictDays = this.occultationStore.predictDays
    this.draftPredictMagLimit = this.occultationStore.predictMagLimit
    this.draftPredictMinAltDeg = this.occultationStore.predictMinAltitudeDeg
    this.draftPredictMaxSunAltDeg = this.occultationStore.predictMaxSunAltitudeDeg
    this.draftPredictMaxDistanceKm = this.occultationStore.predictMaxDistanceKm
    this.draftPredictMinDurationSec = this.occultationStore.predictMinDurationSec
    this.draftPredictMinDiameterKm = this.occultationStore.predictMinDiameterKm
    this.draftPredictMinDropMag = this.occultationStore.predictMinDropMag
    this.draftPredictObjectQuery = this.occultationStore.predictObjectQuery
    this.expandedOptionRow = ''
  }

  private toggleChoice(list: Array<string>, key: string): Array<string> {
    const out: Array<string> = []
    let found = false
    for (let i = 0; i < list.length; i++) {
      if (list[i] === key) {
        found = true
      } else {
        out.push(list[i])
      }
    }
    if (!found) out.push(key)
    return out
  }

  private parsedCustomIds(raw: string): Array<string> {
    const ids: Array<string> = []
    let current = ''
    for (let i = 0; i < raw.length; i++) {
      const code = raw.charCodeAt(i)
      if (code >= 48 && code <= 57) {
        current += raw.charAt(i)
      } else if (current.length > 0) {
        if (!ids.includes(current)) ids.push(current)
        current = ''
      }
    }
    if (current.length > 0 && !ids.includes(current)) ids.push(current)
    return ids
  }

  private customIdsValid(): boolean {
    if (!this.draftSats.includes('custom')) return true
    return this.parsedCustomIds(this.draftCustomIds).length > 0
  }

  private confirmEnabled(): boolean {
    return this.draftSats.length > 0 && this.draftTargets.length > 0 && this.customIdsValid()
  }

  private confirmSatelliteOptions(): void {
    if (!this.confirmEnabled()) return
    this.host.applySatelliteSearchOptions(this.draftSats.slice(), this.draftTargets.slice(),
      this.draftCustomIds, this.draftRadiusKm, this.draftDays, this.draftMinAltDeg, this.draftLocalVisibleOnly)
  }

  private confirmForecastOptions(): void {
    if (this.occultationStore.kindFilter !== this.draftKindFilter) {
      this.host.setOccultationForecastKindFilter(this.draftKindFilter)
    }
    if (this.occultationStore.localVisibleOnly !== this.draftLocalVisibleOnly) {
      this.host.setOccultationLocalVisibleOnly(this.draftLocalVisibleOnly)
    }
    if (this.occultationStore.predictTargetType !== this.draftPredictTargetType) {
      this.host.setPredictTargetType(this.draftPredictTargetType)
    }
    this.host.applyPredictOptions(this.draftPredictDays, this.draftPredictMagLimit,
      this.draftPredictMinAltDeg, this.draftPredictMaxSunAltDeg, this.draftPredictMaxDistanceKm,
      this.draftPredictMinDurationSec, this.draftPredictMinDiameterKm, this.draftPredictMinDropMag,
      this.draftPredictObjectQuery)
  }

  private predictKindLabel(kind: string): string {
    if (kind === 'lunar-planet-occultation' || kind === 'lunar-planet') return this.t('月掩行星', 'Lunar planet')
    if (kind === 'asteroid-occultation' || kind === 'asteroid') return this.t('小行星掩星', 'Asteroid')
    if (kind === 'planet-satellite-occultation' || kind === 'planet-satellite') {
      return this.t('行星掩卫星', 'Planet-satellite')
    }
    if (kind === 'planet-star-occultation' || kind === 'planet-star') return this.t('行星掩恒星', 'Planet-star')
    if (kind === 'lunar-occultation' || kind === 'lunar') return this.t('月掩星', 'Lunar')
    return this.t('掩星', 'Occultation')
  }

  private predictQueryTitle(): string {
    const store = this.occultationStore
    return occultationOcculterLabel(store.predictOcculter, this.language) + ' · ' +
      occultationTargetTypeLabel(store.predictTargetType, this.language)
  }

  private draftTargetTypeValue(): OccultationTargetType {
    const options = occultationTargetOptions(this.occultationStore.predictOcculter)
    for (let i = 0; i < options.length; i++) {
      if (options[i].targetType === this.draftPredictTargetType) return options[i].targetType
    }
    return options.length > 0 ? options[0].targetType : 'star'
  }

  private draftTargetOptionLabel(option: OccultationTargetOption): string {
    return this.t(option.labelZh, option.labelEn)
  }

  private isLunarKind(kind: string | undefined): boolean {
    return kind === 'lunar-occultation' || kind === 'lunar-planet-occultation'
  }

  private predictSunAltLabel(value: number): string {
    if (value >= 0) return this.t('不限', 'Any')
    return '≤ ' + value.toString() + '°'
  }

  private predictOptionsSummary(): string {
    const store = this.occultationStore
    const title = this.predictQueryTitle()
    const kind = store.predictKind
    const days = store.predictDays.toString() + this.t(' 天', ' d')
    const mag = this.t('星等 ≤ ', 'mag ≤ ') + store.predictMagLimit.toFixed(1)
    const alt = this.t('高度 ≥ ', 'alt ≥ ') + store.predictMinAltitudeDeg.toString() + '°'
    const sun = this.t('太阳 ', 'Sun ') + this.predictSunAltLabel(store.predictMaxSunAltitudeDeg)
    if (kind === 'asteroid-occultation') {
      const dist = this.t('距带 ≤ ', 'band dist ≤ ') + store.predictMaxDistanceKm.toString() + ' km'
      const dur = this.t('时长 ≥ ', 'dur ≥ ') + store.predictMinDurationSec.toString() + ' s'
      const dia = this.t('直径 ≥ ', 'D ≥ ') + store.predictMinDiameterKm.toString() + ' km'
      const drop = this.t('Δm ≥ ', 'Δm ≥ ') + store.predictMinDropMag.toFixed(1)
      const query = store.predictObjectQuery.length > 0 ? ' · ' + this.t('编号/名称 ', 'query ') + store.predictObjectQuery : ''
      return title + ' · ' + days + ' · ' + mag + ' · ' + alt + ' · ' + sun +
        ' · ' + dist + ' · ' + dur + ' · ' + dia + ' · ' + drop + query
    }
    if (kind === 'planet-satellite-occultation') {
      const query = store.predictObjectQuery.length > 0
        ? ' · ' + this.t('行星/卫星 ', 'planet/moon ') + store.predictObjectQuery : ''
      return title + ' · ' + days + ' · ' + alt + ' · ' + sun + query
    }
    if (kind === 'planet-star-occultation') {
      const query = store.predictObjectQuery.length > 0
        ? ' · ' + this.t('行星/恒星 ', 'planet/star ') + store.predictObjectQuery : ''
      return title + ' · ' + days + ' · ' + mag + ' · ' + alt + ' · ' + sun + query
    }
    if (kind === 'lunar-planet-occultation') {
      return title + ' · ' + days + ' · ' + mag + ' · ' + alt + ' · ' + sun
    }
    return title + ' · ' + days + ' · ' + mag + ' · ' + alt + ' · ' + sun
  }

  private predictDataVersionLine(): string {
    const store = this.occultationStore
    if (store.predictKind === 'planet-satellite-occultation') {
      return this.t('主要行星卫星历表（L1/TASS17/GUST86/Kepler） · 几何圆盘模型 · 本机离线',
        'Major planet-satellite ephemerides (L1/TASS17/GUST86/Kepler) · geometric disk · offline')
    }
    if (store.predictKind === 'lunar-planet-occultation') {
      return this.t('行星历表 VSOP87 · 月球 ELP2000-82B · 平均月缘 · 本机离线',
        'VSOP87 planets · ELP2000-82B Moon · mean limb · offline')
    }
    if (store.predictKind === 'planet-star-occultation') {
      if (!store.planetStarIndexAvailable) {
        return store.planetStarIndexError.length > 0
          ? this.t('恒星索引不可用：', 'Star index unavailable: ') + store.planetStarIndexError
          : this.t('恒星索引状态待读取', 'Star index status pending')
      }
      return this.t('恒星索引 ', 'Stars ') + store.planetStarIndexCount.toString() +
        ' · ' + this.t('截至 ', 'to mag ') + store.planetStarIndexMagLimit.toFixed(1) +
        ' · ' + (store.planetStarIndexVersion.length > 0 ? store.planetStarIndexVersion : 'hip-gaia3-bundled') +
        ' · VSOP87 ' + this.t('行星历表', 'planets') + ' · ' + this.t('几何圆盘', 'geometric disk')
    }
    if (store.predictKind === 'asteroid-occultation') {
      if (!store.asteroidPackAvailable) {
        return store.asteroidPackError.length > 0
          ? this.t('小行星数据包不可用：', 'Asteroid pack unavailable: ') + store.asteroidPackError
          : this.t('小行星数据包状态待读取', 'Asteroid pack status pending')
      }
      return this.t('小行星数据包 ', 'Asteroid pack ') + store.asteroidPackCount.toString() +
        this.t(' 颗（已知直径 ', ' (known D ') + store.asteroidPackKnownDiameterCount.toString() +
        this.t('，估计 ', ', est. ') + store.asteroidPackEstimatedDiameterCount.toString() + '）' +
        ' · ' + this.t('星表 ', 'stars ') + store.dataIndexCount.toString() +
        ' · ' + this.t('等效圆/无 σ/Rank', 'equivalent circle; no sigma/Rank')
    }
    if (!store.dataIndexAvailable) {
      return store.dataIndexError.length > 0
        ? this.t('星表索引不可用：', 'Star index unavailable: ') + store.dataIndexError
        : this.t('星表索引状态待读取', 'Star index status pending')
    }
    return this.t('星表 ', 'Stars ') + store.dataIndexCount.toString() +
      ' · ' + this.t('截至 ', 'to mag ') + store.dataIndexMagLimit.toFixed(1) +
      ' · ' + (store.dataIndexVersion.length > 0 ? store.dataIndexVersion : 'hip-gaia3-bundled') +
      ' · ' + this.t('平均月缘', 'mean limb')
  }

  private asteroidPredictAvailable(): boolean {
    return true
  }

  private draftPredictKindForSheet(): string {
    return occultationQuery(this.occultationStore.predictOcculter, this.draftTargetTypeValue()).predictorKind
  }

  private predictUnitLabel(): string {
    return this.occultationStore.predictUnit === 'objects'
      ? this.t('目标', 'objects') : this.t('天', 'd')
  }

  private openOptions(): void {
    this.resetDraftFromStore()
    this.host.openOccultationOptions()
  }

  private visibleSatellites(): Array<SatelliteTransitItem> {
    const base = this.satelliteStore.data
    const only = this.satelliteStore.localVisibleOnly
    if (base === this.satFilteredCacheBase && only === this.satFilteredCacheLocalOnly) {
      return this.satFilteredCache
    }
    let list: Array<SatelliteTransitItem> = base
    if (only) {
      list = []
      for (let i = 0; i < base.length; i++) {
        if (base[i].localVisible === true) list.push(base[i])
      }
    }
    this.satFilteredCacheBase = base
    this.satFilteredCacheLocalOnly = only
    this.satFilteredCache = list
    return list
  }

  private visibleForecasts(): Array<OccultationForecastItem> {
    const base = this.occultationStore.useLocalResults
      ? this.occultationStore.localData : this.occultationStore.forecastData
    const filter = this.occultationStore.kindFilter
    const only = this.occultationStore.localVisibleOnly
    if (base === this.forecastFilteredCacheBase && filter === this.forecastFilteredCacheKind &&
      only === this.forecastFilteredCacheLocalOnly) {
      return this.forecastFilteredCache
    }
    let list: Array<OccultationForecastItem> = base
    if ((filter.length > 0 && filter !== 'all') || only) {
      list = []
      for (let i = 0; i < base.length; i++) {
        const item = base[i]
        if (filter.length > 0 && filter !== 'all' && item.kind !== filter) continue
        if (only && item.localVisible !== true) continue
        list.push(item)
      }
    }
    this.forecastFilteredCacheBase = base
    this.forecastFilteredCacheKind = filter
    this.forecastFilteredCacheLocalOnly = only
    this.forecastFilteredCache = list
    return list
  }

  private selectedSatellite(): SatelliteTransitItem | undefined {
    const list = this.visibleSatellites()
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.satelliteStore.selectedId) return list[i]
    }
    return list.length > 0 ? list[0] : undefined
  }

  private selectedForecast(): OccultationForecastItem | undefined {
    const list = this.visibleForecasts()
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.occultationStore.selectedId) return list[i]
    }
    return list.length > 0 ? list[0] : undefined
  }

  private forecastSource(): OccultationEventSource {
    return {
      provider: this.occultationStore.provider || (this.occultationStore.useLocalResults
        ? 'local-ephemeris' : 'local-import'),
      product: this.occultationStore.product || 'Occultation forecast',
      version: this.occultationStore.revision || 'ohos',
      license: this.occultationStore.license || 'source license not specified',
      attribution: this.occultationStore.attribution || 'Imported local forecast'
    }
  }

  private satelliteEvents(): Array<OccultationEvent> {
    const source = this.visibleSatellites()
    if (source === this.satEventsCacheSource && this.language === this.satEventsCacheLang) {
      return this.satEventsCache
    }
    const events: Array<OccultationEvent> = []
    for (let i = 0; i < source.length; i++) {
      events.push(occultationEventFromSatelliteTransit(source[i], this.language))
    }
    this.satEventsCacheSource = source
    this.satEventsCacheLang = this.language
    this.satEventsCache = events
    return events
  }

  private forecastEvents(): Array<OccultationEvent> {
    const source = this.visibleForecasts()
    const metaKey = this.occultationStore.provider + '|' + this.occultationStore.product + '|' +
      this.occultationStore.revision + '|' + this.occultationStore.license + '|' +
      this.occultationStore.attribution + '|' + (this.occultationStore.useLocalResults ? '1' : '0')
    if (source === this.forecastEventsCacheSource && this.language === this.forecastEventsCacheLang &&
      metaKey === this.forecastEventsCacheMeta) {
      return this.forecastEventsCache
    }
    const events: Array<OccultationEvent> = []
    const meta = this.forecastSource()
    for (let i = 0; i < source.length; i++) {
      events.push(occultationEventFromForecast(source[i], this.language, meta))
    }
    this.forecastEventsCacheSource = source
    this.forecastEventsCacheLang = this.language
    this.forecastEventsCacheMeta = metaKey
    this.forecastEventsCache = events
    return events
  }

  private satelliteStatusLabel(item: SatelliteTransitItem): string {
    return item.localVisible === true
      ? this.t('当前位置可见', 'Visible here')
      : this.t('近旁经过', 'Close pass')
  }

  private satelliteStatusColor(item: SatelliteTransitItem): string {
    return item.localVisible === true ? '#A9E9BC' : '#FFD59A'
  }

  private satelliteStatusBg(item: SatelliteTransitItem): string {
    return item.localVisible === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
  }

  private satelliteDetailKeys(): Array<string> {
    const id = this.satelliteStore.selectedId
    return [id.length > 0 ? id : 'satellite-detail']
  }

  private forecastDetailKeys(): Array<string> {
    const id = this.occultationStore.selectedId
    return [id.length > 0 ? id : 'forecast-detail']
  }

  private forecastSkyTrackPa(item: OccultationForecastItem): number {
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

  private diagramSeed(id: string): number {
    let hash = 17
    for (let i = 0; i < id.length; i++) {
      hash = (hash * 31 + id.charCodeAt(i)) % 9973
    }
    return hash
  }

  private satelliteDiagramCaption(item: SatelliteTransitItem): string {
    const id = item.satelliteId ?? ''
    if (id === '48274') return this.t('中国空间站', 'Tiangong')
    if (id === '25544') return this.t('国际空间站', 'ISS')
    if (id === '20580') return this.t('哈勃望远镜', 'Hubble')
    if (id === '53807') return 'BlueWalker 3'
    const name = (item.satelliteName ?? '').trim()
    return name.length > 0 ? name : (item.title ?? this.t('卫星', 'Satellite'))
  }

  private forecastDiagramCaption(item: OccultationForecastItem): string {
    const kind = item.kind ?? ''
    if (this.isLunarKind(kind)) return this.t('月球遮掩', 'Moon')
    if (kind === 'planet-star-occultation' || kind === 'planet-satellite-occultation') {
      const occulter = (item.occulter ?? '').trim()
      if (occulter.length > 0) return this.bodyDisplayName(occulter)
      return this.t('行星', 'Planet')
    }
    if (kind === 'asteroid-occultation') {
      const occulter = (item.occulter ?? '').trim()
      if (occulter.length > 0) return occulter
      return this.t('小行星', 'Asteroid')
    }
    const fallback = (item.occulter ?? '').trim()
    return fallback.length > 0 ? fallback : this.t('掩星', 'Occultation')
  }

  private bodyDisplayName(name: string): string {
    const clean = name.trim()
    if (clean.length === 0) return clean
    if (!this.language.toLowerCase().startsWith('zh')) return clean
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

  private forecastDiagramKind(item: OccultationForecastItem): string {
    return item.kind ?? 'lunar-occultation'
  }

  private forecastDiagramTargetKind(item: OccultationForecastItem): string {
    if (item.kind === 'lunar-occultation') return 'star'
    if (item.kind === 'lunar-planet-occultation') return (item.target ?? '').trim().toLowerCase()
    if (item.kind === 'planet-satellite-occultation') return (item.occulter ?? '').trim().toLowerCase()
    if (item.kind === 'planet-star-occultation') return (item.occulter ?? '').trim().toLowerCase()
    return 'star'
  }

  private forecastDiagramTargetDiameter(item: OccultationForecastItem): number {
    if (item.kind === 'planet-satellite-occultation') return item.occulterAngularDiameterArcsec ?? 0
    if (item.kind === 'lunar-planet-occultation') return item.targetAngularDiameterArcsec ?? 0
    return 0
  }

  private forecastDiagramSatelliteDiameter(item: OccultationForecastItem): number {
    if (item.kind === 'planet-satellite-occultation') return item.targetAngularDiameterArcsec ?? 0
    return 0
  }

  private forecastDiagramOcculterDiameter(item: OccultationForecastItem): number {
    if (item.kind === 'lunar-occultation' || item.kind === 'lunar-planet-occultation' ||
      item.kind === 'planet-star-occultation') {
      return item.occulterAngularDiameterArcsec ?? 0
    }
    return 0
  }

  private forecastDiagramSeparationDeg(item: OccultationForecastItem): number {
    if (item.minimumSeparationDeg !== undefined && Number.isFinite(item.minimumSeparationDeg)) {
      return item.minimumSeparationDeg
    }
    if ((item.kind === 'planet-star-occultation' || item.kind === 'planet-satellite-occultation' ||
      item.kind === 'lunar-occultation' || item.kind === 'lunar-planet-occultation' ||
      item.kind === 'asteroid-occultation') &&
      item.separationArcsec !== undefined && Number.isFinite(item.separationArcsec)) {
      return item.separationArcsec / 3600.0
    }
    return -1
  }

  private mapObserverRadiusKm(): number {
    return this.isSatelliteMode() ? this.satelliteStore.radiusKm : 0
  }

  private mapOverlay(): OccultationMapOverlay | undefined {
    if (this.mapSceneRevision < 0) return undefined
    const events = this.isSatelliteMode() ? this.satelliteEvents() : this.forecastEvents()
    const selectedId = this.isSatelliteMode()
      ? (this.selectedSatellite()?.id ?? '')
      : (this.selectedForecast()?.id ?? '')
    return mapSceneController.overlayScene(events, selectedId, this.occultationStore.mapFilter,
      this.mapLayerFlags(), this.language, this.mapObserverRadiusKm())
  }

  private detailOverlay(): OccultationMapOverlay | undefined {
    if (this.mapSceneRevision < 0) return undefined
    if (this.isSatelliteMode()) {
      const item = this.selectedSatellite()
      if (item === undefined) return undefined
      return mapSceneController.overlayScene(this.satelliteEvents(), item.id ?? '', 'selected',
        this.mapLayerFlags(), this.language, this.mapObserverRadiusKm())
    }
    const item = this.selectedForecast()
    if (item === undefined) return undefined
    return mapSceneController.overlayScene(this.forecastEvents(), item.id ?? '', 'selected',
      this.mapLayerFlags(), this.language, 0)
  }

  private detailOverlayLegend(): string {
    const overlay = this.detailOverlay()
    return overlay !== undefined ? overlay.legend : ''
  }

  private mapLayerFlags(): OccultationMapLayerFlags {
    const key = (this.occultationStore.mapLayerCenterlines ? '1' : '0') +
      (this.occultationStore.mapLayerBounds ? '1' : '0') +
      (this.occultationStore.mapLayerUncertainty ? '1' : '0') +
      (this.occultationStore.mapLayerDayNight ? '1' : '0')
    if (key !== this.mapFlagsCacheKey) {
      this.mapFlagsCacheKey = key
      this.mapFlagsCache = {
        centerlines: this.occultationStore.mapLayerCenterlines,
        bounds: this.occultationStore.mapLayerBounds,
        uncertainty: this.occultationStore.mapLayerUncertainty,
        dayNight: this.occultationStore.mapLayerDayNight
      }
    }
    return this.mapFlagsCache
  }

  private mapFilters(): Array<string> {
    return this.isSatelliteMode() ? OCCULTATION_SATELLITE_MAP_FILTERS : OCCULTATION_FORECAST_MAP_FILTERS
  }

  private mapEventCount(): number {
    if (this.isSatelliteMode()) return this.visibleSatellites().length
    return this.visibleForecasts().length
  }

  private satelliteLocalTextLines(): Array<string> {
    return satelliteLocalLines(this.satelliteStore.localResult, this.language)
  }

  private forecastLocalTextLines(): Array<string> {
    return forecastLocalLines(this.occultationStore.localResult, this.language)
  }

  private selectedEventContacts(): Array<OccultationContact> {
    const event = this.selectedMapEvent()
    return event !== undefined && event.contacts !== undefined ? event.contacts : []
  }

  private selectedEventKindValue(): string {
    const event = this.selectedMapEvent()
    if (event !== undefined) return event.kind
    return this.isSatelliteMode() ? 'satellite-solar-transit' : 'lunar-occultation'
  }

  private selectedEventSubtypeValue(): string {
    const event = this.selectedMapEvent()
    return event !== undefined ? event.subtype : ''
  }

  private satelliteLocalContacts(): Array<OccultationContact> {
    const local = this.satelliteStore.localResult
    if (local === undefined || local.geometricTransit !== true) return []
    return occultationContactsForSatellite(local.maxJd, local.localVisible === true)
  }

  private forecastLocalContacts(): Array<OccultationContact> {
    const local = this.occultationStore.localResult
    if (local === undefined || local.limitedData === true || local.geometricTransit !== true) return []
    const event = this.selectedMapEvent()
    const kind = event !== undefined ? event.kind : 'lunar-occultation'
    const maxJd = local.maxJd !== undefined && Number.isFinite(local.maxJd) && local.maxJd > 0
      ? local.maxJd : (event !== undefined ? event.jdUtc : 0)
    return occultationContactsForOccultationKind(kind, local.ingressJd, maxJd, local.egressJd,
      local.localVisible === true)
  }

  private forecastUnifiedContacts(): Array<OccultationContact> {
    const local = this.occultationStore.localResult
    const item = this.selectedForecast()
    const matchesSelected = local !== undefined &&
      (local.eventId === undefined || local.eventId.length === 0 ||
        item === undefined || (item.id ?? '') === local.eventId)
    if (matchesSelected) {
      const localContacts = this.forecastLocalContacts()
      if (localContacts.length > 0) return localContacts
    }
    return this.selectedEventContacts()
  }

  private satelliteTitle(item: SatelliteTransitItem): string {
    return occultationEventFromSatelliteTransit(item, this.language).title
  }

  private satelliteKindLabel(item: SatelliteTransitItem): string {
    return occultationKindLabel(item.kind ?? '', this.language)
  }

  private forecastTitle(item: OccultationForecastItem): string {
    if ((item.title ?? '').trim().length > 0) return String(item.title)
    if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
      const occulter = this.bodyDisplayName(item.occulter ?? '')
      const target = this.bodyDisplayName(item.target ?? '')
      return this.language.toLowerCase().startsWith('zh')
        ? occulter + '掩' + target : occulter + ' occults ' + target
    }
    if (item.kind === 'asteroid-occultation') {
      return this.t('小行星掩 ', 'Asteroid occ. ') + this.bodyDisplayName(item.target ?? '')
    }
    if (this.isLunarKind(item.kind)) {
      return this.t('月掩 ', 'Lunar occ. ') + this.bodyDisplayName(item.target ?? '')
    }
    const target = this.bodyDisplayName(item.target ?? '')
    return target.length > 0 ? target : this.t('掩星事件', 'Occultation event')
  }

  private forecastKindLabel(item: OccultationForecastItem): string {
    return occultationKindLabel(item.kind ?? 'lunar-occultation', this.language)
  }

  private satelliteCoverStart(item: SatelliteTransitItem): string {
    if (item.kind === 'satellite-lunar-transit') return '#1C3A5C'
    if (item.kind === 'satellite-planet-transit') return '#4A3B17'
    return '#5A2E14'
  }

  private satelliteCoverEnd(item: SatelliteTransitItem): string {
    if (item.kind === 'satellite-lunar-transit') return '#0A1320'
    if (item.kind === 'satellite-planet-transit') return '#171208'
    return '#1C120B'
  }

  private forecastCoverStart(item: OccultationForecastItem): string {
    if (item.kind === 'asteroid-occultation') return '#3D2B5E'
    if (item.kind === 'planet-star-occultation') return '#263A56'
    return '#1C3A5C'
  }

  private forecastCoverEnd(item: OccultationForecastItem): string {
    if (item.kind === 'asteroid-occultation') return '#151022'
    if (item.kind === 'planet-star-occultation') return '#0C1626'
    return '#0A1320'
  }

  private confidenceColor(confidence: string | undefined): string {
    const clean = (confidence ?? '').toLowerCase()
    if (clean === 'high') return '#5BE49B'
    if (clean === 'medium') return '#FFD166'
    if (clean === 'low') return '#FFB454'
    return '#FF6B6B'
  }

  private radiusLabel(km: number): string {
    return km.toFixed(0) + (this.t(' 公里', ' km'))
  }

  private daysLabel(days: number): string {
    return days.toFixed(0) + (this.t(' 天', ' d'))
  }

  private minAltLabel(deg: number): string {
    if (!Number.isFinite(deg) || deg <= 0) return this.t('不限', 'No limit')
    return '≥ ' + deg.toFixed(0) + '°'
  }

  private kindFilterLabel(filter: string): string {
    if (filter === 'lunar-occultation') return this.t('月掩恒星', 'Lunar star')
    if (filter === 'lunar-planet-occultation') return this.t('月掩行星', 'Lunar planet')
    if (filter === 'planet-star-occultation') return this.t('行星掩恒星', 'Planet-star')
    if (filter === 'planet-satellite-occultation') return this.t('行星掩卫星', 'Planet-satellite')
    if (filter === 'asteroid-occultation') return this.t('小行星掩星', 'Asteroid')
    return this.t('全部', 'All')
  }

  private satelliteChoiceLabel(key: string): string {
    for (let i = 0; i < OCCULTATION_SATELLITE_CHOICES.length; i++) {
      if (OCCULTATION_SATELLITE_CHOICES[i].key === key) {
        return this.t(OCCULTATION_SATELLITE_CHOICES[i].zh, OCCULTATION_SATELLITE_CHOICES[i].en)
      }
    }
    return key
  }

  private targetChoiceLabel(key: string): string {
    for (let i = 0; i < OCCULTATION_TARGET_CHOICES.length; i++) {
      if (OCCULTATION_TARGET_CHOICES[i].key === key) {
        return this.t(OCCULTATION_TARGET_CHOICES[i].zh, OCCULTATION_TARGET_CHOICES[i].en)
      }
    }
    return key
  }

  private satelliteOptionsSummary(): string {
    const parts: Array<string> = []
    for (let i = 0; i < this.satelliteStore.selectedSats.length; i++) {
      parts.push(this.satelliteChoiceLabel(this.satelliteStore.selectedSats[i]))
    }
    const targets: Array<string> = []
    for (let i = 0; i < this.satelliteStore.targets.length; i++) {
      targets.push(this.targetChoiceLabel(this.satelliteStore.targets[i]))
    }
    const line = parts.join(' / ') + ' · ' + targets.join(' / ') + ' · ' +
      this.daysLabel(this.satelliteStore.days) + ' · ' +
      this.t('可见半径 ', 'Radius ') + this.radiusLabel(this.satelliteStore.radiusKm) + ' · ' +
      this.t('高度角 ', 'Alt ') + this.minAltLabel(this.satelliteStore.minAltitudeDeg)
    return line
  }

  private forecastOptionsSummary(): string {
    return this.predictOptionsSummary() +
      ' · ' + (this.occultationStore.localVisibleOnly ? this.t('仅本地可见', 'local only') : this.t('含近旁', 'incl. near-graze')) +
      ' · ' + this.visibleForecasts().length.toString() +
      this.t(' 条', ' events')
  }

  private forecastLocalStatusLabel(item: OccultationForecastItem): string {
    if (item.kind === 'asteroid-occultation') {
      if (item.inBand === true) {
        return item.localVisible === true ? this.t('带内可见', 'In band') : this.t('带内低空', 'In band, low')
      }
      const distance = item.distanceToCenterKm ?? 0
      return this.t('带外 · 距中心线 ', 'Off band · ') + distance.toFixed(0) + ' km'
    }
    if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
      return item.localVisible === true ? this.t('本地可见', 'Local visible') : this.t('本地不可见', 'Below horizon')
    }
    if (item.kind === 'lunar-planet-occultation') {
      if (item.localVisible === false) return this.t('全球可见', 'Globally visible')
      return item.nearGraze === true ? this.t('近掠候选', 'Near-graze') : this.t('月掩行星', 'Planet')
    }
    if (item.localVisible === false) return this.t('全球可见', 'Globally visible')
    return item.nearGraze === true ? this.t('近掠候选', 'Near-graze') : this.t('本地可见', 'Local visible')
  }

  private forecastLocalStatusColor(item: OccultationForecastItem): string {
    if (item.kind === 'asteroid-occultation') return item.inBand === true ? '#A9E9BC' : '#FFD59A'
    if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
      return item.localVisible === true ? '#A9E9BC' : '#FFD59A'
    }
    if (item.localVisible === false) return '#9ADBFF'
    return item.nearGraze === true ? '#FFD59A' : '#A9E9BC'
  }

  private forecastLocalStatusBg(item: OccultationForecastItem): string {
    if (item.kind === 'asteroid-occultation') {
      return item.inBand === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
    }
    if (item.kind === 'planet-satellite-occultation' || item.kind === 'planet-star-occultation') {
      return item.localVisible === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
    }
    if (item.localVisible === false) return 'rgba(120,180,255,0.18)'
    return item.nearGraze === true ? 'rgba(255,193,103,0.18)' : 'rgba(123,214,148,0.18)'
  }

  private forecastVisibilityHint(item: OccultationForecastItem): string {
    const event = occultationEventFromForecast(item, this.language, this.forecastSource())
    return occultationVisibilityHint(event, this.language)
  }

  private openIotaGuide(handbook: boolean): void {
    this.host.openExternalUrl(handbook
      ? 'https://occultations.org/publications/rasc/2026/lunar26.pdf'
      : 'https://occultations.org/')
  }

  @Builder
  iotaGuideCard() {
    Column({ space: 6 }) {
      Text(this.t('IOTA 观测指引', 'IOTA Observation Guide'))
        .fontSize(this.fs(12.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
      Text(this.t('• 使用带 GPS 时间同步的视频/CCD 记录掩始 D 与掩终 R，并尽量精确到 0.1 秒。\n• 按预报站点与站点海拔观测；接触时刻按 WGS84 站心几何和平均月缘计算，近掠事件需月缘地形确认。\n• 观测后将带时间标记的记录与站点信息报送给 IOTA，参与掩星数据库与后续预报改进。',
        '• Record disappearance (D) and reappearance (R) with GPS-time-synchronised video/CCD, preferably to 0.1 s.\n• Observe from the forecast site and altitude; contacts use WGS84 topocentric geometry and the mean limb (near-grazing events need limb profile confirmation).\n• Report timed records and site information to IOTA to improve the occultation database.'))
        .fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.55).fontColor(this.c.sub).width('100%')
      Row({ space: 6 }) {
        Button(this.t('IOTA 官网', 'IOTA website'), { type: ButtonType.Capsule })
          .id('occultation-iota-site')
          .layoutWeight(1).height(this.ch(34)).fontSize(this.fs(11))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.openIotaGuide(false) })
        Button(this.t('月掩星手册', 'Lunar handbook'), { type: ButtonType.Capsule })
          .id('occultation-iota-handbook')
          .layoutWeight(1).height(this.ch(34)).fontSize(this.fs(11))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.openIotaGuide(true) })
      }.width('100%').alignItems(VerticalAlign.Center)
    }
      .id('occultation-iota-guide')
      .width('100%').padding(12).backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CONTROL).alignItems(HorizontalAlign.Start)
  }

  private satelliteOrbitSourceText(item: SatelliteTransitItem): string {
    const raw = (item.propagationSource ?? '').trim().toLowerCase()
    const propagationSource = raw.length > 0 ? raw : (item.oemActive === true ? 'oem' : 'tle')
    if (propagationSource === 'oem' || propagationSource === 'hybrid') {
      const oemSource = (item.oemSource ?? '').trim().length > 0
        ? (item.oemSource ?? '').trim() : (item.oemOriginator ?? '').trim()
      const frame = (item.oemFrame ?? '').trim()
      const timeSystem = (item.oemTimeSystem ?? '').trim()
      const validUntil = (item.oemValidUntilUtc ?? '').trim()
      const label = propagationSource === 'hybrid'
        ? this.t('OEM 高精度 + TLE 回退', 'OEM high precision + TLE fallback')
        : this.t('OEM 高精度', 'OEM high precision')
      let text = label
      if (oemSource.length > 0) text += ' · ' + oemSource
      if (frame.length > 0 || timeSystem.length > 0) {
        text += ' · ' + (frame.length > 0 ? frame : 'EME2000') +
          (timeSystem.length > 0 ? '/' + timeSystem : '')
      }
      if (validUntil.length > 0) text += this.t(' · 有效至 ', ' · valid until ') + validUntil
      return text
    }
    return this.t('本地 TLE / SGP4', 'Local TLE / SGP4')
  }

  private satelliteOemStatusSummary(): string {
    const status = this.satelliteStore.oemStatus
    if (status.length === 0) {
      return this.t('未检测到 OEM 状态；将按时刻自动回退 TLE/SGP4',
        'No OEM status detected; automatically falls back to TLE/SGP4')
    }
    const parts: Array<string> = []
    for (let i = 0; i < status.length; i++) {
      const s = status[i]
      const sid = (s.satelliteId ?? '').trim()
      if (sid.length === 0) continue
      const label = sid === '48274' ? 'CSS' : (sid === '25544' ? 'ISS' : (s.name ?? sid))
      const until = (s.oemValidUntilUtc ?? '').trim()
      if (s.oemAvailable === true) {
        const state = s.oemActiveNow === true
          ? this.t('OEM 有效', 'OEM active')
          : this.t('OEM 超出窗口，回退 TLE', 'OEM outside window, TLE fallback')
        parts.push(label + ' ' + state + (until.length > 0 ? this.t('（至 ', ' (until ') + until + '）' : ''))
      } else {
        parts.push(label + this.t(' 未加载 OEM，回退 TLE', ' no OEM, TLE fallback'))
      }
    }
    return parts.length > 0 ? parts.join(' · ') : this.t('未检测到 OEM 状态；将按时刻自动回退 TLE/SGP4',
      'No OEM status detected; automatically falls back to TLE/SGP4')
  }

  private satelliteDetailTextLines(item: SatelliteTransitItem): Array<string> {
    const lines: Array<string> = []
    const base = satelliteTransitDetailLines(item, this.language)
    for (let i = 0; i < base.length; i++) lines.push(base[i])
    if ((item.satelliteId ?? '').length > 0) {
      lines.push(this.t('NORAD 编号 ', 'NORAD ID ') + String(item.satelliteId) +
        this.t('   轨道数据：', '   Orbit data: ') + this.satelliteOrbitSourceText(item))
    }
    const best = item.bestPoint
    if (best !== undefined) {
      const bestLat = best.latitude ?? NaN
      const bestLon = best.longitude ?? NaN
      if (Number.isFinite(bestLat) && Number.isFinite(bestLon)) {
        const place = this.host.describePlace(bestLat, bestLon)
        lines.push(this.t('最近走廊点 ', 'Nearest corridor point ') +
          bestLat.toFixed(2) + '°, ' + bestLon.toFixed(2) + '°' + (place.length > 0 ? ' · ' + place : ''))
      }
    }
    if (item.localVisible !== undefined) {
      lines.push(item.localVisible === true
        ? this.t('当前观测点位于可见带内，可直接本地观看。',
          'Current site lies inside the visible band; local viewing is possible.')
        : this.t('当前观测点未穿目标视面；可前往最近走廊点或移动观测点。',
          'Current site does not transit the target; go to the nearest corridor point or move the observer.'))
    }
    return lines
  }

  private forecastDetailTextLines(item: OccultationForecastItem): Array<string> {
    const lines: Array<string> = []
    const base = forecastDetailLines(item, this.language)
    for (let i = 0; i < base.length; i++) lines.push(base[i])
    if (item.sourceKind === 'local') {
      if (item.ingressJd !== undefined && item.egressJd !== undefined) {
        const pointLike = item.kind === 'lunar-occultation' || item.kind === 'asteroid-occultation' ||
          item.kind === 'planet-star-occultation'
        const startLabel = pointLike ? this.t('掩始 D：', 'Disappears (D): ')
          : (item.kind === 'lunar-planet-occultation'
            ? this.t('掩始外切：', 'Exterior ingress: ') : this.t('掩始：', 'Ingress: '))
        const endLabel = pointLike ? this.t('掩终 R：', 'Reappears (R): ')
          : (item.kind === 'lunar-planet-occultation'
            ? this.t('掩终外切：', 'Exterior egress: ') : this.t('掩终：', 'Egress: '))
        lines.push(startLabel + occultationFormatDateTime(item.ingressJd) +
          ' · ' + endLabel + occultationFormatDateTime(item.egressJd))
      }
      if (item.localVisible !== undefined) {
        lines.push(item.localVisible === true
          ? this.t('当前观测点本地可见（已按站点高度与太阳高度筛选）。',
            'Locally visible from the current site (filtered by site altitude and sun altitude).')
          : this.t('当前观测点不满足本地可见条件。', 'Not locally visible from the current site.'))
      }
      if (item.targetAltitudeDeg !== undefined) {
        lines.push(this.t('目标高度：', 'Target altitude: ') + item.targetAltitudeDeg.toFixed(1) + '°' +
          (item.sunAltitudeDeg !== undefined ? ' · ' + this.t('太阳高度：', 'Sun altitude: ') + item.sunAltitudeDeg.toFixed(1) + '°' : '') +
          (item.moonAltitudeDeg !== undefined ? ' · ' + this.t('月亮高度：', 'Moon altitude: ') + item.moonAltitudeDeg.toFixed(1) + '°' : ''))
      }
      if (item.moonIllumination !== undefined) {
        lines.push(this.t('月面照亮：', 'Moon illumination: ') + (item.moonIllumination * 100).toFixed(1) + '%' +
          (item.separationArcsec !== undefined ? ' · ' + this.t('最小角距：', 'Min separation: ') + item.separationArcsec.toFixed(1) + '″' : '') +
          (item.contactPaDeg !== undefined ? ' · ' + this.t('接触 PA：', 'Contact PA: ') + item.contactPaDeg.toFixed(1) + '°' : ''))
      }
      if (item.nearGraze === true) {
        if (this.isLunarKind(item.kind)) {
          lines.push(this.t('近掠候选：平均月缘下需月球边缘地形确认。', 'Near-graze candidate: mean limb; lunar limb terrain is needed to confirm.'))
        } else if (item.kind === 'planet-star-occultation' || item.kind === 'planet-satellite-occultation') {
          lines.push(this.t('近掠候选：几何圆盘模型下仅掠行星边缘（未计行星环与大气）。',
            'Near-graze candidate: planet geometric disk only (rings/atmosphere not modelled).'))
        } else {
          lines.push(this.t('近掠候选：受几何与数据精度限制，需进一步观测确认。',
            'Near-graze candidate: further observation is needed to confirm.'))
        }
      }
      if (item.kind === 'lunar-planet-occultation') {
        lines.push(this.t('月球遮掩行星：接触时刻按月球平均月缘与行星视圆盘外切计算。',
          'Moon occults planet: contacts use the lunar mean limb and the planet disk external tangent.'))
        if (item.targetAngularDiameterArcsec !== undefined) {
          lines.push(this.t('行星视直径：', 'Planet angular diameter: ') + item.targetAngularDiameterArcsec.toFixed(1) + '″' +
            (item.separationArcsec !== undefined ? ' · ' + this.t('最小角距：', 'Min separation: ') + item.separationArcsec.toFixed(1) + '″' : ''))
        }
      }
      if (item.kind === 'planet-satellite-occultation') {
        lines.push(this.t('行星遮掩其卫星：卫星从行星背后经过；采用几何圆盘模型（未计行星环与大气）。',
          'Planet occults its satellite: the moon passes behind the planet disk; geometric disk model (rings/atmosphere not modelled).'))
        const bits: Array<string> = []
        if (item.separationArcsec !== undefined) bits.push(this.t('最小角距 ', 'Min separation ') + item.separationArcsec.toFixed(1) + '″')
        if (item.occulterAngularDiameterArcsec !== undefined) {
          bits.push(this.t('行星视直径 ', 'Planet ⌀ ') + item.occulterAngularDiameterArcsec.toFixed(1) + '″')
        }
        if (item.targetAngularDiameterArcsec !== undefined) {
          bits.push(this.t('卫星视直径 ', 'Moon ⌀ ') + item.targetAngularDiameterArcsec.toFixed(1) + '″')
        }
        if (bits.length > 0) lines.push(bits.join(' · '))
      }
      if (item.kind === 'planet-star-occultation') {
        lines.push(this.t('行星遮掩恒星：恒星从行星视圆盘背后经过；采用几何圆盘模型（未计行星环与大气）。',
          'Planet occults a star: the star passes behind the planet disk; geometric disk model (rings/atmosphere not modelled).'))
        const bits: Array<string> = []
        if (item.separationArcsec !== undefined) bits.push(this.t('最小角距 ', 'Min separation ') + item.separationArcsec.toFixed(1) + '″')
        if (item.occulterAngularDiameterArcsec !== undefined) {
          bits.push(this.t('行星视直径 ', 'Planet ⌀ ') + item.occulterAngularDiameterArcsec.toFixed(1) + '″')
        }
        if (item.targetMag !== undefined) bits.push(this.t('恒星视星等 ', 'Star mag ') + item.targetMag.toFixed(1))
        if (bits.length > 0) lines.push(bits.join(' · '))
      }
      if (item.kind === 'asteroid-occultation') {
        const occulterName = item.occulterName ?? item.occulter ?? '--'
        lines.push(this.t('掩星体：', 'Occulter: ') + occulterName +
          (item.occulterDiameterKm !== undefined ? this.t(' · 直径 ', ' · D ') + item.occulterDiameterKm.toFixed(1) + ' km' : '') +
          (item.diameterKnown === true ? this.t('（已知）', ' (known)') : this.t('（H/albedo 估计，已知直径缺失）', ' (H/albedo estimate; diameter unknown)')) +
          (item.occulterMag !== undefined ? ' · V ' + item.occulterMag.toFixed(1) : ''))
        lines.push(this.t('带宽：', 'Band width: ') + (item.bandWidthKm ?? 0).toFixed(0) + ' km' +
          (item.maxDurationSec !== undefined ? this.t(' · 中心最长时长：', ' · max central duration: ') +
            occultationFormatDuration(item.maxDurationSec) : '') +
          (item.dropMag !== undefined ? ' · Δm ' + item.dropMag.toFixed(2) : ''))
        if (item.distanceToCenterKm !== undefined) {
          lines.push(this.t('站点距中心线：', 'Site distance to centerline: ') + item.distanceToCenterKm.toFixed(0) + ' km' +
            (item.inBand === true ? this.t(' · 带内', ' · in band') : this.t(' · 带外', ' · off band')))
        }
        if (item.inBand === false) {
          lines.push(this.t('站点位于带外，本地点未见掩星；仅给出近旁带位置参考。',
            'Site is outside the band: no occultation here, shown as a close-band reference only.'))
        }
        lines.push(this.t('形状/误差：等效圆；数据包未提供可靠 σ，不显示概率或 Rank。',
          'Shape/uncertainty: equivalent circle; no reliable sigma in the pack, so no probability or Rank is shown.'))
        if (item.dataEpochAgeDays !== undefined) {
          lines.push(this.t('数据历元年龄：', 'Data epoch age: ') + item.dataEpochAgeDays.toFixed(0) + this.t(' 天', ' days'))
        }
      }
      if (item.dataEpoch !== undefined && item.dataEpoch.length > 0) {
        lines.push(this.t('数据版本：', 'Data epoch: ') + item.dataEpoch)
      }
    }
    if (this.occultationStore.provider.length > 0 || this.occultationStore.product.length > 0) {
      lines.push(this.t('来源：', 'Source: ') + this.occultationStore.provider +
        (this.occultationStore.product.length > 0 ? ' · ' + this.occultationStore.product : ''))
    }
    if (this.occultationStore.revision.length > 0) {
      lines.push(this.t('数据版本：', 'Revision: ') + this.occultationStore.revision +
        (this.occultationStore.updatedAt.length > 0 ? ' · ' + this.occultationStore.updatedAt : ''))
    }
    if (this.occultationStore.license.length > 0) {
      lines.push(this.t('许可：', 'License: ') + this.occultationStore.license)
    }
    if (this.occultationStore.attribution.length > 0) {
      lines.push(this.t('署名：', 'Attribution: ') + this.occultationStore.attribution)
    }
    return lines
  }

  private observerPlaceLabel(): string {
    const place = this.host.describePlace(this.observerLat, this.observerLon)
    return place.length > 0 ? place : (this.observerLat.toFixed(2) + '°, ' + this.observerLon.toFixed(2) + '°')
  }

  private selectedMapEvent(): OccultationEvent | undefined {
    if (this.isSatelliteMode()) {
      const item = this.selectedSatellite()
      return item !== undefined ? occultationEventFromSatelliteTransit(item, this.language) : undefined
    }
    const item = this.selectedForecast()
    return item !== undefined ? occultationEventFromForecast(item, this.language, this.forecastSource()) : undefined
  }

  private simulateAtLocation(lat: number, lon: number, label: string, targetJd: number = 0): void {
    const event = this.selectedMapEvent()
    if (event === undefined) return
    const request = occultationViewFromMapSelection(event, lat, lon, label, this.language, targetJd)
    if (request === undefined) return
    this.host.executeOccultationView(request)
  }

  private savedTimeLabel(ms: number): string {
    if (!Number.isFinite(ms) || ms <= 0) return '--'
    const d = new Date(ms)
    const pad = (n: number): string => n < 10 ? '0' + n.toString() : n.toString()
    return `${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
  }

  private savedTransitStatusText(): string {
    const zh = this.language.toLowerCase().startsWith('zh')
    if (!this.satelliteTransitSavedStore.autoSyncEnabled) {
      return zh ? '自动同步已关闭；仍可手动保存条件。' : 'Auto sync is off; manual saved conditions still work.'
    }
    if (this.satelliteStore.autoSyncRunning) {
      return zh ? '正在按当前筛选自动计算…' : 'Auto-calculating current filters...'
    }
    if (this.satelliteStore.autoSyncLastError.length > 0) {
      return (zh ? '上次自动计算失败：' : 'Last auto sync failed: ') + this.satelliteStore.autoSyncLastError
    }
    if (this.satelliteStore.autoSyncLastSuccessAt > 0) {
      return (zh ? '最近自动更新：' : 'Last auto update: ') + this.savedTimeLabel(this.satelliteStore.autoSyncLastSuccessAt)
    }
    return zh ? '开启后将按当前筛选设置自动计算，并导入天象日历/本地提醒。'
      : 'When enabled, current filters are calculated automatically for calendar import and local alerts.'
  }

  private savedEntrySummary(entry: SatelliteTransitSavedEntry): string {
    const zh = this.language.toLowerCase().startsWith('zh')
    const windowText = entry.autoSync === true
      ? (zh ? '滚动窗口' : 'rolling')
      : (zh ? '固定窗口' : 'fixed')
    let text = `${entry.result.eventCount} ${zh ? '场' : 'ev'} · ${windowText} · ${this.savedTimeLabel(entry.result.generatedAt)}`
    if (entry.result.stale === true) text += zh ? ' · 星历已更新，需重算' : ' · stale, recompute'
    if (entry.result.lastAttemptError !== undefined && entry.result.lastAttemptError.length > 0) {
      text += (zh ? ' · 上次失败：' : ' · last error: ') + entry.result.lastAttemptError
    }
    return text
  }

  private satelliteNeedsSolarWarning(item: SatelliteTransitItem): boolean {
    const target = (item.target ?? item.subtype ?? '').trim().toLowerCase()
    return target !== 'moon' && target !== 'lunar'
  }

  private forecastHasBestPoint(item: OccultationForecastItem): boolean {
    if (item.kind !== 'asteroid-occultation') return false
    const best = item.bestPoint
    if (best === undefined) return false
    const lat = best.latitude
    const lon = best.longitude
    if (lat === undefined || lon === undefined) return false
    return Number.isFinite(lat) && Number.isFinite(lon) &&
      lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
  }

  private satelliteCardTiming(item: SatelliteTransitItem): string {
    if (item.durationSec !== undefined && item.durationSec > 0) {
      return this.t('持续 ', 'Dur ') + occultationFormatDuration(item.durationSec)
    }
    if (item.separationDeg !== undefined) {
      return this.t('距目标 ', 'Sep ') + item.separationDeg.toFixed(2) + '°'
    }
    return ''
  }

  private satelliteHeroSummary(item: SatelliteTransitItem): string {
    const diameter = this.t('卫星角直径 ', 'Satellite diameter ') +
      (item.angularDiameterArcsec ?? 0).toFixed(1) + '″'
    if (item.durationSec !== undefined && item.durationSec > 0) {
      return this.t('持续 ', 'Duration ') + occultationFormatDuration(item.durationSec) + ' · ' + diameter
    }
    if (item.separationDeg !== undefined) {
      return this.t('当前地点未穿目标视面 · 最小角距 ',
        'No transit at current site · min separation ') + item.separationDeg.toFixed(2) + '° · ' + diameter
    }
    return diameter
  }

  private hasSatelliteCardTiming(item: SatelliteTransitItem): boolean {
    return this.satelliteCardTiming(item).length > 0
  }

  // ================= 列表卡片 =================

  @Builder
  satelliteListCard(item: SatelliteTransitItem) {
    Stack({ alignContent: Alignment.TopStart }) {
      OccultationTransitDiagram({
        kind: item.kind ?? '',
        targetKind: item.target ?? 'sun',
        separationDeg: item.separationDeg ?? -1,
        targetDiameterArcsec: item.targetAngularDiameterArcsec ?? 0,
        satelliteDiameterArcsec: item.angularDiameterArcsec ?? 0,
        localVisible: item.localVisible === true,
        eventJd: item.maxJd ?? item.jd ?? 0,
        skyTrackPaDeg: item.skyTrackPositionAngleDeg ?? -1,
        skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
        seed: this.diagramSeed(item.id ?? ''),
        diagramHeight: 132,
        diagramRadius: 0,
        bleed: true,
        nightMode: this.c.isNight,
        diagramKey: (item.id ?? '') + ':' + (item.localVisible === true ? '1' : '0') + ':' +
          (item.separationDeg ?? -1).toFixed(4) + ':' + (item.skyTrackPositionAngleDeg ?? -1).toFixed(3) + ':' +
          (item.skyOffsetPositionAngleDeg ?? -1).toFixed(3) + ':' +
          (item.targetAngularDiameterArcsec ?? 0).toFixed(3) + ':' +
          (item.angularDiameterArcsec ?? 0).toFixed(3) + ':' + (item.revision ?? '')
      }).width('100%')
      Row()
        .width('100%')
        .height(132)
        .linearGradient({
          angle: 90,
          colors: [
            [this.c.isNight ? 'rgba(30,6,5,0.92)' : 'rgba(16,14,34,0.90)', 0.0],
            [this.c.isNight ? 'rgba(30,6,5,0.76)' : 'rgba(16,14,34,0.74)', 0.48],
            [this.c.isNight ? 'rgba(30,6,5,0.10)' : 'rgba(16,14,34,0.08)', 0.80],
            [this.c.isNight ? 'rgba(30,6,5,0.0)' : 'rgba(16,14,34,0.0)', 1.0]
          ]
        })
        .hitTestBehavior(HitTestMode.None)
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Text(occultationFormatDateTime(item.jd))
            .fontSize(this.fs(10.5))
            .fontColor(this.c.sub)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.satelliteStatusLabel(item))
            .fontSize(this.fs(9))
            .fontColor(this.satelliteStatusColor(item))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.satelliteStatusBg(item))
            .borderRadius(UI_RADIUS_PILL)
            .maxLines(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.satelliteTitle(item))
          .fontSize(this.fs(14.5))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.textStrong)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 8 }) {
          if (this.hasSatelliteCardTiming(item)) {
            Text(this.satelliteCardTiming(item))
              .fontSize(this.fs(10))
              .fontColor(item.localVisible === true ? '#A9E9BC' : '#FFD59A')
              .maxLines(1)
          }
          Text('⌀ ' + (item.angularDiameterArcsec ?? 0).toFixed(1) + '″')
            .fontSize(this.fs(10))
            .fontColor(this.c.sub)
          if (item.nearestDistanceKm !== undefined) {
            Text(Math.max(0, item.nearestDistanceKm).toFixed(0) + ' km')
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
        }
        .width('100%')
      }
      .width('100%')
      .height(132)
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 118, top: 10, bottom: 10 })
    }
    .width('100%')
    .height(132)
    .borderRadius(UI_RADIUS_CARD)
    .clip(true)
    .border({ width: 0.8, color: this.c.border })
    .margin({ bottom: 8 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .accessibilityText(this.satelliteTitle(item) + ' ' + occultationFormatDateTime(item.jd))
    .id('occultation-satellite-item-' + (item.id ?? ''))
    .onClick(() => { this.host.openOccultationDetail(item.id ?? '') })
  }

  @Builder
  forecastListCard(item: OccultationForecastItem) {
    Stack({ alignContent: Alignment.TopStart }) {
      OccultationTransitDiagram({
        kind: this.forecastDiagramKind(item),
        targetKind: this.forecastDiagramTargetKind(item),
        separationDeg: this.forecastDiagramSeparationDeg(item),
        targetDiameterArcsec: this.forecastDiagramTargetDiameter(item),
        satelliteDiameterArcsec: this.forecastDiagramSatelliteDiameter(item),
        occulterDiameterArcsec: this.forecastDiagramOcculterDiameter(item),
        localVisible: item.localVisible !== false,
        eventJd: item.jd ?? 0,
        skyTrackPaDeg: this.forecastSkyTrackPa(item),
        skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
        seed: this.diagramSeed(item.id ?? ''),
        diagramHeight: 132,
        diagramRadius: 0,
        bleed: true,
        nightMode: this.c.isNight,
        diagramKey: (item.id ?? '') + ':forecast'
      }).width('100%')
      Row()
        .width('100%')
        .height(132)
        .linearGradient({
          angle: 90,
          colors: [
            [this.c.isNight ? 'rgba(30,6,5,0.92)' : 'rgba(16,14,34,0.90)', 0.0],
            [this.c.isNight ? 'rgba(30,6,5,0.76)' : 'rgba(16,14,34,0.74)', 0.48],
            [this.c.isNight ? 'rgba(30,6,5,0.10)' : 'rgba(16,14,34,0.08)', 0.80],
            [this.c.isNight ? 'rgba(30,6,5,0.0)' : 'rgba(16,14,34,0.0)', 1.0]
          ]
        })
        .hitTestBehavior(HitTestMode.None)
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Text(occultationFormatDateTime(item.jd))
            .fontSize(this.fs(10.5))
            .fontColor(this.c.sub)
            .layoutWeight(1)
            .maxLines(1)
          if (item.sourceKind === 'local') {
            Text(this.forecastLocalStatusLabel(item))
              .fontSize(this.fs(9))
              .fontColor(this.forecastLocalStatusColor(item))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.forecastLocalStatusBg(item))
              .borderRadius(UI_RADIUS_PILL)
              .maxLines(1)
          }
          if (item.rank !== undefined) {
            Text('Rank ' + item.rank.toFixed(0))
              .fontSize(this.fs(9.5))
              .fontColor(this.c.sub)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.forecastTitle(item))
          .fontSize(this.fs(15))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.textStrong)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 8 }) {
          if (item.durationSec !== undefined) {
            Text(this.t('预报时长 ', 'Dur ') + occultationFormatDuration(item.durationSec))
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
          if (item.dropMag !== undefined) {
            Text('Δm ' + item.dropMag.toFixed(1))
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
          if (item.uncertaintyKm !== undefined) {
            Text('±' + item.uncertaintyKm.toFixed(0) + ' km')
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
          if (item.targetAltitudeDeg !== undefined) {
            Text(this.t('高度 ', 'Alt ') + item.targetAltitudeDeg.toFixed(0) + '°')
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
          if (item.sourceKind === 'local' && this.isLunarKind(item.kind) && item.moonIllumination !== undefined) {
            Text(this.t('月面 ', 'Moon ') + (item.moonIllumination * 100).toFixed(0) + '%')
              .fontSize(this.fs(10))
              .fontColor(this.c.sub)
          }
          if (item.sourceKind === 'local' && item.kind === 'asteroid-occultation') {
            if (item.bandWidthKm !== undefined) {
              Text(this.t('带宽 ', 'Width ') + item.bandWidthKm.toFixed(0) + ' km')
                .fontSize(this.fs(10)).fontColor(this.c.sub)
            }
            if (item.maxDurationSec !== undefined && item.maxDurationSec > 0) {
              Text(this.t('最长 ', 'Max ') + occultationFormatDuration(item.maxDurationSec))
                .fontSize(this.fs(10)).fontColor(this.c.sub)
            }
          }
        }
        .width('100%')
      }
      .width('100%')
      .height(132)
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 118, top: 10, bottom: 10 })
    }
    .width('100%')
    .height(132)
    .borderRadius(UI_RADIUS_CARD)
    .clip(true)
    .border({ width: 0.8, color: this.c.border })
    .margin({ bottom: 8 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .accessibilityText(this.forecastTitle(item) + ' ' + occultationFormatDateTime(item.jd))
    .id('occultation-forecast-item-' + (item.id ?? ''))
    .onClick(() => { this.host.openOccultationDetail(item.id ?? '') })
  }

  // ================= 列表视图 =================

  @Builder
  satelliteListView() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(this.t('卫星凌日 / 凌月', 'Satellite transits'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
        InfoTipButton({
          title: this.t('卫星走廊', 'Satellite corridors'),
          tip: this.t('CSS/ISS 等已接入有效 OEM 时优先用 OEM 高精度星历，OEM 窗口外或其他卫星自动回退 TLE/SGP4，并在事件中标注实际轨道来源；不联网。可在「搜寻选项」中选择卫星、目标天体、可见半径、天数与高度角。TLE 越旧误差越大：>7 天低置信度，>14 天仅供参考。',
            'When an effective OEM ephemeris is available for CSS/ISS, transit corridors use OEM high-precision propagation first; outside the OEM window or for other satellites it falls back to TLE/SGP4 and labels the actual source. Offline. Use Search options to pick satellites, targets, visible radius, days and altitude. Older TLEs drift: >7 d low confidence, >14 d reference only.')
        })
      }.width('100%').alignItems(VerticalAlign.Center)
      Row({ space: 8 }) {
        Button(this.satelliteStore.loading
          ? this.t('正在扫描走廊…', 'Scanning corridors…') : this.t('扫描卫星凌日 / 凌月', 'Scan satellite transits'),
          { type: ButtonType.Capsule })
          .id('occultation-satellite-scan')
          .layoutWeight(1).height(this.ch(38)).padding({ left: 12, right: 12 }).fontSize(this.fs(12.5))
          .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .enabled(!this.satelliteStore.loading)
          .onClick(() => { this.host.loadSatelliteTransits() })
        Button(this.t('搜寻选项', 'Options'), { type: ButtonType.Capsule })
          .id('occultation-satellite-options')
          .height(this.ch(38)).padding({ left: 12, right: 12 }).fontSize(this.fs(12))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.openOptions() })
      }.width('100%').alignItems(VerticalAlign.Center)
      Text(this.satelliteOptionsSummary())
        .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub)
        .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 2, right: 2 })
      if (this.satelliteStore.loading) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text(this.t('正在优先使用 OEM / 回退 TLE 扫描凌日/凌月/凌行星走廊…', 'Scanning transit corridors (OEM first, TLE fallback)…'))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 })
      } else if (this.satelliteStore.error.length > 0) {
        Text(this.satelliteStore.error).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      } else if (!this.satelliteStore.loaded) {
        Text(this.t('点击「扫描卫星凌日 / 凌月」，或在「搜寻选项」中调整卫星、目标天体、可见半径、天数与高度角后开始扫描。',
          'Tap Scan satellite transits, or adjust satellites, targets, visible radius, days and altitude in Options first.'))
          .fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.5).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      } else if (this.visibleSatellites().length === 0) {
        Text(this.t('所选范围内没有满足条件的卫星凌日/凌月/凌行星走廊。可在「搜寻选项」中增大可见半径/天数或选择其他目标天体；CSS/ISS 请确认 OEM 星历已加载，其他卫星可导入较新 TLE。',
          'No matching satellite transit corridors in this range. Increase visible radius/days or choose other targets in Options; confirm OEM ephemerides are loaded for CSS/ISS, or import newer TLEs for other satellites.'))
          .fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.5).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      } else {
        ForEach(this.visibleSatellites(), (item: SatelliteTransitItem) => {
          this.satelliteListCard(item)
        }, (item: SatelliteTransitItem, index: number) => (item.id ?? index.toString()) + ':' + (item.jd ?? 0).toString())
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  predictKindRow() {
    Row({ space: 4 }) {
      ForEach(occultationOcculters(), (occulter: OccultationOcculter) => {
        Text(occultationOcculterLabel(occulter, this.language))
          .id('occultation-predict-kind-' + occulter)
          .fontSize(this.fs(10.5))
          .fontWeight(this.occultationStore.predictOcculter === occulter ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.occultationStore.predictOcculter === occulter ? this.c.onAccent : this.c.text)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minHeight: this.ch(34) })
          .padding({ left: 4, right: 4, top: 6, bottom: 6 })
          .backgroundColor(this.occultationStore.predictOcculter === occulter ? this.c.accent : Color.Transparent)
          .borderRadius(UI_RADIUS_CONTROL - 2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (this.occultationStore.predictOcculter !== occulter) this.host.setPredictKind(occulter)
          })
      }, (occulter: OccultationOcculter) => occulter)
    }.width('100%').padding(3).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
  }

  @Builder
  forecastListView() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(this.t('掩星计算', 'Occultation calculator'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
        InfoTipButton({
          title: this.t('本机掩星计算', 'Local occultation calculation'),
          tip: this.t('使用随包星表索引、ELP2000-82B 月球历表、VSOP87 行星历表与主要行星卫星历表在端侧计算月掩星、行星掩星（卫星/恒星）与小行星掩星预报，并针对当前观测点给出 D/R、持续时间、目标高度、太阳高度与月相；V1 使用平均月缘与几何圆盘模型，近掠事件需边缘地形确认。被掩天体类型在「筛选选项」中调整。外部预报 JSON 仍可在「筛选选项 → 外部预报（可选）」导入作对照；全部离线计算，不联网。',
            'Computes lunar, planetary (satellite/star) and asteroid occultation predictions on device from the bundled star index, ELP2000-82B lunar ephemeris, VSOP87 planets and major planet-satellite ephemerides, with contacts, duration, target/sun altitude and lunar phase for the current site. V1 uses the mean limb and geometric disk models; near-grazing events need limb terrain confirmation. Choose the occulted body type in Options. External forecast JSON stays available under Options → External forecast (optional) for comparison. Offline only.')
        })
      }.width('100%').alignItems(VerticalAlign.Center)
      this.predictKindRow()
      Row({ space: 6 }) {
        Button(this.occultationStore.predictRunning
          ? this.t('取消计算', 'Cancel') : this.t('计算预报', 'Calculate'),
          { type: ButtonType.Capsule })
          .id(this.occultationStore.predictRunning ? 'occultation-predict-cancel' : 'occultation-predict-run')
          .layoutWeight(1).height(this.ch(38)).padding({ left: 12, right: 12 }).fontSize(this.fs(12.5))
          .backgroundColor(this.occultationStore.predictRunning ? this.c.softStrong : this.c.accent)
          .fontColor(this.occultationStore.predictRunning ? this.c.text : this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .enabled(!this.occultationStore.predictRunning || this.occultationStore.predictRunning)
          .onClick(() => {
            if (this.occultationStore.predictRunning) this.host.cancelLocalPredict()
            else this.host.startLocalPredict()
          })
        Button(this.t('筛选选项', 'Options'), { type: ButtonType.Capsule })
          .id('occultation-forecast-options')
          .height(this.ch(38)).padding({ left: 11, right: 11 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.openOptions() })
        Button(this.t('刷新', 'Reload'), { type: ButtonType.Capsule })
          .id('occultation-forecast-reload')
          .height(this.ch(38)).padding({ left: 10, right: 10 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadOccultationForecasts() })
      }.width('100%').alignItems(VerticalAlign.Center)
      Text(this.predictOptionsSummary())
        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').padding({ left: 2, right: 2 })
      Text(this.predictDataVersionLine())
        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').padding({ left: 2, right: 2 })
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.occultationStore.predictRunning) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text(this.t('正在计算本机掩星预报… ', 'Calculating local occultation predictions… ') +
            this.occultationStore.predictProgress.toString() + '/' + this.occultationStore.predictTotal.toString() + ' ' +
            this.predictUnitLabel())
            .fontSize(this.fs(11.5)).fontColor(this.c.sub).layoutWeight(1)
        }.width('100%').padding({ left: 8 })
      } else if (this.occultationStore.predictError.length > 0) {
        Text(this.occultationStore.predictError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      } else if (this.occultationStore.importSummary.length > 0) {
        Text(this.occultationStore.importSummary)
          .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 })
      }
      if (this.occultationStore.revision.length > 0 || this.occultationStore.provider.length > 0) {
        Text(this.t('来源 ', 'Source ') +
          (this.occultationStore.provider.length > 0 ? this.occultationStore.provider + ' · ' : '') +
          this.t('版本 ', 'rev ') + this.occultationStore.revision +
          (this.occultationStore.license.length > 0 ? ' · ' + this.occultationStore.license : ''))
          .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').padding({ left: 2, right: 2 })
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.occultationStore.forecastLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text(this.t('正在读取/导入外部掩星预报…', 'Reading/importing external forecast…'))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 })
      } else if (this.occultationStore.forecastError.length > 0 && !this.occultationStore.useLocalResults) {
        Text(this.occultationStore.forecastError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      }
      if (this.visibleForecasts().length === 0) {
        Text(this.occultationStore.predictRunning
          ? this.t('正在计算，请稍候或取消。', 'Calculating; please wait or cancel.')
          : (this.occultationStore.useLocalResults
            ? this.t('当前筛选与时间范围内没有满足条件的掩星事件。可在「筛选选项」中调整时间范围、星等上限、最低目标高度与太阳高度上限后重新计算。',
              'No occultation events match the current filters and time range. Adjust time range, magnitude limit, minimum target altitude or sun altitude in Options and recalculate.')
            : this.t('尚未导入外部掩星预报。可点击「筛选选项 → 外部预报（可选）」导入，或直接使用上方本机计算。',
              'No external forecast imported. Use Options → External forecast (optional), or compute locally above.')))
          .fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.5).fontColor(this.c.sub).width('100%').padding({ left: 8 })
      } else {
        ForEach(this.visibleForecasts(), (item: OccultationForecastItem) => {
          this.forecastListCard(item)
        }, (item: OccultationForecastItem, index: number) => (item.id ?? index.toString()) + ':' + (item.jd ?? 0).toString())
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  // ================= 详情页 =================

  @Builder
  detailTopBar(title: string) {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Text(this.t('‹ 返回', '‹ Back'))
          .fontSize(this.fs(12.5)).fontColor(this.c.text)
      }
      .id('occultation-detail-back')
      .height(this.ch(34)).padding({ left: 12, right: 12 })
      .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => { this.host.closeOccultationDetail() })
      Text(title)
        .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        .lineHeight(this.fs(14) * 1.35)
        .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: 4, bottom: 2 })
  }

  @Builder
  satelliteDetailView(item: SatelliteTransitItem) {
    Column({ space: 10 }) {
      this.detailTopBar(this.t('卫星凌日 / 凌月详情', 'Satellite Transit Detail'))

      OccultationTransitDiagram({
        kind: item.kind ?? '',
        targetKind: item.target ?? 'sun',
        separationDeg: item.separationDeg ?? -1,
        targetDiameterArcsec: item.targetAngularDiameterArcsec ?? 0,
        satelliteDiameterArcsec: item.angularDiameterArcsec ?? 0,
        localVisible: item.localVisible === true,
        eventJd: item.maxJd ?? item.jd ?? 0,
        skyTrackPaDeg: item.skyTrackPositionAngleDeg ?? -1,
        skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
        seed: this.diagramSeed(item.id ?? ''),
        diagramHeight: 136,
        diagramRadius: UI_RADIUS_CARD,
        showNorthBadge: true,
        nightMode: this.c.isNight,
        diagramKey: (item.id ?? '') + ':hero:' + (item.localVisible === true ? '1' : '0') + ':' +
          (item.separationDeg ?? -1).toFixed(4) + ':' + (item.skyTrackPositionAngleDeg ?? -1).toFixed(3) + ':' +
          (item.skyOffsetPositionAngleDeg ?? -1).toFixed(3) + ':' +
          (item.targetAngularDiameterArcsec ?? 0).toFixed(3) + ':' +
          (item.angularDiameterArcsec ?? 0).toFixed(3) + ':' + (item.revision ?? '')
      }).width('100%')

      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(this.satelliteKindLabel(item))
            .fontSize(this.fs(10.5)).fontColor(this.c.text)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
          Text(occultationFormatDateTime(item.jd))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub).layoutWeight(1)
          Text(occultationConfidenceLabel(item.confidence ?? 'medium', this.language))
            .fontSize(this.fs(10.5)).fontColor(this.confidenceColor(item.confidence))
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.satelliteTitle(item))
          .fontSize(this.fs(19)).fontWeight(FontWeight.Bold).fontColor(this.c.text)
          .lineHeight(this.fs(19) * 1.3)
          .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.satelliteHeroSummary(item))
          .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CARD)
      .border({ width: 0.8, color: this.c.border })
      .alignItems(HorizontalAlign.Start)

      OccultationMapPreview({
        mapOverlay: this.detailOverlay(),
        observerLat: this.observerLat,
        observerLon: this.observerLon,
        language: this.language,
        onOpen: () => { this.host.setOccultationMapOpen(true) }
      })
      if (this.detailOverlayLegend().length > 0) {
        Text(this.detailOverlayLegend())
          .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub)
          .width('100%').padding({ left: 2, right: 2 })
      }

      OccultationContactStrip({
        contacts: this.selectedEventContacts(),
        eventKind: this.selectedEventKindValue(),
        eventSubtype: this.selectedEventSubtypeValue(),
        language: this.language,
        scopeLabel: this.t('事件接触时刻', 'Event contacts'),
        referenceJd: item.jd ?? 0
      })

      Row({ space: 6 }) {
        Button(this.t('当前地点', 'Stay local'), { type: ButtonType.Capsule })
          .id('occultation-satellite-local-view')
          .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.jumpToSatelliteTransit(item, true) })
        Button(this.t('前往走廊点', 'Go to corridor'), { type: ButtonType.Capsule })
          .id('occultation-satellite-jump')
          .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.jumpToSatelliteTransit(item, false) })
        Button(this.satelliteStore.localLoading ? '…' : this.t('本地重算', 'Local'), { type: ButtonType.Capsule })
          .id('occultation-satellite-local')
          .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.computeSatelliteLocal() })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Button(this.t('保存条件并导入天象日历', 'Save condition & import to calendar'), { type: ButtonType.Capsule })
        .id('occultation-satellite-save-calendar')
        .width('100%').height(this.ch(38)).fontSize(this.fs(11.5))
        .backgroundColor(this.c.softStrong).fontColor(this.c.text)
        .enabled(this.satelliteStore.loaded && !this.satelliteStore.loading)
        .opacity(this.satelliteStore.loaded && !this.satelliteStore.loading ? 1 : 0.45)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.host.satelliteTransitSavedAction('save', '', false) })
      if (this.satelliteStore.savedMessage.length > 0) {
        Text(this.satelliteStore.savedMessage)
          .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub)
          .width('100%').padding({ left: 4, right: 4 })
      }

      if (this.satelliteStore.localLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.c.accent)
          Text(this.t('正在当前观测点重算见凌情况…', 'Recomputing transit at current site…'))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 4 })
      } else if (this.satelliteStore.localError.length > 0) {
        Text(this.satelliteStore.localError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          .padding({ left: 4 })
      } else if (this.satelliteStore.localResult !== undefined) {
        Column({ space: 4 }) {
          Text(this.t('本地重算 · ', 'Local recompute · ') + this.observerPlaceLabel())
            .fontSize(this.fs(11.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
          OccultationContactStrip({
            contacts: this.satelliteLocalContacts(),
            eventKind: this.selectedEventKindValue(),
            eventSubtype: this.selectedEventSubtypeValue(),
            language: this.language,
            scopeLabel: this.t('本地接触时刻', 'Local contacts'),
            referenceJd: this.satelliteStore.localResult.maxJd ?? item.jd ?? 0,
            dense: true
          })
          ForEach(this.satelliteLocalTextLines(), (line: string, index: number) => {
            Text(line).fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.text).width('100%')
          }, (line: string, index: number) => 'sat-l:' + index.toString() + ':' + line)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.soft)
        .borderRadius(UI_RADIUS_CONTROL)
        .alignItems(HorizontalAlign.Start)
      } else {
        Text(this.t('在当前观测点（', 'At current site (') + this.observerPlaceLabel() +
          this.t('）点击「本地重算」，计算见凌时刻、持续时间、高度与卫星光照。',
            '), tap Local to compute contact times, altitude and satellite illumination.'))
          .fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.sub).width('100%')
          .padding({ left: 4, right: 4 })
      }

      Column({ space: 4 }) {
        Text(this.t('过境详情', 'Transit details'))
          .fontSize(this.fs(12.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
        ForEach(this.satelliteDetailTextLines(item), (line: string, index: number) => {
          Text(line).fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.55).fontColor(this.c.sub).width('100%')
        }, (line: string, index: number) => 'sat-d:' + index.toString() + ':' + line)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CARD)
      .border({ width: 0.8, color: this.c.border })
      .alignItems(HorizontalAlign.Start)

      if (this.satelliteNeedsSolarWarning(item)) {
        Text(this.t('观测太阳或靠近太阳的目标请使用合格滤光设备，禁止肉眼或未加防护的望远镜直视太阳。',
          'Use certified solar filters when observing the Sun or targets near it; never view the Sun with naked eyes or unfiltered optics.'))
          .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.5).fontColor(this.c.warning).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  forecastDetailView(item: OccultationForecastItem) {
    Column({ space: 10 }) {
      this.detailTopBar(this.t('掩星预报详情', 'Occultation Forecast Detail'))

      OccultationTransitDiagram({
        kind: this.forecastDiagramKind(item),
        targetKind: this.forecastDiagramTargetKind(item),
        separationDeg: this.forecastDiagramSeparationDeg(item),
        targetDiameterArcsec: this.forecastDiagramTargetDiameter(item),
        satelliteDiameterArcsec: this.forecastDiagramSatelliteDiameter(item),
        occulterDiameterArcsec: this.forecastDiagramOcculterDiameter(item),
        localVisible: item.localVisible !== false,
        eventJd: item.jd ?? 0,
        skyTrackPaDeg: this.forecastSkyTrackPa(item),
        skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
        seed: this.diagramSeed(item.id ?? ''),
        diagramHeight: 136,
        diagramRadius: UI_RADIUS_CARD,
        showNorthBadge: true,
        nightMode: this.c.isNight,
        diagramKey: (item.id ?? '') + ':hero'
      }).width('100%')

      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(this.forecastKindLabel(item))
            .fontSize(this.fs(10.5)).fontColor(this.c.text)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
          Text(occultationFormatDateTime(item.jd))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub).layoutWeight(1)
          if (item.sourceKind === 'local') {
            Text(this.forecastLocalStatusLabel(item))
              .fontSize(this.fs(10)).fontColor(this.forecastLocalStatusColor(item))
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(this.forecastLocalStatusBg(item))
              .borderRadius(UI_RADIUS_PILL)
          }
          if (item.rank !== undefined) {
            Text('Rank ' + item.rank.toFixed(0))
              .fontSize(this.fs(10.5)).fontColor(this.c.sub)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.forecastTitle(item))
          .fontSize(this.fs(19)).fontWeight(FontWeight.Bold).fontColor(this.c.text)
          .width('100%')
        Text(this.t('目标 ', 'Target ') + (item.target ?? '--') +
          (item.durationSec !== undefined ? this.t(' · 持续时间 ', ' · Duration ') +
            occultationFormatDuration(item.durationSec) : '') +
          (item.targetAltitudeDeg !== undefined ? this.t(' · 高度 ', ' · Alt ') +
            item.targetAltitudeDeg.toFixed(0) + '°' : '') +
          (item.moonIllumination !== undefined && this.isLunarKind(item.kind)
            ? this.t(' · 月面 ', ' · Moon ') + (item.moonIllumination * 100).toFixed(0) + '%' : '') +
          (item.dropMag !== undefined ? ' · Δm ' + item.dropMag.toFixed(1) : ''))
          .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CARD)
      .border({ width: 0.8, color: this.c.border })
      .alignItems(HorizontalAlign.Start)

      OccultationMapPreview({
        mapOverlay: this.detailOverlay(),
        observerLat: this.observerLat,
        observerLon: this.observerLon,
        language: this.language,
        onOpen: () => { this.host.setOccultationMapOpen(true) }
      })
      if (this.detailOverlayLegend().length > 0) {
        Text(this.detailOverlayLegend())
          .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub)
          .width('100%').padding({ left: 2, right: 2 })
      }

      OccultationContactStrip({
        contacts: this.forecastUnifiedContacts(),
        eventKind: this.selectedEventKindValue(),
        eventSubtype: this.selectedEventSubtypeValue(),
        language: this.language,
        scopeLabel: this.t('接触时刻', 'Contacts'),
        referenceJd: item.jd ?? 0
      })

      Row({ space: 6 }) {
        Button(this.t('查看开始', 'View start'), { type: ButtonType.Capsule })
          .id('occultation-forecast-jump')
          .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.jumpToForecastEvent(item, false, 'start') })
        Button(this.t('查看结束', 'View end'), { type: ButtonType.Capsule })
          .id('occultation-forecast-jump-end')
          .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.jumpToForecastEvent(item, false, 'end') })
      }.width('100%').alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        if (this.forecastHasBestPoint(item)) {
          Button(this.t('本地查看', 'Local view'), { type: ButtonType.Capsule })
            .id('occultation-forecast-local-view')
            .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.text)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.host.jumpToForecastEvent(item, true, 'start') })
        }
        if (item.sourceKind !== 'local') {
          Button(this.occultationStore.localLoading ? '…' : this.t('本地重算', 'Local'), { type: ButtonType.Capsule })
            .id('occultation-forecast-local')
            .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.text)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.host.computeForecastLocal() })
        }
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.forecastVisibilityHint(item).length > 0) {
        Text(this.forecastVisibilityHint(item))
          .id('occultation-forecast-global-hint')
          .fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.warning)
          .width('100%').padding({ left: 4, right: 4 })
      }

      this.iotaGuideCard()

      if (this.occultationStore.localLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.c.accent)
          Text(this.t('正在当前观测点重算掩星接触…', 'Recomputing occultation contacts at current site…'))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 4 })
      } else if (this.occultationStore.localError.length > 0) {
        Text(this.occultationStore.localError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          .padding({ left: 4 })
      } else if (this.occultationStore.localResult !== undefined) {
        Column({ space: 4 }) {
          Text(this.t('本地重算 · ', 'Local recompute · ') + this.observerPlaceLabel())
            .fontSize(this.fs(11.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
          ForEach(this.forecastLocalTextLines(), (line: string, index: number) => {
            Text(line).fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.text).width('100%')
          }, (line: string, index: number) => 'fc-l:' + index.toString() + ':' + line)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.soft)
        .borderRadius(UI_RADIUS_CONTROL)
        .alignItems(HorizontalAlign.Start)
      } else if (item.sourceKind !== 'local') {
        Text(this.t('在当前观测点（', 'At current site (') + this.observerPlaceLabel() +
          this.t('）点击「本地重算」，按预报数据计算月掩星 D/R 或小行星掩星接触时刻与带内位置。',
            '), tap Local to compute lunar D/R or asteroid contacts and band position.'))
          .fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.sub).width('100%')
          .padding({ left: 4, right: 4 })
      }

      Column({ space: 4 }) {
        Text(this.t('预报详情', 'Forecast details'))
          .fontSize(this.fs(12.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
        ForEach(this.forecastDetailTextLines(item), (line: string, index: number) => {
          Text(line).fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.55).fontColor(this.c.sub).width('100%')
        }, (line: string, index: number) => 'fc-d:' + index.toString() + ':' + line)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CARD)
      .border({ width: 0.8, color: this.c.border })
      .alignItems(HorizontalAlign.Start)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  // ================= 弹窗式筛选器 =================

  @Builder
  satelliteOptionsSheet() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({ onDismiss: () => { this.host.closeOccultationOptions() } })
      Column({ space: 8 }) {
        Row() {
          Text(this.t('搜寻选项', 'Search options'))
            .fontSize(this.fs(16)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 2, bottom: 4 })

        Scroll() {
          Column({ space: 12 }) {
            Text(this.t('卫星', 'Satellites'))
              .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
              ForEach(OCCULTATION_SATELLITE_CHOICES, (choice: OccultationChoiceItem) => {
                Text(this.t(choice.zh, choice.en))
                  .id('occultation-options-sat-' + choice.key)
                  .fontSize(this.fs(11.5))
                  .fontColor(this.draftSats.includes(choice.key) ? this.c.textStrong : this.c.chipInactiveText)
                  .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(this.draftSats.includes(choice.key)
                    ? this.c.chipActiveBg : this.c.chipInactiveBg)
                  .border({
                    width: 1,
                    color: this.draftSats.includes(choice.key) ? this.c.chipActiveBorder : this.c.chipInactiveBorder
                  })
                  .borderRadius(UI_RADIUS_PILL)
                  .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftSats = this.toggleChoice(this.draftSats, choice.key) })
              }, (choice: OccultationChoiceItem) => choice.key)
            }.width('100%')
            if (this.draftSats.includes('custom')) {
              TextInput({
                text: this.draftCustomIds,
                placeholder: this.t('NORAD 编号，逗号或空格分隔', 'NORAD IDs separated by comma or space')
              })
                .id('occultation-options-custom')
                .width('100%').height(this.ch(40))
                .fontSize(this.fs(12)).fontColor(this.c.text)
                .placeholderColor(this.c.sub)
                .backgroundColor(this.c.input)
                .borderRadius(UI_RADIUS_CONTROL)
                .onChange((value: string) => { this.draftCustomIds = value })
              if (!this.customIdsValid()) {
                Text(this.t('请输入至少一个 NORAD 编号。', 'Enter at least one NORAD ID.'))
                  .fontSize(this.fs(10.5)).fontColor(this.c.warning).width('100%')
              }
            }

            Text(this.t('目标天体', 'Target bodies'))
              .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
              ForEach(OCCULTATION_TARGET_CHOICES, (choice: OccultationChoiceItem) => {
                Text(this.t(choice.zh, choice.en))
                  .id('occultation-options-target-' + choice.key)
                  .fontSize(this.fs(11.5))
                  .fontColor(this.draftTargets.includes(choice.key) ? this.c.textStrong : this.c.chipInactiveText)
                  .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(this.draftTargets.includes(choice.key)
                    ? this.c.chipActiveBg : this.c.chipInactiveBg)
                  .border({
                    width: 1,
                    color: this.draftTargets.includes(choice.key) ? this.c.chipActiveBorder : this.c.chipInactiveBorder
                  })
                  .borderRadius(UI_RADIUS_PILL)
                  .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftTargets = this.toggleChoice(this.draftTargets, choice.key) })
              }, (choice: OccultationChoiceItem) => choice.key)
            }.width('100%')
            Text(this.t('支持太阳、月亮与水星/金星/火星/木星/土星；可同时选择多个目标。',
              'Supports Sun, Moon and Mercury/Venus/Mars/Jupiter/Saturn; multiple targets allowed.'))
              .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')

            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(this.t('可见半径', 'Visible radius'))
                  .fontSize(this.fs(12.5)).fontColor(this.c.text).layoutWeight(1)
                Text(this.radiusLabel(this.draftRadiusKm) + '  ›')
                  .fontSize(this.fs(12)).fontColor(this.c.text)
              }
              .id('occultation-options-row-radius')
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 0.5 }, color: { bottom: this.c.border } })
              .onClick(() => {
                this.expandedOptionRow = this.expandedOptionRow === 'radius' ? '' : 'radius'
              })
              if (this.expandedOptionRow === 'radius') {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                  ForEach(OCCULTATION_VISIBLE_RADIUS_OPTIONS, (radius: number) => {
                    Text(this.radiusLabel(radius))
                      .id('occultation-options-radius-' + radius.toString())
                      .fontSize(this.fs(11))
                      .fontColor(this.draftRadiusKm === radius ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftRadiusKm === radius ? FontWeight.Medium : FontWeight.Normal)
                      .padding({ left: 9, right: 9, top: this.pv(5), bottom: this.pv(5) })
                      .backgroundColor(this.draftRadiusKm === radius ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .onClick(() => { this.draftRadiusKm = radius })
                  }, (radius: number) => radius.toString())
                }.width('100%')
                Text(this.t('以当前观测点为圆心，列出走廊中心线经过该半径范围的卫星事件（1–10 公里每 1 公里，10–130 公里每 20 公里，另含 200/300/500 公里）。',
                  'Show satellite events whose corridor centerline passes within this radius of the current site (1–10 by 1 km, 10–130 by 20 km, plus 200/300/500 km).'))
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(this.t('天数', 'Days'))
                  .fontSize(this.fs(12.5)).fontColor(this.c.text).layoutWeight(1)
                Text(this.daysLabel(this.draftDays) + '  ›')
                  .fontSize(this.fs(12)).fontColor(this.c.text)
              }
              .id('occultation-options-row-days')
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 0.5 }, color: { bottom: this.c.border } })
              .onClick(() => {
                this.expandedOptionRow = this.expandedOptionRow === 'days' ? '' : 'days'
              })
              if (this.expandedOptionRow === 'days') {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                  ForEach([1, 3, 7, 15], (days: number) => {
                    Text(this.daysLabel(days))
                      .id('occultation-options-days-' + days.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftDays === days ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftDays === days ? FontWeight.Medium : FontWeight.Normal)
                      .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.draftDays === days ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .onClick(() => { this.draftDays = days })
                  }, (days: number) => days.toString())
                }.width('100%')
                Text(this.t('从当前仿真时刻起向后扫描的天数（最长 15 天）。',
                  'Number of days to scan forward from the current simulation time (max 15 days).'))
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(this.t('轨道数据', 'Orbit data'))
                  .fontSize(this.fs(12.5)).fontColor(this.c.text).layoutWeight(1)
                Text(this.t('OEM 优先（自动回退 TLE）', 'OEM first (TLE fallback)') + '  ›')
                  .fontSize(this.fs(12)).fontColor(this.c.text)
              }
              .id('occultation-options-row-orbit')
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 0.5 }, color: { bottom: this.c.border } })
              .onClick(() => {
                this.expandedOptionRow = this.expandedOptionRow === 'orbit' ? '' : 'orbit'
              })
              if (this.expandedOptionRow === 'orbit') {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                  Text(this.t('OEM 优先（用户导入 > 官方在线）', 'OEM first (user > official)'))
                    .fontSize(this.fs(11.5)).fontColor(this.c.onAccent).fontWeight(FontWeight.Medium)
                    .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.c.accent).borderRadius(UI_RADIUS_PILL)
                  Text(this.t('TLE / SGP4 回退', 'TLE / SGP4 fallback'))
                    .fontSize(this.fs(11.5)).fontColor(this.c.sub)
                    .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_PILL)
                }.width('100%')
                Text(this.satelliteOemStatusSummary())
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.text).width('100%')
                Text(this.t('CSS/ISS 等已绑定有效 OEM 时按事件时刻优先用 OEM 高精度递推；超出 OEM 有效期或其他卫星自动回退本地 TLE/SGP4，并在事件与详情中标注实际轨道来源。TLE 越旧误差越大：>7 天低置信度，>14 天仅供参考。',
                  'When an effective OEM is bound for CSS/ISS, events inside its validity window use OEM high-precision propagation first; outside the window or for other satellites it falls back to local TLE/SGP4, and the actual source is labelled on events and details. Older TLEs drift: >7 d low confidence, >14 d reference only.'))
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(this.t('数据版本', 'Data version'))
                  .fontSize(this.fs(12.5)).fontColor(this.c.text).layoutWeight(1)
                Text(this.t('自动（最新）', 'Auto (latest)') + '  ›')
                  .fontSize(this.fs(12)).fontColor(this.c.text)
              }
              .id('occultation-options-row-version')
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 0.5 }, color: { bottom: this.c.border } })
              .onClick(() => {
                this.expandedOptionRow = this.expandedOptionRow === 'version' ? '' : 'version'
              })
              if (this.expandedOptionRow === 'version') {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
                  Text(this.t('自动（最新）', 'Auto (latest)'))
                    .fontSize(this.fs(11.5)).fontColor(this.c.onAccent).fontWeight(FontWeight.Medium)
                    .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.c.accent).borderRadius(UI_RADIUS_PILL)
                }.width('100%')
                Text(this.t('自动使用已加载的 OEM（用户导入优先于官方在线）及其有效期，窗口外回退本地卫星目录/导入 TLE 的最新历元；扫描本身不进行联网下载。',
                  'Automatically uses loaded OEM (user import over official online) and its validity window, falling back outside the window to the latest local catalog/imported TLE epoch; scanning itself does not download.'))
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(this.t('高度角', 'Altitude'))
                  .fontSize(this.fs(12.5)).fontColor(this.c.text).layoutWeight(1)
                Text(this.minAltLabel(this.draftMinAltDeg))
                  .fontSize(this.fs(12)).fontColor(this.c.text)
              }.width('100%').alignItems(VerticalAlign.Center)
              Slider({
                value: this.draftMinAltDeg,
                min: 0,
                max: 60,
                step: 5,
                style: SliderStyle.OutSet
              })
                .id('occultation-options-altitude')
                .width('100%')
                .blockColor(this.c.accent)
                .trackColor(this.c.border)
                .selectedColor(this.c.accent)
                .onChange((value: number) => { this.draftMinAltDeg = value })
              Text(this.t('只保留目标高度（太阳/月亮/行星）不低于该值的事件；不限=0°。',
                'Keep events whose target altitude is at least this value; No limit = 0°.'))
                .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 6 }) {
              Text(this.t('本地可见性', 'Local visibility'))
                .fontSize(this.fs(12.5)).fontColor(this.c.text).width('100%')
              Row({ space: 6 }) {
                ForEach([false, true], (visibleOnly: boolean) => {
                  Text(visibleOnly ? this.t('仅本地可见', 'Local only') : this.t('全部事件', 'All events'))
                    .id('occultation-extra-filter-' + (visibleOnly ? 'visible' : 'all'))
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftLocalVisibleOnly === visibleOnly ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftLocalVisibleOnly === visibleOnly ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.draftLocalVisibleOnly === visibleOnly ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftLocalVisibleOnly = visibleOnly })
                }, (visibleOnly: boolean) => visibleOnly ? 'local' : 'all')
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 8 }) {
              Text(this.t('已保存条件与自动同步', 'Saved conditions & auto sync'))
                .fontSize(this.fs(12.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(this.t('按当前筛选自动计算并导入', 'Auto-calc current filters & import'))
                    .fontSize(this.fs(11.5)).fontColor(this.c.text).width('100%')
                  Text(this.savedTransitStatusText())
                    .fontSize(this.fs(10)).lineHeight(this.fs(10) * 1.4).fontColor(this.c.sub).width('100%')
                }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.satelliteTransitSavedStore.autoSyncEnabled })
                  .id('occultation-saved-auto-sync')
                  .onChange((isOn: boolean) => {
                    this.host.satelliteTransitSavedAction('autoSync', '', isOn)
                  })
              }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              if (this.satelliteTransitSavedStore.entries.length === 0) {
                Text(this.t('尚未保存任何凌掩条件。完成扫描后可在详情页保存并导入天象日历。',
                  'No saved transit conditions yet. Scan first, then save & import from detail.'))
                  .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              } else {
                ForEach(this.satelliteTransitSavedStore.entries, (entry: SatelliteTransitSavedEntry) => {
                  Column({ space: 5 }) {
                    Row({ space: 8 }) {
                      Column({ space: 2 }) {
                        Text(entry.name)
                          .fontSize(this.fs(11.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
                          .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(this.savedEntrySummary(entry))
                          .fontSize(this.fs(9.5)).lineHeight(this.fs(9.5) * 1.4).fontColor(this.c.sub).width('100%')
                      }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      Toggle({ type: ToggleType.Switch, isOn: entry.includeInCalendar })
                        .id('occultation-saved-include-' + entry.id)
                        .onChange((isOn: boolean) => {
                          this.host.satelliteTransitSavedAction('include', entry.id, isOn)
                        })
                    }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    Row({ space: 6 }) {
                      if (entry.autoSync !== true) {
                        Button(entry.autoUpdate === true
                          ? this.t('星历更新自动重算：开', 'Auto update: on')
                          : this.t('星历更新自动重算：关', 'Auto update: off'), { type: ButtonType.Capsule })
                          .id('occultation-saved-auto-update-' + entry.id)
                          .layoutWeight(1.4).height(this.ch(30)).fontSize(this.fs(9.5))
                          .backgroundColor(this.c.chipInactiveBg).fontColor(this.c.chipInactiveText)
                          .clickEffect({ level: ClickEffectLevel.LIGHT })
                          .onClick(() => {
                            this.host.satelliteTransitSavedAction('autoUpdate', entry.id, entry.autoUpdate !== true)
                          })
                      }
                      Button(this.satelliteStore.savedBusyId === entry.id ? '…' : this.t('重新计算', 'Recompute'),
                        { type: ButtonType.Capsule })
                        .id('occultation-saved-recompute-' + entry.id)
                        .layoutWeight(1).height(this.ch(30)).fontSize(this.fs(9.5))
                        .backgroundColor(this.c.softStrong).fontColor(this.c.text)
                        .enabled(this.satelliteStore.savedBusyId.length === 0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT })
                        .onClick(() => {
                          this.host.satelliteTransitSavedAction('recompute', entry.id, false)
                        })
                      if (entry.autoSync !== true) {
                        Button(this.t('删除', 'Delete'), { type: ButtonType.Capsule })
                          .id('occultation-saved-remove-' + entry.id)
                          .layoutWeight(0.8).height(this.ch(30)).fontSize(this.fs(9.5))
                          .backgroundColor(this.c.chipInactiveBg).fontColor(this.c.warning)
                          .clickEffect({ level: ClickEffectLevel.LIGHT })
                          .onClick(() => {
                            this.host.satelliteTransitSavedAction('remove', entry.id, false)
                          })
                      }
                    }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                  }
                    .width('100%')
                    .padding(8)
                    .backgroundColor(this.c.bg)
                    .borderRadius(UI_RADIUS_CONTROL)
                    .border({ width: 0.6, color: this.c.border })
                    .alignItems(HorizontalAlign.Start)
                }, (entry: SatelliteTransitSavedEntry) =>
                  `${entry.id}:${entry.updatedAt}:${entry.includeInCalendar ? 1 : 0}:${entry.autoUpdate === true ? 1 : 0}:${entry.result.stale === true ? 1 : 0}:${entry.result.lastAttemptError ?? ''}`)
              }
            }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ right: 2 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row({ space: 10 }) {
          Button(this.t('取消', 'Cancel'), { type: ButtonType.Capsule })
            .id('occultation-options-cancel')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.chipInactiveText)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.closeOccultationOptions() })
          Button(this.t('确定', 'Confirm'), { type: ButtonType.Capsule })
            .id('occultation-options-confirm')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
            .opacity(this.confirmEnabled() ? 1 : 0.45)
            .enabled(this.confirmEnabled())
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.confirmSatelliteOptions() })
        }.width('100%').padding({ top: 2 })
      }
      .width('92%')
      .height('84%')
      .constraintSize({ maxWidth: 480, maxHeight: 700 })
      .padding(16)
      .backgroundColor(this.c.isNight ? '#170E0E' : '#101A28')
      .borderRadius(20)
      .border({ width: 1, color: this.c.border })
      .shadow({ radius: 24, color: 'rgba(0,0,0,0.45)', offsetX: 0, offsetY: 8 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  forecastOptionsSheet() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({ onDismiss: () => { this.host.closeOccultationOptions() } })
      Column({ space: 10 }) {
        Row() {
          Text(this.t('筛选选项', 'Filter options'))
            .fontSize(this.fs(16)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 2, bottom: 4 })

        Scroll() {
          Column({ space: 12 }) {
            Column({ space: 7 }) {
              Text(this.t('被掩天体类型', 'Occulted body type'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                ForEach(occultationTargetOptions(this.occultationStore.predictOcculter),
                  (option: OccultationTargetOption) => {
                    Text(this.draftTargetOptionLabel(option))
                      .id('occultation-predict-target-' + option.targetType)
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictTargetType === option.targetType ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictTargetType === option.targetType ? FontWeight.Medium : FontWeight.Normal)
                      .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictTargetType === option.targetType ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictTargetType = option.targetType })
                  }, (option: OccultationTargetOption) => option.targetType)
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('时间范围', 'Time range'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                ForEach([7, 30, 90], (days: number) => {
                  Text(days.toString() + this.t(' 天', ' d'))
                    .id('occultation-predict-days-' + days.toString())
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftPredictDays === days ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftPredictDays === days ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                    .backgroundColor(this.draftPredictDays === days ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftPredictDays = days })
                }, (days: number) => days.toString())
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            if (this.draftPredictKindForSheet() !== 'planet-satellite-occultation') {
              Column({ space: 7 }) {
                Text(this.t('极限星等', 'Magnitude limit'))
                  .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                  ForEach([6, 8, 9, 10, 11], (mag: number) => {
                    Text('≤ ' + mag.toFixed(1))
                      .id('occultation-predict-mag-' + mag.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictMagLimit === mag ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictMagLimit === mag ? FontWeight.Medium : FontWeight.Normal)
                      .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictMagLimit === mag ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictMagLimit = mag })
                  }, (mag: number) => mag.toString())
                }.width('100%')
              }.width('100%').alignItems(HorizontalAlign.Start)
            }

            Column({ space: 7 }) {
              Text(this.t('最低目标高度', 'Minimum target altitude'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                ForEach([0, 10, 20, 30, 45], (alt: number) => {
                  Text(alt.toString() + '°')
                    .id('occultation-predict-alt-' + alt.toString())
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftPredictMinAltDeg === alt ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftPredictMinAltDeg === alt ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                    .backgroundColor(this.draftPredictMinAltDeg === alt ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftPredictMinAltDeg = alt })
                }, (alt: number) => alt.toString())
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('太阳高度上限', 'Maximum sun altitude'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
                ForEach([-12, -6, 0, 90], (sunAlt: number) => {
                  Text(sunAlt === 90 ? this.t('不限', 'Any') : '≤ ' + sunAlt.toString() + '°')
                    .id('occultation-predict-sun-' + sunAlt.toString())
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftPredictMaxSunAltDeg === sunAlt ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftPredictMaxSunAltDeg === sunAlt ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                    .backgroundColor(this.draftPredictMaxSunAltDeg === sunAlt ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftPredictMaxSunAltDeg = sunAlt })
                }, (sunAlt: number) => sunAlt.toString())
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('本地可见性', 'Local visibility'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Row({ space: 8 }) {
                Text(this.t('仅本地可见', 'Local only'))
                  .id('occultation-predict-visible-only')
                  .fontSize(this.fs(11.5))
                  .fontColor(this.draftLocalVisibleOnly ? this.c.onAccent : this.c.chipInactiveText)
                  .fontWeight(this.draftLocalVisibleOnly ? FontWeight.Medium : FontWeight.Normal)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ left: 10, right: 10, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(this.draftLocalVisibleOnly ? this.c.accent : this.c.chipInactiveBg)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftLocalVisibleOnly = true })
                Text(this.occultationStore.predictKind === 'asteroid-occultation'
                  ? this.t('全部事件（含带外）', 'All events (incl. off-band)')
                  : this.t('全部事件（含近旁）', 'All events (incl. near-graze)'))
                  .id('occultation-predict-visible-all')
                  .fontSize(this.fs(11.5))
                  .fontColor(!this.draftLocalVisibleOnly ? this.c.onAccent : this.c.chipInactiveText)
                  .fontWeight(!this.draftLocalVisibleOnly ? FontWeight.Medium : FontWeight.Normal)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ left: 10, right: 10, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(!this.draftLocalVisibleOnly ? this.c.accent : this.c.chipInactiveBg)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftLocalVisibleOnly = false })
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            if (this.draftPredictKindForSheet() === 'planet-satellite-occultation') {
              Column({ space: 7 }) {
                Text(this.t('行星 / 卫星名称过滤', 'Planet / moon filter'))
                  .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
                TextInput({
                  text: this.draftPredictObjectQuery,
                  placeholder: this.t('行星或卫星名称（如 jupiter / Io，留空为全部）', 'Planet or moon name (e.g. jupiter / Io; empty = all)')
                })
                  .id('occultation-predict-planet-query')
                  .width('100%').height(this.ch(38))
                  .fontSize(this.fs(11.5)).fontColor(this.c.text).placeholderColor(this.c.sub)
                  .backgroundColor(this.c.input).borderRadius(UI_RADIUS_CONTROL)
                  .onChange((value: string) => { this.draftPredictObjectQuery = value })
              }.width('100%').alignItems(HorizontalAlign.Start)
            }

            if (this.draftPredictKindForSheet() === 'planet-star-occultation') {
              Column({ space: 7 }) {
                Text(this.t('行星 / 恒星名称过滤', 'Planet / star filter'))
                  .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
                TextInput({
                  text: this.draftPredictObjectQuery,
                  placeholder: this.t('行星或恒星名称（如 jupiter / Sirius，留空为全部）', 'Planet or star name (e.g. jupiter / Sirius; empty = all)')
                })
                  .id('occultation-predict-planet-star-query')
                  .width('100%').height(this.ch(38))
                  .fontSize(this.fs(11.5)).fontColor(this.c.text).placeholderColor(this.c.sub)
                  .backgroundColor(this.c.input).borderRadius(UI_RADIUS_CONTROL)
                  .onChange((value: string) => { this.draftPredictObjectQuery = value })
              }.width('100%').alignItems(HorizontalAlign.Start)
            }

            if (this.draftPredictKindForSheet() === 'asteroid-occultation') {
              Column({ space: 7 }) {
                Text(this.t('小行星带筛选', 'Asteroid band filters'))
                  .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
                Text(this.t('站点距带中心上限', 'Max site distance to centerline'))
                  .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
                Row({ space: 7 }) {
                  ForEach([100, 300, 500], (km: number) => {
                    Text(km.toString() + ' km')
                      .id('occultation-predict-maxdist-' + km.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictMaxDistanceKm === km ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictMaxDistanceKm === km ? FontWeight.Medium : FontWeight.Normal)
                      .textAlign(TextAlign.Center).layoutWeight(1)
                      .padding({ left: 8, right: 8, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictMaxDistanceKm === km ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictMaxDistanceKm = km })
                  }, (km: number) => km.toString())
                }.width('100%')
                Text(this.t('最短持续时间', 'Min duration'))
                  .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
                Row({ space: 7 }) {
                  ForEach([0, 1, 2, 5], (sec: number) => {
                    Text(sec.toString() + ' s')
                      .id('occultation-predict-mindur-' + sec.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictMinDurationSec === sec ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictMinDurationSec === sec ? FontWeight.Medium : FontWeight.Normal)
                      .textAlign(TextAlign.Center).layoutWeight(1)
                      .padding({ left: 8, right: 8, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictMinDurationSec === sec ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictMinDurationSec = sec })
                  }, (sec: number) => sec.toString())
                }.width('100%')
                Text(this.t('最小直径', 'Min diameter'))
                  .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
                Row({ space: 7 }) {
                  ForEach([10, 20, 50, 100], (km: number) => {
                    Text(km.toString() + ' km')
                      .id('occultation-predict-mindia-' + km.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictMinDiameterKm === km ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictMinDiameterKm === km ? FontWeight.Medium : FontWeight.Normal)
                      .textAlign(TextAlign.Center).layoutWeight(1)
                      .padding({ left: 8, right: 8, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictMinDiameterKm === km ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictMinDiameterKm = km })
                  }, (km: number) => km.toString())
                }.width('100%')
                Text(this.t('最小星等下降', 'Min magnitude drop'))
                  .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
                Row({ space: 7 }) {
                  ForEach([0, 0.2, 0.5, 1.0], (dm: number) => {
                    Text(dm.toFixed(1))
                      .id('occultation-predict-mindrop-' + dm.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftPredictMinDropMag === dm ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftPredictMinDropMag === dm ? FontWeight.Medium : FontWeight.Normal)
                      .textAlign(TextAlign.Center).layoutWeight(1)
                      .padding({ left: 8, right: 8, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftPredictMinDropMag === dm ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftPredictMinDropMag = dm })
                  }, (dm: number) => dm.toString())
                }.width('100%')
                TextInput({
                  text: this.draftPredictObjectQuery,
                  placeholder: this.t('编号或名称过滤（如 4 / Vesta，留空为全部）', 'Number or name filter (e.g. 4 / Vesta; empty = all)')
                })
                  .id('occultation-predict-object-query')
                  .width('100%').height(this.ch(38))
                  .fontSize(this.fs(11.5)).fontColor(this.c.text).placeholderColor(this.c.sub)
                  .backgroundColor(this.c.input).borderRadius(UI_RADIUS_CONTROL)
                  .onChange((value: string) => { this.draftPredictObjectQuery = value })
              }.width('100%').alignItems(HorizontalAlign.Start)
            }

            Column({ space: 8 }) {
              Text(this.t('外部预报（可选）', 'External forecast (optional)'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Text(this.t('IOTA/ILOC/Occult4 等规范化 JSON 仅作对照；导入文件保存在用户目录，不联网。',
                'Normalized IOTA/ILOC/Occult4 JSON is for comparison only; imported files stay in the user directory and never use the network.'))
                .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub).width('100%')
              Row({ space: 8 }) {
                Button(this.occultationStore.forecastLoading
                  ? this.t('导入中…', 'Importing…') : this.t('导入预报 JSON', 'Import JSON'),
                  { type: ButtonType.Capsule })
                  .id('occultation-forecast-import')
                  .layoutWeight(1).height(this.ch(36)).padding({ left: 10, right: 10 }).fontSize(this.fs(11.5))
                  .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .enabled(!this.occultationStore.forecastLoading)
                  .onClick(() => { this.host.pickOccultationForecast() })
                if (this.occultationStore.externalCount > 0) {
                  Button(this.t('删除导入数据', 'Delete imported'),
                    { type: ButtonType.Capsule })
                    .id('occultation-forecast-delete')
                    .height(this.ch(36)).padding({ left: 10, right: 10 }).fontSize(this.fs(11.5))
                    .backgroundColor(this.c.errorBg).fontColor(this.c.errorText)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .enabled(!this.occultationStore.forecastLoading)
                    .onClick(() => { this.host.removeImportedForecastData() })
                }
              }.width('100%')
              if (this.occultationStore.externalCount > 0) {
                Text(this.t('当前已导入 ', 'Imported ') + this.occultationStore.externalCount.toString() +
                  this.t(' 条外部预报，可随时删除并回到本机结果。',
                    ' external forecast events; delete them to return to local results.'))
                  .fontSize(this.fs(10)).lineHeight(this.fs(10) * 1.4).fontColor(this.c.sub).width('100%')
              }
              Row({ space: 6 }) {
                Text(this.t('来源', 'Source'))
                  .fontSize(this.fs(10)).fontColor(this.c.sub)
                Text(this.occultationStore.provider.length > 0
                  ? this.occultationStore.provider : this.t('本机计算 / 未导入', 'local / not imported'))
                  .fontSize(this.fs(10)).fontColor(this.c.chipInactiveText).layoutWeight(1)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.id('occultation-forecast-row-source').width('100%').alignItems(VerticalAlign.Center)
              Row({ space: 6 }) {
                Text(this.t('版本', 'Version'))
                  .fontSize(this.fs(10)).fontColor(this.c.sub)
                Text(this.occultationStore.revision.length > 0
                  ? this.occultationStore.revision : '—')
                  .fontSize(this.fs(10)).fontColor(this.c.chipInactiveText).layoutWeight(1)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.id('occultation-forecast-row-version').width('100%').alignItems(VerticalAlign.Center)
            }.width('100%').alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
        .scrollBar(BarState.Auto)

        Row({ space: 10 }) {
          Button(this.t('取消', 'Cancel'), { type: ButtonType.Capsule })
            .id('occultation-forecast-options-cancel')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.chipInactiveText)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.closeOccultationOptions() })
          Button(this.t('应用并重算', 'Apply & recalculate'), { type: ButtonType.Capsule })
            .id('occultation-forecast-options-confirm')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.confirmForecastOptions() })
        }.width('100%').padding({ top: 2 })
      }
      .width('90%')
      .constraintSize({ maxWidth: 460 })
      .padding(16)
      .backgroundColor(this.c.isNight ? '#170E0E' : '#101A28')
      .borderRadius(20)
      .border({ width: 1, color: this.c.border })
      .shadow({ radius: 24, color: 'rgba(0,0,0,0.45)', offsetX: 0, offsetY: 8 })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }

  // ================= 全屏地图与顶层浮层 =================

  @Builder
  mapModalBuilder() {
    CalendarEclipsePetalModal({
      language: this.language,
      observerLat: this.observerLat,
      observerLon: this.observerLon,
      earthMapUri: this.earthMapUri,
      onlineMapAllowed: this.onlineMapAllowed,
      localGlobeAllowed: this.localGlobeAllowed,
      mapDialog: this.mapDialog,
      genericOverlay: this.mapOverlay(),
      genericLayerFlags: this.mapLayerFlags(),
      genericFilters: this.mapFilters(),
      genericFilter: this.occultationStore.mapFilter,
      onProbeGeneric: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
        return this.host.probeOccultationLocalAt(lat, lon)
      },
      onDescribePlace: (lat: number, lon: number): string => this.host.describePlace(lat, lon),
      onSelectGenericEvent: (direction: number): void => { this.host.cycleOccultationEvent(direction) },
      onSetGenericFilter: (filter: string): void => { this.host.setOccultationMapFilter(filter) },
      onToggleGenericLayer: (layer: string): void => { this.host.toggleOccultationMapLayer(layer) },
      onOpenExternalMap: (name: string, lat: number, lon: number): void => {
        this.host.setOccultationMapOpen(false)
        this.host.openExternalMap(name, lat, lon)
      },
      onSimulateGenericAtLocation: (lat: number, lon: number, label: string, targetJd: number): void => {
        this.host.setOccultationMapOpen(false)
        this.simulateAtLocation(lat, lon, label, targetJd)
      },
      onClose: () => { this.host.setOccultationMapOpen(false) }
    })
  }

  @Builder
  overlayCover() {
    if (this.occultationStore.mapOpen) {
      this.mapModalBuilder()
    } else if (this.occultationStore.optionsOpen) {
      if (this.isSatelliteMode()) {
        this.satelliteOptionsSheet()
      } else {
        this.forecastOptionsSheet()
      }
    }
  }

  build() {
    Column({ space: 0 }) {
      if (this.isSatelliteMode()) {
        if (this.occultationStore.extraDetailOpen && !this.occultationStore.optionsOpen &&
          this.selectedSatellite() !== undefined) {
          ForEach(this.satelliteDetailKeys(), (key: string) => {
            this.satelliteDetailView(this.selectedSatellite() as SatelliteTransitItem)
          }, (key: string) => key)
        } else {
          this.satelliteListView()
        }
      } else {
        if (this.occultationStore.extraDetailOpen && !this.occultationStore.optionsOpen &&
          this.selectedForecast() !== undefined) {
          ForEach(this.forecastDetailKeys(), (key: string) => {
            this.forecastDetailView(this.selectedForecast() as OccultationForecastItem)
          }, (key: string) => key)
        } else {
          this.forecastListView()
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .bindContentCover(this.occultationStore.mapOpen || this.occultationStore.optionsOpen, this.overlayCover(), {
      modalTransition: ModalTransition.DEFAULT,
      onDisappear: () => {
        this.host.setOccultationMapOpen(false)
        if (this.occultationStore.optionsOpen) this.host.closeOccultationOptions()
      }
    })
  }
}
