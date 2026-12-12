// 观测记录复现控制器：把一条记录转换为 replayObservation 原生命令，
// 收口面板关闭/星图刷新/顶部提示/临时轨道退出条。只依赖 CommandPort 与宿主 hooks。

import { CommandPort } from '../bridge/CommandPort'
import { ObservationLogEntry, StellariumBridgeResponse } from '../common/types/StellariumTypes'
import { buildObservationReplayPayload } from '../common/derive/observationReplay'
import { observationTargetIsSatellite } from '../common/derive/observationInput'
import { I18n } from './I18n'

export interface ObservationReplayHostHooks {
  // 关闭观测面板，让星图回到前台。
  closePanel(): void
  // 原生已改变地点/时间/选中对象；刷新时间栏、地点栏与天象数据。
  refreshContext(): void
  flashHint(text: string): void
  // 卫星警告文案较长，需要比普通操作提示更长的展示时间。
  flashHintFor(text: string, durationMs: number): void
  // 有临时回放轨道时显示常驻“复现中”退出条。
  showReplayBanner(label: string): void
  hideReplayBanner(): void
}

export class ObservationReplayController {
  private commands: CommandPort | null = null
  private hooks: ObservationReplayHostHooks | null = null
  private running: boolean = false
  private bannerTimer: number = -1

  attach(commands: CommandPort, hooks: ObservationReplayHostHooks): void {
    this.commands = commands
    this.hooks = hooks
  }

  replay(entry: ObservationLogEntry): boolean {
    const hooks = this.hooks
    const commands = this.commands
    if (hooks === null || commands === null) return false
    const payload = buildObservationReplayPayload(entry)
    if (payload === null) {
      hooks.flashHint(I18n.t('obs_replay_missing_context'))
      return false
    }
    if (this.running) return false
    this.running = true
    const satellite = observationTargetIsSatellite(entry.type, entry.objtype)
    commands.requestWhenReady('replayObservation', JSON.stringify(payload),
      (raw: StellariumBridgeResponse): void => {
        this.running = false
        if (raw.ok !== true) {
          hooks.flashHint(I18n.t('obs_replay_failed'))
          return
        }
        hooks.closePanel()
        hooks.refreshContext()
        // 原生只要成功用记录 TLE 建了回放卫星，就显示常驻退出条并按轨道
        // 提示；类型字符串缺失不应把已绘制的轨道说成普通复现。
        if (raw.satelliteOrbit === true) {
          hooks.showReplayBanner(this.entryLabel(entry))
          this.startBannerWatch()
          hooks.flashHintFor(I18n.t('obs_replay_satellite_tle'), 6000)
          return
        }
        // 普通复现或无效 TLE 会清掉上一条临时轨道；旧退出条也要收起。
        this.finishBanner()
        if (satellite) {
          hooks.flashHintFor(I18n.t('obs_replay_satellite_no_tle'), 6000)
          return
        }
        hooks.flashHint(I18n.t('obs_replay_done'))
      },
      (): void => {
        this.running = false
        hooks.flashHint(I18n.t('obs_replay_failed'))
      }, 0, 200, 60)
    return true
  }

  // 退出条按钮：清掉临时轨道并收起退出条。
  endReplay(): void {
    this.clearTransient()
  }

  // 离开复现上下文（返回观测面板、应用切后台）时丢弃临时回放卫星。
  // 复现命令本身也会在开始时清掉上一条，避免无 TLE 记录留下旧轨道。
  clearTransient(): void {
    const commands = this.commands
    if (commands === null || this.running) return
    commands.fire('clearReplayObservation', '')
    this.finishBanner()
  }

  // 宿主页面销毁：只停轮询，不再向正在拆除的引擎发命令。
  dispose(): void {
    this.stopBannerWatch()
  }

  private entryLabel(entry: ObservationLogEntry): string {
    if (entry.nameI18n.length > 0) return entry.nameI18n
    if (entry.name.length > 0) return entry.name
    return entry.designation
  }

  // 原生在时间/地点离开记录上下文时会自动清理临时轨道；这里每秒读一次
  // active 状态，让退出条跟随原生生命周期消失（同时覆盖 CLI 改时间的场景）。
  private startBannerWatch(): void {
    this.stopBannerWatch()
    this.bannerTimer = setInterval((): void => {
      const commands = this.commands
      if (commands === null) {
        this.finishBanner()
        return
      }
      commands.requestInteractive('getReplayObservationState', '',
        (raw: StellariumBridgeResponse): void => {
          if (raw.ok !== true || raw.active !== true) this.finishBanner()
        },
        (): void => {})
    }, 1000) as number
  }

  private finishBanner(): void {
    this.stopBannerWatch()
    const hooks = this.hooks
    if (hooks !== null) hooks.hideReplayBanner()
  }

  private stopBannerWatch(): void {
    if (this.bannerTimer >= 0) {
      clearInterval(this.bannerTimer)
      this.bannerTimer = -1
    }
  }
}
