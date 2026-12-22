import { notificationText } from './NotificationText'
import { common } from '@kit.AbilityKit'
import preferences from '@ohos.data.preferences'
import { AstronomyNotificationService } from '../qability/AstronomyNotificationService'
import { AstronomyReminderService, AstronomyReminderRequest, AstronomyReminderResult } from '../qability/AstronomyReminderService'
import { AstronomyQuietHours, AstronomyReminderPreferences, NotificationPreferenceSnapshot, validNotificationPreferences, validServiceId } from '../qability/AstronomyNotificationPolicy'
import { hasCurrentPrivacyConsent, invalidatePrivacyConsentCache, primePrivacyConsentCache } from '../qability/PrivacyConsent'
import { NotificationStore } from '../state/NotificationStore'
import { AstronomyCalendarEvent } from '../state/AstronomyCalendarEvent'
import { AstronomyCalendarReminderResult } from './AstronomyCalendarController'
import { AstronomySubscriptionCategory, AstronomySubscriptionFeed, subscriptionCandidates } from '../qability/AstronomySubscriptionPolicy'
import {
  NotificationTimingMode,
  NotificationTopicId,
  SUBSCRIPTION_PRESETS,
  SubscriptionPresetDefinition,
  SubscriptionPresetId,
  SubscriptionTopicFlags,
  hasAnyAstronomyTopic,
  normalizeCanonicalEventId,
  normalizeTimingMode,
  resolveReminderTimingPlan
} from '../qability/AstronomyNotificationTiming'
import { normalizeObserverRegionId } from '../state/ObserverRegionScope'
import { CalendarSubscriptionMapping } from '../state/AstronomyCalendarFilter'
import { MoonPhaseItem, SeasonEvent } from '../common/types/StellariumTypes'
import { MeteorShowerItem } from '../common/types/MainWindowModels'
import { ROCKET_LAUNCH_FEATURE_ENABLED } from '../common/config/OhosFeatureFlags'
import { isSatelliteTransitKind } from '../common/derive/satelliteTransitCalendar'

export interface SyncedWidgetReminderEntry {
  eventId: string
  reminderId: number
  source?: string
}

export interface CloudPushSyncPayload {
  notificationEnabled: boolean
  topicRocket: boolean
  topicTransient: boolean
  topicMeteor: boolean
  topicSatellite?: boolean
  topicPlanet: boolean
  topicMoon: boolean
  localReminderUnavailable?: boolean
  localSatelliteCoveredUntilMs?: number
  highlightOnly: boolean
  timingMode: string
  passLeadMinutes?: number
  dndEnabled: boolean
  dndSatelliteOnly: boolean
  dndStartMinutes: number
  dndEndMinutes: number
  coarseLat?: number
  coarseLon?: number
  language: string
}

export interface CloudPushSyncOutcome {
  ok: boolean
  subscribed: boolean
  skipped?: boolean
  statusText: string
  token?: string
}

export interface NotificationHostHooks {
  loadSubscriptionEvents?(category: AstronomySubscriptionCategory, from: number, until: number): Promise<AstronomySubscriptionFeed>
  syncCloudPush?(payload: CloudPushSyncPayload): Promise<CloudPushSyncOutcome>
  language?(): string
  canInteract?(): boolean
  openCalendar?(): void
  syncWidgetReminders?(activeEntries: SyncedWidgetReminderEntry[]): void
  readWidgetRemindedEntries?(): SyncedWidgetReminderEntry[]
  flashHint(text: ResourceStr): void
  hostContext(): common.UIAbilityContext
  almanacSolarTerms(): SeasonEvent[]
  loadAlmanac(): void
  moonPhases(): MoonPhaseItem[]
  loadMoonPhases(): void
  meteorShowers(): MeteorShowerItem[]
  loadMeteorShowers(): void
  observerLatitude?(): number
  observerLongitude?(): number
  bortleScale?(): number
}

export class NotificationController {
  private store: NotificationStore
  private hooks: NotificationHostHooks
  private preferenceQueue: Promise<void> = Promise.resolve()
  private preferenceLoad: Promise<void> | undefined = undefined
  private preferenceWrites: number = 0
  private savedPreferences: NotificationPreferenceSnapshot | undefined = undefined
  private subscriptionRun: Promise<void> | undefined = undefined
  private subscriptionRevision: number = 0
  private subscriptionRequested: boolean = false
  private pendingCategories: Set<AstronomySubscriptionCategory> = new Set()
  private reconcileDebounceTimer: number = -1
  private widgetSyncTimer: number = -1
  private cloudPushSyncTimer: number = -1
  private localReminderPermissionDenied: boolean = false
  private localSatelliteCoveredUntilMs: number = 0

  private canInteract(): boolean {
    try { return this.hooks.canInteract?.() ?? true } catch (error) { return false }
  }

  constructor(store: NotificationStore, hooks: NotificationHostHooks) {
    this.store = store
    this.hooks = hooks
    AstronomyReminderService.configure(hooks.hostContext())
    this.savedPreferences = this.snapshot()
  }

  private snapshot(): NotificationPreferenceSnapshot {
    return {
      astronomyEventsEnabled: this.store.astronomyEventsEnabled, dndEnabled: this.store.dndEnabled,
      dndSatelliteOnly: this.store.dndSatelliteOnly,
      satellitePassEnabled: this.store.satellitePassEnabled, digestEnabled: this.store.digestEnabled,
      subscriptionsVersion: 1,
      dndStartMinutes: this.store.dndStartMinutes, dndEndMinutes: this.store.dndEndMinutes,
      passLeadMinutes: this.store.passLeadMinutes,
      topicMeteor: this.store.topicMeteor,
      topicPlanet: this.store.topicPlanet,
      topicMoon: this.store.topicMoon,
      topicSolarTerm: this.store.topicSolarTerm,
      topicRocket: ROCKET_LAUNCH_FEATURE_ENABLED ? this.store.topicRocket : false,
      topicTransient: this.store.topicTransient,
      inAppSatellitePassAlertEnabled: this.store.inAppSatellitePassAlertEnabled,
      highlightOnly: this.store.subscriptionHighlightOnly,
      timingMode: normalizeTimingMode(this.store.timingMode),
      regionId: normalizeObserverRegionId(this.store.regionId)
    }
  }

  private applyPreferences(value: NotificationPreferenceSnapshot): void {
    this.store.astronomyEventsEnabled = value.astronomyEventsEnabled
    this.store.satellitePassEnabled = value.satellitePassEnabled === true
    this.store.digestEnabled = value.digestEnabled === true
    this.store.topicMeteor = value.topicMeteor !== undefined ? value.topicMeteor : value.astronomyEventsEnabled
    this.store.topicPlanet = value.topicPlanet !== undefined ? value.topicPlanet : value.astronomyEventsEnabled
    this.store.topicMoon = value.topicMoon !== undefined ? value.topicMoon : value.astronomyEventsEnabled
    this.store.topicSolarTerm = value.topicSolarTerm !== undefined ? value.topicSolarTerm : value.astronomyEventsEnabled
    this.store.topicRocket = ROCKET_LAUNCH_FEATURE_ENABLED && value.topicRocket === true
    this.store.topicTransient = value.topicTransient === true
    this.store.inAppSatellitePassAlertEnabled = value.inAppSatellitePassAlertEnabled !== false
    this.store.subscriptionHighlightOnly = value.highlightOnly === true
    this.store.timingMode = normalizeTimingMode(value.timingMode)
    // 通知暂时专注当前地球观测位置，统一跟随当前位置（避免旧自定义区域残留）
    this.store.regionId = 'follow'
    this.store.dndEnabled = value.dndEnabled
    this.store.dndSatelliteOnly = value.dndSatelliteOnly !== false
    this.store.dndStartMinutes = value.dndStartMinutes
    this.store.dndEndMinutes = value.dndEndMinutes
    this.store.passLeadMinutes = value.passLeadMinutes
  }

  public loadPreferences(): Promise<void> {
    if (this.preferenceLoad !== undefined) return this.preferenceLoad
    this.preferenceLoad = this.readPreferences().finally(() => { this.preferenceLoad = undefined })
    return this.preferenceLoad
  }

  private async readPreferences(): Promise<void> {
    if (this.store.notificationPreferencesLoaded) return
    try {
      const settings = await preferences.getPreferences(this.hooks.hostContext(), { name: 'stellarium_astronomy_reminders' })
      const stored = await settings.get('manual_preferences_v1', '')
      let value = this.savedPreferences ?? this.snapshot()
      if (typeof stored === 'string' && stored.length > 0) {
        const parsed: NotificationPreferenceSnapshot = JSON.parse(stored) as NotificationPreferenceSnapshot
        if (!validNotificationPreferences(parsed)) throw new Error('invalid notification preferences')
        value = parsed
        if (value.subscriptionsVersion !== 1) {
          value.astronomyEventsEnabled = false
          value.satellitePassEnabled = false
          value.digestEnabled = false
        }
      }
      this.savedPreferences = value
      if (this.preferenceWrites === 0) this.applyPreferences(value)
      this.store.notificationPreferencesLoaded = true
      this.store.notificationPreferencesError = ''
    } catch (error) {
      this.store.notificationPreferencesError = notificationText('提醒偏好读取失败，请重试后再添加提醒。')
    }
  }

  public persistPreferences(
    reconcile: boolean = true,
    categories?: AstronomySubscriptionCategory[],
    debounceMs: number = 220
  ): void {
    this.subscriptionRevision += 1
    if (reconcile) {
      if (categories !== undefined && categories.length > 0) {
        for (let i = 0; i < categories.length; i++) {
          this.pendingCategories.add(categories[i])
        }
      } else {
        this.pendingCategories.add('astronomy')
        this.pendingCategories.add('satellite')
      }
    }
    const value = this.snapshot()
    if (!validNotificationPreferences(value)) {
      this.store.notificationPreferencesError = notificationText('静默时段或提前量无效。')
      if (this.savedPreferences !== undefined) this.applyPreferences(this.savedPreferences)
      return
    }
    this.preferenceWrites += 1
    this.store.notificationPreferencesBusy = true
    this.preferenceQueue = this.preferenceQueue.then(async (): Promise<void> => {
      await this.loadPreferences()
      if (!this.store.notificationPreferencesLoaded) return
      const previous = this.savedPreferences ?? value
      let settings: preferences.Preferences | undefined = undefined
      try {
        settings = await preferences.getPreferences(this.hooks.hostContext(), { name: 'stellarium_astronomy_reminders' })
        await settings.put('manual_preferences_v1', JSON.stringify(value))
        await settings.flush()
        this.savedPreferences = value
        this.store.notificationPreferencesError = ''
      } catch (error) {
        if (settings !== undefined) {
          try { await settings.put('manual_preferences_v1', JSON.stringify(previous)) } catch (rollbackError) {}
        }
        if (this.preferenceWrites === 1) this.applyPreferences(previous)
        this.store.notificationPreferencesError = notificationText('提醒偏好保存失败，未确认的更改已撤回。')
        this.report(this.store.notificationPreferencesError)
      }
    }).catch(() => {
      this.store.notificationPreferencesError = notificationText('提醒偏好保存失败。')
    }).finally(() => {
      this.preferenceWrites -= 1
      this.store.notificationPreferencesBusy = this.preferenceWrites > 0
      if (this.preferenceWrites === 0) {
        if (reconcile && this.hooks.loadSubscriptionEvents !== undefined) {
          this.scheduleDebouncedReconcile(debounceMs)
        }
        this.scheduleCloudPushSync(Math.max(200, debounceMs))
      }
    })
  }

  public scheduleCloudPushSync(delayMs: number = 260): void {
    if (this.hooks.syncCloudPush === undefined) return
    if (this.cloudPushSyncTimer >= 0) {
      clearTimeout(this.cloudPushSyncTimer)
      this.cloudPushSyncTimer = -1
    }
    const run = (): void => {
      const syncFn = this.hooks.syncCloudPush
      if (syncFn === undefined) return
      const lat = this.hooks.observerLatitude ? this.hooks.observerLatitude() : undefined
      const lon = this.hooks.observerLongitude ? this.hooks.observerLongitude() : undefined
      const satOn = this.store.satellitePassEnabled
      const coarseLat = lat !== undefined && Number.isFinite(lat)
        ? (satOn ? Math.round(Math.min(90, Math.max(-90, lat)) * 20) / 20 : Math.round(lat))
        : undefined
      const coarseLon = satOn && lon !== undefined && Number.isFinite(lon)
        ? Math.round(Math.min(180, Math.max(-180, lon)) * 20) / 20
        : undefined
      const payload: CloudPushSyncPayload = {
        notificationEnabled: this.store.astronomyNotificationEnabled,
        topicRocket: ROCKET_LAUNCH_FEATURE_ENABLED && this.store.topicRocket,
        topicTransient: this.store.topicTransient,
        topicMeteor: this.store.topicMeteor,
        topicSatellite: satOn,
        topicPlanet: this.store.topicPlanet,
        topicMoon: this.store.topicMoon,
        localReminderUnavailable: this.localReminderPermissionDenied,
        localSatelliteCoveredUntilMs: this.localReminderPermissionDenied ? 0 : this.localSatelliteCoveredUntilMs,
        highlightOnly: this.store.subscriptionHighlightOnly,
        timingMode: normalizeTimingMode(this.store.timingMode),
        passLeadMinutes: this.store.passLeadMinutes,
        dndEnabled: this.store.dndEnabled,
        dndSatelliteOnly: this.store.dndSatelliteOnly,
        dndStartMinutes: this.store.dndStartMinutes,
        dndEndMinutes: this.store.dndEndMinutes,
        coarseLat,
        coarseLon,
        language: this.hooks.language ? this.hooks.language() : 'zh'
      }
      syncFn(payload).then((outcome: CloudPushSyncOutcome) => {
        if (outcome.token !== undefined && outcome.token.length > 0) {
          this.store.pushTokenText = outcome.token
        }
        if (outcome.statusText.length > 0 || !outcome.skipped) {
          this.store.cloudPushStatus = outcome.statusText
        }
      }).catch(() => {})
    }
    if (delayMs <= 0) {
      run()
      return
    }
    this.cloudPushSyncTimer = setTimeout(() => {
      this.cloudPushSyncTimer = -1
      run()
    }, delayMs)
  }

  private scheduleDebouncedReconcile(delayMs: number): void {
    if (this.reconcileDebounceTimer >= 0) {
      clearTimeout(this.reconcileDebounceTimer)
      this.reconcileDebounceTimer = -1
    }
    if (delayMs <= 0) {
      void this.refreshSubscriptions()
      return
    }
    this.reconcileDebounceTimer = setTimeout(() => {
      this.reconcileDebounceTimer = -1
      void this.refreshSubscriptions()
    }, delayMs)
  }

  setAstronomyEventsEnabled(enabled: boolean, immediate: boolean = false, reconcile: boolean = true): void {
    this.store.astronomyEventsEnabled = enabled
    if (enabled && !this.store.topicMeteor && !this.store.topicPlanet && !this.store.topicMoon && !this.store.topicSolarTerm) {
      this.store.topicMeteor = true
      this.store.topicPlanet = true
      this.store.topicMoon = true
      this.store.topicSolarTerm = true
    } else if (!enabled) {
      this.store.topicMeteor = false
      this.store.topicPlanet = false
      this.store.topicMoon = false
      this.store.topicSolarTerm = false
    }
    this.persistPreferences(reconcile, ['astronomy'], immediate ? 0 : 220)
  }

  setSatellitePassEnabled(enabled: boolean, immediate: boolean = false, reconcile: boolean = true): void {
    this.store.satellitePassEnabled = enabled
    this.persistPreferences(reconcile, ['satellite'], immediate ? 0 : 220)
  }

  setInAppSatellitePassAlertEnabled(enabled: boolean): void {
    this.store.inAppSatellitePassAlertEnabled = enabled
    // 纯应用内浮窗偏好：无需触发系统通知授权、本地代理对账或云端推送同步
    this.persistPreferences(false, undefined, 160)
  }

  private authorizationRun: Promise<boolean> | undefined = undefined

  private async ensureNotificationAuthorized(): Promise<boolean> {
    if (this.store.astronomyNotificationEnabled) return true
    if (!this.canInteract()) {
      this.report(notificationText('请回到前台后开启通知。'))
      return false
    }
    if (!hasCurrentPrivacyConsent()) {
      this.report(notificationText('请先同意当前隐私协议。'))
      return false
    }
    if (this.authorizationRun !== undefined) {
      return await this.authorizationRun
    }
    const run = (async (): Promise<boolean> => {
      try {
        const alreadyEnabled = await AstronomyNotificationService.isEnabled()
        if (alreadyEnabled) {
          this.store.astronomyNotificationEnabled = true
          this.store.astronomyNotificationStatus = notificationText('通知已开启')
          return true
        }
        const enabled = await AstronomyNotificationService.requestAuthorization(this.hooks.hostContext())
        this.store.astronomyNotificationEnabled = enabled
        this.store.astronomyNotificationStatus = enabled
          ? notificationText('通知已开启')
          : notificationText('未开启系统通知权限，无法接收提醒')
        if (!enabled) {
          this.report(notificationText('未开启系统通知权限，无法接收提醒'))
        }
        return enabled
      } catch (_) {
        this.report(notificationText('通知授权未完成'))
        return false
      }
    })().finally(() => {
      this.authorizationRun = undefined
    })
    this.authorizationRun = run
    return await run
  }

  private setTopicField(topic: NotificationTopicId, enabled: boolean): void {
    if (topic === 'satellite') this.store.satellitePassEnabled = enabled
    else if (topic === 'rocket') this.store.topicRocket = ROCKET_LAUNCH_FEATURE_ENABLED && enabled
    else if (topic === 'transient') this.store.topicTransient = enabled
    else if (topic === 'meteor') this.store.topicMeteor = enabled
    else if (topic === 'planet') this.store.topicPlanet = enabled
    else if (topic === 'moon') this.store.topicMoon = enabled
    else if (topic === 'solar_term') this.store.topicSolarTerm = enabled
  }

  private applyTopicEnabled(topic: NotificationTopicId, enabled: boolean): void {
    if (topic === 'rocket' && !ROCKET_LAUNCH_FEATURE_ENABLED) {
      this.store.topicRocket = false
      return
    }
    if (topic === 'satellite') {
      this.setSatellitePassEnabled(enabled)
      return
    }
    if (topic === 'rocket' || topic === 'transient') {
      this.setTopicField(topic, enabled)
      // 云端专属主题不需要重跑本地代理提醒对账，直接落盘并异步同步至华为 Push 云端
      this.persistPreferences(false, undefined, 220)
      return
    }
    this.setTopicField(topic, enabled)
    const flags: SubscriptionTopicFlags = {
      meteor: this.store.topicMeteor,
      planet: this.store.topicPlanet,
      moon: this.store.topicMoon,
      solarTerm: this.store.topicSolarTerm,
      satellite: this.store.satellitePassEnabled,
      rocket: this.store.topicRocket,
      transient: this.store.topicTransient,
      highlightOnly: this.store.subscriptionHighlightOnly
    }
    this.store.astronomyEventsEnabled = hasAnyAstronomyTopic(flags)
    this.persistPreferences(true, ['astronomy'], 220)
  }

  setTopicEnabled(topic: NotificationTopicId, enabled: boolean): void {
    if (enabled && !this.store.astronomyNotificationEnabled) {
      // 乐观切换后按需自动触发系统通知授权：用户同意即落盘生效，拒绝则自动弹回关闭状态
      this.setTopicField(topic, true)
      void this.ensureNotificationAuthorized().then((granted: boolean) => {
        if (granted) {
          this.applyTopicEnabled(topic, true)
        } else {
          this.setTopicField(topic, false)
        }
      })
      return
    }
    this.applyTopicEnabled(topic, enabled)
  }

  setSubscriptionHighlightOnly(enabled: boolean): void {
    this.store.subscriptionHighlightOnly = enabled
    this.persistPreferences(true, ['astronomy'], 220)
  }

  setTimingMode(mode: string): void {
    this.store.timingMode = normalizeTimingMode(mode)
    this.persistPreferences(true, ['astronomy'], 220)
  }

  setRegionId(regionId: string): void {
    this.store.regionId = normalizeObserverRegionId(regionId)
    this.persistPreferences(true, ['astronomy'], 220)
  }

  setPassLeadMinutes(minutes: number): void {
    this.store.passLeadMinutes = Math.min(60, Math.max(0, Math.round(minutes)))
    this.persistPreferences(true, ['satellite'], 260)
  }

  private commitSubscriptionPreset(preset: SubscriptionPresetDefinition): void {
    this.store.topicMeteor = preset.flags.meteor
    this.store.topicPlanet = preset.flags.planet
    this.store.topicMoon = preset.flags.moon
    this.store.topicSolarTerm = preset.flags.solarTerm
    this.store.satellitePassEnabled = preset.flags.satellite
    this.store.topicRocket = ROCKET_LAUNCH_FEATURE_ENABLED && preset.flags.rocket === true
    this.store.topicTransient = preset.flags.transient === true
    this.store.subscriptionHighlightOnly = preset.flags.highlightOnly
    this.store.astronomyEventsEnabled = hasAnyAstronomyTopic(preset.flags)
    // Presets configure topic switches & astronomical timing mode without clobbering user's
    // customized quiet hours or satellite pass lead time; "Pause All" leaves timing intact too.
    if (preset.id !== 'paused' && preset.id !== 'stations') {
      this.store.timingMode = preset.timingMode
    }
    this.persistPreferences()
    this.report(notificationText('已应用订阅方案：') + preset.labelZh)
  }

  applySubscriptionPreset(presetId: SubscriptionPresetId): void {
    const preset = SUBSCRIPTION_PRESETS.find((item) => item.id === presetId)
    if (preset === undefined) return
    const needsNotification = hasAnyAstronomyTopic(preset.flags) || preset.flags.satellite ||
      (ROCKET_LAUNCH_FEATURE_ENABLED && preset.flags.rocket === true) || preset.flags.transient === true
    if (needsNotification && !this.store.astronomyNotificationEnabled) {
      void this.ensureNotificationAuthorized().then((granted: boolean) => {
        if (granted) {
          this.commitSubscriptionPreset(preset)
        }
      })
      return
    }
    this.commitSubscriptionPreset(preset)
  }

  subscribeFromCalendarFilter(mapping: CalendarSubscriptionMapping, regionId?: string): void {
    const commit = (): void => {
      this.store.topicMeteor = mapping.meteor
      this.store.topicPlanet = mapping.planet
      this.store.topicMoon = mapping.moon
      this.store.topicSolarTerm = mapping.solarTerm
      this.store.satellitePassEnabled = mapping.satellite
      this.store.subscriptionHighlightOnly = mapping.highlightOnly
      this.store.astronomyEventsEnabled = mapping.meteor || mapping.planet || mapping.moon || mapping.solarTerm
      if (regionId !== undefined) {
        this.store.regionId = 'follow'
      }
      this.persistPreferences()
      this.report(notificationText('已按当前日历筛选同步通知订阅。'))
    }
    const needsNotification = mapping.meteor || mapping.planet || mapping.moon || mapping.solarTerm || mapping.satellite
    if (needsNotification && !this.store.astronomyNotificationEnabled) {
      void this.ensureNotificationAuthorized().then((granted: boolean) => {
        if (granted) commit()
      })
      return
    }
    commit()
  }

  public refreshSubscriptions(categories?: AstronomySubscriptionCategory[]): Promise<void> {
    if (this.reconcileDebounceTimer >= 0) {
      clearTimeout(this.reconcileDebounceTimer)
      this.reconcileDebounceTimer = -1
    }
    if (categories !== undefined && categories.length > 0) {
      for (let i = 0; i < categories.length; i++) {
        this.pendingCategories.add(categories[i])
      }
    } else if (this.pendingCategories.size === 0) {
      this.pendingCategories.add('astronomy')
      this.pendingCategories.add('satellite')
    }
    this.subscriptionRevision += 1
    this.subscriptionRequested = true
    if (this.subscriptionRun !== undefined) return this.subscriptionRun
    this.subscriptionRun = this.drainSubscriptions().catch(() => {
      this.report(notificationText('订阅更新失败，已有提醒可能仍有效，请重试。'))
    }).finally(() => {
      this.subscriptionRun = undefined
      this.resumePendingSubscriptions()
    })
    return this.subscriptionRun
  }

  private resumePendingSubscriptions(): void {
    if (this.subscriptionRequested && this.subscriptionRun === undefined && !this.store.astronomyNotificationBusy &&
      this.store.notificationPreferencesLoaded && !this.store.notificationPreferencesError && this.canInteract()) {
      void this.refreshSubscriptions()
    }
  }

  public async changeSubscription(category: AstronomySubscriptionCategory, enabled: boolean): Promise<AstronomyReminderResult> {
    if (!this.canInteract() || this.store.astronomyNotificationBusy || this.store.notificationPreferencesBusy) {
      return { ok: false, reason: 'busy', error: notificationText('正在处理提醒，请稍后重试。') }
    }
    await this.loadPreferences()
    if (!this.store.notificationPreferencesLoaded || this.store.notificationPreferencesError) {
      return { ok: false, reason: 'preferences-unavailable', error: this.store.notificationPreferencesError }
    }
    this.store.astronomySubscriptionOk = false
    this.store.satelliteSubscriptionOk = false
    // The explicit refresh below is the only reconciliation for this change; letting the
    // preference write schedule a second debounced reconcile invalidates the in-flight
    // revision and makes changeSubscription report a false failure.
    if (category === 'astronomy') this.setAstronomyEventsEnabled(enabled, true, false)
    else this.setSatellitePassEnabled(enabled, true, false)
    await this.refreshSubscriptions([category])
    await this.preferenceQueue
    const actual = category === 'astronomy' ? this.store.astronomyEventsEnabled : this.store.satellitePassEnabled
    const confirmed = category === 'astronomy' ? this.store.astronomySubscriptionOk : this.store.satelliteSubscriptionOk
    const message = category === 'astronomy' ? this.store.astronomySubscriptionStatus : this.store.satelliteSubscriptionStatus
    if (!confirmed || actual !== enabled || this.store.notificationPreferencesError) return {
      ok: false, reason: actual !== enabled ? 'subscription-rolled-back' : 'subscription-update-failed',
      error: this.store.notificationPreferencesError || message || this.store.astronomyNotificationStatus
    }
    return { ok: true }
  }

  private async drainSubscriptions(): Promise<void> {
    while (this.subscriptionRequested) {
      await this.preferenceQueue
      await this.loadPreferences()
      if (!this.canInteract() || !this.store.notificationPreferencesLoaded ||
        this.store.notificationPreferencesError || this.store.astronomyNotificationBusy) return
      this.subscriptionRequested = false
      this.store.astronomyNotificationBusy = true
      this.store.subscriptionBusy = true
      try { await this.reconcileSubscriptions(this.subscriptionRevision) } finally {
        this.store.subscriptionBusy = false
        this.store.astronomyNotificationBusy = false
      }
    }
  }

  private subscriptionStatus(category: AstronomySubscriptionCategory, message: string, ok: boolean = false): void {
    if (category === 'astronomy') this.store.astronomySubscriptionOk = ok
    else this.store.satelliteSubscriptionOk = ok
    if (category === 'astronomy') this.store.astronomySubscriptionStatus = notificationText(message)
    else this.store.satelliteSubscriptionStatus = notificationText(message)
    this.store.astronomyNotificationStatus = notificationText(message)
  }

  private async reconcileSubscriptions(revision: number): Promise<void> {
    const categories: AstronomySubscriptionCategory[] = []
    if (this.pendingCategories.size > 0) {
      if (this.pendingCategories.has('astronomy')) categories.push('astronomy')
      if (this.pendingCategories.has('satellite')) categories.push('satellite')
      this.pendingCategories.clear()
    } else {
      categories.push('astronomy', 'satellite')
    }
    // Prime privacy consent cache ONCE for this reconciliation batch instead of blocking
    // the ArkUI main thread with 40-80 synchronous AppGalleryKit Binder IPC calls (~80ms each).
    primePrivacyConsentCache(2500)
    try {
      await this.reconcileSubscriptionsBody(revision, categories)
    } finally {
      invalidatePrivacyConsentCache()
    }
  }

  private async reconcileSubscriptionsBody(revision: number, categories: AstronomySubscriptionCategory[]): Promise<void> {
    for (let i = 0; i < categories.length; i++) {
      if (categories[i] === 'astronomy') this.store.astronomySubscriptionOk = false
      else this.store.satelliteSubscriptionOk = false
    }
    const current = (): boolean => revision === this.subscriptionRevision && this.canInteract()
    const snapshot = this.snapshot()
    const listed = await AstronomyReminderService.list()
    if (!listed.ok || listed.items === undefined) {
      this.report(listed.error ?? notificationText('提醒列表读取失败。'))
      return
    }
    if (!current()) return
    const items = listed.items
    const status = await AstronomyNotificationService.status()
    if (!current()) return
    if (status.notificationEnabled !== undefined) this.store.astronomyNotificationEnabled = status.notificationEnabled
    let lastError = ''
    for (const category of categories) {
      if (!current()) return
      const enabled = category === 'astronomy' ? snapshot.astronomyEventsEnabled : snapshot.satellitePassEnabled === true
      const owned = items.filter((item) => item.subscription === category)
      if (!enabled) {
        for (const item of owned) {
          if (!current()) return
          const result = await AstronomyReminderService.cancelOwned(item)
          if (!result.ok) { this.subscriptionStatus(category, result.error ?? '订阅更新失败，已有提醒可能仍有效，请重试。'); return }
        }
        this.subscriptionStatus(category, '订阅已关闭。', true)
        continue
      }
      if (!status.ok || status.notificationEnabled !== true) {
        lastError = status.error ?? '请先开启系统通知，再启用订阅。'
        this.subscriptionStatus(category, status.error ?? '请先开启系统通知，再启用订阅。')
        if (category === 'astronomy') this.store.astronomyEventsEnabled = false
        else this.store.satellitePassEnabled = false
        continue
      }
      if (!hasCurrentPrivacyConsent()) {
        lastError = '请先同意当前隐私协议。'
        this.subscriptionStatus(category, lastError)
        continue
      }
      let candidates: AstronomyCalendarEvent[]
      try {
        if (this.hooks.loadSubscriptionEvents === undefined) throw new Error('missing subscription feed')
        const now = Date.now()
        const until = now + (category === 'satellite' ? 2 : 45) * 86400000
        const feed = await this.hooks.loadSubscriptionEvents(category, now, until)
        if (!current()) return
        candidates = subscriptionCandidates(feed, category, snapshot, Date.now(), until)
      } catch (error) {
        if (!current()) return
        if (category === 'satellite') {
          this.localSatelliteCoveredUntilMs = 0
          let cancelFailed = false
          for (const item of owned) {
            if (!current()) return
            const cancelled = await AstronomyReminderService.cancelOwned(item)
            if (!current()) return
            if (!cancelled.ok) cancelFailed = true
          }
          // 方案 B 混合架构：若云端推送通道可用（即使本地 TLE 尚未刷新或处于模拟时间），
          // 保持开关开启并把 localSatelliteCoveredUntilMs 置 0，交由服务端最新 TLE + 5 km 模糊网格无缝接管。
          if (this.hooks.syncCloudPush !== undefined) {
            this.subscriptionStatus(category, '本地轨道数据待更新，已交由华为云端按 5 km 模糊网格推送过境。', true)
            continue
          }
          this.store.satellitePassEnabled = false
          // A failed cancellation is the actionable problem: tell the user which
          // reminders could not be removed instead of only saying the feed failed.
          lastError = cancelFailed ? '已有本地过境提醒未能全部取消，请重试。' : '卫星订阅暂不可用，已关闭。'
          this.subscriptionStatus(category, lastError)
          continue
        }
        lastError = '订阅数据不可用，请检查观测地点与本地数据。'
        this.subscriptionStatus(category, '订阅数据不可用，请检查观测地点与本地数据。')
        if (owned.length === 0) {
          if (category === 'astronomy') this.store.astronomyEventsEnabled = false
          else this.store.satellitePassEnabled = false
        }
        continue
      }
      for (const item of owned) {
        if (!current()) return
        const normItemId = normalizeCanonicalEventId(item.eventId)
        const stillWanted = candidates.some((event: AstronomyCalendarEvent) =>
          normItemId === normalizeCanonicalEventId(event.id) &&
          item.kind === event.kind && item.eventAt !== undefined && Math.abs(Date.parse(item.eventAt) - event.at) < 1000)
        if (!stillWanted) {
          const result = await AstronomyReminderService.cancelOwned(item)
          if (!result.ok) { this.subscriptionStatus(category, result.error ?? '订阅更新失败，已有提醒可能仍有效，请重试。'); return }
        }
      }
      let failure = false
      let scheduled = 0
      for (const event of candidates) {
        if (!current()) return
        const timingPlan = resolveReminderTimingPlan(event, {
          nowMs: Date.now(),
          timingMode: normalizeTimingMode(snapshot.timingMode),
          passLeadMinutes: snapshot.passLeadMinutes,
          regionId: snapshot.regionId,
          observerLatitude: this.hooks.observerLatitude ? this.hooks.observerLatitude() : undefined,
          bortleScale: this.hooks.bortleScale ? this.hooks.bortleScale() : undefined,
          dndEnabled: snapshot.dndEnabled,
          dndSatelliteOnly: snapshot.dndSatelliteOnly,
          dndStartMinutes: snapshot.dndStartMinutes,
          dndEndMinutes: snapshot.dndEndMinutes
        })
        const leadMinutes = timingPlan.leadMinutes
        const payload: AstronomyReminderRequest = {
          subscription: category, eventAt: new Date(event.at).toISOString(), jd: event.jd,
          title: notificationText('星象仪 · ') + event.title,
          content: timingPlan.contentZh,
          eventId: normalizeCanonicalEventId(event.id), kind: event.kind, target: event.target,
          panel: category === 'astronomy' ? 'calendar'
            : (isSatelliteTransitKind(event.kind) ? 'sky' : event.panel), tab: event.tab,
          leadMinutes: leadMinutes
        }
        const result = await AstronomyReminderService.schedule(payload, this.hooks.hostContext().abilityInfo.bundleName,
          this.reminderPreferences(), current, 24)
        if (!current()) return
        if (!result.ok) {
          // Single imminent event crossing the 30-second guard must be skipped cleanly,
          // never rolling back the user's entire astronomy/satellite subscription!
          if (result.reason === 'too-soon') {
            continue
          }
          lastError = result.error ?? '订阅更新失败，已有提醒可能仍有效，请重试。'
          this.subscriptionStatus(category, result.error ?? '订阅更新失败，已有提醒可能仍有效，请重试。')
          if (owned.length === 0 && scheduled === 0 && result.reminderId === undefined) {
            if (category === 'astronomy') this.store.astronomyEventsEnabled = false
            else this.store.satellitePassEnabled = false
          }
          failure = true
          if (result.code === 1700002 || result.reason === 'permission-denied' || result.reason === 'notification-disabled') {
            if (result.reason === 'permission-denied') {
              this.localReminderPermissionDenied = true
              this.localSatelliteCoveredUntilMs = 0
            }
            const active = await AstronomyReminderService.list()
            if (!current()) return
            if (active.ok && active.items !== undefined) {
              if (!active.items.some((item) => item.subscription === 'astronomy')) this.store.astronomyEventsEnabled = false
              if (!active.items.some((item) => item.subscription === 'satellite')) {
                // 仅当系统通知关闭或无云端通道时才回滚卫星过境开关；若只是本地代理提醒受限，交由云端 5 km 网格接管
                if (result.reason === 'notification-disabled' || this.hooks.syncCloudPush === undefined) {
                  this.store.satellitePassEnabled = false
                }
              }
            }
            this.persistPreferences(false)
            await this.refreshReminders()
            return
          }
          break
        }
        scheduled += 1
      }
      if (!failure) {
        if (category === 'satellite') {
          // 若本地 6 场限额已截断，则只上报实际覆盖到的最后一场峰值 + 5 分钟，
          // 让第 7 场起由云端无缝续接；未截断时本机已覆盖完整 48 小时，上报 46 小时安全覆盖线。
          const horizon46h = Date.now() + 46 * 3600000
          if (candidates.length >= 6 && scheduled > 0) {
            const lastScheduledAt = candidates[Math.min(scheduled, candidates.length) - 1].at
            this.localSatelliteCoveredUntilMs = Math.min(horizon46h, lastScheduledAt + 5 * 60000)
          } else {
            this.localSatelliteCoveredUntilMs = horizon46h
          }
        }
        this.subscriptionStatus(category, candidates.length > 0 ? '订阅已更新，提醒由系统管理。' : '订阅已开启，当前时段暂无符合偏好的事件。', true)
      }
    }
    if (snapshot.astronomyEventsEnabled !== this.store.astronomyEventsEnabled || snapshot.satellitePassEnabled !== this.store.satellitePassEnabled) {
      this.persistPreferences(false)
    }
    await this.refreshReminders()
    this.scheduleCloudPushSync(400)
    if (lastError.length > 0) this.store.astronomyNotificationStatus = notificationText(lastError)
  }

  setDndEnabled(enabled: boolean): void {
    this.store.dndEnabled = enabled
    const cats: AstronomySubscriptionCategory[] = this.store.dndSatelliteOnly ? ['satellite'] : ['astronomy', 'satellite']
    this.persistPreferences(true, cats)
  }
  setDndSatelliteOnly(enabled: boolean): void {
    this.store.dndSatelliteOnly = enabled
    this.persistPreferences(true, ['astronomy', 'satellite'])
  }

  public async setQuietHours(value: AstronomyQuietHours): Promise<AstronomyReminderResult> {
    if (value === null || typeof value !== 'object' || Array.isArray(value) || typeof value.enabled !== 'boolean' ||
      !Number.isInteger(value.startMinutes) || value.startMinutes < 0 || value.startMinutes > 1439 ||
      !Number.isInteger(value.endMinutes) || value.endMinutes < 0 || value.endMinutes > 1439) return {
      ok: false, reason: 'validation', error: notificationText('静默时段或提前量无效。')
    }
    if (value.enabled && value.startMinutes === value.endMinutes) return {
      ok: false, reason: 'validation', error: notificationText('静默开始与结束时间不能相同。')
    }
    try {
      await this.loadPreferences()
      if (!this.canInteract() || this.store.astronomyNotificationBusy || this.store.notificationPreferencesBusy) return {
        ok: false, reason: 'busy', error: notificationText('正在处理提醒，请稍后重试。')
      }
      if (!this.store.notificationPreferencesLoaded || this.store.notificationPreferencesError) return {
        ok: false, reason: 'preferences-unavailable', error: this.store.notificationPreferencesError
      }
      this.store.dndEnabled = value.enabled
      this.store.dndStartMinutes = value.startMinutes
      this.store.dndEndMinutes = value.endMinutes
      this.persistPreferences(false)
      await this.preferenceQueue
      const saved = this.savedPreferences
      if (this.store.notificationPreferencesError || saved?.dndEnabled !== value.enabled ||
        saved.dndStartMinutes !== value.startMinutes || saved.dndEndMinutes !== value.endMinutes) return {
        ok: false, reason: 'preferences-update-failed', error: this.store.notificationPreferencesError || notificationText('提醒偏好保存失败。')
      }
      if (this.canInteract()) void this.refreshSubscriptions()
      return { ok: true }
    } catch (_) {
      return { ok: false, reason: 'preferences-update-failed', error: notificationText('提醒偏好保存失败。') }
    }
  }

  setDndStartMinutes(minutes: number): void {
    if (minutes === this.store.dndEndMinutes) {
      this.report(notificationText('静默开始与结束时间不能相同。'))
      return
    }
    this.store.dndStartMinutes = minutes
    const cats: AstronomySubscriptionCategory[] = this.store.dndSatelliteOnly ? ['satellite'] : ['astronomy', 'satellite']
    this.persistPreferences(true, cats)
  }
  setDndEndMinutes(minutes: number): void {
    if (minutes === this.store.dndStartMinutes) {
      this.report(notificationText('静默开始与结束时间不能相同。'))
      return
    }
    this.store.dndEndMinutes = minutes
    const cats: AstronomySubscriptionCategory[] = this.store.dndSatelliteOnly ? ['satellite'] : ['astronomy', 'satellite']
    this.persistPreferences(true, cats)
  }
  changeLeadMinutes(delta: number): void {
    this.store.passLeadMinutes = Math.min(60, Math.max(0, this.store.passLeadMinutes + delta))
    this.persistPreferences(true, ['satellite'], 260)
  }

  private reminderPreferences(): AstronomyReminderPreferences {
    return {
      astronomyEventsEnabled: this.store.astronomyEventsEnabled,
      satellitePassEnabled: this.store.satellitePassEnabled, digestEnabled: this.store.digestEnabled,
      dndEnabled: this.store.dndEnabled, dndSatelliteOnly: this.store.dndSatelliteOnly,
      dndStartMinutes: this.store.dndStartMinutes, dndEndMinutes: this.store.dndEndMinutes
    }
  }

  private async refreshReminders(): Promise<void> {
    const result = await AstronomyReminderService.list()
    if (result.ok && result.items !== undefined) {
      // Merge system reminders with widget-booked entries so desktop widget bookings appear seamlessly in-app
      const widgetEntries = this.hooks.readWidgetRemindedEntries ? this.hooks.readWidgetRemindedEntries() : []
      const widgetByReminderId = new Map<number, SyncedWidgetReminderEntry>()
      for (let i = 0; i < widgetEntries.length; i++) {
        widgetByReminderId.set(widgetEntries[i].reminderId, widgetEntries[i])
      }
      const enriched = result.items.map((item) => {
        if (item.eventId.length === 0 && widgetByReminderId.has(item.reminderId)) {
          const w = widgetByReminderId.get(item.reminderId)!
          item.eventId = normalizeCanonicalEventId(w.eventId)
          if (item.subscription === undefined) item.subscription = w.source ?? 'widget'
        } else if (item.eventId.length > 0) {
          item.eventId = normalizeCanonicalEventId(item.eventId)
        }
        return item
      })
      this.store.astronomyReminders = enriched
      this.store.astronomyReminderCount = enriched.length
      // Restore localSatelliteCoveredUntilMs from active system satellite reminders on cold start
      // so initial refreshStatus() cloud sync never overwrites the server's coverage horizon with 0
      // and causes duplicate local + cloud satellite notifications.
      if (!this.store.satellitePassEnabled) {
        this.localSatelliteCoveredUntilMs = 0
      } else if (this.localSatelliteCoveredUntilMs === 0 && !this.localReminderPermissionDenied) {
        let maxSatAt = 0
        const nowMs = Date.now()
        for (let i = 0; i < enriched.length; i++) {
          const item = enriched[i]
          if (item.subscription !== 'satellite' || !item.eventAt) continue
          const evMs = Date.parse(item.eventAt)
          if (Number.isFinite(evMs) && evMs > nowMs && evMs > maxSatAt) {
            maxSatAt = evMs
          }
        }
        if (maxSatAt > nowMs) {
          this.localSatelliteCoveredUntilMs = maxSatAt + 5 * 60000
        }
      }
      const ids: string[] = []
      const syncedForWidgets: SyncedWidgetReminderEntry[] = []
      for (let i = 0; i < enriched.length; i++) {
        const evId = normalizeCanonicalEventId(enriched[i].eventId)
        if (evId.length > 0) {
          if (!ids.includes(evId)) ids.push(evId)
          syncedForWidgets.push({
            eventId: evId,
            reminderId: enriched[i].reminderId,
            source: enriched[i].subscription ?? 'calendar'
          })
        }
      }
      this.store.remindedEventIds = ids
      if (this.hooks.syncWidgetReminders !== undefined) {
        if (this.widgetSyncTimer >= 0) {
          clearTimeout(this.widgetSyncTimer)
          this.widgetSyncTimer = -1
        }
        const entriesCopy = syncedForWidgets.slice()
        this.widgetSyncTimer = setTimeout(() => {
          this.widgetSyncTimer = -1
          try { this.hooks.syncWidgetReminders?.(entriesCopy) } catch (_) {}
        }, 80)
      }
      this.store.astronomyReminderListLoaded = true
      this.store.astronomyReminderListError = ''
    } else {
      this.store.astronomyReminderListError = notificationText(result.error ?? '提醒列表读取失败。')
    }
  }

  async refreshStatus(): Promise<void> {
    if (this.store.astronomyNotificationBusy) return
    this.store.astronomyNotificationBusy = true
    try {
      await this.loadPreferences()
      const status = await AstronomyNotificationService.status()
      if (status.notificationEnabled !== undefined) this.store.astronomyNotificationEnabled = status.notificationEnabled
      await this.refreshReminders()
      this.store.astronomyNotificationStatus = !status.ok ? notificationText(status.error ?? '通知状态暂时不可用') :
        this.store.astronomyReminderListError || (status.notificationEnabled ? notificationText('通知已开启') : notificationText('通知未授权'))
      this.scheduleCloudPushSync(300)
    } catch (error) {
      this.store.astronomyNotificationStatus = notificationText('通知状态暂时不可用')
    } finally {
      this.store.astronomyNotificationBusy = false
      this.resumePendingSubscriptions()
    }
  }

  async requestAccess(): Promise<void> {
    if (this.store.astronomyNotificationBusy) return
    if (!this.canInteract()) { this.report(notificationText('请回到前台后开启通知。')); return }
    this.store.astronomyNotificationBusy = true
    try {
      const enabled = await AstronomyNotificationService.requestAuthorization(this.hooks.hostContext())
      this.store.astronomyNotificationEnabled = enabled
      this.store.astronomyNotificationStatus = enabled ? notificationText('通知已开启') : notificationText('通知授权未完成')
      await this.refreshReminders()
      if (enabled) this.scheduleCloudPushSync(100)
    } catch (error) {
      this.report(notificationText('通知授权未完成'))
    } finally {
      this.store.astronomyNotificationBusy = false
      this.resumePendingSubscriptions()
    }
  }

  private async scheduleOne(payload: AstronomyReminderRequest, eventLead: boolean = false): Promise<AstronomyCalendarReminderResult> {
    if (this.store.astronomyNotificationBusy) return {
      ok: false, reason: 'busy', error: notificationText('正在处理提醒，请稍后重试。')
    }
    this.store.astronomyNotificationBusy = true
    try {
      await this.preferenceQueue
      await this.loadPreferences()
      if (!this.canInteract()) return this.reportReminderResult({
        ok: false, reason: 'interaction-unavailable', error: notificationText('请回到前台后重新添加提醒。')
      })
      if (!this.store.notificationPreferencesLoaded || this.store.notificationPreferencesError.length > 0) {
        return this.reportReminderResult({ ok: false, reason: 'preferences-unavailable',
          error: this.store.notificationPreferencesError || notificationText('提醒偏好尚未就绪。') })
      }
      if (!hasCurrentPrivacyConsent()) return this.reportReminderResult({
        ok: false, reason: 'privacy-required', error: notificationText('请先同意当前隐私协议。')
      })
      if (!this.store.astronomyNotificationEnabled) {
        const enabled = await AstronomyNotificationService.requestAuthorization(this.hooks.hostContext())
        this.store.astronomyNotificationEnabled = enabled
        if (!enabled) {
          return this.reportReminderResult({
            ok: false, reason: 'notification-disabled', error: notificationText('未开启系统通知权限，无法添加提醒。')
          })
        }
      }
      if (eventLead) payload.leadMinutes = this.store.passLeadMinutes
      const result = await AstronomyReminderService.schedule(payload, this.hooks.hostContext().abilityInfo.bundleName,
        this.reminderPreferences(), (): boolean => this.canInteract())
      try {
        await this.refreshReminders()
      } catch (error) {
        this.store.astronomyReminderListError = notificationText('提醒列表读取失败。')
      }
      return this.reportReminderResult(result)
    } catch (error) {
      return this.reportReminderResult({ ok: false, reason: 'scheduling-error',
        error: notificationText('提醒添加失败，请刷新列表后重试。') })
    } finally {
      this.store.astronomyNotificationBusy = false
      this.resumePendingSubscriptions()
    }
  }

  private reportReminderResult(result: AstronomyCalendarReminderResult): AstronomyCalendarReminderResult {
    result.message = this.report(result.ok
      ? (result.unchanged ? notificationText('此事件已添加提醒。') : notificationText('提醒已交给系统管理。'))
      : (result.error ?? notificationText('提醒添加失败。')))
    return result
  }

  private report(message: string): string {
    const localized = notificationText(message)
    this.store.astronomyNotificationStatus = localized
    try { this.hooks.flashHint(localized) } catch (error) {}
    return localized
  }

  async scheduleEvent(event: AstronomyCalendarEvent): Promise<AstronomyCalendarReminderResult> {
    if (event === undefined || event === null || typeof event.id !== 'string' || event.id.trim().length === 0 ||
      typeof event.title !== 'string' || event.title.trim().length === 0 ||
      typeof event.at !== 'number' || !Number.isFinite(event.at) || !Number.isFinite(new Date(event.at).getTime())) {
      return this.reportReminderResult({ ok: false, reason: 'validation', error: notificationText('天象事件数据无效。') })
    }
    const rawPlanet = typeof event.observerPlanet === 'string' ? event.observerPlanet.trim() : ''
    const isOffEarth = rawPlanet.length > 0 && rawPlanet.toLowerCase() !== 'earth'
    let planetLabel = rawPlanet
    if (rawPlanet === 'Moon') planetLabel = '月球'
    else if (rawPlanet === 'Mercury') planetLabel = '水星'
    else if (rawPlanet === 'Venus') planetLabel = '金星'
    else if (rawPlanet === 'Mars') planetLabel = '火星'
    else if (rawPlanet === 'Jupiter') planetLabel = '木星'
    else if (rawPlanet === 'Saturn') planetLabel = '土星'
    else if (rawPlanet === 'Titan') planetLabel = '土卫六'
    else if (rawPlanet === 'Uranus') planetLabel = '天王星'
    else if (rawPlanet === 'Neptune') planetLabel = '海王星'
    else if (rawPlanet === 'Pluto') planetLabel = '冥王星'
    const titlePrefix = isOffEarth
      ? notificationText('星象仪 · 【' + planetLabel + '】')
      : notificationText('星象仪 · ')
    const canonicalId = normalizeCanonicalEventId(event.id)
    // User-initiated single-event bookings from the calendar intentionally exempt quiet hours
    // so observers can explicitly schedule overnight passes/peaks and match the calendar preview 100%.
    const timingPlan = resolveReminderTimingPlan(event, {
      nowMs: Date.now(),
      timingMode: normalizeTimingMode(this.store.timingMode),
      passLeadMinutes: this.store.passLeadMinutes,
      regionId: this.store.regionId,
      observerLatitude: this.hooks.observerLatitude ? this.hooks.observerLatitude() : undefined,
      bortleScale: this.hooks.bortleScale ? this.hooks.bortleScale() : undefined,
      dndEnabled: false
    })
    const req: AstronomyReminderRequest = {
      eventAt: new Date(event.at).toISOString(), title: titlePrefix + event.title,
      content: timingPlan.contentZh,
      eventId: canonicalId, kind: event.kind, jd: event.jd, target: event.target, panel: 'calendar', tab: event.tab,
      leadMinutes: timingPlan.leadMinutes
    }
    if (isOffEarth) req.observerPlanet = rawPlanet
    return this.scheduleManualOne(req)
  }

  private async scheduleManualOne(payload: AstronomyReminderRequest): Promise<AstronomyCalendarReminderResult> {
    if (this.store.astronomyNotificationBusy) return {
      ok: false, reason: 'busy', error: notificationText('正在处理提醒，请稍后重试。')
    }
    this.store.astronomyNotificationBusy = true
    try {
      await this.preferenceQueue
      await this.loadPreferences()
      if (!this.canInteract()) return this.reportReminderResult({
        ok: false, reason: 'interaction-unavailable', error: notificationText('请回到前台后重新添加提醒。')
      })
      if (!this.store.notificationPreferencesLoaded || this.store.notificationPreferencesError.length > 0) {
        return this.reportReminderResult({ ok: false, reason: 'preferences-unavailable',
          error: this.store.notificationPreferencesError || notificationText('提醒偏好尚未就绪。') })
      }
      if (!hasCurrentPrivacyConsent()) return this.reportReminderResult({
        ok: false, reason: 'privacy-required', error: notificationText('请先同意当前隐私协议。')
      })
      if (!this.store.astronomyNotificationEnabled) {
        const enabled = await AstronomyNotificationService.requestAuthorization(this.hooks.hostContext())
        this.store.astronomyNotificationEnabled = enabled
        if (!enabled) {
          return this.reportReminderResult({
            ok: false, reason: 'notification-disabled', error: notificationText('未开启系统通知权限，无法添加提醒。')
          })
        }
      }
      // Manual single-event bookings are explicitly requested by the user and exempt from quiet hours.
      const manualPrefs: AstronomyReminderPreferences = {
        dndEnabled: false
      }
      const result = await AstronomyReminderService.schedule(payload, this.hooks.hostContext().abilityInfo.bundleName,
        manualPrefs, (): boolean => this.canInteract())
      try {
        await this.refreshReminders()
      } catch (error) {
        this.store.astronomyReminderListError = notificationText('提醒列表读取失败。')
      }
      return this.reportReminderResult(result)
    } catch (error) {
      return this.reportReminderResult({ ok: false, reason: 'scheduling-error',
        error: notificationText('提醒添加失败，请刷新列表后重试。') })
    } finally {
      this.store.astronomyNotificationBusy = false
      this.resumePendingSubscriptions()
    }
  }

  public isEventReminded(eventId: string): boolean {
    const norm = normalizeCanonicalEventId(eventId)
    return norm.length > 0 && this.store.remindedEventIds.includes(norm)
  }

  public async toggleEventReminder(event: AstronomyCalendarEvent): Promise<AstronomyCalendarReminderResult> {
    const norm = normalizeCanonicalEventId(event.id)
    const existing = this.store.astronomyReminders.find((item) => normalizeCanonicalEventId(item.eventId) === norm)
    if (existing !== undefined) {
      await this.cancelAction(existing.reminderId)
      return { ok: true, reminderId: existing.reminderId, message: notificationText('已取消该天象提醒。') }
    }
    return this.scheduleEvent(event)
  }

  private openCalendarPicker(): void {
    if (!this.canInteract()) {
      this.report(notificationText('请回到前台后选择天象事件。'))
      return
    }
    try {
      if (this.hooks.openCalendar !== undefined) this.hooks.openCalendar()
      else this.report(notificationText('请打开天象日历，选择未来事件后添加提醒。'))
    } catch (error) {
      this.report(notificationText('请打开天象日历，选择未来事件后添加提醒。'))
    }
  }

  scheduleNextSolarTerm(): void { this.openCalendarPicker() }
  scheduleNextMoonPhase(): void { this.openCalendarPicker() }
  scheduleNextMeteorShower(): void { this.openCalendarPicker() }

  scheduleCountdown(minutes: number): void {
    if (!Number.isInteger(minutes) || minutes < 1 || minutes > 35791394) { this.report(notificationText('倒计时分钟数无效。')); return }
    this.scheduleOne({
      title: notificationText('星象仪 · 观测倒计时'), content: minutes + notificationText(' 分钟后提醒你回到观测。'),
      eventId: 'countdown-' + minutes, kind: 'countdown', panel: 'astro', tab: 0,
      reminderType: 'timer', triggerSeconds: minutes * 60
    })
  }

  scheduleAtDateTime(timestamp: number): void {
    if (!Number.isFinite(timestamp) || timestamp <= Date.now() + 30000 || !Number.isFinite(new Date(timestamp).getTime())) {
      this.report(notificationText('请选择至少 30 秒后的日期与时间。'))
      return
    }
    this.scheduleOne({
      at: new Date(timestamp).toISOString(), title: notificationText('星象仪 · 观测提醒'), content: notificationText('观测计划时间已到，打开星象仪开始。'),
      eventId: 'calendar-' + timestamp, kind: 'calendar', panel: 'astro', tab: 0, reminderType: 'calendar'
    })
  }

  scheduleDailyAlarm(hour: number, minute: number): void {
    this.scheduleOne({
      title: notificationText('星象仪 · 每日观星提醒'), content: notificationText('每天的观星时间到了，打开星象仪继续观测。'),
      eventId: 'alarm-daily', kind: 'alarm', panel: 'astro', tab: 0,
      reminderType: 'alarm', hour: hour, minute: minute, daysOfWeek: [1, 2, 3, 4, 5, 6, 7]
    })
  }

  private async cancelAction(id?: number): Promise<void> {
    if (this.store.astronomyNotificationBusy) return
    this.store.astronomyNotificationBusy = true
    try {
      const result: AstronomyReminderResult = id === undefined ? await AstronomyReminderService.cancelAll() : await AstronomyReminderService.cancel(id)
      await this.refreshReminders()
      this.report(result.ok ? notificationText('提醒已取消。') : (result.error ?? notificationText('取消失败，请重试。')))
    } catch (error) {
      this.report(notificationText('取消失败，请刷新列表后重试。'))
    } finally {
      this.store.astronomyNotificationBusy = false
      this.resumePendingSubscriptions()
    }
  }

  cancelReminder(id: number): void {
    if (!validServiceId(id)) { this.report(notificationText('提醒 ID 无效。')); return }
    this.cancelAction(id)
  }
  clearReminders(): void { this.cancelAction() }
}
