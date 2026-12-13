import { ObservingPlannerController } from './ObservingPlannerController'
import { ObservingShareSourcePort } from './ObservingShareController'
import { ObservationLogStore } from '../state/ObservationLogStore'
import { ObservationExportResponse, ObservationLogEntry } from '../common/types/StellariumTypes'

// 分享域与记录域的窄适配：分享控制器只看到列表名/条目/导出文本。
export class ObservingShareSourceAdapter implements ObservingShareSourcePort {
  private planner: ObservingPlannerController
  private logStore: ObservationLogStore

  constructor(planner: ObservingPlannerController, logStore: ObservationLogStore) {
    this.planner = planner
    this.logStore = logStore
  }

  listName(listId: string): string {
    const list = this.logStore.listById(listId)
    return list !== null ? list.name : ''
  }

  entriesFor(listId: string, onDone: (entries: ObservationLogEntry[]) => void): void {
    this.planner.entriesFor(listId, onDone)
  }

  exportSol(listId: string, onDone: (content: string | null) => void): void {
    this.planner.exportList(false, listId, (response: ObservationExportResponse | null): void => {
      onDone(response !== null && response.content !== undefined ? response.content : null)
    })
  }
}
