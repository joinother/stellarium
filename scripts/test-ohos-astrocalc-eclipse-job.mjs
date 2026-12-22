import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const read = rel => readFileSync(root + rel, 'utf8');

const cpp = read('src/StelMainView.cpp');
const controller = read('harmonyos/ets-source/capability/AstroCalcController.ets');
const store = read('harmonyos/ets-source/state/AstroStore.ets');
const panel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
const eclipseFeature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
const types = read('harmonyos/ets-source/common/types/StellariumTypes.ets');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');

// Native: Earth-observer eclipse passes are resumable, one lunation per call.
assert.match(cpp, /struct OhosEclipseJob/);
assert.match(cpp, /static OhosEclipseJob\* s_ohosEclipseJob = nullptr;/);
assert.match(cpp, /static constexpr qint64 OHOS_ECLIPSE_SLICE_MS = 18;/);
const block = cpp.slice(cpp.indexOf('if (commandName == "getEclipses")'),
  cpp.lastIndexOf('result["error"] = "unknown command";'));
assert.match(block, /s_ohosEclipseJob->originalJD = origJD;/);
assert.match(block, /s_ohosEclipseJob->totalLunations = /);
assert.match(block, /while \(job\.nextLunation < job\.totalLunations/);
assert.match(block, /result\["pending"\] = true;/);
assert.match(block, /result\["progress"\] = job\.nextLunation;/);
assert.match(block, /result\["totalLunations"\] = job\.totalLunations;/);
assert.match(block, /core->setJD\(job\.originalJD\);/);
assert.match(block, /core->setUseTopocentricCoordinates\(job\.originalTopocentric\);/);
assert.match(block, /job\.events\.append\(ev\);/);
assert.doesNotMatch(block, /const int lunations = /);

// The full-moon phase search must not inherit a leaked/user topocentric flag:
// the old continuous pass left it false; slices otherwise restore true and drop
// grazing penumbral eclipses such as 2027-07-19.
assert.match(block, /Eclipse geometry is geocentric for every lunation/);
assert.match(block, /core->setUseTopocentricCoordinates\(false\);\s*\n\s*core->update\(0\);/);

// A no-jd poll must reuse the running job's start so the live simulation clock
// cannot change the request key and restart the pass on every slice.
assert.match(block, /s_ohosEclipseJob->months == months && s_ohosEclipseJob->kind == kind\)\s*\n\s*startJD = s_ohosEclipseJob->startJD;/);

// S4a: kind splits solar/lunar in the native pass and in the resumable job key.
assert.match(block, /QString kind = jo\.value\("kind"\)\.toString\(\)\.trimmed\(\)\.toLower\(\);/);
assert.match(block, /const bool wantSolar = \(kind == QStringLiteral\("all"\) \|\| kind == QStringLiteral\("solar"\)\);/);
assert.match(block, /const bool wantLunar = \(kind == QStringLiteral\("all"\) \|\| kind == QStringLiteral\("lunar"\)\);/);
assert.match(block, /if \(kind != QStringLiteral\("solar"\) && kind != QStringLiteral\("lunar"\) && kind != QStringLiteral\("all"\)\)[\s\S]*?kind = QStringLiteral\("all"\);/);
assert.match(block, /s_ohosEclipseJob->kind = kind;/);
assert.match(block, /if \(wantSolar\) \{[\s\S]*?const double newMoonJD/);
assert.match(block, /if \(wantLunar\) \{[\s\S]*?const double fullMoonJD/);
assert.match(block, /const QString eclipseKey = QStringLiteral\("eclipse\|%1\|%2\|%3\|%4\|%5\|%6"\)\s*\n\s*\.arg\(kind\)/);
assert.match(block, /ev\.value\("kind"\)\.toString\(\) != kind/);

// ArkTS: long-running polling with progress and cancellation; no 20s whenReady chain.
assert.match(controller, /requestLongRunning\('getEclipses'/);
assert.doesNotMatch(controller, /requestWhenReady\('getEclipses'/);
assert.match(controller, /eclipseProgress = completed/);
assert.match(controller, /eclipseTotal = total/);
assert.match(controller, /\}, 600, \(\) => requestId !== this\.eclipseLoadSequence\)/);
assert.match(controller, /selectEclipseMode\(mode: number\): void/);
assert.match(controller, /eclipseKindForMode\(mode: number\): 'solar' \| 'lunar'/);
assert.match(controller, /const options: EclipseOptions = \{ months: this\.astroStore\.eclipseMonths, kind \}/);
assert.match(controller, /private eclipseCache: Map<number, Array<EclipseItem>> = new Map\(\)/);
assert.match(controller, /this\.eclipseCache\.set\(mode, data\)/);
assert.match(store, /eclipseProgress: number = 0/);
assert.match(store, /eclipseTotal: number = 0/);
assert.match(store, /eclipseMode: number = 0/);
const filteredBlock = store.slice(store.indexOf('  filteredEclipses(): Array<EclipseItem> {'), store.indexOf('  ', store.indexOf('  filteredEclipses(): Array<EclipseItem> {') + 40));
assert.doesNotMatch(store.slice(store.indexOf('  filteredEclipses(): Array<EclipseItem> {'), store.indexOf('\n  }', store.indexOf('  filteredEclipses(): Array<EclipseItem> {'))), /eclipseKindFilter/);
assert.match(eclipseFeature, /this\.store\.eclipseTotal > 0/);
assert.match(eclipseFeature, /this\.store\.isEarthObserver\(\)\s*\?\s*\['日食', '月食', '行星凌日'\]\s*:\s*\['遮日\/凌日', '卫食', '内行星凌日'\]/);
assert.match(eclipseFeature, /this\.host\.selectEclipseMode\(index\)/);
assert.match(eclipseFeature, /if \(this\.store\.eclipseMode <= 1\) \{/);
assert.doesNotMatch(eclipseFeature, /事件类别.*eclipseKindFilter/s);
assert.doesNotMatch(eclipseFeature, /this\.store\.eclipseKindFilter = index/);
assert.match(panel, /AstroEclipseTransit\(\{/);
assert.match(panel, /import \{ AstroEclipseTransit \} from '\.\/features\/AstroEclipseTransit'/);
assert.match(host, /selectEclipseMode: \(mode: number\) => \{ this\.astroCalcCtl\(\)\.selectEclipseMode\(mode\) \}/);
assert.match(host, /eclipseMode: eclipseTool \? this\.astroStore\.eclipseMode : -1/);
assert.match(types, /totalLunations\?: number/);

// Long result lists must participate in the host's outer panel scroll; an inner
// Scroll clips them below the compact panel and makes them unreachable.
assert.doesNotMatch(panel, /Scroll\(this\.scroller\)/);
// The ForEach must read the @ObjectLink store directly so data arriving after
// the first render marks the list dirty; a host-closure call bypasses ArkUI's
// dependency tracking and leaves the result list empty.
assert.match(eclipseFeature, /ForEach\(this\.store\.filteredEclipses\(\)/);
assert.doesNotMatch(eclipseFeature, /this\.host\.filteredEclipses\(\)/);
assert.match(host, /const scroller = this\.isExpandedLayout \? this\.widePanelScroller : this\.compactPanelScroller/);
assert.match(host, /eclipseLoading: this\.astroStore\.eclipseLoading/);
assert.match(host, /eclipseProgress: this\.astroStore\.eclipseProgress/);
assert.match(host, /eclipseTotal: this\.astroStore\.eclipseTotal/);
// Cold-start astro publish runs before the panel's Scroller has a measured offset;
// an unguarded currentOffset().yOffset threw inside loadEclipses right after
// eclipseLoading=true, aborting the request and leaving the spinner stuck forever.
assert.match(host, /scrollY: this\.activePanel === 'astro' && this\.panelVisible\s*\n\s*\? \(\(this\.isExpandedLayout \? this\.widePanelScroller : this\.compactPanelScroller\)\.currentOffset\(\)\?\.yOffset \?\? 0\) : 0/);
assert.doesNotMatch(host, /currentOffset\(\)\.yOffset/);

console.log('AstroCalc eclipse job contract checks OK.');
