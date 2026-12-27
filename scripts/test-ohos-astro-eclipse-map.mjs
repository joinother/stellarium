import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const cpp = read('src/StelMainView.cpp');
const catalog = read('src/StelOhosCommandCatalog.hpp');
const controller = read('harmonyos/ets-source/capability/AstroCalcController.ets');
const store = read('harmonyos/ets-source/state/AstroStore.ets');
const feature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
const panel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const ability = read('harmonyos/ets-source/qability/QAbility.ets');
const derive = read('harmonyos/ets-source/common/derive/astroEclipse.ets');
const itemCard = read('harmonyos/ets-source/panels/calendar/CalendarEclipseItemCard.ets');

function ctlMethod(name) {
  const begin = controller.indexOf('  ' + name + '(') >= 0
    ? controller.indexOf('  ' + name + '(')
    : controller.indexOf('  private ' + name + '(');
  assert.ok(begin >= 0, name);
  return controller.slice(begin, controller.indexOf('\n  }', begin) + 4);
}

test('native solar and lunar eclipse map commands emit calendar-compatible map data', () => {
  const jobs = read('src/StelOhosAstroJobs.cpp');
  const worker = read('src/StelOhosAstroWorker.cpp');
  const geometry = read('src/core/astro/AstroEclipseGeometry.hpp');
  assert.match(catalog, /getSolarEclipseMap/);
  assert.match(catalog, /getLunarEclipseMap/);
  assert.match(cpp, /static QJsonObject ohosBuildSolarEclipseMap\(/);
  assert.match(cpp, /static QJsonObject ohosBuildLunarEclipseMap\(/);
  assert.match(jobs, /ohosBuildEarthEclipseMapJob/);
  assert.match(jobs, /ohosBuildEclipseAtLocationJob/);
  assert.match(jobs, /lunarEclipseContactJd/);
  assert.match(jobs, /computeDesktopLocalSolar/);
  assert.match(jobs, /solarObscurationFraction/);
  assert.match(jobs, /mapObj\["fieldEncoding"\] = "bessel-basis-v1";/);
  assert.match(jobs, /mapObj\["subLunarPoints"\] = subPts;/);
  assert.match(geometry, /lunarEclipseContactJd/);
  assert.match(cpp, /ohosBuildEarthEclipseMapJob\(ctx, options\)/);
  assert.match(cpp, /ohosBuildEclipseAtLocationJob\(ctx, jo\)/);
  assert.match(cpp, /qEnvironmentVariable\("STELLARIUM_OHOS_ASTRO_WORKER"\) != "0"/);
  assert.match(worker, /AstroCalcWorker::submitOrPoll/);
  assert.match(worker, /pendingResponse/);
  assert.match(worker, /shutdownLocked/);
  for (const command of ['getSolarEclipseMap', 'getLunarEclipseMap']) {
    const begin = cpp.indexOf(`if (commandName == "${command}")`);
    assert.ok(begin >= 0, command);
    const end = cpp.indexOf('\n\t\tif (commandName == "', begin + 10);
    const block = cpp.slice(begin, end);
    assert.match(block, /jo\.value\("jd"\)/, command);
    assert.match(block, /result\["eclipseMap"\] = mapObj;/, command);
    assert.match(block, /result\["ok"\] = true;/, command);
  }
  const solar = cpp.slice(cpp.indexOf('static QJsonObject ohosBuildSolarEclipseMap('),
    cpp.indexOf('static QJsonObject ohosBuildLunarEclipseMap('));
  assert.match(solar, /mapObj\["fieldEncoding"\] = "bessel-basis-v1";/);
  assert.match(solar, /mapObj\["besselSamples"\] = besselSamples;/);
  assert.match(solar, /row\.append\(bs\.L1\);/);
  assert.match(solar, /row\.append\(bs\.tanF2\);/);
  assert.doesNotMatch(solar, /QString gridStr/);
  assert.match(solar, /mapObj\["centralNorth"\] = centralNorth;/);
  assert.match(solar, /mapObj\["greatestLat"\]/);
  const lunar = cpp.slice(cpp.indexOf('static QJsonObject ohosBuildLunarEclipseMap('),
    cpp.indexOf('static QJsonObject ohosOffEarthCalendarEvents('));
  assert.match(lunar, /mapObj\["kind"\] = "lunar";/);
  assert.match(lunar, /mapObj\["subLunarPoints"\] = subPts;/);
});

test('controller unified event-id detail loads and caches solar/lunar maps; close resets detail', () => {
  const names = ['beginForeground', 'endForeground', 'resetEclipseMapState', 'resetEclipseDetailState',
    'isEarthEclipseItem', 'ensureEclipseMap', 'language', 'eclipseItemForEventId', 'transitItemForEventId',
    'openOccultationDetailEvent', 'closeOccultationDetail'];
  const source = "const WORKER_FG_ECLIPSE_MAP = 'astro-eclipse-map';\n" +
    "const WORKER_FG_ECLIPSES = 'astro-eclipses';\n" +
    "const WORKER_FG_PLANETARY_TRANSITS = 'astro-planetary-transits';\n" +
    'class Controller {\n' + names.map(ctlMethod).join('\n') + '\n}';
  const eventIdFor = (item) => 'occl:' + (item.kind === 'lunar' ? 'lunar-eclipse' : (item.kind === 'transit' ? 'planetary-transit' : 'solar-eclipse')) +
    ':sun:moon:JD' + String(item.jd).replace('.', '_');
  const Controller = new Function('occultationEventFromEclipse', 'occultationEventFromPlanetaryTransit', 'mapSceneController',
    stripTypeScriptTypes(source) + '; return Controller;')(
    (item) => ({ id: eventIdFor(item) }), (item) => ({ id: eventIdFor(item) }),
    { eclipseScene: () => undefined });
  const controller = new Controller();
  const solarItem = { kind: 'solar', jd: 2460000.5, occulter: undefined };
  const lunarItem = { kind: 'lunar', jd: 2460001.5 };
  const offEarth = { kind: 'solar', jd: 2460002.5, occulter: '木卫一', observerPlanet: 'Jupiter' };
  const store = {
    eclipseData: [solarItem, lunarItem, offEarth],
    planetaryTransitData: [],
    detailEventId: '',
    eclipseMapJd: 0,
    eclipseMapData: undefined,
    eclipseMapLoading: false,
    eclipseMapError: ''
  };
  const calls = [];
  let publications = 0;
  let scrolls = 0;
  controller.astroStore = store;
  controller.hooks = {
    publishAstroPanelState: () => { publications += 1 },
    scrollAstroPanelToTop: () => { scrolls += 1 },
    currentLanguage: () => 'zh'
  };
  controller.eclipseMapCache = new Map();
  controller.eclipseMapLoadSequence = 0;
  controller.port = {
    requestInteractive: (name, payload, onOk, onFail) => {
      calls.push({ name, payload });
      const jd = JSON.parse(payload).jd;
      if (jd === 2460001.5) onOk({ ok: true, eclipseMap: { kind: 'lunar', subLunarPoints: [[1, 2], [3, 4], [5, 6], [7, 8], [9, 10]] } });
      else if (jd === 2460000.5) onOk({ ok: true, eclipseMap: { kind: 'solar', cols: 144, rows: 72, grid: '3' } });
      else onFail({ ok: false, error: 'no lunar eclipse visibility data at this instant' });
    }
  };
  controller.openOccultationDetailEvent(eventIdFor(solarItem));
  assert.equal(store.detailEventId, eventIdFor(solarItem));
  assert.equal(scrolls, 1);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].name, 'getSolarEclipseMap');
  assert.equal(store.eclipseMapLoading, false);
  assert.equal(store.eclipseMapError, '');
  assert.equal(store.eclipseMapData.kind, 'solar');
  // Closing detail clears map state but keeps the controller cache.
  controller.closeOccultationDetail();
  assert.equal(store.detailEventId, '');
  assert.equal(store.eclipseMapJd, 0);
  assert.equal(store.eclipseMapData, undefined);
  // Reopening the same event is served from cache.
  controller.openOccultationDetailEvent(eventIdFor(solarItem));
  assert.equal(calls.length, 1);
  assert.equal(store.eclipseMapData.kind, 'solar');
  // Lunar detail loads the lunar map command and stores its five sub-lunar points.
  controller.openOccultationDetailEvent(eventIdFor(lunarItem));
  assert.equal(calls.length, 2);
  assert.equal(calls[1].name, 'getLunarEclipseMap');
  assert.equal(store.eclipseMapData.kind, 'lunar');
  assert.equal(store.eclipseMapData.subLunarPoints.length, 5);
  // Off-Earth eclipses open detail without requesting an Earth map.
  controller.openOccultationDetailEvent(eventIdFor(offEarth));
  assert.equal(store.detailEventId, eventIdFor(offEarth));
  assert.equal(calls.length, 2);
  assert.equal(store.eclipseMapData, undefined);
  assert.ok(publications >= 6);
});

test('AstroCalc eclipse UI reuses the calendar item card and detail page structure', () => {
  for (const field of ['eclipseMapJd: number = 0', 'eclipseMapData: CalendarEclipseMapData | undefined = undefined',
    'eclipseMapLoading: boolean = false', "eclipseMapError: string = ''", "detailEventId: string = ''"]) {
    assert.ok(store.includes(field), field);
  }
  assert.match(controller, /selectEclipseMode\(mode: number\): void \{[\s\S]*?this\.resetEclipseDetailState\(\)/);
  assert.match(controller, /reloadEclipses\(\): void \{[\s\S]*?this\.resetEclipseDetailState\(\)/);
  assert.match(controller, /cancelAstroToolLoads\(\): void \{[\s\S]*?this\.resetEclipseDetailState\(\)/);
  assert.match(feature, /import \{ CalendarEclipseItemCard \} from '\.\.\/\.\.\/calendar\/CalendarEclipseItemCard'/);
  assert.match(feature, /CalendarEclipseItemCard\(\{[\s\S]*?detail: false/);
  assert.match(feature, /CalendarEclipseItemCard\(\{[\s\S]*?detail: true/);
  assert.match(feature, /@Builder\s+detailContent\(e: EclipseItem\)/);
  assert.match(feature, /CalendarEclipseMapCard\(\{[\s\S]*?event: this\.calendarEventFor\(e\)/);
  assert.match(feature, /calendarEclipseScienceNote\(this\.language/);
  assert.match(feature, /calendarSolarEclipseSafetyNote\(this\.language\)/);
  assert.match(feature, /this\.host\.openOccultationDetail\(occultationEventFromEclipse\(e, this\.language\)\.id\)/);
  assert.match(feature, /this\.host\.closeOccultationDetail\(\)/);
  // Eclipse prediction conditions are presented in a popup sheet like occultation options.
  assert.match(feature, /@State private optionsOpen: boolean = false/);
  assert.match(feature, /@Builder\s+eclipseOptionsOverlay\(\)/);
  assert.match(feature, /ModalScrim\(\{ onDismiss: \(\) => \{ this\.optionsOpen = false \} \}\)/);
  assert.match(feature, /id\('astro-eclipse-options-open'\)/);
  assert.match(feature, /id\('astro-eclipse-options-sheet'\)/);
  assert.match(feature, /id\('astro-eclipse-options-cancel'\)/);
  assert.match(feature, /id\('astro-eclipse-options-confirm'\)/);
  assert.match(feature, /id\('astro-eclipse-months-' \+ months\.toString\(\)\)/);
  assert.match(feature, /id\('astro-eclipse-start-' \+ offsetDays\.toString\(\)\)/);
  assert.match(feature, /id\('astro-eclipse-start-date'\)/);
  assert.match(feature, /id\('astro-eclipse-type-' \+ index\.toString\(\)\)/);
  assert.match(feature, /id\('astro-eclipse-visible-all'\)/);
  assert.match(feature, /id\('astro-eclipse-visible-only'\)/);
  assert.match(feature, /private eclipseOptionsSummary\(\): string/);
  assert.match(feature, /private confirmEclipseOptions\(\): void/);
  assert.match(feature, /bindContentCover\(this\.optionsOpen \|\| this\.store\.transitMapOpen, this\.overlayCover\(\)/);
  assert.match(feature, /@Builder\s+overlayCover\(\)/);
  assert.match(feature, /预测条件/);
  assert.ok(!feature.includes("Text('开始日期').fontSize(this.fs(11))"));
  assert.ok(!feature.includes("Text('食的类型').fontSize(this.fs(11))"));
  assert.match(itemCard, /export struct CalendarEclipseItemCard/);
  assert.match(itemCard, /calendar_solar_eclipse_annular_detail/);
  assert.match(itemCard, /calendar_lunar_eclipse_penumbral/);
  assert.match(derive, /export function astroEclipseCalendarEvent/);
  assert.match(derive, /calendarEclipseBody\(language/);
  assert.match(derive, /'日环食' : 'Annular Solar Eclipse'/);
  assert.match(derive, /'月偏食' : 'Partial Lunar Eclipse'/);
  assert.match(panel, /openOccultationDetail: \(eventId: string\) => \{ this\.host\.openOccultationDetail\(eventId\) \}/);
  assert.match(panel, /closeOccultationDetail: \(\) => \{ this\.host\.closeOccultationDetail\(\) \}/);
  assert.match(host, /openOccultationDetail: \(eventId: string\) =>/);
  assert.match(host, /closeOccultationDetail: \(\) =>/);
  assert.ok(!feature.includes('openEclipseDetail('));
  assert.ok(!host.includes('openEclipseDetail('));
  assert.match(host, /onlineMapAllowed: this\.privacyNativeStartupAllowed && this\.applicationInForeground && this\.cachedPrivacyConsent/);
});

test('eclipse contour builder traces adaptive continuous Bessel-field contours', () => {
  const builderSrc = read('harmonyos/ets-source/common/derive/EclipseContourBuilder.ts');
  const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
  const cardPreview = read('harmonyos/ets-source/panels/calendar/CalendarEventVisuals.ets');
  assert.match(builderSrc, /SOLAR_GRID_ENCODING_MAG_SQRT64: string = 'mag-sqrt64'/);
  assert.match(builderSrc, /encodeSolarMagnitudeSqrt64/);
  assert.match(builderSrc, /createBesselEvaluator/);
  assert.match(builderSrc, /interpolatedMag/);
  assert.match(builderSrc, /prevZeta/);
  assert.match(builderSrc, /snapTilePoint/);
  assert.match(builderSrc, /projectToLevelSet/);
  assert.match(builderSrc, /appendRefinedSegment/);
  assert.match(builderSrc, /buildSolarEclipseVectorLayersFromEvaluator/);
  assert.match(builderSrc, /buildSolarEclipseVectorLayersFromField/);
  assert.match(builderSrc, /buildSolarEclipseVectorLayersForMap/);
  const eclipseScene = read('harmonyos/ets-source/common/derive/eclipseMapScene.ets');
  assert.match(modal, /mapSceneController\.eclipseScene\(this\.mapData\)/);
  assert.match(cardPreview, /mapSceneController\.eclipseScene\(data\)/);
  assert.match(eclipseScene, /buildSolarEclipseVectorLayersForMap\(data\)/);
  assert.match(eclipseScene, /buildLunarEclipseVectorLayers\(data\.subLunarPoints \?\? \[\]\)/);
  assert.ok(!modal.includes('ctx.fillRect(x0, y0, Math.max(1, x1 - x0), cellH)'));
  assert.ok(!cardPreview.includes('ctx.fillRect(x0, y0, Math.max(1, x1 - x0), cellH)'));
  assert.ok(!cardPreview.includes("fillStyle = '#FFD54F'"));
  // Best-observation marker stays circular and translucent (no opaque yellow fill)
  // but needs a crisp white rim so it remains visible on both global and street zoom.
  const bestPointSvg = read('harmonyos/ets-source/resources/base/media/ic_best_point_gold.svg');
  assert.match(bestPointSvg, /fill="#FFD54F" fill-opacity="0\.5/);
  assert.match(bestPointSvg, /stroke="#FFFFFF"/);
  assert.match(modal, /icon: \$r\('app\.media\.ic_best_point_gold'\)/);
  assert.match(modal, /anchorU: 0\.5,\s*\r?\n\s*anchorV: 0\.5/);
  assert.match(modal, /icon: \$r\('app\.media\.ic_best_point_gold'\),[\s\S]*?clickable: true/);
  assert.match(modal, /events\.on\('markerClick', \(marker: map\.Marker\) => \{/);
  assert.match(modal, /this\.bestPointMarkerIds\.indexOf\(clickedId\)/);
  assert.match(modal, /void this\.probeLocation\(coords\[0\], coords\[1\], false, 5\.2, this\.bestPointLabel\(\)\)/);
  assert.match(modal, /for \(let m = 0; m < scene\.markers\.length; m\+\+\)/);
  assert.match(modal, /addBestPointMarker\(controller, marker\.point\.latitude, marker\.point\.longitude, marker\.zIndex\)/);
  assert.ok(!modal.includes('buildGeodesicCircle'));
  assert.ok(!modal.includes('haloRadiusKm'));
  assert.ok(!modal.includes('0x2EFFD54F'));
  assert.ok(!modal.includes('0x99FFD54F'));
  assert.ok(!modal.includes('fillColor: 0xFFFFD54F'));
  assert.ok(!modal.includes('dotRadiusKm'));
  assert.match(cardPreview, /ctx\.fillStyle = 'rgba\(255, 213, 79, 0\.58\)'/);
  assert.match(cardPreview, /ctx\.strokeStyle = 'rgba\(255, 255, 255, 0\.95\)'/);
  // Full-screen eclipse/occultation map always uses the 3D Petal globe; offline
  // reuses the shared local Earth texture support and the map-picker glass header.
  const localGlobe = read('harmonyos/ets-source/panels/location/LocalGlobeMapSupport.ets');
  const glassHeader = read('harmonyos/ets-source/common/ui/MapGlassHeader.ets');
  assert.match(modal, /LocalGlobeMapSupport/);
  assert.match(modal, /localGlobeAllowed/);
  assert.match(modal, /enableOfflineGlobe/);
  assert.match(modal, /sync2DOverlay/);
  assert.match(modal, /MapHeaderRow/);
  assert.match(modal, /topGlassPanel\(\)/);
  assert.match(modal, /legendContent\(\)/);
  assert.doesNotMatch(modal, /safeTop\(\) \+ 64/);
  const presentation = read('harmonyos/ets-source/common/derive/mapPresentation.ets');
  assert.match(presentation, /eclipseMapTopPanelModel/);
  assert.match(presentation, /genericMapTopPanelModel/);
  assert.match(modal, /eclipseMapTopPanelModel/);
  assert.doesNotMatch(modal, /全球平图|Offline flat map|drawOfflineCanvas|\$rawfile\('stellarium\/textures\/earth_cmap\.png'\)/);
  assert.match(localGlobe, /earth_cmap\.png/);
  assert.match(localGlobe, /earth_cmap_mercator/);
  assert.match(localGlobe, /setSphereMapEnabled/);
  assert.match(glassHeader, /onBack/);
  assert.match(glassHeader, /panelGlassStrong/);
  assert.match(glassHeader, /borderRadius\(UI_RADIUS_PANEL\)/);
  const mapChrome = read('harmonyos/ets-source/common/ui/MapChrome.ets');
  assert.match(mapChrome, /Text\(this\.title\)[\s\S]{0,160}maxLines\(3\)/);
  assert.doesNotMatch(mapChrome, /Text\(this\.title\)[\s\S]{0,160}maxLines\(1\)/);

  const fieldSrc = read('harmonyos/ets-source/common/derive/sphericalField.ts');
  const stripTsModule = (s) => s
    .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
    .replace(/import\s*\{[\s\S]*?\}\s*from\s*'[^']*'\s*;?\r?\n/g, '')
    .replace(/^import .*\r?\n/gm, '')
    .replaceAll('export ', '');
  const src = stripTypeScriptTypes(stripTsModule(fieldSrc) + '\n' + stripTsModule(builderSrc));
  const api = new Function(src + '; return { buildSolarEclipseVectorLayers, buildSolarEclipseVectorLayersFromEvaluator, buildSolarEclipseVectorLayersFromField, buildSolarEclipseVectorLayersForMap, buildLunarEclipseVectorLayers, encodeSolarMagnitudeSqrt64, SOLAR_GRID_ENCODING_MAG_SQRT64 };')();
  const deg = Math.PI / 180;
  const centerLat = 20;
  const centerLon = 100;
  const angleToCenter = (lat, lon) => {
    const a = lat * deg;
    const b = centerLat * deg;
    const s = Math.sin(a) * Math.sin(b) + Math.cos(a) * Math.cos(b) * Math.cos((lon - centerLon) * deg);
    return Math.acos(Math.max(-1, Math.min(1, s))) / deg;
  };
  const evaluate = (lat, lon) => Math.max(0, 1.2 - angleToCenter(lat, lon) / 35);
  const vec = api.buildSolarEclipseVectorLayersFromEvaluator(evaluate);
  assert.ok(vec.partial.fillPolygons.length > 0);
  assert.ok(vec.deepPartial.fillPolygons.length > 0);
  const onOctantSeam = (p) => {
    const nearLon = Math.abs(((p.longitude % 90) + 90) % 90) < 0.01 || Math.abs(Math.abs(p.longitude) - 180) < 0.01;
    const nearLat = Math.abs(p.latitude) < 0.01;
    return nearLon || nearLat;
  };
  let partialVerts = 0;
  let maxEdgeDeg = 0;
  let partialRadialErr = 0;
  for (const poly of vec.partial.fillPolygons) {
    partialVerts += poly.length;
    for (let i = 0; i < poly.length; i++) {
      const a = poly[i];
      if (!onOctantSeam(a)) {
        partialRadialErr = Math.max(partialRadialErr, Math.abs(angleToCenter(a.latitude, a.longitude) - 41.3));
      }
      if (i > 0) {
        const b = poly[i - 1];
        if (!(onOctantSeam(a) && onOctantSeam(b))) {
          const dLat = a.latitude - b.latitude;
          const dLon = (a.longitude - b.longitude) * Math.cos(((a.latitude + b.latitude) * 0.5) * deg);
          maxEdgeDeg = Math.max(maxEdgeDeg, Math.hypot(dLat, dLon));
        }
      }
    }
  }
  assert.ok(partialVerts > 400, 'adaptive boundary should have dense vertices: ' + partialVerts);
  assert.ok(maxEdgeDeg < 0.5, 'adaptive contour edge should be short: ' + maxEdgeDeg);
  assert.ok(partialRadialErr < 0.2, 'continuous partial contour should track 0.02: ' + partialRadialErr);
  let deepRadialErr = 0;
  for (const poly of vec.deepPartial.fillPolygons) {
    for (const pt of poly) {
      if (onOctantSeam(pt)) continue;
      deepRadialErr = Math.max(deepRadialErr, Math.abs(angleToCenter(pt.latitude, pt.longitude) - 24.5));
    }
  }
  assert.ok(deepRadialErr < 0.2, 'continuous deep partial contour should track 0.5: ' + deepRadialErr);

  const lunar = api.buildLunarEclipseVectorLayers([[20, 100], [18, 101], [20, 100], [22, 99], [20, 100]]);
  assert.ok(lunar.visible.fillPolygons.length > 0);
  assert.ok(lunar.fullVisible.fillPolygons.length > 0);
  const lunarVerts = lunar.visible.fillPolygons.reduce((n, p) => n + p.length, 0);
  assert.ok(lunarVerts > 400, 'lunar smooth boundary vertices: ' + lunarVerts);

  // Legacy categorical grid remains supported for old payloads/fixtures.
  const legacy = api.buildSolarEclipseVectorLayers('0123', 2, 2);
  assert.equal(legacy.partial.fillPolygons.length, 0);
});

test('semantic CLI opens/closes unified event detail and reports detail/map state', () => {
  assert.match(ability, /openOccultationDetail/);
  assert.match(ability, /closeOccultationDetail/);
  assert.match(ability, /expected empty, selected, first, next, prev or occultation event id/);
  assert.match(catalog, /openOccultationDetail/);
  assert.match(catalog, /closeOccultationDetail/);
  assert.ok(!catalog.includes('setAstroEclipseDetail'));
  assert.ok(!catalog.includes('setAstroEclipseMap'));
  assert.ok(!ability.includes('setAstroEclipseDetail'));
  assert.ok(!ability.includes('viewAstroEclipse'));
  assert.match(host, /commandName === 'openOccultationDetail'/);
  assert.match(host, /commandName === 'closeOccultationDetail'/);
  assert.match(host, /this\.astroCalcCtl\(\)\.openOccultationDetailEvent\(eventId\)/);
  assert.match(host, /this\.astroCalcCtl\(\)\.closeOccultationDetail\(\)/);
  for (const field of ['eclipseMapJd', 'eclipseMapLoading', 'eclipseMapReady', 'eclipseMapGridSize', 'eclipseMapError', 'occultationDetailEventId']) {
    assert.ok(host.includes(field), field);
  }
});
test('eclipse View follows desktop best-point / local / lunar rules with unified jump', () => {
  assert.match(feature, /gotoOccultationEvent: \(e: EclipseItem, localOnly: boolean, label: string\) => void/);
  assert.match(feature, /this\.host\.gotoOccultationEvent\(e, true, this\.eclipseRowTitle\(e\)\)/);
  assert.match(feature, /this\.host\.gotoOccultationEvent\(e, false, this\.eclipseRowTitle\(e\)\)/);
  assert.match(feature, /查看最佳点/);
  assert.match(feature, /本地查看/);
  assert.match(controller, /gotoOccultationEvent\(e: EclipseItem, localOnly: boolean, label: string\): void \{[\s\S]{0,160}occultationViewFromEclipse\(e, localOnly, label\)/);
  assert.match(controller, /this\.hooks\.executeOccultationView\(request\)/);
  assert.match(host, /private executeOccultationView\(request: OccultationViewRequest\): void/);
  assert.doesNotMatch(host, /request\.timeMode/);
  assert.match(host, /this\.timeTransitionCtl\(\)\.animate\(jd,[\s\S]{0,180}selectAndFrame, true\)/);
  assert.match(host, /request\.fovDeg\.toFixed\(1\)/);
  assert.match(host, /this\.locationCtl\(\)\.applyTransientObserverLocation\(locationLabel, request\.latitude, request\.longitude/);
  assert.match(host, /commandName === 'gotoOccultationEvent'/);
  assert.ok(!host.includes("commandName === 'viewAstroEclipse'"));
  assert.ok(!ability.includes('viewAstroEclipse'));
  assert.match(ability, /expected first, occ event id or positive JD/);
  assert.match(ability, /gotoOccultationEvent/);
  assert.match(ability, /setOccultationFilter/);

  const names = ['isEarthEclipseItem', 'gotoOccultationEvent'];
  const source = 'class Controller {\n' + names.map(ctlMethod).join('\n') + '\n}';
  const stripImports = (src) => src
    .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
    .replace(/import\s*\{[\s\S]*?\}\s*from\s*'[^']*'\s*;?\r?\n/g, '')
    .replace(/^import .*\r?\n/gm, '')
    .replaceAll('export ', '');
  const namesSource = stripImports(read('harmonyos/ets-source/common/derive/satelliteNames.ts'));
  const contactsSource = stripImports(read('harmonyos/ets-source/common/derive/occultationContacts.ets'));
  const taxonomySource = stripImports(read('harmonyos/ets-source/common/derive/occultationTaxonomy.ets'));
  const deriveSource = stripImports(read('harmonyos/ets-source/common/derive/occultationEvents.ets'));
  const viewSource = stripImports(read('harmonyos/ets-source/common/derive/occultationView.ets'));
  const planFns = new Function('astroEclipseIsEarth', 'astroEclipseSubtype', 'astroEclipseTitle',
    stripTypeScriptTypes(namesSource + '\n' + contactsSource + '\n' + taxonomySource + '\n' + deriveSource + '\n' + viewSource) +
    '; return { occultationViewFromEclipse };')(
    (e) => (e.occulter === undefined || e.occulter.length === 0) &&
      ((e.observerPlanet ?? '').toLowerCase() === '' || (e.observerPlanet ?? '').toLowerCase() === 'earth'),
    (e) => e.kind === 'lunar' ? 'total' : 'total', (e, lang) => e.kind === 'lunar' ? '月全食' : '日全食');
  const Controller = new Function('occultationViewFromEclipse', stripTypeScriptTypes(source) + '; return Controller;')(
    planFns.occultationViewFromEclipse);
  const ctl = new Controller();
  const calls = [];
  ctl.astroStore = {};
  ctl.hooks = { executeOccultationView: (request) => { calls.push(request); } };
  const solar = { kind: 'solar', jd: 123.5, centralLat: 25.5, centralLng: 33.2, occulter: undefined };
  ctl.gotoOccultationEvent(solar, false, '日全食');
  assert.equal(calls[0].jd, 123.5);
  assert.equal(calls[0].eventTitle, '日全食');
  assert.equal(calls[0].target, 'Sun');
  assert.equal(calls[0].isSolar, true);
  assert.equal(calls[0].siteMode, 'event-best');
  assert.equal(calls[0].latitude, 25.5);
  assert.equal(calls[0].longitude, 33.2);
  assert.equal(calls[0].placeLabel, '最佳观测点');
  assert.equal('timeMode' in calls[0], false);
  assert.equal('preRollDays' in calls[0], false);
  assert.equal(calls[0].selectType, 'Planet');
  assert.equal(calls[0].selectId, 'Sun');
  ctl.gotoOccultationEvent(solar, true, '日全食');
  assert.equal(calls[1].siteMode, 'stay');
  assert.equal(calls[1].placeLabel, '');
  assert.equal(calls[1].latitude, 0);
  const lunar = { kind: 'lunar', jd: 124.5, centralLat: 10, centralLng: 20 };
  ctl.gotoOccultationEvent(lunar, false, '月全食');
  assert.equal(calls[2].jd, 124.5);
  assert.equal(calls[2].target, 'Moon');
  assert.equal(calls[2].isSolar, false);
  assert.equal(calls[2].siteMode, 'stay');
  assert.equal(calls[2].latitude, 0);
  const offEarth = { kind: 'solar', jd: 125.5, occulter: '木卫一', observerPlanet: 'Jupiter', centralLat: 1, centralLng: 2 };
  ctl.gotoOccultationEvent(offEarth, false, '木星日食');
  assert.equal(calls[3].siteMode, 'stay');
  ctl.gotoOccultationEvent({ kind: 'solar', jd: 0 }, false, 'x');
  assert.equal(calls.length, 4);
});

test('eclipse fullscreen map exposes map navigation and threads the callback from calendar/astro detail', () => {
  const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
  const card = read('harmonyos/ets-source/panels/calendar/CalendarEventVisuals.ets');
  const calendarPanel = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');
  assert.match(modal, /onOpenExternalMap\?: \(name: string, latitude: number, longitude: number\) => void/);
  assert.match(modal, /id\('eclipse-map-external-nav'\)/);
  assert.match(modal, /id\('eclipse-map-external-nav-empty'\)/);
  assert.match(modal, /this\.triggerExternalMap\(\)/);
  assert.match(modal, /private triggerExternalMap\(\): void \{[\s\S]*?this\.onOpenExternalMap\(label, lat, lon\)/);
  assert.match(card, /onOpenExternalMap\?: \(name: string, latitude: number, longitude: number\) => void/);
  assert.match(card, /zoomModalBuilder\(\)[\s\S]*?onOpenExternalMap: \(name: string, lat: number, lon: number\): void => \{[\s\S]{0,180}this\.onOpenExternalMap\(name, lat, lon\)/);
  assert.match(calendarPanel, /openExternalMap\?\(name: string, latitude: number, longitude: number\): void/);
  assert.match(calendarPanel, /onOpenExternalMap: this\.host\.openExternalMap/);
  assert.match(feature, /openExternalMap: \(name: string, latitude: number, longitude: number\) => void/);
  assert.match(feature, /CalendarEclipseMapCard\(\{[\s\S]*?onOpenExternalMap:/);
  assert.match(feature, /transitMapModal\(item: PlanetaryTransitItem\)[\s\S]*?onOpenExternalMap:/);
  assert.match(panel, /AstroEclipseTransit\(\{[\s\S]*?openExternalMap: \(name: string, lat: number, lon: number\) => \{ this\.host\.openExternalMap\(name, lat, lon\) \}/);
  assert.match(host, /openExternalMap: \(name: string, latitude: number, longitude: number\): void => \{[\s\S]{0,100}this\.openLocationSharePanel\(name, latitude, longitude\)/);
});
