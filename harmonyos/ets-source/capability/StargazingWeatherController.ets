import { LayerViewStore } from '../state/LayerViewStore'
import { NwDayData, NwScoreResult, nwScoreBestTonight } from '../common/derive/nightWindowScore'

export interface NightWindowWxFetchResult {
  ok: boolean
  day: NwDayData | null
  stale: boolean
  degraded: string
}

export interface NightWindowWxPort {
  isConfigured(): boolean
  fetchWx(lat: number, lon: number, force?: boolean): Promise<NightWindowWxFetchResult>
}

export interface ViirsBortleSampler {
  isReady(): boolean
  bortleInt(lat: number, lon: number): number
}

export interface StargazingWeatherHooks {
  isOnlineAllowed: () => boolean
  isEarthObserver: () => boolean
  onDebugLog?: (msg: string) => void
}

const REFRESH_TTL_MS: number = 10 * 60 * 1000
const MIN_MOVE_DEG: number = 0.08 // ~9km，避免微幅漂移反复拉取天气

// 在线观星指数控制器（与「今夜星」严格同源）：
// - 隐私同意且处于地球观测时，拉取 https://skyinstrument.cn/nw/v1/wx；
// - 结合 NASA VIIRS 实测 Bortle，调用 nwScoreBestTonight 计算与今夜星完全一致的总分/天气分/天空分/云量/最佳窗口；
// - 离线、无凭证、切外星或未同意联网时自动清除在线态，界面无缝回落离线 VIIRS 暗空评分。
export class StargazingWeatherController {
  private weatherPort: NightWindowWxPort
  private viirsSampler: ViirsBortleSampler
  private layerViewStore: LayerViewStore
  private hooks: StargazingWeatherHooks
  private seq: number = 0
  private lastFetchAt: number = 0
  private lastLat: number = Number.NaN
  private lastLon: number = Number.NaN
  private lastDay: NwDayData | null = null
  private lastStale: boolean = false

  constructor(
    weatherPort: NightWindowWxPort,
    viirsSampler: ViirsBortleSampler,
    layerViewStore: LayerViewStore,
    hooks: StargazingWeatherHooks
  ) {
    this.weatherPort = weatherPort
    this.viirsSampler = viirsSampler
    this.layerViewStore = layerViewStore
    this.hooks = hooks
  }

  clearOnlineScore(): void {
    this.seq += 1
    this.lastDay = null
    this.layerViewStore.onlineScoreAvailable = false
    this.layerViewStore.onlineScoreLoading = false
    this.layerViewStore.onlineScoreTotal = -1
    this.layerViewStore.onlineScoreWeather = -1
    this.layerViewStore.onlineScoreSky = -1
    this.layerViewStore.onlineCloudPct = -1
    this.layerViewStore.onlineBestWindow = ''
    this.layerViewStore.onlineTargetName = ''
    this.layerViewStore.onlineLimitFactor = ''
    this.layerViewStore.onlineScoreStale = false
  }

  private resolveBortle(lat: number, lon: number): number {
    if (this.viirsSampler.isReady()) {
      return Math.max(1, Math.min(9, this.viirsSampler.bortleInt(lat, lon)))
    }
    if (this.layerViewStore.viirsBortleFloat >= 1 && this.layerViewStore.viirsBortleFloat <= 9.5) {
      return Math.max(1, Math.min(9, Math.round(this.layerViewStore.viirsBortleFloat)))
    }
    return Math.max(1, Math.min(9, Math.round(this.layerViewStore.estimatedBortle)))
  }

  private applyScore(day: NwDayData, lat: number, lon: number, stale: boolean): void {
    const bortle = this.resolveBortle(lat, lon)
    const r: NwScoreResult = nwScoreBestTonight(day, lat, lon, bortle)
    this.layerViewStore.onlineScoreAvailable = true
    this.layerViewStore.onlineScoreLoading = false
    this.layerViewStore.onlineScoreTotal = r.total
    this.layerViewStore.onlineScoreWeather = r.weather
    this.layerViewStore.onlineScoreSky = r.sky
    this.layerViewStore.onlineCloudPct = r.cloudPct
    this.layerViewStore.onlineBestWindow = r.windowText
    this.layerViewStore.onlineTargetName = r.targetNameZh
    this.layerViewStore.onlineLimitFactor = r.limitZh
    this.layerViewStore.onlineScoreStale = stale
    if (this.hooks.onDebugLog !== undefined) {
      this.hooks.onDebugLog(
        `[nw-wx] score total=${r.total} weather=${r.weather} sky=${r.sky} cloud=${r.cloudPct}% bortle=B${bortle} win=${r.windowText} target=${r.targetNameZh}`
      )
    }
  }

  // VIIRS 栅格异步解码完成后，若已拿到天气数据则立即按实测 VIIRS Bortle 重算（零额外网络请求）。
  recomputeFromCache(): void {
    if (!this.hooks.isEarthObserver()) {
      this.clearOnlineScore()
      return
    }
    if (this.lastDay !== null && Number.isFinite(this.lastLat) && Number.isFinite(this.lastLon)) {
      this.applyScore(this.lastDay, this.lastLat, this.lastLon, this.lastStale)
    }
  }

  async refreshForLocation(lat: number, lon: number, force: boolean = false): Promise<boolean> {
    if (!this.hooks.isEarthObserver()) {
      this.clearOnlineScore()
      return false
    }
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return false
    if (!this.hooks.isOnlineAllowed() || !this.weatherPort.isConfigured()) {
      if (!this.hooks.isOnlineAllowed()) this.clearOnlineScore()
      return false
    }
    const now = Date.now()
    const moved = !Number.isFinite(this.lastLat) || !Number.isFinite(this.lastLon)
      || Math.abs(lat - this.lastLat) >= MIN_MOVE_DEG
      || Math.abs(lon - this.lastLon) >= MIN_MOVE_DEG
    if (!force && !moved && this.lastDay !== null && (now - this.lastFetchAt) < REFRESH_TTL_MS) {
      // 坐标几乎未变且缓存新鲜：仅确保 Bortle 最新即可
      this.applyScore(this.lastDay, lat, lon, this.lastStale)
      return true
    }

    const reqSeq = ++this.seq
    this.layerViewStore.onlineScoreLoading = true
    try {
      const outcome = await this.weatherPort.fetchWx(lat, lon, force)
      if (reqSeq !== this.seq) return false
      if (!this.hooks.isEarthObserver() || !this.hooks.isOnlineAllowed()) {
        this.clearOnlineScore()
        return false
      }
      if (!outcome.ok || outcome.day === null) {
        this.layerViewStore.onlineScoreLoading = false
        if (moved) {
          // 切到远方新地点且无网时，清除旧地点在线分，回落新地点的离线 VIIRS 暗空评分。
          this.clearOnlineScore()
        }
        return false
      }
      this.lastLat = lat
      this.lastLon = lon
      this.lastFetchAt = Date.now()
      this.lastDay = outcome.day
      this.lastStale = outcome.stale
      this.applyScore(outcome.day, lat, lon, outcome.stale)
      return true
    } catch (_err) {
      if (reqSeq === this.seq) {
        this.layerViewStore.onlineScoreLoading = false
      }
      return false
    }
  }
}
