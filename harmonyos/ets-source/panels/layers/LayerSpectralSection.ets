import { Theme } from '@kit.ArkUI'
import { panelFontSize } from '../../common/ui/UiTypography'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { I18n } from '../../pages/I18n'
import { UI_RADIUS_CONTROL, UI_RADIUS_TAG } from '../../common/ui/UiTokens'
import { SurveyStore } from '../../state/SurveyStore'
import { OnlineHipsSurveyItem, SpectralDataset } from '../../common/types/StellariumTypes'
import { BridgeClient } from '../../bridge/BridgeClient'

// 「巡天」标签页内的多波段图层区块：巡天状态文案 + 刷新、全电磁波谱数据集列表（点击切换/关闭）、
// 状态文案与关闭。宿主持有 SurveyStore 与三个动作回调。
@Component
export struct LayerSpectralSection {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @ObjectLink surveyStore: SurveyStore
  @Prop @Watch('onHipsEnabledChanged') hipsEnabled: boolean = false
  @StorageLink('stellariumSpectralLensActive') spectralLensActive: boolean = false
  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private customUrlInput: string = ''
  @State private customTitleInput: string = ''
  @State private customFormOpen: boolean = false
  onRefreshSurvey: () => void = () => {}
  onSelectSpectral: (id: string) => void = () => {}
  onCloseSpectral: () => void = () => {}
  onToggleHipsCatalog: () => void = () => {}
  onLoadHipsCatalog: (source: string, force: boolean) => void = () => {}
  onSearchHipsCatalog: (query: string) => void = () => {}
  onSelectOnlineHips: (url: string) => void = () => {}
  onAddCustomHips: (url: string, title: string) => void = () => {}
  onRemoveCustomHips: (url: string) => void = () => {}

  onWillApplyTheme(theme: Theme) { this.c = slotsFromTheme(theme) }

  private onHipsEnabledChanged(): void {
    // 顶部预设切换、快捷键或 TOAST 互斥关闭 HiPS 开关时，自动同步下方多波段选中态。
    this.onRefreshSurvey()
  }

  private bandColor(id: string): string {
    if (this.c.isNight) return '#C44536'
    if (id === 'dss2-color') return '#8AB4F8'
    if (id === 'finkbeiner-ha') return '#F26B6B'
    if (id === '2mass-color') return '#F5A65B'
    if (id === 'allwise-color') return '#E08050'
    if (id === 'planck-lfi') return '#4CC3D9'
    if (id === 'haslam-radio') return '#7E9CE6'
    if (id === 'galex-nuv') return '#9B7CF7'
    if (id === 'rass-xray') return '#4FD18B'
    if (id === 'fermi-gamma') return '#F2C94C'
    return '#8AB4F8'
  }

  private statusLabel(dataset: SpectralDataset): string {
    const active = this.surveyStore.spectralActiveId === dataset.id
    if (active) {
      if (dataset.networkPolicy === 'offline-4k-complete') return '4K 全景'
      if (dataset.hdReady === true) return '4K·高清'
      if (dataset.loading === true) return dataset.offlineReady === true ? '4K·连高清' : '加载中'
      return dataset.offlineReady === true ? '4K 离线' : '已显示'
    }
    if (dataset.loading === true) return '加载中'
    return '打开'
  }

  build() {
    Column({ space: 0 }) {
      Row() {
        Text(I18n.t('i0215')).fontSize(11).fontColor(this.c.sub).layoutWeight(1)
        Button('刷新').fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).height(this.readableUi ? 34 : 28).padding({ left: 10, right: 10 })
          .onClick(() => { this.onRefreshSurvey() })
      }.width('100%').margin({ top: 10 })
      Text(I18n.t('survey_usage')).fontSize(panelFontSize(12, this.readableUi)).fontColor(this.c.sub).width('100%').maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 6 })
      Text(this.surveyStore.surveyStateText).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).width('100%').margin({ top: 6 })
      Row({ space: 8 }) {
        Image($r('app.media.ic_spectral_lens'))
          .width(18)
          .height(18)
          .objectFit(ImageFit.Contain)
          .supportSvg2(true)
        Column({ space: 1 }) {
          Text('多光谱透视镜')
            .fontSize(panelFontSize(12, this.readableUi))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.spectralLensActive ? this.c.accent : this.c.text)
          Text('可拖动圆镜 · 转动转柄切换 9 波段 · 1×/2×')
            .fontSize(panelFontSize(10, this.readableUi))
            .fontColor(this.c.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text(this.spectralLensActive ? '关闭' : '开启')
          .fontSize(panelFontSize(10, this.readableUi))
          .fontColor(this.spectralLensActive ? this.c.accent : this.c.text)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.spectralLensActive ? this.c.softStrong : this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 10, right: 8, top: 8, bottom: 8 })
      .margin({ top: 8 })
      .backgroundColor(this.spectralLensActive ? this.c.accentSoft : this.c.soft)
      .border({ width: 1, color: this.spectralLensActive ? this.c.chipActiveBorder : this.c.border })
      .borderRadius(UI_RADIUS_CONTROL)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
      .onClick(() => {
        const next = !this.spectralLensActive
        AppStorage.setOrCreate('stellariumSpectralLensActive', next)
        if (!next) {
          BridgeClient.send('setSpectralLens', '0')
        } else {
          if (this.surveyStore.spectralActiveId.length > 0) {
            AppStorage.setOrCreate('stellariumSpectralLensBand', this.surveyStore.spectralActiveId)
          }
          AppStorage.setOrCreate('stellariumRequestBack', Date.now())
        }
      })
      Column({ space: 6 }) {
        ForEach(this.surveyStore.spectralDatasets, (dataset: SpectralDataset) => {
          Row({ space: 8 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.bandColor(dataset.id))
            Column({ space: 2 }) {
              Row({ space: 6 }) {
                Text(dataset.title)
                  .fontSize(panelFontSize(12, this.readableUi))
                  .fontWeight(this.surveyStore.spectralActiveId === dataset.id ? FontWeight.Medium : FontWeight.Regular)
                  .fontColor(this.surveyStore.spectralActiveId === dataset.id ? this.c.accent : this.c.text)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(dataset.band)
                  .fontSize(10)
                  .fontColor(this.c.sub)
                  .backgroundColor(this.c.bg)
                  .borderRadius(UI_RADIUS_TAG)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              }.alignItems(VerticalAlign.Center)
              Text(dataset.coverage.length > 0 ? dataset.coverage : dataset.source)
                .fontSize(panelFontSize(10, this.readableUi))
                .fontColor(this.c.sub)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Text(this.statusLabel(dataset))
              .fontSize(panelFontSize(10, this.readableUi))
              .fontColor(this.surveyStore.spectralActiveId === dataset.id ? this.c.accent : this.c.text)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .backgroundColor(this.surveyStore.spectralActiveId === dataset.id ? this.c.softStrong : this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 10, right: 8, top: 7, bottom: 7 })
          .backgroundColor(this.surveyStore.spectralActiveId === dataset.id ? this.c.accentSoft : this.c.soft)
          .border({ width: 1, color: this.surveyStore.spectralActiveId === dataset.id ? this.c.chipActiveBorder : this.c.border })
          .borderRadius(UI_RADIUS_CONTROL)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
          .onClick(() => {
            if (this.spectralLensActive) {
              AppStorage.setOrCreate('stellariumSpectralLensActive', false)
            }
            this.onSelectSpectral(dataset.id)
          })
        }, (dataset: SpectralDataset) => dataset.id + '|' + (this.surveyStore.spectralActiveId === dataset.id ? '1' : '0') + '|' + (dataset.hdReady === true ? 'h' : '0') + '|' + (dataset.loading === true ? 'l' : '0'))
      }.width('100%').margin({ top: 8 })
      Text(this.surveyStore.spectralStateText).fontSize(panelFontSize(10, this.readableUi)).fontColor(this.c.sub).width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 8 })
      Text(I18n.t('survey_alignment_hint')).fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.sub).width('100%').maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 4 })
      if (this.surveyStore.spectralActiveId.length > 0) {
        Button('关闭多波段图层').fontSize(panelFontSize(11, this.readableUi)).fontColor(this.c.text).backgroundColor(this.c.bg)
          .borderRadius(UI_RADIUS_CONTROL).height(this.readableUi ? 34 : 30).padding({ left: 12, right: 12 }).margin({ top: 8 })
          .onClick(() => { this.onCloseSpectral() })
      }

      // ── 进阶：更多在线 HiPS 巡天（China-VO 国内快节点 + 国际源 + 自定义 URL，默认收起、按需联网）──
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text('更多在线 HiPS 巡天')
                .fontSize(panelFontSize(12, this.readableUi))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surveyStore.hipsCatalogActiveUrl.length > 0 ? this.c.accent : this.c.text)
              if (this.surveyStore.hipsCatalogActiveUrl.length > 0) {
                Text('已开启')
                  .fontSize(9.5)
                  .fontColor(this.c.accent)
                  .backgroundColor(this.c.accentSoft)
                  .borderRadius(UI_RADIUS_TAG)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              } else if (this.surveyStore.hipsCatalogTotalCount > 0) {
                Text(this.surveyStore.hipsCatalogTotalCount.toString() + ' 项')
                  .fontSize(9.5)
                  .fontColor(this.c.sub)
                  .backgroundColor(this.c.bg)
                  .borderRadius(UI_RADIUS_TAG)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              }
            }
            Text(this.surveyStore.hipsCatalogActiveTitle.length > 0
              ? '当前：' + this.surveyStore.hipsCatalogActiveTitle
              : 'China-VO 国内源（SDSS9 / BASS / Gaia / 射电）与自定义 URL')
              .fontSize(panelFontSize(10, this.readableUi))
              .fontColor(this.c.sub)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          Text(this.surveyStore.hipsCatalogExpanded ? '收起 ▴' : '展开 ▾')
            .fontSize(10.5)
            .fontColor(this.c.accent)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(UI_RADIUS_CONTROL)
            .backgroundColor(this.c.bg)
        }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .onClick(() => { this.onToggleHipsCatalog() })

        if (this.surveyStore.hipsCatalogExpanded) {
          Row({ space: 6 }) {
            Text('China-VO（国内快）')
              .fontSize(10.5)
              .fontColor(this.surveyStore.hipsCatalogSource === 'china-vo' ? this.c.onAccent : this.c.text)
              .backgroundColor(this.surveyStore.hipsCatalogSource === 'china-vo' ? this.c.accent : this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .onClick(() => { this.onLoadHipsCatalog('china-vo', false) })
            Text('全部国际源')
              .fontSize(10.5)
              .fontColor(this.surveyStore.hipsCatalogSource === 'all' ? this.c.onAccent : this.c.text)
              .backgroundColor(this.surveyStore.hipsCatalogSource === 'all' ? this.c.accent : this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .onClick(() => { this.onLoadHipsCatalog('all', false) })
            Blank()
            Text(this.surveyStore.hipsCatalogLoading ? '拉取中…' : '刷新')
              .fontSize(10.5)
              .fontColor(this.c.sub)
              .backgroundColor(this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .onClick(() => {
                if (!this.surveyStore.hipsCatalogLoading) {
                  this.onLoadHipsCatalog(this.surveyStore.hipsCatalogSource, true)
                }
              })
          }
            .width('100%')
            .alignItems(VerticalAlign.Center)

          Row({ space: 6 }) {
            TextInput({
              text: this.surveyStore.hipsCatalogQuery,
              placeholder: '筛选 SDSS / BASS / Gaia / 射电 / 红外…'
            })
              .fontSize(11.5)
              .fontColor(this.c.text)
              .placeholderColor(this.c.tertiary)
              .backgroundColor(this.c.bg)
              .borderRadius(UI_RADIUS_CONTROL)
              .height(32)
              .layoutWeight(1)
              .onChange((val: string) => { this.onSearchHipsCatalog(val) })
            Text(this.customFormOpen ? '取消' : '+ 自定义源')
              .fontSize(10.5)
              .fontColor(this.c.accent)
              .backgroundColor(this.c.accentSoft)
              .borderRadius(UI_RADIUS_CONTROL)
              .padding({ left: 8, right: 8, top: 7, bottom: 7 })
              .onClick(() => { this.customFormOpen = !this.customFormOpen })
          }
            .width('100%')
            .alignItems(VerticalAlign.Center)

          if (this.customFormOpen) {
            Column({ space: 6 }) {
              TextInput({
                text: this.customUrlInput,
                placeholder: '粘贴 HiPS 目录地址（https://...）'
              })
                .fontSize(11)
                .fontColor(this.c.text)
                .placeholderColor(this.c.tertiary)
                .backgroundColor(this.c.bg)
                .borderRadius(UI_RADIUS_CONTROL)
                .height(32)
                .width('100%')
                .onChange((val: string) => { this.customUrlInput = val })
              Row({ space: 6 }) {
                TextInput({
                  text: this.customTitleInput,
                  placeholder: '可选自定义名称（留空自动识别）'
                })
                  .fontSize(11)
                  .fontColor(this.c.text)
                  .placeholderColor(this.c.tertiary)
                  .backgroundColor(this.c.bg)
                  .borderRadius(UI_RADIUS_CONTROL)
                  .height(30)
                  .layoutWeight(1)
                  .onChange((val: string) => { this.customTitleInput = val })
                Button('添加并启用')
                  .fontSize(10.5)
                  .fontColor(this.c.onAccent)
                  .backgroundColor(this.c.accent)
                  .borderRadius(UI_RADIUS_CONTROL)
                  .height(30)
                  .padding({ left: 10, right: 10 })
                  .onClick(() => {
                    this.onAddCustomHips(this.customUrlInput, this.customTitleInput)
                    this.customUrlInput = ''
                    this.customTitleInput = ''
                    this.customFormOpen = false
                  })
              }
                .width('100%')
            }
              .width('100%')
              .padding(8)
              .borderRadius(UI_RADIUS_CONTROL)
              .backgroundColor(this.c.input)
              .border({ width: 0.5, color: this.c.border })
          }

          if (this.surveyStore.hipsCatalogError.length > 0) {
            Text('提示：' + this.surveyStore.hipsCatalogError)
              .fontSize(10)
              .fontColor('#FF7A59')
              .width('100%')
          }

          if (this.surveyStore.hipsCatalogActiveUrl.length > 0) {
            Row({ space: 6 }) {
              Text('已开启：' + (this.surveyStore.hipsCatalogActiveTitle.length > 0
                ? this.surveyStore.hipsCatalogActiveTitle
                : this.surveyStore.hipsCatalogActiveUrl))
                .fontSize(10.5)
                .fontColor(this.c.accent)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('关闭')
                .fontSize(10.5)
                .fontColor(this.c.text)
                .backgroundColor(this.c.bg)
                .borderRadius(UI_RADIUS_CONTROL)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => { this.onSelectOnlineHips(this.surveyStore.hipsCatalogActiveUrl) })
            }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .borderRadius(UI_RADIUS_CONTROL)
              .backgroundColor(this.c.accentSoft)
          }

          if (this.surveyStore.hipsCatalogItems.length === 0) {
            Text(this.surveyStore.hipsCatalogLoading
              ? '正在连接巡天目录节点…'
              : (this.surveyStore.hipsCatalogQuery.length > 0 ? '未匹配到相关巡天源' : '点击上方「China-VO」拉取在线目录，或添加自定义 HiPS 链接'))
              .fontSize(10.5)
              .fontColor(this.c.sub)
              .width('100%')
              .padding({ top: 4, bottom: 4 })
          } else {
            Column({ space: 5 }) {
              ForEach(this.surveyStore.hipsCatalogItems, (item: OnlineHipsSurveyItem) => {
                Row({ space: 6 }) {
                  Column({ space: 2 }) {
                    Row({ space: 5 }) {
                      Text(item.title)
                        .fontSize(panelFontSize(11.5, this.readableUi))
                        .fontWeight(item.visible === true ? FontWeight.Medium : FontWeight.Regular)
                        .fontColor(item.visible === true ? this.c.accent : this.c.text)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      if (item.custom === true) {
                        Text('自定义')
                          .fontSize(9)
                          .fontColor(this.c.accent)
                          .backgroundColor(this.c.accentSoft)
                          .borderRadius(UI_RADIUS_TAG)
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      }
                    }
                      .width('100%')
                    Text((item.subtitle ?? '').length > 0 ? (item.subtitle ?? '') : (item.sourceHost ?? item.url))
                      .fontSize(9.5)
                      .fontColor(this.c.sub)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                  if (item.custom === true) {
                    Text('删')
                      .fontSize(10)
                      .fontColor(this.c.sub)
                      .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                      .borderRadius(UI_RADIUS_CONTROL)
                      .backgroundColor(this.c.bg)
                      .onClick(() => { this.onRemoveCustomHips(item.url) })
                  }
                  Text(item.visible === true
                    ? (item.loading === true ? '加载中' : (item.ready === true ? '已显示' : '已开启'))
                    : '打开')
                    .fontSize(10)
                    .fontColor(item.visible === true ? this.c.accent : this.c.text)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .backgroundColor(item.visible === true ? this.c.softStrong : this.c.bg)
                    .borderRadius(UI_RADIUS_CONTROL)
                }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 9, right: 8, top: 6, bottom: 6 })
                  .borderRadius(UI_RADIUS_CONTROL)
                  .backgroundColor(item.visible === true ? this.c.accentSoft : this.c.bg)
                  .border({ width: item.visible === true ? 1 : 0.5, color: item.visible === true ? this.c.chipActiveBorder : this.c.border })
                  .onClick(() => { this.onSelectOnlineHips(item.url) })
              }, (item: OnlineHipsSurveyItem) => item.url + '|' + (item.visible === true ? '1' : '0') + '|' + (item.loading === true ? 'l' : '0') + '|' + (item.ready === true ? 'r' : '0'))
            }
              .width('100%')
          }
        }
      }
        .width('100%')
        .padding(10)
        .margin({ top: 10 })
        .borderRadius(UI_RADIUS_CONTROL)
        .backgroundColor(this.c.soft)
        .border({ width: 0.5, color: this.c.border })
    }.width('100%')
  }
}
