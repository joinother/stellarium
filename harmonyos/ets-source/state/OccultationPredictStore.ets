// 掩星计算（tab 11 / occultationCalc）与共享掩凌事件交互状态 store。
// 从 AstroStore 抽离的掩星预报数据、导入元数据、筛选/选中/详情/选项弹窗与统一地图图层开关；
// 卫星凌掩页复用这里的共享交互字段（detailOpen/optionsOpen/mapFilter/mapLayer*）。
// 只保留数据与纯派生；桥调用、请求序号与取消由 OccultationPredictController 持有。
import { OccultationForecastItem, OccultationForecastLocalResult } from '../pages/StellariumTypes'
import { OccultationOcculter, OccultationTargetType } from '../common/derive/occultationTaxonomy'

@Observed
export class OccultationPredictStore {
  forecastData: Array<OccultationForecastItem> = []
  forecastLoaded: boolean = false
  forecastLoading: boolean = false
  forecastError: string = ''
  revision: string = ''
  provider: string = ''
  product: string = ''
  license: string = ''
  attribution: string = ''
  updatedAt: string = ''
  importSummary: string = ''
  externalCount: number = 0
  selectedId: string = ''
  kindFilter: string = 'all'
  localResult: OccultationForecastLocalResult | undefined = undefined
  localLoading: boolean = false
  localError: string = ''
  localVisibleOnly: boolean = false

  // —— 本机掩星预报（月掩星 / 行星掩星 / 小行星掩星）——
  localData: Array<OccultationForecastItem> = []
  localLoaded: boolean = false
  useLocalResults: boolean = false
  // 规范 predictor kind（如 lunar-occultation / planet-star-occultation），
  // 由 occulter + targetType 派生；保留字段名兼容旧 CLI/状态回读。
  predictKind: string = 'lunar-occultation'
  predictOcculter: OccultationOcculter = 'moon'
  predictTargetType: OccultationTargetType = 'star'
  predictMoonTargetType: OccultationTargetType = 'star'
  predictPlanetTargetType: OccultationTargetType = 'satellite'
  predictRunning: boolean = false
  predictProgress: number = 0
  predictTotal: number = 0
  predictError: string = ''
  predictDays: number = 30
  predictUnit: string = 'days'
  predictObjectQuery: string = ''
  predictMagLimit: number = 10.0
  predictMinAltitudeDeg: number = 10
  predictMaxSunAltitudeDeg: number = -6
  predictMaxDistanceKm: number = 300
  predictMinDurationSec: number = 0
  predictMinDiameterKm: number = 0
  predictMinDropMag: number = 0
  dataIndexAvailable: boolean = false
  dataIndexCount: number = 0
  dataIndexMagLimit: number = 0
  dataIndexVersion: string = ''
  dataIndexSha256: string = ''
  dataIndexLicense: string = ''
  dataIndexAttribution: string = ''
  dataIndexError: string = ''
  asteroidPackAvailable: boolean = false
  asteroidPackCount: number = 0
  asteroidPackKnownDiameterCount: number = 0
  asteroidPackEstimatedDiameterCount: number = 0
  asteroidPackVersion: string = ''
  asteroidPackSha256: string = ''
  asteroidPackEpochJdMin: number = 0
  asteroidPackEpochJdMax: number = 0
  asteroidPackCoverageFromJd: number = 0
  asteroidPackCoverageToJd: number = 0
  asteroidPackLicense: string = ''
  asteroidPackAttribution: string = ''
  asteroidPackError: string = ''
  planetStarIndexAvailable: boolean = false
  planetStarIndexCount: number = 0
  planetStarIndexMagLimit: number = 0
  planetStarIndexVersion: string = ''
  planetStarIndexSha256: string = ''
  planetStarIndexLicense: string = ''
  planetStarIndexAttribution: string = ''
  planetStarIndexError: string = ''

  // 共享事件交互状态（列表→详情、弹窗筛选器、统一事件全屏地图）。
  extraDetailOpen: boolean = false
  optionsOpen: boolean = false
  mapOpen: boolean = false
  mapFilter: string = 'all'
  mapLayerCenterlines: boolean = true
  mapLayerBounds: boolean = true
  mapLayerUncertainty: boolean = true
  mapLayerDayNight: boolean = true

  filtered(): Array<OccultationForecastItem> {
    const base = this.useLocalResults ? this.localData : this.forecastData
    const filter = this.kindFilter
    const localOnly = this.localVisibleOnly
    if ((filter.length === 0 || filter === 'all') && !localOnly) return base
    return base.filter((item: OccultationForecastItem) =>
      (filter.length === 0 || filter === 'all' || item.kind === filter) &&
      (!localOnly || item.localVisible === true))
  }

  resetForObserverChange(): void {
    this.kindFilter = 'all'
    this.extraDetailOpen = false
    this.optionsOpen = false
    this.mapOpen = false
    this.localResult = undefined
    this.localError = ''
    this.localLoading = false
    this.localData = []
    this.localLoaded = false
    this.useLocalResults = false
    this.predictRunning = false
    this.predictProgress = 0
    this.predictTotal = 0
    this.predictError = ''
  }
}
