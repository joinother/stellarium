#!/usr/bin/env node
// Static dynamic astronomy calendar feed builder for https://skyinstrument.cn/v1/calendar/
// Zero external dependencies. Produces SHA-256 verified manifest.json + feed-<generation>.json.
//
// Usage:
//   node deploy/calendar-feed/build-calendar-feed.mjs --input deploy/calendar-feed/curated-events.json --out /tmp/calendar-out
//   node deploy/calendar-feed/build-calendar-feed.mjs --with-noaa --mpc-comets /srv/tle-mirror/v1/catalogs/mpc/comets.txt --out /srv/tle-mirror/v1/calendar
//   node deploy/calendar-feed/build-calendar-feed.mjs --validate-only --input deploy/calendar-feed/curated-events.json

import { createHash, createPrivateKey, sign as cryptoSign } from 'node:crypto';
import { access, mkdir, readdir, readFile, rename, unlink, writeFile } from 'node:fs/promises';
import { constants as fsConstants } from 'node:fs';
import { dirname, resolve } from 'node:path';

const NOAA_KP_FORECAST_URL = 'https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json';
const LAUNCH_LIBRARY_UPCOMING_URL = 'https://ll.thespacedevs.com/2.2.0/launch/upcoming/?limit=40&mode=list';
const LAUNCH_LIBRARY_PREVIOUS_URL = 'https://ll.thespacedevs.com/2.2.0/launch/previous/?limit=12&mode=list';
const LAUNCH_LIBRARY_EVENTS_URL = 'https://ll.thespacedevs.com/2.2.0/event/upcoming/?limit=20&mode=list';
const VALID_ID_RE = /^[a-zA-Z0-9][a-zA-Z0-9:._-]{1,127}$/;
const VALID_ACTIONS = new Set(['upsert', 'enrich', 'retract']);
const MAX_ENTRIES = 200;
const DAY_MS = 86400000;
const HOUR_MS = 3600000;

const CHINA_LSP_PATTERNS = [
  /china/i, /casc/i, /casic/i, /expace/i, /landspace/i, /galactic energy/i,
  /orienspace/i, /space pioneer/i, /cas space/i, /i-space/i, /deep blue/i,
  /jiuquan/i, /wenchang/i, /xichang/i, /taiyuan/i, /haiyang/i, /long march/i,
  /shenzhou/i, /tianzhou/i, /chang'e/i, /zhuque/i, /ceres/i, /kuaizhou/i, /lijian/i,
];
const LANDMARK_LAUNCH_PATTERNS = [
  /starship/i, /super heavy/i, /falcon heavy/i, /crew dragon/i, /artemis/i,
  /\bsls\b/i, /new glenn/i, /ariane 6/i, /vulcan/i, /soyuz ms/i, /progress ms/i,
  /cygnus/i, /cargo dragon/i, /h3\b/i, /lvm3/i, /gaganyaan/i, /neutron/i,
  /tianwen/i, /lunar/i, /mars/i, /jupiter/i, /comet/i, /telescope/i, /observatory/i,
];
const ROUTINE_NOISE_PATTERNS = [/starlink group/i, /oneweb/i, /kuiper/i];

function parseArgs(argv) {
  const opts = {
    input: resolve(dirname(new URL(import.meta.url).pathname), 'curated-events.json'),
    out: '',
    zhCache: '/var/lib/skyinstrument-calendar/zh-cache.json',
    withNoaa: false,
    withLaunches: false,
    mpcComets: '',
    validateOnly: false,
    dryRun: false,
    nowMs: Date.now()
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--input' && argv[i + 1]) opts.input = resolve(argv[++i]);
    else if (arg === '--out' && argv[i + 1]) opts.out = resolve(argv[++i]);
    else if (arg === '--zh-cache' && argv[i + 1]) opts.zhCache = resolve(argv[++i]);
    else if (arg === '--with-noaa') opts.withNoaa = true;
    else if (arg === '--with-launches') opts.withLaunches = true;
    else if (arg === '--mpc-comets' && argv[i + 1]) opts.mpcComets = argv[++i];
    else if (arg === '--validate-only') opts.validateOnly = true;
    else if (arg === '--dry-run') opts.dryRun = true;
    else if (arg === '--now' && argv[i + 1]) opts.nowMs = Number(argv[++i]);
  }
  return opts;
}

const LAUNCH_STATUS_META = {
  1: { zh: '确认发射', en: 'Go', badgeZh: '火箭发射', badgeEn: 'Rocket Launch', phase: 'upcoming' },
  8: { zh: '待最终确认', en: 'TBC', badgeZh: '火箭发射', badgeEn: 'Rocket Launch', phase: 'upcoming' },
  2: { zh: '时间待定', en: 'TBD', badgeZh: '待定发射', badgeEn: 'Launch TBD', phase: 'tbd' },
  5: { zh: '发射暂缓', en: 'Hold', badgeZh: '发射暂缓', badgeEn: 'Launch Hold', phase: 'hold' },
  6: { zh: '正在飞行中', en: 'In Flight', badgeZh: '正在飞行', badgeEn: 'In Flight', phase: 'inflight' },
  3: { zh: '发射成功', en: 'Success', badgeZh: '发射成功', badgeEn: 'Launch Success', phase: 'completed' },
  7: { zh: '部分成功', en: 'Partial Failure', badgeZh: '部分成功', badgeEn: 'Partial Success', phase: 'completed' },
  4: { zh: '发射失利', en: 'Failure', badgeZh: '发射失利', badgeEn: 'Launch Failure', phase: 'completed' }
};

function isNotableLaunch(launch) {
  const statusId = Number(launch?.status?.id ?? 0);
  if (!Object.hasOwn(LAUNCH_STATUS_META, statusId)) return false;
  const text = `${launch?.name || ''} ${launch?.lsp_name || ''} ${launch?.mission || ''} ${launch?.location || ''}`;
  // Routine high-cadence megaconstellation batches (Starlink / OneWeb / Kuiper) are filtered
  // to avoid crowding the calendar; all other global & Chinese orbital launches are included.
  if (ROUTINE_NOISE_PATTERNS.some(re => re.test(text))) return false;
  // For TBD (status 2, no confirmed date yet), keep only China or landmark missions so far-future placeholders don't clutter.
  if (statusId === 2) {
    return CHINA_LSP_PATTERNS.some(re => re.test(text)) || LANDMARK_LAUNCH_PATTERNS.some(re => re.test(text)) || isHighlightLaunch(launch);
  }
  return true;
}

function isHighlightLaunch(launch) {
  const text = `${launch?.name || ''} ${launch?.lsp_name || ''} ${launch?.mission || ''}`;
  return /shenzhou|tianzhou|chang'e|tianwen|starship|falcon heavy|crew dragon|artemis|sls|new glenn|soyuz ms|long march 5|long march 7|long march 10/i.test(text);
}

function localizeLaunchLocation(location) {
  const loc = String(location || '');
  if (/wenchang/i.test(loc)) return '海南文昌航天发射场';
  if (/jiuquan/i.test(loc)) return '酒泉卫星发射中心';
  if (/xichang/i.test(loc)) return '西昌卫星发射中心';
  if (/taiyuan/i.test(loc)) return '太原卫星发射中心';
  if (/haiyang|yellow sea|east china sea/i.test(loc)) return '中国海上发射平台';
  if (/kennedy space center/i.test(loc)) return '肯尼迪航天中心';
  if (/cape canaveral/i.test(loc)) return '卡纳维拉尔角发射场';
  if (/starbase|boca chica/i.test(loc)) return '得州星舰基地 (Starbase)';
  if (/vandenberg/i.test(loc)) return '范登堡太空军基地';
  if (/wallops|mid-atlantic regional/i.test(loc)) return '瓦勒普斯飞行设施';
  if (/mahia|onemana/i.test(loc)) return '新西兰马希亚发射场';
  if (/baikonur/i.test(loc)) return '拜科努尔发射场';
  if (/plesetsk/i.test(loc)) return '普列谢茨克航天发射场';
  if (/vostochny/i.test(loc)) return '东方航天发射场';
  if (/kourou|guiana/i.test(loc)) return '库鲁航天中心';
  if (/tanegashima/i.test(loc)) return '种子岛宇宙中心';
  if (/uchinoura/i.test(loc)) return '内之浦宇宙空间观测所';
  if (/satish dhawan|sriharikota/i.test(loc)) return '印度萨迪什·达万航天中心';
  if (/andøya|andoya/i.test(loc)) return '挪威安岛航天中心';
  return loc || '航天发射场';
}

function localizeRocketName(rawName) {
  return String(rawName || '')
    .replace(/Long March[\s-]+(\d+[A-Z0-9/-]*)/gi, '长征$1运载火箭')
    .replace(/Zhuque[\s-]+(\d+[A-Z0-9]*)/gi, '朱雀$1号火箭')
    .replace(/Ceres[\s-]+(\d+[A-Z0-9]*)/gi, '谷神星$1号火箭')
    .replace(/Kuaizhou[\s-]+(\d+[A-Z0-9]*)/gi, '快舟$1号火箭')
    .replace(/(?:Lijian|Kinetica)[\s-]+(\d+[A-Z0-9]*)/gi, '力箭$1号火箭')
    .replace(/Gravity[\s-]+(\d+[A-Z0-9]*)/gi, '引力$1号火箭')
    .replace(/Tianlong[\s-]+(\d+[A-Z0-9]*)/gi, '天龙$1号火箭')
    .replace(/Hyperbola[\s-]+(\d+[A-Z0-9]*)/gi, '双曲线$1号火箭')
    .replace(/Nebula[\s-]+(\d+[A-Z0-9]*)/gi, '星云$1号火箭')
    .replace(/Pallas[\s-]+(\d+[A-Z0-9]*)/gi, '智神星$1号火箭')
    .replace(/Shenzhou[\s-]+(\d+)/gi, '神舟$1号')
    .replace(/Tianzhou[\s-]+(\d+)/gi, '天舟$1号')
    .replace(/Starship/gi, '星舰 Starship')
    .replace(/Falcon Heavy/gi, '猎鹰重型')
    .replace(/Falcon 9 Block 5/gi, '猎鹰9号')
    .replace(/New Glenn/gi, '新格伦号')
    .replace(/Vulcan Centaur/gi, '火神半人马座')
    .replace(/Ariane 6(\d*)/gi, '阿丽亚娜6$1号')
    .replace(/Vega-C/gi, '织女星-C')
    .replace(/Electron/gi, '电子号')
    .replace(/Neutron/gi, '中子号')
    .replace(/Soyuz[\s-]+([0-9.a-zA-Z]+)/gi, '联盟$1号')
    .replace(/Progress MS[\s-]*(\d+)/gi, '进步MS-$1号')
    .replace(/\|\s*Unknown Payload/gi, '· 轨道发射任务')
    .replace(/\|\s*Demo Flight\b/gi, '· 首飞验证')
    .replace(/\|\s*Maiden Flight\b/gi, '· 首飞任务')
    .replace(/\|\s*Flight\s+(\d+)\b/gi, '· 第$1次飞行')
    .replace(/\s*\|\s*/g, ' · ')
    .trim();
}

function formatBeijingTime(ms) {
  const shifted = new Date(ms + 8 * HOUR_MS);
  const mm = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(shifted.getUTCDate()).padStart(2, '0');
  const hh = String(shifted.getUTCHours()).padStart(2, '0');
  const mi = String(shifted.getUTCMinutes()).padStart(2, '0');
  return `${mm}-${dd} ${hh}:${mi}`;
}

function sanitizeExternalText(raw, maxLen) {
  return String(raw || '')
    .replace(/https?:\/\/\S+/gi, '')
    .replace(/<[^>]*>/g, '')
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

export function buildLaunchLibraryEntries(json, nowMs = Date.now()) {
  const results = Array.isArray(json?.results) ? json.results : [];
  const seenIds = new Set();
  const entries = [];
  for (const item of results) {
    if (!isNotableLaunch(item)) continue;
    const rawId = String(item?.id ?? '').trim();
    if (!rawId || !/^[a-zA-Z0-9._-]{1,80}$/.test(rawId) || seenIds.has(rawId)) continue;
    seenIds.add(rawId);
    const netMs = Date.parse(item?.net || '');
    if (!Number.isFinite(netMs)) continue;

    const statusId = Number(item?.status?.id ?? 1);
    const statusMeta = LAUNCH_STATUS_META[statusId] || LAUNCH_STATUS_META[1];
    // Window rules by lifecycle phase
    if (statusMeta.phase === 'completed') {
      const keepMs = statusId === 3 ? 48 * HOUR_MS : 24 * HOUR_MS;
      if (netMs < nowMs - keepMs || netMs > nowMs + 2 * HOUR_MS) continue;
    } else if (statusMeta.phase === 'inflight') {
      if (netMs < nowMs - 4 * HOUR_MS || netMs > nowMs + 4 * HOUR_MS) continue;
    } else if (statusMeta.phase === 'hold') {
      if (netMs < nowMs - 12 * HOUR_MS || netMs > nowMs + 14 * DAY_MS) continue;
    } else if (statusMeta.phase === 'tbd') {
      if (netMs < nowMs - 2 * HOUR_MS || netMs > nowMs + 30 * DAY_MS) continue;
    } else {
      if (netMs < nowMs - 2 * HOUR_MS || netMs > nowMs + 21 * DAY_MS) continue;
    }

    const rawTitle = sanitizeExternalText(item?.name || 'Orbital Launch', 100);
    const zhName = sanitizeExternalText(localizeRocketName(rawTitle), 100);
    const locZh = sanitizeExternalText(localizeLaunchLocation(item?.location), 60);
    const locEn = sanitizeExternalText(item?.location || 'launch site', 80);
    const timeZh = formatBeijingTime(netMs);
    const timeUtc = new Date(netMs).toISOString().slice(5, 16).replace('T', ' ');
    const highlight = statusMeta.phase === 'inflight' || isHighlightLaunch(item);

    let bodyZh;
    let bodyEn;
    let expiresAt;
    if (statusId === 3) {
      bodyZh = `${zhName} 已于北京时间 ${timeZh} 在${locZh}成功发射（状态：${statusMeta.zh}）。`;
      bodyEn = `${rawTitle} launched successfully at ${timeUtc} UTC from ${locEn} (status: ${statusMeta.en}).`;
      expiresAt = netMs + 48 * HOUR_MS;
    } else if (statusId === 4 || statusId === 7) {
      bodyZh = `${zhName} 于北京时间 ${timeZh} 在${locZh}发射，当前判定为${statusMeta.zh}。`;
      bodyEn = `${rawTitle} launched at ${timeUtc} UTC from ${locEn} (status: ${statusMeta.en}).`;
      expiresAt = netMs + 24 * HOUR_MS;
    } else if (statusId === 6) {
      bodyZh = `${zhName} 已于北京时间 ${timeZh} 从${locZh}点火升空，目前${statusMeta.zh}！`;
      bodyEn = `${rawTitle} lifted off at ${timeUtc} UTC from ${locEn} and is currently in flight!`;
      expiresAt = netMs + 6 * HOUR_MS;
    } else if (statusId === 5) {
      bodyZh = `${zhName} 原定北京时间 ${timeZh} 于${locZh}发射，目前${statusMeta.zh}，正在等待新的发射窗口。`;
      bodyEn = `${rawTitle} (originally ${timeUtc} UTC from ${locEn}) is currently on Hold awaiting a new launch window.`;
      expiresAt = Math.max(nowMs + 24 * HOUR_MS, netMs + 24 * HOUR_MS);
    } else if (statusId === 2) {
      bodyZh = `${zhName} 暂定北京时间 ${timeZh} 前后于${locZh}发射（状态：${statusMeta.zh}），具体窗口待官方进一步明确。`;
      bodyEn = `${rawTitle} is tentatively targeted around ${timeUtc} UTC from ${locEn} (status: ${statusMeta.en}).`;
      expiresAt = netMs + 24 * HOUR_MS;
    } else {
      bodyZh = `${zhName} 预计北京时间 ${timeZh} 于${locZh}发射（当前状态：${statusMeta.zh}）。发射窗口可能因气象或技术原因动态调整，建议临近发射前再次确认。`;
      bodyEn = `${rawTitle} is scheduled to launch at ${timeUtc} UTC from ${locEn} (status: ${statusMeta.en}). Launch times may shift due to weather or technical checks.`;
      expiresAt = netMs + 6 * HOUR_MS;
    }

    const badgeZh = (statusMeta.phase === 'upcoming' && highlight) ? '重点发射' : statusMeta.badgeZh;
    const badgeEn = (statusMeta.phase === 'upcoming' && highlight) ? 'Major Launch' : statusMeta.badgeEn;

    const entry = {
      id: `remote:rocket:ll2:${rawId}`,
      // Include statusId in revision so lifecycle transitions (Go -> In Flight -> Success / Hold) trigger client updates
      revision: Math.max(1, ((Math.floor(netMs / 60000) % 100000) * 10) + statusId),
      action: 'upsert',
      kind: 'spaceflight',
      title: `火箭发射 · ${zhName}`.slice(0, 120),
      titleEn: `Rocket Launch · ${rawTitle}`.slice(0, 120),
      body: bodyZh,
      bodyEn,
      at: netMs,
      endAt: netMs + 2 * HOUR_MS,
      target: 'ISS (ZARYA)',
      panel: 'calendar',
      observerPlanet: 'Earth',
      badge: badgeZh,
      badgeEn,
      highlight,
      expiresAt
    };
    try {
      assertSafeCalendarFeed({ entries: [entry] });
      entries.push(entry);
    } catch {
      // Skip any external launch entry that trips content safety gate rather than aborting the entire feed
    }
  }
  return entries;
}

async function fetchJsonWithRetry(url) {
  let lastErr = null;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const resp = await fetch(url, {
        headers: {
          'User-Agent': 'SkyInstrument-CalendarFeed/1.0 (https://skyinstrument.cn)',
          Accept: 'application/json'
        },
        signal: AbortSignal.timeout(15000)
      });
      if (!resp.ok) {
        lastErr = new Error(`HTTP ${resp.status}`);
        if (resp.status === 429 || resp.status < 500) break;
      } else {
        return await resp.json();
      }
    } catch (err) {
      lastErr = err;
    }
    if (attempt === 0) await new Promise(r => setTimeout(r, 1500));
  }
  throw lastErr || new Error('launch library fetch failed');
}

async function fetchLaunchLibraryJson() {
  const upcoming = await fetchJsonWithRetry(LAUNCH_LIBRARY_UPCOMING_URL);
  const merged = Array.isArray(upcoming?.results) ? upcoming.results.slice() : [];
  try {
    await new Promise(r => setTimeout(r, 600));
    const previous = await fetchJsonWithRetry(LAUNCH_LIBRARY_PREVIOUS_URL);
    if (Array.isArray(previous?.results)) {
      merged.push(...previous.results);
    }
  } catch (err) {
    console.error(`[calendar-feed] Launch Library previous fetch skipped: ${err instanceof Error ? err.message : String(err)}`);
  }
  return { results: merged };
}

// Official Launch Library 2 (/2.2.0/config/eventtype/) spaceflight milestone IDs:
// excludes PR/ground-test types (5 Static Fire, 20 Press Event, 27 Rollout, 32 Earnings Calls, etc.).
const SPACEFLIGHT_EVENT_TYPE_META = {
  2:  { zh: '空间站对接', en: 'Docking', badgeZh: '空间站对接', badgeEn: 'Docking', major: false },
  3:  { zh: '出舱太空行走 (EVA)', en: 'Spacewalk (EVA)', badgeZh: '太空行走', badgeEn: 'Spacewalk', major: true },
  4:  { zh: '空间站停泊对接', en: 'Spacecraft Berthing', badgeZh: '空间站对接', badgeEn: 'Berthing', major: false },
  7:  { zh: '月球着陆', en: 'Moon Landing', badgeZh: '月球着陆', badgeEn: 'Moon Landing', major: true },
  8:  { zh: '空间站撤离', en: 'Spacecraft Undocking', badgeZh: '空间站撤离', badgeEn: 'Undocking', major: false },
  9:  { zh: '返回着陆 / 溅落', en: 'Spacecraft Landing', badgeZh: '返回着陆', badgeEn: 'Landing', major: true },
  13: { zh: '空间站释放撤离', en: 'Spacecraft Release', badgeZh: '空间站撤离', badgeEn: 'Release', major: false },
  16: { zh: '深空探测器入轨', en: 'Orbital Insertion', badgeZh: '深空入轨', badgeEn: 'Orbit Insertion', major: true },
  23: { zh: '深空近距离飞掠', en: 'Planetary Flyby', badgeZh: '深空飞掠', badgeEn: 'Flyby', major: true },
  29: { zh: '空间站机械臂捕获', en: 'Spacecraft Capture', badgeZh: '空间站捕获', badgeEn: 'Capture', major: false }
};

function resolveSpaceflightEventTarget(text) {
  if (/tiangong|shenzhou|tianzhou|tianhe|wentian|mengtian|dongfeng|\bcss\b/i.test(text)) return 'CSS (TIANHE)';
  if (/lunar|\bmoon\b|chang'e|artemis|selene/i.test(text)) return 'Moon';
  if (/\bmars\b|tianwen|perseverance|curiosity|escapade/i.test(text)) return 'Mars';
  if (/jupiter|europa|juice|juno/i.test(text)) return 'Jupiter';
  return 'ISS (ZARYA)';
}

function localizeSpaceflightEventName(rawName) {
  return String(rawName || '')
    .replace(/Shenzhou[\s-]+(\d+)/gi, '神舟$1号')
    .replace(/Tianzhou[\s-]+(\d+)/gi, '天舟$1号')
    .replace(/Tiangong/gi, '天宫空间站')
    .replace(/Crew[\s-]+(\d+)/gi, '载人龙飞船 Crew-$1')
    .replace(/Soyuz[\s-]+MS[\s-]*(\d+)/gi, '联盟MS-$1号')
    .replace(/Progress[\s-]+MS[\s-]*(\d+)/gi, '进步MS-$1号')
    .replace(/Boeing\s+Starliner/gi, '波音星际客机 Starliner')
    .replace(/Dream\s+Chaser/gi, '追梦者号货运飞船')
    .replace(/Solar\s+Orbiter/gi, '太阳轨道飞行器')
    .replace(/Europa\s+Clipper/gi, '欧罗巴快帆号')
    .replace(/BepiColombo/gi, '贝皮科伦坡号')
    .replace(/Starship/gi, '星舰 Starship')
    .replace(/\bVenus\b/gi, '金星')
    .replace(/\bMercury\b/gi, '水星')
    .replace(/\bEarth\b/gi, '地球')
    .replace(/\bMars\b/gi, '火星')
    .replace(/\bJupiter\b/gi, '木星')
    .replace(/Splashdown/gi, '海上溅落')
    .replace(/Landing/gi, '返回着陆')
    .replace(/Undocking/gi, '撤离空间站')
    .replace(/Berthing/gi, '停泊对接')
    .replace(/Docking/gi, '交会对接')
    .replace(/Spacewalk/gi, '出舱太空行走')
    .replace(/Re-?entry/gi, '大气层再入')
    .replace(/Flyby/gi, '近距离飞掠')
    .replace(/Orbit Insertion/gi, '进入目标轨道')
    .replace(/Release\s*&\s*/gi, '释放撤离并')
    .replace(/\bRelease\b/gi, '释放分离')
    .replace(/\bseparation\b/gi, '分离')
    .trim();
}

function localizeEventLocation(location) {
  const loc = String(location || '');
  if (/dongfeng/i.test(loc)) return '东风着陆场';
  if (/tiangong|chinese space station/i.test(loc)) return '中国空间站（天宫）';
  if (/international space station|\biss\b/i.test(loc)) return '国际空间站';
  if (/kazakhstan|zhezkazgan|dzhezkazgan/i.test(loc)) return '哈萨克斯坦着陆区';
  if (/pacific ocean/i.test(loc)) return '太平洋溅落区';
  if (/atlantic ocean/i.test(loc)) return '大西洋溅落区';
  if (/gulf of mexico|florida/i.test(loc)) return '墨西哥湾 / 佛罗里达海域';
  if (/moon|lunar/i.test(loc)) return '月球表面';
  if (/mars/i.test(loc)) return '火星';
  return localizeLaunchLocation(loc);
}

export function buildLaunchLibraryEventEntries(json, nowMs = Date.now()) {
  const results = Array.isArray(json?.results) ? json.results : [];
  const seenIds = new Set();
  const entries = [];
  for (const item of results) {
    const typeId = Number(item?.type?.id ?? 0);
    const meta = SPACEFLIGHT_EVENT_TYPE_META[typeId];
    if (!meta) continue;
    const rawId = String(item?.id ?? '').trim();
    if (!rawId || !/^[a-zA-Z0-9._-]{1,80}$/.test(rawId) || seenIds.has(rawId)) continue;
    seenIds.add(rawId);

    const eventMs = Date.parse(item?.date || '');
    if (!Number.isFinite(eventMs)) continue;
    if (eventMs < nowMs - 6 * HOUR_MS || eventMs > nowMs + 30 * DAY_MS) continue;

    const rawName = sanitizeExternalText(item?.name || meta.en, 100);
    const zhName = sanitizeExternalText(localizeSpaceflightEventName(rawName), 100);
    const locZh = sanitizeExternalText(localizeEventLocation(item?.location), 60);
    const locEn = sanitizeExternalText(item?.location || 'Space', 80);
    const timeZh = formatBeijingTime(eventMs);
    const timeUtc = new Date(eventMs).toISOString().slice(5, 16).replace('T', ' ');
    const combinedText = `${rawName} ${item?.location || ''} ${item?.description || ''}`;
    const target = resolveSpaceflightEventTarget(combinedText);
    const isDeepSpaceRelease = typeId === 13 && /bepicolombo|mercury|venus|mars|jupiter|lunar|moon|comet|asteroid|deep space/i.test(combinedText);
    const effMeta = isDeepSpaceRelease
      ? { ...meta, zh: '深空探测器分离', badgeZh: '深空任务', major: true }
      : meta;
    const highlight = effMeta.major || CHINA_LSP_PATTERNS.some(re => re.test(combinedText));

    const entry = {
      id: `remote:event:ll2:${rawId}`,
      revision: Math.max(1, ((Math.floor(eventMs / 60000) % 100000) * 100) + typeId),
      action: 'upsert',
      kind: 'spaceflight',
      title: `${effMeta.badgeZh} · ${zhName}`.slice(0, 120),
      titleEn: `${effMeta.badgeEn} · ${rawName}`.slice(0, 120),
      body: `${zhName}（${effMeta.zh}）预计北京时间 ${timeZh} 在${locZh}进行。任务时间可能随轨道与气象条件微调，可在星图中实时追踪目标位置。`,
      bodyEn: `${rawName} (${effMeta.en}) is scheduled at ${timeUtc} UTC (${locEn}). Timings may shift with orbital or weather conditions.`,
      at: eventMs,
      endAt: eventMs + 2 * HOUR_MS,
      target,
      panel: 'calendar',
      observerPlanet: 'Earth',
      badge: effMeta.badgeZh,
      badgeEn: effMeta.badgeEn,
      highlight,
      expiresAt: eventMs + 12 * HOUR_MS
    };
    try {
      assertSafeCalendarFeed({ entries: [entry] });
      entries.push(entry);
    } catch {
      // Skip any external event entry that trips content safety gate
    }
  }
  return entries;
}

async function fetchLaunchLibraryEventsJson() {
  return fetchJsonWithRetry(LAUNCH_LIBRARY_EVENTS_URL);
}

export function kpStormMetadata(kp) {
  if (kp >= 9) return { scale: 'G5', minLat: 30, labelZh: 'G5 极强地磁暴', labelEn: 'G5 Extreme Storm' };
  if (kp >= 8) return { scale: 'G4', minLat: 35, labelZh: 'G4 强地磁暴', labelEn: 'G4 Severe Storm' };
  if (kp >= 7) return { scale: 'G3', minLat: 40, labelZh: 'G3 强地磁暴', labelEn: 'G3 Strong Storm' };
  if (kp >= 6) return { scale: 'G2', minLat: 46, labelZh: 'G2 中等地磁暴', labelEn: 'G2 Moderate Storm' };
  return { scale: 'G1', minLat: 52, labelZh: 'G1 轻度地磁暴', labelEn: 'G1 Minor Storm' };
}

export function buildNoaaAuroraEntries(rows, nowMs = Date.now()) {
  if (!Array.isArray(rows) || rows.length < 2) return [];
  const windows = [];
  for (let i = 1; i < rows.length; i++) {
    const row = rows[i];
    if (!Array.isArray(row) || row.length < 2) continue;
    const rawTime = String(row[0] ?? '').trim();
    const kp = Number(row[1]);
    if (!Number.isFinite(kp) || kp < 5) continue;
    const iso = rawTime.includes('T') ? rawTime : rawTime.replace(' ', 'T') + 'Z';
    const ts = Date.parse(iso);
    if (!Number.isFinite(ts) || ts + 3 * 3600000 <= nowMs) continue;
    windows.push({ ts, kp });
  }
  if (windows.length === 0) return [];
  windows.sort((a, b) => a.ts - b.ts);

  // Merge contiguous 3-hour storm slots (<= 6h gap) into one clean alert per storm peak.
  const groups = [];
  for (const w of windows) {
    const last = groups[groups.length - 1];
    if (last && w.ts - last.endAt <= 6 * 3600000) {
      last.endAt = Math.max(last.endAt, w.ts + 3 * 3600000);
      if (w.kp > last.maxKp) {
        last.maxKp = w.kp;
        last.peakAt = w.ts;
      }
    } else {
      groups.push({ startAt: w.ts, peakAt: w.ts, endAt: w.ts + 3 * 3600000, maxKp: w.kp });
    }
  }

  return groups.map(g => {
    const meta = kpStormMetadata(g.maxKp);
    const dayTag = new Date(g.peakAt).toISOString().slice(0, 10);
    const kpStr = g.maxKp.toFixed(1).replace(/\.0$/, '');
    return {
      id: `remote:aurora:${dayTag}-${meta.scale.toLowerCase()}`,
      revision: Math.max(1, Math.round(g.maxKp * 10)),
      action: 'upsert',
      kind: 'aurora-alert',
      title: `${meta.labelZh}极光预警（Kp ${kpStr}）`,
      titleEn: `${meta.labelEn} Aurora Alert (Kp ${kpStr})`,
      body: `NOAA 空间天气预报峰值 Kp ${kpStr}（${meta.scale} 级）。北纬 ${meta.minLat}° 及以上地区夜间面向北方低空地平线有望观测或拍摄到极光，请避开城市光害并关注实时云量。`,
      bodyEn: `NOAA SWPC forecasts peak Kp ${kpStr} (${meta.scale}). Observers above ${meta.minLat}°N may spot or photograph aurora low on the northern horizon after dark under clear skies.`,
      at: g.peakAt,
      endAt: g.endAt,
      target: 'North',
      panel: 'calendar',
      observerPlanet: 'Earth',
      badge: `${meta.scale} 极光预警`,
      badgeEn: `${meta.scale} Aurora`,
      highlight: g.maxKp >= 6,
      regionFilter: { minLat: meta.minLat, maxLat: 90 },
      expiresAt: g.endAt + 6 * 3600000
    };
  });
}

// Parse standard MPC 1-line comet orbital elements (Soft00Cmt / comets.txt).
// Fixed columns: 14..18 year, 19..21 month, 22..29 day, 30..39 q(AU), 91..95 H, 96..100 G, 102..158 name.
export function parseMpcCometsText(text) {
  if (typeof text !== 'string' || !text.trim()) return [];
  const comets = [];
  for (const line of text.split(/\r?\n/)) {
    if (line.length < 105) continue;
    const year = Number(line.slice(14, 18).trim());
    const month = Number(line.slice(19, 21).trim());
    const dayFloat = Number(line.slice(22, 29).trim());
    const q = Number(line.slice(30, 39).trim());
    const absMag = Number(line.slice(91, 95).trim());
    const slope = Number(line.slice(96, 100).trim());
    const rawName = line.slice(102, 158).trim();
    if (!Number.isFinite(year) || !Number.isFinite(month) || !Number.isFinite(dayFloat) ||
        !Number.isFinite(q) || !Number.isFinite(absMag) || !rawName) {
      continue;
    }
    if (month < 1 || month > 12 || dayFloat < 1 || dayFloat >= 32 || q <= 0.01) continue;
    const wholeDay = Math.floor(dayFloat);
    const fracDayMs = Math.round((dayFloat - wholeDay) * DAY_MS);
    const perihelionMs = Date.UTC(year, month - 1, wholeDay) + fracDayMs;
    if (!Number.isFinite(perihelionMs)) continue;
    const safeSlope = Number.isFinite(slope) && slope > 0 ? slope : 4.0;
    comets.push({
      packedId: line.slice(0, 12).trim(),
      name: rawName,
      perihelionMs,
      q,
      absMag,
      slope: safeSlope
    });
  }
  return comets;
}

function cometSlug(name) {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 64) || 'comet';
}

// Select genuinely notable bright comets passing perihelion within [-45d, +60d] of nowMs.
// Emits `comet-alert` entries which also trigger the HarmonyOS app's automatic silent MPC comet sync.
export function buildMpcBrightCometEntries(text, nowMs = Date.now(), maxCount = 3) {
  const comets = parseMpcCometsText(text);
  const candidates = [];
  for (const c of comets) {
    const deltaDays = (c.perihelionMs - nowMs) / DAY_MS;
    if (deltaDays < -45 || deltaDays > 60) continue;
    if (c.q > 2.4) continue;
    // Conservative perihelion apparent magnitude estimate: m ≈ H + 5*log10(Delta_est) + 2.5*G*log10(q).
    const deltaEstAu = Math.max(0.4, Math.abs(c.q - 1.0) + 0.35);
    const peakMag = c.absMag + 5 * Math.log10(deltaEstAu) + 2.5 * c.slope * Math.log10(Math.max(0.05, c.q));
    if (!Number.isFinite(peakMag) || peakMag > 10.5) continue;
    candidates.push({ ...c, peakMag });
  }
  candidates.sort((a, b) => a.peakMag - b.peakMag);
  return candidates.slice(0, Math.max(1, maxCount)).map(c => {
    const dateStr = new Date(c.perihelionMs).toISOString().slice(0, 10);
    const magStr = c.peakMag.toFixed(1);
    const qStr = c.q.toFixed(2);
    const gearZh = c.peakMag <= 5.5
      ? '暗夜下有望肉眼可见，双筒望远镜观测更佳'
      : (c.peakMag <= 8.5 ? '建议使用双筒望远镜在暗夜低光害处寻觅' : '建议使用小型天文望远镜或深空摄影观测');
    const gearEn = c.peakMag <= 5.5
      ? 'Potentially visible to the unaided eye under dark skies, and striking in binoculars'
      : (c.peakMag <= 8.5 ? 'Best observed with binoculars under dark skies' : 'Best observed with a small telescope or astrophotography');
    const slug = cometSlug(c.name);
    return {
      id: `remote:comet:${slug}-${dateStr.slice(0, 4)}`,
      revision: Math.max(1, Math.round((15 - Math.max(-2, Math.min(14, c.peakMag))) * 10)),
      action: 'upsert',
      kind: 'comet-alert',
      title: `亮彗星过近日点：${c.name}`,
      titleEn: `Bright Comet Perihelion: ${c.name}`,
      body: `根据 MPC 最新轨道数据，彗星 ${c.name} 于 ${dateStr}（UTC）过近日点（近日距 ${qStr} AU），峰值估算约 ${magStr} 等。${gearZh}。应用已自动校验并同步最新彗星轨道。`,
      bodyEn: `Per latest MPC orbital elements, comet ${c.name} reaches perihelion on ${dateStr} UTC (q = ${qStr} AU) with estimated peak mag ~${magStr}. ${gearEn}.`,
      at: c.perihelionMs,
      endAt: c.perihelionMs + 14 * DAY_MS,
      target: c.name,
      panel: 'calendar',
      observerPlanet: 'Earth',
      badge: c.peakMag <= 6.0 ? '亮彗星' : '彗星观测',
      badgeEn: c.peakMag <= 6.0 ? 'Bright Comet' : 'Comet Watch',
      highlight: c.peakMag <= 6.5,
      expiresAt: c.perihelionMs + 45 * DAY_MS
    };
  });
}

export function validateAndNormalizeEntries(entries, nowMs = Date.now()) {
  if (!Array.isArray(entries)) throw new Error('entries must be an array');
  if (entries.length > MAX_ENTRIES) throw new Error(`entries exceed max ${MAX_ENTRIES}`);
  const out = [];
  for (const raw of entries) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('invalid entry object');
    const id = String(raw.id ?? '').trim();
    if (!VALID_ID_RE.test(id)) throw new Error(`invalid entry id: ${id}`);
    const revision = Number(raw.revision);
    if (!Number.isSafeInteger(revision) || revision < 1) throw new Error(`invalid revision on ${id}`);
    const action = String(raw.action ?? '').trim();
    if (!VALID_ACTIONS.has(action)) throw new Error(`invalid action on ${id}: ${action}`);
    if (raw.expiresAt !== undefined) {
      const exp = Number(raw.expiresAt);
      if (!Number.isFinite(exp)) throw new Error(`invalid expiresAt on ${id}`);
      if (exp <= nowMs) continue;
    }
    if (action === 'upsert') {
      if (typeof raw.title !== 'string' || !raw.title.trim()) throw new Error(`missing title on ${id}`);
      if (!Number.isFinite(Number(raw.at)) || Number(raw.at) <= 0) throw new Error(`invalid at on ${id}`);
    }
    out.push({
      ...raw,
      id: action === 'upsert' && !id.startsWith('remote:') ? `remote:${id}` : id,
      revision,
      action
    });
  }
  return out;
}

export function buildCalendarFeedArtifacts(entries, nowMs = Date.now()) {
  const normalized = validateAndNormalizeEntries(entries, nowMs);
  const generation = Math.max(1, Math.floor(nowMs / 1000));
  const feedDoc = {
    schemaVersion: 1,
    generation,
    updatedAt: nowMs,
    entries: normalized
  };
  const feedJson = JSON.stringify(feedDoc, null, 2) + '\n';
  const feedBytes = Buffer.from(feedJson, 'utf8');
  const sha256 = createHash('sha256').update(feedBytes).digest('hex');
  const feedFileName = `feed-${generation}.json`;
  const manifestDoc = {
    schemaVersion: 1,
    generation,
    updatedAt: nowMs,
    feedPath: `/v1/calendar/${feedFileName}`,
    bytes: feedBytes.byteLength,
    sha256
  };
  const manifestJson = JSON.stringify(manifestDoc, null, 2) + '\n';
  return { feedDoc, feedJson, feedFileName, manifestDoc, manifestJson };
}

async function atomicWrite(targetPath, content) {
  const tmpPath = `${targetPath}.tmp-${process.pid}`;
  await writeFile(tmpPath, content, 'utf8');
  await rename(tmpPath, targetPath);
}

const CALENDAR_SAFETY_PATTERNS = [
  /https?:\/\//i,
  /<\s*\/?\s*(?:script|iframe|a\b|img\b|style|object|embed)/i,
  /[\x00-\x08\x0b\x0c\x0e-\x1f]/,
  /(?:台独|港独|藏独|疆独|东突|中华民国|中華民國|台湾国|台灣國|满洲国|滿洲國)/,
  /(?:颠覆国家|推翻政府|分裂国家|煽动颠覆|色情|裸聊|约炮|赌博|博彩|刷单|杀猪盘|洗钱|毒品|冰毒|仿真枪)/,
];

function assertSafeCalendarFeed(feedDoc) {
  const walk = (node, path = 'root') => {
    if (typeof node === 'string') {
      for (const pattern of CALENDAR_SAFETY_PATTERNS) {
        if (pattern.test(node)) {
          throw new Error(`calendar safety gate blocked content at ${path}`);
        }
      }
      if (/(?:^|[^\u4e00-\u9fff])(?:台湾|台灣|香港|澳门|澳門)(?!特别行政区|地区|省)/.test(node) && !node.includes('中国')) {
        throw new Error(`calendar terminology gate blocked standalone region label at ${path}`);
      }
      return;
    }
    if (Array.isArray(node)) {
      node.forEach((item, idx) => walk(item, `${path}[${idx}]`));
      return;
    }
    if (node && typeof node === 'object') {
      for (const [k, v] of Object.entries(node)) {
        walk(v, `${path}.${k}`);
      }
    }
  };
  walk(feedDoc.entries ?? [], 'entries');
}

function needsZhPolish(entry) {
  if (!entry || typeof entry.id !== 'string') return false;
  if (!entry.id.startsWith('remote:rocket:ll2:') && !entry.id.startsWith('remote:event:ll2:')) return false;
  const title = String(entry.title || '');
  // 含 3 字母以上英文词、TBD?、xxx 等未充分中文化片段时交给联网模型润色一次并永久缓存
  return /[A-Za-z]{3,}|TBD\??|xxx/i.test(title);
}

async function enrichSpaceflightEntriesWithLlm(entries, cachePath) {
  if (!Array.isArray(entries) || entries.length === 0) return;
  let cache = {};
  if (cachePath) {
    try {
      const loaded = JSON.parse(await readFile(cachePath, 'utf8'));
      if (loaded && typeof loaded === 'object' && !Array.isArray(loaded)) cache = loaded;
    } catch {}
  }

  const pending = [];
  for (const entry of entries) {
    if (!needsZhPolish(entry)) continue;
    const key = `${entry.id}|${entry.titleEn || entry.title}`;
    if (cache[key] && typeof cache[key].titleZh === 'string' && cache[key].titleZh.trim()) {
      applyPolishedZh(entry, cache[key]);
    } else {
      pending.push({ key, entry });
    }
  }

  const apiKey = process.env.LLM_KEY || '';
  if (pending.length === 0 || !apiKey) return;

  const batch = pending.slice(0, 15);
  const endpoint = process.env.LLM_ENDPOINT || 'https://api.deepseek.com/chat/completions';
  const model = process.env.LLM_SEARCH_MODEL || 'deepseek-flash';
  const reqItems = batch.map(({ entry }) => ({
    id: entry.id,
    badge: entry.badge,
    titleCurrent: entry.title,
    titleEn: entry.titleEn || '',
    bodyEn: String(entry.bodyEn || '').slice(0, 180),
  }));

  const prompt =
    '请将以下航天发射与空间站/深空任务日历条目的中文标题润色为自然、准确、简洁的简体中文，并补充一句简短中文背景说明（≤45字）。\n' +
    '要求：\n' +
    '1. 遇到不熟悉的载荷代号、探测器或空间站任务，请调用 deepseek_web_search 联网核实官方中文译名；\n' +
    '2. titleZh 必须保留「<badge> · <自然中文任务名>」格式，长度 ≤ 52 字；如 `SatNet LEO Group TBD?` 润色为「低轨互联网卫星组网（批次待定）」，`USSF-xxx ("TH-4")` 润色为「美国太空军机密载荷任务（TH-4）」，`NROL-53` 可写「NROL-53 侦察卫星任务」，`Metop-SG B1` 可写「欧洲新一代极轨气象卫星 Metop-SG B1」；\n' +
    '3. missionZh 为 1 句客观中文背景（≤45字，不重复发射时间与发射场，不含网址或 HTML）；\n' +
    '4. 严格遵守中华人民共和国主权与官方规范表述，严禁臆造不确定的中文人名。\n' +
    '待处理列表：\n' + JSON.stringify(reqItems) + '\n\n' +
    '只返回严格 JSON：{"items":[{"id":"...","titleZh":"...","missionZh":"..."}]}，不要输出任何解释或代码块标记。';

  try {
    const resp = await fetch(endpoint, {
      method: 'POST',
      signal: AbortSignal.timeout(55000),
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model,
        tools: [{ type: 'deepseek_web_search', name: 'deepseek_web_search' }],
        messages: [
          { role: 'system', content: '你是严谨的中文航天科技编辑，擅长将 Launch Library 2 航天任务转为自然、准确的简体中文标题与一句话简介，只输出严格 JSON。' },
          { role: 'user', content: prompt },
        ],
        temperature: 0.1,
        max_tokens: 1800,
        stream: false,
      }),
    });
    if (!resp.ok) {
      console.error(`[calendar-feed] LLM zh polish HTTP ${resp.status}`);
      return;
    }
    const data = await resp.json();
    const content = String(data?.choices?.[0]?.message?.content || '').trim();
    const stripped = content.replace(/^```(?:json)?|```$/gm, '').trim();
    const m = stripped.match(/\{[\s\S]*\}/);
    if (!m) return;
    const parsed = JSON.parse(m[0]);
    const items = Array.isArray(parsed?.items) ? parsed.items : [];
    let dirty = false;
    for (const row of items) {
      const id = String(row?.id || '').trim();
      const titleZh = sanitizeExternalText(row?.titleZh || '', 110);
      const missionZh = sanitizeExternalText(row?.missionZh || '', 90);
      if (!id || !titleZh || !/[\u4e00-\u9fff]/.test(titleZh)) continue;
      const targetItem = batch.find(b => b.entry.id === id);
      if (!targetItem) continue;
      const candidate = { ...targetItem.entry };
      applyPolishedZh(candidate, { titleZh, missionZh });
      try {
        assertSafeCalendarFeed({ entries: [candidate] });
      } catch {
        continue;
      }
      targetItem.entry.title = candidate.title;
      targetItem.entry.body = candidate.body;
      cache[targetItem.key] = {
        titleZh,
        missionZh,
        source: 'deepseek-web-search',
        updatedAt: new Date().toISOString(),
      };
      dirty = true;
    }
    if (dirty && cachePath) {
      // 仅保留最近 400 条缓存，防止长期无限膨胀
      const keys = Object.keys(cache);
      if (keys.length > 400) {
        keys.sort((a, b) => String(cache[a]?.updatedAt || '').localeCompare(String(cache[b]?.updatedAt || '')));
        for (const k of keys.slice(0, keys.length - 400)) delete cache[k];
      }
      await mkdir(dirname(cachePath), { recursive: true });
      await atomicWrite(cachePath, `${JSON.stringify(cache, null, 2)}\n`);
    }
  } catch (err) {
    console.error(`[calendar-feed] LLM zh polish skipped: ${err instanceof Error ? err.message : String(err)}`);
  }
}

function applyPolishedZh(entry, cached) {
  if (cached?.titleZh) {
    entry.title = sanitizeExternalText(cached.titleZh, 120);
  }
  if (cached?.missionZh && typeof entry.body === 'string' && !entry.body.includes(cached.missionZh)) {
    const cleanNote = cached.missionZh.replace(/[。.]$/, '');
    entry.body = `${entry.body} 任务看点：${cleanNote}。`.slice(0, 480);
  }
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const curated = JSON.parse(await readFile(opts.input, 'utf8'));
  const combined = Array.isArray(curated.entries) ? curated.entries.slice() : [];
  const curatedIds = new Set(combined.map(e => String(e?.id ?? '').trim()));

  if (opts.withNoaa) {
    try {
      const resp = await fetch(NOAA_KP_FORECAST_URL, { signal: AbortSignal.timeout(15000) });
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const rows = await resp.json();
      for (const entry of buildNoaaAuroraEntries(rows, opts.nowMs)) {
        if (!curatedIds.has(entry.id)) combined.push(entry);
      }
    } catch (err) {
      console.error(`[calendar-feed] NOAA fetch skipped: ${err instanceof Error ? err.message : String(err)}`);
    }
  }

  if (opts.mpcComets) {
    try {
      let mpcText = '';
      if (/^https?:\/\//i.test(opts.mpcComets)) {
        const resp = await fetch(opts.mpcComets, { signal: AbortSignal.timeout(15000) });
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
        mpcText = await resp.text();
      } else {
        mpcText = await readFile(resolve(opts.mpcComets), 'utf8');
      }
      for (const entry of buildMpcBrightCometEntries(mpcText, opts.nowMs)) {
        if (!curatedIds.has(entry.id)) combined.push(entry);
      }
    } catch (err) {
      console.error(`[calendar-feed] MPC comets skipped: ${err instanceof Error ? err.message : String(err)}`);
    }
  }

  if (opts.withLaunches) {
    try {
      const json = await fetchLaunchLibraryJson();
      for (const entry of buildLaunchLibraryEntries(json, opts.nowMs)) {
        if (!curatedIds.has(entry.id)) combined.push(entry);
      }
    } catch (err) {
      console.error(`[calendar-feed] Launch Library fetch failed, preserving cached launches if any: ${err instanceof Error ? err.message : String(err)}`);
      if (opts.out) {
        try {
          const prevFeed = JSON.parse(await readFile(resolve(opts.out, 'feed.json'), 'utf8'));
          for (const prev of Array.isArray(prevFeed?.entries) ? prevFeed.entries : []) {
            if (typeof prev?.id === 'string' && prev.id.startsWith('remote:rocket:ll2:') &&
                Number(prev.expiresAt || 0) > opts.nowMs && !curatedIds.has(prev.id)) {
              combined.push(prev);
            }
          }
        } catch {
          // No previous feed available
        }
      }
    }
    try {
      await new Promise(r => setTimeout(r, 600));
      const eventsJson = await fetchLaunchLibraryEventsJson();
      for (const entry of buildLaunchLibraryEventEntries(eventsJson, opts.nowMs)) {
        if (!curatedIds.has(entry.id)) combined.push(entry);
      }
    } catch (err) {
      console.error(`[calendar-feed] Launch Library events fetch failed, preserving cached events if any: ${err instanceof Error ? err.message : String(err)}`);
      if (opts.out) {
        try {
          const prevFeed = JSON.parse(await readFile(resolve(opts.out, 'feed.json'), 'utf8'));
          for (const prev of Array.isArray(prevFeed?.entries) ? prevFeed.entries : []) {
            if (typeof prev?.id === 'string' && prev.id.startsWith('remote:event:ll2:') &&
                Number(prev.expiresAt || 0) > opts.nowMs && !curatedIds.has(prev.id)) {
              combined.push(prev);
            }
          }
        } catch {
          // No previous feed available
        }
      }
    }
  }

  if (opts.withLaunches && !opts.validateOnly) {
    await enrichSpaceflightEntriesWithLlm(combined, opts.zhCache);
  }

  const artifacts = buildCalendarFeedArtifacts(combined, opts.nowMs);
  assertSafeCalendarFeed(artifacts.feedDoc);
  if (opts.validateOnly || opts.dryRun || !opts.out) {
    console.log(JSON.stringify({
      ok: true,
      mode: opts.validateOnly ? 'validate-only' : 'dry-run',
      generation: artifacts.manifestDoc.generation,
      entryCount: artifacts.feedDoc.entries.length,
      bytes: artifacts.manifestDoc.bytes,
      sha256: artifacts.manifestDoc.sha256
    }, null, 2));
    return;
  }

async function signManifestIfKeyAvailable(manifestPath) {
  const keyPath = process.env.MANIFEST_SIGN_KEY || '/etc/skyinstrument-manifest-signing/manifest-signing-k1.pem';
  const keyId = process.env.MANIFEST_SIGN_KEY_ID || 'k1';
  try {
    await access(keyPath, fsConstants.R_OK);
  } catch {
    return false;
  }
  const [manifestBytes, pem] = await Promise.all([readFile(manifestPath), readFile(keyPath, 'utf8')]);
  const privateKey = createPrivateKey(pem);
  const sig = cryptoSign(null, manifestBytes, privateKey).toString('base64');
  const envelope = `${JSON.stringify({ alg: 'Ed25519', keyId, sig }, null, 2)}\n`;
  await atomicWrite(`${manifestPath}.sig`, envelope);
  return true;
}

  await mkdir(opts.out, { recursive: true });
  const manifestPath = resolve(opts.out, 'manifest.json');
  // Idempotent no-churn guard: if existing feed.json already holds identical entries and manifest.json
  // is valid, keep existing generation untouched so timers never trigger unnecessary client downloads
  // or accumulate redundant feed-<gen>.json files.
  try {
    const prevFeed = JSON.parse(await readFile(resolve(opts.out, 'feed.json'), 'utf8'));
    const prevManifest = JSON.parse(await readFile(manifestPath, 'utf8'));
    if (prevManifest && Number.isSafeInteger(prevManifest.generation) &&
        JSON.stringify(prevFeed?.entries ?? null) === JSON.stringify(artifacts.feedDoc.entries)) {
      let sigExists = true;
      try { await access(`${manifestPath}.sig`, fsConstants.R_OK); } catch { sigExists = false; }
      if (!sigExists) await signManifestIfKeyAvailable(manifestPath);
      console.log(`Calendar feed unchanged gen=${prevManifest.generation} entries=${artifacts.feedDoc.entries.length}`);
      return;
    }
  } catch {
    // First publish or corrupt previous files -> write fresh artifacts.
  }

  await atomicWrite(resolve(opts.out, artifacts.feedFileName), artifacts.feedJson);
  await atomicWrite(resolve(opts.out, 'feed.json'), artifacts.feedJson);
  await atomicWrite(manifestPath, artifacts.manifestJson);
  await signManifestIfKeyAvailable(manifestPath);

  // Retain only the latest 3 immutable feed-<generation>.json generations.
  try {
    const names = (await readdir(opts.out))
      .filter(n => /^feed-\d+\.json$/.test(n))
      .sort();
    for (const stale of names.slice(0, Math.max(0, names.length - 3))) {
      await unlink(resolve(opts.out, stale));
    }
  } catch {
    // Non-fatal cleanup
  }
  console.log(`Published calendar feed gen=${artifacts.manifestDoc.generation} entries=${artifacts.feedDoc.entries.length} sha256=${artifacts.manifestDoc.sha256}`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch(err => {
    console.error(`[calendar-feed] ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  });
}
