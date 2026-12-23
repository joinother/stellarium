// 食凌现象工具页：日食 / 月食 / 行星凌日三模式。
// 日/月食列表与详情复用天象日历的封面 item（CalendarEclipseItemCard）与详情布局
// （头图、观测说明、正文、食域地图卡、成因简析与日食安全观看提示）。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroEclipseTransitHost。

import { Theme } from '@kit.ArkUI'
import { EclipseItem, ObservationPlanTargetInput, PlanetaryTransitItem, OccultationGenericProbe } from '../../../pages/StellariumTypes'
import {
  observationPlanTargetFromEclipse,
  observationPlanTargetFromPlanetaryTransit
} from '../../../common/derive/observingPlan'
import { I18n } from '../../../pages/I18n'
import { OccultationTransitDiagram } from '../OccultationTransitDiagram'
import { OccultationMapPreview } from '../OccultationMapPreview'
import { CalendarEclipsePetalModal } from '../../calendar/CalendarEclipsePetalModal'
import { OccultationMapLayerFlags, OccultationMapOverlay } from '../../../common/derive/occultationMap'
import { mapSceneController } from '../../../capability/MapSceneController'
import { OccultationViewRequest, occultationViewFromMapSelection } from '../../../common/derive/occultationView'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { ModalScrim } from '../../../common/ui/ModalDialog'
import { InfoTipButton } from '../../../common/ui/InfoTipButton'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { CalendarEclipseItemCard } from '../../calendar/CalendarEclipseItemCard'
import { CalendarEclipseMapCard } from '../../calendar/CalendarEventVisuals'
import {
  AstronomyCalendarEvent,
  EclipseLocalProbeResult,
  calendarEventTime
} from '../../../state/AstronomyCalendarEvent'
import {
  calendarEclipseScienceNote,
  calendarSolarEclipseSafetyNote,
  calendarText
} from '../../../state/AstronomyCalendarText'
import {
  astroEclipseCalendarEvent,
  astroEclipseIsEarth
} from '../../../common/derive/astroEclipse'
import { OccultationEvent, occultationEventFromEclipse, occultationEventFromPlanetaryTransit, occultationVisibilityHint } from '../../../common/derive/occultationEvents'
import { OccultationContact } from '../../../common/derive/occultationContacts'
import { OccultationContactStrip } from '../../../common/ui/OccultationContactStrip'
import { MapDialogLayout, defaultMapDialogLayout } from '../../../common/derive/mapChrome'

export interface AstroEclipseTransitHost {
  selectEclipseMode: (mode: number) => void
  reloadEclipses: () => void
  loadPlanetaryTransits: () => void
  setOccultationLocalVisibleOnly: (enabled: boolean) => void
  eclipseStartOptionLabel: (offsetDays: number) => string
  chooseEclipseStartDate: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtClock: (s: string | undefined) => string
  jumpToJdSmooth: (jd: number, label: string) => void
  openOccultationDetail: (eventId: string) => void
  closeOccultationDetail: () => void
  setTransitMapOpen: (open: boolean) => void
  openExternalMap: (name: string, latitude: number, longitude: number) => void
  gotoOccultationEvent: (e: EclipseItem, localOnly: boolean, label: string) => void
  viewPlanetaryTransit: (item: PlanetaryTransitItem, localOnly: boolean, phase?: string) => void
  executeOccultationView: (request: OccultationViewRequest) => void
  probePlanetaryTransitLocal: (item: PlanetaryTransitItem, lat: number, lon: number) =>
    Promise<OccultationGenericProbe | undefined>
  queryEclipseAtLocation: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number) => Promise<EclipseLocalProbeResult | undefined>
  describePlace: (lat: number, lon: number) => string
  simulateEclipseAtLocation: (event: OccultationEvent, lat: number, lon: number, label: string, targetJd: number) => void
  importEventTarget: (target: ObservationPlanTargetInput) => boolean
}

const ASTRO_TRANSIT_MAP_FILTERS: Array<string> = ['selected']

function noopAstroEclipseTransitHost(): AstroEclipseTransitHost {
  return {
    selectEclipseMode: () => {},
    reloadEclipses: () => {},
    loadPlanetaryTransits: () => {},
    setOccultationLocalVisibleOnly: () => {},
    eclipseStartOptionLabel: () => '',
    chooseEclipseStartDate: () => {},
    fmtDateTime: () => '',
    fmtClock: () => '',
    jumpToJdSmooth: () => {},
    openOccultationDetail: () => {},
    closeOccultationDetail: () => {},
    setTransitMapOpen: () => {},
    openExternalMap: () => {},
    gotoOccultationEvent: () => {},
    viewPlanetaryTransit: () => {},
    executeOccultationView: () => {},
    probePlanetaryTransitLocal: () => Promise.resolve(undefined),
    queryEclipseAtLocation: () => Promise.resolve(undefined),
    describePlace: () => '',
    simulateEclipseAtLocation: () => {},
    importEventTarget: () => false
  }
}

@Component
export struct AstroEclipseTransit {
  @ObjectLink store: AstroStore
  @Prop language: string = 'zh'
  @Prop @Watch('onDetailEventIdChanged') detailEventId: string = ''
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @StorageProp('stellariumMapSceneRevision') private mapSceneRevision: number = 0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private optionsOpen: boolean = false
  @State private draftMonths: number = 36
  @State private draftStartOffsetDays: number = 0
  @State private draftTypeFilter: number = 0
  @State private draftLocalVisibleOnly: boolean = false
  @State private transitLayerCenterlines: boolean = true
  @State private transitLayerBounds: boolean = true
  @State private transitLayerUncertainty: boolean = true
  @State private transitLayerDayNight: boolean = true
  private calendarEventCacheItem: EclipseItem | undefined = undefined
  private calendarEventCacheLanguage: string = ''
  private calendarEventCache: AstronomyCalendarEvent | undefined = undefined
  private transitEventCacheItem: PlanetaryTransitItem | undefined = undefined
  private transitEventCacheLanguage: string = ''
  private transitEventCache: OccultationEvent | undefined = undefined
  private transitEventListCacheItem: PlanetaryTransitItem | undefined = undefined
  private transitEventListCache: Array<OccultationEvent> = []
  private transitFlagsCacheKey: string = ''
  private transitFlagsCache: OccultationMapLayerFlags = {
    centerlines: true, bounds: true, uncertainty: true, dayNight: true
  }
  host: AstroEclipseTransitHost = noopAstroEclipseTransitHost()

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  onDetailEventIdChanged(): void {
    if (this.store.transitMapOpen) this.host.setTransitMapOpen(false)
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

  private planetaryDiagramSeed(transit: PlanetaryTransitItem): number {
    const key = (transit.planet ?? 'planet') + ':' + (transit.jd ?? 0).toFixed(4)
    let hash = 17
    for (let i = 0; i < key.length; i++) {
      hash = (hash * 31 + key.charCodeAt(i)) % 9973
    }
    return hash
  }

  private planetaryStatusLabel(transit: PlanetaryTransitItem): string {
    return transit.localVisible === true
      ? this.t('当前位置可见', 'Visible here')
      : this.t('当前地点不可见', 'Not visible here')
  }

  private planetaryStatusColor(transit: PlanetaryTransitItem): string {
    return transit.localVisible === true ? '#A9E9BC' : '#FFD59A'
  }

  private planetaryStatusBg(transit: PlanetaryTransitItem): string {
    return transit.localVisible === true ? 'rgba(123,214,148,0.18)' : 'rgba(255,193,103,0.18)'
  }

  private t(zh: string, en: string): string {
    return calendarText(this.language, zh, en)
  }

  private eclipsePlanTarget(e: EclipseItem): ObservationPlanTargetInput | null {
    return observationPlanTargetFromEclipse(e, this.language)
  }

  private transitPlanTarget(item: PlanetaryTransitItem): ObservationPlanTargetInput | null {
    return observationPlanTargetFromPlanetaryTransit(item, this.language)
  }

  private importEclipsePlanTarget(e: EclipseItem): void {
    const target = this.eclipsePlanTarget(e)
    if (target !== null) this.host.importEventTarget(target)
  }

  private importTransitPlanTarget(item: PlanetaryTransitItem): void {
    const target = this.transitPlanTarget(item)
    if (target !== null) this.host.importEventTarget(target)
  }

  private eclipseRangeLabel(months: number): string {
    return months === 12
      ? this.t('未来 1 年', 'Next 1 year')
      : this.t('未来 ' + (months / 12).toString() + ' 年', 'Next ' + (months / 12).toString() + ' years')
  }

  private eclipseTypeLabel(index: number): string {
    if (index === 1) return this.t('全食', 'Total')
    if (index === 2) return this.t('环食', 'Annular')
    if (index === 3) return this.t('偏食', 'Partial')
    if (index === 4) return this.t('半影食', 'Penumbral')
    return this.t('全部', 'All')
  }

  private eclipseStartLabel(offsetDays: number): string {
    if (offsetDays === 0) return this.t('当前', 'Now')
    if (offsetDays > 0) return '+' + offsetDays.toString() + this.t(' 天', ' d')
    return this.host.eclipseStartOptionLabel(offsetDays)
  }

  private eclipseOptionsSummary(): string {
    const startLabel = this.store.eclipseStartOffsetDays < 0
      ? this.host.eclipseStartOptionLabel(-1)
      : this.eclipseStartLabel(this.store.eclipseStartOffsetDays)
    return this.t('预测范围：', 'Range: ') + this.eclipseRangeLabel(this.store.eclipseMonths) +
      ' · ' + this.t('开始：', 'Start: ') + startLabel +
      ' · ' + this.t('类型：', 'Type: ') + this.eclipseTypeLabel(this.store.eclipseTypeFilter) +
      ' · ' + (this.store.occultationLocalVisibleOnly
        ? this.t('仅本地可见', 'Local only') : this.t('全部事件', 'All events'))
  }

  private openEclipseOptions(): void {
    this.draftMonths = this.store.eclipseMonths
    this.draftStartOffsetDays = this.store.eclipseStartOffsetDays
    this.draftTypeFilter = this.store.eclipseTypeFilter
    this.draftLocalVisibleOnly = this.store.occultationLocalVisibleOnly
    this.optionsOpen = true
  }

  private confirmEclipseOptions(): void {
    const monthsChanged = this.draftMonths !== this.store.eclipseMonths
    const startChanged = this.draftStartOffsetDays !== this.store.eclipseStartOffsetDays
    const localChanged = this.draftLocalVisibleOnly !== this.store.occultationLocalVisibleOnly
    this.store.eclipseMonths = this.draftMonths
    this.store.eclipseStartOffsetDays = this.draftStartOffsetDays
    this.store.eclipseTypeFilter = this.draftTypeFilter
    this.optionsOpen = false
    if (localChanged) {
      this.host.setOccultationLocalVisibleOnly(this.draftLocalVisibleOnly)
    }
    if (monthsChanged || startChanged) {
      this.host.reloadEclipses()
    }
  }

  @Builder
  eclipseOptionsOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({ onDismiss: () => { this.optionsOpen = false } })
      Column({ space: 10 }) {
        Row() {
          Text(this.t('预测条件', 'Eclipse options'))
            .fontSize(this.fs(16)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        }
        .width('100%').justifyContent(FlexAlign.Center).padding({ top: 2, bottom: 4 })

        Scroll() {
          Column({ space: 12 }) {
            Column({ space: 7 }) {
              Text(this.t('预测范围', 'Range'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Row({ space: 6 }) {
                ForEach([12, 36, 60], (months: number) => {
                  Text(this.eclipseRangeLabel(months))
                    .id('astro-eclipse-months-' + months.toString())
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftMonths === months ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftMonths === months ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                    .backgroundColor(this.draftMonths === months ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftMonths = months })
                }, (months: number) => months.toString())
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('开始日期', 'Start date'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Scroll() {
                Row({ space: 6 }) {
                  ForEach([0, 1, 7, 30], (offsetDays: number) => {
                    Text(this.eclipseStartLabel(offsetDays))
                      .id('astro-eclipse-start-' + offsetDays.toString())
                      .fontSize(this.fs(11.5))
                      .fontColor(this.draftStartOffsetDays === offsetDays ? this.c.onAccent : this.c.chipInactiveText)
                      .fontWeight(this.draftStartOffsetDays === offsetDays ? FontWeight.Medium : FontWeight.Normal)
                      .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                      .backgroundColor(this.draftStartOffsetDays === offsetDays ? this.c.accent : this.c.chipInactiveBg)
                      .borderRadius(UI_RADIUS_PILL)
                      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.draftStartOffsetDays = offsetDays })
                  }, (offsetDays: number) => offsetDays.toString())
                  Text(this.store.eclipseStartOffsetDays < 0
                    ? this.host.eclipseStartOptionLabel(-1) : this.t('指定日期', 'Custom date'))
                    .id('astro-eclipse-start-date')
                    .fontSize(this.fs(11.5))
                    .fontColor(this.draftStartOffsetDays < 0 ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftStartOffsetDays < 0 ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 12, right: 12, top: this.pv(7), bottom: this.pv(7) })
                    .backgroundColor(this.draftStartOffsetDays < 0 ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_PILL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      this.optionsOpen = false
                      this.draftStartOffsetDays = -1
                      this.host.chooseEclipseStartDate()
                    })
                }.padding({ right: 2 })
              }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('食的类型', 'Eclipse type'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Row({ space: 5 }) {
                ForEach([0, 1, 2, 3, 4], (index: number) => {
                  Text(this.eclipseTypeLabel(index))
                    .id('astro-eclipse-type-' + index.toString())
                    .fontSize(this.fs(11))
                    .fontColor(this.draftTypeFilter === index ? this.c.onAccent : this.c.chipInactiveText)
                    .fontWeight(this.draftTypeFilter === index ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.draftTypeFilter === index ? this.c.accent : this.c.chipInactiveBg)
                    .borderRadius(UI_RADIUS_CONTROL)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.draftTypeFilter = index })
                }, (index: number) => index.toString())
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)

            Column({ space: 7 }) {
              Text(this.t('本地可见性', 'Local visibility'))
                .fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%')
              Row({ space: 8 }) {
                Text(this.t('全部事件', 'All events'))
                  .id('astro-eclipse-visible-all')
                  .fontSize(this.fs(11.5))
                  .fontColor(!this.draftLocalVisibleOnly ? this.c.onAccent : this.c.chipInactiveText)
                  .fontWeight(!this.draftLocalVisibleOnly ? FontWeight.Medium : FontWeight.Normal)
                  .textAlign(TextAlign.Center).layoutWeight(1)
                  .padding({ left: 10, right: 10, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(!this.draftLocalVisibleOnly ? this.c.accent : this.c.chipInactiveBg)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftLocalVisibleOnly = false })
                Text(this.t('仅本地可见', 'Local only'))
                  .id('astro-eclipse-visible-only')
                  .fontSize(this.fs(11.5))
                  .fontColor(this.draftLocalVisibleOnly ? this.c.onAccent : this.c.chipInactiveText)
                  .fontWeight(this.draftLocalVisibleOnly ? FontWeight.Medium : FontWeight.Normal)
                  .textAlign(TextAlign.Center).layoutWeight(1)
                  .padding({ left: 10, right: 10, top: this.pv(7), bottom: this.pv(7) })
                  .backgroundColor(this.draftLocalVisibleOnly ? this.c.accent : this.c.chipInactiveBg)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.draftLocalVisibleOnly = true })
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)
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
            .id('astro-eclipse-options-cancel')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.chipInactiveText)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.optionsOpen = false })
          Button(this.t('确定', 'Confirm'), { type: ButtonType.Capsule })
            .id('astro-eclipse-options-confirm')
            .layoutWeight(1).height(this.ch(40)).fontSize(this.fs(12.5))
            .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.confirmEclipseOptions() })
        }.width('100%').padding({ top: 2 })
      }
      .id('astro-eclipse-options-sheet')
      .width('90%')
      .height('72%')
      .constraintSize({ maxWidth: 480, maxHeight: 640 })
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

  private eclipseRowTitle(e: EclipseItem): string {
    return occultationEventFromEclipse(e, this.language).title
  }

  @Builder
  visibilityFilterRow() {
    Row({ space: 5 }) {
      ForEach([false, true], (visibleOnly: boolean, index: number) => {
        Text(visibleOnly ? this.t('仅本地可见', 'Local only') : this.t('全部事件', 'All events'))
          .id('occultation-filter-' + (visibleOnly ? 'visible' : 'all'))
          .fontSize(this.fs(10.5))
          .fontColor(this.store.occultationLocalVisibleOnly === visibleOnly ? this.c.onAccent : this.c.sub)
          .padding({ left: 8, right: 8, top: this.pv(5), bottom: this.pv(5) })
          .backgroundColor(this.store.occultationLocalVisibleOnly === visibleOnly ? this.c.accent : this.c.bg)
          .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .borderRadius(UI_RADIUS_CONTROL)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (this.store.occultationLocalVisibleOnly !== visibleOnly) {
              this.host.setOccultationLocalVisibleOnly(visibleOnly)
            }
          })
      }, (visibleOnly: boolean, index: number) => (visibleOnly ? 'local' : 'all'))
    }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
  }

  private calendarEventFor(e: EclipseItem): AstronomyCalendarEvent {
    if (this.calendarEventCacheItem === e && this.calendarEventCacheLanguage === this.language &&
      this.calendarEventCache !== undefined) {
      return this.calendarEventCache
    }
    const event = astroEclipseCalendarEvent(e, this.language)
    this.calendarEventCacheItem = e
    this.calendarEventCacheLanguage = this.language
    this.calendarEventCache = event
    return event
  }

  private eclipseModeLabels(): string[] {
    return this.store.isEarthObserver()
      ? ['日食', '月食', '行星凌日']
      : ['遮日/凌日', '卫食', '内行星凌日']
  }

  private eclipseModeTitle(): string {
    const labels = this.eclipseModeLabels()
    const idx = this.store.eclipseMode >= 0 && this.store.eclipseMode < labels.length ? this.store.eclipseMode : 0
    return this.store.isEarthObserver() ? labels[idx] : (this.store.observerPlanetZh + ' · ' + labels[idx])
  }

  private isEarthEclipse(e: EclipseItem): boolean {
    return astroEclipseIsEarth(e) && this.store.isEarthObserver()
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

  private eclipseKindLabel(): string {
    if (this.store.isEarthObserver()) return this.store.eclipseMode === 0 ? '日食' : '月食'
    return this.store.observerPlanetZh + '星食'
  }

  private eclipseBestPointAvailable(e: EclipseItem): boolean {
    if (e.kind !== 'solar' || !this.isEarthEclipse(e)) return false
    const lat = e.centralLat
    const lon = e.centralLng
    return lat !== undefined && lon !== undefined && Number.isFinite(lat) && Number.isFinite(lon) &&
      lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
  }

  private showLocalEclipseView(e: EclipseItem): boolean {
    return e.kind === 'solar' && this.isEarthEclipse(e) && e.localVisible === true
  }

  private detailEclipse(): EclipseItem | undefined {
    const id = this.store.detailEventId
    if (id.indexOf(':solar-eclipse:') < 0 && id.indexOf(':lunar-eclipse:') < 0) return undefined
    for (let i = 0; i < this.store.eclipseData.length; i++) {
      const item = this.store.eclipseData[i]
      if (occultationEventFromEclipse(item, 'zh').id === id) return item
    }
    return undefined
  }

  private detailEclipseSafe(): EclipseItem {
    const found = this.detailEclipse()
    if (found !== undefined) return found
    const list = this.store.eclipseData
    return list.length > 0 ? list[0] : {}
  }

  private detailLines(e: EclipseItem): string[] {
    const lines: string[] = []
    if (e.kind === 'solar' && e.saros !== undefined) {
      lines.push('沙罗周期 ' + (e.saros ?? 0).toString() + '   ' + (Math.abs(e.pathWidthKm ?? 0) > 0.1
        ? '中心路径宽 ' + Math.abs(e.pathWidthKm ?? 0).toFixed(0) + ' 千米' : '非中心食'))
    }
    if (e.durationMin !== undefined && Math.abs(e.durationMin ?? 0) > 0.001 && e.centralLat !== undefined) {
      lines.push('中心食持续 ' + Math.abs(e.durationMin ?? 0).toFixed(1) + ' 分钟   中心点 '
        + (e.centralLat ?? 0).toFixed(1) + '°, ' + (e.centralLng ?? 0).toFixed(1) + '°   路径偏离 ' + (e.gamma ?? 0).toFixed(3))
    } else if (e.durationMin !== undefined && Math.abs(e.durationMin ?? 0) > 0.001) {
      lines.push('预计持续约 ' + Math.abs(e.durationMin ?? 0).toFixed(1) + ' 分钟')
    }
    if (e.kind === 'lunar') {
      if (e.saros !== undefined) {
        lines.push('沙罗周期 ' + (e.saros ?? 0).toString() + '   路径偏离 ' + (e.gamma ?? 0).toFixed(3)
          + '   半影 ' + (e.penumbralMagnitude ?? 0).toFixed(2)
          + '   本影 ' + (e.umbralMagnitude ?? 0).toFixed(2))
      } else {
        lines.push('本影食分 ' + (e.umbralMagnitude ?? 0).toFixed(2) + '   半影食分 ' + (e.penumbralMagnitude ?? 0).toFixed(2))
      }
      lines.push((e.visibility ?? '本地条件未知') + '   目标高度 ' + (e.localMoonAltitude ?? 0).toFixed(1) + '°')
    }
    if (e.kind === 'solar' && e.localVisible === true) {
      lines.push('本地食甚 ' + this.host.fmtClock(e.localMax) + '   太阳高度 ' + (e.localSunAltitude ?? 0).toFixed(1) + '°')
      if (e.localFirstContact !== undefined && e.localLastContact !== undefined) {
        lines.push((e.localFirstContactLabel ?? '初亏') + ' ' + this.host.fmtClock(e.localFirstContact)
          + '   ' + (e.localLastContactLabel ?? '复圆') + ' ' + this.host.fmtClock(e.localLastContact))
      }
      if (e.localCentralType !== undefined) {
        lines.push('本地' + e.localCentralType + '：' + this.host.fmtClock(e.localCentralStart)
          + ' - ' + this.host.fmtClock(e.localCentralEnd))
      }
    } else if (e.kind === 'solar' && e.localVisible === false) {
      lines.push('当前地点地平线以下（全球其他经度可见）')
    }
    if (e.note !== undefined && e.note.length > 0) {
      lines.push(e.note)
    }
    return lines
  }

  @Builder
  detailContent(e: EclipseItem) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Text(this.t('‹ 返回', '‹ Back'))
            .fontSize(this.fs(12.5)).fontColor(this.c.text)
        }
        .height(this.ch(34)).padding({ left: 12, right: 12 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.closeOccultationDetail() })
        Text(this.t('日月食详情', 'Eclipse Detail'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 4, bottom: 2 })

      CalendarEclipseItemCard({
        event: this.calendarEventFor(e),
        detail: true,
        panelFontSize: this.fs(14),
        language: this.language
      })

      Row({ space: 8 }) {
        Row({ space: 2 }) {
          Text(calendarEventTime(this.calendarEventFor(e))).fontSize(this.fs(12)).fontColor(this.c.sub)
          InfoTipButton({
            title: this.t('观测说明', 'Observation Note'),
            tip: this.t('时间按设备时区显示。日食「查看最佳点」会前往食甚最佳观测点并选中太阳；「本地查看」留在当前观测点；月食保持在当前观测点。远处事件先收缩到目标前 10 天再高速推进，到达后暂停在事件时刻。是否可见取决于观测地点和天气。',
              'Times use the device time zone. Solar best-site view moves to the greatest-eclipse point and selects the Sun; local view stays at your site; lunar eclipses stay at your site. Distant events first collapse to 10 days before the event, then fast-forward and pause at the event time.')
          })
        }.layoutWeight(1).alignItems(VerticalAlign.Center)
        if (this.showLocalEclipseView(e)) {
          Button(this.t('本地查看', 'View local'), { type: ButtonType.Capsule })
            .height(this.ch(42)).padding({ left: 12, right: 12 }).fontSize(this.fs(12.5))
            .backgroundColor(this.c.softStrong).fontColor(this.c.text)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.host.gotoOccultationEvent(e, true, this.eclipseRowTitle(e)) })
        }
        Button(this.eclipseBestPointAvailable(e) ? this.t('查看最佳点', 'View best site') : this.t('查看', 'View'), { type: ButtonType.Capsule })
          .height(this.ch(42)).padding({ left: 16, right: 16 }).fontSize(this.fs(13))
          .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.gotoOccultationEvent(e, false, this.eclipseRowTitle(e)) })
      }.width('100%').alignItems(VerticalAlign.Center)

      Button(I18n.t('obs_plan_import_action'), { type: ButtonType.Capsule })
        .id('astro-eclipse-import-plan')
        .width('100%').height(this.ch(40)).fontSize(this.fs(12.5))
        .backgroundColor(this.c.softStrong).fontColor(this.c.text)
        .enabled(this.eclipsePlanTarget(e) !== null)
        .opacity(this.eclipsePlanTarget(e) !== null ? 1 : 0.45)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.importEclipsePlanTarget(e) })

      Text(this.calendarEventFor(e).body)
        .fontSize(this.fs(13)).lineHeight(this.fs(13) * 1.8).fontColor(this.c.text).width('100%')

      OccultationContactStrip({
        contacts: this.eclipseContacts(e),
        eventKind: e.kind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse',
        eventSubtype: this.calendarEventFor(e).subtype,
        language: this.language,
        scopeLabel: this.t('接触时刻（设备时区）', 'Contacts (device time)'),
        referenceJd: e.jd ?? 0,
        hideWhenEmpty: true
      })

      if (this.detailLines(e).length > 0) {
        Column({ space: 4 }) {
          ForEach(this.detailLines(e), (line: string, index: number) => {
            Text(line).fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.55).fontColor(this.c.sub).width('100%')
          }, (line: string, index: number) => index.toString() + ':' + line)
        }.width('100%').padding(12).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
      }

      if (this.isEarthEclipse(e)) {
        if (this.store.eclipseMapJd === e.jd && this.store.eclipseMapLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(22).height(22).color(this.c.accent)
            Text(this.t('正在绘制食域地图…', 'Drawing eclipse visibility map…'))
              .fontSize(this.fs(12)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 })
        } else if (this.store.eclipseMapJd === e.jd && this.store.eclipseMapError.length > 0) {
          Text(this.store.eclipseMapError).fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').padding({ left: 8 })
        } else if (this.store.eclipseMapJd === e.jd && this.store.eclipseMapData !== undefined) {
          CalendarEclipseMapCard({
            event: this.calendarEventFor(e),
            mapData: this.store.eclipseMapData,
            language: this.language,
            observerLat: this.observerLat(),
            observerLon: this.observerLon(),
            earthMapUri: this.earthMapUri,
            onlineMapAllowed: this.onlineMapAllowed,
            localGlobeAllowed: this.localGlobeAllowed,
            mapDialog: this.mapDialog,
            onQueryEclipseAtLocation: this.host.queryEclipseAtLocation,
            onDescribePlace: this.host.describePlace,
            onSimulateEclipseAtLocation: this.host.simulateEclipseAtLocation,
            onOpenExternalMap: (name: string, lat: number, lon: number): void => {
              this.host.openExternalMap(name, lat, lon)
            }
          })
          Text(calendarEclipseScienceNote(this.language,
            e.kind === 'solar' ? 'solar-eclipse' : 'lunar-eclipse', this.calendarEventFor(e).subtype))
            .fontSize(this.fs(12)).lineHeight(this.fs(12) * 1.65).fontColor(this.c.sub).width('100%')
        }
      }

      if (e.kind === 'solar' && this.isEarthEclipse(e)) {
        Column({ space: 6 }) {
          Text(this.t('安全观看提示', 'Safe Viewing Notice'))
            .fontSize(this.fs(13)).fontWeight(FontWeight.Bold)
            .fontColor(this.c.isNight ? this.c.text : '#FFD180')
          Text(calendarSolarEclipseSafetyNote(this.language))
            .fontSize(this.fs(12)).lineHeight(this.fs(12) * 1.65).fontColor(this.c.text).width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start).padding(12).backgroundColor(this.c.soft)
          .border({ width: 0.8, color: this.c.isNight ? this.c.border : 'rgba(255,209,128,0.28)' })
          .borderRadius(UI_RADIUS_CARD)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private detailTransit(): PlanetaryTransitItem | undefined {
    const id = this.store.detailEventId
    if (id.indexOf(':planetary-transit:') < 0) return undefined
    for (let i = 0; i < this.store.planetaryTransitData.length; i++) {
      const item = this.store.planetaryTransitData[i]
      if (occultationEventFromPlanetaryTransit(item, 'zh').id === id) return item
    }
    return undefined
  }

  private detailTransitSafe(): PlanetaryTransitItem {
    const found = this.detailTransit()
    if (found !== undefined) return found
    return this.store.planetaryTransitData.length > 0 ? this.store.planetaryTransitData[0] : {}
  }

  private transitTitle(item: PlanetaryTransitItem): string {
    return (item.planet ?? '行星') + '凌日'
  }

  private transitContacts(item: PlanetaryTransitItem): Array<OccultationContact> {
    const event = occultationEventFromPlanetaryTransit(item, this.language)
    return event.contacts !== undefined ? event.contacts : []
  }

  private eclipseContacts(e: EclipseItem): Array<OccultationContact> {
    const event = occultationEventFromEclipse(e, this.language)
    return event.contacts !== undefined ? event.contacts : []
  }

  private transitDetailLines(item: PlanetaryTransitItem): Array<string> {
    const lines: Array<string> = []
    lines.push('观测星体：' + (item.observerPlanetZh ?? this.store.observerPlanetZh))
    lines.push('C1 ' + this.host.fmtClock(item.firstContact) +
      (item.secondContact !== undefined ? '   C2 ' + this.host.fmtClock(item.secondContact) : '') +
      '   食甚 ' + this.host.fmtClock(item.middle) +
      (item.thirdContact !== undefined ? '   C3 ' + this.host.fmtClock(item.thirdContact) : '') +
      '   C4 ' + this.host.fmtClock(item.lastContact))
    lines.push('食分 ' + (item.magnitude ?? 0).toFixed(3) +
      '   最小角距 ' + (item.minimumSeparation ?? 0).toFixed(3) + '°' +
      '   持续 ' + (item.durationMin ?? 0).toFixed(1) + ' 分' +
      (item.observableDurationMin !== undefined ? '   本地可见 ' + item.observableDurationMin.toFixed(1) + ' 分' : ''))
    lines.push(item.localVisible === true
      ? '当前观测点可见（太阳高度约 ' + (item.sunAltitude ?? 0).toFixed(1) + '°）'
      : '当前观测点不可见（太阳位于地平线下或未满足可见条件）')
    const hint = occultationVisibilityHint(occultationEventFromPlanetaryTransit(item, this.language), this.language)
    if (hint.length > 0) lines.push(hint)
    return lines
  }

  private transitEvent(item: PlanetaryTransitItem): OccultationEvent {
    if (this.transitEventCacheItem === item && this.transitEventCacheLanguage === this.language &&
      this.transitEventCache !== undefined) {
      return this.transitEventCache
    }
    const event = occultationEventFromPlanetaryTransit(item, this.language)
    this.transitEventCacheItem = item
    this.transitEventCacheLanguage = this.language
    this.transitEventCache = event
    return event
  }

  private transitEvents(item: PlanetaryTransitItem): Array<OccultationEvent> {
    if (this.transitEventListCacheItem === item && this.transitEventListCache.length > 0 &&
      this.transitEventListCache[0] === this.transitEvent(item)) {
      return this.transitEventListCache
    }
    this.transitEventListCache = [this.transitEvent(item)]
    this.transitEventListCacheItem = item
    return this.transitEventListCache
  }

  private transitLayerFlags(): OccultationMapLayerFlags {
    const key = (this.transitLayerCenterlines ? '1' : '0') + (this.transitLayerBounds ? '1' : '0') +
      (this.transitLayerUncertainty ? '1' : '0') + (this.transitLayerDayNight ? '1' : '0')
    if (key !== this.transitFlagsCacheKey) {
      this.transitFlagsCacheKey = key
      this.transitFlagsCache = {
        centerlines: this.transitLayerCenterlines,
        bounds: this.transitLayerBounds,
        uncertainty: this.transitLayerUncertainty,
        dayNight: this.transitLayerDayNight
      }
    }
    return this.transitFlagsCache
  }

  private transitMapOverlay(item: PlanetaryTransitItem): OccultationMapOverlay | undefined {
    if (this.mapSceneRevision < 0) return undefined
    const event = this.transitEvent(item)
    return mapSceneController.overlayScene(this.transitEvents(item), event.id, 'selected',
      this.transitLayerFlags(), this.language, 0)
  }

  private toggleTransitMapLayer(layer: string): void {
    const clean = layer.trim().toLowerCase()
    if (clean === 'centerline' || clean === 'centerlines') {
      this.transitLayerCenterlines = !this.transitLayerCenterlines
    } else if (clean === 'bounds') {
      this.transitLayerBounds = !this.transitLayerBounds
    } else if (clean === 'uncertainty') {
      this.transitLayerUncertainty = !this.transitLayerUncertainty
    } else if (clean === 'daynight' || clean === 'day-night') {
      this.transitLayerDayNight = !this.transitLayerDayNight
    }
  }

  @Builder
  transitMapModal(item: PlanetaryTransitItem) {
    CalendarEclipsePetalModal({
      language: this.language,
      observerLat: this.observerLat(),
      observerLon: this.observerLon(),
      earthMapUri: this.earthMapUri,
      onlineMapAllowed: this.onlineMapAllowed,
      localGlobeAllowed: this.localGlobeAllowed,
      mapDialog: this.mapDialog,
      genericOverlay: this.transitMapOverlay(item),
      genericLayerFlags: this.transitLayerFlags(),
      genericFilters: ASTRO_TRANSIT_MAP_FILTERS,
      genericFilter: 'selected',
      onProbeGeneric: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
        return this.host.probePlanetaryTransitLocal(item, lat, lon)
      },
      onDescribePlace: (lat: number, lon: number): string => {
        return this.host.describePlace(lat, lon)
      },
      onSelectGenericEvent: (_direction: number): void => {},
      onSetGenericFilter: (_filter: string): void => {},
      onToggleGenericLayer: (layer: string): void => { this.toggleTransitMapLayer(layer) },
      onOpenExternalMap: (name: string, lat: number, lon: number): void => {
        this.host.setTransitMapOpen(false)
        this.host.openExternalMap(name, lat, lon)
      },
      onSimulateGenericAtLocation: (lat: number, lon: number, label: string, targetJd: number): void => {
        const event = this.transitEvent(item)
        const request = occultationViewFromMapSelection(event, lat, lon, label, this.language, targetJd)
        if (request !== undefined) {
          this.host.setTransitMapOpen(false)
          this.host.executeOccultationView(request)
        }
      },
      onClose: () => { this.host.setTransitMapOpen(false) }
    })
  }

  @Builder
  transitDetailContent(item: PlanetaryTransitItem) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Text(this.t('‹ 返回', '‹ Back'))
            .fontSize(this.fs(12.5)).fontColor(this.c.text)
        }
        .height(this.ch(34)).padding({ left: 12, right: 12 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.closeOccultationDetail() })
        Text(this.t('行星凌日详情', 'Planetary Transit Detail'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 4, bottom: 2 })

      OccultationTransitDiagram({
        kind: 'planetary-transit',
        targetKind: 'sun',
        separationDeg: item.minimumSeparation ?? -1,
        targetDiameterArcsec: item.targetAngularDiameterArcsec ?? 0,
        satelliteDiameterArcsec: item.occulterAngularDiameterArcsec ?? 0,
        localVisible: item.localVisible === true,
        eventJd: item.jd ?? 0,
        skyTrackPaDeg: item.skyTrackPositionAngleDeg ?? -1,
        skyOffsetPaDeg: item.skyOffsetPositionAngleDeg ?? -1,
        seed: this.planetaryDiagramSeed(item),
        diagramHeight: 156,
        diagramRadius: UI_RADIUS_CARD,
        showNorthBadge: true,
        nightMode: this.c.isNight,
        diagramKey: (item.planet ?? 'planet') + ':' + (item.jd ?? 0).toFixed(4) + ':hero'
      }).width('100%')

      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(this.planetaryStatusLabel(item))
            .fontSize(this.fs(10.5)).fontColor(this.planetaryStatusColor(item))
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.planetaryStatusBg(item)).borderRadius(UI_RADIUS_PILL)
          Text(this.host.fmtDateTime(item.date))
            .fontSize(this.fs(11.5)).fontColor(this.c.sub).layoutWeight(1)
        }.width('100%').alignItems(VerticalAlign.Center)
        Text(this.transitTitle(item))
          .fontSize(this.fs(19)).fontWeight(FontWeight.Bold).fontColor(this.c.text).width('100%')
      }
      .width('100%').padding(14).backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CARD).border({ width: 0.8, color: this.c.border })
      .alignItems(HorizontalAlign.Start)

      OccultationContactStrip({
        contacts: this.transitContacts(item),
        eventKind: 'planetary-transit',
        eventSubtype: '',
        language: this.language,
        scopeLabel: this.t('接触时刻（设备时区）', 'Contacts (device time)'),
        referenceJd: item.jd ?? 0
      })

      OccultationMapPreview({
        mapOverlay: this.transitMapOverlay(item),
        observerLat: this.observerLat(),
        observerLon: this.observerLon(),
        language: this.language,
        onOpen: () => { this.host.setTransitMapOpen(true) }
      })

      Column({ space: 4 }) {
        ForEach(this.transitDetailLines(item), (line: string, index: number) => {
          Text(line).fontSize(this.fs(11.5)).lineHeight(this.fs(11.5) * 1.55).fontColor(this.c.sub).width('100%')
        }, (line: string, index: number) => 'pt:' + index.toString() + ':' + line)
      }.width('100%').padding(12).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)

      Row({ space: 8 }) {
        Button(this.t('查看开始', 'View start'), { type: ButtonType.Capsule })
          .id('astro-planetary-transit-view-start')
          .layoutWeight(1).height(this.ch(42)).fontSize(this.fs(12.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.viewPlanetaryTransit(item, false, 'start') })
        Button(this.t('查看', 'View'), { type: ButtonType.Capsule })
          .id('astro-planetary-transit-view')
          .layoutWeight(1).height(this.ch(42)).fontSize(this.fs(12.5))
          .backgroundColor(this.c.accent).fontColor(this.c.onAccent)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.host.viewPlanetaryTransit(item, false, 'max') })
      }.width('100%').alignItems(VerticalAlign.Center)

      Button(I18n.t('obs_plan_import_action'), { type: ButtonType.Capsule })
        .id('astro-planetary-transit-import-plan')
        .width('100%').height(this.ch(40)).fontSize(this.fs(12.5))
        .backgroundColor(this.c.softStrong).fontColor(this.c.text)
        .enabled(this.transitPlanTarget(item) !== null)
        .opacity(this.transitPlanTarget(item) !== null ? 1 : 0.45)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onClick(() => { this.importTransitPlanTarget(item) })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  overlayCover() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.optionsOpen) {
        this.eclipseOptionsOverlay()
      }
      if (this.store.transitMapOpen && this.store.eclipseMode === 2 && this.detailTransit() !== undefined) {
        this.transitMapModal(this.detailTransitSafe())
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column({ space: 0 }) {
      if (this.detailEclipse() !== undefined) {
        this.detailContent(this.detailEclipseSafe())
      } else if (this.store.eclipseMode === 2 && this.detailTransit() !== undefined) {
        this.transitDetailContent(this.detailTransitSafe())
      } else {
              Row({ space: 6 }) {
                Text(this.eclipseModeTitle())
                  .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
                InfoTipButton({
                  title: '多星体星食与凌日',
                  tip: '在地球计算高精度贝塞尔日食/月食与水金凌日；在月球推算地球食日；在火星、木星、土星等星体推算天然卫星遮日/卫食以及内行星（含地球）凌日。点顶栏星体胶囊可随时切换观测点。'
                })
              }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 4, bottom: 8 })
              Row({ space: 6 }) {
                ForEach(this.eclipseModeLabels(), (label: string, index: number) => {
                  Text(label).fontSize(this.fs(11.5))
                    .fontWeight(this.store.eclipseMode === index ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.store.eclipseMode === index ? this.c.onAccent : this.c.sub)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .constraintSize({ minHeight: this.ch(34) })
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.store.eclipseMode === index ? this.c.accent : Color.Transparent)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL - 2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.eclipseMode !== index) this.host.selectEclipseMode(index)
                    })
                }, (label: string, index: number) => this.store.observerPlanet + ':mode:' + index.toString() + ':' + label)
              }.width('100%').padding(3).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 8 })
              if (this.store.eclipseMode <= 1) {
              Row({ space: 6 }) {
                Button(this.store.isEarthObserver() ? ('计算' + this.eclipseKindLabel()) : ('计算' + this.store.observerPlanetZh + '星食'))
                  .fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
                  .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(36) }).padding({ left: 14, right: 14 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.host.reloadEclipses() })
                Button(this.t('筛选选项', 'Options'), { type: ButtonType.Capsule })
                  .id('astro-eclipse-options-open')
                  .height(this.ch(36)).padding({ left: 12, right: 12 }).fontSize(this.fs(11.5))
                  .backgroundColor(this.c.softStrong).fontColor(this.c.text)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.openEclipseOptions() })
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
              Text(this.eclipseOptionsSummary())
                .id('astro-eclipse-options-summary')
                .fontSize(this.fs(10.5)).lineHeight(this.fs(10.5) * 1.45).fontColor(this.c.sub)
                .width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.store.eclipseLoading) {
                Row({ space: 8 }) {
                  LoadingProgress().width(22).height(22).color(this.c.accent)
                  Text(this.store.eclipseTotal > 0
                    ? '正在推算' + this.eclipseKindLabel() + '… ' + this.store.eclipseProgress.toString() + '/' + this.store.eclipseTotal.toString()
                    : '正在推算' + this.eclipseKindLabel() + '…').fontSize(this.fs(11.5)).fontColor(this.c.sub)
                }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
              } else if (this.store.eclipseError.length > 0) {
                Text(this.store.eclipseError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              } else if (this.store.eclipseNote.length > 0 && this.store.eclipseData.length === 0) {
                Text(this.store.eclipseNote).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding(10).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ top: 6 })
              } else if (this.store.eclipseData.length === 0) {
                Text('点击上方按钮生成' + this.eclipseKindLabel() + '预测（点任意结果查看详情与食域地图）。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              } else if (this.store.filteredEclipses().length === 0) {
                Text('当前筛选条件下没有星食事件。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              }
              ForEach(this.store.filteredEclipses(), (e: EclipseItem) => {
                Button({ type: ButtonType.Normal }) {
                  CalendarEclipseItemCard({
                    event: this.calendarEventFor(e),
                    detail: false,
                    panelFontSize: this.fs(14),
                    language: this.language
                  })
                }.width('100%').padding(0).borderRadius(UI_RADIUS_CARD).backgroundColor(Color.Transparent).margin({ bottom: 8 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .accessibilityText(this.eclipseRowTitle(e) + ' ' + calendarEventTime(this.calendarEventFor(e)))
                  .onClick(() => {
                    if (e.jd !== undefined) {
                      this.host.openOccultationDetail(occultationEventFromEclipse(e, this.language).id)
                    }
                  })
              }, (e: EclipseItem, index: number) => (e.jd !== undefined ? e.jd.toFixed(6) : index.toString()) + ':' + (e.occulter ?? '') + ':' + this.language)
              } else if (this.store.eclipseMode === 2) {
                Row({ space: 6 }) {
                  Button('计算' + this.store.observerPlanetZh + '视角凌日').fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(36) }).padding({ left: 14, right: 14 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      this.store.planetaryTransitData = []
                      this.store.planetaryTransitError = ''
                      this.store.planetaryTransitNote = ''
                      this.store.planetaryTransitLoaded = false
                      this.host.loadPlanetaryTransits()
                    })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
                Text('预测范围').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                Row({ space: 6 }) {
                  ForEach([5, 20, 50], (years: number) => {
                    Text('未来 ' + years.toString() + ' 年').fontSize(this.fs(11))
                      .fontColor(this.store.planetaryTransitYears === years ? this.c.onAccent : this.c.sub)
                      .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.store.planetaryTransitYears === years ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.planetaryTransitYears !== years) {
                          this.store.planetaryTransitYears = years
                          this.store.planetaryTransitData = []
                          this.store.planetaryTransitError = ''
                          this.store.planetaryTransitNote = ''
                          this.store.planetaryTransitLoaded = false
                          this.host.loadPlanetaryTransits()
                        }
                      })
                  }, (years: number) => years.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
                this.visibilityFilterRow()
                if (this.store.planetaryTransitLoading) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(22).height(22).color(this.c.accent)
                    Text('正在推算' + this.store.observerPlanetZh + '视角内行星凌日…' +
                      (this.store.planetaryTransitTotal > 0
                        ? ' ' + this.store.planetaryTransitProgress.toString() + '/' + this.store.planetaryTransitTotal.toString()
                        : '')).fontSize(this.fs(11.5)).fontColor(this.c.sub)
                  }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
                } else if (!this.store.planetaryTransitLoaded) {
                  Text('点击上方按钮推算内行星凌日（如在火星可推算水星、金星与地球凌日）。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else if (this.store.planetaryTransitError.length > 0) {
                  Text(this.store.planetaryTransitError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else if (this.store.planetaryTransitNote.length > 0 && this.store.planetaryTransitData.length === 0) {
                  Text(this.store.planetaryTransitNote).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding(10).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ top: 6 })
                } else if (this.store.planetaryTransitData.length === 0) {
                  Text('未来 ' + this.store.planetaryTransitYears.toString() + ' 年内未出现内行星凌日，可扩大至 50 年范围。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else if (this.store.filteredPlanetaryTransits().length === 0) {
                  Text('当前筛选条件下没有行星凌日事件。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                }
                ForEach(this.store.filteredPlanetaryTransits(), (transit: PlanetaryTransitItem) => {
                  Stack({ alignContent: Alignment.TopStart }) {
                    OccultationTransitDiagram({
                      kind: 'planetary-transit',
                      targetKind: 'sun',
                      separationDeg: transit.minimumSeparation ?? -1,
                      targetDiameterArcsec: transit.targetAngularDiameterArcsec ?? 0,
                      satelliteDiameterArcsec: transit.occulterAngularDiameterArcsec ?? 0,
                      localVisible: transit.localVisible === true,
                      eventJd: transit.jd ?? 0,
                      skyTrackPaDeg: transit.skyTrackPositionAngleDeg ?? -1,
                      skyOffsetPaDeg: transit.skyOffsetPositionAngleDeg ?? -1,
                      seed: this.planetaryDiagramSeed(transit),
                      diagramHeight: 132,
                      diagramRadius: 0,
                      bleed: true,
                      nightMode: this.c.isNight,
                      diagramKey: (transit.planet ?? 'planet') + ':' + (transit.jd ?? 0).toFixed(4) + ':' +
                        (transit.localVisible === true ? '1' : '0')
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
                    Column({ space: 4 }) {
                      Row({ space: 6 }) {
                        Text(this.host.fmtDateTime(transit.date))
                          .fontSize(this.fs(10.5))
                          .fontColor(this.c.sub)
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(this.planetaryStatusLabel(transit))
                          .fontSize(this.fs(9))
                          .fontColor(this.planetaryStatusColor(transit))
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .backgroundColor(this.planetaryStatusBg(transit))
                          .borderRadius(UI_RADIUS_PILL)
                          .maxLines(1)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                      Text((transit.planet ?? '行星') + '凌日')
                        .fontSize(this.fs(14.5))
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.c.textStrong)
                        .width('100%')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Row({ space: 8 }) {
                        Text('食分 ' + (transit.magnitude ?? 0).toFixed(3))
                          .fontSize(this.fs(10))
                          .fontColor(this.c.sub)
                        Text('距日 ' + (transit.minimumSeparation ?? 0).toFixed(3) + '°')
                          .fontSize(this.fs(10))
                          .fontColor(this.c.sub)
                        Text((transit.durationMin ?? 0).toFixed(1) + ' 分')
                          .fontSize(this.fs(10))
                          .fontColor(this.c.sub)
                      }
                      .width('100%')
                      Text('C1 ' + this.host.fmtClock(transit.firstContact) +
                        ' · 食甚 ' + this.host.fmtClock(transit.middle) +
                        ' · C4 ' + this.host.fmtClock(transit.lastContact))
                        .fontSize(this.fs(9.5))
                        .fontColor(this.c.sub)
                        .width('100%')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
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
                  .accessibilityText((transit.planet ?? '行星') + '凌日 ' + this.host.fmtDateTime(transit.date))
                  .onClick(() => {
                    if (transit.jd !== undefined) {
                      this.host.openOccultationDetail(occultationEventFromPlanetaryTransit(transit, this.language).id)
                    }
                  })
                }, (transit: PlanetaryTransitItem, index: number) => transit.jd !== undefined ? transit.jd.toFixed(6) : index.toString())
              }
      }
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .bindContentCover(this.optionsOpen || this.store.transitMapOpen, this.overlayCover(), {
        modalTransition: ModalTransition.DEFAULT,
        onDisappear: () => {
          this.optionsOpen = false
          this.host.setTransitMapOpen(false)
        }
      })
  }
}
