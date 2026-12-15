import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const actions = read('harmonyos/ets-source/common/derive/actions.ets');
const labels = read('harmonyos/ets-source/common/derive/labels.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const skycult = read('harmonyos/ets-source/common/derive/skycult.ets');
const i18n = read('harmonyos/ets-source/capability/I18n.ets');

function slice(source, start, end) {
  const begin = source.indexOf(start);
  const finish = source.indexOf(end, begin + 1);
  assert.ok(begin >= 0 && finish > begin, start);
  return source.slice(begin, finish);
}

function actionApi(zh = true, widgets = true) {
  const code = slice(actions, 'export function moreActions', 'export function automationHubActions')
    .replaceAll('export function ', 'function ');
  const I18n = {
    t: (key) => key,
    getLanguage: () => zh ? 'zh_CN' : 'en',
    pluginName: (name) => name
  };
  return new Function('I18n', 'DEV_TOOLS_ENABLED', 'WIDGETS_FEATURE_ENABLED',
    stripTypeScriptTypes(code) + '; return { moreActions, astronomyHubActions, skyDataHubActions };')(
    I18n, false, widgets);
}

test('astronomy hub groups calendar, astro calculation and world calendars separately', () => {
  const api = actionApi(true);
  assert.deepEqual(api.astronomyHubActions().map((item) => item.panel), ['calendar', 'astro', 'calendars']);
  assert.deepEqual(api.astronomyHubActions().map((item) => item.label), ['天象日历', 'i0274', '世界多历法']);
  const dataPanels = api.skyDataHubActions().map((item) => item.panel);
  for (const moved of ['calendar', 'astro', 'calendars', 'pluginManager', 'widgets']) {
    assert.ok(!dataPanels.includes(moved), moved + ' should not remain in dataHub');
  }
  assert.deepEqual(dataPanels, ['catalogs', 'minorBodies', 'nomenclature', 'satellites', 'meteorshowers', 'nebulaTextures', 'scenery3d']);
  assert.deepEqual(actionApi(true, false).skyDataHubActions().map((item) => item.panel), dataPanels);
  const more = api.moreActions();
  const hubs = more.filter((item) => ['astronomyHub', 'dataHub', 'automationHub'].includes(item.panel));
  assert.deepEqual(hubs.map((item) => item.panel), ['astronomyHub', 'dataHub', 'automationHub']);
  assert.deepEqual(hubs.map((item) => item.label), ['more_astronomy', 'more_sky_data', 'more_automation']);
  assert.ok(hubs.every((item) => item.section === 'more_section_astronomy_extensions'));
  const hubSections = hubs.map((item) => item.section);
  assert.equal(hubSections[0], hubSections[1]);
  assert.equal(hubSections[1], hubSections[2]);
  assert.ok(!more.some((item) => item.panel === 'widgets' && item.section === 'more_section_astronomy_extensions'));
  const withWidgets = actionApi(true, true).moreActions();
  assert.ok(withWidgets.some((item) => item.panel === 'widgets' && item.section === 'more_section_system'));
  assert.ok(more.findIndex((item) => item.panel === 'astronomyHub') < more.findIndex((item) => item.panel === 'dataHub'));
});

test('routes, titles, CLI whitelist and panel dispatch include astronomyHub parents', () => {
  assert.match(actions, /panel === 'observeHub' \|\| panel === 'astronomyHub' \|\| panel === 'dataHub' \|\| panel === 'automationHub'\) return 'more'/);
  assert.match(actions, /astronomyHubActions\(\)\.some\(\(item: ShellAction\) => item\.panel === panel\)\) return 'astronomyHub'/);
  assert.match(labels, /if \(activePanel === 'astronomyHub'\) \{\s*return I18n\.t\('more_astronomy'\)/);
  assert.match(host, /else if \(this\.activePanel === 'astronomyHub'\) \{\s*HubActionList\(\{\s*actions: astronomyHubActions\(\), description: I18n\.t\('more_astronomy_desc'\)/);
  assert.match(skycult, /'observeHub', 'astronomyHub', 'dataHub'/);
  assert.match(i18n, /'more_section_astronomy_extensions': \{ 'en': 'Astronomy & extensions', 'zh_CN': '天文与扩展'/);
  assert.match(i18n, /'more_astronomy_desc': \{ 'en': 'Astronomy calendar, calculations and world calendars', 'zh_CN': '天象日历、天文计算与世界历法'/);
  assert.match(i18n, /'more_sky_data': \{ 'en': 'Sky data', 'zh_CN': '天体数据'/);
  assert.match(i18n, /'more_sky_data_desc': \{ 'en': 'Star catalogs, minor bodies, satellites, meteor showers and scenes', 'zh_CN': '星表、小天体、卫星、流星雨与地景'/);
});
