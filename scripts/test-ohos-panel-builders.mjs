import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');

const GROUPS = [
  'panelContentPrimary',
  'panelContentTimePlace',
  'panelContentQuickSearchSettings',
  'panelContentCalendarAstro',
  'panelContentInstruments',
  'panelContentSkyCultureTools',
  'panelContentRemaining'
];

test('panelContent only dispatches to grouped builders', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const body = host.match(/  panelContent\(\) \{([\s\S]*?)\n  \}/)?.[1] ?? '';
  assert.ok(body.length > 0);
  for (const group of GROUPS) assert.match(body, new RegExp(`this\\.${group}\\(\\)`));
  assert.doesNotMatch(body, /Panel\(\{|HubActionList\(|MorePanel\(/);
  for (const group of GROUPS) {
    const build = host.match(new RegExp(`  ${group}\\(\\) \\{([\\s\\S]*?)\\n  \\}`))?.[1] ?? '';
    assert.ok(build.length > 100, group + ' should contain panel branches');
  }
});

test('all panel routes are still present after the split', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const found = new Set([...host.matchAll(/activePanel === '([^']+)'/g)].map((m) => m[1]));
  const expected = [
    'more', 'devTools', 'observeHub', 'astronomyHub', 'dataHub', 'automationHub', 'object', 'time', 'place',
    'layers', 'quick', 'pointerCoordinates', 'commands', 'settings_quick_legacy', 'search',
    'settings', 'calendar', 'widgets', 'astro', 'help', 'catalogs', 'oculars',
    'mosaicCamera', 'archaeoLines', 'angleMeasure', 'navStars', 'satellites', 'meteorshowers',
    'scenery3d', 'ar', 'skyCultureMaker', 'nebulaTextures', 'calendars', 'minorBodies',
    'nomenclature', 'scripts', 'observing', 'telescope', 'tools', 'audio'
  ];
  for (const panel of expected) assert.ok(found.has(panel), 'missing panel route: ' + panel);
});

test('legacy config fallback renders only for panels no group handles', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const remaining = host.match(/  panelContentRemaining\(\) \{([\s\S]*?)\n  \}/)?.[1] ?? '';
  assert.match(remaining,
    /else if \(this\.activePanel\.length > 0 && !isPanelContentHandled\(this\.activePanel\)\)/,
    'fallback must not fire for panels handled by an earlier group');
  assert.equal((host.match(/ConfigFallbackPanel\(\{/g) ?? []).length, 1);

  const skycult = read('common/derive/skycult.ets');
  const start = skycult.indexOf('export function isCliPanelName');
  const helperStart = skycult.indexOf('export function isPanelContentHandled');
  const end = skycult.indexOf('\n}', helperStart) + 2;
  assert.ok(start >= 0 && helperStart > start && end > helperStart, 'missing panel helpers');
  const code = stripTypeScriptTypes(skycult.slice(start, end).replaceAll('export ', ''));
  const isPanelContentHandled = new Function('DEV_TOOLS_ENABLED', 'AR_FEATURE_ENABLED',
    'WIDGETS_FEATURE_ENABLED', code + ';return isPanelContentHandled')(true, true, true);
  const expected = ['more', 'devTools', 'observeHub', 'astronomyHub', 'dataHub', 'automationHub', 'object', 'time',
    'place', 'layers', 'quick', 'pointerCoordinates', 'commands', 'settings_quick_legacy', 'search',
    'settings', 'calendar', 'widgets', 'astro', 'help', 'catalogs', 'oculars',
    'mosaicCamera', 'archaeoLines', 'angleMeasure', 'navStars', 'satellites', 'meteorshowers',
    'scenery3d', 'ar', 'skyCultureMaker', 'nebulaTextures', 'calendars', 'minorBodies',
    'nomenclature', 'scripts', 'observing', 'telescope', 'tools', 'audio'];
  for (const panel of expected) {
    assert.equal(isPanelContentHandled(panel), true, 'fallback would duplicate panel: ' + panel);
  }
  assert.equal(isPanelContentHandled('config'), false);
  assert.equal(isPanelContentHandled('pluginManager'), false);
});
