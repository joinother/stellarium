import { abilityAccessCtrl, bundleManager, common, Permissions, Want } from '@kit.AbilityKit'
import { notificationManager } from '@kit.NotificationKit'
import { Theme } from '@kit.ArkUI'
import hilog from '@ohos.hilog'
import { I18n } from '../../capability/I18n'
import { panelFontSize } from '../../common/ui/UiTypography'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyNotificationService } from '../../qability/AstronomyNotificationService'
import { hasCurrentPrivacyConsent } from '../../qability/PrivacyConsent'
import { AR_FEATURE_ENABLED, ROCKET_LAUNCH_FEATURE_ENABLED } from '../../common/config/OhosFeatureFlags'

interface PermissionRowParam {
  title: string
  subtitle: string
  statusText: string
  granted: boolean
  actionLabel: string
  busy: boolean
  onAction: () => void
}

// 系统权限管理卡片（嵌入「设置 → 设备与隐私」的隐私区块）：
// 静默读取位置、相机、系统通知的实时授权状态，不主动弹权限框；
// 用户点击「去授权 / 管理」时按需拉起系统原生授权弹窗或半模态权限设置页，返回后自动刷新。
@Component
export struct PermissionManagementSection {
  @StorageProp('i18nLang') language: string = I18n.getLanguage()
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @Watch('onForegroundChanged')
  @StorageProp('stellariumStartupForeground') appForeground: boolean = true
  @Prop @Watch('onExternalNotificationChanged') notificationEnabledProp: boolean = false

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private preciseLocationGranted: boolean = false
  @State private approxLocationGranted: boolean = false
  @State private cameraGranted: boolean = false
  @State private notificationGranted: boolean = false
  @State private actionBusy: boolean = false

  onNotificationChanged: () => void = () => {}
  onFeedbackHint: (text: string) => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private tr(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  aboutToAppear(): void {
    this.notificationGranted = this.notificationEnabledProp
    void this.refreshAllPermissions()
  }

  private onForegroundChanged(): void {
    if (this.appForeground) {
      void this.refreshAllPermissions()
    }
  }

  private onExternalNotificationChanged(): void {
    this.notificationGranted = this.notificationEnabledProp
  }

  private checkRuntimePermission(permission: Permissions): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION)
      const tokenId = bundleInfo.appInfo.accessTokenId
      const atManager = abilityAccessCtrl.createAtManager()
      return atManager.checkAccessTokenSync(tokenId, permission) === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED
    } catch (_) {
      return false
    }
  }

  private async refreshAllPermissions(): Promise<void> {
    this.preciseLocationGranted = this.checkRuntimePermission('ohos.permission.LOCATION')
    this.approxLocationGranted = this.checkRuntimePermission('ohos.permission.APPROXIMATELY_LOCATION')
    this.cameraGranted = AR_FEATURE_ENABLED ? this.checkRuntimePermission('ohos.permission.CAMERA') : false
    try {
      this.notificationGranted = await AstronomyNotificationService.isEnabled()
    } catch (_) {
      this.notificationGranted = this.notificationEnabledProp
    }
  }

  private hostContext(): common.UIAbilityContext | undefined {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext
    } catch (_) {
      return undefined
    }
  }

  private async manageRuntimePermissions(permissions: Array<Permissions>, alreadyGranted: boolean): Promise<void> {
    if (this.actionBusy) return
    if (!hasCurrentPrivacyConsent()) {
      this.onFeedbackHint(this.tr('请先同意当前隐私协议。', 'Please accept the current privacy policy first.'))
      return
    }
    const context = this.hostContext()
    if (context === undefined) return
    this.actionBusy = true
    try {
      const atManager = abilityAccessCtrl.createAtManager()
      if (!alreadyGranted) {
        const result = await atManager.requestPermissionsFromUser(context, permissions)
        const authResults = result?.authResults ?? []
        const dialogShown = result?.dialogShownResults ?? []
        const anyGranted = authResults.some((code: number) => code === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED)
        const anyDialogShown = dialogShown.some((shown: boolean) => shown === true)
        // 若此前已拒绝过一次导致系统不再弹首次授权框，则自动拉起半模态权限管理页
        if (!anyGranted && !anyDialogShown) {
          await atManager.requestPermissionOnSetting(context, permissions)
        }
      } else {
        await atManager.requestPermissionOnSetting(context, permissions)
      }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[perm-mgr] runtime permission sheet failed: %{public}s', String(error))
      this.openSystemAppPermissions()
    } finally {
      this.actionBusy = false
      await this.refreshAllPermissions()
    }
  }

  private async manageNotificationPermission(): Promise<void> {
    if (this.actionBusy) return
    if (!hasCurrentPrivacyConsent()) {
      this.onFeedbackHint(this.tr('请先同意当前隐私协议。', 'Please accept the current privacy policy first.'))
      return
    }
    const context = this.hostContext()
    if (context === undefined) return
    this.actionBusy = true
    try {
      if (!this.notificationGranted) {
        await AstronomyNotificationService.requestAuthorization(context)
      } else if (typeof notificationManager.openNotificationSettings === 'function') {
        await notificationManager.openNotificationSettings(context)
      } else {
        this.openSystemAppPermissions()
      }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[perm-mgr] notification settings failed: %{public}s', String(error))
      this.openSystemAppPermissions()
    } finally {
      this.actionBusy = false
      await this.refreshAllPermissions()
      this.onNotificationChanged()
    }
  }

  private openSystemAppPermissions(): void {
    const context = this.hostContext()
    if (context === undefined) return
    const bundleName = context.abilityInfo?.bundleName ?? 'com.joinother.skyinstrument'
    const want: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'application_info_entry',
      parameters: {
        pushParams: bundleName
      }
    }
    context.startAbility(want).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[perm-mgr] opened system app permission settings')
    }).catch((): void => {
      this.onFeedbackHint(this.tr('未能打开系统设置，请前往：设置 → 应用和元服务 → 星象仪 → 权限',
        'Could not open Settings. Please visit Settings → Apps → Sky Instrument → Permissions.'))
    })
  }

  private locationGranted(): boolean {
    return this.preciseLocationGranted || this.approxLocationGranted
  }

  private locationStatusText(): string {
    if (this.preciseLocationGranted) return this.tr('精确位置', 'Precise')
    if (this.approxLocationGranted) return this.tr('仅模糊位置', 'Approximate')
    return this.tr('未开启', 'Off')
  }

  @Builder
  permissionRow(param: PermissionRowParam) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(param.title)
            .fontSize(panelFontSize(13, this.readableUi))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.text)
            .maxLines(1)
          Text(param.statusText)
            .fontSize(panelFontSize(10, this.readableUi))
            .fontColor(param.granted ? this.c.accent : this.c.sub)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(param.granted ? this.c.softStrong : this.c.input)
            .borderRadius(6)
            .maxLines(1)
        }.alignItems(VerticalAlign.Center)
        Text(param.subtitle)
          .fontSize(panelFontSize(10, this.readableUi))
          .fontColor(this.c.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

      Button(param.actionLabel, { type: ButtonType.Normal })
        .fontSize(panelFontSize(11, this.readableUi))
        .fontColor(param.granted ? this.c.text : this.c.onAccent)
        .backgroundColor(param.granted ? this.c.input : this.c.accent)
        .borderRadius(UI_RADIUS_CONTROL)
        .height(30)
        .padding({ left: 10, right: 10 })
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .enabled(!param.busy)
        .onClick(() => { param.onAction() })
    }
      .width('100%')
      .padding({ left: 10, right: 8, top: 7, bottom: 7 })
      .backgroundColor(this.c.bg)
      .borderRadius(UI_RADIUS_CONTROL)
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 4 }) {
        Text(this.tr('系统权限管理', 'System Permissions'))
          .fontSize(panelFontSize(13, this.readableUi))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.text)
        InfoTipButton({
          title: this.tr('权限使用说明', 'How Permissions Are Used'),
          tip: this.tr('此处集中展示并管理本应用可由您开关的系统敏感权限（位置、相机、通知），点击即可在应用内半模态修改或撤回。网络访问、触觉振动与系统代理提醒属于基础运行权限，不读取设备序列号，也不用于广告画像。',
            'Review and adjust sensitive permissions (Location, Camera, Notifications) right inside the app via native system sheets. Network, vibration and agent reminder permissions are basic runtime capabilities and never collect device serial numbers or build ad profiles.'),
          iconSize: 13
        })
        Blank()
        Text(this.tr('系统设置 ↗', 'System ↗'))
          .fontSize(panelFontSize(11, this.readableUi))
          .fontColor(this.c.accent)
          .onClick(() => { this.openSystemAppPermissions() })
      }
        .width('100%')
        .padding({ left: 2, right: 2, bottom: 2 })
        .alignItems(VerticalAlign.Center)

      this.permissionRow({
        title: this.tr('位置信息', 'Location'),
        subtitle: this.tr('定位观测地，计算当地星空与过境', 'Locate site for accurate sky & passes'),
        statusText: this.locationStatusText(),
        granted: this.locationGranted(),
        actionLabel: this.locationGranted() ? this.tr('管理', 'Manage') : this.tr('去授权', 'Allow'),
        busy: this.actionBusy,
        onAction: () => {
          void this.manageRuntimePermissions(
            ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'],
            this.locationGranted()
          )
        }
      })

      if (AR_FEATURE_ENABLED) {
        this.permissionRow({
          title: this.tr('相机', 'Camera'),
          subtitle: this.tr('仅用于 AR 实景星空叠加对照', 'Used only for AR live-sky camera overlay'),
          statusText: this.cameraGranted ? this.tr('已允许', 'Allowed') : this.tr('未开启', 'Off'),
          granted: this.cameraGranted,
          actionLabel: this.cameraGranted ? this.tr('管理', 'Manage') : this.tr('去授权', 'Allow'),
          busy: this.actionBusy,
          onAction: () => {
            void this.manageRuntimePermissions(['ohos.permission.CAMERA'], this.cameraGranted)
          }
        })
      }

      this.permissionRow({
        title: this.tr('系统通知', 'Notifications'),
        subtitle: ROCKET_LAUNCH_FEATURE_ENABLED
          ? this.tr('接收已订阅的天象、空间站与火箭推送', 'Receive subscribed sky, station & rocket alerts')
          : this.tr('接收已订阅的天象与空间站推送', 'Receive subscribed sky & station alerts'),
        statusText: this.notificationGranted ? this.tr('已开启', 'On') : this.tr('未开启', 'Off'),
        granted: this.notificationGranted,
        actionLabel: this.notificationGranted ? this.tr('管理', 'Manage') : this.tr('去开启', 'Enable'),
        busy: this.actionBusy,
        onAction: () => {
          void this.manageNotificationPermission()
        }
      })
    }
      .width('100%')
      .padding(10)
      .backgroundColor(this.c.soft)
      .border({ width: 1, color: this.c.dividerSoft })
      .borderRadius(UI_RADIUS_CARD)
      .margin({ bottom: 8 })
  }
}
