import { http } from '@kit.NetworkKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { bundleManager } from '@kit.AbilityKit'
import { image } from '@kit.ImageKit'
import { buffer, util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'
import { NW_REQ_SECRET, NW_SERVER_PUB_PEM } from './NightWindowSecret.local'
import { HostViirsBortlePort } from './ViirsBortlePort'
import { gcj02ToWgs84Point } from '../../common/location/LocationShareLink'
import {
  NW_TZ_UNKNOWN,
  NwDayData,
  NwHourlyWeather,
  NwScoreResult,
  nwParseIsoOffsetMin,
  nwScoreBestTonight
} from '../../common/derive/nightWindowScore'

const NW_BASE: string = 'https://skyinstrument.cn/nw'
const NW_APP_ID: string = 'skyinstrument'
const MAX_SKEW_MS: number = 5 * 60 * 1000
const WX_CACHE_TTL_MS: number = 10 * 60 * 1000
const GRID_CACHE_TTL_MS: number = 10 * 60 * 1000
const GRID_CACHE_MAX: number = 20

export interface NwWeatherFetchOutcome {
  ok: boolean
  day: NwDayData | null
  stale: boolean
  degraded: string
}

export interface NwGridCell {
  lat: number
  lon: number
  darkScore: number
  score: number
  bortle: number
  ok: boolean
}

export interface NwGridFetchOutcome {
  ok: boolean
  points: NwGridCell[]
  n: number
  swLat: number
  neLat: number
  swLon: number
  neLon: number
  stale: boolean
}

interface WxCacheEntry {
  at: number
  day: NwDayData
  stale: boolean
}

interface GridCacheEntry {
  at: number
  outcome: NwGridFetchOutcome
}

// 接入自有 ECS 天气代理（https://skyinstrument.cn/nw，与「今夜星」共享 0.5° 格点缓存与双向鉴权），
// 为星象仪提供：
// 1. 单点实时云量/透明度/视宁度/露点/风速（/v1/wx）→ 计算与今夜星完全一致的观星总分；
// 2. 区域网格气象（/v1/grid）→ 叠合本地离线 VIIRS 光害生成 Web Mercator 观星指数热力图。
export class HostNightWindowWeatherPort {
  private symKey: cryptoFramework.SymKey | null = null
  private pubKey: cryptoFramework.PubKey | null = null
  private b64: util.Base64Helper = new util.Base64Helper()
  private cachedUa: string = ''
  private wxCache: Map<string, WxCacheEntry> = new Map()
  private wxInFlight: Map<string, Promise<NwWeatherFetchOutcome>> = new Map()
  private gridCache: Map<string, GridCacheEntry> = new Map()
  private gridInFlight: Map<string, Promise<NwGridFetchOutcome>> = new Map()

  isConfigured(): boolean {
    return NW_REQ_SECRET.length > 0
  }

  private userAgent(): string {
    if (this.cachedUa.length > 0) return this.cachedUa
    let ver = '1.0.0'
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      if (info.versionName && info.versionName.length > 0) ver = info.versionName
    } catch (_e) {}
    this.cachedUa = 'SkyInstrument/' + ver + ' (HarmonyOS)'
    return this.cachedUa
  }

  private utf8Bytes(text: string): Uint8Array {
    return new Uint8Array(buffer.from(text, 'utf-8').buffer)
  }

  private bytesToHex(bytes: Uint8Array): string {
    const hex = '0123456789abcdef'
    let out = ''
    for (let i = 0; i < bytes.length; i++) {
      const b = bytes[i]
      out += hex.charAt((b >> 4) & 0x0F) + hex.charAt(b & 0x0F)
    }
    return out
  }

  private getSymKey(): cryptoFramework.SymKey | null {
    if (NW_REQ_SECRET.length === 0) return null
    if (this.symKey !== null) return this.symKey
    try {
      const gen = cryptoFramework.createSymKeyGenerator('HMAC')
      this.symKey = gen.convertKeySync({ data: this.utf8Bytes(NW_REQ_SECRET) })
      return this.symKey
    } catch (_e) {
      return null
    }
  }

  private getPubKey(): cryptoFramework.PubKey | null {
    if (NW_SERVER_PUB_PEM.length === 0) return null
    if (this.pubKey !== null) return this.pubKey
    try {
      const gen = cryptoFramework.createAsyKeyGenerator('ECC256')
      const kp = gen.convertPemKeySync(NW_SERVER_PUB_PEM, null)
      this.pubKey = kp.pubKey
      return this.pubKey
    } catch (_e) {
      return null
    }
  }

  private buildHeaders(method: string, pathAndQuery: string): Record<string, string> {
    const headers: Record<string, string> = {
      'Accept-Encoding': 'identity',
      'User-Agent': this.userAgent()
    }
    try {
      const key = this.getSymKey()
      if (key === null) return headers
      const ts = Date.now().toString()
      const rand = cryptoFramework.createRandom()
      const nonce = this.bytesToHex(rand.generateRandomSync(16).data)
      const payload = method.toUpperCase() + '\n' + pathAndQuery + '\n' + ts + '\n' + nonce + '\n' + NW_APP_ID
      const mac = cryptoFramework.createMac('SHA256')
      mac.initSync(key)
      mac.updateSync({ data: this.utf8Bytes(payload) })
      headers['X-NW-App'] = NW_APP_ID
      headers['X-NW-Ts'] = ts
      headers['X-NW-Nonce'] = nonce
      headers['X-NW-Req-Sig'] = this.bytesToHex(mac.doFinalSync().data)
    } catch (e) {
      hilog.warn(0x0000, 'StellariumArkUI', '[nw-wx] auth sign failed: %{public}s', String(e))
    }
    return headers
  }

  private readHeader(headerObj: Object | undefined, lowerName: string): string {
    if (headerObj === undefined || headerObj === null) return ''
    const map = headerObj as Record<string, Object>
    for (const k of Object.keys(map)) {
      if (k.toLowerCase() === lowerName) {
        const v = map[k]
        if (typeof v === 'string') return v
        if (Array.isArray(v) && v.length > 0) return String(v[0])
        return String(v)
      }
    }
    return ''
  }

  private verifyResponse(headerObj: Object | undefined, rawBody: string): boolean {
    if (NW_SERVER_PUB_PEM.length === 0) return true
    try {
      const pub = this.getPubKey()
      if (pub === null) return false
      const tsRaw = this.readHeader(headerObj, 'x-nw-res-ts').trim()
      const sigB64 = this.readHeader(headerObj, 'x-nw-res-sig').trim()
      if (tsRaw.length === 0 || sigB64.length === 0) return false
      const ts = Number(tsRaw)
      if (!Number.isFinite(ts) || Math.abs(Date.now() - ts) > MAX_SKEW_MS) return false
      const sigBytes = this.b64.decodeSync(sigB64)
      const verifier = cryptoFramework.createVerify('ECC256|SHA256')
      verifier.initSync(pub)
      return verifier.verifySync({ data: this.utf8Bytes(tsRaw + '\n' + rawBody) }, { data: sigBytes })
    } catch (_e) {
      return false
    }
  }

  private requestJson(path: string): Promise<Record<string, Object> | null> {
    const req = http.createHttp()
    const headers = this.buildHeaders('GET', path)
    return req.request(NW_BASE + path, {
      method: http.RequestMethod.GET,
      header: headers,
      connectTimeout: 8000,
      readTimeout: 12000
    }).then((res: http.HttpResponse) => {
      req.destroy()
      if (res.responseCode !== 200) {
        hilog.warn(0x0000, 'StellariumArkUI', '[nw-wx] http %{public}d for %{public}s', res.responseCode, path)
        return null
      }
      const raw = typeof res.result === 'string' ? res.result : ''
      if (!this.verifyResponse(res.header, raw)) {
        hilog.error(0x0000, 'StellariumArkUI', '[nw-wx] response signature rejected for %{public}s', path)
        return null
      }
      try {
        return JSON.parse(raw) as Record<string, Object>
      } catch (_e) {
        return null
      }
    }).catch((err: Error) => {
      req.destroy()
      hilog.warn(0x0000, 'StellariumArkUI', '[nw-wx] request fail: %{public}s', err.message)
      return null
    })
  }

  private nightSlot(hh: number): number {
    if (hh >= 12 && hh <= 23) return hh - 12
    if (hh >= 0 && hh <= 11) return hh + 12
    return -1
  }

  private parseHour(o: Record<string, Object>, slot: number): NwHourlyWeather {
    const cloud = Number(o['c'])
    const c = Number.isFinite(cloud) ? cloud : 50
    const h = Number(o['h'])
    const tp = Number(o['tp'])
    const dw = Number(o['dw'])
    const ws = Number(o['ws'])
    const wd = Number(o['wd'])
    const p = Number(o['p'])
    const pr = Number(o['pr'])
    return {
      time: slot,
      cloud: c,
      cloudLow: c,
      cloudMid: 0,
      cloudHigh: 0,
      humidity: Number.isFinite(h) ? h : 60,
      temp: Number.isFinite(tp) ? tp : 15,
      dewPoint: Number.isFinite(dw) ? dw : -999,
      windSpeed: Number.isFinite(ws) ? ws : 5,
      windDir: Number.isFinite(wd) ? wd : 0,
      precip: Number.isFinite(p) ? p : 0,
      pressure: Number.isFinite(pr) ? pr : 1013
    }
  }

  private cloneHour(src: NwHourlyWeather, slot: number): NwHourlyWeather {
    return {
      time: slot,
      cloud: src.cloud,
      cloudLow: src.cloudLow,
      cloudMid: src.cloudMid,
      cloudHigh: src.cloudHigh,
      humidity: src.humidity,
      temp: src.temp,
      dewPoint: src.dewPoint,
      windSpeed: src.windSpeed,
      windDir: src.windDir,
      precip: src.precip,
      pressure: src.pressure
    }
  }

  private toDay(hours: Record<string, Object>[], airObj?: Object): NwDayData {
    const slots: Array<NwHourlyWeather | null> = new Array<NwHourlyWeather | null>(24).fill(null)
    let dateStr = hours.length > 0 ? String(hours[0]['t'] ?? '').substring(0, 10) : ''
    let tzOffsetMin = NW_TZ_UNKNOWN
    let matched = 0
    for (let i = 0; i < hours.length; i++) {
      const o = hours[i]
      const t = String(o['t'] ?? '')
      if (tzOffsetMin === NW_TZ_UNKNOWN && t.length >= 16) tzOffsetMin = nwParseIsoOffsetMin(t)
      if (t.length < 13) continue
      const hh = Number(t.substring(11, 13))
      const slot = this.nightSlot(hh)
      if (slot < 0 || slots[slot] !== null) continue
      if (slot <= 11 && t.length >= 10) dateStr = t.substring(0, 10)
      slots[slot] = this.parseHour(o, slot)
      matched++
    }
    if (matched === 0) {
      for (let i = 0; i < Math.min(24, hours.length); i++) {
        slots[i] = this.parseHour(hours[i], i)
      }
    }
    const out: NwHourlyWeather[] = []
    for (let i = 0; i < 24; i++) {
      let hit = slots[i]
      if (hit === null) {
        for (let d = 1; d < 24 && hit === null; d++) {
          if (i + d < 24 && slots[i + d] !== null) hit = slots[i + d]
          else if (i - d >= 0 && slots[i - d] !== null) hit = slots[i - d]
        }
      }
      out.push(hit !== null ? this.cloneHour(hit, i) : this.parseHour({}, i))
    }
    let humSum = 0
    let windSum = 0
    for (const h of out) { humSum += h.humidity; windSum += h.windSpeed }
    const n = Math.max(1, out.length)
    const hum = humSum / n
    const day: NwDayData = {
      date: dateStr,
      hourly: out,
      tzOffsetMin,
      transp: Math.max(0.35, Math.min(1, 1 - Math.max(0, (hum - 70) / 30) * 0.45)),
      seeing: Math.max(0.8, Math.min(4, 1.2 + (windSum / n) / 12)),
      aod: 0.15,
      aqi: -1,
      pm25: -1,
      airCat: ''
    }
    if (airObj !== undefined && airObj !== null) {
      const air = airObj as Record<string, Object>
      const aqiVal = Number(air['aqi'])
      if (Number.isFinite(aqiVal) && aqiVal >= 0) {
        const pm25Val = air['pm25'] !== undefined ? Number(air['pm25']) : -1
        day.aqi = Math.round(aqiVal)
        day.pm25 = Number.isFinite(pm25Val) && pm25Val >= 0 ? Math.round(pm25Val) : -1
        day.airCat = typeof air['cat'] === 'string' ? (air['cat'] as string) : ''
        day.transp = Math.max(0.25, Math.min(1.0,
          1.0 - Math.min(0.55, aqiVal / 360) - Math.max(0, (hum - 70) / 30) * 0.30))
        day.aod = (day.pm25 >= 0)
          ? Math.max(0.06, Math.min(0.85, 0.06 + (day.pm25 / 120) * 0.45))
          : Math.max(0.06, Math.min(0.85, 0.06 + (aqiVal / 220) * 0.45))
      }
    }
    return day
  }

  private wxKey(lat: number, lon: number): string {
    return (Math.round(lat * 2) / 2).toFixed(1) + ',' + (Math.round(lon * 2) / 2).toFixed(1)
  }

  async fetchWx(lat: number, lon: number, force: boolean = false): Promise<NwWeatherFetchOutcome> {
    if (!this.isConfigured() || !Number.isFinite(lat) || !Number.isFinite(lon)) {
      return { ok: false, day: null, stale: false, degraded: 'unconfigured' }
    }
    const key = this.wxKey(lat, lon)
    if (!force) {
      const hit = this.wxCache.get(key)
      if (hit !== undefined && Date.now() - hit.at < WX_CACHE_TTL_MS) {
        return { ok: true, day: hit.day, stale: hit.stale, degraded: '' }
      }
      const pending = this.wxInFlight.get(key)
      if (pending !== undefined) return pending
    }
    const task = this.doFetchWx(lat, lon, key)
    this.wxInFlight.set(key, task)
    try {
      return await task
    } finally {
      if (this.wxInFlight.get(key) === task) this.wxInFlight.delete(key)
    }
  }

  private async doFetchWx(lat: number, lon: number, key: string): Promise<NwWeatherFetchOutcome> {
    const j = await this.requestJson('/v1/wx?lat=' + lat.toFixed(3) + '&lon=' + lon.toFixed(3) + '&air=1')
    if (j === null || j['ok'] !== true) {
      return { ok: false, day: null, stale: false, degraded: 'offline' }
    }
    const pts = j['points'] as Record<string, Object>[]
    if (!Array.isArray(pts) || pts.length === 0) {
      return { ok: false, day: null, stale: false, degraded: 'empty' }
    }
    const hours = pts[0]['hours'] as Record<string, Object>[]
    if (!Array.isArray(hours) || hours.length === 0) {
      return { ok: false, day: null, stale: false, degraded: 'empty' }
    }
    const day = this.toDay(hours, pts[0]['air'])
    const stale = j['stale'] === true
    this.wxCache.set(key, { at: Date.now(), day, stale })
    if (this.wxCache.size > 24) {
      const firstKey = this.wxCache.keys().next().value as string
      this.wxCache.delete(firstKey)
    }
    return { ok: true, day, stale, degraded: '' }
  }

  async fetchGrid(
    centerLat: number,
    centerLon: number,
    spanKm: number,
    n: number,
    viirsPort: HostViirsBortlePort | null
  ): Promise<NwGridFetchOutcome> {
    const empty: NwGridFetchOutcome = { ok: false, points: [], n, swLat: 0, neLat: 0, swLon: 0, neLon: 0, stale: false }
    if (!this.isConfigured() || !Number.isFinite(centerLat) || !Number.isFinite(centerLon)) return empty
    const clampedSpan = Math.min(4800, Math.max(100, Math.round(spanKm)))
    const key = centerLat.toFixed(2) + ',' + centerLon.toFixed(2) + ',' + Math.round(clampedSpan / 25).toString() + ',' + n.toString()
    const hit = this.gridCache.get(key)
    if (hit !== undefined && Date.now() - hit.at < GRID_CACHE_TTL_MS) {
      return hit.outcome
    }
    const pending = this.gridInFlight.get(key)
    if (pending !== undefined) return pending

    const task = this.doFetchGrid(centerLat, centerLon, clampedSpan, n, viirsPort, key)
    this.gridInFlight.set(key, task)
    try {
      return await task
    } finally {
      if (this.gridInFlight.get(key) === task) this.gridInFlight.delete(key)
    }
  }

  private async doFetchGrid(
    centerLat: number,
    centerLon: number,
    spanKm: number,
    n: number,
    viirsPort: HostViirsBortlePort | null,
    key: string
  ): Promise<NwGridFetchOutcome> {
    const empty: NwGridFetchOutcome = { ok: false, points: [], n, swLat: 0, neLat: 0, swLon: 0, neLon: 0, stale: false }
    const path = '/v1/grid?lat=' + centerLat.toFixed(3) + '&lon=' + centerLon.toFixed(3)
      + '&span=' + spanKm.toString() + '&n=' + n.toString()
    const j = await this.requestJson(path)
    if (j === null) return empty
    const pts = j['points'] as Record<string, Object>[]
    if (!Array.isArray(pts) || pts.length < n * n) return empty

    const cells: NwGridCell[] = []
    let swLat = 90
    let neLat = -90
    let swLon = 180
    let neLon = -180
    let validCount = 0
    for (let i = 0; i < n * n; i++) {
      const p = pts[i]
      const gLat = Number(p['lat'])
      const gLon = Number(p['lon'])
      if (gLat < swLat) swLat = gLat
      if (gLat > neLat) neLat = gLat
      if (gLon < swLon) swLon = gLon
      if (gLon > neLon) neLon = gLon
      const wgs = gcj02ToWgs84Point(gLat, gLon)
      const bortle = (viirsPort !== null && viirsPort.isReady()) ? Math.max(1, viirsPort.bortleInt(wgs[0], wgs[1])) : 5
      const hours = p['hours'] as Record<string, Object>[]
      if (!Array.isArray(hours) || hours.length === 0) {
        cells.push({ lat: gLat, lon: gLon, darkScore: 50, score: 0, bortle, ok: false })
        continue
      }
      const day = this.toDay(hours)
      const r: NwScoreResult = nwScoreBestTonight(day, wgs[0], wgs[1], bortle)
      const bF = Math.max(0.11, (10 - bortle) / 9)
      const darkScore = Math.min(100, r.total / bF)
      cells.push({ lat: gLat, lon: gLon, darkScore, score: r.total, bortle, ok: true })
      validCount++
    }
    if (validCount === 0 || neLat <= swLat || neLon <= swLon) return empty
    const outcome: NwGridFetchOutcome = {
      ok: true,
      points: cells,
      n,
      swLat,
      neLat,
      swLon,
      neLon,
      stale: j['stale'] === true
    }
    this.gridCache.set(key, { at: Date.now(), outcome })
    while (this.gridCache.size > GRID_CACHE_MAX) {
      const oldest = this.gridCache.keys().next().value as string
      this.gridCache.delete(oldest)
    }
    return outcome
  }

  // 与今夜星 HeatmapBitmap 完全一致的 Web Mercator 观星指数连续色场位图生成器：
  // - 有气象网格时：按双三次插值 darkScore × ((10 - VIIRS_Bortle) / 9) 生成含实时云量的连续热力图；
  // - 无气象网格/离线时：按 uniformDarkPotential × ((10 - VIIRS_Bortle) / 9) 即时渲染纯 VIIRS 暗夜分布图。
  async renderHeatmapPixelMap(
    grid: NwGridFetchOutcome | null,
    swLat: number,
    neLat: number,
    swLon: number,
    neLon: number,
    viirsPort: HostViirsBortlePort | null,
    width: number = 144,
    height: number = 144,
    uniformDarkPotential: number = 82,
    edgeMargin: number = 0.08
  ): Promise<image.PixelMap> {
    const hasGrid = grid !== null && grid.ok && grid.points.length >= grid.n * grid.n && grid.n >= 2
      && grid.neLat > grid.swLat && grid.neLon > grid.swLon
    const n = hasGrid ? grid!.n : 0
    const darkScores: number[] = []
    if (hasGrid) {
      for (let i = 0; i < n * n; i++) darkScores.push(grid!.points[i].darkScore)
    }
    const gridSwLat = hasGrid ? grid!.swLat : swLat
    const gridNeLat = hasGrid ? grid!.neLat : neLat
    const gridSwLon = hasGrid ? grid!.swLon : swLon
    const gridNeLon = hasGrid ? grid!.neLon : neLon

    const useViirs = viirsPort !== null && viirsPort.isReady()
    const midLat = (swLat + neLat) * 0.5
    const midLon = (swLon + neLon) * 0.5
    let offLat = 0
    let offLon = 0
    if ((neLat - swLat) < 15 && (neLon - swLon) < 20) {
      const midWgs = gcj02ToWgs84Point(midLat, midLon)
      offLat = midWgs[0] - midLat
      offLon = midWgs[1] - midLon
    }

    const latToMercY = (latDeg: number): number => {
      const c = Math.max(-85.051, Math.min(85.051, latDeg)) * Math.PI / 180.0
      return Math.log(Math.tan(Math.PI / 4.0 + c / 2.0))
    }
    const mercYToLat = (mercY: number): number => {
      return (2.0 * Math.atan(Math.exp(mercY)) - Math.PI / 2.0) * 180.0 / Math.PI
    }
    const cubic = (p0: number, p1: number, p2: number, p3: number, t: number): number => {
      const t2 = t * t
      const t3 = t2 * t
      return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
    }
    const sampleG = (row: number, col: number): number => {
      const r = Math.max(0, Math.min(n - 1, row))
      const c = Math.max(0, Math.min(n - 1, col))
      return darkScores[r * n + c]
    }
    const bicubic = (fy: number, fx: number): number => {
      const cfy = Math.max(0, Math.min(n - 1.0001, fy))
      const cfx = Math.max(0, Math.min(n - 1.0001, fx))
      const r1 = Math.floor(cfy)
      const c1 = Math.floor(cfx)
      const ty = cfy - r1
      const tx = cfx - c1
      const rv = [0, 0, 0, 0]
      for (let m = -1; m <= 2; m++) {
        const r = r1 + m
        rv[m + 1] = cubic(sampleG(r, c1 - 1), sampleG(r, c1), sampleG(r, c1 + 1), sampleG(r, c1 + 2), tx)
      }
      return Math.max(0, Math.min(100, cubic(rv[0], rv[1], rv[2], rv[3], ty)))
    }
    const smoothstep = (x: number): number => {
      const t = Math.max(0, Math.min(1, x))
      return t * t * (3 - 2 * t)
    }

    const stops = [0, 20, 40, 60, 80, 100]
    const rS = [0xD8, 0xE8, 0xD9, 0xA8, 0x4C, 0x4C]
    const gS = [0x43, 0x89, 0xB6, 0xC2, 0xAF, 0xAF]
    const bS = [0x2E, 0x2B, 0x2B, 0x56, 0x50, 0x50]

    const mercNorth = latToMercY(neLat)
    const mercSouth = latToMercY(swLat)
    const mercSpan = mercNorth - mercSouth
    const gridLatSpan = Math.max(1e-6, gridNeLat - gridSwLat)
    const gridLonSpan = Math.max(1e-6, gridNeLon - gridSwLon)
    const buf = new ArrayBuffer(width * height * 4)
    const rgba = new Uint8Array(buf)
    const maxX = Math.max(1, width - 1)
    const maxY = Math.max(1, height - 1)
    const doFade = edgeMargin > 0.001

    let offset = 0
    for (let py = 0; py < height; py++) {
      const ny = py / maxY
      const lat = mercYToLat(mercNorth - ny * mercSpan)
      const fy = hasGrid ? ((lat - gridSwLat) / gridLatSpan) * (n - 1) : 0
      const fadeY = doFade ? smoothstep(Math.min(ny, 1 - ny) / edgeMargin) : 1.0
      for (let px = 0; px < width; px++) {
        const nx = px / maxX
        const lon = swLon + nx * (neLon - swLon)
        const fx = hasGrid ? ((lon - gridSwLon) / gridLonSpan) * (n - 1) : 0
        const fadeX = doFade ? smoothstep(Math.min(nx, 1 - nx) / edgeMargin) : 1.0

        const darkPotential = hasGrid ? bicubic(fy, fx) : uniformDarkPotential
        const bortle = useViirs ? Math.max(1.0, viirsPort!.bortleFloat(lat + offLat, lon + offLon)) : 4.5
        const score = Math.max(0, Math.min(100, darkPotential * ((10.0 - bortle) / 9.0)))

        let idx = 0
        while (idx < stops.length - 2 && score > stops[idx + 1]) idx++
        const span = stops[idx + 1] - stops[idx]
        const k = span <= 0 ? 0 : (score - stops[idx]) / span
        rgba[offset++] = Math.round(rS[idx] + (rS[idx + 1] - rS[idx]) * k)
        rgba[offset++] = Math.round(gS[idx] + (gS[idx + 1] - gS[idx]) * k)
        rgba[offset++] = Math.round(bS[idx] + (bS[idx + 1] - bS[idx]) * k)
        rgba[offset++] = Math.round(148 * fadeX * fadeY)
      }
    }

    const opts: image.InitializationOptions = {
      size: { width, height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL,
      editable: false
    }
    return await image.createPixelMap(buf, opts)
  }
}
