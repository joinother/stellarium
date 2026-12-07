import common from '@ohos.app.ability.common'
import hilog from '@ohos.hilog'
import { fileIo, fileUri } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { harmonyShare, systemShare } from '@kit.ShareKit'
import { uniformTypeDescriptor as utd } from '@kit.ArkData'
import { ObservingShareLinkPayload } from '../common/derive/observingExport'

const TAG = 'StellariumObsShare'
const MAX_INLINE_THUMBNAIL_BYTES = 30 * 1024

// 观测列表链接分享与近场协同分享（畅连 / 华为分享 / 碰一碰 / 隔空传送）：
// - 全部基于 @kit.ShareKit + App Linking（https://skyinstrument.cn/obs?d=...），免权限、免 ACL。
// - 仅在观测列表面板可见、应用前台、已同意隐私且列表非空时注册 knockShare / gesturesShare 监听，
//   切走面板或退后台立即注销，避免影响其他界面和系统手势。
export class ObservingProximityShare {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private payloadProvider: (() => ObservingShareLinkPayload | null) | null = null
  private knockRegistered: boolean = false
  private gesturesRegistered: boolean = false
  private thumbBytes: Uint8Array | undefined = undefined
  private thumbFileUri: string = ''
  private thumbPreparePromise: Promise<void> | null = null

  configure(
    contextFactory: () => common.UIAbilityContext,
    payloadProvider: () => ObservingShareLinkPayload | null
  ): void {
    this.contextFactory = contextFactory
    this.payloadProvider = payloadProvider
  }

  private async ensureThumbnail(context: common.UIAbilityContext): Promise<void> {
    if (this.thumbBytes !== undefined && this.thumbFileUri.length > 0) return
    if (this.thumbPreparePromise !== null) {
      await this.thumbPreparePromise
      return
    }
    this.thumbPreparePromise = this.prepareThumbnailImpl(context)
    try {
      await this.thumbPreparePromise
    } finally {
      this.thumbPreparePromise = null
    }
  }

  private async prepareThumbnailImpl(context: common.UIAbilityContext): Promise<void> {
    try {
      const mediaBytes = await context.resourceManager.getMediaByName('app_icon')
      const source = image.createImageSource(mediaBytes.buffer)
      let pixelMap: image.PixelMap | undefined = undefined
      let packer: image.ImagePacker | undefined = undefined
      try {
        pixelMap = await source.createPixelMap({
          desiredSize: { width: 192, height: 192 }
        })
        packer = image.createImagePacker()
        const jpegBuffer = await packer.packToData(pixelMap, {
          format: 'image/jpeg',
          quality: 75
        })
        const bytes = new Uint8Array(jpegBuffer)
        if (bytes.byteLength > 0 && bytes.byteLength < MAX_INLINE_THUMBNAIL_BYTES) {
          this.thumbBytes = bytes
        }
        const dir = context.cacheDir + '/observing-share'
        try {
          fileIo.mkdirSync(dir, true)
        } catch (_ignored) {}
        const path = dir + '/link-thumb.jpg'
        const file = fileIo.openSync(path,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
        try {
          fileIo.writeSync(file.fd, jpegBuffer)
        } finally {
          fileIo.closeSync(file)
        }
        this.thumbFileUri = fileUri.getUriFromPath(path)
      } finally {
        if (packer !== undefined) {
          try { await packer.release() } catch (_e) {}
        }
        if (pixelMap !== undefined) {
          try { pixelMap.release() } catch (_e) {}
        }
        try { await source.release() } catch (_e) {}
      }
    } catch (error) {
      hilog.warn(0x0000, TAG, '[obs-share] prepare thumbnail skipped: %{public}s', String(error))
    }
  }

  private buildSharedData(payload: ObservingShareLinkPayload, includeInlineThumb: boolean): systemShare.SharedData {
    const record: systemShare.SharedRecord = {
      utd: utd.UniformDataType.HYPERLINK,
      content: payload.url,
      title: payload.title,
      description: payload.description
    }
    if (this.thumbFileUri.length > 0) {
      record.thumbnailUri = this.thumbFileUri
    }
    if (includeInlineThumb && this.thumbBytes !== undefined && this.thumbBytes.byteLength < MAX_INLINE_THUMBNAIL_BYTES) {
      record.thumbnail = this.thumbBytes
    }
    return new systemShare.SharedData(record)
  }

  // 拉起系统分享面板发送观测列表 App Linking 链接卡片（畅连 / 华为分享 / 备忘录等）。
  shareLink(
    payload: ObservingShareLinkPayload,
    anchorId: string,
    expanded: boolean,
    onDone: (ok: boolean) => void
  ): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(false)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        await this.ensureThumbnail(context)
        const data = this.buildSharedData(payload, true)
        const controller = new systemShare.ShareController(data)
        const baseOptions: systemShare.ShareControllerOptions = {
          previewMode: systemShare.SharePreviewMode.DEFAULT,
          selectionMode: systemShare.SelectionMode.SINGLE
        }
        if (expanded && anchorId.length > 0) {
          try {
            await controller.show(context, {
              previewMode: systemShare.SharePreviewMode.DEFAULT,
              selectionMode: systemShare.SelectionMode.SINGLE,
              anchor: anchorId
            })
            onDone(true)
            return
          } catch (anchorErr) {
            hilog.warn(0x0000, TAG, '[obs-share] link anchor=%{public}s failed, retrying: %{public}s',
              anchorId, String(anchorErr))
          }
        }
        await controller.show(context, baseOptions)
        onDone(true)
      } catch (error) {
        hilog.error(0x0000, TAG, '[obs-share] shareLink failed: %{public}s', String(error))
        onDone(false)
      }
    }
    void run()
  }

  private handleProximityShare(source: string, sharableTarget: harmonyShare.SharableTarget): void {
    const provider = this.payloadProvider
    const payload = provider !== null ? provider() : null
    if (payload === null) {
      try {
        void sharableTarget.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR)
      } catch (_ignored) {}
      hilog.info(0x0000, TAG, '[obs-share] %{public}s rejected: empty observing list', source)
      return
    }
    try {
      const data = this.buildSharedData(payload, false)
      void sharableTarget.share(data).catch((error: Error) => {
        hilog.warn(0x0000, TAG, '[obs-share] %{public}s share failed: %{public}s', source, error.message)
      })
      hilog.info(0x0000, TAG, '[obs-share] %{public}s dispatched %{public}d targets', source, payload.included)
    } catch (error) {
      hilog.warn(0x0000, TAG, '[obs-share] %{public}s error: %{public}s', source, String(error))
    }
  }

  private onKnockShare = (sharableTarget: harmonyShare.SharableTarget): void => {
    this.handleProximityShare('knockShare', sharableTarget)
  }

  private onGesturesShare = (sharableTarget: harmonyShare.SharableTarget): void => {
    this.handleProximityShare('gesturesShare', sharableTarget)
  }

  // 根据面板可见性、前台状态与隐私门禁同步注册/注销碰一碰分享与隔空传送。
  syncProximityListeners(active: boolean): void {
    if (!active) {
      this.unregisterAll()
      return
    }
    const factory = this.contextFactory
    if (factory !== null) {
      try {
        void this.ensureThumbnail(factory())
      } catch (_ignored) {}
    }
    let supported = false
    try {
      supported = canIUse('SystemCapability.Collaboration.HarmonyShare')
    } catch (_e) {
      supported = false
    }
    if (!supported) return

    if (!this.knockRegistered) {
      try {
        harmonyShare.on('knockShare', this.onKnockShare)
        this.knockRegistered = true
        hilog.info(0x0000, TAG, '[obs-share] knockShare listener registered')
      } catch (error) {
        hilog.info(0x0000, TAG, '[obs-share] knockShare unavailable: %{public}s', String(error))
      }
    }
    if (!this.gesturesRegistered) {
      try {
        harmonyShare.on('gesturesShare', this.onGesturesShare)
        this.gesturesRegistered = true
        hilog.info(0x0000, TAG, '[obs-share] gesturesShare listener registered')
      } catch (error) {
        hilog.info(0x0000, TAG, '[obs-share] gesturesShare unavailable: %{public}s', String(error))
      }
    }
  }

  unregisterAll(): void {
    if (this.knockRegistered) {
      try {
        harmonyShare.off('knockShare', this.onKnockShare)
      } catch (_ignored) {}
      this.knockRegistered = false
    }
    if (this.gesturesRegistered) {
      try {
        harmonyShare.off('gesturesShare', this.onGesturesShare)
      } catch (_ignored) {}
      this.gesturesRegistered = false
    }
  }
}
