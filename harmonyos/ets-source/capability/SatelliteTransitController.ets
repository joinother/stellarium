// 空间站凌掩天体控制器：卫星凌日/凌月/凌行星扫描、本地重算、筛选弹窗、详情/地图选中与跳转。
// 依赖 CommandPort、SatelliteTransitStore（卫星数据）与 OccultationPredictStore（共享事件 UI 状态）；
// 不 import ArkUI/@ohos/getUIContext，不接收完整 AstroStore；计时/请求序号自持。
import {
  StellariumBridgeResponse,
  SatelliteTransitItem,
  SatelliteTransitListResponse,
  SatelliteTransitLocalResult,
  OccultationGenericProbe
} from '../pages/StellariumTypes'
import { CommandPort } from '../bridge/CommandPort'
import { SatelliteTransitStore } from '../state/SatelliteTransitStore'
import { OccultationPredictStore } from '../state/OccultationPredictStore'
import { occultationEventFromSatelliteTransit } from '../common/derive/occultationEvents'
import { OccultationViewRequest, occultationViewFromSatellite } from '../common/derive/occultationView'
import { satelliteLocalLines } from '../common/derive/occultationFormat'
import { occultationContactsForSatellite } from '../common/derive/occultationContacts'
import { currentSystemJD } from '../common/derive/astro'

export interface SatelliteTransitContext {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
}

export interface SatelliteTransitHostHooks {
  publishAstroPanelState(): void
  scrollAstroPanelToTop(): void
  currentContext(): SatelliteTransitContext
  isEarthObserver(): boolean
  executeOccultationView(request: OccultationViewRequest): void
  persistSatelliteTransitSettings(json: string): void
  currentLanguage?: () => string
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

export class SatelliteTransitController {
  private port: CommandPort
  private store: SatelliteTransitStore
  private ui: OccultationPredictStore
  private hooks: SatelliteTransitHostHooks
  private loadSequence: number = 0
  private localSequence: number = 0

  constructor(port: CommandPort, store: SatelliteTransitStore, ui: OccultationPredictStore,
    hooks: SatelliteTransitHostHooks) {
    this.port = port
    this.store = store
    this.ui = ui
    this.hooks = hooks
  }

  cancelLoad(): void {
    ++this.loadSequence
    this.store.loading = false
  }

  cancelLocal(): void {
    ++this.localSequence
    this.store.localLoading = false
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
    return ids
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
    return targets
  }

  private payload(fromJd: number, days: number, latitude: number, longitude: number, altitudeM: number,
    satellites: Array<string>, targets: Array<string>): SatelliteTransitQueryPayload {
    return {
      fromJd: fromJd,
      toJd: fromJd + days,
      latitude: latitude,
      longitude: longitude,
      altKm: altitudeM / 1000,
      travelRadiusKm: Math.max(0, Math.min(2000, this.store.radiusKm)),
      satellites: satellites,
      targets: targets,
      minTargetAltitudeDeg: Math.max(0, Math.min(90, this.store.minAltitudeDeg)),
      limit: 60
    }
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
    const context = this.hooks.currentContext()
    const days = Math.max(0.25, Math.min(15, this.store.days))
    const satelliteIds = this.scanIds()
    const targetKinds = this.scanTargets()
    // 扫描起始时间使用设备当前系统时间，不跟随星图仿真时间。
    const payload = this.payload(currentSystemJD(), days, context.latitude, context.longitude, context.altitudeM,
      satelliteIds, targetKinds)
    this.store.loading = true
    this.store.error = ''
    this.store.localResult = undefined
    this.store.localError = ''
    this.hooks.publishAstroPanelState()
    port.requestLongRunning('getSatelliteTransits', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.loading = false
      const raw = r as Object as SatelliteTransitListResponse
      if (raw.ok === true && Array.isArray(raw.events)) {
        const list = raw.events as Array<SatelliteTransitItem>
        this.store.data = list
        this.store.oemStatus = Array.isArray(raw.satellites) ? raw.satellites : []
        this.store.loaded = true
        this.store.error = ''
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
      } else {
        this.store.error = typeof r.error === 'string' ? r.error : '卫星凌日扫描失败'
      }
      this.hooks.publishAstroPanelState()
    }, (failure: StellariumBridgeResponse) => {
      if (requestId !== this.loadSequence) return
      this.store.loading = false
      this.store.error = typeof failure.error === 'string' ? failure.error : '卫星凌日扫描超时，请缩短范围或稍后重试。'
      this.hooks.publishAstroPanelState()
    }, (progress: StellariumBridgeResponse) => {}, 300, () => requestId !== this.loadSequence)
  }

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
      jd: item.maxJd ?? item.jd ?? 0,
      latitude: context.latitude,
      longitude: context.longitude,
      altKm: context.altitudeM / 1000
    }
    const requestId = ++this.localSequence
    this.store.localLoading = true
    this.store.localError = ''
    this.store.localResult = undefined
    this.store.selectedId = itemId
    this.hooks.publishAstroPanelState()
    port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (requestId !== this.localSequence) return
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
      this.store.localLoading = false
      this.store.localError = typeof failure.error === 'string' ? failure.error : '卫星本地重算超时'
      this.hooks.publishAstroPanelState()
    }, (_progress: StellariumBridgeResponse) => {}, 240, () => requestId !== this.localSequence)
  }

  jumpToItem(item: SatelliteTransitItem, localOnly: boolean): void {
    const context = this.hooks.currentContext()
    const lang = this.hooks.currentLanguage !== undefined ? this.hooks.currentLanguage() : 'zh'
    const request = occultationViewFromSatellite(item, localOnly, context.latitude, context.longitude, lang)
    if (request === undefined) return
    // Unified entry with map "simulate local observation": shared time transition + satellite trajectory.
    this.hooks.executeOccultationView(request)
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

  probeLocalAt(latitude: number, longitude: number): Promise<OccultationGenericProbe | undefined> {
    return new Promise<OccultationGenericProbe | undefined>((resolve) => {
      const port = this.port
      if (port === null) { resolve(undefined); return }
      const item = this.selectedItem()
      if (item === undefined) { resolve(undefined); return }
      const lang = this.hooks.currentLanguage !== undefined ? this.hooks.currentLanguage() : 'zh'
      const event = occultationEventFromSatelliteTransit(item, lang)
      const context = this.hooks.currentContext()
      const payload: SatelliteLocalQueryPayload = {
        satelliteId: item.satelliteId ?? item.occulter ?? '',
        target: this.targetKey(item),
        jd: item.maxJd ?? item.jd ?? 0,
        latitude: latitude,
        longitude: longitude,
        altKm: context.altitudeM / 1000
      }
      port.requestLongRunning('computeSatelliteTransitLocal', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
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
      }, () => { resolve(undefined) }, (_progress: StellariumBridgeResponse) => {}, 240)
    })
  }
}
