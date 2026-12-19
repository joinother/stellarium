import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { tintMatrixFor } from './IconTint'
import { UI_RADIUS_PILL } from './UiTokens'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// 全屏地图共用大底框头部行：32×32 返回圆钮 + 标题 + 来源/状态徽标，
// 由地点选点地图、日月食/掩凌地图共用，关闭钮始终位于大底框内部。
@Component
export struct MapHeaderRow {
  @Prop title: string = ''
  @Prop subtitle: string = ''
  @Prop badge: string = ''
  @Prop backAccessibility: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onBack: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Row({ space: 8 }) {
      Row() {
        Image($r('app.media.ic_back')).width(16).height(16)
          .supportSvg2(true).colorFilter(tintMatrixFor(this.c.text))
      }
        .width(32).height(32).justifyContent(FlexAlign.Center)
        .backgroundColor(this.c.soft)
        .borderRadius(UI_RADIUS_PILL)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .accessibilityText(this.backAccessibility.length > 0 ? this.backAccessibility : I18n.t('map_close'))
        .onClick(() => { this.onBack() })
      Text(this.title)
        .fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(this.c.text).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.badge.length > 0) {
        Text(this.badge)
          .fontSize(10).fontColor(this.c.sub)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor(this.c.soft)
          .borderRadius(UI_RADIUS_PILL)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      } else if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(10).fontColor(this.c.sub)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      Blank()
    }
      .width('100%')
      .alignItems(VerticalAlign.Center)
  }
}

// 全屏地图右侧/表单共用 40×40 玻璃圆钮。busy 时用主题色 spinner，
// 不通过降低整颗按钮透明度表示加载，避免视觉发灰。
@Component
export struct MapToolIconButton {
  @Prop icon: Resource = $r('app.media.ic_recenter')
  @Prop iconSize: number = 18
  @Prop busy: boolean = false
  @Prop active: boolean = false
  @Prop buttonId: string = ''
  @Prop a11yLabel: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onTap: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Row() {
      if (this.busy) {
        LoadingProgress().width(18).height(18).color(this.c.accent)
      } else {
        Image(this.icon).width(this.iconSize).height(this.iconSize)
          .supportSvg2(true)
          .colorFilter(tintMatrixFor(this.active ? this.c.accent : this.c.text))
      }
    }
      .width(40).height(40).justifyContent(FlexAlign.Center)
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(22)
      .border({ width: 0.5, color: this.active ? this.c.accent : this.c.border })
      .borderRadius(UI_RADIUS_PILL)
      .shadow({ radius: 14, color: this.c.shadowSoft, offsetX: 0, offsetY: 6 })
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .id(this.buttonId)
      .accessibilityText(this.a11yLabel)
      .onClick(() => { this.onTap() })
  }
}
