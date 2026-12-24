import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')

test('observing panel exposes plan tab and passes both planner stores', () => {
  const panel = read('panels/panels/ObservingPanel.ets')
  assert.match(panel, /import \{ ObservingPlanTab \}/)
  assert.match(panel, /@ObjectLink observationPlanStore: ObservationPlanStore/)
  assert.match(panel, /@ObjectLink observationLogStore: ObservationLogStore/)
  assert.match(panel, /id\('obs-tab-plan'\)/)
  for (const id of ['obs-tab-plan', 'obs-tab-records', 'obs-tab-tonight']) {
    assert.ok(panel.includes(`.id('${id}')`), `missing tab anchor ${id}`)
  }
  // 顶部页签采用与食凌现象一致的分段胶囊样式。
  assert.match(panel, /UI_OPTION_ANIMATION_MS/)
  assert.match(panel, /\.padding\(3\)\.backgroundColor\(this\.c\.soft\)\.borderRadius\(UI_RADIUS_CONTROL\)/)
  assert.match(panel, /animation\(\{ duration: UI_OPTION_ANIMATION_MS, curve: Curve\.EaseOut \}\)/)
  assert.match(panel, /constraintSize\(\{ minHeight: 34 \}\)/)
  assert.match(panel, /activeTab === 'plan'/)
  assert.match(panel, /ObservingPlanTab\(\{/)
  const host = read('pages/MainWindowNativeNode.ets')
  assert.match(host, /this\.observingPlannerCtl\(\)\.load\(\)/)
  assert.match(panel, /@StorageLink\('stellariumObservingTab'\) private activeTab: string = 'plan'/)
  // 记录与编辑共用一个 sheet 和表单实例。
  assert.match(panel, /import \{ ObservingRecordForm \}/)
  assert.match(panel, /private recordForm\(\)/)
  assert.match(panel, /private editForm\(\)/)
  assert.match(panel, /private recordSheet\(\)/)
  assert.match(panel, /bindSheet\(this\.recordDraft !== undefined \|\| this\.editEntry !== undefined/)
  assert.match(panel, /keyboardAvoidMode: SheetKeyboardAvoidMode\.RESIZE_ONLY/)
  assert.match(host, /observationPlanStore: this\.observationPlanStore/)
  assert.match(host, /observationLogStore: this\.observationLogStore/)
})

test('plan tab covers filters, target cards, record, edit and history anchors', () => {
  const tab = read('panels/observing/ObservingPlanTab.ets')
  for (const id of [
    'obs-plan-new', 'obs-plan-menu', 'obs-plan-menu-rename', 'obs-plan-menu-delete',
    'obs-plan-empty-search', 'obs-plan-empty-tonight',
    'obs-plan-name-input', 'obs-plan-description-input',
    'obs-plan-dialog-save', 'obs-plan-dialog-cancel',
    'obs-plan-date-input', 'obs-plan-notes-input',
    'obs-plan-edit-save', 'obs-plan-edit-cancel',
    'obs-plan-history-close'
  ]) {
    assert.ok(tab.includes(`.id('${id}')`), `missing anchor ${id}`)
  }
  assert.match(tab, /obs-plan-filter-/)
  assert.match(tab, /obs-plan-rowmenu-history-/)
  assert.match(tab, /obs-plan-rowmenu-edit-/)
  assert.match(tab, /obs-plan-rowmenu-remove-/)
  assert.match(tab, /obs-plan-record-/)
  // 目标卡片：标题独占一行并允许多行；已观测/未观测 tag 移到第二行类型·星等右侧。
  const card = tab.slice(tab.indexOf('private targetCard('), tab.indexOf('private emptyState('))
  assert.ok(card.length > 0)
  assert.match(card, /Text\(this\.targetName\(target\)\)[\s\S]*?\.maxLines\(3\)/)
  const titleAt = card.indexOf('Text(this.targetName(target))')
  const metaAt = card.indexOf('Text(this.targetMeta(target))')
  const badgeAt = card.indexOf('Text(this.observedBadge(target))')
  assert.ok(titleAt >= 0 && metaAt > titleAt && badgeAt > metaAt)
  assert.ok(!card.slice(titleAt, metaAt).includes('observedBadge'))
  assert.match(card, /Text\(this\.targetMeta\(target\)\)[\s\S]*?\.layoutWeight\(1\)/)
  assert.match(card, /this\.c\.accentSoft : this\.c\.softStrong/)
  assert.match(card, /borderRadius\(UI_RADIUS_TAG\)/)
  // 目标编辑弹窗备注区弹性使用弹窗剩余高度，不再是固定 88vp。
  const editDialog = tab.slice(tab.indexOf('private targetEditDialog('), tab.indexOf('private priorityChip('))
  assert.match(editDialog, /TextArea\(\{ text: this\.editNotes[\s\S]*?\.constraintSize\(\{ minHeight: 88 \}\)[\s\S]*?\.layoutWeight\(1\)/)
  assert.match(editDialog, /padding\(\{ left: 12, right: 12, top: 10, bottom: 10 \}\)/)
  assert.match(editDialog, /obs-plan-notes-input/)
  const panel = read('panels/panels/ObservingPanel.ets')
  const form = read('panels/observing/ObservingRecordForm.ets')
  for (const id of ['obs-record-magnitude', 'obs-record-notes', 'obs-record-save',
    'obs-record-cancel', 'obs-record-add-tle', 'obs-records-edit-magnitude', 'obs-records-edit-notes',
    'obs-records-edit-save', 'obs-records-edit-cancel']) {
    assert.ok(form.includes(`.id('${id}')`), `missing record form anchor ${id}`)
  }
  assert.match(form, /obs_record_time_on_save/)
  assert.match(form, /obs_record_field_coords/)
  assert.match(form, /sheetMode/)
  // 表单内容不足一屏时顶对齐；键盘状态由宿主统一监听后下发，sheet 重建也不丢。
  assert.match(form, /\.align\(Alignment\.Top\)/)
  assert.match(form, /@StorageLink\('stellariumKeyboardOpen'\)/)
  assert.match(form, /@Watch\('onKeyboardOpenChanged'\)/)
  assert.match(form, /private sheetBottomPadding\(\): number/)
  assert.match(form, /return 88/)
  // 备注只能有一个节点，不能在键盘状态间切换 builder 分支；压缩时靠 Blank 把备注顶到按钮行。
  assert.doesNotMatch(form, /if \(this\.keyboardOpen\)/)
  assert.match(form, /Blank\(\)\.layoutWeight\(this\.compactLayout\(\)/)
  assert.match(form, /\.layoutWeight\(this\.compactLayout\(\) \? 0 : 1\)/)
  // 星等使用数字小键盘，负号由 ± 切换后与绝对值合成。
  assert.match(form, /\.type\(InputType\.NUMBER_DECIMAL\)/)
  assert.match(form, /signedMagnitudeInput/)
  assert.match(form, /magnitudeSignButton/)
  assert.match(form, /\.id\(anchor\)/)
  assert.match(form, /obs-record-magnitude-sign/)
  assert.match(form, /obs-records-edit-magnitude-sign/)
  // 人造卫星记录可在备注中追加当前 TLE。
  assert.match(form, /targetIsSatellite/)
  assert.match(form, /onRequestTle/)
  assert.match(form, /private requestTle\(\): void/)
  assert.match(form, /obs_record_tle_label/)
  assert.match(panel, /isSatelliteTarget/)
  assert.match(panel, /targetIsSatellite:/)
  const host = read('pages/MainWindowNativeNode.ets')
  const planner = read('capability/ObservingPlannerController.ets')
  assert.match(host, /private requestObservationTle\(/)
  assert.match(host, /fetchTle\(target, onDone, true\)/)
  assert.match(planner, /rawTleLine1/)
  assert.match(planner, /rawTleLine2/)
  assert.match(planner, /tleLine1/)
  assert.match(planner, /tleLine2/)
  assert.match(host, /onRequestTle: \(target: string, onDone/)
  assert.match(host, /this\.softKeyboardPort\.watch\(/)
  assert.match(read('bridge/ohos/SoftKeyboardPort.ets'), /keyboardHeightChange/)
  assert.match(host, /AppStorage\.setOrCreate\('stellariumKeyboardOpen', height > 0\)/)
  assert.doesNotMatch(tab, /ObservingRecordForm\(\{/)
  assert.match(tab, /onBeginRecord\(this\.targetInputOf\(target\)/)
  assert.match(tab, /onClick\(\(\) => \{ this\.onFocusTarget\(target\.designation\) \}\)/)
  assert.doesNotMatch(tab, /bindSheet/)
})

test('detail and tonight entry points add to the active observation plan', () => {
  const host = read('pages/MainWindowNativeNode.ets')
  assert.match(host, /private selectedObservationPlanTarget\(\)/)
  assert.match(host, /this\.observationPlanStore\.target\(key\)/)
  assert.match(host, /this\.observingPlannerCtl\(\)\.removeTarget\(key\)/)
  assert.match(host, /this\.observingPlannerCtl\(\)\.addTarget\(target\)/)
  assert.match(host, /private addWutTargetToObservingList/)
  assert.match(host, /this\.observingPlannerCtl\(\)\.addTarget\(input\)/)
  assert.match(host, /selectedObjectClass/)
  assert.match(host, /selectedObjectType/)
  assert.match(read('common/derive/observingPlan.ets'), /target\.objectType/)
  const actions = read('panels/object/ObjectDetailActionsTab.ets')
  assert.match(actions, /id\('obj-add-plan'\)/)
  assert.match(actions, /id\('obj-record-observation'\)/)
  assert.match(actions, /onRecordObserving/)
  assert.match(host, /onRecordObserving: \(\) => \{ this\.recordSelectedObservation\(\) \}/)
})

test('records tab replaces the legacy list page with list/entry management anchors', () => {
  const panel = read('panels/panels/ObservingPanel.ets')
  assert.match(panel, /import \{ ObservingRecordsTab \}/)
  assert.match(panel, /ObservationsRecordsTab|ObservingRecordsTab\(\{/)
  assert.match(panel, /obs-tab-records/)
  assert.doesNotMatch(panel, /obs-tab-list/)
  assert.doesNotMatch(panel, /obs-add-target/)
  const tab = read('panels/observing/ObservingRecordsTab.ets')
  for (const id of [
    'obs-records-list-new', 'obs-records-list-menu', 'obs-records-list-rename',
    'obs-records-list-delete', 'obs-records-record-current', 'obs-records-import',
    'obs-records-export', 'obs-records-export-sol', 'obs-records-export-ol',
    'obs-records-list-name-input', 'obs-records-list-desc-input',
    'obs-records-record-current', 'obs-records-import',
    'obs-records-export', 'obs-records-empty-record',
    'obs-records-import-file', 'obs-records-import-image', 'obs-records-share',
    'obs-records-share-embed', 'obs-records-share-cancel', 'obs-records-share-save',
    'obs-records-share-confirm'
  ]) {
    assert.ok(tab.includes(`.id('${id}')`), `missing records anchor ${id}`)
  }
  assert.match(tab, /obs-records-rowmenu-edit-/)
  assert.match(tab, /obs-records-rowmenu-delete-/)
  assert.doesNotMatch(tab, /ObservingRecordForm\(\{/)
  assert.doesNotMatch(tab, /bindSheet/)
  assert.match(tab, /onBeginRecord\(target, this\.currentListId\(\)\)/)
  assert.match(tab, /onOpenEntryEdit\(entry, this\.currentListId\(\)\)/)
  assert.match(tab, /onClick\(\(\) => \{ this\.onFocusTarget\(entry\.designation\) \}\)/)
  assert.match(tab, /onShare: \(listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string\)/)
  assert.match(tab, /obs-records-share-hero-/)
  assert.match(tab, /this\.openShareDialog\(\)/)
  assert.match(tab, /this\.onShare\(listId, this\.shareEmbedFull, true, this\.shareHeroKey\)/)
  assert.match(tab, /onImportImage/)
  const planner = read('capability/ObservingPlannerController.ets')
  assert.match(planner, /entriesFor\(listId: string/)
  const share = read('capability/ObservingShareController.ets')
  assert.match(share, /renderObservationShare\(source: ObservationShareSource/)
  assert.match(share, /stellarium-observing/)
  const importCtl = read('capability/ObservingImportController.ets')
  assert.match(importCtl, /pickPngText\('stellarium-observing'\)/)
  const host = read('pages/MainWindowNativeNode.ets')
  assert.match(host, /private shareObservationRecords/)
  assert.match(host, /this\.observingShareCtl\(\)\.shareList\(listId, embedFull, saveOnly, heroKey\)/)
  assert.match(host, /observationShareQrDocument\(uri/)
  assert.match(host, /private importObservationRecords/)
  assert.match(host, /private exportObservationRecords/)
})

test('shared app-link import offers observation records or plan', () => {
  const host = read('pages/MainWindowNativeNode.ets')
  const importCtl = read('capability/ObservingImportController.ets')
  assert.match(host, /private promptSharedObservationImport\(/)
  assert.match(importCtl, /applySharedImport\(document: string, mode: string\)/)
  assert.match(host, /value: I18n\.t\('obs_tab_records'\)/)
  assert.match(host, /value: I18n\.t\('obs_tab_plan'\)/)
  assert.match(host, /applySharedImport\(document, 'plan'\)/)
  assert.match(importCtl, /obs_plan_import_done/)
  assert.match(importCtl, /importContent\(document, mode, 'append'/)
})

test('planner writes retry through the bridge and refresh with a unique snapshot', () => {
  const controller = read('capability/ObservingPlannerController.ets')
  assert.match(controller, /requestWhenReady/)
  assert.match(controller, /nonce: sequence/)
  assert.match(controller, /recordObservation\(input: ObservationRecordInput.*\): boolean/)
  assert.match(controller, /beginRecord\(target: ObservationPlanTargetInput/)
  assert.match(controller, /commitRecord\(listId: string/)
  assert.match(controller, /cancelRecord\(onDone\?: \(\) => void\)/)
  assert.match(controller, /searchObject/)
})
