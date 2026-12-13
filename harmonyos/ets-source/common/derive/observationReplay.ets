// 观测记录复现载荷纯函数：把一条记录转换为原生 replayObservation 的输入。
// 不 import store/UI；TLE 只使用结构化 ohos.tle。

import { ObservationLogEntry } from '../types/StellariumTypes'
import { observationEntryTle, ObservationTle } from './observationInput'

export interface ObservationReplayTarget {
  designation: string
  name: string
  nameI18n: string
  type: string
  objtype: string
  ra: string
  dec: string
}

export interface ObservationReplayPayload {
  jd: number
  locationLine: string
  landscapeID: string
  fov: number
  target: ObservationReplayTarget
  tle?: ObservationTle
}

export function buildObservationReplayPayload(entry: ObservationLogEntry): ObservationReplayPayload | null {
  if (!Number.isFinite(entry.jd) || entry.jd <= 0) return null
  if (entry.location.trim().length === 0) return null
  const payload: ObservationReplayPayload = {
    jd: entry.jd,
    locationLine: entry.location,
    landscapeID: entry.landscapeID.length > 0 ? entry.landscapeID : '',
    // fov <= 0 表示记录没有有效视场；由原生保持当前 FOV。
    fov: Number.isFinite(entry.fov) && entry.fov > 0 ? entry.fov : 0,
    target: {
      designation: entry.designation,
      name: entry.name,
      nameI18n: entry.nameI18n,
      type: entry.type,
      objtype: entry.objtype,
      ra: entry.ra,
      dec: entry.dec
    }
  }
  const tle = observationEntryTle(entry.tleLine1, entry.tleLine2)
  if (tle !== null) payload.tle = tle
  return payload
}
