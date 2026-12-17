// 星空文化 / 杂项纯函数。
// 依据计划 §14.2 轨道 A1-4，逐字从 pages/MainWindowNativeNode.ets 的私有方法迁出。
// 这些函数零 this、零 IO、零桥、零 store 依赖，只依赖入参、静态 I18n 查表与纯计算；
// 宿主与 panels 直连本模块（§14.8 规则 6：不 import store）。

import { I18n } from '../../pages/I18n'
import { AR_FEATURE_ENABLED, DEV_TOOLS_ENABLED, WIDGETS_FEATURE_ENABLED } from '../config/OhosFeatureFlags'
import { ObservingTargetRecord } from '../types/StellariumTypes'

// CLI 允许的面板名白名单（openUiPanel 命令用）。
// devTools / ar / widgets 均受编译开关门控。
export function isCliPanelName(panel: string): boolean {
  if (panel === 'devTools') return DEV_TOOLS_ENABLED
  if (panel === 'ar') return AR_FEATURE_ENABLED
  if (panel === 'widgets') return WIDGETS_FEATURE_ENABLED
  return [
    'search', 'time', 'quick', 'place', 'layers', 'more', 'observeHub', 'dataHub', 'automationHub',
    'observing', 'oculars', 'angleMeasure', 'navStars', 'polarScope', 'telescope',
    'astro', 'calendar', 'widgets', 'satellites', 'meteorshowers', 'scenery3d', 'catalogs', 'settings', 'tools',
    'calendars',
    'scripts', 'commands', 'audio', 'skyCultureMaker', 'mosaicCamera', 'nebulaTextures', 'help',
    'minorBodies', 'nomenclature',
    'settingsInformation', 'settingsExtra', 'settingsTime', 'settingsPrivacy', 'settingsPlugins', 'ar'
  ].includes(panel)
}

// panelContent 七个分组 builder 实际渲染的面板名（在 CLI 白名单之外但由宿主子面板
// 打开）。拆分后每个分组都会执行，兜底页只允许在这些名称之外渲染，否则每个面板
// 底部都会再渲染一整页「配置（旧版）」。
const PANEL_CONTENT_EXTRA_NAMES: string[] = [
  'archaeoLines', 'calendars', 'object', 'pointerCoordinates', 'settings_quick_legacy'
]

export function isPanelContentHandled(panel: string): boolean {
  return isCliPanelName(panel) || PANEL_CONTENT_EXTRA_NAMES.includes(panel)
}

// 解析持久化的观测清单 JSON 字符串：只保留非空字符串、去重。
export function parseObservingList(value: string): string[] {
  try {
    const parsed: string[] = JSON.parse(value) as string[]
    if (!Array.isArray(parsed)) return []
    return parsed.filter((item: string) => typeof item === 'string' && item.trim().length > 0)
      .map((item: string) => item.trim())
      .filter((item: string, index: number, items: string[]) => items.indexOf(item) === index)
  } catch (e) {
    return []
  }
}

// 观测列表解析结果：records/heroKey 为归一后的记录；oldFormat 表示输入还是
// 旧版 string[]，调用方应把结果立即写回新版负载。
export interface ParsedObservingRecords {
  records: ObservingTargetRecord[]
  heroKey: string
  oldFormat: boolean
}

function observingRawString(raw: Record<string, Object>, field: string, fallback: string): string {
  const value = raw[field]
  return typeof value === 'string' ? value : fallback
}

function observingRawNumber(raw: Record<string, Object>, field: string, fallback: number): number {
  const value = raw[field]
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback
}

function observingRawBoolean(raw: Record<string, Object>, field: string, fallback: boolean): boolean {
  const value = raw[field]
  return typeof value === 'boolean' ? value : fallback
}

// 旧版 string[] 元素 → 完整记录（字段缺省见 OBSERVING-LIST-RECORD-SHARE.md §3.2）。
export function observingRecordFromLegacyName(name: string): ObservingTargetRecord {
  return {
    key: name,
    englishName: name,
    displayName: '',
    custom: false,
    designation: name,
    catalogId: '',
    objectType: '',
    objectTypeI18n: '',
    magnitude: -999,
    constellation: '',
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
    addedAt: 0,
    heroImagePath: ''
  }
}

// 新格式对象逐字段校验后归一；缺失字段用安全默认值。
export function observingRecordFromRaw(raw: Record<string, Object>): ObservingTargetRecord | null {
  const englishName = observingRawString(raw, 'englishName', '').trim()
  const displayName = observingRawString(raw, 'displayName', '')
  let key = observingRawString(raw, 'key', '').trim()
  if (key.length === 0) key = englishName.length > 0 ? englishName : displayName.trim()
  if (key.length === 0) return null
  const catalogId = observingRawString(raw, 'catalogId', '')
  const custom = observingRawBoolean(raw, 'custom', key.startsWith('custom:'))
  const magnitude = observingRawNumber(raw, 'magnitude', -999)
  const observedAtRaw = observingRawNumber(raw, 'observedAt', -1)
  const coordSourceRaw = observingRawString(raw, 'coordSource', 'none')
  const coordSource = coordSourceRaw === 'j2000' || coordSourceRaw === 'date' || coordSourceRaw === 'hourangle'
    ? coordSourceRaw : 'none'
  const designation = observingRawString(raw, 'designation', '')
  const observedLatitude = observingRawNumber(raw, 'observedLatitude', 0)
  const observedLongitude = observingRawNumber(raw, 'observedLongitude', 0)
  const hasObservedLocation = observingRawBoolean(raw, 'hasObservedLocation', false) &&
    Number.isFinite(observedLatitude) && observedLatitude >= -90 && observedLatitude <= 90 &&
    Number.isFinite(observedLongitude) && observedLongitude >= -180 && observedLongitude <= 180
  return {
    key: key,
    englishName: englishName,
    displayName: displayName,
    custom: custom,
    designation: designation.length > 0 ? designation : (catalogId.length > 0 ? catalogId : (englishName.length > 0 ? englishName : displayName)),
    catalogId: catalogId,
    objectType: observingRawString(raw, 'objectType', ''),
    objectTypeI18n: observingRawString(raw, 'objectTypeI18n', ''),
    magnitude: magnitude,
    constellation: observingRawString(raw, 'constellation', ''),
    raHours: observingRawNumber(raw, 'raHours', 0),
    decDegrees: observingRawNumber(raw, 'decDegrees', 0),
    hasManualCoords: observingRawBoolean(raw, 'hasManualCoords', false),
    coordSource: coordSource,
    observedAt: observedAtRaw >= 0 ? observedAtRaw : -1,
    observedAtOffsetMinutes: observingRawNumber(raw, 'observedAtOffsetMinutes', -1),
    observedTimeZone: observingRawString(raw, 'observedTimeZone', ''),
    observedJd: observingRawNumber(raw, 'observedJd', -1),
    observedTimeMode: observingRawString(raw, 'observedTimeMode', '') === 'simulated' ? 'simulated' : 'live',
    hasObservedLocation: hasObservedLocation,
    observedLatitude: observedLatitude,
    observedLongitude: observedLongitude,
    observedAltitude: observingRawNumber(raw, 'observedAltitude', 0),
    observedLocationName: observingRawString(raw, 'observedLocationName', ''),
    observedPlanet: observingRawString(raw, 'observedPlanet', ''),
    notes: observingRawString(raw, 'notes', ''),
    addedAt: observingRawNumber(raw, 'addedAt', 0),
    heroImagePath: observingRawString(raw, 'heroImagePath', '')
  }
}

// 解析观测列表持久化负载：同时接受旧版 string[] 与新版
// { version: 1, records: [...], heroKey: '' }。无法识别的元素跳过而不抛错。
export function parseObservingRecords(value: string): ParsedObservingRecords {
  try {
    const parsed = JSON.parse(value) as Object
    if (Array.isArray(parsed)) {
      const names = parseObservingList(value)
      return {
        records: names.map((name: string) => observingRecordFromLegacyName(name)),
        heroKey: '',
        oldFormat: true
      }
    }
    if (parsed === null || typeof parsed !== 'object') {
      return { records: [], heroKey: '', oldFormat: false }
    }
    const payload = parsed as Record<string, Object>
    const rawRecords = payload['records']
    const records: ObservingTargetRecord[] = []
    if (Array.isArray(rawRecords)) {
      for (const item of rawRecords as Object[]) {
        if (item === null || typeof item !== 'object') continue
        const record = observingRecordFromRaw(item as Record<string, Object>)
        if (record === null) continue
        if (records.some((existing: ObservingTargetRecord) => existing.key === record.key)) continue
        records.push(record)
      }
    }
    const heroKeyRaw = payload['heroKey']
    return {
      records: records,
      heroKey: typeof heroKeyRaw === 'string' ? heroKeyRaw : '',
      oldFormat: false
    }
  } catch (e) {
    return { records: [], heroKey: '', oldFormat: false }
  }
}

// 过滤掉只读查询与连续视图命令，以及录制自身的管理命令。
export function isRecordable(name: string): boolean {
  if (name.startsWith('get') || name.startsWith('list') || name.startsWith('is') || name.startsWith('selftest'))
    return false
  const skip = ['dragView', 'panBy', 'zoomBy', 'setGyroView', 'gyroDiagnostic',
    'beginGyroViewTransition', 'cancelGyroViewTransition', 'saveRecording',
    'loadRecording', 'listRecordings', 'deleteRecording', 'startRecording', 'stopRecording']
  return !skip.includes(name)
}

// 信息窗自定义掩码：字段键 → 位。
export function informationMaskBit(key: string): number {
  switch (key) {
    case 'name': return 1
    case 'catalog': return 2
    case 'magnitude': return 4
    case 'raJ2000': return 8
    case 'raOfDate': return 16
    case 'altAz': return 32
    case 'distance': return 64
    case 'elongation': return 128
    case 'size': return 256
    case 'velocity': return 512
    case 'properMotion': return 1024
    case 'extra': return 2048
    case 'hourAngle': return 4096
    case 'absoluteMagnitude': return 8192
    case 'galactic': return 16384
    case 'supergalactic': return 32768
    case 'otherCoordinates': return 65536
    case 'objectType': return 131072
    case 'eclipticJ2000': return 262144
    case 'eclipticOfDate': return 524288
    case 'constellation': return 1048576
    case 'culturalConstellation': return 2097152
    case 'siderealTime': return 4194304
    case 'riseTransitSet': return 8388608
    case 'solarLunar': return 16777216
    default: return 0
  }
}

// 抖动（dithering）模式值 → 界面标签。
export function configDitheringLabel(value: string): string {
  if (value.toLowerCase() === 'disabled') return '关闭'
  if (value.toLowerCase() === 'color565') return '5/6/5 位'
  if (value.toLowerCase() === 'color666') return '6/6/6 位'
  return '8/8/8 位'
}

// CSV 单元格转义：整体加双引号，内部双引号翻倍。
export function csvCell(value: string | number | boolean | undefined): string {
  const text = value === undefined ? '' : String(value)
  return '"' + text.replace(/"/g, '""') + '"'
}

// 星空文化解说文本清洗：去 BOM/替换字符/制表符与残留 Markdown 标记、把省略号行归一为换行、压缩多余空行。
export function cleanSkyCultureNarration(text: string): string {
  return text
    .replace(/[\uFEFF\uFFFD\uFFFC]/g, '')
    .replace(/\t+/g, ' ')
    .replace(/!\[[^\]]*\]\([^)]*\)/g, '')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/<\/?notr\b[^>]*>/gi, '')
    .replace(/\[#([0-9]+)\]/g, '[$1]')
    .replace(/^[ \t]*#{1,6}[ \t]+/gm, '')
    .replace(/\*\*([^*\n]{1,140}?)\*\*/g, '$1')
    .replace(/__([^_\n]{1,140}?)__/g, '$1')
    .replace(/\*\*/g, '')
    .replace(/(^|[^A-Za-z0-9])_([^_\n]{1,100}?)_(?![A-Za-z0-9])/g, '$1$2')
    .replace(/_([^_\n]{0,100}[\u3000-\u9FFF\uFF00-\uFFEF][^_\n]{0,100})_/g, '$1')
    .replace(/([\u3000-\u9FFF\uFF00-\uFFEF])_(?=\S)/g, '$1')
    .replace(/\*([^*\n]{1,100}?)\*/g, '$1')
    .replace(/\s*\.\s*\.\s*\.\s*/g, '\n')
    .replace(/[ ]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
}

// 星空文化描述文本清洗：去 BOM/替换字符/制表符与残留 Markdown 强调符、去行尾空白、压缩多余空行。
export function cleanSkyCultureDescription(text: string): string {
  return text
    .replace(/[\uFEFF\uFFFD\uFFFC]/g, '')
    .replace(/\t+/g, ' ')
    .replace(/<\/?notr\b[^>]*>/gi, '')
    .replace(/\[#([0-9]+)\]/g, '[$1]')
    .replace(/\*\*([^*\n]{1,140}?)\*\*/g, '$1')
    .replace(/__([^_\n]{1,140}?)__/g, '$1')
    .replace(/\*\*/g, '')
    .replace(/(^|[^A-Za-z0-9])_([^_\n]{1,100}?)_(?![A-Za-z0-9])/g, '$1$2')
    .replace(/_([^_\n]{0,100}[\u3000-\u9FFF\uFF00-\uFFEF][^_\n]{0,100})_/g, '$1')
    .replace(/([\u3000-\u9FFF\uFF00-\uFFEF])_(?=\S)/g, '$1')
    .replace(/\*([^*\n]{1,100}?)\*/g, '$1')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
}

// 星空文化插图相对路径安全校验（防目录穿越、限定图片扩展名）。
export function isSafeSkyCultureArtPath(rawPath: string): boolean {
  if (!rawPath.startsWith('skycultures/')) return false
  const parts = rawPath.split('/')
  if (parts.length < 4 || parts[0] !== 'skycultures' || parts[2] !== 'illustrations') return false
  for (const part of parts) {
    if (part.length === 0 || part === '.' || part === '..' || part.indexOf('\\') >= 0) return false
  }
  return /\.(?:png|jpe?g|webp)$/i.test(parts[parts.length - 1])
}

// 时间速率 → 人类可读标签（暂停 / Nx / 分每秒 等）。
export function formatRate(rate: number): string {
  if (rate === 0 || Math.abs(rate) < 1e-18) {
    return I18n.t('msg_paused')
  }
  const secPerDay = 86400.0
  const absRate = Math.abs(rate)
  const sign = rate > 0 ? '' : '-'
  // Map common speeds to human-readable labels
  interface SpeedLabel { limit: number; label: string }
  const thresholds: SpeedLabel[] = [
    { limit: 60.0 / secPerDay,     label: '1分/秒' } as SpeedLabel,
    { limit: 600.0 / secPerDay,    label: '10分/秒' } as SpeedLabel,
    { limit: 3600.0 / secPerDay,   label: '1时/秒' } as SpeedLabel,
    { limit: 1.0,                  label: '1天/秒' } as SpeedLabel,
    { limit: 10.0,                 label: '10天/秒' } as SpeedLabel,
  ] as SpeedLabel[]
  if (Math.abs(absRate - 1.0 / secPerDay) < 0.0000001) { return sign + '1x' }
  let speedLabel: string = ''
  for (const t of thresholds) {
    if (Math.abs(absRate - t.limit) <= t.limit * 0.03) { speedLabel = t.label; break }
  }
  if (speedLabel.length > 0) { return sign + speedLabel }
  const mult: number = absRate * secPerDay
  if (mult >= 86400) { return sign + (mult / 86400).toFixed(0) + '天/秒' }
  if (mult >= 3600) { return sign + (mult / 3600).toFixed(0) + '时/秒' }
  if (mult >= 60) { return sign + (mult / 60).toFixed(0) + '分/秒' }
  return sign + Math.max(1, Math.round(mult)).toString() + 'x'
}
