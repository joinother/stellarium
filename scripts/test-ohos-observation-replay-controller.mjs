import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 复现控制器：命令口用 fake，验证上下文校验、面板关闭/刷新、三类提示文案、
// 常驻退出条与原生 active 轮询。I18n 用键名占位，避免依赖语言包。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')
const plain = (source) => stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, '')
  .replace(/^@Observed\r?\n/gm, ''))

const combined = [
  'common/derive/observationInput.ets',
  'common/derive/observationReplay.ets',
  'capability/ObservationReplayController.ets'
].map((file) => plain(read(file))).join('\n')

// Deterministic interval fake: the controller's banner poll must not keep the
// Node test process alive.
const timers = `
const __intervals = new Map()
let __nextInterval = 1
const setInterval = (fn, ms) => { const id = __nextInterval++; __intervals.set(id, fn); return id }
const clearInterval = (id) => { __intervals.delete(id) }
export function __tickReplayWatch() { for (const fn of Array.from(__intervals.values())) fn() }
export function __replayWatchCount() { return __intervals.size }
`
const m = await import('data:text/javascript,' + encodeURIComponent(
  'const I18n = { t: (key) => key };\n' + timers + combined))

const TLE1 = '1 25544U 98067A   26344.93732676  .00007820  00000+0  14567-3 0  9994'
const TLE2 = '2 25544  51.6301 145.3329 0007226 116.4141 243.7590 15.49827007599152'

function entry(overrides = {}) {
  return {
    entryId: 'e1', designation: 'ISS (ZARYA)', name: 'ISS (ZARYA)', nameI18n: '国际空间站',
    type: 'Artificial', objtype: '人造卫星', ra: '12h28m29s', dec: '+07d34m00s',
    magnitude: '', constellation: '', jd: 2461386.2,
    location: '清水河街道\t\t\tX\t18960\t22.578781N\t114.096230E\t43\t0.0066\tAsia/Shanghai\tEarth\t',
    landscapeID: 'guereins', fov: 1.2, isVisibleMarker: false, notes: '', timeMode: 'live',
    observedJd: -1, observedAt: 0, locationName: '清水河街道', planet: 'Earth',
    timeZone: 'Asia/Shanghai', localTime: '', tleLine1: TLE1, tleLine2: TLE2,
    ...overrides
  }
}

function harness() {
  const calls = []
  const hints = []
  const longHints = []
  const banners = []
  let closed = 0
  let refreshed = 0
  let bannerVisible = false
  let bannerLabel = ''
  let replayActive = true
  const commands = {
    fire(name, payload) {
      calls.push({ kind: 'fire', name, payload })
    },
    requestWhenReady(name, payload, onOk, onFail) {
      calls.push({ kind: 'request', name, payload, onOk, onFail })
      return calls.length
    },
    requestInteractive(name, payload, onOk, onFail) {
      calls.push({ kind: 'interactive', name, payload })
      onOk({ ok: true, active: replayActive })
    }
  }
  const controller = new m.ObservationReplayController()
  controller.attach(commands, {
    closePanel: () => { closed++ },
    refreshContext: () => { refreshed++ },
    flashHint: (text) => { hints.push(text) },
    flashHintFor: (text, durationMs) => {
      hints.push(text)
      longHints.push(durationMs)
    },
    showReplayBanner: (label) => {
      bannerVisible = true
      bannerLabel = label
      banners.push(label)
    },
    hideReplayBanner: () => {
      bannerVisible = false
      bannerLabel = ''
    }
  })
  return {
    controller, calls, hints, longHints, banners,
    request: () => calls.find((call) => call.kind === 'request'),
    stats: () => ({ closed, refreshed }),
    banner: () => ({ visible: bannerVisible, label: bannerLabel }),
    setReplayActive: (value) => { replayActive = value }
  }
}

test('rejects a record without time or location before sending a command', () => {
  const h = harness()
  assert.equal(h.controller.replay(entry({ jd: 0 })), false)
  assert.equal(h.request(), undefined)
  assert.deepEqual(h.hints, ['obs_replay_missing_context'])
})

test('satellite with recorded TLE closes the panel, shows the exit banner and reports the orbit', () => {
  const h = harness()
  assert.equal(h.controller.replay(entry()), true)
  const request = h.request()
  assert.equal(request.name, 'replayObservation')
  assert.equal(JSON.parse(request.payload).tle.line1, TLE1)
  request.onOk({ ok: true, satelliteOrbit: true })
  assert.deepEqual(h.stats(), { closed: 1, refreshed: 1 })
  assert.deepEqual(h.hints, ['obs_replay_satellite_tle'])
  assert.deepEqual(h.longHints, [6000])
  assert.deepEqual(h.banner(), { visible: true, label: '国际空间站' })
  assert.equal(m.__replayWatchCount(), 1)
  h.controller.dispose()
})

test('banner poll hides the exit banner when the native replay is no longer active', () => {
  const h = harness()
  h.controller.replay(entry())
  h.request().onOk({ ok: true, satelliteOrbit: true })
  assert.equal(h.banner().visible, true)
  m.__tickReplayWatch()
  assert.equal(h.calls.filter((call) => call.kind === 'interactive').length, 1)
  assert.equal(h.banner().visible, true)
  h.setReplayActive(false)
  m.__tickReplayWatch()
  assert.deepEqual(h.banner(), { visible: false, label: '' })
  assert.equal(m.__replayWatchCount(), 0)
})

test('satellite without a usable TLE shows the coordinate warning without a banner', () => {
  const h = harness()
  h.controller.replay(entry())
  h.request().onOk({ ok: true, satelliteOrbit: false })
  assert.deepEqual(h.stats(), { closed: 1, refreshed: 1 })
  assert.deepEqual(h.hints, ['obs_replay_satellite_no_tle'])
  assert.deepEqual(h.longHints, [6000])
  assert.equal(h.banner().visible, false)
})

test('a drawn TLE orbit reports the TLE message even if the type strings are generic', () => {
  const h = harness()
  h.controller.replay(entry({ type: 'DeepSky', objtype: '' }))
  h.request().onOk({ ok: true, satelliteOrbit: true })
  assert.deepEqual(h.hints, ['obs_replay_satellite_tle'])
  assert.deepEqual(h.longHints, [6000])
  assert.equal(h.banner().visible, true)
  h.controller.dispose()
})

test('ordinary target reports a plain replay and hides any previous banner', () => {
  const h = harness()
  h.controller.replay(entry({
    type: 'Nebula', objtype: '星云', tleLine1: '', tleLine2: '', notes: ''
  }))
  h.request().onOk({ ok: true })
  assert.deepEqual(h.stats(), { closed: 1, refreshed: 1 })
  assert.deepEqual(h.hints, ['obs_replay_done'])
  assert.deepEqual(h.longHints, [])
  assert.equal(h.banner().visible, false)
})

test('failed replay keeps the panel and reports failure', () => {
  const h = harness()
  h.controller.replay(entry())
  h.request().onOk({ ok: false, error: 'boom' })
  assert.deepEqual(h.stats(), { closed: 0, refreshed: 0 })
  assert.deepEqual(h.hints, ['obs_replay_failed'])
  assert.deepEqual(h.longHints, [])
})

test('clearTransient fires the native cleanup and hides the banner unless a replay is in flight', () => {
  const h = harness()
  h.controller.clearTransient()
  assert.deepEqual(h.calls.map((call) => call.name), ['clearReplayObservation'])
  h.calls.length = 0
  h.controller.replay(entry())
  h.controller.clearTransient() // running: must not race the in-flight replay
  assert.equal(h.calls.filter((call) => call.kind === 'fire').length, 0)
  h.request().onOk({ ok: true, satelliteOrbit: true })
  assert.equal(h.banner().visible, true)
  h.controller.clearTransient()
  assert.equal(h.calls.filter((call) => call.kind === 'fire').length, 1)
  assert.equal(h.banner().visible, false)
  assert.equal(m.__replayWatchCount(), 0)
})
