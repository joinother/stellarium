import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 观测计划/记录 store + 控制器的宿主测试：命令口用 fake，验证快照落地、
// 记录观测后的刷新、导出内容传递与旧数据迁移命令载荷。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')
const plain = (source) => stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, '')
  .replace(/^@Observed\r?\n/gm, ''))

const combined = [
  'common/derive/observingPlan.ets',
  'common/derive/observationInput.ets',
  'state/ObservationPlanStore.ets',
  'state/ObservationLogStore.ets',
  'capability/ObservingPlannerController.ets'
].map((file) => plain(read(file))).join('\n')
const m = await import('data:text/javascript,' + encodeURIComponent(
  "const I18n = { t: (key) => key === 'm_current_location' ? '当前位置' : key };\n" + combined))

function entry(overrides = {}) {
  return {
    entryId: 'e1', designation: 'HIP 32349', name: 'Sirius', nameI18n: '天狼',
    type: 'Star', objtype: '双星', ra: '6h45m09.1s', dec: '-16°43\'25"', magnitude: '-1.46',
    constellation: 'CMa', jd: 2461383.155495706,
    location: 'A\t\t\tX\t0\t22.9N\t113.2E\t0\t0.00005\tUTC\tEarth\t',
    landscapeID: 'zero', fov: 60, isVisibleMarker: true, notes: 'first', timeMode: 'simulated',
    observedJd: 2461383.155495706, observedAt: 1780000000000, locationName: 'A', planet: 'Earth',
    ...overrides
  }
}

function planTarget(overrides = {}) {
  return {
    targetKey: 'star|hip 32349', designation: 'HIP 32349', name: 'Sirius', nameI18n: '天狼',
    type: 'Star', objtype: '双星', catalogId: 'HIP 32349', magnitude: -1.46, constellation: 'CMa',
    raHours: 0, decDegrees: 0, hasManualCoords: false, priority: 'high', plannedDate: '',
    notes: '', addedAt: 1,
    summary: {
      observed: true, observationCount: 2, latestJd: 2461383.155495706,
      latestLocationLine: 'A', latestMagnitude: '-1.46', latestNotes: 'first',
      latestEntryId: 'e1', latestListId: 'l1', latestListName: '我的观测记录'
    },
    ...overrides
  }
}

function stateResponse(overrides = {}) {
  return {
    ok: true, activePlanId: 'p1',
    plans: [{ id: 'p1', name: '测试计划', description: '', creationDate: '', lastEdit: '', targets: [planTarget()] }],
    defaultListId: 'l1',
    lists: [{ id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 2 }],
    activeList: {
      id: 'l1', name: '我的观测记录', description: '', creationDate: '', lastEdit: '', sorting: '', entryCount: 2,
      entries: [entry(), entry({ entryId: 'e2', jd: 2461384.0, notes: 'second' })]
    },
    entryCount: 2,
    ...overrides
  }
}

function makePort(overrides = {}) {
  const calls = []
  const port = {
    calls,
    request(name, payload = '') {
      calls.push({ name, payload })
      if (name === 'getObservingPlannerState') return stateResponse()
      if (name === 'getObservationPlans') {
        return { ok: true, activePlanId: 'p1', plans: stateResponse().plans }
      }
      if (name === 'getObservationLists') {
        return { ok: true, defaultListId: 'l1', lists: stateResponse().lists }
      }
      if (name === 'getObservationEntries') {
        return { ok: true, list: overrides.entries !== undefined
          ? { ...stateResponse().activeList, entries: overrides.entries } : stateResponse().activeList }
      }
      if (name === 'createObservationPlan') {
        return { ok: true, plan: stateResponse().plans[0], activePlanId: 'p1', plans: stateResponse().plans }
      }
      if (name === 'deleteObservationPlan' || name === 'setActiveObservationPlan') {
        return { ok: true, activePlanId: 'p1' }
      }
      if (name === 'appendObservationEntry') {
        return { ok: true, listId: 'l1', entry: entry(), summary: planTarget().summary, planTargetAdded: false }
      }
      if (name === 'exportObservationList') {
        return { ok: true, format: 'sol', fileName: '我的观测记录.sol', content: '{"observingLists":{}}' }
      }
      if (name === 'importObservations') {
        return { ok: true, mode: 'logs', strategy: 'append', importedLists: 1, importedEntries: 2 }
      }
      if (name === 'migrateLegacyObservingRecords') {
        return { ok: true, migrated: true, planTargetsAdded: 1, entriesAdded: 2 }
      }
      return { ok: true }
    },
    requestWhenReady(name, payload, onOk) {
      onOk(port.request(name, payload))
    },
    requestInteractive() {},
    requestLongRunning() {},
    fire() {}
  }
  return port
}

test('stores absorb the planner snapshot and derive active plan status', () => {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  plans.applyState(stateResponse())
  logs.applyState(stateResponse())
  assert.equal(plans.loaded, true)
  assert.equal(plans.activePlan().name, '测试计划')
  assert.equal(plans.activeTargets().length, 1)
  assert.equal(plans.observedCount(), 1)
  assert.equal(plans.summaryOf('star|hip 32349').observationCount, 2)
  assert.equal(logs.entries.length, 2)
  assert.equal(logs.entryCount(), 2)
  assert.equal(logs.newestFirst()[0].entryId, 'e2')
})

test('controller loads state, records an observation and reloads summaries', () => {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const port = makePort()
  const hints = []
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, {
    ensureObservingPanel: () => {},
    flashHint: (text) => hints.push(text)
  })

  assert.equal(controller.load(), true)
  assert.equal(plans.activePlanId, 'p1')
  assert.equal(logs.defaultListId, 'l1')

  const accepted = controller.recordObservation({
    listId: 'l1',
    target: { designation: 'HIP 32349', name: 'Sirius', type: 'Star' },
    notes: 'third',
    addToPlan: true
  })
  assert.equal(accepted, true, JSON.stringify(port.calls))
  const appendCall = port.calls.find((call) => call.name === 'appendObservationEntry')
  assert.ok(appendCall)
  const payload = JSON.parse(appendCall.payload)
  assert.equal(payload.target.designation, 'HIP 32349')
  assert.equal(payload.notes, 'third')
  assert.equal(payload.addToPlan, true)
  assert.equal(port.calls.filter((call) => call.name === 'getObservingPlannerState').length >= 2, true)
})

test('plan helpers normalize identity, location line and JD text', () => {
  assert.equal(m.observationPlanTargetKey('Star', ' HIP 32349 '), 'star|hip 32349')
  assert.equal(m.observationPlanLocationName('N22.9, E113.2\t\t\tX\t0'), 'N22.9, E113.2')
  assert.equal(m.observationPlanJdText(0), '')
  assert.match(m.observationPlanJdText(2461383.155495706), /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/)
})

test('plan helpers parse StelLocation coordinate fields', () => {
  const line = '当前位置\t\t\tX\t0\t22.578781N\t113.205780E\t43\t0.0066\tAsia/Shanghai\tEarth\t'
  assert.equal(m.observationEntryCoordinate(line, 5, 'N', 'S'), 22.578781)
  assert.equal(m.observationEntryCoordinate(line, 6, 'E', 'W'), 113.205780)
  const west = 'A\t\t\tX\t0\t22.9S\t113.2W\t0\t0\tUTC\tEarth\t'
  assert.equal(m.observationEntryCoordinate(west, 5, 'N', 'S'), -22.9)
  assert.equal(m.observationEntryCoordinate(west, 6, 'E', 'W'), -113.2)
  assert.ok(Number.isNaN(m.observationEntryCoordinate('A', 5, 'N', 'S')))
})

test('controller backfills generic locations once and preserves the other fields', async () => {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const generic = entry({
    location: '当前位置\t\t\tX\t18960\t22.578781N\t114.096230E\t43\t0.0066\tAsia/Shanghai\tEarth\t',
    locationName: '当前位置'
  })
  const port = makePort({ entries: [generic] })
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, {
    ensureObservingPanel: () => {},
    flashHint: () => {},
    resolveObservationLocation: () => '清水河街道'
  })
  assert.equal(controller.loadEntries('l1'), true)
  await new Promise((resolve) => setTimeout(resolve, 10))
  const updates = port.calls.filter((call) => call.name === 'updateObservationEntry')
  assert.equal(updates.length, 1)
  const payload = JSON.parse(updates[0].payload)
  assert.equal(payload.entryId, generic.entryId)
  const fields = payload.locationLine.split('\t')
  assert.equal(fields[0], '清水河街道')
  assert.equal(fields[5], '22.578781N')
  assert.equal(fields[6], '114.096230E')
})

test('maps selected objects and WUT targets to plan inputs', () => {
  const label = (type) => 'zh:' + type
  const selected = m.observationPlanTargetFromSelection({
    objectClass: 'Nebula', selectedType: '星系', selectedObjectType: 'galaxy',
    catalogId: 'M 100', englishName: 'Blowdryer Galaxy', name: '吹风机星系',
    magnitude: '9.40', constellation: '后发座'
  }, label)
  assert.equal(selected.designation, 'M 100')
  assert.equal(selected.type, 'Nebula')
  assert.equal(selected.objtype, '星系')
  assert.equal(selected.magnitude, 9.4)
  assert.equal(m.observationPlanTargetFromSelection({
    objectClass: 'Planet', selectedType: '行星', selectedObjectType: 'planet',
    catalogId: 'Jupiter', englishName: 'Jupiter', name: '木星',
    magnitude: '', constellation: ''
  }, label).designation, 'Jupiter')
  const wut = m.observationPlanTargetFromWut({
    name: '木星', englishName: 'Jupiter', type: '行星', objectType: 'Planet',
    magnitude: -2.2, constellation: '金牛座'
  }, label)
  assert.equal(wut.designation, 'Jupiter')
  assert.equal(wut.objtype, '行星')
  assert.equal(wut.magnitude, -2.2)
})

test('legacy entries without locationName fall back to the location line', () => {
  const legacy = entry()
  delete legacy.locationName
  assert.equal(m.observationPlanEntryLocationName(legacy), 'A')
  assert.equal(m.observationPlanEntryLocationName(entry({ locationName: '', location: '' })), '')
})

test('appendObservationEntry labels a 1x near-now clock as live', () => {
  const source = readFileSync(new URL('plugins/ObservingPlanner/src/ObservingPlanner.cpp', root), 'utf8')
  assert.match(source, /getRealTimeSpeed\(\)/)
  assert.match(source, /60\.0 \/ 86400\.0/)
})

test('controller forwards export content and migration payload', () => {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const port = makePort()
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, { ensureObservingPanel: () => {}, flashHint: () => {} })

  let exported = null
  assert.equal(controller.exportList(false, 'l1', (response) => { exported = response }), true)
  assert.equal(exported.content, '{"observingLists":{}}')
  assert.equal(exported.fileName, '我的观测记录.sol')

  let imported = null
  assert.equal(controller.importContent('{"observingLists":{}}', 'logs', 'append',
    (response) => { imported = response }), true)
  assert.equal(imported.importedEntries, 2)

  let migrated = null
  assert.equal(controller.migrateLegacy('{"version":1,"records":[]}',
    (response) => { migrated = response }), true)
  assert.equal(migrated.migrated, true)
  const migrationCall = port.calls.find((call) => call.name === 'migrateLegacyObservingRecords')
  assert.equal(JSON.parse(migrationCall.payload).legacy, '{"version":1,"records":[]}')
})

test('controller reads raw TLE and rejects a changed selection', () => {
  const plans = new m.ObservationPlanStore()
  const logs = new m.ObservationLogStore()
  const tle1 = '1 00000U 98067A   26344.93732676  .00007820  00000+0  14567-3 0  9994'
  const tle2 = '2 00000  51.6301 145.3329 0007226 116.4141 243.7590 15.49827007599152'
  const replies = [
    { ok: true, name: 'ISS (ZARYA)', englishName: 'ISS (ZARYA)', rawTleLine1: tle1, rawTleLine2: tle2 },
    { ok: true, name: 'Jupiter', englishName: 'Jupiter', rawTleLine1: tle1, rawTleLine2: tle2 }
  ]
  const hints = []
  const port = {
    requestInteractive(name, payload, onOk) { onOk(replies.shift()) },
    request() { return { ok: true } },
    requestWhenReady(name, payload, onOk) { onOk({ ok: true }) },
    fire() {}
  }
  const controller = new m.ObservingPlannerController()
  controller.attach(port, plans, logs, {
    ensureObservingPanel: () => {},
    flashHint: (text) => hints.push(text)
  })
  let got = null
  controller.fetchTle('ISS (ZARYA)', (a, b) => { got = [a, b] }, true)
  assert.deepEqual(got, [tle1, tle2])
  got = null
  controller.fetchTle('ISS (ZARYA)', (a, b) => { got = [a, b] }, true)
  assert.deepEqual(got, ['', ''])
  assert.deepEqual(hints, ['obs_record_tle_missing'])
})

test('replaces only the location name field of a StelLocation line', () => {
  const line = '当前位置\t\t\tX\t18960\t22.578781N\t114.096230E\t43\t0.0066\tAsia/Shanghai\tEarth\t'
  const repaired = m.replaceObservationLocationName(line, '清水河街道')
  const fields = repaired.split('\t')
  assert.equal(fields[0], '清水河街道')
  assert.equal(fields[5], '22.578781N')
  assert.equal(fields[6], '114.096230E')
  assert.equal(fields[9], 'Asia/Shanghai')
  assert.equal(m.replaceObservationLocationName(line, '   '), line)
  assert.equal(m.replaceObservationLocationName('', 'x'), '')
})
