import { I18n } from '../../pages/I18n'
import { UI_RADIUS_CONTROL } from '../../common/ui/UiTokens'
import { Theme } from '@kit.ArkUI'
import { objectDetailFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// 天体详情主卡片的"操作"页。
//
// 读取视角锁定、朗读状态、是否已加入观测清单三个派生值，动作以回调触发；
// 交互与状态由宿主掌握，本组件不持有 store。
// `Column({ space: 8 })` 的间距与详情 Scroll 内层容器保持一致。

@Component
export struct ObjectDetailActionsTab {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @Prop viewLock: boolean
  @Prop speechStatus: string
  @Prop inObservingList: boolean
  @Prop cometTailBestDate: string = ''
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onCenter: () => void = () => {}
  onToggleLock: () => void = () => {}
  onToggleObserving: () => void = () => {}
  onRecordObserving: () => void = () => {}
  onRefresh: () => void = () => {}
  onReselect: () => void = () => {}
  onSpeak: () => void = () => {}
  onShareObject: () => void = () => {}
  onJumpToCometTail: () => void = () => {}

  onWillApplyTheme(theme: Theme) { this.c = slotsFromTheme(theme) }

  build() {
    Column({ space: 8 }) {
      Text('目标操作').fontSize(objectDetailFontSize(12, this.readableUi)).fontWeight(FontWeight.Medium).fontColor(this.c.textStrong).width('100%')
      Row({ space: 8 }) {
        Button(I18n.t('btn_center'))
          .fontSize(12).fontColor(this.c.textStrong).backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).height(36).layoutWeight(1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onCenter() })
        Button(this.viewLock ? I18n.t('btn_unlock_view') : I18n.t('btn_lock_view'))
          .fontSize(12).fontColor(this.c.textStrong)
          .backgroundColor(this.viewLock ? this.c.chipActiveBg : this.c.soft)
          .borderRadius(UI_RADIUS_CONTROL).height(36).layoutWeight(1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onToggleLock() })
      }.width('100%')
      if (this.cometTailBestDate.length > 0) {
        Button('前往最佳彗尾时机（' + this.cometTailBestDate + '）')
          .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.c.textStrong).backgroundColor(this.c.chipActiveBg)
          .borderRadius(UI_RADIUS_CONTROL).height(36).width('100%')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => { this.onJumpToCometTail() })
      }
      Row({ space: 8 }) {
        Button(this.inObservingList ? I18n.t('obs_plan_remove_target') : I18n.t('obs_detail_add_plan'))
          .fontSize(12).fontColor(this.c.textStrong).backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL).height(34).layoutWeight(1)
          .id('obj-add-plan')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onToggleObserving() })
        Button(I18n.t('obs_detail_record'))
          .fontSize(12).fontColor(this.c.onAccent).backgroundColor(this.c.accent)
          .borderRadius(UI_RADIUS_CONTROL).height(34).layoutWeight(1)
          .id('obj-record-observation')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onRecordObserving() })
      }.width('100%')
      Button(I18n.t('obj_share_link'))
        .fontSize(12).fontColor(this.c.accent).backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_CONTROL).height(34).width('100%')
        .id('obj-share-link')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.onShareObject() })
      Row({ space: 8 }) {
        Button(I18n.t('s0721'))
          .fontSize(12).fontColor(this.c.textStrong).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).height(34).layoutWeight(1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onRefresh() })
        Button(I18n.t('i0134'))
          .fontSize(12).fontColor(this.c.textStrong).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).height(34).layoutWeight(1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.onReselect() })
      }.width('100%')
      Button(I18n.t('s0760'))
        .fontSize(12).fontColor(this.c.textStrong).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL).height(34).width('100%')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.onSpeak() })
      if (this.speechStatus.length > 0) {
        Text(this.speechStatus).fontSize(11).fontColor(this.c.sub).lineHeight(16).width('100%').maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 10, right: 10, top: 8, bottom: 8 }).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CONTROL)
      }
    }
      .width('100%')
  }
}
