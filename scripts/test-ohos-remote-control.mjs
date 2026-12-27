import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');

const requestHandler = read('../plugins/RemoteControl/src/RequestHandler.cpp');
const requestHandlerHeader = read('../plugins/RemoteControl/src/RequestHandler.hpp');
const apiController = read('../plugins/RemoteControl/src/APIController.cpp');
const remoteControl = read('../plugins/RemoteControl/src/RemoteControl.cpp');
const httpRequest = read('../plugins/RemoteControl/src/qtwebapp/httpserver/httprequest.cpp');
const remoteQrc = read('../plugins/RemoteControl/RemoteControl.qrc');
const consoleHtml = read('../plugins/RemoteControl/resources/ohos_console.html');
const mainView = read('../src/StelMainView.cpp');
const settingsPanel = read('../harmonyos/ets-source/panels/panels/SettingsPanel.ets');
const hostPage = read('../harmonyos/ets-source/pages/MainWindowNativeNode.ets');
const nightModeStoreSource = read('../harmonyos/ets-source/state/NightModeStore.ets');
const timeStoreSource = read('../harmonyos/ets-source/state/TimeStore.ets');
const helloCpp = read('../harmonyos/cpp-source/hello.cpp');
const entryDts = read('../harmonyos/cpp-source/types/libentry/index.d.ts');
const nightModeEventPort = read('../harmonyos/ets-source/bridge/NightModeEventPort.ets');
const hostNightModeEventPort = read('../harmonyos/ets-source/bridge/ohos/HostNightModeEventPort.ets');

function loadNightModeStore(appStorage) {
  const source = stripTypeScriptTypes(nightModeStoreSource
    .replace(/^import[\s\S]*?from\s+'[^']+'\r?\n/gm, '')
    .replace(/^@Observed\r?\n/gm, '')
    .replaceAll('export ', ''));
  return new Function('AppStorage', `${source}; return NightModeStore;`)(appStorage);
}

test('RequestHandler enforces constant-time multi-format auth and JSON 401 on /api/*', () => {
  assert.match(requestHandlerHeader, /QMutex authMutex;/);
  assert.match(requestHandler, /constantTimeEquals\(/);
  assert.match(requestHandler, /qstrnicmp\(authHeader\.constData\(\), "Basic ", 6\)/);
  assert.match(requestHandler, /qstrnicmp\(authHeader\.constData\(\), "Bearer ", 7\)/);
  assert.match(requestHandler, /request\.getHeader\("X-API-Key"\)/);
  assert.match(requestHandler, /request\.getHeader\("X-Stellarium-Token"\)/);
  assert.match(requestHandler, /response\.setStatus\(401,"Not Authorized"\)/);
  assert.match(requestHandler, /\\"error\\":\\"unauthorized\\"/);
  assert.match(requestHandler, /Access-Control-Allow-Headers.*Authorization.*X-API-Key/);
});

test('RemoteControl refuses non-loopback start without password and supports live restart', () => {
  assert.match(remoteControl, /if \(!isLoopback && \(!usePassword \|\| password\.trimmed\(\)\.isEmpty\(\)\)\)/);
  assert.match(remoteControl, /bool RemoteControl::restartServer\(\)/);
  assert.match(remoteControl, /lastError =/);
});

test('Embedded Web Console fallback and /api/info discovery exist and contain no external CDNs', () => {
  assert.match(remoteQrc, /resources\/ohos_console\.html/);
  assert.match(requestHandler, /:\/RemoteControl\/resources\/ohos_console\.html/);
  assert.match(apiController, /serviceString == "info"/);
  assert.match(apiController, /GET \/api\/main\/status/);
  assert.match(consoleHtml, /\/api\/main\/status/);
  assert.match(consoleHtml, /\/api\/main\/focus/);
  assert.match(consoleHtml, /\/api\/stelaction\/do/);
  assert.match(consoleHtml, /\/api\/info/);
  assert.doesNotMatch(consoleHtml, /https?:\/\//i, 'embedded web console must remain 100% offline');
});

test('StelMainView bridge auto-generates strong token, handles CORS, live restart, and error reporting', () => {
  const start = mainView.indexOf('if (commandName == "setRemoteControl" || commandName == "getRemoteControlState")');
  const end = mainView.indexOf('if (commandName == "loadPlugin")', start);
  assert.ok(start > 0 && end > start);
  const block = mainView.slice(start, end);
  assert.match(block, /QRandomGenerator::system\(\)/);
  assert.match(block, /loadPlugin\(QStringLiteral\("RemoteControl"\)\)/);
  assert.match(block, /remote->restartServer\(\)/);
  assert.match(block, /result\["password"\] = remote->getPassword\(\)/);
  assert.match(block, /result\["enableCors"\] = remote->getFlagEnableCors\(\)/);
  assert.match(block, /result\["apiInfoUrl"\]/);
  assert.match(block, /if \(enable && !okState\)/);
});

test('HarmonyOS SettingsPanel and host page wire password, regenerate, copy, CORS, and state sync', () => {
  assert.match(settingsPanel, /remoteControlPassword/);
  assert.match(settingsPanel, /remoteControlCors/);
  assert.match(settingsPanel, /换新密钥/);
  assert.match(settingsPanel, /复制地址/);
  assert.match(settingsPanel, /复制 curl/);
  assert.match(settingsPanel, /允许跨域调用/);
  assert.match(settingsPanel, /if \(value !== this\.remoteControlEnabled\)/);
  assert.match(settingsPanel, /if \(value !== this\.remoteControlCors\)/);
  assert.match(hostPage, /syncRemoteControlState\(\)/);
  assert.match(hostPage, /if \(panel === 'settings'\) \{\s*this\.syncRemoteControlState\(\)/);
  assert.match(hostPage, /callLongRunningInteractive\(\s*'getRemoteControlState'/);
  assert.match(hostPage, /callLongRunningInteractive\(\s*'setRemoteControl'/);
  assert.match(hostPage, /copyTextToClipboard\(/);
});

test('HttpRequest normalizes HTTP header names case-insensitively per RFC 9110', () => {
  assert.match(httpRequest, /currentHeader=newData\.left\(colon\)\.trimmed\(\)\.toLower\(\);/);
  assert.match(httpRequest, /return headers\.value\(name\.toLower\(\)\);/);
  assert.match(httpRequest, /return headers\.values\(name\.toLower\(\)\);/);
  assert.match(httpRequest, /getHeader\("content-length"\)/);
  assert.match(httpRequest, /getHeader\("content-type"\)/);
  assert.doesNotMatch(httpRequest, /headers\.value\("Content-Type"\)/);
});

function createNightModeStoreHarness() {
  const appStorage = {
    setOrCreate: (key, value) => {
      if (key === 'stellariumNightMode') {
        appStorage.stored = value;
        appStorage.writes++;
      }
    },
    stored: false,
    writes: 0
  };
  const Store = loadNightModeStore(appStorage);
  const pending = {};
  const calls = [];
  const port = {
    request: () => ({ ok: false }),
    requestWhenReady: () => {},
    requestInteractive: (name, payload, onOk, onFail) => {
      calls.push({ name, payload });
      if (name === 'getNightMode') pending.night = onOk;
      else if (name === 'setNightMode') {
        pending.set = onOk;
        pending.setFail = onFail;
      }
    },
    requestLongRunning: () => {},
    fire: () => {}
  };
  const raw = new Store();
  raw.attachPort(port);
  const observedWrites = [];
  const store = new Proxy(raw, {
    set(target, prop, value) {
      observedWrites.push(String(prop));
      target[prop] = value;
      return true;
    }
  });
  return { store, pending, calls, observedWrites, appStorage };
}

test('engine night-mode push replaces the one-second ArkTS polling path', () => {
  // RemoteControl stelaction/do (and scripts / CLI) converge on StelApp::setVisionModeNight,
  // whose visionNightModeChanged signal pushes (night, revision) to ArkTS through libentry.so.
  assert.doesNotMatch(hostPage, /refreshFromEngine/);
  assert.doesNotMatch(nightModeStoreSource, /refreshFromEngine/);
  assert.match(nightModeStoreSource, /onEngineNightModeEvent/);
  assert.match(nightModeStoreSource, /reconcileFromEngine/);
  const timerStart = hostPage.indexOf('private syncDockClockTimer(): void');
  assert.ok(timerStart > 0);
  const timerBlock = hostPage.slice(timerStart, timerStart + 500);
  assert.doesNotMatch(timerBlock, /nightModeStore/);
  assert.match(hostPage, /HostNightModeEventPort/);
  assert.match(hostPage, /hostNightModeEventPort\.register\(/);
  assert.match(hostPage, /hostNightModeEventPort\.clear\(\)/);
  assert.match(hostPage, /nightModeStore\.onEngineNightModeEvent\(night, revision\)/);
  assert.match(hostPage, /syncNightModeFromEngine\(result\.nightMode === true, nightEpoch, nightRevision\)/);
  assert.match(hostPage, /syncNightModeFromEngine\(result\.actionShow_Night_Mode === true, nightEpoch, nightRevision\)/);
  assert.doesNotMatch(hostPage, /import\s*\{[^}]*registerNightModeListener/);

  assert.match(nightModeEventPort, /register\(callback: \(night: boolean, revision: number\) => void\): boolean/);
  assert.match(nightModeEventPort, /clear\(\): void/);
  assert.match(hostNightModeEventPort, /import \{ registerNightModeListener, clearNightModeListener \} from 'libentry\.so'/);
  assert.match(hostNightModeEventPort, /implements NightModeEventPort/);

  assert.doesNotMatch(timeStoreSource, /getNightMode/);
  assert.doesNotMatch(timeStoreSource, /nightModeEpoch|syncNightModeFromEngine|pendingNightReadEpoch/);

  assert.match(helloCpp, /napi_create_threadsafe_function/);
  assert.match(helloCpp, /napi_call_threadsafe_function/);
  assert.match(helloCpp, /napi_acquire_threadsafe_function/);
  assert.match(helloCpp, /napi_add_env_cleanup_hook/);
  assert.match(helloCpp, /registerNightModeListener/);
  assert.match(helloCpp, /clearNightModeListener/);
  assert.match(helloCpp, /StellariumEntry_notifyNightMode/);
  assert.match(entryDts, /registerNightModeListener: \(callback: \(night: boolean, revision: number\) => void\) => boolean/);
  assert.match(entryDts, /clearNightModeListener: \(\) => void/);

  assert.match(mainView, /StellariumEntry_notifyNightMode/);
  assert.match(mainView, /s_ohosNightModeRevision/);
  assert.match(mainView, /notifyOhosNightMode\(b\)/);
  assert.ok((mainView.match(/nightModeRevision/g) || []).length >= 3, 'getState/getNightMode/setNightMode carry nightModeRevision');
});

test('NightModeStore accepts monotonic engine revisions and ignores stale/duplicate events', () => {
  const h = createNightModeStoreHarness();
  const { store, observedWrites, appStorage, calls } = h;

  store.onEngineNightModeEvent(true, 2);
  assert.equal(store.nightMode, true);
  assert.deepEqual(observedWrites, ['nightMode'], 'real push change writes nightMode once');
  assert.equal(appStorage.writes, 1);
  assert.equal(calls.length, 0, 'push must not issue bridge commands');

  observedWrites.length = 0;
  appStorage.writes = 0;
  store.onEngineNightModeEvent(true, 2);
  assert.deepEqual(observedWrites, [], 'duplicate push must not dirty UI-observed state');
  assert.equal(appStorage.writes, 0);
  store.onEngineNightModeEvent(false, 1);
  assert.equal(store.nightMode, true, 'older revision push is ignored');
  store.syncNightModeFromEngine(false, store.nightModeEpoch(), 0);
  assert.equal(store.nightMode, true, 'revisionless snapshot is ignored after a revisioned event');
  assert.deepEqual(observedWrites, []);

  store.syncNightModeFromEngine(false, store.nightModeEpoch(), 3);
  assert.equal(store.nightMode, false);
  assert.deepEqual(observedWrites, ['nightMode']);
  assert.equal(appStorage.writes, 1);
  observedWrites.length = 0;
  appStorage.writes = 0;
  store.syncNightModeFromEngine(false, store.nightModeEpoch(), 3);
  assert.deepEqual(observedWrites, [], 'same-value snapshot must not dirty UI-observed state');
  assert.equal(appStorage.writes, 0);
});

test('NightModeStore local toggle + matching push/receipt stays write-free and stale receipt reconciles', () => {
  const h = createNightModeStoreHarness();
  const { store, pending, calls, observedWrites, appStorage } = h;
  store.applyNightMode(true, false);
  assert.equal(store.nightMode, true);
  assert.deepEqual(observedWrites, ['nightMode']);
  assert.equal(calls[0].name, 'setNightMode');

  store.onEngineNightModeEvent(true, 5);
  pending.set({ ok: true, night: true, nightModeRevision: 5 });
  assert.deepEqual(observedWrites, ['nightMode'], 'matching push/receipt do not rewrite UI-observed state');
  assert.equal(appStorage.writes, 1);
  assert.ok(calls.every(call => call.name === 'setNightMode'), 'no reconcile is issued on the happy path');

  // A receipt older than a delivered push must not overwrite; it triggers one reconcile.
  const stale = createNightModeStoreHarness();
  stale.store.applyNightMode(true, false);
  stale.store.onEngineNightModeEvent(true, 7);
  stale.observedWrites.length = 0;
  stale.appStorage.writes = 0;
  stale.pending.set({ ok: true, night: false, nightModeRevision: 6 });
  assert.equal(stale.store.nightMode, true);
  assert.deepEqual(stale.observedWrites, [], 'stale receipt must not flip UI state');
  assert.equal(stale.appStorage.writes, 0);
  assert.ok(stale.calls.some(call => call.name === 'getNightMode'), 'stale receipt triggers a one-shot reconcile');
  stale.pending.night({ ok: true, night: true, nightModeRevision: 7 });
  assert.deepEqual(stale.observedWrites, [], 'unchanged reconcile reply stays write-free');
});

test('NightModeStore reconciles once after terminal write failure and on demand', () => {
  const h = createNightModeStoreHarness();
  const { store, pending, calls, observedWrites, appStorage } = h;
  store.applyNightMode(true, false);
  pending.setFail({ ok: false });
  const retriesBefore = calls.filter(call => call.name === 'setNightMode').length;
  assert.equal(retriesBefore, 2, 'first failure retries once');
  pending.setFail({ ok: false });
  assert.ok(calls.some(call => call.name === 'getNightMode'), 'terminal failure triggers reconcile');

  // Single-flight reconciliation and unchanged-value write guard.
  const idle = createNightModeStoreHarness();
  idle.store.reconcileFromEngine();
  idle.store.reconcileFromEngine();
  assert.equal(idle.calls.filter(call => call.name === 'getNightMode').length, 1, 'reconcile is single-flight');
  idle.pending.night({ ok: true, night: false, nightModeRevision: 0 });
  assert.deepEqual(idle.observedWrites, []);
  assert.equal(idle.appStorage.writes, 0);

  // Reconcile returns the authoritative value after optimistic toggle + failure.
  pending.night({ ok: true, night: false, nightModeRevision: 8 });
  assert.equal(store.nightMode, false);
  assert.deepEqual(observedWrites, ['nightMode', 'nightMode']);
  assert.equal(appStorage.writes, 2);
});
