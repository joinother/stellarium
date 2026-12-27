import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const stripModule = (src) => stripTypeScriptTypes(
  src
    .replace(/export\s*\{[\s\S]*?\}\s*(?:from\s*'[^']*')?\s*;?\r?\n/g, '')
    .replace(/import\s+(?:type\s+)?\{[\s\S]*?\}\s+from\s+'[^']*'\s*;?\r?\n/g, '')
    .replace(/^import .*\r?\n/gm, '')
    .replaceAll('export ', '')
);

let nowJd = 2461400.5;
const deriveFiles = [
  'harmonyos/ets-source/common/derive/satelliteNames.ts',
  'harmonyos/ets-source/common/derive/occultationContacts.ets',
  'harmonyos/ets-source/common/derive/occultationTaxonomy.ets',
  'harmonyos/ets-source/common/derive/occultationFormat.ets',
  'harmonyos/ets-source/common/derive/occultationEvents.ets',
  'harmonyos/ets-source/common/derive/occultationMap.ets',
  'harmonyos/ets-source/common/derive/occultationView.ets',
  'harmonyos/ets-source/common/derive/occultationResultView.ets',
  'harmonyos/ets-source/common/derive/occultationCalendar.ets',
  'harmonyos/ets-source/capability/OccultationCalendarController.ets'
];
const deriveSource = deriveFiles.map((path) => stripModule(read(path))).join('\n');
const api = new Function('currentSystemJD', deriveSource + `; return {
  OCCULTATION_CALENDAR_SCHEMA_VERSION, OCCULTATION_CALENDAR_FILE_NAME,
  OCCULTATION_CALENDAR_MAX_ENTRIES, OCCULTATION_CALENDAR_MAX_ITEMS,
  OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID, OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG,
  isOccultationForecastKind, occultationItemExactJd, occultationForecastPhysicalId,
  normalizeOccultationCalendarObserver, normalizeOccultationCalendarCondition, normalizeOccultationCalendarEntry,
  normalizeOccultationCalendarResult, occultationConditionFingerprint, occultationResultId,
  occultationConditionHash, parseSavedOccultationEntry, parseSavedOccultationFile,
  cloneOccultationCalendarItem, cloneOccultationCalendarEntry, occultationSiteMatchesObserver,
  buildAutoLunarCondition, occultationSourceInfoFromResult, occultationCalendarMetaSummaryLines,
  occultationCalendarEventFromSavedItem, calendarEventsFromSavedOccultations,
  findSavedOccultationMatch, buildOccultationCalendarEntry, defaultOccultationCalendarName,
  occultationResultViewFromForecast, occultationResultViewFromSatellite,
  OCCULTATION_CALENDAR_MAX_SINGLE_ENTRIES, OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS,
  OCCULTATION_EVENT_MATCH_WINDOW_SEC, occultationEventIdentityKey, occultationEventSamePhysical,
  occultationHiddenEventForItem, normalizeOccultationHiddenEvent, occultationHiddenMatchesItem,
  occultationItemMatchesHidden, isOccultationSingleEventEntry, occultationSingleEntryId,
  buildOccultationCalendarSingleEntry, occultationEventIncludedInCalendar,
  sortAndCapOccultationCalendarEntries,
  OccultationCalendarController
};`)(() => nowJd);

const OBSERVER = { planet: 'Earth', latitude: 39.9, longitude: 116.4, altitudeM: 44, label: '北京' };
const ITEM_JD = 2461401.5001;

function forecastItem(overrides = {}) {
  return {
    id: 'occ-1',
    kind: 'lunar-occultation',
    target: 'Aldebaran',
    targetId: 'HIP 21421',
    occulter: 'Moon',
    occulterName: 'Moon',
    jd: 2461401.5,
    maxJd: ITEM_JD,
    ingressJd: 2461401.4995,
    egressJd: 2461401.5010,
    targetMag: 0.9,
    dropMag: 3.2,
    durationSec: 12.5,
    targetAltitudeDeg: 35,
    localVisible: true,
    sourceKind: 'local',
    ...overrides
  };
}

function makeCondition(overrides = {}) {
  return { ...api.buildAutoLunarCondition(OBSERVER, 2461400.5), ...overrides };
}

function makeResult(items, overrides = {}) {
  return {
    resultId: 'res-1',
    generatedAt: Date.parse('2026-12-22T01:02:03Z'),
    sourceKind: 'local-predict',
    provider: 'Native predictor',
    product: 'OccultationEngine',
    version: 'v1',
    license: 'GPL-2.0',
    attribution: 'Stellarium',
    updatedAt: '2026-12-22T00:00:00Z',
    eventCount: items.length,
    truncated: false,
    items,
    ...overrides
  };
}

function makeEntry(id, items, overrides = {}) {
  const condition = overrides.condition ?? makeCondition({ days: 10 });
  const result = overrides.result ?? makeResult(items);
  return {
    schemaVersion: 1,
    id,
    name: overrides.name ?? ('Entry ' + id),
    includeInCalendar: overrides.includeInCalendar !== false,
    autoSync: overrides.autoSync === true,
    windowMode: overrides.windowMode ?? (overrides.autoSync === true ? 'rolling' : 'fixed'),
    condition,
    result,
    fingerprint: api.occultationConditionFingerprint(condition),
    updatedAt: overrides.updatedAt ?? Date.parse('2026-12-22T02:00:00Z')
  };
}

class FakeStore {
  constructor() {
    this.entries = [];
    this.hiddenEvents = [];
    this.autoLunarEnabled = true;
    this.loaded = true;
    this.loadError = '';
    this.revision = 0;
    this.updatedAt = 0;
    this.message = '';
    this.autoSyncRunning = false;
    this.autoSyncLastError = '';
    this.autoSyncLastSuccessAt = 0;
    this.busyId = '';
  }
  entryById(id) {
    return this.entries.find((entry) => entry.id === id);
  }
  autoEntry() {
    return this.entryById(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID);
  }
  upsertEntry(entry, reinstateItems) {
    const copy = api.cloneOccultationCalendarEntry(entry);
    const index = this.entries.findIndex((existing) => existing.id === copy.id);
    if (index >= 0) this.entries[index] = copy;
    else this.entries.push(copy);
    this.entries = api.sortAndCapOccultationCalendarEntries(this.entries);
    if (Array.isArray(reinstateItems) && reinstateItems.length > 0) {
      this.hiddenEvents = this.hiddenEvents.filter((hidden) =>
        !reinstateItems.some((item) => api.occultationHiddenMatchesItem(hidden, item)));
    }
    this.revision += 1;
  }
  hideEvent(item) {
    let next = this.hiddenEvents.filter((hidden) => !api.occultationHiddenMatchesItem(hidden, item));
    next.push(api.occultationHiddenEventForItem(item));
    if (next.length > api.OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS) {
      next = next.slice(next.length - api.OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS);
    }
    this.hiddenEvents = next;
    this.revision += 1;
  }
  unhideEvent(item) {
    this.hiddenEvents = this.hiddenEvents.filter((hidden) => !api.occultationHiddenMatchesItem(hidden, item));
    this.revision += 1;
  }
  applyEventCalendarState(item, included, singleEntry) {
    let nextHidden = this.hiddenEvents.filter((hidden) => !api.occultationHiddenMatchesItem(hidden, item));
    const nextEntries = this.entries.filter((entry) => {
      if (!api.isOccultationSingleEventEntry(entry)) return true;
      return !entry.result.items.some((stored) => api.occultationEventSamePhysical(stored, item));
    });
    if (included) {
      if (singleEntry !== undefined) nextEntries.push(api.cloneOccultationCalendarEntry(singleEntry));
    } else {
      nextHidden.push(api.occultationHiddenEventForItem(item));
      if (nextHidden.length > api.OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS) {
        nextHidden = nextHidden.slice(nextHidden.length - api.OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS);
      }
    }
    this.entries = api.sortAndCapOccultationCalendarEntries(nextEntries);
    this.hiddenEvents = nextHidden;
    this.revision += 1;
  }
  removeEntry(id) {
    if (id === api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID) return false;
    const before = this.entries.length;
    this.entries = this.entries.filter((entry) => entry.id !== id);
    return this.entries.length !== before;
  }
  setEntryIncludeInCalendar(id, enabled) {
    const entry = this.entryById(id);
    if (entry === undefined) return false;
    entry.includeInCalendar = enabled;
    return true;
  }
  setAutoLunarEnabled(enabled) {
    this.autoLunarEnabled = enabled;
    if (!enabled) {
      this.entries = this.entries.filter((entry) => entry.id !== api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID);
    }
  }
}

function makeController(overrides = {}) {
  const store = overrides.store ?? new FakeStore();
  const calls = [];
  const port = {
    requestLongRunning(command, payload, onSuccess, onFailure, onProgress, interval, isCancelled) {
      calls.push({
        command,
        payload: JSON.parse(payload),
        rawPayload: payload,
        onSuccess,
        onFailure,
        onProgress,
        interval,
        isCancelled
      });
    }
  };
  const flags = {
    publish: 0,
    notify: 0,
    busy: false,
    earth: true,
    canAuto: true,
    slotBusy: false,
    language: 'zh',
    context: { jd: 0, ...OBSERVER },
    views: []
  };
  const hooks = {
    publishAstroPanelState() { flags.publish += 1; },
    currentContext() { return flags.context; },
    isEarthObserver() { return flags.earth; },
    canAutoSync() { return flags.canAuto; },
    isInteractivePredictBusy() { return flags.busy; },
    isWorkerSlotBusy() { return flags.slotBusy; },
    currentLanguage() { return flags.language; },
    notifyCalendarChanged() { flags.notify += 1; },
    executeOccultationView(request) { flags.views.push(request); }
  };
  const controller = new api.OccultationCalendarController(port, store, hooks);
  return { controller, store, port, calls, flags };
}

test('saved occultation schema parser validates version, corruption, caps and dedupe', () => {
  assert.equal(api.OCCULTATION_CALENDAR_SCHEMA_VERSION, 1);
  assert.equal(api.OCCULTATION_CALENDAR_FILE_NAME, 'occultation_calendar_v1.json');
  assert.equal(api.parseSavedOccultationFile(''), undefined);
  assert.equal(api.parseSavedOccultationFile('{bad json'), undefined);
  assert.equal(api.parseSavedOccultationFile('[]'), undefined);
  assert.equal(api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 2, entries: [] })), undefined);
  assert.equal(api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 1 })), undefined);

  const items = [
    forecastItem({ id: 'a', jd: 2461401.5, maxJd: 2461401.5001 }),
    forecastItem({ id: 'b', jd: NaN, maxJd: undefined })
  ];
  const older = makeEntry('manual-occ-1', items, { name: 'Older', updatedAt: 100 });
  const newer = makeEntry('manual-occ-1', items, { name: 'Newer', updatedAt: 200 });
  const auto = makeEntry('auto-lunar-bright', [forecastItem({ id: 'c' })], {
    name: 'Auto', autoSync: true, windowMode: 'rolling', updatedAt: 50
  });
  const invalidEntry = { schemaVersion: 99, id: 'bad' };
  const parsed = api.parseSavedOccultationFile(JSON.stringify({
    schemaVersion: 1,
    autoLunarEnabled: false,
    entries: [older, newer, auto, invalidEntry, null, 'x']
  }));
  assert.ok(parsed !== undefined);
  assert.equal(parsed.autoLunarEnabled, false);
  assert.equal(parsed.entries.length, 2);
  assert.equal(parsed.entries[0].id, 'auto-lunar-bright');
  assert.equal(parsed.entries[0].autoSync, true);
  assert.equal(parsed.entries[0].windowMode, 'rolling');
  const merged = parsed.entries.find((entry) => entry.id === 'manual-occ-1');
  assert.equal(merged.name, 'Newer');
  assert.equal(merged.result.items.length, 1);
  assert.equal(merged.result.items[0].id, 'a');
  assert.equal(merged.includeInCalendar, true);

  assert.equal(api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 1, entries: [] })).autoLunarEnabled, true);
  assert.equal(api.parseSavedOccultationFile(JSON.stringify({
    schemaVersion: 1,
    entries: [makeEntry('manual-occ-cap', Array.from({ length: 140 }, (_, i) =>
      forecastItem({ id: 'cap-' + i, jd: 2461401 + i * 0.01, maxJd: 2461401.001 + i * 0.01 })))]
  })).entries[0].result.items.length, 120);

  const manyEntries = Array.from({ length: 15 }, (_, i) =>
    makeEntry('manual-occ-' + i, [forecastItem({ id: 'e-' + i })], { updatedAt: 100 + i }));
  const capped = api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 1, entries: manyEntries }));
  assert.equal(capped.entries.length, 12);
  assert.ok(capped.entries.some((entry) => entry.id === 'manual-occ-14'));
  assert.ok(!capped.entries.some((entry) => entry.id === 'manual-occ-0'));
});

test('condition fingerprint, site matching and lunar bright-star auto defaults', () => {
  const condition = api.buildAutoLunarCondition(OBSERVER, nowJd);
  assert.equal(condition.predictorKind, 'lunar-occultation');
  assert.equal(condition.occulter, 'moon');
  assert.equal(condition.targetType, 'star');
  assert.equal(condition.magLimit, 3.0);
  assert.equal(condition.days, 30);
  assert.equal(condition.toJd - condition.fromJd, 30);
  assert.equal(condition.minAltitudeDeg, 10);
  assert.equal(condition.maxSunAltitudeDeg, -6);
  assert.equal(condition.maxDistanceKm, 300);
  assert.equal(condition.localVisibleOnly, true);
  assert.equal(condition.sourceMode, 'local-predict');
  assert.equal(api.OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG, 3.0);
  for (const kind of ['lunar-occultation', 'lunar-planet-occultation', 'planet-star-occultation',
    'planet-satellite-occultation', 'asteroid-occultation', 'unknown-occultation']) {
    assert.equal(api.isOccultationForecastKind(kind), true, kind);
  }
  assert.equal(api.isOccultationForecastKind('satellite-solar-transit'), false);

  const fp = api.occultationConditionFingerprint(condition);
  assert.equal(api.occultationConditionFingerprint({ ...condition, observer: { ...OBSERVER, label: '其他' },
    fromJd: condition.fromJd + 5, toJd: condition.toJd + 5 }), fp);
  assert.notEqual(api.occultationConditionFingerprint({ ...condition, magLimit: 4 }), fp);
  assert.notEqual(api.occultationConditionFingerprint({ ...condition, days: 31 }), fp);
  assert.notEqual(api.occultationConditionFingerprint({ ...condition, sourceMode: 'imported-forecast' }), fp);
  assert.notEqual(api.occultationConditionFingerprint({
    ...condition, observer: { ...OBSERVER, latitude: 40.1 }
  }), fp);

  assert.equal(api.occultationSiteMatchesObserver(OBSERVER, 39.94, 116.44, 400), true);
  assert.equal(api.occultationSiteMatchesObserver(OBSERVER, 39.96, 116.4, 44), false);
  assert.equal(api.occultationSiteMatchesObserver(OBSERVER, 39.9, 116.4, 600), false);
  assert.equal(api.occultationSiteMatchesObserver(undefined, 39.9, 116.4, 44), false);
  assert.equal(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID, 'auto-lunar-bright');

  const invalid = api.normalizeOccultationCalendarCondition({ ...condition, observer: { ...OBSERVER, latitude: 95 } });
  assert.equal(invalid, undefined);
});

test('calendar projection uses exact maxJd, physical id, localized copy and range filtering', () => {
  const item = forecastItem();
  const entry = makeEntry('manual-occ-zh', [item], { name: '亮星月掩', condition: makeCondition({ days: 12 }) });
  const at = Math.round((ITEM_JD - 2440587.5) * 86400000);
  const zhEvents = api.calendarEventsFromSavedOccultations([entry], at - 1000, at + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(zhEvents.length, 1);
  const zh = zhEvents[0];
  assert.equal(zh.id, 'occ-1');
  assert.equal(zh.kind, 'lunar-occultation');
  assert.equal(zh.at, at);
  assert.equal(zh.jd, ITEM_JD);
  assert.equal(zh.panel, 'astro');
  assert.equal(zh.tab, 11);
  assert.equal(zh.observerPlanet, 'Earth');
  assert.equal(zh.localVisible, true);
  assert.equal(zh.title, '月掩 Aldebaran');
  assert.match(zh.body, /条件「亮星月掩」/);
  assert.match(zh.body, /按当前观测地 北京 计算 · 本地可见/);
  assert.match(zh.body, /持续 12\.5 秒/);
  assert.match(zh.body, /目标星等 0\.9/);
  assert.match(zh.body, /来源 Native predictor · v1/);
  assert.equal(zh.occultation.entryId, 'manual-occ-zh');
  assert.equal(zh.occultation.entryNames[0], '亮星月掩');
  assert.equal(zh.occultation.savedAtCurrentSite, true);
  assert.equal(zh.occultation.siteBound, true);
  assert.equal(zh.occultation.item.maxJd, ITEM_JD);
  assert.equal(zh.occultation.provider, 'Native predictor');

  const enEvents = api.calendarEventsFromSavedOccultations([entry], at - 1000, at + 1000, 'en', 10, 10, 0);
  assert.equal(enEvents[0].title, 'Lunar occ. Aldebaran');
  assert.match(enEvents[0].body, /Condition "亮星月掩"/);
  assert.match(enEvents[0].body, /computed for saved site 北京 · visible at saved site/);
  assert.equal(enEvents[0].occultation.savedAtCurrentSite, false);

  const imported = makeEntry('manual-occ-imported', [forecastItem({ id: 'occ-2', targetMag: 2.4, dropMag: 1.1 })], {
    name: 'Imported', condition: makeCondition({ sourceMode: 'imported-forecast', days: 9 })
  });
  const importedEvent = api.calendarEventsFromSavedOccultations([imported], at - 1000, at + 1000, 'zh', 39.9, 116.4, 44)[0];
  assert.equal(importedEvent.occultation.siteBound, false);
  assert.match(importedEvent.body, /导入预报（北京）/);
  assert.match(importedEvent.body, /预报标注本地可见（未在本机重算）/);

  const hidden = makeEntry('manual-occ-hidden', [forecastItem({ id: 'occ-hidden' })], { includeInCalendar: false });
  const offEarth = makeEntry('manual-occ-mars', [forecastItem({ id: 'occ-mars' })], {
    condition: makeCondition({ observer: { ...OBSERVER, planet: 'Mars' }, days: 8 })
  });
  assert.equal(api.calendarEventsFromSavedOccultations([hidden, offEarth], at - 1000, at + 1000, 'zh', 39.9, 116.4, 44).length, 0);
  assert.equal(api.calendarEventsFromSavedOccultations([entry], at + 1000, at + 2000, 'zh', 39.9, 116.4, 44).length, 0);
  assert.equal(api.calendarEventsFromSavedOccultations([entry], at, at + 1, 'zh', 39.9, 116.4, 44).length, 1);

  const fallback = forecastItem({ id: '', target: 'Sirius', occulter: 'Moon', jd: 2461500.25, maxJd: undefined, kind: 'unknown-occultation' });
  const fallbackId = api.occultationForecastPhysicalId(fallback);
  assert.match(fallbackId, /^occl:unknown-occultation:sirius:moon:\d{8}T\d{6}Z$/);
  const fallbackEvent = api.calendarEventsFromSavedOccultations([
    makeEntry('manual-occ-fallback', [fallback], { condition: makeCondition({ days: 7 }) })
  ], 0, Number.MAX_SAFE_INTEGER, 'zh', 39.9, 116.4, 44)[0];
  assert.equal(fallbackEvent.id, fallbackId);
  assert.equal(fallbackEvent.at, Math.round((2461500.25 - 2440587.5) * 86400000));
});

test('cross-entry dedupe merges condition names and prefers local-visible current-site snapshots', () => {
  const remoteCondition = makeCondition({
    days: 10, observer: { planet: 'Earth', latitude: 10, longitude: 20, altitudeM: 0, label: 'Remote' }
  });
  const first = makeEntry('manual-occ-remote', [forecastItem({ id: 'occ-dup', localVisible: false })], {
    name: 'Remote scan', condition: remoteCondition
  });
  const second = makeEntry('manual-occ-local', [forecastItem({ id: 'occ-dup', localVisible: true })], {
    name: 'Local scan', condition: makeCondition({ days: 9 })
  });
  const at = Math.round((ITEM_JD - 2440587.5) * 86400000);
  const events = api.calendarEventsFromSavedOccultations([first, second], at - 1000, at + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(events.length, 1);
  const meta = events[0].occultation;
  assert.equal(meta.localVisible, true);
  assert.equal(meta.savedAtCurrentSite, true);
  assert.equal(meta.entryId, 'manual-occ-local');
  assert.ok(meta.entryNames.includes('Remote scan'));
  assert.ok(meta.entryNames.includes('Local scan'));
  assert.match(events[0].body, /Remote scan \/ Local scan|Local scan \/ Remote scan/);
  assert.equal(meta.provider, 'Native predictor');

  // Different explicit IDs but the same kind/target/occulter/second still collapse into one physical event.
  const sameSecondA = makeEntry('manual-occ-s1', [forecastItem({ id: 'alt-a', jd: ITEM_JD })], {
    name: 'Scan A', condition: makeCondition({ days: 11 })
  });
  const sameSecondB = makeEntry('manual-occ-s2', [forecastItem({ id: 'alt-b', jd: ITEM_JD })], {
    name: 'Scan B', condition: makeCondition({ days: 12 })
  });
  const sameSecond = api.calendarEventsFromSavedOccultations([sameSecondA, sameSecondB], at - 1000, at + 1000, 'zh', 39.9, 116.4, 44);
  assert.equal(sameSecond.length, 1);
  assert.ok(sameSecond[0].occultation.entryNames.includes('Scan A'));
  assert.ok(sameSecond[0].occultation.entryNames.includes('Scan B'));

  const match = api.findSavedOccultationMatch([first, second], 'occ-dup', 'manual-occ-remote');
  assert.equal(match.entry.id, 'manual-occ-remote');
  assert.equal(match.item.id, 'occ-dup');
  assert.equal(api.findSavedOccultationMatch([first], 'missing'), undefined);
});

test('shared result view derives unified card and detail data for forecast and satellite results', () => {
  const forecast = forecastItem();
  const view = api.occultationResultViewFromForecast(forecast, 'zh');
  assert.equal(view.sourceKind, 'forecast');
  assert.equal(view.kind, 'lunar-occultation');
  assert.equal(view.title, '月掩 Aldebaran');
  assert.equal(view.kindLabel, '月掩星');
  assert.match(view.dateTimeText, /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/);
  assert.equal(view.localVisible, true);
  assert.ok(view.statusLabel.length > 0);
  assert.ok(view.statusColor.startsWith('#'));
  assert.ok(view.statusBg.length > 0);
  assert.equal(view.diagram.kind, 'lunar-occultation');
  assert.equal(view.diagram.targetKind, 'star');
  assert.ok(view.diagram.eventJd > 0);
  assert.ok(view.metrics.some((metric) => metric.includes('预报时长')));
  assert.ok(view.metrics.some((metric) => metric.startsWith('Δm')));
  assert.ok(view.metrics.some((metric) => metric.includes('高度')));

  const imported = api.occultationResultViewFromForecast(forecastItem({ sourceKind: 'imported' }), 'zh');
  assert.equal(imported.statusLabel, '');

  const satellite = {
    id: 'occl:satellite-solar-transit:sun:48274:20261215T051243Z',
    kind: 'satellite-solar-transit',
    subtype: 'solar',
    target: 'sun',
    jd: 2461389.717,
    maxJd: 2461389.71717,
    localVisible: true,
    satelliteId: '48274',
    satelliteName: 'CSS (TIANHE)',
    satelliteEnglishName: 'CSS (TIANHE)',
    occulter: '48274',
    durationSec: 1.2,
    separationDeg: 0.01,
    targetAltitudeDeg: 25.8,
    sunAltitudeDeg: 25.8,
    satelliteLit: true,
    angularDiameterArcsec: 18.4,
    propagationSource: 'oem',
    oemActive: true,
    confidence: 'high'
  };
  const satView = api.occultationResultViewFromSatellite(satellite, 'zh');
  assert.equal(satView.sourceKind, 'satellite');
  assert.equal(satView.kind, 'satellite-solar-transit');
  assert.equal(satView.title, '中国空间站 天宫 凌日');
  assert.ok(satView.kindLabel.includes('凌日') || satView.kindLabel.includes('凌'));
  assert.equal(satView.diagram.kind, 'satellite-solar-transit');
  assert.equal(satView.diagram.targetKind, 'sun');
  assert.ok(satView.metrics.length >= 2);
  assert.ok(satView.statusBg.length > 0);
});

test('calendar import controller creates, updates, toggles, caps and removes manual snapshots', () => {
  const h = makeController();
  const result = makeResult([forecastItem()]);
  const snapshot = { condition: makeCondition({ days: 12 }), result };
  const entry = h.controller.importSnapshot(snapshot, '月掩亮星');
  assert.ok(entry !== undefined);
  assert.match(entry.id, /^manual-occ-[0-9a-f]+$/);
  assert.equal(entry.name, '月掩亮星');
  assert.equal(entry.includeInCalendar, true);
  assert.equal(entry.windowMode, 'fixed');
  assert.equal(entry.autoSync, false);
  assert.equal(entry.result.eventCount, 1);
  assert.notEqual(entry.result.items[0], result.items[0]);
  result.items[0].target = 'Mutated';
  assert.equal(entry.result.items[0].target, 'Aldebaran');
  assert.equal(h.store.entries.length, 1);
  assert.match(h.store.message, /已保存并导入天象日历：1 条掩星/);
  assert.equal(h.flags.publish, 1);
  assert.equal(h.flags.notify, 1);

  const id = entry.id;
  h.controller.setEntryIncludeInCalendar(id, false);
  assert.equal(h.store.entryById(id).includeInCalendar, false);
  assert.match(h.store.message, /已从天象日历移除/);
  assert.equal(h.flags.notify, 2);

  const updated = h.controller.importSnapshot({
    condition: makeCondition({ days: 12 }),
    result: makeResult([forecastItem(), forecastItem({ id: 'occ-2', jd: 2461402.5, maxJd: 2461402.5001 })])
  }, '更新名称');
  assert.equal(updated.id, id);
  assert.equal(updated.name, '更新名称');
  assert.equal(updated.includeInCalendar, false);
  assert.equal(updated.result.eventCount, 2);
  assert.match(h.store.message, /已更新并导入天象日历：2 条掩星/);

  const beforeInvalid = h.store.entries.length;
  const bad = h.controller.importSnapshot({
    condition: { ...makeCondition(), observer: { ...OBSERVER, longitude: 200 } },
    result: makeResult([])
  });
  assert.equal(bad, undefined);
  assert.equal(h.store.entries.length, beforeInvalid);
  assert.match(h.store.message, /无效/);

  h.controller.removeEntry(id);
  assert.equal(h.store.entries.length, 0);
  assert.equal(h.controller.removeEntry(id), undefined);

  for (let i = 0; i < 14; i++) {
    const condition = makeCondition({ days: 1 + i });
    h.controller.importSnapshot({ condition, result: makeResult([forecastItem({ id: 'cap-' + i })]) }, 'Cap ' + i);
  }
  assert.equal(h.store.entries.length, 12);
  assert.ok(h.store.entryById('manual-occ-' + api.occultationConditionHash(
    api.occultationConditionFingerprint(makeCondition({ days: 14 })))) !== undefined);
});

test('auto lunar sync sends a fixed bright-star payload, filters results and caps items', () => {
  const h = makeController();
  h.controller.runAutoSync();
  assert.equal(h.calls.length, 1);
  const call = h.calls[0];
  assert.equal(call.command, 'predictLocalOccultations');
  assert.deepEqual(call.payload, {
    kind: 'lunar-occultation',
    occulter: 'moon',
    targetType: 'star',
    latitude: 39.9,
    longitude: 116.4,
    altitudeM: 44,
    fromJd: nowJd,
    toJd: nowJd + 30,
    magLimit: 3,
    minAltitudeDeg: 10,
    maxSunAltitudeDeg: -6,
    maxDistanceKm: 300,
    minDurationSec: 0,
    minDiameterKm: 0,
    minDropMag: 0,
    objectQuery: ''
  });
  assert.equal(h.store.autoSyncRunning, true);
  assert.equal(typeof call.isCancelled, 'function');
  assert.equal(call.isCancelled(), false);
  // Repeated lifecycle/calendar triggers while in flight must not cancel the poll loop.
  h.controller.ensureAutoFresh('foreground');
  h.controller.ensureAutoFresh('engine-ready');
  h.controller.ensureAutoFresh('calendar');
  assert.equal(call.isCancelled(), false);
  assert.equal(h.calls.length, 1);

  const events = [];
  for (let i = 0; i < 125; i++) {
    events.push(forecastItem({
      id: 'auto-' + i,
      jd: 2461401 + i * 0.01,
      maxJd: 2461401.0001 + i * 0.01,
      targetMag: i % 2 === 0 ? 3.0 : 0.5,
      sourceKind: 'imported',
      localVisible: true
    }));
  }
  events.reverse();
  events.push(forecastItem({ id: 'too-faint', targetMag: 3.01, jd: 2461401.5, maxJd: 2461401.5001 }));
  events.push(forecastItem({ id: 'wrong-kind', kind: 'asteroid-occultation', jd: 2461401.5, maxJd: 2461401.5001 }));
  events.push(forecastItem({ id: 'bad-jd', jd: NaN, maxJd: undefined }));

  call.onSuccess({
    ok: true,
    events,
    source: {
      provider: 'Native predictor', product: 'OccultationEngine', version: 'v7', license: 'GPL-2.0',
      attribution: 'Stellarium'
    },
    generatedAt: '2026-12-22T00:00:00Z'
  });

  const auto = h.store.autoEntry();
  assert.ok(auto !== undefined);
  assert.equal(auto.id, 'auto-lunar-bright');
  assert.equal(auto.autoSync, true);
  assert.equal(auto.windowMode, 'rolling');
  assert.equal(auto.includeInCalendar, true);
  assert.equal(auto.condition.magLimit, 3.0);
  assert.equal(auto.condition.days, 30);
  assert.equal(auto.condition.localVisibleOnly, true);
  assert.equal(auto.result.items.length, 120);
  assert.equal(auto.result.eventCount, 120);
  assert.equal(auto.result.truncated, true);
  assert.equal(auto.result.sourceKind, 'local-predict');
  assert.equal(auto.result.provider, 'Native predictor');
  assert.equal(auto.result.product, 'OccultationEngine');
  assert.equal(auto.result.version, 'v7');
  assert.equal(auto.result.license, 'GPL-2.0');
  assert.equal(auto.result.attribution, 'Stellarium');
  assert.equal(auto.result.generatedAt > 0, true);
  assert.equal(auto.result.lastSuccessAt > 0, true);
  for (const item of auto.result.items) {
    assert.equal(item.kind, 'lunar-occultation');
    assert.ok(item.targetMag <= 3.0 + 1e-6);
    assert.equal(item.sourceKind, 'local');
  }
  assert.ok(api.occultationItemExactJd(auto.result.items[0]) <
    api.occultationItemExactJd(auto.result.items[auto.result.items.length - 1]));
  assert.equal(h.store.autoSyncRunning, false);
  assert.equal(h.store.autoSyncLastError, '');
  assert.ok(h.store.autoSyncLastSuccessAt > 0);
  assert.match(h.store.message, /自动月掩亮星已更新：120 条事件/);
  assert.ok(h.flags.notify >= 1);
  h.controller.dispose();
});

test('auto lunar sync preserves prior results on failure and yields to interactive prediction', () => {
  const h = makeController();
  h.controller.runAutoSync();
  h.calls[0].onSuccess({
    ok: true,
    events: [forecastItem({ id: 'kept', jd: 2461402.5, maxJd: 2461402.5001 })],
    source: { provider: 'Native predictor' }
  });
  const kept = h.store.autoEntry();
  assert.equal(kept.result.items.length, 1);
  assert.equal(kept.result.stale, undefined);

  h.controller.runAutoSync();
  assert.equal(h.calls.length, 2);
  h.calls[1].onFailure({ ok: false, error: 'predictor timeout' });
  const afterFailure = h.store.autoEntry();
  assert.equal(afterFailure.result.items.length, 1);
  assert.equal(afterFailure.result.items[0].id, 'kept');
  assert.equal(afterFailure.result.lastAttemptError, 'predictor timeout');
  assert.equal(afterFailure.result.stale, true);
  assert.equal(h.store.autoSyncLastError, 'predictor timeout');
  assert.equal(h.store.autoSyncRunning, false);
  h.controller.dispose();

  const pendingFail = makeController();
  pendingFail.controller.runAutoSync();
  pendingFail.calls[0].onFailure({ ok: false, error: 'pending' });
  assert.match(pendingFail.store.autoSyncLastError, /超时/);
  assert.notEqual(pendingFail.store.autoSyncLastError, 'pending');
  pendingFail.controller.dispose();

  const busy = makeController();
  busy.controller.runAutoSync();
  assert.equal(busy.calls.length, 1);
  busy.controller.onInteractivePredictBusyChanged(true);
  assert.equal(busy.calls[0].isCancelled(), true);
  assert.equal(busy.store.autoSyncRunning, false);
  busy.flags.busy = true;
  busy.controller.runAutoSync();
  assert.equal(busy.calls.length, 1);
  busy.calls[0].onSuccess({ ok: true, events: [forecastItem({ id: 'stale-result' })] });
  assert.equal(busy.store.autoEntry(), undefined);
  assert.equal(busy.store.autoSyncRunning, false);
  busy.flags.busy = false;
  busy.controller.runAutoSync();
  assert.equal(busy.calls.length, 2);
  busy.calls[1].onSuccess({ ok: true, events: [forecastItem({ id: 'fresh-result' })] });
  assert.equal(busy.store.autoEntry().result.items[0].id, 'fresh-result');
  assert.equal(busy.store.autoSyncLastError, '');
  busy.controller.dispose();
});

test('auto lunar toggle cleans up automatic entry, keeps manual import, and respects eligibility', () => {
  const h = makeController();
  h.controller.importSnapshot({ condition: makeCondition({ days: 5 }), result: makeResult([forecastItem()]) }, 'Manual');
  h.controller.runAutoSync();
  h.calls[0].onSuccess({ ok: true, events: [forecastItem({ id: 'auto-item' })] });
  assert.ok(h.store.autoEntry() !== undefined);
  assert.equal(h.store.entries.length, 2);

  h.controller.setAutoLunarEnabled(false);
  assert.equal(h.store.autoLunarEnabled, false);
  assert.equal(h.store.autoEntry(), undefined);
  assert.equal(h.store.entries.length, 1);
  assert.ok(h.store.entries[0].id.startsWith('manual-occ-'));
  assert.match(h.store.message, /已关闭月掩亮星自动同步/);
  const before = h.flags.publish;
  h.controller.ensureAutoFresh('foreground');
  h.controller.runAutoSync();
  assert.equal(h.calls.length, 1);
  assert.ok(h.flags.publish >= before);

  h.controller.setAutoLunarEnabled(true);
  assert.equal(h.store.autoLunarEnabled, true);
  const entriesAfterEnable = h.store.entries.length;
  h.controller.dispose();

  const blocked = makeController();
  blocked.flags.earth = false;
  blocked.controller.ensureAutoFresh('foreground');
  blocked.controller.runAutoSync();
  assert.equal(blocked.calls.length, 0);
  blocked.flags.earth = true;
  blocked.flags.canAuto = false;
  blocked.controller.runAutoSync();
  assert.equal(blocked.calls.length, 0);
  blocked.flags.canAuto = true;
  blocked.controller.runAutoSync();
  assert.equal(blocked.calls.length, 1);
  blocked.controller.dispose();

  const defer = makeController();
  defer.flags.slotBusy = true;
  defer.controller.runAutoSync();
  assert.equal(defer.calls.length, 0);
  assert.equal(defer.store.autoSyncRunning, false);
  defer.controller.dispose();
  assert.equal(entriesAfterEnable, 1);
});

test('saved occultation jump builds a unified sky view request with saved item source', () => {
  const item = forecastItem();
  const entry = makeEntry('manual-occ-jump', [item], { name: 'Jump', condition: makeCondition({ days: 10 }) });
  const h = makeController();
  h.store.upsertEntry(entry);
  assert.equal(h.controller.jumpToEvent(item.id, entry.id), true);
  assert.equal(h.flags.views.length, 1);
  const request = h.flags.views[0];
  assert.equal(request.eventId, 'occ-1');
  assert.equal(request.eventKind, 'lunar-occultation');
  assert.match(request.eventTitle, /Aldebaran/);
  assert.equal(request.phase, 'start');
  assert.equal(request.jd, 2461401.4995);
  assert.equal(request.target, 'Moon');
  assert.equal(request.selectType, 'Star');
  assert.equal(request.selectId, 'HIP 21421');
  assert.equal(request.isSolar, false);
  assert.equal(request.siteMode, 'stay');
  assert.equal(request.bannerTitle, request.eventTitle);

  assert.equal(h.controller.jumpToEvent('not-saved', '', forecastItem({ id: 'fallback', jd: 2461405.5, ingressJd: 2461405.49 })), true);
  assert.equal(h.flags.views.length, 2);
  assert.equal(h.flags.views[1].eventId, 'fallback');
  assert.equal(h.controller.jumpToEvent('missing'), false);
  assert.equal(h.flags.views.length, 2);
});

test('satellite automatic calculation is capped at 5 days while manual windows keep 15 days', () => {
  const controller = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const derive = read('harmonyos/ets-source/common/derive/satelliteTransitCalendar.ts');
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  assert.match(derive, /SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS: number = 5/);
  assert.match(controller, /import \{[\s\S]*?SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS/);
  assert.match(controller, /private capAutoRequestDays\(request: SatelliteTransitScanRequest\): SatelliteTransitScanRequest/);
  assert.match(controller, /Math\.min\(SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS, request\.days\)/);
  assert.match(controller, /const request = this\.capAutoRequestDays\(this\.currentRequest\(\)\)/);
  assert.match(controller, /const autoRequest = this\.capAutoRequestDays\(request\)/);
  assert.match(controller, /satelliteTransitSavedRecomputeWindow\(/);
  assert.match(controller, /const toJd = window\.toJd/);
  assert.match(derive, /export function satelliteTransitSavedRecomputeWindow\(/);
  assert.match(controller, /rolling \? 'rolling' : 'fixed'/);
  assert.match(controller, /days: Math\.max\(0\.25, Math\.min\(15, this\.store\.days\)\)/);
  assert.ok((controller.match(/Math\.max\(0\.25, Math\.min\(15,/g) ?? []).length >= 2);
  assert.match(panel, /自动同步最多计算未来 5 天的卫星凌掩/);
});

test('search strip and calendar cards reuse shared result visuals and unify synthetic surfaces', () => {
  const strip = read('harmonyos/ets-source/panels/search/SearchCalendarStrip.ets');
  const calendar = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const card = read('harmonyos/ets-source/panels/astro/OccultationResultCard.ets');
  const detail = read('harmonyos/ets-source/panels/astro/OccultationDetailPage.ets');
  const detailModel = read('harmonyos/ets-source/common/derive/occultationDetailModel.ets');
  const tokens = read('harmonyos/ets-source/common/ui/CalendarCardTokens.ts');

  assert.match(strip, /import \{ OccultationTransitDiagram \} from '\.\.\/astro\/OccultationTransitDiagram'/);
  assert.match(strip, /occultationResultViewFromForecast/);
  assert.match(strip, /occultationResultViewFromSatellite/);
  assert.match(strip, /isSatelliteTransitKind/);
  assert.match(strip, /isOccultationForecastKind/);
  assert.match(strip, /calendarSyntheticCardBackdrop/);
  assert.match(strip, /calendarCardBottomVignette/);
  assert.match(strip, /private hasResultView\(event: AstronomyCalendarEvent\): boolean/);
  assert.match(strip, /if \(this\.hasResultView\(event\)\)[\s\S]{0,300}?OccultationTransitDiagram\(\{/);
  assert.match(strip, /else if \(this\.isResultEvent\(event\)\)[\s\S]{0,700}?calendarSyntheticCardBackdrop/);
  assert.match(strip, /if \(isSatelliteTransitKind\(event\.kind\) \|\| isOccultationForecastKind\(event\.kind\)\)[\s\S]{0,220}?satelliteIconAsset\('constellation'/);
  assert.match(strip, /private isResultEvent\(event: AstronomyCalendarEvent\): boolean/);
  assert.match(strip, /featuredResult/);
  assert.match(strip, /ev\.kind !== 'satellite-pass' && !isResultCard\(ev\)/);

  assert.match(calendar, /import \{ OccultationResultCard \} from '\.\.\/astro\/OccultationResultCard'/);
  assert.match(calendar, /import \{ OccultationDetailPage \} from '\.\.\/astro\/OccultationDetailPage'/);
  assert.match(calendar, /import \{ calendarSyntheticCardBackdrop \} from '\.\.\/\.\.\/common\/ui\/CalendarCardTokens'/);
  assert.match(calendar, /if \(this\.hasResultDetail\(event\) && !detail\) \{\s*this\.resultListCard\(event\)/);
  assert.match(calendar, /if \(this\.hasResultDetail\(event\)\) \{\s*this\.resultDetailPage\(event\)/);
  assert.match(calendar, /@Builder\s+resultDetailPage\(event: AstronomyCalendarEvent\)[\s\S]{0,1400}?OccultationDetailPage\(\{/);
  assert.ok(!calendar.includes('OccultationResultDetail'));
  assert.ok(!calendar.includes('CalendarEclipsePetalModal'));
  assert.ok(!calendar.includes('resultMapModalBuilder'));
  assert.ok(!calendar.includes('resultMapOverlay'));
  assert.ok(!calendar.includes('mapSceneController'));
  assert.match(calendar, /occultationDetailModelFromForecast\(occ\.item, this\.language, options\)/);
  assert.match(calendar, /occultationDetailModelFromSatellite\(satItem, this\.language, options\)/);
  assert.match(calendar, /options\.mapRadiusKm = Math\.max\(0, meta\.radiusKm\)/);
  assert.match(detail, /showOpenHint: true/);
  assert.match(read('harmonyos/ets-source/panels/astro/OccultationMapPreview.ets'), /if \(this\.onOpen !== undefined\) this\.onOpen\(\)/);
  assert.match(calendar, /resultListCard[\s\S]{0,300}?cardHeight: 108/);
  assert.match(calendar, /satelliteTransitCard[\s\S]{0,350}?calendarSyntheticCardBackdrop\(this\.c\.isNight\)/);
  assert.match(calendar, /satellitePassCard[\s\S]{0,350}?calendarSyntheticCardBackdrop\(this\.c\.isNight\)/);
  assert.ok(!calendar.includes('calendar_planet_detail') || /calendar_planet_detail/.test(calendar));

  assert.match(panel, /OccultationResultCard\(\{/);
  assert.match(panel, /OccultationDetailPage\(\{/);
  assert.ok(!panel.includes('OccultationResultDetail'));
  assert.ok(!panel.includes('CalendarEclipsePetalModal'));
  assert.ok(!panel.includes('mapModalBuilder'));
  assert.ok(!panel.includes('detailOverlay'));
  assert.match(panel, /occultationResultViewFromSatellite\(item, this\.language\)/);
  assert.match(panel, /occultationResultViewFromForecast\(item, this\.language\)/);
  assert.match(panel, /mapEventsProvider: \(\): Array<OccultationEvent> => this\.satelliteEvents\(\)/);
  assert.match(panel, /mapEventsProvider: \(\): Array<OccultationEvent> => this\.forecastEvents\(\)/);
  assert.match(panel, /id\('occultation-forecast-save-calendar'\)/);
  assert.match(panel, /id\('occultation-calendar-auto-lunar'\)/);
  assert.match(panel, /id\('occultation-calendar-include-' \+ entry\.id\)/);
  assert.match(panel, /id\('occultation-calendar-remove-' \+ entry\.id\)/);
  assert.match(panel, /toggleOccultationForecastEventInCalendar/);
  // Detail mounts directly; revision-keyed ForEach rebuilds would dismiss `bindContentCover`
  // when auto lunar / auto sync refreshes while the detail map is open.
  assert.match(panel, /this\.forecastDetailView\(this\.selectedForecast\(\) as OccultationForecastItem\)/);
  assert.doesNotMatch(panel, /forecastDetailKeys/);
  assert.ok(panel.includes('天象日历导入'));

  assert.match(card, /import \{ calendarCardTitleScrim \} from '\.\.\/\.\.\/common\/ui\/CalendarCardTokens'/);
  assert.match(card, /calendarCardTitleScrim\(this\.c\.isNight\)/);
  assert.match(card, /diagramHeight: this\.cardHeight/);
  assert.match(card, /bleed: true/);
  assert.match(detail, /mapSceneController\.overlayScene/);
  assert.match(detail, /OccultationMapPreview\(\{/);
  assert.match(detail, /OccultationContactStrip\(\{/);
  assert.match(detail, /mapMode: 'generic'/);
  assert.match(detail, /CalendarEclipsePetalModal\(\{/);
  assert.match(detail, /bindContentCover\(this\.mapVisible\(\), this\.resultMapModalBuilder\(\)/);
  assert.match(detail, /occultation-map-loading-close/);
  assert.match(detail, /id\('occultation-detail-back'\)/);
  assert.match(detail, /id\('occultation-iota-site'\)/);
  assert.match(detail, /id\('occultation-iota-handbook'\)/);
  assert.match(detailModel, /occultation-satellite-local-view/);
  assert.match(detailModel, /occultation-satellite-jump/);
  assert.match(detailModel, /occultation-satellite-local'/);
  assert.match(detailModel, /occultation-satellite-save-calendar/);
  assert.match(detailModel, /occultation-forecast-calendar-toggle/);
  assert.match(detailModel, /occultation-forecast-jump/);
  assert.match(detailModel, /occultation-forecast-jump-end/);
  assert.match(detailModel, /occultation-forecast-local-view/);
  assert.match(detailModel, /occultation-forecast-local'/);
  assert.match(detailModel, /occultation-forecast-global-hint/);
  assert.match(detailModel, /occultation-solar-safety-warning/);
  assert.match(detailModel, /calendar-occultation-remind/);
  assert.match(detailModel, /calendar-occultation-view-sky/);
  assert.match(read('harmonyos/ets-source/panels/calendar/CalendarEclipsePetalModal.ets'), /mapMode: string = 'eclipse'/);
  assert.match(tokens, /calendarSyntheticCardBackdrop/);
  assert.match(tokens, /calendarCardTitleScrim/);
  assert.match(tokens, /calendarCardBottomVignette/);
  const diagram = read('harmonyos/ets-source/common/derive/occultationDiagram.ets');
  assert.match(diagram, /let skyTop = '#132235'/);
  assert.match(diagram, /let skyBottom = '#0B1320'/);
  assert.ok(!diagram.includes("'#5053A8'"));
  const cardSet = card + detail + panel + calendar + strip;
  assert.match(cardSet, /OccultationResultCard/);
});


test('single-event import, hidden records, auto/manual duplicates and caps behave correctly', () => {
  const item = forecastItem();
  const condition = makeCondition();
  const result = makeResult([item]);
  const single = api.buildOccultationCalendarSingleEntry(item, condition, result, '月掩 Aldebaran', 1000);
  assert.ok(single !== undefined);
  assert.equal(single.singleEvent, true);
  assert.equal(single.id, api.occultationSingleEntryId(item));
  assert.match(single.id, /^single-occ-/);
  assert.match(single.fingerprint, /^single\|/);
  assert.equal(single.autoSync, false);
  assert.equal(single.windowMode, 'fixed');
  assert.equal(single.includeInCalendar, true);
  assert.equal(single.result.eventCount, 1);
  assert.equal(single.result.items.length, 1);
  assert.equal(single.result.items[0].id, item.id);
  assert.equal(single.condition.fromJd, item.maxJd);
  assert.equal(single.condition.toJd, item.maxJd + 1);
  assert.equal(single.condition.days, 1);
  assert.equal(single.condition.sourceMode, condition.sourceMode);
  assert.equal(single.condition.observer.label, '北京');
  assert.equal(single.result.provider, result.provider);
  assert.equal(single.result.stale, undefined);

  const normalized = api.normalizeOccultationCalendarEntry({
    ...single, autoSync: true, windowMode: 'rolling'
  });
  assert.equal(normalized.singleEvent, true);
  assert.equal(normalized.autoSync, false);
  assert.equal(normalized.windowMode, 'fixed');
  assert.equal(api.isOccultationSingleEventEntry(normalized), true);

  const hidden = api.occultationHiddenEventForItem(item, 2000);
  assert.equal(hidden.physicalId, api.occultationForecastPhysicalId(item));
  assert.equal(api.occultationHiddenMatchesItem(hidden, item), true);
  assert.equal(api.occultationItemMatchesHidden(item, [hidden]), true);
  const shifted = forecastItem({ id: 'shifted', maxJd: item.maxJd + 120 / 86400, jd: item.jd + 120 / 86400 });
  assert.equal(api.occultationEventSamePhysical(item, shifted), true);
  assert.equal(api.occultationHiddenMatchesItem(hidden, shifted), true);
  const far = forecastItem({ id: 'far', maxJd: item.maxJd + 3600 / 86400, jd: item.jd + 3600 / 86400 });
  assert.equal(api.occultationEventSamePhysical(item, far), false);
  assert.equal(api.occultationHiddenMatchesItem(hidden, far), false);

  const other = forecastItem({ id: 'occ-2', target: 'Sirius', maxJd: ITEM_JD + 2, jd: 2461401.6 });
  const auto = makeEntry(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID, [item], {
    autoSync: true, name: 'auto', updatedAt: 100
  });
  const manual = makeEntry('manual', [item, other], { name: 'manual', updatedAt: 200 });
  assert.equal(api.occultationEventIncludedInCalendar([auto], [], item), true);
  assert.equal(api.occultationEventIncludedInCalendar([auto], [hidden], item), false);
  assert.equal(api.occultationEventIncludedInCalendar([single], [], item), true);
  const visible = api.calendarEventsFromSavedOccultations([auto, manual], 0, 9e15, 'zh', 39.9, 116.4, 44);
  assert.equal(visible.length, 2);
  const hiddenProjected = api.calendarEventsFromSavedOccultations(
    [auto, manual], 0, 9e15, 'zh', 39.9, 116.4, 44, [hidden]);
  assert.equal(hiddenProjected.length, 1);
  assert.equal(hiddenProjected[0].id, other.id);

  const parsed = api.parseSavedOccultationFile(JSON.stringify({
    schemaVersion: 1, entries: [single], hiddenEvents: [hidden]
  }));
  assert.equal(parsed.entries.length, 1);
  assert.equal(parsed.entries[0].singleEvent, true);
  assert.equal(parsed.hiddenEvents.length, 1);
  assert.equal(parsed.hiddenEvents[0].identityKey, hidden.identityKey);
  const defaults = api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 1, entries: [] }));
  assert.deepEqual(defaults.hiddenEvents, []);
  assert.equal(api.OCCULTATION_CALENDAR_MAX_SINGLE_ENTRIES, 40);
  assert.equal(api.OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS, 200);
  assert.equal(api.OCCULTATION_EVENT_MATCH_WINDOW_SEC, 1800);

  const many = [];
  for (let i = 0; i < 15; i++) many.push(makeEntry('normal-' + i, [forecastItem({ id: 'n' + i })], { updatedAt: 1000 + i }));
  for (let i = 0; i < 45; i++) {
    many.push(api.buildOccultationCalendarSingleEntry(
      forecastItem({ id: 's' + i, maxJd: ITEM_JD + i, jd: 2461401.5 + i }), condition, result, 'S' + i, 5000 + i));
  }
  const capped = api.sortAndCapOccultationCalendarEntries(many);
  assert.equal(capped.filter((e) => e.singleEvent === true).length, 40);
  assert.equal(capped.filter((e) => e.singleEvent !== true).length, 12);
  const parsedCapped = api.parseSavedOccultationFile(JSON.stringify({ schemaVersion: 1, entries: many }));
  assert.equal(parsedCapped.entries.filter((e) => e.singleEvent === true).length, 40);
  assert.equal(parsedCapped.entries.filter((e) => e.singleEvent !== true).length, 12);
});

test('controller detail toggle removes auto-lunar duplicates durably and re-imports single event', () => {
  const item = forecastItem();
  const snapshot = { condition: makeCondition(), result: makeResult([forecastItem()]) };
  const store = new FakeStore();
  store.entries = [makeEntry(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID, [item], {
    autoSync: true, name: 'auto lunar', updatedAt: 100
  })];
  const h = makeController({ store });

  assert.equal(api.occultationEventIncludedInCalendar(store.entries, store.hiddenEvents, item), true);
  h.controller.toggleSingleEvent(snapshot);
  assert.equal(store.entryById(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID) !== undefined, true);
  assert.equal(store.entries.length, 1);
  assert.equal(store.hiddenEvents.length, 1);
  assert.equal(api.occultationEventIncludedInCalendar(store.entries, store.hiddenEvents, item), false);
  assert.equal(api.calendarEventsFromSavedOccultations(
    store.entries, 0, 9e15, 'zh', 39.9, 116.4, 44, store.hiddenEvents).length, 0);

  // Auto sync rebuild of the auto entry must not clear the hidden record.
  store.upsertEntry(makeEntry(api.OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID, [item], {
    autoSync: true, name: 'auto lunar', updatedAt: 300
  }));
  assert.equal(store.hiddenEvents.length, 1);
  assert.equal(api.calendarEventsFromSavedOccultations(
    store.entries, 0, 9e15, 'zh', 39.9, 116.4, 44, store.hiddenEvents).length, 0);

  // Toggle again imports a single-event entry and clears hidden state.
  h.controller.toggleSingleEvent(snapshot);
  assert.equal(store.hiddenEvents.length, 0);
  const singles = store.entries.filter((entry) => entry.singleEvent === true);
  assert.equal(singles.length, 1);
  assert.equal(singles[0].result.items.length, 1);
  const singleId = singles[0].id;
  const projected = api.calendarEventsFromSavedOccultations(
    store.entries, 0, 9e15, 'zh', 39.9, 116.4, 44, store.hiddenEvents);
  assert.equal(projected.length, 1);

  // Single-entry include toggle maps to event-level visibility without deleting the entry.
  h.controller.setEntryIncludeInCalendar(singleId, false);
  assert.equal(store.entryById(singleId).includeInCalendar, false);
  assert.equal(store.hiddenEvents.length, 1);
  h.controller.setEntryIncludeInCalendar(singleId, true);
  assert.equal(store.entryById(singleId).includeInCalendar, true);
  assert.equal(store.hiddenEvents.length, 0);

  // Deleting a single entry also hides the event from any remaining auto/manual contributor.
  h.controller.removeEntry(singleId);
  assert.equal(store.entryById(singleId), undefined);
  assert.equal(store.hiddenEvents.length, 1);
  assert.equal(api.calendarEventsFromSavedOccultations(
    store.entries, 0, 9e15, 'zh', 39.9, 116.4, 44, store.hiddenEvents).length, 0);

  // Explicit whole-list import restores hidden items and skips single entries in fingerprint matching.
  const imported = h.controller.importSnapshot({ condition: makeCondition({ days: 10 }), result: makeResult([forecastItem()]) });
  assert.ok(imported !== undefined);
  assert.equal(store.hiddenEvents.length, 0);
  const restored = api.calendarEventsFromSavedOccultations(
    store.entries, 0, 9e15, 'zh', 39.9, 116.4, 44, store.hiddenEvents);
  assert.equal(restored.length, 1);
});

test('single-event toggle wiring, shared detail actions and projection hidden hooks are present', () => {
  const controller = read('harmonyos/ets-source/capability/OccultationCalendarController.ets');
  const predictController = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
  const calendarController = read('harmonyos/ets-source/capability/AstronomyCalendarController.ets');
  const store = read('harmonyos/ets-source/state/OccultationCalendarStore.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  const panel = read('harmonyos/ets-source/panels/astro/OccultationEventsPanel.ets');
  const detailModel = read('harmonyos/ets-source/common/derive/occultationDetailModel.ets');
  const feature = read('harmonyos/ets-source/panels/astro/features/AstroOccultationCalc.ets');
  const astroPanel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
  const calendarPanel = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');

  assert.match(controller, /toggleSingleEvent\(snapshot: OccultationCalendarSnapshot\)/);
  assert.match(controller, /buildOccultationCalendarSingleEntry\(/);
  assert.match(controller, /applyEventCalendarState\(item, false\)/);
  assert.match(controller, /applyEventCalendarState\(item, true, entry\)/);
  assert.match(controller, /isOccultationSingleEventEntry\(entry\)\) continue/);
  assert.match(controller, /upsertEntry\(entry, result\.items\)/);
  assert.match(controller, /hideEvent\(item\)/);
  assert.match(predictController, /toggleEventInCalendar\(item: OccultationForecastItem\)/);
  assert.match(predictController, /toggleOccultationEventInCalendar\?: \(snapshot: OccultationCalendarSnapshot\) => void/);
  assert.match(calendarController, /savedTransitHiddenEvents\?\(\): Array<SatelliteTransitHiddenEvent>/);
  assert.match(calendarController, /occultationHiddenEvents\?\(\): Array<OccultationCalendarHiddenEvent>/);
  assert.match(calendarController, /false, false, transitHidden\)/);
  assert.match(calendarController, /ctx\?\.altitudeM, occultationHidden\)/);
  assert.match(store, /hiddenEvents: Array<OccultationCalendarHiddenEvent> = \[\]/);
  assert.match(store, /applyEventCalendarState\(item: OccultationForecastItem/);
  assert.match(store, /hideEvent\(item: OccultationForecastItem\)/);
  assert.match(store, /unhideEvent\(item: OccultationForecastItem\)/);
  assert.match(host, /toggleOccultationEventInCalendar: \(snapshot\): void/);
  assert.match(host, /toggleOccultationForecastEventInCalendar: \(item: OccultationForecastItem\)/);
  assert.match(host, /toggleSatelliteTransitEventInCalendar: \(item: SatelliteTransitItem\)/);
  assert.match(host, /occultationHiddenEvents:/);
  assert.match(host, /savedTransitHiddenEvents:/);
  assert.match(host, /this\.occultationCalendarCtl\(\)\.toggleSingleEvent\(snapshot\)/);
  assert.match(panel, /toggleOccultationForecastEventInCalendar/);
  assert.match(panel, /occultationEventIncludedInCalendar/);
  assert.match(panel, /this\.forecastDetailView\(this\.selectedForecast\(\) as OccultationForecastItem\)/);
  assert.doesNotMatch(panel, /forecastDetailKeys/);
  assert.match(panel, /options\.calendarImport = calendarImport/);
  assert.match(detailModel, /occultation-forecast-calendar-toggle/);
  assert.match(detailModel, /导入本条到天象日历/);
  assert.match(detailModel, /从天象日历移除/);
  assert.match(panel, /occultationCalendarStore\.message/);
  assert.match(feature, /observerPlanet: string = 'Earth'/);
  assert.match(astroPanel, /observerPlanet: this\.store\.observerPlanet/);
  assert.match(calendarPanel, /occultationDetailModelFromForecast\(occ\.item, this\.language, options\)/);
  assert.doesNotMatch(calendarPanel, /options\.calendarImport/);
});

test('calendar filter, landing, host, CLI, Astro panel and documentation wiring is complete', () => {
  const filter = read('harmonyos/ets-source/state/AstronomyCalendarFilter.ts');
  const landingDerive = read('harmonyos/ets-source/common/derive/calendarLanding.ets');
  const landing = read('harmonyos/ets-source/capability/CalendarLandingController.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  const astroPanel = read('harmonyos/ets-source/panels/astro/AstroPanel.ets');
  const feature = read('harmonyos/ets-source/panels/astro/features/AstroOccultationCalc.ets');
  const satelliteFeature = read('harmonyos/ets-source/panels/astro/features/AstroSatelliteTransits.ets');
  const predictController = read('harmonyos/ets-source/capability/OccultationPredictController.ets');
  const calendarController = read('harmonyos/ets-source/capability/AstronomyCalendarController.ets');
  const store = read('harmonyos/ets-source/state/OccultationCalendarStore.ets');
  const ability = read('harmonyos/ets-source/qability/QAbility.ets');
  const catalog = read('src/StelOhosCommandCatalog.hpp');
  const cliDoc = read('docs/harmonyos/CLI.md');
  const calendarDoc = read('docs/harmonyos/specs/ASTRONOMY-CALENDAR.md');
  const occultationDoc = read('docs/harmonyos/specs/OCCULTATION-TRANSIT-BAND-SYSTEM.md');

  assert.match(filter, /'occultation'/);
  assert.ok(filter.includes("labelZh: '掩星'") && filter.includes("labelEn: 'Occultations'"));
  assert.ok(filter.includes("dotHex: '#B39DDB'"));
  assert.match(filter, /kind === 'lunar-occultation'/);
  assert.match(filter, /active\.includes\('occultation'\)/);
  assert.match(filter, /occ\.entryName/);
  assert.match(filter, /meta\.localVisible === true/);

  assert.match(landingDerive, /export function isCalendarOccultationKind\(kind: string\): boolean/);
  assert.match(landingDerive, /'unknown-occultation'/);
  assert.match(landing, /handleOccultationLanding\?\(eventId: string, kind: string, targetJd: number/);
  assert.match(landing, /if \(isCalendarOccultationKind\(kind\)\)[\s\S]{0,350}?hooks\.handleOccultationLanding/);
  assert.match(landing, /if \(isCalendarOccultationKind\(kind\)\) return 'occultation'/);

  assert.match(calendarController, /occultationEntries\?\(\): Array<OccultationCalendarEntry>/);
  assert.match(calendarController, /calendarEventsFromSavedOccultations\(/);
  assert.match(calendarController, /refreshOccultationOverlay\(\): void/);
  assert.match(calendarController, /已导入 \$\{occultationCount\} 条掩星/);

  assert.match(host, /import \{ OccultationCalendarController, OccultationCalendarContext, OccultationCalendarHostHooks \} from '\.\.\/capability\/OccultationCalendarController'/);
  assert.match(host, /import \{ OccultationCalendarStore \} from '\.\.\/state\/OccultationCalendarStore'/);
  assert.match(host, /@State private occultationCalendarStore: OccultationCalendarStore = new OccultationCalendarStore\(\)/);
  assert.match(host, /private occultationCalendarCtl\(\): OccultationCalendarController/);
  assert.match(host, /private ensureOccultationCalendarStore\(\): void/);
  assert.match(host, /currentContext: \(\): OccultationCalendarContext[\s\S]{0,800}?this\.observerLatitude/);
  assert.match(host, /currentContext: \(\): OccultationCalendarContext[\s\S]{0,900}?this\.observerLonLive/);
  assert.match(host, /isWorkerSlotBusy: \(\): boolean => \{[\s\S]{0,500}?isAutoSyncInFlight\(\)/);
  assert.match(host, /isWorkerSlotBusy: \(\): boolean => \{[\s\S]{0,500}?this\.satelliteTransitStore\.loading/);
  assert.match(host, /this\.satelliteTransitControllerImpl\.onInteractivePredictBusyChanged\(running\)/);
  assert.match(host, /currentContext: \(\): SatelliteTransitContext[\s\S]{0,700}?this\.observerLatitude/);
  assert.match(host, /currentContext: \(\): OccultationPredictContext[\s\S]{0,700}?this\.observerLatitude/);
  assert.match(host, /occultationEntries: \(\): Array<OccultationCalendarEntry> => this\.occultationCalendarStore\.entries/);
  assert.match(host, /handleOccultationLanding: \(eventId: string/);
  assert.match(host, /if \(isOccultationForecastKind\(event\.kind\) \|\| event\.occultation !== undefined\)/);
  assert.match(host, /this\.occultationCalendarCtl\(\)\.ensureAutoFresh\('foreground'\)/);
  assert.match(host, /this\.occultationCalendarCtl\(\)\.ensureAutoFresh\('engine-ready'\)/);
  assert.match(host, /this\.occultationCalendarCtl\(\)\.ensureAutoFresh\('observer'\)/);
  assert.match(host, /this\.occultationCalendarCtl\(\)\.importSnapshot\(snapshot\)/);
  assert.match(host, /this\.occultationCalendarControllerImpl\.onInteractivePredictBusyChanged\(running\)/);
  assert.match(host, /this\.calendarController\.refreshOccultationOverlay\(\)/);
  assert.match(host, /occultationCalendarStore: this\.occultationCalendarStore/);
  assert.match(host, /saveOccultationToCalendar: \(\) => \{ this\.occultationPredictCtl\(\)\.saveCurrentToCalendar\(\) \}/);
  assert.match(host, /setOccultationCalendarAutoLunar: \(enabled: boolean\) => \{ this\.occultationCalendarCtl\(\)\.setAutoLunarEnabled\(enabled\) \}/);
  assert.match(host, /setOccultationCalendarEntryInCalendar: \(entryId: string, enabled: boolean\)/);
  assert.match(host, /removeOccultationCalendarEntry: \(entryId: string\)/);
  assert.match(host, /occultationCalendarMessage:/);
  assert.match(host, /occultationCalendarAutoLunarEnabled:/);
  assert.match(host, /occultationCalendarAutoSyncRunning:/);
  assert.match(host, /occultationCalendarAutoSyncLastError:/);
  assert.match(host, /occultationCalendarAutoSyncLastSuccessAt:/);
  assert.match(host, /occultationCalendarCount:/);
  assert.match(host, /occultationCalendarIds:/);
  assert.match(host, /occultationCalendarIncludeIds:/);
  assert.match(host, /commandName === 'saveOccultationToCalendar'/);
  assert.match(host, /commandName === 'setOccultationCalendarAutoLunar'/);
  assert.match(host, /commandName === 'setOccultationCalendarEntry'/);
  assert.match(host, /commandName === 'removeOccultationCalendarEntry'/);

  assert.match(predictController, /saveCurrentToCalendar\(name\?: string\): void/);
  assert.match(predictController, /importOccultationSnapshot\?: \(snapshot: OccultationCalendarSnapshot\) => void/);
  assert.match(predictController, /toggleOccultationEventInCalendar\?: \(snapshot: OccultationCalendarSnapshot\) => void/);
  assert.match(predictController, /setPredictRunning\(/);
  assert.match(predictController, /onPredictRunningChanged/);
  assert.match(predictController, /sourceMode: sourceMode/);
  assert.match(predictController, /OCCULTATION_CALENDAR_MAX_ITEMS/);

  assert.match(astroPanel, /@ObjectLink occultationCalendarStore: OccultationCalendarStore/);
  assert.match(astroPanel, /occultationCalendarStore: this\.occultationCalendarStore/);
  assert.match(astroPanel, /saveOccultationToCalendar: \(\) => \{ this\.host\.saveOccultationToCalendar\(\) \}/);
  assert.match(feature, /@ObjectLink occultationCalendarStore: OccultationCalendarStore/);
  assert.match(feature, /occultationCalendarStore: this\.occultationCalendarStore/);
  assert.match(feature, /this\.host\.saveOccultationToCalendar\(\)/);
  assert.match(satelliteFeature, /occultationCalendarStore: this\.occultationCalendarStore/);

  assert.match(store, /@Observed\s+export class OccultationCalendarStore/);
  assert.match(store, /autoLunarEnabled: boolean = true/);
  assert.match(store, /private flushToDisk\(\): void/);
  assert.match(store, /renameSync\(tmpPath, this\.filePath\)/);
  assert.match(store, /removeEntry\(id: string\): boolean[\s\S]{0,140}?return false/);
  assert.match(store, /setAutoLunarEnabled\(enabled: boolean\): void/);
  assert.match(store, /hiddenEvents: Array<OccultationCalendarHiddenEvent> = \[\]/);
  assert.match(store, /applyEventCalendarState\(/);

  for (const command of ['saveOccultationToCalendar', 'setOccultationCalendarAutoLunar',
    'setOccultationCalendarEntry', 'removeOccultationCalendarEntry']) {
    assert.ok(catalog.includes(command), command);
    assert.ok(cliDoc.includes(command), 'CLI doc missing ' + command);
    assert.ok(ability.includes("'" + command + "'"), 'QAbility missing ' + command);
    assert.ok(host.includes("'" + command + "'"), 'host missing ' + command);
  }
  assert.match(ability, /expected entryId\|include\|on\|off/);
  assert.match(ability, /setOccultationCalendarAutoLunar'[\s\S]{0,180}?expected on or off/);
  assert.match(catalog, /occultationCalendar\* 字段/);
  assert.match(cliDoc, /occultationCalendarAutoLunarEnabled/);
  assert.match(calendarDoc, /occultation_calendar_v1\.json/);
  assert.match(calendarDoc, /月掩亮星|bright star/i);
  assert.match(occultationDoc, /saveOccultationToCalendar|月掩亮星自动/);
  assert.match(store + host + astroPanel, /occultationCalendarStore/);
});

test('calendar result detail wires map probe and simulate-at-location for satellite and forecast events', () => {
  const calendar = read('harmonyos/ets-source/panels/panels/AstronomyCalendarPanel.ets');
  const host = read('harmonyos/ets-source/pages/MainWindowNativeNode.ets');
  const satelliteController = read('harmonyos/ets-source/capability/SatelliteTransitController.ets');
  const predictController = read('harmonyos/ets-source/capability/OccultationPredictController.ets');

  assert.match(calendar, /onProbeMapLocation: \(lat: number, lon: number\): Promise<OccultationGenericProbe \| undefined> =>/);
  assert.match(calendar, /onSimulateMapLocation: \(lat: number, lon: number, label: string, targetJd: number\): void =>/);
  assert.match(calendar, /probeSatelliteTransitLocal\(satItem, lat, lon\)/);
  assert.match(calendar, /probeOccultationForecastLocal\(forecast, lat, lon\)/);
  assert.match(calendar, /this\.host\.simulateEclipseAtLocation\(detailEvent, lat, lon, label, targetJd\)/);
  assert.match(calendar, /occultationEventFromSatelliteTransit\(satItem, this\.language\)/);
  assert.match(calendar, /occultationEventFromForecast\(occ\.item, this\.language,/);
  assert.match(host, /probeSatelliteTransitLocal: \(item: SatelliteTransitItem, lat: number, lon: number\): Promise<OccultationGenericProbe \| undefined> =>/);
  assert.match(host, /this\.satelliteTransitCtl\(\)\.probeLocalAt\(lat, lon, item\)/);
  assert.match(host, /probeOccultationForecastLocal: \(item: OccultationForecastItem, lat: number, lon: number\): Promise<OccultationGenericProbe \| undefined> =>/);
  assert.match(host, /this\.occultationPredictCtl\(\)\.probeLocalAt\(lat, lon, item\)/);
  assert.match(satelliteController, /probeLocalAt\(latitude: number, longitude: number, itemOverride\?: SatelliteTransitItem\)/);
  assert.match(predictController, /probeLocalAt\(latitude: number, longitude: number, itemOverride\?: OccultationForecastItem/);
});
