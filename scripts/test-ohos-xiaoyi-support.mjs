import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

const supportSource = readFileSync(
  new URL('../harmonyos/ets-source/common/derive/xiaoyiSupport.ets', import.meta.url), 'utf8')
const {
  isXiaoyiDeviceSupported,
  xiaoyiAgentConfigured,
  xiaoyiFailureMessageKey,
  xiaoyiReasonFromError
} = await import(`data:text/javascript,${encodeURIComponent(stripTypeScriptTypes(supportSource))}`)

const i18nSource = readFileSync(
  new URL('../harmonyos/ets-source/capability/I18n.ets', import.meta.url), 'utf8')
const entrySource = readFileSync(
  new URL('../harmonyos/ets-source/panels/help/XiaoyiEntry.ets', import.meta.url), 'utf8')
const flagSource = readFileSync(
  new URL('../harmonyos/ets-source/common/config/OhosFeatureFlags.ets', import.meta.url), 'utf8')
const configSource = readFileSync(
  new URL('../harmonyos/ets-source/common/config/XiaoyiAssistantConfig.ets', import.meta.url), 'utf8')

test('Xiaoyi entry is switch-gated and only targets phone/tablet', () => {
  assert.match(flagSource, /export const XIAOYI_ASSISTANT_ENABLED: boolean = (true|false)/)
  assert.match(configSource, /export const XIAOYI_AGENT_ID: string = 'agent[0-9a-f]{32}'/)
  assert.equal(isXiaoyiDeviceSupported('phone'), true)
  assert.equal(isXiaoyiDeviceSupported('tablet'), true)
  assert.equal(isXiaoyiDeviceSupported('2in1'), false)
  assert.equal(xiaoyiAgentConfigured(''), false)
  assert.equal(xiaoyiAgentConfigured('   '), false)
  assert.equal(xiaoyiAgentConfigured('agent-123'), true)
})

test('agent support errors map to specific, localized failure messages', () => {
  const cases = [
    [1022400010, 'parameter'],
    [1022400011, 'privacy-not-accepted'],
    [1022400012, 'not-signed-in'],
    [1022400013, 'network'],
    [1022400014, 'internal'],
    [999, 'unavailable']
  ]
  for (const [code, reason] of cases) {
    assert.equal(xiaoyiReasonFromError(code), reason)
    const key = xiaoyiFailureMessageKey(reason)
    assert.match(i18nSource, new RegExp(`'${key}'\\s*:\\s*\\{[^}]*'en'\\s*:`))
    assert.match(i18nSource, new RegExp(`'${key}'\\s*:\\s*\\{[^}]*'zh_CN'\\s*:`))
  }
})

test('first Xiaoyi integration sends no preset question or observing context', () => {
  const executable = entrySource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '')
  assert.match(executable, /FunctionComponent\(/)
  assert.doesNotMatch(executable, /queryText/)
  assert.doesNotMatch(executable, /location|latitude|longitude|observing/i)
})
