import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { Configuration } from '@ohos.app.ability.Configuration';
import QAbilityStage from '../qabilitystage/QAbilityStage';
import UIAbility from '@ohos.app.ability.UIAbility';
import Want from '@ohos.app.ability.Want';
import Window from '@ohos.window'
import hilog from '@ohos.hilog';
import deviceInfo from '@ohos.deviceInfo';
import preferences from '@ohos.data.preferences';
import { fileIo } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { deferredLink } from '@kit.AppLinkingKit';
import BuildProfile from 'BuildProfile';
import qpa from 'libqohos.so';
import { command, setEnv } from 'libentry.so';
import { notifyLifecycle, publishPendingCardRoute } from '../common/StellariumLifecycle';
import { WINDOW_BACKGROUND_COLOR } from './WindowChrome';
import {LOG_DOMAIN, LOG_TAG, APP_ICP_FILING_NUMBER, APP_ICP_FILING_URL} from '../common/QtAppConstants';
import { hasCurrentPrivacyConsent } from './PrivacyConsent';
import { writeClipboardText } from './ClipboardService';
import QtWindowStageAdapter from './QtWindowStageAdapter';
import { setConsentAcceptedListener, setStartupCanvasReadyListener } from '../common/PrivacyStartup';
import { scheduleDeepSkyImageExtraction, setDeepSkyImageExtractionForeground } from './StellariumResourceBootstrap';
import { AstronomyNotificationService, AstronomyNotificationPayload } from './AstronomyNotificationService';
import { AstronomyReminderService, AstronomyReminderRequest } from './AstronomyReminderService';
import { NotificationPreferenceSnapshot, validNotificationPreferences } from './AstronomyNotificationPolicy';
import { readAstronomyCard, publishAstronomyCard } from './AstronomyCardService';
import { CardTonightData } from '../form/AstronomyCardData';
import { CollaborationSessionOptions, collaborationNativeState, collaborationPreview, createCollaborationSession } from './CollaborationSessionService';
import { NIGHT_MODE_STORE } from '../common/types/MainWindowModels';
import { findAmapShortLink, parseSharedLocationText, SharedLocationPoint } from '../common/location/LocationShareLink';
import { resolveSharedLocationText } from '../common/location/LocationShareResolver';
import { isObservingShareLink } from '../common/derive/observingExport';
import { OccultationEventService } from '../capability/OccultationEventService';
import { OccultationEvent, OccultationEventQuery, OccultationEventSource, occultationJdFromId, occultationUtcToken } from '../common/derive/occultationEvents';
import { EclipseItem, PlanetaryTransitItem, SatelliteTransitItem, SatelliteTransitListResponse, OccultationForecastItem, OccultationForecastListResponse, OccultationForecastLocalResult, SatelliteTransitLocalResult } from '../common/types/StellariumTypes';

interface AstronomyReminderResponse {
  ok: boolean;
  reminderId?: number;
  error?: string;
  code?: number;
  notificationEnabled?: boolean;
  reminderCount?: number;
  event?: Object;
}

interface SolarTermCandidate {
  date: string;
  jd?: number;
  label?: string;
  key?: string;
}

interface StellariumCliRequest {
  commandName: string;
  payload: string;
  requestId: string;
  attempts: number;
  inFlight?: boolean;
}

interface WindowAvoidAreaChange {
  type: Window.AvoidAreaType;
  area: Window.AvoidArea;
}

// UI-shell-only runs on the x86_64 emulator.
//
// The Stellarium/Qt engine is built for arm64 only (scripts/build-ohos-hap-windows.ps1
// stages entry/libs/arm64-v8a), while the pura_phone emulator reports abiList=x86_64,
// so on that emulator Qt can never release the native-node gate and the ArkUI shell
// stays hidden behind the privacy page. Debug builds there open the startup gates
// directly, which lets layout, panels and interaction be exercised without the engine
// (the star map itself stays blank because libstellarium.so is absent).
//
// This predicate is inert on shipping configurations: productModel is 'emulator' only
// on emulators, and DEBUG is false in release builds.
function engineLessEmulatorUiOnly(): boolean {
  return BuildProfile.DEBUG && deviceInfo.productModel === 'emulator' && deviceInfo.abiList.includes('x86_64');
}

export default class QAbility extends UIAbility {

  private pendingWant: Want | null = null;
  private pendingLaunchParam: AbilityConstant.LaunchParam | null = null;
  private pendingWindowStage: Window.WindowStage | null = null;
  private privacyRequestStarted: boolean = false;
  private privacyAccepted: boolean = false;
  private deferredLinkChecked: boolean = false;
  private lastObservingShareUri: string = '';
  private rootContentLoaded: boolean = false;
  private rootContentLoading: Promise<boolean> | undefined = undefined;
  private rootStorage: LocalStorage = new LocalStorage();
  private qtWindowStage: QtWindowStageAdapter | undefined = undefined;
  private qtAbilityCreated: boolean = false;
  private qtInitialized: boolean = false;
  private qtStartupInProgress: boolean = false;
  private inputStallProbeTimer: number = -1;
  private pendingPrivacyWindowRestore: boolean = false;
  private desktopWindowRepairAttempts: number = 0;
  private occultationEvents: OccultationEventService = new OccultationEventService();

  private stopInputStallProbe(): void {
    if (this.inputStallProbeTimer >= 0) {
      clearInterval(this.inputStallProbeTimer);
      this.inputStallProbeTimer = -1;
    }
  }

  private startInputStallProbe(): void {
    if (!this.privacyAccepted || !this.isForeground || this.inputStallProbeTimer >= 0) return;
    let previousTick = Date.now();
    this.inputStallProbeTimer = setInterval(() => {
      const now = Date.now();
      const delayedMs = now - previousTick - 500;
      previousTick = now;
      if (this.isForeground && delayedMs > 1000) {
        hilog.warn(LOG_DOMAIN, LOG_TAG,
          `[input-stall-probe] delayMs=${delayedMs}; starting=${this.qtStartupInProgress}; qtReady=${this.qtInitialized}`);
      }
    }, 500);
  }
  private isForeground: boolean = true;
  private qtWindowPrepared: boolean = false;
  private privacyProbeStartedAt: number = 0;
  private privacyProbeSequence: number = 0;
  private cliRequests: StellariumCliRequest[] = [];
  private safeAreaWindow: Window.Window | null = null;
  private safeAreaTopPixels: number = 0;
  private desktopWindowListenerHost: Window.Window | null = null;
  private lastWindowStatus: Window.WindowStatusType = Window.WindowStatusType.UNDEFINED;

  private readonly windowSizeChangeCallback = (size: Window.Size): void => {
    if (!this.qtInitialized && size.width >= 320 && size.height >= 240) {
      this.publishInitialWindowSizeEnv(size.width, size.height);
    }
  };

  // PC / 2in1 自由窗口点击最大化按钮时，自动切入沉浸式全屏（隐藏标题栏与 Dock 栏），
  // 且保留顶部/底部边缘鼠标悬停自动唤出标题栏与 Dock 栏能力（MaximizePresentation.ENTER_IMMERSIVE）。
  // 出处：harmonyos-guides/application-adaptation-freeform-window & arkts-apis-window-e
  private readonly windowStatusChangeCallback = (status: Window.WindowStatusType): void => {
    const prev = this.lastWindowStatus;
    this.lastWindowStatus = status;
    AppStorage.setOrCreate('stellariumDesktopFullscreen', status === Window.WindowStatusType.FULL_SCREEN);
    const win = this.desktopWindowListenerHost;
    if (win === null || !canIUse('SystemCapability.Window.SessionManager')) {
      return;
    }
    if (status === Window.WindowStatusType.MAXIMIZE && prev !== Window.WindowStatusType.FULL_SCREEN) {
      void win.maximize(Window.MaximizePresentation.ENTER_IMMERSIVE).then(() => {
        hilog.info(LOG_DOMAIN, LOG_TAG, '[window] maximized -> ENTER_IMMERSIVE (hover title & dock enabled)');
      }).catch((err: Error) => {
        hilog.warn(LOG_DOMAIN, LOG_TAG, '[window] ENTER_IMMERSIVE failed: %{public}s', JSON.stringify(err));
      });
    } else if (status === Window.WindowStatusType.FULL_SCREEN) {
      try {
        void win.setTitleAndDockHoverShown(true, true).catch((err: Error) => {
          hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] setTitleAndDockHoverShown skipped: %{public}s', JSON.stringify(err));
        });
      } catch (err) {
        hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] setTitleAndDockHoverShown unsupported on this device');
      }
    }
  };

  private publishInitialWindowSizeEnv(widthPx: number, heightPx: number): void {
    const w = Math.round(widthPx);
    const h = Math.round(heightPx);
    if (!Number.isFinite(w) || !Number.isFinite(h) || w < 320 || h < 240) {
      return;
    }
    try {
      setEnv('STELLARIUM_OHOS_WINDOW_W', w.toString());
      setEnv('STELLARIUM_OHOS_WINDOW_H', h.toString());
      hilog.info(LOG_DOMAIN, LOG_TAG, '[window] published initial OHOS window size %{public}dx%{public}d', w, h);
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[window] setEnv initial window size failed: %{public}s', JSON.stringify(err));
    }
  }

  private syncInitialWindowSizeFromWindow(mainWindow: Window.Window): void {
    try {
      const rect = mainWindow.getWindowProperties().windowRect;
      this.publishInitialWindowSizeEnv(rect.width, rect.height);
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[window] failed to read initial windowRect: %{public}s', JSON.stringify(err));
    }
  }

  private unregisterDesktopWindowListeners(): void {
    if (this.desktopWindowListenerHost === null) {
      return;
    }
    const win = this.desktopWindowListenerHost;
    this.desktopWindowListenerHost = null;
    try {
      win.off('windowSizeChange', this.windowSizeChangeCallback);
    } catch (err) {
      hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] off windowSizeChange failed');
    }
    try {
      win.off('windowStatusChange', this.windowStatusChangeCallback);
    } catch (err) {
      hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] off windowStatusChange failed');
    }
  }

  private registerDesktopWindowListeners(mainWindow: Window.Window): void {
    if (this.desktopWindowListenerHost === mainWindow) {
      return;
    }
    this.unregisterDesktopWindowListeners();
    this.desktopWindowListenerHost = mainWindow;
    try {
      mainWindow.on('windowSizeChange', this.windowSizeChangeCallback);
    } catch (err) {
      hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] on windowSizeChange unavailable');
    }
    if (canIUse('SystemCapability.Window.SessionManager')) {
      try {
        mainWindow.on('windowStatusChange', this.windowStatusChangeCallback);
        hilog.info(LOG_DOMAIN, LOG_TAG, '[window] registered windowStatusChange for ENTER_IMMERSIVE maximize');
      } catch (err) {
        hilog.debug(LOG_DOMAIN, LOG_TAG, '[window] on windowStatusChange unavailable');
      }
    }
  }

  private readonly avoidAreaChangeCallback = (data: WindowAvoidAreaChange): void => {
    if (data.type === Window.AvoidAreaType.TYPE_SYSTEM || data.type === Window.AvoidAreaType.TYPE_CUTOUT) {
      this.publishScreenSafeArea(data.area.topRect.height);
    } else if (data.type === Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.publishNavigationSafeArea(data.area.bottomRect.height);
    }
  };

  // 把导航指示条底部内边距发布给 ArkUI，避免 Dock 被导航条吞掉。
  // 非有限值 / 负值归零。
  private publishNavigationSafeArea(bottomPixels: number): void {
    const bottom = Number.isFinite(bottomPixels) ? Math.max(0, bottomPixels) : 0;
    AppStorage.setOrCreate<number>('stellariumScreenSafeBottomPixels', bottom);
  }

  private isCliCommandName(value: string): boolean {
    return /^[A-Za-z][A-Za-z0-9_]*$/.test(value) && value.length <= 96;
  }

  private readCliString(parameters: Record<string, Object> | undefined, key: string): string {
    if (parameters === undefined) {
      return '';
    }
    const value = parameters[key];
    return typeof value === 'string' ? value : '';
  }

  // 天象卡片点击跳转：从桌面卡片 Want 的 parameters（或嵌套 params JSON）提取 panel/tab，
  // 写入 AppStorage 供主窗口消费并打开对应面板。
  private routeCardWant(want: Want): void {
    AstronomyReminderService.configure(this.context);
    const fallback = AstronomyReminderService.routeFromUri(want.uri ?? '');
    let outer: Record<string, Object> = {};
    if (want.parameters !== undefined && want.parameters !== null) outer = want.parameters;
    let nested: Record<string, Object> = {};
    // 兼容卡片/本地提醒的 `params` 与华为 Push Kit 的平铺参数或 `data` 嵌套 JSON；
    // 任一可选嵌套字段解析失败时绝不提前 return，以免丢弃外层直传的路由键。
    for (const containerKey of ['params', 'data']) {
      try {
        const raw = outer[containerKey];
        if (typeof raw === 'string' && raw.trim().length > 0) {
          const parsed = JSON.parse(raw) as Record<string, Object>;
          if (parsed !== null && !Array.isArray(parsed) && typeof parsed === 'object') {
            for (const k of Object.keys(parsed)) {
              if (nested[k] === undefined) nested[k] = parsed[k];
            }
          }
        } else if (raw !== null && raw !== undefined && !Array.isArray(raw) && typeof raw === 'object') {
          const obj = raw as Record<string, Object>;
          for (const k of Object.keys(obj)) {
            if (nested[k] === undefined) nested[k] = obj[k];
          }
        }
      } catch (_) {}
    }
    const parameters: Record<string, Object> = {};
    for (const key of ['panel', 'tab', 'positionMode', 'eventId', 'kind', 'target', 'eventAt', 'jd', 'observerPlanet', 'landingTitle', 'landingSource']) {
      const value = fallback?.[key] !== undefined ? fallback[key] : (outer[key] !== undefined ? outer[key] : nested[key]);
      if (value !== undefined) parameters[key] = value;
    }
    if (typeof parameters['panel'] !== 'string') {
      const paramKeys = Object.keys(outer).slice(0, 12).join(',');
      if (paramKeys.length > 0) {
        hilog.info(LOG_DOMAIN, LOG_TAG, '[push-route] no panel key in want; outerKeys=%{public}s', paramKeys);
      }
      return;
    }
    const route: Record<string, Object> = {};
    route['panel'] = String(parameters['panel']).trim();
    route['routeId'] = Date.now().toString();
    const rawTab = parameters['tab'];
    const tab = typeof rawTab === 'number' || typeof rawTab === 'string' ? Number(rawTab) : NaN;
    if (Number.isInteger(tab) && tab >= 0 && tab <= 11) route['tab'] = tab;
    const rawPosMode = parameters['positionMode'];
    const posMode = typeof rawPosMode === 'number' || typeof rawPosMode === 'string' ? Number(rawPosMode) : NaN;
    if (Number.isInteger(posMode) && posMode >= 0 && posMode <= 2) route['positionMode'] = posMode;
    for (const key of ['eventId', 'kind', 'target', 'eventAt', 'observerPlanet', 'landingTitle', 'landingSource']) {
      const value = parameters[key];
      if (typeof value === 'string' && value.length <= 512) route[key] = value;
    }
    const jd = parameters['jd'];
    if (typeof jd === 'number' && Number.isFinite(jd) && jd > 0) route['jd'] = jd;
    if (route['eventAt'] === undefined && typeof jd === 'number' && Number.isFinite(jd) && jd > 0) {
      const at = (jd - 2440587.5) * 86400000;
      if (Number.isFinite(new Date(at).getTime())) route['eventAt'] = new Date(Math.round(at)).toISOString();
    }
    hilog.info(LOG_DOMAIN, LOG_TAG, '[push-route] queued panel=%{public}s kind=%{public}s source=%{public}s',
      String(route['panel'] ?? ''), String(route['kind'] ?? ''), String(route['landingSource'] ?? ''));
    const serialized = JSON.stringify(route);
    AppStorage.setOrCreate('stellariumCardRoute', serialized);
    publishPendingCardRoute(serialized);
  }

  private queueCliRequest(want: Want): void {
    const parameters = want.parameters as Record<string, Object> | undefined;
    const commandName = this.readCliString(parameters, 'skyinstrument.cli.command').trim();
    if (commandName.length === 0) {
      return;
    }
    if (!this.isCliCommandName(commandName)) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[cli] rejected invalid command name');
      return;
    }
    const encodedPayload = this.readCliString(parameters, 'skyinstrument.cli.payload');
    let payload = encodedPayload;
    if (encodedPayload.startsWith('__STEL_CLI_PAYLOAD_URI__')) {
      try {
        payload = decodeURIComponent(encodedPayload.substring('__STEL_CLI_PAYLOAD_URI__'.length));
      } catch (error) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, '[cli] rejected malformed percent-encoded payload');
        return;
      }
    } else if (encodedPayload.startsWith('__STEL_CLI_PAYLOAD__')) {
      payload = encodedPayload.substring('__STEL_CLI_PAYLOAD__'.length);
    }
    if (payload.length > 32768) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[cli] rejected payload larger than 32768 bytes');
      return;
    }
    let requestId = this.readCliString(parameters, 'skyinstrument.cli.requestId').trim();
    if (!/^[A-Za-z0-9_.:-]{1,80}$/.test(requestId)) {
      requestId = `cli-${Date.now()}`;
    }
    if (this.cliRequests.some((request: StellariumCliRequest) => request.requestId === requestId)) {
      return;
    }
    if (commandName === 'getPrivacyConsentState') {
      this.finishCliRequest({ commandName, payload, requestId, attempts: 0 }, JSON.stringify({
        ok: true, currentAgreementsAccepted: hasCurrentPrivacyConsent(),
        nativeInitialized: this.qtInitialized,
        foreground: this.isForeground
      }));
      return;
    }
    if (commandName === 'getUiLayout') {
      this.finishCliRequest({ commandName, payload, requestId, attempts: 0 },
        AppStorage.get<string>('stellariumUiLayoutState') ?? JSON.stringify({
          ok: true, ready: false, mode: 'unknown', override: 'auto'
        }));
      return;
    }
    if (commandName === 'getLocationMapState') {
      this.finishCliRequest({ commandName, payload, requestId, attempts: 0 },
        AppStorage.get<string>('stellariumLocationMapState') ?? JSON.stringify({
          ok: true, provider: 'offline', phase: 'ready', observerCoordinateSystem: 'WGS84'
        }));
      return;
    }
    this.cliRequests.push({ commandName: commandName, payload: payload, requestId: requestId, attempts: 0 });
    hilog.info(LOG_DOMAIN, LOG_TAG, '[cli] queued requestId=%{public}s command=%{public}s', requestId, commandName);
    this.drainCliRequests();
  }

  private cliPendingMaxAttempts(commandName: string): number {
    if (commandName === 'captureObservingHero') return 400;
    if (commandName === 'getEclipses' || commandName === 'getPlanetaryTransits' ||
      commandName === 'getEphemeris' ||
      commandName === 'getAltAzCurve' || commandName === 'getLunarElongationCurve' ||
      commandName === 'getPlanetTimeSeries' || commandName === 'getAnnualElevation' ||
      commandName === 'getPlanetPairDistanceCurve' || commandName === 'getPhenomena' ||
      commandName === 'getMoonPhases' || commandName === 'getAstronomyCalendarEvents' ||
      commandName === 'predictLocalOccultations') return 1200;
    return 120;
  }

  private isCliFireAndForget(commandName: string): boolean {
    return commandName === 'dragView' || commandName === 'zoomBy' || commandName === 'zoomStep' ||
      commandName === 'endPinch' || commandName === 'beginSkyGesture' || commandName === 'panBy' || commandName === 'moveToAltAz' ||
      commandName === 'setGyroView' || commandName === 'gyroDiagnostic' ||
      commandName === 'startPanInertia' || commandName === 'stopPanInertia' || commandName === 'playScript';
  }

  private isUiCliCommand(commandName: string): boolean {
    if (commandName === 'startGuide' || commandName === 'guideAction') return true;
    if (commandName === 'setSearchBrowserPage' || commandName === 'selectSearchCategory' || commandName === 'setSearchBrowserFilter') return true;
    if (commandName === 'setAstroTab' || commandName === 'setAstroGroup' || commandName === 'setAstroFilter' || commandName === 'setAstroScroll' || commandName === 'setAstroEclipseMode' || commandName === 'gotoOccultationEvent' || commandName === 'setOccultationFilter' || commandName === 'selectOccultationEvent' || commandName === 'openOccultationDetail' || commandName === 'closeOccultationDetail' || commandName === 'openOccultationMap' || commandName === 'closeOccultationMap' || commandName === 'openOccultationOptions' || commandName === 'closeOccultationOptions' || commandName === 'setOccultationMapFilter' || commandName === 'setOccultationMapLayer' || commandName === 'setOccultationSearch' || commandName === 'setOccultationPredictKind' || commandName === 'setOccultationPredictOptions' || commandName === 'saveSatelliteTransitToCalendar' || commandName === 'setSatelliteTransitAutoSync' || commandName === 'setSatelliteTransitSavedEntry' || commandName === 'recomputeSatelliteTransitSaved' || commandName === 'removeSatelliteTransitSaved' || commandName === 'saveOccultationToCalendar' || commandName === 'setOccultationCalendarAutoLunar' || commandName === 'setOccultationCalendarEntry' || commandName === 'removeOccultationCalendarEntry') return true;
    if (commandName === 'setSatellitePanelGroup' || commandName === 'setSatellitePanelScroll' || commandName === 'setSatellitePanelSection') return true;
    if (commandName === 'setObjectDetailTab') return true;
    if (commandName === 'setObjectModelView') return true;
    if (commandName === 'setObservingTab' || commandName === 'openObservationRecordForm' ||
      commandName === 'openObservationEditForm' || commandName === 'applyObserverLocation') return true;
    if (commandName === 'setOcularsTab' || commandName === 'setOcularsScroll' ||
      commandName === 'openOcularEquipmentEditor' || commandName === 'closeOcularEquipmentEditor') return true;
    return commandName === 'openUiPanel' || commandName === 'openPluginFeature' || commandName === 'previewSatellitePassCard' || commandName === 'closeUiPanel' || commandName === 'backUiPanel' ||
      commandName === 'setLayerTab' || commandName === 'setSkyCultureMakerTab' || commandName === 'setGyroscopeEnabled' || commandName === 'setTelescopeLivePosition' || commandName === 'setLocationMapProvider' || commandName === 'setUiLayoutMode';
  }

  // 协作会话：创建 / 导出（copy 时写剪贴板）。
  private async createCollaborationCli(request: StellariumCliRequest): Promise<void> {
    try {
      let options: CollaborationSessionOptions = {};
      if (request.payload.trim().length > 0) options = JSON.parse(request.payload) as CollaborationSessionOptions;
      const session = createCollaborationSession(command('getSessionState', ''), options);
      const response: Record<string, Object> = {};
      response['ok'] = true;
      response['session'] = session;
      response['preview'] = collaborationPreview(JSON.stringify(session));
      if (request.commandName === 'exportCollaborationSession' && options.copy === true) {
        response['clipboard'] = await writeClipboardText(JSON.stringify(session, null, 2));
      }
      this.finishCliRequest(request, JSON.stringify(response));
    } catch (error) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(error) }));
    }
  }

  // 协作会话：应用到本地引擎（applySessionState）。
  private async applyCollaborationCli(request: StellariumCliRequest): Promise<void> {
    try {
      const nativeState = collaborationNativeState(request.payload);
      const result = JSON.parse(command('applySessionState', nativeState)) as Record<string, Object>;
      result['sessionPreview'] = collaborationPreview(request.payload);
      this.finishCliRequest(request, JSON.stringify(result));
    } catch (error) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(error) }));
    }
  }

  private drainCliRequests(): void {
    if (!this.qtInitialized || this.cliRequests.length === 0) {
      return;
    }
    const request = this.cliRequests[0];
    if (request.inFlight === true) return;
    request.attempts += 1;
    if (request.commandName === 'getHapticState' || request.commandName === 'setHapticEnabled' ||
      request.commandName === 'playHapticFeedback' || request.commandName === 'getCalendarState' ||
      request.commandName === 'setCalendarMonth' || request.commandName === 'selectCalendarDay' ||
      request.commandName === 'selectCalendarEvent' || request.commandName === 'remindCalendarEvent' ||
      request.commandName === 'viewCalendarEvent' || request.commandName === 'getNotificationSubscriptionState' ||
      request.commandName === 'setNotificationSubscription' || request.commandName === 'setNotificationQuietHours' || request.commandName === 'loadMoreCalendarEvents' ||
      request.commandName === 'closeCalendarEvent') {
      if (!hasCurrentPrivacyConsent() || !this.isForeground) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
        return;
      }
      if (request.attempts === 1) {
        AppStorage.setOrCreate('stellariumFeatureCliResult', '');
        AppStorage.setOrCreate('stellariumCliUiEvent', JSON.stringify({
          requestId: request.requestId, commandName: request.commandName, payload: request.payload
        }));
      }
      const result = AppStorage.get<string>('stellariumFeatureCliResult') ?? '';
      if (result.length > 0) {
        const parsed = JSON.parse(result) as Record<string, Object>;
        if (parsed['requestId'] === request.requestId) {
          this.finishCliRequest(request, result);
          return;
        }
      }
      if (request.attempts >= 200) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'UI command timed out' }));
      } else {
        setTimeout(() => this.drainCliRequests(), 80);
      }
      return;
    }
    const notificationCommands = ['getNotificationStatus', 'requestNotificationAuthorization',
      'publishAstronomyNotification', 'cancelAstronomyNotification', 'getAstronomyReminderStatus',
      'getAstronomyReminders', 'scheduleAstronomyReminder', 'cancelAstronomyReminder', 'clearAstronomyReminders'];
    if (notificationCommands.includes(request.commandName)) {
      if (!hasCurrentPrivacyConsent() || !this.isForeground) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
        return;
      }
      request.inFlight = true;
    }
    if (request.commandName === 'getNotificationStatus') {
      AstronomyNotificationService.isEnabled().then((enabled: boolean) => {
        this.finishCliRequest(request, JSON.stringify({ ok: true, enabled: enabled }));
      });
      return;
    }
    if (request.commandName === 'requestNotificationAuthorization') {
      AstronomyNotificationService.requestAuthorization(this.context).then((enabled: boolean) => {
        this.finishCliRequest(request, JSON.stringify({ ok: true, enabled: enabled }));
      });
      return;
    }
    if (request.commandName === 'publishAstronomyNotification') {
      let payload: AstronomyNotificationPayload;
      try {
        payload = JSON.parse(request.payload) as AstronomyNotificationPayload;
      } catch (error) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'payload must be notification JSON' }));
        return;
      }
      AstronomyNotificationService.publish(payload, this.context.abilityInfo.bundleName).then((published: boolean) => {
        this.finishCliRequest(request, JSON.stringify({ ok: published, published: published }));
      });
      return;
    }
    if (request.commandName === 'cancelAstronomyNotification') {
      const id = Number(request.payload.trim());
      if (request.payload.trim().length === 0 || !Number.isInteger(id) || id < 0) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'notification id must be a non-negative integer' }));
        return;
      }
      AstronomyNotificationService.cancel(id).then((cancelled: boolean) => {
        this.finishCliRequest(request, JSON.stringify({ ok: cancelled, cancelled: cancelled ? id : -1 }));
      });
      return;
    }
    if (request.commandName === 'getAstronomyReminderStatus') {
      AstronomyReminderService.status().then((status) => {
        this.finishCliRequest(request, JSON.stringify(status));
      });
      return;
    }
    if (request.commandName === 'getAstronomyReminders') {
      let diagnostics = false;
      const raw = request.payload.trim();
      try {
        if (raw === 'diagnostics') diagnostics = true;
        else if (raw.length > 0) {
          const options: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
          if (options === null || Array.isArray(options) || typeof options !== 'object' ||
            typeof options['diagnostics'] !== 'boolean' || Object.keys(options).length !== 1) {
            throw new Error('expected diagnostics or {"diagnostics":true/false}');
          }
          diagnostics = options['diagnostics'] === true;
        }
      } catch (error) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected diagnostics or {"diagnostics":true/false}' }));
        return;
      }
      AstronomyReminderService.list(diagnostics, (): boolean => this.isForeground && hasCurrentPrivacyConsent()).then((result) => {
        if (!this.isForeground || !hasCurrentPrivacyConsent()) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
          return;
        }
        this.finishCliRequest(request, JSON.stringify(result));
      }).catch((error: Error) => {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: error.message }));
      });
      return;
    }
    if (request.commandName === 'scheduleAstronomyReminder') {
      let payload: AstronomyReminderRequest;
      try {
        payload = JSON.parse(request.payload) as AstronomyReminderRequest;
      } catch (error) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'payload must be reminder JSON' }));
        return;
      }
      this.loadReminderPreferences().then((saved: NotificationPreferenceSnapshot) => {
        if ((payload.reminderType === undefined || payload.reminderType === 'calendar') &&
          payload.leadMinutes === undefined && payload.eventAt !== undefined) payload.leadMinutes = saved.passLeadMinutes;
        return AstronomyReminderService.schedule(payload, this.context.abilityInfo.bundleName, saved,
          (): boolean => this.isForeground && hasCurrentPrivacyConsent());
      }).then((result) => {
        this.finishCliRequest(request, JSON.stringify(result));
      }).catch((error: Error) => {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: error.message }));
      });
      return;
    }
    if (request.commandName === 'scheduleNextSolarTermReminder') {
      if (!hasCurrentPrivacyConsent() || !this.isForeground) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
        return;
      }
      request.inFlight = true;
      void this.scheduleRealSolarTerm(request);
      return;
    }
    if (request.commandName === 'cancelAstronomyReminder') {
      const reminderId = Number(request.payload.trim());
      AstronomyReminderService.cancel(reminderId).then((result) => {
        this.finishCliRequest(request, JSON.stringify(result));
      });
      return;
    }
    if (request.commandName === 'clearAstronomyReminders') {
      AstronomyReminderService.cancelAll().then((result) => {
        this.finishCliRequest(request, JSON.stringify(result));
      });
      return;
    }
    if (request.commandName === 'getFormSnapshot') {
      if (request.attempts > 1) return;
      readAstronomyCard(this.context).then((snapshot) => {
        this.finishCliRequest(request, JSON.stringify({ ok: true, snapshot: snapshot }));
      }).catch((error: Error) => {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: error.message }));
      });
      return;
    }
    if (request.commandName === 'refreshFormSnapshot') {
      if (!hasCurrentPrivacyConsent() || !this.isForeground) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
        return;
      }
      let response: Record<string, Object>;
      try {
        response = JSON.parse(command('getTonightEvents', '')) as Record<string, Object>;
      } catch (error) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'astronomy calculation failed' }));
        return;
      }
      if (response['pending'] === true && request.attempts < 120) {
        setTimeout(() => this.drainCliRequests(), 80);
        return;
      }
      if (response['ok'] !== true || response['tonight'] === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'astronomy data is not ready' }));
        return;
      }
      publishAstronomyCard(this.context, response['tonight'] as CardTonightData).then((result) => {
        this.finishCliRequest(request, JSON.stringify({ ok: true, snapshot: result.snapshot,
          updatedForms: result.updatedForms, failedForms: result.failedForms }));
      }).catch((error: Error) => {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: error.message }));
      });
      return;
    }
    if (request.commandName.includes('Collaboration') && (!hasCurrentPrivacyConsent() || !this.isForeground)) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'privacy consent and foreground are required' }));
      return;
    }
    if (request.commandName === 'getCollaborationState') {
      this.finishCliRequest(request, JSON.stringify({
        ok: true, systemContinuation: false, cloudSync: false, liveCollaboration: false,
        fileTransfer: true, sessionSchemaVersion: 2,
        ui: AppStorage.get<string>('stellariumCollaborationUi') ?? '{}'
      }));
      return;
    }
    if (request.commandName === 'createCollaborationSession' || request.commandName === 'exportCollaborationSession') {
      if (request.attempts > 1) return;
      void this.createCollaborationCli(request);
      return;
    }
    if (request.commandName === 'previewCollaborationSession' || request.commandName === 'importCollaborationSession') {
      this.finishCliRequest(request, JSON.stringify(collaborationPreview(request.payload)));
      return;
    }
    if (request.commandName === 'applyCollaborationSession') {
      if (request.attempts > 1) return;
      void this.applyCollaborationCli(request);
      return;
    }
    if (request.commandName === 'getAppFilingInfo') {
      this.finishCliRequest(request, JSON.stringify({ ok: true, type: 'app', number: APP_ICP_FILING_NUMBER, verificationUrl: APP_ICP_FILING_URL }));
      return;
    }
    if (request.commandName === 'copyTextToClipboard') {
      if (request.attempts > 1) return;
      writeClipboardText(request.payload).then((result) => {
        this.finishCliRequest(request, JSON.stringify(result));
      });
      return;
    }
    if (request.commandName === 'getGuideState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumGuideState') ??
        '{"ok":true,"state":{"active":false,"phase":"idle"},"initialized":false}');
      return;
    }
    if (request.commandName === 'getSearchBrowserState') {
      const state = JSON.parse(AppStorage.get<string>('stellariumSearchBrowserState') ??
        JSON.stringify({ ok: false, error: 'search browser has not loaded' })) as Record<string, Object>;
      state['scrollY'] = AppStorage.get<number>('stellariumSearchBrowserScrollY') ?? 0;
      this.finishCliRequest(request, JSON.stringify(state));
      return;
    }
    if (request.commandName === 'getAstroPanelState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumAstroPanelState') ??
        JSON.stringify({ ok: false, error: 'astronomy panel has not loaded' }));
      return;
    }
    if (request.commandName === 'getObservingListState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumObservingListState') ??
        JSON.stringify({ ok: false, error: 'observing list has not loaded' }));
      return;
    }
    // 「当前面板」只读回读：openUiPanel / closeUiPanel 只回 accepted，断言需要读这一条。
    if (request.commandName === 'getUiPanelState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumUiPanelState') ??
        JSON.stringify({ ok: false, error: 'main window has not loaded' }));
      return;
    }
    if (request.commandName === 'getSatellitePanelState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumSatellitePanelState') ??
        JSON.stringify({ ok: false, error: 'satellite panel has not loaded' }));
      return;
    }
    if (request.commandName === 'getObjectModelView') {
      const model = JSON.parse(AppStorage.get<string>('stellariumObjectModelView') ??
        JSON.stringify({ ok: false, error: 'model has not rendered' })) as Record<string, Object>;
      model['detailScrollY'] = AppStorage.get<number>('stellariumObjectDetailScrollY') ?? 0;
      this.finishCliRequest(request, JSON.stringify(model));
      return;
    }
    // 观测记录导出：宿主张开面板/装配地点快照并写固定缓存路径，回包带 path+bytes。
    if (request.commandName === 'exportObservingJson') {
      if (request.attempts === 1) {
        AppStorage.setOrCreate('stellariumObservingExportState', '');
        AppStorage.setOrCreate('stellariumCliUiEvent', JSON.stringify({
          requestId: request.requestId, commandName: request.commandName, payload: request.payload
        }));
      }
      const state = AppStorage.get<string>('stellariumObservingExportState') ?? '';
      if (state.length > 0) {
        try {
          const parsed = JSON.parse(state) as Record<string, Object>;
          if (parsed['requestId'] === request.requestId) {
            this.finishCliRequest(request, state);
            return;
          }
        } catch (_error) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid export state' }));
          return;
        }
      }
      if (request.attempts >= 400) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'export timed out' }));
      } else {
        setTimeout(() => this.drainCliRequests(), 80);
      }
      return;
    }
    // 观测记录分享图导出：宿主渲染 PNG 到固定缓存路径，回包带 path+bytes（不弹分享面板）。
    if (request.commandName === 'exportObservingShareCard') {
      if (request.attempts === 1) {
        AppStorage.setOrCreate('stellariumObservingShareState', '');
        AppStorage.setOrCreate('stellariumCliUiEvent', JSON.stringify({
          requestId: request.requestId, commandName: request.commandName, payload: request.payload
        }));
      }
      const state = AppStorage.get<string>('stellariumObservingShareState') ?? '';
      if (state.length > 0) {
        try {
          const parsed = JSON.parse(state) as Record<string, Object>;
          if (parsed['requestId'] === request.requestId) {
            this.finishCliRequest(request, state);
            return;
          }
        } catch (_error) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid share state' }));
          return;
        }
      }
      if (request.attempts >= 500) {
        // 500 × 80 ms = 40 s，比宿主 35 s 分享看门狗多留 5 s，避免 CLI 先于宿主收口。
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'share render timed out' }));
      } else {
        setTimeout(() => this.drainCliRequests(), 80);
      }
      return;
    }
    if (this.isUiCliCommand(request.commandName)) {
      const value = request.payload.trim();
      if (request.commandName === 'setSearchBrowserPage' && !['browse', 'categories', 'root', 'visibility', 'instrument'].includes(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected browse, categories, root, visibility, instrument' }));
        return;
      }
      if (request.commandName === 'selectSearchCategory') {
        const state = JSON.parse(AppStorage.get<string>('stellariumSearchBrowserState') ?? '{}') as Record<string, Object>;
        const categories = state['categories'] as Array<Record<string, Object>> | undefined;
        if (!categories?.some((category: Record<string, Object>) => category['code'] === value)) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'unknown category; open search browser first' }));
          return;
        }
      }
      if (request.commandName === 'setSearchBrowserFilter' &&
        !/^(visibility\|(all|above|good)|instrument\|(all|naked|binocular|telescope))$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid search filter' }));
        return;
      }
      if (request.commandName === 'setAstroScroll' &&
        (value.length === 0 || !Number.isFinite(Number(value)) || Number(value) < 0)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected non-negative scroll offset' }));
        return;
      }
      if (request.commandName === 'setAstroFilter' &&
        !/^(period\|(evening|midnight|morning|night)|altitude\|(0|10|20|30|45)|magnitude\|(4|6|8|10)|direction\|(all|north|east|south|west))$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid tonight filter key or value' }));
        return;
      }
      if ((request.commandName === 'setAstroTab' && !/^(?:[0-9]|1[01])$/.test(value)) ||
        (request.commandName === 'setAstroGroup' && !/^[0-2]$/.test(value))) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected tab 0..11 or group 0..2' }));
        return;
      }
      if (request.commandName === 'setAstroEclipseMode' && !/^[0-4]$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected eclipse mode 0..2 (3/4 deprecated aliases)' }));
        return;
      }
      if (request.commandName === 'selectOccultationEvent' && !/^(first|next|prev|occl:.+)$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected first, next, prev or occultation event id' }));
        return;
      }
      if (request.commandName === 'openOccultationDetail' && !/^(|selected|first|next|prev|occl:.+)$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected empty, selected, first, next, prev or occultation event id' }));
        return;
      }
      if (request.commandName === 'setOccultationMapFilter' && !/^(all|solar|lunar|planet|asteroid|selected)$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected all, solar, lunar, planet, asteroid or selected' }));
        return;
      }
      if (request.commandName === 'setOccultationSearch') {
        const fields = value.split(';')
        for (let fi = 0; fi < fields.length; fi++) {
          const kv = fields[fi].split('=')
          if (kv.length !== 2 || !['satellites', 'targets', 'radius', 'days', 'minAlt', 'localVisible', 'custom'].includes(kv[0])) {
            this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected field=value pairs for satellites/targets/radius/days/minAlt/localVisible/custom' }))
            return
          }
        }
      }
      if (request.commandName === 'setOccultationMapLayer' && !/^(centerline|centerlines|bounds|uncertainty|daynight|day-night)$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected centerline, bounds, uncertainty or dayNight' }));
        return;
      }
      if (request.commandName === 'setOccultationPredictKind' &&
        !/^(moon|planet|asteroid|lunar|lunar-planet|planet-satellite|lunar-occultation|lunar-planet-occultation|planet-star-occultation|planet-satellite-occultation|asteroid-occultation)$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected moon, planet or asteroid (legacy lunar/lunar-planet/planet-satellite accepted)' }));
        return;
      }
      if (request.commandName === 'setOccultationPredictOptions') {
        const fields = value.split(';')
        for (let fi = 0; fi < fields.length; fi++) {
          const kv = fields[fi].split('=')
          if (kv.length !== 2 || !['days', 'mag', 'magLimit', 'minAlt', 'maxSunAlt', 'maxDistanceKm', 'minDurationSec', 'minDiameterKm', 'minDropMag', 'localVisible', 'query', 'objectQuery', 'occulter', 'targetType'].includes(kv[0])) {
            this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected field=value pairs for days/magLimit/minAlt/maxSunAlt/maxDistanceKm/minDurationSec/minDiameterKm/minDropMag/localVisible/occulter/targetType' }));
            return
          }
          if (kv[0] === 'occulter' && !/^(moon|planet|asteroid|lunar|lunar-planet|planet-satellite)$/.test(kv[1].trim().toLowerCase())) {
            this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'occulter expected moon, planet or asteroid' }));
            return
          }
          if (kv[0] === 'targetType' && !/^(star|planet|satellite)$/.test(kv[1].trim().toLowerCase())) {
            this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'targetType expected star, planet or satellite' }));
            return
          }
        }
      }
      if (request.commandName === 'gotoOccultationEvent' &&
        !/^(first|occl:[^|]+|[0-9]+(\.[0-9]+)?)(\|local)?$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected first, occ event id or positive JD, optionally |local' }));
        return;
      }
      if (request.commandName === 'setOccultationFilter' &&
        !/^(all|localVisible|local-visible|kind\|(all|lunar-occultation|lunar-planet-occultation|planet-star-occultation|planet-satellite-occultation|asteroid-occultation|lunar|lunar-planet|planet-star|planet-satellite|asteroid))$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected all, localVisible or kind|all|lunar-occultation|lunar-planet-occultation|planet-star-occultation|planet-satellite-occultation|asteroid-occultation' }));
        return;
      }
      if (request.commandName === 'setSatelliteTransitAutoSync' &&
        !/^(on|off|true|false|1|0)$/.test(value.toLowerCase())) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected on or off' }));
        return;
      }
      if (request.commandName === 'setSatelliteTransitSavedEntry') {
        const parts = value.split('|');
        if (parts.length !== 3 || parts[0].trim().length === 0 ||
          !['include', 'autoUpdate', 'autoupdate'].includes(parts[1].trim()) ||
          !/^(on|off|true|false|1|0)$/.test(parts[2].trim().toLowerCase())) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected entryId|include|on|off or entryId|autoUpdate|on|off' }));
          return;
        }
      }
      if (request.commandName === 'recomputeSatelliteTransitSaved' && value.length === 0) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected auto, first or entryId' }));
        return;
      }
      if (request.commandName === 'removeSatelliteTransitSaved' && value.length === 0) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected entryId' }));
        return;
      }
      if (request.commandName === 'setOccultationCalendarAutoLunar' &&
        !/^(on|off|true|false|1|0)$/.test(value.toLowerCase())) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected on or off' }));
        return;
      }
      if (request.commandName === 'setOccultationCalendarEntry') {
        const parts = value.split('|');
        if (parts.length !== 3 || parts[0].trim().length === 0 ||
          parts[1].trim().toLowerCase() !== 'include' ||
          !/^(on|off|true|false|1|0)$/.test(parts[2].trim().toLowerCase())) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected entryId|include|on|off' }));
          return;
        }
      }
      if (request.commandName === 'removeOccultationCalendarEntry' && value.length === 0) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected entryId' }));
        return;
      }
      if (request.commandName === 'setOcularsTab' && !/^[0-5]$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected oculars tab 0..5' }));
        return;
      }
      if (request.commandName === 'setOcularsScroll' &&
        (value.length === 0 || !Number.isFinite(Number(value)) || Number(value) < 0)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected non-negative scroll offset' }));
        return;
      }
      if (request.commandName === 'openOcularEquipmentEditor' &&
        !/^(ocular|lens|ccd|telescope)(\|-?\d{1,4})?$/.test(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected kind or kind|index' }));
        return;
      }
      if (request.commandName === 'setSatellitePanelSection' &&
        !['main', 'settings', 'sources', 'imports', 'display', 'countdown', 'diagnostics'].includes(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'unknown satellite section' }));
        return;
      }
      if (request.commandName === 'setSatellitePanelScroll' &&
        (value.length === 0 || !Number.isFinite(Number(value)) || Number(value) < 0)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected non-negative scroll offset' }));
        return;
      }
      if (request.commandName === 'setObjectDetailTab' && !['0', '1', '2', '3'].includes(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected tab index 0..3' }));
        return;
      }
      if (request.commandName === 'setObservingTab' &&
        !['plan', 'records', 'tonight'].includes(value)) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected plan, records or tonight' }));
        return;
      }
      if (request.commandName === 'applyObserverLocation') {
        const parts = value.split('|');
        if (parts.length !== 4 || !Number.isFinite(Number(parts[1])) || !Number.isFinite(Number(parts[2])) ||
          !Number.isFinite(Number(parts[3]))) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected name|lat|lon|alt' }));
          return;
        }
      }
      if (request.commandName === 'setObjectModelView' && !['reset', 'open', 'immersive', 'close'].includes(value)) {
        const parts = value.split('|');
        if (parts.length !== 2 || parts.some((part: string) => part.trim().length === 0 ||
          !Number.isFinite(Number(part)) || Math.abs(Number(part)) > 1000)) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected open, immersive, close, reset, or dx|dy (finite, <=1000)' }));
          return;
        }
      }
      const response = request.commandName === 'openUiPanel' && value.length === 0
        ? JSON.stringify({ ok: false, error: 'panel name is required' })
        : request.commandName === 'previewSatellitePassCard'
          ? JSON.stringify({ ok: true, accepted: true, preview: true })
          : request.commandName === 'setTelescopeLivePosition' && !['1', 'true', 'on', '0', 'false', 'off'].includes(value.toLowerCase())
            ? JSON.stringify({ ok: false, error: 'expected on or off' })
            : request.commandName === 'setTelescopeLivePosition'
              ? JSON.stringify({ ok: true, accepted: true, enabled: ['1', 'true', 'on'].includes(value.toLowerCase()) })
              : JSON.stringify({ ok: true, accepted: true, panel: value });
      this.finishCliRequest(request, response);
      return;
    }
    if (request.commandName === 'getOccultationMapState' || request.commandName === 'getOccultationEvents' ||
      request.commandName === 'getOccultationEvent' || request.commandName === 'computeOccultationLocal') {
      this.handleOccultationQueryCli(request);
      return;
    }
    let rawResponse = '';
    try {
      rawResponse = command(request.commandName, request.payload);
    } catch (err) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(err) }));
      return;
    }
    let response: Record<string, Object> = {};
    try {
      response = JSON.parse(rawResponse) as Record<string, Object>;
    } catch (err) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid native response' }));
      return;
    }
    if (response['pending'] === true) {
      if (this.isCliFireAndForget(request.commandName)) {
        this.finishCliRequest(request, JSON.stringify({ ok: true, accepted: true, pending: true }));
        return;
      }
      // The sky-hero capture renders warm-up frames so star chunks / DSO tiles
      // can load; the sliced astro/calendar jobs can run for up to ~90 s before
      // native reports done, so keep polling instead of timing out at ~10 s.
      const maxAttempts = this.cliPendingMaxAttempts(request.commandName);
      if (request.attempts < maxAttempts) {
        setTimeout(() => this.drainCliRequests(), 80);
        return;
      }
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'command timeout', pending: true }));
      return;
    }
    this.finishCliRequest(request, rawResponse);
  }

  private parseOccultationQueryPayload(payload: string): OccultationEventQuery | undefined {
    const query: OccultationEventQuery = {};
    const text = payload.trim();
    if (text.length === 0) return query;
    try {
      const parsed = JSON.parse(text) as Record<string, Object>;
      if (parsed['fromJd'] !== undefined) {
        const value = Number(parsed['fromJd']);
        if (!Number.isFinite(value) || value <= 0) return undefined;
        query.fromJd = value;
      }
      if (parsed['toJd'] !== undefined) {
        const value = Number(parsed['toJd']);
        if (!Number.isFinite(value) || value <= 0) return undefined;
        query.toJd = value;
      }
      if (query.fromJd !== undefined && query.toJd !== undefined && query.toJd < query.fromJd) return undefined;
      if (parsed['kinds'] !== undefined) {
        const rawKinds = parsed['kinds'];
        if (!Array.isArray(rawKinds)) return undefined;
        const kinds: Array<string> = [];
        for (let i = 0; i < rawKinds.length; i++) kinds.push(String(rawKinds[i]));
        query.kinds = kinds;
      }
      if (parsed['observerPlanet'] !== undefined) query.observerPlanet = String(parsed['observerPlanet']);
      if (parsed['localVisibleOnly'] !== undefined) query.localVisibleOnly = parsed['localVisibleOnly'] === true;
      if (parsed['limit'] !== undefined) {
        const limit = Number(parsed['limit']);
        if (!Number.isFinite(limit) || limit <= 0) return undefined;
        query.limit = Math.floor(limit);
      }
      const latRaw = parsed['lat'] !== undefined ? parsed['lat'] : parsed['latitude'];
      const lonRaw = parsed['lon'] !== undefined ? parsed['lon'] : parsed['longitude'];
      if (latRaw !== undefined || lonRaw !== undefined) {
        const lat = Number(latRaw);
        const lon = Number(lonRaw);
        if (!Number.isFinite(lat) || lat < -90 || lat > 90 || !Number.isFinite(lon) || lon < -180 || lon > 180) return undefined;
        query.latitude = lat;
        query.longitude = lon;
      }
      if (parsed['altKm'] !== undefined) {
        const alt = Number(parsed['altKm']);
        if (!Number.isFinite(alt) || alt < -0.5 || alt > 20) return undefined;
        query.altKm = alt;
      }
      if (parsed['travelRadiusKm'] !== undefined) {
        const radius = Number(parsed['travelRadiusKm']);
        if (!Number.isFinite(radius) || radius < 0) return undefined;
        query.travelRadiusKm = radius;
      }
      if (parsed['satellites'] !== undefined) {
        const rawSatellites = parsed['satellites'];
        if (!Array.isArray(rawSatellites)) return undefined;
        const satellites: Array<string> = [];
        for (let i = 0; i < rawSatellites.length; i++) satellites.push(String(rawSatellites[i]));
        query.satellites = satellites;
      }
      if (parsed['targets'] !== undefined) {
        const rawTargets = parsed['targets'];
        if (!Array.isArray(rawTargets)) return undefined;
        const targets: Array<string> = [];
        for (let i = 0; i < rawTargets.length; i++) targets.push(String(rawTargets[i]));
        query.targets = targets;
      }
      return query;
    } catch (_err) {
      return undefined;
    }
  }

  private normalizeOccultationKind(raw: string): string {
    const clean = raw.trim().toLowerCase();
    if (clean === 'solar') return 'solar-eclipse';
    if (clean === 'lunar') return 'lunar-eclipse';
    if (clean === 'planetary-transit' || clean === 'transit') return 'planetary-transit';
    if (clean === 'planet-star' || clean === 'planet-star-occultation') return 'planet-star-occultation';
    return clean;
  }

  private parseNativeCommand(commandName: string, payload: string): Record<string, Object> | undefined {
    try {
      const raw = command(commandName, payload);
      return JSON.parse(raw) as Record<string, Object>;
    } catch (_err) {
      return undefined;
    }
  }

  private waitNativePending(request: StellariumCliRequest, response: Record<string, Object>): boolean {
    if (response['pending'] !== true) return false;
    if (request.attempts < 1200) {
      setTimeout(() => this.drainCliRequests(), 80);
    } else {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'command timeout', pending: true }));
    }
    return true;
  }

  private findSingleOccultationEvent(events: Array<OccultationEvent>, singleJd: number,
    singleEventId: string): OccultationEvent | undefined {
    if (singleEventId.length > 0) {
      for (let i = 0; i < events.length; i++) {
        if (events[i].id === singleEventId) return events[i];
      }
      // Satellite event ids encode the nearest-corridor-point time; a re-query
      // without a site may pick a slightly different point along the same pass.
      if (singleEventId.indexOf(':satellite-') >= 0) {
        const satParts = singleEventId.split(':');
        const satId = satParts.length === 5 ? satParts[3] : '';
        let bestSat: OccultationEvent | undefined = undefined;
        let bestDelta = 1e9;
        for (let i = 0; i < events.length; i++) {
          if (events[i].satelliteId !== satId) continue;
          const delta = Math.abs(events[i].jdUtc - singleJd);
          if (delta < bestDelta && delta < 0.05) {
            bestDelta = delta;
            bestSat = events[i];
          }
        }
        if (bestSat !== undefined) return bestSat;
      }
    }
    let best: OccultationEvent | undefined = undefined;
    let bestDelta = 1e9;
    for (let i = 0; i < events.length; i++) {
      const delta = Math.abs(events[i].jdUtc - singleJd);
      if (delta < bestDelta) {
        bestDelta = delta;
        best = events[i];
      }
    }
    return best !== undefined && bestDelta <= 0.05 ? best : undefined;
  }

  private finishOccultationEventList(request: StellariumCliRequest, events: Array<OccultationEvent>,
    query: OccultationEventQuery, singleJd: number, singleEventId: string, responseKind: string,
    months: number, unsupportedKinds: Array<string>): void {
    const filtered = this.occultationEvents.query(events, query);
    if (singleJd > 0) {
      const best = this.findSingleOccultationEvent(filtered, singleJd, singleEventId);
      if (best === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'event not found', eventId: singleEventId }));
        return;
      }
      this.finishCliRequest(request, JSON.stringify({
        ok: true, requestId: request.requestId, generatedAt: new Date().toISOString(),
        event: best, eventId: best.id
      }));
      return;
    }
    const out: Record<string, Object> = {};
    out['ok'] = true;
    out['requestId'] = request.requestId;
    out['generatedAt'] = new Date().toISOString();
    out['kind'] = responseKind;
    out['months'] = months;
    out['events'] = filtered;
    out['count'] = filtered.length;
    if (unsupportedKinds.length > 0) out['unsupportedKinds'] = unsupportedKinds;
    this.finishCliRequest(request, JSON.stringify(out));
  }

  private handleOccultationQueryCli(request: StellariumCliRequest): void {
    if (request.commandName === 'getOccultationMapState') {
      this.finishCliRequest(request, AppStorage.get<string>('stellariumOccultationMapState') ??
        JSON.stringify({ ok: false, error: 'occultation map state has not loaded' }));
      return;
    }
    if (request.commandName === 'computeOccultationLocal') {
      let kind = '';
      let jd = NaN;
      let lat = NaN;
      let lon = NaN;
      let eventId = '';
      let satelliteId = '';
      let target = '';
      let planet = '';
      let altKm = NaN;
      try {
        const parsed = JSON.parse(request.payload) as Record<string, Object>;
        kind = String(parsed['kind'] ?? '').trim().toLowerCase();
        jd = Number(parsed['jd'] ?? NaN);
        lat = Number(parsed['lat'] ?? parsed['latitude'] ?? NaN);
        lon = Number(parsed['lon'] ?? parsed['longitude'] ?? NaN);
        eventId = String(parsed['eventId'] ?? '');
        satelliteId = String(parsed['satelliteId'] ?? parsed['occulter'] ?? '');
        target = String(parsed['target'] ?? parsed['targetKind'] ?? '').trim().toLowerCase();
        planet = String(parsed['planet'] ?? '').trim();
        altKm = Number(parsed['altKm'] ?? NaN);
        if (!Number.isFinite(altKm) && Number.isFinite(Number(parsed['altitudeM']))) {
          altKm = Number(parsed['altitudeM']) / 1000;
        }
      } catch (_err) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected JSON with kind, jd, lat and lon' }));
        return;
      }
      if (kind.length === 0 && eventId.length > 0) {
        if (eventId.indexOf(':lunar-eclipse:') >= 0) kind = 'lunar-eclipse';
        else if (eventId.indexOf(':solar-eclipse:') >= 0) kind = 'solar-eclipse';
        else if (eventId.indexOf(':planetary-transit:') >= 0) kind = 'planetary-transit';
        else if (eventId.indexOf(':satellite-solar-transit:') >= 0) kind = 'satellite-solar-transit';
        else if (eventId.indexOf(':satellite-lunar-transit:') >= 0) kind = 'satellite-lunar-transit';
        else if (eventId.indexOf(':satellite-planet-transit:') >= 0) kind = 'satellite-planet-transit';
        else if (eventId.indexOf(':lunar-planet-occultation:') >= 0) kind = 'lunar-planet-occultation';
        else if (eventId.indexOf(':lunar-occultation:') >= 0) kind = 'lunar-occultation';
        else if (eventId.indexOf(':planet-satellite-occultation:') >= 0) kind = 'planet-satellite-occultation';
        else if (eventId.indexOf(':planet-star-occultation:') >= 0) kind = 'planet-star-occultation';
        else if (eventId.indexOf(':asteroid-occultation:') >= 0) kind = 'asteroid-occultation';
      }
      const siteValid = Number.isFinite(lat) && lat >= -90 && lat <= 90 && Number.isFinite(lon) && lon >= -180 && lon <= 180;
      const isSatellite = kind === 'satellite-solar-transit' || kind === 'satellite-lunar-transit' ||
        kind === 'satellite-planet-transit' || kind === 'satellite' || eventId.indexOf(':satellite-') >= 0;
      const isPlanetaryTransit = kind === 'planetary-transit' || kind === 'transit' ||
        eventId.indexOf(':planetary-transit:') >= 0;
      if (isPlanetaryTransit && siteValid) {
        if (!Number.isFinite(jd) || jd <= 0) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'positive jd is required for planetary transit local recompute' }));
          return;
        }
        const nativeBody: Record<string, Object> = { 'jd': jd, 'lat': lat, 'lon': lon };
        if (eventId.length > 0) nativeBody['eventId'] = eventId;
        if (planet.length > 0) nativeBody['planet'] = planet;
        const response = this.parseNativeCommand('computePlanetaryTransitLocal', JSON.stringify(nativeBody));
        if (response === undefined) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'planetary transit local recompute failed' }));
          return;
        }
        if (this.waitNativePending(request, response)) return;
        if (response['ok'] === true) {
          if (typeof response['eventId'] !== 'string' || response['eventId'].length === 0) {
            const planetKey = String(response['planet'] ?? planet ?? 'planet').trim().toLowerCase();
            response['eventId'] = eventId.length > 0 ? eventId
              : 'occl:planetary-transit:sun:' + planetKey + ':' + occultationUtcToken(jd);
          }
          response['eventKind'] = 'planetary-transit';
          response['localRecompute'] = true;
        }
        this.finishCliRequest(request, JSON.stringify(response));
        return;
      }
      const isForecast = kind === 'lunar-occultation' || kind === 'lunar-planet-occultation' ||
        kind === 'asteroid-occultation' || kind === 'planet-satellite-occultation' ||
        kind === 'planet-star-occultation' ||
        eventId.indexOf(':lunar-occultation:') >= 0 || eventId.indexOf(':lunar-planet-occultation:') >= 0 ||
        eventId.indexOf(':asteroid-occultation:') >= 0 || eventId.indexOf(':planet-satellite-occultation:') >= 0 ||
        eventId.indexOf(':planet-star-occultation:') >= 0;
      if ((isSatellite || isForecast) && siteValid) {
        if (isSatellite) {
          const nativeBody: Record<string, Object> = {};
          if (eventId.length > 0) nativeBody['eventId'] = eventId;
          if (satelliteId.length > 0) nativeBody['satelliteId'] = satelliteId;
          if (target.length > 0) nativeBody['target'] = target;
          if (Number.isFinite(jd) && jd > 0) nativeBody['jd'] = jd;
          nativeBody['latitude'] = lat;
          nativeBody['longitude'] = lon;
          if (Number.isFinite(altKm)) nativeBody['altKm'] = altKm;
          const response = this.parseNativeCommand('computeSatelliteTransitLocal', JSON.stringify(nativeBody));
          if (response === undefined) {
            this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'satellite local recompute failed' }));
            return;
          }
          if (this.waitNativePending(request, response)) return;
          if (response['ok'] === true) {
            if (typeof response['eventId'] !== 'string' || response['eventId'].length === 0) {
              const k = target === 'moon' ? 'satellite-lunar-transit' : 'satellite-solar-transit';
              response['eventId'] = eventId.length > 0 ? eventId : ('occl:' + k + ':' + (target === 'moon' ? 'moon' : 'sun') + ':' +
                satelliteId + ':' + occultationUtcToken(Number(response['maxJd'] ?? jd)));
            }
            response['localRecompute'] = true;
            if (response['eventKind'] === undefined) {
              response['eventKind'] = target === 'moon' ? 'satellite-lunar-transit' : 'satellite-solar-transit';
            }
          }
          this.finishCliRequest(request, JSON.stringify(response));
          return;
        }
        const forecastBody: Record<string, Object> = { 'eventId': eventId, 'latitude': lat, 'longitude': lon };
        if (Number.isFinite(altKm)) { forecastBody['altKm'] = altKm; forecastBody['altitudeM'] = altKm * 1000; }
        const response = this.parseNativeCommand('computeOccultationForecastLocal',
          JSON.stringify(forecastBody));
        if (response === undefined) {
          this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'occultation forecast local recompute failed' }));
          return;
        }
        if (this.waitNativePending(request, response)) return;
        this.finishCliRequest(request, JSON.stringify(response));
        return;
      }
      const nativeKind = kind === 'lunar' || kind === 'lunar-eclipse' ? 'lunar'
        : (kind === 'solar' || kind === 'solar-eclipse' ? 'solar' : '');
      if (nativeKind.length === 0 || !Number.isFinite(jd) || jd <= 0 || !siteValid) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected kind solar|lunar|satellite-*|lunar-occultation|lunar-planet-occultation|asteroid-occultation|planet-satellite-occultation, positive jd, lat -90..90, lon -180..180' }));
        return;
      }
      let raw = '';
      try {
        raw = command('getEclipseAtLocation', JSON.stringify({ kind: nativeKind, jd: jd, lat: lat, lon: lon }));
      } catch (err) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(err) }));
        return;
      }
      let response: Record<string, Object> = {};
      try {
        response = JSON.parse(raw) as Record<string, Object>;
      } catch (_err) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid native response' }));
        return;
      }
      if (response['pending'] === true) {
        if (request.attempts < 120) {
          setTimeout(() => this.drainCliRequests(), 80);
          return;
        }
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'command timeout', pending: true }));
        return;
      }
      if (response['ok'] === true) {
        const kindName = nativeKind === 'lunar' ? 'lunar-eclipse' : 'solar-eclipse';
        const targetKey = nativeKind === 'lunar' ? 'moon' : 'sun';
        const occulter = nativeKind === 'lunar' ? 'earth-shadow' : 'moon';
        response['eventId'] = eventId.length > 0 ? eventId : 'occl:' + kindName + ':' + targetKey + ':' + occulter + ':' + occultationUtcToken(jd);
        response['eventKind'] = kindName;
        response['localRecompute'] = true;
      }
      this.finishCliRequest(request, JSON.stringify(response));
      return;
    }

    let query: OccultationEventQuery = {};
    let singleJd = 0;
    let singleEventId = '';
    if (request.commandName === 'getOccultationEvent') {
      let payloadJd = NaN;
      let eventId = '';
      try {
        const parsed = JSON.parse(request.payload) as Record<string, Object>;
        payloadJd = Number(parsed['jd'] ?? NaN);
        eventId = String(parsed['eventId'] ?? '');
      } catch (_err) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'expected JSON with jd or eventId' }));
        return;
      }
      if (eventId.length > 0) payloadJd = occultationJdFromId(eventId);
      if (!Number.isFinite(payloadJd) || payloadJd <= 0) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'eventId or positive jd is required' }));
        return;
      }
      singleJd = payloadJd;
      singleEventId = eventId;
      query.fromJd = payloadJd - 0.25;
      query.toJd = payloadJd + 0.25;
      if (eventId.indexOf(':lunar-eclipse:') >= 0) query.kinds = ['lunar-eclipse'];
      else if (eventId.indexOf(':solar-eclipse:') >= 0) query.kinds = ['solar-eclipse'];
      else if (eventId.indexOf(':planetary-transit:') >= 0) query.kinds = ['planetary-transit'];
      else if (eventId.indexOf(':satellite-solar-transit:') >= 0) query.kinds = ['satellite-solar-transit'];
      else if (eventId.indexOf(':satellite-lunar-transit:') >= 0) query.kinds = ['satellite-lunar-transit'];
      else if (eventId.indexOf(':satellite-planet-transit:') >= 0) query.kinds = ['satellite-planet-transit'];
      else if (eventId.indexOf(':lunar-planet-occultation:') >= 0) query.kinds = ['lunar-planet-occultation'];
      else if (eventId.indexOf(':lunar-occultation:') >= 0) query.kinds = ['lunar-occultation'];
      else if (eventId.indexOf(':planet-satellite-occultation:') >= 0) query.kinds = ['planet-satellite-occultation'];
      else if (eventId.indexOf(':planet-star-occultation:') >= 0) query.kinds = ['planet-star-occultation'];
      else if (eventId.indexOf(':asteroid-occultation:') >= 0) query.kinds = ['asteroid-occultation'];
    } else {
      const parsed = this.parseOccultationQueryPayload(request.payload);
      if (parsed === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid occultation query JSON' }));
        return;
      }
      query = parsed;
    }

    const rawKinds = query.kinds !== undefined ? query.kinds : [];
    const hasKinds = rawKinds.length > 0;
    let wantSolar = !hasKinds;
    let wantLunar = !hasKinds;
    let wantSatSolar = false;
    let wantSatLunar = false;
    let wantSatPlanet = false;
    let wantLunarOcc = false;
    let wantLunarPlanetOcc = false;
    let wantAsteroidOcc = false;
    let wantPlanetSatOcc = false;
    let wantPlanetStarOcc = false;
    let wantTransit = false;
    const unsupportedKinds: Array<string> = [];
    if (hasKinds) {
      for (let i = 0; i < rawKinds.length; i++) {
        const normalized = this.normalizeOccultationKind(rawKinds[i]);
        if (normalized === 'solar-eclipse') wantSolar = true;
        else if (normalized === 'lunar-eclipse') wantLunar = true;
        else if (normalized === 'planetary-transit') wantTransit = true;
        else if (normalized === 'satellite-solar-transit') wantSatSolar = true;
        else if (normalized === 'satellite-lunar-transit') wantSatLunar = true;
        else if (normalized === 'satellite-planet-transit') wantSatPlanet = true;
        else if (normalized === 'lunar-occultation') wantLunarOcc = true;
        else if (normalized === 'lunar-planet-occultation') wantLunarPlanetOcc = true;
        else if (normalized === 'asteroid-occultation') wantAsteroidOcc = true;
        else if (normalized === 'planet-satellite-occultation') wantPlanetSatOcc = true;
        else if (normalized === 'planet-star-occultation') wantPlanetStarOcc = true;
        else if (!unsupportedKinds.includes(rawKinds[i])) unsupportedKinds.push(rawKinds[i]);
      }
    }
    const wantSatellite = wantSatSolar || wantSatLunar || wantSatPlanet;
    const wantForecast = wantLunarOcc || wantLunarPlanetOcc || wantAsteroidOcc || wantPlanetSatOcc || wantPlanetStarOcc;

    const extraEvents: Array<OccultationEvent> = [];
    if (wantSatellite) {
      const nativeSat: Record<string, Object> = {};
      const isSingleSatellite = singleEventId.indexOf(':satellite-') >= 0;
      if (isSingleSatellite) {
        const satParts = singleEventId.split(':');
        if (satParts.length === 5) {
          nativeSat['satelliteId'] = satParts[3];
          nativeSat['target'] = satParts[2];
          nativeSat['fromJd'] = singleJd - 0.04;
          nativeSat['toJd'] = singleJd + 0.04;
          nativeSat['limit'] = 5;
        }
      } else {
        const targets: Array<string> = [];
        if (query.targets !== undefined && query.targets.length > 0) {
          for (let ti = 0; ti < query.targets.length; ti++) targets.push(query.targets[ti]);
        } else {
          if (wantSatSolar) targets.push('sun');
          if (wantSatLunar) targets.push('moon');
          if (wantSatPlanet) {
            for (const planet of ['mercury', 'venus', 'mars', 'jupiter', 'saturn']) targets.push(planet);
          }
        }
        if (targets.length > 0) nativeSat['targets'] = targets;
        if (query.fromJd !== undefined) nativeSat['fromJd'] = query.fromJd;
        if (query.toJd !== undefined) nativeSat['toJd'] = query.toJd;
        if (query.limit !== undefined) nativeSat['limit'] = query.limit;
      }
      if (query.latitude !== undefined) nativeSat['latitude'] = query.latitude;
      if (query.longitude !== undefined) nativeSat['longitude'] = query.longitude;
      if (query.altKm !== undefined) nativeSat['altKm'] = query.altKm;
      if (query.travelRadiusKm !== undefined) nativeSat['travelRadiusKm'] = query.travelRadiusKm;
      if (query.satellites !== undefined) nativeSat['satellites'] = query.satellites;
      if (query.targets !== undefined) nativeSat['targets'] = query.targets;
      const satResponse = this.parseNativeCommand('getSatelliteTransits', JSON.stringify(nativeSat));
      if (satResponse === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'satellite transit query failed' }));
        return;
      }
      if (this.waitNativePending(request, satResponse)) return;
      if (satResponse['ok'] === true) {
        const rawSatEvents = satResponse['events'];
        const satItems = Array.isArray(rawSatEvents) ? rawSatEvents as Array<SatelliteTransitItem> : [];
        const adapted = this.occultationEvents.eventsFromSatelliteTransits(satItems, 'zh');
        for (let i = 0; i < adapted.length; i++) {
          const kindName = adapted[i].kind;
          if (kindName === 'satellite-solar-transit' && !wantSatSolar) continue;
          if (kindName === 'satellite-lunar-transit' && !wantSatLunar) continue;
          if (kindName === 'satellite-planet-transit' && !wantSatPlanet) continue;
          extraEvents.push(adapted[i]);
        }
      } else if (!wantSolar && !wantLunar && !wantForecast) {
        this.finishCliRequest(request, JSON.stringify({
          ok: false, error: String(satResponse['error'] ?? 'satellite transit query failed')
        }));
        return;
      }
    }
    if (wantForecast) {
      const nativeQuery: Record<string, Object> = {};
      if (singleEventId.indexOf(':lunar-planet-occultation:') >= 0) nativeQuery['kind'] = 'lunar-planet-occultation';
      else if (singleEventId.indexOf(':lunar-occultation:') >= 0) nativeQuery['kind'] = 'lunar-occultation';
      else if (singleEventId.indexOf(':planet-satellite-occultation:') >= 0) nativeQuery['kind'] = 'planet-satellite-occultation';
      else if (singleEventId.indexOf(':planet-star-occultation:') >= 0) nativeQuery['kind'] = 'planet-star-occultation';
      else if (singleEventId.indexOf(':asteroid-occultation:') >= 0) nativeQuery['kind'] = 'asteroid-occultation';
      else if (wantLunarOcc && !wantLunarPlanetOcc && !wantAsteroidOcc && !wantPlanetSatOcc && !wantPlanetStarOcc) nativeQuery['kind'] = 'lunar-occultation';
      else if (wantLunarPlanetOcc && !wantLunarOcc && !wantAsteroidOcc && !wantPlanetSatOcc && !wantPlanetStarOcc) nativeQuery['kind'] = 'lunar-planet-occultation';
      else if (wantAsteroidOcc && !wantLunarOcc && !wantLunarPlanetOcc && !wantPlanetSatOcc && !wantPlanetStarOcc) nativeQuery['kind'] = 'asteroid-occultation';
      else if (wantPlanetSatOcc && !wantLunarOcc && !wantLunarPlanetOcc && !wantAsteroidOcc && !wantPlanetStarOcc) nativeQuery['kind'] = 'planet-satellite-occultation';
      else if (wantPlanetStarOcc && !wantLunarOcc && !wantLunarPlanetOcc && !wantAsteroidOcc && !wantPlanetSatOcc) nativeQuery['kind'] = 'planet-star-occultation';
      if (query.fromJd !== undefined) nativeQuery['fromJd'] = query.fromJd;
      if (query.toJd !== undefined) nativeQuery['toJd'] = query.toJd;
      if (query.limit !== undefined) nativeQuery['limit'] = Math.max(query.limit, 100);
      const forecastResponse = this.parseNativeCommand('getOccultationForecasts', JSON.stringify(nativeQuery));
      if (forecastResponse === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'occultation forecast query failed' }));
        return;
      }
      if (this.waitNativePending(request, forecastResponse)) return;
      if (forecastResponse['ok'] === true) {
        const rawForecastEvents = forecastResponse['events'];
        const items = Array.isArray(rawForecastEvents) ? rawForecastEvents as Array<OccultationForecastItem> : [];
        const source: OccultationEventSource = {
          provider: String(forecastResponse['provider'] ?? 'local-import'),
          product: String(forecastResponse['product'] ?? 'Occultation forecast'),
          version: String(forecastResponse['revision'] ?? 'ohos'),
          license: String(forecastResponse['license'] ?? ''),
          attribution: String(forecastResponse['attribution'] ?? '')
        };
        const adapted = this.occultationEvents.eventsFromForecasts(items, 'zh', source);
        for (let i = 0; i < adapted.length; i++) {
          if (adapted[i].kind === 'lunar-occultation' && !wantLunarOcc) continue;
          if (adapted[i].kind === 'lunar-planet-occultation' && !wantLunarPlanetOcc) continue;
          if (adapted[i].kind === 'asteroid-occultation' && !wantAsteroidOcc) continue;
          if (adapted[i].kind === 'planet-satellite-occultation' && !wantPlanetSatOcc) continue;
          if (adapted[i].kind === 'planet-star-occultation' && !wantPlanetStarOcc) continue;
          extraEvents.push(adapted[i]);
        }
      } else if (!wantSolar && !wantLunar && !wantSatellite && !wantTransit) {
        this.finishCliRequest(request, JSON.stringify({
          ok: false, error: String(forecastResponse['error'] ?? 'occultation forecast query failed')
        }));
        return;
      }
    }
    if (wantTransit) {
      const transitBody: Record<string, Object> = {};
      let startJd = 0;
      let years = 20;
      if (singleEventId.indexOf(':planetary-transit:') >= 0) {
        startJd = Math.max(2400000.5, singleJd - 1);
        years = 1;
      } else if (query.fromJd !== undefined && query.toJd !== undefined && query.toJd > query.fromJd) {
        startJd = query.fromJd;
        years = Math.max(1, Math.min(100, Math.ceil((query.toJd - query.fromJd) / 365.25)));
      }
      if (startJd > 0) transitBody['jd'] = startJd;
      transitBody['years'] = years;
      const transitResponse = this.parseNativeCommand('getPlanetaryTransits', JSON.stringify(transitBody));
      if (transitResponse === undefined) {
        this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'planetary transit query failed' }));
        return;
      }
      if (this.waitNativePending(request, transitResponse)) return;
      if (transitResponse['ok'] === true) {
        const rawTransits = transitResponse['planetaryTransits'];
        const items = Array.isArray(rawTransits) ? rawTransits as Array<PlanetaryTransitItem> : [];
        const adapted = this.occultationEvents.eventsFromTransits(items, 'zh');
        for (let i = 0; i < adapted.length; i++) {
          const event = adapted[i]
          if (singleEventId.length > 0 && event.id !== singleEventId) continue
          if (query.fromJd !== undefined && query.fromJd > 0 && event.jdUtc < query.fromJd) continue
          if (query.toJd !== undefined && query.toJd > 0 && event.jdUtc > query.toJd) continue
          if (query.localVisibleOnly === true && event.localVisible !== true) continue
          extraEvents.push(event)
        }
      } else if (!wantSolar && !wantLunar && !wantSatellite && !wantForecast) {
        this.finishCliRequest(request, JSON.stringify({
          ok: false, error: String(transitResponse['error'] ?? 'planetary transit query failed')
        }));
        return;
      }
    }

    if (!wantSolar && !wantLunar) {
      if (!wantSatellite && !wantForecast && !wantTransit) {
        this.finishCliRequest(request, JSON.stringify({
          ok: true, requestId: request.requestId, generatedAt: new Date().toISOString(),
          events: [], count: 0, warnings: unsupportedKinds.length > 0 ? ['unsupported-kinds'] : [],
          unsupportedKinds: unsupportedKinds
        }));
        return;
      }
      const sourceCount = (wantSatellite ? 1 : 0) + (wantForecast ? 1 : 0) + (wantTransit ? 1 : 0)
      const responseKind = sourceCount > 1 ? 'mixed' : (wantSatellite ? 'satellite' : (wantForecast ? 'forecast' : 'planetary-transit'));
      this.finishOccultationEventList(request, extraEvents, query, singleJd, singleEventId, responseKind, 0, unsupportedKinds);
      return;
    }

    const eclipseQuery: OccultationEventQuery = {};
    eclipseQuery.kinds = [];
    if (wantSolar) eclipseQuery.kinds.push('solar-eclipse');
    if (wantLunar) eclipseQuery.kinds.push('lunar-eclipse');
    if (query.fromJd !== undefined) eclipseQuery.fromJd = query.fromJd;
    if (query.toJd !== undefined) eclipseQuery.toJd = query.toJd;
    if (query.observerPlanet !== undefined) eclipseQuery.observerPlanet = query.observerPlanet;
    if (query.localVisibleOnly !== undefined) eclipseQuery.localVisibleOnly = query.localVisibleOnly;
    if (query.limit !== undefined) eclipseQuery.limit = query.limit;
    const plan = this.occultationEvents.nativeEclipseQuery(eclipseQuery);
    const native: Record<string, Object> = {};
    native['months'] = plan.months;
    native['kind'] = plan.requestKind;
    if (plan.jd > 0) native['jd'] = plan.jd;
    let raw = '';
    try {
      raw = command('getEclipses', JSON.stringify(native));
    } catch (err) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(err) }));
      return;
    }
    let response: Record<string, Object> = {};
    try {
      response = JSON.parse(raw) as Record<string, Object>;
    } catch (_err) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'invalid native response' }));
      return;
    }
    if (response['pending'] === true) {
      if (request.attempts < 1200) {
        setTimeout(() => this.drainCliRequests(), 80);
        return;
      }
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: 'command timeout', pending: true }));
      return;
    }
    if (response['ok'] !== true) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(response['error'] ?? 'eclipse query failed') }));
      return;
    }
    const rawEvents = response['eclipses'];
    const items = Array.isArray(rawEvents) ? rawEvents as Array<EclipseItem> : [];
    const eclipseEvents = this.occultationEvents.eventsFromEclipses(items, 'zh');
    const merged: Array<OccultationEvent> = [];
    for (let i = 0; i < eclipseEvents.length; i++) merged.push(eclipseEvents[i]);
    for (let i = 0; i < extraEvents.length; i++) merged.push(extraEvents[i]);
    const responseKind = plan.unsupportedKinds.length > 0 || (plan.requestKind !== 'all' && extraEvents.length > 0)
      ? 'mixed' : plan.requestKind;
    this.finishOccultationEventList(request, merged, query, singleJd, singleEventId, responseKind, plan.months, unsupportedKinds);
  }

  private finishCliRequest(request: StellariumCliRequest, response: string): void {
    if (this.cliRequests.length > 0 && this.cliRequests[0].requestId === request.requestId) {
      this.cliRequests.shift();
    } else {
      this.cliRequests = this.cliRequests.filter((item: StellariumCliRequest) => item.requestId !== request.requestId);
    }
    this.publishCliUiEvent(request, response);
    const responseText = String(response);
    const chunkSize = 600;
    const chunkCount = Math.max(1, Math.ceil(responseText.length / chunkSize));
    for (let chunkIndex = 0; chunkIndex < chunkCount; chunkIndex += 1) {
      const chunk = responseText.substring(chunkIndex * chunkSize, (chunkIndex + 1) * chunkSize);
      hilog.info(LOG_DOMAIN, LOG_TAG,
        '[cli-response] requestId=%{public}s command=%{public}s chunkIndex=%{public}d chunkCount=%{public}d responseChunk=%{public}s',
        request.requestId, request.commandName, chunkIndex, chunkCount, chunk);
    }
    this.drainCliRequests();
  }

  private async loadReminderPreferences(): Promise<NotificationPreferenceSnapshot> {
    const settings = await preferences.getPreferences(this.context, { name: 'stellarium_astronomy_reminders' });
    const stored = await settings.get('manual_preferences_v1', '');
    if (typeof stored === 'string' && stored.length > 0) {
      const parsed = JSON.parse(stored) as NotificationPreferenceSnapshot;
      if (!validNotificationPreferences(parsed)) throw new Error('invalid reminder preferences');
      return parsed;
    }
    return { astronomyEventsEnabled: true, dndEnabled: true, dndStartMinutes: 1350, dndEndMinutes: 395, passLeadMinutes: 5 };
  }

  private async scheduleRealSolarTerm(request: StellariumCliRequest): Promise<void> {
    try {
      const saved = await this.loadReminderPreferences()
      const now = new Date()
      for (let offset = 0; offset <= 1; offset++) {
        const month = new Date(now.getFullYear(), now.getMonth() + offset, 1)
        const payload = month.getFullYear().toString().padStart(4, '0') + '-' + String(month.getMonth() + 1).padStart(2, '0')
        for (let attempt = 0; attempt < 200; attempt++) {
          if (!hasCurrentPrivacyConsent() || !this.isForeground) throw new Error('privacy consent and foreground are required')
          const result = JSON.parse(command('getAstronomyCalendarEvents', payload)) as Record<string, Object>
          if (result['pending'] === true) {
            await new Promise<void>((resolve) => { setTimeout(resolve, 80) })
            continue
          }
          if (result['ok'] !== true || !Array.isArray(result['events'])) throw new Error('calendar unavailable')
          const events = result['events'] as Array<Record<string, Object>>
          const event = events.find((item) => item['kind'] === 'solar-term' && Number(item['at']) > Date.now() + 60000)
          if (event !== undefined) {
            const scheduled = await AstronomyReminderService.schedule({
              eventAt: new Date(Number(event['at'])).toISOString(), title: '星象仪 · ' + String(event['title']),
              content: String(event['title']) + ' 即将到来，打开天象日历查看。',
              eventId: String(event['id']), kind: 'solar-term', jd: Number(event['jd']), target: 'Sun', panel: 'calendar', tab: 8,
              leadMinutes: saved.passLeadMinutes
            }, this.context.abilityInfo.bundleName, saved, (): boolean => this.isForeground && hasCurrentPrivacyConsent())
            this.finishCliRequest(request, JSON.stringify(scheduled))
            return
          }
          break
        }
      }
      throw new Error('no upcoming solar term available')
    } catch (error) {
      this.finishCliRequest(request, JSON.stringify({ ok: false, error: String(error) }))
    }
  }

  private publishCliUiEvent(request: StellariumCliRequest, response: string): void {
    if (this.isUiCliCommand(request.commandName)) {
      try {
        const parsed = JSON.parse(response) as Record<string, Object>;
        if (parsed['ok'] !== true) {
          return;
        }
        AppStorage.setOrCreate('stellariumCliUiEvent', JSON.stringify({
          requestId: request.requestId,
          commandName: request.commandName,
          payload: request.payload,
          response: parsed,
        }));
      } catch (err) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, '[cli] UI event publish failed: %{public}s', JSON.stringify(err));
      }
      return;
    }
    if (request.commandName !== 'searchObject' && request.commandName !== 'selectAt' &&
      request.commandName !== 'clearSelection' && request.commandName !== 'getSelectedObjectInfo' &&
      request.commandName !== 'setSkyCulture' && request.commandName !== 'setLanguage' && request.commandName !== 'setSatellitesFlag' &&
      request.commandName !== 'setInformationSetting' && request.commandName !== 'getInformationSettings' &&
      request.commandName !== 'setTimeSetting' && request.commandName !== 'getTimeSettings' &&
      request.commandName !== 'setMosaicCamera' && request.commandName !== 'getMosaicCamera' &&
      request.commandName !== 'getNebulaTextureStatus' && request.commandName !== 'setNebulaTexturesVisible' &&
      request.commandName !== 'setNebulaTextureConflictAvoidance' &&
      request.commandName !== 'setDateFormat' && request.commandName !== 'setTimeFormat' && request.commandName !== 'playScript' &&
      request.commandName !== 'continueScript' && request.commandName !== 'stopScript' &&
      request.commandName !== 'setScriptRate' &&
      request.commandName !== 'addOcularEquipment' && request.commandName !== 'updateOcularEquipment' &&
      request.commandName !== 'deleteOcularEquipment' && request.commandName !== 'moveOcularEquipment' &&
      request.commandName !== 'importOcularEquipment' && request.commandName !== 'setTelradFov' &&
      request.commandName !== 'setOcularSetting' && request.commandName !== 'selectOcularInstrument') {
      return;
    }
    try {
      const parsed = JSON.parse(response) as Record<string, Object>;
      if (parsed['pending'] === true && request.commandName !== 'playScript') {
        return;
      }
      AppStorage.setOrCreate('stellariumCliUiEvent', JSON.stringify({
        requestId: request.requestId,
        commandName: request.commandName,
        payload: request.payload,
        response: parsed,
      }));
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[cli] UI event publish failed: %{public}s', JSON.stringify(err));
    }
  }

  private logPrivacyGate(stage: string): void {
    hilog.info(LOG_DOMAIN, LOG_TAG,
      `[privacy-gate] ${stage}; accepted=${this.privacyAccepted}; qtAbilityCreated=${this.qtAbilityCreated}; qtInitialized=${this.qtInitialized}`);
  }

  private logPrivacyProbe(phase: string, detail: string = ''): void {
    if (this.privacyProbeStartedAt === 0) {
      this.privacyProbeStartedAt = Date.now();
    }
    this.privacyProbeSequence += 1;
    const suffix = detail.length > 0 ? `; ${detail}` : '';
    hilog.info(LOG_DOMAIN, LOG_TAG,
      `[privacy-probe] seq=${this.privacyProbeSequence}; phase=${phase}; elapsedMs=${Date.now() - this.privacyProbeStartedAt}; ` +
      `foreground=${this.isForeground}; accepted=${this.privacyAccepted}; qtAbilityCreated=${this.qtAbilityCreated}; ` +
      `qtInitialized=${this.qtInitialized}; windowPrepared=${this.qtWindowPrepared}${suffix}`);
  }

  // Opens the four startup gates that the consent flow and Qt would otherwise
  // release (see engineLessEmulatorUiOnly). ApplicationRoot watches the sky/art
  // keys to dismiss its loading layer, so the gate keys are written first and
  // the two sky keys last.
  private releaseUiOnlyStartupGates(): void {
    hilog.warn(LOG_DOMAIN, LOG_TAG,
      '[ui-only] x86_64 emulator without the Stellarium engine; releasing startup gates for a UI-shell-only run');
    AppStorage.setOrCreate('stellariumPrivacyNativeStartupAllowed', true);
    AppStorage.setOrCreate('stellariumQtContentReady', true);
    AppStorage.setOrCreate('stellariumStartupSkyReady', true);
    AppStorage.setOrCreate('stellariumStartupArtComplete', true);
  }

  private async preparePrivacyHostPage(windowStage: Window.WindowStage): Promise<boolean> {
    if (this.rootContentLoaded) {
      return true;
    }
    // Overlapping window-create / restore callbacks must prepare one root only.
    if (this.rootContentLoading !== undefined) {
      return this.rootContentLoading;
    }
    const loading = this.doPreparePrivacyHostPage(windowStage);
    this.rootContentLoading = loading;
    const result = await loading;
    this.rootContentLoading = undefined;
    return result;
  }

  private async doPreparePrivacyHostPage(windowStage: Window.WindowStage): Promise<boolean> {
    try {
      this.logPrivacyProbe('privacy-window-prepare-start');
      AppStorage.setOrCreate('stellariumPrivacyNativeStartupAllowed', false);
      AppStorage.setOrCreate('stellariumStartupSkyReady', false);
      AppStorage.setOrCreate('stellariumStartupArtComplete', false);
      AppStorage.setOrCreate('stellariumStartupSkyTargetsJson', '');
      AppStorage.setOrCreate('stellariumQtContentReady', false);
      AppStorage.setOrCreate('stellariumPrivacyHostReady', false);
      const mainWindow = await windowStage.getMainWindow();
      this.syncInitialWindowSizeFromWindow(mainWindow);
      this.registerDesktopWindowListeners(mainWindow);
      this.qtWindowStage = new QtWindowStageAdapter(windowStage, this.rootStorage);
      await windowStage.loadContent('pages/ApplicationRoot', this.rootStorage);
      this.rootContentLoaded = true;
      // 星图界面整体固定深色风格：这里将应用配色固定为深色，使 ArkUI 系统控件在系统浅色模式下
      // 仍保持深色外观。注意系统沉浸材质按系统深浅色自适应，Dock 材质问题由 Tabs 的 lightEffect 配置处理。
      try {
        this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } catch (err) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, `pin application dark color mode failed: ${JSON.stringify(err)}`);
      }
      if (engineLessEmulatorUiOnly()) {
        this.releaseUiOnlyStartupGates();
      }
      await this.enterImmersive(windowStage);
      this.logPrivacyProbe('privacy-window-ready', 'Qt context and resource preparation remain blocked');
      return true;
    } catch (err) {
      this.logPrivacyProbe('final-page-prepare-failed', `error=${JSON.stringify(err)}`);
      hilog.error(LOG_DOMAIN, LOG_TAG, `Privacy host page preparation failed: ${JSON.stringify(err)}`);
      return false;
    }
  }

  private async requestPrivacyThenStart(): Promise<void> {
    if (this.privacyRequestStarted || this.privacyAccepted || this.qtInitialized || this.pendingWindowStage === null) {
      return;
    }

    if (!hasCurrentPrivacyConsent()) return;

    this.privacyRequestStarted = true;
    this.logPrivacyProbe('privacy-request-start');
    this.logPrivacyGate('requesting system privacy consent');
    this.privacyRequestStarted = false;
    if (!hasCurrentPrivacyConsent()) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Privacy consent was not accepted; Qt startup remains blocked');
      return;
    }

    this.privacyAccepted = true;
    this.logPrivacyGate('system privacy consent accepted');
    hilog.info(LOG_DOMAIN, LOG_TAG, 'Privacy consent accepted; starting Qt');
    this.checkDeferredAppLink();
    if (this.pendingPrivacyWindowRestore) {
      this.restoreWindowAfterConsent();
    }
    void this.startQtIfReady();
  }

  // App Linking 延迟链接：用户未安装 App 时扫码经应用市场安装，首次打开并同意隐私后，
  // 系统把 10 分钟内点过的 App Linking URL 交还应用，实现下载后自动导入观测列表。
  private checkDeferredAppLink(): void {
    if (this.deferredLinkChecked || !this.privacyAccepted || !hasCurrentPrivacyConsent()) {
      return;
    }
    this.deferredLinkChecked = true;
    try {
      if (!canIUse('SystemCapability.BundleManager.AppLinking.DeferredLink')) {
        return;
      }
      deferredLink.popDeferredLink().then((link: string) => {
        const trimmed = (link ?? '').trim();
        if (trimmed.length === 0 || !isObservingShareLink(trimmed)) {
          return;
        }
        if (trimmed === this.lastObservingShareUri) {
          return;
        }
        this.publishObservingShareUri(trimmed);
        hilog.info(LOG_DOMAIN, LOG_TAG, '[obs-link] accepted deferred observing link');
      }).catch((error: Error) => {
        hilog.info(LOG_DOMAIN, LOG_TAG, `[obs-link] popDeferredLink skipped: ${error.message}`);
      });
    } catch (error) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, `[obs-link] deferredLink unavailable: ${String(error)}`);
    }
  }

  private async requestPrivacyAfterWindowReady(windowStage: Window.WindowStage): Promise<void> {
    if (!await this.preparePrivacyHostPage(windowStage)) {
      return;
    }
    this.logPrivacyProbe('privacy-host-ready', 'single ApplicationRoot loaded; Qt content will bind in place');
    this.logPrivacyGate('privacy host page is ready; requesting system privacy consent');
    AppStorage.setOrCreate('stellariumPrivacyHostReady', true);
  }

  private async initializeQtAbilityIfNeeded(): Promise<void> {
    if (!this.privacyAccepted || !hasCurrentPrivacyConsent()) {
      throw new Error('Qt ability initialization requires current privacy consent');
    }
    if (this.qtAbilityCreated || this.pendingWant === null || this.pendingLaunchParam === null) {
      return;
    }

    // setupQtApplication() enters Qt's Harmony bridge. Keep both this call and
    // the deferred AbilityStage callback behind the Privacy Manager decision.
    QAbilityStage.releasePrivacyGate();
    await QAbilityStage.initQtAppContextIfNeeded(this.context.getApplicationContext());
    qpa.handleAbilityOnCreate(this, this.pendingWant, this.pendingLaunchParam);
    this.qtAbilityCreated = true;
  }

  private async startQtIfReady(): Promise<void> {
    if (!this.privacyAccepted || this.qtInitialized || this.qtStartupInProgress || this.pendingWant === null ||
      this.pendingLaunchParam === null || this.pendingWindowStage === null || !this.isForeground) {
      return;
    }

    this.qtStartupInProgress = true;
    this.startInputStallProbe();
    try {
      AppStorage.setOrCreate('stellariumStartupPreparing', true);
      this.logPrivacyProbe('qt-start-transfer-start');
      const contextInitializationStartedAt = Date.now();
      try {
        const preQtWindow = await this.pendingWindowStage.getMainWindow();
        this.syncInitialWindowSizeFromWindow(preQtWindow);
        this.registerDesktopWindowListeners(preQtWindow);
      } catch (err) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, '[window] pre-Qt window size sync skipped: %{public}s', JSON.stringify(err));
      }
      await this.initializeQtAbilityIfNeeded();
      if (!this.isForeground || !hasCurrentPrivacyConsent()) {
        return;
      }
      if (!this.qtWindowPrepared) {
        if (this.qtWindowStage === undefined) throw new Error('Qt single-window adapter is missing');
        qpa.handleAbilityOnWindowStageCreate(this, this.qtWindowStage);
        this.qtWindowPrepared = true;
        this.logPrivacyProbe('final-page-requested', 'Qt content bound into the existing root after consent');
      }
      hilog.info(LOG_DOMAIN, LOG_TAG,
        `[startup] Qt application context initialized in ${Date.now() - contextInitializationStartedAt} ms`);
      await this.enterImmersive(this.pendingWindowStage);
      await new Promise<void>((resolve) => setTimeout(resolve, 160));
      if (!this.isForeground || !hasCurrentPrivacyConsent()) {
        return;
      }
      AppStorage.setOrCreate('stellariumStartupPreparing', false);
      AppStorage.setOrCreate('stellariumPrivacyNativeStartupAllowed', true);
      this.qtInitialized = true;
      this.logPrivacyProbe('native-node-gate-released');
      hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] released Qt native-node gate');
      qpa.handleAbilityOnForeground(this);
      this.logPrivacyProbe('qt-foreground-requested');
    } catch (err) {
      // Keep the ability alive if the native bridge reports a synchronous
      // startup error, so the consent page does not turn into a home-screen flash.
      this.qtInitialized = false;
      AppStorage.setOrCreate('stellariumStartupPreparing', false);
      hilog.error(LOG_DOMAIN, LOG_TAG, `Qt startup hand-off failed: ${(err as Error).message}; ${JSON.stringify(err)}`);
      return;
    } finally {
      this.qtStartupInProgress = false;
      if (!this.qtInitialized) {
        AppStorage.setOrCreate('stellariumStartupPreparing', false);
      }
    }
    notifyLifecycle(true);
    try {
      command('setApplicationForeground', '1');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'QAbility::startQtIfReady lifecycle bridge unavailable');
    }
    this.enterImmersive(this.pendingWindowStage);
    // Optional deep-sky images are intentionally not part of the synchronous
    // bootstrap. Start their resumable installation only after consent and the
    // Qt foreground hand-off; completion reloads the existing collection.
    setDeepSkyImageExtractionForeground(true);
    setTimeout(() => {
      scheduleDeepSkyImageExtraction(this.context.getApplicationContext(), () => {
        try {
          command('triggerAction', 'actionShow_DSO_Textures_Reload');
          hilog.info(LOG_DOMAIN, LOG_TAG, 'Reload requested after deep-sky image installation');
        } catch (err) {
          hilog.warn(LOG_DOMAIN, LOG_TAG, `Unable to reload deep-sky images: ${JSON.stringify(err)}`);
        }
      });
    }, 1200);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'Qt startup completed after privacy consent');
    this.logPrivacyProbe('qt-start-transfer-finish');
    this.drainCliRequests();
  }

  private async enterImmersive(windowStage: Window.WindowStage): Promise<void> {
    try {
      const mainWindow = await windowStage.getMainWindow();
      this.registerDesktopWindowListeners(mainWindow);
      // Qt replaces the ArkUI content asynchronously after consent. Keep the
      // native window opaque during that hand-off so the launcher cannot flash.
      mainWindow.setWindowBackgroundColor(WINDOW_BACKGROUND_COLOR);
      await mainWindow.setWindowLayoutFullScreen(true);
      await mainWindow.setWindowSystemBarEnable([]);
      if (canIUse('SystemCapability.Window.SessionManager')) {
        await mainWindow.setSpecificSystemBarEnabled('navigationIndicator', false);
      }
      if (this.qtAbilityCreated && hasCurrentPrivacyConsent()) this.registerScreenSafeArea(mainWindow);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::enterImmersive() success');
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'QAbility::enterImmersive() failed: ' + JSON.stringify(err));
    }
  }

  private publishScreenSafeArea(topPixels: number): void {
    const measuredTop = Number.isFinite(topPixels) ? Math.max(0, Math.round(topPixels)) : 0;
    this.safeAreaTopPixels = Math.max(this.safeAreaTopPixels, measuredTop);
    const top = this.safeAreaTopPixels;
    AppStorage.setOrCreate<number>('stellariumScreenSafeTopPixels', top);
    try {
      const result = command('setScreenSafeArea', top.toString());
      hilog.info(LOG_DOMAIN, LOG_TAG, '[safe-area] topPixels=%{public}s native=%{public}s', top.toString(), result);
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[safe-area] native update failed: %{public}s', JSON.stringify(err));
    }
  }

  private registerScreenSafeArea(mainWindow: Window.Window): void {
    if (this.safeAreaWindow !== null && this.safeAreaWindow !== mainWindow) {
      try {
        this.safeAreaWindow.off('avoidAreaChange', this.avoidAreaChangeCallback);
      } catch (err) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, '[safe-area] previous listener removal failed');
      }
    }
    this.safeAreaWindow = mainWindow;
    try {
      const navigationArea = mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.publishNavigationSafeArea(navigationArea.bottomRect.height);
    } catch (err) {
      this.publishNavigationSafeArea(0);
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[safe-area] navigation area unavailable');
    }
    try {
      const systemArea = mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_SYSTEM);
      const cutoutArea = mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_CUTOUT);
      this.publishScreenSafeArea(Math.max(systemArea.topRect.height, cutoutArea.topRect.height));
      mainWindow.off('avoidAreaChange', this.avoidAreaChangeCallback);
      mainWindow.on('avoidAreaChange', this.avoidAreaChangeCallback);
      hilog.info(LOG_DOMAIN, LOG_TAG, '[safe-area] avoidAreaChange listener registered');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[safe-area] avoid area unavailable: %{public}s', JSON.stringify(err));
      this.publishScreenSafeArea(0);
    }
  }

  // 作为 .cat 的「打开方式」被拉起时，want.uri 指向所选文件；转存到 AppStorage 交 ArkUI 导入。
  private queueOpenCatalogWant(want: Want): void {
    const uri = want.uri ?? '';
    if (uri.length === 0) {
      return;
    }
    let path = uri;
    const queryIndex = path.indexOf('?');
    if (queryIndex >= 0) {
      path = path.substring(0, queryIndex);
    }
    if (!path.toLowerCase().endsWith('.cat')) {
      return;
    }
    AppStorage.setOrCreate('stellariumOpenCatalogUri', uri);
    hilog.info(LOG_DOMAIN, LOG_TAG, '[catalog-open] received .cat open-with want');
  }

  // 地点分享：地图应用通过系统分享面板或 `skyinstrument:` 深链发来观测点
  //（同时兼容分享文本中的 `geo:` 链接）。解析成功后写入 AppStorage；
  // ArkUI 在引擎就绪且已同意隐私后消费并注入观测点。
  private publishSharedLocation(point: SharedLocationPoint | null): void {
    const route: Record<string, Object> = {};
    route['routeId'] = Date.now().toString();
    if (point !== null) {
      route['name'] = point.name;
      route['latitude'] = point.latitude;
      route['longitude'] = point.longitude;
      route['altitude'] = point.altitude;
      route['planet'] = point.planet;
      route['source'] = point.source;
      AppStorage.setOrCreate('stellariumLocationShare', JSON.stringify(route));
      hilog.info(LOG_DOMAIN, LOG_TAG, '[location-share] accepted shared point');
      return;
    }
    route['ok'] = false;
    route['error'] = 'unrecognized';
    AppStorage.setOrCreate('stellariumLocationShare', JSON.stringify(route));
    hilog.info(LOG_DOMAIN, LOG_TAG, '[location-share] shared content has no usable coordinates');
  }

  private locationShareResolveSeq: number = 0;

  private resolveLocationShare(raw: string): void {
    const seq = ++this.locationShareResolveSeq;
    resolveSharedLocationText(raw).then((point: SharedLocationPoint | null) => {
      if (seq !== this.locationShareResolveSeq) return;
      this.publishSharedLocation(point);
    }).catch((error: Error) => {
      if (seq !== this.locationShareResolveSeq) return;
      hilog.warn(LOG_DOMAIN, LOG_TAG, `[location-share] resolve failed: ${error.message}`);
      this.publishSharedLocation(null);
    });
  }

  private publishObservingShareUri(uri: string): void {
    const trimmed = uri.trim();
    if (trimmed.length === 0 || !isObservingShareLink(trimmed)) {
      return;
    }
    this.lastObservingShareUri = trimmed;
    const payload: Record<string, Object> = {};
    payload['routeId'] = Date.now().toString();
    payload['uri'] = trimmed;
    AppStorage.setOrCreate('stellariumObservingShareUri', JSON.stringify(payload));
    hilog.info(LOG_DOMAIN, LOG_TAG, '[obs-link] queued observing share link');
  }

  private queueObservingShareWant(want: Want): boolean {
    const uri = want.uri ?? '';
    if (!isObservingShareLink(uri)) {
      return false;
    }
    this.publishObservingShareUri(uri);
    return true;
  }

  private queueLocationShareWant(want: Want): void {
    const uri = want.uri ?? '';
    if (isObservingShareLink(uri)) {
      return;
    }
    const direct = parseSharedLocationText(uri);
    if (direct !== null) {
      this.locationShareResolveSeq += 1;
      this.publishSharedLocation(direct);
      return;
    }
    // 高德短链本身不含坐标；先做受限解析，不进入系统分享记录分支。
    if (findAmapShortLink(uri) !== null) {
      this.resolveLocationShare(uri);
      return;
    }
    const action = want.action ?? '';
    if (action !== 'ohos.want.action.sendData') {
      const lower = uri.toLowerCase();
      if (lower.startsWith('skyinstrument://') || lower.startsWith('geo:')) this.publishSharedLocation(null);
      return;
    }
    const seq = ++this.locationShareResolveSeq;
    systemShare.getSharedData(want).then((data: systemShare.SharedData) => {
      if (seq !== this.locationShareResolveSeq) return;
      const records = data.getRecords();
      let sawText = false;
      let shortLinkCandidate = '';
      for (let i = 0; i < records.length; i++) {
        const record = records[i];
        const utd = record.utd.toLowerCase();
        if (utd.indexOf('text') >= 0 || utd.indexOf('url') >= 0 || utd.indexOf('link') >= 0) sawText = true;
        const content = record.content ?? '';
        const parsedContent = parseSharedLocationText(content);
        if (parsedContent !== null) {
          this.publishSharedLocation(parsedContent);
          return;
        }
        const recordUri = record.uri ?? '';
        const parsedUri = parseSharedLocationText(recordUri);
        if (parsedUri !== null) {
          this.publishSharedLocation(parsedUri);
          return;
        }
        if (shortLinkCandidate.length === 0) {
          if (findAmapShortLink(content) !== null) shortLinkCandidate = content;
          else if (findAmapShortLink(recordUri) !== null) shortLinkCandidate = recordUri;
        }
      }
      if (shortLinkCandidate.length > 0) {
        this.resolveLocationShare(shortLinkCandidate);
        return;
      }
      // Image/file shares are registered for other flows; only text/links get
      // the "no coordinates" feedback, so unrelated shares stay silent.
      if (sawText) this.publishSharedLocation(null);
    }).catch((error: Error) => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, `[location-share] getSharedData failed: ${error.message}`);
    });
  }

  private publishSystemFontScale(rawScale: number | undefined): void {
    const valid = typeof rawScale === 'number' && Number.isFinite(rawScale) && rawScale > 0 ? rawScale : 1.0;
    const clamped = Math.max(0.85, Math.min(1.45, valid));
    AppStorage.setOrCreate<number>('stellariumSystemFontScale', clamped);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.publishSystemFontScale(newConfig.fontSizeScale);
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam) {
    this.privacyProbeStartedAt = Date.now();
    this.logPrivacyProbe('ability-create');
    this.publishSystemFontScale(this.context.config?.fontSizeScale);
    hilog.info(LOG_DOMAIN, LOG_TAG, '[privacy-gate] ability created; Qt initialization is blocked pending consent');
    this.readEarlyNightMode();
    AppStorage.setOrCreate('stellariumStartupLandscapeMode', this.readStartupLandscapeModeFromEngineConfig());
    AppStorage.setOrCreate('stellariumStartupPreparing', false);
    setConsentAcceptedListener(() => { void this.requestPrivacyThenStart(); });
    setStartupCanvasReadyListener(() => {
      if (this.pendingWindowStage === null) return;
      void this.pendingWindowStage.removeStartingWindow().then(() => {
        this.logPrivacyProbe('startup-cover-removed');
      }).catch((error: Error) => {
        hilog.warn(LOG_DOMAIN, LOG_TAG, `Startup cover removal failed: ${error.message}`);
      });
    });
    this.pendingWant = want;
    this.pendingLaunchParam = launchParam;
    this.queueCliRequest(want);
    this.routeCardWant(want);
    this.queueOpenCatalogWant(want);
    this.queueObservingShareWant(want);
    this.queueLocationShareWant(want);
  }

  private async readEarlyNightMode(): Promise<void> {
    try {
      const store = await preferences.getPreferences(this.context, NIGHT_MODE_STORE);
      const cached = store.getSync('nightMode', false) as boolean;
      // The engine config is authoritative. The first-frame splash must match
      // config.ini (viewing/flag_night), otherwise a stale preference shows a
      // red night splash while the engine is actually in day mode.
      const engineNight = this.readNightModeFromEngineConfig();
      const nightMode = engineNight === undefined ? cached : engineNight;
      if (engineNight !== undefined && engineNight !== cached) {
        await store.put('nightMode', engineNight);
        await store.flush();
      }
      AppStorage.setOrCreate('stellariumNightMode', nightMode);
    } catch (e) {
      AppStorage.setOrCreate('stellariumNightMode', false);
    }
  }

  private readStartupLandscapeModeFromEngineConfig(): string {
    try {
      const appFilesDir = this.context.getApplicationContext().filesDir;
      const candidates: string[] = [
        appFilesDir + '/stellarium_userdir/config.ini',
        this.context.filesDir + '/stellarium_userdir/config.ini'
      ];
      let text = '';
      for (let i = 0; i < candidates.length; i++) {
        try {
          text = fileIo.readTextSync(candidates[i]);
          if (text.length > 0) break;
        } catch (_ignored) {}
      }
      if (text.length === 0) return 'guereins';

      const parseBool = (key: string, fallback: boolean): boolean => {
        const re = new RegExp(`^\\s*${key}\\s*=\\s*([A-Za-z0-9]+)`, 'm');
        const m = text.match(re);
        if (m === null || m.length < 2) return fallback;
        const v = m[1].toLowerCase();
        return v === 'true' || v === '1';
      };
      const hasFlagLandscape = /^\s*flag_landscape\s*=/m.test(text);
      const flagGround = parseBool('flag_ground', true);
      const showLandscape = hasFlagLandscape ? parseBool('flag_landscape', true) : flagGround;
      const mistEnabled = parseBool('mist_horizon_enabled', true);
      let resolved = 'guereins';
      if (!showLandscape) {
        resolved = mistEnabled ? 'mist' : 'none';
      } else {
        const autoSelect = parseBool('flag_landscape_autoselection', false);
        const locMatch = text.match(/^\s*location\s*=\s*(.+)$/m);
        let planetLandscape = '';
        if (autoSelect && locMatch !== null && locMatch.length >= 2) {
          const locLower = locMatch[1].toLowerCase();
          const planets: string[] = ['moon', 'mars', 'jupiter', 'saturn', 'uranus', 'neptune', 'sun'];
          for (let i = 0; i < planets.length; i++) {
            if (locLower.includes(', ' + planets[i]) || locLower.trim() === planets[i]) {
              planetLandscape = planets[i];
              break;
            }
          }
        }
        if (planetLandscape.length > 0) {
          resolved = planetLandscape;
        } else {
          // On Earth, setLandscape persists user selection into [landscape] saved_earth_landscape_id,
          // which restoreSavedEarthLandscape restores on startup; fall back to init_location/landscape_name.
          const savedEarthMatch = text.match(/^\s*saved_earth_landscape_id\s*=\s*([A-Za-z0-9_-]+)/m);
          const nameMatch = text.match(/^\s*landscape_name\s*=\s*([A-Za-z0-9_-]+)/m);
          if (savedEarthMatch !== null && savedEarthMatch.length >= 2 && savedEarthMatch[1].length > 0) {
            resolved = savedEarthMatch[1].toLowerCase();
          } else if (nameMatch !== null && nameMatch.length >= 2 && nameMatch[1].length > 0) {
            resolved = nameMatch[1].toLowerCase();
          }
        }
      }
      hilog.info(LOG_DOMAIN, LOG_TAG, '[startup] landscape-mode=%{public}s showLandscape=%{public}s mist=%{public}s',
        resolved, String(showLandscape), String(mistEnabled));
      return resolved;
    } catch (_e) {
      return 'guereins';
    }
  }

  private readNightModeFromEngineConfig(): boolean | undefined {
    try {
      const path = this.context.filesDir + '/stellarium_userdir/config.ini';
      const text = fileIo.readTextSync(path);
      const match = text.match(/^\s*flag_night\s*=\s*([A-Za-z0-9]+)/m);
      if (match === null || match.length < 2) {
        return undefined;
      }
      const value = match[1].toLowerCase();
      return value === 'true' || value === '1';
    } catch (e) {
      return undefined;
    }
  }

  onDestroy(): void | Promise<void> {
    setConsentAcceptedListener(undefined);
    setStartupCanvasReadyListener(undefined);
    this.stopInputStallProbe();
    this.unregisterDesktopWindowListeners();
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onDestroy()');
    if (this.qtAbilityCreated) {
      return qpa.handleAbilityOnDestroy(this);
    }
  }

  onPrepareToTerminate(): boolean {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onPrepareToTerminate()');
    return this.qtAbilityCreated ? qpa.handleAbilityOnPrepareToTerminate(this) : false;
  }

  onPrepareToTerminateAsync(): Promise<boolean> {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onPrepareToTerminateAsync()');
    return this.qtAbilityCreated ? qpa.handleAbilityOnPrepareToTerminateAsync(this) : Promise.resolve(false);
  }

  onWindowStageCreate(windowStage: Window.WindowStage) {
    this.pendingWindowStage = windowStage;
    this.logPrivacyProbe('window-stage-create');
    void this.requestPrivacyAfterWindowReady(windowStage);
  }

  onWindowStageRestore(windowStage: Window.WindowStage): void {
    this.pendingWindowStage = windowStage;
    this.logPrivacyProbe('window-stage-restore');
    if (this.qtInitialized) {
      if (!hasCurrentPrivacyConsent()) {
        this.pendingPrivacyWindowRestore = true;
        this.logPrivacyProbe('window-stage-restore-deferred', 'consent not yet accepted');
        return;
      }
      this.restoreWindowAfterConsent();
    } else {
      void this.requestPrivacyAfterWindowReady(windowStage);
    }
  }

  // 隐私同意后的窗口恢复：同步、幂等；未同意时保持 pending 等待下一次同意事件。
  private restoreWindowAfterConsent(): void {
    if (!this.pendingPrivacyWindowRestore) return;
    if (!hasCurrentPrivacyConsent()) return;
    if (this.qtWindowStage === undefined) return;
    this.pendingPrivacyWindowRestore = false;
    qpa.handleAbilityOnWindowStageRestore(this, this.qtWindowStage);
    AppStorage.setOrCreate('stellariumPrivacyNativeStartupAllowed', true);
    if (this.pendingWindowStage !== null) {
      void this.enterImmersive(this.pendingWindowStage);
    }
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onNewWant()');
    this.pendingWant = want;
    this.pendingLaunchParam = launchParam;
    this.queueCliRequest(want);
    this.routeCardWant(want);
    this.queueOpenCatalogWant(want);
    this.queueObservingShareWant(want);
    this.queueLocationShareWant(want);
    if (this.qtAbilityCreated) {
      qpa.handleAbilityOnNewWant(this, want, launchParam);
      this.drainCliRequests();
    }
  }

  onForeground() {
    AppStorage.setOrCreate('stellariumStartupForeground', true);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onForeground()');
    this.isForeground = true;
    this.startInputStallProbe();
    this.logPrivacyProbe('ability-foreground');
    setDeepSkyImageExtractionForeground(true);
    if (!this.qtInitialized) {
      void this.startQtIfReady();
      return;
    }
    qpa.handleAbilityOnForeground(this);
    notifyLifecycle(true);
    try {
      command('setApplicationForeground', '1');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'QAbility::onForeground lifecycle bridge unavailable');
    }
    if (this.context.windowStage) {
      this.enterImmersive(this.context.windowStage);
    }
  }

  onBackground() {
    AppStorage.setOrCreate('stellariumStartupForeground', false);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onBackground()');
    this.isForeground = false;
    this.stopInputStallProbe();
    this.logPrivacyProbe('ability-background');
    setDeepSkyImageExtractionForeground(false);
    if (!this.qtInitialized) {
      return;
    }
    // Release page-owned sensor subscriptions before Qt transitions hidden.
    notifyLifecycle(false);
    try {
      command('setApplicationForeground', '0');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'QAbility::onBackground lifecycle bridge unavailable');
    }
    qpa.handleAbilityOnBackground(this);
  }

  onWindowStageDestroy() {
    this.rootContentLoaded = false;
    this.rootContentLoading = undefined;
    this.qtWindowStage = undefined;
    this.unregisterDesktopWindowListeners();
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onStageDestroy()');
    this.logPrivacyProbe('window-stage-destroy');
    if (this.qtAbilityCreated) {
      qpa.handleAbilityOnWindowStageDestroy(this);
    }
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult | Promise<AbilityConstant.OnContinueResult> {
    return this.qtAbilityCreated
      ? qpa.handleAbilityOnContinue(this, wantParam)
      : AbilityConstant.OnContinueResult.REJECT;
  }
}
