import { CommandPort } from '../bridge/CommandPort'
import { ObservingListStore } from '../state/ObservingListStore'
import { LocationPickerStore } from '../state/LocationPickerStore'
import {
  ObservingTargetRecord,
  ObservingTargetMeta,
  ObservingCustomTargetInput,
  StellariumBridgeResponse,
  WutTarget
} from '../common/types/StellariumTypes'
import {
  cloneObservingRecord,
  formatObservedTime,
  latestObservedRecordWithLocation,
  observedStateJd
} from '../common/derive/observing'
import {
  isValidDecDegrees,
  isValidHourAngleHours,
  isValidRaHours,
  parseDegreesValue,
  parseHoursValue
} from '../common/derive/coords'
import { I18n } from './I18n'

// 宿主注入的跨域动作：观测列表控制器不 import UI / ArkUI 状态。
export interface ObservingListHostHooks {
  flashHint(text: ResourceStr): void
  refreshDockClock(): void
  // 已知目标居中仍走宿主的搜索管线（搜索历史、详情卡、选中动画）。
  searchObject(name: string): void
  // 应用观测地点；控制器只做校验与顺序编排，位置写入仍由 LocationController 完成。
  setLocation(name: string, latitude: number, longitude: number, altitude: number,
    planet: string, after: () => void): void
  displayName(record: ObservingTargetRecord): string
}

// 观测列表域控制器：只依赖 CommandPort / 观测列表 store / 位置草稿 store。
// 负责需要引擎参与的动作（标记补写、观测时回放、坐标换算、导入导出编排）。
export class ObservingListController {
  private port: CommandPort | null = null
  private store: ObservingListStore | null = null
  private locationPicker: LocationPickerStore | null = null
  private hooks: ObservingListHostHooks | null = null

  attachPort(port: CommandPort): void {
    this.port = port
  }

  attach(port: CommandPort, store: ObservingListStore, locationPicker: LocationPickerStore,
    hooks: ObservingListHostHooks): void {
    this.port = port
    this.store = store
    this.locationPicker = locationPicker
    this.hooks = hooks
  }

  private requirePort(): CommandPort {
    const port = this.port
    if (port === null) throw new Error('ObservingListController not attached')
    return port
  }

  private requireStore(): ObservingListStore {
    const store = this.store
    if (store === null) throw new Error('ObservingListController not attached')
    return store
  }

  private requireHooks(): ObservingListHostHooks {
    const hooks = this.hooks
    if (hooks === null) throw new Error('ObservingListController not attached')
    return hooks
  }

  // 当年赤道坐标 / 时角 → J2000。mode = 'date' | 'hourangle'；
  // hourangle 时 value1 为时角（小时，西正），否则为当年赤经（小时）。
  convertCoords(mode: string, value1: number, value2: number,
    onDone: (ok: boolean, raHours: number, decDegrees: number, error: string) => void): void {
    const port = this.port
    if (port === null) {
      onDone(false, 0, 0, 'engine unavailable')
      return
    }
    const payload = mode + '|' + value1.toString() + '|' + value2.toString()
    port.requestWhenReady('convertCoords', payload, (r: StellariumBridgeResponse) => {
      const raHours = r.raJ2000Hours ?? NaN
      const decDegrees = r.decJ2000Degrees ?? NaN
      if (r.ok === true && Number.isFinite(raHours) && Number.isFinite(decDegrees)) {
        onDone(true, raHours, decDegrees, '')
      } else {
        onDone(false, 0, 0, r.error ?? 'coordinate conversion failed')
      }
    }, (r: StellariumBridgeResponse) => {
      onDone(false, 0, 0, r.error ?? 'coordinate conversion failed')
    })
  }

  addWutTarget(target: WutTarget, typeLabel: (type: string) => string): void {
    const store = this.requireStore()
    const name = (target.englishName ?? '').trim()
    if (name.length === 0 || store.hasTarget(name)) { return }
    const type = target.type ?? ''
    const meta: ObservingTargetMeta = {
      catalogId: '',
      objectType: type,
      objectTypeI18n: type.length > 0 ? typeLabel(type) : '',
      magnitude: target.magnitude ?? -999,
      constellation: target.constellation ?? ''
    }
    store.addKnownTarget(name, target.name ?? '', meta)
    this.requireHooks().flashHint(I18n.t('i0080'))
  }

  removeTarget(name: string): void {
    this.requireStore().removeTargetByName(name)
    this.requireHooks().flashHint(I18n.t('i0079'))
  }

  // 标记/撤销已观测：单条写入 + toast；时间用记录时区偏移（东正）显示。
  markObserved(key: string, observed: boolean, timestamp: number): void {
    const at = this.requireStore().setObserved(key, observed, timestamp)
    if (at < 0) return
    const offset = -new Date(at).getTimezoneOffset()
    this.requireHooks().flashHint(I18n.format('obs_observed_toast', [formatObservedTime(at, offset)]))
  }

  clearTimestamps(): void {
    this.requireStore().clearObservedTimestamps()
    this.requireHooks().flashHint(I18n.t('obs_times_cleared'))
  }

  // 观测列表行居中：已知目标走宿主 searchObject；自定义/带记录坐标的目标走
  // gotoRADec（J2000），固定第三参 0 关闭 select_nearest，并先清旧选中。
  centerRecord(record: ObservingTargetRecord): void {
    const hooks = this.requireHooks()
    if (record.custom || record.hasManualCoords) {
      const port = this.requirePort()
      port.requestInteractive('clearSelection', '', () => {})
      const payload = record.raHours.toString() + '|' + record.decDegrees.toString() + '|0'
      port.requestInteractive('gotoRADec', payload, (r: StellariumBridgeResponse) => {
        hooks.flashHint(r.ok === true ? I18n.t('msg_goto_coord') : I18n.t('msg_navigation_failed'))
      })
      return
    }
    hooks.searchObject(record.englishName.length > 0 ? record.englishName : record.key)
  }

  // 应用记录中的观测地点；无地点/非法坐标时直接继续后续动作。
  applyObservedLocation(record: ObservingTargetRecord, after: () => void): void {
    if (!record.hasObservedLocation || !Number.isFinite(record.observedLatitude) ||
      !Number.isFinite(record.observedLongitude) || !Number.isFinite(record.observedAltitude) ||
      record.observedLatitude < -90 || record.observedLatitude > 90 ||
      record.observedLongitude < -180 || record.observedLongitude > 180) {
      after()
      return
    }
    const name = record.observedLocationName.length > 0 ? record.observedLocationName : I18n.t('m_current_location')
    const planet = record.observedPlanet.length > 0 ? record.observedPlanet : 'Earth'
    this.requireHooks().setLocation(name, record.observedLatitude, record.observedLongitude,
      record.observedAltitude, planet, after)
  }

  // 回到观测时：观测地点 + 记录时刻 + 选中并居中目标。
  jumpToObservedState(record: ObservingTargetRecord): void {
    if (record.observedAt < 0) return
    const hooks = this.requireHooks()
    const jd = observedStateJd(record)
    const finish = (): void => {
      if (jd > 0) {
        this.requirePort().requestWhenReady('setJD', jd.toString(), () => {
          hooks.refreshDockClock()
          this.centerRecord(record)
          hooks.flashHint(I18n.format('obs_jump_state_done', [hooks.displayName(record)]))
        })
        return
      }
      this.centerRecord(record)
      hooks.flashHint(I18n.format('obs_jump_state_done', [hooks.displayName(record)]))
    }
    this.applyObservedLocation(record, finish)
  }

  // 完整记录导入后跳转到最新的观测地点，并居中该条记录的目标。
  jumpToImportedObservation(records: ObservingTargetRecord[]): void {
    const latest = latestObservedRecordWithLocation(records)
    if (latest === null) return
    const hooks = this.requireHooks()
    this.applyObservedLocation(latest, () => {
      this.centerRecord(latest)
      hooks.flashHint(I18n.format('obs_import_jumped', [hooks.displayName(latest)]))
    })
  }

  private newCustomObservingKey(): string {
    return 'custom:' + Date.now().toString(36) + Math.floor(Math.random() * 1679616).toString(36)
  }

  // 自定义目标 / 已知目标记录实际坐标：面板已做纯语法校验，这里再次解析并负责换算与写入。
  // mode=date/hourangle 经 convertCoords 转为 J2000；桥不可达时回 'convert'。
  submitCustomTarget(input: ObservingCustomTargetInput,
    onResult: (ok: boolean, errorCode: string) => void): void {
    const store = this.requireStore()
    const hooks = this.requireHooks()
    const raValue = parseHoursValue(input.raText)
    const decValue = parseDegreesValue(input.decText)
    const mode = input.mode === 'date' || input.mode === 'hourangle' ? input.mode : 'j2000'
    if (mode === 'hourangle') {
      if (!isValidHourAngleHours(raValue)) {
        onResult(false, 'ra')
        return
      }
    } else if (!isValidRaHours(raValue)) {
      onResult(false, 'ra')
      return
    }
    if (!isValidDecDegrees(decValue)) {
      onResult(false, 'dec')
      return
    }
    const apply = (raJ2000: number, decJ2000: number, coordSource: string): void => {
      let target: ObservingTargetRecord | null = null
      if (input.overrideKey.length > 0) {
        store.setManualCoords(input.overrideKey, raJ2000, decJ2000, coordSource)
        target = store.recordByKey(input.overrideKey)
        hooks.flashHint(I18n.t('obs_custom_coords_saved'))
      } else {
        const name = input.name.trim()
        const key = this.newCustomObservingKey()
        const record: ObservingTargetRecord = {
          key: key,
          englishName: '',
          displayName: name,
          custom: true,
          designation: name,
          catalogId: '',
          objectType: 'custom',
          objectTypeI18n: I18n.t('obs_custom_type'),
          magnitude: -999,
          constellation: '',
          raHours: raJ2000,
          decDegrees: decJ2000,
          hasManualCoords: true,
          coordSource: coordSource,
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
          notes: input.notes,
          addedAt: Date.now(),
          heroImagePath: ''
        }
        store.addCustomTarget(record)
        target = store.recordByKey(key)
        hooks.flashHint(I18n.format('obs_custom_added', [name]))
      }
      if (input.centerAfter && target !== null) this.centerRecord(target)
      onResult(true, '')
    }
    if (mode === 'j2000') {
      apply(raValue, decValue, 'j2000')
      return
    }
    this.convertCoords(mode, raValue, decValue,
      (ok: boolean, raJ2000: number, decJ2000: number) => {
        if (!ok) {
          onResult(false, 'convert')
          return
        }
        apply(raJ2000, decJ2000, mode)
      })
  }

  // 桌面导入的 designation 可能是目录号（M 31）或别名；用引擎搜索解析为规范英文名，
  // 这样本地已有 "Andromeda Galaxy" 时能合并，而不是多出一条 "M 31"。
  // 解析失败保留原 designation，导入不阻塞。
  private applyImportedMatch(record: ObservingTargetRecord, query: string,
    response: StellariumBridgeResponse): boolean {
    if (response.ok !== true) return false
    const keys = response.keys !== undefined ? response.keys : []
    const ids = response.ids !== undefined ? response.ids : []
    const typeIds = response.typeIds !== undefined ? response.typeIds : []
    const localizedTypes = response.types !== undefined ? response.types : []
    const items = response.items !== undefined ? response.items : []
    const normalized = query.trim().toLowerCase()
    let matchIndex = -1
    for (let index = 0; index < keys.length; index++) {
      const id = ids.length > index ? ids[index].toLowerCase() : ''
      const key = keys[index].toLowerCase()
      const rawItem = items.length > index ? items[index] : undefined
      const item = typeof rawItem === 'string' ? rawItem.toLowerCase() : ''
      if (id === normalized || key === normalized || item === normalized) {
        matchIndex = index
        break
      }
    }
    if (matchIndex < 0) return false
    const englishName = keys[matchIndex].trim()
    if (englishName.length === 0) return false
    const catalogId = ids.length > matchIndex ? ids[matchIndex].trim() : ''
    record.key = englishName
    record.englishName = englishName
    record.catalogId = catalogId
    record.designation = catalogId.length > 0 ? catalogId : englishName
    record.objectType = typeIds.length > matchIndex ? typeIds[matchIndex] : ''
    if (localizedTypes.length > matchIndex && localizedTypes[matchIndex].length > 0) {
      record.objectTypeI18n = localizedTypes[matchIndex]
    }
    const rawItem = items.length > matchIndex ? items[matchIndex] : undefined
    if (typeof rawItem === 'string' && rawItem.trim().length > 0) {
      record.displayName = rawItem.trim()
    }
    return true
  }

  // 批量解析导入记录：逐条 query 引擎，精确命中才改写；结果按 key 去重，
  // 重复项计入 skipped。桥不可达时原样返回。
  resolveImportedRecords(records: ObservingTargetRecord[],
    onDone: (records: ObservingTargetRecord[], resolved: number, skipped: number) => void): void {
    const next = records.map((record: ObservingTargetRecord) => cloneObservingRecord(record))
    let resolved = 0
    const finish = (): void => {
      const seen = new Set<string>()
      const deduped: ObservingTargetRecord[] = []
      let skipped = 0
      for (const record of next) {
        if (seen.has(record.key)) {
          skipped += 1
          continue
        }
        seen.add(record.key)
        deduped.push(record)
      }
      onDone(deduped, resolved, skipped)
    }
    const port = this.port
    if (port === null) {
      finish()
      return
    }
    const step = (index: number): void => {
      if (index >= next.length) {
        finish()
        return
      }
      const record = next[index]
      if (record.custom || record.designation.trim().length === 0) {
        advance(index)
        return
      }
      const query = record.designation.trim()
      port.requestWhenReady('listMatchingObjects', query + '|10', (r: StellariumBridgeResponse) => {
        if (this.applyImportedMatch(record, query, r)) resolved += 1
        advance(index)
      }, () => { advance(index) })
    }
    const advance = (index: number): void => {
      setTimeout(() => { step(index + 1) }, 0)
    }
    step(0)
  }
}
