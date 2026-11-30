// Exact 3D Mist Mountain heightfield & Stereographic terrain mesh builder,
// ported directly from src/core/modules/MistTerrain.hpp so the startup dot wave
// and connected 3D wireframe terrain mesh match the live AtmosphereMist ridges 1:1 pixel-for-pixel.

import { GUEREINS_LAUNCH_ALT_RAD, GUEREINS_LAUNCH_FOV_DEG } from './GuereinsStartupProps'

const EYE_HEIGHT: number = 48.0

interface MistLayerDesign {
  radius: number
  height: number
  width: number
  phase: number
}

interface MistLongCrest {
  bearing: number
  width: number
  height: number
  onset: number
  rise: number
  fade: number
  end: number
  radii: number[]
  offsets: number[]
}

const LAYERS: MistLayerDesign[] = [
  { radius: 210.0, height: 30.0, width: 82.0, phase: 0.3 },
  { radius: 530.0, height: 50.0, width: 155.0, phase: 2.1 },
  { radius: 1250.0, height: 100.0, width: 340.0, phase: 4.6 },
  { radius: 2600.0, height: 160.0, width: 670.0, phase: 1.2 }
]

const LONG_CRESTS: MistLongCrest[] = [
  { bearing: 7.0, width: 1.05, height: 1.0, onset: 25.0, rise: 160.0, fade: 1550.0, end: 2500.0,
    radii: [30.0, 240.0, 660.0, 1350.0, 2500.0], offsets: [-4.0, 14.0, -13.0, 12.0, -3.0] },
  { bearing: 67.0, width: 0.86, height: 0.77, onset: 95.0, rise: 260.0, fade: 1850.0, end: 2900.0,
    radii: [80.0, 410.0, 980.0, 1680.0, 2900.0], offsets: [8.0, -12.0, 15.0, -9.0, 2.0] },
  { bearing: 129.0, width: 1.20, height: 0.88, onset: 45.0, rise: 190.0, fade: 1700.0, end: 2700.0,
    radii: [40.0, 300.0, 830.0, 1530.0, 2700.0], offsets: [-7.0, 11.0, -16.0, 8.0, -2.0] },
  { bearing: 194.0, width: 0.95, height: 1.08, onset: 150.0, rise: 330.0, fade: 2050.0, end: 3200.0,
    radii: [130.0, 530.0, 1160.0, 2050.0, 3200.0], offsets: [5.0, -15.0, 12.0, -11.0, 3.0] },
  { bearing: 254.0, width: 1.15, height: 0.80, onset: 20.0, rise: 140.0, fade: 1450.0, end: 2350.0,
    radii: [25.0, 210.0, 560.0, 1180.0, 2350.0], offsets: [-3.0, 16.0, -10.0, 13.0, -4.0] },
  { bearing: 316.0, width: 0.90, height: 0.94, onset: 85.0, rise: 230.0, fade: 1800.0, end: 2800.0,
    radii: [70.0, 360.0, 900.0, 1770.0, 2800.0], offsets: [6.0, -11.0, 16.0, -13.0, 1.0] }
]

function smooth(low: number, high: number, value: number): number {
  const unit = Math.max(0.0, Math.min(1.0, (value - low) / (high - low)))
  return unit * unit * (3.0 - 2.0 * unit)
}

function layerProfileRadius(design: MistLayerDesign, angle: number): number {
  const phase = design.phase
  const proximity = 1.0 - smooth(210.0, 1250.0, design.radius)
  return design.radius * (1.0 + 0.18 * Math.cos(2.0 * angle + phase)
    + 0.085 * Math.sin(3.0 * angle - 1.7 * phase) + 0.035 * Math.cos(5.0 * angle + 0.8 * phase)
    + (0.045 + 0.085 * proximity) * Math.sin(4.0 * angle - 1.2 * phase)
    + (0.018 + 0.035 * proximity) * Math.sin(7.0 * angle + 1.9 * phase))
}

function layerProfileElevation(design: MistLayerDesign, angle: number): number {
  const phase = design.phase
  const proximity = 1.0 - smooth(210.0, 1250.0, design.radius)
  const extra = design.radius > 2000.0
    ? (0.035 * Math.sin(18.0 * angle + 0.7) + 0.018 * Math.cos(31.0 * angle - 1.1))
    : 0.0
  return design.height * (1.0 + 0.24 * Math.sin(2.0 * angle - phase)
    + 0.13 * Math.cos(3.0 * angle + 1.3 * phase)
    + 0.16 * Math.sin((proximity > 0.5 ? 4.0 : 6.0) * angle + 1.6 * phase)
    + 0.075 * Math.cos((proximity > 0.5 ? 7.0 : 11.0) * angle - 0.9 * phase)
    + extra)
}

function layerProfileWidth(design: MistLayerDesign, angle: number): number {
  const phase = design.phase
  return design.width * (1.0 + 0.18 * Math.sin(angle + phase) + 0.09 * Math.cos(3.0 * angle - phase))
}

function longCrestBearing(design: MistLongCrest, radius: number): number {
  let section = 0
  while (section < 3 && radius > design.radii[section + 1]) section++
  const fraction = smooth(design.radii[section], design.radii[section + 1], radius)
  return (design.bearing + design.offsets[section]
    + fraction * (design.offsets[section + 1] - design.offsets[section])) * Math.PI / 180.0
}

export function mistTerrainHeight(east: number, north: number): number {
  const radius = Math.hypot(east, north)
  const angle = Math.atan2(north, east)
  let elevation = -22.0
  for (let i = 0; i < LAYERS.length; i++) {
    const design = LAYERS[i]
    const pr = layerProfileRadius(design, angle)
    const offset = radius - pr
    const flank = offset < 0.0 ? 1.0 : 0.60
    const across = Math.abs(offset) / (layerProfileWidth(design, angle) * flank)
    if (across >= 2.5) continue
    const rounded = Math.sqrt(across * across + 0.0025) - 0.05
    const shape = Math.exp(-1.25 * rounded - 0.45 * across * across) * (1.0 - smooth(2.0, 2.5, across))
    elevation += layerProfileElevation(design, angle) * shape * smooth(0.0, 0.45 * pr, radius)
  }
  for (let i = 0; i < LONG_CRESTS.length; i++) {
    const design = LONG_CRESTS[i]
    const envelope = smooth(design.onset, design.onset + design.rise, radius)
      * (1.0 - smooth(design.fade, design.end, radius))
    if (envelope <= 0.0) continue
    const bearing = longCrestBearing(design, radius)
    const delta = Math.atan2(Math.sin(angle - bearing), Math.cos(angle - bearing))
    const signedDistance = radius * delta
    const width = design.width * (45.0 + 0.135 * radius)
    const flank = signedDistance < 0.0 ? 0.64 : 1.0
    const across = Math.abs(signedDistance) / (width * flank)
    if (across >= 2.5) continue
    const rounded = Math.sqrt(across * across + 0.04) - 0.2
    const shape = Math.exp(-1.25 * rounded - 0.45 * across * across) * (1.0 - smooth(2.0, 2.5, across))
    const crest = design.height * (48.0 + 0.045 * radius) * envelope * shape
    const existing = elevation + 22.0
    const blend = Math.max(0.0, 10.0 - Math.abs(existing - crest)) / 10.0
    elevation = -22.0 + Math.max(existing, crest)
      + blend * blend * 2.5 * smooth(0.0, 10.0, Math.min(existing, crest))
  }
  return elevation
}

export interface MistTerrainMeshData {
  rings: number
  cols: number
  // Ring-major [ring * cols + col], ordered FAR -> NEAR (ring 0 = farthest horizon, ring rings-1 = nearest foreground)
  xs: number[]
  ys: number[]
  isCrestRing: boolean[]
  // Exact projected outer skyline polygon across the full viewport width (for 1:1 Frame-0 opaque mountain silhouette!)
  skylineXs: number[]
  skylineYs: number[]
}

function projectMist3D(
  east: number,
  north: number,
  up: number,
  width: number,
  height: number,
  camCos: number,
  camSin: number,
  pixelPerRad: number
): number[] {
  const len = Math.sqrt(east * east + north * north + up * up)
  if (len < 1e-6) return [width * 0.5, height + 50]
  const nx = east / len
  const ny = north / len
  const nz = up / len
  const fwd = nx * camCos + nz * camSin
  const right = -ny
  const upView = -nx * camSin + nz * camCos
  const denom = Math.max(0.05, 0.5 * (1.0 + fwd))
  const f = 1.0 / denom
  return [width * 0.5 + right * f * pixelPerRad, height * 0.5 - upView * f * pixelPerRad]
}

export function buildMistTerrainMesh(width: number, height: number): MistTerrainMeshData {
  // Ordered FAR -> NEAR using the exact MistTerrain anchor rings + intermediate slope rings so
  // the 3D wireframe hugs every real mountain crest, ridge flank, and valley pixel-for-pixel!
  const logicalKnots: number[] = [
    116, 112, 102, 91, 80, 70, 59, 48, 40, 32, 24, 18, 12, 7
  ]
  const crestFlags: boolean[] = [
    false, true, false, false, true, false, false, true, false, false, true, false, false, false
  ]
  const rings = logicalKnots.length
  const cols = 38

  const camCos = Math.cos(GUEREINS_LAUNCH_ALT_RAD)
  const camSin = Math.sin(GUEREINS_LAUNCH_ALT_RAD)
  const halfFovRad = GUEREINS_LAUNCH_FOV_DEG * Math.PI / 360.0
  const pixelPerRad = 0.5 * Math.min(width, height) / (2.0 * Math.tan(halfFovRad * 0.5))

  const knotIndices: number[] = [0, 24, 48, 80, 112, 127]

  const xs: number[] = new Array(rings * cols)
  const ys: number[] = new Array(rings * cols)

  const azStartDeg = -60.0
  const azEndDeg = 60.0

  for (let c = 0; c < cols; c++) {
    const azDeg = azStartDeg + (azEndDeg - azStartDeg) * (c / (cols - 1))
    const azRad = azDeg * Math.PI / 180.0
    const cosAz = Math.cos(azRad)
    const sinAz = Math.sin(azRad)
    const angle = -azRad // atan2(north, east) where east = r*cos(az), north = -r*sin(az)

    const anchors: number[] = [
      3.0,
      layerProfileRadius(LAYERS[0], angle),
      layerProfileRadius(LAYERS[1], angle),
      layerProfileRadius(LAYERS[2], angle),
      layerProfileRadius(LAYERS[3], angle),
      4200.0
    ]

    for (let r = 0; r < rings; r++) {
      const k = logicalKnots[r]
      let interval = 0
      while (interval < 4 && k > knotIndices[interval + 1]) interval++
      const frac = (k - knotIndices[interval]) / (knotIndices[interval + 1] - knotIndices[interval])
      const rad = anchors[interval] + frac * (anchors[interval + 1] - anchors[interval])
      const east = rad * cosAz
      const north = -rad * sinAz
      const up = mistTerrainHeight(east, north) - EYE_HEIGHT
      const pt = projectMist3D(east, north, up, width, height, camCos, camSin, pixelPerRad)
      xs[r * cols + c] = pt[0]
      ys[r * cols + c] = pt[1]
    }
  }

  // Compute exact outer mountain skyline across 64 columns for 100% gap-free Frame-0 dark silhouette!
  const skyCols = 64
  const skylineXs: number[] = new Array(skyCols)
  const skylineYs: number[] = new Array(skyCols)
  for (let c = 0; c < skyCols; c++) {
    const azDeg = -64.0 + 128.0 * (c / (skyCols - 1))
    const azRad = azDeg * Math.PI / 180.0
    const cosAz = Math.cos(azRad)
    const sinAz = Math.sin(azRad)
    let bestY = height + 40
    let bestX = width * (c / (skyCols - 1))
    for (let rad = 90.0; rad <= 3600.0; rad += 55.0) {
      const east = rad * cosAz
      const north = -rad * sinAz
      const up = mistTerrainHeight(east, north) - EYE_HEIGHT
      const pt = projectMist3D(east, north, up, width, height, camCos, camSin, pixelPerRad)
      if (pt[1] < bestY) {
        bestY = pt[1]
        bestX = pt[0]
      }
    }
    skylineXs[c] = bestX
    skylineYs[c] = bestY
  }

  return {
    rings,
    cols,
    xs,
    ys,
    isCrestRing: crestFlags,
    skylineXs,
    skylineYs
  }
}
