import {
  ObservationEntriesResponse,
  ObservationLogEntry,
  ObservationLogList,
  ObservationPlannerStateResponse,
  ObservationListsResponse
} from '../common/types/StellariumTypes'

// 观测记录域状态：多列表；每个条目是一次观测事件，同一目标可重复出现。
// 列表摘要用于选择/管理，entries 为当前查看列表的完整快照。
@Observed
export class ObservationLogStore {
  lists: ObservationLogList[] = []
  defaultListId: string = ''
  entries: ObservationLogEntry[] = []
  loaded: boolean = false
  error: string = ''

  applyState(response: ObservationPlannerStateResponse): void {
    if (response.lists !== undefined) this.lists = response.lists
    if (response.defaultListId !== undefined) this.defaultListId = response.defaultListId
    if (response.activeList !== undefined && response.activeList.entries !== undefined) {
      this.entries = response.activeList.entries
    }
    this.loaded = response.ok === true
    this.error = response.ok === true ? '' : (response.error ?? '')
  }

  applyLists(response: ObservationListsResponse): void {
    if (response.lists !== undefined) this.lists = response.lists
    if (response.defaultListId !== undefined) this.defaultListId = response.defaultListId
    if (response.list !== undefined) this.replaceList(response.list)
    this.loaded = response.ok === true
    this.error = response.ok === true ? '' : (response.error ?? '')
  }

  applyEntries(response: ObservationEntriesResponse): void {
    if (response.list !== undefined) {
      this.replaceList(response.list)
      if (response.list.entries !== undefined) this.entries = response.list.entries
    }
    this.loaded = response.ok === true
    this.error = response.ok === true ? '' : (response.error ?? '')
  }

  replaceList(list: ObservationLogList): void {
    const next: ObservationLogList[] = this.lists.map((item: ObservationLogList) => item.id === list.id ? list : item)
    if (!next.some((item: ObservationLogList) => item.id === list.id)) next.push(list)
    this.lists = next
  }

  listById(id: string): ObservationLogList | null {
    for (const list of this.lists) {
      if (list.id === id) return list
    }
    return null
  }

  entryCount(): number {
    let count = 0
    for (const list of this.lists) count += list.entryCount
    return count
  }

  newestFirst(): ObservationLogEntry[] {
    return this.entries.slice().sort((a: ObservationLogEntry, b: ObservationLogEntry) => {
      if (a.jd !== b.jd) return a.jd > b.jd ? -1 : 1
      return 0
    })
  }
}
