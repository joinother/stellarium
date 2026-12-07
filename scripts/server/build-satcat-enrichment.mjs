#!/usr/bin/env node
/**
 * Build live SATCAT metadata (satcat_meta.dat, gzipped TSV) and recent launch vehicle/mission
 * enrichment (launch_enrichment.json) for Sky Instrument (/srv/tle-mirror/v1/catalogs/satellites/).
 *
 * Safe to invoke after fetch-mirror.mjs inside tle-mirror.service (User=tle-mirror,
 * ReadWritePaths=/srv/tle-mirror). Uses only Node 20 built-ins.
 */

import { createHash } from 'node:crypto';
import { mkdir, readFile, rename, stat, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';

const CELESTRAK_SATCAT_URL = 'https://celestrak.org/pub/satcat.csv';
const LL2_PREVIOUS_URL = 'https://ll.thespacedevs.com/2.2.0/launch/previous/?limit=80&mode=list';
const LL2_UPCOMING_URL = 'https://ll.thespacedevs.com/2.2.0/launch/upcoming/?limit=20&mode=list';

const args = process.argv.slice(2);
const rootIdx = args.indexOf('--root');
const ROOT = rootIdx >= 0 && args[rootIdx + 1] ? args[rootIdx + 1] : '/srv/tle-mirror';
const FORCE = args.includes('--force');
const SAT_DIR = join(ROOT, 'v1', 'catalogs', 'satellites');
const SATCAT_OUT = join(SAT_DIR, 'satcat_meta.dat');
const ENRICH_OUT = join(SAT_DIR, 'launch_enrichment.json');
const META_MANIFEST_OUT = join(SAT_DIR, 'meta_manifest.json');
const MAX_AGE_MS = 6 * 3600 * 1000;

async function atomicWrite(targetPath, data) {
  const tmp = `${targetPath}.tmp.${process.pid}.${Date.now()}`;
  await writeFile(tmp, data);
  await rename(tmp, targetPath);
}

async function isFresh(filePath, maxAgeMs) {
  if (FORCE) return false;
  try {
    const st = await stat(filePath);
    return st.size > 100 && (Date.now() - st.mtimeMs) < maxAgeMs;
  } catch {
    return false;
  }
}

async function fetchWithTimeout(url, timeoutMs = 35000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'SkyInstrument-Mirror/1.0 (+https://skyinstrument.cn)',
        'Accept': '*/*'
      }
    });
    if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
    return await res.text();
  } finally {
    clearTimeout(timer);
  }
}

function parseCsvLine(line) {
  const out = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (inQuotes) {
      if (ch === '"' && line[i + 1] === '"') {
        cur += '"';
        i++;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cur += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      out.push(cur);
      cur = '';
    } else {
      cur += ch;
    }
  }
  out.push(cur);
  return out;
}

async function buildSatcatMeta() {
  if (await isFresh(SATCAT_OUT, MAX_AGE_MS)) {
    console.log('[satcat-meta] fresh (<6h), skipping CelesTrak fetch');
    return { skipped: true };
  }
  console.log('[satcat-meta] fetching CelesTrak satcat.csv...');
  const text = await fetchWithTimeout(CELESTRAK_SATCAT_URL, 45000);
  const lines = text.split(/\r?\n/);
  if (lines.length < 1000) throw new Error(`unexpected satcat line count: ${lines.length}`);

  const header = parseCsvLine(lines[0]).map(h => h.trim());
  const idxNorad = header.indexOf('NORAD_CAT_ID');
  const idxType = header.indexOf('OBJECT_TYPE');
  const idxOps = header.indexOf('OPS_STATUS_CODE');
  const idxOwner = header.indexOf('OWNER');
  const idxLaunch = header.indexOf('LAUNCH_DATE');
  const idxSite = header.indexOf('LAUNCH_SITE');
  const idxDecay = header.indexOf('DECAY_DATE');
  if (idxNorad < 0 || idxOwner < 0 || idxSite < 0) {
    throw new Error('satcat.csv missing expected columns');
  }

  const outRows = [];
  for (let i = 1; i < lines.length; i++) {
    const line = lines[i];
    if (!line) continue;
    const cols = parseCsvLine(line);
    const norad = (cols[idxNorad] || '').trim();
    if (!norad || !/^\d+$/.test(norad)) continue;
    const decay = idxDecay >= 0 ? (cols[idxDecay] || '').trim() : '';
    if (decay) continue; // Keep on-orbit objects only
    const owner = (cols[idxOwner] || '').trim();
    const site = (cols[idxSite] || '').trim();
    const otype = idxType >= 0 ? (cols[idxType] || '').trim() : '';
    const ldate = idxLaunch >= 0 ? (cols[idxLaunch] || '').trim() : '';
    const ops = idxOps >= 0 ? (cols[idxOps] || '').trim() : '';
    if (!owner && !site && !otype && !ldate && !ops) continue;
    outRows.push(`${norad}\t${owner}\t${site}\t${otype}\t${ldate}\t${ops}\n`);
  }

  if (outRows.length < 15000) {
    throw new Error(`sanity check failed: only ${outRows.length} on-orbit rows`);
  }

  const gz = gzipSync(Buffer.from(outRows.join(''), 'utf8'), { level: 9 });
  await atomicWrite(SATCAT_OUT, gz);
  console.log(`[satcat-meta] wrote ${outRows.length} on-orbit entries (${(gz.length / 1024).toFixed(1)} KB gz)`);
  return { count: outRows.length, bytes: gz.length };
}

function mapLocationToSatcatSite(locationStr = '') {
  const s = locationStr.toLowerCase();
  if (s.includes('jiuquan')) return 'JSC';
  if (s.includes('taiyuan')) return 'TAISC';
  if (s.includes('xichang')) return 'XICLF';
  if (s.includes('wenchang') || s.includes('hainan')) return 'WSC';
  if (s.includes('yellow sea') || s.includes('haiyang') || s.includes('oriental spaceport')) return 'YSLA';
  if (s.includes('south china sea')) return 'SCSLA';
  if (s.includes('cape canaveral') || s.includes('kennedy space center')) return 'AFETR';
  if (s.includes('vandenberg')) return 'AFWTR';
  if (s.includes('starbase') || s.includes('boca chica')) return 'STARB';
  if (s.includes('wallops')) return 'WLPIS';
  if (s.includes('kodiak')) return 'KODAK';
  if (s.includes('baikonur')) return 'TYMSC';
  if (s.includes('plesetsk')) return 'PLMSC';
  if (s.includes('vostochny')) return 'VOSTO';
  if (s.includes('kourou') || s.includes('guiana')) return 'FRGUI';
  if (s.includes('sriharikota') || s.includes('satish dhawan')) return 'SRILR';
  if (s.includes('tanegashima')) return 'TANSC';
  if (s.includes('uchinoura')) return 'KSCUT';
  if (s.includes('mahia') || s.includes('onemana')) return 'RLLB';
  if (s.includes('naro')) return 'NSC';
  return '';
}

function localizeVehicleZh(enVehicle = '') {
  const v = enVehicle.trim();
  if (!v) return '';
  const rules = [
    [/^Falcon 9\b/i, '猎鹰 9 号'],
    [/^Falcon Heavy\b/i, '重型猎鹰'],
    [/^Starship\b/i, '星舰'],
    [/^Long March 2C\b/i, '长征二号丙'],
    [/^Long March 2D\b/i, '长征二号丁'],
    [/^Long March 2F\b/i, '长征二号 F'],
    [/^Long March 3B\b/i, '长征三号乙'],
    [/^Long March 3C\b/i, '长征三号丙'],
    [/^Long March 4B\b/i, '长征四号乙'],
    [/^Long March 4C\b/i, '长征四号丙'],
    [/^Long March 5B\b/i, '长征五号 B'],
    [/^Long March 5\b/i, '长征五号'],
    [/^Long March 6A\b/i, '长征六号改'],
    [/^Long March 6C\b/i, '长征六号丙'],
    [/^Long March 6\b/i, '长征六号'],
    [/^Long March 7A\b/i, '长征七号改'],
    [/^Long March 7\b/i, '长征七号'],
    [/^Long March 8A\b/i, '长征八号改'],
    [/^Long March 8\b/i, '长征八号'],
    [/^Long March 11\b/i, '长征十一号'],
    [/^Long March 12\b/i, '长征十二号'],
    [/^Jielong[- ]?3\b/i, '捷龙三号'],
    [/^Kuaizhou[- ]?1A\b/i, '快舟一号甲'],
    [/^Kuaizhou[- ]?11\b/i, '快舟十一号'],
    [/^Ceres[- ]?1/i, '谷神星一号'],
    [/^Ceres[- ]?2/i, '谷神星二号'],
    [/^Lijian[- ]?1|^Kinetica[- ]?1/i, '力箭一号'],
    [/^Lijian[- ]?2|^Kinetica[- ]?2/i, '力箭二号'],
    [/^Zhuque[- ]?2/i, '朱雀二号'],
    [/^Zhuque[- ]?3/i, '朱雀三号'],
    [/^Gravity[- ]?1/i, '引力一号'],
    [/^Electron\b/i, '电子号'],
    [/^Soyuz 2\.1a\b/i, '联盟 2.1a'],
    [/^Soyuz 2\.1b\b/i, '联盟 2.1b'],
    [/^Soyuz 2\.1v\b/i, '联盟 2.1v'],
    [/^Proton[- ]?M\b/i, '质子-M'],
    [/^Angara\b/i, '安加拉'],
    [/^Ariane 6/i, '阿丽亚娜 6 号'],
    [/^Vega[- ]?C\b/i, '织女星-C'],
    [/^Vulcan\b/i, '火神运载火箭'],
    [/^Atlas V\b/i, '宇宙神 5 号'],
    [/^New Glenn\b/i, '新格伦号'],
    [/^H3\b/i, 'H3 运载火箭'],
    [/^PSLV\b/i, '极轨运载火箭'],
    [/^GSLV\b/i, '地球同步运载火箭'],
    [/^LVM3\b/i, 'LVM3 重型火箭']
  ];
  for (const [re, zh] of rules) {
    if (re.test(v)) return `${zh} (${v})`;
  }
  return v;
}

function localizeOperatorZh(enOp = '') {
  const op = enOp.trim();
  if (!op) return '';
  const rules = [
    [/China Aerospace Science and Technology/i, '中国航天科技集团 (CASC)'],
    [/China Aerospace Science and Industry/i, '中国航天科工集团 (CASIC)'],
    [/ExPace/i, '航天科工火箭 (ExPace)'],
    [/Galactic Energy/i, '星河动力'],
    [/LandSpace/i, '蓝箭航天'],
    [/CAS Space/i, '中科宇航'],
    [/Orienspace/i, '东方空间'],
    [/Space Pioneer/i, '天兵科技'],
    [/SpaceX/i, 'SpaceX'],
    [/Rocket Lab/i, 'Rocket Lab'],
    [/United Launch Alliance/i, '联合发射联盟 (ULA)'],
    [/Blue Origin/i, '蓝色起源 (Blue Origin)'],
    [/Arianespace/i, '阿丽亚娜航天 (Arianespace)'],
    [/Roscosmos|Russian Federal Space/i, '俄罗斯航天国家集团 (Roscosmos)'],
    [/Indian Space Research|ISRO/i, '印度空间研究组织 (ISRO)'],
    [/Japan Aerospace|JAXA|Mitsubishi Heavy/i, '日本宇宙航空研究开发机构 (JAXA)']
  ];
  for (const [re, zh] of rules) {
    if (re.test(op)) return zh;
  }
  return op;
}

async function buildLaunchEnrichment() {
  if (await isFresh(ENRICH_OUT, MAX_AGE_MS)) {
    console.log('[launch-enrichment] fresh (<6h), skipping LL2 fetch');
    return { skipped: true };
  }

  // Merge existing cached entries so we accumulate rolling ~180 days of launch history over time
  let existingByDateSite = {};
  try {
    const prev = JSON.parse(await readFile(ENRICH_OUT, 'utf8'));
    if (prev && typeof prev.byDateSite === 'object') {
      existingByDateSite = prev.byDateSite;
    }
  } catch { /* first run */ }

  const launches = [];
  for (const url of [LL2_PREVIOUS_URL]) {
    try {
      const raw = await fetchWithTimeout(url, 30000);
      const doc = JSON.parse(raw);
      if (Array.isArray(doc.results)) launches.push(...doc.results);
    } catch (err) {
      console.warn(`[launch-enrichment] warn fetching ${url}: ${err.message}`);
    }
  }

  let addedOrUpdated = 0;
  for (const item of launches) {
    const net = String(item.net || '').trim();
    if (net.length < 10) continue;
    const dateKey = net.slice(0, 10);
    const siteCode = mapLocationToSatcatSite(item.location || item.pad || '');
    if (!siteCode) continue;

    const fullName = String(item.name || '').trim();
    const pipeIdx = fullName.indexOf('|');
    const vehicleEn = pipeIdx > 0 ? fullName.slice(0, pipeIdx).trim() : fullName;
    const missionEn = pipeIdx > 0 ? fullName.slice(pipeIdx + 1).trim() : '';
    const operatorEn = String(item.lsp_name || '').trim();
    const key = `${dateKey}|${siteCode}`;

    const entry = {
      vehicle: localizeVehicleZh(vehicleEn),
      vehicleEn,
      mission: missionEn && !/^unknown payload$/i.test(missionEn) ? missionEn : '',
      operator: localizeOperatorZh(operatorEn),
      operatorEn,
      date: dateKey,
      site: siteCode
    };
    if (!entry.vehicle && !entry.mission && !entry.operator) continue;
    existingByDateSite[key] = entry;
    addedOrUpdated++;
  }

  // Prune entries older than 365 days to keep payload ultra-compact (< 50 KB)
  const cutoff = new Date(Date.now() - 365 * 86400 * 1000).toISOString().slice(0, 10);
  const pruned = {};
  for (const [k, v] of Object.entries(existingByDateSite)) {
    if (k.slice(0, 10) >= cutoff) pruned[k] = v;
  }

  if (Object.keys(pruned).length === 0) {
    console.warn('[launch-enrichment] 0 launches available (upstream rate-limited?); keeping existing file untouched');
    return { skipped: true, count: 0 };
  }

  const payload = {
    schemaVersion: 1,
    generatedAt: new Date().toISOString(),
    count: Object.keys(pruned).length,
    byDateSite: pruned
  };
  const jsonBytes = Buffer.from(JSON.stringify(payload), 'utf8');
  await atomicWrite(ENRICH_OUT, jsonBytes);
  console.log(`[launch-enrichment] wrote ${payload.count} launches (+${addedOrUpdated} refreshed, ${(jsonBytes.length / 1024).toFixed(1)} KB)`);
  return { count: payload.count, bytes: jsonBytes.length };
}

async function writeMetaManifest() {
  const files = {};
  for (const [key, path] of [['satcat_meta', SATCAT_OUT], ['launch_enrichment', ENRICH_OUT]]) {
    try {
      const buf = await readFile(path);
      files[key] = {
        path: `/v1/catalogs/satellites/${key === 'satcat_meta' ? 'satcat_meta.dat' : 'launch_enrichment.json'}`,
        bytes: buf.length,
        sha256: createHash('sha256').update(buf).digest('hex')
      };
    } catch { /* skip missing */ }
  }
  const manifest = {
    schemaVersion: 1,
    updatedAt: new Date().toISOString(),
    files
  };
  await atomicWrite(META_MANIFEST_OUT, Buffer.from(JSON.stringify(manifest, null, 2) + '\n', 'utf8'));
}

async function main() {
  await mkdir(SAT_DIR, { recursive: true });
  try {
    await buildSatcatMeta();
  } catch (err) {
    console.error(`[satcat-meta] ERROR: ${err.message}`);
  }
  try {
    await buildLaunchEnrichment();
  } catch (err) {
    console.error(`[launch-enrichment] ERROR: ${err.message}`);
  }
  await writeMetaManifest();
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
