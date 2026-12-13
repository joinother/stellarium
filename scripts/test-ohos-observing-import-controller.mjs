import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 观测导入控制器：端口/planner/对话框全部用 fake，验证文件与分享图选择、
// 策略回包、共享码导入模式与旧 Preferences 迁移的分派。
const root = new URL('../', import.meta.url)
const source = readFileSync(new URL(
  'harmonyos/ets-source/capability/ObservingImportController.ets', root), 'utf8')
const plain = stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, ''))
const m = await import('data:text/javascript,' + encodeURIComponent(
  "const I18n = { t: (key) => key, format: (key) => key };\n" + plain))

function harness(overrides = {}) {
  const events = []
  const hints = []
  const strategies = []
  const shared = []
  const tabs = []
  const migrated = []
  let exportedCallback = null
  const planner = {
    importContent(content, mode, strategy, onDone) {
      events.push(['import', content, mode, strategy])
      onDone(overrides.importResponse !== undefined ? overrides.importResponse
        : { ok: true, importedEntries: 2, planTargetsAdded: 3 })
    },
    migrateLegacy(json, onDone) {
      events.push(['migrate', json])
      onDone(overrides.migrationResponse !== undefined ? overrides.migrationResponse
        : { ok: true, migrated: true, planTargetsAdded: 1, entriesAdded: 2 })
    },
    loadEntries(listId) { events.push(['load', listId]) }
  }
  const port = {
    pickJsonFile: async () => overrides.file !== undefined
      ? overrides.file : { cancelled: false, path: '/tmp/a.sol' },
    readTextFile: () => overrides.fileText !== undefined ? overrides.fileText : 'SOL',
    pickPngText: async () => overrides.image !== undefined
      ? overrides.image : { status: 'ok', text: 'PNG-SOL' },
    readLegacyObservingJson: async () => overrides.legacy !== undefined ? overrides.legacy : 'LEGACY'
  }
  const controller = new m.ObservingImportController()
  controller.attach(port, planner, {
    flashHint: (text) => hints.push(text),
    showImportStrategy: (content) => strategies.push(content),
    showSharedImportMode: (document) => shared.push(document),
    selectObservingTab: (tab) => tabs.push(tab),
    onLegacyMigrated: (response) => migrated.push(response)
  })
  return { controller, events, hints, strategies, shared, tabs, migrated, setExportCallback: (cb) => { exportedCallback = cb } }
}

test('file import reads the picked file and asks for a strategy', async () => {
  const h = harness()
  h.controller.importFile()
  await new Promise((resolve) => setTimeout(resolve, 0))
  assert.deepEqual(h.strategies, ['SOL'])
  assert.deepEqual(h.hints, [])
})

test('image import maps missing and failed statuses to hints', async () => {
  const missing = harness({ image: { status: 'missing', text: '' } })
  missing.controller.importImage()
  await new Promise((resolve) => setTimeout(resolve, 0))
  assert.deepEqual(missing.hints, ['obs_records_import_image_missing'])
  assert.deepEqual(missing.strategies, [])

  const ok = harness({ image: { status: 'ok', text: 'PNG-SOL' } })
  ok.controller.importImage()
  await new Promise((resolve) => setTimeout(resolve, 0))
  assert.deepEqual(ok.strategies, ['PNG-SOL'])
})

test('legacy migration reports the response and reloads entries', async () => {
  const h = harness()
  h.controller.migrateLegacy()
  await new Promise((resolve) => setTimeout(resolve, 0))
  assert.deepEqual(h.events[0], ['migrate', 'LEGACY'])
  assert.equal(h.migrated.length, 1)
  assert.deepEqual(h.events.at(-1), ['load', ''])
})

test('strategy import reports count and ignores a null response', () => {
  const h = harness()
  h.controller.applyImport('SOL', 'append')
  assert.deepEqual(h.events[0], ['import', 'SOL', 'logs', 'append'])
  assert.ok(h.hints.includes('obs_records_import_done'))
  assert.deepEqual(h.events.at(-1), ['load', ''])

  const failed = harness({ importResponse: null })
  failed.controller.applyImport('SOL', 'copy')
  assert.deepEqual(failed.hints, ['obs_record_save_failed'])
})

test('shared import selects the plan or records tab by mode', () => {
  const plan = harness()
  plan.controller.applySharedImport('DOC', 'plan')
  assert.deepEqual(plan.tabs, ['plan'])
  assert.ok(plan.hints.includes('obs_plan_import_done'))

  const records = harness()
  records.controller.applySharedImport('DOC', 'logs')
  assert.deepEqual(records.tabs, ['records'])
  assert.ok(records.hints.includes('obs_records_import_done'))
})
