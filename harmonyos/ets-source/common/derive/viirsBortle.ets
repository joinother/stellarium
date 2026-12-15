// NASA Black Marble VIIRS 全球离线光污染网格的双线性插值纯函数（无 UI/NAPI 依赖）。
// 网格对应 rawfile/bortle_global.png（0.125° 等经纬全球覆盖，[-90..+90] × [-180..+180]），
// 单字节灰度 0..255 线性映射到连续 Bortle 1.0..9.0。

export interface ViirsBortleGrid {
  data: Uint8Array
  width: number
  height: number
}

export function sampleViirsBortleFloat(grid: ViirsBortleGrid | null, latWgs: number, lonWgs: number): number {
  if (grid === null || grid.width <= 0 || grid.height <= 0 || grid.data.length < grid.width * grid.height) {
    return -1
  }
  if (!Number.isFinite(latWgs) || !Number.isFinite(lonWgs)) {
    return -1
  }
  const w: number = grid.width
  const h: number = grid.height
  const arr: Uint8Array = grid.data

  const clampedLat: number = Math.max(-89.999, Math.min(89.999, latWgs))
  const normLon: number = ((lonWgs + 180.0) % 360.0 + 360.0) % 360.0
  const fx: number = (normLon / 360.0) * w
  const fy: number = ((90.0 - clampedLat) / 180.0) * (h - 1)

  const x0: number = Math.floor(fx) % w
  const x1: number = (x0 + 1) % w
  const y0: number = Math.max(0, Math.min(h - 1, Math.floor(fy)))
  const y1: number = Math.min(h - 1, y0 + 1)
  const tx: number = fx - Math.floor(fx)
  const ty: number = fy - Math.floor(fy)

  const v00: number = arr[y0 * w + x0]
  const v10: number = arr[y0 * w + x1]
  const v01: number = arr[y1 * w + x0]
  const v11: number = arr[y1 * w + x1]

  const top: number = v00 + (v10 - v00) * tx
  const bot: number = v01 + (v11 - v01) * tx
  const v: number = top + (bot - top) * ty
  return Math.round((1.0 + (v / 255.0) * 8.0) * 10) / 10
}

export function sampleViirsBortleInt(grid: ViirsBortleGrid | null, latWgs: number, lonWgs: number): number {
  const f: number = sampleViirsBortleFloat(grid, latWgs, lonWgs)
  if (f < 0) return -1
  return Math.max(1, Math.min(9, Math.round(f)))
}
