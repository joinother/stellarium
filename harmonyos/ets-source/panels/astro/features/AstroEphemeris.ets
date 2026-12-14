// 星历表工具页：当前选中天体 / 两个天体 / 全部肉眼行星，多天多步长采样。
// 从 AstroPanel 抽出的 feature 组件；依赖 AstroStore/ObjectDetailStore 与窄接口 AstroEphemerisHost。

import { Theme } from '@kit.ArkUI'
import { EphemerisRow } from '../../../pages/StellariumTypes'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { ObjectDetailStore } from '../../../state/ObjectDetailStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { planetPairBodyName } from '../../../common/derive/astro'
import { zhNameOf } from '../../../common/derive/labels'

export interface AstroEphemerisHost {
  loadEphemeris: () => void
  openEphemerisTargetPicker: () => void
  ephemerisStartOptionLabel: (offsetDays: number) => string
  chooseEphemerisStartDate: () => void
  fmtEphemerisDate: (s: string | undefined) => string
  fmtNum: (v: number | undefined, digits: number, suffix: string) => string
  jumpToEphemerisRow: (row: EphemerisRow) => void
}

function noopAstroEphemerisHost(): AstroEphemerisHost {
  return {
    loadEphemeris: () => {},
    openEphemerisTargetPicker: () => {},
    ephemerisStartOptionLabel: () => '',
    chooseEphemerisStartDate: () => {},
    fmtEphemerisDate: () => '',
    fmtNum: () => '',
    jumpToEphemerisRow: () => {}
  }
}

@Component
export struct AstroEphemeris {
  @ObjectLink store: AstroStore
  @ObjectLink objectDetailStore: ObjectDetailStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroEphemerisHost = noopAstroEphemerisHost()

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
      Text(I18n.t('i0126')).fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 8 })
      Text('计算对象').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
      Row({ space: 4 }) {
        ForEach(['当前选中天体', '两个天体', '全部肉眼行星'], (label: string, mode: number) => {
          Text(label).fontSize(this.fs(10))
            .fontColor(this.store.ephemerisMode === mode ? this.c.onAccent : this.c.sub)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .backgroundColor(this.store.ephemerisMode === mode ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.store.ephemerisMode = mode })
        }, (label: string) => label)
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 5 })
      if (this.store.ephemerisMode === 0) {
        Row({ space: 8 }) {
          Column({ space: 1 }) {
            Text('星历目标').fontSize(this.fs(10)).fontColor(this.c.sub)
            Text(this.objectDetailStore.selectedName.length > 0 ? zhNameOf(this.objectDetailStore.selectedName) : '尚未选择天体')
              .fontSize(this.fs(11)).fontColor(this.objectDetailStore.selectedName.length > 0 ? this.c.textStrong : this.c.sub)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button(this.objectDetailStore.selectedName.length > 0 ? '更换天体' : '选择天体')
            .fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.openEphemerisTargetPicker() })
        }.width('100%').padding({ left: 4, right: 4, top: 4, bottom: 5 })
          .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 5 })
      }
      if (this.store.ephemerisMode === 1) {
        Text('第一个天体').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Scroll() {
          Row({ space: 4 }) {
            ForEach(['Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto'], (body: string) => {
              Text(planetPairBodyName(body)).fontSize(this.fs(10))
                .fontColor(this.store.ephemerisPrimary === body ? this.c.onAccent : this.c.sub)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .backgroundColor(this.store.ephemerisPrimary === body ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  this.store.ephemerisPrimary = body
                  if (this.store.ephemerisSecondary === body) this.store.ephemerisSecondary = 'Sun'
                })
            }, (body: string) => body)
          }.padding({ left: 2, right: 2 })
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).margin({ bottom: 4 })
        Text('第二个天体').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Scroll() {
          Row({ space: 4 }) {
            ForEach(['Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto'], (body: string) => {
              if (body !== this.store.ephemerisPrimary) {
                Text(planetPairBodyName(body)).fontSize(this.fs(10))
                  .fontColor(this.store.ephemerisSecondary === body ? this.c.onAccent : this.c.sub)
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .backgroundColor(this.store.ephemerisSecondary === body ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.store.ephemerisSecondary = body })
              }
            }, (body: string) => body)
          }.padding({ left: 2, right: 2 })
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).margin({ bottom: 5 })
      }
      Text('时间范围').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
      Row({ space: 4 }) {
        ForEach([7, 14, 31], (days: number) => {
          Text(days.toString() + ' 天')
            .fontSize(this.fs(10))
            .fontColor(this.store.ephemerisDays === days ? this.c.onAccent : this.c.sub)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.store.ephemerisDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.ephemerisDays !== days) {
                this.store.ephemerisDays = days
                this.host.loadEphemeris()
              }
            })
        }, (days: number) => days.toString())
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
      Text('开始日期').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
      Row({ space: 4 }) {
        ForEach([0, 1, 7, 30], (offsetDays: number) => {
          Text(this.host.ephemerisStartOptionLabel(offsetDays)).fontSize(this.fs(10))
            .fontColor(this.store.ephemerisStartOffsetDays === offsetDays ? this.c.onAccent : this.c.sub)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.store.ephemerisStartOffsetDays === offsetDays ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.ephemerisStartOffsetDays !== offsetDays) {
                this.store.ephemerisStartOffsetDays = offsetDays
                this.host.loadEphemeris()
              }
            })
        }, (offsetDays: number) => offsetDays.toString())
        Button(this.store.ephemerisStartOffsetDays < 0 ? this.host.ephemerisStartOptionLabel(-1) : '指定日期').fontSize(this.fs(10))
          .fontColor(this.store.ephemerisStartOffsetDays < 0 ? this.c.onAccent : this.c.sub)
          .constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .backgroundColor(this.store.ephemerisStartOffsetDays < 0 ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .borderRadius(UI_RADIUS_CONTROL)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.chooseEphemerisStartDate() })
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
      Text('采样间隔').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
      Row({ space: 4 }) {
        ForEach([1, 3, 6, 12, 24], (hours: number) => {
          Text(hours.toString() + ' 小时')
            .fontSize(this.fs(10))
            .fontColor(this.store.ephemerisStepHours === hours ? this.c.onAccent : this.c.sub)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.store.ephemerisStepHours === hours ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.ephemerisStepHours !== hours) {
                this.store.ephemerisStepHours = hours
                this.host.loadEphemeris()
              }
            })
        }, (hours: number) => hours.toString())
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
      Row({ space: 6 }) {
        Button('刷新星历').fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadEphemeris() })
      }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 6 })
      Text(this.store.ephemerisMode === 0 ? '选择天体后将自动生成星历；点任一行可跳到对应时刻。' : (this.store.ephemerisMode === 1 ? '两个天体共用同一时间轴，便于直接比较位置和星等。' : '肉眼行星模式在地球上显示水星、金星、火星、木星和土星。')).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
      if (this.store.ephemerisLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(22).height(22).color(this.c.accent)
          Text(this.store.ephemerisProgress.length > 0 ? this.store.ephemerisProgress : '正在生成星历…').fontSize(this.fs(11)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
      } else if (this.store.ephemerisError.length > 0) {
        Text(this.store.ephemerisError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      } else if (this.store.ephemerisData.length === 0) {
        Text('尚未生成星历。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      } else {
        Text(this.store.ephemerisName + ' · 从' + this.host.ephemerisStartOptionLabel(this.store.ephemerisStartOffsetDays) + '开始，持续 ' + this.store.ephemerisDays.toString() + ' 天（每 ' + this.store.ephemerisStepHours.toString() + ' 小时）').fontSize(this.fs(11)).fontColor(this.c.text).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
        if (this.store.ephemerisMeta.length > 0) {
          Text(this.store.ephemerisMeta).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
        }
      }
      ForEach(this.store.ephemerisData, (row: EphemerisRow) => {
        Column({ space: 1 }) {
          Row({ space: 8 }) {
            Text(this.host.fmtEphemerisDate(row.date)).fontSize(this.fs(10)).fontColor(this.c.text).width(96)
            Text((row.bodyName !== undefined ? row.bodyName + '  ' : '') + '赤经 ' + (row.ra ?? '--')).fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).maxLines(1)
          }.width('100%')
          Text('赤纬 ' + (row.dec ?? '--')).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          if (row.raOfDate !== undefined || row.decOfDate !== undefined) {
            Text('当日坐标 ' + (row.raOfDate ?? '--') + '  ' + (row.decOfDate ?? '--')).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          }
          Text('高度 ' + this.host.fmtNum(row.altitude, 1, '°')
            + '   方位 ' + this.host.fmtNum(row.azimuth, 0, '°')
            + '   星等 ' + this.host.fmtNum(row.magnitude, 1, ''))
            .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          if (row.hourAngle !== undefined || row.polarDistanceDegrees !== undefined) {
            Text('时角 ' + (row.hourAngle ?? '--') + '   极距 ' + this.host.fmtNum(row.polarDistanceDegrees, 2, '°')
              + (row.airmass !== undefined ? '   气团 ' + row.airmass.toFixed(2) : ''))
              .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          }
          if (row.phase !== undefined || row.distanceAU !== undefined || row.elongationDegrees !== undefined) {
            Text((row.phase !== undefined ? '相位 ' + (row.phase * 100).toFixed(1) + '%' : '')
              + (row.distanceAU !== undefined ? '   距离 ' + row.distanceAU.toFixed(3) + ' AU' : '')
              + (row.elongationDegrees !== undefined ? '   距日 ' + row.elongationDegrees.toFixed(1) + '°' : ''))
              .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          }
          if (row.angularSizeArcmin !== undefined) {
            Text('视直径 ' + row.angularSizeArcmin.toFixed(2) + '′').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
          }
        }.width('100%').padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 2 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.jumpToEphemerisRow(row) })
      }, (row: EphemerisRow, index: number) => index.toString())
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
