// 今晚推荐工具页：太阳与暗夜窗口、月亮信息、WUT 可观测目标与今晚行星/流星雨。
// 从 AstroPanel 抽出的 feature 组件；依赖 AstroStore/WutStore/SessionToolStore 与窄接口 AstroTonightHost。

import { Theme } from '@kit.ArkUI'
import { TonightPlanet, TonightShower, WutTarget, TabItem } from '../../../pages/StellariumTypes'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { WutStore } from '../../../state/WutStore'
import { SessionToolStore } from '../../../state/SessionToolStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoRow } from '../../../common/ui/InfoRow'
import { SolarPathDiagramView } from '../SolarPathDiagramView'
import { WutTargetCard } from '../WutTargetCard'
import { ContinuationSection } from '../ContinuationSection'
import { getIcon } from '../../../common/ui/ShellIcons'
import { tintMatrixFor } from '../../../common/ui/IconTint'
import { wutCategoryOptions, wutCategoryKey, wutDirectionLabel } from '../../../common/derive/catalog'
import { zhType } from '../../../common/derive/labels'

export interface AstroTonightHost {
  loadTonightAstro: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtNum: (v: number | undefined, digits: number, suffix: string) => string
  fmtClock: (s: string | undefined) => string
  wutCategoryTitle: () => string
  wutTargetTitle: (target: WutTarget) => string
  wutTargetSubtitle: (target: WutTarget) => string
  selectAstroFilter: (key: string, value: string) => void
  loadWutTargets: () => void
  jumpToWutTarget: (target: WutTarget) => void
  jumpToJdSmooth: (jd: number, label: string) => void
  sessionExport: () => void
  sessionApply: () => void
  sessionHandoff: () => void
}

function noopAstroTonightHost(): AstroTonightHost {
  return {
    loadTonightAstro: () => {},
    fmtDateTime: () => '',
    fmtNum: () => '',
    fmtClock: () => '',
    wutCategoryTitle: () => '',
    wutTargetTitle: () => '',
    wutTargetSubtitle: () => '',
    selectAstroFilter: () => {},
    loadWutTargets: () => {},
    jumpToWutTarget: () => {},
    jumpToJdSmooth: () => {},
    sessionExport: () => {},
    sessionApply: () => {},
    sessionHandoff: () => {}
  }
}

@Component
export struct AstroTonight {
  @ObjectLink store: AstroStore
  @ObjectLink wutStore: WutStore
  @ObjectLink sessionToolStore: SessionToolStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroTonightHost = noopAstroTonightHost()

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
      Text('今晚可观测目标').fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 2 })
      Text('按时段、最低高度和星等筛选适合观测的天体。').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 6 })
      Row({ space: 6 }) {
        Button('刷新可观测目标').fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.store.tonightAstro = null; this.host.loadTonightAstro() })
      }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 6 })
      if (this.store.tonightAstro === null) {
        Text('（正在汇总今晚的观测条件…）').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
      } else {
        SolarPathDiagramView({
          sunRiseText: this.host.fmtDateTime(this.store.tonightAstro!.sun?.rise),
          sunTransitText: '',
          sunSetText: this.host.fmtDateTime(this.store.tonightAstro!.sun?.set),
          astroEndText: this.host.fmtDateTime(this.store.tonightAstro!.sun?.astroTwilightEnd),
          astroStartText: this.host.fmtDateTime(this.store.tonightAstro!.sun?.astroTwilightStart),
          daylightLabel: this.store.tonightAstro!.sun?.darkWindowHours !== undefined
            ? (Math.max(0, 24 - (this.store.tonightAstro!.sun?.darkWindowHours ?? 0)).toFixed(1) + 'h') : '',
          nightMode: String(this.c.accent) === '#F00000'
        })
        Text('太阳与暗夜窗口').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 2 })
        InfoRow({ label: '日落', value: this.host.fmtDateTime(this.store.tonightAstro!.sun?.set) })
        InfoRow({ label: '天文暮光结束', value: this.host.fmtDateTime(this.store.tonightAstro!.sun?.astroTwilightEnd) })
        InfoRow({ label: '天文暮光开始', value: this.host.fmtDateTime(this.store.tonightAstro!.sun?.astroTwilightStart) })
        InfoRow({ label: '日出', value: this.host.fmtDateTime(this.store.tonightAstro!.sun?.rise) })
        InfoRow({ label: '可用暗夜时长', value: this.host.fmtNum(this.store.tonightAstro!.sun?.darkWindowHours, 1, ' 小时') })
        Text('月亮').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ top: 8, bottom: 2 })
        InfoRow({ label: '月相', value: this.store.tonightAstro!.moon?.phaseName ?? '--' })
        InfoRow({ label: '照亮比例', value: this.host.fmtNum(this.store.tonightAstro!.moon?.illumination, 1, ' %') })
        InfoRow({ label: '月龄', value: this.host.fmtNum(this.store.tonightAstro!.moon?.age, 1, ' 天') })
        InfoRow({ label: '月出', value: this.host.fmtDateTime(this.store.tonightAstro!.moon?.rise) })
        InfoRow({ label: '月落', value: this.host.fmtDateTime(this.store.tonightAstro!.moon?.set) })
        Text('今晚可观测目标').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ top: 8, bottom: 2 })
        Button({ type: ButtonType.Normal }) {
          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Text('选择类别').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%')
              Text(this.host.wutCategoryTitle()).fontSize(this.fs(14)).fontColor(this.c.text).width('100%')
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Image(getIcon('chevron_right', false)).width(18).height(18).supportSvg2(true).colorFilter(tintMatrixFor(this.c.sub))
              .rotate({ angle: this.wutStore.wutCategoriesExpanded ? 90 : 0 })
          }.width('100%')
        }.width('100%').padding(12).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseInOut }, () => {
              this.wutStore.wutCategoriesExpanded = !this.wutStore.wutCategoriesExpanded
            })
          })
        if (this.wutStore.wutCategoriesExpanded) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(wutCategoryOptions(), (option: TabItem) => {
              Text(option.label).fontSize(this.fs(12)).width('48%')
                .fontColor(this.wutStore.wutCategory === wutCategoryKey(option.id) ? this.c.onAccent : this.c.sub)
                .padding(10).margin({ right: '2%', bottom: 6 })
                .backgroundColor(this.wutStore.wutCategory === wutCategoryKey(option.id) ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  const category = wutCategoryKey(option.id)
                  this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseInOut }, () => {
                    this.wutStore.wutCategoriesExpanded = false
                  })
                  if (this.wutStore.wutCategory !== category) {
                    this.wutStore.wutCategory = category
                    this.wutStore.wutAngularSizeAvailable = !['stars', 'variableStars', 'highProperMotion', 'carbonStars', 'bariumStars'].includes(category)
                    this.host.loadWutTargets()
                  }
                })
            }, (option: TabItem) => option.id.toString())
          }.width('100%').margin({ top: 8 }).transition(TransitionEffect.OPACITY)
        }
        Column({ space: 10 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            Text('观测时段').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 6 })
            ForEach(['evening', 'midnight', 'morning', 'night'], (period: string) => {
              Text(period === 'evening' ? '傍晚' : (period === 'morning' ? '清晨' : (period === 'night' ? '整夜' : '午夜')))
                .fontSize(this.fs(12)).fontColor(this.wutStore.wutPeriod === period ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: 9, bottom: 9 }).margin({ right: 6, bottom: 6 })
                .backgroundColor(this.wutStore.wutPeriod === period ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .id('astro-filter-period-' + period)
                .onClick(() => { this.host.selectAstroFilter('period', period) })
            }, (period: string) => period)
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            Text('地平高度高于').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 6 })
            ForEach([0, 10, 20, 30, 45], (altitude: number) => {
              Text(altitude.toString() + '°').fontSize(this.fs(12))
                .fontColor(this.wutStore.wutMinAltitude === altitude ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: 9, bottom: 9 }).margin({ right: 6, bottom: 6 })
                .backgroundColor(this.wutStore.wutMinAltitude === altitude ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .id('astro-filter-altitude-' + altitude.toString())
                .onClick(() => { this.host.selectAstroFilter('altitude', altitude.toString()) })
            }, (altitude: number) => altitude.toString())
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            Text('星等不超过').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 6 })
            ForEach([4, 6, 8, 10], (magnitude: number) => {
              Text(magnitude.toString()).fontSize(this.fs(12))
                .fontColor(this.wutStore.wutMaxMagnitude === magnitude ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: 9, bottom: 9 }).margin({ right: 6, bottom: 6 })
                .backgroundColor(this.wutStore.wutMaxMagnitude === magnitude ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .id('astro-filter-magnitude-' + magnitude.toString())
                .onClick(() => { this.host.selectAstroFilter('magnitude', magnitude.toString()) })
            }, (magnitude: number) => magnitude.toString())
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            Text('方向').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 6 })
            ForEach(['all', 'north', 'east', 'south', 'west'], (direction: string) => {
              Text(wutDirectionLabel(direction)).fontSize(this.fs(12)).fontColor(this.wutStore.wutDirection === direction ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: 9, bottom: 9 }).margin({ right: 6, bottom: 6 })
                .backgroundColor(this.wutStore.wutDirection === direction ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .id('astro-filter-direction-' + direction)
                .onClick(() => { this.host.selectAstroFilter('direction', direction) })
            }, (direction: string) => direction)
          }.width('100%')
          Row({ space: 8 }) {
            Text('限制角大小').fontSize(this.fs(12)).fontColor(this.c.sub).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.wutStore.wutLimitAngularSize }).width(44).height(28)
              .enabled(this.wutStore.wutAngularSizeAvailable)
              .onChange((value: boolean) => { this.wutStore.wutLimitAngularSize = value; this.host.loadWutTargets() })
          }.width('100%')
          if (this.wutStore.wutLimitAngularSize && this.wutStore.wutAngularSizeAvailable) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(['10角分–1度', '1度–10度'], (label: string, index: number) => {
                Text(label).fontSize(this.fs(12)).fontColor((index === 0 ? this.wutStore.wutMinAngularSizeArcmin === 10 : this.wutStore.wutMinAngularSizeArcmin === 60) ? this.c.onAccent : this.c.sub)
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 }).margin({ right: 6, bottom: 6 })
                  .backgroundColor((index === 0 ? this.wutStore.wutMinAngularSizeArcmin === 10 : this.wutStore.wutMinAngularSizeArcmin === 60) ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.wutStore.wutMinAngularSizeArcmin = index === 0 ? 10 : 60; this.wutStore.wutMaxAngularSizeArcmin = index === 0 ? 60 : 600; this.host.loadWutTargets() })
              }, (label: string) => label)
            }.width('100%')
          }
        }.width('100%').padding(12).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ top: 8, bottom: 12 })
        if (this.wutStore.wutLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text(this.wutStore.wutProgress.length > 0 ? this.wutStore.wutProgress : '正在筛选可观测目标…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8, top: 5, bottom: 7 })
        }
        if (this.wutStore.wutHint.length > 0) {
          Text(this.wutStore.wutHint).fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 8 })
        } else {
          Text('筛选结果 ' + this.wutStore.wutTargets.length.toString() + ' 个 · ' + this.host.fmtClock(this.wutStore.wutObservationTime))
            .fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').margin({ bottom: 8 })
        }
        Text(I18n.t('wut_card_action_hint')).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').margin({ bottom: 8 })
        ForEach(this.wutStore.wutTargets, (target: WutTarget, index: number) => {
          WutTargetCard({
            target: target,
            titleOf: (item: WutTarget) => this.host.wutTargetTitle(item), subtitleOf: (item: WutTarget) => this.host.wutTargetSubtitle(item),
            typeOf: (type: string) => zhType(type), numberText: (value: number | undefined, digits: number, unit: string) => this.host.fmtNum(value, digits, unit),
            clockText: (value: string | undefined) => this.host.fmtClock(value), onJump: (item: WutTarget) => { this.host.jumpToWutTarget(item) }
          })
        }, (target: WutTarget, index: number) => (target.englishName ?? index.toString()))
        Text('行星（点击跳到中天时刻）').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ top: 8, bottom: 2 })
        ForEach(this.store.tonightAstro!.planets ?? [], (p: TonightPlanet) => {
          Column({ space: 1 }) {
            Row() {
              Text(p.name ?? '').fontSize(this.fs(11)).fontColor(this.c.text).layoutWeight(1)
              Text((p.visible === true ? '现在可见' : '在地平线下')).fontSize(this.fs(10))
                .fontColor((p.visible === true) ? this.c.accent : this.c.sub).width(64)
              Text((p.magnitude ?? 0).toFixed(1) + ' 等').fontSize(this.fs(10)).fontColor(this.c.sub).width(52)
            }.width('100%').padding({ left: 8, right: 8 })
            Text('升 ' + this.host.fmtClock(p.rise)
              + '  中天 ' + this.host.fmtClock(p.transit)
              + '  落 ' + this.host.fmtClock(p.set))
              .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 12 })
          }.width('100%').padding({ top: 4, bottom: 4 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 2 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { if (p.transitJd !== undefined) this.host.jumpToJdSmooth(Number(p.transitJd), (p.name ?? '行星') + '中天') })
        }, (p: TonightPlanet, index: number) => index.toString())
        if ((this.store.tonightAstro!.meteorShowers ?? []).length > 0) {
          Text('活跃流星雨（点击跳到最佳观测时刻）').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ top: 8, bottom: 2 })
          ForEach(this.store.tonightAstro!.meteorShowers ?? [], (s: TonightShower) => {
            Row() {
              Text(s.name ?? '').fontSize(this.fs(12)).fontColor(this.c.text).layoutWeight(1)
              Text('每小时约 ' + String(s.zhr ?? '?') + ' 颗').fontSize(this.fs(10)).fontColor(this.c.sub).textAlign(TextAlign.End)
            }.width('100%').constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 3 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { if (s.primeJd !== undefined) this.host.jumpToJdSmooth(Number(s.primeJd), s.name ?? '流星雨') })
          }, (s: TonightShower, index: number) => index.toString())
        }
      }
      ContinuationSection({
        hint: this.sessionToolStore.sessionHint,
        json: this.sessionToolStore.sessionJson,
        onExport: () => { this.host.sessionExport() },
        onApply: () => { this.host.sessionApply() },
        onHandoff: () => { this.host.sessionHandoff() }
      })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
