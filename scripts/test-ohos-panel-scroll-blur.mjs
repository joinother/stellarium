import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

// 滚动渐进模糊的依赖隔离：进度走 AppStorage，小节点自行订阅；
// 宿主不得再用 @State 保存进度，否则滚动时会重建整块 panelContent。
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8')

test('panel scroll blur progress is consumed by isolated shell components', () => {
  const layer = read('panels/shell/PanelScrollBlur.ets')
  assert.match(layer, /@StorageProp\('stellariumPanelScrollBlur'\)/)
  assert.match(layer, /export struct PanelScrollBlurLayer/)
  assert.match(layer, /export struct PanelScrollBlurDivider/)
  assert.match(layer, /hitTestBehavior\(HitTestMode\.None\)/)

  const host = read('pages/MainWindowNativeNode.ets')
  assert.doesNotMatch(host, /@State private panelScrollBlurProgress/)
  assert.match(host, /AppStorage\.setOrCreate\('stellariumPanelScrollBlur', raw\)/)
  assert.match(host, /PanelScrollBlurLayer\(\{ glassStrong: this\.hostSlots\(\)\.panelGlassStrong \}\)/)
  assert.match(host, /PanelScrollBlurDivider\(\{ dividerColor: this\.hostSlots\(\)\.border \}\)/)
  // 浮动面板与紧凑面板各一份。
  assert.equal(host.match(/PanelScrollBlurLayer\(/g)?.length, 2)
  assert.equal(host.match(/PanelScrollBlurDivider\(/g)?.length, 2)
})

test('observing list menus use a symbol icon instead of a text ellipsis', () => {
  const plan = read('panels/observing/ObservingPlanTab.ets')
  const records = read('panels/observing/ObservingRecordsTab.ets')
  for (const source of [plan, records]) {
    assert.match(source, /SymbolGlyph\(\$r\('sys\.symbol\.more'\)\)/)
    assert.doesNotMatch(source, /Text\('···'\)/)
  }
})
