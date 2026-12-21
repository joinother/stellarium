import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { I18n } from '../../pages/I18n'
import { OFFLINE_APPGALLERY_BUILD } from '../../pages/MainWindowModels'
import { LocSearchItem } from '../../pages/StellariumTypes'
import { AtmosphereStore } from '../../state/AtmosphereStore'
import { LayerStore } from '../../state/LayerStore'
import { LayerViewStore } from '../../state/LayerViewStore'
import { LocationStore } from '../../state/LocationStore'
import { LocationPickerStore } from '../../state/LocationPickerStore'
import { SessionToolStore } from '../../state/SessionToolStore'
import { StargazingIndexCard } from '../layers/StargazingIndexCard'
import { UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'
import { CityChipsRow } from '../location/CityChipsRow'
import { LocationPickerPanel } from '../location/LocationPickerPanel'
import { PlaceEnvironmentSection } from '../location/PlaceEnvironmentSection'
import { ObserverPlanetSection, TonightEventsSection } from '../astro/SessionToolSections'

// 位置面板，对应 `activePanel === 'place'`：当前观测点卡 + 观测星球 + 位置选择器 +
// 已保存/最近位置 +（非 appgallery 构建下的）今晚天象。指星笔、手表陀螺仪与
// 会话延续分别位于「更多功能 → 开发与诊断」和天文面板「今晚」标签页。
//
// 三个 store 走 @ObjectLink，文本与颜色走 @Prop，native 桥/定时器/快捷键动作回调注入宿主。
@Component
export struct PlacePanel {
  @ObjectLink locationPickerStore: LocationPickerStore
  @ObjectLink locationStore: LocationStore
  @ObjectLink sessionToolStore: SessionToolStore
  @ObjectLink atmosphereStore: AtmosphereStore
  @ObjectLink layerStore: LayerStore
  @ObjectLink layerViewStore: LayerViewStore
  @Prop locationText: string
  @Prop coordinateText: string
  @Prop altitudeText: string
  @Prop expandedLayout: boolean
  // 地图几何由 LocationPickerPanel 自算，这里只传它依赖的布局态
  @Prop skyWidth: number
  @Prop fixedObserverPoint: boolean = false
  // Privacy/foreground gate for the online terrain preview. The card still
  // falls back to the offline overview when this is false or the network is down.
  @Prop previewMapAllowed: boolean = false
  // True while the full-screen map is open; the mini-map is unmounted.
  @Prop mapSuspended: boolean = false
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private fixedMapFailed: boolean = false
  planetLabel: (en: string) => string = (en: string) => en
  onOpenFullMap: () => void = () => {}
  contextOf: (item: LocSearchItem) => string = () => ''
  onSearchLocations: (query: string) => void = () => {}
  onPickSearchItem: (item: LocSearchItem) => void = () => {}
  onApply: () => void = () => {}
  onInputFocus: () => void = () => {}
  onInputBlur: () => void = () => {}
  onSelectContinent: (c: string) => void = () => {}
  onSelectCountry: (c: string) => void = () => {}
  onSelectRegion: (r: string) => void = () => {}
  onSelectCity: (c: string) => void = () => {}
  onGpsAutoFollowChange: (enabled: boolean) => void = () => {}
  onSaveCurrent: () => void = () => {}
  onApplyLocation: (name: string, lat: number, lon: number, alt: number, planet: string) => void = () => {}
  onDeleteLocation: (key: string) => void = () => {}
  // 星象仪 → 地图：分享标直接打开仿系统大弹窗（规划路线 / 查看地点）。
  onShareCurrent: () => void = () => {}
  onShareLocation: (name: string, lat: number, lon: number) => void = () => {}
  onSelectPlanet: (name: string) => void = () => {}
  onApplyEnvironment: (pressure: number, temperature: number) => void = () => {}
  onSetSkyDisplay: (setting: string, value: boolean | number) => void = () => {}
  onMatchRealisticSky: (bortle: number) => void = () => {}
  onRestoreRealisticMatch: () => void = () => {}
  onOpenNightWindow: () => void = () => {}
  onRefreshOnlineScore: () => void = () => {}
  // 进入位置面板时从引擎回读已持久化的大气参数，避免显示 store 默认值。
  onLoadAtmosphere: () => void = () => {}
  onRefreshTonight: () => void = () => {}
  onJump: (jd: number, lock: string, title: string) => void = () => {}

  onWillApplyTheme(theme: Theme): void { this.c = slotsFromTheme(theme) }

  aboutToAppear(): void {
    this.onLoadAtmosphere()
    // The location panel always opens on the map tab; a search/region tab
    // selected during the previous visit must not become the new default.
    if (this.locationPickerStore.locationPickMode !== 'map') {
      this.locationPickerStore.locationPickMode = 'map'
    }
  }

  // Fixed observer points ("Earth Observer" etc.) keep the overview image
  // (`obs_earth.jpg`, `obs_mars.jpg`, ...) but disable every picking
  // interaction: the preview is inert and the full-screen entry is not mounted.
  @Builder
  fixedObserverPreview() {
    Stack() {
      if (this.sessionToolStore.observerPlanetMapTexture().length > 0) {
        Image($rawfile('stellarium/textures/' + this.sessionToolStore.observerPlanetMapTexture()))
          .width('100%').height('100%').objectFit(ImageFit.Fill)
          .sourceSize({ width: 1240, height: 620 })
          .onError(() => { this.fixedMapFailed = true })
          .onComplete(() => { this.fixedMapFailed = false })
      }
      if (this.sessionToolStore.observerPlanetMapTexture().length === 0 || this.fixedMapFailed) {
        Text(I18n.t('m_planet_map_unavailable')).fontSize(12).fontColor(this.c.sub)
          .width('76%').textAlign(TextAlign.Center)
      }
      Row()
        .width('100%').height('100%')
        .backgroundColor(this.c.nightMask)
        .hitTestBehavior(HitTestMode.None)
      Text(I18n.t('map_fixed_overview_badge')).fontSize(10).fontColor(this.c.text)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .backgroundColor(this.c.panelGlassStrong)
        .borderRadius(UI_RADIUS_PILL)
        .position({ x: 8, y: 8 })
    }
      .width('100%')
      .aspectRatio(2.0)
      .alignSelf(ItemAlign.Center)
      .clip(true)
      .backgroundColor(this.c.mediaCard)
      .borderRadius(UI_RADIUS_CONTROL)
      .margin({ top: 6 })
      .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column() {
      // Two label/value rows: the old three-row layout with altitude folded
      // into the coordinate line. GPS lives in the panel title bar.
      Row() {
        Text(I18n.t('i0014')).fontSize(12).fontColor(this.c.sub).width(72)
        Text(this.locationText).fontSize(14).fontColor(this.c.text).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.height(28).width('100%').padding({ left: 10, right: 10 })
      Row() {
        Text(I18n.t('i0015')).fontSize(12).fontColor(this.c.sub).width(72)
        Text(this.coordinateText + (this.altitudeText.length > 0 ? ' · ' + this.altitudeText : ''))
          .fontSize(14).fontColor(this.c.text).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        // 外星球坐标无法用外部地图打开，只有地球观测点显示入口。
        if (this.sessionToolStore.observerPlanet === 'Earth') {
          Button() {
            // 600 字重让系统线形图标与 Dock/面板里的实心 SVG 图标粗细一致。
            SymbolGlyph($r('sys.symbol.share')).fontSize(17).fontWeight(600).fontColor([this.c.sub])
          }
            .width(28).height(28).padding(0)
            .backgroundColor(Color.Transparent)
            .borderRadius(UI_RADIUS_CONTROL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .id('loc-open-map-current')
            .accessibilityText(I18n.t('loc_map_actions'))
            .onClick(() => { this.onShareCurrent() })
        }
      }.height(28).width('100%').padding({ left: 10, right: 4 })
      ObserverPlanetSection({ store: this.sessionToolStore, planetLabel: (en: string) => this.planetLabel(en), onSelectPlanet: (name: string) => { this.onSelectPlanet(name) } })
      if (this.fixedObserverPoint) {
        this.fixedObserverPreview()
        Text(I18n.t('map_fixed_overview_point')).fontSize(11).fontColor(this.c.sub)
          .width('100%').padding({ left: 10, right: 10, top: 6, bottom: 6 })
      } else {
      LocationPickerPanel({
        pickerStore: this.locationPickerStore,
        locationStore: this.locationStore,
        observerPlanet: this.sessionToolStore.observerPlanet,
        mapTexture: this.sessionToolStore.observerPlanetMapTexture(),
        onlineAllowed: this.previewMapAllowed,
        mapSuspended: this.mapSuspended,
        expandedLayout: this.expandedLayout,
        skyWidth: this.skyWidth,
        onSearchLocations: (query: string) => { this.onSearchLocations(query) },
        onInputFocus: () => { this.onInputFocus() },
        onInputBlur: () => { this.onInputBlur() },
        contextOf: (item: LocSearchItem) => this.contextOf(item),
        onPickSearchItem: (item: LocSearchItem) => { this.onPickSearchItem(item) },
        onApply: () => { this.onApply() },
        onSelectContinent: (c: string) => { this.onSelectContinent(c) },
        onSelectCountry: (c: string) => { this.onSelectCountry(c) },
        onSelectRegion: (r: string) => { this.onSelectRegion(r) },
        onSelectCity: (c: string) => { this.onSelectCity(c) },
        onOpenFullMap: () => { this.onOpenFullMap() },
        onGpsAutoFollowChange: (enabled: boolean) => { this.onGpsAutoFollowChange(enabled) }
      })

      // Earth-only: clear-sky / stargazing index card between the location picker
      // and the observing environment section (same component as Layers → Sky).
      if (this.sessionToolStore.observerPlanet === 'Earth') {
        StargazingIndexCard({
          layerStore: this.layerStore,
          layerViewStore: this.layerViewStore,
          onEarth: true,
          compact: false,
          onApplyEstimatedBortle: (bortle: number) => {
            this.onSetSkyDisplay('bortleScale', bortle)
          },
          onMatchRealisticSky: (bortle: number) => { this.onMatchRealisticSky(bortle) },
          onRestoreRealisticMatch: () => { this.onRestoreRealisticMatch() },
          onOpenNightWindow: () => { this.onOpenNightWindow() },
          onRefreshOnlineScore: () => { this.onRefreshOnlineScore() }
        })
      }

      // Earth-only: station pressure / reference temperature derived from the
      // staged altitude, or a direct barometer reading.
      if (this.sessionToolStore.observerPlanet === 'Earth') {
        PlaceEnvironmentSection({
          altitude: this.locationPickerStore.locationPickerAltitude,
          currentPressure: this.atmosphereStore.atmoPressure,
          currentTemperature: this.atmosphereStore.atmoTemperature,
          onApply: (pressure: number, temperature: number) => {
            this.onApplyEnvironment(pressure, temperature)
          }
        })
      }

      CityChipsRow({
        store: this.locationStore,
        sessionToolStore: this.sessionToolStore,
        observerPlanet: this.sessionToolStore.observerPlanet,
        onSaveCurrent: () => { this.onSaveCurrent() },
        onApplyLocation: (name: string, lat: number, lon: number, alt: number, planet: string) => { this.onApplyLocation(name, lat, lon, alt, planet) },
        onDeleteLocation: (key: string) => { this.onDeleteLocation(key) },
        onShareLocation: (name: string, lat: number, lon: number) => { this.onShareLocation(name, lat, lon) }
      })
      }
      // Tonight's events stay here; the virtual pointer test and watch gyro
      // simulator moved to More → Development & diagnostics. Session
      // continuation lives in the astro panel's "tonight" tab.
      if (!OFFLINE_APPGALLERY_BUILD) {
        TonightEventsSection({ store: this.sessionToolStore, onRefresh: () => { this.onRefreshTonight() }, onJump: (jd: number, lock: string, title: string) => { this.onJump(jd, lock, title) } })
      }
    }.width('100%')
  }
}
