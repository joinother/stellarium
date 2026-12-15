// HiPS / TOAST 巡天 + 多波段图层 + 进阶在线 HiPS 巡天控制器。
//
// 读取 HiPS 巡天开关与目录加载状态，管理内置 9 波段全电磁波谱及按需展开的「更多在线 HiPS 巡天（China-VO / 自定义 URL）」。
// 本类不 import NAPI/UI：桥调用走 CommandPort，UI 提示、联网门禁与巡天开关写回（LayerStore）经 SurveyHostHooks 回注。
import { I18n } from '../pages/I18n'
import { CommandPort } from '../bridge/CommandPort'
import { SurveyStore } from '../state/SurveyStore'
import {
  OnlineHipsCatalogState,
  SpectralDataset,
  SpectralState,
  SurveyStateResponse,
  StellariumBridgeResponse
} from '../common/types/StellariumTypes'

// 宿主 → 控制器回注：巡天开关回写 LayerStore、UI 提示、隐私联网门禁。
export interface SurveyHostHooks {
  applySurveyFlags(hipsEnabled: boolean, toastEnabled: boolean): void
  flashHint(text: ResourceStr): void
  isOnlineAllowed?: () => boolean
}

export class SurveyController {
  private store: SurveyStore
  private port: CommandPort
  private hooks: SurveyHostHooks
  private lastToastEnabled: boolean = false
  private refreshTimers: Array<number> = []
  private catalogTimers: Array<number> = []

  constructor(store: SurveyStore, port: CommandPort, hooks: SurveyHostHooks) {
    this.store = store
    this.port = port
    this.hooks = hooks
  }

  private clearRefreshTimers(): void {
    for (const timerId of this.refreshTimers) {
      clearTimeout(timerId)
    }
    this.refreshTimers = []
  }

  private clearCatalogTimers(): void {
    for (const timerId of this.catalogTimers) {
      clearTimeout(timerId)
    }
    this.catalogTimers = []
  }

  private scheduleStatusRefresh(): void {
    this.clearRefreshTimers()
    const t1: number = setTimeout(() => { this.loadSpectralDatasets() }, 900)
    const t2: number = setTimeout(() => { this.loadSpectralDatasets() }, 2800)
    this.refreshTimers.push(t1, t2)
  }

  private scheduleCatalogPoll(): void {
    this.clearCatalogTimers()
    const delays: Array<number> = [600, 1600, 3200, 6000]
    for (const ms of delays) {
      const id: number = setTimeout(() => {
        this.refreshHipsCatalog()
      }, ms)
      this.catalogTimers.push(id)
    }
  }

  private onlineAllowed(): boolean {
    if (this.hooks.isOnlineAllowed === undefined) return true
    return this.hooks.isOnlineAllowed()
  }

  private applyCatalogState(catalog: OnlineHipsCatalogState | undefined): void {
    if (catalog === undefined) return
    this.store.hipsCatalogLoading = catalog.loading === true
    this.store.hipsCatalogLoaded = catalog.loaded === true
    if (typeof catalog.source === 'string' && catalog.source.length > 0) {
      this.store.hipsCatalogSource = catalog.source
    }
    this.store.hipsCatalogError = catalog.error ?? ''
    this.store.hipsCatalogActiveUrl = catalog.activeUrl ?? ''
    this.store.hipsCatalogActiveTitle = catalog.activeTitle ?? ''
    this.store.hipsCatalogTotalCount = catalog.totalCount ?? 0
    this.store.hipsCatalogMatchedCount = catalog.matchedCount ?? 0
    this.store.hipsCatalogCustomCount = catalog.customCount ?? 0
    this.store.hipsCatalogItems = catalog.items ?? []
    if (!this.store.hipsCatalogLoading && this.store.hipsCatalogLoaded && this.store.hipsCatalogActiveUrl.length === 0) {
      this.clearCatalogTimers()
    }
  }

  private buildStateText(datasets: Array<SpectralDataset>, active: SpectralDataset | undefined): string {
    if (datasets.length === 0) return '多光谱目录暂不可用。'
    if (active !== undefined) {
      const nonVisibleNote = active.id !== 'dss2-color' ? '，已自动穿透大气与可见光星云贴图' : ''
      if (active.hdReady === true) {
        return '已开启「' + active.title + '」· 在线高清瓦片就绪' + nonVisibleNote + '。'
      }
      if (active.loading === true) {
        return active.offlineReady === true
          ? '已显示「' + active.title + '」内置全天视图' + nonVisibleNote + '，正在连接高清瓦片…'
          : '正在加载「' + active.title + '」可见天区瓦片…'
      }
      if (active.offlineReady === true) {
        return '已显示「' + active.title + '」内置全天视图' + nonVisibleNote + '（离线可用）。'
      }
      if ((active.error ?? '').length > 0) {
        return '数据源暂不可用：' + (active.error ?? '')
      }
      return '已开启「' + active.title + '」。'
    }
    return '内置 9 波段全天全景可离线秒切；联网放大时自动加载高清瓦片并持久化缓存。'
  }

  // 读取巡天状态，写回 store，并继续加载多波段数据集列表（零主动联网）。
  loadSurveyState(): void {
    this.port.requestInteractive('getSurveyState', '', (r: StellariumBridgeResponse) => {
      const state = r as SurveyStateResponse
      if (r.ok !== true) {
        this.store.surveyStateText = I18n.t('plugin_status_unavailable')
        return
      }
      this.lastToastEnabled = state.toastEnabled === true
      this.hooks.applySurveyFlags(state.hipsEnabled === true, this.lastToastEnabled)
      this.store.surveyStateText = state.hipsLoading === true ? I18n.t('c_loading') :
        ((state.hipsVisibleCount ?? 0) > 0 ? I18n.t('survey_selected') + ': ' + (state.hipsVisibleCount ?? 0).toString() : I18n.t('survey_no_selection'))
      this.loadSpectralDatasets()
      this.refreshHipsCatalog()
    })
  }

  // 列出多波段数据集及其加载状态。
  loadSpectralDatasets(): void {
    this.port.requestInteractive('getSpectralDatasets', '', (r: StellariumBridgeResponse) => {
      const datasets = r.datasets
      this.store.spectralDatasets = datasets ?? []
      const active = this.store.spectralDatasets.find((dataset: SpectralDataset): boolean => dataset.enabled === true)
      this.store.spectralActiveId = active?.id ?? ''
      this.store.spectralStateText = this.buildStateText(this.store.spectralDatasets, active)
    })
  }

  // 用户主动打开或再次点按关闭一个多波段 HiPS 图层。
  setSpectralDataset(id: string): void {
    if (this.store.spectralActiveId === id) {
      this.closeSpectralView()
      return
    }
    this.store.spectralStateText = '正在切换多光谱图层…'
    this.port.requestInteractive('setSpectralView', JSON.stringify({ id: id, enabled: true }), (r: StellariumBridgeResponse) => {
      if (r.ok !== true) {
        this.store.spectralStateText = r.error ?? '多光谱图层加载失败。'
        return
      }
      const state = r.spectral as SpectralState | undefined
      this.store.spectralActiveId = state?.datasetId ?? id
      this.store.hipsCatalogActiveUrl = ''
      this.store.hipsCatalogActiveTitle = ''
      this.lastToastEnabled = false
      this.hooks.applySurveyFlags(true, false)
      this.store.surveyStateText = I18n.t('survey_selected') + ': 1'
      if (state?.hdReady === true) {
        this.store.spectralStateText = '多光谱图层已打开（高清瓦片就绪）。'
      } else if (state?.offlineReady === true) {
        this.store.spectralStateText = state?.loading === true
          ? '已显示内置全天视图，正在连接高清巡天瓦片…'
          : '已显示内置全天视图（离线可用）。'
      } else {
        this.store.spectralStateText = state?.loading === true ? '正在加载可见天区瓦片…' : '多光谱图层已打开。'
      }
      this.loadSpectralDatasets()
      this.refreshHipsCatalog()
      if (state?.loading === true || state?.hdReady !== true) {
        this.scheduleStatusRefresh()
      }
    })
  }

  // 关闭多波段图层（保留缓存）。
  closeSpectralView(): void {
    this.clearRefreshTimers()
    this.port.requestInteractive('closeSpectralView', '', (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.store.spectralActiveId = ''
        this.hooks.applySurveyFlags(this.store.hipsCatalogActiveUrl.length > 0, this.lastToastEnabled)
        this.store.surveyStateText = this.store.hipsCatalogActiveUrl.length > 0
          ? I18n.t('survey_selected') + ': 1'
          : I18n.t('survey_no_selection')
        this.store.spectralStateText = '多光谱图层已关闭，缓存保留。'
        this.loadSpectralDatasets()
      } else {
        this.store.spectralStateText = r.error ?? '关闭多光谱图层失败。'
      }
    })
  }

  // —— 进阶：更多在线 HiPS 巡天（China-VO / 自定义 URL，默认收起、按需联网）——
  toggleHipsCatalogExpanded(): void {
    const next = !this.store.hipsCatalogExpanded
    this.store.hipsCatalogExpanded = next
    if (!next) return
    this.refreshHipsCatalog()
    if (!this.store.hipsCatalogLoaded && !this.store.hipsCatalogLoading && this.onlineAllowed()) {
      this.loadHipsCatalog(this.store.hipsCatalogSource, false)
    }
  }

  refreshHipsCatalog(): void {
    const payload = JSON.stringify({ query: this.store.hipsCatalogQuery, limit: 40 })
    this.port.requestInteractive('getHipsCatalog', payload, (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.applyCatalogState(r.catalog)
      }
    })
  }

  loadHipsCatalog(source: string = 'china-vo', force: boolean = false): void {
    if (!this.onlineAllowed()) {
      this.store.hipsCatalogError = '请先同意隐私与联网授权后再拉取在线 HiPS 目录'
      this.hooks.flashHint('当前处于离线或未授权联网状态')
      return
    }
    this.store.hipsCatalogSource = source
    this.store.hipsCatalogLoading = true
    this.store.hipsCatalogError = ''
    this.port.requestInteractive('loadHipsCatalog', JSON.stringify({ source: source, force: force }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.applyCatalogState(r.catalog)
        this.scheduleCatalogPoll()
      } else {
        this.store.hipsCatalogLoading = false
        this.store.hipsCatalogError = r.error ?? '拉取在线巡天目录失败'
      }
    })
  }

  searchHipsCatalog(query: string): void {
    this.store.hipsCatalogQuery = query
    this.refreshHipsCatalog()
  }

  selectOnlineHipsSurvey(url: string): void {
    const turningOff = this.store.hipsCatalogActiveUrl === url
    if (!turningOff && !this.onlineAllowed()) {
      this.hooks.flashHint('当前未授权联网，无法加载在线 HiPS 巡天')
      return
    }
    this.port.requestInteractive('setHipsSurvey', JSON.stringify({ url: url, enabled: !turningOff }), (r: StellariumBridgeResponse) => {
      if (r.ok !== true) {
        this.hooks.flashHint(r.error ?? '切换在线 HiPS 巡天失败')
        return
      }
      this.applyCatalogState(r.catalog)
      if (!turningOff) {
        this.store.spectralActiveId = ''
        this.lastToastEnabled = false
        this.hooks.applySurveyFlags(true, false)
        this.store.surveyStateText = I18n.t('survey_selected') + ': 1'
        this.hooks.flashHint('已开启在线 HiPS：' + (this.store.hipsCatalogActiveTitle.length > 0 ? this.store.hipsCatalogActiveTitle : url))
        this.scheduleCatalogPoll()
      } else {
        this.hooks.applySurveyFlags(this.store.spectralActiveId.length > 0, this.lastToastEnabled)
        this.store.surveyStateText = this.store.spectralActiveId.length > 0
          ? I18n.t('survey_selected') + ': 1'
          : I18n.t('survey_no_selection')
        this.hooks.flashHint('已关闭在线 HiPS 巡天')
      }
      this.loadSpectralDatasets()
    })
  }

  addCustomHipsSource(url: string, title: string = ''): void {
    const trimmed = url.trim()
    if (trimmed.length === 0) {
      this.hooks.flashHint('请输入 http:// 或 https:// 开头的 HiPS 链接')
      return
    }
    if (!this.onlineAllowed()) {
      this.hooks.flashHint('请先同意联网授权后再添加在线 HiPS 源')
      return
    }
    this.port.requestInteractive('manageCustomHipsSource', JSON.stringify({
      action: 'add',
      url: trimmed,
      title: title.trim(),
      activate: true
    }), (r: StellariumBridgeResponse) => {
      if (r.ok !== true) {
        this.hooks.flashHint(r.error ?? '自定义 HiPS 地址无效')
        return
      }
      this.applyCatalogState(r.catalog)
      this.store.spectralActiveId = ''
      this.lastToastEnabled = false
      this.hooks.applySurveyFlags(true, false)
      this.store.surveyStateText = I18n.t('survey_selected') + ': 1'
      this.hooks.flashHint('已添加并开启自定义 HiPS 巡天')
      this.loadSpectralDatasets()
      this.scheduleCatalogPoll()
    })
  }

  removeCustomHipsSource(url: string): void {
    this.port.requestInteractive('manageCustomHipsSource', JSON.stringify({
      action: 'remove',
      url: url
    }), (r: StellariumBridgeResponse) => {
      if (r.ok !== true) {
        this.hooks.flashHint(r.error ?? '删除自定义源失败')
        return
      }
      this.applyCatalogState(r.catalog)
      if (this.store.hipsCatalogActiveUrl.length === 0 && this.store.spectralActiveId.length === 0) {
        this.hooks.applySurveyFlags(false, this.lastToastEnabled)
        this.store.surveyStateText = I18n.t('survey_no_selection')
      }
      this.hooks.flashHint('已删除自定义 HiPS 源')
    })
  }
}
