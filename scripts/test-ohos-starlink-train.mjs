import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

import {
  clearGridPassCache,
  detectStarlinkTrains,
  getUpcomingPassesForGrid,
  parseGpCsvText,
  selectBestTrainPassesPerNight,
} from '../deploy/push-service/satellite-pass.mjs';

const etsRoot = new URL('../harmonyos/ets-source/', import.meta.url);
const loadTs = (relPath) =>
  stripTypeScriptTypes(
    fs.readFileSync(new URL(relPath, etsRoot), 'utf8')
      .replace(/^import[\s\S]*?from ['"][^'"]+['"]\s*\r?\n?/gm, '')
      .replaceAll('export ', ''),
  );

const filterFns = new Function(
  loadTs('common/derive/satelliteNames.ts') +
    loadTs('state/AstronomyCalendarFilter.ts') +
    ';return { parseTonightSatellitePassesToCalendarEvents, isHighlightCalendarEvent };',
)();

function buildGpCsv(rows) {
  const header =
    'OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT';
  const lines = [header];
  for (const r of rows) {
    lines.push(
      [
        r.name,
        r.objectId,
        r.epochIso,
        r.meanMotion.toFixed(8),
        r.ecc.toFixed(7),
        r.incDeg.toFixed(4),
        r.raanDeg.toFixed(4),
        r.argpDeg.toFixed(4),
        r.maDeg.toFixed(4),
        0,
        'U',
        r.norad,
        999,
        r.rev,
        (r.bstar ?? 0.0001).toFixed(6),
        '0.00001',
        '0',
      ].join(','),
    );
  }
  return lines.join('\n') + '\n';
}

function makeFreshTrainRows({
  batch = '2026-299',
  count = 22,
  baseNorad = 79000,
  refMs = Date.UTC(2026, 11, 8, 12, 0, 0),
  startUDeg = 100,
  arcDeg = 18,
  rev = 26,
  incDeg = 53.16,
  raanDeg = 215.4,
  meanMotion = 15.68,
  staggerEpochHours = true,
}) {
  const rows = [];
  for (let i = 0; i < count; i++) {
    // Stagger per-sat epochs by up to 4 hours like real CelesTrak GP feeds
    const dtHours = staggerEpochHours ? (i % 5) * -0.9 : 0;
    const epochMs = refMs + dtHours * 3600 * 1000;
    const targetUDeg = (startUDeg + (arcDeg * i) / Math.max(1, count - 1)) % 360;
    const argpDeg = 90.0;
    // Back-propagate u to epochMs so propagating forward to refMs recovers targetUDeg exactly
    const dtDaysToRef = (refMs - epochMs) / 86400000;
    const uAtEpoch = (((targetUDeg - meanMotion * 360 * dtDaysToRef) % 360) + 360) % 360;
    const maDeg = (((uAtEpoch - argpDeg) % 360) + 360) % 360;
    const piece = i < 26 ? String.fromCharCode(65 + i) : `A${String.fromCharCode(65 + (i - 26))}`;
    rows.push({
      name: `STARLINK-${36000 + i}`,
      objectId: `${batch}${piece}`,
      epochIso: new Date(epochMs).toISOString().replace('Z', ''),
      meanMotion,
      ecc: 0.00025,
      incDeg: incDeg + (i % 3) * 0.02,
      raanDeg: (raanDeg + (i % 4) * 0.05) % 360,
      argpDeg,
      maDeg,
      norad: String(baseNorad + i),
      rev: rev + (i % 3),
    });
  }
  return rows;
}

test('detectStarlinkTrains detects freshly-launched tight cluster despite staggered epochs and identifies lead satellite', () => {
  const refMs = Date.UTC(2026, 11, 8, 12, 0, 0);
  const trainRows = makeFreshTrainRows({
    batch: '2026-299',
    count: 22,
    baseNorad: 79000,
    refMs,
    startUDeg: 350, // tests 360° -> 0° wrap-around!
    arcDeg: 18,
    rev: 24,
  });
  // Add a dispersed older Starlink shell (must be ignored)
  const dispersedRows = makeFreshTrainRows({
    batch: '2026-200',
    count: 20,
    baseNorad: 78000,
    refMs,
    startUDeg: 0,
    arcDeg: 320,
    rev: 420,
  });
  // Add a stale batch > 7 days old (must be ignored)
  const staleRows = makeFreshTrainRows({
    batch: '2026-288',
    count: 15,
    baseNorad: 78500,
    refMs: refMs - 10 * 86400000,
    startUDeg: 20,
    arcDeg: 12,
    rev: 15,
  });

  const csv = buildGpCsv([...trainRows, ...dispersedRows, ...staleRows]);
  const parsed = parseGpCsvText(csv);
  const trains = detectStarlinkTrains(parsed, refMs + 3600 * 1000);

  assert.equal(trains.length, 1);
  assert.equal(trains[0].batch, '2026-299');
  assert.equal(trains[0].trainCount, 22);
  // Lead satellite is index 21 (u = 350 + 18 = 8° mod 360, furthest ahead in the arc)
  assert.equal(trains[0].leadNorad, '79021');
  assert.equal(trains[0].leadName, 'STARLINK-36021');
  assert.ok(trains[0].arcSpanDeg >= 17.5 && trains[0].arcSpanDeg <= 18.5);
  assert.ok(trains[0].trainSpanSec >= 240 && trains[0].trainSpanSec <= 310);
});

test('detectStarlinkTrains caps active trains at 2 sorted by newest rev', () => {
  const refMs = Date.UTC(2026, 11, 8, 12, 0, 0);
  const t1 = makeFreshTrainRows({ batch: '2026-291', baseNorad: 79100, refMs, rev: 110, count: 14 });
  const t2 = makeFreshTrainRows({ batch: '2026-295', baseNorad: 79200, refMs, rev: 18, count: 18 });
  const t3 = makeFreshTrainRows({ batch: '2026-293', baseNorad: 79300, refMs, rev: 55, count: 16 });

  const trains = detectStarlinkTrains(parseGpCsvText(buildGpCsv([...t1, ...t2, ...t3])), refMs);
  assert.equal(trains.length, 2);
  assert.deepEqual(
    trains.map((t) => t.batch),
    ['2026-295', '2026-293'],
  );
});

test('selectBestTrainPassesPerNight keeps at most 1 highest-elevation pass per 16h night window', () => {
  const t0 = Date.UTC(2026, 11, 8, 11, 0, 0);
  const passes = [
    { peakMs: t0, maxElDeg: 24.5, trainBatch: '2026-299' },
    { peakMs: t0 + 95 * 60000, maxElDeg: 61.2, trainBatch: '2026-299' }, // same evening, better!
    { peakMs: t0 + 9 * 3600000, maxElDeg: 33.0, trainBatch: '2026-299' }, // predawn same night (<16h)
    { peakMs: t0 + 24 * 3600000, maxElDeg: 48.0, trainBatch: '2026-299' }, // next night
  ];
  const kept = selectBestTrainPassesPerNight(passes);
  assert.equal(kept.length, 2);
  assert.equal(kept[0].maxElDeg, 61.2);
  assert.equal(kept[1].maxElDeg, 48.0);
});

test('getUpcomingPassesForGrid computes visible >=20° Starlink Train passes with night throttling', () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'starlink-train-test-'));
  try {
    const refMs = Date.UTC(2026, 11, 8, 0, 0, 0);
    // Construct a fresh 53° inclination Starlink train at 320 km altitude; scan 48h across mid-latitude Beijing (39.9°N, 116.4°E)
    const trainRows = makeFreshTrainRows({
      batch: '2026-299',
      count: 20,
      baseNorad: 79500,
      refMs,
      startUDeg: 40,
      arcDeg: 15,
      rev: 20,
      incDeg: 53.2,
      // On Dec 8 (Sun RA ~255°), RAAN ~310° places the ascending/descending passes right across evening/morning twilight!
      raanDeg: 310.0,
      meanMotion: 15.82,
    });
    const csvPath = path.join(tmpDir, 'starlink.csv');
    const missingPath = path.join(tmpDir, 'missing.3le');
    fs.writeFileSync(csvPath, buildGpCsv(trainRows), 'utf8');

    clearGridPassCache();
    // Try a few longitudes to guarantee at least one twilight sunlit pass >= 20° within 48h
    let foundTrainPasses = [];
    for (const lon of [0, 60, 116.4, -75, -120]) {
      clearGridPassCache();
      const passes = getUpcomingPassesForGrid(40.0, lon, refMs, {
        stationsPath: missingPath,
        visualPath: missingPath,
        starlinkPath: csvPath,
        last30Path: missingPath,
        horizonHours: 48,
      });
      if (passes.length > 0) {
        foundTrainPasses = passes;
        break;
      }
    }

    assert.ok(foundTrainPasses.length >= 1, 'Expected at least 1 visible >=20° Starlink Train pass across test longitudes');
    for (const p of foundTrainPasses) {
      assert.equal(p.isStarlinkTrain, true);
      assert.equal(p.trainBatch, '2026-299');
      assert.equal(p.trainCount, 20);
      assert.ok(p.maxElDeg >= 20.0, `Expected maxElDeg >= 20, got ${p.maxElDeg}`);
      assert.ok(p.sunElDeg <= -6.0, `Expected sunElDeg <= -6, got ${p.sunElDeg}`);
    }
    // Verify 16h spacing between any two returned passes of the same batch
    for (let i = 1; i < foundTrainPasses.length; i++) {
      assert.ok(
        foundTrainPasses[i].peakMs - foundTrainPasses[i - 1].peakMs >= 16 * 3600000,
        'Expected >=16h spacing between train passes of the same batch',
      );
    }
  } finally {
    clearGridPassCache();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('parseTonightSatellitePassesToCalendarEvents formats Starlink Train cards cleanly in zh and en', () => {
  const peakAt = Date.UTC(2026, 11, 8, 12, 30, 0);
  const monthStart = Date.UTC(2026, 11, 1, 0, 0, 0);
  const monthEnd = Date.UTC(2027, 0, 1, 0, 0, 0);
  const raw = [
    {
      id: '79021',
      name: 'STARLINK-36021',
      englishName: 'STARLINK-36021',
      startAt: peakAt - 180000,
      peakAt,
      endAt: peakAt + 180000,
      peakJd: peakAt / 86400000 + 2440587.5,
      maxAlt: 54.3,
      startAz: 245,
      peakAz: 330,
      endAz: 62,
      mag: 2.3,
      rangeKm: 410,
      durationSec: 360,
      visible: true,
      isTrain: true,
      trainBatch: '2026-299',
      trainCount: 22,
      trainSpanSec: 270,
    },
  ];

  const zhEvents = filterFns.parseTonightSatellitePassesToCalendarEvents(raw, monthStart, monthEnd, 'zh-CN');
  assert.equal(zhEvents.length, 1);
  assert.equal(zhEvents[0].satArchetype, 'starlink_train');
  assert.equal(zhEvents[0].title, '星链列车过境（22 颗）· 最高 54°');
  assert.equal(zhEvents[0].target, 'STARLINK-36021');
  assert.ok(zhEvents[0].body.includes('2026-299'));
  assert.ok(zhEvents[0].body.includes('5 分钟'));
  assert.equal(filterFns.isHighlightCalendarEvent(zhEvents[0]), true);

  const enEvents = filterFns.parseTonightSatellitePassesToCalendarEvents(raw, monthStart, monthEnd, 'en-US');
  assert.equal(enEvents.length, 1);
  assert.equal(enEvents[0].title, 'Starlink Train (22) · Max 54°');
  assert.ok(enEvents[0].body.includes('batch 2026-299'));
});

test('AstronomySubscriptionFeedLoader includes high-value (>=20°) Starlink Train passes with 1-per-batch dedup', async () => {
  const calendar = loadTs('state/AstronomyCalendarEvent.ts');
  const loaderSrc = loadTs('capability/AstronomySubscriptionFeed.ets');
  const Loader = new Function(
    'I18n',
    'calendarText',
    'calendarSolarTermTitle',
    'calendarMoonPhaseTitle',
    calendar + loaderSrc + ';return AstronomySubscriptionFeedLoader',
  )({ getLanguage: () => 'zh-CN' }, (_l, zh) => zh, () => '节气', () => '月相');

  const from = Date.now();
  const passAt = from + 3600000;
  const trainAt1 = from + 7200000;
  const trainAt2 = from + 10800000;
  const trainLowAt = from + 14400000;

  const feed = new Loader({
    observer: async () => ({ key: 'earth:chosen:39.9,116.4,50', satelliteIds: ['25544'] }),
    request: async () => ({
      ok: true,
      satellitePasses: {
        satelliteId: '25544',
        name: 'ISS',
        englishName: 'ISS (ZARYA)',
        calculatedAt: new Date(from).toISOString(),
        orbitValid: true,
        dataStatus: 'local',
        passes: [{ startJD: passAt / 86400000 + 2440587.5, visible: true, ongoing: false, maxAltitude: 45 }],
      },
    }),
    starlinkTrainPasses: async () => [
      {
        id: '79021',
        englishName: 'STARLINK-36021',
        startAt: trainAt1 - 120000,
        peakAt: trainAt1,
        endAt: trainAt1 + 120000,
        maxAlt: 28,
        visible: true,
        isTrain: true,
        trainBatch: '2026-299',
        trainCount: 22,
      },
      {
        id: '79021',
        englishName: 'STARLINK-36021',
        startAt: trainAt2 - 120000,
        peakAt: trainAt2,
        endAt: trainAt2 + 120000,
        maxAlt: 63, // better pass in same batch -> should win!
        visible: true,
        isTrain: true,
        trainBatch: '2026-299',
        trainCount: 22,
      },
      {
        id: '79099',
        englishName: 'STARLINK-36099',
        startAt: trainLowAt - 120000,
        peakAt: trainLowAt,
        endAt: trainLowAt + 120000,
        maxAlt: 16, // below 20° -> must be rejected!
        visible: true,
        isTrain: true,
        trainBatch: '2026-298',
        trainCount: 15,
      },
    ],
  });

  const res = await feed.load('satellite', from, from + 48 * 3600000);
  assert.equal(res.events.length, 2);
  const trainEv = res.events.find((e) => e.satArchetype === 'starlink_train');
  assert.ok(trainEv);
  assert.equal(trainEv.title, '星链列车（22 颗）');
  assert.equal(trainEv.satMaxAlt, 63);
  assert.equal(trainEv.at, trainAt2);
  assert.equal(trainEv.target, 'STARLINK-36021');
});
