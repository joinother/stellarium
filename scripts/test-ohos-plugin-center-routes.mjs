import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

// 插件中心路由：ObservingPlanner 已有独立观测面板与本地数据，不能继续落到
// “桌面专用 / 规划中”的不可用分类。新增内置插件必须同步登记路由，避免再次
// 出现“插件已加载、插件中心却显示规划中”的漂移。
const root = new URL('../', import.meta.url)
const source = readFileSync(new URL(
  'harmonyos/ets-source/common/derive/labels.ets', root), 'utf8')
const plain = stripTypeScriptTypes(source
  .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, ''))
const strings = {
  obs_tab_plan: '观测计划'
}
const m = await import('data:text/javascript,' + encodeURIComponent(
  "const I18n = {\n" +
  "  t: (key) => (" + JSON.stringify(strings) + ")[key] ?? key,\n" +
  "  format: (key, values) => key + ':' + values.join('|'),\n" +
  "  getLanguage: () => 'zh_CN',\n" +
  "  pluginName: (name) => name\n" +
  "};\n" +
  "const clamp = (value, low, high) => Math.min(high, Math.max(low, value));\n" + plain))

test('ObservingPlanner routes to the first-class observing panel', () => {
  assert.deepEqual(m.pluginFeatureRoute('ObservingPlanner'),
    { panel: 'observing', kind: 'control' })
  assert.equal(m.pluginCategoryFor('ObservingPlanner'), 'observe')
})

test('ObservingPlanner is presented as an enabled observing-plan feature', () => {
  assert.equal(m.pluginZh('Observing Planner'), '观测计划')
  assert.equal(m.pluginZh('ObservingPlanner'), '观测计划')
  assert.equal(m.pluginHostName('observing'), '观测计划')
  const summary = m.pluginConciseSummary('ObservingPlanner', 'fallback')
  assert.match(summary, /观测计划/)
  assert.doesNotMatch(summary, /记录|分享/)
})

test('every bundled plugin is explicitly classified by the feature route table', () => {
  const cmake = readFileSync(new URL('CMakeLists.txt', root), 'utf8')
  const pluginIds = Array.from(cmake.matchAll(/^\s*ADD_PLUGIN\((\w+)\s+\d\)/gm), (hit) => hit[1])
  assert.ok(pluginIds.length > 20)
  const routeStart = source.indexOf('export function pluginFeatureRoute')
  assert.ok(routeStart >= 0)
  const routeBody = source.slice(routeStart, source.indexOf('\n}', routeStart))
  const missing = pluginIds.filter((id) => !routeBody.includes("id === '" + id + "'"))
  assert.deepEqual(missing, [],
    'bundled plugins missing from pluginFeatureRoute: ' + missing.join(', '))
})

test('ObservingPlanner metadata uses the bundled GPLv2 license and version', () => {
  const cpp = readFileSync(new URL(
    'plugins/ObservingPlanner/src/ObservingPlanner.cpp', root), 'utf8')
  assert.match(cpp, /info\.version = OBSERVINGPLANNER_PLUGIN_VERSION/)
  assert.match(cpp, /info\.license = OBSERVINGPLANNER_PLUGIN_LICENSE/)
  const cmake = readFileSync(new URL('plugins/ObservingPlanner/CMakeLists.txt', root), 'utf8')
  assert.match(cmake, /OBSERVINGPLANNER_PLUGIN_LICENSE="GNU GPLv2 or later"/)
})
