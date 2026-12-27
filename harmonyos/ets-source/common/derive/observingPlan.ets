// 观测计划纯函数：目标身份、摘要文案与历史时间格式化。
// 不 import store/UI，不持有可变状态。
import {
  EclipseItem,
  ObservationLogEntry,
  ObservationPlanTargetInput,
  OccultationForecastItem,
  PlanetaryTransitItem,
  SatelliteTransitItem,
  WutTarget
} from '../types/StellariumTypes'
import type { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'
import type { OccultationForecastSourceInfo } from './occultationResultView'
import { localizedSatelliteDisplayName } from './satelliteNames'

export function observationPlanTargetKey(type: string, designation: string): string {
  return type.trim().toLowerCase() + '|' + designation.trim().toLowerCase()
}

export function observationPlanDisplayName(nameI18n: string, name: string, designation: string): string {
  if (nameI18n.trim().length > 0) return nameI18n
  if (name.trim().length > 0) return name
  return designation
}

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString()
}

// UTC JD → 本机时区显示。观测地时区换算属于时间栏专项，暂按设备时区展示。
export function observationPlanLocationName(locationLine: string): string {
  const tab = locationLine.indexOf('\t')
  return tab > 0 ? locationLine.slice(0, tab) : locationLine
}

// 替换 StelLocation 行首字段（地点名），保留经纬度、时区、星球等其余字段。
// 用于把历史记录里含糊的“当前位置”回填为离线最近地点名。
export function replaceObservationLocationName(locationLine: string, name: string): string {
  const trimmed = name.trim()
  if (trimmed.length === 0 || locationLine.length === 0) return locationLine
  const fields = locationLine.split('\t')
  if (fields.length === 0) return locationLine
  fields[0] = trimmed
  return fields.join('\t')
}

// 导入/分享产生的旧条目可能缺少 locationName 字段；缺字段时回退到 location 行，
// 不能直接读取 `.length`，否则构建记录卡片时会抛异常并退出应用。
export function observationPlanEntryLocationName(entry: ObservationLogEntry): string {
  const name: string | undefined = entry.locationName
  if (typeof name === 'string' && name.length > 0) return name
  const location: string | undefined = entry.location
  return observationPlanLocationName(typeof location === 'string' ? location : '')
}

// 从 StelLocation 行按制表符取经纬度字段（旧条目只存这一行快照）。
// 支持 "22.9N"/"113.2E" 与 "+22.9N"/"113.2E" 两种写法。
export function observationEntryCoordinate(locationLine: string, index: number,
  positive: string, negative: string): number {
  const fields = locationLine.split('\t')
  if (index >= fields.length) return NaN
  const text = fields[index].trim()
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
  return Number(text)
}

export function observationPlanJdText(jd: number): string {
  if (!Number.isFinite(jd) || jd <= 0) return ''
  const date = new Date((jd - 2440587.5) * 86400000)
  return date.getFullYear().toString() + '-' + pad2(date.getMonth() + 1) + '-' + pad2(date.getDate()) +
    ' ' + pad2(date.getHours()) + ':' + pad2(date.getMinutes())
}


// 详情面板“加入观测计划”的选中对象快照；宿主从 ObjectDetailStore 取值。
export interface ObservationSelectionSnapshot {
  objectClass: string
  selectedType: string
  selectedObjectType: string
  catalogId: string
  englishName: string
  name: string
  magnitude: string
  constellation: string
}

// 与桌面 ObsListDialog 一致：深空/自定义用目录号，其他用英文名，保证
// 详情加入与 WUT 加入得到同一个 targetKey。
export function observationPlanTargetFromSelection(snapshot: ObservationSelectionSnapshot,
  typeLabel: (type: string) => string): ObservationPlanTargetInput | null {
  const objectClass = snapshot.objectClass.length > 0 ? snapshot.objectClass : snapshot.selectedType
  const preferCatalog = objectClass === 'Nebula' || objectClass === 'CustomObject'
  const catalogId = snapshot.catalogId.trim()
  const english = snapshot.englishName.trim()
  const designation = preferCatalog && catalogId.length > 0
    ? catalogId
    : (english.length > 0 ? english : (catalogId.length > 0 ? catalogId : snapshot.name.trim()))
  if (designation.length === 0) return null
  const localizedType = snapshot.selectedType.length > 0
    ? snapshot.selectedType : snapshot.selectedObjectType
  const magnitudeText = snapshot.magnitude.trim()
  const magnitude = magnitudeText.length > 0 ? Number(magnitudeText) : NaN
  return {
    designation: designation,
    name: snapshot.englishName.length > 0 ? snapshot.englishName : snapshot.name,
    nameI18n: snapshot.name,
    type: objectClass,
    objtype: localizedType.length > 0 ? localizedType
      : (objectClass.length > 0 ? typeLabel(objectClass) : ''),
    catalogId: snapshot.catalogId,
    magnitude: Number.isFinite(magnitude) ? magnitude : -999,
    constellation: snapshot.constellation,
    hasManualCoords: false
  }
}

// WUT 卡片“加入观测计划”的目标映射。
export function observationPlanTargetFromWut(target: WutTarget,
  typeLabel: (type: string) => string): ObservationPlanTargetInput | null {
  const english = (target.englishName ?? '').trim()
  const display = (target.name ?? '').trim()
  const designation = english.length > 0 ? english : display
  if (designation.length === 0) return null
  const objectClass = target.objectType ?? ''
  const localizedType = target.type ?? ''
  return {
    designation: designation,
    name: english.length > 0 ? english : display,
    nameI18n: display,
    type: objectClass,
    objtype: localizedType.length > 0 ? localizedType
      : (objectClass.length > 0 ? typeLabel(objectClass) : ''),
    catalogId: designation,
    magnitude: target.magnitude ?? -999,
    constellation: target.constellation ?? '',
    hasManualCoords: false
  }
}


// 从计划目标快照构造记录表单输入；只拷贝记录采集需要的字段。
export interface ObservationPlanTargetLike {
  targetKey?: string
  designation?: string
  name?: string
  nameI18n?: string
  type?: string
  objtype?: string
  catalogId?: string
  magnitude?: number
  constellation?: string
  raHours?: number
  decDegrees?: number
  hasManualCoords?: boolean
}

export function observationPlanTargetInputFrom(target: ObservationPlanTargetLike): ObservationPlanTargetInput {
  return {
    targetKey: target.targetKey,
    designation: target.designation,
    name: target.name,
    nameI18n: target.nameI18n,
    type: target.type,
    objtype: target.objtype,
    catalogId: target.catalogId,
    magnitude: target.magnitude,
    constellation: target.constellation,
    raHours: target.raHours,
    decDegrees: target.decDegrees,
    hasManualCoords: target.hasManualCoords
  }
}

// ---------------------------------------------------------------------------
// 天象单条导入观测计划：目标为凌/被掩天体，预报信息注入备注（≤300 字）。
// 复用现有 addPlanTarget / updatePlanTarget；不保存事件快照或事件级观测状态。
// ---------------------------------------------------------------------------

const OBSERVATION_PLAN_NOTES_LIMIT = 300

function observationPlanIsZh(language: string): boolean {
  return language.toLowerCase().startsWith('zh')
}

function observationPlanText(language: string, zh: string, en: string): string {
  return observationPlanIsZh(language) ? zh : en
}

function observationPlanNonEarth(observerPlanet: string | undefined): boolean {
  const clean = (observerPlanet ?? '').trim().toLowerCase()
  return clean.length > 0 && clean !== 'earth'
}

function observationPlanObserverLabel(observerPlanet: string | undefined,
  observerPlanetZh: string | undefined, language: string): string {
  const clean = (observerPlanet ?? '').trim()
  if (clean.length === 0) return ''
  const localized = (observerPlanetZh ?? '').trim()
  if (observationPlanIsZh(language) && localized.length > 0) return localized
  return observationPlanLocalizedBody(clean, language)
}

// JD → 计划日期。非地球事件按 UTC，地球事件按设备本地时区。
export function observationPlanEventDate(jd: number, observerPlanet?: string): string {
  if (!Number.isFinite(jd) || jd <= 0) return ''
  const date = new Date(Math.round((jd - 2440587.5) * 86400000))
  if (Number.isNaN(date.getTime())) return ''
  const utc = observationPlanNonEarth(observerPlanet)
  const year = utc ? date.getUTCFullYear() : date.getFullYear()
  const month = (utc ? date.getUTCMonth() : date.getMonth()) + 1
  const day = utc ? date.getUTCDate() : date.getDate()
  return year.toString() + '-' + pad2(month) + '-' + pad2(day)
}

function observationPlanFormatDateTime(jd: number | undefined, observerPlanet?: string): string {
  if (jd === undefined || !Number.isFinite(jd) || jd <= 0) return ''
  const date = new Date(Math.round((jd - 2440587.5) * 86400000))
  if (Number.isNaN(date.getTime())) return ''
  const utc = observationPlanNonEarth(observerPlanet)
  const year = utc ? date.getUTCFullYear() : date.getFullYear()
  const month = (utc ? date.getUTCMonth() : date.getMonth()) + 1
  const day = utc ? date.getUTCDate() : date.getDate()
  const hour = utc ? date.getUTCHours() : date.getHours()
  const minute = utc ? date.getUTCMinutes() : date.getMinutes()
  return year.toString() + '-' + pad2(month) + '-' + pad2(day) + ' ' +
    pad2(hour) + ':' + pad2(minute) + (utc ? ' UTC' : '')
}

function observationPlanFormatClock(jd: number | undefined, observerPlanet?: string): string {
  if (jd === undefined || !Number.isFinite(jd) || jd <= 0) return ''
  const date = new Date(Math.round((jd - 2440587.5) * 86400000))
  if (Number.isNaN(date.getTime())) return ''
  const utc = observationPlanNonEarth(observerPlanet)
  const hour = utc ? date.getUTCHours() : date.getHours()
  const minute = utc ? date.getUTCMinutes() : date.getMinutes()
  const second = utc ? date.getUTCSeconds() : date.getSeconds()
  return pad2(hour) + ':' + pad2(minute) + ':' + pad2(second)
}

function observationPlanFormatMsClock(ms: number | undefined, utc: boolean): string {
  if (ms === undefined || !Number.isFinite(ms) || ms <= 0) return ''
  const date = new Date(ms)
  if (Number.isNaN(date.getTime())) return ''
  const hour = utc ? date.getUTCHours() : date.getHours()
  const minute = utc ? date.getUTCMinutes() : date.getMinutes()
  const second = utc ? date.getUTCSeconds() : date.getSeconds()
  return pad2(hour) + ':' + pad2(minute) + ':' + pad2(second)
}

function observationPlanFormatDuration(seconds: number | undefined, language: string): string {
  if (seconds === undefined || !Number.isFinite(seconds) || seconds <= 0) return ''
  if (seconds < 1) return (seconds * 1000).toFixed(0) + ' ms'
  if (seconds < 60) return seconds.toFixed(1) + ' s'
  return (seconds / 60).toFixed(1) + observationPlanText(language, ' 分钟', ' min')
}

function observationPlanFormatMinutes(minutes: number | undefined, language: string): string {
  if (minutes === undefined || !Number.isFinite(minutes) || minutes <= 0) return ''
  return minutes.toFixed(1) + observationPlanText(language, ' 分钟', ' min')
}

function observationPlanFirstJd(values: Array<number | undefined>): number {
  for (let i = 0; i < values.length; i++) {
    const value = values[i]
    if (value !== undefined && Number.isFinite(value) && value > 0) return value
  }
  return 0
}

function observationPlanJoinClauses(parts: Array<string>, separator: string): string {
  const kept: Array<string> = []
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i].trim()
    if (part.length > 0) kept.push(part)
  }
  return kept.join(separator)
}

function observationPlanJoinParts(core: Array<string>, detail: Array<string>,
  meta: Array<string>, separator: string): string {
  return observationPlanJoinClauses(core.concat(detail).concat(meta), separator)
}

// 安全截断：按 UTF-16 长度（与 TextInput maxLength 一致），不拆代理对。
function observationPlanClampNote(text: string, limit: number): string {
  if (text.length <= limit) return text
  if (limit <= 1) return limit <= 0 ? '' : '…'
  let end = limit - 1
  const code = text.charCodeAt(end - 1)
  if (code >= 0xD800 && code <= 0xDBFF) end -= 1
  return text.substring(0, end) + '…'
}

// 备注按优先级组装：先删低优先级来源/置信度，再删细节，最后安全截断。
export function observationPlanEventNotes(language: string, core: Array<string>,
  detail: Array<string>, meta: Array<string>): string {
  const separator = observationPlanIsZh(language) ? '；' : '; '
  let text = observationPlanJoinParts(core, detail, meta, separator)
  if (text.length <= OBSERVATION_PLAN_NOTES_LIMIT) return text
  const keptMeta: Array<string> = meta.slice()
  while (keptMeta.length > 0 &&
    observationPlanJoinParts(core, detail, keptMeta, separator).length > OBSERVATION_PLAN_NOTES_LIMIT) {
    keptMeta.pop()
  }
  const keptDetail: Array<string> = detail.slice()
  while (keptDetail.length > 0 &&
    observationPlanJoinParts(core, keptDetail, keptMeta, separator).length > OBSERVATION_PLAN_NOTES_LIMIT) {
    keptDetail.pop()
  }
  const keptCore: Array<string> = core.slice()
  while (keptCore.length > 1 &&
    observationPlanJoinParts(keptCore, keptDetail, keptMeta, separator).length > OBSERVATION_PLAN_NOTES_LIMIT) {
    keptCore.pop()
  }
  text = observationPlanJoinParts(keptCore, keptDetail, keptMeta, separator)
  return observationPlanClampNote(text, OBSERVATION_PLAN_NOTES_LIMIT)
}

function observationPlanTypeLabel(type: string, language: string): string {
  if (type === 'Star') return observationPlanText(language, '恒星', 'Star')
  if (type === 'Planet') return observationPlanText(language, '行星', 'Planet')
  if (type === 'Asteroid') return observationPlanText(language, '小行星', 'Asteroid')
  return type
}

function observationPlanLocalizedBody(name: string, language: string): string {
  const clean = name.trim()
  if (clean.length === 0) return ''
  if (!observationPlanIsZh(language)) return clean
  const key = clean.toLowerCase()
  if (key === 'sun' || key === 'solar') return '太阳'
  if (key === 'moon' || key === 'lunar') return '月亮'
  if (key === 'mercury') return '水星'
  if (key === 'venus') return '金星'
  if (key === 'earth') return '地球'
  if (key === 'mars') return '火星'
  if (key === 'jupiter') return '木星'
  if (key === 'saturn') return '土星'
  if (key === 'uranus') return '天王星'
  if (key === 'neptune') return '海王星'
  if (key === 'pluto') return '冥王星'
  if (key === 'io') return '木卫一'
  if (key === 'europa') return '木卫二'
  if (key === 'ganymede') return '木卫三'
  if (key === 'callisto') return '木卫四'
  if (key === 'mimas') return '土卫一'
  if (key === 'enceladus') return '土卫二'
  if (key === 'tethys') return '土卫三'
  if (key === 'dione') return '土卫四'
  if (key === 'rhea') return '土卫五'
  if (key === 'titan') return '土卫六'
  if (key === 'hyperion') return '土卫七'
  if (key === 'iapetus') return '土卫八'
  if (key === 'miranda') return '天卫五'
  if (key === 'ariel') return '天卫一'
  if (key === 'umbriel') return '天卫二'
  if (key === 'titania') return '天卫三'
  if (key === 'oberon') return '天卫四'
  if (key === 'triton') return '海卫一'
  if (key === 'proteus') return '海卫八'
  if (key === 'phobos') return '火卫一'
  if (key === 'deimos') return '火卫二'
  if (key === 'charon') return '冥卫一'
  return clean
}

// 规范化到 Stellarium 引擎可识别的英文天体名。
function observationPlanCanonicalBody(name: string): string {
  let clean = name.trim()
  if (clean.length === 0) return ''
  const rawLower = clean.toLowerCase()
  if (rawLower.startsWith('planet:')) clean = clean.substring(7).trim()
  else if (rawLower.startsWith('moon:')) clean = clean.substring(5).trim()
  const key = clean.toLowerCase()
  if (key === 'sun' || key === 'solar') return 'Sun'
  if (key === 'moon' || key === 'lunar') return 'Moon'
  if (key === 'mercury') return 'Mercury'
  if (key === 'venus') return 'Venus'
  if (key === 'earth') return 'Earth'
  if (key === 'mars') return 'Mars'
  if (key === 'jupiter') return 'Jupiter'
  if (key === 'saturn') return 'Saturn'
  if (key === 'uranus') return 'Uranus'
  if (key === 'neptune') return 'Neptune'
  if (key === 'pluto') return 'Pluto'
  if (key === 'io') return 'Io'
  if (key === 'europa') return 'Europa'
  if (key === 'ganymede') return 'Ganymede'
  if (key === 'callisto') return 'Callisto'
  if (key === 'mimas') return 'Mimas'
  if (key === 'enceladus') return 'Enceladus'
  if (key === 'tethys') return 'Tethys'
  if (key === 'dione') return 'Dione'
  if (key === 'rhea') return 'Rhea'
  if (key === 'titan') return 'Titan'
  if (key === 'hyperion') return 'Hyperion'
  if (key === 'iapetus') return 'Iapetus'
  if (key === 'miranda') return 'Miranda'
  if (key === 'ariel') return 'Ariel'
  if (key === 'umbriel') return 'Umbriel'
  if (key === 'titania') return 'Titania'
  if (key === 'oberon') return 'Oberon'
  if (key === 'triton') return 'Triton'
  if (key === 'proteus') return 'Proteus'
  if (key === 'phobos') return 'Phobos'
  if (key === 'deimos') return 'Deimos'
  if (key === 'charon') return 'Charon'
  if (clean.length === 0) return ''
  return clean.charAt(0).toUpperCase() + clean.slice(1)
}

function observationPlanKindLabel(kind: string, language: string): string {
  const clean = kind.trim().toLowerCase()
  const zh = observationPlanIsZh(language)
  if (clean === 'satellite-solar-transit') return zh ? '卫星凌日' : 'Satellite solar transit'
  if (clean === 'satellite-lunar-transit') return zh ? '卫星凌月' : 'Satellite lunar transit'
  if (clean === 'satellite-planet-transit') return zh ? '卫星凌行星' : 'Satellite planet transit'
  if (clean === 'lunar-occultation') return zh ? '月掩星' : 'Lunar occultation'
  if (clean === 'lunar-planet-occultation') return zh ? '月掩行星' : 'Lunar planet occultation'
  if (clean === 'planet-satellite-occultation') return zh ? '行星掩卫星' : 'Planet-satellite occultation'
  if (clean === 'planet-star-occultation') return zh ? '行星掩恒星' : 'Planet-star occultation'
  if (clean === 'asteroid-occultation') return zh ? '小行星掩星' : 'Asteroid occultation'
  if (clean === 'solar-eclipse') return zh ? '日食' : 'Solar eclipse'
  if (clean === 'lunar-eclipse') return zh ? '月食' : 'Lunar eclipse'
  if (clean === 'planetary-transit') return zh ? '行星凌日' : 'Planetary transit'
  return clean
}

function observationPlanConfidenceLabel(confidence: string | undefined, language: string): string {
  const clean = (confidence ?? '').trim().toLowerCase()
  if (clean.length === 0) return ''
  const zh = observationPlanIsZh(language)
  if (clean === 'high') return zh ? '高置信度' : 'High confidence'
  if (clean === 'medium') return zh ? '中置信度' : 'Medium confidence'
  if (clean === 'low') return zh ? '低置信度' : 'Low confidence'
  if (clean === 'stale') return zh ? '已过期（仅供参考）' : 'Stale (reference only)'
  return clean
}

interface ObservationPlanTargetDraft {
  designation: string
  name: string
  nameI18n: string
  type: string
  objtype: string
  magnitude: number
  plannedDate: string
  notes: string
}

function observationPlanBuildTarget(draft: ObservationPlanTargetDraft): ObservationPlanTargetInput | null {
  const designation = draft.designation.trim()
  if (designation.length === 0) return null
  const plannedDate = draft.plannedDate.trim()
  if (plannedDate.length === 0) return null
  const input: ObservationPlanTargetInput = {
    designation: designation,
    name: draft.name.trim().length > 0 ? draft.name.trim() : designation,
    nameI18n: draft.nameI18n.trim().length > 0 ? draft.nameI18n.trim() : designation,
    type: draft.type,
    objtype: draft.objtype,
    catalogId: designation,
    magnitude: Number.isFinite(draft.magnitude) ? draft.magnitude : -999,
    constellation: '',
    hasManualCoords: false,
    plannedDate: plannedDate,
    notes: draft.notes
  }
  return input
}

function observationPlanSatelliteTargetName(item: SatelliteTransitItem): string {
  const kind = (item.kind ?? '').trim().toLowerCase()
  if (kind === 'satellite-solar-transit') return 'Sun'
  if (kind === 'satellite-lunar-transit') return 'Moon'
  const raw = (item.target ?? item.subtype ?? '').trim()
  return observationPlanCanonicalBody(raw)
}

export function observationPlanTargetFromSatelliteTransit(item: SatelliteTransitItem,
  language: string = 'zh'): ObservationPlanTargetInput | null {
  const targetName = observationPlanSatelliteTargetName(item)
  if (targetName.length === 0) return null
  const jd = observationPlanFirstJd([item.jd, item.maxJd, item.bestJd])
  if (jd <= 0) return null
  const observerPlanet = (item.observerPlanet ?? '').trim()
  const plannedDate = observationPlanEventDate(jd, observerPlanet)
  if (plannedDate.length === 0) return null
  const zh = observationPlanIsZh(language)
  const targetDisplay = observationPlanLocalizedBody(targetName, language)
  const satelliteRaw = (item.satelliteName ?? '').trim()
  const satelliteEnglish = (item.satelliteEnglishName ?? item.satelliteName ?? '').trim()
  const satelliteId = (item.satelliteId ?? item.occulter ?? '').trim()
  const satelliteLocalized = localizedSatelliteDisplayName(satelliteRaw, satelliteEnglish, satelliteId, zh)
  const satelliteName = satelliteLocalized.length > 0 ? satelliteLocalized
    : (satelliteRaw.length > 0 ? satelliteRaw
      : ((item.title ?? '').trim().length > 0 ? String(item.title).trim() : observationPlanText(language, '卫星', 'Satellite')))
  const kind = (item.kind ?? '').trim()
  const kindLabel = kind.length > 0 ? observationPlanKindLabel(kind, language)
    : observationPlanText(language, '卫星凌', 'Satellite transit')
  const core: Array<string> = []
  core.push(kindLabel + ' · ' + satelliteName +
    (zh ? ' 凌' : ' transits ') + targetDisplay)
  if (observationPlanNonEarth(observerPlanet)) {
    core.push((zh ? '观测星球：' : 'Observer: ') +
      observationPlanObserverLabel(observerPlanet, undefined, language))
  }
  core.push((zh ? '最大时刻 ' : 'Maximum ') + observationPlanFormatDateTime(jd, observerPlanet))
  const durationText = observationPlanFormatDuration(item.durationSec, language)
  if (durationText.length > 0) core.push((zh ? '持续 ' : 'Duration ') + durationText)
  const detail: Array<string> = []
  if (item.separationDeg !== undefined && Number.isFinite(item.separationDeg)) {
    detail.push((zh ? '最小角距 ' : 'Min separation ') + item.separationDeg.toFixed(2) + '°')
  }
  if (item.targetAltitudeDeg !== undefined && Number.isFinite(item.targetAltitudeDeg)) {
    detail.push((zh ? '目标高度 ' : 'Target altitude ') + item.targetAltitudeDeg.toFixed(1) + '°')
  }
  if (item.sunAltitudeDeg !== undefined && Number.isFinite(item.sunAltitudeDeg)) {
    detail.push((zh ? '太阳高度 ' : 'Sun altitude ') + item.sunAltitudeDeg.toFixed(1) + '°')
  }
  if (item.satelliteAltitudeDeg !== undefined && Number.isFinite(item.satelliteAltitudeDeg)) {
    detail.push((zh ? '卫星高度 ' : 'Satellite altitude ') + item.satelliteAltitudeDeg.toFixed(1) + '°')
  }
  if (item.localVisible === true) detail.push(zh ? '当前地点可见' : 'Visible here')
  else if (item.localVisible === false) detail.push(zh ? '当前地点近旁经过' : 'Close pass')
  const meta: Array<string> = []
  const propagation = (item.propagationSource ?? '').trim().toLowerCase()
  if (propagation.length > 0) {
    const sourceLabel = propagation === 'oem' ? 'OEM'
      : (propagation === 'hybrid' ? 'OEM+TLE' : 'TLE/SGP4')
    meta.push((zh ? '来源 ' : 'Source ') + sourceLabel)
  } else if (item.tleEpoch !== undefined || item.tleAgeDays !== undefined) {
    meta.push(zh ? '来源 TLE/SGP4' : 'Source TLE/SGP4')
  }
  const confidenceText = observationPlanConfidenceLabel(item.confidence, language)
  if (confidenceText.length > 0) meta.push(confidenceText)
  return observationPlanBuildTarget({
    designation: targetName,
    name: targetName,
    nameI18n: targetDisplay,
    type: 'Planet',
    objtype: observationPlanTypeLabel('Planet', language),
    magnitude: -999,
    plannedDate: plannedDate,
    notes: observationPlanEventNotes(language, core, detail, meta)
  })
}

function observationPlanForecastOcculter(item: OccultationForecastItem, kind: string,
  language: string): string {
  const raw = (item.occulterName ?? item.occulter ?? '').trim()
  const zh = observationPlanIsZh(language)
  if (kind === 'lunar-occultation' || kind === 'lunar-planet-occultation') {
    return observationPlanLocalizedBody(raw.length > 0 ? raw : 'Moon', language)
  }
  if (kind === 'asteroid-occultation') {
    if (raw.length === 0 || raw.toLowerCase() === 'asteroid') {
      return zh ? '小行星' : 'Asteroid'
    }
    return observationPlanLocalizedBody(raw, language)
  }
  if (kind === 'planet-star-occultation' || kind === 'planet-satellite-occultation') {
    if (raw.length === 0) return zh ? '行星' : 'Planet'
    return observationPlanLocalizedBody(raw, language)
  }
  return raw
}

export function observationPlanTargetFromOccultationForecast(item: OccultationForecastItem,
  language: string = 'zh', sourceInfo?: OccultationForecastSourceInfo): ObservationPlanTargetInput | null {
  const kind = (item.kind ?? '').trim().toLowerCase()
  const targetRaw = (item.target ?? '').trim()
  const targetId = (item.targetId ?? '').trim()
  let designation = ''
  let targetName = ''
  let targetType = 'Star'
  if (kind === 'lunar-occultation' || kind === 'asteroid-occultation' ||
    kind === 'planet-star-occultation') {
    designation = targetId.length > 0 ? targetId : targetRaw
    targetName = targetRaw.length > 0 ? targetRaw : targetId
    targetType = 'Star'
  } else if (kind === 'lunar-planet-occultation' || kind === 'planet-satellite-occultation') {
    designation = observationPlanCanonicalBody(targetRaw.length > 0 ? targetRaw : targetId)
    targetName = designation
    targetType = 'Planet'
  } else {
    return null
  }
  if (designation.length === 0) return null
  const jd = observationPlanFirstJd([item.jd, item.maxJd])
  if (jd <= 0) return null
  const plannedDate = observationPlanEventDate(jd, 'Earth')
  if (plannedDate.length === 0) return null
  const zh = observationPlanIsZh(language)
  const targetDisplay = observationPlanLocalizedBody(targetName, language)
  const occulterDisplay = observationPlanForecastOcculter(item, kind, language)
  const kindLabel = observationPlanKindLabel(kind, language)
  const core: Array<string> = []
  core.push(kindLabel + ' · ' + occulterDisplay +
    (zh ? '掩 ' : ' occults ') + targetDisplay)
  core.push((zh ? '最大时刻 ' : 'Maximum ') + observationPlanFormatDateTime(jd, 'Earth'))
  const durationText = observationPlanFormatDuration(item.durationSec, language)
  if (durationText.length > 0) core.push((zh ? '持续 ' : 'Duration ') + durationText)
  const ingressClock = observationPlanFormatClock(item.ingressJd, 'Earth')
  const egressClock = observationPlanFormatClock(item.egressJd, 'Earth')
  if (ingressClock.length > 0 || egressClock.length > 0) {
    const parts: Array<string> = []
    if (ingressClock.length > 0) parts.push((zh ? '掩始 ' : 'D ') + ingressClock)
    if (egressClock.length > 0) parts.push((zh ? '掩终 ' : 'R ') + egressClock)
    core.push(parts.join(' · '))
  }
  const detail: Array<string> = []
  if (item.targetMag !== undefined && Number.isFinite(item.targetMag)) {
    detail.push((zh ? '目标星等 ' : 'Target mag ') + item.targetMag.toFixed(1) +
      (zh ? ' 等' : ''))
  }
  if (item.dropMag !== undefined && Number.isFinite(item.dropMag)) {
    detail.push((zh ? '星等下降 ' : 'Drop ') + item.dropMag.toFixed(1) +
      (zh ? ' 等' : ' mag'))
  }
  if (item.separationArcsec !== undefined && Number.isFinite(item.separationArcsec)) {
    detail.push((zh ? '最小角距 ' : 'Min separation ') + item.separationArcsec.toFixed(2) + '″')
  }
  if (item.targetAltitudeDeg !== undefined && Number.isFinite(item.targetAltitudeDeg)) {
    detail.push((zh ? '目标高度 ' : 'Target altitude ') + item.targetAltitudeDeg.toFixed(1) + '°')
  }
  if (item.moonAltitudeDeg !== undefined && Number.isFinite(item.moonAltitudeDeg)) {
    detail.push((zh ? '月亮高度 ' : 'Moon altitude ') + item.moonAltitudeDeg.toFixed(1) + '°')
  }
  if (item.nearGraze === true) detail.push(zh ? '近掠候选' : 'Near-graze')
  if (item.kind === 'asteroid-occultation' && item.inBand === true) {
    detail.push(zh ? '带内可见' : 'In band')
  }
  if (item.localVisible === true) detail.push(zh ? '本地可见' : 'Locally visible')
  else if (item.localVisible === false) detail.push(zh ? '全球可见' : 'Globally visible')
  const meta: Array<string> = []
  if (item.sourceKind === 'local') {
    meta.push(zh ? '本机端侧计算' : 'Computed locally on device')
  }
  if (sourceInfo !== undefined) {
    const attribution = (sourceInfo.attribution ?? '').trim()
    const provider = (sourceInfo.provider ?? '').trim()
    const sourceText = attribution.length > 0 ? attribution : provider
    if (sourceText.length > 0) meta.push((zh ? '来源 ' : 'Source ') + sourceText)
  }
  const confidenceText = observationPlanConfidenceLabel(item.confidence, language)
  if (confidenceText.length > 0) meta.push(confidenceText)
  return observationPlanBuildTarget({
    designation: designation,
    name: targetName,
    nameI18n: targetDisplay,
    type: targetType,
    objtype: observationPlanTypeLabel(targetType, language),
    magnitude: item.targetMag !== undefined && Number.isFinite(item.targetMag) ? item.targetMag : -999,
    plannedDate: plannedDate,
    notes: observationPlanEventNotes(language, core, detail, meta)
  })
}

function observationPlanEclipseSubtype(e: EclipseItem): string {
  const type = e.type ?? ''
  if (e.kind === 'lunar') {
    if (type === '全食' || type === 'total') return 'total'
    if (type === '偏食' || type === 'partial') return 'partial'
    return 'penumbral'
  }
  if (type === '环食' || type === 'annular') return 'annular'
  if (type === '偏食' || type === 'partial') return 'partial'
  return 'total'
}

function observationPlanEclipseTitle(e: EclipseItem, language: string): string {
  const zh = observationPlanIsZh(language)
  const type = e.type ?? ''
  if (e.occulter !== undefined && e.occulter.length > 0) {
    const suffix = e.kind === 'solar' ? '日' : '卫'
    return zh ? (e.occulter + suffix + (type.length > 0 ? type : '食'))
      : (e.occulter + ' eclipse')
  }
  const subtype = observationPlanEclipseSubtype(e)
  if (e.kind === 'solar') {
    if (subtype === 'annular') return zh ? '日环食' : 'Annular Solar Eclipse'
    if (subtype === 'partial') return zh ? '日偏食' : 'Partial Solar Eclipse'
    return zh ? '日全食' : 'Total Solar Eclipse'
  }
  if (subtype === 'total') return zh ? '月全食' : 'Total Lunar Eclipse'
  if (subtype === 'partial') return zh ? '月偏食' : 'Partial Lunar Eclipse'
  return zh ? '半影月食' : 'Penumbral Lunar Eclipse'
}

function observationPlanEclipseLocalVisible(e: EclipseItem, isSolar: boolean): boolean | undefined {
  if (isSolar) return e.localVisible
  const visibility = (e.visibility ?? '').trim()
  if (visibility.length === 0) return e.localVisible
  const clean = visibility.toLowerCase()
  if (visibility === '不可见' || clean === 'not visible' || clean === 'invisible') return false
  return true
}

export function observationPlanTargetFromEclipse(e: EclipseItem,
  language: string = 'zh'): ObservationPlanTargetInput | null {
  const isSolar = e.kind === 'solar'
  const isLunar = e.kind === 'lunar'
  if (!isSolar && !isLunar) return null
  const jd = observationPlanFirstJd([e.jd])
  if (jd <= 0) return null
  const observerPlanet = (e.observerPlanet ?? '').trim()
  const plannedDate = observationPlanEventDate(jd, observerPlanet)
  if (plannedDate.length === 0) return null
  const zh = observationPlanIsZh(language)
  const targetDesignation = isSolar ? 'Sun' : 'Moon'
  const targetDisplay = observationPlanLocalizedBody(targetDesignation, language)
  const title = observationPlanEclipseTitle(e, language)
  const occulterRaw = (e.occulter ?? '').trim()
  const occulterDisplay = occulterRaw.length > 0
    ? observationPlanLocalizedBody(occulterRaw, language)
    : (isSolar ? observationPlanLocalizedBody('Moon', language)
      : (zh ? '地球本影' : "Earth's umbra"))
  const core: Array<string> = []
  core.push(title + ' · ' + occulterDisplay +
    (zh ? '遮掩' : (isSolar ? ' occults ' : ' covers ')) + targetDisplay)
  if (observationPlanNonEarth(observerPlanet)) {
    core.push((zh ? '观测星球：' : 'Observer: ') +
      observationPlanObserverLabel(observerPlanet, e.observerPlanetZh, language))
  }
  core.push((zh ? (isSolar ? '极大 ' : '食甚 ') : (isSolar ? 'Maximum ' : 'Greatest ')) +
    observationPlanFormatDateTime(jd, observerPlanet))
  const contactParts: Array<string> = []
  if (isSolar) {
    const first = observationPlanFormatClock(e.firstContactJd, observerPlanet)
    const last = observationPlanFormatClock(e.lastContactJd, observerPlanet)
    if (first.length > 0) contactParts.push((zh ? '初亏 ' : 'C1 ') + first)
    if (last.length > 0) contactParts.push((zh ? '复圆 ' : 'C4 ') + last)
  } else {
    const start = observationPlanFormatClock(e.penumbralStartJd, observerPlanet)
    const end = observationPlanFormatClock(e.penumbralEndJd, observerPlanet)
    if (start.length > 0) contactParts.push((zh ? '半影食始 ' : 'P1 ') + start)
    if (end.length > 0) contactParts.push((zh ? '半影食终 ' : 'P4 ') + end)
  }
  if (contactParts.length > 0) core.push(contactParts.join(' · '))
  const durationText = observationPlanFormatMinutes(e.durationMin, language)
  if (durationText.length > 0) core.push((zh ? '持续 ' : 'Duration ') + durationText)
  const detail: Array<string> = []
  const magnitude = isSolar
    ? (e.localMagnitude !== undefined && Number.isFinite(e.localMagnitude)
      ? e.localMagnitude : e.magnitude)
    : (e.umbralMagnitude !== undefined && Number.isFinite(e.umbralMagnitude)
      ? e.umbralMagnitude : e.magnitude)
  if (magnitude !== undefined && Number.isFinite(magnitude)) {
    detail.push((zh ? '食分 ' : 'Magnitude ') + magnitude.toFixed(3))
  }
  const visible = observationPlanEclipseLocalVisible(e, isSolar)
  if (visible === true) detail.push(zh ? '本地可见' : 'Locally visible')
  else if (visible === false) detail.push(zh ? '本地不可见' : 'Not visible locally')
  const altitude = isSolar ? e.localSunAltitude : e.localMoonAltitude
  if (altitude !== undefined && Number.isFinite(altitude)) {
    detail.push((zh ? (isSolar ? '太阳高度 ' : '月亮高度 ')
      : (isSolar ? 'Sun altitude ' : 'Moon altitude ')) + altitude.toFixed(1) + '°')
  }
  const meta: Array<string> = []
  if (e.note !== undefined && e.note.trim().length > 0 && e.occulter !== undefined && e.occulter.length > 0) {
    meta.push(e.note.trim())
  }
  return observationPlanBuildTarget({
    designation: targetDesignation,
    name: targetDesignation,
    nameI18n: targetDisplay,
    type: 'Planet',
    objtype: observationPlanTypeLabel('Planet', language),
    magnitude: -999,
    plannedDate: plannedDate,
    notes: observationPlanEventNotes(language, core, detail, meta)
  })
}

export function observationPlanTargetFromPlanetaryTransit(item: PlanetaryTransitItem,
  language: string = 'zh'): ObservationPlanTargetInput | null {
  const jd = observationPlanFirstJd([item.jd, item.middleJd])
  if (jd <= 0) return null
  const observerPlanet = (item.observerPlanet ?? '').trim()
  const plannedDate = observationPlanEventDate(jd, observerPlanet)
  if (plannedDate.length === 0) return null
  const zh = observationPlanIsZh(language)
  const planetRaw = (item.planet ?? '').trim()
  const planetDisplay = planetRaw.length > 0
    ? observationPlanLocalizedBody(planetRaw, language)
    : (zh ? '行星' : 'Planet')
  const targetDisplay = observationPlanLocalizedBody('Sun', language)
  const title = zh ? (planetDisplay + '凌日')
    : ((planetRaw.length > 0 ? planetRaw : 'Planet') + ' transit')
  const core: Array<string> = []
  core.push(title + ' · ' + planetDisplay + (zh ? ' 凌太阳' : ' transits Sun'))
  if (observationPlanNonEarth(observerPlanet)) {
    core.push((zh ? '观测星球：' : 'Observer: ') +
      observationPlanObserverLabel(observerPlanet, item.observerPlanetZh, language))
  }
  core.push((zh ? '最大时刻 ' : 'Maximum ') + observationPlanFormatDateTime(jd, observerPlanet))
  const contactParts: Array<string> = []
  const contactCodes: Array<string> = ['C1', 'C2', 'C3', 'C4']
  const contactJds: Array<number | undefined> = [
    item.firstContactJd, item.secondContactJd, item.thirdContactJd, item.lastContactJd
  ]
  for (let i = 0; i < contactJds.length; i++) {
    const clock = observationPlanFormatClock(contactJds[i], observerPlanet)
    if (clock.length > 0) contactParts.push(contactCodes[i] + ' ' + clock)
  }
  if (contactParts.length > 0) core.push(contactParts.join(' · '))
  const durationText = observationPlanFormatMinutes(item.durationMin, language)
  if (durationText.length > 0) core.push((zh ? '持续 ' : 'Duration ') + durationText)
  const detail: Array<string> = []
  if (item.magnitude !== undefined && Number.isFinite(item.magnitude)) {
    detail.push((zh ? '食分 ' : 'Magnitude ') + item.magnitude.toFixed(3))
  }
  if (item.minimumSeparation !== undefined && Number.isFinite(item.minimumSeparation)) {
    detail.push((zh ? '最小角距 ' : 'Min separation ') + item.minimumSeparation.toFixed(3) + '°')
  }
  const observableText = observationPlanFormatMinutes(item.observableDurationMin, language)
  if (observableText.length > 0) {
    detail.push((zh ? '本地可见 ' : 'Locally visible ') + observableText)
  }
  if (item.sunAltitude !== undefined && Number.isFinite(item.sunAltitude)) {
    detail.push((zh ? '太阳高度 ' : 'Sun altitude ') + item.sunAltitude.toFixed(1) + '°')
  }
  if (item.localVisible === true) detail.push(zh ? '当前观测点可见' : 'Visible from this site')
  else if (item.localVisible === false) detail.push(zh ? '当前观测点不可见' : 'Not visible from this site')
  return observationPlanBuildTarget({
    designation: 'Sun',
    name: 'Sun',
    nameI18n: targetDisplay,
    type: 'Planet',
    objtype: observationPlanTypeLabel('Planet', language),
    magnitude: -999,
    plannedDate: plannedDate,
    notes: observationPlanEventNotes(language, core, detail, [])
  })
}

function observationPlanTargetFromCalendarEclipse(event: AstronomyCalendarEvent,
  language: string = 'zh'): ObservationPlanTargetInput | null {
  const isSolar = event.kind === 'solar-eclipse'
  const isLunar = event.kind === 'lunar-eclipse'
  if (!isSolar && !isLunar) return null
  const jd = observationPlanFirstJd([event.jd])
  if (jd <= 0) return null
  const observerPlanet = (event.observerPlanet ?? '').trim()
  const plannedDate = observationPlanEventDate(jd, observerPlanet)
  if (plannedDate.length === 0) return null
  const zh = observationPlanIsZh(language)
  const targetDesignation = isSolar ? 'Sun' : 'Moon'
  const targetDisplay = observationPlanLocalizedBody(targetDesignation, language)
  const title = (event.title ?? '').trim().length > 0 ? String(event.title).trim()
    : observationPlanText(language, isSolar ? '日食' : '月食', isSolar ? 'Solar eclipse' : 'Lunar eclipse')
  const occulterDisplay = isSolar
    ? observationPlanLocalizedBody('Moon', language)
    : (zh ? '地球本影' : "Earth's umbra")
  const core: Array<string> = []
  core.push(title + ' · ' + occulterDisplay +
    (zh ? '遮掩' : (isSolar ? ' occults ' : ' covers ')) + targetDisplay)
  if (observationPlanNonEarth(observerPlanet)) {
    core.push((zh ? '观测星球：' : 'Observer: ') +
      observationPlanObserverLabel(observerPlanet, undefined, language))
  }
  core.push((zh ? (isSolar ? '极大 ' : '食甚 ') : (isSolar ? 'Maximum ' : 'Greatest ')) +
    observationPlanFormatDateTime(jd, observerPlanet))
  const utc = observationPlanNonEarth(observerPlanet)
  const startClock = observationPlanFormatMsClock(event.eclipseStartAt, utc)
  const endClock = observationPlanFormatMsClock(event.eclipseEndAt, utc)
  if (startClock.length > 0 || endClock.length > 0) {
    const parts: Array<string> = []
    if (startClock.length > 0) parts.push((zh ? '开始 ' : 'Start ') + startClock)
    if (endClock.length > 0) parts.push((zh ? '结束 ' : 'End ') + endClock)
    core.push(parts.join(' · '))
  }
  const detail: Array<string> = []
  const magnitude = event.eclipseMagnitude !== undefined
    ? event.eclipseMagnitude
    : (event.umbralMagnitude !== undefined ? event.umbralMagnitude
      : (event.penumbralMagnitude !== undefined ? event.penumbralMagnitude : event.magnitude))
  if (magnitude !== undefined && Number.isFinite(magnitude)) {
    detail.push((zh ? '食分 ' : 'Magnitude ') + magnitude.toFixed(3))
  }
  if (event.localMagnitude !== undefined && Number.isFinite(event.localMagnitude)) {
    detail.push((zh ? '本地食分 ' : 'Local magnitude ') + event.localMagnitude.toFixed(3))
  }
  if (event.localVisible === true) detail.push(zh ? '本地可见' : 'Locally visible')
  else if (event.localVisible === false) detail.push(zh ? '本地不可见' : 'Not visible locally')
  if (event.localMaxAlt !== undefined && Number.isFinite(event.localMaxAlt)) {
    detail.push((zh ? (isSolar ? '太阳高度 ' : '月亮高度 ')
      : (isSolar ? 'Sun altitude ' : 'Moon altitude ')) + event.localMaxAlt.toFixed(1) + '°')
  }
  return observationPlanBuildTarget({
    designation: targetDesignation,
    name: targetDesignation,
    nameI18n: targetDisplay,
    type: 'Planet',
    objtype: observationPlanTypeLabel('Planet', language),
    magnitude: -999,
    plannedDate: plannedDate,
    notes: observationPlanEventNotes(language, core, detail, [])
  })
}

export function observationPlanTargetFromCalendarEvent(event: AstronomyCalendarEvent,
  language: string = 'zh'): ObservationPlanTargetInput | null {
  if (event.occultation !== undefined) {
    const occ = event.occultation
    const sourceInfo: OccultationForecastSourceInfo = {
      provider: occ.provider,
      product: occ.product,
      version: occ.version,
      license: occ.license,
      attribution: occ.attribution,
      updatedAt: occ.updatedAt
    }
    return observationPlanTargetFromOccultationForecast(occ.item, language, sourceInfo)
  }
  if (event.satelliteTransit !== undefined) {
    const meta = event.satelliteTransit
    if (meta.resultItem !== undefined) {
      return observationPlanTargetFromSatelliteTransit(meta.resultItem, language)
    }
    const synthetic: SatelliteTransitItem = {
      id: event.id,
      kind: event.kind,
      title: event.title,
      jd: event.jd,
      observerPlanet: event.observerPlanet,
      target: event.target,
      satelliteId: meta.satelliteId,
      satelliteName: meta.satelliteName,
      durationSec: meta.durationSec,
      localVisible: meta.localVisible,
      targetAltitudeDeg: meta.targetAltitudeDeg,
      sunAltitudeDeg: meta.sunAltitudeDeg,
      separationDeg: meta.separationDeg,
      propagationSource: meta.propagationSource,
      oemActive: meta.oemActive,
      confidence: meta.confidence
    }
    return observationPlanTargetFromSatelliteTransit(synthetic, language)
  }
  if (event.kind === 'solar-eclipse' || event.kind === 'lunar-eclipse') {
    return observationPlanTargetFromCalendarEclipse(event, language)
  }
  return null
}
