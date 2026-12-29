import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../', import.meta.url);
const source = name => readFileSync(new URL(name, root), 'utf8');
const section = (text, begin, end) => text.slice(text.indexOf(begin), text.indexOf(end, text.indexOf(begin)));

test('deferred session restore compares selection identity and OHOS view epoch', () => {
  const script = source('src/scripting/StelScriptMgr.cpp');
  const key = section(script, 'static QStringList ohosSelectionIdentityKey', 'void StelScriptMgr::restoreSessionState(bool deferred)');
  assert.match(key, /getType\(\) \+ QLatin1Char\('\/'\) \+ object->getID\(\)/);
  const restore = section(script, 'void StelScriptMgr::restoreSessionState(bool deferred)', 'void StelScriptMgr::debug(');
  assert.match(restore, /applyRestoredState\(\);\s*\n\s*if \(deferred\)/);
  const deferred = section(restore, 'auto restoredSelection = std::make_shared', 'QTimer::singleShot(0, qApp, applyDeferredRestoredState)');
  assert.match(deferred, /ohosSelectionIdentityKey\(objectMgr\.getSelectedObject\(\)\)/);
  assert.match(deferred, /ohosGetViewSessionEpoch\(\)/);
  assert.match(deferred, /const bool selectionChanged = currentSelection != \*restoredSelection;/);
  assert.match(deferred, /if \(selectionChanged \|\| currentViewEpoch != \*restoredViewEpoch\)/);
  assert.match(deferred, /\[Scripting\] deferred restore skipped after state change; selectionChanged=/);
  assert.match(deferred, /applyRestoredState\(\);\s*\n\s*\*restoredSelection = ohosSelectionIdentityKey/);
  assert.match(deferred, /\*restoredViewEpoch = ohosGetViewSessionEpoch\(\);/);
  // Non-OHOS platforms keep the original unconditional deferred restore.
  assert.match(restore, /#else\s*\n\s*QTimer::singleShot\(0, qApp, applyRestoredState\);\s*\n\s*QTimer::singleShot\(120, qApp, applyRestoredState\);/);
  // The upstream object manager stays untouched.
  assert.doesNotMatch(source('src/core/StelObjectMgr.hpp'), /selectionEpoch/);
  assert.doesNotMatch(script, /noteExternalStateChange|getSelectionEpoch/);
});

test('OHOS view-session epoch advances only for view/selection/time ownership commands', () => {
  const view = source('src/StelMainView.cpp');
  assert.match(view, /void ohosNoteViewSessionChange\(\)/);
  assert.match(view, /quint64 ohosGetViewSessionEpoch\(\)/);
  const commandList = section(view, 'static bool isOhosViewSessionCommand(const QString& commandName)', 'extern "C" __attribute__((visibility("default"))) const char* StellariumOhos_command');
  for (const command of ['searchObject', 'selectAt', 'moveToSelected', 'setJD', 'moveToSelectedAt', 'dragView', 'zoomBy', 'panBy', 'setTimeRate', 'applySessionState']) {
    assert.match(commandList, new RegExp(`QStringLiteral\\("${command}"\\)`));
  }
  // Background startup/config commands must not cancel a settling script restore.
  for (const command of ['setLanguage', 'setActionChecked', 'setSatellitesFlag', 'getScriptStatus']) {
    assert.doesNotMatch(commandList, new RegExp(`QStringLiteral\\("${command}"\\)`));
  }
  const commandEntry = section(view, 'extern "C" __attribute__((visibility("default"))) const char* StellariumOhos_command', 'if (commandName == "setSpectralLens")');
  assert.match(commandEntry, /if \(isOhosViewSessionCommand\(commandName\)\)\s*\n\s*ohosNoteViewSessionChange\(\);/);
  const mark = section(view, 'void markOhosInteraction()', 'QRectF ohosPolarScopeLabelBounds');
  assert.doesNotMatch(mark, /noteOhosViewSessionChange|StelScriptMgr::noteExternalStateChange/);
});
