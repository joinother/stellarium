import {
  CatalogHealthEntry, CatalogHealthResponse, StarCatalogItem, StarCatalogRaw,
  StarCatalogsResponse, StarCatalogStatusResponse
} from '../pages/MainWindowModels'
import { CatOption, StellariumBridgeResponse } from '../pages/StellariumTypes'
import { I18n } from '../pages/I18n'
import { catalogIconForModule } from '../common/derive/catalog'
import { CommandPort } from '../bridge/CommandPort'
import { CatalogStore, buildStarCatalogFallback, mapStarCatalogRaw } from '../state/CatalogStore'
import hilog from '@ohos.hilog'

// 星表下载/轮询/导入/卸载与三类加载器的控制器：持有 CommandPort、600ms 轮询与请求序号。
// CatalogStore 只保留 @Observed 数据、纯 helper 与面板读值；搜索域/健康标志经 hooks 回注。
export interface StarCatalogHostHooks {
  languageSerial(): number
  flashHint(text: ResourceStr): void
  pendingPluginCatalogId(): string
  clearPendingPluginCatalogId(): void
  searchCategory(): string
  categoryModuleId(): string
  loadCategoryObjects(category: string, moduleIdOverride: string): void
  publishSearchBrowserState(): void
  setCatalogHealthLoaded(loaded: boolean): void
  setCatalogManifestPresent(present: boolean): void
  setSatelliteCatalogHealth(health: CatalogHealthEntry): void
}

export class StarCatalogController {
  private port: CommandPort
  private store: CatalogStore
  private hooks: StarCatalogHostHooks
  // 列表刷新序号：防止「打开面板时的旧回包」与「导入后重拉」竞争。
  private catalogLoadSequence: number = 0
  private pollTimer: number = -1
  private pollInFlight: boolean = false

  constructor(port: CommandPort, store: CatalogStore, hooks: StarCatalogHostHooks) {
    this.port = port
    this.store = store
    this.hooks = hooks
  }

  // 星表下载面板：每次打开都重查；桥不可用 / 回包为空时保留静态快照；旧回包由序号丢弃。
  loadStarCatalogs(): void {
    this.store.catalogLoading = true
    const loadSeq = ++this.catalogLoadSequence
    this.port.requestWhenReady('getStarCatalogs', '', (r: StellariumBridgeResponse) => {
      if (loadSeq !== this.catalogLoadSequence) return
      const resp = r as StarCatalogsResponse
      const list = resp.catalogs ?? []
      this.store.catalogList = list.length > 0
        ? list.map((c: StarCatalogRaw): StarCatalogItem => mapStarCatalogRaw(c))
        : buildStarCatalogFallback()
      this.store.catalogLoading = false
    }, () => {
      if (loadSeq !== this.catalogLoadSequence) return
      this.store.catalogList = buildStarCatalogFallback()
      this.store.catalogLoading = false
    })
  }

  // 手动导入：宿主把文件落到暂存目录后传来路径；桥按 MD5 识别目标级并热加载。
  importLocalCatalog(sourcePath: string, onFinally?: () => void): void {
    if (this.store.catalogImporting) {
      hilog.warn(0xD002, 'Stellarium', '[star-catalog] import skipped: previous import still running')
      if (onFinally !== undefined) onFinally()
      return
    }
    this.store.catalogImporting = true
    this.store.catalogMsg = I18n.t('catalog_importing')
    hilog.info(0xD002, 'Stellarium', '[star-catalog] import start path=%{public}s', sourcePath)
    this.port.requestLongRunning('importStarCatalog', sourcePath, (r: StellariumBridgeResponse) => {
      this.store.catalogImporting = false
      this.store.catalogMsg = ''
      if (onFinally !== undefined) onFinally()
      const importedId = r.id ?? ''
      hilog.info(0xD002, 'Stellarium', '[star-catalog] import ok id=%{public}s', importedId)
      if (r.ok === true && importedId.length > 0) {
        this.markCatalogLoaded(importedId)
      }
      this.hooks.flashHint(this.importResultHint(r))
      this.loadStarCatalogs()
    }, (r: StellariumBridgeResponse) => {
      this.store.catalogImporting = false
      this.store.catalogMsg = ''
      if (onFinally !== undefined) onFinally()
      hilog.warn(0xD002, 'Stellarium',
        '[star-catalog] import failed reason=%{public}s error=%{public}s',
        r.reason ?? '', r.error ?? '')
      this.hooks.flashHint(this.importResultHint(r))
    }, (progress: StellariumBridgeResponse): void => {}, 1200)
  }

  private importResultHint(r: StellariumBridgeResponse): string {
    if (r.ok === true) {
      return I18n.t('catalog_import_success')
    }
    const reason = r.reason ?? ''
    if (reason === 'checksum_mismatch') {
      return I18n.t('catalog_import_no_match')
    }
    if (reason === 'prerequisite') {
      return I18n.t('catalog_prereq_missing')
    }
    return I18n.t('catalog_import_failed')
  }

  // 导入成功后乐观标记对应级已加载，避免重拉回包前仍显示「手动导入」。
  private markCatalogLoaded(id: string): void {
    this.store.catalogList = this.store.catalogList.map((item: StarCatalogItem): StarCatalogItem => {
      if (item.id !== id) return item
      return {
        id: item.id, name: item.name, size: item.size, key: item.key, fileName: item.fileName,
        url: item.url, html: item.html, checked: true, magRange: item.magRange, count: item.count,
        sizeMb: item.sizeMb, checksum: item.checksum, source: item.source, sourcePage: item.sourcePage,
        removable: item.removable, partialBytes: 0
      }
    })
  }

  private isZh(): boolean {
    return I18n.getLanguage().toLowerCase().startsWith('zh')
  }

  private formatBytesMb(bytes: number): string {
    const mb = Math.max(0, bytes) / (1024 * 1024)
    return mb >= 1024 ? (mb / 1024).toFixed(2) + ' GB' : mb.toFixed(1) + ' MB'
  }

  private formatSpeed(bps: number): string {
    if (!Number.isFinite(bps) || bps <= 0) return ''
    if (bps >= 1024 * 1024) return (bps / (1024 * 1024)).toFixed(1) + ' MB/s'
    return Math.max(1, Math.round(bps / 1024)).toString() + ' KB/s'
  }

  private downloadFailureHint(reason: string, fallbackError: string): string {
    const zh = this.isZh()
    if (reason === 'prerequisite') {
      return I18n.t('catalog_prereq_missing')
    }
    if (reason === 'disk_space') {
      return zh
        ? '设备剩余存储空间不足，请清理空间后再下载该星表。'
        : 'Not enough storage space to download this star catalog.'
    }
    if (reason === 'already_loaded') {
      return I18n.t('catalog_loaded')
    }
    if (reason === 'checksum_mismatch') {
      return zh
        ? '下载文件校验未通过，已自动清理，请重试或改用手动导入。'
        : 'Downloaded catalog checksum mismatch; cleaned up. Please retry or import manually.'
    }
    if (reason === 'cancelled') {
      return zh
        ? '已取消下载，已下载部分已保留，可随时继续下载。'
        : 'Download cancelled; partial data kept for resume.'
    }
    if (fallbackError.length > 0) {
      return (zh ? '下载失败：' : 'Download failed: ') + fallbackError
    }
    return I18n.t('msg_download_failed')
  }

  stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer)
      this.pollTimer = -1
    }
    this.pollInFlight = false
  }

  resumePollingIfNeeded(): void {
    if (this.store.catalogBusy && this.store.catalogDownloadingId.length > 0 && this.pollTimer < 0) {
      this.pollCatalogStatus(this.store.catalogDownloadingId)
    }
  }

  // 下载启动：校验前置级与忙状态，下发命令（自动 .part 续传）并异步轮询。
  startCatalogDownload(id: string): void {
    if (this.store.catalogBusy) {
      this.hooks.flashHint(I18n.t('msg_catalog_downloading'))
      return
    }
    if (this.store.hasMissingPrerequisite(id)) {
      const hint = I18n.t('catalog_prereq_missing')
      this.store.catalogErrorId = id
      this.store.catalogMsg = hint
      this.hooks.flashHint(hint)
      return
    }
    const zh = this.isZh()
    const item = this.store.catalogList.find((c: StarCatalogItem) => c.id === id)
    const resuming = item !== undefined && item.partialBytes > 0
    this.store.catalogBusy = true
    this.store.catalogDownloadingId = id
    this.store.catalogErrorId = ''
    this.store.catalogProgressBytes = item !== undefined ? item.partialBytes : 0
    this.store.catalogTotalBytes = item !== undefined && item.sizeMb > 0 ? Math.round(item.sizeMb * 1024 * 1024) : 0
    this.store.catalogSpeedBps = 0
    this.store.catalogProgressPercent = this.store.catalogTotalBytes > 0
      ? Math.min(99, Math.round((this.store.catalogProgressBytes * 100) / this.store.catalogTotalBytes))
      : 0
    const startText = resuming
      ? (zh ? '继续下载 ' + id + ' …' : 'Resuming ' + id + ' …')
      : (zh ? '开始下载 ' + id + ' …' : 'Starting download ' + id + ' …')
    this.store.catalogMsg = startText
    this.hooks.flashHint(startText)

    const r = this.port.request('downloadStarCatalog', id) as StarCatalogStatusResponse
    if (!r || !r.ok) {
      this.store.catalogBusy = false
      this.store.catalogDownloadingId = ''
      const hint = this.downloadFailureHint(r?.reason ?? '', r?.error ?? '')
      this.store.catalogErrorId = id
      this.store.catalogMsg = hint
      this.hooks.flashHint(hint)
      return
    }
    if (typeof r.totalBytes === 'number' && r.totalBytes > 0) this.store.catalogTotalBytes = r.totalBytes
    if (typeof r.bytes === 'number' && r.bytes >= 0) this.store.catalogProgressBytes = r.bytes
    this.pollCatalogStatus(id)
  }

  cancelCatalogDownload(): void {
    const activeId = this.store.catalogDownloadingId
    this.stopPolling()
    this.store.catalogBusy = false
    this.store.catalogDownloadingId = ''
    this.store.catalogSpeedBps = 0
    this.port.requestWhenReady('cancelStarCatalogDownload', '', () => {
      const hint = this.downloadFailureHint('cancelled', '')
      this.store.catalogErrorId = activeId
      this.store.catalogMsg = hint
      this.hooks.flashHint(hint)
      this.loadStarCatalogs()
    }, () => {
      this.loadStarCatalogs()
    })
  }

  // 卸载最高已加载的用户扩展星表（stars5..stars8）以释放设备存储空间。
  removeStarCatalog(id: string): void {
    if (this.store.catalogRemovingId.length > 0 || this.store.catalogBusy || this.store.catalogImporting) {
      return
    }
    const zh = this.isZh()
    this.store.catalogRemovingId = id
    this.port.requestWhenReady('removeStarCatalog', id, (r: StellariumBridgeResponse) => {
      this.store.catalogRemovingId = ''
      if (r.ok === true) {
        this.store.catalogErrorId = ''
        this.store.catalogMsg = ''
        this.hooks.flashHint(zh ? ('已卸载 ' + id + ' 并释放存储空间') : ('Removed ' + id + ' and freed storage'))
        this.loadStarCatalogs()
      } else {
        const errText = zh
          ? ('卸载失败：' + (r.error ?? '请先卸载更高级星表'))
          : ('Failed to remove: ' + (r.error ?? 'remove higher catalog first'))
        this.hooks.flashHint(errText)
      }
    }, () => {
      this.store.catalogRemovingId = ''
      this.hooks.flashHint(zh ? '卸载失败，请重试' : 'Failed to remove catalog')
    })
  }

  // 600ms interval + 非阻塞 requestWhenReady，避免阻塞主线程。
  private pollCatalogStatus(id: string): void {
    this.stopPolling()
    this.pollTimer = setInterval(() => {
      if (this.pollInFlight) return
      this.pollInFlight = true
      this.port.requestWhenReady('getStarCatalogStatus', '', (raw: StellariumBridgeResponse) => {
        this.pollInFlight = false
        if (!this.store.catalogBusy || this.store.catalogDownloadingId !== id) {
          this.stopPolling()
          return
        }
        const r = raw as StarCatalogStatusResponse
        if (!r || !r.ok) {
          this.stopPolling()
          this.store.catalogBusy = false
          this.store.catalogDownloadingId = ''
          return
        }
        const zh = this.isZh()
        const state = r.state ?? 'downloading'
        const bytes = r.bytes ?? 0
        const total = (typeof r.totalBytes === 'number' && r.totalBytes > 0) ? r.totalBytes : this.store.catalogTotalBytes
        const speed = typeof r.speedBps === 'number' && r.speedBps > 0 ? r.speedBps : 0
        this.store.catalogProgressBytes = bytes
        if (total > 0) this.store.catalogTotalBytes = total
        this.store.catalogSpeedBps = speed
        this.store.catalogProgressPercent = total > 0
          ? Math.min(100, Math.round((bytes * 100) / total))
          : 0

        if (state === 'done') {
          this.stopPolling()
          const md5ok = r.md5ok === true
          this.store.catalogProgressPercent = md5ok ? 100 : 0
          this.store.catalogSpeedBps = 0
          this.store.catalogBusy = false
          this.store.catalogDownloadingId = ''
          if (md5ok) {
            this.store.catalogErrorId = ''
            this.store.catalogMsg = zh ? ('「' + id + '」下载完成并已加载') : (id + ' downloaded and loaded')
          } else {
            this.store.catalogErrorId = id
            this.store.catalogMsg = this.downloadFailureHint('checksum_mismatch', '')
          }
          this.hooks.flashHint(this.store.catalogMsg)
          this.loadStarCatalogs()
        } else if (state === 'cancelled') {
          this.stopPolling()
          this.store.catalogBusy = false
          this.store.catalogDownloadingId = ''
          this.store.catalogSpeedBps = 0
          this.store.catalogErrorId = id
          this.store.catalogMsg = this.downloadFailureHint('cancelled', '')
          this.hooks.flashHint(this.store.catalogMsg)
          this.loadStarCatalogs()
        } else if (state === 'error') {
          this.stopPolling()
          const hint = this.downloadFailureHint(r.reason ?? '', r.error ?? '')
          this.store.catalogErrorId = id
          this.store.catalogMsg = hint
          this.hooks.flashHint(hint)
          this.store.catalogBusy = false
          this.store.catalogDownloadingId = ''
          this.store.catalogSpeedBps = 0
          this.loadStarCatalogs()
        } else {
          const downloadedStr = this.formatBytesMb(bytes)
          const totalStr = total > 0 ? (' / ' + this.formatBytesMb(total)) : ''
          const pctStr = total > 0 ? (' (' + this.store.catalogProgressPercent.toString() + '%)') : ''
          const speedStr = this.formatSpeed(speed)
          const speedSuffix = speedStr.length > 0 ? (' · ' + speedStr) : ''
          this.store.catalogMsg = downloadedStr + totalStr + pctStr + speedSuffix
        }
      }, () => {
        this.pollInFlight = false
      })
    }, 600)
  }

  // 对象目录分类 chips：回包后更新本域分类并经 hooks 提交 SearchStore；语言代际不符则丢弃。
  loadObjectCatalogCategories(languageSerial: number): void {
    this.port.requestWhenReady('getObjectCatalogCategories', '', (result: StellariumBridgeResponse) => {
      if (this.hooks.languageSerial() !== languageSerial) return
      if (result.ok !== true || !Array.isArray(result.items)) return
      const items = result.items as Array<Record<string, Object>>
      const categories: CatOption[] = []
      for (let index = 0; index < items.length; index++) {
        const item = items[index]
        const moduleId = item['moduleId'] !== undefined ? String(item['moduleId']) : ''
        const label = item['label'] !== undefined ? String(item['label']) : moduleId
        if (moduleId.length === 0) continue
        categories.push({
          code: 'module:' + moduleId,
          label: label,
          moduleId: moduleId,
          iconKey: catalogIconForModule(moduleId),
          group: item['group'] !== undefined ? String(item['group']) : moduleId.split(':')[0],
          isCoreSubset: item['isCoreSubset'] === true,
          isPluginCatalog: item['isPluginCatalog'] === true
        })
      }
      this.store.objectCatalogCategories = categories
      this.hooks.publishSearchBrowserState()
      const pendingModuleId = this.hooks.pendingPluginCatalogId()
      if (pendingModuleId.length > 0 && categories.some((item: CatOption) => item.moduleId === pendingModuleId)) {
        this.hooks.clearPendingPluginCatalogId()
        if (this.hooks.searchCategory() === 'module:' + pendingModuleId || this.hooks.categoryModuleId() === pendingModuleId) {
          this.hooks.loadCategoryObjects('module:' + pendingModuleId, pendingModuleId)
        }
      }
    })
  }

  // 目录健康：跨域共用字段经 hooks 回注宿主 / 他 store。
  loadCatalogHealth(): void {
    this.port.requestWhenReady('getCatalogHealth', '', (r: StellariumBridgeResponse) => {
      const health = r as CatalogHealthResponse
      this.hooks.setCatalogHealthLoaded(true)
      this.hooks.setCatalogManifestPresent(health.manifestPresent === true)
      this.hooks.setSatelliteCatalogHealth(health.satellites ?? {})
      this.store.starCatalogHealth = health.stars ?? {}
    })
  }
}
