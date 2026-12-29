import {
  SatelliteListItem,
  SatelliteSource,
  SatelliteUpdateSettings,
  SatelliteSourcesResponse,
  SatellitesResponse,
  CatalogHealthEntry
} from '../pages/MainWindowModels'
import { I18n } from '../pages/I18n'
import { StellariumBridgeResponse, SatelliteOemTrackInfo } from '../pages/StellariumTypes'
import { CommandPort } from '../bridge/CommandPort'

// 卫星域 store：持有卫星分组/列表/查询、TLE 源与更新设置、目录健康等状态，
// 由 SatellitesPanel 经 @ObjectLink 观察。桥经 attachPort 注入 CommandPort，本 store 自持
// loadSatelliteSources / loadSatellites。
//
// 所有更新都必须是字段整体赋值：@ObjectLink 只观测字段赋值，观测不到数组原地 push/splice
// 或对象原地改属性。
@Observed
export class SatelliteStore {
  satPanelSection: string = 'main'
  satGroups: string[] = []
  activeSatGroup: string = ''
  satLabels: boolean = true
  satOrbitLines: boolean = true
  // 是否已经用引擎 getSatellites 回包同步过显示标志。冷启动时这些字段只是
  // 默认值，未同步前 setSatelliteFlag 不能按同值短路，否则会漏发真正的引擎命令。
  satFlagsHydrated: boolean = false
  satMarkerLayer: boolean = true
  satStationComplexes: boolean = true
  satHints: boolean = false
  satIconicMode: boolean = false
  satHideInvisible: boolean = false
  satShowDebris: boolean = true
  satCount: number = 0
  satQuery: string = ''
  satItems: SatelliteListItem[] = []
  satOffline: boolean = true
  satObserverIsEarth: boolean = true
  satDateInRange: boolean = true
  satNewestUpdate: string = ''
  satOutdatedCount: number = 0
  satMatchedCount: number = 0
  satCatalogCreator: string = ''
  satCatalogSnapshot: string = ''
  satCatalogSource: string = ''
  satSources: SatelliteSource[] = []
  satUpdateSettings: SatelliteUpdateSettings = {
    updatesEnabled: true, autoAddEnabled: false, autoRemoveEnabled: false,
    autoDisplayEnabled: true, mirrorAccelerationEnabled: true,
    updateFrequencyHours: 2, secondsToUpdate: 0, updateState: 1
  }
  satSourceInput: string = ''
  satSourceTitleInput: string = ''
  // 自定义来源的标题覆盖：URL → 用户标题；仅 UI 展示，经 Preferences 持久化。
  satSourceTitles: Record<string, string> = {}
  satTleFileInput: string = ''
  satOemNoradInput: string = ''
  satOemStatus: string = ''
  satOemImporting: boolean = false
  satOemTracks: SatelliteOemTrackInfo[] = []
  satSourceAddNew: boolean = false
  satSourceStatus: string = ''
  // 来源编辑：-1 表示无；editing 控制保存/新增文案。
  editingSatelliteSourceIndex: number = -1
  satUpdateFrequencyInput: string = '2'
  satelliteListLoading: boolean = false
  satelliteCatalogHealth: CatalogHealthEntry = {}

  // —— loadSatellites 的内部字段 / 定时器 ——
  //   - satelliteListRequestId：加载器请求序号；宿主 CLI 发布点需读取，保持 public 且唯一副本。
  //   - satelliteListElapsedMs：加载耗时，同样由宿主发布点读取，保持 public。
  //   - satelliteFlagMutationId：卫星标志代际，载入回包用它决定是否回写标志；宿主动作
  //     setSatelliteFlag 与 CLI 事件两处写入，保持 public 单一副本。
  //   - satelliteLoadTimer / satelliteLoadIncludeSources：仅本加载器自持，private。
  satelliteListRequestId: number = 0
  satelliteListElapsedMs: number = 0
  satelliteFlagMutationId: number = 0
  private satelliteLoadTimer: number = -1
  private updatePollTimer: number = -1
  private updatePollCount: number = 0
  private observingUpdate: boolean = false
  private panelPollTimer: number = -1
  private panelVisible: boolean = false
  private catalogLoaded: boolean = false
  private satelliteLoadIncludeSources: boolean = false

  // —— 桥注入 ——
  private port: CommandPort | null = null
  // 本加载器无并发抑制需求，seq 预留未用。
  private seq: number = 0
  private onChanged: ((error: string) => void) | null = null
  private onCatalogUpdated: (() => void) | null = null

  // 宿主在 aboutToAppear 注入端口与发布回调；重复注入覆盖旧值（幂等）。
  // onChanged 带 error 形参：发布端据它区分成功（空串）与失败（'satellite query failed'）。
  // onCatalogUpdated 在轨道刷新完成并写入新历元时触发（用于刷新卫星过境通知订阅）。
  attachPort(port: CommandPort, onChanged: (error: string) => void, onCatalogUpdated?: () => void): void {
    this.port = port
    this.onChanged = onChanged
    this.onCatalogUpdated = onCatalogUpdated ?? null
  }

  // 加载器统一守卫：未注入端口时静默跳过（不 crash，也不 import 桥）。
  private ensurePort(): CommandPort | null {
    return this.port
  }

  private notifyChanged(error: string = ''): void {
    if (this.onChanged !== null) {
      this.onChanged(error)
    }
  }

  satelliteSourceTitle(url: string): string {
    return this.satSourceTitles[url] ?? ''
  }

  setSatelliteSourceTitle(url: string, title: string): void {
    const next: Record<string, string> = {}
    for (const key of Object.keys(this.satSourceTitles)) {
      if (key !== url) next[key] = this.satSourceTitles[key]
    }
    const trimmed = title.trim()
    if (trimmed.length > 0) next[url] = trimmed
    this.satSourceTitles = next
  }

  applySatelliteSourceTitlesJson(json: string): void {
    const next: Record<string, string> = {}
    if (json.length > 0) {
      try {
        const raw = JSON.parse(json) as Record<string, Object>
        for (const key of Object.keys(raw)) {
          const value = raw[key]
          if (typeof value === 'string' && value.trim().length > 0) next[key] = value.trim()
        }
      } catch (error) {
        // 缓存损坏时回退到派生标题，不阻塞面板。
      }
    }
    this.satSourceTitles = next
  }

  satelliteSourceTitlesJson(): string {
    return JSON.stringify(this.satSourceTitles)
  }

  // 更新状态文案：禁用 / 更新中 / 错误 / 倒计时（分/时）。
  satelliteUpdateStatusText(): string {
    if (this.satUpdateSettings.lastCheckResult === undefined) return I18n.t('sat_reading_settings')
    if (this.satUpdateSettings.updateState === 0) return I18n.t('sat_updating')
    if (this.satUpdateSettings.updateState === 5) return I18n.t('sat_refresh_partial')
    if (this.satUpdateSettings.updateState === 3 || this.satUpdateSettings.updateState === 4) return I18n.t('sat_update_error')
    if (!this.satUpdateSettings.updatesEnabled) return I18n.t('sat_updates_disabled')
    const seconds = Math.max(0, this.satUpdateSettings.secondsToUpdate)
    if (seconds <= 60) return I18n.t('sat_update_less_minute')
    if (seconds < 3600) return I18n.t('sat_update_minutes').replace('{0}', Math.floor(seconds / 60).toString())
    return I18n.t('sat_update_hours').replace('{0}', Math.floor(seconds / 3600).toString())
  }

  lastCheckResultText(): string {
    const state = this.satUpdateSettings.lastCheckResult ?? -1
    if (state < 0) return I18n.t('sat_not_checked')
    return I18n.t(state === 5 ? 'sat_refresh_partial' : state === 2 ? 'sat_refresh_complete' :
      state === 1 ? 'sat_refresh_unchanged' : 'sat_refresh_retained')
  }

  mirrorStatusText(): string {
    const stale = this.satUpdateSettings.mirrorStaleSources?.length ?? 0
    const unavailable = this.satUpdateSettings.mirrorUnavailableSources?.length ?? 0
    if (stale + unavailable === 0 && this.satUpdateSettings.mirrorStatus === 'fresh') {
      return I18n.t('sat_mirror_verified')
    }
    return I18n.t('sat_mirror_partial').replace('{0}', stale.toString()).replace('{1}', unavailable.toString())
  }

  observePanel(visible: boolean): void {
    this.panelVisible = visible
    if (this.panelPollTimer >= 0) clearInterval(this.panelPollTimer)
    this.panelPollTimer = -1
    if (visible) {
      this.loadSatelliteSources()
      this.loadSatelliteOems()
      this.panelPollTimer = setInterval(() => {
        this.loadSatelliteSources()
        if (!this.catalogLoaded && !this.satelliteListLoading) this.loadSatellites()
      }, 5000)
    } else {
      if (this.updatePollTimer >= 0) clearTimeout(this.updatePollTimer)
      this.updatePollTimer = -1
      this.updatePollCount = 0
    }
  }

  // 卫星面板「数据源」：桥拉取 TLE 源列表与更新设置。
  // 已启用的来源数量（“自动加入新卫星”为真的条目）。
  satSourceEnabledCount(): number {
    let n = 0
    for (let i = 0; i < this.satSources.length; i++) {
      if (this.satSources[i].addNew) n++
    }
    return n
  }

  // 本地导入 TLE 或手动更新完成后主动通知宿主刷新天象日历、桌面过境卡片与通知订阅。
  notifyCatalogUpdated(): void {
    if (this.onCatalogUpdated !== null) {
      this.onCatalogUpdated()
    }
  }

  loadSatelliteOems(): void {
    const port = this.ensurePort()
    if (port === null) {
      return
    }
    port.requestWhenReady('listSatelliteOems', '', (r: StellariumBridgeResponse) => {
      if (r.ok === true && r.oemTracks !== undefined) {
        this.satOemTracks = r.oemTracks
      }
    })
  }

  loadSatelliteSources(): void {
    const port = this.ensurePort()
    if (port === null) {
      return
    }
    port.requestWhenReady('getSatelliteSources', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) { this.notifyChanged(r.error ?? 'satellite query failed'); return }
      const response = r as SatelliteSourcesResponse
      if (this.satSourceStatus === 'pending') this.satSourceStatus = ''
      this.satSources = response.sources ?? []
      if (response.settings) {
        const completedChanged = (response.settings.lastCheckedAt ?? '') !== (this.satUpdateSettings.lastCheckedAt ?? '')
        if (this.satUpdateSettings.updateFrequencyHours !== response.settings.updateFrequencyHours) {
          this.satUpdateFrequencyInput = response.settings.updateFrequencyHours.toString()
        }
        this.satUpdateSettings = response.settings
        if (response.settings.updateState === 0) {
          this.observingUpdate = true
          // 即使用户在更新期间离开卫星面板前往天象日历，也继续轮询至本次更新完成，确保过境卡片自动刷新。
          if ((this.panelVisible || this.observingUpdate) && this.updatePollTimer < 0 && this.updatePollCount < 90) {
            this.updatePollCount++
            this.updatePollTimer = setTimeout(() => {
              this.updatePollTimer = -1
              this.loadSatelliteSources()
            }, 1000)
          }
        } else {
          if (this.updatePollTimer >= 0) clearTimeout(this.updatePollTimer)
          this.updatePollTimer = -1
          this.updatePollCount = 0
          if (this.observingUpdate || completedChanged) {
            const wasObserving = this.observingUpdate
            this.observingUpdate = false
            this.satSourceStatus = this.lastCheckResultText()
            this.loadSatellites()
            if (this.onCatalogUpdated !== null &&
              (response.settings.updateState === 2 || response.settings.updateState === 5 ||
                (wasObserving && response.settings.updateState === 1))) {
              this.onCatalogUpdated()
            }
          }
        }
      }
      this.notifyChanged()
    })
  }

  // 卫星列表加载：requestId / flagMutationId 抑制过期回包，includeSources 合并同批请求，
  // 90ms 去抖合并连续触发；定时器 0/100/15 重试。
  loadSatellites(includeSources: boolean = false, immediate: boolean = false): void {
    const port = this.ensurePort()
    if (port === null) {
      return
    }
    const requestId = ++this.satelliteListRequestId
    const flagMutationId = this.satelliteFlagMutationId
    const startedAt = Date.now()
    this.satelliteListLoading = true
    this.notifyChanged()
    this.satelliteLoadIncludeSources = this.satelliteLoadIncludeSources || includeSources
    if (this.satelliteLoadTimer >= 0) {
      clearTimeout(this.satelliteLoadTimer)
      this.satelliteLoadTimer = -1
    }
    const run = (): void => {
      this.satelliteLoadTimer = -1
      const includeSourcesForRequest = this.satelliteLoadIncludeSources
      this.satelliteLoadIncludeSources = false
      const payload = this.activeSatGroup + '|' + this.satQuery + '|40'
      this.satelliteListLoading = true
      port.requestWhenReady('getSatellites', payload, (r: StellariumBridgeResponse) => {
        if (requestId !== this.satelliteListRequestId) return
        this.satelliteListLoading = false
        const resp = r as SatellitesResponse
        const s = resp.satellites
        if (!s) { this.notifyChanged('satellite query failed'); return }
        this.catalogLoaded = true
        if (this.satSourceStatus === 'pending') this.satSourceStatus = ''
        if (this.satGroups.join('|') !== s.groups.join('|')) this.satGroups = s.groups
        if (flagMutationId === this.satelliteFlagMutationId) {
          this.satLabels = s.labels
          this.satOrbitLines = s.orbitLines
          this.satMarkerLayer = s.markerLayer !== false
          this.satStationComplexes = s.stationComplexes !== false
          this.satHints = s.hints
          this.satIconicMode = s.iconicMode
          this.satHideInvisible = s.hideInvisible
          this.satShowDebris = s.showDebris !== false
          this.satFlagsHydrated = true
        }
        this.satCount = s.count
        this.satOffline = s.offline
        this.satObserverIsEarth = s.observerIsEarth
        this.satDateInRange = s.dateInRange
        this.satNewestUpdate = s.newestUpdate
        this.satOutdatedCount = s.outdatedCount
        this.satMatchedCount = s.matchedCount
        this.satCatalogCreator = s.catalogCreator ?? ''
        this.satCatalogSnapshot = s.catalogSnapshot ?? ''
        this.satCatalogSource = s.catalogSource ?? ''
        this.satItems = s.items
        this.satelliteListElapsedMs = Date.now() - startedAt
        this.notifyChanged()
        if (includeSourcesForRequest) this.loadSatelliteSources()
      }, () => {
        if (requestId === this.satelliteListRequestId) {
          this.satelliteListLoading = false
          this.notifyChanged('satellite query failed')
        }
      }, 0, 100, 15)
    }
    if (immediate) run()
    else this.satelliteLoadTimer = setTimeout(run, 90)
  }

  // —— 卫星倒计时（用户主动设置并开启）——
  // 目标由用户选（国际空间站 / 铱星闪光），总时长由用户用 −/＋ 设定，
  // 点「开始」后才走秒级倒计时；这是 TIMER 语义：用户设置、端侧创建与更新。
  countdownTarget: string = 'ISS'
  countdownTotalSeconds: number = 300
  countdownRemainingSeconds: number = 300
  countdownRunning: boolean = false
}
