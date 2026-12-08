import { Theme } from '@kit.ArkUI'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { I18n } from '../../pages/I18n'
import { WutTarget, ObservingTargetRecord, ObservingCustomTargetInput } from '../../pages/StellariumTypes'
import { WutStore } from '../../state/WutStore'
import { ObservingListStore } from '../../state/ObservingListStore'
import { UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import {
  MODAL_BUTTON_HEIGHT, MODAL_CARD_PADDING, MODAL_HEIGHT_FORM, MODAL_MAX_WIDTH, MODAL_WIDTH_FORM,
  ModalCardModifier, ModalDialogHeader, ModalScrim, modalButtonBackground, modalButtonTextColor
} from '../../common/ui/ModalDialog'
import {
  formatObservedRecordTime, formatObservedTime, isRecordObserved, isSimulatedObserved, observedRecordsSorted,
  observingAnchorSuffix, resolveObservingDisplayName, unobservedRecords
} from '../../common/derive/observing'
import {
  decDegreesToDms, decDegreesToDmsShort, isValidDecDegrees, isValidHourAngleHours, isValidRaHours,
  parseDegreesValue, parseHoursValue, raHoursToHms, raHoursToHmsShort
} from '../../common/derive/coords'

// 观测列表面板，对应 `activePanel === 'observing'`。
//
// 两个页签：默认「观测列表」（用户记录，含已观测分组），「今晚推荐」（原 WUT 区原样迁移）。
// 记录模型与页签状态来自 observingListStore；WUT 目标来自 wutStore，均 @ObjectLink。
// 标记/撤销、清空时间、复制列表、自定义目标提交由宿主回调落地；面板只做纯解析/校验，
// 不直接调用桥（当年/时角换算在宿主控制器）。

@Component
export struct ObservingPanel {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @ObjectLink wutStore: WutStore
  @ObjectLink observingListStore: ObservingListStore
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private listMenuOpen: boolean = false
  @State private shareSourceOpen: boolean = false
  @State private importSourceOpen: boolean = false
  @State private importModeOpen: boolean = false
  @State private importStrategyOpen: boolean = false
  @State private importSourceKind: string = 'file'
  @State private importContent: string = 'targets'
  @State private rowMenuKey: string = ''
  @State private formOpen: boolean = false
  @State private formName: string = ''
  @State private formRa: string = ''
  @State private formDec: string = ''
  @State private formNotes: string = ''
  @State private formMode: string = 'j2000'
  @State private formCenter: boolean = true
  @State private formNameReadonly: boolean = false
  @State private formOverrideKey: string = ''
  @State private formError: string = ''
  @State private formBusy: boolean = false
  @State private noteEditorOpen: boolean = false
  @State private noteEditorKey: string = ''
  @State private noteEditorName: string = ''
  @State private noteEditorText: string = ''
  onOpenSearch: () => void = () => {}
  onClearAll: () => void = () => {}
  onSelectCategory: (category: string) => void = () => {}
  onRefreshTargets: () => void = () => {}
  onJumpTarget: (target: WutTarget) => void = () => {}
  onAddTarget: (target: WutTarget) => void = () => {}
  onRemoveTarget: (key: string) => void = () => {}
  onCenterRecord: (record: ObservingTargetRecord) => void = () => {}
  onJumpObserved: (record: ObservingTargetRecord) => void = () => {}
  onToggleObserved: (key: string, observed: boolean, timestamp: number) => void = () => {}
  onSetNotes: (key: string, notes: string) => void = (key: string, notes: string) => {}
  onClearObservedTimes: () => void = () => {}
  onCopyList: () => void = () => {}
  onExportJson: () => void = () => {}
  onImportJson: (strategy: string, content: string) => void = () => {}
  onScanImport: (strategy: string, content: string) => void = () => {}
  onSetTab: (tab: string) => void = () => {}
  onSetHero: (key: string) => void = () => {}
  onShareCard: () => void = () => {}
  onShareLink: () => void = () => {}
  onSaveShareImage: () => void = () => {}
  onPickHeroImage: (key: string) => void = (key: string) => {}
  onRemoveHeroImage: (key: string) => void = (key: string) => {}
  onSubmitCustomTarget: (input: ObservingCustomTargetInput, onResult: (ok: boolean, errorCode: string) => void) => void =
    (input: ObservingCustomTargetInput, onResult: (ok: boolean, errorCode: string) => void) => { onResult(false, 'convert') }
  targetTitleOf: (target: WutTarget) => string = () => ''
  targetSubtitleOf: (target: WutTarget) => string = () => ''
  typeOf: (type: string) => string = (type: string) => type
  displayNameOf: (name: string) => string = (name: string) => name

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  private recordName(record: ObservingTargetRecord): string {
    return resolveObservingDisplayName(record, this.displayNameOf)
  }

  private recordSecondary(record: ObservingTargetRecord): string {
    const parts: string[] = []
    const type = record.objectTypeI18n.length > 0 ? record.objectTypeI18n : this.typeOf(record.objectType)
    if (type.length > 0) parts.push(type)
    if (record.magnitude !== -999) parts.push(record.magnitude.toFixed(1) + ' 等')
    if (record.constellation.length > 0) parts.push(record.constellation)
    return parts.join(' · ')
  }

  private recordCoordText(record: ObservingTargetRecord): string {
    if (!record.hasManualCoords) return ''
    return 'J2000 ' + raHoursToHmsShort(record.raHours) + ' / ' + decDegreesToDmsShort(record.decDegrees)
  }

  private observedTimeText(record: ObservingTargetRecord): string {
    if (!isRecordObserved(record)) return ''
    const simulated = isSimulatedObserved(record)
    const location = record.hasObservedLocation && record.observedLocationName.length > 0
      ? ' · ' + record.observedLocationName : ''
    return I18n.t('obs_observed_at') + ' ' + formatObservedRecordTime(record) +
      (simulated ? ' · ' + I18n.t('obs_time_simulated_short') : '') + location
  }

  private requestToggleObserved(record: ObservingTargetRecord): void {
    if (!isRecordObserved(record)) {
      this.onToggleObserved(record.key, true, -1)
      return
    }
    const timeText = formatObservedRecordTime(record) +
      (isSimulatedObserved(record) ? ' · ' + I18n.t('obs_time_simulated_short') : '')
    AlertDialog.show({
      title: I18n.t('obs_unmark'),
      message: I18n.format('obs_confirm_unmark', [timeText]),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: I18n.t('obs_unmark'),
        fontColor: this.c.errorText,
        action: () => { this.onToggleObserved(record.key, false, -1) }
      }
    })
  }

  private confirmClearObservedTimes(): void {
    AlertDialog.show({
      title: I18n.t('obs_menu_clear_times'),
      message: I18n.t('obs_confirm_clear_times'),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: I18n.t('obs_menu_clear_times'),
        fontColor: this.c.errorText,
        action: () => { this.onClearObservedTimes() }
      }
    })
  }

  private confirmClearList(): void {
    AlertDialog.show({
      title: I18n.t('obs_menu_clear_list'),
      message: I18n.t('obs_confirm_clear_list'),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: I18n.t('obs_menu_clear_list'),
        fontColor: this.c.errorText,
        action: () => { this.onClearAll() }
      }
    })
  }

  // ---- 自定义目标表单 ----

  private openCustomForm(): void {
    this.formName = ''
    this.formRa = ''
    this.formDec = ''
    this.formNotes = ''
    this.formMode = 'j2000'
    this.formCenter = true
    this.formNameReadonly = false
    this.formOverrideKey = ''
    this.formError = ''
    this.formBusy = false
    this.formOpen = true
  }

  private openCoordsForm(record: ObservingTargetRecord): void {
    this.formName = this.recordName(record)
    this.formRa = record.hasManualCoords ? raHoursToHms(record.raHours) : ''
    this.formDec = record.hasManualCoords ? decDegreesToDms(record.decDegrees) : ''
    this.formNotes = record.notes
    this.formMode = 'j2000'
    this.formCenter = false
    this.formNameReadonly = true
    this.formOverrideKey = record.key
    this.formError = ''
    this.formBusy = false
    this.rowMenuKey = ''
    this.formOpen = true
  }

  private closeCustomForm(): void {
    this.formOpen = false
    this.formBusy = false
    this.formError = ''
  }

  private formRaPlaceholder(): string {
    return this.formMode === 'hourangle' ? I18n.t('obs_custom_ra_hourangle') : I18n.t('obs_custom_ra_j2000')
  }

  private formErrorText(code: string): string {
    if (code === 'ra') return I18n.t('obs_custom_bad_ra')
    if (code === 'dec') return I18n.t('obs_custom_bad_dec')
    if (code === 'name') return I18n.t('obs_custom_need_name')
    return I18n.t('obs_convert_unavailable')
  }

  private submitCustomForm(): void {
    if (this.formBusy) return
    const name = this.formName.trim()
    if (!this.formNameReadonly && (name.length === 0 || name.length > 32)) {
      this.formError = I18n.t('obs_custom_need_name')
      return
    }
    const raValue = parseHoursValue(this.formRa)
    const decValue = parseDegreesValue(this.formDec)
    if (this.formMode === 'hourangle') {
      if (!isValidHourAngleHours(raValue)) {
        this.formError = I18n.t('obs_custom_bad_ra')
        return
      }
    } else if (!isValidRaHours(raValue)) {
      this.formError = I18n.t('obs_custom_bad_ra')
      return
    }
    if (!isValidDecDegrees(decValue)) {
      this.formError = I18n.t('obs_custom_bad_dec')
      return
    }
    this.formBusy = true
    this.formError = ''
    const input: ObservingCustomTargetInput = {
      name: name,
      raText: this.formRa,
      decText: this.formDec,
      mode: this.formMode,
      notes: this.formNotes.trim(),
      centerAfter: this.formCenter,
      overrideKey: this.formOverrideKey
    }
    this.onSubmitCustomTarget(input, (ok: boolean, errorCode: string) => {
      this.formBusy = false
      if (!ok) {
        this.formError = this.formErrorText(errorCode)
        return
      }
      this.formOpen = false
    })
  }

  private openNotesEditor(record: ObservingTargetRecord): void {
    this.noteEditorKey = record.key
    this.noteEditorName = this.recordName(record)
    this.noteEditorText = record.notes
    this.rowMenuKey = ''
    this.noteEditorOpen = true
  }

  private saveNotesEditor(): void {
    this.onSetNotes(this.noteEditorKey, this.noteEditorText.trim())
    this.noteEditorOpen = false
  }

  private clearNotesEditor(): void {
    this.noteEditorText = ''
    this.onSetNotes(this.noteEditorKey, '')
    this.noteEditorOpen = false
  }

  @Builder
  private rowMenu(record: ObservingTargetRecord, index: number) {
    Column({ space: 2 }) {
      Row() {
        Text(I18n.t('obs_menu_notes')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
      }.width('100%').height(38).padding({ left: 10, right: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .id('obs-rowmenu-notes-' + observingAnchorSuffix(record.key, index))
        .onClick(() => { this.openNotesEditor(record) })
      Row() {
        Text(I18n.t('obs_record_coords')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
      }.width('100%').height(38).padding({ left: 10, right: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .id('obs-rowmenu-coords-' + observingAnchorSuffix(record.key, index))
        .onClick(() => { this.openCoordsForm(record) })
      Row() {
        Text(I18n.t('obs_set_hero')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
      }.width('100%').height(38).padding({ left: 10, right: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .id('obs-rowmenu-hero-' + observingAnchorSuffix(record.key, index))
        .onClick(() => { this.rowMenuKey = ''; this.onSetHero(record.key) })
      Row() {
        Text(I18n.t('obs_pick_image')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
      }.width('100%').height(38).padding({ left: 10, right: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .id('obs-rowmenu-image-' + observingAnchorSuffix(record.key, index))
        .onClick(() => { this.rowMenuKey = ''; this.onPickHeroImage(record.key) })
      if (record.heroImagePath.length > 0) {
        Row() {
          Text(I18n.t('obs_remove_image')).fontSize(13).fontColor(this.c.errorText).layoutWeight(1)
        }.width('100%').height(38).padding({ left: 10, right: 10 })
          .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
          .id('obs-rowmenu-remove-image-' + observingAnchorSuffix(record.key, index))
          .onClick(() => { this.rowMenuKey = ''; this.onRemoveHeroImage(record.key) })
      }
      Row() {
        Text(I18n.t('observing_remove')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.errorText).layoutWeight(1)
      }.width('100%').height(38).padding({ left: 10, right: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .id('obs-rowmenu-remove-' + observingAnchorSuffix(record.key, index))
        .onClick(() => { this.rowMenuKey = ''; this.onRemoveTarget(record.key) })
    }.width('100%').padding({ left: 2, right: 2, bottom: 6 })
  }

  @Builder
  private notesEditorBody() {
    Column({ space: 4 }) {
      TextArea({ text: this.noteEditorText, placeholder: I18n.t('obs_custom_notes') })
        .fontSize(13).fontColor(this.c.text).placeholderColor(this.c.sub)
        .backgroundColor(this.c.softStrong)
        .border({ width: 1, color: this.c.border })
        .borderRadius(UI_RADIUS_CONTROL)
        .height(132).width('100%')
        .maxLength(500)
        .onChange((value: string) => { this.noteEditorText = value })
        .id('obs-notes-input')
    }.width('100%')
  }

  @Builder
  private notesEditorActions() {
    Row({ space: 10 }) {
      Button(I18n.t('obs_notes_save'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
        .backgroundColor(modalButtonBackground(this.c, 'primary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .id('obs-notes-save')
        .onClick(() => { this.saveNotesEditor() })
      Button(I18n.t('obs_notes_clear'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'danger'))
        .backgroundColor(modalButtonBackground(this.c, 'danger'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .id('obs-notes-clear')
        .onClick(() => { this.clearNotesEditor() })
      Button(I18n.t('cancel'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
        .backgroundColor(modalButtonBackground(this.c, 'secondary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .id('obs-notes-cancel')
        .onClick(() => { this.noteEditorOpen = false })
    }.width('100%')
  }

  @Builder
  private recordRow(record: ObservingTargetRecord, index: number) {
    Column({ space: 4 }) {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Column({ space: 2 }) {
            Text(this.recordName(record))
              .fontSize(panelFontSize(14, this.readableUi)).fontColor(this.c.text).fontWeight(FontWeight.Medium)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.recordSecondary(record).length > 0) {
              Text(this.recordSecondary(record)).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            if (this.recordCoordText(record).length > 0) {
              Text(this.recordCoordText(record)).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub).maxLines(1)
            }
            if (record.notes.length > 0) {
              Text(record.notes).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
            }
          }
          .layoutWeight(1).alignItems(HorizontalAlign.Start)
          .id('obs-row-' + observingAnchorSuffix(record.key, index))
          .onClick(() => { this.onCenterRecord(record) })
          Button(isRecordObserved(record) ? '✓' : I18n.t('obs_mark'))
            .fontSize(panelFontSize(11, this.readableUi))
            .fontColor(isRecordObserved(record) ? this.c.onAccent : this.c.accent)
            .backgroundColor(isRecordObserved(record) ? this.c.accent : this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 8, right: 8 })
            .id('obs-mark-' + observingAnchorSuffix(record.key, index))
            .onClick(() => { this.requestToggleObserved(record) })
          Button('···')
            .fontSize(12).fontColor(this.c.sub).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 7, right: 7 })
            .id('obs-rowmenu-' + observingAnchorSuffix(record.key, index))
            .onClick(() => { this.rowMenuKey = this.rowMenuKey === record.key ? '' : record.key })
        }
        .width('100%')
        if (isRecordObserved(record)) {
          // 观测时间与“观测时”入口内置在条目卡片内，行点击仍只绑定名称/备注区。
          Row({ space: 6 }) {
            Text(this.observedTimeText(record)).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.accent)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Button(I18n.t('obs_jump_observed'))
              .fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.accent)
              .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
              .height(24).padding({ left: 7, right: 7 })
              .id('obs-jump-observed-' + observingAnchorSuffix(record.key, index))
              .onClick(() => { this.onJumpObserved(record) })
          }.width('100%')
        }
      }
      .width('100%')
      .padding({ left: 10, right: 8, top: 8, bottom: 8 })
      .backgroundColor(this.c.bg)
      .borderRadius(UI_RADIUS_CONTROL)
      .border({ width: 1, color: this.c.border })
      if (this.rowMenuKey === record.key) {
        this.rowMenu(record, index)
      }
    }.width('100%')
  }

  @Builder
  private customTargetForm() {
    Column({ space: 8 }) {
      TextInput({ text: this.formName, placeholder: I18n.t('obs_custom_name') })
        .fontSize(12).fontColor(this.c.text).placeholderColor(this.c.sub)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .height(34).width('100%').padding({ left: 8, right: 8 })
        .maxLength(32)
        .enabled(!this.formNameReadonly)
        .id('obs-custom-name')
        .onChange((value: string) => { this.formName = value })
      Row({ space: 6 }) {
        Text(I18n.t('obs_mode_j2000'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.formMode === 'j2000' ? this.c.onAccent : this.c.sub)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.formMode === 'j2000' ? this.c.accent : this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('obs-custom-mode-j2000')
          .onClick(() => { this.formMode = 'j2000' })
        Text(I18n.t('obs_mode_date'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.formMode === 'date' ? this.c.onAccent : this.c.sub)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.formMode === 'date' ? this.c.accent : this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('obs-custom-mode-date')
          .onClick(() => { this.formMode = 'date' })
        Text(I18n.t('obs_mode_hourangle'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.formMode === 'hourangle' ? this.c.onAccent : this.c.sub)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.formMode === 'hourangle' ? this.c.accent : this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('obs-custom-mode-hourangle')
          .onClick(() => { this.formMode = 'hourangle' })
        Text('').layoutWeight(1)
      }.width('100%')
      TextInput({ text: this.formRa, placeholder: this.formRaPlaceholder() })
        .fontSize(12).fontColor(this.c.text).placeholderColor(this.c.sub)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .height(34).width('100%').padding({ left: 8, right: 8 })
        .id('obs-custom-ra')
        .onChange((value: string) => { this.formRa = value })
      TextInput({ text: this.formDec, placeholder: I18n.t('obs_custom_dec') })
        .fontSize(12).fontColor(this.c.text).placeholderColor(this.c.sub)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL)
        .height(34).width('100%').padding({ left: 8, right: 8 })
        .id('obs-custom-dec')
        .onChange((value: string) => { this.formDec = value })
      TextArea({ text: this.formNotes, placeholder: I18n.t('obs_custom_notes') })
        .fontSize(12).fontColor(this.c.text).placeholderColor(this.c.sub)
        .backgroundColor(this.c.softStrong)
        .border({ width: 1, color: this.c.border })
        .borderRadius(UI_RADIUS_CONTROL)
        .height(88).width('100%').padding({ left: 8, right: 8 })
        .maxLength(500)
        .id('obs-custom-notes')
        .onChange((value: string) => { this.formNotes = value })
      if (this.formError.length > 0) {
        Text(this.formError).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.errorText).width('100%')
      }
      Row({ space: 8 }) {
        Text(this.formCenter ? '☑' : '☐').fontSize(14).fontColor(this.c.accent)
          .id('obs-custom-center')
          .onClick(() => { this.formCenter = !this.formCenter })
        Text(I18n.t('obs_custom_goto_now')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).layoutWeight(1)
          .onClick(() => { this.formCenter = !this.formCenter })
      }.width('100%')
    }
    .width('100%')
    .id('obs-custom-form')
  }

  @Builder
  private customTargetActions() {
    Row({ space: 10 }) {
      Button(I18n.t('obs_custom_search_instead'))
        .fontSize(panelFontSize(11, this.readableUi)).fontColor(modalButtonTextColor(this.c, 'secondary'))
        .backgroundColor(modalButtonBackground(this.c, 'secondary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .onClick(() => { this.closeCustomForm(); this.onOpenSearch() })
      Button(this.formBusy ? I18n.t('obs_custom_converting') : I18n.t('obs_custom_submit'))
        .fontSize(panelFontSize(11, this.readableUi)).fontColor(modalButtonTextColor(this.c, 'primary'))
        .backgroundColor(modalButtonBackground(this.c, 'primary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .enabled(!this.formBusy)
        .id('obs-custom-submit')
        .onClick(() => { this.submitCustomForm() })
    }.width('100%')
  }

  @Builder
  private listTab() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Button(I18n.t('obs_add_target'))
          .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
          .id('obs-add-target')
          .onClick(() => { this.listMenuOpen = false; this.shareSourceOpen = false; this.openCustomForm() })
        Button(I18n.t('obs_share'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.observingListStore.records.length > 0 ? this.c.accent : this.c.sub)
          .backgroundColor(this.observingListStore.records.length > 0 ? this.c.softStrong : this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
          .enabled(this.observingListStore.records.length > 0)
          .id('obs-share')
          .onClick(() => {
            this.listMenuOpen = false
            this.importSourceOpen = false
            this.importStrategyOpen = false
            this.shareSourceOpen = !this.shareSourceOpen
          })
        Button(I18n.t('obs_import'))
          .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.accent).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 10, right: 10 })
          .id('obs-import')
          .onClick(() => { this.listMenuOpen = false; this.shareSourceOpen = false; this.importSourceOpen = true })
        Text('').layoutWeight(1)
        Button('···')
          .fontSize(13).fontColor(this.c.sub).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
          .id('obs-menu')
          .onClick(() => { this.shareSourceOpen = false; this.listMenuOpen = !this.listMenuOpen })
      }.width('100%').padding({ left: 4, right: 4 })
      if (this.shareSourceOpen) {
        Column({ space: 2 }) {
          Text(I18n.t('obs_share_source_title')).fontSize(13).fontColor(this.c.text).width('100%').padding({ left: 10, top: 8, bottom: 4 })
          Row() {
            Text(I18n.t('obs_share_source_link')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-share-link')
            .onClick(() => {
              this.shareSourceOpen = false
              this.onShareLink()
            })
          Row({ space: 6 }) {
            Column({ space: 2 }) {
              Text(I18n.t('obs_share_source_card'))
                .fontSize(14)
                .fontColor(this.observingListStore.observedCount() > 0 ? this.c.text : this.c.sub)
              if (this.observingListStore.observedCount() === 0) {
                Text(I18n.t('obs_share_source_card_hint')).fontSize(11).fontColor(this.c.sub)
              }
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').constraintSize({ minHeight: 42 }).padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .enabled(this.observingListStore.observedCount() > 0)
            .id('obs-share-card')
            .onClick(() => {
              this.shareSourceOpen = false
              this.onShareCard()
            })
          Text(I18n.t('obs_share_proximity_tip'))
            .fontSize(11).fontColor(this.c.sub).width('100%').padding({ left: 10, top: 4, bottom: 2 })
          Row() {
            Text(I18n.t('cancel')).fontSize(13).fontColor(this.c.sub).layoutWeight(1)
          }.width('100%').height(38).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-share-cancel')
            .onClick(() => { this.shareSourceOpen = false })
        }.width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      if (this.listMenuOpen) {
        Column({ space: 2 }) {
          Row() {
            Text(I18n.t('obs_menu_copy')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-copy')
            .onClick(() => { this.listMenuOpen = false; this.onCopyList() })
          Row() {
            Text(I18n.t('obs_menu_export_json')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-export-json')
            .onClick(() => { this.listMenuOpen = false; this.onExportJson() })
          Row() {
            Text(I18n.t('obs_menu_import_json')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-import-json')
            .onClick(() => { this.listMenuOpen = false; this.importSourceOpen = true })
          Row() {
            Text(I18n.t('obs_menu_save_image')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-save-image')
            .onClick(() => { this.listMenuOpen = false; this.onSaveShareImage() })
          Row() {
            Text(I18n.t('obs_menu_clear_times')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-clear-times')
            .onClick(() => { this.listMenuOpen = false; this.confirmClearObservedTimes() })
          Row() {
            Text(I18n.t('obs_menu_clear_list')).fontSize(14).fontColor(this.c.errorText).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-menu-clear-list')
            .onClick(() => { this.listMenuOpen = false; this.confirmClearList() })
        }.width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      if (this.importSourceOpen) {
        Column({ space: 2 }) {
          Text(I18n.t('obs_import_source_title')).fontSize(13).fontColor(this.c.text).width('100%').padding({ left: 10, top: 8, bottom: 4 })
          Row() {
            Text(I18n.t('obs_import_source_file')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-source-file')
            .onClick(() => {
              this.importSourceOpen = false
              this.importSourceKind = 'file'
              this.importModeOpen = true
            })
          Row() {
            Text(I18n.t('obs_import_source_scan')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-source-scan')
            .onClick(() => {
              this.importSourceOpen = false
              this.importSourceKind = 'scan'
              this.importModeOpen = true
            })
          Row() {
            Text(I18n.t('cancel')).fontSize(13).fontColor(this.c.sub).layoutWeight(1)
          }.width('100%').height(38).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-source-cancel')
            .onClick(() => { this.importSourceOpen = false })
        }.width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      if (this.importModeOpen) {
        Column({ space: 2 }) {
          Text(I18n.t('obs_import_mode_title')).fontSize(13).fontColor(this.c.text).width('100%').padding({ left: 10, top: 8, bottom: 4 })
          Row() {
            Text(I18n.t('obs_import_mode_targets')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-mode-targets')
            .onClick(() => {
              this.importModeOpen = false
              this.importContent = 'targets'
              this.importStrategyOpen = true
            })
          Row() {
            Text(I18n.t('obs_import_mode_full')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-mode-full')
            .onClick(() => {
              this.importModeOpen = false
              this.importContent = 'full'
              this.importStrategyOpen = true
            })
          Row() {
            Text(I18n.t('cancel')).fontSize(13).fontColor(this.c.sub).layoutWeight(1)
          }.width('100%').height(38).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-mode-cancel')
            .onClick(() => { this.importModeOpen = false })
        }.width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      if (this.importStrategyOpen) {
        Column({ space: 2 }) {
          Text(I18n.t('obs_import_strategy_title')).fontSize(13).fontColor(this.c.text).width('100%').padding({ left: 10, top: 8, bottom: 4 })
          Row() {
            Text(I18n.t('obs_import_merge')).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-merge')
            .onClick(() => {
              this.importStrategyOpen = false
              if (this.importSourceKind === 'scan') this.onScanImport('merge', this.importContent)
              else this.onImportJson('merge', this.importContent)
            })
          Row() {
            Text(I18n.t('obs_import_replace')).fontSize(14).fontColor(this.c.errorText).layoutWeight(1)
          }.width('100%').height(42).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-replace')
            .onClick(() => {
              this.importStrategyOpen = false
              if (this.importSourceKind === 'scan') this.onScanImport('replace', this.importContent)
              else this.onImportJson('replace', this.importContent)
            })
          Row() {
            Text(I18n.t('cancel')).fontSize(13).fontColor(this.c.sub).layoutWeight(1)
          }.width('100%').height(38).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-import-cancel')
            .onClick(() => { this.importStrategyOpen = false })
        }.width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }
      if (!this.observingListStore.observingListReady) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.c.accent)
          Text(I18n.t('observing_list_loading')).fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.sub)
        }.width('100%').height(100).justifyContent(FlexAlign.Center)
      } else if (this.observingListStore.records.length === 0) {
        Column({ space: 8 }) {
          Text(I18n.t('obs_list_empty')).fontSize(panelFontSize(14, this.readableUi)).fontColor(this.c.sub).margin({ top: 12 })
          Row({ space: 8 }) {
            Button(I18n.t('dock_search')).fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 12, right: 12 })
              .id('obs-empty-search')
              .onClick(() => { this.onOpenSearch() })
            Button(I18n.t('obs_add_target')).fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 12, right: 12 })
              .id('obs-empty-custom')
              .onClick(() => { this.openCustomForm() })
          }
        }.width('100%').height(140).justifyContent(FlexAlign.Center)
      } else {
        ForEach(unobservedRecords(this.observingListStore.records), (record: ObservingTargetRecord, index: number) => {
          this.recordRow(record, index)
        }, (record: ObservingTargetRecord, index: number) => 'u/' + record.key + '/' + index.toString() + '/' + record.notes)
        if (this.observingListStore.observedCount() > 0) {
          Row() {
            Text(I18n.format('obs_group_observed', [this.observingListStore.observedCount().toString()]))
              .fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.accent).layoutWeight(1)
          }.width('100%').padding({ left: 6, right: 6, top: 6, bottom: 2 })
          ForEach(observedRecordsSorted(this.observingListStore.records), (record: ObservingTargetRecord, index: number) => {
            this.recordRow(record, index + 1000)
          }, (record: ObservingTargetRecord, index: number) => 'o/' + record.key + '/' + index.toString() + '/' + record.notes)
        }
      }
    }.width('100%').padding({ left: 4, right: 4 })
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
            if (this.observingListStore.hasTarget(target.englishName ?? '')) {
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

  // 备注/坐标编辑统一走弹窗模板（common/ui/ModalDialog.ets）：
  // 全屏遮罩 + 不透明卡片，视觉与目镜器材编辑浮层一致，避免底层列表透出。
  @Builder
  private editorCover() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({
        onDismiss: () => {
          this.formOpen = false
          this.noteEditorOpen = false
        }
      })
      if (this.noteEditorOpen) {
        Column({ space: 10 }) {
          ModalDialogHeader({
            title: I18n.t('obs_notes_title'),
            subtitle: this.noteEditorName,
            onClose: () => { this.noteEditorOpen = false }
          })
          // 操作行放在输入框上方：软键盘弹出时 ModalPage 只裁剪下半部，
          // 保存/清除/取消仍保持在键盘上方可见可点（沿用行内编辑器的既有做法）。
          this.notesEditorActions()
          this.notesEditorBody()
        }
        .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING,
          MODAL_MAX_WIDTH, '', this.c.border))
        .onClick(() => {})
      } else if (this.formOpen) {
        Column({ space: 8 }) {
          ModalDialogHeader({
            title: I18n.t('obs_custom_title'),
            subtitle: this.formNameReadonly ? this.formName : '',
            onClose: () => { this.closeCustomForm() }
          })
          // 操作行固定在字段滚动区上方：软键盘弹出时仍可提交/改为搜索。
          this.customTargetActions()
          Scroll() {
            this.customTargetForm()
          }
          .width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Auto).scrollBarWidth(3)
        }
        .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING,
          MODAL_MAX_WIDTH, MODAL_HEIGHT_FORM, this.c.border))
        .onClick(() => {})
      }
    }
    .width('100%').height('100%')
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(I18n.t('panel_observing_list')).fontSize(panelFontSize(16, this.readableUi)).fontColor(this.c.text).layoutWeight(1)
        if (this.observingListStore.observingListReady) {
          Text(I18n.t('observing_list_saved')).fontSize(10).fontColor(this.c.sub).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.width('100%').padding({ left: 4, right: 4 })
      Row({ space: 8 }) {
        Text(I18n.t('obs_tab_list') + ' (' + this.observingListStore.observedCount().toString() + '/' +
          this.observingListStore.records.length.toString() + ')')
          .fontSize(panelFontSize(12, this.readableUi))
          .fontColor(this.observingListStore.activeTab === 'list' ? this.c.onAccent : this.c.sub)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(this.observingListStore.activeTab === 'list' ? this.c.accent : this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('obs-tab-list')
          .onClick(() => { this.onSetTab('list') })
        Text(I18n.t('obs_tab_tonight'))
          .fontSize(panelFontSize(12, this.readableUi))
          .fontColor(this.observingListStore.activeTab === 'tonight' ? this.c.onAccent : this.c.sub)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(this.observingListStore.activeTab === 'tonight' ? this.c.accent : this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL)
          .id('obs-tab-tonight')
          .onClick(() => { this.onSetTab('tonight') })
        Text('').layoutWeight(1)
      }.width('100%').padding({ left: 4, right: 4 })
      if (this.observingListStore.activeTab === 'tonight') {
        this.tonightTab()
      } else {
        this.listTab()
      }
    }.width('100%').padding({ left: 4, right: 4 })
    .bindContentCover(this.formOpen || this.noteEditorOpen, this.editorCover, {
      // 返回键/下滑关闭不会经过按钮回调，必须同步复位两个编辑状态。
      onDisappear: () => {
        this.formOpen = false
        this.noteEditorOpen = false
      }
    })
  }
}
