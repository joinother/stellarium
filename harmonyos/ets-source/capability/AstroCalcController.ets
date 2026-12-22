// 天文计算（astro）行为控制器：负责 RTS/星历/高度曲线/可观测日历/食相/月相/季节等
// 全部桥加载（load* / reload* / mark* / cancel* / loadAstroTab）、
// 计算面板的日期与行跳转、目标选择器路由、标签切换动画编排、上下文轮询、行星位置刷新、
// 大气参数写回与当前页 CSV 导出。
// 依赖 CommandPort、FileExportPort（picker/fileIo）、AstroStore / EphemerisStore / WutStore /
// SearchStore；DatePicker、animateTo、Scroller、壳层路由与保留宿主方法经 AstroCalcHostHooks 回注。
// 定时器 astroContextTimer 由控制器自持；纯格式化工具（fmtDateTime/fmtClock/fmtEphemerisDate/fmtNum）
// 留此供本控制器与 AstroHostHooks.fmtDateTime 复用同一实现。
import hilog from '@ohos.hilog'
import { StellariumBridgeResponse, EphemerisRow, RtsCalendarDay, ObservabilityDay, PhenomenonItem, WutTarget, MoonPhaseItem, SeasonEvent, PlanetPosition, TonightEvents, AstroCalcContext, AltAzPoint, AnnualElevationPoint, LunarElongationPoint, PlanetTimeSeriesPoint, PlanetPairDistancePoint, PlanetCalcItem, EclipseItem, PlanetaryTransitItem, PlanetaryTransitLocalResult, OccultationGenericProbe, HeliocentricPosition, CelestialPosition } from '../pages/StellariumTypes'
import { CommandPort } from '../bridge/CommandPort'
import { FileExportPort, MediaSaveResult } from '../bridge/MediaPort'
import { EphemerisOptions, RtsCalendarOptions, EclipseOptions, PhenomenaOptions, HeliocentricPositionOptions, CelestialPositionOptions } from '../pages/MainWindowModels'
import { AstroStore } from '../state/AstroStore'
import { mapSceneController } from './MapSceneController'
import { EphemerisStore } from '../state/EphemerisStore'
import { WutStore } from '../state/WutStore'
import { SearchStore } from '../state/SearchStore'
import { astroGroupForTab, currentSystemJD, dateToJD, planetPairBodyName } from '../common/derive/astro'
import { astroPageForTab } from '../common/derive/astroHub'
import { planetZh } from '../common/derive/labels'
import { BehaviorHostHooks } from './ControllerHooks'
import { CalendarEclipseMapData } from '../state/AstronomyCalendarEvent'
import { OccultationViewRequest, occultationViewFromEclipse, occultationViewFromPlanetaryTransit } from '../common/derive/occultationView'
import { occultationEventFromEclipse, occultationEventFromPlanetaryTransit } from '../common/derive/occultationEvents'
import { occultationContactsForTransit } from '../common/derive/occultationContacts'
import { planetaryTransitLocalLines } from '../common/derive/occultationFormat'
import { AstroWorkerCoordinator } from './AstroWorkerCoordinator'

interface SolarEclipseMapResponse extends StellariumBridgeResponse {
  eclipseMap?: CalendarEclipseMapData
}

interface AstroProgressResponse extends StellariumBridgeResponse {
  total?: number
}

// 宿主 → 控制器回注：UI（DatePicker / animateTo / Scroller）、壳层路由与保留宿主方法。
export interface AstroCalcHostHooks extends BehaviorHostHooks {
  // 保留的 CLI 发布点（宿主 publishAstroPanelState，写 AppStorage）。
  publishAstroPanelState(): void
  // 天文面板是否处于前台上下文（applicationInForeground && activePanel==='astro' && panelVisible）。
  astroPanelContextActive(): boolean
  // 天文面板是否在屏（panelVisible && activePanel==='astro'，供 tab 过渡判定）。
  astroPanelOnScreen(): boolean
  // 标签切换后把天文面板滚回顶部（宿主 astroPanelScroller.scrollTo）。
  scrollAstroPanelToTop(): void
  // tab 切换完成后的持久化（宿主 saveAppSettings）。
  saveAppSettings(): void
  // 标签切换两段动画（宿主 getUIContext().animateTo；curve 由宿主按原调用点固定）。
  animateAstroIn(durationMs: number, onFinish: () => void, action: () => void): void
  animateAstroOut(durationMs: number, onFinish: () => void, action: () => void): void
  // 「指定日期」DatePickerDialog（宿主 getUIContext().showDatePickerDialog；控制器不触碰 UI）。
  showDatePicker(selected: Date, onAccept: (year: number | undefined, month: number | undefined, day: number | undefined) => void): void
  // WUT 目标跳转的选中放置（宿主保留方法 applySelectedObject，SelectionService 族）。
  applySelectedObject(result: StellariumBridgeResponse, fromRefresh: boolean, placement: string, userReselect: boolean): void
  // 目标选择器路由到搜索面板（壳层路由，保留宿主）。
  setPanel(panel: string): void
  // 大气参数回包写入 AtmosphereStore（保留宿主实现，与 TimeStore 共用）。
  applyAtmosphereResponse(result: StellariumBridgeResponse): void
  // 桥加载器不能直接读取的宿主量：选中天体与日心位置几何布局。
  hasSelectedObject(): boolean
  selectedObjectName(): string
  hecLayoutPositions(positions: Array<HeliocentricPosition>): Array<HeliocentricPosition>
  // 平滑前往目标时刻（宿主 TimeTransitionController）；onFinished 在到达后回调。
  animateTimeToJd(targetJd: number, label: string, onFinished?: () => void): void
  // 统一事件查看入口：所有事件类型均生成 OccultationViewRequest 交给宿主执行。
  executeOccultationView(request: OccultationViewRequest): void
  // 年历加载完成后刷新桌面卡片快照（宿主 AstronomyCardService.publishAstronomyCard）。
  persistAlmanacCardSnapshot(): void
  // 切片 2：卫星凌掩 / 掩星计算控制器委托（AstroCalcController 只保留工具路由与页签缓存协调）。
  loadSatelliteTransits(): void
  loadOccultationForecasts(): void
  hasSatelliteTransitData(): boolean
  hasOccultationForecastData(): boolean
  satelliteTransitCacheKey(): string
  occultationForecastCacheKey(): string
  cancelOccultationToolLoads(): void
  resetOccultationToolStores(): void
  currentLanguage?: () => string
  workerCoordinator?: AstroWorkerCoordinator
}

const WORKER_FG_ECLIPSES: string = 'astro-eclipses'
const WORKER_FG_PLANETARY_TRANSITS: string = 'astro-planetary-transits'
const WORKER_FG_ECLIPSE_MAP: string = 'astro-eclipse-map'

export class AstroCalcController {
  private port: CommandPort
  private media: FileExportPort
  private astroStore: AstroStore
  private ephemerisStore: EphemerisStore
  private wutStore: WutStore
  private searchStore: SearchStore
  private hooks: AstroCalcHostHooks
  // 草稿/瞬时字段随控制器，不入 @Observed store。
  private astroTransitionId: number = 0
  private astroRequestedTab: number = -1
  private planetPositionsRequestSequence: number = 0
  private graphTargetPickerActive: boolean = false
  private rtsTargetPickerActive: boolean = false
  private ephemerisTargetPickerActive: boolean = false
  private astroContextTimer: number = 0
  // —— 桥加载器的请求序号 / 代际 ——
  private rtsRequestSequence: number = 0
  private rtsCalendarLoadSequence: number = 0
  private ephemerisLoadSequence: number = 0
  private planetCalcRequestSequence: number = 0
  private planetPairDistanceRequestSequence: number = 0
  private graphLoadSequence: number = 0
  private activeGraphCommand: string = ''
  private eclipseLoadSequence: number = 0
  private eclipseCache: Map<number, Array<EclipseItem>> = new Map()
  private eclipseCacheKeys: Map<number, string> = new Map()
  private eclipseCacheNotes: Map<number, string> = new Map()
  private eclipseMapCache: Map<string, CalendarEclipseMapData> = new Map()
  private eclipseMapLoadSequence: number = 0
  private planetaryTransitRequestSequence: number = 0
  private planetaryTransitJobYears: number = -1
  private phenomenaRequestSequence: number = 0
  private almanacRequestSequence: number = 0
  private hecPositionsRequestSequence: number = 0
  private celestialPositionsRequestSequence: number = 0
  private moonPhaseRequestSequence: number = 0
  private moonPhaseLoadingDays: number = 0
  private astroContextRequestSequence: number = 0
  private astroContextRequestPending: boolean = false
  // 按页签与参数/上下文桶缓存结果，切回已算过的页签时 0ms 秒开，避免重复全量计算。
  private tabResultCacheKeys: Map<number, string> = new Map()

  constructor(
    port: CommandPort,
    media: FileExportPort,
    astroStore: AstroStore,
    ephemerisStore: EphemerisStore,
    wutStore: WutStore,
    searchStore: SearchStore,
    hooks: AstroCalcHostHooks
  ) {
    this.port = port
    this.media = media
    this.astroStore = astroStore
    this.ephemerisStore = ephemerisStore
    this.wutStore = wutStore
    this.searchStore = searchStore
    this.hooks = hooks
  }

  // —— 宿主读取的控制器状态：astroRequestedTab / astroTransitionId 随控制器 ——
  requestedAstroTab(): number {
    return this.astroRequestedTab
  }

  astroTransitionSerial(): number {
    return this.astroTransitionId
  }

  graphPickerActive(): boolean {
    return this.graphTargetPickerActive
  }

  rtsPickerActive(): boolean {
    return this.rtsTargetPickerActive
  }

  ephemerisPickerActive(): boolean {
    return this.ephemerisTargetPickerActive
  }

  // 搜索面板回跳后清除三个目标选择器标志（同一时刻至多一真）。
  clearTargetPickerFlags(): void {
    this.graphTargetPickerActive = false
    this.rtsTargetPickerActive = false
    this.ephemerisTargetPickerActive = false
  }

  // RTS 事件跳转到对应 JD。
  jumpToRts(key: string): void {
    const jd = this.astroStore.rtsData.get(key) ?? '0'
    if (parseFloat(jd) <= 0) {
      this.hooks.flashHint('该天体在当前位置没有这个事件。')
      return
    }
    this.port.requestInteractive('setJD', jd, (r: StellariumBridgeResponse) => {
      if (r.ok === true) this.hooks.refreshState()
    })
  }

  // RTS 日历行跳转（取 transit/rise/set 中首个有效 JD）。
  jumpToRtsCalendar(day: RtsCalendarDay): void {
    const jd = day.transitJD ?? day.riseJD ?? day.setJD ?? 0
    if (jd <= 0) return
    this.hooks.animateTimeToJd(jd, '升中天落时刻', () => { this.hooks.refreshState() })
  }

  // RTS 日历「指定日期」DatePickerDialog。
  chooseRtsCalendarStartDate(): void {
    this.hooks.showDatePicker(
      new Date(this.astroStore.rtsCalendarStartYear, this.astroStore.rtsCalendarStartMonth - 1, this.astroStore.rtsCalendarStartDay),
      (year: number | undefined, month: number | undefined, day: number | undefined): void => {
        if (year !== undefined) this.astroStore.rtsCalendarStartYear = year
        if (month !== undefined) this.astroStore.rtsCalendarStartMonth = month + 1
        if (day !== undefined) this.astroStore.rtsCalendarStartDay = day
        this.astroStore.rtsCalendarStartOffsetDays = -1
        this.markRtsCalendarForRegeneration()
      })
  }

  // 星历「指定日期」DatePickerDialog。
  chooseEphemerisStartDate(): void {
    this.hooks.showDatePicker(
      new Date(this.ephemerisStore.ephemerisStartYear, this.ephemerisStore.ephemerisStartMonth - 1, this.ephemerisStore.ephemerisStartDay),
      (year: number | undefined, month: number | undefined, day: number | undefined): void => {
        if (year !== undefined) this.ephemerisStore.ephemerisStartYear = year
        if (month !== undefined) this.ephemerisStore.ephemerisStartMonth = month + 1
        if (day !== undefined) this.ephemerisStore.ephemerisStartDay = day
        this.astroStore.ephemerisStartOffsetDays = -1
        this.loadEphemeris()
      })
  }

  // 星历行跳转并重载星历。
  jumpToEphemerisRow(row: EphemerisRow): void {
    if (row.jd === undefined || row.jd <= 0) return
    this.hooks.animateTimeToJd(row.jd, '星历时刻', () => {
      this.hooks.refreshState()
      this.loadEphemeris()
    })
  }

  // 高度曲线「指定日期」DatePickerDialog。
  chooseGraphStartDate(): void {
    this.hooks.showDatePicker(
      new Date(this.astroStore.graphStartYear, this.astroStore.graphStartMonth - 1, this.astroStore.graphStartDay),
      (year: number | undefined, month: number | undefined, day: number | undefined): void => {
        if (year !== undefined) this.astroStore.graphStartYear = year
        if (month !== undefined) this.astroStore.graphStartMonth = month + 1
        if (day !== undefined) this.astroStore.graphStartDay = day
        this.astroStore.graphStartOffsetDays = -1
        this.reloadCurrentGraph()
      })
  }

  // 按当前图形模式重载对应曲线。
  reloadCurrentGraph(): void {
    if (this.astroStore.graphMode === 2) this.loadAnnualElevation()
    else if (this.astroStore.graphMode === 3) this.loadObservabilityCalendar()
    else if (this.astroStore.graphMode === 4) this.loadLunarElongation()
    else if (this.astroStore.graphMode === 5) this.loadPlanetTimeSeries()
    else this.loadAltAzCurve()
  }

  // 进入搜索面板选择高度曲线目标。
  openGraphTargetPicker(): void {
    this.graphTargetPickerActive = true
    this.searchStore.searchText = ''
    this.searchStore.searchSuggestions = []
    this.searchStore.loadCategoryObjects('planet')
    this.hooks.setPanel('search')
  }

  // 进入搜索面板选择 RTS 目标。
  openRtsTargetPicker(): void {
    this.rtsTargetPickerActive = true
    this.searchStore.searchText = ''
    this.searchStore.searchSuggestions = []
    this.searchStore.loadCategoryObjects('planet')
    this.hooks.setPanel('search')
  }

  // 进入搜索面板选择星历目标。
  openEphemerisTargetPicker(): void {
    this.ephemerisTargetPickerActive = true
    this.searchStore.searchText = ''
    this.searchStore.searchSuggestions = []
    this.searchStore.loadCategoryObjects('planet')
    this.hooks.setPanel('search')
  }

  // 可观测日历最佳日跳转。
  jumpToObservabilityDay(day: ObservabilityDay): void {
    if (day.bestJD === undefined || day.bestJD <= 0) return
    this.hooks.animateTimeToJd(day.bestJD, '最佳观测时刻', () => { this.hooks.refreshState() })
  }

  // 食相「指定日期」DatePickerDialog。
  chooseEclipseStartDate(): void {
    this.hooks.showDatePicker(
      new Date(this.astroStore.eclipseStartYear, this.astroStore.eclipseStartMonth - 1, this.astroStore.eclipseStartDay),
      (year: number | undefined, month: number | undefined, day: number | undefined): void => {
        if (year !== undefined) this.astroStore.eclipseStartYear = year
        if (month !== undefined) this.astroStore.eclipseStartMonth = month + 1
        if (day !== undefined) this.astroStore.eclipseStartDay = day
        this.astroStore.eclipseStartOffsetDays = -1
        this.reloadEclipses()
      })
  }

  // 天象行跳转。
  jumpToPhenomenon(item: PhenomenonItem): void {
    if (item.jd === undefined || item.jd <= 0) return
    this.hooks.animateTimeToJd(item.jd, '天象时刻', () => { this.hooks.refreshState() })
  }

  // 今晚观测目标行跳转 + 选中并居中。
  jumpToWutTarget(target: WutTarget): void {
    if (target.jd === undefined || target.jd <= 0 || target.englishName === undefined) return
    const targetName = target.englishName
    this.hooks.animateTimeToJd(target.jd, '最佳观测时刻', () => {
      // Selecting is not centring. searchObject only marks the target; the
      // engine's own handler never moves the view, so this row button looked
      // dead. Run the same post-selection placement the global search uses -
      // applySelectedObject with placement 'center' - so the row centres like
      // every other entry point.
      this.port.requestInteractive('searchObject', targetName, (selectResult: StellariumBridgeResponse) => {
        if (selectResult.found !== true) { return }
        this.hooks.applySelectedObject(selectResult, false, 'center', true)
      })
    })
  }

  // 大气参数写回（回包交给保留宿主实现 applyAtmosphereResponse）。
  applyAtmosphere(pressure: number, temperature: number, extinction: number): void {
    const payload = JSON.stringify({ pressure: pressure, temperature: temperature, extinction: extinction })
    hilog.info(0x0000, 'StellariumArkUI',
      '[atmo] request p=%{public}s t=%{public}s e=%{public}s',
      pressure.toFixed(1), temperature.toFixed(1), extinction.toFixed(2))
    // setAtmosphereParams runs on the native render pump and returns
    // {ok:false, error:'pending'} on the first synchronous read. Using
    // request() made the UI read that pending response and never update the
    // AtmosphereStore; requestInteractive polls until the real result arrives.
    this.port.requestInteractive('setAtmosphereParams', payload, (response: StellariumBridgeResponse) => {
      hilog.info(0x0000, 'StellariumArkUI',
        '[atmo] result ok=%{public}s p=%{public}s t=%{public}s e=%{public}s',
        response.ok === true ? '1' : '0', String(response.pressure),
        String(response.temperature), String(response.extinction))
      this.hooks.applyAtmosphereResponse(response)
    }, (failure: StellariumBridgeResponse) => {
      hilog.info(0x0000, 'StellariumArkUI',
        '[atmo] failed err=%{public}s', failure.error ?? '')
      this.hooks.flashHint(failure.error ?? 'setAtmosphereParams failed')
    })
  }

  // ---- 通用格式化：把 ISO 时间截成 "MM-DD HH:MM" / "HH:MM" ----
  fmtDateTime(s: string | undefined): string {
    if (s === undefined || s.length === 0) return '--'
    return s.replace('T', ' ').slice(0, 16)
  }

  fmtClock(s: string | undefined): string {
    if (s === undefined || s.length < 16) return '--:--'
    return s.slice(11, 16)
  }

  fmtEphemerisDate(s: string | undefined): string {
    if (s === undefined || s.length < 16) return '--'
    return s.slice(5, 16).replace('T', ' ')
  }

  fmtNum(v: number | undefined, digits: number, suffix: string): string {
    if (v === undefined) return '--'
    return v.toFixed(digits) + suffix
  }

  // 今晚观测目标筛选写回 + 重新加载 + CLI 发布。
  selectAstroFilter(key: string, value: string): void {
    if (key === 'period' && ['evening', 'midnight', 'morning', 'night'].includes(value)) {
      if (this.wutStore.wutPeriod === value) return
      this.wutStore.wutPeriod = value
    } else if (key === 'altitude' && ['0', '10', '20', '30', '45'].includes(value)) {
      if (this.wutStore.wutMinAltitude === Number(value)) return
      this.wutStore.wutMinAltitude = Number(value)
    } else if (key === 'magnitude' && ['4', '6', '8', '10'].includes(value)) {
      if (this.wutStore.wutMaxMagnitude === Number(value)) return
      this.wutStore.wutMaxMagnitude = Number(value)
    } else if (key === 'direction' && ['all', 'north', 'east', 'south', 'west'].includes(value)) {
      if (this.wutStore.wutDirection === value) return
      this.wutStore.wutDirection = value
    } else return
    this.hooks.publishAstroPanelState()
    this.wutStore.loadWutTargets()
  }

  // Hub 分区定位：只切换分区高亮并回到 Hub，不选定组内工具、也不触发任何计算。
  selectAstroGroup(group: number): void {
    if (!Number.isInteger(group) || group < 0 || group > 2) return
    this.cancelAstroToolLoads()
    ++this.astroTransitionId
    this.astroRequestedTab = -1
    this.astroStore.astroGroup = group
    this.astroStore.astroPage = 'hub'
    this.astroStore.astroContentOpacity = 1
    this.astroStore.astroContentOffsetX = 0
    this.hooks.publishAstroPanelState()
  }

  // 返回 Hub 目录：保留最后工具页的 astroTab/astroGroup 仅用于「上次查看」高亮。
  openAstroHub(): void {
    if (this.astroStore.astroPage === 'hub') return
    this.cancelAstroToolLoads()
    ++this.astroTransitionId
    this.astroRequestedTab = -1
    this.astroStore.astroPage = 'hub'
    this.astroStore.astroContentOpacity = 1
    this.astroStore.astroContentOffsetX = 0
    this.hooks.publishAstroPanelState()
    this.hooks.scrollAstroPanelToTop()
  }

  // 工具切换：立即并行预加载目标工具（命中缓存 0ms 秒开），同时播放流畅淡入淡出。
  selectAstroTab(tab: number): void {
    if (!Number.isInteger(tab) || tab < 0 || tab > 11 || tab === this.astroRequestedTab) return
    // 从 Hub 点回「上次查看」的同一工具时仍需真正进入工具页，因此只有已在
    // 对应工具页且没有进行中的转场才短路。
    if (tab === this.astroStore.astroTab && this.astroRequestedTab < 0 && this.astroStore.astroPage !== 'hub') return
    if (this.astroStore.astroPage !== 'hub') this.cancelAstroToolLoads()
    const order: number[] = [5, 2, 4, 9, 0, 1, 6, 3, 7, 10, 11, 8]
    const direction: number = order.indexOf(tab) >= order.indexOf(this.astroStore.astroTab) ? 1 : -1
    const transitionId = ++this.astroTransitionId
    this.astroRequestedTab = tab
    this.hooks.publishAstroPanelState()
    // 立即发起数据检查/预加载，与切页动画并行，消除 270ms 空等。
    this.loadAstroTab(tab, false)
    this.hooks.animateAstroIn(80, (): void => {
      if (transitionId !== this.astroTransitionId) return
      if (!this.hooks.astroPanelOnScreen()) {
        this.astroRequestedTab = -1
        this.astroStore.astroTab = tab
        this.astroStore.astroGroup = astroGroupForTab(tab)
        this.astroStore.astroPage = astroPageForTab(tab)
        this.astroStore.astroContentOpacity = 1
        this.astroStore.astroContentOffsetX = 0
        this.hooks.publishAstroPanelState()
        return
      }
      this.astroStore.astroTab = tab
      this.astroStore.astroGroup = astroGroupForTab(tab)
      this.astroStore.astroPage = astroPageForTab(tab)
      this.hooks.scrollAstroPanelToTop()
      this.astroStore.astroContentOffsetX = direction * 10
      this.hooks.animateAstroOut(140, (): void => {
        if (transitionId !== this.astroTransitionId) return
        this.astroRequestedTab = -1
        this.hooks.publishAstroPanelState()
        if (!this.hooks.astroPanelOnScreen()) return
        this.hooks.saveAppSettings()
      }, (): void => {
        this.astroStore.astroContentOpacity = 1
        this.astroStore.astroContentOffsetX = 0
      })
    }, (): void => {
      this.astroStore.astroContentOpacity = 0
      this.astroStore.astroContentOffsetX = (0 - direction) * 8
    })
  }

  // 日月食详情「查看」：桌面端全局日食列表双击会移动到食甚最佳观测点（centralLat/centralLng）
  // 再前往时刻；月食/本地查看不移动观测点，留在当前地点；非地球视角同样不移动。
  // 统一事件跳转（阶段 A）：由纯函数给出跳转计划，天体/最佳点/本地/月食规则与
  // 既有 viewEclipse 保持一致；后续卫星/掩星事件复用同一入口。
  gotoOccultationEvent(e: EclipseItem, localOnly: boolean, label: string): void {
    const request = occultationViewFromEclipse(e, localOnly, label)
    if (request === undefined) return
    this.hooks.executeOccultationView(request)
  }

  // 行星凌日详情「查看」：与日月食/掩星共用统一请求与宿主执行器。
  viewPlanetaryTransit(item: PlanetaryTransitItem, localOnly: boolean = false, phase: string = 'max'): void {
    const request = occultationViewFromPlanetaryTransit(item, localOnly, phase)
    if (request === undefined) return
    this.hooks.executeOccultationView(request)
  }

  // 事件列表筛选：仅显示当前观测地可见的事件（日月食/行星凌日列表共用）。
  setOccultationLocalVisibleOnly(enabled: boolean): void {
    if (this.astroStore.occultationLocalVisibleOnly === enabled) return
    this.astroStore.occultationLocalVisibleOnly = enabled
    this.hooks.publishAstroPanelState()
  }

  // 通用平滑时刻跳转（供日月食/行星凌日/今晚天体中天等事件行统一使用）。
  jumpToJdSmooth(jd: number, label: string): void {
    if (!Number.isFinite(jd) || jd <= 0) return
    this.hooks.animateTimeToJd(jd, label, () => { this.hooks.refreshState() })
  }

  // 按当前标签分派到对应目标选择器。
  openAstroTargetPicker(): void {
    if (this.astroStore.astroTab === 2) {
      this.openRtsTargetPicker()
    } else if (this.astroStore.astroTab === 4) {
      this.openGraphTargetPicker()
    } else {
      this.openEphemerisTargetPicker()
    }
  }

  // 月相行跳转。
  jumpToMoonPhase(item: MoonPhaseItem): void {
    if (item.jd === undefined || item.jd <= 0) return
    this.hooks.animateTimeToJd(item.jd, item.phase ?? '月相时刻', () => { this.hooks.refreshState() })
  }

  // 季节节点行跳转。
  jumpToAlmanacSeason(event: SeasonEvent): void {
    if (event.jd === undefined || event.jd <= 0) return
    this.hooks.animateTimeToJd(event.jd, event.label ?? '节气时刻', () => { this.hooks.refreshState() })
  }

  // 天文面板前台且可见。
  private shouldRefreshAstroCalcContext(): boolean {
    return this.hooks.astroPanelContextActive()
  }

  // 停上下文轮询并取消在途请求。
  stopAstroCalcContextTimer(): void {
    if (this.astroContextTimer !== 0) {
      clearInterval(this.astroContextTimer)
      this.astroContextTimer = 0
    }
    this.cancelAstroCalcContext()
  }

  // 任意重计算进行中时暂停周期上下文轮询，避免争抢单线程桥通道与触发无谓整页重绘。
  private isAnyAstroLoading(): boolean {
    return this.astroStore.planetPositionsLoading
      || this.astroStore.hecPositionsLoading
      || this.astroStore.celestialPositionsLoading
      || this.astroStore.ephemerisLoading
      || this.astroStore.rtsLoading
      || this.astroStore.rtsCalendarLoading
      || this.astroStore.phenomenaLoading
      || this.astroStore.graphLoading
      || this.astroStore.planetCalcLoading
      || this.astroStore.planetPairDistanceLoading
      || this.astroStore.eclipseLoading
      || this.astroStore.planetaryTransitLoading
      || this.astroStore.almanacLoading
      || this.astroStore.moonPhaseLoading
      || this.wutStore.wutLoading
  }

  // 按面板可见性启停 4s 上下文轮询（定时器自持，加载忙时自动避让）。
  syncAstroCalcContextTimer(): void {
    if (!this.shouldRefreshAstroCalcContext()) {
      this.stopAstroCalcContextTimer()
      return
    }
    if (this.astroContextTimer !== 0) return
    this.loadAstroCalcContext()
    this.astroContextTimer = setInterval(() => {
      if (!this.isAnyAstroLoading()) {
        this.loadAstroCalcContext()
      }
    }, 4000)
  }

  // 行星位置刷新（请求序号防止旧回包覆盖）。
  loadPlanetPositions(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const requestId = ++this.planetPositionsRequestSequence
    this.astroStore.planetPositions = []
    this.astroStore.planetPositionsError = ''
    this.astroStore.planetPositionsLoading = true
    this.port.requestInteractive('getObjectPositions', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.planetPositionsRequestSequence) return
      this.astroStore.planetPositionsLoading = false
      if (r.ok === true && Array.isArray(r.items)) {
        const positioned = r.items as Array<PlanetPosition>
        this.astroStore.planetPositions = positioned.map((p: PlanetPosition): PlanetPosition => ({
          name: p.name,
          englishName: p.englishName,
          rightAscension: p.rightAscension,
          declination: p.declination,
          altitude: Math.round(p.altitude * 10) / 10,
          azimuth: Math.round(p.azimuth * 10) / 10,
          magnitude: Math.round(p.magnitude * 100) / 100,
          distanceAU: p.distanceAU,
          angularSizeArcmin: p.angularSizeArcmin,
          transit: p.transit,
        }))
        if (this.astroStore.planetPositions.length === 0) this.astroStore.planetPositionsError = '当前没有可显示的行星位置。'
      } else {
        this.astroStore.planetPositionsError = r.error ?? '行星位置计算失败，请点刷新后重试。'
      }
    }, () => {
      if (requestId !== this.planetPositionsRequestSequence) return
      this.astroStore.planetPositionsLoading = false
      this.astroStore.planetPositionsError = '行星位置计算失败，请点刷新后重试。'
    })
  }

  // 当前页 CSV 导出（picker/fileIo 经 MediaPort.saveTextFileAs）。
  async exportCurrentAstroCsv(): Promise<void> {
    this.astroStore.updateAstroCalcSnapshot()
    const exportData = this.astroStore.astroCsvExport(this.wutStore.wutTargets, this.wutStore.wutObservationTime)
    if (exportData === undefined || exportData.rows.length === 0) {
      this.hooks.flashHint('当前页没有可导出的计算结果，请先生成数据。')
      return
    }
    this.astroStore.astroExporting = true
    try {
      const csv = this.astroStore.makeAstroCsv(exportData)
      const title = exportData.title
      await new Promise<void>((resolve) => {
        this.media.saveTextFileAs(csv, 'astrocalc-' + Date.now().toString() + '.csv', 'CSV 表格|.csv', (result: MediaSaveResult) => {
          if (result === MediaSaveResult.Cancelled) this.hooks.flashHint('已取消保存。')
          else if (result === MediaSaveResult.Saved) this.hooks.flashHint('已保存 ' + title + ' CSV。')
          else this.hooks.flashHint('保存失败，请检查文件管理权限后重试。')
          resolve()
        })
      })
    } finally {
      this.astroStore.astroExporting = false
    }
  }

  // ===== 桥加载器 =====
  private hasSelected(): boolean {
    return this.hooks.hasSelectedObject()
  }

  // 升中天落（RTS）：桥查询选中天体的升起 / 中天 / 落下时刻。
  loadRTS(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const requestId = ++this.rtsRequestSequence
    this.astroStore.rtsError = ''
    this.astroStore.rtsLoading = true
    if (!this.hasSelected()) {
      this.astroStore.rtsLoading = false
      this.clearRtsSelectionResults()
      return
    }
    const port = this.port
    if (port === null) {
      this.astroStore.rtsLoading = false
      return
    }
    port.requestInteractive('getRTS', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.rtsRequestSequence) return
      this.astroStore.rtsLoading = false
      if (r.ok === true && r.rts !== undefined) {
        const rv = r.rts as Record<string, Object>
        const data = new Map<string, string>()
        data.set('name', rv['name'] !== undefined ? rv['name'] as string : 'N/A')
        data.set('nextRiseJD', rv['nextRiseJD'] !== undefined ? String(rv['nextRiseJD']) : '0')
        data.set('nextTransitJD', rv['nextTransitJD'] !== undefined ? String(rv['nextTransitJD']) : '0')
        data.set('nextSetJD', rv['nextSetJD'] !== undefined ? String(rv['nextSetJD']) : '0')
        data.set('prevRiseJD', rv['prevRiseJD'] !== undefined ? String(rv['prevRiseJD']) : '0')
        data.set('prevTransitJD', rv['prevTransitJD'] !== undefined ? String(rv['prevTransitJD']) : '0')
        data.set('prevSetJD', rv['prevSetJD'] !== undefined ? String(rv['prevSetJD']) : '0')
        data.set('nextRiseText', rv['nextRiseText'] !== undefined ? String(rv['nextRiseText']) : (rv['nextRiseJD'] !== undefined ? String(rv['nextRiseJD']) : '0'))
        data.set('nextTransitText', rv['nextTransitText'] !== undefined ? String(rv['nextTransitText']) : (rv['nextTransitJD'] !== undefined ? String(rv['nextTransitJD']) : '0'))
        data.set('nextSetText', rv['nextSetText'] !== undefined ? String(rv['nextSetText']) : (rv['nextSetJD'] !== undefined ? String(rv['nextSetJD']) : '0'))
        data.set('prevRiseText', rv['prevRiseText'] !== undefined ? String(rv['prevRiseText']) : (rv['prevRiseJD'] !== undefined ? String(rv['prevRiseJD']) : '0'))
        data.set('prevTransitText', rv['prevTransitText'] !== undefined ? String(rv['prevTransitText']) : (rv['prevTransitJD'] !== undefined ? String(rv['prevTransitJD']) : '0'))
        data.set('prevSetText', rv['prevSetText'] !== undefined ? String(rv['prevSetText']) : (rv['prevSetJD'] !== undefined ? String(rv['prevSetJD']) : '0'))
        this.astroStore.rtsData = data
      } else {
        this.astroStore.rtsData = new Map()
        this.astroStore.rtsError = r.error ?? '请先在星图上选中一个天体，再计算升中天落。'
      }
    }, () => {
      if (requestId !== this.rtsRequestSequence) return
      this.astroStore.rtsLoading = false
      this.astroStore.rtsData = new Map()
      this.astroStore.rtsError = '升中天落计算失败，请点刷新后重试。'
    })
  }

  clearRtsSelectionResults(): void {
    ++this.rtsRequestSequence
    this.astroStore.rtsLoading = false
    this.astroStore.rtsData = new Map()
    this.astroStore.rtsError = '升起、中天和落下时间需要先选择一个天体。'
    this.astroStore.rtsCalendarData = []
    this.astroStore.rtsCalendarName = ''
    this.astroStore.rtsCalendarLoading = false
    this.astroStore.rtsCalendarError = '请先选择一个天体，再生成升中天落日期表。'
    this.astroStore.rtsCalendarNeedsGeneration = false
    this.astroStore.rtsCalendarProgress = 0
    ++this.rtsCalendarLoadSequence
  }

  loadRtsCalendar(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const requestId = ++this.rtsCalendarLoadSequence
    this.astroStore.rtsCalendarData = []
    this.astroStore.rtsCalendarError = ''
    this.astroStore.rtsCalendarNeedsGeneration = false
    if (!this.hasSelected()) {
      this.clearRtsSelectionResults()
      return
    }
    const port = this.port
    if (port === null) {
      return
    }
    this.astroStore.rtsCalendarLoading = true
    this.astroStore.rtsCalendarProgress = 0
    this.astroStore.rtsCalendarTotalDays = this.astroStore.rtsCalendarDays
    this.resolveRtsCalendarStartJD(requestId, (startJD: number) => {
      const options: RtsCalendarOptions = { days: this.astroStore.rtsCalendarDays }
      if (startJD > 0) options.jd = startJD
      port.requestLongRunning('getRTSCalendar', JSON.stringify(options), (r: StellariumBridgeResponse) => {
        if (requestId !== this.rtsCalendarLoadSequence) return
        this.astroStore.rtsCalendarLoading = false
        if (r.ok === true && r.rtsCalendar !== undefined) {
          this.astroStore.rtsCalendarData = r.rtsCalendar as Array<RtsCalendarDay>
          this.astroStore.rtsCalendarName = r.name ?? ''
          this.astroStore.rtsCalendarProgress = this.astroStore.rtsCalendarDays
        } else {
          this.astroStore.rtsCalendarError = '请先在星图上选中一个天体，再生成升中天落日期表。'
        }
      }, () => {
        if (requestId !== this.rtsCalendarLoadSequence) return
        this.astroStore.rtsCalendarLoading = false
        this.astroStore.rtsCalendarError = '日期表计算时间较长，请缩短时长后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.rtsCalendarLoadSequence) return
        const completed = Number(progress.progress)
        const total = Number(progress.totalDays)
        if (Number.isFinite(completed) && completed > 0) this.astroStore.rtsCalendarProgress = completed
        if (Number.isFinite(total) && total > 0) this.astroStore.rtsCalendarTotalDays = total
      }, 480, () => requestId !== this.rtsCalendarLoadSequence)
    }, () => {
      if (requestId !== this.rtsCalendarLoadSequence) return
      this.astroStore.rtsCalendarLoading = false
      this.astroStore.rtsCalendarError = '无法读取当前系统时间，请点生成日期表后重试。'
    })
  }

  markRtsCalendarForRegeneration(): void {
    ++this.rtsCalendarLoadSequence
    this.astroStore.rtsCalendarLoading = false
    this.astroStore.rtsCalendarData = []
    this.astroStore.rtsCalendarError = ''
    this.astroStore.rtsCalendarNeedsGeneration = true
    this.astroStore.rtsCalendarProgress = 0
    this.astroStore.rtsCalendarTotalDays = 0
  }

  private resolveRtsCalendarStartJD(requestId: number, onReady: (startJD: number) => void, onFailure: () => void): void {
    if (this.astroStore.rtsCalendarStartOffsetDays < 0) {
      onReady(dateToJD(this.astroStore.rtsCalendarStartYear, this.astroStore.rtsCalendarStartMonth, this.astroStore.rtsCalendarStartDay, 0, 0))
      return
    }
    // 起始时间以设备当前系统时间为基准，不采用星图仿真时间。
    onReady(currentSystemJD() + this.astroStore.rtsCalendarStartOffsetDays)
  }

  // 星历表：桥查询选中天体（或指定天体组）的星历序列（重试档 0/100/80）。
  loadEphemeris(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const requestId = ++this.ephemerisLoadSequence
    this.astroStore.ephemerisData = []
    this.astroStore.ephemerisName = ''
    this.astroStore.ephemerisError = ''
    this.astroStore.ephemerisProgress = '正在生成星历…'
    this.astroStore.ephemerisLoading = true
    const port = this.port
    if (port === null) {
      this.astroStore.ephemerisLoading = false
      return
    }
    this.resolveEphemerisStartJD(requestId, (startJD: number) => {
      const options: EphemerisOptions = { days: this.astroStore.ephemerisDays, stepHours: this.astroStore.ephemerisStepHours }
      if (startJD > 0) options.jd = startJD
      if (this.astroStore.ephemerisMode === 1) options.names = [this.astroStore.ephemerisPrimary, this.astroStore.ephemerisSecondary]
      if (this.astroStore.ephemerisMode === 2) options.allNakedEye = true
      port.requestLongRunning('getEphemeris', JSON.stringify(options), (r: StellariumBridgeResponse) => {
        if (requestId !== this.ephemerisLoadSequence) return
        this.astroStore.ephemerisLoading = false
        this.astroStore.ephemerisProgress = ''
        if (r.ok === true && r.ephemeris !== undefined) {
          this.astroStore.ephemerisData = r.ephemeris as Array<EphemerisRow>
          this.astroStore.ephemerisName = r.name !== undefined ? String(r.name) : ''
          const location = r.observerLocation !== undefined ? String(r.observerLocation) : ''
          const timeZone = r.timeZone !== undefined ? String(r.timeZone) : ''
          const frame = r.coordinateFrame !== undefined ? String(r.coordinateFrame) : 'J2000'
          const calculatedAt = r.calculationTime !== undefined ? this.fmtDateTime(String(r.calculationTime)) : ''
          this.astroStore.ephemerisMeta = '坐标系 ' + frame + (location.length > 0 ? ' · 观测地 ' + location : '')
            + (timeZone.length > 0 ? ' · 时区 ' + timeZone : '')
            + (calculatedAt.length > 0 ? ' · 计算于 ' + calculatedAt : '')
        } else {
          this.astroStore.ephemerisMeta = ''
          this.astroStore.ephemerisError = r.error ?? '请先在星图上选中一个天体，再生成它的星历。'
        }
      }, () => {
        if (requestId !== this.ephemerisLoadSequence) return
        this.astroStore.ephemerisLoading = false
        this.astroStore.ephemerisProgress = ''
        this.astroStore.ephemerisMeta = ''
        this.astroStore.ephemerisError = '星历计算时间较长，请缩短时间范围或增大采样间隔后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.ephemerisLoadSequence) return
        const done = Number(progress.progress ?? 0)
        const total = Number(progress.totalSamples ?? 0)
        if (total > 0) this.astroStore.ephemerisProgress = '正在生成星历：' + done.toString() + ' / ' + total.toString()
      }, 1200, () => requestId !== this.ephemerisLoadSequence)
    }, () => {
      if (requestId !== this.ephemerisLoadSequence) return
      this.astroStore.ephemerisLoading = false
      this.astroStore.ephemerisProgress = ''
      this.astroStore.ephemerisMeta = ''
      this.astroStore.ephemerisError = '无法读取当前系统时间，请点刷新后重试。'
    })
  }

  private resolveEphemerisStartJD(requestId: number, onReady: (startJD: number) => void, onFailure: () => void): void {
    if (this.astroStore.ephemerisStartOffsetDays < 0) {
      onReady(dateToJD(this.ephemerisStore.ephemerisStartYear, this.ephemerisStore.ephemerisStartMonth, this.ephemerisStore.ephemerisStartDay, 0, 0))
      return
    }
    // 起始时间以设备当前系统时间为基准，不采用星图仿真时间。
    onReady(currentSystemJD() + this.astroStore.ephemerisStartOffsetDays)
  }

  loadPlanetCalc(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.planetCalcRequestSequence
    this.astroStore.planetCalcData = []
    this.astroStore.planetCalcError = ''
    this.astroStore.planetCalcLoading = true
    port.requestInteractive('getPlanetCalc', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.planetCalcRequestSequence) return
      this.astroStore.planetCalcLoading = false
      if (r.ok === true && r.planetCalc !== undefined) {
        this.astroStore.planetCalcData = r.planetCalc as Array<PlanetCalcItem>
        if (this.astroStore.planetCalcData.length === 0) this.astroStore.planetCalcError = '当前没有可显示的行星数据。'
      } else {
        this.astroStore.planetCalcError = r.error ?? '行星实时数据计算失败，请点刷新后重试。'
      }
    }, () => {
      if (requestId !== this.planetCalcRequestSequence) return
      this.astroStore.planetCalcLoading = false
      this.astroStore.planetCalcError = '行星实时数据计算失败，请点刷新后重试。'
    })
  }

  loadPlanetPairDistance(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.planetPairDistanceRequestSequence
    this.astroStore.planetPairDistanceData = []
    this.astroStore.planetPairDistanceError = ''
    this.astroStore.planetPairDistanceLoading = true
    this.astroStore.planetPairProgress = '正在计算距离曲线…'
    const options = JSON.stringify({
      first: this.astroStore.planetPairFirst,
      second: this.astroStore.planetPairSecond,
      jd: currentSystemJD(),
      days: this.astroStore.planetPairDays,
      stepDays: this.astroStore.planetPairStepDays
    })
    port.requestLongRunning('getPlanetPairDistanceCurve', options, (r: StellariumBridgeResponse) => {
      if (requestId !== this.planetPairDistanceRequestSequence) return
      this.astroStore.planetPairDistanceLoading = false
      this.astroStore.planetPairProgress = ''
      if (r.ok === true && r.planetPairDistance !== undefined) {
        const data = r.planetPairDistance as Array<PlanetPairDistancePoint>
        this.astroStore.planetPairDistanceData = data
        this.astroStore.planetPairFirstName = planetPairBodyName(this.astroStore.planetPairFirst)
        this.astroStore.planetPairSecondName = planetPairBodyName(this.astroStore.planetPairSecond)
        this.astroStore.planetPairAngularAvailable = r.angularAvailable === true
        this.updatePlanetPairDistanceRanges(data)
      } else {
        this.astroStore.planetPairDistanceData = []
        this.astroStore.planetPairDistanceError = r.error ?? '请选择两个不同的太阳系天体。'
      }
    }, () => {
      if (requestId !== this.planetPairDistanceRequestSequence) return
      this.astroStore.planetPairDistanceLoading = false
      this.astroStore.planetPairProgress = ''
      this.astroStore.planetPairDistanceError = '距离曲线计算失败，请点刷新后重试。'
    }, (progress: StellariumBridgeResponse) => {
      if (requestId !== this.planetPairDistanceRequestSequence) return
      const done = Number(progress.progress ?? 0)
      const total = Number(progress.totalSamples ?? 0)
      if (total > 0) this.astroStore.planetPairProgress = '正在计算距离曲线：' + done.toString() + ' / ' + total.toString()
    }, 1200, () => requestId !== this.planetPairDistanceRequestSequence)
  }

  private updatePlanetPairDistanceRanges(data: Array<PlanetPairDistancePoint>): void {
    let linearMin: number = Number.MAX_VALUE
    let linearMax: number = -Number.MAX_VALUE
    let angularMin: number = Number.MAX_VALUE
    let angularMax: number = -Number.MAX_VALUE
    for (const point of data) {
      const linear: number = point.linearDistance ?? 0
      linearMin = Math.min(linearMin, linear)
      linearMax = Math.max(linearMax, linear)
      if (point.angularDistance !== undefined) {
        angularMin = Math.min(angularMin, point.angularDistance)
        angularMax = Math.max(angularMax, point.angularDistance)
      }
    }
    this.astroStore.planetPairLinearMin = linearMin === Number.MAX_VALUE ? 0 : linearMin
    this.astroStore.planetPairLinearMax = linearMax <= linearMin ? linearMin + 1 : linearMax
    this.astroStore.planetPairAngularMin = angularMin === Number.MAX_VALUE ? 0 : angularMin
    this.astroStore.planetPairAngularMax = angularMax <= angularMin ? angularMin + 1 : angularMax
  }

  loadAltAzCurve(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = this.beginGraphLoad()
    this.activeGraphCommand = 'getAltAzCurve'
    this.astroStore.altAzCurve = []
    this.astroStore.altAzError = ''
    this.astroStore.graphProgress = '正在计算高度/方位角曲线…'
    this.resolveGraphStartJD(requestId, (startJD: number) => {
      port.requestLongRunning('getAltAzCurve', JSON.stringify({
        jd: startJD,
        hours: this.astroStore.altAzHours,
        stepMin: this.astroStore.altAzStepMin,
        includeSun: this.astroStore.graphMode === 0 && this.astroStore.altAzShowSun,
        includeMoon: this.astroStore.graphMode === 0 && this.astroStore.altAzShowMoon
      }), (r: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        if (r.ok === true && r.curve !== undefined) {
          this.astroStore.altAzCurve = r.curve as Array<AltAzPoint>
          this.astroStore.altAzName = r.name !== undefined ? r.name : ''
          this.astroStore.altAzError = ''
        } else {
          this.astroStore.altAzCurve = []
          this.astroStore.altAzError = '请先在星图上选中一个天体，再来看它的' + (this.astroStore.graphMode === 0 ? '高度' : '方位角') + '曲线。'
        }
      }, () => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        this.astroStore.altAzError = '计算等待超时，请点刷新后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        const done = Number(progress.progress ?? 0)
        const total = Number(progress.totalSamples ?? 0)
        if (total > 0) this.astroStore.graphProgress = '正在计算曲线：' + done.toString() + ' / ' + total.toString()
      }, 1200, () => requestId !== this.graphLoadSequence)
    }, () => {
      this.astroStore.graphProgress = ''
      this.astroStore.altAzError = '无法读取当前系统时间，请点刷新后重试。'
    })
  }

  loadObservabilityCalendar(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = this.beginGraphLoad()
    this.astroStore.observabilityData = []
    this.astroStore.observabilityError = ''
    this.astroStore.observabilityProgress = '准备计算…'
    this.resolveGraphStartJD(requestId, (startJD: number) => {
      const options = JSON.stringify({ jd: startJD, days: this.astroStore.observabilityDays, minAltitude: this.astroStore.observabilityMinAltitude })
      port.requestLongRunning('getObservabilityCalendar', options, (r: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.observabilityProgress = ''
        if (r.ok === true && r.observability !== undefined) {
          this.astroStore.observabilityData = r.observability as Array<ObservabilityDay>
          this.astroStore.observabilityName = r.name ?? ''
        } else {
          this.astroStore.observabilityData = []
          this.astroStore.observabilityError = (r.error ?? '').toString().includes('no object')
            ? '请先在星图上选中一个天体，再查看它未来多晚的可见性。'
            : '观测窗口计算失败，请稍后重试。'
        }
      }, () => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.observabilityProgress = ''
        this.astroStore.observabilityError = '计算等待超时，请稍后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        const completed = Number(progress.progress ?? 0)
        const total = Number(progress.totalDays ?? this.astroStore.observabilityDays)
        this.astroStore.observabilityProgress = '正在计算：' + Math.min(completed, total).toFixed(0) + ' / ' + total.toFixed(0) + ' 天'
      }, 240, () => requestId !== this.graphLoadSequence)
    }, () => {
      this.astroStore.observabilityProgress = ''
      this.astroStore.observabilityError = '无法读取当前系统时间，请点刷新后重试。'
    })
  }

  loadAnnualElevation(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = this.beginGraphLoad()
    this.activeGraphCommand = 'getAnnualElevation'
    this.astroStore.annualElevationData = []
    this.astroStore.annualElevationError = ''
    this.astroStore.graphProgress = '正在计算全年高度曲线…'
    port.requestLongRunning('getAnnualElevation', JSON.stringify({
      hour: this.astroStore.annualElevationHour,
      jd: currentSystemJD()
    }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.graphLoadSequence) return
      this.finishGraphLoad(requestId)
      this.astroStore.graphProgress = ''
      if (r.ok === true && r.annualElevation !== undefined) {
        this.astroStore.annualElevationData = r.annualElevation as Array<AnnualElevationPoint>
        this.astroStore.annualElevationName = r.name ?? ''
      } else {
        this.astroStore.annualElevationData = []
        this.astroStore.annualElevationError = '请先在星图上选中一个天体，再生成全年高度曲线。'
      }
    }, () => {
      if (requestId !== this.graphLoadSequence) return
      this.finishGraphLoad(requestId)
      this.astroStore.graphProgress = ''
      this.astroStore.annualElevationError = '计算等待超时，请点刷新后重试。'
    }, (progress: StellariumBridgeResponse) => {
      if (requestId !== this.graphLoadSequence) return
      const done = Number(progress.progress ?? 0)
      const total = Number(progress.totalSamples ?? 0)
      if (total > 0) this.astroStore.graphProgress = '正在计算全年高度：' + done.toString() + ' / ' + total.toString()
    }, 1200, () => requestId !== this.graphLoadSequence)
  }

  loadLunarElongation(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = this.beginGraphLoad()
    this.activeGraphCommand = 'getLunarElongationCurve'
    this.astroStore.lunarElongationData = []
    this.astroStore.lunarElongationError = ''
    this.astroStore.graphProgress = '正在计算月距曲线…'
    this.resolveGraphStartJD(requestId, (startJD: number) => {
      const options = JSON.stringify({ jd: startJD, days: this.astroStore.lunarElongationDays, stepHours: this.astroStore.lunarElongationStepHours })
      port.requestLongRunning('getLunarElongationCurve', options, (r: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        if (r.ok === true && r.lunarElongation !== undefined) {
          this.astroStore.lunarElongationData = r.lunarElongation as Array<LunarElongationPoint>
          this.astroStore.lunarElongationName = r.name ?? ''
        } else {
          this.astroStore.lunarElongationData = []
          this.astroStore.lunarElongationError = '请先选中除月亮和人造卫星之外的天体，再生成月距曲线。'
        }
      }, () => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        this.astroStore.lunarElongationError = '计算等待超时，请点刷新后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        const done = Number(progress.progress ?? 0)
        const total = Number(progress.totalSamples ?? 0)
        if (total > 0) this.astroStore.graphProgress = '正在计算月距曲线：' + done.toString() + ' / ' + total.toString()
      }, 1200, () => requestId !== this.graphLoadSequence)
    }, () => {
      this.astroStore.graphProgress = ''
      this.astroStore.lunarElongationError = '无法读取当前系统时间，请点刷新后重试。'
    })
  }

  loadPlanetTimeSeries(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = this.beginGraphLoad()
    this.activeGraphCommand = 'getPlanetTimeSeries'
    this.astroStore.planetTimeSeriesData = []
    this.astroStore.planetTimeSeriesError = ''
    this.astroStore.graphProgress = '正在计算行星时序…'
    this.resolveGraphStartJD(requestId, (startJD: number) => {
      const options = JSON.stringify({
        jd: startJD,
        days: this.astroStore.planetTimeSeriesDays,
        stepHours: this.astroStore.planetTimeSeriesStepHours,
        leftMetric: this.astroStore.planetTimeSeriesLeftMetric,
        rightMetric: this.astroStore.planetTimeSeriesRightMetric
      })
      port.requestLongRunning('getPlanetTimeSeries', options, (r: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        if (r.ok === true && r.timeSeries !== undefined) {
          const data = r.timeSeries as Array<PlanetTimeSeriesPoint>
          this.astroStore.planetTimeSeriesData = data
          this.astroStore.planetTimeSeriesName = r.name ?? ''
          this.updatePlanetTimeSeriesRanges(data)
        } else {
          this.astroStore.planetTimeSeriesData = []
          this.astroStore.planetTimeSeriesError = '请先选中一个太阳系天体（行星、太阳或月亮），再生成双曲线。'
        }
      }, () => {
        if (requestId !== this.graphLoadSequence) return
        this.finishGraphLoad(requestId)
        this.astroStore.graphProgress = ''
        this.astroStore.planetTimeSeriesError = '计算等待超时，请点刷新后重试。'
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.graphLoadSequence) return
        const done = Number(progress.progress ?? 0)
        const total = Number(progress.totalSamples ?? 0)
        if (total > 0) this.astroStore.graphProgress = '正在计算行星时序：' + done.toString() + ' / ' + total.toString()
      }, 1200, () => requestId !== this.graphLoadSequence)
    }, () => {
      this.astroStore.graphProgress = ''
      this.astroStore.planetTimeSeriesError = '无法读取当前系统时间，请点刷新后重试。'
    })
  }

  private beginGraphLoad(): number {
    this.graphLoadSequence += 1
    this.activeGraphCommand = ''
    this.astroStore.graphLoading = true
    return this.graphLoadSequence
  }

  private finishGraphLoad(requestId: number): void {
    if (requestId === this.graphLoadSequence) {
      this.astroStore.graphLoading = false
      this.activeGraphCommand = ''
    }
  }

  private cancelNativeJob(command: string): void {
    const port = this.port
    if (port !== null) port.requestInteractive(command, '{"cancel":true}', () => {}, () => {})
  }

  private resolveGraphStartJD(requestId: number, onReady: (startJD: number) => void, onFailure: () => void): void {
    if (this.astroStore.graphStartOffsetDays < 0) {
      onReady(dateToJD(this.astroStore.graphStartYear, this.astroStore.graphStartMonth, this.astroStore.graphStartDay, 0, 0))
      return
    }
    // 起始时间以设备当前系统时间为基准，不采用星图仿真时间。
    onReady(currentSystemJD() + this.astroStore.graphStartOffsetDays)
  }

  private updatePlanetTimeSeriesRanges(data: Array<PlanetTimeSeriesPoint>): void {
    let leftMin: number = Number.MAX_VALUE
    let leftMax: number = -Number.MAX_VALUE
    let rightMin: number = Number.MAX_VALUE
    let rightMax: number = -Number.MAX_VALUE
    for (const point of data) {
      const left: number = point.left ?? 0
      const right: number = point.right ?? 0
      leftMin = Math.min(leftMin, left)
      leftMax = Math.max(leftMax, left)
      rightMin = Math.min(rightMin, right)
      rightMax = Math.max(rightMax, right)
    }
    this.astroStore.planetTimeSeriesLeftMin = leftMin === Number.MAX_VALUE ? 0 : leftMin
    this.astroStore.planetTimeSeriesLeftMax = leftMax <= leftMin ? leftMin + 1 : leftMax
    this.astroStore.planetTimeSeriesRightMin = rightMin === Number.MAX_VALUE ? 0 : rightMin
    this.astroStore.planetTimeSeriesRightMax = rightMax <= rightMin ? rightMin + 1 : rightMax
  }

  // 日月食三模式（0 日食 / 1 月食 / 2 行星凌日）。前两个模式按 kind 拆成独立
  // 数据集并分别缓存，切回已完成模式 0ms 命中；模式 2 复用现有凌日加载。
  private eclipseKindForMode(mode: number): 'solar' | 'lunar' {
    return mode === 1 ? 'lunar' : 'solar'
  }

  private eclipseCacheKey(mode: number): string {
    const ctx = this.astroStore.astroContext
    const planetKey = this.astroStore.observerPlanet || 'Earth'
    const loc = ctx !== undefined ? (ctx.observerLocation ?? '') : ''
    const jdVal = currentSystemJD()
    const jdBucket = Math.floor(jdVal * 24).toString()
    const startKey = this.astroStore.eclipseStartOffsetDays < 0
      ? `${this.astroStore.eclipseStartYear}-${this.astroStore.eclipseStartMonth}-${this.astroStore.eclipseStartDay}`
      : this.astroStore.eclipseStartOffsetDays.toString()
    return `${mode}|${planetKey}|${loc}|${jdBucket}|${this.astroStore.eclipseMonths}|${startKey}`
  }

  private beginForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.beginForeground(owner)
  }

  private endForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.endForeground(owner)
  }

  private resetEclipseMapState(): void {
    if (this.astroStore.eclipseMapLoading) this.endForeground(WORKER_FG_ECLIPSE_MAP)
    ++this.eclipseMapLoadSequence
    this.astroStore.eclipseMapJd = 0
    this.astroStore.eclipseMapData = undefined
    this.astroStore.eclipseMapLoading = false
    this.astroStore.eclipseMapError = ''
  }

  private resetEclipseDetailState(): void {
    this.astroStore.detailEventId = ''
    this.resetEclipseMapState()
  }

  private isEarthEclipseItem(item: EclipseItem): boolean {
    const occulterEmpty = item.occulter === undefined || item.occulter.length === 0
    const planet = (item.observerPlanet ?? '').trim().toLowerCase()
    return occulterEmpty && (planet.length === 0 || planet === 'earth') &&
      (item.kind === 'solar' || item.kind === 'lunar')
  }

  private ensureEclipseMap(item: EclipseItem): void {
    const jd = item.jd ?? 0
    const kind = item.kind === 'lunar' ? 'lunar' : 'solar'
    if (!Number.isFinite(jd) || jd <= 0) return
    const key = kind + '|' + jd.toFixed(6)
    if (this.astroStore.eclipseMapLoading) this.endForeground(WORKER_FG_ECLIPSE_MAP)
    ++this.eclipseMapLoadSequence
    const requestId = this.eclipseMapLoadSequence
    this.astroStore.eclipseMapJd = jd
    this.astroStore.eclipseMapError = ''
    const cached = this.eclipseMapCache.get(key)
    if (cached !== undefined) {
      mapSceneController.eclipseScene(cached)
      this.astroStore.eclipseMapLoading = false
      this.astroStore.eclipseMapData = cached
      this.hooks.publishAstroPanelState()
      return
    }
    this.astroStore.eclipseMapData = undefined
    this.astroStore.eclipseMapLoading = true
    this.hooks.publishAstroPanelState()
    const command = kind === 'lunar' ? 'getLunarEclipseMap' : 'getSolarEclipseMap'
    const isCurrent = (): boolean => requestId === this.eclipseMapLoadSequence && this.astroStore.eclipseMapJd === jd
    try {
      // 原生命令在 Qt 渲染泵执行，首包必为 pending；requestInteractive 按帧
      // 轮询至结果就绪，不阻塞 ArkUI 线程，也不像 requestWhenReady 那样对真实失败重试 60 次。
      this.beginForeground(WORKER_FG_ECLIPSE_MAP)
      this.port.requestInteractive(command, JSON.stringify({ jd: jd }), (response: StellariumBridgeResponse) => {
        if (!isCurrent()) return
        this.endForeground(WORKER_FG_ECLIPSE_MAP)
        const mapResponse = response as Object as SolarEclipseMapResponse
        this.astroStore.eclipseMapLoading = false
        if (mapResponse.eclipseMap !== undefined) {
          this.eclipseMapCache.set(key, mapResponse.eclipseMap)
          mapSceneController.eclipseScene(mapResponse.eclipseMap)
          this.astroStore.eclipseMapData = mapResponse.eclipseMap
        } else {
          this.astroStore.eclipseMapError = mapResponse.error ?? '食带地图生成失败，请重试。'
        }
        this.hooks.publishAstroPanelState()
      }, (failure: StellariumBridgeResponse) => {
        if (!isCurrent()) return
        this.endForeground(WORKER_FG_ECLIPSE_MAP)
        this.astroStore.eclipseMapLoading = false
        this.astroStore.eclipseMapError = failure.error ?? '食带地图生成失败，请重试。'
        this.hooks.publishAstroPanelState()
      })
    } catch (_) {
      if (isCurrent()) {
        this.endForeground(WORKER_FG_ECLIPSE_MAP)
        this.astroStore.eclipseMapLoading = false
        this.astroStore.eclipseMapError = '食带地图生成失败，请重试。'
      }
      this.hooks.publishAstroPanelState()
    }
  }

  private language(): string {
    if (this.hooks.currentLanguage !== undefined) {
      const value = this.hooks.currentLanguage()
      if (value.length > 0) return value
    }
    return 'zh'
  }

  private eclipseItemForEventId(eventId: string): EclipseItem | undefined {
    const lang = this.language()
    for (let i = 0; i < this.astroStore.eclipseData.length; i++) {
      const item = this.astroStore.eclipseData[i]
      if (occultationEventFromEclipse(item, lang).id === eventId) return item
    }
    return undefined
  }

  private transitItemForEventId(eventId: string): PlanetaryTransitItem | undefined {
    const lang = this.language()
    for (let i = 0; i < this.astroStore.planetaryTransitData.length; i++) {
      const item = this.astroStore.planetaryTransitData[i]
      if (occultationEventFromPlanetaryTransit(item, lang).id === eventId) return item
    }
    return undefined
  }

  // 统一详情页入口：按事件 ID 打开日月食或行星凌日详情（tab 7）。
  openOccultationDetailEvent(eventId: string): void {
    const cleanId = eventId.trim()
    if (cleanId.length === 0) return
    if (cleanId.indexOf(':solar-eclipse:') >= 0 || cleanId.indexOf(':lunar-eclipse:') >= 0) {
      const item = this.eclipseItemForEventId(cleanId)
      if (item === undefined) return
      this.astroStore.detailEventId = cleanId
      this.hooks.scrollAstroPanelToTop()
      this.resetEclipseMapState()
      if (this.isEarthEclipseItem(item)) this.ensureEclipseMap(item)
      this.hooks.publishAstroPanelState()
      return
    }
    if (cleanId.indexOf(':planetary-transit:') >= 0) {
      const item = this.transitItemForEventId(cleanId)
      if (item === undefined) return
      this.astroStore.detailEventId = cleanId
      this.hooks.scrollAstroPanelToTop()
      this.resetEclipseMapState()
      this.hooks.publishAstroPanelState()
    }
  }

  closeOccultationDetail(): void {
    if (this.astroStore.detailEventId.length === 0) return
    this.astroStore.detailEventId = ''
    this.resetEclipseMapState()
    this.hooks.publishAstroPanelState()
  }

  // 行星凌日地图点选：返回当地 C1–C4 接触与可见性（结构化接触供统一模板渲染）。
  probePlanetaryTransitLocal(item: PlanetaryTransitItem, latitude: number, longitude: number):
    Promise<OccultationGenericProbe | undefined> {
    return new Promise<OccultationGenericProbe | undefined>((resolve) => {
      const lang = this.language()
      const event = occultationEventFromPlanetaryTransit(item, lang)
      const payload = JSON.stringify({
        eventId: event.id,
        planet: item.planet ?? event.occulter,
        jd: item.middleJd ?? item.jd ?? 0,
        latitude: latitude,
        longitude: longitude
      })
      this.port.requestInteractive('computePlanetaryTransitLocal', payload, (r: StellariumBridgeResponse) => {
        const raw = r as Object as PlanetaryTransitLocalResult
        if (raw.ok !== true) { resolve(undefined); return }
        const contacts = raw.geometricTransit === true
          ? occultationContactsForTransit(raw.firstContactJd, raw.secondContactJd,
            raw.middleJd ?? raw.jd, raw.thirdContactJd, raw.lastContactJd,
            raw.firstContactVisible, raw.secondContactVisible, raw.middleVisible,
            raw.thirdContactVisible, raw.lastContactVisible)
          : []
        resolve({
          title: event.title,
          lines: planetaryTransitLocalLines(raw, lang),
          visible: raw.localVisible === true,
          eventId: event.id,
          kind: event.kind,
          contacts: contacts,
          eventContacts: event.contacts,
          eventKind: event.kind,
          eventSubtype: event.subtype,
          siteKey: event.kind + '|' + event.id
        })
      }, () => { resolve(undefined) })
    })
  }

  selectEclipseMode(mode: number): void {
    if (!Number.isInteger(mode) || mode < 0 || mode > 2) return
    if (this.astroStore.eclipseMode === mode) {
      if (mode === 2) {
        if (!this.astroStore.planetaryTransitLoaded && !this.astroStore.planetaryTransitLoading) this.loadPlanetaryTransits()
      } else if (this.astroStore.eclipseData.length === 0 && !this.astroStore.eclipseLoading) {
        this.loadEclipses()
      }
      return
    }
    if (this.astroStore.eclipseLoading) this.endForeground(WORKER_FG_ECLIPSES)
    if (this.astroStore.planetaryTransitLoading) {
      this.endForeground(WORKER_FG_PLANETARY_TRANSITS)
      this.cancelNativeJob('getPlanetaryTransits')
    }
    ++this.eclipseLoadSequence
    ++this.planetaryTransitRequestSequence
    this.astroStore.eclipseLoading = false
    this.astroStore.planetaryTransitLoading = false
    this.astroStore.planetaryTransitProgress = 0
    this.astroStore.planetaryTransitTotal = 0
    this.astroStore.eclipseProgress = 0
    this.astroStore.eclipseTotal = 0
    this.astroStore.eclipseError = ''
    this.astroStore.eclipseNote = ''
    this.astroStore.eclipseData = []
    this.resetEclipseDetailState()
    this.astroStore.eclipseMode = mode
    this.astroStore.eclipseKindFilter = mode === 0 ? 1 : (mode === 1 ? 2 : 0)
    this.astroStore.updateAstroCalcSnapshot()
    this.hooks.publishAstroPanelState()
    if (mode === 2) this.loadPlanetaryTransits()
    else this.loadEclipses()
  }

  // 日月食：桥查询未来日食 / 月食。地球观测点按月分片原生计算，原生每次只算
  // 一个朔望月并返回 pending/progress；requestLongRunning 轮询到完成为止，避免
  // 单条命令长时间占住 QtMainThread 触发 AMS BUSSINESS_THREAD_BLOCK_6S。
  loadEclipses(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const mode = this.astroStore.eclipseMode
    if (mode !== 0 && mode !== 1) return
    if (this.astroStore.eclipseLoading) return
    const kind = this.eclipseKindForMode(mode)
    this.astroStore.eclipseKindFilter = mode === 0 ? 1 : 2
    const cacheKey = this.eclipseCacheKey(mode)
    const cached = this.eclipseCache.get(mode)
    if (cached !== undefined && this.eclipseCacheKeys.get(mode) === cacheKey) {
      this.astroStore.eclipseData = cached.slice()
      this.astroStore.eclipseNote = this.eclipseCacheNotes.get(mode) ?? ''
      this.astroStore.eclipseError = ''
      this.astroStore.eclipseProgress = this.astroStore.eclipseTotal
      this.hooks.publishAstroPanelState()
      return
    }
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.eclipseLoadSequence
    this.resetEclipseDetailState()
    this.astroStore.eclipseLoading = true
    this.astroStore.eclipseError = ''
    this.astroStore.eclipseNote = ''
    this.astroStore.eclipseProgress = 0
    this.astroStore.eclipseTotal = 0
    this.hooks.publishAstroPanelState()
    this.resolveEclipseStartJD(requestId, (startJD: number) => {
      const options: EclipseOptions = { months: this.astroStore.eclipseMonths, kind }
      if (startJD > 0) options.jd = startJD
      this.beginForeground(WORKER_FG_ECLIPSES)
      port.requestLongRunning('getEclipses', JSON.stringify(options), (r: StellariumBridgeResponse) => {
        if (requestId !== this.eclipseLoadSequence) return
        this.endForeground(WORKER_FG_ECLIPSES)
        this.astroStore.eclipseLoading = false
        if (typeof r.observerPlanet === 'string' && r.observerPlanet.length > 0) {
          this.astroStore.observerPlanet = r.observerPlanet
          this.astroStore.observerPlanetZh = typeof r.observerPlanetZh === 'string' && r.observerPlanetZh.length > 0
            ? r.observerPlanetZh : planetZh(r.observerPlanet)
        }
        const note = typeof r.note === 'string' ? r.note : ''
        this.astroStore.eclipseNote = note
        if (r.ok === true && r.eclipses !== undefined) {
          const data = (r.eclipses as Array<EclipseItem>).slice()
          this.eclipseCache.set(mode, data)
          this.eclipseCacheKeys.set(mode, cacheKey)
          this.eclipseCacheNotes.set(mode, note)
          this.astroStore.eclipseData = data
          this.astroStore.eclipseProgress = this.astroStore.eclipseTotal
          this.hooks.publishAstroPanelState()
          return
        }
        this.astroStore.eclipseError = r.error ?? '星食计算未能完成，请重试。'
        this.hooks.publishAstroPanelState()
      }, () => {
        if (requestId !== this.eclipseLoadSequence) return
        this.endForeground(WORKER_FG_ECLIPSES)
        this.astroStore.eclipseLoading = false
        this.astroStore.eclipseProgress = 0
        this.astroStore.eclipseError = '星食计算时间较长，请缩短预测范围后重试。'
        this.hooks.publishAstroPanelState()
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.eclipseLoadSequence) return
        const completed = Number(progress.progress)
        const total = Number(progress.totalLunations)
        if (Number.isFinite(completed) && completed > 0) this.astroStore.eclipseProgress = completed
        if (Number.isFinite(total) && total > 0) this.astroStore.eclipseTotal = total
        this.hooks.publishAstroPanelState()
      }, 600, () => requestId !== this.eclipseLoadSequence)
    }, () => {
      if (requestId !== this.eclipseLoadSequence) return
      this.astroStore.eclipseLoading = false
      this.astroStore.eclipseProgress = 0
      this.astroStore.eclipseError = '无法读取当前系统时间，请重试。'
      this.hooks.publishAstroPanelState()
    })
  }

  reloadEclipses(): void {
    if (this.astroStore.eclipseLoading) this.endForeground(WORKER_FG_ECLIPSES)
    ++this.eclipseLoadSequence
    this.eclipseCache.clear()
    this.eclipseCacheKeys.clear()
    this.eclipseCacheNotes.clear()
    this.astroStore.eclipseLoading = false
    this.astroStore.eclipseProgress = 0
    this.astroStore.eclipseTotal = 0
    this.astroStore.eclipseData = []
    this.astroStore.eclipseError = ''
    this.astroStore.eclipseNote = ''
    this.resetEclipseDetailState()
    if (this.astroStore.eclipseMode !== 2) this.loadEclipses()
  }

  // 离开工具页/关闭面板：停止在途轮询并让原生丢弃分片任务。
  private cancelEclipsePolling(): void {
    if (!this.astroStore.eclipseLoading) return
    this.endForeground(WORKER_FG_ECLIPSES)
    ++this.eclipseLoadSequence
    this.astroStore.eclipseLoading = false
    this.astroStore.eclipseProgress = 0
    this.astroStore.eclipseTotal = 0
    if (this.astroStore.isEarthObserver()) {
      this.port.requestInteractive('getEclipses', JSON.stringify({ cancel: true }), () => {}, () => {})
    }
    this.hooks.publishAstroPanelState()
  }

  cancelAstroToolLoads(): void {
    this.cancelEclipsePolling()
    if (this.astroStore.planetaryTransitLoading) {
      this.endForeground(WORKER_FG_PLANETARY_TRANSITS)
      ++this.planetaryTransitRequestSequence
      this.cancelNativeJob('getPlanetaryTransits')
      this.astroStore.planetaryTransitLoading = false
      this.astroStore.planetaryTransitProgress = 0
      this.astroStore.planetaryTransitTotal = 0
    }
    this.resetEclipseDetailState()
    if (this.astroStore.rtsCalendarLoading) {
      ++this.rtsCalendarLoadSequence
      this.astroStore.rtsCalendarLoading = false
      this.astroStore.rtsCalendarProgress = 0
    }
    if (this.astroStore.graphLoading) {
      ++this.graphLoadSequence
      const activeCommand = this.activeGraphCommand
      this.activeGraphCommand = ''
      if (activeCommand.length > 0) this.cancelNativeJob(activeCommand)
      this.astroStore.graphLoading = false
      this.astroStore.observabilityProgress = ''
      this.astroStore.graphProgress = ''
    }
    if (this.astroStore.moonPhaseLoading) {
      ++this.moonPhaseRequestSequence
      this.moonPhaseLoadingDays = 0
      this.cancelNativeJob('getMoonPhases')
      this.astroStore.moonPhaseLoading = false
      this.astroStore.moonPhaseProgress = ''
    }
    if (this.astroStore.planetPairDistanceLoading) {
      ++this.planetPairDistanceRequestSequence
      this.cancelNativeJob('getPlanetPairDistanceCurve')
      this.astroStore.planetPairDistanceLoading = false
      this.astroStore.planetPairProgress = ''
    }
    if (this.astroStore.ephemerisLoading) {
      ++this.ephemerisLoadSequence
      this.cancelNativeJob('getEphemeris')
      this.astroStore.ephemerisLoading = false
      this.astroStore.ephemerisProgress = ''
    }
    if (this.astroStore.phenomenaLoading) {
      ++this.phenomenaRequestSequence
      this.cancelNativeJob('getPhenomena')
      this.astroStore.phenomenaLoading = false
      this.astroStore.phenomenaProgress = ''
    }
    if (this.astroStore.almanacLoading) {
      ++this.almanacRequestSequence
      this.astroStore.almanacLoading = false
      this.astroStore.almanacProgress = ''
    }
    this.hooks.cancelOccultationToolLoads()
    this.wutStore.cancelWutTargets()
  }

  private resolveEclipseStartJD(requestId: number, onReady: (startJD: number) => void, onFailure: () => void): void {
    if (this.astroStore.eclipseStartOffsetDays < 0) {
      onReady(dateToJD(this.astroStore.eclipseStartYear, this.astroStore.eclipseStartMonth, this.astroStore.eclipseStartDay, 0, 0))
      return
    }
    // 起始时间以设备当前系统时间为基准，不采用星图仿真时间。
    onReady(currentSystemJD() + this.astroStore.eclipseStartOffsetDays)
  }

  // 行星凌日：原生按合相/候选分片返回 pending/progress；requestLongRunning 轮询到完成，
  // 避免单条命令长时间占住 QtMainThread 触发 AMS 看门狗闪退。
  loadPlanetaryTransits(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const years = this.astroStore.planetaryTransitYears
    if (this.astroStore.planetaryTransitLoading) {
      // A tab re-entry or a duplicate host callback with the same range must not
      // restart the native slice job (a second payload with a fresh JD would flip
      // the native job key on every poll and the scan would never finish).
      if (this.planetaryTransitJobYears === years) return
      this.endForeground(WORKER_FG_PLANETARY_TRANSITS)
      ++this.planetaryTransitRequestSequence
      this.cancelNativeJob('getPlanetaryTransits')
      this.astroStore.planetaryTransitLoading = false
      this.astroStore.planetaryTransitProgress = 0
      this.astroStore.planetaryTransitTotal = 0
    }
    if (!this.astroStore.planetaryTransitLoaded) {
      const requestId = ++this.planetaryTransitRequestSequence
      this.planetaryTransitJobYears = years
      this.astroStore.planetaryTransitLoading = true
      this.astroStore.planetaryTransitError = ''
      this.astroStore.planetaryTransitProgress = 0
      this.astroStore.planetaryTransitTotal = 0
      this.hooks.publishAstroPanelState()
      const isCancelled = (): boolean => requestId !== this.planetaryTransitRequestSequence
      this.beginForeground(WORKER_FG_PLANETARY_TRANSITS)
      port.requestLongRunning('getPlanetaryTransits', JSON.stringify({
        years: years,
        jd: currentSystemJD()
      }), (r: StellariumBridgeResponse) => {
        if (requestId !== this.planetaryTransitRequestSequence) return
        this.endForeground(WORKER_FG_PLANETARY_TRANSITS)
        this.astroStore.planetaryTransitLoading = false
        this.planetaryTransitJobYears = -1
        this.astroStore.planetaryTransitProgress = this.astroStore.planetaryTransitTotal
        if (typeof r.observerPlanet === 'string' && r.observerPlanet.length > 0) {
          this.astroStore.observerPlanet = r.observerPlanet
          this.astroStore.observerPlanetZh = typeof r.observerPlanetZh === 'string' && r.observerPlanetZh.length > 0
            ? r.observerPlanetZh : planetZh(r.observerPlanet)
        }
        this.astroStore.planetaryTransitNote = typeof r.note === 'string' ? r.note : ''
        if (r.ok === true && r.planetaryTransits !== undefined) {
          this.astroStore.planetaryTransitData = r.planetaryTransits as Array<PlanetaryTransitItem>
          this.astroStore.planetaryTransitError = ''
        } else {
          this.astroStore.planetaryTransitError = r.error ?? '行星凌日计算未能完成，请重试。'
        }
        this.astroStore.planetaryTransitLoaded = true
        this.hooks.publishAstroPanelState()
      }, () => {
        if (requestId !== this.planetaryTransitRequestSequence) return
        this.endForeground(WORKER_FG_PLANETARY_TRANSITS)
        this.astroStore.planetaryTransitLoading = false
        this.planetaryTransitJobYears = -1
        this.astroStore.planetaryTransitLoaded = true
        this.astroStore.planetaryTransitError = '行星凌日计算时间较长，请缩短预测范围后重试。'
        this.hooks.publishAstroPanelState()
      }, (progress: StellariumBridgeResponse) => {
        if (requestId !== this.planetaryTransitRequestSequence) return
        const rawProgress = progress as Object as AstroProgressResponse
        const completed = Number(rawProgress.progress)
        const total = Number(rawProgress.total)
        if (Number.isFinite(completed) && completed >= 0) this.astroStore.planetaryTransitProgress = completed
        if (Number.isFinite(total) && total > 0) this.astroStore.planetaryTransitTotal = total
        this.hooks.publishAstroPanelState()
      }, 1800, isCancelled)
    }
  }

  // 天象预报：桥查询两目标间的天象（合 / 冲 / 大距等；重试档 0/100/300）。
  loadPhenomena(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.phenomenaRequestSequence
    this.astroStore.phenomenaData = []
    this.astroStore.phenomenaHint = ''
    this.astroStore.phenomenaProgress = '正在计算天象…'
    this.astroStore.phenomenaLoading = true
    const options: PhenomenaOptions = {
      bodyA: this.astroStore.phenomenaPrimary,
      bodyB: this.astroStore.phenomenaTarget,
      days: this.astroStore.phenomenaDays,
      jd: currentSystemJD(),
      startOffsetMonths: this.astroStore.phenomenaStartOffsetMonths,
      maxSeparation: this.astroStore.phenomenaMaxSeparation,
      includeOppositions: this.astroStore.phenomenaIncludeOppositions,
      includePerihelionAphelion: this.astroStore.phenomenaIncludePerihelionAphelion,
      includeElongationsQuadratures: this.astroStore.phenomenaIncludeElongationsQuadratures,
      includeStations: this.astroStore.phenomenaIncludeStations,
    }
    port.requestLongRunning('getPhenomena', JSON.stringify(options), (r: StellariumBridgeResponse) => {
      if (requestId !== this.phenomenaRequestSequence) return
      this.astroStore.phenomenaLoading = false
      this.astroStore.phenomenaProgress = ''
      if (r.ok === true && r.phenomena !== undefined) {
        this.astroStore.phenomenaData = r.phenomena as Array<PhenomenonItem>
        if (this.astroStore.phenomenaData.length === 0) this.astroStore.phenomenaHint = '所选时段内没有符合角距条件的天象。'
      } else {
        this.astroStore.phenomenaHint = r.error ?? '暂时无法完成天象计算，请稍后重试。'
      }
    }, () => {
      if (requestId !== this.phenomenaRequestSequence) return
      this.astroStore.phenomenaLoading = false
      this.astroStore.phenomenaProgress = ''
      this.astroStore.phenomenaHint = '计算时间较长，请缩短预测范围或减少比较对象后重试。'
    }, (progress: StellariumBridgeResponse) => {
      if (requestId !== this.phenomenaRequestSequence) return
      const done = Number(progress.progress ?? 0)
      const total = Number(progress.totalSamples ?? 0)
      if (total > 0) this.astroStore.phenomenaProgress = '正在扫描天象：' + done.toString() + ' / ' + total.toString()
    }, 1200, () => requestId !== this.phenomenaRequestSequence)
  }

  // 今晚观测：先取今晚事件（首段）并同步桌面卡片快照，再联动 Wut 目标加载。
  loadTonightAstro(): void {
    const port = this.port
    if (port === null) {
      return
    }
    if (this.astroStore.tonightAstro === null) {
      port.requestInteractive('getTonightEvents', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
        if (r.ok === true && r.tonight !== undefined) {
          this.astroStore.tonightAstro = r.tonight as TonightEvents
          this.hooks.persistAlmanacCardSnapshot()
        }
      })
    }
    this.wutStore.loadWutTargets()
  }

  // 年历：桥查询当日天文历（日出日落、月相、四季节点等）。
  loadAlmanac(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.almanacRequestSequence
    this.astroStore.almanacSeasons = []
    this.astroStore.almanacSolarTerms = []
    this.astroStore.almanacSeasonYear = ''
    this.astroStore.almanacData = new Map()
    this.astroStore.almanacError = ''
    this.astroStore.almanacLoading = true
    port.requestInteractive('getAlmanac', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      if (requestId !== this.almanacRequestSequence) return
      this.astroStore.almanacLoading = false
      if (r.ok === true && r.almanac !== undefined) {
        const av = r.almanac as Record<string, Object>
        const textValue = (name: string): string => av[name + 'Text'] !== undefined ? String(av[name + 'Text']) : (av[name] !== undefined ? String(av[name]) : '0')
        const data = new Map<string, string>()
        data.set('sunRise', textValue('sunRise'))
        data.set('sunTransit', textValue('sunTransit'))
        data.set('sunSet', textValue('sunSet'))
        data.set('moonRise', textValue('moonRise'))
        data.set('moonTransit', textValue('moonTransit'))
        data.set('moonSet', textValue('moonSet'))
        data.set('civilRise', textValue('civilRise'))
        data.set('civilSet', textValue('civilSet'))
        data.set('nauticalRise', textValue('nauticalRise'))
        data.set('nauticalSet', textValue('nauticalSet'))
        data.set('astronomicalRise', textValue('astronomicalRise'))
        data.set('astronomicalSet', textValue('astronomicalSet'))
        data.set('daylightHours', av['daylightHours'] !== undefined ? String(av['daylightHours']) : '')
        data.set('nightHours', av['nightHours'] !== undefined ? String(av['nightHours']) : '')
        data.set('moonPhase', av['moonPhase'] !== undefined ? String(av['moonPhase']) : '0')
        if (typeof av['observerPlanet'] === 'string' && (av['observerPlanet'] as string).length > 0) {
          this.astroStore.observerPlanet = av['observerPlanet'] as string
          this.astroStore.observerPlanetZh = typeof av['observerPlanetZh'] === 'string' && (av['observerPlanetZh'] as string).length > 0
            ? (av['observerPlanetZh'] as string) : planetZh(this.astroStore.observerPlanet)
        }
        this.astroStore.almanacCompanionNameZh = typeof av['companionNameZh'] === 'string' && (av['companionNameZh'] as string).length > 0
          ? (av['companionNameZh'] as string) : '月球'
        const solarDayVal = Number(av['solarDayHours'])
        this.astroStore.almanacSolarDayHours = Number.isFinite(solarDayVal) && solarDayVal > 0 ? solarDayVal : 24
        this.astroStore.almanacData = data
        if (Array.isArray(av['seasonEvents'])) this.astroStore.almanacSeasons = av['seasonEvents'] as Array<SeasonEvent>
        if (Array.isArray(av['solarTerms'])) this.astroStore.almanacSolarTerms = av['solarTerms'] as Array<SeasonEvent>
        if (av['seasonYear'] !== undefined) this.astroStore.almanacSeasonYear = String(av['seasonYear'])
        this.hooks.persistAlmanacCardSnapshot()
        if (this.astroStore.almanacData.size === 0) this.astroStore.almanacError = '当前没有可显示的年历数据。'
      } else {
        this.astroStore.almanacError = r.error ?? '年历计算失败，请点刷新后重试。'
      }
    }, () => {
      if (requestId !== this.almanacRequestSequence) return
      this.astroStore.almanacLoading = false
      this.astroStore.almanacError = '年历计算失败，请点刷新后重试。'
    })
  }

  // 日心黄道位置：桥查询各行星 / 彗星的日心黄道坐标（几何布局经 hooks 注入）。
  loadHeliocentricPositions(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.hecPositionsRequestSequence
    this.astroStore.hecPositions = []
    this.astroStore.hecPositionsError = ''
    this.astroStore.hecPositionsLoading = true
    const options: HeliocentricPositionOptions = {
      includeSelectedMinor: this.astroStore.hecIncludeSelectedMinor,
      includeBrightComets: this.astroStore.hecIncludeBrightComets,
      cometMagnitudeLimit: this.astroStore.hecCometMagnitudeLimit,
      jd: currentSystemJD()
    }
    port.requestInteractive('getHeliocentricEclipticPositions', JSON.stringify(options), (r: StellariumBridgeResponse) => {
      if (requestId !== this.hecPositionsRequestSequence) return
      this.astroStore.hecPositionsLoading = false
      if (r.ok === true && r.hecPositions !== undefined) {
        const positions = (r.hecPositions as Array<HeliocentricPosition>).map((p: HeliocentricPosition): HeliocentricPosition => ({
          name: p.name,
          englishName: p.englishName,
          latitude: p.latitude,
          longitude: p.longitude,
          distanceAU: p.distanceAU,
          isComet: p.isComet === true,
          isSelectedMinor: p.isSelectedMinor === true,
        }))
        this.astroStore.hecPositions = this.hooks.hecLayoutPositions(positions)
        this.astroStore.hecTime = r.hecTime ?? ''
        if (this.astroStore.hecPositions.length === 0) this.astroStore.hecPositionsError = '当前没有可显示的日心位置。'
      } else {
        this.astroStore.hecPositionsError = r.error ?? '日心黄道位置计算失败，请点刷新后重试。'
      }
    }, () => {
      if (requestId !== this.hecPositionsRequestSequence) return
      this.astroStore.hecPositionsLoading = false
      this.astroStore.hecPositionsError = '日心黄道位置计算失败，请点刷新后重试。'
    })
  }

  // 目录天体位置：按分类 / 星等筛选查询目录天体位置。
  loadCelestialPositions(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const port = this.port
    if (port === null) {
      return
    }
    const requestId = ++this.celestialPositionsRequestSequence
    this.astroStore.celestialPositions = []
    this.astroStore.celestialPositionsError = ''
    this.astroStore.celestialPositionsLoading = true
    const options: CelestialPositionOptions = {
      category: this.astroStore.celestialPositionCategory,
      horizontal: this.astroStore.celestialPositionHorizontal,
      magnitudeLimit: this.astroStore.celestialPositionMagnitude,
      maximumRows: 80,
      jd: currentSystemJD()
    }
    port.requestInteractive('getCelestialPositions', JSON.stringify(options), (r: StellariumBridgeResponse) => {
      if (requestId !== this.celestialPositionsRequestSequence) return
      this.astroStore.celestialPositionsLoading = false
      if (r.ok === true && r.celestialPositions !== undefined) {
        this.astroStore.celestialPositions = r.celestialPositions as Array<CelestialPosition>
        this.astroStore.celestialPositionTime = r.positionTime ?? ''
        if (this.astroStore.celestialPositions.length === 0) this.astroStore.celestialPositionsError = '当前筛选条件下没有可显示的目录天体。'
      } else {
        this.astroStore.celestialPositionsError = r.error ?? '目录天体位置计算失败，请点刷新后重试。'
      }
    }, () => {
      if (requestId !== this.celestialPositionsRequestSequence) return
      this.astroStore.celestialPositionsLoading = false
      this.astroStore.celestialPositionsError = '目录天体位置计算失败，请点刷新后重试。'
    })
  }

  // 月相加载器：桥查询未来月相序列（进行中且天数未变时跳过重复请求）。
  loadMoonPhases(): void {
    this.astroStore.updateAstroCalcSnapshot()
    const days = this.astroStore.moonPhaseDays
    if (this.astroStore.moonPhaseLoading && this.moonPhaseLoadingDays === days) return
    const port = this.port
    if (port === null) return
    const requestId = ++this.moonPhaseRequestSequence
    this.moonPhaseLoadingDays = days
    this.astroStore.moonPhaseData = []
    this.astroStore.moonPhaseError = ''
    this.astroStore.moonPhaseProgress = '正在计算月相…'
    this.astroStore.moonPhaseLoading = true
    const finish = (callback: () => void): void => {
      if (requestId !== this.moonPhaseRequestSequence) return
      callback()
    }
    // 90 天会在原生线程中逐日推进天体模型，不能使用普通交互命令的
    // 1.5 秒超时；长任务通道会持续读取异步结果，避免首次点击误报超时。
    port.requestLongRunning('getMoonPhases', JSON.stringify({ days: days, jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      finish(() => {
        this.astroStore.moonPhaseLoading = false
        this.astroStore.moonPhaseProgress = ''
        if (r.ok === true && r.moonPhases !== undefined) {
          this.astroStore.moonPhaseData = r.moonPhases as Array<MoonPhaseItem>
        } else {
          this.astroStore.moonPhaseError = r.error ?? '月相计算未能完成，请稍后重试。'
        }
      })
    }, (r: StellariumBridgeResponse) => {
      finish(() => {
        this.astroStore.moonPhaseLoading = false
        this.astroStore.moonPhaseProgress = ''
        this.astroStore.moonPhaseError = r.error ?? '月相计算等待超时，请稍后重试。'
      })
    }, (r: StellariumBridgeResponse) => {
      finish(() => {
        this.astroStore.moonPhaseError = ''
        const done = Number(r.progress ?? 0)
        const total = Number(r.totalDays ?? days)
        if (total > 0) this.astroStore.moonPhaseProgress = '正在计算月相：' + done.toString() + ' / ' + total.toString() + ' 天'
      })
    }, days >= 90 ? 600 : 240, () => requestId !== this.moonPhaseRequestSequence)
  }

  // 天文计算上下文加载器：桥查询当前系统时刻的观测地 / 恒星时 / 太阳月亮状态。
  loadAstroCalcContext(): void {
    if (this.astroContextRequestPending) return
    const port = this.port
    if (port === null) return
    this.astroContextRequestPending = true
    const requestId = ++this.astroContextRequestSequence
    port.requestInteractive('getAstroCalcContext', JSON.stringify({ jd: currentSystemJD() }), (r: StellariumBridgeResponse) => {
      this.astroContextRequestPending = false
      if (requestId !== this.astroContextRequestSequence) return
      if (r.ok !== true) {
        this.astroStore.astroContext = undefined
        return
      }
      const nextPlanet = typeof r.observerPlanet === 'string' && r.observerPlanet.length > 0 ? r.observerPlanet : 'Earth'
      const nextPlanetZh = typeof r.observerPlanetZh === 'string' && r.observerPlanetZh.length > 0
        ? r.observerPlanetZh : planetZh(nextPlanet)
      const prevPlanet = this.astroStore.observerPlanet
      if (prevPlanet.toLowerCase() !== nextPlanet.toLowerCase()) {
        this.tabResultCacheKeys.clear()
        this.astroStore.invalidateForPlanetChange(nextPlanet, nextPlanetZh)
        this.hooks.resetOccultationToolStores()
      } else {
        this.astroStore.observerPlanet = nextPlanet
        this.astroStore.observerPlanetZh = nextPlanetZh
      }
      this.astroStore.astroContext = {
        jd: r.jd as number,
        localTime: r.localTime as string,
        observerLocation: r.observerLocation as string,
        observerPlanet: nextPlanet,
        observerPlanetZh: nextPlanetZh,
        isEarth: r.isEarth !== false && nextPlanet.toLowerCase() === 'earth',
        companionName: typeof r.companionName === 'string' ? r.companionName : undefined,
        companionNameZh: typeof r.companionNameZh === 'string' ? r.companionNameZh : undefined,
        companionAltitude: r.companionAltitude !== undefined ? Number(r.companionAltitude) : undefined,
        companionAzimuth: r.companionAzimuth !== undefined ? Number(r.companionAzimuth) : undefined,
        companionIllumination: r.companionIllumination !== undefined ? Number(r.companionIllumination) : undefined,
        timeZone: r.timeZone as string,
        latitude: Number(r.latitude),
        longitude: Number(r.longitude),
        altitude: Number(r.altitude),
        meanSiderealTime: r.meanSiderealTime as string,
        apparentSiderealTime: r.apparentSiderealTime as string,
        meanSiderealHours: Number(r.meanSiderealHours),
        apparentSiderealHours: Number(r.apparentSiderealHours),
        equationOfTimeMinutes: Number(r.equationOfTimeMinutes),
        sunAltitude: Number(r.sunAltitude),
        sunAzimuth: Number(r.sunAzimuth),
        moonAltitude: Number(r.moonAltitude),
        moonAzimuth: Number(r.moonAzimuth),
        moonIllumination: Number(r.moonIllumination),
        offline: r.offline === true
      }
    }, () => {
      this.astroContextRequestPending = false
    })
  }

  // 在天文计算面板顶栏直接切换观测星体，立即清空缓存并重算当前页签。
  switchObserverPlanet(planetEn: string): void {
    const normalized = planetEn.trim()
    if (normalized.length === 0) return
    if (this.astroStore.observerPlanet.toLowerCase() === normalized.toLowerCase()) return
    const port = this.port
    if (port === null) return
    const zh = planetZh(normalized)
    this.astroStore.planetSwitching = true
    port.requestInteractive('setObserverPlanet', normalized, (r: StellariumBridgeResponse) => {
      this.astroStore.planetSwitching = false
      if (r.ok === true) {
        this.tabResultCacheKeys.clear()
        this.astroStore.invalidateForPlanetChange(normalized, zh)
        this.hooks.resetOccultationToolStores()
        this.astroContextRequestPending = false
        this.loadAstroCalcContext()
        this.loadAstroTab(this.astroStore.astroTab, true)
        this.hooks.refreshState()
        this.hooks.flashHint('已切换观测星体：' + zh)
      } else {
        this.hooks.flashHint(r.error ?? '切换观测星体失败')
      }
    }, () => {
      this.astroStore.planetSwitching = false
      this.hooks.flashHint('切换观测星体失败，请重试')
    })
  }

  // 宿主关闭天文面板时作废在途上下文请求：只递增序号、不复位 pending。
  cancelAstroCalcContext(): void {
    ++this.astroContextRequestSequence
  }

  // 构建页签缓存键：覆盖观测星体、观测地、模拟时刻（按小时分桶）、选中天体与页签核心参数。
  private buildTabCacheKey(id: number): string {
    const ctx = this.astroStore.astroContext
    const planetKey = this.astroStore.observerPlanet || 'Earth'
    const loc = ctx !== undefined ? (ctx.observerLocation ?? '') : ''
    const jdBucket = Math.floor(currentSystemJD() * 24).toString()
    const sel = this.hooks.selectedObjectName()
    const base = `${id}|${planetKey}|${loc}|${jdBucket}|${sel}`
    if (id === 0) {
      return `${base}|${this.astroStore.positionMode}|${this.astroStore.celestialPositionCategory}|${this.astroStore.celestialPositionMagnitude}|${this.astroStore.celestialPositionHorizontal}`
    }
    if (id === 1) {
      return `${base}|${this.astroStore.ephemerisMode}|${this.astroStore.ephemerisDays}|${this.astroStore.ephemerisStepHours}|${this.astroStore.ephemerisStartOffsetDays}|${this.astroStore.ephemerisPrimary}|${this.astroStore.ephemerisSecondary}`
    }
    if (id === 3) {
      return `${base}|${this.astroStore.phenomenaPrimary}|${this.astroStore.phenomenaTarget}|${this.astroStore.phenomenaDays}|${this.astroStore.phenomenaStartOffsetMonths}|${this.astroStore.phenomenaMaxSeparation}|${this.astroStore.phenomenaIncludeOppositions}|${this.astroStore.phenomenaIncludePerihelionAphelion}|${this.astroStore.phenomenaIncludeElongationsQuadratures}|${this.astroStore.phenomenaIncludeStations}`
    }
    if (id === 4) {
      return `${base}|${this.astroStore.graphMode}|${this.astroStore.graphStartOffsetDays}|${this.astroStore.altAzHours}|${this.astroStore.observabilityDays}|${this.astroStore.lunarElongationDays}|${this.astroStore.planetTimeSeriesDays}`
    }
    if (id === 5) {
      return `${base}|${this.wutStore.wutCategory}|${this.wutStore.wutPeriod}|${this.wutStore.wutMinAltitude}|${this.wutStore.wutMaxMagnitude}|${this.wutStore.wutDirection}`
    }
    if (id === 6) {
      return `${base}|${this.astroStore.planetCalcMode}|${this.astroStore.planetPairFirst}|${this.astroStore.planetPairSecond}|${this.astroStore.planetPairDays}|${this.astroStore.planetPairStepDays}`
    }
    if (id === 7) {
      return `${base}|${this.astroStore.eclipseMode}|${this.astroStore.eclipseMonths}|${this.astroStore.eclipseStartOffsetDays}|${this.astroStore.planetaryTransitYears}`
    }
    if (id === 10) {
      return `${base}|${this.hooks.satelliteTransitCacheKey()}`
    }
    if (id === 11) {
      return `${base}|${this.hooks.occultationForecastCacheKey()}`
    }
    if (id === 9) {
      return `${base}|${this.astroStore.moonPhaseDays}`
    }
    return base
  }

  private hasTabData(id: number): boolean {
    if (id === 0) {
      if (this.astroStore.positionMode === 0) return this.astroStore.planetPositions.length > 0
      if (this.astroStore.positionMode === 1) return this.astroStore.hecPositions.length > 0
      return this.astroStore.celestialPositions.length > 0
    }
    if (id === 1) return this.astroStore.ephemerisData.length > 0
    if (id === 2) return this.astroStore.rtsData.size > 0
    if (id === 3) return this.astroStore.phenomenaData.length > 0 || this.astroStore.phenomenaHint.length > 0
    if (id === 4) {
      if (this.astroStore.graphMode === 2) return this.astroStore.annualElevationData.length > 0
      if (this.astroStore.graphMode === 3) return this.astroStore.observabilityData.length > 0
      if (this.astroStore.graphMode === 4) return this.astroStore.lunarElongationData.length > 0
      if (this.astroStore.graphMode === 5) return this.astroStore.planetTimeSeriesData.length > 0
      return this.astroStore.altAzCurve.length > 0
    }
    if (id === 5) return this.astroStore.tonightAstro !== null && this.wutStore.wutHasResult
    if (id === 6) return this.astroStore.planetCalcMode === 1 ? this.astroStore.planetPairDistanceData.length > 0 : this.astroStore.planetCalcData.length > 0
    if (id === 7) {
      if (this.astroStore.eclipseMode === 2) return this.astroStore.planetaryTransitLoaded
      return this.astroStore.eclipseData.length > 0
    }
    if (id === 10) return this.hooks.hasSatelliteTransitData()
    if (id === 11) return this.hooks.hasOccultationForecastData()
    if (id === 8) return this.astroStore.almanacData.size > 0
    if (id === 9) return this.astroStore.moonPhaseData.length > 0
    return false
  }

  // 标签页分发：优先命中同上下文/参数缓存（0ms 秒开），否则按当前子标签与模式触发加载。
  loadAstroTab(id: number, force: boolean = false): void {
    this.astroStore.updateAstroCalcSnapshot()
    if (this.astroStore.astroContext === undefined) {
      this.loadAstroCalcContext()
    }
    const cacheKey = this.buildTabCacheKey(id)
    if (!force && this.tabResultCacheKeys.get(id) === cacheKey && this.hasTabData(id)) {
      return
    }
    this.tabResultCacheKeys.set(id, cacheKey)
    if (id === 0) {
      if (this.astroStore.positionMode === 0) {
        this.loadPlanetPositions()
      }
      else if (this.astroStore.positionMode === 1) this.loadHeliocentricPositions()
      else this.loadCelestialPositions()
    }
    else if (id === 1) this.loadEphemeris()
    else if (id === 2) this.loadRTS()
    else if (id === 3) this.loadPhenomena()
    else if (id === 4) {
      if (this.astroStore.graphMode === 2) this.loadAnnualElevation()
      else if (this.astroStore.graphMode === 3) this.loadObservabilityCalendar()
      else if (this.astroStore.graphMode === 4) this.loadLunarElongation()
      else if (this.astroStore.graphMode === 5) this.loadPlanetTimeSeries()
      else this.loadAltAzCurve()
    }
    else if (id === 5) this.loadTonightAstro()
    else if (id === 6) {
      if (this.astroStore.planetCalcMode === 1) this.loadPlanetPairDistance()
      else this.loadPlanetCalc()
    }
    else if (id === 7) {
      if (this.astroStore.eclipseMode === 2) this.loadPlanetaryTransits()
      else this.loadEclipses()
    }
    else if (id === 10) this.hooks.loadSatelliteTransits()
    else if (id === 11) this.hooks.loadOccultationForecasts()
    else if (id === 8) this.loadAlmanac()
    else if (id === 9) {
      this.loadMoonPhases()
    }
  }

}
