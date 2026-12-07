import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {
  loadServiceAccount,
  revokeNotification,
  sendSubscriptionNotification,
} from './huawei-push.mjs';
import {
  buildUpcomingMeteorEvents,
  fetchUpcomingRocketEvents,
  formatTimeInOffset,
  loadCalendarFeedEvents,
  loadCuratedPushEvents,
} from './event-sources.mjs';
import {
  compassDirection,
  fuzzCoord5km,
  getUpcomingPassesForGrid,
  gridKeyFor5km,
  hasCachedGrid,
  loadActiveStarlinkTrains,
} from './satellite-pass.mjs';

const HOST = process.env.HOST || '127.0.0.1';
const PORT = Number(process.env.PORT || 8095);
const STATE_DIR = process.env.STATE_DIR || '/var/lib/skyinstrument-push';
const SERVICE_ACCOUNT_PATH =
  process.env.PUSH_SERVICE_ACCOUNT_PATH || '/etc/skyinstrument-push/service-account.json';
const RECEIPT_USER = process.env.PUSH_RECEIPT_USER || '';
const RECEIPT_SECRET = process.env.PUSH_RECEIPT_SECRET || '';
const ADMIN_TOKEN = process.env.PUSH_ADMIN_TOKEN || '';
const MAX_BODY_BYTES = 256 * 1024;
const EVENT_REFRESH_INTERVAL_MS = 30 * 60 * 1000;
const DISPATCH_INTERVAL_MS = 60 * 1000; // 1-minute tick for pinpoint satellite pass lead-time accuracy
const SENT_RETENTION_MS = 30 * 86400000;
const SUBSCRIBER_STALE_MS = 180 * 86400000;

// Anti-abuse & DoS protection limits (open-source safe: zero reliance on client-side secrets)
const TOKEN_CHARSET_RE = /^[A-Za-z0-9._:+/=-]{64,384}$/;
const MAX_SUBSCRIPTIONS = 20000;
const MAX_TOKENS_PER_IP = 12;
const MAX_WRITES_PER_IP_HOUR = 40;
const INVALID_TOKEN_BLOCK_THRESHOLD = 3;
const IP_BLOCK_DURATION_MS = 24 * 3600000;
const MAX_NEW_GRIDS_PER_TICK = 40;
const MAX_SATELLITE_GRIDS_PER_TICK = 500;
const SAVE_DEBOUNCE_MS = 2000;
const IP_TRACK_MAX_ENTRIES = 10000;
// Ephemeral per-boot HMAC salt for in-memory IP quota keys (never written to disk)
const IP_HASH_SALT = crypto.randomBytes(32);

const RECEIPT_LOG_PATH = path.join(STATE_DIR, 'receipts.ndjson');
const INVALID_TOKENS_PATH = path.join(STATE_DIR, 'invalid-tokens.ndjson');
const SUBSCRIPTIONS_PATH = path.join(STATE_DIR, 'subscriptions.json');
const SENT_LOG_PATH = path.join(STATE_DIR, 'sent-log.json');
const CURATED_EVENTS_PATH = path.join(STATE_DIR, 'curated-events.json');
const EVENTS_CACHE_PATH = path.join(STATE_DIR, 'events-cache.json');

// Huawei Push Kit V2 receipt result codes indicating permanent invalid token / app uninstalled
const PERMANENT_INVALID_RESULTS = new Set([2, 5, 27]);

fs.mkdirSync(STATE_DIR, { recursive: true, mode: 0o700 });

let serviceAccount = null;
try {
  serviceAccount = loadServiceAccount(SERVICE_ACCOUNT_PATH);
} catch (err) {
  console.error('[skyinstrument-push] failed to load service account:', err.message);
}

function readJsonSafe(filePath, fallback) {
  try {
    if (!fs.existsSync(filePath)) return fallback;
    return JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch {
    return fallback;
  }
}

function writeJsonAtomic(filePath, data) {
  const tmp = `${filePath}.tmp.${process.pid}.${Date.now()}`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, filePath);
}

function hashToken(token) {
  if (typeof token !== 'string' || !token) return '';
  return crypto.createHash('sha256').update(token).digest('hex').slice(0, 24);
}

function maskToken(token) {
  if (typeof token !== 'string' || token.length < 12) return 'short_or_empty';
  return `${token.slice(0, 6)}...${token.slice(-4)}`;
}

function appendNdjson(filePath, record) {
  const line = `${JSON.stringify(record)}\n`;
  fs.appendFile(filePath, line, { mode: 0o600 }, (err) => {
    if (err) console.error('[skyinstrument-push] log append failed:', err.message);
  });
}

// Persistent state in memory (synced via debounced atomic writes + graceful shutdown flush)
const subscriptions = readJsonSafe(SUBSCRIPTIONS_PATH, {});
const sentLog = readJsonSafe(SENT_LOG_PATH, {});
let cachedEvents = readJsonSafe(EVENTS_CACHE_PATH, []);
let lastEventRefreshAt = 0;
let lastDispatchAt = 0;
let dispatchRunning = false;

// Ephemeral in-memory anti-abuse state (never persisted to disk; zero raw IP stored)
const tokenIpMap = new Map(); // tokenHash -> ipKey
const ipWriteLog = new Map(); // ipKey -> number[] (timestamps in last hour)
const ipBadTokenStats = new Map(); // ipKey -> { count, lastAt, blockedUntilMs }

let subsSaveTimer = null;
let subsDirty = false;
let sentSaveTimer = null;
let sentDirty = false;

function clientIpKey(req) {
  const xff = req.headers['x-forwarded-for'];
  const rawXff = Array.isArray(xff) ? xff[0] : (typeof xff === 'string' ? xff : '');
  const ip = (rawXff ? rawXff.split(',')[0].trim() : '') || req.socket?.remoteAddress || 'unknown';
  return crypto.createHmac('sha256', IP_HASH_SALT).update(ip).digest('hex').slice(0, 16);
}

function isIpBlocked(ipKey, nowMs = Date.now()) {
  const stat = ipBadTokenStats.get(ipKey);
  if (!stat) return false;
  if (stat.blockedUntilMs > nowMs) return true;
  if (nowMs - stat.lastAt > IP_BLOCK_DURATION_MS) {
    ipBadTokenStats.delete(ipKey);
  }
  return false;
}

function consumeIpWriteQuota(ipKey, nowMs = Date.now()) {
  const cutoff = nowMs - 3600000;
  let list = ipWriteLog.get(ipKey);
  if (!list) {
    if (ipWriteLog.size >= IP_TRACK_MAX_ENTRIES) {
      const oldestKey = ipWriteLog.keys().next().value;
      if (oldestKey !== undefined) ipWriteLog.delete(oldestKey);
    }
    list = [];
    ipWriteLog.set(ipKey, list);
  }
  const fresh = list.filter((ts) => ts > cutoff);
  if (fresh.length >= MAX_WRITES_PER_IP_HOUR) {
    ipWriteLog.set(ipKey, fresh);
    return false;
  }
  fresh.push(nowMs);
  ipWriteLog.set(ipKey, fresh);
  return true;
}

function countTokensForIp(ipKey) {
  let count = 0;
  for (const [tHash, ownerIp] of tokenIpMap.entries()) {
    if (ownerIp === ipKey) {
      if (subscriptions[tHash]) count += 1;
      else tokenIpMap.delete(tHash);
    }
  }
  return count;
}

function recordBadTokenForHash(tokenHash, nowMs = Date.now()) {
  const ipKey = tokenIpMap.get(tokenHash);
  tokenIpMap.delete(tokenHash);
  if (!ipKey) return;
  const prev = ipBadTokenStats.get(ipKey);
  const count = prev && nowMs - prev.lastAt < IP_BLOCK_DURATION_MS ? prev.count + 1 : 1;
  const blockedUntilMs =
    count >= INVALID_TOKEN_BLOCK_THRESHOLD ? nowMs + IP_BLOCK_DURATION_MS : (prev?.blockedUntilMs ?? 0);
  if (ipBadTokenStats.size >= IP_TRACK_MAX_ENTRIES && !prev) {
    const oldestKey = ipBadTokenStats.keys().next().value;
    if (oldestKey !== undefined) ipBadTokenStats.delete(oldestKey);
  }
  ipBadTokenStats.set(ipKey, { count, lastAt: nowMs, blockedUntilMs });
  if (count === INVALID_TOKEN_BLOCK_THRESHOLD) {
    console.warn(`[skyinstrument-push] circuit-breaker blocked ipKey=${ipKey} for 24h after ${count} invalid tokens`);
  }
}

function pruneAntiAbuseMaps(nowMs = Date.now()) {
  const hourAgo = nowMs - 3600000;
  for (const [k, list] of ipWriteLog.entries()) {
    const fresh = list.filter((ts) => ts > hourAgo);
    if (fresh.length === 0) ipWriteLog.delete(k);
    else ipWriteLog.set(k, fresh);
  }
  for (const [k, stat] of ipBadTokenStats.entries()) {
    if (stat.blockedUntilMs <= nowMs && nowMs - stat.lastAt > IP_BLOCK_DURATION_MS) {
      ipBadTokenStats.delete(k);
    }
  }
  for (const tHash of tokenIpMap.keys()) {
    if (!subscriptions[tHash]) tokenIpMap.delete(tHash);
  }
}

if (!fs.existsSync(CURATED_EVENTS_PATH)) {
  writeJsonAtomic(CURATED_EVENTS_PATH, {
    schemaVersion: 1,
    description:
      'Optional curated breaking events (rocket launches, bright comets, meteor outbursts) pushed by skyinstrument-push',
    events: [],
  });
}

function flushSubscriptionsNow() {
  if (subsSaveTimer) {
    clearTimeout(subsSaveTimer);
    subsSaveTimer = null;
  }
  if (!subsDirty) return;
  subsDirty = false;
  writeJsonAtomic(SUBSCRIPTIONS_PATH, subscriptions);
}

function saveSubscriptions() {
  subsDirty = true;
  if (subsSaveTimer) return;
  subsSaveTimer = setTimeout(() => {
    subsSaveTimer = null;
    if (!subsDirty) return;
    subsDirty = false;
    try {
      writeJsonAtomic(SUBSCRIPTIONS_PATH, subscriptions);
    } catch (err) {
      console.error('[skyinstrument-push] saveSubscriptions failed:', err.message);
      subsDirty = true;
    }
  }, SAVE_DEBOUNCE_MS);
}

function flushSentLogNow() {
  if (sentSaveTimer) {
    clearTimeout(sentSaveTimer);
    sentSaveTimer = null;
  }
  if (!sentDirty) return;
  sentDirty = false;
  const cutoff = Date.now() - SENT_RETENTION_MS;
  for (const key of Object.keys(sentLog)) {
    if ((sentLog[key]?.sentAt ?? 0) < cutoff) {
      delete sentLog[key];
    }
  }
  writeJsonAtomic(SENT_LOG_PATH, sentLog);
}

function saveSentLog() {
  sentDirty = true;
  if (sentSaveTimer) return;
  sentSaveTimer = setTimeout(() => {
    sentSaveTimer = null;
    try {
      flushSentLogNow();
    } catch (err) {
      console.error('[skyinstrument-push] saveSentLog failed:', err.message);
      sentDirty = true;
    }
  }, SAVE_DEBOUNCE_MS);
}

function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function readBody(req, maxBytes) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > maxBytes) {
        reject(Object.assign(new Error('payload_too_large'), { statusCode: 413 }));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

function parseCallbackHeader(headerValue) {
  if (!headerValue || typeof headerValue !== 'string') return null;
  const parsed = {};
  for (const part of headerValue.split(';')) {
    const eq = part.indexOf('=');
    if (eq <= 0) continue;
    const k = part.slice(0, eq).trim();
    const v = part.slice(eq + 1).trim();
    if (k) parsed[k] = v;
  }
  if (!parsed.timestamp || !parsed.nonce || !parsed.value) return null;
  return parsed;
}

function timingSafeStrEqual(a, b) {
  try {
    const ba = Buffer.from(String(a), 'utf8');
    const bb = Buffer.from(String(b), 'utf8');
    if (ba.length !== bb.length) return false;
    return crypto.timingSafeEqual(ba, bb);
  } catch {
    return false;
  }
}

function verifyHuaweiReceiptHeader(headerValue) {
  if (!RECEIPT_SECRET) return { ok: false, reason: 'secret_not_configured' };
  const fields = parseCallbackHeader(headerValue);
  if (!fields) return { ok: false, reason: 'missing_or_malformed_header' };

  const tsMs = Number(fields.timestamp);
  if (!Number.isFinite(tsMs) || Math.abs(Date.now() - tsMs) > 15 * 60 * 1000) {
    return { ok: false, reason: 'timestamp_out_of_window' };
  }

  const signingInput = `${fields.timestamp}${fields.nonce}${RECEIPT_USER}`;
  const expectedBase64Key = crypto
    .createHmac('sha256', Buffer.from(RECEIPT_SECRET, 'base64'))
    .update(signingInput, 'utf8')
    .digest('base64');
  if (timingSafeStrEqual(expectedBase64Key, fields.value)) {
    return { ok: true, mode: 'base64-key' };
  }

  const expectedUtf8Key = crypto
    .createHmac('sha256', Buffer.from(RECEIPT_SECRET, 'utf8'))
    .update(signingInput, 'utf8')
    .digest('base64');
  if (timingSafeStrEqual(expectedUtf8Key, fields.value)) {
    return { ok: true, mode: 'utf8-key' };
  }

  return { ok: false, reason: 'signature_mismatch' };
}

function isQuietMinute(minuteOfDay, startMin, endMin) {
  if (startMin === endMin) return false;
  if (startMin < endMin) {
    return minuteOfDay >= startMin && minuteOfDay < endMin;
  }
  return minuteOfDay >= startMin || minuteOfDay < endMin;
}

function localMinuteOfDay(nowMs, utcOffsetMinutes) {
  const shifted = new Date(nowMs + utcOffsetMinutes * 60000);
  return shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
}

function stableNotifyId(eventId) {
  const hash = crypto.createHash('sha256').update(String(eventId)).digest();
  // Positive 31-bit integer (100000 .. 2000000000)
  return 100000 + (hash.readUInt32BE(0) % 1999900000);
}

function normalizeSubscriptionBody(body) {
  if (!body || typeof body !== 'object') return { error: 'invalid_payload' };
  const token = typeof body.token === 'string' ? body.token.trim() : '';
  if (!TOKEN_CHARSET_RE.test(token)) {
    return { error: 'invalid_token' };
  }

  const rawTopics = body.topics && typeof body.topics === 'object' ? body.topics : {};
  const topics = {
    rocket: rawTopics.rocket === true,
    transient: rawTopics.transient === true,
    meteor: rawTopics.meteor === true,
    satellite: rawTopics.satellite === true,
    planet: rawTopics.planet === true,
    moon: rawTopics.moon === true,
  };

  const timingMode =
    body.timingMode === 'day_before' || body.timingMode === 'just_in_time'
      ? body.timingMode
      : 'smart';

  const passLeadMinutes = Number.isFinite(body.passLeadMinutes)
    ? Math.min(60, Math.max(0, Math.round(body.passLeadMinutes)))
    : 10;

  const dndStart = Number.isInteger(body.dndStartMinutes)
    ? Math.min(1439, Math.max(0, body.dndStartMinutes))
    : 22 * 60 + 30;
  const dndEnd = Number.isInteger(body.dndEndMinutes)
    ? Math.min(1439, Math.max(0, body.dndEndMinutes))
    : 6 * 60 + 30;
  const utcOffsetMinutes = Number.isFinite(body.utcOffsetMinutes)
    ? Math.min(840, Math.max(-720, Math.round(body.utcOffsetMinutes)))
    : 480;

  // Privacy redline:
  // - Only retain 5 km fuzzed (lat, lon) when user explicitly enables `topics.satellite`.
  // - Otherwise drop `coarseLon` completely and retain at most 1° integer `coarseLat` for aurora filtering.
  let coarseLat = null;
  let coarseLon = null;
  if (topics.satellite) {
    coarseLat = fuzzCoord5km(body.coarseLat, -90, 90);
    coarseLon = fuzzCoord5km(body.coarseLon, -180, 180);
  } else if (topics.transient && typeof body.coarseLat === 'number' && Number.isFinite(body.coarseLat)) {
    coarseLat = Math.min(90, Math.max(-90, Math.round(body.coarseLat)));
  }

  const nowMs = Date.now();
  let localSatelliteCoveredUntilMs = 0;
  if (
    topics.satellite &&
    typeof body.localSatelliteCoveredUntilMs === 'number' &&
    Number.isFinite(body.localSatelliteCoveredUntilMs) &&
    body.localSatelliteCoveredUntilMs > 0
  ) {
    // Cap client-reported local horizon at 72 hours so stale/buggy clocks cannot permanently mute cloud fallback
    localSatelliteCoveredUntilMs = Math.min(
      nowMs + 72 * 3600000,
      Math.max(0, Math.round(body.localSatelliteCoveredUntilMs)),
    );
  }

  const language =
    typeof body.language === 'string' && body.language.toLowerCase().startsWith('en')
      ? 'en'
      : 'zh';

  return {
    record: {
      token,
      tokenHash: hashToken(token),
      topics,
      highlightOnly: body.highlightOnly === true,
      timingMode,
      passLeadMinutes,
      dndEnabled: body.dndEnabled !== false,
      dndSatelliteOnly: body.dndSatelliteOnly !== false,
      dndStartMinutes: dndStart,
      dndEndMinutes: dndEnd,
      utcOffsetMinutes,
      coarseLat,
      coarseLon,
      localSatelliteCoveredUntilMs,
      language,
      updatedAt: nowMs,
    },
  };
}

function hasAnyActiveCloudTopic(topics) {
  return Boolean(topics?.rocket || topics?.transient || topics?.meteor || topics?.satellite);
}

async function refreshEvents(nowMs = Date.now()) {
  const [rockets, calendarFeed, meteors, curated] = await Promise.all([
    fetchUpcomingRocketEvents(nowMs),
    Promise.resolve(loadCalendarFeedEvents(nowMs)),
    Promise.resolve(buildUpcomingMeteorEvents(nowMs)),
    Promise.resolve(loadCuratedPushEvents(CURATED_EVENTS_PATH, nowMs)),
  ]);

  const byId = new Map();
  for (const list of [rockets, calendarFeed, meteors, curated]) {
    for (const ev of list) {
      if (ev && ev.id) byId.set(ev.id, ev);
    }
  }
  cachedEvents = Array.from(byId.values()).sort((a, b) => (a.at || 0) - (b.at || 0));
  lastEventRefreshAt = nowMs;
  writeJsonAtomic(EVENTS_CACHE_PATH, cachedEvents);
  console.log(
    `[skyinstrument-push] events refreshed total=${cachedEvents.length} rockets=${rockets.length} feed=${calendarFeed.length} meteors=${meteors.length} curated=${curated.length}`,
  );
  return cachedEvents;
}

function shouldFireEventForSubscriber(event, sub, nowMs) {
  const topics = sub.topics || {};
  if (!topics[event.topic]) return false;
  if (sub.highlightOnly && event.highlight !== true) return false;

  // Coarse latitude filter for aurora alerts
  if (event.minLat !== null && event.minLat !== undefined && typeof sub.coarseLat === 'number') {
    if (Math.abs(sub.coarseLat) < event.minLat - 3) return false;
  }

  // Quiet hours check (skip during quiet hours if user enabled global DND, i.e., dndEnabled && !dndSatelliteOnly)
  if (sub.dndEnabled && !sub.dndSatelliteOnly) {
    const localMin = localMinuteOfDay(nowMs, sub.utcOffsetMinutes ?? 480);
    if (isQuietMinute(localMin, sub.dndStartMinutes ?? 1350, sub.dndEndMinutes ?? 390)) {
      return false;
    }
  }

  // Time window check
  const at = Number(event.at);
  if (!Number.isFinite(at)) return false;

  if (event.immediateIfActive) {
    const earliest = at - (event.windowBeforeMs ?? 3 * 86400000);
    const latest = at + (event.windowAfterMs ?? 2 * 86400000);
    return nowMs >= earliest && nowMs <= latest;
  }

  if (event.useTimingMode) {
    const mode = sub.timingMode || 'smart';
    if (mode === 'just_in_time') {
      return nowMs >= at - 75 * 60000 && nowMs <= at + 15 * 60000;
    }
    // smart / day_before: fire on the evening before peak (within 36h before peak).
    // Default evening window is 18:00..21:30; if user enabled global DND starting earlier in the evening
    // (e.g. 19:00), adapt the safe window earlier so the preview fires before quiet hours instead of dropping.
    const diff = at - nowMs;
    if (diff < 60 * 60000 || diff > 36 * 3600000) return false;
    const localMin = localMinuteOfDay(nowMs, sub.utcOffsetMinutes ?? 480);
    let winStart = 18 * 60;
    let winEnd = 21 * 60 + 30;
    if (sub.dndEnabled && !sub.dndSatelliteOnly) {
      const dndStart = sub.dndStartMinutes ?? 1350;
      if (dndStart > 12 * 60 && dndStart <= 21 * 60 + 30) {
        const safeEnd = Math.max(12 * 60, dndStart - 15);
        winEnd = Math.min(winEnd, safeEnd);
        winStart = Math.min(winStart, Math.max(12 * 60, safeEnd - 120));
      }
    }
    return localMin >= winStart && localMin <= winEnd;
  }

  // Default (rocket launch): fire in [at - windowBeforeMs, at - windowAfterMs]
  const startWindow = at - (event.windowBeforeMs ?? 45 * 60000);
  const endWindow = at - (event.windowAfterMs ?? 5 * 60000);
  return nowMs >= startWindow && nowMs <= endWindow;
}

async function runDispatchPass(nowMs = Date.now()) {
  if (dispatchRunning || !serviceAccount) return { skipped: true, sent: 0 };
  dispatchRunning = true;
  let sentCount = 0;
  let failedCount = 0;
  let sentMutated = false;
  let subMutated = false;

  try {
    // Prune very stale subscriptions (> 180 days without refresh)
    for (const [k, sub] of Object.entries(subscriptions)) {
      if ((sub?.updatedAt ?? 0) < nowMs - SUBSCRIBER_STALE_MS) {
        delete subscriptions[k];
        subMutated = true;
      }
    }

    const activeSubs = Object.values(subscriptions);
    for (const event of cachedEvents) {
      for (const sub of activeSubs) {
        const dedupKey = `${event.id}|${sub.tokenHash}`;
        if (sentLog[dedupKey]) continue;
        if (!shouldFireEventForSubscriber(event, sub, nowMs)) continue;

        const isEn = sub.language === 'en';
        const title = isEn ? (event.titleEn || event.titleZh) : event.titleZh;
        const body = isEn ? (event.bodyEn || event.bodyZh) : event.bodyZh;
        const notifyId = stableNotifyId(event.id);

        try {
          const result = await sendSubscriptionNotification(serviceAccount, {
            token: sub.token,
            title,
            body,
            notifyId,
            biTag: `sky:${event.topic}`,
            clickData: event.clickData,
            language: sub.language,
            ttl: event.topic === 'rocket' ? 3600 : 21600,
          });

          if (result.ok) {
            sentLog[dedupKey] = {
              sentAt: nowMs,
              eventId: event.id,
              topic: event.topic,
              requestId: result.requestId,
              notifyId,
            };
            sentMutated = true;
            sentCount += 1;
            console.log(
              `[skyinstrument-push] dispatched event=${event.id} to=${maskToken(sub.token)} reqId=${result.requestId}`,
            );
          } else {
            failedCount += 1;
            console.warn(
              `[skyinstrument-push] send failed event=${event.id} to=${maskToken(sub.token)} code=${result.code} msg=${result.msg}`,
            );
            // 80300007: invalid token -> prune and trip source-IP circuit breaker
            if (result.code === '80300007') {
              delete subscriptions[sub.tokenHash];
              recordBadTokenForHash(sub.tokenHash, nowMs);
              subMutated = true;
            }
          }
        } catch (err) {
          failedCount += 1;
          console.error(`[skyinstrument-push] send exception event=${event.id}:`, err.message);
        }
      }
    }

    // 2. Hybrid 5 km fuzzed-grid bright satellite pass dispatch (Sky Guide pattern):
    // Groups subscribers by 0.05° (~5 km) grid cell so SGP4 runs once per grid cell,
    // skips passes already covered by the client's 48h offline local agent reminders,
    // and takes over seamlessly once the user hasn't opened the app for >46h (or local reminders unavailable).
    const satGridGroups = new Map();
    for (const sub of activeSubs) {
      if (!sub?.topics?.satellite) continue;
      if (typeof sub.coarseLat !== 'number' || typeof sub.coarseLon !== 'number') continue;
      const gKey = gridKeyFor5km(sub.coarseLat, sub.coarseLon);
      let group = satGridGroups.get(gKey);
      if (!group) {
        group = { lat: sub.coarseLat, lon: sub.coarseLon, subs: [] };
        satGridGroups.set(gKey, group);
      }
      group.subs.push(sub);
    }

    // Prioritize dense real-user cities over sparse/fabricated grids and bound SGP4 CPU per tick
    const sortedGridGroups = Array.from(satGridGroups.values())
      .sort((a, b) => b.subs.length - a.subs.length)
      .slice(0, MAX_SATELLITE_GRIDS_PER_TICK);
    let newGridsComputed = 0;

    for (const group of sortedGridGroups) {
      if (!hasCachedGrid(group.lat, group.lon, nowMs)) {
        if (newGridsComputed >= MAX_NEW_GRIDS_PER_TICK) continue;
        newGridsComputed += 1;
      }
      const passes = getUpcomingPassesForGrid(group.lat, group.lon, nowMs);
      if (passes.length === 0) continue;

      for (const pass of passes) {
        for (const sub of group.subs) {
          // Hybrid handoff: skip if client's local agent reminders already cover this pass
          if (
            typeof sub.localSatelliteCoveredUntilMs === 'number' &&
            sub.localSatelliteCoveredUntilMs > 0 &&
            pass.peakMs <= sub.localSatelliteCoveredUntilMs
          ) {
            continue;
          }

          const leadMin = Number.isFinite(sub.passLeadMinutes)
            ? Math.min(60, Math.max(0, Math.round(sub.passLeadMinutes)))
            : 10;
          const targetFireMs = pass.peakMs - leadMin * 60000;

          // Quiet hours ALWAYS apply to satellite pass alerts when dndEnabled is true;
          // evaluate against the actual alert fire time (peak - leadMin) to match client behavior 100%.
          const utcOff = sub.utcOffsetMinutes ?? 480;
          if (sub.dndEnabled !== false) {
            const fireLocalMin = localMinuteOfDay(targetFireMs, utcOff);
            if (isQuietMinute(fireLocalMin, sub.dndStartMinutes ?? 1350, sub.dndEndMinutes ?? 390)) {
              continue;
            }
          }

          const windowStart = targetFireMs - 60000;
          const windowEnd = Math.min(pass.peakMs - 60000, targetFireMs + 4 * 60000);
          if (nowMs < windowStart || nowMs > windowEnd) continue;

          // Dedup key:
          // - Bright space stations: 5-minute bucket prevents double-send if TLE shifts peak by a few seconds.
          // - Starlink Trains: 16-hour night window per batch + recent-send guard ensures at most 1 alert per night per batch.
          const isTrain = pass.isStarlinkTrain === true;
          const passBucket = Math.round(pass.peakMs / 300000);
          const trainNightBucket = Math.floor(pass.peakMs / (16 * 3600000));
          const dedupKey = isTrain
            ? `train:${pass.trainBatch}:${trainNightBucket}|${sub.tokenHash}`
            : `sat:${pass.norad}:${passBucket}|${sub.tokenHash}`;
          if (sentLog[dedupKey]) continue;
          if (isTrain) {
            const prevTrainKey = `train:${pass.trainBatch}:${trainNightBucket - 1}|${sub.tokenHash}`;
            const prevEntry = sentLog[prevTrainKey];
            if (prevEntry && Number.isFinite(prevEntry.sentAt) && nowMs - prevEntry.sentAt < 14 * 3600000) {
              continue;
            }
          }

          const remainMin = Math.max(1, Math.round((pass.peakMs - nowMs) / 60000));
          const peakClock = formatTimeInOffset(pass.peakMs, utcOff).slice(6); // HH:mm
          const isEn = sub.language === 'en';
          const riseDir = compassDirection(pass.riseAzDeg, !isEn);
          const setDir = compassDirection(pass.setAzDeg, !isEn);
          const maxEl = Math.round(pass.maxElDeg);

          let title;
          let body;
          let eventId;
          let notifyId;
          let landingTitle;
          if (isTrain) {
            const trainCount = pass.trainCount || 10;
            const spanSec = pass.trainSpanSec || 120;
            const spanTextZh = spanSec >= 90 ? `${Math.max(1, Math.round(spanSec / 60))} 分钟` : `${spanSec} 秒`;
            const spanTextEn = spanSec >= 90 ? `${Math.max(1, Math.round(spanSec / 60))} min` : `${spanSec} s`;
            title = isEn
              ? `Starlink Train Pass · ${trainCount} Sats`
              : `星链列车过境 · ${trainCount} 颗编队`;
            body = isEn
              ? `Fresh Starlink Train (batch ${pass.trainBatch}, ${trainCount} sats) peaks in ${remainMin} min (${peakClock}, max el ${maxEl}°, ${riseDir}→${setDir}, span ~${spanTextEn}). Tap to track live.`
              : `刚发射的星链列车（批次 ${pass.trainBatch}，${trainCount} 颗连珠）将于 ${remainMin} 分钟后达最高点（${peakClock}，仰角 ${maxEl}°，${riseDir}→${setDir}，全列历时约 ${spanTextZh}），点击在星图实时追踪。`;
            eventId = `train:${pass.trainBatch}:${Math.floor(pass.peakMs / 1000)}`;
            notifyId = stableNotifyId(`train:${pass.trainBatch}:${trainNightBucket}`);
            landingTitle = isEn ? `Starlink Train (${trainCount})` : `星链列车过境（${trainCount} 颗）`;
          } else {
            title = isEn
              ? `Subscribed Pass · ${pass.enName}`
              : `空间站过境订阅 · ${pass.zhName}`;
            body = isEn
              ? `Subscribed ${pass.enName} pass peaks in ${remainMin} min (${peakClock}, max el ${maxEl}°, ${riseDir}→${setDir}). Tap to track live.`
              : `您订阅的${pass.zhName}将于 ${remainMin} 分钟后达到最高点（${peakClock}，仰角 ${maxEl}°，${riseDir}→${setDir}），点击在星图实时追踪。`;
            eventId = `pass:${pass.norad}:${Math.floor(pass.peakMs / 1000)}`;
            notifyId = stableNotifyId(`sat:${pass.norad}:${passBucket}`);
            landingTitle = isEn ? `${pass.enName} Pass` : `${pass.zhName} 过境`;
          }

          const clickData = {
            panel: 'sky',
            eventId,
            kind: 'satellite-pass',
            target: pass.englishName,
            eventAt: new Date(pass.peakMs).toISOString(),
            landingTitle,
            landingSource: 'push',
          };

          try {
            const result = await sendSubscriptionNotification(serviceAccount, {
              token: sub.token,
              title,
              body,
              notifyId,
              biTag: 'sky:satellite',
              clickData,
              language: sub.language,
              ttl: 600,
            });
            if (result.ok) {
              sentLog[dedupKey] = {
                sentAt: nowMs,
                eventId,
                topic: 'satellite',
                requestId: result.requestId,
                notifyId,
              };
              sentMutated = true;
              sentCount += 1;
              console.log(
                `[skyinstrument-push] dispatched sat=${pass.norad} peak=${peakClock} to=${maskToken(sub.token)} reqId=${result.requestId}`,
              );
            } else {
              failedCount += 1;
              console.warn(
                `[skyinstrument-push] sat send failed norad=${pass.norad} to=${maskToken(sub.token)} code=${result.code} msg=${result.msg}`,
              );
              if (result.code === '80300007') {
                delete subscriptions[sub.tokenHash];
                recordBadTokenForHash(sub.tokenHash, nowMs);
                subMutated = true;
              }
            }
          } catch (err) {
            failedCount += 1;
            console.error(`[skyinstrument-push] sat send exception norad=${pass.norad}:`, err.message);
          }
        }
      }
    }

    lastDispatchAt = nowMs;
    if (sentMutated) saveSentLog();
    if (subMutated) saveSubscriptions();
    return {
      skipped: false,
      sent: sentCount,
      failed: failedCount,
      subscribers: Object.keys(subscriptions).length,
      satelliteGrids: satGridGroups.size,
    };
  } finally {
    dispatchRunning = false;
  }
}

async function handleReceipt(req, res) {
  const headerValue = req.headers['x-huawei-callback-id'];
  const auth = verifyHuaweiReceiptHeader(
    Array.isArray(headerValue) ? headerValue[0] : headerValue,
  );
  if (!auth.ok) {
    console.warn(`[skyinstrument-push] receipt auth rejected: ${auth.reason}`);
    return sendJson(res, 401, { code: '401', message: 'unauthorized' });
  }

  let raw;
  try {
    raw = await readBody(req, MAX_BODY_BYTES);
  } catch (err) {
    return sendJson(res, err.statusCode || 400, { code: '400', message: 'bad_body' });
  }

  let body;
  try {
    body = raw ? JSON.parse(raw) : {};
  } catch {
    return sendJson(res, 400, { code: '400', message: 'invalid_json' });
  }

  const statuses = Array.isArray(body.statuses) ? body.statuses : [];
  const receivedAt = new Date().toISOString();
  let pruned = 0;

  for (const item of statuses) {
    const delivery = item?.deliveryStatus || item?.formStatus || item?.liveViewStatus || {};
    const result = typeof delivery.result === 'number' ? delivery.result : item?.status;
    const tHash = hashToken(item?.token);
    const summary = {
      receivedAt,
      authMode: auth.mode,
      pushType: item?.pushType ?? null,
      requestId: item?.requestId ?? null,
      biTag: item?.biTag ?? null,
      appPackageName: item?.appPackageName ?? null,
      tokenHash: tHash,
      tokenMask: maskToken(item?.token),
      result: result ?? null,
      eventTimestamp: delivery?.timestamp ?? item?.timestamp ?? null,
    };
    appendNdjson(RECEIPT_LOG_PATH, summary);

    if (typeof result === 'number' && PERMANENT_INVALID_RESULTS.has(result) && tHash) {
      appendNdjson(INVALID_TOKENS_PATH, {
        receivedAt,
        tokenHash: tHash,
        result,
        requestId: summary.requestId,
      });
      if (subscriptions[tHash]) {
        delete subscriptions[tHash];
        pruned += 1;
      }
      recordBadTokenForHash(tHash);
    }
  }

  if (pruned > 0) {
    saveSubscriptions();
    console.log(`[skyinstrument-push] pruned ${pruned} invalid token(s) via receipt`);
  }

  console.log(
    `[skyinstrument-push] receipt accepted count=${statuses.length} mode=${auth.mode}`,
  );
  return sendJson(res, 200, { code: '0', message: 'success' });
}

async function handleUpsertSubscription(req, res) {
  const nowMs = Date.now();
  const ipKey = clientIpKey(req);
  if (isIpBlocked(ipKey, nowMs)) {
    return sendJson(res, 403, { ok: false, error: 'ip_temporarily_blocked' });
  }
  if (!consumeIpWriteQuota(ipKey, nowMs)) {
    return sendJson(res, 429, { ok: false, error: 'rate_limited' });
  }

  let raw;
  try {
    raw = await readBody(req, 8 * 1024);
  } catch (err) {
    return sendJson(res, err.statusCode || 400, { ok: false, error: 'bad_body' });
  }
  let body;
  try {
    body = JSON.parse(raw);
  } catch {
    return sendJson(res, 400, { ok: false, error: 'invalid_json' });
  }

  const parsed = normalizeSubscriptionBody(body);
  if (parsed.error) {
    return sendJson(res, 400, { ok: false, error: parsed.error });
  }

  const rec = parsed.record;
  if (!hasAnyActiveCloudTopic(rec.topics)) {
    const existed = Boolean(subscriptions[rec.tokenHash]);
    if (existed) {
      delete subscriptions[rec.tokenHash];
      tokenIpMap.delete(rec.tokenHash);
      saveSubscriptions();
    }
    console.log(`[skyinstrument-push] unsubscribed (empty topics) token=${maskToken(rec.token)}`);
    return sendJson(res, 200, {
      ok: true,
      subscribed: false,
      activeTopics: [],
      upcomingCount: cachedEvents.length,
    });
  }

  const isNewToken = !subscriptions[rec.tokenHash];
  if (isNewToken) {
    if (countTokensForIp(ipKey) >= MAX_TOKENS_PER_IP) {
      return sendJson(res, 429, { ok: false, error: 'ip_quota_exceeded' });
    }
    const keys = Object.keys(subscriptions);
    if (keys.length >= MAX_SUBSCRIPTIONS) {
      // Evict single stalest subscription only if older than 1h; refuse flood if all are fresh
      let oldestKey = '';
      let oldestAt = Infinity;
      for (const k of keys) {
        const ts = subscriptions[k]?.updatedAt ?? 0;
        if (ts < oldestAt) {
          oldestAt = ts;
          oldestKey = k;
        }
      }
      if (oldestKey && oldestAt < nowMs - 3600000) {
        delete subscriptions[oldestKey];
        tokenIpMap.delete(oldestKey);
      } else {
        return sendJson(res, 503, { ok: false, error: 'capacity_reached' });
      }
    }
  }

  subscriptions[rec.tokenHash] = rec;
  tokenIpMap.set(rec.tokenHash, ipKey);
  saveSubscriptions();
  const activeTopics = Object.entries(rec.topics)
    .filter(([, v]) => v === true)
    .map(([k]) => k);
  console.log(
    `[skyinstrument-push] upserted token=${maskToken(rec.token)} topics=${activeTopics.join(',')} grid=${rec.coarseLat !== null && rec.coarseLon !== null ? '5km' : (rec.coarseLat !== null ? '1deg-lat' : 'none')}`,
  );
  return sendJson(res, 200, {
    ok: true,
    subscribed: true,
    activeTopics,
    upcomingCount: cachedEvents.length,
  });
}

async function handleDeleteSubscription(req, res) {
  const nowMs = Date.now();
  const ipKey = clientIpKey(req);
  if (!consumeIpWriteQuota(ipKey, nowMs)) {
    return sendJson(res, 429, { ok: false, error: 'rate_limited' });
  }

  let raw = '';
  try {
    raw = await readBody(req, 4 * 1024);
  } catch (err) {
    return sendJson(res, err.statusCode || 400, { ok: false, error: 'bad_body' });
  }
  let token = '';
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      token = typeof parsed?.token === 'string' ? parsed.token.trim() : '';
    } catch {
      return sendJson(res, 400, { ok: false, error: 'invalid_json' });
    }
  }
  if (!TOKEN_CHARSET_RE.test(token)) {
    return sendJson(res, 400, { ok: false, error: 'invalid_token' });
  }
  const key = hashToken(token);
  const removed = Boolean(subscriptions[key]);
  if (removed) {
    delete subscriptions[key];
    tokenIpMap.delete(key);
    saveSubscriptions();
  }
  console.log(`[skyinstrument-push] deleted token=${maskToken(token)} removed=${removed}`);
  return sendJson(res, 200, { ok: true, removed });
}

function isAuthorizedLoopbackAdmin(req) {
  if (req.headers['x-forwarded-for']) return false;
  const addr = req.socket?.remoteAddress || '';
  if (addr !== '127.0.0.1' && addr !== '::1' && addr !== '::ffff:127.0.0.1') return false;
  if (!ADMIN_TOKEN) return false;
  const supplied = req.headers['x-admin-token'];
  return typeof supplied === 'string' && timingSafeStrEqual(supplied, ADMIN_TOKEN);
}

async function handleInternalTestPush(req, res) {
  if (!isAuthorizedLoopbackAdmin(req)) {
    return sendJson(res, 403, { ok: false, error: 'forbidden' });
  }
  if (!serviceAccount) {
    return sendJson(res, 500, { ok: false, error: 'service_account_unavailable' });
  }
  const raw = await readBody(req, 16 * 1024);
  const body = raw ? JSON.parse(raw) : {};
  let token = typeof body.token === 'string' ? body.token.trim() : '';
  if (!token) {
    // Pick most recently updated subscriber token
    const latest = Object.values(subscriptions).sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))[0];
    if (!latest) return sendJson(res, 404, { ok: false, error: 'no_subscribers' });
    token = latest.token;
  }

  const preset = String(body.preset || 'comet');
  let title = body.title;
  let msgBody = body.body;
  let clickData = body.clickData;
  if (!title || !msgBody) {
    if (preset === 'rocket') {
      title = '火箭发射订阅 · 长征运载火箭发射倒计时';
      msgBody = '您订阅的航天发射提醒：重点发射任务即将开启，点击打开星象仪查看轨道与天象日历。';
      clickData = {
        panel: 'calendar',
        eventId: 'test:rocket-launch',
        kind: 'spaceflight',
        target: 'ISS (ZARYA)',
        eventAt: new Date(Date.now() + 30 * 60000).toISOString(),
        landingTitle: '火箭发射订阅提醒',
        landingSource: 'push',
      };
    } else if (preset === 'satellite') {
      const peakMs = Date.now() + 10 * 60000;
      const peakClock = formatTimeInOffset(peakMs, 480).slice(6);
      title = '空间站过境订阅 · 中国空间站 天宫';
      msgBody = `您订阅的中国空间站 天宫将于 10 分钟后达到最高点（${peakClock}，仰角 58°，西南→东北），点击在星图实时追踪。`;
      clickData = {
        panel: 'sky',
        eventId: `pass:48274:${Math.floor(peakMs / 1000)}`,
        kind: 'satellite-pass',
        target: 'CSS (TIANHE)',
        eventAt: new Date(peakMs).toISOString(),
        landingTitle: '中国空间站 天宫 过境',
        landingSource: 'push',
      };
    } else if (preset === 'meteor') {
      title = '流星雨订阅 · 双子座流星雨极大预告';
      msgBody = '您订阅的双子座流星雨即将迎来极大（ZHR≈150），点击打开星象仪查看辐射点方位。';
      clickData = {
        panel: 'calendar',
        eventId: 'meteor-2026-geminids',
        kind: 'meteor-peak',
        target: 'Geminids',
        eventAt: new Date(Date.UTC(2026, 11, 14, 12, 0, 0)).toISOString(),
        landingTitle: '双子座流星雨极大',
        landingSource: 'push',
      };
    } else {
      title = '订阅天象 · 亮彗星 161P/Hartley-IRAS 观测窗口';
      msgBody = '您订阅的突发天象提醒：亮彗星 161P/Hartley-IRAS 当前正值过近日点观测期，点击立即在星图定位追踪。';
      clickData = {
        panel: 'sky',
        eventId: 'remote:comet:161p-hartley-iras-2026',
        kind: 'comet-alert',
        target: '161P/Hartley-IRAS',
        eventAt: new Date().toISOString(),
        landingTitle: '亮彗星 161P/Hartley-IRAS',
        landingSource: 'push',
      };
    }
  }

  const notifyId = Number.isInteger(body.notifyId) ? body.notifyId : stableNotifyId(`test:${Date.now()}`);
  const result = await sendSubscriptionNotification(serviceAccount, {
    token,
    title,
    body: msgBody,
    notifyId,
    biTag: `sky:test:${preset}`,
    clickData,
    testMessage: body.testMessage === true,
    language: body.language || 'zh',
  });
  return sendJson(res, result.ok ? 200 : 502, {
    ok: result.ok,
    tokenMask: maskToken(token),
    notifyId,
    result,
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname;

    // Minimal public health endpoint (zero internal counts exposed to external probes)
    if (req.method === 'GET' && (pathname === '/v1/health' || pathname === '/health')) {
      return sendJson(res, 200, {
        ok: true,
        service: 'skyinstrument-push',
      });
    }

    // Detailed loopback-only operational health endpoint
    if (req.method === 'GET' && pathname === '/internal/health') {
      if (!isAuthorizedLoopbackAdmin(req)) {
        return sendJson(res, 403, { ok: false, error: 'forbidden' });
      }
      const nowMs = Date.now();
      const allSubs = Object.values(subscriptions);
      const satelliteSubscriberCount = allSubs.filter(
        (s) => s?.topics?.satellite === true && typeof s.coarseLat === 'number' && typeof s.coarseLon === 'number',
      ).length;
      let blockedIpCount = 0;
      for (const stat of ipBadTokenStats.values()) {
        if (stat.blockedUntilMs > nowMs) blockedIpCount += 1;
      }
      return sendJson(res, 200, {
        ok: true,
        service: 'skyinstrument-push',
        receiptAuthEnabled: Boolean(RECEIPT_SECRET),
        pushCredentialsLoaded: Boolean(serviceAccount),
        subscriberCount: allSubs.length,
        satelliteSubscriberCount,
        activeStarlinkTrainCount: loadActiveStarlinkTrains().trains.length,
        blockedIpCount,
        upcomingEventCount: cachedEvents.length,
        lastEventRefreshAt,
        lastDispatchAt,
        uptimeSec: Math.floor(process.uptime()),
      });
    }

    if (req.method === 'GET' && pathname === '/v1/events/upcoming') {
      const publicEvents = cachedEvents.map((e) => ({
        id: e.id,
        topic: e.topic,
        kind: e.kind,
        highlight: Boolean(e.highlight),
        at: e.at,
        titleZh: e.titleZh,
        bodyZh: e.bodyZh,
        titleEn: e.titleEn,
        bodyEn: e.bodyEn,
        source: e.source,
      }));
      return sendJson(res, 200, {
        ok: true,
        updatedAt: lastEventRefreshAt,
        count: publicEvents.length,
        events: publicEvents,
      });
    }

    if (req.method === 'POST' && pathname === '/v1/subscription') {
      return await handleUpsertSubscription(req, res);
    }

    if (
      (req.method === 'DELETE' && pathname === '/v1/subscription') ||
      (req.method === 'POST' && pathname === '/v1/subscription/unsubscribe')
    ) {
      return await handleDeleteSubscription(req, res);
    }

    if (req.method === 'POST' && pathname === '/v1/receipt') {
      return await handleReceipt(req, res);
    }

    if (req.method === 'POST' && pathname === '/internal/dispatch') {
      if (!isAuthorizedLoopbackAdmin(req)) {
        return sendJson(res, 403, { ok: false, error: 'forbidden' });
      }
      await refreshEvents();
      const summary = await runDispatchPass();
      return sendJson(res, 200, { ok: true, ...summary });
    }

    if (req.method === 'GET' && pathname === '/internal/satellite-passes') {
      if (!isAuthorizedLoopbackAdmin(req)) {
        return sendJson(res, 403, { ok: false, error: 'forbidden' });
      }
      const lat = Number(url.searchParams.get('lat'));
      const lon = Number(url.searchParams.get('lon'));
      const hours = Number(url.searchParams.get('hours') || 48);
      if (!Number.isFinite(lat) || !Number.isFinite(lon)) {
        return sendJson(res, 400, { ok: false, error: 'invalid_coords' });
      }
      const fLat = fuzzCoord5km(lat, -90, 90);
      const fLon = fuzzCoord5km(lon, -180, 180);
      const passes = getUpcomingPassesForGrid(fLat, fLon, Date.now(), {
        horizonHours: Math.min(72, Math.max(1, hours)),
      });
      const activeTrains = loadActiveStarlinkTrains().trains.map((t) => ({
        batch: t.batch,
        leadNorad: t.leadNorad,
        leadName: t.leadName,
        trainCount: t.trainCount,
        trainSpanSec: t.trainSpanSec,
        arcSpanDeg: t.arcSpanDeg,
        minRev: t.minRev,
      }));
      return sendJson(res, 200, {
        ok: true,
        grid: gridKeyFor5km(fLat, fLon),
        activeStarlinkTrains: activeTrains,
        count: passes.length,
        passes,
      });
    }

    if (req.method === 'POST' && pathname === '/internal/test-push') {
      return await handleInternalTestPush(req, res);
    }

    if (req.method === 'POST' && pathname === '/internal/revoke') {
      if (!isAuthorizedLoopbackAdmin(req)) {
        return sendJson(res, 403, { ok: false, error: 'forbidden' });
      }
      if (!serviceAccount) {
        return sendJson(res, 500, { ok: false, error: 'service_account_unavailable' });
      }
      const raw = await readBody(req, 8 * 1024);
      const body = JSON.parse(raw || '{}');
      const result = await revokeNotification(serviceAccount, {
        notifyId: Number(body.notifyId),
        token: String(body.token || ''),
      });
      return sendJson(res, result.ok ? 200 : 502, { ok: result.ok, result });
    }

    return sendJson(res, 404, { ok: false, error: 'not_found' });
  } catch (err) {
    console.error('[skyinstrument-push] unhandled error:', err);
    return sendJson(res, 500, { ok: false, error: 'internal_error' });
  }
});

server.listen(PORT, HOST, () => {
  console.log(
    `[skyinstrument-push] listening on http://${HOST}:${PORT} pushCreds=${Boolean(serviceAccount)} subs=${Object.keys(subscriptions).length}`,
  );
  void refreshEvents().then(() => runDispatchPass());
  setInterval(() => {
    void refreshEvents();
    pruneAntiAbuseMaps();
  }, EVENT_REFRESH_INTERVAL_MS);
  setInterval(() => {
    void runDispatchPass();
  }, DISPATCH_INTERVAL_MS);
});

function gracefulShutdown(signal) {
  console.log(`[skyinstrument-push] received ${signal}, flushing state...`);
  try {
    flushSubscriptionsNow();
    flushSentLogNow();
  } catch (err) {
    console.error('[skyinstrument-push] shutdown flush error:', err.message);
  }
  process.exit(0);
}

process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));
