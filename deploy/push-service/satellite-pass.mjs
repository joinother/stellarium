import fs from 'node:fs';

const DEG2RAD = Math.PI / 180;
const RAD2DEG = 180 / Math.PI;
const TWO_PI = 2 * Math.PI;

// WGS84 / SGP4 near-Earth constants (Vallado / Hoots & Roehrich)
const MU = 398600.5; // km^3 / s^2
const RE = 6378.137; // km
const XKE = 60.0 / Math.sqrt((RE * RE * RE) / MU); // rad / min^1.5 -> ~0.07436691613317342
const TUMIN = 1.0 / XKE;
const J2 = 0.00108262998905;
const J3 = -0.00000253215306;
const J4 = -0.00000161098761;
const J3OJ2 = J3 / J2;
const FLATTENING = 1.0 / 298.257223563;
const E2 = FLATTENING * (2.0 - FLATTENING);
const MIN_PER_DAY = 1440.0;

export const DEFAULT_STATIONS_TLE_PATH = '/srv/tle-mirror/v1/catalogs/satellites/stations.3le';
export const DEFAULT_VISUAL_TLE_PATH = '/srv/tle-mirror/v1/catalogs/satellites/visual.3le';
export const DEFAULT_STARLINK_CSV_PATH = '/srv/tle-mirror/v1/catalogs/satellites/starlink.csv';
export const DEFAULT_LAST30_CSV_PATH = '/srv/tle-mirror/v1/catalogs/satellites/last-30-days.csv';

export const STARLINK_TRAIN_DEFAULTS = {
  maxActiveTrains: 2,
  minClusterCount: 8,
  maxRevAtEpoch: 160,
  maxEpochAgeDays: 7,
  maxIncSpreadDeg: 1.0,
  maxRaanSpreadDeg: 4.0,
  maxAlongTrackArcDeg: 45.0,
  minPassElevationDeg: 20.0,
  nightWindowMs: 16 * 3600 * 1000,
};

// Tracked bright space stations (matches HarmonyOS app client ['25544', '48274'] & Sky Guide bright stations)
export const TRACKED_STATIONS = [
  {
    norad: '25544',
    englishName: 'ISS (ZARYA)',
    zhName: '国际空间站 ISS',
    enName: 'ISS',
    stdMag: -1.8,
  },
  {
    norad: '48274',
    englishName: 'CSS (TIANHE)',
    zhName: '中国空间站 天宫',
    enName: 'Tiangong (CSS)',
    stdMag: 0.0,
  },
];

/**
 * Fuzz latitude/longitude to a 0.05° grid (~5 km), matching Sky Guide's 5 km privacy floor.
 */
export function fuzzCoord5km(value, minVal, maxVal) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return null;
  const clamped = Math.min(maxVal, Math.max(minVal, value));
  return Math.round(clamped * 20) / 20;
}

export function gridKeyFor5km(lat, lon) {
  return `${lat.toFixed(2)},${lon.toFixed(2)}`;
}

function parseTleExponential(str) {
  const s = String(str || '').trim();
  if (!s) return 0;
  // Format like " 80422-4" or "-17161-3" or " 00000+0" -> +/-0.80422e-4
  const m = s.match(/^([+-]?)(\d+)([+-]\d+)$/);
  if (!m) {
    const v = Number(s);
    return Number.isFinite(v) ? v : 0;
  }
  const sign = m[1] === '-' ? -1 : 1;
  const mantissa = Number(`0.${m[2]}`);
  const exp = Number(m[3]);
  return sign * mantissa * Math.pow(10, exp);
}

export function epochMsToJd(ms) {
  return ms / 86400000 + 2440587.5;
}

function tleEpochToJd(year2, dayOfYear) {
  const year = year2 < 57 ? 2000 + year2 : 1900 + year2;
  // Jan 0.0 UTC of year (i.e. Dec 31 00:00 of previous year) + dayOfYear
  const jan1Ms = Date.UTC(year, 0, 1, 0, 0, 0);
  const ms = jan1Ms + (dayOfYear - 1.0) * 86400000;
  return { jd: epochMsToJd(ms), epochMs: ms };
}

/**
 * Initialize an SGP4 near-Earth satellite record (Vallado 2006) from orbital elements.
 */
export function initSatrecFromElements({
  name,
  norad,
  jdsatepoch,
  epochMs,
  bstar,
  inclo,
  nodeo,
  ecco,
  argpo,
  mo,
  noKozai,
}) {
  if (
    !norad ||
    !Number.isFinite(jdsatepoch) ||
    !Number.isFinite(epochMs) ||
    !Number.isFinite(bstar) ||
    !Number.isFinite(inclo) ||
    !Number.isFinite(nodeo) ||
    !Number.isFinite(ecco) ||
    ecco < 0 ||
    ecco >= 1 ||
    !Number.isFinite(argpo) ||
    !Number.isFinite(mo) ||
    !Number.isFinite(noKozai) ||
    noKozai <= 0
  ) {
    return null;
  }

  // SGP4 initialization (Vallado 2006, near-Earth path: period < 225 min)
  const eccsq = ecco * ecco;
  const omeosq = 1.0 - eccsq;
  const rteosq = Math.sqrt(omeosq);
  const cosio = Math.cos(inclo);
  const cosio2 = cosio * cosio;

  const ak = Math.pow(XKE / noKozai, 2.0 / 3.0);
  const d1 = (0.75 * J2 * (3.0 * cosio2 - 1.0)) / (rteosq * omeosq);
  let del = d1 / (ak * ak);
  const adel = ak * (1.0 - del * del - del * (1.0 / 3.0 + (134.0 * del * del) / 81.0));
  del = d1 / (adel * adel);
  const no = noKozai / (1.0 + del);

  const ao = Math.pow(XKE / no, 2.0 / 3.0);
  const sinio = Math.sin(inclo);
  const po = ao * omeosq;
  const con42 = 1.0 - 5.0 * cosio2;
  const con41 = -con42 - cosio2 - cosio2;
  const posq = po * po;
  const rp = ao * (1.0 - ecco);
  if (rp < 1.0) return null;

  // Check near-earth (period < 225 min)
  if (TWO_PI / no >= 225.0) return null;

  const sfour = 78.0 / RE + 1.0;
  let qzms24 = Math.pow((120.0 - 78.0) / RE, 4.0);
  let sf = sfour;
  const perige = (rp - 1.0) * RE;
  if (perige < 156.0) {
    sf = perige - 78.0;
    if (perige < 98.0) sf = 20.0;
    qzms24 = Math.pow((120.0 - sf) / RE, 4.0);
    sf = sf / RE + 1.0;
  }

  const pinvsq = 1.0 / posq;
  const tsi = 1.0 / (ao - sf);
  const eta = ao * ecco * tsi;
  const etasq = eta * eta;
  const eeta = ecco * eta;
  const psisq = Math.abs(1.0 - etasq);
  const coef = qzms24 * Math.pow(tsi, 4.0);
  const coef1 = coef / Math.pow(psisq, 3.5);
  const c2 =
    coef1 *
    no *
    (ao * (1.0 + 1.5 * etasq + eeta * (4.0 + etasq)) +
      (0.375 * J2 * tsi * (3.0 * cosio2 - 1.0) * (8.0 + 3.0 * etasq * (8.0 + etasq))) /
        psisq);

  const c1 = bstar * c2;
  let c3 = 0.0;
  if (ecco > 1.0e-4) {
    c3 = (-2.0 * coef * tsi * J3OJ2 * no * sinio) / ecco;
  }
  const x1mth2 = 1.0 - cosio2;
  const c4 =
    2.0 *
    no *
    coef1 *
    ao *
    omeosq *
    (eta * (2.0 + 0.5 * etasq) +
      ecco * (0.5 + 2.0 * etasq) -
      (J2 * tsi * (-3.0 * (3.0 * cosio2 - 1.0) * (1.0 - 2.0 * eeta + etasq * (1.5 - 0.5 * eeta)) +
        0.75 * x1mth2 * (2.0 * etasq - eeta * (1.0 + etasq)) * Math.cos(2.0 * argpo))) /
        (ao * psisq));
  const c5 = 2.0 * coef1 * ao * omeosq * (1.0 + 2.75 * (etasq + eeta) + eeta * etasq);

  const cosio4 = cosio2 * cosio2;
  const temp1 = 1.5 * J2 * pinvsq * no;
  const temp2 = 0.5 * temp1 * J2 * pinvsq;
  const temp3 = -0.46875 * J4 * pinvsq * pinvsq * no;

  const mdot =
    no +
    0.5 * temp1 * rteosq * (3.0 * cosio2 - 1.0) +
    0.0625 * temp2 * rteosq * (13.0 - 78.0 * cosio2 + 137.0 * cosio4);
  const argpdot =
    -0.5 * temp1 * con42 +
    0.0625 * temp2 * (7.0 - 114.0 * cosio2 + 395.0 * cosio4) +
    temp3 * (3.0 - 36.0 * cosio2 + 49.0 * cosio4);
  const xhdot1 = -temp1 * cosio;
  const nodedot =
    xhdot1 +
    (0.5 * temp2 * (4.0 - 19.0 * cosio2) + 2.0 * temp3 * (3.0 - 7.0 * cosio2)) * cosio;

  const omgcof = bstar * c3 * Math.cos(argpo);
  let xmcof = 0.0;
  if (ecco > 1.0e-4) {
    xmcof = (-2.0 / 3.0) * coef * bstar / eeta;
  }
  const nodecf = 3.5 * omeosq * xhdot1 * c1;
  const t2cof = 1.5 * c1;
  const xlcof =
    Math.abs(cosio + 1.0) > 1.5e-12
      ? (-0.25 * J3OJ2 * sinio * (3.0 + 5.0 * cosio)) / (1.0 + cosio)
      : (-0.25 * J3OJ2 * sinio * (3.0 + 5.0 * cosio)) / 1.5e-12;
  const aycof = -0.5 * J3OJ2 * sinio;
  const delmo = Math.pow(1.0 + eta * Math.cos(mo), 3.0);
  const sinmao = Math.sin(mo);
  const x7thm1 = 7.0 * cosio2 - 1.0;

  let isimp = false;
  let d2 = 0.0;
  let d3 = 0.0;
  let d4 = 0.0;
  let t3cof = 0.0;
  let t4cof = 0.0;
  let t5cof = 0.0;
  if (ao * (1.0 - ecco) < 220.0 / RE + 1.0) {
    isimp = true;
  } else {
    const c1sq = c1 * c1;
    d2 = 4.0 * ao * tsi * c1sq;
    const temp = (d2 * tsi * c1) / 3.0;
    d3 = (17.0 * ao + sf) * temp;
    d4 = 0.5 * temp * ao * tsi * (221.0 * ao + 31.0 * sf) * c1;
    t3cof = d2 + 2.0 * c1sq;
    t4cof = 0.25 * (3.0 * d3 + c1 * (12.0 * d2 + 10.0 * c1sq));
    t5cof = 0.2 * (3.0 * d4 + 12.0 * c1 * d3 + 6.0 * d2 * d2 + 15.0 * c1sq * (2.0 * d2 + c1sq));
  }

  return {
    norad,
    name: String(name || '').trim(),
    jdsatepoch,
    epochMs,
    bstar,
    inclo,
    nodeo,
    ecco,
    argpo,
    mo,
    no,
    cosio,
    sinio,
    con41,
    x1mth2,
    x7thm1,
    mdot,
    argpdot,
    nodedot,
    omgcof,
    xmcof,
    nodecf,
    t2cof,
    t3cof,
    t4cof,
    t5cof,
    xlcof,
    aycof,
    delmo,
    sinmao,
    eta,
    c1,
    c4,
    c5,
    d2,
    d3,
    d4,
    isimp,
  };
}

/**
 * Parse a TLE pair into an SGP4 near-Earth satellite record (Vallado sgp4init).
 */
export function parseTleToSatrec(name, line1, line2) {
  if (!line1 || !line2 || !line1.startsWith('1 ') || !line2.startsWith('2 ')) {
    return null;
  }
  const norad = line1.slice(2, 7).trim();
  const epochYr = Number(line1.slice(18, 20).trim());
  const epochDays = Number(line1.slice(20, 32).trim());
  const bstar = parseTleExponential(line1.slice(53, 61));

  const inclo = Number(line2.slice(8, 16).trim()) * DEG2RAD;
  const nodeo = Number(line2.slice(17, 25).trim()) * DEG2RAD;
  const ecco = Number(`0.${line2.slice(26, 33).trim()}`);
  const argpo = Number(line2.slice(34, 42).trim()) * DEG2RAD;
  const mo = Number(line2.slice(43, 51).trim()) * DEG2RAD;
  const noKozai = (Number(line2.slice(52, 63).trim()) * TWO_PI) / MIN_PER_DAY; // rad/min

  if (!Number.isFinite(epochYr) || !Number.isFinite(epochDays)) {
    return null;
  }
  const { jd: jdsatepoch, epochMs } = tleEpochToJd(epochYr, epochDays);
  return initSatrecFromElements({
    name,
    norad,
    jdsatepoch,
    epochMs,
    bstar,
    inclo,
    nodeo,
    ecco,
    argpo,
    mo,
    noKozai,
  });
}

/**
 * Parse a CelesTrak GP CSV row object into an SGP4 near-Earth satellite record.
 */
export function parseGpCsvRowToSatrec(row) {
  if (!row || !row.norad || !Number.isFinite(row.epochMs)) return null;
  return initSatrecFromElements({
    name: row.name,
    norad: row.norad,
    jdsatepoch: epochMsToJd(row.epochMs),
    epochMs: row.epochMs,
    bstar: Number.isFinite(row.bstar) ? row.bstar : 0,
    inclo: row.incDeg * DEG2RAD,
    nodeo: row.raanDeg * DEG2RAD,
    ecco: row.ecc,
    argpo: row.argpDeg * DEG2RAD,
    mo: row.maDeg * DEG2RAD,
    noKozai: (row.meanMotion * TWO_PI) / MIN_PER_DAY,
  });
}

/**
 * Parse CelesTrak GP CSV text (starlink.csv / last-30-days.csv) into structured orbital records.
 */
export function parseGpCsvText(csvText) {
  const lines = String(csvText || '').split(/\r?\n/);
  if (lines.length < 2) return [];
  const header = lines[0].split(',').map((h) => h.trim().toUpperCase());
  const idx = {
    name: header.indexOf('OBJECT_NAME'),
    objectId: header.indexOf('OBJECT_ID'),
    epoch: header.indexOf('EPOCH'),
    meanMotion: header.indexOf('MEAN_MOTION'),
    ecc: header.indexOf('ECCENTRICITY'),
    inc: header.indexOf('INCLINATION'),
    raan: header.indexOf('RA_OF_ASC_NODE'),
    argp: header.indexOf('ARG_OF_PERICENTER'),
    ma: header.indexOf('MEAN_ANOMALY'),
    norad: header.indexOf('NORAD_CAT_ID'),
    rev: header.indexOf('REV_AT_EPOCH'),
    bstar: header.indexOf('BSTAR'),
  };
  if (idx.name < 0 || idx.objectId < 0 || idx.epoch < 0 || idx.norad < 0 || idx.meanMotion < 0) {
    return [];
  }

  const out = [];
  for (let i = 1; i < lines.length; i++) {
    const raw = lines[i].trim();
    if (!raw) continue;
    const cols = raw.split(',');
    const name = (cols[idx.name] || '').trim();
    if (!name.toUpperCase().startsWith('STARLINK-')) continue;
    const objectId = (cols[idx.objectId] || '').trim();
    const epochStr = (cols[idx.epoch] || '').trim();
    const epochMs = Date.parse(/(?:Z|[+-]\d{2}:\d{2})$/.test(epochStr) ? epochStr : `${epochStr}Z`);
    const norad = (cols[idx.norad] || '').trim();
    const meanMotion = Number(cols[idx.meanMotion]);
    const ecc = Number(cols[idx.ecc]);
    const incDeg = Number(cols[idx.inc]);
    const raanDeg = Number(cols[idx.raan]);
    const argpDeg = Number(cols[idx.argp]);
    const maDeg = Number(cols[idx.ma]);
    const rev = idx.rev >= 0 ? Number(cols[idx.rev]) : Number.NaN;
    const bstar = idx.bstar >= 0 ? Number(cols[idx.bstar]) : 0;

    if (
      !norad ||
      !Number.isFinite(epochMs) ||
      !Number.isFinite(meanMotion) ||
      meanMotion <= 0 ||
      !Number.isFinite(ecc) ||
      !Number.isFinite(incDeg) ||
      !Number.isFinite(raanDeg) ||
      !Number.isFinite(argpDeg) ||
      !Number.isFinite(maDeg)
    ) {
      continue;
    }
    out.push({
      name,
      objectId,
      epochMs,
      norad,
      meanMotion,
      ecc,
      incDeg,
      raanDeg,
      argpDeg,
      maDeg,
      rev: Number.isFinite(rev) ? rev : 99999,
      bstar: Number.isFinite(bstar) ? bstar : 0,
    });
  }
  return out;
}

function circularAngleDiffDeg(a, b) {
  let d = ((a - b) % 360 + 540) % 360 - 180;
  if (d < -180) d += 360;
  return Math.abs(d);
}

function circularSpanDeg(anglesDeg) {
  if (anglesDeg.length <= 1) return 0;
  const sorted = anglesDeg.map((a) => ((a % 360) + 360) % 360).sort((x, y) => x - y);
  let maxGap = 0;
  for (let i = 0; i < sorted.length; i++) {
    const next = i + 1 < sorted.length ? sorted[i + 1] : sorted[0] + 360;
    const gap = next - sorted[i];
    if (gap > maxGap) maxGap = gap;
  }
  return Math.max(0, 360 - maxGap);
}

/**
 * Detect active, freshly-launched Starlink Trains by physics-based common-epoch orbital clustering.
 * Only genuine tight "string of pearls" deployments qualify; dispersed operational shells are excluded.
 */
export function detectStarlinkTrains(rows, nowMs = Date.now(), opts = {}) {
  const cfg = { ...STARLINK_TRAIN_DEFAULTS, ...opts };
  // Deduplicate by NORAD keeping the freshest epoch
  const byNorad = new Map();
  for (const row of rows || []) {
    if (!row || !row.norad) continue;
    const prev = byNorad.get(row.norad);
    if (!prev || row.epochMs > prev.epochMs) {
      byNorad.set(row.norad, row);
    }
  }

  // Group STARLINK-* by COSPAR launch batch prefix (YYYY-NNN)
  const batches = new Map();
  for (const row of byNorad.values()) {
    if (!String(row.name || '').toUpperCase().startsWith('STARLINK-')) continue;
    const m = String(row.objectId || '').trim().match(/^(\d{4}-\d{3})[A-Z]+$/i);
    if (!m) continue;
    const batch = m[1];
    let list = batches.get(batch);
    if (!list) {
      list = [];
      batches.set(batch, list);
    }
    list.push(row);
  }

  const detected = [];
  const maxAgeMs = cfg.maxEpochAgeDays * 86400000;

  for (const [batch, list] of batches.entries()) {
    if (list.length < cfg.minClusterCount) continue;

    let latestEpochMs = -Infinity;
    let minRev = Infinity;
    for (const r of list) {
      if (r.epochMs > latestEpochMs) latestEpochMs = r.epochMs;
      if (r.rev < minRev) minRev = r.rev;
    }
    if (minRev > cfg.maxRevAtEpoch) continue;
    if (!Number.isFinite(latestEpochMs) || Math.abs(nowMs - latestEpochMs) > maxAgeMs) continue;

    // Median inclination & circular mean RAAN to reject stray non-coplanar pieces
    const incs = list.map((r) => r.incDeg).sort((a, b) => a - b);
    const medInc = incs[Math.floor(incs.length / 2)];
    let sinRaan = 0;
    let cosRaan = 0;
    for (const r of list) {
      sinRaan += Math.sin(r.raanDeg * DEG2RAD);
      cosRaan += Math.cos(r.raanDeg * DEG2RAD);
    }
    const meanRaanDeg = ((Math.atan2(sinRaan, cosRaan) * RAD2DEG) % 360 + 360) % 360;

    const coplanar = list.filter(
      (r) =>
        Math.abs(r.incDeg - medInc) <= cfg.maxIncSpreadDeg &&
        circularAngleDiffDeg(r.raanDeg, meanRaanDeg) <= cfg.maxRaanSpreadDeg,
    );
    if (coplanar.length < cfg.minClusterCount) continue;

    // Propagate every member's argument of latitude u = (argp + ma + n*360*dt) mod 360 to common t_ref
    const phased = coplanar
      .map((r) => {
        const dtDays = (latestEpochMs - r.epochMs) / 86400000.0;
        const uDeg = (((r.argpDeg + r.maDeg + r.meanMotion * 360.0 * dtDays) % 360) + 360) % 360;
        return { row: r, uDeg };
      })
      .sort((a, b) => a.uDeg - b.uDeg);

    // Circular sliding window for densest contiguous arc <= maxAlongTrackArcDeg
    const k = phased.length;
    const doubled = phased.concat(phased.map((p) => ({ row: p.row, uDeg: p.uDeg + 360.0 })));
    let bestCount = 0;
    let bestSpanDeg = Infinity;
    let bestStart = 0;
    let bestEnd = 0;

    let j = 0;
    for (let i = 0; i < k; i++) {
      if (j < i) j = i;
      while (j + 1 < i + k && doubled[j + 1].uDeg - doubled[i].uDeg <= cfg.maxAlongTrackArcDeg) {
        j += 1;
      }
      const count = j - i + 1;
      const spanDeg = doubled[j].uDeg - doubled[i].uDeg;
      if (count > bestCount || (count === bestCount && spanDeg < bestSpanDeg)) {
        bestCount = count;
        bestSpanDeg = spanDeg;
        bestStart = i;
        bestEnd = j;
      }
    }

    if (bestCount < cfg.minClusterCount) continue;

    const cluster = doubled.slice(bestStart, bestEnd + 1).map((p) => p.row);
    const clusterIncMin = Math.min(...cluster.map((r) => r.incDeg));
    const clusterIncMax = Math.max(...cluster.map((r) => r.incDeg));
    const clusterIncSpan = clusterIncMax - clusterIncMin;
    const clusterRaanSpan = circularSpanDeg(cluster.map((r) => r.raanDeg));
    if (clusterIncSpan > cfg.maxIncSpreadDeg || clusterRaanSpan > cfg.maxRaanSpreadDeg) continue;

    // Lead satellite is furthest ahead along-track (largest u in the contiguous window)
    const leadRow = doubled[bestEnd].row;
    const satrec = parseGpCsvRowToSatrec(leadRow);
    if (!satrec) continue;

    const degPerSec = (leadRow.meanMotion * 360.0) / 86400.0;
    const trainSpanSec = degPerSec > 0 ? Math.max(10, Math.round(bestSpanDeg / degPerSec)) : 60;

    detected.push({
      batch,
      leadNorad: leadRow.norad,
      leadName: leadRow.name,
      trainCount: bestCount,
      trainSpanSec,
      arcSpanDeg: Number(bestSpanDeg.toFixed(2)),
      incSpanDeg: Number(clusterIncSpan.toFixed(2)),
      raanSpanDeg: Number(clusterRaanSpan.toFixed(2)),
      minRev,
      latestEpochMs,
      satrec,
      meta: {
        norad: leadRow.norad,
        englishName: leadRow.name,
        zhName: `星链列车 (${bestCount} 颗)`,
        enName: `Starlink Train (${bestCount})`,
        stdMag: 2.5,
        isStarlinkTrain: true,
        trainBatch: batch,
        trainCount: bestCount,
        trainSpanSec,
      },
    });
  }

  detected.sort((a, b) => {
    if (a.minRev !== b.minRev) return a.minRev - b.minRev;
    if (a.arcSpanDeg !== b.arcSpanDeg) return a.arcSpanDeg - b.arcSpanDeg;
    return b.trainCount - a.trainCount;
  });

  return detected.slice(0, cfg.maxActiveTrains);
}

/**
 * Keep at most 1 best (highest peak elevation) visible pass per batch within each night window (default 16h).
 */
export function selectBestTrainPassesPerNight(passes, windowMs = STARLINK_TRAIN_DEFAULTS.nightWindowMs) {
  const sorted = (passes || []).slice().sort((a, b) => a.peakMs - b.peakMs);
  const kept = [];
  for (const pass of sorted) {
    if (kept.length === 0) {
      kept.push(pass);
      continue;
    }
    const prev = kept[kept.length - 1];
    if (pass.peakMs - prev.peakMs < windowMs) {
      if (pass.maxElDeg > prev.maxElDeg) {
        kept[kept.length - 1] = pass;
      }
    } else {
      kept.push(pass);
    }
  }
  return kept;
}

/**
 * Propagate satrec to epochMs; returns TEME position { x, y, z } in km, or null on decay/error.
 */
export function propagateSgp4(sat, ms) {
  const tsince = (ms - sat.epochMs) / 60000.0; // minutes since epoch

  const xmdf = sat.mo + sat.mdot * tsince;
  const argpdf = sat.argpo + sat.argpdot * tsince;
  const nodedf = sat.nodeo + sat.nodedot * tsince;

  let argpm = argpdf;
  let mm = xmdf;
  const t2 = tsince * tsince;
  const nodem = nodedf + sat.nodecf * t2;
  let tempa = 1.0 - sat.c1 * tsince;
  let tempe = sat.bstar * sat.c4 * tsince;
  let templ = sat.t2cof * t2;

  if (!sat.isimp) {
    const delomg = sat.omgcof * tsince;
    const delmtemp = 1.0 + sat.eta * Math.cos(xmdf);
    const delm = sat.xmcof * (delmtemp * delmtemp * delmtemp - sat.delmo);
    const temp = delomg + delm;
    mm = xmdf + temp;
    argpm = argpdf - temp;
    const t3 = t2 * tsince;
    const t4 = t3 * tsince;
    tempa = tempa - sat.d2 * t2 - sat.d3 * t3 - sat.d4 * t4;
    tempe = tempe + sat.bstar * sat.c5 * (Math.sin(mm) - sat.sinmao);
    templ = templ + sat.t3cof * t3 + t4 * (sat.t4cof + tsince * sat.t5cof);
  }

  const nm = sat.no;
  let am = Math.pow(XKE / nm, 2.0 / 3.0) * tempa * tempa;
  const em = sat.ecco - tempe;
  if (em >= 1.0 || em < -0.001 || am < 0.95) return null;
  const ecc = em < 1.0e-6 ? 1.0e-6 : em;

  mm = mm + sat.no * templ;
  let xlm = mm + argpm + nodem;
  const nodemNorm = ((nodem % TWO_PI) + TWO_PI) % TWO_PI;
  const argpmNorm = ((argpm % TWO_PI) + TWO_PI) % TWO_PI;
  xlm = ((xlm % TWO_PI) + TWO_PI) % TWO_PI;

  const sinim = sat.sinio;
  const cosim = sat.cosio;
  const ep = ecc;
  const xincp = sat.inclo;
  const argpp = argpmNorm;
  const nodep = nodemNorm;

  const axnl = ep * Math.cos(argpp);
  const temp = 1.0 / (am * (1.0 - ep * ep));
  const aynl = ep * Math.sin(argpp) + temp * sat.aycof;
  const xl = ((mm + argpp + nodep + temp * sat.xlcof * axnl) % TWO_PI + TWO_PI) % TWO_PI;

  // Solve Kepler's equation for u = E + omega
  const u = ((xl - nodep) % TWO_PI + TWO_PI) % TWO_PI;
  let eo1 = u;
  let sineo1 = 0.0;
  let coseo1 = 0.0;
  for (let i = 0; i < 10; i++) {
    sineo1 = Math.sin(eo1);
    coseo1 = Math.cos(eo1);
    const tem5 = 1.0 - coseo1 * axnl - sineo1 * aynl;
    const delta = (u - aynl * coseo1 + axnl * sineo1 - eo1) / tem5;
    const clamped = Math.abs(delta) >= 0.95 ? (delta > 0 ? 0.95 : -0.95) : delta;
    eo1 += clamped;
    if (Math.abs(clamped) < 1.0e-12) break;
  }

  // Short period preliminary quantities
  const ecose = axnl * coseo1 + aynl * sineo1;
  const esine = axnl * sineo1 - aynl * coseo1;
  const el2 = axnl * axnl + aynl * aynl;
  const pl = am * (1.0 - el2);
  if (pl < 0.0) return null;

  const rl = am * (1.0 - ecose);
  const betal = Math.sqrt(1.0 - el2);
  const temp2 = esine / (1.0 + betal);
  const sinu = (am / rl) * (sineo1 - aynl - axnl * temp2);
  const cosu = (am / rl) * (coseo1 - axnl + aynl * temp2);
  let su = Math.atan2(sinu, cosu);
  const sin2u = (cosu + cosu) * sinu;
  const cos2u = 1.0 - 2.0 * sinu * sinu;
  const t1 = 1.0 / pl;
  const t2j = 0.5 * J2 * t1;
  const t3j = t2j * t1;

  // Short period periodics
  const mrt = rl * (1.0 - 1.5 * t3j * betal * (3.0 * cosim * cosim - 1.0)) + 0.5 * t2j * sat.x1mth2 * cos2u;
  if (mrt < 1.0) return null;
  su = su - 0.25 * t3j * sat.x7thm1 * sin2u;
  const xnode = nodep + 1.5 * t3j * cosim * sin2u;
  const xinc = xincp + 1.5 * t3j * cosim * sinim * cos2u;

  // Orientation vectors
  const sinsu = Math.sin(su);
  const cossu = Math.cos(su);
  const snod = Math.sin(xnode);
  const cnod = Math.cos(xnode);
  const sini = Math.sin(xinc);
  const cosi = Math.cos(xinc);
  const xmx = -snod * cosi;
  const xmy = cnod * cosi;
  const ux = xmx * sinsu + cnod * cossu;
  const uy = xmy * sinsu + snod * cossu;
  const uz = sini * sinsu;

  const rKm = mrt * RE;
  return {
    x: rKm * ux,
    y: rKm * uy,
    z: rKm * uz,
  };
}

/**
 * Greenwich Mean Sidereal Time (IAU 1982, Vallado) in radians [0, 2*PI).
 */
export function gmstFromJd(jd) {
  const tut1 = (jd - 2451545.0) / 36525.0;
  let temp =
    -6.2e-6 * tut1 * tut1 * tut1 +
    0.093104 * tut1 * tut1 +
    (876600.0 * 3600.0 + 8640184.812866) * tut1 +
    67310.54841;
  temp = ((temp * DEG2RAD) / 240.0) % TWO_PI;
  if (temp < 0.0) temp += TWO_PI;
  return temp;
}

/**
 * Low-precision geocentric Solar position unit vector in ECI (accurate to ~0.01 deg).
 */
export function sunUnitVectorEci(jd) {
  const n = jd - 2451545.0;
  const L = ((280.460 + 0.9856474 * n) % 360 + 360) % 360;
  const g = (((357.528 + 0.9856003 * n) % 360 + 360) % 360) * DEG2RAD;
  const lambda = (L + 1.915 * Math.sin(g) + 0.020 * Math.sin(2.0 * g)) * DEG2RAD;
  const eps = (23.439 - 0.0000004 * n) * DEG2RAD;
  const cosL = Math.cos(lambda);
  const sinL = Math.sin(lambda);
  return {
    x: cosL,
    y: Math.cos(eps) * sinL,
    z: Math.sin(eps) * sinL,
  };
}

function observerEcef(latRad, lonRad, altKm = 0) {
  const sinLat = Math.sin(latRad);
  const cosLat = Math.cos(latRad);
  const N = RE / Math.sqrt(1.0 - E2 * sinLat * sinLat);
  return {
    x: (N + altKm) * cosLat * Math.cos(lonRad),
    y: (N + altKm) * cosLat * Math.sin(lonRad),
    z: (N * (1.0 - E2) + altKm) * sinLat,
  };
}

function eciToLookAngles(rEci, gmst, obsEcef, latRad, lonRad) {
  const cosG = Math.cos(gmst);
  const sinG = Math.sin(gmst);
  const ecefX = rEci.x * cosG + rEci.y * sinG;
  const ecefY = -rEci.x * sinG + rEci.y * cosG;
  const ecefZ = rEci.z;

  const dx = ecefX - obsEcef.x;
  const dy = ecefY - obsEcef.y;
  const dz = ecefZ - obsEcef.z;

  const sinLat = Math.sin(latRad);
  const cosLat = Math.cos(latRad);
  const sinLon = Math.sin(lonRad);
  const cosLon = Math.cos(lonRad);

  const south = sinLat * cosLon * dx + sinLat * sinLon * dy - cosLat * dz;
  const east = -sinLon * dx + cosLon * dy;
  const up = cosLat * cosLon * dx + cosLat * sinLon * dy + sinLat * dz;
  const rangeKm = Math.sqrt(south * south + east * east + up * up);
  const elRad = Math.asin(Math.max(-1, Math.min(1, up / rangeKm)));
  let azRad = Math.atan2(east, -south);
  if (azRad < 0) azRad += TWO_PI;

  return {
    elDeg: elRad * RAD2DEG,
    azDeg: azRad * RAD2DEG,
    rangeKm,
  };
}

function sunElevationDeg(sunEci, gmst, latRad, lonRad) {
  const cosG = Math.cos(gmst);
  const sinG = Math.sin(gmst);
  const sx = sunEci.x * cosG + sunEci.y * sinG;
  const sy = -sunEci.x * sinG + sunEci.y * cosG;
  const sz = sunEci.z;

  const sinLat = Math.sin(latRad);
  const cosLat = Math.cos(latRad);
  const sinLon = Math.sin(lonRad);
  const cosLon = Math.cos(lonRad);
  const up = cosLat * cosLon * sx + cosLat * sinLon * sy + sinLat * sz;
  return Math.asin(Math.max(-1, Math.min(1, up))) * RAD2DEG;
}

function isSatelliteSunlit(rEci, sunEci) {
  // Cylindrical Earth shadow model: sunlit if on day side (dot > 0) or outside Earth cylinder (perp > RE)
  const dot = rEci.x * sunEci.x + rEci.y * sunEci.y + rEci.z * sunEci.z;
  if (dot > 0) return true;
  const r2 = rEci.x * rEci.x + rEci.y * rEci.y + rEci.z * rEci.z;
  const perp2 = r2 - dot * dot;
  return perp2 > RE * RE;
}

function estimateVisualMagnitude(stdMag, rEci, obsEci, sunEci, rangeKm) {
  // Vector from satellite to observer
  const ox = obsEci.x - rEci.x;
  const oy = obsEci.y - rEci.y;
  const oz = obsEci.z - rEci.z;
  const olen = Math.sqrt(ox * ox + oy * oy + oz * oz) || 1;
  // Phase angle between Sun and observer as seen from satellite
  const cosPhase = Math.max(-1, Math.min(1, (ox * sunEci.x + oy * sunEci.y + oz * sunEci.z) / olen));
  const phase = Math.acos(cosPhase);
  const phaseFunc = Math.max(0.05, (Math.sin(phase) + (Math.PI - phase) * Math.cos(phase)) / Math.PI);
  return stdMag + 5.0 * Math.log10(Math.max(100, rangeKm) / 1000.0) - 2.5 * Math.log10(phaseFunc);
}

export function compassDirection(azDeg, isZh = true) {
  const dirsZh = ['北', '东北', '东', '东南', '南', '西南', '西', '西北'];
  const dirsEn = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  const idx = Math.round((((azDeg % 360) + 360) % 360) / 45) % 8;
  return isZh ? dirsZh[idx] : dirsEn[idx];
}

export function parse3leText(text) {
  const lines = String(text || '')
    .split(/\r?\n/)
    .map((l) => l.trimEnd())
    .filter((l) => l.trim().length > 0);
  const map = new Map();
  for (let i = 0; i < lines.length; i++) {
    const cur = lines[i];
    if (cur.startsWith('1 ') && i + 1 < lines.length && lines[i + 1].startsWith('2 ')) {
      const prev = i > 0 && !lines[i - 1].startsWith('1 ') && !lines[i - 1].startsWith('2 ')
        ? lines[i - 1].trim()
        : '';
      const sat = parseTleToSatrec(prev, cur, lines[i + 1]);
      if (sat) map.set(sat.norad, sat);
      i += 1;
    }
  }
  return map;
}

let cachedTleState = {
  mtimeKey: '',
  satrecs: new Map(),
};

export function loadTrackedStationSatrecs(
  stationsPath = DEFAULT_STATIONS_TLE_PATH,
  visualPath = DEFAULT_VISUAL_TLE_PATH,
) {
  let mtimeKey = '';
  for (const p of [stationsPath, visualPath]) {
    try {
      const st = fs.statSync(p);
      mtimeKey += `${p}:${st.mtimeMs}|`;
    } catch {
      mtimeKey += `${p}:missing|`;
    }
  }
  if (mtimeKey === cachedTleState.mtimeKey && cachedTleState.satrecs.size > 0) {
    return cachedTleState;
  }

  const combined = new Map();
  for (const p of [visualPath, stationsPath]) {
    try {
      if (!fs.existsSync(p)) continue;
      const parsed = parse3leText(fs.readFileSync(p, 'utf8'));
      for (const [norad, rec] of parsed.entries()) {
        combined.set(norad, rec);
      }
    } catch {
      // ignore missing/unreadable fallback file
    }
  }

  const tracked = new Map();
  for (const meta of TRACKED_STATIONS) {
    const rec = combined.get(meta.norad);
    if (rec) {
      tracked.set(meta.norad, { meta, satrec: rec });
    }
  }
  cachedTleState = { mtimeKey, satrecs: tracked };
  return cachedTleState;
}

let cachedStarlinkTrainState = {
  mtimeKey: '',
  computedAt: 0,
  trains: [],
};
const TRAIN_CACHE_TTL_MS = 15 * 60 * 1000;

export function loadActiveStarlinkTrains(
  starlinkPath = DEFAULT_STARLINK_CSV_PATH,
  last30Path = DEFAULT_LAST30_CSV_PATH,
  nowMs = Date.now(),
) {
  let mtimeKey = '';
  for (const p of [starlinkPath, last30Path]) {
    try {
      const st = fs.statSync(p);
      mtimeKey += `${p}:${st.mtimeMs}|`;
    } catch {
      mtimeKey += `${p}:missing|`;
    }
  }
  if (
    mtimeKey === cachedStarlinkTrainState.mtimeKey &&
    nowMs - cachedStarlinkTrainState.computedAt < TRAIN_CACHE_TTL_MS
  ) {
    return cachedStarlinkTrainState;
  }

  const rows = [];
  for (const p of [starlinkPath, last30Path]) {
    try {
      if (!fs.existsSync(p)) continue;
      rows.push(...parseGpCsvText(fs.readFileSync(p, 'utf8')));
    } catch {
      // ignore missing/unreadable file
    }
  }

  const trains = detectStarlinkTrains(rows, nowMs);
  cachedStarlinkTrainState = {
    mtimeKey,
    computedAt: nowMs,
    trains,
  };
  return cachedStarlinkTrainState;
}

/**
 * Evaluate a satellite at ms from observer (latDeg, lonDeg).
 */
function sampleAt(satrec, stdMag, ms, obsEcef, latRad, lonRad) {
  const rEci = propagateSgp4(satrec, ms);
  if (!rEci) return null;
  const jd = epochMsToJd(ms);
  const gmst = gmstFromJd(jd);
  const look = eciToLookAngles(rEci, gmst, obsEcef, latRad, lonRad);
  const sunEci = sunUnitVectorEci(jd);
  const sunElDeg = sunElevationDeg(sunEci, gmst, latRad, lonRad);
  const sunlit = isSatelliteSunlit(rEci, sunEci);
  const visible = look.elDeg >= 0 && sunlit && sunElDeg <= -6.0;
  let estMag = stdMag;
  if (visible) {
    const cosG = Math.cos(gmst);
    const sinG = Math.sin(gmst);
    const obsEci = {
      x: obsEcef.x * cosG - obsEcef.y * sinG,
      y: obsEcef.x * sinG + obsEcef.y * cosG,
      z: obsEcef.z,
    };
    estMag = estimateVisualMagnitude(stdMag, rEci, obsEci, sunEci, look.rangeKm);
  }
  return {
    ms,
    elDeg: look.elDeg,
    azDeg: look.azDeg,
    rangeKm: look.rangeKm,
    sunElDeg,
    sunlit,
    visible,
    estMag,
  };
}

/**
 * Compute upcoming visible passes for one satellite at a 5 km grid cell.
 */
export function computeVisiblePassesForSatellite(
  meta,
  satrec,
  latDeg,
  lonDeg,
  nowMs = Date.now(),
  horizonHours = 26,
  minPeakElDeg = 10.0,
) {
  const latRad = latDeg * DEG2RAD;
  const lonRad = lonDeg * DEG2RAD;
  const obsEcef = observerEcef(latRad, lonRad, 0);

  const startMs = nowMs - 10 * 60000;
  const endMs = nowMs + horizonHours * 3600000;
  const coarseStepMs = 30 * 1000;
  const passes = [];

  let inAbove = false;
  let segStartMs = 0;
  let segPeakEl = -90;
  let segPeakMs = 0;
  let segHasVisible = false;

  for (let t = startMs; t <= endMs; t += coarseStepMs) {
    const s = sampleAt(satrec, meta.stdMag, t, obsEcef, latRad, lonRad);
    if (!s) continue;

    if (s.elDeg > 0) {
      if (!inAbove) {
        inAbove = true;
        segStartMs = t - coarseStepMs;
        segPeakEl = s.elDeg;
        segPeakMs = t;
        segHasVisible = s.visible;
      } else {
        if (s.elDeg > segPeakEl) {
          segPeakEl = s.elDeg;
          segPeakMs = t;
        }
        if (s.visible) segHasVisible = true;
      }
    } else if (inAbove) {
      const segEndMs = t;
      inAbove = false;
      if (segHasVisible && segPeakEl >= minPeakElDeg) {
        const refined = refineVisiblePass(meta, satrec, obsEcef, latRad, lonRad, segStartMs, segEndMs, minPeakElDeg);
        if (refined && refined.peakMs > nowMs - 5 * 60000) {
          passes.push(refined);
        }
      }
    }
  }

  return passes;
}

function refineVisiblePass(meta, satrec, obsEcef, latRad, lonRad, segStartMs, segEndMs, minPeakElDeg) {
  let riseSample = null;
  let setSample = null;
  let bestVis = null;
  let bestGeom = null;

  for (let t = segStartMs; t <= segEndMs; t += 5000) {
    const s = sampleAt(satrec, meta.stdMag, t, obsEcef, latRad, lonRad);
    if (!s) continue;
    if (s.elDeg >= 0) {
      if (!riseSample) riseSample = s;
      setSample = s;
      if (!bestGeom || s.elDeg > bestGeom.elDeg) bestGeom = s;
      if (s.visible && (!bestVis || s.elDeg > bestVis.elDeg)) bestVis = s;
    }
  }

  if (!bestVis || bestVis.elDeg < minPeakElDeg || !riseSample || !setSample) {
    return null;
  }

  // Refine visible peak to 1-second resolution
  let exactPeak = bestVis;
  for (let t = bestVis.ms - 5000; t <= bestVis.ms + 5000; t += 1000) {
    const s = sampleAt(satrec, meta.stdMag, t, obsEcef, latRad, lonRad);
    if (s && s.visible && s.elDeg > exactPeak.elDeg) {
      exactPeak = s;
    }
  }

  const passOut = {
    norad: meta.norad,
    englishName: meta.englishName,
    zhName: meta.zhName,
    enName: meta.enName,
    riseMs: riseSample.ms,
    peakMs: exactPeak.ms,
    setMs: setSample.ms,
    maxElDeg: Number(exactPeak.elDeg.toFixed(1)),
    peakAzDeg: Number(exactPeak.azDeg.toFixed(1)),
    riseAzDeg: Number(riseSample.azDeg.toFixed(1)),
    setAzDeg: Number(setSample.azDeg.toFixed(1)),
    estMag: Number(exactPeak.estMag.toFixed(1)),
    sunElDeg: Number(exactPeak.sunElDeg.toFixed(1)),
  };
  if (meta.isStarlinkTrain) {
    passOut.isStarlinkTrain = true;
    passOut.trainBatch = meta.trainBatch;
    passOut.trainCount = meta.trainCount;
    passOut.trainSpanSec = meta.trainSpanSec;
  }
  return passOut;
}

const gridPassCache = new Map();
const GRID_CACHE_TTL_MS = 30 * 60 * 1000;

export function getUpcomingPassesForGrid(
  latDeg,
  lonDeg,
  nowMs = Date.now(),
  opts = {},
) {
  const fLat = fuzzCoord5km(latDeg, -90, 90);
  const fLon = fuzzCoord5km(lonDeg, -180, 180);
  if (fLat === null || fLon === null) return [];

  const stationsPath = opts.stationsPath || DEFAULT_STATIONS_TLE_PATH;
  const visualPath = opts.visualPath || DEFAULT_VISUAL_TLE_PATH;
  const starlinkPath = opts.starlinkPath !== undefined ? opts.starlinkPath : DEFAULT_STARLINK_CSV_PATH;
  const last30Path = opts.last30Path !== undefined ? opts.last30Path : DEFAULT_LAST30_CSV_PATH;
  const horizonHours = opts.horizonHours || 26;
  const tleState = loadTrackedStationSatrecs(stationsPath, visualPath);
  const trainState = loadActiveStarlinkTrains(starlinkPath, last30Path, nowMs);
  if (tleState.satrecs.size === 0 && trainState.trains.length === 0) return [];

  const combinedMtimeKey = `${tleState.mtimeKey}#${trainState.mtimeKey}`;
  const key = gridKeyFor5km(fLat, fLon);
  const cached = gridPassCache.get(key);
  if (
    cached &&
    cached.tleKey === combinedMtimeKey &&
    nowMs - cached.computedAt < GRID_CACHE_TTL_MS
  ) {
    return cached.passes.filter((p) => p.peakMs > nowMs - 5 * 60000);
  }

  const passes = [];
  for (const { meta, satrec } of tleState.satrecs.values()) {
    const satPasses = computeVisiblePassesForSatellite(
      meta,
      satrec,
      fLat,
      fLon,
      nowMs,
      horizonHours,
      10.0,
    );
    passes.push(...satPasses);
  }

  // Active Starlink Trains: strict visible >= 20° threshold, max 1 best pass per batch per 16h night window
  for (const train of trainState.trains) {
    const rawTrainPasses = computeVisiblePassesForSatellite(
      train.meta,
      train.satrec,
      fLat,
      fLon,
      nowMs,
      horizonHours,
      STARLINK_TRAIN_DEFAULTS.minPassElevationDeg,
    );
    const bestTrainPasses = selectBestTrainPassesPerNight(
      rawTrainPasses,
      STARLINK_TRAIN_DEFAULTS.nightWindowMs,
    );
    passes.push(...bestTrainPasses);
  }

  passes.sort((a, b) => a.peakMs - b.peakMs);

  gridPassCache.set(key, {
    tleKey: combinedMtimeKey,
    computedAt: nowMs,
    passes,
  });

  // Cap cache size to prevent unbounded growth on memory-constrained ECS
  if (gridPassCache.size > 2000) {
    const oldestKey = gridPassCache.keys().next().value;
    if (oldestKey !== undefined) gridPassCache.delete(oldestKey);
  }

  return passes;
}

export function hasCachedGrid(latDeg, lonDeg, nowMs = Date.now(), opts = {}) {
  const fLat = fuzzCoord5km(latDeg, -90, 90);
  const fLon = fuzzCoord5km(lonDeg, -180, 180);
  if (fLat === null || fLon === null) return false;
  const stationsPath = opts.stationsPath || DEFAULT_STATIONS_TLE_PATH;
  const visualPath = opts.visualPath || DEFAULT_VISUAL_TLE_PATH;
  const starlinkPath = opts.starlinkPath !== undefined ? opts.starlinkPath : DEFAULT_STARLINK_CSV_PATH;
  const last30Path = opts.last30Path !== undefined ? opts.last30Path : DEFAULT_LAST30_CSV_PATH;
  const tleState = loadTrackedStationSatrecs(stationsPath, visualPath);
  const trainState = loadActiveStarlinkTrains(starlinkPath, last30Path, nowMs);
  const combinedMtimeKey = `${tleState.mtimeKey}#${trainState.mtimeKey}`;
  const cached = gridPassCache.get(gridKeyFor5km(fLat, fLon));
  return Boolean(
    cached &&
    cached.tleKey === combinedMtimeKey &&
    nowMs - cached.computedAt < GRID_CACHE_TTL_MS,
  );
}

export function clearGridPassCache() {
  gridPassCache.clear();
  cachedStarlinkTrainState = { mtimeKey: '', computedAt: 0, trains: [] };
}
