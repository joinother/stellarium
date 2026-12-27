// 空间站凌掩天体控制器：卫星凌日/凌月/凌行星扫描、本地重算、筛选弹窗、详情/地图选中与跳转；
// 一期新增保存条件+结果快照导入天象日历、进程存活期间按当前筛选/星历更新自动计算。
// 依赖 CommandPort、SatelliteTransitStore（卫星数据）、SatelliteTransitSavedStore（快照）与共享事件 UI 状态；
// 不 import ArkUI/@ohos/getUIContext，不接收完整 AstroStore；计时/请求序号自持。
import {
  StellariumBridgeResponse,
  SatelliteTransitItem,
  SatelliteTransitListResponse,
  SatelliteTransitLocalResult,
  SatelliteTransitLocalSite,
  SatelliteTransitSourceStatus,
  OccultationGenericProbe
} from '../pages/StellariumTypes'
import {
  SatelliteTransitSavedEntry,
  SatelliteTransitSavedCondition,
  SatelliteTransitSavedObserver,
  SatelliteTransitSavedResult
} from '../common/types/SatelliteTransitSavedTypes'
import { CommandPort } from '../bridge/CommandPort'
import { SatelliteTransitStore } from '../state/SatelliteTransitStore'
import { SatelliteTransitSavedStore } from '../state/SatelliteTransitSavedStore'
import { OccultationPredictStore } from '../state/OccultationPredictStore'
import { occultationEventFromSatelliteTransit } from '../common/derive/occultationEvents'
import {
  OccultationSatelliteViewSite,
  OccultationViewRequest,
  occultationViewForSavedTransit,
  occultationViewFromSatellite
} from '../common/derive/occultationView'
import { satelliteLocalLines } from '../common/derive/occultationFormat'
import { occultationContactsForSatellite } from '../common/derive/occultationContacts'
import { currentSystemJD } from '../common/derive/astro'
import {
  SATELLITE_TRANSIT_AUTO_ENTRY_ID,
  SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS,
  SATELLITE_TRANSIT_SAVED_MAX_ITEMS,
  buildSatelliteTransitSingleEntry,
  cloneSatelliteTransitItem,
  cloneSatelliteTransitSavedEntry,
  findSavedTransitMatch,
  isSatelliteTransitSingleEventEntry,
  satelliteTransitConditionFingerprint,
  satelliteTransitEventIncludedInCalendar,
  satelliteTransitExactJd,
  satelliteTransitKindForItem,
  satelliteTransitResultId,
  satelliteTransitSavedRecomputeWindow,
  satelliteTransitSourceFingerprint,
  satelliteTransitTargetLabel
} from '../common/derive/satelliteTransitCalendar'
import { AstroWorkerCoordinator } from './AstroWorkerCoordinator'

export interface SatelliteTransitContext {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
  label?: string
}

export interface SatelliteTransitHostHooks {
  publishAstroPanelState(): void
  scrollAstroPanelToTop(): void
  currentContext(): SatelliteTransitContext
  isEarthObserver(): boolean
  executeOccultationView(request: OccultationViewRequest): void
  persistSatelliteTransitSettings(json: string): void
  currentLanguage?: () => string
  notifySavedTransitChanged?: () => void
  canAutoSync?: () => boolean
  isWorkerSlotBusy?: () => boolean
  workerCoordinator?: AstroWorkerCoordinator
  flashMessage?: (text: string) => void
}

interface SatelliteTransitQueryPayload {
  fromJd: number
  toJd: number
  latitude: number
  longitude: number
  altKm: number
  travelRadiusKm: number
  satellites: Array<string>
  targets: Array<string>
  minTargetAltitudeDeg: number
  limit: number
}

interface SatelliteLocalQueryPayload {
  satelliteId: string
  target: string
  jd: number
  latitude: number
  longitude: number
  altKm: number
}

interface SatelliteTransitScanRequest {
  latitude: number
  longitude: number
  altitudeM: number
  label: string
  satellites: Array<string>
  targets: Array<string>
  customIds: string
  radiusKm: number
  days: number
  minAltitudeDeg: number
  localVisibleOnly: boolean
  observerPlanet: string
}

interface SatelliteTransitScanMeta {
  fromJd: number
  toJd: number
  latitude: number
  longitude: number
  altitudeM: number
  label: string
  satellites: Array<string>
  targets: Array<string>
  customIds: string
  radiusKm: number
  days: number
  minAltitudeDeg: number
  localVisibleOnly: boolean
  observerPlanet: string
  generatedAt: number
  warnings: Array<string>
  skippedSatellites: Array<string>
  truncated: boolean
  sourceStatuses: Array<SatelliteTransitSourceStatus>
}

const AUTO_SYNC_DEBOUNCE_MS: number = 1000
const AUTO_SYNC_RETRY_MS: number = 60000
const WORKER_BG_AUTO_SYNC: string = 'satellite-auto'
const WORKER_FG_LOAD: string = 'satellite-load'
const WORKER_FG_LOCAL: string = 'satellite-local'
const WORKER_FG_SAVED_RECOMPUTE: string = 'satellite-saved-recompute'
const WORKER_FG_JUMP: string = 'satellite-jump'
const WORKER_FG_SAVED_VIEW: string = 'satellite-saved-view'
const WORKER_FG_PROBE_PREFIX: string = 'satellite-probe-'

interface SatelliteSavedRecomputeTask {
  entryId: string
  autoTriggered: boolean
}

export class SatelliteTransitController {
  private port: CommandPort
  private store: SatelliteTransitStore
  private savedStore: SatelliteTransitSavedStore
  private ui: OccultationPredictStore
  private hooks: SatelliteTransitHostHooks
  private loadSequence: number = 0
  private localSequence: number = 0
  private jumpSequence: number = 0
  private savedRecomputeSequence: number = 0
  private savedViewSequence: number = 0
  private lastScanMeta: SatelliteTransitScanMeta | undefined = undefined
  private autoSyncTimer: number = 0
  private autoSyncGeneration: number = 0
  private autoSyncRunningGeneration: number = 0
  private autoSyncInFlight: boolean = false
  private autoSyncPending: boolean = false
  private savedRecomputeQueue: Array<SatelliteSavedRecomputeTask> = []
  private probeSequence: number = 0
  private activeProbeOwners: Array<string> = []
  private disposed: boolean = false

  constructor(port: CommandPort, store: SatelliteTransitStore, savedStore: SatelliteTransitSavedStore,
    ui: OccultationPredictStore, hooks: SatelliteTransitHostHooks) {
    this.port = port
    this.store = store
    this.savedStore = savedStore
    this.ui = ui
    this.hooks = hooks
    if (this.hooks.workerCoordinator !== undefined) {
      this.hooks.workerCoordinator.registerBackground(
        WORKER_BG_AUTO_SYNC,
        (): void => { this.interruptAutoSync() },
        (): void => { this.resumeAutoSync() })
    }
  }

  private beginForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.beginForeground(owner)
  }

  private endForeground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.endForeground(owner)
  }

  private tryBeginBackground(owner: string): boolean {
    if (this.hooks.workerCoordinator === undefined) return true
    return this.hooks.workerCoordinator.tryBeginBackground(owner)
  }

  private endBackground(owner: string): void {
    if (this.hooks.workerCoordinator !== undefined) this.hooks.workerCoordinator.endBackground(owner)
  }

  private isForegroundBusy(): boolean {
    return this.hooks.workerCoordinator !== undefined && this.hooks.workerCoordinator.isForegroundBusy()
  }

  private endProbeOwner(owner: string): void {
    this.activeProbeOwners = this.activeProbeOwners.filter((item: string) => item !== owner)
    this.endForeground(owner)
  }

  private lang(): string {
    return this.hooks.currentLanguage !== undefined ? this.hooks.currentLanguage() : 'zh'
  }

  private isZh(): boolean {
    return this.lang().toLowerCase().startsWith('zh')
  }

  private flash(text: string): void {
    if (this.hooks.flashMessage !== undefined) this.hooks.flashMessage(text)
  }

  private notifySavedChanged(): void {
    if (this.hooks.notifySavedTransitChanged !== undefined) this.hooks.notifySavedTransitChanged()
  }

  cancelLoad(): void {
    ++this.loadSequence
    this.store.loading = false
    this.endForeground(WORKER_FG_LOAD)
  }

  cancelLocal(): void {
    ++this.localSequence
    this.store.localLoading = false
    this.endForeground(WORKER_FG_LOCAL)
  }

  dispose(): void {
    this.disposed = true
    ++this.loadSequence
    ++this.localSequence
    ++this.jumpSequence
    ++this.savedRecomputeSequence
    ++this.savedViewSequence
    this.autoSyncInFlight = false
    this.autoSyncPending = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    this.endBackground(WORKER_BG_AUTO_SYNC)
    this.endForeground(WORKER_FG_LOAD)
    this.endForeground(WORKER_FG_LOCAL)
    this.endForeground(WORKER_FG_SAVED_RECOMPUTE)
    this.endForeground(WORKER_FG_JUMP)
    this.endForeground(WORKER_FG_SAVED_VIEW)
    const probes = this.activeProbeOwners.slice()
    for (let i = 0; i < probes.length; i++) this.endProbeOwner(probes[i])
  }

  isAutoSyncInFlight(): boolean {
    return this.autoSyncInFlight
  }

  private deferAutoSync(delayMs: number): void {
    if (this.disposed || this.autoSyncTimer !== 0) return
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = 0
      this.runAutoSync()
    }, Math.max(100, Math.round(delayMs))) as number
  }

  private workerSlotBusy(): boolean {
    return this.hooks.isWorkerSlotBusy !== undefined && this.hooks.isWorkerSlotBusy()
  }

  onInteractivePredictBusyChanged(busy: boolean): void {
    if (busy) {
      this.interruptAutoSync()
      return
    }
    this.resumeAutoSync()
  }

  // 前台长任务开始时只把后台自动同步标记为失效并停表，不额外发 cancel，
  // 避免取消刚启动的前台任务；前台全部结束后由 coordinator 恢复调度。
  private interruptAutoSync(): void {
    this.endBackground(WORKER_BG_AUTO_SYNC)
    this.autoSyncGeneration += 1
    this.autoSyncInFlight = false
    this.autoSyncPending = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    if (this.store.autoSyncRunning) {
      this.store.autoSyncRunning = false
      this.hooks.publishAstroPanelState()
    }
  }

  private resumeAutoSync(): void {
    if (this.disposed) return
    if (!this.savedStore.autoSyncEnabled) return
    if (this.isForegroundBusy()) return
    if (!this.canAutoSyncNow()) return
    this.scheduleAutoSync('foreground-done', 300)
  }

  private scanIds(): Array<string> {
    const ids: Array<string> = []
    const append = (value: string): void => {
      const clean = value.trim()
      if (clean.length > 0 && !ids.includes(clean)) ids.push(clean)
    }
    const selected = this.store.selectedSats
    for (let i = 0; i < selected.length; i++) {
      const key = selected[i].trim()
      if (key.length === 0) continue
      if (key === 'custom') {
        const raw = this.store.customIds
        const parts = raw.split(/[\s,;，；]+/)
        for (let j = 0; j < parts.length; j++) append(parts[j])
      } else {
        append(key)
      }
    }
    if (ids.length === 0) {
      ids.push('48274')
      ids.push('25544')
    }
    return ids.sort()
  }

  private scanTargets(): Array<string> {
    const allowed = ['sun', 'moon', 'mercury', 'venus', 'mars', 'jupiter', 'saturn']
    const targets: Array<string> = []
    const selected = this.store.targets
    for (let i = 0; i < selected.length; i++) {
      const clean = selected[i].trim().toLowerCase()
      if (allowed.includes(clean) && !targets.includes(clean)) targets.push(clean)
    }
    if (targets.length === 0) {
      targets.push('sun')
      targets.push('moon')
    }
    return targets.sort()
  }

  private currentRequest(): SatelliteTransitScanRequest {
    const context = this.hooks.currentContext()
    return {
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: Math.max(0, context.altitudeM),
      label: context.label !== undefined ? context.label.trim() : '',
      satellites: this.scanIds(),
      targets: this.scanTargets(),
      customIds: this.store.customIds,
      radiusKm: Math.max(0, Math.min(2000, this.store.radiusKm)),
      days: Math.max(0.25, Math.min(15, this.store.days)),
      minAltitudeDeg: Math.max(0, Math.min(90, this.store.minAltitudeDeg)),
      localVisibleOnly: this.store.localVisibleOnly,
      observerPlanet: 'Earth'
    }
  }

  private capAutoRequestDays(request: SatelliteTransitScanRequest): SatelliteTransitScanRequest {
    const days = Math.max(0.25, Math.min(SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS, request.days))
    return {
      latitude: request.latitude,
      longitude: request.longitude,
      altitudeM: request.altitudeM,
      label: request.label,
      satellites: request.satellites.slice(),
      targets: request.targets.slice(),
      customIds: request.customIds,
      radiusKm: request.radiusKm,
      days: days,
      minAltitudeDeg: request.minAltitudeDeg,
      localVisibleOnly: request.localVisibleOnly,
      observerPlanet: request.observerPlanet
    }
  }

  private payloadFromRequest(request: SatelliteTransitScanRequest, fromJd: number, toJd: number): SatelliteTransitQueryPayload {
    return {
      fromJd: fromJd,
      toJd: toJd,
      latitude: request.latitude,
      longitude: request.longitude,
      altKm: request.altitudeM / 1000,
      travelRadiusKm: request.radiusKm,
      satellites: request.satellites.slice(),
      targets: request.targets.slice(),
      minTargetAltitudeDeg: request.minAltitudeDeg,
      limit: SATELLITE_TRANSIT_SAVED_MAX_ITEMS
    }
  }

  private enrichScanItems(raw: SatelliteTransitListResponse, payload: SatelliteTransitQueryPayload): Array<SatelliteTransitItem> {
    const list = Array.isArray(raw.events) ? raw.events as Array<SatelliteTransitItem> : []
    const items: Array<SatelliteTransitItem> = []
    const responseSite = raw.site
    const siteLat = responseSite !== undefined && typeof responseSite.latitude === 'number' &&
      Number.isFinite(responseSite.latitude) ? responseSite.latitude : payload.latitude
    const siteLon = responseSite !== undefined && typeof responseSite.longitude === 'number' &&
      Number.isFinite(responseSite.longitude) ? responseSite.longitude : payload.longitude
    const siteAltKm = responseSite !== undefined && typeof responseSite.altKm === 'number' &&
      Number.isFinite(responseSite.altKm) ? responseSite.altKm : payload.altKm
    for (let i = 0; i < list.length; i++) {
      const item = list[i]
      if (item === undefined || item === null) continue
      if (typeof item.observerAltitudeM !== 'number' || !Number.isFinite(item.observerAltitudeM)) {
        if (item.localSite !== undefined && typeof item.localSite.altKm === 'number' &&
          Number.isFinite(item.localSite.altKm)) {
          item.observerAltitudeM = item.localSite.altKm * 1000
        } else {
          item.observerAltitudeM = Math.max(0, siteAltKm * 1000)
        }
      }
      if (item.localSite === undefined) {
        const site: SatelliteTransitLocalSite = { latitude: siteLat, longitude: siteLon, altKm: siteAltKm }
        item.localSite = site
      }
      items.push(item)
    }
    return items
  }

  private parseGeneratedAt(raw: SatelliteTransitListResponse): number {
    if (typeof raw.generatedAt === 'string' && raw.generatedAt.length > 0) {
      const parsed = Date.parse(raw.generatedAt)
      if (Number.isFinite(parsed) && parsed > 0) return parsed
    }
    return Date.now()
  }

  private buildScanMeta(request: SatelliteTransitScanRequest, payload: SatelliteTransitQueryPayload,
    raw: SatelliteTransitListResponse): SatelliteTransitScanMeta {
    const site = raw.site
    const latitude = site !== undefined && typeof site.latitude === 'number' && Number.isFinite(site.latitude)
      ? site.latitude : request.latitude
    const longitude = site !== undefined && typeof site.longitude === 'number' && Number.isFinite(site.longitude)
      ? site.longitude : request.longitude
    const altKm = site !== undefined && typeof site.altKm === 'number' && Number.isFinite(site.altKm)
      ? site.altKm : payload.altKm
    const warnings: Array<string> = []
    if (Array.isArray(raw.warnings)) {
      for (let i = 0; i < raw.warnings.length; i++) {
        if (typeof raw.warnings[i] === 'string') warnings.push(String(raw.warnings[i]))
      }
    }
    const skipped: Array<string> = []
    if (Array.isArray(raw.skippedSatellites)) {
      for (let i = 0; i < raw.skippedSatellites.length; i++) {
        if (typeof raw.skippedSatellites[i] === 'string') skipped.push(String(raw.skippedSatellites[i]))
      }
    }
    const statuses: Array<SatelliteTransitSourceStatus> = Array.isArray(raw.satellites)
      ? (raw.satellites as Array<SatelliteTransitSourceStatus>).slice() : []
    const fromJd = typeof raw.fromJd === 'number' && Number.isFinite(raw.fromJd) && raw.fromJd > 0
      ? raw.fromJd : payload.fromJd
    const toJd = typeof raw.toJd === 'number' && Number.isFinite(raw.toJd) && raw.toJd > fromJd
      ? raw.toJd : payload.toJd
    return {
      fromJd: fromJd,
      toJd: toJd,
      latitude: latitude,
      longitude: longitude,
      altitudeM: Math.max(0, altKm * 1000),
      label: request.label,
      satellites: request.satellites.slice(),
      targets: request.targets.slice(),
      customIds: request.customIds,
      radiusKm: request.radiusKm,
      days: Math.max(0.25, Math.min(15, (toJd - fromJd) > 0 ? (toJd - fromJd) : request.days)),
      minAltitudeDeg: request.minAltitudeDeg,
      localVisibleOnly: request.localVisibleOnly,
      observerPlanet: request.observerPlanet,
      generatedAt: this.parseGeneratedAt(raw),
      warnings: warnings,
      skippedSatellites: skipped,
      truncated: warnings.includes('scan-truncated'),
      sourceStatuses: statuses
    }
  }

  private conditionFromMeta(meta: SatelliteTransitScanMeta): SatelliteTransitSavedCondition {
    const observer: SatelliteTransitSavedObserver = {
      planet: meta.observerPlanet,
      latitude: meta.latitude,
      longitude: meta.longitude,
      altitudeM: meta.altitudeM
    }
    if (meta.label.length > 0) observer.label = meta.label
    return {
      observer: observer,
      fromJd: meta.fromJd,
      toJd: meta.toJd,
      satellites: meta.satellites.slice(),
      targets: meta.targets.slice(),
      customIds: meta.customIds,
      radiusKm: meta.radiusKm,
      days: meta.days,
      minAltitudeDeg: meta.minAltitudeDeg,
      localVisibleOnly: meta.localVisibleOnly
    }
  }

  private itemsForCondition(items: Array<SatelliteTransitItem>, localVisibleOnly: boolean): Array<SatelliteTransitItem> {
    const out: Array<SatelliteTransitItem> = []
    for (let i = 0; i < items.length && out.length < SATELLITE_TRANSIT_SAVED_MAX_ITEMS; i++) {
      const item = items[i]
      if (localVisibleOnly && item.localVisible !== true) continue
      out.push(cloneSatelliteTransitItem(item))
    }
    return out
  }

  private buildSavedEntry(id: string, name: string, includeInCalendar: boolean, autoSync: boolean,
    windowMode: 'fixed' | 'rolling', autoUpdate: boolean, condition: SatelliteTransitSavedCondition,
    itemsRaw: Array<SatelliteTransitItem>, meta: SatelliteTransitScanMeta, lastSuccessAt: number,
    allSourceItems: Array<SatelliteTransitItem>): SatelliteTransitSavedEntry {
    const items = this.itemsForCondition(itemsRaw, condition.localVisibleOnly)
    const fingerprint = satelliteTransitConditionFingerprint(condition)
    const sourceFingerprint = satelliteTransitSourceFingerprint(meta.sourceStatuses, allSourceItems)
    const result: SatelliteTransitSavedResult = {
      resultId: satelliteTransitResultId(fingerprint, meta.generatedAt),
      generatedAt: meta.generatedAt,
      sourceKind: 'local-scan',
      warnings: meta.warnings.slice(),
      skippedSatellites: meta.skippedSatellites.slice(),
      eventCount: items.length,
      truncated: meta.truncated,
      sourceFingerprint: sourceFingerprint,
      lastSuccessAt: lastSuccessAt,
      items: items
    }
    return {
      schemaVersion: 1,
      id: id,
      name: name,
      includeInCalendar: includeInCalendar,
      autoSync: autoSync,
      windowMode: windowMode,
      autoUpdate: autoUpdate,
      condition: condition,
      result: result,
      fingerprint: fingerprint,
      updatedAt: Date.now()
    }
  }

  private defaultAutoName(): string {
    return this.isZh() ? '当前筛选（自动同步）' : 'Current filter (auto)'
  }

  private defaultConditionName(condition: SatelliteTransitSavedCondition): string {
    const zh = this.isZh()
    const targetParts: Array<string> = []
    for (let i = 0; i < condition.targets.length; i++) {
      targetParts.push(satelliteTransitTargetLabel(condition.targets[i], this.lang()))
    }
    const targetText = targetParts.length > 0 ? targetParts.join('/') : (zh ? '天体' : 'targets')
    const fromMs = Math.round((condition.fromJd - 2440587.5) * 86400000)
    const toMs = Math.round((condition.toJd - 2440587.5) * 86400000)
    const fromDate = new Date(fromMs)
    const toDate = new Date(toMs)
    const pad = (n: number): string => n < 10 ? '0' + n.toString() : n.toString()
    const range = `${pad(fromDate.getMonth() + 1)}-${pad(fromDate.getDate())} → ${pad(toDate.getMonth() + 1)}-${pad(toDate.getDate())}`
    const label = (condition.observer.label ?? '').trim()
    if (label.length > 0) {
      return zh ? `${label} · 凌${targetText} · ${range}` : `${label} · ${targetText} transits · ${range}`
    }
    return zh ? `凌${targetText} · ${range}` : `${targetText} transits · ${range}`
  }

  private fingerprintHash(fingerprint: string): string {
    let hash = 2166136261
    for (let i = 0; i < fingerprint.length; i++) {
      hash ^= fingerprint.charCodeAt(i)
      hash = Math.imul(hash, 16777619)
    }
    return (hash >>> 0).toString(16)
  }

  private updateAutoEntryFromScan(request: SatelliteTransitScanRequest, payload: SatelliteTransitQueryPayload,
    raw: SatelliteTransitListResponse, items: Array<SatelliteTransitItem>): void {
    if (!this.savedStore.autoSyncEnabled) return
    const autoRequest = this.capAutoRequestDays(request)
    const autoPayload = this.payloadFromRequest(autoRequest, payload.fromJd, payload.fromJd + autoRequest.days)
    const meta = this.buildScanMeta(autoRequest, autoPayload, raw)
    meta.fromJd = autoPayload.fromJd
    meta.toJd = autoPayload.toJd
    meta.days = autoRequest.days
    const limited: Array<SatelliteTransitItem> = []
    for (let i = 0; i < items.length; i++) {
      const jd = satelliteTransitExactJd(items[i])
      if (!Number.isFinite(jd) || jd < meta.fromJd || jd >= meta.toJd) continue
      limited.push(items[i])
    }
    const existing = this.savedStore.autoEntry()
    const condition = this.conditionFromMeta(meta)
    const entry = this.buildSavedEntry(
      SATELLITE_TRANSIT_AUTO_ENTRY_ID,
      existing !== undefined ? existing.name : this.defaultAutoName(),
      existing !== undefined ? existing.includeInCalendar : true,
      true,
      'rolling',
      true,
      condition,
      limited,
      meta,
      Date.now(),
      items
    )
    this.savedStore.upsertEntry(entry)
    this.store.autoSyncLastSuccessAt = entry.result.lastSuccessAt !== undefined ? entry.result.lastSuccessAt : Date.now()
    this.store.autoSyncLastError = ''
  }

  load(): void {
    const port = this.port
    if (port === null) return
    if (!this.hooks.isEarthObserver()) {
      this.store.data = []
      this.store.loaded = true
      this.store.loading = false
      this.store.error = '卫星凌日/凌月需要以地球为观测点。'
      this.hooks.publishAstroPanelState()
      return
    }
    const requestId = ++this.loadSequence
    const request = this.currentRequest()
    const fromJd = currentSystemJD()
    // 扫描起始时间使用设备当前系统时间，不跟随星图仿真时间。
    const payload = this.payloadFromRequest(request, fromJd, fromJd + request.days)
    this.store.loading = true
    this.store.error = ''
    this.store.localResult = undefined
    this.store.localError = ''
    this.hooks.publishAstroPanelState()
    this.beginForeground(WORKER_FG_LOAD)
    port.requestLongRunning('getSatelliteTransits', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.endForeground(WORKER_FG_LOAD)
      this.store.loading = false
      const raw = r as Object as SatelliteTransitListResponse
      if (raw.ok === true && Array.isArray(raw.events)) {
        const list = this.enrichScanItems(raw, payload)
        this.store.data = list
        this.store.oemStatus = Array.isArray(raw.satellites) ? raw.satellites : []
        this.store.loaded = true
        this.store.error = ''
        this.lastScanMeta = this.buildScanMeta(request, payload, raw)
        this.updateAutoEntryFromScan(request, payload, raw, list)
        const visible = this.store.filtered()
        let stillThere = false
        for (let i = 0; i < visible.length; i++) {
          if (visible[i].id === this.store.selectedId) { stillThere = true; break }
        }
        if (!stillThere) {
          this.store.selectedId = visible.length > 0 ? (visible[0].id ?? '') : ''
          this.store.localResult = undefined
          this.store.localError = ''
        }
        if (visible.length === 0) this.ui.extraDetailOpen = false
        if (this.savedStore.autoSyncEnabled) this.notifySavedChanged()
      } else {
        this.store.error = typeof r.error === 'string' ? r.error : '卫星凌日扫描失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.endForeground(WORKER_FG_LOAD)
      this.store.loading = false
      this.store.error = typeof failure.error === 'string' ? failure.error : '卫星凌日扫描超时，请缩短范围或稍后重试。'
      this.hooks.publishAstroPanelState()
    }, (progress: StellariumBridgeResponse) => {}, 300, () => requestId !== this.loadSequence)
  }

  // ---- Background auto sync (process-alive Phase 1) ----

  scheduleAutoSync(_reason: string, delayMs: number = AUTO_SYNC_DEBOUNCE_MS): void {
    if (this.disposed) return
    if (!this.savedStore.autoSyncEnabled) return
    if (this.autoSyncInFlight) {
      // A new trigger (catalog/observer/foreground) must queue one follow-up run
      // instead of cancelling the in-flight poll loop, which stops silently and
      // would leave autoSyncInFlight stuck forever.
      this.autoSyncPending = true
      return
    }
    this.autoSyncGeneration += 1
    this.autoSyncPending = true
    const delay = Math.max(50, Math.round(delayMs))
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = 0
      this.runAutoSync()
    }, delay) as number
  }

  private canAutoSyncNow(): boolean {
    if (this.disposed) return false
    if (!this.savedStore.autoSyncEnabled) return false
    if (this.port === null) return false
    if (!this.hooks.isEarthObserver()) return false
    if (this.hooks.canAutoSync !== undefined && !this.hooks.canAutoSync()) return false
    return true
  }

  private runAutoSync(): void {
    if (!this.canAutoSyncNow()) {
      this.autoSyncPending = false
      return
    }
    if (this.autoSyncInFlight) {
      this.autoSyncPending = true
      return
    }
    // The native astronomy worker is latest-wins: yield to an active lunar auto job,
    // manual prediction/recompute or manual satellite scan instead of cancelling it.
    if (this.workerSlotBusy()) {
      this.autoSyncPending = false
      this.deferAutoSync(1500)
      return
    }
    if (!this.tryBeginBackground(WORKER_BG_AUTO_SYNC)) {
      this.autoSyncPending = false
      this.deferAutoSync(1500)
      return
    }
    this.autoSyncPending = false
    this.autoSyncInFlight = true
    const port = this.port
    if (port === null) { this.autoSyncInFlight = false; this.endBackground(WORKER_BG_AUTO_SYNC); return }
    const generation = this.autoSyncGeneration
    this.autoSyncRunningGeneration = generation
    const request = this.capAutoRequestDays(this.currentRequest())
    const fromJd = currentSystemJD()
    const payload = this.payloadFromRequest(request, fromJd, fromJd + request.days)
    this.store.autoSyncRunning = true
    this.hooks.publishAstroPanelState()
    const finish = (): void => {
      this.autoSyncInFlight = false
      this.store.autoSyncRunning = false
      this.endBackground(WORKER_BG_AUTO_SYNC)
      const superseded = this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending
      this.autoSyncPending = false
      if (superseded && !this.disposed && this.savedStore.autoSyncEnabled && !this.isForegroundBusy()) {
        if (this.autoSyncTimer === 0) {
          this.autoSyncTimer = setTimeout(() => {
            this.autoSyncTimer = 0
            this.runAutoSync()
          }, 150) as number
        }
      }
      this.hooks.publishAstroPanelState()
    }
    port.requestLongRunning('getSatelliteTransits', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending) { finish(); return }
      const raw = r as Object as SatelliteTransitListResponse
      if (raw.ok !== true || !Array.isArray(raw.events)) {
        const rawError = typeof raw.error === 'string' ? raw.error : ''
        const message = rawError.length > 0 && rawError !== 'pending'
          ? rawError : (this.isZh() ? '自动计算超时' : 'Auto calculation timed out')
        this.recordAutoSyncFailure(message)
        finish()
        this.scheduleAutoSyncRetry()
        return
      }
      const items = this.enrichScanItems(raw, payload)
      const meta = this.buildScanMeta(request, payload, raw)
      const existing = this.savedStore.autoEntry()
      const condition = this.conditionFromMeta(meta)
      const entry = this.buildSavedEntry(
        SATELLITE_TRANSIT_AUTO_ENTRY_ID,
        existing !== undefined ? existing.name : this.defaultAutoName(),
        existing !== undefined ? existing.includeInCalendar : true,
        true,
        'rolling',
        true,
        condition,
        items,
        meta,
        Date.now(),
        items
      )
      this.savedStore.upsertEntry(entry)
      this.store.autoSyncLastSuccessAt = entry.result.lastSuccessAt !== undefined ? entry.result.lastSuccessAt : Date.now()
      this.store.autoSyncLastError = ''
      if (this.store.savedMessage.length === 0) {
        this.store.savedMessage = this.isZh()
          ? `自动更新完成：${entry.result.eventCount} 场事件`
          : `Auto sync updated: ${entry.result.eventCount} event(s)`
      }
      finish()
      this.notifySavedChanged()
    }, (failure: StellariumBridgeResponse) => {
      if (this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending) { finish(); return }
      const rawError = typeof failure.error === 'string' ? failure.error : ''
      const message = rawError.length > 0 && rawError !== 'pending'
        ? rawError : (this.isZh() ? '自动计算超时' : 'Auto calculation timed out')
      this.recordAutoSyncFailure(message)
      finish()
      this.scheduleAutoSyncRetry()
    }, (_progress: StellariumBridgeResponse) => {}, 1800, () => this.disposed || generation !== this.autoSyncGeneration)
  }

  private recordAutoSyncFailure(message: string): void {
    this.store.autoSyncLastError = message
    const existing = this.savedStore.autoEntry()
    if (existing !== undefined) {
      const copy = cloneSatelliteTransitSavedEntry(existing)
      copy.result.lastAttemptError = message
      this.savedStore.upsertEntry(copy)
    }
    this.hooks.publishAstroPanelState()
  }

  private scheduleAutoSyncRetry(): void {
    if (this.disposed || !this.canAutoSyncNow() || this.autoSyncTimer !== 0) return
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = 0
      this.runAutoSync()
    }, AUTO_SYNC_RETRY_MS) as number
  }

  setAutoSyncEnabled(enabled: boolean): void {
    if (this.savedStore.autoSyncEnabled === enabled) return
    this.savedStore.setAutoSyncEnabled(enabled)
    this.autoSyncGeneration += 1
    this.autoSyncInFlight = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    this.autoSyncPending = false
    if (!enabled) {
      this.store.autoSyncRunning = false
      this.endBackground(WORKER_BG_AUTO_SYNC)
    }
    this.store.savedMessage = enabled
      ? (this.isZh() ? '已开启当前筛选自动计算并导入天象日历' : 'Auto calculation for current filters enabled')
      : (this.isZh() ? '已关闭自动同步（保留手动保存条目）' : 'Auto sync disabled; manual entries kept')
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
    if (enabled) this.scheduleAutoSync('enabled', 200)
  }

  // ---- Saved condition / snapshot management ----

  hasCurrentScanForSave(): boolean {
    return this.lastScanMeta !== undefined && this.store.loaded && !this.store.loading
  }

  savedEntryForCurrentScan(): SatelliteTransitSavedEntry | undefined {
    if (!this.hasCurrentScanForSave() || this.lastScanMeta === undefined) return undefined
    const condition = this.conditionFromMeta(this.lastScanMeta)
    condition.localVisibleOnly = this.store.localVisibleOnly
    const fp = satelliteTransitConditionFingerprint(condition)
    for (let i = 0; i < this.savedStore.entries.length; i++) {
      const entry = this.savedStore.entries[i]
      if (entry.autoSync !== true && !isSatelliteTransitSingleEventEntry(entry) &&
        entry.id !== SATELLITE_TRANSIT_AUTO_ENTRY_ID && entry.fingerprint === fp) {
        return entry
      }
    }
    return undefined
  }

  saveAndImportToCalendar(name?: string): void {
    if (this.lastScanMeta === undefined || !this.store.loaded) {
      this.store.savedMessage = this.isZh() ? '请先完成一次卫星凌掩扫描。' : 'Run a satellite transit scan first.'
      this.hooks.publishAstroPanelState()
      return
    }
    const meta = this.lastScanMeta
    const condition = this.conditionFromMeta(meta)
    condition.localVisibleOnly = this.store.localVisibleOnly
    const fp = satelliteTransitConditionFingerprint(condition)
    const existing = this.savedEntryForCurrentScan()
    const id = existing !== undefined ? existing.id : this.resolveNewConditionId(fp)
    const cleanName = name !== undefined && name.trim().length > 0 ? name.trim()
      : (existing !== undefined ? existing.name : this.defaultConditionName(condition))
    const items = this.store.filtered()
    const entry = this.buildSavedEntry(id, cleanName, true, false, 'fixed',
      existing !== undefined ? existing.autoUpdate === true : false, condition, items, meta, Date.now(), this.store.data)
    this.savedStore.upsertEntry(entry, entry.result.items)
    this.store.savedMessage = this.isZh()
      ? (existing !== undefined ? `已更新并导入天象日历：${entry.result.eventCount} 场事件` : `已保存条件并导入天象日历：${entry.result.eventCount} 场事件`)
      : (existing !== undefined ? `Updated calendar import: ${entry.result.eventCount} event(s)` : `Saved condition to calendar: ${entry.result.eventCount} event(s)`)
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
  }

  eventInCalendar(item: SatelliteTransitItem): boolean {
    return satelliteTransitEventIncludedInCalendar(this.savedStore.entries, this.savedStore.hiddenEvents, item)
  }

  private singleEventObserver(item: SatelliteTransitItem): SatelliteTransitSavedObserver {
    const context = this.hooks.currentContext()
    let latitude = context.latitude
    let longitude = context.longitude
    let altitudeM = Math.max(0, context.altitudeM)
    let label = ''
    const site = item.localSite
    const currentLabel = (context.label ?? '').trim()
    const siteLatitude = site !== undefined && site.latitude !== undefined ? site.latitude : NaN
    const siteLongitude = site !== undefined && site.longitude !== undefined ? site.longitude : NaN
    const siteAltKm = site !== undefined && site.altKm !== undefined ? site.altKm : NaN
    if (site !== undefined && Number.isFinite(siteLatitude) && Number.isFinite(siteLongitude)) {
      latitude = siteLatitude
      longitude = siteLongitude
      if (typeof item.observerAltitudeM === 'number' && Number.isFinite(item.observerAltitudeM) &&
        item.observerAltitudeM >= 0) {
        altitudeM = item.observerAltitudeM
      } else if (Number.isFinite(siteAltKm) && siteAltKm >= 0) {
        altitudeM = siteAltKm * 1000
      }
      const sameSite = Math.abs(latitude - context.latitude) <= 0.05 &&
        Math.abs(longitude - context.longitude) <= 0.05 &&
        Math.abs(altitudeM - context.altitudeM) <= 500
      if (sameSite && currentLabel.length > 0) label = currentLabel
    } else if (currentLabel.length > 0) {
      label = currentLabel
    }
    const observer: SatelliteTransitSavedObserver = {
      planet: 'Earth',
      latitude: latitude,
      longitude: longitude,
      altitudeM: altitudeM
    }
    if (label.length > 0) observer.label = label
    return observer
  }

  toggleEventInCalendar(item: SatelliteTransitItem): void {
    if (!this.hooks.isEarthObserver()) {
      this.store.savedMessage = this.isZh() ? '卫星凌掩需要以地球为观测点。' : 'Satellite transits require an Earth observer.'
      this.hooks.publishAstroPanelState()
      return
    }
    if (this.eventInCalendar(item)) {
      this.removeEventFromCalendar(item)
    } else {
      this.importEventToCalendar(item)
    }
  }

  private importEventToCalendar(item: SatelliteTransitItem): void {
    const event = occultationEventFromSatelliteTransit(item, this.lang())
    const entry = buildSatelliteTransitSingleEntry(item, this.singleEventObserver(item),
      event.title, Date.now(), this.store.radiusKm)
    if (entry === undefined) {
      this.store.savedMessage = this.isZh() ? '无法导入该事件：缺少有效时刻。' : 'Cannot import event: invalid epoch.'
      this.hooks.publishAstroPanelState()
      return
    }
    this.savedStore.applyEventCalendarState(item, true, entry)
    this.store.savedMessage = this.isZh()
      ? `已导入本条到天象日历：${event.title}`
      : `Imported event to calendar: ${event.title}`
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
  }

  private removeEventFromCalendar(item: SatelliteTransitItem): void {
    this.savedStore.applyEventCalendarState(item, false)
    this.store.savedMessage = this.isZh() ? '已从天象日历移除本条' : 'Removed this event from calendar'
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
  }

  private resolveNewConditionId(fingerprint: string): string {
    const base = 'cond-' + this.fingerprintHash(fingerprint)
    let candidate = base
    let suffix = 1
    while (this.savedStore.entryById(candidate) !== undefined) {
      candidate = `${base}-${suffix}`
      suffix += 1
    }
    return candidate
  }

  setSavedEntryInCalendar(entryId: string, enabled: boolean): void {
    const entry = this.savedStore.entryById(entryId)
    if (entry === undefined) return
    if (isSatelliteTransitSingleEventEntry(entry) && entry.result.items.length > 0) {
      const item = entry.result.items[0]
      if (enabled) {
        const copy = cloneSatelliteTransitSavedEntry(entry)
        copy.includeInCalendar = true
        copy.updatedAt = Date.now()
        this.savedStore.applyEventCalendarState(item, true, copy)
      } else {
        this.savedStore.setEntryIncludeInCalendar(entryId, false)
        this.savedStore.hideEvent(item)
      }
      this.store.savedMessage = enabled
        ? (this.isZh() ? '已重新导入天象日历' : 'Re-imported into calendar')
        : (this.isZh() ? '已从天象日历移除该事件' : 'Removed event from calendar')
      this.hooks.publishAstroPanelState()
      this.notifySavedChanged()
      return
    }
    if (!this.savedStore.setEntryIncludeInCalendar(entryId, enabled)) return
    this.store.savedMessage = enabled
      ? (this.isZh() ? '已重新导入天象日历' : 'Re-imported into calendar')
      : (this.isZh() ? '已从天象日历移除该条件结果' : 'Removed condition results from calendar')
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
  }

  setSavedEntryAutoUpdate(entryId: string, enabled: boolean): void {
    const target = this.savedStore.entryById(entryId)
    if (target === undefined || isSatelliteTransitSingleEventEntry(target)) return
    if (!this.savedStore.setEntryAutoUpdate(entryId, enabled)) return
    this.store.savedMessage = enabled
      ? (this.isZh() ? '已开启星历更新自动重算' : 'Auto recompute on ephemeris updates enabled')
      : (this.isZh() ? '已关闭该条件的自动重算' : 'Auto recompute disabled for this condition')
    this.hooks.publishAstroPanelState()
    if (enabled) this.enqueueSavedRecompute(entryId, true)
    this.notifySavedChanged()
  }

  removeSavedEntry(entryId: string): void {
    const entry = this.savedStore.entryById(entryId)
    if (entry === undefined) return
    if (isSatelliteTransitSingleEventEntry(entry) && entry.result.items.length > 0) {
      this.savedStore.applyEventCalendarState(entry.result.items[0], false)
      this.store.savedMessage = this.isZh() ? '已移除该事件并删除单条导入' : 'Removed event and deleted single import'
      this.hooks.publishAstroPanelState()
      this.notifySavedChanged()
      return
    }
    if (!this.savedStore.removeEntry(entryId)) return
    this.store.savedMessage = this.isZh() ? '已删除保存的凌掩条件' : 'Saved transit condition removed'
    this.hooks.publishAstroPanelState()
    this.notifySavedChanged()
  }

  handleCatalogUpdated(): void {
    const snapshot = this.savedStore.entries.slice()
    let changed = false
    for (let i = 0; i < snapshot.length; i++) {
      const entry = snapshot[i]
      if (entry.id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || entry.autoSync === true) continue
      if (isSatelliteTransitSingleEventEntry(entry)) continue
      if (entry.autoUpdate === true) {
        if (entry.result.stale !== true) {
          const copy = cloneSatelliteTransitSavedEntry(entry)
          copy.result.stale = true
          this.savedStore.upsertEntry(copy)
          changed = true
        }
        this.enqueueSavedRecompute(entry.id, true)
      } else if (entry.result.stale !== true) {
        const copy = cloneSatelliteTransitSavedEntry(entry)
        copy.result.stale = true
        this.savedStore.upsertEntry(copy)
        changed = true
      }
    }
    if (this.savedStore.autoSyncEnabled) this.scheduleAutoSync('catalog', 800)
    if (changed) {
      this.hooks.publishAstroPanelState()
      this.notifySavedChanged()
    }
  }

  recomputeSavedEntry(entryId: string): void {
    this.enqueueSavedRecompute(entryId, false)
  }

  private enqueueSavedRecompute(entryId: string, autoTriggered: boolean): void {
    if (this.disposed) return
    if (this.store.savedBusyId === entryId) return
    for (let i = 0; i < this.savedRecomputeQueue.length; i++) {
      if (this.savedRecomputeQueue[i].entryId === entryId) {
        if (!autoTriggered) this.savedRecomputeQueue[i].autoTriggered = false
        return
      }
    }
    const target = this.savedStore.entryById(entryId)
    if (target === undefined || isSatelliteTransitSingleEventEntry(target)) return
    const task: SatelliteSavedRecomputeTask = { entryId: entryId, autoTriggered: autoTriggered }
    this.savedRecomputeQueue.push(task)
    this.startNextSavedRecompute()
  }

  private startNextSavedRecompute(): void {
    if (this.disposed || this.store.savedBusyId.length > 0) return
    if (this.savedRecomputeQueue.length === 0) return
    const next = this.savedRecomputeQueue.shift()
    if (next === undefined) return
    this.beginSavedRecompute(next.entryId, next.autoTriggered)
  }

  private beginSavedRecompute(entryId: string, autoTriggered: boolean): void {
    const port = this.port
    const entry = this.savedStore.entryById(entryId)
    if (port === null || entry === undefined) {
      this.startNextSavedRecompute()
      return
    }
    if (isSatelliteTransitSingleEventEntry(entry)) {
      this.startNextSavedRecompute()
      return
    }
    const condition = entry.condition
    const rolling = entry.autoSync === true || entry.windowMode === 'rolling' ||
      entryId === SATELLITE_TRANSIT_AUTO_ENTRY_ID
    const window = satelliteTransitSavedRecomputeWindow(
      rolling, autoTriggered, currentSystemJD(), condition.fromJd, condition.toJd, condition.days)
    const fromJd = window.fromJd
    const days = window.days
    const toJd = window.toJd
    const request: SatelliteTransitScanRequest = {
      latitude: condition.observer.latitude,
      longitude: condition.observer.longitude,
      altitudeM: condition.observer.altitudeM,
      label: (condition.observer.label ?? '').trim(),
      satellites: condition.satellites.slice(),
      targets: condition.targets.slice(),
      customIds: condition.customIds,
      radiusKm: condition.radiusKm,
      days: days,
      minAltitudeDeg: condition.minAltitudeDeg,
      localVisibleOnly: condition.localVisibleOnly,
      observerPlanet: condition.observer.planet
    }
    if (request.satellites.length === 0) request.satellites = ['48274', '25544']
    if (request.targets.length === 0) request.targets = ['sun', 'moon']
    const payload = this.payloadFromRequest(request, fromJd, toJd)
    const requestId = ++this.savedRecomputeSequence
    this.store.savedBusyId = entryId
    this.store.savedMessage = this.isZh() ? `正在重新计算「${entry.name}」…` : `Recomputing "${entry.name}"...`
    this.hooks.publishAstroPanelState()
    this.beginForeground(WORKER_FG_SAVED_RECOMPUTE)
    port.requestLongRunning('getSatelliteTransits', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (this.disposed || requestId !== this.savedRecomputeSequence) return
      const current = this.savedStore.entryById(entryId)
      if (current === undefined) {
        this.endForeground(WORKER_FG_SAVED_RECOMPUTE)
        this.store.savedBusyId = ''
        this.startNextSavedRecompute()
        return
      }
      const raw = r as Object as SatelliteTransitListResponse
      if (raw.ok !== true || !Array.isArray(raw.events)) {
        const message = typeof raw.error === 'string' && raw.error.length > 0 ? raw.error : '重新计算失败'
        this.recordSavedRecomputeFailure(current, message)
        this.endForeground(WORKER_FG_SAVED_RECOMPUTE)
        this.store.savedBusyId = ''
        this.store.savedMessage = this.isZh() ? `重新计算失败：${message}` : `Recompute failed: ${message}`
        this.hooks.publishAstroPanelState()
        this.startNextSavedRecompute()
        return
      }
      const items = this.enrichScanItems(raw, payload)
      const meta = this.buildScanMeta(request, payload, raw)
      const updatedCondition = this.conditionFromMeta(meta)
      updatedCondition.observer = current.condition.observer
      updatedCondition.localVisibleOnly = current.condition.localVisibleOnly
      updatedCondition.fromJd = fromJd
      updatedCondition.toJd = toJd
      updatedCondition.days = days
      const updated = this.buildSavedEntry(
        current.id,
        current.name,
        current.includeInCalendar,
        current.autoSync === true,
        rolling ? 'rolling' : 'fixed',
        current.autoUpdate === true,
        updatedCondition,
        items,
        meta,
        Date.now(),
        items
      )
      this.savedStore.upsertEntry(updated)
      this.store.savedMessage = this.isZh()
        ? `已重新计算「${updated.name}」：${updated.result.eventCount} 场事件`
        : `Recomputed "${updated.name}": ${updated.result.eventCount} event(s)`
      if (updated.id === SATELLITE_TRANSIT_AUTO_ENTRY_ID) {
        this.store.autoSyncLastSuccessAt = updated.result.lastSuccessAt !== undefined ? updated.result.lastSuccessAt : Date.now()
        this.store.autoSyncLastError = ''
      }
      this.endForeground(WORKER_FG_SAVED_RECOMPUTE)
      this.store.savedBusyId = ''
      this.hooks.publishAstroPanelState()
      this.notifySavedChanged()
      this.startNextSavedRecompute()
    }, (failure: StellariumBridgeResponse) => {
      if (this.disposed || requestId !== this.savedRecomputeSequence) return
      const current = this.savedStore.entryById(entryId)
      const message = typeof failure.error === 'string' && failure.error.length > 0 ? failure.error : '重新计算超时'
      if (current !== undefined) this.recordSavedRecomputeFailure(current, message)
      this.endForeground(WORKER_FG_SAVED_RECOMPUTE)
      this.store.savedBusyId = ''
      this.store.savedMessage = this.isZh() ? `重新计算失败：${message}` : `Recompute failed: ${message}`
      this.hooks.publishAstroPanelState()
      this.startNextSavedRecompute()
    }, (_progress: StellariumBridgeResponse) => {}, 300, () => this.disposed || requestId !== this.savedRecomputeSequence)
  }

  private recordSavedRecomputeFailure(entry: SatelliteTransitSavedEntry, message: string): void {
    const copy = cloneSatelliteTransitSavedEntry(entry)
    copy.result.lastAttemptError = message
    this.savedStore.upsertEntry(copy)
  }

  // ---- Existing settings/local recompute/jump behavior ----

  setLocalVisibleOnly(enabled: boolean): void {
    if (this.store.localVisibleOnly === enabled) return
    this.store.localVisibleOnly = enabled
    const visible = this.store.filtered()
    let stillThere = false
    for (let i = 0; i < visible.length; i++) {
      if (visible[i].id === this.store.selectedId) { stillThere = true; break }
    }
    if (!stillThere) {
      this.store.selectedId = visible.length > 0 ? (visible[0].id ?? '') : ''
      this.store.localResult = undefined
      this.store.localError = ''
    }
    if (visible.length === 0) this.ui.extraDetailOpen = false
    this.saveSettings()
    this.hooks.publishAstroPanelState()
  }

  applySearchOptions(satellites: Array<string>, targets: Array<string>, customIds: string,
    radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean): void {
    this.store.selectedSats = satellites.slice()
    this.store.targets = targets.slice()
    this.store.customIds = customIds
    this.store.radiusKm = Number.isFinite(radiusKm) ? Math.max(0, Math.min(2000, radiusKm)) : 50
    this.store.days = Number.isFinite(days) ? Math.max(0.25, Math.min(15, days)) : 15
    this.store.minAltitudeDeg = Number.isFinite(minAltitudeDeg) ? Math.max(0, Math.min(90, minAltitudeDeg)) : 0
    this.store.localVisibleOnly = localVisibleOnly
    this.ui.optionsOpen = false
    this.ui.extraDetailOpen = false
    this.saveSettings()
    this.load()
  }

  settingsJson(): string {
    return JSON.stringify({
      selectedSats: this.store.selectedSats,
      targets: this.store.targets,
      customIds: this.store.customIds,
      radiusKm: this.store.radiusKm,
      days: this.store.days,
      minAltitudeDeg: this.store.minAltitudeDeg,
      localVisibleOnly: this.store.localVisibleOnly
    })
  }

  // 从 Preferences JSON 恢复已应用的空间站凌掩界面设置；损坏数据回退默认值。
  restoreSettingsJson(json: string): void {
    if (json.trim().length === 0) return
    const before = this.settingsJson()
    try {
      const raw = JSON.parse(json) as Record<string, Object>
      const rawSats = raw['selectedSats']
      if (Array.isArray(rawSats)) {
        const sats: Array<string> = []
        const src = rawSats as Array<Object>
        for (let i = 0; i < src.length; i++) {
          if (typeof src[i] === 'string') {
            const clean = String(src[i]).trim()
            if (clean.length > 0 && !sats.includes(clean)) sats.push(clean)
          }
        }
        if (sats.length > 0) this.store.selectedSats = sats
      }
      const rawTargets = raw['targets']
      if (Array.isArray(rawTargets)) {
        const allowed = ['sun', 'moon', 'mercury', 'venus', 'mars', 'jupiter', 'saturn']
        const targets: Array<string> = []
        const src = rawTargets as Array<Object>
        for (let i = 0; i < src.length; i++) {
          if (typeof src[i] === 'string') {
            const clean = String(src[i]).trim().toLowerCase()
            if (allowed.includes(clean) && !targets.includes(clean)) targets.push(clean)
          }
        }
        if (targets.length > 0) this.store.targets = targets
      }
      if (typeof raw['customIds'] === 'string') this.store.customIds = String(raw['customIds'])
      const radius = Number(raw['radiusKm'])
      if (Number.isFinite(radius)) this.store.radiusKm = Math.max(0, Math.min(2000, radius))
      const days = Number(raw['days'])
      if (Number.isFinite(days)) this.store.days = Math.max(0.25, Math.min(15, days))
      const minAlt = Number(raw['minAltitudeDeg'])
      if (Number.isFinite(minAlt)) this.store.minAltitudeDeg = Math.max(0, Math.min(90, minAlt))
      if (typeof raw['localVisibleOnly'] === 'boolean') this.store.localVisibleOnly = raw['localVisibleOnly'] === true
      const changed = this.settingsJson() !== before
      this.hooks.publishAstroPanelState()
      // 启动早期如果面板已经按默认设置发起过扫描，恢复设置后需要以保存参数重扫。
      if (changed && (this.store.loaded || this.store.loading)) this.load()
    } catch (_) {
      // 保存内容损坏时保持默认设置。
    }
  }

  saveSettings(): void {
    this.hooks.persistSatelliteTransitSettings(this.settingsJson())
  }

  private targetKey(item: SatelliteTransitItem): string {
    const target = (item.target ?? item.subtype ?? '').trim().toLowerCase()
    if (target === 'moon' || target === 'lunar') return 'moon'
    if (target === 'sun' || target === 'solar') return 'sun'
    if (target === 'mercury' || target === 'venus' || target === 'mars' ||
      target === 'jupiter' || target === 'saturn') return target
    const kind = item.kind ?? ''
    if (kind.indexOf('lunar') >= 0) return 'moon'
    if (kind.indexOf('planet') >= 0) {
      return satelliteTransitKindForItem(item) === 'satellite-planet-transit'
        ? (target.length > 0 ? target : 'planet') : 'sun'
    }
    return 'sun'
  }

  private selectedItem(): SatelliteTransitItem | undefined {
    const list = this.store.filtered()
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.store.selectedId) return list[i]
    }
    return list.length > 0 ? list[0] : undefined
  }

  computeLocalForSelected(): void {
    const port = this.port
    if (port === null) return
    const item = this.selectedItem()
    if (item === undefined) return
    const itemId = item.id ?? ''
    const context = this.hooks.currentContext()
    const payload: SatelliteLocalQueryPayload = {
      satelliteId: item.satelliteId ?? item.occulter ?? '',
      target: this.targetKey(item),
      jd: satelliteTransitExactJd(item),
      latitude: context.latitude,
      longitude: context.longitude,
      altKm: Math.max(0, context.altitudeM) / 1000
    }
    const requestId = ++this.localSequence
    this.store.localLoading = true
    this.store.localError = ''
    this.store.localResult = undefined
    this.store.selectedId = itemId
    this.hooks.publishAstroPanelState()
    this.beginForeground(WORKER_FG_LOCAL)
    port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
      this.endForeground(WORKER_FG_LOCAL)
      this.store.localLoading = false
      const raw = r as Object as SatelliteTransitLocalResult
      if (raw.ok === true) {
        this.store.localResult = raw
        this.store.localError = ''
      } else {
        this.store.localError = typeof r.error === 'string' ? r.error : '卫星本地重算失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
      this.endForeground(WORKER_FG_LOCAL)
      this.store.localLoading = false
      this.store.localError = typeof failure.error === 'string' ? failure.error : '卫星本地重算超时'
      this.hooks.publishAstroPanelState()
    }, (_progress: StellariumBridgeResponse) => {}, 240, () => requestId !== this.localSequence)
  }

  private applyFreshLocalToItem(item: SatelliteTransitItem, raw: SatelliteTransitLocalResult,
    latitude: number, longitude: number, altitudeM: number): void {
    if (typeof raw.maxJd === 'number' && Number.isFinite(raw.maxJd) && raw.maxJd > 0) {
      item.maxJd = raw.maxJd
      // raw.maxJd is the exact transit epoch at the recompute site (current
      // observer or corridor best point), so jump and geometry share one site.
      item.bestJd = raw.maxJd
    }
    item.local = raw
    const site: SatelliteTransitLocalSite = { latitude: latitude, longitude: longitude, altKm: altitudeM / 1000 }
    item.localSite = site
    item.observerAltitudeM = altitudeM
    if (typeof raw.localVisible === 'boolean') item.localVisible = raw.localVisible
    if (typeof raw.durationSec === 'number') item.durationSec = raw.durationSec
    if (typeof raw.separationDeg === 'number') item.separationDeg = raw.separationDeg
    if (typeof raw.transitRadiusDeg === 'number') item.transitRadiusDeg = raw.transitRadiusDeg
    if (typeof raw.targetAltitudeDeg === 'number') item.targetAltitudeDeg = raw.targetAltitudeDeg
    if (typeof raw.targetAzimuthDeg === 'number') item.targetAzimuthDeg = raw.targetAzimuthDeg
    if (typeof raw.sunAltitudeDeg === 'number') item.sunAltitudeDeg = raw.sunAltitudeDeg
    if (typeof raw.satelliteAltitudeDeg === 'number') item.satelliteAltitudeDeg = raw.satelliteAltitudeDeg
    if (typeof raw.satelliteAzimuthDeg === 'number') item.satelliteAzimuthDeg = raw.satelliteAzimuthDeg
    if (typeof raw.satelliteRangeKm === 'number') item.satelliteRangeKm = raw.satelliteRangeKm
    if (typeof raw.skyOffsetPositionAngleDeg === 'number') {
      item.skyOffsetPositionAngleDeg = raw.skyOffsetPositionAngleDeg
    }
    if (typeof raw.skyTrackPositionAngleDeg === 'number') {
      item.skyTrackPositionAngleDeg = raw.skyTrackPositionAngleDeg
    }
    if (typeof raw.skyDirectionSource === 'string') item.skyDirectionSource = raw.skyDirectionSource
    if (typeof raw.satelliteAngularDiameterArcsec === 'number') {
      item.angularDiameterArcsec = raw.satelliteAngularDiameterArcsec
    }
    if (typeof raw.targetAngularDiameterArcsec === 'number') {
      item.targetAngularDiameterArcsec = raw.targetAngularDiameterArcsec
    }
    if (typeof raw.propagationSource === 'string') item.propagationSource = raw.propagationSource
    if (typeof raw.oemAvailable === 'boolean') item.oemAvailable = raw.oemAvailable
    if (typeof raw.oemActive === 'boolean') item.oemActive = raw.oemActive
    if (typeof raw.oemSource === 'string') item.oemSource = raw.oemSource
    if (typeof raw.oemOriginator === 'string') item.oemOriginator = raw.oemOriginator
    if (typeof raw.oemFrame === 'string') item.oemFrame = raw.oemFrame
    if (typeof raw.oemTimeSystem === 'string') item.oemTimeSystem = raw.oemTimeSystem
    if (typeof raw.oemValidFromUtc === 'string') item.oemValidFromUtc = raw.oemValidFromUtc
    if (typeof raw.oemValidUntilUtc === 'string') item.oemValidUntilUtc = raw.oemValidUntilUtc
    if (typeof raw.oemPoints === 'number') item.oemPoints = raw.oemPoints
    if (typeof raw.oemSegments === 'number') item.oemSegments = raw.oemSegments
    if (typeof raw.oemUserImported === 'boolean') item.oemUserImported = raw.oemUserImported
    if (typeof raw.oemCatalogEpoch === 'number') item.oemCatalogEpoch = raw.oemCatalogEpoch
    if (typeof raw.confidence === 'string') item.confidence = raw.confidence
    if (typeof raw.tleAgeDays === 'number') item.tleAgeDays = raw.tleAgeDays
    if (typeof raw.eventId === 'string' && raw.eventId.length > 0 && (item.id ?? '').length === 0) {
      item.id = raw.eventId
    }
  }

  private executeJumpRequest(item: SatelliteTransitItem, localOnly: boolean, context: SatelliteTransitContext,
    lang: string): void {
    const request = occultationViewFromSatellite(item, localOnly, context.latitude, context.longitude,
      lang, context.altitudeM)
    if (request === undefined) return
    // Unified entry with map "simulate local observation": shared time transition + satellite trajectory.
    this.hooks.executeOccultationView(request)
  }

  jumpToItem(item: SatelliteTransitItem, localOnly: boolean): void {
    const context = this.hooks.currentContext()
    const lang = this.lang()
    const port = this.port
    const working = cloneSatelliteTransitItem(item)
    const best = working.bestPoint
    const bestValid = !localOnly && best !== undefined &&
      typeof best.latitude === 'number' && Number.isFinite(best.latitude) &&
      typeof best.longitude === 'number' && Number.isFinite(best.longitude) &&
      best.latitude >= -90 && best.latitude <= 90 && best.longitude >= -180 && best.longitude <= 180
    let targetLat = context.latitude
    let targetLon = context.longitude
    if (bestValid && best !== undefined && typeof best.latitude === 'number' &&
      typeof best.longitude === 'number') {
      targetLat = best.latitude
      targetLon = best.longitude
    }
    const itemAlt = working.observerAltitudeM
    const scanAlt = this.lastScanMeta !== undefined ? this.lastScanMeta.altitudeM : 0
    const altitudeM = typeof itemAlt === 'number' && Number.isFinite(itemAlt) && itemAlt > 0
      ? Math.max(0, itemAlt)
      : (scanAlt > 0 ? scanAlt : Math.max(0, context.altitudeM))
    const eventJd = satelliteTransitExactJd(working)
    const satelliteId = (working.satelliteId ?? working.occulter ?? '').trim()
    if (port === null || satelliteId.length === 0 || !Number.isFinite(eventJd) || eventJd <= 0) {
      this.executeJumpRequest(working, localOnly, context, lang)
      return
    }
    const payload: SatelliteLocalQueryPayload = {
      satelliteId: satelliteId,
      target: this.targetKey(working),
      jd: eventJd,
      latitude: targetLat,
      longitude: targetLon,
      altKm: altitudeM / 1000
    }
    const requestId = ++this.jumpSequence
    this.beginForeground(WORKER_FG_JUMP)
    port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.jumpSequence) return
      this.endForeground(WORKER_FG_JUMP)
      const raw = r as Object as SatelliteTransitLocalResult
      if (raw.ok === true) {
        // Recompute with the latest live OEM/TLE for the exact target site so the
        // jump epoch, site, altitude and propagation source always match.
        this.applyFreshLocalToItem(working, raw, targetLat, targetLon, altitudeM)
      }
      this.executeJumpRequest(working, localOnly, context, lang)
    }, (_failure: StellariumBridgeResponse) => {
      if (requestId !== this.jumpSequence) return
      this.endForeground(WORKER_FG_JUMP)
      this.executeJumpRequest(working, localOnly, context, lang)
    }, (_progress: StellariumBridgeResponse) => {}, 240, () => requestId !== this.jumpSequence)
  }

  // Calendar / saved-condition view: move to the saved site and recompute the exact
  // local transit epoch with the latest live OEM/TLE before entering the unified preview.
  jumpToSavedTransit(eventId: string, preferredConditionId: string = ''): boolean {
    const match = findSavedTransitMatch(this.savedStore.entries, eventId, preferredConditionId)
    if (match === undefined) {
      this.flash(this.isZh() ? '保存的凌掩结果已不存在，请重新保存条件。' : 'Saved transit result no longer exists; save the condition again.')
      return false
    }
    const entry = match.entry
    const working = cloneSatelliteTransitItem(match.item)
    const observer = entry.condition.observer
    const siteLabel = (observer.label ?? '').trim().length > 0
      ? (observer.label ?? '').trim()
      : (this.isZh() ? '保存地点' : 'Saved site')
    const site: OccultationSatelliteViewSite = {
      latitude: observer.latitude,
      longitude: observer.longitude,
      altitudeM: observer.altitudeM,
      placeLabel: siteLabel
    }
    const lang = this.lang()
    const port = this.port
    const satelliteId = (working.satelliteId ?? working.occulter ?? '').trim()
    const eventJd = satelliteTransitExactJd(working)
    const executeSnapshot = (): void => {
      const request = occultationViewForSavedTransit(working, site, lang, 0, siteLabel)
      if (request !== undefined) this.hooks.executeOccultationView(request)
    }
    if (port === null || satelliteId.length === 0 || !Number.isFinite(eventJd) || eventJd <= 0) {
      executeSnapshot()
      return true
    }
    const payload: SatelliteLocalQueryPayload = {
      satelliteId: satelliteId,
      target: this.targetKey(working),
      jd: eventJd,
      latitude: observer.latitude,
      longitude: observer.longitude,
      altKm: observer.altitudeM / 1000
    }
    const requestId = ++this.savedViewSequence
    this.beginForeground(WORKER_FG_SAVED_VIEW)
    port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.savedViewSequence) return
      this.endForeground(WORKER_FG_SAVED_VIEW)
      const raw = r as Object as SatelliteTransitLocalResult
      if (raw.ok === true) {
        this.applyFreshLocalToItem(working, raw, observer.latitude, observer.longitude, observer.altitudeM)
        const request = occultationViewForSavedTransit(working, site, lang, 0, siteLabel)
        if (request !== undefined) {
          this.hooks.executeOccultationView(request)
          return
        }
      }
      this.flash(this.isZh() ? '最新星历本地重算失败，正在按保存快照查看。' : 'Live ephemeris recompute failed; viewing the saved snapshot.')
      executeSnapshot()
    }, (_failure: StellariumBridgeResponse) => {
      if (requestId !== this.savedViewSequence) return
      this.endForeground(WORKER_FG_SAVED_VIEW)
      this.flash(this.isZh() ? '最新星历本地重算超时，正在按保存快照查看。' : 'Live ephemeris recompute timed out; viewing the saved snapshot.')
      executeSnapshot()
    }, (_progress: StellariumBridgeResponse) => {}, 240, () => requestId !== this.savedViewSequence)
    return true
  }

  selectEvent(eventId: string): void {
    this.store.selectedId = eventId
    this.store.localResult = undefined
    this.store.localError = ''
    this.hooks.publishAstroPanelState()
  }

  private mapIds(): Array<string> {
    const ids: Array<string> = []
    const filter = this.ui.mapFilter
    const selected = this.store.selectedId
    const list = this.store.filtered()
    for (let i = 0; i < list.length; i++) {
      const item = list[i]
      const id = item.id ?? ''
      if (id.length === 0) continue
      const kind = item.kind ?? ''
      if (filter === 'selected' && id !== selected) continue
      if (filter === 'solar' && kind !== 'satellite-solar-transit') continue
      if (filter === 'lunar' && kind !== 'satellite-lunar-transit') continue
      if (filter === 'planet' && kind !== 'satellite-planet-transit') continue
      if (filter === 'asteroid') continue
      ids.push(id)
    }
    return ids
  }

  cycleEvent(direction: number): void {
    const list = this.mapIds()
    if (list.length === 0) return
    let index = 0
    for (let i = 0; i < list.length; i++) {
      if (list[i] === this.store.selectedId) { index = i; break }
    }
    const next = (index + (direction >= 0 ? 1 : -1) + list.length) % list.length
    this.selectEvent(list[next])
  }

  openDetail(eventId: string): void {
    const cleanId = eventId.trim()
    let targetId = cleanId
    if (targetId.length === 0) {
      targetId = this.store.selectedId
      if (targetId.length === 0) {
        const list = this.store.filtered()
        targetId = list.length > 0 ? (list[0].id ?? '') : ''
      }
    }
    this.store.selectedId = targetId
    this.store.localResult = undefined
    this.store.localError = ''
    this.ui.extraDetailOpen = true
    this.ui.optionsOpen = false
    this.hooks.scrollAstroPanelToTop()
    this.hooks.publishAstroPanelState()
  }

  closeDetail(): void {
    if (!this.ui.extraDetailOpen) return
    this.ui.extraDetailOpen = false
    this.hooks.scrollAstroPanelToTop()
    this.hooks.publishAstroPanelState()
  }

  openOptions(): void {
    if (this.ui.optionsOpen) return
    this.ui.extraDetailOpen = false
    this.ui.optionsOpen = true
    this.hooks.publishAstroPanelState()
  }

  closeOptions(): void {
    if (!this.ui.optionsOpen) return
    this.ui.optionsOpen = false
    this.hooks.publishAstroPanelState()
  }

  setMapFilter(filter: string): void {
    const clean = filter.trim().toLowerCase()
    if (clean !== 'all' && clean !== 'solar' && clean !== 'lunar' && clean !== 'asteroid' && clean !== 'planet' && clean !== 'selected') return
    this.ui.mapFilter = clean
    this.hooks.publishAstroPanelState()
  }

  toggleMapLayer(layer: string): void {
    const clean = layer.trim().toLowerCase()
    if (clean === 'centerline' || clean === 'centerlines') {
      this.ui.mapLayerCenterlines = !this.ui.mapLayerCenterlines
    } else if (clean === 'bounds') {
      this.ui.mapLayerBounds = !this.ui.mapLayerBounds
    } else if (clean === 'uncertainty') {
      this.ui.mapLayerUncertainty = !this.ui.mapLayerUncertainty
    } else if (clean === 'daynight' || clean === 'day-night') {
      this.ui.mapLayerDayNight = !this.ui.mapLayerDayNight
    } else {
      return
    }
    this.hooks.publishAstroPanelState()
  }

  probeLocalAt(latitude: number, longitude: number, itemOverride?: SatelliteTransitItem): Promise<OccultationGenericProbe | undefined> {
    return new Promise<OccultationGenericProbe | undefined>((resolve) => {
      const port = this.port
      if (port === null) { resolve(undefined); return }
      const item = itemOverride !== undefined ? itemOverride : this.selectedItem()
      if (item === undefined) { resolve(undefined); return }
      const lang = this.lang()
      const event = occultationEventFromSatelliteTransit(item, lang)
      const context = this.hooks.currentContext()
      const payload: SatelliteLocalQueryPayload = {
        satelliteId: item.satelliteId ?? item.occulter ?? '',
        target: this.targetKey(item),
        jd: satelliteTransitExactJd(item),
        latitude: latitude,
        longitude: longitude,
        altKm: Math.max(0, context.altitudeM) / 1000
      }
      const probeOwner = WORKER_FG_PROBE_PREFIX + (++this.probeSequence).toString()
      this.activeProbeOwners.push(probeOwner)
      this.beginForeground(probeOwner)
      port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
        this.endProbeOwner(probeOwner)
        const raw = r as Object as SatelliteTransitLocalResult
        if (raw.ok !== true) { resolve(undefined); return }
        const contacts = raw.geometricTransit === true
          ? occultationContactsForSatellite(raw.maxJd, raw.localVisible === true)
          : []
        resolve({
          title: event.title,
          lines: satelliteLocalLines(raw, lang),
          visible: raw.localVisible === true,
          eventId: item.id,
          kind: event.kind,
          contacts: contacts,
          eventContacts: event.contacts,
          eventKind: event.kind,
          eventSubtype: event.subtype,
          siteKey: event.kind + '|' + (item.id ?? '')
        })
      }, () => { this.endProbeOwner(probeOwner); resolve(undefined) }, (_progress: StellariumBridgeResponse) => {}, 240)
    })
  }
}
