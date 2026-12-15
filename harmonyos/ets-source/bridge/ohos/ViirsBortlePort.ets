import { common } from '@kit.AbilityKit'
import { image } from '@kit.ImageKit'
import hilog from '@ohos.hilog'
import { ViirsBortleGrid, sampleViirsBortleFloat, sampleViirsBortleInt } from '../../common/derive/viirsBortle'

// 全球离线 VIIRS 夜间灯光光污染适配器（NASA Black Marble 3km 衍生，0.125° 网格）。
// - rawfile/bortle_global.png 仅 266 KB，零网络请求、全球离线可用；
// - 懒加载解码为单字节灰度表后缓存于内存，后续按 WGS-84 经纬度 O(1) 双线性插值。
export class HostViirsBortlePort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private grid: ViirsBortleGrid | null = null
  private loading: Promise<boolean> | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  isReady(): boolean {
    return this.grid !== null
  }

  init(): Promise<boolean> {
    if (this.grid !== null) return Promise.resolve(true)
    if (this.loading !== null) return this.loading
    const factory = this.contextFactory
    if (factory === null) return Promise.resolve(false)
    this.loading = this.loadInternal(factory()).finally(() => {
      this.loading = null
    })
    return this.loading
  }

  bortleFloat(latWgs: number, lonWgs: number): number {
    return sampleViirsBortleFloat(this.grid, latWgs, lonWgs)
  }

  bortleInt(latWgs: number, lonWgs: number): number {
    return sampleViirsBortleInt(this.grid, latWgs, lonWgs)
  }

  private async loadInternal(ctx: common.UIAbilityContext): Promise<boolean> {
    let src: image.ImageSource | null = null
    let pm: image.PixelMap | null = null
    try {
      const t0: number = Date.now()
      const raw: Uint8Array = await ctx.resourceManager.getRawFileContent('bortle_global.png')
      const copyBuf: ArrayBuffer = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength)
      src = image.createImageSource(copyBuf)
      const info: image.ImageInfo = await src.getImageInfo()
      const w: number = info.size.width
      const h: number = info.size.height
      pm = await src.createPixelMap({
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      })
      const totalBytes: number = pm.getPixelBytesNumber()
      const rgbaBuf: ArrayBuffer = new ArrayBuffer(totalBytes)
      pm.readPixelsToBufferSync(rgbaBuf)
      const rgba: Uint8Array = new Uint8Array(rgbaBuf)
      const count: number = w * h
      const gray: Uint8Array = new Uint8Array(count)
      for (let i = 0; i < count; i++) {
        gray[i] = rgba[i * 4]
      }
      this.grid = { data: gray, width: w, height: h }
      hilog.info(0x0000, 'StellariumArkUI', '[viirs] bortle_global ready %{public}dx%{public}d in %{public}dms',
        w, h, Date.now() - t0)
      return true
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[viirs] bortle_global load failed: %{public}s', String(error))
      return false
    } finally {
      if (pm !== null) {
        try { pm.release() } catch (_e) {}
      }
      if (src !== null) {
        try { src.release() } catch (_e) {}
      }
    }
  }
}
