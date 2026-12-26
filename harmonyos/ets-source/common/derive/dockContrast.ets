// Dock 页签前景色与背景明暗策略（纯决策，不读组件/存储/UI）。

export enum DockBackdropTone {
  Dark = 0,
  Light = 1
}

export enum DockContrastMode {
  Auto = 0,
  ForceDarkBackdrop = 1,
  ForceLightBackdrop = 2
}

export interface DockTabColors {
  selectedColor: ResourceColor
  unselectedColor: ResourceColor
}

export interface DockToneDecision {
  tone: DockBackdropTone
  pendingTone: DockBackdropTone
  pendingCount: number
}

const TONE_HYSTERESIS: number = 7

export const DOCK_LUMA_SMOOTH_ALPHA: number = 0.35
export const DOCK_TONE_CONFIRM_COUNT: number = 2
export const DOCK_TONE_TRANSITION_MS: number = 320
export const DOCK_FALLBACK_OPACITY_DEFAULT: number = 85
export const DOCK_PRESS_GLOW_NIGHT_COLOR: string = '#B3261E'

// 材质按压光晕颜色：日间白色；夜间跟随红黑配色使用深红，避免夜间点按闪白。
export function resolveDockPressGlowColor(night: boolean): string {
  return night ? DOCK_PRESS_GLOW_NIGHT_COLOR : '#FFFFFF'
}

// 沉浸材质关闭（夜间默认/调试关闭/不支持）时的兜底胶囊底色：
// 沿用主题 overlayPanel 基色（夜间深红黑 190604、日间深蓝黑 0F141E），不透明度可调。
export function resolveDockFallbackBarColor(night: boolean, opacityPercent: number): string {
  const clamped = Number.isFinite(opacityPercent)
    ? Math.max(0, Math.min(100, opacityPercent))
    : DOCK_FALLBACK_OPACITY_DEFAULT
  const alphaHex = Math.round(clamped * 255 / 100).toString(16).padStart(2, '0').toUpperCase()
  return '#' + alphaHex + (night ? '190604' : '0F141E')
}

interface DockRgbaColor {
  r: number
  g: number
  b: number
  a: number
  valid: boolean
}

function parseDockHexColor(input: ResourceColor): DockRgbaColor {
  if (typeof input !== 'string') {
    return { r: 0, g: 0, b: 0, a: 255, valid: false }
  }
  let hex = input.trim()
  if (hex.startsWith('#')) hex = hex.substring(1)
  if (hex.length === 6) hex = 'FF' + hex
  if (hex.length !== 8) {
    return { r: 0, g: 0, b: 0, a: 255, valid: false }
  }
  const a = parseInt(hex.substring(0, 2), 16)
  const r = parseInt(hex.substring(2, 4), 16)
  const g = parseInt(hex.substring(4, 6), 16)
  const b = parseInt(hex.substring(6, 8), 16)
  const valid = Number.isFinite(a) && Number.isFinite(r) && Number.isFinite(g) && Number.isFinite(b)
  return { r: r, g: g, b: b, a: a, valid: valid }
}

function hexColorByte(value: number): string {
  const clamped = Math.max(0, Math.min(255, Math.round(value)))
  const text = clamped.toString(16).toUpperCase()
  return text.length < 2 ? '0' + text : text
}

function formatDockRgbaColor(color: DockRgbaColor): string {
  const rgb = hexColorByte(color.r) + hexColorByte(color.g) + hexColorByte(color.b)
  if (color.a >= 255) return '#' + rgb
  return '#' + hexColorByte(color.a) + rgb
}

function clampDockBlend(value: number): number {
  if (!Number.isFinite(value)) return 1
  return Math.max(0, Math.min(1, value))
}

// 平滑曲线：用于深浅配色切换时的颜色插值进度。
export function easeDockToneBlend(linear: number): number {
  const t = clampDockBlend(linear)
  return t * t * (3 - 2 * t)
}

// 在两个主题颜色之间按进度线性插值；非 hex 颜色或无效进度直接回退到目标色。
export function blendDockColor(from: ResourceColor, to: ResourceColor, progress: number): ResourceColor {
  const t = clampDockBlend(progress)
  if (t <= 0) return from
  if (t >= 1) return to
  const a = parseDockHexColor(from)
  const b = parseDockHexColor(to)
  if (!a.valid || !b.valid) return to
  return formatDockRgbaColor({
    r: a.r + (b.r - a.r) * t,
    g: a.g + (b.g - a.g) * t,
    b: a.b + (b.b - a.b) * t,
    a: a.a + (b.a - a.a) * t,
    valid: true
  })
}

export function blendDockTabColors(from: DockTabColors, to: DockTabColors, progress: number): DockTabColors {
  return {
    selectedColor: blendDockColor(from.selectedColor, to.selectedColor, progress),
    unselectedColor: blendDockColor(from.unselectedColor, to.unselectedColor, progress)
  }
}

export function clampDockLuminance(value: number): number {
  if (!Number.isFinite(value)) return 0
  return Math.max(0, Math.min(100, value))
}

// 短时间平滑；首次有效样本直接采用。负值表示无效样本，保留上一次。
export function smoothDockLuminance(previous: number, sample: number): number {
  if (!Number.isFinite(sample) || sample < 0) return previous
  const next = clampDockLuminance(sample)
  if (!Number.isFinite(previous) || previous < 0) return next
  return clampDockLuminance(previous + (next - previous) * DOCK_LUMA_SMOOTH_ALPHA)
}

// luminance 为 0–100 的感知亮度；阈值附近保留上一状态，避免背景运动时闪烁。
export function resolveDockBackdropTone(luminance: number, previous: DockBackdropTone,
  threshold: number, mode: DockContrastMode): DockBackdropTone {
  if (mode === DockContrastMode.ForceDarkBackdrop) return DockBackdropTone.Dark
  if (mode === DockContrastMode.ForceLightBackdrop) return DockBackdropTone.Light
  const value = clampDockLuminance(luminance)
  const center = clampDockLuminance(threshold)
  if (value >= center + TONE_HYSTERESIS) return DockBackdropTone.Light
  if (value <= center - TONE_HYSTERESIS) return DockBackdropTone.Dark
  return previous
}

// 控制器连续确认两次跨阈值后才切换，避免拖动星空时来回跳色。
export function stepDockTone(previous: DockToneDecision, luminance: number, threshold: number,
  mode: DockContrastMode): DockToneDecision {
  if (mode !== DockContrastMode.Auto) {
    return {
      tone: mode === DockContrastMode.ForceLightBackdrop ? DockBackdropTone.Light : DockBackdropTone.Dark,
      pendingTone: previous.pendingTone,
      pendingCount: 0
    }
  }
  if (!Number.isFinite(luminance) || luminance < 0) return previous
  const candidate = resolveDockBackdropTone(luminance, previous.tone, threshold, mode)
  if (candidate === previous.tone) {
    return { tone: previous.tone, pendingTone: previous.tone, pendingCount: 0 }
  }
  const count = candidate === previous.pendingTone ? previous.pendingCount + 1 : 1
  if (count >= DOCK_TONE_CONFIRM_COUNT) {
    return { tone: candidate, pendingTone: candidate, pendingCount: 0 }
  }
  return { tone: previous.tone, pendingTone: candidate, pendingCount: count }
}

// 强制调试模式立即覆盖色调；自动模式使用控制器写入的已确认色调。
export function resolveDockDisplayTone(mode: DockContrastMode, resolvedTone: DockBackdropTone): DockBackdropTone {
  if (mode === DockContrastMode.ForceDarkBackdrop) return DockBackdropTone.Dark
  if (mode === DockContrastMode.ForceLightBackdrop) return DockBackdropTone.Light
  return resolvedTone
}

// 夜间固定红阶，不随背景改成深色/蓝色；关闭面板时选中项也使用普通前景色。
export function resolveDockTabColors(night: boolean, tone: DockBackdropTone, panelVisible: boolean,
  active: ResourceColor, idle: ResourceColor, activeOnLight: ResourceColor,
  idleOnLight: ResourceColor): DockTabColors {
  const unselected = night ? idle : (tone === DockBackdropTone.Light ? idleOnLight : idle)
  const activeColor = night ? active : (tone === DockBackdropTone.Light ? activeOnLight : active)
  return {
    selectedColor: panelVisible ? activeColor : unselected,
    unselectedColor: unselected
  }
}
