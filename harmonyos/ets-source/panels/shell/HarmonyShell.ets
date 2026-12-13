import { Theme } from '@kit.ArkUI'
import { UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { I18n } from '../../capability/I18n'
import { ViewCenterCoordinateOverlay } from '../overlay/ViewCenterCoordinateOverlay'
import { SpectralLensOverlay } from '../overlay/SpectralLensOverlay'
import { GyroTargetGuide } from '../astro/GyroTargetGuide'
import { OverlayStore } from '../../state/OverlayStore'
import { GyroStore } from '../../state/GyroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// 和谐桌面壳的共享 chrome：承载**不依赖同级拦截**的常驻浮层
// （视图中心坐标叠层、陀螺仪指引、点击反馈气泡）。
//
// 布局壳分发与顶层 Dock 命中靶留在宿主调用点：
//   - 布局壳是宿主 @Builder，经 @BuilderParam 传进子组件会触发真机退出；
//   - 顶层 Dock 命中靶必须与星空触摸层处于**同一层**（`HitTestMode.Block` 只拦同级/其后
//     的兄弟子树），不能并入本组件。
//
// 组件根用 `HitTestMode.Transparent`，确保宿主同级的布局壳仍可命中（子节点照常响应）。
@Component
export struct HarmonyShell {
  @ObjectLink overlayStore: OverlayStore
  @ObjectLink gyroStore: GyroStore

  @Prop isExpandedLayout: boolean
  @Prop viewCoordinatesVisible: boolean
  @Prop primaryText: string
  @Prop secondaryText: string
  @Prop overlayWidth: number
  @Prop overlayLeft: number
  @Prop overlayTop: number
  @Prop hintTop: number
  @Prop actionHint: ResourceStr
  @Prop replayBannerVisible: boolean = false
  @Prop replayBannerText: string = ''
  @Prop starBrightnessHudVisible: boolean = false
  @Prop starBrightnessValue: number = 0.5
  @State c: ThemeSlots = DEFAULT_SLOTS

  onHandleViewCoordinateTouch: (event: TouchEvent) => void = () => {}
  onExitReplay: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Stack() {
      // Sky Guide 风格多光谱透视放大镜（可拖动圆镜 + 旋转转柄切换 9 波段 + 1×/2× 倍率）
      SpectralLensOverlay()
        .width('100%')
        .height('100%')
        .zIndex(9)
        .hitTestBehavior(HitTestMode.Transparent)

      if (this.viewCoordinatesVisible) {
        Stack() {
          ViewCenterCoordinateOverlay({
            store: this.overlayStore,
            primaryText: this.primaryText,
            secondaryText: this.secondaryText,
            labelWidth: this.isExpandedLayout ? 78 : 68,
            onHandleTouch: (event: TouchEvent) => { this.onHandleViewCoordinateTouch(event) }
          })
        }
          .width(this.overlayWidth)
          .position({ x: this.overlayLeft, y: this.overlayTop })
          .zIndex(12)
          .hitTestBehavior(HitTestMode.Default)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      // Gyroscope target guide: it is deliberately visual-only, so it never
      // steals a pan, pinch, or button press from the sky and chrome layers.
      if (this.gyroStore.gyroGuideVisible) {
        Stack() { GyroTargetGuide({ store: this.gyroStore }) }
          .position({ x: this.gyroStore.gyroGuideX, y: this.gyroStore.gyroGuideY })
          .width(44)
          .height(44)
          .zIndex(4)
          .hitTestBehavior(HitTestMode.None)
          .animation({ duration: 130, curve: Curve.Linear })
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      // 临时轨道回放：常驻退出条。只有这一条可点击，其他触摸继续下传。
      if (this.replayBannerVisible) {
        Row() {
          Row({ space: 10 }) {
            Text(this.replayBannerText)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(I18n.t('obs_replay_exit'))
              .id('obs-replay-exit')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.onAccent)
              .padding({ left: 10, right: 10, top: 3, bottom: 3 })
              .backgroundColor(this.c.accent)
              .borderRadius(UI_RADIUS_PILL)
              .onClick(() => { this.onExitReplay() })
          }
            .padding({ left: 16, right: 8, top: 6, bottom: 6 })
            .backgroundColor(this.c.hintPillBg)
            .borderRadius(UI_RADIUS_PILL)
            .border({ width: 0.8, color: this.c.border })
            .shadow({ radius: 20, color: this.c.shadowSoft, offsetX: 0, offsetY: 8 })
            .constraintSize({ maxWidth: Math.min(360, Math.max(220, this.overlayWidth - 32)) })
            .hitTestBehavior(HitTestMode.Default)
        }
          .hitTestBehavior(HitTestMode.Transparent)
          .position({ x: 0, y: this.hintTop })
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .zIndex(22)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      // 点击反馈提示：置顶显示、不拦截触摸。
      if (this.actionHint !== '') {
        Row() {
          Text(this.actionHint)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.text)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .backgroundColor(this.c.hintPillBg)
            .borderRadius(UI_RADIUS_PILL)
            .shadow({ radius: 20, color: this.c.shadowSoft, offsetX: 0, offsetY: 8 })
        }
          .hitTestBehavior(HitTestMode.None)
          .position({ x: 0, y: this.hintTop + (this.replayBannerVisible ? 48 : 0) })
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .zIndex(20)
          // 提示气泡：下滑淡入、上浮淡出
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut })
              .combine(TransitionEffect.translate({ x: 0, y: -12 }).animation({ duration: 220, curve: Curve.Friction })),
            TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseIn })
              .combine(TransitionEffect.translate({ x: 0, y: -8 }).animation({ duration: 220, curve: Curve.EaseIn }))
          ))
      }

      // 双指上下滑调整星点亮度 HUD 胶囊（置顶、不拦截触摸、松手自动淡出）
      if (this.starBrightnessHudVisible) {
        Row() {
          Column({ space: 3 }) {
            Row({ space: 10 }) {
              Text('✦')
                .fontSize(14)
                .fontColor(this.c.accent)
              Text(I18n.t('star_brightness_hud'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c.sub)
              Stack({ alignContent: Alignment.Start }) {
                Row()
                  .width(88)
                  .height(5)
                  .borderRadius(3)
                  .backgroundColor(this.c.chipInactiveBg)
                Row()
                  .width(Math.round(Math.max(0, Math.min(1, this.starBrightnessValue)) * 88))
                  .height(5)
                  .borderRadius(3)
                  .backgroundColor(this.c.accent)
              }
                .width(88)
                .height(5)
              Text(Math.round(Math.max(0, Math.min(1, this.starBrightnessValue)) * 100).toString() + '%')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.c.text)
                .width(38)
                .textAlign(TextAlign.End)
            }
          }
            .alignItems(HorizontalAlign.Center)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.c.hintPillBg)
            .borderRadius(UI_RADIUS_PILL)
            .border({ width: 1, color: this.c.border })
            .shadow({ radius: 20, color: this.c.shadowSoft, offsetX: 0, offsetY: 8 })
        }
          .hitTestBehavior(HitTestMode.None)
          .position({ x: 0, y: this.hintTop + (this.replayBannerVisible ? 44 : 0) + (this.actionHint !== '' ? 44 : 0) })
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .zIndex(21)
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseOut })
              .combine(TransitionEffect.translate({ x: 0, y: -8 }).animation({ duration: 180, curve: Curve.Friction })),
            TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseIn })
              .combine(TransitionEffect.translate({ x: 0, y: -6 }).animation({ duration: 240, curve: Curve.EaseIn }))
          ))
      }
    }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
  }
}
