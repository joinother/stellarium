// 掩凌事件全屏地图覆盖物派生（阶段 B/C 纯模块）。
// 输入统一 OccultationEvent（含 bands/geometry），输出与地图组件无关的多边形/折线/标记
// 与筛选/图层计划；不读写 store、不发桥、不 import UI/NAPI。
import { OccultationContact } from '../../pages/StellariumTypes'
import { OccultationEvent, OccultationGeoPoint } from './occultationEvents'
import { buildVisibleHemisphereLayer, GeoPoint } from './sphericalField'

export interface OccultationOverlayPolygon {
  id: string
  points: Array<OccultationGeoPoint>
  fillColor: string
  strokeColor: string
  strokeWidth: number
  layer: string
  geodesic: boolean
  zIndex: number
}

export interface OccultationOverlayPolyline {
  id: string
  points: Array<OccultationGeoPoint>
  color: string
  width: number
  dashed: boolean
  layer: string
  geodesic: boolean
  zIndex: number
}

export interface OccultationOverlayMarker {
  id: string
  point: OccultationGeoPoint
  kind: string
  label: string
  layer: string
  zIndex: number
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
  selectedEventKind: string
  selectedEventSubtype: string
  selectedContacts?: Array<OccultationContact>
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
  if (kind === 'satellite-planet-transit' || kind === 'planet-satellite-occultation' ||
    kind === 'planet-star-occultation') {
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
    return event.kind === 'satellite-planet-transit' || event.kind === 'planet-satellite-occultation' ||
      event.kind === 'planet-star-occultation' || event.kind === 'planetary-transit'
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

function geoLonDelta(a: number, b: number): number {
  let d = a - b
  while (d > 180) d -= 360
  while (d < -180) d += 360
  return d
}

function geoPointDistanceDeg(a: OccultationGeoPoint, b: OccultationGeoPoint): number {
  const dLat = a.latitude - b.latitude
  const dLon = geoLonDelta(a.longitude, b.longitude)
  return Math.sqrt(dLat * dLat + dLon * dLon)
}

interface PairedBandBounds {
  north: Array<OccultationGeoPoint>
  south: Array<OccultationGeoPoint>
}

// 带形南北界必须等长且同向；若南界方向相反则翻转副本，长度不一致时拒绝绘制带形，
// 避免把错位/反向边界缝合成大范围错误填充。
function pairBandBounds(north: Array<OccultationGeoPoint>,
  south: Array<OccultationGeoPoint>): PairedBandBounds | undefined {
  if (north.length < 2 || south.length < 2 || north.length !== south.length) return undefined
  const last = north.length - 1
  const sameOrder = geoPointDistanceDeg(north[0], south[0]) + geoPointDistanceDeg(north[last], south[last])
  const crossOrder = geoPointDistanceDeg(north[0], south[last]) + geoPointDistanceDeg(north[last], south[0])
  const southAligned: Array<OccultationGeoPoint> = []
  if (crossOrder + 1e-6 < sameOrder) {
    for (let i = south.length - 1; i >= 0; i--) {
      southAligned.push({ latitude: south[i].latitude, longitude: south[i].longitude })
    }
  } else {
    for (let i = 0; i < south.length; i++) {
      southAligned.push({ latitude: south[i].latitude, longitude: south[i].longitude })
    }
  }
  return { north: north, south: southAligned }
}

function ringFromBand(north: Array<OccultationGeoPoint>, south: Array<OccultationGeoPoint>): Array<OccultationGeoPoint> {
  const ring: Array<OccultationGeoPoint> = []
  for (let i = 0; i < north.length; i++) ring.push(north[i])
  for (let i = south.length - 1; i >= 0; i--) ring.push(south[i])
  return ring
}

function toGeoPointArray(points: Array<GeoPoint>): Array<OccultationGeoPoint> {
  const out: Array<OccultationGeoPoint> = []
  for (let i = 0; i < points.length; i++) {
    out.push({ latitude: points[i].latitude, longitude: points[i].longitude })
  }
  return out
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

interface GeodesicVector3 {
  x: number
  y: number
  z: number
}

function latLonToUnitVector(p: OccultationGeoPoint): GeodesicVector3 {
  const latRad = p.latitude * Math.PI / 180
  const lonRad = p.longitude * Math.PI / 180
  const cosLat = Math.cos(latRad)
  return {
    x: cosLat * Math.cos(lonRad),
    y: cosLat * Math.sin(lonRad),
    z: Math.sin(latRad)
  }
}

function geodesicArcDegrees(a: OccultationGeoPoint, b: OccultationGeoPoint): number {
  const lat1 = a.latitude * Math.PI / 180
  const lat2 = b.latitude * Math.PI / 180
  const dLat = lat2 - lat1
  const dLon = (b.longitude - a.longitude) * Math.PI / 180
  const sinLat = Math.sin(dLat / 2)
  const sinLon = Math.sin(dLon / 2)
  const h = Math.max(0, Math.min(1, sinLat * sinLat + Math.cos(lat1) * Math.cos(lat2) * sinLon * sinLon))
  return 2 * Math.asin(Math.sqrt(h)) * 180 / Math.PI
}

function interpolateGeodesic(a: OccultationGeoPoint, b: OccultationGeoPoint, t: number): OccultationGeoPoint {
  const va = latLonToUnitVector(a)
  const vb = latLonToUnitVector(b)
  const dot = Math.max(-1, Math.min(1, va.x * vb.x + va.y * vb.y + va.z * vb.z))
  const omega = Math.acos(dot)
  let x = 0
  let y = 0
  let z = 0
  if (omega < 1e-7) {
    x = va.x + (vb.x - va.x) * t
    y = va.y + (vb.y - va.y) * t
    z = va.z + (vb.z - va.z) * t
  } else {
    const sinOmega = Math.sin(omega)
    const f0 = Math.sin((1 - t) * omega) / sinOmega
    const f1 = Math.sin(t * omega) / sinOmega
    x = f0 * va.x + f1 * vb.x
    y = f0 * va.y + f1 * vb.y
    z = f0 * va.z + f1 * vb.z
  }
  const norm = Math.sqrt(x * x + y * y + z * z)
  if (norm < 1e-12) return { latitude: t <= 0.5 ? a.latitude : b.latitude, longitude: t <= 0.5 ? a.longitude : b.longitude }
  x /= norm
  y /= norm
  z /= norm
  return {
    latitude: Math.asin(Math.max(-1, Math.min(1, z))) * 180 / Math.PI,
    longitude: Math.atan2(y, x) * 180 / Math.PI
  }
}

// Split a dashed map path into short runs. When the source line is drawn with
// geodesic=true, interpolation MUST follow the great-circle arc between source
// vertices: linear lat/lon interpolation is up to ~0.4 km off on a 2° segment,
// which is huge compared with a narrow satellite-planet transit band (~tens of
// metres) and makes the dashed bounds visibly drift away from the filled band.
export function dashedGeodesicRuns(points: Array<OccultationGeoPoint>, geodesic: boolean,
  dashDeg: number = 2.0, gapDeg: number = 1.4): Array<Array<OccultationGeoPoint>> {
  const runs: Array<Array<OccultationGeoPoint>> = []
  if (points.length < 2) return runs
  let current: Array<OccultationGeoPoint> = []
  let drawing = true
  let remaining = dashDeg
  for (let i = 0; i < points.length - 1; i++) {
    const a = points[i]
    const b = points[i + 1]
    let segLen = 0
    if (geodesic) {
      segLen = geodesicArcDegrees(a, b)
    } else {
      const dLat = b.latitude - a.latitude
      const dLon = b.longitude - a.longitude
      segLen = Math.sqrt(dLat * dLat + dLon * dLon)
    }
    if (segLen < 1e-6) continue
    if (drawing && current.length === 0) {
      current.push({ latitude: a.latitude, longitude: a.longitude })
    }
    let pos = 0
    let guard = 0
    while (pos < segLen - 1e-6 && guard < 4000) {
      guard++
      const step = Math.min(remaining, segLen - pos)
      pos += step
      remaining -= step
      const t = segLen > 1e-9 ? pos / segLen : 1
      const p: OccultationGeoPoint = geodesic
        ? interpolateGeodesic(a, b, t)
        : {
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t
          }
      if (drawing) current.push(p)
      if (remaining <= 1e-6) {
        if (drawing) {
          if (current.length >= 2) runs.push(current)
          current = []
        }
        drawing = !drawing
        remaining = drawing ? dashDeg : gapDeg
        if (drawing && pos < segLen - 1e-6) {
          current.push({ latitude: p.latitude, longitude: p.longitude })
        }
      }
    }
  }
  if (drawing && current.length >= 2) runs.push(current)
  return runs
}

export function splitOccultationPathAtDateline(points: Array<OccultationGeoPoint>): Array<Array<OccultationGeoPoint>> {
  const parts: Array<Array<OccultationGeoPoint>> = []
  let current: Array<OccultationGeoPoint> = []
  for (let i = 0; i < points.length; i++) {
    const cur = points[i]
    if (current.length > 0) {
      const prev = current[current.length - 1]
      if (Math.abs(cur.longitude - prev.longitude) > 180) {
        const prevEdge: number = prev.longitude >= 0 ? 180 : -180
        const curEdge: number = prevEdge >= 0 ? -180 : 180
        const span = (prevEdge - prev.longitude) + (cur.longitude - curEdge)
        const t = Math.abs(span) > 1e-9 ? (prevEdge - prev.longitude) / span : 0.5
        const safeT = Math.max(0, Math.min(1, t))
        const midLat = prev.latitude + (cur.latitude - prev.latitude) * safeT
        current.push({ latitude: midLat, longitude: prevEdge })
        if (current.length >= 2) parts.push(current)
        current = [{ latitude: midLat, longitude: curEdge }]
      }
    }
    current.push(cur)
  }
  if (current.length >= 2) parts.push(current)
  return parts
}

function pushOverlayPolyline(polylines: Array<OccultationOverlayPolyline>, id: string,
  points: Array<OccultationGeoPoint>, color: string, width: number, dashed: boolean,
  layer: string, geodesic: boolean, zIndex: number): void {
  if (points.length < 2) return
  const parts = splitOccultationPathAtDateline(points)
  for (let i = 0; i < parts.length; i++) {
    if (parts[i].length < 2) continue
    polylines.push({
      id: id + (i > 0 ? '-' + i.toString() : ''),
      points: parts[i],
      color: color,
      width: width,
      dashed: dashed,
      layer: layer,
      geodesic: geodesic,
      zIndex: zIndex
    })
  }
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

// 低精度太阳直下点（仅用于行星凌日/无原生次太阳点时的可见区回退）。
export function occultationSubSolarPoint(jd: number): OccultationGeoPoint | undefined {
  if (!Number.isFinite(jd) || jd <= 0) return undefined
  const d = jd - 2451545.0
  const rad = Math.PI / 180
  const meanLon = (280.460 + 0.9856474 * d) * rad
  const g = (357.528 + 0.9856003 * d) * rad
  const eclLon = meanLon + (1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * rad
  const eps = (23.439 - 0.0000004 * d) * rad
  const latDeg = Math.asin(Math.max(-1, Math.min(1, Math.sin(eps) * Math.sin(eclLon)))) / rad
  const raDeg = (Math.atan2(Math.cos(eps) * Math.sin(eclLon), Math.cos(eclLon)) / rad + 360) % 360
  const gmstDeg = (280.46061837 + 360.98564736629 * d) % 360
  let lonDeg = raDeg - gmstDeg
  while (lonDeg > 180) lonDeg -= 360
  while (lonDeg < -180) lonDeg += 360
  return { latitude: latDeg, longitude: lonDeg }
}

function pushVisibleRegion(polygons: Array<OccultationOverlayPolygon>,
  polylines: Array<OccultationOverlayPolyline>, id: string, centerLat: number, centerLon: number,
  fillColor: string, strokeColor: string): void {
  if (!Number.isFinite(centerLat) || !Number.isFinite(centerLon)) return
  const layer = buildVisibleHemisphereLayer(centerLat, centerLon, -0.008, 360, 180)
  for (let i = 0; i < layer.fillPolygons.length; i++) {
    const points = toGeoPointArray(layer.fillPolygons[i])
    if (points.length < 3) continue
    polygons.push({
      id: 'visible-fill-' + id + '-' + i.toString(),
      points: points,
      fillColor: fillColor,
      strokeColor: '00000000',
      strokeWidth: 0,
      layer: 'dayNight',
      geodesic: false,
      zIndex: 2
    })
  }
  for (let i = 0; i < layer.outlinePolylines.length; i++) {
    const points = toGeoPointArray(layer.outlinePolylines[i])
    pushOverlayPolyline(polylines, 'visible-outline-' + id + '-' + i.toString(), points,
      strokeColor, 1.2, false, 'dayNight', true, 7)
  }
}

export function occultationMapOverlay(events: Array<OccultationEvent>, selectedId: string,
  filter: string, flags: OccultationMapLayerFlags, language: string = 'zh',
  observerRadiusKm: number = 0): OccultationMapOverlay {
  const zh = language.toLowerCase().startsWith('zh')
  const visible: Array<OccultationEvent> = []
  const selectedOnly = filter.trim().toLowerCase() === 'selected'
  let selectedCandidate: OccultationEvent | undefined = undefined
  for (let i = 0; i < events.length; i++) {
    if (selectedOnly) {
      if (events[i].id === selectedId) visible.push(events[i])
    } else if (occultationEventFilterMatches(events[i], filter)) {
      visible.push(events[i])
      if (events[i].id === selectedId) selectedCandidate = events[i]
    }
  }
  // Overlay budget: keep the selected event first and cap the number of events drawn.
  if (visible.length > 30) {
    const trimmed: Array<OccultationEvent> = []
    if (selectedCandidate !== undefined) trimmed.push(selectedCandidate)
    for (let i = 0; i < visible.length && trimmed.length < 30; i++) {
      if (selectedCandidate !== undefined && visible[i].id === selectedCandidate.id) continue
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
  let hasBandGeometry = false

  for (let i = 0; i < visible.length; i++) {
    const event = visible[i]
    const isSelected = selectedEventId.length > 0 && event.id === selectedEventId
    const colors = occultationMapColors(event.kind)
    const band = eventBandPoints(event)
    const paired = pairBandBounds(band.north, band.south)
    if (paired !== undefined) {
      hasBandGeometry = true
      const parts = splitOccultationRingAtDateline(ringFromBand(paired.north, paired.south))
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
          layer: 'bands',
          // 带形填充边必须与南北界/中心线同样按测地线绘制；否则窄带（空间站凌行星、
          // 小行星掩星）高缩放时填充弦线与测地界限明显错位。
          geodesic: true,
          zIndex: 4
        })
      }
    }
    if (flags.uncertainty && band.uncertainty.length >= 3) {
      hasBandGeometry = true
      const parts = splitOccultationRingAtDateline(band.uncertainty)
      for (let pi = 0; pi < parts.length; pi++) {
        if (parts[pi].length < 3) continue
        polygons.push({
          id: 'uncertainty-' + event.id + (pi > 0 ? '-' + pi.toString() : ''),
          points: parts[pi],
          fillColor: isSelected ? '#289B7BFF' : '#149B7BFF',
          strokeColor: isSelected ? '#CCB58CFF' : '#66B58CFF',
          strokeWidth: isSelected ? 1.5 : 1,
          layer: 'uncertainty',
          geodesic: true,
          zIndex: 6
        })
      }
    }
    if (!isSelected) continue
    if (!hasBandGeometry && (band.center.length >= 2 || paired !== undefined)) hasBandGeometry = true
    if (flags.centerlines && band.center.length >= 2) {
      pushOverlayPolyline(polylines, 'center-' + event.id, band.center,
        colors.line, 4, false, 'centerline', true, 10)
    }
    if (flags.bounds) {
      if (band.north.length >= 2) {
        // 可观测带界限一律使用实线描边（颜色区分事件类型，线宽区分中心线/界限/掠界）。
        pushOverlayPolyline(polylines, 'north-' + event.id, band.north,
          colors.stroke, 2.5, false, 'bounds', true, 8)
      }
      if (band.south.length >= 2) {
        pushOverlayPolyline(polylines, 'south-' + event.id, band.south,
          colors.stroke, 2.5, false, 'bounds', true, 8)
      }
      if (band.grazeNorth.length >= 2) {
        pushOverlayPolyline(polylines, 'graze-n-' + event.id, band.grazeNorth,
          '#FFFFE082', 2, false, 'bounds', true, 8)
      }
      if (band.grazeSouth.length >= 2) {
        pushOverlayPolyline(polylines, 'graze-s-' + event.id, band.grazeSouth,
          '#FFFFE082', 2, false, 'bounds', true, 8)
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
        label: event.title,
        layer: 'marker',
        zIndex: 14
      })
    }
  }

  if (flags.dayNight && selected !== undefined) {
    if ((selected.kind === 'lunar-occultation' || selected.kind === 'lunar-planet-occultation') &&
      selected.subLunarLatDeg !== undefined && selected.subLunarLonDeg !== undefined) {
      pushVisibleRegion(polygons, polylines, selected.id,
        selected.subLunarLatDeg, selected.subLunarLonDeg,
        '#146D8CFF', '#6689B8FF')
    }
    if (selected.kind === 'planet-star-occultation' &&
      selected.subTargetLatDeg !== undefined && selected.subTargetLonDeg !== undefined) {
      pushVisibleRegion(polygons, polylines, selected.id,
        selected.subTargetLatDeg, selected.subTargetLonDeg,
        '#146D8CFF', '#6689B8FF')
    }
    if (selected.kind === 'planetary-transit') {
      let subSolar: OccultationGeoPoint | undefined = undefined
      if (selected.subSolarLatDeg !== undefined && selected.subSolarLonDeg !== undefined &&
        Number.isFinite(selected.subSolarLatDeg) && Number.isFinite(selected.subSolarLonDeg)) {
        subSolar = { latitude: selected.subSolarLatDeg, longitude: selected.subSolarLonDeg }
      } else {
        subSolar = occultationSubSolarPoint(selected.jdUtc)
      }
      if (subSolar !== undefined) {
        pushVisibleRegion(polygons, polylines, selected.id,
          subSolar.latitude, subSolar.longitude,
          '#1CFFD166', '#99FFE082')
      }
    }
    if (selected.kind === 'satellite-lunar-transit' || selected.kind === 'lunar-occultation' ||
      selected.kind === 'lunar-planet-occultation' || selected.kind === 'lunar-eclipse') {
      const termPath = occultationDayNightTerminator(selected.jdUtc)
      if (termPath.length >= 2) {
        pushOverlayPolyline(terminator, 'terminator-' + selected.id, termPath,
          '#99FFD166', 1.5, false, 'dayNight', true, 7)
      }
    }
  }

  const activeLayers: Array<string> = []
  if (hasBandGeometry) activeLayers.push('bands')
  if (flags.centerlines) activeLayers.push('centerline')
  if (flags.bounds) activeLayers.push('bounds')
  if (flags.uncertainty) activeLayers.push('uncertainty')
  if (flags.dayNight) activeLayers.push('dayNight')
  activeLayers.push('observer')

  let focus: OccultationGeoPoint | undefined = undefined
  if (selected !== undefined) {
    if (selected.bestPoint !== undefined) focus = selected.bestPoint
    else {
      const band = eventBandPoints(selected)
      if (band.center.length > 0) focus = band.center[Math.floor(band.center.length / 2)]
      else if (band.north.length > 0) focus = band.north[Math.floor(band.north.length / 2)]
      else if (band.uncertainty.length > 0) focus = band.uncertainty[Math.floor(band.uncertainty.length / 2)]
      else if ((selected.kind === 'lunar-occultation' || selected.kind === 'lunar-planet-occultation') &&
        selected.subLunarLatDeg !== undefined && selected.subLunarLonDeg !== undefined) {
        focus = { latitude: selected.subLunarLatDeg, longitude: selected.subLunarLonDeg }
      } else if (selected.kind === 'planet-star-occultation' &&
        selected.subTargetLatDeg !== undefined && selected.subTargetLonDeg !== undefined) {
        focus = { latitude: selected.subTargetLatDeg, longitude: selected.subTargetLonDeg }
      } else if (selected.kind === 'planetary-transit') {
        if (selected.subSolarLatDeg !== undefined && selected.subSolarLonDeg !== undefined) {
          focus = { latitude: selected.subSolarLatDeg, longitude: selected.subSolarLonDeg }
        } else {
          focus = occultationSubSolarPoint(selected.jdUtc)
        }
      }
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
    ? '橙=太阳事件 · 蓝=月球事件/可见区 · 黄=行星事件 · 紫=小行星掩星 · 粗实线=中心线 · 实线=界限/不确定区/昼夜线 · 蓝点=观测点' + radiusLegend
    : 'Orange = solar · Blue = lunar/visible region · Yellow = planet · Purple = asteroid · Thick solid = centerline · Solid = limits/uncertainty/terminator · Blue dot = observer' + radiusLegend
  const result: OccultationMapOverlay = {
    title: title,
    subtitle: subtitle,
    selectedEventId: selectedEventId,
    selectedIndex: selectedIndex,
    selectedJd: selected !== undefined && Number.isFinite(selected.jdUtc) ? selected.jdUtc : 0,
    selectedEventKind: selected !== undefined ? selected.kind : '',
    selectedEventSubtype: selected !== undefined ? selected.subtype : '',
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
  if (selected !== undefined && selected.contacts !== undefined && selected.contacts.length > 0) {
    result.selectedContacts = selected.contacts.slice()
  }
  return result
}

export const ALL_OCCULTATION_MAP_LAYERS: OccultationMapLayerFlags = {
  centerlines: true,
  bounds: true,
  uncertainty: true,
  dayNight: true
}

// 图层开关只做可见层筛选，不改变派生几何；基场景始终按全图层生成并可跨主题/开关复用。
export function occultationOverlayWithLayerFlags(overlay: OccultationMapOverlay,
  flags: OccultationMapLayerFlags): OccultationMapOverlay {
  if (flags.centerlines && flags.bounds && flags.uncertainty && flags.dayNight) return overlay
  const polygons: Array<OccultationOverlayPolygon> = []
  for (let i = 0; i < overlay.polygons.length; i++) {
    const polygon = overlay.polygons[i]
    if (polygon.layer === 'uncertainty' && !flags.uncertainty) continue
    if (polygon.layer === 'dayNight' && !flags.dayNight) continue
    polygons.push(polygon)
  }
  const polylines: Array<OccultationOverlayPolyline> = []
  for (let i = 0; i < overlay.polylines.length; i++) {
    const line = overlay.polylines[i]
    if (line.layer === 'centerline' && !flags.centerlines) continue
    if (line.layer === 'bounds' && !flags.bounds) continue
    if (line.layer === 'dayNight' && !flags.dayNight) continue
    polylines.push(line)
  }
  const terminator: Array<OccultationOverlayPolyline> = flags.dayNight ? overlay.terminator.slice() : []
  const activeLayers: Array<string> = []
  if (overlay.activeLayers.indexOf('bands') >= 0) activeLayers.push('bands')
  if (flags.centerlines) activeLayers.push('centerline')
  if (flags.bounds) activeLayers.push('bounds')
  if (flags.uncertainty) activeLayers.push('uncertainty')
  if (flags.dayNight) activeLayers.push('dayNight')
  activeLayers.push('observer')
  const result: OccultationMapOverlay = {
    title: overlay.title,
    subtitle: overlay.subtitle,
    selectedEventId: overlay.selectedEventId,
    selectedIndex: overlay.selectedIndex,
    selectedJd: overlay.selectedJd,
    selectedEventKind: overlay.selectedEventKind,
    selectedEventSubtype: overlay.selectedEventSubtype,
    eventCount: overlay.eventCount,
    filter: overlay.filter,
    activeLayers: activeLayers,
    focus: overlay.focus,
    zoom: overlay.zoom,
    observerRadiusKm: overlay.observerRadiusKm,
    polygons: polygons,
    polylines: polylines,
    markers: overlay.markers,
    terminator: terminator,
    legend: overlay.legend,
    empty: overlay.empty
  }
  if (overlay.selectedContacts !== undefined) result.selectedContacts = overlay.selectedContacts
  return result
}

// 语义签名：用于地图弹窗判断新传入的覆盖场景是否真的发生变化。
// ArkUI @Prop 传递对象时可能重建引用；仅比较引用会让相同场景反复清空/重绘覆盖物，
// 进而把用户刚点选的地点标（probeMarker）清掉并出现“地点标跳回当前观测点/地图反复刷新”。
export function occultationOverlaySceneSignature(overlay: OccultationMapOverlay): string {
  const focus = overlay.focus
  const parts: Array<string> = [
    overlay.title,
    overlay.subtitle,
    overlay.selectedEventId,
    String(overlay.selectedIndex),
    String(overlay.selectedJd),
    overlay.selectedEventKind,
    overlay.selectedEventSubtype,
    String(overlay.eventCount),
    overlay.filter,
    overlay.activeLayers.join(','),
    focus !== undefined ? `${focus.latitude.toFixed(5)},${focus.longitude.toFixed(5)}` : '',
    String(overlay.zoom),
    String(overlay.observerRadiusKm),
    overlay.legend,
    overlay.empty ? '1' : '0'
  ]
  for (let i = 0; i < overlay.polygons.length; i++) {
    const polygon = overlay.polygons[i]
    const first = polygon.points.length > 0 ? polygon.points[0] : undefined
    const last = polygon.points.length > 0 ? polygon.points[polygon.points.length - 1] : undefined
    parts.push(`p:${polygon.id}:${polygon.layer}:${polygon.points.length}:` +
      (first !== undefined ? `${first.latitude.toFixed(4)},${first.longitude.toFixed(4)}` : '') + ':' +
      (last !== undefined ? `${last.latitude.toFixed(4)},${last.longitude.toFixed(4)}` : ''))
  }
  for (let i = 0; i < overlay.polylines.length; i++) {
    const line = overlay.polylines[i]
    const first = line.points.length > 0 ? line.points[0] : undefined
    const last = line.points.length > 0 ? line.points[line.points.length - 1] : undefined
    parts.push(`l:${line.id}:${line.layer}:${line.points.length}:` +
      (first !== undefined ? `${first.latitude.toFixed(4)},${first.longitude.toFixed(4)}` : '') + ':' +
      (last !== undefined ? `${last.latitude.toFixed(4)},${last.longitude.toFixed(4)}` : ''))
  }
  for (let i = 0; i < overlay.terminator.length; i++) {
    const line = overlay.terminator[i]
    parts.push(`t:${line.id}:${line.points.length}`)
  }
  for (let i = 0; i < overlay.markers.length; i++) {
    const marker = overlay.markers[i]
    parts.push(`m:${marker.id}:${marker.layer}:${marker.point.latitude.toFixed(4)},${marker.point.longitude.toFixed(4)}`)
  }
  return parts.join('|')
}

export function occultationKindLabel(kind: string, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (kind === 'satellite-solar-transit') return zh ? '卫星凌日' : 'Satellite solar transit'
  if (kind === 'satellite-lunar-transit') return zh ? '卫星凌月' : 'Satellite lunar transit'
  if (kind === 'satellite-planet-transit') return zh ? '卫星凌行星' : 'Satellite planet transit'
  if (kind === 'lunar-occultation') return zh ? '月掩星' : 'Lunar occultation'
  if (kind === 'lunar-planet-occultation') return zh ? '月掩行星' : 'Lunar planet occultation'
  if (kind === 'planet-satellite-occultation') return zh ? '行星掩卫星' : 'Planet-satellite occultation'
  if (kind === 'planet-star-occultation') return zh ? '行星掩恒星' : 'Planet-star occultation'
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
