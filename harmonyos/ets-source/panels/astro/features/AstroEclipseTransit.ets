// 食凌现象工具页：日食 / 月食 / 行星凌日三模式。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroEclipseTransitHost。

import { Theme } from '@kit.ArkUI'
import { EclipseItem, PlanetaryTransitItem } from '../../../pages/StellariumTypes'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { InfoTipButton } from '../../../common/ui/InfoTipButton'
import { uiChipPaddingV, uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'

export interface AstroEclipseTransitHost {
  selectEclipseMode: (mode: number) => void
  reloadEclipses: () => void
  loadPlanetaryTransits: () => void
  eclipseStartOptionLabel: (offsetDays: number) => string
  chooseEclipseStartDate: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtClock: (s: string | undefined) => string
  jumpToJdSmooth: (jd: number, label: string) => void
}

function noopAstroEclipseTransitHost(): AstroEclipseTransitHost {
  return {
    selectEclipseMode: () => {},
    reloadEclipses: () => {},
    loadPlanetaryTransits: () => {},
    eclipseStartOptionLabel: () => '',
    chooseEclipseStartDate: () => {},
    fmtDateTime: () => '',
    fmtClock: () => '',
    jumpToJdSmooth: () => {}
  }
}

@Component
export struct AstroEclipseTransit {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroEclipseTransitHost = noopAstroEclipseTransitHost()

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

  private eclipseRowTitle(e: EclipseItem): string {
    if (e.occulter !== undefined && e.occulter.length > 0) {
      return e.kind === 'solar'
        ? (e.occulter + '日' + (e.type ?? '食'))
        : (e.occulter + '卫' + (e.type ?? '食'))
    }
    return ((e.kind === 'solar') ? '日' : '月') + (e.type ?? '')
  }

  private eclipseModeLabels(): string[] {
    return this.store.isEarthObserver() ? ['日食', '月食', '行星凌日'] : ['遮日/凌日', '卫食', '内行星凌日']
  }

  private eclipseModeTitle(): string {
    const labels = this.eclipseModeLabels()
    const idx = this.store.eclipseMode >= 0 && this.store.eclipseMode < labels.length ? this.store.eclipseMode : 0
    return this.store.isEarthObserver() ? labels[idx] : (this.store.observerPlanetZh + ' · ' + labels[idx])
  }

  private eclipseKindLabel(): string {
    if (this.store.isEarthObserver()) return this.store.eclipseMode === 0 ? '日食' : '月食'
    return this.store.observerPlanetZh + '星食'
  }

  build() {
    Column({ space: 0 }) {
              Row({ space: 6 }) {
                Text(this.eclipseModeTitle())
                  .fontSize(this.fs(14)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
                InfoTipButton({
                  title: '多星体星食与凌日',
                  tip: '在地球计算高精度贝塞尔日食/月食与水金凌日；在月球推算地球食日；在火星、木星、土星等星体推算天然卫星遮日/卫食以及内行星（含地球）凌日。点顶栏星体胶囊可随时切换观测点。'
                })
              }.width('100%').alignItems(VerticalAlign.Center).margin({ top: 4, bottom: 8 })
              Row({ space: 6 }) {
                ForEach(this.eclipseModeLabels(), (label: string, index: number) => {
                  Text(label).fontSize(this.fs(11.5))
                    .fontWeight(this.store.eclipseMode === index ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.store.eclipseMode === index ? this.c.onAccent : this.c.sub)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .constraintSize({ minHeight: this.ch(34) })
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.store.eclipseMode === index ? this.c.accent : Color.Transparent)
                    .animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL - 2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.eclipseMode !== index) this.host.selectEclipseMode(index)
                    })
                }, (label: string, index: number) => this.store.observerPlanet + ':mode:' + index.toString() + ':' + label)
              }.width('100%').padding(3).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 8 })
              if (this.store.eclipseMode !== 2) {
              Row({ space: 6 }) {
                Button(this.store.isEarthObserver() ? ('计算' + this.eclipseKindLabel()) : ('计算' + this.store.observerPlanetZh + '星食'))
                  .fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
                  .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(36) }).padding({ left: 14, right: 14 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { this.host.reloadEclipses() })
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
              Text('预测范围').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
              Row({ space: 6 }) {
                ForEach([12, 36, 60], (months: number) => {
                  Text(months === 12 ? '未来 1 年' : '未来 ' + (months / 12).toString() + ' 年').fontSize(this.fs(11))
                    .fontColor(this.store.eclipseMonths === months ? this.c.onAccent : this.c.sub)
                    .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                    .backgroundColor(this.store.eclipseMonths === months ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (this.store.eclipseMonths !== months) {
                        this.store.eclipseMonths = months
                        this.host.reloadEclipses()
                      }
                    })
                }, (months: number) => months.toString())
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
              Text('开始日期').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
              Scroll() {
                Row({ space: 6 }) {
                  ForEach([0, 1, 7, 30], (offsetDays: number) => {
                    Text(this.host.eclipseStartOptionLabel(offsetDays)).fontSize(this.fs(11))
                      .fontColor(this.store.eclipseStartOffsetDays === offsetDays ? this.c.onAccent : this.c.sub)
                      .padding({ left: 10, right: 10, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.store.eclipseStartOffsetDays === offsetDays ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.eclipseStartOffsetDays !== offsetDays) {
                          this.store.eclipseStartOffsetDays = offsetDays
                          this.host.reloadEclipses()
                        }
                      })
                  }, (offsetDays: number) => offsetDays.toString())
                  Button(this.store.eclipseStartOffsetDays < 0 ? this.host.eclipseStartOptionLabel(-1) : '指定日期').fontSize(this.fs(11))
                    .fontColor(this.store.eclipseStartOffsetDays < 0 ? this.c.onAccent : this.c.sub)
                    .constraintSize({ minHeight: this.ch(34) }).padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .backgroundColor(this.store.eclipseStartOffsetDays < 0 ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.host.chooseEclipseStartDate() })
                }.padding({ left: 2, right: 2 })
              }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).margin({ bottom: 8 })
              Text('食的类型').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
              Row({ space: 5 }) {
                ForEach(['全部', '全食', '环食', '偏食', '半影食'], (label: string, index: number) => {
                  Text(label).fontSize(this.fs(10.5)).fontColor(this.store.eclipseTypeFilter === index ? this.c.onAccent : this.c.sub)
                    .padding({ left: 8, right: 8, top: this.pv(5), bottom: this.pv(5) })
                    .backgroundColor(this.store.eclipseTypeFilter === index ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                    .borderRadius(UI_RADIUS_CONTROL).clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.store.eclipseTypeFilter = index })
                }, (label: string) => label)
              }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
              if (this.store.eclipseLoading) {
                Row({ space: 8 }) {
                  LoadingProgress().width(22).height(22).color(this.c.accent)
                  Text(this.store.eclipseTotal > 0
                    ? '正在推算' + this.eclipseKindLabel() + '… ' + this.store.eclipseProgress.toString() + '/' + this.store.eclipseTotal.toString()
                    : '正在推算' + this.eclipseKindLabel() + '…').fontSize(this.fs(11.5)).fontColor(this.c.sub)
                }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
              } else if (this.store.eclipseError.length > 0) {
                Text(this.store.eclipseError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              } else if (this.store.eclipseNote.length > 0 && this.store.eclipseData.length === 0) {
                Text(this.store.eclipseNote).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding(10).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ top: 6 })
              } else if (this.store.eclipseData.length === 0) {
                Text('点击上方按钮生成' + this.eclipseKindLabel() + '预测（点任意结果可平滑前往食甚时刻）。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              } else if (this.store.filteredEclipses().length === 0) {
                Text('当前筛选条件下没有星食事件。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
              }
              ForEach(this.store.filteredEclipses(), (e: EclipseItem) => {
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(this.eclipseRowTitle(e))
                      .fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.accent).constraintSize({ minWidth: 60 })
                    Text(this.host.fmtDateTime(e.date)).fontSize(this.fs(11.5)).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('食分 ' + (e.magnitude ?? 0).toFixed(2)).fontSize(this.fs(10.5)).fontColor(this.c.sub)
                  }.width('100%')
                  if (e.kind === 'solar' && e.saros !== undefined) {
                    Text('沙罗周期 ' + (e.saros ?? 0).toString() + '   ' + (Math.abs(e.pathWidthKm ?? 0) > 0.1
                      ? '中心路径宽 ' + Math.abs(e.pathWidthKm ?? 0).toFixed(0) + ' 千米' : '非中心食'))
                      .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').maxLines(1)
                  }
                  if (e.durationMin !== undefined && Math.abs(e.durationMin ?? 0) > 0.001 && e.centralLat !== undefined) {
                    Text('中心食持续 ' + Math.abs(e.durationMin ?? 0).toFixed(1) + ' 分钟   中心点 '
                      + (e.centralLat ?? 0).toFixed(1) + '°, ' + (e.centralLng ?? 0).toFixed(1) + '°   路径偏离 ' + (e.gamma ?? 0).toFixed(3))
                      .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                  } else if (e.durationMin !== undefined && Math.abs(e.durationMin ?? 0) > 0.001) {
                    Text('预计持续约 ' + Math.abs(e.durationMin ?? 0).toFixed(1) + ' 分钟')
                      .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                  }
                  if (e.kind === 'lunar') {
                    if (e.saros !== undefined) {
                      Text('沙罗周期 ' + (e.saros ?? 0).toString() + '   路径偏离 ' + (e.gamma ?? 0).toFixed(3)
                        + '   半影 ' + (e.penumbralMagnitude ?? 0).toFixed(2)
                        + '   本影 ' + (e.umbralMagnitude ?? 0).toFixed(2))
                        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').maxLines(1)
                    } else {
                      Text('本影食分 ' + (e.umbralMagnitude ?? 0).toFixed(2) + '   半影食分 ' + (e.penumbralMagnitude ?? 0).toFixed(2))
                        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                    }
                    Text((e.visibility ?? '本地条件未知') + '   目标高度 ' + (e.localMoonAltitude ?? 0).toFixed(1) + '°')
                      .fontSize(this.fs(10.5)).fontColor(this.c.accent).width('100%')
                  }
                  if (e.kind === 'solar' && e.localVisible === true) {
                    Text('本地食甚 ' + this.host.fmtClock(e.localMax) + '   太阳高度 ' + (e.localSunAltitude ?? 0).toFixed(1) + '°')
                      .fontSize(this.fs(10.5)).fontColor(this.c.accent).width('100%')
                    if (e.localFirstContact !== undefined && e.localLastContact !== undefined) {
                      Text((e.localFirstContactLabel ?? '初亏') + ' ' + this.host.fmtClock(e.localFirstContact)
                        + '   ' + (e.localLastContactLabel ?? '复圆') + ' ' + this.host.fmtClock(e.localLastContact))
                        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                    }
                    if (e.localCentralType !== undefined) {
                      Text('本地' + e.localCentralType + '：' + this.host.fmtClock(e.localCentralStart)
                        + ' - ' + this.host.fmtClock(e.localCentralEnd))
                        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                    }
                  } else if (e.kind === 'solar' && e.localVisible === false) {
                    Text('当前地点地平线以下（全球其他经度可见）').fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                  }
                  if (e.note !== undefined && e.note.length > 0) {
                    Text(e.note ?? '').fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                  }
                }.width('100%').padding({ left: 10, right: 10, top: 8, bottom: 8 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 4 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { if (e.jd !== undefined) this.host.jumpToJdSmooth(e.jd, this.eclipseRowTitle(e)) })
              }, (e: EclipseItem, index: number) => (e.jd !== undefined ? e.jd.toFixed(6) : index.toString()) + ':' + (e.occulter ?? ''))
              } else {
                Row({ space: 6 }) {
                  Button('计算' + this.store.observerPlanetZh + '视角凌日').fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
                    .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(36) }).padding({ left: 14, right: 14 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      this.store.planetaryTransitData = []
                      this.store.planetaryTransitError = ''
                      this.store.planetaryTransitNote = ''
                      this.store.planetaryTransitLoaded = false
                      this.host.loadPlanetaryTransits()
                    })
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
                Text('预测范围').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 2 }).margin({ bottom: 4 })
                Row({ space: 6 }) {
                  ForEach([5, 20, 50], (years: number) => {
                    Text('未来 ' + years.toString() + ' 年').fontSize(this.fs(11))
                      .fontColor(this.store.planetaryTransitYears === years ? this.c.onAccent : this.c.sub)
                      .padding({ left: 11, right: 11, top: this.pv(6), bottom: this.pv(6) })
                      .backgroundColor(this.store.planetaryTransitYears === years ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (this.store.planetaryTransitYears !== years) {
                          this.store.planetaryTransitYears = years
                          this.store.planetaryTransitData = []
                          this.store.planetaryTransitError = ''
                          this.store.planetaryTransitNote = ''
                          this.store.planetaryTransitLoaded = false
                          this.host.loadPlanetaryTransits()
                        }
                      })
                  }, (years: number) => years.toString())
                }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 8 })
                if (this.store.planetaryTransitLoading) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(22).height(22).color(this.c.accent)
                    Text('正在推算' + this.store.observerPlanetZh + '视角内行星凌日…').fontSize(this.fs(11.5)).fontColor(this.c.sub)
                  }.width('100%').padding({ left: 8 }).margin({ top: 6, bottom: 6 })
                } else if (!this.store.planetaryTransitLoaded) {
                  Text('点击上方按钮推算内行星凌日（如在火星可推算水星、金星与地球凌日）。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else if (this.store.planetaryTransitError.length > 0) {
                  Text(this.store.planetaryTransitError).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                } else if (this.store.planetaryTransitNote.length > 0 && this.store.planetaryTransitData.length === 0) {
                  Text(this.store.planetaryTransitNote).fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding(10).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ top: 6 })
                } else if (this.store.planetaryTransitData.length === 0) {
                  Text('未来 ' + this.store.planetaryTransitYears.toString() + ' 年内未出现内行星凌日，可扩大至 50 年范围。').fontSize(this.fs(11.5)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 6 })
                }
                ForEach(this.store.planetaryTransitData, (transit: PlanetaryTransitItem) => {
                  Column({ space: 3 }) {
                    Row({ space: 6 }) {
                      Text((transit.planet ?? '行星') + '凌日').fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.accent).constraintSize({ minWidth: 64 })
                      Text(this.host.fmtDateTime(transit.date)).fontSize(this.fs(11.5)).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text('食分 ' + (transit.magnitude ?? 0).toFixed(3)).fontSize(this.fs(10.5)).fontColor(this.c.sub)
                    }.width('100%')
                    Text('C1 ' + this.host.fmtClock(transit.firstContact) + '   食甚 ' + this.host.fmtClock(transit.middle) + '   C4 ' + this.host.fmtClock(transit.lastContact))
                      .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%').maxLines(2)
                    Text('最小距日中心 ' + (transit.minimumSeparation ?? 0).toFixed(3) + '°   全程 ' + (transit.durationMin ?? 0).toFixed(1) + ' 分钟')
                      .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                    if (transit.localVisible === true) {
                      Text('本地可见 ' + (transit.observableDurationMin ?? 0).toFixed(1) + ' 分钟   食甚太阳高度 ' + (transit.sunAltitude ?? 0).toFixed(1) + '°')
                        .fontSize(this.fs(10.5)).fontColor(this.c.accent).width('100%')
                    } else {
                      Text('当前地点不可见（食甚太阳高度 ' + (transit.sunAltitude ?? 0).toFixed(1) + '°）')
                        .fontSize(this.fs(10.5)).fontColor(this.c.sub).width('100%')
                    }
                  }.width('100%').padding({ left: 10, right: 10, top: 8, bottom: 8 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).margin({ bottom: 4 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                  .onClick(() => { if (transit.jd !== undefined) this.host.jumpToJdSmooth(transit.jd, (transit.planet ?? '行星') + '凌日') })
                }, (transit: PlanetaryTransitItem, index: number) => transit.jd !== undefined ? transit.jd.toFixed(6) : index.toString())
              }
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
  }
}
