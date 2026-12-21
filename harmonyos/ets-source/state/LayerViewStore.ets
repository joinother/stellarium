import { StellariumBridgeResponse, LandscapeItem, DsoFlags } from '../pages/StellariumTypes'
import { CommandPort } from '../bridge/CommandPort'
import { AstroColors } from './StellariumTheme'

// 「图层」面板（activePanel === 'layers'）六个视图标签页的数值/展开态设置簇。
//
// 持有天空显示、行星轨道、行星轨迹、视场标记尺寸与地景列表等字段，以及图层面板独占的
// orbitSettingsExpanded / trailSettingsExpanded，被图层面板的 viewXxxTab 组件以 @ObjectLink 观察。
// 本域加载器（loadLandscapeList / loadOrbitDisplaySettings / loadTrailDisplaySettings）自持
// CommandPort 与请求序号，无 hooks；开关布尔值归 LayerStore。
//
// 只放数据，不 import UI / NAPI（仅额外 import 纯类型 StellariumBridgeResponse /
// LandscapeItem 与纯接口 CommandPort，均不触碰 libentry.so / @ohos.*）。
//
// —— 桥注入 ——
// 宿主在 aboutToAppear 用同一个 HostCommandPort 实例 attachPort(port, onChanged) 注入。
// 消费方均为 @ObjectLink，字段赋值即刷新，本域无 publish* 发布点，故宿主注入的 onChanged
// 目前为等价空实现，notifyChanged() 为无副作用调用。
@Observed
export class LayerViewStore {
  // —— 天空与恒星显示 ——
  starMagLimit: number = 21.0
  // 星等上限随已加载星表调整（最低支持到 21 等），启动时由 StartupBridge 回读。
  starMagLimitMax: number = 21.0
  bortleScale: number = 3
  // 「匹配肉眼星等」前快照（会话内临时状态，不落盘）：恢复时 Bortle 与现实星等一起还原。
  // stargazingPreMatchBortle < 1 表示无快照；stargazingMatchedBortle 记录本次匹配应用的 Bortle。
  stargazingPreMatchBortle: number = -1
  stargazingPreMatchRealistic: boolean = true
  stargazingMatchedBortle: number = -1
  // 离线观星条件快照（由 getState 随地点/时间刷新同步，零额外轮询）。
  sunAltitudeDeg: number = -30
  moonAltitudeDeg: number = -30
  moonIlluminationPct: number = 0
  estimatedBortle: number = 4
  estimatedBortleCity: string = ''
  // NASA VIIRS 全球离线栅格实测连续 Bortle（1.0..9.0，未就绪为 -1）。
  viirsBortleFloat: number = -1
  // 与「今夜星」严格同源的在线实时观星指数（https://skyinstrument.cn/nw/v1/wx；离线或未同意联网时为 false）。
  onlineScoreAvailable: boolean = false
  onlineScoreLoading: boolean = false
  onlineScoreTotal: number = -1
  onlineScoreWeather: number = -1
  onlineScoreSky: number = -1
  onlineCloudPct: number = -1
  onlineBestWindow: string = ''
  onlineTargetName: string = ''
  onlineLimitFactor: string = ''
  onlineScoreStale: boolean = false
  milkyWayBright: number = 3
  meteorZhr: number = 10
  meteorZhrMax: number = 240000
  meteorDrawSuppression: string = 'none'
  meteorGenSuppression: string = 'none'
  zodiacalIntensity: number = 1

  // —— 色调映射与星点亮度调和 ——
  toneMappingExpanded: boolean = false
  toneDisplayAdaptationLuminance: number = 50
  toneMaxDisplayLuminance: number = 100
  toneDisplayGamma: number = 2.22
  toneUseTmGamma: boolean = true
  starBrightnessScale: number = 1.0

  // —— 木星大红斑校准 (GRS) ——
  grsSettingsExpanded: boolean = false
  grsLongitude: number = 46
  grsDrift: number = 15.0
  grsJd: number = 2460218.5

  // —— 行星轨道 ——
  orbitSettingsExpanded: boolean = false
  orbitIsolated: boolean = true
  orbitMajorPlanets: boolean = false
  orbitPlanetsOnly: boolean = false
  orbitWithMoons: boolean = false
  orbitPermanent: boolean = false
  orbitThickness: number = 1
  orbitColorStyle: string = 'one_color'

  // —— 行星轨迹 ——
  trailSettingsExpanded: boolean = false
  trailIsolated: boolean = true
  trailSelectionCount: number = 1
  trailYears: number = 1
  trailThickness: number = 1
  trailColor: string = AstroColors.starPoint
  trailColorInput: string = AstroColors.starPoint

  // —— 视场标记尺寸 ——
  fovCircularMarkerSize: number = 1
  fovRectangularMarkerWidth: number = 4
  fovRectangularMarkerHeight: number = 3
  fovRectangularMarkerRotation: number = 0

  // —— 地景 ——
  landscapeList: Array<LandscapeItem> = []
  landscapeLoading: boolean = false
  landscapeImporting: boolean = false
  currentLandscapeId: string = ''
  landscapeTransp: number = 0
  landscapeFadeWithZoom: boolean = true

  // —— 深空图层设置（NebulaMgr） ——
  dsoCatalogExpanded: boolean = false
  dsoTypeExpanded: boolean = false
  dsoLabelsExpanded: boolean = false
  dsoSizeMagnitudeExpanded: boolean = false
  dsoHintsEnabled: boolean = true
  dsoCatalogFilters: number = 0x20001007
  dsoTypeFilters: number = 0x0FFF
  dsoTypeFilterUsage: boolean = true
  dsoLabelsAmount: number = 3
  dsoHintsAmount: number = 3
  dsoLabelsBrightness: number = 1
  dsoHintsBrightness: number = 0.5
  dsoDesignations: boolean = false
  dsoAdditionalNames: boolean = true
  dsoShowOnlyNamed: boolean = false
  dsoOutlines: boolean = true
  dsoHintsProportional: boolean = true
  dsoSurfaceBrightness: boolean = false
  dsoSizeLimits: boolean = false
  dsoMinSizeLimit: number = 1
  dsoMaxSizeLimit: number = 600
  dsoNebulaMagnitudeLimit: boolean = false
  dsoNebulaMagnitude: number = 8.5

  // —— 桥注入：本域加载器自持 ——
  private port: CommandPort | null = null
  // 请求序号：给加载器回包做并发抑制；当前加载器为交互读，预留复用。
  private seq: number = 0
  private onChanged: (() => void) | null = null

  attachPort(port: CommandPort, onChanged: () => void): void {
    this.port = port
    this.onChanged = onChanged
  }

  private ensurePort(): CommandPort | null {
    return this.port
  }

  private notifyChanged(): void {
    if (this.onChanged !== null) {
      this.onChanged()
    }
  }

  // 地景列表加载（重试档 0/100/15）。
  loadLandscapeList(): void {
    const port = this.ensurePort()
    if (port === null) return
    if (this.landscapeLoading) return
    this.landscapeLoading = true
    port.requestWhenReady('getLandscapeList', '', (r: StellariumBridgeResponse) => {
      this.landscapeLoading = false
      if (r.ok !== true || !Array.isArray(r.items)) return
      this.landscapeList = r.items as Array<LandscapeItem>
      this.currentLandscapeId = r.current as string
      this.notifyChanged()
    }, () => {
      this.landscapeLoading = false
    }, 0, 100, 15)
  }

  // 行星轨道显示设置加载。
  loadOrbitDisplaySettings(): void {
    const port = this.ensurePort()
    if (port === null) return
    port.requestInteractive('getOrbitDisplaySettings', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      this.orbitIsolated = r.orbitIsolated !== undefined ? r.orbitIsolated : this.orbitIsolated
      this.orbitMajorPlanets = r.orbitMajorPlanets !== undefined ? r.orbitMajorPlanets : this.orbitMajorPlanets
      this.orbitPlanetsOnly = r.orbitPlanetsOnly !== undefined ? r.orbitPlanetsOnly : this.orbitPlanetsOnly
      this.orbitWithMoons = r.orbitWithMoons !== undefined ? r.orbitWithMoons : this.orbitWithMoons
      this.orbitPermanent = r.orbitPermanent !== undefined ? r.orbitPermanent : this.orbitPermanent
      this.orbitThickness = r.orbitThickness !== undefined ? r.orbitThickness : this.orbitThickness
      this.orbitColorStyle = r.orbitColorStyle !== undefined ? r.orbitColorStyle : this.orbitColorStyle
      this.notifyChanged()
    })
  }

  // 深空图层设置加载（NebulaMgr）。
  loadNebulaDisplaySettings(): void {
    const port = this.ensurePort()
    if (port === null) return
    port.requestInteractive('getNebulaFlags', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true || r.flags === undefined) return
      const f = r.flags as DsoFlags
      this.dsoCatalogFilters = f.catalogFilters !== undefined ? f.catalogFilters : this.dsoCatalogFilters
      this.dsoTypeFilters = f.typeFilters !== undefined ? f.typeFilters : this.dsoTypeFilters
      this.dsoTypeFilterUsage = f.typeFilterUsage !== undefined ? f.typeFilterUsage : this.dsoTypeFilterUsage
      this.dsoHintsEnabled = f.hints !== undefined ? f.hints : this.dsoHintsEnabled
      this.dsoShowOnlyNamed = f.showOnlyNamed !== undefined ? f.showOnlyNamed : this.dsoShowOnlyNamed
      this.dsoDesignations = f.designations !== undefined ? f.designations : this.dsoDesignations
      this.dsoAdditionalNames = f.additionalNames !== undefined ? f.additionalNames : this.dsoAdditionalNames
      this.dsoOutlines = f.outlines !== undefined ? f.outlines : this.dsoOutlines
      this.dsoHintsProportional = f.hintsProportional !== undefined ? f.hintsProportional : this.dsoHintsProportional
      this.dsoSurfaceBrightness = f.surfaceBrightness !== undefined ? f.surfaceBrightness : this.dsoSurfaceBrightness
      this.dsoSizeLimits = f.sizeLimits !== undefined ? f.sizeLimits : this.dsoSizeLimits
      this.dsoMinSizeLimit = f.minSizeLimit !== undefined ? f.minSizeLimit : this.dsoMinSizeLimit
      this.dsoMaxSizeLimit = f.maxSizeLimit !== undefined ? f.maxSizeLimit : this.dsoMaxSizeLimit
      this.dsoLabelsAmount = f.labelsAmount !== undefined ? f.labelsAmount : this.dsoLabelsAmount
      this.dsoHintsAmount = f.hintsAmount !== undefined ? f.hintsAmount : this.dsoHintsAmount
      this.dsoLabelsBrightness = f.labelsBrightness !== undefined ? f.labelsBrightness : this.dsoLabelsBrightness
      this.dsoHintsBrightness = f.hintsBrightness !== undefined ? f.hintsBrightness : this.dsoHintsBrightness
      this.dsoNebulaMagnitudeLimit = f.nebulaMagnitudeLimit !== undefined ? f.nebulaMagnitudeLimit : this.dsoNebulaMagnitudeLimit
      this.dsoNebulaMagnitude = f.nebulaMagnitude !== undefined ? f.nebulaMagnitude : this.dsoNebulaMagnitude
      this.notifyChanged()
    })
  }

  // 行星轨迹显示设置加载。
  loadTrailDisplaySettings(): void {
    const port = this.ensurePort()
    if (port === null) return
    port.requestInteractive('getTrailDisplaySettings', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      this.trailIsolated = r.trailIsolated !== undefined ? r.trailIsolated : this.trailIsolated
      this.trailSelectionCount = r.trailSelectionCount !== undefined ? r.trailSelectionCount : this.trailSelectionCount
      this.trailYears = r.trailYears !== undefined ? r.trailYears : this.trailYears
      this.trailThickness = r.trailThickness !== undefined ? r.trailThickness : this.trailThickness
      if (r.trailColor !== undefined) {
        this.trailColor = r.trailColor
        this.trailColorInput = r.trailColor
      }
      this.notifyChanged()
    })
  }
}
