import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 控制器主机测试：端口/命令/宿主动作全部用 fake，验证编排的收口、挂载与回包。
// 平台 import（ImageKit/hilog）在拼接前剥离，并用最小 stub 替代运行时符号。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')

const modules = [
  'common/derive/coords.ets',
  'common/derive/observing.ets',
  'common/derive/observingExport.ets',
  'common/derive/observationShare.ets',
  'common/derive/ProceduralDetailModel.ets',
  'common/derive/media.ets',
  'common/derive/qrLayout.ets',
  'capability/ObservingShareController.ets',
]
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '')
const stubs = `
const hilog = { info: () => {}, warn: () => {} }
const I18n = { t: (key) => key, format: (key) => key, objectType: (type) => type }
const OFFLINE_APPGALLERY_BUILD = true
const APPGALLERY_APP_URL = 'https://example.invalid/app'
const MediaSaveResult = { Saved: 0, Failed: 1, Cancelled: 2 }
`
const combined = stubs + modules.map((file) => stripImports(read(file))).join('\n')
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(combined)))

function legacy(name, extra = {}) {
  return {
    key: name, englishName: name, displayName: '', custom: false, designation: name,
    catalogId: '', objectType: '', objectTypeI18n: '', magnitude: -999, constellation: '',
    raHours: 0, decDegrees: 0, hasManualCoords: false, coordSource: 'none',
    observedAt: 1761304020000, observedAtOffsetMinutes: 480, observedTimeZone: '',
    observedJd: -1, observedTimeMode: 'live',
    hasObservedLocation: false, observedLatitude: 0, observedLongitude: 0, observedAltitude: 0,
    observedLocationName: '', observedPlanet: '',
    notes: '', addedAt: 0, heroImagePath: '',
    ...extra,
  }
}

function makeModel() {
  return {
    heroDisplayName: '', heroDatetimeText: '', heroMetaText: '', summaryText: '',
    locationLine: '', rows: [], overflowText: '', qrPixelMap: undefined,
    downloadQrPixelMap: undefined, qrPartialText: '', qrFailed: false, embedsRecords: false,
    backgroundPixelMap: undefined, useFallbackResource: false, useGradient: false,
  }
}

function makePort(overrides = {}) {
  const pixel = { fake: true }
  const port = {
    pixel,
    packed: [],
    qrTexts: [],
    pickHeroImage: async () => '',
    decodeImage: async () => pixel,
    decodeMediaImage: async () => pixel,
    generateQr: async (text) => { port.qrTexts.push(text); return pixel },
    captureCard: async () => pixel,
    packPng: async (_pixel, path) => { port.packed.push(path) },
    embedPngText: async () => {},
    readPngText: () => '',
    releasePixelMap: () => {},
    cacheDir: () => '/tmp/share-cache',
    resolveDetailAsset: async () => '',
    ensureDir: () => {},
    fileSize: () => 1234,
    pruneShareCache: () => {},
    sharePng: (_path, _name, onDone) => onDone(true),
    savePngAs: (_path, _name, onDone) => onDone(0),
    deleteFile: () => {},
    fileExists: (path) => path.length > 0,
    ...overrides,
  }
  return port
}

function makeCommands(overrides = {}) {
  return {
    request: () => ({ ok: false }),
    requestWhenReady: () => {},
    requestInteractive: (_name, _payload, _onOk, onFailure) => { if (onFailure) onFailure({ ok: false }) },
    requestLongRunning: (_name, _payload, onOk) => onOk({ ok: true, path: '/tmp/hero.png', fovDegrees: 1 }),
    fire: () => {},
    ...overrides,
  }
}

function makeHooks(overrides = {}) {
  const states = []
  const mounted = []
  const hints = []
  return {
    states, mounted, hints,
    displayName: (record) => record.displayName.length > 0 ? record.displayName : record.englishName,
    resolveLocationName: (entry, onDone) => onDone(entry.locationName),
    resolveLocation: (onDone) => onDone({
      source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
      altitude: 12, planet: 'Earth',
    }),
    flashHint: (text) => hints.push(text),
    publishState: (json) => states.push(JSON.parse(json)),
    setCardMounted: (mountedState) => mounted.push(mountedState),
    isCardReady: () => true,
    ...overrides,
  }
}

function makeController(port, commands, hooks, model, watchdogMs = 400) {
  const controller = new m.ObservingShareController()
  controller.watchdogMs = watchdogMs
  controller.attach(port, commands, model, hooks)
  return controller
}

function entryFromLegacy(record) {
  return {
    entryId: record.key,
    designation: record.designation,
    name: record.englishName,
    nameI18n: record.displayName,
    type: record.objectType,
    objtype: record.objectTypeI18n,
    ra: record.raHours > 0 ? String(record.raHours) : '',
    dec: record.decDegrees !== 0 ? String(record.decDegrees) : '',
    magnitude: record.magnitude === -999 ? '' : String(record.magnitude),
    constellation: record.constellation,
    jd: record.observedJd > 0 ? record.observedJd
      : (record.observedAt >= 0 ? record.observedAt / 86400000 + 2440587.5 : 0),
    location: record.hasObservedLocation ? '南京\t江苏\t\t\t\tN32.06\tE118.78\t1\tAsia/Shanghai\tEarth\t' : '',
    landscapeID: '', fov: 0, isVisibleMarker: false, notes: record.notes,
    timeMode: record.observedTimeMode, observedJd: record.observedJd,
    observedAt: record.observedAt, locationName: record.observedLocationName,
    planet: record.observedPlanet, timeZone: record.observedTimeZone, localTime: '',
  }
}

function waitFor(predicate, timeoutMs = 3000) {
  return new Promise((resolve, reject) => {
    const start = Date.now()
    const tick = () => {
      if (predicate()) { resolve(); return }
      if (Date.now() - start > timeoutMs) { reject(new Error('timeout')); return }
      setTimeout(tick, 10)
    }
    tick()
  })
}

const hero = legacy('Andromeda Galaxy', {
  displayName: '仙女座星系', englishName: 'Andromeda Galaxy',
  objectType: 'Galaxy', objectTypeI18n: '星系', magnitude: 3.4, constellation: 'Andromeda',
})
const other = legacy('Saturn', {
  displayName: '土星', objectType: 'Planet', objectTypeI18n: '行星', magnitude: 0.6,
})

test('QR quiet zone follows the detected module count', () => {
  const pitch = 292 / 57
  assert.equal(m.qrModuleCount(292, 7 * pitch), 57)
  assert.equal(m.qrQuietZonePx(292, 7 * pitch, 292), Math.ceil(4 * 292 / 57))
  assert.equal(m.qrModuleCount(292, 0), 0)
  assert.equal(m.qrQuietZonePx(292, 0, 146), Math.ceil(4 * 146 / 21))
})

test('QR render plan uses an integer module grid with enough quiet zone', () => {
  assert.equal(m.qrVersionModuleCount(93), 93)
  assert.equal(m.qrVersionModuleCount(92), 93)
  assert.equal(m.qrVersionModuleCount(0), 0)
  const plan93 = m.qrRenderPlan(93, 292, 14)
  assert.equal(plan93.modules, 93)
  assert.equal(plan93.modulePx, 3)
  assert.equal(plan93.symbolPx, 279)
  assert.equal(plan93.offsetPx, 6)
  const plan57 = m.qrRenderPlan(57, 292, 14)
  assert.equal(plan57.modulePx, 4)
  assert.ok(Math.floor((292 - plan57.symbolPx) / 2) + 14 >= 4 * plan57.modulePx)
  const plan21 = m.qrRenderPlan(21, 292, 14)
  assert.ok(plan21.modulePx >= 1)
  assert.ok(plan21.offsetPx + plan21.symbolPx <= 292)
  assert.equal(m.qrRenderPlan(0, 292, 14).modules, 0)
})

test('controller exports a fixed-path PNG and unmounts the card', async () => {
  const port = makePort()
  const hooks = makeHooks()
  const model = makeModel()
  const controller = makeController(port, makeCommands(), hooks, model)
  controller.renderObservationShare({
    entries: [entryFromLegacy(hero), entryFromLegacy(other)],
    listName: '我的观测记录', solContent: ''
  }, true, true, 'req-1')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(hooks.states[0].ok, true)
  assert.equal(hooks.states[0].requestId, 'req-1')
  assert.ok(hooks.states[0].path.endsWith('/observing-share.png'))
  assert.equal(hooks.states[0].bytes, 1234)
  assert.equal(model.embedsRecords, false)
  assert.deepEqual(hooks.mounted, [true, false])
  assert.equal(model.rows.length, 1)
  assert.equal(model.rows[0].key, 'planet|saturn')
  assert.equal(port.packed.length, 1)
  assert.equal(port.qrTexts.length, 1)
  assert.ok(port.qrTexts[0].startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='))
  assert.equal(model.downloadQrPixelMap, undefined)
})

test('selected hero drives the share card, location lookup and QR order', async () => {
  let resolvedEntryId = ''
  const port = makePort()
  const hooks = makeHooks({
    resolveLocationName: (entry, onDone) => {
      resolvedEntryId = entry.entryId
      onDone('')
    }
  })
  const model = makeModel()
  const controller = makeController(port, makeCommands(), hooks, model)
  controller.renderObservationShare({
    entries: [entryFromLegacy(hero), entryFromLegacy(other)],
    listName: '我的观测记录', solContent: '', heroKey: 'planet|saturn'
  }, true, true, 'req-hero')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(hooks.states[0].ok, true)
  assert.equal(model.heroDisplayName, '土星')
  assert.equal(model.rows[0].key, 'galaxy|andromeda galaxy')
  assert.equal(resolvedEntryId, entryFromLegacy(other).entryId)
  const payload = JSON.parse(m.decodeBase64UrlUtf8(port.qrTexts[0].split('d=')[1]))
  assert.equal(payload.o[0].k, 'planet|saturn')
})

test('observation share aggregates records, embeds the sol text and uses the v2 QR', async () => {
  let embeddedKeyword = ''
  let embeddedText = ''
  const port = makePort({
    embedPngText: async (_path, keyword, text) => {
      embeddedKeyword = keyword
      embeddedText = text
    },
    readPngText: () => embeddedText,
  })
  let resolvedEntryId = ''
  const hooks = makeHooks({
    resolveLocationName: (entry, onDone) => {
      resolvedEntryId = entry.entryId
      onDone('北滘镇')
    }
  })
  const model = makeModel()
  const controller = makeController(port, makeCommands(), hooks, model)
  const entries = [{
    entryId: 'a', designation: 'M 42', name: 'M 42', nameI18n: '猎户座大星云',
    type: 'Nebula', objtype: '星云', ra: '05h35m17s', dec: '-05d23m28s',
    magnitude: '4.0', constellation: 'Orion', jd: 2461002.5,
    location: '南京\t江苏\t\t\t\tN32.06\tE118.78\t1.0\tAsia/Shanghai\tEarth\t\t',
    landscapeID: '', fov: 0, isVisibleMarker: false, notes: '',
    timeMode: 'live', observedJd: -1, observedAt: 0,
    locationName: '南京', planet: 'Earth', timeZone: 'Asia/Shanghai', localTime: '2026-10-03 23:10',
  }, {
    entryId: 'b', designation: 'M 42', name: 'M 42', nameI18n: '猎户座大星云',
    type: 'Nebula', objtype: '星云', ra: '05h35m17s', dec: '-05d23m28s',
    magnitude: '4.2', constellation: 'Orion', jd: 2461000.5,
    location: '南京\t江苏\t\t\t\tN32.06\tE118.78\t1.0\tAsia/Shanghai\tEarth\t\t',
    landscapeID: '', fov: 0, isVisibleMarker: false, notes: '',
    timeMode: 'live', observedJd: -1, observedAt: 0,
    locationName: '南京', planet: 'Earth', timeZone: 'Asia/Shanghai', localTime: '2026-10-01 22:30',
  }]
  controller.renderObservationShare({
    entries, listName: '我的观测记录', solContent: '{"observingLists":{}}'
  }, false, true, 'req-records')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(hooks.states[0].ok, true)
  assert.equal(hooks.states[0].embeddedBytes, '{"observingLists":{}}'.length)
  assert.equal(hooks.states[0].locationName, '北滘镇')
  assert.equal(embeddedKeyword, 'stellarium-observing')
  assert.equal(embeddedText, '{"observingLists":{}}')
  assert.equal(model.embedsRecords, true)
  assert.equal(resolvedEntryId, 'a')
  assert.match(model.locationLine, /北滘镇/)
  assert.match(model.heroMetaText, /obs_share_target_count/)
  assert.equal(model.summaryText, 'obs_share_records_summary')
  assert.equal(model.rows.length, 0)
  const payload = JSON.parse(m.decodeBase64UrlUtf8(port.qrTexts[0].split('d=')[1]))
  assert.equal(payload.v, 2)
  assert.equal(payload.o[0].k, 'nebula|m 42')
  assert.equal(payload.o[0].t, Math.round((2461002.5 - 2440587.5) * 86400))
})

test('controller resolves satellite type through the engine when the snapshot lacks it', async () => {
  const iss = legacy('ISS (ZARYA)', {
    englishName: 'ISS (ZARYA)', displayName: '国际空间站', objectType: '', objectTypeI18n: '',
  })
  const port = makePort()
  const hooks = makeHooks()
  let capturePayload = null
  const commands = makeCommands({
    requestInteractive: (_n, _p, onOk) => onOk({
      ok: true, keys: ['ISS (ZARYA)'], ids: ['25544'], typeIds: ['satellite'],
    }),
    requestLongRunning: (_n, payload, onOk) => {
      capturePayload = JSON.parse(payload)
      onOk({ ok: true, path: '/tmp/hero.png', fovDegrees: 1 })
    },
  })
  const controller = makeController(port, commands, hooks, makeModel())
  controller.renderObservationShare({
    entries: [entryFromLegacy(iss)], listName: '记录', solContent: ''
  }, true, true, 'req-sat')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(capturePayload.satellite, true)
  assert.equal(capturePayload.name, 'ISS (ZARYA)')
})

test('controller rejects a second render while one is running', () => {
  const port = makePort({ decodeImage: () => new Promise(() => {}) })
  const hooks = makeHooks()
  const controller = makeController(port, makeCommands(), hooks, makeModel(), 100)
  const source = { entries: [entryFromLegacy(hero)], listName: '记录', solContent: '' }
  controller.renderObservationShare(source, true, true, 'req-a')
  controller.renderObservationShare(source, true, true, 'req-b')
  assert.equal(hooks.states[0].error, 'share render already running')
})

test('controller reports no observed records without touching the card', () => {
  const hooks = makeHooks()
  const controller = makeController(makePort(), makeCommands(), hooks, makeModel())
  controller.renderObservationShare({ entries: [], listName: '记录', solContent: '' }, true, true, 'req-empty')
  assert.equal(hooks.states[0].error, 'no observation entries')
  assert.deepEqual(hooks.mounted, [])
})

test('controller falls back to packaged assets when native capture fails', async () => {
  const assetHero = legacy('M 31', {
    displayName: '仙女座星系', englishName: 'Andromeda Galaxy', catalogId: 'M 31',
    objectType: 'Nebula', objectTypeI18n: '星系',
  })
  const port = makePort({ resolveDetailAsset: async (relativePath) => '/assets/' + relativePath })
  const hooks = makeHooks()
  const model = makeModel()
  const commands = makeCommands({
    requestLongRunning: (_n, _p, _onOk, onFailure) => onFailure({ ok: false, error: 'engine not ready' }),
    requestInteractive: (_n, _p, onOk) => onOk({
      ok: true, keys: ['Andromeda Galaxy'], ids: ['M 31'], typeIds: ['galaxy'],
    }),
  })
  const controller = makeController(port, commands, hooks, model)
  controller.renderObservationShare({
    entries: [entryFromLegacy(assetHero)], listName: '记录', solContent: ''
  }, true, true, 'req-assets')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(hooks.states[0].ok, true)
  assert.equal(model.useFallbackResource, false)
  assert.ok(port.packed.length === 1)
})

test('custom targets use the localized Custom label', async () => {
  const custom = legacy('custom:test', {
    custom: true, displayName: '验收目标', designation: '验收目标',
    objectType: 'custom', objectTypeI18n: '自定义', hasManualCoords: true, coordSource: 'j2000',
    raHours: 5.588, decDegrees: -5.39,
  })
  const hooks = makeHooks()
  const model = makeModel()
  const controller = makeController(makePort(), makeCommands(), hooks, model)
  controller.renderObservationShare({
    entries: [entryFromLegacy(custom)], listName: '记录', solContent: ''
  }, true, true, 'req-custom')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(model.heroMetaText, 'obs_custom_type')
})

test('controller still exports when QR generation fails', async () => {
  let qrCalls = 0
  const port = makePort({
    generateQr: async () => {
      qrCalls += 1
      if (qrCalls === 1) throw new Error('qr failed')
      return { fake: true }
    },
  })
  const hooks = makeHooks()
  const model = makeModel()
  const controller = makeController(port, makeCommands(), hooks, model)
  controller.renderObservationShare({
    entries: [entryFromLegacy(hero), entryFromLegacy(other)],
    listName: '记录', solContent: ''
  }, true, true, 'req-qr')
  await waitFor(() => hooks.states.length > 0)
  assert.equal(hooks.states[0].ok, true)
  assert.equal(model.qrFailed, true)
})

test('list share delegates to the source port and reports empty lists', () => {
  const hooks = makeHooks()
  const model = makeModel()
  const controller = makeController(makePort(), makeCommands(), hooks, model)
  const calls = []
  controller.attachSource({
    listName: () => '我的观测记录',
    entriesFor: (listId, onDone) => { calls.push('entries:' + listId); onDone([]) },
    exportSol: (listId, onDone) => { calls.push('export:' + listId); onDone('') }
  })
  controller.shareList('l1', false, false, '')
  assert.deepEqual(calls, ['entries:l1'])
  assert.ok(hooks.hints.includes('obs_share_need_observed'))
  controller.shareListToFixedPath('l1', 'req-empty')
  assert.equal(hooks.states.at(-1).ok, false)
  assert.equal(hooks.states.at(-1).error, 'no observation entries')
})
