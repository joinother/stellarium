// 观测记录分享图控制器（§15.4 切片 3）。
// 编排：已观测记录 → hero → 天区捕获/素材 → 地点快照 → 视图模型 → QR → 快照 → PNG → 分享/保存。
// 只依赖 ObservingSharePort / CommandPort / 纯函数；UI 快照卡挂载、CLI 状态与 toast 经 HostHooks 注入。

import { image } from '@kit.ImageKit'
import hilog from '@ohos.hilog'
import { CommandPort } from '../bridge/CommandPort'
import { MediaSaveResult } from '../bridge/MediaPort'
import { ObservingSharePort } from '../bridge/ObservingSharePort'
import { ObservingShareCardModel } from '../state/ObservingShareStore'
import {
  ObservationLogEntry,
  ObservingTargetRecord,
  StellariumBridgeResponse
} from '../common/types/StellariumTypes'
import { isSimulatedObserved, observingHeroPlanetArtName } from '../common/derive/observing'
import {
  buildObservationQrContent,
  buildObservationShareView,
  groupObservationEntries,
  OBSERVATION_SHARE_QR_BYTE_BUDGET,
  observationShareRecord,
  orderObservationShareGroups,
  ObservationShareGroup
} from '../common/derive/observationShare'
import {
  objectInspectorDeepSkyImageName,
  objectInspectorFallbackVisualKind,
  objectInspectorPlanetTexturePath,
} from '../common/derive/media'
import { I18n } from './I18n'

// 宿主注入的跨域动作：不把 AppStorage / toast / UI 状态塞进控制器。
export interface ObservingShareHostHooks {
  flashHint(text: string): void
  publishState(json: string): void
  setCardMounted(mounted: boolean): void
  isCardReady(): boolean
  // 用主记录的地点坐标逆地理编码；失败/离线时回调空串，由卡片回退记录地点名。
  resolveLocationName(entry: ObservationLogEntry, onDone: (name: string) => void): void
}

const SHARE_WATCHDOG_MS = 35000
const SHARE_CACHE_KEEP = 10
const OBSERVATION_SHARE_KEYWORD = 'stellarium-observing'

// 观测记录页分享来源：完整条目 + 当前列表名 + 可选的内嵌 `.sol` 文档。
export interface ObservationShareSource {
  entries: ObservationLogEntry[]
  listName: string
  solContent: string
  // 用户在分享弹窗选择的主目标；空串时按最近观测时间选取。
  heroKey?: string
}

// 记录页分享入口的列表来源；宿主用 planner/log store 的实现注入。
export interface ObservingShareSourcePort {
  listName(listId: string): string
  entriesFor(listId: string, onDone: (entries: ObservationLogEntry[]) => void): void
  exportSol(listId: string, onDone: (content: string | null) => void): void
}

export class ObservingShareController {
  private port: ObservingSharePort | null = null
  private commands: CommandPort | null = null
  private model: ObservingShareCardModel | null = null
  private hooks: ObservingShareHostHooks | null = null
  private source: ObservingShareSourcePort | null = null

  // 本次渲染的观测记录与内嵌文档；分享卡按目标聚合重复条目。
  private shareEntries: ObservationLogEntry[] = []
  private shareListName: string = ''
  private shareHeroKey: string = ''
  private resolvedLocationName: string = ''
  private pngText: string = ''
  private rendering = false
  private preparing = false
  private token = 0
  // 测试可注入较短看门狗；生产保持 35s。
  watchdogMs: number = SHARE_WATCHDOG_MS

  attach(port: ObservingSharePort, commands: CommandPort,
    model: ObservingShareCardModel, hooks: ObservingShareHostHooks): void {
    this.port = port
    this.commands = commands
    this.model = model
    this.hooks = hooks
  }

  // 记录页分享来源单独注入，避免把 planner controller / log store 塞进分享域。
  attachSource(source: ObservingShareSourcePort): void {
    this.source = source
  }

  // 记录页入口：按列表取条目；需要嵌入 `.ol` 时再导出 SOL 文本。
  shareList(listId: string, embedFull: boolean, saveOnly: boolean, heroKey: string): void {
    const source = this.source
    if (source === null || listId.length === 0) return
    const listName = source.listName(listId)
    source.entriesFor(listId, (entries: ObservationLogEntry[]): void => {
      if (entries.length === 0) {
        this.requireHooks().flashHint(I18n.t('obs_share_need_observed'))
        return
      }
      const start = (solContent: string): void => {
        this.renderObservationShare({
          entries: entries,
          listName: listName,
          solContent: solContent,
          heroKey: heroKey
        }, saveOnly, false, 'obs-records-' + Date.now().toString(36))
      }
      if (!embedFull) {
        start('')
        return
      }
      source.exportSol(listId, (content: string | null): void => {
        if (content === null) {
          this.requireHooks().flashHint(I18n.t('obs_record_save_failed'))
          return
        }
        start(content)
      })
    })
  }

  // CLI/自动化：固定缓存路径渲染，回包状态经 publishState hook。
  shareListToFixedPath(listId: string, requestId: string): void {
    const source = this.source
    const fail = (error: string): void => {
      this.requireHooks().publishState(JSON.stringify({
        ok: false, requestId: requestId, error: error
      }))
    }
    if (source === null || listId.length === 0) {
      fail('no observation list')
      return
    }
    const listName = source.listName(listId)
    source.entriesFor(listId, (entries: ObservationLogEntry[]): void => {
      if (entries.length === 0) {
        fail('no observation entries')
        return
      }
      source.exportSol(listId, (content: string | null): void => {
        if (content === null) {
          fail('could not export observation list')
          return
        }
        this.renderObservationShare({
          entries: entries,
          listName: listName,
          solContent: content
        }, false, true, requestId)
      })
    })
  }

  isRendering(): boolean {
    return this.rendering
  }

  private requirePort(): ObservingSharePort {
    const port = this.port
    if (port === null) throw new Error('ObservingShareController not attached')
    return port
  }

  private requireCommands(): CommandPort {
    const commands = this.commands
    if (commands === null) throw new Error('ObservingShareController not attached')
    return commands
  }

  private requireModel(): ObservingShareCardModel {
    const model = this.model
    if (model === null) throw new Error('ObservingShareController not attached')
    return model
  }

  private requireHooks(): ObservingShareHostHooks {
    const hooks = this.hooks
    if (hooks === null) throw new Error('ObservingShareController not attached')
    return hooks
  }

  // 观测记录页入口：按目标聚合重复条目后复用同一卡片/分享管线。
  // solContent 非空时写入 PNG iTXt（keyword stellarium-observing）。
  renderObservationShare(source: ObservationShareSource, saveOnly: boolean,
    fixedPath: boolean, requestId: string): void {
    if (this.rendering || this.preparing) {
      if (fixedPath) this.requireHooks().publishState(JSON.stringify({
        ok: false, requestId: requestId, error: 'share render already running'
      }))
      return
    }
    this.shareHeroKey = source.heroKey ?? ''
    const groups: ObservationShareGroup[] =
      orderObservationShareGroups(groupObservationEntries(source.entries), this.shareHeroKey)
    if (groups.length === 0) {
      if (fixedPath) {
        this.requireHooks().publishState(JSON.stringify({
          ok: false, requestId: requestId, error: 'no observation entries'
        }))
      } else {
        this.requireHooks().flashHint(I18n.t('obs_share_need_observed'))
      }
      return
    }
    const observed: ObservingTargetRecord[] = groups.map(
      (group: ObservationShareGroup): ObservingTargetRecord => observationShareRecord(group))
    this.shareEntries = source.entries
    this.shareListName = source.listName
    this.resolvedLocationName = ''
    this.pngText = source.solContent
    // 分享图地点必须按主记录（最新一条）的观测坐标逆地理编码；离线/失败才回退记录地点名。
    this.preparing = true
    this.requireHooks().resolveLocationName(groups[0].latest, (name: string): void => {
      if (!this.preparing) return
      this.preparing = false
      this.resolvedLocationName = name
      this.startRender(observed, observed[0], saveOnly, fixedPath, requestId)
    })
  }

  private startRender(observed: ObservingTargetRecord[], hero: ObservingTargetRecord,
    saveOnly: boolean, fixedPath: boolean, requestId: string): void {
    const hooks = this.requireHooks()
    const token = ++this.token
    this.rendering = true
    // 渲染期间才挂载隐藏卡；onReady 后 componentSnapshot 才能按 id 取图。
    hooks.setCardMounted(true)
    // 看门狗：解码/快照/扫码任一环节的 Promise 不 settle 时，35s 后必定复位并回包，
    // 否则一次异常会让本次进程内所有后续分享都报 "already running"。
    setTimeout(() => {
      if (token === this.token && this.rendering) {
        this.fail(fixedPath, requestId, 'share render timed out', token)
      }
    }, this.watchdogMs)
    if (!fixedPath) hooks.flashHint(I18n.t('obs_share_preparing'))
    hilog.info(0x0000, 'StellariumArkUI',
      '[observing-share] render start key=%{public}s catalog=%{public}s fixedPath=%{public}s',
      hero.key, hero.catalogId, fixedPath.toString())
    const model = this.requireModel()
    model.rows = []
    model.overflowText = ''
    model.qrPartialText = ''
    model.qrFailed = false
    model.embedsRecords = false
    this.releaseQr()
    this.releaseHero()
    model.useGradient = false
    model.useFallbackResource = true
    // 主图优先用引擎按记录时刻离屏渲染的真实天区（含恒星/星云/行星环/卫星轨道线）；
    // 用户上传图与引擎不可用时再回退到本地素材链。
    this.captureSkyHero(hero, (skyPath: string) => {
      if (token !== this.token) return
      if (skyPath.length === 0) {
        this.renderHeroFromAssets(observed, hero, saveOnly, fixedPath, requestId, token)
        return
      }
      hilog.info(0x0000, 'StellariumArkUI', '[observing-share] sky capture=%{public}s', skyPath)
      const port = this.requirePort()
      port.decodeImage(skyPath, 1080, 2160).then((pixelMap: image.PixelMap) => {
        // 独立捕获文件只在本次解码后使用一次，及时清理避免 cache 累积。
        port.deleteFile(skyPath)
        if (token !== this.token) {
          port.releasePixelMap(pixelMap)
          return
        }
        model.backgroundPixelMap = pixelMap
        model.useFallbackResource = false
        hilog.info(0x0000, 'StellariumArkUI', '[observing-share] sky capture decoded')
        this.continueShare(saveOnly, fixedPath, requestId, token)
      }).catch((error: Error) => {
        port.deleteFile(skyPath)
        if (token !== this.token) return
        hilog.warn(0x0000, 'StellariumArkUI',
          '[observing-share] sky capture decode failed path=%{public}s error=%{public}s', skyPath, String(error))
        this.renderHeroFromAssets(observed, hero, saveOnly, fixedPath, requestId, token)
      })
    })
  }

  // 调用原生命令 captureObservingHero：按记录时刻/目标尺寸渲染 1080×2160 天区。
  // 命令返回 pending 时轮询；对象缺失等终态错误立即回空串，交给素材兜底。
  private captureSkyHero(hero: ObservingTargetRecord, onDone: (path: string) => void): void {
    const port = this.requirePort()
    if (hero.heroImagePath.length > 0 && port.fileExists(hero.heroImagePath)) {
      // 用户上传配图优先级最高，沿用原路径（由调用方解码）。
      onDone('')
      return
    }
    const payload: Record<string, Object> = {}
    // 每次捕获独立输出文件；超时后的旧 native 捕获不会覆盖新请求的 PNG。
    payload['requestId'] = 'obs-' + Date.now().toString(36) + '-' +
      Math.floor(Math.random() * 1679616).toString(36)
    payload['width'] = 1080
    payload['height'] = 2160
    payload['marginPercent'] = 80
    // 1080×2160 卡片版式推得的 M 区中心：标题簇到 y≈456，5 行列表顶约 y≈1123，
    // 3 行时 M 中心约 0.39、5 行约 0.36，取 0.37 作为稳定的视觉锚点。
    payload['centerYRatio'] = 0.37
    // 只有模拟记录才用 observedJd；实时记录一律用真实标记时间，避免旧记录里
    // 隐藏的 JD 把“实时”分享图取景到另一个时刻。
    const jd = isSimulatedObserved(hero)
      ? hero.observedJd
      : (hero.observedAt >= 0 ? hero.observedAt / 86400000 + 2440587.5 : -1)
    payload['jd'] = jd
    // 只把“人造卫星”走卫星取景；月球等自然卫星的 objectType 是“卫星”，
    // 若按“卫星”匹配会被误判为点状目标并叠加准星/轨道线。
    const snapshotSatellite = hero.objectType.includes('人造') || hero.objectTypeI18n.includes('人造') ||
      hero.objectType.toLowerCase().includes('artificial')
    const targetName = hero.englishName.length > 0 ? hero.englishName
      : (hero.displayName.length > 0 ? hero.displayName : hero.key)
    const proceed = (satellite: boolean): void => {
      payload['satellite'] = satellite
      if (hero.custom || hero.hasManualCoords) {
        payload['name'] = ''
        payload['raHours'] = hero.raHours
        payload['decDegrees'] = hero.decDegrees
      } else {
        payload['name'] = targetName
      }
      // 300×100ms≈30s：native 捕获在宿主 35s 看门狗前收口。
      this.requireCommands().requestLongRunning('captureObservingHero', JSON.stringify(payload),
        (r: StellariumBridgeResponse) => {
          const path = r.path !== undefined && r.path !== null ? String(r.path) : ''
          hilog.info(0x0000, 'StellariumArkUI',
            '[observing-share] capture result ok=true path=%{public}s fov=%{public}s',
            path, r.fovDegrees !== undefined ? String(r.fovDegrees) : '-')
          onDone(port.fileExists(path) ? path : '')
        },
        (r: StellariumBridgeResponse) => {
          hilog.info(0x0000, 'StellariumArkUI',
            '[observing-share] capture unavailable error=%{public}s',
            r.error !== undefined ? String(r.error) : '(none)')
          onDone('')
        }, undefined, 300)
    }
    if (snapshotSatellite) {
      proceed(true)
      return
    }
    if (hero.custom || hero.hasManualCoords || targetName.length === 0) {
      proceed(false)
      return
    }
    // 导入/旧记录可能没有“人造”类型快照：按名称问一次引擎，只认可精确命中（§16.2.5）。
    this.requireCommands().requestInteractive('listMatchingObjects', targetName, (r: StellariumBridgeResponse) => {
      proceed(this.engineTypeIsSatellite(r, targetName))
    }, () => { proceed(false) })
  }

  private engineTypeIsSatellite(r: StellariumBridgeResponse, targetName: string): boolean {
    if (r.ok !== true || r.keys === undefined) return false
    const types = r.typeIds !== undefined ? r.typeIds : r.types
    if (types === undefined) return false
    for (let index = 0; index < r.keys.length; index++) {
      if (r.keys[index].toLowerCase() !== targetName.toLowerCase()) continue
      if (types[index] === undefined) return false
      const type = String(types[index]).toLowerCase()
      return type.includes('satellite') || type.includes('artificial')
    }
    return false
  }

  // 素材兜底链：用户上传 > 行星艺术图 > DSO 贴图 > fallback > 渐变。
  private renderHeroFromAssets(observed: ObservingTargetRecord[], hero: ObservingTargetRecord,
    saveOnly: boolean, fixedPath: boolean, requestId: string, token: number): void {
    if (token !== this.token) return
    const model = this.requireModel()
    const port = this.requirePort()
    this.resolveHeroImage(hero, (imagePath: string, artName: string) => {
      if (token !== this.token) return
      hilog.info(0x0000, 'StellariumArkUI', '[observing-share] hero image=%{public}s art=%{public}s',
        imagePath.length > 0 ? imagePath : '(none)', artName.length > 0 ? artName : '(none)')
      if (artName.length > 0) {
        port.decodeMediaImage(artName, 1080, 2160).then((pixelMap: image.PixelMap) => {
          if (token !== this.token) {
            port.releasePixelMap(pixelMap)
            return
          }
          model.backgroundPixelMap = pixelMap
          model.useFallbackResource = false
          hilog.info(0x0000, 'StellariumArkUI', '[observing-share] hero art decoded')
          this.continueShare(saveOnly, fixedPath, requestId, token)
        }).catch((error: Error) => {
          if (token !== this.token) return
          hilog.warn(0x0000, 'StellariumArkUI',
            '[observing-share] hero art decode failed name=%{public}s error=%{public}s', artName, String(error))
          model.useFallbackResource = true
          this.continueShare(saveOnly, fixedPath, requestId, token)
        })
        return
      }
      if (imagePath.length === 0) {
        model.useFallbackResource = true
        this.continueShare(saveOnly, fixedPath, requestId, token)
        return
      }
      // 沙箱路径直接交给 Image 在离屏快照中可能静默失败；先解码为 PixelMap。
      port.decodeImage(imagePath, 1080, 2160).then((pixelMap: image.PixelMap) => {
        if (token !== this.token) {
          port.releasePixelMap(pixelMap)
          return
        }
        model.backgroundPixelMap = pixelMap
        model.useFallbackResource = false
        hilog.info(0x0000, 'StellariumArkUI', '[observing-share] hero decoded')
        this.continueShare(saveOnly, fixedPath, requestId, token)
      }).catch((error: Error) => {
        if (token !== this.token) return
        hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] hero decode failed path=%{public}s error=%{public}s',
          imagePath, String(error))
        model.useFallbackResource = true
        this.continueShare(saveOnly, fixedPath, requestId, token)
      })
    })
  }

  // 主图解析：路径（沙箱文件）与资源名（app.media 预渲染行星图）二选一。
  private resolveHeroImage(hero: ObservingTargetRecord,
    onDone: (path: string, artName: string) => void): void {
    const port = this.requirePort()
    if (hero.heroImagePath.length > 0 && port.fileExists(hero.heroImagePath)) {
      onDone(hero.heroImagePath, '')
      return
    }
    if (hero.custom || hero.englishName.length === 0) {
      onDone('', '')
      return
    }
    // 行星/月球用预渲染艺术图（星球圆面 + 深空底），比等距圆柱贴图全出血更可读。
    const planetArt = observingHeroPlanetArtName(hero.englishName, hero.displayName)
    if (planetArt.length > 0) {
      onDone('', planetArt)
      return
    }
    // 其余太阳系天体（如冥王星/卫星）退回本地天体纹理（textures/*.png）。
    const planetTexture = objectInspectorPlanetTexturePath(hero.englishName)
    if (planetTexture.length > 0) {
      port.resolveDetailAsset(planetTexture).then((path: string) => { onDone(path, '') })
        .catch(() => { onDone('', '') })
      return
    }
    // 深空天体：目录号优先（M 45 → pleiades.png），再按英文名/显示名匹配。
    const imageName = this.heroDsoImageName(hero, hero.catalogId, hero.objectType)
    if (imageName.length > 0) {
      port.resolveDetailAsset('nebulae/default/' + imageName).then((path: string) => { onDone(path, '') })
        .catch(() => { onDone('', '') })
      return
    }
    // WUT 加入的记录可能没有 catalogId；向引擎查一次精确匹配，补齐目录号/类型后重试。
    const query = hero.englishName.length > 0 ? hero.englishName : hero.displayName
    if (query.length === 0) {
      onDone('', '')
      return
    }
    this.requireCommands().requestInteractive('listMatchingObjects', query, (r: StellariumBridgeResponse) => {
      if (r.ok !== true || r.keys === undefined || r.ids === undefined) {
        onDone('', '')
        return
      }
      const keys = r.keys
      const ids = r.ids
      const types = r.typeIds !== undefined ? r.typeIds : r.types
      let catalogId = ''
      let objectType = ''
      for (let index = 0; index < keys.length; index++) {
        if (keys[index].toLowerCase() !== query.toLowerCase()) continue
        if (ids[index] !== undefined) catalogId = ids[index]
        if (types !== undefined && types[index] !== undefined) objectType = types[index]
        break
      }
      if (catalogId.length === 0) {
        onDone('', '')
        return
      }
      const resolvedName = this.heroDsoImageName(hero, catalogId, objectType)
      if (resolvedName.length === 0) {
        onDone('', '')
        return
      }
      port.resolveDetailAsset('nebulae/default/' + resolvedName)
        .then((path: string) => { onDone(path, '') }).catch(() => { onDone('', '') })
    }, () => { onDone('', '') })
  }

  private heroDsoImageName(hero: ObservingTargetRecord, catalogId: string, objectType: string): string {
    const fallbackKind = objectInspectorFallbackVisualKind(objectType, objectType)
    const searchText = (catalogId + ' ' + hero.englishName + ' ' + hero.displayName).toLowerCase()
    return objectInspectorDeepSkyImageName(fallbackKind, searchText)
  }

  private releaseQr(): void {
    const model = this.requireModel()
    const port = this.requirePort()
    port.releasePixelMap(model.qrPixelMap)
    model.qrPixelMap = undefined
    port.releasePixelMap(model.downloadQrPixelMap)
    model.downloadQrPixelMap = undefined
  }

  private releaseHero(): void {
    const model = this.requireModel()
    this.requirePort().releasePixelMap(model.backgroundPixelMap)
    model.backgroundPixelMap = undefined
  }

  // token 只允许当前渲染收口；旧管线（例如看门狗判超时之后才返回的 Promise）
  // 不得复位新渲染的 flag、模型图片或 CLI 状态。
  private fail(fixedPath: boolean, requestId: string, error: string, token: number): void {
    if (token !== this.token) return
    this.releaseQr()
    this.releaseHero()
    this.rendering = false
    this.preparing = false
    this.shareEntries = []
    this.shareListName = ''
    this.resolvedLocationName = ''
    this.pngText = ''
    const hooks = this.requireHooks()
    hooks.setCardMounted(false)
    hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] render failed: %{public}s', error)
    if (fixedPath) {
      hooks.publishState(JSON.stringify({ ok: false, requestId: requestId, error: error }))
    } else {
      hooks.flashHint(I18n.t('obs_share_failed'))
    }
  }

  private shareFileName(now: Date): string {
    const pad = (value: number): string => value < 10 ? '0' + value.toString() : value.toString()
    // 精确到秒：同一分钟内重复分享不再互相覆盖（§16.3.4）。
    return 'observing-share-' + now.getFullYear().toString() + pad(now.getMonth() + 1) + pad(now.getDate()) +
      '-' + pad(now.getHours()) + pad(now.getMinutes()) + pad(now.getSeconds()) + '.png'
  }

  private captureCard(saveOnly: boolean, fixedPath: boolean, requestId: string, token: number,
    attempt: number = 0): void {
    if (token !== this.token) return
    const port = this.requirePort()
    const hooks = this.requireHooks()
    const now = new Date()
    const dir = port.cacheDir() + '/observing-share'
    port.ensureDir(dir)
    const fileName = fixedPath ? 'observing-share.png' : this.shareFileName(now)
    const path = dir + '/' + fileName
    if (!fixedPath) port.pruneShareCache(dir, path, SHARE_CACHE_KEEP)
    port.captureCard('observing-share-card').then((pixelMap: image.PixelMap) => {
      if (token !== this.token) {
        port.releasePixelMap(pixelMap)
        return
      }
      this.packSharePng(pixelMap, path).then(() => {
        port.releasePixelMap(pixelMap)
        if (token !== this.token) return
        const embeddedBytes = fixedPath
          ? port.readPngText(path, OBSERVATION_SHARE_KEYWORD).length : 0
        const resolvedLocationName = this.resolvedLocationName
        this.releaseQr()
        this.releaseHero()
        this.rendering = false
        this.preparing = false
        this.shareEntries = []
        this.shareListName = ''
        this.resolvedLocationName = ''
        this.pngText = ''
        hooks.setCardMounted(false)
        if (fixedPath) {
          const bytes = port.fileSize(path)
          hilog.info(0x0000, 'StellariumArkUI', '[observing-share] captured %{public}s bytes',
            bytes.toString())
          hooks.publishState(JSON.stringify({
            ok: true, requestId: requestId, path: path, bytes: bytes,
            embeddedBytes: embeddedBytes, locationName: resolvedLocationName
          }))
          return
        }
        if (saveOnly) {
          port.savePngAs(path, fileName, (result: MediaSaveResult) => {
            if (result === MediaSaveResult.Saved) hooks.flashHint(I18n.t('obs_share_image_saved'))
            else if (result === MediaSaveResult.Failed) hooks.flashHint(I18n.t('obs_share_failed'))
          })
        } else {
          port.sharePng(path, fileName, (ok: boolean) => {
            if (!ok) hooks.flashHint(I18n.t('obs_share_failed'))
          })
        }
      }).catch((error: Error) => {
        port.releasePixelMap(pixelMap)
        this.fail(fixedPath, requestId, String(error), token)
      })
    }).catch((error: Error) => {
      // 隐藏卡按需挂载后，首次快照可能早于 onReady；短暂重试，仍失败才收口。
      if (!hooks.isCardReady() && attempt < 5 && token === this.token) {
        setTimeout(() => { this.captureCard(saveOnly, fixedPath, requestId, token, attempt + 1) }, 100)
        return
      }
      this.fail(fixedPath, requestId, String(error), token)
    })
  }

  // PNG 编码后在 IEND 前插入 iTXt；旧分享路径没有文本时保持原样。
  private async packSharePng(pixelMap: image.PixelMap, path: string): Promise<void> {
    const port = this.requirePort()
    await port.packPng(pixelMap, path)
    const text = this.pngText
    if (text.length > 0) {
      await port.embedPngText(path, OBSERVATION_SHARE_KEYWORD, text)
    }
  }

  private continueShare(saveOnly: boolean, fixedPath: boolean, requestId: string, token: number): void {
    if (token !== this.token) return
    const model = this.requireModel()
    const port = this.requirePort()
    this.fillObservationModel()
    // pngText 非空表示本次分享图写入了完整 `.sol`/`.ol`；卡片据此提示可从图片导入。
    model.embedsRecords = this.pngText.length > 0
    // 统一 App Linking 单码（https://skyinstrument.cn/obs?d=...）：已装直达导入，未装跳转下载。
    model.downloadQrPixelMap = undefined
    const qr = buildObservationQrContent(this.shareEntries, this.shareListName,
      OBSERVATION_SHARE_QR_BYTE_BUDGET, this.shareHeroKey)
    if (qr.truncated) {
      model.qrPartialText = I18n.format('obs_share_records_qr_partial',
        [qr.included.toString(), qr.total.toString()])
    }
    port.generateQr(qr.content, 292).then((qrPixelMap: image.PixelMap) => {
      if (token !== this.token) {
        port.releasePixelMap(qrPixelMap)
        return
      }
      model.qrPixelMap = qrPixelMap
      model.qrFailed = false
      setTimeout(() => { this.captureCard(saveOnly, fixedPath, requestId, token) }, 240)
    }).catch((error: Error) => {
      if (token !== this.token) return
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] QR failed: %{public}s', String(error))
      model.qrFailed = true
      setTimeout(() => { this.captureCard(saveOnly, fixedPath, requestId, token) }, 240)
    })
  }

  private fillObservationModel(): void {
    const model = this.requireModel()
    const view = buildObservationShareView(this.shareEntries, {
      simulatedSuffix: I18n.t('obs_share_simulated_suffix'),
      loggedSuffix: I18n.t('obs_share_logged_suffix'),
      summary: (targets: number, entries: number): string =>
        I18n.format('obs_share_records_summary', [targets.toString(), entries.toString()]),
      count: (count: number): string => I18n.format('obs_share_target_count', [count.toString()]),
      typeLabel: (entry: ObservationLogEntry): string => {
        if (entry.type.trim().toLowerCase() === 'customobject' ||
          entry.type.trim().toLowerCase() === 'custom') {
          return I18n.t('obs_custom_type')
        }
        if (entry.objtype.trim().length > 0) return entry.objtype
        return entry.type.length > 0 ? I18n.objectType(entry.type) : ''
      },
      magnitude: (value: string): string => I18n.format('obs_share_magnitude', [value]),
      moreRows: (count: number): string => I18n.format('obs_share_list_more', [count.toString()]),
      locationName: (_entry: ObservationLogEntry): string => this.resolvedLocationName
    }, this.shareHeroKey)
    if (view === null) return
    model.heroDisplayName = view.heroDisplayName
    model.heroDatetimeText = view.heroDatetimeText
    model.heroMetaText = view.heroMetaText
    model.summaryText = view.summaryText
    model.locationLine = view.locationLine
    model.rows = view.rows
    model.overflowText = view.overflowText
  }
}
