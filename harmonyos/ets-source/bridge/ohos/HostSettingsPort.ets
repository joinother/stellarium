import { common } from '@kit.AbilityKit'
import preferences from '@ohos.data.preferences'
import hilog from '@ohos.hilog'
import { SettingsPersistencePort, UI_SETTINGS_STORE, UI_SETTINGS_KEY } from '../../state/SettingsRepository'

export class HostSettingsPort implements SettingsPersistencePort {
  private contextFactory: (() => common.UIAbilityContext) | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) {
      throw new Error('HostSettingsPort not configured')
    }
    return factory()
  }

  async read(): Promise<string | null> {
    try {
      const store = await preferences.getPreferences(this.context(), UI_SETTINGS_STORE)
      const value = await store.get(UI_SETTINGS_KEY, '')
      return typeof value === 'string' && value.length > 0 ? value : null
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[settings] read failed')
      return null
    }
  }

  async write(json: string): Promise<boolean> {
    try {
      const store = await preferences.getPreferences(this.context(), UI_SETTINGS_STORE)
      await store.put(UI_SETTINGS_KEY, json)
      await store.flush()
      return true
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[settings] write failed')
      return false
    }
  }

  async clear(): Promise<boolean> {
    try {
      const store = await preferences.getPreferences(this.context(), UI_SETTINGS_STORE)
      await store.delete(UI_SETTINGS_KEY)
      await store.flush()
      return true
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[settings] clear failed')
      return false
    }
  }
}
