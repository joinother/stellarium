// 天文计算面板。
//
// 状态：astro 域数据在 AstroStore（@ObjectLink）；objectDetailStore / wutStore 亦 @ObjectLink；
// 夜视三色由宿主算好以 @Prop 传入；天文面板 Scroller 由宿主以普通成员传入（宿主仍需它做滚动复位与状态上报）。
// 宿主私有动作（加载器 load*、跳转 jumpTo*、目标选择器 open*Picker、导出、状态上报、以及占位的纯
// 标签/几何助手）全部通过注入的 AstroPanelHost 回调驱动，避免把桥接依赖搬进组件。
// 本文件不含 @BuilderParam，不含参数化 @Builder。

import { WutTarget, EphemerisRow, RtsCalendarDay, ObservabilityDay, PhenomenonItem, EclipseItem, PlanetaryTransitItem, MoonPhaseItem, SeasonEvent, HeliocentricPosition, CelestialPosition, SatelliteTransitItem, OccultationForecastItem, OccultationGenericProbe, ObservationPlanTargetInput } from '../../pages/StellariumTypes'
import { OccultationViewRequest } from '../../common/derive/occultationView'
import { OccultationEvent } from '../../common/derive/occultationEvents'
import { I18n } from '../../pages/I18n'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { uiFadeUpTransition } from '../../common/ui/UiMotion'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../common/ui/UiTypography'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { AstroStore } from '../../state/AstroStore'
import { SatelliteTransitStore } from '../../state/SatelliteTransitStore'
import { SatelliteTransitSavedStore } from '../../state/SatelliteTransitSavedStore'
import { MapDialogLayout, defaultMapDialogLayout } from '../../common/derive/mapChrome'
import { OccultationPredictStore } from '../../state/OccultationPredictStore'
import { OccultationCalendarStore } from '../../state/OccultationCalendarStore'
import { WutStore } from '../../state/WutStore'
import { ObjectDetailStore } from '../../state/ObjectDetailStore'
import { SessionToolStore } from '../../state/SessionToolStore'
import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstroSelectionGuide } from './AstroGuides'
import { AstroGraph } from './features/AstroGraph'
import { getIcon } from '../../common/ui/ShellIcons'
import { AstroCalcHub } from './hub/AstroCalcHub'
import { AstroEclipseTransit } from './features/AstroEclipseTransit'
import { AstroSatelliteTransits } from './features/AstroSatelliteTransits'
import { AstroOccultationCalc } from './features/AstroOccultationCalc'
import { AstroAlmanac } from './features/AstroAlmanac'
import { AstroEphemeris } from './features/AstroEphemeris'
import { AstroMoonPhases } from './features/AstroMoonPhases'
import { AstroPhenomena } from './features/AstroPhenomena'
import { AstroPlanetCalc } from './features/AstroPlanetCalc'
import { AstroPlanetPositions } from './features/AstroPlanetPositions'
import { AstroRts } from './features/AstroRts'
import { AstroTonight } from './features/AstroTonight'
import { astroToolDescription, astroToolGroupTitle, astroToolTitle } from '../../common/derive/astroHub'
import { planetZh } from '../../common/derive/labels'
import { EclipseLocalProbeResult } from '../../state/AstronomyCalendarEvent'

export interface AstroPanelHost {
  almanacHoursLabel: (key: string) => string
  altAzMaxLabel: () => string
  altAzMidpointLabel: () => string
  altAzNowLabel: () => string
  altAzRangeLabel: () => string
  altAzVisibleHours: () => string
  altBarHeight: (alt: number | undefined) => number
  altBarWidth: () => number
  altCurveSegmentWidth: () => number
  altitudeCurveColor: (altitude: number | undefined, color: ResourceColor) => ResourceColor
  annualBarHeight: (altitude: number | undefined) => number
  annualBarWidth: () => number
  annualMaxLabel: () => string
  astroNeedsSelectedObject: () => boolean
  azimuthNowLabel: () => string
  callNative: (name: string, payload?: string) => void
  celestialPositionSubtitle: (position: CelestialPosition) => string
  celestialPositionTitle: (position: CelestialPosition) => string
  chooseEclipseStartDate: () => void
  chooseEphemerisStartDate: () => void
  chooseGraphStartDate: () => void
  chooseRtsCalendarStartDate: () => void
  eclipseStartOptionLabel: (offsetDays: number) => string
  ephemerisStartOptionLabel: (offsetDays: number) => string
  exportCurrentAstroCsv: () => Promise<void>
  filteredEclipses: () => Array<EclipseItem>
  fmtClock: (s: string | undefined) => string
  fmtDateTime: (s: string | undefined) => string
  fmtEphemerisDate: (s: string | undefined) => string
  fmtNum: (v: number | undefined, digits: number, suffix: string) => string
  graphCustomStartLabel: () => string
  graphTargetLabel: () => string
  hasSelectedObject: () => boolean
  hecPointColor: (position: HeliocentricPosition) => string
  hecPointLeft: (position: HeliocentricPosition) => number
  hecPointTop: (position: HeliocentricPosition) => number
  hecTitle: (position: HeliocentricPosition) => string
  jdToDateStr: (jd: string) => string
  jumpToAlmanacSeason: (event: SeasonEvent) => void
  jumpToEphemerisRow: (row: EphemerisRow) => void
  jumpToJdSmooth: (jd: number, label: string) => void
  jumpToMoonPhase: (item: MoonPhaseItem) => void
  jumpToObservabilityDay: (day: ObservabilityDay) => void
  jumpToPhenomenon: (item: PhenomenonItem) => void
  jumpToRts: (key: string) => void
  jumpToRtsCalendar: (day: RtsCalendarDay) => void
  jumpToWutTarget: (target: WutTarget) => void
  loadAlmanac: () => void
  loadAltAzCurve: () => void
  loadAnnualElevation: () => void
  loadCelestialPositions: () => void
  loadEclipses: () => void
  loadEphemeris: () => void
  loadHeliocentricPositions: () => void
  loadLunarElongation: () => void
  loadMoonPhases: () => void
  loadObservabilityCalendar: () => void
  loadPhenomena: () => void
  loadPlanetCalc: () => void
  loadPlanetPairDistance: () => void
  loadPlanetPositions: () => void
  loadPlanetTimeSeries: () => void
  loadPlanetaryTransits: () => void
  loadRTS: () => void
  loadRtsCalendar: () => void
  loadTonightAstro: () => void
  loadWutTargets: () => void
  lunarElongationBarWidth: () => number
  lunarElongationClosestLabel: () => string
  lunarElongationLineTop: () => number
  lunarElongationNowLabel: () => string
  markRtsCalendarForRegeneration: () => void
  onScrollY: (offsetY: number) => void
  openAstroTargetPicker: () => void
  openEphemerisTargetPicker: () => void
  openGraphTargetPicker: () => void
  openRtsTargetPicker: () => void
  phenomenaBodyName: (body: string) => string
  planetPairBarWidth: () => number
  planetPairCurrentIndex: () => number
  planetPairSegmentWidth: () => number
  planetTimeSeriesBarWidth: () => number
  planetTimeSeriesSegmentWidth: () => number
  planetTimeSeriesValueLabel: (value: number | undefined, metric: string) => string
  publishAstroPanelState: () => void
  reloadCurrentGraph: () => void
  reloadEclipses: () => void
  rtsCalendarStartOptionLabel: (offsetDays: number) => string
  searchObject: (name: string, catalogModuleId?: string, exactSelectionPayload?: string, placement?: string) => void
  // Session continuation lives in the tonight tab, not the location panel.
  sessionExport: () => void
  sessionApply: () => void
  sessionHandoff: () => void
  selectAstroFilter: (key: string, value: string) => void
  selectAstroGroup: (group: number) => void
  selectAstroTab: (tab: number) => void
  selectEclipseMode: (mode: number) => void
  setOccultationLocalVisibleOnly: (enabled: boolean) => void
  gotoOccultationEvent: (e: EclipseItem, localOnly: boolean, label: string) => void
  viewPlanetaryTransit: (item: PlanetaryTransitItem, localOnly: boolean, phase?: string) => void
  probePlanetaryTransitLocal: (item: PlanetaryTransitItem, lat: number, lon: number) =>
    Promise<OccultationGenericProbe | undefined>
  queryEclipseAtLocation: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => Promise<EclipseLocalProbeResult | undefined>
  describePlace: (lat: number, lon: number) => string
  simulateEclipseAtLocation: (event: OccultationEvent, lat: number, lon: number, label: string, targetJd: number) => void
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
  setTransitMapOpen: (open: boolean) => void
  jumpToSatelliteTransit: (item: SatelliteTransitItem, localOnly: boolean) => void
  jumpToForecastEvent: (item: OccultationForecastItem, localOnly: boolean, phase?: string) => void
  probeOccultationLocalAt: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  applySatelliteSearchOptions: (satellites: Array<string>, targets: Array<string>, customIds: string,
    radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean) => void
  satelliteTransitSavedAction: (action: string, entryId: string, enabled: boolean) => void
  toggleSatelliteTransitEventInCalendar: (item: SatelliteTransitItem) => void
  toggleOccultationForecastEventInCalendar: (item: OccultationForecastItem) => void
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
  saveOccultationToCalendar: () => void
  setOccultationCalendarAutoLunar: (enabled: boolean) => void
  setOccultationCalendarEntryInCalendar: (entryId: string, enabled: boolean) => void
  removeOccultationCalendarEntry: (entryId: string) => void
  importEventTarget: (target: ObservationPlanTargetInput) => boolean
  switchObserverPlanet: (planetEn: string) => void
  openCalendarsPanel: () => void
  openAstroHub: () => void
  wutCategoryTitle: () => string
  wutTargetSubtitle: (target: WutTarget) => string
  wutTargetTitle: (target: WutTarget) => string
}

function noopAstroPanelHost(): AstroPanelHost {
  return {
    almanacHoursLabel: () => '',
    altAzMaxLabel: () => '',
    altAzMidpointLabel: () => '',
    altAzNowLabel: () => '',
    altAzRangeLabel: () => '',
    altAzVisibleHours: () => '',
    altBarHeight: () => 0,
    altBarWidth: () => 0,
    altCurveSegmentWidth: () => 0,
    altitudeCurveColor: () => '',
    annualBarHeight: () => 0,
    annualBarWidth: () => 0,
    annualMaxLabel: () => '',
    astroNeedsSelectedObject: () => false,
    azimuthNowLabel: () => '',
    callNative: () => {},
    celestialPositionSubtitle: () => '',
    celestialPositionTitle: () => '',
    chooseEclipseStartDate: () => {},
    chooseEphemerisStartDate: () => {},
    chooseGraphStartDate: () => {},
    chooseRtsCalendarStartDate: () => {},
    eclipseStartOptionLabel: () => '',
    ephemerisStartOptionLabel: () => '',
    exportCurrentAstroCsv: () => Promise.resolve(),
    filteredEclipses: () => [],
    fmtClock: () => '',
    fmtDateTime: () => '',
    fmtEphemerisDate: () => '',
    fmtNum: () => '',
    graphCustomStartLabel: () => '',
    graphTargetLabel: () => '',
    hasSelectedObject: () => false,
    hecPointColor: () => '',
    hecPointLeft: () => 0,
    hecPointTop: () => 0,
    hecTitle: () => '',
    jdToDateStr: () => '',
    jumpToAlmanacSeason: () => {},
    jumpToEphemerisRow: () => {},
    jumpToJdSmooth: () => {},
    jumpToMoonPhase: () => {},
    jumpToObservabilityDay: () => {},
    jumpToPhenomenon: () => {},
    jumpToRts: () => {},
    jumpToRtsCalendar: () => {},
    jumpToWutTarget: () => {},
    loadAlmanac: () => {},
    loadAltAzCurve: () => {},
    loadAnnualElevation: () => {},
    loadCelestialPositions: () => {},
    loadEclipses: () => {},
    loadEphemeris: () => {},
    loadHeliocentricPositions: () => {},
    loadLunarElongation: () => {},
    loadMoonPhases: () => {},
    loadObservabilityCalendar: () => {},
    loadPhenomena: () => {},
    loadPlanetCalc: () => {},
    loadPlanetPairDistance: () => {},
    loadPlanetPositions: () => {},
    loadPlanetTimeSeries: () => {},
    loadPlanetaryTransits: () => {},
    loadRTS: () => {},
    loadRtsCalendar: () => {},
    loadTonightAstro: () => {},
    loadWutTargets: () => {},
    lunarElongationBarWidth: () => 0,
    lunarElongationClosestLabel: () => '',
    lunarElongationLineTop: () => 0,
    lunarElongationNowLabel: () => '',
    markRtsCalendarForRegeneration: () => {},
    onScrollY: () => {},
    openAstroTargetPicker: () => {},
    openEphemerisTargetPicker: () => {},
    openGraphTargetPicker: () => {},
    openRtsTargetPicker: () => {},
    phenomenaBodyName: () => '',
    planetPairBarWidth: () => 0,
    planetPairCurrentIndex: () => 0,
    planetPairSegmentWidth: () => 0,
    planetTimeSeriesBarWidth: () => 0,
    planetTimeSeriesSegmentWidth: () => 0,
    planetTimeSeriesValueLabel: () => '',
    publishAstroPanelState: () => {},
    reloadCurrentGraph: () => {},
    reloadEclipses: () => {},
    rtsCalendarStartOptionLabel: () => '',
    searchObject: () => {},
    sessionExport: () => {},
    sessionApply: () => {},
    sessionHandoff: () => {},
    selectAstroFilter: () => {},
    selectAstroGroup: () => {},
    selectAstroTab: () => {},
    selectEclipseMode: () => {},
    setOccultationLocalVisibleOnly: () => {},
    gotoOccultationEvent: () => {},
    viewPlanetaryTransit: () => {},
    probePlanetaryTransitLocal: () => Promise.resolve(undefined),
    queryEclipseAtLocation: () => Promise.resolve(undefined),
    describePlace: () => '',
    simulateEclipseAtLocation: () => {},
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
    setTransitMapOpen: () => {},
    jumpToSatelliteTransit: () => {},
    jumpToForecastEvent: () => {},
    probeOccultationLocalAt: () => Promise.resolve(undefined),
    applySatelliteSearchOptions: () => {},
    satelliteTransitSavedAction: () => {},
    toggleSatelliteTransitEventInCalendar: () => {},
    toggleOccultationForecastEventInCalendar: () => {},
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
    openExternalUrl: () => {},
    saveOccultationToCalendar: () => {},
    setOccultationCalendarAutoLunar: () => {},
    setOccultationCalendarEntryInCalendar: () => {},
    removeOccultationCalendarEntry: () => {},
    importEventTarget: () => false,
    switchObserverPlanet: () => {},
    openCalendarsPanel: () => {},
    openAstroHub: () => {},
    wutCategoryTitle: () => '',
    wutTargetSubtitle: () => '',
    wutTargetTitle: () => ''
  }
}

@Component
export struct AstroPanel {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @Prop language: string = 'zh'
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  @ObjectLink store: AstroStore
  @ObjectLink satelliteTransitStore: SatelliteTransitStore
  @ObjectLink satelliteTransitSavedStore: SatelliteTransitSavedStore
  @ObjectLink occultationPredictStore: OccultationPredictStore
  @ObjectLink occultationCalendarStore: OccultationCalendarStore
  @ObjectLink wutStore: WutStore
  @ObjectLink objectDetailStore: ObjectDetailStore
  @ObjectLink sessionToolStore: SessionToolStore
  @State c: ThemeSlots = DEFAULT_SLOTS
  @State private contextExpanded: boolean = false
  @State private planetSwitcherExpanded: boolean = false
  scroller: Scroller = new Scroller()
  host: AstroPanelHost = noopAstroPanelHost()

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

  private quickObserverPlanets(): string[] {
    return ['Earth', 'Moon', 'Mars', 'Mercury', 'Venus', 'Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto']
  }

  private phenomenaBodyChoices(): string[] {
    const obs = (this.store.observerPlanet || 'Earth').toLowerCase()
    const all: string[] = ['all', 'Sun', 'Moon', 'Mercury', 'Venus', 'Earth', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto']
    return all.filter((b: string) => b === 'all' || b.toLowerCase() !== obs)
  }

  private isZhUi(): boolean {
    return I18n.getLanguage().toLowerCase().startsWith('zh')
  }

  private observerLat(): number {
    const ctx = this.store.astroContext
    const lat = ctx !== undefined ? ctx.latitude : undefined
    return lat !== undefined && Number.isFinite(lat) ? lat : 39.9
  }

  private observerLon(): number {
    const ctx = this.store.astroContext
    const lon = ctx !== undefined ? ctx.longitude : undefined
    return lon !== undefined && Number.isFinite(lon) ? lon : 116.4
  }

  private toolTitle(): string {
    return astroToolTitle(this.store.astroPage, this.isZhUi())
  }

  private toolDescription(): string {
    return astroToolDescription(this.store.astroPage, this.isZhUi())
  }

  private toolGroupTitle(): string {
    return astroToolGroupTitle(this.store.astroPage, this.isZhUi())
  }

  // Hub「已生成」徽标：只读各工具当前持有的结果，不触发任何计算。
  private readyPages(): string {
    const pages: string[] = []
    if (this.store.planetPositions.length > 0 || this.store.hecPositions.length > 0 || this.store.celestialPositions.length > 0) pages.push('positions')
    if (this.store.ephemerisData.length > 0) pages.push('ephemeris')
    if (this.store.rtsData.size > 0) pages.push('rts')
    if (this.store.phenomenaData.length > 0 || this.store.phenomenaHint.length > 0) pages.push('phenomena')
    if (this.store.altAzCurve.length > 0 || this.store.annualElevationData.length > 0 ||
      this.store.observabilityData.length > 0 || this.store.lunarElongationData.length > 0 ||
      this.store.planetTimeSeriesData.length > 0) pages.push('graph')
    if (this.store.tonightAstro !== null && this.wutStore.wutHasResult) pages.push('tonight')
    if (this.store.planetCalcData.length > 0 || this.store.planetPairDistanceData.length > 0) pages.push('planetCalc')
    if (this.store.eclipseData.length > 0 || this.store.planetaryTransitData.length > 0 ||
      this.store.planetaryTransitLoaded) pages.push('eclipseTransit')
    if (this.satelliteTransitStore.data.length > 0 || this.satelliteTransitStore.loaded) pages.push('satelliteTransits')
    if (this.occultationPredictStore.forecastData.length > 0 || this.occultationPredictStore.forecastLoaded ||
      this.occultationPredictStore.localData.length > 0 || this.occultationPredictStore.localLoaded) pages.push('occultationCalc')
    if (this.store.almanacData.size > 0) pages.push('almanac')
    if (this.store.moonPhaseData.length > 0) pages.push('moonPhases')
    return pages.join(',')
  }

  @Builder
  toolPageHeader() {
    Row({ space: 8 }) {
      Row() {
        Image(getIcon('chevron_right', false))
          .width(16)
          .height(16)
          .rotate({ angle: 180 })
          .supportSvg2(true)
          .colorFilter(tintMatrixFor(this.c.text))
      }
        .id('astro-hub-back')
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.c.softStrong)
        .borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => { this.host.openAstroHub() })

      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(this.toolTitle())
            .fontSize(this.fs(15))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.textStrong)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.toolGroupTitle())
            .fontSize(this.fs(9.5))
            .fontColor(this.c.sub)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
        }.width('100%').alignItems(VerticalAlign.Center)
        Text(this.toolDescription())
          .fontSize(this.fs(10.5))
          .fontColor(this.c.sub)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
    }
      .width('100%')
      .padding({ left: 2, right: 2, top: 2, bottom: 6 })
      .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 0 }) {
        if (this.store.astroPage === 'hub') {
          AstroCalcHub({
            store: this.store,
            language: I18n.getLanguage(),
            readyPages: this.readyPages(),
            contextText: this.store.astroContext !== undefined
              ? ((this.store.astroContext.observerLocation !== undefined && this.store.astroContext.observerLocation.length > 0
                  ? this.store.astroContext.observerLocation : this.store.observerPlanetZh)
                + ' · ' + this.host.fmtClock(this.store.astroContext.localTime)
                + ' · ☉ ' + this.host.fmtNum(this.store.astroContext.sunAltitude, 0, '°'))
              : '',
            onOpenTool: (tab: number) => { this.host.selectAstroTab(tab) },
            onSelectSection: (group: number) => { this.host.selectAstroGroup(group) }
          })
        } else {
          this.toolPageHeader()

        // 紧凑可折叠观测上下文栏 + 顶栏一键切换星体观测点 + 内联导出 CSV
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            // 观测星体快切胶囊（无需离开天文计算即可直切 地球 / 月球 / 火星 / 木星 / 土星 等）
            Row({ space: 4 }) {
              Text(this.store.planetSwitching ? '切换中…' : (this.store.observerPlanetZh + (this.planetSwitcherExpanded ? ' ▴' : ' ▾')))
                .fontSize(this.fs(11))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.store.isEarthObserver() ? this.c.accent : this.c.onAccent)
                .maxLines(1)
            }
              .id('astro-planet-switcher')
              .constraintSize({ minHeight: this.ch(30) })
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .backgroundColor(this.store.isEarthObserver() ? this.c.softStrong : this.c.accent)
              .border({ width: 0.6, color: this.c.accent })
              .borderRadius(UI_RADIUS_PILL)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                  this.planetSwitcherExpanded = !this.planetSwitcherExpanded
                })
              })

            Row({ space: 5 }) {
              Text(this.store.astroContext !== undefined
                ? ((this.store.astroContext.observerLocation !== undefined && this.store.astroContext.observerLocation.length > 0 ? this.store.astroContext.observerLocation : this.store.observerPlanetZh)
                  + ' · ' + this.host.fmtClock(this.store.astroContext.localTime)
                  + ' · ☉ ' + this.host.fmtNum(this.store.astroContext.sunAltitude, 0, '°'))
                : '离线天文计算')
                .fontSize(this.fs(11))
                .fontColor(this.c.text)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.contextExpanded ? '收起 ▴' : '详情 ▾')
                .fontSize(this.fs(10))
                .fontColor(this.c.accent)
                .maxLines(1)
            }
              .layoutWeight(1)
              .constraintSize({ minHeight: this.ch(30) })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                  this.contextExpanded = !this.contextExpanded
                })
              })

            Button(this.store.astroExporting ? '保存中…' : '导出')
              .fontSize(this.fs(10.5))
              .maxFontScale(1.2)
              .fontColor(this.c.text)
              .backgroundColor(this.c.bg)
              .borderRadius(UI_RADIUS_PILL)
              .constraintSize({ minHeight: this.ch(30) })
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .enabled(!this.store.astroExporting)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.host.exportCurrentAstroCsv() })
          }
            .width('100%')
            .alignItems(VerticalAlign.Center)

          if (this.planetSwitcherExpanded) {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text('切换观测星体（自动按目标星体视角重算星食、凌日、天象与年历）')
                  .fontSize(this.fs(10))
                  .fontColor(this.c.sub)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }.width('100%')
              Scroll() {
                Row({ space: 6 }) {
                  ForEach(this.quickObserverPlanets(), (pEn: string) => {
                    Text(planetZh(pEn))
                      .id('astro-planet-' + pEn)
                      .fontSize(this.fs(11.5))
                      .fontWeight(this.store.observerPlanet.toLowerCase() === pEn.toLowerCase() ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.store.observerPlanet.toLowerCase() === pEn.toLowerCase() ? this.c.onAccent : this.c.text)
                      .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.store.observerPlanet.toLowerCase() === pEn.toLowerCase() ? this.c.accent : this.c.bg)
                      .border({ width: 0.5, color: this.store.observerPlanet.toLowerCase() === pEn.toLowerCase() ? this.c.accent : this.c.border })
                      .borderRadius(UI_RADIUS_PILL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        this.host.switchObserverPlanet(pEn)
                        this.getUIContext().animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
                          this.planetSwitcherExpanded = false
                        })
                      })
                  }, (pEn: string) => pEn)
                }.padding({ left: 1, right: 2 })
              }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
            }
              .width('100%')
              .padding({ top: 4, bottom: 2 })
              .transition(uiFadeUpTransition())
          }

          if (this.contextExpanded && this.store.astroContext !== undefined) {
            Column({ space: 3 }) {
              Row()
                .width('100%').height(0.5).backgroundColor(this.c.border).margin({ top: 2, bottom: 2 })
              Row({ space: 6 }) {
                Text('时间 ' + this.host.fmtDateTime(this.store.astroContext.localTime) + ' · 时区 ' + (this.store.astroContext.timeZone ?? '--'))
                  .fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.store.astroContext.offline === true ? '离线计算' : '本地计算').fontSize(this.fs(10)).fontColor(this.c.accent)
              }.width('100%')
              Text('平恒星时 ' + (this.store.astroContext.meanSiderealTime ?? '--') + ' · 视恒星时 ' + (this.store.astroContext.apparentSiderealTime ?? '--') + ' · 时间方程 ' + this.host.fmtNum(this.store.astroContext.equationOfTimeMinutes, 2, ' 分钟'))
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('太阳 ' + this.host.fmtNum(this.store.astroContext.sunAltitude, 1, '°') + ' / ' + this.host.fmtNum(this.store.astroContext.sunAzimuth, 1, '°')
                + ' · 月亮 ' + this.host.fmtNum(this.store.astroContext.moonAltitude, 1, '°') + ' / ' + this.host.fmtNum(this.store.astroContext.moonAzimuth, 1, '°')
                + ' · 月面 ' + this.host.fmtNum(this.store.astroContext.moonIllumination, 1, '%'))
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.store.astroCalcSnapshot.length > 0) {
                Text('当前参数 · ' + this.store.astroCalcSnapshot)
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .transition(TransitionEffect.OPACITY)
          }
        }
          .width('100%')
          .padding({ left: 10, right: 8, top: 5, bottom: 5 })
          .backgroundColor(this.c.soft)
          .borderRadius(UI_RADIUS_CONTROL)
          .margin({ bottom: 8 })

        AstroSelectionGuide({
          visible: (this.store.astroTab === 2 || this.store.astroTab === 4 || (this.store.astroTab === 1 && this.store.ephemerisMode < 2)) && this.objectDetailStore.selectedName.length === 0,
          onOpenPicker: () => { this.host.openAstroTargetPicker() }
        })
        Column() {
          Column({ space: 0 }) {
            if (this.store.astroTab === 0) {
              AstroPlanetPositions({
                store: this.store,
                host: {
                  loadPlanetPositions: () => { this.host.loadPlanetPositions() },
                  loadHeliocentricPositions: () => { this.host.loadHeliocentricPositions() },
                  loadCelestialPositions: () => { this.host.loadCelestialPositions() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  hecTitle: (position: HeliocentricPosition) => this.host.hecTitle(position),
                  searchObject: (name: string) => { this.host.searchObject(name) },
                  celestialPositionTitle: (position: CelestialPosition) => this.host.celestialPositionTitle(position),
                  celestialPositionSubtitle: (position: CelestialPosition) => this.host.celestialPositionSubtitle(position)
                }
              })
            } else if (this.store.astroTab === 1) {
              AstroEphemeris({
                store: this.store,
                objectDetailStore: this.objectDetailStore,
                host: {
                  loadEphemeris: () => { this.host.loadEphemeris() },
                  openEphemerisTargetPicker: () => { this.host.openEphemerisTargetPicker() },
                  ephemerisStartOptionLabel: (offsetDays: number) => this.host.ephemerisStartOptionLabel(offsetDays),
                  chooseEphemerisStartDate: () => { this.host.chooseEphemerisStartDate() },
                  fmtEphemerisDate: (s: string | undefined) => this.host.fmtEphemerisDate(s),
                  fmtNum: (v: number | undefined, digits: number, suffix: string) => this.host.fmtNum(v, digits, suffix),
                  jumpToEphemerisRow: (row: EphemerisRow) => { this.host.jumpToEphemerisRow(row) }
                }
              })
            } else if (this.store.astroTab === 2) {
              AstroRts({
                store: this.store,
                host: {
                  loadRTS: () => { this.host.loadRTS() },
                  openRtsTargetPicker: () => { this.host.openRtsTargetPicker() },
                  hasSelectedObject: () => this.host.hasSelectedObject(),
                  jdToDateStr: (jd: string) => this.host.jdToDateStr(jd),
                  jumpToRts: (key: string) => { this.host.jumpToRts(key) },
                  markRtsCalendarForRegeneration: () => { this.host.markRtsCalendarForRegeneration() },
                  rtsCalendarStartOptionLabel: (offsetDays: number) => this.host.rtsCalendarStartOptionLabel(offsetDays),
                  chooseRtsCalendarStartDate: () => { this.host.chooseRtsCalendarStartDate() },
                  loadRtsCalendar: () => { this.host.loadRtsCalendar() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  jumpToRtsCalendar: (day: RtsCalendarDay) => { this.host.jumpToRtsCalendar(day) }
                }
              })
            } else if (this.store.astroTab === 3) {
              AstroPhenomena({
                store: this.store,
                host: {
                  loadPhenomena: () => { this.host.loadPhenomena() },
                  phenomenaBodyName: (body: string) => this.host.phenomenaBodyName(body),
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtNum: (v: number | undefined, digits: number, suffix: string) => this.host.fmtNum(v, digits, suffix),
                  jumpToPhenomenon: (item: PhenomenonItem) => { this.host.jumpToPhenomenon(item) }
                }
              })
            } else if (this.store.astroTab === 4) {
              AstroGraph({
                store: this.store,
                objectDetailStore: this.objectDetailStore,
                host: {
                  openGraphTargetPicker: () => { this.host.openGraphTargetPicker() },
                  loadPlanetTimeSeries: () => { this.host.loadPlanetTimeSeries() },
                  loadAltAzCurve: () => { this.host.loadAltAzCurve() },
                  loadObservabilityCalendar: () => { this.host.loadObservabilityCalendar() },
                  loadLunarElongation: () => { this.host.loadLunarElongation() },
                  loadAnnualElevation: () => { this.host.loadAnnualElevation() },
                  reloadCurrentGraph: () => { this.host.reloadCurrentGraph() },
                  chooseGraphStartDate: () => { this.host.chooseGraphStartDate() },
                  fmtNum: (v: number | undefined, digits: number, suffix: string) => this.host.fmtNum(v, digits, suffix),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  altitudeCurveColor: (altitude: number | undefined, color: ResourceColor) => this.host.altitudeCurveColor(altitude, color),
                  altCurveSegmentWidth: () => this.host.altCurveSegmentWidth(),
                  altBarHeight: (alt: number | undefined) => this.host.altBarHeight(alt),
                  altBarWidth: () => this.host.altBarWidth(),
                  altAzRangeLabel: () => this.host.altAzRangeLabel(),
                  altAzNowLabel: () => this.host.altAzNowLabel(),
                  altAzMaxLabel: () => this.host.altAzMaxLabel(),
                  altAzMidpointLabel: () => this.host.altAzMidpointLabel(),
                  altAzVisibleHours: () => this.host.altAzVisibleHours(),
                  azimuthNowLabel: () => this.host.azimuthNowLabel(),
                  annualBarHeight: (altitude: number | undefined) => this.host.annualBarHeight(altitude),
                  annualBarWidth: () => this.host.annualBarWidth(),
                  annualMaxLabel: () => this.host.annualMaxLabel(),
                  lunarElongationNowLabel: () => this.host.lunarElongationNowLabel(),
                  lunarElongationClosestLabel: () => this.host.lunarElongationClosestLabel(),
                  lunarElongationLineTop: () => this.host.lunarElongationLineTop(),
                  lunarElongationBarWidth: () => this.host.lunarElongationBarWidth(),
                  planetTimeSeriesValueLabel: (value: number | undefined, metric: string) => this.host.planetTimeSeriesValueLabel(value, metric),
                  planetTimeSeriesSegmentWidth: () => this.host.planetTimeSeriesSegmentWidth(),
                  planetTimeSeriesBarWidth: () => this.host.planetTimeSeriesBarWidth(),
                  graphTargetLabel: () => this.host.graphTargetLabel(),
                  graphCustomStartLabel: () => this.host.graphCustomStartLabel(),
                  jumpToObservabilityDay: (day: ObservabilityDay) => { this.host.jumpToObservabilityDay(day) }
                }
              })
            } else if (this.store.astroTab === 5) {
              AstroTonight({
                store: this.store,
                wutStore: this.wutStore,
                sessionToolStore: this.sessionToolStore,
                host: {
                  loadTonightAstro: () => { this.host.loadTonightAstro() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtNum: (v: number | undefined, digits: number, suffix: string) => this.host.fmtNum(v, digits, suffix),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  wutCategoryTitle: () => this.host.wutCategoryTitle(),
                  wutTargetTitle: (target: WutTarget) => this.host.wutTargetTitle(target),
                  wutTargetSubtitle: (target: WutTarget) => this.host.wutTargetSubtitle(target),
                  selectAstroFilter: (key: string, value: string) => { this.host.selectAstroFilter(key, value) },
                  loadWutTargets: () => { this.host.loadWutTargets() },
                  jumpToWutTarget: (target: WutTarget) => { this.host.jumpToWutTarget(target) },
                  jumpToJdSmooth: (jd: number, label: string) => { this.host.jumpToJdSmooth(jd, label) },
                  sessionExport: () => { this.host.sessionExport() },
                  sessionApply: () => { this.host.sessionApply() },
                  sessionHandoff: () => { this.host.sessionHandoff() }
                }
              })
            } else if (this.store.astroTab === 6) {
              AstroPlanetCalc({
                store: this.store,
                host: {
                  loadPlanetCalc: () => { this.host.loadPlanetCalc() },
                  loadPlanetPairDistance: () => { this.host.loadPlanetPairDistance() },
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  callNative: (name: string, payload?: string) => { this.host.callNative(name, payload) },
                  planetPairSegmentWidth: () => this.host.planetPairSegmentWidth(),
                  planetPairBarWidth: () => this.host.planetPairBarWidth(),
                  planetPairCurrentIndex: () => this.host.planetPairCurrentIndex()
                }
              })
            } else if (this.store.astroTab === 7) {
              AstroEclipseTransit({
                store: this.store,
                language: this.language,
                detailEventId: this.store.detailEventId,
                earthMapUri: this.earthMapUri,
                onlineMapAllowed: this.onlineMapAllowed,
                localGlobeAllowed: this.localGlobeAllowed,
                mapDialog: this.mapDialog,
                host: {
                  selectEclipseMode: (mode: number) => { this.host.selectEclipseMode(mode) },
                  setOccultationLocalVisibleOnly: (enabled: boolean) => { this.host.setOccultationLocalVisibleOnly(enabled) },
                  reloadEclipses: () => { this.host.reloadEclipses() },
                  loadPlanetaryTransits: () => { this.host.loadPlanetaryTransits() },
                  eclipseStartOptionLabel: (offsetDays: number) => this.host.eclipseStartOptionLabel(offsetDays),
                  chooseEclipseStartDate: () => { this.host.chooseEclipseStartDate() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  jumpToJdSmooth: (jd: number, label: string) => this.host.jumpToJdSmooth(jd, label),
                  openOccultationDetail: (eventId: string) => { this.host.openOccultationDetail(eventId) },
                  closeOccultationDetail: () => { this.host.closeOccultationDetail() },
                  setTransitMapOpen: (open: boolean) => { this.host.setTransitMapOpen(open) },
                  openExternalMap: (name: string, lat: number, lon: number) => { this.host.openExternalMap(name, lat, lon) },
                  gotoOccultationEvent: (e: EclipseItem, localOnly: boolean, label: string) => {
                    this.host.gotoOccultationEvent(e, localOnly, label)
                  },
                  viewPlanetaryTransit: (item: PlanetaryTransitItem, localOnly: boolean, phase?: string) => {
                    this.host.viewPlanetaryTransit(item, localOnly, phase)
                  },
                  executeOccultationView: (request: OccultationViewRequest) => {
                    this.host.executeOccultationView(request)
                  },
                  probePlanetaryTransitLocal: (item: PlanetaryTransitItem, lat: number, lon: number) => {
                    return this.host.probePlanetaryTransitLocal(item, lat, lon)
                  },
                  queryEclipseAtLocation: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => this.host.queryEclipseAtLocation(kind, jd, lat, lon),
                  describePlace: (lat: number, lon: number) => this.host.describePlace(lat, lon),
                  simulateEclipseAtLocation: (event: OccultationEvent, lat: number, lon: number, label: string, targetJd: number) => { this.host.simulateEclipseAtLocation(event, lat, lon, label, targetJd) },
                  importEventTarget: (target: ObservationPlanTargetInput) => this.host.importEventTarget(target)
                }
              })
            } else if (this.store.astroTab === 10) {
              AstroSatelliteTransits({
                satelliteStore: this.satelliteTransitStore,
                satelliteTransitSavedStore: this.satelliteTransitSavedStore,
                occultationStore: this.occultationPredictStore,
                occultationCalendarStore: this.occultationCalendarStore,
                language: this.language,
                observerPlanet: this.store.observerPlanet,
                observerLat: this.observerLat(),
                observerLon: this.observerLon(),
                earthMapUri: this.earthMapUri,
                onlineMapAllowed: this.onlineMapAllowed,
                localGlobeAllowed: this.localGlobeAllowed,
                mapDialog: this.mapDialog,
                host: {
                  setOccultationLocalVisibleOnly: (enabled: boolean) => { this.host.setOccultationLocalVisibleOnly(enabled) },
                  loadSatelliteTransits: () => { this.host.loadSatelliteTransits() },
                  computeSatelliteLocal: () => { this.host.computeSatelliteLocal() },
                  selectOccultationEvent: (id: string) => { this.host.selectOccultationEvent(id) },
                  cycleOccultationEvent: (direction: number) => { this.host.cycleOccultationEvent(direction) },
                  setOccultationMapFilter: (filter: string) => { this.host.setOccultationMapFilter(filter) },
                  toggleOccultationMapLayer: (layer: string) => { this.host.toggleOccultationMapLayer(layer) },
                  setOccultationMapOpen: (open: boolean) => { this.host.setOccultationMapOpen(open) },
                  jumpToSatelliteTransit: (item: SatelliteTransitItem, localOnly: boolean) => { this.host.jumpToSatelliteTransit(item, localOnly) },
                  probeOccultationLocalAt: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
                    return this.host.probeOccultationLocalAt(lat, lon)
                  },
                  describePlace: (lat: number, lon: number): string => this.host.describePlace(lat, lon),
                  applySatelliteSearchOptions: (satellites: Array<string>, targets: Array<string>, customIds: string,
                    radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean) => {
                    this.host.applySatelliteSearchOptions(satellites, targets, customIds, radiusKm, days,
                      minAltitudeDeg, localVisibleOnly)
                  },
                  satelliteTransitSavedAction: (action: string, entryId: string, enabled: boolean): void => {
                    this.host.satelliteTransitSavedAction(action, entryId, enabled)
                  },
                  toggleSatelliteTransitEventInCalendar: (item: SatelliteTransitItem) => {
                    this.host.toggleSatelliteTransitEventInCalendar(item)
                  },
                  toggleOccultationForecastEventInCalendar: () => {},
                  openExternalMap: (name: string, lat: number, lon: number) => { this.host.openExternalMap(name, lat, lon) },
                  executeOccultationView: (request: OccultationViewRequest) => { this.host.executeOccultationView(request) },
                  openOccultationDetail: (eventId: string) => { this.host.openOccultationDetail(eventId) },
                  closeOccultationDetail: () => { this.host.closeOccultationDetail() },
                  openOccultationOptions: () => { this.host.openOccultationOptions() },
                  closeOccultationOptions: () => { this.host.closeOccultationOptions() },
                  openExternalUrl: (url: string) => { this.host.openExternalUrl(url) },
                  saveOccultationToCalendar: () => {},
                  setOccultationCalendarAutoLunar: () => {},
                  setOccultationCalendarEntryInCalendar: () => {},
                  removeOccultationCalendarEntry: () => {},
                  importEventTarget: (target: ObservationPlanTargetInput) => this.host.importEventTarget(target)
                }
              })
            } else if (this.store.astroTab === 11) {
              AstroOccultationCalc({
                satelliteStore: this.satelliteTransitStore,
                satelliteTransitSavedStore: this.satelliteTransitSavedStore,
                occultationStore: this.occultationPredictStore,
                occultationCalendarStore: this.occultationCalendarStore,
                language: this.language,
                observerPlanet: this.store.observerPlanet,
                observerLat: this.observerLat(),
                observerLon: this.observerLon(),
                earthMapUri: this.earthMapUri,
                onlineMapAllowed: this.onlineMapAllowed,
                localGlobeAllowed: this.localGlobeAllowed,
                mapDialog: this.mapDialog,
                host: {
                  setOccultationLocalVisibleOnly: (enabled: boolean) => { this.host.setOccultationLocalVisibleOnly(enabled) },
                  loadOccultationForecasts: () => { this.host.loadOccultationForecasts() },
                  pickOccultationForecast: () => { this.host.pickOccultationForecast() },
                  removeImportedForecastData: () => { this.host.removeImportedForecastData() },
                  openExternalMap: (name: string, lat: number, lon: number) => { this.host.openExternalMap(name, lat, lon) },
                  executeOccultationView: (request: OccultationViewRequest) => { this.host.executeOccultationView(request) },
                  computeForecastLocal: () => { this.host.computeForecastLocal() },
                  selectOccultationEvent: (id: string) => { this.host.selectOccultationEvent(id) },
                  cycleOccultationEvent: (direction: number) => { this.host.cycleOccultationEvent(direction) },
                  setOccultationMapFilter: (filter: string) => { this.host.setOccultationMapFilter(filter) },
                  toggleOccultationMapLayer: (layer: string) => { this.host.toggleOccultationMapLayer(layer) },
                  setOccultationMapOpen: (open: boolean) => { this.host.setOccultationMapOpen(open) },
                  jumpToForecastEvent: (item: OccultationForecastItem, localOnly: boolean, phase?: string) => { this.host.jumpToForecastEvent(item, localOnly, phase) },
                  probeOccultationLocalAt: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
                    return this.host.probeOccultationLocalAt(lat, lon)
                  },
                  describePlace: (lat: number, lon: number): string => this.host.describePlace(lat, lon),
                  setOccultationForecastKindFilter: (filter: string) => { this.host.setOccultationForecastKindFilter(filter) },
                  startLocalPredict: () => { this.host.startLocalPredict() },
                  cancelLocalPredict: () => { this.host.cancelLocalPredict() },
                  setPredictKind: (kind: string) => { this.host.setPredictKind(kind) },
                  setPredictTargetType: (targetType: string) => { this.host.setPredictTargetType(targetType) },
                  applyPredictOptions: (days: number, magLimit: number, minAltitudeDeg: number, maxSunAltitudeDeg: number,
                    maxDistanceKm: number, minDurationSec: number, minDiameterKm: number, minDropMag: number,
                    objectQuery: string) => {
                    this.host.applyPredictOptions(days, magLimit, minAltitudeDeg, maxSunAltitudeDeg,
                      maxDistanceKm, minDurationSec, minDiameterKm, minDropMag, objectQuery)
                  },
                  openOccultationDetail: (eventId: string) => { this.host.openOccultationDetail(eventId) },
                  closeOccultationDetail: () => { this.host.closeOccultationDetail() },
                  openOccultationOptions: () => { this.host.openOccultationOptions() },
                  closeOccultationOptions: () => { this.host.closeOccultationOptions() },
                  openExternalUrl: (url: string) => { this.host.openExternalUrl(url) },
                  saveOccultationToCalendar: () => { this.host.saveOccultationToCalendar() },
                  toggleSatelliteTransitEventInCalendar: () => {},
                  toggleOccultationForecastEventInCalendar: (item: OccultationForecastItem) => {
                    this.host.toggleOccultationForecastEventInCalendar(item)
                  },
                  setOccultationCalendarAutoLunar: (enabled: boolean) => { this.host.setOccultationCalendarAutoLunar(enabled) },
                  setOccultationCalendarEntryInCalendar: (entryId: string, enabled: boolean) => { this.host.setOccultationCalendarEntryInCalendar(entryId, enabled) },
                  removeOccultationCalendarEntry: (entryId: string) => { this.host.removeOccultationCalendarEntry(entryId) },
                  importEventTarget: (target: ObservationPlanTargetInput) => this.host.importEventTarget(target)
                }
              })
            } else if (this.store.astroTab === 8) {
              AstroAlmanac({
                store: this.store,
                host: {
                  loadAlmanac: () => { this.host.loadAlmanac() },
                  openCalendarsPanel: () => { this.host.openCalendarsPanel() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  jdToDateStr: (jd: string) => this.host.jdToDateStr(jd),
                  almanacHoursLabel: (key: string) => this.host.almanacHoursLabel(key),
                  jumpToAlmanacSeason: (event: SeasonEvent) => { this.host.jumpToAlmanacSeason(event) }
                }
              })
            } else {
              AstroMoonPhases({
                store: this.store,
                host: {
                  loadMoonPhases: () => { this.host.loadMoonPhases() },
                  fmtDateTime: (s: string | undefined) => this.host.fmtDateTime(s),
                  fmtClock: (s: string | undefined) => this.host.fmtClock(s),
                  jumpToMoonPhase: (item: MoonPhaseItem) => { this.host.jumpToMoonPhase(item) }
                }
              })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').alignItems(HorizontalAlign.Start)
          .id('astro-content').opacity(this.store.astroContentOpacity).translate({ x: this.store.astroContentOffsetX })
        }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
