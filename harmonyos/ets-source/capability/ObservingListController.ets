import { CommandPort } from '../bridge/CommandPort'
import { LocationPort } from '../bridge/LocationPort'
import { MediaImportResult, MediaPort, MediaSaveResult } from '../bridge/MediaPort'
import { ObservingImportPort } from '../bridge/ObservingImportPort'
import { PlatformPort } from '../bridge/PlatformPort'
import { ObservingListStore } from '../state/ObservingListStore'
import { LocationPickerStore } from '../state/LocationPickerStore'
import {
  ObservingLocationSnapshot,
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
  observedStateJd,
  stripObservedRecordState
} from '../common/derive/observing'
import {
  buildObservingCopyText,
  buildObservingExportJson,
  mergeImportedRecords,
  observingExportFileName,
  parseObservingImportText,
  ObservingImportResult
} from '../common/derive/observingExport'
import {
  isValidDecDegrees,
  isValidHourAngleHours,
  isValidRaHours,
  parseDegreesValue,
  parseHoursValue
} from '../common/derive/coords'
import { nearestCityName } from '../common/derive/location'
import { copyTextToClipboard } from '../common/platform/Clipboard'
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
  // CLI 语义命令确保观测面板可见；面板开关仍由宿主决定。
  ensureObservingPanel(): void
  // CLI 导出结果写 AppStorage，Host 保持发布点。
  publishExportState(json: string): void
}

// 观测列表域控制器：只依赖 CommandPort / 观测列表 store / 位置草稿 store。
// 负责需要引擎参与的动作（标记补写、观测时回放、坐标换算、导入导出编排）。
export class ObservingListController {
  private port: CommandPort | null = null
  private store: ObservingListStore | null = null
  private locationPicker: LocationPickerStore | null = null
  private importPort: ObservingImportPort | null = null
  private mediaPort: MediaPort | null = null
  private platformPort: PlatformPort | null = null
  private locationPort: LocationPort | null = null
  private hooks: ObservingListHostHooks | null = null

  attachPort(port: CommandPort): void {
    this.port = port
  }

  attach(port: CommandPort, store: ObservingListStore, locationPicker: LocationPickerStore,
    importPort: ObservingImportPort, mediaPort: MediaPort, platformPort: PlatformPort,
    locationPort: LocationPort, hooks: ObservingListHostHooks): void {
    this.port = port
    this.store = store
    this.locationPicker = locationPicker
    this.importPort = importPort
    this.mediaPort = mediaPort
    this.platformPort = platformPort
    this.locationPort = locationPort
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

  private requireImportPort(): ObservingImportPort {
    const port = this.importPort
    if (port === null) throw new Error('ObservingListController not attached')
    return port
  }

  private requireMediaPort(): MediaPort {
    const port = this.mediaPort
    if (port === null) throw new Error('ObservingListController not attached')
    return port
  }

  private requirePlatformPort(): PlatformPort {
    const port = this.platformPort
    if (port === null) throw new Error('ObservingListController not attached')
    return port
  }

  private requireLocationPort(): LocationPort {
    const port = this.locationPort
    if (port === null) throw new Error('ObservingListController not attached')
    return port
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

  // 地点快照：source 取持久化观测点来源；GPS 优先用已持久化的县区名，
  // 缺失时才调用系统逆地理编码；其余来源走本地城市库，非地球只显示引擎名。
  resolveLocation(onDone: (snapshot: ObservingLocationSnapshot) => void): void {
    const picker = this.locationPicker
    if (picker === null) throw new Error('ObservingListController not attached')
    const port = this.requirePort()
    const locationPort = this.requireLocationPort()
    // 必须恰好收口一次：getObserverInfo 在渲染泵忙碌/启动期可能超过交互式轮询预算，
    // 若不交回常规就绪轮询并给出最终兜底，分享/导出管线会静默悬挂。
    const deliver = (r: StellariumBridgeResponse): void => {
      const latitude = Number(r.latitude)
      const longitude = Number(r.longitude)
      const altitude = Number(r.altitude)
      const planet = r.planet !== undefined && r.planet !== null && String(r.planet).length > 0 ? String(r.planet) : 'Earth'
      const engineName = r.name !== undefined && r.name !== null ? String(r.name).trim() : ''
      const source = picker.locationSource.length > 0 ? picker.locationSource : 'named'
      const done = (name: string, countyName: string): void => {
        onDone({
          source: source,
          name: name,
          countyName: countyName,
          latitude: Number.isFinite(latitude) ? latitude : 0,
          longitude: Number.isFinite(longitude) ? longitude : 0,
          altitude: Number.isFinite(altitude) ? altitude : 0,
          planet: planet
        })
      }
      if (planet !== 'Earth') {
        // 非地球只显示引擎名；名称为空时仅显示坐标，不伪造地点名。
        done(engineName, '')
        return
      }
      const engineNameUsable = engineName.length > 0 && engineName !== I18n.t('custom_location') &&
        engineName !== I18n.t('m_current_location')
      if (source !== 'gps' && engineNameUsable) {
        done(engineName, '')
        return
      }
      const localFallback = (): void => {
        const city = nearestCityName(latitude, longitude)
        done(city.length > 0 ? city : (engineNameUsable ? engineName : ''), '')
      }
      if (source === 'gps') {
        const storedCounty = picker.gpsPlaceDetail.trim()
        if (storedCounty.length > 0) {
          done(storedCounty + I18n.t('obs_location_gps_suffix'), storedCounty)
          return
        }
        const reverse = locationPort.reverseGeocodeCountyName
        if (reverse === undefined) {
          localFallback()
          return
        }
        reverse(latitude, longitude).then((county: string) => {
          if (county.length > 0) {
            done(county + I18n.t('obs_location_gps_suffix'), county)
          } else {
            localFallback()
          }
        }).catch(() => { localFallback() })
        return
      }
      localFallback()
    }
    port.requestInteractive('getObserverInfo', '', deliver, () => {
      // 交互式预算耗尽后改用常规就绪轮询（约 6s）；仍失败则用位置面板缓存坐标收口。
      port.requestWhenReady('getObserverInfo', '', deliver, () => {
        const source = picker.locationSource.length > 0 ? picker.locationSource : 'named'
        onDone({
          source: source,
          name: '',
          countyName: '',
          latitude: picker.locationPickerLatitude,
          longitude: picker.locationPickerLongitude,
          altitude: picker.locationPickerAltitude,
          planet: 'Earth'
        })
      }, 0, 200, 30)
    })
  }

  copyList(): void {
    const store = this.requireStore()
    const hooks = this.requireHooks()
    const records = store.records
    if (records.length === 0) return
    this.resolveLocation((location: ObservingLocationSnapshot) => {
      const text = buildObservingCopyText(records, location, new Date(), I18n.t('obs_unobserved'),
        (record: ObservingTargetRecord): string => hooks.displayName(record),
        I18n.t('obs_copied_title'), I18n.t('obs_copy_location_label'), I18n.t('obs_location_unknown'))
      copyTextToClipboard(this.requirePlatformPort(), text,
        I18n.format('obs_copied', [records.length.toString()]),
        { flashHint: (hint: ResourceStr): void => hooks.flashHint(hint) })
    })
  }

  exportJson(): void {
    const store = this.requireStore()
    const hooks = this.requireHooks()
    this.resolveLocation((location: ObservingLocationSnapshot) => {
      const now = new Date()
      const json = buildObservingExportJson(store.records, store.heroKey, location, now,
        I18n.t('obs_copied_title'))
      this.requireMediaPort().saveTextFileAs(json, observingExportFileName(now), 'JSON|.json',
        (result: MediaSaveResult) => {
          if (result === MediaSaveResult.Saved) hooks.flashHint(I18n.t('obs_exported'))
          else if (result === MediaSaveResult.Failed) hooks.flashHint(I18n.t('obs_share_failed'))
        })
    })
  }

  // CLI exportObservingJson 固定缓存路径（不弹 picker）。
  writeExportCache(json: string): string {
    return this.requireImportPort().writeCacheText('observing-log.json', json)
  }

  // 导入 JSON：格式检测与对象逆映射在纯函数；控制器负责合并策略与提示。
  // content = 'targets'（仅目标）| 'full'（完整记录，含观测地点/时间/备注）。
  applyImportText(text: string, strategy: string, content: string): void {
    const store = this.requireStore()
    const hooks = this.requireHooks()
    let parsed: ObservingImportResult
    try {
      parsed = parseObservingImportText(text)
    } catch (_e) {
      hooks.flashHint(I18n.t('obs_import_failed'))
      return
    }
    if (!parsed.ok) {
      hooks.flashHint(parsed.error === 'newer_version' ? I18n.t('obs_import_newer') : I18n.t('obs_import_failed'))
      return
    }
    const fullRequested = content === 'full'
    const fullAvailable = parsed.hasRecordsBlock
    const targetsOnly = !fullRequested || !fullAvailable
    const incoming = targetsOnly
      ? parsed.records.map((record: ObservingTargetRecord) => stripObservedRecordState(record))
      : parsed.records
    const importedHeroKey = targetsOnly ? '' : parsed.heroKey
    hooks.flashHint(I18n.t('obs_import_resolving'))
    this.resolveImportedRecords(incoming,
      (imported: ObservingTargetRecord[], _resolvedCount: number, skippedByResolver: number) => {
        try {
          if (strategy === 'replace') {
            const heroKey = importedHeroKey.length > 0 && imported.some((record: ObservingTargetRecord) =>
              record.key === importedHeroKey) ? importedHeroKey : ''
            store.replaceAll(imported, heroKey)
          } else {
            const merged = mergeImportedRecords(store.records, imported)
            const currentHero = store.heroKey
            const heroExists = currentHero.length > 0 && merged.some((record: ObservingTargetRecord) =>
              record.key === currentHero)
            store.replaceAll(merged, heroExists ? currentHero : importedHeroKey)
          }
          const skipped = parsed.skipped + skippedByResolver
          const suffix = skipped > 0 ? '，' + I18n.format('obs_import_skipped', [skipped.toString()]) : ''
          hooks.flashHint(I18n.format('obs_imported', [imported.length.toString()]) + suffix)
          if (fullRequested && !fullAvailable) {
            hooks.flashHint(I18n.t('obs_import_full_unavailable'))
          } else if (!targetsOnly) {
            // 合并时本地已观测记录会保留本地地点/时间；跳转以最终落库的记录为准。
            const importedKeys = new Set<string>(imported.map((record: ObservingTargetRecord) => record.key))
            const landed = store.records.filter((record: ObservingTargetRecord) =>
              importedKeys.has(record.key))
            this.jumpToImportedObservation(landed)
          }
        } catch (_e) {
          hooks.flashHint(I18n.t('obs_import_failed'))
        }
      })
  }

  importFromFile(strategy: string, content: string): void {
    const importPort = this.requireImportPort()
    importPort.pickJsonFile().then((result: MediaImportResult) => {
      if (result.cancelled) return
      try {
        const text = importPort.readTextFile(result.path, 1048576, 'observing list')
        importPort.deleteFile(result.path)
        this.applyImportText(text, strategy, content)
      } catch (_e) {
        this.requireHooks().flashHint(I18n.t('obs_import_failed'))
      }
    })
  }

  scanImport(strategy: string, content: string): void {
    const hooks = this.requireHooks()
    this.requireImportPort().scanQr().then((result) => {
      if (result.status === 'permission') {
        hooks.flashHint(I18n.t('obs_import_permission_denied'))
        return
      }
      if (result.status === 'cancelled') {
        hooks.flashHint(I18n.t('obs_import_scan_cancelled'))
        return
      }
      if (result.status !== 'ok' || result.text.length === 0) {
        hooks.flashHint(I18n.t('obs_import_scan_failed'))
        return
      }
      this.applyImportText(result.text, strategy, content)
    }).catch(() => {
      hooks.flashHint(I18n.t('obs_import_scan_failed'))
    })
  }

  // 标记后的 best-effort 元数据补写（getSimulationTime / getObserverInfo）。
  // 桥不可达（UI-only 模拟器）时保持 -1/''，不阻塞标记；store 会校验 observedAt 未变才写。
  enrichObservedRecord(key: string, observedAt: number, detectTimeMode: boolean = true): void {
    const store = this.requireStore()
    const port = this.requirePort()
    port.requestInteractive('getSimulationTime', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      const jd = Number(r.jd)
      if (Number.isFinite(jd)) store.setObservedJd(key, observedAt, jd)
      // 核心判据：isRealtime 容忍启动时钟偏移；字段缺失（旧引擎）按实时处理，
      // 显式时间戳（CLI/恢复数据）强制实时。
      store.setObservedTimeMode(key, observedAt,
        detectTimeMode && r.isRealtime === false ? 'simulated' : 'live')
    })
    port.requestInteractive('getObserverInfo', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      const timeZone = r.timeZone !== undefined && r.timeZone !== null ? String(r.timeZone) : ''
      if (timeZone.length > 0) store.setObservedTimeZone(key, observedAt, timeZone)
      // 记录观测时的观测地点，供“回到观测时”和完整记录导入后跳转。
      store.setObservedLocation(key, observedAt,
        Number(r.latitude), Number(r.longitude), Number(r.altitude),
        r.name !== undefined && r.name !== null ? String(r.name) : '',
        r.planet !== undefined && r.planet !== null ? String(r.planet) : 'Earth')
    })
  }

  // CLI 观测命令：宿主只解析事件并转交；返回 false 表示不是观测命令。
  handleUiCommand(commandName: string, payload: string, requestId: string): boolean {
    const store = this.requireStore()
    const hooks = this.requireHooks()
    if (commandName === 'setObservingTab') {
      const tab = payload.trim()
      hooks.ensureObservingPanel()
      store.setActiveTab(tab)
      return true
    }
    if (commandName === 'setObservingTargetObserved') {
      const separator = payload.lastIndexOf('|')
      if (separator <= 0) return true
      const key = payload.substring(0, separator).trim()
      const value = payload.substring(separator + 1).trim()
      let observed = true
      let timestamp = -1
      if (value === '0') {
        observed = false
      } else if (value !== '1') {
        const parsed = Number(value)
        if (!Number.isFinite(parsed) || parsed <= 0) return true
        timestamp = Math.floor(parsed)
      }
      hooks.ensureObservingPanel()
      this.markObserved(key, observed, timestamp)
      return true
    }
    if (commandName === 'setObservingNotes') {
      let key = ''
      let notes = ''
      if (payload.startsWith('{')) {
        try {
          const parsed = JSON.parse(payload) as Record<string, Object>
          key = parsed['key'] !== undefined && parsed['key'] !== null ? String(parsed['key']).trim() : ''
          notes = parsed['notes'] !== undefined && parsed['notes'] !== null ? String(parsed['notes']) : ''
        } catch (_e) {
          return true
        }
      } else {
        const separator = payload.indexOf('|')
        if (separator <= 0) return true
        key = payload.substring(0, separator).trim()
        notes = payload.substring(separator + 1)
      }
      if (key.length === 0) return true
      hooks.ensureObservingPanel()
      store.setNotes(key, notes.trim())
      return true
    }
    if (commandName === 'importObservingLog') {
      // CLI 测试入口：{ text, strategy: 'merge'|'replace', content: 'targets'|'full' }
      try {
        const parsed = JSON.parse(payload) as Record<string, Object>
        const text = parsed['text'] !== undefined && parsed['text'] !== null ? String(parsed['text']) : ''
        const strategy = parsed['strategy'] !== undefined && parsed['strategy'] !== null
          ? String(parsed['strategy']).trim() : 'merge'
        const content = parsed['content'] !== undefined && parsed['content'] !== null
          ? String(parsed['content']).trim() : 'targets'
        if (text.length === 0 || (strategy !== 'merge' && strategy !== 'replace') ||
          (content !== 'targets' && content !== 'full')) return true
        hooks.ensureObservingPanel()
        this.applyImportText(text, strategy, content)
      } catch (_e) {
        return true
      }
      return true
    }
    if (commandName === 'jumpToObservedState') {
      const key = payload.trim()
      if (key.length === 0) return true
      const record = store.recordByKey(key)
      if (record === null || record.observedAt < 0) return true
      hooks.ensureObservingPanel()
      this.jumpToObservedState(record)
      return true
    }
    if (commandName === 'removeObservingTarget') {
      const key = payload.trim()
      if (key.length === 0 || store.recordByKey(key) === null) return true
      hooks.ensureObservingPanel()
      this.removeTarget(key)
      return true
    }
    if (commandName === 'clearObservingTimestamps') {
      hooks.ensureObservingPanel()
      this.clearTimestamps()
      return true
    }
    if (commandName === 'addObservingCustomTarget') {
      const parts = payload.split('|')
      if (parts.length < 3 || parts.length > 4) return true
      const name = parts[0].trim()
      if (name.length === 0) return true
      const input: ObservingCustomTargetInput = {
        name: name,
        raText: parts[1],
        decText: parts[2],
        mode: parts.length > 3 ? parts[3].trim() : 'j2000',
        notes: '',
        centerAfter: false,
        overrideKey: ''
      }
      hooks.ensureObservingPanel()
      this.submitCustomTarget(input, (ok: boolean, errorCode: string) => {
        if (!ok) {
          hooks.flashHint(errorCode === 'convert' ? I18n.t('obs_convert_unavailable')
            : (errorCode === 'dec' ? I18n.t('obs_custom_bad_dec') : I18n.t('obs_custom_bad_ra')))
        }
      })
      return true
    }
    if (commandName === 'exportObservingJson') {
      this.resolveLocation((location: ObservingLocationSnapshot) => {
        const now = new Date()
        const json = buildObservingExportJson(store.records, store.heroKey, location, now,
          I18n.t('obs_copied_title'))
        try {
          const path = this.writeExportCache(json)
          const bytes = this.requireMediaPort().fileSize(path)
          hooks.publishExportState(JSON.stringify({
            ok: true, requestId: requestId, path: path, bytes: bytes
          }))
        } catch (e) {
          hooks.publishExportState(JSON.stringify({
            ok: false, requestId: requestId, error: String(e)
          }))
        }
      })
      return true
    }
    if (commandName === 'setObservingHero') {
      const key = payload.trim()
      hooks.ensureObservingPanel()
      store.setHeroKey(key)
      return true
    }
    return false
  }
}
