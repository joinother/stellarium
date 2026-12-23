import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const ability = readFileSync(new URL('../harmonyos/ets-source/qability/QAbility.ets', import.meta.url), 'utf8');
// Phase 4l：astro 分支体已下沉到 panels/astro/AstroPanel.ets，UI 断言改读组件文件。
const panel = readFileSync(new URL('../harmonyos/ets-source/panels/astro/AstroPanel.ets', import.meta.url), 'utf8');
const featuresUrl = new URL('../harmonyos/ets-source/panels/astro/features/', import.meta.url);
const featureSources = readdirSync(featuresUrl).filter((name) => name.endsWith('.ets'))
  .map((name) => readFileSync(new URL(name, featuresUrl), 'utf8'));
const featureSource = (name) => featureSources[readdirSync(featuresUrl).filter((file) => file.endsWith('.ets')).indexOf(name)];
const astroUiSources = [panel, ...featureSources].join('\n');
const tonight = featureSource('AstroTonight.ets');
// D7：selectAstroTab / selectAstroGroup / selectAstroFilter 已下沉 capability/AstroCalcController.ets，
// 行为断言改读控制器文件（原宿主 fixture 同步为控制器形状：hooks.animateAstroIn/Out + astroPanelOnScreen）。
const controllerSource = readFileSync(new URL('../harmonyos/ets-source/capability/AstroCalcController.ets', import.meta.url), 'utf8');
function ctlMethod(name) {
  const begin = controllerSource.indexOf('  ' + name + '(');
  assert.ok(begin >= 0, name);
  return controllerSource.slice(begin, controllerSource.indexOf('\n  }', begin) + 4);
}
// Phase A1-2：astroGroupForTab / astroTabItemsForGroup 已迁到 common/derive/astro.ets，
// 宿主不再有它们的 private 方法；从纯函数模块取（通过函数作用域传给 Controller）。
const derive = readFileSync(new URL('../harmonyos/ets-source/common/derive/astro.ets', import.meta.url), 'utf8');
const hub = readFileSync(new URL('../harmonyos/ets-source/common/derive/astroHub.ets', import.meta.url), 'utf8');
function deriveFn(name) {
  const begin = derive.indexOf('export function ' + name + '(');
  assert.ok(begin >= 0, name);
  return stripTypeScriptTypes(derive.slice(begin + 'export '.length, derive.indexOf('\n}', begin) + 2));
}
function hubFn(name) {
  const begin = hub.indexOf('export function ' + name + '(');
  assert.ok(begin >= 0, name);
  return stripTypeScriptTypes(hub.slice(begin + 'export '.length, hub.indexOf('\n}', begin) + 2));
}
function harness() {
  const code = 'class Controller {\n' + ['selectAstroTab', 'selectAstroGroup', 'selectAstroFilter']
    .map(ctlMethod).join('\n') + '\n}';
  const Controller = new Function('astroGroupForTab', 'astroTabItemsForGroup', 'astroPageForTab', stripTypeScriptTypes(code) + '; return Controller;')(
    new Function(deriveFn('astroGroupForTab') + '; return astroGroupForTab;')(),
    new Function('I18n', deriveFn('astroTabItemsForGroup') + '; return astroTabItemsForGroup;')({ t: k => k }),
    new Function(hubFn('astroPageForTab') + '; return astroPageForTab;')());
  const controller = new Controller();
  const callbacks = [];
  const animations = [];
  const loads = [];
  // D7 fixture：控制器注入 (port, media, astro/ephemeris/wut/search store, hooks)，此处只装配
  // 三个被测方法用到的 astroStore / wutStore / hooks 与两个草稿字段。
  controller.astroStore = { astroTab: 5, astroGroup: 0, astroPage: 'tonight', astroContentOpacity: 1, astroContentOffsetX: 0 };
  controller.wutStore = { wutPeriod: 'evening', wutMinAltitude: 0, wutMaxMagnitude: 6, wutDirection: 'all', loadWutTargets: () => loads.push('wut') };
  // §9 P0 S4：loadAstroTab 已自 AstroStore 迁入 AstroCalcController（桥加载/请求序号随之）。
  controller.loadAstroTab = tab => loads.push(tab);
  controller.cancelAstroToolLoads = () => {};
  controller.astroRequestedTab = -1;
  controller.astroTransitionId = 0;
  controller.panelVisible = true;
  controller.activePanel = 'astro';
  controller.hooks = {
    publishAstroPanelState: () => {},
    astroPanelOnScreen: () => controller.panelVisible !== false && controller.activePanel === 'astro',
    scrollAstroPanelToTop: () => {},
    saveAppSettings: () => {},
    animateAstroIn: (durationMs, onFinish, action) => {
      animations.push({ duration: durationMs, curve: 'in' });
      action();
      callbacks.push(onFinish);
    },
    animateAstroOut: (durationMs, onFinish, action) => {
      animations.push({ duration: durationMs, curve: 'out' });
      action();
      callbacks.push(onFinish);
    }
  };
  return { controller, animations, loads, flush: () => { while (callbacks.length) callbacks.shift()(); } };
}

test('every astronomy click site has light press feedback; all 61 selected backgrounds animate', () => {
  assert.ok(tonight.length > 0);
  assert.equal((astroUiSources.match(/\.onClick\(/g) ?? []).length, 120);
  assert.equal((astroUiSources.match(/\.clickEffect\(/g) ?? []).length, 119);
  assert.equal((astroUiSources.match(/duration: UI_OPTION_ANIMATION_MS, curve: Curve\.EaseOut/g) ?? []).length, 61);
  assert.doesNotMatch(astroUiSources, /springMotion|geometryTransition/);
});

test('the content wrapper only translates/fades; outer panel scroll owns scrolling', () => {
  // The astro content must not create an inner Scroll: the host's outer panel
  // scroll owns scrolling, otherwise long result lists are clipped and hidden.
  assert.doesNotMatch(panel, /Scroll\(this\.scroller\)/);
  assert.match(panel, /id\('astro-content'\)\.opacity\(this\.store\.astroContentOpacity\)\.translate\(\{ x: this\.store\.astroContentOffsetX \}\)/);
  assert.doesNotMatch(panel, /\.height\(this.astroContent|if \(this.astroContentOpacity/);
});

test('tonight loading feedback follows filters so starting a calculation cannot push the controls', () => {
  assert.ok(tonight.indexOf('if (this.wutStore.wutLoading)') > tonight.indexOf("this.host.selectAstroFilter('direction',"));
  assert.ok(tonight.indexOf('if (this.wutStore.wutLoading)') < tonight.indexOf('if (this.wutStore.wutHint.length'));
});

test('switching follows displayed tab order rather than numeric IDs and uses detail timing', () => {
  const state = harness();
  state.controller.astroStore.astroTab = 9;
  state.controller.selectAstroTab(0);
  assert.equal(state.controller.astroStore.astroContentOffsetX, -8);
  // The controller prefetches the destination immediately so the page is ready before the fade.
  assert.deepEqual(state.loads, [0]);
  state.flush();
  assert.deepEqual(state.loads, [0]);
  assert.equal(state.controller.astroStore.astroGroup, 1);
  assert.equal(state.controller.astroStore.astroPage, 'positions');
  assert.equal(state.controller.astroStore.astroContentOpacity, 1);
  assert.deepEqual(state.animations.map(item => [item.duration, item.curve]), [[80, 'in'], [140, 'out']]);
  state.controller.selectAstroTab(9);
  assert.equal(state.controller.astroStore.astroContentOffsetX, 8);
  state.flush();
});

test('repeated active tool does not reload; group selection returns to the hub without loading', () => {
  const state = harness();
  state.controller.selectAstroTab(5);
  state.controller.selectAstroGroup(0);
  state.flush();
  assert.deepEqual(state.loads, []);
  assert.equal(state.animations.length, 0);
  assert.equal(state.controller.astroStore.astroPage, 'hub');
  assert.equal(state.controller.astroStore.astroGroup, 0);
});

test('selecting the saved tool from the hub still enters the tool page', () => {
  const state = harness();
  state.controller.astroStore.astroPage = 'hub';
  state.controller.selectAstroTab(5);
  state.flush();
  assert.deepEqual(state.loads, [5]);
  assert.equal(state.controller.astroStore.astroPage, 'tonight');
  assert.equal(state.controller.astroStore.astroTab, 5);
});

test('rapid changes only commit and load the last target', () => {
  const state = harness();
  state.controller.selectAstroTab(2);
  state.controller.selectAstroTab(4);
  state.controller.selectAstroTab(0);
  state.flush();
  assert.equal(state.controller.astroStore.astroTab, 0);
  assert.equal(state.controller.astroStore.astroPage, 'positions');
  // Every tapped destination is prefetched; only the last one is committed to the store.
  assert.deepEqual(state.loads, [2, 4, 0]);
  assert.equal(state.controller.astroRequestedTab, -1);
});

test('returning to the original tab during fade cancels the earlier destination', () => {
  const state = harness();
  state.controller.selectAstroTab(2);
  state.controller.selectAstroTab(5);
  state.flush();
  assert.equal(state.controller.astroStore.astroTab, 5);
  assert.deepEqual(state.loads, [2, 5]);
  assert.equal(state.controller.astroStore.astroContentOpacity, 1);
});

test('closing during a transition does not load a hidden computation', () => {
  const state = harness();
  state.controller.selectAstroTab(7);
  state.controller.panelVisible = false;
  state.flush();
  // The tap already started the prefetch; hiding the panel aborts the commit, not the in-flight load.
  assert.deepEqual(state.loads, [7]);
  assert.equal(state.controller.astroRequestedTab, -1);
  assert.equal(state.controller.astroStore.astroPage, 'eclipseTransit');
  assert.equal(state.controller.astroStore.astroContentOpacity, 1);
});

test('filter commands and touch use one validated state path; repeated values do not recalculate', () => {
  const state = harness();
  for (const [key, value] of [['period', 'morning'], ['altitude', '20'], ['magnitude', '8'], ['direction', 'east']]) {
    state.controller.selectAstroFilter(key, value);
    state.controller.selectAstroFilter(key, value);
    assert.ok(tonight.includes("this.host.selectAstroFilter('" + key + "',"));
  }
  state.controller.selectAstroFilter('period', 'nonsense');
  state.controller.selectAstroFilter('altitude', '-90');
  assert.equal(state.loads.length, 4);
  assert.equal(state.controller.wutStore.wutPeriod, 'morning');
  for (const command of ['setAstroTab', 'setAstroGroup', 'setAstroFilter', 'setAstroEclipseMode', 'getAstroPanelState']) {
    assert.ok(ability.includes("'" + command + "'"));
  }
});
