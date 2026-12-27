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
const fieldCode = stripModule(read('harmonyos/ets-source/common/derive/sphericalField.ts'));
const eventsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationEvents.ets'));
const viewCode = stripModule(read('harmonyos/ets-source/common/derive/occultationView.ets'));
const mapCode = stripModule(read('harmonyos/ets-source/common/derive/occultationMap.ets'));
const formatCode = stripModule(read('harmonyos/ets-source/common/derive/occultationFormat.ets'));
const api = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
  namesCode + '\n' + contactsCode + '\n' + taxonomyCode + '\n' + fieldCode + '\n' + eventsCode + '\n' + viewCode + '\n' + mapCode + '\n' + formatCode + `; return {
    occultationContactLabel, occultationContactsForOccultationKind, occultationContactsForSatellite, occultationContactsSorted,
    occultationQuery, occultationQueryFromLegacyKind, occultationOcculterLabel,
    occultationTargetTypeLabel, occultationTargetOptions, occultationPredictorKind,
    occultationEventFromSatelliteTransit, occultationEventsFromSatelliteTransits,
    occultationEventFromForecast, occultationEventsFromForecasts,
    occultationEventFromEclipse, occultationJumpPlanForEvent,
    occultationViewFromEclipse, occultationViewFromForecast, occultationViewFromSatellite,
    occultationViewFromPlanetaryTransit, occultationViewFromMapSelection,
    occultationMapOverlay, occultationDayNightTerminator,
    occultationMapColors, occultationEventFilterMatches, defaultOccultationMapLayerFlags,
    splitOccultationRingAtDateline, dashedGeodesicRuns,
    occultationConfidenceLabel, occultationKindLabel,
    satelliteTransitDetailLines, satelliteLocalLines, forecastDetailLines, forecastLocalLines,
    occultationFormatDuration, occultationFormatClock, occultationFormatDateTime,
    planetaryTransitLocalLines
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
const resultCard = read('harmonyos/ets-source/panels/astro/OccultationResultCard.ets');
const resultDetail = read('harmonyos/ets-source/panels/astro/OccultationDetailPage.ets');
const resultDetailModel = read('harmonyos/ets-source/common/derive/occultationDetailModel.ets');
const resultView = read('harmonyos/ets-source/common/derive/occultationResultView.ets');
const preview = read('harmonyos/ets-source/panels/astro/OccultationMapPreview.ets');
const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
const mapChromeSource = read('harmonyos/ets-source/common/derive/mapChrome.ets');
const locationMapSource = read('harmonyos/ets-source/panels/location/LocationFullScreenMap.ets');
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

test('satellite transit titles reuse calendar pass forecast localized satellite names', () => {
  const iss = api.occultationEventFromSatelliteTransit(satelliteRaw, 'zh');
  const cssSource = {
    ...satelliteRaw,
    id: 'occl:satellite-solar-transit:sun:48274:20261215T051243Z',
    satelliteId: '48274',
    satelliteName: 'CSS (TIANHE)',
    satelliteEnglishName: 'CSS (TIANHE)',
    occulter: '48274'
  };
  const hstSource = {
    ...satelliteRaw,
    id: 'occl:satellite-lunar-transit:moon:20580:20261215T051243Z',
    kind: 'satellite-lunar-transit',
    subtype: 'lunar',
    target: 'moon',
    satelliteId: '20580',
    satelliteName: 'HST',
    satelliteEnglishName: 'HST',
    occulter: '20580'
  };
  assert.equal(iss.title, '国际空间站 ISS 凌日');
  assert.equal(api.occultationEventFromSatelliteTransit(cssSource, 'zh').title, '中国空间站 天宫 凌日');
  const hst = api.occultationEventFromSatelliteTransit(hstSource, 'zh');
  assert.equal(hst.title, '哈勃空间望远镜 凌月');
  assert.match(api.satelliteTransitDetailLines(hstSource, 'zh')[0], /哈勃空间望远镜/);
  assert.equal(api.occultationEventFromSatelliteTransit(satelliteRaw, 'en').title, 'ISS (ZARYA) solar transit');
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
  assert.equal('preRollDays' in satBest, false);
  assert.equal(satBest.selectType, 'Satellite');
  assert.equal(satBest.selectId, '25544');
  assert.equal(satBest.selectName, 'ISS (ZARYA)');
  assert.equal(satBest.fovDeg, 4.5);
  assert.ok(Math.abs(satBest.startJd - (satellite.maxJd ?? satellite.jdUtc)) < 1e-9);
  const satLocalEvent = api.occultationEventFromSatelliteTransit({
    ...satelliteRaw, local: { ok: true, ingressJd: 2461389.7169, egressJd: 2461389.7171, durationSec: 1.24 }
  }, 'zh');
  const satLocalPlan = api.occultationJumpPlanForEvent(satLocalEvent, true, 'zh');
  assert.equal(satLocalPlan.moveObserver, false);
  assert.equal(satLocalPlan.placeLabel, '');
  assert.equal(satLocalPlan.startJd, 2461389.71717);
  assert.deepEqual(satLocalEvent.contacts.map((c) => c.role), ['greatest']);
  const satCorridorRequest = api.occultationViewFromSatellite(satelliteRaw, false, 22.5, 113.2, 'zh');
  assert.equal(satCorridorRequest.jd, satellite.jdUtc);
  assert.equal('timeMode' in satCorridorRequest, false);
  assert.equal(satCorridorRequest.siteMode, 'event-best');
  assert.equal(satCorridorRequest.satelliteTrajectory, true);
  assert.equal(satCorridorRequest.selectType, 'Satellite');
  assert.equal(satCorridorRequest.selectId, '25544');
  assert.equal(satCorridorRequest.fovDeg, 4.5);
  assert.equal(satCorridorRequest.latitude, 39.97);
  const satStayRequest = api.occultationViewFromSatellite(satelliteRaw, true, 22.5, 113.2, 'zh');
  assert.equal(satStayRequest.siteMode, 'stay');
  assert.equal(satStayRequest.satelliteTrajectory, true);
  assert.equal(satStayRequest.latitude, 22.5);
  assert.equal(satStayRequest.longitude, 113.2);
  assert.equal(satStayRequest.placeLabel, '');
  assert.equal(satStayRequest.fovDeg, 4.5);
  const satMapRequest = api.occultationViewFromMapSelection(satellite, 30, 100, '地图点', 'zh');
  assert.equal('timeMode' in satMapRequest, false);
  assert.equal(satMapRequest.siteMode, 'map-point');
  assert.equal(satMapRequest.jd, satellite.jdUtc);
  assert.equal(satMapRequest.satelliteTrajectory, true);
  assert.equal(satMapRequest.fovDeg, 4.5);
  assert.equal(satMapRequest.latitude, 30);
  const lunarSatelliteRaw = {
    ...satelliteRaw,
    id: 'occl:satellite-lunar-transit:moon:25544:20261215T051243Z',
    kind: 'satellite-lunar-transit',
    subtype: 'lunar',
    title: 'ISS (ZARYA) 凌月',
    target: 'moon'
  };
  const lunarSatPlan = api.occultationJumpPlanForEvent(
    api.occultationEventFromSatelliteTransit(lunarSatelliteRaw, 'zh'), false, 'zh');
  assert.equal(lunarSatPlan.target, 'Moon');
  assert.equal(lunarSatPlan.isSolar, false);
  assert.equal(lunarSatPlan.fovDeg, 2.6);
  const lunarSatMapRequest = api.occultationViewFromMapSelection(
    api.occultationEventFromSatelliteTransit(lunarSatelliteRaw, 'zh'), 30, 100, '地图点', 'zh');
  assert.equal(lunarSatMapRequest.fovDeg, 2.6);
  assert.equal(lunarSatMapRequest.satelliteTrajectory, true);
  const lunarMapRequest = api.occultationViewFromMapSelection(lunar, 31, 101, '观测点', 'zh');
  assert.equal('timeMode' in lunarMapRequest, false);
  assert.equal(lunarMapRequest.siteMode, 'map-point');
  assert.ok(Math.abs(lunarMapRequest.jd - lunar.jdUtc) < 1e-9);
  assert.equal(lunarMapRequest.selectType, 'Star');
  assert.equal(lunarMapRequest.satelliteTrajectory, false);
  const eclipseEvent = api.occultationEventFromEclipse({
    kind: 'solar', type: '全食', jd: 2460000.5, magnitude: 1.01, observerPlanet: 'Earth'
  }, 'zh');
  const eclipsePreview = api.occultationViewFromMapSelection(eclipseEvent, 35, 110, '测试点', 'zh', 2460000.5);
  assert.equal('timeMode' in eclipsePreview, false);
  assert.equal(eclipsePreview.siteMode, 'map-point');
  assert.equal(eclipsePreview.selectType, 'Planet');
  assert.equal(eclipsePreview.selectId, 'Sun');
  const forecastEndView = api.occultationViewFromForecast({
    id: 'forecast-lunar-end', kind: 'lunar-occultation', jd: 2461395.3, target: 'Zeta Tauri',
    targetId: 'HIP 26451', durationSec: 30, ingressJd: 2461395.299, egressJd: 2461395.301
  }, false, 'end', undefined, 'zh');
  assert.equal('timeMode' in forecastEndView, false);
  assert.equal(forecastEndView.phase, 'end');
  assert.equal(forecastEndView.selectType, 'Star');
  assert.equal(forecastEndView.selectId, 'HIP 26451');
  assert.ok(Math.abs(forecastEndView.jd - 2461395.301) < 1e-9);
  const planetEndView = api.occultationViewFromPlanetaryTransit({
    planet: '水星', jd: 2461400.5, firstContactJd: 2461400.49, middleJd: 2461400.5,
    lastContactJd: 2461400.51, magnitude: 0.0003, minimumSeparation: 0.01, localVisible: true
  }, false, 'end');
  assert.equal('timeMode' in planetEndView, false);
  assert.equal(planetEndView.phase, 'end');
  assert.equal(planetEndView.selectType, 'Planet');
  assert.equal(planetEndView.selectId, 'Mercury');
  assert.equal(planetEndView.target, 'Sun');
  assert.ok(Math.abs(planetEndView.jd - 2461400.51) < 1e-9);
  const lunarPlan = api.occultationJumpPlanForEvent(lunar, false, 'zh');
  assert.equal(lunarPlan.target, 'Moon');
  assert.equal(lunarPlan.moveObserver, false);
  assert.equal('preRollDays' in lunarPlan, false);
  assert.equal(lunarPlan.selectType, 'Star');
  assert.equal(lunarPlan.selectId, 'SAO 12345');
  assert.equal(lunarPlan.selectName, 'SAO 12345');
  assert.ok(Math.abs(lunarPlan.startJd - lunar.jdUtc) < 1e-9);
  const asteroidPlan = api.occultationJumpPlanForEvent(asteroid, false, 'zh');
  assert.equal(asteroidPlan.target, '');
  assert.equal(asteroidPlan.moveObserver, true);
  assert.equal(asteroidPlan.placeLabel, '预报中心点');
  assert.equal(asteroidPlan.latitude, -15);
  assert.equal(asteroidPlan.selectType, 'Star');
  assert.equal(asteroidPlan.selectId, 'HIP 54321');
  assert.equal(asteroidPlan.selectName, 'HIP 54321');
  const [starIdEvent] = api.occultationEventsFromForecasts([{
    kind: 'lunar-occultation', jd: 2461395.3, target: 'Zeta Tauri', targetId: 'HIP 26451', durationSec: 30
  }], 'zh');
  const starIdPlan = api.occultationJumpPlanForEvent(starIdEvent, false, 'zh');
  assert.equal(starIdPlan.selectType, 'Star');
  assert.equal(starIdPlan.selectId, 'HIP 26451');
  assert.equal(starIdPlan.selectName, 'Zeta Tauri');
  const invalid = api.occultationJumpPlanForEvent({ ...satellite, jdUtc: 0 }, false, 'zh');
  assert.equal(invalid.valid, false);
  assert.equal(invalid.selectType, '');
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
  assert.ok(all.polylines.some((l) => l.id === 'north-' + satellite.id && !l.dashed));
  assert.equal(all.polylines.filter((l) => l.id === 'north-' + satellite.id).length, 1);
  assert.equal(all.polylines.filter((l) => l.id === 'south-' + satellite.id).length, 1);
  const bandPolygons = all.polygons.filter((p) => p.layer === 'bands');
  assert.ok(bandPolygons.length > 0);
  assert.ok(bandPolygons.every((p) => p.strokeWidth === 0 && p.strokeColor === '00000000'));
  // Narrow bands (satellite planet transits, asteroid occultations) must draw fill edges
  // on the same geodesic as the solid north/south bound polylines, otherwise high zoom
  // shows the shaded strip separating from the limits.
  assert.ok(bandPolygons.every((p) => p.geodesic === true));
  assert.ok(all.polygons.filter((p) => p.layer === 'uncertainty').every((p) => p.geodesic === true));
  assert.ok(all.polylines.every((l) => l.dashed === false));
  assert.ok(all.polylines
    .filter((l) => l.layer === 'bounds' || l.layer === 'centerline')
    .every((l) => l.geodesic === true));
  assert.ok(all.polylines.filter((l) => l.layer === 'bounds').every((l) => l.width >= 2));
  assert.ok(all.polygons.filter((p) => p.layer === 'dayNight').every((p) => p.geodesic === false));
  const lunarSelected = api.occultationMapOverlay(events, lunar.id, 'selected', flags, 'zh');
  assert.equal(lunarSelected.polylines.filter((l) => l.id === 'north-' + lunar.id).length, 1);
  assert.equal(lunarSelected.polylines.filter((l) => l.id === 'south-' + lunar.id).length, 1);
  assert.ok(all.polygons.some((p) => p.id === 'uncertainty-' + asteroid.id));
  assert.ok(!all.markers.some((m) => m.id === 'best-' + satellite.id));
  assert.equal(all.observerRadiusKm, 0);
  assert.ok(all.activeLayers.includes('centerline'));
  assert.ok(all.activeLayers.includes('observer'));
  assert.ok(all.legend.includes('橙=太阳事件'));
  assert.ok(all.legend.includes('实线=界限'));
  assert.ok(!all.legend.includes('虚线=界限'));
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
  assert.ok(lunarOnly.terminator.every((l) => l.dashed === false));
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
  assert.ok(noLayers.legend.includes('Solid = limits'));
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
    ok: true, geometricTransit: true, localVisible: true, maxJd: 2461389.71717,
    ingressJd: 2461389.71716, egressJd: 2461389.71717, durationSec: 1.24,
    targetAltitudeDeg: 25.8, sunAltitudeDeg: 25.8,
    satelliteAltitudeDeg: 25.8, satelliteRangeKm: 520, satelliteAngularDiameterArcsec: 26.4,
    shadowState: 'sunlit', tleAgeDays: 0.02
  }, 'zh');
  assert.ok(localLines[0].includes('本地凌甚'));
  assert.ok(!localLines[0].includes(' – '));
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

test('dashed geodesic runs follow great-circle edges instead of drifting on narrow bands', () => {
  const a = { latitude: 26.0, longitude: 120.0 };
  const b = { latitude: 26.3, longitude: 122.0 };
  const runs = api.dashedGeodesicRuns([a, b], true);
  assert.ok(runs.length > 0);
  const unit = (p) => {
    const lat = p.latitude * Math.PI / 180;
    const lon = p.longitude * Math.PI / 180;
    return [Math.cos(lat) * Math.cos(lon), Math.cos(lat) * Math.sin(lon), Math.sin(lat)];
  };
  const va = unit(a);
  const vb = unit(b);
  const cross = [
    va[1] * vb[2] - va[2] * vb[1],
    va[2] * vb[0] - va[0] * vb[2],
    va[0] * vb[1] - va[1] * vb[0]
  ];
  const cn = Math.hypot(cross[0], cross[1], cross[2]);
  const nx = cross[0] / cn;
  const ny = cross[1] / cn;
  const nz = cross[2] / cn;
  let drawnDeg = 0;
  for (const run of runs) {
    assert.ok(run.length >= 2);
    for (const p of run) {
      const v = unit(p);
      const outOfPlane = Math.abs(v[0] * nx + v[1] * ny + v[2] * nz);
      const km = Math.asin(Math.min(1, outOfPlane)) * 6371;
      // Must lie on the great-circle arc used by the geodesic polygon edge.
      assert.ok(km < 0.001, `dashed point off great circle by ${km.toFixed(4)} km`);
      // Stay on the minor arc between the two source vertices.
      const along = ((p.longitude - a.longitude) / (b.longitude - a.longitude));
      assert.ok(along >= -1e-6 && along <= 1 + 1e-6);
    }
    for (let i = 1; i < run.length; i++) {
      const p = unit(run[i - 1]);
      const q = unit(run[i]);
      const dot = Math.max(-1, Math.min(1, p[0] * q[0] + p[1] * q[1] + p[2] * q[2]));
      drawnDeg += Math.acos(dot) * 180 / Math.PI;
    }
  }
  // Default 2° dash pattern: exactly one dash across this 2° arc (tiny endpoint tolerance).
  assert.ok(drawnDeg > 1.8 && drawnDeg <= 2.01, `drawn arc ${drawnDeg.toFixed(4)} deg`);

  // Multi-vertex geodesic polyline: every dash point stays on one of the source great-circle arcs.
  const c = { latitude: 27.1, longitude: 123.7 };
  const multi = api.dashedGeodesicRuns([a, b, c], true);
  assert.ok(multi.length > 0);
  const segCross = (p, q) => {
    const u = unit(p);
    const v = unit(q);
    const cr = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
    const n = Math.hypot(cr[0], cr[1], cr[2]);
    return n > 1e-12 ? [cr[0] / n, cr[1] / n, cr[2] / n] : [0, 0, 1];
  };
  const n1 = segCross(a, b);
  const n2 = segCross(b, c);
  for (const run of multi) {
    for (const pt of run) {
      const v = unit(pt);
      const d1 = Math.asin(Math.min(1, Math.abs(v[0] * n1[0] + v[1] * n1[1] + v[2] * n1[2]))) * 6371;
      const d2 = Math.asin(Math.min(1, Math.abs(v[0] * n2[0] + v[1] * n2[1] + v[2] * n2[2]))) * 6371;
      assert.ok(Math.min(d1, d2) < 0.001, `multi-segment dashed point off arc by ${Math.min(d1, d2).toFixed(4)} km`);
    }
  }
  // Planar mode keeps straight lat/lon interpolation for non-geodesic lines.
  const planar = api.dashedGeodesicRuns([a, b], false);
  const mid = planar[0][Math.floor(planar[0].length / 2)];
  assert.ok(Math.abs(mid.latitude - (a.latitude + (b.latitude - a.latitude) *
    (mid.longitude - a.longitude) / (b.longitude - a.longitude))) < 1e-6);

  assert.match(modal, /dashedGeodesicRuns/);
  assert.match(modal, /dashedOverlayRuns\(line\.points, line\.geodesic\)/);
  assert.ok(!modal.includes('a.latitude + dLat * t'));
});

test('OEM-first satellite source flows through events, detail lines and local lines with TLE fallback intact', () => {
  const oemRaw = {
    ...satelliteRaw,
    propagationSource: 'oem',
    oemAvailable: true,
    oemActive: true,
    oemSource: 'CMSE / BACC 官方 OEM',
    oemFrame: 'EME2000',
    oemTimeSystem: 'UTC',
    oemValidUntilUtc: '2026-12-23 00:00 UTC',
    oemPoints: 2521,
    oemSegments: 3,
    oemUserImported: false,
    confidence: 'high',
    revision: 'oem-2461403.5|geom-1',
    source: {
      provider: 'oem-hermite', product: 'CCSDS OEM high-precision ephemeris',
      version: 'oem-hermite|EME2000|UTC', license: 'CCSDS OEM official ephemeris',
      attribution: 'CMSE / BACC 官方 OEM'
    }
  };
  const oemEvent = api.occultationEventFromSatelliteTransit(oemRaw, 'zh');
  assert.equal(oemEvent.propagationSource, 'oem');
  assert.equal(oemEvent.oemSource, 'CMSE / BACC 官方 OEM');
  assert.equal(oemEvent.oemValidUntilUtc, '2026-12-23 00:00 UTC');
  assert.equal(oemEvent.source.provider, 'oem-hermite');
  const oemLines = api.satelliteTransitDetailLines(oemRaw, 'zh');
  assert.ok(oemLines.some((l) => l.includes('轨道数据：OEM 高精度') && l.includes('CMSE / BACC 官方 OEM')));
  assert.ok(oemLines.some((l) => l.includes('EME2000/UTC') && l.includes('2026-12-23 00:00 UTC')));
  assert.ok(oemLines.some((l) => l.includes('高置信度')));
  assert.ok(!oemLines.some((l) => l.includes('TLE 历元')));
  assert.ok(!oemLines.some((l) => l.includes('TLE 较旧')));
  const oemEn = api.satelliteTransitDetailLines(oemRaw, 'en');
  assert.ok(oemEn.some((l) => l.includes('Orbit data: OEM high precision') && l.includes('CMSE / BACC')));
  assert.ok(!oemEn.some((l) => l.includes('TLE epoch')));

  const hybridRaw = {
    ...oemRaw,
    propagationSource: 'hybrid',
    confidence: 'medium',
    revision: 'oem-2461403.5|geom-1'
  };
  const hybridLines = api.satelliteTransitDetailLines(hybridRaw, 'zh');
  assert.ok(hybridLines.some((l) => l.includes('OEM + TLE 混合') && l.includes('中置信度')));
  assert.ok(!hybridLines.some((l) => l.includes('TLE 较旧')));

  const tleRaw = { ...satelliteRaw, tleAgeDays: 12.5, confidence: 'low' };
  const tleLines = api.satelliteTransitDetailLines(tleRaw, 'zh');
  assert.ok(tleLines.some((l) => l.includes('TLE 历元')));
  assert.ok(tleLines.some((l) => l.includes('TLE 较旧')));
  const tleEvent = api.occultationEventFromSatelliteTransit(tleRaw, 'zh');
  assert.ok(!('propagationSource' in tleEvent) || tleEvent.propagationSource !== 'oem');

  const oemLocal = api.satelliteLocalLines({
    ok: true, geometricTransit: true, localVisible: true, maxJd: 2461389.71717,
    durationSec: 1.24, targetAltitudeDeg: 25.8, sunAltitudeDeg: 25.8,
    satelliteAltitudeDeg: 25.8, satelliteRangeKm: 520, satelliteAngularDiameterArcsec: 26.4,
    shadowState: 'sunlit', propagationSource: 'oem', oemActive: true,
    oemSource: 'NASA JSC TOPO OEM', oemFrame: 'EME2000', oemTimeSystem: 'UTC',
    oemValidUntilUtc: '2026-12-24 00:00 UTC', confidence: 'high'
  }, 'zh');
  assert.ok(oemLocal.some((l) => l.includes('轨道数据：OEM 高精度') && l.includes('NASA JSC TOPO OEM')));
  assert.ok(oemLocal.some((l) => l.includes('高置信度')));
  assert.ok(!oemLocal.some((l) => l.includes('TLE 年龄')));

  const tleLocal = api.satelliteLocalLines({ ok: true, geometricTransit: true, maxJd: 2461389.71717,
    durationSec: 1.24, shadowState: 'sunlit', tleAgeDays: 0.02 }, 'zh');
  assert.ok(tleLocal.some((l) => l.includes('TLE 年龄')));

  assert.match(coreHeader, /struct SatelliteOemInfo/);
  assert.match(coreHeader, /oemCoversJd/);
  assert.ok(coreSource.includes('propagationSourceForTimes'));
  assert.ok(coreSource.includes('confidenceForSource'));
  assert.ok(coreSource.includes('oem-hermite'));
  assert.ok(coreSource.includes('appendSatelliteOemFields(event, sat, propagationSource, maxJd)'));
  assert.ok(coreSource.includes('event["bestJd"] = bestAroundJd'));
  assert.ok(coreSource.includes('satelliteRevision') && coreSource.includes('sat.oem.catalogEpoch'));
  assert.ok(coreSource.includes('oemCatalogEpoch'));
  assert.ok(nativeSource.includes('sat->getOemTrack()'));
  assert.ok(nativeSource.includes('StationOemEphemeris::evaluateTeme'));
  assert.ok(nativeSource.includes('out.oemCoversJd'));
  assert.ok(nativeSource.includes('oemActiveNow'));
  assert.match(satelliteController, /raw\.satellites/);
  assert.match(satelliteStoreSource, /oemStatus/);
  assert.match(panel, /satelliteOemStatusSummary\(\)/);
  assert.match(resultView, /satelliteOrbitSourceText\(item, language\)/);
  assert.doesNotMatch(panel, /OEM\) · 未接入/);
  assert.doesNotMatch(panel, /OEM 尚未接入/);
});

test('stage B/C native engine, CLI, store, controller, full-screen map and UI modes are wired', () => {
  for (const fn of ['ohosSatelliteTransitEvents', 'ohosSatelliteTransitLocal', 'ohosImportOccultationData',
    'ohosRemoveOccultationData', 'ohosGetOccultationForecasts', 'ohosGetOccultationDataStatus',
    'ohosComputeOccultationForecastLocal', 'ohosGetOccultationBand']) {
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
    'removeOccultationData', 'getOccultationForecasts', 'getOccultationDataStatus',
    'computeOccultationForecastLocal', 'getOccultationBand', 'selectOccultationEvent',
    'setOccultationMapFilter', 'setOccultationMapLayer']) {
    assert.ok(catalog.includes(command), command);
  }
  assert.ok(coreSource.includes('removeForecastData'));
  assert.ok(coreHeader.includes('removeForecastData'));
  assert.ok(nativeSource.includes('occultation::removeForecastData'));
  assert.ok(read('src/StelMainView.cpp').includes('commandName == "removeOccultationData"'));
  assert.match(occultationController, /removeImportedData\(\): void/);
  assert.match(occultationController, /removeOccultationData/);
  assert.match(panel, /id\('occultation-forecast-delete'\)/);
  assert.match(panel, /removeImportedForecastData/);
  assert.match(panel, /externalCount/);
  assert.match(occultationStoreSource, /externalCount: number = 0/);
  assert.match(occultationFeature, /removeImportedForecastData/);
  assert.match(read('harmonyos/ets-source/panels/astro/AstroPanel.ets'), /removeImportedForecastData/);
  assert.match(host, /removeImportedForecastData/);
  assert.match(host, /occultationPredictCtl\(\)\.removeImportedData\(\)/);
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
  assert.match(satelliteController, /probeLocalAt\(latitude: number, longitude: number, itemOverride\?: SatelliteTransitItem\): Promise<OccultationGenericProbe \| undefined>/);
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
  assert.match(resultDetail, /CalendarEclipsePetalModal\(\{/);
  assert.match(resultDetail, /mapMode: 'generic'/);
  assert.match(resultDetail, /genericOverlay: this\.modalOverlay\(\)/);
  assert.match(resultDetail, /onProbeGeneric: this\.onProbeMapLocation/);
  assert.match(resultDetail, /onSelectGenericEvent: this\.onSelectMapEvent/);
  assert.match(resultDetail, /onToggleGenericLayer: \(layer: string\): void => \{ this\.toggleLayer\(layer\) \}/);
  assert.match(panel, /onProbeMapLocation: \(lat: number, lon: number\)/);
  assert.match(panel, /onSelectMapEvent: \(direction: number\)/);
  assert.match(panel, /onToggleMapLayer: \(layer: string\)/);
  assert.match(panel, /id\('occultation-satellite-scan'\)/);
  assert.match(panel, /id\('occultation-forecast-import'\)/);
  assert.match(modal, /@Prop @Watch\('onGenericOverlayChanged'\) genericOverlay/);
  assert.match(modal, /renderGenericOverlayPetal\(controller/);
  assert.match(modal, /localGlobeSupport/);
  assert.match(modal, /localGlobeAllowed/);
  assert.match(modal, /MapHeaderRow/);
  assert.match(modal, /topGlassPanel\(\)/);
  assert.match(modal, /legendContent\(\)/);
  assert.doesNotMatch(modal, /safeTop\(\) \+ 64/);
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
  assert.equal(planetZh.title, '国际空间站 ISS 凌木星');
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
  assert.equal(overlay.selectedJd, planetZh.jdUtc);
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
  assert.match(resultDetailModel, /occultation-satellite-local-view/);
  assert.match(resultDetailModel, /occultation-satellite-jump/);
  assert.match(resultDetailModel, /occultation-forecast-local-view/);
  assert.match(resultDetailModel, /occultation-forecast-jump/);
  assert.match(resultDetail, /id\('occultation-detail-back'\)/);
  assert.match(resultDetail, /\.id\(spec\.id\)/);
  assert.match(resultDetail, /private actionRowKey\(row: OccultationDetailActionRow\): string/);
  assert.match(resultDetail, /=> this\.actionRowKey\(row\)/);
  assert.ok(!panel.includes('satelliteDetailCard'));
  assert.ok(!panel.includes('forecastDetailCard'));
  assert.ok(!panel.includes('mapEntryCard'));
  assert.match(panel, /openOccultationDetail\(item\.id \?\? ''\)/);
  assert.match(panel, /closeOccultationDetail\(\)/);
  assert.match(resultDetail, /OccultationMapPreview\(\{/);
  assert.match(panel, /OccultationDetailPage\(\{/);
  assert.match(panel, /mapEventsProvider:/);
  assert.match(resultDetailModel, /过境详情/);
  assert.match(resultDetailModel, /掩星预报详情/);
  assert.match(resultDetailModel, /前往走廊点/);
  assert.match(resultDetailModel, /查看开始/);
  assert.match(resultDetailModel, /查看结束/);
  assert.match(resultDetailModel, /本地重算/);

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
  assert.match(panel, /TLE \/ SGP4 回退/);
  assert.match(panel, /OEM 优先/);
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
  assert.match(panel, /id\('occultation-predict-target-' \+ option\.targetType\)/);
  assert.match(panel, /被掩天体类型/);
  assert.match(panel, /occultationOcculters\(\)/);
  assert.ok(!panel.includes('occultation-forecast-filter-'));
  assert.match(resultDetail, /genericFilters: this\.model\.mapFilters/);
  assert.match(panel, /OCCULTATION_SATELLITE_MAP_FILTERS: Array<string> = \['all', 'solar', 'lunar', 'planet', 'selected'\]/);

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
  assert.match(modal, /buildMapGeodesicCircle/);
  assert.match(modal, /overlay\.observerRadiusKm/);
  assert.match(modal, /0xF0FF8ADF/);
  assert.match(modal, /addCircle\(/);
  assert.match(panel, /mapObserverRadiusKm/);
  assert.match(panel, /mapRadiusKm: this\.mapObserverRadiusKm\(\)/);
  assert.match(resultDetail, /this\.layerFlags\(\), this\.language, this\.model\.mapRadiusKm/);

  // semantic CLI + controller controls for detail/sheet navigation
  for (const command of ['openOccultationDetail', 'closeOccultationDetail', 'openOccultationMap', 'closeOccultationMap',
    'openOccultationOptions', 'closeOccultationOptions', 'setOccultationSearch']) {
    assert.ok(catalog.includes(command), command);
  }
  assert.match(ability, /openOccultationDetail/);
  assert.match(ability, /closeOccultationDetail/);
  assert.match(ability, /openOccultationMap/);
  assert.match(ability, /closeOccultationMap/);
  assert.match(ability, /openOccultationOptions/);
  assert.match(ability, /closeOccultationOptions/);
  assert.match(host, /commandName === 'openOccultationMap'/);
  assert.match(host, /this\.occultationPredictStore\.mapOpen = open/);
  assert.match(host, /setOccultationMapOpen: \(open: boolean\) =>/);
  assert.match(panel, /onMapOpenChange: \(open: boolean\): void => \{ this\.host\.setOccultationMapOpen\(open\) \}/);
  assert.match(resultDetail, /onOpen: \(\) => \{ this\.setMapVisible\(true\) \}/);
  assert.match(occultationStoreSource, /mapOpen: boolean = false/);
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
  assert.match(resultDetail, /private detailTopBar\(\)/);
  assert.match(panel, /forecastHasBestPoint\(item\)/);
  assert.ok(ability.includes('kind\\|(all|lunar-occultation|lunar-planet-occultation|planet-star-occultation|planet-satellite-occultation|asteroid-occultation'));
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
  assert.equal(lunar.isLunarOccultation, true);
  assert.equal(lunar.showStars, true);
  const lunarCenter = diagramApi.occultationDiagramModel({
    kind: 'lunar-occultation', targetKind: 'star', separationDeg: 0,
    targetDiameterArcsec: 0, satelliteDiameterArcsec: 0, occulterDiameterArcsec: 1900,
    localVisible: true, eventJd: crescentJd, seed: 7
  });
  const lunarChord = diagramApi.occultationDiagramModel({
    kind: 'lunar-occultation', targetKind: 'star', separationDeg: 0.12,
    targetDiameterArcsec: 0, satelliteDiameterArcsec: 0, occulterDiameterArcsec: 1900,
    localVisible: true, eventJd: crescentJd, seed: 7
  });
  assert.ok(Math.abs(lunarCenter.trackOffsetRatio) < 1e-9);
  assert.ok(Math.abs(lunarChord.trackOffsetRatio) > 0.3 && Math.abs(lunarChord.trackOffsetRatio) < 0.6);
  assert.equal(lunarChord.isTransit, true);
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
  assert.match(resultDetail, /import \{ OccultationTransitDiagram \} from '\.\/OccultationTransitDiagram'/);
  // diagram is bled into the item background (no nested icon box) and shown as detail hero
  assert.ok(panel.includes('OccultationResultCard({'));
  assert.match(resultCard, /diagramHeight: this\.cardHeight/);
  assert.match(resultCard, /bleed: true/);
  assert.match(resultCard, /diagramRadius: 0/);
  assert.match(resultDetail, /diagramHeight: 176/);
  assert.match(resultDetail, /diagramRadius: UI_RADIUS_CARD/);
  // transit / close pass is item-internal information, not external section headers
  assert.ok(!panel.includes('当前位置可观测'));
  assert.ok(!panel.includes('范围内可观测'));
  assert.match(panel, /private satelliteStatusLabel\(item: SatelliteTransitItem\): string/);
  assert.match(resultView, /当前位置可见/);
  assert.match(resultView, /近旁经过/);
  assert.match(panel, /occultationSatelliteStatusLabel\(item, this\.language\)/);
  assert.match(resultView, /eventJd: item\.jd \?\? 0/);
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
  // detail is mounted directly (not ForEach-keyed on store revision): auto sync /
  // auto lunar updates must not destroy the detail bindContentCover and close an open detail map
  assert.match(panel, /this\.satelliteDetailView\(this\.selectedSatellite\(\) as SatelliteTransitItem\)/);
  assert.match(panel, /this\.forecastDetailView\(this\.selectedForecast\(\) as OccultationForecastItem\)/);
  assert.ok(!panel.includes('satelliteDetailKeys'));
  assert.ok(!panel.includes('forecastDetailKeys'));
  // radius circle uses native MapCircle API with magenta high-contrast style
  assert.match(modal, /controller\.addCircle\(\{/);
  assert.match(modal, /radius: scene\.observerRadiusKm \* 1000\.0/);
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
  assert.match(resultDetail, /showNorthBadge: true/);
  assert.match(resultView, /skyTrackPositionAngleDeg \?\? -1/);
  assert.match(resultView, /skyOffsetPositionAngleDeg \?\? -1/);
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

test('lunar-planet and planet-satellite events adapt, filter, label and jump correctly', () => {
  const source = {
    provider: 'local-planet-ephemeris', product: 'predictor', version: 'v1',
    license: 'bundled', attribution: 'offline'
  };
  const [lunarPlanet] = api.occultationEventsFromForecasts([{
    id: 'occl:lunar-planet-occultation:jupiter:moon:20261217T000000Z',
    kind: 'lunar-planet-occultation', sourceKind: 'local', jd: 2461392.5,
    target: 'Jupiter', occulter: 'Moon', targetMag: -2.2, targetAngularDiameterArcsec: 38.5,
    occulterAngularDiameterArcsec: 1920, separationArcsec: 420, localVisible: true,
    targetAltitudeDeg: 35, sunAltitudeDeg: -15, moonIllumination: 0.4, nearGraze: false,
    durationSec: 1800, confidence: 'high', ingressJd: 2461392.49, egressJd: 2461392.51
  }], 'zh', source);
  assert.equal(lunarPlanet.kind, 'lunar-planet-occultation');
  assert.equal(lunarPlanet.subtype, 'planet');
  assert.equal(lunarPlanet.title, '月掩 Jupiter');
  assert.equal(lunarPlanet.supportsLocalRecompute, false);
  assert.equal(lunarPlanet.bands.north.length, 0);
  assert.equal(api.occultationEventFilterMatches(lunarPlanet, 'lunar'), true);
  assert.equal(api.occultationEventFilterMatches(lunarPlanet, 'planet'), false);
  assert.equal(api.occultationKindLabel('lunar-planet-occultation', 'zh'), '月掩行星');
  assert.equal(api.occultationKindLabel('lunar-planet-occultation', 'en'), 'Lunar planet occultation');
  assert.equal(api.occultationMapColors('lunar-planet-occultation').line, '#9ADBFF');
  const lpJump = api.occultationJumpPlanForEvent(lunarPlanet, false, 'zh');
  assert.equal(lpJump.valid, true);
  assert.equal(lpJump.target, 'Moon');
  assert.equal(lpJump.moveObserver, false);
  assert.equal(lpJump.fovDeg, 2.6);
  assert.equal('preRollDays' in lpJump, false);
  assert.equal(lpJump.startJd, 2461392.49);
  assert.equal(lpJump.selectType, 'Planet');
  assert.equal(lpJump.selectId, 'Jupiter');
  assert.equal(lpJump.selectName, 'Jupiter');

  const [planetSat] = api.occultationEventsFromForecasts([{
    id: 'occl:planet-satellite-occultation:io:jupiter:20261217T001000Z',
    kind: 'planet-satellite-occultation', sourceKind: 'local', jd: 2461392.5069,
    target: 'Io', occulter: 'Jupiter', targetAngularDiameterArcsec: 1.1,
    occulterAngularDiameterArcsec: 40.2, separationArcsec: 120, localVisible: true,
    targetAltitudeDeg: 42, sunAltitudeDeg: -20, durationSec: 2400, confidence: 'high'
  }], 'zh', source);
  assert.equal(planetSat.kind, 'planet-satellite-occultation');
  assert.equal(planetSat.subtype, 'planet-satellite');
  assert.equal(planetSat.title, '木星掩 Io');
  assert.equal(planetSat.target, 'Io');
  assert.equal(planetSat.occulter, 'Jupiter');
  assert.equal(planetSat.supportsLocalRecompute, false);
  assert.equal(api.occultationEventFilterMatches(planetSat, 'planet'), true);
  assert.equal(api.occultationEventFilterMatches(planetSat, 'lunar'), false);
  assert.equal(api.occultationKindLabel('planet-satellite-occultation', 'zh'), '行星掩卫星');
  assert.equal(api.occultationKindLabel('planet-satellite-occultation', 'en'), 'Planet-satellite occultation');
  assert.equal(api.occultationMapColors('planet-satellite-occultation').line, '#FFD166');
  const psJump = api.occultationJumpPlanForEvent(planetSat, false, 'zh');
  assert.equal(psJump.valid, true);
  assert.equal(psJump.target, 'Jupiter');
  assert.equal(psJump.moveObserver, false);
  assert.equal(psJump.fovDeg, 2.6);
  assert.equal('preRollDays' in psJump, false);
  assert.equal(psJump.selectType, 'Planet');
  assert.equal(psJump.selectId, 'Io');
  assert.equal(psJump.selectName, 'Io');

  const lpLines = api.forecastDetailLines({
    kind: 'lunar-planet-occultation', sourceKind: 'local', jd: 2461392.5,
    target: 'Jupiter', occulter: 'Moon', targetAngularDiameterArcsec: 38.5,
    occulterAngularDiameterArcsec: 1920, separationArcsec: 420, note: 'lunar mean limb'
  }, 'zh');
  assert.ok(lpLines.some((l) => l.includes('目标视直径 38.5″')));
  assert.ok(lpLines.some((l) => l.includes('最小角距 420.00″')));
  assert.ok(lpLines.some((l) => l.includes('本机端侧计算')));
  assert.ok(!lpLines.some((l) => l.includes('数据不足')));
  const psLines = api.forecastDetailLines({
    kind: 'planet-satellite-occultation', sourceKind: 'local', jd: 2461392.5069,
    target: 'Io', occulter: 'Jupiter', targetAngularDiameterArcsec: 1.1,
    occulterAngularDiameterArcsec: 40.2, separationArcsec: 120
  }, 'en');
  assert.ok(psLines.some((l) => l.includes('Min separation 120.00″')));
  assert.ok(psLines.some((l) => l.includes('Computed locally on device')));
});

test('occultation map modal fixes centerline alpha, night theme, radius framing, reset and external navigation', () => {
  // 6-digit RRGGBB overlay colors (centerlines / bounds) must stay opaque on MapKit.
  assert.match(modal, /if \(clean\.length === 6\) return \(0xFF000000 \| value\) >>> 0/);
  const start = modal.indexOf('function argbFromOverlayColor');
  const end = modal.indexOf('function overlayPointsToLatLngs', start);
  assert.ok(start > 0 && end > start);
  const argb = new Function(stripTypeScriptTypes(modal.slice(start, end)) + '; return argbFromOverlayColor;')();
  assert.equal(argb('#9ADBFF'), (0xFF000000 | 0x9ADBFF) >>> 0);
  assert.equal(argb('#FFD166'), (0xFF000000 | 0xFFD166) >>> 0);
  assert.equal(argb('#264FA8FF'), 0x264FA8FF >>> 0);

  // Night mode: modal chrome uses theme-aware surfaces and text slots.
  assert.match(modal, /private overlayBg\(\): string/);
  assert.match(modal, /this\.c\.isNight \? 'rgba\(26, 7, 5, 0\.86\)'/);
  assert.match(modal, /this\.overlayBgStrong\(\)/);
  assert.match(modal, /this\.overlayBgSoft\(\)/);
  assert.match(modal, /private pageBg\(\): string/);
  assert.match(modal, /this\.c\.text/);
  assert.match(modal, /this\.c\.onAccent/);
  assert.match(modal, /this\.c\.mapNightTint/);
  assert.match(modal, /backgroundColor\(this\.c\.mapNightTint\)/);
  assert.match(modal, /hitTestBehavior\(HitTestMode\.None\)/);
  assert.doesNotMatch(modal, /'#F2F6FF'|'#DCE7F8'|'#EEF4FF'|'#9FB3CC'|'#EBF2FC'/);
  assert.match(modal, /fontColor\(this\.c\.onAccent\)/);
  assert.match(modal, /backgroundColor\(this\.c\.accent\)/);
  assert.match(resultCard, /nightMode: this\.c\.isNight/);
  assert.match(resultDetail, /nightMode: this\.c\.isNight/);
  assert.match(read('harmonyos/ets-source/common/derive/occultationDiagram.ets'), /nightMode\?: boolean/);
  assert.match(diagramComponent, /@Prop @Watch\('onDiagramKeyChanged'\) nightMode: boolean/);
  assert.match(diagramComponent, /this\.nightMode \?/);
  assert.ok(!panel.includes("'#EBF2FC'") && !panel.includes("'#9FB3CC'"));
  assert.ok(!panel.includes("'#F2F6FF'"));
  assert.match(diagramComponent, /this\.nightMode \? 'rgba\(26, 6, 6, 0\.72\)'/);

  // Map default range fits the selected observer search radius on load and when radius changes.
  assert.match(modal, /private radiusZoom\(radiusKm: number\): number/);
  assert.match(mapChromeSource, /export const FULLSCREEN_MAP_MIN_ZOOM: number = 2/);
  assert.match(mapChromeSource, /export const FULLSCREEN_MAP_MAX_ZOOM: number = 20/);
  assert.match(modal, /import \{[^}]*FULLSCREEN_MAP_MAX_ZOOM[^}]*\} from '\.\.\/\.\.\/common\/derive\/mapChrome'/);
  assert.match(modal, /maxZoom: FULLSCREEN_MAP_MAX_ZOOM/);
  assert.match(modal, /this\.currentZoom = clamp\(zoom, FULLSCREEN_MAP_MIN_ZOOM, FULLSCREEN_MAP_MAX_ZOOM\)/);
  assert.match(modal, /const nextZoom = clamp\(this\.currentZoom \+ delta, FULLSCREEN_MAP_MIN_ZOOM, FULLSCREEN_MAP_MAX_ZOOM\)/);
  assert.doesNotMatch(modal, /const MAP_(?:MIN|MAX)_ZOOM/);
  assert.match(locationMapSource, /import \{[^}]*FULLSCREEN_MAP_MAX_ZOOM[^}]*\} from '\.\.\/\.\.\/common\/derive\/mapChrome'/);
  assert.match(locationMapSource, /return supports2DMap\(this\.observerPlanet\) \? FULLSCREEN_MAP_MAX_ZOOM : 3/);
  assert.doesNotMatch(locationMapSource, /maxZoom: 20/);
  assert.match(modal, /generic\.observerRadiusKm > 0 && obsValid/);
  assert.match(modal, /private buildObserverRadiusBounds\(/);
  assert.match(modal, /private async fitObserverRadius\(/);
  assert.match(modal, /map\.newLatLngBounds\(bounds, 36\)/);
  assert.match(modal, /onGenericOverlayChanged[\s\S]{0,2200}fitObserverRadius/);
  assert.match(modal, /renderPetalOverlays\(true\)[\s\S]{0,300}fitObserverRadius/);

  // Reset probed location back to the observer site and hand off to external navigation.
  assert.match(panel, /onOpenExternalMap: \(name: string, lat: number, lon: number\): void =>/);
  assert.match(panel, /this\.host\.openExternalMap\(name, lat, lon\)/);
  assert.match(modal, /onOpenExternalMap\?: \(name: string, latitude: number, longitude: number\) => void/);
  assert.match(modal, /id\('occultation-map-reset-observer'\)/);
  assert.match(modal, /定位当前地点/);
  assert.match(modal, /id\('occultation-map-external-nav'\)/);
  assert.match(modal, /地图与导航/);
  assert.match(modal, /id\('occultation-map-external-nav-quick'\)/);
  assert.match(modal, /triggerExternalMap\(\)/);
  assert.match(modal, /this\.onOpenExternalMap\(label, lat, lon\)/);
  assert.match(read('harmonyos/ets-source/panels/astro/features/AstroOccultationCalc.ets'), /openExternalMap/);
  assert.match(read('harmonyos/ets-source/panels/astro/features/AstroSatelliteTransits.ets'), /openExternalMap/);
  assert.match(read('harmonyos/ets-source/panels/astro/AstroPanel.ets'), /openExternalMap/);
  assert.match(host, /openExternalMap: \(name: string, lat: number, lon: number\) => \{ this\.openLocationSharePanel\(name, lat, lon\) \}/);

  // Picker-style bottom info bar, expandable event details, simulate button and map layers.
  assert.match(modal, /genericBottomOverlay\(\)/);
  assert.match(modal, /genericBottomCard\(\)/);
  assert.match(modal, /genericMapSideTools\(\)/);
  assert.match(modal, /genericLayerMenu\(\)/);
  assert.match(modal, /private activePlaceLabel\(\): string/);
  assert.match(modal, /private setMapLayerType\(type: string\): void/);
  assert.match(modal, /controller\.setMapType\(targetType\)/);
  assert.match(modal, /@State private genericDetailExpanded: boolean = false/);
  assert.match(modal, /id\('occultation-map-detail-toggle'\)/);
  assert.match(modal, /id\('occultation-map-detail-card'\)/);
  assert.match(modal, /此地观测/);
  assert.doesNotMatch(modal, /事件详情|genericDetailLines/);
  assert.match(modal, /id\('occultation-map-simulate-here'\)/);
  assert.match(modal, /模拟此地观测/);
  assert.match(modal, /onSimulateGenericAtLocation\?: \(lat: number, lon: number, label: string, targetJd: number\) => void/);
  assert.match(resultDetail, /onSimulateGenericAtLocation: this\.onSimulateMapLocation/);
  // Unified local-first selectable contacts and selected-time simulate label.
  assert.match(modal, /private genericDisplayContacts\(\): Array<OccultationContact> \{/);
  assert.match(modal, /private selectedGenericContact\(\): OccultationContact \| undefined/);
  assert.match(modal, /private selectedGenericSummary\(\): string/);
  assert.match(modal, /private genericSimulateLabel\(\): string/);
  assert.match(modal, /selectedRole: this\.selectedGenericRole\(\)/);
  assert.match(modal, /selectable: true,[\s\S]{0,180}onSelect: \(role: string\) => \{ this\.selectedPhaseId = role \}/);
  assert.match(modal, /this\.onSimulateGenericAtLocation\(lat, lon, this\.activePlaceLabel\(\), targetJd\)/);
  assert.match(modal, /this\.selectedPhaseId = 'greatest'[\s\S]{0,120}this\.probeGenericActivePlaceIfNeeded\(\)/);
  assert.doesNotMatch(modal, /scopeLabel: this\.t\('事件接触时刻', 'Event contacts'\)/);
  assert.doesNotMatch(modal, /scopeLabel: this\.t\('本地接触时刻', 'Local contacts'\)/);
  assert.match(modal, /private triggerSimulateHere\(\): void/);
  assert.doesNotMatch(modal, /occultation-map-zoom-in|occultation-map-zoom-out|stepMapZoom/);
  assert.match(modal, /private handleWheelZoom\(event: AxisEvent\): void/);
  assert.match(modal, /onAxisEvent\(\(event: AxisEvent\) => \{ this\.handleWheelZoom\(event\) \}\)/);
  assert.match(modal, /zoomGesturesEnabled: true/);
  assert.match(modal, /id\('occultation-map-layers'\)/);
  assert.match(modal, /此地观测/);
  assert.match(modal, /expandDetail: boolean = true/);
  assert.match(modal, /if \(expandDetail\) this\.genericDetailExpanded = true/);
  assert.doesNotMatch(modal, /if \(this\.genericOverlay !== undefined\) this\.genericDetailExpanded = true/);
  assert.match(modal, /probeGenericActivePlaceIfNeeded\(force: boolean = false\): void/);
  assert.match(modal, /if \(selectedChanged\) \{[\s\S]{0,280}this\.genericDetailExpanded = false[\s\S]{0,160}probeGenericActivePlaceIfNeeded\(\)/);
  assert.match(modal, /if \(this\.genericOverlay !== undefined\) \{\s*\r?\n\s*this\.genericDetailExpanded = false\s*\r?\n\s*this\.probeGenericActivePlaceIfNeeded\(\)/);
  assert.match(modal, /void this\.probeLocation\(lat, lon, false, 4\.8, '', false\)/);
  assert.match(modal, /if \(next && this\.genericProbe === undefined && !this\.probing\) \{\s*\r?\n\s*this\.probeGenericActivePlaceIfNeeded\(true\)/);
  // Top glass card layout: wrap legend/filter chips, time row without hint, centered arrows, measured height.
  assert.match(modal, /Flex\(\{ wrap: FlexWrap\.Wrap, space: \{ main: LengthMetrics\.vp\(12\), cross: LengthMetrics\.vp\(6\) \} \}\)/);
  assert.match(modal, /Flex\(\{ wrap: FlexWrap\.Wrap, space: \{ main: LengthMetrics\.vp\(5\), cross: LengthMetrics\.vp\(5\) \} \}\)/);
  assert.match(modal, /genericMapTopPanelModel\(this\.genericOverlay\.subtitle,\s*\r?\n\s*occultationFormatDateTime\(this\.genericOverlay\.selectedJd\)/);
  assert.match(modal, /genericEventTimeText\(\)/);
  assert.doesNotMatch(modal, /点击按钮切换事件|Tap buttons to switch event/);
  assert.match(modal, /Image\(\$r\('app\.media\.ic_back'\)\)\.width\(16\)\.height\(16\)[\s\S]{0,260}justifyContent\(FlexAlign\.Center\)\.alignItems\(VerticalAlign\.Center\)/);
  assert.match(modal, /Image\(\$r\('app\.media\.ic_back'\)\)\.width\(16\)\.height\(16\)[\s\S]{0,180}\.rotate\(\{ angle: 180 \}\)[\s\S]{0,260}justifyContent\(FlexAlign\.Center\)\.alignItems\(VerticalAlign\.Center\)/);
  assert.doesNotMatch(modal, /Text\('‹'\)|Text\('›'\)/);
  assert.match(modal, /topPanelHeight: number = 0/);
  assert.match(modal, /this\.topPanelHeight > 0 \? this\.topPanelHeight : undefined/);
  assert.match(modal, /\.onAreaChange\(\(_oldArea: Area, newArea: Area\) => \{/);
  assert.match(modal, /geodesic: polygon\.layer === 'umbra-corridor' \? true : polygon\.geodesic/);
  assert.match(modal, /geodesic: line\.geodesic,\s*\r?\n\s*clickable: false,\s*\r?\n\s*zIndex: line\.zIndex/);
  assert.match(modal, /id\('occultation-map-view-selected'\)/);
  assert.match(modal, /id\('occultation-map-layer-type-' \+ type\)/);
  assert.match(modal, /id\('occultation-map-layer-' \+ layer\)/);
  // Best-observation point beacon keeps only the centered circular gold marker icon
  // (no outer halo; MapCircle is not rendered in Petal 3D globe mode) and is clickable.
  assert.match(modal, /private async addBestPointMarker\(controller: map\.MapComponentController, lat: number, lon: number,\s*\r?\n?\s*zIndex: number = 16\): Promise<void>/);
  assert.match(modal, /for \(let m = 0; m < scene\.markers\.length; m\+\+\)/);
  assert.match(modal, /addBestPointMarker\(controller, marker\.point\.latitude, marker\.point\.longitude, marker\.zIndex\)/);
  assert.match(modal, /icon: \$r\('app\.media\.ic_best_point_gold'\)/);
  assert.match(modal, /anchorU: 0\.5,\s*\r?\n\s*anchorV: 0\.5/);
  assert.match(modal, /icon: \$r\('app\.media\.ic_best_point_gold'\),[\s\S]*?clickable: true/);
  assert.match(modal, /events\.on\('markerClick', \(marker: map\.Marker\) => \{/);
  assert.match(modal, /this\.bestPointMarkerIds\.indexOf\(clickedId\)/);
  assert.match(modal, /void this\.probeLocation\(coords\[0\], coords\[1\], false, 5\.2, this\.bestPointLabel\(\)\)/);
  assert.ok(!modal.includes('buildGeodesicCircle'));
  assert.ok(!modal.includes('haloRadiusKm'));
  assert.ok(!modal.includes('0x2EFFD54F'));
  assert.ok(!modal.includes('0x99FFD54F'));
  assert.ok(!modal.includes('0xFFFFD54F'));
  assert.ok(!modal.includes("fillStyle = '#FFD54F'"));
  assert.ok(!preview.includes("fillStyle = '#FFD54F'"));
  assert.match(modal, /ic_best_point_gold/);
  assert.match(preview, /rgba\(255, 213, 79, 0\.58\)/);
  assert.match(modal, /this\.c\.panelGlassStrong/);
  assert.match(modal, /this\.c\.shadowSoft/);
  assert.doesNotMatch(panel, /genericDetailLines|mapDetailLines/);
  assert.match(panel, /onSimulateMapLocation: \(lat: number, lon: number, label: string, targetJd: number\): void =>/);
  assert.match(panel, /executeOccultationView: \(request: OccultationViewRequest\) => void/);
  assert.match(panel, /private simulateAtLocation\(lat: number, lon: number, label: string, targetJd: number = 0\): void/);
  assert.match(panel, /occultationViewFromMapSelection\(event, lat, lon, label, this\.language, targetJd\)/);
  assert.match(resultDetailModel, /forecastLocalContactsForSelected/);
  assert.match(resultDetailModel, /contacts: contacts/);
  assert.doesNotMatch(panel, /scopeLabel: this\.t\('本地接触时刻', 'Local contacts'\),\s*\r?\n\s*referenceJd: this\.occultationStore\.localResult\.maxJd/);
  assert.match(panel, /this\.host\.executeOccultationView\(request\)/);
  assert.match(satelliteFeature, /executeOccultationView/);
  assert.match(occultationFeature, /executeOccultationView/);
  assert.match(read('harmonyos/ets-source/panels/astro/AstroPanel.ets'), /executeOccultationView/);
  assert.match(host, /executeOccultationView: \(request: OccultationViewRequest\)/);
  assert.match(host, /private executeOccultationView\(request: OccultationViewRequest\): void/);
  assert.match(host, /private objectSelectionArg\(selectType: string, selectId: string, fallbackTarget: string\): string/);
  assert.match(host, /`object\|\$\{type\}\|\$\{id\}`/);
  assert.match(host, /request\.fovDeg\.toFixed\(1\)/);
  assert.match(satelliteController, /occultationViewFromSatellite\(item, localOnly, context\.latitude, context\.longitude,\s*lang, context\.altitudeM\)/);
  assert.match(satelliteController, /computeSatelliteTransitLocal[\s\S]*?applyFreshLocalToItem/);
  assert.match(satelliteController, /jumpToSavedTransit/);
  assert.match(satelliteController, /this\.hooks\.executeOccultationView\(request\)/);
  assert.match(occultationController, /occultationViewFromForecast\(item, localOnly, phase, this\.forecastSource\(\), this\.language\(\)\)/);
  assert.match(host, /executeOccultationView: \(request: OccultationViewRequest\): void => \{[\s\S]{0,120}this\.executeOccultationView\(request\)/);
  assert.match(host, /request\.satelliteTrajectory/);
  assert.match(host, /request\.siteMode !== 'stay'/);
  assert.doesNotMatch(host, /request\.timeMode/);
  assert.match(host, /this\.timeTransitionCtl\(\)\.animate\(jd,[\s\S]{0,180}selectAndFrame, true\)/);
  assert.match(host, /setSatelliteFlag\('hints', true\)/);
  assert.match(host, /setSatelliteFlag\('orbitLines', true\)/);
  assert.doesNotMatch(host, /request\.preRollDays/);
  // 事件时间过渡前清空选中并拉到宽场，满足 StarMgr 星轨条件（无选中、FOV>12°）。
  assert.match(host, /this\.applySelectedObject\(\{ ok: true, found: false \} as StellariumBridgeResponse\)\r?\n\s*this\.callInteractive\('clearSelection', '', \(\) => \{\}\)\r?\n\s*this\.callInteractive\('setFOV', '60', \(\) => \{\}\)/);
  // 事件预览的临时观测点不触发 getTonightEvents 重算，避免阻塞 Qt 线程打断选中与 FOV 收束。
  assert.match(host, /if \(this\.eclipsePreviewActive\) return\r?\n\s*\/\/ 延后错峰/);
  assert.match(host, /this\.locationNotificationSyncTimer = -1\r?\n\s*if \(this\.eclipsePreviewActive\) return/);
});

test('planetary transit cards follow night theme like occultation forecast cards', () => {
  const transitUi = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
  assert.match(transitUi, /nightMode: this\.c\.isNight/);
  assert.match(transitUi, /this\.c\.isNight \? 'rgba\(30,6,5,0\.92\)' : 'rgba\(16,14,34,0\.90\)'/);
  assert.match(transitUi, /this\.c\.isNight \? 'rgba\(30,6,5,0\.76\)' : 'rgba\(16,14,34,0\.74\)'/);
  assert.doesNotMatch(transitUi, /'rgba\(234,242,255,0\.(88|80|72)\)'|'#F5F8FF'/);
  assert.match(transitUi, /fontColor\(this\.c\.sub\)/);
  assert.match(transitUi, /fontColor\(this\.c\.textStrong\)/);
});

test('lunar altitude, global visibility, IOTA guidance and planetary transit detail are wired', () => {
  assert.match(occultationController, /altitudeM: context\.altitudeM/)
  assert.match(occultationController, /altKm: context\.altitudeM \/ 1000/)
  assert.match(read('harmonyos/ets-source/qability/QAbility.ets'), /forecastBody\['altKm'\] = altKm/)
  assert.match(coreSource, /starDateDirectionRaDec/)
  assert.match(coreSource, /skyTrackPositionAngleDeg/)
  assert.match(coreSource, /observerAltitudeM/)
  assert.match(resultDetailModel, /occultation-forecast-global-hint/)
  assert.match(resultDetail, /id\('occultation-iota-guide'\)/)
  assert.match(resultDetail, /id\('occultation-iota-site'\)/)
  assert.match(resultDetail, /id\('occultation-iota-handbook'\)/)
  assert.match(resultView, /全球可见/)
  assert.match(resultDetailModel, /occultation-forecast-jump-end/)
  assert.match(occultationController, /occultationViewFromForecast\(item, localOnly, phase, this\.forecastSource\(\), this\.language\(\)\)/)
  assert.match(read('harmonyos/ets-source/common/derive/occultationView.ets'), /occultationJumpJd\(plan, phase\)/)
  assert.match(read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets'), /astro-planetary-transit-view/)
  assert.match(read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets'), /openOccultationDetail\(/)
  assert.match(read('harmonyos/ets-source/common/derive/occultationEvents.ets'), /occultationEventFromPlanetaryTransit/)
  assert.match(read('harmonyos/ets-source/capability/AstroCalcController.ets'), /requestLongRunning\('getPlanetaryTransits'/)
  assert.match(read('src/StelMainView.cpp'), /OhosPlanetaryTransitJob/)
  assert.match(read('src/StelMainView.cpp'), /processPlanetaryConjunction/)
});

function satLegendCheck(api) {
  const sat = api.occultationEventFromSatelliteTransit(satelliteRaw, 'zh');
  const ov = api.occultationMapOverlay([sat], sat.id, 'selected', api.defaultOccultationMapLayerFlags(), 'zh', 50);
  return ov.legend.includes('品红圈=当前搜索半径');
}

test('planet-star diagram and overlay label use the planet occulter', () => {
  const model = diagramApi.occultationDiagramModel({
    kind: 'planet-star-occultation', targetKind: 'jupiter', separationDeg: 0.002,
    targetDiameterArcsec: 0, satelliteDiameterArcsec: 0, occulterDiameterArcsec: 40,
    localVisible: true, eventJd: 2461400.5, skyTrackPaDeg: 90, skyOffsetPaDeg: 0, seed: 3
  });
  assert.equal(model.isPlanetStar, true);
  assert.equal(model.isPlanet, true);
  assert.equal(model.isStar, undefined);
  assert.ok(model.diskRadiusRatio > 0.08 && model.diskRadiusRatio < 0.5);
  assert.equal(api.occultationKindLabel('planet-star-occultation', 'zh'), '行星掩恒星');
  assert.equal(api.occultationKindLabel('planet-star-occultation', 'en'), 'Planet-star occultation');
  const event = api.occultationEventFromForecast({
    kind: 'planet-star-occultation', jd: 2461400.5, target: 'Sirius', targetId: 'HIP 32349', occulter: 'Jupiter',
    minimumSeparationDeg: 0.002, occulterAngularDiameterArcsec: 40,
    subTargetLatDeg: 16.7, subTargetLonDeg: -101.3, sourceKind: 'local'
  }, 'zh');
  const overlay = api.occultationMapOverlay([event], event.id, 'all', api.defaultOccultationMapLayerFlags(), 'zh', 0);
  assert.equal(overlay.selectedEventId, event.id);
  assert.ok(overlay.polygons.some((p) => p.id.startsWith('visible-fill-')));
  assert.equal(api.occultationEventFilterMatches(event, 'planet'), true);
  const jump = api.occultationJumpPlanForEvent(event, false, 'zh');
  assert.equal(jump.target, 'Jupiter');
  assert.equal(jump.selectType, 'Star');
  assert.equal(jump.selectId, 'HIP 32349');
  assert.equal(jump.fovDeg, 2.6);
});

test('satellite contacts keep only greatest and forecast list card gives time priority', () => {
  assert.deepEqual(api.occultationContactsForSatellite(2461389.71717, true).map((c) => c.role), ['greatest']);
  assert.deepEqual(api.occultationContactsForSatellite(undefined, true), []);
  const sat = api.occultationEventFromSatelliteTransit(satelliteRaw, 'zh');
  assert.deepEqual(sat.contacts.map((c) => c.role), ['greatest']);
  assert.equal(sat.contacts[0].jd, 2461389.71717);
  assert.equal(sat.ingressJd, undefined);
  assert.equal(sat.egressJd, undefined);
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const cardStart = panel.indexOf('forecastListCard(item: OccultationForecastItem) {');
  const cardEnd = panel.indexOf('// ================= 列表视图', cardStart);
  assert.ok(cardStart > 0 && cardEnd > cardStart);
  const listCard = panel.slice(cardStart, cardEnd);
  assert.doesNotMatch(listCard, /forecastKindLabel\(item\)/);
  assert.match(listCard, /OccultationResultCard\(\{/);
  assert.match(resultView, /dateTimeText: occultationFormatDateTime\(item\.jd\)/);
  assert.match(resultCard, /Text\(this\.view\.dateTimeText\)[\s\S]{0,260}?\.maxLines\(1\)/);
  assert.match(resultDetailModel, /forecastLocalContactsForSelected/);
  assert.match(resultDetailModel, /occultationContactsForSatellite\(result\.maxJd, result\.localVisible === true\)/);
});
