import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');

function stripModule(src) {
  return stripTypeScriptTypes(
    src
      .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
      .replace(/^import type .*\r?\n/gm, '')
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
const builderCode = stripModule(read('harmonyos/ets-source/common/derive/EclipseContourBuilder.ts'));
const sceneCode = stripModule(read('harmonyos/ets-source/common/derive/eclipseMapScene.ets'));
const geometryCode = stripModule(read('harmonyos/ets-source/common/derive/mapGeometry.ets'));
const controllerCode = stripModule(read('harmonyos/ets-source/capability/MapSceneController.ets'));

const api = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
  namesCode + '\n' + contactsCode + '\n' + taxonomyCode + '\n' + fieldCode + '\n' + eventsCode + '\n' + mapCode + '\n' +
  builderCode + '\n' + sceneCode + '\n' + geometryCode + '\n' + controllerCode + `
  ; return {
    buildEclipseMapScene, buildSolarEclipseVectorLayersForMap, buildLunarEclipseVectorLayers,
    occultationMapOverlay, occultationOverlayWithLayerFlags, ALL_OCCULTATION_MAP_LAYERS,
    occultationOverlaySceneSignature,
    occultationMapLayers, occultationEventFromEclipse, buildMapGeodesicCircle,
    MapSceneController, eclipseSceneCacheKey, occultationSceneCacheKey, eclipseMapDataToken
  };`)(() => true, () => 'total', () => '日食');

const controllerSource = read('harmonyos/ets-source/capability/MapSceneController.ets');
const workerSource = read('harmonyos/ets-source/capability/MapSceneConcurrent.ets');
const portSource = read('harmonyos/ets-source/bridge/ohos/MapSceneWorkerPort.ets');

function gridMap() {
  const cols = 16;
  const rows = 8;
  const chars = [];
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const inside = r >= 2 && r <= 5 && c >= 4 && c <= 11;
      const deep = r >= 3 && r <= 4 && c >= 6 && c <= 9;
      chars.push(deep ? '3' : (inside ? '2' : '0'));
    }
  }
  return {
    kind: 'solar', cols, rows, grid: chars.join(''),
    centralPath: [[10, 80], [12, 90], [14, 100], [15, 112], [16, 125]],
    centralNorth: [[12, 80], [14, 90], [16, 100], [17, 112], [18, 125]],
    centralSouth: [[8, 80], [10, 90], [12, 100], [13, 112], [14, 125]],
    greatestLat: 14, greatestLon: 100, greatestJD: 2460000.5
  };
}

test('eclipse scene builder emits the same geometry as direct contour builders for solar and lunar', () => {
  const data = gridMap();
  const direct = api.buildSolarEclipseVectorLayersForMap(data);
  const scene = api.buildEclipseMapScene(data);
  const partial = scene.polygons.filter((p) => p.layer === 'partial-fill');
  const deep = scene.polygons.filter((p) => p.layer === 'deep-partial-fill');
  assert.equal(partial.length, direct.partial.fillPolygons.length);
  assert.equal(deep.length, direct.deepPartial.fillPolygons.length);
  assert.deepEqual(partial[0].points, direct.partial.fillPolygons[0].map((p) => ({ latitude: p.latitude, longitude: p.longitude })));
  assert.ok(scene.polygons.some((p) => p.layer === 'umbra-corridor' && p.geodesic === true));
  assert.ok(scene.polylines.some((l) => l.layer === 'central-path' && l.points.length >= 2));
  assert.deepEqual(scene.activeLayers, api.occultationMapLayers(data));
  assert.equal(scene.markers[0].layer, 'greatest');

  const sub = [[20, 100], [18, 101], [20, 100], [22, 99], [20, 100]];
  const lunar = api.buildEclipseMapScene({ kind: 'lunar', subLunarPoints: sub });
  const directLunar = api.buildLunarEclipseVectorLayers(sub);
  assert.equal(lunar.polygons.filter((p) => p.layer === 'lunar-visible').length,
    directLunar.visible.fillPolygons.length);
  assert.equal(lunar.polygons.filter((p) => p.layer === 'lunar-full-visible').length,
    directLunar.fullVisible.fillPolygons.length);
  assert.equal(lunar.markers[0].layer, 'lunar-sublunar');
});

test('layer flags filter a full scene without changing geometry and preserve activeLayers', () => {
  const data = gridMap();
  const scene = api.buildEclipseMapScene(data);
  assert.equal(api.occultationOverlayWithLayerFlags(scene, api.ALL_OCCULTATION_MAP_LAYERS), scene);
  const noCenter = api.occultationOverlayWithLayerFlags(scene, {
    centerlines: false, bounds: true, uncertainty: true, dayNight: true
  });
  assert.ok(!noCenter.polylines.some((l) => l.layer === 'centerline'));
  assert.ok(noCenter.polygons.some((p) => p.layer === 'partial-fill'));
  const none = api.occultationOverlayWithLayerFlags(scene, {
    centerlines: false, bounds: false, uncertainty: false, dayNight: false
  });
  assert.ok(!none.activeLayers.includes('bounds'));
  assert.deepEqual(none.polygons, scene.polygons.filter((p) => p.layer !== 'uncertainty' && p.layer !== 'dayNight'));
});

test('map scene controller caches eclipse scenes, single-flights async work, and falls back on port failure', async () => {
  const Controller = api.MapSceneController;
  const sync = new Controller();
  const data = gridMap();
  const first = sync.eclipseScene(data);
  const second = sync.eclipseScene(data);
  assert.ok(first !== undefined);
  assert.equal(first, second);
  assert.equal(sync.cacheSize(), 1);
  // 同一内容的不同对象引用（如日历内嵌图与 Astro 懒加载/Proxy 包装）共享场景缓存。
  assert.equal(sync.eclipseScene(gridMap()), first);
  assert.equal(api.eclipseMapDataToken(gridMap()), api.eclipseMapDataToken(gridMap()));

  const asyncController = new Controller();
  const requests = [];
  let notifyCount = 0;
  asyncController.attachComputePort({
    compute: (request, onResult) => { requests.push(request); asyncController.__pending = onResult; }
  });
  asyncController.setChangeNotifier(() => { notifyCount += 1; });
  const pending = asyncController.eclipseScene(data);
  assert.equal(pending, undefined);
  assert.equal(requests.length, 1);
  assert.equal(requests[0].kind, 'eclipse');
  // Build-side repeated calls while pending do not enqueue duplicates.
  assert.equal(asyncController.eclipseScene(data), undefined);
  assert.equal(requests.length, 1);
  const built = api.buildEclipseMapScene(data);
  asyncController.__pending({ requestId: requests[0].requestId, ok: true, scene: built });
  assert.equal(notifyCount, 1);
  assert.equal(asyncController.eclipseScene(data), built);

  const broken = new Controller();
  let failed = false;
  broken.attachComputePort({
    compute: (_request, _onResult, onError) => { failed = true; onError(); }
  });
  broken.setChangeNotifier(() => {});
  const data2 = gridMap();
  const fallbackFirst = broken.eclipseScene(data2);
  assert.equal(failed, true);
  assert.equal(fallbackFirst, undefined);
  await new Promise((resolve) => setTimeout(resolve, 5));
  const fallback = broken.eclipseScene(data2);
  assert.ok(fallback !== undefined);
  assert.ok(fallback.polygons.length > 0);
});

test('map scene controller caches base overlays independently of layer flags and ignores stale results', () => {
  const Controller = api.MapSceneController;
  const controller = new Controller();
  const event = api.occultationEventFromEclipse({
    kind: 'lunar', jd: 2460001.5, title: '月食', subtype: 'total',
    contacts: undefined
  }, 'zh');
  event.subLunarLatDeg = 10;
  event.subLunarLonDeg = 20;
  const events = [event];
  const requests = [];
  const results = [];
  let notifyCount = 0;
  controller.attachComputePort({
    compute: (request, onResult) => { requests.push(request); results.push(onResult); }
  });
  controller.setChangeNotifier(() => { notifyCount += 1; });
  const flags = { centerlines: true, bounds: true, uncertainty: false, dayNight: false };
  assert.equal(controller.overlayScene(events, event.id, 'selected', flags, 'zh', 0), undefined);
  assert.equal(requests.length, 1);
  assert.equal(requests[0].kind, 'overlay');
  const base = api.occultationMapOverlay(events, event.id, 'selected', api.ALL_OCCULTATION_MAP_LAYERS, 'zh', 0);
  results[0]({ requestId: requests[0].requestId, ok: true, scene: base });
  assert.equal(notifyCount, 1);
  const filtered = controller.overlayScene(events, event.id, 'selected', flags, 'zh', 0);
  assert.ok(filtered !== undefined);
  assert.equal(filtered, controller.overlayScene(events, event.id, 'selected', flags, 'zh', 0));
  assert.ok(!filtered.polygons.some((p) => p.layer === 'uncertainty' || p.layer === 'dayNight'));
  assert.equal(requests.length, 1);
  // Subsequent full-flag request reuses the cached base without worker calls.
  const all = controller.overlayScene(events, event.id, 'selected', api.ALL_OCCULTATION_MAP_LAYERS, 'zh', 0);
  assert.equal(all, base);
  assert.equal(requests.length, 1);
});

test('scene pipeline stays off UI build paths and worker remains pure', () => {
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const detail = read('harmonyos/ets-source/panels/astro/OccultationDetailPage.ets');
  const card = read('harmonyos/ets-source/panels/calendar/CalendarEventVisuals.ets');
  const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
  const transit = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  assert.ok(!panel.includes('occultationMapOverlay('));
  assert.match(detail, /mapSceneController\.overlayScene\(/);
  assert.ok(!card.includes('buildSolarEclipseVectorLayersForMap'));
  assert.ok(!card.includes('buildLunarEclipseVectorLayers'));
  assert.match(card, /mapSceneController\.eclipseScene\(data\)/);
  assert.ok(!modal.includes('solarLayersFor'));
  assert.ok(!modal.includes('buildSolarEclipseVectorLayersForMap'));
  assert.ok(!modal.includes('buildLunarEclipseVectorLayers'));
  assert.match(modal, /mapSceneController\.eclipseScene\(this\.mapData\)/);
  assert.ok(!transit.includes('occultationMapOverlay('));
  assert.match(transit, /mapSceneController\.overlayScene\(/);
  assert.match(host, /mapSceneController\.attachComputePort\(new MapSceneWorkerPort\(\)\)/);
  assert.match(host, /stellariumMapSceneRevision/);
  assert.ok(!/from '@kit\.ArkUI'|from '@ohos/.test(controllerSource));
  assert.ok(!/from '@kit\.ArkUI'|from '@ohos|from '\.\.\/\.\.\/pages/.test(workerSource));
  assert.ok(!workerSource.includes('workerPort'));
  assert.match(portSource, /new taskpool\.Task\(computeMapScene, plain\)/);
  assert.match(portSource, /JSON\.parse\(JSON\.stringify\(request\)\)/);
  assert.match(workerSource, /@Concurrent/);
});


test('map overlay scene signature ignores copies and map probe marker survives overlay refresh', () => {
  const events = [api.occultationEventFromEclipse({
    id: 'occl:solar-eclipse:sun:moon:test', kind: 'solar-eclipse', title: '日食', at: 2460000000000,
    jd: 2460000.5, target: 'Sun', primary: 'Moon', secondary: 'Sun'
  }, 'zh')];
  const base = api.occultationMapOverlay(events, events[0].id, 'selected',
    api.ALL_OCCULTATION_MAP_LAYERS, 'zh', 100);
  assert.ok(base !== undefined);
  const copied = JSON.parse(JSON.stringify(base));
  assert.equal(api.occultationOverlaySceneSignature(base), api.occultationOverlaySceneSignature(copied));
  const selectedChanged = JSON.parse(JSON.stringify(base));
  selectedChanged.selectedEventId = 'other-event';
  assert.notEqual(api.occultationOverlaySceneSignature(base), api.occultationOverlaySceneSignature(selectedChanged));
  const geometryChanged = JSON.parse(JSON.stringify(base));
  if (geometryChanged.polygons.length > 0 && geometryChanged.polygons[0].points.length > 0) {
    geometryChanged.polygons[0].points[0].latitude += 0.5;
  } else {
    geometryChanged.markers.push({
      id: 'probe-test', point: { latitude: 22.9, longitude: 113.2 }, kind: 'marker',
      label: 'test', layer: 'observer', zIndex: 1
    });
  }
  assert.notEqual(api.occultationOverlaySceneSignature(base), api.occultationOverlaySceneSignature(geometryChanged));
  const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
  assert.match(modal, /clearPetalOverlays\(keepProbeMarker: boolean = false\)/);
  assert.match(modal, /renderPetalOverlays\(force: boolean = false\)[\s\S]{0,1100}clearPetalOverlays\(true\)/);
  assert.match(modal, /renderPetalOverlays\(force: boolean = false\)[\s\S]{0,1800}updateProbeMarker\(this\.probedLat, this\.probedLon\)/);
  assert.match(modal, /signature === this\.lastRenderedSceneSignature/);
  assert.match(modal, /overlay === this\.lastOverlayRef && signature === this\.lastOverlaySignature/);
});

test('built-in day/night ThemeSlots are cached and stable across rebuilds', () => {
  const themeCode = stripModule(read('harmonyos/ets-source/state/StellariumTheme.ets'));
  const theme = new Function(themeCode + '; return { slotsForNightMode, slotsFromTheme, stellariumTheme };')();
  const day = theme.slotsForNightMode(false);
  const night = theme.slotsForNightMode(true);
  assert.equal(day, theme.slotsForNightMode(false));
  assert.equal(night, theme.slotsForNightMode(true));
  assert.notEqual(day, night);
  assert.equal(theme.slotsFromTheme(theme.stellariumTheme(false)), day);
  assert.equal(theme.slotsFromTheme(theme.stellariumTheme(true)), night);
});
