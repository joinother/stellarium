// 地图场景异步计算端口：控制器只依赖此接口，Worker 实现位于 bridge/ohos。
import type { CalendarEclipseMapData } from '../state/AstronomyCalendarEvent'
import type { OccultationEvent } from '../common/derive/occultationEvents'
import type { OccultationMapOverlay } from '../common/derive/occultationMap'

export interface MapSceneComputeRequest {
  requestId: number
  kind: string
  data?: CalendarEclipseMapData
  events?: Array<OccultationEvent>
  selectedId?: string
  filter?: string
  language?: string
  observerRadiusKm?: number
}

export interface MapSceneComputeResponse {
  requestId: number
  ok: boolean
  scene?: OccultationMapOverlay
  error?: string
}

export interface MapSceneComputePort {
  compute(request: MapSceneComputeRequest,
    onResult: (response: MapSceneComputeResponse) => void,
    onError: () => void): void
}
