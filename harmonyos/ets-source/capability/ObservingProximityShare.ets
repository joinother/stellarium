import common from '@ohos.app.ability.common'
import window from '@ohos.window'
import hilog from '@ohos.hilog'
import { fileIo, fileUri } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { harmonyShare, systemShare } from '@kit.ShareKit'
import { uniformTypeDescriptor as utd } from '@kit.ArkData'
import { ObservingShareLinkPayload } from '../common/derive/observingExport'

const TAG = 'StellariumObsShare'
const MAX_INLINE_THUMBNAIL_BYTES = 30 * 1024

// 观测列表 & 选中天体链接分享与近场协同分享（畅连 / 华为分享 / 碰一碰 / 隔空传送）：
// - 全部基于 @kit.ShareKit + App Linking（https://skyinstrument.cn/obs?d=...），免权限、免 ACL。
// - 仅在观测列表面板可见且非空、或选中天体详情卡可见，且应用前台、已同意隐私时注册
//   knockShare / gesturesShare 监听；切离页面或退后台立即注销，避免影响系统默认隔空截屏。
// - 平板与电脑多窗口模式通过 window.getLastWindow 获取 windowId，使用带 SendCapabilityRegistry
//   的重载注册监听，确保窗口焦点匹配可靠触发。
export class ObservingProximityShare {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private payloadProvider: (() => ObservingShareLinkPayload | null) | null = null
  private onDispatched: ((source: 'knockShare' | 'gesturesShare', payload: ObservingShareLinkPayload) => void) | null = null
  private desiredActive: boolean = false
  private knockRegistered: boolean = false
  private gesturesRegistered: boolean = false
  private registeredWindowId: number = -1
  private registerSeq: number = 0
  private thumbBytes: Uint8Array | undefined = undefined
  private thumbFileUri: string = ''
  private thumbPreparePromise: Promise<void> | null = null

  configure(
    contextFactory: () => common.UIAbilityContext,
    payloadProvider: () => ObservingShareLinkPayload | null,
    onDispatched?: (source: 'knockShare' | 'gesturesShare', payload: ObservingShareLinkPayload) => void
  ): void {
    this.contextFactory = contextFactory
    this.payloadProvider = payloadProvider
    this.onDispatched = onDispatched ?? null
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

  // 拉起系统分享面板发送观测列表或单个天体的 App Linking 链接卡片（畅连 / 华为分享 / 备忘录等）。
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

  private handleProximityShare(
    source: 'knockShare' | 'gesturesShare',
    sharableTarget: harmonyShare.SharableTarget
  ): void {
    const provider = this.payloadProvider
    const payload = provider !== null ? provider() : null
    if (payload === null) {
      try {
        void sharableTarget.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR)
      } catch (_ignored) {}
      hilog.info(0x0000, TAG, '[obs-share] %{public}s rejected: no sharable target', source)
      return
    }
    try {
      const data = this.buildSharedData(payload, false)
      void sharableTarget.share(data).catch((error: Error) => {
        hilog.warn(0x0000, TAG, '[obs-share] %{public}s share failed: %{public}s', source, error.message)
      })
      if (this.onDispatched !== null) {
        this.onDispatched(source, payload)
      }
      hilog.info(0x0000, TAG, '[obs-share] %{public}s dispatched kind=%{public}s targets=%{public}d',
        source, payload.kind, payload.included)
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

  private registerWithWindowId(windowId: number): void {
    const useWindowRegistry = windowId >= 0
    const capability: harmonyShare.SendCapabilityRegistry = { windowId: windowId }
    if (!this.knockRegistered) {
      try {
        if (useWindowRegistry) {
          harmonyShare.on('knockShare', capability, this.onKnockShare)
        } else {
          harmonyShare.on('knockShare', this.onKnockShare)
        }
        this.knockRegistered = true
        this.registeredWindowId = useWindowRegistry ? windowId : -1
        hilog.info(0x0000, TAG, '[obs-share] knockShare registered windowId=%{public}d', this.registeredWindowId)
      } catch (error) {
        if (useWindowRegistry) {
          try {
            harmonyShare.on('knockShare', this.onKnockShare)
            this.knockRegistered = true
            this.registeredWindowId = -1
            hilog.info(0x0000, TAG, '[obs-share] knockShare fallback registered')
          } catch (fallbackErr) {
            hilog.info(0x0000, TAG, '[obs-share] knockShare unavailable: %{public}s', String(fallbackErr))
          }
        } else {
          hilog.info(0x0000, TAG, '[obs-share] knockShare unavailable: %{public}s', String(error))
        }
      }
    }
    if (!this.gesturesRegistered) {
      try {
        if (useWindowRegistry) {
          harmonyShare.on('gesturesShare', capability, this.onGesturesShare)
        } else {
          harmonyShare.on('gesturesShare', this.onGesturesShare)
        }
        this.gesturesRegistered = true
        if (useWindowRegistry && this.registeredWindowId < 0) {
          this.registeredWindowId = windowId
        }
        hilog.info(0x0000, TAG, '[obs-share] gesturesShare registered windowId=%{public}d',
          useWindowRegistry ? windowId : -1)
      } catch (error) {
        if (useWindowRegistry) {
          try {
            harmonyShare.on('gesturesShare', this.onGesturesShare)
            this.gesturesRegistered = true
            hilog.info(0x0000, TAG, '[obs-share] gesturesShare fallback registered')
          } catch (fallbackErr) {
            hilog.info(0x0000, TAG, '[obs-share] gesturesShare unavailable: %{public}s', String(fallbackErr))
          }
        } else {
          hilog.info(0x0000, TAG, '[obs-share] gesturesShare unavailable: %{public}s', String(error))
        }
      }
    }
  }

  // 根据面板/天体详情卡可见性、前台状态与隐私门禁同步注册/注销碰一碰分享与隔空传送。
  syncProximityListeners(active: boolean): void {
    this.desiredActive = active
    if (!active) {
      this.registerSeq += 1
      this.unregisterAll()
      return
    }
    const factory = this.contextFactory
    let context: common.UIAbilityContext | null = null
    if (factory !== null) {
      try {
        context = factory()
        void this.ensureThumbnail(context)
      } catch (_ignored) {
        context = null
      }
    }
    let supported = false
    try {
      supported = canIUse('SystemCapability.Collaboration.HarmonyShare')
    } catch (_e) {
      supported = false
    }
    if (!supported) return
    if (this.knockRegistered && this.gesturesRegistered) return

    const seq = ++this.registerSeq
    if (context === null) {
      this.registerWithWindowId(-1)
      return
    }
    window.getLastWindow(context).then((win: window.Window) => {
      if (seq !== this.registerSeq || !this.desiredActive) return
      let winId = -1
      try {
        winId = win.getWindowProperties().id
      } catch (_e) {
        winId = -1
      }
      this.registerWithWindowId(winId)
    }).catch(() => {
      if (seq !== this.registerSeq || !this.desiredActive) return
      this.registerWithWindowId(-1)
    })
  }

  unregisterAll(): void {
    const winId = this.registeredWindowId
    const capability: harmonyShare.SendCapabilityRegistry = { windowId: winId }
    if (this.knockRegistered) {
      try {
        if (winId >= 0) harmonyShare.off('knockShare', capability, this.onKnockShare)
        else harmonyShare.off('knockShare', this.onKnockShare)
      } catch (_ignored) {
        try { harmonyShare.off('knockShare', this.onKnockShare) } catch (_e) {}
      }
      this.knockRegistered = false
    }
    if (this.gesturesRegistered) {
      try {
        if (winId >= 0) harmonyShare.off('gesturesShare', capability, this.onGesturesShare)
        else harmonyShare.off('gesturesShare', this.onGesturesShare)
      } catch (_ignored) {
        try { harmonyShare.off('gesturesShare', this.onGesturesShare) } catch (_e) {}
      }
      this.gesturesRegistered = false
    }
    this.registeredWindowId = -1
  }
}
