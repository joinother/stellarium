import { Theme, uiMaterial } from '@kit.ArkUI'
import { ShellAction } from '../../../pages/StellariumTypes'
import { getIcon } from '../../../common/ui/ShellIcons'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import {
  DOCK_FALLBACK_OPACITY_DEFAULT,
  DockBackdropTone,
  DockTabColors,
  blendDockTabColors,
  resolveDockFallbackBarColor,
  resolveDockPressGlowColor,
  resolveDockTabColors
} from '../../../common/derive/dockContrast'

// 系统底部页签皮肤：标准 Tabs 悬浮页签 + ArkUI 系统沉浸材质。
// TabContent 留空，入口语义和面板仍由宿主管理。
@Component
export struct SystemBottomNav {
  @Prop actions: ShellAction[]
  @Prop selectedTabIndex: number
  @Prop panelVisible: boolean
  @Prop languageRevision: number
  @Prop isExpanded: boolean
  @Prop widthPercent: number
  // 额外向下延伸的底部余量（vp），用于给悬浮栏向下弹性让出空间；
  // 通过 barBottomMargin 抵消，保持静止位置不变。
  @Prop bottomMargin: number = 0
  @StorageLink('dockNightImmersiveEnabled') nightImmersiveEnabled: boolean = false
  @StorageProp('dockToneFrom') toneFrom: number = 0
  @StorageProp('dockToneTo') toneTo: number = 0
  @StorageProp('dockToneProgress') toneProgress: number = 1
  @State c: ThemeSlots = DEFAULT_SLOTS
  onDockTap: (item: ShellAction) => void = () => {}

  private immersiveMaterialSupported: boolean = true
  private materialCacheKey: string = ''
  private materialInstance: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    applyShadow: true,
    interactive: true,
    lightEffect: null
  })

  aboutToAppear(): void {
    try {
      this.immersiveMaterialSupported = uiMaterial.isImmersiveMaterialSupported()
    } catch (error) {
      this.immersiveMaterialSupported = false
    }
  }

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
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

  private tabBarStyle(item: ShellAction, index: number): BottomTabBarStyle {
    const colors = this.tabColors()
    // 选中色由宿主同步的 selectedTabIndex 决定，并同时写入每个页签的 selected/unselected 色：
    // 标准 Tabs 在重建或属性变化时可能先按内部索引动画/跳转，但每个页签自身两种状态同色，
    // 因此不会再出现旧页签（如「搜索」）短暂按选中色高亮。
    const tabColor = index === this.selectedTabIndex ? colors.selectedColor : colors.unselectedColor
    return new BottomTabBarStyle(getIcon(item.icon, false), item.label)
      .labelStyle({
        selectedColor: tabColor,
        unselectedColor: tabColor
      })
      .iconStyle({
        selectedColor: tabColor,
        unselectedColor: tabColor
      })
  }

  private materialOn(): boolean {
    // 夜间默认关闭系统沉浸材质（主设置「夜间模式开启沉浸光感」默认关闭），使用 85% 不透明度深色兜底胶囊。
    return this.immersiveMaterialSupported && (!this.c.isNight || this.nightImmersiveEnabled)
  }

  private currentMaterial(): uiMaterial.ImmersiveMaterial {
    const key = this.c.isNight ? 'night' : 'day'
    if (key !== this.materialCacheKey) {
      this.materialCacheKey = key
      this.materialInstance = new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN,
        applyShadow: true,
        interactive: true,
        // 按压光晕颜色按昼夜适配：日间白色，夜间深红，避免夜间点按闪白。
        lightEffect: { color: resolveDockPressGlowColor(this.c.isNight) }
      })
    }
    return this.materialInstance
  }

  build() {
    // index 由宿主同步维护；视觉选中色不依赖 Tabs 原生选中状态（见 tabBarStyle）。
    Tabs({ barPosition: BarPosition.End, index: this.selectedTabIndex }) {
      ForEach(this.actions, (item: ShellAction, index: number) => {
        TabContent() {
        }
        .tabBar(this.tabBarStyle(item, index))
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
        // 去掉默认浅色/深色蒙层；不设置时系统浅色模式下会出现白色渐变背板。
        maskColor: '#00000000',
        // 使用 ArkUI 系统沉浸材质而非 HdsTabs：可按昼夜控制按压光晕颜色。
        systemMaterial: this.materialOn() ? this.currentMaterial() : undefined
      })
      // 材质关闭（夜间默认/不支持）时提供 85% 不透明度深色基底，
      // 避免浅色系统模式下露出白色默认栏底。
      .barBackgroundColor(this.materialOn() ? Color.Transparent : resolveDockFallbackBarColor(this.c.isNight, DOCK_FALLBACK_OPACITY_DEFAULT))
      // 关闭 barOverlap(true) 默认的 COMPONENT_THICK 模糊，避免叠加内部背板与白色磨砂。
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .onTabBarClick((index: number) => {
        if (index >= 0 && index < this.actions.length) {
          this.onDockTap(this.actions[index])
        }
      })
  }
}
