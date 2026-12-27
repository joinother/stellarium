// 掩凌事件详情/本地重算文本格式化（纯函数，无 UI/NAPI/store 依赖）。
import {
  SatelliteTransitItem,
  SatelliteTransitLocalResult,
  OccultationForecastItem,
  OccultationForecastLocalResult,
  PlanetaryTransitLocalResult
} from '../../pages/StellariumTypes'
import { occultationConfidenceLabel, occultationKindLabel } from './occultationMap'
import { localizedSatelliteDisplayName } from './satelliteNames'

function pad2(v: number): string {
  return v < 10 ? '0' + v.toString() : v.toString()
}

export function occultationJdToLocalMs(jd: number): number {
  if (!Number.isFinite(jd) || jd <= 0) return 0
  return Math.round((jd - 2440587.5) * 86400000)
}

export function occultationFormatDateTime(jd: number | undefined): string {
  if (jd === undefined || !Number.isFinite(jd) || jd <= 0) return '--'
  const d = new Date(occultationJdToLocalMs(jd))
  if (Number.isNaN(d.getTime())) return '--'
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' + pad2(d.getMinutes())
}

export function occultationFormatClock(jd: number | undefined, seconds: boolean = true): string {
  if (jd === undefined || !Number.isFinite(jd) || jd <= 0) return '--:--'
  const d = new Date(occultationJdToLocalMs(jd))
  if (Number.isNaN(d.getTime())) return '--:--'
  return pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + (seconds ? ':' + pad2(d.getSeconds()) : '')
}

export function occultationFormatDuration(seconds: number | undefined): string {
  if (seconds === undefined || !Number.isFinite(seconds)) return '--'
  if (seconds < 1) return (seconds * 1000).toFixed(0) + ' ms'
  if (seconds < 60) return seconds.toFixed(1) + ' s'
  return (seconds / 60).toFixed(1) + ' min'
}

function t(zh: string, en: string, language: string): string {
  return language.toLowerCase().startsWith('zh') ? zh : en
}

function satelliteShadowLabel(item: SatelliteTransitItem, language: string): string {
  const lit = item.satelliteLit === true
  const shadow = (item.shadowState ?? '').trim().toLowerCase()
  if (shadow === 'umbra') return t('卫星在地影中（暗剪影）', 'Satellite in Earth umbra (dark silhouette)', language)
  if (shadow === 'penumbra') return t('卫星在半影中', 'Satellite in Earth penumbra', language)
  if (lit) return t('卫星受太阳照射', 'Satellite sunlit', language)
  return t('卫星受照状态未知', 'Satellite illumination unknown', language)
}

function normalizedPropagationSource(source: string | undefined, oemActive: boolean | undefined): string {
  const clean = (source ?? '').trim().toLowerCase()
  if (clean === 'oem' || clean === 'hybrid' || clean === 'tle') return clean
  return oemActive === true ? 'oem' : 'tle'
}

function satelliteOemSourceText(source: string | undefined, originator: string | undefined,
  userImported: boolean | undefined, language: string): string {
  const cleanSource = (source ?? '').trim()
  if (cleanSource.length > 0) return cleanSource
  const cleanOriginator = (originator ?? '').trim()
  if (cleanOriginator.length > 0) return cleanOriginator
  return userImported === true
    ? t('用户导入 CCSDS OEM', 'User-imported CCSDS OEM', language)
    : t('官方 CCSDS OEM', 'Official CCSDS OEM', language)
}

function satelliteOemWindowText(frame: string | undefined, timeSystem: string | undefined,
  validUntilUtc: string | undefined, language: string): string {
  const parts: Array<string> = []
  const cleanFrame = (frame ?? '').trim()
  const cleanTimeSystem = (timeSystem ?? '').trim()
  if (cleanFrame.length > 0 || cleanTimeSystem.length > 0) {
    parts.push((cleanFrame.length > 0 ? cleanFrame : 'EME2000') +
      (cleanTimeSystem.length > 0 ? '/' + cleanTimeSystem : ''))
  }
  const validUntil = (validUntilUtc ?? '').trim()
  if (validUntil.length > 0) {
    parts.push(t('有效至 ', 'valid until ', language) + validUntil)
  }
  return parts.join(' · ')
}

function satelliteTargetKindLabel(item: SatelliteTransitItem, language: string): string {
  const rank = occultationKindLabel(item.kind ?? 'satellite-solar-transit', language)
  const target = (item.target ?? item.subtype ?? '').trim().toLowerCase()
  if (target !== 'mercury' && target !== 'venus' && target !== 'mars' && target !== 'jupiter' && target !== 'saturn') {
    return rank
  }
  const zh = language.toLowerCase().startsWith('zh')
  const names: Record<string, string> = {
    'mercury': zh ? '水星' : 'Mercury',
    'venus': zh ? '金星' : 'Venus',
    'mars': zh ? '火星' : 'Mars',
    'jupiter': zh ? '木星' : 'Jupiter',
    'saturn': zh ? '土星' : 'Saturn'
  }
  return t('卫星凌', 'Satellite ', language) + (names[target] ?? target)
}

export function satelliteTransitDetailLines(item: SatelliteTransitItem, language: string = 'zh'): Array<string> {
  const lines: Array<string> = []
  const zh = language.toLowerCase().startsWith('zh')
  const kind = satelliteTargetKindLabel(item, language)
  const rawName = (item.satelliteName ?? '').trim()
  const englishName = (item.satelliteEnglishName ?? item.satelliteName ?? '').trim()
  const catalogId = (item.satelliteId ?? item.occulter ?? '').trim()
  const localized = localizedSatelliteDisplayName(rawName, englishName, catalogId, zh)
  const satName = localized.length > 0 ? localized : (rawName.length > 0 ? rawName
    : (englishName.length > 0 ? englishName : catalogId))
  lines.push(satName + ' · ' + kind +
    '   ' + occultationFormatDateTime(item.jd))
  const diameterText = t('卫星角直径 ', 'Satellite angular diameter ', language) +
    (item.angularDiameterArcsec ?? 0).toFixed(1) + '″'
  if (item.durationSec !== undefined && item.durationSec > 0) {
    lines.push(t('持续时间 ', 'Duration ', language) + occultationFormatDuration(item.durationSec) +
      t('   ', '   ', language) + diameterText)
    if (item.separationDeg !== undefined) {
      lines.push(t('与目标最小角距 ', 'Minimum separation to target ', language) +
        item.separationDeg.toFixed(2) + '°' +
        (item.transitRadiusDeg !== undefined
          ? t('   视半径 ', '   transit radius ', language) + item.transitRadiusDeg.toFixed(2) + '°' : ''))
    }
  } else if (item.separationDeg !== undefined) {
    lines.push(t('当前地点未穿目标视面 · 最小角距 ', 'No transit at current site · min separation ', language) +
      item.separationDeg.toFixed(2) + '°' +
      t('   ', '   ', language) + diameterText)
  } else if (item.durationSec !== undefined) {
    lines.push(diameterText)
  }
  let targetLine = t('目标高度 ', 'Target altitude ', language) + (item.targetAltitudeDeg ?? 0).toFixed(1) + '°'
  if (item.targetAzimuthDeg !== undefined) {
    targetLine += t('   方位 ', '   azimuth ', language) + item.targetAzimuthDeg.toFixed(1) + '°'
  }
  targetLine += t('   太阳高度 ', '   Sun altitude ', language) + (item.sunAltitudeDeg ?? 0).toFixed(1) + '°'
  lines.push(targetLine)
  if (item.satelliteAltitudeDeg !== undefined) {
    let satLine = t('卫星高度 ', 'Satellite altitude ', language) + item.satelliteAltitudeDeg.toFixed(1) + '°'
    if (item.satelliteAzimuthDeg !== undefined) {
      satLine += t('   方位 ', '   azimuth ', language) + item.satelliteAzimuthDeg.toFixed(1) + '°'
    }
    if (item.satelliteRangeKm !== undefined) {
      satLine += t('   距离 ', '   range ', language) + item.satelliteRangeKm.toFixed(0) + ' km'
    }
    if (item.satelliteSpeedKmS !== undefined) {
      satLine += t('   速度 ', '   speed ', language) + item.satelliteSpeedKmS.toFixed(2) + ' km/s'
    }
    lines.push(satLine)
  }
  if (item.nearestDistanceKm !== undefined) {
    lines.push(t('距走廊中心线 ', 'Distance to corridor centerline ', language) +
      Math.max(0, item.nearestDistanceKm).toFixed(1) + ' km')
  }
  const propagationSource = normalizedPropagationSource(item.propagationSource, item.oemActive)
  if (propagationSource === 'oem') {
    const oemText = satelliteOemSourceText(item.oemSource, item.oemOriginator, item.oemUserImported, language)
    const windowText = satelliteOemWindowText(item.oemFrame, item.oemTimeSystem, item.oemValidUntilUtc, language)
    lines.push(t('轨道数据：OEM 高精度 · ', 'Orbit data: OEM high precision · ', language) + oemText +
      (windowText.length > 0 ? ' · ' + windowText : '') +
      '   ' + occultationConfidenceLabel(item.confidence ?? 'high', language))
  } else if (propagationSource === 'hybrid') {
    const oemText = satelliteOemSourceText(item.oemSource, item.oemOriginator, item.oemUserImported, language)
    const windowText = satelliteOemWindowText(item.oemFrame, item.oemTimeSystem, item.oemValidUntilUtc, language)
    lines.push(t('轨道数据：OEM + TLE 混合（事件跨越 OEM 有效期边界，窗口内用 OEM、窗口外回退 TLE/SGP4）',
      'Orbit data: OEM + TLE hybrid (event crosses the OEM validity boundary; OEM inside window, TLE/SGP4 fallback outside)', language) +
      ' · ' + oemText + (windowText.length > 0 ? ' · ' + windowText : '') +
      '   ' + occultationConfidenceLabel(item.confidence ?? 'medium', language))
  } else if (item.tleEpoch !== undefined || item.tleAgeDays !== undefined) {
    const age = Math.abs(item.tleAgeDays ?? 0).toFixed(1)
    lines.push(t('TLE 历元 ', 'TLE epoch ', language) + (item.tleEpoch ?? '--') +
      t('   年龄 ', '   age ', language) + age + t(' 天', ' d', language) +
      '   ' + occultationConfidenceLabel(item.confidence ?? 'medium', language))
  }
  lines.push(satelliteShadowLabel(item, language))
  if (propagationSource === 'tle' && ((item.confidence ?? '') === 'low' || (item.confidence ?? '') === 'stale')) {
    lines.push(t('TLE 较旧，走廊位置可能偏移；事件前请更新 TLE 并复核。',
      'TLE is old; corridor position may shift. Refresh TLE and verify before the event.', language))
  }
  const source = item.source
  if (source !== undefined && source['attribution'] !== undefined) {
    lines.push(t('数据来源：', 'Source: ', language) + String(source['attribution']))
  }
  return lines
}

export function satelliteLocalLines(local: SatelliteTransitLocalResult | undefined, language: string = 'zh'): Array<string> {
  if (local === undefined) return []
  if (local.ok !== true) {
    return [local.error ?? t('本地重算失败', 'Local recompute failed', language)]
  }
  const lines: Array<string> = []
  if (local.geometricTransit === true) {
    lines.push(t('本地凌甚 ', 'Local greatest ', language) + occultationFormatClock(local.maxJd) +
      t('   最长 ', '   duration ', language) + occultationFormatDuration(local.durationSec))
  } else {
    lines.push(t('该地点本次不穿目标视面（最大接近 ', 'No transit at this site (minimum separation ', language) +
      (local.separationDeg ?? 0).toFixed(3) + '°)')
  }
  lines.push(t('目标高度 ', 'Target altitude ', language) + (local.targetAltitudeDeg ?? 0).toFixed(1) +
    '°   ' + t('太阳高度 ', 'Sun altitude ', language) + (local.sunAltitudeDeg ?? 0).toFixed(1) + '°')
  lines.push(t('卫星高度 ', 'Satellite altitude ', language) + (local.satelliteAltitudeDeg ?? 0).toFixed(1) +
    '°   ' + t('距离 ', 'Range ', language) + (local.satelliteRangeKm ?? 0).toFixed(0) + ' km   ' +
    t('角直径 ', 'Angular diameter ', language) + (local.satelliteAngularDiameterArcsec ?? 0).toFixed(1) + '″')
  const shadow = (local.shadowState ?? '').trim().toLowerCase()
  const shadowText = shadow === 'umbra' ? t('地影', 'umbra', language)
    : (shadow === 'penumbra' ? t('半影', 'penumbra', language) : t('受照', 'sunlit', language))
  const propagationSource = normalizedPropagationSource(local.propagationSource, local.oemActive)
  if (propagationSource === 'oem') {
    const oemText = satelliteOemSourceText(local.oemSource, local.oemOriginator, local.oemUserImported, language)
    const windowText = satelliteOemWindowText(local.oemFrame, local.oemTimeSystem, local.oemValidUntilUtc, language)
    lines.push(t('卫星光照：', 'Satellite illumination: ', language) + shadowText +
      '   轨道数据：OEM 高精度 · ' + oemText + (windowText.length > 0 ? ' · ' + windowText : '') +
      '   ' + occultationConfidenceLabel(local.confidence ?? 'high', language))
  } else if (propagationSource === 'hybrid') {
    const oemText = satelliteOemSourceText(local.oemSource, local.oemOriginator, local.oemUserImported, language)
    const windowText = satelliteOemWindowText(local.oemFrame, local.oemTimeSystem, local.oemValidUntilUtc, language)
    lines.push(t('卫星光照：', 'Satellite illumination: ', language) + shadowText +
      '   轨道数据：OEM + TLE 混合 · ' + oemText + (windowText.length > 0 ? ' · ' + windowText : '') +
      '   ' + occultationConfidenceLabel(local.confidence ?? 'medium', language))
  } else {
    lines.push(t('卫星光照：', 'Satellite illumination: ', language) + shadowText +
      '   ' + t('TLE 年龄 ', 'TLE age ', language) + Math.abs(local.tleAgeDays ?? 0).toFixed(1) + t(' 天', ' d', language))
  }
  return lines
}

export function planetaryTransitLocalLines(local: PlanetaryTransitLocalResult | undefined,
  language: string = 'zh'): Array<string> {
  if (local === undefined) return []
  if (local.ok !== true) {
    return [local.error ?? t('行星凌日本地重算失败', 'Planetary transit local recompute failed', language)]
  }
  const lines: Array<string> = []
  if (local.geometricTransit !== true) {
    lines.push(t('该地点本次未发生凌日', 'No transit at this site for this event', language))
    if (local.sunAltitude !== undefined) {
      lines.push(t('太阳高度 ', 'Sun altitude ', language) + local.sunAltitude.toFixed(1) + '°')
    }
    return lines
  }
  if (local.durationMin !== undefined) {
    lines.push(t('持续时间 ', 'Duration ', language) + local.durationMin.toFixed(1) + t(' 分钟', ' min', language) +
      (local.observableDurationMin !== undefined
        ? t('   本地可见 ', '   locally visible ', language) + local.observableDurationMin.toFixed(1) +
          t(' 分钟', ' min', language) : ''))
  }
  if (local.magnitude !== undefined) {
    lines.push(t('食分 ', 'Magnitude ', language) + local.magnitude.toFixed(3))
  }
  if (local.sunAltitude !== undefined) {
    lines.push(t('太阳高度 ', 'Sun altitude ', language) + local.sunAltitude.toFixed(1) + '°')
  }
  lines.push(local.localVisible === true
    ? t('该地点可见', 'Visible from this site', language)
    : t('该地点不可见（太阳位于地平线下或未满足可见条件）',
      'Not visible from this site (Sun below horizon or visibility conditions not met)', language))
  return lines
}

export function forecastDetailLines(item: OccultationForecastItem, language: string = 'zh'): Array<string> {
  const lines: Array<string> = []
  const kind = occultationKindLabel(item.kind ?? 'lunar-occultation', language)
  lines.push(kind + '   ' + occultationFormatDateTime(item.jd))
  lines.push(t('目标：', 'Target: ', language) + (item.target ?? '--') +
    (item.targetMag !== undefined ? ' (' + item.targetMag.toFixed(1) + t(' 等', ' mag', language) + ')' : '') +
    '   ' + t('遮掩体：', 'Occulter: ', language) + (item.occulter ?? '--'))
  const parts: Array<string> = []
  if (item.durationSec !== undefined) parts.push(t('预报时长 ', 'Duration ', language) + occultationFormatDuration(item.durationSec))
  if (item.dropMag !== undefined) parts.push(t('星等下降 ', 'Drop ', language) + item.dropMag.toFixed(1) + t(' 等', ' mag', language))
  if (item.rank !== undefined) parts.push('Rank ' + item.rank.toFixed(0))
  if (item.uncertaintyKm !== undefined) parts.push(t('不确定度 ±', 'Uncertainty ±', language) + item.uncertaintyKm.toFixed(0) + ' km')
  if (item.occulterDiameterKm !== undefined) parts.push(t('直径 ', 'Diameter ', language) + item.occulterDiameterKm.toFixed(1) + ' km')
  if (item.separationArcsec !== undefined) parts.push(t('最小角距 ', 'Min separation ', language) + item.separationArcsec.toFixed(2) + '″')
  if (item.occulterAngularDiameterArcsec !== undefined) {
    parts.push(t('遮掩体视直径 ', 'Occulter diameter ', language) + item.occulterAngularDiameterArcsec.toFixed(1) + '″')
  }
  if (item.targetAngularDiameterArcsec !== undefined) {
    parts.push(t('目标视直径 ', 'Target diameter ', language) + item.targetAngularDiameterArcsec.toFixed(1) + '″')
  }
  if (parts.length > 0) lines.push(parts.join('   '))
  if (item.sourceKind === 'local') {
    lines.push(t('本机端侧计算（离线历表/星表）', 'Computed locally on device (offline ephemeris/catalog)', language))
  } else {
    lines.push(item.supportsLocalRecompute === true
      ? t('支持本地接触重算', 'Local contact recompute supported', language)
      : t('预报数据不足，仅支持可见性与带内判断（不伪造接触时刻）',
        'Insufficient forecast data: visibility and band position only (no invented contacts)', language))
  }
  if (item.note !== undefined && item.note.length > 0) lines.push(item.note)
  return lines
}

export function forecastLocalLines(local: OccultationForecastLocalResult | undefined, language: string = 'zh'): Array<string> {
  if (local === undefined) return []
  if (local.ok !== true) {
    return [local.error ?? t('本地重算失败', 'Local recompute failed', language)]
  }
  const lines: Array<string> = []
  if (local.limitedData === true) {
    if (local.eventKind === 'planet-satellite-occultation') {
      lines.push(t('本机预报不重算该类型接触时刻：仅给出当前地点可见性。',
        'Local contacts are not recomputed for this event type; showing visibility only.', language))
    } else {
      lines.push(t('预报缺少轨道/星位参数：仅给出可见性与带内位置。',
        'Forecast lacks orbital/star data: visibility and band position only.', language))
    }
  } else if (local.geometricTransit === true) {
    lines.push(t('本地掩始 ', 'Local D ', language) + occultationFormatClock(local.ingressJd) +
      '   ' + t('掩终 ', 'R ', language) + occultationFormatClock(local.egressJd) +
      t('   持续 ', '   duration ', language) + occultationFormatDuration(local.durationSec))
  } else {
    lines.push(t('该地点本地不掩（最小角距 ', 'No occultation at this site (min separation ', language) +
      (local.separationDeg ?? 0).toFixed(3) + '°)')
  }
  lines.push(t('目标高度 ', 'Target altitude ', language) + (local.targetAltitudeDeg ?? 0).toFixed(1) +
    '°   ' + t('太阳高度 ', 'Sun altitude ', language) + (local.sunAltitudeDeg ?? 0).toFixed(1) + '°' +
    (local.moonAltitudeDeg !== undefined ? '   ' + t('月亮高度 ', 'Moon altitude ', language) +
      local.moonAltitudeDeg.toFixed(1) + '°' : ''))
  if (local.moonIllumination !== undefined) {
    lines.push(t('月光照亮 ', 'Moon illumination ', language) + (local.moonIllumination * 100).toFixed(0) + '%' +
      (local.moonLimbModel !== undefined ? t('   月缘模型：平均月缘', '   limb: mean limb', language) : ''))
  }
  if (local.occulterDiameterKm !== undefined) {
    lines.push(t('小行星直径 ', 'Asteroid diameter ', language) + local.occulterDiameterKm.toFixed(1) + ' km' +
      (local.chordKm !== undefined ? t('   弦长 ', '   chord ', language) + local.chordKm.toFixed(1) + ' km' : '') +
      (local.dropMag !== undefined ? t('   星等下降 ', '   drop ', language) + local.dropMag.toFixed(1) + t(' 等', ' mag', language) : ''))
  }
  if (local.distanceToCenterKm !== undefined && local.distanceToCenterKm >= 0) {
    let bandText = t('距中心线 ', 'Distance to center line ', language) + local.distanceToCenterKm.toFixed(1) + ' km'
    if (local.bandKnown === true) bandText += local.inBand === true ? t(' · 在标称带内', ' · inside nominal band', language) : t(' · 在标称带外', ' · outside nominal band', language)
    if (local.uncertaintyKnown === true) bandText += local.inUncertainty === true ? t(' · 在不确定区内', ' · inside uncertainty area', language) : t(' · 在不确定区外', ' · outside uncertainty area', language)
    lines.push(bandText)
  }
  if (local.daylightHint !== undefined && local.daylightHint.length > 0) {
    lines.push(t('白天观测：使用光学设备并注意月光/日光眩光。',
      'Daylight event: use optical aid and watch solar/lunar glare.', language))
  }
  return lines
}
