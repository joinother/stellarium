import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');

function stripModule(src) {
  return stripTypeScriptTypes(
    src
      .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
      .replace(/import\s*\{[\s\S]*?\}\s*from\s*'[^']*'\s*;?\r?\n/g, '')
      .replace(/^import .*\r?\n/gm, '')
      .replaceAll('export ', '')
  );
}
const namesCode = stripModule(read('harmonyos/ets-source/common/derive/satelliteNames.ts'));
const contactsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationContacts.ets'));
const taxonomyCode = stripModule(read('harmonyos/ets-source/common/derive/occultationTaxonomy.ets'));
const eventsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationEvents.ets'));
const plainDerive = namesCode + '\n' + contactsCode + '\n' + taxonomyCode + '\n' + eventsCode;
const api = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
  plainDerive + `; return {
    occultationUtcToken, occultationJdFromId, occultationEclipseId,
    occultationEventFromEclipse, occultationEventFromPlanetaryTransit,
    occultationEventFromForecast,
    occultationEventsFromEclipses, occultationEventWithGeometry,
    occultationGeometryFromMap, occultationMapLayers,
    occultationEventMatchesTypeFilter, occultationEclipseMatchesFilter,
    queryOccultationEvents, occultationNativeEclipseQuery, occultationJumpPlan,
    occultationJumpPlanForEvent, occultationJumpJd, occultationVisibilityHint,
    occultationContactLabel, occultationContactsForOccultationKind,
    occultationContactsSorted, occultationQueryFromLegacyKind, occultationQuery,
    occultationOcculterLabel, occultationTargetTypeLabel, occultationTargetOptions,
    occultationPredictorKind
  };`)(
  (e) => (e.occulter === undefined || e.occulter.length === 0) &&
    ((e.observerPlanet ?? '').trim().toLowerCase() === '' ||
      (e.observerPlanet ?? '').trim().toLowerCase() === 'earth') && (e.kind === 'solar' || e.kind === 'lunar'),
  (e) => {
    if (e.kind === 'lunar') {
      if (e.type === '全食') return 'total';
      if (e.type === '偏食') return 'partial';
      return 'penumbral';
    }
    if (e.type === '环食') return 'annular';
    if (e.type === '偏食') return 'partial';
    return 'total';
  },
  (e, language) => {
    const zh = language.toLowerCase().startsWith('zh');
    if (e.kind === 'lunar') return zh ? '月食' : 'Lunar eclipse';
    return zh ? '日食' : 'Solar eclipse';
  });

const serviceSource = read('harmonyos/ets-source/capability/OccultationEventService.ets');
const controller = read('harmonyos/ets-source/capability/AstroCalcController.ets');
const store = read('harmonyos/ets-source/state/AstroStore.ets');
const feature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const ability = read('harmonyos/ets-source/qability/QAbility.ets');
const catalog = read('src/StelOhosCommandCatalog.hpp');
const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
const locationController = read('harmonyos/ets-source/capability/LocationController.ets');
const panel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');

test('eclipse and transit results adapt to a unified event model', () => {
  const solar = {
    kind: 'solar', type: '全食', jd: 2460000.5, magnitude: 1.012, localVisible: true,
    localMagnitude: 0.98, localSunAltitude: 32.5, centralLat: 25.5, centralLng: 33.2, observerPlanet: 'Earth'
  };
  const event = api.occultationEventFromEclipse(solar, 'zh');
  assert.equal(event.kind, 'solar-eclipse');
  assert.equal(event.subtype, 'total');
  assert.equal(event.target, 'Sun');
  assert.equal(event.occulter, 'Moon');
  assert.equal(event.observerPlanet, 'Earth');
  assert.equal(event.localVisible, true);
  assert.equal(event.localAltitude, 32.5);
  assert.deepEqual(event.bestPoint, { latitude: 25.5, longitude: 33.2 });
  assert.equal(event.geometryAvailable, false);
  assert.equal(event.supportsLocalRecompute, true);
  assert.equal(event.legacyKind, 'solar');
  assert.match(event.id, /^occl:solar-eclipse:sun:moon:\d{8}T\d{6}Z$/);
  assert.ok(Math.abs(api.occultationJdFromId(event.id) - solar.jd) < 1e-5);
  assert.equal(api.occultationJdFromId('bad'), Number.NaN);

  const lunar = { kind: 'lunar', type: '偏食', jd: 2460001.5, visibility: '可见', localMoonAltitude: 22.1, centralLat: 10, centralLng: 20 };
  const lunarEvent = api.occultationEventFromEclipse(lunar, 'zh');
  assert.equal(lunarEvent.kind, 'lunar-eclipse');
  assert.equal(lunarEvent.subtype, 'partial');
  assert.equal(lunarEvent.target, 'Moon');
  assert.equal(lunarEvent.occulter, 'Earth shadow');
  assert.equal(lunarEvent.localVisible, true);
  assert.equal(lunarEvent.bestPoint, undefined);

  const offEarth = { kind: 'solar', type: '全食', jd: 2460002.5, occulter: '木卫一', observerPlanet: 'Jupiter', centralLat: 1, centralLng: 2 };
  const offEvent = api.occultationEventFromEclipse(offEarth, 'zh');
  assert.equal(offEvent.bestPoint, undefined);
  assert.equal(offEvent.supportsLocalRecompute, false);

  const transit = api.occultationEventFromPlanetaryTransit({ planet: 'Venus', jd: 2460003.5, middle: '12:00', sunAltitude: 30, localVisible: true }, 'zh');
  assert.equal(transit.kind, 'planetary-transit');
  assert.equal(transit.target, 'Sun');
  assert.equal(transit.title, 'Venus凌日');
  assert.equal(transit.localVisible, true);
  assert.match(transit.id, /^occl:planetary-transit:sun:venus:/);
  const zhTransit = api.occultationEventFromPlanetaryTransit({
    planet: '水星', jd: 2460003.5, firstContactJd: 2460003.3, lastContactJd: 2460003.7,
    localVisible: false, sunAltitude: -5
  }, 'zh');
  assert.equal(zhTransit.occulterId, 'Mercury');
  assert.equal(zhTransit.ingressJd, 2460003.3);
  assert.equal(zhTransit.egressJd, 2460003.7);
  const transitPlan = api.occultationJumpPlanForEvent(zhTransit, false, 'zh');
  assert.equal(transitPlan.valid, true);
  assert.equal(transitPlan.selectType, 'Planet');
  assert.equal(transitPlan.selectId, 'Mercury');
  assert.equal(transitPlan.selectName, '水星');
  assert.ok(Math.abs(api.occultationJumpJd(transitPlan, 'start') - 2460003.3) < 1e-9);
  assert.ok(Math.abs(api.occultationJumpJd(transitPlan, 'end') - 2460003.7) < 1e-9);
  assert.ok(api.occultationVisibilityHint(zhTransit, 'zh').includes('全球可见'));
  assert.equal(api.occultationVisibilityHint(transit, 'zh'), '');
});

test('event geometry and map layer plan are driven by one generic interface', () => {
  const data = {
    kind: 'solar', cols: 144, rows: 72, grid: '0123',
    centralPath: [[20, 100], [21, 101], [22, 102]],
    centralNorth: [[20, 100], [21, 101]],
    centralSouth: [[20.1, 100], [21.1, 101]],
    greatestLat: 21, greatestLon: 101
  };
  const geometry = api.occultationGeometryFromMap(data);
  assert.equal(geometry.hasGrid, true);
  assert.equal(geometry.centralPath.length, 3);
  assert.equal(geometry.centralNorth.length, 2);
  assert.deepEqual(geometry.greatest, { latitude: 21, longitude: 101 });
  assert.deepEqual(api.occultationMapLayers(data),
    ['partial-fill', 'deep-partial-fill', 'umbra-corridor', 'greatest']);

  const legacySolar = { kind: 'solar', cols: 144, rows: 72, grid: '0123', centralPath: [[20, 100], [21, 101]], greatestLat: 21, greatestLon: 101 };
  assert.deepEqual(api.occultationMapLayers(legacySolar),
    ['partial-fill', 'deep-partial-fill', 'centerline', 'greatest']);
  const besselSolar = { kind: 'solar', besselSamples: [[0, 0, 1]], centralPath: [[20, 100], [21, 101]], greatestLat: 21, greatestLon: 101 };
  assert.equal(api.occultationGeometryFromMap(besselSolar).hasGrid, true);
  assert.deepEqual(api.occultationMapLayers(besselSolar),
    ['partial-fill', 'deep-partial-fill', 'centerline', 'greatest']);
  const lunar = { kind: 'lunar', subLunarPoints: [[10, 20], [11, 21], [12, 22]] };
  assert.deepEqual(api.occultationMapLayers(lunar),
    ['lunar-visible', 'lunar-full-visible', 'lunar-sublunar']);
  assert.deepEqual(api.occultationMapLayers(undefined), []);

  const base = api.occultationEventFromEclipse({ kind: 'solar', jd: 2460000.5 }, 'zh');
  const enriched = api.occultationEventWithGeometry(base, lunar);
  assert.equal(enriched.geometryAvailable, true);
  assert.equal(enriched.geometry.kind, 'lunar-eclipse');
  assert.equal(base.geometryAvailable, false, 'adapter must not mutate the input event');
});

test('query, type filter, local-visibility filter and native query plan work together', () => {
  const events = [
    api.occultationEventFromEclipse({ kind: 'solar', type: '全食', jd: 100, localVisible: true, observerPlanet: 'Earth' }, 'zh'),
    api.occultationEventFromEclipse({ kind: 'lunar', type: '偏食', jd: 200, visibility: '可见', observerPlanet: 'Earth' }, 'zh'),
    api.occultationEventFromEclipse({ kind: 'solar', type: '环食', jd: 300, localVisible: false, observerPlanet: 'Mars' }, 'zh')
  ];
  assert.equal(api.queryOccultationEvents(events, { kinds: ['solar-eclipse'] }).length, 2);
  assert.equal(api.queryOccultationEvents(events, { fromJd: 150, toJd: 250 }).length, 1);
  assert.equal(api.queryOccultationEvents(events, { localVisibleOnly: true }).length, 2);
  assert.equal(api.queryOccultationEvents(events, { observerPlanet: 'earth' }).length, 2);
  assert.equal(api.queryOccultationEvents(events, { limit: 1 }).length, 1);
  assert.equal(api.queryOccultationEvents(events, { kinds: ['lunar'] })[0].jdUtc, 200);

  const solar = { kind: 'solar', type: '全食', jd: 100, localVisible: false };
  assert.equal(api.occultationEclipseMatchesFilter(solar, 1, false), true);
  assert.equal(api.occultationEclipseMatchesFilter(solar, 2, false), false);
  assert.equal(api.occultationEclipseMatchesFilter(solar, 1, true), false);
  assert.equal(api.occultationEclipseMatchesFilter({ kind: 'lunar', type: '半影食', jd: 101 }, 4, false), true);

  const both = api.occultationNativeEclipseQuery({ fromJd: 100, toJd: 200 });
  assert.equal(both.supported, true);
  assert.equal(both.requestKind, 'all');
  assert.ok(both.months >= 3 && both.months <= 60);
  const lunarOnly = api.occultationNativeEclipseQuery({ kinds: ['lunar-eclipse'] });
  assert.equal(lunarOnly.requestKind, 'lunar');
  const mixed = api.occultationNativeEclipseQuery({ kinds: ['solar-eclipse', 'planetary-transit'] });
  assert.equal(mixed.supported, true);
  assert.equal(mixed.requestKind, 'solar');
  assert.deepEqual(mixed.unsupportedKinds, ['planetary-transit']);
  const unsupported = api.occultationNativeEclipseQuery({ kinds: ['satellite-solar-transit'] });
  assert.equal(unsupported.supported, false);
});

test('jump plan preserves best-site, local and lunar rules and generalizes for events', () => {
  const solar = { kind: 'solar', jd: 123.5, centralLat: 25.5, centralLng: 33.2, occulter: undefined };
  const best = api.occultationJumpPlan(solar, false, '日全食');
  assert.equal(best.valid, true);
  assert.equal(best.moveObserver, true);
  assert.equal(best.latitude, 25.5);
  assert.equal(best.longitude, 33.2);
  assert.equal(best.placeLabel, '最佳观测点');
  assert.equal(best.target, 'Sun');
  assert.equal(best.fovDeg, 4.5);
  assert.equal('preRollDays' in best, false);
  const local = api.occultationJumpPlan(solar, true, '日全食');
  assert.equal(local.moveObserver, false);
  assert.equal(local.placeLabel, '');
  const lunar = api.occultationJumpPlan({ kind: 'lunar', jd: 124.5, centralLat: 10, centralLng: 20 }, false, '月全食');
  assert.equal(lunar.moveObserver, false);
  assert.equal(lunar.target, 'Moon');
  assert.equal(lunar.fovDeg, 2.6);
  assert.equal(api.occultationJumpPlan({ kind: 'solar', jd: 0 }, false, '').valid, false);
});

test('stage A wiring reuses existing eclipse service, map layers, controller and CLI', () => {
  assert.match(serviceSource, /eventsFromEclipses/);
  assert.match(serviceSource, /occultationEventWithGeometry/);
  assert.match(controller, /gotoOccultationEvent\(e: EclipseItem/);
  assert.match(controller, /occultationViewFromEclipse\(e, localOnly, label\)/);
  assert.match(controller, /this\.hooks\.executeOccultationView\(request\)/);
  assert.match(controller, /setOccultationLocalVisibleOnly\(enabled: boolean\)/);
  assert.match(store, /occultationLocalVisibleOnly: boolean = false/);
  assert.match(store, /occultationEclipseMatchesFilter\(eclipse, this\.eclipseTypeFilter, this\.occultationLocalVisibleOnly\)/);
  assert.match(store, /filteredPlanetaryTransits\(\): Array<PlanetaryTransitItem>/);
  assert.match(feature, /occultationEventFromEclipse\(e, this\.language\)\.title/);
  assert.match(feature, /@Builder\s+visibilityFilterRow\(\)/);
  assert.match(feature, /\.id\('occultation-filter-' \+ \(visibleOnly \? 'visible' : 'all'\)\)/);
  assert.match(feature, /this\.store\.filteredPlanetaryTransits\(\)/);
  assert.match(feature, /setOccultationLocalVisibleOnly/);
  assert.match(panel, /setOccultationLocalVisibleOnly: \(enabled: boolean\)/);
  assert.match(host, /occultationEventService: OccultationEventService/);
  assert.match(host, /occultationEventCount: totalEventCount/);
  assert.match(host, /stellariumOccultationMapState/);
  assert.match(host, /occultationMapLayers: extraMapLayers/);
  assert.match(host, /private handleGotoOccultationEventCli\(payload: string\)/);
  assert.match(host, /const eclipseIdKind = raw\.indexOf\(':planetary-transit:'\) >= 0/);
  assert.match(host, /if \(!eclipseIdKind && satelliteTool\)/);
  assert.match(host, /if \(!eclipseIdKind && occultationTool\)/);
  assert.match(host, /commandName === 'setOccultationFilter'/);
  assert.match(host, /commandName === 'gotoOccultationEvent'/);
  const eclipseScene = read('harmonyos/ets-source/common/derive/eclipseMapScene.ets');
  assert.match(eclipseScene, /occultationMapLayers\(data\)/);
  assert.match(modal, /occultationGeometryFromMap\(this\.mapData\)/);
  assert.match(eclipseScene, /hasLayer\('partial-fill'\)/);
  assert.match(eclipseScene, /hasLayer\('umbra-corridor'\)/);
  assert.match(ability, /getOccultationEvents/);
  assert.match(ability, /handleOccultationQueryCli/);
  assert.match(ability, /getOccultationMapState/);
  assert.match(ability, /computeOccultationLocal/);
  assert.match(ability, /gotoOccultationEvent/);
  assert.match(ability, /setOccultationFilter/);
  for (const command of ['getOccultationEvents', 'getOccultationEvent', 'computeOccultationLocal',
    'getOccultationMapState', 'setOccultationFilter', 'gotoOccultationEvent']) {
    assert.ok(catalog.includes(command), command);
  }
});

test('eclipse preview location is committed through transient observer helper so the quick-panel title follows', () => {
  assert.match(locationController, /applyTransientObserverLocation\(name: string/);
  assert.match(locationController, /this\.commitLocation\(appliedName, appliedLat, appliedLon, appliedAlt,\s*\n\s*appliedPlanet, safeSource, false, false\)/);
  assert.match(locationController, /if \(persist\) this\.saveObserverLocationToStorage\(\)/);
  assert.match(host, /this\.locationCtl\(\)\.applyTransientObserverLocation\(locationLabel, request\.latitude, request\.longitude/);
  assert.match(host, /this\.locationCtl\(\)\.applyTransientObserverLocation\(safeName, this\.eclipsePreviewSavedLat/);
  assert.match(host, /eclipsePreviewSavedSource/);
  assert.match(host, /eclipsePreviewSavedGpsDetail/);
  const execStart = host.indexOf('private executeOccultationView(');
  assert.ok(execStart >= 0);
  assert.doesNotMatch(host.slice(execStart, host.indexOf('private returnToNowFromLanding(')),
    /callInteractive\('setObserverPlanet'/);
});

test('taxonomy queries, contact roles and unknown kinds stay truthful', () => {
  assert.deepEqual(api.occultationQuery('moon', 'planet'), {
    occulter: 'moon', targetType: 'planet', predictorKind: 'lunar-planet-occultation'
  });
  assert.deepEqual(api.occultationQuery('planet', 'star'), {
    occulter: 'planet', targetType: 'star', predictorKind: 'planet-star-occultation'
  });
  assert.deepEqual(api.occultationQuery('planet', 'satellite'), {
    occulter: 'planet', targetType: 'satellite', predictorKind: 'planet-satellite-occultation'
  });
  assert.deepEqual(api.occultationQueryFromLegacyKind('planet-satellite'), {
    occulter: 'planet', targetType: 'satellite', predictorKind: 'planet-satellite-occultation'
  });
  assert.deepEqual(api.occultationQueryFromLegacyKind('planet-star'), {
    occulter: 'planet', targetType: 'star', predictorKind: 'planet-star-occultation'
  });
  assert.equal(api.occultationQueryFromLegacyKind('legacy-unknown'), undefined);
  assert.deepEqual(api.occultationTargetOptions('moon').map((o) => o.targetType), ['star', 'planet']);
  assert.deepEqual(api.occultationTargetOptions('planet').map((o) => o.targetType), ['star', 'satellite']);
  assert.deepEqual(api.occultationTargetOptions('asteroid').map((o) => o.targetType), ['star']);
  assert.equal(api.occultationPredictorKind('asteroid', 'satellite'), undefined);
  assert.equal(api.occultationOcculterLabel('planet', 'zh'), '行星掩星');
  assert.equal(api.occultationTargetTypeLabel('satellite', 'en'), 'Satellite');

  assert.equal(api.occultationContactLabel('exteriorIngress', 'planetary-transit', '', 'zh'), '凌始外切（初亏）');
  assert.equal(api.occultationContactLabel('interiorIngress', 'planetary-transit', '', 'zh'), '凌始内切');
  assert.equal(api.occultationContactLabel('greatest', 'planetary-transit', '', 'zh'), '凌甚（食甚）');
  assert.equal(api.occultationContactLabel('interiorEgress', 'solar-eclipse', 'annular', 'zh'), '环食终');
  assert.equal(api.occultationContactLabel('interiorIngress', 'lunar-eclipse', 'total', 'zh'), '食既');
  assert.equal(api.occultationContactLabel('penumbralEnd', 'lunar-eclipse', 'penumbral', 'zh'), '半影食终');
  assert.equal(api.occultationContactLabel('disappearance', 'lunar-occultation', '', 'zh'), '掩始（D）');
  assert.equal(api.occultationContactLabel('reappearance', 'planet-star-occultation', '', 'zh'), '掩终（R）');
  assert.equal(api.occultationContactLabel('exteriorIngress', 'lunar-planet-occultation', '', 'zh'), '掩始外切');
  assert.equal(api.occultationContactLabel('exteriorEgress', 'planet-satellite-occultation', '', 'zh'), '掩终外切');
  assert.equal(api.occultationContactLabel('ingress', 'satellite-solar-transit', '', 'zh'), '凌始');
  assert.equal(api.occultationContactLabel('greatest', 'satellite-solar-transit', '', 'zh'), '凌甚');
  // Missing contacts are never fabricated from duration.
  assert.deepEqual(api.occultationContactsForOccultationKind('lunar-occultation', undefined, undefined, undefined), []);
  const sorted = api.occultationContactsSorted([
    { role: 'reappearance', jd: 2460000.52 },
    { role: 'disappearance', jd: 2460000.48 },
    { role: 'greatest', jd: 2460000.5 }
  ]);
  assert.deepEqual(sorted.map((c) => c.role), ['disappearance', 'greatest', 'reappearance']);

  const unknown = api.occultationEventFromForecast({ kind: 'mystery-event', jd: 2460000.5, target: 'X' }, 'zh');
  assert.equal(unknown.kind, 'unknown-occultation');
  assert.equal(unknown.subtype, 'unknown');
  assert.equal(unknown.contacts, undefined);
  assert.ok(!unknown.title.includes('小行星'));

  const planetStar = api.occultationEventFromForecast({
    kind: 'planet-star-occultation', jd: 2460000.5, target: 'Sirius', occulter: 'Jupiter',
    ingressJd: 2460000.49, maxJd: 2460000.5, egressJd: 2460000.51,
    subTargetLatDeg: 12, subTargetLonDeg: 34, sourceKind: 'local'
  }, 'zh');
  assert.equal(planetStar.kind, 'planet-star-occultation');
  assert.equal(planetStar.title, '木星掩 Sirius');
  const planetStarEn = api.occultationEventFromForecast({
    kind: 'planet-star-occultation', jd: 2460000.5, target: 'Sirius', occulter: 'Jupiter'
  }, 'en');
  assert.equal(planetStarEn.title, 'Jupiter occults Sirius');
  assert.deepEqual(planetStar.contacts.map((c) => c.role), ['disappearance', 'greatest', 'reappearance']);
  assert.equal(planetStar.subTargetLatDeg, 12);
});
