// 统一境内只读静态镜像客户端（https://skyinstrument.cn）：
// 供动态天象日历（RemoteCalendarFeedService）与太阳系小天体（MinorBodiesStore）共用，
// 集中提供 HTTP 只读拉取、SHA-256 哈希核验、/v1/manifest.json 内存短期缓存与并发请求去重，
// 杜绝多模块重复拉取同一份清单与重复实现哈希校验逻辑。

import { http } from '@kit.NetworkKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'

export const MIRROR_ORIGIN: string = 'https://skyinstrument.cn'
export const MIRROR_ROOT_MANIFEST_URL: string = MIRROR_ORIGIN + '/v1/manifest.json'
const ROOT_MANIFEST_CACHE_TTL_MS: number = 5 * 60 * 1000
const MAX_ROOT_MANIFEST_BYTES: number = 2 * 1024 * 1024
const MAX_MANIFEST_SIG_BYTES: number = 4 * 1024

// Ed25519 独立签名公钥（SPKI DER Base64，私钥仅保存在 skyinstrument.cn 离线构建目录中）。
// 客户端硬编码公钥开源安全；用于验签 /v1/manifest.json、/v1/calendar/manifest.json、/v1/spaceflight/manifest.json，
// 配合清单内 SHA-256 形成端到端防篡改链，即使遭遇伪造根证书 MITM 也无法伪造天象日历或卫星轨道数据。
const PINNED_ED25519_PUBKEYS: Record<string, string> = {
  'k1': 'MCowBQYDK2VwAyEAr1K/0ZfkpDNJ+A/fYAbKN63naN//3gtPgdIthAbLshM='
}

interface ManifestSigEnvelope {
  alg?: string
  keyId?: string
  sig?: string
}

export interface MirrorHttpBufferResult {
  code: number
  bytes: Uint8Array
}

export interface RootMirrorSourceEntry {
  id?: string
  path?: string
  bytes?: number
  sha256?: string
  available?: boolean
  status?: string
  lastSuccessAt?: string | null
}

export interface RootMirrorManifest {
  generatedAt?: string
  sources?: Array<RootMirrorSourceEntry>
}

export interface VerifiedMirrorArtifactResult {
  ok: boolean
  code: number
  bytes: Uint8Array
  actualSha256: string
  errorKind: 'none' | 'invalid-path' | 'http' | 'size-mismatch' | 'sha256-mismatch' | 'network'
}

export function bytesToHex(bytes: Uint8Array): string {
  const hexChars = '0123456789abcdef'
  let out = ''
  for (let i = 0; i < bytes.length; i++) {
    const b = bytes[i]
    out += hexChars[(b >> 4) & 0x0f] + hexChars[b & 0x0f]
  }
  return out
}

export async function computeSha256Hex(data: Uint8Array): Promise<string> {
  const md = cryptoFramework.createMd('SHA256')
  await md.update({ data: data })
  const digest = await md.digest()
  return bytesToHex(digest.data)
}

export function isSafeMirrorRelativePath(path: string, requiredPrefix: string = '/v1/'): boolean {
  if (typeof path !== 'string' || !path.startsWith(requiredPrefix)) return false
  if (path.includes('..') || path.includes('\\') || path.includes('?') || path.includes('#')) return false
  return true
}

export function findManifestSource(
  manifest: RootMirrorManifest | undefined,
  sourceId: string
): RootMirrorSourceEntry | undefined {
  if (manifest === undefined || !Array.isArray(manifest.sources)) return undefined
  for (let i = 0; i < manifest.sources.length; i++) {
    const entry = manifest.sources[i]
    if (entry !== undefined && entry.id === sourceId) {
      return entry
    }
  }
  return undefined
}

export class MirrorManifestClient {
  private static instance: MirrorManifestClient | null = null
  private cachedManifest: RootMirrorManifest | undefined = undefined
  private cachedManifestAt: number = 0
  private inflightManifest: Promise<RootMirrorManifest | undefined> | undefined = undefined
  private pubKeyCache: Map<string, cryptoFramework.PubKey> = new Map()

  static getInstance(): MirrorManifestClient {
    if (MirrorManifestClient.instance === null) {
      MirrorManifestClient.instance = new MirrorManifestClient()
    }
    return MirrorManifestClient.instance
  }

  private async getPinnedPubKey(keyId: string): Promise<cryptoFramework.PubKey | undefined> {
    const cached = this.pubKeyCache.get(keyId)
    if (cached !== undefined) return cached
    const spkiB64 = PINNED_ED25519_PUBKEYS[keyId]
    if (typeof spkiB64 !== 'string' || spkiB64.length === 0) return undefined
    try {
      const b64 = new util.Base64Helper()
      const spkiBytes = b64.decodeSync(spkiB64)
      const gen = cryptoFramework.createAsyKeyGenerator('Ed25519')
      const keyPair = await gen.convertKey({ data: spkiBytes }, null)
      this.pubKeyCache.set(keyId, keyPair.pubKey)
      return keyPair.pubKey
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[mirror-sig] pubkey load failed keyId=%{public}s err=%{public}s', keyId, String(err))
      return undefined
    }
  }

  async verifyManifestSignatureBytes(manifestBytes: Uint8Array, sigEnvelopeBytes: Uint8Array): Promise<boolean> {
    if (manifestBytes.byteLength <= 0 || sigEnvelopeBytes.byteLength <= 0) return false
    try {
      const decoder = util.TextDecoder.create('utf-8')
      const env = JSON.parse(decoder.decodeToString(sigEnvelopeBytes)) as ManifestSigEnvelope
      if (env === null || typeof env !== 'object' || env.alg !== 'Ed25519' ||
        typeof env.keyId !== 'string' || typeof env.sig !== 'string' || env.sig.length === 0) {
        return false
      }
      const pubKey = await this.getPinnedPubKey(env.keyId)
      if (pubKey === undefined) return false
      const b64 = new util.Base64Helper()
      const sigBytes = b64.decodeSync(env.sig)
      if (sigBytes.byteLength !== 64) return false
      const verifier = cryptoFramework.createVerify('Ed25519')
      await verifier.init(pubKey)
      return await verifier.verify({ data: manifestBytes }, { data: sigBytes })
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[mirror-sig] verify error: %{public}s', String(err))
      return false
    }
  }

  async fetchVerifiedManifestBuffer(
    manifestUrl: string,
    maxLimitBytes: number,
    readTimeoutMs: number = 15000
  ): Promise<Uint8Array | undefined> {
    try {
      const results = await Promise.all([
        this.httpGetBuffer(manifestUrl, maxLimitBytes, readTimeoutMs),
        this.httpGetBuffer(manifestUrl + '.sig', MAX_MANIFEST_SIG_BYTES, Math.min(readTimeoutMs, 10000))
      ])
      const manifestRes = results[0]
      const sigRes = results[1]
      if (manifestRes.code !== 200 || manifestRes.bytes.byteLength <= 0) {
        return undefined
      }
      if (sigRes.code !== 200 || sigRes.bytes.byteLength <= 0) {
        hilog.warn(0x0000, 'StellariumArkUI', '[mirror-sig] missing signature url=%{public}s sigCode=%{public}d',
          manifestUrl, sigRes.code)
        return undefined
      }
      const verified = await this.verifyManifestSignatureBytes(manifestRes.bytes, sigRes.bytes)
      if (!verified) {
        hilog.warn(0x0000, 'StellariumArkUI', '[mirror-sig] Ed25519 REJECTED url=%{public}s', manifestUrl)
        return undefined
      }
      hilog.info(0x0000, 'StellariumArkUI', '[mirror-sig] Ed25519 verified url=%{public}s', manifestUrl)
      return manifestRes.bytes
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[mirror-sig] fetch failed url=%{public}s err=%{public}s', manifestUrl, String(err))
      return undefined
    }
  }

  async httpGetBuffer(url: string, maxLimitBytes: number, readTimeoutMs: number = 15000): Promise<MirrorHttpBufferResult> {
    const req = http.createHttp()
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: readTimeoutMs,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        maxLimit: maxLimitBytes,
        usingCache: false
      })
      const code = Number(resp.responseCode)
      const buf = resp.result as ArrayBuffer
      const bytes = (buf !== undefined && buf !== null && buf.byteLength > 0)
        ? new Uint8Array(buf)
        : new Uint8Array(0)
      return { code: code, bytes: bytes }
    } finally {
      req.destroy()
    }
  }

  async fetchRootManifest(force: boolean = false): Promise<RootMirrorManifest | undefined> {
    const now = Date.now()
    if (!force && this.cachedManifest !== undefined && (now - this.cachedManifestAt) < ROOT_MANIFEST_CACHE_TTL_MS) {
      return this.cachedManifest
    }
    if (this.inflightManifest !== undefined) {
      return this.inflightManifest
    }
    this.inflightManifest = (async (): Promise<RootMirrorManifest | undefined> => {
      try {
        const verifiedBytes = await this.fetchVerifiedManifestBuffer(MIRROR_ROOT_MANIFEST_URL, MAX_ROOT_MANIFEST_BYTES)
        if (verifiedBytes === undefined || verifiedBytes.byteLength <= 0) {
          return this.cachedManifest
        }
        const decoder = util.TextDecoder.create('utf-8')
        const parsed = JSON.parse(decoder.decodeToString(verifiedBytes)) as RootMirrorManifest
        if (parsed !== null && typeof parsed === 'object' && Array.isArray(parsed.sources)) {
          this.cachedManifest = parsed
          this.cachedManifestAt = Date.now()
          return parsed
        }
        return this.cachedManifest
      } catch (_err) {
        return this.cachedManifest
      } finally {
        this.inflightManifest = undefined
      }
    })()
    return this.inflightManifest
  }

  async fetchVerifiedArtifact(
    relativePath: string,
    expectedSha256: string,
    expectedBytes: number | undefined,
    maxLimitBytes: number,
    requiredPrefix: string = '/v1/'
  ): Promise<VerifiedMirrorArtifactResult> {
    const expectedHashLower = expectedSha256.trim().toLowerCase()
    if (!isSafeMirrorRelativePath(relativePath, requiredPrefix) || !/^[0-9a-f]{64}$/.test(expectedHashLower)) {
      return { ok: false, code: 0, bytes: new Uint8Array(0), actualSha256: '', errorKind: 'invalid-path' }
    }
    try {
      const resp = await this.httpGetBuffer(MIRROR_ORIGIN + relativePath, maxLimitBytes, 20000)
      if (resp.code !== 200 || resp.bytes.byteLength <= 0) {
        return { ok: false, code: resp.code, bytes: new Uint8Array(0), actualSha256: '', errorKind: 'http' }
      }
      if (expectedBytes !== undefined && expectedBytes > 0 && resp.bytes.byteLength !== expectedBytes) {
        return { ok: false, code: resp.code, bytes: new Uint8Array(0), actualSha256: '', errorKind: 'size-mismatch' }
      }
      const actualSha256 = await computeSha256Hex(resp.bytes)
      if (actualSha256 !== expectedHashLower) {
        return { ok: false, code: resp.code, bytes: new Uint8Array(0), actualSha256: actualSha256, errorKind: 'sha256-mismatch' }
      }
      return { ok: true, code: resp.code, bytes: resp.bytes, actualSha256: actualSha256, errorKind: 'none' }
    } catch (_err) {
      return { ok: false, code: 0, bytes: new Uint8Array(0), actualSha256: '', errorKind: 'network' }
    }
  }
}
