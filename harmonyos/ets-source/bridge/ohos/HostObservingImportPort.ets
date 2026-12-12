import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { fileIo } from '@kit.CoreFileKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import hilog from '@ohos.hilog'
import { MediaImportResult, MediaPort } from '../MediaPort'
import { ObservingImageTextResult, ObservingImportPort, ObservingScanResult } from '../ObservingImportPort'
import { extractPngText } from '../../common/derive/pngText'

// 宿主 → ObservingImportPort 的具名适配器：文件 picker、扫码、相机权限与固定缓存写出。
export class HostObservingImportPort implements ObservingImportPort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private readonly mediaPort: MediaPort

  constructor(mediaPort: MediaPort) {
    this.mediaPort = mediaPort
  }

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) throw new Error('HostObservingImportPort not configured')
    return factory()
  }

  pickJsonFile(): Promise<MediaImportResult> {
    return this.mediaPort.pickDocumentToDir('observing-imports',
      ['JSON|.json', 'Stellarium 观测列表|.sol', 'Stellarium 观测列表|.ol'], 'observing-log.json')
  }

  async pickPngText(keyword: string): Promise<ObservingImageTextResult> {
    try {
      const picker = new photoAccessHelper.PhotoViewPicker()
      const options = new photoAccessHelper.PhotoSelectOptions()
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
      options.maxSelectNumber = 1
      const result = await picker.select(options)
      if (result.photoUris.length === 0) return { status: 'cancelled', text: '' }
      const path = result.photoUris[0]
      const stat = fileIo.statSync(path)
      if (stat.size <= 0 || stat.size > 32 * 1024 * 1024) return { status: 'failed', text: '' }
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const buffer = new ArrayBuffer(stat.size)
      try {
        const read = fileIo.readSync(file.fd, buffer)
        if (read !== stat.size) return { status: 'failed', text: '' }
      } finally {
        fileIo.closeSync(file)
      }
      const text = extractPngText(new Uint8Array(buffer), keyword)
      return text.length > 0 ? { status: 'ok', text: text } : { status: 'missing', text: '' }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-import] png text failed: %{public}s', String(error))
      return { status: 'failed', text: '' }
    }
  }

  readTextFile(path: string, maxBytes: number, label: string): string {
    return this.mediaPort.readTextFile(path, maxBytes, label)
  }

  deleteFile(path: string): void {
    this.mediaPort.deleteFile(path)
  }

  writeCacheText(fileName: string, text: string): string {
    const dir = this.context().cacheDir + '/observing-share'
    try {
      fileIo.mkdirSync(dir, true)
    } catch (_e) {
      // 目录已存在时 mkdirSync 会抛 EEXIST；继续写入。
    }
    const path = dir + '/' + fileName
    const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    try {
      fileIo.writeSync(file.fd, text)
    } finally {
      fileIo.closeSync(file)
    }
    return path
  }

  private async requestCameraPermission(): Promise<boolean> {
    try {
      const context = this.context()
      const atManager = abilityAccessCtrl.createAtManager()
      const permissions: Array<Permissions> = ['ohos.permission.CAMERA']
      const result = await atManager.requestPermissionsFromUser(context, permissions)
      return result.authResults.length > 0 && result.authResults[0] === 0
    } catch (_e) {
      return false
    }
  }

  async scanQr(): Promise<ObservingScanResult> {
    const granted = await this.requestCameraPermission()
    if (!granted) {
      return { status: 'permission', text: '' }
    }
    try {
      const result = await scanBarcode.startScanForResult(this.context(),
        { scanTypes: [scanCore.ScanType.QR_CODE] })
      const text = result.originalValue !== undefined && result.originalValue !== null
        ? String(result.originalValue) : ''
      return text.length > 0 ? { status: 'ok', text: text } : { status: 'failed', text: '' }
    } catch (error) {
      const code = (error as BusinessError).code
      if (code === 1000500002) {
        return { status: 'cancelled', text: '' }
      }
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-import] scan failed: %{public}s', String(error))
      return { status: 'failed', text: '' }
    }
  }

  // 旧版 Preferences observingList（stellarium_observing_list）只供一次性迁移。
  async readLegacyObservingJson(): Promise<string> {
    const store = await preferences.getPreferences(this.context(), 'stellarium_observing_list')
    const value = await store.get('observingList', '')
    return typeof value === 'string' ? value : ''
  }
}
