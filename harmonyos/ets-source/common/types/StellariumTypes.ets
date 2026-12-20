// Auto-extracted from MainWindowNativeNode.ets — shared types & constants
// Do NOT add @Component or @Builder here; this file is import-only.

export interface LangOption { code: string; name: ResourceStr }

export interface ObserverPlanetItem {
  name: string
  displayName: string
  mapTexture: string
  // Engine Planet::PlanetType as a stable string ("star", "planet", "moon",
  // "dwarfPlanet", "asteroid", "comet", ...). Older engines omit it.
  type?: string
  // English name of the parent planet for moons; empty for non-moons.
  parent?: string
}

export interface HierCity {
  n: string
  la: number
  lo: number
  al: number
  p: number
  country: string
  province?: string
  planet?: string
}

export interface CatOption {
  code: string
  label: ResourceStr
  moduleId?: string
  iconKey?: string
  group?: string
  isCoreSubset?: boolean
  isPluginCatalog?: boolean
}

export interface NameItem {
  name: string
  zh?: ResourceStr
  subtitle?: string
  type?: string
  altitude?: number
  magnitude?: number
  visibleNow?: boolean
}

// 搜索建议项：zh 用于显示，en 用于辅助识别，selection 用对象类型和 ID 精确选中。
export interface SearchSug {
  zh: string
  en: string
  type?: string
  selection?: string
  fuzzy?: boolean
  crossLanguage?: boolean
}

export interface WindowNativeNodeCreateInfo {
  xComponentId: string
  onAppear: () => void
  onAttach: () => void
  onDisAppear: () => void
}

export interface ChipItem {
  id: string
  label: ResourceStr
}

export interface TabItem {
  label: ResourceStr
  id: number
}

export interface LandscapeItem {
  id: string
  name: string
  author?: string
  description?: string
  localizedDescription?: string
  landscapeType?: string
  previewPath?: string
  source?: string
  hasDescription?: boolean
  hasLocation?: boolean
  planet?: string
  latitude?: string
  longitude?: string
  altitude?: number
  timezone?: string
}

export interface ScriptMetadata {
  file: string
  name?: string
  author?: string
  license?: string
  version?: string
  description?: string
  shortcut?: string
  source?: string
  hasMetadata?: boolean
}

export interface PlanetPosition {
  name: string
  englishName?: string
  rightAscension?: string
  declination?: string
  altitude: number
  azimuth: number
  magnitude: number
  distanceAU?: number
  angularSizeArcmin?: number
  transit?: string
}
export interface PolarScopeStar {
  name: string
  englishName: string
  magnitude: number
  radiusDeg: number
  positionAngleDeg: number
}
export interface PolarScopeData {
  hemisphere: string
  poleName: string
  planetName: string
  latitude: number
  siderealHours: number
  hourAngleHours?: number
  hourAngleText: string
  viewAngleText: string
  poleStarName: string
  poleStarEnglishName?: string
  poleStarMagnitude?: number
  poleStarRadiusDeg?: number
  poleScreenValid?: boolean
  poleScreenXRatio?: number
  poleScreenYRatio?: number
  poleStarScreenValid?: boolean
  poleStarScreenXRatio?: number
  poleStarScreenYRatio?: number
  stars: Array<PolarScopeStar>
}
export interface HeliocentricPosition {
  name: string
  englishName: string
  latitude: number
  longitude: number
  distanceAU: number
  isComet: boolean
  isSelectedMinor: boolean
  displayLongitude?: number
  displayRadius?: number
}
export interface CelestialPosition {
  name: string
  englishName: string
  catalogId: string
  firstCoordinate: string
  secondCoordinate: string
  altitude: number
  azimuth: number
  magnitude: number
  type: string
  elongation?: number
  angularSizeArcmin?: number
  distanceAU?: number
  transit?: string
}
export interface ObjectInfo {
  name: string
  nameI18: string
  englishName?: string
  type: string
  typeId?: string
  ra: number
  dec: number
  alt: number
  az: number
  magnitude: number
}

export interface LocSearchItem {
  name: string
  displayName?: string
  lat: number
  lon: number
  alt: number
  planet: string
  country?: string
  region?: string
  province?: string
  searchScore?: number
}

export interface SavedLocation {
  name: string
  lat: number
  lon: number
  alt: number
  planet: string
}

export interface SkyCultureItem {
  id: string
  name: string
  region?: string[]
  classification?: string
  beginTime?: number
  endTime?: number
  constellationCount?: number
  asterismCount?: number
  nativeNameCount?: number
  artCount?: number
  hasZodiac?: boolean
  hasLunarSystem?: boolean
}

export interface SkyCultureRawItem {
  id?: string
  name?: string
  region?: string[]
  classification?: string
  beginTime?: number
  endTime?: number
  constellationCount?: number
  asterismCount?: number
  nativeNameCount?: number
  artCount?: number
  hasZodiac?: boolean
  hasLunarSystem?: boolean
}

export interface SkyCultureArtItem {
  rawPath: string
  index: number
  name?: string
}

export interface SkyCultureDescriptionBlock {
  index: number
  kind: string
  level?: number
  text: string
  cells?: string[]
}

export interface SkyCultureTerritoryEntry {
  name: string
  beginTime: number
  endTime: number
  countryCode: string
  countryCode3: string
  activeAtSimulationTime: boolean
}

export interface SkyCultureTerritoryPolygon {
  name: string
  beginTime: number
  endTime: number
  points: Array<Array<number>>
}

export interface PluginItem {
  id: string
  name: string
  loaded: boolean
  loadAtStartup: boolean
  description?: string
  authors?: string
  contact?: string
  version?: string
  license?: string
  acknowledgements?: string
  hasPreviewImage?: boolean
  source?: string
}

export interface Scenery3dItem {
  id: string
  name: string
  author?: string
  description?: string
  copyright?: string
  source?: string
  descriptionSource?: string
  landscape?: string
  modelScenery?: string
  modelGround?: string
  planet?: string
  latitude?: string
  longitude?: string
  altitude?: number
  timezone?: string
  current?: boolean
}

export interface ShellAction {
  label: ResourceStr
  icon: string
  panel: string
  section?: ResourceStr
}

export interface ObjectDetailField {
  key: string
  value: string
  section: string
  live?: boolean
}

export interface BodyModelLighting {
  viewToBody: number[]
  sunDirectionBody: number[]
  jd: number
  illuminatedFraction: number
  emissive: boolean
}

export interface ObjectDetailModel {
  schemaVersion: number
  state: string
  format: string
  assetKey: string
  assetPath?: string
  texturePath?: string
  registryPath?: string
  fallbackMediaPath?: string
  coordinateFrame?: string
  interactions?: string[]
  offline: boolean
  source?: string
  lighting?: BodyModelLighting
}

export interface SatellitePass {
  start?: string
  appearance?: string
  peak?: string
  end?: string
  disappearance?: string
  startUtc?: string
  peakUtc?: string
  endUtc?: string
  startJD?: number
  peakJD?: number
  endJD?: number
  startAzimuth?: number
  peakAzimuth?: number
  endAzimuth?: number
  maxAltitude?: number
  maxMagnitude?: number
  peakRangeKm?: number
  durationSeconds?: number
  elevationLimit?: number
  visible?: boolean
  peakVisible?: boolean
  visibilityReason?: string
  peakSunAltitude?: number
  ongoing?: boolean
  offline?: boolean
  source?: string
  tleEpoch?: string
}


export interface StationComplexMember {
  id: string
  name: string
  englishName: string
  roleLabel: string
  isPrimary: boolean
  displayed?: boolean
  outdated?: boolean
}

export interface StationComplexInfo {
  complexId: string
  complexName: string
  primaryId: string
  primaryName: string
  primaryEnglishName: string
  isPrimary: boolean
  roleLabel: string
  memberCount: number
  members: StationComplexMember[]
}

export interface DsoFlags {
  show?: boolean
  hints?: boolean
  catalogFilters?: number
  typeFilters?: number
  typeFilterUsage?: boolean
  showOnlyNamed?: boolean
  designations?: boolean
  additionalNames?: boolean
  outlines?: boolean
  hintsProportional?: boolean
  surfaceBrightness?: boolean
  sizeLimits?: boolean
  minSizeLimit?: number
  maxSizeLimit?: number
  labelsAmount?: number
  hintsAmount?: number
  labelsBrightness?: number
  hintsBrightness?: number
  nebulaMagnitudeLimit?: boolean
  nebulaMagnitude?: number
}

export interface SatelliteOemTrackInfo {
  noradId: string
  name: string
  nameI18n?: string
  source: string
  originalFrame: string
  originalTimeSystem: string
  userImported: boolean
  hasServerFallback?: boolean
  segments: number
  points: number
  validFromUtc: string
  validUntilUtc: string
  activeNow?: boolean
  warnings?: string[]
}

export interface StellariumBridgeResponse {
  ok?: boolean
  id?: string
  format?: string
  isTimeNow?: boolean
  // 核心实用判据：与系统时钟相差 <60s 且时间速率为 1×。isTimeNow 的 1s 容差
  // 会被 OHOS 渲染循环的启动偏移误判为模拟时间。
  isRealtime?: boolean
  pending?: boolean
  progress?: number
  totalDays?: number
  totalSamples?: number
  totalLunations?: number
  totalCandidates?: number
  found?: boolean
  error?: string
  reason?: string
  selectionRequired?: boolean
  name?: string
  file?: string
  content?: string
  isUserScript?: boolean
  englishName?: string
  catalogId?: string
  type?: string
  // getObjectInfo：Stellarium 对象类（Star/Nebula/Planet…），与本地化 type 区分。
  objectClass?: string
  // convertCoords：当年/时角 → J2000 的换算结果。
  raJ2000Hours?: number
  decJ2000Degrees?: number
  detailMediaPath?: string
  detailMediaKind?: string
  detailMediaLabel?: string
  detailModel?: ObjectDetailModel
  stationComplex?: StationComplexInfo
  oemTracks?: SatelliteOemTrackInfo[]
  oemImport?: SatelliteOemTrackInfo
  constellationCultureId?: string
  constellationCultureName?: string
  constellationCultureEnglishName?: string
  constellationCultureDescription?: string
  constellationCultureDescriptionBlocks?: SkyCultureDescriptionBlock[]
  constellationCultureDescriptionSource?: string
  activeTextureStatus?: string
  activeTextureReadyCount?: number
  activeTextureLoadingCount?: number
  activeTextureNotStartedCount?: number
  activeTexturePendingCount?: number
  activeTextureErrorCount?: number
  descriptionBlocks?: SkyCultureDescriptionBlock[]
  descriptionFormatVersion?: number
  retried?: number
  info?: string
  query?: string
  // captureObservingHero / 导出命令：固定缓存文件与天区渲染元数据。
  path?: string
  bytes?: number
  width?: number
  height?: number
  fovDegrees?: number
  objectFound?: boolean
  // replayObservation：是否成功安装临时回放卫星 / 记录是否带 TLE / 是否已居中。
  satelliteOrbit?: boolean
  hasTle?: boolean
  centered?: boolean
  // getReplayObservationState：临时回放卫星是否仍有效。
  active?: boolean
  // getSelectedObjectInfo details：选中卫星的原始 69 字符 TLE（不是展示文本）。
  rawTleLine1?: string
  rawTleLine2?: string
  timeRate?: number
  scale?: number
  value?: string
  altitudes?: number[]
  magnitudes?: number[]
  visibleNow?: boolean[]
  listKind?: string
  namedCount?: number
  catalogTotal?: number
  catalogReady?: boolean
  catalogMessage?: string
  catalogLevels?: number
  locations?: Object[]
  timeZone?: string
  jd?: number
  mjd?: number
  startJD?: number
  endJD?: number
  days?: number
  stepHours?: number
  calculationTime?: string
  localTime?: string
  observerLocation?: string
  coordinateFrame?: string
  latitude?: number
  longitude?: number
  altitude?: number
  aboveHorizon?: boolean
  url?: string
  apiInfoUrl?: string
  lanIp?: string
  port?: number
  usePassword?: boolean
  password?: string
  enableCors?: boolean
  corsOrigin?: string
  planet?: string
  equatorialOfDate?: string
  equatorialJ2000?: string
  apparentAltAz?: string
  geometricAltAz?: string
  eclipticCurrent?: string
  eclipticJ2000?: string
  galactic?: string
  supergalactic?: string
  parallacticAngle?: string
  meanSiderealTime?: string
  apparentSiderealTime?: string
  meanSiderealHours?: number
  apparentSiderealHours?: number
  equationOfTimeMinutes?: number
  sunAltitude?: number
  sunAzimuth?: number
  moonAltitude?: number
  moonAzimuth?: number
  moonIllumination?: number
  offline?: boolean
  calendarSystem?: string
  julianDateStep?: number
  jdOfToday?: number
  year?: number
  timeText?: string
  fov?: number
  mouseNavigation?: boolean
  mouseZooming?: boolean
  moveKeys?: boolean
  zoomKeys?: boolean
  gravityLabels?: boolean
  autoZoomResets?: boolean
  currentFov?: number
  startupFov?: number
  startupAzimuth?: number
  startupAltitude?: number
  maxFov?: number
  de430Available?: boolean
  de431Available?: boolean
  de440Available?: boolean
  de441Available?: boolean
  de430Active?: boolean
  de431Active?: boolean
  de440Active?: boolean
  de441Active?: boolean
  customInfoMask?: number
  startupTimeMode?: string
  formattedTime?: string
  dateFormat?: string
  timeFormat?: string
  presetLocalTime?: string
  deltaTAlgorithms?: string[]
  deltaTCustom?: string
  startupTimeStop?: boolean
  todayTime?: string
  presetSkyTime?: number
  deltaTAlgorithm?: string
  deltaTDescription?: string
  j2000Ra?: string
  j2000Dec?: string
  ofDateRa?: string
  ofDateDec?: string
  azimuthText?: string
  altitudeText?: string
  galacticLongitude?: string
  galacticLatitude?: string
  j2000RaDegrees?: number
  j2000DecDegrees?: number
  ofDateRaDegrees?: number
  ofDateDecDegrees?: number
  azimuthDegrees?: number
  altitudeDegrees?: number
  galacticLongitudeDegrees?: number
  galacticLatitudeDegrees?: number
  enabled?: boolean
  landscapeAutoSelection?: boolean
  minutes?: number
  mosaicCamera?: Object
  msFormat?: boolean
  inverted?: boolean
  enableAtStartup?: boolean
  lineWidth?: number
  equinox?: boolean
  solstices?: boolean
  crossquarters?: boolean
  majorStandstills?: boolean
  minorStandstills?: boolean
  polarCircles?: boolean
  zenithPassage?: boolean
  nadirPassage?: boolean
  selectedObject?: boolean
  selectedObjectAzimuth?: boolean
  selectedObjectHourAngle?: boolean
  currentSun?: boolean
  currentMoon?: boolean
  currentPlanet?: number
  setKey?: string
  setDescription?: string
  setKeys?: string[]
  starCount?: number
  highlightWhenVisible?: boolean
  limitInfo?: boolean
  upperLimb?: boolean
  tabulatedDisplay?: boolean
  extraDecimals?: boolean
  useUtc?: boolean
  checked?: boolean
  hasStart?: boolean
  hasEnd?: boolean
  angleDegrees?: number
  angleText?: string
  fovCircularMarkerSize?: number
  fovRectangularMarkerWidth?: number
  fovRectangularMarkerHeight?: number
  fovRectangularMarkerRotation?: number
  orbitIsolated?: boolean
  orbitMajorPlanets?: boolean
  orbitPlanetsOnly?: boolean
  orbitWithMoons?: boolean
  orbitPermanent?: boolean
  orbitThickness?: number
  orbitColorStyle?: string
  trailIsolated?: boolean
  trailSelectionCount?: number
  trailYears?: number
  trailThickness?: number
  trailColor?: string
  constellationFontSize?: number
  constellationLineThickness?: number
  constellationBoundaryThickness?: number
  constellationHullsThickness?: number
  zodiacThickness?: number
  lunarSystemThickness?: number
  constellationArtIntensity?: number
  constellationArt3d?: boolean
  constellationLineCenterAnim?: boolean
  constellationLinesFadeDuration?: number
  constellationLabelsFadeDuration?: number
  constellationArtFadeDuration?: number
  constellationBoundariesFadeDuration?: number
  constellationHullsFadeDuration?: number
  zodiacFadeDuration?: number
  lunarSystemFadeDuration?: number
  skyCultureColors?: Record<string, string>
  setting?: string
  color?: string
  asterismFontSize?: number
  asterismLineThickness?: number
  rayHelperThickness?: number
  asterismLinesFadeDuration?: number
  asterismLabelsFadeDuration?: number
  rayHelperFadeDuration?: number
  tracking?: boolean
  viewLock?: boolean
  locationName?: string
  locationRegion?: string
  planetName?: string
  target?: string
  ra?: string
  dec?: string
  hourAngle?: string
  infoMode?: string
  selectedInfoMode?: string
  magnitude?: number
  apparentMagnitude?: number
  airmass?: number
  extinction?: number
  azimuth?: number
  constellation?: string
  culture?: string
  cultureId?: string
  region?: string[]
  classification?: string
  license?: string
  boundariesType?: string
  narration?: string
  description?: string
  hasTerritoryArchive?: boolean
  territorySegmentCount?: number
  territoryActiveSegmentCount?: number
  territorySimulationYear?: number
  territoryArchive?: Array<SkyCultureTerritoryEntry>
  territoryPolygons?: Array<SkyCultureTerritoryPolygon>
  beginTime?: number
  endTime?: number
  constellationCount?: number
  asterismCount?: number
  nativeNameCount?: number
  artCount?: number
  constellationArt?: Array<SkyCultureArtItem>
  hasAsterisms?: boolean
  hasZodiac?: boolean
  hasLunarSystem?: boolean
  screenLabelStyle?: string
  infoLabelStyle?: string
  zodiacLabelStyle?: string
  lunarSystemLabelStyle?: string
  abbreviatedNames?: boolean
  overrideCommonNames?: boolean
  defaultId?: string
  usesCommonNames?: boolean
  // 音乐引擎用：英文类型(便于分支) / 光谱型 / 推算温度(越热音越高)
  objectType?: string
  spType?: string
  temperatureK?: number
  distance?: string
  distanceCompact?: string
  distanceMethod?: string
  distanceLightYears?: number
  distanceErrorLightYears?: number
  distanceKm?: number
  distanceReference?: string
  distanceStatus?: string
  orbitValid?: boolean
  propagationStatus?: string
  tleAgeDays?: number
  tleOutdated?: boolean
  sgp4Error?: number
  cometTailBestJD?: number
  cometTailBestDate?: string
  cometTailBestFov?: number
  reentrySpacecraftId?: string
  reentryLandingSiteId?: string
  upcomingReturnUtc?: string
  // 富化后的天体详情字段（selectedObjectJson 扩展）
  size?: string
  rise?: string
  set?: string
  transit?: string
  phase?: number
  elongation?: number
  satellitePasses?: Array<SatellitePass>
  satellitePassList?: Array<SatellitePass>
  satellitePassesPending?: boolean
  satellitePassesOffline?: boolean
  satellitePassSource?: string
  detailFields?: Array<ObjectDetailField>
  liveDetailFields?: Array<ObjectDetailField>
  keys?: string[]
  ids?: string[]
  typeIds?: string[]
  types?: string[]
  fuzzy?: boolean[]
  crossLanguage?: boolean[]
  replies?: string
  sent?: string
  mode?: string
  // getMountMode 回包：当前是否为赤道仪（true）/ 地平仪（false）
  equatorial?: boolean
  // getAppState 回包：引擎当前语言（权威值为 config.ini localization/app_locale）
  language?: string
  // getLimitMagnitude 回包：用户自定义恒星星等上限
  customStarMagLimit?: number
  starMagnitudeLimitEnabled?: boolean
  // getState 回包：卫星提示开关（快捷面板 satellites 项）
  satHints?: boolean
  // 天文计算桥接命令的返回体
  ephemeris?: Array<EphemerisRow>
  rtsCalendar?: Array<RtsCalendarDay>
  curve?: Array<AltAzPoint>
  annualElevation?: Array<AnnualElevationPoint>
  observability?: Array<ObservabilityDay>
  lunarElongation?: Array<LunarElongationPoint>
  timeSeries?: Array<PlanetTimeSeriesPoint>
  planetPairDistance?: Array<PlanetPairDistancePoint>
  hecPositions?: Array<HeliocentricPosition>
  hecTime?: string
  celestialPositions?: Array<CelestialPosition>
  coordinateMode?: string
  positionTime?: string
  planetCalc?: Array<PlanetCalcItem>
  firstName?: string
  secondName?: string
  angularAvailable?: boolean
  phenomena?: Array<PhenomenonItem>
  eclipses?: Array<EclipseItem>
  planetaryTransits?: Array<PlanetaryTransitItem>
  moonPhases?: Array<MoonPhaseItem>
  wutTargets?: Array<WutTarget>
  polarScope?: PolarScopeData
  period?: string
  observationTime?: string
  angularSizeAvailable?: boolean
  // 恒星时 / 夜视 / 大气参数
  text?: string
  night?: boolean
  nightMode?: boolean
  decimalDegreesCoords?: boolean
  decimalDegreesOther?: boolean
  luminanceAdaptation?: boolean
  realisticStarVisibility?: boolean
  absoluteStarScale?: number
  toneDisplayAdaptationLuminance?: number
  toneMaxDisplayLuminance?: number
  toneDisplayGamma?: number
  toneUseTmGamma?: boolean
  grsLongitude?: number
  grsDrift?: number
  grsJd?: number
  vividAtmosphere?: boolean
  cometAnalyticalTail?: boolean
  zoomFadeEnvironment?: boolean
  auroraEnabled?: boolean
  auroraStyle?: number
  auroraOpacity?: number
  auroraSolarGate?: number
  environmentMode?: number
  starTwinkle?: boolean
  forcedStarTwinkle?: boolean
  bigStarHalo?: boolean
  starSpiky?: boolean
  starMotionTrails?: boolean
  starMotionTrailAngleDeg?: number
  twinkleAmount?: number
  bortleScale?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  moonIlluminationPct?: number
  estimatedBortle?: number
  estimatedBortleCity?: string
  meteorZhr?: number
  meteorZhrMax?: number
  meteorDrawSuppression?: string
  meteorGenSuppression?: string
  milkyWayIntensity?: number
  zodiacalLight?: boolean
  zodiacalIntensity?: number
  pressure?: number
  temperature?: number
  refractionOn?: boolean
  actionShow_Stars?: boolean
  actionShow_Planets?: boolean
  actionShow_Planets_Orbits?: boolean
  actionShow_Planets_Hints?: boolean
  actionShow_Planets_Trails?: boolean
  actionShow_Planets_EnlargeMoon?: boolean
  actionShow_Nebulas?: boolean
  actionShow_MilkyWay?: boolean
  actionShow_Ground?: boolean
  actionShow_MistHorizon?: boolean
  actionShow_Constellation_Lines?: boolean
  actionShow_Constellation_Labels?: boolean
  actionShow_Constellation_Boundaries?: boolean
  actionShow_Constellation_Art?: boolean
  actionShow_Constellation_Hulls?: boolean
  actionShow_Atmosphere?: boolean
  actionShow_Cardinal_Points?: boolean
  actionShow_Azimuthal_Grid?: boolean
  actionShow_Equatorial_Grid?: boolean
  actionShow_Equatorial_J2000_Grid?: boolean
  actionShow_Ecliptic_Grid?: boolean
  actionShow_Meridian_Line?: boolean
  actionShow_Horizon_Line?: boolean
  actionShow_Planets_Labels?: boolean
  actionShow_Stars_Labels?: boolean
  actionShow_DSO_Labels?: boolean
  actionShow_DSO_Textures?: boolean
  actionShow_Planets_EnlargePlanets?: boolean
  actionShow_Planets_EnlargeSun?: boolean
  actionShow_Planets_ShowMinorBodyMarkers?: boolean
  actionShow_Planets_Nomenclature?: boolean
  actionShow_Fog?: boolean
  actionShow_Ecliptic_Line?: boolean
  actionShow_Equator_Line?: boolean
  actionShow_Galactic_Grid?: boolean
  actionShow_Galactic_Equator_Line?: boolean
  actionShow_Supergalactic_Equator_Line?: boolean
  actionShow_Equator_J2000_Line?: boolean
  actionShow_Ecliptic_J2000_Line?: boolean
  actionShow_Celestial_Poles?: boolean
  actionShow_Ecliptic_Poles?: boolean
  actionShow_Galactic_Poles?: boolean
  actionShow_Equinox_Points?: boolean
  actionShow_Solstice_Points?: boolean
  actionShow_Antisolar_Point?: boolean
  actionShow_Umbra_Circle?: boolean
  actionShow_Penumbra_Circle?: boolean
  actionShow_Compass_Marks?: boolean
  actionShow_Gridlines?: boolean
  actionShow_FOV_Center_Marker?: boolean
  actionShow_FOV_Circular_Marker?: boolean
  actionShow_FOV_Rectangular_Marker?: boolean
  actionShow_Intercardinal_Points?: boolean
  actionShow_Secondary_Intercardinal_Points?: boolean
  actionShow_Tertiary_Intercardinal_Points?: boolean
  actionShow_Prime_Vertical_Line?: boolean
  actionShow_Current_Vertical_Line?: boolean
  actionShow_Colure_Lines?: boolean
  actionShow_Precession_Circles?: boolean
  actionShow_Circumpolar_Circles?: boolean
  actionShow_Invariable_Plane_Line?: boolean
  actionShow_Solar_Equator_Line?: boolean
  actionShow_Ecliptic_J2000_Grid?: boolean
  actionShow_Supergalactic_Grid?: boolean
  actionShow_Fixed_Equatorial_Grid?: boolean
  actionShow_Fixed_Equator_Line?: boolean
  actionShow_Zenith_Nadir?: boolean
  actionShow_Celestial_J2000_Poles?: boolean
  actionShow_Ecliptic_J2000_Poles?: boolean
  actionShow_Equinox_J2000_Points?: boolean
  actionShow_Solstice_J2000_Points?: boolean
  actionShow_Galactic_Center?: boolean
  actionShow_Supergalactic_Poles?: boolean
  actionShow_Apex_Points?: boolean
  actionShow_Umbra_Center_Point?: boolean
  actionShow_Longitude_Line?: boolean
  actionShow_Quadrature_Line?: boolean
  actionShow_Ray_Helpers?: boolean
  actionShow_LandscapeIllumination?: boolean
  actionShow_LandscapeLabels?: boolean
  actionShow_Zodiac?: boolean
  actionShow_LunarSystem?: boolean
  actionShow_Asterism_Lines?: boolean
  actionShow_Asterism_Labels?: boolean
  actionShow_Hips_Surveys?: boolean
  actionShow_Toast_Survey?: boolean
  actionShow_Meteors?: boolean
  meteors?: boolean
  dsoLabels?: boolean
  actionShow_Night_Mode?: boolean
  actionHorizontal_Flip?: boolean
  actionVertical_Flip?: boolean
  items?: string[] | Object[]
  details?: Object[]
  count?: number
  hasMore?: boolean
  offset?: number
  prefix?: string
  moduleId?: string
  // ---- 无缝流转 / 会话状态 (getSessionState / applySessionState) ----
  viewJ2000?: number[]
  fovDeg?: number
  location?: object
  selected?: string
  flags?: object
  current?: string
  rts?: Object
  almanac?: Object
  objectInfoData?: Object
  simTime?: Object
  // 视频录制（帧序列方案，#40）
  dir?: string
  frameCount?: number
  diskFrames?: number
  attemptedFrames?: number
  failedFrames?: number
  maxFrames?: number
  recording?: boolean
  fps?: number
  duration?: number
  archivePath?: string
  archiveFileName?: string
  archiveBytes?: number
  archiveReady?: boolean
  archiveError?: string
  planets?: string[]
  observerPlanets?: ObserverPlanetItem[]
  tonight?: TonightEvents
  datasets?: SpectralDataset[]
  spectral?: SpectralState
  catalog?: OnlineHipsCatalogState
  session?: Object
  preview?: Object
  accepted?: boolean
  conflictAction?: string
  // ---- 多星体天文计算 + 世界历法 + 小天体目录 ----
  observerPlanet?: string
  observerPlanetZh?: string
  isEarth?: boolean
  companionName?: string
  companionNameZh?: string
  companionAltitude?: number
  companionAzimuth?: number
  companionIllumination?: number
  note?: string
  calendars?: CalendarRowItem[]
  overlayEnabled?: boolean
  rataDie?: number
  totalCount?: number
  matchedCount?: number
  counts?: Record<string, number>
  bundledCometsAvailable?: boolean
  precisionAsteroidsAvailable?: boolean
  importedName?: string
  importedCount?: number
  totalParsed?: number
  totalAllFeatures?: number
  planetFeatureTotal?: number
  showLabels?: boolean
  outlineCraters?: boolean
  terminatorOnly?: boolean
  hideLocal?: boolean
  bodies?: PlanetaryNomenclatureBody[]
  featured?: PlanetaryNomenclatureItem[]
  targetFov?: number
  belowHorizon?: boolean
}

export interface PlanetaryNomenclatureBody {
  englishName: string
  name: string
  count: number
}

export interface PlanetaryNomenclatureItem {
  id: string
  name: string
  englishName: string
  fullName?: string
  planet: string
  planetName: string
  category: string
  typeLabel: string
  latitude: number
  longitude: number
  sizeKm: number
  origin: string
}

export interface CalendarRowItem {
  id: string
  nameZh: string
  nameEn: string
  category: string
  formatted: string
  parts?: number[]
  partStrings?: string[]
}

export interface MinorBodyItem {
  englishName: string
  name: string
  category: string
  typeZh: string
  magnitude: number
  distanceAU: number
  observerDistanceAU: number
  periodDays: number
}

// 多波段 HiPS 数据集（getSpectralDatasets 返回）
export interface OnlineHipsSurveyItem {
  url: string
  title: string
  subtitle?: string
  creatorDid?: string
  sourceHost?: string
  custom?: boolean
  visible?: boolean
  loading?: boolean
  ready?: boolean
  error?: string
}

export interface OnlineHipsCatalogState {
  ok?: boolean
  loading?: boolean
  loaded?: boolean
  source?: string
  error?: string
  activeUrl?: string
  activeTitle?: string
  totalCount?: number
  matchedCount?: number
  customCount?: number
  items?: OnlineHipsSurveyItem[]
}

export interface SpectralDataset {
  id: string
  title: string
  band: string
  source: string
  coverage: string
  license?: string
  attribution?: string
  licenseReviewRequired?: boolean
  networkPolicy?: string
  timeoutSeconds?: number
  surveyUrl?: string
  available?: boolean
  enabled?: boolean
  loading?: boolean
  ready?: boolean
  offlineReady?: boolean
  hdReady?: boolean
  opacity?: number
  error?: string
}

// 多波段图层当前状态（getSpectralState / setSpectralView 返回）
export interface SpectralState {
  enabled?: boolean
  datasetId?: string
  loading?: boolean
  ready?: boolean
  offlineReady?: boolean
  hdReady?: boolean
  opacity?: number
  visibleTiles?: number
  loadedTiles?: number
  error?: string
}

// HiPS / TOAST 巡天图层状态（getSurveyState 返回）
export interface SurveyStateResponse extends StellariumBridgeResponse {
  hipsEnabled?: boolean
  hipsLoaded?: boolean
  hipsLoading?: boolean
  hipsSurveyCount?: number
  hipsVisibleCount?: number
  toastEnabled?: boolean
}

// 卫星名称本地化前缀映射（satelliteLocalizedName 用）
export interface SatelliteNamePrefix {
  token: string
  label: string
}

// 键盘快捷键条目（getKeyboardShortcuts 返回）
export interface KeyboardShortcutItem {
  id: string
  group: string
  text: string
  shortcut: string
  alternateShortcut: string
  defaultShortcut: string
  defaultAlternateShortcut: string
  checkable: boolean
  global: boolean
}

export interface SessionSnapshot {
  schemaVersion?: number
  exportedAt?: string
  viewJ2000?: number[]
  fovDeg?: number
  jd?: number
  location?: object
  selected?: string
  flags?: object
}

export interface SeasonEvent {
  label?: string
  jd?: number
  date?: string
  durationDays?: number
  key?: string
  index?: number
}

// 今夜天文事件聚合（getTonightEvents 返回）
export interface TonightMoon {
  phaseName?: string
  illumination?: number
  age?: number
  rise?: string
  transit?: string
  set?: string
  transitJd?: number
}
export interface TonightSun {
  rise?: string
  transit?: string
  set?: string
  astroTwilightEnd?: string
  astroTwilightStart?: string
  astroTwilightEndJd?: number
  darkWindowHours?: number
}
export interface TonightPlanet {
  name?: string
  englishName?: string
  rise?: string
  transit?: string
  set?: string
  transitJd?: number
  magnitude?: number
  altitude?: number
  visible?: boolean
}
export interface TonightShower {
  name?: string
  zhr?: number
  status?: string
  primeJd?: number
}
export interface TonightSatellites {
  count?: number
  enabled?: boolean
}
export interface TonightEvents {
  date?: string
  moon?: TonightMoon
  sun?: TonightSun
  planets?: Array<TonightPlanet>
  meteorShowers?: Array<TonightShower>
  satellites?: TonightSatellites
}

export interface WutTarget {
  name?: string
  englishName?: string
  // type 为本地化类型描述；objectType 为 Stellarium 引擎对象类（Planet/Star/Nebula…），
  // 观测计划 targetKey 与 .sol 记录统一使用后者。
  type?: string
  objectType?: string
  jd?: number
  altitude?: number
  azimuth?: number
  magnitude?: number
  angularSizeArcmin?: number
  rise?: string
  transit?: string
  maxAltitude?: number
  set?: string
  constellation?: string
  constellationId?: string
}

// ---- 天文计算（AstroCalc）数据结构 ----
// 星历表：选中天体随日期变化的位置
export interface EphemerisRow {
  jd?: number
  date?: string
  bodyName?: string
  bodyEnglishName?: string
  ra?: string
  dec?: string
  raOfDate?: string
  decOfDate?: string
  altitude?: number
  azimuth?: number
  geometricAltitude?: number
  geometricAzimuth?: number
  polarDistanceDegrees?: number
  polarDistanceJ2000Degrees?: number
  hourAngle?: string
  hourAngleDegrees?: number
  meanSiderealTime?: string
  apparentSiderealTime?: string
  aboveHorizon?: boolean
  airmass?: number
  magnitude?: number
  phase?: number
  distanceAU?: number
  elongationDegrees?: number
  angularSizeArcmin?: number
  heliocentricDistanceAU?: number
}

export interface AstroCalcContext {
  jd?: number
  localTime?: string
  observerLocation?: string
  observerPlanet?: string
  observerPlanetZh?: string
  isEarth?: boolean
  companionName?: string
  companionNameZh?: string
  companionAltitude?: number
  companionAzimuth?: number
  companionIllumination?: number
  timeZone?: string
  latitude?: number
  longitude?: number
  altitude?: number
  meanSiderealTime?: string
  apparentSiderealTime?: string
  meanSiderealHours?: number
  apparentSiderealHours?: number
  equationOfTimeMinutes?: number
  sunAltitude?: number
  sunAzimuth?: number
  moonAltitude?: number
  moonAzimuth?: number
  moonIllumination?: number
  offline?: boolean
}
// 每个本地日期的升起、中天、落下数据；对应桌面 AstroCalc 的 RTS 表。
export interface RtsCalendarDay {
  date?: string
  rise?: string
  transit?: string
  set?: string
  riseJD?: number
  transitJD?: number
  setJD?: number
  transitAltitude?: number
  magnitude?: number
  solarElongation?: number
  lunarElongation?: number
  status?: string
}
// 高度/方位角曲线上的一个采样点（t = 距起始时刻的小时数）
export interface AltAzPoint {
  jd?: number
  t?: number
  altitude?: number
  azimuth?: number
  sunAltitude?: number
  moonAltitude?: number
}
// 全年固定时刻高度曲线：与桌面版 Monthly Elevation 使用相同的三日采样。
export interface AnnualElevationPoint {
  jd?: number
  date?: string
  altitude?: number
  azimuth?: number
}
// 月度可见性：每个天文暗夜的目标窗口和月光干扰。
export interface ObservabilityDay {
  date?: string
  bestJD?: number
  peakTime?: string
  maxAltitude?: number
  visibleHours?: number
  darkHours?: number
  moonIllumination?: number
  moonAltitude?: number
}
// 月球距角曲线：目标相对月亮的赤道坐标夹角。
export interface LunarElongationPoint {
  jd?: number
  t?: number
  date?: string
  separation?: number
}
// 双变量行星时间曲线：left 和 right 对应各自选择的物理量。
export interface PlanetTimeSeriesPoint {
  jd?: number
  t?: number
  date?: string
  left?: number
  right?: number
}
// 两个太阳系天体之间的线性距离与表观角距离。
export interface PlanetPairDistancePoint {
  jd?: number
  t?: number
  date?: string
  linearDistance?: number
  angularDistance?: number
}
// 行星计算器条目
export interface PlanetCalcItem {
  name?: string
  englishName?: string
  ra?: string
  dec?: string
  altitude?: number
  azimuth?: number
  magnitude?: number
  distanceAU?: number
  rise?: string
  transit?: string
  set?: string
  illumination?: number
  age?: number
  elongation?: number
  phaseAngle?: number
  phase?: number
  phaseAngleDegrees?: number
  elongationDegrees?: number
  heliocentricDistanceAU?: number
}
// 天象（行星间的合）
export interface PhenomenonItem {
  type?: string
  bodyA?: string
  bodyB?: string
  jd?: number
  date?: string
  separation?: number
  metricLabel?: string
  metricUnit?: string
}
// 日食 / 月食
export interface EclipseItem {
  kind?: string
  type?: string
  occulter?: string
  observerPlanet?: string
  observerPlanetZh?: string
  jd?: number
  date?: string
  magnitude?: number
  saros?: number
  gamma?: number
  pathWidthKm?: number
  durationMin?: number
  centralLat?: number
  centralLng?: number
  localVisible?: boolean
  localMagnitude?: number
  localMax?: string
  localSunAltitude?: number
  localFirstContact?: string
  localLastContact?: string
  localFirstContactLabel?: string
  localLastContactLabel?: string
  localCentralType?: string
  localCentralStart?: string
  localCentralEnd?: string
  penumbralStartJd?: number
  firstContactJd?: number
  secondContactJd?: number
  greatestJd?: number
  thirdContactJd?: number
  lastContactJd?: number
  penumbralEndJd?: number
  penumbralMagnitude?: number
  umbralMagnitude?: number
  localMoonAltitude?: number
  visibility?: string
  note?: string
}
// 行星凌日：接触时刻和可见性均按当前观测星体与地点计算。
export interface PlanetaryTransitItem {
  id?: string
  planet?: string
  observerPlanet?: string
  observerPlanetZh?: string
  jd?: number
  date?: string
  firstContact?: string
  secondContact?: string
  middle?: string
  thirdContact?: string
  lastContact?: string
  firstContactJd?: number
  secondContactJd?: number
  middleJd?: number
  thirdContactJd?: number
  lastContactJd?: number
  firstContactVisible?: boolean
  secondContactVisible?: boolean
  middleVisible?: boolean
  thirdContactVisible?: boolean
  lastContactVisible?: boolean
  magnitude?: number
  minimumSeparation?: number
  durationMin?: number
  observableDurationMin?: number
  localVisible?: boolean
  sunAltitude?: number
  targetAngularDiameterArcsec?: number
  occulterAngularDiameterArcsec?: number
  skyOffsetPositionAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  subSolarLatDeg?: number
  subSolarLonDeg?: number
}
// 行星凌日本地重算（computePlanetaryTransitLocal）。
export interface PlanetaryTransitLocalResult {
  ok?: boolean
  error?: string
  kind?: string
  eventId?: string
  eventKind?: string
  planet?: string
  planetZh?: string
  jd?: number
  middleJd?: number
  geometricTransit?: boolean
  localVisible?: boolean
  localRecompute?: boolean
  magnitude?: number
  sunAltitude?: number
  firstContactJd?: number
  secondContactJd?: number
  middleVisible?: boolean
  thirdContactJd?: number
  lastContactJd?: number
  firstContactVisible?: boolean
  secondContactVisible?: boolean
  thirdContactVisible?: boolean
  lastContactVisible?: boolean
  durationMin?: number
  observableDurationMin?: number
  subSolarLatDeg?: number
  subSolarLonDeg?: number
}
// —— 掩凌事件（阶段 B/C）：卫星凌日/凌月走廊与月掩/小行星掩星预报 ——
export interface OccultationGeoJsonPoint {
  latitude?: number
  longitude?: number
}

export interface OccultationBandGeometryRaw {
  centralPath?: number[][]
  north?: number[][]
  south?: number[][]
  northLimit?: number[][]
  southLimit?: number[][]
  grazeNorth?: number[][]
  grazeSouth?: number[][]
  uncertaintyPolygon?: number[][]
  bestPoint?: OccultationGeoJsonPoint
}

export interface SatelliteTransitLocalResult {
  ok?: boolean
  error?: string
  geometricTransit?: boolean
  aboveHorizon?: boolean
  localVisible?: boolean
  maxJd?: number
  ingressJd?: number
  egressJd?: number
  durationSec?: number
  separationDeg?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  satelliteAltitudeDeg?: number
  satelliteAzimuthDeg?: number
  satelliteRangeKm?: number
  skyOffsetPositionAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyDirectionSource?: string
  satelliteAngularDiameterArcsec?: number
  targetAngularDiameterArcsec?: number
  transitRadiusDeg?: number
  satelliteLit?: boolean
  shadowState?: string
  tleAgeDays?: number
  propagationSource?: string
  oemAvailable?: boolean
  oemActive?: boolean
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
  confidence?: string
  localRecompute?: boolean
  eventId?: string
  eventKind?: string
  elapsedMs?: number
}

export interface SatelliteTransitItem {
  id?: string
  kind?: string
  subtype?: string
  title?: string
  jd?: number
  maxJd?: number
  ingressJd?: number
  egressJd?: number
  observerPlanet?: string
  target?: string
  targetName?: string
  occulter?: string
  satelliteId?: string
  satelliteName?: string
  satelliteEnglishName?: string
  localVisible?: boolean
  bestPoint?: OccultationGeoJsonPoint
  nearestDistanceKm?: number
  durationSec?: number
  angularDiameterArcsec?: number
  separationDeg?: number
  transitRadiusDeg?: number
  targetAngularDiameterArcsec?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  satelliteAltitudeDeg?: number
  satelliteAzimuthDeg?: number
  satelliteSpeedKmS?: number
  satelliteRangeKm?: number
  skyOffsetPositionAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyDirectionSource?: string
  satelliteLit?: boolean
  shadowState?: string
  tleAgeDays?: number
  tleEpoch?: string
  tleEpochJD?: number
  propagationSource?: string
  oemAvailable?: boolean
  oemActive?: boolean
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemValidFromJd?: number
  oemValidUntilJd?: number
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
  oemImportedAt?: string
  diameterM?: number
  sizeKnown?: boolean
  confidence?: string
  supportsLocalRecompute?: boolean
  geometryAvailable?: boolean
  geometry?: OccultationBandGeometryRaw
  local?: SatelliteTransitLocalResult
  source?: Record<string, Object>
  revision?: string
}

export interface SatelliteTransitSourceStatus {
  satelliteId?: string
  name?: string
  tleEpoch?: string
  tleEpochJD?: number
  oemAvailable?: boolean
  oemActiveNow?: boolean
  propagationSourceAtNow?: string
  confidenceAtNow?: string
  oemSource?: string
  oemOriginator?: string
  oemFrame?: string
  oemTimeSystem?: string
  oemValidFromUtc?: string
  oemValidUntilUtc?: string
  oemPoints?: number
  oemSegments?: number
  oemUserImported?: boolean
}

export interface OccultationForecastItem {
  id?: string
  kind?: string
  title?: string
  target?: string
  occulter?: string
  jd?: number
  maxJd?: number
  targetRaDeg?: number
  targetDecDeg?: number
  targetMag?: number
  dropMag?: number
  durationSec?: number
  rank?: number
  uncertaintyKm?: number
  widthKm?: number
  grazeWidthKm?: number
  occulterDiameterKm?: number
  occulterDistanceAu?: number
  occulterRaDeg?: number
  occulterDecDeg?: number
  occulterRaRateDegPerHour?: number
  occulterDecRateDegPerHour?: number
  bestPoint?: OccultationGeoJsonPoint
  centralPath?: number[][]
  northLimit?: number[][]
  southLimit?: number[][]
  grazeNorth?: number[][]
  grazeSouth?: number[][]
  uncertaintyPolygon?: number[][]
  supportsLocalRecompute?: boolean
  geometryAvailable?: boolean
  confidence?: string
  revision?: string
  note?: string
  sourceKind?: string
  targetId?: string
  occulterId?: string
  ingressJd?: number
  egressJd?: number
  separationArcsec?: number
  targetAltitudeDeg?: number
  targetAzimuthDeg?: number
  sunAltitudeDeg?: number
  moonAltitudeDeg?: number
  moonIllumination?: number
  moonElongationDeg?: number
  contactPaDeg?: number
  cuspAngleDeg?: number
  skyTrackPositionAngleDeg?: number
  skyOffsetPositionAngleDeg?: number
  minimumSeparationDeg?: number
  observerAltitudeM?: number
  nearGraze?: boolean
  grazeCandidate?: boolean
  localVisible?: boolean
  subLunarLatDeg?: number
  subLunarLonDeg?: number
  subTargetLatDeg?: number
  subTargetLonDeg?: number
  subSolarLatDeg?: number
  subSolarLonDeg?: number
  dataEpoch?: string
  occulterMag?: number
  occulterName?: string
  occulterAngularDiameterArcsec?: number
  targetAngularDiameterArcsec?: number
  maxDurationSec?: number
  bandWidthKm?: number
  distanceToCenterKm?: number
  inBand?: boolean
  inBandVisible?: boolean
  diameterKnown?: boolean
  diameterSource?: string
  dataEpochAgeDays?: number
}

export interface LocalOccultationPredictSource {
  provider?: string
  product?: string
  version?: string
  license?: string
  attribution?: string
}

export interface LocalOccultationPredictResponse {
  ok?: boolean
  error?: string
  cancelled?: boolean
  pending?: boolean
  progress?: number
  total?: number
  completed?: number
  unit?: string
  kind?: string
  count?: number
  events?: Array<OccultationForecastItem>
  source?: LocalOccultationPredictSource
  revision?: string
  dataEpoch?: string
  limbModel?: string
  elapsedMs?: number
  networkUsed?: boolean
  requestId?: string
  generatedAt?: string
}

export interface OccultationPredictorIndexInfo {
  available?: boolean
  count?: number
  magLimit?: number
  epochJd?: number
  version?: number
  format?: string
  file?: string
  indexVersion?: string
  ephemeris?: string
  limbModel?: string
  knownDiameterCount?: number
  estimatedDiameterCount?: number
  epochJdMin?: number
  epochJdMax?: number
  coverageFromJd?: number
  coverageToJd?: number
  notes?: string
  sha256?: string
  error?: string
  source?: LocalOccultationPredictSource
}

export interface OccultationPredictorStatusResponse {
  ok?: boolean
  error?: string
  networkUsed?: boolean
  lunar?: OccultationPredictorIndexInfo
  sky?: OccultationPredictorIndexInfo
  lunarIndex?: OccultationPredictorIndexInfo
  skyIndex?: OccultationPredictorIndexInfo
  asteroid?: OccultationPredictorIndexInfo
  asteroidPack?: OccultationPredictorIndexInfo
  lunarPlanets?: OccultationPredictorIndexInfo
  planetSatellites?: OccultationPredictorIndexInfo
  planetStars?: OccultationPredictorIndexInfo
}

export interface OccultationForecastLocalResult {
  ok?: boolean
  error?: string
  eventId?: string
  eventKind?: string
  localRecompute?: boolean
  limitedData?: boolean
  supportsLocalRecompute?: boolean
  inBand?: boolean
  bandKnown?: boolean
  inUncertainty?: boolean
  uncertaintyKnown?: boolean
  distanceToCenterKm?: number
  geometricTransit?: boolean
  aboveHorizon?: boolean
  localVisible?: boolean
  maxJd?: number
  ingressJd?: number
  egressJd?: number
  durationSec?: number
  separationDeg?: number
  targetAltitudeDeg?: number
  moonAltitudeDeg?: number
  sunAltitudeDeg?: number
  moonIllumination?: number
  moonElongationDeg?: number
  moonAngularRadiusDeg?: number
  moonLimbModel?: string
  daylightHint?: string
  occulterAngularRadiusDeg?: number
  occulterDiameterKm?: number
  chordKm?: number
  dropMag?: number
  forecastDurationSec?: number
  forecastDropMag?: number
  rank?: number
  note?: string
  elapsedMs?: number
}

export interface OccultationImportFailure {
  index?: number
  id?: string
  reason?: string
}

export interface SatelliteTransitListResponse {
  ok?: boolean
  error?: string
  events?: Array<SatelliteTransitItem>
  satellites?: Array<SatelliteTransitSourceStatus>
  count?: number
  fromJd?: number
  toJd?: number
  elapsedMs?: number
  warnings?: Array<string>
  skippedSatellites?: Array<string>
  skippedNoSizeCount?: number
}

export interface OccultationForecastListResponse {
  ok?: boolean
  error?: string
  revision?: string
  provider?: string
  product?: string
  license?: string
  attribution?: string
  updatedAt?: string
  lastFileName?: string
  count?: number
  total?: number
  events?: Array<OccultationForecastItem>
}

export interface OccultationImportResponse {
  ok?: boolean
  error?: string
  added?: number
  updated?: number
  removed?: number
  unchanged?: number
  failedCount?: number
  total?: number
  remaining?: number
  revision?: string
  provider?: string
  product?: string
  license?: string
  attribution?: string
  updatedAt?: string
  events?: Array<OccultationForecastItem>
  failed?: Array<OccultationImportFailure>
}

export type OccultationContactRole =
  'penumbralStart' | 'exteriorIngress' | 'interiorIngress' | 'disappearance' | 'ingress' |
  'greatest' | 'interiorEgress' | 'egress' | 'exteriorEgress' | 'reappearance' | 'penumbralEnd'

export interface OccultationContact {
  role: OccultationContactRole
  jd: number
  visible?: boolean
  quality?: string
}

export interface OccultationContactSet {
  scope: string
  siteKey?: string
  contacts: Array<OccultationContact>
}

export interface OccultationGenericProbe {
  title: string
  lines: Array<string>
  visible: boolean
  eventId?: string
  kind?: string
  contacts?: Array<OccultationContact>
  eventContacts?: Array<OccultationContact>
  eventKind?: string
  eventSubtype?: string
  siteKey?: string
}

// 月相预报：以月球相对太阳的地心黄经差为准。
export interface MoonPhaseItem {
  phase?: string
  jd?: number
  date?: string
  illumination?: number
  altitude?: number
  azimuth?: number
  rise?: string
  transit?: string
  set?: string
}

// ---- 观测列表（observing list）记录模型 ----
// 已知目标以 englishName 为引擎查找键；自定义目标以 J2000 坐标查找。
// observedAt 是真实世界时间戳（epoch ms）；observedJd 是标记时刻的模拟时间（可缺省）。
export interface ObservingTargetRecord {
  key: string
  englishName: string
  displayName: string
  custom: boolean
  designation: string
  catalogId: string
  objectType: string
  objectTypeI18n: string
  magnitude: number
  constellation: string
  raHours: number
  decDegrees: number
  hasManualCoords: boolean
  coordSource: string
  observedAt: number
  observedAtOffsetMinutes: number
  observedTimeZone: string
  observedJd: number
  // 'live' = 核心 getIsTimeNow() 为真；'simulated' = 星图处于模拟时间。
  observedTimeMode: string
  // 标记已观测时的观测地点快照（旧记录/仅导入目标时为 false）。
  hasObservedLocation: boolean
  observedLatitude: number
  observedLongitude: number
  observedAltitude: number
  observedLocationName: string
  observedPlanet: string
  notes: string
  addedAt: number
  heroImagePath: string
}

// ---- 观测计划 / 观测记录（ObservingPlanner 插件）----
// 与 C++ 命令面 JSON 对齐；计划目标是唯一目标，观测条目可重复。
export interface ObservationPlanTargetSummary {
  observed: boolean
  observationCount: number
  latestJd: number
  latestLocationLine: string
  latestMagnitude: string
  latestNotes: string
  latestEntryId: string
  latestListId: string
  latestListName: string
}

export interface ObservationPlanTarget {
  targetKey: string
  designation: string
  name: string
  nameI18n: string
  type: string
  objtype: string
  catalogId: string
  magnitude: number
  constellation: string
  raHours: number
  decDegrees: number
  hasManualCoords: boolean
  priority: string
  plannedDate: string
  notes: string
  addedAt: number
  summary?: ObservationPlanTargetSummary
}

export interface ObservationPlan {
  id: string
  name: string
  description: string
  creationDate: string
  lastEdit: string
  targets: ObservationPlanTarget[]
}

export interface ObservationLogEntry {
  entryId: string
  designation: string
  name: string
  nameI18n: string
  type: string
  objtype: string
  ra: string
  dec: string
  magnitude: string
  constellation: string
  jd: number
  location: string
  landscapeID: string
  fov: number
  isVisibleMarker: boolean
  notes: string
  timeMode: string
  observedJd: number
  observedAt: number
  locationName: string
  planet: string
  timeZone: string
  // C++ 按 location 的 IANA 时区换算；system_default/LMST/LTST 等无法解析时为空，
  // UI 再回退设备时区显示。
  localTime: string
  // 记录时刻的人造卫星 TLE（ohos.tle 扩展）；两行必须同时存在。
  tleLine1?: string
  tleLine2?: string
}

// 计划目标输入：已有目标可只传 targetKey；新目标至少给 designation/name。
export interface ObservationPlanTargetInput {
  targetKey?: string
  designation?: string
  name?: string
  nameI18n?: string
  type?: string
  objtype?: string
  catalogId?: string
  magnitude?: number
  constellation?: string
  raHours?: number
  decDegrees?: number
  hasManualCoords?: boolean
  priority?: string
  plannedDate?: string
  notes?: string
}

// 记录一次观测的输入；引擎采集字段（jd/location/坐标/FOV/地景）缺省由 C++ 采集。
export interface ObservationRecordInput {
  listId?: string
  target?: ObservationPlanTargetInput
  magnitude?: string
  notes?: string
  jd?: number
  timeMode?: string
  addToPlan?: boolean
  isVisibleMarker?: boolean
}

export interface ObservationLogList {
  id: string
  name: string
  description: string
  creationDate: string
  lastEdit: string
  sorting: string
  entryCount: number
  entries?: ObservationLogEntry[]
}

export interface ObservationPlansResponse extends StellariumBridgeResponse {
  activePlanId?: string
  plans?: ObservationPlan[]
  plan?: ObservationPlan
}

export interface ObservationPlannerStateResponse extends StellariumBridgeResponse {
  activePlanId?: string
  plans?: ObservationPlan[]
  defaultListId?: string
  lists?: ObservationLogList[]
  activeList?: ObservationLogList
  entryCount?: number
}

export interface ObservationListsResponse extends StellariumBridgeResponse {
  defaultListId?: string
  lists?: ObservationLogList[]
  list?: ObservationLogList
}

export interface ObservationEntriesResponse extends StellariumBridgeResponse {
  list?: ObservationLogList
}

export interface ObservationEntryResponse extends StellariumBridgeResponse {
  listId?: string
  entry?: ObservationLogEntry
  summary?: ObservationPlanTargetSummary
  planTargetAdded?: boolean
  warning?: string
}

// 打开记录页即创建的草稿条目；取消时由控制器删除并回滚自动加入的计划目标。
export interface ObservationRecordDraft {
  listId: string
  entry: ObservationLogEntry
  targetKey: string
  planTargetAdded: boolean
}

// 宿主 → 观测页的记录请求：表单直接消费 C++ 在打开时采集的条目快照。
export interface ObservationRecordRequestPayload {
  nonce?: string
  tab?: string
  listId?: string
  entry?: ObservationLogEntry
}

// 宿主 → 观测页的编辑请求：带所属列表，供编辑表单显示固定列表名。
export interface ObservationEditRequestPayload {
  entry?: ObservationLogEntry
  listId?: string
}

export interface ObservationHistoryEntry extends ObservationLogEntry {
  listId: string
  listName: string
}

export interface ObservationHistoryResponse extends StellariumBridgeResponse {
  targetKey?: string
  count?: number
  history?: ObservationHistoryEntry[]
  summary?: ObservationPlanTargetSummary
}

export interface ObservationExportResponse extends StellariumBridgeResponse {
  format?: string
  fileName?: string
  content?: string
}

export interface ObservationImportResponse extends StellariumBridgeResponse {
  mode?: string
  strategy?: string
  importedLists?: number
  importedEntries?: number
  importedDefault?: string
  planTargetsAdded?: number
  planTargetsSkipped?: number
  conflicts?: Record<string, string>[]
}

export interface ObservationMigrationResponse extends StellariumBridgeResponse {
  migrated?: boolean
  planTargetsAdded?: number
  entriesAdded?: number
  historyListId?: string
  backupPath?: string
  reason?: string
}
