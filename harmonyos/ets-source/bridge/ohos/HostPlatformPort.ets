import { common } from '@kit.AbilityKit'
import { uniformTypeDescriptor as utd } from '@kit.ArkData'
import { systemShare } from '@kit.ShareKit'
import { fileUri } from '@kit.CoreFileKit'
import hilog from '@ohos.hilog'
import { PlatformPort } from '../PlatformPort'
import { writeClipboardText } from '../../qability/ClipboardService'

export class HostPlatformPort implements PlatformPort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private expandedFactory: (() => boolean) | null = null

  configure(contextFactory: () => common.UIAbilityContext, expandedFactory: () => boolean): void {
    this.contextFactory = contextFactory
    this.expandedFactory = expandedFactory
  }

  async writeClipboardText(text: string): Promise<boolean> {
    const result = await writeClipboardText(text)
    return result.ok
  }

  shareFile(
    path: string,
    utdType: string,
    title: string,
    description: string,
    anchorId: string,
    expanded: boolean,
    onDone: (ok: boolean) => void,
  ): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(false)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        const data = new systemShare.SharedData({
          utd: utdType,
          uri: fileUri.getUriFromPath(path),
          title: title,
          description: description
        })
        const controller = new systemShare.ShareController(data)
        if (expanded && anchorId.length > 0) {
          try {
            await controller.show(context, { anchor: anchorId })
            onDone(true)
            return
          } catch (anchorErr) {
            hilog.warn(0x0000, 'StellariumArkUI', 'Share anchor=%{public}s failed, retrying without anchor: %{public}s',
              anchorId, String(anchorErr))
          }
        }
        await controller.show(context, {})
        onDone(true)
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Share failed: %{public}s', String(error))
        onDone(false)
      }
    }
    void run()
  }

  speak(text: string): void {
    // 基础 SDK 无 @kit.CoreSpeechKit；此处保留槽位，暂不发声（朗读文本由 SpeechService 生成后显示）。
  }

  async openNightWindow(latitude: number, longitude: number, locationName: string): Promise<boolean> {
    const factory = this.contextFactory
    if (factory === null) return false
    try {
      const context = factory()
      await context.startAbility({
        bundleName: 'com.skyinstrument.nightwindow',
        abilityName: 'EntryAbility',
        parameters: {
          source: 'skyinstrument',
          latitude: Number.isFinite(latitude) ? latitude : 0,
          longitude: Number.isFinite(longitude) ? longitude : 0,
          locationName: locationName
        }
      })
      return true
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'openNightWindow failed (not installed or unavailable): %{public}s', String(error))
      return false
    }
  }
}
