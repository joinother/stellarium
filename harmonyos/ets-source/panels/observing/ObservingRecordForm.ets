import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { ObservationLogList } from '../../common/types/StellariumTypes'
import {
  appendTleToNotes, sanitizeMagnitudeInput, signedMagnitudeInput
} from '../../common/derive/observationInput'
import { UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import {
  MODAL_BUTTON_HEIGHT, MODAL_CARD_PADDING, ModalDialogHeader, modalButtonBackground,
  modalButtonTextColor, modalFormModifier
} from '../../common/ui/ModalDialog'

// 记录/编辑观测记录的共享表单：目标、时间、地点、J2000 坐标、视场、地景为快照；
// 观测列表（记录时）、星等与备注可编辑。组件只消费父级传入的展示字符串与回调。
@Component
export struct ObservingRecordForm {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private listId: string = ''
  @State private magnitudeDraft: string = ''
  // 星等用数字小键盘输入绝对值；负号由 ± 按钮切换，避免 NUMBER_DECIMAL 不支持负数的限制。
  @State private magnitudeNegative: boolean = false
  @State private notesDraft: string = ''
  // 键盘状态双通道：输入框焦点立即触发压缩，宿主 keyboardHeightChange 负责键盘收起后的展开。
  @StorageLink('stellariumKeyboardOpen') @Watch('onKeyboardOpenChanged') private keyboardOpen: boolean = false
  @State private focusedField: string = ''
  @Prop mode: string = 'record'
  @Prop anchorSet: string = 'plan'
  @Prop sheetMode: boolean = false
  @Prop title: string = ''
  @Prop subtitle: string = ''
  @Prop targetName: string = ''
  @Prop targetDesignation: string = ''
  @Prop targetType: string = ''
  @Prop targetConstellation: string = ''
  @Prop targetTime: string = ''
  @Prop targetLocation: string = ''
  @Prop targetCoords: string = ''
  @Prop targetFov: string = ''
  @Prop targetLandscape: string = ''
  @Prop targetMode: string = ''
  @Prop fixedListName: string = ''
  @Prop initialListId: string = ''
  @Prop initialMagnitude: string = ''
  @Prop initialNotes: string = ''
  @Prop error: string = ''
  // 人造卫星记录允许把当前 TLE 追加到备注；自然卫星/月球不显示。
  @Prop targetIsSatellite: boolean = false
  @State private tleLoading: boolean = false
  lists: ObservationLogList[] = []
  onCancel: () => void = () => {}
  onSubmit: (listId: string, magnitude: string, notes: string) => void =
    (listId: string, magnitude: string, notes: string) => {}
  onRequestTle: (target: string, onDone: (line1: string, line2: string) => void) => void =
    (target: string, onDone: (line1: string, line2: string) => void) => {}

  aboutToAppear(): void {
    this.listId = this.initialListId
    if (this.listId.length === 0 && this.lists.length > 0) this.listId = this.lists[0].id
    const initialMagnitude = this.initialMagnitude.trim()
    this.magnitudeNegative = initialMagnitude.startsWith('-')
    this.magnitudeDraft = sanitizeMagnitudeInput(
      this.magnitudeNegative ? initialMagnitude.substring(1) : initialMagnitude)
    this.notesDraft = this.initialNotes
  }

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  private onKeyboardOpenChanged(): void {
    // 返回键收起键盘时焦点可能仍留在输入框；键盘关闭事件到达后恢复展开布局。
    if (!this.keyboardOpen) this.focusedField = ''
  }

  private compactLayout(): boolean {
    return this.focusedField.length > 0 || this.keyboardOpen
  }

  private focusField(field: string): void {
    this.focusedField = field
  }

  private blurField(field: string): void {
    if (this.focusedField === field) this.focusedField = ''
  }

  private updateMagnitude(value: string): void {
    const trimmed = value.trim()
    if (trimmed.startsWith('-')) this.magnitudeNegative = true
    const sanitized = sanitizeMagnitudeInput(value)
    // 输入框只承载绝对值，负号由前缀和 ± 按钮表达。
    this.magnitudeDraft = sanitized.startsWith('-') ? sanitized.substring(1) : sanitized
  }

  private effectiveMagnitude(): string {
    return signedMagnitudeInput(this.magnitudeDraft, this.magnitudeNegative)
  }

  private requestTle(): void {
    if (this.tleLoading) return
    this.tleLoading = true
    const target = this.targetDesignation.length > 0 ? this.targetDesignation : this.targetName
    this.onRequestTle(target, (line1: string, line2: string): void => {
      this.tleLoading = false
      this.notesDraft = appendTleToNotes(this.notesDraft, line1, line2, I18n.t('obs_record_tle_label'))
    })
  }

  private valueOrFallback(value: string, fallback: string): string {
    return value.trim().length > 0 ? value : fallback
  }

  // 卡片始终铺满 sheet；手机键盘收起时用底部内边距把按钮抬到导航 dock 的高度，
  // 键盘弹出后内边距恢复常规值，按钮贴住键盘上沿。平板居中 sheet 不加额外内边距。
  private sheetBottomPadding(): number {
    if (!this.sheetMode || this.readableUi || this.compactLayout()) return MODAL_CARD_PADDING
    return 88
  }

  @Builder
  private fieldRow(label: string, value: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub)
        .width(86).maxLines(1)
      Text(value.length > 0 ? value : I18n.t('obs_record_no_value'))
        .fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.text)
        .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').padding({ left: 2, right: 2, top: 3, bottom: 3 })
  }

  @Builder
  private snapshotFields() {
    this.fieldRow(I18n.t('obs_record_field_target'), this.targetName)
    if (this.targetDesignation.length > 0 &&
      this.targetDesignation !== this.targetName) {
      this.fieldRow(I18n.t('obs_record_field_designation'), this.targetDesignation)
    }
    if (this.targetType.length > 0) {
      this.fieldRow(I18n.t('obs_record_field_type'), this.targetType)
    }
    if (this.targetConstellation.length > 0) {
      this.fieldRow(I18n.t('obs_record_field_constellation'), this.targetConstellation)
    }
    this.fieldRow(I18n.t('obs_record_field_time'),
      this.valueOrFallback(this.targetTime, I18n.t('obs_record_capture_value')))
    if (this.mode === 'edit') {
      this.fieldRow(I18n.t('obs_record_field_location'),
        this.valueOrFallback(this.targetLocation, I18n.t('obs_record_no_value')))
      this.fieldRow(I18n.t('obs_record_field_coords'),
        this.valueOrFallback(this.targetCoords, I18n.t('obs_record_no_value')))
      this.fieldRow(I18n.t('obs_record_field_fov'),
        this.valueOrFallback(this.targetFov, I18n.t('obs_record_no_value')))
      this.fieldRow(I18n.t('obs_record_field_landscape'),
        this.valueOrFallback(this.targetLandscape, I18n.t('obs_record_no_value')))
      this.fieldRow(I18n.t('obs_record_field_mode'),
        this.valueOrFallback(this.targetMode, I18n.t('obs_record_no_value')))
    } else {
      this.fieldRow(I18n.t('obs_record_field_location'),
        this.valueOrFallback(this.targetLocation, I18n.t('obs_record_capture_value')))
      this.fieldRow(I18n.t('obs_record_field_coords'),
        this.valueOrFallback(this.targetCoords, I18n.t('obs_record_coords_auto')))
      this.fieldRow(I18n.t('obs_record_field_fov'),
        this.valueOrFallback(this.targetFov, I18n.t('obs_record_capture_value')))
      this.fieldRow(I18n.t('obs_record_field_landscape'),
        this.valueOrFallback(this.targetLandscape, I18n.t('obs_record_capture_value')))
      this.fieldRow(I18n.t('obs_record_field_mode'),
        this.valueOrFallback(this.targetMode, I18n.t('obs_record_mode_auto')))
    }
  }

  @Builder
  private magnitudeSignPrefix() {
    Text('−')
      .fontSize(16).fontColor(this.c.text)
      .width(14).height(38).textAlign(TextAlign.Center)
      .opacity(this.magnitudeNegative ? 1 : 0)
  }

  @Builder
  private magnitudeSignButton(anchor: string) {
    Row() {
      Text('±').fontSize(16).fontColor(this.c.text)
    }
    .width(46).height(38)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.c.softStrong)
    .borderRadius(UI_RADIUS_CONTROL)
    .focusable(false)
    .onClick(() => { this.magnitudeNegative = !this.magnitudeNegative })
    .id(anchor)
  }

  @Builder
  private listSelector() {
    if (this.mode === 'record') {
      Text(I18n.t('obs_record_list')).fontSize(11).fontColor(this.c.sub).width('100%')
      if (this.lists.length === 0) {
        Text(I18n.t('obs_record_no_list')).fontSize(12).fontColor(this.c.errorText).width('100%')
      } else {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.lists, (list: ObservationLogList) => {
              Text(list.name)
                .fontSize(11)
                .fontColor(this.listId === list.id ? this.c.onAccent : this.c.sub)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .backgroundColor(this.listId === list.id ? this.c.accent : this.c.bg)
                .borderRadius(UI_RADIUS_CONTROL)
                .id('obs-record-list-' + list.id)
                .onClick(() => { this.listId = list.id })
            }, (list: ObservationLogList) => list.id)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      }
    }
  }

  // 备注始终是同一个 TextArea 节点，只在收起/弹出状态间改变 layoutWeight 和高度，
  // 避免切换 builder 分支导致焦点与输入法被销毁。三个分支按 mode/anchor 固定，运行期不切换。
  @Builder
  private notesField() {
    if (this.mode === 'record' && this.anchorSet === 'records') {
      TextArea({ text: this.notesDraft, placeholder: I18n.t('obs_record_notes') })
        .width('100%').height(76).fontSize(13).fontColor(this.c.text)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(1000)
        .constraintSize({ minHeight: 76 })
        .layoutWeight(this.compactLayout() ? 0 : 1)
        .onChange((value: string) => { this.notesDraft = value })
        .onFocus(() => { this.focusField('notes') })
        .onBlur(() => { this.blurField('notes') })
        .onClick(() => { this.focusField('notes') })
        .id('obs-records-record-notes')
    } else if (this.mode === 'record') {
      TextArea({ text: this.notesDraft, placeholder: I18n.t('obs_record_notes') })
        .width('100%').height(76).fontSize(13).fontColor(this.c.text)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(1000)
        .constraintSize({ minHeight: 76 })
        .layoutWeight(this.compactLayout() ? 0 : 1)
        .onChange((value: string) => { this.notesDraft = value })
        .onFocus(() => { this.focusField('notes') })
        .onBlur(() => { this.blurField('notes') })
        .onClick(() => { this.focusField('notes') })
        .id('obs-record-notes')
    } else {
      TextArea({ text: this.notesDraft, placeholder: I18n.t('obs_record_notes') })
        .width('100%').height(76).fontSize(13).fontColor(this.c.text)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(1000)
        .constraintSize({ minHeight: 76 })
        .layoutWeight(this.compactLayout() ? 0 : 1)
        .onChange((value: string) => { this.notesDraft = value })
        .onFocus(() => { this.focusField('notes') })
        .onBlur(() => { this.blurField('notes') })
        .onClick(() => { this.focusField('notes') })
        .id('obs-records-edit-notes')
    }
  }

  @Builder
  private magnitudeField() {
    Text(I18n.t('obs_record_magnitude')).fontSize(11).fontColor(this.c.sub).width('100%')
    Row({ space: 8 }) {
      this.magnitudeSignPrefix()
      if (this.mode === 'record' && this.anchorSet === 'records') {
        TextInput({ text: this.magnitudeDraft, placeholder: I18n.t('obs_record_magnitude') })
          .layoutWeight(1).height(38).fontSize(13).fontColor(this.c.text)
          .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(8)
          .type(InputType.NUMBER_DECIMAL)
          .onChange((value: string) => { this.updateMagnitude(value) })
          .onFocus(() => { this.focusField('magnitude') })
          .onBlur(() => { this.blurField('magnitude') })
          .onClick(() => { this.focusField('magnitude') })
          .id('obs-records-record-magnitude')
        this.magnitudeSignButton('obs-records-record-magnitude-sign')
      } else if (this.mode === 'record') {
        TextInput({ text: this.magnitudeDraft, placeholder: I18n.t('obs_record_magnitude') })
          .layoutWeight(1).height(38).fontSize(13).fontColor(this.c.text)
          .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(8)
          .type(InputType.NUMBER_DECIMAL)
          .onChange((value: string) => { this.updateMagnitude(value) })
          .onFocus(() => { this.focusField('magnitude') })
          .onBlur(() => { this.blurField('magnitude') })
          .onClick(() => { this.focusField('magnitude') })
          .id('obs-record-magnitude')
        this.magnitudeSignButton('obs-record-magnitude-sign')
      } else {
        TextInput({ text: this.magnitudeDraft, placeholder: I18n.t('obs_record_magnitude') })
          .layoutWeight(1).height(38).fontSize(13).fontColor(this.c.text)
          .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(8)
          .type(InputType.NUMBER_DECIMAL)
          .onChange((value: string) => { this.updateMagnitude(value) })
          .onFocus(() => { this.focusField('magnitude') })
          .onBlur(() => { this.blurField('magnitude') })
          .onClick(() => { this.focusField('magnitude') })
          .id('obs-records-edit-magnitude')
        this.magnitudeSignButton('obs-records-edit-magnitude-sign')
      }
    }.width('100%')
  }

  build() {
    Column({ space: 8 }) {
      ModalDialogHeader({
        title: this.title,
        subtitle: this.subtitle,
        panelStyle: true,
        onClose: () => { this.onCancel() }
      })
      if (this.mode === 'record') {
        Text(I18n.t('obs_record_time_on_save'))
          .fontSize(10).fontColor(this.c.accent).width('100%')
        Text(I18n.t('obs_record_coords_desktop_hint'))
          .fontSize(10).fontColor(this.c.sub).width('100%')
      } else {
        Text(I18n.t('obs_record_readonly_hint'))
          .fontSize(10).fontColor(this.c.sub).width('100%')
      }
      Scroll() {
        Column({ space: 2 }) {
          Column({ space: 2 }) {
            if (this.mode === 'record') {
              this.listSelector()
            } else {
              this.fieldRow(I18n.t('obs_record_list'), this.fixedListName)
            }
            this.snapshotFields()
            this.magnitudeField()
          }.width('100%').alignItems(HorizontalAlign.Start)
          // 空白只在键盘弹出时撑开，把备注组推到按钮行上方；收起时权重为 0，
          // 备注组占满剩余空间。
          Blank().layoutWeight(this.compactLayout() ? 1 : 0)
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(I18n.t('obs_record_notes')).fontSize(11).fontColor(this.c.sub).layoutWeight(1)
              if (this.mode === 'record' && this.targetIsSatellite) {
                Text(this.tleLoading ? I18n.t('obs_record_tle_loading') : I18n.t('obs_record_add_tle'))
                  .fontSize(10)
                  .fontColor(this.tleLoading ? this.c.sub : this.c.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .backgroundColor(this.c.softStrong)
                  .borderRadius(UI_RADIUS_CONTROL)
                  .id('obs-record-add-tle')
                  .onClick(() => { this.requestTle() })
              }
            }.width('100%')
            this.notesField()
          }
          .width('100%')
          .layoutWeight(this.compactLayout() ? 0 : 1)
        }
        .width('100%').constraintSize({ minHeight: '100%' })
      }
      .layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      // Scroll 获得 layoutWeight 后，内容不足一屏时默认居中；显式顶对齐，
      // 避免提示与“观测列表”之间出现大段留白。
      .align(Alignment.Top)
      if (this.error.length > 0) {
        Text(this.error).fontSize(11).fontColor(this.c.errorText).width('100%')
      }
      Row({ space: 10 }) {
        if (this.mode === 'record' && this.anchorSet === 'records') {
          Button(I18n.t('cancel'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
            .backgroundColor(modalButtonBackground(this.c, 'secondary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-records-record-cancel')
            .onClick(() => { this.onCancel() })
          Button(I18n.t('obs_plan_save'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
            .backgroundColor(modalButtonBackground(this.c, 'primary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-records-record-save')
            .onClick(() => {
              this.onSubmit(this.listId, this.effectiveMagnitude(), this.notesDraft.trim())
            })
        } else if (this.mode === 'record') {
          Button(I18n.t('cancel'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
            .backgroundColor(modalButtonBackground(this.c, 'secondary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-record-cancel')
            .onClick(() => { this.onCancel() })
          Button(I18n.t('obs_plan_save'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
            .backgroundColor(modalButtonBackground(this.c, 'primary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-record-save')
            .onClick(() => {
              this.onSubmit(this.listId, this.effectiveMagnitude(), this.notesDraft.trim())
            })
        } else {
          Button(I18n.t('cancel'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
            .backgroundColor(modalButtonBackground(this.c, 'secondary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-records-edit-cancel')
            .onClick(() => { this.onCancel() })
          Button(I18n.t('obs_plan_save'))
            .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
            .backgroundColor(modalButtonBackground(this.c, 'primary'))
            .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
            .id('obs-records-edit-save')
            .onClick(() => {
              this.onSubmit(this.listId, this.effectiveMagnitude(), this.notesDraft.trim())
            })
        }
      }.width('100%')
    }
    .attributeModifier(modalFormModifier(this.sheetMode, this.c.isNight, this.c.border,
      '', this.sheetBottomPadding()))
  }
}
