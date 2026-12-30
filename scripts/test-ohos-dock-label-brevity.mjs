import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'

// Dock labels must stay one short word in every supported language so the
// five-tab dock does not wrap or overflow on phones. "More" also has its own
// compact key; the longer c_more_functions text stays available for the
// panel title.
const root = path.resolve(new URL('..', import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'))
const read = file => fs.readFileSync(path.join(root, file), 'utf8')
const i18n = read('harmonyos/ets-source/capability/I18n.ets')
const page = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets')

const languages = [
  'ar', 'bn', 'cs', 'da', 'de', 'el', 'en', 'es', 'fa', 'fi', 'fr', 'gu', 'he', 'hi', 'hr', 'hu',
  'id', 'it', 'ja', 'ko', 'ml', 'mr', 'ms', 'nb', 'ne', 'nl', 'pl', 'pt', 'pt_BR', 'ro', 'ru', 'si',
  'sk', 'sl', 'sv', 'ta', 'te', 'th', 'uk', 'vi', 'zh_CN', 'zh_HK', 'zh_TW'
]

for (const key of ['dock_search', 'dock_time', 'dock_layers', 'dock_quick', 'dock_more']) {
  const match = i18n.match(new RegExp(`'${key}': \\{([^}]*)\\}`))
  assert.ok(match, `missing ${key}`)
  const entries = new Map([...match[1].matchAll(/'([A-Za-z_]+)': '([^']*)'/g)].map(([, lang, value]) => [lang, value]))
  for (const lang of languages) {
    const value = entries.get(lang)
    assert.ok(value && value.trim().length > 0, `${key} missing ${lang}`)
    assert.equal(/\s/.test(value), false, `${key} ${lang} must be one word: ${value}`)
    assert.ok([...value].length <= 12, `${key} ${lang} too long for dock: ${value}`)
  }
}

assert.match(i18n, /'dock_quick': \{ 'en': 'Quick', /)
assert.match(i18n, /'dock_more': \{ 'en': 'More', /)
assert.match(page, /\{ label: I18n\.t\('dock_more'\), icon: 'more', panel: 'more', openHeight: PanelEntryHeight\.Raised \}/)
assert.equal(/label: I18n\.t\('c_more_functions'\), icon: 'more'/.test(page), false)

console.log('HarmonyOS dock label brevity contract passed (5 keys x 43 languages).')
