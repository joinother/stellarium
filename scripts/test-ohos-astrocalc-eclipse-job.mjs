import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const read = rel => readFileSync(root + rel, 'utf8');

const cpp = read('src/StelMainView.cpp');
const controller = read('harmonyos/ets-source/capability/AstroCalcController.ets');
const store = read('harmonyos/ets-source/state/AstroStore.ets');
const panel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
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
assert.match(block, /s_ohosEclipseJob->months == months\)\s*\n\s*startJD = s_ohosEclipseJob->startJD;/);

// ArkTS: long-running polling with progress and cancellation; no 20s whenReady chain.
assert.match(controller, /requestLongRunning\('getEclipses'/);
assert.doesNotMatch(controller, /requestWhenReady\('getEclipses'/);
assert.match(controller, /eclipseProgress = completed/);
assert.match(controller, /eclipseTotal = total/);
assert.match(controller, /\}, 600, \(\) => requestId !== this\.eclipseLoadSequence\)/);
assert.match(store, /eclipseProgress: number = 0/);
assert.match(store, /eclipseTotal: number = 0/);
assert.match(panel, /this\.store\.eclipseTotal > 0/);
assert.match(types, /totalLunations\?: number/);

// Long result lists must participate in the host's outer panel scroll; an inner
// Scroll clips them below the compact panel and makes them unreachable.
assert.doesNotMatch(panel, /Scroll\(this\.scroller\)/);
// The ForEach must read the @ObjectLink store directly so data arriving after
// the first render marks the list dirty; a host-closure call bypasses ArkUI's
// dependency tracking and leaves the result list empty.
assert.match(panel, /ForEach\(this\.store\.filteredEclipses\(\)/);
assert.doesNotMatch(panel, /this\.host\.filteredEclipses\(\)/);
assert.match(host, /const scroller = this\.isExpandedLayout \? this\.widePanelScroller : this\.compactPanelScroller/);
assert.match(host, /eclipseLoading: this\.astroStore\.eclipseLoading/);
assert.match(host, /eclipseProgress: this\.astroStore\.eclipseProgress/);
assert.match(host, /eclipseTotal: this\.astroStore\.eclipseTotal/);

console.log('AstroCalc eclipse job contract checks OK.');
