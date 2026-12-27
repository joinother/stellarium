import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const hubData = readFileSync(new URL('../harmonyos/ets-source/common/derive/astroHub.ets', import.meta.url), 'utf8');
const hubPanel = readFileSync(new URL('../harmonyos/ets-source/panels/astro/hub/AstroCalcHub.ets', import.meta.url), 'utf8');
const astroPanel = readFileSync(new URL('../harmonyos/ets-source/panels/astro/AstroPanel.ets', import.meta.url), 'utf8');
const eclipseFeature = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets', import.meta.url), 'utf8');
const graphFeature = readFileSync(new URL('../harmonyos/ets-source/panels/astro/features/AstroGraph.ets', import.meta.url), 'utf8');
const featuresDirUrl = new URL('../harmonyos/ets-source/panels/astro/features/', import.meta.url);
const featureFiles = readdirSync(featuresDirUrl).filter((name) => name.endsWith('.ets'));
const featureSources = new Map(featureFiles.map((name) => [name, readFileSync(new URL(name, featuresDirUrl), 'utf8')]));
const controller = readFileSync(new URL('../harmonyos/ets-source/capability/AstroCalcController.ets', import.meta.url), 'utf8');
const host = readFileSync(new URL('../harmonyos/ets-source/pages/MainWindowNativeNode.ets', import.meta.url), 'utf8');
const store = readFileSync(new URL('../harmonyos/ets-source/state/AstroStore.ets', import.meta.url), 'utf8');

const hubRuntime = new Function(
  stripTypeScriptTypes(hubData).replace(/export /g, '') +
  '; return { ASTRO_HUB_SECTIONS, astroPageForTab, astroTabForPage, astroToolForPage, astroToolTitle };'
)();

test('hub data has three sections, twelve tools, and reversible tab/page mapping', () => {
  assert.equal(hubRuntime.ASTRO_HUB_SECTIONS.length, 3);
  const tools = hubRuntime.ASTRO_HUB_SECTIONS.flatMap(section => section.tools);
  assert.equal(tools.length, 12);
  assert.deepEqual(tools.map(tool => tool.tab), [5, 2, 4, 9, 0, 1, 6, 3, 7, 10, 11, 8]);
  for (const tool of tools) {
    assert.equal(hubRuntime.astroPageForTab(tool.tab), tool.page);
    assert.equal(hubRuntime.astroTabForPage(tool.page), tool.tab);
    assert.equal(hubRuntime.astroToolForPage(tool.page).titleZh.length > 0, true);
  }
  assert.equal(hubRuntime.astroPageForTab(99), 'hub');
  assert.equal(hubRuntime.astroTabForPage('missing'), -1);
});

test('hub component owns the stable group/tab anchors and does not create an inner scroll', () => {
  assert.match(hubPanel, /\.id\('astro-tab-' \+ tool\.tab\.toString\(\)\)/);
  assert.match(hubPanel, /\.id\('astro-group-' \+ section\.group\.toString\(\)\)/);
  assert.match(hubPanel, /onOpenTool: \(tab: number\) => void/);
  assert.match(hubPanel, /onSelectSection: \(group: number\) => void/);
  assert.doesNotMatch(hubPanel, /Scroll\(/);
  assert.match(hubPanel, /@ObjectLink store: AstroStore/);
  const sectionFont = Number(/Text\(this\.sectionTitle\(section\)\)[\s\S]*?\.fontSize\(this\.fs\(([0-9.]+)\)\)/.exec(hubPanel)?.[1]);
  const itemFont = Number(/Text\(this\.toolTitle\(tool\)\)[\s\S]*?\.fontSize\(this\.fs\(([0-9.]+)\)\)/.exec(hubPanel)?.[1]);
  assert.ok(Number.isFinite(sectionFont) && Number.isFinite(itemFont), 'section and item title font sizes');
  assert.ok(sectionFont >= itemFont, `section title ${sectionFont} must not be smaller than item title ${itemFont}`);
});

test('astro panel switches between the hub and a tool page without the legacy nav bars', () => {
  assert.match(astroPanel, /if \(this\.store\.astroPage === 'hub'\)/);
  assert.match(astroPanel, /AstroCalcHub\(\{/);
  assert.match(astroPanel, /this\.toolPageHeader\(\)/);
  assert.match(astroPanel, /id\('astro-hub-back'\)/);
  assert.match(astroPanel, /this\.host\.openAstroHub\(\)/);
  assert.doesNotMatch(astroPanel, /astroGroupItems\(\)/);
  assert.doesNotMatch(astroPanel, /astroTabItemsForGroup\(/);
});

test('controller maps tabs to pages, returns to the hub without loading, and keeps the hub route', () => {
  const group = controller.slice(controller.indexOf('  selectAstroGroup('), controller.indexOf('  openAstroHub('));
  assert.match(group, /this\.astroStore\.astroPage = 'hub'/);
  assert.doesNotMatch(group, /selectAstroTab\(/);
  const tab = controller.slice(controller.indexOf('  selectAstroTab('), controller.indexOf('  // 通用平滑时刻跳转'));
  assert.match(tab, /this\.astroStore\.astroPage = astroPageForTab\(tab\)/);
  assert.match(controller, /openAstroHub\(\): void/);
  assert.match(controller, /import \{ astroPageForTab \} from '\.\.\/common\/derive\/astroHub'/);
});

test('host opens the hub for normal entry and preserves deep-linked tool pages', () => {
  assert.match(store, /astroPage: string = 'hub'/);
  assert.match(host, /this\.astroOpenToTool = true/);
  assert.match(host, /if \(!this\.astroOpenToTool\) this\.astroStore\.astroPage = 'hub'/);
  assert.match(host, /this\.astroCalcCtl\(\)\.selectAstroGroup\(group\)/);
  assert.match(host, /private openAstroTool\(tab: number, graphMode\?: number\): void/);
  assert.match(host, /this\.openAstroTool\(Number\(event\['payload'\]\)\)/);
  assert.match(host, /page: this\.astroStore\.astroPage/);
  assert.match(host, /if \(this\.astroStore\.astroPage === 'hub'\) \{[\s\S]*loadAstroCalcContext\(\)[\s\S]*\} else \{[\s\S]*loadAstroTab\(this\.astroStore\.astroTab\)/);
  assert.match(host, /if \(this\.activePanel === 'astro' && this\.astroStore\.astroPage !== 'hub'\) \{[\s\S]*openAstroHub\(\)/);
});

test('system back closes astro result detail before returning to the hub', () => {
  const backBlock = host.slice(host.indexOf('  private handlePanelBackTap('), host.indexOf('  private goBackPanel('));
  const detailIdx = backBlock.indexOf('this.astroStore.detailEventId.length > 0');
  const occultationIdx = backBlock.indexOf('this.occultationPredictStore.extraDetailOpen');
  const hubIdx = backBlock.indexOf("this.activePanel === 'astro' && this.astroStore.astroPage !== 'hub'");
  assert.ok(detailIdx >= 0, 'astro eclipse/transit detail layer handled in back');
  assert.ok(occultationIdx >= 0, 'satellite/occultation detail layer handled in back');
  assert.ok(hubIdx >= 0 && hubIdx < detailIdx && hubIdx < occultationIdx, 'detail layers close before astro hub');
  assert.match(backBlock, /const eclipseTool = this\.astroStore\.astroPage === 'eclipseTransit' \|\| this\.astroStore\.astroTab === 7/);
  assert.match(backBlock, /if \(eclipseTool && this\.astroStore\.detailEventId\.length > 0\) \{\s*this\.astroCalcCtl\(\)\.closeOccultationDetail\(\)/);
  assert.match(backBlock, /if \(\(satelliteTool \|\| occultationTool\) && this\.occultationPredictStore\.extraDetailOpen\) \{\s*this\.occultationPredictCtl\(\)\.closeDetail\(\)/);
});

test('all twelve tool pages are extracted into narrow-host components', () => {
  const expected = {
    AstroPlanetPositions: 'AstroPlanetPositionsHost',
    AstroEphemeris: 'AstroEphemerisHost',
    AstroRts: 'AstroRtsHost',
    AstroPhenomena: 'AstroPhenomenaHost',
    AstroGraph: 'AstroGraphHost',
    AstroTonight: 'AstroTonightHost',
    AstroPlanetCalc: 'AstroPlanetCalcHost',
    AstroEclipseTransit: 'AstroEclipseTransitHost',
    AstroSatelliteTransits: 'AstroSatelliteTransitsHost',
    AstroOccultationCalc: 'AstroOccultationCalcHost',
    AstroAlmanac: 'AstroAlmanacHost',
    AstroMoonPhases: 'AstroMoonPhasesHost'
  };
  assert.deepEqual([...featureSources.keys()].sort(), Object.keys(expected).map((name) => name + '.ets').sort());
  for (const [component, hostInterface] of Object.entries(expected)) {
    const source = featureSources.get(component + '.ets');
    assert.match(astroPanel, new RegExp(component + '\\(\\{'));
    assert.match(source, new RegExp('export interface ' + hostInterface + ' \\{'));
    assert.match(source, component === 'AstroSatelliteTransits' || component === 'AstroOccultationCalc'
      ? /@ObjectLink satelliteStore: SatelliteTransitStore/ : /@ObjectLink store: AstroStore/);
    if (component === 'AstroSatelliteTransits' || component === 'AstroOccultationCalc') {
      assert.match(source, /@ObjectLink occultationStore: OccultationPredictStore/);
    }
    assert.doesNotMatch(source, /AstroPanelHost/);
    assert.doesNotMatch(source, /@ohos\./);
  }
  assert.match(eclipseFeature, /@ObjectLink store: AstroStore/);
  assert.match(graphFeature, /@ObjectLink objectDetailStore: ObjectDetailStore/);
});

console.log('AstroCalc hub contract checks OK.');
