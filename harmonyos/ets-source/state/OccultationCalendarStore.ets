// Saved occultation forecast snapshots for the astronomy calendar (schema v1) store.
// Pure data + synchronous atomic JSON persistence; no UI/CommandPort/timers.
// Auto lunar scheduling lives in OccultationCalendarController.
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'
import {
  OccultationCalendarEntry,
  OccultationCalendarFile,
  OccultationCalendarHiddenEvent
} from '../common/types/OccultationCalendarTypes'
import { OccultationForecastItem } from '../common/types/OccultationForecastTypes'
import {
  OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID,
  OCCULTATION_CALENDAR_FILE_NAME,
  OCCULTATION_CALENDAR_MAX_FILE_BYTES,
  OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS,
  OCCULTATION_CALENDAR_SCHEMA_VERSION,
  cloneOccultationCalendarEntry,
  isOccultationSingleEventEntry,
  occultationEventSamePhysical,
  occultationHiddenEventForItem,
  occultationHiddenMatchesItem,
  parseSavedOccultationFile,
  sortAndCapOccultationCalendarEntries
} from '../common/derive/occultationCalendar'

@Observed
export class OccultationCalendarStore {
  entries: Array<OccultationCalendarEntry> = []
  hiddenEvents: Array<OccultationCalendarHiddenEvent> = []
  autoLunarEnabled: boolean = true
  loaded: boolean = false
  loadError: string = ''
  revision: number = 0
  updatedAt: number = 0
  message: string = ''
  autoSyncRunning: boolean = false
  autoSyncLastError: string = ''
  autoSyncLastSuccessAt: number = 0
  busyId: string = ''
  private filePath: string = ''
  private hydrated: boolean = false

  initDir(filesDir: string): void {
    const dir = filesDir.trim()
    if (dir.length === 0) return
    const nextPath = `${dir}/${OCCULTATION_CALENDAR_FILE_NAME}`
    if (this.hydrated && this.filePath === nextPath) return
    this.filePath = nextPath
    this.hydrated = true
    this.loadFromDiskSync()
  }

  private loadFromDiskSync(): void {
    if (this.filePath.length === 0) {
      this.loaded = true
      return
    }
    try {
      if (!fileIo.accessSync(this.filePath)) {
        this.entries = []
        this.hiddenEvents = []
        this.autoLunarEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      const stat = fileIo.statSync(this.filePath)
      if (stat.size <= 0 || stat.size > OCCULTATION_CALENDAR_MAX_FILE_BYTES) {
        this.loadError = 'saved occultation calendar data size invalid'
        this.entries = []
        this.hiddenEvents = []
        this.loaded = true
        this.revision += 1
        return
      }
      const file = fileIo.openSync(this.filePath, fileIo.OpenMode.READ_ONLY)
      let text = ''
      try {
        const buf = new ArrayBuffer(stat.size)
        const bytesRead = fileIo.readSync(file.fd, buf)
        if (bytesRead > 0) {
          const decoder = util.TextDecoder.create('utf-8')
          text = decoder.decodeToString(new Uint8Array(buf, 0, bytesRead))
        }
      } finally {
        fileIo.closeSync(file.fd)
      }
      const parsed = parseSavedOccultationFile(text)
      if (parsed === undefined) {
        this.loadError = 'saved occultation calendar data invalid or unsupported schema'
        this.entries = []
        this.hiddenEvents = []
        this.autoLunarEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      this.entries = parsed.entries
      this.hiddenEvents = parsed.hiddenEvents !== undefined ? parsed.hiddenEvents : []
      this.autoLunarEnabled = parsed.autoLunarEnabled !== false
      this.loadError = ''
      this.loaded = true
      this.revision += 1
    } catch (err) {
      this.loadError = String(err)
      this.loaded = true
      this.revision += 1
      hilog.warn(0x0000, 'StellariumArkUI', '[occ-calendar] load skipped: %{public}s', String(err))
    }
  }

  private buildFile(): OccultationCalendarFile {
    return {
      schemaVersion: OCCULTATION_CALENDAR_SCHEMA_VERSION,
      autoLunarEnabled: this.autoLunarEnabled,
      entries: this.entries,
      hiddenEvents: this.hiddenEvents.slice(),
      updatedAt: Date.now()
    }
  }

  private flushToDisk(): void {
    if (this.filePath.length === 0) return
    const tmpPath = this.filePath + '.tmp'
    try {
      const json = JSON.stringify(this.buildFile())
      const encoder = new util.TextEncoder()
      const encoded = encoder.encodeInto(json)
      const file = fileIo.openSync(tmpPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
      try {
        fileIo.writeSync(file.fd, encoded.buffer)
      } finally {
        fileIo.closeSync(file.fd)
      }
      let renamed = false
      try {
        fileIo.renameSync(tmpPath, this.filePath)
        renamed = true
      } catch (_renameErr) {
        renamed = false
      }
      if (!renamed) {
        try {
          if (fileIo.accessSync(this.filePath)) fileIo.unlinkSync(this.filePath)
          fileIo.renameSync(tmpPath, this.filePath)
        } catch (fallbackErr) {
          try {
            if (fileIo.accessSync(tmpPath)) fileIo.unlinkSync(tmpPath)
          } catch (_cleanupErr) {}
          throw new Error(String(fallbackErr))
        }
      }
    } catch (err) {
      this.loadError = String(err)
      hilog.warn(0x0000, 'StellariumArkUI', '[occ-calendar] save failed: %{public}s', String(err))
    }
  }

  private commit(next: Array<OccultationCalendarEntry>,
    nextHidden?: Array<OccultationCalendarHiddenEvent>): void {
    this.entries = next
    if (nextHidden !== undefined) this.hiddenEvents = nextHidden
    this.updatedAt = Date.now()
    this.revision += 1
    this.flushToDisk()
  }

  entryById(id: string): OccultationCalendarEntry | undefined {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].id === id) return this.entries[i]
    }
    return undefined
  }

  autoEntry(): OccultationCalendarEntry | undefined {
    return this.entryById(OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID)
  }

  upsertEntry(entry: OccultationCalendarEntry, reinstateItems?: Array<OccultationForecastItem>): void {
    const copy = cloneOccultationCalendarEntry(entry)
    const next: Array<OccultationCalendarEntry> = []
    let replaced = false
    for (let i = 0; i < this.entries.length; i++) {
      const existing = this.entries[i]
      if (existing.id === copy.id) {
        next.push(copy)
        replaced = true
      } else {
        next.push(existing)
      }
    }
    if (!replaced) next.push(copy)
    const sorted = sortAndCapOccultationCalendarEntries(next)
    let nextHidden: Array<OccultationCalendarHiddenEvent> | undefined = undefined
    if (reinstateItems !== undefined && reinstateItems.length > 0) {
      nextHidden = this.hiddenEvents.filter((hidden: OccultationCalendarHiddenEvent) => {
        for (let i = 0; i < reinstateItems.length; i++) {
          if (occultationHiddenMatchesItem(hidden, reinstateItems[i])) return false
        }
        return true
      })
    }
    this.loadError = ''
    this.commit(sorted, nextHidden)
  }

  removeEntry(id: string): boolean {
    if (id === OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID) return false
    const next = this.entries.filter((entry: OccultationCalendarEntry) => entry.id !== id)
    if (next.length === this.entries.length) return false
    this.commit(next)
    return true
  }

  hideEvent(item: OccultationForecastItem): void {
    let nextHidden = this.hiddenEvents.filter((hidden: OccultationCalendarHiddenEvent) =>
      !occultationHiddenMatchesItem(hidden, item))
    nextHidden.push(occultationHiddenEventForItem(item))
    if (nextHidden.length > OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS) {
      nextHidden = nextHidden.slice(nextHidden.length - OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS)
    }
    this.commit(this.entries.slice(), nextHidden)
  }

  unhideEvent(item: OccultationForecastItem): void {
    const nextHidden = this.hiddenEvents.filter((hidden: OccultationCalendarHiddenEvent) =>
      !occultationHiddenMatchesItem(hidden, item))
    this.commit(this.entries.slice(), nextHidden)
  }

  applyEventCalendarState(item: OccultationForecastItem, included: boolean,
    singleEntry?: OccultationCalendarEntry): void {
    let nextHidden = this.hiddenEvents.filter((hidden: OccultationCalendarHiddenEvent) =>
      !occultationHiddenMatchesItem(hidden, item))
    const nextEntries: Array<OccultationCalendarEntry> = []
    for (let i = 0; i < this.entries.length; i++) {
      const entry = this.entries[i]
      if (isOccultationSingleEventEntry(entry)) {
        let matches = false
        const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
        for (let j = 0; j < items.length; j++) {
          if (occultationEventSamePhysical(items[j], item)) { matches = true; break }
        }
        if (matches) continue
      }
      nextEntries.push(entry)
    }
    if (included) {
      if (singleEntry !== undefined) nextEntries.push(cloneOccultationCalendarEntry(singleEntry))
    } else {
      nextHidden.push(occultationHiddenEventForItem(item))
      if (nextHidden.length > OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS) {
        nextHidden = nextHidden.slice(nextHidden.length - OCCULTATION_CALENDAR_MAX_HIDDEN_EVENTS)
      }
    }
    this.loadError = ''
    this.commit(sortAndCapOccultationCalendarEntries(nextEntries), nextHidden)
  }

  setEntryIncludeInCalendar(id: string, enabled: boolean): boolean {
    const entry = this.entryById(id)
    if (entry === undefined) return false
    const copy = cloneOccultationCalendarEntry(entry)
    copy.includeInCalendar = enabled
    copy.updatedAt = Date.now()
    this.upsertEntry(copy)
    return true
  }

  setAutoLunarEnabled(enabled: boolean): void {
    if (this.autoLunarEnabled === enabled) return
    this.autoLunarEnabled = enabled
    if (!enabled) {
      const next = this.entries.filter((entry: OccultationCalendarEntry) =>
        entry.id !== OCCULTATION_CALENDAR_AUTO_LUNAR_ENTRY_ID)
      this.commit(next)
    } else {
      this.commit(this.entries.slice())
    }
  }

  clearAll(): void {
    this.autoLunarEnabled = true
    this.commit([], [])
  }
}
