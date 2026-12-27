import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { ObservationLogStore } from '../../state/ObservationLogStore'
import {
  ObservationLogEntry, ObservationLogList, ObservationPlanTargetInput
} from '../../common/types/StellariumTypes'
import {
  observationPlanDisplayName,
  observationPlanEntryLocationName,
  observationPlanJdText
} from '../../common/derive/observingPlan'
import {
  groupObservationEntries, ObservationShareGroup
} from '../../common/derive/observationShare'
import { observationEntryTle } from '../../common/derive/observationInput'
import { UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import {
  MODAL_BUTTON_HEIGHT, MODAL_CARD_PADDING, MODAL_HEIGHT_FORM, MODAL_MAX_WIDTH,
  MODAL_WIDTH_COMPACT, MODAL_WIDTH_FORM, ModalCardModifier, ModalDialogHeader, ModalScrim,
  modalButtonBackground, modalButtonTextColor
} from '../../common/ui/ModalDialog'

// 观测记录页：多列表切换/管理、按时间倒序的记录卡片、记录当前目标、
// 编辑备注/星等、删除条目，以及 .sol/.ol 导入导出入口。
// 条目由 C++ 插件持久化；本组件只消费 ObservationLogStore 快照。
@Component
export struct ObservingRecordsTab {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @ObjectLink logStore: ObservationLogStore
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private selectedListId: string = ''
  @State private listMenuOpen: boolean = false
  @State private exportMenuOpen: boolean = false
  @State private importMenuOpen: boolean = false
  @State private shareOpen: boolean = false
  @State private shareEmbedFull: boolean = true
  @State private shareHeroKey: string = ''
  @State private shareHeroListHeight: number = 0
  @State private listDialogOpen: boolean = false
  @State private listDialogMode: string = 'create'
  @State private listNameDraft: string = ''
  @State private listDescriptionDraft: string = ''
  @State private listError: string = ''
  @State private entryMenuId: string = ''

  onLoadEntries: (listId: string) => void = () => {}
  onCreateList: (name: string, description: string) => boolean = () => false
  onRenameList: (id: string, name: string, description: string) => boolean = () => false
  onDeleteList: (id: string) => void = () => {}
  onBeginRecord: (target: ObservationPlanTargetInput, listId: string) => void =
    (target: ObservationPlanTargetInput, listId: string) => {}
  onOpenEntryEdit: (entry: ObservationLogEntry, listId: string) => void =
    (entry: ObservationLogEntry, listId: string) => {}
  onReplayEntry: (entry: ObservationLogEntry, listId: string) => void =
    (entry: ObservationLogEntry, listId: string) => {}
  onFocusTarget: (designation: string) => void = (designation: string) => {}
  currentTargetOf: () => ObservationPlanTargetInput | null = () => null
  onDeleteEntry: (listId: string, entryId: string) => void = () => {}
  onImportFile: () => void = () => {}
  onImportImage: () => void = () => {}
  onExportCurrent: (listId: string) => void = () => {}
  onExportAll: () => void = () => {}
  onShare: (listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string) => void =
    (listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string) => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  aboutToAppear(): void {
    const id = this.currentListId()
    if (id.length > 0) this.selectedListId = id
    // 空 id 让 C++ 返回默认列表；applyEntries 会把列表摘要一并补进 store。
    this.onLoadEntries(id)
  }

  private currentListId(): string {
    if (this.selectedListId.length > 0 && this.logStore.listById(this.selectedListId) !== null) {
      return this.selectedListId
    }
    if (this.logStore.defaultListId.length > 0) return this.logStore.defaultListId
    return this.logStore.lists.length > 0 ? this.logStore.lists[0].id : ''
  }

  private currentList(): ObservationLogList | null {
    return this.logStore.listById(this.currentListId())
  }

  private entryName(entry: ObservationLogEntry): string {
    return observationPlanDisplayName(entry.nameI18n, entry.name, entry.designation)
  }

  private entryMeta(entry: ObservationLogEntry): string {
    const parts: string[] = []
    const type = entry.objtype.length > 0 ? entry.objtype : entry.type
    if (type.length > 0) parts.push(type)
    if (entry.magnitude.length > 0) parts.push(entry.magnitude + ' ' + I18n.t('obs_plan_magnitude_unit'))
    if (entry.constellation.length > 0) parts.push(entry.constellation)
    return parts.join(' · ')
  }

  private entryLocation(entry: ObservationLogEntry): string {
    return observationPlanEntryLocationName(entry)
  }

  private entryHasTle(entry: ObservationLogEntry): boolean {
    return observationEntryTle(entry.tleLine1, entry.tleLine2) !== null
  }

  private selectList(id: string): void {
    this.selectedListId = id
    this.listMenuOpen = false
    this.exportMenuOpen = false
    this.importMenuOpen = false
    this.onLoadEntries(id)
  }

  private openListDialog(mode: string): void {
    const list = this.currentList()
    this.listDialogMode = mode
    this.listNameDraft = mode === 'rename' && list !== null ? list.name : ''
    this.listDescriptionDraft = mode === 'rename' && list !== null ? list.description : ''
    this.listError = ''
    this.listMenuOpen = false
    this.listDialogOpen = true
  }

  private submitListDialog(): void {
    const name = this.listNameDraft.trim()
    if (name.length === 0) {
      this.listError = I18n.t('obs_plan_name_required')
      return
    }
    const list = this.currentList()
    const ok = this.listDialogMode === 'rename' && list !== null
      ? this.onRenameList(list.id, name, this.listDescriptionDraft.trim())
      : this.onCreateList(name, this.listDescriptionDraft.trim())
    if (!ok) {
      this.listError = I18n.t('obs_plan_name_required')
      return
    }
    this.listDialogOpen = false
  }

  private confirmDeleteList(): void {
    const list = this.currentList()
    if (list === null) return
    this.listMenuOpen = false
    AlertDialog.show({
      title: I18n.t('obs_records_delete_list'),
      message: I18n.format('obs_records_list_delete_confirm', [list.name]),
      primaryButton: { value: I18n.t('cancel'), action: () => {} },
      secondaryButton: {
        value: I18n.t('obs_records_delete_list'),
        fontColor: this.c.errorText,
        action: () => { this.onDeleteList(list.id) }
      }
    })
  }

  private openRecord(): void {
    const target = this.currentTargetOf()
    if (target === null) {
      AlertDialog.show({
        title: I18n.t('obs_record_title'),
        message: I18n.t('obs_records_select_target'),
        primaryButton: { value: I18n.t('ok'), action: () => {} }
      })
      return
    }
    this.onBeginRecord(target, this.currentListId())
  }

  private openEntryEdit(entry: ObservationLogEntry): void {
    this.entryMenuId = ''
    this.onOpenEntryEdit(entry, this.currentListId())
  }

  private shareGroups(): ObservationShareGroup[] {
    return groupObservationEntries(this.logStore.newestFirst())
  }

  private shareHeroMeta(group: ObservationShareGroup): string {
    const parts: string[] = []
    const meta = this.entryMeta(group.latest)
    if (meta.length > 0) parts.push(meta)
    if (group.count > 1) {
      parts.push(I18n.format('obs_share_target_count', [group.count.toString()]))
    }
    return parts.join(' · ')
  }

  // 目标较少时让每行分摊列表高度，从上到下填满弹窗中部；目标较多时保持可读高度并滚动。
  private shareHeroRowHeight(): number {
    const count = this.shareGroups().length
    if (count <= 0 || this.shareHeroListHeight <= 0) return 64
    const available = (this.shareHeroListHeight - (count - 1) * 4) / count
    return Math.max(56, Math.min(96, available))
  }

  // 分享弹窗打开时默认选最近观测的目标；用户可在弹窗内切换主目标。
  private openShareDialog(): void {
    const groups = this.shareGroups()
    this.shareHeroKey = groups.length > 0 ? groups[0].key : ''
    this.shareOpen = true
  }

  private confirmDeleteEntry(entry: ObservationLogEntry): void {
    this.entryMenuId = ''
    AlertDialog.show({
      title: I18n.t('obs_records_delete_confirm'),
      message: this.entryName(entry),
      primaryButton: { value: I18n.t('cancel'), action: () => {} },
      secondaryButton: {
        value: I18n.t('observing_remove'),
        fontColor: this.c.errorText,
        action: () => { this.onDeleteEntry(this.currentListId(), entry.entryId) }
      }
    })
  }

  @Builder
  private listHeader() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.logStore.lists, (list: ObservationLogList) => {
              Text(list.name + ' (' + list.entryCount.toString() + ')')
                .fontSize(panelFontSize(12, this.readableUi))
                .fontColor(list.id === this.currentListId() ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .backgroundColor(list.id === this.currentListId() ? this.c.accent : this.c.bg)
                .borderRadius(UI_RADIUS_CONTROL)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .id('obs-records-list-' + list.id)
                .onClick(() => { this.selectList(list.id) })
            }, (list: ObservationLogList) => list.id)
          }.padding({ left: 4, right: 4 })
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).layoutWeight(1)
        Button(I18n.t('obs_records_new_short'))
          .fontSize(11).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
          .id('obs-records-list-new')
          .onClick(() => { this.openListDialog('create') })
      }.width('100%')
      if (this.listMenuOpen) {
        Row({ space: 6 }) {
          Text(I18n.t('obs_records_rename_list'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .id('obs-records-list-rename')
            .onClick(() => { this.openListDialog('rename') })
          if (this.logStore.lists.length > 1) {
            Text(I18n.t('obs_records_delete_list'))
              .fontSize(11).fontColor(this.c.errorText).backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
              .id('obs-records-list-delete')
              .onClick(() => { this.confirmDeleteList() })
          }
          Text('').layoutWeight(1)
        }.width('100%').padding({ left: 4, right: 4 })
      }
      Row({ space: 6 }) {
        Button(I18n.t('obs_records_record_short'))
          .fontSize(12).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 14, right: 14 }).layoutWeight(1)
          .id('obs-records-record-current')
          .onClick(() => { this.openRecord() })
        Button(I18n.t('obs_records_import'))
          .fontSize(11).fontColor(this.c.accent).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 9, right: 9 })
          .id('obs-records-import')
          .onClick(() => {
            this.exportMenuOpen = false
            this.importMenuOpen = !this.importMenuOpen
          })
        Button(I18n.t('obs_records_export'))
          .fontSize(11).fontColor(this.c.accent).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 9, right: 9 })
          .id('obs-records-export')
          .onClick(() => {
            this.importMenuOpen = false
            this.exportMenuOpen = !this.exportMenuOpen
          })
        Button(I18n.t('obs_records_manage'))
          .fontSize(11).fontColor(this.c.sub).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(34).padding({ left: 9, right: 9 })
          .id('obs-records-list-menu')
          .onClick(() => { this.listMenuOpen = !this.listMenuOpen })
      }.width('100%').padding({ left: 4, right: 4 })
      if (this.importMenuOpen) {
        Column({ space: 2 }) {
          Row() {
            Text(I18n.t('obs_records_import_file')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(40).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-records-import-file')
            .onClick(() => {
              this.importMenuOpen = false
              this.onImportFile()
            })
          Row() {
            Text(I18n.t('obs_records_import_image')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(40).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-records-import-image')
            .onClick(() => {
              this.importMenuOpen = false
              this.onImportImage()
            })
        }.width('100%').padding({ left: 4, right: 4 })
      }
      if (this.exportMenuOpen) {
        Column({ space: 2 }) {
          Row() {
            Text(I18n.t('obs_records_export_sol')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(40).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-records-export-sol')
            .onClick(() => {
              this.exportMenuOpen = false
              this.onExportCurrent(this.currentListId())
            })
          Row() {
            Text(I18n.t('obs_records_export_ol')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(40).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-records-export-ol')
            .onClick(() => {
              this.exportMenuOpen = false
              this.onExportAll()
            })
          Row() {
            Text(I18n.t('obs_records_share')).fontSize(13).fontColor(this.c.text).layoutWeight(1)
          }.width('100%').height(40).padding({ left: 10, right: 10 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
            .id('obs-records-share')
            .onClick(() => {
              this.exportMenuOpen = false
              this.openShareDialog()
            })
        }.width('100%').padding({ left: 4, right: 4 })
      }
    }.width('100%')
  }

  private entryTimeShort(entry: ObservationLogEntry): string {
    const time = entry.localTime.length > 0 ? entry.localTime : observationPlanJdText(entry.jd)
    return time + (entry.timeMode === 'simulated' ? ' · ' + I18n.t('obs_time_simulated_short') : '')
  }

  private entrySecondary(entry: ObservationLogEntry): string {
    const parts: string[] = []
    const meta = this.entryMeta(entry)
    if (meta.length > 0) parts.push(meta)
    const location = this.entryLocation(entry)
    if (location.length > 0) parts.push(location)
    return parts.join(' · ')
  }

  @Builder
  private entryCard(entry: ObservationLogEntry, index: number) {
    Column({ space: 2 }) {
      Row({ space: 6 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.entryName(entry))
              .fontSize(panelFontSize(14, this.readableUi)).fontColor(this.c.text)
              .fontWeight(FontWeight.Medium).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            if (this.entryHasTle(entry)) {
              Text('TLE')
                .fontSize(10).fontColor(this.c.accent).backgroundColor(this.c.softStrong)
                .borderRadius(UI_RADIUS_CONTROL).height(16).padding({ left: 5, right: 5 })
            }
            if (this.entryTimeShort(entry).length > 0) {
              Text(this.entryTimeShort(entry))
                .fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.accent).maxLines(1)
            }
          }.width('100%')
          if (this.entrySecondary(entry).length > 0) {
            Text(this.entrySecondary(entry))
              .fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }
          if (entry.notes.length > 0) {
            Text(entry.notes).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .onClick(() => { this.onFocusTarget(entry.designation) })
        Stack() {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(18)
            .fontColor([this.c.sub])
        }
        .width(26).height(26)
        .id('obs-records-row-menu-' + index.toString())
        .onClick(() => { this.entryMenuId = this.entryMenuId === entry.entryId ? '' : entry.entryId })
      }.width('100%')
      if (this.entryMenuId === entry.entryId) {
        Row({ space: 6 }) {
          Text(I18n.t('obs_record_replay'))
            .fontSize(11).fontColor(this.c.accent).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 10, right: 10 })
            .id('obs-records-rowmenu-replay-' + index.toString())
            .onClick(() => {
              this.entryMenuId = ''
              this.onReplayEntry(entry, this.currentListId())
            })
          Text(I18n.t('obs_records_edit_title'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 10, right: 10 })
            .id('obs-records-rowmenu-edit-' + index.toString())
            .onClick(() => { this.openEntryEdit(entry) })
          Text(I18n.t('observing_remove'))
            .fontSize(11).fontColor(this.c.errorText).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(28).padding({ left: 10, right: 10 })
            .id('obs-records-rowmenu-delete-' + index.toString())
            .onClick(() => { this.confirmDeleteEntry(entry) })
          Text('').layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').padding({ left: 10, right: 8, top: 7, bottom: 7 })
    .backgroundColor(this.c.bg)
    .border({ width: 1, color: this.c.border })
    .borderRadius(UI_RADIUS_CONTROL)
    .id('obs-records-entry-' + index.toString())
  }

  @Builder
  private listDialog() {
    Column({ space: 10 }) {
      ModalDialogHeader({
        title: this.listDialogMode === 'rename' ? I18n.t('obs_records_rename_list') : I18n.t('obs_records_new_list'),
        onClose: () => { this.listDialogOpen = false }
      })
      TextInput({ text: this.listNameDraft, placeholder: I18n.t('obs_records_list_name') })
        .width('100%').height(40).fontSize(13).fontColor(this.c.text)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(48)
        .onChange((value: string) => { this.listNameDraft = value })
        .id('obs-records-list-name-input')
      TextArea({ text: this.listDescriptionDraft, placeholder: I18n.t('obs_records_list_desc') })
        .width('100%').height(76).fontSize(13).fontColor(this.c.text)
        .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).maxLength(200)
        .onChange((value: string) => { this.listDescriptionDraft = value })
        .id('obs-records-list-desc-input')
      if (this.listError.length > 0) {
        Text(this.listError).fontSize(11).fontColor(this.c.errorText).width('100%')
      }
      Row({ space: 10 }) {
        Button(I18n.t('cancel'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
          .backgroundColor(modalButtonBackground(this.c, 'secondary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-records-list-cancel')
          .onClick(() => { this.listDialogOpen = false })
        Button(I18n.t('obs_plan_save'))
          .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
          .backgroundColor(modalButtonBackground(this.c, 'primary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-records-list-save')
          .onClick(() => { this.submitListDialog() })
      }.width('100%')
    }
    .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_COMPACT, MODAL_CARD_PADDING,
      MODAL_MAX_WIDTH, '', this.c.border))
    .onClick(() => {})
  }

  @Builder
  private shareDialog() {
    Column({ space: 10 }) {
      ModalDialogHeader({
        title: I18n.t('obs_records_share_title'),
        subtitle: this.currentList() !== null ? this.currentList()!.name : '',
        onClose: () => { this.shareOpen = false }
      })
      // 分享图/二维码的主目标：纵向列表填满弹窗中部空白，默认最近观测目标。
      if (this.shareGroups().length > 0) {
        Text(I18n.t('obs_records_share_hero')).fontSize(11).fontColor(this.c.sub).width('100%')
        List({ space: 4 }) {
          ForEach(this.shareGroups(), (group: ObservationShareGroup, index: number) => {
            ListItem() {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(group.displayName)
                    .fontSize(13)
                    .fontColor(this.shareHeroKey === group.key ? this.c.onAccent : this.c.text)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.shareHeroMeta(group))
                    .fontSize(10)
                    .fontColor(this.shareHeroKey === group.key ? this.c.onAccent : this.c.sub)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (this.entryTimeShort(group.latest).length > 0) {
                  Text(this.entryTimeShort(group.latest))
                    .fontSize(10)
                    .fontColor(this.shareHeroKey === group.key ? this.c.onAccent : this.c.accent)
                    .maxLines(1)
                }
                if (this.shareHeroKey === group.key) {
                  Text('✓')
                    .fontSize(13)
                    .fontColor(this.c.onAccent)
                }
              }
              .width('100%')
              .height(this.shareHeroRowHeight())
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .backgroundColor(this.shareHeroKey === group.key ? this.c.accent : this.c.bg)
              .border({
                width: 1,
                color: this.shareHeroKey === group.key ? this.c.accent : this.c.border
              })
              .borderRadius(UI_RADIUS_CONTROL)
              .onClick(() => { this.shareHeroKey = group.key })
              .id('obs-records-share-hero-' + index.toString())
            }
          }, (group: ObservationShareGroup) => group.key)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const height = Number(newArea.height)
          if (Number.isFinite(height) && height > 0 &&
            Math.abs(height - this.shareHeroListHeight) > 1) {
            this.shareHeroListHeight = height
          }
        })
      }
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(I18n.t('obs_records_share_embed')).fontSize(13).fontColor(this.c.text).width('100%')
          // 开启时说明 .ol 会写入图片、可从图片离线导入；关闭时明确不嵌入列表。
          Text(I18n.t(this.shareEmbedFull
            ? 'obs_records_share_embed_hint' : 'obs_records_share_embed_off_hint'))
            .fontSize(10).fontColor(this.c.sub).width('100%')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.shareEmbedFull })
          .id('obs-records-share-embed')
          .onChange((isOn: boolean) => { this.shareEmbedFull = isOn })
      }.width('100%')
      Text(I18n.t('obs_records_share_privacy'))
        .fontSize(10).fontColor(this.c.sub).width('100%')
      Row({ space: 8 }) {
        Button(I18n.t('cancel'))
          .fontSize(12).fontColor(modalButtonTextColor(this.c, 'secondary'))
          .backgroundColor(modalButtonBackground(this.c, 'secondary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-records-share-cancel')
          .onClick(() => { this.shareOpen = false })
        Button(I18n.t('obs_records_share_save'))
          .fontSize(12).fontColor(modalButtonTextColor(this.c, 'secondary'))
          .backgroundColor(modalButtonBackground(this.c, 'secondary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-records-share-save')
          .onClick(() => {
            const listId = this.currentListId()
            this.shareOpen = false
            this.onShare(listId, this.shareEmbedFull, true, this.shareHeroKey)
          })
        Button(I18n.t('obs_records_share'))
          .fontSize(12).fontColor(modalButtonTextColor(this.c, 'primary'))
          .backgroundColor(modalButtonBackground(this.c, 'primary'))
          .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
          .id('obs-records-share-confirm')
          .onClick(() => {
            const listId = this.currentListId()
            this.shareOpen = false
            this.onShare(listId, this.shareEmbedFull, false, this.shareHeroKey)
          })
      }.width('100%')
    }
    .attributeModifier(new ModalCardModifier(this.c.isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING,
      MODAL_MAX_WIDTH, MODAL_HEIGHT_FORM, this.c.border))
    .onClick(() => {})
  }

  @Builder
  private editorCover() {
    Stack({ alignContent: Alignment.Center }) {
      ModalScrim({
        onDismiss: () => {
          this.listDialogOpen = false
          this.shareOpen = false
        }
      })
      if (this.listDialogOpen) this.listDialog()
      else if (this.shareOpen) this.shareDialog()
    }.width('100%').height('100%')
  }

  build() {
    Column({ space: 8 }) {
      this.listHeader()
      if (this.logStore.error.length > 0) {
        Text(this.logStore.error).fontSize(11).fontColor(this.c.errorText).width('100%').padding({ left: 6, right: 6 })
      } else if (this.logStore.newestFirst().length === 0) {
        Column({ space: 8 }) {
          Text(I18n.t('obs_records_empty')).fontSize(panelFontSize(13, this.readableUi))
            .fontColor(this.c.sub).width('100%').textAlign(TextAlign.Center)
          Button(I18n.t('obs_records_record_current'))
            .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_CONTROL).height(32).padding({ left: 12, right: 12 })
            .id('obs-records-empty-record')
            .onClick(() => { this.openRecord() })
        }.width('100%').padding({ top: 20, bottom: 20 })
      } else {
        // key 带地点名：历史“当前位置”被回填为具体地点后，即使 entryId/顺序不变，
        // ArkUI 也会重建该行，而不是复用旧 key 的文本。
        ForEach(this.logStore.newestFirst(), (entry: ObservationLogEntry, index: number) => {
          this.entryCard(entry, index)
        }, (entry: ObservationLogEntry, index: number) =>
          entry.entryId + '/' + index.toString() + '/' + observationPlanEntryLocationName(entry))
      }
    }.width('100%').padding({ left: 4, right: 4 })
    .bindContentCover(this.listDialogOpen || this.shareOpen, this.editorCover, {
      onDisappear: () => {
        this.listDialogOpen = false
        this.shareOpen = false
      }
    })
  }
}
