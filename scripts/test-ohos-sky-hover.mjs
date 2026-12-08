import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');

test('sky hover probe lifecycle lives in the controller', () => {
  const host = read('pages/MainWindowNativeNode.ets');
  const controller = read('capability/SkyHoverController.ets');
  assert.match(host, /new SkyHoverController\(this\.commandPort\(\), hooks\)/);
  assert.match(host, /private handleSkyHoverMove\(x: number, y: number\): void \{ this\.skyHoverCtl\(\)\.handleMove\(x, y\) \}/);
  assert.match(host, /private clearSkyHoverPeek\(\): void \{ this\.skyHoverCtl\(\)\.clear\(\) \}/);
  assert.doesNotMatch(host, /requestInteractive\('probeSelectAt'|skyHoverReqSeq|skyHoverTimer|skyHoverRefreshTimer|skyHoverProbeInFlight/);
  assert.match(controller, /requestInteractive\('probeSelectAt'/);
  assert.match(controller, /setTimeout\([\s\S]*?260/);
  assert.match(controller, /setInterval\([\s\S]*?200/);
  assert.match(controller, /reqSeq/);
  assert.doesNotMatch(controller, /@kit\.|@ohos\.|@State/);
  // @State 仍归宿主，控制器经 hooks 读写。
  assert.match(host, /@State private skyHoverPeekVisible/);
  assert.match(host, /setPeekVisible: \(visible: boolean\): void => \{ this\.skyHoverPeekVisible = visible \}/);
});
