// 地图场景缓存控制器：纯派生场景（日/月食、掩星、凌日）的唯一缓存与异步计算入口。
// 不导入 ArkUI/@ohos/NAPI、不持有 Store；输入为纯数据引用与标量参数。
// 几何按源数据引用 + 选择/过滤/语言/半径缓存；图层开关仅生成轻量可见层视图，不重算几何。
import { CalendarEclipseMapData } from '../state/AstronomyCalendarEvent'
import { OccultationEvent } from '../common/derive/occultationEvents'
import {
  ALL_OCCULTATION_MAP_LAYERS,
  OccultationMapLayerFlags,
  OccultationMapOverlay,
  occultationMapOverlay,
  occultationOverlayWithLayerFlags
} from '../common/derive/occultationMap'
import { buildEclipseMapScene } from '../common/derive/eclipseMapScene'
import { MapSceneComputePort, MapSceneComputeRequest, MapSceneComputeResponse } from './MapSceneComputePort'

interface SceneCacheEntry {
  scene: OccultationMapOverlay
  weight: number
}

interface PendingScene {
  requestId: number
  build: () => OccultationMapOverlay
}

const MAX_SCENE_ENTRIES: number = 16
const MAX_SCENE_WEIGHT: number = 2400000
const MAX_SOURCE_TOKENS: number = 512

function layerFlagBits(flags: OccultationMapLayerFlags): string {
  return (flags.centerlines ? '1' : '0') + (flags.bounds ? '1' : '0') +
    (flags.uncertainty ? '1' : '0') + (flags.dayNight ? '1' : '0')
}

function sceneWeight(scene: OccultationMapOverlay): number {
  let weight = 64
  for (let i = 0; i < scene.polygons.length; i++) weight += 16 + scene.polygons[i].points.length
  for (let i = 0; i < scene.polylines.length; i++) weight += 12 + scene.polylines[i].points.length
  for (let i = 0; i < scene.terminator.length; i++) weight += 12 + scene.terminator[i].points.length
  weight += scene.markers.length * 16
  return weight
}

export function eclipseMapDataToken(data: CalendarEclipseMapData | undefined): string {
  if (data === undefined) return ''
  const json = JSON.stringify(data)
  let hash = 7
  for (let i = 0; i < json.length; i++) {
    hash = (hash * 31 + json.charCodeAt(i)) >>> 0
  }
  return data.kind + '|' + json.length.toString(36) + '|' + hash.toString(36)
}

export function eclipseSceneCacheKey(controller: MapSceneController,
  data: CalendarEclipseMapData | undefined): string {
  if (data === undefined) return ''
  return 'eclipse|' + eclipseMapDataToken(data)
}

export function occultationSceneCacheKey(controller: MapSceneController,
  events: Array<OccultationEvent>, selectedId: string, filter: string,
  language: string, observerRadiusKm: number): string {
  const radius = Number.isFinite(observerRadiusKm) && observerRadiusKm > 0
    ? observerRadiusKm.toFixed(3) : '0'
  return 'occ|' + controller.identityToken(events as Object) + '|' + selectedId + '|' +
    filter.trim().toLowerCase() + '|' + language + '|' + radius
}

export class MapSceneController {
  private cache: Map<string, SceneCacheEntry> = new Map()
  private totalWeight: number = 0
  private sourceRefs: Array<Object> = []
  private sourceTokens: Array<string> = []
  private sourceCounter: number = 0
  private computePort: MapSceneComputePort | null = null
  private changeNotifier: (() => void) | null = null
  private pending: Map<string, PendingScene> = new Map()
  private nextRequestId: number = 1
  private portUnavailable: boolean = false
  private fallbackScheduled: boolean = false

  attachComputePort(port: MapSceneComputePort): void {
    this.computePort = port
    this.portUnavailable = false
    this.fallbackScheduled = false
  }

  setChangeNotifier(notifier: () => void): void {
    this.changeNotifier = notifier
  }

  identityToken(source: Object): string {
    for (let i = this.sourceRefs.length - 1; i >= 0; i--) {
      if (this.sourceRefs[i] === source) return this.sourceTokens[i]
    }
    const token = (++this.sourceCounter).toString()
    this.sourceRefs.push(source)
    this.sourceTokens.push(token)
    if (this.sourceRefs.length > MAX_SOURCE_TOKENS) {
      this.sourceRefs.splice(0, MAX_SOURCE_TOKENS / 2)
      this.sourceTokens.splice(0, MAX_SOURCE_TOKENS / 2)
    }
    return token
  }

  private touch(key: string): OccultationMapOverlay | undefined {
    const entry = this.cache.get(key)
    if (entry === undefined) return undefined
    this.cache.delete(key)
    this.cache.set(key, entry)
    return entry.scene
  }

  private store(key: string, scene: OccultationMapOverlay): OccultationMapOverlay {
    const existing = this.cache.get(key)
    if (existing !== undefined) {
      this.totalWeight -= existing.weight
      this.cache.delete(key)
    }
    const weight = sceneWeight(scene)
    this.cache.set(key, { scene: scene, weight: weight })
    this.totalWeight += weight
    this.evictIfNeeded()
    return scene
  }

  private evictIfNeeded(): void {
    while (this.cache.size > MAX_SCENE_ENTRIES || (this.totalWeight > MAX_SCENE_WEIGHT && this.cache.size > 1)) {
      const oldest = this.cache.keys().next()
      if (oldest.done === true) break
      const key = oldest.value as string
      const entry = this.cache.get(key)
      if (entry !== undefined) this.totalWeight -= entry.weight
      this.cache.delete(key)
    }
  }

  clear(): void {
    this.cache.clear()
    this.totalWeight = 0
    this.sourceRefs = []
    this.sourceTokens = []
    this.sourceCounter = 0
    this.pending.clear()
  }

  cacheSize(): number {
    return this.cache.size
  }

  private notifyChanged(): void {
    if (this.changeNotifier !== null) this.changeNotifier()
  }

  private canComputeAsync(): boolean {
    return this.computePort !== null && this.changeNotifier !== null && !this.portUnavailable
  }

  private finishPending(key: string, requestId: number, scene: OccultationMapOverlay): void {
    const pending = this.pending.get(key)
    if (pending === undefined || pending.requestId !== requestId) return
    this.pending.delete(key)
    this.store(key, scene)
    this.notifyChanged()
  }

  private failPending(key: string, requestId: number): void {
    const pending = this.pending.get(key)
    if (pending === undefined || pending.requestId !== requestId) return
    this.pending.delete(key)
    try {
      this.store(key, pending.build())
      this.notifyChanged()
    } catch (_err) {}
  }

  private requestAsync(key: string, kind: string, data: CalendarEclipseMapData | undefined,
    events: Array<OccultationEvent> | undefined, selectedId: string, filter: string,
    language: string, observerRadiusKm: number, build: () => OccultationMapOverlay): void {
    if (this.pending.has(key)) return
    const port = this.computePort
    if (port === null) return
    const requestId = ++this.nextRequestId
    this.pending.set(key, { requestId: requestId, build: build })
    const request: MapSceneComputeRequest = {
      requestId: requestId, kind: kind, data: data, events: events, selectedId: selectedId,
      filter: filter, language: language, observerRadiusKm: observerRadiusKm
    }
    try {
      port.compute(request,
        (response: MapSceneComputeResponse): void => {
          if (response.ok === true && response.scene !== undefined) {
            this.finishPending(key, requestId, response.scene)
          } else {
            this.failPending(key, requestId)
          }
        },
        (): void => {
          if (this.fallbackScheduled) return
          this.fallbackScheduled = true
          // 端口错误可能发生在首帧 build 触发的同步调用内；延后到当前渲染结束再写缓存/通知。
          setTimeout((): void => {
            this.fallbackScheduled = false
            this.portUnavailable = true
            const pending = Array.from(this.pending.entries())
            this.pending.clear()
            for (let i = 0; i < pending.length; i++) {
              try {
                this.store(pending[i][0], pending[i][1].build())
              } catch (_err) {}
            }
            if (pending.length > 0) this.notifyChanged()
          }, 0)
        })
    } catch (_err) {
      if (this.pending.get(key)?.requestId === requestId) this.pending.delete(key)
      setTimeout((): void => {
        try {
          this.store(key, build())
          this.notifyChanged()
        } catch (_err2) {}
      }, 0)
    }
  }

  eclipseScene(data: CalendarEclipseMapData | undefined): OccultationMapOverlay | undefined {
    if (data === undefined) return undefined
    const key = 'eclipse|' + eclipseMapDataToken(data)
    const hit = this.touch(key)
    if (hit !== undefined) return hit
    const build = (): OccultationMapOverlay => buildEclipseMapScene(data)
    if (this.canComputeAsync()) {
      this.requestAsync(key, 'eclipse', data, undefined, '', '', '', 0, build)
      return undefined
    }
    return this.store(key, build())
  }

  overlayScene(events: Array<OccultationEvent>, selectedId: string, filter: string,
    flags: OccultationMapLayerFlags, language: string = 'zh', observerRadiusKm: number = 0): OccultationMapOverlay | undefined {
    const baseKey = occultationSceneCacheKey(this, events, selectedId, filter, language, observerRadiusKm)
    const bits = layerFlagBits(flags)
    const allFlags = bits === '1111'
    if (!allFlags) {
      const variant = this.touch(baseKey + '|' + bits)
      if (variant !== undefined) return variant
    }
    let base = this.touch(baseKey)
    if (base === undefined) {
      const build = (): OccultationMapOverlay => occultationMapOverlay(events, selectedId, filter,
        ALL_OCCULTATION_MAP_LAYERS, language, observerRadiusKm)
      if (this.canComputeAsync()) {
        this.requestAsync(baseKey, 'overlay', undefined, events, selectedId, filter, language, observerRadiusKm, build)
        return undefined
      }
      base = this.store(baseKey, build())
    }
    if (allFlags) return base
    const filtered = occultationOverlayWithLayerFlags(base, flags)
    return this.store(baseKey + '|' + bits, filtered)
  }
}

// 共享场景缓存实例：跨卡片/预览/全屏模态与组件重挂载复用同一份派生几何。
export const mapSceneController = new MapSceneController()
