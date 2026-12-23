// TaskPool 并发入口：只调用纯派生模块，参数/返回为可序列化的普通对象。
import { MapSceneComputeRequest, MapSceneComputeResponse } from './MapSceneComputePort'
import { buildEclipseMapScene } from '../common/derive/eclipseMapScene'
import { ALL_OCCULTATION_MAP_LAYERS, OccultationMapOverlay, occultationMapOverlay } from '../common/derive/occultationMap'

@Concurrent
export function computeMapScene(request: MapSceneComputeRequest): MapSceneComputeResponse {
  try {
    let scene: OccultationMapOverlay | undefined = undefined
    if (request.kind === 'eclipse' && request.data !== undefined) {
      scene = buildEclipseMapScene(request.data)
    } else if (request.kind === 'overlay' && Array.isArray(request.events)) {
      scene = occultationMapOverlay(request.events, request.selectedId ?? '', request.filter ?? 'all',
        ALL_OCCULTATION_MAP_LAYERS, request.language ?? 'zh', request.observerRadiusKm ?? 0)
    }
    if (scene === undefined) throw new Error('unsupported map scene request')
    return { requestId: request.requestId, ok: true, scene: scene }
  } catch (error) {
    return { requestId: request.requestId, ok: false, error: (error as Error).message }
  }
}
