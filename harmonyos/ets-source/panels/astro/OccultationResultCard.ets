// 共享掩凌结果卡片：天体计算列表、天象日历列表与搜索条共用同一结果视图（示意图/状态/标题/指标）。
// 只做展示，不读写 store；点击由外部容器或 onTap 处理。
import { Theme } from '@kit.ArkUI'
import {
  OccultationResultView,
  emptyOccultationResultView
} from '../../common/derive/occultationResultView'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { calendarCardTitleScrim } from '../../common/ui/CalendarCardTokens'
import { uiFontSize } from '../../common/ui/UiTypography'
import { OccultationTransitDiagram } from './OccultationTransitDiagram'

@Component
export struct OccultationResultCard {
  @Prop view: OccultationResultView = emptyOccultationResultView()
  @Prop language: string = 'zh'
  @Prop cardHeight: number = 132
  @Prop showStatus: boolean = true
  @Prop bottomMargin: number = 0
  @Prop showDate: boolean = true
  @Prop titleSize: number = 14.5
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private fs(base: number): number {
    return uiFontSize(base, this.readableUi, this.uiFontScale)
  }

  private displayMetrics(): Array<string> {
    const out: Array<string> = []
    for (let i = 0; i < this.view.metrics.length && i < 4; i++) out.push(this.view.metrics[i])
    return out
  }

  private diagramKey(): string {
    return this.view.diagram.diagramKey + ':' + this.cardHeight.toString() + ':' + (this.c.isNight ? 'n' : 'd')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      OccultationTransitDiagram({
        kind: this.view.diagram.kind,
        targetKind: this.view.diagram.targetKind,
        separationDeg: this.view.diagram.separationDeg,
        targetDiameterArcsec: this.view.diagram.targetDiameterArcsec,
        satelliteDiameterArcsec: this.view.diagram.satelliteDiameterArcsec,
        occulterDiameterArcsec: this.view.diagram.occulterDiameterArcsec,
        localVisible: this.view.diagram.localVisible,
        eventJd: this.view.diagram.eventJd,
        skyTrackPaDeg: this.view.diagram.skyTrackPaDeg,
        skyOffsetPaDeg: this.view.diagram.skyOffsetPaDeg,
        seed: this.view.diagram.seed,
        diagramHeight: this.cardHeight,
        diagramRadius: 0,
        bleed: true,
        nightMode: this.c.isNight,
        diagramKey: this.diagramKey()
      }).width('100%')
      Row()
        .width('100%')
        .height(this.cardHeight)
        .linearGradient({
          angle: 90,
          colors: calendarCardTitleScrim(this.c.isNight)
        })
        .hitTestBehavior(HitTestMode.None)
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          if (this.showDate) {
            Text(this.view.dateTimeText)
              .fontSize(this.fs(10.5))
              .fontColor(this.c.sub)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.showStatus && this.view.statusLabel.length > 0) {
            Text(this.view.statusLabel)
              .fontSize(this.fs(9))
              .fontColor(this.view.statusColor)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.view.statusBg)
              .borderRadius(UI_RADIUS_PILL)
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.view.title)
          .fontSize(this.fs(this.titleSize))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.textStrong)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.displayMetrics().length > 0) {
          Row({ space: 8 }) {
            ForEach(this.displayMetrics(), (metric: string, index: number) => {
              Text(metric)
                .fontSize(this.fs(10))
                .fontColor(this.c.sub)
                .maxLines(1)
            }, (metric: string, index: number) => index.toString() + ':' + metric)
          }
          .width('100%')
        }
      }
      .width('100%')
      .height(this.cardHeight)
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 118, top: 10, bottom: 10 })
    }
    .width('100%')
    .height(this.cardHeight)
    .borderRadius(UI_RADIUS_CARD)
    .clip(true)
    .border({ width: 0.8, color: this.c.border })
    .margin({ bottom: this.bottomMargin })
    .accessibilityText(this.view.title + ' ' + this.view.dateTimeText)
  }
}
