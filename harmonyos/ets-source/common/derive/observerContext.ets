// 当前观测地上下文解析（纯函数）：统一宿主卫星凌掩、掩星预报/本地重算与日历自动月掩三处
// 观测点门控：仅地球观测点采用实时观测地/海拔，否则退回星图上下文，再退回默认城市。
export interface EarthObserverContextInput {
  earthObserver: boolean
  astroJd: number
  astroLatitude: number
  astroLongitude: number
  astroAltitude: number
  observerLatitude: number
  observerLongitude: number
  pickerAltitude: number
  label: string
  fallbackJd: number
  includeJd: boolean
  includeLabel: boolean
}

export interface EarthObserverContextResult {
  jd: number
  latitude: number
  longitude: number
  altitudeM: number
  label: string
}

export function resolveEarthObserverContext(input: EarthObserverContextInput): EarthObserverContextResult {
  const jd = input.includeJd
    ? (Number.isFinite(input.astroJd) && input.astroJd > 2400000 ? input.astroJd : input.fallbackJd)
    : 0
  const latitude = input.earthObserver && Number.isFinite(input.observerLatitude) &&
    Math.abs(input.observerLatitude) > 0.0001
    ? input.observerLatitude
    : (Number.isFinite(input.astroLatitude) ? input.astroLatitude : 39.9)
  const longitude = input.earthObserver && Number.isFinite(input.observerLongitude) &&
    Math.abs(input.observerLongitude) > 0.0001
    ? input.observerLongitude
    : (Number.isFinite(input.astroLongitude) ? input.astroLongitude : 116.4)
  const altitudeM = input.earthObserver && Number.isFinite(input.pickerAltitude)
    ? Math.max(0, input.pickerAltitude)
    : (Number.isFinite(input.astroAltitude) ? input.astroAltitude : 0)
  const label = input.includeLabel ? input.label.trim() : ''
  const result: EarthObserverContextResult = {
    jd: jd,
    latitude: latitude,
    longitude: longitude,
    altitudeM: altitudeM,
    label: label
  }
  return result
}
