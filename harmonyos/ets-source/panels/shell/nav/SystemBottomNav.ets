import { Theme, uiMaterial } from '@kit.ArkUI'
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

// 系统底部页签皮肤：标准 Tabs 悬浮页签 + ArkUI 系统沉浸材质。
// TabContent 留空，入口语义和面板仍由宿主管理。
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
  @StorageLink('dockNightDisableImmersive') nightDisableImmersive: boolean = true
  @StorageLink('dockMaterialStyle') materialStyleIndex: number = 1
  @StorageLink('dockLightEffectEnabled') materialLightEffectEnabled: boolean = false
  @StorageLink('dockInteractiveEnabled') materialInteractiveEnabled: boolean = true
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

  private materialUseEnabled(): boolean {
    return this.immersiveEnabled && !(this.c.isNight && this.nightDisableImmersive)
  }

  private materialOn(): boolean {
    return this.materialUseEnabled() && this.immersiveMaterialSupported
  }

  private createMaterial(styleIndex: number, lightEffect: boolean, interactive: boolean): uiMaterial.ImmersiveMaterial {
    let style: uiMaterial.ImmersiveStyle = uiMaterial.ImmersiveStyle.THIN
    if (styleIndex === 0) style = uiMaterial.ImmersiveStyle.ULTRA_THIN
    else if (styleIndex === 2) style = uiMaterial.ImmersiveStyle.REGULAR
    else if (styleIndex === 3) style = uiMaterial.ImmersiveStyle.THICK
    else if (styleIndex === 4) style = uiMaterial.ImmersiveStyle.ULTRA_THICK
    return new uiMaterial.ImmersiveMaterial({
      style: style,
      applyShadow: true,
      interactive: interactive,
      // lightEffect: null 关闭系统材质自带的按压光效（系统浅色模式下会在点按时照亮整条胶囊）；
      // 传入白色光效则恢复系统默认按压光效，供调试面板对照。
      lightEffect: lightEffect ? { color: Color.White } : null
    })
  }

  private currentMaterial(): uiMaterial.ImmersiveMaterial {
    const key = this.materialStyleIndex.toString() + '|' +
      (this.materialLightEffectEnabled ? '1' : '0') + '|' +
      (this.materialInteractiveEnabled ? '1' : '0')
    if (key !== this.materialCacheKey) {
      this.materialCacheKey = key
      this.materialInstance = this.createMaterial(
        this.materialStyleIndex, this.materialLightEffectEnabled, this.materialInteractiveEnabled)
    }
    return this.materialInstance
  }

  build() {
    Tabs({ barPosition: BarPosition.End, index: this.activeIndex() }) {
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
        // 去掉默认浅色/深色蒙层；不设置时系统浅色模式下会出现白色渐变背板。
        maskColor: '#00000000',
        // 使用 ArkUI 系统沉浸材质而非 HdsTabs：可显式关闭材质自带的按压白色光晕。
        systemMaterial: this.materialOn() ? this.currentMaterial() : undefined
      })
      // 材质关闭（夜间或调试开关）时提供深色半透明基底，避免浅色系统模式下露出白色默认栏底。
      .barBackgroundColor(this.materialOn() ? Color.Transparent : this.c.overlayPanel)
      // 关闭 barOverlap(true) 默认的 COMPONENT_THICK 模糊，避免叠加内部背板与白色磨砂。
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .onTabBarClick((index: number) => {
        if (index >= 0 && index < this.actions.length) {
          this.onDockTap(this.actions[index])
        }
      })
  }
}
