import hilog from '@ohos.hilog'
import { ObservingListPayload, ObservingTargetMeta, ObservingTargetRecord } from '../common/types/StellariumTypes'
import { parseObservingRecords, ParsedObservingRecords } from '../common/derive/skycult'
import { cloneObservingRecord } from '../common/derive/observing'

// 宿主注入的 Preferences 读写助手（store 不 import NAPI/UI 上下文，preferences + getUIContext
// 职责整体经 hooks 提供）；parseObservingRecords 是纯函数，store 直接 import。
export interface ObservingListHostHooks {
  // 读 Preferences 'observingList' 原始 JSON（无则 ''）；宿主用 @ohos.data.preferences 实现。
  readObservingListStorage(): Promise<string>
  // 首次读取时把内存值迁移写回 Preferences；宿主用 @ohos.data.preferences 实现。
  writeObservingListStorage(json: string): Promise<void>
  // 持久化当前观测列表到 Preferences（宿主用 @ohos.data.preferences 实现）。
  saveObservingListStorage(): void
  // 标记已观测后的 best-effort 元数据补写（模拟时间 JD / 观测地点时区与经纬度 / 实时或模拟）；桥不可达时不阻塞。
  enrichObservedRecord(key: string, observedAt: number, detectTimeMode: boolean): void
  // 删除记录/配图时清理沙箱文件（S1 为 no-op，S4 实现）。
  cleanupHeroImage(path: string): void
}

// 观测列表（observing list）域状态：records 为完整记录模型，持久化于 Preferences /
// AppStorage 的 'observingList' 键（负载 { version: 1, records, heroKey }）。独立成 store
// 的原因：这是跨选中天体的独立用户数据，与选中状态无生命周期绑定。消费面板
// ObservingPanel / ObjectPanel / ConfigFallbackPanel 以 @ObjectLink 观察。
// 所有写入均为字段整体赋值（无 Array 原地变更）。
@Observed
export class ObservingListStore {
  records: ObservingTargetRecord[] = []
  // 分享主目标 key；'' = 自动选最早 observedAt 的已观测记录。
  heroKey: string = ''
  // 面板页签（'list' | 'tonight'）；不持久化，每次打开回默认「观测列表」。
  activeTab: string = 'list'
  observingListReady: boolean = false

  // 宿主 Preferences / UI 上下文注入（供 loadObservingListFromStorage 使用）。
  private hooks: ObservingListHostHooks | null = null

  attachHooks(hooks: ObservingListHostHooks): void {
    this.hooks = hooks
  }

  // 持久化负载（宿主 Preferences 与 AppStorage 共用同一 JSON）。
  serializePayload(): string {
    const payload: ObservingListPayload = {
      version: 1,
      records: this.records,
      heroKey: this.heroKey
    }
    return JSON.stringify(payload)
  }

  // 发布 CLI 只读状态到 AppStorage（getObservingListState 断言用）。
  private publishState(): void {
    const summaries: Record<string, Object>[] = this.records.map((record: ObservingTargetRecord) => {
      const summary: Record<string, Object> = {}
      summary['key'] = record.key
      summary['englishName'] = record.englishName
      summary['displayName'] = record.displayName
      summary['notes'] = record.notes
      summary['catalogId'] = record.catalogId
      summary['objectType'] = record.objectType
      summary['objectTypeI18n'] = record.objectTypeI18n
      summary['hasManualCoords'] = record.hasManualCoords
      summary['observedAt'] = record.observedAt
      summary['observedAtOffsetMinutes'] = record.observedAtOffsetMinutes
      summary['observedJd'] = record.observedJd
      summary['observedTimeMode'] = record.observedTimeMode
      summary['hasObservedLocation'] = record.hasObservedLocation
      summary['observedLatitude'] = record.observedLatitude
      summary['observedLongitude'] = record.observedLongitude
      summary['observedAltitude'] = record.observedAltitude
      summary['observedLocationName'] = record.observedLocationName
      summary['observedPlanet'] = record.observedPlanet
      summary['coordSource'] = record.coordSource
      summary['magnitude'] = record.magnitude
      summary['constellation'] = record.constellation
      return summary
    })
    AppStorage.setOrCreate('stellariumObservingListState', JSON.stringify({
      ok: true,
      activeTab: this.activeTab,
      total: this.records.length,
      observedCount: this.observedCount(),
      heroKey: this.heroKey,
      records: summaries
    }))
  }

  // 持久化观测列表：写 AppStorage，并委托宿主写入 Preferences。
  persistObservingList(): void {
    const json = this.serializePayload()
    AppStorage.setOrCreate('observingList', json)
    this.publishState()
    const hooks = this.hooks
    if (hooks !== null) {
      hooks.saveObservingListStorage()
    }
  }

  // 首次启动从 Preferences 载入观测列表；旧版 string[] 自动迁移并写回新负载。
  // Preferences I/O 经 hooks（store 不 import NAPI/UI）。
  async loadObservingListFromStorage(): Promise<void> {
    const hooks = this.hooks
    try {
      let jsonStr: string = hooks !== null ? await hooks.readObservingListStorage() : ''
      let fromAppStorage = false
      if (jsonStr.length === 0) {
        const stored = AppStorage.get<string>('observingList')
        if (stored !== undefined && stored.length > 0) {
          jsonStr = stored
          fromAppStorage = true
        }
      }
      if (jsonStr.length > 0) {
        const parsed: ParsedObservingRecords = parseObservingRecords(jsonStr)
        this.records = parsed.records
        this.heroKey = parsed.heroKey
        if (hooks !== null && (parsed.oldFormat || fromAppStorage)) {
          // 旧数组格式 / 仅存在于 AppStorage 的值：立即迁移写回。
          await hooks.writeObservingListStorage(this.serializePayload())
        }
      } else if (this.records.length > 0 && hooks !== null) {
        // Migrate the pre-existing in-memory value on the first durable read.
        await hooks.writeObservingListStorage(this.serializePayload())
      }
      AppStorage.setOrCreate('observingList', this.serializePayload())
      this.publishState()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'load observing list failed: %{public}s', String(e))
    } finally {
      this.observingListReady = true
    }
  }

  // ---- 兼容只读 API（旧消费者迁移用）----

  recordByKey(key: string): ObservingTargetRecord | null {
    for (const record of this.records) {
      if (record.key === key) return record
    }
    return null
  }

  // 按 key / 引擎英文名 / 显示名快照查找（旧数据可能以本地化名存储）。
  recordByName(name: string): ObservingTargetRecord | null {
    const query = name.trim()
    if (query.length === 0) return null
    for (const record of this.records) {
      if (record.key === query || record.englishName === query || record.displayName === query) return record
    }
    return null
  }

  hasTarget(name: string): boolean {
    return this.recordByName(name) !== null
  }

  targetNames(): string[] {
    return this.records.map((record: ObservingTargetRecord) =>
      record.englishName.length > 0 ? record.englishName : record.key)
  }

  observedCount(): number {
    let count = 0
    for (const record of this.records) {
      if (record.observedAt >= 0) count += 1
    }
    return count
  }

  // ---- 页签 ----

  setActiveTab(tab: string): void {
    const next = tab === 'tonight' ? 'tonight' : 'list'
    if (this.activeTab === next) return
    this.activeTab = next
    this.publishState()
  }

  // ---- 写入路径 ----

  private nextDesignation(catalogId: string, englishName: string, displayName: string): string {
    if (catalogId.length > 0) return catalogId
    if (englishName.length > 0) return englishName
    return displayName
  }

  // 加入已知目标：以 englishName 去重；已存在时只刷新显示名/元数据快照，
  // 保留 observedAt、notes、heroImagePath，不把已观测记录重置为未观测。
  addKnownTarget(englishName: string, displayName: string, meta?: ObservingTargetMeta): void {
    const name = englishName.trim()
    if (name.length === 0) return
    const existing = this.recordByKey(name)
    if (existing !== null) {
      const copy = cloneObservingRecord(existing)
      if (displayName.trim().length > 0) copy.displayName = displayName
      if (meta !== undefined) this.applyMeta(copy, meta)
      copy.designation = this.nextDesignation(copy.catalogId, copy.englishName, copy.displayName)
      this.records = this.records.map((record: ObservingTargetRecord) => record.key === name ? copy : record)
      this.persistObservingList()
      return
    }
    const catalogId = meta !== undefined && meta.catalogId !== undefined ? meta.catalogId : ''
    const record: ObservingTargetRecord = {
      key: name,
      englishName: name,
      displayName: displayName,
      custom: false,
      designation: this.nextDesignation(catalogId, name, displayName),
      catalogId: catalogId,
      objectType: meta !== undefined && meta.objectType !== undefined ? meta.objectType : '',
      objectTypeI18n: meta !== undefined && meta.objectTypeI18n !== undefined ? meta.objectTypeI18n : '',
      magnitude: meta !== undefined && meta.magnitude !== undefined && Number.isFinite(meta.magnitude) ? meta.magnitude : -999,
      constellation: meta !== undefined && meta.constellation !== undefined ? meta.constellation : '',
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
      addedAt: Date.now(),
      heroImagePath: ''
    }
    this.records = this.records.concat([record])
    this.persistObservingList()
  }

  private applyMeta(record: ObservingTargetRecord, meta: ObservingTargetMeta): void {
    if (meta.catalogId !== undefined && meta.catalogId.length > 0) record.catalogId = meta.catalogId
    if (meta.objectType !== undefined && meta.objectType.length > 0) record.objectType = meta.objectType
    if (meta.objectTypeI18n !== undefined && meta.objectTypeI18n.length > 0) record.objectTypeI18n = meta.objectTypeI18n
    if (meta.magnitude !== undefined && Number.isFinite(meta.magnitude)) record.magnitude = meta.magnitude
    if (meta.constellation !== undefined && meta.constellation.length > 0) record.constellation = meta.constellation
  }

  // 加入自定义目标（key 天然唯一；重复 key 时忽略）。
  addCustomTarget(record: ObservingTargetRecord): void {
    if (record.key.trim().length === 0 || this.recordByKey(record.key) !== null) return
    this.records = this.records.concat([record])
    this.persistObservingList()
  }

  // 删除记录：清 heroKey（若指向被删记录）并清理配图文件。
  removeTarget(key: string): void {
    const record = this.recordByKey(key)
    if (record === null) return
    if (record.heroImagePath.length > 0) {
      const hooks = this.hooks
      if (hooks !== null) hooks.cleanupHeroImage(record.heroImagePath)
    }
    this.records = this.records.filter((item: ObservingTargetRecord) => item.key !== key)
    if (this.heroKey === key) this.heroKey = ''
    this.persistObservingList()
  }

  // 按旧消费者传入的名称（key / 英文名 / 显示名）删除。
  removeTargetByName(name: string): void {
    const record = this.recordByName(name)
    if (record !== null) this.removeTarget(record.key)
  }

  // 导入替换/合并后整体换入记录；保留仍被引用的配图，清理被移除记录的沙箱文件。
  replaceAll(records: ObservingTargetRecord[], heroKey: string): void {
    const keep: Set<string> = new Set<string>()
    for (const record of records) {
      if (record.heroImagePath.length > 0) keep.add(record.heroImagePath)
    }
    const hooks = this.hooks
    for (const record of this.records) {
      if (record.heroImagePath.length > 0 && !keep.has(record.heroImagePath) && hooks !== null) {
        hooks.cleanupHeroImage(record.heroImagePath)
      }
    }
    this.records = records
    this.heroKey = heroKey
    this.persistObservingList()
  }

  clearAll(): void {
    const hooks = this.hooks
    for (const record of this.records) {
      if (record.heroImagePath.length > 0 && hooks !== null) hooks.cleanupHeroImage(record.heroImagePath)
    }
    this.records = []
    this.heroKey = ''
    this.persistObservingList()
  }

  // 标记 / 撤销已观测。timestamp < 0 时取当前时间；offsetMinutes 缺省用当前设备偏移。
  // 返回本次写入的 observedAt（撤销/未找到为 -1），供宿主统一 toast 文案。
  setObserved(key: string, observed: boolean, timestamp: number = -1, offsetMinutes: number = -1,
    timeZone: string = ''): number {
    const target = this.recordByKey(key)
    if (target === null) return -1
    const at = observed ? (timestamp >= 0 ? timestamp : Date.now()) : -1
    const offset = observed ? (offsetMinutes >= 0 ? offsetMinutes : -new Date(at).getTimezoneOffset()) : -1
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.observedAt = at
      copy.observedAtOffsetMinutes = offset
      copy.observedTimeZone = observed ? timeZone : ''
      copy.observedJd = -1
      copy.observedTimeMode = 'live'
      // 新一次标记从当前观测点重新采集；撤销时一并清空。
      copy.hasObservedLocation = false
      copy.observedLatitude = 0
      copy.observedLongitude = 0
      copy.observedAltitude = 0
      copy.observedLocationName = ''
      copy.observedPlanet = ''
      return copy
    })
    this.persistObservingList()
    const hooks = this.hooks
    if (observed && hooks !== null) {
      // 显式时间戳（CLI/恢复数据）按实时处理；正常 UI 标记才让核心判断实时/模拟。
      hooks.enrichObservedRecord(key, at, timestamp < 0)
    }
    return at
  }

  // 时间模式与 JD/时区同守卫：撤销、重新标记或记录被删后不回写旧模式。
  setObservedTimeMode(key: string, observedAt: number, mode: string): void {
    const target = this.recordByKey(key)
    if (target === null || target.observedAt !== observedAt) return
    const normalized = mode === 'simulated' ? 'simulated' : 'live'
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.observedTimeMode = normalized
      return copy
    })
    this.persistObservingList()
  }

  // best-effort 补写：仅当记录仍存在且 observedAt 未变时才写，撤销/清空后不回写。
  setObservedJd(key: string, observedAt: number, jd: number): void {
    const target = this.recordByKey(key)
    if (target === null || target.observedAt !== observedAt || !Number.isFinite(jd)) return
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.observedJd = jd
      return copy
    })
    this.persistObservingList()
  }

  setObservedTimeZone(key: string, observedAt: number, timeZone: string): void {
    const target = this.recordByKey(key)
    if (target === null || target.observedAt !== observedAt || timeZone.length === 0) return
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.observedTimeZone = timeZone
      return copy
    })
    this.persistObservingList()
  }

  // 标记时的观测地点快照；与 JD/时区一样用 observedAt 守卫，撤销/重标后不回写旧值。
  setObservedLocation(key: string, observedAt: number, latitude: number, longitude: number,
    altitude: number, name: string, planet: string): void {
    const target = this.recordByKey(key)
    if (target === null || target.observedAt !== observedAt) return
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || !Number.isFinite(altitude)) return
    if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.hasObservedLocation = true
      copy.observedLatitude = latitude
      copy.observedLongitude = longitude
      copy.observedAltitude = Number.isFinite(altitude) ? altitude : 0
      copy.observedLocationName = name
      copy.observedPlanet = planet.length > 0 ? planet : 'Earth'
      return copy
    })
    this.persistObservingList()
  }

  // 一键清空观测时间：保留 records / notes / heroImagePath，heroKey 不删除（分享时回退）。
  clearObservedTimestamps(): void {
    this.records = this.records.map((record: ObservingTargetRecord) => {
      const copy = cloneObservingRecord(record)
      copy.observedAt = -1
      copy.observedAtOffsetMinutes = -1
      copy.observedTimeZone = ''
      copy.observedJd = -1
      copy.observedTimeMode = 'live'
      copy.hasObservedLocation = false
      copy.observedLatitude = 0
      copy.observedLongitude = 0
      copy.observedAltitude = 0
      copy.observedLocationName = ''
      copy.observedPlanet = ''
      return copy
    })
    this.persistObservingList()
  }

  setNotes(key: string, notes: string): void {
    if (this.recordByKey(key) === null) return
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.notes = notes
      return copy
    })
    this.persistObservingList()
  }

  setHeroKey(key: string): void {
    this.heroKey = key
    this.persistObservingList()
  }

  setHeroImagePath(key: string, path: string): void {
    const target = this.recordByKey(key)
    if (target === null) return
    const previous = target.heroImagePath
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.heroImagePath = path
      return copy
    })
    const hooks = this.hooks
    if (previous.length > 0 && previous !== path && hooks !== null) hooks.cleanupHeroImage(previous)
    this.persistObservingList()
  }

  clearHeroImage(key: string): void {
    this.setHeroImagePath(key, '')
  }

  // 记录实际坐标（覆盖已知目标/自定义目标的 J2000 坐标）。
  setManualCoords(key: string, raHours: number, decDegrees: number, coordSource: string): void {
    const target = this.recordByKey(key)
    if (target === null) return
    this.records = this.records.map((record: ObservingTargetRecord) => {
      if (record.key !== key) return record
      const copy = cloneObservingRecord(record)
      copy.raHours = raHours
      copy.decDegrees = decDegrees
      copy.hasManualCoords = true
      copy.coordSource = coordSource
      return copy
    })
    this.persistObservingList()
  }
}
