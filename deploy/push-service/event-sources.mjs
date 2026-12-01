import fs from 'node:fs';

const LAUNCH_LIBRARY_URL =
  'https://ll.thespacedevs.com/2.2.0/launch/upcoming/?limit=25&mode=list';
const CALENDAR_FEED_PATH = '/srv/tle-mirror/v1/calendar/feed.json';
const DAY_MS = 86400000;
const HOUR_MS = 3600000;

// Major annual meteor showers (UTC approximate peak dates + ZHR + radiant target)
const ANNUAL_METEOR_SHOWERS = [
  { id: 'quadrantids', month: 1, day: 3, hourUtc: 22, zhr: 110, zh: '象限仪座流星雨', en: 'Quadrantids', target: 'Quadrantids', major: true },
  { id: 'lyrids', month: 4, day: 22, hourUtc: 14, zhr: 18, zh: '天琴座流星雨', en: 'Lyrids', target: 'Lyrids', major: false },
  { id: 'eta-aquariids', month: 5, day: 6, hourUtc: 3, zhr: 50, zh: '宝瓶座η流星雨', en: 'Eta Aquariids', target: 'Eta Aquariids', major: true },
  { id: 'perseids', month: 8, day: 12, hourUtc: 20, zhr: 100, zh: '英仙座流星雨', en: 'Perseids', target: 'Perseids', major: true },
  { id: 'orionids', month: 10, day: 21, hourUtc: 18, zhr: 20, zh: '猎户座流星雨', en: 'Orionids', target: 'Orionids', major: false },
  { id: 'leonids', month: 11, day: 17, hourUtc: 20, zhr: 15, zh: '狮子座流星雨', en: 'Leonids', target: 'Leonids', major: false },
  { id: 'geminids', month: 12, day: 14, hourUtc: 12, zhr: 150, zh: '双子座流星雨', en: 'Geminids', target: 'Geminids', major: true },
  { id: 'ursids', month: 12, day: 22, hourUtc: 14, zhr: 10, zh: '小熊座流星雨', en: 'Ursids', target: 'Ursids', major: false },
];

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

const ROUTINE_NOISE_PATTERNS = [
  /starlink group/i,
  /oneweb/i,
  /kuiper/i,
];

function isNotableLaunch(launch) {
  const statusId = Number(launch?.status?.id ?? 0);
  // 1: Go for Launch, 2: TBD, 8: TBC (skip already launched 3/4/7 or Hold/Unknown unless Go/TBC)
  if (statusId !== 1 && statusId !== 8) return false;

  const text = `${launch?.name || ''} ${launch?.lsp_name || ''} ${launch?.mission || ''} ${launch?.location || ''}`;
  const isChina = CHINA_LSP_PATTERNS.some((re) => re.test(text));
  if (isChina) return true;

  const isLandmark = LANDMARK_LAUNCH_PATTERNS.some((re) => re.test(text));
  if (isLandmark) return true;

  if (ROUTINE_NOISE_PATTERNS.some((re) => re.test(text))) return false;
  // Also include resupply / human exploration / planetary science missions
  const mtype = String(launch?.mission_type || '').toLowerCase();
  if (['human exploration', 'planetary science', 'astrophysics', 'resupply', 'heliophysics'].includes(mtype)) {
    return true;
  }
  return false;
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
  if (/baikonur/i.test(loc)) return '拜科努尔发射场';
  if (/kourou|guiana/i.test(loc)) return '库鲁航天中心';
  if (/tanegashima/i.test(loc)) return '种子岛宇宙中心';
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
    .replace(/Shenzhou[\s-]+(\d+)/gi, '神舟$1号')
    .replace(/Tianzhou[\s-]+(\d+)/gi, '天舟$1号')
    .replace(/Starship/gi, '星舰 Starship')
    .replace(/Falcon Heavy/gi, '猎鹰重型')
    .replace(/Falcon 9 Block 5/gi, '猎鹰9号')
    .replace(/\|\s*Unknown Payload/gi, '· 轨道发射任务')
    .replace(/\s*\|\s*/g, ' · ')
    .trim();
}

export function formatTimeInOffset(ms, utcOffsetMinutes = 480) {
  const shifted = new Date(ms + utcOffsetMinutes * 60000);
  const mm = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(shifted.getUTCDate()).padStart(2, '0');
  const hh = String(shifted.getUTCHours()).padStart(2, '0');
  const mi = String(shifted.getUTCMinutes()).padStart(2, '0');
  return `${mm}-${dd} ${hh}:${mi}`;
}

let lastGoodRocketEvents = [];
let lastGoodRocketAt = 0;
const ROCKET_STALE_FALLBACK_MS = 6 * HOUR_MS;

function fallbackCachedRockets(nowMs, reason) {
  if (lastGoodRocketEvents.length > 0 && nowMs - lastGoodRocketAt < ROCKET_STALE_FALLBACK_MS) {
    const valid = lastGoodRocketEvents.filter((e) => Number(e.at) >= nowMs - 10 * 60000);
    if (valid.length > 0) {
      const ageMin = Math.round((nowMs - lastGoodRocketAt) / 60000);
      console.warn(`[event-sources] LL2 ${reason}; using ${valid.length} cached rocket events (age=${ageMin}m)`);
      return valid;
    }
  }
  console.warn(`[event-sources] LL2 ${reason}; no fresh rocket cache available`);
  return [];
}

async function fetchLaunchLibraryJson() {
  let lastErr = null;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const resp = await fetch(LAUNCH_LIBRARY_URL, {
        headers: {
          'User-Agent': 'SkyInstrument-Push/1.0 (https://skyinstrument.cn)',
          Accept: 'application/json',
        },
        signal: AbortSignal.timeout(12000),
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
    if (attempt === 0) {
      await new Promise((r) => setTimeout(r, 1500));
    }
  }
  throw lastErr || new Error('unknown fetch error');
}

export async function fetchUpcomingRocketEvents(nowMs = Date.now()) {
  try {
    const json = await fetchLaunchLibraryJson();
    const results = Array.isArray(json?.results) ? json.results : [];
    const events = [];
    for (const item of results) {
      if (!isNotableLaunch(item)) continue;
      const netMs = Date.parse(item?.net || '');
      if (!Number.isFinite(netMs)) continue;
      if (netMs < nowMs - 10 * 60000 || netMs > nowMs + 14 * DAY_MS) continue;

      const rawTitle = String(item?.name || 'Orbital Launch').trim();
      const zhName = localizeRocketName(rawTitle);
      const locZh = localizeLaunchLocation(item?.location);
      const statusAbbrev = String(item?.status?.abbrev || 'Go');
      const highlight = isHighlightLaunch(item);
      const timeZh = formatTimeInOffset(netMs, 480);

      events.push({
        id: `rocket:ll2:${item.id}`,
        topic: 'rocket',
        kind: 'rocket-launch',
        highlight,
        at: netMs,
        // Fire 30 minutes before launch (window: T-45m to T-5m)
        leadMinutes: 30,
        windowBeforeMs: 45 * 60000,
        windowAfterMs: 5 * 60000,
        titleZh: `火箭发射订阅 · ${zhName}`.slice(0, 56),
        bodyZh: `您订阅的航天发射：${zhName} 预计北京时间 ${timeZh} 于${locZh}发射（状态：${statusAbbrev}），点击打开星象仪查看。`,
        titleEn: `Subscribed Launch · ${rawTitle}`.slice(0, 56),
        bodyEn: `Subscribed rocket launch: ${rawTitle} scheduled at ${new Date(netMs).toISOString().slice(5, 16).replace('T', ' ')} UTC from ${item?.location || 'launch site'}.`,
        clickData: {
          panel: 'calendar',
          eventId: `remote:rocket:ll2:${item.id}`,
          kind: 'spaceflight',
          target: 'ISS (ZARYA)',
          eventAt: new Date(netMs).toISOString(),
          landingTitle: `火箭发射 · ${zhName}`.slice(0, 64),
          landingSource: 'push',
        },
        source: 'launch-library-2',
      });
    }
    lastGoodRocketEvents = events;
    lastGoodRocketAt = nowMs;
    return events;
  } catch (err) {
    return fallbackCachedRockets(nowMs, `fetch failed: ${err.message}`);
  }
}

export function loadCalendarFeedEvents(nowMs = Date.now(), feedPath = CALENDAR_FEED_PATH) {
  if (!fs.existsSync(feedPath)) return [];
  try {
    const doc = JSON.parse(fs.readFileSync(feedPath, 'utf8'));
    const entries = Array.isArray(doc?.entries) ? doc.entries : [];
    const events = [];
    for (const entry of entries) {
      if (!entry || entry.action === 'retract' || !entry.id) continue;
      const atMs = Number(entry.at);
      const expiresAt = Number(entry.expiresAt || atMs + 7 * DAY_MS);
      if (!Number.isFinite(atMs) || expiresAt <= nowMs) continue;

      const kind = String(entry.kind || 'transient');
      const isAurora = kind === 'aurora-alert';
      const isComet = kind === 'comet-alert' || kind === 'comet-event';
      const isMeteor = kind === 'meteor-peak' || kind === 'meteor-outburst';
      const isRocket = kind === 'rocket-launch' || kind === 'spaceflight';
      // LL2 launches in calendar feed are already scheduled with T-30m precision by fetchUpcomingRocketEvents;
      // skip here so we never double-notify or fire days in advance.
      if (isRocket && String(entry.id).startsWith('remote:rocket:ll2:')) continue;

      const topic = isRocket
        ? 'rocket'
        : isMeteor
          ? 'meteor'
          : 'transient';

      const minLat = Number.isFinite(entry?.regionFilter?.minLat)
        ? Number(entry.regionFilter.minLat)
        : null;

      // Transient alerts (aurora / bright comet / sudden outburst) should fire as soon as active
      // within [at - 3d, expiresAt] for comets, or [at - 12h, endAt] for aurora.
      // Curated rocket launches fire in the standard T-45m .. T-5m liftoff window.
      const windowBeforeMs = isRocket ? 45 * 60000 : isAurora ? 12 * HOUR_MS : 3 * DAY_MS;
      const endAt = Number(entry.endAt || atMs + 2 * DAY_MS);
      const windowAfterMs = isRocket ? 5 * 60000 : Math.max(HOUR_MS, endAt - atMs);

      const titleZh = isRocket
        ? `火箭发射订阅 · ${String(entry.title || '航天发射')}`.slice(0, 56)
        : `订阅天象 · ${String(entry.title || '突发天象')}`.slice(0, 56);
      const bodyZh = `您订阅的天象提醒：${String(entry.body || entry.title || '')}`.slice(0, 210);
      const titleEn = isRocket
        ? `Subscribed Launch · ${String(entry.titleEn || entry.title || 'Launch')}`.slice(0, 56)
        : `Subscribed Alert · ${String(entry.titleEn || entry.title || 'Sky Alert')}`.slice(0, 56);
      const bodyEn = `Subscribed sky alert: ${String(entry.bodyEn || entry.body || '')}`.slice(0, 210);

      const target = String(entry.target || '').trim();
      const panel = (isComet || isAurora) && target.length > 0 ? 'sky' : 'calendar';

      events.push({
        id: `feed:${entry.id}:r${entry.revision ?? 1}`,
        topic,
        kind,
        highlight: entry.highlight === true || isAurora || isComet,
        at: atMs,
        minLat,
        windowBeforeMs,
        windowAfterMs,
        immediateIfActive: !isRocket,
        titleZh,
        bodyZh,
        titleEn,
        bodyEn,
        clickData: {
          panel,
          eventId: String(entry.id),
          kind,
          target,
          eventAt: new Date(atMs).toISOString(),
          landingTitle: String(entry.title || '').slice(0, 64),
          landingSource: 'push',
        },
        source: 'tle-mirror-calendar-feed',
      });
    }
    return events;
  } catch (err) {
    console.warn('[event-sources] calendar feed read failed:', err.message);
    return [];
  }
}

export function buildUpcomingMeteorEvents(nowMs = Date.now()) {
  const nowYear = new Date(nowMs).getUTCFullYear();
  const events = [];
  for (const year of [nowYear, nowYear + 1]) {
    for (const s of ANNUAL_METEOR_SHOWERS) {
      const peakMs = Date.UTC(year, s.month - 1, s.day, s.hourUtc, 0, 0);
      if (peakMs < nowMs - 12 * HOUR_MS || peakMs > nowMs + 45 * DAY_MS) continue;
      const peakBj = formatTimeInOffset(peakMs, 480);
      events.push({
        id: `meteor:${year}:${s.id}`,
        topic: 'meteor',
        kind: 'meteor-peak',
        highlight: s.major,
        at: peakMs,
        // Smart window: 12h..36h before peak (specifically fired in user's evening window or 1h before)
        windowBeforeMs: 30 * HOUR_MS,
        windowAfterMs: 2 * HOUR_MS,
        useTimingMode: true,
        titleZh: `流星雨订阅 · ${s.zh}极大`.slice(0, 56),
        bodyZh: `您订阅的${s.zh}预计北京时间 ${peakBj} 迎极大（ZHR≈${s.zhr}），建议入夜后避开城市光害观测，点击查看辐射点方位。`,
        titleEn: `Subscribed Meteor Peak · ${s.en}`.slice(0, 56),
        bodyEn: `Subscribed ${s.en} meteor shower peaks around ${new Date(peakMs).toISOString().slice(5, 16).replace('T', ' ')} UTC (ZHR ~${s.zhr}). Tap to locate the radiant.`,
        clickData: {
          panel: 'calendar',
          eventId: `meteor-${year}-${s.id}`,
          kind: 'meteor-peak',
          target: s.target,
          eventAt: new Date(peakMs).toISOString(),
          landingTitle: `${s.zh}极大`.slice(0, 64),
          landingSource: 'push',
        },
        source: 'annual-meteor-catalog',
      });
    }
  }
  return events;
}

export function loadCuratedPushEvents(curatedPath, nowMs = Date.now()) {
  if (!curatedPath || !fs.existsSync(curatedPath)) return [];
  try {
    const doc = JSON.parse(fs.readFileSync(curatedPath, 'utf8'));
    const items = Array.isArray(doc?.events) ? doc.events : [];
    return items.filter((e) => {
      if (!e || !e.id || !e.topic || !e.titleZh) return false;
      const expiresAt = Number(e.expiresAt || Number(e.at || nowMs) + 2 * DAY_MS);
      return expiresAt > nowMs;
    });
  } catch (err) {
    console.warn('[event-sources] curated events read failed:', err.message);
    return [];
  }
}
