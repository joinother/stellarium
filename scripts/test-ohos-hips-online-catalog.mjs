import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')

test('HipsMgr disables unconsented OHOS startup loadSources and enforces timeout, URL validation, and mutual exclusion', () => {
  const cpp = readFileSync(resolve(root, 'src/core/modules/HipsMgr.cpp'), 'utf8')
  assert.match(cpp, /#ifndef Q_OS_OHOS[\s\S]*if \(hasVisibleSurvey\)[\s\S]*loadSources/)
  assert.match(cpp, /QTimer::singleShot\(12000, reply/)
  assert.match(cpp, /https:\/\/hips\.china-vo\.org\/hipslist/)
  assert.match(cpp, /scheme != QLatin1String\("https"\) && scheme != QLatin1String\("http"\)/)
  assert.match(cpp, /bool HipsMgr::setOnlineHipsSurvey/)
  assert.match(cpp, /bool HipsMgr::addCustomHipsSource/)
  assert.match(cpp, /bool HipsMgr::removeCustomHipsSource/)

  const catalog = readFileSync(resolve(root, 'src/StelOhosCommandCatalog.hpp'), 'utf8')
  for (const cmd of ['loadHipsCatalog', 'getHipsCatalog', 'setHipsSurvey', 'manageCustomHipsSource']) {
    assert.ok(catalog.includes(cmd), `command ${cmd} must be registered in StelOhosCommandCatalog.hpp`)
  }
})

test('SurveyStore, SurveyController, and LayerSpectralSection keep online HiPS collapsed by default and privacy-gated', () => {
  const store = readFileSync(resolve(root, 'harmonyos/ets-source/state/SurveyStore.ets'), 'utf8')
  assert.match(store, /hipsCatalogExpanded: boolean = false/)
  assert.match(store, /hipsCatalogSource: string = 'china-vo'/)

  const ctl = readFileSync(resolve(root, 'harmonyos/ets-source/capability/SurveyController.ets'), 'utf8')
  assert.match(ctl, /isOnlineAllowed\?: \(\) => boolean/)
  assert.match(ctl, /toggleHipsCatalogExpanded\(\)/)
  assert.match(ctl, /loadHipsCatalog\(/)
  assert.match(ctl, /selectOnlineHipsSurvey\(/)
  assert.match(ctl, /addCustomHipsSource\(/)
  assert.match(ctl, /removeCustomHipsSource\(/)

  const ui = readFileSync(resolve(root, 'harmonyos/ets-source/panels/layers/LayerSpectralSection.ets'), 'utf8')
  assert.match(ui, /更多在线 HiPS 巡天/)
  assert.match(ui, /China-VO（国内快）/)
  assert.match(ui, /\+ 自定义源/)
  assert.match(ui, /添加并启用/)

  const inv = readFileSync(resolve(root, 'docs/harmonyos/NETWORK-INVENTORY.md'), 'utf8')
  assert.match(inv, /https:\/\/hips\.china-vo\.org\/hipslist/)
})
