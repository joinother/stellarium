// 观测列表记录的时间格式化与分组纯函数。
// observedAt 是 epoch ms，observedAtOffsetMinutes 是记录时的本地时区偏移（东正，如 +480）；
// 旧记录为 -1 时回退当前设备偏移。显示始终按记录时区的「墙上时间」计算，
// 不依赖 Date 的本地时区格式化，避免跨时区/改设备时区后时间跳变。

import { ObservingTargetRecord } from '../types/StellariumTypes'

// 记录整体复制（store 所有写入都换新数组/新对象，保证 @ObjectLink 刷新）。
export function cloneObservingRecord(record: ObservingTargetRecord): ObservingTargetRecord {
  return {
    key: record.key,
    englishName: record.englishName,
    displayName: record.displayName,
    custom: record.custom,
    designation: record.designation,
    catalogId: record.catalogId,
    objectType: record.objectType,
    objectTypeI18n: record.objectTypeI18n,
    magnitude: record.magnitude,
    constellation: record.constellation,
    raHours: record.raHours,
    decDegrees: record.decDegrees,
    hasManualCoords: record.hasManualCoords,
    coordSource: record.coordSource,
    observedAt: record.observedAt,
    observedAtOffsetMinutes: record.observedAtOffsetMinutes,
    observedTimeZone: record.observedTimeZone,
    observedJd: record.observedJd,
    observedTimeMode: record.observedTimeMode,
    hasObservedLocation: record.hasObservedLocation,
    observedLatitude: record.observedLatitude,
    observedLongitude: record.observedLongitude,
    observedAltitude: record.observedAltitude,
    observedLocationName: record.observedLocationName,
    observedPlanet: record.observedPlanet,
    notes: record.notes,
    addedAt: record.addedAt,
    heroImagePath: record.heroImagePath
  }
}

function twoDigits(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString()
}

function recordedOffsetMinutes(observedAt: number, offsetMinutes: number): number {
  return offsetMinutes >= 0 ? offsetMinutes : -new Date(observedAt).getTimezoneOffset()
}

interface ObservedWallClock {
  year: number
  month: number
  day: number
  hour: number
  minute: number
}

function observedWallClock(observedAt: number, offsetMinutes: number): ObservedWallClock {
  const shifted = new Date(observedAt + recordedOffsetMinutes(observedAt, offsetMinutes) * 60000)
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth() + 1,
    day: shifted.getUTCDate(),
    hour: shifted.getUTCHours(),
    minute: shifted.getUTCMinutes()
  }
}

function currentWallClock(offsetMinutes: number): ObservedWallClock {
  const shifted = new Date(Date.now() + offsetMinutes * 60000)
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth() + 1,
    day: shifted.getUTCDate(),
    hour: shifted.getUTCHours(),
    minute: shifted.getUTCMinutes()
  }
}

function clockText(clock: ObservedWallClock): string {
  return twoDigits(clock.hour) + ':' + twoDigits(clock.minute)
}

function monthDay(clock: ObservedWallClock): string {
  return twoDigits(clock.month) + '-' + twoDigits(clock.day)
}

// 面板行内时间：同一自然日只显示 HH:mm；同年显示 MM-dd HH:mm；跨年带年份。
export function formatObservedTime(observedAt: number, offsetMinutes: number): string {
  if (observedAt < 0) return ''
  const offset = recordedOffsetMinutes(observedAt, offsetMinutes)
  const clock = observedWallClock(observedAt, offset)
  const now = currentWallClock(offset)
  if (clock.year === now.year && clock.month === now.month && clock.day === now.day) {
    return clockText(clock)
  }
  const day = monthDay(clock) + ' ' + clockText(clock)
  return clock.year === now.year ? day : clock.year.toString() + '-' + day
}

// 分享图 / 复制列表专用：始终带日期，避免脱离会话语境后只剩 HH:mm。
export function formatObservedTimeForShare(observedAt: number, offsetMinutes: number): string {
  if (observedAt < 0) return ''
  const offset = recordedOffsetMinutes(observedAt, offsetMinutes)
  const clock = observedWallClock(observedAt, offset)
  const now = currentWallClock(offset)
  const day = monthDay(clock) + ' ' + clockText(clock)
  return clock.year === now.year ? day : clock.year.toString() + '-' + day
}

// 分享图主目标时间（T3）：完整年月日 + 时刻。
export function formatObservedFullDateTime(observedAt: number, offsetMinutes: number): string {
  if (observedAt < 0) return ''
  const clock = observedWallClock(observedAt, recordedOffsetMinutes(observedAt, offsetMinutes))
  return clock.year.toString() + '年' + clock.month.toString() + '月' + clock.day.toString() + '日 ' + clockText(clock)
}

export function isRecordObserved(record: ObservingTargetRecord): boolean {
  return record.observedAt >= 0
}

// 模拟记录：核心 getIsTimeNow() 为假时写入；时间显示用 observedJd。
export function isSimulatedObserved(record: ObservingTargetRecord): boolean {
  return record.observedTimeMode === 'simulated' && record.observedJd > 0
}

// 回到观测状态的模拟时刻：优先 observedJd；旧实时记录用 observedAt 换算。
// 模拟记录没有 observedJd 时返回 -1（不能用真实标记时间冒充模拟时刻）。
export function observedStateJd(record: ObservingTargetRecord): number {
  if (record.observedJd > 0) return record.observedJd
  if (record.observedAt >= 0 && record.observedTimeMode !== 'simulated') {
    return record.observedAt / 86400000 + 2440587.5
  }
  return -1
}

// 导入完整记录后用于跳转的最新观测记录（必须带观测地点）。
export function latestObservedRecordWithLocation(records: ObservingTargetRecord[]): ObservingTargetRecord | null {
  let latest: ObservingTargetRecord | null = null
  for (const record of records) {
    if (!isRecordObserved(record) || !record.hasObservedLocation) continue
    if (latest === null || observedEffectiveEpoch(record) > observedEffectiveEpoch(latest)) latest = record
  }
  return latest
}

// 仅导入观测目标：清空记录态（时间/地点/备注/配图），保留目标定义与手动坐标。
export function stripObservedRecordState(record: ObservingTargetRecord): ObservingTargetRecord {
  const copy = cloneObservingRecord(record)
  copy.observedAt = -1
  copy.observedAtOffsetMinutes = -1
  copy.observedTimeZone = ''
  copy.observedJd = -1
  copy.observedTimeMode = 'live'
  copy.hasObservedLocation = false
  copy.observedLatitude = 0
  copy.observedLongitude = 0
  copy.observedAltitude = 0
  copy.observedLocationName = ''
  copy.observedPlanet = ''
  copy.notes = ''
  copy.heroImagePath = ''
  return copy
}

export function observedEffectiveEpoch(record: ObservingTargetRecord): number {
  if (isSimulatedObserved(record)) {
    return (record.observedJd - 2440587.5) * 86400000
  }
  return record.observedAt
}

export function formatObservedRecordTime(record: ObservingTargetRecord): string {
  return formatObservedTime(observedEffectiveEpoch(record), record.observedAtOffsetMinutes)
}

export function formatObservedRecordTimeForShare(record: ObservingTargetRecord): string {
  return formatObservedTimeForShare(observedEffectiveEpoch(record), record.observedAtOffsetMinutes)
}

export function formatObservedRecordFullDateTime(record: ObservingTargetRecord): string {
  return formatObservedFullDateTime(observedEffectiveEpoch(record), record.observedAtOffsetMinutes)
}

// 未观测组保持添加序；已观测组按显示时间升序（模拟记录用 observedJd 换算的
// 时间，实时记录用 observedAt；同时刻用 key 兜底，保证稳定）。
export function observedRecordsSorted(records: ObservingTargetRecord[]): ObservingTargetRecord[] {
  const observed = records.filter((record: ObservingTargetRecord) => isRecordObserved(record))
  return observed.sort((a: ObservingTargetRecord, b: ObservingTargetRecord) => {
    const aEpoch = observedEffectiveEpoch(a)
    const bEpoch = observedEffectiveEpoch(b)
    if (aEpoch !== bEpoch) return aEpoch - bEpoch
    return a.key < b.key ? -1 : (a.key > b.key ? 1 : 0)
  })
}

export function unobservedRecords(records: ObservingTargetRecord[]): ObservingTargetRecord[] {
  return records.filter((record: ObservingTargetRecord) => !isRecordObserved(record))
}

// 分享卡选主目标：已观测记录按有效时间升序；heroKey 命中则优先，否则取最早。
// 分享卡行序、自动主目标与 QR 内容共用这一入口，避免宿主再按真实 observedAt 排序。
export interface ObservingShareSelection {
  observed: ObservingTargetRecord[]
  hero: ObservingTargetRecord | null
}

export function selectObservingShareTargets(records: ObservingTargetRecord[],
  heroKey: string): ObservingShareSelection {
  const observed = observedRecordsSorted(records)
  let hero: ObservingTargetRecord | null = observed.length > 0 ? observed[0] : null
  if (heroKey.length > 0) {
    for (const record of observed) {
      if (record.key === heroKey) {
        hero = record
        break
      }
    }
  }
  return { observed: observed, hero: hero }
}

// 导出/复制顺序：未观测（添加序）在前，已观测按记录时间升序。
export function orderedObservingRecords(records: ObservingTargetRecord[]): ObservingTargetRecord[] {
  return unobservedRecords(records).concat(observedRecordsSorted(records))
}

// 记录显示名：显示名快照优先，空则回退 WUT 本地化名/英文名/key。
export function resolveObservingDisplayName(record: ObservingTargetRecord, fallbackOf: (name: string) => string): string {
  if (record.displayName.trim().length > 0) return record.displayName
  const lookup = record.englishName.length > 0 ? record.englishName : record.key
  const fallback = fallbackOf(lookup)
  if (fallback.length > 0 && fallback !== lookup) return fallback
  return lookup.length > 0 ? lookup : record.key
}

// `.id()` 动态锚点后缀：非 [A-Za-z0-9_-] 清洗为 _，再追加列表索引防止碰撞
//（如 `M 31` 与 `M-31` 都清洗为 `M_31`）。
export function observingAnchorSuffix(key: string, index: number): string {
  return key.replace(/[^A-Za-z0-9_-]/g, '_') + '-' + index.toString()
}

export function observingAnchorId(prefix: string, key: string, index: number): string {
  return prefix + observingAnchorSuffix(key, index)
}

// 分享主图的行星艺术图资源名（`calendar_*_detail` 预渲染星球图，含深空底与行星环）。
// 行星贴图是等距圆柱投影，直接全出血会被裁成一条云带；优先用艺术图。空串 = 无专用图。
export function observingHeroPlanetArtName(englishName: string, displayName: string): string {
  const text = (englishName + ' ' + displayName).toLowerCase()
  if (text.includes('mercury') || text.includes('水星')) return 'calendar_mercury_detail'
  if (text.includes('venus') || text.includes('金星')) return 'calendar_venus_detail'
  if (text.includes('mars') || text.includes('火星')) return 'calendar_mars_detail'
  if (text.includes('jupiter') || text.includes('木星')) return 'calendar_planet_detail'
  if (text.includes('saturn') || text.includes('土星')) return 'calendar_saturn_detail'
  if (text.includes('uranus') || text.includes('天王星')) return 'calendar_uranus_detail'
  if (text.includes('neptune') || text.includes('海王星')) return 'calendar_neptune_detail'
  if (text.includes('moon') || text.includes('月球') || text.includes('月亮')) return 'calendar_moon_2_detail'
  return ''
}
