import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'

// Stellarium 26.4: stellar designation search unification and asterism
// narration. The OHOS bridge has its own search-suggestion and detail-card
// paths, so keep them aligned with the upstream helpers.
const root = path.resolve(new URL('..', import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'))
const read = file => fs.readFileSync(path.join(root, file), 'utf8')
const mainView = read('src/StelMainView.cpp')
const detailStore = read('harmonyos/ets-source/state/ObjectDetailStore.ets')
const page = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets')

// 1. Suggestion index variants mirror SearchDialog::onSearchTextChanged.
const searchStart = mainView.indexOf('if (commandName == "listMatchingObjects")')
const searchEnd = mainView.indexOf('if (commandName == "listObjects")', searchStart)
assert.ok(searchStart > 0 && searchEnd > searchStart, 'listMatchingObjects block must exist')
const searchBlock = mainView.slice(searchStart, searchEnd)
assert.match(mainView, /#include "Asterism\.hpp"/)
assert.match(searchBlock, /addVariant\(StelUtils::substituteGreek\(query\)\)/)
assert.match(searchBlock, /addVariant\(StelUtils::substituteGreekReverse\(query\)\)/)
assert.match(searchBlock, /StelUtils::unpadDesignationIndex\(spacedQuery\)/)
assert.match(searchBlock, /StelUtils::substituteGreek\(unpaddedQuery\)/)
assert.match(searchBlock, /StelUtils::substituteGreekReverse\(unpaddedQuery\)/)
assert.match(searchBlock, /addVariantCandidate\(pair\.first, pair\.second, variantNormalized\)/)
assert.match(searchBlock, /StelUtils::designationMatchesQuery\(label\.trimmed\(\), designationQuery\)/)
// Alternate-variant matches must remain non-fuzzy (rank < 6) and above cross-language/tool fuzzy fallback.
assert.match(searchBlock, /addCandidate\(label, object, 3\)[\s\S]*?addCandidate\(label, object, 4\)[\s\S]*?addCandidate\(label, object, 5\)/)
assert.match(searchBlock, /fuzzy\.append\(candidate\.rank >= 6\)/)

// 2. Asterism narration reuses the sky-culture description section.
const cultureStart = mainView.indexOf('QJsonObject constellationCultureDescriptionJson(')
const cultureEnd = mainView.indexOf('QJsonObject objectDetailModelJson(', cultureStart)
assert.ok(cultureStart > 0 && cultureEnd > cultureStart, 'culture description block must exist')
const cultureBlock = mainView.slice(cultureStart, cultureEnd)
assert.match(cultureBlock, /object->getType\(\) == Constellation::CONSTELLATION_TYPE/)
assert.match(cultureBlock, /object->getType\(\) == Asterism::ASTERISM_TYPE/)
assert.match(cultureBlock, /asterism->getNarration\(core, StelObject::AllInfo\)/)
assert.match(cultureBlock, /constellationCultureDescriptionBlocks/)

// 3. ArkUI shows the culture section for constellations and narrated asterisms only.
assert.match(detailStore, /selectedObjectIsAsterism\(\): boolean \{[\s\S]*?type\.indexOf\('asterism'\) >= 0 \|\| type\.indexOf\('星群'\) >= 0/)
assert.match(detailStore, /selectedObjectShowsCultureSection\(\): boolean \{[\s\S]*?if \(this\.selectedObjectIsConstellation\(\)\) return true[\s\S]*?return this\.selectedObjectIsAsterism\(\) && this\.selectedConstellationCultureDescription\.length > 0/)
const cultureVisibleMatches = page.match(/cultureVisible: this\.objectDetailStore\.selectedObjectShowsCultureSection\(\),/g) ?? []
assert.equal(cultureVisibleMatches.length, 3, 'all three detail-card layouts must use selectedObjectShowsCultureSection')
assert.equal(/cultureVisible: this\.objectDetailStore\.selectedObjectIsConstellation\(\),/.test(page), false)

// 4. The semantic tab command must expand the compact observe card first,
// otherwise tab 0-3 (and the culture section in tab 2) is not rendered.
assert.match(page, /if \(commandName === 'setObjectDetailTab'\) \{[\s\S]*?this\.infoWindowStore\.infoWinVisible = true[\s\S]*?this\.infoWindowStore\.setObserveExpanded\(true\)[\s\S]*?this\.selectObjectDetailTab\(Number\(event\['payload'\]\)\)/)

console.log('HarmonyOS 26.4 search designation variants and asterism narration contract passed.')
