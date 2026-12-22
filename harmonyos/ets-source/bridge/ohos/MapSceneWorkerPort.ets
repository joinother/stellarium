// 地图场景异步计算端口实现：使用 TaskPool 执行纯派生场景构建，避免占用 UI 线程。
import { taskpool } from '@kit.ArkTS'
import {
  MapSceneComputePort,
  MapSceneComputeRequest,
  MapSceneComputeResponse
} from '../../capability/MapSceneComputePort'
import { computeMapScene } from '../../capability/MapSceneConcurrent'

export class MapSceneWorkerPort implements MapSceneComputePort {
  compute(request: MapSceneComputeRequest,
    onResult: (response: MapSceneComputeResponse) => void,
    onError: () => void): void {
    try {
      // ArkUI 状态对象可能是 Proxy；TaskPool 参数必须是可序列化的普通对象。
      const plain = JSON.parse(JSON.stringify(request)) as MapSceneComputeRequest
      const task = new taskpool.Task(computeMapScene, plain)
      taskpool.execute(task).then((result: Object): void => {
        const response = result as MapSceneComputeResponse
        if (response !== undefined && response !== null && typeof response.requestId === 'number') {
          onResult(response)
        } else {
          onError()
        }
      }).catch((): void => {
        onError()
      })
    } catch (_err) {
      onError()
    }
  }
}
