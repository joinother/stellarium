// 掩凌事件全屏地图覆盖物派生（阶段 B/C 纯模块）。
// 输入统一 OccultationEvent（含 bands/geometry），输出与地图组件无关的多边形/折线/标记
// 与筛选/图层计划；不读写 store、不发桥、不 import UI/NAPI。
import { OccultationEvent, OccultationGeoPoint } from './occultationEvents'

export interface OccultationOverlayPolygon {
  id: string
  points: Array<OccultationGeoPoint>
  fillColor: string
  strokeColor: string
  strokeWidth: number
  layer: string
}

export interface OccultationOverlayPolyline {
  id: string
  points: Array<OccultationGeoPoint>
  color: string
  width: number
  dashed: boolean
  layer: string
}

export interface OccultationOverlayMarker {
  id: string
  point: OccultationGeoPoint
  kind: string
  label: string
}

export interface OccultationMapLayerFlags {
  centerlines: boolean
  bounds: boolean
  uncertainty: boolean
  dayNight: boolean
}

export interface OccultationMapOverlay {
  title: string
  subtitle: string
  selectedEventId: string
  selectedIndex: number
  selectedJd: number
  eventCount: number
  filter: string
  activeLayers: Array<string>
  focus?: OccultationGeoPoint
  zoom: number
  observerRadiusKm: number
  polygons: Array<OccultationOverlayPolygon>
  polylines: Array<OccultationOverlayPolyline>
  markers: Array<OccultationOverlayMarker>
  terminator: Array<OccultationOverlayPolyline>
  legend: string
  empty: boolean
}

export interface OccultationMapColors {
  fill: string
  selectedFill: string
  stroke: string
  line: string
}

export function defaultOccultationMapLayerFlags(): OccultationMapLayerFlags {
  return { centerlines: true, bounds: true, uncertainty: true, dayNight: true }
}

export function occultationMapColors(kind: string): OccultationMapColors {
  if (kind === 'lunar-occultation' || kind === 'lunar-planet-occultation' ||
    kind === 'lunar-eclipse' || kind === 'satellite-lunar-transit') {
    return {
      fill: '#264FA8FF',
      selectedFill: '#554FA8FF',
      stroke: '#CC9ADBFF',
      line: '#9ADBFF'
    }
  }
  if (kind === 'asteroid-occultation') {
    return {
      fill: '#269B7BFF',
      selectedFill: '#559B7BFF',
      stroke: '#CCB58CFF',
      line: '#B58CFF'
    }
  }
  if (kind === 'satellite-planet-transit' || kind === 'planet-satellite-occultation') {
    return {
      fill: '#26FFD166',
      selectedFill: '#55FFD166',
      stroke: '#CCFFE082',
      line: '#FFD166'
    }
  }
  return {
    fill: '#26FF8C42',
    selectedFill: '#55FF8C42',
    stroke: '#CCFFD27A',
    line: '#FFD27A'
  }
}

export function occultationEventFilterMatches(event: OccultationEvent, filter: string): boolean {
  const clean = filter.trim().toLowerCase()
  if (clean.length === 0 || clean === 'all') return true
  if (clean === 'solar') {
    return event.kind === 'satellite-solar-transit' || event.kind === 'solar-eclipse' || event.kind === 'planetary-transit'
  }
  if (clean === 'lunar') {
    return event.kind === 'satellite-lunar-transit' || event.kind === 'lunar-occultation' ||
      event.kind === 'lunar-planet-occultation' || event.kind === 'lunar-eclipse'
  }
  if (clean === 'asteroid') return event.kind === 'asteroid-occultation'
  if (clean === 'planet') {
    return event.kind === 'satellite-planet-transit' || event.kind === 'planet-satellite-occultation'
  }
  return true
}

interface OccultationBandPoints {
  center: Array<OccultationGeoPoint>
  north: Array<OccultationGeoPoint>
  south: Array<OccultationGeoPoint>
  grazeNorth: Array<OccultationGeoPoint>
  grazeSouth: Array<OccultationGeoPoint>
  uncertainty: Array<OccultationGeoPoint>
}

function eventBandPoints(event: OccultationEvent): OccultationBandPoints {
  const bands = event.bands
  if (bands !== undefined) {
    return {
      center: bands.centralPath,
      north: bands.north,
      south: bands.south,
      grazeNorth: bands.grazeNorth,
      grazeSouth: bands.grazeSouth,
      uncertainty: bands.uncertaintyPolygon
    }
  }
  const geometry = event.geometry
  if (geometry !== undefined) {
    return {
      center: geometry.centralPath,
      north: geometry.centralNorth,
      south: geometry.centralSouth,
      grazeNorth: [],
      grazeSouth: [],
      uncertainty: []
    }
  }
  return { center: [], north: [], south: [], grazeNorth: [], grazeSouth: [], uncertainty: [] }
}

function ringFromBand(north: Array<OccultationGeoPoint>, south: Array<OccultationGeoPoint>): Array<OccultationGeoPoint> {
  const ring: Array<OccultationGeoPoint> = []
  for (let i = 0; i < north.length; i++) ring.push(north[i])
  for (let i = south.length - 1; i >= 0; i--) ring.push(south[i])
  return ring
}

function clipRingHalfPlane(ring: Array<OccultationGeoPoint>, bound: number,
  keepLess: boolean): Array<OccultationGeoPoint> {
  const out: Array<OccultationGeoPoint> = []
  if (ring.length < 3) return out
  for (let i = 0; i < ring.length; i++) {
    const cur = ring[i]
    const prev = ring[(i + ring.length - 1) % ring.length]
    const curInside = keepLess ? cur.longitude <= bound : cur.longitude >= bound
    const prevInside = keepLess ? prev.longitude <= bound : prev.longitude >= bound
    if (curInside !== prevInside) {
      const denom = cur.longitude - prev.longitude
      const t = Math.abs(denom) > 1e-12 ? (bound - prev.longitude) / denom : 0.5
      out.push({
        latitude: prev.latitude + (cur.latitude - prev.latitude) * Math.max(0, Math.min(1, t)),
        longitude: bound
      })
    }
    if (curInside) out.push(cur)
  }
  return out
}

// Split a closed polygon/band ring at the antimeridian using longitudinal clipping.
// The previous single-pass splitter broke dateline-crossing bands (e.g. the ISS pass)
// into open strips; map SDKs then closed each strip with long chords, producing huge
// overlapping fills and stray edges. Clipping produces properly closed polygons on
// both sides of +/-180 instead.
export function splitOccultationRingAtDateline(
  points: Array<OccultationGeoPoint>): Array<Array<OccultationGeoPoint>> {
  if (points.length < 3) return points.length > 0 ? [points] : []
  let hasWrap = false
  for (let i = 0; i < points.length; i++) {
    const next = points[(i + 1) % points.length]
    if (Math.abs(next.longitude - points[i].longitude) > 90) {
      hasWrap = true
      break
    }
  }
  if (!hasWrap) return [points]
  const unwrapped: Array<OccultationGeoPoint> = []
  let prevX = points[0].longitude
  unwrapped.push({ latitude: points[0].latitude, longitude: prevX })
  let minX = prevX
  let maxX = prevX
  for (let i = 1; i < points.length; i++) {
    let x = points[i].longitude
    while (x - prevX > 180) x -= 360
    while (x - prevX < -180) x += 360
    prevX = x
    if (x < minX) minX = x
    if (x > maxX) maxX = x
    unwrapped.push({ latitude: points[i].latitude, longitude: x })
  }
  const kMin = Math.floor((minX + 180) / 360)
  const kMax = Math.floor((maxX + 180) / 360)
  const parts: Array<Array<OccultationGeoPoint>> = []
  for (let k = kMin; k <= kMax; k++) {
    const lower = -180 + 360 * k
    const upper = 180 + 360 * k
    let clipped = clipRingHalfPlane(unwrapped, upper, true)
    clipped = clipRingHalfPlane(clipped, lower, false)
    if (clipped.length < 3) continue
    const shifted: Array<OccultationGeoPoint> = []
    let prevLon = NaN
    let prevLat = NaN
    for (let i = 0; i < clipped.length; i++) {
      const p = clipped[i]
      if (Number.isFinite(prevLon) && Math.abs(p.longitude - prevLon) < 1e-9 &&
        Math.abs(p.latitude - prevLat) < 1e-9) continue
      prevLon = p.longitude
      prevLat = p.latitude
      shifted.push({ latitude: p.latitude, longitude: p.longitude - 360 * k })
    }
    if (shifted.length >= 3) parts.push(shifted)
  }
  return parts.length > 0 ? parts : [points]
}

export function occultationDayNightTerminator(jd: number): Array<OccultationGeoPoint> {
  if (!Number.isFinite(jd) || jd <= 0) return []
  const d = jd - 2451545.0
  const rad = Math.PI / 180
  const meanLon = (280.460 + 0.9856474 * d) * rad
  const g = (357.528 + 0.9856003 * d) * rad
  const eclLon = meanLon + (1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * rad
  const eps = (23.439 - 0.0000004 * d) * rad
  const dec = Math.asin(Math.sin(eps) * Math.sin(eclLon))
  const ra = Math.atan2(Math.cos(eps) * Math.sin(eclLon), Math.cos(eclLon))
  const gmstDeg = (280.46061837 + 360.98564736629 * d) % 360
  const raDeg = ((ra / rad) + 360) % 360
  const points: Array<OccultationGeoPoint> = []
  const denom = Math.sin(dec)
  if (Math.abs(denom) < 1e-4) return points
  for (let lon = -180; lon <= 180; lon += 5) {
    const hourAngle = (gmstDeg + lon - raDeg) * rad
    const lat = Math.atan2(-Math.cos(hourAngle) * Math.cos(dec), denom) / rad
    points.push({ latitude: Math.max(-84, Math.min(84, lat)), longitude: lon })
  }
  return points
}

// Approximate the lunar visible hemisphere on the equirectangular map as a
// circle of angular radius 90 deg around the sub-lunar point. Points are kept
// inside +/-89.5 deg latitude so the polygon stays closed on screen.
export function occultationVisibleHemisphere(subLunarLatDeg: number, subLunarLonDeg: number,
  radiusDeg: number = 89.5, segments: number = 72): Array<OccultationGeoPoint> {
  const deg2rad = Math.PI / 180
  const lat1 = subLunarLatDeg * deg2rad
  const lon1 = subLunarLonDeg * deg2rad
  const angDist = Math.max(0.1, Math.min(179.0, radiusDeg)) * deg2rad
  const sinLat1 = Math.sin(lat1)
  const cosLat1 = Math.cos(lat1)
  const sinD = Math.sin(angDist)
  const cosD = Math.cos(angDist)
  const pts: Array<OccultationGeoPoint> = []
  for (let i = 0; i < segments; i++) {
    const brng = (i / segments) * Math.PI * 2
    const lat2 = Math.asin(Math.max(-1, Math.min(1,
      sinLat1 * cosD + cosLat1 * sinD * Math.cos(brng))))
    const lon2 = lon1 + Math.atan2(Math.sin(brng) * sinD * cosLat1,
      cosD - sinLat1 * Math.sin(lat2))
    let lonDeg = lon2 / deg2rad
    while (lonDeg > 180) lonDeg -= 360
    while (lonDeg < -180) lonDeg += 360
    pts.push({
      latitude: Math.max(-89.5, Math.min(89.5, lat2 / deg2rad)),
      longitude: lonDeg
    })
  }
  return pts
}

export function occultationMapOverlay(events: Array<OccultationEvent>, selectedId: string,
  filter: string, flags: OccultationMapLayerFlags, language: string = 'zh',
  observerRadiusKm: number = 0): OccultationMapOverlay {
  const zh = language.toLowerCase().startsWith('zh')
  const visible: Array<OccultationEvent> = []
  const selectedOnly = filter.trim().toLowerCase() === 'selected'
  for (let i = 0; i < events.length; i++) {
    if (selectedOnly) {
      if (events[i].id === selectedId) visible.push(events[i])
    } else if (occultationEventFilterMatches(events[i], filter)) {
      visible.push(events[i])
    }
  }
  // Overlay budget: keep the selected event and cap the number of bands drawn.
  if (visible.length > 30) {
    const trimmed: Array<OccultationEvent> = []
    let keptSelected = false
    for (let i = 0; i < visible.length && trimmed.length < 30; i++) {
      if (visible[i].id === selectedId) {
        keptSelected = true
        trimmed.push(visible[i])
      }
    }
    for (let i = 0; i < visible.length && trimmed.length < 30; i++) {
      if (keptSelected && visible[i].id === selectedId) continue
      trimmed.push(visible[i])
    }
    visible.length = 0
    for (let i = 0; i < trimmed.length; i++) visible.push(trimmed[i])
  }
  let selected: OccultationEvent | undefined = undefined
  for (let i = 0; i < visible.length; i++) {
    if (visible[i].id === selectedId) {
      selected = visible[i]
      break
    }
  }
  if (selected === undefined && visible.length > 0) selected = visible[0]
  const selectedEventId = selected !== undefined ? selected.id : ''
  let selectedIndex = 0
  if (selected !== undefined) {
    for (let i = 0; i < visible.length; i++) {
      if (visible[i].id === selected.id) {
        selectedIndex = i + 1
        break
      }
    }
  }
  const polygons: Array<OccultationOverlayPolygon> = []
  const polylines: Array<OccultationOverlayPolyline> = []
  const markers: Array<OccultationOverlayMarker> = []
  const terminator: Array<OccultationOverlayPolyline> = []
  const activeLayers: Array<string> = []
  if (visible.length > 0) activeLayers.push('bands')
  if (flags.centerlines) activeLayers.push('centerline')
  if (flags.bounds) activeLayers.push('bounds')
  if (flags.uncertainty) activeLayers.push('uncertainty')
  if (flags.dayNight) activeLayers.push('dayNight')
  activeLayers.push('observer')

  for (let i = 0; i < visible.length; i++) {
    const event = visible[i]
    const isSelected = selectedEventId.length > 0 && event.id === selectedEventId
    const colors = occultationMapColors(event.kind)
    const band = eventBandPoints(event)
    if (band.north.length >= 2 && band.south.length >= 2) {
      const parts = splitOccultationRingAtDateline(ringFromBand(band.north, band.south))
      for (let pi = 0; pi < parts.length; pi++) {
        polygons.push({
          id: 'band-' + event.id + (pi > 0 ? '-' + pi.toString() : ''),
          points: parts[pi],
          fillColor: isSelected ? colors.selectedFill : colors.fill,
          // Bounds are drawn once by the explicit north/south limit polylines;
          // stroking the fill polygon as well produced two nearly coincident
          // lines along each limit that only separated at high zoom.
          strokeColor: '00000000',
          strokeWidth: 0,
          layer: 'bands'
        })
      }
    }
    if (flags.uncertainty && band.uncertainty.length >= 3) {
      polygons.push({
        id: 'uncertainty-' + event.id,
        points: band.uncertainty,
        fillColor: isSelected ? '#289B7BFF' : '#149B7BFF',
        strokeColor: isSelected ? '#CCB58CFF' : '#66B58CFF',
        strokeWidth: isSelected ? 1.5 : 1,
        layer: 'uncertainty'
      })
    }
    if (!isSelected) continue
    if (flags.centerlines && band.center.length >= 2) {
      polylines.push({
        id: 'center-' + event.id,
        points: band.center,
        color: colors.line,
        width: 4,
        dashed: false,
        layer: 'centerline'
      })
    }
    if (flags.bounds) {
      if (band.north.length >= 2) {
        polylines.push({
          id: 'north-' + event.id,
          points: band.north,
          color: colors.stroke,
          width: 2,
          dashed: true,
          layer: 'bounds'
        })
      }
      if (band.south.length >= 2) {
        polylines.push({
          id: 'south-' + event.id,
          points: band.south,
          color: colors.stroke,
          width: 2,
          dashed: true,
          layer: 'bounds'
        })
      }
      if (band.grazeNorth.length >= 2) {
        polylines.push({
          id: 'graze-n-' + event.id,
          points: band.grazeNorth,
          color: '#FFFFE082',
          width: 2,
          dashed: true,
          layer: 'bounds'
        })
      }
      if (band.grazeSouth.length >= 2) {
        polylines.push({
          id: 'graze-s-' + event.id,
          points: band.grazeSouth,
          color: '#FFFFE082',
          width: 2,
          dashed: true,
          layer: 'bounds'
        })
      }
    }
    // Satellite transit maps intentionally omit the legacy golden best-point
    // concentric markers: the current site is represented by the configured
    // visible-radius ring instead of ambiguous double circles.
    if (event.bestPoint !== undefined && !event.kind.startsWith('satellite-')) {
      markers.push({
        id: 'best-' + event.id,
        point: event.bestPoint,
        kind: 'best',
        label: event.title
      })
    }
  }

  if (flags.dayNight && selected !== undefined &&
    (selected.kind === 'lunar-occultation' || selected.kind === 'lunar-planet-occultation') &&
    selected.subLunarLatDeg !== undefined && selected.subLunarLonDeg !== undefined &&
    Number.isFinite(selected.subLunarLatDeg) && Number.isFinite(selected.subLunarLonDeg)) {
    const hemisphere = occultationVisibleHemisphere(selected.subLunarLatDeg, selected.subLunarLonDeg)
    if (hemisphere.length >= 3) {
      polygons.push({
        id: 'visible-hemisphere-' + selected.id,
        points: hemisphere,
        fillColor: '#146D8CFF',
        strokeColor: '#6689B8FF',
        strokeWidth: 1,
        layer: 'dayNight'
      })
    }
  }
  if (flags.dayNight && selected !== undefined &&
    (selected.kind === 'satellite-lunar-transit' || selected.kind === 'lunar-occultation' ||
      selected.kind === 'lunar-planet-occultation' || selected.kind === 'lunar-eclipse')) {
    const termPath = occultationDayNightTerminator(selected.jdUtc)
    if (termPath.length >= 2) {
      terminator.push({
        id: 'terminator-' + selected.id,
        points: termPath,
        color: '#99FFD166',
        width: 1.5,
        dashed: true,
        layer: 'dayNight'
      })
    }
  }

  let focus: OccultationGeoPoint | undefined = undefined
  if (selected !== undefined) {
    if (selected.bestPoint !== undefined) focus = selected.bestPoint
    else {
      const band = eventBandPoints(selected)
      if (band.center.length > 0) focus = band.center[Math.floor(band.center.length / 2)]
      else if (band.north.length > 0) focus = band.north[Math.floor(band.north.length / 2)]
      else if (band.uncertainty.length > 0) focus = band.uncertainty[Math.floor(band.uncertainty.length / 2)]
    }
  }
  const title = selected !== undefined
    ? selected.title
    : (zh ? '掩凌地图' : 'Occultation map')
  const subtitle = selected !== undefined && visible.length > 0
    ? (selectedIndex.toString() + ' / ' + visible.length.toString())
    : (zh ? '无事件' : 'No events')
  const radiusKm = Number.isFinite(observerRadiusKm) && observerRadiusKm > 0 ? observerRadiusKm : 0
  const isSatelliteSelected = selected !== undefined && selected.kind.startsWith('satellite-')
  const satelliteZoom = radiusKm > 0
    ? Math.max(3.2, Math.min(10, 5.9 - Math.log2(radiusKm / 50)))
    : 3.2
  const radiusLegend = radiusKm > 0
    ? (zh ? ' · 品红圈=当前搜索半径' : ' · Magenta = search radius')
    : ''
  const legend = zh
    ? '橙=太阳事件 · 蓝=月球事件 · 黄=行星事件 · 紫=小行星掩星 · 虚线=界限/不确定区 · 蓝点=观测点' + radiusLegend
    : 'Orange = solar · Blue = lunar · Yellow = planet · Purple = asteroid · Dashed = limits/uncertainty · Blue dot = observer' + radiusLegend
  return {
    title: title,
    subtitle: subtitle,
    selectedEventId: selectedEventId,
    selectedIndex: selectedIndex,
    selectedJd: selected !== undefined && Number.isFinite(selected.jdUtc) ? selected.jdUtc : 0,
    eventCount: visible.length,
    filter: filter,
    activeLayers: activeLayers,
    focus: focus,
    zoom: isSatelliteSelected ? satelliteZoom : 2.8,
    observerRadiusKm: radiusKm,
    polygons: polygons,
    polylines: polylines,
    markers: markers,
    terminator: terminator,
    legend: legend,
    empty: visible.length === 0
  }
}

export function occultationKindLabel(kind: string, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (kind === 'satellite-solar-transit') return zh ? '卫星凌日' : 'Satellite solar transit'
  if (kind === 'satellite-lunar-transit') return zh ? '卫星凌月' : 'Satellite lunar transit'
  if (kind === 'satellite-planet-transit') return zh ? '卫星凌行星' : 'Satellite planet transit'
  if (kind === 'lunar-occultation') return zh ? '月掩星' : 'Lunar occultation'
  if (kind === 'lunar-planet-occultation') return zh ? '月掩行星' : 'Lunar planet occultation'
  if (kind === 'planet-satellite-occultation') return zh ? '行星掩卫星' : 'Planet-satellite occultation'
  if (kind === 'asteroid-occultation') return zh ? '小行星掩星' : 'Asteroid occultation'
  if (kind === 'solar-eclipse') return zh ? '日食' : 'Solar eclipse'
  if (kind === 'lunar-eclipse') return zh ? '月食' : 'Lunar eclipse'
  if (kind === 'planetary-transit') return zh ? '行星凌日' : 'Planetary transit'
  return kind
}

export function occultationConfidenceLabel(confidence: string, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  const clean = confidence.trim().toLowerCase()
  if (clean === 'high') return zh ? '高置信度' : 'High confidence'
  if (clean === 'medium') return zh ? '中置信度' : 'Medium confidence'
  if (clean === 'low') return zh ? '低置信度' : 'Low confidence'
  if (clean === 'stale') return zh ? '已过期（仅供参考）' : 'Stale (reference only)'
  return clean.length > 0 ? clean : (zh ? '置信度未知' : 'Unknown confidence')
}
