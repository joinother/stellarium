// 升降中天工具页：选中天体的升起/中天/落下时刻与升中天落日期表。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroRtsHost。

import { Theme } from '@kit.ArkUI'
import { RtsCalendarDay } from '../../../pages/StellariumTypes'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoRow } from '../../../common/ui/InfoRow'
import { RtsSelectionGuide } from '../GraphGuides'
import { TargetTransitArcView } from '../TargetTransitArcView'
import { rtsCalendarDurationLabel } from '../../../common/derive/astro'

export interface AstroRtsHost {
  loadRTS: () => void
  openRtsTargetPicker: () => void
  hasSelectedObject: () => boolean
  jdToDateStr: (jd: string) => string
  jumpToRts: (key: string) => void
  markRtsCalendarForRegeneration: () => void
  rtsCalendarStartOptionLabel: (offsetDays: number) => string
  chooseRtsCalendarStartDate: () => void
  loadRtsCalendar: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtClock: (s: string | undefined) => string
  jumpToRtsCalendar: (day: RtsCalendarDay) => void
}

function noopAstroRtsHost(): AstroRtsHost {
  return {
    loadRTS: () => {},
    openRtsTargetPicker: () => {},
    hasSelectedObject: () => false,
    jdToDateStr: () => '',
    jumpToRts: () => {},
    markRtsCalendarForRegeneration: () => {},
    rtsCalendarStartOptionLabel: () => '',
    chooseRtsCalendarStartDate: () => {},
    loadRtsCalendar: () => {},
    fmtDateTime: () => '',
    fmtClock: () => '',
    jumpToRtsCalendar: () => {}
  }
}

@Component
export struct AstroRts {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroRtsHost = noopAstroRtsHost()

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
      Text(I18n.t('i0127')).fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 8 })
      Button(I18n.t('i0239')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
        .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.loadRTS() })
      if (!this.host.hasSelectedObject()) {
        RtsSelectionGuide({ onPick: () => { this.host.openRtsTargetPicker() } })
      } else if (this.store.rtsLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text('正在计算升起、中天和落下时间…').fontSize(this.fs(11)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
      } else if (this.store.rtsError.length > 0) {
        Text(this.store.rtsError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
      } else if (this.store.rtsData.size > 0) {
        TargetTransitArcView({
          objectName: this.store.rtsData.get('name') ?? '目标天体',
          riseText: this.host.jdToDateStr(this.store.rtsData.get('nextRiseText') ?? '0'),
          transitText: this.host.jdToDateStr(this.store.rtsData.get('nextTransitText') ?? '0'),
          setText: this.host.jdToDateStr(this.store.rtsData.get('nextSetText') ?? '0'),
          nightMode: String(this.c.accent) === '#F00000',
          onJumpRise: (): void => { this.host.jumpToRts('nextRiseJD') },
          onJumpTransit: (): void => { this.host.jumpToRts('nextTransitJD') },
          onJumpSet: (): void => { this.host.jumpToRts('nextSetJD') }
        })
        InfoRow({ label: I18n.t('s0358'), value: this.store.rtsData.get('name') ?? 'N/A' })
        Row()
          .width('100%').height(0.5)
          .backgroundColor(this.c.border)
          .margin({ top: 4, bottom: 4 })
        Text(I18n.t('s0370')).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
        InfoRow({ label: I18n.t('s0700'), value: this.host.jdToDateStr(this.store.rtsData.get('nextRiseText') ?? '0') })
        InfoRow({ label: I18n.t('s0701'), value: this.host.jdToDateStr(this.store.rtsData.get('nextTransitText') ?? '0') })
        InfoRow({ label: I18n.t('s0702'), value: this.host.jdToDateStr(this.store.rtsData.get('nextSetText') ?? '0') })
        Row()
          .width('100%').height(0.5)
          .backgroundColor(this.c.border)
          .margin({ top: 4, bottom: 4 })
        Text(I18n.t('s0371')).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
        InfoRow({ label: I18n.t('s0700'), value: this.host.jdToDateStr(this.store.rtsData.get('prevRiseText') ?? '0') })
        InfoRow({ label: I18n.t('s0701'), value: this.host.jdToDateStr(this.store.rtsData.get('prevTransitText') ?? '0') })
        InfoRow({ label: I18n.t('s0702'), value: this.host.jdToDateStr(this.store.rtsData.get('prevSetText') ?? '0') })
      }
      if (this.host.hasSelectedObject()) {
        Row({ space: 6 }) {
          Button(I18n.t('i0146')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToRts('nextRiseJD') })
          Button(I18n.t('i0148')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToRts('nextTransitJD') })
          Button(I18n.t('i0147')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToRts('nextSetJD') })
        }.width('100%').padding({ left: 4, right: 4 }).margin({ top: 8 })
        Row()
          .width('100%').height(0.5)
          .backgroundColor(this.c.border)
          .margin({ top: 10, bottom: 8 })
        Text('升中天落日期表').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Text('持续时长').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Scroll() {
          Row({ space: 4 }) {
            ForEach([7, 14, 31, 62, 92, 183, 365], (days: number) => {
              Text(rtsCalendarDurationLabel(days)).fontSize(this.fs(10))
                .fontColor(this.store.rtsCalendarDays === days ? this.c.onAccent : this.c.sub)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .backgroundColor(this.store.rtsCalendarDays === days ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  if (this.store.rtsCalendarDays !== days) {
                    this.store.rtsCalendarDays = days
                    this.host.markRtsCalendarForRegeneration()
                  }
                })
            }, (days: number) => days.toString())
          }.padding({ left: 2, right: 2 })
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).margin({ bottom: 5 })
        Text('开始日期').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 3 })
        Row({ space: 4 }) {
          ForEach([0, 1, 7, 30], (offsetDays: number) => {
            Text(this.host.rtsCalendarStartOptionLabel(offsetDays)).fontSize(this.fs(10))
              .fontColor(this.store.rtsCalendarStartOffsetDays === offsetDays ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.store.rtsCalendarStartOffsetDays === offsetDays ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
              .borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                if (this.store.rtsCalendarStartOffsetDays !== offsetDays) {
                  this.store.rtsCalendarStartOffsetDays = offsetDays
                  this.host.markRtsCalendarForRegeneration()
                }
              })
          }, (offsetDays: number) => offsetDays.toString())
          Button(this.store.rtsCalendarStartOffsetDays < 0 ? this.host.rtsCalendarStartOptionLabel(-1) : '指定日期').fontSize(this.fs(10))
            .fontColor(this.store.rtsCalendarStartOffsetDays < 0 ? this.c.onAccent : this.c.sub)
            .constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.store.rtsCalendarStartOffsetDays < 0 ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.chooseRtsCalendarStartDate() })
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 5 })
        Row({ space: 6 }) {
          Button('生成日期表').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.loadRtsCalendar() })
        }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 5 })
        if (this.store.rtsCalendarLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(22).height(22).color(this.c.accent)
            Text('正在生成升中天落日期表… ' + this.store.rtsCalendarProgress.toString() + '/' + this.store.rtsCalendarTotalDays.toString() + ' 天').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
        } else if (this.store.rtsCalendarNeedsGeneration) {
          Text('参数已更新，请点击生成日期表开始计算。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 4 })
        } else if (this.store.rtsCalendarError.length > 0) {
          Text(this.store.rtsCalendarError).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 4 })
        } else if (this.store.rtsCalendarData.length > 0) {
          Text(this.store.rtsCalendarName + ' · 从' + this.host.rtsCalendarStartOptionLabel(this.store.rtsCalendarStartOffsetDays) + '开始，持续 ' + rtsCalendarDurationLabel(this.store.rtsCalendarDays) + '；每项按本地日期计算，点击可跳到该日中天。')
            .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
          ForEach(this.store.rtsCalendarData, (day: RtsCalendarDay) => {
            Column({ space: 1 }) {
              Row() {
                Text(this.host.fmtDateTime(day.date)).fontSize(this.fs(10)).fontColor(this.c.text).width(94)
                if (day.status !== undefined) {
                  Text(day.status ?? '').fontSize(this.fs(10)).fontColor(this.c.accent).layoutWeight(1)
                } else {
                  Text('升 ' + this.host.fmtClock(day.rise) + '  中天 ' + this.host.fmtClock(day.transit) + '  落 ' + this.host.fmtClock(day.set))
                    .fontSize(this.fs(10)).fontColor(this.c.text).layoutWeight(1).maxLines(1)
                }
              }.width('100%').padding({ left: 8, right: 8 })
              if (day.status === undefined) {
                Text('中天高度 ' + (day.transitAltitude ?? 0).toFixed(1) + '°   星等 ' + (day.magnitude ?? 0).toFixed(1)
                  + '   距日 ' + (day.solarElongation ?? 0).toFixed(1) + '°   距月 ' + (day.lunarElongation ?? 0).toFixed(1) + '°')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 }).maxLines(1)
              }
            }.width('100%').padding({ top: 4, bottom: 4 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 2 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToRtsCalendar(day) })
          }, (day: RtsCalendarDay, index: number) => day.date ?? index.toString())
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
