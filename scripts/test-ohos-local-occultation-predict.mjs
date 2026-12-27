import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, statSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const readBytes = (path) => readFileSync(new URL('../' + path, import.meta.url));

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
const mapCode = stripModule(read('harmonyos/ets-source/common/derive/occultationMap.ets'));
const deriveApi = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
  namesCode + '\n' + contactsCode + '\n' + taxonomyCode + '\n' + fieldCode + '\n' + eventsCode + '\n' + mapCode + `; return {
    occultationEventFromForecast, occultationMapOverlay,
    buildVisibleHemisphereLayer, defaultOccultationMapLayerFlags
  };`)(
  () => true, () => 'total', () => '日食');

const coreSource = read('src/core/occultation/OccultationEngine.cpp');
const coreHeader = read('src/core/occultation/OccultationEngine.hpp');
const adapterSource = read('src/StelOhosOccultationEngine.cpp');
const adapterHeader = read('src/StelOhosOccultationEngine.hpp');
const mainView = read('src/StelMainView.cpp');
const catalog = read('src/StelOhosCommandCatalog.hpp');
const bootstrap = read('harmonyos/ets-source/qability/StellariumResourceBootstrap.ets');
const controller = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
const store = read('harmonyos/ets-source/state/OccultationPredictStore.ets');
const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
const resultView = read('harmonyos/ets-source/common/derive/occultationResultView.ets');
const detailModel = read('harmonyos/ets-source/common/derive/occultationDetailModel.ets');
const wrapper = read('harmonyos/ets-source/panels/astro/features/AstroOccultationCalc.ets');
const astroPanel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const ability = read('harmonyos/ets-source/qability/QAbility.ets');
const types = read('harmonyos/ets-source/common/types/StellariumTypes.ets') +
  read('harmonyos/ets-source/common/types/OccultationForecastTypes.ts');
const cliDoc = read('docs/harmonyos/CLI.md');
const starIndexSource = read('src/core/occultation/StarCatalogIndex.cpp');
const starIndexHeader = read('src/core/occultation/StarCatalogIndex.hpp');
const starFixture = JSON.parse(read('scripts/fixtures/occultation-star-catalog-v1.json'));

test('runtime StarCatalogIndex replaces bundled star index binaries with validated fixtures', () => {
  for (const stale of [
    'data/ohos/occultation/lunar-stars-v1.bin',
    'data/ohos/occultation/lunar-stars-v1.json',
    'data/ohos/occultation/sky-stars-v1.bin',
    'data/ohos/occultation/sky-stars-v1.json',
    'scripts/build-occultation-star-index.py'
  ]) {
    assert.equal(existsSync(new URL('../' + stale, import.meta.url)), false, stale);
  }
  assert.equal(starFixture.schemaVersion, 1);
  assert.equal(starFixture.sourceCatalogVersion, 'v27');
  assert.equal(starFixture.oldIndexes.lunar.count, 244494);
  assert.equal(starFixture.oldIndexes.sky.count, 932359);
  assert.equal(starFixture.expectedRuntimeCounts.lunar, 244494);
  assert.equal(starFixture.expectedRuntimeCounts.sky, 932359);
  assert.match(starFixture.oldIndexes.lunar.sha256, /^[0-9a-f]{64}$/);
  assert.match(starFixture.oldIndexes.sky.sha256, /^[0-9a-f]{64}$/);
  assert.ok(starFixture.knownOccultationStar && starFixture.knownOccultationStar.id > 0);
  assert.ok(starIndexSource.includes('defaultStarsConfig.json'));
  assert.ok(starIndexSource.includes('stars/hip_gaia3/'));
  assert.ok(starIndexSource.includes('runtime-bundled-catalogs') || starIndexSource.includes('m_lunarOrder'));
  assert.ok(!starIndexSource.includes('OCCLSTAR'));
  assert.ok(!starIndexSource.includes('lunar-stars-v1'));
  assert.ok(!starIndexSource.includes('sky-stars-v1'));
  assert.ok(starIndexHeader.includes('kLunarMagLimitCenti = 1200'));
  assert.ok(starIndexHeader.includes('kSkyMagLimitCenti = 1100'));
  assert.ok(starIndexHeader.includes('kLunarBandDeg = 7.5'));
  assert.ok(starIndexHeader.includes('kEpochJd = 2457389.0'));
});

test('native predictor implements lunar V1, lunar-planet, planet-satellite, resumable job protocol and neutral core boundary', () => {
  for (const symbol of ['predictLocalOccultations', 'getLocalOccultationPredictions',
    'getPredictorDataStatus', 'loadStarIndex', 'buildLunarPredictionEvent',
    'evaluateLunarStar', 'finalizeLunarGraze', 'buildPredictorResult',
    'predictLocalLunarPlanets', 'buildLunarPlanetPredictionEvent', 'evaluateLunarPlanet',
    'kPlanetLunarSpecs', 'predictLocalPlanetSatellites', 'buildPlanetSatEvent', 'evaluatePlanetSat',
    'kPlanetSatSpecs']) {
    assert.ok(coreSource.includes(symbol), symbol);
  }
  for (const kind of ['lunar-planet-occultation', 'planet-satellite-occultation']) {
    assert.ok(coreSource.includes(kind), kind);
  }
  for (const moon of ['Io', 'Europa', 'Ganymede', 'Callisto', 'Titan', 'Triton']) {
    assert.ok(coreSource.includes('"' + moon + '"'), moon);
  }
  assert.ok(coreSource.includes('computePosition(emitJde'));
  assert.ok(coreSource.includes('lunarPlanets'));
  assert.ok(coreSource.includes('planetSatellites'));
  assert.ok(coreSource.includes('ELP2000-82B moon + VSOP87 planets'));
  assert.ok(coreHeader.includes('predictLocalOccultations'));
  assert.ok(coreSource.includes('ELP2000-82B'));
  assert.ok(coreSource.includes('mean-limb'));
  assert.ok(coreSource.includes('subLunarLatDeg') && coreSource.includes('subLunarLonDeg'));
  assert.ok(coreSource.includes('localVisible'));
  assert.ok(coreSource.includes('nearGraze'));
  assert.ok(coreSource.includes('progressDays'));
  assert.ok(coreSource.includes('cancel'));
  assert.ok(coreSource.includes('0.02') || coreSource.includes('arcsec'));
  assert.ok(!/plugins\//.test(coreSource) && !/plugins\//.test(coreHeader));
  assert.ok(!coreSource.includes('STELLARIUM_OHOS_OFFLINE'));
  assert.ok(!coreSource.includes('gSatTEME'));
  assert.ok(coreSource.includes('occurrence') || coreSource.includes('occultation'));
  for (const fn of ['ohosPredictLocalOccultations', 'ohosGetLocalOccultationPredictions',
    'ohosGetPredictorDataStatus']) {
    assert.ok(adapterSource.includes(fn), fn);
  }
  assert.ok(mainView.includes('"predictLocalOccultations"'));
  assert.ok(mainView.includes('"getLocalOccultationPredictions"'));
  assert.ok(mainView.includes('"getOccultationPredictorDataStatus"'));
  for (const command of ['predictLocalOccultations', 'getLocalOccultationPredictions',
    'getOccultationPredictorDataStatus', 'setOccultationPredictKind', 'setOccultationPredictOptions']) {
    assert.ok(catalog.includes(command), command);
  }
});

test('resource bootstrap cleans legacy occultation indexes and keeps only derived asteroid pack', () => {
  assert.ok(bootstrap.includes('cleanupLegacyOccultationStarIndexes'));
  assert.ok(bootstrap.includes('LEGACY_OCCULTATION_CLEANUP_MARKER'));
  assert.ok(bootstrap.includes('lunar-stars-v1.bin'));
  assert.ok(bootstrap.includes('sky-stars-v1.bin'));
  assert.match(bootstrap, /cleanupLegacyOccultationStarIndexes\(installRoot\)/);
  assert.match(bootstrap, /writeMarker\(markerPath\)/);
  assert.ok(!bootstrap.includes('refreshOccultationDataPackages'));
  assert.ok(!bootstrap.includes('const OCCULTATION_DATA_FILES'));
  assert.ok(!bootstrap.includes('OCCULTATION_DATA_MARKER'));
  assert.ok(bootstrap.includes('refreshAsteroidPack'));
});

test('controller owns request sequencing, payload filters, cancel and per-site cache invalidation', () => {
  assert.match(controller, /requestLongRunning\('predictLocalOccultations'/);
  assert.match(controller, /applyPredictOptions\(days: number, magLimit: number/);
  assert.match(controller, /startPredict\(\): void/);
  assert.match(controller, /cancelPredict\(\): void/);
  assert.match(controller, /setPredictKind\(kind: string\): void/);
  assert.match(controller, /loadDataStatus\(\): void/);
  assert.match(controller, /getOccultationPredictorDataStatus/);
  for (const field of ['kind: predictorKind', 'occulter: this.store.predictOcculter',
    'targetType: this.store.predictTargetType', 'latitude: context.latitude',
    'longitude: context.longitude', 'altitudeM: context.altitudeM', 'const fromJd = currentSystemJD()',
    'fromJd: fromJd', 'toJd: fromJd + this.store.predictDays', 'magLimit: this.store.predictMagLimit',
    'minAltitudeDeg: this.store.predictMinAltitudeDeg',
    'maxSunAltitudeDeg: this.store.predictMaxSunAltitudeDeg']) {
    assert.ok(controller.includes(field), field);
  }
  assert.ok(controller.includes("currentSystemJD } from '../common/derive/astro'"), 'prediction start must use system time');
  for (const kind of ["'lunar-occultation'", "'lunar-planet-occultation'",
    "'planet-satellite-occultation'", "'planet-star-occultation'", "'asteroid-occultation'"]) {
    assert.ok(controller.includes(kind), kind);
  }
  assert.match(controller, /predictSequence/);
  assert.match(controller, /requestId !== this.predictSequence/);
  assert.match(controller, /JSON\.stringify\(\{ cancel: true \}\)/);
  assert.match(controller, /invalidateForSiteChange/);
  assert.match(controller, /this\.localCache\.clear\(\)/);
  assert.match(controller, /altitudeM: context\.altitudeM, altKm: context\.altitudeM \/ 1000/);
  assert.match(coreSource, /starDateDirectionRaDec/);
  assert.match(coreSource, /skyTrackPositionAngleDeg/);
  assert.match(coreSource, /observerAltitudeM/);
  assert.match(controller, /list\[i\]\.sourceKind = 'local'/);
  assert.match(controller, /useLocalResults = true/);
  assert.match(controller, /useLocalResults = false/);
  assert.doesNotMatch(controller, /^import .*(@ohos|getUIContext)/m);
  assert.doesNotMatch(controller, /this\.getUIContext\(|\.getUIContext\(/);
});

test('store and UI expose local prediction controls, filter sheet and optional external import', () => {
  for (const field of ['localData: Array<OccultationForecastItem>', 'localLoaded: boolean',
    'useLocalResults: boolean', 'predictKind: string', 'predictOcculter: OccultationOcculter',
    'predictTargetType: OccultationTargetType', 'predictRunning: boolean',
    'predictProgress: number', 'predictTotal: number', 'predictError: string',
    'predictDays: number', 'predictMagLimit: number', 'predictMinAltitudeDeg: number',
    'predictMaxSunAltitudeDeg: number', 'dataIndexAvailable: boolean', 'dataIndexCount: number',
    'planetStarIndexAvailable: boolean']) {
    assert.ok(store.includes(field), field);
  }
  assert.match(store, /item\.localVisible === true/);

  const listStart = panel.indexOf('forecastListView() {');
  const listEnd = panel.indexOf('// ================= 共享详情页', listStart);
  assert.ok(listStart > 0 && listEnd > listStart);
  const listSection = panel.slice(listStart, listEnd);
  assert.ok(listSection.includes("'occultation-predict-run'"));
  assert.ok(listSection.includes("'occultation-predict-cancel'"));
  assert.ok(listSection.includes('this.predictKindRow()'));
  assert.ok(panel.includes("'occultation-predict-kind-'"));
  assert.ok(panel.includes('occultationOcculters()'));
  assert.ok(panel.includes("'occultation-predict-target-'"));
  assert.ok(panel.includes('被掩天体类型'));
  assert.ok(panel.includes("'occultation-predict-planet-query'"));
  assert.ok(panel.includes("'occultation-predict-planet-star-query'"));
  assert.match(listSection, /predictOptionsSummary\(\)/);
  assert.match(listSection, /predictDataVersionLine\(\)/);
  assert.doesNotMatch(listSection, /id\('occultation-forecast-import'\)/);
  assert.doesNotMatch(listSection, /pickOccultationForecast/);
  assert.ok(panel.includes("'occultation-forecast-import'"));
  assert.match(panel, /外部预报（可选）/);
  assert.ok(panel.includes("'occultation-predict-visible-only'"));
  assert.ok(panel.includes("'occultation-predict-visible-all'"));
  assert.ok(panel.includes("'occultation-predict-days-'"));
  assert.ok(panel.includes("'occultation-predict-mag-'"));
  assert.ok(panel.includes("'occultation-predict-alt-'"));
  assert.ok(panel.includes("'occultation-predict-sun-'"));
  assert.match(panel, /forecastLocalStatusLabel/);
  assert.match(resultView, /近掠候选/);
  assert.match(panel + resultView, /平均月缘/);
  assert.match(resultView + detailModel, /掩始 D/);
  assert.match(detailModel, /item\.sourceKind !== 'local'/);
  assert.match(panel, /asteroidPredictAvailable\(\): boolean/);
  assert.ok(wrapper.includes('startLocalPredict') && wrapper.includes('cancelLocalPredict'));
  assert.ok(wrapper.includes('setPredictKind') && wrapper.includes('applyPredictOptions'));
  assert.ok(astroPanel.includes('startLocalPredict') && astroPanel.includes('applyPredictOptions'));
  assert.ok(host.includes('this.occultationPredictCtl().startPredict()'));
  assert.ok(host.includes('this.occultationPredictCtl().cancelPredict()'));
  assert.ok(host.includes('this.occultationPredictCtl().setPredictKind(kind)'));
  assert.ok(host.includes('this.occultationPredictCtl().applyPredictOptions('));
  assert.ok(host.includes('occultationPredictRunning:'));
  assert.ok(host.includes('occultationDataIndexAvailable:'));
  assert.ok(host.includes("'local-predict'"));
  assert.ok(types.includes('LocalOccultationPredictResponse'));
  assert.ok(types.includes('OccultationPredictorIndexInfo'));
  assert.ok(types.includes('indexVersion?: string'));
});

test('UI CLI commands validate predictor options and update the panel state', () => {
  assert.match(ability, /setOccultationPredictKind/);
  assert.match(ability, /setOccultationPredictOptions/);
  assert.match(ability, /expected moon, planet or asteroid/);
  assert.match(ability, /days\/magLimit\/minAlt\/maxSunAlt/);
  assert.match(ability, /occulter/);
  assert.match(ability, /targetType/);
  assert.match(host, /commandName === 'setOccultationPredictKind'/);
  assert.match(host, /commandName === 'setOccultationPredictOptions'/);
  assert.match(host, /occultationPredictCtl\(\)\.applyPredictOptions\(days, mag, minAlt, maxSunAlt/);
  assert.match(cliDoc, /predictLocalOccultations/);
  assert.match(cliDoc, /setOccultationPredictKind/);
});

test('local forecast events derive unified fields, visible hemisphere and synthetic geometry', () => {
  const localItem = {
    id: 'occl:lunar-occultation:hip-12345:moon:20261217T110400Z',
    kind: 'lunar-occultation',
    sourceKind: 'local',
    jd: 2461391.961111111,
    ingressJd: 2461391.9437,
    egressJd: 2461391.9751,
    durationSec: 2710.8,
    target: 'HIP 12345',
    occulter: 'Moon',
    targetRaDeg: 120.1,
    targetDecDeg: 20.5,
    targetMag: 8.1,
    targetAltitudeDeg: 46.0,
    sunAltitudeDeg: -17.7,
    moonAltitudeDeg: 67.3,
    moonIllumination: 0.52,
    separationArcsec: 803.7,
    contactPaDeg: 311.5,
    cuspAngleDeg: 30.8,
    nearGraze: false,
    localVisible: true,
    confidence: 'high',
    revision: 'hip-gaia3-v27|elp82|mean-limb',
    dataEpoch: 'hip-gaia3-v27 / ELP82 mean-limb',
    subLunarLatDeg: -5.2,
    subLunarLonDeg: 138.4,
    supportsLocalRecompute: false
  };
  const event = deriveApi.occultationEventFromForecast(localItem, 'zh');
  assert.equal(event.kind, 'lunar-occultation');
  assert.equal(event.sourceKind, 'local');
  assert.equal(event.nearGraze, false);
  assert.equal(event.localVisible, true);
  assert.equal(event.moonIllumination, 0.52);
  assert.equal(event.subLunarLatDeg, -5.2);
  assert.equal(event.subLunarLonDeg, 138.4);
  assert.equal(event.supportsLocalRecompute, false);
  const halo = deriveApi.buildVisibleHemisphereLayer(-5.2, 138.4);
  assert.ok(halo.fillPolygons.length > 0, 'visible hemisphere fill polygons');
  assert.ok(halo.outlinePolylines.length > 0, 'visible hemisphere outlines');
  for (const polygon of halo.fillPolygons) {
    assert.ok(polygon.length >= 3);
    for (const point of polygon) {
      assert.ok(point.latitude >= -90 && point.latitude <= 90);
      assert.ok(point.longitude >= -180 && point.longitude <= 180);
    }
  }
  const overlay = deriveApi.occultationMapOverlay([event], event.id, 'all',
    deriveApi.defaultOccultationMapLayerFlags(), 'zh', 0);
  assert.equal(overlay.selectedEventId, event.id);
  const hemispheres = overlay.polygons.filter((polygon) => polygon.id.startsWith('visible-fill-'));
  assert.ok(hemispheres.length > 0, 'visible hemisphere polygon');
  assert.equal(hemispheres[0].layer, 'dayNight');
  assert.equal(hemispheres[0].geodesic, false);
});

test('bundled asteroid pack metadata, hash and offline generator are valid', () => {
  const packMeta = JSON.parse(read('data/ohos/occultation/asteroid-pack-v1.meta.json'));
  const packBytes = readBytes('data/ohos/occultation/asteroid-pack-v1.json');
  const pack = JSON.parse(packBytes.toString('utf8'));
  assert.equal(pack.schemaVersion, 1);
  assert.equal(pack.kind, 'asteroid-pack');
  assert.ok(pack.count >= 200 && pack.count <= 500);
  assert.equal(pack.entries.length, pack.count);
  assert.equal(packMeta.count, pack.count);
  assert.equal(packMeta.sha256, createHash('sha256').update(packBytes).digest('hex'));
  assert.ok(packMeta.knownDiameterCount >= 20);
  assert.ok(packMeta.estimatedDiameterCount > 0);
  assert.ok(packMeta.source && packMeta.source.license && packMeta.source.attribution);
  assert.ok(packMeta.coverageFromJd > 0 && packMeta.coverageToJd > packMeta.coverageFromJd);
  let withOrbits = 0;
  let withH = 0;
  for (const entry of pack.entries) {
    assert.ok(entry.id && entry.label);
    assert.ok(entry.diameterKm > 0);
    assert.equal(typeof entry.diameterKnown, 'boolean');
    assert.ok(entry.diameterSource.length > 0);
    assert.ok(Array.isArray(entry.elements) && entry.elements.length > 0);
    const el = entry.elements[0];
    assert.ok(el.epochJd > 2400000 && el.semiMajorAxisAu > 0.5 && el.semiMajorAxisAu < 100);
    assert.ok(el.eccentricity >= 0 && el.eccentricity < 1);
    assert.ok(Number.isFinite(el.meanMotionDegPerDay) && el.meanMotionDegPerDay > 0);
    withOrbits++;
    if (entry.absoluteMagnitude !== null) withH++;
  }
  assert.equal(withOrbits, pack.count);
  assert.ok(withH > 300);
  assert.ok(pack.entries.some((entry) => entry.number === 4 && entry.name === 'Vesta'));
  const generator = read('scripts/build-occultation-asteroid-pack.py');
  assert.ok(generator.includes('ssystem_minor.ini'));
  assert.ok(generator.includes('asteroid_elements.json'));
  assert.ok(!generator.includes('urllib') && !generator.includes('requests'));
});

test('native asteroid predictor integrates planets, finds star candidates and builds band geometry', () => {
  for (const symbol of ['predictLocalAsteroid', 'asteroidElementsState', 'asteroidRk4Step',
    'asteroidAcceleration', 'asteroidHermite', 'evaluateAsteroidTopo', 'buildAsteroidEventJson',
    'asteroidWgs84Intersect', 'asteroidPackStatus', 'loadAsteroidPack', 'advanceAsteroidGrid']) {
    assert.ok(coreSource.includes(symbol), symbol);
  }
  assert.ok(coreSource.includes('asteroid-pack-v1.json'));
  assert.ok(coreSource.includes('asteroid-pack-v1.meta.json'));
  assert.ok(coreSource.includes('objectQuery'));
  assert.ok(coreSource.includes('centralPath'));
  assert.ok(coreSource.includes('northLimit') && coreSource.includes('southLimit'));
  assert.ok(coreSource.includes('"inBand"'));
  assert.ok(coreSource.includes('diameterKnown'));
  assert.ok(coreSource.includes('no sigma/Rank'));
  assert.ok(coreSource.includes('asteroid-occultation'));
  assert.ok(!coreSource.includes('asteroid local prediction is not implemented yet'));
});

test('asteroid UI exposes band filters, status labels and asteroid pack status', () => {
  assert.match(panel, /asteroidPredictAvailable\(\): boolean \{\s*return true/);
  for (const id of ['occultation-predict-maxdist-', 'occultation-predict-mindur-',
    'occultation-predict-mindia-', 'occultation-predict-mindrop-', 'occultation-predict-object-query']) {
    assert.ok(panel.includes(id), id);
  }
  assert.match(resultView, /带内可见|带外 · 距中心线/);
  assert.match(resultView + panel, /H\/albedo 估计|known\)/);
  assert.match(resultView + panel, /等效圆；数据包未提供可靠 σ/);
  assert.match(resultView + panel, /小行星数据包/);
  assert.ok(store.includes('asteroidPackAvailable: boolean'));
  assert.ok(store.includes('asteroidPackKnownDiameterCount: number'));
  assert.ok(store.includes('predictObjectQuery: string'));
  assert.ok(controller.includes('asteroidPack'));
  assert.ok(controller.includes('objectQuery: this.store.predictObjectQuery'));
  assert.ok(controller.includes("predictorKind === 'asteroid-occultation'"));
  assert.ok(controller.includes("asteroidKind ? 'objects' : 'days'"));
  assert.ok(host.includes('occultationAsteroidPackAvailable:'));
  assert.ok(host.includes('occultationPredictObjectQuery:'));
  assert.ok(ability.includes("'query', 'objectQuery'"));
  assert.ok(cliDoc.includes('asteroid-pack-v1'));
  assert.ok(cliDoc.includes('setOccultationPredictKind'));
});

test('visible hemisphere layers stay bounded at dateline and high latitudes', () => {
  for (const center of [[-5.2, 138.4], [60.0, 180.0], [-70.0, -179.9]]) {
    const layer = deriveApi.buildVisibleHemisphereLayer(center[0], center[1]);
    assert.ok(layer.fillPolygons.length > 0, `fill ${center.join(',')}`);
    assert.ok(layer.outlinePolylines.length > 0, `outline ${center.join(',')}`);
    for (const poly of layer.fillPolygons) {
      assert.ok(poly.length >= 3);
      for (let i = 0; i < poly.length; i++) {
        const p = poly[i];
        assert.ok(p.latitude >= -90 && p.latitude <= 90);
        assert.ok(p.longitude >= -180 && p.longitude <= 180);
        if (i > 0) {
          const prev = poly[i - 1];
          const dLon = Math.abs(p.longitude - prev.longitude);
          assert.ok(dLon <= 180.01, `dateline jump ${dLon} at ${center.join(',')}`);
        }
      }
    }
    for (const line of layer.outlinePolylines) {
      for (let i = 1; i < line.length; i++) {
        const dLon = Math.abs(line[i].longitude - line[i - 1].longitude);
        assert.ok(dLon <= 180.01, `outline dateline jump ${dLon} at ${center.join(',')}`);
      }
    }
  }
});
