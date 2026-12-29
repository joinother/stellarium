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
  assert.equal(route.observerPlanet, 'Sun');
  assert.equal(route.eventId, 'ev-1');
  assert.equal(route.hasEventAt, true);
  assert.ok(Number.isNaN(route.tab));
  assert.ok(Math.abs(route.targetJd - (NOW / 86400000 + 2440587.5)) < 1e-9);
  assert.equal(m.parseCalendarCardRoute('{bad'), null);
  const astro = m.parseCalendarCardRoute(JSON.stringify({ panel: 'astro', tab: 7, positionMode: 1 }));
  assert.equal(astro.tab, 7);
  assert.equal(astro.positionMode, 1);
  assert.equal(astro.hasEventAt, false);
});

test('extracts satellite NORAD id and cardinal directions', () => {
  assert.equal(m.calendarRouteSatelliteId('satellite-pass-48274-preview', 'CSS'), '48274');
  assert.equal(m.calendarRouteSatelliteId('pass:25544', 'ISS'), '25544');
  assert.equal(m.calendarRouteSatelliteId('ev', '20580'), '20580');
  assert.equal(m.calendarRouteSatelliteId('ev', 'Mars'), '');
  assert.equal(m.calendarRouteSatelliteId('occl:satellite-solar-transit:sun:25544:20261215T051243Z', 'Sun'), '25544');
  assert.equal(m.calendarRouteSatelliteId('occl:satellite-planet-transit:jupiter:48274:20261215T051243Z', 'Jupiter'), '48274');
  assert.equal(m.isCalendarSatelliteTransitKind('satellite-solar-transit'), true);
  assert.equal(m.isCalendarSatelliteTransitKind('satellite-pass'), false);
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

test('host delegates sky, calendar and astro landing to the controller', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const controller = read('capability/CalendarLandingController.ets');
  const sky = host.match(/if \(panel === 'sky'[\s\S]*?\n      \}/)?.[0] ?? '';
  assert.match(sky, /calendarLandingCtl\(\)\.handle\(card, this\.calendarStore\.events\)/);
  assert.doesNotMatch(sky, /setJD|moveToSelected|showLandingBanner|handleSatelliteLandingLiveView/);
  assert.match(host, /calendarLandingCtl\(\)\.handleCalendar\(card\)/);
  assert.match(host, /calendarLandingCtl\(\)\.handleAstro\(card\)/);
  assert.match(host, /calendarLandingCtl\(\)\.handleNotificationSettings\(\)/);
  const consume = host.match(/private consumeCardRoute\(\)[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.doesNotMatch(consume, /actionMessage = I18n|selectAstroTab|setTimeout\(applyAstroRoute|this\.configTab = -1/);
  // 通知设置直达同样由控制器收口。
  assert.match(controller, /handleNotificationSettings\(\)/);
  // 星图落地的时间/卫星窗口决策与实时升起提示都在控制器内。
  assert.match(controller, /decideCalendarLandingTiming/);
  assert.match(controller, /satelliteLiveRisingHint/);
  assert.match(controller, /setSatelliteHints\(\)/);
  assert.match(controller, /enableSatelliteOrbitLines\(\)/);
  assert.match(controller, /enableAurora\(\)/);
  // 冷启动 store 的 satOrbitLines 可能只是默认 true；卫星落地必须无条件发幂等开启命令。
  assert.doesNotMatch(controller, /satelliteOrbitLines/);
  assert.doesNotMatch(host, /satelliteOrbitLines:/);
  assert.doesNotMatch(host, /!this\.satelliteStore\.satOrbitLines/);
  const satLanding = controller.match(/if \(isSatelliteLanding\) \{[\s\S]*?\} else if \(kind === 'aurora-alert'/)?.[0] ?? '';
  assert.match(satLanding, /hooks\.setSatelliteHints\(\)[\s\S]*hooks\.enableSatelliteOrbitLines\(\)/);
  assert.match(controller, /response\.displayed === false/);
  assert.match(controller, /response\.found === false/);
  // 卫星定位不再自动固定屏幕位置，提示文案不得宣称“锁定”。
  assert.doesNotMatch(read('common/derive/satellitePass.ets'), /轨道线并锁定|orbit line locked/);
  assert.doesNotMatch(host, /已开启轨道线并锁定目标|orbit line enabled and target locked/);
  assert.match(controller, /handleCalendar\(card/);
  assert.match(controller, /handleAstro\(card/);
  assert.match(controller, /isCalendarSatelliteTransitKind\(kind\)/);
  assert.match(controller, /handleSatelliteTransitLanding/);
  assert.match(host, /isSatelliteTransitKind\(item\.kind\) \? 'sky'/);
  assert.match(host, /handleSatelliteTransitLanding:/);
  assert.doesNotMatch(controller, /@kit\.|@ohos\./);
});
