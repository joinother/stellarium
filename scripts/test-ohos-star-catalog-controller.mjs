import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '');
const policySource = stripImports(read('common/derive/starCatalogPolicy.ets'));
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(policySource)));

test('star catalogs load level by level', () => {
  const list = [
    { id: 'stars0', checked: true },
    { id: 'stars1', checked: false },
    { id: 'stars2', checked: false }
  ];
  assert.equal(m.starCatalogHasMissingPrerequisite(list, 'stars0'), false);
  assert.equal(m.starCatalogHasMissingPrerequisite(list, 'stars1'), false);
  assert.equal(m.starCatalogHasMissingPrerequisite(list, 'stars2'), true);
});

test('only large catalogs ask for cellular confirmation', () => {
  assert.equal(m.starCatalogNeedsCellularConfirm(49.9), false);
  assert.equal(m.starCatalogNeedsCellularConfirm(50), true);
  assert.equal(m.starCatalogNeedsCellularConfirm(245), true);
  assert.equal(m.starCatalogNeedsCellularConfirm(NaN), false);
});

test('cellular-only excludes Wi-Fi and Ethernet', () => {
  assert.equal(m.starCatalogCellularOnly([1], 1, 2, 3), true);
  assert.equal(m.starCatalogCellularOnly([1, 2], 1, 2, 3), false);
  assert.equal(m.starCatalogCellularOnly([1, 3], 1, 2, 3), false);
  assert.equal(m.starCatalogCellularOnly([2], 1, 2, 3), false);
});

test('CatalogStore is data-only and the controller owns the bridge', () => {
  const store = read('state/CatalogStore.ets');
  const controller = read('capability/StarCatalogController.ets');
  const host = read('pages/MainWindowNativeNode.ets');
  assert.doesNotMatch(store, /CommandPort|@ohos\.|requestWhenReady|requestLongRunning|setInterval|setTimeout/);
  assert.doesNotMatch(store, /attachPort|attachHooks|loadStarCatalogs\(|startCatalogDownload\(/);
  assert.match(controller, /getStarCatalogs/);
  assert.match(controller, /importStarCatalog/);
  assert.match(controller, /downloadStarCatalog/);
  assert.match(controller, /cancelStarCatalogDownload/);
  assert.match(controller, /removeStarCatalog/);
  assert.match(controller, /getStarCatalogStatus/);
  assert.match(controller, /getObjectCatalogCategories/);
  assert.match(controller, /getCatalogHealth/);
  assert.match(controller, /setInterval\([\s\S]*?600/);
  // 宿主经控制器调用；直接桥/轮询调用已消失。
  assert.match(host, /starCatalogCtl\(\)\.loadStarCatalogs\(\)/);
  assert.match(host, /starCatalogCtl\(\)\.startCatalogDownload/);
  assert.match(host, /starCatalogCtl\(\)\.importLocalCatalog/);
  assert.match(host, /starCatalogCtl\(\)\.removeStarCatalog/);
  assert.doesNotMatch(host, /catalogStore\.(loadStarCatalogs|startCatalogDownload|removeStarCatalog|importLocalCatalog|cancelCatalogDownload|loadObjectCatalogCategories|loadCatalogHealth)\(/);
});
