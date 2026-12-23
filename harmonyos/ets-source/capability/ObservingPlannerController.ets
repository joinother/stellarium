import { CommandPort } from '../bridge/CommandPort'
import { ObservationLogStore } from '../state/ObservationLogStore'
import { ObservationPlanStore } from '../state/ObservationPlanStore'
import {
  ObservationEntriesResponse,
  ObservationEntryResponse,
  ObservationExportResponse,
  ObservationHistoryEntry,
  ObservationHistoryResponse,
  ObservationImportResponse,
  ObservationListsResponse,
  ObservationLogEntry,
  ObservationMigrationResponse,
  ObservationPlan,
  ObservationPlannerStateResponse,
  ObservationPlansResponse,
  ObservationPlanTargetInput,
  ObservationRecordDraft,
  ObservationRecordInput,
  StellariumBridgeResponse
} from '../common/types/StellariumTypes'
import {
  observationEntryCoordinate,
  observationPlanEntryLocationName,
  observationPlanTargetKey,
  replaceObservationLocationName
} from '../common/derive/observingPlan'
import { observationTargetIsSatellite, observationTleTargetMatches } from '../common/derive/observationInput'
import { I18n } from './I18n'

// 记录草稿的追加载荷：打开记录页时由 C++ 采集 jd/地点/J2000 坐标；
// 手绘坐标目标额外带上计划里的星等，避免继承当前选中天体。
interface ObservationDraftAppendPayload {
  listId: string
  target: ObservationPlanTargetInput
  addToPlan: boolean
  magnitude?: string
}

// 跨列表保存时按采集时刻原样搬移草稿，而不是重新采集。
interface ObservationMoveTarget {
  designation: string
  name: string
  nameI18n: string
  type: string
  objtype: string
  constellation: string
  ra: string
  dec: string
}

interface ObservationMovePayload {
  listId: string
  target: ObservationMoveTarget
  addToPlan: boolean
  jd: number
  locationLine: string
  landscapeID: string
  fov: number
  timeMode: string
  notes: string
  magnitude: string
  isVisibleMarker: boolean
}

// 观测计划/记录控制器：只依赖 CommandPort 与两个 store，不 import ArkUI/NAPI。
// C++ 插件负责采集观测时刻、地点行、J2000 坐标与摘要；控制器只组装命令与刷新快照。
export interface ObservingPlannerHostHooks {
  ensureObservingPanel(): void
  flashHint(text: string): void
  // 目标无法在星图中选中且没有手绘坐标时不创建记录。
  recordUnavailable?: () => void
  // 历史记录“当前位置”回填：坐标匹配当前 GPS 精修点或离线最近城市。
  resolveObservationLocation?: (latitude: number, longitude: number) => string
}

export class ObservingPlannerController {
  private port: CommandPort | null = null
  private planStore: ObservationPlanStore | null = null
  private logStore: ObservationLogStore | null = null
  private hooks: ObservingPlannerHostHooks | null = null
  private loadSequence: number = 0
  private pendingRecord: ObservationRecordDraft | null = null
  private repairedEntryLocationIds: Set<string> = new Set()
  private repairingEntryLocations: boolean = false

  attach(port: CommandPort, planStore: ObservationPlanStore, logStore: ObservationLogStore,
    hooks: ObservingPlannerHostHooks): void {
    this.port = port
    this.planStore = planStore
    this.logStore = logStore
    this.hooks = hooks
  }

  private requirePort(): CommandPort | null {
    return this.port
  }

  private requestReady(name: string, payload: string,
    onOk: (response: StellariumBridgeResponse) => void): boolean {
    const port = this.requirePort()
    if (port === null) return false
    port.requestWhenReady(name, payload, onOk, (failed) => {
      this.notify(failed.error !== undefined ? failed.error : '')
    }, 0, 200, 60)
    return true
  }

  private notify(text: string = ''): void {
    if (text.length > 0 && this.hooks !== null) this.hooks.flashHint(text)
  }

  private applyState(response: ObservationPlannerStateResponse): boolean {
    const planStore = this.planStore
    const logStore = this.logStore
    if (planStore !== null) planStore.applyState(response)
    if (logStore !== null) logStore.applyState(response)
    return response.ok === true
  }

  load(): boolean {
    const port = this.requirePort()
    if (port === null) return false
    const sequence = ++this.loadSequence
    // 唯一 payload 让桥的 consume-on-read 缓存不复用旧快照；命令本身忽略该字段。
    const refreshPayload = JSON.stringify({ nonce: sequence })
    const response = port.request('getObservingPlannerState', refreshPayload) as ObservationPlannerStateResponse
    if (response.ok === true) return this.applyState(response)
    if (response.pending === true || response.error === 'pending') {
      // 面板可能在插桩初始化完成前打开；保留空态而不是把 "pending" 当成错误显示。
      port.requestWhenReady('getObservingPlannerState', refreshPayload, (ready) => {
        if (sequence === this.loadSequence) {
          this.applyState(ready as ObservationPlannerStateResponse)
        }
      }, () => {}, 0, 200, 60)
    }
    return false
  }

  loadPlans(): boolean {
    return this.requestReady('getObservationPlans', '', (raw) => {
      const response = raw as ObservationPlansResponse
      if (this.planStore !== null) this.planStore.applyPlans(response)
    })
  }

  createPlan(name: string, description: string = ''): boolean {
    return this.requestReady('createObservationPlan',
      JSON.stringify({ name: name, description: description }), (raw) => {
        const response = raw as ObservationPlansResponse
        if (this.planStore !== null) this.planStore.applyPlans(response)
        if (response.ok === true && response.plan !== undefined) this.setActivePlan(response.plan.id)
      })
  }

  updatePlan(id: string, name: string, description: string = ''): boolean {
    return this.requestReady('updateObservationPlan',
      JSON.stringify({ id: id, name: name, description: description }), (raw) => {
        const response = raw as ObservationPlansResponse
        if (this.planStore !== null) this.planStore.applyPlans(response)
      })
  }

  deletePlan(id: string): boolean {
    return this.requestReady('deleteObservationPlan', JSON.stringify({ id: id }), () => {
      this.load()
    })
  }

  setActivePlan(id: string): boolean {
    return this.requestReady('setActiveObservationPlan', JSON.stringify({ id: id }), (raw) => {
      const response = raw as ObservationPlansResponse
      if (this.planStore !== null && response.activePlanId !== undefined) {
        this.planStore.activePlanId = response.activePlanId
      }
    })
  }

  addTarget(target: ObservationPlanTargetInput): boolean {
    return this.requestReady('addPlanTarget', JSON.stringify({ target: target }), () => {
      this.load()
    })
  }

  updateTarget(targetKey: string, target: ObservationPlanTargetInput): boolean {
    return this.requestReady('updatePlanTarget',
      JSON.stringify({ targetKey: targetKey, target: target }), () => {
        this.load()
      })
  }

  // 天象单条导入：目标为凌/被掩天体，备注写预报信息；同一活动计划内已有同 key
  // 目标时只更新计划日期与备注并保留优先级，不新增事件级字段或自有存储。
  importEventTarget(target: ObservationPlanTargetInput): boolean {
    const planStore = this.planStore
    if (planStore === null) return false
    const designation = (target.designation ?? '').trim()
    const name = (target.name ?? '').trim()
    if (designation.length === 0 && name.length === 0) {
      this.notify(I18n.t('obs_plan_import_failed'))
      return false
    }
    const plannedDate = (target.plannedDate ?? '').trim()
    if (plannedDate.length === 0) {
      this.notify(I18n.t('obs_plan_import_failed'))
      return false
    }
    // 导入前同步一次权威快照：面板未打开过时 store 可能尚未水合，
    // 或优先级/备注刚由其他入口更新，避免误报无计划或覆盖旧优先级。
    this.load()
    const activePlan = planStore.activePlan()
    if (activePlan !== null) return this.importTargetIntoPlan(target, activePlan)
    // 桥/引擎暂忙或快照尚未到达时，不立即判定“无计划”，等快照就绪后再执行一次。
    let settled = false
    let outcome = true
    this.requestReady('getObservingPlannerState',
      JSON.stringify({ nonce: 'import-' + (this.loadSequence + 1).toString() }), (raw) => {
        const response = raw as ObservationPlannerStateResponse
        this.applyState(response)
        settled = true
        const plan = planStore.activePlan()
        if (plan === null) {
          outcome = false
          this.notify(I18n.t('obs_plan_import_no_plan'))
          return
        }
        outcome = this.importTargetIntoPlan(target, plan)
      })
    return settled ? outcome : true
  }

  private importTargetIntoPlan(target: ObservationPlanTargetInput, activePlan: ObservationPlan): boolean {
    const designation = (target.designation ?? '').trim()
    const name = (target.name ?? '').trim()
    const plannedDate = (target.plannedDate ?? '').trim()
    const key = observationPlanTargetKey(target.type ?? '', designation.length > 0 ? designation : name)
    let existingKey = ''
    let existingPriority = ''
    const targets = activePlan.targets
    for (let i = 0; i < targets.length; i++) {
      const item = targets[i]
      const itemDesignation = item.designation.length > 0 ? item.designation : item.name
      if (observationPlanTargetKey(item.type, itemDesignation) === key) {
        existingKey = item.targetKey.length > 0 ? item.targetKey : key
        existingPriority = item.priority
        break
      }
    }
    if (existingKey.length > 0) {
      const update: ObservationPlanTargetInput = {
        plannedDate: plannedDate,
        notes: target.notes ?? ''
      }
      // 非空时显式回传以保留优先级；为空时省略字段，让 C++ 保留已有优先级，
      // 避免快照尚未同步时用空值覆盖。
      if (existingPriority.length > 0) update.priority = existingPriority
      const updated = this.updateTarget(existingKey, update)
      this.notify(I18n.t(updated ? 'obs_plan_import_updated' : 'obs_plan_import_failed'))
      return updated
    }
    const added = this.addTarget(target)
    this.notify(I18n.t(added ? 'obs_plan_import_added' : 'obs_plan_import_failed'))
    return added
  }

  removeTarget(targetKey: string): boolean {
    return this.requestReady('removePlanTarget', JSON.stringify({ targetKey: targetKey }), () => {
      this.load()
    })
  }

  loadLists(): boolean {
    return this.requestReady('getObservationLists', '', (raw) => {
      const response = raw as ObservationListsResponse
      if (this.logStore !== null) this.logStore.applyLists(response)
    })
  }

  createList(name: string, description: string = ''): boolean {
    return this.requestReady('createObservationList',
      JSON.stringify({ name: name, description: description }), () => {
        this.load()
      })
  }

  renameList(id: string, name: string, description: string = ''): boolean {
    return this.requestReady('renameObservationList',
      JSON.stringify({ id: id, name: name, description: description }), () => {
        this.load()
      })
  }

  deleteList(id: string): boolean {
    return this.requestReady('deleteObservationList', JSON.stringify({ id: id }), () => {
      this.load()
    })
  }

  loadEntries(listId: string = ''): boolean {
    return this.requestReady('getObservationEntries',
      listId.length > 0 ? JSON.stringify({ listId: listId }) : '', (raw) => {
        const response = raw as ObservationEntriesResponse
        if (this.logStore !== null) this.logStore.applyEntries(response)
        const entries = response.list !== undefined && response.list.entries !== undefined
          ? response.list.entries : []
        this.repairEntryLocations(listId, entries)
      })
  }

  // 历史“当前位置”回填：每条只尝试一次；逐条 update 后统一重载列表。
  // 回填期间 updateEntryLocation() 触发的中间 loadEntries 不再递归进入这里。
  private repairEntryLocations(listId: string, entries: ObservationLogEntry[]): void {
    if (this.repairingEntryLocations) return
    const resolve = this.hooks !== null ? this.hooks.resolveObservationLocation : undefined
    if (resolve === undefined) return
    const generic = I18n.t('m_current_location')
    const entryIds: string[] = []
    const lines: string[] = []
    for (const entry of entries) {
      if (this.repairedEntryLocationIds.has(entry.entryId)) continue
      this.repairedEntryLocationIds.add(entry.entryId)
      const current = observationPlanEntryLocationName(entry)
      if (current.length > 0 && current !== generic) continue
      if (entry.planet !== undefined && entry.planet.length > 0 && entry.planet !== 'Earth') continue
      const latitude = observationEntryCoordinate(entry.location, 5, 'N', 'S')
      const longitude = observationEntryCoordinate(entry.location, 6, 'E', 'W')
      if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) continue
      const name = resolve(latitude, longitude)
      if (name.length === 0) continue
      const line = replaceObservationLocationName(entry.location, name)
      if (line === entry.location) continue
      entryIds.push(entry.entryId)
      lines.push(line)
    }
    if (entryIds.length === 0) return
    this.repairingEntryLocations = true
    const step = (index: number): void => {
      if (index >= entryIds.length) {
        this.repairingEntryLocations = false
        this.loadEntries(listId)
        return
      }
      this.updateEntryLocation(listId, entryIds[index], lines[index],
        (): void => { setTimeout(() => { step(index + 1) }, 0) })
    }
    setTimeout(() => { step(0) }, 0)
  }

  // 只替换条目的地点行（历史“当前位置”回填）；其余字段由 C++ 保留。
  updateEntryLocation(listId: string, entryId: string, locationLine: string,
    onDone?: () => void): boolean {
    const port = this.requirePort()
    if (port === null) return false
    port.requestWhenReady('updateObservationEntry',
      JSON.stringify({ listId: listId, entryId: entryId, locationLine: locationLine }),
      (): void => {
        this.loadEntries(listId)
        if (onDone !== undefined) onDone()
      },
      (): void => { if (onDone !== undefined) onDone() }, 0, 200, 60)
    return true
  }

  // 记录草稿创建后补写结构化 TLE（ohos.tle）；失败不阻塞表单。
  updateEntryTle(listId: string, entryId: string, line1: string, line2: string,
    onDone?: () => void): boolean {
    const port = this.requirePort()
    if (port === null) return false
    port.requestWhenReady('updateObservationEntry',
      JSON.stringify({ listId: listId, entryId: entryId, tleLine1: line1, tleLine2: line2 }),
      (): void => {
        this.loadEntries(listId)
        if (onDone !== undefined) onDone()
      },
      (): void => { if (onDone !== undefined) onDone() }, 0, 200, 60)
    return true
  }

  // 读取当前选中卫星的原始 TLE（详情回包的 rawTleLine1/2，不是展示文本）。
  // missingHint=true 用于表单“添加两行轨道参数”按钮；草稿自动采集静默失败。
  fetchTle(target: string, onDone: (line1: string, line2: string) => void,
    missingHint: boolean): void {
    const port = this.requirePort()
    const fail = (): void => {
      if (missingHint && this.hooks !== null) {
        this.hooks.flashHint(I18n.t('obs_record_tle_missing'))
      }
      onDone('', '')
    }
    if (port === null) {
      fail()
      return
    }
    port.requestInteractive('getSelectedObjectInfo', 'details',
      (result: StellariumBridgeResponse): void => {
        const line1 = result.rawTleLine1 !== undefined ? String(result.rawTleLine1).trim() : ''
        const line2 = result.rawTleLine2 !== undefined ? String(result.rawTleLine2).trim() : ''
        if (line1.length === 0 || line2.length === 0) {
          fail()
          return
        }
        const candidates: string[] = []
        if (result.name !== undefined) candidates.push(String(result.name))
        if (result.englishName !== undefined) candidates.push(String(result.englishName))
        if (result.query !== undefined) candidates.push(String(result.query))
        if (!observationTleTargetMatches(target, candidates)) {
          fail()
          return
        }
        onDone(line1, line2)
      },
      (): void => { fail() })
  }

  // 记录草稿创建后补写结构化 TLE；失败不打扰用户，仍可手动写入备注。
  captureTleForDraft(target: ObservationPlanTargetInput, draft: ObservationRecordDraft): void {
    if (!observationTargetIsSatellite(target.type ?? '', target.objtype ?? '')) return
    const targetName = (target.designation ?? '').length > 0
      ? (target.designation ?? '') : (target.name ?? '')
    if (targetName.trim().length === 0) return
    this.fetchTle(targetName, (line1: string, line2: string): void => {
      if (line1.length === 0 || line2.length === 0) return
      this.updateEntryTle(draft.listId, draft.entry.entryId, line1, line2)
    }, false)
  }

  // 分享等一次性读取，不替换面板当前 entries，避免改变记录页正在查看的列表。
  entriesFor(listId: string, onDone: (entries: ObservationLogEntry[]) => void): boolean {
    return this.requestReady('getObservationEntries',
      listId.length > 0 ? JSON.stringify({ listId: listId }) : '', (raw) => {
        const response = raw as ObservationEntriesResponse
        const entries = response.ok === true && response.list !== undefined &&
          response.list.entries !== undefined ? response.list.entries : []
        onDone(entries)
      })
  }

  recordObservation(input: ObservationRecordInput, onDone?: () => void): boolean {
    return this.requestReady('appendObservationEntry', JSON.stringify(input), () => {
      this.load()
      if (onDone !== undefined) onDone()
    })
  }

  hasPendingRecord(): boolean {
    return this.pendingRecord !== null
  }

  // 打开记录页即创建草稿：先在星图选中目标（J2000 坐标来源），
  // 再让 C++ 采集打开时刻、地点、视场与地景；返回的 entry 直接驱动表单。
  beginRecord(target: ObservationPlanTargetInput, listId: string,
    onDone: (draft: ObservationRecordDraft | null) => void): boolean {
    const port = this.requirePort()
    if (port === null) return false
    // 上一次草稿的表单请求若尚未被页面消费（面板未挂载/请求被覆盖），先清理，
    // 避免留下孤儿条目。
    if (this.pendingRecord !== null) this.cancelRecord()
    const designation = (target.designation ?? '').trim()
    const query = designation.length > 0 ? designation : (target.name ?? '').trim()
    if (query.length === 0) {
      this.notifyUnavailable()
      onDone(null)
      return false
    }
    const manual = target.hasManualCoords === true
    let settled = false
    const proceed = (found: boolean): void => {
      if (settled) return
      settled = true
      if (!found && !manual) {
        this.notifyUnavailable()
        onDone(null)
        return
      }
      this.appendDraft(target, listId, manual, onDone)
    }
    port.requestInteractive('searchObject', query + '|selectOnly',
      (response: StellariumBridgeResponse): void => { proceed(response.found === true) },
      (): void => { proceed(false) })
    return true
  }

  private notifyUnavailable(): void {
    if (this.hooks !== null && this.hooks.recordUnavailable !== undefined) this.hooks.recordUnavailable()
  }

  private appendDraft(target: ObservationPlanTargetInput, listId: string, manual: boolean,
    onDone: (draft: ObservationRecordDraft | null) => void): void {
    const port = this.requirePort()
    if (port === null) { onDone(null); return }
    const payload: ObservationDraftAppendPayload = {
      listId: listId,
      target: target,
      addToPlan: true
    }
    if (manual) {
      payload.magnitude = target.magnitude !== undefined && target.magnitude > -999
        ? target.magnitude.toFixed(2) : ''
    }
    port.requestWhenReady('appendObservationEntry', JSON.stringify(payload),
      (raw: StellariumBridgeResponse): void => {
        const response = raw as ObservationEntryResponse
        if (response.ok !== true || response.entry === undefined) {
          this.notify(response.error !== undefined ? response.error : '')
          onDone(null)
          return
        }
        const entry = response.entry
        const draft: ObservationRecordDraft = {
          listId: response.listId !== undefined && response.listId.length > 0 ? response.listId : listId,
          entry: entry,
          targetKey: observationPlanTargetKey(entry.type,
            entry.designation.length > 0 ? entry.designation : entry.name),
          planTargetAdded: response.planTargetAdded === true
        }
        this.pendingRecord = draft
        onDone(draft)
      },
      (failed: StellariumBridgeResponse): void => {
        this.notify(failed.error !== undefined ? failed.error : '')
        onDone(null)
      }, 0, 200, 60)
  }

  // 保存草稿：同列表只更新星等/备注；换了列表则按采集时刻原样搬到新列表再删旧条目。
  commitRecord(listId: string, magnitude: string, notes: string, onDone?: () => void): boolean {
    const draft = this.pendingRecord
    if (draft === null) return false
    this.pendingRecord = null
    if (listId.length === 0 || listId === draft.listId) {
      return this.requestReady('updateObservationEntry',
        JSON.stringify({ listId: draft.listId, entryId: draft.entry.entryId, notes: notes, magnitude: magnitude }),
        (): void => {
          this.load()
          if (onDone !== undefined) onDone()
        })
    }
    const payload: ObservationMovePayload = {
      listId: listId,
      target: {
        designation: draft.entry.designation,
        name: draft.entry.name,
        nameI18n: draft.entry.nameI18n,
        type: draft.entry.type,
        objtype: draft.entry.objtype,
        constellation: draft.entry.constellation,
        ra: draft.entry.ra,
        dec: draft.entry.dec
      },
      addToPlan: false,
      jd: draft.entry.jd,
      locationLine: draft.entry.location,
      landscapeID: draft.entry.landscapeID,
      fov: draft.entry.fov,
      timeMode: draft.entry.timeMode,
      notes: notes,
      magnitude: magnitude,
      isVisibleMarker: draft.entry.isVisibleMarker
    }
    return this.requestReady('appendObservationEntry', JSON.stringify(payload), (): void => {
      this.requestReady('deleteObservationEntry',
        JSON.stringify({ listId: draft.listId, entryId: draft.entry.entryId }),
        (): void => {
          this.load()
          if (onDone !== undefined) onDone()
        })
    })
  }

  // 取消记录页：删除草稿条目；若打开表单时自动把目标加入了计划，也一并回滚。
  cancelRecord(onDone?: () => void): boolean {
    const draft = this.pendingRecord
    if (draft === null) return false
    this.pendingRecord = null
    const finish = (): void => {
      if (draft.planTargetAdded) {
        this.requestReady('removePlanTarget', JSON.stringify({ targetKey: draft.targetKey }), (): void => {
          this.load()
          if (onDone !== undefined) onDone()
        })
      } else {
        this.load()
        if (onDone !== undefined) onDone()
      }
    }
    return this.requestReady('deleteObservationEntry',
      JSON.stringify({ listId: draft.listId, entryId: draft.entry.entryId }), finish)
  }

  updateEntry(listId: string, entryId: string, notes: string, magnitude: string,
    onDone?: () => void): boolean {
    return this.requestReady('updateObservationEntry',
      JSON.stringify({ listId: listId, entryId: entryId, notes: notes, magnitude: magnitude }), () => {
        this.load()
        if (onDone !== undefined) onDone()
      })
  }

  deleteEntry(listId: string, entryId: string, onDone?: () => void): boolean {
    return this.requestReady('deleteObservationEntry',
      JSON.stringify({ listId: listId, entryId: entryId }), () => {
        this.load()
        if (onDone !== undefined) onDone()
      })
  }

  history(targetKey: string, onDone: (entries: ObservationHistoryEntry[]) => void): boolean {
    return this.requestReady('getTargetObservationHistory',
      JSON.stringify({ targetKey: targetKey }), (raw) => {
        const response = raw as ObservationHistoryResponse
        onDone(response.ok === true && response.history !== undefined ? response.history : [])
      })
  }

  importContent(content: string, mode: string, strategy: string,
    onDone: (response: ObservationImportResponse | null) => void): boolean {
    return this.requestReady('importObservations',
      JSON.stringify({ content: content, mode: mode, strategy: strategy }), (raw) => {
        const response = raw as ObservationImportResponse
        if (response.ok === true) this.load()
        onDone(response.ok === true ? response : null)
      })
  }

  exportList(all: boolean, listId: string,
    onDone: (response: ObservationExportResponse | null) => void): boolean {
    return this.requestReady('exportObservationList',
      JSON.stringify({ all: all, listId: listId }), (raw) => {
        const response = raw as ObservationExportResponse
        onDone(response.ok === true ? response : null)
      })
  }

  migrateLegacy(legacyJson: string,
    onDone: (response: ObservationMigrationResponse | null) => void): boolean {
    return this.requestReady('migrateLegacyObservingRecords',
      JSON.stringify({ legacy: legacyJson }), (raw) => {
        const response = raw as ObservationMigrationResponse
        if (response.ok === true) this.load()
        onDone(response.ok === true ? response : null)
      })
  }

  ensurePanel(): void {
    if (this.hooks !== null) this.hooks.ensureObservingPanel()
  }
}
