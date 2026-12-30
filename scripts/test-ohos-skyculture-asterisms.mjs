import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const batch = JSON.parse(read('docs/harmonyos/json/culture-review-batches/modern-asterisms.json'));
const section = batch.sections.find(item => item.id === 'modern_asterisms_20261230');
assert.ok(section, 'modern asterisms review section exists');
const priority = ['zh_CN', 'zh_TW', 'en', 'es', 'fr', 'de', 'ru', 'ja', 'ko', 'pt_BR'];
assert.deepEqual(section.requiredLanguages, priority);
for (const lang of priority) {
  assert.ok(Array.isArray(section.translations[lang]) && section.translations[lang].length > 0, lang);
}
assert.equal(section.translations.en.join('\n\n'), section.sourceAfter);
const cites = new Set(section.sourceAfter.match(/\[#[\d,]+\]/g) ?? []);
assert.ok(cites.size >= 10);
for (const lang of priority) {
  const text = section.translations[lang].join('\n\n');
  for (const cite of cites) {
    assert.ok(text.includes(cite), `${lang} missing ${cite}`);
  }
}
// Chinese headings follow the official skycultures zh_CN asterism names.
const zhCN = section.translations.zh_CN.join('\n\n');
for (const heading of ['##### 大钻石', '##### 夏季大三角', '##### 冬季六边形（冬季大椭圆）', '##### 大斗杓 (犁)']) {
  assert.ok(zhCN.includes(heading), heading);
}
assert.ok(zhCN.includes('北银极位于其内部'));
assert.ok(zhCN.includes('用来标绘和观测恒星的天文仪器'));
// zh_HK/ar remain explicit English fallbacks rather than unreviewed text.
assert.match(read('po/stellarium-skycultures-descriptions/en.po'), /##### Great Diamond/);
assert.match(read('po/stellarium-skycultures-descriptions/zh_CN.po'), /##### 大钻石/);

// Asterism narration localization: whole-section translations (upstream 26.4 POT
// only has the combined entry) are split per heading for setNarration.
const mgr = read('src/core/StelSkyCultureMgr.cpp');
assert.match(mgr, /if \(sectionName == "Asterisms"\)/);
assert.match(mgr, /translatedMap = getConstellationOrAsterismDescriptions\(wholeTr\)/);
assert.match(mgr, /bodyTr = translatedMap\[i\]\.second\.trimmed\(\)/);
assert.match(mgr, /setNarration\(bodyTr\)/);
assert.doesNotMatch(mgr, /if \(textTr\.isEmpty\(\) && sectionName == "Asterisms"\)/);

// Potawatomi introduction import covers the priority languages audited by the policy.
const pota = JSON.parse(read('docs/harmonyos/json/culture-review-batches/potawatomi-intro.json'));
const potaSection = pota.sections[0];
assert.equal(potaSection.id, 'potawatomi_intro_priority10');
assert.deepEqual(potaSection.requiredLanguages, priority);
for (const lang of priority) {
  assert.ok(potaSection.translations[lang][0].length > 0, lang);
}
assert.equal(potaSection.translations.en.join('\n\n'), potaSection.sourceAfter);

// Review rules may preserve legacy translations by hash pending native review.
assert.match(read('scripts/review-skyculture-passages.py'), /preservedTranslationHashes/);

console.log('Skyculture asterisms: verified review batch, localized headings, narration fallback and Potawatomi intro');
