import { Theme } from '@kit.ArkUI'
import { UI_OPTION_ANIMATION_MS, UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { ARStore } from '../../state/ARStore'
import { GyroStore } from '../../state/GyroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// AR 实景观星与光学标定面板（`activePanel === 'ar'`）。
//
// 实时能力：Camera Kit → OH_NativeImage → OpenGL ES 单通 GPU 融合，支持四模式实时合成
// （智能地景遮挡 / 星空叠加 / 星穹门户 / 纯净星空）、昼夜自适应防反抠、真实镜头等效焦距自动 FOV 标定、
// 焦段切换、夜间无穷远锁焦、画面曝光补偿，以及全屏单指拖星校准与零偏持久化。
interface ArOptionItem {
  id: string
  label: string
}

@Component
export struct ARPreviewPanel {
  @ObjectLink arStore: ARStore
  @ObjectLink gyroStore: GyroStore
  @State c: ThemeSlots = DEFAULT_SLOTS
  onToggleCamera: () => void = () => {}
  onSetSkyBlend: (value: number) => void = () => {}
  onSetCameraFov: (fovDeg: number) => void = () => {}
  onResetAutoFov: () => void = () => {}
  onSetZoomPreset: (zoomRatio: number) => void = () => {}
  onSetFocusMode: (mode: string) => void = () => {}
  onSetExposureBias: (ev: number) => void = () => {}
  onSetSceneLighting: (lighting: string) => void = () => {}
  onNudgeCompass: (deltaDeg: number) => void = () => {}
  onNudgeAltitude: (deltaDeg: number) => void = () => {}
  onResetCompass: () => void = () => {}
  onClosePanelForFullAr: () => void = () => {}
  onSetMode: (mode: string) => void = () => {}
  onSetRevealProgress: (value: number) => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private blendLabel(): string {
    const pct = Math.round(this.arStore.arSkyBlend * 100)
    if (pct <= 15) return '偏实景 ' + String(pct) + '%'
    if (pct >= 90) return '夜空透叠 ' + String(pct) + '%'
    return '融合 ' + String(pct) + '%'
  }

  private revealSliderTitle(): string {
    if (this.arStore.arPreviewMode === 'portal') return '门户半径'
    if (this.arStore.arPreviewMode === 'sky-only') return '实景淡出'
    return '遮挡强度'
  }

  private formatSignedDeg(v: number): string {
    if (Math.abs(v) < 0.05) return '0.0°'
    return (v > 0 ? '+' : '') + v.toFixed(1) + '°'
  }

  private formatEv(v: number): string {
    if (Math.abs(v) < 0.05) return '0.0 EV'
    return (v > 0 ? '+' : '') + v.toFixed(1) + ' EV'
  }

  private opticalSummaryLine(): string {
    const parts: string[] = []
    if (this.arStore.arEquivalentFocalMm > 0) {
      parts.push(`等效 ${Math.round(this.arStore.arEquivalentFocalMm)}mm`)
    }
    parts.push(`${this.arStore.arZoomRatio.toFixed(1)}×`)
    parts.push(this.arStore.arOpticalFovCalibrated
      ? `自动标定 ${this.arStore.arOpticalFovAutoDeg.toFixed(1)}°`
      : `默认 ${this.arStore.arOpticalFovAutoDeg.toFixed(1)}°`)
    if (this.arStore.arFocusStatusText.length > 0) {
      parts.push(this.arStore.arFocusStatusText)
    }
    return parts.join(' · ')
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部标题与隐私说明
        Row({ space: 4 }) {
          Text('AR 实景观星').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.c.text)
          InfoTipButton({
            title: 'AR 实景观星说明',
            tip: '通过后置相机与 OpenGL ES 单通 GPU 融合实时叠加星图、星座与天体标签，自动标定镜头视场角并默认锁定无穷远焦防夜空失焦。全屏 AR 下可单指拖动直接将月亮/亮星对齐实景，双指上下滑调融合度。画面仅本地实时合成，不拍照、不落盘、不上传。'
          })
        }.width('100%').alignItems(VerticalAlign.Center)

        // 1. 主控卡片：开启/关闭实景 AR + 硬件与光学状态
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Button(this.arStore.arCameraStarting
              ? '正在启动相机…'
              : (this.arStore.arCameraActive ? '关闭 AR 实景' : '开启 AR 实景观星'))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.arStore.arCameraActive ? this.c.text : this.c.onAccent)
              .backgroundColor(this.arStore.arCameraActive ? this.c.errorBg : this.c.accent)
              .borderRadius(UI_RADIUS_CONTROL)
              .height(40)
              .layoutWeight(1)
              .enabled(!this.arStore.arCameraStarting && this.arStore.arCameraSupported)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { this.onToggleCamera() })

            if (this.arStore.arCameraActive) {
              Button('全屏观星')
                .fontSize(12)
                .fontColor(this.c.accent)
                .backgroundColor(this.c.accentSoft)
                .borderRadius(UI_RADIUS_CONTROL)
                .height(40)
                .padding({ left: 12, right: 12 })
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.onClosePanelForFullAr() })
            }
          }.width('100%')

          if (this.arStore.arCameraActive) {
            Text(this.opticalSummaryLine())
              .fontSize(11)
              .fontColor(this.c.accent)
              .lineHeight(16)
              .width('100%')
          }
          if (this.arStore.arHardwareSummary.length > 0) {
            Text(this.arStore.arHardwareSummary)
              .fontSize(11)
              .fontColor(this.c.sub)
              .lineHeight(16)
              .width('100%')
          }
          if (this.arStore.arPreviewStatus.length > 0) {
            Text(this.arStore.arPreviewStatus)
              .fontSize(11)
              .fontColor(this.c.tertiary)
              .lineHeight(16)
              .width('100%')
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.bg)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.5, color: this.c.border })

        // 2. 实时 GPU 四模式合成 + 昼夜自适应抠像策略 + 融合/门户滑杆
        Column({ space: 10 }) {
          Row() {
            Text('实景合成模式').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
            Text(this.arStore.arCameraActive ? 'GPU 实时生效' : '开启相机后生效')
              .fontSize(10.5)
              .fontColor(this.arStore.arCameraActive ? this.c.accent : this.c.tertiary)
          }.width('100%').alignItems(VerticalAlign.Center)

          Row({ space: 6 }) {
            ForEach([
              { id: 'depth', label: '智能遮挡' },
              { id: 'overlay', label: '星空叠加' },
              { id: 'portal', label: '星穹门户' },
              { id: 'sky-only', label: '纯净星空' }
            ] as ArOptionItem[], (item: ArOptionItem) => {
              Text(item.label)
                .fontSize(11)
                .fontColor(this.arStore.arPreviewMode === item.id ? this.c.onAccent : this.c.sub)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(32)
                .padding({ top: 7, bottom: 7 })
                .backgroundColor(this.arStore.arPreviewMode === item.id ? this.c.accent : this.c.soft)
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .onClick(() => { this.onSetMode(item.id) })
            }, (item: ArOptionItem) => item.id)
          }.width('100%')

          if (this.arStore.arPreviewMode === 'depth' || this.arStore.arPreviewMode === 'overlay') {
            Row({ space: 8 }) {
              Text('实景 · 星空').fontSize(12).fontColor(this.c.text).width(74)
              Slider({ value: this.arStore.arSkyBlend, min: 0, max: 1, step: 0.02, style: SliderStyle.OutSet })
                .layoutWeight(1)
                .blockColor(this.c.accent)
                .trackColor(this.c.bgStrong)
                .selectedColor(this.c.accent)
                .onChange((v: number) => { this.onSetSkyBlend(v) })
              Text(this.blendLabel()).fontSize(11).fontColor(this.c.sub).width(70).textAlign(TextAlign.End)
            }.width('100%').alignItems(VerticalAlign.Center)
          }

          if (this.arStore.arPreviewMode !== 'overlay') {
            Row({ space: 8 }) {
              Text(this.revealSliderTitle()).fontSize(12).fontColor(this.c.text).width(74)
              Slider({ value: this.arStore.arRevealProgress, min: 0, max: 1, step: 0.01, style: SliderStyle.OutSet })
                .layoutWeight(1)
                .blockColor(this.c.accent)
                .trackColor(this.c.bgStrong)
                .selectedColor(this.c.accent)
                .onChange((value: number) => { this.onSetRevealProgress(value) })
              Text(Math.round(this.arStore.arRevealProgress * 100) + '%').fontSize(11).fontColor(this.c.sub).width(70).textAlign(TextAlign.End)
            }.width('100%').alignItems(VerticalAlign.Center)
          }

          if (this.arStore.arPreviewMode === 'depth') {
            Divider().color(this.c.border).strokeWidth(0.5)
            Row({ space: 6 }) {
              Text('昼夜策略').fontSize(11.5).fontColor(this.c.sub).width(58)
              ForEach([
                { id: 'auto', label: '智能昼夜' },
                { id: 'night', label: '夜空防反抠' },
                { id: 'day', label: '黄昏·白天' }
              ] as ArOptionItem[], (opt: ArOptionItem) => {
                Text(opt.label)
                  .fontSize(11)
                  .fontColor(this.arStore.arSceneLighting === opt.id ? this.c.onAccent : this.c.sub)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .height(28)
                  .padding({ top: 5, bottom: 5 })
                  .backgroundColor(this.arStore.arSceneLighting === opt.id ? this.c.accent : this.c.soft)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT })
                  .onClick(() => { this.onSetSceneLighting(opt.id) })
              }, (opt: ArOptionItem) => opt.id)
            }.width('100%').alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.bg)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.5, color: this.c.border })

        // 3. 镜头光学标定（焦段、自动 FOV、夜间无穷远锁焦、画面曝光 EV）
        Column({ space: 10 }) {
          Row() {
            Text('光学与夜间对焦').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
            Button('自动标定 FOV')
              .fontSize(10.5)
              .fontColor(this.c.accent)
              .backgroundColor(this.c.accentSoft)
              .borderRadius(UI_RADIUS_PILL)
              .height(24)
              .padding({ left: 8, right: 8 })
              .onClick(() => { this.onResetAutoFov() })
          }.width('100%').alignItems(VerticalAlign.Center)

          if (this.arStore.arZoomPresets.length > 1) {
            Row({ space: 6 }) {
              Text('镜头焦段').fontSize(12).fontColor(this.c.text).width(68)
              ForEach(this.arStore.arZoomPresets, (z: number) => {
                Text(z.toFixed(1).replace(/\.0$/, '') + '×')
                  .fontSize(11)
                  .fontColor(Math.abs(this.arStore.arZoomRatio - z) < 0.08 ? this.c.onAccent : this.c.sub)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .height(28)
                  .padding({ top: 5, bottom: 5 })
                  .backgroundColor(Math.abs(this.arStore.arZoomRatio - z) < 0.08 ? this.c.accent : this.c.soft)
                  .borderRadius(UI_RADIUS_PILL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT })
                  .onClick(() => { this.onSetZoomPreset(z) })
              }, (z: number) => z.toFixed(2))
            }.width('100%').alignItems(VerticalAlign.Center)
          }

          Row({ space: 8 }) {
            Text('镜头视场角').fontSize(12).fontColor(this.c.text).width(68)
            Slider({ value: this.arStore.arCameraFovDeg, min: 20, max: 95, step: 0.5, style: SliderStyle.OutSet })
              .layoutWeight(1)
              .blockColor(this.c.accent)
              .trackColor(this.c.bgStrong)
              .selectedColor(this.c.accent)
              .onChange((v: number) => { this.onSetCameraFov(v) })
            Text(this.arStore.arCameraFovDeg.toFixed(1) + '°').fontSize(11).fontColor(this.c.sub).width(46).textAlign(TextAlign.End)
          }.width('100%').alignItems(VerticalAlign.Center)

          Row({ space: 6 }) {
            Text('对焦方式').fontSize(12).fontColor(this.c.text).width(68)
            ForEach([
              { id: 'infinity', label: '无穷远锁焦（夜）' },
              { id: 'auto', label: '连续自动对焦' }
            ] as ArOptionItem[], (opt: ArOptionItem) => {
              Text(opt.label)
                .fontSize(11)
                .fontColor(this.arStore.arFocusMode === opt.id ? this.c.onAccent : this.c.sub)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(28)
                .padding({ top: 5, bottom: 5 })
                .backgroundColor(this.arStore.arFocusMode === opt.id ? this.c.accent : this.c.soft)
                .borderRadius(UI_RADIUS_PILL)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.onSetFocusMode(opt.id) })
            }, (opt: ArOptionItem) => opt.id)
          }.width('100%').alignItems(VerticalAlign.Center)

          if (this.arStore.arExposureSupported) {
            Row({ space: 8 }) {
              Text('实景曝光').fontSize(12).fontColor(this.c.text).width(68)
              Slider({
                value: this.arStore.arExposureBias,
                min: this.arStore.arExposureMin,
                max: this.arStore.arExposureMax,
                step: 0.2,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .blockColor(this.c.accent)
                .trackColor(this.c.bgStrong)
                .selectedColor(this.c.accent)
                .onChange((v: number) => { this.onSetExposureBias(v) })
              Text(this.formatEv(this.arStore.arExposureBias)).fontSize(11).fontColor(this.c.sub).width(46).textAlign(TextAlign.End)
            }.width('100%').alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.bg)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.5, color: this.c.border })

        // 4. 方位与仰角零偏校准（持久化落盘 + 支持全屏 AR 单指直接拖星对齐）
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            Text('星点对齐校准').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.text)
            Text('自动保存').fontSize(10.5).fontColor(this.c.tertiary).layoutWeight(1)
            Text(`方位 ${this.formatSignedDeg(this.gyroStore.gyroOffsetAz)} · 仰角 ${this.formatSignedDeg(this.gyroStore.gyroOffsetAlt)}`)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.accent)
          }.width('100%').alignItems(VerticalAlign.Center)

          Text('提示：进入「全屏观星」后，可直接单指拖动画面将星图中的月亮或亮星对齐到真实天体。')
            .fontSize(11)
            .fontColor(this.c.tertiary)
            .lineHeight(16)
            .width('100%')

          Row({ space: 6 }) {
            Button('-5°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 2, right: 2 }).layoutWeight(1)
              .onClick(() => { this.onNudgeCompass(-5) })
            Button('-1°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 2, right: 2 }).layoutWeight(1)
              .onClick(() => { this.onNudgeCompass(-1) })
            Button('归零')
              .fontSize(11).fontColor(this.c.accent).backgroundColor(this.c.accentSoft)
              .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 2, right: 2 }).layoutWeight(1)
              .onClick(() => { this.onResetCompass() })
            Button('+1°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 2, right: 2 }).layoutWeight(1)
              .onClick(() => { this.onNudgeCompass(1) })
            Button('+5°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(30).padding({ left: 2, right: 2 }).layoutWeight(1)
              .onClick(() => { this.onNudgeCompass(5) })
          }.width('100%')

          Row({ space: 6 }) {
            Text('仰角').fontSize(11).fontColor(this.c.sub).width(36)
            Button('下 1°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(28).padding({ left: 4, right: 4 }).layoutWeight(1)
              .onClick(() => { this.onNudgeAltitude(-1) })
            Button('下 0.3°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(28).padding({ left: 4, right: 4 }).layoutWeight(1)
              .onClick(() => { this.onNudgeAltitude(-0.3) })
            Button('上 0.3°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(28).padding({ left: 4, right: 4 }).layoutWeight(1)
              .onClick(() => { this.onNudgeAltitude(0.3) })
            Button('上 1°')
              .fontSize(11).fontColor(this.c.text).backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_PILL).height(28).padding({ left: 4, right: 4 }).layoutWeight(1)
              .onClick(() => { this.onNudgeAltitude(1) })
          }.width('100%').alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.c.bg)
        .borderRadius(UI_RADIUS_CARD)
        .border({ width: 0.5, color: this.c.border })
      }.width('100%').padding({ left: 8, right: 8, top: 8, bottom: 16 })
    }.width('100%').layoutWeight(1).scrollBar(BarState.Auto).scrollBarWidth(4).scrollBarColor(this.c.scrollbar)
  }
}
