// 天体定位分享链接（App Linking）与 UTF-8/Base64URL 编解码。
// 观测记录导出/导入/二维码已迁移到 observationShare.ets 与 C++ .sol codec；
// 本文件只保留选中天体分享与深链识别所需的纯函数。

export const OBSERVING_SHARE_LINK_BASE = 'https://skyinstrument.cn/obs'
export const OBSERVING_SHARE_SCHEME_BASE = 'skyinstrument://obs'

export interface ObservingShareLinkPayload {
  url: string
  title: string
  description: string
  included: number
  total: number
  truncated: boolean
  kind: 'list' | 'object'
  leadName: string
}

export interface ObservingFocusLinkTarget {
  query: string
  displayName: string
  objectType: string
  jd: number
}

const B64URL_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'

function utf8ToBytes(text: string): number[] {
  const bytes: number[] = []
  for (let index = 0; index < text.length; index++) {
    let code = text.charCodeAt(index)
    if (code >= 0xD800 && code <= 0xDBFF && index + 1 < text.length) {
      const low = text.charCodeAt(index + 1)
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (low - 0xDC00) + 0x10000
        index += 1
      }
    }
    if (code < 0x80) {
      bytes.push(code)
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F))
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    } else {
      bytes.push(0xF0 | (code >> 18), 0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    }
  }
  return bytes
}

function bytesToUtf8(bytes: number[]): string {
  let text = ''
  let index = 0
  while (index < bytes.length) {
    const first = bytes[index]
    if (first < 0x80) {
      text += String.fromCharCode(first)
      index += 1
    } else if ((first & 0xE0) === 0xC0 && index + 1 < bytes.length) {
      text += String.fromCharCode(((first & 0x1F) << 6) | (bytes[index + 1] & 0x3F))
      index += 2
    } else if ((first & 0xF0) === 0xE0 && index + 2 < bytes.length) {
      text += String.fromCharCode(((first & 0x0F) << 12) |
        ((bytes[index + 1] & 0x3F) << 6) | (bytes[index + 2] & 0x3F))
      index += 3
    } else if ((first & 0xF8) === 0xF0 && index + 3 < bytes.length) {
      const code = ((first & 0x07) << 18) | ((bytes[index + 1] & 0x3F) << 12) |
        ((bytes[index + 2] & 0x3F) << 6) | (bytes[index + 3] & 0x3F)
      const adjusted = code - 0x10000
      text += String.fromCharCode(0xD800 + (adjusted >> 10), 0xDC00 + (adjusted & 0x3FF))
      index += 4
    } else {
      index += 1
    }
  }
  return text
}

export function encodeBase64UrlUtf8(text: string): string {
  const bytes = utf8ToBytes(text)
  let output = ''
  for (let index = 0; index < bytes.length; index += 3) {
    const first = bytes[index]
    const hasSecond = index + 1 < bytes.length
    const hasThird = index + 2 < bytes.length
    const second = hasSecond ? bytes[index + 1] : 0
    const third = hasThird ? bytes[index + 2] : 0
    const triple = (first << 16) | (second << 8) | third
    output += B64URL_ALPHABET[(triple >> 18) & 0x3F]
    output += B64URL_ALPHABET[(triple >> 12) & 0x3F]
    if (hasSecond) output += B64URL_ALPHABET[(triple >> 6) & 0x3F]
    if (hasThird) output += B64URL_ALPHABET[triple & 0x3F]
  }
  return output
}

export function decodeBase64UrlUtf8(encoded: string): string | null {
  const clean = encoded.trim().replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
  if (clean.length === 0 || clean.length % 4 === 1) return null
  const bytes: number[] = []
  for (let index = 0; index < clean.length; index += 4) {
    const c0 = B64URL_ALPHABET.indexOf(clean[index])
    const c1 = index + 1 < clean.length ? B64URL_ALPHABET.indexOf(clean[index + 1]) : -1
    const c2 = index + 2 < clean.length ? B64URL_ALPHABET.indexOf(clean[index + 2]) : -2
    const c3 = index + 3 < clean.length ? B64URL_ALPHABET.indexOf(clean[index + 3]) : -2
    if (c0 < 0 || c1 < 0 || c2 === -1 || c3 === -1) return null
    const triple = (c0 << 18) | (c1 << 12) | ((c2 >= 0 ? c2 : 0) << 6) | (c3 >= 0 ? c3 : 0)
    bytes.push((triple >> 16) & 0xFF)
    if (c2 >= 0) bytes.push((triple >> 8) & 0xFF)
    if (c3 >= 0) bytes.push(triple & 0xFF)
  }
  return bytesToUtf8(bytes)
}

// UTF-8 字节数组。ScanKit 的 string 重载对二维码内容限制 512 字符，
// v2 App Link（多目标名 + 时间）很容易超限；由桥改走 ArrayBuffer 重载
// （LEVEL_M 建议 ≤2048 字节，见 @hms.core.scan.generateBarcode.d.ts）。
export function utf8ByteArray(text: string): Uint8Array {
  const source = utf8ToBytes(text)
  const bytes = new Uint8Array(source.length)
  for (let index = 0; index < source.length; index++) bytes[index] = source[index]
  return bytes
}

// UTF-8 字节数（二维码容量按字节，不按 UTF-16 字符）。
export function utf8Length(text: string): number {
  let bytes = 0
  for (let index = 0; index < text.length; index++) {
    const code = text.charCodeAt(index)
    if (code < 0x80) {
      bytes += 1
    } else if (code < 0x800) {
      bytes += 2
    } else if (code >= 0xD800 && code <= 0xDBFF) {
      bytes += 4
      index += 1
    } else {
      bytes += 3
    }
  }
  return bytes
}

export function isObservingShareLink(raw: string): boolean {
  const lower = raw.trim().toLowerCase()
  return lower.startsWith('https://skyinstrument.cn/obs') ||
    lower.startsWith('http://skyinstrument.cn/obs') ||
    lower.startsWith('skyinstrument://obs')
}

function extractQueryParam(uri: string, key: string): string {
  const queryIndex = uri.indexOf('?')
  if (queryIndex < 0) return ''
  let query = uri.substring(queryIndex + 1)
  const hashIndex = query.indexOf('#')
  if (hashIndex >= 0) query = query.substring(0, hashIndex)
  const prefix = key + '='
  for (const part of query.split('&')) {
    if (!part.startsWith(prefix)) continue
    const value = part.substring(prefix.length)
    try {
      return decodeURIComponent(value)
    } catch (_error) {
      return value
    }
  }
  return ''
}

function rawString(object: Record<string, Object>, key: string): string {
  const value = object[key]
  return typeof value === 'string' ? value.trim() : ''
}

// 单个天体分享负载：复用 /obs 路径，仅在模拟时间时携带 j（保留 5 位小数）。
export function buildObjectShareLinkPayload(
  queryName: string,
  displayName: string,
  objectType: string,
  metaParts: string[],
  formatTitle: (name: string, typeText: string) => string,
  descriptionPrefix: string,
  simulatedJd: number = -1
): ObservingShareLinkPayload | null {
  const query = queryName.trim()
  const shownName = displayName.trim().length > 0 ? displayName.trim() : query
  if (query.length === 0 || shownName.length === 0) return null
  const typeText = objectType.trim()
  const payload: Record<string, Object> = {}
  payload['v'] = 1
  payload['m'] = 'obj'
  payload['n'] = shownName
  if (typeText.length > 0) payload['t'] = typeText
  payload['o'] = [query]
  if (Number.isFinite(simulatedJd) && simulatedJd > 2000000) {
    payload['j'] = Math.round(simulatedJd * 100000) / 100000
  }
  const url = OBSERVING_SHARE_LINK_BASE + '?d=' + encodeBase64UrlUtf8(JSON.stringify(payload))
  const descriptionParts: string[] = []
  if (descriptionPrefix.length > 0) descriptionParts.push(descriptionPrefix)
  if (typeText.length > 0) descriptionParts.push(typeText)
  for (const part of metaParts) {
    const trimmed = part.trim()
    if (trimmed.length > 0) descriptionParts.push(trimmed)
  }
  return {
    url: url,
    title: formatTitle(shownName, typeText),
    description: descriptionParts.join(' · '),
    included: 1,
    total: 1,
    truncated: false,
    kind: 'object',
    leadName: shownName
  }
}

// 识别单个天体定位分享链接（m === 'obj'）；观测记录分享返回 null。
export function parseObservingFocusLink(uri: string): ObservingFocusLinkTarget | null {
  if (!isObservingShareLink(uri)) return null
  const encoded = extractQueryParam(uri, 'd')
  if (encoded.length === 0) return null
  const decoded = decodeBase64UrlUtf8(encoded)
  if (decoded === null) return null
  let parsed: Object
  try {
    parsed = JSON.parse(decoded) as Object
  } catch (_error) {
    return null
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return null
  const payload = parsed as Record<string, Object>
  if (rawString(payload, 'm') !== 'obj') return null
  const rawItems = payload['o']
  if (!Array.isArray(rawItems) || rawItems.length === 0) return null
  const first: Object = (rawItems as Object[])[0]
  if (typeof first !== 'string') return null
  const query = first.trim()
  if (query.length === 0) return null
  const displayName = rawString(payload, 'n')
  const objectType = rawString(payload, 't')
  const rawJd = payload['j']
  const jd = (typeof rawJd === 'number' && Number.isFinite(rawJd) && rawJd > 2000000) ? rawJd : -1
  return {
    query: query,
    displayName: displayName.length > 0 ? displayName : query,
    objectType: objectType,
    jd: jd
  }
}
