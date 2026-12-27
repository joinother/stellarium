import { CommandPort } from '../bridge/CommandPort'


// 夜间模式状态：布尔开关 + AppStorage 镜像 + 引擎/持久化桥。
// 颜色不再由本 store 提供；组件统一经 WithTheme → onWillApplyTheme → ThemeSlots 取色。

// 本地切换后等待引擎回执/回读一致的兜底窗口；覆盖两轮 requestInteractive
// 帧节拍重试（约 1.6s × 2）再加余量。只作最后防线，新旧判断以 requestEpoch 为准；
// 终态失败会立即清空该窗口，不会拖慢纠正。
const NIGHT_MODE_PENDING_GUARD_MS: number = 4000

// 非响应式运行态。NightModeStore 是 @Observed 类，ArkUI V1 的兼容模式按“对象”订阅：
// 对实例任意字段赋值都会通知读取过 nightMode 的所有 UI 元素（宿主 WithTheme /
// hostSlots、@ObjectLink 面板等）。所有对账/单飞/待定窗口/修订号都放在普通对象里，
// 写入不会触发 UI 观测；nightMode 只在值真正变化时赋值。
class NightModeRuntime {
  port: CommandPort | null = null
  persistFn: ((nightMode: boolean) => void) | null = null
  pendingNightMode: boolean | undefined = undefined
  pendingNightModeUntilMs: number = 0
  // 本地切换序号：每次 applyNightMode 递增。带旧序号的引擎快照一律丢弃，
  // 避免慢链路用切换前的值覆盖主题。
  requestEpoch: number = 0
  // 最近一次接受的引擎夜间模式修订号（推送/getState/getNightMode/setNightMode 共用），
  // 用于丢弃乱序到达的旧快照与旧回执（移除轮询后仍能保证最终一致）。
  engineRevision: number = 0
  // 一次性对账请求在途标志（前台恢复/页面重建/写回失败兜底）。
  reconcileInFlight: boolean = false
}

@Observed
export class NightModeStore {
  // 唯一响应式字段：只在值真正变化时赋值。
  nightMode: boolean = false

  private runtime: NightModeRuntime = new NightModeRuntime()

  attachPort(port: CommandPort): void {
    this.runtime.port = port
  }

  attachPersistFn(fn: (nightMode: boolean) => void): void {
    this.runtime.persistFn = fn
  }

  nightModeEpoch(): number {
    return this.runtime.requestEpoch
  }

  // 唯一提交点：清待定窗口，仅在值变化时写响应式字段/AppStorage/首帧缓存。
  private commitNightMode(actual: boolean): void {
    const rt = this.runtime
    rt.pendingNightMode = undefined
    rt.pendingNightModeUntilMs = 0
    if (this.nightMode === actual) { return }
    this.nightMode = actual
    this.persistNightMode()
  }

  // 引擎状态接收统一入口：序号守卫 + 修订号单调守卫 + 本地待定窗口。
  private acceptEngineNightMode(engineNight: boolean, requestEpoch: number, revision: number): void {
    const rt = this.runtime
    if (requestEpoch !== rt.requestEpoch) { return }
    if (revision > 0) {
      if (revision < rt.engineRevision) { return }
      if (revision > rt.engineRevision) { rt.engineRevision = revision }
    } else if (rt.engineRevision > 0) {
      // 已收到带修订号的引擎状态后，不再接受无修订号的旧快照。
      return
    }
    if (rt.pendingNightMode !== undefined) {
      const matches = engineNight === rt.pendingNightMode
      if (!matches && Date.now() < rt.pendingNightModeUntilMs) { return }
    }
    this.commitNightMode(engineNight)
  }

  // getState 快照 / 一次性对账回包（revision 缺省 0 兼容旧引擎）。
  syncNightModeFromEngine(engineNight: boolean, requestEpoch: number, revision: number = 0): void {
    this.acceptEngineNightMode(engineNight, requestEpoch, revision)
  }

  // 原生事件推送（Qt 线程 → NAPI thread-safe function → ArkTS UI 线程）。
  onEngineNightModeEvent(engineNight: boolean, revision: number): void {
    this.acceptEngineNightMode(engineNight, this.runtime.requestEpoch, revision)
  }

  // 夜间模式写回：用带回执的交互请求，失败自动重试一次，避免首击命令丢失。
  private sendNightMode(enabled: boolean, allowRetry: boolean, epoch: number): void {
    const port = this.runtime.port
    if (port === null) return
    // 参数后缀让桥的 consume-on-read 缓存键带上本次切换序号：旧的同名回执
    // （如 ON→OFF→ON 中第一次 ON 的 true）不会再被后续请求消费。
    const payload = (enabled ? 'true' : 'false') + '|' + epoch.toString()
    port.requestInteractive('setNightMode', payload, (r) => {
      const rt = this.runtime
      if (epoch !== rt.requestEpoch) return
      const revision = typeof r.nightModeRevision === 'number' ? r.nightModeRevision : 0
      if ((revision > 0 && revision < rt.engineRevision) || (revision <= 0 && rt.engineRevision > 0)) {
        // 更新的引擎事件已到达：丢弃旧回执，改为一次单飞对账。
        rt.pendingNightMode = undefined
        rt.pendingNightModeUntilMs = 0
        this.reconcileFromEngine()
        return
      }
      if (revision > rt.engineRevision) { rt.engineRevision = revision }
      this.commitNightMode(r.night === true)
    }, () => {
      const rt = this.runtime
      if (epoch !== rt.requestEpoch) return
      if (allowRetry) {
        this.sendNightMode(enabled, false, epoch)
      } else {
        // 终态失败：放开待定窗口，让引擎回报成为唯一权威值；无轮询兜底后
        // 立即做一次单飞对账，避免乐观值永久停留在错误状态。
        rt.pendingNightMode = undefined
        rt.pendingNightModeUntilMs = 0
        this.reconcileFromEngine()
      }
    })
  }

  applyNightMode(enabled: boolean, persist: boolean): void {
    const rt = this.runtime
    const epoch = ++rt.requestEpoch
    rt.pendingNightMode = enabled
    rt.pendingNightModeUntilMs = Date.now() + NIGHT_MODE_PENDING_GUARD_MS
    if (this.nightMode !== enabled) {
      this.nightMode = enabled
      AppStorage.setOrCreate('stellariumNightMode', enabled)
    }
    if (persist) { this.persistNightMode() }
    this.sendNightMode(enabled, true, epoch)
  }

  // 一次性引擎对账（前台恢复/页面重建/写回失败兜底；不挂定时器、无周期节流）。
  reconcileFromEngine(): void {
    const rt = this.runtime
    const port = rt.port
    if (port === null || rt.reconcileInFlight) return
    rt.reconcileInFlight = true
    const epoch = rt.requestEpoch
    port.requestInteractive('getNightMode', '', (r) => {
      rt.reconcileInFlight = false
      if (r.ok === true && r.night !== undefined) {
        const revision = typeof r.nightModeRevision === 'number' ? r.nightModeRevision : 0
        this.syncNightModeFromEngine(r.night === true, epoch, revision)
      }
    }, () => {
      rt.reconcileInFlight = false
    })
  }

  persistNightMode(): void {
    // 夜间模式是引擎行为，权威值是 config.ini 的 viewing/flag_night（由 C++ setter 写入）。
    // 这里只更新首帧主题缓存，不写 UI 设置 JSON，避免形成第二个权威源。
    AppStorage.setOrCreate('stellariumNightMode', this.nightMode)
    const persistFn = this.runtime.persistFn
    if (persistFn) { persistFn(this.nightMode) }
  }

}
