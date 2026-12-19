import { common } from '@kit.AbilityKit'
import { image } from '@kit.ImageKit'
import { map, mapCommon } from '@kit.MapKit'
import hilog from '@ohos.hilog'

// Map Kit 本地 3D 地球支持：在线底图不可用（无网络/隐私仅本地/地图服务报错）时，
// 用捆绑的等距柱状贴图通过 setSphereMapEnabled 绘制在 3D 球体上，并在 2D 层级叠加
// 预投影的 Mercator 贴图。地点选点全屏地图与日月食/掩凌全屏地图共用本模块。

export function surfaceTexturePath(planet: string, mapTexture: string): string {
  // Earth's offline globe uses the colour surface map, not the flat political
  // world map. Non-Earth bodies use their tex_map PNG; obs_*.jpg are observer
  // diagrams (planet plus moon orbits), not equirectangular surface maps.
  if (planet === 'Earth') return 'stellarium/textures/earth_cmap.png'
  if (planet === 'Moon') return 'stellarium/textures/moon_4k.jpg'
  if (/^[a-zA-Z0-9_.-]+\.(png|jpg|jpeg)$/i.test(mapTexture)) {
    return 'stellarium/textures/' + mapTexture
  }
  return ''
}

// The 3D globe consumes an equirectangular texture; a 2D ImageOverlay is
// stretched in Web Mercator. Use a pre-warped square texture for the 2D phase
// so features stay aligned when Map Kit switches to 2D at zoom >= 4.
export function mercatorMapPath(planet: string, mapTexture: string): string {
  if (planet === 'Earth') return 'stellarium/textures/earth_cmap_mercator.jpg'
  if (planet === 'Moon') return 'stellarium/textures/moon_4k_mercator.jpg'
  if (/^[a-zA-Z0-9_.-]+\.(png|jpg|jpeg)$/i.test(mapTexture)) {
    const base = mapTexture.replace(/\.(png|jpg|jpeg)$/i, '')
    return 'stellarium/textures/' + base + '_mercator.jpg'
  }
  return ''
}

// Bodies with a reliable global surface map. Minor bodies such as Eris have a
// texture that is not suitable for a detailed 2D picker; keep them on the 3D
// globe only instead of letting Map Kit switch to a distorted 2D overlay.
export function supports2DMap(planet: string): boolean {
  return ['Earth', 'Moon', 'Mars', 'Venus', 'Mercury',
    'Jupiter', 'Saturn', 'Uranus', 'Neptune'].includes(planet)
}

export class LocalGlobeMapSupport {
  private planet: string = 'Earth'
  private texturePath: string = ''
  private mercatorPath: string = ''
  private surfaceOverlay?: map.ImageOverlay

  configure(planet: string, mapTexture: string = ''): void {
    this.planet = planet
    this.texturePath = surfaceTexturePath(planet, mapTexture)
    this.mercatorPath = mercatorMapPath(planet, mapTexture)
  }

  texturePathValue(): string {
    return this.texturePath
  }

  // MapType.NONE + setSphereMapEnabled：保留 Map Kit 的球体/相机/点击管线，无需网络。
  async enableOfflineGlobe(controller: map.MapComponentController, context: common.Context,
    starfieldResource: Resource): Promise<string> {
    try {
      controller.setMapType(mapCommon.MapType.NONE)
    } catch (_error) {
      hilog.info(0x0000, 'StellariumArkUI', '[local-globe] setMapType(NONE) failed')
      return 'map_unavailable_hint'
    }
    return await this.applySphereTexture(controller, context, starfieldResource)
  }

  // Returns an I18n key describing why the globe texture could not be applied,
  // or an empty string on success.
  async applySphereTexture(controller: map.MapComponentController, context: common.Context,
    starfieldResource: Resource): Promise<string> {
    // setSphereMapEnabled arrived with Map Kit 26.0.0. Some emulator images
    // ship an older com.huawei.hms.mapservice even when the OS API level is 26,
    // so gate on the runtime method instead of the compile SDK.
    if (typeof controller.setSphereMapEnabled !== 'function') {
      hilog.info(0x0000, 'StellariumArkUI',
        '[local-globe] setSphereMapEnabled unavailable in the installed Map service')
      return 'map_unavailable_sdk'
    }
    if (this.texturePath.length === 0) return 'map_unavailable_texture'
    try {
      const bytes = await context.resourceManager.getRawFileContent(this.texturePath)
      const source = image.createImageSource(bytes.buffer as ArrayBuffer)
      const pixelMap = await source.createPixelMap()
      // The starfield is decoration: decode failures must not take the globe
      // down with them, so fall back to Map Kit's own background.
      let starSource: image.ImageSource | undefined = undefined
      let starPixelMap: image.PixelMap | undefined = undefined
      try {
        const starBytes = await context.resourceManager.getMediaContent(starfieldResource)
        starSource = image.createImageSource(starBytes.buffer as ArrayBuffer)
        starPixelMap = await starSource.createPixelMap()
      } catch (_starError) {
        hilog.info(0x0000, 'StellariumArkUI', '[local-globe] starfield decode failed')
        starPixelMap = undefined
      }
      try {
        const params: mapCommon.SphereParams = {
          sunLightEnabled: false,
          cityLightEnabled: false,
          animateDuration: 0,
          coverageImage: pixelMap
        }
        // Map Kit paints this image behind the 3D sphere. Without it the
        // offline globe (MapType.NONE) floats on the empty-map background
        // instead of a night sky. Online Petal maps keep their own globe.
        if (starPixelMap !== undefined) params.backgroundImage = starPixelMap
        await controller.setSphereMapEnabled(true, params)
        return ''
      } finally {
        if (starPixelMap !== undefined) starPixelMap.release()
        if (starSource !== undefined) starSource.release()
        pixelMap.release()
        source.release()
      }
    } catch (error) {
      hilog.info(0x0000, 'StellariumArkUI',
        '[local-globe] sphere texture failed: %{public}s', (error as Error).message ?? String(error))
      return 'map_unavailable_texture'
    }
  }

  // Map Kit switches from the 3D globe to the 2D Mercator map around zoom 4.
  // coverageImage only paints the globe; without a 2D overlay the empty
  // MapType.NONE map shows its green background. Add the same planet texture as
  // a 2D ImageOverlay at/after the transition and remove it when back on globe.
  async sync2DOverlay(controller: map.MapComponentController, zoom: number): Promise<void> {
    if (!controller) return
    if (!supports2DMap(this.planet)) {
      this.remove2DOverlay()
      return
    }
    try {
      if (zoom >= 4) {
        if (this.surfaceOverlay !== undefined) return
        this.surfaceOverlay = await controller.addImageOverlay({
          bounds: {
            southwest: { latitude: -85.0511, longitude: -180 },
            northeast: { latitude: 85.0511, longitude: 180 }
          },
          image: this.mercatorPath,
          transparency: 0,
          clickable: false
        })
      } else {
        this.remove2DOverlay()
      }
    } catch (_error) {
      // Keep the globe surface; the user can still pick on the visible globe.
    }
  }

  remove2DOverlay(): void {
    if (this.surfaceOverlay !== undefined) {
      try { this.surfaceOverlay.remove() } catch (_error) {}
      this.surfaceOverlay = undefined
    }
  }
}
