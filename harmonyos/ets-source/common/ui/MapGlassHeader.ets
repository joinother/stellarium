import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { UI_RADIUS_PANEL } from './UiTokens'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { MapHeaderRow } from './MapChrome'

// 全屏地图共用大底框顶栏：单个 panelGlassStrong 玻璃卡内包含 32×32 返回圆钮、
// 标题与副标题/来源徽标。地点选点地图与日月食/掩凌全屏地图共用同一大底框规格，
// 返回钮始终在卡片内，不再独立悬浮出界面。
@Component
export struct MapGlassHeader {
  @Prop title: string = ''
  @Prop subtitle: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onBack: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Column() {
      MapHeaderRow({
        title: this.title,
        subtitle: this.subtitle,
        backAccessibility: I18n.t('map_close'),
        onBack: () => { this.onBack() }
      })
    }
      .width('100%')
      .padding(12)
      .backgroundColor(this.c.panelGlassStrong)
      .backdropBlur(28)
      .border({ width: 0.5, color: this.c.border })
      .borderRadius(UI_RADIUS_PANEL)
      .shadow({ radius: 24, color: this.c.shadowSoft, offsetX: 0, offsetY: 10 })
  }
}
