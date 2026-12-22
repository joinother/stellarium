import { I18n } from './I18n'
import { AstronomyCalendarEvent, CalendarMonth, CalendarNativeResponse, calendarMonth, calendarNativeEvents, calendarQuery } from '../state/AstronomyCalendarEvent'
import { AstronomySubscriptionCategory, AstronomySubscriptionFeed } from '../qability/AstronomySubscriptionPolicy'
import { RemoteCalendarEntry } from '../state/RemoteCalendarFeed'

export interface SubscriptionObserver {
  key: string
  satelliteIds?: string[]
  latitude?: number
  longitude?: number
  regionId?: string
}

export interface SubscriptionSatellitePass {
  startJD: number
  peakJD?: number
  endJD?: number
  maxAltitude?: number
  visible: boolean
  ongoing: boolean
}

export interface SubscriptionSatelliteResponse {
  satelliteId: string
  englishName: string
  name: string
  calculatedAt: string
  dataStatus: string
  orbitValid: boolean
  passes: SubscriptionSatellitePass[]
}

export interface SubscriptionStarlinkTrainPass {
  id: string
  name?: string
  englishName?: string
  startAt: number
  peakAt: number
  endAt?: number
  peakJd?: number
  maxAlt?: number
  visible: boolean
  isTrain?: boolean
  trainBatch?: string
  trainCount?: number
  trainSpanSec?: number
}

export interface SubscriptionNativeResponse extends CalendarNativeResponse {
  reason?: string
  satellitePasses?: SubscriptionSatelliteResponse
  starlinkTrainPasses?: SubscriptionStarlinkTrainPass[]
  latitude?: number
  longitude?: number
  altitude?: number
  planet?: string
}

export function decodeSubscriptionNativeResponse(json: string): SubscriptionNativeResponse {
  const value = JSON.parse(json) as SubscriptionNativeResponse
  if (value === null || typeof value !== 'object' || Array.isArray(value) || typeof value.ok !== 'boolean') {
    throw new Error('Invalid native subscription response')
  }
  if (value.satellitePasses !== undefined) {
    const data = value.satellitePasses
    if (data === null || typeof data !== 'object' || Array.isArray(data) || !Array.isArray(data.passes) ||
      typeof data.satelliteId !== 'string' || typeof data.calculatedAt !== 'string' ||
      typeof data.orbitValid !== 'boolean' || typeof data.dataStatus !== 'string') {
      throw new Error('Expected native satellitePasses envelope with passes array')
    }
  }
  return value
}

export interface SubscriptionNativeHooks {
  request(command: string, payload: string): Promise<SubscriptionNativeResponse>
  observer(): Promise<SubscriptionObserver | undefined>
  remoteEntries?(): RemoteCalendarEntry[]
  starlinkTrainPasses?(fromMs: number): Promise<SubscriptionStarlinkTrainPass[]>
  // Phase 1: locally visible saved-condition satellite transits for the current observer.
  localTransitEvents?(fromMs: number, untilMs: number): AstronomyCalendarEvent[]
}

interface SubscriptionMonthCacheEntry {
  events: AstronomyCalendarEvent[]
  expiresAt: number
}

interface SubscriptionSatelliteCacheEntry {
  events: AstronomyCalendarEvent[]
  observerKey: string
  expiresAt: number
}

export class AstronomySubscriptionFeedLoader {
  private hooks: SubscriptionNativeHooks
  private monthCache: Map<string, SubscriptionMonthCacheEntry> = new Map()
  private monthRequests: Map<string, Promise<AstronomyCalendarEvent[]>> = new Map()
  private satelliteCache: Map<string, SubscriptionSatelliteCacheEntry> = new Map()
  private cacheGeneration: number = 0
  constructor(hooks: SubscriptionNativeHooks) { this.hooks = hooks }

  private appendLocalTransitEvents(base: AstronomyCalendarEvent[], from: number, until: number): AstronomyCalendarEvent[] {
    if (this.hooks.localTransitEvents === undefined) return base
    let local: AstronomyCalendarEvent[] = []
    try {
      local = this.hooks.localTransitEvents(from, until)
    } catch (_err) {
      return base
    }
    if (!Array.isArray(local) || local.length === 0) return base
    const out = base.slice()
    const seen = new Set<string>()
    for (let i = 0; i < out.length; i++) seen.add(out[i].id)
    for (let i = 0; i < local.length; i++) {
      const ev = local[i]
      if (ev === undefined || ev === null || typeof ev.id !== 'string' || ev.id.trim().length === 0) continue
      if (!Number.isFinite(ev.at) || ev.at <= from || ev.at >= until) continue
      if (seen.has(ev.id)) continue
      seen.add(ev.id)
      out.push(ev)
    }
    return out
  }

  public invalidate(): void {
    this.cacheGeneration += 1
    this.monthCache.clear()
    this.monthRequests.clear()
    this.satelliteCache.clear()
  }

  private loadMonth(range: CalendarMonth, language: string): Promise<AstronomyCalendarEvent[]> {
    const key = JSON.stringify([range.year, range.month, range.start, range.end, language])
    const cached = this.monthCache.get(key)
    if (cached !== undefined && cached.expiresAt > Date.now()) {
      this.monthCache.delete(key)
      this.monthCache.set(key, cached)
      return Promise.resolve(cached.events.slice())
    }
    this.monthCache.delete(key)
    const existing = this.monthRequests.get(key)
    if (existing !== undefined) return existing
    const generation = this.cacheGeneration
    const request: Promise<AstronomyCalendarEvent[]> = this.fetchMonth(range, language, key, generation).finally(() => {
      if (this.monthRequests.get(key) === request) this.monthRequests.delete(key)
    })
    this.monthRequests.set(key, request)
    return request
  }

  private async fetchMonth(range: CalendarMonth, language: string, key: string, generation: number): Promise<AstronomyCalendarEvent[]> {
    const response = await this.hooks.request('getAstronomyCalendarEvents', JSON.stringify(calendarQuery(range)))
    const events = calendarNativeEvents(response, range, language)
    if (generation !== this.cacheGeneration) throw new Error('Subscription month cache invalidated')
    for (const entry of this.monthCache) {
      if (entry[1].expiresAt <= Date.now()) this.monthCache.delete(entry[0])
    }
    this.monthCache.set(key, { events: events.slice(), expiresAt: Date.now() + 6 * 3600000 })
    while (this.monthCache.size > 6) {
      for (const oldest of this.monthCache) {
        this.monthCache.delete(oldest[0])
        break
      }
    }
    return events
  }

  async load(category: AstronomySubscriptionCategory, from: number, until: number): Promise<AstronomySubscriptionFeed> {
    const events: AstronomyCalendarEvent[] = []
    if (category === 'astronomy') {
      const language = I18n.getLanguage()
      const generation = this.cacheGeneration
      const cursor = new Date(from)
      cursor.setDate(1)
      cursor.setHours(0, 0, 0, 0)
      for (let index = 0; index < 3 && cursor.getTime() < until; index++) {
        const range = calendarMonth(cursor.getFullYear(), cursor.getMonth() + 1)
        events.push(...await this.loadMonth(range, language))
        if (generation !== this.cacheGeneration) throw new Error('Subscription month cache invalidated')
        cursor.setMonth(cursor.getMonth() + 1)
      }
      // 云端动态天象（亮彗星 / 极光地磁暴 / 突发事件）在天象日历里仍照常展示并支持手动单场预约；
      // 但自动提醒渠道已统一交由华为 Push Kit 云端订阅（topicTransient）独占触发，
      // 不再混入端侧本地代理提醒自动对账，彻底避免同一天象双渠道重复推送。
      return { events: events, generatedAt: Date.now() }
    }
    const observer = await this.hooks.observer()
    const satelliteIds = observer?.satelliteIds ?? ['25544', '48274']
    if (!observer || !observer.key.trim() || satelliteIds.length === 0 || satelliteIds.length > 8) {
      throw new Error('A chosen observer and one to eight satellite IDs are required')
    }
    const satCacheKey = observer.key + '|' + satelliteIds.join(',')
    const satCached = this.satelliteCache.get(satCacheKey)
    if (satCached !== undefined && satCached.expiresAt > Date.now()) {
      const validEvents = satCached.events.filter((ev: AstronomyCalendarEvent) => ev.at > from && ev.at < until)
      return { events: this.appendLocalTransitEvents(validEvents, from, until), generatedAt: Date.now(), observerKey: observer.key }
    }
    const generation = this.cacheGeneration
    for (const id of satelliteIds) {
      if (!/^\d{1,9}$/.test(id)) throw new Error('Invalid NORAD ID')
      const response = await this.hooks.request('getSatellitePasses', JSON.stringify({
        id: id, hours: 48, limit: 32, minElevation: 10, visibleOnly: true,
        startJD: from / 86400000 + 2440587.5
      }))
      if (response.reason === 'explicit_epoch_prediction_unsupported') {
        throw new Error('Satellite subscriptions unavailable: explicit_epoch_prediction_unsupported')
      }
      const data = response.satellitePasses
      if (!response.ok || !data || data.satelliteId !== id || !data.orbitValid || data.dataStatus !== 'local' ||
        typeof data.calculatedAt !== 'string' || !Array.isArray(data.passes)) throw new Error('Satellite predictions unavailable or stale')
      const timestamp = /(?:Z|[+-]\d{2}:\d{2})$/.test(data.calculatedAt) ? data.calculatedAt : data.calculatedAt + 'Z'
      const calculatedAt = Date.parse(timestamp)
      if (!Number.isFinite(calculatedAt) || Math.abs(calculatedAt - from) > 120000) throw new Error('Satellite prediction uses simulation time')
      for (const pass of data.passes) {
        if (!pass || pass.visible !== true || pass.ongoing === true) continue
        if (!Number.isFinite(pass.startJD)) throw new Error('Invalid satellite pass time')
        const targetJD = (typeof pass.peakJD === 'number' && Number.isFinite(pass.peakJD)) ? pass.peakJD : pass.startJD
        const at = Math.round((targetJD - 2440587.5) * 86400000)
        if (at <= from || at >= until) continue
        const satStartAt = Math.round((pass.startJD - 2440587.5) * 86400000)
        const satEndAt = (typeof pass.endJD === 'number' && Number.isFinite(pass.endJD))
          ? Math.round((pass.endJD - 2440587.5) * 86400000)
          : undefined
        const satMaxAlt = (typeof pass.maxAltitude === 'number' && Number.isFinite(pass.maxAltitude))
          ? pass.maxAltitude
          : undefined
        events.push({
          id: 'pass:' + id + ':' + observer.key + ':' + Math.floor(at / 1000), kind: 'satellite-pass',
          title: data.name || data.englishName || id, body: '', at: at, jd: targetJD,
          target: data.englishName || id, panel: 'satellites', tab: 0,
          satCatalogId: id, satMaxAlt: satMaxAlt, satStartAt: satStartAt, satEndAt: satEndAt
        })
      }
    }
    // 同步活跃的新发射「星链列车」高仰角可见过境（>= 20°，每批次至多保留 1 场最佳过境，严格不干扰空间站主链）
    if (this.hooks.starlinkTrainPasses !== undefined) {
      try {
        const trainPasses = await this.hooks.starlinkTrainPasses(from)
        if (Array.isArray(trainPasses) && trainPasses.length > 0) {
          const isZh = I18n.getLanguage().toLowerCase().startsWith('zh')
          const bestByBatch: Map<string, SubscriptionStarlinkTrainPass> = new Map()
          for (const tp of trainPasses) {
            if (!tp || tp.isTrain !== true || tp.visible !== true) continue
            const alt = typeof tp.maxAlt === 'number' && Number.isFinite(tp.maxAlt) ? tp.maxAlt : 0
            if (alt < 20) continue
            const peakAt = typeof tp.peakAt === 'number' && Number.isFinite(tp.peakAt) ? Math.round(tp.peakAt) : 0
            if (peakAt <= from || peakAt >= until) continue
            const batchKey = (typeof tp.trainBatch === 'string' && tp.trainBatch.trim().length > 0)
              ? tp.trainBatch.trim()
              : tp.id
            const prev = bestByBatch.get(batchKey)
            if (prev === undefined || alt > (prev.maxAlt ?? 0)) {
              bestByBatch.set(batchKey, tp)
            }
          }
          for (const best of bestByBatch.values()) {
            const peakAt = Math.round(best.peakAt)
            const targetJD = peakAt / 86400000 + 2440587.5
            const count = typeof best.trainCount === 'number' && Number.isFinite(best.trainCount) && best.trainCount > 0
              ? Math.round(best.trainCount) : 10
            const title = isZh ? `星链列车（${count} 颗）` : `Starlink Train (${count})`
            events.push({
              id: 'pass:' + best.id + ':' + observer.key + ':' + Math.floor(peakAt / 1000),
              kind: 'satellite-pass',
              title: title,
              body: '',
              at: peakAt,
              jd: targetJD,
              target: best.englishName || best.id,
              panel: 'satellites',
              tab: 0,
              satCatalogId: best.id,
              satArchetype: 'starlink_train',
              satVisible: true,
              satMaxAlt: best.maxAlt,
              satStartAt: typeof best.startAt === 'number' && Number.isFinite(best.startAt) ? Math.round(best.startAt) : undefined,
              satEndAt: typeof best.endAt === 'number' && Number.isFinite(best.endAt) ? Math.round(best.endAt) : undefined
            })
          }
        }
      } catch (_err) {
        // Train detection is additive; never block ISS / Tiangong station reminders.
      }
    }
    if ((await this.hooks.observer())?.key !== observer.key) throw new Error('Observer changed during prediction')
    if (generation === this.cacheGeneration) {
      this.satelliteCache.set(satCacheKey, {
        events: events.slice(),
        observerKey: observer.key,
        expiresAt: Date.now() + 3 * 60000
      })
      while (this.satelliteCache.size > 4) {
        for (const oldest of this.satelliteCache) {
          this.satelliteCache.delete(oldest[0])
          break
        }
      }
    }
    return { events: this.appendLocalTransitEvents(events, from, until), generatedAt: Date.now(), observerKey: observer.key }
  }
}
