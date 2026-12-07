import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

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
    'more', 'devTools', 'observeHub', 'dataHub', 'automationHub', 'object', 'time', 'place',
    'layers', 'quick', 'pointerCoordinates', 'commands', 'settings_quick_legacy', 'search',
    'settings', 'calendar', 'widgets', 'astro', 'help', 'catalogs', 'bookmarks', 'oculars',
    'mosaicCamera', 'archaeoLines', 'angleMeasure', 'navStars', 'satellites', 'meteorshowers',
    'scenery3d', 'ar', 'skyCultureMaker', 'nebulaTextures', 'calendars', 'minorBodies',
    'nomenclature', 'scripts', 'observing', 'telescope', 'tools', 'audio'
  ];
  for (const panel of expected) assert.ok(found.has(panel), 'missing panel route: ' + panel);
});
