// 行星计算工具页：实时数据 / 两天体距离曲线两模式。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroPlanetCalcHost。

import { Theme } from '@kit.ArkUI'
import { PlanetCalcItem, PlanetPairDistancePoint } from '../../../pages/StellariumTypes'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { AstroColors, DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoRow } from '../../../common/ui/InfoRow'
import { planetPairBodyName, planetPairBarHeight, planetPairLinearLabel } from '../../../common/derive/astro'

export interface AstroPlanetCalcHost {
  loadPlanetCalc: () => void
  loadPlanetPairDistance: () => void
  fmtClock: (s: string | undefined) => string
  callNative: (name: string, payload?: string) => void
  planetPairSegmentWidth: () => number
  planetPairBarWidth: () => number
  planetPairCurrentIndex: () => number
}

function noopAstroPlanetCalcHost(): AstroPlanetCalcHost {
  return {
    loadPlanetCalc: () => {},
    loadPlanetPairDistance: () => {},
    fmtClock: () => '',
    callNative: () => {},
    planetPairSegmentWidth: () => 0,
    planetPairBarWidth: () => 0,
    planetPairCurrentIndex: () => 0
  }
}

@Component
export struct AstroPlanetCalc {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroPlanetCalcHost = noopAstroPlanetCalcHost()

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
      Text(I18n.t('i0131')).fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 8 })
      Row({ space: 4 }) {
        ForEach(['实时数据', '距离曲线'], (mode: string, index: number) => {
          Text(mode).fontSize(this.fs(10))
            .fontColor(this.store.planetCalcMode === index ? this.c.onAccent : this.c.sub)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(this.store.planetCalcMode === index ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.planetCalcMode !== index) {
                this.store.planetCalcMode = index
                if (index === 1) this.host.loadPlanetPairDistance()
                else this.host.loadPlanetCalc()
              }
            })
        }, (mode: string) => mode)
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
      if (this.store.planetCalcMode === 0) {
        Row({ space: 6 }) {
          Button(I18n.t('i0243')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.loadPlanetCalc() })
        }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 6 })
        if (this.store.planetCalcLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text('正在计算各行星的实时数据…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
        } else if (this.store.planetCalcError.length > 0) {
          Text(this.store.planetCalcError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
        } else if (this.store.planetCalcData.length === 0) {
          Text('当前没有可显示的行星实时数据。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
        }
        ForEach(this.store.planetCalcData, (p: PlanetCalcItem) => {
          Column({ space: 2 }) {
            Row() {
              Text(p.name ?? '').fontSize(this.fs(12)).fontColor(this.c.text).layoutWeight(1)
              Text((p.magnitude ?? 0).toFixed(1) + ' 等').fontSize(this.fs(10)).fontColor(this.c.sub).width(52)
            }.width('100%').padding({ left: 8, right: 8 })
            Text('赤经 ' + String(p.ra ?? '--') + '   赤纬 ' + String(p.dec ?? '--'))
              .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            Text('高度 ' + (p.altitude ?? 0).toFixed(1) + '°   方位 ' + (p.azimuth ?? 0).toFixed(1) + '°'
              + (p.distanceAU !== undefined ? ('   距离 ' + (p.distanceAU ?? 0).toFixed(3) + ' AU') : ''))
              .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            if (p.elongation !== undefined) {
              Text('距角 ' + ((p.elongation ?? 0) * 180 / Math.PI).toFixed(1) + '°'
                + '   相位 ' + ((p.phase ?? 0) * 100).toFixed(0) + '%')
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            }
            if (p.phaseAngleDegrees !== undefined || p.heliocentricDistanceAU !== undefined) {
              Text((p.phaseAngleDegrees !== undefined ? '相位角 ' + p.phaseAngleDegrees.toFixed(1) + '°' : '')
                + (p.heliocentricDistanceAU !== undefined ? '   日心距 ' + p.heliocentricDistanceAU.toFixed(3) + ' AU' : ''))
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            }
            if (p.illumination !== undefined) {
              Text('照亮 ' + (p.illumination ?? 0).toFixed(1) + '%   月龄 ' + (p.age ?? 0).toFixed(1) + ' 天')
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            }
            if (p.rise !== undefined) {
              Text('升 ' + this.host.fmtClock(p.rise)
                + '  中天 ' + this.host.fmtClock(p.transit)
                + '  落 ' + this.host.fmtClock(p.set))
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
            }
          }.width('100%').padding({ top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 3 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.callNative('searchObject', String(p.englishName ?? '')) })
        }, (p: PlanetCalcItem, index: number) => index.toString())
      } else {
        Text('对应桌面版行星计算器的“图表”：蓝色为线性距离，金色为表观角距离；两轴独立缩放。')
          .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
        Text('第一个天体').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Column({ space: 3 }) {
          ForEach([['Sun', 'Earth', 'Moon', 'Mercury', 'Venus', 'Mars'], ['Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto']], (bodies: Array<string>, row: number) => {
            Row({ space: 3 }) {
              ForEach(bodies, (body: string) => {
                Text(planetPairBodyName(body)).fontSize(this.fs(10))
                  .fontColor(this.store.planetPairFirst === body ? this.c.onAccent : this.c.sub)
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .backgroundColor(this.store.planetPairFirst === body ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                  .borderRadius(UI_RADIUS_CONTROL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => {
                    if (body !== this.store.planetPairSecond) {
                      this.store.planetPairFirst = body
                      this.host.loadPlanetPairDistance()
                    }
                  })
              }, (body: string) => body)
            }.width('100%')
          }, (bodies: Array<string>, row: number) => row.toString())
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
        Text('第二个天体').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Column({ space: 3 }) {
          ForEach([['Sun', 'Earth', 'Moon', 'Mercury', 'Venus', 'Mars'], ['Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto']], (bodies: Array<string>, row: number) => {
            Row({ space: 3 }) {
              ForEach(bodies, (body: string) => {
                Text(planetPairBodyName(body)).fontSize(this.fs(10))
                  .fontColor(this.store.planetPairSecond === body ? this.c.textStrong : this.c.sub)
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .backgroundColor(this.store.planetPairSecond === body ? AstroColors.solarDim : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                  .borderRadius(UI_RADIUS_CONTROL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => {
                    if (body !== this.store.planetPairFirst) {
                      this.store.planetPairSecond = body
                      this.host.loadPlanetPairDistance()
                    }
                  })
              }, (body: string) => body)
            }.width('100%')
          }, (bodies: Array<string>, row: number) => row.toString())
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
        Text('前后范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Row({ space: 4 }) {
          ForEach([40, 80, 180], (days: number) => {
            Text('前后 ' + days.toString() + ' 天').fontSize(this.fs(10))
              .fontColor(this.store.planetPairDays === days ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.store.planetPairDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
              .borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                if (this.store.planetPairDays !== days) {
                  this.store.planetPairDays = days
                  if (days === 80 && this.store.planetPairStepDays < 2) this.store.planetPairStepDays = 2
                  if (days === 180 && this.store.planetPairStepDays < 4) this.store.planetPairStepDays = 4
                  this.host.loadPlanetPairDistance()
                }
              })
          }, (days: number) => days.toString())
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
        Text('采样步长').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Row({ space: 4 }) {
          ForEach(this.store.planetPairDays === 40 ? [1, 2, 4, 7] : (this.store.planetPairDays === 80 ? [2, 4, 7] : [4, 7]), (step: number) => {
            Text(step.toString() + ' 天').fontSize(this.fs(10))
              .fontColor(this.store.planetPairStepDays === step ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.store.planetPairStepDays === step ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
              .borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                if (this.store.planetPairStepDays !== step) {
                  this.store.planetPairStepDays = step
                  this.host.loadPlanetPairDistance()
                }
              })
          }, (step: number) => step.toString())
          Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.loadPlanetPairDistance() })
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
        if (this.store.planetPairDistanceLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text(this.store.planetPairProgress.length > 0 ? this.store.planetPairProgress : '正在计算两天体之间的距离变化…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
        } else if (this.store.planetPairDistanceError.length > 0) {
          Text(this.store.planetPairDistanceError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
        } else if (this.store.planetPairDistanceData.length === 0) {
          Text('尚未生成距离曲线。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
        } else {
          Text(this.store.planetPairFirstName + ' ↔ ' + this.store.planetPairSecondName + ' · 前后 ' + this.store.planetPairDays.toString() + ' 天')
            .fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
          Stack({ alignContent: Alignment.Center }) {
            Row() {
              ForEach(this.store.planetPairDistanceData, (point: PlanetPairDistancePoint) => {
                Row({ space: 1 }) {
                  Column().width(this.host.planetPairSegmentWidth())
                    .height(planetPairBarHeight(point.linearDistance, this.store.planetPairLinearMin, this.store.planetPairLinearMax))
                    .backgroundColor(this.c.accent).borderRadius(1)
                  if (this.store.planetPairAngularAvailable) {
                    Column().width(this.host.planetPairSegmentWidth())
                      .height(planetPairBarHeight(point.angularDistance, this.store.planetPairAngularMin, this.store.planetPairAngularMax))
                      .backgroundColor(AstroColors.solar).borderRadius(1)
                  }
                }.width(this.host.planetPairBarWidth()).height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
              }, (point: PlanetPairDistancePoint, index: number) => index.toString())
            }.width('100%').height(96).alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceBetween)
          }.width('100%').height(96).padding({ left: 6, right: 6 })
          Row() {
            Text('-' + this.store.planetPairDays.toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Start)
            Text('现在').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.Center)
            Text('+' + this.store.planetPairDays.toString() + '天').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End)
          }.width('100%').padding({ left: 6, right: 6 }).margin({ bottom: 6 })
          Text(this.store.planetPairAngularAvailable ? '蓝色线性距离：' + this.store.planetPairLinearMin.toFixed(3) + ' - ' + this.store.planetPairLinearMax.toFixed(3) + ' AU；金色角距离：' + this.store.planetPairAngularMin.toFixed(1) + ' - ' + this.store.planetPairAngularMax.toFixed(1) + '°' : '蓝色为线性距离；与观测地球比较时，表观角距离不适用。')
            .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
          InfoRow({ label: '当前线性距离', value: planetPairLinearLabel(this.store.planetPairDistanceData[this.host.planetPairCurrentIndex()].linearDistance) })
          if (this.store.planetPairAngularAvailable) {
            InfoRow({ label: '当前角距离', value: (this.store.planetPairDistanceData[this.host.planetPairCurrentIndex()].angularDistance ?? 0).toFixed(1) + '°' })
          }
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
