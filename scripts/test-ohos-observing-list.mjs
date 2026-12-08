import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../', import.meta.url);
const read = (file) => readFileSync(new URL('harmonyos/ets-source/' + file, root), 'utf8');

// 这些模块只依赖彼此与纯计算；去掉 import 行后按依赖顺序拼成一个 ESM 模块，
// 便于在主机上直接断言坐标解析、迁移、导出/导入与二维码截断。
const modules = [
  'common/derive/coords.ets',
  'common/derive/observing.ets',
  'common/derive/observingShare.ets',
  'common/derive/skycult.ets',
  'common/derive/observingExport.ets',
  'capability/ObservingListController.ets',
];
const stripImports = (source) => source
  .replace(/import\s+\{[\s\S]*?\}\s+from\s+'[^']+'/g, '')
  .replace(/^import\s+.*$/gm, '');
const combined = modules.map((file) => stripImports(read(file))).join('\n');
const m = await import('data:text/javascript,' + encodeURIComponent(stripTypeScriptTypes(combined)));

function legacy(name, extra = {}) {
  return {
    key: name,
    englishName: name,
    displayName: '',
    custom: false,
    designation: name,
    catalogId: '',
    objectType: '',
    objectTypeI18n: '',
    magnitude: -999,
    constellation: '',
    raHours: 0,
    decDegrees: 0,
    hasManualCoords: false,
    coordSource: 'none',
    observedAt: -1,
    observedAtOffsetMinutes: -1,
    observedTimeZone: '',
    observedJd: -1,
    observedTimeMode: 'live',
    hasObservedLocation: false,
    observedLatitude: 0,
    observedLongitude: 0,
    observedAltitude: 0,
    observedLocationName: '',
    observedPlanet: '',
    notes: '',
    addedAt: 0,
    heroImagePath: '',
    ...extra,
  };
}

test('coordinate parsing accepts decimal, colon, letter, degree and space formats', () => {
  assert.equal(m.parseHoursValue('5.588'), 5.588);
  assert.ok(Math.abs(m.parseHoursValue('5:35:17.3') - (5 + 35 / 60 + 17.3 / 3600)) < 1e-9);
  assert.ok(Math.abs(m.parseHoursValue('5h35m17.3s') - (5 + 35 / 60 + 17.3 / 3600)) < 1e-9);
  assert.ok(Math.abs(m.parseHoursValue('5 35 17') - (5 + 35 / 60 + 17 / 3600)) < 1e-9);
  assert.equal(m.parseDegreesValue('+41.27'), 41.27);
  assert.ok(Math.abs(m.parseDegreesValue('41:16:09') - (41 + 16 / 60 + 9 / 3600)) < 1e-9);
  assert.ok(Math.abs(m.parseDegreesValue('41d16m09s') - (41 + 16 / 60 + 9 / 3600)) < 1e-9);
  assert.ok(Math.abs(m.parseDegreesValue('41°16′09″') - (41 + 16 / 60 + 9 / 3600)) < 1e-9);
  assert.ok(Math.abs(m.parseDegreesValue('-41 16 9') + (41 + 16 / 60 + 9 / 3600)) < 1e-9);
  assert.equal(m.parseDegreesValue('41d61m00s'), NaN);
  assert.equal(m.parseHoursValue('abc'), NaN);
});

test('range validation matches the observing-list contract', () => {
  assert.equal(m.isValidRaHours(0), true);
  assert.equal(m.isValidRaHours(23.999), true);
  assert.equal(m.isValidRaHours(24), false);
  assert.equal(m.isValidHourAngleHours(-12), false);
  assert.equal(m.isValidHourAngleHours(12), true);
  assert.equal(m.isValidDecDegrees(-90), true);
  assert.equal(m.isValidDecDegrees(90.1), false);
});

test('desktop-compatible HMS/DMS strings round-trip through the parser', () => {
  const hms = m.raHoursToHms(5 + 35 / 60 + 17 / 3600);
  assert.equal(hms, '5h35m17s');
  assert.ok(Math.abs(m.parseHoursValue(hms) - (5 + 35 / 60 + 17 / 3600)) < 0.5 / 3600);
  const dms = m.decDegreesToDms(-(5 + 23 / 60 + 28 / 3600));
  assert.equal(dms, '-5d23m28s');
  assert.ok(Math.abs(m.parseDegreesValue(dms) + (5 + 23 / 60 + 28 / 3600)) < 0.5 / 3600);
});

test('old string[] observing lists migrate to full records', () => {
  const parsed = m.parseObservingRecords(JSON.stringify(['M 31', 'Saturn']));
  assert.equal(parsed.oldFormat, true);
  assert.equal(parsed.records.length, 2);
  assert.equal(parsed.records[0].key, 'M 31');
  assert.equal(parsed.records[0].magnitude, -999);
  assert.equal(parsed.records[0].observedAt, -1);
  assert.equal(parsed.records[0].hasManualCoords, false);
});

test('new payload keeps timestamps, coordinates and hero key', () => {
  const record = legacy('M 31', {
    displayName: '仙女座星系',
    catalogId: 'M 31',
    objectType: 'Galaxy',
    observedAt: 1761304020000,
    observedAtOffsetMinutes: 480,
    hasManualCoords: true,
    coordSource: 'j2000',
    raHours: 0.712,
    decDegrees: 41.269,
    heroImagePath: '/sandbox/hero.png',
  });
  const parsed = m.parseObservingRecords(JSON.stringify({ version: 1, records: [record], heroKey: 'M 31' }));
  assert.equal(parsed.oldFormat, false);
  assert.equal(parsed.heroKey, 'M 31');
  assert.equal(parsed.records[0].observedAt, 1761304020000);
  assert.equal(parsed.records[0].observedAtOffsetMinutes, 480);
  assert.equal(parsed.records[0].decDegrees, 41.269);
});

test('export JSON carries the desktop 2.1 block and strips sandbox paths', () => {
  const known = legacy('M 31', {
    displayName: '仙女座星系', catalogId: 'M 31', objectType: 'Galaxy',
    objectTypeI18n: '星系', magnitude: 3.4, constellation: 'Andromeda',
    observedAt: 1761304020000, observedAtOffsetMinutes: 480,
  });
  const custom = legacy('custom:abc', {
    displayName: '我的目标', custom: true, designation: '我的目标',
    hasManualCoords: true, coordSource: 'j2000', raHours: 5.588, decDegrees: -5.39,
    observedAt: 1761305000000, observedAtOffsetMinutes: 480,
  });
  const location = {
    source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
    altitude: 12, planet: 'Earth',
  };
  const json = JSON.parse(m.buildObservingExportJson([known, custom], 'M 31', location, new Date('2026-12-05T12:00:00+08:00')));
  assert.equal(json.format, 'stellarium-ohos-observing-log');
  assert.equal(json.formatVersion, 2);
  assert.equal(json.heroKey, 'M 31');
  assert.equal(json.records[0].heroImagePath, '');
  const desktop = json.stellariumCompatible;
  assert.equal(desktop.version, '2.1');
  assert.equal(desktop.shortName, 'Observing list for Stellarium');
  assert.equal(desktop.defaultListOlud, 'ohos-observing');
  const list = desktop.observingLists['ohos-observing'];
  assert.equal(list.sorting, '');
  assert.ok(list['creation date'].length > 0);
  assert.equal(list.objects[0].designation, 'M 31');
  assert.equal(list.objects[0].ra, '');
  assert.equal(list.objects[0].magnitude, '3.4');
  assert.equal(list.objects[1].type, 'CustomObject');
  assert.equal(list.objects[1].designation, '我的目标');
  assert.equal(list.objects[1].ra, '5h35m17s');
  assert.equal(list.objects[1].dec, '-5d23m24s');
});

test('notes survive export and import for known and custom records', () => {
  const known = legacy('M 31', { notes: 'seeing 3/5', observedAt: 1761304020000, observedAtOffsetMinutes: 480 })
  const custom = legacy('custom:abc', {
    displayName: '我的目标', custom: true, designation: '我的目标',
    hasManualCoords: true, coordSource: 'j2000', raHours: 5.588, decDegrees: -5.39,
    notes: 'manual note', observedAt: 1761305000000, observedAtOffsetMinutes: 480,
  })
  const location = {
    source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
    altitude: 12, planet: 'Earth',
  }
  const json = JSON.parse(m.buildObservingExportJson([known, custom], 'M 31', location, new Date('2026-12-05T12:00:00+08:00')))
  assert.equal(json.records[0].notes, 'seeing 3/5')
  assert.equal(json.records[1].notes, 'manual note')
  const parsed = m.parseObservingImportText(JSON.stringify(json))
  assert.equal(parsed.ok, true)
  const byDesignation = new Map(parsed.records.map((record) => [record.designation, record.notes]))
  assert.equal(byDesignation.get('M 31'), 'seeing 3/5')
  assert.equal(byDesignation.get('我的目标'), 'manual note')
})

test('desktop observing lists import known and custom objects', () => {
  const text = JSON.stringify({
    shortName: 'Observing list for Stellarium',
    version: '2.1',
    defaultListOlud: 'x',
    observingLists: {
      x: {
        name: 'test', sorting: '', objects: [
          { designation: 'M 31', name: 'M 31', nameI18n: '仙女座星系', type: 'Galaxy', objtype: '星系', magnitude: '3.4', constellation: 'Andromeda' },
          { designation: '我的目标', name: '我的目标', nameI18n: '我的目标', type: 'CustomObject', ra: '5h35m17s', dec: '-5d23m28s' },
          { designation: '', name: '', type: 'CustomObject', ra: 'bad', dec: 'bad' }
        ]
      }
    }
  });
  const parsed = m.parseObservingImportText(text);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.records.length, 2);
  assert.equal(parsed.skipped, 1);
  assert.equal(parsed.records[0].englishName, 'M 31');
  assert.equal(parsed.records[0].objectType, 'Galaxy');
  assert.equal(parsed.records[1].custom, true);
  assert.ok(parsed.records[1].key.startsWith('custom:'));
  assert.equal(parsed.hasRecordsBlock, false);
});

test('our own export imports back with records and hero key', () => {
  const record = legacy('M 31', { observedAt: 1761304020000, observedAtOffsetMinutes: 480 });
  const location = {
    source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
    altitude: 12, planet: 'Earth',
  };
  const json = m.buildObservingExportJson([record], 'M 31', location, new Date('2026-12-05T12:00:00+08:00'));
  const parsed = m.parseObservingImportText(json);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.heroKey, 'M 31');
  assert.equal(parsed.records.length, 1);
  assert.equal(parsed.records[0].observedAt, 1761304020000);
  assert.equal(parsed.hasRecordsBlock, true);
});

test('full records keep the observation location across export and import', () => {
  const record = legacy('M 31', {
    observedAt: 1761304020000, observedAtOffsetMinutes: 480,
    observedJd: 2461000.5, observedTimeMode: 'simulated',
    hasObservedLocation: true, observedLatitude: 31.23, observedLongitude: 121.47,
    observedAltitude: 12, observedLocationName: '上海', observedPlanet: 'Earth',
    notes: 'seeing 3/5',
  });
  const location = {
    source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
    altitude: 12, planet: 'Earth',
  };
  const json = m.buildObservingExportJson([record], '', location, new Date('2026-12-05T12:00:00+08:00'));
  const parsed = m.parseObservingImportText(json);
  assert.equal(parsed.hasRecordsBlock, true);
  const imported = parsed.records[0];
  assert.equal(imported.hasObservedLocation, true);
  assert.equal(imported.observedLatitude, 31.23);
  assert.equal(imported.observedLongitude, 121.47);
  assert.equal(imported.observedAltitude, 12);
  assert.equal(imported.observedLocationName, '上海');
  assert.equal(imported.observedPlanet, 'Earth');
  assert.equal(imported.observedJd, 2461000.5);
  assert.equal(imported.observedTimeMode, 'simulated');
  assert.equal(imported.notes, 'seeing 3/5');
});

test('targets-only import strips recorded state but keeps the target coordinates', () => {
  const record = legacy('custom:abc', {
    displayName: '我的目标', custom: true, designation: '我的目标',
    hasManualCoords: true, coordSource: 'j2000', raHours: 5.588, decDegrees: -5.39,
    observedAt: 1761305000000, observedAtOffsetMinutes: 480,
    observedJd: 2461001.5, observedTimeMode: 'simulated',
    hasObservedLocation: true, observedLatitude: 31.23, observedLongitude: 121.47,
    observedAltitude: 12, observedLocationName: '上海', observedPlanet: 'Earth',
    notes: 'manual note',
  });
  const stripped = m.stripObservedRecordState(record);
  assert.equal(stripped.key, 'custom:abc');
  assert.equal(stripped.hasManualCoords, true);
  assert.equal(stripped.raHours, 5.588);
  assert.equal(stripped.decDegrees, -5.39);
  assert.equal(stripped.observedAt, -1);
  assert.equal(stripped.observedAtOffsetMinutes, -1);
  assert.equal(stripped.observedJd, -1);
  assert.equal(stripped.observedTimeMode, 'live');
  assert.equal(stripped.hasObservedLocation, false);
  assert.equal(stripped.observedLocationName, '');
  assert.equal(stripped.notes, '');
});

test('observedStateJd prefers the simulated instant and converts live timestamps', () => {
  assert.equal(m.observedStateJd(legacy('A', {
    observedAt: 1000, observedJd: 2461000.5, observedTimeMode: 'simulated',
  })), 2461000.5);
  assert.equal(m.observedStateJd(legacy('B', {
    observedAt: 86400000, observedTimeMode: 'live',
  })), 2440588.5);
  assert.equal(m.observedStateJd(legacy('C', {
    observedAt: 1000, observedTimeMode: 'simulated',
  })), -1);
  assert.equal(m.observedStateJd(legacy('D', { observedAt: -1 })), -1);
});

test('latestObservedRecordWithLocation picks the newest record with a location', () => {
  const older = legacy('Old', {
    observedAt: 1000, hasObservedLocation: true, observedLatitude: 10, observedLongitude: 20,
    observedAltitude: 0, observedLocationName: 'A', observedPlanet: 'Earth',
  });
  const newer = legacy('New', {
    observedAt: 2000, hasObservedLocation: true, observedLatitude: 30, observedLongitude: 40,
    observedAltitude: 0, observedLocationName: 'B', observedPlanet: 'Earth',
  });
  const noLocation = legacy('NoLoc', { observedAt: 3000 });
  assert.equal(m.latestObservedRecordWithLocation([older, newer, noLocation]).key, 'New');
  assert.equal(m.latestObservedRecordWithLocation([noLocation]), null);
});

test('merge keeps the local observation location when the local timestamp wins', () => {
  const local = legacy('M 31', {
    observedAt: 1000, hasObservedLocation: true, observedLatitude: 1, observedLongitude: 2,
    observedAltitude: 3, observedLocationName: 'Local', observedPlanet: 'Earth',
  });
  const incoming = legacy('M 31', {
    observedAt: 2000, hasObservedLocation: true, observedLatitude: 9, observedLongitude: 9,
    observedAltitude: 9, observedLocationName: 'Incoming', observedPlanet: 'Earth',
  });
  const merged = m.mergeImportedRecords([local], [incoming])[0];
  assert.equal(merged.observedAt, 1000);
  assert.equal(merged.observedLocationName, 'Local');
  const mergedUnobserved = m.mergeImportedRecords([legacy('M 31')], [incoming])[0];
  assert.equal(mergedUnobserved.observedAt, 2000);
  assert.equal(mergedUnobserved.observedLocationName, 'Incoming');
});

test('observed records sort by effective observation time', () => {
  const earlyMarkLateSky = legacy('A', {
    observedAt: 1000, observedJd: 2461001.5, observedTimeMode: 'simulated',
  })
  const lateMarkEarlySky = legacy('B', {
    observedAt: 2000, observedJd: 2461000.5, observedTimeMode: 'simulated',
  })
  const sorted = m.observedRecordsSorted([earlyMarkLateSky, lateMarkEarlySky])
  assert.equal(sorted[0].key, 'B')
  assert.equal(sorted[1].key, 'A')
})

test('share view model builds hero meta, rows and location line', () => {
  const hero = legacy('Hero', {
    englishName: 'Hero', displayName: '主角', objectType: 'Galaxy', objectTypeI18n: '星系',
    magnitude: 3.4, constellation: 'Andromeda',
    observedAt: 1761304020000, observedAtOffsetMinutes: 480,
  })
  const other = legacy('Other', {
    englishName: 'Other', displayName: '', objectType: 'Planet', objectTypeI18n: '',
    observedAt: 1761305000000, observedAtOffsetMinutes: 480,
  })
  const simulated = legacy('Sim', {
    englishName: 'Sim', displayName: '', observedTimeMode: 'simulated',
    observedJd: 2461000.5, observedAt: 1761306000000, observedAtOffsetMinutes: 480,
  })
  const location = {
    source: 'named', name: '南京', countyName: '', latitude: 32.06, longitude: 118.78,
    altitude: 12.4, planet: 'Earth',
  }
  const labels = {
    simulatedSuffix: '（模拟）',
    loggedSuffix: '（实时）',
    summary: (count) => '本次记录 ' + count + ' 条',
    magnitude: (value) => '星等 ' + value,
    altitude: (meters) => meters + 'm',
    displayName: (record) => record.displayName.length > 0 ? record.displayName : record.englishName,
    typeLabel: (record) => record.objectTypeI18n.length > 0 ? record.objectTypeI18n : record.objectType,
    moreRows: (count) => '还有 ' + count + ' 条',
  }
  const view = m.buildObservingShareViewModel([hero, other, simulated], hero, location, labels)
  assert.equal(view.heroDisplayName, '主角')
  assert.equal(view.heroMetaText, '星系 · 星等 3.4 · Andromeda')
  assert.equal(view.summaryText, '本次记录 3 条')
  assert.equal(view.locationLine, '📍 南京 · 12m · N32.06° E118.78°')
  assert.ok(view.heroDatetimeText.endsWith('（实时）'))
  assert.equal(view.rows.length, 2)
  assert.equal(view.rows[0].key, 'Other')
  assert.equal(view.rows[0].displayName, 'Other')
  assert.equal(view.rows[0].metaText, 'Planet')
  assert.equal(view.rows[0].simulated, false)
  assert.equal(view.rows[1].key, 'Sim')
  assert.equal(view.rows[1].simulated, true)
  assert.equal(view.overflowText, '')
})

test('share view model caps rows at five and omits empty location name', () => {
  const hero = legacy('Hero', { observedAt: 1761304000000, observedAtOffsetMinutes: 480 })
  const observed = [hero]
  for (let i = 0; i < 7; i++) {
    observed.push(legacy('R' + i, {
      observedTimeMode: 'simulated', observedJd: 2461000.5 + i,
      observedAt: 1761305000000 + i * 1000, observedAtOffsetMinutes: 480,
    }))
  }
  const location = {
    source: 'gps', name: '', countyName: '', latitude: -33.87, longitude: -151.21,
    altitude: NaN, planet: 'Earth',
  }
  const labels = {
    simulatedSuffix: 'sim', loggedSuffix: 'live',
    summary: (count) => String(count), magnitude: (value) => value,
    altitude: (meters) => meters + 'm',
    displayName: (record) => record.key, typeLabel: () => '',
    moreRows: (count) => '+' + count,
  }
  const view = m.buildObservingShareViewModel(observed, hero, location, labels)
  assert.equal(view.rows.length, 5)
  assert.equal(view.overflowText, '+2')
  assert.equal(view.locationLine, '📍 0m · S33.87° W151.21°')
  assert.ok(view.heroDatetimeText.endsWith('live'))
})

test('share selection uses effective time for auto hero and row order', () => {
  const simulatedEarly = legacy('Sim', {
    observedAt: 1761304020000, observedAtOffsetMinutes: 480,
    observedJd: 2460970.5, observedTimeMode: 'simulated',
  })
  const liveLate = legacy('Live', {
    observedAt: 1761304100000, observedAtOffsetMinutes: 480,
    observedTimeMode: 'live',
  })
  const auto = m.selectObservingShareTargets([liveLate, simulatedEarly], '')
  assert.equal(auto.hero.key, 'Sim')
  assert.equal(auto.observed[0].key, 'Sim')
  assert.equal(auto.observed[1].key, 'Live')
  const pinned = m.selectObservingShareTargets([liveLate, simulatedEarly], 'Live')
  assert.equal(pinned.hero.key, 'Live')
  assert.equal(pinned.observed[0].key, 'Sim')
})

test('QR encodes App Linking URL and keeps recorded manual coordinates for known targets', () => {
  const knownManual = legacy('Andromeda Galaxy', {
    englishName: 'Andromeda Galaxy', displayName: '仙女座星系', catalogId: 'M 31',
    custom: false, hasManualCoords: true, coordSource: 'j2000',
    raHours: 0.7125, decDegrees: 41.27,
    observedAt: 1761304000000, observedAtOffsetMinutes: 480,
  })
  const qr = m.buildObservingQrContent([knownManual], knownManual.key, '观测记录')
  assert.ok(qr.content.startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='))
  assert.equal(m.isObservingShareLink(qr.content), true)
  const imported = m.parseObservingImportText(qr.content)
  assert.equal(imported.ok, true)
  assert.equal(imported.records.length, 1)
  assert.equal(imported.records[0].custom, true)
  assert.equal(imported.records[0].displayName, '仙女座星系')
  assert.ok(Math.abs(imported.records[0].raHours - 0.7125) < 0.002)
  assert.ok(Math.abs(imported.records[0].decDegrees - 41.27) < 0.02)
})

test('parseObservingImportText supports custom scheme and legacy raw JSON QR', () => {
  const m31 = legacy('Andromeda Galaxy', {
    englishName: 'Andromeda Galaxy', displayName: '仙女座星系', catalogId: 'M 31',
    observedAt: 1761304000000, observedAtOffsetMinutes: 480,
  })
  const qr = m.buildObservingQrContent([m31], m31.key, '观测记录')
  const schemeLink = qr.content.replace(m.OBSERVING_SHARE_LINK_BASE, m.OBSERVING_SHARE_SCHEME_BASE)
  assert.equal(m.isObservingShareLink(schemeLink), true)
  const fromScheme = m.parseObservingImportText(schemeLink)
  assert.equal(fromScheme.ok, true)
  assert.equal(fromScheme.records.length, 1)
  assert.equal(fromScheme.records[0].designation, 'M 31')

  const legacyRawJson = JSON.stringify({
    version: '2.1',
    shortName: 'observing lists',
    defaultListOlud: 'ohos-observing',
    observingLists: {
      'ohos-observing': {
        name: '旧版二维码',
        objects: [{ designation: 'M 42' }],
      },
    },
  })
  assert.equal(m.isObservingShareLink(legacyRawJson), false)
  const fromLegacy = m.parseObservingImportText(legacyRawJson)
  assert.equal(fromLegacy.ok, true)
  assert.equal(fromLegacy.records.length, 1)
  assert.equal(fromLegacy.records[0].designation, 'M 42')
})

test('import resolver maps desktop designations to engine names and dedupes', async () => {
  const controller = new m.ObservingListController();
  controller.attachPort({
    requestWhenReady(_name, payload, onOk, onFailure) {
      if (payload.startsWith('M 31|')) {
        onOk({
          ok: true, keys: ['Andromeda Galaxy'], ids: ['M 31'],
          typeIds: ['galaxy'], types: ['星系'], items: ['仙女座星系'],
        });
      } else {
        onFailure({ ok: false });
      }
    },
  });
  const imported = [
    legacy('M 31', { designation: 'M 31', englishName: 'M 31' }),
    legacy('M 31', { designation: 'M 31', englishName: 'M 31' }),
    legacy('NGC 9999', { designation: 'NGC 9999', englishName: 'NGC 9999' }),
  ];
  const result = await new Promise((resolve) => controller.resolveImportedRecords(imported,
    (records, resolved, skipped) => resolve({ records, resolved, skipped })));
  assert.equal(result.resolved, 2);
  assert.equal(result.skipped, 1);
  assert.equal(result.records.length, 2);
  assert.equal(result.records[0].key, 'Andromeda Galaxy');
  assert.equal(result.records[0].catalogId, 'M 31');
  assert.equal(result.records[0].displayName, '仙女座星系');
  assert.equal(result.records[1].key, 'NGC 9999');
});

test('QR falls back to an empty list when the hero alone exceeds the byte budget', () => {
  const huge = 'A'.repeat(900)
  const hero = legacy('custom:huge', {
    custom: true, displayName: huge, designation: huge, hasManualCoords: true,
    raHours: 5.5, decDegrees: 10, observedAt: 1761304000000, observedAtOffsetMinutes: 480,
  })
  const qr = m.buildObservingQrContent([hero], hero.key, '观测记录')
  assert.equal(qr.included, 0)
  assert.equal(qr.truncated, true)
  assert.ok(qr.content.startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='))
  assert.ok(m.utf8Length(qr.content) <= 700)
  const parsed = m.parseObservingImportText(qr.content)
  assert.equal(parsed.ok, true)
  assert.equal(parsed.records.length, 0)
})

test('QR content keeps known targets minimal and caps custom targets at 3', () => {
  const observed = [];
  for (let i = 0; i < 12; i++) {
    observed.push(legacy('M ' + (i + 1), { observedAt: 1761304000000 + i * 1000, observedAtOffsetMinutes: 480 }));
  }
  for (let i = 0; i < 4; i++) {
    observed.push(legacy('custom:' + i, {
      custom: true, displayName: 'C' + i, designation: 'C' + i, hasManualCoords: true,
      raHours: 5.5 + i, decDegrees: -5 + i, observedAt: 1761305000000 + i * 1000, observedAtOffsetMinutes: 480,
    }));
  }
  const qr = m.buildObservingQrContent(observed, 'M 1', '观测记录');
  assert.ok(qr.truncated);
  assert.ok(qr.included <= qr.total);
  assert.ok(qr.content.startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='));
  const parsed = m.parseObservingImportText(qr.content);
  assert.equal(parsed.ok, true);
  const customCount = parsed.records.filter((item) => item.custom).length;
  assert.ok(customCount <= 3);
  assert.equal(parsed.records[0].designation, 'M 1');
  assert.equal(m.utf8Length(qr.content) <= 700, true);
});

test('share link payload includes planned targets, prioritizes observed, and round-trips', () => {
  const planned = legacy('M 42', { displayName: '猎户座大星云', catalogId: 'M 42', observedAt: -1 })
  const observed = legacy('Andromeda Galaxy', {
    englishName: 'Andromeda Galaxy', displayName: '仙女座星系', catalogId: 'M 31',
    observedAt: 1761304000000, observedAtOffsetMinutes: 480,
  })
  assert.equal(
    m.buildObservingShareLinkPayload([], '', '观测记录', (r) => r.displayName, (n) => n, (n, c) => `${n} (${c})`, '星象仪'),
    null
  )
  const payload = m.buildObservingShareLinkPayload(
    [planned, observed],
    '',
    '观测记录',
    (r) => r.displayName || r.englishName,
    (n) => `${n} · 观测目标`,
    (n, c) => `${n} 等 ${c} 个观测目标`,
    '星象仪观测列表'
  )
  assert.ok(payload !== null)
  assert.equal(payload.included, 2)
  assert.equal(payload.total, 2)
  assert.equal(payload.truncated, false)
  assert.equal(payload.title, '仙女座星系 等 2 个观测目标')
  assert.equal(payload.description, '星象仪观测列表 · 仙女座星系 · 猎户座大星云')
  assert.ok(payload.url.startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='))
  const parsed = m.parseObservingImportText(payload.url)
  assert.equal(parsed.ok, true)
  assert.equal(parsed.records.length, 2)
  assert.equal(parsed.records[0].designation, 'M 31')
  assert.equal(parsed.records[1].designation, 'M 42')
})

test('single object focus share link encodes m=obj and round-trips to focus target', () => {
  const payload = m.buildObjectShareLinkPayload(
    'Saturn',
    '土星',
    '行星',
    ['双鱼座', '星等 0.6'],
    (name, typeText) => `${name} · ${typeText}`,
    '星象仪天体定位分享'
  )
  assert.ok(payload !== null)
  assert.equal(payload.kind, 'object')
  assert.equal(payload.leadName, '土星')
  assert.equal(payload.title, '土星 · 行星')
  assert.equal(payload.description, '星象仪天体定位分享 · 行星 · 双鱼座 · 星等 0.6')
  assert.ok(payload.url.startsWith(m.OBSERVING_SHARE_LINK_BASE + '?d='))

  const focus = m.parseObservingFocusLink(payload.url)
  assert.ok(focus !== null)
  assert.equal(focus.query, 'Saturn')
  assert.equal(focus.displayName, '土星')
  assert.equal(focus.objectType, '行星')
  assert.equal(focus.jd, -1)

  // 带模拟儒略日 j 时完整往返保留（用于日食/过境等模拟时刻跨端同步）
  const simJd = 2461017.50764
  const simPayload = m.buildObjectShareLinkPayload(
    'Hubble Space Telescope',
    '哈勃空间望远镜',
    '人造卫星',
    [],
    (name, typeText) => `${name} · ${typeText}`,
    '星象仪天体定位分享',
    simJd
  )
  const simFocus = m.parseObservingFocusLink(simPayload.url)
  assert.ok(simFocus !== null)
  assert.equal(simFocus.query, 'Hubble Space Telescope')
  assert.ok(Math.abs(simFocus.jd - simJd) < 0.00002)

  // 普通观测列表链接不误判为单天体定位
  const listQr = m.buildObservingQrContent([legacy('M 42')], 'M 42', '观测记录')
  assert.equal(m.parseObservingFocusLink(listQr.content), null)
})
