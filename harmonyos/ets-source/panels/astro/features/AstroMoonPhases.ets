// 月相日历工具页：按未来 30/90 天列出新月、上弦、满月和下弦。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroMoonPhasesHost。

import { Theme } from '@kit.ArkUI'
import { MoonPhaseItem } from '../../../pages/StellariumTypes'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'

export interface AstroMoonPhasesHost {
  loadMoonPhases: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtClock: (s: string | undefined) => string
  jumpToMoonPhase: (item: MoonPhaseItem) => void
}

function noopAstroMoonPhasesHost(): AstroMoonPhasesHost {
  return {
    loadMoonPhases: () => {},
    fmtDateTime: () => '',
    fmtClock: () => '',
    jumpToMoonPhase: () => {}
  }
}

@Component
export struct AstroMoonPhases {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroMoonPhasesHost = noopAstroMoonPhasesHost()

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private fs(base: number): number {
    return uiFontSize(base, this.readableUi, this.uiFontScale)
  }

  private ch(base: number): number {
    return uiControlHeight(base, this.readableUi, this.controlScale)
  }

  build() {
    Column({ space: 0 }) {
      Text('月相预报').fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 2 })
      Text('按月球相对太阳的地心黄经差计算新月、上弦、满月和下弦。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
      Row({ space: 6 }) {
        ForEach([30, 90], (days: number) => {
          Text('未来 ' + days.toString() + ' 天').fontSize(this.fs(10))
            .fontColor(this.store.moonPhaseDays === days ? this.c.onAccent : this.c.sub)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.store.moonPhaseDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.moonPhaseDays !== days) {
                this.store.moonPhaseDays = days
                this.host.loadMoonPhases()
              }
            })
        }, (days: number) => days.toString())
        Button('刷新月相').fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadMoonPhases() })
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
      if (this.store.moonPhaseLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(22).height(22).color(this.c.accent)
          Text(this.store.moonPhaseProgress.length > 0 ? this.store.moonPhaseProgress : '正在计算月相…').fontSize(this.fs(11)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
      } else if (this.store.moonPhaseError.length > 0) {
        Text(this.store.moonPhaseError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
      } else if (this.store.moonPhaseData.length === 0) {
        Text('点击“刷新月相”生成预报。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
      }
      ForEach(this.store.moonPhaseData, (item: MoonPhaseItem) => {
        Column({ space: 2 }) {
          Row() {
            Text(item.phase ?? '').fontSize(this.fs(11)).fontColor(this.c.accent).width(56)
            Text(this.host.fmtDateTime(item.date)).fontSize(this.fs(11)).fontColor(this.c.text).layoutWeight(1)
            Text('照亮 ' + (item.illumination ?? 0).toFixed(0) + '%').fontSize(this.fs(10)).fontColor(this.c.sub).width(70)
          }.width('100%').padding({ left: 8, right: 8 })
          Text('高度 ' + (item.altitude ?? 0).toFixed(1) + '°   方位 ' + (item.azimuth ?? 0).toFixed(1) + '°')
            .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
          Text('升 ' + this.host.fmtClock(item.rise) + '  中天 ' + this.host.fmtClock(item.transit) + '  落 ' + this.host.fmtClock(item.set))
            .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
        }.width('100%').padding({ top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 3 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.jumpToMoonPhase(item) })
      }, (item: MoonPhaseItem, index: number) => (item.jd ?? index).toString())
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
