import { common } from '@kit.AbilityKit'
import { uniformTypeDescriptor as utd } from '@kit.ArkData'
import { fileIo } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { UIContext } from '@kit.ArkUI'
import { generateBarcode, scanCore } from '@kit.ScanKit'
import hilog from '@ohos.hilog'
import { MediaPort, MediaSaveResult } from '../MediaPort'
import { PlatformPort } from '../PlatformPort'
import { ObservingSharePort } from '../ObservingSharePort'
import { I18n } from '../../capability/I18n'
import { qrQuietZonePx } from '../../common/derive/qrLayout'
import { resolveStellariumDetailMediaAsset } from '../../qability/StellariumResourceBootstrap'

export class HostObservingSharePort implements ObservingSharePort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private uiContextFactory: (() => UIContext) | null = null
  private expandedFactory: (() => boolean) | null = null
  private readonly mediaPort: MediaPort
  private readonly platformPort: PlatformPort

  constructor(mediaPort: MediaPort, platformPort: PlatformPort) {
    this.mediaPort = mediaPort
    this.platformPort = platformPort
  }

  configure(contextFactory: () => common.UIAbilityContext, uiContextFactory: () => UIContext,
    expandedFactory: () => boolean): void {
    this.contextFactory = contextFactory
    this.uiContextFactory = uiContextFactory
    this.expandedFactory = expandedFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) throw new Error('HostObservingSharePort not configured')
    return factory()
  }

  cacheDir(): string {
    return this.context().cacheDir
  }

  async resolveDetailAsset(relativePath: string): Promise<string> {
    try {
      const context = this.context()
      const resolvedPath = await resolveStellariumDetailMediaAsset(context.getApplicationContext(), relativePath)
      if (resolvedPath.length === 0) return ''
      const absolute = context.getApplicationContext().filesDir + '/stellarium/' + resolvedPath
      return this.fileExists(absolute) ? absolute : ''
    } catch (_e) {
      return ''
    }
  }

  ensureDir(path: string): void {
    try {
      fileIo.mkdirSync(path, true)
    } catch (_e) {
      // 目录已存在。
    }
  }

  fileSize(path: string): number {
    try {
      return fileIo.statSync(path).size
    } catch (_e) {
      return 0
    }
  }

  // 分享缓存只保留最近 keepCount 个 UI 分享文件；CLI 固定路径不参与删除。
  pruneShareCache(dir: string, keepPath: string, keepCount: number): void {
    try {
      const names = fileIo.listFileSync(dir)
      const paths: string[] = []
      const times: number[] = []
      for (const name of names) {
        if (!name.startsWith('observing-share-') || !name.endsWith('.png')) continue
        const path = dir + '/' + name
        if (path === keepPath) continue
        try {
          paths.push(path)
          times.push(fileIo.statSync(path).mtime)
        } catch (_e) {
          // 文件在扫描期间被删除时跳过。
        }
      }
      while (paths.length > keepCount) {
        let oldest = 0
        for (let i = 1; i < paths.length; i++) {
          if (times[i] < times[oldest]) oldest = i
        }
        try {
          fileIo.unlinkSync(paths[oldest])
        } catch (_e) {
          // 删除失败时仅放弃本次清理。
        }
        paths.splice(oldest, 1)
        times.splice(oldest, 1)
      }
    } catch (_e) {
      // 目录不存在或无权限时忽略。
    }
  }

  async pickHeroImage(): Promise<string> {
    try {
      const context = this.context()
      const picker = new photoAccessHelper.PhotoViewPicker()
      const options = new photoAccessHelper.PhotoSelectOptions()
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
      options.maxSelectNumber = 1
      const result = await picker.select(options)
      if (result.photoUris.length === 0) return ''
      const uri = result.photoUris[0]
      const dir = context.filesDir + '/observing-hero'
      try {
        fileIo.mkdirSync(dir, true)
      } catch (_e) {
        // 目录已存在。
      }
      const lower = uri.toLowerCase()
      const dot = lower.lastIndexOf('.')
      let extension = 'jpg'
      if (dot > 0) {
        const candidate = lower.substring(dot + 1).replace(/[^a-z0-9]/g, '')
        if (candidate.length > 0 && candidate.length <= 5) extension = candidate
      }
      const name = Date.now().toString(36) + Math.floor(Math.random() * 1679616).toString(36) + '.' + extension
      const destination = dir + '/' + name
      const sourceFile = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY)
      try {
        await fileIo.copyFile(sourceFile.fd, destination)
      } finally {
        fileIo.closeSync(sourceFile)
      }
      return destination
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] pick hero image failed: %{public}s', String(error))
      return ''
    }
  }

  async decodeImage(path: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap> {
    // 沙箱绝对路径不能直接传给 image.createImageSource（file:// URI 在真机上
    // 解析失败）；用 fd 与详情卡同一解码路径（ObjectInspectorMediaController）。
    const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
    const source = image.createImageSource(file.fd)
    try {
      return await this.pixelMapFromSource(source, maxWidth, maxHeight)
    } finally {
      try {
        source.release()
      } catch (_error) {
        // 已释放。
      }
      try {
        fileIo.closeSync(file)
      } catch (_error) {
        // 已关闭。
      }
    }
  }

  // 预渲染行星艺术图（calendar_*_detail）直接来自 app.media 资源，避免等距圆柱贴图
  // 全出血裁成一条云带。资源名由 observingHeroPlanetArtName 纯函数给出。
  async decodeMediaImage(resName: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap> {
    const bytes = await this.context().resourceManager.getMediaByName(resName)
    const source = image.createImageSource(bytes.buffer as ArrayBuffer)
    try {
      return await this.pixelMapFromSource(source, maxWidth, maxHeight)
    } finally {
      try {
        source.release()
      } catch (_error) {
        // 已释放。
      }
    }
  }

  // 同步取尺寸：异步 getImageInfo() 在个别真机/图片上可能长期不 settle，
  // 分享管线宁可解码失败也不能卡死（外层有看门狗兜底）。
  private async pixelMapFromSource(source: image.ImageSource, maxWidth: number,
    maxHeight: number): Promise<image.PixelMap> {
    const info = source.getImageInfoSync()
    const width = info.size.width
    const height = info.size.height
    const scale = Math.min(1, Math.min(maxWidth / width, maxHeight / height))
    const desiredWidth = Math.max(1, Math.round(width * scale))
    const desiredHeight = Math.max(1, Math.round(height * scale))
    return await source.createPixelMap({ desiredSize: { width: desiredWidth, height: desiredHeight } })
  }

  async generateQr(text: string, size: number): Promise<image.PixelMap> {
    const rawSize = Math.max(256, size * 2)
    const raw = await generateBarcode.createBarcode(text, {
      scanType: scanCore.ScanType.QR_CODE,
      width: rawSize,
      height: rawSize,
      margin: 1,
      level: generateBarcode.ErrorCorrectionLevel.LEVEL_M,
      // 6 位十六进制：真机上带 alpha 的 0xFFFFFFFF 会被忽略并留下透明背景，
      // 导致静区被渲染成模块色/黑底，二维码与白底之间出现黑框。
      backgroundColor: 0xFFFFFF,
      pixelMapColor: 0x000000
    })
    return await this.normalizeQrToSymbol(raw, size)
  }

  // ScanKit 的位图在真机上可能是「蓝模块 + 黑色/透明背景」，直接伸缩会把黑底
  // 一起留下，二维码在灰度相机里无法识别。这里读取原始像素，按模块色/alpha
  // 找到符号包围盒，再重建一张纯黑模块 + 纯白底的新位图；留白交给卡片底板
  // 统一控制（大码 14px / 小码 7px）。任何一步失败都退回原始位图。
  private async normalizeQrToSymbol(raw: image.PixelMap, target: number): Promise<image.PixelMap> {
    try {
      const info = raw.getImageInfoSync()
      const width = info.size.width
      const height = info.size.height
      if (width <= 0 || height <= 0) throw new Error('QR image has empty bounds')
      if (info.pixelFormat !== image.PixelMapFormat.RGBA_8888 &&
        info.pixelFormat !== image.PixelMapFormat.BGRA_8888) {
        throw new Error('QR pixel format is not RGBA/BGRA')
      }
      const stride = info.stride > 0 ? info.stride : width * 4
      const buffer = new ArrayBuffer(stride * height)
      await raw.readPixelsToBuffer(buffer)
      const bytes = new Uint8Array(buffer)
      const bgra = info.pixelFormat === image.PixelMapFormat.BGRA_8888
      const rOff = bgra ? 2 : 0
      const bOff = bgra ? 0 : 2
      const total = width * height
      let transparent = 0
      let blue = 0
      for (let y = 0; y < height; y++) {
        const row = y * stride
        for (let x = 0; x < width; x++) {
          const p = row + x * 4
          if (bytes[p + 3] < 128) transparent++
          const b = bytes[p + bOff]
          if (b > 150 && b > bytes[p + rOff] + 60 && b > bytes[p + 1] + 40) blue++
        }
      }
      const usesAlpha = transparent > total * 0.15
      const hasBlue = blue > total * 0.05
      const isModule = (p: number): boolean => {
        if (usesAlpha) return bytes[p + 3] >= 128
        if (hasBlue) {
          const b = bytes[p + bOff]
          return b > 150 && b > bytes[p + rOff] + 60 && b > bytes[p + 1] + 40
        }
        return bytes[p] < 128 && bytes[p + 1] < 128 && bytes[p + 2] < 128
      }
      let minX = width
      let minY = height
      let maxX = -1
      let maxY = -1
      for (let y = 0; y < height; y++) {
        const row = y * stride
        for (let x = 0; x < width; x++) {
          if (!isModule(row + x * 4)) continue
          if (x < minX) minX = x
          if (y < minY) minY = y
          if (x > maxX) maxX = x
          if (y > maxY) maxY = y
        }
      }
      if (maxX < minX || maxY < minY) throw new Error('QR symbol bounds not found')
      // ScanKit may paint its quiet zone with the module color when the
      // background option is ignored, leaving a solid foreground frame between
      // the QR and the white tile. Strip full-module border rows/columns
      // (two at a time to avoid eating a genuine QR edge row) so only the
      // symbol remains; the white tile supplies the real quiet zone.
      const rowFullModule = (y: number): boolean => {
        const row = y * stride
        for (let x = minX; x <= maxX; x++) {
          if (!isModule(row + x * 4)) return false
        }
        return true
      }
      const colFullModule = (x: number): boolean => {
        for (let y = minY; y <= maxY; y++) {
          if (!isModule(y * stride + x * 4)) return false
        }
        return true
      }
      for (let pass = 0; pass < 8; pass++) {
        let changed = false
        while (minY + 1 < maxY && rowFullModule(minY) && rowFullModule(minY + 1)) {
          minY++
          changed = true
        }
        while (maxY > minY + 1 && rowFullModule(maxY) && rowFullModule(maxY - 1)) {
          maxY--
          changed = true
        }
        while (minX + 1 < maxX && colFullModule(minX) && colFullModule(minX + 1)) {
          minX++
          changed = true
        }
        while (maxX > minX + 1 && colFullModule(maxX) && colFullModule(maxX - 1)) {
          maxX--
          changed = true
        }
        if (!changed) break
      }
      const spanX = maxX - minX + 1
      const spanY = maxY - minY + 1
      if (spanX < width * 0.2 || spanY < height * 0.2) throw new Error('QR symbol bounds too small')
      const side = Math.max(spanX, spanY)
      let sx = Math.round((minX + maxX + 1) / 2 - side / 2)
      let sy = Math.round((minY + maxY + 1) / 2 - side / 2)
      let sw = side
      let sh = side
      if (sx < 0) { sw += sx; sx = 0 }
      if (sy < 0) { sh += sy; sy = 0 }
      if (sx + sw > width) sw = width - sx
      if (sy + sh > height) sh = height - sy
      if (sw < 2 || sh < 2) throw new Error('QR source crop too small')
      // 按模块数烘焙 ≥4 模块静区（§16.2.2）。左上角定位图案是 7 模块实心 run，
      // 用它估算模块数；估算失败按 v1（21 模块）保守留白。
      let finderRun = 0
      const finderRow = minY * stride
      for (let x = minX; x <= maxX; x++) {
        if (!isModule(finderRow + x * 4)) break
        finderRun++
      }
      const quiet = qrQuietZonePx(Math.max(spanX, spanY), finderRun, target)
      const inner = target - quiet * 2
      if (inner <= 0) throw new Error('QR quiet zone leaves no symbol area')
      const outBuffer = new ArrayBuffer(target * target * 4)
      const out = new Uint8Array(outBuffer)
      for (let y = 0; y < target; y++) {
        for (let x = 0; x < target; x++) {
          const o = (y * target + x) * 4
          const inside = x >= quiet && y >= quiet && x < quiet + inner && y < quiet + inner
          let dark = false
          if (inside) {
            const srcX = sx + Math.floor((x - quiet) * sw / inner)
            const srcY = sy + Math.floor((y - quiet) * sh / inner)
            dark = isModule(srcY * stride + srcX * 4)
          }
          // 近黑深蓝（SC_BG_TOP）与主题一致，亮度仍足够让相机按黑色二值化。
          out[o] = dark ? 11 : 255
          out[o + 1] = dark ? 18 : 255
          out[o + 2] = dark ? 32 : 255
          out[o + 3] = 255
        }
      }
      const normalized = await image.createPixelMap(outBuffer, {
        size: { width: target, height: target },
        // 输入缓冲默认按 BGRA 解释；显式声明 RGBA，避免深蓝模块被读成棕红。
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false
      })
      raw.release()
      return normalized
    } catch (error) {
      try {
        raw.release()
      } catch (_e) {
        // 已在其他路径释放。
      }
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] QR normalize failed: %{public}s', String(error))
      // 不回调原始位图：ScanKit 可能返回蓝模块+黑底，直接使用会得到无法扫描的黑框二维码。
      // 交给调用方置 qrFailed，显示失败占位并引导 JSON 导出（§16.2.3）。
      throw new Error('QR normalization failed: ' + String(error))
    }
  }

  async captureCard(id: string): Promise<image.PixelMap> {
    const factory = this.uiContextFactory
    if (factory === null) throw new Error('HostObservingSharePort not configured')
    return await factory().getComponentSnapshot().get(id, { waitUntilRenderFinished: true })
  }

  async packPng(pixelMap: image.PixelMap, path: string): Promise<void> {
    const packer = image.createImagePacker()
    const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    try {
      await packer.packToFile(pixelMap, file.fd, { format: 'image/png', quality: 100 })
    } finally {
      fileIo.closeSync(file)
      try {
        await packer.release()
      } catch (_error) {
        // 已释放。
      }
    }
  }

  releasePixelMap(pixelMap: image.PixelMap | undefined): void {
    if (pixelMap === undefined) return
    try {
      pixelMap.release()
    } catch (_error) {
      // 已释放。
    }
  }

  sharePng(path: string, fileName: string, onDone: (ok: boolean) => void): void {
    const expanded = this.expandedFactory !== null ? this.expandedFactory() : true
    this.platformPort.shareFile(path, utd.UniformDataType.PNG, fileName,
      I18n.t('obs_share_system_title'), 'obs-share', expanded, onDone)
  }

  savePngAs(path: string, fileName: string, onDone: (result: MediaSaveResult) => void): void {
    this.mediaPort.saveFileAs(path, fileName, I18n.t('obs_save_png_filter'), onDone)
  }

  deleteFile(path: string): void {
    this.mediaPort.deleteFile(path)
  }

  fileExists(path: string): boolean {
    return this.mediaPort.fileExists(path)
  }
}
