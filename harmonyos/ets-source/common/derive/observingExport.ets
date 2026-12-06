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

export interface ObservingImportResult {
  ok: boolean
  error: string
  records: ObservingTargetRecord[]
  heroKey: string
  skipped: number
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
  const result: ObservingImportResult = { ok: true, error: '', records: [], heroKey: '', skipped: 0 }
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

// §8.3 导入：① 我们的 format → records；② stellariumCompatible → 逆映射；
// ③ 顶层 observingLists（桌面 .sol/.ol/.json）→ 逆映射；④ 其余报错。
export function parseObservingImportText(text: string): ObservingImportResult {
  const empty: ObservingImportResult = { ok: false, error: 'unrecognized', records: [], heroKey: '', skipped: 0 }
  let parsed: Object
  try {
    parsed = JSON.parse(text) as Object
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
      return { ok: false, error: 'newer_version', records: [], heroKey: '', skipped: 0 }
    }
    const rawRecords = payload['records']
    const result: ObservingImportResult = { ok: true, error: '', records: [], heroKey: '', skipped: 0 }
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

// 已知目标只有在没有手动坐标时才写最小 designation；记录过实际坐标的已知目标
// 必须按 CustomObject 带 ra/dec，否则桌面会按目录号重新解析，丢掉用户记录值。
function qrNeedsCustomObject(record: ObservingTargetRecord): boolean {
  return record.custom || record.hasManualCoords
}

function qrKnownObject(record: ObservingTargetRecord): Record<string, Object> {
  if (record.hasManualCoords) return qrCustomObject(record)
  const objectJson: Record<string, Object> = {}
  objectJson['designation'] = record.catalogId.length > 0 ? record.catalogId
    : (record.englishName.length > 0 ? record.englishName : record.displayName)
  return objectJson
}

function qrCustomObject(record: ObservingTargetRecord): Record<string, Object> {
  const objectJson: Record<string, Object> = {}
  objectJson['designation'] = record.displayName.length > 0 ? record.displayName : record.key
  objectJson['name'] = objectJson['designation']
  objectJson['type'] = 'CustomObject'
  objectJson['ra'] = raHoursToHms(record.raHours)
  objectJson['dec'] = decDegreesToDms(record.decDegrees)
  return objectJson
}

function qrPayload(listName: string, objects: Record<string, Object>[]): string {
  const list: Record<string, Object> = {}
  list['name'] = listName
  list['sorting'] = ''
  list['objects'] = objects
  const observingLists: Record<string, Object> = {}
  observingLists[OBSERVING_DESKTOP_LIST_ID] = list
  const payload: Record<string, Object> = {}
  payload['shortName'] = 'Observing list for Stellarium'
  payload['version'] = OBSERVING_DESKTOP_VERSION
  payload['defaultListOlud'] = OBSERVING_DESKTOP_LIST_ID
  payload['observingLists'] = observingLists
  return JSON.stringify(payload)
}

// 精简 QR 内容：对象级截断，永不切断 JSON 字符串。
// 优先级：hero → 其余自定义（≤QR_MAX_CUSTOM_TARGETS，含 hero 自定义）→ 其余已知（观测时间升序）。
// 超预算先从尾部丢已知目标，再丢非 hero 自定义目标。
export function buildObservingQrContent(records: ObservingTargetRecord[], heroKey: string,
  listName: string, maxCustom: number = QR_MAX_CUSTOM_TARGETS,
  byteBudget: number = QR_BYTE_BUDGET): ObservingQrResult {
  const observed = orderedObservingRecords(records).filter((record: ObservingTargetRecord) => record.observedAt >= 0)
  const total = observed.length
  if (total === 0) {
    return { content: qrPayload(listName, []), included: 0, total: 0, truncated: false }
  }
  let hero = observed[0]
  for (const record of observed) {
    if (record.key === heroKey) {
      hero = record
      break
    }
  }
  const heroIsCustom = qrNeedsCustomObject(hero)
  const customLimit = Math.max(1, maxCustom)
  const customRecords: ObservingTargetRecord[] = []
  if (heroIsCustom) customRecords.push(hero)
  for (const record of observed) {
    if (!qrNeedsCustomObject(record) || record.key === hero.key) continue
    if (customRecords.length >= customLimit) break
    customRecords.push(record)
  }
  const knownRecords: ObservingTargetRecord[] = []
  if (!heroIsCustom) knownRecords.push(hero)
  for (const record of observed) {
    if (qrNeedsCustomObject(record) || record.key === hero.key) continue
    knownRecords.push(record)
  }
  const heroObject: Record<string, Object> = heroIsCustom ? qrCustomObject(hero) : qrKnownObject(hero)
  const otherCustom: Record<string, Object>[] = []
  for (let index = heroIsCustom ? 1 : 0; index < customRecords.length; index++) {
    otherCustom.push(qrCustomObject(customRecords[index]))
  }
  const otherKnown: Record<string, Object>[] = []
  for (const record of knownRecords) {
    if (record.key === hero.key) continue
    otherKnown.push(qrKnownObject(record))
  }
  let customCount = otherCustom.length
  let knownCount = otherKnown.length
  const assemble = (): string => {
    const objects: Record<string, Object>[] = [heroObject]
    for (let index = 0; index < customCount; index++) objects.push(otherCustom[index])
    for (let index = 0; index < knownCount; index++) objects.push(otherKnown[index])
    return qrPayload(listName, objects)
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
  // 兜底：hero 自身的名称/坐标已超预算时，逐条删除无法收口。
  // 返回空 objects 的合法桌面 JSON，保证二维码可生成/可扫描并置 truncated。
  if (utf8Length(content) > byteBudget) {
    return { content: qrPayload(listName, []), included: 0, total: total, truncated: true }
  }
  const included = 1 + customCount + knownCount
  return { content: content, included: included, total: total, truncated: included < total }
}
