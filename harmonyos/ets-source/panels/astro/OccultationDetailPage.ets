// 掩凌唯一完整详情页：天体计算 tab 10/11 与天象日历详情共用。
// 页面负责全部展示与交互结构（顶栏、hero/摘要/地图预览、全屏通用花瓣地图弹窗及 overlay 解析、
// 图例、接触时刻、附加/详情文本、提示、本地重算、IOTA 指引、声明式操作区与日历元信息行）。
// 业务动作与数据提交由调用方通过回调注入；列表卡片/搜索条不使用本组件。
import { Theme } from '@kit.ArkUI'
import {
  OccultationForecastItem,
  OccultationGenericProbe,
  SatelliteTransitItem
} from '../../pages/StellariumTypes'
import {
  OccultationDetailActionSpec,
  OccultationDetailActionRow,
  OccultationDetailLocalRecompute,
  OccultationDetailModel,
  OccultationDetailNotice,
  emptyOccultationDetailModel
} from '../../common/derive/occultationDetailModel'
import {
  OccultationForecastSourceInfo,
  occultationEventSourceFromInfo
} from '../../common/derive/occultationResultView'
import {
  OccultationEvent,
  occultationEventFromForecast,
  occultationEventFromSatelliteTransit
} from '../../common/derive/occultationEvents'
import {
  ALL_OCCULTATION_MAP_LAYERS,
  OccultationMapLayerFlags,
  OccultationMapOverlay
} from '../../common/derive/occultationMap'
import { MapDialogLayout, defaultMapDialogLayout } from '../../common/derive/mapChrome'
import { mapSceneController } from '../../capability/MapSceneController'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../common/ui/UiTypography'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { OccultationContactStrip } from '../../common/ui/OccultationContactStrip'
import { OccultationTransitDiagram } from './OccultationTransitDiagram'
import { OccultationMapPreview } from './OccultationMapPreview'
import { CalendarEclipsePetalModal } from '../calendar/CalendarEclipsePetalModal'

@Component
export struct OccultationDetailPage {
  @Prop model: OccultationDetailModel = emptyOccultationDetailModel()
  @Prop forecastItem: OccultationForecastItem | undefined = undefined
  @Prop satelliteItem: SatelliteTransitItem | undefined = undefined
  @Prop sourceInfo: OccultationForecastSourceInfo | undefined = undefined
  @Prop language: string = 'zh'
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop showHeader: boolean = true
  @Prop mapSelectedId: string = ''
  @Prop mapOpen: boolean | undefined = undefined
  @Prop mapLayerFlags: OccultationMapLayerFlags | undefined = undefined
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @StorageProp('stellariumMapSceneRevision') private mapSceneRevision: number = 0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private internalMapOpen: boolean = false
  @State private localMapLayerFlags: OccultationMapLayerFlags = {
    centerlines: ALL_OCCULTATION_MAP_LAYERS.centerlines,
    bounds: ALL_OCCULTATION_MAP_LAYERS.bounds,
    uncertainty: ALL_OCCULTATION_MAP_LAYERS.uncertainty,
    dayNight: ALL_OCCULTATION_MAP_LAYERS.dayNight
  }
  onAction?: (actionId: string) => void
  onBack?: () => void
  mapEventsProvider?: () => Array<OccultationEvent>
  onOpenExternalUrl?: (url: string) => void
  onMapOpenChange?: (open: boolean) => void
  onToggleMapLayer?: (layer: string) => void
  onSelectMapEvent?: (direction: number) => void
  onSetMapFilter?: (filter: string) => void
  onProbeMapLocation?: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  onSimulateMapLocation?: (lat: number, lon: number, label: string, targetJd: number) => void
  onDescribePlace?: (lat: number, lon: number) => string
  onOpenExternalMap?: (name: string, latitude: number, longitude: number) => void

  private cachedForecastToken: string = ''
  private cachedSatelliteToken: string = ''
  private cachedMapEvents: Array<OccultationEvent> = []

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
    return this.language.toLowerCase().startsWith('zh') ? zh : en
  }

  private sourceKey(): string {
    const info = this.sourceInfo
    if (info === undefined) return ''
    return info.provider + '|' + info.product + '|' + info.version + '|' +
      info.license + '|' + info.attribution + '|' + info.updatedAt
  }

  private eventsForMap(): Array<OccultationEvent> {
    if (this.mapEventsProvider !== undefined) {
      const provided = this.mapEventsProvider()
      if (provided.length > 0) return provided
    }
    const sourceKey = this.sourceKey()
    if (this.forecastItem !== undefined) {
      const token = 'f|' + this.language + '|' + sourceKey + '|' + JSON.stringify(this.forecastItem)
      if (this.cachedForecastToken === token && this.cachedSatelliteToken.length === 0 &&
        this.cachedMapEvents.length > 0) {
        return this.cachedMapEvents
      }
      const source = this.sourceInfo !== undefined
        ? occultationEventSourceFromInfo(this.sourceInfo) : undefined
      const event = occultationEventFromForecast(this.forecastItem, this.language, source)
      this.cachedForecastToken = token
      this.cachedSatelliteToken = ''
      this.cachedMapEvents = [event]
      return this.cachedMapEvents
    }
    if (this.satelliteItem !== undefined) {
      const token = 's|' + this.language + '|' + JSON.stringify(this.satelliteItem)
      if (this.cachedSatelliteToken === token && this.cachedForecastToken.length === 0 &&
        this.cachedMapEvents.length > 0) {
        return this.cachedMapEvents
      }
      const event = occultationEventFromSatelliteTransit(this.satelliteItem, this.language)
      this.cachedForecastToken = ''
      this.cachedSatelliteToken = token
      this.cachedMapEvents = [event]
      return this.cachedMapEvents
    }
    return []
  }

  private selectedMapId(): string {
    const clean = this.mapSelectedId.trim()
    if (clean.length > 0) return clean
    const events = this.eventsForMap()
    return events.length > 0 ? (events[0].id ?? '') : ''
  }

  private layerFlags(): OccultationMapLayerFlags {
    return this.mapLayerFlags !== undefined ? this.mapLayerFlags : this.localMapLayerFlags
  }

  private mapFilterValue(): string {
    const clean = this.model.mapFilter.trim()
    return clean.length > 0 ? clean : 'selected'
  }

  private detailOverlay(): OccultationMapOverlay | undefined {
    if (this.mapSceneRevision < 0) return undefined
    const events = this.eventsForMap()
    if (events.length === 0) return undefined
    return mapSceneController.overlayScene(events, this.selectedMapId(), 'selected',
      this.layerFlags(), this.language, this.model.mapRadiusKm)
  }

  private detailLegend(): string {
    const overlay = this.detailOverlay()
    return overlay !== undefined ? overlay.legend : ''
  }

  private modalOverlay(): OccultationMapOverlay | undefined {
    if (this.mapSceneRevision < 0) return undefined
    const events = this.eventsForMap()
    if (events.length === 0) return undefined
    return mapSceneController.overlayScene(events, this.selectedMapId(), this.mapFilterValue(),
      this.layerFlags(), this.language, this.model.mapRadiusKm)
  }

  private mapVisible(): boolean {
    return this.mapOpen !== undefined ? this.mapOpen : this.internalMapOpen
  }

  private setMapVisible(open: boolean): void {
    if (this.mapOpen === undefined) this.internalMapOpen = open
    if (this.onMapOpenChange !== undefined) this.onMapOpenChange(open)
  }

  private toggleLayer(layer: string): void {
    if (this.onToggleMapLayer !== undefined) {
      this.onToggleMapLayer(layer)
      return
    }
    const clean = layer.trim().toLowerCase()
    const current = this.layerFlags()
    const next: OccultationMapLayerFlags = {
      centerlines: current.centerlines,
      bounds: current.bounds,
      uncertainty: current.uncertainty,
      dayNight: current.dayNight
    }
    if (clean === 'centerline' || clean === 'centerlines') {
      next.centerlines = !current.centerlines
    } else if (clean === 'bounds') {
      next.bounds = !current.bounds
    } else if (clean === 'uncertainty') {
      next.uncertainty = !current.uncertainty
    } else if (clean === 'daynight' || clean === 'day-night') {
      next.dayNight = !current.dayNight
    } else {
      return
    }
    this.localMapLayerFlags = next
  }

  private dispatchAction(actionId: string): void {
    if (this.onAction !== undefined) this.onAction(actionId)
  }

  private dispatchBack(): void {
    if (this.onBack !== undefined) this.onBack()
  }

  private openIotaGuide(handbook: boolean): void {
    if (this.onOpenExternalUrl === undefined) return
    this.onOpenExternalUrl(handbook
      ? 'https://occultations.org/publications/rasc/2026/lunar26.pdf'
      : 'https://occultations.org/')
  }

  @Builder
  private detailTopBar() {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Text(this.t('‹ 返回', '‹ Back'))
          .fontSize(this.fs(12.5)).fontColor(this.c.text)
      }
      .id('occultation-detail-back')
      .height(this.ch(34)).padding({ left: 12, right: 12 })
      .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => { this.dispatchBack() })
      Text(this.model.pageTitle)
        .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text)
        .lineHeight(this.fs(14) * 1.35)
        .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: 4, bottom: 2 })
  }

  @Builder
  private summaryCard() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(this.model.view.kindLabel)
          .fontSize(this.fs(10.5))
          .fontColor(this.c.text)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_PILL)
        Text(this.model.view.dateTimeText)
          .fontSize(this.fs(11.5))
          .fontColor(this.c.sub)
          .layoutWeight(1)
        if (this.model.view.statusLabel.length > 0) {
          Text(this.model.view.statusLabel)
            .fontSize(this.fs(10))
            .fontColor(this.model.view.statusColor)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor(this.model.view.statusBg)
            .borderRadius(UI_RADIUS_PILL)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      Text(this.model.view.title)
        .fontSize(this.fs(19))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.c.text)
        .lineHeight(this.fs(19) * 1.3)
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.model.summaryText.length > 0) {
        Text(this.model.summaryText)
          .fontSize(this.fs(11.5))
          .fontColor(this.c.sub)
          .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.c.soft)
    .borderRadius(UI_RADIUS_CARD)
    .border({ width: 0.8, color: this.c.border })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private textBlock(title: string, lines: Array<string>) {
    Column({ space: 4 }) {
      if (title.length > 0) {
        Text(title)
          .fontSize(this.fs(12.5))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.text)
          .width('100%')
      }
      ForEach(lines, (line: string, index: number) => {
        Text(line)
          .fontSize(this.fs(11.5))
          .lineHeight(this.fs(11.5) * 1.55)
          .fontColor(this.c.sub)
          .width('100%')
      }, (line: string, index: number) => title + ':' + index.toString() + ':' + line)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.c.soft)
    .borderRadius(UI_RADIUS_CARD)
    .border({ width: 0.8, color: this.c.border })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private rowActionButton(spec: OccultationDetailActionSpec) {
    Button(spec.label, { type: ButtonType.Capsule })
      .id(spec.id)
      .layoutWeight(1).height(this.ch(40)).padding({ left: 4, right: 4 }).fontSize(this.fs(11.5))
      .backgroundColor(spec.style === 'accent' ? this.c.accent : this.c.softStrong)
      .fontColor(spec.style === 'accent' ? this.c.onAccent : this.c.text)
      .enabled(spec.enabled)
      .opacity(spec.enabled ? 1 : 0.45)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .onClick(() => { this.dispatchAction(spec.id) })
  }

  @Builder
  private wideActionButton(spec: OccultationDetailActionSpec) {
    Button(spec.label, { type: ButtonType.Capsule })
      .id(spec.id)
      .width('100%').height(this.ch(38)).fontSize(this.fs(11.5))
      .backgroundColor(spec.style === 'accent' ? this.c.accent : this.c.softStrong)
      .fontColor(spec.style === 'accent' ? this.c.onAccent : this.c.text)
      .enabled(spec.enabled)
      .opacity(spec.enabled ? 1 : 0.45)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .onClick(() => { this.dispatchAction(spec.id) })
  }

  @Builder
  private metaActionButton(spec: OccultationDetailActionSpec) {
    Button(spec.label, { type: ButtonType.Capsule })
      .id(spec.id)
      .height(this.ch(42)).padding({ left: 14, right: 14 }).fontSize(this.fs(13))
      .backgroundColor(spec.style === 'accent' ? this.c.accent : this.c.softStrong)
      .fontColor(spec.style === 'accent' ? this.c.onAccent : this.c.text)
      .enabled(spec.enabled)
      .opacity(spec.enabled ? 1 : 0.45)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .onClick(() => { this.dispatchAction(spec.id) })
  }

  private actionRowKey(row: OccultationDetailActionRow): string {
    let key = row.key
    for (let i = 0; i < row.actions.length; i++) {
      const spec = row.actions[i]
      key += `|${spec.id}:${spec.label}:${spec.enabled ? 1 : 0}:${spec.style}:${spec.fullWidth ? 1 : 0}`
    }
    return key
  }

  @Builder
  private actionRow(row: OccultationDetailActionRow) {
    if (row.actions.length === 1 && row.actions[0].fullWidth) {
      this.wideActionButton(row.actions[0])
    } else {
      Row({ space: 6 }) {
        ForEach(row.actions, (spec: OccultationDetailActionSpec) => {
          this.rowActionButton(spec)
        }, (spec: OccultationDetailActionSpec) => `${spec.id}:${spec.label}:${spec.enabled ? 1 : 0}:${spec.style}`)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private metaRow() {
    Column({ space: 8 }) {
      if (this.model.metaTimeText.length > 0 || this.model.metaActions.length > 0) {
        Row({ space: 8 }) {
          Row({ space: 2 }) {
            if (this.model.metaTimeText.length > 0) {
              Text(this.model.metaTimeText)
                .fontSize(this.fs(13)).fontColor(this.c.sub)
            }
            if (this.model.metaTip.length > 0) {
              InfoTipButton({
                title: this.model.metaTipTitle.length > 0
                  ? this.model.metaTipTitle : this.t('观测说明', 'Observation Note'),
                tip: this.model.metaTip
              })
            }
          }
            .layoutWeight(1)
            .alignItems(VerticalAlign.Center)
          ForEach(this.model.metaActions, (spec: OccultationDetailActionSpec) => {
            this.metaActionButton(spec)
          }, (spec: OccultationDetailActionSpec) => `${spec.id}:${spec.label}:${spec.enabled ? 1 : 0}:${spec.style}`)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      if (this.model.metaNote.length > 0) {
        Row({ space: 6 }) {
          Text(this.model.metaNote)
            .fontSize(this.fs(11.5))
            .fontColor(this.c.sub)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .backgroundColor(this.c.soft)
        .borderRadius(UI_RADIUS_CONTROL)
      }
    }
    .width('100%')
  }

  @Builder
  private localRecomputeSection(local: OccultationDetailLocalRecompute) {
    if (local.loading) {
      Row({ space: 8 }) {
        LoadingProgress().width(18).height(18).color(this.c.accent)
        Text(local.loadingText)
          .fontSize(this.fs(11.5)).fontColor(this.c.sub)
      }.width('100%').padding({ left: 4 })
    } else if (local.error.length > 0) {
      Text(local.error)
        .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 4 })
    } else if (local.hasResult) {
      Column({ space: 4 }) {
        Text(local.resultTitle)
          .fontSize(this.fs(11.5)).fontWeight(FontWeight.Medium).fontColor(this.c.text).width('100%')
        if (local.showContacts && local.contacts.length > 0) {
          OccultationContactStrip({
            contacts: local.contacts,
            eventKind: local.eventKind,
            eventSubtype: local.eventSubtype,
            language: this.language,
            scopeLabel: this.t('本地接触时刻', 'Local contacts'),
            referenceJd: local.referenceJd,
            dense: true
          })
        }
        ForEach(local.lines, (line: string, index: number) => {
          Text(line).fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.text).width('100%')
        }, (line: string, index: number) => 'local-r:' + index.toString() + ':' + line)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.soft)
      .borderRadius(UI_RADIUS_CONTROL)
      .alignItems(HorizontalAlign.Start)
    } else if (local.hint.length > 0) {
      Text(local.hint)
        .fontSize(this.fs(11)).lineHeight(this.fs(11) * 1.5).fontColor(this.c.sub).width('100%')
        .padding({ left: 4, right: 4 })
    }
  }

  @Builder
  private iotaGuideCard() {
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

  @Builder
  private mapPlaceholder(isError: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 12 }) {
        if (!isError) {
          LoadingProgress().width(32).height(32).color(this.c.accent)
        }
        Text(isError
          ? this.t('暂无可用的地图几何数据', 'No map geometry available')
          : this.t('正在准备事件地图…', 'Preparing event map…'))
          .fontSize(this.fs(13)).fontColor(this.c.text)
          .textAlign(TextAlign.Center)
        Button(this.t('关闭', 'Close'), { type: ButtonType.Capsule })
          .id('occultation-map-loading-close')
          .height(this.ch(38)).padding({ left: 18, right: 18 }).fontSize(this.fs(12.5))
          .backgroundColor(this.c.softStrong).fontColor(this.c.text)
          .clickEffect({ level: ClickEffectLevel.LIGHT })
          .onClick(() => { this.setMapVisible(false) })
      }
      .padding(20)
      .alignItems(HorizontalAlign.Center)
    }
    .id('occultation-map-loading-placeholder')
    .width('100%').height('100%')
    .backgroundColor(this.c.isNight ? '#120706' : '#0B1320')
    .onClick(() => {})
  }

  @Builder
  private resultMapModalBuilder() {
    Stack() {
      if (this.modalOverlay() !== undefined) {
        CalendarEclipsePetalModal({
          language: this.language,
          observerLat: this.observerLat,
          observerLon: this.observerLon,
          earthMapUri: this.earthMapUri,
          onlineMapAllowed: this.onlineMapAllowed,
          localGlobeAllowed: this.localGlobeAllowed,
          mapDialog: this.mapDialog,
          mapMode: 'generic',
          genericOverlay: this.modalOverlay(),
          genericLayerFlags: this.layerFlags(),
          genericFilters: this.model.mapFilters,
          genericFilter: this.mapFilterValue(),
          onProbeGeneric: this.onProbeMapLocation,
          onDescribePlace: this.onDescribePlace,
          onSelectGenericEvent: this.onSelectMapEvent,
          onSetGenericFilter: this.onSetMapFilter,
          onToggleGenericLayer: (layer: string): void => { this.toggleLayer(layer) },
          onOpenExternalMap: (name: string, latitude: number, longitude: number): void => {
            this.setMapVisible(false)
            if (this.onOpenExternalMap !== undefined) this.onOpenExternalMap(name, latitude, longitude)
          },
          onSimulateGenericAtLocation: this.onSimulateMapLocation,
          onClose: () => { this.setMapVisible(false) }
        })
      } else if (this.eventsForMap().length === 0) {
        this.mapPlaceholder(true)
      } else {
        this.mapPlaceholder(false)
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column({ space: 10 }) {
      if (this.showHeader) {
        this.detailTopBar()
      }

      OccultationTransitDiagram({
        kind: this.model.view.diagram.kind,
        targetKind: this.model.view.diagram.targetKind,
        separationDeg: this.model.view.diagram.separationDeg,
        targetDiameterArcsec: this.model.view.diagram.targetDiameterArcsec,
        satelliteDiameterArcsec: this.model.view.diagram.satelliteDiameterArcsec,
        occulterDiameterArcsec: this.model.view.diagram.occulterDiameterArcsec,
        localVisible: this.model.view.diagram.localVisible,
        eventJd: this.model.view.diagram.eventJd,
        skyTrackPaDeg: this.model.view.diagram.skyTrackPaDeg,
        skyOffsetPaDeg: this.model.view.diagram.skyOffsetPaDeg,
        seed: this.model.view.diagram.seed,
        diagramHeight: 176,
        diagramRadius: UI_RADIUS_CARD,
        showNorthBadge: true,
        nightMode: this.c.isNight,
        diagramKey: this.model.view.diagram.diagramKey + ':page:176:' + (this.c.isNight ? 'n' : 'd')
      }).width('100%')

      this.summaryCard()

      OccultationMapPreview({
        mapOverlay: this.detailOverlay(),
        observerLat: this.observerLat,
        observerLon: this.observerLon,
        language: this.language,
        showOpenHint: true,
        onOpen: () => { this.setMapVisible(true) }
      })
      if (this.detailLegend().length > 0) {
        Text(this.detailLegend())
          .fontSize(this.fs(10.5))
          .lineHeight(this.fs(10.5) * 1.45)
          .fontColor(this.c.sub)
          .width('100%')
          .padding({ left: 2, right: 2 })
      }

      OccultationContactStrip({
        contacts: this.model.contacts,
        eventKind: this.model.eventKind,
        eventSubtype: this.model.eventSubtype,
        language: this.language,
        scopeLabel: this.t('接触时刻', 'Contacts'),
        referenceJd: this.model.referenceJd
      })

      if (this.model.extraLines.length > 0) {
        this.textBlock(this.model.extraLinesTitle, this.model.extraLines)
      }

      this.metaRow()

      ForEach(this.model.actionRows, (row: OccultationDetailActionRow) => {
        this.actionRow(row)
      }, (row: OccultationDetailActionRow) => this.actionRowKey(row))

      ForEach(this.model.statusMessages, (line: string, index: number) => {
        Text(line)
          .fontSize(this.fs(10.5))
          .lineHeight(this.fs(10.5) * 1.45)
          .fontColor(this.c.sub)
          .width('100%')
          .padding({ left: 4, right: 4 })
      }, (line: string, index: number) => 'status:' + index.toString() + ':' + line)

      if (this.model.localRecompute !== undefined) {
        this.localRecomputeSection(this.model.localRecompute)
      }

      ForEach(this.model.notices, (notice: OccultationDetailNotice, index: number) => {
        Text(notice.text)
          .id(notice.id)
          .fontSize(this.fs(10.5))
          .lineHeight(this.fs(10.5) * 1.5)
          .fontColor(this.c.warning)
          .width('100%')
      }, (notice: OccultationDetailNotice, index: number) => notice.id + ':' + index.toString())

      if (this.model.showIotaGuide && this.onOpenExternalUrl !== undefined) {
        this.iotaGuideCard()
      }

      if (this.model.detailLines.length > 0) {
        this.textBlock(this.model.detailLinesTitle, this.model.detailLines)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .bindContentCover(this.mapVisible(), this.resultMapModalBuilder(), {
      modalTransition: ModalTransition.DEFAULT,
      onDisappear: () => {
        if (this.mapVisible()) this.setMapVisible(false)
      }
    })
  }
}
