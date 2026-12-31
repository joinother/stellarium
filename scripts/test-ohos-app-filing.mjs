import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const constants = read('harmonyos/ets-source/common/QtAppConstants.ets');
// The filing widget is now a shared component (it can no longer be a host
// @Builder), used by the help "about" section and the device/privacy settings.
const filing = read('harmonyos/ets-source/common/ui/AppFilingInfo.ets');
const about = read('harmonyos/ets-source/panels/settings/AboutSection.ets');
const models = read('harmonyos/ets-source/common/types/MainWindowModels.ets');
const ability = read('harmonyos/ets-source/qability/QAbility.ets');
assert.match(constants, /APP_ICP_FILING_NUMBER = '新ICP备2026008516号-2A'/);
assert.match(constants, /APP_ICP_FILING_URL = 'https:\/\/beian\.miit\.gov\.cn\/'/);
assert.match(filing, /Hyperlink\(APP_ICP_FILING_URL, APP_ICP_FILING_NUMBER\)/);
assert.equal((about.match(/AppFilingInfo\(/g) ?? []).length, 1);
assert.match(ability, /request\.commandName === 'getAppFilingInfo'/);
assert.match(ability, /number: APP_ICP_FILING_NUMBER, verificationUrl: APP_ICP_FILING_URL/);
assert.match(read('src/StelOhosCommandCatalog.hpp'), /getAppFilingInfo/);
assert.doesNotMatch(constants, /新ICP备2026008516号-1/);
// 关于页上游版本取自引擎 STELLARIUM_PUBLIC_VERSION（26.4 合并后不再硬编码 26.3）。
assert.match(constants, /UPSTREAM_STELLARIUM_VERSION = '26\.4'/);
assert.match(read('src/StelMainView.cpp'), /#include "core\/StelVersion\.hpp"/);
assert.match(read('src/StelMainView.cpp'), /result\["upstreamVersion"\] = QString::fromLatin1\(STELLARIUM_PUBLIC_VERSION\)/);
assert.match(models, /export interface AboutResponse[\s\S]*?upstreamVersion\?: string/);
assert.match(read('harmonyos/ets-source/state/ToolsStore.ets'), /aboutUpstreamVersion = resp\.upstreamVersion \?\? ''/);
assert.match(about, /this\.upstreamVersionText\(\)/);
assert.doesNotMatch(about, /label: I18n\.t\('about_upstream_version'\), value: UPSTREAM_STELLARIUM_VERSION/);
assert.match(models, /OFFLINE_APPGALLERY_BUILD: boolean = (true|false)/);
for (const path of ['common/QtAppConstants.ets', 'common/ui/AppFilingInfo.ets', 'panels/settings/AboutSection.ets', 'qability/QAbility.ets']) {
  assert.equal(read('harmonyos/ets-source/' + path), read('build/libstellarium-harmonyos/entry/src/main/ets/' + path), path);
}
console.log('APP filing: verified number, shared UI/CLI constants, selected network mode and generated-source sync passed');
