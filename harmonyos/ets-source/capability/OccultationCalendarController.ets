// 掩星预报导入天象日历与自动月掩亮星控制器。
// 依赖 CommandPort、OccultationCalendarStore 与最小 host hooks；不 import ArkUI/@ohos/getUIContext，
// 自持定时器/请求序号/取消，不接收完整 AstroStore。
import {
  StellariumBridgeResponse,
  LocalOccultationPredictResponse,
  OccultationForecastItem
} from '../pages/StellariumTypes'
import {
  OccultationCalendarCondition,
  OccultationCalendarEntry,
  OccultationCalendarObserver,
  OccultationCalendarResult,
  OccultationCalendarSnapshot
} from '../common/types/OccultationCalendarTypes'
import { CommandPort } from '../bridge/CommandPort'
import { OccultationCalendarStore } from '../state/OccultationCalendarStore'
import {
  OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS,
  OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID,
  OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG,
  OCCULTATION_CALENDAR_MAX_ITEMS,
  OCCULTATION_CALENDAR_SCHEMA_VERSION,
  buildAutoLunarCondition,
  buildOccultationCalendarSingleEntry,
  cloneOccultationCalendarEntry,
  defaultOccultationCalendarName,
  findSavedOccultationMatch,
  isOccultationSingleEventEntry,
  normalizeOccultationCalendarCondition,
  normalizeOccultationCalendarObserver,
  normalizeOccultationCalendarResult,
  occultationConditionFingerprint,
  occultationConditionHash,
  occultationEventIncludedInCalendar,
  occultationItemExactJd,
  occultationResultId,
  occultationSourceInfoFromResult
} from '../common/derive/occultationCalendar'
import { OccultationEventSource } from '../common/derive/occultationEvents'
import {
  OccultationViewRequest,
  occultationViewFromForecast
} from '../common/derive/occultationView'
import {
  normalizeOccultationForecastSourceInfo,
  occultationEventSourceFromInfo,
  occultationForecastTitle,
  occultationResultText
} from '../common/derive/occultationResultView'
import { currentSystemJD } from '../common/derive/astro'
import { AstroWorkerCoordinator } from './AstroWorkerCoordinator'

export interface OccultationCalendarContext {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
  label?: string
}

export interface OccultationCalendarHostHooks {
  publishAstroPanelState(): void
  currentContext(): OccultationCalendarContext
  isEarthObserver(): boolean
  canAutoSync(): boolean
  isInteractivePredictBusy(): boolean
  isWorkerSlotBusy?: () => boolean
  currentLanguage(): string
  notifyCalendarChanged(): void
  flashMessage?: (text: string) => void
  executeOccultationView(request: OccultationViewRequest): void
  workerCoordinator?: AstroWorkerCoordinator
}

const WORKER_BG_LUNAR_AUTO: string = 'occultation-lunar-auto'

interface LunarPredictPayload {
  kind: string
  occulter: string
  targetType: string
  latitude: number
  longitude: number
  altitudeM: number
  fromJd: number
  toJd: number
  magLimit: number
  minAltitudeDeg: number
  maxSunAltitudeDeg: number
  maxDistanceKm: number
  minDurationSec: number
  minDiameterKm: number
  minDropMag: number
  objectQuery: string
}

const AUTO_SYNC_DEBOUNCE_MS: number = 1000
const AUTO_SYNC_RETRY_MS: number = 60000
const AUTO_SYNC_FRESH_MAX_AGE_MS: number = 24 * 3600 * 1000

export class OccultationCalendarController {
  private port: CommandPort
  private store: OccultationCalendarStore
  private hooks: OccultationCalendarHostHooks
  private autoSyncTimer: number = 0
  private autoSyncGeneration: number = 0
  private autoSyncInFlight: boolean = false
  private autoSyncPending: boolean = false
  private autoSyncContextKey: string = ''
  private disposed: boolean = false

  constructor(port: CommandPort, store: OccultationCalendarStore, hooks: OccultationCalendarHostHooks) {
    this.port = port
    this.store = store
    this.hooks = hooks
    if (this.hooks.workerCoordinator !== undefined) {
      this.hooks.workerCoordinator.registerBackground(
        WORKER_BG_LUNAR_AUTO,
        (): void => { this.interruptAutoSync() },
        (): void => { this.resumeAutoSync() })
    }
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

  private language(): string {
    const value = this.hooks.currentLanguage()
    return value.length > 0 ? value : 'zh'
  }

  private isZh(): boolean {
    return this.language().toLowerCase().startsWith('zh')
  }

  private publish(): void {
    this.hooks.publishAstroPanelState()
  }

  private notify(): void {
    this.hooks.notifyCalendarChanged()
  }

  dispose(): void {
    this.disposed = true
    this.autoSyncGeneration += 1
    this.autoSyncInFlight = false
    this.autoSyncPending = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    this.store.autoSyncRunning = false
    this.endBackground(WORKER_BG_LUNAR_AUTO)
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

  private contextKey(): string {
    const context = this.hooks.currentContext()
    return context.latitude.toFixed(3) + '|' + context.longitude.toFixed(3) + '|' +
      Math.max(0, context.altitudeM).toFixed(0)
  }

  private observerFromContext(context: OccultationCalendarContext): OccultationCalendarObserver {
    const obs: OccultationCalendarObserver = {
      planet: 'Earth',
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: Math.max(0, context.altitudeM)
    }
    const label = context.label !== undefined ? context.label.trim() : ''
    if (label.length > 0) obs.label = label
    return obs
  }

  importSnapshot(snapshot: OccultationCalendarSnapshot, name?: string): OccultationCalendarEntry | undefined {
    const condition = normalizeOccultationCalendarCondition(snapshot.condition)
    const result = normalizeOccultationCalendarResult(snapshot.result)
    if (condition === undefined || result === undefined) {
      this.store.message = this.isZh() ? '掩星结果数据无效，无法导入天象日历。' : 'Invalid occultation result; cannot import.'
      this.publish()
      return undefined
    }
    const fingerprint = occultationConditionFingerprint(condition)
    let existing: OccultationCalendarEntry | undefined = undefined
    for (let i = 0; i < this.store.entries.length; i++) {
      const entry = this.store.entries[i]
      if (entry.id === OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID || entry.autoSync === true) continue
      if (isOccultationSingleEventEntry(entry)) continue
      if (entry.fingerprint === fingerprint) { existing = entry; break }
    }
    let id = existing !== undefined ? existing.id : 'manual-occ-' + occultationConditionHash(fingerprint)
    if (existing === undefined) {
      let suffix = 1
      while (this.store.entryById(id) !== undefined) {
        id = 'manual-occ-' + occultationConditionHash(fingerprint) + '-' + suffix.toString()
        suffix += 1
      }
    }
    const cleanName = name !== undefined && name.trim().length > 0
      ? name.trim()
      : (snapshot.name !== undefined && snapshot.name.trim().length > 0
        ? snapshot.name.trim()
        : (existing !== undefined ? existing.name : defaultOccultationCalendarName(condition, this.language())))
    const entry: OccultationCalendarEntry = {
      schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
      id: id,
      name: cleanName,
      includeInCalendar: existing !== undefined ? existing.includeInCalendar : true,
      autoSync: false,
      windowMode: 'fixed',
      condition: condition,
      result: result,
      fingerprint: fingerprint,
      updatedAt: Date.now()
    }
    this.store.upsertEntry(entry, result.items)
    this.store.message = this.isZh()
      ? (existing !== undefined
        ? `已更新并导入天象日历：${result.eventCount} 条掩星`
        : `已保存并导入天象日历：${result.eventCount} 条掩星`)
      : (existing !== undefined
        ? `Updated calendar import: ${result.eventCount} occultation(s)`
        : `Saved to calendar: ${result.eventCount} occultation(s)`)
    this.publish()
    this.notify()
    return entry
  }

  toggleSingleEvent(snapshot: OccultationCalendarSnapshot): void {
    const condition = normalizeOccultationCalendarCondition(snapshot.condition)
    const result = normalizeOccultationCalendarResult(snapshot.result)
    if (condition === undefined || result === undefined || result.items.length === 0) {
      this.store.message = this.isZh() ? '掩星事件数据无效，无法导入天象日历。' : 'Invalid occultation event; cannot import.'
      this.publish()
      return
    }
    const item = result.items[0]
    const title = occultationForecastTitle(item, this.language())
    if (occultationEventIncludedInCalendar(this.store.entries, this.store.hiddenEvents, item)) {
      this.store.applyEventCalendarState(item, false)
      this.store.message = this.isZh() ? '已从天象日历移除本条' : 'Removed this event from calendar'
      this.publish()
      this.notify()
      return
    }
    const cleanName = snapshot.name !== undefined && snapshot.name.trim().length > 0
      ? snapshot.name.trim() : title
    const entry = buildOccultationCalendarSingleEntry(item, condition, result, cleanName, Date.now())
    if (entry === undefined) {
      this.store.message = this.isZh() ? '无法导入该事件：缺少有效时刻。' : 'Cannot import event: invalid epoch.'
      this.publish()
      return
    }
    this.store.applyEventCalendarState(item, true, entry)
    this.store.message = this.isZh()
      ? `已导入本条到天象日历：${title}`
      : `Imported event to calendar: ${title}`
    this.publish()
    this.notify()
  }

  setEntryIncludeInCalendar(entryId: string, enabled: boolean): void {
    const entry = this.store.entryById(entryId)
    if (entry === undefined) return
    if (isOccultationSingleEventEntry(entry) && entry.result.items.length > 0) {
      const item = entry.result.items[0]
      if (enabled) {
        const copy = cloneOccultationCalendarEntry(entry)
        copy.includeInCalendar = true
        copy.updatedAt = Date.now()
        this.store.applyEventCalendarState(item, true, copy)
      } else {
        this.store.setEntryIncludeInCalendar(entryId, false)
        this.store.hideEvent(item)
      }
      this.store.message = enabled
        ? (this.isZh() ? '已重新导入天象日历' : 'Re-imported into calendar')
        : (this.isZh() ? '已从天象日历移除该事件' : 'Removed event from calendar')
      this.publish()
      this.notify()
      return
    }
    if (!this.store.setEntryIncludeInCalendar(entryId, enabled)) return
    this.store.message = enabled
      ? (this.isZh() ? '已重新导入天象日历' : 'Re-imported into calendar')
      : (this.isZh() ? '已从天象日历移除该掩星结果' : 'Removed occultation results from calendar')
    this.publish()
    this.notify()
  }

  removeEntry(entryId: string): void {
    const entry = this.store.entryById(entryId)
    if (entry === undefined) return
    if (isOccultationSingleEventEntry(entry) && entry.result.items.length > 0) {
      this.store.applyEventCalendarState(entry.result.items[0], false)
      this.store.message = this.isZh() ? '已移除该事件并删除单条导入' : 'Removed event and deleted single import'
      this.publish()
      this.notify()
      return
    }
    if (!this.store.removeEntry(entryId)) return
    this.store.message = this.isZh() ? '已删除保存的掩星预报条目' : 'Saved occultation forecast removed'
    this.publish()
    this.notify()
  }

  setAutoLunarEnabled(enabled: boolean): void {
    if (this.store.autoLunarEnabled === enabled) return
    this.store.setAutoLunarEnabled(enabled)
    this.autoSyncGeneration += 1
    this.autoSyncInFlight = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    this.autoSyncPending = false
    if (!enabled) {
      this.store.autoSyncRunning = false
      this.endBackground(WORKER_BG_LUNAR_AUTO)
    }
    this.store.message = enabled
      ? (this.isZh() ? '已开启月掩亮星（≤3 等）自动计算并导入天象日历'
        : 'Auto lunar bright-star (mag ≤ 3) calculation enabled')
      : (this.isZh() ? '已关闭月掩亮星自动同步（保留手动导入条目）'
        : 'Auto lunar occultation sync disabled; manual entries kept')
    this.publish()
    this.notify()
    if (enabled) this.scheduleAutoSync('enabled', 200)
  }

  onInteractivePredictBusyChanged(busy: boolean): void {
    if (busy) {
      this.interruptAutoSync()
      return
    }
    this.resumeAutoSync()
  }

  // 前台长任务开始时让后台自动月掩失效并停表（不发 cancel，避免取消前台新任务）；
  // 前台全部结束后由 coordinator 恢复按需调度。
  private interruptAutoSync(): void {
    this.endBackground(WORKER_BG_LUNAR_AUTO)
    this.autoSyncGeneration += 1
    this.autoSyncInFlight = false
    this.autoSyncPending = false
    if (this.autoSyncTimer !== 0) {
      clearTimeout(this.autoSyncTimer)
      this.autoSyncTimer = 0
    }
    if (this.store.autoSyncRunning) {
      this.store.autoSyncRunning = false
      this.publish()
    }
  }

  private resumeAutoSync(): void {
    if (this.disposed || this.isForegroundBusy()) return
    if (!this.store.autoLunarEnabled) return
    this.ensureAutoFresh('foreground-done')
  }

  private canAutoSyncNow(): boolean {
    if (this.disposed) return false
    if (!this.store.autoLunarEnabled) return false
    if (this.port === null) return false
    if (!this.hooks.isEarthObserver()) return false
    if (!this.hooks.canAutoSync()) return false
    if (this.hooks.isInteractivePredictBusy()) return false
    return true
  }

  private autoEntryNeedsRefresh(): boolean {
    const existing = this.store.autoEntry()
    if (existing === undefined) return true
    const context = this.hooks.currentContext()
    const observer = normalizeOccultationCalendarObserver(this.observerFromContext(context))
    if (observer === undefined) return true
    const savedObs = existing.condition.observer
    if (Math.abs(savedObs.latitude - observer.latitude) > 0.05 ||
      Math.abs(savedObs.longitude - observer.longitude) > 0.05 ||
      Math.abs(savedObs.altitudeM - observer.altitudeM) > 500) return true
    if (existing.condition.predictorKind !== 'lunar-occultation' ||
      existing.condition.occulter !== 'moon' ||
      existing.condition.targetType !== 'star' ||
      Math.abs(existing.condition.magLimit - OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG) > 0.001 ||
      existing.condition.days !== OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS) return true
    const nowJd = currentSystemJD()
    if (nowJd < existing.condition.fromJd - 0.01) return true
    if (nowJd - existing.condition.fromJd > 1.0) return true
    if (existing.condition.toJd - nowJd < OCCULTATION_CALENDAR_AUTO_LUNAR_DAYS - 1.0) return true
    if (existing.result.stale === true) return true
    if (existing.result.generatedAt <= 0) return true
    if (Date.now() - existing.result.generatedAt > AUTO_SYNC_FRESH_MAX_AGE_MS) return true
    return false
  }

  ensureAutoFresh(reason: string): void {
    if (this.disposed || !this.store.autoLunarEnabled) return
    if (!this.canAutoSyncNow()) return
    if (!this.autoEntryNeedsRefresh()) return
    // Repeated lifecycle/UI triggers (foreground, calendar open, state publish) must not
    // invalidate an in-flight poll loop: callLongRunningInteractive stops silently on
    // cancellation and never calls finish, which would leave autoSyncInFlight stuck.
    if (this.autoSyncTimer !== 0) return
    if (this.autoSyncInFlight) {
      if (this.autoSyncContextKey.length > 0 && this.autoSyncContextKey !== this.contextKey()) {
        this.autoSyncPending = true
      }
      return
    }
    this.scheduleAutoSync(reason, 900)
  }

  scheduleAutoSync(_reason: string, delayMs: number = AUTO_SYNC_DEBOUNCE_MS): void {
    if (this.disposed) return
    if (!this.store.autoLunarEnabled) return
    if (this.autoSyncInFlight) {
      // Defer until the current request finishes instead of cancelling its poll loop.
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

  private autoPayload(context: OccultationCalendarContext, condition: OccultationCalendarCondition): LunarPredictPayload {
    return {
      kind: 'lunar-occultation',
      occulter: 'moon',
      targetType: 'star',
      latitude: context.latitude,
      longitude: context.longitude,
      altitudeM: context.altitudeM,
      fromJd: condition.fromJd,
      toJd: condition.toJd,
      magLimit: OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG,
      minAltitudeDeg: condition.minAltitudeDeg,
      maxSunAltitudeDeg: condition.maxSunAltitudeDeg,
      maxDistanceKm: condition.maxDistanceKm,
      minDurationSec: 0,
      minDiameterKm: 0,
      minDropMag: 0,
      objectQuery: ''
    }
  }

  private recordAutoSyncFailure(message: string): void {
    this.store.autoSyncLastError = message
    const existing = this.store.autoEntry()
    if (existing !== undefined) {
      const copy = cloneOccultationCalendarEntry(existing)
      copy.result.lastAttemptError = message
      copy.result.stale = true
      this.store.upsertEntry(copy)
    }
    this.publish()
  }

  private scheduleAutoSyncRetry(): void {
    if (this.disposed || !this.canAutoSyncNow() || this.autoSyncTimer !== 0) return
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = 0
      this.runAutoSync()
    }, AUTO_SYNC_RETRY_MS) as number
  }

  private buildAutoEntry(context: OccultationCalendarContext, fromJd: number, toJd: number,
    raw: LocalOccultationPredictResponse, existing: OccultationCalendarEntry | undefined): OccultationCalendarEntry {
    const rawEvents = Array.isArray(raw.events) ? raw.events as Array<OccultationForecastItem> : []
    const valid: Array<OccultationForecastItem> = []
    for (let i = 0; i < rawEvents.length; i++) {
      const item = rawEvents[i]
      if (item === undefined || item === null) continue
      const kind = (item.kind ?? '').trim()
      if (kind !== 'lunar-occultation') continue
      if (!Number.isFinite(occultationItemExactJd(item))) continue
      if (item.targetMag !== undefined && Number.isFinite(item.targetMag) &&
        item.targetMag > OCCULTATION_CALENDAR_AUTO_LUNAR_MAX_MAG + 1e-6) continue
      item.sourceKind = 'local'
      valid.push(item)
    }
    valid.sort((left: OccultationForecastItem, right: OccultationForecastItem) =>
      occultationItemExactJd(left) - occultationItemExactJd(right))
    const truncated = valid.length > OCCULTATION_CALENDAR_MAX_ITEMS
    const items = valid.length > OCCULTATION_CALENDAR_MAX_ITEMS
      ? valid.slice(0, OCCULTATION_CALENDAR_MAX_ITEMS) : valid
    const observer = this.observerFromContext(context)
    const condition = buildAutoLunarCondition(observer, fromJd, toJd)
    const source = normalizeOccultationForecastSourceInfo(raw, 'lunar-occultation')
    const now = Date.now()
    const fingerprint = occultationConditionFingerprint(condition)
    const result: OccultationCalendarResult = {
      resultId: occultationResultId(fingerprint, now),
      generatedAt: now,
      sourceKind: 'local-predict',
      provider: source.provider,
      product: source.product,
      version: source.version,
      license: source.license,
      attribution: source.attribution,
      updatedAt: source.updatedAt,
      eventCount: items.length,
      truncated: truncated,
      lastSuccessAt: now,
      items: items
    }
    const name = existing !== undefined
      ? existing.name
      : occultationResultText(this.language(), '月掩亮星（≤3 等，自动）', 'Lunar bright stars (mag ≤ 3, auto)')
    return {
      schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
      id: OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID,
      name: name,
      includeInCalendar: existing !== undefined ? existing.includeInCalendar : true,
      autoSync: true,
      windowMode: 'rolling',
      condition: condition,
      result: result,
      fingerprint: fingerprint,
      updatedAt: now
    }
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
    // The native astronomy worker is latest-wins: never poll a second long job
    // (satellite auto sync / manual scan / manual predict) concurrently.
    if (this.workerSlotBusy()) {
      this.autoSyncPending = false
      this.deferAutoSync(1500)
      return
    }
    if (!this.tryBeginBackground(WORKER_BG_LUNAR_AUTO)) {
      this.autoSyncPending = false
      this.deferAutoSync(1500)
      return
    }
    this.autoSyncPending = false
    this.autoSyncInFlight = true
    const port = this.port
    if (port === null) {
      this.autoSyncInFlight = false
      this.endBackground(WORKER_BG_LUNAR_AUTO)
      return
    }
    const generation = this.autoSyncGeneration
    const context = this.hooks.currentContext()
    this.autoSyncContextKey = this.contextKey()
    const fromJd = currentSystemJD()
    const condition = buildAutoLunarCondition(this.observerFromContext(context), fromJd)
    const toJd = condition.toJd
    const payload = this.autoPayload(context, condition)
    this.store.autoSyncRunning = true
    this.publish()
    const finish = (): void => {
      this.autoSyncInFlight = false
      this.store.autoSyncRunning = false
      this.endBackground(WORKER_BG_LUNAR_AUTO)
      const superseded = this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending
      this.autoSyncPending = false
      if (superseded && !this.disposed && this.store.autoLunarEnabled &&
        this.canAutoSyncNow() && !this.isForegroundBusy()) {
        if (this.autoSyncTimer === 0) {
          this.autoSyncTimer = setTimeout(() => {
            this.autoSyncTimer = 0
            this.runAutoSync()
          }, 150) as number
        }
      }
      this.publish()
    }
    port.requestLongRunning('predictLocalOccultations', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending) { finish(); return }
      const raw = r as Object as LocalOccultationPredictResponse
      if (raw.cancelled === true) {
        finish()
        return
      }
      if (raw.ok !== true) {
        const rawError = raw.error !== undefined ? raw.error : ''
        const message = rawError.length > 0 && rawError !== 'pending'
          ? rawError : (this.isZh() ? '自动月掩亮星计算超时' : 'Auto lunar calculation timed out')
        this.recordAutoSyncFailure(message)
        finish()
        this.scheduleAutoSyncRetry()
        return
      }
      const existing = this.store.autoEntry()
      const entry = this.buildAutoEntry(context, fromJd, toJd, raw, existing)
      this.store.upsertEntry(entry)
      this.store.autoSyncLastSuccessAt = Date.now()
      this.store.autoSyncLastError = ''
      this.store.message = this.isZh()
        ? `自动月掩亮星已更新：${entry.result.eventCount} 条事件`
        : `Auto lunar bright stars updated: ${entry.result.eventCount} event(s)`
      finish()
      this.notify()
    }, (failure: StellariumBridgeResponse) => {
      if (this.disposed || generation !== this.autoSyncGeneration || this.autoSyncPending) { finish(); return }
      const rawError = typeof failure.error === 'string' ? failure.error : ''
      const message = rawError.length > 0 && rawError !== 'pending'
        ? rawError : (this.isZh() ? '自动月掩亮星计算超时' : 'Auto lunar calculation timed out')
      this.recordAutoSyncFailure(message)
      finish()
      this.scheduleAutoSyncRetry()
    }, (_progress: StellariumBridgeResponse) => {}, 1800,
      () => this.disposed || generation !== this.autoSyncGeneration)
  }

  jumpToEvent(eventId: string, preferredEntryId: string = '',
    fallbackItem?: OccultationForecastItem): boolean {
    const match = findSavedOccultationMatch(this.store.entries, eventId, preferredEntryId)
    const item = match !== undefined ? match.item : fallbackItem
    if (item === undefined) return false
    let source: OccultationEventSource
    if (match !== undefined) {
      source = occultationEventSourceFromInfo(occultationSourceInfoFromResult(match.entry.result))
    } else {
      source = {
        provider: 'local-ephemeris',
        product: 'Occultation forecast',
        version: 'ohos',
        license: 'source license not specified',
        attribution: 'Occultation forecast'
      }
    }
    const request = occultationViewFromForecast(item, false, 'start', source, this.language())
    if (request === undefined) return false
    this.hooks.executeOccultationView(request)
    return true
  }
}
