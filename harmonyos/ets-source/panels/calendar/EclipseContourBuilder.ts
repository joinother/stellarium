// Pure Marching-Squares vector polygon & outline extractor for 3D Globe (Huawei Map Kit sphereEnabled)
// eclipse overlays.
//
// Design for 100% artifact-free 3D spherical rendering:
// 1. Fill polygons are extracted independently per 90°×89° octant (4 longitude quadrants × 2 hemispheres),
//    snapping shared octant boundaries to exact meridians/equator so adjacent tiles meet with zero gap,
//    zero overlap, and zero stroke seam (rendered with strokeWidth = 0). Every polygon stays strictly
//    within 1/8 of the sphere (<= pi/2 steradians), making spherical complement inversion, polar pinching,
//    and antimeridian wraparound mathematically impossible.
// 2. Contour outlines are traced directly on the cylindrically-wrapped global grid (NO synthetic border
//    padding at ±180° or ±90°), Chaikin-smoothed, and split cleanly only at real ±180° crossings, so
//    there are never fake Arctic/Antarctic rings or vertical antimeridian cut lines.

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

export interface VectorLayer {
  fillPolygons: GeoPoint[][]
  outlinePolylines: GeoPoint[][]
}

export interface SolarVectorLayers {
  partial: VectorLayer
  deepPartial: VectorLayer
}

export interface LunarVectorLayers {
  visible: VectorLayer
  fullVisible: VectorLayer
}

const MAX_LAT_FILL: number = 84.8
const MAX_LAT_LINE: number = 84.8
const MAX_LON_CLAMP: number = 179.92
const PAD_SENTINEL: number = -1e9
const RAD_PER_DEG: number = Math.PI / 180

function clamp(v: number, lo: number, hi: number): number {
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

// Resample cell-centered (cols x rows) scalar grid onto vertex-centered (cols+1) x (rows+1) grid
// so exact meridians (-180, -90, 0, +90, +180) and equator (0) align with integer vertex indices.
function buildVertexField(rawCells: Float32Array, cols: number, rows: number): Float32Array {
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

function signedAreaGrid(pts: GridPoint[]): number {
  let sum = 0
  const n = pts.length
  for (let i = 0; i < n; i++) {
    const a = pts[i]
    const b = pts[(i + 1) % n]
    sum += a.x * b.y - b.x * a.y
  }
  return 0.5 * sum
}

function signedAreaGeo(pts: GeoPoint[]): number {
  let sum = 0
  const n = pts.length
  for (let i = 0; i < n; i++) {
    const a = pts[i]
    const b = pts[(i + 1) % n]
    sum += a.longitude * b.latitude - b.longitude * a.latitude
  }
  return 0.5 * sum
}

function extractClosedLoopsFromTile(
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
    if (existing !== undefined) {
      existing.push(seg)
    } else {
      segMap.set(startKey, [seg])
    }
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
        if (center >= threshold) {
          emitEdge(1, 2)
          emitEdge(3, 0)
        } else {
          emitEdge(1, 0)
          emitEdge(3, 2)
        }
      } else if (idx === 6) emitEdge(2, 0)
      else if (idx === 7) emitEdge(3, 0)
      else if (idx === 8) emitEdge(0, 3)
      else if (idx === 9) emitEdge(0, 2)
      else if (idx === 10) {
        const hasPad = tl < -1e8 || tr < -1e8 || br < -1e8 || bl < -1e8
        const center = hasPad ? (threshold - 1) : 0.25 * (tl + tr + br + bl)
        if (center >= threshold) {
          emitEdge(0, 1)
          emitEdge(2, 3)
        } else {
          emitEdge(0, 3)
          emitEdge(2, 1)
        }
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
      if (pts.length >= 3 && currKey === startKey) {
        loops.push(pts)
      }
    }
  }
  return loops
}

// Remove collinear consecutive points along shared tile seams to keep polygon vertices compact.
function compactPolygon(pts: GeoPoint[]): GeoPoint[] {
  if (pts.length <= 4) return pts
  const dedup: GeoPoint[] = []
  for (let i = 0; i < pts.length; i++) {
    const p = pts[i]
    if (dedup.length === 0) {
      dedup.push(p)
    } else {
      const prev = dedup[dedup.length - 1]
      if (Math.abs(p.latitude - prev.latitude) > 1e-4 || Math.abs(p.longitude - prev.longitude) > 1e-4) {
        dedup.push(p)
      }
    }
  }
  if (dedup.length > 2) {
    const first = dedup[0]
    const last = dedup[dedup.length - 1]
    if (Math.abs(first.latitude - last.latitude) <= 1e-4 && Math.abs(first.longitude - last.longitude) <= 1e-4) {
      dedup.pop()
    }
  }
  if (dedup.length <= 4) return dedup

  const out: GeoPoint[] = []
  const n = dedup.length
  for (let i = 0; i < n; i++) {
    const prev = dedup[(i - 1 + n) % n]
    const cur = dedup[i]
    const next = dedup[(i + 1) % n]
    const dx1 = cur.longitude - prev.longitude
    const dy1 = cur.latitude - prev.latitude
    const dx2 = next.longitude - cur.longitude
    const dy2 = next.latitude - cur.latitude
    const cross = Math.abs(dx1 * dy2 - dy1 * dx2)
    const len1 = Math.sqrt(dx1 * dx1 + dy1 * dy1)
    const len2 = Math.sqrt(dx2 * dx2 + dy2 * dy2)
    // Drop nearly collinear interior seam vertices while preserving sharp corners and curved arcs.
    if (len1 > 1e-5 && len2 > 1e-5 && cross / (len1 * len2) < 0.008 && (len1 + len2) < 12.0) {
      continue
    }
    out.push(cur)
  }
  return out.length >= 3 ? out : dedup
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
        const geo: GeoPoint[] = []
        for (let k = 0; k < loop.length; k++) {
          const p = loop[k]
          const globalC = c0 + (p.x - 1.0)
          const globalR = r0 + (p.y - 1.0)
          const lon = clamp(-180 + (globalC / cols) * 360, -MAX_LON_CLAMP, MAX_LON_CLAMP)
          const lat = clamp(90 - (globalR / rows) * 180, -MAX_LAT_FILL, MAX_LAT_FILL)
          geo.push({ latitude: lat, longitude: lon })
        }
        const compact = compactPolygon(geo)
        if (compact.length >= 3) {
          // Ensure consistent CCW winding in (lon, lat) space for spherical polygon fill.
          if (signedAreaGeo(compact) < 0) {
            compact.reverse()
          }
          polygons.push(compact)
        }
      }
    }
  }
  return polygons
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

// Trace ONLY true threshold-crossing contour chains on the periodic global vertex field
// (no synthetic border padding at poles or antimeridian -> zero fake polar circles or ±180° lines).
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
        // Unwrap longitude step continuously across the 0/cols boundary before smoothing.
        let nx = nextSeg.sx
        let ex = nextSeg.ex
        const dx = nx - lastX
        if (dx > cols * 0.5) {
          nx -= cols
          ex -= cols
        } else if (dx < -cols * 0.5) {
          nx += cols
          ex += cols
        }
        pts.push({ x: nx, y: nextSeg.sy })
        lastX = ex
        lastY = nextSeg.ey
        currKey = nextSeg.endKey
      }
      const isClosed = currKey === startKey && Math.abs(lastX - pts[0].x) < cols * 0.5
      if (!isClosed) {
        pts.push({ x: lastX, y: lastY })
      }
      if (pts.length >= 4) {
        chains.push({ pts, closed: isClosed })
      }
    }
  }

  // First trace open chains starting at nodes with in-degree 0 (e.g., contours ending near a pole).
  const allKeys = Array.from(segMap.keys())
  for (let i = 0; i < allKeys.length; i++) {
    const k = allKeys[i]
    if ((inDegree.get(k) ?? 0) === 0) {
      traceFrom(k)
    }
  }
  // Then trace all remaining closed loops.
  for (let i = 0; i < allKeys.length; i++) {
    traceFrom(allKeys[i])
  }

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
    if (ch.closed && rawPts.length >= 3) {
      rawPts.push(rawPts[0])
    }
    // Split cleanly at antimeridian jumps with exact latitude interpolation.
    let seg: GeoPoint[] = []
    for (let k = 0; k < rawPts.length; k++) {
      const cur = rawPts[k]
      if (seg.length > 0) {
        const prev = seg[seg.length - 1]
        const dLon = cur.longitude - prev.longitude
        if (Math.abs(dLon) > 180) {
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
    if (seg.length >= 2) {
      polylines.push(seg)
    }
  }
  return polylines
}

function buildLayerFromVertexField(
  verts: Float32Array,
  cols: number,
  rows: number,
  threshold: number,
  minAreaCells: number
): VectorLayer {
  return {
    fillPolygons: extractOctantFillPolygons(verts, cols, rows, threshold, minAreaCells),
    outlinePolylines: extractTrueOutlines(verts, cols, rows, threshold)
  }
}

export function buildSolarEclipseVectorLayers(
  grid: string,
  cols: number,
  rows: number
): SolarVectorLayers {
  if (cols < 8 || rows < 4 || grid.length < cols * rows) {
    return {
      partial: { fillPolygons: [], outlinePolylines: [] },
      deepPartial: { fillPolygons: [], outlinePolylines: [] }
    }
  }
  // Grid values are encoded as '0' (none), '1' (partial >2%), '2' (deep partial >=50%), '3' (central >=98%).
  const raw = new Float32Array(cols * rows)
  for (let i = 0; i < cols * rows; i++) {
    const ch = grid.charCodeAt(i) - 48
    raw[i] = ch > 0 ? Math.min(3, ch) : 0.0
  }
  const verts = buildVertexField(raw, cols, rows)
  return {
    partial: buildLayerFromVertexField(verts, cols, rows, 0.5, 1.0),
    deepPartial: buildLayerFromVertexField(verts, cols, rows, 1.5, 0.8)
  }
}

export function buildLunarEclipseVectorLayers(
  subLunarPoints: number[][]
): LunarVectorLayers {
  if (subLunarPoints.length === 0) {
    return {
      visible: { fillPolygons: [], outlinePolylines: [] },
      fullVisible: { fillPolygons: [], outlinePolylines: [] }
    }
  }
  const cols = 96
  const rows = 48
  const nSub = subLunarPoints.length
  const subSinLat: number[] = []
  const subCosLat: number[] = []
  const subLonRad: number[] = []
  for (let k = 0; k < nSub; k++) {
    const pt = subLunarPoints[k]
    if (!Array.isArray(pt) || pt.length < 2) continue
    const latR = pt[0] * RAD_PER_DEG
    subSinLat.push(Math.sin(latR))
    subCosLat.push(Math.cos(latR))
    subLonRad.push(pt[1] * RAD_PER_DEG)
  }
  const count = subSinLat.length
  if (count === 0) {
    return {
      visible: { fillPolygons: [], outlinePolylines: [] },
      fullVisible: { fillPolygons: [], outlinePolylines: [] }
    }
  }

  // Match C++ main umbral stage (U1..U4 = indices 1..3 when 5 points [P1,U1,Max,U4,P4] are provided)
  // for "Full Visibility", while keeping all points for outer "Rise/Set Partial Visibility".
  const uStart = count >= 5 ? 1 : 0
  const uEnd = count >= 5 ? 3 : (count - 1)
  const maxSinField = new Float32Array(cols * rows)
  const minMainSinField = new Float32Array(cols * rows)
  for (let r = 0; r < rows; r++) {
    const latRad = (90 - ((r + 0.5) / rows) * 180) * RAD_PER_DEG
    const sinLat = Math.sin(latRad)
    const cosLat = Math.cos(latRad)
    const rowOff = r * cols
    for (let c = 0; c < cols; c++) {
      const lonRad = (-180 + ((c + 0.5) / cols) * 360) * RAD_PER_DEG
      let maxAlt = -2.0
      let minMainAlt = 2.0
      for (let k = 0; k < count; k++) {
        const s = sinLat * subSinLat[k] + cosLat * subCosLat[k] * Math.cos(lonRad - subLonRad[k])
        if (s > maxAlt) maxAlt = s
        if (k >= uStart && k <= uEnd && s < minMainAlt) minMainAlt = s
      }
      maxSinField[rowOff + c] = maxAlt
      minMainSinField[rowOff + c] = minMainAlt
    }
  }

  const maxVerts = buildVertexField(maxSinField, cols, rows)
  const minVerts = buildVertexField(minMainSinField, cols, rows)
  return {
    visible: buildLayerFromVertexField(maxVerts, cols, rows, -0.008, 1.0),
    fullVisible: buildLayerFromVertexField(minVerts, cols, rows, -0.008, 1.0)
  }
}

// Build a spherical geodesic circle polygon around (centerLat, centerLon) with given radius in km.
// Used for the Greatest Eclipse golden beacon so it drapes crisply on the 3D globe.
export function buildGeodesicCircle(
  centerLatDeg: number,
  centerLonDeg: number,
  radiusKm: number,
  segments: number = 28
): GeoPoint[] {
  const earthRadiusKm = 6371.0
  const angDist = clamp(radiusKm / earthRadiusKm, 0.001, 0.35)
  const lat1 = clamp(centerLatDeg, -84.0, 84.0) * RAD_PER_DEG
  const lon1 = centerLonDeg * RAD_PER_DEG
  const sinLat1 = Math.sin(lat1)
  const cosLat1 = Math.cos(lat1)
  const sinD = Math.sin(angDist)
  const cosD = Math.cos(angDist)
  const pts: GeoPoint[] = []
  for (let i = 0; i < segments; i++) {
    const brng = (i / segments) * Math.PI * 2
    const lat2 = Math.asin(clamp(sinLat1 * cosD + cosLat1 * sinD * Math.cos(brng), -1, 1))
    const lon2 = lon1 + Math.atan2(Math.sin(brng) * sinD * cosLat1, cosD - sinLat1 * Math.sin(lat2))
    let lonDeg = lon2 / RAD_PER_DEG
    while (lonDeg > 180) lonDeg -= 360
    while (lonDeg < -180) lonDeg += 360
    pts.push({
      latitude: clamp(lat2 / RAD_PER_DEG, -84.8, 84.8),
      longitude: clamp(lonDeg, -MAX_LON_CLAMP, MAX_LON_CLAMP)
    })
  }
  return pts
}
