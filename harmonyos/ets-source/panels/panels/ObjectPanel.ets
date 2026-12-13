import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { I18n } from '../../pages/I18n'
import { OFFLINE_APPGALLERY_BUILD } from '../../pages/MainWindowModels'
import { ObjectDetailStore } from '../../state/ObjectDetailStore'
import { ObjectMediaStore } from '../../state/ObjectMediaStore'
import { TelescopeStore } from '../../state/TelescopeStore'
import { ObjectDataRow, DetailSectionTitle } from '../object/DetailRows'
import { StructuredDetailRows } from '../object/StructuredDetailRows'
import { SelectedCoordinateRows } from '../object/DetailLiveRows'
import { TabletInspectorMediaGroup } from '../object/TabletInspectorMediaGroup'
import { SatellitePass, StationComplexMember } from '../../pages/StellariumTypes'
import { SatellitePassDetails, StationComplexSection, StationCrewSection } from '../object/SatellitePassDetails'
import { Lx200ObjectControls } from '../telescope/Lx200ObjectControls'
import { QuickChipRow } from '../../common/ui/QuickChipRow'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// 天体详情面板，对应 `activePanel === 'object'`。
//
// 详情/媒体/望远镜三个 store 走 @ObjectLink；观测计划状态由宿主派生后以 @Prop 传入；
// `viewLock`/`speechStatus` 与渲染管线
// 逐帧写入的 modelRendering/modelTexturePixels 仍由宿主持有并以 @Prop 传入
// （逐帧字段不入被观察 store）。原生桥动作与文案助手读宿主状态，均以回调返回。
// 分支根为并列多根，故包一层 Column()（无 space，保持原间距）。
@Component
export struct ObjectPanel {
  @ObjectLink objectDetailStore: ObjectDetailStore
  @ObjectLink objectMediaStore: ObjectMediaStore
  @ObjectLink telescopeStore: TelescopeStore
  @Prop inObservingList: boolean
  @Prop fullInspectorRequested: boolean
  @Prop viewLock: boolean
  @Prop speechStatus: string
  @Prop isPlannedModel: boolean
  @Prop imageHeight: number
  @Prop iconName: string
  @Prop inlineModelSize: number
  @Prop modelReady: boolean
  @Prop modelRendering: boolean
  @Prop hasModelTexture: boolean
  @Prop modelNotice: string
  @Prop warmupText: string
  @Prop fallbackKind: string
  @Prop satVisible: boolean
  @Prop tleEpoch: string
  @State private c: ThemeSlots = DEFAULT_SLOTS
  nameOf: (raw: string) => string = (raw: string) => raw
  typeOf: (type: string) => string = (type: string) => type
  statusOf: (en: string) => string = (en: string) => en
  displayValue: (key: string) => string = () => ''
  onChip: (id: string) => void = () => {}
  onToggleObserving: () => void = () => {}
  onRecordObserving: () => void = () => {}
  onGotoReselect: () => void = () => {}
  onSpeak: () => void = () => {}
  onOpenMedia: () => void = () => {}
  onRetryMedia: () => void = () => {}
  onModelExpand: () => void = () => {}
  onModelTouch: (event: TouchEvent) => void = () => {}
  onLoadSatPasses: () => void = () => {}
  onJumpToPass: (pass: SatellitePass) => void = () => {}
  onJumpToCometTail: () => void = () => {}
  onSelectComplexMember: (member: StationComplexMember) => void = () => {}
  onGoto: () => void = () => {}
  onSync: () => void = () => {}
  onAbort: () => void = () => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  build() {
    Column() {
      if (this.objectDetailStore.selectedName.length === 0) {
        Column() {
          Text(I18n.t('i0109')).fontSize(14).fontColor(this.c.sub).margin({ top: 20 })
          Text(I18n.t('i0110')).fontSize(12).fontColor(this.c.tertiary).margin({ top: 6 })
        }.width('100%').height(100).justifyContent(FlexAlign.Center)
      } else {
        Row() {
          Text(this.nameOf(this.objectDetailStore.selectedName))
            .fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.c.textStrong).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.width('100%').padding({ left: 4, right: 4, top: 2, bottom: 4 }).margin({ bottom: 2 })
        Row() {
          Text(this.typeOf(this.objectDetailStore.selectedType))
            .fontSize(11).fontColor(this.c.iconTertiary)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
          Blank()
          Text(this.objectDetailStore.selectedStatus === 'Selected' && this.viewLock ? I18n.t('view_lock_status_on') : this.statusOf(this.objectDetailStore.selectedStatus))
            .fontSize(11).fontColor(this.c.sub)
        }.width('100%').padding({ left: 4, right: 4 }).height(20).margin({ bottom: 8 })

        if (this.objectDetailStore.selectedCometTailBestJD > 0 && this.objectDetailStore.selectedCometTailBestDate.length > 0) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text('最佳彗尾时机 · ' + this.objectDetailStore.selectedCometTailBestDate)
                .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.textStrong)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('一键跳转至近日点附近高亮度彗尾窗口')
                .fontSize(11).fontColor(this.c.sub)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button('前往观赏')
              .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.textStrong)
              .backgroundColor(this.c.chipActiveBg).borderRadius(UI_RADIUS_CONTROL)
              .height(30).padding({ left: 10, right: 10 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => { this.onJumpToCometTail() })
          }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .backgroundColor(this.c.soft)
            .borderRadius(UI_RADIUS_CONTROL)
            .margin({ bottom: 8 })
            .alignItems(VerticalAlign.Center)
        }

        // 直接绑定 store 字段：经 @Builder 参数传递会按值捕获，导致不刷新
        if (this.objectDetailStore.selectedMagnitude.length > 0) {
          Row() {
            Text(I18n.t('i0007')).fontSize(12).fontColor(this.c.sub).width(72)
            Text(this.objectDetailStore.selectedMagnitude).fontSize(14).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.height(28).width('100%').padding({ left: 10, right: 10 })
        }
        if (this.objectDetailStore.selectedCoordEq.length > 0) {
          Row() {
            Text(I18n.t('i0008')).fontSize(12).fontColor(this.c.sub).width(72)
            Text(this.objectDetailStore.selectedCoordEq).fontSize(14).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.height(28).width('100%').padding({ left: 10, right: 10 })
        }
        if (this.objectDetailStore.selectedCoordAlt.length > 0) {
          Row() {
            Text(I18n.t('i0009')).fontSize(12).fontColor(this.c.sub).width(72)
            Text(this.objectDetailStore.selectedCoordAlt).fontSize(14).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.height(28).width('100%').padding({ left: 10, right: 10 })
        }
        if (this.objectDetailStore.selectedConstellation.length > 0) {
          Row() {
            Text(I18n.t('i0010')).fontSize(12).fontColor(this.c.sub).width(72)
            Text(this.nameOf(this.objectDetailStore.selectedConstellation)).fontSize(14).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.height(28).width('100%').padding({ left: 10, right: 10 })
        }
        if (this.objectDetailStore.selectedDistance.length > 0) {
          Row() {
            Text(I18n.t('i0011')).fontSize(12).fontColor(this.c.sub).width(72)
            Text(this.objectDetailStore.selectedDistance).fontSize(14).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.height(28).width('100%').padding({ left: 10, right: 10 })
        }
        if (this.objectDetailStore.selectedInfo.length > 0) {
          Text(this.objectDetailStore.selectedInfo)
            .fontSize(12)
            .fontColor(this.c.sub)
            .lineHeight(18)
            .width('100%')
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 10, right: 10, top: 9, bottom: 9 })
            .backgroundColor(this.c.soft)
            .border({ width: 1, color: this.c.border })
            .borderRadius(UI_RADIUS_CONTROL)
            .margin({ top: 8, bottom: 8 })
        }
        StationCrewSection({
          store: this.objectDetailStore, tablet: true
        })
        if (this.fullInspectorRequested) {
          Divider().color(this.c.border).margin({ top: 8, bottom: 8 })
          TabletInspectorMediaGroup({
            store: this.objectMediaStore,
            detailStore: this.objectDetailStore,
            isPlannedModel: this.isPlannedModel,
            imageHeight: this.imageHeight,
            iconName: this.iconName,
            inlineModelSize: this.inlineModelSize,
            modelReady: this.modelReady,
            modelRendering: this.modelRendering,
            hasModelTexture: this.hasModelTexture,
            modelNotice: this.modelNotice,
            warmupText: this.warmupText,
             fallbackKind: this.fallbackKind,
             onOpen: () => { this.onOpenMedia() },
            onRetry: () => { this.onRetryMedia() },
            onModelExpand: () => { this.onModelExpand() },
            onModelTouch: (event: TouchEvent) => { this.onModelTouch(event) }
          })
          StationComplexSection({
            store: this.objectDetailStore, tablet: true,
            onSelectMember: (member: StationComplexMember) => { this.onSelectComplexMember(member) }
          })
          SatellitePassDetails({
            store: this.objectDetailStore, tablet: true, visible: this.satVisible, tleEpoch: this.tleEpoch,
            onLoad: () => { this.onLoadSatPasses() },
            onJumpToPass: (pass: SatellitePass) => { this.onJumpToPass(pass) }
          })
          DetailSectionTitle({ title: '坐标参考', tablet: true })
          SelectedCoordinateRows({ store: this.objectDetailStore, tablet: true })
          DetailSectionTitle({ title: '实时观测', tablet: true })
          ObjectDataRow({ label: '时角', value: this.displayValue('selectedHourAngle') })
          ObjectDataRow({ label: '平恒星时', value: this.displayValue('selectedMeanSiderealTime') })
          ObjectDataRow({ label: '视恒星时', value: this.displayValue('selectedApparentSiderealTime') })
          ObjectDataRow({ label: I18n.t('s0700'), value: this.displayValue('selectedRise') })
          ObjectDataRow({ label: I18n.t('s0701'), value: this.displayValue('selectedTransit') })
          ObjectDataRow({ label: I18n.t('s0702'), value: this.displayValue('selectedSet') })
          ObjectDataRow({ label: I18n.t('i0291'), value: this.displayValue('selectedPhase') })
          ObjectDataRow({ label: I18n.t('i0255'), value: this.displayValue('selectedElongation') })
          StructuredDetailRows({ store: this.objectDetailStore, tablet: false })
        }
        Row({ space: 8 }) {
          Button(this.inObservingList ? I18n.t('obs_plan_remove_target') : I18n.t('obs_detail_add_plan'))
            .fontSize(13).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(36).layoutWeight(1)
            .onClick(() => { this.onToggleObserving() })
          Button(I18n.t('obs_detail_record'))
            .fontSize(13).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
            .borderRadius(UI_RADIUS_CONTROL).height(36).layoutWeight(1)
            .onClick(() => { this.onRecordObserving() })
        }
        .width("100%").margin({ top: 4, bottom: 4 })
        QuickChipRow({ items: [
          { id: 'refresh', label: I18n.t('s0721') },
          { id: 'center', label: I18n.t('s0741') },
          { id: this.viewLock ? 'unlock-view' : 'lock-view', label: this.viewLock ? I18n.t('btn_unlock_view') : I18n.t('btn_lock_view') }
        ], onChip: (id: string) => { this.onChip(id) } })
        Row({ space: 6 }) {
          Button(I18n.t('i0134')).fontSize(11).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 10, right: 10 })
            .onClick(() => { this.onGotoReselect() })
          Button(I18n.t('s0760')).fontSize(11).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 10, right: 10 })
            .onClick(() => { this.onSpeak() })
        }.width('100%').padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 4 })
        if (this.speechStatus.length > 0) {
          Text(this.speechStatus).fontSize(10).fontColor(this.c.actionConfirm).width('100%').padding({ left: 4, right: 4 })
        }
        if (!OFFLINE_APPGALLERY_BUILD) {
          Lx200ObjectControls({
            store: this.telescopeStore,
            onGoto: () => { this.onGoto() },
            onSync: () => { this.onSync() },
            onAbort: () => { this.onAbort() }
          })
        }
      }
    }.width('100%')
  }
}
