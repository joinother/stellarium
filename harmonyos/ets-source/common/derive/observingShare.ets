// 观测分享卡纯视图模型：把已观测记录、主目标与地点快照装配成卡片可直接赋值的字段。
// 不依赖 I18n、store、UI 或桥；文案、显示名与类型本地化由调用方以 labels 传入，
// 便于主机单测行数/溢出/元信息/地点行等行为（§15.4 切片 2）。

import { ObservingLocationSnapshot, ObservingTargetRecord } from '../types/StellariumTypes'
import {
  formatObservedRecordFullDateTime,
  formatObservedRecordTimeForShare,
  isSimulatedObserved,
} from './observing'

export const OBSERVING_SHARE_MAX_ROWS = 5

// 分享图底部「其他观测目标」行（已观测、hero 除外、时间升序、≤5 行）。
export interface ObservingShareRow {
  key: string
  displayName: string
  metaText: string
  timeText: string
  // 模拟记录在分享卡时间旁加一个小号「模拟」标记。
  simulated: boolean
}

// 调用方提供的文案/命名钩子。全部为纯字符串函数或常量，
// 由宿主用 I18n / WutStore 实现，避免 derive 层依赖 UI 环境。
export interface ObservingShareLabels {
  simulatedSuffix: string
  loggedSuffix: string
  summary: (count: number) => string
  magnitude: (value: string) => string
  altitude: (meters: number) => string
  displayName: (record: ObservingTargetRecord) => string
  typeLabel: (record: ObservingTargetRecord) => string
  moreRows: (count: number) => string
}

export interface ObservingShareViewModel {
  heroDisplayName: string
  heroDatetimeText: string
  heroMetaText: string
  summaryText: string
  locationLine: string
  rows: ObservingShareRow[]
  overflowText: string
}

// 位置行坐标：保留两位小数，方向字母与数值分开（如 N32.06° E118.78°）。
export function observingShareCoordinateText(latitude: number, longitude: number): string {
  const latDirection = latitude >= 0 ? 'N' : 'S'
  const lonDirection = longitude >= 0 ? 'E' : 'W'
  return latDirection + Math.abs(latitude).toFixed(2) + '° ' +
    lonDirection + Math.abs(longitude).toFixed(2) + '°'
}

export function buildObservingShareViewModel(
  observed: ObservingTargetRecord[],
  hero: ObservingTargetRecord,
  location: ObservingLocationSnapshot,
  labels: ObservingShareLabels,
): ObservingShareViewModel {
  const heroSimulated = isSimulatedObserved(hero)
  const heroMeta: string[] = []
  const heroType = labels.typeLabel(hero)
  if (heroType.length > 0) heroMeta.push(heroType)
  if (hero.magnitude !== -999) heroMeta.push(labels.magnitude(hero.magnitude.toFixed(1)))
  if (hero.constellation.length > 0) heroMeta.push(hero.constellation)

  const locationParts: string[] = []
  if (location.name.length > 0) locationParts.push(location.name)
  // 海拔放在坐标前：坐标串更长，单行省略时优先保留海拔。
  const altitudeMeters = Math.round(Number.isFinite(location.altitude) ? location.altitude : 0)
  locationParts.push(labels.altitude(altitudeMeters))
  locationParts.push(observingShareCoordinateText(location.latitude, location.longitude))

  const others = observed.filter((record: ObservingTargetRecord) => record.key !== hero.key)
  const rows: ObservingShareRow[] = []
  for (const record of others.slice(0, OBSERVING_SHARE_MAX_ROWS)) {
    const meta: string[] = []
    const type = labels.typeLabel(record)
    if (type.length > 0) meta.push(type)
    if (record.magnitude !== -999) meta.push(labels.magnitude(record.magnitude.toFixed(1)))
    rows.push({
      key: record.key,
      displayName: labels.displayName(record),
      metaText: meta.join(' · '),
      timeText: formatObservedRecordTimeForShare(record),
      simulated: isSimulatedObserved(record)
    })
  }

  return {
    heroDisplayName: labels.displayName(hero),
    // “本次记录 N 条已观测”由卡片单独成行（summaryText），
    // 不再拼进元信息行，避免长语种把类型/星等/星座挤成省略号。
    heroDatetimeText: formatObservedRecordFullDateTime(hero) + ' ' +
      (heroSimulated ? labels.simulatedSuffix : labels.loggedSuffix),
    heroMetaText: heroMeta.join(' · '),
    summaryText: labels.summary(observed.length),
    locationLine: '📍 ' + locationParts.join(' · '),
    rows,
    overflowText: others.length > OBSERVING_SHARE_MAX_ROWS
      ? labels.moreRows(others.length - OBSERVING_SHARE_MAX_ROWS)
      : ''
  }
}
