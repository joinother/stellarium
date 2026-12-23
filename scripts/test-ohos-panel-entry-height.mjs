import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const source = readFileSync(new URL('../harmonyos/ets-source/common/derive/panelEntry.ets', import.meta.url), 'utf8');
const page = readFileSync(new URL('../harmonyos/ets-source/pages/MainWindowNativeNode.ets', import.meta.url), 'utf8');

const runtime = new Function(
  'PanelEntryHeight',
  stripTypeScriptTypes(source).replace(/^import .*$/gm, '').replace(/export /g, '') +
  '; return { PANEL_ENTRY_STANDARD_RATIO, PANEL_ENTRY_RAISED_RATIO, panelEntrySnapRatio, panelOpenSnapRatio, panelActionEntryHeight };'
)({ Standard: 'standard', Raised: 'raised' });

test('entry height maps to the sheet ratio without consulting the target page', () => {
  assert.equal(runtime.panelEntrySnapRatio('standard'), 0.6);
  assert.equal(runtime.panelEntrySnapRatio('raised'), 0.9);
  assert.equal(runtime.panelActionEntryHeight({ panel: 'settings' }), 'standard');
  assert.equal(runtime.panelActionEntryHeight({ panel: 'more', openHeight: 'raised' }), 'raised');
});

test('the More dock button declares its height; restored pages do not', () => {
  assert.match(page, /icon: 'more', panel: 'more', openHeight: PanelEntryHeight\.Raised/);
  assert.match(page, /const entryHeight = panelActionEntryHeight\(item\)/);
  assert.match(page, /setPanel\(saved\.activePanel, true, true, 0, entryHeight\)/);
  assert.match(page, /setPanel\(item\.panel, false, false, 0, entryHeight\)/);
  assert.match(page, /interface DockPanelMemoryEntry \{\s*activePanel: string\s*stack: string\[\]\s*viewTab: number\s*configTab: number\s*\}/);
});

test('entry height is consumed once and continuation keeps the current height', () => {
  assert.equal(runtime.panelOpenSnapRatio(0.6, 'raised'), 0.9);
  // 加高进入 → 拖低 → 切页/返回（没有入口高度）→ 保持拖后的高度。
  let current = runtime.panelOpenSnapRatio(0.6, 'raised');
  current = 0.45;
  assert.equal(runtime.panelOpenSnapRatio(current, undefined), 0.45);
  assert.equal(runtime.panelOpenSnapRatio(current, undefined), 0.45);
  // 关闭后再次从入口进入，才重新应用入口高度。
  assert.equal(runtime.panelOpenSnapRatio(current, 'raised'), 0.9);
  assert.match(page, /this\.compactPanelSnapRatio = panelOpenSnapRatio\(this\.compactPanelSnapRatio, entryHeight\)/);
  assert.match(page, /private openSubPanel\(panel: string\): void \{[\s\S]{0,260}this\.setPanel\(panel, true, true\)/);
  assert.doesNotMatch(page, /private openSubPanel\(panel: string, entryHeight/);
  assert.doesNotMatch(page, /private openSubPanel\(panel: string\): void \{[\s\S]{0,260}panelOpenSnapRatio/);
});

test('quick title jumps are entries with the standard height, not More continuation', () => {
  assert.match(page, /onTitleTap: \(\) => \{ this\.enterSubPanel\('place'\) \}/);
  assert.match(page, /private enterSubPanel\(panel: string, height: PanelEntryHeight = PanelEntryHeight\.Standard\)/);
});
