// 观测计划纯函数：目标身份、摘要文案与历史时间格式化。
// 不 import store/UI，不持有可变状态。
import { ObservationLogEntry, ObservationPlanTargetInput, WutTarget } from '../types/StellariumTypes'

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
