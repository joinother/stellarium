import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 记录草稿生命周期：打开记录页选中目标并立即追加条目，保存更新/搬移，取消删除并回滚计划目标。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')
const plain = (source) => stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, '')
  .replace(/^@Observed\r?\n/gm, ''))

const combined = [
  'common/derive/observingPlan.ets',
  'state/ObservationPlanStore.ets',
  'state/ObservationLogStore.ets',
  'capability/ObservingPlannerController.ets'
].map((file) => plain(read(file))).join('\n')
const m = await import('data:text/javascript,' + encodeURIComponent(combined))

function draftEntry(overrides = {}) {
  return {
    entryId: 'draft-1', designation: 'M 42', name: 'Orion Nebula', nameI18n: '猎户座大星云',
    type: 'Nebula', objtype: '星云', ra: '5h35m17.3s', dec: '-5°23\'28"', magnitude: '4.0',
    constellation: 'Ori', jd: 2461385.1,
    location: '北滘镇\t\t\tX\t0\t22.9N\t113.2E\t0\t0.00005\tAsia/Shanghai\tEarth\t',
    landscapeID: 'guereins', fov: 6, isVisibleMarker: true, notes: '', timeMode: 'live',
    observedJd: 2461385.1, observedAt: 1780000000000, locationName: '北滘镇', planet: 'Earth',
    timeZone: 'Asia/Shanghai', localTime: '2026-12-10 22:00',
    ...overrides
  }
}

function stateResponse() {
  return {
    ok: true, activePlanId: 'p1', plans: [], defaultListId: 'l1',
    lists: [{ id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 0 }],
    activeList: { id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 0, entries: [] },
    entryCount: 0
  }
}

function makePort(options = {}) {
  const calls = []
  const found = options.found !== false
  let appendCount = 0
  const port = {
    calls,
    request(name, payload = '') {
      calls.push({ name, payload })
      if (name === 'getObservingPlannerState') return stateResponse()
      if (name === 'appendObservationEntry') {
        const parsed = JSON.parse(payload)
        appendCount += 1
        return {
          ok: true, listId: parsed.listId, entry: draftEntry({ entryId: 'draft-' + appendCount.toString() }),
          planTargetAdded: options.planTargetAdded === true
        }
      }
      if (name === 'updateObservationEntry' || name === 'deleteObservationEntry' ||
        name === 'removePlanTarget') {
        return { ok: true }
      }
      return { ok: true }
    },
    requestWhenReady(name, payload, onOk) {
      onOk(port.request(name, payload))
    },
    requestInteractive(name, payload, onOk) {
      calls.push({ name, payload })
      onOk({ ok: true, found: found })
    },
    requestLongRunning() {},
    fire() {}
  }
  return port
}

function makeController(port, hooks = {}) {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, {
    ensureObservingPanel: () => {},
    flashHint: () => {},
    recordUnavailable: () => { hooks.unavailable = (hooks.unavailable ?? 0) + 1 }
  })
  return controller
}

test('beginRecord selects the target, appends immediately and returns the captured draft', () => {
  const port = makePort()
  const controller = makeController(port)
  let draft = null
  const accepted = controller.beginRecord(
    { designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1',
    (value) => { draft = value })
  assert.equal(accepted, true)
  const select = port.calls.find((call) => call.name === 'searchObject')
  assert.ok(select, 'must select the target on the sky map')
  assert.equal(select.payload, 'M 42|selectOnly')
  const append = port.calls.find((call) => call.name === 'appendObservationEntry')
  assert.ok(append, 'must append the draft on open')
  const payload = JSON.parse(append.payload)
  assert.equal(payload.listId, 'l1')
  assert.equal(payload.addToPlan, true)
  assert.equal(payload.target.designation, 'M 42')
  // 采集时刻由 C++ 在打开时写入，不用保存时刻覆盖。
  assert.equal(payload.jd, undefined)
  assert.equal(draft.entry.entryId, 'draft-1')
  assert.equal(draft.entry.localTime, '2026-12-10 22:00')
  assert.equal(controller.hasPendingRecord(), true)
})

test('beginRecord aborts when the target cannot be selected and has no manual coordinates', () => {
  const port = makePort({ found: false })
  const hooks = {}
  const controller = makeController(port, hooks)
  let draft = 'unset'
  const accepted = controller.beginRecord(
    { designation: 'Unknown Object', name: 'Unknown Object', type: 'Nebula' }, 'l1',
    (value) => { draft = value })
  assert.equal(accepted, true)
  assert.equal(draft, null)
  assert.equal(hooks.unavailable, 1)
  assert.equal(port.calls.some((call) => call.name === 'appendObservationEntry'), false)
})

test('beginRecord keeps manual-coordinate targets recordable without a sky selection', () => {
  const port = makePort({ found: false })
  const controller = makeController(port)
  let draft = null
  controller.beginRecord({
    designation: 'Custom Target', name: 'Custom Target', type: 'CustomObject',
    hasManualCoords: true, raHours: 5.5, decDegrees: 22
  }, 'l1', (value) => { draft = value })
  assert.ok(draft)
  const append = port.calls.find((call) => call.name === 'appendObservationEntry')
  const payload = JSON.parse(append.payload)
  assert.equal(payload.target.hasManualCoords, true)
})

test('commitRecord updates the draft in place when the list is unchanged', () => {
  const port = makePort()
  const controller = makeController(port)
  controller.beginRecord({ designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1', () => {})
  let committed = false
  const accepted = controller.commitRecord('l1', '4.1', '清晰', () => { committed = true })
  assert.equal(accepted, true)
  const update = port.calls.find((call) => call.name === 'updateObservationEntry')
  assert.ok(update)
  const payload = JSON.parse(update.payload)
  assert.equal(payload.listId, 'l1')
  assert.equal(payload.entryId, 'draft-1')
  assert.equal(payload.magnitude, '4.1')
  assert.equal(payload.notes, '清晰')
  assert.equal(committed, true)
  assert.equal(controller.hasPendingRecord(), false)
})

test('commitRecord moves the captured draft to another list without recapturing', () => {
  const port = makePort()
  const controller = makeController(port)
  controller.beginRecord({ designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1', () => {})
  let committed = false
  assert.equal(controller.commitRecord('l2', '4.1', '换列表', () => { committed = true }), true)
  const appends = port.calls.filter((call) => call.name === 'appendObservationEntry')
  assert.equal(appends.length, 2)
  const move = JSON.parse(appends[1].payload)
  assert.equal(move.listId, 'l2')
  assert.equal(move.jd, 2461385.1)
  assert.equal(move.locationLine, draftEntry().location)
  assert.equal(move.timeMode, 'live')
  assert.equal(move.target.ra, '5h35m17.3s')
  assert.equal(move.target.dec, '-5°23\'28"')
  assert.equal(move.notes, '换列表')
  const remove = port.calls.find((call) => call.name === 'deleteObservationEntry')
  assert.ok(remove)
  assert.equal(JSON.parse(remove.payload).listId, 'l1')
  assert.equal(committed, true)
})

test('cancelRecord deletes the draft and rolls back an auto-added plan target', () => {
  const port = makePort({ planTargetAdded: true })
  const controller = makeController(port)
  controller.beginRecord({ designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1', () => {})
  assert.equal(controller.cancelRecord(), true)
  const removeEntry = port.calls.find((call) => call.name === 'deleteObservationEntry')
  assert.ok(removeEntry)
  assert.equal(JSON.parse(removeEntry.payload).entryId, 'draft-1')
  const removeTarget = port.calls.find((call) => call.name === 'removePlanTarget')
  assert.ok(removeTarget, 'auto-added plan target must be rolled back')
  assert.equal(JSON.parse(removeTarget.payload).targetKey, 'nebula|m 42')
  assert.equal(controller.hasPendingRecord(), false)
})

test('cancelRecord without an auto-added target only deletes the entry', () => {
  const port = makePort()
  const controller = makeController(port)
  controller.beginRecord({ designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1', () => {})
  assert.equal(controller.cancelRecord(), true)
  assert.ok(port.calls.some((call) => call.name === 'deleteObservationEntry'))
  assert.equal(port.calls.some((call) => call.name === 'removePlanTarget'), false)
})

test('beginRecord cleans up an unconsumed pending draft before starting a new one', () => {
  const port = makePort()
  const controller = makeController(port)
  controller.beginRecord({ designation: 'M 42', name: 'Orion Nebula', type: 'Nebula' }, 'l1', () => {})
  let second = null
  controller.beginRecord({ designation: 'M 31', name: 'Andromeda Galaxy', type: 'Nebula' }, 'l1',
    (value) => { second = value })
  const deletes = port.calls.filter((call) => call.name === 'deleteObservationEntry')
  assert.equal(deletes.length, 1, 'old pending draft must be deleted')
  assert.equal(JSON.parse(deletes[0].payload).entryId, 'draft-1')
  assert.ok(second)
  assert.equal(second.entry.entryId, 'draft-2')
  assert.equal(controller.hasPendingRecord(), true)
})
