#!/usr/bin/env node
/**
 * 空间站官方 CCSDS OEM 高精度轨道抓取与清洗脚本（并入 /opt/tle-mirror/run-mirror.sh）
 *
 * 上游（均为官方任务飞控中心公开数据，EME2000 / UTC / km & km/s）：
 *  - ISS (25544): NASA JSC FOD/TOPO — ISS.OEM_J2K_EPH.txt (~15 天)
 *  - CSS 天宫 (48274): 中国载人航天工程官网 (cmse.gov.cn) BACC 官方 CSS_OEM_*.zip (~7 天)
 *
 * 输出：
 *  - <root>/v1/catalogs/satellites/stations_oem.json（原子写盘，nginx gzip 后 ~45 KB）
 *  - 按 META_START/META_STOP 与机动/时间断点分段，避免跨变轨点多项式插值震荡。
 */
import crypto from 'node:crypto';
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import zlib from 'node:zlib';

const NASA_ISS_OEM_URL = 'https://nasa-public-data.s3.amazonaws.com/iss-coords/current/ISS_OEM/ISS.OEM_J2K_EPH.txt';
const CMSE_CSS_INDEX_URL = 'https://www.cmse.gov.cn/gfgg/zgkjzgdcs/';
const FETCH_TIMEOUT_MS = 18000;
const MAX_DOWNLOAD_BYTES = 4 * 1024 * 1024;
const USER_AGENT = 'SkyInstrument-OEM-Mirror/1.0 (+https://skyinstrument.cn)';

const ISO_STATE_RE = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\s+([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)/;

export function isoUtcToJd(isoStr) {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?Z?$/i.exec(String(isoStr || '').trim());
  if (!m) return Number.NaN;
  const year = Number(m[1]);
  const month = Number(m[2]);
  const day = Number(m[3]);
  const hour = Number(m[4]);
  const minute = Number(m[5]);
  const second = Number(m[6]);
  const fracStr = m[7] || '';
  const fracSec = fracStr.length > 0 ? Number('0.' + fracStr) : 0;
  const wholeMs = Date.UTC(year, month - 1, day, hour, minute, second);
  if (!Number.isFinite(wholeMs)) return Number.NaN;
  return (wholeMs + fracSec * 1000.0) / 86400000.0 + 2440587.5;
}

export function roundNum(v, digits) {
  const f = Math.pow(10, digits);
  return Math.round(v * f) / f;
}

/**
 * 解析标准 CCSDS OEM 2.0 文本为分段状态矢量结构（仅接受 EME2000/J2000 + UTC）。
 * 按 META_START..META_STOP、时间断点或异常速度跳变自动拆段，确保客户端只在平滑无机动段内插值。
 */
export function parseCcsdsOem(rawText, defaults = {}) {
  const lines = String(rawText || '').split(/\r?\n/);
  let creationDate = '';
  let originator = defaults.originator || '';
  let refFrame = '';
  let timeSystem = '';
  let objectName = defaults.name || '';
  let inMeta = false;
  const rawBlocks = [];
  let curBlock = null;
  const maneuvers = [];

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (line.length === 0) continue;
    if (line === 'META_START') {
      inMeta = true;
      curBlock = { refFrame: '', timeSystem: '', rows: [] };
      rawBlocks.push(curBlock);
      continue;
    }
    if (line === 'META_STOP') {
      inMeta = false;
      continue;
    }
    if (line.startsWith('COMMENT')) {
      const commentBody = line.slice(7).trim();
      if (/\b(reboost|maneuver|burn|pdam|dock|undock)\b/i.test(commentBody)) {
        const tsMatch = commentBody.match(/\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?/);
        const jd = tsMatch ? isoUtcToJd(tsMatch[0]) : Number.NaN;
        if (Number.isFinite(jd)) {
          maneuvers.push({
            jd: roundNum(jd, 8),
            utc: tsMatch[0],
            label: commentBody.slice(0, 96)
          });
        }
      }
      continue;
    }

    if (inMeta || (!curBlock && line.includes('='))) {
      const eq = line.indexOf('=');
      if (eq > 0) {
        const k = line.slice(0, eq).trim().toUpperCase();
        const v = line.slice(eq + 1).trim();
        if (k === 'CREATION_DATE') creationDate = v;
        else if (k === 'ORIGINATOR') originator = v;
        else if (k === 'OBJECT_NAME' && !objectName) objectName = v;
        else if (k === 'REF_FRAME') {
          refFrame = v.toUpperCase();
          if (curBlock) curBlock.refFrame = refFrame;
        } else if (k === 'TIME_SYSTEM') {
          timeSystem = v.toUpperCase();
          if (curBlock) curBlock.timeSystem = timeSystem;
        }
      }
      continue;
    }

    const sm = ISO_STATE_RE.exec(line);
    if (!sm) continue;
    const iso = `${sm[1]}-${sm[2]}-${sm[3]}T${sm[4]}:${sm[5]}:${sm[6]}${sm[7] ? '.' + sm[7] : ''}`;
    const jd = isoUtcToJd(iso);
    const x = Number(sm[8]);
    const y = Number(sm[9]);
    const z = Number(sm[10]);
    const vx = Number(sm[11]);
    const vy = Number(sm[12]);
    const vz = Number(sm[13]);
    if (!Number.isFinite(jd) || ![x, y, z, vx, vy, vz].every(Number.isFinite)) continue;
    // LEO 物理合理性校验（半径 6450..8500 km，速度 5.5..9.5 km/s），拦截损坏行
    const r = Math.hypot(x, y, z);
    const v = Math.hypot(vx, vy, vz);
    if (r < 6450 || r > 8500 || v < 5.5 || v > 9.5) continue;

    if (!curBlock) {
      curBlock = { refFrame: refFrame || 'EME2000', timeSystem: timeSystem || 'UTC', rows: [] };
      rawBlocks.push(curBlock);
    }
    curBlock.rows.push([
      roundNum(jd, 10),
      roundNum(x, 6), roundNum(y, 6), roundNum(z, 6),
      roundNum(vx, 8), roundNum(vy, 8), roundNum(vz, 8)
    ]);
  }

  const normalizedFrame = (refFrame || 'EME2000').toUpperCase();
  if (normalizedFrame !== 'EME2000' && normalizedFrame !== 'J2000') {
    throw new Error(`Unsupported OEM REF_FRAME: ${normalizedFrame}`);
  }
  const normalizedTs = (timeSystem || 'UTC').toUpperCase();
  if (normalizedTs !== 'UTC') {
    throw new Error(`Unsupported OEM TIME_SYSTEM: ${normalizedTs}`);
  }

  // 在每个 META 块内部按时间间隔断点或明显变轨跳变再细分平滑段
  const segments = [];
  for (const blk of rawBlocks) {
    const rows = blk.rows;
    if (rows.length < 2) continue;
    const dts = [];
    for (let i = 1; i < Math.min(rows.length, 40); i++) {
      const dtSec = (rows[i][0] - rows[i - 1][0]) * 86400.0;
      if (dtSec > 0.5 && dtSec < 3600) dts.push(dtSec);
    }
    dts.sort((a, b) => a - b);
    const nominalStepSec = dts.length > 0 ? Math.round(dts[Math.floor(dts.length / 2)]) : 240;
    const maxGapSec = Math.max(nominalStepSec * 1.65, nominalStepSec + 30);

    let segStart = 0;
    const flushSeg = (fromIdx, toIdxExclusive) => {
      if (toIdxExclusive - fromIdx < 2) return;
      const slice = rows.slice(fromIdx, toIdxExclusive);
      segments.push({
        startJd: slice[0][0],
        endJd: slice[slice.length - 1][0],
        stepSec: nominalStepSec,
        states: slice
      });
    };

    for (let i = 1; i < rows.length; i++) {
      const prev = rows[i - 1];
      const cur = rows[i];
      const dtSec = (cur[0] - prev[0]) * 86400.0;
      let split = false;
      if (dtSec <= 0.1 || dtSec > maxGapSec) {
        split = true;
      } else {
        // 简易二体引力预测速度，检测未声明的强机动（> 0.05 km/s 异常速度跳变）
        const mu = 398600.4418;
        const r0 = Math.hypot(prev[1], prev[2], prev[3]);
        const r1 = Math.hypot(cur[1], cur[2], cur[3]);
        const f0 = -mu / (r0 * r0 * r0);
        const f1 = -mu / (r1 * r1 * r1);
        const dvxPred = 0.5 * (f0 * prev[1] + f1 * cur[1]) * dtSec;
        const dvyPred = 0.5 * (f0 * prev[2] + f1 * cur[2]) * dtSec;
        const dvzPred = 0.5 * (f0 * prev[3] + f1 * cur[3]) * dtSec;
        const dvErr = Math.hypot(
          (cur[4] - prev[4]) - dvxPred,
          (cur[5] - prev[5]) - dvyPred,
          (cur[6] - prev[6]) - dvzPred
        );
        if (dvErr > 0.08) split = true;
      }
      if (split) {
        flushSeg(segStart, i);
        segStart = i;
      }
    }
    flushSeg(segStart, rows.length);
  }

  if (segments.length === 0) {
    throw new Error('No valid OEM segments parsed');
  }

  let validFromJd = segments[0].startJd;
  let validUntilJd = segments[0].endJd;
  let totalPoints = 0;
  for (const seg of segments) {
    if (seg.startJd < validFromJd) validFromJd = seg.startJd;
    if (seg.endJd > validUntilJd) validUntilJd = seg.endJd;
    totalPoints += seg.states.length;
  }

  return {
    noradId: String(defaults.noradId || ''),
    name: defaults.name || objectName,
    source: defaults.source || originator || 'Official OEM',
    originator: originator || defaults.originator || '',
    creationDate,
    frame: 'EME2000',
    timeSystem: 'UTC',
    validFromJd,
    validUntilJd,
    totalPoints,
    maneuvers: maneuvers.slice(0, 12),
    segments
  };
}

/**
 * 零依赖提取 ZIP 内第一个文本/OEM 文件（支持 method 0 存储与 method 8 Deflate）。
 */
export function extractFirstZipEntryText(zipBuf) {
  if (!Buffer.isBuffer(zipBuf) || zipBuf.length < 30 || zipBuf.readUInt32LE(0) !== 0x04034b50) {
    throw new Error('Invalid ZIP header');
  }
  let offset = 0;
  while (offset + 30 <= zipBuf.length && zipBuf.readUInt32LE(offset) === 0x04034b50) {
    const flags = zipBuf.readUInt16LE(offset + 6);
    const method = zipBuf.readUInt16LE(offset + 8);
    let compSize = zipBuf.readUInt32LE(offset + 18);
    const nameLen = zipBuf.readUInt16LE(offset + 26);
    const extraLen = zipBuf.readUInt16LE(offset + 28);
    const name = zipBuf.slice(offset + 30, offset + 30 + nameLen).toString('utf8');
    const dataStart = offset + 30 + nameLen + extraLen;

    // 若设置 data descriptor (bit 3) 且 local header 压缩长度为 0，则查中央目录定位大小
    if ((flags & 0x08) !== 0 && compSize === 0) {
      const eocdPos = zipBuf.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
      if (eocdPos < 0) throw new Error('ZIP EOCD missing');
      const cdOffset = zipBuf.readUInt32LE(eocdPos + 16);
      if (cdOffset + 46 <= zipBuf.length && zipBuf.readUInt32LE(cdOffset) === 0x02014b50) {
        compSize = zipBuf.readUInt32LE(cdOffset + 20);
      }
    }
    const compData = zipBuf.slice(dataStart, dataStart + compSize);
    if (!name.endsWith('/') && compData.length > 0) {
      const plain = method === 0 ? compData
        : method === 8 ? zlib.inflateRawSync(compData)
        : null;
      if (!plain) throw new Error(`Unsupported ZIP compression method ${method}`);
      return { name, text: plain.toString('utf8') };
    }
    offset = dataStart + compSize;
  }
  throw new Error('No file entry found in ZIP');
}

export function extractLatestCmseZipUrl(html, indexUrl = CMSE_CSS_INDEX_URL) {
  const matches = [];
  const re = /href\s*=\s*["']([^"']*\.zip)["'][^>]*>([^<]*)/gi;
  let m;
  while ((m = re.exec(html)) !== null) {
    const href = m[1].trim();
    const label = m[2].trim();
    if (/CSS_OEM/i.test(label) || /W0\d+\.zip$/i.test(href)) {
      matches.push({ href, label });
    }
  }
  if (matches.length === 0) {
    throw new Error('No CSS_OEM zip link found on CMSE index page');
  }
  return new URL(matches[0].href, indexUrl).toString();
}

async function fetchBuffer(url) {
  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), FETCH_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      signal: ac.signal,
      headers: { 'User-Agent': USER_AGENT, 'Accept-Encoding': 'identity' }
    });
    if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
    const arrBuf = await res.arrayBuffer();
    if (arrBuf.byteLength > MAX_DOWNLOAD_BYTES) {
      throw new Error(`Payload exceeds ${MAX_DOWNLOAD_BYTES} bytes for ${url}`);
    }
    return Buffer.from(arrBuf);
  } finally {
    clearTimeout(timer);
  }
}

async function fetchIssOem() {
  const buf = await fetchBuffer(NASA_ISS_OEM_URL);
  return parseCcsdsOem(buf.toString('utf8'), {
    noradId: '25544',
    name: 'ISS (ZARYA)',
    source: 'NASA JSC TOPO OEM',
    originator: 'NASA/JSC/FOD/TOPO'
  });
}

async function fetchCssOem() {
  const htmlBuf = await fetchBuffer(CMSE_CSS_INDEX_URL);
  const zipUrl = extractLatestCmseZipUrl(htmlBuf.toString('utf8'), CMSE_CSS_INDEX_URL);
  const zipBuf = await fetchBuffer(zipUrl);
  const { text } = extractFirstZipEntryText(zipBuf);
  const parsed = parseCcsdsOem(text, {
    noradId: '48274',
    name: 'CSS (TIANHE)',
    source: 'CMSE / BACC 官方 OEM',
    originator: 'BACC'
  });
  parsed.upstreamArchiveUrl = zipUrl;
  return parsed;
}

async function atomicWrite(targetPath, buf) {
  await mkdir(path.dirname(targetPath), { recursive: true });
  const tmp = `${targetPath}.tmp.${process.pid}`;
  await writeFile(tmp, buf);
  await rename(tmp, targetPath);
}

async function loadPreviousDoc(filePath) {
  const map = new Map();
  let prevObjectsJson = '';
  try {
    const prev = JSON.parse(await readFile(filePath, 'utf8'));
    if (Array.isArray(prev.objects)) {
      prevObjectsJson = JSON.stringify(prev.objects);
      for (const obj of prev.objects) {
        if (obj && obj.noradId) map.set(String(obj.noradId), obj);
      }
    }
  } catch {
    // 首次运行无旧缓存
  }
  return { map, prevObjectsJson };
}

async function main() {
  const args = process.argv.slice(2);
  let root = '/srv/tle-mirror';
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--root' && args[i + 1]) root = args[++i];
  }
  const outPath = path.join(root, 'v1', 'catalogs', 'satellites', 'stations_oem.json');
  const { map: prevMap, prevObjectsJson } = await loadPreviousDoc(outPath);
  const nowJd = Date.now() / 86400000.0 + 2440587.5;
  const objects = [];

  for (const [noradId, fetcher] of [['25544', fetchIssOem], ['48274', fetchCssOem]]) {
    try {
      const obj = await fetcher();
      obj.stale = false;
      objects.push(obj);
      console.log(`[station-oem] OK ${noradId} (${obj.source}): ${obj.totalPoints} pts, ${obj.segments.length} segs`);
    } catch (err) {
      console.error(`[station-oem] WARN ${noradId} fetch failed: ${err.message}`);
      const prev = prevMap.get(noradId);
      if (prev && Number(prev.validUntilJd) > nowJd) {
        prev.stale = true;
        objects.push(prev);
        console.log(`[station-oem] kept previous valid OEM for ${noradId}`);
      }
    }
  }

  if (objects.length === 0) {
    throw new Error('No station OEM objects available');
  }

  const nextObjectsJson = JSON.stringify(objects);
  if (prevObjectsJson.length > 0 && nextObjectsJson === prevObjectsJson) {
    console.log(`[station-oem] unchanged ${outPath} (skipping write to preserve HTTP ETag/Last-Modified)`);
    return;
  }

  const payload = {
    schemaVersion: 1,
    generatedAt: new Date().toISOString(),
    objects
  };
  const bodyBuf = Buffer.from(JSON.stringify(payload) + '\n', 'utf8');
  const sha256 = crypto.createHash('sha256').update(bodyBuf).digest('hex');
  await atomicWrite(outPath, bodyBuf);
  console.log(`[station-oem] wrote ${outPath} (${bodyBuf.length} bytes, sha256=${sha256.slice(0, 12)}...)`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch((err) => {
    console.error('[station-oem] FATAL:', err.message);
    process.exit(1);
  });
}
