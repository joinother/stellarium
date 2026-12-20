import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const cpp = readFileSync(new URL('../src/StelMainView.cpp', import.meta.url), 'utf8');
const controller = readFileSync(new URL('../harmonyos/ets-source/capability/AstroCalcController.ets', import.meta.url), 'utf8');
const store = readFileSync(new URL('../harmonyos/ets-source/state/AstroStore.ets', import.meta.url), 'utf8');
const graph = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroGraph.ets', import.meta.url), 'utf8');
const ephemeris = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroEphemeris.ets', import.meta.url), 'utf8');
const planetCalc = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroPlanetCalc.ets', import.meta.url), 'utf8');
const moonPhases = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroMoonPhases.ets', import.meta.url), 'utf8');
const phenomena = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroPhenomena.ets', import.meta.url), 'utf8');

const JOB_COMMANDS = [
  ['getEphemeris', 'ohosEphemerisJob', 'totalSamples'],
  ['getAltAzCurve', 'ohosAltAzCurveJob', 'totalSamples'],
  ['getLunarElongationCurve', 'ohosLunarElongationJob', 'totalSamples'],
  ['getPlanetTimeSeries', 'ohosPlanetTimeSeriesJob', 'totalSamples'],
  ['getAnnualElevation', 'ohosAnnualElevationJob', 'totalSamples'],
  ['getPlanetPairDistanceCurve', 'ohosPlanetPairDistanceJob', 'totalSamples'],
  ['getPhenomena', 'ohosPhenomenaJob', 'totalSamples'],
  ['getMoonPhases', 'ohosMoonPhasesJob', 'totalDays']
];

test('native heavy astro commands have resumable slice jobs with pending progress', () => {
  assert.match(cpp, /static constexpr qint64 OHOS_ASTRO_SAMPLE_SLICE_MS = 18;/);
  for (const [command, job, totalField] of JOB_COMMANDS) {
    const begin = cpp.indexOf(`if (commandName == "${command}")`);
    assert.ok(begin >= 0, command);
    const nextCommand = cpp.indexOf('\n\t\tif (commandName == "', begin + 10);
    assert.ok(nextCommand > begin, command + ' block end');
    const block = cpp.slice(begin, nextCommand);
    assert.match(block, new RegExp('s_' + job), command + ' job state');
    assert.match(block, /delete s_ohos/, command + ' job cleanup');
    assert.match(block, /result\["pending"\] = true;/, command + ' pending');
    assert.match(block, /result\["progress"\] =/, command + ' progress');
    assert.match(block, new RegExp(`result\\["${totalField}"\\] =`), command + ' total');
    assert.match(block, /core->setJD\(job\.originalJD\);/, command + ' restores original JD');
    assert.match(block, /cancel/, command + ' cancellation');
  }
});

test('QAbility CLI polling allows long sliced jobs to finish instead of timing out at ~10 s', () => {
  const ability = readFileSync(new URL('../harmonyos/ets-source/qability/QAbility.ets', import.meta.url), 'utf8');
  assert.match(ability, /const maxAttempts = this\.cliPendingMaxAttempts\(request\.commandName\);/);
  const helper = ability.slice(ability.indexOf('  private cliPendingMaxAttempts(commandName: string): number {'),
    ability.indexOf('  private isCliFireAndForget(commandName: string): boolean {'));
  assert.match(helper, /commandName === 'captureObservingHero'\) return 400/);
  for (const command of ['getEclipses', 'getPlanetaryTransits', 'getEphemeris', 'getAltAzCurve', 'getLunarElongationCurve',
    'getPlanetTimeSeries', 'getAnnualElevation', 'getPlanetPairDistanceCurve', 'getPhenomena',
    'getMoonPhases', 'getAstronomyCalendarEvents', 'predictLocalOccultations']) {
    assert.ok(helper.includes(`commandName === '${command}'`), command);
  }
  assert.match(helper, /return 1200;/);
  assert.match(helper, /return 120;/);
});

test('controller drives every heavy astro command through requestLongRunning with cancel guards', () => {
  for (const [command] of JOB_COMMANDS) {
    assert.match(controller, new RegExp(`requestLongRunning\\('${command}'`), command);
  }
  assert.match(controller, /requestLongRunning\('getAltAzCurve'[\s\S]*?1200, \(\) => requestId !== this\.graphLoadSequence\)/);
  assert.match(controller, /requestLongRunning\('getPlanetTimeSeries'[\s\S]*?1200, \(\) => requestId !== this\.graphLoadSequence\)/);
  assert.match(controller, /requestLongRunning\('getEphemeris'[\s\S]*?1200, \(\) => requestId !== this\.ephemerisLoadSequence\)/);
  assert.match(controller, /requestLongRunning\('getPhenomena'[\s\S]*?1200, \(\) => requestId !== this\.phenomenaRequestSequence\)/);
  assert.match(controller, /requestLongRunning\('getPlanetPairDistanceCurve'[\s\S]*?1200, \(\) => requestId !== this\.planetPairDistanceRequestSequence\)/);
  assert.match(controller, /const done = Number\(progress\.progress \?\? 0\)/);
  assert.match(controller, /totalSamples/);
  assert.match(controller, /totalDays/);
});

test('leaving a tool cancels every resumable loader generation and clears progress text', () => {
  const cancel = controller.slice(controller.indexOf('  cancelAstroToolLoads():'), controller.indexOf('  private resolveEclipseStartJD'));
  for (const sequence of ['rtsCalendarLoadSequence', 'graphLoadSequence', 'moonPhaseRequestSequence',
    'planetPairDistanceRequestSequence', 'ephemerisLoadSequence', 'phenomenaRequestSequence', 'almanacRequestSequence']) {
    assert.match(cancel, new RegExp('\\+\\+this\\.' + sequence), sequence);
  }
  for (const field of ['graphProgress', 'moonPhaseProgress', 'planetPairProgress', 'ephemerisProgress',
    'phenomenaProgress', 'almanacProgress']) {
    assert.match(cancel, new RegExp(`this\\.astroStore\\.${field} = ''`), field);
  }
  assert.match(controller, /private cancelNativeJob\(command: string\): void/);
  for (const command of ['getMoonPhases', 'getPlanetPairDistanceCurve', 'getEphemeris', 'getPhenomena']) {
    assert.match(cancel, new RegExp(`cancelNativeJob\\('${command}'\\)`), command);
  }
  assert.match(cancel, /const activeCommand = this\.activeGraphCommand/);
  assert.match(cancel, /this\.cancelNativeJob\(activeCommand\)/);
});

test('progress fields are exposed by the store and rendered while loading', () => {
  for (const field of ['graphProgress', 'moonPhaseProgress', 'planetPairProgress', 'ephemerisProgress', 'phenomenaProgress', 'almanacProgress']) {
    assert.match(store, new RegExp(`${field}: string = ''`), field);
  }
  assert.match(graph, /this\.store\.graphProgress\.length > 0 \? this\.store\.graphProgress :/);
  assert.match(ephemeris, /this\.store\.ephemerisProgress\.length > 0 \? this\.store\.ephemerisProgress :/);
  assert.match(planetCalc, /this\.store\.planetPairProgress\.length > 0 \? this\.store\.planetPairProgress :/);
  assert.match(moonPhases, /this\.store\.moonPhaseProgress\.length > 0 \? this\.store\.moonPhaseProgress :/);
  assert.match(phenomena, /this\.store\.phenomenaProgress\.length > 0 \? this\.store\.phenomenaProgress :/);
});

console.log('AstroCalc sample job checks OK.');
