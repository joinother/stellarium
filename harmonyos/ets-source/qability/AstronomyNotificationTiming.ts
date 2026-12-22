// Unified astronomical notification timing engine, subscription presets, and topic mapping.
// Shared across in-app subscriptions, manual calendar reminders, and desktop widget reminders so
// every entry point calculates identical, astronomically appropriate fire times and copy.

import {
  FOLLOW_REGION_ID,
  deviceUtcOffsetMinutes,
  epochFromWallClockInOffset,
  findObserverRegionPreset,
  formatRegionClock,
  formatRegionDateTime,
  normalizeObserverRegionId,
  wallClockInOffset
} from '../state/ObserverRegionScope'
import { isQuietMinute } from './AstronomyNotificationPolicy'
import type { SatelliteTransitCalendarMeta } from '../state/AstronomyCalendarEvent'

export type NotificationTimingMode = 'smart' | 'day_before' | 'just_in_time'

export type NotificationTopicId = 'meteor' | 'planet' | 'moon' | 'solar_term' | 'satellite' | 'rocket' | 'transient'

export type SubscriptionPresetId = 'recommended' | 'stations' | 'dark_sky' | 'paused'

export interface SubscriptionTopicFlags {
  meteor: boolean
  planet: boolean
  moon: boolean
  solarTerm: boolean
  satellite: boolean
  rocket?: boolean
  transient?: boolean
  highlightOnly: boolean
}

export interface SubscriptionPresetDefinition {
  id: SubscriptionPresetId
  labelZh: string
  labelEn: string
  summaryZh: string
  summaryEn: string
  flags: SubscriptionTopicFlags
  passLeadMinutes: number
  timingMode: NotificationTimingMode
  dndEnabled: boolean
  dndSatelliteOnly: boolean
}

export const SUBSCRIPTION_PRESETS: SubscriptionPresetDefinition[] = [
  {
    id: 'recommended',
    labelZh: '观星推荐',
    labelEn: 'Recommended',
    summaryZh: '流星雨、亮彗星与极光突发、行星冲合与空间站，按最佳窗口提醒',
    summaryEn: 'Meteors, comets/aurora alerts, planets & space stations',
    flags: { meteor: true, planet: true, moon: true, solarTerm: false, satellite: true, rocket: false, transient: true, highlightOnly: true },
    passLeadMinutes: 10,
    timingMode: 'smart',
    dndEnabled: true,
    dndSatelliteOnly: true
  },
  {
    id: 'stations',
    labelZh: '追空间站',
    labelEn: 'Space Stations',
    summaryZh: '专注国际空间站与天宫可见过境提醒，自动避开深夜',
    summaryEn: 'ISS & Tiangong visible passes with quiet hours',
    flags: { meteor: false, planet: false, moon: false, solarTerm: false, satellite: true, rocket: false, transient: false, highlightOnly: false },
    passLeadMinutes: 10,
    timingMode: 'smart',
    dndEnabled: true,
    dndSatelliteOnly: true
  },
  {
    id: 'dark_sky',
    labelZh: '暗夜深空',
    labelEn: 'Dark Sky',
    summaryZh: '新月暗夜、流星雨极大、亮彗星与极光预警，前一日傍晚提前规划',
    summaryEn: 'New moon dark nights, meteor peaks, bright comets & aurora alerts',
    flags: { meteor: true, planet: true, moon: true, solarTerm: false, satellite: false, rocket: false, transient: true, highlightOnly: false },
    passLeadMinutes: 10,
    timingMode: 'day_before',
    dndEnabled: true,
    dndSatelliteOnly: false
  },
  {
    id: 'paused',
    labelZh: '全部暂停',
    labelEn: 'Pause All',
    summaryZh: '关闭所有自动订阅与云端推送，仅保留你手动预约的单场提醒',
    summaryEn: 'Disable automatic & cloud subscriptions while keeping manual reminders',
    flags: { meteor: false, planet: false, moon: false, solarTerm: false, satellite: false, rocket: false, transient: false, highlightOnly: false },
    passLeadMinutes: 10,
    timingMode: 'smart',
    dndEnabled: true,
    dndSatelliteOnly: true
  }
]

export interface TimingEventInput {
  id: string
  kind: string
  title: string
  at: number
  jd?: number
  target?: string
  subtype?: string
  direction?: string
  primary?: string
  secondary?: string
  phaseIndex?: number
  distanceKm?: number
  isSupermoon?: boolean
  separationDegrees?: number
  observerPlanet?: string
  showerCode?: string
  satMaxAlt?: number
  remoteHighlight?: boolean
  satelliteTransit?: SatelliteTransitCalendarMeta
}

export interface TimingOptions {
  nowMs?: number
  timingMode?: NotificationTimingMode
  passLeadMinutes?: number
  regionId?: string
  observerLatitude?: number
  bortleScale?: number
  dndEnabled?: boolean
  dndSatelliteOnly?: boolean
  dndStartMinutes?: number
  dndEndMinutes?: number
  language?: string
}

export interface ReminderTimingPlan {
  fireAt: number
  leadMinutes: number
  windowType: 'pass_countdown' | 'day_before_preview' | 'evening_before' | 'sunset_window' | 'morning_node' | 'just_in_time'
  timingTagZh: string
  timingTagEn: string
  summaryZh: string
  summaryEn: string
  contentZh: string
  contentEn: string
  skippedByQuietHours: boolean
}

export function normalizeTimingMode(raw: string | undefined): NotificationTimingMode {
  if (raw === 'day_before' || raw === 'just_in_time') return raw
  return 'smart'
}

export function isSatelliteTransitEventKind(kind: string): boolean {
  return kind === 'satellite-solar-transit' || kind === 'satellite-lunar-transit' ||
    kind === 'satellite-planet-transit'
}

export function topicOfEventKind(kind: string): NotificationTopicId {
  if (kind === 'satellite-pass' || isSatelliteTransitEventKind(kind)) return 'satellite'
  if (kind === 'meteor-peak') return 'meteor'
  if (kind === 'moon-phase' || kind === 'companion-phase') return 'moon'
  if (kind === 'solar-term' || kind === 'planetary-season') return 'solar_term'
  if (kind === 'rocket-launch' || kind === 'spaceflight') return 'rocket'
  if (kind === 'comet-event' || kind === 'comet-alert' || kind === 'aurora-alert' || kind === 'transient') return 'transient'
  return 'planet'
}

const MAJOR_METEOR_SHOWER_CODES: string[] = ['QUA', 'LYR', 'ETA', 'SDA', 'PER', 'ORI', 'LEO', 'GEM', 'URS']
const MAJOR_METEOR_TITLE_KEYWORDS: string[] = [
  '象限仪', 'quadrantid', '天琴', 'lyrid', '宝瓶座η', 'eta aquariid', '宝瓶座δ', 'delta aquariid',
  '英仙', 'perseid', '猎户', 'orionid', '狮子', 'leonid', '双子', 'geminid', '小熊', 'ursid'
]

export function isMajorAstronomyEvent(event: TimingEventInput): boolean {
  if (event.remoteHighlight === true || event.kind === 'aurora-alert' ||
    event.kind === 'comet-event' || event.kind === 'spaceflight' || event.kind === 'transient') {
    return true
  }
  if (event.kind === 'solar-eclipse' || event.kind === 'lunar-eclipse' || event.kind === 'companion-eclipse') {
    return true
  }
  if (event.kind === 'meteor-peak') {
    const code = (event.showerCode ?? '').trim().toUpperCase()
    if (code.length > 0) return MAJOR_METEOR_SHOWER_CODES.includes(code)
    const lowerTitle = event.title.toLowerCase()
    return MAJOR_METEOR_TITLE_KEYWORDS.some((kw: string) => lowerTitle.includes(kw))
  }
  if (event.kind === 'moon-phase' || event.kind === 'companion-phase') {
    return event.isSupermoon === true || event.phaseIndex === 0 || event.phaseIndex === 2
  }
  if (event.kind === 'solar-term' || event.kind === 'planetary-season') {
    if (event.phaseIndex === 5 || event.phaseIndex === 11 || event.phaseIndex === 17 || event.phaseIndex === 23) {
      return true
    }
    const lowerTitle = event.title.toLowerCase()
    return event.title.includes('春分') || event.title.includes('夏至') ||
      event.title.includes('秋分') || event.title.includes('冬至') ||
      lowerTitle.includes('equinox') || lowerTitle.includes('solstice')
  }
  if (event.kind === 'planetary-event') {
    const sub = (event.subtype ?? '').toLowerCase()
    return sub === 'opposition' || sub === 'greatest-elongation' || sub === 'conjunction' ||
      event.title.includes('冲日') || event.title.includes('大距') || event.title.includes('合')
  }
  if (event.kind === 'satellite-pass' || isSatelliteTransitEventKind(event.kind)) {
    return true
  }
  return false
}

export function eventMatchesTopicFlags(event: TimingEventInput, flags: SubscriptionTopicFlags): boolean {
  const topic = topicOfEventKind(event.kind)
  if (topic === 'satellite') return flags.satellite
  if (topic === 'rocket') return flags.rocket === true
  if (topic === 'transient') return flags.transient === true
  if (topic === 'meteor' && !flags.meteor) return false
  if (topic === 'planet' && !flags.planet) return false
  if (topic === 'moon' && !flags.moon) return false
  if (topic === 'solar_term' && !flags.solarTerm) return false
  if (flags.highlightOnly && !isMajorAstronomyEvent(event)) return false
  return true
}

export function hasAnyAstronomyTopic(flags: SubscriptionTopicFlags): boolean {
  return flags.meteor || flags.planet || flags.moon || flags.solarTerm
}

export function hasAnyCloudPushTopic(flags: SubscriptionTopicFlags): boolean {
  return flags.rocket === true || flags.transient === true || flags.satellite
}

export function activePresetIdForFlags(
  flags: SubscriptionTopicFlags,
  timingMode: NotificationTimingMode
): SubscriptionPresetId | 'custom' {
  if (!flags.meteor && !flags.planet && !flags.moon && !flags.solarTerm && !flags.satellite &&
    flags.rocket !== true && flags.transient !== true) {
    return 'paused'
  }
  for (let i = 0; i < SUBSCRIPTION_PRESETS.length; i++) {
    const p = SUBSCRIPTION_PRESETS[i]
    const rocketMatches = flags.rocket === undefined || (p.flags.rocket === true) === flags.rocket
    const transientMatches = flags.transient === undefined || (p.flags.transient === true) === flags.transient
    if (p.flags.meteor === flags.meteor &&
      p.flags.planet === flags.planet &&
      p.flags.moon === flags.moon &&
      p.flags.solarTerm === flags.solarTerm &&
      p.flags.satellite === flags.satellite &&
      rocketMatches &&
      transientMatches &&
      p.flags.highlightOnly === flags.highlightOnly &&
      (p.id === 'stations' || p.timingMode === timingMode)) {
      return p.id
    }
  }
  return 'custom'
}

export function canonicalSatellitePassEventId(catalogId: string, peakAtMs: number): string {
  const cleanId = catalogId.trim()
  const minuteBucket = Math.round(peakAtMs / 60000)
  return 'satellite-pass-' + cleanId + '-' + String(minuteBucket)
}

export function normalizeCanonicalEventId(eventId: string): string {
  const trimmed = eventId.trim()
  if (trimmed.length === 0) return ''
  // Normalize legacy satellite pass formats (`pass:<id>:<obs>:<sec>` or `satellite-pass-<id>-<sec>`)
  // into minute-bucketed `satellite-pass-<id>-<minuteBucket>` so widgets, calendar, and subscriptions match.
  const satSecMatch = /^satellite-pass-([A-Za-z0-9_]+)-(\d{9,12})$/.exec(trimmed)
  if (satSecMatch !== null) {
    const sec = Number(satSecMatch[2])
    if (Number.isFinite(sec) && sec > 1000000000) {
      return canonicalSatellitePassEventId(satSecMatch[1], sec * 1000)
    }
  }
  const passSubMatch = /^pass:([A-Za-z0-9_]+):.*:(\d{9,12})$/.exec(trimmed)
  if (passSubMatch !== null) {
    const sec = Number(passSubMatch[2])
    if (Number.isFinite(sec) && sec > 1000000000) {
      return canonicalSatellitePassEventId(passSubMatch[1], sec * 1000)
    }
  }
  return trimmed
}

interface RegionTimingContext {
  offsetMinutes: number
  southern: boolean
  regionSuffixZh: string
  regionSuffixEn: string
}

function resolveRegionOffsetAndHemisphere(options: TimingOptions): RegionTimingContext {
  const normId = normalizeObserverRegionId(options.regionId)
  const preset = normId === FOLLOW_REGION_ID ? undefined : findObserverRegionPreset(normId)
  if (preset !== undefined) {
    return {
      offsetMinutes: preset.utcOffsetMinutes,
      southern: preset.hemisphere === 'south',
      regionSuffixZh: `（${preset.labelZh.split(' · ')[0]} ${preset.tzLabelZh}）`,
      regionSuffixEn: ` (${preset.labelEn} ${preset.tzLabelEn})`
    }
  }
  const lat = options.observerLatitude
  return {
    offsetMinutes: deviceUtcOffsetMinutes(options.nowMs ?? Date.now()),
    southern: typeof lat === 'number' && Number.isFinite(lat) && lat < 0,
    regionSuffixZh: '',
    regionSuffixEn: ''
  }
}

function clampFireTimeToFuture(candidateMs: number, eventAtMs: number, nowMs: number): number {
  // An event that already happened must never be rescheduled into the future;
  // callers (subscription filtering, OS reminder reconciliation) drop plans
  // whose fireAt is at or before now.
  if (eventAtMs <= nowMs) return eventAtMs
  const minFuture = nowMs + 60000
  const capped = Math.min(candidateMs, eventAtMs)
  if (capped >= minFuture) return Math.floor(capped / 60000) * 60000
  // If the ideal advance window already passed, fall back to 30 min before event (or 90s from now if imminent)
  const fallback = eventAtMs - 30 * 60000
  if (fallback >= minFuture) return Math.floor(fallback / 60000) * 60000
  if (eventAtMs >= minFuture) return Math.floor(eventAtMs / 60000) * 60000
  return Math.floor((nowMs + 90000) / 60000) * 60000
}

function adjustOutOfQuietHours(
  fireAtMs: number,
  eventAtMs: number,
  nowMs: number,
  offsetMinutes: number,
  dndStart: number,
  dndEnd: number
): number {
  const wc = wallClockInOffset(fireAtMs, offsetMinutes)
  const minuteOfDay = wc.hour * 60 + wc.minute
  if (!isQuietMinute(minuteOfDay, dndStart, dndEnd)) return fireAtMs
  // Prefer 19:30 on the safe evening before the quiet block; if user's quiet hours start at or
  // before 19:30 (e.g. 19:00–07:00), dynamically fall back to 30 min before dndStart instead of
  // dropping the astronomy preview completely.
  const candidateMinutes: number[] = [19 * 60 + 30]
  const preQuietMin = ((dndStart - 30) % 1440 + 1440) % 1440
  if (!candidateMinutes.includes(preQuietMin)) candidateMinutes.push(preQuietMin)
  const postQuietMin = (dndEnd + 15) % 1440
  if (!candidateMinutes.includes(postQuietMin)) candidateMinutes.push(postQuietMin)

  for (let i = 0; i < candidateMinutes.length; i++) {
    const cm = candidateMinutes[i]
    if (isQuietMinute(cm, dndStart, dndEnd)) continue
    const ch = Math.floor(cm / 60)
    const cmin = cm % 60
    const sameDay = epochFromWallClockInOffset(wc.year, wc.month, wc.day, ch, cmin, offsetMinutes)
    const prevDay = sameDay - 86400000
    // Prefer the latest valid candidate strictly before fireAtMs (previous evening if fireAt is post-midnight),
    // falling back to same-day slot if within [now + 60s, eventAt].
    const order = cm === postQuietMin ? [sameDay, prevDay] : (sameDay < fireAtMs ? [sameDay, prevDay] : [prevDay, sameDay])
    for (let j = 0; j < order.length; j++) {
      const target = order[j]
      if (target >= nowMs + 60000 && target <= eventAtMs) {
        const twc = wallClockInOffset(target, offsetMinutes)
        if (!isQuietMinute(twc.hour * 60 + twc.minute, dndStart, dndEnd)) {
          return target
        }
      }
    }
  }
  return fireAtMs
}

function moonElongationDegApprox(jd: number): number {
  if (!Number.isFinite(jd) || jd <= 0) return -1
  const t = (jd - 2451545.0) / 36525.0
  const rad = Math.PI / 180.0
  const d = 297.8501921 + 445267.1114034 * t
  const m = 357.5291092 + 35999.0502909 * t
  const mp = 134.9633964 + 477198.8675055 * t
  const elong = d
    + 6.289 * Math.sin(mp * rad)
    - 1.274 * Math.sin((mp - 2 * d) * rad)
    + 0.658 * Math.sin(2 * d * rad)
    - 0.214 * Math.sin(2 * mp * rad)
    - 1.856 * Math.sin(m * rad)
  return ((elong % 360) + 360) % 360
}

function planetZhLabel(englishName: string | undefined): string {
  const map: Record<string, string> = {
    Mercury: '水星', Venus: '金星', Mars: '火星', Jupiter: '木星',
    Saturn: '土星', Uranus: '天王星', Neptune: '海王星', Moon: '月球', Sun: '太阳'
  }
  return englishName ? (map[englishName] ?? englishName) : ''
}

// Compute the astronomically appropriate notification fire time + aligned copy for any event.
export function resolveReminderTimingPlan(
  event: TimingEventInput,
  options: TimingOptions = {}
): ReminderTimingPlan {
  const nowMs = options.nowMs ?? Date.now()
  const timingMode = normalizeTimingMode(options.timingMode)
  const passLead = Number.isInteger(options.passLeadMinutes)
    ? Math.min(60, Math.max(0, options.passLeadMinutes as number))
    : 10
  const dndEnabled = options.dndEnabled === true
  const dndSatelliteOnly = options.dndSatelliteOnly !== false
  const dndStart = Number.isInteger(options.dndStartMinutes) ? (options.dndStartMinutes as number) : 1350
  const dndEnd = Number.isInteger(options.dndEndMinutes) ? (options.dndEndMinutes as number) : 390
  const region = resolveRegionOffsetAndHemisphere(options)
  const evClock = wallClockInOffset(event.at, region.offsetMinutes)
  const evTimeStr = formatRegionClock(event.at, region.offsetMinutes)

  // 1a. Satellite transits (occultations of Sun/Moon/planet by a satellite) — same short
  // lead countdown and strict quiet-hours behavior as passes, with target/site/source copy
  // and a solar safety warning for solar transits.
  if (isSatelliteTransitEventKind(event.kind)) {
    const rawFire = event.at - passLead * 60000
    const fireAt = Math.floor(rawFire / 60000) * 60000
    const wc = wallClockInOffset(fireAt, region.offsetMinutes)
    const skipped = dndEnabled && isQuietMinute(wc.hour * 60 + wc.minute, dndStart, dndEnd)
    const meta = event.satelliteTransit
    const targetKey = meta !== undefined ? meta.targetKey
      : (event.kind === 'satellite-lunar-transit' ? 'moon' : (event.kind === 'satellite-solar-transit' ? 'sun' : ''))
    const targetZh = targetKey === 'sun' ? '太阳' : (targetKey === 'moon' ? '月亮'
      : planetZhLabel(targetKey.length > 0 ? targetKey.charAt(0).toUpperCase() + targetKey.slice(1) : ''))
    const targetEn = targetKey.length > 0 ? targetKey.charAt(0).toUpperCase() + targetKey.slice(1) : 'target'
    const shifted = new Date(event.at + region.offsetMinutes * 60000)
    const secText = String(shifted.getUTCSeconds()).padStart(2, '0')
    const exactZh = `${formatRegionDateTime(event.at, region.offsetMinutes, true)}:${secText}`
    const exactEn = `${formatRegionDateTime(event.at, region.offsetMinutes, false)}:${secText}`
    const altHintZh = meta !== undefined && typeof meta.targetAltitudeDeg === 'number' &&
      Number.isFinite(meta.targetAltitudeDeg) ? `，${targetZh}高度约 ${Math.round(meta.targetAltitudeDeg)}°` : ''
    const altHintEn = meta !== undefined && typeof meta.targetAltitudeDeg === 'number' &&
      Number.isFinite(meta.targetAltitudeDeg) ? `, ${targetEn} alt ~${Math.round(meta.targetAltitudeDeg)}°` : ''
    const durationHintZh = meta !== undefined && typeof meta.durationSec === 'number' &&
      Number.isFinite(meta.durationSec) && meta.durationSec > 0 ? `，持续约 ${meta.durationSec.toFixed(1)} 秒` : ''
    const durationHintEn = meta !== undefined && typeof meta.durationSec === 'number' &&
      Number.isFinite(meta.durationSec) && meta.durationSec > 0 ? `, duration ~${meta.durationSec.toFixed(1)} s` : ''
    const conditionNames = meta !== undefined && meta.conditionNames.length > 0
      ? meta.conditionNames.join(' / ') : (meta !== undefined ? meta.conditionName : '')
    const siteLabel = meta !== undefined && meta.savedSite !== undefined
      ? ((meta.savedSite.label ?? '').trim().length > 0 ? (meta.savedSite.label ?? '').trim()
        : `${meta.savedSite.latitude.toFixed(2)}°, ${meta.savedSite.longitude.toFixed(2)}°`)
      : ''
    const siteZh = siteLabel.length > 0
      ? `按保存地点「${siteLabel}」计算${conditionNames.length > 0 ? `（条件「${conditionNames}」）` : ''}。`
      : (conditionNames.length > 0 ? `（条件「${conditionNames}」）` : '')
    const siteEn = siteLabel.length > 0
      ? `Computed for saved site "${siteLabel}"${conditionNames.length > 0 ? ` (condition "${conditionNames}")` : ''}. `
      : (conditionNames.length > 0 ? `(condition "${conditionNames}") ` : '')
    const sourceValue = meta !== undefined ? (meta.propagationSource ?? '').toLowerCase() : ''
    const sourceZh = sourceValue === 'oem' ? 'OEM' : (sourceValue === 'hybrid' ? 'OEM+TLE 混合' : 'TLE/SGP4')
    const sourceEn = sourceValue === 'oem' ? 'OEM' : (sourceValue === 'hybrid' ? 'OEM+TLE hybrid' : 'TLE/SGP4')
    const confValue = meta !== undefined ? (meta.confidence ?? 'medium').toLowerCase() : 'medium'
    const confZh = confValue === 'high' ? '高' : (confValue === 'low' ? '低' : '中')
    const confEn = confValue === 'high' ? 'high' : (confValue === 'low' ? 'low' : 'medium')
    const solarWarningZh = targetKey === 'sun' ? '观测太阳请使用合格滤光设备，禁止肉眼直视。' : ''
    const solarWarningEn = targetKey === 'sun' ? ' Use certified solar filters; never view the Sun with naked eyes.' : ''
    const headZh = passLead > 0
      ? `${event.title} 将在 ${passLead} 分钟后发生（${exactZh}${region.regionSuffixZh}${altHintZh}${durationHintZh}）。`
      : `${event.title} 即将发生（${exactZh}${region.regionSuffixZh}${altHintZh}${durationHintZh}）。`
    const headEn = passLead > 0
      ? `${event.title} occurs in ${passLead} min (${exactEn}${region.regionSuffixEn}${altHintEn}${durationHintEn}). `
      : `${event.title} is occurring now (${exactEn}${region.regionSuffixEn}${altHintEn}${durationHintEn}). `
    const contentZh = `${headZh}${siteZh}轨道来源 ${sourceZh}，置信度${confZh}。${solarWarningZh}`
    const contentEn = `${headEn}${siteEn}Source ${sourceEn}, confidence ${confEn}.`
    return {
      fireAt: fireAt,
      leadMinutes: passLead,
      windowType: 'pass_countdown',
      timingTagZh: passLead > 0 ? `凌掩前 ${passLead} 分钟` : '凌掩发生时刻',
      timingTagEn: passLead > 0 ? `${passLead}m before transit` : 'At transit',
      summaryZh: passLead > 0
        ? `${formatRegionDateTime(fireAt, region.offsetMinutes, true)} 提醒（凌掩前 ${passLead} 分钟）`
        : `${formatRegionDateTime(fireAt, region.offsetMinutes, true)} 提醒（凌掩发生时刻）`,
      summaryEn: passLead > 0
        ? `Alert at ${formatRegionDateTime(fireAt, region.offsetMinutes, false)} (${passLead}m before transit)`
        : `Alert at ${formatRegionDateTime(fireAt, region.offsetMinutes, false)} (at transit)`,
      contentZh: contentZh,
      contentEn: contentEn + solarWarningEn,
      skippedByQuietHours: skipped
    }
  }

  // 1b. Satellite Passes — short countdown (default 10 min, user-configurable 0..60 min), obeys quiet hours strictly.
  if (event.kind === 'satellite-pass') {
    const rawFire = event.at - passLead * 60000
    const fireAt = Math.floor(rawFire / 60000) * 60000
    const wc = wallClockInOffset(fireAt, region.offsetMinutes)
    const skipped = dndEnabled && isQuietMinute(wc.hour * 60 + wc.minute, dndStart, dndEnd)
    const altHintZh = typeof event.satMaxAlt === 'number' && event.satMaxAlt > 0
      ? `（最高仰角约 ${Math.round(event.satMaxAlt)}°）` : ''
    const altHintEn = typeof event.satMaxAlt === 'number' && event.satMaxAlt > 0
      ? ` (max alt ~${Math.round(event.satMaxAlt)}°)` : ''
    const contentZh = passLead > 0
      ? `${event.title} 将在 ${passLead} 分钟后过境达最高点${altHintZh}，抬头追踪飞行轨迹${region.regionSuffixZh}。`
      : `${event.title} 即将达过境最高点${altHintZh}，抬头观测${region.regionSuffixZh}！`
    const contentEn = passLead > 0
      ? `${event.title} peaks in ${passLead} min${altHintEn}. Look up to track${region.regionSuffixEn}.`
      : `${event.title} is reaching pass peak now${altHintEn}${region.regionSuffixEn}.`
    return {
      fireAt: fireAt,
      leadMinutes: passLead,
      windowType: 'pass_countdown',
      timingTagZh: passLead > 0 ? `峰值前 ${passLead} 分钟` : '过境最高点',
      timingTagEn: passLead > 0 ? `${passLead}m before peak` : 'At pass peak',
      summaryZh: passLead > 0
        ? `${formatRegionDateTime(fireAt, region.offsetMinutes, true)} 提醒（峰值前 ${passLead} 分钟）`
        : `${formatRegionDateTime(fireAt, region.offsetMinutes, true)} 提醒（过境最高点）`,
      summaryEn: passLead > 0
        ? `Alert at ${formatRegionDateTime(fireAt, region.offsetMinutes, false)} (${passLead}m before peak)`
        : `Alert at ${formatRegionDateTime(fireAt, region.offsetMinutes, false)} (at peak)`,
      contentZh: contentZh,
      contentEn: contentEn,
      skippedByQuietHours: skipped
    }
  }

  let idealFireMs = event.at
  let windowType: ReminderTimingPlan['windowType'] = 'just_in_time'
  let timingTagZh = '临近发生前'
  let timingTagEn = 'Shortly before'

  const isEclipse = event.kind === 'solar-eclipse' || event.kind === 'lunar-eclipse' || event.kind === 'companion-eclipse'
  const isMeteor = event.kind === 'meteor-peak'
  const isMoon = event.kind === 'moon-phase' || event.kind === 'companion-phase'
  const isSolarTerm = event.kind === 'solar-term' || event.kind === 'planetary-season'
  const isPlanet = event.kind === 'planetary-event'

  if (timingMode === 'just_in_time') {
    idealFireMs = event.at - 60 * 60000
    windowType = 'just_in_time'
    timingTagZh = '事件前 1 小时'
    timingTagEn = '1 hour before'
  } else if (timingMode === 'day_before') {
    // Advance planning mode: evening (19:00) on the day before the event so observers can plan weather & gear.
    idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 19, 0, region.offsetMinutes) - 86400000
    windowType = 'day_before_preview'
    timingTagZh = '提前 1 天傍晚预告'
    timingTagEn = 'Day-before evening preview'
  } else {
    // 'smart' astronomical window mode: align notification time to when an observer actually needs to know!
    if (isEclipse) {
      // Eclipses need gear/filter/weather preparation -> 1 day before at 18:30 local; if < 18h away, 30 min before.
      const prevEvening = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 18, 30, region.offsetMinutes) - 86400000
      if (prevEvening >= nowMs + 60000) {
        idealFireMs = prevEvening
        windowType = 'day_before_preview'
        timingTagZh = '提前 1 天傍晚预告'
        timingTagEn = 'Day-before preview'
      } else {
        idealFireMs = event.at - 30 * 60000
        windowType = 'just_in_time'
        timingTagZh = '食相前 30 分钟'
        timingTagEn = '30m before eclipse'
      }
    } else if (isMeteor) {
      // Meteor peaks are observed overnight: if peak is before 19:00 -> notify the evening BEFORE at 19:00!
      // If peak is >= 19:00 -> notify same day at 18:30 (before peak and before dark).
      const eveningOfDay = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 19, 0, region.offsetMinutes)
      if (evClock.hour < 19) {
        idealFireMs = eveningOfDay - 86400000
        windowType = 'evening_before'
        timingTagZh = '极大前一晚入夜前'
        timingTagEn = 'Evening before peak'
      } else {
        idealFireMs = Math.min(epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 18, 30, region.offsetMinutes), event.at - 30 * 60000)
        windowType = 'sunset_window'
        timingTagZh = '极大当晚入夜前'
        timingTagEn = 'Peak evening'
      }
    } else if (isPlanet) {
      const sub = (event.subtype ?? '').toLowerCase()
      const dir = (event.direction ?? '').toLowerCase()
      if (sub === 'greatest-elongation' && dir === 'west') {
        // Best seen before sunrise -> MUST alert the evening BEFORE (20:00) so user sets a morning alarm!
        idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 20, 0, region.offsetMinutes) - 86400000
        windowType = 'evening_before'
        timingTagZh = '前一晚预告明晨观测'
        timingTagEn = 'Evening before pre-dawn window'
      } else if (sub === 'greatest-elongation' && dir === 'east') {
        // Best seen shortly after sunset -> alert at 17:30 if event is evening, else 09:00 morning preview of same day.
        if (evClock.hour >= 18) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 17, 30, region.offsetMinutes)
          windowType = 'sunset_window'
          timingTagZh = '当日日落前预告'
          timingTagEn = 'Before sunset'
        } else if (evClock.hour >= 9) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 9, 0, region.offsetMinutes)
          windowType = 'morning_node'
          timingTagZh = '当日早间预告傍晚观测'
          timingTagEn = 'Morning preview for sunset'
        } else {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 19, 0, region.offsetMinutes) - 86400000
          windowType = 'evening_before'
          timingTagZh = '前一晚预告次日观测'
          timingTagEn = 'Evening before'
        }
      } else if (sub === 'conjunction') {
        // Morning conjunctions (00:00-09:59) -> alert previous evening 20:00; daytime/evening -> before event.
        if (evClock.hour < 10) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 20, 0, region.offsetMinutes) - 86400000
          windowType = 'evening_before'
          timingTagZh = '前一晚预告明晨合相'
          timingTagEn = 'Evening before morning conjunction'
        } else if (evClock.hour >= 19) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 18, 30, region.offsetMinutes)
          windowType = 'sunset_window'
          timingTagZh = '当晚最佳观测前'
          timingTagEn = 'Before evening viewing'
        } else {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 9, 0, region.offsetMinutes)
          windowType = 'morning_node'
          timingTagZh = '当日早间合相预告'
          timingTagEn = 'Morning conjunction preview'
        }
      } else {
        // Opposition or other planetary milestones -> evening before if <18:00, else 18:30 same evening.
        if (evClock.hour >= 19) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 18, 30, region.offsetMinutes)
          windowType = 'sunset_window'
          timingTagZh = '入夜前最佳时机'
          timingTagEn = 'Before nightfall'
        } else if (evClock.hour >= 9) {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 9, 0, region.offsetMinutes)
          windowType = 'morning_node'
          timingTagZh = '当日早间预告今夜观测'
          timingTagEn = 'Morning preview for tonight'
        } else {
          idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 18, 30, region.offsetMinutes) - 86400000
          windowType = 'evening_before'
          timingTagZh = '前一晚预告'
          timingTagEn = 'Evening before'
        }
      }
    } else if (isMoon) {
      // Full moon / supermoon / new moon: guarantee fireAt <= eventAt so preview & OS schedule always match 100%.
      const isFull = event.phaseIndex === 2 || event.isSupermoon === true
      if (evClock.hour >= 18) {
        idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, isFull ? 17 : 18, isFull ? 30 : 0, region.offsetMinutes)
        windowType = 'sunset_window'
        timingTagZh = isFull ? '傍晚月升前预告' : '入夜暗空预告'
        timingTagEn = isFull ? 'Before moonrise' : 'Before dark'
      } else if (evClock.hour >= 9) {
        idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 9, 0, region.offsetMinutes)
        windowType = 'morning_node'
        timingTagZh = isFull ? '当日早间预告今晚赏月' : '当日早间月相预告'
        timingTagEn = isFull ? 'Morning full moon preview' : 'Morning moon phase preview'
      } else {
        idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, isFull ? 17 : 18, isFull ? 30 : 0, region.offsetMinutes) - 86400000
        windowType = 'evening_before'
        timingTagZh = isFull ? '前一晚傍晚预告' : '前一晚入夜预告'
        timingTagEn = 'Evening before'
      }
    } else if (isSolarTerm) {
      // Cultural / astronomical solar nodes: 09:00 on the day (or 30m before if the crossing happens before 09:00).
      const morningNode = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 9, 0, region.offsetMinutes)
      if (evClock.hour < 9) {
        idealFireMs = epochFromWallClockInOffset(evClock.year, evClock.month, evClock.day, 20, 0, region.offsetMinutes) - 86400000
        windowType = 'evening_before'
        timingTagZh = '交节前一晚预告'
        timingTagEn = 'Evening before solar node'
      } else {
        idealFireMs = morningNode
        windowType = 'morning_node'
        timingTagZh = '交节当日早间'
        timingTagEn = 'Morning of solar term'
      }
    } else {
      idealFireMs = event.at - 60 * 60000
      windowType = 'just_in_time'
      timingTagZh = '事件前 1 小时'
      timingTagEn = '1 hour before'
    }
  }

  let fireAt = clampFireTimeToFuture(idealFireMs, event.at, nowMs)
  let skippedByQuietHours = false
  if (dndEnabled && !dndSatelliteOnly) {
    const shifted = adjustOutOfQuietHours(fireAt, event.at, nowMs, region.offsetMinutes, dndStart, dndEnd)
    const swc = wallClockInOffset(shifted, region.offsetMinutes)
    if (isQuietMinute(swc.hour * 60 + swc.minute, dndStart, dndEnd)) {
      skippedByQuietHours = true
    } else if (shifted !== fireAt) {
      fireAt = shifted
      timingTagZh = '避开静默提前预告'
      timingTagEn = 'Shifted before quiet hours'
    }
  }

  const leadMinutes = Math.max(0, Math.round((event.at - fireAt) / 60000))
  const fireClock = wallClockInOffset(fireAt, region.offsetMinutes)
  const isPrevDay = fireClock.year !== evClock.year || fireClock.month !== evClock.month || fireClock.day !== evClock.day

  // Build time-consistent copy so "今晚" vs "明日" NEVER contradicts the actual notification date!
  let contentZh = ''
  let contentEn = ''
  if (isEclipse) {
    if (isPrevDay) {
      contentZh = `明日 ${evTimeStr} 将迎来${event.title}，建议提前检查观测器材与天气${region.regionSuffixZh}。`
      contentEn = `${event.title} occurs tomorrow at ${evTimeStr}. Prepare gear and check skies${region.regionSuffixEn}.`
    } else {
      contentZh = `今日 ${evTimeStr} 迎来${event.title}，打开星象仪查看各食相阶段与可见高度${region.regionSuffixZh}。`
      contentEn = `${event.title} occurs today at ${evTimeStr}. Open Sky Instrument for local phases${region.regionSuffixEn}.`
    }
  } else if (isMeteor) {
    const elong = typeof event.jd === 'number' ? moonElongationDegApprox(event.jd) : -1
    const urban = typeof options.bortleScale === 'number' && options.bortleScale >= 6
    let moonNoteZh = '选择开阔暗空处，打开星象仪定位辐射点'
    let moonNoteEn = 'Find an open dark horizon and locate the radiant in Sky Instrument'
    if (elong >= 0) {
      if (elong < 22 || elong >= 338) {
        moonNoteZh = urban ? '无月光干扰，远离城区灯火可捕捉更多暗流星' : '无月光干扰，暗空条件极佳，适合通宵守候'
        moonNoteEn = urban ? 'Moonless skies; head away from city glare for fainter meteors' : 'Moonless dark skies provide ideal viewing'
      } else if (elong < 95) {
        moonNoteZh = '月光仅影响上半夜，午夜月落后迎来暗空窗口'
        moonNoteEn = 'Moon sets before midnight, leaving dark late-night skies'
      } else if (elong >= 275) {
        moonNoteZh = '残月黎明前才升起，深夜核心时段几乎无月光干扰'
        moonNoteEn = 'Waning crescent stays down until pre-dawn for dark peak hours'
      } else {
        moonNoteZh = '月光较强，建议背向月亮重点守候明亮火流星'
        moonNoteEn = 'Bright moonlight; face away from the Moon to catch fireballs'
      }
    }
    const leadWordZh = isPrevDay && evClock.hour >= 9 ? '明日将迎来' : (evClock.hour < 9 ? '今夜至明晨迎来' : '今夜迎来')
    const leadWordEn = isPrevDay && evClock.hour >= 9 ? 'Tomorrow brings ' : 'Tonight brings '
    contentZh = `${leadWordZh}${event.title}（预计极大 ${evTimeStr}）：${moonNoteZh}${region.regionSuffixZh}。`
    contentEn = `${leadWordEn}${event.title} (est. peak ${evTimeStr}): ${moonNoteEn}${region.regionSuffixEn}.`
  } else if (isPlanet) {
    const pZh = planetZhLabel(event.primary ?? event.target)
    const pEn = event.primary ?? event.target ?? event.title
    const sub = (event.subtype ?? '').toLowerCase()
    if (sub === 'opposition' && pZh.length > 0) {
      contentZh = `${isPrevDay && evClock.hour >= 6 ? '明晚' : '今夜'} ${pZh} 冲日，整夜可见且亮度与视直径处全年高位${region.regionSuffixZh}！`
      contentEn = `${pEn} reaches opposition ${isPrevDay && evClock.hour >= 6 ? 'tomorrow night' : 'tonight'} — visible all night at peak brightness${region.regionSuffixEn}!`
    } else if (sub === 'greatest-elongation' && pZh.length > 0) {
      if (event.direction === 'west') {
        contentZh = `明晨日出前东方低空可寻觅 ${pZh}（西大距清晨最佳窗口），记得早起观测${region.regionSuffixZh}！`
        contentEn = `Look east before sunrise tomorrow for ${pEn} at greatest western elongation${region.regionSuffixEn}!`
      } else {
        contentZh = `${isPrevDay ? '明日' : '今日'}日落后西方低空可寻觅 ${pZh}（东大距傍晚最佳窗口）${region.regionSuffixZh}！`
        contentEn = `Look west shortly after sunset ${isPrevDay ? 'tomorrow' : 'tonight'} for ${pEn} at greatest eastern elongation${region.regionSuffixEn}!`
      }
    } else if (sub === 'conjunction' && event.secondary && event.secondary !== 'Sun' && pZh.length > 0) {
      const sZh = planetZhLabel(event.secondary)
      const sepText = typeof event.separationDegrees === 'number' && Number.isFinite(event.separationDegrees)
        ? `（约 ${event.separationDegrees.toFixed(1)}°）` : ''
      const timeWordZh = evClock.hour < 10 ? `明晨 ${evTimeStr}` : (isPrevDay ? `明晚 ${evTimeStr}` : `今晚 ${evTimeStr}`)
      const timeWordEn = evClock.hour < 10 ? `early tomorrow at ${evTimeStr}` : (isPrevDay ? `tomorrow night at ${evTimeStr}` : `tonight at ${evTimeStr}`)
      contentZh = `${pZh} 与 ${sZh} 近距离相合${sepText}，留意 ${timeWordZh} 前后同框观测${region.regionSuffixZh}。`
      contentEn = `${pEn} and ${event.secondary} are in conjunction — best viewed ${timeWordEn}${region.regionSuffixEn}.`
    } else {
      contentZh = `${event.title}（${formatRegionDateTime(event.at, region.offsetMinutes, true)}），打开星象仪查看观测高度与方位${region.regionSuffixZh}。`
      contentEn = `${event.title} (${formatRegionDateTime(event.at, region.offsetMinutes, false)}). Open Sky Instrument for altitude & azimuth${region.regionSuffixEn}.`
    }
  } else if (isMoon) {
    const dayWordZh = isPrevDay && evClock.hour >= 6 ? '明晚' : '今晚'
    const dayWordEn = isPrevDay && evClock.hour >= 6 ? 'Tomorrow night' : 'Tonight'
    if (event.isSupermoon === true) {
      contentZh = `${dayWordZh}迎来超级满月，日落后自东方升起（精确望时刻 ${evTimeStr}），抬头赏月${region.regionSuffixZh}！`
      contentEn = `${dayWordEn} brings a supermoon rising after sunset (full at ${evTimeStr})${region.regionSuffixEn}!`
    } else if (event.phaseIndex === 0) {
      contentZh = `${dayWordZh}迎来新月，整夜几乎无月光干扰，是观银河与深空天体的绝佳暗夜${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} is New Moon — dark, moonless skies ideal for the Milky Way and deep sky${region.regionSuffixEn}.`
    } else if (event.phaseIndex === 2) {
      const micromoon = typeof event.distanceKm === 'number' && Number.isFinite(event.distanceKm) &&
        event.distanceKm > 400000
      contentZh = micromoon
        ? `${dayWordZh}迎来微满月（月球临近远地点），日落后自东方升起（精确望时刻 ${evTimeStr}）${region.regionSuffixZh}。`
        : `${dayWordZh}迎来满月，日落后即可向东方地平线赏月（精确望时刻 ${evTimeStr}）${region.regionSuffixZh}。`
      contentEn = micromoon
        ? `${dayWordEn} brings a micromoon near apogee (full at ${evTimeStr}); watch it rise after sunset${region.regionSuffixEn}.`
        : `${dayWordEn} is Full Moon (exact at ${evTimeStr}); watch it rise after sunset${region.regionSuffixEn}.`
    } else {
      contentZh = `${dayWordZh}迎来${event.title}，月面晨昏线环形山立体清晰，适合举镜赏月${region.regionSuffixZh}。`
      contentEn = `${event.title} ${dayWordEn.toLowerCase()} — crisp lunar terminator craters ideal for binoculars${region.regionSuffixEn}.`
    }
  } else if (isSolarTerm) {
    const dayWordZh = isPrevDay ? '明日' : '今日'
    const dayWordEn = isPrevDay ? 'Tomorrow' : 'Today'
    if (event.phaseIndex === 5) {
      contentZh = `${dayWordZh} ${evTimeStr} 迎来${region.southern ? '二分点（南半球入秋）' : '春分（北半球入春）'}，全球昼夜几乎等长${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} at ${evTimeStr}: March equinox (${region.southern ? 'Southern autumn' : 'Northern spring'})${region.regionSuffixEn}.`
    } else if (event.phaseIndex === 11) {
      contentZh = `${dayWordZh} ${evTimeStr} 迎来${region.southern ? '至点（南半球入冬，最长暗夜）' : '夏至（北半球入夏）'}${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} at ${evTimeStr}: June solstice (${region.southern ? 'Southern winter' : 'Northern summer'})${region.regionSuffixEn}.`
    } else if (event.phaseIndex === 17) {
      contentZh = `${dayWordZh} ${evTimeStr} 迎来${region.southern ? '二分点（南半球入春）' : '秋分（北半球入秋）'}，全球昼夜几乎等长${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} at ${evTimeStr}: September equinox (${region.southern ? 'Southern spring' : 'Northern autumn'})${region.regionSuffixEn}.`
    } else if (event.phaseIndex === 23) {
      contentZh = `${dayWordZh} ${evTimeStr} 迎来${region.southern ? '至点（南半球入夏）' : '冬至（北半球入冬，最长暗夜）'}${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} at ${evTimeStr}: December solstice (${region.southern ? 'Southern summer' : 'Northern winter'})${region.regionSuffixEn}.`
    } else {
      contentZh = `${dayWordZh} ${evTimeStr} 步入${event.title}节气，打开星象仪查看当季星空${region.regionSuffixZh}。`
      contentEn = `${dayWordEn} at ${evTimeStr}: ${event.title}. Explore tonight's seasonal sky${region.regionSuffixEn}.`
    }
  } else {
    contentZh = `${event.title}（${formatRegionDateTime(event.at, region.offsetMinutes, true)}），轻触打开星象仪直达观测视角${region.regionSuffixZh}。`
    contentEn = `${event.title} (${formatRegionDateTime(event.at, region.offsetMinutes, false)}). Tap to preview in Sky Instrument${region.regionSuffixEn}.`
  }

  return {
    fireAt: fireAt,
    leadMinutes: leadMinutes,
    windowType: windowType,
    timingTagZh: timingTagZh,
    timingTagEn: timingTagEn,
    summaryZh: `${formatRegionDateTime(fireAt, region.offsetMinutes, true)} 提醒（${timingTagZh}）`,
    summaryEn: `Alert ${formatRegionDateTime(fireAt, region.offsetMinutes, false)} (${timingTagEn})`,
    contentZh: contentZh,
    contentEn: contentEn,
    skippedByQuietHours: skippedByQuietHours
  }
}
