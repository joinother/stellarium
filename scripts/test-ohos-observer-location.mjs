import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const plain = source => stripTypeScriptTypes(source.replace(/^import .*\r?\n/gm, '').replace(/^@Observed\r?\n/gm, '').replaceAll('export ', ''));
const translate = { t: key => key };
const storage = new Map();
const Controller = new Function('I18n', 'hilog', 'AppStorage', 'planetZh', 'quickLocationLabel', 'approximateTimeZoneDisplay',
  `${plain(read('harmonyos/ets-source/capability/LocationController.ets'))}; return LocationController;`)(
  translate, { info() {}, warn() {} }, { setOrCreate: (key, value) => storage.set(key, value) }, name => name,
  (source, name) => name, () => 'system');
const Store = new Function('I18n', 'planetZh',
  `${plain(read('harmonyos/ets-source/state/SessionToolStore.ets'))}; return SessionToolStore;`)(translate, name => name);

function fixture(planet = 'Moon') {
  const requests = [];
  const writes = [];
  const hints = [];
  const picker = {
    locationPickerName: 'Site', locationPickerLatitude: 12, locationPickerLongitude: 34,
    locationPickerAltitude: 15, locationSource: 'map', hierCity: 'Old city',
    setPickerLocation(name, latitude, longitude, altitude) {
      Object.assign(this, { locationPickerName: name, locationPickerLatitude: latitude,
        locationPickerLongitude: longitude, locationPickerAltitude: altitude });
    },
    locationDisplayName: name => name
  };
  const recent = [];
  const locations = { locationMapProvider: 'huawei', locSearchQuery: 'Earth city',
    searchLocations(query) { this.locSearchQuery = query; }, formatDegrees: value => String(value),
    recordRecentLocation(name, latitude, longitude, altitude, planet) {
      recent.push({ name, latitude, longitude, altitude, planet });
    } };
  const session = {
    observerPlanet: planet,
    observerPlanetPending: false,
    // 与 SessionToolStore.observerPlanetLabel 一致：下拉与位置条目共用同一中文标签。
    observerPlanetLabel: name => name === 'Phobos' ? '火卫一' : name
  };
  const texts = [];
  const port = {
    requestWhenReady: (name, payload, success, failure) => requests.push({ name, payload, success, failure }),
    requestInteractive: (name, payload, success) => requests.push({ name, payload, success })
  };
  let persisted = '';
  const tonightRefreshes = [];
  const controller = new Controller(port, {
    writeObserverLocation: async json => writes.push(JSON.parse(json)),
    readObserverLocation: async () => persisted
  }, picker, locations, session, {
    flashHint: text => hints.push(text), refreshState() {}, loadObserverInfo() {},
    refreshTonightData: () => { tonightRefreshes.push(session.observerPlanet); },
    setObserverPlanetCrossStore: name => { session.observerPlanet = name; },
    setLocationTexts: (location, coordinate, altitude) => texts.push({ location, coordinate, altitude }),
    privacyAllowed: () => true, inForeground: () => true, hasPrivacyConsent: () => true
  });
  return { controller, picker, locations, recent, session, requests, writes, hints, tonightRefreshes,
    texts, persist: record => { persisted = JSON.stringify(record); } };
}

test('applying the map retains the selected extraterrestrial observer', () => {
  for (const planet of ['Moon', 'Mars', 'Venus']) {
    const context = fixture(planet);
    context.controller.applyPickerLocation();
    assert.equal(context.requests[0].name, 'setObserverPlanet');
    assert.equal(context.requests[0].payload, `${planet}|12|34|15|Site`);
    assert.deepEqual(context.writes, []);
    context.requests[0].success({ ok: true });
    assert.equal(context.writes[0].planet, planet);
    assert.equal(context.session.observerPlanetPending, false);
  }
});

test('place location row uses the same localized body name as the observer dropdown', () => {
  const context = fixture('Mars');
  context.controller.setLocation('Site', 12, 34, 15, 'Phobos');
  assert.equal(context.requests[0].name, 'setObserverPlanet');
  context.requests[0].success({ ok: true, planetName: 'Phobos', locationName: 'Site',
    latitude: 12, longitude: 34, altitude: 15 });
  assert.equal(context.texts.length, 1);
  assert.match(context.texts[0].location, /火卫一$/);
  assert.doesNotMatch(context.texts[0].location, /Phobos/);
});

test('switches are serialized and only native success commits or persists a destination', () => {
  for (const callback of ['success', 'failure']) {
    const context = fixture('Earth');
    context.controller.setObserverPlanet('Mars');
    context.controller.setObserverPlanet('Venus');
    assert.equal(context.requests.length, 1);
    assert.equal(context.session.observerPlanet, 'Earth');
    assert.equal(context.session.observerPlanetPending, true);
    context.requests[0][callback]({ ok: false });
    assert.equal(context.session.observerPlanet, 'Earth');
    assert.equal(context.session.observerPlanetPending, false);
    assert.deepEqual(context.writes, []);
    assert.equal(context.hints.length, 1);
  }
});

test('success uses actual native coordinates and clears Earth-only state when leaving Earth', () => {
  const context = fixture('Earth');
  context.controller.setObserverPlanet('Mars');
  context.requests[0].success({ ok: true, planetName: 'Mars', locationName: 'Landing site', latitude: 11,
    longitude: 22, altitude: 33 });
  assert.deepEqual(context.writes[0], { name: 'Landing site', planet: 'Mars', latitude: 11,
    longitude: 22, altitude: 33, source: 'map', detail: '' });
  assert.equal(context.locations.locationMapProvider, 'offline');
  assert.equal(context.locations.locSearchQuery, '');
  assert.equal(context.picker.hierCity, '');
});

test('transient eclipse preview updates picker and quick-panel title without persisting', () => {
  const context = fixture('Earth');
  let completed = 0;
  context.controller.applyTransientObserverLocation('最佳观测点', 10, 20, 0, 'Earth', 'named', '', () => {
    completed += 1;
  });
  assert.equal(context.requests[0].name, 'setObserverPlanet');
  assert.equal(context.requests[0].payload, 'Earth|10|20|0|最佳观测点');
  context.requests[0].success({ ok: true, planetName: 'Earth', locationName: '最佳观测点',
    latitude: 10, longitude: 20, altitude: 0 });
  assert.equal(completed, 1);
  assert.equal(context.picker.locationPickerName, '最佳观测点');
  assert.equal(context.picker.locationPickerLatitude, 10);
  assert.equal(context.picker.locationPickerLongitude, 20);
  assert.equal(context.picker.locationSource, 'named');
  assert.match(context.texts[0].location, /最佳观测点/);
  assert.deepEqual(context.writes, [], 'preview location must not overwrite persisted observer location');
  assert.deepEqual(context.recent, [], 'preview location must not be recorded as a recent location');
  assert.deepEqual(context.hints, [], 'preview location must not show a success toast');
  assert.deepEqual(context.tonightRefreshes, ['Earth']);
  // Restoring the original GPS point restores the GPS source/detail without a network round-trip.
  context.controller.applyTransientObserverLocation('原位置', 12, 34, 15, 'Earth', 'gps', '南山区', () => {});
  assert.equal(context.requests[1].payload, 'Earth|12|34|15|原位置');
  context.requests[1].success({ ok: true, planetName: 'Earth', locationName: '原位置',
    latitude: 12, longitude: 34, altitude: 15 });
  assert.equal(context.picker.locationSource, 'gps');
  assert.equal(context.picker.gpsPlaceDetail, '南山区');
  assert.deepEqual(context.writes, []);
});

test('floating GPS altitude is normalized to native integer meters and site separators are escaped', () => {
  const context = fixture();
  context.controller.setLocation('A|B', 12, 34, 15.8, 'Earth', false, 'gps');
  assert.equal(context.requests[0].payload, 'Earth|12|34|16|A B');
  context.requests[0].success({ ok: true });
  assert.equal(context.writes[0].altitude, 16);
  assert.equal(context.writes[0].source, 'gps');
  assert.deepEqual(context.tonightRefreshes, ['Earth'], 'a committed location invalidates and refreshes tonight data');
});

test('invalid coordinates cannot reach the native bridge or persistence', () => {
  for (const [latitude, longitude] of [[NaN, 0], [91, 0], [0, 181], [0, Infinity]]) {
    const context = fixture();
    context.controller.setLocation('Invalid', latitude, longitude, 0, 'Earth');
    assert.deepEqual(context.requests, []);
    assert.deepEqual(context.writes, []);
  }
});

test('restoring an extraterrestrial saved point never routes it through Earth', async () => {
  const context = fixture('Earth');
  context.persist({ name: 'Moon base', planet: 'Moon', latitude: -5, longitude: 20, altitude: 100, source: 'map' });
  await context.controller.restoreObserverLocation();
  assert.equal(context.requests[0].payload, 'Moon|-5|20|100|Moon base');
  context.requests[0].success({ ok: true });
  assert.equal(context.writes[0].planet, 'Moon');
  assert.deepEqual(context.hints, []);
});

test('the Earth online map cannot be activated while observing another body', () => {
  const context = fixture();
  context.locations.locationMapProvider = 'offline';
  context.controller.setLocationMapProvider('huawei');
  assert.equal(context.locations.locationMapProvider, 'offline');
  context.session.observerPlanet = 'Earth';
  context.controller.setLocationMapProvider('huawei');
  assert.equal(context.locations.locationMapProvider, 'huawei');
});

test('engine enumeration retains Mercury, Venus and moons, using localized names and safe bundled maps', () => {
  const store = new Store();
  store.attachPort({ requestInteractive: (command, payload, success) => success({ ok: true,
    planets: ['Earth', 'Mercury', 'Venus', 'Io'], observerPlanets: [
      { name: 'Io', displayName: '木卫一', mapTexture: 'io.png' },
      { name: 'Venus', displayName: '金星', mapTexture: '../secret.png' }
    ] }) }, () => {});
  store.loadPlanetList();
  assert.deepEqual(store.planetList, ['Earth', 'Mercury', 'Venus', 'Io']);
  assert.equal(store.observerPlanetLabel('Io'), '木卫一');
  store.observerPlanet = 'Io';
  assert.equal(store.observerPlanetMapTexture(), 'io.png');
  store.observerPlanet = 'Venus';
  assert.equal(store.observerPlanetMapTexture(), '');
});

test('observer planets sort Earth trio first, then Sun and major planets with moons, then minor bodies', () => {
  // Mirrors the engine order: getAllPlanets() is catalogue order, not observing order.
  const planets = ['1P/Halley', 'Io', '(1) Ceres', 'Charon', 'Jupiter', 'Mars Observer',
    'Moon', 'Sun', 'Earth', 'Pluto', 'Mars', 'Phobos', 'Earth Observer'];
  const observerPlanets = [
    { name: '1P/Halley', displayName: '哈雷彗星', mapTexture: 'halley.png', type: 'comet', parent: '' },
    { name: 'Io', displayName: '木卫一', mapTexture: 'io.png', type: 'moon', parent: 'Jupiter' },
    { name: '(1) Ceres', displayName: '谷神星', mapTexture: 'ceres.png', type: 'asteroid', parent: '' },
    { name: 'Charon', displayName: '冥卫一', mapTexture: 'charon.png', type: 'moon', parent: 'Pluto' },
    { name: 'Jupiter', displayName: '木星', mapTexture: 'jupiter.png', type: 'planet', parent: '' },
    { name: 'Mars Observer', displayName: '火星全览点', mapTexture: 'mars.png', type: 'observer', parent: '' },
    { name: 'Moon', displayName: '月球', mapTexture: 'moon.png', type: 'moon', parent: 'Earth' },
    { name: 'Sun', displayName: '太阳', mapTexture: 'sun.png', type: 'star', parent: '' },
    { name: 'Earth', displayName: '地球', mapTexture: '', type: 'planet', parent: '' },
    { name: 'Pluto', displayName: '冥王星', mapTexture: 'pluto.png', type: 'plutino', parent: '' },
    { name: 'Mars', displayName: '火星', mapTexture: 'mars.png', type: 'planet', parent: '' },
    { name: 'Phobos', displayName: '火卫一', mapTexture: 'phobos.png', type: 'moon', parent: 'Mars' },
    { name: 'Earth Observer', displayName: '地球全览点', mapTexture: '', type: 'observer', parent: '' }
  ];
  const store = new Store();
  store.attachPort({ requestInteractive: (command, payload, success) => success({ ok: true,
    planets, observerPlanets }) }, () => {});
  store.loadPlanetList();
  const expected = ['Earth', 'Moon', 'Earth Observer', 'Sun', 'Mars', 'Phobos', 'Mars Observer',
    'Jupiter', 'Io', 'Pluto', 'Charon', '(1) Ceres', '1P/Halley'];
  assert.deepEqual(store.planetList, expected);
  assert.deepEqual(store.observerPlanets.map(item => item.name), expected);
});
