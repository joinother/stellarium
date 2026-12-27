import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { getIcon } from '../../common/ui/ShellIcons'
import { tintMatrixFor } from '../../common/ui/IconTint'
import { HelpPanelAction, HelpTaskDefinition, findHelpTask } from '../../common/derive/help/HelpCatalog'

// 单个帮助任务：只读步骤 + 最多一个面板跳转按钮。
// 打开面板由宿主处理，本组件不执行命令，也不改变任何用户数据。

@Component
export struct HelpTaskView {
  @Prop taskId: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onBack: () => void = () => {}
  onOpenPanel: (panel: string, layerTab?: number) => void = () => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  private currentTask(): HelpTaskDefinition {
    return findHelpTask(this.taskId)
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Button() {
          Row({ space: 4 }) {
            Image(getIcon('back', false))
              .width(18)
              .height(18)
              .supportSvg2(true)
              .colorFilter(tintMatrixFor(this.c.iconSecondary))
            Text(I18n.t('help_back'))
              .fontSize(13)
              .fontColor(this.c.text)
          }
          .alignItems(VerticalAlign.Center)
        }
        .id('help-task-back')
        .padding({ left: 6, right: 8, top: 4, bottom: 4 })
        .backgroundColor(Color.Transparent)
        .alignSelf(ItemAlign.Start)
        .onClick(() => { this.onBack() })

        Text(I18n.t(this.currentTask().titleKey))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.textStrong)
          .width('100%')
        Text(I18n.t(this.currentTask().summaryKey))
          .fontSize(12)
          .fontColor(this.c.sub)
          .lineHeight(18)
          .width('100%')

        Column({ space: 10 }) {
          ForEach(this.currentTask().stepKeys, (stepKey: string, index: number) => {
            Row({ space: 10 }) {
              Text((index + 1).toString())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c.accent)
                .textAlign(TextAlign.Center)
                .width(22)
                .height(22)
                .backgroundColor(this.c.soft)
                .borderRadius(11)
              Text(I18n.t(stepKey))
                .fontSize(13)
                .fontColor(this.c.text)
                .lineHeight(19)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (stepKey: string): string => stepKey)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 12, bottom: 12 })
        .backgroundColor(this.c.rowBg)
        .border({ width: 0.5, color: this.c.border })
        .borderRadius(UI_RADIUS_CARD)

        ForEach(this.currentTask().panelActions, (action: HelpPanelAction) => {
          Button() {
            Row({ space: 8 }) {
              Text(I18n.format('help_open_panel', [I18n.t(action.panelKey)]))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c.textStrong)
                .layoutWeight(1)
              Image(getIcon('chevron_right', false))
                .width(17)
                .height(17)
                .supportSvg2(true)
                .colorFilter(tintMatrixFor(this.c.iconSecondary))
            }
            .width('100%')
            .padding({ left: 12, right: 10 })
            .alignItems(VerticalAlign.Center)
          }
          .id('help-open-panel-' + action.panel)
          .width('100%')
          .height(42)
          .padding(0)
          .backgroundColor(this.c.bg)
          .border({ width: 0.5, color: this.c.border })
          .borderRadius(UI_RADIUS_CONTROL)
          .onClick(() => { this.onOpenPanel(action.panel, action.layerTab) })
        }, (action: HelpPanelAction): string => action.panel)
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 0, bottom: 12 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Auto)
    .scrollBarWidth(4)
    .scrollBarColor(this.c.scrollbar)
  }
}
