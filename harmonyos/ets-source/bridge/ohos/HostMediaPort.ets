import { common } from '@kit.AbilityKit'
import { fileIo, fileUri, picker } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { image } from '@kit.ImageKit'
import { media } from '@kit.MediaKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { pointer } from '@kit.InputKit'
import display from '@ohos.display'
import hilog from '@ohos.hilog'
import { MediaPort, MediaSaveResult, ScreenCaptureState, MediaImportResult } from '../MediaPort'
import { ImageDecodeSize } from '../../common/types/MainWindowModels'

export class HostMediaPort implements MediaPort {
  // 宿主 UI 上下文工厂经 configure 惰性注入（适配器在字段初始化时构造，此时 getUIContext 尚不可用）。
  private contextFactory: (() => common.UIAbilityContext) | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  fileExists(path: string): boolean {
    return fileIo.accessSync(path)
  }

  openReadOnlyFile(path: string, label: string): number {
    const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
    hilog.info(0x0000, 'StellariumArkUI',
      '[detail-media] create image source kind=%{public}s path=%{public}s fd=%{public}s',
      label, path, file.fd.toString())
    return file.fd
  }

  closeFile(fd: number, label: string): void {
    try {
      fileIo.closeSync(fd)
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] file close failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    }
  }

  createImageSource(fd: number, label: string): image.ImageSource {
    return image.createImageSource(fd)
  }

  createPixelMap(source: image.ImageSource, label: string, desiredSize?: ImageDecodeSize): Promise<image.PixelMap> {
    const pixelMapPromise = label === 'model'
      ? (desiredSize === undefined
        ? source.createPixelMapUsingAllocator({
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
          desiredDynamicRange: image.DecodingDynamicRange.SDR
        }, image.AllocatorType.SHARE_MEMORY)
        : source.createPixelMapUsingAllocator({
          desiredSize: desiredSize,
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
          desiredDynamicRange: image.DecodingDynamicRange.SDR
        }, image.AllocatorType.SHARE_MEMORY))
      : (desiredSize === undefined
        ? source.createPixelMap()
        : source.createPixelMap({ desiredSize: desiredSize }))
    if (label === 'model') {
      return pixelMapPromise.then((pixelMap: image.PixelMap) => {
        hilog.info(0x0000, 'StellariumArkUI',
          '[detail-media] decode promise settled kind=%{public}s bytes=%{public}s',
          label, pixelMap.getPixelBytesNumber().toString())
        return pixelMap
      })
    }
    return pixelMapPromise
  }

  releaseImageSource(source: image.ImageSource, label: string): void {
    source.release().catch((err: Error) => {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] image source release failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    })
  }

  releasePixelMap(pixelMap: image.PixelMap | undefined, label: string): void {
    if (pixelMap === undefined) {
      return
    }
    pixelMap.release().then(() => {
      hilog.info(0x0000, 'StellariumArkUI', '[detail-media] released pixel map kind=%{public}s', label)
    }).catch((err: Error) => {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] pixel map release failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    })
  }

  saveFileAs(sourcePath: string, fileName: string, suffixLabel: string, onDone: (result: MediaSaveResult) => void): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(MediaSaveResult.Failed)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        const saveOptions = new picker.DocumentSaveOptions()
        saveOptions.newFileNames = [fileName]
        saveOptions.fileSuffixChoices = [suffixLabel]
        const selectedUris = await new picker.DocumentViewPicker(context).save(saveOptions)
        if (selectedUris.length === 0 || selectedUris[0].length === 0) {
          onDone(MediaSaveResult.Cancelled)
          return
        }
        await fileIo.copy(fileUri.getUriFromPath(sourcePath), selectedUris[0])
        onDone(MediaSaveResult.Saved)
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Export file failed: %{public}s', String(error))
        onDone(MediaSaveResult.Failed)
      }
    }
    void run()
  }

  saveTextFileAs(text: string, fileName: string, suffixLabel: string, onDone: (result: MediaSaveResult) => void): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(MediaSaveResult.Failed)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        const saveOptions = new picker.DocumentSaveOptions()
        saveOptions.newFileNames = [fileName]
        saveOptions.fileSuffixChoices = [suffixLabel]
        const selectedUris = await new picker.DocumentViewPicker(context).save(saveOptions)
        if (selectedUris.length === 0 || selectedUris[0].length === 0) {
          onDone(MediaSaveResult.Cancelled)
          return
        }
        const scratchPath = context.cacheDir + '/' + fileName
        const file = fileIo.openSync(scratchPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE)
        const encoder = new util.TextEncoder('utf-8')
        const bytes = encoder.encodeInto(text)
        fileIo.writeSync(file.fd, bytes.buffer)
        fileIo.closeSync(file)
        await fileIo.copy(fileUri.getUriFromPath(scratchPath), selectedUris[0])
        try { fileIo.unlinkSync(scratchPath) } catch (error) {}
        onDone(MediaSaveResult.Saved)
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Export text file failed: %{public}s', String(error))
        onDone(MediaSaveResult.Failed)
      }
    }
    void run()
  }

  deleteFile(path: string): void {
    try {
      fileIo.unlinkSync(path)
    } catch (error) {
    }
  }

  pickDocumentToDir(dirName: string, fileSuffixFilters: string[], fallbackFileName: string): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = fileSuffixFilters
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/' + dirName
      fileIo.mkdirSync(importDir, true)
      const sourceName = selectedUris[0].substring(selectedUris[0].lastIndexOf('/') + 1).replace(/[^A-Za-z0-9._-]/g, '_')
      const sourcePath = importDir + '/' + (sourceName.length > 0 ? sourceName : fallbackFileName)
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(sourcePath))
      const imported: MediaImportResult = { cancelled: false, path: sourcePath }
      return imported
    }
    return run()
  }

  // 后缀过滤、单文件、源名清洗 `[^A-Za-z0-9._-]` → `_`、importDir 落盘；最终名由 buildFileName 提供）。
  pickDocumentToDirNamed(dirName: string, fileSuffixFilters: string[], buildFileName: (sourceName: string) => string): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = fileSuffixFilters
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/' + dirName
      fileIo.mkdirSync(importDir, true)
      const sourceName = selectedUris[0].substring(selectedUris[0].lastIndexOf('/') + 1).replace(/[^A-Za-z0-9._-]/g, '_')
      const sourcePath = importDir + '/' + buildFileName(sourceName)
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(sourcePath))
      const imported: MediaImportResult = { cancelled: false, path: sourcePath }
      return imported
    }
    return run()
  }

  importScriptDocument(): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = ['Stellarium 脚本|.ssc']
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelledResult: MediaImportResult = { cancelled: true, path: '' }
        return cancelledResult
      }
      const scriptDir = context.filesDir + '/stellarium_userdir/scripts'
      fileIo.mkdirSync(scriptDir, true)
      const baseName = HostMediaPort.scriptImportFileName(selectedUris[0])
      let fileName = baseName
      let destinationPath = scriptDir + '/' + fileName
      if (fileIo.accessSync(destinationPath)) {
        fileName = baseName.replace(/\.ssc$/i, '') + '-' + Date.now().toString() + '.ssc'
        destinationPath = scriptDir + '/' + fileName
      }
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(destinationPath))
      const imported: MediaImportResult = { cancelled: false, path: destinationPath }
      return imported
    }
    return run()
  }

  private static scriptImportFileName(uri: string): string {
    let name = uri.substring(uri.lastIndexOf('/') + 1)
    const queryIndex = name.indexOf('?')
    if (queryIndex >= 0) name = name.substring(0, queryIndex)
    try {
      name = decodeURIComponent(name)
    } catch (_error) {
    }
    name = name.trim().replace(/[\\/:*?"<>|\u0000-\u001F]/g, '_')
    if (name.length === 0 || !name.toLowerCase().endsWith('.ssc')) {
      name = 'imported-' + Date.now().toString() + '.ssc'
    }
    if (name.length > 120) {
      name = name.substring(0, 116) + '.ssc'
    }
    return name
  }

  importLandscapeDocument(): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = ['Stellarium 地景 ZIP|.zip']
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/stellarium_userdir/landscape-imports'
      fileIo.mkdirSync(importDir, true)
      const baseName = HostMediaPort.landscapeImportFileName(selectedUris[0])
      let fileName = baseName
      let destinationPath = importDir + '/' + fileName
      if (fileIo.accessSync(destinationPath)) {
        fileName = baseName.replace(/\.zip$/i, '') + '-' + Date.now().toString() + '.zip'
        destinationPath = importDir + '/' + fileName
      }
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(destinationPath))
      const imported: MediaImportResult = { cancelled: false, path: destinationPath }
      return imported
    }
    return run()
  }

  private static landscapeImportFileName(uri: string): string {
    let name = uri.substring(uri.lastIndexOf('/') + 1)
    const queryIndex = name.indexOf('?')
    if (queryIndex >= 0) name = name.substring(0, queryIndex)
    try { name = decodeURIComponent(name) } catch (_error) {}
    name = name.trim().replace(/[\\/:*?"<>|\u0000-\u001F]/g, '_')
    if (name.length === 0 || !name.toLowerCase().endsWith('.zip')) name = 'imported-landscape-' + Date.now().toString() + '.zip'
    if (name.length > 120) name = name.substring(0, 116) + '.zip'
    return name
  }

  // ── 对象模型渲染：worker 光栅化结果的像素图创建与 PNG 回退读回。 ──
  createPixelMapFromRgba(pixels: ArrayBuffer, width: number, height: number, label: string): Promise<image.PixelMap> {
    return image.createPixelMap(pixels, {
      size: { width: width, height: height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL,
      editable: false
    }).then((pixelMap: image.PixelMap) => {
      hilog.info(0x0000, 'StellariumArkUI',
        '[detail-model] render pixel map created kind=%{public}s bytes=%{public}s',
        label, pixelMap.getPixelBytesNumber().toString())
      return pixelMap
    })
  }

  readPixelMapPixels(pixelMap: image.PixelMap, buffer: ArrayBuffer, label: string): void {
    try {
      pixelMap.readPixelsToBufferSync(buffer)
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-model] pixel readback failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
      throw err as Error
    }
  }

  // store/控制器不 import fileIo）。尺寸不符或 IO 失败抛 Error，语义与原地一致。
  readRawSidecar(path: string, expectedBytes: number, label: string): ArrayBuffer {
    let file: fileIo.File | undefined = undefined
    try {
      const pixels = new ArrayBuffer(expectedBytes)
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const bytesRead = fileIo.readSync(file.fd, pixels)
      fileIo.closeSync(file)
      file = undefined
      if (bytesRead !== expectedBytes) {
        throw new Error(label + ' has unexpected size: ' + bytesRead.toString())
      }
      return pixels
    } catch (err) {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file)
        } catch (_closeErr) { }
      }
      throw err as Error
    }
  }

  readTextFile(path: string, maxBytes: number, label: string): string {
    const buffer = this.readBinaryFile(path, maxBytes, label)
    const decoder = util.TextDecoder.create('utf-8')
    const text = decoder.decodeToString(new Uint8Array(buffer))
    // Windows 编辑器可能写入 UTF-8 BOM；JSON.parse 不接受它。
    return text.charCodeAt(0) === 0xFEFF ? text.substring(1) : text
  }

  readBinaryFile(path: string, maxBytes: number, label: string): ArrayBuffer {
    let file: fileIo.File | undefined = undefined
    try {
      const stat = fileIo.statSync(path)
      if (stat.size <= 0 || stat.size > maxBytes) {
        throw new Error(label + ' has invalid size: ' + stat.size.toString())
      }
      const buffer = new ArrayBuffer(stat.size)
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const bytesRead = fileIo.readSync(file.fd, buffer)
      fileIo.closeSync(file)
      file = undefined
      if (bytesRead !== stat.size) {
        throw new Error(label + ' short read: ' + bytesRead.toString() + '/' + stat.size.toString())
      }
      return buffer
    } catch (err) {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file)
        } catch (_closeErr) { }
      }
      throw err as Error
    }
  }

  // ── 屏幕录制：NAPI 细节收在本具名适配器，控制器只依赖端口。 ──
  private screenCapture?: media.AVScreenCaptureRecorder
  private screenCaptureFile?: fileIo.File

  screenVideoDir(): string {
    const factory = this.contextFactory
    if (factory === null) {
      return ''
    }
    return factory().filesDir + '/recordings/videos'
  }

  makeDir(path: string): void {
    // 目标目录已存在时 fileIo.mkdirSync(path, true) 仍会抛 EEXIST("File exists")，
    // 未捕获会中断整个屏幕录制启动（表现为“没有生成有效视频”）。建目录只需 best-effort。
    try { fileIo.mkdirSync(path, true) } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'makeDir failed path=%{public}s err=%{public}s', path, String(error))
    }
  }

  fileSize(path: string): number {
    try {
      return fileIo.statSync(path).size
    } catch (error) {
      return 0
    }
  }

  hasActiveScreenCapture(): boolean {
    return this.screenCapture !== undefined
  }

  private closeScreenCaptureFile(): void {
    if (this.screenCaptureFile !== undefined) {
      try { fileIo.closeSync(this.screenCaptureFile.fd) } catch (error) {}
      this.screenCaptureFile = undefined
    }
  }

  async beginScreenCapture(filePath: string, onState: (state: ScreenCaptureState) => void, onError: (message: string) => void): Promise<void> {
    this.screenCaptureFile = fileIo.openSync(filePath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC)
    const displayInfo = display.getDefaultDisplaySync()
    const frameWidth = Math.max(64, Math.floor(displayInfo.width / 64) * 64)
    const frameHeight = Math.max(2, Math.floor(displayInfo.height / 2) * 2)
    const recorder = await media.createAVScreenCaptureRecorder()
    this.screenCapture = recorder
    recorder.on('stateChange', (state: media.AVScreenCaptureStateCode) => {
      if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STARTED) {
        onState(ScreenCaptureState.Started)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_CANCELED) {
        onState(ScreenCaptureState.Canceled)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_USER) {
        onState(ScreenCaptureState.StoppedByUser)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_INTERRUPTED_BY_OTHER ||
        state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_CALL ||
        state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_USER_SWITCHES) {
        onState(ScreenCaptureState.Interrupted)
      }
    })
    recorder.on('error', (error) => {
      hilog.error(0x0000, 'StellariumArkUI', 'Screen capture error: %{public}s', String(error))
      onError('录屏失败')
    })
    const file = this.screenCaptureFile
    const config: media.AVScreenCaptureRecordConfig = {
      fd: file.fd,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
      videoBitrate: 10000000,
      displayId: displayInfo.id,
      fillMode: media.AVScreenCaptureFillMode.PRESERVE_ASPECT_RATIO,
      preset: media.AVScreenCaptureRecordPreset.SCREEN_RECORD_PRESET_H264_AAC_MP4
    }
    await recorder.init(config)
    await recorder.startRecording()
  }

  async stopScreenCapture(): Promise<void> {
    const recorder = this.screenCapture
    this.screenCapture = undefined
    if (recorder !== undefined) {
      try { recorder.off('stateChange') } catch (error) {}
      try { recorder.off('error') } catch (error) {}
      try { await recorder.stopRecording() } catch (error) {}
      try { await recorder.release() } catch (error) {}
    }
    this.closeScreenCaptureFile()
  }

  async releaseScreenCapture(): Promise<void> {
    const recorder = this.screenCapture
    this.screenCapture = undefined
    if (recorder !== undefined) {
      try { recorder.off('stateChange') } catch (error) {}
      try { recorder.off('error') } catch (error) {}
      try { await recorder.release() } catch (error) {}
    }
    this.closeScreenCaptureFile()
  }

  async saveVideoToGallery(path: string): Promise<boolean> {
    const factory = this.contextFactory
    if (factory === null) {
      return false
    }
    try {
      const context = factory()
      const helper = photoAccessHelper.getPhotoAccessHelper(context)
      const request = photoAccessHelper.MediaAssetChangeRequest.createVideoAssetRequest(
        context, fileUri.getUriFromPath(path))
      await helper.applyChanges(request)
      return true
    } catch (error) {
      hilog.error(0x0000, 'StellariumArkUI', 'Save video to gallery failed: %{public}s', String(error))
      return false
    }
  }

  setPointerVisible(visible: boolean): void {
    try {
      if (canIUse('SystemCapability.MultimodalInput.Input.Pointer')) {
        pointer.setPointerVisibleSync(visible)
      }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'setPointerVisible failed: %{public}s', String(error))
    }
  }
}
