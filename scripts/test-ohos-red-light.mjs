import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '');
const controllerSource = stripImports(read('capability/RedLightController.ets'))
  .replace(/export interface[\s\S]*?\n\}/, '');
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(controllerSource)));

function fixture() {
  const calls = [];
  const state = { on: false, brightness: 1 };
  const hooks = {
    isOn: () => state.on,
    setOn: (on) => { state.on = on; calls.push(['on', on]); },
    brightness: () => state.brightness,
    setBrightness: (value) => { state.brightness = value; calls.push(['brightness', value]); },
    applyWindow: async (enabled) => { calls.push(['window', enabled]); },
    applyBrightness: async () => { calls.push(['apply', state.brightness]); },
    persistBrightness: () => { calls.push(['persist']); },
    logFailure: (message) => { calls.push(['log', message]); }
  };
  return { controller: new m.RedLightController(hooks), calls, state };
}

test('red light clamps brightness and serializes window updates', async () => {
  const { controller, calls, state } = fixture();
  controller.setEnabled(true);
  controller.changeBrightness(2, false);
  assert.equal(state.brightness, 1);
  controller.changeBrightness(0, true);
  assert.equal(state.brightness, 0.05);
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.deepEqual(calls.filter((c) => c[0] === 'window'), [['window', true]]);
  assert.ok(calls.some((c) => c[0] === 'persist'));
});

test('dispose restores window brightness once and is idempotent', async () => {
  const { controller, calls } = fixture();
  controller.setEnabled(true);
  controller.dispose();
  controller.dispose();
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.deepEqual(calls.filter((c) => c[0] === 'window'), [['window', true], ['window', false]]);
});

test('host delegates red-light window chain to the controller', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const controller = read('capability/RedLightController.ets');
  assert.match(host, /redLightCtl\(\)\.setEnabled/);
  assert.match(host, /redLightCtl\(\)\.changeBrightness/);
  assert.match(host, /redLightCtl\(\)\.dispose/);
  assert.doesNotMatch(host, /redLightWindowChain|redLightBrightnessTimer/);
  assert.match(controller, /windowChain/);
  assert.match(controller, /setTimeout\([\s\S]*?32/);
  assert.doesNotMatch(controller, /@kit\.|@ohos\.|@State/);
});
