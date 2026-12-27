import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { getIcon } from '../../common/ui/ShellIcons'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { HELP_TASKS, HelpTaskDefinition } from '../../common/derive/help/HelpCatalog'
import { XIAOYI_ASSISTANT_ENABLED } from '../../common/config/OhosFeatureFlags'
import { XIAOYI_AGENT_ID } from '../../common/config/XiaoyiAssistantConfig'
import { xiaoyiAgentConfigured } from '../../common/derive/xiaoyiSupport'
import { XiaoyiEntry } from './XiaoyiEntry'

// 帮助首页：本地任务目录 + 工具入口。所有内容离线可用；
// 任务页只读，不在这里执行时间、地点、观测计划或记录变更。

@Component
export struct HelpHome {
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onSelectTask: (taskId: string) => void = () => {}
  onOpenTools: () => void = () => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        Text(I18n.t('help_home_title'))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.textStrong)
          .width('100%')
        Text(I18n.t('help_home_intro'))
          .fontSize(12)
          .fontColor(this.c.sub)
          .lineHeight(18)
          .width('100%')
          .margin({ bottom: 4 })

        Text(I18n.t('help_home_tasks_title'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.sub)
          .width('100%')
          .margin({ top: 4 })

        ForEach(HELP_TASKS, (task: HelpTaskDefinition) => {
          Button() {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(I18n.t(task.titleKey))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.c.textStrong)
                  .width('100%')
                Text(I18n.t(task.summaryKey))
                  .fontSize(12)
                  .fontColor(this.c.sub)
                  .lineHeight(17)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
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
            .padding({ left: 12, right: 10, top: 11, bottom: 11 })
            .alignItems(VerticalAlign.Center)
          }
          .id('help-task-' + task.id)
          .width('100%')
          .padding(0)
          .backgroundColor(this.c.rowBg)
          .border({ width: 0.5, color: this.c.border })
          .borderRadius(UI_RADIUS_CARD)
          .onClick(() => { this.onSelectTask(task.id) })
          .accessibilityText(I18n.t(task.titleKey) + '. ' + I18n.t(task.summaryKey))
        }, (task: HelpTaskDefinition): string => task.id)

        Text(I18n.t('help_home_tools_title'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.sub)
          .width('100%')
          .margin({ top: 10 })
        Text(I18n.t('help_home_tools_hint'))
          .fontSize(11)
          .fontColor(this.c.sub)
          .lineHeight(16)
          .width('100%')
        Button(I18n.t('panel_tools_data'))
          .id('help-open-tools')
          .fontSize(13)
          .fontColor(this.c.textStrong)
          .backgroundColor(this.c.bg)
          .border({ width: 0.5, color: this.c.border })
          .borderRadius(UI_RADIUS_CONTROL)
          .height(38)
          .width('100%')
          .onClick(() => { this.onOpenTools() })

        Text(I18n.t('help_home_offline_note'))
          .fontSize(11)
          .fontColor(this.c.tertiary)
          .lineHeight(16)
          .width('100%')
          .margin({ top: 6, bottom: 6 })

        if (XIAOYI_ASSISTANT_ENABLED && xiaoyiAgentConfigured(XIAOYI_AGENT_ID)) {
          XiaoyiEntry()
        }
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 2 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Auto)
    .scrollBarWidth(4)
    .scrollBarColor(this.c.scrollbar)
  }
}
