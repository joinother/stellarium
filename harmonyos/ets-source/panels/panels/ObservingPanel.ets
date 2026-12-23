import { Theme } from '@kit.ArkUI'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { I18n } from '../../pages/I18n'
import {
  WutTarget, ObservationHistoryEntry, ObservationLogEntry, ObservationPlanTargetInput,
  ObservationEditRequestPayload, ObservationRecordRequestPayload
} from '../../pages/StellariumTypes'
import {
  observationPlanDisplayName, observationPlanEntryLocationName, observationPlanJdText,
  observationPlanTargetKey
} from '../../common/derive/observingPlan'
import { WutStore } from '../../state/WutStore'
import { ObservationPlanStore } from '../../state/ObservationPlanStore'
import { ObservationLogStore } from '../../state/ObservationLogStore'
import { ObservingPlanTab } from '../observing/ObservingPlanTab'
import { ObservingRecordsTab } from '../observing/ObservingRecordsTab'
import { ObservingRecordForm } from '../observing/ObservingRecordForm'
import { UI_OPTION_ANIMATION_MS, UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { MODAL_SCRIM_COLOR, modalCardSurface } from '../../common/ui/ModalDialog'

// 观测面板：观测计划 / 观测记录 / 今晚推荐三页签。
// 记录与编辑观测共用一个 sheet（本组件持有），保证两个页面的表单架构、
// 键盘避让和备注响应式布局完全一致；页签只负责触发与列表管理。
@Component
export struct ObservingPanel {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @ObjectLink wutStore: WutStore
  @ObjectLink observationPlanStore: ObservationPlanStore
  @ObjectLink observationLogStore: ObservationLogStore
  @Prop @Watch('onRecordRequestChanged') recordRequest: string = ''
  @Prop @Watch('onEditRequestChanged') editRequest: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  // 语义 CLI setObservingTab 与面板页签共用同一状态。
  @StorageLink('stellariumObservingTab') private activeTab: string = 'plan'

  @State private recordDraft: ObservationLogEntry | undefined = undefined
  @State private recordTarget: ObservationPlanTargetInput | undefined = undefined
  @State private recordAnchorSet: string = 'plan'
  @State private recordListId: string = ''
  @State private recordError: string = ''
  @State private editEntry: ObservationLogEntry | undefined = undefined
  @State private editListId: string = ''
  @State private editError: string = ''
  private lastRecordRequest: string = ''
  private lastEditRequest: string = ''

  onOpenSearch: () => void = () => {}
  onSelectCategory: (category: string) => void = () => {}
  onRefreshTargets: () => void = () => {}
  onJumpTarget: (target: WutTarget) => void = () => {}
  onAddTarget: (target: WutTarget) => void = () => {}
  targetTitleOf: (target: WutTarget) => string = () => ''
  targetSubtitleOf: (target: WutTarget) => string = () => ''
  typeOf: (type: string) => string = (type: string) => type

  onCreatePlan: (name: string, description: string) => boolean = () => false
  onRenamePlan: (id: string, name: string, description: string) => boolean = () => false
  onDeletePlan: (id: string) => void = () => {}
  onSetActivePlan: (id: string) => void = () => {}
  onRemovePlanTarget: (targetKey: string) => void = () => {}
  onUpdatePlanTarget: (targetKey: string, priority: string, plannedDate: string, notes: string) => boolean =
    () => false
  onRecordPlanTarget: (target: ObservationPlanTargetInput, listId: string, magnitude: string, notes: string) =>
    boolean = () => false
  onBeginRecord: (target: ObservationPlanTargetInput, listId: string, tab: string) => void =
    (target: ObservationPlanTargetInput, listId: string, tab: string) => {}
  onCancelRecord: () => void = () => {}
  onFocusTarget: (designation: string) => void = (designation: string) => {}
  onConsumeRecordRequest: () => void = () => {}
  onConsumeEditRequest: () => void = () => {}
  onLoadTargetHistory: (targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void) => void =
    (targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void) => { onDone([]) }

  onLoadEntries: (listId: string) => void = () => {}
  onCreateList: (name: string, description: string) => boolean = () => false
  onRenameList: (id: string, name: string, description: string) => boolean = () => false
  onDeleteList: (id: string) => void = () => {}
  currentTargetOf: () => ObservationPlanTargetInput | null = () => null
  onUpdateEntry: (listId: string, entryId: string, notes: string, magnitude: string) => boolean = () => false
  onDeleteEntry: (listId: string, entryId: string) => void = () => {}
  onImportFile: () => void = () => {}
  onImportImage: () => void = () => {}
  onExportCurrent: (listId: string) => void = () => {}
  onExportAll: () => void = () => {}
  onShare: (listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string) => void =
    (listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string) => {}
  onReplayEntry: (entry: ObservationLogEntry, listId: string) => void =
    (entry: ObservationLogEntry, listId: string) => {}
  onRequestTle: (target: string, onDone: (line1: string, line2: string) => void) => void =
    (target: string, onDone: (line1: string, line2: string) => void) => {}

  aboutToAppear(): void {
    this.onRecordRequestChanged()
    this.onEditRequestChanged()
  }

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  private wutInPlan(target: WutTarget): boolean {
    const designation = (target.englishName ?? '').trim().length > 0
      ? (target.englishName ?? '').trim() : (target.name ?? '').trim()
    if (designation.length === 0) return false
    return this.observationPlanStore.target(observationPlanTargetKey(target.objectType ?? '', designation)) !== null
  }

  private defaultRecordListId(): string {
    if (this.observationLogStore.defaultListId.length > 0) return this.observationLogStore.defaultListId
    return this.observationLogStore.lists.length > 0 ? this.observationLogStore.lists[0].id : ''
  }

  private onRecordRequestChanged(): void {
    if (this.recordRequest.length === 0 || this.recordRequest === this.lastRecordRequest) return
    this.lastRecordRequest = this.recordRequest
    try {
      const payload = JSON.parse(this.recordRequest) as ObservationRecordRequestPayload
      const draft = payload.entry
      if (draft === undefined || draft.entryId === undefined || draft.entryId.length === 0) return
      this.recordDraft = draft
      this.recordTarget = this.targetInputOf(draft)
      this.recordAnchorSet = payload.tab === 'records' ? 'records' : 'plan'
      this.recordListId = payload.listId !== undefined && payload.listId.length > 0
        ? payload.listId : this.defaultRecordListId()
      this.recordError = ''
      this.onConsumeRecordRequest()
    } catch (_error) {
      // 非 JSON 请求忽略；正常入口始终写 JSON。
    }
  }

  private onEditRequestChanged(): void {
    if (this.editRequest.length === 0 || this.editRequest === this.lastEditRequest) return
    this.lastEditRequest = this.editRequest
    try {
      const payload = JSON.parse(this.editRequest) as ObservationEditRequestPayload
      let entry: ObservationLogEntry | undefined = payload.entry
      if (entry === undefined) {
        // 兼容旧载荷：整个 payload 就是条目。
        entry = JSON.parse(this.editRequest) as ObservationLogEntry
      }
      if (entry === undefined || entry.entryId === undefined || entry.entryId.length === 0) return
      this.openEntryEdit(entry, payload.listId !== undefined ? payload.listId : '')
      this.onConsumeEditRequest()
    } catch (_error) {
      // 非 JSON 请求忽略；正常入口始终写 JSON。
    }
  }

  private openEntryEdit(entry: ObservationLogEntry, listId: string): void {
    this.editEntry = entry
    this.editListId = listId.length > 0 ? listId : this.defaultRecordListId()
    this.editError = ''
  }

  // 只有人造卫星有 TLE；自然卫星/月球不显示“添加两行轨道参数”。
  private isSatelliteTarget(type: string, objtype: string): boolean {
    const value = (type + ' ' + objtype).toLowerCase()
    return value.includes('satellite') || value.includes('artificial') || objtype.includes('人造')
  }

  private targetInputOf(entry: ObservationLogEntry): ObservationPlanTargetInput {
    const magnitude = entry.magnitude.length > 0 ? Number(entry.magnitude) : Number.NaN
    return {
      designation: entry.designation,
      name: entry.name,
      nameI18n: entry.nameI18n,
      type: entry.type,
      objtype: entry.objtype,
      catalogId: entry.designation,
      magnitude: Number.isFinite(magnitude) ? magnitude : -999,
      constellation: entry.constellation,
      hasManualCoords: false
    }
  }

  private entryName(entry: ObservationLogEntry): string {
    return observationPlanDisplayName(entry.nameI18n, entry.name, entry.designation)
  }

  private entryTime(entry: ObservationLogEntry): string {
    return entry.localTime.length > 0 ? entry.localTime : observationPlanJdText(entry.jd)
  }

  private entryLocation(entry: ObservationLogEntry): string {
    return observationPlanEntryLocationName(entry)
  }

  private entryCoords(entry: ObservationLogEntry): string {
    if (entry.ra.length === 0 && entry.dec.length === 0) return ''
    return entry.ra + (entry.dec.length > 0 ? ' / ' + entry.dec : '')
  }

  private entryFov(entry: ObservationLogEntry): string {
    return entry.fov > 0 ? entry.fov.toFixed(2) + '°' : ''
  }

  private entryMode(entry: ObservationLogEntry): string {
    return entry.timeMode === 'simulated'
      ? I18n.t('obs_record_mode_simulated') : I18n.t('obs_record_mode_live')
  }

  private submitRecord(listId: string, magnitude: string, notes: string): void {
    const target = this.recordTarget
    if (target === undefined) {
      this.recordError = I18n.t('obs_record_save_failed')
      return
    }
    if (listId.length === 0) {
      this.recordError = I18n.t('obs_record_no_list')
      return
    }
    if (!this.onRecordPlanTarget(target, listId, magnitude, notes)) {
      this.recordError = I18n.t('obs_record_save_failed')
      return
    }
    this.recordDraft = undefined
    this.recordTarget = undefined
  }

  private cancelRecord(): void {
    const hadDraft = this.recordDraft !== undefined
    this.recordDraft = undefined
    this.recordTarget = undefined
    this.recordError = ''
    if (hadDraft) this.onCancelRecord()
  }

  private submitEdit(listId: string, magnitude: string, notes: string): void {
    const entry = this.editEntry
    if (entry === undefined) return
    if (!this.onUpdateEntry(this.editListId.length > 0 ? this.editListId : listId,
      entry.entryId, notes, magnitude)) {
      this.editError = I18n.t('obs_record_save_failed')
      return
    }
    this.editEntry = undefined
  }

  private cancelEdit(): void {
    this.editEntry = undefined
    this.editError = ''
  }

  private closeRecordSheet(): void {
    if (this.recordDraft !== undefined) {
      this.cancelRecord()
    } else {
      this.cancelEdit()
    }
  }

  @Builder
  private planTab() {
    ObservingPlanTab({
      planStore: this.observationPlanStore,
      logStore: this.observationLogStore,
      onCreatePlan: (name: string, description: string): boolean => this.onCreatePlan(name, description),
      onRenamePlan: (id: string, name: string, description: string): boolean =>
        this.onRenamePlan(id, name, description),
      onDeletePlan: (id: string): void => { this.onDeletePlan(id) },
      onSetActivePlan: (id: string): void => { this.onSetActivePlan(id) },
      onRemoveTarget: (targetKey: string): void => { this.onRemovePlanTarget(targetKey) },
      onUpdateTarget: (targetKey: string, priority: string, plannedDate: string, notes: string): boolean =>
        this.onUpdatePlanTarget(targetKey, priority, plannedDate, notes),
      onBeginRecord: (target: ObservationPlanTargetInput, listId: string): void =>
        { this.onBeginRecord(target, listId, 'plan') },
      onFocusTarget: (designation: string): void => { this.onFocusTarget(designation) },
      onLoadHistory: (targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void): void =>
        this.onLoadTargetHistory(targetKey, onDone),
      onOpenSearch: (): void => { this.onOpenSearch() },
      onSetTab: (tab: string): void => { this.activeTab = tab }
    })
  }

  @Builder
  private recordsTab() {
    ObservingRecordsTab({
      logStore: this.observationLogStore,
      onLoadEntries: (listId: string): void => { this.onLoadEntries(listId) },
      onCreateList: (name: string, description: string): boolean => this.onCreateList(name, description),
      onRenameList: (id: string, name: string, description: string): boolean =>
        this.onRenameList(id, name, description),
      onDeleteList: (id: string): void => { this.onDeleteList(id) },
      onBeginRecord: (target: ObservationPlanTargetInput, listId: string): void =>
        { this.onBeginRecord(target, listId, 'records') },
      onOpenEntryEdit: (entry: ObservationLogEntry, listId: string): void => {
        this.openEntryEdit(entry, listId)
      },
      onFocusTarget: (designation: string): void => { this.onFocusTarget(designation) },
      currentTargetOf: (): ObservationPlanTargetInput | null => this.currentTargetOf(),
      onDeleteEntry: (listId: string, entryId: string): void => { this.onDeleteEntry(listId, entryId) },
      onImportFile: (): void => { this.onImportFile() },
      onImportImage: (): void => { this.onImportImage() },
      onExportCurrent: (listId: string): void => { this.onExportCurrent(listId) },
      onExportAll: (): void => { this.onExportAll() },
      onShare: (listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string): void =>
        { this.onShare(listId, embedFull, saveOnly, heroKey) },
      onReplayEntry: (entry: ObservationLogEntry, listId: string): void =>
        { this.onReplayEntry(entry, listId) }
    })
  }

  @Builder
  private recordForm() {
    ObservingRecordForm({
      mode: 'record',
      anchorSet: this.recordAnchorSet,
      sheetMode: true,
      title: I18n.t('obs_record_title'),
      subtitle: this.recordDraft !== undefined ? this.entryName(this.recordDraft) : '',
      targetName: this.recordDraft !== undefined ? this.entryName(this.recordDraft) : '',
      targetDesignation: this.recordDraft !== undefined ? this.recordDraft.designation : '',
      targetType: this.recordDraft !== undefined
        ? (this.recordDraft.objtype.length > 0 ? this.recordDraft.objtype : this.recordDraft.type) : '',
      targetConstellation: this.recordDraft !== undefined ? this.recordDraft.constellation : '',
      targetTime: this.recordDraft !== undefined ? this.entryTime(this.recordDraft) : '',
      targetLocation: this.recordDraft !== undefined ? this.entryLocation(this.recordDraft) : '',
      targetCoords: this.recordDraft !== undefined ? this.entryCoords(this.recordDraft) : '',
      targetFov: this.recordDraft !== undefined ? this.entryFov(this.recordDraft) : '',
      targetLandscape: this.recordDraft !== undefined ? this.recordDraft.landscapeID : '',
      targetMode: this.recordDraft !== undefined ? this.entryMode(this.recordDraft) : '',
      targetIsSatellite: this.recordDraft !== undefined
        ? this.isSatelliteTarget(this.recordDraft.type, this.recordDraft.objtype) : false,
      initialListId: this.recordListId,
      initialMagnitude: this.recordDraft !== undefined ? this.recordDraft.magnitude : '',
      initialNotes: this.recordDraft !== undefined ? this.recordDraft.notes : '',
      error: this.recordError,
      lists: this.observationLogStore.lists,
      onCancel: (): void => { this.cancelRecord() },
      onSubmit: (listId: string, magnitude: string, notes: string): void => {
        this.submitRecord(listId, magnitude, notes)
      },
      onRequestTle: (target: string, onDone: (line1: string, line2: string) => void): void => {
        this.onRequestTle(target, onDone)
      }
    })
  }

  @Builder
  private editForm() {
    ObservingRecordForm({
      mode: 'edit',
      sheetMode: true,
      title: I18n.t('obs_records_edit_title'),
      subtitle: this.editEntry !== undefined ? this.entryName(this.editEntry) : '',
      targetName: this.editEntry !== undefined ? this.entryName(this.editEntry) : '',
      targetDesignation: this.editEntry !== undefined ? this.editEntry.designation : '',
      targetType: this.editEntry !== undefined
        ? (this.editEntry.objtype.length > 0 ? this.editEntry.objtype : this.editEntry.type) : '',
      targetConstellation: this.editEntry !== undefined ? this.editEntry.constellation : '',
      targetTime: this.editEntry !== undefined ? this.entryTime(this.editEntry) : '',
      targetLocation: this.editEntry !== undefined ? this.entryLocation(this.editEntry) : '',
      targetCoords: this.editEntry !== undefined ? this.entryCoords(this.editEntry) : '',
      targetFov: this.editEntry !== undefined ? this.entryFov(this.editEntry) : '',
      targetLandscape: this.editEntry !== undefined ? this.editEntry.landscapeID : '',
      targetMode: this.editEntry !== undefined ? this.entryMode(this.editEntry) : '',
      fixedListName: ((): string => {
        const list = this.observationLogStore.listById(this.editListId)
        return list !== null ? list.name : ''
      })(),
      initialMagnitude: this.editEntry !== undefined ? this.editEntry.magnitude : '',
      initialNotes: this.editEntry !== undefined ? this.editEntry.notes : '',
      error: this.editError,
      onCancel: (): void => { this.cancelEdit() },
      onSubmit: (listId: string, magnitude: string, notes: string): void => {
        this.submitEdit(listId, magnitude, notes)
      }
    })
  }

  @Builder
  private recordSheet() {
    if (this.editEntry !== undefined) {
      this.editForm()
    } else {
      this.recordForm()
    }
  }

  @Builder
  private tonightTab() {
    Column({ space: 8 }) {
      Text(I18n.t('i0130')).fontSize(panelFontSize(13, this.readableUi)).fontColor(this.c.sub).width('100%').padding({ left: 4 }).margin({ top: 2 })
      Row({ space: 6 }) {
        ForEach(['planets', 'stars', 'messier'], (category: string) => {
          Text(category === 'planets' ? I18n.t('s0743') : (category === 'stars' ? I18n.t('s0744') : '梅西耶'))
            .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.wutStore.wutCategory === category ? this.c.onAccent : this.c.sub)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(this.wutStore.wutCategory === category ? this.c.accent : this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL)
            .onClick(() => { this.onSelectCategory(category) })
        }, (category: string) => category)
        Text('').layoutWeight(1)
        Button(I18n.t('observing_refresh')).fontSize(10).fontColor(this.c.sub).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 9, right: 9 })
          .onClick(() => { this.onRefreshTargets() })
      }.width('100%').padding({ left: 4, right: 4 })
      if (this.wutStore.wutLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text(this.wutStore.wutProgress.length > 0 ? this.wutStore.wutProgress : I18n.t('observing_loading')).fontSize(11).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8, top: 7, bottom: 7 })
      } else if (this.wutStore.wutTargets.length > 0) {
        ForEach(this.wutStore.wutTargets.slice(0, 5), (target: WutTarget) => {
          Row({ space: 9 }) {
            Column({ space: 2 }) {
              Row({ space: 6 }) {
                Text(this.targetTitleOf(target)).fontSize(panelFontSize(14, this.readableUi)).fontColor(this.c.text).fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.typeOf(target.type ?? '')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.width('100%')
              if (this.targetSubtitleOf(target).length > 0) {
                Text(this.targetSubtitleOf(target)).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              Text('高度 ' + (target.altitude ?? 0).toFixed(0) + '°  方位 ' + (target.azimuth ?? 0).toFixed(0) + '°  ' + (target.magnitude ?? 0).toFixed(1) + ' 等')
                .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).width('100%').maxLines(1)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Button(I18n.t('btn_center')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.accent).backgroundColor(this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 10, right: 10 })
              .onClick(() => { this.onJumpTarget(target) })
            if (this.wutInPlan(target)) {
              Text(I18n.t('s0739')).fontSize(10).fontColor(this.c.accent).padding({ left: 5, right: 5, top: 7, bottom: 7 })
            } else {
              Button(I18n.t('s0738')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.text).backgroundColor(this.c.bg)
                .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 10, right: 10 })
                .onClick(() => { this.onAddTarget(target) })
            }
          }.width('100%').padding({ left: 10, right: 8, top: 8, bottom: 8 })
            .backgroundColor(this.c.bg).border({ width: 1, color: this.c.border }).borderRadius(UI_RADIUS_CONTROL)
        }, (target: WutTarget, index: number) => target.englishName ?? index.toString())
      } else if (this.wutStore.wutHint.length > 0) {
        Text(this.wutStore.wutHint).fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.sub).width('100%').padding({ left: 8, top: 8, bottom: 8 })
      }
    }.width('100%').padding({ left: 4, right: 4 })
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text(I18n.t('obs_tab_plan'))
          .fontSize(panelFontSize(12, this.readableUi))
          .fontWeight(this.activeTab === 'plan' ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.activeTab === 'plan' ? this.c.onAccent : this.c.sub)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.activeTab === 'plan' ? this.c.accent : Color.Transparent)
          .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .borderRadius(UI_RADIUS_CONTROL - 2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .id('obs-tab-plan')
          .onClick(() => { this.activeTab = 'plan' })
        Text(I18n.t('obs_tab_records'))
          .fontSize(panelFontSize(12, this.readableUi))
          .fontWeight(this.activeTab === 'records' ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.activeTab === 'records' ? this.c.onAccent : this.c.sub)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.activeTab === 'records' ? this.c.accent : Color.Transparent)
          .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .borderRadius(UI_RADIUS_CONTROL - 2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .id('obs-tab-records')
          .onClick(() => { this.activeTab = 'records' })
        Text(I18n.t('obs_tab_tonight'))
          .fontSize(panelFontSize(12, this.readableUi))
          .fontWeight(this.activeTab === 'tonight' ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.activeTab === 'tonight' ? this.c.onAccent : this.c.sub)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.activeTab === 'tonight' ? this.c.accent : Color.Transparent)
          .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .borderRadius(UI_RADIUS_CONTROL - 2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .id('obs-tab-tonight')
          .onClick(() => { this.activeTab = 'tonight' })
      }.width('100%').padding(3).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
      if (this.activeTab === 'plan') {
        this.planTab()
      } else if (this.activeTab === 'records') {
        this.recordsTab()
      } else {
        this.tonightTab()
      }
    }.width('100%').padding({ left: 4, right: 4 })
    .bindSheet(this.recordDraft !== undefined || this.editEntry !== undefined, this.recordSheet, {
      height: this.readableUi ? '86%' : SheetSize.LARGE,
      width: this.readableUi ? 560 : '100%',
      dragBar: false,
      showClose: false,
      preferType: this.readableUi ? SheetType.CENTER : SheetType.BOTTOM,
      backgroundColor: modalCardSurface(this.c.isNight),
      maskColor: MODAL_SCRIM_COLOR,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onDisappear: (): void => { this.closeRecordSheet() }
    })
  }
}
