import { wgs84ToGcj02Point } from '../location/LocationShareLink'

// 地图接力的坐标校验与 URI 构造。百度使用 GCJ-02；geo: 使用 WGS84。
export function isValidMapHandoffPoint(latitude: number, longitude: number): boolean {
  return Number.isFinite(latitude) && Number.isFinite(longitude) &&
    latitude >= -90 && latitude <= 90 && longitude >= -180 && longitude <= 180
}

export function isValidPetalPoint(latitude: number, longitude: number): boolean {
  return Number.isFinite(latitude) && Number.isFinite(longitude) &&
    latitude >= -85.2 && latitude <= 85.2 && longitude >= -180 && longitude <= 180
}

export function buildBaiduMarkerUri(name: string, latitude: number, longitude: number): string {
  const gcj = wgs84ToGcj02Point(latitude, longitude)
  return 'baidumap://map/marker?location=' + gcj[0] + ',' + gcj[1] +
    '&title=' + encodeURIComponent(name) + '&content=' + encodeURIComponent(name) +
    '&coord_type=gcj02&src=skyinstrument'
}

export function buildGeoPlaceUri(name: string, latitude: number, longitude: number): string {
  const point = latitude + ',' + longitude
  const label = name.replace(/[\r\n\t]+/g, ' ').trim()
  return 'geo:' + point + '?q=' + point + (label.length > 0 ? '(' + label + ')' : '')
}
