import crypto from 'node:crypto';
import fs from 'node:fs';

const DEFAULT_AUD = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
const PUSH_API_BASE = 'https://push-api.cloud.huawei.com/v3';
const JWT_CACHE_MS = 50 * 60 * 1000; // 50 min (token valid for 60 min)

let cachedServiceAccount = null;
let cachedJwt = '';
let cachedJwtExpiresAt = 0;

export function loadServiceAccount(filePath) {
  if (!filePath || !fs.existsSync(filePath)) return null;
  if (cachedServiceAccount && cachedServiceAccount._path === filePath) {
    return cachedServiceAccount;
  }
  const raw = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  if (!raw.project_id || !raw.key_id || !raw.sub_account || !raw.private_key) {
    throw new Error('service_account_missing_fields');
  }
  cachedServiceAccount = {
    _path: filePath,
    projectId: String(raw.project_id),
    keyId: String(raw.key_id),
    subAccount: String(raw.sub_account),
    tokenUri: String(raw.token_uri || DEFAULT_AUD),
    privateKeyPem: String(raw.private_key).replace(/\\n/g, '\n'),
  };
  return cachedServiceAccount;
}

function b64u(obj) {
  return Buffer.from(JSON.stringify(obj)).toString('base64url');
}

export function getPushJwt(serviceAccount) {
  const nowMs = Date.now();
  if (cachedJwt && nowMs < cachedJwtExpiresAt) {
    return cachedJwt;
  }
  const iat = Math.floor(nowMs / 1000);
  const exp = iat + 3600;
  const header = { alg: 'PS256', kid: serviceAccount.keyId, typ: 'JWT' };
  const payload = {
    iss: serviceAccount.subAccount,
    aud: serviceAccount.tokenUri || DEFAULT_AUD,
    iat,
    exp,
  };
  const signingInput = `${b64u(header)}.${b64u(payload)}`;
  const signature = crypto
    .sign('sha256', Buffer.from(signingInput, 'utf8'), {
      key: serviceAccount.privateKeyPem,
      padding: crypto.constants.RSA_PKCS1_PSS_PADDING,
      saltLength: crypto.constants.RSA_PSS_SALTLEN_DIGEST,
    })
    .toString('base64url');

  cachedJwt = `${signingInput}.${signature}`;
  cachedJwtExpiresAt = nowMs + JWT_CACHE_MS;
  return cachedJwt;
}

/**
 * Huawei Push Kit SUBSCRIPTION compliance guard:
 * Title or body MUST explicitly contain subscription wording ("订阅"/"预约"/"关注" or English equivalent).
 */
export function ensureSubscriptionWording(title, body, language = 'zh') {
  const safeTitle = String(title || '').trim().slice(0, 60);
  let safeBody = String(body || '').trim().slice(0, 220);
  const combined = `${safeTitle} ${safeBody}`;
  const isZh = !String(language || 'zh').toLowerCase().startsWith('en');
  if (isZh) {
    if (!/(订阅|预约|关注)/.test(combined)) {
      safeBody = `您订阅的天象提醒：${safeBody}`.slice(0, 220);
    }
  } else if (!/(subscrib|follow|book|alert)/i.test(combined)) {
    safeBody = `Subscribed sky alert: ${safeBody}`.slice(0, 220);
  }
  return { title: safeTitle, body: safeBody };
}

function sanitizeClickData(data) {
  if (!data || typeof data !== 'object') return undefined;
  const out = {};
  for (const [k, v] of Object.entries(data)) {
    if (v === undefined || v === null) continue;
    if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') {
      out[k] = typeof v === 'string' ? v.slice(0, 256) : v;
    }
  }
  return Object.keys(out).length > 0 ? out : undefined;
}

export async function sendSubscriptionNotification(serviceAccount, opts) {
  const jwt = getPushJwt(serviceAccount);
  const tokens = Array.isArray(opts.tokens) ? opts.tokens : [opts.token];
  const validTokens = tokens.filter((t) => typeof t === 'string' && t.length >= 16);
  if (validTokens.length === 0) {
    return { ok: false, code: 'no_valid_tokens', msg: 'no valid push tokens' };
  }

  const wording = ensureSubscriptionWording(opts.title, opts.body, opts.language);
  const clickData = sanitizeClickData(opts.clickData);
  const clickAction = clickData ? { actionType: 0, data: clickData } : { actionType: 0 };

  const notification = {
    category: 'SUBSCRIPTION',
    title: wording.title,
    body: wording.body,
    clickAction,
    foregroundShow: opts.foregroundShow !== false,
  };
  if (Number.isInteger(opts.notifyId) && opts.notifyId > 0) {
    notification.notifyId = opts.notifyId;
  }

  const pushOptions = {
    ttl: Number.isInteger(opts.ttl) ? opts.ttl : 21600, // default 6h
  };
  if (opts.testMessage === true) {
    pushOptions.testMessage = true;
  }
  if (typeof opts.biTag === 'string' && opts.biTag.length > 0) {
    pushOptions.biTag = opts.biTag.slice(0, 64);
  }

  const requestBody = {
    payload: { notification },
    target: { token: validTokens },
    pushOptions,
  };

  const url = `${PUSH_API_BASE}/${serviceAccount.projectId}/messages:send`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${jwt}`,
      'push-type': '0',
    },
    body: JSON.stringify(requestBody),
    signal: AbortSignal.timeout(15000),
  });

  const text = await resp.text();
  let parsed = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = { raw: text.slice(0, 300) };
  }

  const code = String(parsed?.code ?? '');
  const ok = resp.ok && (code === '80000000' || code === '80100000');
  return {
    ok,
    httpStatus: resp.status,
    code,
    msg: parsed?.msg ?? '',
    requestId: parsed?.requestId ?? '',
    raw: parsed,
  };
}

export async function revokeNotification(serviceAccount, { notifyId, token }) {
  const jwt = getPushJwt(serviceAccount);
  const url = `${PUSH_API_BASE}/${serviceAccount.projectId}/messages:revoke`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${jwt}`,
      'push-type': '0',
    },
    body: JSON.stringify({
      notifyId,
      target: { token: [token] },
    }),
    signal: AbortSignal.timeout(15000),
  });
  const text = await resp.text();
  let parsed = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = { raw: text.slice(0, 300) };
  }
  return {
    ok: resp.ok && String(parsed?.code ?? '') === '80000000',
    httpStatus: resp.status,
    code: String(parsed?.code ?? ''),
    msg: parsed?.msg ?? '',
    requestId: parsed?.requestId ?? '',
  };
}
