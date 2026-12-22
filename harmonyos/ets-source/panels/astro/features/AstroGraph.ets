// 观测图表工具页：高度曲线 / 全年高度 / 可观测性 / 月距角 / 行星时序。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore、ObjectDetailStore 与窄接口 AstroGraphHost。

import { Theme } from '@kit.ArkUI'
import { I18n } from '../../../pages/I18n'
import { AltAzPoint, AnnualElevationPoint, ObservabilityDay, LunarElongationPoint, PlanetTimeSeriesPoint } from '../../../pages/StellariumTypes'
import { AstroStore } from '../../../state/AstroStore'
import { ObjectDetailStore } from '../../../state/ObjectDetailStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme, AstroColors } from '../../../state/StellariumTheme'
import { GraphSelectionGuide } from '../GraphGuides'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { GraphLoadingRow } from '../../../common/ui/GraphLoadingRow'
import { InfoRow } from '../../../common/ui/InfoRow'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { graphStartOptionLabel, planetMetricLabel, planetMetricUnit, lunarElongationBarHeight, planetTimeSeriesBarHeight } from '../../../common/derive/astro'
import { azBarHeight } from '../../../common/derive/geometry'

export interface AstroGraphHost {
  openGraphTargetPicker: () => void
  loadPlanetTimeSeries: () => void
  loadAltAzCurve: () => void
  loadObservabilityCalendar: () => void
  loadLunarElongation: () => void
  loadAnnualElevation: () => void
  reloadCurrentGraph: () => void
  chooseGraphStartDate: () => void
  fmtNum: (v: number | undefined, digits: number, suffix: string) => string
  fmtClock: (s: string | undefined) => string
  altitudeCurveColor: (altitude: number | undefined, color: ResourceColor) => ResourceColor
  altCurveSegmentWidth: () => number
  altBarHeight: (alt: number | undefined) => number
  altBarWidth: () => number
  altAzRangeLabel: () => string
  altAzNowLabel: () => string
  altAzMaxLabel: () => string
  altAzMidpointLabel: () => string
  altAzVisibleHours: () => string
  azimuthNowLabel: () => string
  annualBarHeight: (altitude: number | undefined) => number
  annualBarWidth: () => number
  annualMaxLabel: () => string
  lunarElongationNowLabel: () => string
  lunarElongationClosestLabel: () => string
  lunarElongationLineTop: () => number
  lunarElongationBarWidth: () => number
  planetTimeSeriesValueLabel: (value: number | undefined, metric: string) => string
  planetTimeSeriesSegmentWidth: () => number
  planetTimeSeriesBarWidth: () => number
  graphTargetLabel: () => string
  graphCustomStartLabel: () => string
  jumpToObservabilityDay: (day: ObservabilityDay) => void
}

function noopAstroGraphHost(): AstroGraphHost {
  return {
    openGraphTargetPicker: () => {},
    loadPlanetTimeSeries: () => {},
    loadAltAzCurve: () => {},
    loadObservabilityCalendar: () => {},
    loadLunarElongation: () => {},
    loadAnnualElevation: () => {},
    reloadCurrentGraph: () => {},
    chooseGraphStartDate: () => {},
    fmtNum: () => '',
    fmtClock: () => '',
    altitudeCurveColor: () => '',
    altCurveSegmentWidth: () => 0,
    altBarHeight: () => 0,
    altBarWidth: () => 0,
    altAzRangeLabel: () => '',
    altAzNowLabel: () => '',
    altAzMaxLabel: () => '',
    altAzMidpointLabel: () => '',
    altAzVisibleHours: () => '',
    azimuthNowLabel: () => '',
    annualBarHeight: () => 0,
    annualBarWidth: () => 0,
    annualMaxLabel: () => '',
    lunarElongationNowLabel: () => '',
    lunarElongationClosestLabel: () => '',
    lunarElongationLineTop: () => 0,
    lunarElongationBarWidth: () => 0,
    planetTimeSeriesValueLabel: () => '',
    planetTimeSeriesSegmentWidth: () => 0,
    planetTimeSeriesBarWidth: () => 0,
    graphTargetLabel: () => '',
    graphCustomStartLabel: () => '',
    jumpToObservabilityDay: () => {}
  }
}

@Component
export struct AstroGraph {
  @ObjectLink store: AstroStore
  @ObjectLink objectDetailStore: ObjectDetailStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroGraphHost = noopAstroGraphHost()

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private fs(base: number): number {
    return uiFontSize(base, this.readableUi, this.uiFontScale)
  }

  private ch(base: number): number {
    return uiControlHeight(base, this.readableUi, this.controlScale)
  }

  private pv(base: number): number {
    return uiChipPaddingV(base, this.controlScale)
  }

  build() {
    Column({ space: 0 }) {
              Text(I18n.t('i0129')).fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 8 })
              Row({ space: 8 }) {
                Column({ space: 1 }) {
                  Text('曲线目标').fontSize(this.fs(10)).fontColor(this.c.sub)
                  Text(this.host.graphTargetLabel()).fontSize(this.fs(12)).fontColor(this.objectDetailStore.selectedName.length > 0 ? this.c.textStrong : this.c.sub)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Button(this.objectDetailStore.selectedName.length > 0 ? '更换天体' : '选择天体')
                  .fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
                  .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.host.openGraphTargetPicker() })
              }.width('100%').padding({ left: 4, right: 4, top: 5, bottom: 5 })
                .backgroundColor(this.c.bg).border({ width: 1, color: this.c.border }).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 8 })
              if (this.store.graphMode !== 2) {
                Text('起始日期').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([0, 1, 7, 30], (offsetDays: number) => {
                    Text(graphStartOptionLabel(offsetDays)).fontSize(this.fs(10))
                      .fontColor(this.store.graphStartOffsetDays === offsetDays ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.graphStartOffsetDays === offsetDays ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.graphStartOffsetDays !== offsetDays) {
                          this.store.graphStartOffsetDays = offsetDays
                          this.host.reloadCurrentGraph()
                        }
                      })
                  }, (offsetDays: number) => offsetDays.toString())
                  Button(this.host.graphCustomStartLabel()).fontSize(this.fs(10))
                    .fontColor(this.store.graphStartOffsetDays < 0 ? this.c.onAccent : this.c.sub)
                    .constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .backgroundColor(this.store.graphStartOffsetDays < 0 ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.chooseGraphStartDate() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
              }
              Row({ space: 4 }) {
                ForEach(['高度', '方位', '全年', '月度', '月距', '双曲线'], (mode: string, index: number) => {
                  Text(mode).fontSize(this.fs(10))
                    .fontColor(this.store.graphMode === index ? this.c.onAccent : this.c.sub)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .backgroundColor(this.store.graphMode === index ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.graphMode !== index) {
                        this.store.graphMode = index
                        if (index === 2) this.host.loadAnnualElevation()
                        else if (index === 3) this.host.loadObservabilityCalendar()
                        else if (index === 4) this.host.loadLunarElongation()
                        else if (index === 5) this.host.loadPlanetTimeSeries()
                        else this.host.loadAltAzCurve()
                      }
                    })
                }, (mode: string) => mode)
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
              if (this.store.graphMode === 0 || this.store.graphMode === 1) {
              Text('时间范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
              Row({ space: 4 }) {
                ForEach([12, 24, 48, 72], (hours: number) => {
                  Text(hours.toString() + 'h')
                    .fontSize(this.fs(10))
                    .fontColor(this.store.altAzHours === hours ? this.c.onAccent : this.c.sub)
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .backgroundColor(this.store.altAzHours === hours ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.altAzHours !== hours) {
                        this.store.altAzHours = hours
                        this.host.loadAltAzCurve()
                      }
                    })
                }, (hours: number) => hours.toString())
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
              Text('采样间隔').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
              Row({ space: 4 }) {
                ForEach([15, 30, 60], (stepMin: number) => {
                  Text(stepMin.toString() + ' 分')
                    .fontSize(this.fs(10))
                    .fontColor(this.store.altAzStepMin === stepMin ? this.c.onAccent : this.c.sub)
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .backgroundColor(this.store.altAzStepMin === stepMin ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.altAzStepMin !== stepMin) {
                        this.store.altAzStepMin = stepMin
                        this.host.loadAltAzCurve()
                      }
                    })
                }, (stepMin: number) => stepMin.toString())
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
              if (this.store.graphMode === 0) {
                Text('叠加曲线').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  Text('太阳').fontSize(this.fs(10))
                    .fontColor(this.store.altAzShowSun ? this.c.textStrong : this.c.sub)
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .backgroundColor(this.store.altAzShowSun ? AstroColors.solarDim : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.store.altAzShowSun = !this.store.altAzShowSun; this.host.loadAltAzCurve() })
                  Text('月亮').fontSize(this.fs(10))
                    .fontColor(this.store.altAzShowMoon ? this.c.textStrong : this.c.sub)
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .backgroundColor(this.store.altAzShowMoon ? this.c.detailSub : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.store.altAzShowMoon = !this.store.altAzShowMoon; this.host.loadAltAzCurve() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('显示高度不低于').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([-90, 0, 15, 30], (minimum: number) => {
                    Text(minimum === -90 ? '全部' : minimum.toString() + '°').fontSize(this.fs(10))
                      .fontColor(this.store.altAzMinimum === minimum ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.altAzMinimum === minimum ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.store.altAzMinimum = minimum })
                  }, (minimum: number) => minimum.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
              }
              Row({ space: 6 }) {
                Button(this.store.graphMode === 0 ? '刷新高度' : '刷新方位').fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
                  .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.store.altAzCurve = []; this.store.altAzError = ''; this.host.loadAltAzCurve() })
              }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 6 })
              if (this.store.graphLoading) {
                GraphLoadingRow({ label: this.store.graphProgress.length > 0 ? this.store.graphProgress : '正在计算' + this.host.altAzRangeLabel() + '的' + (this.store.graphMode === 0 ? '高度' : '方位角') + '变化…' })
              } else if (this.store.altAzError.length > 0) {
                Text(this.store.altAzError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                GraphSelectionGuide({ error: this.store.altAzError, onPick: () => { this.host.openGraphTargetPicker() } })
              } else if (this.store.altAzCurve.length === 0) {
                Text('没有可绘制的数据。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              } else {
                Text(this.store.altAzName + ' · ' + this.host.altAzRangeLabel() + (this.store.graphMode === 0 ? '高度变化' : '方位角变化') + '（每 ' + this.store.altAzStepMin.toString() + ' 分）').fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                Stack({ alignContent: Alignment.Center }) {
                  Row() {
                    ForEach(this.store.altAzCurve, (r: AltAzPoint) => {
                      if (this.store.graphMode === 0) {
                        Row({ space: 1 }) {
                          Column().width(this.host.altCurveSegmentWidth()).height(this.host.altBarHeight(r.altitude))
                            .backgroundColor(this.host.altitudeCurveColor(r.altitude, this.c.accent)).borderRadius(1)
                          if (this.store.altAzShowSun) {
                            Column().width(this.host.altCurveSegmentWidth()).height(this.host.altBarHeight(r.sunAltitude))
                              .backgroundColor(this.host.altitudeCurveColor(r.sunAltitude, AstroColors.solar)).borderRadius(1)
                          }
                          if (this.store.altAzShowMoon) {
                            Column().width(this.host.altCurveSegmentWidth()).height(this.host.altBarHeight(r.moonAltitude))
                              .backgroundColor(this.host.altitudeCurveColor(r.moonAltitude, this.c.fourth)).borderRadius(1)
                          }
                        }.width(this.host.altBarWidth()).height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                      } else {
                        Column().width(this.host.altBarWidth()).height(azBarHeight(r.azimuth))
                          .backgroundColor(this.c.accent).borderRadius(1)
                      }
                    }, (r: AltAzPoint, index: number) => index.toString())
                  }.width('100%').height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                  if (this.store.graphMode === 0 && this.store.altAzMinimum <= 0) {
                    Divider().color(this.c.sub).strokeWidth(1).width('100%').align(this.store.altAzMinimum === 0 ? Alignment.Bottom : Alignment.Center)
                  }
                }.width('100%').height(96).padding({ left: 6, right: 6 })
                Row() {
                  Text(this.store.graphMode === 0 ? '现在' : '0°').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Start)
                  Text(this.store.graphMode === 0 ? this.host.altAzMidpointLabel() : '180°').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
                  Text(this.store.graphMode === 0 ? '+' + this.store.altAzHours.toString() + 'h' : '360°').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End)
                }.width('100%').padding({ left: 6, right: 6 }).margin({ bottom: 6 })
                Text(this.store.graphMode === 0 ? (this.store.altAzMinimum <= 0 ? '横线是地平线；主曲线为目标，金色为太阳，银灰色为月亮。' : '曲线仅显示不低于 ' + this.store.altAzMinimum.toString() + '° 的部分；主曲线为目标，金色为太阳，银灰色为月亮。') : '方位角从北方 0° 起顺时针增加：东 90°、南 180°、西 270°。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                if (this.store.graphMode === 0) {
                  InfoRow({ label: '当前位置', value: this.host.altAzNowLabel() })
                  InfoRow({ label: '最高高度', value: this.host.altAzMaxLabel() })
                  InfoRow({ label: '地平线以上时长', value: this.host.altAzVisibleHours() })
                  InfoRow({ label: '显示下限', value: this.store.altAzMinimum === -90 ? '不限制' : this.store.altAzMinimum.toString() + '°' })
                } else {
                  InfoRow({ label: '当前方位', value: this.host.azimuthNowLabel() })
                }
              }
              } else if (this.store.graphMode === 2) {
                Text('选定本地时刻后，按全年每 3 天采样一次；与桌面版“全年高度”计算方式一致。')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                Row({ space: 8 }) {
                  Text('本地时刻 ' + this.store.annualElevationHour.toString().padStart(2, '0') + ':00').fontSize(this.fs(10)).fontColor(this.c.sub).width(100)
                  Slider({ value: this.store.annualElevationHour, min: 0, max: 23, step: 1 })
                    .sliderInteractionMode(SliderInteraction.SLIDE_ONLY).minResponsiveDistance(8)
                    .layoutWeight(1)
                    .onChange((value: number) => {
                      const hour = Math.round(value)
                      if (hour !== this.store.annualElevationHour) {
                        this.store.annualElevationHour = hour
                        this.host.loadAnnualElevation()
                      }
                    })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('显示高度不低于').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([-90, 0, 15, 30], (minimum: number) => {
                    Text(minimum === -90 ? '全部' : minimum.toString() + '°').fontSize(this.fs(10))
                      .fontColor(this.store.annualElevationMinimum === minimum ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.annualElevationMinimum === minimum ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.store.annualElevationMinimum = minimum })
                  }, (minimum: number) => minimum.toString())
                  Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.loadAnnualElevation() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                if (this.store.graphLoading) {
                  GraphLoadingRow({ label: this.store.graphProgress.length > 0 ? this.store.graphProgress : '正在生成全年高度曲线…' })
                } else if (this.store.annualElevationError.length > 0) {
                  Text(this.store.annualElevationError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                  GraphSelectionGuide({ error: this.store.annualElevationError, onPick: () => { this.host.openGraphTargetPicker() } })
                } else if (this.store.annualElevationData.length === 0) {
                  Text('没有可绘制的数据。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else {
                  Text(this.store.annualElevationName + ' · ' + this.store.annualElevationHour.toString().padStart(2, '0') + ':00 全年高度').fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                  Stack({ alignContent: Alignment.Center }) {
                    Row() {
                      ForEach(this.store.annualElevationData, (point: AnnualElevationPoint) => {
                        Column().width(this.host.annualBarWidth()).height(this.host.annualBarHeight(point.altitude))
                          .backgroundColor((point.altitude ?? -90) >= this.store.annualElevationMinimum ? this.c.accent : this.c.scrollbar).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(1)
                      }, (point: AnnualElevationPoint, index: number) => index.toString())
                    }.width('100%').height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                    if (this.store.annualElevationMinimum <= 0) {
                      Divider().color(this.c.sub).strokeWidth(1).width('100%')
                    }
                  }.width('100%').height(96).padding({ left: 6, right: 6 })
                  Row() {
                    Text('1月').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Start)
                    Text('4月').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
                    Text('7月').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
                    Text('10月').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End)
                  }.width('100%').padding({ left: 6, right: 6 }).margin({ bottom: 6 })
                  InfoRow({ label: '全年最高', value: this.host.annualMaxLabel() })
                  InfoRow({ label: '显示下限', value: this.store.annualElevationMinimum === -90 ? '不限制' : this.store.annualElevationMinimum.toString() + '°' })
                }
              } else if (this.store.graphMode === 3) {
                Text('按天文暗夜（太阳低于地平线 18°）统计；点任一晚可跳到目标最高的时刻。')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                Text('计划范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([30, 90], (days: number) => {
                    Text('未来 ' + days.toString() + ' 天').fontSize(this.fs(10))
                      .fontColor(this.store.observabilityDays === days ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.observabilityDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.observabilityDays !== days) {
                          this.store.observabilityDays = days
                          this.host.loadObservabilityCalendar()
                        }
                      })
                  }, (days: number) => days.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('最低高度').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([15, 20, 30], (altitude: number) => {
                    Text(altitude.toString() + '°').fontSize(this.fs(10))
                      .fontColor(this.store.observabilityMinAltitude === altitude ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.observabilityMinAltitude === altitude ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.observabilityMinAltitude !== altitude) {
                          this.store.observabilityMinAltitude = altitude
                          this.host.loadObservabilityCalendar()
                        }
                      })
                  }, (altitude: number) => altitude.toString())
                  Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.loadObservabilityCalendar() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                if (this.store.graphLoading) {
                  GraphLoadingRow({ label: this.store.observabilityProgress.length > 0 ? this.store.observabilityProgress : '正在计算未来多晚的观测窗口…' })
                } else if (this.store.observabilityError.length > 0) {
                  Text(this.store.observabilityError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                  GraphSelectionGuide({ error: this.store.observabilityError, onPick: () => { this.host.openGraphTargetPicker() } })
                } else if (this.store.observabilityData.length === 0) {
                  Text('所选时段没有可用观测窗口。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else {
                  Text(this.store.observabilityName + ' · 高于 ' + this.store.observabilityMinAltitude.toString() + '° 的暗夜可见时间')
                    .fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                  ForEach(this.store.observabilityData, (day: ObservabilityDay) => {
                    Column({ space: 2 }) {
                      Row() {
                        Text(day.date ?? '--').fontSize(this.fs(11)).fontColor(this.c.text).layoutWeight(1)
                        Text((day.visibleHours ?? 0).toFixed(1) + ' 小时').fontSize(this.fs(11))
                          .fontColor((day.visibleHours ?? 0) > 0 ? this.c.accent : this.c.sub)
                      }.width('100%').padding({ left: 8, right: 8 })
                      if ((day.darkHours ?? 0) > 0) {
                        Text('最佳 ' + this.host.fmtClock(day.peakTime) + ' · 最高 ' + this.host.fmtNum(day.maxAltitude, 1, '°') + ' · 暗夜 ' + this.host.fmtNum(day.darkHours, 1, ' 小时'))
                          .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12, right: 8 })
                        Text('月亮：照亮 ' + this.host.fmtNum(day.moonIllumination, 0, ' %') + '，高度 ' + this.host.fmtNum(day.moonAltitude, 0, '°'))
                          .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12, right: 8 })
                      } else {
                        Text('当地没有完整的天文暗夜。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12, right: 8 })
                      }
                    }.width('100%').padding({ top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 2 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.jumpToObservabilityDay(day) })
                  }, (day: ObservabilityDay, index: number) => index.toString())
                }
              } else if (this.store.graphMode === 4) {
                Text('显示选中目标与月亮的角距；金色柱表示距离小于参考线，通常意味着月光干扰更明显。')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                Text('时间范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([14, 30, 60], (days: number) => {
                    Text('未来 ' + days.toString() + ' 天').fontSize(this.fs(10))
                      .fontColor(this.store.lunarElongationDays === days ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.lunarElongationDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.lunarElongationDays !== days) {
                          this.store.lunarElongationDays = days
                          this.host.loadLunarElongation()
                        }
                      })
                  }, (days: number) => days.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('采样间隔').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([6, 12, 24], (hours: number) => {
                    Text(hours.toString() + ' 小时').fontSize(this.fs(10))
                      .fontColor(this.store.lunarElongationStepHours === hours ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.lunarElongationStepHours === hours ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.lunarElongationStepHours !== hours) {
                          this.store.lunarElongationStepHours = hours
                          this.host.loadLunarElongation()
                        }
                      })
                  }, (hours: number) => hours.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('月距参考线').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([10, 20, 40, 60], (limit: number) => {
                    Text(limit.toString() + '°').fontSize(this.fs(10))
                      .fontColor(this.store.lunarElongationLimit === limit ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.lunarElongationLimit === limit ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.store.lunarElongationLimit = limit })
                  }, (limit: number) => limit.toString())
                  Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.loadLunarElongation() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                if (this.store.graphLoading) {
                  GraphLoadingRow({ label: this.store.graphProgress.length > 0 ? this.store.graphProgress : '正在计算目标与月亮的角距…' })
                } else if (this.store.lunarElongationError.length > 0) {
                  Text(this.store.lunarElongationError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                  GraphSelectionGuide({ error: this.store.lunarElongationError, onPick: () => { this.host.openGraphTargetPicker() } })
                } else if (this.store.lunarElongationData.length === 0) {
                  Text('没有可绘制的数据。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else {
                  Text(this.store.lunarElongationName + ' · 未来 ' + this.store.lunarElongationDays.toString() + ' 天月距（每 ' + this.store.lunarElongationStepHours.toString() + ' 小时）')
                    .fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                  Stack({ alignContent: Alignment.Center }) {
                    Row() {
                      ForEach(this.store.lunarElongationData, (point: LunarElongationPoint) => {
                        Column().width(this.host.lunarElongationBarWidth()).height(lunarElongationBarHeight(point.separation))
                          .backgroundColor((point.separation ?? 180) < this.store.lunarElongationLimit ? AstroColors.solar : this.c.accent).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(1)
                      }, (point: LunarElongationPoint, index: number) => index.toString())
                    }.width('100%').height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                    Divider().color(AstroColors.solar).strokeWidth(1).width('100%').position({ x: 0, y: this.host.lunarElongationLineTop() })
                  }.width('100%').height(96).padding({ left: 6, right: 6 })
                  Row() {
                    Text('现在').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Start)
                    Text('+' + Math.round(this.store.lunarElongationDays / 2).toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
                    Text('+' + this.store.lunarElongationDays.toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End)
                  }.width('100%').padding({ left: 6, right: 6 }).margin({ bottom: 6 })
                  Text('纵轴 0°-180°；金色横线是 ' + this.store.lunarElongationLimit.toString() + '° 参考线。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                  InfoRow({ label: '当前月距', value: this.host.lunarElongationNowLabel() })
                  InfoRow({ label: '最接近月亮', value: this.host.lunarElongationClosestLabel() })
                  InfoRow({ label: '参考线', value: this.store.lunarElongationLimit.toString() + '°' })
                }
              } else {
                Text('桌面版“Graphs”双变量时间曲线：左右两条曲线各自缩放，适合比较不同量纲的变化趋势。')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                Text('时间范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach([30, 90, 365], (days: number) => {
                    Text(days === 365 ? '未来 1 年' : '未来 ' + days.toString() + ' 天').fontSize(this.fs(10))
                      .fontColor(this.store.planetTimeSeriesDays === days ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.planetTimeSeriesDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.planetTimeSeriesDays !== days) {
                          this.store.planetTimeSeriesDays = days
                          if (days === 365 && this.store.planetTimeSeriesStepHours < 24) this.store.planetTimeSeriesStepHours = 24
                          this.host.loadPlanetTimeSeries()
                        }
                      })
                  }, (days: number) => days.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('采样间隔').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Row({ space: 4 }) {
                  ForEach(this.store.planetTimeSeriesDays === 365 ? [24, 72] : [6, 24, 72], (hours: number) => {
                    Text(hours.toString() + ' 小时').fontSize(this.fs(10))
                      .fontColor(this.store.planetTimeSeriesStepHours === hours ? this.c.onAccent : this.c.sub)
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .backgroundColor(this.store.planetTimeSeriesStepHours === hours ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.planetTimeSeriesStepHours !== hours) {
                          this.store.planetTimeSeriesStepHours = hours
                          this.host.loadPlanetTimeSeries()
                        }
                      })
                  }, (hours: number) => hours.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('左轴：' + planetMetricLabel(this.store.planetTimeSeriesLeftMetric)).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Column({ space: 3 }) {
                  ForEach([['magnitude', 'phase', 'distance', 'elongation', 'angularSize'], ['phaseAngle', 'heliocentricDistance', 'transitAltitude', 'rightAscension', 'declination']], (metrics: Array<string>, row: number) => {
                    Row({ space: 3 }) {
                      ForEach(metrics, (metric: string) => {
                        Text(planetMetricLabel(metric)).fontSize(this.fs(10)).maxLines(1)
                          .fontColor(this.store.planetTimeSeriesLeftMetric === metric ? this.c.onAccent : this.c.sub)
                          .padding({ left: 5, right: 5, top: 4, bottom: 4 })
                          .backgroundColor(this.store.planetTimeSeriesLeftMetric === metric ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                          .borderRadius(UI_RADIUS_CONTROL)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                          .onClick(() => { this.store.planetTimeSeriesLeftMetric = metric; this.host.loadPlanetTimeSeries() })
                      }, (metric: string) => metric)
                    }.width('100%')
                  }, (metrics: Array<string>, row: number) => row.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Text('右轴：' + planetMetricLabel(this.store.planetTimeSeriesRightMetric)).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
                Column({ space: 3 }) {
                  ForEach([['magnitude', 'phase', 'distance', 'elongation', 'angularSize'], ['phaseAngle', 'heliocentricDistance', 'transitAltitude', 'rightAscension', 'declination']], (metrics: Array<string>, row: number) => {
                    Row({ space: 3 }) {
                      ForEach(metrics, (metric: string) => {
                        Text(planetMetricLabel(metric)).fontSize(this.fs(10)).maxLines(1)
                          .fontColor(this.store.planetTimeSeriesRightMetric === metric ? this.c.textStrong : this.c.sub)
                          .padding({ left: 5, right: 5, top: 4, bottom: 4 })
                          .backgroundColor(this.store.planetTimeSeriesRightMetric === metric ? AstroColors.solarDim : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                          .borderRadius(UI_RADIUS_CONTROL)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                          .onClick(() => { this.store.planetTimeSeriesRightMetric = metric; this.host.loadPlanetTimeSeries() })
                      }, (metric: string) => metric)
                    }.width('100%')
                  }, (metrics: Array<string>, row: number) => row.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                Row({ space: 6 }) {
                  Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.loadPlanetTimeSeries() })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
                if (this.store.graphLoading) {
                  GraphLoadingRow({ label: this.store.graphProgress.length > 0 ? this.store.graphProgress : '正在计算双变量时间曲线…' })
                } else if (this.store.planetTimeSeriesError.length > 0) {
                  Text(this.store.planetTimeSeriesError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                  GraphSelectionGuide({ error: this.store.planetTimeSeriesError, onPick: () => { this.host.openGraphTargetPicker() } })
                } else if (this.store.planetTimeSeriesData.length === 0) {
                  Text('没有可绘制的数据。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else {
                  Text(this.store.planetTimeSeriesName + ' · ' + planetMetricLabel(this.store.planetTimeSeriesLeftMetric) + ' / ' + planetMetricLabel(this.store.planetTimeSeriesRightMetric))
                    .fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                  Stack({ alignContent: Alignment.Center }) {
                    Row() {
                      ForEach(this.store.planetTimeSeriesData, (point: PlanetTimeSeriesPoint) => {
                        Row({ space: 1 }) {
                          Column().width(this.host.planetTimeSeriesSegmentWidth())
                            .height(planetTimeSeriesBarHeight(point.left, this.store.planetTimeSeriesLeftMin, this.store.planetTimeSeriesLeftMax))
                            .backgroundColor(this.c.accent).borderRadius(1)
                          Column().width(this.host.planetTimeSeriesSegmentWidth())
                            .height(planetTimeSeriesBarHeight(point.right, this.store.planetTimeSeriesRightMin, this.store.planetTimeSeriesRightMax))
                            .backgroundColor(AstroColors.solar).borderRadius(1)
                        }.width(this.host.planetTimeSeriesBarWidth()).height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                      }, (point: PlanetTimeSeriesPoint, index: number) => index.toString())
                    }.width('100%').height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
                  }.width('100%').height(96).padding({ left: 6, right: 6 })
                  Row() {
                    Text('现在').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Start)
                    Text('+' + Math.round(this.store.planetTimeSeriesDays / 2).toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
                    Text(this.store.planetTimeSeriesDays === 365 ? '+1年' : '+' + this.store.planetTimeSeriesDays.toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End)
                  }.width('100%').padding({ left: 6, right: 6 }).margin({ bottom: 6 })
                  Text('蓝色左轴：' + this.store.planetTimeSeriesLeftMin.toFixed(1) + ' - ' + this.store.planetTimeSeriesLeftMax.toFixed(1) + planetMetricUnit(this.store.planetTimeSeriesLeftMetric)
                    + '；金色右轴：' + this.store.planetTimeSeriesRightMin.toFixed(1) + ' - ' + this.store.planetTimeSeriesRightMax.toFixed(1) + planetMetricUnit(this.store.planetTimeSeriesRightMetric))
                    .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
                  InfoRow({ label: '当前 ' + planetMetricLabel(this.store.planetTimeSeriesLeftMetric), value: this.host.planetTimeSeriesValueLabel(this.store.planetTimeSeriesData[0].left, this.store.planetTimeSeriesLeftMetric) })
                  InfoRow({ label: '当前 ' + planetMetricLabel(this.store.planetTimeSeriesRightMetric), value: this.host.planetTimeSeriesValueLabel(this.store.planetTimeSeriesData[0].right, this.store.planetTimeSeriesRightMetric) })
                }
              }
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
  }
}
