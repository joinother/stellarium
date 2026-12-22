import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const root = new URL('../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');

const coordinatorCode = stripTypeScriptTypes(
  read('harmonyos/ets-source/capability/AstroWorkerCoordinator.ets')
    .replaceAll('export interface ', 'interface ')
    .replaceAll('export class ', 'class ')
);
const { AstroWorkerCoordinator } = new Function(coordinatorCode + '; return { AstroWorkerCoordinator };')();

test('AstroWorkerCoordinator: foreground preempts backgrounds, blocks concurrent foregrounds and resumes once', () => {
  const coordinator = new AstroWorkerCoordinator();
  const events = [];
  coordinator.registerBackground('auto-a',
    () => events.push('interrupt-a'),
    () => events.push('resume-a'));
  coordinator.registerBackground('auto-b',
    () => events.push('interrupt-b'),
    () => events.push('resume-b'));

  assert.equal(coordinator.isForegroundBusy(), false);
  assert.equal(coordinator.activeBackgroundOwner(), '');
  assert.equal(coordinator.tryBeginBackground('auto-a'), true);
  assert.equal(coordinator.activeBackgroundOwner(), 'auto-a');
  assert.equal(coordinator.isBackgroundActive(), true);
  // Another background cannot start while auto-a owns the worker slot.
  assert.equal(coordinator.tryBeginBackground('auto-b'), false);
  // Same owner may re-enter.
  assert.equal(coordinator.tryBeginBackground('auto-a'), true);
  coordinator.endBackground('auto-b');
  assert.equal(coordinator.activeBackgroundOwner(), 'auto-a');
  coordinator.endBackground('auto-a');
  assert.equal(coordinator.isBackgroundActive(), false);

  // Manual foreground starts: backgrounds are interrupted and the slot belongs to foreground.
  coordinator.beginForeground('manual-load');
  assert.equal(coordinator.isForegroundBusy(), true);
  assert.deepEqual(coordinator.foregroundOwnersSnapshot(), ['manual-load']);
  assert.deepEqual(events, ['interrupt-a', 'interrupt-b']);
  assert.equal(coordinator.tryBeginBackground('auto-a'), false);
  assert.equal(coordinator.tryBeginBackground('auto-b'), false);

  // A nested foreground keeps backgrounds suspended until the last lease ends.
  coordinator.beginForeground('manual-local');
  assert.deepEqual(coordinator.foregroundOwnersSnapshot(), ['manual-load', 'manual-local']);
  assert.equal(events.length, 2);
  coordinator.endForeground('manual-load');
  assert.equal(coordinator.isForegroundBusy(), true);
  assert.equal(events.length, 2);
  assert.equal(coordinator.tryBeginBackground('auto-a'), false);
  coordinator.endForeground('manual-local');
  assert.equal(coordinator.isForegroundBusy(), false);
  assert.deepEqual(events, ['interrupt-a', 'interrupt-b', 'resume-a', 'resume-b']);
  assert.equal(coordinator.tryBeginBackground('auto-b'), true);
  assert.equal(coordinator.activeBackgroundOwner(), 'auto-b');
});

test('AstroWorkerCoordinator: repeated owner begin/end is balanced and unknown end is a no-op', () => {
  const coordinator = new AstroWorkerCoordinator();
  let interrupts = 0;
  let resumes = 0;
  coordinator.registerBackground('auto', () => { interrupts += 1 }, () => { resumes += 1 });
  coordinator.beginForeground('load');
  coordinator.beginForeground('load');
  assert.deepEqual(coordinator.foregroundOwnersSnapshot(), ['load']);
  assert.equal(interrupts, 1);
  coordinator.endForeground('other');
  assert.equal(coordinator.isForegroundBusy(), true);
  coordinator.endForeground('load');
  assert.equal(coordinator.isForegroundBusy(), false);
  assert.equal(resumes, 1);
  // Extra end after resume does nothing.
  coordinator.endForeground('load');
  assert.equal(resumes, 1);
});

test('AstroWorkerCoordinator: reset clears leases without firing resume', () => {
  const coordinator = new AstroWorkerCoordinator();
  let resumes = 0;
  coordinator.registerBackground('auto', () => {}, () => { resumes += 1 });
  coordinator.beginForeground('fg');
  coordinator.tryBeginBackground('auto');
  assert.equal(coordinator.isForegroundBusy(), true);
  coordinator.reset();
  assert.equal(coordinator.isForegroundBusy(), false);
  assert.equal(coordinator.isBackgroundActive(), false);
  assert.deepEqual(coordinator.foregroundOwnersSnapshot(), []);
  assert.equal(resumes, 0);
});

test('worker coordinator is a pure capability module and controllers own the arbitration wiring', () => {
  const source = read('harmonyos/ets-source/capability/AstroWorkerCoordinator.ets');
  const codeOnly = source.split('\n').filter((line) => !line.trim().startsWith('//')).join('\n');
  assert.doesNotMatch(codeOnly, /@kit\.|@ohos|getUIContext|ArkUI|CommandPort|Store/);
  assert.match(source, /registerBackground/);
  assert.match(source, /beginForeground/);
  assert.match(source, /endForeground/);
  assert.match(source, /tryBeginBackground/);
  assert.match(source, /endBackground/);

  const sat = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const pred = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
  const cal = read('harmonyos/ets-source/capability/OccultationCalendarController.ets');
  const astro = read('harmonyos/ets-source/capability/AstroCalcController.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  for (const [name, code] of [['satellite', sat], ['predict', pred], ['calendar', cal], ['astro', astro]]) {
    const codeOnly = code.split('\n').filter((line) => !line.trim().startsWith('//')).join('\n');
    assert.doesNotMatch(codeOnly, /getUIContext\(/, `${name} controller must not touch UI context`);
    assert.match(code, /AstroWorkerCoordinator/, `${name} controller must consume coordinator hook`);
  }
  assert.match(sat, /private interruptAutoSync\(\): void \{\s*this\.endBackground\(WORKER_BG_AUTO_SYNC\)/);
  assert.match(cal, /private interruptAutoSync\(\): void \{\s*this\.endBackground\(WORKER_BG_LUNAR_AUTO\)/);
  assert.match(astro, /resetEclipseMapState\(\): void \{\s*if \(this\.astroStore\.eclipseMapLoading\) this\.endForeground\(WORKER_FG_ECLIPSE_MAP\)/);
  assert.match(astro, /cancelEclipsePolling\(\): void \{[\s\S]{0,120}endForeground\(WORKER_FG_ECLIPSES\)/);
  assert.match(pred, /cancelPredict\(\): void \{\s*\+\+this\.predictSequence\s*this\.endForeground\(WORKER_FG_PREDICT\)/);
  assert.equal((host.match(/workerCoordinator: this\.astroWorkerCoordinator/g) || []).length, 4);
});
