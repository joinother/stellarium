// 行星位置工具页：地平位置 / 日心黄道 / 目录天体三模式。
// 从 AstroPanel 抽出的 feature 组件；只依赖 AstroStore 与窄接口 AstroPlanetPositionsHost。

import { Theme } from '@kit.ArkUI'
import { PlanetPosition, HeliocentricPosition, CelestialPosition } from '../../../pages/StellariumTypes'
import { CELESTIAL_POSITION_CATEGORIES, CelestialPositionCategory } from '../../../pages/MainWindowModels'
import { I18n } from '../../../pages/I18n'
import { AstroStore } from '../../../state/AstroStore'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../../state/StellariumTheme'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../../../common/ui/UiTokens'
import { uiControlHeight, uiFontSize } from '../../../common/ui/UiTypography'
import { InfoTipButton } from '../../../common/ui/InfoTipButton'
import { SolarSystemOrreryView } from '../SolarSystemOrreryView'
import { hecDistanceLabel } from '../../../common/derive/astro'
import { planetZh } from '../../../common/derive/labels'

export interface AstroPlanetPositionsHost {
  loadPlanetPositions: () => void
  loadHeliocentricPositions: () => void
  loadCelestialPositions: () => void
  fmtDateTime: (s: string | undefined) => string
  fmtClock: (s: string | undefined) => string
  hecTitle: (position: HeliocentricPosition) => string
  searchObject: (name: string) => void
  celestialPositionTitle: (position: CelestialPosition) => string
  celestialPositionSubtitle: (position: CelestialPosition) => string
}

function noopAstroPlanetPositionsHost(): AstroPlanetPositionsHost {
  return {
    loadPlanetPositions: () => {},
    loadHeliocentricPositions: () => {},
    loadCelestialPositions: () => {},
    fmtDateTime: () => '',
    fmtClock: () => '',
    hecTitle: () => '',
    searchObject: () => {},
    celestialPositionTitle: () => '',
    celestialPositionSubtitle: () => ''
  }
}

@Component
export struct AstroPlanetPositions {
  @ObjectLink store: AstroStore
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @StorageProp('stellariumUiFontScale') uiFontScale: number = 1.0
  @StorageProp('stellariumControlScale') controlScale: number = 1.0
  @State private c: ThemeSlots = DEFAULT_SLOTS
  host: AstroPlanetPositionsHost = noopAstroPlanetPositionsHost()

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
      Text(I18n.t('i0125')).fontSize(this.fs(13)).fontColor(this.c.text).width('100%').margin({ top: 4, bottom: 8 })
      Row({ space: 4 }) {
        ForEach(['地平位置', '日心黄道', '目录天体'], (mode: string, index: number) => {
          Text(mode).fontSize(this.fs(10))
            .fontColor(this.store.positionMode === index ? this.c.onAccent : this.c.sub)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(this.store.positionMode === index ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.store.positionMode !== index) {
                this.store.positionMode = index
                if (index === 0) this.host.loadPlanetPositions()
                else if (index === 1) this.host.loadHeliocentricPositions()
                else this.host.loadCelestialPositions()
              }
            })
        }, (mode: string) => mode)
      }.width('100%').padding({ left: 2, right: 2 }).margin({ bottom: 6 })
      if (this.store.positionMode === 0) {
        Button(I18n.t('i0241')).fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.host.loadPlanetPositions() })
        Column({ space: 1 }) {
          Row() {
            Text(I18n.t('s0374')).fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1)
            Text(I18n.t('s0375')).fontSize(this.fs(10)).fontColor(this.c.sub).width(58).textAlign(TextAlign.End)
            Text(I18n.t('s0376')).fontSize(this.fs(10)).fontColor(this.c.sub).width(58).textAlign(TextAlign.End)
            Text(I18n.t('s0377')).fontSize(this.fs(10)).fontColor(this.c.sub).width(44).textAlign(TextAlign.End)
          }.width('100%')
          Text('赤经/赤纬（当日） · 距离 · 视直径 · 中天').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%')
        }.width('100%').padding({ left: 8, right: 8 }).margin({ top: 4, bottom: 2 })
        if (this.store.planetPositionsLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text('正在计算行星位置…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
        } else if (this.store.planetPositionsError.length > 0) {
          Text(this.store.planetPositionsError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
        } else if (this.store.planetPositions.length === 0) {
          Text('当前没有可显示的行星位置。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
        }
        Column({ space: 4 }) {
          ForEach(this.store.planetPositions, (p: PlanetPosition) => {
            Column({ space: 2 }) {
              Row() {
                Text(planetZh(p.name)).fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1)
                Text(p.altitude.toFixed(1) + '°').fontSize(this.fs(11)).fontColor(this.c.sub).width(58).textAlign(TextAlign.End)
                Text(p.azimuth.toFixed(1) + '°').fontSize(this.fs(11)).fontColor(this.c.sub).width(58).textAlign(TextAlign.End)
                Text(p.magnitude.toFixed(1)).fontSize(this.fs(11)).fontColor(this.c.sub).width(44).textAlign(TextAlign.End)
              }.width('100%')
              Text((p.rightAscension ?? '--') + ' / ' + (p.declination ?? '--')
                + ' · ' + (p.distanceAU !== undefined ? p.distanceAU.toFixed(3) + ' AU' : '--')
                + ' · 中天 ' + (p.transit !== undefined ? this.host.fmtDateTime(p.transit) : '--'))
                .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .constraintSize({ minHeight: this.ch(46) })
            .width('100%').padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.searchObject(p.englishName ?? p.name) })
          }, (p: PlanetPosition, index: number) => p.name)
        }.width('100%').margin({ top: 4, bottom: 8 })
      } else if (this.store.positionMode === 1) {
        Row({ space: 6 }) {
          Row({ space: 2 }) {
            Text('已选小天体').fontSize(this.fs(11)).fontColor(this.c.text)
            InfoTipButton({
              title: '日心黄道',
              tip: '以太阳为中心显示实时日心位置；每条细椭圆对应一颗行星的轨道，可开启下方开关叠加当前选中的小天体或彗星。'
            })
          }.layoutWeight(1).alignItems(VerticalAlign.Center)
          Toggle({ type: ToggleType.Switch, isOn: this.store.hecIncludeSelectedMinor })
            .width(38).height(22).selectedColor(this.c.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onChange((value: boolean) => { this.store.hecIncludeSelectedMinor = value; this.host.loadHeliocentricPositions() })
        }.width('100%').height(34).padding({ left: 4, right: 4 })
        Row({ space: 8 }) {
          Text('显示明亮彗星').fontSize(this.fs(10)).fontColor(this.c.text).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.store.hecIncludeBrightComets })
            .width(38).height(22)
            .onChange((value: boolean) => { this.store.hecIncludeBrightComets = value; this.host.loadHeliocentricPositions() })
        }.width('100%').height(30).padding({ left: 4, right: 4 })
        if (this.store.hecIncludeBrightComets) {
          Row({ space: 4 }) {
            Text('彗星星等上限').fontSize(this.fs(10)).fontColor(this.c.sub).width(76)
            ForEach([6, 9, 12], (limit: number) => {
              Text(limit.toString()).fontSize(this.fs(10))
                .fontColor(this.store.hecCometMagnitudeLimit === limit ? this.c.onAccent : this.c.sub)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .backgroundColor(this.store.hecCometMagnitudeLimit === limit ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { this.store.hecCometMagnitudeLimit = limit; this.host.loadHeliocentricPositions() })
            }, (limit: number) => limit.toString())
          }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 5 })
        }
        Row({ space: 8 }) {
          Button('刷新坐标').fontSize(this.fs(11)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_PILL).constraintSize({ minHeight: this.ch(30) }).padding({ left: 10, right: 10 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.loadHeliocentricPositions() })
          Text(this.store.hecTime.length > 0 ? this.host.fmtDateTime(this.store.hecTime) : '正在计算…').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1)
        }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 5 })
        if (this.store.hecPositionsLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text('正在计算日心黄道位置…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 4, bottom: 6 })
        } else if (this.store.hecPositionsError.length > 0) {
          Text(this.store.hecPositionsError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 4, bottom: 6 })
        } else if (this.store.hecPositions.length === 0) {
          Text('当前没有可显示的日心位置。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 4, bottom: 6 })
        }
        SolarSystemOrreryView({
          positions: this.store.hecPositions,
          timeLabel: this.store.hecTime.length > 0 ? this.host.fmtDateTime(this.store.hecTime) : '',
          nightMode: String(this.c.accent) === '#F00000',
          onFocusPlanet: (englishName: string): void => { this.host.searchObject(englishName) }
        })
        Row() {
          Text('天体').fontSize(this.fs(10)).fontColor(this.c.sub).width(70)
          Text('黄纬').fontSize(this.fs(10)).fontColor(this.c.sub).width(47)
          Text('黄经').fontSize(this.fs(10)).fontColor(this.c.sub).width(47)
          Text('距日').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1)
        }.height(20).width('100%').padding({ left: 8, right: 8 })
        Column({ space: 3 }) {
          ForEach(this.store.hecPositions, (position: HeliocentricPosition) => {
            Row() {
              Text(this.host.hecTitle(position)).fontSize(this.fs(11)).fontColor(this.c.text).width(74).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(position.latitude.toFixed(1) + '°').fontSize(this.fs(10)).fontColor(this.c.sub).width(50)
              Text(position.longitude.toFixed(1) + '°').fontSize(this.fs(10)).fontColor(this.c.sub).width(50)
              Text(hecDistanceLabel(position) + ' AU').fontSize(this.fs(10)).fontColor(this.c.sub).layoutWeight(1).textAlign(TextAlign.End).maxLines(1)
            }
            .constraintSize({ minHeight: this.ch(32) }).width('100%').padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.searchObject(position.englishName) })
          }, (position: HeliocentricPosition) => position.englishName)
        }.width('100%').margin({ bottom: 8 })
      } else {
        Row({ space: 6 }) {
          Text('地平以上目录天体').fontSize(this.fs(11)).fontColor(this.c.sub)
          InfoTipButton({
            title: '天体位置表',
            tip: '列出当前地平线以上、满足星等条件的目录天体；按高度由高到低排列，点击任意项可定位星图。'
          })
        }.width('100%').padding({ left: 2 }).margin({ bottom: 4 }).alignItems(VerticalAlign.Center)
        Scroll() {
          Row({ space: 4 }) {
            ForEach(CELESTIAL_POSITION_CATEGORIES, (category: CelestialPositionCategory) => {
              Text(category.label).fontSize(this.fs(10))
                .fontColor(this.store.celestialPositionCategory === category.id ? this.c.onAccent : this.c.sub)
                .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                .backgroundColor(this.store.celestialPositionCategory === category.id ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
                .borderRadius(UI_RADIUS_CONTROL)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => { this.store.celestialPositionCategory = category.id; this.host.loadCelestialPositions() })
            }, (category: CelestialPositionCategory) => category.id)
          }.padding({ left: 2, right: 2 })
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).margin({ bottom: 5 })
        Row({ space: 4 }) {
          Text('星等上限').fontSize(this.fs(10)).fontColor(this.c.sub).width(56)
          ForEach([3, 6, 9, 12], (magnitude: number) => {
            Text(magnitude.toString()).fontSize(this.fs(10))
              .fontColor(this.store.celestialPositionMagnitude === magnitude ? this.c.onAccent : this.c.sub)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.store.celestialPositionMagnitude === magnitude ? this.c.accent : this.c.bg).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
              .borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.store.celestialPositionMagnitude = magnitude; this.host.loadCelestialPositions() })
          }, (magnitude: number) => magnitude.toString())
        }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 4 })
        Row({ space: 8 }) {
          Text('使用地平坐标').fontSize(this.fs(10)).fontColor(this.c.text).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.store.celestialPositionHorizontal })
            .width(38).height(22)
            .onChange((value: boolean) => { this.store.celestialPositionHorizontal = value; this.host.loadCelestialPositions() })
          Button('刷新').fontSize(this.fs(10)).fontColor(this.c.text).backgroundColor(this.c.bg)
            .borderRadius(UI_RADIUS_CONTROL).constraintSize({ minHeight: this.ch(34) }).padding({ left: 9, right: 9 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { this.host.loadCelestialPositions() })
        }.width('100%').padding({ left: 4, right: 4 }).margin({ bottom: 5 })
        Text(this.store.celestialPositionTime.length > 0 ? this.host.fmtDateTime(this.store.celestialPositionTime) : '正在计算…').fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').padding({ left: 4 }).margin({ bottom: 4 })
        if (this.store.celestialPositionsLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.c.accent)
            Text('正在计算目录天体位置…').fontSize(this.fs(11)).fontColor(this.c.sub)
          }.width('100%').padding({ left: 8 }).margin({ top: 8, bottom: 6 })
        } else if (this.store.celestialPositionsError.length > 0) {
          Text(this.store.celestialPositionsError).fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
        } else if (this.store.celestialPositions.length === 0) {
          Text('当前筛选条件下没有地平线以上的天体。').fontSize(this.fs(11)).fontColor(this.c.sub).width('100%').padding({ left: 8 }).margin({ top: 8 })
        } else {
          Column({ space: 4 }) {
            ForEach(this.store.celestialPositions, (position: CelestialPosition) => {
              Column({ space: 2 }) {
                Row() {
                  Text(this.host.celestialPositionTitle(position)).fontSize(this.fs(12)).fontWeight(FontWeight.Medium).fontColor(this.c.text).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text('星等 ' + position.magnitude.toFixed(1)).fontSize(this.fs(10)).fontColor(this.c.sub).textAlign(TextAlign.End)
                }.width('100%')
                if (this.host.celestialPositionSubtitle(position).length > 0) {
                  Text(this.host.celestialPositionSubtitle(position)).fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                Text((this.store.celestialPositionHorizontal ? '方位 ' : '赤经 ') + position.firstCoordinate + '   ' + (this.store.celestialPositionHorizontal ? '高度 ' : '赤纬 ') + position.secondCoordinate)
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2)
                Text('地平高度 ' + position.altitude.toFixed(1) + '°   距日 ' + (position.elongation ?? 0).toFixed(1) + '°')
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(1)
                Text('视直径 ' + (position.angularSizeArcmin !== undefined ? position.angularSizeArcmin.toFixed(2) + '′' : '--')
                  + (position.distanceAU !== undefined ? '   距离 ' + position.distanceAU.toFixed(3) + ' AU' : '')
                  + (position.transit !== undefined ? '   中天 ' + this.host.fmtClock(position.transit) : ''))
                  .fontSize(this.fs(10)).fontColor(this.c.sub).width('100%').maxLines(2)
              }
              .width('100%').padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { this.host.searchObject(position.englishName) })
            }, (position: CelestialPosition) => position.englishName + position.catalogId)
          }.width('100%').margin({ bottom: 8 })
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
