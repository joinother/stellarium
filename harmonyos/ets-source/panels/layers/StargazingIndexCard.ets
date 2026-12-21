import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { LayerStore } from '../../state/LayerStore'
import { LayerViewStore } from '../../state/LayerViewStore'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_RADIUS_TAG } from '../../common/ui/UiTokens'
import { panelFontSize } from '../../common/ui/UiTypography'
import { InfoTipButton } from '../../common/ui/InfoTipButton'
import { computeStargazingIndex, isStargazingMatchRestorable, StargazingGrade, StargazingIndexSummary } from '../../common/derive/stargazingIndex'

// 观星指数与光污染提示组件（与「今夜星」严格同源）：
// - 在线且已同意联网时：展示与今夜星完全一致的实时总分（天气分 × 暗空分 ÷ 100）、云量、最佳窗口与推荐深空目标；
// - 离线或未同意联网时：自动回落 NASA VIIRS 离线暗空评分与肉眼极限星等；
// - compact=true：用于「快捷开关」面板底部 42vp 单行轻提示条；
// - compact=false：用于「图层 → 天空」观测条件区完整卡片。
@Component
export struct StargazingIndexCard {
  @ObjectLink layerStore: LayerStore
  @ObjectLink layerViewStore: LayerViewStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @Prop onEarth: boolean = true
  @Prop compact: boolean = false
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onApplyEstimatedBortle: (bortle: number) => void = () => {}
  onMatchRealisticSky: (bortle: number) => void = () => {}
  onRestoreRealisticMatch: () => void = () => {}
  onOpenDetail: () => void = () => {}
  onOpenNightWindow: () => void = () => {}
  onRefreshOnlineScore: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private hasOnlineScore(): boolean {
    return this.onEarth && this.layerViewStore.onlineScoreAvailable && this.layerViewStore.onlineScoreTotal >= 0
  }

  private onlineGrade(): StargazingGrade {
    const score = this.layerViewStore.onlineScoreTotal
    if (score >= 70) return 'excellent'
    if (score >= 50) return 'good'
    if (score >= 30) return 'fair'
    return 'poor'
  }

  private onlineGradeLabel(): string {
    const g = this.onlineGrade()
    if (g === 'excellent') return '极佳'
    if (g === 'good') return '良'
    if (g === 'fair') return '一般'
    return '差'
  }

  private summary(): StargazingIndexSummary {
    return computeStargazingIndex({
      onEarth: this.onEarth,
      sunAltitudeDeg: this.layerViewStore.sunAltitudeDeg,
      moonAltitudeDeg: this.layerViewStore.moonAltitudeDeg,
      moonIlluminationPct: this.layerViewStore.moonIlluminationPct,
      bortleScale: this.layerViewStore.bortleScale,
      estimatedBortle: this.layerViewStore.estimatedBortle,
      estimatedBortleCity: this.layerViewStore.estimatedBortleCity,
      viirsBortleFloat: this.layerViewStore.viirsBortleFloat,
      realisticStarVisibility: this.layerStore.realisticStarVisibility
    })
  }

  private activeGrade(): StargazingGrade {
    return this.hasOnlineScore() ? this.onlineGrade() : this.summary().grade
  }

  private bortleSourceBadgeText(): string {
    const s = this.summary()
    if (s.estimatedBortleSource === 'viirs') {
      return 'VIIRS B' + s.estimatedBortleFloat.toFixed(1)
    }
    if (s.estimatedBortleCity.length > 0) {
      return '估算 B' + s.estimatedBortle.toString() + '（' + s.estimatedBortleCity + '）'
    }
    return '估算 B' + s.estimatedBortle.toString()
  }

  private gradeAccentColor(grade: StargazingGrade): string {
    if (grade === 'excellent') return '#4CD995'
    if (grade === 'good') return '#5BC0FF'
    if (grade === 'fair') return '#F5B841'
    if (grade === 'poor') return '#FF7A59'
    return '#94A3B8'
  }

  private compactScoreLabel(): string {
    if (this.hasOnlineScore()) {
      return '今夜观星 ' + this.layerViewStore.onlineScoreTotal.toString() + ' · ' + this.onlineGradeLabel()
    }
    const s = this.summary()
    if (s.grade === 'daylight') return '暗空 · ' + s.gradeLabel
    return '暗空 ' + s.score.toString() + ' · ' + s.gradeLabel
  }

  private compactSubLabel(): string {
    if (this.hasOnlineScore()) {
      const parts: string[] = ['云量 ' + this.layerViewStore.onlineCloudPct.toString() + '%']
      if (this.layerViewStore.onlineBestWindow.length > 0) {
        parts.push('窗口 ' + this.layerViewStore.onlineBestWindow)
      } else {
        parts.push('肉眼 ~' + this.summary().nelm.toFixed(1) + '等')
      }
      return parts.join(' · ')
    }
    const s = this.summary()
    if (this.layerViewStore.onlineScoreLoading) return '同步实时云量中… · 肉眼 ~' + s.nelm.toFixed(1) + '等'
    if (s.grade === 'daylight') return s.skyStatusTag + ' · 建议入夜观星'
    return '肉眼 ~' + s.nelm.toFixed(1) + '等 · 离线暗空'
  }

  private cardHeadline(): string {
    if (!this.hasOnlineScore()) return this.summary().headline
    const base = '天气 ' + this.layerViewStore.onlineScoreWeather.toString()
      + ' × 暗空 ' + this.layerViewStore.onlineScoreSky.toString()
      + ' · 云量 ' + this.layerViewStore.onlineCloudPct.toString() + '%'
    if (this.layerViewStore.onlineScoreTotal < 70 && this.layerViewStore.onlineLimitFactor.length > 0) {
      return base + '（受限：' + this.layerViewStore.onlineLimitFactor + '）'
    }
    return base
  }

  private cardAdvice(): string {
    if (!this.hasOnlineScore()) return this.summary().advice
    const parts: string[] = []
    if (this.layerViewStore.onlineBestWindow.length > 0) {
      parts.push('最佳窗口 ' + this.layerViewStore.onlineBestWindow)
    }
    if (this.layerViewStore.onlineTargetName.length > 0) {
      parts.push('推荐目标：' + this.layerViewStore.onlineTargetName)
    }
    parts.push('肉眼极限 ~' + this.summary().nelm.toFixed(1) + '等')
    if (this.layerViewStore.onlineScoreStale) {
      parts.push('气象缓存')
    }
    return parts.join(' · ')
  }

  private isAlreadyMatched(): boolean {
    const s = this.summary()
    return this.layerStore.realisticStarVisibility &&
      Math.abs(this.layerViewStore.bortleScale - s.estimatedBortle) <= 1
  }

  private canRestoreMatch(): boolean {
    return isStargazingMatchRestorable(
      this.layerViewStore.stargazingPreMatchBortle,
      this.layerViewStore.stargazingPreMatchRealistic,
      this.layerViewStore.stargazingMatchedBortle,
      this.layerViewStore.bortleScale,
      this.layerStore.realisticStarVisibility)
  }

  build() {
    if (this.compact) {
      Row({ space: 8 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.gradeAccentColor(this.activeGrade()))
        Column({ space: 1 }) {
          Text(this.compactScoreLabel())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.compactSubLabel())
            .fontSize(11)
            .fontColor(this.c.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .onClick(() => { this.onOpenDetail() })
        if (this.canRestoreMatch()) {
          Text('恢复 B' + this.layerViewStore.stargazingPreMatchBortle.toString())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.accent)
            .backgroundColor(this.c.accentSoft)
            .borderRadius(UI_RADIUS_PILL)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick(() => { this.onRestoreRealisticMatch() })
        } else if (this.summary().shouldSuggestRealisticMatch) {
          Text('匹配 B' + this.summary().estimatedBortle.toString())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.onAccent)
            .backgroundColor(this.c.accent)
            .borderRadius(UI_RADIUS_PILL)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick(() => {
              this.onMatchRealisticSky(this.summary().estimatedBortle)
            })
        } else {
          Text('B' + this.layerViewStore.bortleScale.toString() + ' ›')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.accent)
            .backgroundColor(this.c.accentSoft)
            .borderRadius(UI_RADIUS_PILL)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .onClick(() => { this.onOpenDetail() })
        }
      }
        .width('100%')
        .height(42)
        .padding({ left: 12, right: 8 })
        .margin({ top: 8, bottom: 8 })
        .borderRadius(UI_RADIUS_PILL)
        .backgroundColor(this.c.input)
        .border({ width: 0.5, color: this.c.border })
        .alignItems(VerticalAlign.Center)
    } else {
      Column({ space: 6 }) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.gradeAccentColor(this.activeGrade()))
            Text(this.hasOnlineScore() ? '今夜观星指数' : '暗空条件（离线）')
              .fontSize(panelFontSize(13, this.readableUi))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.text)
            InfoTipButton({
              title: this.hasOnlineScore() ? '今夜观星指数' : '暗空条件（离线）',
              tip: '与「今夜星」完全同源：联网时实时拉取云量、湿度、露点、风速与空气质量，结合 NASA VIIRS 实测光污染与月相按「天气分 × 暗空分 ÷ 100」算出今夜最佳观星总分；离线时自动回落本地 VIIRS 暗空评分。'
            })
            Blank()
            if (this.onEarth) {
              Text(this.layerViewStore.onlineScoreLoading ? '更新中…' : '刷新')
                .fontSize(10.5)
                .fontColor(this.c.sub)
                .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                .borderRadius(UI_RADIUS_TAG)
                .backgroundColor(this.c.soft)
                .onClick(() => {
                  if (!this.layerViewStore.onlineScoreLoading) {
                    this.onRefreshOnlineScore()
                  }
                })
            }
          }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          // 晴空评分徽标放到标题下方左对齐，避免长评分文案在右侧挤压面板宽度。
          Row({ space: 6 }) {
            Text(this.hasOnlineScore()
              ? (this.layerViewStore.onlineScoreTotal.toString() + ' 分 · ' + this.onlineGradeLabel())
              : (this.summary().grade === 'daylight'
                ? this.summary().gradeLabel
                : (this.summary().score.toString() + ' 分 · ' + this.summary().gradeLabel)))
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.gradeAccentColor(this.activeGrade()))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '100%' })
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(UI_RADIUS_TAG)
              .backgroundColor(this.c.softStrong)
          }
            .width('100%')
            .alignItems(VerticalAlign.Center)
        }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

        Text(this.cardHeadline())
          .fontSize(panelFontSize(13, this.readableUi))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.c.text)
          .width('100%')

        Text(this.cardAdvice())
          .fontSize(panelFontSize(11.5, this.readableUi))
          .fontColor(this.c.sub)
          .lineHeight(17)
          .width('100%')

        Row({ space: 6 }) {
          Text(this.bortleSourceBadgeText())
            .fontSize(11)
            .fontColor(this.c.sub)
            .backgroundColor(this.c.soft)
            .borderRadius(UI_RADIUS_TAG)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.hasOnlineScore()) {
            Text('云量 ' + this.layerViewStore.onlineCloudPct.toString() + '%')
              .fontSize(11)
              .fontColor(this.c.sub)
              .backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_TAG)
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          } else {
            Text(this.summary().skyStatusTag)
              .fontSize(11)
              .fontColor(this.c.sub)
              .backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_TAG)
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          }
          if (this.summary().moonStatusTag.length > 0) {
            Text(this.summary().moonStatusTag)
              .fontSize(11)
              .fontColor(this.c.sub)
              .backgroundColor(this.c.soft)
              .borderRadius(UI_RADIUS_TAG)
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          }
        }
          .width('100%')

        if (this.onEarth) {
          Row({ space: 6 }) {
            Button(this.canRestoreMatch()
              ? ('恢复匹配前（B' + this.layerViewStore.stargazingPreMatchBortle.toString() + '）')
              : (this.isAlreadyMatched()
                ? '已匹配本地肉眼星等'
                : ((this.summary().estimatedBortleSource === 'viirs' ? '按 VIIRS B' : '按估算 B') + this.summary().estimatedBortle.toString() + ' 匹配肉眼星等')))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.canRestoreMatch()
                ? this.c.accent
                : (this.isAlreadyMatched() ? this.c.text : this.c.onAccent))
              .backgroundColor(this.canRestoreMatch()
                ? this.c.accentSoft
                : (this.isAlreadyMatched() ? this.c.softStrong : this.c.accent))
              .borderRadius(UI_RADIUS_CONTROL)
              .height(32)
              .layoutWeight(1)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                if (this.canRestoreMatch()) {
                  this.onRestoreRealisticMatch()
                } else if (!this.isAlreadyMatched()) {
                  this.onMatchRealisticSky(this.summary().estimatedBortle)
                }
              })
            if (this.summary().mismatchWithEstimated) {
              Button('仅用 B' + this.summary().estimatedBortle.toString())
                .fontSize(11.5)
                .fontColor(this.c.accent)
                .backgroundColor(this.c.accentSoft)
                .borderRadius(UI_RADIUS_CONTROL)
                .height(32)
                .padding({ left: 10, right: 10 })
                .onClick(() => {
                  this.onApplyEstimatedBortle(this.summary().estimatedBortle)
                })
            }
          }
            .width('100%')
            .margin({ top: 2 })

          Row({ space: 6 }) {
            Text(this.hasOnlineScore() ? '查看 7 天观星窗口与更多气象预报' : '叠加实时云量算总分与 7 天窗口')
              .fontSize(11.5)
              .fontColor(this.c.sub)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('打开今夜星 ↗')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.c.accent)
          }
            .width('100%')
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .borderRadius(UI_RADIUS_CONTROL)
            .backgroundColor(this.c.soft)
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.onOpenNightWindow() })
        }
      }
        .width('100%')
        .padding(10)
        .borderRadius(UI_RADIUS_CARD)
        .backgroundColor(this.c.soft)
        .border({ width: 1, color: this.c.softStrong })
        .margin({ bottom: 6 })
    }
  }
}
