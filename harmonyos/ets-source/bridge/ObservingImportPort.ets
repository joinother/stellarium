import { MediaImportResult } from './MediaPort'

// 观测列表导入来源（宿主实现）：文件 picker / 扫码 / 固定缓存写出。
// 控制器不 import CoreFileKit / ScanKit / AbilityKit，也不触碰 UI 上下文。
export type ObservingScanStatus = 'ok' | 'cancelled' | 'permission' | 'failed'

export interface ObservingScanResult {
  status: ObservingScanStatus
  text: string
}

export type ObservingImageTextStatus = 'ok' | 'cancelled' | 'missing' | 'failed'

export interface ObservingImageTextResult {
  status: ObservingImageTextStatus
  text: string
}

export interface ObservingImportPort {
  // 选择 JSON / .sol / .ol 文件并复制到应用目录；用户取消时返回 cancelled。
  pickJsonFile(): Promise<MediaImportResult>
  // 相册选择分享图并读取指定 PNG iTXt keyword；文件被压缩/截图后返回 missing。
  pickPngText(keyword: string): Promise<ObservingImageTextResult>
  readTextFile(path: string, maxBytes: number, label: string): string
  deleteFile(path: string): void
  // CLI 导出固定缓存路径；返回写入后的绝对路径。
  writeCacheText(fileName: string, text: string): string
  // 系统 ScanKit 扫码；权限、取消与失败在此归一化。
  scanQr(): Promise<ObservingScanResult>
  // 旧版 Preferences observingList 负载（一次性迁移）；无数据返回空串。
  readLegacyObservingJson(): Promise<string>
}
