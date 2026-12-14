import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const controller = readFileSync(new URL('../harmonyos/ets-source/capability/AstroCalcController.ets', import.meta.url), 'utf8');
const wutStore = readFileSync(new URL('../harmonyos/ets-source/state/WutStore.ets', import.meta.url), 'utf8');
const host = readFileSync(new URL('../harmonyos/ets-source/pages/MainWindowNativeNode.ets', import.meta.url), 'utf8');
const astroPanel = readFileSync(new URL('../harmonyos/ets-source/panels/astro/AstroPanel.ets', import.meta.url), 'utf8');
const hubPanel = readFileSync(new URL('../harmonyos/ets-source/panels/astro/hub/AstroCalcHub.ets', import.meta.url), 'utf8');

test('every astro long-running loader can be cancelled by its sequence', () => {
  assert.match(controller, /getRTSCalendar[\s\S]*?480, \(\) => requestId !== this\.rtsCalendarLoadSequence\)/);
  assert.match(controller, /getObservabilityCalendar[\s\S]*?240, \(\) => requestId !== this\.graphLoadSequence\)/);
  assert.match(controller, /getMoonPhases[\s\S]*?days >= 90 \? 600 : 240, \(\) => requestId !== this\.moonPhaseRequestSequence\)/);
  assert.match(controller, /getEclipses[\s\S]*?600, \(\) => requestId !== this\.eclipseLoadSequence\)/);
  assert.match(wutStore, /900, \(\) => requestId !== this\.wutRequestSequence\)/);
});

test('leaving a tool, returning to the hub, and closing the panel cancel active loads', () => {
  const group = controller.slice(controller.indexOf('  selectAstroGroup('), controller.indexOf('  openAstroHub('));
  assert.match(group, /this\.cancelAstroToolLoads\(\)/);
  const openHub = controller.slice(controller.indexOf('  openAstroHub('), controller.indexOf('  selectAstroTab('));
  assert.match(openHub, /this\.cancelAstroToolLoads\(\)/);
  const selectTab = controller.slice(controller.indexOf('  selectAstroTab('), controller.indexOf('  // 通用平滑时刻跳转'));
  assert.match(selectTab, /if \(this\.astroStore\.astroPage !== 'hub'\) this\.cancelAstroToolLoads\(\)/);
  assert.match(controller, /cancelAstroToolLoads\(\): void/);
  assert.match(controller, /private cancelEclipsePolling\(\): void/);
  assert.match(controller, /requestInteractive\('getEclipses', JSON\.stringify\(\{ cancel: true \}\)/);
  assert.match(controller, /this\.wutStore\.cancelWutTargets\(\)/);
  assert.match(wutStore, /cancelWutTargets\(\): void/);
  assert.match(wutStore, /port\.fire\('getWutTargets', '\{"cancel":true\}'\)/);
  assert.match(host, /if \(this\.activePanel === 'astro' && \(!nextVisible \|\| panel !== 'astro'\)\) \{\s*\n\s*this\.astroCalcCtl\(\)\.cancelAstroToolLoads\(\)/);
});

test('hub shows a generated badge without triggering any calculation', () => {
  assert.match(hubPanel, /@Prop readyPages: string = ''/);
  assert.match(hubPanel, /this\.readyPages\.split\(','\)\.indexOf\(tool\.page\) >= 0/);
  assert.match(hubPanel, /this\.t\('已生成', 'Generated'\)/);
  assert.match(astroPanel, /readyPages: this\.readyPages\(\)/);
  assert.match(astroPanel, /private readyPages\(\): string \{/);
  assert.doesNotMatch(astroPanel.slice(astroPanel.indexOf('private readyPages()'), astroPanel.indexOf('@Builder', astroPanel.indexOf('private readyPages()'))), /loadAstroTab|loadEclipses|request/);
});

test('long-running astro requests retry transient startup bridge errors', () => {
  assert.match(host, /response\.error === 'bridge not available'/);
  assert.match(host, /response\.error === 'bridge parse failed'/);
  assert.match(host, /response\.error === 'command timeout'/);
  assert.match(host, /if \(transientStartupError && attempt < maxAttempts\)/);
  assert.match(controller, /requestLongRunning\('getEclipses'/);
});

console.log('AstroCalc tool cancel checks OK.');
