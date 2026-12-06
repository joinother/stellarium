// 本地城市库反查（OBSERVING-LIST-RECORD-SHARE.md §7）：按经纬度在
// common/location/hierarchy.ts 的 LOCATION_HIERARCHY（约 81,903 行）中取 0.5° 内最近城市。
// 纯计算、无网络；按 0.01° 取整缓存结果，避免连续分享重复全表扫描。

import { LOCATION_HIERARCHY } from '../location/hierarchy'

const NEAREST_CITY_CACHE: Map<string, string> = new Map<string, string>()
const EARTH_RAD_PER_DEGREE = Math.PI / 180

function angularDistanceDegrees(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const dLat = (lat2 - lat1) * EARTH_RAD_PER_DEGREE
  const dLon = (lon2 - lon1) * EARTH_RAD_PER_DEGREE
  const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(lat1 * EARTH_RAD_PER_DEGREE) * Math.cos(lat2 * EARTH_RAD_PER_DEGREE) *
    Math.sin(dLon / 2) * Math.sin(dLon / 2)
  const clamped = Math.max(0, Math.min(1, a))
  return 2 * Math.asin(Math.sqrt(clamped)) / EARTH_RAD_PER_DEGREE
}

// 返回 0.5°（约 55 km）内最近的地球城市名；无命中返回 ''。
export function nearestCityName(latitude: number, longitude: number): string {
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return ''
  const cacheKey = latitude.toFixed(2) + ',' + longitude.toFixed(2)
  const cached = NEAREST_CITY_CACHE.get(cacheKey)
  if (cached !== undefined) return cached
  let bestName = ''
  let bestDistance = Number.POSITIVE_INFINITY
  for (const continent of Object.keys(LOCATION_HIERARCHY)) {
    const regions = LOCATION_HIERARCHY[continent]
    for (const region of Object.keys(regions)) {
      const cities = regions[region]
      for (const city of cities) {
        if (city.planet !== undefined && city.planet !== 'Earth') continue
        const distance = angularDistanceDegrees(latitude, longitude, city.la, city.lo)
        if (distance < bestDistance) {
          bestDistance = distance
          bestName = city.n
        }
      }
    }
  }
  const result = bestDistance <= 0.5 ? bestName : ''
  NEAREST_CITY_CACHE.set(cacheKey, result)
  return result
}
