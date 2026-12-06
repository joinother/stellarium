import { Theme } from '@kit.ArkUI'
import { I18n } from '../../pages/I18n'
import { ObservingShareCardModel } from '../../state/ObservingShareStore'
import { ObservingShareRow } from '../../common/derive/observingShare'

// 观测记录分享卡（纯展示 @Component，不 import 桥/store 写操作）。
//
// 版型契约：docs/harmonyos/specs/observing-list-share-template.html（v2.2 · 1080×2160）。
// 画布 1080×2160 物理像素；所有尺寸/字号用 px 字符串，不做 px2vp 换算。
// 挂载在宿主根 Stack 屏幕外，由 componentSnapshot 按 id('observing-share-card') 取图。
@Component
export struct ObservingShareCard {
  @ObjectLink model: ObservingShareCardModel
  // 仅分享渲染期间挂载；onAppear 通知宿主编排可以开始 componentSnapshot。
  onReady: () => void = (): void => {}

  aboutToAppear(): void {
    this.onReady()
  }

  onWillApplyTheme(_theme: Theme): void {
    // 分享图固定深空配色，不随夜间模式变化（对外分享的品牌一致性）。
  }

  @Builder
  private backgroundLayer() {
    if (this.model.backgroundPixelMap !== undefined) {
      Image(this.model.backgroundPixelMap)
        .objectFit(ImageFit.Cover)
        .width('1080px').height('2160px')
    } else if (this.model.useFallbackResource && !this.model.useGradient) {
      Image($r('app.media.observing_share_fallback'))
        .objectFit(ImageFit.Cover)
        .syncLoad(true)
        .width('1080px').height('2160px')
        .onError(() => { this.model.useGradient = true })
    } else {
      Column()
        .width('1080px').height('2160px')
        .linearGradient({
          angle: 165,
          colors: [['#FF0C1220', 0], ['#FF101A2B', 0.48], ['#FF0A0F1C', 1]]
        })
    }
  }

  @Builder
  private recordRow(row: ObservingShareRow) {
    Row({ space: '20px' }) {
      Text(row.displayName)
        .fontSize('40px').fontWeight(FontWeight.Medium).fontColor('#EBFFFFFF')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      Text(row.metaText)
        .fontSize('30px').fontColor('#94FFFFFF')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      Blank()
      if (row.simulated) {
        Text(I18n.t('obs_time_simulated_short'))
          .fontSize('24px').fontColor('#FF8FC1E9')
          .maxLines(1)
      }
      Text(row.timeText)
        .fontSize('34px').fontWeight(FontWeight.Medium).fontColor('#FF8FC1E9')
        .maxLines(1)
    }
    .width('100%').height('96px')
    .border({ width: { bottom: '1px' }, color: { bottom: 'rgba(255,255,255,0.10)' } })
  }

  // 二维码区外层玻璃卡片：半透明冷白 + 冰蓝描边；二维码本体仍落在不透明冷白底板上，
  // 保证静区对比度，社交平台压缩后仍可扫描。
  @Builder
  private qrCard() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('360px').height('360px')
        .linearGradient({
          angle: 150,
          colors: [['#24FFFFFF', 0], ['#0AD2E6FA', 1]]
        })
        .border({ width: '1px', color: 'rgba(143,193,233,0.32)' })
        .borderRadius('28px')
      if (this.model.qrFailed) {
        Column() {
          Text(I18n.t('obs_share_qr_failed'))
            .fontSize('28px').fontColor('#B8FFFFFF').textAlign(TextAlign.Center).lineHeight('44px')
        }
        .width('320px').height('320px')
        .backgroundColor('rgba(6,9,15,0.55)')
        .border({ width: '1px', color: 'rgba(143,193,233,0.18)' })
        .borderRadius('20px')
        .justifyContent(FlexAlign.Center)
        .padding({ left: '28px', right: '28px' })
      } else {
        Column()
          .width('320px').height('320px')
          .backgroundColor('#FFF4F8FD')
          .borderRadius('20px')
        if (this.model.qrPixelMap !== undefined) {
          Image(this.model.qrPixelMap)
            .width('292px').height('292px')
            .objectFit(ImageFit.Contain)
        }
      }
    }
    .width('360px').height('360px')
  }

  @Builder
  private downloadQrCard() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('184px').height('184px')
        .linearGradient({
          angle: 150,
          colors: [['#1FFFFFFF', 0], ['#0AD2E6FA', 1]]
        })
        .border({ width: '1px', color: 'rgba(143,193,233,0.26)' })
        .borderRadius('20px')
      Column()
        .width('160px').height('160px')
        .backgroundColor('#FFF4F8FD')
        .borderRadius('14px')
      if (this.model.downloadQrPixelMap !== undefined) {
        Image(this.model.downloadQrPixelMap)
          .width('146px').height('146px')
          .objectFit(ImageFit.Contain)
      }
    }
    .width('184px').height('184px')
  }

  @Builder
  private qrBlock() {
    Row({ space: '32px' }) {
      this.qrCard()
      Column({ space: '12px' }) {
        Row({ space: '12px' }) {
          Image($r('app.media.app_icon'))
            .width('52px').height('52px').borderRadius('12px')
            .objectFit(ImageFit.Cover).syncLoad(true)
          Text(I18n.t('about_app_name'))
            .fontSize('34px').fontWeight(FontWeight.Medium).fontColor('#FFFFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
        }
        .width('100%')
        Text(I18n.t('obs_share_qr_hint'))
          .fontSize('38px').fontWeight(FontWeight.Medium).fontColor('#FFFFFFFF')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(I18n.t('obs_share_qr_sub'))
          .fontSize('28px').fontColor('#B8FFFFFF')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.model.qrFailed && this.model.qrPartialText.length > 0) {
          Text(this.model.qrPartialText)
            .fontSize('28px').fontColor('#FFE8B84B')
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.model.downloadQrPixelMap !== undefined) {
          Row({ space: '20px' }) {
            this.downloadQrCard()
            Column({ space: '8px' }) {
              Text(I18n.t('obs_share_download_title'))
                .fontSize('28px').fontWeight(FontWeight.Medium).fontColor('#EBFFFFFF')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(I18n.t('obs_share_download_sub'))
                .fontSize('24px').fontColor('#FF8FC1E9')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .height('184px')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.backgroundLayer()

      // L1 / L2 双 scrim 固定深空压暗（不随夜间模式红移）。
      Column()
        .width('1080px').height('2160px')
        .linearGradient({
          angle: 180,
          colors: [['#C706090F', 0], ['#6106090F', 0.18], ['#0006090F', 0.36]]
        })
      Column()
        .width('1080px').height('2160px')
        .linearGradient({
          angle: 180,
          colors: [['#0006090F', 0.28], ['#9906090F', 0.52], ['#EB06090F', 0.74], ['#F706090F', 1]]
        })

      // L3 内容层：T 簇 → M 留白 → B 栈。
      Column() {
        Column() {
          Text(this.model.heroDisplayName)
            .fontSize('76px').fontWeight(FontWeight.Bold).fontColor('#FFFFFFFF').letterSpacing('1px')
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.model.heroDatetimeText)
            .fontSize('32px').fontWeight(FontWeight.Medium).fontColor('#FF8FC1E9')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%').margin({ top: '12px' })
          Text(this.model.heroMetaText)
            .fontSize('32px').fontColor('#B8FFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%').margin({ top: '8px' })
          if (this.model.summaryText.length > 0) {
            // “本次记录 N 条已观测”独立成行，避免与类型/星等/星座挤在同一行被省略。
            Text(this.model.summaryText)
              .fontSize('32px').fontWeight(FontWeight.Medium).fontColor('#FF8FC1E9')
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%').margin({ top: '8px' })
          }
          Text(this.model.locationLine)
            .fontSize('30px').fontColor('#B8FFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%').margin({ top: '20px' })
        }
        .width('802px')
        .alignItems(HorizontalAlign.Start)

        Blank()
          .layoutWeight(1)
          .constraintSize({ minHeight: '320px' })

        Column() {
          if (this.model.rows.length === 0) {
            Row() {
              Text(I18n.t('obs_share_only_hero'))
                .fontSize('28px').fontColor('#B8FFFFFF')
            }
            .width('100%').height('80px').justifyContent(FlexAlign.Center)
          } else {
            Row() {
              Text(I18n.t('obs_share_list_header'))
                .fontSize('32px').fontWeight(FontWeight.Medium).fontColor('#B8FFFFFF').letterSpacing('4px')
              Blank()
              Text(I18n.t('obs_share_list_col_time'))
                .fontSize('32px').fontWeight(FontWeight.Medium).fontColor('#B8FFFFFF').letterSpacing('4px')
            }
            .width('100%').height('44px')
            ForEach(this.model.rows, (row: ObservingShareRow) => {
              this.recordRow(row)
            }, (row: ObservingShareRow) => row.key + '|' + row.timeText + '|' + (row.simulated ? '1' : '0'))
          }
          if (this.model.overflowText.length > 0) {
            Row() {
              Text(this.model.overflowText).fontSize('30px').fontColor('#94FFFFFF')
            }
            .width('100%').height('44px')
          }
          Row().width('100%').height('28px')
          this.qrBlock()
          Column() {
            Divider().strokeWidth('1px').color('rgba(143,193,233,0.18)')
            Row() {
              Text(I18n.format('obs_share_generated_by', [I18n.t('about_app_name')]))
                .fontSize('28px').fontWeight(FontWeight.Medium).fontColor('#D9FFFFFF').letterSpacing('2px')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
            }
            .width('100%').margin({ top: '14px' })
          }
          .width('100%').margin({ top: '20px' })
        }
        .width('100%')
      }
      .width('1080px').height('2160px')
      .padding({ top: '56px', right: '64px', bottom: '48px', left: '64px' })
      .alignItems(HorizontalAlign.Start)

      // 右上角品牌图标（替代原竖排「观测记录」文字）。
      Image($r('app.media.app_icon'))
        .width('104px').height('104px')
        .borderRadius('24px')
        .objectFit(ImageFit.Cover)
        .syncLoad(true)
        .position({ x: '912px', y: '56px' })
        .accessibilityText(I18n.t('about_app_name'))
    }
    .width('1080px').height('2160px')
    .id('observing-share-card')
  }
}
