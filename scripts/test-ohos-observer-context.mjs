import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');

function loadObserverContext() {
  const source = stripTypeScriptTypes(
    read('harmonyos/ets-source/common/derive/observerContext.ets')
      .replaceAll('export interface ', 'interface ')
      .replaceAll('export function ', 'function ')
  );
  return new Function(source + '; return { resolveEarthObserverContext };')();
}
const { resolveEarthObserverContext } = loadObserverContext();

function input(overrides = {}) {
  return {
    earthObserver: true,
    astroJd: 2461400.5,
    astroLatitude: 10.5,
    astroLongitude: 20.5,
    astroAltitude: 100,
    observerLatitude: 39.9,
    observerLongitude: 116.4,
    pickerAltitude: 44,
    label: ' 北京 ',
    fallbackJd: 2461500.5,
    includeJd: true,
    includeLabel: true,
    ...overrides
  };
}

test('earth observer context uses live site and clamps altitude', () => {
  const result = resolveEarthObserverContext(input());
  assert.equal(result.jd, 2461400.5);
  assert.equal(result.latitude, 39.9);
  assert.equal(result.longitude, 116.4);
  assert.equal(result.altitudeM, 44);
  assert.equal(result.label, '北京');
  const clamped = resolveEarthObserverContext(input({ pickerAltitude: -20 }));
  assert.equal(clamped.altitudeM, 0);
});

test('non-earth observer and invalid inputs fall back to astro context then defaults', () => {
  const nonEarth = resolveEarthObserverContext(input({ earthObserver: false }));
  assert.equal(nonEarth.latitude, 10.5);
  assert.equal(nonEarth.longitude, 20.5);
  assert.equal(nonEarth.altitudeM, 100);
  assert.equal(nonEarth.label, '北京');
  const missing = resolveEarthObserverContext(input({
    earthObserver: true,
    astroJd: NaN,
    astroLatitude: NaN,
    astroLongitude: NaN,
    astroAltitude: NaN,
    observerLatitude: 0,
    observerLongitude: 0,
    pickerAltitude: NaN,
    label: ''
  }));
  assert.equal(missing.jd, 2461500.5);
  assert.equal(missing.latitude, 39.9);
  assert.equal(missing.longitude, 116.4);
  assert.equal(missing.altitudeM, 0);
  assert.equal(missing.label, '');
});

test('include flags control jd and label without changing site resolution', () => {
  const noJd = resolveEarthObserverContext(input({ includeJd: false, astroJd: NaN, fallbackJd: 123 }));
  assert.equal(noJd.jd, 0);
  const noLabel = resolveEarthObserverContext(input({ includeLabel: false }));
  assert.equal(noLabel.label, '');
  assert.equal(noLabel.latitude, 39.9);
  const invalidJd = resolveEarthObserverContext(input({ astroJd: 100 }));
  assert.equal(invalidJd.jd, 2461500.5);
});

test('host uses the shared helper for all three observer context hooks', () => {
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  assert.match(host, /import \{ resolveEarthObserverContext \} from '\.\.\/common\/derive\/observerContext'/);
  assert.equal((host.match(/resolveEarthObserverContext\(\{/g) || []).length, 3);
  assert.doesNotMatch(host, /const pickerAlt = this\.locationPickerStore\.locationPickerAltitude/);
});
