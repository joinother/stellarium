import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const readBuf = path => readFileSync(new URL('../' + path, import.meta.url));
const panel = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');
const visuals = read('harmonyos/ets-source/panels/calendar/CalendarEventVisuals.ets');
const textSrc = read('harmonyos/ets-source/state/AstronomyCalendarText.ts');
const selector = panel.slice(panel.indexOf('  private art('), panel.indexOf('  private date('))
  .replace('private art(', 'function art(');
const selectArt = new Function('$r', `${stripTypeScriptTypes(selector)}; return art;`)(name => name);

function jpegDimensions(buf) {
  assert.equal(buf[0], 0xff);
  assert.equal(buf[1], 0xd8);
  let i = 2;
  while (i < buf.length) {
    if (buf[i] !== 0xff) { i++; continue; }
    const marker = buf[i + 1];
    const len = buf.readUInt16BE(i + 2);
    if ((marker >= 0xc0 && marker <= 0xc3) || (marker >= 0xc5 && marker <= 0xc7) ||
      (marker >= 0xc9 && marker <= 0xcb) || (marker >= 0xcd && marker <= 0xcf)) {
      return { height: buf.readUInt16BE(i + 5), width: buf.readUInt16BE(i + 7) };
    }
    i += 2 + len;
  }
  throw new Error('Could not find JPEG SOF marker');
}

function pngDimensions(buf) {
  assert.equal(buf.toString('ascii', 1, 4), 'PNG');
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20), colorType: buf[25] };
}

const cases = [
  ...[0, 1, 2, 3].map(phaseIndex => ({ kind: 'moon-phase', phaseIndex })),
  { kind: 'solar-eclipse', subtype: 'total' },
  { kind: 'solar-eclipse', subtype: 'annular' },
  { kind: 'solar-eclipse', subtype: 'partial' },
  { kind: 'lunar-eclipse', subtype: 'total' },
  { kind: 'lunar-eclipse', subtype: 'partial' },
  { kind: 'lunar-eclipse', subtype: 'penumbral' },
  { kind: 'meteor-peak' },
  { kind: 'rocket-launch' },
  { kind: 'aurora-alert' },
  { kind: 'comet-event' },
  { kind: 'solar-term', phaseIndex: 5 },
  { kind: 'solar-term', phaseIndex: 11 },
  { kind: 'solar-term', phaseIndex: 17 },
  { kind: 'solar-term', phaseIndex: 23 },
  { kind: 'solar-term', phaseIndex: 0 },
  ...['Mercury', 'Venus', 'Mars', 'Saturn', 'Uranus', 'Neptune', 'Jupiter'].map(target => ({ kind: 'planetary-event', target }))
];

test('all event artwork routes resolve to proportional high-res Observatory JPEG list (720x216) and detail (960x580) assets', () => {
  for (const event of cases) {
    const timeline = selectArt(event, false);
    const detail = selectArt(event, true);
    assert.equal(detail, `${timeline}_detail`);
    const listName = timeline.replace('app.media.', '');
    const detailName = detail.replace('app.media.', '');
    const listPath = `harmonyos/resources/base/media/${listName}.jpg`;
    const detailPath = `harmonyos/resources/base/media/${detailName}.jpg`;
    assert.ok(existsSync(new URL('../' + listPath, import.meta.url)), `Missing ${listPath}`);
    assert.ok(existsSync(new URL('../' + detailPath, import.meta.url)), `Missing ${detailPath}`);
    assert.ok(!existsSync(new URL(`../harmonyos/resources/base/media/${listName}.svg`, import.meta.url)), `Stale SVG collision ${listName}.svg`);
    const listDim = jpegDimensions(readBuf(listPath));
    const detailDim = jpegDimensions(readBuf(detailPath));
    assert.deepEqual(listDim, { width: 720, height: 216 }, `${listPath} expected 720x216`);
    assert.deepEqual(detailDim, { width: 960, height: 580 }, `${detailPath} expected 960x580`);
  }
  assert.equal(selectArt({ kind: 'moon-phase', phaseIndex: 2 }, true), 'app.media.calendar_moon_2_detail');
  assert.equal(selectArt({ kind: 'solar-eclipse', subtype: 'annular' }, false), 'app.media.calendar_solar_eclipse_annular');
  assert.equal(selectArt({ kind: 'solar-term', phaseIndex: 23 }, false), 'app.media.calendar_solstice_dec');
  assert.match(panel, /Image\(this\.art\(event, true\)\)\.width\('100%'\)\.aspectRatio\(1\.65\)\.objectFit\(ImageFit\.Cover\)/);
  assert.match(panel, /Image\(this\.art\(event, false\)\)\.width\('100%'\)\.height\(108\)\.objectFit\(ImageFit\.Cover\)/);
  assert.match(panel, /Row\(\)\.width\('100%'\)\.aspectRatio\(1\.65\)\.backgroundColor\(this\.c\.nightMask\)/);
});

test('12 transparent RGBA conjunction moon sprites and supermoon caliper comparison asset exist', () => {
  for (let i = 0; i < 12; i++) {
    const file = `harmonyos/resources/base/media/calendar_conj_moon_${String(i).padStart(2, '0')}.png`;
    assert.ok(existsSync(new URL('../' + file, import.meta.url)), `Missing ${file}`);
    const dim = pngDimensions(readBuf(file));
    assert.equal(dim.width, 224);
    assert.equal(dim.height, 224);
    assert.equal(dim.colorType, 6, `${file} must be RGBA (colorType 6)`);
  }
  const cmp = jpegDimensions(readBuf('harmonyos/resources/base/media/calendar_supermoon_compare.jpg'));
  assert.deepEqual(cmp, { width: 900, height: 400 });
});

test('conjunction, opposition, and supermoon visual components are wired with authentic spectral colors and original Observatory copy', () => {
  assert.match(panel, /CalendarConjunctionCard\(\{/);
  assert.match(panel, /CalendarOppositionOrbitCard\(\{/);
  assert.match(panel, /CalendarSupermoonCompareCard\(\{/);
  assert.match(visuals, /case 'Mars':[\s\S]*#FF8A5C/);
  assert.match(visuals, /case 'Uranus':[\s\S]*#92F5FF/);
  assert.match(visuals, /case 'Antares':[\s\S]*#FF6B42/);
  assert.match(visuals, /case 'Regulus':[\s\S]*#B6DBFF/);
  // Ensure zero borrowed third-party phrasing survives in calendar copy or orbit captions
  for (const forbidden of ['真不巧', '华丽呈现', '拉开序幕', '高架轨道', '慢慢显现', '红色最深的区域代表', '所有可观测地点']) {
    assert.ok(!textSrc.includes(forbidden), `AstronomyCalendarText.ts must not contain "${forbidden}"`);
    assert.ok(!visuals.includes(forbidden), `CalendarEventVisuals.ets must not contain "${forbidden}"`);
  }
});
