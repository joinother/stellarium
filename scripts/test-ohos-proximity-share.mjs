import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const privacy = read('harmonyos/ets-source/qability/PrivacyConsent.ets');

function methodBody(source, signature) {
  const begin = source.indexOf(signature);
  assert.ok(begin >= 0, signature);
  const brace = source.indexOf('{', begin);
  let depth = 0;
  for (let i = brace; i < source.length; i++) {
    if (source[i] === '{') depth++;
    else if (source[i] === '}') {
      depth--;
      if (depth === 0) return source.slice(brace, i + 1);
    }
  }
  throw new Error('unterminated ' + signature);
}

test('proximity share sync uses lifecycle consent cache and only updates on active changes', () => {
  const body = methodBody(host, '  private syncObservingProximityShare(): void {');
  assert.match(host, /private observingProximityShareActive: boolean = false/);
  assert.match(host, /this\.observingProximityShare\.unregisterAll\(\)\s*\n\s*this\.observingProximityShareActive = false/);
  assert.match(body, /this\.cachedPrivacyConsent/);
  assert.ok(!body.includes('hasCurrentPrivacyConsent('), 'proximity sync must not query privacy IPC in the refresh path');
  assert.match(body, /if \(active === this\.observingProximityShareActive\) return/);
  assert.match(body, /this\.observingProximityShareActive = active/);
  assert.match(body, /this\.observingProximityShare\.syncProximityListeners\(active\)/);

  const hostClass = stripTypeScriptTypes('class Host {\n  private syncObservingProximityShare(): void ' + body + '\n}');
  const Host = new Function(hostClass + '\nreturn Host;')();
  const h = new Host();
  h.objectDetailStore = { selectedStatus: 'Selected', selectedEnglishName: 'Sun', selectedName: 'Sun' };
  h.infoWindowStore = { infoWinVisible: true };
  h.applicationInForeground = true;
  h.cachedPrivacyConsent = false;
  h.observingProximityShareActive = false;
  h.observingProximityShare = {
    calls: [],
    syncProximityListeners(active) { this.calls.push(active); }
  };
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, []);
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, []);
  h.cachedPrivacyConsent = true;
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, [true]);
  h.syncObservingProximityShare();
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, [true]);
  h.cachedPrivacyConsent = false;
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, [true, false]);
  h.cachedPrivacyConsent = true;
  h.applicationInForeground = false;
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, [true, false]);
  h.applicationInForeground = true;
  h.infoWindowStore.infoWinVisible = false;
  h.syncObservingProximityShare();
  assert.deepEqual(h.observingProximityShare.calls, [true, false]);
});

test('foreground lifecycle refreshes privacy cache before syncing proximity listeners', () => {
  const lifecycle = methodBody(host, '  private handleApplicationLifecycle = (foreground: boolean): void => {');
  assert.match(lifecycle, /if \(!foreground\) this\.syncObservingProximityShare\(\)/);
  const foregroundBlock = lifecycle.slice(lifecycle.indexOf('if (foreground) {'));
  const refreshAt = foregroundBlock.indexOf('this.refreshPrivacyConsentCache()');
  const syncAt = foregroundBlock.indexOf('this.syncObservingProximityShare()');
  assert.ok(refreshAt >= 0 && syncAt > refreshAt, 'privacy cache must be refreshed before proximity sync');
  const watch = methodBody(host, '  private onPrivacyNativeStartupAllowedChanged(): void {');
  assert.ok(watch.indexOf('this.refreshPrivacyConsentCache()') < watch.indexOf('this.syncObservingProximityShare()'));
  assert.match(privacy, /禁止在 180ms 详情刷新、定时器、build\/渲染或脉冲等热路径调用/);
});
