// QR 符号静区纯计算（§16.2.2）。
// ScanKit 的位图尺度/版本随内容变化；固定的 14px/7px 衬底在低版本二维码上不足 4 个模块。
// 这里按符号模块数计算归一化输出内需要烘焙的静区，再由卡片衬底额外留白。

export const QR_QUIET_MODULES = 4
export const QR_MIN_MODULES = 21
export const QR_MAX_MODULES = 177

// 由符号跨度和左上角定位图案（7 模块）的像素 run 估算模块数。
// 返回值 0 表示无法可靠估算，调用方应按 v1（21 模块）保守留白。
export function qrModuleCount(symbolSpanPx: number, finderRunPx: number): number {
  if (!Number.isFinite(symbolSpanPx) || !Number.isFinite(finderRunPx)) return 0
  if (symbolSpanPx <= 0 || finderRunPx <= 0) return 0
  const modulePitchPx = finderRunPx / 7
  if (!Number.isFinite(modulePitchPx) || modulePitchPx <= 0) return 0
  const modules = Math.round(symbolSpanPx / modulePitchPx)
  return modules >= QR_MIN_MODULES && modules <= QR_MAX_MODULES ? modules : 0
}

// 归一化输出（target×target）单边需要烘焙的静区像素数。
export function qrQuietZonePx(symbolSpanPx: number, finderRunPx: number, targetPx: number): number {
  if (!Number.isFinite(targetPx) || targetPx <= 0) return 0
  const modules = qrModuleCount(symbolSpanPx, finderRunPx)
  const moduleCount = modules > 0 ? modules : QR_MIN_MODULES
  return Math.ceil(QR_QUIET_MODULES * targetPx / moduleCount)
}

// QR 版本模块数必须满足 17 + 4×version；把估算值吸附到最近的合法值。
export function qrVersionModuleCount(estimate: number): number {
  if (!Number.isFinite(estimate)) return 0
  const version = Math.round((estimate - 17) / 4)
  if (version < 1 || version > 40) return 0
  return 17 + 4 * version
}

export interface QrRenderPlan {
  modules: number
  modulePx: number
  symbolPx: number
  offsetPx: number
}

// 按整数像素/模块渲染。2.86px 这类非整数网格会让浏览器内置扫码误采样，
// 即使模块矩阵完全正确也报“无法识别二维码”；取最大整数 modulePx，并保证
// 烘焙静区 + 卡片白边衬底（tileMarginPx）合计仍 ≥4 个模块。
export function qrRenderPlan(estimate: number, targetPx: number,
  tileMarginPx: number): QrRenderPlan {
  const modules = qrVersionModuleCount(estimate)
  if (modules === 0 || !Number.isFinite(targetPx) || targetPx <= 0) {
    return { modules: 0, modulePx: 0, symbolPx: 0, offsetPx: 0 }
  }
  const margin = Number.isFinite(tileMarginPx) && tileMarginPx > 0 ? tileMarginPx : 0
  let modulePx = Math.max(1, Math.floor(targetPx / modules))
  while (modulePx > 1) {
    const quietPx = Math.floor((targetPx - modules * modulePx) / 2)
    if (quietPx + margin >= QR_QUIET_MODULES * modulePx) break
    modulePx -= 1
  }
  const symbolPx = modules * modulePx
  return {
    modules: modules,
    modulePx: modulePx,
    symbolPx: symbolPx,
    offsetPx: Math.floor((targetPx - symbolPx) / 2)
  }
}
