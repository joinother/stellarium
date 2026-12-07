import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');
const source = read('capability/QuickPanelInteractionController.ets')
  .replace(/export interface[\s\S]*?\n\}/, '');
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(source)));

function fixture(expanded, atTop = true) {
  const state = { expanded, offset: 0, progress: 0, commits: [], snaps: 0 };
  const hooks = {
    expanded: () => state.expanded,
    candidateAtTop: () => atTop,
    setDampOffset: (v) => { state.offset = v; },
    setDampProgress: (v) => { state.progress = v; },
    commitExpanded: (v) => { state.commits.push(v); state.expanded = v; },
    snapBack: () => { state.snaps += 1; }
  };
  return { controller: new m.QuickPanelInteractionController(hooks), state };
}

test('wheel accumulation expands after the damping threshold', () => {
  const { controller, state } = fixture(false);
  controller.handleAxis(20);
  assert.ok(state.offset > 0);
  assert.ok(state.progress > 0 && state.progress < 1);
  controller.handleAxis(22);
  assert.deepEqual(state.commits, [true]);
  controller.cancelPending();
});

test('expanded wheel collapses only at the top and past threshold', () => {
  const { controller, state } = fixture(true, false);
  controller.handleAxis(-60);
  assert.deepEqual(state.commits, []);
  controller.cancelPending();
  const top = fixture(true, true);
  top.controller.handleAxis(-30);
  assert.ok(top.state.offset < 0);
  top.controller.handleAxis(-25);
  assert.deepEqual(top.state.commits, [false]);
  top.controller.cancelPending();
});

test('touch pull expands and push collapses at the same thresholds', () => {
  const expand = fixture(false);
  expand.controller.touchDown(100);
  expand.controller.touchMove(80);
  assert.ok(expand.state.offset > 0);
  expand.controller.touchMove(50);
  assert.deepEqual(expand.state.commits, [true]);

  const collapse = fixture(true, true);
  collapse.controller.touchDown(100);
  collapse.controller.touchMove(130);
  assert.ok(collapse.state.offset < 0);
  collapse.controller.touchMove(165);
  assert.deepEqual(collapse.state.commits, [false]);
});

test('host delegates quick panel damping to the controller', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const controller = read('capability/QuickPanelInteractionController.ets');
  assert.match(host, /quickPanelCtl\(\)\.handleAxis/);
  assert.match(host, /quickPanelCtl\(\)\.touchDown/);
  assert.match(host, /quickPanelCtl\(\)\.touchMove/);
  assert.match(host, /quickPanelCtl\(\)\.touchEnd/);
  assert.doesNotMatch(host, /quickWheelAccum|quickWheelResetTimer|quickTouchActive|quickTouchStartY|quickTouchSnapped/);
  assert.match(controller, /EXPAND_THRESHOLD = 42/);
  assert.match(controller, /COLLAPSE_THRESHOLD = 52/);
  assert.match(controller, /setTimeout\([\s\S]*?280/);
  assert.doesNotMatch(controller, /@kit\.|@ohos\.|@State/);
});
