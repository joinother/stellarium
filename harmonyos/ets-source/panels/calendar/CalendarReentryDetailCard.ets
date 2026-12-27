import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { AstronomyCalendarEvent } from '../../state/AstronomyCalendarEvent'
import {
  ReentryFlightEventInfo,
  ReentrySimHost,
  ReentrySimulationData,
  ReentrySimulationRequest,
  formatCompassBearing,
  formatReentryTMinus
} from '../../state/SpacecraftReentryTypes'
import { ReentrySkyTrackCanvas } from './ReentrySkyTrackCanvas'
import { ReentryPetalGlobeModal } from './ReentryPetalGlobeModal'
import { UI_RADIUS_CARD, UI_RADIUS_CONTROL, UI_RADIUS_PILL } from '../../common/ui/UiTokens'

// 内嵌在天象日历详情页中的「载人飞船返回弹道与星图火流星复刻」卡片
@Component
export struct CalendarReentryDetailCard {
  @Prop @Watch('onEventChanged') event: AstronomyCalendarEvent | undefined = undefined
  @Prop language: string = 'zh'
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  host: ReentrySimHost = {
    loadCatalog: () => {},
    runSimulation: () => {},
    previewInSky: () => {}
  }

  @State private c: ThemeSlots = DEFAULT_SLOTS
  @State private simulation: ReentrySimulationData | undefined = undefined
  @State private loading: boolean = true
  @State private timeOffsetMin: number = 0
  @State private useBestVantage: boolean = false
  @State private ascendingPass: boolean = true
  @State private globeOpen: boolean = false
  private offsetTimer: number = -1

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  aboutToAppear(): void {
    this.syncFromEvent()
    this.runForEvent()
  }

  aboutToDisappear(): void {
    if (this.offsetTimer >= 0) {
      clearTimeout(this.offsetTimer)
      this.offsetTimer = -1
    }
  }

  private syncFromEvent(): void {
    this.timeOffsetMin = 0
    this.useBestVantage = false
    this.ascendingPass = this.event?.reentryAscendingPass !== false
  }

  private onEventChanged(): void {
    this.syncFromEvent()
    this.runForEvent()
  }

  private runForEvent(): void {
    const ev = this.event
    if (!ev) return
    this.loading = true
    const req: ReentrySimulationRequest = {
      presetId: ev.reentryPresetId,
      spacecraftId: ev.reentrySpacecraftId ?? 'shenzhou',
      landingSiteId: ev.reentryLandingSiteId ?? 'dongfeng',
      landingTimeUtc: ev.reentryLandingTimeUtc ?? new Date(ev.at).toISOString(),
      ascendingPass: this.ascendingPass,
      timeOffsetMin: this.timeOffsetMin,
      includeFullTrack: true
    }
    if (this.useBestVantage && this.simulation !== undefined) {
      req.observerLatDeg = this.simulation.landingSite.bestVantageLatDeg
      req.observerLonDeg = this.simulation.landingSite.bestVantageLonDeg
      req.observerAltM = this.simulation.landingSite.altM
    }
    this.host.runSimulation(req, (res: ReentrySimulationData | undefined) => {
      this.loading = false
      if (res && res.ok) {
        this.simulation = res
      }
    })
  }

  private scheduleOffset(val: number): void {
    this.timeOffsetMin = Math.round(val)
    if (this.offsetTimer >= 0) clearTimeout(this.offsetTimer)
    this.offsetTimer = setTimeout(() => {
      this.offsetTimer = -1
      this.runForEvent()
    }, 90)
  }

  private scoreColor(grade: string): string {
    if (grade === 'excellent') return '#FFBF47'
    if (grade === 'good') return '#3CE886'
    if (grade === 'fair') return '#5AD4FF'
    if (grade === 'distant') return '#FF9654'
    return '#94A3BD'
  }

  @Builder
  private globeModalBuilder() {
    ReentryPetalGlobeModal({
      simulation: this.simulation,
      language: this.language,
      earthMapUri: this.earthMapUri,
      onlineMapAllowed: this.onlineMapAllowed,
      onPreviewInSky: (vantage: boolean) => {
        if (this.simulation !== undefined) {
          this.host.previewInSky(this.simulation, vantage || this.useBestVantage)
        }
      },
      onClose: () => { this.globeOpen = false }
    })
  }

  build() {
    Column({ space: 10 }) {
      if (this.loading && this.simulation === undefined) {
        Row({ space: 8 }) {
          LoadingProgress().width(16).height(16).color(this.c.accent)
          Text(this.t('正在计算返回舱再入弹道与夜空火流星可见度…', 'Computing reentry corridor & fireball visibility…'))
            .fontSize(12).fontColor(this.c.sub)
        }.width('100%').padding(12).backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CARD)
      }

      if (this.simulation !== undefined) {
        // 1. Fireball viewing score + observer vantage switcher
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(String(this.simulation.summary.viewingScore))
                .fontSize(24).fontWeight(FontWeight.Bold)
                .fontColor(this.scoreColor(this.simulation.summary.viewingGrade))
              Text(this.t('火流星指数', 'Fireball')).fontSize(10).fontColor(this.c.sub)
            }
              .width(64).padding({ top: 5, bottom: 5 })
              .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
              .alignItems(HorizontalAlign.Center)

            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(this.isZh() ? this.simulation.summary.viewingGradeZh : this.simulation.summary.viewingGradeEn)
                  .fontSize(14).fontWeight(FontWeight.Bold)
                  .fontColor(this.scoreColor(this.simulation.summary.viewingGrade))
                Text(this.isZh() ? this.simulation.landingSite.nameZh : this.simulation.landingSite.nameEn)
                  .fontSize(10).fontColor(this.c.text)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(this.c.softStrong).borderRadius(UI_RADIUS_PILL)
              }
              Text(this.isZh() ? this.simulation.summary.viewingAdviceZh : this.simulation.summary.viewingAdviceEn)
                .fontSize(11).fontColor(this.c.sub).maxLines(3)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Center)

          // Quick Vantage Toggle: Current Location vs Best Fireball Viewing Site
          Row({ space: 6 }) {
            Text(this.t('当前观测地', 'My Location'))
              .fontSize(11).fontWeight(!this.useBestVantage ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(!this.useBestVantage ? this.c.onAccent : this.c.text)
              .textAlign(TextAlign.Center).layoutWeight(1)
              .padding({ top: 6, bottom: 6 })
              .backgroundColor(!this.useBestVantage ? this.c.accent : this.c.bg)
              .borderRadius(UI_RADIUS_PILL)
              .onClick(() => {
                if (this.useBestVantage) {
                  this.useBestVantage = false
                  this.runForEvent()
                }
              })

            Text(`${this.t('最佳视角：', 'Best: ')}${this.isZh() ? this.simulation.landingSite.bestVantageNameZh : this.simulation.landingSite.bestVantageNameEn}`)
              .fontSize(11).fontWeight(this.useBestVantage ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.useBestVantage ? '#0C1320' : '#FFCA62')
              .textAlign(TextAlign.Center).layoutWeight(1.4)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor(this.useBestVantage ? '#FFBF47' : 'rgba(255, 191, 71, 0.14)')
              .border({ width: 0.7, color: 'rgba(255, 191, 71, 0.4)' })
              .borderRadius(UI_RADIUS_PILL)
              .onClick(() => {
                if (!this.useBestVantage) {
                  this.useBestVantage = true
                  this.runForEvent()
                }
              })
          }.width('100%')

          Row({ space: 6 }) {
            Column({ space: 2 }) {
              Text(this.t('轨道倾角', 'Inc')).fontSize(10).fontColor(this.c.sub).maxLines(1)
              Text(`${this.simulation.inclinationDeg.toFixed(1)}°`).fontSize(10).fontWeight(FontWeight.Bold).fontColor(this.c.text).maxLines(1)
            }.layoutWeight(1).padding({ left: 4, right: 4, top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).alignItems(HorizontalAlign.Center)

            Column({ space: 2 }) {
              Text(this.t('最高仰角', 'Max Alt')).fontSize(10).fontColor(this.c.sub).maxLines(1)
              Text(this.simulation.summary.visibleFromObserver ? `${this.simulation.summary.maxAltDeg.toFixed(1)}°` : this.t('地平线下', 'Hidden')).fontSize(10).fontWeight(FontWeight.Bold).fontColor(this.c.text).maxLines(1)
            }.layoutWeight(1).padding({ left: 4, right: 4, top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).alignItems(HorizontalAlign.Center)

            Column({ space: 2 }) {
              Text(this.t('峰值亮度', 'Peak Mag')).fontSize(10).fontColor(this.c.sub).maxLines(1)
              Text(this.simulation.summary.plasmaVisibleFromObserver ? `${this.simulation.summary.peakVisualMag.toFixed(1)}等` : '--').fontSize(10).fontWeight(FontWeight.Bold).fontColor('#FFBF47').maxLines(1)
            }.layoutWeight(1).padding({ left: 4, right: 4, top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).alignItems(HorizontalAlign.Center)

            Column({ space: 2 }) {
              Text(this.t('黑障方位', 'Peak Az')).fontSize(10).fontColor(this.c.sub).maxLines(1)
              Text(`${Math.round(this.simulation.summary.maxAltAzDeg)}° ${formatCompassBearing(this.simulation.summary.maxAltAzDeg, this.isZh())}`).fontSize(10).fontWeight(FontWeight.Bold).fontColor(this.c.text).maxLines(1)
            }.layoutWeight(1).padding({ left: 4, right: 4, top: 5, bottom: 5 }).backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL).alignItems(HorizontalAlign.Center)
          }.width('100%')

          Column({ space: 2 }) {
            Row() {
              Text(this.t('着陆时间微调（模拟不同暮光/夜空窗口）', 'Landing Time Offset (Test Night Window)'))
                .fontSize(10).fontColor(this.c.sub).layoutWeight(1)
              Text((this.timeOffsetMin > 0 ? '+' : '') + `${this.timeOffsetMin} min`)
                .fontSize(10).fontWeight(FontWeight.Bold).fontColor(this.c.accent)
            }.width('100%')
            Slider({ value: this.timeOffsetMin, min: -60, max: 60, step: 5 })
              .width('100%')
              .onChange((val: number) => { this.scheduleOffset(val) })
          }.width('100%')
        }
          .width('100%').padding(12)
          .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CARD)
          .border({ width: 0.8, color: this.c.border })

        // 2. Inline 2D Az-Alt Fireball Sky Track Chart
        ReentrySkyTrackCanvas({
          simulation: this.simulation,
          language: this.language
        })

        // 3. Key Reentry Milestones + Dual Hero CTAs (3D Reentry Globe + Live Star-Map Fireball Replay)
        Column({ space: 6 }) {
          ForEach(
            this.simulation.events.filter((e: ReentryFlightEventInfo) =>
              e.code === 'SM_SEP' || e.code === 'ENTRY_INTERFACE' || e.code === 'PEAK_PLASMA' || e.code === 'MAIN_CHUTE' || e.code === 'TOUCHDOWN'
            ),
            (ev: ReentryFlightEventInfo) => {
              Row({ space: 6 }) {
                Text(formatReentryTMinus(ev.tSec))
                  .fontSize(10).fontWeight(FontWeight.Bold)
                  .fontColor(ev.code === 'PEAK_PLASMA' ? '#FFBF47' : this.c.accent)
                  .width(52)
                Text(this.isZh() ? ev.labelZh : ev.labelEn)
                  .fontSize(11).fontColor(this.c.text).layoutWeight(1)
                Text(`${ev.altKm.toFixed(0)} km · ${ev.speedKmS.toFixed(1)} km/s`)
                  .fontSize(10).fontColor(this.c.sub)
              }.width('100%')
            },
            (ev: ReentryFlightEventInfo) => ev.code + '_' + ev.tSec
          )

          Row({ space: 8 }) {
            Text(this.t('返回舱 3D 弹道地图 ↗', '3D Reentry Map ↗'))
              .fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.c.onAccent)
              .textAlign(TextAlign.Center).layoutWeight(1)
              .padding({ top: 10, bottom: 10 })
              .backgroundColor(this.c.accent).borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => { this.globeOpen = true })

            Text(this.t('星图火流星复刻 ▶', 'Replay in Sky ▶'))
              .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#0C1320')
              .textAlign(TextAlign.Center).layoutWeight(1)
              .padding({ top: 10, bottom: 10 })
              .backgroundColor('#FFBF47').borderRadius(UI_RADIUS_PILL)
              .clickEffect({ level: ClickEffectLevel.LIGHT })
              .onClick(() => {
                if (this.simulation !== undefined) {
                  // Auto-suggest best viewing vantage if observer is below horizon so user sees the blazing streak immediately!
                  const autoBest = this.useBestVantage || !this.simulation.summary.plasmaVisibleFromObserver
                  this.host.previewInSky(this.simulation, autoBest)
                }
              })
          }.width('100%').padding({ top: 6 })
        }
          .width('100%').padding(12)
          .backgroundColor(this.c.soft).borderRadius(UI_RADIUS_CARD)
          .border({ width: 0.8, color: this.c.border })
          .alignItems(HorizontalAlign.Start)
      }
    }
      .width('100%')
      .bindContentCover($$this.globeOpen, this.globeModalBuilder(), {
        modalTransition: ModalTransition.DEFAULT
      })
  }

  @Builder
  private miniMetric(label: string, val: string) {
    Column({ space: 2 }) {
      Text(label).fontSize(10).fontColor(this.c.sub).maxLines(1)
      Text(val).fontSize(10).fontWeight(FontWeight.Bold).fontColor(this.c.text).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
      .layoutWeight(1).padding({ left: 4, right: 4, top: 5, bottom: 5 })
      .backgroundColor(this.c.bg).borderRadius(UI_RADIUS_CONTROL)
      .alignItems(HorizontalAlign.Center)
  }
}
