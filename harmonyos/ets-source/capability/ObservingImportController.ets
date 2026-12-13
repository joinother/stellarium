// 观测记录导入编排：文件/分享图选择、导入策略、共享码导入与旧 Preferences 迁移。
// 平台选择器经 ObservingImportPort；记录命令经 ObservingPlannerController；
// 对话框与 tab 切换经 ObservingImportHostHooks 注入，控制器不 import ArkUI/NAPI。

import { ObservingImportPort } from '../bridge/ObservingImportPort'
import { ObservingPlannerController } from './ObservingPlannerController'
import {
  ObservationImportResponse,
  ObservationMigrationResponse
} from '../common/types/StellariumTypes'
import { I18n } from './I18n'

export interface ObservingImportHostHooks {
  flashHint(text: string): void
  // 文件/分享图读取成功后询问合并策略；宿主弹窗后回调 applyImport。
  showImportStrategy(content: string): void
  // App Linking/分享码导入：询问导入为记录还是计划；宿主回调 applySharedImport。
  showSharedImportMode(document: string): void
  selectObservingTab(tab: string): void
  onLegacyMigrated?(response: ObservationMigrationResponse): void
}

export class ObservingImportController {
  private port: ObservingImportPort | null = null
  private planner: ObservingPlannerController | null = null
  private hooks: ObservingImportHostHooks | null = null

  attach(port: ObservingImportPort, planner: ObservingPlannerController,
    hooks: ObservingImportHostHooks): void {
    this.port = port
    this.planner = planner
    this.hooks = hooks
  }

  importFile(): void {
    const port = this.port
    const hooks = this.hooks
    if (port === null || hooks === null) return
    port.pickJsonFile().then((result) => {
      if (result.cancelled || result.path.length === 0) return
      try {
        const text = port.readTextFile(result.path, 2097152, 'observation records')
        hooks.showImportStrategy(text)
      } catch (error) {
        hooks.flashHint(I18n.t('obs_record_save_failed'))
      }
    }).catch(() => { hooks.flashHint(I18n.t('obs_record_save_failed')) })
  }

  importImage(): void {
    const port = this.port
    const hooks = this.hooks
    if (port === null || hooks === null) return
    port.pickPngText('stellarium-observing').then((result) => {
      if (result.status === 'cancelled') return
      if (result.status === 'missing') {
        hooks.flashHint(I18n.t('obs_records_import_image_missing'))
        return
      }
      if (result.status !== 'ok' || result.text.length === 0) {
        hooks.flashHint(I18n.t('obs_record_save_failed'))
        return
      }
      hooks.showImportStrategy(result.text)
    }).catch(() => { hooks.flashHint(I18n.t('obs_record_save_failed')) })
  }

  migrateLegacy(): void {
    const port = this.port
    const planner = this.planner
    const hooks = this.hooks
    if (port === null || planner === null || hooks === null) return
    port.readLegacyObservingJson().then((json: string) => {
      if (json.length === 0) return
      planner.migrateLegacy(json, (response: ObservationMigrationResponse | null): void => {
        if (response === null || response.migrated !== true) return
        if (hooks.onLegacyMigrated !== undefined) hooks.onLegacyMigrated(response)
        planner.loadEntries('')
      })
    }).catch(() => {})
  }

  applyImport(content: string, strategy: string): void {
    const planner = this.planner
    const hooks = this.hooks
    if (planner === null || hooks === null) return
    planner.importContent(content, 'logs', strategy,
      (response: ObservationImportResponse | null): void => {
        if (response === null) {
          hooks.flashHint(I18n.t('obs_record_save_failed'))
          return
        }
        hooks.flashHint(I18n.format('obs_records_import_done',
          [(response.importedEntries ?? 0).toString()]))
        planner.loadEntries('')
      })
  }

  applySharedImport(document: string, mode: string): void {
    const planner = this.planner
    const hooks = this.hooks
    if (planner === null || hooks === null) return
    planner.importContent(document, mode, 'append',
      (response: ObservationImportResponse | null): void => {
        if (response === null) {
          hooks.flashHint(I18n.t('obs_record_save_failed'))
          return
        }
        if (mode === 'plan') {
          hooks.selectObservingTab('plan')
          hooks.flashHint(I18n.format('obs_plan_import_done',
            [(response.planTargetsAdded ?? 0).toString()]))
          return
        }
        hooks.selectObservingTab('records')
        hooks.flashHint(I18n.format('obs_records_import_done',
          [(response.importedEntries ?? 0).toString()]))
      })
  }
}
