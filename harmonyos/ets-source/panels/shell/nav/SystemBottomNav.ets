import { Theme } from '@kit.ArkUI'
import { HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit'
import { ShellAction } from '../../../pages/StellariumTypes'
import { getIcon } from '../../../common/ui/ShellIcons'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { panelRouteRoot } from '../../../common/derive/actions'
import {
  DockBackdropTone,
  DockTabColors,
  blendDockTabColors,
  resolveDockTabColors
} from '../../../common/derive/dockContrast'

// HdsTabs 系统底部页签皮肤。TabContent 留空，入口语义和面板仍由宿主管理。
@Component
export struct SystemBottomNav {
  @Prop actions: ShellAction[]
  @Prop activePanel: string
  @Prop panelVisible: boolean
  @Prop languageRevision: number
  @Prop isExpanded: boolean
  @Prop widthPercent: number
  // 额外向下延伸的底部余量（vp），用于给悬浮栏向下弹性让出空间；
  // 通过 barBottomMargin 抵消，保持静止位置不变。
  @Prop bottomMargin: number = 0
  @StorageLink('dockImmersiveEnabled') immersiveEnabled: boolean = true
  @StorageLink('dockNightDisableImmersive') nightDisableImmersive: boolean = false
  @StorageLink('dockMaterialType') materialTypeIndex: number = 0
  @StorageLink('dockMaterialLevel') materialLevelIndex: number = 0
  @StorageLink('dockGlowStrength') glowStrength: number = 20
  @StorageLink('dockBarOpacity') barOpacityPercent: number = 100
  @StorageProp('dockToneFrom') toneFrom: number = 0
  @StorageProp('dockToneTo') toneTo: number = 0
  @StorageProp('dockToneProgress') toneProgress: number = 1
  @State c: ThemeSlots = DEFAULT_SLOTS
  onDockTap: (item: ShellAction) => void = () => {}

  private controller: HdsTabsController = new HdsTabsController()

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private activeIndex(): number {
    const root = panelRouteRoot(this.activePanel)
    const index = this.actions.findIndex((item: ShellAction) => item.panel === root)
    return index >= 0 ? index : 0
  }

  private colorsForTone(tone: DockBackdropTone): DockTabColors {
    return resolveDockTabColors(
      this.c.isNight, tone, this.panelVisible,
      this.c.dockActive, this.c.isNight ? this.c.idleIcon : this.c.icon,
      this.c.dockActiveOnLight, this.c.dockIdleOnLight
    )
  }

  private tabColors(): DockTabColors {
    const fromTone = this.toneFrom === DockBackdropTone.Light ? DockBackdropTone.Light : DockBackdropTone.Dark
    const toTone = this.toneTo === DockBackdropTone.Light ? DockBackdropTone.Light : DockBackdropTone.Dark
    if (fromTone === toTone || this.toneProgress <= 0) return this.colorsForTone(fromTone)
    if (this.toneProgress >= 1) return this.colorsForTone(toTone)
    return blendDockTabColors(this.colorsForTone(fromTone), this.colorsForTone(toTone), this.toneProgress)
  }

  private tabBarStyle(item: ShellAction): BottomTabBarStyle {
    const colors = this.tabColors()
    return new BottomTabBarStyle(getIcon(item.icon, false), item.label)
      .labelStyle({
        selectedColor: colors.selectedColor,
        unselectedColor: colors.unselectedColor
      })
      .iconStyle({
        selectedColor: colors.selectedColor,
        unselectedColor: colors.unselectedColor
      })
  }

  private materialActive(): boolean {
    return this.immersiveEnabled && !(this.c.isNight && this.nightDisableImmersive)
  }

  private materialType(): hdsMaterial.MaterialType {
    if (!this.materialActive()) return hdsMaterial.MaterialType.NONE
    return this.materialTypeIndex === 1 ? hdsMaterial.MaterialType.IMMERSIVE : hdsMaterial.MaterialType.ADAPTIVE
  }

  private materialLevel(): hdsMaterial.MaterialLevel {
    if (this.materialLevelIndex === 1) return hdsMaterial.MaterialLevel.SMOOTH
    if (this.materialLevelIndex === 2) return hdsMaterial.MaterialLevel.GENTLE
    if (this.materialLevelIndex === 3) return hdsMaterial.MaterialLevel.EXQUISITE
    return hdsMaterial.MaterialLevel.ADAPTIVE
  }

  private lightColor(): ResourceColor {
    const strength = Math.max(0, Math.min(100, this.glowStrength))
    if (!this.materialActive() || strength <= 0) return '#00000000'
    const alpha = (strength * 0.005).toFixed(2)
    return this.c.isNight ? `rgba(255, 72, 48, ${alpha})` : `rgba(255, 255, 255, ${alpha})`
  }

  private tabOpacity(): number {
    return Math.max(0.2, Math.min(1, this.barOpacityPercent / 100))
  }

  build() {
    HdsTabs({ barPosition: BarPosition.End, controller: this.controller, index: this.activeIndex() }) {
      ForEach(this.actions, (item: ShellAction) => {
        TabContent() {
        }
        .tabBar(this.tabBarStyle(item))
      }, (item: ShellAction) => item.panel + '/' + this.languageRevision.toString())
    }
      .width(this.isExpanded ? '100%' : this.widthPercent + '%')
      .height(this.isExpanded ? '100%' : 66 + this.bottomMargin)
      // 只让静止的悬浮栏区域响应触摸；下方为弹性预留的额外空间不拦截星空手势。
      .responseRegion({ x: 0, y: 0, width: '100%', height: this.isExpanded ? '100%' : 66 })
      .vertical(false)
      .barOverlap(true)
      .scrollable(false)
      .barFloatingStyle({
        barBottomMargin: this.bottomMargin,
        barOpacity: this.tabOpacity(),
        lightColor: this.lightColor(),
        gradientMask: { maskColor: '#00000000' },
        systemMaterialEffect: {
          materialType: this.materialType(),
          materialLevel: this.materialLevel()
        }
      })
      .onTabBarClick((index: number) => {
        if (index >= 0 && index < this.actions.length) {
          this.onDockTap(this.actions[index])
        }
      })
  }
}
