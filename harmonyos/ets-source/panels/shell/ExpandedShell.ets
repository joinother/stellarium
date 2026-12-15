import { curves, Theme } from '@kit.ArkUI'
import { ShellAction } from '../../pages/StellariumTypes'
import { BottomDock } from './BottomDock'
import { DockClockLayer, DockFovLayer, SkyZoomLayer } from './PanelChromeExtras'
import { CompactTopQuickControls } from './CompactTopQuickControls'
import { GyroCalibPanel } from '../sensors/GyroCalibPanel'
import { UnifiedObjectDetailCard } from '../object/UnifiedObjectDetailCard'
import { GyroStore } from '../../state/GyroStore'
import { ObjectDetailStore } from '../../state/ObjectDetailStore'
import { ObjectMediaStore } from '../../state/ObjectMediaStore'
import { SatellitePass, StationComplexMember } from '../../pages/StellariumTypes'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'

// 平板/折叠展开壳。
//
// 结构：全屏星空触摸承接层 + 底部 Dock（仅在 expandedUiAllowed 时显示）+ Dock 时钟层
// + 陀螺仪校准浮层 + 天体详情卡（时间面板打开时形变为轻量卡）。
//
// 面板由宿主调用点在过渡包裹内渲染，本组件不含面板：`floatingPanel()` 是宿主薄 @Builder
// （体内即 `panelContent()` 的 `activePanel` 分发链），组件无法跨边界调用宿主 @Builder
// （会触发真机退出），故面板仍由宿主渲染。
//
// `expandedUiAllowed()` 的判定结果由宿主算好后以 @Prop 传入（组件内不重复阈值判定）。
// 所有状态以 @Prop / @ObjectLink 注入，动作回注宿主。

@Component
export struct ExpandedShell {
  @ObjectLink objectDetailStore: ObjectDetailStore
  @ObjectLink objectMediaStore: ObjectMediaStore
  @ObjectLink gyroStore: GyroStore

  @Prop expandedUiAllowed: boolean
  @Prop panelVisible: boolean
  @Prop isExpandedLayout: boolean
  @Prop activePanel: string
  @Prop languageRevision: number
  @Prop actions: ShellAction[]
  @Prop chromeOpacity: number
  @Prop chromeIsGlass: boolean
  @Prop dockWidthPercent: number
  @Prop dockIconSize: number
  @Prop dockLabelFontSize: number
  @Prop dockItemHeight: number
  @Prop skyHeight: number
  @Prop polarScopeVisible: boolean
  @Prop dockClockText: string
  @Prop fovText: string
  @Prop chromeRowY: number
  @Prop chromeRowWidth: number
  @Prop chromeRowPosXLeft: number
  @Prop chromeRowPosXRight: number
  @Prop chromeZoomHorizontal: boolean
  @Prop dockWidth: number
  @Prop dockLeft: number
  @Prop dockTop: number
  @Prop dockHeight: number
  @Prop expandedDockWidth: number
  @Prop expandedDockLeft: number
  @Prop musicEnabled: boolean = false
  @Prop showGyro: boolean = true
  @Prop compactQuickPressed: string = ''
  @Prop quickX: number = 0
  @Prop quickY: number = 18
  @Prop gyroPanelLeft: number
  @Prop gyroPanelTop: number
  @Prop infoWinVisible: boolean
  @Prop infoWinExpanded: boolean
  // 时间面板打开：详情卡切换为轻量卡，几何随宿主 detailX/Y/Width/Height 形变。
  @Prop detailTimeLight: boolean
  @Prop bottomCardIndex: number
  @Prop liveInfoVisible: boolean
  @Prop contentOpacity: number
  @Prop contentTranslateX: number
  @Prop cardWidth: number
  @Prop cardHeight: number
  @Prop viewLock: boolean
  @Prop speechStatus: string
  @Prop inObservingList: boolean
  @Prop iconName: string
  @Prop detailDisplayMode: string
  @Prop observeExpanded: boolean
  @Prop distanceText: string
  @Prop distanceSummaryText: string
  @Prop imageHeight: number
  @Prop inlineModelSize: number
  @Prop modelReady: boolean
  @Prop modelRendering: boolean
  @Prop hasModelTexture: boolean
  @Prop modelNotice: string
  @Prop warmupText: string
  @Prop fallbackKind: string
  @Prop satelliteVisible: boolean
  @Prop tleEpoch: string
  @Prop cultureVisible: boolean
  @Prop detailX: number
  @Prop detailY: number
  @Prop detailWidth: number
  @Prop detailHeight: number
  @State c: ThemeSlots = DEFAULT_SLOTS

  scroller: Scroller = new Scroller()
  onSkyTouch: (event: TouchEvent) => void = () => {}
  onSkyMouse: (event: MouseEvent) => void = () => {}
  onSkyAxis: (event: AxisEvent) => void = () => {}
  onDockTouch: (event: TouchEvent) => void = () => {}
  onDockTap: (item: ShellAction) => void = () => {}
  onPanelTouch: (event: TouchEvent) => void = () => {}
  onOpenTime: () => void = () => {}
  onScrubTime: (deltaMinutes: number) => void = () => {}
  onScrubFov: (zoomIn: boolean) => void = () => {}
  onZoomIn: () => void = () => {}
  onZoomOut: () => void = () => {}
  onGyro: () => void = () => {}
  onAudio: () => void = () => {}
  onFlashHint: (text: string) => void = () => {}
  onCalibrate: () => void = () => {}
  onToggleGyroscope: (enabled: boolean) => void = () => {}
  onCompassNeeded: (active: boolean) => void = () => {}
  resolve: (key: string) => string = () => ''
  nameOf: (name: string) => string = () => ''
  typeOf: (type: string) => string = () => ''
  onDragTouch: (event: TouchEvent) => void = () => {}
  onDismiss: () => void = () => {}
  onSelectTab: (index: number) => void = () => {}
  onLoadPasses: () => void = () => {}
  onJumpToPass: (pass: SatellitePass) => void = () => {}
  onJumpToCometTail: () => void = () => {}
  onOpenReentrySim: () => void = () => {}
  onSelectComplexMember: (member: StationComplexMember) => void = () => {}
  onMediaOpen: () => void = () => {}
  onMediaRetry: () => void = () => {}
  onModelExpand: () => void = () => {}
  onModelTouch: (event: TouchEvent) => void = () => {}
  onCenter: () => void = () => {}
  onCenterObject: () => void = () => {}
  onExpandObserve: () => void = () => {}
  onCollapseObserve: () => void = () => {}
  onToggleLock: () => void = () => {}
  onToggleObserving: () => void = () => {}
  onRecordObserving: () => void = () => {}
  onRefresh: () => void = () => {}
  onReselect: () => void = () => {}
  onSpeak: () => void = () => {}
  onShareObject: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Stack() {
      Stack() { }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Block)
        .onTouch((event: TouchEvent) => {
          this.onSkyTouch(event)
        })
        .onMouse((event: MouseEvent) => { this.onSkyMouse(event) })
        .onAxisEvent((event: AxisEvent) => { this.onSkyAxis(event) })
      // Pad 横屏把入口统一放到底部 Dock，避免左侧竖轨侵占观测区。
      if (this.expandedUiAllowed) {
        Row() {
          BottomDock({
            actions: this.actions, isExpanded: this.isExpandedLayout,
            panelVisible: this.panelVisible, chromeOpacity: this.chromeOpacity,
            isGlass: this.chromeIsGlass, widthPercent: this.dockWidthPercent,
            languageRevision: this.languageRevision,
            iconSize: this.dockIconSize,
            labelFontSize: this.dockLabelFontSize,
            itemHeight: this.dockItemHeight,
            activePanel: this.activePanel,
            onDockTouch: (event: TouchEvent) => { this.onDockTouch(event) },
            onDockTap: (item: ShellAction) => { this.onDockTap(item) },
            onPanelTouch: (event: TouchEvent) => { this.onPanelTouch(event) }
          })
        }
          .width(this.expandedDockWidth)
          .height(this.dockHeight)
          .justifyContent(FlexAlign.Center)
          .position({ x: this.expandedDockLeft, y: this.dockTop })
          .zIndex(40)
          .animation({ duration: 300, curve: curves.springMotion(0.46, 0.86) })
        // 三件套共用宿主锚点：平板（expanded）下贴屏幕左右缘 —— 平板 dock 宽度封顶 640 且
        // 面板打开时会被挤到右侧，若跟随 dock 两端，三件套会随面板开合整体横移。
        if (!this.panelVisible && !this.polarScopeVisible && this.dockClockText.length > 0) {
          DockClockLayer({ clockText: this.dockClockText, layerWidth: this.chromeRowWidth, posX: this.chromeRowPosXRight, posY: this.chromeRowY, chromeOpacity: this.chromeOpacity, onOpenTime: () => { this.onOpenTime() }, onScrubTime: (deltaMinutes: number) => { this.onScrubTime(deltaMinutes) } })
        }
        // FOV 读数：贴左端，与右侧时钟左右对称；桌面端支持悬停滚轮精细微调视场。
        if (!this.panelVisible && !this.polarScopeVisible && this.fovText.indexOf('°') >= 0) {
          DockFovLayer({
            fovText: this.fovText, layerWidth: this.chromeRowWidth, posX: this.chromeRowPosXLeft,
            posY: this.chromeRowY, chromeOpacity: this.chromeOpacity, onScrubFov: (zoomIn: boolean) => { this.onScrubFov(zoomIn) }
          })
        }
        // 缩放按钮：紧贴读数行上沿；平板横排（一行 44 + 4 间隙），手机·半折竖排（96 高）。
        if (!this.panelVisible && !this.polarScopeVisible) {
          SkyZoomLayer({
            layerWidth: this.chromeRowWidth, posX: this.chromeRowPosXLeft,
            rowY: this.chromeRowY, horizontal: this.chromeZoomHorizontal,
            chromeOpacity: this.chromeOpacity,
            onZoomIn: () => { this.onZoomIn() },
            onZoomOut: () => { this.onZoomOut() }
          })
        }
        // 右上角常驻快捷区：与紧凑模式统一（支持真实硬件陀螺仪时显示陀螺仪 + 音频，否则仅显示音频）。
        if (!this.polarScopeVisible) {
          Stack() {
            CompactTopQuickControls({
              gyroActive: this.gyroStore.gyroscopeEnabled,
              audioActive: this.musicEnabled,
              showGyro: this.showGyro,
              receiveTap: true,
              pressedId: this.compactQuickPressed,
              chromeOpacity: this.chromeOpacity,
              onGyro: () => { this.onGyro() },
              onAudio: () => { this.onAudio() }
            })
          }
            .position({ x: this.quickX, y: this.quickY })
            .zIndex(40)
        }
      }
      // 陀螺仪校准面板（开启陀螺仪时显示在侧栏右侧）
      if (this.gyroStore.gyroscopeEnabled && this.gyroStore.gyroCalibPanelOpen) {
        Stack() { GyroCalibPanel({ store: this.gyroStore, onFlashHint: (text: string) => { this.onFlashHint(text) }, onCalibrate: () => { this.onCalibrate() }, onToggle: (enabled: boolean) => { this.onToggleGyroscope(enabled) }, onCompassNeeded: (active: boolean) => { this.onCompassNeeded(active) } }) }
          .position({ x: this.gyroPanelLeft, y: this.gyroPanelTop })
          .hitTestBehavior(HitTestMode.Block)
          .zIndex(60)
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut })
              .combine(TransitionEffect.translate({ x: -20, y: 0 }).animation({ duration: 300, curve: curves.springMotion(0.5, 0.85) })),
            TransitionEffect.OPACITY.animation({ duration: 160, curve: Curve.EaseIn })
          ))
      }
      // 详情卡唯一容器：普通界面为极简大卡，时间面板打开时形变为轻量卡。
      if (this.infoWinVisible && this.objectDetailStore.selectedName.length > 0) {
        Stack() {
          UnifiedObjectDetailCard({
            store: this.objectDetailStore, mediaStore: this.objectMediaStore, scroller: this.scroller,
            activeIndex: this.bottomCardIndex, liveInfoVisible: this.liveInfoVisible,
            contentOpacity: this.contentOpacity, contentTranslateX: this.contentTranslateX,
            cardWidth: this.cardWidth, cardHeight: this.cardHeight,
            viewLock: this.viewLock, speechStatus: this.speechStatus,
            inObservingList: this.inObservingList,
            iconName: this.iconName, distanceText: this.distanceText,
            detailDisplayMode: this.detailDisplayMode, observeExpanded: this.observeExpanded,
            timeLight: this.detailTimeLight,
            distanceSummaryText: this.distanceSummaryText,
            imageHeight: this.imageHeight, inlineModelSize: this.inlineModelSize,
            modelReady: this.modelReady, modelRendering: this.modelRendering,
            hasModelTexture: this.hasModelTexture,
            modelNotice: this.modelNotice, warmupText: this.warmupText,
             fallbackKind: this.fallbackKind,
             satelliteVisible: this.satelliteVisible, tleEpoch: this.tleEpoch,
             cultureVisible: this.cultureVisible,
            resolve: (key: string) => this.resolve(key),
            nameOf: (name: string) => this.nameOf(name), typeOf: (type: string) => this.typeOf(type),
            onDragTouch: (event: TouchEvent) => { this.onDragTouch(event) },
            onDismiss: () => { this.onDismiss() },
            onCenterObject: () => { this.onCenterObject() },
            onExpandObserve: () => { this.onExpandObserve() },
            onCollapseObserve: () => { this.onCollapseObserve() },
            onSelectTab: (index: number) => { this.onSelectTab(index) },
            onLoadPasses: () => { this.onLoadPasses() },
            onJumpToPass: (pass: SatellitePass) => { this.onJumpToPass(pass) },
            onJumpToCometTail: () => { this.onJumpToCometTail() },
            onOpenReentrySim: () => { this.onOpenReentrySim() },
            onSelectComplexMember: (member: StationComplexMember) => { this.onSelectComplexMember(member) },
            onMediaOpen: () => { this.onMediaOpen() },
            onMediaRetry: () => { this.onMediaRetry() },
            onModelExpand: () => { this.onModelExpand() },
            onModelTouch: (event: TouchEvent) => { this.onModelTouch(event) },
            onCenter: () => { this.onCenter() },
            onToggleLock: () => { this.onToggleLock() },
            onToggleObserving: () => { this.onToggleObserving() },
                  onRecordObserving: () => { this.onRecordObserving() },
            onRefresh: () => { this.onRefresh() },
            onReselect: () => { this.onReselect() },
            onSpeak: () => { this.onSpeak() },
            onShareObject: () => { this.onShareObject() }
          })
        }
          .position({ x: this.detailX, y: this.detailY })
          .width(this.detailWidth)
          .height(this.detailHeight)
          .zIndex(50)
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .animation({ duration: 280, curve: curves.springMotion(0.52, 0.9) })
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation({ duration: 260, curve: Curve.EaseOut })
              .combine(TransitionEffect.translate({ x: 0, y: 40 }).animation({ duration: 420, curve: curves.springMotion(0.55, 0.85) })),
            TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseIn })
              .combine(TransitionEffect.translate({ x: 0, y: 20 }).animation({ duration: 200, curve: Curve.EaseIn }))
          ))
      }
    }
      .width('100%')
      .height('100%')
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
  }
}
