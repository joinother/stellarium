// 球面标量场轮廓提取（纯 TypeScript，无 UI/NAPI 依赖）。
// 供日月食可见区与月球掩星可见半球复用：按 90°×89° 八分仪分块提取闭合填充多边形，
// 相邻分块在共享经线/赤道严格对齐，避免单个跨反经线/近半球多边形导致的球面补集、
// 极点夹断与 3D 背面穿透问题；轮廓线仅在真实 ±180° 跨越处切分。

export interface GeoPoint {
  latitude: number
  longitude: number
}

interface GridPoint {
  x: number
  y: number
}

interface ContourSegment {
  startKey: number
  endKey: number
  sx: number
  sy: number
  ex: number
  ey: number
}

interface ContourChain {
  pts: GridPoint[]
  closed: boolean
}

export interface SphericalFieldLayer {
  fillPolygons: GeoPoint[][]
  outlinePolylines: GeoPoint[][]
}

export const RAD_PER_DEG: number = Math.PI / 180
export const MAX_LAT_FILL: number = 84.8
export const MAX_LAT_LINE: number = 84.8
export const MAX_LON_CLAMP: number = 179.92
export const PAD_SENTINEL: number = -1e9
const FILL_SMOOTH_PASSES: number = 2

// Resample cell-centered (cols x rows) scalar grid onto vertex-centered (cols+1) x (rows+1) grid
// so exact meridians (-180, -90, 0, +90, +180) and equator (0) align with integer vertex indices.
export function buildCellVertexField(rawCells: Float32Array, cols: number, rows: number): Float32Array {
  const vw = cols + 1
  const vh = rows + 1
  const verts = new Float32Array(vw * vh)
  for (let r = 0; r < vh; r++) {
    const r0 = r > 0 ? r - 1 : 0
    const r1 = r < rows ? r : rows - 1
    for (let c = 0; c < vw; c++) {
      const cWrap = c % cols
      const cPrev = (cWrap - 1 + cols) % cols
      const a = rawCells[r0 * cols + cPrev]
      const b = rawCells[r0 * cols + cWrap]
      const d = rawCells[r1 * cols + cPrev]
      const e = rawCells[r1 * cols + cWrap]
      verts[r * vw + c] = 0.25 * (a + b + d + e)
    }
  }
  return verts
}

export function clamp(v: number, lo: number, hi: number): number {
  return v < lo ? lo : (v > hi ? hi : v)
}

function interpTile(v0: number, v1: number, threshold: number): number {
  if (v0 < -1e8) return 1.0
  if (v1 < -1e8) return 0.0
  const denom = v1 - v0
  if (Math.abs(denom) < 1e-6) return 0.5
  return clamp((threshold - v0) / denom, 0.02, 0.98)
}

function interpRegular(v0: number, v1: number, threshold: number): number {
  const denom = v1 - v0
  if (Math.abs(denom) < 1e-6) return 0.5
  return clamp((threshold - v0) / denom, 0.02, 0.98)
}

export function signedAreaGrid(pts: GridPoint[]): number {
  let sum = 0
  const n = pts.length
  for (let i = 0; i < n; i++) {
    const a = pts[i]
    const b = pts[(i + 1) % n]
    sum += a.x * b.y - b.x * a.y
  }
  return 0.5 * sum
}

export function signedAreaGeo(pts: GeoPoint[]): number {
  let sum = 0
  const n = pts.length
  for (let i = 0; i < n; i++) {
    const a = pts[i]
    const b = pts[(i + 1) % n]
    sum += a.longitude * b.latitude - b.longitude * a.latitude
  }
  return 0.5 * sum
}

export function extractClosedLoopsFromTile(
  tile: Float32Array,
  tw: number,
  th: number,
  threshold: number
): GridPoint[][] {
  const stride = tw + 2
  const vOffset = (th + 2) * stride
  const hKey = (r: number, c: number): number => r * stride + c
  const vKey = (r: number, c: number): number => vOffset + r * stride + c

  const segMap = new Map<number, ContourSegment[]>()
  const addSeg = (startKey: number, endKey: number, sx: number, sy: number, ex: number, ey: number): void => {
    const seg: ContourSegment = { startKey, endKey, sx, sy, ex, ey }
    const existing = segMap.get(startKey)
    if (existing !== undefined) existing.push(seg)
    else segMap.set(startKey, [seg])
  }

  for (let r = 0; r < th - 1; r++) {
    const row0 = r * tw
    const row1 = (r + 1) * tw
    for (let c = 0; c < tw - 1; c++) {
      const tl = tile[row0 + c]
      const tr = tile[row0 + c + 1]
      const br = tile[row1 + c + 1]
      const bl = tile[row1 + c]
      const idx = (tl >= threshold ? 8 : 0) |
        (tr >= threshold ? 4 : 0) |
        (br >= threshold ? 2 : 0) |
        (bl >= threshold ? 1 : 0)
      if (idx === 0 || idx === 15) continue

      const e0k = hKey(r, c)
      const e0x = c + interpTile(tl, tr, threshold)
      const e0y = r

      const e1k = vKey(r, c + 1)
      const e1x = c + 1
      const e1y = r + interpTile(tr, br, threshold)

      const e2k = hKey(r + 1, c)
      const e2x = c + interpTile(bl, br, threshold)
      const e2y = r + 1

      const e3k = vKey(r, c)
      const e3x = c
      const e3y = r + interpTile(tl, bl, threshold)

      const emitEdge = (a: number, b: number): void => {
        const ak = a === 0 ? e0k : (a === 1 ? e1k : (a === 2 ? e2k : e3k))
        const ax = a === 0 ? e0x : (a === 1 ? e1x : (a === 2 ? e2x : e3x))
        const ay = a === 0 ? e0y : (a === 1 ? e1y : (a === 2 ? e2y : e3y))
        const bk = b === 0 ? e0k : (b === 1 ? e1k : (b === 2 ? e2k : e3k))
        const bx = b === 0 ? e0x : (b === 1 ? e1x : (b === 2 ? e2x : e3x))
        const by = b === 0 ? e0y : (b === 1 ? e1y : (b === 2 ? e2y : e3y))
        addSeg(ak, bk, ax, ay, bx, by)
      }

      if (idx === 1) emitEdge(3, 2)
      else if (idx === 2) emitEdge(2, 1)
      else if (idx === 3) emitEdge(3, 1)
      else if (idx === 4) emitEdge(1, 0)
      else if (idx === 5) {
        const hasPad = tl < -1e8 || tr < -1e8 || br < -1e8 || bl < -1e8
        const center = hasPad ? (threshold - 1) : 0.25 * (tl + tr + br + bl)
        if (center >= threshold) { emitEdge(1, 2); emitEdge(3, 0) }
        else { emitEdge(1, 0); emitEdge(3, 2) }
      } else if (idx === 6) emitEdge(2, 0)
      else if (idx === 7) emitEdge(3, 0)
      else if (idx === 8) emitEdge(0, 3)
      else if (idx === 9) emitEdge(0, 2)
      else if (idx === 10) {
        const hasPad = tl < -1e8 || tr < -1e8 || br < -1e8 || bl < -1e8
        const center = hasPad ? (threshold - 1) : 0.25 * (tl + tr + br + bl)
        if (center >= threshold) { emitEdge(0, 1); emitEdge(2, 3) }
        else { emitEdge(0, 3); emitEdge(2, 1) }
      } else if (idx === 11) emitEdge(0, 1)
      else if (idx === 12) emitEdge(1, 3)
      else if (idx === 13) emitEdge(1, 2)
      else if (idx === 14) emitEdge(2, 3)
    }
  }

  const loops: GridPoint[][] = []
  const keys = Array.from(segMap.keys())
  for (let ki = 0; ki < keys.length; ki++) {
    const startKey = keys[ki]
    while (true) {
      const bucket = segMap.get(startKey)
      if (bucket === undefined || bucket.length === 0) break
      const first = bucket.pop()!
      const pts: GridPoint[] = [{ x: first.sx, y: first.sy }]
      let currKey = first.endKey
      let guard = 0
      while (currKey !== startKey && guard < 20000) {
        guard++
        const nextBucket = segMap.get(currKey)
        if (nextBucket === undefined || nextBucket.length === 0) break
        const nextSeg = nextBucket.pop()!
        pts.push({ x: nextSeg.sx, y: nextSeg.sy })
        currKey = nextSeg.endKey
      }
      if (pts.length >= 3 && currKey === startKey) loops.push(pts)
    }
  }
  return loops
}

function isOctantBoundaryPoint(p: GridPoint, innerW: number, innerH: number): boolean {
  const eps = 1e-4
  return p.x <= 1.0 + eps || p.x >= innerW - eps || p.y <= 1.0 + eps || p.y >= innerH - eps
}

function chaikinOpenSegment(pts: GridPoint[], passes: number): GridPoint[] {
  let cur = pts
  for (let pass = 0; pass < passes; pass++) {
    if (cur.length <= 2) return cur
    const out: GridPoint[] = [cur[0]]
    for (let i = 0; i < cur.length - 1; i++) {
      const a = cur[i]
      const b = cur[i + 1]
      out.push({ x: 0.75 * a.x + 0.25 * b.x, y: 0.75 * a.y + 0.25 * b.y })
      out.push({ x: 0.25 * a.x + 0.75 * b.x, y: 0.25 * a.y + 0.75 * b.y })
    }
    out.push(cur[cur.length - 1])
    cur = out
  }
  return cur
}

function chaikinSmoothPolyline(pts: GridPoint[], closed: boolean): GridPoint[] {
  const n = pts.length
  if (n < 3) return pts
  const out: GridPoint[] = []
  if (closed) {
    for (let i = 0; i < n; i++) {
      const p0 = pts[i]
      const p1 = pts[(i + 1) % n]
      out.push({ x: 0.75 * p0.x + 0.25 * p1.x, y: 0.75 * p0.y + 0.25 * p1.y })
      out.push({ x: 0.25 * p0.x + 0.75 * p1.x, y: 0.25 * p0.y + 0.75 * p1.y })
    }
    return out
  }
  out.push(pts[0])
  for (let i = 0; i < n - 1; i++) {
    const p0 = pts[i]
    const p1 = pts[i + 1]
    out.push({ x: 0.75 * p0.x + 0.25 * p1.x, y: 0.75 * p0.y + 0.25 * p1.y })
    out.push({ x: 0.25 * p0.x + 0.75 * p1.x, y: 0.25 * p0.y + 0.75 * p1.y })
  }
  out.push(pts[n - 1])
  return out
}

function smoothOctantLoop(loop: GridPoint[], innerW: number, innerH: number): GridPoint[] {
  const n = loop.length
  if (n < 3) return loop
  const pinned: boolean[] = []
  let pinnedCount = 0
  for (let i = 0; i < n; i++) {
    const p = isOctantBoundaryPoint(loop[i], innerW, innerH)
    pinned.push(p)
    if (p) pinnedCount++
  }
  if (pinnedCount === 0) {
    let smooth = chaikinSmoothPolyline(loop, true)
    smooth = chaikinSmoothPolyline(smooth, true)
    return smooth
  }
  if (pinnedCount === n) return loop
  let start = 0
  while (start < n && !pinned[start]) start++
  const out: GridPoint[] = []
  let idx = start
  let covered = 0
  while (covered < n) {
    const seg: GridPoint[] = [loop[idx]]
    let next = (idx + 1) % n
    while (!pinned[next]) {
      seg.push(loop[next])
      next = (next + 1) % n
    }
    seg.push(loop[next])
    const smooth = seg.length <= 2 ? seg : chaikinOpenSegment(seg, FILL_SMOOTH_PASSES)
    for (let k = 0; k < smooth.length - 1; k++) out.push(smooth[k])
    covered += seg.length - 1
    idx = next
  }
  return out.length >= 3 ? out : loop
}

export function dedupGeoRing(pts: GeoPoint[]): GeoPoint[] {
  const out: GeoPoint[] = []
  for (let i = 0; i < pts.length; i++) {
    const p = pts[i]
    if (out.length === 0) {
      out.push(p)
    } else {
      const prev = out[out.length - 1]
      if (Math.abs(p.latitude - prev.latitude) > 1e-5 || Math.abs(p.longitude - prev.longitude) > 1e-5) {
        out.push(p)
      }
    }
  }
  if (out.length > 2) {
    const first = out[0]
    const last = out[out.length - 1]
    if (Math.abs(first.latitude - last.latitude) <= 1e-5 && Math.abs(first.longitude - last.longitude) <= 1e-5) {
      out.pop()
    }
  }
  return out
}

function extractOctantFillPolygons(
  verts: Float32Array,
  cols: number,
  rows: number,
  threshold: number,
  minAreaCells: number
): GeoPoint[][] {
  const vw = cols + 1
  const lonSplits: number[] = [0, Math.floor(cols / 4), Math.floor(cols / 2), Math.floor((3 * cols) / 4), cols]
  const latSplits: number[] = [0, Math.floor(rows / 2), rows]
  const polygons: GeoPoint[][] = []

  for (let ls = 0; ls < latSplits.length - 1; ls++) {
    const r0 = latSplits[ls]
    const r1 = latSplits[ls + 1]
    const innerH = r1 - r0 + 1
    for (let cs = 0; cs < lonSplits.length - 1; cs++) {
      const c0 = lonSplits[cs]
      const c1 = lonSplits[cs + 1]
      const innerW = c1 - c0 + 1
      const tw = innerW + 2
      const th = innerH + 2
      const tile = new Float32Array(tw * th)
      tile.fill(PAD_SENTINEL)
      let anyInside = false
      for (let rr = 0; rr < innerH; rr++) {
        const srcRow = (r0 + rr) * vw
        const dstRow = (rr + 1) * tw + 1
        for (let cc = 0; cc < innerW; cc++) {
          const val = verts[srcRow + c0 + cc]
          tile[dstRow + cc] = val
          if (val >= threshold) anyInside = true
        }
      }
      if (!anyInside) continue

      const loops = extractClosedLoopsFromTile(tile, tw, th, threshold)
      for (let li = 0; li < loops.length; li++) {
        const loop = loops[li]
        const area = signedAreaGrid(loop)
        if (area < minAreaCells) continue
        const smoothLoop = smoothOctantLoop(loop, innerW, innerH)
        const geo: GeoPoint[] = []
        for (let k = 0; k < smoothLoop.length; k++) {
          const p = smoothLoop[k]
          const globalC = c0 + (p.x - 1.0)
          const globalR = r0 + (p.y - 1.0)
          const lon = clamp(-180 + (globalC / cols) * 360, -MAX_LON_CLAMP, MAX_LON_CLAMP)
          const lat = clamp(90 - (globalR / rows) * 180, -MAX_LAT_FILL, MAX_LAT_FILL)
          geo.push({ latitude: lat, longitude: lon })
        }
        const ring = dedupGeoRing(geo)
        if (ring.length >= 3) {
          if (signedAreaGeo(ring) < 0) ring.reverse()
          polygons.push(ring)
        }
      }
    }
  }
  return polygons
}

function extractTrueOutlines(
  verts: Float32Array,
  cols: number,
  rows: number,
  threshold: number
): GeoPoint[][] {
  const vw = cols + 1
  const stride = cols + 2
  const vOffset = (rows + 2) * stride
  const hKey = (r: number, c: number): number => r * stride + (c % cols)
  const vKey = (r: number, c: number): number => vOffset + r * stride + (c % cols)

  const segMap = new Map<number, ContourSegment[]>()
  const inDegree = new Map<number, number>()
  const addSeg = (startKey: number, endKey: number, sx: number, sy: number, ex: number, ey: number): void => {
    const seg: ContourSegment = { startKey, endKey, sx, sy, ex, ey }
    const existing = segMap.get(startKey)
    if (existing !== undefined) existing.push(seg)
    else segMap.set(startKey, [seg])
    inDegree.set(endKey, (inDegree.get(endKey) ?? 0) + 1)
  }

  for (let r = 0; r < rows; r++) {
    const row0 = r * vw
    const row1 = (r + 1) * vw
    for (let c = 0; c < cols; c++) {
      const tl = verts[row0 + c]
      const tr = verts[row0 + c + 1]
      const br = verts[row1 + c + 1]
      const bl = verts[row1 + c]
      const idx = (tl >= threshold ? 8 : 0) |
        (tr >= threshold ? 4 : 0) |
        (br >= threshold ? 2 : 0) |
        (bl >= threshold ? 1 : 0)
      if (idx === 0 || idx === 15) continue

      const e0k = hKey(r, c)
      const e0x = c + interpRegular(tl, tr, threshold)
      const e0y = r
      const e1k = vKey(r, c + 1)
      const e1x = c + 1
      const e1y = r + interpRegular(tr, br, threshold)
      const e2k = hKey(r + 1, c)
      const e2x = c + interpRegular(bl, br, threshold)
      const e2y = r + 1
      const e3k = vKey(r, c)
      const e3x = c
      const e3y = r + interpRegular(tl, bl, threshold)

      const emitEdge = (a: number, b: number): void => {
        const ak = a === 0 ? e0k : (a === 1 ? e1k : (a === 2 ? e2k : e3k))
        const ax = a === 0 ? e0x : (a === 1 ? e1x : (a === 2 ? e2x : e3x))
        const ay = a === 0 ? e0y : (a === 1 ? e1y : (a === 2 ? e2y : e3y))
        const bk = b === 0 ? e0k : (b === 1 ? e1k : (b === 2 ? e2k : e3k))
        const bx = b === 0 ? e0x : (b === 1 ? e1x : (b === 2 ? e2x : e3x))
        const by = b === 0 ? e0y : (b === 1 ? e1y : (b === 2 ? e2y : e3y))
        addSeg(ak, bk, ax, ay, bx, by)
      }

      if (idx === 1) emitEdge(3, 2)
      else if (idx === 2) emitEdge(2, 1)
      else if (idx === 3) emitEdge(3, 1)
      else if (idx === 4) emitEdge(1, 0)
      else if (idx === 5) {
        const center = 0.25 * (tl + tr + br + bl)
        if (center >= threshold) { emitEdge(1, 2); emitEdge(3, 0) }
        else { emitEdge(1, 0); emitEdge(3, 2) }
      } else if (idx === 6) emitEdge(2, 0)
      else if (idx === 7) emitEdge(3, 0)
      else if (idx === 8) emitEdge(0, 3)
      else if (idx === 9) emitEdge(0, 2)
      else if (idx === 10) {
        const center = 0.25 * (tl + tr + br + bl)
        if (center >= threshold) { emitEdge(0, 1); emitEdge(2, 3) }
        else { emitEdge(0, 3); emitEdge(2, 1) }
      } else if (idx === 11) emitEdge(0, 1)
      else if (idx === 12) emitEdge(1, 3)
      else if (idx === 13) emitEdge(1, 2)
      else if (idx === 14) emitEdge(2, 3)
    }
  }

  const chains: ContourChain[] = []
  const traceFrom = (startKey: number): void => {
    while (true) {
      const bucket = segMap.get(startKey)
      if (bucket === undefined || bucket.length === 0) break
      const first = bucket.pop()!
      const pts: GridPoint[] = [{ x: first.sx, y: first.sy }]
      let lastX = first.ex
      let lastY = first.ey
      let currKey = first.endKey
      let guard = 0
      while (currKey !== startKey && guard < 20000) {
        guard++
        const nextBucket = segMap.get(currKey)
        if (nextBucket === undefined || nextBucket.length === 0) break
        const nextSeg = nextBucket.pop()!
        let nx = nextSeg.sx
        let ex = nextSeg.ex
        const dx = nx - lastX
        if (dx > cols * 0.5) { nx -= cols; ex -= cols }
        else if (dx < -cols * 0.5) { nx += cols; ex += cols }
        pts.push({ x: nx, y: nextSeg.sy })
        lastX = ex
        lastY = nextSeg.ey
        currKey = nextSeg.endKey
      }
      const isClosed = currKey === startKey && Math.abs(lastX - pts[0].x) < cols * 0.5
      if (!isClosed) pts.push({ x: lastX, y: lastY })
      if (pts.length >= 4) chains.push({ pts, closed: isClosed })
    }
  }

  const allKeys = Array.from(segMap.keys())
  for (let i = 0; i < allKeys.length; i++) {
    if ((inDegree.get(allKeys[i]) ?? 0) === 0) traceFrom(allKeys[i])
  }
  for (let i = 0; i < allKeys.length; i++) traceFrom(allKeys[i])

  const polylines: GeoPoint[][] = []
  for (let ci = 0; ci < chains.length; ci++) {
    const ch = chains[ci]
    const smooth = chaikinSmoothPolyline(ch.pts, ch.closed)
    const rawPts: GeoPoint[] = []
    for (let k = 0; k < smooth.length; k++) {
      const p = smooth[k]
      let lon = -180 + (p.x / cols) * 360
      while (lon > 180) lon -= 360
      while (lon < -180) lon += 360
      const lat = clamp(90 - (p.y / rows) * 180, -MAX_LAT_LINE, MAX_LAT_LINE)
      rawPts.push({ latitude: lat, longitude: clamp(lon, -MAX_LON_CLAMP, MAX_LON_CLAMP) })
    }
    if (ch.closed && rawPts.length >= 3) rawPts.push(rawPts[0])
    let seg: GeoPoint[] = []
    for (let k = 0; k < rawPts.length; k++) {
      const cur = rawPts[k]
      if (seg.length > 0) {
        const prev = seg[seg.length - 1]
        if (Math.abs(cur.longitude - prev.longitude) > 180) {
          const prevEdge = prev.longitude >= 0 ? MAX_LON_CLAMP : -MAX_LON_CLAMP
          const curEdge = -prevEdge
          const span = (prevEdge - prev.longitude) + (cur.longitude - curEdge)
          const t = Math.abs(span) > 1e-4 ? clamp((prevEdge - prev.longitude) / span, 0, 1) : 0.5
          const midLat = prev.latitude + (cur.latitude - prev.latitude) * t
          seg.push({ latitude: midLat, longitude: prevEdge })
          if (seg.length >= 2) polylines.push(seg)
          seg = [{ latitude: midLat, longitude: curEdge }, cur]
          continue
        }
      }
      seg.push(cur)
    }
    if (seg.length >= 2) polylines.push(seg)
  }
  return polylines
}

export function buildFieldLayerFromVertexValues(
  verts: Float32Array,
  cols: number,
  rows: number,
  threshold: number,
  minAreaCells: number = 1.0
): SphericalFieldLayer {
  return {
    fillPolygons: extractOctantFillPolygons(verts, cols, rows, threshold, minAreaCells),
    outlinePolylines: extractTrueOutlines(verts, cols, rows, threshold)
  }
}

export type SphericalFieldEvaluator = (latDeg: number, lonDeg: number) => number

export function buildFieldVertexValues(evaluate: SphericalFieldEvaluator, cols: number,
  rows: number): Float32Array {
  const vw = cols + 1
  const vh = rows + 1
  const verts = new Float32Array(vw * vh)
  for (let r = 0; r < vh; r++) {
    const lat = 90.0 - (r / rows) * 180.0
    const rowOff = r * vw
    for (let c = 0; c < vw; c++) {
      const lon = -180.0 + (c / cols) * 360.0
      verts[rowOff + c] = evaluate(lat, lon)
    }
  }
  return verts
}

export function buildScalarFieldLayer(evaluate: SphericalFieldEvaluator, cols: number, rows: number,
  threshold: number, minAreaCells: number = 1.0, includeOutline: boolean = true): SphericalFieldLayer {
  const verts = buildFieldVertexValues(evaluate, cols, rows)
  return {
    fillPolygons: extractOctantFillPolygons(verts, cols, rows, threshold, minAreaCells),
    outlinePolylines: includeOutline ? extractTrueOutlines(verts, cols, rows, threshold) : []
  }
}

// 以次点为中心的可见半球（sinAlt >= threshold，默认含地平线下的轻微折射余量，与月食可见区一致）。
export function buildVisibleHemisphereLayer(centerLatDeg: number, centerLonDeg: number,
  threshold: number = -0.008, cols: number = 360, rows: number = 180): SphericalFieldLayer {
  if (!Number.isFinite(centerLatDeg) || !Number.isFinite(centerLonDeg)) {
    return { fillPolygons: [], outlinePolylines: [] }
  }
  const lat0 = centerLatDeg * RAD_PER_DEG
  const lon0 = centerLonDeg * RAD_PER_DEG
  const sinLat0 = Math.sin(lat0)
  const cosLat0 = Math.cos(lat0)
  const evaluate: SphericalFieldEvaluator = (latDeg: number, lonDeg: number): number => {
    const lat = latDeg * RAD_PER_DEG
    const lon = lonDeg * RAD_PER_DEG
    return Math.sin(lat) * sinLat0 + Math.cos(lat) * cosLat0 * Math.cos(lon - lon0)
  }
  return buildScalarFieldLayer(evaluate, cols, rows, threshold, 1.0, true)
}
