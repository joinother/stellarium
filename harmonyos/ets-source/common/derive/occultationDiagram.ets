// 掩凌事件飞掠示意图派生模型（transit-finder 风格：目标圆盘 + 卫星/遮掩体飞掠轨迹）。
// 纯函数：不读写 store、不 import UI/NAPI；供列表右侧图标与详情页题图共用。
// 圆盘视大小按目标角直径与相对角距（目标视半径为单位）自适应缩放；月球显示事发时刻月相。

export interface OccultationDiagramInput {
  kind: string
  targetKind: string
  separationDeg: number
  targetDiameterArcsec: number
  satelliteDiameterArcsec: number
  occulterDiameterArcsec?: number
  localVisible: boolean
  eventJd: number
  skyTrackPaDeg: number
  skyOffsetPaDeg: number
  seed: number
  nightMode?: boolean
}

export interface OccultationDiagramModel {
  skyTop: string
  skyBottom: string
  diskColor: string
  diskShadowColor: string
  glowColor: string
  diskRadiusRatio: number
  trackOffsetRatio: number
  trackAngleDeg: number
  trackColor: string
  markerColor: string
  satelliteMarkerScale: number
  moonIllumination: number
  moonWaxing: boolean
  isLunar: boolean
  isLunarOccultation: boolean
  isPlanetStar: boolean
  isPlanet: boolean
  showStars: boolean
  isTransit: boolean
  isAsteroid: boolean
  targetMarkerColor: string
}

export interface MoonPhaseInfo {
  illumination: number
  waxing: boolean
}

function positiveMod(value: number, base: number): number {
  const m = Math.floor(Math.abs(value)) % base
  return m < 0 ? m + base : m
}

function clampValue(v: number, lo: number, hi: number): number {
  return v < lo ? lo : (v > hi ? hi : v)
}

function normalizeDegValue(deg: number): number {
  let d = deg % 360.0
  if (d < 0.0) d += 360.0
  return d
}

function planetDiskColor(target: string): string {
  if (target === 'jupiter') return '#E3B68B'
  if (target === 'saturn') return '#E9D6A8'
  if (target === 'venus') return '#F2E4C4'
  if (target === 'mars') return '#DE8B6C'
  if (target === 'mercury') return '#B9BEC7'
  return '#E3C49A'
}

function nominalTargetDiameterArcsec(target: string): number {
  if (target === 'sun') return 1920.0
  if (target === 'moon') return 1900.0
  if (target === 'jupiter') return 40.0
  if (target === 'saturn') return 18.0
  if (target === 'venus') return 30.0
  if (target === 'mars') return 15.0
  if (target === 'mercury') return 8.0
  return 0.0
}

// Low-precision (~1-2 degree / a few percent illumination) geocentric phase for the
// event timestamp: enough to show waxing/waning and the illuminated fraction on the icon.
export function moonPhaseAtJd(jd: number): MoonPhaseInfo {
  if (!Number.isFinite(jd) || jd < 2000000.0) {
    return { illumination: 0.5, waxing: true }
  }
  const rad = Math.PI / 180.0
  const d = jd - 2451545.0
  const T = d / 36525.0
  const sunL0 = 280.46646 + 36000.76983 * T + 0.0003032 * T * T
  const sunM = 357.52911 + 35999.05029 * T - 0.0001537 * T * T
  const sunLon = sunL0 + 1.915 * Math.sin(sunM * rad) + 0.020 * Math.sin(2.0 * sunM * rad)
  const moonL = 218.3164477 + 481267.88123421 * T - 0.0015786 * T * T
  const moonD = 297.8501921 + 445267.1114034 * T - 0.0018819 * T * T
  const moonM = 134.9633964 + 477198.8675055 * T + 0.0087414 * T * T
  const moonF = 93.2720950 + 483202.0175233 * T - 0.0036539 * T * T
  const moonLon = moonL + 6.289 * Math.sin(moonM * rad) +
    1.274 * Math.sin((2.0 * moonD - moonM) * rad) +
    0.658 * Math.sin(2.0 * moonD * rad) +
    0.214 * Math.sin(2.0 * moonM * rad) -
    0.186 * Math.sin(sunM * rad) -
    0.114 * Math.sin(2.0 * moonF * rad)
  let elong = (moonLon - sunLon) % 360.0
  if (elong > 180.0) elong -= 360.0
  if (elong < -180.0) elong += 360.0
  const illumination = clampValue((1.0 - Math.cos(elong * rad)) * 0.5, 0.0, 1.0)
  return { illumination: illumination, waxing: elong >= 0.0 }
}

export function occultationDiagramModel(input: OccultationDiagramInput): OccultationDiagramModel {
  const kind = input.kind.trim().toLowerCase()
  const target = input.targetKind.trim().toLowerCase()
  const seed = positiveMod(input.seed, 997)
  const isAsteroid = kind === 'asteroid-occultation'
  const isPlanetStar = kind === 'planet-star-occultation'
  const isPlanetaryTransit = kind === 'planetary-transit'
  const isLunarOccultation = kind === 'lunar-occultation' || kind === 'lunar-planet-occultation'
  const isLunar = isLunarOccultation || target === 'moon' || kind === 'satellite-lunar-transit'
  const isPlanet = isPlanetStar || (!isLunarOccultation && (kind === 'satellite-planet-transit' ||
    kind === 'planet-satellite-occultation' ||
    target === 'jupiter' || target === 'saturn' || target === 'uranus' || target === 'neptune' ||
    target === 'pluto' || target === 'venus' || target === 'mars' || target === 'mercury'))
  const isStar = (isAsteroid || (target === 'star' && !isPlanetStar)) && !isLunarOccultation && !isPlanetStar
  const isSolar = !isLunar && !isPlanet && !isStar
  const occulterDiameter = isLunarOccultation
    ? (input.occulterDiameterArcsec !== undefined && input.occulterDiameterArcsec > 0
      ? input.occulterDiameterArcsec : 1900.0)
    : 0.0
  const occultationMoonRadiusDeg = occulterDiameter > 0.0 ? occulterDiameter / 7200.0 : 0.264
  let planetStarRadiusDeg = 0.004
  if (isPlanetStar) {
    const planetDiameter = input.occulterDiameterArcsec !== undefined && input.occulterDiameterArcsec > 0
      ? input.occulterDiameterArcsec : 25.0
    planetStarRadiusDeg = planetDiameter / 7200.0
  }

  const nominalDiameter = nominalTargetDiameterArcsec(target)
  const actualDiameter = input.targetDiameterArcsec > 0.0 ? input.targetDiameterArcsec : nominalDiameter
  const targetRadiusDeg = actualDiameter > 0.0 ? actualDiameter / 7200.0 : 0.266
  let angularScale = 1.0
  if (!isStar && !isLunarOccultation && !isPlanetStar && nominalDiameter > 0.0 && input.targetDiameterArcsec > 0.0) {
    angularScale = clampValue(Math.sqrt(input.targetDiameterArcsec / nominalDiameter), 0.72, 1.22)
  }

  let rawRatio = 0.35
  let transit = input.localVisible || isPlanetaryTransit
  if (isPlanetStar) {
    if (input.separationDeg >= 0.0 && planetStarRadiusDeg > 0.0) {
      rawRatio = input.separationDeg / planetStarRadiusDeg
      transit = input.separationDeg <= planetStarRadiusDeg * 1.05
    } else {
      rawRatio = 0.42
      transit = true
    }
  } else if (isLunarOccultation) {
    if (input.separationDeg >= 0.0 && occultationMoonRadiusDeg > 0.0) {
      rawRatio = input.separationDeg / occultationMoonRadiusDeg
      transit = input.separationDeg <= occultationMoonRadiusDeg * 1.05
    } else {
      rawRatio = 0.42
      transit = true
    }
  } else if (isAsteroid) {
    rawRatio = 0.18
    transit = true
  } else if (input.separationDeg >= 0.0 && targetRadiusDeg > 0.0) {
    rawRatio = input.separationDeg / targetRadiusDeg
    const satRadiusDeg = input.satelliteDiameterArcsec > 0.0 ? input.satelliteDiameterArcsec / 7200.0 : 0.004
    transit = transit || input.separationDeg <= targetRadiusDeg + satRadiusDeg
  } else {
    rawRatio = input.localVisible ? 0.35 : 1.18
  }
  if (isPlanetaryTransit) {
    transit = true
    if (rawRatio > 1.0) rawRatio = 0.35
  }

  // Relative geometry: keep the target radius as the unit and auto-fit the field of
  // view to the angular separation. Close passes therefore show a smaller target disk
  // with the track near the frame edge, while true transits fill the frame.
  const boundedRatio = rawRatio <= 2.4
    ? rawRatio
    : 2.4 + Math.min(1.1, Math.log2(1.0 + rawRatio - 2.4) * 0.5)
  const viewRadiusUnits = Math.max(1.45, boundedRatio + 0.32)
  let diskRadiusRatio = (0.47 / viewRadiusUnits) * angularScale
  if (isStar) diskRadiusRatio = Math.min(diskRadiusRatio * 0.34, 0.14)

  let satelliteMarkerScale = 1.0
  if (!isStar && input.targetDiameterArcsec > 0.0 && input.satelliteDiameterArcsec > 0.0) {
    const sizeRatio = input.satelliteDiameterArcsec / input.targetDiameterArcsec
    satelliteMarkerScale = clampValue(0.62 + Math.min(0.9, sizeRatio * 20.0), 0.62, 1.45)
  }

  // Unified sky-plane orientation: celestial north up, east left.
  // PA is measured from celestial north through east; screen +x is right, +y is down.
  let trackPa = 90.0
  if (Number.isFinite(input.skyTrackPaDeg) && input.skyTrackPaDeg >= 0.0) {
    trackPa = normalizeDegValue(input.skyTrackPaDeg)
  }
  let offsetPa = normalizeDegValue(trackPa + 90.0)
  let hasOffsetPa = false
  if (Number.isFinite(input.skyOffsetPaDeg) && input.skyOffsetPaDeg >= 0.0) {
    offsetPa = normalizeDegValue(input.skyOffsetPaDeg)
    hasOffsetPa = true
  }
  const trackPaRad = trackPa * Math.PI / 180.0
  const offsetPaRad = offsetPa * Math.PI / 180.0
  const screenVelX = -Math.sin(trackPaRad)
  const screenVelY = -Math.cos(trackPaRad)
  const screenTrackAngleDeg = normalizeDegValue(Math.atan2(screenVelY, screenVelX) * 180.0 / Math.PI)
  let side = Math.sin(trackPaRad - offsetPaRad) >= 0.0 ? 1.0 : -1.0
  if (hasOffsetPa && Math.abs(Math.sin(trackPaRad - offsetPaRad)) < 0.05) {
    // Degenerate near-radial offset vector: fall back to the normal's fixed side.
    side = 1.0
  }

  let phase: MoonPhaseInfo = { illumination: 0.5, waxing: true }
  if (isLunar) phase = moonPhaseAtJd(input.eventJd)

  let skyTop = '#5053A8'
  let skyBottom = '#2B2C66'
  let diskColor = '#FFF7A6'
  let diskShadowColor = '#2B2C66'
  let glowColor = 'rgba(255,244,150,0.22)'
  if (isStar) {
    skyTop = '#10183A'
    skyBottom = '#080D1F'
    diskColor = '#FFF2B0'
    diskShadowColor = '#080D1F'
    glowColor = 'rgba(255,242,176,0.28)'
  } else if (isLunar) {
    skyTop = '#1D2744'
    skyBottom = '#0D1224'
    diskColor = '#E7EDF8'
    diskShadowColor = '#2B3552'
    glowColor = 'rgba(200,215,245,0.08)'
  } else if (isPlanet) {
    skyTop = '#23274B'
    skyBottom = '#11142A'
    diskColor = planetDiskColor(target)
    diskShadowColor = '#11142A'
    glowColor = 'rgba(255,230,190,0.16)'
  }
  if (input.nightMode === true) {
    skyTop = '#2A0A0A'
    skyBottom = '#120303'
    diskShadowColor = '#1A0606'
    glowColor = 'rgba(255,80,50,0.18)'
    diskColor = isLunar ? '#D8705E' : (isPlanet ? '#D97858' : (isAsteroid ? '#A85C7E' : '#FF9470'))
  }

  const markerColor = input.nightMode === true ? '#FF8A70' : '#F8FAFF'
  const targetMarkerColor = isLunarOccultation
    ? (target === 'star' ? (input.nightMode === true ? '#FFE1B0' : '#FFF4C2') : planetDiskColor(target))
    : (isPlanetStar ? (input.nightMode === true ? '#FFE1B0' : '#FFF4C2') : markerColor)
  return {
    skyTop: skyTop,
    skyBottom: skyBottom,
    diskColor: diskColor,
    diskShadowColor: diskShadowColor,
    glowColor: glowColor,
    diskRadiusRatio: diskRadiusRatio,
    trackOffsetRatio: boundedRatio * side,
    trackAngleDeg: screenTrackAngleDeg,
    trackColor: input.nightMode === true ? 'rgba(255,130,104,0.86)' : 'rgba(232,236,255,0.82)',
    markerColor: markerColor,
    satelliteMarkerScale: satelliteMarkerScale,
    moonIllumination: isLunar ? phase.illumination : 0.5,
    moonWaxing: isLunar ? phase.waxing : true,
    isLunar: isLunar,
    isLunarOccultation: isLunarOccultation,
    isPlanetStar: isPlanetStar,
    isPlanet: isPlanet,
    showStars: isLunar || !isSolar,
    isTransit: transit,
    isAsteroid: isAsteroid,
    targetMarkerColor: targetMarkerColor
  }
}
