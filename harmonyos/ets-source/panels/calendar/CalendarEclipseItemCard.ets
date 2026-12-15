// 天象日历日/月食事件卡（列表与详情头图）的共享组件。
// 视觉与 AstronomyCalendarPanel.eventCard 的日/月食分支一致：
// 720×216 列表封面 / 960×580 详情头图、夜间遮罩、日期与标题叠加。
import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'
import { UI_RADIUS_CARD } from '../../common/ui/UiTokens'

function eclipseArt(event: AstronomyCalendarEvent, detail: boolean): Resource {
  if (event.kind === 'solar-eclipse') {
    if (event.subtype === 'annular') {
      return detail ? $r('app.media.calendar_solar_eclipse_annular_detail') : $r('app.media.calendar_solar_eclipse_annular')
    }
    if (event.subtype === 'partial') {
      return detail ? $r('app.media.calendar_solar_eclipse_partial_detail') : $r('app.media.calendar_solar_eclipse_partial')
    }
    return detail ? $r('app.media.calendar_solar_eclipse_total_detail') : $r('app.media.calendar_solar_eclipse_total')
  }
  if (event.kind === 'lunar-eclipse') {
    if (event.subtype === 'partial') {
      return detail ? $r('app.media.calendar_lunar_eclipse_partial_detail') : $r('app.media.calendar_lunar_eclipse_partial')
    }
    if (event.subtype === 'penumbral') {
      return detail ? $r('app.media.calendar_lunar_eclipse_penumbral_detail') : $r('app.media.calendar_lunar_eclipse_penumbral')
    }
    return detail ? $r('app.media.calendar_lunar_eclipse_total_detail') : $r('app.media.calendar_lunar_eclipse_total')
  }
  return detail ? $r('app.media.calendar_solar_eclipse_total_detail') : $r('app.media.calendar_solar_eclipse_total')
}

@Component
export struct CalendarEclipseItemCard {
  @Prop event: AstronomyCalendarEvent | undefined = undefined
  @Prop detail: boolean = false
  @Prop panelFontSize: number = 14
  @Prop language: string = 'zh'
  @State private c: ThemeSlots = DEFAULT_SLOTS

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private dateLabel(): string {
    const event = this.event
    if (event === undefined) return ''
    const date = new Date(event.at)
    const y = date.getFullYear()
    const m = date.getMonth() + 1
    const d = date.getDate()
    return this.isZh()
      ? `${y}年${m}月${d}日`
      : `${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      if (this.event !== undefined) {
        if (this.detail) {
          Image(eclipseArt(this.event, true)).width('100%').aspectRatio(1.65).objectFit(ImageFit.Cover)
            .accessibilityLevel('no')
        } else {
          Image(eclipseArt(this.event, false)).width('100%').height(108).objectFit(ImageFit.Cover)
            .accessibilityLevel('no')
        }
        if (this.c.isNight) {
          if (this.detail) {
            Row().width('100%').aspectRatio(1.65).backgroundColor(this.c.nightMask)
              .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          } else {
            Row().width('100%').height(108).backgroundColor(this.c.nightMask)
              .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          }
        }
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(this.dateLabel()).fontSize(this.panelFontSize - 2).fontColor(this.c.isNight ? this.c.sub : '#C3CCDB')
          }.alignItems(VerticalAlign.Center)
          Text(this.event.title).fontSize(this.panelFontSize + (this.detail ? 7 : 3)).fontWeight(FontWeight.Medium)
            .fontColor(this.c.isNight ? this.c.text : '#F1F3F7').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).width('72%').padding(18)
      }
    }.width('100%').borderRadius(UI_RADIUS_CARD).clip(true)
  }
}
