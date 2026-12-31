// 卫星（Satellites）行为控制器：负责分组切换、更新设置、来源增删、TLE 导入、
// 目录刷新、显示开关与卫星取景。
//
// `requestSatellitePasses` 归选中/详情管线，不在本类。
// 不 import NAPI/UI：桥经 CommandPort；状态整体写 SatelliteStore
//（SatellitesPanel 经 @ObjectLink 消费）；`publishSatellitePanelState`（写 AppStorage）与
// `selectSatelliteGroup` 的 180ms 分组过渡动画经 SatelliteHostHooks 回注。
import { I18n } from '../pages/I18n'
import { StellariumBridgeResponse } from '../pages/StellariumTypes'
import { SatelliteSourceInput } from '../pages/MainWindowModels'
import { CommandPort } from '../bridge/CommandPort'
import { SatelliteStore } from '../state/SatelliteStore'
import { isCustomSatelliteSource } from '../state/SatelliteSourceText'

export interface SatelliteUrlSafetyOutcome {
  allowed: boolean
  threat: string
  message?: string
}

export interface SatelliteHostHooks {
  // CLI 发布点（宿主 publishSatellitePanelState，写 AppStorage）。
  publishSatellitePanelState(error: string): void
  // 分组切换的 180ms EaseOut 过渡（宿主 getUIContext().animateTo，控制器不 import UI）。
  animateSatelliteGroupChange(action: () => void): void
  // 可选的华为 Device Security Kit 外部 URL 恶意检测钩子（离线/不支持时自动降级放行）。
  checkSourceUrlSafety?: (url: string) => Promise<SatelliteUrlSafetyOutcome>
  // 自定义来源标题：Preferences 读写留在宿主，控制器只维护 URL → 标题映射。
  persistSatelliteSourceTitles?: (json: string) => void
}

export class SatelliteController {
  private port: CommandPort
  private satelliteStore: SatelliteStore
  private hooks: SatelliteHostHooks

  constructor(port: CommandPort, satelliteStore: SatelliteStore, hooks: SatelliteHostHooks) {
    this.port = port
    this.satelliteStore = satelliteStore
    this.hooks = hooks
  }

  // —— 卫星倒计时（TIMER 语义：用户设置时长后由端侧每秒递减）——
  private countdownTimer: number = -1

  setCountdownTarget(target: string): void {
    this.satelliteStore.countdownTarget = target
    this.satelliteStore.countdownRunning = false
    this.stopCountdownTimer()
  }

  // 用户用 −/＋ 调整时长（分钟级，最少 1 分钟）
  adjustCountdown(deltaSeconds: number): void {
    const next = Math.max(60, Math.min(3600, this.satelliteStore.countdownTotalSeconds + deltaSeconds))
    this.satelliteStore.countdownTotalSeconds = next
    if (!this.satelliteStore.countdownRunning) {
      this.satelliteStore.countdownRemainingSeconds = next
    }
  }

  startCountdown(): void {
    this.satelliteStore.countdownRemainingSeconds = this.satelliteStore.countdownTotalSeconds
    this.satelliteStore.countdownRunning = true
    this.stopCountdownTimer()
    this.countdownTimer = setInterval(() => {
      if (!this.satelliteStore.countdownRunning) {
        this.stopCountdownTimer()
        return
      }
      const left = this.satelliteStore.countdownRemainingSeconds - 1
      this.satelliteStore.countdownRemainingSeconds = left > 0 ? left : 0
      if (left <= 0) {
        this.satelliteStore.countdownRunning = false
        this.stopCountdownTimer()
      }
    }, 1000)
  }

  stopCountdown(): void {
    this.satelliteStore.countdownRunning = false
    this.satelliteStore.countdownRemainingSeconds = this.satelliteStore.countdownTotalSeconds
    this.stopCountdownTimer()
  }

  private stopCountdownTimer(): void {
    if (this.countdownTimer !== -1) {
      clearInterval(this.countdownTimer)
      this.countdownTimer = -1
    }
  }

  // 把「还有多久」格式化成 mm:ss / h:mm:ss。
  countdownLabel(): string {
    const total = this.satelliteStore.countdownRemainingSeconds
    const h = Math.floor(total / 3600)
    const m = Math.floor((total % 3600) / 60)
    const sec = total % 60
    const mm = String(m).padStart(2, '0')
    const ss = String(sec).padStart(2, '0')
    return h > 0 ? h.toString() + ':' + mm + ':' + ss : mm + ':' + ss
  }

  // 校验分组 → 过渡动画切换 → 重载。
  selectSatelliteGroup(group: string): void {
    if (group.length > 0 && !this.satelliteStore.satGroups.includes(group)) {
      this.hooks.publishSatellitePanelState('unknown satellite group')
      return
    }
    if (this.satelliteStore.activeSatGroup === group) {
      this.hooks.publishSatellitePanelState('')
      return
    }
    this.hooks.animateSatelliteGroupChange(() => {
      this.satelliteStore.activeSatGroup = group
    })
    this.satelliteStore.loadSatellites()
  }

  // 单个更新设置写回 → 重载来源。
  setSatelliteUpdateSetting(key: string, value: boolean | number): void {
    if (key === 'updatesEnabled' && value === this.satelliteStore.satUpdateSettings.updatesEnabled) return
    if (key === 'mirrorAccelerationEnabled' && value === (this.satelliteStore.satUpdateSettings.mirrorAccelerationEnabled ?? true)) return
    const payload: Record<string, boolean | number> = {}
    payload[key] = value
    this.port.requestInteractive('setSatelliteUpdateSetting', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      if (r.ok !== true) this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
      this.satelliteStore.loadSatelliteSources()
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 把输入框 URL 追加为来源写回；编辑态下替换对应来源而非追加。
  // 自定义 http/https 来源会先经可选的 Device Security Kit 恶意网址检测（离线自动降级放行）。
  addSatelliteSource(): void {
    const url = this.satelliteStore.satSourceInput.trim()
    if (url.length === 0) { this.satelliteStore.satSourceStatus = I18n.t('sat_source_empty'); return }
    // 弹窗关闭会复位编辑态；先把目标索引、addNew 与标题固定下来，异步安全检测返回后仍写回原条目。
    const editIndex = this.satelliteStore.editingSatelliteSourceIndex
    const addNew = this.satelliteStore.satSourceAddNew
    const title = this.satelliteStore.satSourceTitleInput.trim()
    const previousUrl = editIndex >= 0 && editIndex < this.satelliteStore.satSources.length
      ? this.satelliteStore.satSources[editIndex].url : ''
    const checker = this.hooks.checkSourceUrlSafety
    if (checker !== undefined && /^https?:\/\//i.test(url)) {
      const isZh = I18n.getLanguage().startsWith('zh')
      this.satelliteStore.satSourceStatus = isZh ? '正在检测来源链接安全性…' : 'Checking source URL safety…'
      checker(url).then((outcome: SatelliteUrlSafetyOutcome) => {
        if (!outcome.allowed) {
          this.satelliteStore.satSourceStatus = outcome.message ?? (isZh
            ? '安全检测拦截：该链接存在风险，未添加到轨道来源。'
            : 'Blocked by Device Security: unsafe URL was not added.')
          return
        }
        this.commitSatelliteSource(url, editIndex, addNew, title, previousUrl)
      }).catch(() => {
        this.commitSatelliteSource(url, editIndex, addNew, title, previousUrl)
      })
      return
    }
    this.commitSatelliteSource(url, editIndex, addNew, title, previousUrl)
  }

  private commitSatelliteSource(url: string, editIndex: number, addNew: boolean,
    title: string, previousUrl: string): void {
    const sources: SatelliteSourceInput[] = []
    for (let sourceIndex = 0; sourceIndex < this.satelliteStore.satSources.length; sourceIndex++) {
      const source = this.satelliteStore.satSources[sourceIndex]
      sources.push({
        url: sourceIndex === editIndex ? url : source.url,
        addNew: sourceIndex === editIndex ? addNew : source.addNew
      })
    }
    if (editIndex < 0) sources.push({ url: url, addNew: addNew })
    this.port.requestInteractive('setSatelliteSources', JSON.stringify({ sources: sources }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.applyCustomSourceTitle(url, previousUrl, title)
        this.satelliteStore.satSourceInput = ''
        this.satelliteStore.satSourceTitleInput = ''
        this.satelliteStore.editingSatelliteSourceIndex = -1
        this.satelliteStore.satSourceStatus = I18n.t('sat_source_saved')
        this.satelliteStore.loadSatelliteSources()
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 自定义来源保存标题覆盖；内置 CelesTrak 与清空标题时删除旧覆盖。
  private applyCustomSourceTitle(url: string, previousUrl: string, title: string): void {
    if (previousUrl.length > 0 && previousUrl !== url) this.satelliteStore.setSatelliteSourceTitle(previousUrl, '')
    this.satelliteStore.setSatelliteSourceTitle(url, isCustomSatelliteSource(url) ? title : '')
    this.hooks.persistSatelliteSourceTitles?.(this.satelliteStore.satelliteSourceTitlesJson())
  }

  private removeSourceTitle(url: string): void {
    if (this.satelliteStore.satelliteSourceTitle(url).length === 0) return
    this.satelliteStore.setSatelliteSourceTitle(url, '')
    this.hooks.persistSatelliteSourceTitles?.(this.satelliteStore.satelliteSourceTitlesJson())
  }

  // 按索引剔除来源后写回，并清理自定义标题。
  deleteSatelliteSource(index: number): void {
    const deletedUrl = index >= 0 && index < this.satelliteStore.satSources.length
      ? this.satelliteStore.satSources[index].url : ''
    const sources: SatelliteSourceInput[] = []
    for (let sourceIndex = 0; sourceIndex < this.satelliteStore.satSources.length; sourceIndex++) {
      if (sourceIndex !== index) {
        const source = this.satelliteStore.satSources[sourceIndex]
        sources.push({ url: source.url, addNew: source.addNew })
      }
    }
    this.port.requestInteractive('setSatelliteSources', JSON.stringify({ sources: sources }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.removeSourceTitle(deletedUrl)
        this.satelliteStore.satSourceStatus = I18n.t('sat_source_deleted')
        this.satelliteStore.loadSatelliteSources()
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 打开新增来源的编辑态：清空输入，弹窗由面板负责显示。
  beginAddSatelliteSource(): void {
    this.satelliteStore.editingSatelliteSourceIndex = -1
    this.satelliteStore.satSourceInput = ''
    this.satelliteStore.satSourceTitleInput = ''
    this.satelliteStore.satSourceAddNew = false
  }

  // 进入编辑：把来源 URL 与自定义标题回填，弹窗由面板负责显示。
  editSatelliteSource(index: number): void {
    const source = this.satelliteStore.satSources[index]
    if (source === undefined) return
    this.satelliteStore.editingSatelliteSourceIndex = index
    this.satelliteStore.satSourceInput = source.url
    this.satelliteStore.satSourceTitleInput = this.satelliteStore.satelliteSourceTitle(source.url)
    this.satelliteStore.satSourceAddNew = source.addNew
  }

  // 取消编辑：清空输入与编辑索引；保留 addNew，避免异步提交读取到被重置的值。
  cancelSatelliteSourceEdit(): void {
    this.satelliteStore.editingSatelliteSourceIndex = -1
    this.satelliteStore.satSourceInput = ''
    this.satelliteStore.satSourceTitleInput = ''
  }

  // 开关单个来源的自动加入标志后写回。
  setSatelliteSourceEnabled(index: number, enabled: boolean): void {
    const sources: SatelliteSourceInput[] = []
    for (let sourceIndex = 0; sourceIndex < this.satelliteStore.satSources.length; sourceIndex++) {
      const source = this.satelliteStore.satSources[sourceIndex]
      sources.push({ url: source.url, addNew: sourceIndex === index ? enabled : source.addNew })
    }
    this.port.requestInteractive('setSatelliteSources', JSON.stringify({ sources: sources }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.satelliteStore.satSourceStatus = I18n.t(enabled ? 'sat_add_allowed' : 'sat_add_blocked')
        this.satelliteStore.loadSatelliteSources()
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 一键开/关全部来源（镜像分组一次到位，省得逐个点）。
  setAllSatelliteSourcesEnabled(enabled: boolean): void {
    const sources: SatelliteSourceInput[] = []
    for (let i = 0; i < this.satelliteStore.satSources.length; i++) {
      sources.push({ url: this.satelliteStore.satSources[i].url, addNew: enabled })
    }
    if (sources.length === 0) return
    this.port.requestInteractive('setSatelliteSources', JSON.stringify({ sources: sources }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.satelliteStore.satSourceStatus = I18n.t(enabled ? 'sat_add_allowed' : 'sat_add_blocked')
        this.satelliteStore.loadSatelliteSources()
        this.satelliteStore.loadSatellites(true, true)
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 恢复默认 TLE 来源（清空编辑态后重载）。
  restoreSatelliteSources(): void {
    this.port.requestInteractive('restoreSatelliteSources', '', (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.satelliteStore.editingSatelliteSourceIndex = -1
        this.satelliteStore.satSourceInput = ''
        this.satelliteStore.satSourceTitleInput = ''
        // 恢复默认来源会移除全部自定义条目，标题覆盖一并清空。
        this.satelliteStore.applySatelliteSourceTitlesJson('')
        this.hooks.persistSatelliteSourceTitles?.(this.satelliteStore.satelliteSourceTitlesJson())
        this.satelliteStore.satSourceStatus = I18n.t('sat_source_restore')
        this.satelliteStore.loadSatelliteSources()
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_source_invalid')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_source_invalid') })
  }

  // 导入本地 TLE：pathOverride 优先（文件选择器落盘后的沙箱路径），否则用输入框里的路径。
  importSatelliteTleFile(pathOverride: string = ''): void {
    const path = (pathOverride.length > 0 ? pathOverride : this.satelliteStore.satTleFileInput).trim()
    if (path.length === 0) { this.satelliteStore.satSourceStatus = I18n.t('sat_tle_path_empty'); return }
    this.port.requestInteractive('importSatelliteTle', JSON.stringify({ paths: [path] }), (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.satelliteStore.satTleFileInput = ''
        this.satelliteStore.satSourceStatus = I18n.t('sat_tle_imported')
        this.satelliteStore.loadSatellites(true, true)
        this.satelliteStore.notifyCatalogUpdated()
      } else this.satelliteStore.satSourceStatus = r.error ?? I18n.t('sat_tle_import_failed')
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_tle_import_failed') })
  }

  // 导入本地 CCSDS OEM（支持 KVN/XML/ZIP/GZ、多坐标系与多时间系自动换算），绑定并持久化至 user_oem.json。
  importSatelliteOemFile(path: string, noradIdOverride: string = ''): void {
    const cleanPath = path.trim()
    if (cleanPath.length === 0) { return }
    const targetNorad = (noradIdOverride.length > 0 ? noradIdOverride : this.satelliteStore.satOemNoradInput).trim()
    const isZh = I18n.getLanguage().toLowerCase().startsWith('zh')
    this.satelliteStore.satOemImporting = true
    this.satelliteStore.satOemStatus = isZh ? '正在解析并转换 OEM 星历…' : 'Parsing & converting OEM ephemeris…'
    const payload: Record<string, string> = { 'path': cleanPath }
    if (targetNorad.length > 0) { payload['noradId'] = targetNorad }
    this.port.requestInteractive('importSatelliteOem', JSON.stringify(payload), (r: StellariumBridgeResponse) => {
      this.satelliteStore.satOemImporting = false
      if (r.oemTracks !== undefined) { this.satelliteStore.satOemTracks = r.oemTracks }
      if (r.ok === true && r.oemImport !== undefined) {
        const info = r.oemImport
        const display = (info.nameI18n && info.nameI18n.length > 0) ? info.nameI18n : info.name
        const warnTail = (info.warnings && info.warnings.length > 0) ? (' · ' + info.warnings.join('；')) : ''
        this.satelliteStore.satOemStatus = isZh
          ? `已导入 ${display} (${info.noradId}) · ${info.originalFrame}/${info.originalTimeSystem} · ${info.points} 点/${info.segments} 段，有效至 ${info.validUntilUtc}${warnTail}`
          : `Imported ${display} (${info.noradId}) · ${info.originalFrame}/${info.originalTimeSystem} · ${info.points} pts/${info.segments} segs until ${info.validUntilUtc}${warnTail}`
        this.satelliteStore.satOemNoradInput = ''
        this.satelliteStore.loadSatellites(true, true)
        this.satelliteStore.notifyCatalogUpdated()
      } else {
        this.satelliteStore.satOemStatus = r.error ?? (isZh ? 'OEM 导入失败' : 'OEM import failed')
      }
    }, (failure: StellariumBridgeResponse) => {
      this.satelliteStore.satOemImporting = false
      this.satelliteStore.satOemStatus = failure.error ?? (isZh ? 'OEM 导入失败' : 'OEM import failed')
    })
  }

  // 移除用户手动导入的 OEM 星历（若有官方在线镜像自动回退，否则回退 SGP4/TLE）。
  removeSatelliteOem(noradId: string): void {
    const cleanId = noradId.trim()
    if (cleanId.length === 0) { return }
    const isZh = I18n.getLanguage().toLowerCase().startsWith('zh')
    this.port.requestInteractive('removeSatelliteOem', JSON.stringify({ 'noradId': cleanId }), (r: StellariumBridgeResponse) => {
      if (r.oemTracks !== undefined) { this.satelliteStore.satOemTracks = r.oemTracks }
      if (r.ok === true) {
        this.satelliteStore.satOemStatus = isZh
          ? `已移除 NORAD ${cleanId} 的自定义 OEM（已恢复官方轨道/TLE）`
          : `Removed custom OEM for NORAD ${cleanId}`
        this.satelliteStore.loadSatellites(true, true)
        this.satelliteStore.notifyCatalogUpdated()
      } else {
        this.satelliteStore.satOemStatus = r.error ?? (isZh ? '移除 OEM 失败' : 'Failed to remove OEM')
      }
    }, (failure: StellariumBridgeResponse) => {
      this.satelliteStore.satOemStatus = failure.error ?? (isZh ? '移除 OEM 失败' : 'Failed to remove OEM')
    })
  }

  // 刷新目录（离线构建回退提示）。
  refreshSatelliteCatalog(): void {
    this.port.requestInteractive('refreshSatelliteCatalog', '', (r: StellariumBridgeResponse) => {
      this.satelliteStore.satSourceStatus = r.ok === true ? I18n.t('sat_refresh_started') : (r.error ?? I18n.t('sat_refresh_offline'))
      this.satelliteStore.loadSatelliteSources()
    }, (failure: StellariumBridgeResponse) => { this.satelliteStore.satSourceStatus = failure.error ?? I18n.t('sat_refresh_offline') })
  }

  // 显示开关写回（同值短路 + mutationId 代际回滚）。
  // 冷启动后 store 字段尚未与引擎同步（satFlagsHydrated=false）时，同值短路
  // 不可信：默认 true 可能掩盖引擎里实际为 false，必须照常发送幂等命令。
  setSatelliteFlag(name: string, v: boolean): void {
    if (this.satelliteStore.satFlagsHydrated &&
      ((name === 'labels' && this.satelliteStore.satLabels === v) ||
        (name === 'orbitLines' && this.satelliteStore.satOrbitLines === v) ||
        (name === 'markerLayer' && this.satelliteStore.satMarkerLayer === v) ||
        (name === 'stationComplexes' && this.satelliteStore.satStationComplexes === v) ||
        (name === 'hints' && this.satelliteStore.satHints === v) ||
        (name === 'iconicMode' && this.satelliteStore.satIconicMode === v) ||
        (name === 'hideInvisible' && this.satelliteStore.satHideInvisible === v) ||
        (name === 'showDebris' && this.satelliteStore.satShowDebris === v))) return
    const mutationId = ++this.satelliteStore.satelliteFlagMutationId
    let previous: boolean | undefined
    if (name == 'labels') { previous = this.satelliteStore.satLabels; this.satelliteStore.satLabels = v }
    else if (name == 'orbitLines') { previous = this.satelliteStore.satOrbitLines; this.satelliteStore.satOrbitLines = v }
    else if (name == 'markerLayer') { previous = this.satelliteStore.satMarkerLayer; this.satelliteStore.satMarkerLayer = v }
    else if (name == 'stationComplexes') { previous = this.satelliteStore.satStationComplexes; this.satelliteStore.satStationComplexes = v }
    else if (name == 'hints') { previous = this.satelliteStore.satHints; this.satelliteStore.satHints = v }
    else if (name == 'iconicMode') { previous = this.satelliteStore.satIconicMode; this.satelliteStore.satIconicMode = v }
    else if (name == 'hideInvisible') { previous = this.satelliteStore.satHideInvisible; this.satelliteStore.satHideInvisible = v }
    else if (name == 'showDebris') { previous = this.satelliteStore.satShowDebris; this.satelliteStore.satShowDebris = v }
    this.port.requestWhenReady('setSatellitesFlag', name + ':' + (v ? '1' : '0'), () => {}, () => {
      if (mutationId !== this.satelliteStore.satelliteFlagMutationId || previous === undefined) return
      if (name == 'labels') this.satelliteStore.satLabels = previous
      else if (name == 'orbitLines') this.satelliteStore.satOrbitLines = previous
      else if (name == 'markerLayer') this.satelliteStore.satMarkerLayer = previous
      else if (name == 'stationComplexes') this.satelliteStore.satStationComplexes = previous
      else if (name == 'hints') this.satelliteStore.satHints = previous
      else if (name == 'iconicMode') this.satelliteStore.satIconicMode = previous
      else if (name == 'hideInvisible') this.satelliteStore.satHideInvisible = previous
      else if (name == 'showDebris') this.satelliteStore.satShowDebris = previous
    }, 0, 100, 15)
  }

  // 跳转后若视角过窄，拉远到 44° 以便同时看清卫星微标与展开轨道弧。
  frameSatellite(): void {
    this.port.requestWhenReady('getSessionState', '', (r: StellariumBridgeResponse) => {
      const fov = (r.fovDeg ?? 0)
      if (fov > 0 && fov < 30) {
        const target = 44
        this.port.requestWhenReady('zoomBy', (target / fov).toFixed(3) + '|0', () => {})
      }
    })
  }
}
