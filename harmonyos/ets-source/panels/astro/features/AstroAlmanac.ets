// 年历工具页：四季节点、二十四节气、太阳/月亮升落与晨昏蒙影。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroAlmanacHost。

import { Theme } from '@kit.ArkUI'
import { SeasonEvent } from '../../../pages/StellariumTypes'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoRow } from '../../../common/ui/InfoRow'
import { SolarPathDiagramView } from '../SolarPathDiagramView'

export interface AstroAlmanacHost {
  loadAlmanac: () => void
  openCalendarsPanel: () => void
  fmtDateTime: (s: string | undefined) => string
  jdToDateStr: (jd: string) => string
  almanacHoursLabel: (key: string) => string
  jumpToAlmanacSeason: (event: SeasonEvent) => void
}

function noopAstroAlmanacHost(): AstroAlmanacHost {
  return {
    loadAlmanac: () => {},
    openCalendarsPanel: () => {},
    fmtDateTime: () => '',
    jdToDateStr: () => '',
    almanacHoursLabel: () => '',
    jumpToAlmanacSeason: () => {}
  }
}

@Component
export struct AstroAlmanac {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroAlmanacHost = noopAstroAlmanacHost()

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
      Row({ space: 6 }) {
        Text(this.store.isEarthObserver() ? I18n.t('i0133') : (this.store.observerPlanetZh + '年历与太阳日'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
        Button('世界多历法 →')
          .id('astro-open-calendars-btn')
          .fontSize(this.fs(11))
          .fontColor(this.c.accent)
          .backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_PILL)
          .constraintSize({ minHeight: this.ch(32) })
          .padding({ left: 10, right: 10 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.openCalendarsPanel() })
      }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 4, bottom: 8 })
      Row({ space: 8 }) {
        Button(I18n.t('i0240')).fontSize(this.fs(11.5)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 12, right: 12 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadAlmanac() })
        if (!this.store.isEarthObserver()) {
          Text('太阳日约 ' + this.store.almanacSolarDayHours.toFixed(1) + ' 小时 · 已隐藏地球节气')
            .fontSize(this.fs(10.5)).fontColor(this.c.sub).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.width('100%').alignItems(VerticalAlign.Center).margin({ bottom: 6 })
      if (this.store.almanacLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.c.accent)
          Text(this.store.almanacProgress.length > 0 ? this.store.almanacProgress : '正在计算年历…').fontSize(this.fs(11)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
      } else if (this.store.almanacError.length > 0) {
        Text(this.store.almanacError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      } else if (this.store.almanacData.size === 0) {
        Text('尚未生成年历。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      } else if (this.store.almanacData.size > 0) {
        if (this.store.almanacSeasons.length > 0) {
          Text(this.store.isEarthObserver()
            ? ((this.store.almanacSeasonYear.length > 0 ? this.store.almanacSeasonYear + ' 年' : '本年') + '四季节点')
            : (this.store.observerPlanetZh + '四季节点（按日心黄经 Ls 推算）'))
            .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
          ForEach(this.store.almanacSeasons, (event: SeasonEvent) => {
            Row({ space: 6 }) {
              Text(event.label ?? '').fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.accent).constraintSize({ minWidth: 44 })
              Text(this.host.fmtDateTime(event.date)).fontSize(this.fs(11)).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('持续 ' + (event.durationDays ?? 0).toFixed(1) + ' 天').fontSize(this.fs(10)).fontColor(this.c.sub).textAlign(TextAlign.End)
            }.width('100%').constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10, top: 6, bottom: 6 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 4 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToAlmanacSeason(event) })
          }, (event: SeasonEvent, index: number) => (event.jd ?? index).toString())
          Row()
            .width('100%').height(0.5)
            .backgroundColor(this.c.border)
            .margin({ top: 4, bottom: 4 })
        }
        if (this.store.almanacSolarTerms.length > 0) {
          Text('二十四节气').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
          ForEach(this.store.almanacSolarTerms, (term: SeasonEvent) => {
            Row({ space: 6 }) {
              Text(term.label ?? '').fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.accent).constraintSize({ minWidth: 50 })
              Text(this.host.fmtDateTime(term.date)).fontSize(this.fs(11)).fontColor(this.c.text).layoutWeight(1)
            }.width('100%').constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10, top: 6, bottom: 6 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 4 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.jumpToAlmanacSeason(term) })
          }, (term: SeasonEvent, index: number) => (term.key ?? (term.jd ?? index)).toString())
          Row()
            .width('100%').height(0.5)
            .backgroundColor(this.c.border)
            .margin({ top: 4, bottom: 4 })
        }
        Text(I18n.t('s0372')).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
        SolarPathDiagramView({
          sunRiseText: this.host.jdToDateStr(this.store.almanacData.get('sunRise') ?? '0'),
          sunTransitText: this.host.jdToDateStr(this.store.almanacData.get('sunTransit') ?? '0'),
          sunSetText: this.host.jdToDateStr(this.store.almanacData.get('sunSet') ?? '0'),
          astroEndText: this.host.jdToDateStr(this.store.almanacData.get('astronomicalSet') ?? '0'),
          astroStartText: this.host.jdToDateStr(this.store.almanacData.get('astronomicalRise') ?? '0'),
          daylightLabel: this.host.almanacHoursLabel('daylightHours'),
          nightMode: String(this.c.accent) === '#F00000'
        })
        InfoRow({ label: I18n.t('s0365'), value: this.host.jdToDateStr(this.store.almanacData.get('sunRise') ?? '0') })
        InfoRow({ label: I18n.t('s0366'), value: this.host.jdToDateStr(this.store.almanacData.get('sunSet') ?? '0') })
        InfoRow({ label: I18n.t('s0701'), value: this.host.jdToDateStr(this.store.almanacData.get('sunTransit') ?? '0') })
        InfoRow({ label: '昼长', value: this.host.almanacHoursLabel('daylightHours') })
        InfoRow({ label: '夜长', value: this.host.almanacHoursLabel('nightHours') })
        Text('晨昏蒙影').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ top: 8, bottom: 2 })
        InfoRow({ label: '民用晨光', value: this.host.jdToDateStr(this.store.almanacData.get('civilRise') ?? '0') })
        InfoRow({ label: '民用昏影', value: this.host.jdToDateStr(this.store.almanacData.get('civilSet') ?? '0') })
        InfoRow({ label: '航海晨光', value: this.host.jdToDateStr(this.store.almanacData.get('nauticalRise') ?? '0') })
        InfoRow({ label: '航海昏影', value: this.host.jdToDateStr(this.store.almanacData.get('nauticalSet') ?? '0') })
        InfoRow({ label: '天文晨光', value: this.host.jdToDateStr(this.store.almanacData.get('astronomicalRise') ?? '0') })
        InfoRow({ label: '天文昏影', value: this.host.jdToDateStr(this.store.almanacData.get('astronomicalSet') ?? '0') })
        Row()
          .width('100%').height(0.5)
          .backgroundColor(this.c.border)
          .margin({ top: 4, bottom: 4 })
        Text(this.store.isEarthObserver() ? I18n.t('s0373') : (this.store.almanacCompanionNameZh + '升落与相位'))
          .fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
        InfoRow({ label: this.store.isEarthObserver() ? I18n.t('s0367') : (this.store.almanacCompanionNameZh + '升起'), value: this.host.jdToDateStr(this.store.almanacData.get('moonRise') ?? '0') })
        InfoRow({ label: this.store.isEarthObserver() ? I18n.t('s0368') : (this.store.almanacCompanionNameZh + '落下'), value: this.host.jdToDateStr(this.store.almanacData.get('moonSet') ?? '0') })
        InfoRow({ label: I18n.t('s0701'), value: this.host.jdToDateStr(this.store.almanacData.get('moonTransit') ?? '0') })
        InfoRow({ label: this.store.isEarthObserver() ? I18n.t('s0369') : '被照面比例', value: parseFloat(this.store.almanacData.get('moonPhase') ?? '0').toFixed(1) + '%' })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
