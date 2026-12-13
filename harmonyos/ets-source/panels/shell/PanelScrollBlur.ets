// 面板滚动渐进模糊层与细分隔线。
// 滚动进度经 AppStorage 下发，只让这两个小节点重绘，避免宿主面板在滚动时
// 因 @State 变化重建整块 panelContent（观测列表因此出现滑动卡顿）。
@Component
export struct PanelScrollBlurLayer {
  @StorageProp('stellariumPanelScrollBlur') private progress: number = 0
  @Prop glassStrong: ResourceColor = 'rgba(15, 20, 30, 0.82)'

  build() {
    Column()
      .width('100%')
      .height('100%')
      .backdropBlur(this.progress > 0.02 ? Math.round(this.progress * 22) : 0)
      .linearGradient({
        direction: GradientDirection.Bottom,
        colors: [
          [this.glassStrong, 0.0],
          [this.glassStrong, 0.78],
          [Color.Transparent, 1.0]
        ]
      })
      .opacity(this.progress)
      .hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct PanelScrollBlurDivider {
  @StorageProp('stellariumPanelScrollBlur') private progress: number = 0
  @Prop dividerColor: ResourceColor = 'rgba(255,255,255,0.12)'

  build() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.dividerColor)
      .opacity(this.progress * 0.65)
      .hitTestBehavior(HitTestMode.None)
  }
}
