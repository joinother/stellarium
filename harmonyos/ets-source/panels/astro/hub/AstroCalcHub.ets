// 天文计算 Hub 目录页：3 个分区、10 个工具入口。
//
// Hub 只负责导航，不加载任何 get* 计算数据；进入工具行才由 AstroPanel 调
// AstroCalcController.selectAstroTab()，并且打开面板本身只刷新轻量上下文。
// 旧的一级/二级横条已移入本页：astro-group-N 放在分区标题，astro-tab-N 放在工具行。

import { Theme } from '@kit.ArkUI'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { ASTRO_HUB_SECTIONS, AstroHubSection, AstroHubTool } from '../../../common/derive/astroHub'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { getIcon } from '../../../common/ui/ShellIcons'
import { tintMatrixFor } from '../../../common/ui/IconTint'

@Component
export struct AstroCalcHub {
  @ObjectLink store: AstroStore
  @Prop language: string = 'zh'
  @Prop readyPages: string = ''
  @Prop contextText: string = ''
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onOpenTool: (tab: number) => void = () => {}
  onSelectSection: (group: number) => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private fs(base: number): number {
    return uiFontSize(base, this.readableUi, this.uiFontScale)
  }

  private ch(base: number): number {
    return uiControlHeight(base, this.readableUi, this.controlScale)
  }

  private pv(base: number): number {
    return uiChipPaddingV(base, this.controlScale)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  private sectionTitle(section: AstroHubSection): string {
    return this.isZh() ? section.titleZh : section.titleEn
  }

  private sectionSummary(section: AstroHubSection): string {
    return this.isZh() ? section.summaryZh : section.summaryEn
  }

  private toolTitle(tool: AstroHubTool): string {
    return this.isZh() ? tool.titleZh : tool.titleEn
  }

  private toolDescription(tool: AstroHubTool): string {
    return this.isZh() ? tool.descZh : tool.descEn
  }

  private toolPrerequisite(tool: AstroHubTool): string {
    if (this.isZh()) return tool.prereqZh ?? ''
    return tool.prereqEn ?? ''
  }

  private lastViewed(tool: AstroHubTool): boolean {
    return this.store.astroTab === tool.tab
  }

  private isReady(tool: AstroHubTool): boolean {
    if (this.readyPages.length === 0) return false
    return this.readyPages.split(',').indexOf(tool.page) >= 0
  }

  private toolCount(): number {
    let total = 0
    for (let i = 0; i < ASTRO_HUB_SECTIONS.length; i++) {
      total += ASTRO_HUB_SECTIONS[i].tools.length
    }
    return total
  }

  @Builder
  toolCard(tool: AstroHubTool) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(this.toolTitle(tool))
            .fontSize(this.fs(15))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.textStrong)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.lastViewed(tool)) {
            Text(this.t('上次查看', 'Last viewed'))
              .fontSize(this.fs(9))
              .fontColor(this.c.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
          }
          if (this.isReady(tool)) {
            Text(this.t('已生成', 'Generated'))
              .fontSize(this.fs(9))
              .fontColor(this.c.success)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.c.softStrong)
              .borderRadius(UI_RADIUS_PILL)
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        Text(this.toolDescription(tool))
          .fontSize(this.fs(11.5))
          .lineHeight(this.fs(16))
          .fontColor(this.c.sub)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (this.toolPrerequisite(tool).length > 0) {
          Text(this.toolPrerequisite(tool))
            .fontSize(this.fs(9.5))
            .fontColor(this.c.warning)
            .padding({ left: 7, right: 7, top: this.pv(2), bottom: this.pv(2) })
            .backgroundColor(this.c.soft)
            .border({ width: 0.5, color: this.c.border })
            .borderRadius(UI_RADIUS_PILL)
        }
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
      .padding({ left: 13, right: 11, top: 11, bottom: 11 })
      .backgroundColor(this.c.rowBg)
      .border({ width: 0.6, color: this.c.border })
      .borderRadius(UI_RADIUS_CARD)
      .id('astro-tab-' + tool.tab.toString())
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
      .onClick(() => { this.onOpenTool(tool.tab) })
  }

  @Builder
  sectionBlock(section: AstroHubSection) {
    Column({ space: 7 }) {
      Row({ space: 8 }) {
        Row()
          .width(3)
          .height(16)
          .borderRadius(2)
          .backgroundColor(this.store.astroGroup === section.group ? this.c.accent : this.c.border)
        Column({ space: 1 }) {
          Text(this.sectionTitle(section))
            .fontSize(this.fs(17))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.textStrong)
            .maxLines(1)
          Text(this.sectionSummary(section))
            .fontSize(this.fs(10.5))
            .fontColor(this.c.sub)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        Text(section.tools.length.toString())
          .fontSize(this.fs(10))
          .fontColor(this.store.astroGroup === section.group ? this.c.onAccent : this.c.sub)
          .padding({ left: 8, right: 8, top: this.pv(3), bottom: this.pv(3) })
          .backgroundColor(this.store.astroGroup === section.group ? this.c.accent : this.c.softStrong)
          .borderRadius(UI_RADIUS_PILL)
      }
        .width('100%')
        .id('astro-group-' + section.group.toString())
        .padding({ left: 2, right: 2, top: 4, bottom: 2 })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
        .onClick(() => { this.onSelectSection(section.group) })

      ForEach(section.tools, (tool: AstroHubTool) => {
        this.toolCard(tool)
      }, (tool: AstroHubTool) => tool.page)
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
  }

  build() {
    Column({ space: 12 }) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.t('天文计算', 'Astronomy tools'))
              .fontSize(this.fs(18))
              .fontWeight(FontWeight.Bold)
              .fontColor(this.c.textStrong)
              .maxLines(1)
            Text(this.t('选择一个工具；进入后才开始计算数据。', 'Pick a tool; data loading starts after you enter.'))
              .fontSize(this.fs(11))
              .fontColor(this.c.sub)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          Text(this.isZh() ? this.toolCount().toString() + ' 项' : this.toolCount().toString() + ' tools')
            .fontSize(this.fs(9.5))
            .fontColor(this.c.accent)
            .padding({ left: 8, right: 8, top: this.pv(3), bottom: this.pv(3) })
            .backgroundColor(this.c.softStrong)
            .borderRadius(UI_RADIUS_PILL)
        }
          .width('100%')
          .alignItems(VerticalAlign.Center)

        Row({ space: 6 }) {
          Text(this.contextText.length > 0 ? this.contextText : this.t('本地天文计算', 'Local astronomy'))
            .fontSize(this.fs(10.5))
            .fontColor(this.c.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.t('离线优先', 'Offline-first'))
            .fontSize(this.fs(9.5))
            .fontColor(this.c.accent)
        }
          .width('100%')
          .constraintSize({ minHeight: this.ch(30) })
          .padding({ left: 10, right: 10, top: this.pv(4), bottom: this.pv(4) })
          .backgroundColor(this.c.soft)
          .border({ width: 0.6, color: this.c.border })
          .borderRadius(UI_RADIUS_CONTROL)
          .alignItems(VerticalAlign.Center)
      }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 2, bottom: 2 })

      ForEach(ASTRO_HUB_SECTIONS, (section: AstroHubSection) => {
        this.sectionBlock(section)
      }, (section: AstroHubSection) => section.group.toString())

      Text(this.t('进入工具页后可用左上角返回键回到此目录；系统返回键同样先回目录。',
        'Use the top-left back arrow to return here; system back also returns to this hub first.'))
        .fontSize(this.fs(10))
        .lineHeight(this.fs(15))
        .fontColor(this.c.sub)
        .width('100%')
        .padding({ left: 4, right: 4, top: 2, bottom: 8 })
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 2, right: 2, top: 2, bottom: 8 })
  }
}
