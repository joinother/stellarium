import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');

function stripModule(src) {
  return stripTypeScriptTypes(
    src
      .replace(/import\s*\{[\s\S]*?\}\s*from\s*'[^']*'\r?\n/g, '')
      .replace(/^import .*\r?\n/gm, '')
      .replaceAll('export ', '')
  );
}

const eventsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationEvents.ets'));
const mapCode = stripModule(read('harmonyos/ets-source/common/derive/occultationMap.ets'));
const formatCode = stripModule(read('harmonyos/ets-source/common/derive/occultationFormat.ets'));
const api = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
  eventsCode + '\n' + mapCode + '\n' + formatCode + `; return {
    occultationEventFromSatelliteTransit, occultationEventsFromSatelliteTransits,
    occultationEventFromForecast, occultationEventsFromForecasts,
    occultationJumpPlanForEvent, occultationMapOverlay, occultationDayNightTerminator,
    occultationMapColors, occultationEventFilterMatches, defaultOccultationMapLayerFlags,
    splitOccultationRingAtDateline,
    occultationConfidenceLabel, occultationKindLabel,
    satelliteTransitDetailLines, satelliteLocalLines, forecastDetailLines, forecastLocalLines,
    occultationFormatDuration, occultationFormatClock, occultationFormatDateTime
  };`)(
  () => true, () => 'total', () => '日食');

const fixture = JSON.parse(read('scripts/fixtures/occultation-forecast-sample.json'));
const nativeSource = read('src/StelOhosOccultationEngine.cpp');
const coreSource = read('src/core/occultation/OccultationEngine.cpp');
const coreHeader = read('src/core/occultation/OccultationEngine.hpp');
const satelliteController = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
const occultationController = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
const satelliteStoreSource = read('harmonyos/ets-source/state/SatelliteTransitStore.ets');
const occultationStoreSource = read('harmonyos/ets-source/state/OccultationPredictStore.ets');
const nativeHeader = read('src/StelOhosOccultationEngine.hpp');
const catalog = read('src/StelOhosCommandCatalog.hpp');
const ability = read('harmonyos/ets-source/qability/QAbility.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const controller = read('harmonyos/ets-source/capability/AstroCalcController.ets');
const feature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
const satelliteFeature = read('harmonyos/ets-source/panels/astro/features/AstroSatelliteTransits.ets');
const occultationFeature = read('harmonyos/ets-source/panels/astro/features/AstroOccultationCalc.ets');
const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
const preview = read('harmonyos/ets-source/panels/astro/OccultationMapPreview.ets');
const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
const diagramCode = stripModule(read('harmonyos/ets-source/common/derive/occultationDiagram.ets'));
const diagramApi = new Function(diagramCode + '; return { occultationDiagramModel, moonPhaseAtJd };')();
const diagramComponent = read('harmonyos/ets-source/panels/astro/OccultationTransitDiagram.ets');

const satelliteRaw = {
  id: 'occl:satellite-solar-transit:sun:25544:20261215T051243Z',
  kind: 'satellite-solar-transit',
  subtype: 'solar',
  title: 'ISS (ZARYA) 凌日',
  jd: 2461389.717,
  maxJd: 2461389.71717,
  target: 'sun',
  occulter: '25544',
  satelliteId: '25544',
  satelliteName: 'ISS (ZARYA)',
  localVisible: true,
  bestPoint: { latitude: 39.97, longitude: 112.1 },
  nearestDistanceKm: 359.0,
  durationSec: 1.24,
  angularDiameterArcsec: 26.4,
  targetAltitudeDeg: 25.8,
  sunAltitudeDeg: 25.8,
  satelliteAltitudeDeg: 25.8,
  satelliteLit: true,
  shadowState: 'sunlit',
  tleAgeDays: 0.02,
  tleEpoch: '2026-12-15',
  confidence: 'high',
  supportsLocalRecompute: true,
  geometryAvailable: true,
  geometry: {
    centralPath: [[40, 112.1], [41, 113.1]],
    north: [[40.01, 112.1], [41.01, 113.1]],
    south: [[39.99, 112.1], [40.99, 113.1]],
    bestPoint: { latitude: 39.97, longitude: 112.1 }
  },
  source: { provider: 'local-tle-sgp4', product: 'Stellarium satellite transit', version: 'ohos-sgp4',
    license: 'TLE catalog terms', attribution: 'TLE catalog' },
  revision: 'tle-1|geom-1'
};

function buildEvents() {
  const satellite = api.occultationEventFromSatelliteTransit(satelliteRaw, 'zh');
  const [lunar] = api.occultationEventsFromForecasts([fixture.events[0]], 'zh', {
    provider: 'Local sample dataset', product: 'fixture', version: '2026-12-sample-1',
    license: 'CC0-1.0', attribution: 'Stellarium OHOS test fixture'
  });
  const [asteroid] = api.occultationEventsFromForecasts([fixture.events[1]], 'zh', {
    provider: 'Local sample dataset', product: 'fixture', version: '2026-12-sample-1',
    license: 'CC0-1.0', attribution: 'Stellarium OHOS test fixture'
  });
  return { satellite, lunar, asteroid };
}

test('satellite and forecast records adapt to the unified occultation event model', () => {
  const { satellite, lunar, asteroid } = buildEvents();
  assert.equal(satellite.kind, 'satellite-solar-transit');
  assert.equal(satellite.target, 'Sun');
  assert.equal(satellite.occulter, 'ISS (ZARYA)');
  assert.equal(satellite.satelliteId, '25544');
  assert.equal(satellite.localVisible, true);
  assert.equal(satellite.geometryAvailable, true);
  assert.equal(satellite.bands.centralPath.length, 2);
  assert.equal(satellite.bands.north.length, 2);
  assert.equal(satellite.bands.south.length, 2);
  assert.equal(satellite.confidence, 'high');
  assert.equal(satellite.source.provider, 'local-tle-sgp4');
  assert.equal(api.occultationConfidenceLabel(satellite.confidence, 'zh'), '高置信度');

  assert.equal(lunar.kind, 'lunar-occultation');
  assert.equal(lunar.subtype, 'lunar');
  assert.equal(lunar.target, 'SAO 12345');
  assert.equal(lunar.title, '月掩 SAO 12345');
  assert.equal(lunar.supportsLocalRecompute, true);
  assert.equal(lunar.bands.north.length, 3);
  assert.equal(lunar.source.license, 'CC0-1.0');
  assert.equal(lunar.confidence, 'medium');
  assert.equal(asteroid.kind, 'asteroid-occultation');
  assert.equal(asteroid.title, '小行星掩 HIP 54321');
  assert.equal(asteroid.supportsLocalRecompute, true);
  assert.equal(asteroid.confidence, 'high');
  assert.equal(asteroid.rank, 88);
  assert.equal(asteroid.bands.uncertaintyPolygon.length, 4);
  assert.equal(api.occultationKindLabel('lunar-occultation', 'en'), 'Lunar occultation');
});

test('jump plans preserve best-site/local/lunar rules for satellite and forecast events', () => {
  const { satellite, lunar, asteroid } = buildEvents();
  const satBest = api.occultationJumpPlanForEvent(satellite, false, 'zh');
  assert.equal(satBest.valid, true);
  assert.equal(satBest.target, 'Sun');
  assert.equal(satBest.isSolar, true);
  assert.equal(satBest.moveObserver, true);
  assert.equal(satBest.placeLabel, '最近走廊点');
  assert.equal(satBest.latitude, 39.97);
  assert.equal(satBest.preRollDays, 0);
  const satLocal = api.occultationJumpPlanForEvent(satellite, true, 'zh');
  assert.equal(satLocal.moveObserver, false);
  assert.equal(satLocal.placeLabel, '');
  const lunarPlan = api.occultationJumpPlanForEvent(lunar, false, 'zh');
  assert.equal(lunarPlan.target, 'Moon');
  assert.equal(lunarPlan.moveObserver, false);
  assert.equal(lunarPlan.preRollDays, 0);
  const asteroidPlan = api.occultationJumpPlanForEvent(asteroid, false, 'zh');
  assert.equal(asteroidPlan.target, '');
  assert.equal(asteroidPlan.moveObserver, true);
  assert.equal(asteroidPlan.placeLabel, '预报中心点');
  assert.equal(asteroidPlan.latitude, -15);
  const invalid = api.occultationJumpPlanForEvent({ ...satellite, jdUtc: 0 }, false, 'zh');
  assert.equal(invalid.valid, false);
});

test('full-screen map overlay derives bands, selected centerline, layers, filters and terminator', () => {
  const { satellite, lunar, asteroid } = buildEvents();
  const events = [satellite, lunar, asteroid];
  const flags = api.defaultOccultationMapLayerFlags();
  const all = api.occultationMapOverlay(events, satellite.id, 'all', flags, 'zh');
  assert.equal(all.eventCount, 3);
  assert.equal(all.selectedEventId, satellite.id);
  assert.equal(all.selectedIndex, 1);
  assert.equal(all.subtitle, '1 / 3');
  assert.equal(all.empty, false);
  assert.equal(all.polygons.filter((p) => p.layer === 'bands').length, 3);
  assert.ok(all.polylines.some((l) => l.id === 'center-' + satellite.id && l.layer === 'centerline'));
  assert.ok(!all.polylines.some((l) => l.id === 'center-' + asteroid.id));
  assert.ok(all.polylines.some((l) => l.id === 'north-' + satellite.id && l.dashed));
  assert.ok(all.polygons.some((p) => p.id === 'uncertainty-' + asteroid.id));
  assert.ok(!all.markers.some((m) => m.id === 'best-' + satellite.id));
  assert.equal(all.observerRadiusKm, 0);
  assert.ok(all.activeLayers.includes('centerline'));
  assert.ok(all.activeLayers.includes('observer'));
  assert.ok(all.legend.includes('橙=太阳事件'));
  const satMap = api.occultationMapOverlay(events, satellite.id, 'all', flags, 'zh', 50);
  assert.equal(satMap.observerRadiusKm, 50);
  assert.ok(satMap.zoom > 3.2);
  assert.ok(satMap.legend.includes('品红圈=当前搜索半径'));
  assert.ok(!satMap.legend.includes('可见半径'));
  assert.ok(satMap.legend.includes('蓝点=观测点'));
  assert.equal(all.focus.latitude, 39.97);

  const solarOnly = api.occultationMapOverlay(events, asteroid.id, 'solar', flags, 'zh');
  assert.equal(solarOnly.eventCount, 1);
  assert.equal(solarOnly.selectedEventId, satellite.id);
  const lunarOnly = api.occultationMapOverlay(events, lunar.id, 'lunar', flags, 'zh');
  assert.equal(lunarOnly.eventCount, 1);
  assert.equal(lunarOnly.selectedEventId, lunar.id);
  assert.ok(lunarOnly.terminator.length > 0);
  assert.ok(lunarOnly.terminator[0].points.length > 10);
  const asteroidOnly = api.occultationMapOverlay(events, asteroid.id, 'asteroid', flags, 'zh');
  assert.equal(asteroidOnly.eventCount, 1);
  assert.equal(asteroidOnly.selectedEventId, asteroid.id);
  const selectedOnly = api.occultationMapOverlay(events, lunar.id, 'selected', flags, 'zh');
  assert.equal(selectedOnly.eventCount, 1);

  const noLayers = api.occultationMapOverlay(events, asteroid.id, 'all', {
    centerlines: false, bounds: false, uncertainty: false, dayNight: false
  }, 'en');
  assert.ok(!noLayers.polylines.some((l) => l.layer === 'centerline'));
  assert.ok(!noLayers.polygons.some((p) => p.layer === 'uncertainty'));
  assert.ok(!noLayers.activeLayers.includes('centerline'));
  assert.ok(noLayers.legend.includes('Orange = solar'));
  assert.equal(api.occultationEventFilterMatches(satellite, 'solar'), true);
  assert.equal(api.occultationEventFilterMatches(lunar, 'asteroid'), false);
  assert.deepEqual(api.occultationMapColors('asteroid-occultation').line, '#B58CFF');
  const terminator = api.occultationDayNightTerminator(2461395.3333);
  assert.ok(terminator.length > 60);
  assert.ok(terminator.every((p) => p.latitude >= -84 && p.latitude <= 84 && p.longitude >= -180 && p.longitude <= 180));
});

test('detail/local formatters present confidence, contacts, illumination and limited-data warning', () => {
  const { satellite, lunar } = buildEvents();
  const satLines = api.satelliteTransitDetailLines(satelliteRaw, 'zh');
  assert.ok(satLines.some((l) => l.includes('高置信度')));
  assert.ok(satLines.some((l) => l.includes('持续时间')));
  assert.ok(satLines.some((l) => l.includes('卫星受太阳照射')));
  const nearMissLines = api.satelliteTransitDetailLines({
    ...satelliteRaw,
    durationSec: 0,
    separationDeg: 2.35,
    transitRadiusDeg: 0.272,
    targetAzimuthDeg: 225.9,
    satelliteAzimuthDeg: 228.5,
    satelliteSpeedKmS: 7.68,
    nearestDistanceKm: 30.7
  }, 'zh');
  assert.ok(nearMissLines.some((l) => l.includes('未穿目标视面')));
  assert.ok(nearMissLines.some((l) => l.includes('最小角距 2.35°')));
  assert.ok(nearMissLines.some((l) => l.includes('距走廊中心线 30.7 km')));
  assert.ok(nearMissLines.some((l) => l.includes('方位 225.9°')));
  assert.ok(nearMissLines.some((l) => l.includes('速度 7.68 km/s')));
  const localLines = api.satelliteLocalLines({
    ok: true, geometricTransit: true, localVisible: true, ingressJd: 2461389.71716,
    egressJd: 2461389.71717, durationSec: 1.24, targetAltitudeDeg: 25.8, sunAltitudeDeg: 25.8,
    satelliteAltitudeDeg: 25.8, satelliteRangeKm: 520, satelliteAngularDiameterArcsec: 26.4,
    shadowState: 'sunlit', tleAgeDays: 0.02
  }, 'zh');
  assert.ok(localLines[0].includes('本地见凌'));
  assert.ok(localLines.some((l) => l.includes('卫星光照：受照')));
  const missLines = api.satelliteLocalLines({ ok: true, geometricTransit: false, separationDeg: 0.512 }, 'en');
  assert.ok(missLines[0].includes('No transit at this site'));
  const lunarLines = api.forecastLocalLines({
    ok: true, geometricTransit: true, ingressJd: 2461395.3333, egressJd: 2461395.3338,
    durationSec: 42, targetAltitudeDeg: 30, sunAltitudeDeg: -20, moonAltitudeDeg: 30,
    moonIllumination: 0.35, moonLimbModel: 'mean-limb', distanceToCenterKm: 1.2,
    bandKnown: true, inBand: true, uncertaintyKnown: true, inUncertainty: true
  }, 'zh');
  assert.ok(lunarLines.some((l) => l.includes('本地掩始')));
  assert.ok(lunarLines.some((l) => l.includes('平均月缘')));
  assert.ok(lunarLines.some((l) => l.includes('在标称带内')));
  const limited = api.forecastLocalLines({
    ok: true, limitedData: true, targetAltitudeDeg: 20, sunAltitudeDeg: -10
  }, 'en');
  assert.ok(limited[0].includes('visibility and band position only'));
  const asteroidDetail = api.forecastDetailLines(fixture.events[1], 'zh');
  assert.ok(asteroidDetail.some((l) => l.includes('Rank 88')));
  assert.equal(api.occultationFormatDuration(1.24), '1.2 s');
  assert.equal(api.occultationFormatDuration(42), '42.0 s');
});

test('stage B/C native engine, CLI, store, controller, full-screen map and UI modes are wired', () => {
  for (const fn of ['ohosSatelliteTransitEvents', 'ohosSatelliteTransitLocal', 'ohosImportOccultationData',
    'ohosGetOccultationForecasts', 'ohosGetOccultationDataStatus', 'ohosComputeOccultationForecastLocal',
    'ohosGetOccultationBand']) {
    assert.ok(nativeHeader.includes(fn), fn);
    assert.ok(nativeSource.includes(fn), fn);
  }
  assert.ok(nativeSource.includes('gSatTEME'));
  assert.ok(nativeSource.includes('ohosSatelliteTransitEvents'));
  assert.ok(coreSource.includes('kForecastSchema'));
  assert.ok(coreSource.includes('QSaveFile'));
  assert.ok(coreSource.includes('supportsLocalRecompute'));
  assert.ok(coreSource.includes('mean-limb'));
  assert.ok(coreSource.includes('limitedData'));
  assert.ok(coreHeader.includes('struct SatelliteInput'));
  assert.ok(!/plugins\//.test(coreSource) && !/plugins\//.test(coreHeader));
  assert.ok(!coreSource.includes('STELLARIUM_OHOS_OFFLINE'));
  assert.ok(!coreSource.includes('gSatTEME') && !coreSource.includes('SatelliteP'));
  for (const command of ['getSatelliteTransits', 'computeSatelliteTransitLocal', 'importOccultationData',
    'getOccultationForecasts', 'getOccultationDataStatus', 'computeOccultationForecastLocal', 'getOccultationBand',
    'selectOccultationEvent', 'setOccultationMapFilter', 'setOccultationMapLayer']) {
    assert.ok(catalog.includes(command), command);
  }
  assert.match(ability, /commandName === 'getSatelliteTransits'|getSatelliteTransits/);
  assert.match(ability, /computeSatelliteTransitLocal/);
  assert.match(ability, /computeOccultationForecastLocal/);
  assert.match(ability, /waitNativePending/);
  assert.match(ability, /expected eclipse mode 0\.\.2 \(3\/4 deprecated aliases\)/);
  assert.match(ability, /selectOccultationEvent/);
    assert.match(satelliteController, /load\(\): void/);
  assert.match(occultationController, /load\(\): void/);
  assert.match(occultationController, /importContent\(content: string, fileName: string\)/);
  assert.match(satelliteController, /computeLocalForSelected\(\): void/);
  assert.match(occultationController, /computeLocalForSelected\(\): void/);
  assert.match(satelliteController, /probeLocalAt\(latitude: number, longitude: number\): Promise<OccultationGenericProbe \| undefined>/);
  assert.match(satelliteController, /selectEvent\(eventId: string\): void/);
  assert.match(satelliteController, /toggleMapLayer\(layer: string\)/);
  assert.match(host, /pickOccultationForecastAndImport\(\): void/);
  assert.match(host, /pickDocumentToDir\('occultation-forecasts'/);
  assert.match(host, /mapSource: mode >= 3 \? \(mode === 3 \? 'satellite-tle'[\s\S]{0,160}'local-predict' : 'forecast-import'\)/);
  assert.match(host, /satelliteTransitCount: satelliteEvents\.length/);
  assert.match(host, /occultationForecastCount: forecastEvents\.length/);
  assert.match(host, /this\.satelliteTransitCtl\(\)\.jumpToItem\(target, localOnly\)/);
  assert.match(host, /this\.occultationPredictCtl\(\)\.jumpToItem\(target, localOnly\)/);
  assert.match(satelliteFeature, /OccultationEventsPanel\(\{/);
  assert.match(occultationFeature, /OccultationEventsPanel\(\{/);
  assert.doesNotMatch(feature, /OccultationEventsPanel/);
  assert.match(panel, /CalendarEclipsePetalModal\(\{/);
  assert.match(panel, /genericOverlay: this\.mapOverlay\(\)/);
  assert.match(panel, /onProbeGeneric: \(lat: number, lon: number\)/);
  assert.match(panel, /onSelectGenericEvent: \(direction: number\)/);
  assert.match(panel, /onToggleGenericLayer: \(layer: string\)/);
  assert.match(panel, /id\('occultation-satellite-scan'\)/);
  assert.match(panel, /id\('occultation-forecast-import'\)/);
  assert.match(modal, /@Prop @Watch\('onGenericOverlayChanged'\) genericOverlay/);
  assert.match(modal, /renderGenericOverlayPetal\(controller/);
  assert.match(modal, /drawGenericOfflineCanvas\(overlay/);
  assert.match(modal, /occultation-map-filter-/);
  assert.match(modal, /occultation-map-layer-/);
  assert.equal(fixture.schema, 'ohos-occultation-forecast-v1');
  assert.equal(fixture.events.length, 2);
});

test('satellite planet targets adapt, filter and label consistently', () => {
  const planetRaw = {
    ...satelliteRaw,
    id: 'occl:satellite-planet-transit:jupiter:25544:20261215T051243Z',
    kind: 'satellite-planet-transit',
    subtype: 'jupiter',
    title: 'ISS (ZARYA) 凌木星',
    target: 'jupiter',
    targetName: 'Jupiter'
  };
  const planetZh = api.occultationEventFromSatelliteTransit(planetRaw, 'zh');
  assert.equal(planetZh.kind, 'satellite-planet-transit');
  assert.equal(planetZh.title, 'ISS (ZARYA) 凌木星');
  assert.equal(planetZh.target, 'Jupiter');
  const planetEn = api.occultationEventFromSatelliteTransit(planetRaw, 'en');
  assert.equal(planetEn.title, 'ISS (ZARYA) Jupiter transit');
  assert.equal(planetEn.target, 'Jupiter');
  const plan = api.occultationJumpPlanForEvent(planetZh, false, 'zh');
  assert.equal(plan.valid, true);
  assert.equal(plan.target, 'Jupiter');
  assert.equal(plan.isSolar, false);
  assert.equal(plan.moveObserver, true);
  assert.equal(plan.placeLabel, '最近走廊点');
  const planetLines = api.satelliteTransitDetailLines(planetRaw, 'zh');
  assert.ok(planetLines.some((l) => l.includes('卫星凌木星')));
  const planetLinesEn = api.satelliteTransitDetailLines(planetRaw, 'en');
  assert.ok(planetLinesEn.some((l) => l.includes('Satellite Jupiter')));
  const flags = api.defaultOccultationMapLayerFlags();
  const overlay = api.occultationMapOverlay([planetZh], planetZh.id, 'planet', flags, 'zh');
  assert.equal(overlay.eventCount, 1);
  assert.equal(overlay.selectedEventId, planetZh.id);
  assert.equal(api.occultationEventFilterMatches(planetZh, 'planet'), true);
  assert.equal(api.occultationEventFilterMatches(planetZh, 'solar'), false);
  assert.equal(api.occultationMapColors('satellite-planet-transit').line, '#FFD166');
  assert.equal(api.occultationKindLabel('satellite-planet-transit', 'zh'), '卫星凌行星');
  assert.equal(api.occultationKindLabel('satellite-planet-transit', 'en'), 'Satellite planet transit');
});

test('stage B/C list cards open detail pages and search options use a centered popup sheet', () => {
  assert.match(panel, /id\('occultation-satellite-options'\)/);
  assert.match(panel, /id\('occultation-satellite-item-'/);
  assert.match(panel, /id\('occultation-forecast-item-'/);
  assert.match(panel, /id\('occultation-satellite-local-view'\)/);
  assert.match(panel, /id\('occultation-satellite-jump'\)/);
  assert.match(panel, /id\('occultation-forecast-local-view'\)/);
  assert.match(panel, /id\('occultation-forecast-jump'\)/);
  assert.match(panel, /id\('occultation-detail-back'\)/);
  assert.ok(!panel.includes('satelliteDetailCard'));
  assert.ok(!panel.includes('forecastDetailCard'));
  assert.ok(!panel.includes('mapEntryCard'));
  assert.match(panel, /openOccultationDetail\(item\.id \?\? ''\)/);
  assert.match(panel, /closeOccultationDetail\(\)/);
  assert.match(panel, /OccultationMapPreview\(\{/);
  assert.match(panel, /mapOverlay: this\.detailOverlay\(\)/);
  assert.match(panel, /过境详情/);
  assert.match(panel, /预报详情/);
  assert.match(panel, /前往走廊点/);
  assert.match(panel, /前往预报点/);
  assert.match(panel, /本地重算/);

  // centered popup filter sheet modeled on the search-options design
  assert.match(panel, /satelliteOptionsSheet\(\)/);
  assert.match(panel, /forecastOptionsSheet\(\)/);
  assert.match(panel, /ModalScrim\(\{ onDismiss/);
  assert.match(panel, /搜寻选项/);
  assert.match(panel, /id\('occultation-options-sat-' \+ choice\.key\)/);
  assert.match(panel, /id\('occultation-options-target-' \+ choice\.key\)/);
  assert.match(panel, /中国空间站/);
  assert.match(panel, /国际空间站/);
  assert.match(panel, /哈勃望远镜/);
  assert.match(panel, /BlueWalker 3/);
  assert.match(panel, /自定义 \(TLE\)/);
  assert.match(panel, /OCCULTATION_TARGET_CHOICES/);
  for (const target of ['太阳', '月亮', '木星', '土星', '金星', '火星', '水星']) {
    assert.ok(panel.includes(target), target);
  }
  assert.match(panel, /id\('occultation-options-row-radius'\)/);
  assert.match(panel, /id\('occultation-options-row-days'\)/);
  assert.match(panel, /id\('occultation-options-row-orbit'\)/);
  assert.match(panel, /id\('occultation-options-row-version'\)/);
  assert.match(panel, /可见半径/);
  assert.match(panel, /OCCULTATION_VISIBLE_RADIUS_OPTIONS/);
  assert.match(panel, /30, 50, 70, 90, 110, 130/);
  assert.match(panel, /轨道数据/);
  assert.match(panel, /本地 TLE \(SGP4\)/);
  assert.match(panel, /官方星历 \(OEM\)/);
  assert.match(panel, /数据版本/);
  assert.match(panel, /自动（最新）/);
  assert.match(panel, /id\('occultation-options-altitude'\)/);
  assert.match(panel, /Slider\(\{/);
  assert.match(panel, /id\('occultation-options-cancel'\)/);
  assert.match(panel, /id\('occultation-options-confirm'\)/);
  assert.match(panel, /id\('occultation-options-custom'\)/);
  assert.match(panel, /occultation-extra-filter-/);
  assert.match(panel, /applySatelliteSearchOptions\(this\.draftSats\.slice\(\)/);
  assert.match(panel, /setOccultationForecastKindFilter\(this\.draftKindFilter\)/);
  assert.match(panel, /occultation-forecast-filter-/);
  assert.match(panel, /occultation-map-filter-|genericFilters: this\.mapFilters\(\)/);
  assert.match(panel, /return \['all', 'solar', 'lunar', 'planet', 'selected'\]/);

  // inline preview component draws the unified overlay offline and opens the full-screen modal
  assert.match(preview, /export struct OccultationMapPreview/);
  assert.match(preview, /earth_cmap\.png/);
  assert.match(preview, /Canvas\(this\.ctx\)/);
  assert.match(preview, /@Prop @Watch\('onPreviewOverlayChanged'\) mapOverlay/);
  assert.match(preview, /overlay\.polygons/);
  assert.match(preview, /overlay\.polylines/);
  assert.match(preview, /overlay\.terminator/);
  assert.match(preview, /overlay\.markers/);
  assert.match(preview, /overlay\.observerRadiusKm/);
  assert.match(preview, /occultationPreviewCircle/);
  assert.match(preview, /rgba\(255, 105, 205, 0\.13\)/);
  assert.match(preview, /onOpen/);
  assert.match(modal, /buildObserverRadiusRing/);
  assert.match(modal, /overlay\.observerRadiusKm/);
  assert.match(modal, /0xF0FF8ADF/);
  assert.match(modal, /addCircle\(/);
  assert.match(panel, /mapObserverRadiusKm/);
  assert.match(panel, /this\.mapLayerFlags\(\), this\.language, this\.mapObserverRadiusKm\(\)\)/);

  // semantic CLI + controller controls for detail/sheet navigation
  for (const command of ['openOccultationDetail', 'closeOccultationDetail', 'openOccultationOptions',
    'closeOccultationOptions', 'setOccultationSearch']) {
    assert.ok(catalog.includes(command), command);
  }
  assert.match(ability, /openOccultationDetail/);
  assert.match(ability, /closeOccultationDetail/);
  assert.match(ability, /openOccultationOptions/);
  assert.match(ability, /closeOccultationOptions/);
  assert.match(ability, /nativeSat\['targets'\] = query\.targets/);
  assert.match(occultationController, /openDetail\(eventId: string\): void/);
  assert.match(occultationController, /closeDetail\(\): void/);
  assert.match(occultationController, /openOptions\(\): void/);
  assert.match(occultationController, /closeOptions\(\): void/);
  assert.match(satelliteController, /applySearchOptions\(satellites: Array<string>/);
  assert.match(satelliteController, /load\(\): void/);
  assert.match(occultationController, /load\(\): void/);
  assert.match(host, /commandName === 'openOccultationDetail'/);
  assert.match(host, /commandName === 'closeOccultationOptions'/);
  assert.match(host, /openOccultationDetail: \(eventId: string\)/);
  assert.match(host, /occultationExtraDetailOpen/);
  assert.match(host, /occultationOptionsOpen/);
  assert.match(host, /optionsOpen: this\.occultationPredictStore\.optionsOpen/);
  assert.match(modal, /filter === 'planet'/);
  assert.match(panel, /detailTopBar\(/);
  assert.match(panel, /forecastHasBestPoint\(item\)/);
  assert.ok(ability.includes('kind\\|(all|lunar-occultation|asteroid-occultation)'));
  assert.match(host, /this\.occultationPredictCtl\(\)\.setKindFilter\(value\.slice\(5\)\)/);
  const store = read('harmonyos/ets-source/state/AstroStore.ets');
  assert.match(satelliteStoreSource, /days: number = 15/);
  assert.match(occultationStoreSource, /kindFilter: string = 'all'/);
  assert.match(store, /eclipseMode: number = 0/);
  assert.match(satelliteStoreSource, /radiusKm: number = 50/);
  assert.match(satelliteStoreSource, /selectedSats: Array<string> = \['48274', '25544'\]/);
  assert.match(satelliteStoreSource, /targets: Array<string>/);
  assert.match(satelliteStoreSource, /minAltitudeDeg: number/);
});


test('transit diagram model and UI reuse the flyby illustration for list icons and detail heroes', () => {
  const local = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.15,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: true,
    eventJd: 2461393, seed: 42
  });
  assert.equal(local.isTransit, true);
  assert.equal(local.isLunar, false);
  assert.equal(local.diskColor, '#FFF7A6');
  assert.ok(Math.abs(local.trackOffsetRatio) < 1);
  const miss = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 2.2,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: false,
    eventJd: 2461393, seed: 43
  });
  assert.equal(miss.isTransit, false);
  assert.ok(Math.abs(miss.trackOffsetRatio) > 1);
  assert.ok(Math.abs(miss.trackOffsetRatio) <= 3.6);
  // close passes show a smaller target disk (auto-fit FOV) than a true transit
  assert.ok(local.diskRadiusRatio > miss.diskRadiusRatio * 2);
  // satellite angular size relative to target affects marker scale
  const bigSat = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 38, localVisible: true,
    eventJd: 2461393, seed: 44
  });
  const smallSat = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 4, localVisible: true,
    eventJd: 2461393, seed: 44
  });
  assert.ok(bigSat.satelliteMarkerScale > smallSat.satelliteMarkerScale);
  // Moon phase follows the event date (waning crescent on 2027-01-04, near-full on 2026-12-25)
  const crescentJd = Date.UTC(2027, 0, 4, 9) / 86400000 + 2440587.5;
  const fullJd = Date.UTC(2026, 11, 25, 3) / 86400000 + 2440587.5;
  const crescent = diagramApi.moonPhaseAtJd(crescentJd);
  assert.ok(crescent.illumination < 0.2);
  assert.equal(crescent.waxing, false);
  const nearFull = diagramApi.moonPhaseAtJd(fullJd);
  assert.ok(nearFull.illumination > 0.9);
  const lunar = diagramApi.occultationDiagramModel({
    kind: 'lunar-occultation', targetKind: 'moon', separationDeg: -1,
    targetDiameterArcsec: 0, satelliteDiameterArcsec: 0, localVisible: true,
    eventJd: crescentJd, seed: 7
  });
  assert.ok(lunar.moonIllumination < 0.2);
  assert.equal(lunar.moonWaxing, false);
  assert.match(diagramComponent, /drawMoonLitPhase/);
  assert.match(diagramComponent, /ctx\.ellipse\(/);
  assert.equal(lunar.isLunar, true);
  assert.equal(lunar.showStars, true);
  const asteroid = diagramApi.occultationDiagramModel({
    kind: 'asteroid-occultation', targetKind: 'star', separationDeg: -1,
    targetDiameterArcsec: 0, satelliteDiameterArcsec: 0, localVisible: true,
    eventJd: 2461393, seed: 9
  });
  assert.equal(asteroid.isAsteroid, true);
  assert.equal(asteroid.showStars, true);
  assert.match(diagramComponent, /Canvas\(this\.ctx\)/);
  assert.match(diagramComponent, /occultationDiagramModel/);
  assert.match(diagramComponent, /diagramHeight/);
  assert.match(panel, /import \{ OccultationTransitDiagram \} from '\.\/OccultationTransitDiagram'/);
  // diagram is bled into the item background (no nested icon box) and shown as detail hero
  assert.ok(panel.includes('satelliteListCard') && panel.includes('OccultationTransitDiagram({'));
  assert.match(panel, /diagramHeight: 132/);
  assert.match(panel, /bleed: true/);
  assert.match(panel, /diagramRadius: 0/);
  assert.match(panel, /diagramHeight: 136/);
  assert.match(panel, /diagramRadius: UI_RADIUS_CARD/);
  // transit / close pass is item-internal information, not external section headers
  assert.ok(!panel.includes('当前位置可观测'));
  assert.ok(!panel.includes('范围内可观测'));
  assert.match(panel, /private satelliteStatusLabel\(item: SatelliteTransitItem\): string/);
  assert.match(panel, /当前位置可见/);
  assert.match(panel, /近旁经过/);
  assert.match(panel, /this\.satelliteStatusLabel\(item\)/);
  assert.match(panel, /eventJd: item\.jd \?\? 0/);
  // dateline-crossing bands are clipped into proper closed polygons (no open-strip chords)
  const crossingRing = [
    { latitude: 40, longitude: 170 }, { latitude: 40, longitude: -170 },
    { latitude: 39, longitude: -170 }, { latitude: 39, longitude: 170 }
  ];
  const parts = api.splitOccultationRingAtDateline(crossingRing);
  assert.equal(parts.length, 2);
  for (const part of parts) {
    assert.ok(part.length >= 4);
    assert.ok(part.every((pt) => Math.abs(pt.longitude) <= 180 && pt.latitude >= 38.9 && pt.latitude <= 40.1));
  }
  // detail rebuild keyed by selected id so switching events cannot leave stale text
  assert.match(panel, /private satelliteDetailKeys\(\): Array<string>/);
  assert.match(panel, /ForEach\(this\.satelliteDetailKeys\(\)/);
  assert.match(panel, /private forecastDetailKeys\(\): Array<string>/);
  // radius circle uses native MapCircle API with magenta high-contrast style
  assert.match(modal, /controller\.addCircle\(\{/);
  assert.match(modal, /radius: overlay\.observerRadiusKm \* 1000\.0/);
  assert.match(modal, /0x24FF66CC/);
  assert.match(modal, /0xF0FF8ADF/);
  assert.ok(!modal.includes('OHOS_RADIUS'));
  assert.match(preview, /rgba\(255, 105, 205, 0\.13\)/);
  assert.ok(satLegendCheck(api));
  // native precision refinements are present
  assert.match(coreSource, /temeToMeanOfDateMatrix/);
  assert.match(coreSource, /getNutationAngles/);
  assert.match(coreSource, /Mat4d::zrotation\(eqEq\)/);
  assert.match(coreSource, /geodesicDistanceKm/);
  assert.match(coreSource, /Vincenty inverse/);
  // unified celestial sky-plane orientation (north up, east left) + north badge
  const eastMotion = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: true,
    eventJd: 2461393, skyTrackPaDeg: 90, skyOffsetPaDeg: 0, seed: 1
  });
  assert.ok(Math.abs(eastMotion.trackAngleDeg - 180) < 1e-6);
  assert.ok(eastMotion.trackOffsetRatio > 0);
  const northMotion = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: true,
    eventJd: 2461393, skyTrackPaDeg: 0, skyOffsetPaDeg: 90, seed: 1
  });
  assert.ok(Math.abs(northMotion.trackAngleDeg - 270) < 1e-6);
  assert.ok(northMotion.trackOffsetRatio < 0);
  const fallbackA = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: true,
    eventJd: 2461393, skyTrackPaDeg: -1, skyOffsetPaDeg: -1, seed: 1
  });
  const fallbackB = diagramApi.occultationDiagramModel({
    kind: 'satellite-solar-transit', targetKind: 'sun', separationDeg: 0.1,
    targetDiameterArcsec: 1950, satelliteDiameterArcsec: 20, localVisible: true,
    eventJd: 2461393, skyTrackPaDeg: -1, skyOffsetPaDeg: -1, seed: 777
  });
  assert.equal(fallbackA.trackAngleDeg, fallbackB.trackAngleDeg);
  assert.equal(fallbackA.trackOffsetRatio, fallbackB.trackOffsetRatio);
  assert.match(diagramComponent, /drawNorthBadge/);
  assert.match(diagramComponent, /fillText\('N'/);
  assert.match(diagramComponent, /skyTrackPaDeg/);
  assert.match(diagramComponent, /skyOffsetPaDeg/);
  assert.match(panel, /showNorthBadge: true/);
  assert.match(panel, /skyTrackPositionAngleDeg \?\? -1/);
  assert.match(panel, /skyOffsetPositionAngleDeg \?\? -1/);
  assert.match(panel, /private forecastSkyTrackPa\(item: OccultationForecastItem\): number/);
  assert.match(coreSource, /satelliteSkyDirection/);
  assert.match(coreSource, /skyOffsetPositionAngleDeg/);
  assert.match(coreSource, /skyTrackPositionAngleDeg/);
  assert.match(read('harmonyos/ets-source/common/types/StellariumTypes.ets'), /skyTrackPositionAngleDeg\?: number/);
  // planetary transit list cards reuse the immersive transit-diagram style
  const featureSrc = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
  assert.match(featureSrc, /import \{ OccultationTransitDiagram \} from '\.\.\/OccultationTransitDiagram'/);
  assert.match(featureSrc, /kind: 'planetary-transit'/);
  assert.match(featureSrc, /targetKind: 'sun'/);
  assert.match(featureSrc, /separationDeg: transit\.minimumSeparation \?\? -1/);
  assert.match(featureSrc, /targetDiameterArcsec: transit\.targetAngularDiameterArcsec \?\? 0/);
  assert.match(featureSrc, /satelliteDiameterArcsec: transit\.occulterAngularDiameterArcsec \?\? 0/);
  assert.match(featureSrc, /skyTrackPaDeg: transit\.skyTrackPositionAngleDeg \?\? -1/);
  assert.match(featureSrc, /skyOffsetPaDeg: transit\.skyOffsetPositionAngleDeg \?\? -1/);
  assert.match(featureSrc, /private planetaryStatusLabel\(transit: PlanetaryTransitItem\)/);
  assert.match(featureSrc, /当前位置可见/);
  assert.match(featureSrc, /当前地点不可见/);
  assert.match(featureSrc, /bleed: true/);
  assert.match(featureSrc, /diagramHeight: 132/);
  assert.match(read('src/StelMainView.cpp'), /ohosPlanetaryTransitSkyDirection/);
  assert.match(read('src/StelMainView.cpp'), /targetAngularDiameterArcsec/);
  assert.match(read('src/StelMainView.cpp'), /occulterAngularDiameterArcsec/);
});

function satLegendCheck(api) {
  const sat = api.occultationEventFromSatelliteTransit(satelliteRaw, 'zh');
  const ov = api.occultationMapOverlay([sat], sat.id, 'selected', api.defaultOccultationMapLayerFlags(), 'zh', 50);
  return ov.legend.includes('品红圈=当前搜索半径');
}
