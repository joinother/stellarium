// 地图通用球面几何工具（纯派生）：测地圆环供预览/全屏地图/日食地形共用。
import { OccultationGeoPoint } from './occultationEvents'

export function buildMapGeodesicCircle(centerLatDeg: number, centerLonDeg: number,
  radiusKm: number, segments: number = 72, latLimit: number = 84.8): Array<OccultationGeoPoint> {
  if (!Number.isFinite(radiusKm) || radiusKm <= 0 || !Number.isFinite(centerLatDeg) ||
    !Number.isFinite(centerLonDeg)) {
    return []
  }
  const earthRadiusKm = 6371.0
  const angDist = Math.max(1e-7, Math.min(0.35, radiusKm / earthRadiusKm))
  const deg2rad = Math.PI / 180
  const lat1 = Math.max(-latLimit, Math.min(latLimit, centerLatDeg)) * deg2rad
  const lon1 = centerLonDeg * deg2rad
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
    const latDeg = lat2 / deg2rad
    pts.push({
      latitude: Math.max(-latLimit, Math.min(latLimit, latDeg)),
      longitude: Math.max(-180, Math.min(180, lonDeg))
    })
  }
  return pts
}
