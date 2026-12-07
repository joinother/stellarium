import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import {
  ReentryPreviewState,
  formatReentryPhaseLabel,
  formatReentryTMinus
} from '../../state/SpacecraftReentryTypes'
import { UI_RADIUS_CARD, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// 星图底部的悬浮回放控制条：控制载人飞船再入火流星的播放、倍速、进度拖拽、镜头跟随与退出复刻
@Component
export struct ReentryPlaybackHud {
  @Prop state: ReentryPreviewState | undefined = undefined
  @Prop language: string = 'zh'
  @Prop vantageLabel: string = ''
  onTogglePlay: () => void = () => {}
  onSeek: (tSec: number) => void = () => {}
  onCycleSpeed: () => void = () => {}
  onToggleFollow: () => void = () => {}
  onOpenGlobe: () => void = () => {}
  onExit: () => void = () => {}

  @State private c: ThemeSlots = DEFAULT_SLOTS
  private userDragging: boolean = false

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  build() {
    if (this.state !== undefined && this.state.active) {
      Column({ space: 8 }) {
        // Header row: spacecraft title + live telemetry + close
        Row({ space: 8 }) {
          Circle({ width: 8, height: 8 })
            .fill((this.state.plasmaIntensity ?? 0) > 0.1 ? '#FFB830' : '#5AD4FF')
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(this.isZh() ? (this.state.titleZh ?? '载人飞船再入复刻') : (this.state.titleEn ?? 'Spacecraft Reentry'))
                .fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
              Text(formatReentryPhaseLabel(this.state.phase ?? 'plasma', this.isZh()))
                .fontSize(10).fontWeight(FontWeight.Bold)
                .fontColor((this.state.plasmaIntensity ?? 0) > 0.1 ? '#2A1400' : '#081A28')
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .backgroundColor((this.state.plasmaIntensity ?? 0) > 0.1 ? '#FFBF47' : '#6AD5FF')
                .borderRadius(UI_RADIUS_PILL)
            }.width('100%')

            Text(
              `${formatReentryTMinus(this.state.timeSec)} · ${(this.state.altKm ?? 0).toFixed(0)} km · ${(this.state.speedKmS ?? 0).toFixed(1)} km/s` +
              (this.vantageLabel.length > 0 ? ` · ${this.vantageLabel}` : '')
            )
              .fontSize(11).fontColor('rgba(218, 230, 248, 0.85)')
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)

          Text(this.t('退出', 'Exit'))
            .fontSize(11).fontWeight(FontWeight.Medium).fontColor('#FFB0A8')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor('rgba(255, 92, 82, 0.18)')
            .border({ width: 0.8, color: 'rgba(255, 112, 102, 0.45)' })
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.onExit() })
        }.width('100%').alignItems(VerticalAlign.Center)

        // Scrubber slider across the reentry window
        Row({ space: 8 }) {
          Text(formatReentryTMinus(this.state.loopStartSec))
            .fontSize(10).fontColor('rgba(190, 208, 232, 0.75)')
          Slider({
            value: Math.max(this.state.loopStartSec, Math.min(this.state.loopEndSec, this.state.timeSec)),
            min: this.state.loopStartSec,
            max: Math.max(this.state.loopStartSec + 60, this.state.loopEndSec),
            step: 2
          })
            .layoutWeight(1)
            .selectedColor('#FFB830')
            .trackColor('rgba(255,255,255,0.18)')
            .onChange((val: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.Begin) {
                this.userDragging = true
              } else if (mode === SliderChangeMode.Moving) {
                this.userDragging = true
                this.onSeek(val)
              } else if (mode === SliderChangeMode.Click) {
                if (this.state !== undefined && Math.abs(val - this.state.timeSec) >= 4) {
                  this.onSeek(val)
                }
              } else if (mode === SliderChangeMode.End) {
                if (this.userDragging) {
                  this.userDragging = false
                  this.onSeek(val)
                }
              }
            })
          Text(formatReentryTMinus(this.state.loopEndSec))
            .fontSize(10).fontColor('rgba(190, 208, 232, 0.75)')
        }.width('100%').alignItems(VerticalAlign.Center)

        // Controls row
        Row({ space: 8 }) {
          Text(this.state.playing ? this.t('⏸ 暂停', '⏸ Pause') : this.t('▶ 播放', '▶ Play'))
            .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#0C1320')
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .backgroundColor('#FFBF47').borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.onTogglePlay() })

          Text(`${this.state.speed >= 1 ? this.state.speed.toFixed(0) : this.state.speed.toFixed(1)}×`)
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .backgroundColor('rgba(255,255,255,0.14)').borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.onCycleSpeed() })

          Text(this.state.followCapsule ? this.t('镜头跟随 ✓', 'Follow ✓') : this.t('固定星空', 'Fixed Sky'))
            .fontSize(11).fontWeight(FontWeight.Medium)
            .fontColor(this.state.followCapsule ? '#0C1320' : '#D6E4F8')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.state.followCapsule ? '#6AD5FF' : 'rgba(255,255,255,0.12)')
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.onToggleFollow() })

          Blank().layoutWeight(1)

          Text(this.t('3D 弹道地图 ↗', '3D Map ↗'))
            .fontSize(11).fontWeight(FontWeight.Medium).fontColor('#A8E0FF')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor('rgba(90, 212, 255, 0.16)')
            .border({ width: 0.7, color: 'rgba(90, 212, 255, 0.4)' })
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.onOpenGlobe() })
        }.width('100%').alignItems(VerticalAlign.Center)
      }
        .width('92%')
        .constraintSize({ maxWidth: 520 })
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor('rgba(10, 16, 28, 0.88)')
        .border({ width: 0.9, color: 'rgba(255, 191, 71, 0.35)' })
        .borderRadius(UI_RADIUS_CARD)
        .shadow({ radius: 22, color: 'rgba(0, 0, 0, 0.55)', offsetY: 6 })
    }
  }
}
