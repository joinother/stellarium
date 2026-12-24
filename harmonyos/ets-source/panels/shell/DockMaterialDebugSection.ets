import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// 仅在 DEV_TOOLS_ENABLED 打开的调试面板中出现，用于现场比较 Dock 的系统页签和材质参数。
@Component
export struct DockMaterialDebugSection {
  @StorageLink('dockUseHdsTabs') useHdsTabs: boolean = true
  @StorageLink('dockImmersiveEnabled') immersiveEnabled: boolean = true
  @StorageLink('dockNightDisableImmersive') nightDisableImmersive: boolean = false
  @StorageLink('dockMaterialType') materialTypeIndex: number = 0
  @StorageLink('dockMaterialLevel') materialLevelIndex: number = 0
  @StorageLink('dockGlowStrength') glowStrength: number = 20
  @StorageLink('dockBarOpacity') barOpacityPercent: number = 100
  @StorageLink('dockContrastMode') contrastMode: number = 0
  @StorageLink('dockContrastThreshold') contrastThreshold: number = 55
  @StorageProp('dockBackdropLuma') backdropLuma: number = 0
  @StorageProp('dockResolvedTone') resolvedTone: number = 0
  @State c: ThemeSlots = DEFAULT_SLOTS

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private levelLabel(): string {
    if (this.materialLevelIndex === 1) return 'SMOOTH'
    if (this.materialLevelIndex === 2) return 'GENTLE'
    if (this.materialLevelIndex === 3) return 'EXQUISITE'
    return 'ADAPTIVE'
  }

  private contrastModeLabel(): string {
    if (this.contrastMode === 1) return '强制深色背景'
    if (this.contrastMode === 2) return '强制浅色背景'
    return '自动'
  }

  private backdropToneLabel(): string {
    return this.resolvedTone === 1 ? '浅色背景' : '深色背景'
  }

  build() {
    Column({ space: 8 }) {
      Text('Dock 沉浸光感调试')
        .fontSize(13)
        .fontColor(this.c.text)
        .width('100%')
        .margin({ top: 10, bottom: 2 })
      Text('系统底部页签与材质参数；关闭系统页签会切回现有自绘 Dock。')
        .fontSize(11)
        .fontColor(this.c.sub)
        .width('100%')

      Row({ space: 8 }) {
        Text('使用 HdsTabs 系统页签').fontSize(12).fontColor(this.c.text).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.useHdsTabs })
          .onChange((value: boolean) => { this.useHdsTabs = value })
      }.width('100%')

      Row({ space: 8 }) {
        Text('启用沉浸材质').fontSize(12).fontColor(this.c.text).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.immersiveEnabled })
          .onChange((value: boolean) => { this.immersiveEnabled = value })
      }.width('100%')

      Row({ space: 8 }) {
        Text('夜间关闭沉浸材质').fontSize(12).fontColor(this.c.text).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.nightDisableImmersive })
          .onChange((value: boolean) => { this.nightDisableImmersive = value })
      }.width('100%')

      Row({ space: 10 }) {
        Text('材质类型').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.materialTypeIndex, min: 0, max: 1, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.materialTypeIndex = Math.round(value) })
        Text(this.materialTypeIndex === 1 ? 'IMMERSIVE' : 'ADAPTIVE')
          .fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Row({ space: 10 }) {
        Text('材质等级').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.materialLevelIndex, min: 0, max: 3, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.materialLevelIndex = Math.round(value) })
        Text(this.levelLabel()).fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Row({ space: 10 }) {
        Text('光感强度').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.glowStrength, min: 0, max: 100, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.glowStrength = Math.round(value) })
        Text(Math.round(this.glowStrength).toString() + '%')
          .fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Row({ space: 10 }) {
        Text('栏不透明度').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.barOpacityPercent, min: 30, max: 100, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.barOpacityPercent = Math.round(value) })
        Text(Math.round(this.barOpacityPercent).toString() + '%')
          .fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Row({ space: 10 }) {
        Text('反色模式').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.contrastMode, min: 0, max: 2, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.contrastMode = Math.round(value) })
        Text(this.contrastModeLabel()).fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Row({ space: 10 }) {
        Text('明暗阈值').fontSize(11).fontColor(this.c.text).width(78)
        Slider({ value: this.contrastThreshold, min: 30, max: 80, step: 1 })
          .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
          .layoutWeight(1)
          .onChange((value: number) => { this.contrastThreshold = Math.round(value) })
        Text(Math.round(this.contrastThreshold).toString())
          .fontSize(11).fontColor(this.c.sub).width(84)
      }.width('100%')

      Text('当前采样亮度 ' + this.backdropLuma.toFixed(1) + ' · 命中 ' + this.backdropToneLabel())
        .fontSize(11)
        .fontColor(this.c.sub)
        .width('100%')
    }
      .width('100%')
      .padding({ left: 10, right: 10, bottom: 8 })
  }
}
