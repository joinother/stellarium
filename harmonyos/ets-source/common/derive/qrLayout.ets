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
