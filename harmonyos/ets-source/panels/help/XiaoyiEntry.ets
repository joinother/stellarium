import { Theme } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit'
import { FunctionComponent, FunctionController } from '@kit.AgentFrameworkKit'
import { I18n } from '../../pages/I18n'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { getIcon } from '../../common/ui/ShellIcons'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { XIAOYI_AGENT_ID } from '../../common/config/XiaoyiAssistantConfig'
import {
  isXiaoyiDeviceSupported,
  xiaoyiAgentConfigured,
  xiaoyiFailureMessageKey,
  xiaoyiReasonFromError
} from '../../common/derive/xiaoyiSupport'

// 帮助中心里的小艺在线入口（受 XIAOYI_ASSISTANT_ENABLED 与 agentId 双重门控）。
//
// 首期只做“展开 → 说明 → 检查 → 官方按钮”的最小链路：
// - 默认折叠，不发起网络检查；
// - 不传 queryText，不附带位置、时间或观测记录；
// - 官方 FunctionComponent 由平台提供，应用不尝试替换或程序化拉起。

@Component
export struct XiaoyiEntry {
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private expanded: boolean = false
  @State private checking: boolean = false
  @State private available: boolean = false
  @State private failureKey: string = ''
  private checkTimer: number = 0
  private checkGeneration: number = 0

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  aboutToDisappear(): void {
    this.cancelCheck()
  }

  private stopCheckTimer(): void {
    if (this.checkTimer !== 0) {
      clearTimeout(this.checkTimer)
      this.checkTimer = 0
    }
  }

  private cancelCheck(): void {
    this.checkGeneration += 1
    this.stopCheckTimer()
    this.checking = false
  }

  private toggleExpanded(): void {
    if (this.expanded) {
      this.expanded = false
      this.cancelCheck()
      this.available = false
      this.failureKey = ''
      return
    }
    this.expanded = true
    this.startCheck()
  }

  private startCheck(): void {
    if (!xiaoyiAgentConfigured(XIAOYI_AGENT_ID)) {
      this.available = false
      this.failureKey = xiaoyiFailureMessageKey('not-configured')
      return
    }
    if (!isXiaoyiDeviceSupported(deviceInfo.deviceType) ||
      !canIUse('SystemCapability.AI.Agent.AgentKit')) {
      this.available = false
      this.failureKey = xiaoyiFailureMessageKey('unsupported-device')
      return
    }
    const hostContext = this.getUIContext().getHostContext()
    if (hostContext === undefined) {
      this.available = false
      this.failureKey = xiaoyiFailureMessageKey('internal')
      return
    }
    const context = hostContext as common.UIAbilityContext
    const agentController = new FunctionController()
    this.cancelCheck()
    this.available = false
    this.failureKey = ''
    this.checking = true
    const generation = this.checkGeneration + 1
    this.checkGeneration = generation
    this.checkTimer = setTimeout((): void => {
      if (generation !== this.checkGeneration) return
      this.checkGeneration += 1
      this.checkTimer = 0
      this.checking = false
      this.failureKey = xiaoyiFailureMessageKey('timeout')
    }, 8000)
    agentController.isAgentSupport(context, XIAOYI_AGENT_ID)
      .then((supported: boolean): void => {
        if (generation !== this.checkGeneration) return
        this.stopCheckTimer()
        this.checking = false
        this.available = supported
        if (!supported) this.failureKey = xiaoyiFailureMessageKey('unavailable')
      })
      .catch((error: BusinessError): void => {
        if (generation !== this.checkGeneration) return
        this.stopCheckTimer()
        this.checking = false
        this.available = false
        this.failureKey = xiaoyiFailureMessageKey(xiaoyiReasonFromError(error.code))
      })
  }

  private handleLaunchError(error: BusinessError): void {
    this.available = false
    const reason = xiaoyiReasonFromError(error.code)
    if (reason === 'unavailable') {
      this.failureKey = xiaoyiFailureMessageKey('launch-failed')
    } else {
      this.failureKey = xiaoyiFailureMessageKey(reason)
    }
  }

  build() {
    Column({ space: 8 }) {
      Button() {
        Row({ space: 10 }) {
          Column({ space: 3 }) {
            Text(I18n.t('help_xiaoyi_entry_title'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.textStrong)
              .width('100%')
            Text(I18n.t('help_xiaoyi_entry_hint'))
              .fontSize(11)
              .fontColor(this.c.sub)
              .lineHeight(16)
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Image(getIcon('chevron_right', false))
            .width(18)
            .height(18)
            .supportSvg2(true)
            .colorFilter(tintMatrixFor(this.c.iconSecondary))
        }
        .width('100%')
        .padding({ left: 12, right: 10, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)
      }
      .id('help-xiaoyi-entry')
      .width('100%')
      .padding(0)
      .backgroundColor(this.c.rowBg)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_CARD)
      .onClick(() => { this.toggleExpanded() })
      .accessibilityText(I18n.t('help_xiaoyi_entry_title') + '. ' + I18n.t('help_xiaoyi_entry_hint'))

      if (this.expanded) {
        Column({ space: 9 }) {
          Text(I18n.t('help_xiaoyi_notice_title'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.textStrong)
            .width('100%')
          Text(I18n.t('help_xiaoyi_notice_body'))
            .fontSize(11)
            .fontColor(this.c.sub)
            .lineHeight(17)
            .width('100%')

          if (this.checking) {
            Row({ space: 8 }) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(this.c.accent)
              Text(I18n.t('help_xiaoyi_checking'))
                .fontSize(12)
                .fontColor(this.c.sub)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          } else if (this.available) {
            Text(I18n.t('help_xiaoyi_available'))
              .fontSize(12)
              .fontColor(this.c.text)
              .lineHeight(17)
              .width('100%')
            Row() {
              FunctionComponent({
                agentId: XIAOYI_AGENT_ID,
                onError: (error: BusinessError): void => { this.handleLaunchError(error) }
              })
            }
            .width('100%')
          } else {
            if (this.failureKey.length > 0) {
              Text(I18n.t(this.failureKey))
                .fontSize(12)
                .fontColor(this.c.sub)
                .lineHeight(17)
                .width('100%')
            }
            Button(I18n.t('help_xiaoyi_retry'))
              .id('help-xiaoyi-retry')
              .fontSize(12)
              .fontColor(this.c.textStrong)
              .backgroundColor(this.c.bg)
              .border({ width: 0.5, color: this.c.border })
              .borderRadius(UI_RADIUS_CONTROL)
              .height(34)
              .width('100%')
              .onClick(() => { this.startCheck() })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 11, bottom: 12 })
        .backgroundColor(this.c.rowBg)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_CARD)
      }
    }
    .width('100%')
    .margin({ top: 8 })
  }
}
