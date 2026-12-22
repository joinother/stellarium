// 天象工具页：按观测星体视角计算合、冲、大距、方照、留点与近日/远日点。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroPhenomenaHost。

import { Theme } from '@kit.ArkUI'
import { PhenomenonItem } from '../../../pages/StellariumTypes'
import { PHENOMENA_START_OPTIONS, PhenomenaStartOption } from '../../../pages/MainWindowModels'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoTipButton } from '../../../common/ui/InfoTipButton'
import { PhenomenonRelationMark } from '../AstroGuides'
import { phenomenonCaption } from '../../../common/derive/astro'

export interface AstroPhenomenaHost {
  loadPhenomena: () => void
  phenomenaBodyName: (body: string) => string
  fmtDateTime: (s: string | undefined) => string
  fmtNum: (v: number | undefined, digits: number, suffix: string) => string
  jumpToPhenomenon: (item: PhenomenonItem) => void
}

function noopAstroPhenomenaHost(): AstroPhenomenaHost {
  return {
    loadPhenomena: () => {},
    phenomenaBodyName: () => '',
    fmtDateTime: () => '',
    fmtNum: () => '',
    jumpToPhenomenon: () => {}
  }
}

@Component
export struct AstroPhenomena {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroPhenomenaHost = noopAstroPhenomenaHost()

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

  private phenomenaBodyChoices(): string[] {
    const obs = (this.store.observerPlanet || 'Earth').toLowerCase()
    const all: string[] = ['all', 'Sun', 'Moon', 'Mercury', 'Venus', 'Earth', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto']
    return all.filter((b: string) => b === 'all' || b.toLowerCase() !== obs)
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 6 }) {
        Text(this.store.isEarthObserver() ? I18n.t('i0128') : (this.store.observerPlanetZh + '视角 · 天象预报'))
          .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
        InfoTipButton({
          title: '多星体天象预报',
          tip: '自动按当前观测星体视角计算合、冲、大距、方照、留点与近日/远日点；在火星、木星等外行星上可直接计算地球东/西大距与合日。'
        })
      }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 2, bottom: 8 })
      Column({ space: 8 }) {
        Column({ space: 4 }) {
          Text('计算对象').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.phenomenaBodyChoices(), (body: string) => {
                Text(body === 'Earth' ? '地球' : this.host.phenomenaBodyName(body)).fontSize(this.fs(11))
                  .fontColor(this.store.phenomenaPrimary === body ? this.c.onAccent : this.c.sub)
                  .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                  .backgroundColor(this.store.phenomenaPrimary === body ? this.c.accent : this.c.bg)
                  .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                  .borderRadius(UI_RADIUS_CONTROL)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => {
                    this.store.phenomenaPrimary = body
                    if (this.store.phenomenaTarget === body) this.store.phenomenaTarget = 'all'
                  })
              }, (body: string) => this.store.observerPlanet + ':' + body)
            }
          }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        }.width('100%').alignItems(HorizontalAlign.Start)

        if (this.store.phenomenaPrimary !== 'all') {
          Column({ space: 4 }) {
            Text('比较对象').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.phenomenaBodyChoices(), (body: string) => {
                  if (body !== this.store.phenomenaPrimary) {
                    Text(body === 'Earth' ? '地球' : this.host.phenomenaBodyName(body)).fontSize(this.fs(11))
                      .fontColor(this.store.phenomenaTarget === body ? this.c.onAccent : this.c.sub)
                      .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.store.phenomenaTarget === body ? this.c.accent : this.c.bg)
                      .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => { this.store.phenomenaTarget = body })
                  }
                }, (body: string) => this.store.observerPlanet + ':tgt:' + body)
              }
            }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }

        Column({ space: 4 }) {
          Text('起始时段').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(PHENOMENA_START_OPTIONS, (item: PhenomenaStartOption) => {
              Text(item.label).fontSize(this.fs(11))
                .fontColor(this.store.phenomenaStartOffsetMonths === item.value ? this.c.onAccent : this.c.sub)
                .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                .margin({ right: 6, bottom: 4 })
                .backgroundColor(this.store.phenomenaStartOffsetMonths === item.value ? this.c.accent : this.c.bg)
                .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { this.store.phenomenaStartOffsetMonths = item.value })
            }, (item: PhenomenaStartOption) => item.value.toString())
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start)

        Column({ space: 4 }) {
          Text('预测范围').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach([30, 90, 180, 400, 730], (days: number) => {
              Text(days < 365 ? days.toString() + ' 天' : (days / 365).toFixed(1) + ' 年').fontSize(this.fs(11))
                .fontColor(this.store.phenomenaDays === days ? this.c.onAccent : this.c.sub)
                .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                .margin({ right: 6, bottom: 4 })
                .backgroundColor(this.store.phenomenaDays === days ? this.c.accent : this.c.bg)
                .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { this.store.phenomenaDays = days })
            }, (days: number) => days.toString())
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start)

        Column({ space: 4 }) {
          Text('最大角距').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach([1, 4, 10, 20], (degrees: number) => {
              Text(degrees.toString() + '°').fontSize(this.fs(11))
                .fontColor(this.store.phenomenaMaxSeparation === degrees ? this.c.onAccent : this.c.sub)
                .padding({ left: 12, right: 12, top: this.pv(6), bottom: this.pv(6) })
                .margin({ right: 6, bottom: 4 })
                .backgroundColor(this.store.phenomenaMaxSeparation === degrees ? this.c.accent : this.c.bg)
                .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { this.store.phenomenaMaxSeparation = degrees })
            }, (degrees: number) => degrees.toString())
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start)

        Column({ space: 4 }) {
          Text('附加天象').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            Text('冲').fontSize(this.fs(11)).fontColor(this.store.phenomenaIncludeOppositions ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) }).margin({ right: 6, bottom: 4 })
              .backgroundColor(this.store.phenomenaIncludeOppositions ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.store.phenomenaIncludeOppositions = !this.store.phenomenaIncludeOppositions })
            Text('近日点/远日点').fontSize(this.fs(11)).fontColor(this.store.phenomenaIncludePerihelionAphelion ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) }).margin({ right: 6, bottom: 4 })
              .backgroundColor(this.store.phenomenaIncludePerihelionAphelion ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.store.phenomenaIncludePerihelionAphelion = !this.store.phenomenaIncludePerihelionAphelion })
            Text('大距/方照').fontSize(this.fs(11)).fontColor(this.store.phenomenaIncludeElongationsQuadratures ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) }).margin({ right: 6, bottom: 4 })
              .backgroundColor(this.store.phenomenaIncludeElongationsQuadratures ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.store.phenomenaIncludeElongationsQuadratures = !this.store.phenomenaIncludeElongationsQuadratures })
            Text('留点').fontSize(this.fs(11)).fontColor(this.store.phenomenaIncludeStations ? this.c.onAccent : this.c.sub)
              .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) }).margin({ right: 6, bottom: 4 })
              .backgroundColor(this.store.phenomenaIncludeStations ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }).borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.store.phenomenaIncludeStations = !this.store.phenomenaIncludeStations })
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start)

        Button(this.store.phenomenaLoading ? '正在计算…' : '计算天象')
          .fontSize(this.fs(12)).fontWeight(FontWeight.Medium)
          .fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_PILL).width('100%')
          .constraintSize({ minHeight: this.ch(36) })
          .padding({ left: 14, right: 14, top: 6, bottom: 6 })
          .enabled(!this.store.phenomenaLoading)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadPhenomena() })
      }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(10)
        .backgroundColor(this.c.soft)
        .borderRadius(UI_RADIUS_CARD)
        .margin({ bottom: 8 })
      Row({ space: 4 }) {
        Text('天象列表').fontSize(this.fs(11)).fontColor(this.c.sub)
        InfoTipButton({
          title: '天象计算',
          tip: '合相按最大角距筛选，同时涵盖大距、冲日、留等主要行星天象；点任一结果可平滑跳到发生时刻。'
        })
      }.width('100%').padding({ left: 2 }).margin({ bottom: 4 }).alignItems(VerticalAlign.Center)
      if (this.store.phenomenaLoading) {
        Row({ space: 8 }) {
          LoadingProgress().width(22).height(22).color(this.c.accent)
          Text(this.store.phenomenaProgress.length > 0 ? this.store.phenomenaProgress : '正在计算天象…').fontSize(this.fs(12)).fontColor(this.c.sub)
        }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
      } else if (this.store.phenomenaHint.length > 0) {
        Text(this.store.phenomenaHint).fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      } else if (this.store.phenomenaData.length === 0) {
        Text('尚未计算天象。').fontSize(this.fs(12)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
      }
      ForEach(this.store.phenomenaData, (p: PhenomenonItem) => {
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            PhenomenonRelationMark({ type: p.type ?? '' })
          }.width(52).height(44).backgroundColor(this.c.bg).border({ width: 1, color: this.c.border }).borderRadius(UI_RADIUS_CONTROL)
          Column({ space: 3 }) {
            Text(phenomenonCaption(p.type ?? '')).fontSize(this.fs(10)).fontColor(this.c.sub).fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text((p.bodyA ?? '天体') + ' 与 ' + (p.bodyB ?? '太阳'))
              .fontSize(this.fs(12)).fontColor(this.c.text).fontWeight(FontWeight.Medium).width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.host.fmtDateTime(p.date)).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Column({ space: 3 }) {
            Text(p.metricLabel ?? '角距').fontSize(this.fs(10)).fontColor(this.c.sub).textAlign(TextAlign.End).maxLines(1)
            Text(this.host.fmtNum(p.separation, 2, p.metricUnit ?? '°')).fontSize(this.fs(11)).fontColor(this.c.text).fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.End).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.constraintSize({ minWidth: 68, maxWidth: 108 }).alignItems(HorizontalAlign.End)
        }.width('100%').constraintSize({ minHeight: this.ch(62) }).padding({ left: 8, right: 8, top: 7, bottom: 7 })
          .backgroundColor(this.c.bg).border({ width: 1, color: this.c.border }).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 5 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.host.jumpToPhenomenon(p) })
      }, (p: PhenomenonItem, index: number) => index.toString())
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
