import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const root = new URL('../', import.meta.url)
const source = readFileSync(new URL('harmonyos/ets-source/common/derive/observationInput.ets', root), 'utf8')
const plain = stripTypeScriptTypes(source.replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, ''))
const m = await import('data:text/javascript,' + encodeURIComponent(plain))

test('magnitude input keeps only one sign and one decimal point', () => {
  assert.equal(m.sanitizeMagnitudeInput('4.00'), '4.00')
  assert.equal(m.sanitizeMagnitudeInput('-1.46'), '-1.46')
  assert.equal(m.sanitizeMagnitudeInput('abc-1.2x3'), '-1.23')
  assert.equal(m.sanitizeMagnitudeInput('1.2.3'), '1.23')
  assert.equal(m.sanitizeMagnitudeInput('--5'), '-5')
  assert.equal(m.sanitizeMagnitudeInput('.5'), '0.5')
  assert.equal(m.sanitizeMagnitudeInput('-.5'), '-0.5')
  assert.equal(m.sanitizeMagnitudeInput(' 4 '), '4')
  assert.equal(m.sanitizeMagnitudeInput('123456789012'), '12345678')
  assert.equal(m.sanitizeMagnitudeInput(''), '')
})

test('numeric keypad draft composes the negative sign and drops a trailing dot', () => {
  assert.equal(m.signedMagnitudeInput('1.46', true), '-1.46')
  assert.equal(m.signedMagnitudeInput('1.46', false), '1.46')
  assert.equal(m.signedMagnitudeInput('.5', false), '0.5')
  assert.equal(m.signedMagnitudeInput('4.', true), '-4')
  assert.equal(m.signedMagnitudeInput('', true), '')
  assert.equal(m.signedMagnitudeInput('.', true), '-0')
  assert.equal(m.signedMagnitudeInput('-2.1', false), '2.1')
  assert.equal(m.signedMagnitudeInput('123456789', false), '12345678')
})

test('appends satellite TLE once and preserves existing notes', () => {
  const l1 = '1 25544U 98067A   26344.93732676  .00007820  00000+0  14567-3 0  9994'
  const l2 = '2 25544  51.6301 145.3329 0007226 116.4141 243.7590 15.49827007599152'
  const first = m.appendTleToNotes('清晰', l1, l2, 'TLE')
  assert.equal(first, '清晰\n\nTLE:\n' + l1 + '\n' + l2)
  assert.equal(m.appendTleToNotes(first, l1, l2, 'TLE'), first)
  assert.equal(m.appendTleToNotes('', l1, l2, 'TLE'), 'TLE:\n' + l1 + '\n' + l2)
  assert.equal(m.appendTleToNotes('备注', '', l2, 'TLE'), '备注')
})

test('uses only structured TLE; notes text is never treated as orbit data', () => {
  const l1 = '1 25544U 98067A   26344.93732676  .00007820  00000+0  14567-3 0  9994'
  const l2 = '2 25544  51.6301 145.3329 0007226 116.4141 243.7590 15.49827007599152'
  const structured = m.observationEntryTle(l1, l2)
  assert.equal(structured.line1, l1)
  assert.equal(structured.line2, l2)
  assert.equal(m.observationEntryTle('', undefined), null)
  assert.equal(m.observationEntryTle(l1, ''), null)
  assert.equal(m.observationEntryTle('', l2), null)
})

test('satellite predicate follows the TLE-button classification', () => {
  assert.equal(m.observationTargetIsSatellite('Artificial', '人造卫星'), true)
  assert.equal(m.observationTargetIsSatellite('Satellite', 'Artificial satellite'), true)
  assert.equal(m.observationTargetIsSatellite('Planet', '月球'), false)
})

test('TLE target matching rejects a user-changed selection', () => {
  assert.equal(m.observationTleTargetMatches('ISS (ZARYA)', ['国际空间站']), false)
  assert.equal(m.observationTleTargetMatches('ISS (ZARYA)', ['ISS (ZARYA)']), true)
  assert.equal(m.observationTleTargetMatches('iss', ['ISS (ZARYA)']), true)
  assert.equal(m.observationTleTargetMatches('', ['任意']), true)
})
