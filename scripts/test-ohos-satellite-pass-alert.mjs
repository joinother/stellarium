import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const source = readFileSync(new URL('harmonyos/ets-source/common/derive/satellitePass.ets', root), 'utf8')
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '');
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(source)));

const MIN = 60 * 1000;
const NOW = 1_800_000_000_000;

function pass(id, startMs, endMs, peakMs = (startMs + endMs) / 2) {
  return {
    id, kind: 'satellite-pass', title: id, at: peakMs,
    satStartAt: startMs, satEndAt: endMs, satCatalogId: '1', target: 'SAT'
  };
}

test('live window covers 15 min before rise through end', () => {
  const start = NOW + 15 * MIN;
  const end = NOW + 25 * MIN;
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NOW + 20 * MIN, start, end), true);
  assert.equal(m.isSatellitePassInLiveWindow(NOW - 16 * MIN, NOW, start, end), false);
  assert.equal(m.isSatellitePassInLiveWindow(end + MIN, NOW + 20 * MIN, start, end), false);
});

test('peak-only fallback keeps 20 min lead and 10 min grace', () => {
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NOW + 19 * MIN), true);
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NOW + 21 * MIN), false);
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NOW - 9 * MIN), true);
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NOW - 11 * MIN), false);
  assert.equal(m.isSatellitePassInLiveWindow(NOW, NaN), false);
});

test('rising hint rounds minutes and has fallback', () => {
  assert.match(m.satelliteLiveRisingHint(NOW, NOW + 7.4 * MIN, undefined, true), /约 7 分钟/);
  assert.match(m.satelliteLiveRisingHint(NOW, undefined, undefined, false), /rising soon/i);
});

test('upcoming pass picks earliest within 30 min, skipping past and dismissed', () => {
  const events = [
    pass('past', NOW - 10 * MIN, NOW - 5 * MIN),
    pass('later', NOW + 25 * MIN, NOW + 30 * MIN),
    pass('earlier', NOW + 5 * MIN, NOW + 10 * MIN),
    pass('dismissed', NOW + 2 * MIN, NOW + 8 * MIN),
  ];
  assert.equal(m.pickUpcomingSatellitePass(events, NOW, 'dismissed', '').id, 'earlier');
  assert.equal(m.pickUpcomingSatellitePass(events, NOW, 'dismissed', 'dismissed').id, 'dismissed');
  assert.equal(m.pickUpcomingSatellitePass([pass('far', NOW + 31 * MIN, NOW + 36 * MIN)], NOW, '', ''), undefined);
});

test('preview prefers a real pass, otherwise builds the Tiangong sample', () => {
  const real = pass('real', NOW + 10 * MIN, NOW + 15 * MIN);
  assert.equal(m.buildSatellitePassPreview([real], NOW, true).id, 'real');
  const sample = m.buildSatellitePassPreview([], NOW, true);
  assert.equal(sample.id, 'satellite-pass-48274-preview');
  assert.equal(sample.satStartAt, NOW + (4 * MIN + 35 * 1000));
  assert.equal(sample.satEndAt - sample.satStartAt, 360 * 1000);
});

test('jump JD lands a quarter into the rising arc', () => {
  assert.equal(m.satellitePassJumpJd(100, 200, 300), 125);
  assert.equal(m.satellitePassJumpJd(0, 200, 300), 200);
  assert.equal(m.satellitePassJumpJd(100, 0, 300), 100);
  assert.equal(m.satellitePassJumpJd(0, 0, 300), 300);
  assert.equal(m.satellitePassJumpJd(0, 0, 0), 0);
});
