import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const root = new URL('../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');
const stripModule = (src) => stripTypeScriptTypes(
  src
    .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
    .replace(/import\s+(?:type\s+)?\{[\s\S]*?\}\s+from\s+'[^']*'\s*;?\r?\n/g, '')
    .replace(/^import\s+.*\r?\n/gm, '')
    .replaceAll('export ', '')
);

const calendarCode = stripModule(read('harmonyos/ets-source/common/derive/satelliteTransitCalendar.ts'));
const alertCode = stripModule(read('harmonyos/ets-source/common/derive/satelliteTransitAlert.ts'));
const eventsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationEvents.ets'));
const contactsCode = stripModule(read('harmonyos/ets-source/common/derive/occultationContacts.ets'));
const taxonomyCode = stripModule(read('harmonyos/ets-source/common/derive/occultationTaxonomy.ets'));
const viewCode = stripModule(read('harmonyos/ets-source/common/derive/occultationView.ets'));
const filterCode = stripModule(read('harmonyos/ets-source/state/AstronomyCalendarFilter.ts'));
const namesCode = stripModule(read('harmonyos/ets-source/common/derive/satelliteNames.ts'));
const source = namesCode + '\n' + calendarCode + '\n' + alertCode + '\n' + contactsCode + '\n' + taxonomyCode + '\n' +
  eventsCode + '\n' + viewCode + '\n' + filterCode;
const api = new Function(source + `; return {
  SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION, SATELLITE_TRANSIT_SAVED_MAX_ENTRIES, SATELLITE_TRANSIT_SAVED_MAX_ITEMS,
  SATELLITE_TRANSIT_AUTO_ENTRY_ID, isSatelliteTransitKind, satelliteTransitConditionFingerprint,
  satelliteTransitSourceFingerprint, satelliteTransitResultId, satelliteTransitKindForItem,
  satelliteTransitTargetKey, satelliteTransitPhysicalId, satelliteTransitExactJd,
  normalizeSatelliteTransitSavedEntry, parseSavedSatelliteTransitFile, cloneSatelliteTransitItem,
  savedTransitSiteMatchesObserver, savedTransitItemMatchesObserver,
  calendarEventsFromSavedSatelliteTransits, satelliteTransitCalendarEventFromSavedItem,
  findSavedTransitMatch, mergeSavedTransitConditionName, satelliteTransitSavedRecomputeWindow,
  SATELLITE_TRANSIT_SAVED_MAX_SINGLE_ENTRIES, SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS,
  SATELLITE_TRANSIT_EVENT_MATCH_WINDOW_SEC, satelliteTransitEventIdentityKey,
  satelliteTransitSamePhysicalEvent, satelliteTransitHiddenEventForItem,
  normalizeSatelliteTransitHiddenEvent, satelliteTransitHiddenMatchesItem,
  satelliteTransitItemMatchesHidden, isSatelliteTransitSingleEventEntry,
  satelliteTransitSingleEntryId, buildSatelliteTransitSingleEntry,
  satelliteTransitEventIncludedInCalendar, sortAndCapSatelliteTransitSavedEntries,
  pickUpcomingSatelliteAlert, applySatelliteAlertPriority, satelliteTransitCoversPass,
  satelliteAlertEndMs, satelliteTransitAlertWindow, satellitePassAlertWindow,
  satelliteTransitCoversPass, isLocalSatelliteTransitAlertEligible,
  occultationEventFromSatelliteTransit, occultationViewForSavedTransit,
  calendarCategoriesForPlanet, eventMatchesCalendarFilter, isHighlightCalendarEvent,
  calendarCategoryOfKind, countCalendarEventsByCategory, calendarFilterToSubscriptionMapping
};`)();

const AT = Math.round((2461389.71717 - 2440587.5) * 86400000);
const OBSERVER = { planet: 'Earth', latitude: 39.9, longitude: 116.4, altitudeM: 44, label: '北京' };

function transitItem(overrides = {}) {
  return {
    id: 'occl:satellite-solar-transit:sun:25544:20261215T051243Z',
    kind: 'satellite-solar-transit',
    subtype: 'solar',
    target: 'sun',
    jd: 2461389.717,
    maxJd: 2461389.71717,
    ingressJd: 2461389.7170,
    egressJd: 2461389.71715,
    localVisible: true,
    satelliteId: '25544',
    satelliteName: 'ISS (ZARYA)',
    occulter: '25544',
    durationSec: 1.2,
    separationDeg: 0.01,
    targetAltitudeDeg: 25.8,
    sunAltitudeDeg: 25.8,
    propagationSource: 'oem',
    oemActive: true,
    oemSource: 'CMSE',
    oemValidUntilUtc: '2026-12-23T00:00:00Z',
    oemPoints: 2000,
    oemSegments: 2,
    oemCatalogEpoch: 7,
    confidence: 'high',
    revision: 'oem-2461403.5|fp|geom-1',
    geometryAvailable: true,
    ...overrides
  };
}

function condition(overrides = {}) {
  return {
    observer: OBSERVER,
    fromJd: 2461389.5,
    toJd: 2461390.5,
    satellites: ['25544'],
    targets: ['sun'],
    customIds: '',
    radiusKm: 50,
    days: 1,
    minAltitudeDeg: 0,
    localVisibleOnly: false,
    ...overrides
  };
}

function entry(overrides = {}) {
  const cond = overrides.condition ?? condition();
  return {
    schemaVersion: 1,
    id: 'cond-iss-sun',
    name: '北京 ISS 凌日',
    includeInCalendar: true,
    windowMode: 'fixed',
    condition: cond,
    result: {
      resultId: 'res-1',
      generatedAt: 1800000000000,
      sourceKind: 'local-scan',
      warnings: [],
      skippedSatellites: [],
      eventCount: 1,
      truncated: false,
      ...(overrides.result ?? {}),
      items: overrides.items ?? [transitItem()]
    },
    fingerprint: api.satelliteTransitConditionFingerprint(cond),
    updatedAt: 1800000000000,
    ...Object.fromEntries(Object.entries(overrides).filter(([k]) => !['condition', 'result', 'items'].includes(k)))
  };
}

test('saved transit schema parser validates version, corruption, defaults, caps and dedupe', () => {
  const valid = { schemaVersion: 1, autoSyncEnabled: false, entries: [entry()] };
  const parsed = api.parseSavedSatelliteTransitFile(JSON.stringify(valid));
  assert.equal(parsed.schemaVersion, 1);
  assert.equal(parsed.autoSyncEnabled, false);
  assert.equal(parsed.entries.length, 1);
  assert.equal(parsed.entries[0].condition.observer.label, '北京');
  assert.equal(parsed.entries[0].result.items.length, 1);

  assert.equal(api.parseSavedSatelliteTransitFile('{bad'), undefined);
  assert.equal(api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 2, entries: [] })), undefined);
  assert.equal(api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 1, entries: 'nope' })), undefined);
  const defaults = api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 1, entries: [] }));
  assert.equal(defaults.autoSyncEnabled, true);
  assert.equal(defaults.entries.length, 0);

  // Invalid entries skipped, duplicate id keeps the latest updatedAt.
  const dup = api.parseSavedSatelliteTransitFile(JSON.stringify({
    schemaVersion: 1,
    entries: [
      entry({ id: 'dup', name: 'old', updatedAt: 100 }),
      entry({ id: 'dup', name: 'new', updatedAt: 200 }),
      { schemaVersion: 1, id: 'bad', name: 'bad', condition: { observer: { latitude: 999 } }, result: { items: [] } }
    ]
  }));
  assert.equal(dup.entries.length, 1);
  assert.equal(dup.entries[0].name, 'new');

  // Caps: <= 20 entries and <= 60 items per entry.
  const manyEntries = [];
  for (let i = 0; i < 25; i++) manyEntries.push(entry({ id: 'e' + i, name: 'E' + i, updatedAt: 1000 + i }));
  const cappedEntries = api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 1, entries: manyEntries }));
  assert.equal(cappedEntries.entries.length, api.SATELLITE_TRANSIT_SAVED_MAX_ENTRIES);

  const manyItems = [];
  for (let i = 0; i < 70; i++) manyItems.push(transitItem({ id: 'item-' + i }));
  const cappedItems = api.parseSavedSatelliteTransitFile(JSON.stringify({
    schemaVersion: 1, entries: [entry({ items: manyItems })]
  }));
  assert.equal(cappedItems.entries[0].result.items.length, api.SATELLITE_TRANSIT_SAVED_MAX_ITEMS);
  assert.equal(cappedItems.entries[0].result.eventCount, api.SATELLITE_TRANSIT_SAVED_MAX_ITEMS);

  // Auto entry id/rolling normalization and cloning independence.
  const numbered = { ...entry(), schemaVersion: 0 };
  assert.equal(api.normalizeSatelliteTransitSavedEntry(numbered), undefined);
  const auto = entry({ id: api.SATELLITE_TRANSIT_AUTO_ENTRY_ID, autoSync: true, windowMode: 'fixed' });
  const normalizedAuto = api.normalizeSatelliteTransitSavedEntry(auto);
  assert.equal(normalizedAuto.windowMode, 'rolling');
  assert.equal(normalizedAuto.autoSync, true);
  const clone = api.cloneSatelliteTransitItem(transitItem());
  clone.maxJd = 1;
  assert.notEqual(api.cloneSatelliteTransitItem(transitItem()).maxJd, 1);
});

test('condition and source fingerprints are stable and invalidate on OEM/TLE changes', () => {
  const a = api.satelliteTransitConditionFingerprint(condition({ satellites: ['25544', '48274'], targets: ['sun', 'moon'] }));
  const b = api.satelliteTransitConditionFingerprint(condition({ satellites: ['48274', '25544'], targets: ['moon', 'sun'] }));
  assert.equal(a, b);
  const changed = api.satelliteTransitConditionFingerprint(condition({ observer: { ...OBSERVER, altitudeM: 45 } }));
  assert.notEqual(a, changed);

  const status = [{ satelliteId: '25544', tleEpoch: '26200', oemAvailable: true, oemSource: 'CMSE', oemPoints: 2000, oemSegments: 2, oemUserImported: false }];
  const f1 = api.satelliteTransitSourceFingerprint(status, [transitItem()]);
  const f2 = api.satelliteTransitSourceFingerprint(status, [transitItem({ oemCatalogEpoch: 8 })]);
  assert.notEqual(f1, f2);
  const f3 = api.satelliteTransitSourceFingerprint([{ ...status[0], tleEpoch: '26201' }], [transitItem()]);
  assert.notEqual(f1, f3);
  const f4 = api.satelliteTransitSourceFingerprint([{ ...status[0], oemSource: 'USER' }], [transitItem()]);
  assert.notEqual(f1, f4);
  assert.notEqual(api.satelliteTransitResultId('abcdef', 1000), api.satelliteTransitResultId('abcdef', 2000));
});

test('projection uses exact maxJd, saved site semantics, localized title/body and range filtering', () => {
  const events = api.calendarEventsFromSavedSatelliteTransits([entry()], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(events.length, 1);
  const ev = events[0];
  assert.equal(ev.kind, 'satellite-solar-transit');
  assert.equal(ev.at, AT);
  assert.equal(ev.jd, 2461389.71717);
  assert.equal(ev.id, 'occl:satellite-solar-transit:sun:25544:20261215T051243Z');
  assert.equal(ev.title, '国际空间站 ISS 凌日');
  assert.equal(ev.target, 'Sun');
  assert.equal(ev.panel, 'astro');
  assert.equal(ev.tab, 10);
  assert.equal(ev.satCatalogId, '25544');
  assert.equal(ev.satelliteTransit.savedAtCurrentSite, true);
  assert.equal(ev.satelliteTransit.localVisible, true);
  assert.equal(ev.satelliteTransit.conditionName, '北京 ISS 凌日');
  assert.equal(ev.satelliteTransit.savedSite.label, '北京');
  assert.match(ev.body, /北京 ISS 凌日/);
  assert.match(ev.body, /当前观测地可见/);
  assert.match(ev.body, /OEM/);
  assert.match(ev.body, /滤光设备/);

  const en = api.calendarEventsFromSavedSatelliteTransits([entry()], AT - 1000, AT + 1000, 'en', 22.5, 113.2, 10);
  assert.equal(en[0].title, 'ISS (ZARYA) solar transit');
  assert.equal(en[0].satelliteTransit.savedAtCurrentSite, false);
  assert.match(en[0].body, /saved site/i);
  assert.match(en[0].body, /certified solar filters/i);

  const outside = api.calendarEventsFromSavedSatelliteTransits([entry()], AT + 1000, AT + 20000, 'zh', 39.9, 116.4, 44);
  assert.equal(outside.length, 0);
  const excluded = api.calendarEventsFromSavedSatelliteTransits([entry({ includeInCalendar: false })], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(excluded.length, 0);
  const mars = entry({ condition: condition({ observer: { ...OBSERVER, planet: 'Mars' } }) });
  assert.equal(api.calendarEventsFromSavedSatelliteTransits([mars], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44).length, 0);

  // Lunar / planet targets and non-local visibility.
  const lunar = entry({ items: [transitItem({
    id: 'occl:satellite-lunar-transit:moon:48274:20261215T060000Z',
    kind: 'satellite-lunar-transit', subtype: 'lunar', target: 'moon', satelliteId: '48274',
    satelliteName: 'CSS (TIANHE)', localVisible: false
  })] });
  const lunarEvents = api.calendarEventsFromSavedSatelliteTransits([lunar], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(lunarEvents[0].kind, 'satellite-lunar-transit');
  assert.equal(lunarEvents[0].title, '中国空间站 天宫 凌月');
  assert.equal(lunarEvents[0].satelliteTransit.localVisible, false);
  assert.match(lunarEvents[0].body, /保存地点未见凌/);
  const planet = entry({ items: [transitItem({
    id: 'occl:satellite-planet-transit:jupiter:25544:20261215T070000Z',
    kind: 'satellite-planet-transit', subtype: 'jupiter', target: 'jupiter'
  })] });
  const planetEvents = api.calendarEventsFromSavedSatelliteTransits([planet], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(planetEvents[0].kind, 'satellite-planet-transit');
  assert.equal(planetEvents[0].title, '国际空间站 ISS 凌木星');
  assert.equal(planetEvents[0].target, 'Jupiter');
});

test('saved transit calendar titles localize iconic station names while keeping raw metadata for search', () => {
  const iss = entry();
  const issEvents = api.calendarEventsFromSavedSatelliteTransits([iss], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(issEvents[0].title, '国际空间站 ISS 凌日');
  assert.equal(issEvents[0].satelliteTransit.satelliteName, 'ISS (ZARYA)');
  assert.equal(issEvents[0].satelliteTransit.satelliteId, '25544');

  const hstItem = transitItem({
    id: 'occl:satellite-solar-transit:sun:20580:20261215T051243Z',
    satelliteId: '20580',
    satelliteName: 'HST',
    satelliteEnglishName: 'HST',
    occulter: '20580'
  });
  const hstEvents = api.calendarEventsFromSavedSatelliteTransits(
    [entry({ items: [hstItem] })], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(hstEvents[0].title, '哈勃空间望远镜 凌日');
  const hstEn = api.calendarEventsFromSavedSatelliteTransits(
    [entry({ items: [hstItem] })], AT - 1000, AT + 1000, 'en', 39.9, 116.4, 44);
  assert.equal(hstEn[0].title, 'HST solar transit');

  const cssItem = transitItem({
    id: 'occl:satellite-lunar-transit:moon:48274:20261215T060000Z',
    kind: 'satellite-lunar-transit', subtype: 'lunar', target: 'moon', satelliteId: '48274',
    satelliteName: 'CSS (TIANHE)', satelliteEnglishName: 'CSS (TIANHE)', occulter: '48274'
  });
  const cssEvents = api.calendarEventsFromSavedSatelliteTransits(
    [entry({ items: [cssItem] })], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(cssEvents[0].title, '中国空间站 天宫 凌月');
});

test('cross-condition dedupe merges condition names and prefers local-visible snapshot', () => {
  const entryA = entry({ id: 'cond-a', name: '条件A', items: [transitItem({ localVisible: false })] });
  const entryB = entry({ id: 'cond-b', name: '条件B', items: [transitItem({ localVisible: true })] });
  const events = api.calendarEventsFromSavedSatelliteTransits([entryA, entryB], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(events.length, 1);
  assert.equal(events[0].satelliteTransit.localVisible, true);
  assert.deepEqual(events[0].satelliteTransit.conditionNames, ['条件B', '条件A']);
  assert.match(events[0].body, /条件B \/ 条件A/);
  // Physical id does not embed the condition id.
  assert.ok(!events[0].id.includes('cond-a'));
  assert.ok(!events[0].id.includes('cond-b'));
  assert.equal(api.findSavedTransitMatch([entryA, entryB], events[0].id, 'cond-b').entry.id, 'cond-b');

  // Satellite pass is not deduped against transits.
  const pass = { id: 'pass:25544:obs:1', kind: 'satellite-pass', at: AT, title: 'ISS', target: 'ISS', satCatalogId: '25544', satStartAt: AT - 60000, satEndAt: AT + 300000 };
  const prioritized = api.applySatelliteAlertPriority([pass, ...events], { latitude: 39.9, longitude: 116.4, altitudeM: 44 }, AT - 600000);
  assert.equal(prioritized.some(e => e.kind === 'satellite-pass'), false);
  assert.equal(prioritized.filter(e => api.isSatelliteTransitKind(e.kind)).length, 1);
});

test('saved site observer matching and local eligibility respect coordinates, altitude, visibility and staleness', () => {
  assert.equal(api.savedTransitSiteMatchesObserver({ latitude: 39.9, longitude: 116.4, altitudeM: 44 }, 39.92, 116.43, 100), true);
  assert.equal(api.savedTransitSiteMatchesObserver({ latitude: 39.9, longitude: 116.4, altitudeM: 44 }, 40.1, 116.4, 44), false);
  assert.equal(api.savedTransitSiteMatchesObserver({ latitude: 39.9, longitude: 116.4, altitudeM: 44 }, 39.9, 116.4, 900), false);
  assert.equal(api.savedTransitSiteMatchesObserver({ latitude: 39.9, longitude: 116.4, altitudeM: 44 }, undefined, 116.4, 44), false);
  const event = api.calendarEventsFromSavedSatelliteTransits([entry()], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44)[0];
  assert.equal(api.isLocalSatelliteTransitAlertEligible(event, { latitude: 39.9, longitude: 116.4, altitudeM: 44 }), true);
  assert.equal(api.isLocalSatelliteTransitAlertEligible(event, { latitude: 22.5, longitude: 113.2, altitudeM: 10 }), false);
  const notLocal = api.calendarEventsFromSavedSatelliteTransits([
    entry({ items: [transitItem({ localVisible: false })] })
  ], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44)[0];
  assert.equal(api.isLocalSatelliteTransitAlertEligible(notLocal, { latitude: 39.9, longitude: 116.4, altitudeM: 44 }), false);
});

test('alert priority: local transit overrides same-satellite pass; dismissal/expiry/different satellite rules', () => {
  const NOW = AT - 10 * 60 * 1000;
  const transitEvent = api.calendarEventsFromSavedSatelliteTransits(
    [entry({ items: [transitItem({ durationSec: 4, ingressJd: 2461389.71715, egressJd: 2461389.71725 })] })],
    AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44)[0];
  const pass = (overrides = {}) => ({
    id: 'pass:25544:obs:1', kind: 'satellite-pass', at: AT, title: 'ISS', target: 'ISS', satCatalogId: '25544',
    satStartAt: AT - 120000, satEndAt: AT + 120000, ...overrides
  });
  const observer = { latitude: 39.9, longitude: 116.4, altitudeM: 44 };

  assert.equal(api.pickUpcomingSatelliteAlert([pass(), transitEvent], NOW, '', '', 30 * 60 * 1000, observer).kind, 'satellite-solar-transit');
  assert.equal(api.pickUpcomingSatelliteAlert([pass()], NOW, '', '', 30 * 60 * 1000, observer).kind, 'satellite-pass');
  // Dismissed transit still suppresses the covered pass until the transit expires.
  assert.equal(api.pickUpcomingSatelliteAlert([pass(), transitEvent], NOW, transitEvent.id, '', 30 * 60 * 1000, observer), undefined);
  // After the transit expires, the same pass returns.
  const afterTransit = AT + 10000;
  assert.equal(api.pickUpcomingSatelliteAlert([pass({ satStartAt: AT - 120000, satEndAt: AT + 300000 }), transitEvent],
    afterTransit, transitEvent.id, '', 30 * 60 * 1000, observer).kind, 'satellite-pass');
  // Non-local or non-overlapping transit does not suppress the pass.
  const farTransit = api.calendarEventsFromSavedSatelliteTransits(
    [entry({ items: [transitItem({ id: 'occl:satellite-solar-transit:sun:25544:20261215T090000Z', maxJd: 2461389.9, jd: 2461389.9 })] })],
    AT - 1000, AT + 30000000, 'zh', 39.9, 116.4, 44)[0];
  assert.equal(api.pickUpcomingSatelliteAlert([pass(), farTransit], NOW, '', '', 30 * 60 * 1000, observer).kind, 'satellite-pass');
  const notLocal = { ...transitEvent, satelliteTransit: { ...transitEvent.satelliteTransit, localVisible: false } };
  assert.equal(api.pickUpcomingSatelliteAlert([pass(), notLocal], NOW, '', '', 30 * 60 * 1000, observer).kind, 'satellite-pass');
  // Different satellite does not suppress.
  const otherSat = { ...transitEvent, id: 'occl:satellite-lunar-transit:moon:48274:20261215T051243Z', kind: 'satellite-lunar-transit', satCatalogId: '48274', satelliteTransit: { ...transitEvent.satelliteTransit, satelliteId: '48274' } };
  assert.ok(api.pickUpcomingSatelliteAlert([pass(), otherSat], NOW, '', '', 30 * 60 * 1000, observer).kind !== undefined);
  // Duplicate physical transits dedupe to one candidate.
  const deduped = api.applySatelliteAlertPriority([transitEvent, { ...transitEvent }], observer, NOW);
  assert.equal(deduped.filter(e => api.isSatelliteTransitKind(e.kind)).length, 1);
  assert.equal(api.satelliteTransitCoversPass(transitEvent, pass()), true);
  assert.equal(api.satelliteAlertEndMs(transitEvent), Math.round(transitEvent.satelliteTransit.egressAt));
});

test('saved transit projection integrates with calendar filter categories, highlight and search', () => {
  const transitEvent = api.calendarEventsFromSavedSatelliteTransits([entry()], AT - 1000, AT + 1000, 'zh', 39.9, 116.4, 44)[0];
  const cats = api.calendarCategoriesForPlanet('Earth').map(c => c.id);
  assert.ok(cats.includes('transit'));
  assert.equal(api.calendarCategoryOfKind('satellite-solar-transit'), 'transit');
  assert.equal(api.calendarCategoryOfKind('satellite-lunar-transit'), 'transit');
  assert.equal(api.calendarCategoryOfKind('satellite-planet-transit'), 'transit');
  assert.equal(api.isHighlightCalendarEvent(transitEvent), true);
  assert.equal(api.countCalendarEventsByCategory([transitEvent]).transit, 1);
  assert.equal(api.eventMatchesCalendarFilter(transitEvent, { selectedCategories: ['transit'], satelliteSubFilter: 'all', highlightOnly: false }), true);
  assert.equal(api.eventMatchesCalendarFilter(transitEvent, { selectedCategories: ['satellite'], satelliteSubFilter: 'stations', highlightOnly: false }), false);
  assert.equal(api.eventMatchesCalendarFilter(transitEvent, { selectedCategories: [], satelliteSubFilter: 'all', highlightOnly: false, searchQuery: '北京 ISS' }), true);
  const mapping = api.calendarFilterToSubscriptionMapping({ selectedCategories: ['transit'], satelliteSubFilter: 'all', highlightOnly: false });
  assert.equal(mapping.satellite, true);
});

test('saved-transit view request pairs saved site, exact epoch, altitude and satellite trajectory', () => {
  const item = transitItem();
  const request = api.occultationViewForSavedTransit(item, {
    latitude: 39.9, longitude: 116.4, altitudeM: 44, placeLabel: '北京'
  }, 'zh', item.maxJd, '北京');
  assert.equal(request.siteMode, 'map-point');
  assert.equal(request.jd, item.maxJd);
  assert.equal(request.latitude, 39.9);
  assert.equal(request.longitude, 116.4);
  assert.equal(request.altitudeM, 44);
  assert.equal(request.placeLabel, '北京');
  assert.equal(request.satelliteTrajectory, true);
  assert.equal(request.restoreLocationOnExit, true);
  assert.match(request.bannerTitle, /凌日/);
  assert.equal(api.occultationEventFromSatelliteTransit(item, 'zh').jdUtc, item.maxJd);
});

test('saved recompute window caps auto triggers to 5 days and keeps manual fixed runs up to 15 days', () => {
  const nowJd = 2461400.25;
  const rollingAuto = api.satelliteTransitSavedRecomputeWindow(true, true, nowJd, 2461300.5, 2461315.5, 15);
  assert.equal(rollingAuto.rolling, true);
  assert.equal(rollingAuto.fromJd, nowJd);
  assert.equal(rollingAuto.days, 5);
  assert.equal(rollingAuto.toJd, nowJd + 5);
  const rollingSmall = api.satelliteTransitSavedRecomputeWindow(true, false, nowJd, 2461300.5, 2461302.5, 2);
  assert.equal(rollingSmall.days, 2);
  assert.equal(rollingSmall.toJd, nowJd + 2);
  const fixedAuto = api.satelliteTransitSavedRecomputeWindow(false, true, nowJd, 2461300.5, 2461315.5, 15);
  assert.equal(fixedAuto.rolling, false);
  assert.equal(fixedAuto.fromJd, 2461300.5);
  assert.equal(fixedAuto.days, 5);
  assert.equal(fixedAuto.toJd, 2461300.5 + 5);
  const fixedAutoLong = api.satelliteTransitSavedRecomputeWindow(false, true, nowJd, 2461300.5, 2461330.5, 30);
  assert.equal(fixedAutoLong.days, 5);
  assert.equal(fixedAutoLong.toJd, 2461305.5);
  const fixedManual = api.satelliteTransitSavedRecomputeWindow(false, false, nowJd, 2461300.5, 2461315.5, 15);
  assert.equal(fixedManual.fromJd, 2461300.5);
  assert.equal(fixedManual.days, 15);
  assert.equal(fixedManual.toJd, 2461315.5);
  const fixedManualInvalidTo = api.satelliteTransitSavedRecomputeWindow(false, false, nowJd, 2461300.5, 0, 10);
  assert.equal(fixedManualInvalidTo.days, 10);
  assert.equal(fixedManualInvalidTo.toJd, 2461310.5);
});

test('Phase 2 worker coordination and auto recompute trigger wiring is complete', () => {
  const satCtl = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const predCtl = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
  const occCalCtl = read('harmonyos/ets-source/capability/OccultationCalendarController.ets');
  const astroCtl = read('harmonyos/ets-source/capability/AstroCalcController.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  assert.match(satCtl, /import \{ AstroWorkerCoordinator \} from '\.\/AstroWorkerCoordinator'/);
  assert.match(satCtl, /registerBackground\(\s*WORKER_BG_AUTO_SYNC/);
  assert.match(satCtl, /tryBeginBackground\(WORKER_BG_AUTO_SYNC\)/);
  assert.match(satCtl, /beginForeground\(WORKER_FG_LOAD\)/);
  assert.match(satCtl, /beginForeground\(WORKER_FG_LOCAL\)/);
  assert.match(satCtl, /beginForeground\(WORKER_FG_SAVED_RECOMPUTE\)/);
  assert.match(satCtl, /beginForeground\(WORKER_FG_JUMP\)/);
  assert.match(satCtl, /beginForeground\(WORKER_FG_SAVED_VIEW\)/);
  assert.match(satCtl, /beginForeground\(probeOwner\)/);
  assert.match(satCtl, /this\.enqueueSavedRecompute\(entry\.id, true\)/);
  assert.match(satCtl, /this\.enqueueSavedRecompute\(entryId, true\)/);
  assert.match(satCtl, /this\.enqueueSavedRecompute\(entryId, false\)/);
  assert.match(satCtl, /satelliteTransitSavedRecomputeWindow\(/);
  assert.match(satCtl, /updatedCondition\.fromJd = fromJd/);
  assert.match(satCtl, /updatedCondition\.toJd = toJd/);
  assert.match(predCtl, /beginForeground\(WORKER_FG_PREDICT\)/);
  assert.match(predCtl, /endForeground\(WORKER_FG_PREDICT\)/);
  assert.match(predCtl, /beginForeground\(WORKER_FG_FORECAST_LOCAL\)/);
  assert.match(predCtl, /beginForeground\(probeOwner\)/);
  assert.match(occCalCtl, /registerBackground\(\s*WORKER_BG_LUNAR_AUTO/);
  assert.match(occCalCtl, /tryBeginBackground\(WORKER_BG_LUNAR_AUTO\)/);
  assert.match(occCalCtl, /endBackground\(WORKER_BG_LUNAR_AUTO\)/);
  assert.match(astroCtl, /beginForeground\(WORKER_FG_ECLIPSES\)/);
  assert.match(astroCtl, /beginForeground\(WORKER_FG_PLANETARY_TRANSITS\)/);
  assert.match(astroCtl, /beginForeground\(WORKER_FG_ECLIPSE_MAP\)/);
  assert.match(host, /import \{ AstroWorkerCoordinator \} from '\.\.\/capability\/AstroWorkerCoordinator'/);
  assert.match(host, /new AstroWorkerCoordinator\(\)/);
  assert.equal((host.match(/workerCoordinator: this\.astroWorkerCoordinator/g) || []).length, 4);
  assert.match(host, /this\.satelliteTransitStore\.savedBusyId\.length > 0/);
  assert.match(host, /this\.astroStore\.eclipseLoading \|\| this\.astroStore\.planetaryTransitLoading/);
});


test('single-event calendar import, hidden records and independent caps behave correctly', () => {
  const item = transitItem();
  const single = api.buildSatelliteTransitSingleEntry(item, OBSERVER, 'ISS 凌日', 1000, 50);
  assert.ok(single !== undefined);
  assert.equal(single.singleEvent, true);
  assert.equal(single.autoSync, false);
  assert.equal(single.autoUpdate, false);
  assert.equal(single.windowMode, 'fixed');
  assert.equal(single.includeInCalendar, true);
  assert.equal(single.id, api.satelliteTransitSingleEntryId(item));
  assert.match(single.id, /^single-sat-/);
  assert.match(single.fingerprint, /^single\|/);
  assert.equal(single.result.sourceKind, 'single-event');
  assert.equal(single.result.eventCount, 1);
  assert.equal(single.result.items.length, 1);
  assert.equal(single.result.items[0].id, item.id);
  assert.equal(single.condition.observer.label, '北京');
  assert.equal(single.condition.fromJd, item.maxJd);
  assert.equal(single.condition.days, 1);
  assert.equal(single.condition.radiusKm, 50);

  const normalized = api.normalizeSatelliteTransitSavedEntry({
    ...single, autoSync: true, autoUpdate: true, windowMode: 'rolling'
  });
  assert.equal(normalized.singleEvent, true);
  assert.equal(normalized.autoSync, false);
  assert.equal(normalized.autoUpdate, false);
  assert.equal(normalized.windowMode, 'fixed');
  assert.equal(api.isSatelliteTransitSingleEventEntry(normalized), true);

  // Hidden records match exact ID, secondary identity, and shifted epoch within tolerance.
  const hidden = api.satelliteTransitHiddenEventForItem(item, 2000);
  assert.equal(hidden.physicalId, api.satelliteTransitPhysicalId(item));
  assert.equal(hidden.hiddenAt, 2000);
  assert.equal(api.satelliteTransitHiddenMatchesItem(hidden, item), true);
  assert.equal(api.satelliteTransitItemMatchesHidden(item, [hidden]), true);
  const shifted = transitItem({ id: 'shifted-id', maxJd: item.maxJd + 120 / 86400, jd: item.jd + 120 / 86400 });
  assert.equal(api.satelliteTransitSamePhysicalEvent(item, shifted), true);
  assert.equal(api.satelliteTransitHiddenMatchesItem(hidden, shifted), true);
  const far = transitItem({ id: 'far-id', maxJd: item.maxJd + 1000 / 86400, jd: item.jd + 1000 / 86400 });
  assert.equal(api.satelliteTransitSamePhysicalEvent(item, far), false);
  assert.equal(api.satelliteTransitHiddenMatchesItem(hidden, far), false);
  const normalizedHidden = api.normalizeSatelliteTransitHiddenEvent(hidden);
  assert.equal(normalizedHidden.identityKey, hidden.identityKey);
  assert.equal(api.normalizeSatelliteTransitHiddenEvent({ ...hidden, physicalId: '', identityKey: '' }), undefined);

  // Imported state comes from included Earth entries, suppressed by hidden records.
  const auto = entry({
    id: api.SATELLITE_TRANSIT_AUTO_ENTRY_ID,
    autoSync: true,
    windowMode: 'rolling',
    items: [item]
  });
  const disabled = entry({ id: 'disabled', includeInCalendar: false, items: [item] });
  assert.equal(api.satelliteTransitEventIncludedInCalendar([auto], [], item), true);
  assert.equal(api.satelliteTransitEventIncludedInCalendar([auto], [hidden], item), false);
  assert.equal(api.satelliteTransitEventIncludedInCalendar([disabled], [], item), false);
  assert.equal(api.satelliteTransitEventIncludedInCalendar([], [], item), false);
  assert.equal(api.satelliteTransitEventIncludedInCalendar([single], [], item), true);

  // Projection filters hidden events even when auto and manual entries both contain them,
  // while unrelated events remain.
  const other = transitItem({ id: 'other-item', satelliteId: '48274', maxJd: 2461389.8, jd: 2461389.8 });
  const manual = entry({ id: 'manual', items: [item, other] });
  const visible = api.calendarEventsFromSavedSatelliteTransits([auto, manual], 0, 9e15, 'zh', 39.9, 116.4, 44);
  assert.equal(visible.length, 2);
  const hiddenProjected = api.calendarEventsFromSavedSatelliteTransits(
    [auto, manual], 0, 9e15, 'zh', 39.9, 116.4, 44, false, false, [hidden]);
  assert.equal(hiddenProjected.length, 1);
  assert.equal(hiddenProjected[0].id, other.id);

  // Parser preserves singleEvent and hiddenEvents, and single entries use a separate cap.
  const parsed = api.parseSavedSatelliteTransitFile(JSON.stringify({
    schemaVersion: 1,
    entries: [single],
    hiddenEvents: [hidden]
  }));
  assert.equal(parsed.entries.length, 1);
  assert.equal(parsed.entries[0].singleEvent, true);
  assert.equal(parsed.hiddenEvents.length, 1);
  assert.equal(parsed.hiddenEvents[0].identityKey, hidden.identityKey);
  const defaults = api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 1, entries: [] }));
  assert.deepEqual(defaults.hiddenEvents, []);
  assert.equal(api.SATELLITE_TRANSIT_SAVED_MAX_SINGLE_ENTRIES, 40);
  assert.equal(api.SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS, 200);
  assert.equal(api.SATELLITE_TRANSIT_EVENT_MATCH_WINDOW_SEC, 600);

  const many = [];
  for (let i = 0; i < 25; i++) many.push(entry({ id: 'normal-' + i, name: 'N' + i, updatedAt: 1000 + i }));
  for (let i = 0; i < 45; i++) {
    many.push(api.buildSatelliteTransitSingleEntry(
      transitItem({ id: 'single-item-' + i, maxJd: item.maxJd + i, jd: item.jd + i }),
      OBSERVER, 'S' + i, 5000 + i));
  }
  const capped = api.sortAndCapSatelliteTransitSavedEntries(many);
  const normalCount = capped.filter((e) => e.singleEvent !== true).length;
  const singleCount = capped.filter((e) => e.singleEvent === true).length;
  assert.equal(normalCount, api.SATELLITE_TRANSIT_SAVED_MAX_ENTRIES);
  assert.equal(singleCount, api.SATELLITE_TRANSIT_SAVED_MAX_SINGLE_ENTRIES);
  const parsedCapped = api.parseSavedSatelliteTransitFile(JSON.stringify({ schemaVersion: 1, entries: many }));
  assert.equal(parsedCapped.entries.filter((e) => e.singleEvent === true).length, 40);
  assert.equal(parsedCapped.entries.filter((e) => e.singleEvent !== true).length, 20);
});

test('single-event toggle wiring, store guards and shared detail actions are present', () => {
  const controller = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const savedStore = read('harmonyos/ets-source/state/SatelliteTransitSavedStore.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const model = read('harmonyos/ets-source/common/derive/occultationDetailModel.ets');
  const detailPage = read('harmonyos/ets-source/panels/astro/OccultationDetailPage.ets');
  const wrappers = read('harmonyos/ets-source/panels/astro/features/AstroSatelliteTransits.ets');
  const astroPanel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
  const calendarPanel = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');

  assert.match(controller, /eventInCalendar\(item: SatelliteTransitItem\)/);
  assert.match(controller, /toggleEventInCalendar\(item: SatelliteTransitItem\)/);
  assert.match(controller, /buildSatelliteTransitSingleEntry\(/);
  assert.match(controller, /applyEventCalendarState\(item, true, entry\)/);
  assert.match(controller, /applyEventCalendarState\(item, false\)/);
  assert.match(controller, /isSatelliteTransitSingleEventEntry\(entry\)\) continue/);
  assert.match(controller, /upsertEntry\(entry, entry\.result\.items\)/);
  assert.match(savedStore, /hiddenEvents: Array<SatelliteTransitHiddenEvent>/);
  assert.match(savedStore, /applyEventCalendarState\(/);
  assert.match(savedStore, /hideEvent\(item: SatelliteTransitItem\)/);
  assert.match(savedStore, /unhideEvent\(item: SatelliteTransitItem\)/);
  assert.match(savedStore, /reinstateItems\?: Array<SatelliteTransitItem>/);
  assert.match(host, /savedTransitHiddenEvents:/);
  assert.match(host, /this\.satelliteTransitSavedStore\.hiddenEvents\)/);
  assert.match(host, /toggleSatelliteTransitEventInCalendar/);
  assert.match(host, /toggleOccultationForecastEventInCalendar/);
  assert.match(panel, /toggleSatelliteTransitEventInCalendar\(item\)/);
  assert.match(panel, /options\.calendarImport = calendarImport/);
  assert.match(panel, /satelliteStore\.savedMessage/);
  assert.match(model, /OccultationDetailCalendarImportOptions/);
  assert.match(model, /导入本条到天象日历/);
  assert.match(model, /从天象日历移除/);
  assert.match(model, /if \(calendarImport !== undefined\)/);
  assert.match(model, /occultation-forecast-calendar-toggle/);
  assert.match(detailPage, /spec\.id\}:\$\{spec\.label\}/);
  assert.match(wrappers, /observerPlanet: string = 'Earth'/);
  assert.match(astroPanel, /toggleSatelliteTransitEventInCalendar:./);
  assert.match(calendarPanel, /occultationDetailModelFromSatellite\(satItem, this\.language, options\)/);
  assert.doesNotMatch(calendarPanel, /options\.calendarImport/);
});

test('Phase 1 controller, saved store, host, UI and local notification wiring is complete', () => {
  const controller = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const savedStore = read('harmonyos/ets-source/state/SatelliteTransitSavedStore.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const card = read('harmonyos/ets-source/panels/satellite/SatellitePassAlertCard.ets');
  const calendarPanel = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');
  const calendarCtl = read('harmonyos/ets-source/capability/AstronomyCalendarController.ets');
  const feed = read('harmonyos/ets-source/capability/AstronomySubscriptionFeed.ets');
  const notificationCtl = read('harmonyos/ets-source/capability/NotificationController.ets');
  const modal = read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets');
  const mapVisual = read('harmonyos/ets-source/panels/calendar/CalendarEventVisuals.ets');
  const eclipseFeature = read('harmonyos/ets-source/panels/astro/features/AstroEclipseTransit.ets');

  // Controller: exact site/time recompute, saved management and process-alive auto sync.
  assert.match(controller, /constructor\(port: CommandPort, store: SatelliteTransitStore, savedStore: SatelliteTransitSavedStore,/);
  assert.match(controller, /saveAndImportToCalendar\(name\?: string\)/);
  assert.match(controller, /scheduleAutoSync\(/);
  assert.match(controller, /AUTO_SYNC_DEBOUNCE_MS: number = 1000/);
  assert.match(controller, /handleCatalogUpdated\(\)/);
  assert.match(controller, /autoSyncInFlight/);
  assert.match(controller, /generation !== this\.autoSyncGeneration/);
  assert.match(controller, /recordAutoSyncFailure/);
  assert.match(controller, /copy\.result\.lastAttemptError = message/);
  assert.match(controller, /recomputeSavedEntry\(entryId: string\)/);
  assert.match(controller, /jumpToSavedTransit\(eventId: string/);
  assert.match(controller, /occultationViewForSavedTransit/);
  assert.match(controller, /notifySavedTransitChanged/);
  assert.match(controller, /setSavedEntryInCalendar/);
  assert.match(controller, /setSavedEntryAutoUpdate/);
  assert.match(controller, /removeSavedEntry/);
  assert.match(controller, /computeSatelliteTransitLocal[\s\S]{0,400}applyFreshLocalToItem/);
  assert.match(controller, /cloneSatelliteTransitItem/);

  // Saved store: atomic temp+rename JSON and validation through the pure parser.
  assert.match(savedStore, /SATELLITE_TRANSIT_SAVED_FILE_NAME/);
  assert.match(savedStore, /const tmpPath = this\.filePath \+ '\.tmp'/);
  assert.match(savedStore, /fileIo\.renameSync\(tmpPath, this\.filePath\)/);
  assert.match(savedStore, /parseSavedSatelliteTransitFile\(text\)/);
  assert.match(savedStore, /@Observed/);
  assert.doesNotMatch(savedStore, /@kit\.ArkUI|import .*CommandPort|setTimeout\(|setInterval\(/);

  // Host triggers: engine-ready, foreground, observer, catalog update, saved changes.
  assert.match(host, /scheduleAutoSync\('engine-ready'/);
  assert.match(host, /scheduleAutoSync\('foreground'/);
  assert.match(host, /scheduleAutoSync\('observer'/);
  assert.match(host, /handleCatalogUpdated\(\)/);
  assert.match(host, /onSatelliteTransitSavedChanged/);
  assert.match(host, /savedTransitEntries:/);
  assert.match(host, /localTransitEvents:/);
  assert.match(host, /pickUpcomingSatelliteAlert\(/);
  assert.match(host, /jumpToSavedTransit\(/);
  assert.match(host, /handleSatelliteTransitLanding:/);
  assert.match(host, /satelliteTransitSavedAction/);
  assert.match(host, /satelliteTransitSavedAutoSyncEnabled/);
  assert.match(host, /saveSatelliteTransitToCalendar/);
  assert.match(host, /recomputeSatelliteTransitSaved/);

  // Panel UI: save/import, auto sync toggle, entry include/autoUpdate/recompute/delete.
  assert.match(read('harmonyos/ets-source/common/derive/occultationDetailModel.ets'), /occultation-satellite-save-calendar/);
  assert.match(panel, /OccultationDetailPage\(\{/);
  assert.match(panel, /id\('occultation-saved-auto-sync'\)/);
  assert.match(panel, /id\('occultation-saved-include-' \+ entry\.id\)/);
  assert.match(panel, /id\('occultation-saved-auto-update-' \+ entry\.id\)/);
  assert.match(panel, /id\('occultation-saved-recompute-' \+ entry\.id\)/);
  assert.match(panel, /id\('occultation-saved-remove-' \+ entry\.id\)/);
  assert.match(panel, /toggleSatelliteTransitEventInCalendar/);
  assert.match(panel, /satelliteTransitEventIncludedInCalendar/);
  // Detail mounts directly; auto-sync revision updates must not rebuild the page
  // and close an open detail map modal (`bindContentCover`).
  assert.match(panel, /this\.satelliteDetailView\(this\.selectedSatellite\(\) as SatelliteTransitItem\)/);
  assert.doesNotMatch(panel, /satelliteDetailKeys/);
  assert.match(panel, /satelliteTransitSavedAction\('autoSync', '', isOn\)/);
  assert.match(panel, /savedTransitStatusText\(\)/);

  // Calendar overlay, card/detail, filter, landing and local subscription integration.
  assert.match(calendarCtl, /calendarEventsFromSavedSatelliteTransits/);
  assert.match(calendarCtl, /refreshSavedTransitOverlay\(\)/);
  assert.match(calendarCtl, /savedTransitEntries/);
  assert.match(calendarCtl, /已导入 \$\{transitCount\} 条卫星凌掩/);
  assert.match(calendarPanel, /satelliteTransitCard\(/);
  assert.match(calendarPanel, /satelliteTransitDetailBlock\(/);
  assert.match(calendarPanel, /isSatelliteTransitKind\(event\.kind\)/);
  assert.match(card, /private isTransit\(\): boolean/);
  assert.match(card, /transitCategoryBadge/);
  assert.match(card, /certified solar filters/);
  assert.match(card, /查看星图/);
  assert.match(feed, /localTransitEvents\?\(fromMs: number, untilMs: number\)/);
  assert.match(feed, /this\.hooks\.localTransitEvents\(from, until\)/);
  assert.match(feed, /appendLocalTransitEvents/);
  assert.match(feed, /satCatalogId: id/);
  assert.match(notificationCtl, /isSatelliteTransitKind\(event\.kind\) \? 'sky' : event\.panel/);
  assert.match(calendarPanel, /mapDialog: this\.mapDialog/);
  assert.match(mapVisual, /mapDialog: this\.mapDialog/);
  assert.match(eclipseFeature, /mapDialog: this\.mapDialog/);
  assert.match(modal, /@Prop mapDialog: MapDialogLayout = defaultMapDialogLayout\(\)/);
  assert.match(modal, /private isDialogMode\(\): boolean/);
  assert.match(modal, /mapDialog\.panelWidth/);
  assert.match(modal, /mapDialog\.panelHeight/);
  assert.match(modal, /mapDialog\.panelLeft/);
  assert.match(modal, /mapDialog\.panelTop/);
  assert.match(modal, /id\('event-map-dialog-window'\)/);
  assert.match(modal, /if \(this\.isDialogMode\(\)\) \{\s*\/\/[^\n]*\n\s*this\.isWideLayout = false/);
  assert.match(modal, /mapChromeSafeInset\(inset, this\.isDialogMode\(\)\)/);
  assert.match(modal, /mapChromePadding\(topInset, bottomInset, this\.isDialogMode\(\), this\.isWideLayout/);
});
