// 日食/月食地图场景派生（纯模块，无 UI/NAPI/store 依赖）。
// 把 Bessel 样本、legacy 网格与月下点统一为 OccultationMapOverlay 几何图元模型，
// 渲染层只消费场景图层，不再在 build/onWillApplyTheme/Canvas.onReady 中计算轮廓。
import { CalendarEclipseMapData } from '../../state/AstronomyCalendarEvent'
import { OccultationMapOverlay, OccultationOverlayMarker, OccultationOverlayPolygon, OccultationOverlayPolyline } from './occultationMap'
import { OccultationGeoPoint, occultationGeometryFromMap, occultationMapLayers } from './occultationEvents'
import { buildLunarEclipseVectorLayers, buildSolarEclipseVectorLayersForMap, GeoPoint } from './EclipseContourBuilder'

function clampLat(lat: number, limit: number): number {
  if (!Number.isFinite(lat)) return 0
  return lat < -limit ? -limit : (lat > limit ? limit : lat)
}

function rawGeoPoints(raw: Array<Array<number>> | undefined, latLimit: number): Array<OccultationGeoPoint> {
  const out: Array<OccultationGeoPoint> = []
  if (!Array.isArray(raw)) return out
  for (let i = 0; i < raw.length; i++) {
    const pt = raw[i]
    if (!Array.isArray(pt) || pt.length < 2) continue
    const lat = Number(pt[0])
    const lon = Number(pt[1])
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue
    out.push({ latitude: clampLat(lat, latLimit), longitude: lon })
  }
  return out
}

export function splitEclipsePathSegments(raw: Array<Array<number>> | undefined, latLimit: number = 84.5): Array<Array<OccultationGeoPoint>> {
  const points = rawGeoPoints(raw, latLimit)
  const segments: Array<Array<OccultationGeoPoint>> = []
  let current: Array<OccultationGeoPoint> = []
  let prevLon = 0
  for (let i = 0; i < points.length; i++) {
    const pt = points[i]
    if (current.length > 0 && Math.abs(pt.longitude - prevLon) > 90) {
      if (current.length >= 2) segments.push(current)
      current = []
    }
    current.push(pt)
    prevLon = pt.longitude
  }
  if (current.length >= 2) segments.push(current)
  return segments
}

export function splitEclipseCorridorRings(northRaw: Array<Array<number>> | undefined,
  southRaw: Array<Array<number>> | undefined, latLimit: number = 84.5): Array<Array<OccultationGeoPoint>> {
  const north = rawGeoPoints(northRaw, latLimit)
  const south = rawGeoPoints(southRaw, latLimit)
  const count = Math.min(north.length, south.length)
  if (count < 2) return []
  const rings: Array<Array<OccultationGeoPoint>> = []
  let segNorth: Array<OccultationGeoPoint> = []
  let segSouth: Array<OccultationGeoPoint> = []
  let prevLon = 0
  const flush = (): void => {
    if (segNorth.length >= 2 && segSouth.length >= 2) {
      const ring: Array<OccultationGeoPoint> = []
      for (let i = 0; i < segNorth.length; i++) ring.push(segNorth[i])
      for (let i = segSouth.length - 1; i >= 0; i--) ring.push(segSouth[i])
      rings.push(ring)
    }
    segNorth = []
    segSouth = []
  }
  for (let i = 0; i < count; i++) {
    const nPt = north[i]
    const sPt = south[i]
    if (Math.abs(nPt.longitude - sPt.longitude) > 90) {
      flush()
      continue
    }
    const midLon = 0.5 * (nPt.longitude + sPt.longitude)
    if (segNorth.length > 0 && Math.abs(midLon - prevLon) > 90) flush()
    segNorth.push(nPt)
    segSouth.push(sPt)
    prevLon = midLon
  }
  flush()
  return rings
}

function toOverlayPoints(points: Array<GeoPoint>): Array<OccultationGeoPoint> {
  const out: Array<OccultationGeoPoint> = []
  for (let i = 0; i < points.length; i++) {
    out.push({ latitude: points[i].latitude, longitude: points[i].longitude })
  }
  return out
}

function pushFill(polygons: Array<OccultationOverlayPolygon>, id: string, points: Array<OccultationGeoPoint>,
  layer: string, fillColor: string, zIndex: number): void {
  if (points.length < 3) return
  polygons.push({
    id: id,
    points: points,
    fillColor: fillColor,
    strokeColor: '00000000',
    strokeWidth: 0,
    layer: layer,
    geodesic: false,
    zIndex: zIndex
  })
}

export function buildEclipseMapScene(data: CalendarEclipseMapData | undefined): OccultationMapOverlay {
  const layerPlan = occultationMapLayers(data)
  const hasLayer = (id: string): boolean => layerPlan.indexOf(id) >= 0
  const polygons: Array<OccultationOverlayPolygon> = []
  const polylines: Array<OccultationOverlayPolyline> = []
  const markers: Array<OccultationOverlayMarker> = []
  const kind = data?.kind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse'
  const geometry = occultationGeometryFromMap(data)

  if (data !== undefined && data.kind === 'lunar') {
    if (hasLayer('lunar-visible') || hasLayer('lunar-full-visible')) {
      const vec = buildLunarEclipseVectorLayers(data.subLunarPoints ?? [])
      if (hasLayer('lunar-visible')) {
        for (let i = 0; i < vec.visible.fillPolygons.length; i++) {
          pushFill(polygons, 'lunar-visible-' + i.toString(), toOverlayPoints(vec.visible.fillPolygons[i]),
            'lunar-visible', '#48D9784E', 4)
        }
      }
      if (hasLayer('lunar-full-visible')) {
        for (let i = 0; i < vec.fullVisible.fillPolygons.length; i++) {
          pushFill(polygons, 'lunar-full-visible-' + i.toString(), toOverlayPoints(vec.fullVisible.fillPolygons[i]),
            'lunar-full-visible', '#64CE4A2E', 6)
        }
      }
    }
  } else if (data !== undefined && data.kind === 'solar') {
    if (hasLayer('partial-fill') || hasLayer('deep-partial-fill')) {
      const vec = buildSolarEclipseVectorLayersForMap(data)
      if (hasLayer('partial-fill')) {
        for (let i = 0; i < vec.partial.fillPolygons.length; i++) {
          pushFill(polygons, 'partial-fill-' + i.toString(), toOverlayPoints(vec.partial.fillPolygons[i]),
            'partial-fill', '#56162F56', 4)
        }
      }
      if (hasLayer('deep-partial-fill')) {
        for (let i = 0; i < vec.deepPartial.fillPolygons.length; i++) {
          pushFill(polygons, 'deep-partial-fill-' + i.toString(), toOverlayPoints(vec.deepPartial.fillPolygons[i]),
            'deep-partial-fill', '#5EFF7B24', 6)
        }
      }
    }
    if (hasLayer('umbra-corridor')) {
      const rings = splitEclipseCorridorRings(data.centralNorth, data.centralSouth)
      for (let i = 0; i < rings.length; i++) {
        if (rings[i].length < 3) continue
        polygons.push({
          id: 'umbra-corridor-' + i.toString(),
          points: rings[i],
          fillColor: '#8CFF3D00',
          strokeColor: '#EEFFD180',
          strokeWidth: 2,
          layer: 'umbra-corridor',
          geodesic: true,
          zIndex: 8
        })
      }
    }
    const pathSegments = splitEclipsePathSegments(data.centralPath)
    const pathLayer = hasLayer('centerline') ? 'centerline' : 'central-path'
    for (let i = 0; i < pathSegments.length; i++) {
      polylines.push({
        id: 'central-path-' + i.toString(),
        points: pathSegments[i],
        color: '#FFFF5722',
        width: 6.5,
        dashed: false,
        layer: pathLayer,
        geodesic: true,
        zIndex: 10
      })
    }
  }

  if (geometry.greatest !== undefined) {
    const markerLayer = data?.kind === 'lunar' ? 'lunar-sublunar' : 'greatest'
    if (hasLayer(markerLayer)) {
      markers.push({
        id: 'eclipse-greatest',
        point: geometry.greatest,
        kind: 'best',
        label: '',
        layer: markerLayer,
        zIndex: 16
      })
    }
  }

  const activeLayers: Array<string> = []
  for (let i = 0; i < layerPlan.length; i++) activeLayers.push(layerPlan[i])
  return {
    title: '',
    subtitle: '',
    selectedEventId: '',
    selectedIndex: layerPlan.length > 0 ? 1 : 0,
    selectedJd: data?.greatestJD ?? 0,
    selectedEventKind: kind,
    selectedEventSubtype: '',
    eventCount: layerPlan.length > 0 ? 1 : 0,
    filter: 'selected',
    activeLayers: activeLayers,
    focus: geometry.greatest,
    zoom: data?.kind === 'lunar' ? 2.0 : 2.4,
    observerRadiusKm: 0,
    polygons: polygons,
    polylines: polylines,
    markers: markers,
    terminator: [],
    legend: '',
    empty: layerPlan.length === 0
  }
}
