// Dock 背景亮度端口：控制器只读取原生超低频采样结果并回传归一化采样矩形，
// 不直接触碰 libentry.so / NAPI。
export interface DockBackdropPort {
  // 最近一次有效感知亮度（0–100）；尚无样本返回 -1。
  readLuma(): number
  // 更新归一化 Dock 采样矩形（左上角原点，0–1）。
  setSampleRect(left: number, top: number, width: number, height: number): void
}
