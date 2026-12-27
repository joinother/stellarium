import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

const catalogSource = readFileSync(
  new URL('../harmonyos/ets-source/common/derive/help/HelpCatalog.ets', import.meta.url), 'utf8')
const { HELP_TASKS, findHelpTask } = await import(
  `data:text/javascript,${encodeURIComponent(stripTypeScriptTypes(catalogSource))}`)

const i18nSource = readFileSync(
  new URL('../harmonyos/ets-source/capability/I18n.ets', import.meta.url), 'utf8')
const hostSource = readFileSync(
  new URL('../harmonyos/ets-source/pages/MainWindowNativeNode.ets', import.meta.url), 'utf8')
const helpPanelSource = readFileSync(
  new URL('../harmonyos/ets-source/panels/panels/HelpPanel.ets', import.meta.url), 'utf8')
const cultureDescriptionsPo = readFileSync(
  new URL('../po/stellarium-skycultures-descriptions/zh_CN.po', import.meta.url), 'utf8')
const localization = new Set()
for (const match of i18nSource.matchAll(/'([^']+)'\s*:\s*\{([^{}]*)\}/g)) {
  if (/'en'\s*:/.test(match[2]) && /'zh_CN'\s*:/.test(match[2])) localization.add(match[1])
}

function localizationValue(key, language) {
  const match = new RegExp(`'${key}'\\s*:\\s*\\{([^{}]*)\\}`).exec(i18nSource)
  assert.ok(match, `missing help string: ${key}`)
  const value = new RegExp(`'${language}'\\s*:\\s*'((?:\\\\'|[^'])*)'`).exec(match[1])
  assert.ok(value, `missing ${language} help string: ${key}`)
  return value[1]
}

const knownPanels = new Set(['search', 'time', 'place', 'calendar', 'observing', 'layers'])

test('help catalog exposes eight distinct, offline tasks with bounded steps', () => {
  assert.equal(HELP_TASKS.length, 8)
  const ids = new Set()
  for (const task of HELP_TASKS) {
    assert.ok(task.id.length > 0)
    assert.equal(ids.has(task.id), false, `duplicate help task id: ${task.id}`)
    ids.add(task.id)
    assert.ok(task.stepKeys.length >= 3 && task.stepKeys.length <= 6, `${task.id} step count`)
    assert.equal(new Set(task.stepKeys).size, task.stepKeys.length, `${task.id} duplicate step key`)
  }
  assert.equal(findHelpTask('find-object').panelActions[0].panel, 'search')
  assert.deepEqual(findHelpTask('time-place').panelActions.map(action => action.panel), ['time', 'place'])
  assert.equal(findHelpTask('chinese-sky-culture').panelActions[0].layerTab, 5)
  assert.equal(findHelpTask('observing-conditions').panelActions[0].layerTab, 0)
  assert.equal(findHelpTask('landscape').panelActions[0].layerTab, 4)
  assert.equal(findHelpTask('missing-task').id, '')
})

test('help tasks only link to supported panels and every text key is localized', () => {
  for (const task of HELP_TASKS) {
    for (const action of task.panelActions) {
      assert.equal(knownPanels.has(action.panel), true, `unknown panel: ${action.panel}`)
      assert.equal(localization.has(action.panelKey), true, `missing panel label: ${action.panelKey}`)
      if (action.panel === 'layers') {
        assert.equal(Number.isInteger(action.layerTab), true, `${task.id} needs a layer tab`)
      } else {
        assert.equal(action.layerTab, undefined, `${task.id} layer tab on non-layer panel`)
      }
    }
    for (const key of [task.titleKey, task.summaryKey, ...task.stepKeys]) {
      assert.equal(localization.has(key), true, `missing en/zh_CN text: ${key}`)
    }
  }
})

test('traditional Chinese sky culture steps match the localized Explore cultures UI', () => {
  const poName = /#\. Chinese sky culture name\s*\nmsgid "Chinese"\s*\nmsgstr "([^"]+)"/.exec(cultureDescriptionsPo)
  assert.ok(poName, 'missing Chinese sky culture name in zh_CN descriptions PO')
  assert.equal(poName[1], '中国')
  const step1Zh = localizationValue('help_culture_step_1', 'zh_CN')
  const step2Zh = localizationValue('help_culture_step_2', 'zh_CN')
  const step2En = localizationValue('help_culture_step_2', 'en')
  assert.match(step1Zh, /探索文化/)
  assert.match(step2Zh, /“中国”/)
  assert.match(step2Zh, /搜索/)
  assert.match(step2Zh, /细筛/)
  assert.doesNotMatch(step2Zh, /Chinese/)
  assert.doesNotMatch(step2Zh, /中国传统星空/)
  assert.match(step2En, /Chinese/)
})

test('help task subpage consumes system back before leaving the panel', () => {
  assert.match(helpPanelSource, /@ObjectLink helpStore: HelpStore/)
  assert.match(hostSource, /@State private helpStore: HelpStore = new HelpStore\(\)/)
  assert.match(hostSource, /HelpPanel\(\{\s*helpStore: this\.helpStore/)
  const canGoBackStart = hostSource.indexOf('private canGoBackPanel(')
  const canGoBackEnd = hostSource.indexOf('private handlePanelBackTap(')
  const canGoBack = hostSource.slice(canGoBackStart, canGoBackEnd)
  assert.match(canGoBack, /this\.activePanel === 'help' && this\.helpStore\.selectedTaskId\.length > 0/)
  const backStart = hostSource.indexOf('private handlePanelBackTap(')
  const backEnd = hostSource.indexOf('private goBackPanel(')
  const backBlock = hostSource.slice(backStart, backEnd)
  assert.match(backBlock, /this\.activePanel === 'help' && this\.helpStore\.selectedTaskId\.length > 0/)
  assert.match(backBlock, /this\.helpStore\.selectedTaskId = ''/)
  const closeStart = hostSource.indexOf('private closePanel(')
  const closeEnd = hostSource.indexOf('// ===== 命中测试与触摸分发 =====', closeStart)
  const closeBlock = hostSource.slice(closeStart, closeEnd)
  assert.match(closeBlock, /this\.activePanel === 'help'\) \{\s*this\.helpStore\.selectedTaskId = ''/)
  assert.match(hostSource, /if \(panel === 'layers' && layerTab !== undefined\) \{\s*this\.viewTab = layerTab/)
})
