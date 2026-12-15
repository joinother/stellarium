// 与「今夜星（NightWindow）」Score.ets + Astro.ets 严格同源的在线观星指数评分引擎（纯函数，无 UI/NAPI 依赖）。
// 综合分 = 天气分 × 天空分 ÷ 100
// - 天气分：0.50*云量 + 0.18*通透 + 0.13*视宁 + 0.09*露点 + 0.10*风速，乘大气质量消光与降水折算；
// - 天空分：100 × ((10 - Bortle) / 9) × 月光压制系数；
// - 自动选出当夜最适合观测的深空代表目标及精确最佳窗口（12:00..11:00⁺¹ 完整观测夜）。

const RAD: number = Math.PI / 180.0
export const NW_TZ_UNKNOWN: number = 99999

export interface NwHourlyWeather {
  time: number
  cloud: number
  cloudLow: number
  cloudMid: number
  cloudHigh: number
  humidity: number
  temp: number
  dewPoint: number
  windSpeed: number
  windDir: number
  precip: number
  pressure: number
}

export interface NwDayData {
  date: string
  hourly: NwHourlyWeather[]
  tzOffsetMin: number
  transp: number
  seeing: number
  aod: number
  aqi: number
  pm25: number
  airCat: string
}

export interface NwTargetPoint {
  nameZh: string
  nameEn: string
  ra: number
  dec: number
  kind: 'deep' | 'planet' | 'moon'
}

export interface NwWindow {
  start: number
  end: number
  text: string
}

export interface NwScoreResult {
  total: number
  weather: number
  sky: number
  darkScore: number
  cloudPct: number
  windSpeed: number
  bortle: number
  aqi: number
  airCat: string
  gradeZh: string
  gradeEn: string
  gradeKey: 'excellent' | 'good' | 'fair' | 'poor'
  limitZh: string
  limitEn: string
  targetNameZh: string
  targetNameEn: string
  windowText: string
  wet: boolean
}

export const NW_DEEP_TARGETS: NwTargetPoint[] = [
  { nameZh: '仙女座 M31', nameEn: 'Andromeda M31', ra: 0.712, dec: 41.27, kind: 'deep' },
  { nameZh: '猎户座 M42', nameEn: 'Orion M42', ra: 5.588, dec: -5.39, kind: 'deep' },
  { nameZh: '昴星团 M45', nameEn: 'Pleiades M45', ra: 3.790, dec: 24.11, kind: 'deep' },
  { nameZh: '银河中心', nameEn: 'Galactic Core', ra: 17.761, dec: -29.01, kind: 'deep' },
  { nameZh: '大麦哲伦星云', nameEn: 'LMC', ra: 5.393, dec: -69.76, kind: 'deep' },
  { nameZh: '船底座星云', nameEn: 'Carina Nebula', ra: 10.751, dec: -59.87, kind: 'deep' }
]

const HOURS: number[] = [
  12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23,
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11
]

function clamp(v: number, lo: number, hi: number): number {
  return Math.min(hi, Math.max(lo, v))
}

function pad2(n: number): string {
  return (n < 10 ? '0' : '') + n.toString()
}

export function nwParseIsoOffsetMin(iso: string): number {
  if (iso.length < 16) return NW_TZ_UNKNOWN
  if (iso.endsWith('Z') || iso.endsWith('z')) return 0
  const m = iso.match(/([+-])(\d{2}):?(\d{2})$/)
  if (!m) return NW_TZ_UNKNOWN
  const sign = m[1] === '-' ? -1 : 1
  return sign * (Number(m[2]) * 60 + Number(m[3]))
}

export function nwResolveTzOffsetMin(lat: number, lon: number, parsedOffsetMin?: number): number {
  if (parsedOffsetMin !== undefined && parsedOffsetMin !== NW_TZ_UNKNOWN && Number.isFinite(parsedOffsetMin)) {
    return parsedOffsetMin
  }
  // 中国境内统一 UTC+8；其余按经度 15° 粗估
  if (lat >= 18 && lat <= 54 && lon >= 73 && lon <= 136) return 480
  return Math.round(lon / 15) * 60
}

export function nwJulianDay(y: number, m: number, d: number, hUT: number): number {
  let yy = y
  let mm = m
  if (mm <= 2) {
    yy -= 1
    mm += 12
  }
  const A = Math.floor(yy / 100)
  const B = 2 - A + Math.floor(A / 4)
  return Math.floor(365.25 * (yy + 4716)) + Math.floor(30.6001 * (mm + 1)) + d + B - 1524.5 + hUT / 24
}

interface NwMoonPos {
  ra: number
  dec: number
  f: number
}

function nwMoonEq(jd: number): NwMoonPos {
  const T = (jd - 2451545.0) / 36525
  const Lp = (218.3164477 + 481267.88123421 * T) % 360
  const Dm = (297.8501921 + 445267.1114034 * T) % 360
  const M = (357.5291092 + 35999.0502909 * T) % 360
  const Mp = (134.9633964 + 477198.8675055 * T) % 360
  const F = (93.2720950 + 483202.0175233 * T) % 360

  const lon = Lp + 6.289 * Math.sin(Mp * RAD) - 1.274 * Math.sin((2 * Dm - Mp) * RAD)
    + 0.658 * Math.sin(2 * Dm * RAD) + 0.214 * Math.sin(2 * Mp * RAD)
    - 0.186 * Math.sin(M * RAD) - 0.114 * Math.sin(2 * F * RAD)
  const lat = 5.128 * Math.sin(F * RAD) + 0.281 * Math.sin((Mp + F) * RAD)
    - 0.278 * Math.sin((F - Mp) * RAD) - 0.173 * Math.sin((2 * Dm - F) * RAD)

  const eps = 23.439291 - 0.0130042 * T
  const x = Math.cos(lat * RAD) * Math.cos(lon * RAD)
  const y = Math.cos(eps * RAD) * Math.cos(lat * RAD) * Math.sin(lon * RAD) - Math.sin(eps * RAD) * Math.sin(lat * RAD)
  const z = Math.sin(eps * RAD) * Math.cos(lat * RAD) * Math.sin(lon * RAD) + Math.cos(eps * RAD) * Math.sin(lat * RAD)

  const ra = Math.atan2(y, x) / RAD
  const dec = Math.asin(z) / RAD
  const L0 = (280.4665 + 36000.7698 * T) % 360
  const sunLon = L0 + 1.9146 * Math.sin(M * RAD) + 0.0200 * Math.sin(2 * M * RAD)
  const el = ((lon - sunLon) % 360 + 360) % 360
  return { ra, dec, f: (1 - Math.cos(el * RAD)) / 2 }
}

function nwAltOf(raH: number, decDeg: number, jd: number, lat: number, lon: number): number {
  const gmst = 280.46061837 + 360.98564736629 * (jd - 2451545.0)
  const lst = ((gmst + lon) % 360 + 360) % 360
  const H = (lst - raH * 15) * RAD
  const phi = lat * RAD
  const dec = decDeg * RAD
  return Math.asin(clamp(Math.sin(phi) * Math.sin(dec) + Math.cos(phi) * Math.cos(dec) * Math.cos(H), -1, 1)) / RAD
}

function nwSunAlt(jd: number, lat: number, lon: number): number {
  const T = (jd - 2451545.0) / 36525
  const L0 = (280.4665 + 36000.7698 * T) % 360
  const M = (357.5291092 + 35999.0502909 * T) % 360
  const sunLon = (L0 + 1.9146 * Math.sin(M * RAD) + 0.0200 * Math.sin(2 * M * RAD)) % 360
  const eps = 23.439291 - 0.0130042 * T
  const x = Math.cos(sunLon * RAD)
  const y = Math.cos(eps * RAD) * Math.sin(sunLon * RAD)
  const z = Math.sin(eps * RAD) * Math.sin(sunLon * RAD)
  const ra = Math.atan2(y, x) / RAD
  const dec = Math.asin(clamp(z, -1, 1)) / RAD
  return nwAltOf(ra / 15, dec, jd, lat, lon)
}

function nwMoonAlt(jd: number, lat: number, lon: number): number {
  const m = nwMoonEq(jd)
  return nwAltOf(m.ra / 15, m.dec, jd, lat, lon)
}

function nwAirmass(alt: number): number {
  if (alt <= 0) return 40
  return 1 / (Math.sin(alt * RAD) + 0.50572 * Math.pow(alt + 6.07995, -1.6364))
}

function nwAngSep(ra1H: number, dec1: number, ra2H: number, dec2: number): number {
  const a1 = ra1H * 15 * RAD
  const a2 = ra2H * 15 * RAD
  const d1 = dec1 * RAD
  const d2 = dec2 * RAD
  const c = Math.sin(d1) * Math.sin(d2) + Math.cos(d1) * Math.cos(d2) * Math.cos(a1 - a2)
  return Math.acos(clamp(c, -1, 1)) / RAD
}

export function nwCurrentNightYmd(lat: number, lon: number, tzOffsetMin?: number, epochMs: number = Date.now()): number[] {
  const offMin = nwResolveTzOffsetMin(lat, lon, tzOffsetMin)
  const d = new Date(epochMs + offMin * 60000)
  const curH = d.getUTCHours() + d.getUTCMinutes() / 60.0
  if (curH < 6.0) {
    const prev = new Date(epochMs + offMin * 60000 - 86400000)
    return [prev.getUTCFullYear(), prev.getUTCMonth() + 1, prev.getUTCDate()]
  }
  return [d.getUTCFullYear(), d.getUTCMonth() + 1, d.getUTCDate()]
}

export function nwWindowFor(
  day: NwDayData,
  lat: number,
  lon: number,
  target: NwTargetPoint,
  ymd: number[]
): NwWindow | null {
  const minAlt = target.kind === 'deep' ? 10 : (target.kind === 'planet' ? 15 : 5)
  const tzH = nwResolveTzOffsetMin(lat, lon, day.tzOffsetMin) / 60.0
  const ok: boolean[] = []
  for (let i = 0; i < HOURS.length; i++) {
    const hh = HOURS[i]
    const dd = hh < 12 ? ymd[2] + 1 : ymd[2]
    const jd = nwJulianDay(ymd[0], ymd[1], dd, hh - tzH)
    const alt = target.kind === 'moon' ? nwMoonAlt(jd, lat, lon) : nwAltOf(target.ra, target.dec, jd, lat, lon)
    const hw = day.hourly.length > 0 ? day.hourly[Math.min(i, day.hourly.length - 1)] : null
    let good = hw !== null && hw.cloud <= 45 && hw.precip < 0.3 && alt > minAlt
    const sunA = nwSunAlt(jd, lat, lon)
    const moonUp = nwMoonAlt(jd, lat, lon) > 0
    if (target.kind === 'deep') {
      good = good && sunA < -18 && !moonUp
    } else if (target.kind === 'planet') {
      good = good && sunA < -6
    } else {
      good = good && sunA < -6 && moonUp
    }
    ok.push(good)
  }

  let bestStart = -1
  let bestLen = 0
  let curStart = -1
  let curLen = 0
  for (let i = 0; i < ok.length; i++) {
    if (ok[i]) {
      if (curStart < 0) { curStart = i; curLen = 1 } else { curLen++ }
      if (curLen > bestLen) { bestLen = curLen; bestStart = curStart }
    } else {
      curStart = -1
      curLen = 0
    }
  }
  if (bestLen < 1) return null
  const s = HOURS[bestStart]
  const e = HOURS[bestStart + bestLen - 1]
  const endRaw = e + 1
  const endH = endRaw % 24
  const sMark = s < 12 ? '⁺¹' : ''
  const eMark = (endRaw >= 24 || endH < 12) ? '⁺¹' : ''
  return {
    start: bestStart,
    end: bestStart + bestLen - 1,
    text: pad2(s) + ':00' + sMark + ' — ' + pad2(endH) + ':00' + eMark
  }
}

export function nwScoreFor(
  day: NwDayData,
  lat: number,
  lon: number,
  bortleInt: number,
  target: NwTargetPoint,
  win: NwWindow | null,
  ymd: number[]
): NwScoreResult {
  const tzH = nwResolveTzOffsetMin(lat, lon, day.tzOffsetMin) / 60.0
  let seg: NwHourlyWeather[] = []
  if (win !== null) {
    seg = day.hourly.slice(win.start, win.end + 1)
  } else {
    const lim = Math.min(HOURS.length, day.hourly.length)
    for (let i = 0; i < lim; i++) {
      const hh = HOURS[i]
      const dd = hh < 12 ? ymd[2] + 1 : ymd[2]
      const jdH = nwJulianDay(ymd[0], ymd[1], dd, hh - tzH)
      if (nwSunAlt(jdH, lat, lon) < -6) seg.push(day.hourly[i])
    }
    if (seg.length === 0) seg = day.hourly.slice(6, Math.min(19, day.hourly.length))
  }
  if (seg.length === 0) {
    seg = day.hourly.length > 0 ? [day.hourly[0]] : []
  }

  const effCloud = (h: NwHourlyWeather): number => {
    const low = Math.min(100, 0.94 * h.cloudLow)
    const mid = Math.min(100, 0.94 * h.cloudMid)
    const high = Math.min(100, 0.32 * h.cloudHigh)
    return 100 * (1 - (1 - low / 100) * (1 - mid / 100) * (1 - high / 100))
  }

  let sum = 0
  for (const h of seg) {
    const layered = h.cloudLow + h.cloudMid + h.cloudHigh > 0
    sum += layered ? effCloud(h) : h.cloud
  }
  const cMean = seg.length > 0 ? clamp(sum / seg.length, 0, 100) : 50
  let varSum = 0
  for (const h of seg) {
    const layered = h.cloudLow + h.cloudMid + h.cloudHigh > 0
    const v = layered ? effCloud(h) : h.cloud
    varSum += (v - cMean) * (v - cMean)
  }
  const cSd = seg.length > 0 ? Math.sqrt(varSum / seg.length) : 0
  const stability = 1 - 0.30 * Math.min(1, cSd / 25)
  const cloudS = 100 * Math.pow(1 - cMean / 100, 1.35) * stability
  const transpS = day.transp * Math.exp(-0.6 * day.aod) * 100
  const seeingS = clamp((3.5 - day.seeing) / 2.5, 0, 1) * 100

  let dewSpread = 6
  const midH = day.hourly.length > 0 ? day.hourly[Math.floor(day.hourly.length / 2)] : undefined
  if (midH !== undefined && midH.dewPoint > -100) {
    dewSpread = Math.max(0, midH.temp - midH.dewPoint)
  } else if (midH !== undefined) {
    const t = midH.temp
    const rh = midH.humidity
    const g = Math.log(Math.max(1, rh) / 100) + 17.62 * t / (243.12 + t)
    dewSpread = Math.max(0, t - 243.12 * g / (17.62 - g))
  }
  const dewS = clamp(dewSpread / 8, 0, 1) * 100

  const midIdx = win === null ? 6 : Math.floor((win.start + win.end) / 2)
  const hh = HOURS[midIdx]
  const dd = hh < 12 ? ymd[2] + 1 : ymd[2]
  const jd = nwJulianDay(ymd[0], ymd[1], dd, hh - tzH)
  const alt = target.kind === 'moon' ? nwMoonAlt(jd, lat, lon) : nwAltOf(target.ra, target.dec, jd, lat, lon)
  const X = nwAirmass(alt)
  const airF = alt < 5 ? 0.20 : Math.max(0.45, Math.pow(2.512, -0.12 * (X - 1)))

  let windSum = 0
  let maxPrecip = 0
  let sumPrecip = 0
  for (const h of seg) {
    windSum += h.windSpeed
    if (h.precip > maxPrecip) maxPrecip = h.precip
    sumPrecip += h.precip
  }
  const windAvg = seg.length > 0 ? windSum / seg.length : 0
  const windS = clamp(100 * (1 - Math.pow(windAvg / 45, 1.6)), 0, 100)
  const heavyRain = maxPrecip >= 1.0 || sumPrecip >= 3.0
  const drizzle = !heavyRain && sumPrecip > 0.1

  const weatherRaw = 0.50 * cloudS + 0.18 * transpS + 0.13 * seeingS + 0.09 * dewS + 0.10 * windS
  const weather = heavyRain ? 0 : weatherRaw * airF * (drizzle ? 0.7 : 1)

  const ms = nwMoonEq(jd)
  const moonAltDeg = nwMoonAlt(jd, lat, lon)
  const sep = target.kind !== 'moon' ? nwAngSep(ms.ra / 15, ms.dec, target.ra, target.dec) : 180
  const sepF = clamp(1 - sep / 120, 0, 1)
  const moonUp = moonAltDeg > 0 ? 1 : 0
  const moonF = 1 - 0.62 * ms.f * moonUp * sepF

  const bortle = Math.max(1, Math.min(9, Math.round(bortleInt)))
  const bF = (10 - bortle) / 9
  const skyBase = target.kind === 'planet' ? (0.60 + 0.40 * bF) : (target.kind === 'moon' ? (0.72 + 0.28 * bF) : bF)
  const sky = 100 * skyBase * moonF
  const total = Math.round(weather * sky / 100)
  const darkScore = Math.min(100, Math.round(weather * moonF))

  let gradeKey: 'excellent' | 'good' | 'fair' | 'poor' = 'poor'
  let gradeZh = '差'
  let gradeEn = 'Poor'
  if (total >= 70) { gradeKey = 'excellent'; gradeZh = '极佳'; gradeEn = 'Excellent' }
  else if (total >= 50) { gradeKey = 'good'; gradeZh = '良'; gradeEn = 'Good' }
  else if (total >= 30) { gradeKey = 'fair'; gradeZh = '一般'; gradeEn = 'Fair' }

  const limitsZh = ['降水', '目标过低', '云量', '通透度', '视宁度', '湿度结露', '风速', '光污染', '月光']
  const limitsEn = ['Rain', 'Low target', 'Clouds', 'Transparency', 'Seeing', 'Dew', 'Wind', 'Light pollution', 'Moonlight']
  let limitIdx = 2
  if (heavyRain) limitIdx = 0
  else if (airF < 0.80) limitIdx = 1
  else {
    const vals = [Math.round(cloudS), Math.round(transpS), Math.round(seeingS), Math.round(dewS), Math.round(windS), Math.round(skyBase * 100), Math.round(moonF * 100)]
    let mi = 0
    for (let i = 1; i < vals.length; i++) if (vals[i] < vals[mi]) mi = i
    limitIdx = mi + 2
  }

  return {
    total,
    weather: Math.round(weather),
    sky: Math.round(sky),
    darkScore,
    cloudPct: Math.round(cMean),
    windSpeed: Math.round(windAvg),
    bortle,
    aqi: day.aqi,
    airCat: day.airCat,
    gradeZh,
    gradeEn,
    gradeKey,
    limitZh: limitsZh[limitIdx],
    limitEn: limitsEn[limitIdx],
    targetNameZh: target.nameZh,
    targetNameEn: target.nameEn,
    windowText: heavyRain || win === null ? '' : win.text,
    wet: heavyRain
  }
}

/** 选出当夜最佳深空代表目标并给出与今夜星完全一致的总分（同时用于地图网格打分）。 */
export function nwScoreBestTonight(
  day: NwDayData,
  lat: number,
  lon: number,
  bortleInt: number,
  epochMs: number = Date.now()
): NwScoreResult {
  const ymd = nwCurrentNightYmd(lat, lon, day.tzOffsetMin, epochMs)
  let best: NwScoreResult | null = null
  for (const t of NW_DEEP_TARGETS) {
    const w = nwWindowFor(day, lat, lon, t, ymd)
    const r = nwScoreFor(day, lat, lon, bortleInt, t, w, ymd)
    if (best === null || r.total > best.total || (r.total === best.total && r.windowText.length > 0 && best.windowText.length === 0)) {
      best = r
    }
  }
  return best!
}
