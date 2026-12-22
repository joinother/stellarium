// Saved satellite-transit conditions + result snapshots (schema v1) store.
// Pure data + synchronous atomic JSON persistence; no UI/CommandPort/timers.
// Auto-sync scheduling lives in SatelliteTransitController.
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import hilog from '@ohos.hilog'
import {
  SatelliteTransitSavedEntry,
  SatelliteTransitSavedFile
} from '../common/types/SatelliteTransitSavedTypes'
import {
  SATELLITE_TRANSIT_AUTO_ENTRY_ID,
  SATELLITE_TRANSIT_SAVED_FILE_NAME,
  SATELLITE_TRANSIT_SAVED_MAX_ENTRIES,
  SATELLITE_TRANSIT_SAVED_SCHEMA_VERSION,
  cloneSatelliteTransitSavedEntry,
  parseSavedSatelliteTransitFile
} from '../common/derive/satelliteTransitCalendar'

@Observed
export class SatelliteTransitSavedStore {
  entries: Array<SatelliteTransitSavedEntry> = []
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
        this.autoSyncEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      const stat = fileIo.statSync(this.filePath)
      if (stat.size <= 0 || stat.size > 4 * 1024 * 1024) {
        this.loadError = 'saved data size invalid'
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
        this.autoSyncEnabled = true
        this.loaded = true
        this.revision += 1
        return
      }
      this.entries = parsed.entries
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

  private commit(next: Array<SatelliteTransitSavedEntry>): void {
    this.entries = next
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

  upsertEntry(entry: SatelliteTransitSavedEntry): void {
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
    // Auto entry stays first; other entries are ordered by latest update first.
    next.sort((a: SatelliteTransitSavedEntry, b: SatelliteTransitSavedEntry) => {
      const aAuto = a.id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || a.autoSync === true
      const bAuto = b.id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || b.autoSync === true
      if (aAuto !== bAuto) return aAuto ? -1 : 1
      return b.updatedAt - a.updatedAt
    })
    while (next.length > SATELLITE_TRANSIT_SAVED_MAX_ENTRIES) {
      // Drop the oldest non-auto entry first.
      let dropIndex = next.length - 1
      for (let i = next.length - 1; i >= 0; i--) {
        const auto = next[i].id === SATELLITE_TRANSIT_AUTO_ENTRY_ID || next[i].autoSync === true
        if (!auto) { dropIndex = i; break }
      }
      next.splice(dropIndex, 1)
    }
    this.loadError = ''
    this.commit(next)
  }

  removeEntry(id: string): boolean {
    if (id === SATELLITE_TRANSIT_AUTO_ENTRY_ID) return false
    const next = this.entries.filter((entry: SatelliteTransitSavedEntry) => entry.id !== id)
    if (next.length === this.entries.length) return false
    this.commit(next)
    return true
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
    this.commit([])
  }
}
