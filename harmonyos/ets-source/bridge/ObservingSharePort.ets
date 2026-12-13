import { image } from '@kit.ImageKit'
import { MediaSaveResult } from './MediaPort'

// 观测记录分享图能力端口（宿主实现；控制器/面板不 import ArkUI/ScanKit/image/photoAccessHelper/fileIo）。
// 覆盖：用户配图选择与沙箱拷贝、图片解码、二维码生成、已挂载组件快照、PNG 编码、
// 系统分享/另存为与文件清理（OBSERVING-LIST-RECORD-SHARE.md §8.6）。
export interface ObservingSharePort {
  // 用户选择一张配图并复制到 filesDir/observing-hero；取消/失败返回 ''。
  pickHeroImage(): Promise<string>
  // 解码到不超过 maxWidth×maxHeight 的 PixelMap（保持宽高比）。
  decodeImage(path: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap>
  // 解码 app.media 资源（按资源名，如 calendar_uranus_detail）为 PixelMap。
  decodeMediaImage(resName: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap>
  // ScanKit 生成 size×size 的 QR PixelMap（LEVEL_M）。
  generateQr(text: string, size: number): Promise<image.PixelMap>
  // 已挂载组件的 componentSnapshot（waitUntilRenderFinished）。
  captureCard(id: string): Promise<image.PixelMap>
  // 把 PixelMap 编码为 PNG 写入 path（调用方负责目录存在）。
  packPng(pixelMap: image.PixelMap, path: string): Promise<void>
  // 在已写入的 PNG 的 IEND 前插入 UTF-8 iTXt 数据块（keyword + text）。
  embedPngText(path: string, keyword: string, text: string): Promise<void>
  // 读取 PNG iTXt 文本；无该块返回 ''（CLI 回读与「从分享图导入」共用）。
  readPngText(path: string, keyword: string): string
  releasePixelMap(pixelMap: image.PixelMap | undefined): void
  // 应用 cacheDir（分享图/JSON 固定缓存路径的根）。
  cacheDir(): string
  // 解析 Stellarium 资源相对路径为沙箱绝对路径；不存在返回 ''。
  resolveDetailAsset(relativePath: string): Promise<string>
  // 确保目录存在（分享缓存）。
  ensureDir(path: string): void
  // 文件字节数；失败返回 0。
  fileSize(path: string): number
  // 只保留最近 keepCount 个 observing-share-*.png；keepPath 不参与删除。
  pruneShareCache(dir: string, keepPath: string, keepCount: number): void
  sharePng(path: string, fileName: string, onDone: (ok: boolean) => void): void
  savePngAs(path: string, fileName: string, onDone: (result: MediaSaveResult) => void): void
  deleteFile(path: string): void
  fileExists(path: string): boolean
}
