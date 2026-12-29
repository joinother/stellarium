import { CommandPort } from '../bridge/CommandPort'
import { AstronomyCalendarEvent } from '../state/AstronomyCalendarEvent'
import { StellariumBridgeResponse } from '../common/types/StellariumTypes'
import { I18n } from './I18n'
import {
  CalendarCardRoute,
  calendarRouteCardinalAltAz,
  calendarRouteSatelliteId,
  decideCalendarLandingTiming,
  isCalendarOccultationKind,
  isCalendarSatelliteTransitKind
} from '../common/derive/calendarLanding'
import { satelliteLiveRisingHint } from '../common/derive/satellitePass'

// 天象卡片/通知/推送的「星图落地」分支：选星、居中、时间跳转、卫星实时窗口与横幅。
// 宿主提供面板/横幅/存储写回动作；控制器只做分支编排，不 import ArkUI。
export interface CalendarLandingHostHooks {
  clearRoute(): void
  closePanelsAndShowSky(): void
  setPendingCalendarEvent(json: string): void
  openPanel(panel: string): void
  refreshState(): void
  flashHint(text: ResourceStr): void
  dismissLandingBanner(): void
  setConfigTab(tab: number): void
  setSatelliteHints(): void
  enableSatelliteOrbitLines(): void
  auroraEnabled(): boolean
  enableAurora(): void
  applySelectedObject(response: StellariumBridgeResponse): void
  toggleGyroscope(enabled: boolean): void
  gyroscopeEnabled(): boolean
  setLandingBannerTitle(title: string): void
  observerPlanet(): string
  setObserverPlanet(name: string, after: () => void): void
  calendarShowMonth(): void
  calendarLoadMonth(year: number, month: number): void
  setCalendarActionMessage(message: string): void
  applyCalendarCategory(category: string): void
  syncRemoteCalendarFeed(force: boolean): void
  prepareAstroRoute(tab: number, posMode: number): void
  applyAstroRoute(tab: number, posMode: number): void
  animateAstro(targetJd: number, title: string, after: () => void): void
  schedule(delayMs: number, action: () => void): void
  refreshDockClock(): void
  syncSimulatedDateLabel(jd: number): void
  resetRateToRealTime(): void
  hasLandingTimeShift(): boolean
  setLandingTimeShift(value: boolean): void
  showLandingBanner(title: string, source: string, target: string, shifted: boolean,
    eventId: string, eventAtIso: string): void
  handleSatelliteLiveView(eventId: string, satId: string, eventAtMs: number, source: string): void
  handleSatelliteTransitLanding?(eventId: string, kind: string, targetJd: number,
    eventAtMs: number, source: string): void
  handleOccultationLanding?(eventId: string, kind: string, targetJd: number,
    eventAtMs: number, source: string): void
}

export class CalendarLandingController {
  private port: CommandPort | null = null
  private hooks: CalendarLandingHostHooks | null = null

  attach(port: CommandPort, hooks: CalendarLandingHostHooks): void {
    this.port = port
    this.hooks = hooks
  }

  private requirePort(): CommandPort {
    const port = this.port
    if (port === null) throw new Error('CalendarLandingController not attached')
    return port
  }

  private requireHooks(): CalendarLandingHostHooks {
    const hooks = this.hooks
    if (hooks === null) throw new Error('CalendarLandingController not attached')
    return hooks
  }

  handle(card: CalendarCardRoute, events: AstronomyCalendarEvent[]): void {
    const hooks = this.requireHooks()
    const port = this.requirePort()
    hooks.clearRoute()
    hooks.setPendingCalendarEvent('')
    hooks.closePanelsAndShowSky()

    const target = card.target
    const kind = card.kind
    const landingSource = card.landingSource
    const landingTitle = card.landingTitle
    const eventId = card.eventId
    const eventAtIso = card.eventAtIso
    const eventAtMs = card.eventAtMs
    const targetJd = card.targetJd
    const hasValidTargetJd = Number.isFinite(targetJd) && targetJd > 0
    if (isCalendarSatelliteTransitKind(kind)) {
      // Occultation/transit reminders must enter the unified saved-site transit preview,
      // never the Sun/Moon object selection or the satellite-pass live-view branch.
      if (hooks.handleSatelliteTransitLanding !== undefined) {
        hooks.handleSatelliteTransitLanding(eventId, kind, targetJd, eventAtMs, landingSource)
      } else {
        hooks.flashHint(I18n.getLanguage().startsWith('zh')
          ? '请从天象日历打开该凌掩事件查看星图。'
          : 'Open this transit from the astronomy calendar to view it in the sky.')
      }
      return
    }
    if (isCalendarOccultationKind(kind)) {
      if (hooks.handleOccultationLanding !== undefined) {
        hooks.handleOccultationLanding(eventId, kind, targetJd, eventAtMs, landingSource)
      } else {
        hooks.flashHint(I18n.getLanguage().startsWith('zh')
          ? '请从天象日历打开该掩星事件查看星图。'
          : 'Open this occultation from the astronomy calendar to view it in the sky.')
      }
      return
    }
    const satId = calendarRouteSatelliteId(eventId, target)
    const isSatelliteLanding = card.panel === 'satellites' || kind === 'satellite-pass'
    const cardinalAltAz = calendarRouteCardinalAltAz(target)
    const searchArg = cardinalAltAz.length > 0 ? ''
      : ((isSatelliteLanding && satId.length > 0) ? `object|Satellite|${satId}` : target)

    if (isSatelliteLanding) {
      hooks.setSatelliteHints()
      // 不按 store 默认值门控：冷启动 store 的 satOrbitLines=true 可能只是默认值，
      // 引擎里的轨道开关实际为关。无条件发一次幂等开启命令。
      hooks.enableSatelliteOrbitLines()
    } else if (kind === 'aurora-alert' && !hooks.auroraEnabled()) {
      hooks.enableAurora()
    }

    const focusTarget = (liveRisingHint: string): void => {
      if (searchArg.length > 0) {
        port.requestInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
          hooks.applySelectedObject(response)
          if (isSatelliteLanding && landingTitle.length === 0 &&
            typeof response.name === 'string' && response.name.trim().length > 0) {
            hooks.setLandingBannerTitle('卫星过境 · ' + response.name.trim())
          }
          const satelliteHidden = isSatelliteLanding && response.found !== false &&
            response.displayed === false
          if (satelliteHidden) {
            hooks.flashHint(I18n.getLanguage().startsWith('zh')
              ? '该卫星当前未在星图中显示，请在卫星面板开启显示'
              : 'This satellite is hidden in the sky; enable it in the Satellites panel')
          }
          if (kind === 'find') {
            hooks.toggleGyroscope(true)
            hooks.refreshState()
            return
          }
          if (!hooks.gyroscopeEnabled() && response.found !== false) {
            port.requestInteractive('moveToSelected', '', () => {
              if (!satelliteHidden && isSatelliteLanding && response.aboveHorizon === false) {
                hooks.flashHint(liveRisingHint.length > 0
                  ? liveRisingHint
                  : (I18n.getLanguage().startsWith('zh')
                    ? '该卫星当前位于地平线以下，可点击下方详情预演下次过境'
                    : 'Satellite is currently below the horizon; open details to preview its next pass'))
              }
              hooks.refreshState()
            })
          } else {
            if (isSatelliteLanding && response.found === false) {
              hooks.flashHint(I18n.getLanguage().startsWith('zh')
                ? '未找到该卫星或目录尚未就绪，请稍后重试'
                : 'Satellite not found or catalogue not ready; please try again')
            }
            if (response.found === false && landingSource === 'push') {
              hooks.calendarShowMonth()
              hooks.applyCalendarCategory('dynamic')
              const at = Number.isFinite(eventAtMs) ? eventAtMs : Date.now()
              const date = new Date(at)
              if (eventId.length > 0) {
                hooks.setPendingCalendarEvent(JSON.stringify({
                  eventId: eventId,
                  eventAt: at,
                  kind: kind,
                  target: target,
                  landingSource: 'push',
                  waitingRemote: true
                }))
              }
              hooks.calendarLoadMonth(date.getFullYear(), date.getMonth() + 1)
              hooks.syncRemoteCalendarFeed(true)
              hooks.openPanel('calendar')
            }
            hooks.refreshState()
          }
        })
        return
      }
      if (cardinalAltAz.length > 0 && !hooks.gyroscopeEnabled()) {
        port.fire('moveToAltAz', cardinalAltAz)
        hooks.refreshState()
        return
      }
      if (kind === 'find') hooks.toggleGyroscope(true)
      hooks.refreshState()
    }

    const targetMsForMatch = Number.isFinite(eventAtMs)
      ? eventAtMs
      : (hasValidTargetJd ? (targetJd - 2440587.5) * 86400000 : NaN)
    const matchedSatPass = isSatelliteLanding
      ? events.find((ev: AstronomyCalendarEvent) =>
          ev.kind === 'satellite-pass' && (ev.id === eventId ||
            (satId.length > 0 && ev.satCatalogId === satId && Number.isFinite(targetMsForMatch) &&
              Math.abs(ev.at - targetMsForMatch) < 3600000)))
      : undefined
    const satEndMs = matchedSatPass?.satEndAt
    const nowMs = Date.now()
    const timing = decideCalendarLandingTiming(landingSource, isSatelliteLanding,
      hasValidTargetJd, targetJd, eventAtMs, nowMs,
      matchedSatPass?.satStartAt, satEndMs)
    const targetMs = timing.targetMs
    const liveRisingHint = timing.satInLiveWindow
      ? satelliteLiveRisingHint(nowMs, matchedSatPass?.satStartAt, targetMs, I18n.getLanguage().startsWith('zh'))
      : ''

    const runSkyLanding = (): void => {
      if (timing.shouldShiftTime) {
        port.requestInteractive('setJD', targetJd.toString(), () => {
          hooks.refreshDockClock()
          hooks.syncSimulatedDateLabel(targetJd)
          focusTarget('')
        })
        return
      }
      if (timing.notificationExpired) {
        hooks.flashHint(I18n.getLanguage().startsWith('zh')
          ? '该提醒事件已过，当前显示实时星空'
          : 'This reminder has passed; showing live sky')
      }
      if (hooks.hasLandingTimeShift()) {
        hooks.setLandingTimeShift(false)
        port.requestInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
          hooks.resetRateToRealTime()
          hooks.refreshDockClock()
          focusTarget(liveRisingHint)
        })
      } else {
        focusTarget(liveRisingHint)
      }
    }

    const targetPlanet = card.observerPlanet.trim()
    const currentPlanet = hooks.observerPlanet()
    if (targetPlanet.length > 0 && targetPlanet.toLowerCase() !== currentPlanet.toLowerCase()) {
      hooks.setObserverPlanet(targetPlanet, runSkyLanding)
    } else {
      runSkyLanding()
    }

    const fallbackTitle = landingTitle.length > 0
      ? landingTitle
      : (isSatelliteLanding ? ('卫星过境 · ' + target) : target)
    hooks.showLandingBanner(fallbackTitle,
      landingSource.length > 0 ? landingSource : (isSatelliteLanding ? 'reminder' : 'card'),
      target, timing.shouldShiftTime, eventId, eventAtIso)
    if (timing.satInLiveWindow) {
      hooks.handleSatelliteLiveView(eventId, satId, targetMs, landingSource)
    }
  }

  // 通知设置直达：关闭落地横幅并打开设置面板。
  handleNotificationSettings(): void {
    const hooks = this.requireHooks()
    hooks.clearRoute()
    hooks.setPendingCalendarEvent('')
    hooks.dismissLandingBanner()
    hooks.setConfigTab(-1)
    hooks.openPanel('settings')
  }

  // 天象日历面板落地：定位事件月份、按推送类别切换筛选；缺事件信息时给出列表提示。
  handleCalendar(card: CalendarCardRoute): void {
    const hooks = this.requireHooks()
    hooks.clearRoute()
    hooks.setPendingCalendarEvent('')
    const at = card.eventAtMs
    const id = card.eventId
    hooks.calendarShowMonth()
    if (id.length > 0 && Number.isFinite(at)) {
      const date = new Date(at)
      hooks.setPendingCalendarEvent(JSON.stringify({
        eventId: id,
        eventAt: at,
        kind: card.kind,
        target: card.target,
        landingSource: card.landingSource,
        waitingRemote: card.landingSource === 'push'
      }))
      hooks.calendarLoadMonth(date.getFullYear(), date.getMonth() + 1)
    } else if (card.landingSource === 'push') {
      const now = new Date()
      hooks.calendarLoadMonth(now.getFullYear(), now.getMonth() + 1)
    } else if (id.length > 0 || card.hasEventAt) {
      hooks.setCalendarActionMessage(I18n.getLanguage().startsWith('zh')
        ? '通知缺少有效事件信息，请查看天象列表。' : 'This notification has incomplete event details. Please check the event list.')
    }
    if (card.landingSource === 'push') {
      const category = calendarCategoryFor(card.kind)
      if (category.length > 0) hooks.applyCalendarCategory(category)
      hooks.syncRemoteCalendarFeed(true)
      if (card.landingTitle.length > 0) hooks.flashHint(card.landingTitle)
    }
    hooks.openPanel('calendar')
  }

  // 天文计算面板落地：先写入页签/坐标模式，再按事件时刻做时间过渡，最后选中页签并加载数据。
  handleAstro(card: CalendarCardRoute): void {
    const hooks = this.requireHooks()
    hooks.clearRoute()
    hooks.setPendingCalendarEvent('')
    const tab = card.tab
    const posMode = card.positionMode
    hooks.prepareAstroRoute(tab, posMode)
    hooks.openPanel('astro')
    const apply = (): void => { hooks.applyAstroRoute(tab, posMode) }
    if (Number.isFinite(card.targetJd) && card.targetJd > 0) {
      const title = card.landingTitle.length > 0 ? card.landingTitle : '太阳系日心轨盘'
      hooks.animateAstro(card.targetJd, title, () => { hooks.schedule(200, apply) })
    } else {
      hooks.schedule(260, apply)
    }
  }
}

function calendarCategoryFor(kind: string): string {
  if (kind === 'spaceflight' || kind === 'rocket') return 'rocket'
  if (kind === 'comet-alert' || kind === 'aurora-alert' || kind === 'transient') return 'dynamic'
  if (kind === 'meteor-peak') return 'meteor'
  if (isCalendarOccultationKind(kind)) return 'occultation'
  return ''
}
