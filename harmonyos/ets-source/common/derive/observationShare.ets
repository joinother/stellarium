// 观测记录分享纯函数：按目标聚合重复条目、分享卡行、紧凑二维码与二维码导入文档。
// 不 import store/UI/桥；时间显示优先使用 C++ 按观测地时区算好的 localTime。

import { ObservationLogEntry, ObservingTargetRecord } from '../types/StellariumTypes'
import { parseDegreesValue, parseHoursValue } from './coords'
import {
  decodeBase64UrlUtf8,
  encodeBase64UrlUtf8,
  OBSERVING_SHARE_LINK_BASE,
  utf8Length
} from './observingExport'

export const OBSERVATION_SHARE_QR_BYTE_BUDGET = 700
export const OBSERVATION_SHARE_MAX_ROWS = 5

// 分享卡底部行（由观测记录页与卡片共用）。
export interface ObservingShareRow {
  key: string
  displayName: string
  metaText: string
  timeText: string
  simulated: boolean
}

export interface ObservationShareGroup {
  key: string
  type: string
  designation: string
  englishName: string
  displayName: string
  objtype: string
  catalogId: string
  magnitude: string
  constellation: string
  raHours: number
  decDegrees: number
  latest: ObservationLogEntry
  count: number
}

export interface ObservationShareLabels {
  simulatedSuffix: string
  loggedSuffix: string
  summary: (targets: number, entries: number) => string
  count: (count: number) => string
  typeLabel: (entry: ObservationLogEntry) => string
  locationName: (entry: ObservationLogEntry) => string
  magnitude: (value: string) => string
  moreRows: (count: number) => string
}

export interface ObservationShareView {
  hero: ObservationShareGroup
  heroDisplayName: string
  heroDatetimeText: string
  heroMetaText: string
  summaryText: string
  locationLine: string
  rows: ObservingShareRow[]
  overflowText: string
}

export interface ObservationShareQrResult {
  content: string
  included: number
  total: number
  truncated: boolean
}

function observationSharePad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString()
}

export function observationShareGroupKey(type: string, designation: string): string {
  return type.trim().toLowerCase() + '|' + designation.trim().toLowerCase()
}

function entryJd(entry: ObservationLogEntry): number {
  return entry.jd > 0 ? entry.jd : entry.observedJd
}

function entryDesignation(entry: ObservationLogEntry): string {
  if (entry.designation.trim().length > 0) return entry.designation
  return entry.name.trim().length > 0 ? entry.name : entry.nameI18n
}

function entryDisplayName(entry: ObservationLogEntry): string {
  if (entry.nameI18n.trim().length > 0) return entry.nameI18n
  if (entry.name.trim().length > 0) return entry.name
  return entryDesignation(entry)
}

function isSimulated(entry: ObservationLogEntry): boolean {
  return entry.timeMode === 'simulated'
}

function isCustomType(type: string): boolean {
  const normalized = type.trim().toLowerCase()
  return normalized === 'customobject' || normalized === 'custom'
}

// 按 type|designation 聚合；同一目标保留最近一次条目并累计观测次数。
export function groupObservationEntries(entries: ObservationLogEntry[]): ObservationShareGroup[] {
  const groups: ObservationShareGroup[] = []
  const indexOf: Map<string, number> = new Map<string, number>()
  for (const entry of entries) {
    if (entryDesignation(entry).length === 0) continue
    const key = observationShareGroupKey(entry.type, entryDesignation(entry))
    const existingIndex = indexOf.get(key)
    const displayName = entryDisplayName(entry)
    if (existingIndex === undefined) {
      indexOf.set(key, groups.length)
      groups.push({
        key: key,
        type: entry.type,
        designation: entryDesignation(entry),
        englishName: entry.name,
        displayName: displayName,
        objtype: entry.objtype,
        catalogId: entry.type.toLowerCase() === 'nebula' ? entryDesignation(entry) : '',
        magnitude: entry.magnitude,
        constellation: entry.constellation,
        raHours: parseHoursValue(entry.ra),
        decDegrees: parseDegreesValue(entry.dec),
        latest: entry,
        count: 1
      })
      continue
    }
    const group = groups[existingIndex]
    group.count += 1
    if (entryJd(entry) >= entryJd(group.latest)) {
      group.latest = entry
      group.englishName = entry.name
      group.displayName = displayName
      group.objtype = entry.objtype
      group.magnitude = entry.magnitude
      group.constellation = entry.constellation
      group.raHours = parseHoursValue(entry.ra)
      group.decDegrees = parseDegreesValue(entry.dec)
      if (isCustomType(entry.type) || entry.designation.length > 0) group.designation = entryDesignation(entry)
    }
  }
  groups.sort((a: ObservationShareGroup, b: ObservationShareGroup) => {
    const aJd = entryJd(a.latest)
    const bJd = entryJd(b.latest)
    if (aJd !== bJd) return aJd > bJd ? -1 : 1
    return a.key < b.key ? -1 : (a.key > b.key ? 1 : 0)
  })
  return groups
}

// 分享图/二维码的主目标：用户选择的组排到第一位，其余保持最近观测优先。
export function orderObservationShareGroups(groups: ObservationShareGroup[],
  heroKey: string): ObservationShareGroup[] {
  if (heroKey.length === 0 || groups.length < 2) return groups
  let heroIndex = -1
  for (let i = 0; i < groups.length; i++) {
    if (groups[i].key === heroKey) {
      heroIndex = i
      break
    }
  }
  if (heroIndex <= 0) return groups
  const ordered: ObservationShareGroup[] = [groups[heroIndex]]
  for (let i = 0; i < groups.length; i++) {
    if (i !== heroIndex) ordered.push(groups[i])
  }
  return ordered
}

// UTC JD → 显式 UTC 文本；localTime 缺失时至少不把设备时区冒充观测地时间。
export function observationShareTimeText(entry: ObservationLogEntry): string {
  if (entry.localTime.trim().length > 0) return entry.localTime.trim()
  const jd = entryJd(entry)
  if (!Number.isFinite(jd) || jd <= 0) return ''
  const date = new Date((jd - 2440587.5) * 86400000)
  return date.getUTCFullYear().toString() + '-' + observationSharePad2(date.getUTCMonth() + 1) + '-' +
    observationSharePad2(date.getUTCDate()) + ' ' + observationSharePad2(date.getUTCHours()) + ':' +
    observationSharePad2(date.getUTCMinutes()) + ' UTC'
}

function locationField(fields: string[], index: number): string {
  return index < fields.length ? fields[index].trim() : ''
}

// 位置行的纬度/经度字段形如 N32.06 / E118.78。
function parseLocationCoordinate(text: string, positive: string, negative: string): number {
  if (text.length === 0) return NaN
  const head = text.substring(0, 1).toUpperCase()
  if (head === positive || head === negative) {
    const value = Number(text.substring(1))
    if (!Number.isFinite(value)) return NaN
    return head === negative ? -value : value
  }
  const tail = text.substring(text.length - 1).toUpperCase()
  if (tail === positive || tail === negative) {
    const value = Number(text.substring(0, text.length - 1))
    if (!Number.isFinite(value)) return NaN
    return tail === negative ? -value : value
  }
  const value = Number(text)
  return Number.isFinite(value) ? value : NaN
}

export function observationShareLocationLine(entry: ObservationLogEntry, displayName: string = ''): string {
  const fields = entry.location.split('\t')
  const name = displayName.trim().length > 0
    ? displayName.trim()
    : (entry.locationName.trim().length > 0 ? entry.locationName.trim() : locationField(fields, 0))
  const parts: string[] = []
  if (name.length > 0) parts.push(name)
  if (entry.planet.trim().length > 0 && entry.planet.trim().toLowerCase() !== 'earth') {
    parts.push(entry.planet.trim())
  }
  const latitude = parseLocationCoordinate(locationField(fields, 5), 'N', 'S')
  const longitude = parseLocationCoordinate(locationField(fields, 6), 'E', 'W')
  if (Number.isFinite(latitude) && Number.isFinite(longitude)) {
    parts.push((latitude >= 0 ? 'N' : 'S') + Math.abs(latitude).toFixed(2) + '° ' +
      (longitude >= 0 ? 'E' : 'W') + Math.abs(longitude).toFixed(2) + '°')
  }
  return parts.length > 0 ? '📍 ' + parts.join(' · ') : ''
}

export function buildObservationShareView(entries: ObservationLogEntry[],
  labels: ObservationShareLabels, heroKey: string = ''): ObservationShareView | null {
  const groups = orderObservationShareGroups(groupObservationEntries(entries), heroKey)
  if (groups.length === 0) return null
  const hero = groups[0]
  const heroEntry = hero.latest
  const heroMeta: string[] = []
  const heroType = labels.typeLabel(heroEntry)
  if (heroType.length > 0) heroMeta.push(heroType)
  if (heroEntry.magnitude.trim().length > 0) heroMeta.push(labels.magnitude(heroEntry.magnitude))
  if (heroEntry.constellation.trim().length > 0) heroMeta.push(heroEntry.constellation)
  if (hero.count > 1) heroMeta.push(labels.count(hero.count))

  const rows: ObservingShareRow[] = []
  const others = groups.slice(1, 1 + OBSERVATION_SHARE_MAX_ROWS)
  for (const group of others) {
    const rowMeta: string[] = []
    const type = labels.typeLabel(group.latest)
    if (type.length > 0) rowMeta.push(type)
    if (group.magnitude.trim().length > 0) rowMeta.push(labels.magnitude(group.magnitude))
    if (group.count > 1) rowMeta.push(labels.count(group.count))
    rows.push({
      key: group.key,
      displayName: group.displayName,
      metaText: rowMeta.join(' · '),
      timeText: observationShareTimeText(group.latest),
      simulated: isSimulated(group.latest)
    })
  }

  return {
    hero: hero,
    heroDisplayName: hero.displayName,
    heroDatetimeText: observationShareTimeText(heroEntry) + ' ' +
      (isSimulated(heroEntry) ? labels.simulatedSuffix : labels.loggedSuffix),
    heroMetaText: heroMeta.join(' · '),
    summaryText: labels.summary(groups.length, entries.length),
    locationLine: observationShareLocationLine(heroEntry, labels.locationName(heroEntry)),
    rows: rows,
    overflowText: groups.length > 1 + OBSERVATION_SHARE_MAX_ROWS
      ? labels.moreRows(groups.length - 1 - OBSERVATION_SHARE_MAX_ROWS)
      : ''
  }
}

// 主目标转换为旧分享管线使用的记录形状；时间显示仍由 ObservationShareView 提供。
export function observationShareRecord(group: ObservationShareGroup): ObservingTargetRecord {
  const entry = group.latest
  const jd = entryJd(entry)
  const fields = entry.location.split('\t')
  const latitude = parseLocationCoordinate(locationField(fields, 5), 'N', 'S')
  const longitude = parseLocationCoordinate(locationField(fields, 6), 'E', 'W')
  const magnitude = Number(entry.magnitude)
  return {
    key: group.key,
    englishName: entry.name,
    displayName: group.displayName,
    custom: isCustomType(entry.type),
    designation: group.designation,
    catalogId: group.catalogId,
    objectType: group.type,
    objectTypeI18n: group.objtype,
    magnitude: Number.isFinite(magnitude) ? magnitude : -999,
    constellation: group.constellation,
    raHours: group.raHours,
    decDegrees: group.decDegrees,
    // 只有自定义目标才走手动坐标；普通记录必须让 native 按名称解析目标，
    // 才能得到行星/深空的真实角直径并做放大取景，而不是 20° 点目标截帧。
    hasManualCoords: isCustomType(entry.type),
    coordSource: '',
    observedAt: jd > 0 ? Math.round((jd - 2440587.5) * 86400000) : -1,
    observedAtOffsetMinutes: -1,
    observedTimeZone: entry.timeZone,
    observedJd: jd,
    observedTimeMode: entry.timeMode,
    hasObservedLocation: entry.location.trim().length > 0,
    observedLatitude: Number.isFinite(latitude) ? latitude : 0,
    observedLongitude: Number.isFinite(longitude) ? longitude : 0,
    observedAltitude: 0,
    observedLocationName: entry.locationName,
    observedPlanet: entry.planet,
    notes: entry.notes,
    addedAt: 0,
    heroImagePath: ''
  }
}

function qrItem(group: ObservationShareGroup): Record<string, Object> {
  const item: Record<string, Object> = {}
  item['k'] = group.key
  if (group.displayName.length > 0 && group.displayName !== group.designation) {
    item['n'] = group.displayName
  }
  const jd = entryJd(group.latest)
  if (jd > 0) item['t'] = Math.round((jd - 2440587.5) * 86400)
  if (isSimulated(group.latest)) item['s'] = 1
  if (isCustomType(group.type) && Number.isFinite(group.raHours) && Number.isFinite(group.decDegrees)) {
    item['r'] = group.latest.ra
    item['d'] = group.latest.dec
  }
  return item
}

function qrContent(listName: string, items: Object[]): string {
  const payload: Record<string, Object> = {}
  payload['v'] = 2
  if (listName.trim().length > 0) payload['n'] = listName.trim()
  payload['o'] = items
  return OBSERVING_SHARE_LINK_BASE + '?d=' + encodeBase64UrlUtf8(JSON.stringify(payload))
}

// v2 紧凑 App Linking：每目标只带最新一次观测时间（epoch 秒）与模拟标记。
export function buildObservationQrContent(entries: ObservationLogEntry[], listName: string,
  byteBudget: number = OBSERVATION_SHARE_QR_BYTE_BUDGET, heroKey: string = ''): ObservationShareQrResult {
  const groups = orderObservationShareGroups(groupObservationEntries(entries), heroKey)
  if (groups.length === 0) return { content: qrContent(listName, []), included: 0, total: 0, truncated: false }
  let included = groups.length
  let content = qrContent(listName, groups.map((group: ObservationShareGroup) => qrItem(group)))
  while (utf8Length(content) > byteBudget && included > 0) {
    included -= 1
    content = qrContent(listName,
      groups.slice(0, included).map((group: ObservationShareGroup) => qrItem(group)))
  }
  return { content: content, included: included, total: groups.length, truncated: included < groups.length }
}

function observationShareQueryParam(uri: string, name: string): string {
  const query = uri.indexOf('?')
  if (query < 0) return ''
  const parts = uri.substring(query + 1).split('&')
  const prefix = name + '='
  for (const part of parts) {
    if (!part.startsWith(prefix)) continue
    return part.substring(prefix.length)
  }
  return ''
}

function observationShareRawString(object: Record<string, Object>, key: string): string {
  const value = object[key]
  return typeof value === 'string' ? value : ''
}

function observationShareRawNumber(object: Record<string, Object>, key: string): number {
  const value = object[key]
  return typeof value === 'number' ? value : NaN
}

function shareDocument(listName: string, objects: Record<string, Object>[], listId: string): string {
  const list: Record<string, Object> = {}
  list['name'] = listName
  list['description'] = ''
  list['sorting'] = 'name'
  list['objects'] = objects
  const lists: Record<string, Object> = {}
  lists[listId] = list
  const root: Record<string, Object> = {}
  root['observingLists'] = lists
  root['defaultListOlud'] = listId
  return JSON.stringify(root)
}

// 把 v2 二维码转换为 `.sol` 文档，交给 C++ 导入为观测记录；非 v2 返回 null。
export function observationShareQrDocument(uri: string, defaultListName: string,
  listId: string = 'shared-observations'): string | null {
  const encoded = observationShareQueryParam(uri, 'd')
  if (encoded.length === 0) return null
  const decoded = decodeBase64UrlUtf8(encoded)
  if (decoded === null) return null
  let parsed: Object
  try {
    parsed = JSON.parse(decoded) as Object
  } catch (_e) {
    return null
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return null
  const payload = parsed as Record<string, Object>
  if (observationShareRawNumber(payload, 'v') !== 2) return null
  const rawItems = payload['o']
  if (!Array.isArray(rawItems)) return null
  const objects: Record<string, Object>[] = []
  for (const item of rawItems as Object[]) {
    if (item === null || typeof item !== 'object' || Array.isArray(item)) continue
    const raw = item as Record<string, Object>
    const key = observationShareRawString(raw, 'k')
    const split = key.indexOf('|')
    if (split <= 0 || split >= key.length - 1) continue
    const type = key.substring(0, split)
    const canonicalType = type === 'customobject'
      ? 'CustomObject'
      : type.substring(0, 1).toUpperCase() + type.substring(1)
    const designation = key.substring(split + 1)
    const displayName = observationShareRawString(raw, 'n')
    const object: Record<string, Object> = {}
    object['designation'] = designation
    object['name'] = displayName.length > 0 ? displayName : designation
    object['nameI18n'] = displayName
    object['type'] = canonicalType
    const epochSeconds = observationShareRawNumber(raw, 't')
    if (Number.isFinite(epochSeconds) && epochSeconds > 0) {
      object['jd'] = epochSeconds / 86400 + 2440587.5
    }
    const ra = observationShareRawString(raw, 'r')
    const dec = observationShareRawString(raw, 'd')
    if (ra.length > 0) object['ra'] = ra
    if (dec.length > 0) object['dec'] = dec
    if (observationShareRawNumber(raw, 's') === 1) {
      const ohos: Record<string, Object> = {}
      ohos['timeMode'] = 'simulated'
      object['ohos'] = ohos
    }
    objects.push(object)
  }
  if (objects.length === 0) return null
  const listName = observationShareRawString(payload, 'n').length > 0
    ? observationShareRawString(payload, 'n') : defaultListName
  return shareDocument(listName, objects, listId)
}
