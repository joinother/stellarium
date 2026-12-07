import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '');
const combined = ['common/derive/satellitePass.ets', 'common/derive/calendarLanding.ets']
  .map((file) => stripImports(read(file))).join('\n');
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(combined)));

const MIN = 60 * 1000;
const NOW = 1_800_000_000_000;

test('parses card route fields and Sun focus fallback', () => {
  const route = m.parseCalendarCardRoute(JSON.stringify({
    panel: 'sky', kind: 'aurora-alert', landingSource: 'push',
    observerPlanet: 'Sun', target: '', eventId: 'ev-1',
    eventAt: new Date(NOW).toISOString(), landingTitle: 'Aurora'
  }));
  assert.equal(route.panel, 'sky');
  assert.equal(route.target, 'Sun');
  assert.equal(route.routePlanet, 'Earth');
  assert.equal(route.eventId, 'ev-1');
  assert.ok(Math.abs(route.targetJd - (NOW / 86400000 + 2440587.5)) < 1e-9);
  assert.equal(m.parseCalendarCardRoute('{bad'), null);
});

test('extracts satellite NORAD id and cardinal directions', () => {
  assert.equal(m.calendarRouteSatelliteId('satellite-pass-48274-preview', 'CSS'), '48274');
  assert.equal(m.calendarRouteSatelliteId('pass:25544', 'ISS'), '25544');
  assert.equal(m.calendarRouteSatelliteId('ev', '20580'), '20580');
  assert.equal(m.calendarRouteSatelliteId('ev', 'Mars'), '');
  assert.equal(m.calendarRouteCardinalAltAz('North'), '180|18|0.8');
  assert.equal(m.calendarRouteCardinalAltAz('West'), '270|18|0.8');
  assert.equal(m.calendarRouteCardinalAltAz('Mars'), '');
});

test('expired reminder keeps live sky', () => {
  const timing = m.decideCalendarLandingTiming('reminder', false, true,
    (NOW - 20 * MIN) / 86400000 + 2440587.5, NOW - 20 * MIN, NOW);
  assert.equal(timing.isNotificationLanding, true);
  assert.equal(timing.notificationExpired, true);
  assert.equal(timing.shouldShiftTime, false);
});

test('near-live and satellite live windows do not shift time', () => {
  const near = m.decideCalendarLandingTiming('push', false, true,
    (NOW + 3 * MIN) / 86400000 + 2440587.5, NOW + 3 * MIN, NOW);
  assert.equal(near.shouldShiftTime, false);
  const sat = m.decideCalendarLandingTiming('reminder', true, true,
    (NOW + 10 * MIN) / 86400000 + 2440587.5, NOW + 10 * MIN, NOW,
    NOW - 2 * MIN, NOW + 15 * MIN);
  assert.equal(sat.satInLiveWindow, true);
  assert.equal(sat.shouldShiftTime, false);
});

test('far future event shifts time', () => {
  const timing = m.decideCalendarLandingTiming('card', false, true,
    (NOW + 2 * 60 * MIN) / 86400000 + 2440587.5, NOW + 2 * 60 * MIN, NOW);
  assert.equal(timing.notificationExpired, false);
  assert.equal(timing.shouldShiftTime, true);
});
