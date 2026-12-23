import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { ObservationPlanStore } from '../../state/ObservationPlanStore'
import { ObservationLogStore } from '../../state/ObservationLogStore'
import {
  ObservationHistoryEntry,
  ObservationLogList,
  ObservationPlan,
  ObservationPlanTarget,
  ObservationPlanTargetInput
} from '../../common/types/StellariumTypes'
import {
  observationPlanDisplayName,
  observationPlanEntryLocationName,
  observationPlanJdText,
  observationPlanLocationName
} from '../../common/derive/observingPlan'
import { UI_RADIUS_CONTROL, UI_RADIUS_TAG } from '../../common/ui/UiTokens'
import {
  MODAL_BUTTON_HEIGHT, MODAL_CARD_PADDING, MODAL_HEIGHT_FORM, MODAL_MAX_WIDTH,
  MODAL_WIDTH_COMPACT, MODAL_WIDTH_FORM, ModalCardModifier, ModalDialogHeader, ModalScrim,
  modalButtonBackground, modalButtonTextColor
} from '../../common/ui/ModalDialog'

// 观测计划页签：计划切换/管理、目标筛选、目标卡片、记录观测与跨列表历史。
// 计划状态与摘要来自 ObservationPlanStore（C++ 从全部观测记录推导），
// 观测列表来自 ObservationLogStore；跨域动作经宿主回调注入。
@Component
export struct ObservingPlanTab {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @ObjectLink planStore: ObservationPlanStore
  @ObjectLink logStore: ObservationLogStore
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private statusFilter: string = 'all'
  @State private planMenuOpen: boolean = false
  @State private planDialogOpen: boolean = false
  @State private planDialogMode: string = 'create'
  @State private planNameDraft: string = ''
  @State private planDescriptionDraft: string = ''
  @State private planError: string = ''
  @State private targetMenuKey: string = ''
  @State private editTargetKey: string = ''
  @State private editPriority: string = ''
  @State private editDate: string = ''
  @State private editNotes: string = ''
  @State private editError: string = ''
  @State private historyOpen: boolean = false
  @State private historyTargetKey: string = ''
  @State private historyTargetName: string = ''
  @State private historyEntries: ObservationHistoryEntry[] = []

  onCreatePlan: (name: string, description: string) => boolean = () => false
  onRenamePlan: (id: string, name: string, description: string) => boolean = () => false
  onDeletePlan: (id: string) => void = () => {}
  onSetActivePlan: (id: string) => void = () => {}
  onRemoveTarget: (targetKey: string) => void = () => {}
  onUpdateTarget: (targetKey: string, priority: string, plannedDate: string, notes: string) => boolean =
    () => false
  onBeginRecord: (target: ObservationPlanTargetInput, listId: string) => void =
    (target: ObservationPlanTargetInput, listId: string) => {}
  onFocusTarget: (designation: string) => void = (designation: string) => {}
  onLoadHistory: (targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void) => void =
    (targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void) => { onDone([]) }
  onOpenSearch: () => void = () => {}
  onSetTab: (tab: string) => void = () => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  private activePlan(): ObservationPlan | null {
    return this.planStore.activePlan()
  }

  private filteredTargets(): ObservationPlanTarget[] {
    const targets = this.planStore.activeTargets()
    if (this.statusFilter === 'observed') {
      return targets.filter((target: ObservationPlanTarget): boolean =>
        target.summary !== undefined && target.summary.observed)
    }
    if (this.statusFilter === 'unobserved') {
      return targets.filter((target: ObservationPlanTarget): boolean =>
        target.summary === undefined || !target.summary.observed)
    }
    return targets
  }

  private targetOf(targetKey: string): ObservationPlanTarget | null {
    return this.planStore.target(targetKey)
  }

  private targetName(target: ObservationPlanTarget): string {
    return observationPlanDisplayName(target.nameI18n, target.name, target.designation)
  }

  private targetMeta(target: ObservationPlanTarget): string {
    const parts: string[] = []
    const type = target.objtype.length > 0 ? target.objtype : target.type
    if (type.length > 0) parts.push(type)
    if (target.magnitude > -999) parts.push(target.magnitude.toFixed(1) + ' ' + I18n.t('obs_plan_magnitude_unit'))
    if (target.constellation.length > 0) parts.push(target.constellation)
    return parts.join(' · ')
  }

  private priorityLabel(priority: string): string {
    if (priority === 'high') return I18n.t('obs_plan_priority_high')
    if (priority === 'medium') return I18n.t('obs_plan_priority_medium')
    if (priority === 'low') return I18n.t('obs_plan_priority_low')
    return ''
  }

  private observedBadge(target: ObservationPlanTarget): string {
    if (target.summary === undefined || !target.summary.observed) return I18n.t('obs_plan_filter_unobserved')
    return I18n.format('obs_plan_observed_badge', [target.summary.observationCount.toString()])
  }

  private latestText(target: ObservationPlanTarget): string {
    if (target.summary === undefined || !target.summary.observed) return ''
    const time = observationPlanJdText(target.summary.latestJd)
    const location = observationPlanLocationName(target.summary.latestLocationLine)
    if (time.length === 0) return location
    return location.length > 0 ? time + ' · ' + location : time
  }

  private planSummaryText(): string {
    const plan = this.activePlan()
    if (plan === null) return ''
    let observed = 0
    for (const target of plan.targets) {
      if (target.summary !== undefined && target.summary.observed) observed += 1
    }
    return I18n.format('obs_plan_summary', [plan.targets.length.toString(), observed.toString()])
  }

  private openPlanDialog(mode: string): void {
    const plan = this.activePlan()
    this.planDialogMode = mode
    this.planNameDraft = mode === 'rename' && plan !== null ? plan.name : ''
    this.planDescriptionDraft = mode === 'rename' && plan !== null ? plan.description : ''
    this.planError = ''
    this.planMenuOpen = false
    this.planDialogOpen = true
  }

  private submitPlanDialog(): void {
    const name = this.planNameDraft.trim()
    if (name.length === 0) {
      this.planError = I18n.t('obs_plan_name_required')
      return
    }
    const plan = this.activePlan()
    const ok = this.planDialogMode === 'rename' && plan !== null
      ? this.onRenamePlan(plan.id, name, this.planDescriptionDraft.trim())
      : this.onCreatePlan(name, this.planDescriptionDraft.trim())
    if (!ok) {
      this.planError = I18n.t('obs_plan_name_required')
      return
    }
    this.planDialogOpen = false
  }

  private confirmDeletePlan(): void {
    const plan = this.activePlan()
    if (plan === null) return
    this.planMenuOpen = false
    AlertDialog.show({
      title: I18n.t('obs_plan_menu_delete'),
      message: I18n.format('obs_plan_delete_confirm', [plan.name]),
      primaryButton: { value: I18n.t('cancel'), action: () => {} },
      secondaryButton: {
        value: I18n.t('obs_plan_menu_delete'),
        fontColor: this.c.errorText,
        action: () => { this.onDeletePlan(plan.id) }
      }
    })
  }

  private openTargetEdit(target: ObservationPlanTarget): void {
    this.targetMenuKey = ''
    this.editTargetKey = target.targetKey
    this.editPriority = target.priority
    this.editDate = target.plannedDate
    this.editNotes = target.notes
    this.editError = ''
  }

  private submitTargetEdit(): void {
    if (this.editTargetKey.length === 0) return
    if (!this.onUpdateTarget(this.editTargetKey, this.editPriority, this.editDate.trim(), this.editNotes.trim())) {
      this.editError = I18n.t('obs_plan_save')
      return
    }
    this.editTargetKey = ''
  }

  private targetInputOf(target: ObservationPlanTarget): ObservationPlanTargetInput {
    return {
      targetKey: target.targetKey,
      designation: target.designation,
      name: target.name,
      nameI18n: target.nameI18n,
      type: target.type,
      objtype: target.objtype,
      catalogId: target.catalogId,
      magnitude: target.magnitude,
      constellation: target.constellation,
      raHours: target.raHours,
      decDegrees: target.decDegrees,
      hasManualCoords: target.hasManualCoords
    }
  }

  private preferredRecordListId(): string {
    if (this.logStore.defaultListId.length > 0) return this.logStore.defaultListId
    return this.logStore.lists.length > 0 ? this.logStore.lists[0].id : ''
  }

  // 计划页「记录」：先请宿主在星图选中目标并创建草稿，表单由观测面板统一承载。
  private openRecord(target: ObservationPlanTarget): void {
    this.targetMenuKey = ''
    this.onBeginRecord(this.targetInputOf(target), this.preferredRecordListId())
  }

  private openHistory(target: ObservationPlanTarget): void {
    this.targetMenuKey = ''
    this.historyTargetKey = target.targetKey
    this.historyTargetName = this.targetName(target)
    this.historyEntries = []
    this.historyOpen = true
    this.onLoadHistory(target.targetKey, (entries: ObservationHistoryEntry[]) => {
      this.historyEntries = entries
    })
  }

  private closeEditors(): void {
    this.planDialogOpen = false
    this.editTargetKey = ''
    this.historyOpen = false
    this.targetMenuKey = ''
  }

  @Builder
  private planChips() {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(this.planStore.plans, (plan: ObservationPlan) => {
          Text(plan.name)
            .fontSize(panelFontSize(12, this.readableUi))
            .fontColor(plan.id === this.planStore.activePlanId ? this.c.onAccent : this.c.sub)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(plan.id === this.planStore.activePlanId ? this.c.accent : this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .id('obs-plan-chip-' + plan.id)
            .onClick(() => { this.onSetActivePlan(plan.id) })
        }, (plan: ObservationPlan) => plan.id)
      }.padding({ left: 4, right: 4 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .layoutWeight(1)
  }

  @Builder
  private planHeader() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        this.planChips()
      }.width('100%')
      Row({ space: 6 }) {
        Text(this.planSummaryText())
          .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button(I18n.t('obs_plan_new_short'))
          .fontSize(11).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 10, right: 10 })
          .id('obs-plan-new')
          .onClick(() => { this.openPlanDialog('create') })
        Button(I18n.t('obs_plan_manage'))
          .fontSize(11).fontColor(this.c.sub).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 10, right: 10 })
          .id('obs-plan-menu')
          .onClick(() => { this.planMenuOpen = !this.planMenuOpen })
      }.width('100%').padding({ left: 4, right: 4 })
      if (this.planMenuOpen) {
        Row({ space: 6 }) {
          Text(I18n.t('obs_plan_menu_rename'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .id('obs-plan-menu-rename')
            .onClick(() => { this.openPlanDialog('rename') })
          if (this.planStore.plans.length > 1) {
            Text(I18n.t('obs_plan_menu_delete'))
              .fontSize(11).fontColor(this.c.errorText).backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
              .id('obs-plan-menu-delete')
              .onClick(() => { this.confirmDeletePlan() })
          }
          Text('').layoutWeight(1)
        }.width('100%').padding({ left: 4, right: 4 })
      }
      if (this.activePlan() !== null && this.activePlan()!.description.length > 0) {
        Text(this.activePlan()!.description)
          .fontSize(10).fontColor(this.c.sub).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%').padding({ left: 6, right: 6 })
      }
      Row({ space: 6 }) {
        this.filterChip('all', I18n.t('obs_plan_filter_all'))
        this.filterChip('unobserved', I18n.t('obs_plan_filter_unobserved'))
        this.filterChip('observed', I18n.t('obs_plan_filter_observed'))
        Text('').layoutWeight(1)
      }.width('100%').padding({ left: 4, right: 4 })
    }.width('100%')
  }

  @Builder
  private filterChip(value: string, label: string) {
    Text(label)
      .fontSize(panelFontSize(11, this.readableUi))
      .fontColor(this.statusFilter === value ? this.c.onAccent : this.c.sub)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(this.statusFilter === value ? this.c.accent : this.c.bg)
      .borderRadius(UI_RADIUS_CONTROL)
      .id('obs-plan-filter-' + value)
      .onClick(() => { this.statusFilter = value })
  }

  @Builder
  private targetCard(target: ObservationPlanTarget, index: number) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Column({ space: 2 }) {
          Text(this.targetName(target))
            .fontSize(panelFontSize(14, this.readableUi)).fontColor(this.c.text)
            .fontWeight(FontWeight.Medium)
            .lineHeight(panelFontSize(14, this.readableUi) * 1.35)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(this.targetMeta(target))
              .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub)
              .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.observedBadge(target))
              .fontSize(10).maxLines(1)
              .fontColor(target.summary !== undefined && target.summary.observed ? this.c.accent : this.c.sub)
              .backgroundColor(target.summary !== undefined && target.summary.observed
                ? this.c.accentSoft : this.c.softStrong)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(UI_RADIUS_TAG)
          }.width('100%').alignItems(VerticalAlign.Center)
          if (this.latestText(target).length > 0) {
            Text(this.latestText(target))
              .fontSize(10).fontColor(this.c.sub).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (target.plannedDate.length > 0 || this.priorityLabel(target.priority).length > 0) {
            Text((this.priorityLabel(target.priority) + (target.plannedDate.length > 0
              ? (this.priorityLabel(target.priority).length > 0 ? ' · ' : '') + target.plannedDate : '')))
              .fontSize(10).fontColor(this.c.sub)
          }
          if (target.notes.length > 0) {
            Text(target.notes).fontSize(10).fontColor(this.c.sub).maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .onClick(() => { this.onFocusTarget(target.designation) })
        Stack() {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(18)
            .fontColor([this.c.sub])
        }
        .width(28).height(28)
        .id('obs-plan-row-menu-' + index.toString())
        .onClick(() => { this.targetMenuKey = this.targetMenuKey === target.targetKey ? '' : target.targetKey })
      }.width('100%')
      Row({ space: 8 }) {
        Button(target.summary !== undefined && target.summary.observed
          ? I18n.t('obs_plan_record_again') : I18n.t('obs_plan_record'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(32).layoutWeight(1)
          .id('obs-plan-record-' + index.toString())
          .onClick(() => { this.openRecord(target) })
      }.width('100%')
      if (this.targetMenuKey === target.targetKey) {
        Row({ space: 6 }) {
          Text(I18n.t('obs_plan_history'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .id('obs-plan-rowmenu-history-' + index.toString())
            .onClick(() => { this.openHistory(target) })
          Text(I18n.t('obs_plan_edit'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .id('obs-plan-rowmenu-edit-' + index.toString())
            .onClick(() => { this.openTargetEdit(target) })
          Text(I18n.t('obs_plan_remove_target'))
            .fontSize(11).fontColor(this.c.errorText).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .id('obs-plan-rowmenu-remove-' + index.toString())
            .onClick(() => { this.targetMenuKey = ''; this.onRemoveTarget(target.targetKey) })
          Text('').layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').padding(10)
    .backgroundColor(this.c.bg)
    .border({ width: 1, color: this.c.border })
    .borderRadius(UI_RADIUS_CONTROL)
    .id('obs-plan-target-' + index.toString())
  }

  @Builder
  private emptyState() {
    Column({ space: 10 }) {
      Text(I18n.t('obs_plan_empty'))
        .fontSize(panelFontSize(13, this.readableUi)).fontColor(this.c.sub)
        .textAlign(TextAlign.Center).width('100%')
      Row({ space: 8 }) {
        Button(I18n.t('dock_search'))
          .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
          .id('obs-plan-empty-search')
          .onClick(() => { this.onOpenSearch() })
        Button(I18n.t('obs_tab_tonight'))
          .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
          .id('obs-plan-empty-tonight')
          .onClick(() => { this.onSetTab('tonight') })
      }
    }.width('100%').padding({ top: 24, bottom: 24 })
  }

  @Builder
  private planDialog() {
    Column({ space: 10 }) {
      ModalDialogHeader({
        title: this.planDialogMode === 'rename' ? I18n.t('obs_plan_rename_title') : I18n.t('obs_plan_create_title'),
        onClose: () => { this.planDialogOpen = false }
      })
      TextInput({ text: this.planNameDraft, placeholder: I18n.t('obs_plan_name') })
        .width('100%').height(40)
        .fontSize(13).fontColor(this.c.text)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .maxLength(48)
        .onChange((value: string) => { this.planNameDraft = value })
        .id('obs-plan-name-input')
      TextArea({ text: this.planDescriptionDraft, placeholder: I18n.t('obs_plan_description') })
        .width('100%').height(76)
        .fontSize(13).fontColor(this.c.text)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .maxLength(200)
        .onChange((value: string) => { this.planDescriptionDraft = value })
        .id('obs-plan-description-input')
      if (this.planError.length > 0) {
        Text(this.planError).fontSize(11).fontColor(this.c.errorText).width('100%')
      }
      Row({ space: 10 }) {
        Button(I18n.t('cancel'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
          .backgroundColor(modalButtonBackground(this.c, 'secondary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-plan-dialog-cancel')
          .onClick(() => { this.planDialogOpen = false })
        Button(I18n.t('obs_plan_save'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
          .backgroundColor(modalButtonBackground(this.c, 'primary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-plan-dialog-save')
          .onClick(() => { this.submitPlanDialog() })
      }.width('100%')
    }
    .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_COMPACT, MODAL_CARD_PADDING,
      MODAL_MAX_WIDTH, '', this.c.border))
    .onClick(() => {})
  }

  @Builder
  private targetEditDialog() {
    Column({ space: 10 }) {
      ModalDialogHeader({
        title: I18n.t('obs_plan_edit_title'),
        subtitle: this.editTargetKey.length > 0 && this.targetOf(this.editTargetKey) !== null
          ? this.targetName(this.targetOf(this.editTargetKey)!) : '',
        onClose: () => { this.editTargetKey = '' }
      })
      Text(I18n.t('obs_plan_priority')).fontSize(12).fontColor(this.c.sub).width('100%')
      Row({ space: 6 }) {
        this.priorityChip('high', I18n.t('obs_plan_priority_high'))
        this.priorityChip('medium', I18n.t('obs_plan_priority_medium'))
        this.priorityChip('low', I18n.t('obs_plan_priority_low'))
        this.priorityChip('', I18n.t('obs_plan_priority_none'))
        Text('').layoutWeight(1)
      }.width('100%')
      TextInput({ text: this.editDate, placeholder: I18n.t('obs_plan_date') })
        .width('100%').height(40)
        .fontSize(13).fontColor(this.c.text)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .maxLength(10)
        .onChange((value: string) => { this.editDate = value })
        .id('obs-plan-date-input')
      TextArea({ text: this.editNotes, placeholder: I18n.t('obs_plan_notes') })
        .width('100%').height(88)
        .constraintSize({ minHeight: 88 })
        .layoutWeight(1)
        .fontSize(13).fontColor(this.c.text)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .maxLength(300)
        .onChange((value: string) => { this.editNotes = value })
        .id('obs-plan-notes-input')
      if (this.editError.length > 0) {
        Text(this.editError).fontSize(11).fontColor(this.c.errorText).width('100%')
      }
      Row({ space: 10 }) {
        Button(I18n.t('cancel'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
          .backgroundColor(modalButtonBackground(this.c, 'secondary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-plan-edit-cancel')
          .onClick(() => { this.editTargetKey = '' })
        Button(I18n.t('obs_plan_save'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
          .backgroundColor(modalButtonBackground(this.c, 'primary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-plan-edit-save')
          .onClick(() => { this.submitTargetEdit() })
      }.width('100%')
    }
    .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING,
      MODAL_MAX_WIDTH, MODAL_HEIGHT_FORM, this.c.border))
    .onClick(() => {})
  }

  @Builder
  private priorityChip(value: string, label: string) {
    Text(label)
      .fontSize(11)
      .fontColor(this.editPriority === value ? this.c.onAccent : this.c.sub)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(this.editPriority === value ? this.c.accent : this.c.bg)
      .borderRadius(UI_RADIUS_CONTROL)
      .onClick(() => { this.editPriority = value })
  }

  @Builder
  private historyDialog() {
    Column({ space: 8 }) {
      ModalDialogHeader({
        title: I18n.format('obs_plan_history_title', [this.historyTargetName]),
        onClose: () => { this.historyOpen = false }
      })
      if (this.historyEntries.length === 0) {
        Text(I18n.t('obs_plan_history_empty')).fontSize(12).fontColor(this.c.sub).width('100%')
      } else {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.historyEntries, (entry: ObservationHistoryEntry, index: number) => {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text(observationPlanJdText(entry.jd))
                    .fontSize(12).fontColor(this.c.text).layoutWeight(1)
                  if (entry.magnitude.length > 0) {
                    Text(entry.magnitude + ' ' + I18n.t('obs_plan_magnitude_unit'))
                      .fontSize(10).fontColor(this.c.sub)
                  }
                }.width('100%')
                Text(observationPlanEntryLocationName(entry) +
                  (entry.listName.length > 0 ? ' · ' + entry.listName : ''))
                  .fontSize(10).fontColor(this.c.sub).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (entry.notes.length > 0) {
                  Text(entry.notes).fontSize(10).fontColor(this.c.sub).maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }.width('100%').padding(8)
              .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
              .id('obs-plan-history-row-' + index.toString())
            }, (entry: ObservationHistoryEntry, index: number) => entry.entryId + '/' + index.toString())
          }.width('100%')
        }
        .width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      }
      Button(I18n.t('cancel'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
        .backgroundColor(modalButtonBackground(this.c, 'secondary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).width('100%')
        .id('obs-plan-history-close')
        .onClick(() => { this.historyOpen = false })
    }
    .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING,
      MODAL_MAX_WIDTH, MODAL_HEIGHT_FORM, this.c.border))
    .onClick(() => {})
  }

  @Builder
  private editorCover() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({ onDismiss: () => { this.closeEditors() } })
      if (this.planDialogOpen) {
        this.planDialog()
      } else if (this.editTargetKey.length > 0) {
        this.targetEditDialog()
      } else if (this.historyOpen) {
        this.historyDialog()
      }
    }.width('100%').height('100%')
  }

  build() {
    Column({ space: 8 }) {
      this.planHeader()
      if (this.planStore.error.length > 0) {
        Text(this.planStore.error).fontSize(11).fontColor(this.c.errorText).width('100%').padding({ left: 6, right: 6 })
      } else if (this.filteredTargets().length === 0) {
        this.emptyState()
      } else {
        ForEach(this.filteredTargets(), (target: ObservationPlanTarget, index: number) => {
          this.targetCard(target, index)
        }, (target: ObservationPlanTarget, index: number) => target.targetKey + '/' + index.toString())
      }
    }.width('100%').padding({ left: 4, right: 4 })
    .bindContentCover(this.planDialogOpen || this.editTargetKey.length > 0 ||
      this.historyOpen, this.editorCover, {
      onDisappear: () => { this.closeEditors() }
    })
  }
}
