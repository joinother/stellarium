// 观测记录 JSON 导出/导入与复制列表文本（OBSERVING-LIST-RECORD-SHARE.md §8.2–§8.4）。
// 纯函数：不 import 桥、store、文件系统或 UI。桌面兼容块严格对齐
// src/gui/ObsListDialog.cpp（FILE_VERSION = "2.1"、sorting 为空、creation date/last edit）。

import { ObservingTargetRecord, ObservingLocationSnapshot } from '../types/StellariumTypes'
import { observingRecordFromRaw } from './skycult'
import { formatObservedTimeForShare, orderedObservingRecords } from './observing'
import {
  decDegreesToDms, isValidDecDegrees, isValidRaHours, parseDegreesValue, parseHoursValue, raHoursToHms
} from './coords'

export const OBSERVING_EXPORT_FORMAT = 'stellarium-ohos-observing-log'
export const OBSERVING_EXPORT_VERSION = 2
export const OBSERVING_DESKTOP_VERSION = '2.1'
export const OBSERVING_DESKTOP_LIST_ID = 'ohos-observing'
export const OBSERVING_SHARE_LINK_BASE = 'https://skyinstrument.cn/obs'
export const OBSERVING_SHARE_SCHEME_BASE = 'skyinstrument://obs'

export interface ObservingImportResult {
  ok: boolean
  error: string
  records: ObservingTargetRecord[]
  heroKey: string
  skipped: number
  // 文件含我们的 records 块时才支持“完整观测记录”导入；桌面/QR 只能导入目标。
  hasRecordsBlock: boolean
}

function exportPadTwo(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString()
}

function exportDate(now: Date): string {
  return now.getFullYear().toString() + '-' + exportPadTwo(now.getMonth() + 1) + '-' + exportPadTwo(now.getDate())
}

function exportIsoWithOffset(now: Date): string {
  const offset = -now.getTimezoneOffset()
  const sign = offset >= 0 ? '+' : '-'
  const absolute = Math.abs(offset)
  return exportDate(now) + 'T' + exportPadTwo(now.getHours()) + ':' + exportPadTwo(now.getMinutes()) + ':' +
    exportPadTwo(now.getSeconds()) + sign + exportPadTwo(Math.floor(absolute / 60)) + ':' + exportPadTwo(absolute % 60)
}

function exportDesktopTimestamp(now: Date): string {
  return exportDate(now) + ' ' + exportPadTwo(now.getHours()) + ':' + exportPadTwo(now.getMinutes()) + ':' + exportPadTwo(now.getSeconds())
}

export function observingExportFileName(now: Date): string {
  return 'observing-log-' + now.getFullYear().toString() + exportPadTwo(now.getMonth() + 1) + exportPadTwo(now.getDate()) +
    '-' + exportPadTwo(now.getHours()) + exportPadTwo(now.getMinutes()) + '.json'
}

// 可移植记录：保留所有导出字段，沙箱路径一律置空。
function portableRecord(record: ObservingTargetRecord): Record<string, Object> {
  const raw: Record<string, Object> = {}
  raw['key'] = record.key
  raw['englishName'] = record.englishName
  raw['displayName'] = record.displayName
  raw['custom'] = record.custom
  raw['designation'] = record.designation
  raw['catalogId'] = record.catalogId
  raw['objectType'] = record.objectType
  raw['objectTypeI18n'] = record.objectTypeI18n
  raw['magnitude'] = record.magnitude
  raw['constellation'] = record.constellation
  raw['raHours'] = record.raHours
  raw['decDegrees'] = record.decDegrees
  raw['hasManualCoords'] = record.hasManualCoords
  raw['coordSource'] = record.coordSource
  raw['observedAt'] = record.observedAt
  raw['observedAtOffsetMinutes'] = record.observedAtOffsetMinutes
  raw['observedTimeZone'] = record.observedTimeZone
  raw['observedJd'] = record.observedJd
  raw['observedTimeMode'] = record.observedTimeMode
  raw['hasObservedLocation'] = record.hasObservedLocation
  raw['observedLatitude'] = record.observedLatitude
  raw['observedLongitude'] = record.observedLongitude
  raw['observedAltitude'] = record.observedAltitude
  raw['observedLocationName'] = record.observedLocationName
  raw['observedPlanet'] = record.observedPlanet
  raw['notes'] = record.notes
  raw['addedAt'] = record.addedAt
  raw['heroImagePath'] = ''
  return raw
}

function desktopObject(record: ObservingTargetRecord): Record<string, Object> {
  const coordinateOverride = record.custom || record.hasManualCoords
  const objectJson: Record<string, Object> = {}
  objectJson['name'] = record.englishName.length > 0 ? record.englishName : record.displayName
  objectJson['nameI18n'] = record.displayName
  objectJson['designation'] = coordinateOverride
    ? record.displayName
    : (record.catalogId.length > 0 ? record.catalogId
      : (record.englishName.length > 0 ? record.englishName : record.displayName))
  objectJson['type'] = coordinateOverride ? 'CustomObject' : record.objectType
  objectJson['objtype'] = coordinateOverride ? '' : record.objectTypeI18n
  objectJson['ra'] = coordinateOverride ? raHoursToHms(record.raHours) : ''
  objectJson['dec'] = coordinateOverride ? decDegreesToDms(record.decDegrees) : ''
  objectJson['magnitude'] = record.magnitude !== -999 ? record.magnitude.toString() : ''
  objectJson['constellation'] = record.constellation
  objectJson['isVisibleMarker'] = false
  return objectJson
}

function locationJson(location: ObservingLocationSnapshot): Record<string, Object> {
  const raw: Record<string, Object> = {}
  raw['source'] = location.source
  raw['name'] = location.name
  raw['countyName'] = location.countyName
  raw['latitude'] = location.latitude
  raw['longitude'] = location.longitude
  raw['altitude'] = location.altitude
  raw['planet'] = location.planet
  return raw
}

// §8.2 导出文件：完整记录块 + 桌面兼容块。
export function buildObservingExportJson(records: ObservingTargetRecord[], heroKey: string,
  location: ObservingLocationSnapshot, now: Date, listNamePrefix: string = '观测记录'): string {
  const ordered = orderedObservingRecords(records)
  const objects: Record<string, Object>[] = ordered.map((record: ObservingTargetRecord) => desktopObject(record))
  const desktopList: Record<string, Object> = {}
  desktopList['name'] = listNamePrefix + ' ' + exportDate(now)
  desktopList['description'] = 'Exported from Stellarium for HarmonyOS'
  desktopList['sorting'] = ''
  desktopList['creation date'] = exportDesktopTimestamp(now)
  desktopList['last edit'] = exportDesktopTimestamp(now)
  desktopList['objects'] = objects
  const observingLists: Record<string, Object> = {}
  observingLists[OBSERVING_DESKTOP_LIST_ID] = desktopList
  const compatible: Record<string, Object> = {}
  compatible['shortName'] = 'Observing list for Stellarium'
  compatible['version'] = OBSERVING_DESKTOP_VERSION
  compatible['defaultListOlud'] = OBSERVING_DESKTOP_LIST_ID
  compatible['observingLists'] = observingLists
  const payload: Record<string, Object> = {}
  payload['format'] = OBSERVING_EXPORT_FORMAT
  payload['formatVersion'] = OBSERVING_EXPORT_VERSION
  payload['exportedAt'] = exportIsoWithOffset(now)
  payload['heroKey'] = heroKey
  payload['location'] = locationJson(location)
  payload['records'] = ordered.map((record: ObservingTargetRecord) => portableRecord(record))
  payload['stellariumCompatible'] = compatible
  return JSON.stringify(payload, null, 2)
}

function latitudeLabel(latitude: number): string {
  const direction = latitude >= 0 ? 'N' : 'S'
  return direction + Math.abs(latitude).toFixed(2) + '°'
}

function longitudeLabel(longitude: number): string {
  const direction = longitude >= 0 ? 'E' : 'W'
  return direction + Math.abs(longitude).toFixed(2) + '°'
}

// §8.4 复制列表纯文本；displayNameOf 供宿主持有 WUT 本地化名回退。
export function buildObservingCopyText(records: ObservingTargetRecord[], location: ObservingLocationSnapshot,
  now: Date, unobservedLabel: string, displayNameOf: (record: ObservingTargetRecord) => string,
  title: string = 'Stellarium 观测记录', locationLabel: string = '地点', unknownLocation: string = '未知地点'): string {
  const lines: string[] = []
  lines.push(title + ' · ' + exportDate(now))
  const locationName = location.name.length > 0 ? location.name : unknownLocation
  lines.push(locationLabel + '：' + locationName + ' (' + latitudeLabel(location.latitude) + ' ' +
    longitudeLabel(location.longitude) + ')')
  const ordered = orderedObservingRecords(records)
  for (const record of ordered) {
    const name = displayNameOf(record)
    if (record.observedAt >= 0) {
      lines.push(name + ' — ' + formatObservedTimeForShare(record.observedAt, record.observedAtOffsetMinutes))
    } else {
      lines.push(name + ' — ' + unobservedLabel)
    }
  }
  return lines.join('\n')
}

function rawString(raw: Record<string, Object>, key: string): string {
  const value = raw[key]
  return typeof value === 'string' ? value.trim() : ''
}

function rawObject(raw: Record<string, Object>, key: string): Record<string, Object> | null {
  const value = raw[key]
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) return null
  return value as Record<string, Object>
}

// 桌面兼容块 / 纯桌面 .sol/.ol/.json 的对象 → 本地记录。
function importDesktopObjects(list: Record<string, Object>): ObservingImportResult {
  const result: ObservingImportResult = { ok: true, error: '', records: [], heroKey: '', skipped: 0, hasRecordsBlock: false }
  const rawObjects = list['objects']
  if (!Array.isArray(rawObjects)) return result
  let sequence = 0
  for (const item of rawObjects as Object[]) {
    if (item === null || typeof item !== 'object') {
      result.skipped += 1
      continue
    }
    const objectJson = item as Record<string, Object>
    const designation = rawString(objectJson, 'designation')
    const name = rawString(objectJson, 'name')
    const nameI18n = rawString(objectJson, 'nameI18n')
    const type = rawString(objectJson, 'type')
    const objtype = rawString(objectJson, 'objtype')
    const raText = rawString(objectJson, 'ra')
    const decText = rawString(objectJson, 'dec')
    const magnitudeText = rawString(objectJson, 'magnitude')
    const constellation = rawString(objectJson, 'constellation')
    const magnitude = magnitudeText.length > 0 && Number.isFinite(Number(magnitudeText)) ? Number(magnitudeText) : -999
    const coordinateOverride = type === 'CustomObject' || (raText.length > 0 && decText.length > 0)
    if (coordinateOverride) {
      const raHours = parseHoursValue(raText)
      const decDegrees = parseDegreesValue(decText)
      if (!isValidRaHours(raHours) || !isValidDecDegrees(decDegrees)) {
        result.skipped += 1
        continue
      }
      const displayName = nameI18n.length > 0 ? nameI18n : (name.length > 0 ? name : designation)
      if (displayName.length === 0) {
        result.skipped += 1
        continue
      }
      sequence += 1
      const record: ObservingTargetRecord = {
        key: 'custom:' + Date.now().toString(36) + sequence.toString(36),
        englishName: '',
        displayName: displayName,
        custom: true,
        designation: designation.length > 0 ? designation : displayName,
        catalogId: '',
        objectType: 'custom',
        objectTypeI18n: '',
        magnitude: magnitude,
        constellation: constellation,
        raHours: raHours,
        decDegrees: decDegrees,
        hasManualCoords: true,
        coordSource: 'j2000',
        observedAt: -1,
        observedAtOffsetMinutes: -1,
        observedTimeZone: '',
        observedJd: -1,
        observedTimeMode: 'live',
        hasObservedLocation: false,
        observedLatitude: 0,
        observedLongitude: 0,
        observedAltitude: 0,
        observedLocationName: '',
        observedPlanet: '',
        notes: '',
        addedAt: Date.now(),
        heroImagePath: ''
      }
      result.records.push(record)
      continue
    }
    if (designation.length === 0) {
      result.skipped += 1
      continue
    }
    const record: ObservingTargetRecord = {
      key: designation,
      englishName: designation,
      displayName: nameI18n.length > 0 ? nameI18n : name,
      custom: false,
      designation: designation,
      catalogId: '',
      objectType: type,
      objectTypeI18n: objtype,
      magnitude: magnitude,
      constellation: constellation,
      raHours: 0,
      decDegrees: 0,
      hasManualCoords: false,
      coordSource: 'none',
      observedAt: -1,
      observedAtOffsetMinutes: -1,
      observedTimeZone: '',
      observedJd: -1,
      observedTimeMode: 'live',
      hasObservedLocation: false,
      observedLatitude: 0,
      observedLongitude: 0,
      observedAltitude: 0,
      observedLocationName: '',
      observedPlanet: '',
      notes: '',
      addedAt: Date.now(),
      heroImagePath: ''
    }
    result.records.push(record)
  }
  return result
}

function firstDesktopList(container: Record<string, Object>): Record<string, Object> | null {
  const observingLists = rawObject(container, 'observingLists')
  if (observingLists === null) return null
  const defaultId = rawString(container, 'defaultListOlud')
  if (defaultId.length > 0) {
    const preferred = rawObject(observingLists, defaultId)
    if (preferred !== null) return preferred
  }
  for (const key of Object.keys(observingLists)) {
    const list = rawObject(observingLists, key)
    if (list !== null) return list
  }
  return null
}

// §8.3 导入：⓪ 统一 App Linking 分享链接（https://skyinstrument.cn/obs?d=... 或 skyinstrument://obs?d=...）；
// ① 我们的 format → records；② stellariumCompatible → 逆映射；
// ③ 顶层 observingLists（桌面 .sol/.ol/.json）→ 逆映射；④ 其余报错。
export function parseObservingImportText(text: string): ObservingImportResult {
  const empty: ObservingImportResult = { ok: false, error: 'unrecognized', records: [], heroKey: '', skipped: 0, hasRecordsBlock: false }
  const trimmed = text.trim()
  if (isObservingShareLink(trimmed)) {
    return parseObservingShareLink(trimmed)
  }
  let parsed: Object
  try {
    parsed = JSON.parse(trimmed) as Object
  } catch (e) {
    return empty
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return empty
  const payload = parsed as Record<string, Object>
  const format = rawString(payload, 'format')
  if (format === OBSERVING_EXPORT_FORMAT) {
    const versionRaw = payload['formatVersion']
    const version = typeof versionRaw === 'number' ? versionRaw : OBSERVING_EXPORT_VERSION
    if (version > OBSERVING_EXPORT_VERSION) {
      return { ok: false, error: 'newer_version', records: [], heroKey: '', skipped: 0, hasRecordsBlock: false }
    }
    const rawRecords = payload['records']
    const result: ObservingImportResult = { ok: true, error: '', records: [], heroKey: '', skipped: 0, hasRecordsBlock: true }
    if (Array.isArray(rawRecords)) {
      for (const item of rawRecords as Object[]) {
        if (item === null || typeof item !== 'object') {
          result.skipped += 1
          continue
        }
        const record = observingRecordFromRaw(item as Record<string, Object>)
        if (record === null) {
          result.skipped += 1
          continue
        }
        // 导入不信任本机沙箱路径；配图必须在导入后重新选择。
        record.heroImagePath = ''
        result.records.push(record)
      }
    }
    result.heroKey = rawString(payload, 'heroKey')
    result.ok = true
    return result
  }
  const compatible = rawObject(payload, 'stellariumCompatible')
  if (compatible !== null) {
    const list = firstDesktopList(compatible)
    if (list !== null) return importDesktopObjects(list)
  }
  if (rawObject(payload, 'observingLists') !== null) {
    const list = firstDesktopList(payload)
    if (list !== null) return importDesktopObjects(list)
  }
  return empty
}

// 合并策略：同 key 时本地已观测保留本地时间戳，notes/heroImagePath 本地非空优先。
export function mergeImportedRecords(local: ObservingTargetRecord[],
  imported: ObservingTargetRecord[]): ObservingTargetRecord[] {
  const next = local.slice()
  for (const incoming of imported) {
    const index = next.findIndex((record: ObservingTargetRecord) => record.key === incoming.key)
    if (index < 0) {
      next.push(incoming)
      continue
    }
    const base = next[index]
    const merged: ObservingTargetRecord = {
      key: base.key,
      englishName: base.englishName.length > 0 ? base.englishName : incoming.englishName,
      displayName: base.displayName.length > 0 ? base.displayName : incoming.displayName,
      custom: base.custom,
      designation: base.designation.length > 0 ? base.designation : incoming.designation,
      catalogId: base.catalogId.length > 0 ? base.catalogId : incoming.catalogId,
      objectType: base.objectType.length > 0 ? base.objectType : incoming.objectType,
      objectTypeI18n: base.objectTypeI18n.length > 0 ? base.objectTypeI18n : incoming.objectTypeI18n,
      magnitude: base.magnitude !== -999 ? base.magnitude : incoming.magnitude,
      constellation: base.constellation.length > 0 ? base.constellation : incoming.constellation,
      raHours: base.hasManualCoords ? base.raHours : incoming.raHours,
      decDegrees: base.hasManualCoords ? base.decDegrees : incoming.decDegrees,
      hasManualCoords: base.hasManualCoords || incoming.hasManualCoords,
      coordSource: base.hasManualCoords ? base.coordSource : incoming.coordSource,
      observedAt: base.observedAt >= 0 ? base.observedAt : incoming.observedAt,
      observedAtOffsetMinutes: base.observedAt >= 0 ? base.observedAtOffsetMinutes : incoming.observedAtOffsetMinutes,
      observedTimeZone: base.observedAt >= 0 ? base.observedTimeZone : incoming.observedTimeZone,
      observedJd: base.observedAt >= 0 ? base.observedJd : incoming.observedJd,
      observedTimeMode: base.observedAt >= 0 ? base.observedTimeMode : incoming.observedTimeMode,
      hasObservedLocation: base.observedAt >= 0 ? base.hasObservedLocation : incoming.hasObservedLocation,
      observedLatitude: base.observedAt >= 0 ? base.observedLatitude : incoming.observedLatitude,
      observedLongitude: base.observedAt >= 0 ? base.observedLongitude : incoming.observedLongitude,
      observedAltitude: base.observedAt >= 0 ? base.observedAltitude : incoming.observedAltitude,
      observedLocationName: base.observedAt >= 0 ? base.observedLocationName : incoming.observedLocationName,
      observedPlanet: base.observedAt >= 0 ? base.observedPlanet : incoming.observedPlanet,
      notes: base.notes.length > 0 ? base.notes : incoming.notes,
      addedAt: base.addedAt > 0 ? base.addedAt : incoming.addedAt,
      heroImagePath: base.heroImagePath
    }
    next[index] = merged
  }
  return next
}

// ---- 二维码（§8.8）----

export interface ObservingQrResult {
  content: string
  included: number
  total: number
  truncated: boolean
}

export const QR_MAX_CUSTOM_TARGETS = 3
export const QR_BYTE_BUDGET = 700

// UTF-8 字节数（QR 容量按字节，不按 UTF-16 字符；不依赖平台 TextEncoder，便于纯函数测试）。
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

const B64URL_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'

function utf8ToBytes(text: string): number[] {
  const bytes: number[] = []
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i)
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const low = text.charCodeAt(i + 1)
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (low - 0xDC00) + 0x10000
        i += 1
      }
    }
    if (code < 0x80) {
      bytes.push(code)
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F))
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    } else {
      bytes.push(
        0xF0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F),
        0x80 | (code & 0x3F)
      )
    }
  }
  return bytes
}

function bytesToUtf8(bytes: number[]): string {
  let out = ''
  let i = 0
  while (i < bytes.length) {
    const b0 = bytes[i]
    if (b0 < 0x80) {
      out += String.fromCharCode(b0)
      i += 1
    } else if ((b0 & 0xE0) === 0xC0 && i + 1 < bytes.length) {
      const cp = ((b0 & 0x1F) << 6) | (bytes[i + 1] & 0x3F)
      out += String.fromCharCode(cp)
      i += 2
    } else if ((b0 & 0xF0) === 0xE0 && i + 2 < bytes.length) {
      const cp = ((b0 & 0x0F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F)
      out += String.fromCharCode(cp)
      i += 3
    } else if ((b0 & 0xF8) === 0xF0 && i + 3 < bytes.length) {
      const cp = ((b0 & 0x07) << 18) | ((bytes[i + 1] & 0x3F) << 12) | ((bytes[i + 2] & 0x3F) << 6) | (bytes[i + 3] & 0x3F)
      const adj = cp - 0x10000
      out += String.fromCharCode(0xD800 + (adj >> 10), 0xDC00 + (adj & 0x3FF))
      i += 4
    } else {
      i += 1
    }
  }
  return out
}

export function encodeBase64UrlUtf8(text: string): string {
  const bytes = utf8ToBytes(text)
  let out = ''
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i]
    const has1 = i + 1 < bytes.length
    const has2 = i + 2 < bytes.length
    const b1 = has1 ? bytes[i + 1] : 0
    const b2 = has2 ? bytes[i + 2] : 0
    const triple = (b0 << 16) | (b1 << 8) | b2
    out += B64URL_ALPHABET[(triple >> 18) & 0x3F]
    out += B64URL_ALPHABET[(triple >> 12) & 0x3F]
    if (has1) out += B64URL_ALPHABET[(triple >> 6) & 0x3F]
    if (has2) out += B64URL_ALPHABET[triple & 0x3F]
  }
  return out
}

export function decodeBase64UrlUtf8(encoded: string): string | null {
  const clean = encoded.trim().replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
  if (clean.length === 0 || clean.length % 4 === 1) return null
  const bytes: number[] = []
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = B64URL_ALPHABET.indexOf(clean[i])
    const c1 = i + 1 < clean.length ? B64URL_ALPHABET.indexOf(clean[i + 1]) : -1
    const c2 = i + 2 < clean.length ? B64URL_ALPHABET.indexOf(clean[i + 2]) : -2
    const c3 = i + 3 < clean.length ? B64URL_ALPHABET.indexOf(clean[i + 3]) : -2
    if (c0 < 0 || c1 < 0 || c2 === -1 || c3 === -1) return null
    const triple = (c0 << 18) | (c1 << 12) | ((c2 >= 0 ? c2 : 0) << 6) | (c3 >= 0 ? c3 : 0)
    bytes.push((triple >> 16) & 0xFF)
    if (c2 >= 0) bytes.push((triple >> 8) & 0xFF)
    if (c3 >= 0) bytes.push(triple & 0xFF)
  }
  return bytesToUtf8(bytes)
}

export function isObservingShareLink(raw: string): boolean {
  const lower = raw.trim().toLowerCase()
  return lower.startsWith('https://skyinstrument.cn/obs') ||
    lower.startsWith('http://skyinstrument.cn/obs') ||
    lower.startsWith('skyinstrument://obs')
}

function extractQueryParam(uri: string, key: string): string {
  const qIndex = uri.indexOf('?')
  if (qIndex < 0) return ''
  let query = uri.substring(qIndex + 1)
  const hashIndex = query.indexOf('#')
  if (hashIndex >= 0) query = query.substring(0, hashIndex)
  const parts = query.split('&')
  const prefix = key + '='
  for (const part of parts) {
    if (part.startsWith(prefix)) {
      const value = part.substring(prefix.length)
      try {
        return decodeURIComponent(value)
      } catch (_e) {
        return value
      }
    }
  }
  return ''
}

function parseObservingShareLink(uri: string): ObservingImportResult {
  const empty: ObservingImportResult = { ok: false, error: 'unrecognized', records: [], heroKey: '', skipped: 0, hasRecordsBlock: false }
  const encoded = extractQueryParam(uri, 'd')
  if (encoded.length === 0) return empty
  const decoded = decodeBase64UrlUtf8(encoded)
  if (decoded === null) return empty
  let parsed: Object
  try {
    parsed = JSON.parse(decoded) as Object
  } catch (_e) {
    return empty
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return empty
  const payload = parsed as Record<string, Object>
  const versionRaw = payload['v']
  const version = typeof versionRaw === 'number' ? versionRaw : 1
  if (version > 1) {
    return { ok: false, error: 'newer_version', records: [], heroKey: '', skipped: 0, hasRecordsBlock: false }
  }
  const rawItems = payload['o']
  if (!Array.isArray(rawItems)) return empty
  const desktopObjects: Record<string, Object>[] = []
  for (const item of rawItems as Object[]) {
    if (typeof item === 'string') {
      const desig = item.trim()
      if (desig.length === 0) continue
      const obj: Record<string, Object> = {}
      obj['designation'] = desig
      desktopObjects.push(obj)
    } else if (item !== null && typeof item === 'object' && !Array.isArray(item)) {
      const rawObj = item as Record<string, Object>
      const name = rawString(rawObj, 'n')
      if (name.length === 0) continue
      const obj: Record<string, Object> = {}
      obj['designation'] = name
      obj['name'] = name
      obj['type'] = 'CustomObject'
      obj['ra'] = rawString(rawObj, 'r')
      obj['dec'] = rawString(rawObj, 'd')
      desktopObjects.push(obj)
    }
  }
  const syntheticList: Record<string, Object> = {}
  syntheticList['objects'] = desktopObjects
  return importDesktopObjects(syntheticList)
}

// 已知目标只有在没有手动坐标时才写最小 designation；记录过实际坐标的已知目标
// 必须按自定义对象带 ra/dec，否则导入时会按目录号重新解析，丢掉用户记录值。
function qrNeedsCustomObject(record: ObservingTargetRecord): boolean {
  return record.custom || record.hasManualCoords
}

function qrCompactItem(record: ObservingTargetRecord): Object {
  if (!qrNeedsCustomObject(record)) {
    return record.catalogId.length > 0 ? record.catalogId
      : (record.englishName.length > 0 ? record.englishName : record.displayName)
  }
  const obj: Record<string, Object> = {}
  obj['n'] = record.displayName.length > 0 ? record.displayName : record.key
  obj['r'] = raHoursToHms(record.raHours)
  obj['d'] = decDegreesToDms(record.decDegrees)
  return obj
}

function qrLinkPayload(listName: string, items: Object[]): string {
  const payload: Record<string, Object> = {}
  payload['v'] = 1
  if (listName.length > 0) payload['n'] = listName
  payload['o'] = items
  return OBSERVING_SHARE_LINK_BASE + '?d=' + encodeBase64UrlUtf8(JSON.stringify(payload))
}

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

function encodeObservingLinkRecords(ordered: ObservingTargetRecord[], heroKey: string,
  listName: string, maxCustom: number, byteBudget: number): ObservingQrResult {
  const total = ordered.length
  if (total === 0) {
    return { content: qrLinkPayload(listName, []), included: 0, total: 0, truncated: false }
  }
  let hero = ordered[0]
  for (const record of ordered) {
    if (record.key === heroKey) {
      hero = record
      break
    }
  }
  const heroIsCustom = qrNeedsCustomObject(hero)
  const customLimit = Math.max(1, maxCustom)
  const customRecords: ObservingTargetRecord[] = []
  if (heroIsCustom) customRecords.push(hero)
  for (const record of ordered) {
    if (!qrNeedsCustomObject(record) || record.key === hero.key) continue
    if (customRecords.length >= customLimit) break
    customRecords.push(record)
  }
  const knownRecords: ObservingTargetRecord[] = []
  if (!heroIsCustom) knownRecords.push(hero)
  for (const record of ordered) {
    if (qrNeedsCustomObject(record) || record.key === hero.key) continue
    knownRecords.push(record)
  }
  const heroItem: Object = qrCompactItem(hero)
  const otherCustom: Object[] = []
  for (let index = heroIsCustom ? 1 : 0; index < customRecords.length; index++) {
    otherCustom.push(qrCompactItem(customRecords[index]))
  }
  const otherKnown: Object[] = []
  for (const record of knownRecords) {
    if (record.key === hero.key) continue
    otherKnown.push(qrCompactItem(record))
  }
  let customCount = otherCustom.length
  let knownCount = otherKnown.length
  const assemble = (): string => {
    const items: Object[] = [heroItem]
    for (let index = 0; index < customCount; index++) items.push(otherCustom[index])
    for (let index = 0; index < knownCount; index++) items.push(otherKnown[index])
    return qrLinkPayload(listName, items)
  }
  let content = assemble()
  while (utf8Length(content) > byteBudget && knownCount > 0) {
    knownCount -= 1
    content = assemble()
  }
  while (utf8Length(content) > byteBudget && customCount > 0) {
    customCount -= 1
    content = assemble()
  }
  // 兜底：hero 自身的名称/坐标已超预算时，退化为空目标合法 App Linking，保证单码仍可扫码并引导下载/打开。
  if (utf8Length(content) > byteBudget) {
    return { content: qrLinkPayload(listName, []), included: 0, total: total, truncated: true }
  }
  const included = 1 + customCount + knownCount
  return { content: content, included: included, total: total, truncated: included < total }
}

// 统一 App Linking 单码内容（https://skyinstrument.cn/obs?d=<base64url>）：
// - 已装星象仪：系统扫码/App 内扫码一步直达导入观测列表（零云端存储，离线可扫）。
// - 未装星象仪：直达应用市场下载，并通过延迟链接带回本次观测列表；非鸿蒙设备打开网页预览并可导出桌面版 JSON。
// 优先级：hero → 其余自定义（≤QR_MAX_CUSTOM_TARGETS，含 hero 自定义）→ 其余已知（观测时间升序）。
export function buildObservingQrContent(records: ObservingTargetRecord[], heroKey: string,
  listName: string, maxCustom: number = QR_MAX_CUSTOM_TARGETS,
  byteBudget: number = QR_BYTE_BUDGET): ObservingQrResult {
  const observed = orderedObservingRecords(records).filter((record: ObservingTargetRecord) => record.observedAt >= 0)
  return encodeObservingLinkRecords(observed, heroKey, listName, maxCustom, byteBudget)
}

// 系统链接卡片 / 碰一碰 / 隔空传送负载：包含全部观测列表目标（已观测优先，未观测计划目标也支持分享）。
export function buildObservingShareLinkPayload(
  records: ObservingTargetRecord[],
  heroKey: string,
  listName: string,
  displayNameOf: (record: ObservingTargetRecord) => string,
  formatSingleTitle: (firstName: string) => string,
  formatMultiTitle: (firstName: string, count: number) => string,
  descriptionPrefix: string,
  maxCustom: number = 8,
  byteBudget: number = 1400
): ObservingShareLinkPayload | null {
  if (records.length === 0) return null
  const allOrdered = orderedObservingRecords(records)
  const observed = allOrdered.filter((record: ObservingTargetRecord) => record.observedAt >= 0)
  const planned = allOrdered.filter((record: ObservingTargetRecord) => record.observedAt < 0)
  const combined: ObservingTargetRecord[] = []
  for (const r of observed) combined.push(r)
  for (const r of planned) combined.push(r)
  const encoded = encodeObservingLinkRecords(combined, heroKey, listName, maxCustom, byteBudget)
  if (encoded.included === 0) return null
  let lead = combined[0]
  for (const r of combined) {
    if (r.key === heroKey) {
      lead = r
      break
    }
  }
  const leadName = displayNameOf(lead)
  const title = encoded.included === 1
    ? formatSingleTitle(leadName)
    : formatMultiTitle(leadName, encoded.included)
  const previewNames: string[] = []
  previewNames.push(leadName)
  for (const r of combined) {
    if (previewNames.length >= 4) break
    if (r.key === lead.key) continue
    const name = displayNameOf(r)
    if (name.length > 0) previewNames.push(name)
  }
  const namesJoined = previewNames.join(' · ')
  const description = descriptionPrefix.length > 0 ? `${descriptionPrefix} · ${namesJoined}` : namesJoined
  return {
    url: encoded.content,
    title: title,
    description: description,
    included: encoded.included,
    total: encoded.total,
    truncated: encoded.truncated,
    kind: 'list',
    leadName: leadName
  }
}

// 单个天体分享负载（https://skyinstrument.cn/obs?d=<base64url({"v":1,"m":"obj","n":...,"t":...,"o":[query],"j"?:jd})>）：
// 复用同一 /obs 路径，保证 AGC 单条直达规则即可同时覆盖观测列表与天体定位分享。
// 仅在发送端处于模拟时间时携带 j（儒略日，保留 5 位小数约 0.86 秒精度）；实时星空省略 j。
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
  const title = formatTitle(shownName, typeText)
  const descSegments: string[] = []
  if (descriptionPrefix.length > 0) descSegments.push(descriptionPrefix)
  if (typeText.length > 0) descSegments.push(typeText)
  for (const part of metaParts) {
    const trimmed = part.trim()
    if (trimmed.length > 0) descSegments.push(trimmed)
  }
  return {
    url: url,
    title: title,
    description: descSegments.join(' · '),
    included: 1,
    total: 1,
    truncated: false,
    kind: 'object',
    leadName: shownName
  }
}

// 识别单个天体定位分享链接（m === 'obj'）；普通观测列表分享返回 null。
export function parseObservingFocusLink(uri: string): ObservingFocusLinkTarget | null {
  if (!isObservingShareLink(uri)) return null
  const encoded = extractQueryParam(uri, 'd')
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
