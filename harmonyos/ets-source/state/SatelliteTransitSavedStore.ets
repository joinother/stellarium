// Saved satellite-transit conditions + result snapshots (schema v1) store.
// Pure data + synchronous atomic JSON persistence; no UI/CommandPort/timers.
// Auto-sync scheduling lives in SatelliteTransitController.
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'
import {
  SatelliteTransitHiddenEvent,
  SatelliteTransitSavedEntry,
  SatelliteTransitSavedFile
} from '../common/types/SatelliteTransitSavedTypes'
import { SatelliteTransitItem } from '../common/types/SatelliteTransitTypes'
import {
  SATELLITE_TRANSIT_AUTO_ENTRY_ID,
  SATELLITE_TRANSIT_SAVED_FILE_NAME,
  SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS,
  SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
  cloneSatelliteTransitSavedEntry,
  isSatelliteTransitSingleEventEntry,
  parseSavedSatelliteTransitFile,
  satelliteTransitHiddenEventForItem,
  satelliteTransitHiddenMatchesItem,
  satelliteTransitSamePhysicalEvent,
  sortAndCapSatelliteTransitSavedEntries
} from '../common/derive/satelliteTransitCalendar'

@Observed
export class SatelliteTransitSavedStore {
  entries: Array<SatelliteTransitSavedEntry> = []
  hiddenEvents: Array<SatelliteTransitHiddenEvent> = []
  autoSyncEnabled: boolean = true
  loaded: boolean = false
  loadError: string = ''
  revision: number = 0
  private filePath: string = ''
  private hydrated: boolean = false

  initDir(filesDir: string): void {
    const dir = filesDir.trim()
    if (dir.length === 0) return
    const nextPath = `${dir}/${SATELLITE_TRANSIT_SAVED_FILE_NAME}`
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
        this.autoSyncEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      const stat = fileIo.statSync(this.filePath)
      if (stat.size <= 0 || stat.size > 4 * 1024 * 1024) {
        this.loadError = 'saved data size invalid'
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
      const parsed = parseSavedSatelliteTransitFile(text)
      if (parsed === undefined) {
        this.loadError = 'saved data invalid or unsupported schema'
        this.entries = []
        this.hiddenEvents = []
        this.autoSyncEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      this.entries = parsed.entries
      this.hiddenEvents = parsed.hiddenEvents !== undefined ? parsed.hiddenEvents : []
      this.autoSyncEnabled = parsed.autoSyncEnabled !== false
      this.loadError = ''
      this.loaded = true
      this.revision += 1
    } catch (err) {
      this.loadError = String(err)
      this.loaded = true
      this.revision += 1
      hilog.warn(0x0000, 'StellariumArkUI', '[sat-transit-saved] load skipped: %{public}s', String(err))
    }
  }

  private buildFile(): SatelliteTransitSavedFile {
    return {
      schemaVersion: SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
      autoSyncEnabled: this.autoSyncEnabled,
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
      hilog.warn(0x0000, 'StellariumArkUI', '[sat-transit-saved] save failed: %{public}s', String(err))
    }
  }

  private commit(next: Array<SatelliteTransitSavedEntry>, nextHidden?: Array<SatelliteTransitHiddenEvent>): void {
    this.entries = next
    if (nextHidden !== undefined) this.hiddenEvents = nextHidden
    this.updatedAt = Date.now()
    this.revision += 1
    this.flushToDisk()
  }

  updatedAt: number = 0

  entryById(id: string): SatelliteTransitSavedEntry | undefined {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].id === id) return this.entries[i]
    }
    return undefined
  }

  autoEntry(): SatelliteTransitSavedEntry | undefined {
    return this.entryById(SATELLITE_TRANSIT_AUTO_ENTRY_ID)
  }

  upsertEntry(entry: SatelliteTransitSavedEntry, reinstateItems?: Array<SatelliteTransitItem>): void {
    const copy = cloneSatelliteTransitSavedEntry(entry)
    const next: Array<SatelliteTransitSavedEntry> = []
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
    // Auto entry stays first; normal and single-event entries are capped separately.
    const sorted = sortAndCapSatelliteTransitSavedEntries(next)
    let nextHidden: Array<SatelliteTransitHiddenEvent> | undefined = undefined
    if (reinstateItems !== undefined && reinstateItems.length > 0) {
      nextHidden = this.hiddenEvents.filter((hidden: SatelliteTransitHiddenEvent) => {
        for (let i = 0; i < reinstateItems.length; i++) {
          if (satelliteTransitHiddenMatchesItem(hidden, reinstateItems[i])) return false
        }
        return true
      })
    }
    this.loadError = ''
    this.commit(sorted, nextHidden)
  }

  removeEntry(id: string): boolean {
    if (id === SATELLITE_TRANSIT_AUTO_ENTRY_ID) return false
    const next = this.entries.filter((entry: SatelliteTransitSavedEntry) => entry.id !== id)
    if (next.length === this.entries.length) return false
    this.commit(next)
    return true
  }

  hideEvent(item: SatelliteTransitItem): void {
    const nextHidden = this.hiddenEvents.filter((hidden: SatelliteTransitHiddenEvent) =>
      !satelliteTransitHiddenMatchesItem(hidden, item))
    nextHidden.push(satelliteTransitHiddenEventForItem(item))
    this.commit(this.entries.slice(),
      nextHidden.slice(Math.max(0, nextHidden.length - SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS)))
  }

  unhideEvent(item: SatelliteTransitItem): void {
    const nextHidden = this.hiddenEvents.filter((hidden: SatelliteTransitHiddenEvent) =>
      !satelliteTransitHiddenMatchesItem(hidden, item))
    this.commit(this.entries.slice(), nextHidden)
  }

  applyEventCalendarState(item: SatelliteTransitItem, included: boolean,
    singleEntry?: SatelliteTransitSavedEntry): void {
    let nextHidden = this.hiddenEvents.filter((hidden: SatelliteTransitHiddenEvent) =>
      !satelliteTransitHiddenMatchesItem(hidden, item))
    const nextEntries: Array<SatelliteTransitSavedEntry> = []
    for (let i = 0; i < this.entries.length; i++) {
      const entry = this.entries[i]
      if (isSatelliteTransitSingleEventEntry(entry)) {
        let matches = false
        const items = entry.result !== undefined && Array.isArray(entry.result.items) ? entry.result.items : []
        for (let j = 0; j < items.length; j++) {
          if (satelliteTransitSamePhysicalEvent(items[j], item)) { matches = true; break }
        }
        if (matches) continue
      }
      nextEntries.push(entry)
    }
    if (included) {
      if (singleEntry !== undefined) nextEntries.push(cloneSatelliteTransitSavedEntry(singleEntry))
    } else {
      nextHidden.push(satelliteTransitHiddenEventForItem(item))
      if (nextHidden.length > SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS) {
        nextHidden = nextHidden.slice(nextHidden.length - SATELLITE_TRANSIT_SAVED_MAX_HIDDEN_EVENTS)
      }
    }
    this.loadError = ''
    this.commit(sortAndCapSatelliteTransitSavedEntries(nextEntries), nextHidden)
  }

  setEntryIncludeInCalendar(id: string, enabled: boolean): boolean {
    const entry = this.entryById(id)
    if (entry === undefined) return false
    const copy = cloneSatelliteTransitSavedEntry(entry)
    copy.includeInCalendar = enabled
    copy.updatedAt = Date.now()
    this.upsertEntry(copy)
    return true
  }

  setEntryAutoUpdate(id: string, enabled: boolean): boolean {
    const entry = this.entryById(id)
    if (entry === undefined) return false
    const copy = cloneSatelliteTransitSavedEntry(entry)
    copy.autoUpdate = enabled
    copy.updatedAt = Date.now()
    this.upsertEntry(copy)
    return true
  }

  setAutoSyncEnabled(enabled: boolean): void {
    if (this.autoSyncEnabled === enabled) return
    this.autoSyncEnabled = enabled
    if (!enabled) {
      const next = this.entries.filter((entry: SatelliteTransitSavedEntry) => entry.id !== SATELLITE_TRANSIT_AUTO_ENTRY_ID)
      this.commit(next)
    } else {
      this.commit(this.entries.slice())
    }
  }

  clearAll(): void {
    this.autoSyncEnabled = true
    this.commit([], [])
  }
}
