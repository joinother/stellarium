import { I18n } from '../../capability/I18n'
import { notificationText } from '../../capability/NotificationText'
import { LengthMetrics, Theme } from '@kit.ArkUI'
import { panelFontSize } from '../../common/ui/UiTypography'
import { UI_OPTION_ANIMATION_MS, UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { uiFadeUpTransition } from '../../common/ui/UiMotion'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyReminderItem } from '../../qability/AstronomyReminderService'
import { ROCKET_LAUNCH_FEATURE_ENABLED, WIDGETS_FEATURE_ENABLED } from '../../common/config/OhosFeatureFlags'
import {
  NotificationTimingMode,
  NotificationTopicId,
  SUBSCRIPTION_PRESETS,
  SubscriptionPresetDefinition,
  SubscriptionPresetId,
  SubscriptionTopicFlags,
  activePresetIdForFlags,
  normalizeTimingMode
} from '../../qability/AstronomyNotificationTiming'

interface TimingChoiceItem {
  id: NotificationTimingMode
  labelZh: string
  labelEn: string
  descZh: string
  descEn: string
}

interface TopicSwitchParam {
  title: string
  timingHint: string
  detailTip: string
  isOn: boolean
  onFlip: (v: boolean) => void
}

const TIMING_MODE_CHOICES: TimingChoiceItem[] = [
  {
    id: 'smart',
    labelZh: '智能最佳窗口',
    labelEn: 'Smart Window',
    descZh: '流星雨/西大距前一晚提醒，满月傍晚月升前，日食提前 1 天',
    descEn: 'Evening before peaks/pre-dawn events, before moonrise, 1d before eclipses'
  },
  {
    id: 'day_before',
    labelZh: '提前一天傍晚',
    labelEn: '1 Day Ahead',
    descZh: '所有天象均在前一日 19:00 提前预告，方便规划天气与器材',
    descEn: 'Preview all events at 19:00 the evening before'
  },
  {
    id: 'just_in_time',
    labelZh: '临场前 1 小时',
    labelEn: '1 Hour Before',
    descZh: '统一在天象精确发生前 1 小时发送临场提醒',
    descEn: 'Alert 1 hour before each event instant'
  }
]

const LEAD_QUICK_OPTIONS: number[] = [5, 10, 15, 30]

@Component
export struct NotificationSection {
  @StorageProp('i18nLang') language: string = I18n.getLanguage()

  private t(value: string): string { return notificationText(value, this.language) }
  private isZh(): boolean { return this.language.toLowerCase().startsWith('zh') }
  private tr(zh: string, en: string): string { return this.isZh() ? zh : en }

  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @Prop notificationEnabled: boolean
  @Prop notificationBusy: boolean
  @Prop reminderCount: number
  @Prop statusText: string
  @Prop @Watch('syncToggles') astronomyEventsEnabled: boolean
  @Prop @Watch('syncToggles') satellitePassEnabled: boolean
  @Prop @Watch('syncToggles') digestEnabled: boolean
  @Prop @Watch('syncToggles') topicMeteor: boolean = false
  @Prop @Watch('syncToggles') topicPlanet: boolean = false
  @Prop @Watch('syncToggles') topicMoon: boolean = false
  @Prop @Watch('syncToggles') topicSolarTerm: boolean = false
  @Prop @Watch('syncToggles') topicRocket: boolean = false
  @Prop @Watch('syncToggles') topicTransient: boolean = false
  @Prop @Watch('syncToggles') inAppSatellitePassAlertEnabled: boolean = true
  @Prop @Watch('syncToggles') subscriptionHighlightOnly: boolean = false
  @Prop timingMode: string = 'smart'
  @Prop regionId: string = 'follow'
  @Prop followLocationName: string = ''
  @Prop @Watch('syncToggles') dndEnabled: boolean
  @Prop @Watch('syncToggles') dndSatelliteOnly: boolean = true
  // 本地状态承接用户点击，避免 @Prop 回写导致 Toggle 弹回
  @State private meteorOn: boolean = false
  @State private planetOn: boolean = false
  @State private moonOn: boolean = false
  @State private solarTermOn: boolean = false
  @State private satelliteOn: boolean = false
  @State private rocketOn: boolean = false
  @State private transientOn: boolean = false
  @State private inAppSatPassOn: boolean = true
  @State private highlightOnlyOn: boolean = false
  @State private dndOn: boolean = true
  @State private dndSatelliteOnlyOn: boolean = true
  @State private advancedOpen: boolean = false
  @Prop dndStartMinutes: number
  @Prop dndEndMinutes: number
  @Prop passLeadMinutes: number
  @Prop reminders: AstronomyReminderItem[] = []
  @Prop reminderListLoaded: boolean = false
  @Prop reminderListError: string = ''
  @Prop preferencesBusy: boolean = false
  @Prop preferencesError: string = ''
  @Prop astronomySubscriptionStatus: string = ''
  @Prop satelliteSubscriptionStatus: string = ''
  @Prop cloudPushStatus: string = ''
  @Prop pushTokenText: string
  @Prop liveViewActiveTitle: string = ''
  @Prop liveViewStatusText: string = ''
  @State c: ThemeSlots = DEFAULT_SLOTS

  onRequestAccess: () => void = () => {}
  onToggleAstronomyEvents: (enabled: boolean) => void = () => {}
  onToggleSatellitePass: (enabled: boolean) => void = () => {}
  onToggleDigest: (enabled: boolean) => void = () => {}
  onToggleTopic: (topic: NotificationTopicId, enabled: boolean) => void = () => {}
  onToggleInAppSatellitePassAlert: (enabled: boolean) => void = () => {}
  onToggleHighlightOnly: (enabled: boolean) => void = () => {}
  onApplyPreset: (presetId: SubscriptionPresetId) => void = () => {}
  onTimingModeChange: (mode: string) => void = () => {}
  onRegionChange: (regionId: string) => void = () => {}
  onSetLeadMinutes: (minutes: number) => void = () => {}
  onToggleDnd: (enabled: boolean) => void = () => {}
  onToggleDndSatelliteOnly: (enabled: boolean) => void = () => {}
  onDndStartChange: (minutes: number) => void = () => {}
  onDndEndChange: (minutes: number) => void = () => {}
  onLeadChange: (delta: number) => void = () => {}
  onScheduleNextSolarTerm: () => void = () => {}
  onScheduleNextMoonPhase: () => void = () => {}
  onScheduleNextMeteor: () => void = () => {}
  onOpenCalendar: () => void = () => {}
  onOpenWidgetStudio: () => void = () => {}
  onRefreshReminders: () => void = () => {}
  onPreviewReminder: (item: AstronomyReminderItem) => void = () => {}
  onCancelReminder: (id: number) => void = () => {}
  onClearReminders: () => void = () => {}
  onScheduleCountdown: (minutes: number) => void = () => {}
  onScheduleCalendarAt: (timestamp: number) => void = () => {}
  onScheduleAlarm: (hour: number, minute: number) => void = () => {}
  onFetchPushToken: () => void = () => {}
  onStartSatLiveView: () => void = () => {}
  onStartDarkAdaptLiveView: () => void = () => {}
  onStopLiveView: () => void = () => {}
  onPreviewSatPassCard: () => void = () => {}

  aboutToAppear(): void { this.syncToggles() }

  private syncToggles(): void {
    this.meteorOn = this.topicMeteor
    this.planetOn = this.topicPlanet
    this.moonOn = this.topicMoon
    this.solarTermOn = this.topicSolarTerm
    this.satelliteOn = this.satellitePassEnabled
    this.rocketOn = this.topicRocket
    this.transientOn = this.topicTransient
    this.inAppSatPassOn = this.inAppSatellitePassAlertEnabled
    this.highlightOnlyOn = this.subscriptionHighlightOnly
    this.dndOn = this.dndEnabled
    this.dndSatelliteOnlyOn = this.dndSatelliteOnly
  }

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  // 只在偏好落盘(<10ms)期间防重入；后台对账期间保持开关随时流畅响应（新点击自动作废旧 revision）
  private busy(): boolean { return this.preferencesBusy }

  private currentFlags(): SubscriptionTopicFlags {
    return {
      meteor: this.meteorOn,
      planet: this.planetOn,
      moon: this.moonOn,
      solarTerm: this.solarTermOn,
      satellite: this.satelliteOn,
      rocket: ROCKET_LAUNCH_FEATURE_ENABLED ? this.rocketOn : undefined,
      transient: this.transientOn,
      highlightOnly: this.highlightOnlyOn
    }
  }

  private hasAnyTopicEnabled(): boolean {
    return this.meteorOn || this.planetOn || this.moonOn || this.solarTermOn ||
      this.satelliteOn || (ROCKET_LAUNCH_FEATURE_ENABLED && this.rocketOn) || this.transientOn
  }

  private matchedPresetId(): string {
    return activePresetIdForFlags(this.currentFlags(), normalizeTimingMode(this.timingMode))
  }

  private hhmm(minutes: number): string {
    return String(Math.floor(minutes / 60)).padStart(2, '0') + ':' + String(minutes % 60).padStart(2, '0')
  }

  private timingModeLabel(): string {
    const mode = normalizeTimingMode(this.timingMode)
    if (mode === 'day_before') return this.tr('提前一天傍晚', '1 Day Ahead')
    if (mode === 'just_in_time') return this.tr('临场前 1 小时', '1h Before')
    return this.tr('智能最佳窗口', 'Smart Window')
  }

  private astronomyTopicTimingHint(smartZh: string, smartEn: string): string {
    const mode = normalizeTimingMode(this.timingMode)
    if (mode === 'day_before') return this.tr('前一日 19:00 预告 · 本地提醒', 'Day before 19:00 · Local')
    if (mode === 'just_in_time') return this.tr('发生前 1 小时 · 本地提醒', '1h before event · Local')
    return this.tr(smartZh, smartEn)
  }

  private reminderTimeText(item: AstronomyReminderItem): string {
    const dt = item.dateTime
    if (dt === null || dt === undefined) return this.t('倒计时或周期提醒 · 由系统管理')
    const pad = (v: number): string => String(v).padStart(2, '0')
    return `${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}`
  }

  private sourceBadgeText(item: AstronomyReminderItem): string {
    if (item.subscription === 'widget') return this.tr('小组件', 'Widget')
    if (item.subscription === 'astronomy' || item.subscription === 'satellite') return this.tr('自动订阅', 'Auto')
    return this.tr('日历预约', 'Booked')
  }

  private chooseQuietTime(start: boolean): void {
    const minutes = start ? this.dndStartMinutes : this.dndEndMinutes
    this.getUIContext().showTimePickerDialog({
      selected: new Date(2026, 0, 1, Math.floor(minutes / 60), minutes % 60),
      useMilitaryTime: true,
      onAccept: (value: TimePickerResult) => {
        if (value.hour === undefined || value.minute === undefined) return
        if (start) this.onDndStartChange(value.hour * 60 + value.minute)
        else this.onDndEndChange(value.hour * 60 + value.minute)
      }
    })
  }

  @Builder
  hint(text: string) {
    Text(text).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
      .width('100%').padding({ left: 10, right: 10 }).margin({ bottom: 2 })
  }

  @Builder
  action(label: string, enabled: boolean, callback: () => void) {
    Button(label, { type: ButtonType.Normal }).fontSize(panelFontSize(12, this.readableUi))
      .fontColor(this.c.text).backgroundColor(this.c.input).borderRadius(UI_RADIUS_CONTROL)
      .constraintSize({ minHeight: 34 }).padding({ left: 11, right: 11 })
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .enabled(enabled).onClick(() => { callback() })
  }

  @Builder
  topicSwitchRow(param: TopicSwitchParam) {
    Row({ space: 6 }) {
      Column({ space: 2 }) {
        Row({ space: 2 }) {
          Text(param.title)
            .fontSize(panelFontSize(13, this.readableUi))
            .fontWeight(param.isOn ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.c.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '86%' })
          if (param.detailTip.length > 0) {
            InfoTipButton({
              title: param.title,
              tip: param.detailTip,
              iconSize: 13
            })
          }
        }
          .alignItems(VerticalAlign.Center)
          .width('100%')
        Text(param.timingHint)
          .fontSize(panelFontSize(10, this.readableUi))
          .fontColor(this.c.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: param.isOn })
        .width(44).height(24)
        .selectedColor(this.c.accent)
        .enabled(!this.busy())
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .onChange((enabled: boolean) => {
          if (enabled === param.isOn) return
          param.onFlip(enabled)
        })
    }
      .width('100%')
      .padding({ left: 12, right: 10, top: 6, bottom: 6 })
      .backgroundColor(param.isOn ? this.c.soft : this.c.bg)
      .borderRadius(UI_RADIUS_CONTROL)
      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
  }

  build() {
    Column({ space: 8 }) {
      // 0. 仅当用户已打开至少一个订阅主题、却在系统设置中关闭了通知时显示恢复引导条；
      // 平时不单独摆「开启通知」按钮，用户打开任意主题开关或方案时自动按需申请通知权限。
      if (!this.notificationEnabled && this.hasAnyTopicEnabled()) {
        Row({ space: 8 }) {
          Text(this.tr('系统通知已关闭，已订阅提醒暂不会弹出。', 'System notifications are off; subscribed alerts are paused.'))
            .fontSize(panelFontSize(12, this.readableUi))
            .fontColor(this.c.sub).layoutWeight(1)
          this.action(this.tr('去开启', 'Enable'), !this.notificationBusy, () => { this.onRequestAccess() })
        }
          .width('100%')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .backgroundColor(this.c.bg)
          .border({ width: 1, color: this.c.dividerSoft })
          .borderRadius(UI_RADIUS_CARD)
      }

      // 1. 一键订阅方案（懒人模式：点一个方案，全套开关和科学时机自动配好）
      Column({ space: 8 }) {
        Row({ space: 4 }) {
          Text(this.tr('一键订阅方案', 'Quick Presets'))
            .fontSize(panelFontSize(13, this.readableUi))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.text)
          InfoTipButton({
            title: this.tr('一键订阅说明', 'Quick Presets'),
            tip: this.tr('不想逐项调整？直接选择一个观星场景，系统会自动打开对应天象开关并按最佳观测窗口安排提醒时机。',
              'Pick one preset to configure all relevant switches and astronomically optimal alert timing automatically.')
          })
          Blank()
          Text(this.tr('去日历筛选 ↗', 'Calendar ↗'))
            .fontSize(panelFontSize(11, this.readableUi))
            .fontColor(this.c.accent)
            .onClick(() => this.onOpenCalendar())
        }.width('100%').alignItems(VerticalAlign.Center)

        Grid() {
          ForEach(SUBSCRIPTION_PRESETS, (preset: SubscriptionPresetDefinition) => {
            GridItem() {
              Column({ space: 2 }) {
                Text(this.isZh() ? preset.labelZh : preset.labelEn)
                  .fontSize(panelFontSize(12, this.readableUi))
                  .fontWeight(this.matchedPresetId() === preset.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.matchedPresetId() === preset.id ? this.c.onAccent : this.c.text)
                  .maxLines(1)
              }
                .width('100%')
                .height(34)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(this.matchedPresetId() === preset.id ? this.c.accent : this.c.softStrong)
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => {
                  if (this.busy()) return
                  this.onApplyPreset(preset.id)
                })
            }
          }, (preset: SubscriptionPresetDefinition) => preset.id + ':' + (this.matchedPresetId() === preset.id ? '1' : '0'))
        }
          .columnsTemplate('1fr 1fr')
          .columnsGap(6)
          .rowsGap(6)
          .width('100%')
          .height(74)
      }
        .width('100%')
        .padding(10)
        .backgroundColor(this.c.bg)
        .border({ width: 1, color: this.c.dividerSoft })
        .borderRadius(UI_RADIUS_CARD)

      // 2. 简洁主题开关（想开几个开几个，其他全自动）
      Column({ space: 4 }) {
        Row({ space: 4 }) {
          Row({ space: 2 }) {
            Text(this.tr('订阅主题开关', 'Topic Switches'))
              .fontSize(panelFontSize(12, this.readableUi))
              .fontColor(this.c.sub)
            InfoTipButton({
              title: this.tr('本地提醒与云端推送分工', 'Local vs Cloud Alerts'),
              tip: ROCKET_LAUNCH_FEATURE_ENABLED
                ? this.tr('常规天文事件由端侧离线历算并走本地代理提醒（不上传位置）；空间站过境采用「本地优先 + 云端续接」混合模式（近期打开由本地提醒，超过 2 天未开 App 时按约 5 km 模糊网格由华为 Push 自动续接）；火箭发射、亮彗星与极光等突发动态由华为 Push 云端独占推送，全程零重复。',
                  'Predictable sky events run fully offline; station passes use local reminders first and seamlessly hand off to Huawei Push (using a 5 km fuzzed grid) if the app is unopened for >2 days; launches, comets & aurora use Huawei Push exclusively with zero duplicates.')
                : this.tr('常规天文事件由端侧离线历算并走本地代理提醒（不上传位置）；空间站过境采用「本地优先 + 云端续接」混合模式（近期打开由本地提醒，超过 2 天未开 App 时按约 5 km 模糊网格由华为 Push 自动续接）；亮彗星与极光等突发动态由华为 Push 云端独占推送，全程零重复。',
                  'Predictable sky events run fully offline; station passes use local reminders first and seamlessly hand off to Huawei Push (using a 5 km fuzzed grid) if the app is unopened for >2 days; comets & aurora use Huawei Push exclusively with zero duplicates.'),
              iconSize: 13
            })
          }.layoutWeight(1).alignItems(VerticalAlign.Center)
          Row({ space: 4 }) {
            Text(this.tr('仅重磅', 'Major only'))
              .fontSize(panelFontSize(11, this.readableUi))
              .fontColor(this.highlightOnlyOn ? this.c.onAccent : this.c.sub)
          }
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.highlightOnlyOn ? this.c.accent : this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => {
              if (this.busy()) return
              this.highlightOnlyOn = !this.highlightOnlyOn
              this.onToggleHighlightOnly(this.highlightOnlyOn)
            })
        }.width('100%').padding({ left: 2, right: 2, bottom: 2 }).alignItems(VerticalAlign.Center)

        this.topicSwitchRow({
          title: this.tr('流星雨极大', 'Meteor Showers'),
          timingHint: this.astronomyTopicTimingHint('前一晚 19:00 预告 · 本地提醒', 'Night before 19:00 · Local'),
          detailTip: this.tr('年度重点流星雨（如双子座、英仙座、象限仪座等）智能模式下在极大前一晚 19:00 入夜前预告，也可在下方切换通知时机。开启「仅重磅」时仅保留 ZHR 较高的主要流星雨。',
            'Annual major meteor showers alert at 19:00 the evening before peak in Smart mode, or follow your chosen timing mode below. Major-only keeps high-ZHR showers.'),
          isOn: this.meteorOn,
          onFlip: (v: boolean) => { this.meteorOn = v; this.onToggleTopic('meteor', v) }
        })
        this.topicSwitchRow({
          title: this.tr('行星冲日 / 大距 / 合月', 'Planets & Conjunctions'),
          timingHint: this.astronomyTopicTimingHint('智能最佳窗口 · 本地提醒', 'Smart window · Local'),
          detailTip: this.tr('智能模式下西大距与明晨合相在前一晚 20:00 提醒，昏后行星伴月、冲日在日落前提醒，日食与月食提前一天傍晚预告；也可在下方切换统一通知时机。完全由本机离线历算。',
            'In Smart mode, pre-dawn elongations/conjunctions alert the evening before, evening events before sunset, eclipses 1 day ahead. Computed offline.'),
          isOn: this.planetOn,
          onFlip: (v: boolean) => { this.planetOn = v; this.onToggleTopic('planet', v) }
        })
        this.topicSwitchRow({
          title: this.tr('满月、超级月亮与新月', 'Moon Phases'),
          timingHint: this.astronomyTopicTimingHint('傍晚 17:30 赏月 · 本地提醒', 'Evening 17:30 · Local'),
          detailTip: this.tr('智能模式下满月与超级月亮在傍晚 17:30 月升前提醒，新月在入夜前提醒最佳深空暗夜窗口；也可在下方切换统一通知时机。开启「仅重磅」时仅保留满月/超级月亮与新月。',
            'In Smart mode, full/supermoons alert at 17:30 before moonrise and new moons before dark-sky evening. Major-only keeps full, supermoon & new moon.'),
          isOn: this.moonOn,
          onFlip: (v: boolean) => { this.moonOn = v; this.onToggleTopic('moon', v) }
        })
        this.topicSwitchRow({
          title: this.tr('二十四节气与分至点', 'Solar Terms'),
          timingHint: this.astronomyTopicTimingHint('交节当日 09:00 · 本地提醒', 'Morning 09:00 · Local'),
          detailTip: this.tr('二十四节气及二分二至在智能模式下于交节当日早间 09:00 提醒（也可在下方切换时机），并按当前南北半球自动匹配季节文案。开启「仅重磅」时保留春分、夏至、秋分、冬至。',
            'Alerts at 09:00 on each solar term in Smart mode with hemisphere-aware seasonal wording. Major-only keeps equinoxes and solstices.'),
          isOn: this.solarTermOn,
          onFlip: (v: boolean) => { this.solarTermOn = v; this.onToggleTopic('solar_term', v) }
        })
        this.topicSwitchRow({
          title: this.tr('空间站与亮卫星过境', 'Station Passes'),
          timingHint: this.tr(`峰值前 ${this.passLeadMinutes} 分钟 · 本地+云端续接`, `${this.passLeadMinutes}m before peak · Hybrid`),
          detailTip: this.tr(`按当前观测点计算国际空间站（ISS）与中国空间站（天宫）可见过境，在最亮峰值前 ${this.passLeadMinutes} 分钟提醒并避开静默时段。近期使用时由本机离线提醒；超过 2 天未打开应用时，通过华为 Push 按约 5 km 模糊网格自动续接推送（仅绑定匿名推送令牌，不上传精确位置）。`,
            `Tracks visible ISS & Tiangong passes ${this.passLeadMinutes}m before peak respecting quiet hours. Uses offline local reminders first and hands off to Huawei Push via a 5 km fuzzed grid if the app stays closed for >2 days.`),
          isOn: this.satelliteOn,
          onFlip: (v: boolean) => { this.satelliteOn = v; this.onToggleTopic('satellite', v) }
        })
        if (ROCKET_LAUNCH_FEATURE_ENABLED) {
          this.topicSwitchRow({
            title: this.tr('火箭发射与航天任务', 'Rocket Launches'),
            timingHint: this.tr('发射前 30 分钟 · 云端推送', '30m before T-0 · Cloud'),
            detailTip: this.tr('走华为 Push Kit 云端订阅通道：追踪长征、神舟、天舟、力箭、快舟、星舰、猎鹰重型等重点轨道发射（自动过滤日常星链噪音），在发射前 30 分钟推送提醒。',
              'Delivered via Huawei Push Kit cloud subscription 30m before notable orbital launches (Long March, Shenzhou, Starship, etc.).'),
            isOn: this.rocketOn,
            onFlip: (v: boolean) => { this.rocketOn = v; this.onToggleTopic('rocket', v) }
          })
        }
        this.topicSwitchRow({
          title: this.tr('彗星、极光与突发天象', 'Comets & Aurora'),
          timingHint: this.tr('突发即时触达 · 云端推送', 'Live alerts · Cloud'),
          detailTip: this.tr('走华为 Push Kit 云端订阅通道：监测 MPC 亮彗星过近日点、NOAA 地磁暴极光预警（按所在纬度智能过滤）以及突发流星暴雨/新星爆发，云端独占触达，不与本地提醒重复。',
            'Delivered exclusively via Huawei Push Kit for bright MPC comets, latitude-filtered NOAA aurora storms, and sudden meteor outbursts.'),
          isOn: this.transientOn,
          onFlip: (v: boolean) => { this.transientOn = v; this.onToggleTopic('transient', v) }
        })

        if (this.cloudPushStatus.length > 0) {
          Text(this.cloudPushStatus)
            .fontSize(panelFontSize(10, this.readableUi))
            .fontColor(this.c.accent)
            .width('100%')
            .padding({ left: 10, right: 10 })
            .margin({ top: 2, bottom: 2 })
        }
        if (this.astronomySubscriptionStatus.length > 0) {
          Text(this.t(this.astronomySubscriptionStatus))
            .fontSize(panelFontSize(10, this.readableUi))
            .fontColor(this.c.sub)
            .width('100%')
            .padding({ left: 10, right: 10 })
            .margin({ bottom: 2 })
        }
        if (this.satelliteSubscriptionStatus.length > 0) {
          Text(this.t(this.satelliteSubscriptionStatus))
            .fontSize(panelFontSize(10, this.readableUi))
            .fontColor(this.c.sub)
            .width('100%')
            .padding({ left: 10, right: 10 })
            .margin({ bottom: 2 })
        }
      }
        .width('100%')
        .padding(8)
        .backgroundColor(this.c.bg)
        .border({ width: 1, color: this.c.dividerSoft })
        .borderRadius(UI_RADIUS_CARD)

      // 2.5 应用内卫星过境浮窗开关（纯应用内提示，不消耗系统通知权限）
      Column({ space: 4 }) {
        this.topicSwitchRow({
          title: this.tr('应用内卫星过境浮窗', 'In-App Pass Banner'),
          timingHint: this.tr('过境前 30 分钟弹出 3D 卡片 · 应用内', '3D orbit card 30m ahead · In-app'),
          detailTip: this.tr('打开星象仪时，若 30 分钟内有国际空间站或中国空间站（天宫）可见过境，自动在星图上方弹出 3D 轨道过境提醒卡；纯应用内提示，不依赖系统通知权限。',
            'Shows an in-app 3D orbit pass card on the star map whenever ISS or Tiangong has a visible pass within 30 minutes. Works without system notification permission.'),
          isOn: this.inAppSatPassOn,
          onFlip: (v: boolean) => { this.inAppSatPassOn = v; this.onToggleInAppSatellitePassAlert(v) }
        })
      }
        .width('100%')
        .padding(4)
        .backgroundColor(this.c.bg)
        .border({ width: 1, color: this.c.dividerSoft })
        .borderRadius(UI_RADIUS_CARD)

      // 3. 折叠式「时机与静默高级设置」抽屉（通知固定跟随当前地球观测位置，不再单独选自定义区域）
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Column({ space: 2 }) {
            Text(this.tr('通知时机与静默设置', 'Timing & Quiet Hours'))
              .fontSize(panelFontSize(13, this.readableUi))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
            Text(this.tr(
              `${this.timingModeLabel()} · 卫星提前 ${this.passLeadMinutes} 分 · ${this.dndOn ? ('静默 ' + this.hhmm(this.dndStartMinutes) + '–' + this.hhmm(this.dndEndMinutes)) : '未开静默'}`,
              `${this.timingModeLabel()} · Sat ${this.passLeadMinutes}m · ${this.dndOn ? ('Quiet ' + this.hhmm(this.dndStartMinutes) + '–' + this.hhmm(this.dndEndMinutes)) : 'No quiet hours'}`))
              .fontSize(panelFontSize(10, this.readableUi))
              .fontColor(this.c.sub)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

          Text(this.advancedOpen ? this.tr('收起 ▴', 'Hide') : this.tr('展开 ▾', 'Adjust'))
            .fontSize(panelFontSize(11, this.readableUi))
            .fontColor(this.advancedOpen ? this.c.onAccent : this.c.text)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(this.advancedOpen ? this.c.accent : this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
            .onClick(() => {
              this.getUIContext().animateTo({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }, () => {
                this.advancedOpen = !this.advancedOpen
              })
            })
        }.width('100%').alignItems(VerticalAlign.Center)

        if (this.advancedOpen) {
          Column({ space: 10 }) {
            // 天文事件时机策略
            Column({ space: 6 }) {
              Text(this.tr('天文事件提醒时机', 'Astronomy Event Timing'))
                .fontSize(panelFontSize(11, this.readableUi))
                .fontColor(this.c.sub).width('100%')
              Row({ space: 6 }) {
                ForEach(TIMING_MODE_CHOICES, (opt: TimingChoiceItem) => {
                  Text(this.isZh() ? opt.labelZh : opt.labelEn)
                    .fontSize(panelFontSize(11, this.readableUi))
                    .fontWeight(normalizeTimingMode(this.timingMode) === opt.id ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(normalizeTimingMode(this.timingMode) === opt.id ? this.c.onAccent : this.c.text)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(34)
                    .backgroundColor(normalizeTimingMode(this.timingMode) === opt.id ? this.c.accent : this.c.softStrong)
                    .borderRadius(UI_RADIUS_CONTROL)
                    .onClick(() => {
                      if (!this.busy()) this.onTimingModeChange(opt.id)
                    })
                }, (opt: TimingChoiceItem) => opt.id + ':' + (normalizeTimingMode(this.timingMode) === opt.id ? '1' : '0'))
              }.width('100%')
              Text(this.isZh()
                ? (TIMING_MODE_CHOICES.find((x) => x.id === normalizeTimingMode(this.timingMode))?.descZh ?? '')
                : (TIMING_MODE_CHOICES.find((x) => x.id === normalizeTimingMode(this.timingMode))?.descEn ?? ''))
                .fontSize(panelFontSize(10, this.readableUi))
                .fontColor(this.c.sub).width('100%')
            }.width('100%')

            // 卫星过境提前量快选 + 步进
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                Text(this.tr('卫星过境提前提醒', 'Satellite Pass Lead Time'))
                  .fontSize(panelFontSize(11, this.readableUi))
                  .fontColor(this.c.sub).layoutWeight(1)
                this.action('−', !this.busy() && this.passLeadMinutes > 0, () => { this.onLeadChange(-1) })
                Text(this.passLeadMinutes + this.t(' 分钟'))
                  .fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.text)
                this.action('＋', !this.busy() && this.passLeadMinutes < 60, () => { this.onLeadChange(1) })
              }.width('100%').alignItems(VerticalAlign.Center)

              Row({ space: 6 }) {
                ForEach(LEAD_QUICK_OPTIONS, (mins: number) => {
                  Text(String(mins) + this.tr(' 分钟', 'm'))
                    .fontSize(panelFontSize(11, this.readableUi))
                    .fontColor(this.passLeadMinutes === mins ? this.c.onAccent : this.c.text)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(30)
                    .backgroundColor(this.passLeadMinutes === mins ? this.c.accent : this.c.softStrong)
                    .borderRadius(UI_RADIUS_CONTROL)
                    .onClick(() => {
                      if (!this.busy()) this.onSetLeadMinutes(mins)
                    })
                }, (mins: number) => String(mins) + ':' + (this.passLeadMinutes === mins ? '1' : '0'))
              }.width('100%')
            }.width('100%')

            // 静默时段
            Column({ space: 6 }) {
              Row() {
                Row({ space: 2 }) {
                  Text(this.t('静默时段')).fontSize(panelFontSize(13, this.readableUi)).fontColor(this.c.text)
                  InfoTipButton({
                    title: this.t('静默时段'),
                    tip: this.dndSatelliteOnlyOn
                      ? this.tr('默认仅跳过夜间自动订阅的卫星过境；重要天文事件已通过智能窗口提前通知。你在日历中手动预约的单场提醒不受静默时段限制。',
                        'Skips overnight auto-subscribed satellite passes; major sky events alert in the evening. Manual single-event calendar bookings always fire on time.')
                      : this.tr('全类别静默开启时，夜间自动天文预告将自动提前至静默前的安全窗口（默认 19:30），不打扰睡眠；你在日历中手动预约的单场提醒不受静默时段限制。',
                        'Overnight auto astronomy previews shift to a safe pre-quiet window (default 19:30) without waking you. Manual single-event calendar bookings always fire on time.')
                  })
                }.layoutWeight(1).alignItems(VerticalAlign.Center)
                Toggle({ type: ToggleType.Switch, isOn: this.dndOn }).width(44).height(24)
                  .selectedColor(this.c.accent).enabled(!this.busy())
                  .onChange((enabled: boolean) => {
                    if (enabled === this.dndOn) return
                    this.dndOn = enabled
                    this.onToggleDnd(enabled)
                  })
              }.width('100%')

              if (this.dndOn) {
                Row({ space: 8 }) {
                  this.action(this.hhmm(this.dndStartMinutes), !this.busy(), () => { this.chooseQuietTime(true) })
                  Text(this.t('至')).fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.sub)
                  this.action(this.hhmm(this.dndEndMinutes), !this.busy(), () => { this.chooseQuietTime(false) })
                  Blank()
                  Text(this.t('仅限卫星')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub)
                  Toggle({ type: ToggleType.Switch, isOn: this.dndSatelliteOnlyOn }).width(40).height(22)
                    .selectedColor(this.c.accent).enabled(!this.busy())
                    .onChange((enabled: boolean) => {
                      if (enabled === this.dndSatelliteOnlyOn) return
                      this.dndSatelliteOnlyOn = enabled
                      this.onToggleDndSatelliteOnly(enabled)
                    })
                }.width('100%').alignItems(VerticalAlign.Center)
              }
            }.width('100%')
          }
            .width('100%')
            .padding({ top: 4 })
            .transition(uiFadeUpTransition())
        }
      }
        .width('100%')
        .padding(10)
        .backgroundColor(this.c.bg)
        .border({ width: 1, color: this.c.dividerSoft })
        .borderRadius(UI_RADIUS_CARD)

      // 5. 统一「已预约提醒」列表（应用订阅 + 日历预约 + 桌面小组件预约全部聚合）
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Row({ space: 2 }) {
            Text(this.t('已注册提醒（') + String(this.reminderCount) + this.t('）'))
              .fontSize(panelFontSize(13, this.readableUi)).fontColor(this.c.text)
            InfoTipButton({
              title: this.t('已注册提醒'),
              tip: WIDGETS_FEATURE_ENABLED
                ? this.tr('聚合显示自动订阅、日历手动预约与桌面小组件预约的系统代理提醒；在任意位置取消都会同步更新。',
                  'Shows all system agent reminders from subscriptions, calendar bookings, and desktop widgets in sync.')
                : this.tr('聚合显示自动订阅与日历手动预约的系统代理提醒；在任意位置取消都会同步更新。',
                  'Shows all system agent reminders from subscriptions and calendar bookings in sync.')
            })
          }.layoutWeight(1).alignItems(VerticalAlign.Center)
          this.action(this.t('刷新'), !this.notificationBusy, () => { this.onRefreshReminders() })
          if (this.reminders.length > 0) {
            this.action(this.t('清除全部'), !this.notificationBusy, () => { this.onClearReminders() })
          }
        }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8 })
        if (!this.reminderListLoaded && this.reminders.length === 0) {
          this.hint(this.t('点击刷新读取系统提醒。'))
        } else if (this.reminders.length === 0) {
          this.hint(this.t('尚未注册提醒。'))
        } else {
          ForEach(this.reminders, (item: AstronomyReminderItem) => {
            Row({ space: 6 }) {
              Column({ space: 2 }) {
                Row({ space: 4 }) {
                  Text(this.sourceBadgeText(item))
                    .fontSize(panelFontSize(9, this.readableUi))
                    .fontColor(this.c.accent)
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .backgroundColor(this.c.soft)
                    .borderRadius(UI_RADIUS_PILL)
                  Text(item.title).fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.text)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                }.width('100%').alignItems(VerticalAlign.Center)
                Text(this.reminderTimeText(item)).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              this.action(this.t('查看'), !this.notificationBusy, () => { this.onPreviewReminder(item) })
              this.action(this.t('取消'), !this.notificationBusy, () => { this.onCancelReminder(item.reminderId) })
            }
              .width('100%')
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          }, (item: AstronomyReminderItem) => `${item.reminderId}:${item.title}:${item.subscription ?? ''}`)
        }
      }
        .width('100%')
        .padding({ bottom: 8 })
        .backgroundColor(this.c.bg)
        .border({ width: 1, color: this.c.dividerSoft })
        .borderRadius(UI_RADIUS_CARD)

      // 6. 桌面小组件工作台快捷入口（受 WIDGETS_FEATURE_ENABLED 门控）
      if (WIDGETS_FEATURE_ENABLED) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.tr('桌面小组件工作台', 'Desktop Widget Studio'))
              .fontSize(panelFontSize(13, this.readableUi))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
            Text(this.tr('逐张精细调整 8 款桌面卡片样式、地理区域与提醒同步', 'Fine-tune all 8 desktop widgets, regions & synced reminders'))
              .fontSize(panelFontSize(10, this.readableUi))
              .fontColor(this.c.sub)
          }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          this.action(this.tr('打开 ↗', 'Open ↗'), true, () => { this.onOpenWidgetStudio() })
        }
          .width('100%')
          .padding({ left: 12, right: 10, top: 9, bottom: 9 })
          .backgroundColor(this.c.soft)
          .border({ width: 1, color: this.c.border })
          .borderRadius(UI_RADIUS_CARD)
          .alignItems(VerticalAlign.Center)
      }

      if (this.statusText.length > 0) { this.hint(this.t(this.statusText)) }
      if (this.preferencesError.length > 0) { this.hint(this.t(this.preferencesError)) }
      if (this.reminderListError.length > 0) { this.hint(this.t(this.reminderListError)) }
    }.width('100%')
  }
}
