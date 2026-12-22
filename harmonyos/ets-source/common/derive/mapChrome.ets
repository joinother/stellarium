// 全屏地图共用 Chrome 尺寸计算（纯函数，无 UI/NAPI/store 依赖）。
// 地点选点地图、日月食地图与掩凌地图共用同一安全区与相机 padding 规则，
// 以保持顶部大底框、原生指南针、右侧工具列和底部卡片位置一致。

// 全屏交互地图统一缩放范围（地点选点、日月食地图与掩凌地图共用）。
// 地点选点允许的街道级最大倍率（20）和最小倍率（2）在此唯一定义。
export const FULLSCREEN_MAP_MIN_ZOOM: number = 2
export const FULLSCREEN_MAP_MAX_ZOOM: number = 20

export interface MapChromePadding {
  left: number
  top: number
  right: number
  bottom: number
}

export function mapChromeSafeInset(insetVp: number, dialogMode: boolean = false): number {
  if (dialogMode) return 12
  const safe = Number.isFinite(insetVp) ? Math.max(0, insetVp) : 0
  return Math.max(safe, 24) + 8
}

export interface MapDialogLayout {
  dialogMode: boolean
  panelWidth: number
  panelHeight: number
  panelLeft: number
  panelTop: number
  skyWidth: number
  skyHeight: number
}

export function defaultMapDialogLayout(): MapDialogLayout {
  return { dialogMode: false, panelWidth: 0, panelHeight: 0, panelLeft: 0, panelTop: 0, skyWidth: 0, skyHeight: 0 }
}

export function makeMapDialogLayout(dialogMode: boolean, panelWidth: number, panelHeight: number,
  panelLeft: number, panelTop: number, skyWidth: number, skyHeight: number): MapDialogLayout {
  return {
    dialogMode: dialogMode === true,
    panelWidth: Number.isFinite(panelWidth) ? Math.max(0, panelWidth) : 0,
    panelHeight: Number.isFinite(panelHeight) ? Math.max(0, panelHeight) : 0,
    panelLeft: Number.isFinite(panelLeft) ? Math.max(0, panelLeft) : 0,
    panelTop: Number.isFinite(panelTop) ? Math.max(0, panelTop) : 0,
    skyWidth: Number.isFinite(skyWidth) ? Math.max(0, skyWidth) : 0,
    skyHeight: Number.isFinite(skyHeight) ? Math.max(0, skyHeight) : 0
  }
}

export type MapTopPanelKind = 'header' | 'eclipse' | 'generic'

// 顶部玻璃卡实际高度（vp）：header-only 约 56，含图例约 84，含事件切换+筛选约 128。
export function mapTopPanelHeight(kind: MapTopPanelKind): number {
  if (kind === 'generic') return 128
  if (kind === 'eclipse') return 84
  return 56
}

export function mapChromePadding(insetTopVp: number, insetBottomVp: number,
  dialogMode: boolean, wide: boolean, genericMode: boolean,
  topPanelKind?: MapTopPanelKind, measuredTopPanelHeight?: number): MapChromePadding {
  const safeTop = mapChromeSafeInset(insetTopVp, dialogMode)
  const safeBottom = mapChromeSafeInset(insetBottomVp, dialogMode)
  let topReserve = wide && !dialogMode ? 84 : 104
  if (measuredTopPanelHeight !== undefined && Number.isFinite(measuredTopPanelHeight) && measuredTopPanelHeight > 0) {
    topReserve = measuredTopPanelHeight + 24
  } else if (topPanelKind !== undefined) {
    topReserve = mapTopPanelHeight(topPanelKind) + 24
  }
  return {
    left: wide && !dialogMode ? 16 : 12,
    right: wide && !dialogMode ? 16 : 12,
    top: safeTop + topReserve,
    bottom: safeBottom + (genericMode ? 232 : (wide && !dialogMode ? 204 : 212))
  }
}
