import { CommandPort } from '../bridge/CommandPort'
import { StellariumBridgeResponse } from '../pages/StellariumTypes'
import { zhNameOf, zhType } from '../common/derive/labels'
import { clamp, distance } from '../common/derive/astro'

interface SkyHoverPickCandidate {
  name?: string
  englishName?: string
  type?: string
  objectType?: string
  magnitude?: number
}

interface SkyHoverProbeResponse extends StellariumBridgeResponse {
  pickCandidates?: SkyHoverPickCandidate[]
}

// 悬停探针：260ms 防抖、单飞保护、200ms 静止复检与浮标几何估算。
// 动画状态和“是否点在 UI 上”的宿主命中测试经 hooks 注入；控制器不 import ArkUI。
export interface SkyHoverHostHooks {
  isPeekVisible(): boolean
  setPeekVisible(visible: boolean): void
  peekName(): string
  setPeekName(name: string): void
  peekMeta(): string
  setPeekMeta(meta: string): void
  setPeekPosition(x: number, y: number): void
  skyWidth(): number
  skyHeight(): number
  blocked(): boolean
  skyDragging(): boolean
  isUiPoint(x: number, y: number): boolean
  selectedName(): string
  infoWindowVisible(): boolean
}

export class SkyHoverController {
  private port: CommandPort
  private hooks: SkyHoverHostHooks
  private debounceTimer: number = -1
  private refreshTimer: number = -1
  private probeInFlight: boolean = false
  private reqSeq: number = 0
  private anchorX: number = -1000
  private anchorY: number = -1000

  constructor(port: CommandPort, hooks: SkyHoverHostHooks) {
    this.port = port
    this.hooks = hooks
  }

  // 取消防抖与复检，但不改动当前浮标可见性。
  cancelPending(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer)
      this.debounceTimer = -1
    }
    this.stopRefresh()
  }

  // 完整清理：使在途回包失效、取消定时器并隐藏浮标。
  clear(): void {
    this.reqSeq += 1
    this.cancelPending()
    if (this.hooks.isPeekVisible()) {
      this.hooks.setPeekVisible(false)
    }
  }

  stopRefresh(): void {
    if (this.refreshTimer >= 0) {
      clearInterval(this.refreshTimer)
      this.refreshTimer = -1
    }
    this.probeInFlight = false
  }

  handleMove(x: number, y: number): void {
    const hooks = this.hooks
    if (hooks.blocked() || hooks.skyWidth() <= 0 || hooks.skyHeight() <= 0) {
      this.clear()
      return
    }
    if (hooks.isPeekVisible() && distance(x, y, this.anchorX, this.anchorY) > 16) {
      hooks.setPeekVisible(false)
      this.stopRefresh()
    }
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer)
      this.debounceTimer = -1
    }
    const probeX = Math.round(x)
    const probeY = Math.round(y)
    const seq = ++this.reqSeq
    this.stopRefresh()
    this.debounceTimer = setTimeout(() => {
      this.debounceTimer = -1
      this.probeAt(probeX, probeY, seq, false)
    }, 260) as number
  }

  private startRefresh(probeX: number, probeY: number, seq: number): void {
    if (this.refreshTimer >= 0) return
    this.refreshTimer = setInterval(() => {
      const hooks = this.hooks
      const onUi = hooks.isUiPoint(probeX, probeY)
      if (seq !== this.reqSeq || !hooks.isPeekVisible() || hooks.blocked() || onUi) {
        this.stopRefresh()
        if (hooks.isPeekVisible() && (hooks.skyDragging() || onUi)) {
          hooks.setPeekVisible(false)
        }
        return
      }
      this.probeAt(probeX, probeY, seq, true)
    }, 200) as number
  }

  private probeAt(probeX: number, probeY: number, seq: number, isRefresh: boolean): void {
    const hooks = this.hooks
    if (isRefresh && this.probeInFlight) return
    if (seq !== this.reqSeq || hooks.blocked() || hooks.isUiPoint(probeX, probeY)) return
    this.probeInFlight = true
    const payload = probeX.toString() + '|' + probeY.toString() + '|' +
      Math.round(hooks.skyWidth()).toString() + '|' + Math.round(hooks.skyHeight()).toString() + '|mouse'
    this.port.requestInteractive('probeSelectAt', payload, (raw: StellariumBridgeResponse) => {
      this.probeInFlight = false
      if (seq !== this.reqSeq || hooks.blocked() || hooks.isUiPoint(probeX, probeY)) return
      const r = raw as SkyHoverProbeResponse
      const list = r.pickCandidates
      if (r.ok !== true || r.found !== true || list === undefined || list.length === 0) {
        hooks.setPeekVisible(false)
        this.stopRefresh()
        return
      }
      const first = list[0]
      const rawName = (first.name && first.name.trim().length > 0)
        ? first.name.trim()
        : (first.englishName ? first.englishName.trim() : '')
      if (rawName.length === 0) {
        hooks.setPeekVisible(false)
        this.stopRefresh()
        return
      }
      // 已选中并展开详情卡的同一天体不再重复叠加微预览气泡。
      if (hooks.infoWindowVisible() &&
        (hooks.selectedName() === rawName ||
          (first.englishName !== undefined && hooks.selectedName() === first.englishName))) {
        hooks.setPeekVisible(false)
        this.stopRefresh()
        return
      }
      const displayName = zhNameOf(rawName)
      const typeLabel = zhType((first.type && first.type.length > 0) ? first.type : (first.objectType ?? ''))
      let meta = typeLabel
      if (typeof first.magnitude === 'number' && Number.isFinite(first.magnitude) && first.magnitude < 30) {
        const magText = first.magnitude.toFixed(1) + ' 等'
        meta = meta.length > 0 ? (meta + ' · ' + magText) : magText
      }
      this.anchorX = probeX
      this.anchorY = probeY
      if (hooks.peekName() !== displayName) hooks.setPeekName(displayName)
      if (hooks.peekMeta() !== meta) hooks.setPeekMeta(meta)
      // 按中英文字符宽度估算浮标宽度，近右缘时翻到光标左侧，避免长星名被窗口右缘挤裁。
      const width = hooks.skyWidth()
      const height = hooks.skyHeight()
      const maxTextW = Math.min(340, Math.max(200, width - 48))
      let nameEst = 0
      for (let i = 0; i < displayName.length; i++) {
        nameEst += displayName.charCodeAt(i) > 255 ? 13.0 : 7.8
      }
      let metaEst = 0
      for (let i = 0; i < meta.length; i++) {
        metaEst += meta.charCodeAt(i) > 255 ? 11.0 : 6.6
      }
      const estPillW = Math.min(maxTextW + 36, Math.max(104, Math.max(nameEst, metaEst) + 38))
      const preferRightX = probeX + 16
      const rawX = (preferRightX + estPillW <= width - 12) ? preferRightX : (probeX - estPillW - 14)
      hooks.setPeekPosition(
        clamp(rawX, 12, Math.max(12, width - estPillW - 12)),
        clamp(probeY - 48, 14, Math.max(14, height - 108)))
      hooks.setPeekVisible(true)
      this.startRefresh(probeX, probeY, seq)
    }, () => {
      this.probeInFlight = false
    })
  }
}
