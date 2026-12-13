import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 复现载荷纯函数：只读取结构化 TLE，不从备注文本回退；时间/地点缺失时拒绝。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '')
const combined = [
  'common/derive/observationInput.ets',
  'common/derive/observationReplay.ets'
].map((file) => stripImports(read(file))).join('\n')
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(combined)))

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

test('builds a replay payload with the structured TLE', () => {
  const payload = m.buildObservationReplayPayload(entry())
  assert.equal(payload.jd, 2461386.2)
  assert.match(payload.locationLine, /^清水河街道\t/)
  assert.equal(payload.fov, 1.2)
  assert.equal(payload.target.designation, 'ISS (ZARYA)')
  assert.equal(payload.tle.line1, TLE1)
  assert.equal(payload.tle.line2, TLE2)
})

test('does not treat TLE-looking notes as structured orbit data', () => {
  const payload = m.buildObservationReplayPayload(entry({
    tleLine1: '', tleLine2: '',
    notes: '清晰\n\n两行轨道参数（TLE）:\n' + TLE1 + '\n' + TLE2
  }))
  assert.equal(payload.tle, undefined)
})

test('omits TLE for ordinary targets and keeps zero FOV as "unchanged"', () => {
  const payload = m.buildObservationReplayPayload(entry({ type: 'Nebula', objtype: '星云',
    tleLine1: '', tleLine2: '', notes: '只留备注', fov: 0 }))
  assert.equal(payload.tle, undefined)
  assert.equal(payload.fov, 0)
  assert.equal(payload.target.type, 'Nebula')
})

test('rejects entries without a recorded time or location', () => {
  assert.equal(m.buildObservationReplayPayload(entry({ jd: 0 })), null)
  assert.equal(m.buildObservationReplayPayload(entry({ jd: -1 })), null)
  assert.equal(m.buildObservationReplayPayload(entry({ location: '   ' })), null)
})
