import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const read = rel => readFileSync(root + rel, 'utf8');

const cpp = read('src/StelMainView.cpp');
const astroPanel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
const eclipseFeature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');
const phenomenaFeature = read('harmonyos/ets-source/panels/astro/features/AstroPhenomena.ets');
const almanacFeature = read('harmonyos/ets-source/panels/astro/features/AstroAlmanac.ets');
const astroStore = read('harmonyos/ets-source/state/AstroStore.ets');
const astroCtl = read('harmonyos/ets-source/capability/AstroCalcController.ets');

// 1. C++ multi-world getAlmanac: emits observerPlanet/companion/Ls seasons and omits Earth 24 solar terms off-Earth
const almanacBlock = cpp.slice(cpp.indexOf('if (commandName == "getAlmanac")'), cpp.indexOf('if (commandName == "getObjectPositions")'));
assert.match(almanacBlock, /alm\["observerPlanet"\] = obsEn;/);
assert.match(almanacBlock, /alm\["isEarth"\] = isEarth;/);
assert.match(almanacBlock, /alm\["solarDayHours"\] = solarDayHours;/);
assert.match(almanacBlock, /alm\["companionNameZh"\]/);
assert.match(almanacBlock, /alm\["solarTerms"\] = QJsonArray\(\);/);
assert.match(almanacBlock, /obsZh \+ QStringLiteral\("春分 \(Ls 0°\)"\)/);

// 2. C++ multi-world getPhenomena: includes Earth and excludes observerPlanet
const phenomBlock = cpp.slice(cpp.indexOf('if (commandName == "getPhenomena")'), cpp.indexOf('if (commandName == "getMoonPhases")'));
assert.match(phenomBlock, /"Mercury", "Venus", "Earth", "Mars"/);
assert.match(phenomBlock, /name\.compare\(obsEn, Qt::CaseInsensitive\) != 0/);
assert.match(phenomBlock, /result\["observerPlanet"\] = obsEn;/);

// 3. C++ multi-world getPlanetaryTransits: supports inner-planet transits off-Earth without rejecting non-Earth
const transitBlock = cpp.slice(cpp.indexOf('if (commandName == "getPlanetaryTransits")'), cpp.indexOf('if (commandName == "getEclipses")'));
assert.doesNotMatch(transitBlock, /planetary transits are only available for an observer on Earth/);
assert.match(transitBlock, /if \(observerPlanet != earth\)/);
assert.match(transitBlock, /cMeta\.semiMajorAxisAU >= obsMeta\.semiMajorAxisAU - 0\.05/);
assert.match(transitBlock, /ohosCalendarTopocentricAlt\(core, observerPlanet, loc, sun, midJD\)/);
assert.match(transitBlock, /OhosPlanetaryTransitJob|processPlanetaryConjunction/);
assert.match(transitBlock, /result\["pending"\] = true/);
assert.match(transitBlock, /offJob\.candidateIndex < innerCandidates\.size\(\)/);
assert.match(transitBlock, /offSliceTimer\.elapsed\(\) >= OHOS_PLANETARY_TRANSIT_SLICE_MS/);
assert.match(transitBlock, /result\["progress"\] = offJob\.doneConjunctions/);
assert.match(astroCtl, /requestLongRunning\('getPlanetaryTransits'/);
assert.match(astroCtl, /planetaryTransitProgress/);

// 4. C++ multi-world getEclipses: supports parent-planet solar eclipses from moons & satellite solar/shadow eclipses from planets
const eclipseBlock = cpp.slice(cpp.indexOf('if (commandName == "getEclipses")'), cpp.lastIndexOf('result["error"] = "unknown command";'));
assert.match(eclipseBlock, /if \(!earth \|\| observerPlanet != earth\)/);
assert.match(eclipseBlock, /if \(isMoonObserver\)/);
assert.match(eclipseBlock, /"Phobos", "火卫一"/);
assert.match(eclipseBlock, /"Io", "木卫一"/);
assert.match(eclipseBlock, /"Titan", "土卫六"/);
assert.match(eclipseBlock, /ev\["occulter"\] = satZh;/);
assert.match(eclipseBlock, /rUmbra = std::max\(0\.0, rObs - L \* \(rSunPhys - rObs\) \/ D\)/);

// 5. ArkTS top-bar quick planet switcher + multi-world UI + cache invalidation
assert.match(astroPanel, /\.id\('astro-planet-switcher'\)/);
assert.match(astroPanel, /\.id\('astro-planet-' \+ pEn\)/);
assert.match(astroPanel, /switchObserverPlanet\(pEn\)/);
assert.match(phenomenaFeature, /this\.phenomenaBodyChoices\(\)/);
assert.match(eclipseFeature, /this\.eclipseRowTitle\(e\)/);
assert.match(almanacFeature, /\.id\('astro-open-calendars-btn'\)/);
for (const feature of ['AstroPlanetPositions', 'AstroEphemeris', 'AstroRts', 'AstroPhenomena', 'AstroGraph',
  'AstroTonight', 'AstroPlanetCalc', 'AstroEclipseTransit', 'AstroAlmanac', 'AstroMoonPhases']) {
  assert.match(astroPanel, new RegExp(feature + '\\(\\{'), feature + ' must be dispatched from AstroPanel');
}
assert.match(astroStore, /invalidateForPlanetChange\(/);
assert.match(astroCtl, /switchObserverPlanet\(planetEn: string\): void/);
assert.match(astroCtl, /const planetKey = this\.astroStore\.observerPlanet \|\| 'Earth'/);

// 6. Regression guard: floatingPanel() must NOT clamp inner panelContent() Column to .height('100%') inside Scroll(widePanelScroller)
const mainNode = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const floatingBlock = mainNode.slice(mainNode.indexOf('floatingPanel() {'), mainNode.indexOf('compactPanel() {'));
assert.doesNotMatch(floatingBlock, /this\.panelContent\(\)\s*\}\s*\.width\('100%'\)\s*\.height\('100%'\)/,
  'floatingPanel() must not clamp inner panelContent() Column to height("100%"), which disables vertical scrolling on tablet!');

console.log('AstroCalc multi-world engine & UI checks OK.');

// 7. 天文计算起始时间必须使用系统时间（currentSystemJD），不得读取星图仿真时间 getState。
const astroDerive = read('harmonyos/ets-source/common/derive/astro.ets');
assert.match(astroDerive, /export function currentSystemJD\(nowMs: number = Date\.now\(\)\): number/);
assert.match(astroCtl, /onReady\(currentSystemJD\(\) \+ this\.astroStore\.rtsCalendarStartOffsetDays\)/);
assert.match(astroCtl, /onReady\(currentSystemJD\(\) \+ this\.astroStore\.ephemerisStartOffsetDays\)/);
assert.match(astroCtl, /onReady\(currentSystemJD\(\) \+ this\.astroStore\.graphStartOffsetDays\)/);
assert.match(astroCtl, /onReady\(currentSystemJD\(\) \+ this\.astroStore\.eclipseStartOffsetDays\)/);
assert.doesNotMatch(astroCtl, /requestInteractive\('getState'/);
assert.match(astroCtl, /days: this\.astroStore\.phenomenaDays,\s*\r?\n\s*jd: currentSystemJD\(\),/);
assert.match(astroCtl, /jd: currentSystemJD\(\),\s*\r?\n\s*days: this\.astroStore\.planetPairDays/);
assert.match(astroCtl, /requestLongRunning\('getAnnualElevation', JSON\.stringify\(\{\s*\r?\n\s*hour: this\.astroStore\.annualElevationHour,\s*\r?\n\s*jd: currentSystemJD\(\)/);
assert.match(astroCtl, /requestLongRunning\('getMoonPhases', JSON\.stringify\(\{ days: days, jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestLongRunning\('getPlanetaryTransits', JSON\.stringify\(\{\s*\r?\n\s*years: years,\s*\r?\n\s*jd: currentSystemJD\(\)/);
assert.match(astroCtl, /port\.requestLongRunning\('getPlanetaryTransits'[\s\S]*?1800, isCancelled\)/);
assert.match(astroCtl, /if \(this\.planetaryTransitJobYears === years\) return/);
assert.match(cpp.slice(cpp.indexOf('if (commandName == "getAnnualElevation")'), cpp.indexOf('if (commandName == "getObservabilityCalendar")')),
  /const double requestedJD = options\.value\("jd"\)\.toDouble\(originalJD\);/);
assert.match(cpp, /StelUtils::getDateFromJulianDay\(referenceJD \+ referenceOffset, &year, &month, &day\);/);
// 其余即时天文计算命令也接受系统时间 jd；未传时保留旧行为，计算结束恢复星图时间/视角。
assert.match(cpp, /struct OhosCalculationJDScope/);
assert.match(cpp, /OhosCalculationJDScope queryJD\(core, options\.value\("jd"\)\.toDouble\(0\.0\)\);/);
assert.match(cpp, /core->setJD\(originalJD\);\s*\r?\n\s*core->update\(0\);\s*\r?\n\s*StelMovementMgr\* movementMgr = core->getMovementMgr\(\);/);
assert.match(cpp.slice(cpp.indexOf('if (commandName == "getRTS")'), cpp.indexOf('if (commandName == "getRTSCalendar")')),
  /const double requestedJD = doc\.isObject\(\) \? doc\.object\(\)\.value\("jd"\)\.toDouble\(0\.0\) : 0\.0;/);
assert.match(cpp.slice(cpp.indexOf('if (commandName == "getTonightEvents")'), cpp.indexOf('if (commandName == "getWutTargets")')),
  /OhosCalculationJDScope queryJD\(core, jsonArgs \? options\.value\("jd"\)\.toDouble\(0\.0\) : 0\.0\);/);
assert.match(cpp.slice(cpp.indexOf('if (commandName == "getWutTargets")'), cpp.indexOf('if (false)')),
  /const double requestedJD = options\.value\("jd"\)\.toDouble\(0\.0\);/);
assert.match(astroCtl, /requestInteractive\('getObjectPositions', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestInteractive\('getRTS', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestInteractive\('getPlanetCalc', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestInteractive\('getTonightEvents', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestInteractive\('getAlmanac', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /requestInteractive\('getAstroCalcContext', JSON\.stringify\(\{ jd: currentSystemJD\(\) \}\)/);
assert.match(astroCtl, /cometMagnitudeLimit: this\.astroStore\.hecCometMagnitudeLimit,\s*\r?\n\s*jd: currentSystemJD\(\)/);
assert.match(astroCtl, /maximumRows: 80,\s*\r?\n\s*jd: currentSystemJD\(\)/);
assert.doesNotMatch(astroCtl, /requestInteractive\('(?:getObjectPositions|getRTS|getPlanetCalc|getTonightEvents|getAlmanac|getAstroCalcContext)', ''/);
const wutStore = read('harmonyos/ets-source/state/WutStore.ets');
assert.match(wutStore, /import \{ currentSystemJD \} from '\.\.\/common\/derive\/astro'/);
assert.match(wutStore, /direction: this\.wutDirection,\s*\r?\n\s*jd: currentSystemJD\(\)/);

// 8. 空间站凌掩界面设置持久化（Preferences + 控制器快照恢复）。
const satTransitCtl = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
assert.match(satTransitCtl, /persistSatelliteTransitSettings\(json: string\): void/);
assert.match(satTransitCtl, /settingsJson\(\): string/);
assert.match(satTransitCtl, /restoreSettingsJson\(json: string\): void/);
assert.match(satTransitCtl, /saveSettings\(\): void \{[\s\S]{0,120}persistSatelliteTransitSettings/);
assert.match(satTransitCtl, /this\.saveSettings\(\)\s*\r?\n\s*this\.load\(\)/);
assert.match(mainNode, /SATELLITE_TRANSIT_SETTINGS_STORE/);
assert.match(mainNode, /SATELLITE_TRANSIT_SETTINGS_STORE\]/);
assert.match(mainNode, /private async readSatelliteTransitSettings\(\): Promise<string>/);
assert.match(mainNode, /private async writeSatelliteTransitSettings\(json: string\): Promise<void>/);
assert.match(mainNode, /private loadSatelliteTransitSettings\(attempt: number = 0\): void/);
assert.match(mainNode, /this\.loadSatelliteTransitSettings\(\)/);
assert.match(mainNode, /persistSatelliteTransitSettings: \(json: string\): void => \{[\s\S]{0,120}this\.persistSatelliteTransitSettings\(json\)/);
assert.match(mainNode, /this\.satelliteTransitCtl\(\)\.saveSettings\(\)/);
assert.match(satTransitCtl, /if \(changed && \(this\.store\.loaded \|\| this\.store\.loading\)\) this\.load\(\)/);
const occEventsPanel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
assert.match(occEventsPanel,
  /this\.draftLocalVisibleOnly = this\.isSatelliteMode\(\)\s*\r?\n\s*\? this\.satelliteStore\.localVisibleOnly : this\.occultationStore\.localVisibleOnly/);
