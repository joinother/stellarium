import { abilityAccessCtrl, bundleManager, common, Permissions, Want } from '@kit.AbilityKit'
import { geoLocationManager } from '@kit.LocationKit'
import { sensor } from '@kit.SensorServiceKit'
import { curves, UIContext, window } from '@kit.ArkUI'
import { uniformTypeDescriptor as utd } from '@kit.ArkData'
import { media } from '@kit.MediaKit'
import { pointer } from '@kit.InputKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { systemShare } from '@kit.ShareKit'
import { privacyManager } from '@kit.AppGalleryKit'
import { hasCurrentPrivacyConsent } from '../qability/PrivacyConsent'
import { HapticFeedback, DEFAULT_HAPTIC_ENABLED, DEFAULT_HAPTIC_INTENSITY } from '../capability/HapticFeedback'
import { createHapticFeedback } from '../capability/HarmonyHapticFeedback'
import { AstronomyCalendarController, AstronomyCalendarHostHooks, AstronomyCalendarReminderResult } from '../capability/AstronomyCalendarController'
import { AstronomyCalendarStore } from '../state/AstronomyCalendarStore'
import { AstronomyCalendarCache } from '../state/AstronomyCalendarCache'
import { AstronomyCalendarEvent, EclipseLocalProbeResult, MeteorShowerForecastResult } from '../state/AstronomyCalendarEvent'
import { RemoteCalendarEntry } from '../state/RemoteCalendarFeed'
import { RemoteCalendarFeedService } from '../capability/RemoteCalendarFeedService'
import { StationCrewService, resolveStationCrewKey } from '../capability/StationCrewService'
import { CalendarObserverContext } from '../state/AstronomyCalendarText'
import { AstronomyCalendarPanel } from '../panels/panels/AstronomyCalendarPanel'
import { WidgetStudioPanel } from '../panels/panels/WidgetStudioPanel'
import { calendarFilterToSubscriptionMapping } from '../state/AstronomyCalendarFilter'
import { NotificationTopicId, SubscriptionPresetId } from '../qability/AstronomyNotificationTiming'
import { formBindingData, formProvider } from '@kit.FormKit'
import {
  WidgetRemindedEntry,
  beginCardStoreBatch,
  endCardStoreBatch,
  readRemindedEntries,
  resolveCardDataForForm,
  syncWidgetRemindedEntries
} from '../form/FormStoreHelper'
import { AstronomyReminderItem } from '../qability/AstronomyReminderService'
import { isEngineReady } from 'libentry.so'
import { writeClipboardText } from '../qability/ClipboardService'
import { fileIo, fileUri, picker } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { image } from '@kit.ImageKit'
import { map, mapCommon, petalMaps, site } from '@kit.MapKit'
import { connection } from '@kit.NetworkKit'
import hilog from '@ohos.hilog'
import display from '@ohos.display'
import preferences from '@ohos.data.preferences'
import { LOCATION_HIERARCHY } from '../common/location/hierarchy'
import { wgs84ToGcj02Point } from '../common/location/LocationShareLink'
import { smallestAdminDivision } from '../common/location/ReverseGeocodeName'
import { LOCATION_COUNTRY_NAMES } from '../common/location/countries'
import { LOCATION_ZH_NAMES } from '../common/location/names_zh'
import { ASTRONOMY_GUIDES, AstronomyGuide, GuideState, GuideStep, guideHasSkyAtmosphere } from '../common/derive/AstronomyGuide'

import { StellariumBridgeResponse, SessionSnapshot, TonightPlanet, TonightShower, TonightEvents, WutTarget, EphemerisRow, AstroCalcContext, RtsCalendarDay, AltAzPoint, AnnualElevationPoint, ObservabilityDay, LunarElongationPoint, PlanetTimeSeriesPoint, PlanetPairDistancePoint, PlanetCalcItem, PhenomenonItem, EclipseItem, PlanetaryTransitItem, MoonPhaseItem, SeasonEvent, LangOption, HierCity, NameItem, SearchSug, WindowNativeNodeCreateInfo, ChipItem, LandscapeItem, ScriptMetadata, HeliocentricPosition, CelestialPosition, ObjectInfo, SkyCultureItem, SkyCultureRawItem, SkyCultureArtItem, SkyCultureDescriptionBlock, SkyCultureTerritoryEntry, SkyCultureTerritoryPolygon, PluginItem, Scenery3dItem, ShellAction, LocSearchItem, SavedLocation, ObjectDetailField, ObjectDetailModel, SatellitePass, StationComplexMember, KeyboardShortcutItem, ObservingTargetRecord, ObservingTargetMeta, ObservingCustomTargetInput, ObservingLocationSnapshot } from './StellariumTypes'
import { setLifecycleListener, setCardRouteListener, peekPendingCardRoute, clearPendingCardRoute } from '../common/StellariumLifecycle'
import { AudioEngine } from '../capability/AudioEngine'
import { AetherisMaterialPreset, AetherisMoodId } from '../capability/AudioCatalog'
import { I18n, LANGUAGE_DISPLAY, PROJECTION_KEYS } from './I18n'
import { DeepSkyWarmupStatus, getDeepSkyResourceWarmupStatus, isStellariumDetailMediaPreparationFailed, resolveStellariumDetailMediaAsset } from '../qability/StellariumResourceBootstrap'
import { UI_RADIUS_CONTROL, UI_RADIUS_PANEL, UI_RADIUS_SHEET, UI_RADIUS_PILL, UI_OPTION_ANIMATION_MS } from '../common/ui/UiTokens'
import { getIcon } from '../common/ui/ShellIcons'
import { MapAppEntry, loadMapApps } from '../common/location/MapAppCatalog'
import { dockItemIndex } from '../common/ui/DockGeometry'
import {
  CHROME_ROW_OFFSET,
  CHROME_ZOOM_BUTTON_SIZE,
  chromeZoomButtonLeft,
  chromeZoomButtonTop
} from '../common/ui/ChromeGeometry'
import { gyroRotateAboutAxis, gyroMultiplyQuaternions, gyroFilterDeviceVector, gyroCross, gyroRotateAboutVertical, gyroScreenAxisForDisplay, shortestGyroAzimuthDelta, wrapGyroAzimuth, gyroNormalizeVector, gyroNormalizeQuaternion, gyroConjugateQuaternion, gyroDot, gyroMagneticHeadingFromDeviceVectors } from '../common/derive/gyro'
import { dateToJD, jdToLocalTimeText, graphModeLabel, graphStartOptionLabel, planetMetricUnit, planetPairBodyName, phenomenonCaption, hecPointColor, hecLayoutPositions, hecPointLeft, hecPointTop, messierNumberOf, minorPlanetNumberOf, fmtDegMin, clamp, distance } from '../common/derive/astro'
import { resourceText, describeDecodeError, zhNameOf, zhType, planetZh, sensZh, scriptZh, scriptDesc, pluginZh, pluginDesc, pluginHostName, pluginFeatureRoute, approximateTimeZoneDisplay, panelTitleFor, celestialTitle, quickLocationLabel } from '../common/derive/labels'
import { isSafeSkyCultureArtPath, cleanSkyCultureDescription, cleanSkyCultureNarration, isCliPanelName, formatRate, configDitheringLabel, isRecordable } from '../common/derive/skycult'
import { formatObservedFullDateTime, formatObservedTime, formatObservedTimeForShare, selectObservingShareTargets } from '../common/derive/observing'
import {
  buildObservingCopyText, buildObservingExportJson, mergeImportedRecords,
  observingExportFileName, parseObservingImportText, ObservingImportResult,
  buildObservingShareLinkPayload, buildObjectShareLinkPayload,
  parseObservingFocusLink, ObservingShareLinkPayload
} from '../common/derive/observingExport'
import { nearestCityName } from '../common/derive/location'
import {
  isValidDecDegrees, isValidHourAngleHours, isValidRaHours, parseDegreesValue, parseHoursValue
} from '../common/derive/coords'
import { primaryDockActions, moreActions, observingHubActions, skyDataHubActions, automationHubActions, getCityPreset, validationFromResponse, officialLocationAliases, panelRouteParent, panelRouteRoot, inferredPanelRouteDirection, locationSearchMatchScore } from '../common/derive/actions'
import { quickActionById, quickCandidateRowsFor, quickCandidateVisibleRowsFor } from '../common/derive/quickActions'
import { pointInsideRect, pointOverlapsUiObstacle, touchScreenX, touchScreenY, touchWindowX, touchWindowY, azBarHeight, compactTopQuickY, baseCompactObjectPeekY, expandedDetailSummaryHeight, isPhoneDetailPeek, useTabletObjectInspector, useExpandedDetailSummary, railTop, expandedMainPanelLeft, panelLeft, panelRight, baseExpandedDetailSummaryX, baseExpandedDetailSummaryY, baseTabletInspectorX, baseTabletInspectorY, tabletInspectorHeight, baseBottomCardX, baseBottomCardY, expandedDockOccupiedLeft, expandedDockWidth, expandedDockLeft, dockWidthPixels, dockLeft, chromeRowPosXLeft, chromeRowPosXRight, guideCardHeight, guideCardX, guideCardY, scriptControlWidth, scriptControlX, scriptControlY, isPanelBackPoint, isDockPoint, isObjectDetailCardPoint, canShowExpandedDetailSummary, expandedDetailSummaryWidth } from '../common/derive/geometry'
import { catalogIconForModule, catalogIconForObjectType, wutCategoryOptions, wutCategoryKey, wutDirectionLabel } from '../common/derive/catalog'
import { objectInspectorDeepSkyImageName, objectInspectorFallbackVisualKind, objectInspectorPlanetTexturePath, objectInspectorStarColor } from '../common/derive/media'
import { qrQuietZonePx } from '../common/derive/qrLayout'
import { BridgeClient } from '../bridge/BridgeClient'
import { CommandPort } from '../bridge/CommandPort'
import { RocketCatalogData, RocketSimulationData, RocketSimulationRequest } from '../state/RocketLaunchTypes'
import {
  ReentryCatalogData,
  ReentryPreviewState,
  ReentrySimulationData,
  ReentrySimulationRequest
} from '../state/SpacecraftReentryTypes'
import { ReentryPlaybackHud } from '../panels/calendar/ReentryPlaybackHud'
import { ReentryPetalGlobeModal } from '../panels/calendar/ReentryPetalGlobeModal'
import { MediaPort, MediaSaveResult, ScreenCaptureState, MediaImportResult } from '../bridge/MediaPort'
import { PlatformPort } from '../bridge/PlatformPort'
import { ObservingSharePort } from '../bridge/ObservingSharePort'
import { generateBarcode, scanBarcode, scanCore } from '@kit.ScanKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { SensorPort, SensorProbeInfo } from '../bridge/SensorPort'
import { LocationPort, LocationFix } from '../bridge/LocationPort'
import { LocationController, LocationHostHooks } from '../capability/LocationController'
import { LocationStoreHostHooks, LocationDraft } from '../state/LocationStore'
import { decodeLocalImage, releaseDecodedImage } from '../common/media/ImageDecoder'
import { copyTextToClipboard } from '../common/platform/Clipboard'
import { shareFile } from '../common/platform/Share'
import { saveScreenshot, exportScreenshotToUserStorage } from '../common/platform/Screenshot'
import { speakSelectedObject } from '../common/SpeechService'
import { StartupBridge, StartupHooks } from '../capability/StartupBridge'
import { SensorController, GyroGuideLayout, SensorHostHooks } from '../capability/SensorController'
import { NotificationController, NotificationHostHooks, SyncedWidgetReminderEntry, CloudPushSyncPayload, CloudPushSyncOutcome } from '../capability/NotificationController'
import { AstronomyQuietHours } from '../qability/AstronomyNotificationPolicy'
import { AstronomySubscriptionFeedLoader, SubscriptionNativeResponse, SubscriptionObserver, SubscriptionStarlinkTrainPass, decodeSubscriptionNativeResponse } from '../capability/AstronomySubscriptionFeed'
import { PushTokenFetcher, PushTokenResult } from '../capability/PushTokenFetcher'
import { CloudPushSubscriptionService } from '../capability/CloudPushSubscriptionService'
import {
  LiveViewController,
  LiveViewCountdownRequest,
  LiveViewActiveSnapshot,
  LiveViewStartResult,
  buildLiveViewRequestFromCalendarEvent,
  buildDarkAdaptLiveViewRequest,
  buildDemoSatellitePassLiveViewRequest,
  isEventEligibleForLiveView
} from '../capability/LiveViewController'
import { SurveyController, SurveyHostHooks } from '../capability/SurveyController'
import { ARController, ARHostHooks, ArSkyRestoreSnapshot } from '../capability/ARController'
import { KeyboardShortcutController, KeyboardShortcutHostHooks, KeyboardShortcutInputHooks } from '../capability/KeyboardShortcutController'
import { TimeTransitionController, TimeTransitionHostHooks } from '../capability/TimeTransitionController'
import { publishAstronomyCard } from '../qability/AstronomyCardService'
import { CardTonightData } from '../form/AstronomyCardData'
import { RecordingController, RecordingHostHooks } from '../capability/RecordingController'
import { ObjectModelRenderer, ObjectModelRendererHostHooks } from '../capability/ObjectModelRenderer'
import { SkyInputController, SkyInputHostHooks, absoluteScaleToStarBrightness, starBrightnessToAbsoluteScale } from '../capability/SkyInputController'
import { DetailRefreshController, DetailRefreshHostHooks } from '../capability/DetailRefreshController'
import { LayerController, LayerHostHooks } from '../capability/LayerController'
import { SkyTextureStatusController, SkyTextureStatusHostHooks } from '../capability/SkyTextureStatusController'
import { NebulaTextureController, NebulaTextureHostHooks } from '../capability/NebulaTextureController'
import { OcularController } from '../capability/OcularController'
import { TelescopeController, TelescopeHostHooks } from '../capability/TelescopeController'
import { PolarScopeController, PolarScopeHostHooks, PolarScopeSessionFlags } from '../capability/PolarScopeController'
import { ViewCoordinateController, ViewCoordinateHostHooks } from '../capability/ViewCoordinateController'
import { SatelliteController, SatelliteHostHooks, SatelliteUrlSafetyOutcome } from '../capability/SatelliteController'
import { checkExternalUrlSafety, urlThreatMessage, UrlSafetyCheckResult } from '../capability/UrlSafetyGuard'
import { AstroCalcController, AstroCalcHostHooks } from '../capability/AstroCalcController'
import { ObservingListController } from '../capability/ObservingListController'
import { ObservingShareController, ObservingShareHostHooks } from '../capability/ObservingShareController'
import { ObservingProximityShare } from '../capability/ObservingProximityShare'
import { PluginFeatureController, PluginFeatureHostHooks } from '../capability/PluginFeatureController'
import { ObjectInspectorMediaController, ObjectInspectorMediaHostHooks } from '../capability/ObjectInspectorMediaController'
import { ScriptPlaybackController, ScriptPlaybackHostHooks } from '../capability/ScriptPlaybackController'
import { GuideController, GuideControllerHooks } from '../capability/GuideController'
import { SettingsController, TimeSettingsHostHooks } from '../capability/SettingsController'
import { TimeController, TimeHostHooks } from '../capability/TimeController'
import { SkyCultureController, SkyCultureHostHooks } from '../capability/SkyCultureController'
import { SkyCultureMakerController, SkyCultureMakerHostHooks } from '../capability/SkyCultureMakerController'
import { BehaviorHostHooks } from '../capability/ControllerHooks'
import { SearchController, SearchHostHooks } from '../capability/SearchController'
import { SelfTestController } from '../capability/SelfTestController'
import { TimeStore } from '../state/TimeStore'
import { SatelliteStore } from '../state/SatelliteStore'
import { ScriptStore } from '../state/ScriptStore'
import { SceneryStore } from '../state/SceneryStore'
import { ARStore } from '../state/ARStore'
import { CatalogStore } from '../state/CatalogStore'
import { MeteorStore } from '../state/MeteorStore'
import { CommandStore } from '../state/CommandStore'
import { TimeSpeedChips } from '../panels/time/TimeSpeedChips'
import { JulianDateStore } from '../state/JulianDateStore'
import { JulianDateControls } from '../panels/time/JulianDateControls'
import { SiderealTimeRow } from '../panels/time/SiderealTimeRow'
import { EquationOfTimeBlock } from '../panels/time/EquationOfTimeBlock'
import { EquationOfTimeStore } from '../state/EquationOfTimeStore'
import { DeltaTStore } from '../state/DeltaTStore'
import { TimeSettingsStore } from '../state/TimeSettingsStore'
import { SettingsChoiceButton } from '../common/ui/SettingsChoiceButton'
import { clampUiScale, uiControlHeight } from '../common/ui/UiTypography'
import { NightModeStore } from '../state/NightModeStore'
import { SettingsRepository, SettingsPersistencePort, UiSettings, UI_SETTINGS_STORE, UI_SETTINGS_KEY } from '../state/SettingsRepository'
import { accentForNightMode, slotsForNightMode, stellariumTheme, AstroColors, DEFAULT_SLOTS, ThemeSlots } from '../state/StellariumTheme'
import { TimeWheelController } from '../state/TimeWheelController'
import { BookmarkStore } from '../state/BookmarkStore'
import { BookmarkPanel } from '../panels/panels/BookmarkPanel'
import { CalendarsStore } from '../state/CalendarsStore'
import { CalendarsPanel } from '../panels/panels/CalendarsPanel'
import { MinorBodiesStore } from '../state/MinorBodiesStore'
import { MinorBodiesPanel } from '../panels/panels/MinorBodiesPanel'
import { NomenclatureStore } from '../state/NomenclatureStore'
import { NomenclaturePanel } from '../panels/panels/NomenclaturePanel'
import { SearchStore } from '../state/SearchStore'
import { ObjectDetailStore } from '../state/ObjectDetailStore'
import { GyroStore } from '../state/GyroStore'
import { WutStore } from '../state/WutStore'
import { NotificationStore } from '../state/NotificationStore'
import { SurveyStore } from '../state/SurveyStore'
import { KeyboardShortcutStore } from '../state/KeyboardShortcutStore'
import { AstroStore } from '../state/AstroStore'
import { LocationStore } from '../state/LocationStore'
import { CityChipsRow } from '../panels/location/CityChipsRow'
import { LocationPickerPanel } from '../panels/location/LocationPickerPanel'
import { LocationFullScreenMap } from '../panels/location/LocationFullScreenMap'
import { SatellitePassAlertCard } from '../panels/satellite/SatellitePassAlertCard'
import { LocationPickerStore } from '../state/LocationPickerStore'
import { LayerStore } from '../state/LayerStore'
import { LayerPresetStore } from '../state/LayerPresetStore'
import { LayerPresetBar } from '../panels/layers/LayerPresetBar'
import { LayerTabs } from '../panels/layers/LayerTabs'
import { LayerViewStore } from '../state/LayerViewStore'
import { LayerSkyTab, LayerSsoTab, LayerDsoTab, LayerMarkingsTab, LayerLandscapeTab, LayerSurveysTab } from '../panels/layers/LayerViewTabs'
import { TelescopeStore } from '../state/TelescopeStore'
import { OcularSelector } from '../panels/telescope/OcularSelector'
import { OcularMetric } from '../panels/telescope/OcularMetric'
import { Lx200Panel } from '../panels/telescope/Lx200Panel'
import { Lx200ObjectControls } from '../panels/telescope/Lx200ObjectControls'
import { SkyCultureMakerStore } from '../state/SkyCultureMakerStore'
import { SkyCultureViewStore } from '../state/SkyCultureViewStore'
import { SkyCultureSettingsStore } from '../state/SkyCultureSettingsStore'
import { AstroSelectionGuide, PhenomenonRelationMark } from '../panels/astro/AstroGuides'
import { WutTargetCard } from '../panels/astro/WutTargetCard'
import { AstroPanel } from '../panels/astro/AstroPanel'
import { InfoRow } from '../common/ui/InfoRow'
import { ObjectMediaStore } from '../state/ObjectMediaStore'
import { ObjectDataRow, StructuredDetailRow, DetailSectionTitle } from '../panels/object/DetailRows'
import { TabletInspectorMediaCard, TabletInspectorNoticeRow, TabletInspectorModelBlock, TabletInspectorProgressRow, TabletInspectorFallbackVisual } from '../panels/object/TabletInspectorMedia'
import { ObjectDataTile, ObjectMetric, ObjectScheduleTile, ObjectDetailTab, ObjectCompactMetric } from '../panels/object/DetailTiles'
import { ObjectDistanceNotice, SelectedLiveInfoRows, SelectedCoordinateRow, SelectedCoordinateRows } from '../panels/object/DetailLiveRows'
import { StructuredDetailRows } from '../panels/object/StructuredDetailRows'
import { SatellitePassDetails } from '../panels/object/SatellitePassDetails'
import { TabletInspectorMediaGroup } from '../panels/object/TabletInspectorMediaGroup'
import { PanelHeader } from '../panels/shell/PanelHeader'
import { DockButton } from '../panels/shell/DockButton'
import { CompactTopQuickControls } from '../panels/shell/CompactTopQuickControls'
import { HubActionList } from '../panels/shell/HubActionList'
import { ConstellationCultureView } from '../panels/object/ConstellationCultureView'
import { SkyCultureMakerTabs } from '../panels/skyculture/SkyCultureMakerTabs'
import { SkyCultureMakerOverview } from '../panels/skyculture/SkyCultureMakerOverview'
import { SkyCultureMakerConstellationEditor } from '../panels/skyculture/SkyCultureMakerConstellationEditor'
import { SkyCultureMakerValidationPanel } from '../panels/skyculture/SkyCultureMakerValidationPanel'
import { SearchBar } from '../panels/search/SearchBar'
import { SearchSuggestions } from '../panels/search/SearchSuggestions'
import { SearchFilterMenu } from '../panels/search/SearchFilterMenu'
import { SearchFilterChips } from '../panels/search/SearchFilterChips'
import { SearchCategoryBrowse } from '../panels/search/SearchCategoryBrowse'
import { SearchCoordinateInput } from '../panels/search/SearchCoordinateInput'
import { TimeJumpActions } from '../panels/time/TimeJumpActions'
import { ManualTimeBlock } from '../panels/time/ManualTimeBlock'
import { TimeWheelStore } from '../state/TimeWheelStore'
import { TimeWheelScrubber } from '../panels/time/TimeWheelScrubber'
import { OverlayStore } from '../state/OverlayStore'
import { PolarScopeStore } from '../state/PolarScopeStore'
import { ArchaeoStore } from '../state/ArchaeoStore'
import { NavStarsStore } from '../state/NavStarsStore'
import { MosaicStore } from '../state/MosaicStore'
import { ObservingListStore } from '../state/ObservingListStore'
import { ObservingShareCardModel } from '../state/ObservingShareStore'
import { ObservingShareCard } from '../panels/share/ObservingShareCard'
import { AudioStore } from '../state/AudioStore'
import { EphemerisStore } from '../state/EphemerisStore'
import { NebulaTextureStore } from '../state/NebulaTextureStore'
import { PluginStore } from '../state/PluginStore'
import { NavigationSettingsStore } from '../state/NavigationSettingsStore'
import { ViewSettingsStore } from '../state/ViewSettingsStore'
import { InfoWindowStore } from '../state/InfoWindowStore'
import { LanguageStore } from '../state/LanguageStore'
import { AtmosphereStore } from '../state/AtmosphereStore'
import { GuideStore } from '../state/GuideStore'
import { PointerCoordinatesPanel } from '../panels/view/PointerCoordinatesPanel'
import { ViewCenterCoordinateOverlay } from '../panels/overlay/ViewCenterCoordinateOverlay'
import { PolarScopeOverlay } from '../panels/overlay/PolarScopeOverlay'
import { ObjectInspectorMediaPreviewOverlay } from '../panels/overlay/ObjectInspectorMediaPreviewOverlay'
import { SkyCultureArtPreviewOverlay } from '../panels/overlay/SkyCultureArtPreviewOverlay'
import { ObjectInspectorModelOverlay } from '../panels/overlay/ObjectInspectorModelOverlay'
import { ToolsStore } from '../state/ToolsStore'
import { ToolsPanel } from '../panels/tools/ToolsPanel'
import { RecordingControlBar } from '../panels/tools/RecordingControlBar'
import { RecordingFocusShell } from '../panels/tools/RecordingFocusShell'
import { SessionToolStore } from '../state/SessionToolStore'
import { GyroTargetGuide } from '../panels/astro/GyroTargetGuide'
import { SkyCultureMakerPanel } from '../panels/skyculture/SkyCultureMakerPanel'
import { SkyCultureViewTab } from '../panels/skyculture/SkyCultureViewTab'
import { PanelHandle } from '../panels/shell/PanelChromeExtras'
import { ScriptFocusShell } from '../panels/shell/ScriptFocusShell'
import { CompactShell } from '../panels/shell/CompactShell'
import { HarmonyShell } from '../panels/shell/HarmonyShell'
import { HoverObservatoryShell } from '../panels/shell/HoverObservatoryShell'
import { ExpandedShell } from '../panels/shell/ExpandedShell'
import { ScriptKeyButton } from '../panels/tools/ScriptKeyButton'
import { GuideLibrary } from '../panels/guide/GuideLibrary'
import { InteractiveGuideShell } from '../panels/shell/InteractiveGuideShell'
import { AngleMeasurePanel } from '../panels/panels/AngleMeasurePanel'
import { AudioPanel } from '../panels/panels/AudioPanel'
import { Scenery3dPanel } from '../panels/panels/Scenery3dPanel'
import { ARPreviewPanel } from '../panels/ar/ARPreviewPanel'
import { CatalogsPanel } from '../panels/panels/CatalogsPanel'
import { PlacePanel } from '../panels/panels/PlacePanel'
import { CommandsPanel } from '../panels/panels/CommandsPanel'
import { NavStarsPanel } from '../panels/panels/NavStarsPanel'
import { ArchaeoLinesPanel } from '../panels/panels/ArchaeoLinesPanel'
import { MosaicCameraPanel } from '../panels/panels/MosaicCameraPanel'
import { MorePanel } from '../panels/panels/MorePanel'
import { DevToolsPanel } from '../panels/panels/DevToolsPanel'
import { AR_FEATURE_ENABLED, DEV_TOOLS_ENABLED, WIDGETS_FEATURE_ENABLED } from '../common/config/OhosFeatureFlags'
import { QuickPanel, QuickPanelStore } from '../panels/panels/QuickPanel'
import { TimePanel } from '../panels/panels/TimePanel'
import { HelpPanel } from '../panels/panels/HelpPanel'
import { MeteorShowersPanel } from '../panels/panels/MeteorShowersPanel'
import { NebulaTexturesPanel } from '../panels/panels/NebulaTexturesPanel'
import { ScriptsPanel } from '../panels/panels/ScriptsPanel'
import { LayersPanel } from '../panels/panels/LayersPanel'
import { ObservingPanel } from '../panels/panels/ObservingPanel'
import { SearchPanel } from '../panels/panels/SearchPanel'
import { ObjectPanel } from '../panels/panels/ObjectPanel'
import { SatellitesPanel } from '../panels/panels/SatellitesPanel'
import { TelescopePanel } from '../panels/panels/TelescopePanel'
import { OcularsPanel } from '../panels/panels/OcularsPanel'
import { SettingsQuickLegacyPanel } from '../panels/panels/SettingsQuickLegacyPanel'
import { SettingsPanel } from '../panels/panels/SettingsPanel'
import { ConfigFallbackPanel } from '../panels/panels/ConfigFallbackPanel'
import { SkyCultureSectionHeader, SkyCultureMetaItem, SkyCultureLabelSettingCard, SkyCultureFilterPicker } from '../panels/skyculture/SkyCultureViewParts'
import { recommendSkyCultures, yearToJulianDay } from '../common/derive/SkyCultureRecommender'
import { SatelliteGroupSelector } from '../panels/satellite/SatelliteGroupSelector'
import {
  ImageDecodeSize, HeliocentricPositionOptions, PluginFeatureRoute,
  NebulaTextureItem, NebulaTextureStatus, NebulaTextureRefreshResponse, SkyCultureMakerArtworkAnchor, SkyCultureMakerArtwork, SkyCultureMakerConstellation,
  SkyCultureMakerDraft, SkyCultureMakerIssue,
  HeliocentricOrbit, ConfigurationOption, SkyCultureVisualColors, CelestialPositionOptions,
  CelestialPositionCategory, PhenomenaOptions, PhenomenaStartOption, EphemerisOptions, RtsCalendarOptions, EclipseOptions,
  LayerPresetState, LayerPresetDefinition, LayerPresetSnapshot, LAYER_PRESET_STORE, SATELLITE_SOURCE_TITLE_STORE,
  MARKING_LAYER_ACTION_IDS, CONTENT_LAYER_ACTION_IDS, AstroCsvExport, CELESTIAL_POSITION_CATEGORIES, HELIOCENTRIC_PLANET_ORBITS,
  HELIOCENTRIC_DISTANCE_GUIDES, PHENOMENA_START_OPTIONS,
  GyroGuideProjection, SkyUiObstacle, BookmarkItem,
  BookmarkRaw, BookmarksResponse, BOOKMARK_STORE, SEARCH_HISTORY_STORE, OBSERVING_STORE, LOCATION_STORE, QUICK_PANEL_STORE, INFO_WINDOW_STORE, NIGHT_MODE_STORE, ObserverLocationRecord, OFFLINE_APPGALLERY_BUILD,
  OcularsData, OcularsResponse, PointerCoordinatesData, PointerCoordinatesResponse,
  EquationOfTimeData, ArchaeoLinesData, ArchaeoPlanetOption, SatellitesData, SatelliteListItem,
  SatelliteSource, SatelliteUpdateSettings, SatelliteSourcesResponse, CatalogHealthEntry,
  MeteorShowersData, LogResponse,
  ScreenshotResponse, SpokenTextResponse, RecordCmd,
  RecordingEntry, RecordingsResponse, RecordingDetailResponse, ScriptCaption,
  CommandCatalogEntry, ExportConfigResponse,
  MeteorShowerItem, StarCatalogItem
} from './MainWindowModels'

// Sky-texture status banner. Its visibility is driven purely by the live
// deep-sky texture state reported by getDeepSkyImageStatus: pending>0 or a
// "loading" status shows "N 项待完成", an error status shows a retry action,
// and a ready view hides it immediately. It is never retracted on a timer while
// textures are still loading. A view that keeps reporting pending textures far
// beyond any plausible load is escalated to an actionable retry state instead of
// a silent hide, so the note can never stick forever without an affordance.

interface DockPanelMemoryEntry {
  activePanel: string
  stack: string[]
  viewTab: number
  configTab: number
}

// 使域 store 能在不 import NAPI 的前提下调用桥；行为与直接调用宿主方法完全一致
// （callNativeWhenReady 仍走宿主的录制记录，默认重试参数 200ms × 60 显式传入）。
// 用具名 class 实现接口，避免 ArkTS 匿名对象字面量越界；先例 state/TimeWheelController.ets。
class HostCommandPort implements CommandPort {
  private readonly requestFn: (name: string, payload: string) => StellariumBridgeResponse
  private readonly whenReadyFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number) => void
  private readonly interactiveFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void) => void
  private readonly longRunningFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean) => void
  private readonly fireFn: (name: string, payload: string) => void

  constructor(
    requestFn: (name: string, payload: string) => StellariumBridgeResponse,
    whenReadyFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number) => void,
    interactiveFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void) => void,
    longRunningFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean) => void,
    fireFn: (name: string, payload: string) => void
  ) {
    this.requestFn = requestFn
    this.whenReadyFn = whenReadyFn
    this.interactiveFn = interactiveFn
    this.longRunningFn = longRunningFn
    this.fireFn = fireFn
  }

  request(name: string, payload: string = ''): StellariumBridgeResponse {
    return this.requestFn(name, payload)
  }

  requestWhenReady(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number): void {
    this.whenReadyFn(name, payload, onOk, onFailure, attempt, intervalMs, maxAttempts)
  }

  requestInteractive(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void): void {
    this.interactiveFn(name, payload, onOk, onFailure)
  }

  requestLongRunning(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean): void {
    this.longRunningFn(name, payload, onOk, onFailure, onProgress, maxAttempts, isCancelled)
  }

  fire(name: string, payload: string = ''): void {
    this.fireFn(name, payload)
  }
}

// 避免 ArkTS 匿名对象字面量越界；先例 HostCommandPort。
class HostMediaPort implements MediaPort {
  // 宿主 UI 上下文工厂经 configure 惰性注入（适配器在字段初始化时构造，此时 getUIContext 尚不可用）。
  private contextFactory: (() => common.UIAbilityContext) | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  fileExists(path: string): boolean {
    return fileIo.accessSync(path)
  }

  openReadOnlyFile(path: string, label: string): number {
    const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
    hilog.info(0x0000, 'StellariumArkUI',
      '[detail-media] create image source kind=%{public}s path=%{public}s fd=%{public}s',
      label, path, file.fd.toString())
    return file.fd
  }

  closeFile(fd: number, label: string): void {
    try {
      fileIo.closeSync(fd)
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] file close failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    }
  }

  createImageSource(fd: number, label: string): image.ImageSource {
    return image.createImageSource(fd)
  }

  createPixelMap(source: image.ImageSource, label: string, desiredSize?: ImageDecodeSize): Promise<image.PixelMap> {
    const pixelMapPromise = label === 'model'
      ? (desiredSize === undefined
        ? source.createPixelMapUsingAllocator({
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
          desiredDynamicRange: image.DecodingDynamicRange.SDR
        }, image.AllocatorType.SHARE_MEMORY)
        : source.createPixelMapUsingAllocator({
          desiredSize: desiredSize,
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
          desiredDynamicRange: image.DecodingDynamicRange.SDR
        }, image.AllocatorType.SHARE_MEMORY))
      : (desiredSize === undefined
        ? source.createPixelMap()
        : source.createPixelMap({ desiredSize: desiredSize }))
    if (label === 'model') {
      return pixelMapPromise.then((pixelMap: image.PixelMap) => {
        hilog.info(0x0000, 'StellariumArkUI',
          '[detail-media] decode promise settled kind=%{public}s bytes=%{public}s',
          label, pixelMap.getPixelBytesNumber().toString())
        return pixelMap
      })
    }
    return pixelMapPromise
  }

  releaseImageSource(source: image.ImageSource, label: string): void {
    source.release().catch((err: Error) => {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] image source release failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    })
  }

  releasePixelMap(pixelMap: image.PixelMap | undefined, label: string): void {
    if (pixelMap === undefined) {
      return
    }
    pixelMap.release().then(() => {
      hilog.info(0x0000, 'StellariumArkUI', '[detail-media] released pixel map kind=%{public}s', label)
    }).catch((err: Error) => {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-media] pixel map release failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
    })
  }

  saveFileAs(sourcePath: string, fileName: string, suffixLabel: string, onDone: (result: MediaSaveResult) => void): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(MediaSaveResult.Failed)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        const saveOptions = new picker.DocumentSaveOptions()
        saveOptions.newFileNames = [fileName]
        saveOptions.fileSuffixChoices = [suffixLabel]
        const selectedUris = await new picker.DocumentViewPicker(context).save(saveOptions)
        if (selectedUris.length === 0 || selectedUris[0].length === 0) {
          onDone(MediaSaveResult.Cancelled)
          return
        }
        await fileIo.copy(fileUri.getUriFromPath(sourcePath), selectedUris[0])
        onDone(MediaSaveResult.Saved)
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Export file failed: %{public}s', String(error))
        onDone(MediaSaveResult.Failed)
      }
    }
    void run()
  }

  saveTextFileAs(text: string, fileName: string, suffixLabel: string, onDone: (result: MediaSaveResult) => void): void {
    const factory = this.contextFactory
    if (factory === null) {
      onDone(MediaSaveResult.Failed)
      return
    }
    const run = async (): Promise<void> => {
      try {
        const context = factory()
        const saveOptions = new picker.DocumentSaveOptions()
        saveOptions.newFileNames = [fileName]
        saveOptions.fileSuffixChoices = [suffixLabel]
        const selectedUris = await new picker.DocumentViewPicker(context).save(saveOptions)
        if (selectedUris.length === 0 || selectedUris[0].length === 0) {
          onDone(MediaSaveResult.Cancelled)
          return
        }
        const scratchPath = context.cacheDir + '/' + fileName
        const file = fileIo.openSync(scratchPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE)
        const encoder = new util.TextEncoder('utf-8')
        const bytes = encoder.encodeInto(text)
        fileIo.writeSync(file.fd, bytes.buffer)
        fileIo.closeSync(file)
        await fileIo.copy(fileUri.getUriFromPath(scratchPath), selectedUris[0])
        try { fileIo.unlinkSync(scratchPath) } catch (error) {}
        onDone(MediaSaveResult.Saved)
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Export text file failed: %{public}s', String(error))
        onDone(MediaSaveResult.Failed)
      }
    }
    void run()
  }

  deleteFile(path: string): void {
    try {
      fileIo.unlinkSync(path)
    } catch (error) {
    }
  }

  pickDocumentToDir(dirName: string, fileSuffixFilters: string[], fallbackFileName: string): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = fileSuffixFilters
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/' + dirName
      fileIo.mkdirSync(importDir, true)
      const sourceName = selectedUris[0].substring(selectedUris[0].lastIndexOf('/') + 1).replace(/[^A-Za-z0-9._-]/g, '_')
      const sourcePath = importDir + '/' + (sourceName.length > 0 ? sourceName : fallbackFileName)
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(sourcePath))
      const imported: MediaImportResult = { cancelled: false, path: sourcePath }
      return imported
    }
    return run()
  }

  // 后缀过滤、单文件、源名清洗 `[^A-Za-z0-9._-]` → `_`、importDir 落盘；最终名由 buildFileName 提供）。
  pickDocumentToDirNamed(dirName: string, fileSuffixFilters: string[], buildFileName: (sourceName: string) => string): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = fileSuffixFilters
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/' + dirName
      fileIo.mkdirSync(importDir, true)
      const sourceName = selectedUris[0].substring(selectedUris[0].lastIndexOf('/') + 1).replace(/[^A-Za-z0-9._-]/g, '_')
      const sourcePath = importDir + '/' + buildFileName(sourceName)
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(sourcePath))
      const imported: MediaImportResult = { cancelled: false, path: sourcePath }
      return imported
    }
    return run()
  }

  importScriptDocument(): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = ['Stellarium 脚本|.ssc']
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelledResult: MediaImportResult = { cancelled: true, path: '' }
        return cancelledResult
      }
      const scriptDir = context.filesDir + '/stellarium_userdir/scripts'
      fileIo.mkdirSync(scriptDir, true)
      const baseName = HostMediaPort.scriptImportFileName(selectedUris[0])
      let fileName = baseName
      let destinationPath = scriptDir + '/' + fileName
      if (fileIo.accessSync(destinationPath)) {
        fileName = baseName.replace(/\.ssc$/i, '') + '-' + Date.now().toString() + '.ssc'
        destinationPath = scriptDir + '/' + fileName
      }
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(destinationPath))
      const imported: MediaImportResult = { cancelled: false, path: destinationPath }
      return imported
    }
    return run()
  }

  private static scriptImportFileName(uri: string): string {
    let name = uri.substring(uri.lastIndexOf('/') + 1)
    const queryIndex = name.indexOf('?')
    if (queryIndex >= 0) name = name.substring(0, queryIndex)
    try {
      name = decodeURIComponent(name)
    } catch (_error) {
    }
    name = name.trim().replace(/[\\/:*?"<>|\u0000-\u001F]/g, '_')
    if (name.length === 0 || !name.toLowerCase().endsWith('.ssc')) {
      name = 'imported-' + Date.now().toString() + '.ssc'
    }
    if (name.length > 120) {
      name = name.substring(0, 116) + '.ssc'
    }
    return name
  }

  importLandscapeDocument(): Promise<MediaImportResult> {
    const factory = this.contextFactory
    if (factory === null) {
      const missing: MediaImportResult = { cancelled: true, path: '' }
      return Promise.resolve(missing)
    }
    const run = async (): Promise<MediaImportResult> => {
      const context = factory()
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = ['Stellarium 地景 ZIP|.zip']
      options.maxSelectNumber = 1
      const selectedUris = await new picker.DocumentViewPicker(context).select(options)
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        const cancelled: MediaImportResult = { cancelled: true, path: '' }
        return cancelled
      }
      const importDir = context.filesDir + '/stellarium_userdir/landscape-imports'
      fileIo.mkdirSync(importDir, true)
      const baseName = HostMediaPort.landscapeImportFileName(selectedUris[0])
      let fileName = baseName
      let destinationPath = importDir + '/' + fileName
      if (fileIo.accessSync(destinationPath)) {
        fileName = baseName.replace(/\.zip$/i, '') + '-' + Date.now().toString() + '.zip'
        destinationPath = importDir + '/' + fileName
      }
      await fileIo.copy(selectedUris[0], fileUri.getUriFromPath(destinationPath))
      const imported: MediaImportResult = { cancelled: false, path: destinationPath }
      return imported
    }
    return run()
  }

  private static landscapeImportFileName(uri: string): string {
    let name = uri.substring(uri.lastIndexOf('/') + 1)
    const queryIndex = name.indexOf('?')
    if (queryIndex >= 0) name = name.substring(0, queryIndex)
    try { name = decodeURIComponent(name) } catch (_error) {}
    name = name.trim().replace(/[\\/:*?"<>|\u0000-\u001F]/g, '_')
    if (name.length === 0 || !name.toLowerCase().endsWith('.zip')) name = 'imported-landscape-' + Date.now().toString() + '.zip'
    if (name.length > 120) name = name.substring(0, 116) + '.zip'
    return name
  }

  // ── 对象模型渲染：worker 光栅化结果的像素图创建与 PNG 回退读回。 ──
  createPixelMapFromRgba(pixels: ArrayBuffer, width: number, height: number, label: string): Promise<image.PixelMap> {
    return image.createPixelMap(pixels, {
      size: { width: width, height: height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.UNPREMUL,
      editable: false
    }).then((pixelMap: image.PixelMap) => {
      hilog.info(0x0000, 'StellariumArkUI',
        '[detail-model] render pixel map created kind=%{public}s bytes=%{public}s',
        label, pixelMap.getPixelBytesNumber().toString())
      return pixelMap
    })
  }

  readPixelMapPixels(pixelMap: image.PixelMap, buffer: ArrayBuffer, label: string): void {
    try {
      pixelMap.readPixelsToBufferSync(buffer)
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[detail-model] pixel readback failed kind=%{public}s error=%{public}s',
        label, JSON.stringify(err))
      throw err as Error
    }
  }

  // store/控制器不 import fileIo）。尺寸不符或 IO 失败抛 Error，语义与原地一致。
  readRawSidecar(path: string, expectedBytes: number, label: string): ArrayBuffer {
    let file: fileIo.File | undefined = undefined
    try {
      const pixels = new ArrayBuffer(expectedBytes)
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const bytesRead = fileIo.readSync(file.fd, pixels)
      fileIo.closeSync(file)
      file = undefined
      if (bytesRead !== expectedBytes) {
        throw new Error(label + ' has unexpected size: ' + bytesRead.toString())
      }
      return pixels
    } catch (err) {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file)
        } catch (_closeErr) { }
      }
      throw err as Error
    }
  }

  readTextFile(path: string, maxBytes: number, label: string): string {
    const buffer = this.readBinaryFile(path, maxBytes, label)
    const decoder = util.TextDecoder.create('utf-8')
    const text = decoder.decodeToString(new Uint8Array(buffer))
    // Windows 编辑器可能写入 UTF-8 BOM；JSON.parse 不接受它。
    return text.charCodeAt(0) === 0xFEFF ? text.substring(1) : text
  }

  readBinaryFile(path: string, maxBytes: number, label: string): ArrayBuffer {
    let file: fileIo.File | undefined = undefined
    try {
      const stat = fileIo.statSync(path)
      if (stat.size <= 0 || stat.size > maxBytes) {
        throw new Error(label + ' has invalid size: ' + stat.size.toString())
      }
      const buffer = new ArrayBuffer(stat.size)
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const bytesRead = fileIo.readSync(file.fd, buffer)
      fileIo.closeSync(file)
      file = undefined
      if (bytesRead !== stat.size) {
        throw new Error(label + ' short read: ' + bytesRead.toString() + '/' + stat.size.toString())
      }
      return buffer
    } catch (err) {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file)
        } catch (_closeErr) { }
      }
      throw err as Error
    }
  }

  // ── 屏幕录制：NAPI 细节收在本具名适配器，控制器只依赖端口。 ──
  private screenCapture?: media.AVScreenCaptureRecorder
  private screenCaptureFile?: fileIo.File

  screenVideoDir(): string {
    const factory = this.contextFactory
    if (factory === null) {
      return ''
    }
    return factory().filesDir + '/recordings/videos'
  }

  makeDir(path: string): void {
    // 目标目录已存在时 fileIo.mkdirSync(path, true) 仍会抛 EEXIST("File exists")，
    // 未捕获会中断整个屏幕录制启动（表现为“没有生成有效视频”）。建目录只需 best-effort。
    try { fileIo.mkdirSync(path, true) } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'makeDir failed path=%{public}s err=%{public}s', path, String(error))
    }
  }

  fileSize(path: string): number {
    try {
      return fileIo.statSync(path).size
    } catch (error) {
      return 0
    }
  }

  hasActiveScreenCapture(): boolean {
    return this.screenCapture !== undefined
  }

  private closeScreenCaptureFile(): void {
    if (this.screenCaptureFile !== undefined) {
      try { fileIo.closeSync(this.screenCaptureFile.fd) } catch (error) {}
      this.screenCaptureFile = undefined
    }
  }

  async beginScreenCapture(filePath: string, onState: (state: ScreenCaptureState) => void, onError: (message: string) => void): Promise<void> {
    this.screenCaptureFile = fileIo.openSync(filePath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC)
    const displayInfo = display.getDefaultDisplaySync()
    const frameWidth = Math.max(64, Math.floor(displayInfo.width / 64) * 64)
    const frameHeight = Math.max(2, Math.floor(displayInfo.height / 2) * 2)
    const recorder = await media.createAVScreenCaptureRecorder()
    this.screenCapture = recorder
    recorder.on('stateChange', (state: media.AVScreenCaptureStateCode) => {
      if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STARTED) {
        onState(ScreenCaptureState.Started)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_CANCELED) {
        onState(ScreenCaptureState.Canceled)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_USER) {
        onState(ScreenCaptureState.StoppedByUser)
      } else if (state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_INTERRUPTED_BY_OTHER ||
        state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_CALL ||
        state === media.AVScreenCaptureStateCode.SCREENCAPTURE_STATE_STOPPED_BY_USER_SWITCHES) {
        onState(ScreenCaptureState.Interrupted)
      }
    })
    recorder.on('error', (error) => {
      hilog.error(0x0000, 'StellariumArkUI', 'Screen capture error: %{public}s', String(error))
      onError('录屏失败')
    })
    const file = this.screenCaptureFile
    const config: media.AVScreenCaptureRecordConfig = {
      fd: file.fd,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
      videoBitrate: 10000000,
      displayId: displayInfo.id,
      fillMode: media.AVScreenCaptureFillMode.PRESERVE_ASPECT_RATIO,
      preset: media.AVScreenCaptureRecordPreset.SCREEN_RECORD_PRESET_H264_AAC_MP4
    }
    await recorder.init(config)
    await recorder.startRecording()
  }

  async stopScreenCapture(): Promise<void> {
    const recorder = this.screenCapture
    this.screenCapture = undefined
    if (recorder !== undefined) {
      try { recorder.off('stateChange') } catch (error) {}
      try { recorder.off('error') } catch (error) {}
      try { await recorder.stopRecording() } catch (error) {}
      try { await recorder.release() } catch (error) {}
    }
    this.closeScreenCaptureFile()
  }

  async releaseScreenCapture(): Promise<void> {
    const recorder = this.screenCapture
    this.screenCapture = undefined
    if (recorder !== undefined) {
      try { recorder.off('stateChange') } catch (error) {}
      try { recorder.off('error') } catch (error) {}
      try { await recorder.release() } catch (error) {}
    }
    this.closeScreenCaptureFile()
  }

  async saveVideoToGallery(path: string): Promise<boolean> {
    const factory = this.contextFactory
    if (factory === null) {
      return false
    }
    try {
      const context = factory()
      const helper = photoAccessHelper.getPhotoAccessHelper(context)
      const request = photoAccessHelper.MediaAssetChangeRequest.createVideoAssetRequest(
        context, fileUri.getUriFromPath(path))
      await helper.applyChanges(request)
      return true
    } catch (error) {
      hilog.error(0x0000, 'StellariumArkUI', 'Save video to gallery failed: %{public}s', String(error))
      return false
    }
  }

  setPointerVisible(visible: boolean): void {
    try {
      if (canIUse('SystemCapability.MultimodalInput.Input.Pointer')) {
        pointer.setPointerVisibleSync(visible)
      }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'setPointerVisible failed: %{public}s', String(error))
    }
  }
}

class HostPlatformPort implements PlatformPort {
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
}

interface SkyHoverPickCandidate {
  name?: string
  englishName?: string
  type?: string
  objectType?: string
  magnitude?: number
}

interface SkyHoverProbeResponse extends StellariumBridgeResponse {
  found?: boolean
  pickCandidates?: SkyHoverPickCandidate[]
}

// 宿主 → SensorPort 的具名适配器。转发 sensor.* 查询/订阅/退订。
class HostSensorPort implements SensorPort {
  // 控制器只给 label（不 import sensor 命名空间），适配器在此映射到 SensorId。
  private static sensorIdForLabel(label: string): sensor.SensorId {
    if (label === 'gyroscope') return sensor.SensorId.GYROSCOPE
    if (label === 'gravity') return sensor.SensorId.GRAVITY
    if (label === 'magnetic-field') return sensor.SensorId.MAGNETIC_FIELD
    if (label === 'orientation-fallback') return sensor.SensorId.ORIENTATION
    return sensor.SensorId.ROTATION_VECTOR
  }

  // 2in1 桌面设备（如 MateBook Pro）的 SensorService 会暴露 virtual_gyro / virtual_acc 占位传感器，
  // 并非真实物理陀螺仪；据此过滤虚拟/模拟传感器，避免在无硬件陀螺仪设备上误显示陀螺仪入口。
  static isVirtualSensor(info: SensorProbeInfo | undefined): boolean {
    if (info === undefined) return false
    const name = (info.sensorName || '').toLowerCase()
    return name.indexOf('virtual') >= 0 || name.indexOf('mock') >= 0
  }

  probeSensor(label: string): SensorProbeInfo | undefined {
    const sensorType = HostSensorPort.sensorIdForLabel(label)
    try {
      const info = sensor.getSingleSensorSync(sensorType)
      hilog.info(0x0000, 'StellariumArkUI', '[gyro-probe] sensor=%{public}s supported=true name=%{public}s vendor=%{public}s',
        label, info.sensorName, info.vendorName)
      return { sensorName: info.sensorName, vendorName: info.vendorName }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gyro-probe] sensor=%{public}s supported=false error=%{public}s', label, JSON.stringify(error))
      return undefined
    }
  }

  subscribeRotationVector(callback: (data: sensor.RotationVectorResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.ROTATION_VECTOR, callback, { interval: intervalNs })
  }

  unsubscribeRotationVector(callback: (data: sensor.RotationVectorResponse) => void): void {
    sensor.off(sensor.SensorId.ROTATION_VECTOR, callback)
  }

  subscribeOrientation(callback: (data: sensor.OrientationResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.ORIENTATION, callback, { interval: intervalNs })
  }

  unsubscribeOrientation(callback: (data: sensor.OrientationResponse) => void): void {
    sensor.off(sensor.SensorId.ORIENTATION, callback)
  }

  subscribeGravity(callback: (data: sensor.GravityResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.GRAVITY, callback, { interval: intervalNs })
  }

  unsubscribeGravity(callback: (data: sensor.GravityResponse) => void): void {
    sensor.off(sensor.SensorId.GRAVITY, callback)
  }

  subscribeMagneticField(callback: (data: sensor.MagneticFieldResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.MAGNETIC_FIELD, callback, { interval: intervalNs })
  }

  unsubscribeMagneticField(callback: (data: sensor.MagneticFieldResponse) => void): void {
    sensor.off(sensor.SensorId.MAGNETIC_FIELD, callback)
  }
}

// 宿主 → LocationPort 的具名适配器。承载 abilityAccessCtrl / geoLocationManager /
// @ohos.data.preferences 三处 NAPI，使 LocationController 不 import NAPI。
// UI 上下文工厂经 configure 惰性注入（适配器在字段初始化时构造，此时 getUIContext 尚不可用）。
// 观测记录分享图适配器：picker/图片/二维码/快照/PNG 编码/文件清理都收在宿主侧。
// ObservingListController / 面板只依赖 ObservingSharePort。
class HostObservingSharePort implements ObservingSharePort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private uiContextFactory: (() => UIContext) | null = null
  private expandedFactory: (() => boolean) | null = null
  private readonly mediaPort: MediaPort
  private readonly platformPort: PlatformPort

  constructor(mediaPort: MediaPort, platformPort: PlatformPort) {
    this.mediaPort = mediaPort
    this.platformPort = platformPort
  }

  configure(contextFactory: () => common.UIAbilityContext, uiContextFactory: () => UIContext,
    expandedFactory: () => boolean): void {
    this.contextFactory = contextFactory
    this.uiContextFactory = uiContextFactory
    this.expandedFactory = expandedFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) throw new Error('HostObservingSharePort not configured')
    return factory()
  }

  cacheDir(): string {
    return this.context().cacheDir
  }

  async resolveDetailAsset(relativePath: string): Promise<string> {
    try {
      const context = this.context()
      const resolvedPath = await resolveStellariumDetailMediaAsset(context.getApplicationContext(), relativePath)
      if (resolvedPath.length === 0) return ''
      const absolute = context.getApplicationContext().filesDir + '/stellarium/' + resolvedPath
      return this.fileExists(absolute) ? absolute : ''
    } catch (_e) {
      return ''
    }
  }

  ensureDir(path: string): void {
    try {
      fileIo.mkdirSync(path, true)
    } catch (_e) {
      // 目录已存在。
    }
  }

  fileSize(path: string): number {
    try {
      return fileIo.statSync(path).size
    } catch (_e) {
      return 0
    }
  }

  // 分享缓存只保留最近 keepCount 个 UI 分享文件；CLI 固定路径不参与删除。
  pruneShareCache(dir: string, keepPath: string, keepCount: number): void {
    try {
      const names = fileIo.listFileSync(dir)
      const paths: string[] = []
      const times: number[] = []
      for (const name of names) {
        if (!name.startsWith('observing-share-') || !name.endsWith('.png')) continue
        const path = dir + '/' + name
        if (path === keepPath) continue
        try {
          paths.push(path)
          times.push(fileIo.statSync(path).mtime)
        } catch (_e) {
          // 文件在扫描期间被删除时跳过。
        }
      }
      while (paths.length > keepCount) {
        let oldest = 0
        for (let i = 1; i < paths.length; i++) {
          if (times[i] < times[oldest]) oldest = i
        }
        try {
          fileIo.unlinkSync(paths[oldest])
        } catch (_e) {
          // 删除失败时仅放弃本次清理。
        }
        paths.splice(oldest, 1)
        times.splice(oldest, 1)
      }
    } catch (_e) {
      // 目录不存在或无权限时忽略。
    }
  }

  async pickHeroImage(): Promise<string> {
    try {
      const context = this.context()
      const picker = new photoAccessHelper.PhotoViewPicker()
      const options = new photoAccessHelper.PhotoSelectOptions()
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
      options.maxSelectNumber = 1
      const result = await picker.select(options)
      if (result.photoUris.length === 0) return ''
      const uri = result.photoUris[0]
      const dir = context.filesDir + '/observing-hero'
      try {
        fileIo.mkdirSync(dir, true)
      } catch (_e) {
        // 目录已存在。
      }
      const lower = uri.toLowerCase()
      const dot = lower.lastIndexOf('.')
      let extension = 'jpg'
      if (dot > 0) {
        const candidate = lower.substring(dot + 1).replace(/[^a-z0-9]/g, '')
        if (candidate.length > 0 && candidate.length <= 5) extension = candidate
      }
      const name = Date.now().toString(36) + Math.floor(Math.random() * 1679616).toString(36) + '.' + extension
      const destination = dir + '/' + name
      const sourceFile = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY)
      try {
        await fileIo.copyFile(sourceFile.fd, destination)
      } finally {
        fileIo.closeSync(sourceFile)
      }
      return destination
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] pick hero image failed: %{public}s', String(error))
      return ''
    }
  }

  async decodeImage(path: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap> {
    // 沙箱绝对路径不能直接传给 image.createImageSource（file:// URI 在真机上
    // 解析失败）；用 fd 与详情卡同一解码路径（ObjectInspectorMediaController）。
    const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
    const source = image.createImageSource(file.fd)
    try {
      return await this.pixelMapFromSource(source, maxWidth, maxHeight)
    } finally {
      try {
        source.release()
      } catch (_error) {
        // 已释放。
      }
      try {
        fileIo.closeSync(file)
      } catch (_error) {
        // 已关闭。
      }
    }
  }

  // 预渲染行星艺术图（calendar_*_detail）直接来自 app.media 资源，避免等距圆柱贴图
  // 全出血裁成一条云带。资源名由 observingHeroPlanetArtName 纯函数给出。
  async decodeMediaImage(resName: string, maxWidth: number, maxHeight: number): Promise<image.PixelMap> {
    const bytes = await this.context().resourceManager.getMediaByName(resName)
    const source = image.createImageSource(bytes.buffer as ArrayBuffer)
    try {
      return await this.pixelMapFromSource(source, maxWidth, maxHeight)
    } finally {
      try {
        source.release()
      } catch (_error) {
        // 已释放。
      }
    }
  }

  // 同步取尺寸：异步 getImageInfo() 在个别真机/图片上可能长期不 settle，
  // 分享管线宁可解码失败也不能卡死（外层有看门狗兜底）。
  private async pixelMapFromSource(source: image.ImageSource, maxWidth: number,
    maxHeight: number): Promise<image.PixelMap> {
    const info = source.getImageInfoSync()
    const width = info.size.width
    const height = info.size.height
    const scale = Math.min(1, Math.min(maxWidth / width, maxHeight / height))
    const desiredWidth = Math.max(1, Math.round(width * scale))
    const desiredHeight = Math.max(1, Math.round(height * scale))
    return await source.createPixelMap({ desiredSize: { width: desiredWidth, height: desiredHeight } })
  }

  async generateQr(text: string, size: number): Promise<image.PixelMap> {
    const rawSize = Math.max(256, size * 2)
    const raw = await generateBarcode.createBarcode(text, {
      scanType: scanCore.ScanType.QR_CODE,
      width: rawSize,
      height: rawSize,
      margin: 1,
      level: generateBarcode.ErrorCorrectionLevel.LEVEL_M,
      // 6 位十六进制：真机上带 alpha 的 0xFFFFFFFF 会被忽略并留下透明背景，
      // 导致静区被渲染成模块色/黑底，二维码与白底之间出现黑框。
      backgroundColor: 0xFFFFFF,
      pixelMapColor: 0x000000
    })
    return await this.normalizeQrToSymbol(raw, size)
  }

  // ScanKit 的位图在真机上可能是「蓝模块 + 黑色/透明背景」，直接伸缩会把黑底
  // 一起留下，二维码在灰度相机里无法识别。这里读取原始像素，按模块色/alpha
  // 找到符号包围盒，再重建一张纯黑模块 + 纯白底的新位图；留白交给卡片底板
  // 统一控制（大码 14px / 小码 7px）。任何一步失败都退回原始位图。
  private async normalizeQrToSymbol(raw: image.PixelMap, target: number): Promise<image.PixelMap> {
    try {
      const info = raw.getImageInfoSync()
      const width = info.size.width
      const height = info.size.height
      if (width <= 0 || height <= 0) throw new Error('QR image has empty bounds')
      if (info.pixelFormat !== image.PixelMapFormat.RGBA_8888 &&
        info.pixelFormat !== image.PixelMapFormat.BGRA_8888) {
        throw new Error('QR pixel format is not RGBA/BGRA')
      }
      const stride = info.stride > 0 ? info.stride : width * 4
      const buffer = new ArrayBuffer(stride * height)
      await raw.readPixelsToBuffer(buffer)
      const bytes = new Uint8Array(buffer)
      const bgra = info.pixelFormat === image.PixelMapFormat.BGRA_8888
      const rOff = bgra ? 2 : 0
      const bOff = bgra ? 0 : 2
      const total = width * height
      let transparent = 0
      let blue = 0
      for (let y = 0; y < height; y++) {
        const row = y * stride
        for (let x = 0; x < width; x++) {
          const p = row + x * 4
          if (bytes[p + 3] < 128) transparent++
          const b = bytes[p + bOff]
          if (b > 150 && b > bytes[p + rOff] + 60 && b > bytes[p + 1] + 40) blue++
        }
      }
      const usesAlpha = transparent > total * 0.15
      const hasBlue = blue > total * 0.05
      const isModule = (p: number): boolean => {
        if (usesAlpha) return bytes[p + 3] >= 128
        if (hasBlue) {
          const b = bytes[p + bOff]
          return b > 150 && b > bytes[p + rOff] + 60 && b > bytes[p + 1] + 40
        }
        return bytes[p] < 128 && bytes[p + 1] < 128 && bytes[p + 2] < 128
      }
      let minX = width
      let minY = height
      let maxX = -1
      let maxY = -1
      for (let y = 0; y < height; y++) {
        const row = y * stride
        for (let x = 0; x < width; x++) {
          if (!isModule(row + x * 4)) continue
          if (x < minX) minX = x
          if (y < minY) minY = y
          if (x > maxX) maxX = x
          if (y > maxY) maxY = y
        }
      }
      if (maxX < minX || maxY < minY) throw new Error('QR symbol bounds not found')
      // ScanKit may paint its quiet zone with the module color when the
      // background option is ignored, leaving a solid foreground frame between
      // the QR and the white tile. Strip full-module border rows/columns
      // (two at a time to avoid eating a genuine QR edge row) so only the
      // symbol remains; the white tile supplies the real quiet zone.
      const rowFullModule = (y: number): boolean => {
        const row = y * stride
        for (let x = minX; x <= maxX; x++) {
          if (!isModule(row + x * 4)) return false
        }
        return true
      }
      const colFullModule = (x: number): boolean => {
        for (let y = minY; y <= maxY; y++) {
          if (!isModule(y * stride + x * 4)) return false
        }
        return true
      }
      for (let pass = 0; pass < 8; pass++) {
        let changed = false
        while (minY + 1 < maxY && rowFullModule(minY) && rowFullModule(minY + 1)) {
          minY++
          changed = true
        }
        while (maxY > minY + 1 && rowFullModule(maxY) && rowFullModule(maxY - 1)) {
          maxY--
          changed = true
        }
        while (minX + 1 < maxX && colFullModule(minX) && colFullModule(minX + 1)) {
          minX++
          changed = true
        }
        while (maxX > minX + 1 && colFullModule(maxX) && colFullModule(maxX - 1)) {
          maxX--
          changed = true
        }
        if (!changed) break
      }
      const spanX = maxX - minX + 1
      const spanY = maxY - minY + 1
      if (spanX < width * 0.2 || spanY < height * 0.2) throw new Error('QR symbol bounds too small')
      const side = Math.max(spanX, spanY)
      let sx = Math.round((minX + maxX + 1) / 2 - side / 2)
      let sy = Math.round((minY + maxY + 1) / 2 - side / 2)
      let sw = side
      let sh = side
      if (sx < 0) { sw += sx; sx = 0 }
      if (sy < 0) { sh += sy; sy = 0 }
      if (sx + sw > width) sw = width - sx
      if (sy + sh > height) sh = height - sy
      if (sw < 2 || sh < 2) throw new Error('QR source crop too small')
      // 按模块数烘焙 ≥4 模块静区（§16.2.2）。左上角定位图案是 7 模块实心 run，
      // 用它估算模块数；估算失败按 v1（21 模块）保守留白。
      let finderRun = 0
      const finderRow = minY * stride
      for (let x = minX; x <= maxX; x++) {
        if (!isModule(finderRow + x * 4)) break
        finderRun++
      }
      const quiet = qrQuietZonePx(Math.max(spanX, spanY), finderRun, target)
      const inner = target - quiet * 2
      if (inner <= 0) throw new Error('QR quiet zone leaves no symbol area')
      const outBuffer = new ArrayBuffer(target * target * 4)
      const out = new Uint8Array(outBuffer)
      for (let y = 0; y < target; y++) {
        for (let x = 0; x < target; x++) {
          const o = (y * target + x) * 4
          const inside = x >= quiet && y >= quiet && x < quiet + inner && y < quiet + inner
          let dark = false
          if (inside) {
            const srcX = sx + Math.floor((x - quiet) * sw / inner)
            const srcY = sy + Math.floor((y - quiet) * sh / inner)
            dark = isModule(srcY * stride + srcX * 4)
          }
          // 近黑深蓝（SC_BG_TOP）与主题一致，亮度仍足够让相机按黑色二值化。
          out[o] = dark ? 11 : 255
          out[o + 1] = dark ? 18 : 255
          out[o + 2] = dark ? 32 : 255
          out[o + 3] = 255
        }
      }
      const normalized = await image.createPixelMap(outBuffer, {
        size: { width: target, height: target },
        // 输入缓冲默认按 BGRA 解释；显式声明 RGBA，避免深蓝模块被读成棕红。
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false
      })
      raw.release()
      return normalized
    } catch (error) {
      try {
        raw.release()
      } catch (_e) {
        // 已在其他路径释放。
      }
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] QR normalize failed: %{public}s', String(error))
      // 不回调原始位图：ScanKit 可能返回蓝模块+黑底，直接使用会得到无法扫描的黑框二维码。
      // 交给调用方置 qrFailed，显示失败占位并引导 JSON 导出（§16.2.3）。
      throw new Error('QR normalization failed: ' + String(error))
    }
  }

  async captureCard(id: string): Promise<image.PixelMap> {
    const factory = this.uiContextFactory
    if (factory === null) throw new Error('HostObservingSharePort not configured')
    return await factory().getComponentSnapshot().get(id, { waitUntilRenderFinished: true })
  }

  async packPng(pixelMap: image.PixelMap, path: string): Promise<void> {
    const packer = image.createImagePacker()
    const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    try {
      await packer.packToFile(pixelMap, file.fd, { format: 'image/png', quality: 100 })
    } finally {
      fileIo.closeSync(file)
      try {
        await packer.release()
      } catch (_error) {
        // 已释放。
      }
    }
  }

  releasePixelMap(pixelMap: image.PixelMap | undefined): void {
    if (pixelMap === undefined) return
    try {
      pixelMap.release()
    } catch (_error) {
      // 已释放。
    }
  }

  sharePng(path: string, fileName: string, onDone: (ok: boolean) => void): void {
    const expanded = this.expandedFactory !== null ? this.expandedFactory() : true
    this.platformPort.shareFile(path, utd.UniformDataType.PNG, fileName,
      I18n.t('obs_share_system_title'), 'obs-share', expanded, onDone)
  }

  savePngAs(path: string, fileName: string, onDone: (result: MediaSaveResult) => void): void {
    this.mediaPort.saveFileAs(path, fileName, I18n.t('obs_save_png_filter'), onDone)
  }

  deleteFile(path: string): void {
    this.mediaPort.deleteFile(path)
  }

  fileExists(path: string): boolean {
    return this.mediaPort.fileExists(path)
  }
}

class HostLocationPort implements LocationPort {
  private contextFactory: (() => common.UIAbilityContext) | null = null
  private locationWatchCallback: ((loc: geoLocationManager.Location) => void) | null = null

  configure(contextFactory: () => common.UIAbilityContext): void {
    this.contextFactory = contextFactory
  }

  private context(): common.UIAbilityContext {
    const factory = this.contextFactory
    if (factory === null) {
      throw new Error('HostLocationPort not configured')
    }
    return factory()
  }

  hasPreciseLocationPermission(): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION)
      const tokenId = bundleInfo.appInfo.accessTokenId
      const atManager = abilityAccessCtrl.createAtManager()
      const status = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.LOCATION')
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED
    } catch (_err) {
      return false
    }
  }

  async requestLocationPermissions(): Promise<string> {
    const context = this.context()
    const atManager = abilityAccessCtrl.createAtManager()
    const permissions: Array<Permissions> = [
      'ohos.permission.APPROXIMATELY_LOCATION',
      'ohos.permission.LOCATION'
    ]
    const permissionResult = await atManager.requestPermissionsFromUser(context, permissions)
    const results = permissionResult.authResults
    hilog.info(0x0000, 'StellariumArkUI', '[gps] permission results=%{public}s',
      JSON.stringify(results))
    // The second entry is precise LOCATION and is required for GNSS altitude.
    if (results.length > 1 && results[1] === 0) return 'precise'
    if (results.length > 0 && results[0] === 0) return 'approximate'
    return 'denied'
  }

  async getCurrentLocation(): Promise<LocationFix> {
    // Use the single-fix accuracy priority rather than the old
    // DAILY_LIFE_SERVICE request: the low-power path may return a
    // network-derived fix whose altitude is 0 or absent. GNSS is allowed to
    // take a little longer here because the location panel waits explicitly.
    const current = await geoLocationManager.getCurrentLocation({
      locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_ACCURACY,
      locatingTimeoutMs: 10000,
      needPoi: false
    })
    const altitude = Number.isFinite(current.altitude) ? current.altitude : 0
    hilog.info(0x0000, 'StellariumArkUI',
      '[gps] fix lat=%{public}s lon=%{public}s alt=%{public}s altAcc=%{public}s acc=%{public}s',
      current.latitude.toString(), current.longitude.toString(), altitude.toString(),
      current.altitudeAccuracy === undefined ? 'unknown' : current.altitudeAccuracy.toString(),
      current.accuracy.toString())
    return {
      latitude: current.latitude,
      longitude: current.longitude,
      altitude,
      accuracy: current.accuracy,
      altitudeAccuracy: current.altitudeAccuracy
    }
  }

  async getQuickCurrentLocation(): Promise<LocationFix> {
    const current = await geoLocationManager.getCurrentLocation({
      locatingPriority: geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED,
      locatingTimeoutMs: 4000,
      needPoi: false
    })
    const altitude = Number.isFinite(current.altitude) ? current.altitude : 0
    hilog.info(0x0000, 'StellariumArkUI',
      '[gps] quick-fix lat=%{public}s lon=%{public}s alt=%{public}s altAcc=%{public}s acc=%{public}s',
      current.latitude.toString(), current.longitude.toString(), altitude.toString(),
      current.altitudeAccuracy === undefined ? 'unknown' : current.altitudeAccuracy.toString(),
      current.accuracy.toString())
    return {
      latitude: current.latitude,
      longitude: current.longitude,
      altitude,
      accuracy: current.accuracy,
      altitudeAccuracy: current.altitudeAccuracy
    }
  }

  startLocationWatch(minDistanceMeters: number, minIntervalSec: number, onFix: (fix: LocationFix) => void): void {
    this.stopLocationWatch()
    const request: geoLocationManager.LocationRequest = {
      priority: geoLocationManager.LocationRequestPriority.LOW_POWER,
      scenario: geoLocationManager.LocationRequestScenario.DAILY_LIFE_SERVICE,
      timeInterval: Math.max(60, Math.round(minIntervalSec)),
      distanceInterval: Math.max(500, Math.round(minDistanceMeters)),
      maxAccuracy: 0
    }
    const cb = (loc: geoLocationManager.Location): void => {
      const altitude = Number.isFinite(loc.altitude) ? loc.altitude : 0
      onFix({
        latitude: loc.latitude,
        longitude: loc.longitude,
        altitude,
        accuracy: loc.accuracy,
        altitudeAccuracy: loc.altitudeAccuracy
      })
    }
    try {
      geoLocationManager.on('locationChange', request, cb)
      this.locationWatchCallback = cb
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gps] startLocationWatch failed: %{public}s', JSON.stringify(err))
    }
  }

  stopLocationWatch(): void {
    if (this.locationWatchCallback === null) return
    const cb = this.locationWatchCallback
    this.locationWatchCallback = null
    try {
      geoLocationManager.off('locationChange', cb)
    } catch (_err) {
      // Ignore already-unregistered errors.
    }
  }

  // 系统位置服务逆地理编码（仅观测记录地点快照使用）：返回县一级行政区名。
  // getAddressesFromLocation 的联网由系统位置服务代理，应用侧无需 INTERNET 权限；
  // 设备离线、Geocoder 不可用或调用失败时静默返回空串，由调用方回退本地城市库。
  async reverseGeocodeCountyName(latitude: number, longitude: number): Promise<string> {
    try {
      if (!geoLocationManager.isGeocoderAvailable()) return ''
      // 逆地理编码由系统位置服务代理网络查询；GPS 首次分享时服务可能长时间不 settle。
      // 4s 超时后按失败处理，由调用方回退本地城市库（§16.2.1）。
      let timedOut = false
      const timeout = new Promise<geoLocationManager.GeoAddress[]>((resolve) => {
        setTimeout(() => {
          timedOut = true
          resolve([])
        }, 4000)
      })
      const addresses = await Promise.race([
        geoLocationManager.getAddressesFromLocation({
          latitude: latitude,
          longitude: longitude,
          maxItems: 1,
          locale: I18n.isChineseLanguage() ? 'zh' : 'en'
        }),
        timeout
      ])
      if (timedOut) {
        hilog.warn(0x0000, 'StellariumArkUI', '[observing] county geocode timed out after 4000ms')
        return ''
      }
      if (addresses.length === 0) return ''
      const first = addresses[0]
      const county = first.subLocality !== undefined && first.subLocality !== null ? first.subLocality.trim() : ''
      if (county.length > 0) return county
      const locality = first.locality !== undefined && first.locality !== null ? first.locality.trim() : ''
      return locality
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing] county geocode failed: %{public}s', JSON.stringify(err))
      return ''
    }
  }

  // GPS is WGS84; Map Kit reverse geocoding expects the map (GCJ02) coordinate
  // in the mainland. Rectify first, then take only the smallest admin division.
  async reverseGeocodePlaceName(latitude: number, longitude: number): Promise<string> {
    try {
      let mapPoint: mapCommon.LatLng = { latitude: latitude, longitude: longitude }
      try {
        const points = await map.rectifyCoordinate(this.context(), [{
          coordinateType: mapCommon.CoordinateType.WGS84,
          location: mapPoint
        }])
        if (points && points.length > 0) mapPoint = points[0].location
      } catch (_error) {
        // Overseas points are already WGS84-compatible; keep the raw point.
      }
      const reverse = await site.reverseGeocode({
        location: mapPoint,
        radius: 1000,
        language: I18n.isChineseLanguage() ? 'zh' : 'en'
      })
      return smallestAdminDivision(reverse.addressComponent)
    } catch (_error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gps] reverse geocode failed')
      return ''
    }
  }

  async readObserverLocation(): Promise<string> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      return (await store.get('location', '')) as string
    } catch (e) {
      return ''
    }
  }

  async writeObserverLocation(json: string): Promise<void> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      await store.put('location', json)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save observer location failed: %{public}s', String(e))
    }
  }

  async readSavedLocations(): Promise<string> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      return (await store.get('savedLocations', '')) as string
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'read saved locations failed: %{public}s', String(e))
      return ''
    }
  }

  async writeSavedLocations(json: string): Promise<void> {
    try {
      const store = await preferences.getPreferences(this.context(), LOCATION_STORE)
      await store.put('savedLocations', json)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save saved locations failed: %{public}s', String(e))
    }
  }
}

// 宿主 → SettingsPersistencePort 的具名适配器：承载 @ohos.data.preferences，
// 使 SettingsRepository 不 import NAPI。store 名与 key 由 SettingsRepository 定义。
class HostSettingsPort implements SettingsPersistencePort {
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

@Component
export struct WindowNativeNode {
  @State private createInfo: WindowNativeNodeCreateInfo | undefined = undefined
  @Watch('onPrivacyNativeStartupAllowedChanged')
  @StorageLink('stellariumPrivacyNativeStartupAllowed')
  private privacyNativeStartupAllowed: boolean = false
  // 缓存隐私同意结果（启动/回前台/隐私门放行时刷新），避免在 build() 渲染热路径反复同步调用
  // AppGalleryKit IPC（单次 65~80ms）导致切换星球和自动定位界面卡顿。
  @State private cachedPrivacyConsent: boolean = false

  private refreshPrivacyConsentCache(): boolean {
    const consented = hasCurrentPrivacyConsent()
    if (this.cachedPrivacyConsent !== consented) {
      this.cachedPrivacyConsent = consented
    }
    return consented
  }
  @StorageLink('stellariumScreenSafeTopPixels')
  private screenSafeTopPixels: number = 0
  @StorageLink('stellariumScreenSafeBottomPixels')
  private screenSafeBottomPixels: number = 0
  @Watch('onCliUiEventChanged')
  @StorageLink('stellariumCliUiEvent')
  private cliUiEvent: string = ''
  @Watch('onCardRouteChanged')
  @StorageLink('stellariumCardRoute')
  private cardRoute: string = ''
  // 地图应用分享进来的观测点：QAbility 写入 AppStorage，引擎就绪后由宿主消费。
  @Watch('onSharedLocationChanged')
  @StorageLink('stellariumLocationShare')
  private sharedLocation: string = ''
  // App Linking / 深链导入观测列表：QAbility 写入 AppStorage，引擎就绪后由宿主消费。
  @Watch('onObservingShareUriChanged')
  @StorageLink('stellariumObservingShareUri')
  private observingShareUri: string = ''
  // 观测点桥命令仍在飞时的重试计数（payload 保留在 AppStorage 里，不丢分享）。
  private sharedLocationRetries: number = 0
  private sharedLocationRetryTimer: number = -1
  // 快速面板「红光手电」：全屏纯红叠层 + 可调应用窗口亮度 + 常亮。
  @State private redLightOn: boolean = false
  @State private redLightBrightness: number = 1.0
  private redLightWindowChain: Promise<void> = Promise.resolve()
  private redLightBrightnessTimer: number = -1
  @State private landingBannerVisible: boolean = false
  // 日食/月食沙盘地图临时试看位置状态（不覆写持久化常用观测点，不触发云端推送位置同步，一键还原）
  @State private eclipsePreviewActive: boolean = false
  @State private eclipsePreviewLabel: string = ''
  @State private eclipsePreviewResetWasLocation: boolean = false
  // 流星雨辐射点临时加密演示态（不覆写用户持久化设置，点顶部胶囊还原实时后自动关闭）
  @State private meteorShowcaseActive: boolean = false
  @State private meteorShowcaseLabel: string = ''
  @State private meteorShowcaseResetConfirmed: boolean = false
  private eclipsePreviewSavedLat: number = 39.9
  private eclipsePreviewSavedLon: number = 116.4
  private eclipsePreviewSavedAlt: number = 44
  private eclipsePreviewSavedName: string = ''
  private eclipsePreviewSavedPlanet: string = 'Earth'
  @State private landingBannerTitle: string = ''
  @State private landingBannerSource: string = ''
  @State private landingBannerTarget: string = ''
  @State private landingBannerHasTimeShift: boolean = false
  @State private landingTimeResetConfirmed: boolean = false
  private landingTimeResetTimer: number = 0
  @State private landingBannerEventId: string = ''
  @State private landingBannerEventAt: string = ''
  // 标准实况窗（TIMER 场景）状态与应用内临近卫星过境提醒条。
  @State private liveViewActiveEventId: string = ''
  @State private liveViewActiveTitle: string = ''
  @State private liveViewStatusText: string = ''
  @State private satPromptEvent: AstronomyCalendarEvent | undefined = undefined
  @State private satPromptDismissedId: string = ''
  private liveViewControllerImpl: LiveViewController | undefined = undefined
  private satPromptScanTimer: number = 0
  // 载人飞船返航再入星图火流星复刻状态与悬浮控制条
  @State private reentryPreviewState: ReentryPreviewState | undefined = undefined
  @State private reentryActiveSim: ReentrySimulationData | undefined = undefined
  @State private reentryVantageLabel: string = ''
  @State private reentryGlobeOpen: boolean = false
  private reentryPollTimer: number = 0
  private reentrySavedLocValid: boolean = false
  private reentrySavedLocName: string = ''
  private reentrySavedLocLat: number = 0
  private reentrySavedLocLon: number = 0
  private reentrySavedLocAlt: number = 0
  // 作为 .cat「打开方式」被拉起时由 QAbility 写入；此处消费并导入（见 handleOpenCatalogUri）。
  @Watch('onOpenCatalogUriChanged')
  @StorageLink('stellariumOpenCatalogUri')
  private openCatalogUri: string = ''
  @Watch('onQtContentReadyForCatalog')
  @StorageLink('stellariumQtContentReady')
  private qtContentReadyForCatalog: boolean = false
  private pendingOpenCatalogUri: string = ''
  private privacyPageStartupStarted: boolean = false
  private lastCliUiEventId: string = ''
  @State private isExpandedLayout: boolean = false
  @State private isFoldHoverLayout: boolean = false
  @State private isFoldableDevice: boolean = false
  @State private isFoldTabletLayout: boolean = false
  @State private foldStatusValue: number = 0
  @State private foldDisplayModeValue: number = 0
  @State private foldAngleValue: number = 180
  // Some emulator and device transitions report a fold status before the first
  // usable angle sample. Keep that stale 180-degree startup value from forcing
  // a half-folded device back into the tablet shell.
  @State private hasUsableFoldAngle: boolean = false
  @State private responsiveLayoutMode: string = 'compact'
  @State private uiLayoutOverride: string = 'auto'
  // 面板/页面切换时同步详情卡形态：时间面板打开 → 轻量卡；其余 → 极简大卡。
  @Watch('onActivePanelChangedForDetail') @State private activePanel: string = 'object'
  // 面板可见性变化时同步"返回可消费"镜像（系统返回手势据此决定接管还是退出），
  // 并同步详情卡形态（时间面板关闭 → 恢复极简大卡）。
  @Watch('onPanelVisibilityChanged') @State private panelVisible: boolean = false
  @State private panelNavigationDepth: number = 0
  private panelNavigationStack: string[] = []
  // 标记当前天象详情是否由「探索」大卡片直达（未经过日历列表），决定点返回直达探索还是先回日历列表。
  private calendarDetailOpenedDirectly: boolean = false
  private pendingClearCalendarSelection: boolean = false
  // 记录每个底部 Dock 入口关闭前的页面路径（子面板 + 返回栈 + 页签）与滚动偏移，
  // 再次点进同一菜单入口时直接恢复到上次停留的同一位置。
  private dockPanelMemory: Map<string, DockPanelMemoryEntry> = new Map<string, DockPanelMemoryEntry>()
  private panelScrollOffsets: Map<string, number> = new Map<string, number>()
  private pendingScrollRestoreOffsetY: number = -1
  private restoringPanelScroll: boolean = false
  // 系统返回请求令牌：ApplicationRoot.onBackPress 置为 Date.now()，此处 @Watch 执行应用内返回。
  @StorageLink('stellariumRequestBack') @Watch('onRequestBack') private requestBackToken: number = 0
  private lastPanelBackAt: number = 0
  // 主界面「两次返回确认」的窗口与上一次时间戳（见 handleHomeBackConfirm）。
  private readonly HOME_BACK_CONFIRM_MS: number = 2500
  private lastHomeBackAt: number = 0
  @State private searchStore: SearchStore = new SearchStore()
  @State private objectDetailStore: ObjectDetailStore = new ObjectDetailStore()
  // 无线控制（RemoteControl 插件对内网暴露 HTTP REST API / 网页遥控）
  @State private remoteControlEnabled: boolean = false
  @State private remoteControlPort: string = '8090'
  @State private remoteControlUrl: string = ''
  @State private remoteControlPassword: string = ''
  @State private remoteControlCors: boolean = false
  @State private remoteControlStatus: string = ''
  private remoteControlRequestSerial: number = 0
  @State private gyroStore: GyroStore = new GyroStore()
  @State private pushTokenText: string = ''
  @State private notificationStore: NotificationStore = new NotificationStore()
  @State private surveyStore: SurveyStore = new SurveyStore()
  @State private arStore: ARStore = new ARStore()
  @State private keyboardShortcutStore: KeyboardShortcutStore = new KeyboardShortcutStore()
  @State private wutStore: WutStore = new WutStore()
  @State private astroStore: AstroStore = new AstroStore()
  @State private objectMediaStore: ObjectMediaStore = new ObjectMediaStore()
  @State private tools: ToolsStore = new ToolsStore()
  private searchPanelScroller: Scroller = new Scroller()
  // / 端口适配器（宿主具名实现，aboutToAppear 里 configure 后注入服务层）。
  private hostCommandPort: HostCommandPort | null = null
  private hostMediaPort: HostMediaPort = new HostMediaPort()
  private hostPlatformPort: HostPlatformPort = new HostPlatformPort()
  private hostSensorPort: HostSensorPort = new HostSensorPort()
  // 设备是否具备真实物理陀螺仪 + 姿态传感器（aboutToAppear 中一次性探测；用于紧凑/平板模式右上快捷区显隐陀螺仪按钮）。
  @State private gyroHardwareSupported: boolean = false
  private lastAudioQuickToggleMs: number = 0
  // 桌面端星图悬停微预览（P1）：只读 probeSelectAt 探针，不改变选中态也不弹详情大卡。
  @State private skyHoverPeekVisible: boolean = false
  @State private skyHoverPeekName: string = ''
  @State private skyHoverPeekMeta: string = ''
  @State private skyHoverPeekX: number = 0
  @State private skyHoverPeekY: number = 0
  private skyHoverTimer: number = -1
  private skyHoverRefreshTimer: number = -1
  private skyHoverProbeInFlight: boolean = false
  private skyHoverReqSeq: number = 0
  private skyHoverAnchorX: number = -1000
  private skyHoverAnchorY: number = -1000
  // 位置域端口适配器（aboutToAppear 里 configure UI 上下文）。
  private hostLocationPort: HostLocationPort = new HostLocationPort()
  private hostObservingSharePort: HostObservingSharePort =
    new HostObservingSharePort(this.hostMediaPort, this.hostPlatformPort)
  private observingProximityShare: ObservingProximityShare = new ObservingProximityShare()
  @State private observingShareCard: ObservingShareCardModel = new ObservingShareCardModel()
  // 隐藏分享卡仅在渲染期间挂载，避免常驻布局/合成开销（§16.2.9）。
  @State private observingShareCardMounted: boolean = false
  private observingShareCardReady: boolean = false
  // 分享编排控制器（惰性构造；端口 + 纯函数 + HostHooks）。
  private observingShareControllerImpl: ObservingShareController | null = null
  // 统一 UI 偏好持久化（Preferences 端口在 aboutToAppear 注入）。
  private hostSettingsPort: HostSettingsPort = new HostSettingsPort()
  private settingsRepository: SettingsRepository = new SettingsRepository()
  private persistedSettingsApplied: boolean = false
  // 位置域控制器（惰性构造；NAPI 经 LocationPort，跨域写经 LocationHostHooks）。
  private locationControllerImpl: LocationController | null = null
  // 启动桥服务（惰性构造，持有跨域 store 引用与宿主生命周期 hooks）。
  private startupBridgeImpl: StartupBridge | null = null
  // 传感器/陀螺仪控制器（惰性构造；注入 SensorPort/CommandPort/store 与宿主 hooks）。
  private sensorControllerImpl: SensorController | null = null
  // 通知/后台提醒控制器（惰性构造；注入 NotificationStore 与宿主 hooks）。
  private notificationControllerImpl: NotificationController | null = null
  // 巡天 / 多波段图层控制器（惰性构造；注入 SurveyStore / CommandPort 与宿主 hooks）。
  private surveyControllerImpl: SurveyController | null = null
  // AR 预研控制器（惰性构造；注入 ARStore / CommandPort 与宿主 hooks）。
  private arControllerImpl: ARController | null = null
  // 键盘快捷键控制器（惰性构造；注入 KeyboardShortcutStore / CommandPort 与宿主 hooks）。
  private keyboardShortcutControllerImpl: KeyboardShortcutController | null = null
  // 时间平滑过渡控制器（惰性构造；注入 CommandPort 与宿主 hooks）。
  private timeTransitionControllerImpl: TimeTransitionController | null = null
  // 录制/回放/录屏控制器（惰性构造；recordBuffer 属 保留字段，经 hooks 读写）。
  private recordingControllerImpl: RecordingController | null = null
  // 对象检查器三维模型渲染器（惰性构造；逐帧/草稿字段留控制器，可观测子集在 ObjectMediaStore）。
  private objectModelRendererImpl: ObjectModelRenderer | null = null
  // 天空输入控制器骨架（惰性构造；鼠标/键盘/滚轮轴/点按序列/惯性方法 + 16 个草稿字段）。
  private skyInputControllerImpl: SkyInputController | null = null
  // 详情刷新定时器控制器（惰性构造；轮询句柄与刷新门控由控制器自持）。
  private detailRefreshControllerImpl: DetailRefreshController | null = null
  // 图层 / 视图标签控制器（惰性构造；标签 @State 与过渡量由宿主持有经 hooks 读写）。
  private layerControllerImpl: LayerController | null = null
  // SkyTexture 状态观察控制器（惰性构造；定时器自持 start/stop，状态条字段在 ToolsStore）。
  private skyTextureStatusControllerImpl: SkyTextureStatusController | null = null
  // 星云纹理控制器（惰性构造；picker/fileIo 经 MediaPort，状态在 NebulaTextureStore）。
  private nebulaTextureControllerImpl: NebulaTextureController | null = null
  // 星空文化控制器（惰性构造；选择/标签/视觉 + 时间跟随 + Art 预览；状态在 skyCulture* store）。
  private skyCultureControllerImpl: SkyCultureController | null = null
  // 星空文化制作器控制器（惰性构造；Maker 向导 CRUD + 画布触摸 + 自动保存定时器）。
  private skyCultureMakerControllerImpl: SkyCultureMakerController | null = null
  // 目镜/拼接相机/均时差/古天文线写回控制器（惰性构造；状态在 telescope/mosaic/equationOfTime/archaeo store）。
  private ocularControllerImpl: OcularController | null = null
  // 语义 CLI 打开的目镜器材编辑器请求（kind|index|seq；OcularsPanel 经 @Watch 消费）。
  @State private ocularEditorRequest: string = ''
  private ocularEditorRequestSeq: number = 0
  // 目镜面板滚动请求（vp|seq；面板 @Watch 消费，供读屏验证长页底部控件）。
  @State private ocularsScrollRequest: string = ''
  private ocularsScrollRequestSeq: number = 0
  // LX200 望远镜编辑器/控制命令控制器（惰性构造；状态在 TelescopeStore，live-position 定时器自持）。
  private telescopeControllerImpl: TelescopeController | null = null
  // 极轴镜行为控制器（惰性构造；状态在 PolarScopeStore，polarScopeTimer 由控制器自持）。
  private polarScopeControllerImpl: PolarScopeController | null = null
  // 视图中心坐标叠层行为控制器（惰性构造；开关/坐标系/历元在 OverlayStore，viewCoordinateTimer 自持）。
  private viewCoordinateControllerImpl: ViewCoordinateController | null = null
  // 卫星行为控制器（惰性构造；状态在 SatelliteStore，publish* 保留项经 hooks 注入）。
  private satelliteControllerImpl: SatelliteController | null = null
  // 天文计算行为控制器（惰性构造；状态在 astro/ephemeris/wut store，picker/animateTo/Scroller
  // 与保留项 publishAstroPanelState/applySelectedObject 经 hooks 注入）。
  private astroCalcControllerImpl: AstroCalcController | null = null
  private observingListControllerImpl: ObservingListController | null = null
  // 插件功能行为控制器（惰性构造；状态在 PluginStore，跨域路由经 hooks 注入）。
  private pluginFeatureControllerImpl: PluginFeatureController | null = null
  // 对象检查器媒体控制器（惰性构造；媒体渲染器经 hooks 持有，侧车读取上移 MediaPort）。
  private objectInspectorMediaControllerImpl: ObjectInspectorMediaController | null = null
  // 脚本录制回放 UI 控制器（惰性构造；状态在 ScriptStore/ToolsStore，状态轮询定时器自持）。
  private scriptPlaybackControllerImpl: ScriptPlaybackController | null = null
  // 交互导览行为控制器（惰性构造；状态在 GuideStore，播放器与 250ms tick 定时器自持）。
  private guideControllerImpl: GuideController | null = null
  // 设置配置回读控制器（惰性构造；状态写 TimeSettingsStore 本域字段，跨域字段经 hooks 具名 setter）。
  private settingsControllerImpl: SettingsController | null = null
  // 时间操作控制器（惰性构造；状态在 time/timeSettings/deltaT store，时间面板定时器自持）。
  private timeControllerImpl: TimeController | null = null
  private searchControllerImpl: SearchController | null = null
  private selfTestControllerImpl: SelfTestController | null = null
  // 陀螺仪观测时，若已选目标落在视场外，在安全边缘给出方向提示。
  // 坐标本身不参与渲染，只有这三个 @State 会驱动提示箭头刷新。
  // The compact phone quick controls are tapped through a transparent layer
  // above Qt, so keep their pressed appearance in explicit ArkUI state.
  @State private compactQuickPressed: string = ''
  // 富化的天体详情（独立浮动窗口，不切换当前菜单；默认收起，可展开）
  @State private infoWindowStore: InfoWindowStore = new InfoWindowStore()
  @State private fullInspectorRequested: boolean = false
  @State private compactPanelSnapRatio: number = 0.6
  @State private compactPanelDragOffsetY: number = 0
  // 拖动/滚动期间关闭面板 backdropBlur/shadow：整块模糊区域每帧重绘会反复重建
  // RSFilterCache，是位置面板拖动与内容滚动掉帧的主要来源。松手/滚动停止后恢复。
  @State private panelDragging: boolean = false
  // 面板内容 Scroll 正在滚动（拖拽或惯性）。与 panelDragging 分开：抓手拖动改变
  // 面板高度，内容滚动只改 Scroll offset，但两者都会让大面积模糊每帧重算。
  @State private panelScrolling: boolean = false
  // 华为 HarmonyOS 设计规范：面板上下滑动时顶部标题栏渐进式动态模糊进度（0=顶部通透，1=滚动 >=24vp 完整毛玻璃）。
  @State private panelScrollBlurProgress: number = 0
  private panelScrollBlurUpdatePending: boolean = false
  private pendingPanelScrollBlurOffsetY: number = 0
  // 统一字体与按钮尺寸档位（'system' | 'standard' | 'large' | 'xlarge'），与系统 fontSizeScale 联动。
  @State private uiFontScaleMode: string = 'system'
  @StorageProp('stellariumSystemFontScale') @Watch('syncUiTypographyScale') private systemFontScale: number = 1.0
  // 手指按在面板上。空闲玻璃态（5s 无操作后 opacity 0.88 / 模糊 45）在按下瞬间恢复；
  // 若让它走 320ms 动画，会和滚动启动抢 UI 线程，首帧出现约 50ms 卡顿。
  @State private panelTouching: boolean = false
  // 全屏地图是页面级覆盖层；放在宿主根 Stack 才能盖住浮动面板和 Dock。
  @State private locationMapFullscreen: boolean = false
  // 「地图与导航」选择地图应用的大弹窗（仿系统选择导航方式面板）。
  @State private mapActionPickerOpen: boolean = false
  @State private mapActionName: string = ''
  @State private mapActionLatitude: number = 0
  @State private mapActionLongitude: number = 0
  @State private mapActionPickerApps: MapAppEntry[] = []
  // 时空变更轻量星空文化推荐胶囊（仅在手动改地点或跨越历史年代时短暂展示，绝不强行自动切换）。
  @State private skyCultureSuggestId: string = ''
  @State private skyCultureSuggestName: string = ''
  @State private skyCultureSuggestReason: string = ''
  private skyCultureSuggestTimer: number = 0
  private lastSuggestedEraYear: number = new Date().getFullYear()
  // 平板/展开布局的快捷面板同样可上拉展开，底部与 Dock 对齐。
  @State private expandedPanelDragOffsetY: number = 0
  // 时间面板“时间轮 + 倒带/实时”两块的自然高度（vp），用于平板紧凑高度。
  @State private timeSpeedBlockHeight: number = 0
  // 「更多功能」列表的实测高度（vp）：紧凑态按内容收口，避免末行到 Dock 之间留白。
  @State private morePanelContentHeight: number = 0
  private lastInfoWinCloseMs: number = 0
  private dismissedObjectName: string = ''
  @State private panelContentKey: number = 0
  // 文本输入聚焦标志：聚焦时天空键盘处理器让位给输入法（搜索/位置输入）。
  @State private keyboardTextInputFocused: boolean = false
  private languageSwitchTimer: number = -1
  @State private cardOffsetX: number = 0
  @State private cardOffsetY: number = 0
  @State private objectDetailContentOpacity: number = 1
  @State private objectDetailContentTranslateX: number = 0
  private objectCardDragging: boolean = false
  private objectDetailTabTransitionId: number = 0
  private objectCardDragStartX: number = 0
  private objectCardDragStartY: number = 0
  private objectCardDragStartOffsetX: number = 0
  private objectCardDragStartOffsetY: number = 0
  // objectInspectorModel* 的 22 个逐帧/草稿字段（纹理三量 + 环纹理三量、旋转/缩放采样、
  // 刻意不入被观察 store（逐帧写入入 store 会造成重渲染风暴）。
  private objectDetailScroller: Scroller = new Scroller()
  // 程序化音乐默认开（打开应用即播放），可静音并持久化。
  @State private audioStore: AudioStore = new AudioStore()
  private fpsTimer: number = 0
  private stateRefreshTimer: number = -1
  private stateRefreshRequestPending: boolean = false
  private stateRefreshQueued: boolean = false
  // getState 的请求序号：作为 payload 附在命令后，使桥的 consume-on-read 缓存键
  // 每次刷新唯一。被放弃的轮询链留下的旧快照因此不会被后续刷新消费。
  private stateRefreshSerial: number = 0
  // 预设快照的 getState 序号：与其他 getState 请求区分缓存键，避免详情/保存并发时
  // 读到上一条 consume-on-read 缓存（会把保存前的旧夜间模式等状态写进预设）。
  private presetCaptureSerial: number = 0
  private pendingDefaultPresetTimer: number = 0
  /** 主界面 Dock 右上的常驻时钟文本（HH:mm），面板未打开时显示。 */
  @State private dockClockText: string = ''
  /** Dock 时钟的独立轻量刷新定时器（1s），不并入时间面板 125ms 高频刷新。 */
  private dockClockTimer: number = 0
  /** 引擎（Qt 核心）已确认可响应命令；此前的轮询/回读全部跳过，避免同步桥调用堵塞 UI 线程。 */
  private engineReady: boolean = false
  /** 时间域状态（速度档位索引/速率文本/恒星时/手工时间选择器）；换挡行为在 capability/TimeController.ets。 */
  @State private timeStore: TimeStore = new TimeStore()
  // 原生命令在下一渲染帧才生效。此窗口内忽略轮询到的旧速率，避免按钮
  // 刚显示“-2x”又被上一帧的“-10x”短暂盖回去而产生闪烁。
  /** 时间轴相对真实当前时刻的偏移秒数（0=此刻，负=过去，正=未来）*/
  // 时间轴的中心 JD。它不是系统时间的固定快照：模拟时间接近边界时会
  // 重新定锚到当前模拟时间，避免快进后游标永远卡在两端。
  // 时间转轴：顶部选择要调整的字段，底部同一条刻度轴只控制该字段。
  @State private timeWheelStore: TimeWheelStore = new TimeWheelStore()
  // JD/MJD are edited explicitly, so the periodic native time poll does not
  // replace a partially typed number while the user is still entering it.
  @State private julianStore: JulianDateStore = new JulianDateStore()
  @State private languageStore: LanguageStore = new LanguageStore()
  @StorageLink('i18nLang') private i18nLang: string = I18n.systemLanguage()
  @State private bridgeSyncStarted: boolean = false
  @State private nightModeStore: NightModeStore = new NightModeStore()
  // 宿主直属 UI 的主题槽位缓存。WithTheme 只作用于子树，宿主的 onWillApplyTheme 收到的是祖先主题，
  // 因此宿主按 nightMode 直接取与子树同源的槽位。
  private hostSlotsNight: boolean | undefined = undefined
  private hostSlotsCache: ThemeSlots = DEFAULT_SLOTS
  @State private locationText: string = '--'
  @State private coordinateText: string = '--'
  @State private altitudeText: string = '--'
  // 位置选择器状态簇（picker 坐标/名称/状态、层级选择、地图渲染尺寸、时区、选点方式 + 层级翻译纯计算）
  // 随 locationPickerPanel 组件化迁移到 LocationPickerStore（j）。
  @State private locationPickerStore: LocationPickerStore = new LocationPickerStore()
  // 观测/会话工具区块状态（观测星球切换、指星笔、手表陀螺仪模拟、今晚天象）—— s 组件化。
  @State private sessionToolStore: SessionToolStore = new SessionToolStore()
  @State private watchLastSend: number = 0
  @State private canUseDistributed: boolean = false
  @State private locationStore: LocationStore = new LocationStore()
  @State private layerStore: LayerStore = new LayerStore()
  @State private layerViewStore: LayerViewStore = new LayerViewStore()
  @State private layerPresetStore: LayerPresetStore = new LayerPresetStore()
  @State private fovText: string = '--'
  @State private trackingText: string = 'Off'
  @State private trackingRequestPending: boolean = false
  private trackingRequestSerial: number = 0
  private trackingStateIgnoreUntilMs: number = 0
  @State private skyWidth: number = 1
  @State private skyHeight: number = 1
  @State private panelWidth: number = 336
  // 离屏幕边框的安全留白(vp)：约 0.7cm，避免 UI 贴边
  private readonly EDGE_MARGIN: number = 44
  @State private obsListStore: ObservingListStore = new ObservingListStore()
  @State private isLoading: boolean = true
  @State private splashGone: boolean = false
  @Watch('onStartupSkyReadyChanged') @StorageLink('stellariumStartupSkyReady') private startupSkyReady: boolean = false
  @Watch('onStartupArtCompleteChanged') @StorageLink('stellariumStartupArtComplete') private startupArtComplete: boolean = false
  @State private startupChromeOpacity: number = 0.0
  private startupTargetsRequested: boolean = false
  private startupChoreographyActive: boolean = false
  private startupChoreographyStarted: boolean = false
  private startupChoreographyTimer: number = -1
  private startupChoreographyEndTimer: number = -1
  private startupChoreographyStartedAt: number = 0
  private startupViewportCheckedAt: number = 0
  @State private viewTab: number = 0  // View面板子标签索引
  @State private configTab: number = -1  // 统一设置面板子标签索引；默认显示首位「设备与隐私」
  @State private timeSettingsStore: TimeSettingsStore = new TimeSettingsStore()
  @State private ephemerisStore: EphemerisStore = new EphemerisStore()
  @State private timeSettingsPending: boolean = false
  @State private deltaTStore: DeltaTStore = new DeltaTStore()
  @State private navigationStore: NavigationSettingsStore = new NavigationSettingsStore()
  private astroPanelScroller: Scroller = new Scroller()
  // 说明：竖直限位默认开（天顶↔天底间拖动不翻转）；viewLock 开启后仍可自由拖动、松手记录位置；
  // flatHorizon 限制最大视场角、保持地平线平直。
  @State private viewSettingsStore: ViewSettingsStore = new ViewSettingsStore()
  // 大气观测辅助（atmoPressure / atmoTemperature / atmoExtinction / refractionOn，共 4 字段）
  @State private atmosphereStore: AtmosphereStore = new AtmosphereStore()
  // 星文化制作器向导状态（m，见 state/SkyCultureMakerStore.ets）
  @State private skyCultureMakerStore: SkyCultureMakerStore = new SkyCultureMakerStore()
  // skyCultureMakerArtworkPPath / skyCultureMakerArtworkDecodeGeneration /
  @State private skyCultureViewStore: SkyCultureViewStore = new SkyCultureViewStore()
  @State private skyCultureArtStates: Record<string, string> = {}
  // 控制器经 hooks 读写（+ 双重约束）。
  // 星空文化面板设置状态簇（见 state/SkyCultureSettingsStore.ets）
  @State private skyCultureSettingsStore: SkyCultureSettingsStore = new SkyCultureSettingsStore()
  private skyCultureMapContextSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private skyCultureMapContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.skyCultureMapContextSettings)
  private skyCultureMapRenderWidth: number = 0
  private skyCultureMapRenderHeight: number = 0
  @State private polarScopeStore: PolarScopeStore = new PolarScopeStore()
  @State private pluginStore: PluginStore = new PluginStore()
  @State private nebulaTextureStore: NebulaTextureStore = new NebulaTextureStore()
  @State private navStarsStore: NavStarsStore = new NavStarsStore()
  @State private landscapeDetailOpen: boolean = false
  // 新增面板控制
  @State private planetLabels: boolean = false
  private applicationInForeground: boolean = true
  private hapticFeedback: HapticFeedback | undefined = undefined
  @State private hapticEnabled: boolean = false
  @State private hapticAvailable: boolean = false
  @State private hapticFailed: boolean = false
  @State private hapticBusy: boolean = false
  @State private hapticErrorCode: number = 0
  // -1 未知 / 0 系统触感反馈关闭 / 1 开启。
  @State private hapticSystemFeedback: number = -1
  @State private hapticIntensity: number = DEFAULT_HAPTIC_INTENSITY
  @State private calendarStore: AstronomyCalendarStore = new AstronomyCalendarStore()
  private calendarController: AstronomyCalendarController | undefined = undefined
  private pendingCalendarEvent: string = ''
  // The gyro control itself becomes a live compass while it is enabled.
  @State private currentFovText: string = '--'
  // 4 个 @State 读数由宿主持有（类逐帧保留，，「高频字段不入 store」）；
  // 时间格式化 / TimeWheel 钩子），属跨域共用，按 由宿主持有。
  @State private viewCoordinatePrimaryText: string = '--'
  @State private viewCoordinateSecondaryText: string = '--'
  @State private viewCoordinateOffsetX: number = 0
  @State private viewCoordinateOffsetY: number = 0
  /** 观测地 UTC 偏移（小时），由 getState 的 timeText-jd 差值校准，供轻量时间刷新使用 */
  private utcOffsetHours: number = 8
  /** 最近一次引擎模拟 JD：打开时间面板时用它立即填充时间轮与手动时间。 */
  private lastSimulationJd: number = 0
  @State private fovSliderValue: number = 60
  @State private currentProjection: string = 'ProjectionPerspective'
  @State private panelIdleOpacity: number = 1.0
  @State private panelIdleGlass: boolean = false
  @State private panelRouteOpacity: number = 1.0
  @State private panelRouteOffsetX: number = 0
  @State private panelPresentationOpacity: number = 1.0
  @State private panelPresentationOffsetY: number = 0
  @State private viewTabContentOpacity: number = 1.0
  @State private viewTabContentOffsetX: number = 0
  @State private configTabContentOpacity: number = 1.0
  @State private configTabContentOffsetX: number = 0
  @State private panelOffsetX: number = 0
  @State private panelOffsetY: number = 0
  private panelDataLoadTimer: number = -1
  private panelRouteDirection: number = 1
  private widePanelScroller: Scroller = new Scroller()
  private compactPanelScroller: Scroller = new Scroller()
  @State private bookmarkStore: BookmarkStore = new BookmarkStore()
  @State private telescopeStore: TelescopeStore = new TelescopeStore()
  @State private overlayStore: OverlayStore = new OverlayStore()
  @State private mosaicStore: MosaicStore = new MosaicStore()
  @State private equationOfTimeStore: EquationOfTimeStore = new EquationOfTimeStore()
  @State private archaeoStore: ArchaeoStore = new ArchaeoStore()
  @State private calendarsStore: CalendarsStore = new CalendarsStore()
  @State private minorBodiesStore: MinorBodiesStore = new MinorBodiesStore()
  @State private nomenclatureStore: NomenclatureStore = new NomenclatureStore()
  // 卫星（Satellites）
  // SatellitesPanel 改为 @ObjectLink 订阅该 store，刷新粒度不再落在宿主整棵树上。
  // 下面两个"资源目录健康"字段与星表域共用、且不是卫星面板的入参，故仍由宿主持有。
  @State private satelliteStore: SatelliteStore = new SatelliteStore()
  // recordBuffer 与脚本播放引擎字段刻意由宿主持有，理由见 state/ScriptStore.ets 头注。
  @State private scriptStore: ScriptStore = new ScriptStore()
  // 小簇批处理（第三批）：scenery3d / catalogs / meteorShowers / commandConsole。
  // 各簇的非面板字段（scenery3dCurrentId、catalogHealthLoaded、catalogManifestPresent）由宿主持有。
  @State private sceneryStore: SceneryStore = new SceneryStore()
  @State private catalogStore: CatalogStore = new CatalogStore()
  @State private meteorStore: MeteorStore = new MeteorStore()
  @State private commandStore: CommandStore = new CommandStore()
  @State private catalogHealthLoaded: boolean = false
  @State private catalogManifestPresent: boolean = false
  // catalogHealthLoaded / catalogManifestPresent 仍由宿主持有（与卫星面板共用）。
  private satelliteGroupScroller: Scroller = new Scroller()
  // 三维地景：直接读取原版 scenery3d.ini 与语言描述文件
  @State private scenery3dCurrentId: string = ''
  @State private skyTouchFeedback: boolean = false
  @State private skyTouchX: number = 0   // 触摸点窗口坐标(px)，供反馈圈跟随手指
  @State private skyTouchY: number = 0
  @State private skyTouchFeedbackMulti: boolean = false
  @State private skyTouchX2: number = 0
  @State private skyTouchY2: number = 0
  @State private actionHint: ResourceStr = ''
  @State private starBrightnessValue: number = 0.5
  @State private starBrightnessHudVisible: boolean = false
  // ===== 脚本录制 / 回放（39）=====
  @State private recordBuffer: Array<RecordCmd> = []
  @State private guideStore: GuideStore = new GuideStore()
  private hintTimer: number = 0
  private starBrightnessHudTimer: number = 0
  private observerLatitude: number = 39.9
  @State private observerLatLive: number = 39.9
  @State private observerLonLive: number = 116.4
  // 离线搜索分块扫描草稿（locSearchRequestId / locationSearchScan* / locationSearchLastPublishMs）
  private panelIdleTimer: number = -1
  private lastOverlayActivityMs: number = 0
  // 目标详情自动刷新：选中天体后每 180ms 重新拉一次坐标，让“地平坐标”随地球自转实时变化。
  private foregroundRefreshPaused: boolean = false
  @State private remoteCalendarFeedStatus: string = ''
  @State private remoteCalendarFeedSyncing: boolean = false
  // Structured details are loaded after a new target is drawn. Keeping this
  // timer separate from the live-value poll prevents it from delaying panning.
  private lastSafeNavigationPayload: string = ''
  private lastSafeNavigationAt: number = 0
  // 时间面板打开时，每 1s 拉一次 getState，让"时间"字段像走动的钟一样实时更新
  // （否则只在打开瞬间刷新一次，点按钮/时间流逝都不会再更新，永远显示 --）
  // （控制器自持 startPanelTimers()/stopPanelTimers()；面板路由/生命周期调用）。
  private skyCultureDetailsRequestId: number = 0
  // skyCultureDetailsRequestId 与由宿主持有的 loadSkyCultureDetails（永久登记）共用，
  // 按 单一持有者 = 宿主，控制器经 hooks 读写。
  // 控制器经 SkyInputHostHooks 读写。
  private skyTouchActive: boolean = false
  private skyDragging: boolean = false
  // （子组「可观测子集入 GyroStore、逐帧草稿留控制器」）。
  private touchStartedOnUi: boolean = false
  private skySelectionRequestSerial: number = 0
  private lastCenterKeyAt: number = 0
  private lastDockActionAt: number = 0
  private lastDockActionPanel: string = ''
  private dockTouchActive: boolean = false
  private SELFTEST: boolean = false  // 开发自检：启动即对全部开关跑一次 findAction，验证无死开关。发布前改 false。
  private foldStatusChanged = (status: display.FoldStatus): void => {
    this.foldStatusValue = status as number
    const halfFolded = this.foldStatusValue === 3 || this.foldStatusValue === 13 || this.foldStatusValue === 21 || this.foldStatusValue === 22 || this.foldStatusValue === 23
    if (halfFolded && (this.foldAngleValue >= 155 || this.foldAngleValue <= 0)) {
      this.hasUsableFoldAngle = false
    }
    this.updateResponsiveLayout('foldStatusChange')
  }
  private foldDisplayModeChanged = (mode: display.FoldDisplayMode): void => {
    this.foldDisplayModeValue = mode as number
    this.updateResponsiveLayout('foldDisplayModeChange')
  }
  private foldAngleChanged = (angles: Array<number>): void => {
    if (angles.length > 0 && Number.isFinite(angles[0])) {
      this.foldAngleValue = clamp(angles[0], 0, 180)
      this.hasUsableFoldAngle = this.foldAngleValue > 0 && this.foldAngleValue < 180
      this.updateResponsiveLayout('foldAngleChange')
    }
  }
  private handleApplicationLifecycle = (foreground: boolean): void => {
    this.applicationInForeground = foreground
    this.syncObservingProximityShare()
    // 红光手电只服务于前台观测；切后台时关掉，避免屏幕常亮耗电。
    if (!foreground && this.redLightOn) this.setRedLight(false)
    if (foreground && this.engineReady && this.notificationControllerImpl !== null) void this.notificationControllerImpl.refreshSubscriptions()
    if (this.hapticFeedback !== undefined) {
      this.hapticFeedback.setForeground(foreground)
      if (foreground) void this.hapticFeedback.initialize().then(() => this.refreshHapticState())
    }
    if (!foreground && this.guideStore.guideState.phase === 'observing') this.guideCtl().pausePlayer()
    this.objectModelRendererCtl().setForeground(foreground)
    if (foreground) {
      this.refreshPrivacyConsentCache()
      // 回前台时引擎可能已被外部（CLI/配置）改变；引擎就绪后立即同步一次 UI store。
      if (this.engineReady) {
        this.refreshStateNow()
        this.syncRemoteCalendarFeed(false)
      }
      this.consumeCardRoute()
      setTimeout(() => {
        if (this.applicationInForeground) {
          this.consumeCardRoute()
        }
      }, 150)
      if (this.foregroundRefreshPaused) {
        this.foregroundRefreshPaused = false
        if (this.activePanel === 'time' && this.panelVisible) {
          this.timeStore.loadTimeExtras()
          this.timeCtl().startPanelTimers()
        }
        if (this.objectDetailStore.selectedStatus === 'Selected' && ((this.activePanel === 'object' && this.panelVisible) || this.infoWindowStore.infoWinVisible)) {
          this.detailRefreshCtl().startDetailAutoRefresh()
        }
      }
      void AudioEngine.getInstance().setForeground(true)
      this.gyroCtl().resumeAfterForeground()
      if (this.arControllerImpl !== null) {
        this.arControllerImpl.onApplicationForegroundChanged(true)
      }
      if (this.locationControllerImpl !== null) {
        setTimeout(() => {
          if (this.applicationInForeground && this.locationControllerImpl !== null) {
            this.locationControllerImpl.onApplicationForegroundChanged(true)
          }
        }, 800)
      }
      this.viewCoordinateCtl().syncViewCoordinateTimer()
      this.syncDockClockTimer()
      this.skyCultureCtl().syncSkyCultureTimeFollowTimer()
      this.polarScopeCtl().syncPolarScopeTimer()
      this.astroCalcCtl().syncAstroCalcContextTimer()
      this.telescopeCtl().syncTelescopeLivePosition()
      this.catalogStore.resumePollingIfNeeded()
      return
    }

    // This app declares no background task. Stop ArkUI polling and audio
    // rendering as soon as the Ability leaves the foreground.
    if (this.locationControllerImpl !== null) {
      this.locationControllerImpl.onApplicationForegroundChanged(false)
    }
    this.catalogStore.stopPolling()
    this.foregroundRefreshPaused = this.timeCtl().hasPanelTimer() || this.detailRefreshCtl().hasDetailTimer()
    this.timeCtl().stopPanelTimers()
    this.viewCoordinateCtl().stopViewCoordinateTimer()
    this.stopDockClockTimer()
    if (this.timeWheelController !== undefined) { this.timeWheelController.stop() }
    this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
    this.polarScopeCtl().stopPolarScopeTimer()
    this.astroCalcCtl().stopAstroCalcContextTimer()
    this.telescopeCtl().stopTelescopeLivePosition(false)
    this.detailRefreshCtl().stopDetailAutoRefresh()
    this.skyInputCtl().stop()
    this.clearStarBrightnessHudTimer()
    this.keyboardShortcutCtl().setSkyFocused(false)
    void AudioEngine.getInstance().setForeground(false)
    this.gyroCtl().pauseForBackground()
    if (this.arControllerImpl !== null) {
      this.arControllerImpl.onApplicationForegroundChanged(false)
    }
  }
  // 时间轮交互控制器（普通类，非可观测）：拖动/惯性/轨道重基准/引擎推送。
  // 跨域依赖以回调注入：引擎推送、暂停速度、UTC 偏移。
  private timeWheelController: TimeWheelController | undefined = undefined
  // 时间轮触感只在横向拖动确认后开启；竖向翻看面板不应触发。
  private timeWheelHapticStarted: boolean = false
  // 时间轮在窗口中的矩形（vp）与面板级触摸路由状态。轮盘自身不接触摸，
  // 由面板 onTouch 在命中矩形内识别横向拖动，竖向手势继续交给面板 Scroll。
  private timeWheelRectX: number = 0
  private timeWheelRectY: number = 0
  private timeWheelRectW: number = 0
  private timeWheelRectH: number = 0
  private timeWheelTouchPending: boolean = false
  private timeWheelTouchDragging: boolean = false
  private timeWheelTouchStartX: number = 0
  private timeWheelTouchStartY: number = 0
  // Time-wheel haptics use the system clock-timer preset, rate-limited by
  // HapticFeedback and by the wheel's speed-adaptive tick cadence.
  private timeWheelHapticEnabled: boolean = true

// ===== 生命周期与启动 =====

  // 城市快速定位预设数据: id -> "lat|lon|alt"


  private dismissSplash(): void {
    if (this.splashGone) return
    if (this.skyWidth < 2 || this.skyHeight < 2 || Date.now() - this.startupViewportCheckedAt < 80) return
    this.startupViewportCheckedAt = Date.now()
    const viewport = this.callNative('getPresentationState', '')
    if (viewport.ok !== true || (viewport as Record<string, Object>)['ready'] !== true) return
    const viewportWidth = Number((viewport as Record<string, Object>)['width'])
    const viewportHeight = Number((viewport as Record<string, Object>)['height'])
    const matching = viewport.ok === true && viewportWidth > 0 && viewportHeight > 0 &&
      Math.abs(viewportWidth / viewportHeight / (this.skyWidth / this.skyHeight) - 1) < 0.008
    if (!matching) return
    this.isLoading = false
    this.splashGone = true
    this.stopTwinkle()
    hilog.info(0, 'StellariumArkUI', '[startup] presented-frame-ready width=%{public}d height=%{public}d',
      viewportWidth, viewportHeight)
    AppStorage.setOrCreate('stellariumStartupSkyReady', true)
    this.consumeCardRoute()
    this.objectInspectorMediaCtl().startBodyDetailWarmup()
  }

  private startTwinkle(): void {
    if (this.fpsTimer !== 0) { return }
    this.fpsTimer = setInterval(() => {
      try {
        this.dismissSplash()
      } catch (e) {
      }
    }, 100) as number
  }

  private stopTwinkle(): void {
    if (this.fpsTimer !== 0) { clearInterval(this.fpsTimer); this.fpsTimer = 0 }
  }

  private onStartupSkyReadyChanged(): void {
    if (!this.startupSkyReady || this.startupTargetsRequested) return
    this.startupTargetsRequested = true
    const immediate = this.callNative('getStartupSkyTargets', '')
    if (immediate.ok === true) {
      try {
        AppStorage.setOrCreate('stellariumStartupSkyTargetsJson', JSON.stringify(immediate))
        return
      } catch (_e) {}
    }
    this.commandPort().requestWhenReady('getStartupSkyTargets', '', (response: StellariumBridgeResponse) => {
      if (response.ok === true) {
        try {
          AppStorage.setOrCreate('stellariumStartupSkyTargetsJson', JSON.stringify(response))
        } catch (_e) {}
      }
    })
  }

  private onStartupArtCompleteChanged(): void {
    if (this.startupArtComplete) {
      this.beginStageBChoreography()
    }
  }

  private stopStartupChoreographyTimer(): void {
    if (this.startupChoreographyTimer >= 0) {
      clearTimeout(this.startupChoreographyTimer)
      this.startupChoreographyTimer = -1
    }
    if (this.startupChoreographyEndTimer >= 0) {
      clearTimeout(this.startupChoreographyEndTimer)
      this.startupChoreographyEndTimer = -1
    }
  }

  private revealStartupChrome(durationMs: number = 460): void {
    if (this.startupChromeOpacity >= 0.99) return
    try {
      this.getUIContext().animateTo({ duration: durationMs, curve: Curve.EaseOut }, () => {
        this.startupChromeOpacity = 1.0
      })
    } catch (_e) {
      this.startupChromeOpacity = 1.0
    }
  }

  private beginStageBChoreography(): void {
    if (this.startupChoreographyStarted) return
    this.startupChoreographyStarted = true
    this.startupChoreographyActive = true
    this.startupChromeOpacity = 0.0
    this.startupChoreographyStartedAt = Date.now()
    // Fire once and avoid polling C++ bridge during the animation so Qt renders uninterrupted at 60/120 FPS.
    this.commandPort().requestWhenReady('beginStartupAnimation', '', () => {})
    this.stopStartupChoreographyTimer()
    this.startupChoreographyTimer = setTimeout(() => {
      this.startupChoreographyTimer = -1
      this.revealStartupChrome(520)
    }, 520) as number
    this.startupChoreographyEndTimer = setTimeout(() => {
      this.startupChoreographyEndTimer = -1
      this.startupChoreographyActive = false
      this.revealStartupChrome(320)
    }, 1400) as number
  }

  private skipStageBChoreography(): void {
    if (!this.startupChoreographyActive) return
    this.startupChoreographyActive = false
    this.stopStartupChoreographyTimer()
    this.callNative('skipStartupAnimation', '')
    this.revealStartupChrome(260)
  }

  private isHalfFoldedStatus(): boolean {
    return this.foldStatusValue === 3 || this.foldStatusValue === 13 || this.foldStatusValue === 21 || this.foldStatusValue === 22 || this.foldStatusValue === 23
  }

  private responsiveFoldAngle(): number {
    if (this.isFoldableDevice && this.isHalfFoldedStatus() && !this.hasUsableFoldAngle) {
      // HALF_FOLD is sufficient to select the observatory layout. 110 degrees
      // is a neutral visual split until the sensor delivers a live value.
      return 110
    }
    return clamp(this.foldAngleValue, 0, 180)
  }

  private refreshFoldState(source: string): void {
    try {
      this.isFoldableDevice = display.isFoldable()
      if (this.isFoldableDevice) {
        this.foldStatusValue = display.getFoldStatus() as number
        this.foldDisplayModeValue = display.getFoldDisplayMode() as number
      }
      hilog.info(0x0000, 'StellariumArkUI', 'foldState source=%{public}s foldable=%{public}s status=%{public}s mode=%{public}s angle=%{public}s', source, this.isFoldableDevice.toString(), this.foldStatusValue.toString(), this.foldDisplayModeValue.toString(), this.foldAngleValue.toString())
    } catch (e) {
      this.isFoldableDevice = false
      hilog.warn(0x0000, 'StellariumArkUI', 'foldState unavailable source=%{public}s', source)
    }
  }

  private registerFoldListeners(): void {
    this.refreshFoldState('aboutToAppear')
    try {
      display.on('foldStatusChange', this.foldStatusChanged)
      display.on('foldDisplayModeChange', this.foldDisplayModeChanged)
      display.on('foldAngleChange', this.foldAngleChanged)
    } catch (e) {
      hilog.warn(0x0000, 'StellariumArkUI', 'fold listeners unavailable')
    }
  }

  private unregisterFoldListeners(): void {
    try {
      display.off('foldStatusChange', this.foldStatusChanged)
      display.off('foldDisplayModeChange', this.foldDisplayModeChanged)
      display.off('foldAngleChange', this.foldAngleChanged)
    } catch (e) { }
  }

  private updateResponsiveLayout(source: string): void {
    if (this.arStore.arCameraActive && this.arControllerImpl !== null) {
      this.arControllerImpl.refreshDisplayRotation()
    }
    const width = this.skyWidth > 1 ? this.skyWidth : 1
    const height = this.skyHeight > 1 ? this.skyHeight : 1
    const shortSide = Math.min(width, height)
    const longSide = Math.max(width, height)
    const aspect = shortSide > 0 ? longSide / shortSide : 1
    const halfFolded = this.isHalfFoldedStatus()
    const folded = this.foldStatusValue === 2
    const explicitlyExpanded = this.foldStatusValue === 1 || this.foldStatusValue === 11 || this.foldDisplayModeValue === 1
    // Fold state describes the physical device, not this window. In floating
    // mode API 22 can still report an expanded fold state after the app window
    // has become phone-sized, so the actual content bounds take precedence.
    const compactWindow = shortSide < 520
    const largeFoldCanvas = this.isFoldableDevice && shortSide >= 620 && aspect <= 1.55
    const tabletCanvas = shortSide >= 700 || (shortSide >= 620 && longSide >= 1000 && aspect <= 1.75)
    const desktopCanvas = width >= 900 && height >= 520
    const angle = this.responsiveFoldAngle()
    const prevMode = this.responsiveLayoutMode
    let nextMode = prevMode

    if (compactWindow) {
      nextMode = 'compact'
    } else if (this.isFoldableDevice && folded && !halfFolded) {
      nextMode = 'compact'
    } else if (this.isFoldableDevice && halfFolded) {
      if (prevMode === 'expanded') {
        nextMode = angle <= 140 ? 'hover' : 'expanded'
      } else if (prevMode === 'hover') {
        if (angle >= 158 && (explicitlyExpanded || largeFoldCanvas || tabletCanvas || desktopCanvas)) {
          nextMode = 'expanded'
        } else if (angle <= 55) {
          nextMode = 'compact'
        } else {
          nextMode = 'hover'
        }
      } else {
        if (angle >= 158 && (explicitlyExpanded || largeFoldCanvas || tabletCanvas || desktopCanvas)) {
          nextMode = 'expanded'
        } else if (angle >= 68) {
          nextMode = 'hover'
        } else {
          nextMode = 'compact'
        }
      }
    } else if (!folded && (explicitlyExpanded || largeFoldCanvas || tabletCanvas || desktopCanvas)) {
      nextMode = 'expanded'
    } else {
      nextMode = 'compact'
    }

    if (this.uiLayoutOverride === 'compact' || this.uiLayoutOverride === 'expanded') {
      nextMode = this.uiLayoutOverride
    }
    const applyLayout = (): void => {
      this.responsiveLayoutMode = nextMode
      this.isFoldHoverLayout = nextMode === 'hover'
      this.isFoldTabletLayout = this.isFoldableDevice && nextMode === 'expanded' && shortSide < 760
      this.isExpandedLayout = nextMode === 'expanded'
      AppStorage.setOrCreate('stellariumReadableUi', this.isLargeDesktopCanvas())
      this.publishUiLayoutState()
    }
    if (nextMode !== prevMode) {
      try {
        if (source === 'onAreaChange') {
          applyLayout()
        } else {
          this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, applyLayout)
        }
      } catch (e) {
        applyLayout()
      }
    } else {
      applyLayout()
    }
    hilog.info(0x0000, 'StellariumArkUI', 'layout source=%{public}s w=%{public}s h=%{public}s foldable=%{public}s status=%{public}s displayMode=%{public}s angle=%{public}s uiMode=%{public}s hover=%{public}s foldTablet=%{public}s expanded=%{public}s', source, width.toString(), height.toString(), this.isFoldableDevice.toString(), this.foldStatusValue.toString(), this.foldDisplayModeValue.toString(), angle.toString(), nextMode, this.isFoldHoverLayout.toString(), this.isFoldTabletLayout.toString(), this.isExpandedLayout.toString())
  }

  aboutToAppear(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[privacy-probe] phase=main-page-appear')
    this.gyroHardwareSupported = this.detectGyroscopeHardwareSupported()
    this.syncUiTypographyScale()
    const localStorage = this.getUIContext().getSharedLocalStorage()
    if (localStorage) {
      this.createInfo = localStorage.get<WindowNativeNodeCreateInfo>('createInfo')
    }
    // 配置媒体 / 平台 / 传感器三个端口适配器（服务层经它们调用 NAPI，不直接 import）。
    this.hostMediaPort.configure((): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext)
    this.hostPlatformPort.configure(
      (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext,
      (): boolean => this.isExpandedLayout
    )
    // 配置位置端口适配器（权限/定位/preferences NAPI 在此收口）。
    this.hostLocationPort.configure((): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext)
    this.hostObservingSharePort.configure(
      (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext,
      (): UIContext => this.getUIContext(),
      (): boolean => this.isExpandedLayout)
    this.observingProximityShare.configure(
      (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext,
      (): ObservingShareLinkPayload | null => this.currentProximitySharePayload(),
      (source: 'knockShare' | 'gesturesShare', payload: ObservingShareLinkPayload): void => {
        void this.haptics().confirmation()
        const key = source === 'gesturesShare' ? 'obs_share_gesture_dispatched' : 'obs_share_knock_dispatched'
        this.flashHint(I18n.format(key, [payload.leadName]))
      }
    )
    // 配置统一设置持久化端口，并异步加载上次保存的 UI 偏好（引擎权威项不在此列）。
    this.hostSettingsPort.configure((): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext)
    this.settingsRepository.attachPort(this.hostSettingsPort)
    this.loadPersistedUiSettings()
    this.loadSatelliteSourceTitles()
    // 把宿主桥注入 ToolsStore。ToolsStore 消费方均为 @ObjectLink，字段赋值即刷新，
    // 故此处 onChanged 注入等价空实现（该域无 publish* 发布点）。
    const hostPort = this.commandPort()
    this.tools.attachPort(hostPort, () => {})
    // 动作回包后的 UI 提示经 ToolsHostHooks.flashHint 注入（store 不触碰 UI）。
    // 配置整包四法（saveAllCoreSettings / restoreCoreDefaults / exportConfig / importConfig）
    this.tools.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      saveAppSettings: (): void => { this.saveAppSettings() },
      copyConfigExportText: (text: string, successHint: ResourceStr): void => {
        copyTextToClipboard(this.hostPlatformPort, text, successHint, { flashHint: (hint: ResourceStr): void => this.flashHint(hint) })
      },
      resetUiSettings: (): void => { this.settingsRepository.resetToDefaults() },
      exitAppAfterRestore: (): void => { this.exitAppAfterRestore() }
    })
    // （解散 SettingsController）：信息模式 / 导航 / 星历 / 显示四域设置动作并回各 store。
    // 均复用同一 HostCommandPort；可观测状态写各 store（无 publish* 发布点，不注入 onChanged），
    // SelectionService 保留族 / 跨 store / 宿主 @State / hilog 经各自具名 hooks 注入。
    this.infoWindowStore.attachPort(hostPort)
    this.infoWindowStore.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      applySelectedInfoMode: (mode: string): void => { this.applySelectedInfoMode(mode) },
      refreshSelectedObject: (): void => { this.refreshSelectedObject() },
      clearSelectedDetailLoaded: (): void => { this.objectDetailStore.selectedDetailLoaded = false }
    })
    this.navigationStore.attachPort(hostPort)
    this.navigationStore.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      setAutoZoomResets: (value: boolean): void => { this.viewSettingsStore.autoZoomResets = value }
    })
    this.ephemerisStore.attachPort(hostPort)
    this.ephemerisStore.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) }
    })
    this.viewSettingsStore.attachPort(hostPort)
    this.viewSettingsStore.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      setCurrentProjection: (name: string): void => { this.currentProjection = name },
      reloadConfigurationSettings: (): void => { this.settingsCtl().loadConfigurationSettings() },
      logProjectionError: (name: string, error: string): void => {
        hilog.error(0x0000, 'StellariumArkUI', 'setProjectionType rejected %{public}s err=%{public}s', name, error)
      },
      refreshSelectedObject: (): void => { this.refreshSelectedObject() }
    })
    // 望远镜/目镜域复用同一个 HostCommandPort 实例。其消费方均为 @ObjectLink，
    // 字段赋值即刷新，且该域无 publish* 发布点，故 onChanged 传空实现。
    this.telescopeStore.attachPort(hostPort, () => {})
    // 「是否应刷新」谓词读宿主 applicationInForeground / panelVisible / activePanel，故宿主保留
    // shouldRefreshTelescopePosition，并在 telescopeCtl() 构造时经 TelescopeHostHooks 注入
    //（控制器不触碰 UI 生命周期；state/TelescopeStore 现为纯数据）。
    // 图层视图域（地景列表 / 行星轨道 / 行星轨迹）复用同一实例；消费方均为
    // @ObjectLink，字段赋值即刷新，该域无 publish* 发布点，onChanged 传空实现。
    this.layerViewStore.attachPort(hostPort, () => {})
    // 图层预设：快照读写/应用与 Preferences 持久化留在宿主，store 只做状态与差异计算。
    this.layerPresetStore.attachHooks({
      loadPresetJson: (done: (json: string) => void): void => { this.loadLayerPresetJson(done) },
      persistPresetJson: (json: string): void => { this.persistLayerPresetJson(json) },
      captureSnapshot: (done: (snapshot: LayerPresetSnapshot) => void): void => { this.captureLayerPresetSnapshot(done) },
      applySnapshot: (snapshot: LayerPresetSnapshot, done: () => void): void => { this.applyLayerPresetSnapshot(snapshot, done) },
      flashHint: (text: string): void => { this.flashHint(text) },
      refreshState: (): void => { this.refreshState() }
    })
    this.layerPresetStore.load()
    // 星表下载域复用同一 HostCommandPort 实例。其消费方（CatalogsPanel）为
    // @ObjectLink，字段赋值即刷新，该域无 publish* 发布点，故 onChanged 传空实现。
    this.catalogStore.attachPort(hostPort, () => {})
    // 代际 languageRefreshSerial（起单一持有者为 LanguageStore）、读写 SearchStore 的
    // pendingPluginCatalogId / searchCategory / categoryModuleId，并调用搜索域动作 loadCategoryObjects
    //（起为 SearchStore 方法）与 CLI 发布点 publishSearchBrowserState —— 全部经
    // CatalogHostHooks 具名注入。
    this.catalogStore.attachHooks({
      languageSerial: (): number => this.languageStore.languageRefreshSerial,
      // download 启动/轮询的 UI 提示经 CatalogHostHooks.flashHint 注入。
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      pendingPluginCatalogId: (): string => this.searchStore.pendingPluginCatalogId,
      clearPendingPluginCatalogId: (): void => { this.searchStore.pendingPluginCatalogId = '' },
      searchCategory: (): string => this.searchStore.searchCategory,
      categoryModuleId: (): string => this.searchStore.categoryModuleId,
      loadCategoryObjects: (category: string, moduleIdOverride: string): void => { this.searchStore.loadCategoryObjects(category, moduleIdOverride) },
      publishSearchBrowserState: (): void => { this.publishSearchBrowserState() },
      // 「跨域共用」标志（catalogHealthLoaded / catalogManifestPresent）仍由宿主持有、经 setter 注入，
      // satelliteCatalogHealth 归属 SatelliteStore 亦经 setter 注入（store 不 import 他 store）。
      setCatalogHealthLoaded: (loaded: boolean): void => { this.catalogHealthLoaded = loaded },
      setCatalogManifestPresent: (present: boolean): void => { this.catalogManifestPresent = present },
      setSatelliteCatalogHealth: (health: CatalogHealthEntry): void => { this.satelliteStore.satelliteCatalogHealth = health }
    })
    // 登记的「引擎自用 / 已登记约定」字段 scenery3dCurrentId 仍由宿主持有，加载器经
    // SceneryHostHooks.setScenery3dCurrentId 注入（宿主保留字段本身）。
    this.sceneryStore.attachPort(hostPort)
    this.sceneryStore.attachHooks({
      setScenery3dCurrentId: (id: string): void => { this.scenery3dCurrentId = id }
    })
    // 相机拼接（MosaicCamera）与古天文辅助线（ArchaeoLines）两域复用同一实例。
    // 两者消费方均为 @ObjectLink，字段赋值即刷新，该域无 publish* 发布点，onChanged 传空实现。
    this.mosaicStore.attachPort(hostPort, () => {})
    this.archaeoStore.attachPort(hostPort, () => {})
    this.calendarsStore.bind(hostPort, (msg: string) => { this.flashHint(msg) }, () => { this.refreshState() })
    this.minorBodiesStore.bind(hostPort, (msg: string) => { this.flashHint(msg) })
    this.nomenclatureStore.bind(hostPort, (msg: string) => { this.flashHint(msg) }, () => { this.refreshState() })
    // 插件管理 / 命令控制台 / 均时差 / 星云贴图四域复用同一实例。其消费方均为
    // @ObjectLink，字段赋值即刷新，四个域都无 publish* 发布点，故 onChanged 传空实现。
    this.pluginStore.attachPort(hostPort, () => {})
    this.commandStore.attachPort(hostPort, () => {})
    this.equationOfTimeStore.attachPort(hostPort, () => {})
    this.nebulaTextureStore.attachPort(hostPort, () => {})
    // store，复用同一 HostCommandPort；两 store 无 publish* 发布点，故仅注入端口与跨域/UI hooks。
    this.nightModeStore.attachPort(hostPort)
    this.nightModeStore.attachPersistFn((night: boolean) => { this.persistNightModePreference(night) })
    this.julianStore.attachPort(hostPort)
    this.julianStore.attachHooks({
      syncWheelFromSimulation: (jd: number): void => { this.wheel().syncFromSimulation(jd) },
      refreshSimTimeLight: (): void => { this.timeCtl().refreshSimTimeLight() }
    })
    this.sessionToolStore.attachPort(hostPort, () => {})
    // 会话导出/应用/迁移的 UI 提示、剪贴板、ToolsStore 文本框与分布式能力经具名注入。
    this.sessionToolStore.attachHooks({
      flashHint: (text: ResourceStr): void => this.flashHint(text),
      copySessionJson: (text: string, successHint: ResourceStr): void => {
        copyTextToClipboard(this.hostPlatformPort, text, successHint, { flashHint: (hint: ResourceStr): void => this.flashHint(hint) })
      },
      sessionImportText: (): string => this.tools.sessionImportText,
      setSessionExportText: (text: string): void => { this.tools.sessionExportText = text },
      shareSessionJson: (json: string): void => { this.shareCollaborationSession(json) },
      canUseDistributed: (): boolean => this.canUseDistributed,
      onTonightReady: (tonight: TonightEvents): void => {
        // 仅在全量数据含 48h 时间轴时才覆盖桌面卡片快照；位置面板 lite 模式不冲掉桌面卡片。
        const cardData = tonight as CardTonightData
        if (cardData.timeline48h !== undefined && cardData.timeline48h.length > 0) {
          this.publishAlmanacCardFromTonight(tonight)
        }
      }
    })
    // 导览域的引擎/定时器/桥在 GuideController；跨域/UI/引擎动作经
    // guideCtl() 的具名 hooks 注入（state/GuideStore 为纯状态）。
    this.guideCtl()
    this.skyCultureSettingsStore.attachPort(hostPort, () => {})
    this.objectDetailStore.attachPort(hostPort, () => {})
    this.objectDetailStore.attachHooks({
      requestSatellitePasses: (expectedName: string): void => { this.requestSatellitePasses(expectedName) }
    })
    // Preferences 读写（原 getUIContext + @ohos.data.preferences）与持久化助手经 hooks 注入
    //（store 不 import NAPI/UI 上下文）。
    this.bookmarkStore.attachPort(hostPort)
    this.bookmarkStore.attachHooks({
      readBookmarksStorage: (): Promise<string> => this.readBookmarksStorage(),
      saveBookmarksToStorage: (): void => { this.saveBookmarksToStorage() },
      // 书签增删跳转提示经 BookmarkHostHooks.flashHint 注入。
      flashHint: (text: ResourceStr): void => { this.flashHint(text) }
    })
    this.obsListStore.attachHooks({
      readObservingListStorage: (): Promise<string> => this.readObservingListStorage(),
      writeObservingListStorage: (json: string): Promise<void> => this.writeObservingListStorage(json),
      saveObservingListStorage: (): void => {
        this.saveObservingListToStorage()
        this.syncObservingProximityShare()
      },
      enrichObservedRecord: (key: string, observedAt: number, detectTimeMode: boolean): void => {
        this.enrichObservedRecord(key, observedAt, detectTimeMode)
      },
      cleanupHeroImage: (path: string): void => { this.cleanupObservingHeroImage(path) }
    })
    this.overlayStore.attachPort(hostPort, () => {})
    // （其 loadSkyCultureConstellationSelectionFlags 已在 自持）；SkyCultuStore /
    // SkyCultureMakerStore 新增同一端口。三域消费方均为 @ObjectLink，字段赋值即刷新，无 publish*
    // 发布点，onChanged 传空实现。loadSkyCultureDetails（详情，写 保留的 skyCultureArtStates
    // 渐进字段）仍由宿主持有、登记 B3，只经 hooks 注入调用；skyCultureActiveColorTarget /
    // drawSkyCultureTerritoryMap / skyCultureCurrentId / applySkyCultureMakerDraft / ensurePluginLoaded /
    // skyCultureMakerDraftFromResponse 同经具名 hooks 注入（store 不 import 桥/UI/他 store）。
    this.skyCultureSettingsStore.attachHooks({
      skyCultureActiveColorTarget: (): string => this.skyCultureActiveColorTarget(),
      drawSkyCultureTerritoryMap: (): void => { this.drawSkyCultureTerritoryMap() },
      skyCultureCurrentId: (): string => this.skyCultureViewStore.currentSkyCultureId
    })
    this.skyCultureViewStore.attachPort(hostPort, () => {})
    this.skyCultureViewStore.attachHooks({
      invalidateSkyCultureDetails: (): void => { ++this.skyCultureDetailsRequestId },
      loadSkyCultureDetails: (): void => { this.loadSkyCultureDetails() }
    })
    this.skyCultureMakerStore.attachPort(hostPort, () => {})
    this.skyCultureMakerStore.attachHooks({
      applySkyCultureMakerDraft: (draft: SkyCultureMakerDraft): void => this.skyCultureMakerCtl().applySkyCultureMakerDraft(draft),
      ensurePluginLoaded: (pluginName: string, callback: () => void, failureCallback?: () => void): void => this.pluginFeatureCtl().ensurePluginLoaded(pluginName, callback, failureCallback),
      skyCultureMakerDraftFromResponse: (response: StellariumBridgeResponse): SkyCultureMakerDraft | undefined => this.skyCultureMakerCtl().skyCultureMakerDraftFromResponse(response)
    })
    // 卫星域有 publish* CLI 发布点（publishSatellitePanelState），
    // 故 onChanged 用它，保持 CLI 侧 satellitePanelState 与 store 同步。
    this.satelliteStore.attachPort(hostPort, (error: string) => { this.publishSatellitePanelState(error) }, () => {
      // 卫星目录在线更新或本地导入 TLE 完成后，同步刷新天象日历卫星卡片、探索页近期天象、桌面过境卡片与通知订阅。
      this.satelliteCalendarDirty = true
      this.sessionToolStore.invalidateTonight()
      if (this.calendarController !== undefined && this.calendarStore.loaded) {
        this.satelliteCalendarDirty = false
        this.calendarController.refreshSatellitePasses()
      }
      this.scheduleCardSnapshotSync(400)
      if (this.notificationStore.satellitePassEnabled) {
        void this.notificationCtl().refreshSubscriptions()
      }
    })
    // 位置域的 loadSavedLocations 读 AppStorage 而非桥，port 暂未使用（预留）。
    this.locationStore.attachPort(hostPort, () => {})
    // 离线搜索 / 保存点的跨域读（LocationPickerStore 助手 + SessionToolStore.observerPlanet）
    // 与跨 store 动作（setLocation / pickerMode）经具名 hooks 注入，store 不 import 他 store。
    this.locationStore.attachHooks({
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      readSavedLocations: (): Promise<string> => this.hostLocationPort.readSavedLocations(),
      writeSavedLocations: (json: string): Promise<void> => this.hostLocationPort.writeSavedLocations(json),
      currentDraft: (): LocationDraft => {
        return {
          name: this.locationPickerStore.locationPickerName,
          latitude: this.locationPickerStore.locationPickerLatitude,
          longitude: this.locationPickerStore.locationPickerLongitude,
          altitude: this.locationPickerStore.locationPickerAltitude,
          planet: this.sessionToolStore.observerPlanet
        }
      },
      observerPlanet: (): string => this.sessionToolStore.observerPlanet,
      quickLocationSearch: (query: string, observerPlanet: string): Array<LocSearchItem> => this.locationPickerStore.quickLocationSearch(query, observerPlanet),
      isCurrentObserverPlanet: (city: HierCity, observerPlanet: string): boolean => this.locationPickerStore.isCurrentObserverPlanet(city, observerPlanet),
      locationDisplayName: (name: string, chinese: boolean, language: string): string =>
        this.locationPickerStore.locationDisplayNameForSearch(name, chinese, language),
      locationSearchCountryName: (countryCode: string, observerPlanet: string,
        chinese: boolean, language: string): string =>
        this.locationPickerStore.locationSearchCountryNameForSearch(countryCode, observerPlanet, chinese, language),
      translateProvince: (name: string, chinese: boolean): string =>
        this.locationPickerStore.translateProvinceForSearch(name, chinese),
      locationPlanet: (city: HierCity): string => this.locationPickerStore.locationPlanet(city),
      applyLocation: (name: string, lat: number, lon: number, alt: number, planet: string): void => { this.locationCtl().setLocation(name, lat, lon, alt, planet) },
      setPickerMode: (mode: string): void => { this.locationPickerStore.locationPickMode = mode }
    })
    // astro 域桥加载 / 请求序号在 astroCalcCtl()；store 只保留数据与纯派生，
    // 故不 attachPort，只注入纯跨域读取 / 格式化 hooks。
    this.astroStore.attachHooks({
      hasSelectedObject: () => this.objectDetailStore.hasSelectedObject(),
      selectedObjectName: () => this.objectDetailStore.selectedName,
      wutCategory: () => this.wutStore.wutCategory,
      wutObservationTime: () => this.wutStore.wutObservationTime,
      fmtDateTime: (s: string | undefined) => this.astroCalcCtl().fmtDateTime(s)
    })
    // 经具名 hooks 回指控制器；每 1s 计时器与面板开合只调用 store 的 loadPolarScopeData /
    // cancelPolarScopeRequest。
    this.polarScopeStore.attachPort(hostPort)
    this.polarScopeStore.attachHooks({
      shouldRefreshPolarScope: () => this.polarScopeCtl().shouldRefreshPolarScope()
    })
    // publishAstroPanelState，保持 CLI 侧 astroPanelState 的 wut 字段同步。
    this.wutStore.attachPort(hostPort, () => { this.publishAstroPanelState() })
    // 故此处三个 hooks 转发给控制器（store 仍不 import NAPI/UI，不走桥、无 publish*，不注入 CommandPort）。
    this.objectMediaStore.attachHooks({
      readRawSidecar: (path: string, expectedBytes: number, label: string): ArrayBuffer => this.hostMediaPort.readRawSidecar(path, expectedBytes, label),
      decodeObjectInspectorModelTextureFromPng: (pngFilePath: string, ringPngFilePath: string, mediaGeneration: number, expectedSelection: string, expectedPath: string): void =>
        this.objectModelRendererCtl().decodeObjectInspectorModelTextureFromPng(pngFilePath, ringPngFilePath, mediaGeneration, expectedSelection, expectedPath),
      commitObjectInspectorModelTexture: (texture: ArrayBuffer, ringTexture: ArrayBuffer | undefined, mediaGeneration: number, expectedSelection: string, expectedPath: string, sourceLabel: string): void =>
        this.objectModelRendererCtl().commitObjectInspectorModelTexture(texture, ringTexture, mediaGeneration, expectedSelection, expectedPath, sourceLabel),
      failObjectInspectorModelTexture: (mediaGeneration: number, reason: string): void => this.objectModelRendererCtl().failObjectInspectorModelTexture(mediaGeneration, reason)
    })
    // TimeStore，均复用同一 HostCommandPort 实例。三者消费方均为 @ObjectLink（字段赋值即刷新），
    // 且无 publish* 发布点，故 onChanged 传空实现。跨 store 写入的字段与两个与宿主动作共享的
    // 助手（applySelectedInfoMode / applyTimeSettings / syncNightModeFromEngine）按 「额外注入」
    // 经具名 hooks 注入；applyAtmosphereResponse 已于 并回 AtmosphereStore。
    this.locationPickerStore.attachPort(hostPort, () => {})
    this.locationPickerStore.attachHooks({
      setSkyCultureObserverLatitude: (value: number): void => { this.skyCultureSettingsStore.skyCultureObserverLatitude = value },
      setObserverPlanet: (value: string): void => { this.sessionToolStore.observerPlanet = value }
    })
    // OHOS 首次运行默认开启深空背景图与比例标识；迁移标记存在后保留用户选择。
    if (this.startupArtComplete) {
      this.startupChoreographyStarted = true
      this.startupChoreographyActive = false
      this.startupChromeOpacity = 1.0
      this.commandPort().requestWhenReady('skipStartupAnimation', 'immediate', () => {})
    }
    this.commandPort().requestWhenReady('applyDeepSkyDefaults', '', () => { this.refreshState() })
    // OHOS 首次运行默认开启“随观测星球自动选择地景”；已显式保存过的偏好保持不变。
    this.commandPort().requestWhenReady('applyLandscapeDefaults', '', () => { this.refreshState() })
    // OHOS 没有 PC 位置对话框中的“自动启用大气”选项：固定开启，返回地球时由核心
    // 恢复用户保存的大气/雾偏好。
    this.commandPort().requestWhenReady('applyEnvironmentDefaults', '', () => { this.refreshState() })
    // 持久化观测点恢复统一在 StartupBridge.runStartupBridgeTasks() 中于引擎就绪后执行，
    // 不在 aboutToAppear 提前下发（否则早于 Qt 核心初始化，1s 超时后误弹「切换观测点失败」）。
    this.timeStore.attachPort(hostPort, () => {})
    this.timeStore.attachHooks({
      // TimeStore 在 getNightMode 首次入队时记录该序号，回包到达时用它校验快照年龄。
      nightModeEpoch: (): number => this.nightModeStore.nightModeEpoch(),
      syncNightModeFromEngine: (engineNight: boolean, requestEpoch: number): void => this.nightModeStore.syncNightModeFromEngine(engineNight, requestEpoch),
      applyAtmosphereResponse: (response: StellariumBridgeResponse): void => this.atmosphereStore.applyAtmosphereResponse(response)
    })
    // 设置「配置回读」加载在 settingsCtl()：TimeSettingsStore 为纯数据，
    // 8 连发桥读归 SettingsController；跨域 setter 作为 TimeSettingsHostHooks 在该控制器惰性构造处注入。
    // 航海星 / 流星雨 / 搜索三域分别自持加载器（loadNavStars / loadMeteorShowers /
    // loadCategoryObjects）与其配对写方；三者复用同一 HostCommandPort 实例，消费方均为
    // @ObjectLink（字段赋值即刷新），无 publish* 发布点，故 onChanged 传空实现。
    this.navStarsStore.attachPort(hostPort, () => {})
    this.meteorStore.attachPort(hostPort, () => {})
    this.searchStore.attachPort(hostPort, () => {})
    // 插件加载器与搜索历史 Preferences 读写经 SearchHostHooks 具名注入（store 不 import 桥/UI/NAPI）。
    this.searchStore.attachHooks({
      publishSearchBrowserState: (): void => { this.publishSearchBrowserState() },
      categoryModuleIdFor: (category: string): string => this.catalogStore.categoryModuleIdFor(category),
      ensurePluginLoaded: (pluginName: string, callback: () => void, failureCallback?: () => void): void => this.pluginFeatureCtl().ensurePluginLoaded(pluginName, callback, failureCallback),
        celestialTitle: (nativeName: string, englishName: string): string => celestialTitle(nativeName, englishName),
      readSearchHistoryStorage: (): Promise<string> => this.readSearchHistoryStorage(),
      writeSearchHistoryStorage: (json: string): Promise<void> => this.writeSearchHistoryStorage(json)
    })
    // （AudioEngine 是原生桥）与 UI 提示经具名 hooks 注入（store 不 import NAPI/UI）。
    try {
      const hostCtx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
      if (hostCtx !== undefined) {
        AudioEngine.getInstance().attachContext(hostCtx)
      }
    } catch (_e) { }
    this.audioStore.attachHooks({
      setMusicPlaying: (enabled: boolean): void => {
        void AudioEngine.getInstance().setMusicEnabled(enabled)
      },
      setSfxEnabled: (enabled: boolean): void => {
        AudioEngine.getInstance().setSfxEnabled(enabled)
      },
      setAudioVolume: (volume: number): void => {
        AudioEngine.getInstance().setVolume(volume)
      },
      setAetherisMood: (mood: AetherisMoodId): void => {
        AudioEngine.getInstance().setAetherisMood(mood)
      },
      setAetherisMaterial: (preset: AetherisMaterialPreset): void => {
        AudioEngine.getInstance().setAetherisMaterialPreset(preset)
      },
      randomizeAetherisSeed: (): void => {
        const res = AudioEngine.getInstance().randomizeAetherisSeed()
        this.audioStore.syncGeneratedSeed(res.seed, res.mood, AudioEngine.getInstance().getAetherisPresetForState())
        this.flashHint(`已切换星音签名：${res.seed}`)
      },
      skipNextAct: (): void => {
        AudioEngine.getInstance().skipNextAct()
        this.flashHint('已平滑切换至下一星穹乐章')
      },
      playAudioLogo: (): void => {
        AudioEngine.getInstance().playAudioLogo()
      },
      persistAudioSettings: (): void => {
        this.settingsRepository.patch(this.collectUiSettings())
      },
      flashHint: (text: ResourceStr): void => this.flashHint(text)
    })
    this.startPageAfterPrivacyIfNeeded()
  }

  private onQtNativeNodeAttach(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[privacy-probe] phase=qt-native-node-attach')
    if (this.createInfo !== undefined) {
      this.createInfo.onAttach()
    }
  }

  private onQtNativeNodeAppear(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[privacy-probe] phase=qt-native-node-appear')
    if (this.createInfo !== undefined) {
      this.createInfo.onAppear()
    }
  }

  private onQtNativeNodeDisappear(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[privacy-probe] phase=qt-native-node-disappear')
    if (this.createInfo !== undefined) {
      this.createInfo.onDisAppear()
    }
  }

  private onQtSurfaceAppear(): void {
    hilog.info(0x0000, 'StellariumArkUI', '[privacy-probe] phase=qt-surface-appear')
  }

  private onPrivacyNativeStartupAllowedChanged(): void {
    hilog.info(0x0000, 'StellariumArkUI',
      '[privacy-probe] phase=native-node-gate-observed allowed=%{public}s', this.privacyNativeStartupAllowed.toString())
    this.refreshPrivacyConsentCache()
    this.startPageAfterPrivacyIfNeeded()
  }

  private onCliUiEventChanged(): void {
    if (this.cliUiEvent.length === 0) {
      return
    }
    try {
      const event = JSON.parse(this.cliUiEvent) as Record<string, Object>
      const requestId = event['requestId'] as string
      if (requestId === undefined || requestId.length === 0 || requestId === this.lastCliUiEventId) {
        return
      }
      this.lastCliUiEventId = requestId
      const commandName = event['commandName'] as string
      if (this.isFeatureCliCommand(commandName)) {
        void this.executeFeatureCli(commandName, String(event['payload'] ?? ''), requestId)
        return
      }
      const response = event['response'] as StellariumBridgeResponse
      if (commandName === 'setOcularsTab') {
        const tab = Number(String(event['payload'] ?? '').trim())
        if (!this.panelVisible || this.activePanel !== 'oculars') this.openPanelFromCli('oculars')
        this.telescopeStore.ocularPanelTab = tab
        return
      }
      if (commandName === 'openOcularEquipmentEditor') {
        const parts = String(event['payload'] ?? '').trim().split('|')
        const kind = parts[0]
        const index = parts.length > 1 ? Number(parts[1]) : -1
        this.ocularEditorRequest = kind + '|' + index.toString() + '|' +
          (++this.ocularEditorRequestSeq).toString()
        if (!this.panelVisible || this.activePanel !== 'oculars') this.openPanelFromCli('oculars')
        return
      }
      if (commandName === 'closeOcularEquipmentEditor') {
        this.ocularEditorRequest = 'close|0|' + (++this.ocularEditorRequestSeq).toString()
        return
      }
      if (commandName === 'setObservingTab') {
        const tab = String(event['payload'] ?? '').trim()
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.obsListStore.setActiveTab(tab)
        return
      }
      if (commandName === 'setObservingTargetObserved') {
        const payload = String(event['payload'] ?? '').trim()
        const separator = payload.lastIndexOf('|')
        if (separator <= 0) return
        const key = payload.substring(0, separator).trim()
        const value = payload.substring(separator + 1).trim()
        let observed = true
        let timestamp = -1
        if (value === '0') {
          observed = false
        } else if (value !== '1') {
          const parsed = Number(value)
          if (!Number.isFinite(parsed) || parsed <= 0) return
          timestamp = Math.floor(parsed)
        }
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.markObservingTargetObserved(key, observed, timestamp)
        return
      }
      if (commandName === 'setObservingNotes') {
        const payload = String(event['payload'] ?? '').trim()
        let key = ''
        let notes = ''
        if (payload.startsWith('{')) {
          try {
            const parsed = JSON.parse(payload) as Record<string, Object>
            key = parsed['key'] !== undefined && parsed['key'] !== null ? String(parsed['key']).trim() : ''
            notes = parsed['notes'] !== undefined && parsed['notes'] !== null ? String(parsed['notes']) : ''
          } catch (_e) {
            return
          }
        } else {
          const separator = payload.indexOf('|')
          if (separator <= 0) return
          key = payload.substring(0, separator).trim()
          notes = payload.substring(separator + 1)
        }
        if (key.length === 0) return
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.obsListStore.setNotes(key, notes.trim())
        return
      }
      if (commandName === 'clearObservingTimestamps') {
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.clearObservingTimestamps()
        return
      }
      if (commandName === 'addObservingCustomTarget') {
        const parts = String(event['payload'] ?? '').split('|')
        if (parts.length < 3 || parts.length > 4) return
        const name = parts[0].trim()
        if (name.length === 0) return
        const input: ObservingCustomTargetInput = {
          name: name,
          raText: parts[1],
          decText: parts[2],
          mode: parts.length > 3 ? parts[3].trim() : 'j2000',
          notes: '',
          centerAfter: false,
          overrideKey: ''
        }
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.submitObservingCustomTarget(input, (ok: boolean, errorCode: string) => {
          if (!ok) {
            this.flashHint(errorCode === 'convert' ? I18n.t('obs_convert_unavailable')
              : (errorCode === 'dec' ? I18n.t('obs_custom_bad_dec') : I18n.t('obs_custom_bad_ra')))
          }
        })
        return
      }
      if (commandName === 'exportObservingJson') {
        this.resolveObservingLocation((location: ObservingLocationSnapshot) => {
          const now = new Date()
          const json = buildObservingExportJson(this.obsListStore.records, this.obsListStore.heroKey, location, now,
            I18n.t('obs_copied_title'))
          try {
            const path = this.writeObservingExportCache(json)
            const bytes = fileIo.statSync(path).size
            AppStorage.setOrCreate('stellariumObservingExportState', JSON.stringify({
              ok: true, requestId: requestId, path: path, bytes: bytes
            }))
          } catch (e) {
            AppStorage.setOrCreate('stellariumObservingExportState', JSON.stringify({
              ok: false, requestId: requestId, error: String(e)
            }))
          }
        })
        return
      }
      if (commandName === 'exportObservingShareCard') {
        this.renderObservingShareCard(true, true, requestId)
        return
      }
      if (commandName === 'setObservingHero') {
        const key = String(event['payload'] ?? '').trim()
        if (!this.panelVisible || this.activePanel !== 'observing') this.openPanelFromCli('observing')
        this.obsListStore.setHeroKey(key)
        return
      }
      if (commandName === 'setOcularsScroll') {
        const value = Number(String(event['payload'] ?? '').trim())
        if (!this.panelVisible || this.activePanel !== 'oculars') this.openPanelFromCli('oculars')
        this.ocularsScrollRequest = value.toString() + '|' + (++this.ocularsScrollRequestSeq).toString()
        return
      }
      if ((commandName === 'addOcularEquipment' || commandName === 'updateOcularEquipment' ||
        commandName === 'deleteOcularEquipment' || commandName === 'moveOcularEquipment' ||
        commandName === 'importOcularEquipment' || commandName === 'setTelradFov' ||
        commandName === 'setOcularSetting' || commandName === 'selectOcularInstrument') && response.ok === true) {
        this.telescopeStore.loadOculars(false)
        return
      }
      if (commandName === 'setUiLayoutMode') {
        const mode = String(event['payload'] ?? '').trim().toLowerCase()
        if (mode === 'auto' || mode === 'compact' || mode === 'expanded') {
          this.uiLayoutOverride = mode
          this.updateResponsiveLayout('cli')
        }
        return
      }
      if (commandName === 'startGuide' || commandName === 'guideAction') {
        this.guideCtl().executeGuideRequest(commandName, String(event['payload'] ?? ''), requestId)
        return
      }
      if (commandName === 'setSatellitesFlag' && response.ok === true) {
        const parts = String(event['payload'] ?? '').split(':')
        const enabled = parts[1] === '1' || parts[1] === 'true'
        this.satelliteStore.satelliteFlagMutationId++
        if (parts[0] === 'labels') this.satelliteStore.satLabels = enabled
        else if (parts[0] === 'orbitLines') this.satelliteStore.satOrbitLines = enabled
        else if (parts[0] === 'hints') this.satelliteStore.satHints = enabled
        else if (parts[0] === 'iconicMode') this.satelliteStore.satIconicMode = enabled
        else if (parts[0] === 'hideInvisible') this.satelliteStore.satHideInvisible = enabled
        else if (parts[0] === 'showDebris') this.satelliteStore.satShowDebris = enabled
        this.publishSatellitePanelState()
        return
      }
      if (commandName === 'setSatellitePanelGroup') {
        this.satelliteCtl().selectSatelliteGroup(String(event['payload'] ?? '').trim())
        return
      }
      if (commandName === 'setSatellitePanelSection') {
        const section = String(event['payload'] ?? '').trim()
        if (['main', 'settings', 'sources', 'imports', 'display', 'countdown', 'diagnostics'].includes(section)) {
          this.satelliteStore.satPanelSection = section
          if (section === 'diagnostics') this.satelliteStore.loadSatellites(true)
          this.resetActivePanelScroll()
          this.publishSatellitePanelState()
        } else this.publishSatellitePanelState('unknown satellite section')
        return
      }
      if (commandName === 'refreshSatelliteCatalog' || commandName === 'importSatelliteTle') {
        this.satelliteStore.loadSatellites(true, true)
      }
      if (commandName === 'setLocationMapProvider') {
        this.locationCtl().setLocationMapProvider(String(event['payload'] ?? '').trim())
        return
      }
      if ((commandName === 'setObserverPlanet' || commandName === 'setLocation' || commandName === 'setLocationCoords' || commandName === 'setLocationByName') && response.ok === true) {
        this.locationCtl().syncObserverFromNative()
        return
      }
      if (commandName === 'setSearchBrowserPage' || commandName === 'selectSearchCategory') {
        if (!this.panelVisible || this.activePanel !== 'search') this.openPanelFromCli('search')
        this.searchStore.searchText = ''
        const value = String(event['payload'] ?? '').trim()
        if (commandName === 'selectSearchCategory') this.searchCtl().selectSearchFilterCategory(value)
        else this.searchCtl().setSearchFilterPage(value === 'browse' ? '' : value)
        this.publishSearchBrowserState()
        return
      }
      if (commandName === 'setSearchBrowserFilter') {
        if (!this.panelVisible || this.activePanel !== 'search') this.openPanelFromCli('search')
        const parts = String(event['payload'] ?? '').split('|')
        if (parts[0] === 'visibility') this.searchCtl().selectSearchVisibilityFilter(parts[1])
        else this.searchCtl().selectSearchInstrumentFilter(parts[1])
        this.publishSearchBrowserState()
        return
      }
      if (commandName === 'setAstroTab' || commandName === 'setAstroGroup') {
        if (this.panelVisible && this.activePanel === 'astro') {
          if (commandName === 'setAstroTab') this.astroCalcCtl().selectAstroTab(Number(event['payload']))
          else this.astroCalcCtl().selectAstroGroup(Number(event['payload']))
        }
        this.publishAstroPanelState()
        return
      }
      if (commandName === 'setAstroFilter') {
        const parts = String(event['payload'] ?? '').split('|')
        this.astroCalcCtl().selectAstroFilter(parts[0], parts[1])
        return
      }
      if (commandName === 'setAstroScroll') {
        this.astroPanelScroller.scrollTo({ xOffset: 0, yOffset: Number(event['payload']), animation: false })
        this.publishAstroPanelState()
        return
      }
      if (commandName === 'setSatellitePanelScroll') {
        const offset = Number(event['payload'])
        if (Number.isFinite(offset) && offset >= 0) {
          this.activePanelScroller().scrollTo({ xOffset: 0, yOffset: offset, animation: false })
        }
        this.publishSatellitePanelState()
        return
      }
      if (commandName === 'setObjectDetailTab') {
        if (this.objectDetailStore.selectedName.length > 0) {
          this.infoWindowStore.infoWinVisible = true
          this.selectObjectDetailTab(Number(event['payload']))
        }
        return
      }
      if (commandName === 'setObjectModelView') {
        const value = String(event['payload'] ?? '').trim()
        if (this.objectMediaStore.objectInspectorMediaKind !== 'model') {
          AppStorage.setOrCreate('stellariumObjectModelView', JSON.stringify({
            ok: false, requestId: requestId, error: 'selected object has no 3D model'
          }))
          return
        }
        if (value === 'open') {
          this.infoWindowStore.infoWinVisible = true
          this.selectObjectDetailTab(2)
        } else if (value === 'immersive') {
          this.objectModelRendererCtl().setObjectInspectorModelImmersive(true)
        } else if (value === 'close') {
          this.objectModelRendererCtl().setObjectInspectorModelImmersive(false)
        } else if (value === 'reset') {
          this.objectModelRendererCtl().resetObjectInspectorModelView()
        } else {
          const parts = value.split('|')
          this.objectModelRendererCtl().rotateObjectInspectorModel(Number(parts[0]), Number(parts[1]))
          this.objectModelRendererCtl().requestObjectInspectorModelRender(true)
        }
        return
      }
      if (commandName === 'setMosaicCamera' || commandName === 'getMosaicCamera') {
        if (response.ok === true) this.mosaicStore.loadMosaicCamera(false)
        return
      }
      if (commandName === 'getNebulaTextureStatus' || commandName === 'setNebulaTexturesVisible' ||
        commandName === 'setNebulaTextureConflictAvoidance') {
        if (response.ok === true) this.nebulaTextureStore.nebulaTextureStatus = response as NebulaTextureStatus
        return
      }
      if (commandName === 'setTimeSetting' || commandName === 'getTimeSettings' ||
        commandName === 'setDateFormat' || commandName === 'setTimeFormat') {
        this.timeCtl().applyTimeSettings(response)
        return
      }
      if (commandName === 'setInformationSetting' || commandName === 'getInformationSettings') {
        if (response.ok !== true) return
        this.infoWindowStore.informationMode = response.infoMode ?? this.infoWindowStore.informationMode
        if (response.customInfoMask !== undefined) this.infoWindowStore.informationCustomMask = Number(response.customInfoMask)
        this.applySelectedInfoMode(this.infoWindowStore.informationMode)
        this.objectDetailStore.selectedDetailLoaded = false
        this.refreshSelectedObject()
        return
      }
      if (commandName === 'setLanguage' && response.ok === true) {
        const language = String(event['payload'] ?? '').trim()
        if (language.length > 0) this.setLanguage(language)
        return
      }
      if (commandName === 'openUiPanel') {
        const panel = String(event['payload'] ?? '').trim()
        if (isCliPanelName(panel)) {
          this.openPanelFromCli(panel)
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] opened panel=%{public}s', panel)
        } else {
          hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] rejected panel=%{public}s', panel)
        }
        return
      }
      if (commandName === 'openPluginFeature') {
        const pluginId = String(event['payload'] ?? '').trim()
        if (pluginId.length > 0) {
          this.pluginFeatureCtl().openPluginFeature(pluginId)
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] opened plugin feature=%{public}s', pluginId)
        } else {
          hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] rejected empty plugin feature')
        }
        return
      }
      if (commandName === 'setLayerTab') {
        const tabId = Number(String(event['payload'] ?? '').trim())
        if (this.activePanel === 'layers' && this.panelVisible && Number.isInteger(tabId) && tabId >= 0 && tabId <= 7) {
          this.layerCtl().selectViewTab(tabId)
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] layer tab=%{public}d', tabId)
        } else {
          hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] rejected layer tab=%{public}s', String(event['payload'] ?? ''))
        }
        return
      }
      if (commandName === 'setSkyCultureMakerTab') {
        const tabId = Number(String(event['payload'] ?? '').trim())
        if (this.activePanel === 'skyCultureMaker' && this.panelVisible && Number.isInteger(tabId) && tabId >= 0 && tabId <= 2) {
          this.skyCultureMakerStore.tab = tabId
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] sky culture maker tab=%{public}d', tabId)
        } else {
          hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] rejected sky culture maker tab=%{public}s', String(event['payload'] ?? ''))
        }
        return
      }
      if (commandName === 'setGyroscopeEnabled') {
        const value = String(event['payload'] ?? '').trim().toLowerCase()
        if (value === '1' || value === 'true' || value === 'on') {
          this.gyroCtl().toggleGyroscope(true)
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] gyroscope enabled=true')
        } else if (value === '0' || value === 'false' || value === 'off') {
          this.gyroCtl().toggleGyroscope(false)
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] gyroscope enabled=false')
        } else {
          hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] rejected gyroscope value=%{public}s', value)
        }
        return
      }
      if (commandName === 'setTelescopeLivePosition') {
        const value = String(event['payload'] ?? '').trim().toLowerCase()
        const enabled = value === '1' || value === 'true' || value === 'on'
        this.telescopeCtl().setTelescopeLivePosition(enabled)
        hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] telescope live position enabled=%{public}s', enabled.toString())
        return
      }
      if (commandName === 'setSkyCulture' && response.ok === true) {
        const cultureId = response.cultureId !== undefined
          ? String(response.cultureId)
          : String(event['payload'] ?? '').trim()
        if (cultureId.length > 0) {
          this.skyCultureCtl().captureSkyCultureAnchor(cultureId)
          this.skyCultureViewStore.pendingId = cultureId
          this.skyCultureViewStore.currentSkyCultureId = cultureId
          this.loadSkyCultureDetails()
          hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] sky culture=%{public}s', cultureId)
        }
        return
      }
      if (commandName === 'closeUiPanel') {
        this.closePanel(true)
        hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] closed panel')
        return
      }
      if (commandName === 'playScript' && response.ok === true) {
        this.scriptStore.scriptFocusActive = true
        this.scriptStore.scriptLaunching = false
        this.scriptStore.scriptLaunchingName = ''
        this.scriptStore.scriptId = String(event['payload'] ?? '')
        this.scriptStore.scriptStartGraceUntil = Date.now() + 2500
        this.panelVisible = false
        this.infoWindowStore.infoWinVisible = false
        this.scriptPlaybackCtl().startScriptStatusPolling()
        return
      }
      if (commandName === 'continueScript' && response.ok === true) {
        this.getUIContext().animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
          this.scriptStore.scriptWaiting = false
          this.scriptStore.scriptWaitMessage = ''
        })
        return
      }
      if (commandName === 'setScriptRate' && response.ok === true) {
        const rate = Number(String(event['payload'] ?? '').trim())
        if (Number.isFinite(rate) && rate > 0) {
          this.scriptStore.scriptRate = rate
        }
        return
      }
      if (commandName === 'stopScript' && response.ok === true && this.scriptStore.scriptSessionActive(this.tools.recording, this.guideStore.guideState.active)) {
        this.scriptPlaybackCtl().finishNativeScriptUi(I18n.t('script_stopped'))
        return
      }
      if (commandName === 'backUiPanel') {
        this.goBackPanel()
        hilog.info(0x0000, 'StellariumArkUI', '[cli-ui] navigated back')
        return
      }
      if (commandName === 'clearSelection' || response.found !== true) {
        this.applySelectedObject(response)
        return
      }
      this.applySelectedObject(response, false, 'center')
      hilog.info(0x0000, 'StellariumArkUI',
        '[cli-ui] selection synchronized command=%{public}s name=%{public}s',
        commandName, this.objectDetailStore.selectedName)
    } catch (err) {
      hilog.warn(0x0000, 'StellariumArkUI', '[cli-ui] event ignored: %{public}s', JSON.stringify(err))
    }
  }

  private startPageAfterPrivacyIfNeeded(): void {
    if (!this.privacyNativeStartupAllowed || this.privacyPageStartupStarted) {
      return
    }
    this.refreshPrivacyConsentCache()
    this.privacyPageStartupStarted = true
    const feedback = this.haptics()
    feedback.setForeground(this.applicationInForeground)
    void feedback.initialize().then(() => this.refreshHapticState())
    void this.notificationCtl().loadPreferences()
    this.startTwinkle()
    // 观测列表统一由 store 从 Preferences 载入：旧版 string[] 在 store 内迁移为
    // { version: 1, records, heroKey } 并写回；AppStorage 仅作为进程内回退。
    this.obsListStore.loadObservingListFromStorage()
    this.searchStore.loadSearchHistoryFromStorage()
    this.bookmarkStore.loadBookmarksFromStorage()
    this.registerFoldListeners()
    this.subscribeApplicationLifecycle()
    this.startupBridge().startupBridgeSync()
    // 快捷面板编辑态与展开限位的落盘 / 提示经 hooks 注入面板自己的 store（面板不 import NAPI）。
    this.quickPanelStore.configure({
      saveOrder: (json: string) => { this.saveQuickActionOrder(json) },
      saveExpanded: (expanded: boolean) => { this.saveQuickExpanded(expanded) },
      hint: (text: string) => { this.flashHint(text) }
    })
    this.loadQuickActionOrderFromStorage()
  }

  // 快捷面板 12 格顺序的持久化（store `stellarium_quick_panel` / key `order`，与书签 / 观测列表同套）。
  // 校验与回落默认在 store 内（它拿到的串一定是合法的），此处只负责读写盘。
  private saveQuickActionOrder(json: string): void {
    if (json.length === 0) return
    this.writeQuickActionOrder(json)
  }

  private async writeQuickActionOrder(json: string): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, QUICK_PANEL_STORE)
      await store.put('order', json)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save quick panel order failed: %{public}s', String(e))
    }
  }

  // 从 preferences 恢复顺序；缺省 / 损坏时 store 自行回落默认（见 QuickPanelStore.restoreOrder）。
  private async loadQuickActionOrderFromStorage(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, QUICK_PANEL_STORE)
      const raw = await store.get('order', '')
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as Object[]
        const order: string[] = []
        for (const entry of parsed) order.push(String(entry))
        this.quickPanelStore.restoreOrder(order)
      }
      // 红光手电亮度与快捷面板顺序同店存放；缺省/损坏时保持满亮度。
      const brightness = await store.get('redLightBrightness', 1.0)
      if (typeof brightness === 'number' && Number.isFinite(brightness)) {
        this.redLightBrightness = Math.max(0.05, Math.min(1.0, brightness))
      }
      // 恢复快捷面板长/短限位记忆（默认关闭=短限位；用户滚长后关闭再打开保持变长状态）。
      const savedExpanded = await store.get('expanded', false)
      if (typeof savedExpanded === 'boolean') {
        this.quickPanelStore.setExpanded(savedExpanded, false)
      }
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'load quick panel order failed: %{public}s', String(e))
    }
  }

  private saveQuickExpanded(expanded: boolean): void {
    void (async (): Promise<void> => {
      try {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
        const store = await preferences.getPreferences(ctx, QUICK_PANEL_STORE)
        await store.put('expanded', expanded)
        await store.flush()
      } catch (e) {
        hilog.warn(0xD002, 'Stellarium', 'save quick panel expanded failed: %{public}s', String(e))
      }
    })()
  }

  private saveRedLightBrightness(): void {
    const value = this.redLightBrightness
    void (async (): Promise<void> => {
      try {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
        const store = await preferences.getPreferences(ctx, QUICK_PANEL_STORE)
        await store.put('redLightBrightness', value)
        await store.flush()
      } catch (e) {
        hilog.warn(0xD002, 'Stellarium', 'save red-light brightness failed: %{public}s', String(e))
      }
    })()
  }

  // 启动期自动定位（只触发一次）。GPS 可用时更新为真实位置，不可用时回退到已保存/默认位置。
  aboutToDisappear(): void {
    if (this.redLightOn) {
      this.redLightOn = false
      void this.applyRedLightWindow(false)
    }
    if (this.redLightBrightnessTimer >= 0) {
      clearTimeout(this.redLightBrightnessTimer)
      this.redLightBrightnessTimer = -1
    }
    if (this.quickWheelResetTimer >= 0) {
      clearTimeout(this.quickWheelResetTimer)
      this.quickWheelResetTimer = -1
    }
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    this.stopSkyHoverRefresh()
    this.stopStartupChoreographyTimer()
    if (this.sharedLocationRetryTimer >= 0) {
      clearTimeout(this.sharedLocationRetryTimer)
      this.sharedLocationRetryTimer = -1
    }
    this.calendarController?.dispose()
    this.calendarController = undefined
    this.observingProximityShare.unregisterAll()
    this.liveViewControllerImpl?.dispose()
    this.liveViewControllerImpl = undefined
    if (this.satPromptScanTimer !== 0) {
      clearInterval(this.satPromptScanTimer)
      this.satPromptScanTimer = 0
    }
    if (this.reentryPollTimer !== 0) {
      clearInterval(this.reentryPollTimer)
      this.reentryPollTimer = 0
    }
    this.guideCtl().stopGuideTimer()
    this.guideCtl().resetJourneyFlags()
    this.guideCtl().stopPlayer()
    this.skyCultureMakerCtl().flushSkyCultureMakerSave()
    this.searchCtl().stop()
    this.saveAppSettings()
    this.skyInputCtl().stop()
    this.clearStarBrightnessHudTimer()
    this.keyboardShortcutCtl().setSkyFocused(false)
    this.gyroCtl().stopGyroscope(false)
    if (this.locationControllerImpl !== null) {
      this.locationControllerImpl.stopForegroundLocationWatch()
    }
    if (this.arControllerImpl !== null) {
      void this.arControllerImpl.disableArCamera(false)
    }
    this.detailRefreshCtl().stop()
    this.objectInspectorMediaCtl().stopObjectInspectorMediaWarmup()
    this.objectInspectorMediaCtl().stopBodyDetailWarmup()
    this.objectInspectorMediaCtl().clearObjectInspectorDecodedImage()
    this.skyCultureCtl().invalidateSkyCultureArtDecode()
    this.skyCultureCtl().clearSkyCultureArtThumbnails()
    if (this.stateRefreshTimer >= 0) {
      clearTimeout(this.stateRefreshTimer)
      this.stateRefreshTimer = -1
    }
    if (this.panelDataLoadTimer >= 0) {
      clearTimeout(this.panelDataLoadTimer)
      this.panelDataLoadTimer = -1
    }
    this.stateRefreshRequestPending = false
    this.stateRefreshQueued = false
    const skyCulturePixelMap = this.skyCultureViewStore.artPreviewPixelMap
    this.skyCultureViewStore.artPreviewPixelMap = undefined
    releaseDecodedImage(this.hostMediaPort, skyCulturePixelMap, 'disappear-sky-culture-art')
    this.skyCultureMakerCtl().clearSkyCultureMakerArtworkPreview('disappear-sky-culture-maker-artwork')
    this.skyTextureStatusCtl().stop()
    this.timeCtl().stopPanelTimers()
    this.viewCoordinateCtl().stopViewCoordinateTimer()
    this.stopDockClockTimer()
    if (this.timeWheelController !== undefined) { this.timeWheelController.stop() }
    this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
    this.polarScopeCtl().stopPolarScopeTimer()
    this.astroCalcCtl().stopAstroCalcContextTimer()
    this.telescopeCtl().stopTelescopeLivePosition(false)
    this.scriptPlaybackCtl().stopScriptStatusPolling()
    this.catalogStore.stopPolling()
    this.recordingCtl().stop()
    this.unregisterFoldListeners()
    this.unsubscribeApplicationLifecycle()
  }

  private handleDirectCardRoute = (_routeJson: string): void => {
    this.consumeCardRoute()
  }

  private subscribeApplicationLifecycle(): void {
    setLifecycleListener(this.handleApplicationLifecycle)
    setCardRouteListener(this.handleDirectCardRoute)
  }

  private unsubscribeApplicationLifecycle(): void {
    this.hapticFeedback?.setForeground(false)
    setLifecycleListener(undefined)
    setCardRouteListener(undefined)
  }

  // validateTelescopeEditorStatus / selectTelescopeProfile / beginNewTelescopeProfile / selectTelescopeProtocol /
  // saveTelescopeProfile / deleteTelescopeProfile / testTelescopeConnection / applyLx200Result /


  private confirmPrivacyRevocation(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('privacy_revoke'),
      message: I18n.t('privacy_revoke_message'),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: I18n.t('privacy_revoke_confirm'),
        fontColor: this.hostSlots().errorText,
        action: () => { this.revokePrivacyConsent() }
      }
    })
  }

  private revokePrivacyConsent(): void {
    try {
      this.hapticFeedback?.suspend()
      this.gyroCtl().stopGyroscope(false)
      if (this.arControllerImpl !== null) {
        void this.arControllerImpl.disableArCamera(false)
      }
      void CloudPushSubscriptionService.getInstance().unsubscribeIfRegistered()
      privacyManager.disableService()
      AppStorage.setOrCreate('stellariumPrivacyHostReady', false)
      this.privacyNativeStartupAllowed = false
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      void context.terminateSelf().catch((err: Error) => {
        hilog.error(0x0000, 'StellariumArkUI', 'Failed to terminate after privacy revocation: %{public}s', JSON.stringify(err))
      })
    } catch (err) {
      hilog.error(0x0000, 'StellariumArkUI', 'Failed to revoke privacy consent: %{public}s', JSON.stringify(err))
      this.flashHint(I18n.t('privacy_revoke_failed'))
    }
  }

// ===== 桥包装 =====

  // 选本地 TLE/CSV → 拷进 filesDir/stellarium_tle → 交给卫星模块导入。
  private pickTleDocumentAndImport(): void {
    if (this.privacyNativeStartupAllowed === false) return
    this.hostMediaPort.pickDocumentToDir('stellarium_tle', ['TLE 文件|.tle', '文本|.txt', 'CSV|.csv'], 'imported.tle')
      .then((result: MediaImportResult) => {
        if (result.cancelled === true || result.path.length === 0) return
        this.satelliteCtl().importSatelliteTleFile(result.path)
      })
      .catch(() => { this.satelliteStore.satSourceStatus = I18n.t('sat_tle_import_failed') })
  }

  private callNative(name: string, payload: string = ''): StellariumBridgeResponse {
    const r = BridgeClient.request(name, payload)
    // 录制：仅在录制开启、非回放、且命令可录制时记录，并对短时重试用去重窗口避免重复。
    if (r.ok === true) { this.recordingCtl().recordAcceptedCommand(name, payload) }
    return r
  }

  // Fire-and-forget: 调用 C++ 桥但不解析返回的 JSON，减少拖动时的 GC 压力。
  // 用于 dragView / zoomBy / panBy 等不需要返回值的连续命令。
  private callNativeFire(name: string, payload: string = ''): void {
    const raw = BridgeClient.send(name, payload)
    if (raw.length === 0) { return }
    if (this.tools.recording && !this.tools.recordingPaused && !this.scriptStore.replaying && isRecordable(name)) {
      let accepted = false
      try {
        accepted = (JSON.parse(raw) as StellariumBridgeResponse).ok === true
      } catch (err) {
        accepted = false
      }
      if (accepted) { this.recordingCtl().recordAcceptedCommand(name, payload) }
    }
  }

  // Retry a native command until the Stellarium core is initialized.
  // At startup the ArkUI thread may call the bridge before Qt has finished
  // bootstrapping; those calls return ok:false and are retried on a short
  // backoff instead of crashing the process.
  private callNativeWhenReady(name: string, payload: string = '', onOk?: (r: StellariumBridgeResponse) => void, attempt: number = 0, intervalMs: number = 200, maxAttempts: number = 60, onFailure?: (r: StellariumBridgeResponse) => void): void {
    BridgeClient.requestWhenReady(name, payload, (r: StellariumBridgeResponse) => {
      // 录制：仅在录制开启、非回放、且命令可录制时记录，并对短时重试用去重窗口避免重复。
      this.recordingCtl().recordAcceptedCommand(name, payload)
      if (onOk) onOk(r)
    }, attempt, intervalMs, maxAttempts, onFailure)
  }

  // Interactive commands (tap-select, search, get-info, move-to) run on the
  // OHOS render pump one frame later and are delivered via a consume-on-read
  // store on the C++ side, so the first call returns {pending}. Delegate to
  // BridgeClient.requestInteractive (16ms fast frame-cadence phase, then 40ms)
  // so a single tap/search resolves on the very next frame without blocking.
  private callInteractive(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void): void {
    BridgeClient.requestInteractive(name, payload, (r: StellariumBridgeResponse) => {
      this.recordingCtl().recordAcceptedCommand(name, payload)
      onOk(r)
    }, onFailure)
  }

  private callLongRunningInteractive(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts: number = 240, isCancelled?: () => boolean): void {
    let attempt = 0
    const poll = (): void => {
      // A superseded request must stop re-issuing its payload. The engine keeps a
      // single long-running job, so a stale loop used to cancel the newest job on
      // every tick and neither side ever produced a result.
      if (isCancelled !== undefined && isCancelled()) { return }
      const response = this.callNative(name, payload)
      if (response.ok === true) {
        onOk(response)
        return
      }
      if (response.pending === true && attempt < maxAttempts) {
        if (onProgress) onProgress(response)
        ++attempt
        setTimeout(poll, 100)
        return
      }
      // A panel can be opened by CLI during the short window between ArkUI
      // creation and Qt bridge readiness. Treat only these startup errors as
      // transient; real calculation errors still reach the failure state.
      const transientStartupError = response.error === 'bridge not available' ||
        response.error === 'bridge parse failed' || response.error === 'command timeout'
      if (transientStartupError && attempt < maxAttempts) {
        if (onProgress) onProgress(response)
        ++attempt
        setTimeout(poll, 100)
        return
      }
      if (onFailure) onFailure(response)
    }
    poll()
  }

// ===== 控制器访问器 =====

  // / 宿主桥端口的惰性单例。首次调用构造 HostCommandPort 并缓存，
  // 之后 aboutToAppear 里的各 store 与 UI 回调共用同一实例（行为与原先的局部 const 一致）。
  private commandPort(): CommandPort {
    if (this.hostCommandPort === null) {
      this.hostCommandPort = new HostCommandPort(
        (name: string, payload: string) => this.callNative(name, payload),
        (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number) => {
          this.callNativeWhenReady(name, payload, onOk, attempt ?? 0, intervalMs ?? 200, maxAttempts ?? 60, onFailure)
        },
        (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void) => {
          this.callInteractive(name, payload, onOk, onFailure)
        },
        (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean) => {
          this.callLongRunningInteractive(name, payload, onOk, onFailure, onProgress, maxAttempts, isCancelled)
        },
        (name: string, payload: string) => { this.callNativeFire(name, payload) }
      )
    }
    return this.hostCommandPort
  }

  // / 启动桥服务的惰性单例。持有各域 store 实例与宿主生命周期 hooks，
  // 在首次调用（aboutToAppear 末尾或 onAreaChange）时构造。
  private startupBridge(): StartupBridge {
    if (this.startupBridgeImpl === null) {
      this.startupBridgeImpl = new StartupBridge(
        this.commandPort(),
        {
          flashHint: (text: ResourceStr): void => this.flashHint(text),
          dismissSplash: (): void => this.dismissSplash(),
          setLanguage: (language: string): void => this.setLanguage(language),
          syncViewCoordinateTimer: (): void => this.viewCoordinateCtl().syncViewCoordinateTimer(),
          syncDockClockTimer: (): void => this.syncDockClockTimer(),
          setCurrentProjection: (value: string): void => { this.currentProjection = value },
          bridgeSyncStarted: (): boolean => this.bridgeSyncStarted,
          setBridgeSyncStarted: (value: boolean): void => { this.bridgeSyncStarted = value },
          selftestEnabled: (): boolean => this.SELFTEST,
          runSelftest: (): void => this.selfTestCtl().selfTestAllActions(),
          restoreObserverLocation: (): void => { this.locationCtl().restoreObserverLocation() },
          setScriptMetadata: (raw: Object | undefined): void => { this.scriptPlaybackCtl().setScriptMetadata(raw) },
          reloadConfigurationSettings: (): void => { this.settingsCtl().loadConfigurationSettings() },
          // 引擎启动确认后由 StartupBridge 调用；立即读引擎状态，不排队、不延时。
          refreshRuntimeState: (): void => { this.engineReady = true; this.arCtl().restoreInterruptedArSkyStateIfNeeded(); this.schedulePendingDefaultLayerPreset(); this.refreshStateNow(); this.callInteractive('setTouchPickRadius', this.viewSettingsStore.touchPickRadiusVp.toString(), () => {}); this.syncStarBrightnessFromEngine(); this.consumeCardRoute(); this.consumeSharedLocation(); this.consumeObservingShareUri(); void this.notificationCtl().refreshSubscriptions(); this.scheduleCardSnapshotSync(4500); setTimeout(() => { this.ensureCalendarPreviewLoaded(); this.syncRemoteCalendarFeed(false) }, 4200) },
          // Startbridge 的「引擎就绪」以 StelApp::isInitialized() 为准：
          // 出帧就绪可能早于 init 完成，提前投放查询会在 init 期间堆积重试链。
          enginePresentationReady: (): boolean => isEngineReady()
        },
        this.skyCultureViewStore, this.pluginStore, this.nightModeStore, this.telescopeStore,
        this.gyroStore, this.languageStore, this.audioStore, this.viewSettingsStore,
        this.overlayStore, this.astroStore, this.layerViewStore, this.scriptStore,
        this.layerStore
      )
    }
    return this.startupBridgeImpl
  }

  // 传感器/陀螺仪控制器惰性构造。端口/桥/store 与宿主 hooks 在此注入，
  // 控制器不 import NAPI/UI。watchLastSend 属 保留字段，经 hooks 读写。
  private gyroCtl(): SensorController {
    if (this.sensorControllerImpl === null) {
      const hooks: SensorHostHooks = {
        canUseSensors: (): boolean => this.privacyNativeStartupAllowed && this.applicationInForeground && hasCurrentPrivacyConsent(),
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        displayRotation: (): number => {
          try {
            return Number(display.getDefaultDisplaySync().rotation)
          } catch (error) {
            hilog.warn(0x0000, 'StellariumArkUI', '[gyro-probe] displayRotation unavailable')
            return -1
          }
        },
        objectSelected: (): boolean => this.objectDetailStore.selectedStatus === 'Selected',
        guideLayout: (): GyroGuideLayout => {
          const layout: GyroGuideLayout = {
            isExpandedLayout: this.isExpandedLayout,
            panelVisible: this.panelVisible,
            panelOffsetX: this.panelOffsetX,
            panelWidth: this.panelWidth,
            edgeMargin: this.EDGE_MARGIN,
            skyWidth: this.skyWidth,
            skyHeight: this.skyHeight,
            isFoldHoverLayout: this.isFoldHoverLayout,
            fovSliderValue: this.fovSliderValue
          }
          return layout
        },
        guideProjection: (): GyroGuideProjection | undefined => {
          const projection = this.callNative('getGyroGuidePosition') as GyroGuideProjection
          return projection
        },
        watchLastSend: (): number => this.watchLastSend,
        setWatchLastSend: (value: number): void => { this.watchLastSend = value }
      }
      this.sensorControllerImpl = new SensorController(
        this.gyroStore, this.hostSensorPort, this.commandPort(), this.sessionToolStore, hooks
      )
    }
    return this.sensorControllerImpl
  }

  // 通知/后台提醒控制器惰性构造。状态已在 NotificationStore（只搬行为）；
  // UI 提示、UIAbility 上下文、年历节气快照与加载触发经 hooks 回注。
  private notificationCtl(): NotificationController {
    if (this.notificationControllerImpl === null) {
      const request = (command: string, payload: string): Promise<SubscriptionNativeResponse> => {
        return new Promise((resolve, reject) => {
          if (!this.engineReady || !this.applicationInForeground || !hasCurrentPrivacyConsent()) {
            reject(new Error('foreground engine required'))
            return
          }
          const receive = (response: StellariumBridgeResponse): void => {
            try { resolve(decodeSubscriptionNativeResponse(JSON.stringify(response))) }
            catch (error) { reject(new Error('invalid native subscription response')) }
          }
          this.commandPort().requestLongRunning(command, payload, receive, receive, undefined, 240)
        })
      }
      const loader = new AstronomySubscriptionFeedLoader({
        request: request,
        observer: async (): Promise<SubscriptionObserver | undefined> => {
          const response = await request('getObserverInfo', '')
          const latitude = response.latitude
          const longitude = response.longitude
          const altitude = response.altitude
          if (response.ok !== true || response.planet !== 'Earth' || typeof latitude !== 'number' || typeof longitude !== 'number' ||
            typeof altitude !== 'number' || !Number.isFinite(latitude) || !Number.isFinite(longitude) || !Number.isFinite(altitude)) return undefined
          return {
            key: `${latitude.toFixed(5)}:${longitude.toFixed(5)}:${altitude.toFixed(0)}`,
            latitude: latitude,
            longitude: longitude,
            regionId: this.calendarStore.regionId
          }
        },
        remoteEntries: (): RemoteCalendarEntry[] => {
          const dir = this.stellariumFilesDir()
          if (dir.length > 0) RemoteCalendarFeedService.getInstance().initDir(dir)
          return RemoteCalendarFeedService.getInstance().getEntries()
        },
        starlinkTrainPasses: async (fromMs: number): Promise<SubscriptionStarlinkTrainPass[]> => {
          const resp = await request('getStarlinkTrainPasses', JSON.stringify({
            hours: 48,
            minElevation: 20,
            startJD: fromMs / 86400000 + 2440587.5
          }))
          if (resp.ok === true && Array.isArray(resp.starlinkTrainPasses)) {
            return resp.starlinkTrainPasses
          }
          return []
        }
      })
      let lastSyncedWidgetRemindersJson = ''
      const hooks: NotificationHostHooks = {
        loadSubscriptionEvents: (category, from, until) => loader.load(category, from, until),
        canInteract: (): boolean => this.applicationInForeground && hasCurrentPrivacyConsent(),
        openCalendar: (): void => this.openSubPanel('calendar'),
        readWidgetRemindedEntries: (): SyncedWidgetReminderEntry[] => {
          try {
            const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
            return readRemindedEntries(ctx)
          } catch (_) {
            return []
          }
        },
        syncWidgetReminders: (activeEntries: SyncedWidgetReminderEntry[]): void => {
          try {
            const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
            const mapped: WidgetRemindedEntry[] = activeEntries.map((e: SyncedWidgetReminderEntry): WidgetRemindedEntry => ({
              eventId: e.eventId,
              reminderId: e.reminderId,
              source: e.source
            }))
            const digest = JSON.stringify(mapped)
            if (digest === lastSyncedWidgetRemindersJson) return
            lastSyncedWidgetRemindersJson = digest
            syncWidgetRemindedEntries(ctx, mapped)
            void formProvider.getPublishedRunningFormInfos().then((forms) => {
              const now = Date.now()
              beginCardStoreBatch(ctx)
              try {
                for (let i = 0; i < forms.length; i++) {
                  if (forms[i].bundleName !== 'com.joinother.skyinstrument') continue
                  const fname = forms[i].formName
                  if (fname.length > 0 && fname !== 'satellite_pass_card' && fname !== 'astronomy_calendar_card' && fname !== 'celestial_events_card') {
                    continue
                  }
                  const data = resolveCardDataForForm(ctx, forms[i].formId, now)
                  void formProvider.updateForm(forms[i].formId, formBindingData.createFormBindingData(data)).catch(() => {})
                }
              } finally {
                endCardStoreBatch()
              }
            }).catch(() => {})
          } catch (_) {}
        },
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        hostContext: (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext,
        almanacSolarTerms: (): SeasonEvent[] => this.astroStore.almanacSolarTerms,
        loadAlmanac: (): void => { this.astroCalcCtl().loadAlmanac() },
        moonPhases: (): MoonPhaseItem[] => this.astroStore.moonPhaseData,
        loadMoonPhases: (): void => { this.astroCalcCtl().loadMoonPhases() },
        meteorShowers: (): MeteorShowerItem[] => this.meteorStore.msShowerList,
        loadMeteorShowers: (): void => { this.meteorStore.loadMeteorShowers() },
        observerLatitude: (): number => this.observerLatitude,
        observerLongitude: (): number => this.observerLonLive,
        bortleScale: (): number => this.layerViewStore.bortleScale,
        language: (): string => I18n.getLanguage(),
        syncCloudPush: (payload: CloudPushSyncPayload): Promise<CloudPushSyncOutcome> => {
          return CloudPushSubscriptionService.getInstance().sync(payload)
        }
      }
      this.notificationControllerImpl = new NotificationController(this.notificationStore, hooks)
    }
    return this.notificationControllerImpl
  }

  private haptics(): HapticFeedback {
    if (this.hapticFeedback === undefined) {
      this.hapticFeedback = createHapticFeedback(this.getUIContext().getHostContext() as common.UIAbilityContext)
      this.hapticFeedback.setForeground(this.applicationInForeground)
    }
    return this.hapticFeedback
  }

  private refreshHapticState(): void {
    const state = this.haptics().status()
    this.hapticEnabled = state.enabled
    this.hapticAvailable = state.available
    this.hapticFailed = state.lastFailure.startsWith('vibration-')
    this.hapticBusy = state.saving || state.probing
    this.hapticErrorCode = state.lastErrorCode
    this.hapticSystemFeedback = state.systemFeedback === undefined ? -1 : (state.systemFeedback ? 1 : 0)
    this.hapticIntensity = state.intensity
  }

  private async changeHapticEnabled(enabled: boolean): Promise<boolean> {
    hilog.info(0x0000, 'StellariumArkUI', '[haptic] change requested enabled=%{public}s', enabled ? 'true' : 'false')
    this.hapticBusy = true
    const pending = this.haptics().setEnabled(enabled)
    // setEnabled reflects the app-local state before its first await; publish it
    // now so the controlled Toggle prop is already in sync with the tap.
    this.refreshHapticState()
    const success = await pending
    this.refreshHapticState()
    hilog.info(0x0000, 'StellariumArkUI', '[haptic] change result enabled=%{public}s success=%{public}s',
      this.hapticEnabled ? 'true' : 'false', success ? 'true' : 'false')
    if (!success) {
      this.flashHint('触觉反馈设置未保存，请重试')
      return false
    }
    if (enabled) {
      // 应用内开关只控制本应用。OpenHarmony 另有一个系统级“系统触感反馈”
      // 总开关；它为关闭时，平台会丢弃所有 usage=touch 的请求。这里只提示，
      // 不自动跳转：用弹窗让用户决定是否前往系统设置。
      const systemFeedback = await this.haptics().refreshSystemFeedback()
      this.refreshHapticState()
      if (systemFeedback === false) {
        this.showSystemHapticDialog()
      }
    }
    return success
  }

  // “试一下”失败：弹窗提示，并提供前往系统设置的按钮；比一闪而过的
  // log 条更不容易漏看。14600101 使用系统触感反馈的专门文案。
  private previewHaptic(): void {
    void this.haptics().confirmation().then((played: boolean) => {
      const state = this.haptics().status()
      this.refreshHapticState()
      if (played || state.lastOutcome !== 'failed') return
      if (state.lastErrorCode === 14600101) this.showSystemHapticDialog()
      else this.showHapticFailureDialog()
    })
  }

  private showSystemHapticDialog(): void {
    const zh = I18n.getLanguage().startsWith('zh')
    this.getUIContext().showAlertDialog({
      title: zh ? '系统触感反馈未开启' : 'System touch feedback is off',
      message: zh
        ? '应用内触觉反馈已开启，但系统“系统触感反馈”开关关闭，平台会丢弃应用的振动请求。请前往系统设置开启后重试。'
        : 'The app haptic switch is on, but the system touch feedback switch is off, so the platform discards vibration requests. Enable it in system settings and retry.',
      primaryButton: {
        value: zh ? '取消' : 'Cancel',
        action: () => {}
      },
      secondaryButton: {
        value: zh ? '去开启' : 'Open settings',
        action: () => { this.openSystemHapticSettings() }
      }
    })
  }

  private showHapticFailureDialog(): void {
    const zh = I18n.getLanguage().startsWith('zh')
    this.getUIContext().showAlertDialog({
      title: zh ? '未能播放触觉反馈' : 'Haptic feedback could not play',
      message: zh
        ? '请检查系统触感设置、静音/振动模式或设备支持情况。也可以在系统设置中确认“系统触感反馈”已开启。'
        : 'Check system haptics, silent/vibration mode or device support. You can also confirm that system touch feedback is enabled in settings.',
      primaryButton: {
        value: zh ? '知道了' : 'OK',
        action: () => {}
      },
      secondaryButton: {
        value: zh ? '打开系统设置' : 'Open settings',
        action: () => { this.openSystemHapticSettings() }
      }
    })
  }

  // 打开系统“声音和振动”页（含“系统触感反馈”开关）。该页面 URI 与
  // 华为设置应用对应；非华为/不支持时回退为手动路径提示。
  private openSystemHapticSettings(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const want: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'volume_settings'
    }
    context.startAbility(want).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[haptic] opened system touch feedback settings')
    }).catch((): void => {
      this.flashHint('未能打开系统设置，请手动前往：设置 → 声音和振动 → 系统触感反馈')
    })
  }

  private async changeHapticIntensity(value: number, commit: boolean): Promise<void> {
    const pending = this.haptics().setIntensity(value, commit)
    // The in-memory value is authoritative during a drag; publish it before
    // the optional preferences flush so the Slider and preview stay in sync.
    this.refreshHapticState()
    if (!commit) return
    const success = await pending
    this.refreshHapticState()
    if (!success) this.flashHint('震动力度设置未保存，请重试')
  }

  // 通知订阅开关需要等待 reconcile 的最终结果：代理提醒权益缺失、系统通知
  // 未开启或订阅数据不可用时，控制器会回滚开关。这里把真实原因提示出来，
  // 避免开关看起来“自己弹回去”。
  private async changeSubscriptionFromUi(category: string, enabled: boolean): Promise<void> {
    hilog.info(0x0000, 'StellariumArkUI', '[subscription] change requested category=%{public}s enabled=%{public}s',
      category, enabled ? 'true' : 'false')
    const outcome = await this.notificationCtl().changeSubscription(
      category === 'satellite' ? 'satellite' : 'astronomy', enabled)
    if (!outcome.ok && outcome.error !== undefined && outcome.error.length > 0) {
      this.flashHint(outcome.error)
    }
  }

  private syncRemoteCalendarFeed(force: boolean): void {
    const dir = this.stellariumFilesDir()
    const svc = RemoteCalendarFeedService.getInstance()
    if (dir.length > 0) {
      svc.initDir(dir)
      this.minorBodiesStore.initDir(dir)
      StationCrewService.getInstance().initDir(dir)
    }
    if (this.remoteCalendarFeedStatus.length === 0) {
      this.remoteCalendarFeedStatus = svc.summaryText(this.i18nLang)
    }
    const onlineAllowed = !OFFLINE_APPGALLERY_BUILD && this.privacyNativeStartupAllowed &&
      this.applicationInForeground && hasCurrentPrivacyConsent()
    if (!force && !onlineAllowed) return
    if (force) {
      this.remoteCalendarFeedSyncing = true
    }
    void svc.syncIfDue(onlineAllowed, force).then((res) => {
      this.remoteCalendarFeedSyncing = false
      const isZh = this.i18nLang.toLowerCase().startsWith('zh')
      const statusText = isZh ? res.statusZh : res.statusEn
      if (statusText.length > 0) {
        this.remoteCalendarFeedStatus = statusText
      }
      if (force) {
        this.flashHint(statusText)
      }
      if (res.changed) {
        if (this.calendarController !== undefined) {
          this.calendarController.refreshRemoteOverlay()
        }
        if (this.scheduleCardSnapshotSync !== undefined) {
          this.scheduleCardSnapshotSync(300)
        }
        if (this.engineReady && this.notificationControllerImpl !== null) {
          void this.notificationControllerImpl.refreshSubscriptions()
        }
      }
      if (this.engineReady && onlineAllowed) {
        const hasCometAlert = res.changed && svc.getEntries().some((e: RemoteCalendarEntry) => e.kind === 'comet-alert')
        void this.minorBodiesStore.syncCometsIfDue(onlineAllowed, hasCometAlert)
        void StationCrewService.getInstance().syncIfNeeded(false).then((changed: boolean) => {
          if (changed) {
            this.objectDetailStore.stationCrewRevision += 1
          }
        })
      }
    }).catch(() => {
      this.remoteCalendarFeedSyncing = false
    })
  }

  private calendarCtl(): AstronomyCalendarController {
    const dir = this.stellariumFilesDir()
    if (dir.length > 0) {
      AstronomyCalendarCache.getInstance().initDir(dir)
      RemoteCalendarFeedService.getInstance().initDir(dir)
      if (this.remoteCalendarFeedStatus.length === 0) {
        this.remoteCalendarFeedStatus = RemoteCalendarFeedService.getInstance().summaryText(this.i18nLang)
      }
    }
    if (this.calendarController === undefined) {
      const hooks: AstronomyCalendarHostHooks = {
        viewSky: (event: AstronomyCalendarEvent): void => {
          this.setPanel('', true, true)
          const isSat = event.kind === 'satellite-pass'
          const isMeteor = event.kind === 'meteor-peak'
          const isSolarSystemKind = event.kind === 'moon-phase'
            || event.kind === 'solar-term'
            || event.kind === 'planetary-event'
            || event.kind === 'solar-eclipse'
            || event.kind === 'lunar-eclipse'
            || event.kind === 'companion-phase'
            || event.kind === 'companion-eclipse'
            || event.kind === 'planetary-season'
          const satId = event.satCatalogId?.trim() ?? ''
          const showerCode = event.showerCode?.trim() ?? ''
          const rawTarget = event.target?.trim() ?? ''
          let searchArg = rawTarget
          let cardinalAltAz = ''
          if (rawTarget === 'North') {
            searchArg = ''
            cardinalAltAz = '180|18|0.8'
          } else if (rawTarget === 'East') {
            searchArg = ''
            cardinalAltAz = '90|18|0.8'
          } else if (rawTarget === 'South') {
            searchArg = ''
            cardinalAltAz = '0|18|0.8'
          } else if (rawTarget === 'West') {
            searchArg = ''
            cardinalAltAz = '270|18|0.8'
          } else if (isSat && satId.length > 0) {
            searchArg = `object|Satellite|${satId}`
          } else if (isMeteor && showerCode.length > 0) {
            searchArg = `object|MeteorShower|${showerCode}`
          } else if (isSolarSystemKind && rawTarget.length > 0) {
            searchArg = `object|Planet|${rawTarget}`
          }
          if (isSat) {
            this.clearMeteorShowcase()
            this.satelliteCtl().setSatelliteFlag('hints', true)
            if (!this.satelliteStore.satOrbitLines) {
              this.satelliteCtl().setSatelliteFlag('orbitLines', true)
            }
          } else if (isMeteor) {
            this.activateMeteorShowcase(showerCode, event.title)
          } else if (event.kind === 'aurora-alert' && !this.layerStore.auroraEnabled) {
            this.clearMeteorShowcase()
            this.layerStore.auroraEnabled = true
            this.commandPort().fire('setSkyDisplaySetting', 'auroraEnabled|1')
          } else {
            this.clearMeteorShowcase()
          }
          const runJump = (): void => {
            const nowMs = Date.now()
            const eventAtMs = Number.isFinite(event.at) && event.at > 0
              ? event.at
              : (Number.isFinite(event.jd) && event.jd > 0 ? (event.jd - 2440587.5) * 86400000 : NaN)
            const satInLiveWindow = isSat &&
              this.isSatellitePassInLiveWindow(nowMs, eventAtMs, event.satStartAt, event.satEndAt)
            const nearLiveNow = satInLiveWindow ||
              (Number.isFinite(eventAtMs) && Math.abs(eventAtMs - nowMs) < 5 * 60 * 1000)
            const shouldShiftTime = !nearLiveNow && Number.isFinite(event.jd) && event.jd > 0
            const focusAfterJump = (): void => {
              if (searchArg.length > 0) {
                this.callInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
                  this.applySelectedObject(response, false, '', true)
                  if (!this.gyroStore.gyroscopeEnabled && response.found !== false) {
                    this.callInteractive('moveToSelected', '', () => {
                      if (isMeteor) {
                        this.callInteractive('setFOV', '74', () => {
                          this.refreshState()
                        })
                        return
                      }
                      if (satInLiveWindow && response.aboveHorizon === false && this.flashHint !== undefined) {
                        this.flashHint(this.satelliteLiveRisingHint(nowMs, event.satStartAt, eventAtMs))
                      }
                      this.refreshState()
                    })
                  } else {
                    this.refreshState()
                  }
                })
              } else if (cardinalAltAz.length > 0 && !this.gyroStore.gyroscopeEnabled) {
                this.callNativeFire('moveToAltAz', cardinalAltAz)
                this.refreshState()
              } else {
                this.refreshState()
              }
            }
            if (shouldShiftTime) {
              // 直接切换至未来/历史事件时刻（不做耗时数秒的时间旋转过渡），随后选中并居中锁定目标星体。
              this.callInteractive('setJD', event.jd.toString(), () => {
                this.refreshDockClock()
                this.syncSimulatedDateLabel(event.jd)
                focusAfterJump()
              })
              if (Number.isFinite(event.at) && event.at > 0) {
                this.showLandingBanner(event.title, 'calendar', event.target, true, event.id, new Date(event.at).toISOString())
              }
            } else {
              // 处于实时观测窗口（卫星即将/正在过境，或普通天象 ±5 分钟内）：保持实时星空，不跳时间也不弹「时间已更改」。
              this.dismissLandingBanner()
              if (this.landingBannerHasTimeShift) {
                this.landingBannerHasTimeShift = false
                this.callInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
                  this.timeCtl().resetRateToRealTime()
                  this.refreshDockClock()
                  focusAfterJump()
                })
              } else {
                focusAfterJump()
              }
              if (satInLiveWindow) {
                this.handleSatelliteLandingLiveView(event.id, satId, eventAtMs, 'calendar')
              }
            }
          }
          const targetPlanet = event.observerPlanet?.trim() ?? ''
          const currentPlanet = this.sessionToolStore.observerPlanet?.trim() || 'Earth'
          if (targetPlanet.length > 0 && targetPlanet.toLowerCase() !== currentPlanet.toLowerCase()) {
            this.callInteractive('setObserverPlanet', targetPlanet, () => {
              this.sessionToolStore.observerPlanet = targetPlanet
              runJump()
            })
          } else {
            runJump()
          }
        },
        remind: (event: AstronomyCalendarEvent): Promise<AstronomyCalendarReminderResult> => this.notificationCtl().toggleEventReminder(event),
        feedChanged: (events: AstronomyCalendarEvent[]): void => {
          if (this.pendingCalendarEvent.length > 0 && this.calendarStore.loaded && !this.calendarStore.loading) {
            const pending = JSON.parse(this.pendingCalendarEvent) as Record<string, Object>
            const pendingId = typeof pending['eventId'] === 'string' ? String(pending['eventId']).trim() : ''
            const pendingAt = typeof pending['eventAt'] === 'number' ? Number(pending['eventAt']) : NaN
            const pendingSource = typeof pending['landingSource'] === 'string' ? String(pending['landingSource']) : ''
            const pendingKind = typeof pending['kind'] === 'string' ? String(pending['kind']).trim() : ''
            const pendingTarget = typeof pending['target'] === 'string' ? String(pending['target']).trim().toLowerCase() : ''
            let found = events.find((event: AstronomyCalendarEvent) => event.id === pendingId &&
              Number.isFinite(pendingAt) && Math.abs(event.at - pendingAt) <= 1000)
            // 云端推送（火箭发射窗口微调 / 流星雨极大近似整点 / 动态彗星）允许放宽时间戳并按类型+目标匹配
            if (found === undefined && pendingSource === 'push') {
              if (pendingId.length > 0) {
                found = events.find((event: AstronomyCalendarEvent) => event.id === pendingId)
              }
              if (found === undefined && pendingKind === 'meteor-peak') {
                found = events.find((event: AstronomyCalendarEvent) => event.kind === 'meteor-peak' && (
                  (pendingTarget.length > 0 && (event.target.toLowerCase().includes(pendingTarget) || event.id.toLowerCase().includes(pendingTarget))) ||
                  (Number.isFinite(pendingAt) && Math.abs(event.at - pendingAt) <= 7 * 86400000)
                ))
              }
              if (found === undefined && (pendingKind === 'spaceflight' || pendingKind === 'rocket-launch') && Number.isFinite(pendingAt)) {
                found = events.find((event: AstronomyCalendarEvent) => event.kind === 'rocket-launch' &&
                  Math.abs(event.at - pendingAt) <= 24 * 3600000)
              }
            }
            if (found !== undefined) {
              this.calendarStore.selectedDay = 0
              this.calendarStore.selectedEventId = found.id
              this.pendingCalendarEvent = ''
            } else if (pendingSource === 'push' && pending['waitingRemote'] === true) {
              // 首次本地月历回包时云端 feed.json 可能还在异步拉取：留待远端同步回包再匹配一次，不急着报错
              pending['waitingRemote'] = false
              this.pendingCalendarEvent = JSON.stringify(pending)
            } else {
              this.calendarStore.selectedDay = 0
              this.calendarStore.selectedEventId = ''
              if (pendingSource !== 'push') {
                this.calendarStore.actionMessage = I18n.getLanguage().startsWith('zh')
                  ? '未找到通知对应的天象事件，请查看事件列表。' : 'The event from this notification was not found. Please check the event list.'
              }
              this.pendingCalendarEvent = ''
            }
          }
          // 搜索页「日历 ›」横滑条至少展示 4 场未来天象：若月末余量不足，自动补载下月一次。
          if (this.panelVisible && this.activePanel === 'search' && this.calendarStore.loaded &&
            !this.calendarStore.loading && !this.calendarStore.loadingMore &&
            this.calendarStore.throughYear === this.calendarStore.year &&
            this.calendarStore.throughMonth === this.calendarStore.month) {
            const upcomingCount = events.filter((ev: AstronomyCalendarEvent) =>
              ev.kind !== 'satellite-pass' && ev.at >= Date.now() - 3600000).length
            if (upcomingCount < 4) {
              this.calendarCtl().loadMore()
            }
          }
          if (this.refreshUpcomingSatellitePassPrompt !== undefined) {
            this.refreshUpcomingSatellitePassPrompt(events)
          }
        },
        observerContext: (): CalendarObserverContext => ({
          latitude: this.observerLatitude,
          longitude: this.locationPickerStore.locationPickerLongitude,
          bortleScale: this.layerViewStore.bortleScale,
          observerPlanet: this.sessionToolStore.observerPlanet
        }),
        onFilterChanged: (): void => {
          this.saveAppSettings()
        },
        remoteEntries: (): RemoteCalendarEntry[] => RemoteCalendarFeedService.getInstance().getEntries()
      }
      this.calendarController = new AstronomyCalendarController(this.commandPort(), this.calendarStore, hooks)
      this.calendarController.setLanguage(I18n.getLanguage())
    }
    return this.calendarController
  }

  private isFeatureCliCommand(name: string): boolean {
    return ['getHapticState', 'setHapticEnabled', 'playHapticFeedback', 'getCalendarState',
      'setCalendarMonth', 'selectCalendarDay', 'selectCalendarEvent', 'remindCalendarEvent', 'viewCalendarEvent',
      'getNotificationSubscriptionState', 'setNotificationSubscription', 'setNotificationQuietHours', 'loadMoreCalendarEvents', 'closeCalendarEvent'].includes(name)
  }

  private async executeFeatureCli(name: string, payload: string, requestId: string): Promise<void> {
    const result: Record<string, Object> = {}
    result['ok'] = true
    result['requestId'] = requestId
    try {
      if (!this.applicationInForeground || !hasCurrentPrivacyConsent()) throw new Error('privacy consent and foreground are required')
      if (name === 'getNotificationSubscriptionState' || name === 'setNotificationSubscription' || name === 'setNotificationQuietHours') {
        await this.notificationCtl().loadPreferences()
        if (name === 'setNotificationSubscription') {
          const parts = payload.split('|')
          if (parts.length !== 2 || !['astronomy', 'satellite'].includes(parts[0]) || !['on', 'off'].includes(parts[1])) throw new Error('expected astronomy|on/off or satellite|on/off')
          const outcome = await this.notificationCtl().changeSubscription(parts[0] === 'astronomy' ? 'astronomy' : 'satellite', parts[1] === 'on')
          result['ok'] = outcome.ok
          if (outcome.reason !== undefined) result['reason'] = outcome.reason
          if (outcome.error !== undefined) result['error'] = outcome.error
        } else if (name === 'setNotificationQuietHours') {
          const hours: AstronomyQuietHours = JSON.parse(payload) as AstronomyQuietHours
          const outcome = await this.notificationCtl().setQuietHours(hours)
          result['ok'] = outcome.ok
          if (outcome.reason !== undefined) result['reason'] = outcome.reason
          if (outcome.error !== undefined) result['error'] = outcome.error
        }
        result['state'] = this.notificationStore
      } else if (name.includes('Haptic')) {
        const feedback = this.haptics()
        await feedback.initialize()
        if (name === 'setHapticEnabled') {
          if (!['true', 'false', '1', '0', 'on', 'off'].includes(payload)) throw new Error('expected on or off')
          result['ok'] = await this.changeHapticEnabled(['true', '1', 'on'].includes(payload))
        } else if (name === 'playHapticFeedback') {
          if (!['selection', 'menu', 'confirmation', 'error'].includes(payload)) throw new Error('unknown feedback kind')
          result['played'] = payload === 'selection' ? await feedback.selection(requestId)
            : payload === 'menu' ? await feedback.menu()
            : payload === 'error' ? await feedback.error() : await feedback.confirmation()
        }
        this.refreshHapticState()
        result['state'] = feedback.status()
      } else {
        const calendar = this.calendarCtl()
        if (name === 'setCalendarMonth') {
          if (!/^\d{4}-\d{2}$/.test(payload)) throw new Error('expected YYYY-MM')
          const syncedPlanet = await new Promise<string>((resolve) => {
            this.callInteractive('getObserverInfo', '', (info: StellariumBridgeResponse) => {
              const p = typeof info.planet === 'string' && info.planet.trim().length > 0 ? info.planet.trim() : ''
              resolve(p)
            })
          })
          if (syncedPlanet.length > 0) this.sessionToolStore.observerPlanet = syncedPlanet
          calendar.loadMonth(Number(payload.substring(0, 4)), Number(payload.substring(5)))
        } else if (name === 'loadMoreCalendarEvents') {
          calendar.loadMore()
        } else if (name === 'closeCalendarEvent') {
          calendar.showMonthEvents()
        } else if (name === 'selectCalendarDay') {
          const day = Number(payload)
          if (!Number.isInteger(day) || day < 1 || !this.calendarStore.days.some((cell) => cell.day === day)) throw new Error('invalid day')
          calendar.selectDay(day)
        } else if (name !== 'getCalendarState') {
          if (!this.calendarStore.events.some((event) => event.id === payload)) throw new Error('unknown calendar event')
          calendar.selectEvent(payload)
          if (name === 'remindCalendarEvent') {
            const reminder = await calendar.remind(payload)
            result['ok'] = reminder.ok
            result['reminder'] = reminder
            if (!reminder.ok) {
              result['error'] = reminder.error ?? reminder.message ?? 'Reminder could not be scheduled'
              if (reminder.reason !== undefined) result['reason'] = reminder.reason
              if (reminder.code !== undefined) result['code'] = reminder.code
            }
          }
          if (name === 'viewCalendarEvent') calendar.viewSky(payload)
        }
        result['state'] = this.calendarStore
      }
    } catch (error) {
      result['ok'] = false
      result['error'] = String(error)
    }
    if (name === 'setNotificationSubscription' || name === 'setNotificationQuietHours') result['state'] = this.notificationStore
    AppStorage.setOrCreate('stellariumFeatureCliResult', JSON.stringify(result))
  }

  // 巡天 / 多波段图层控制器惰性构造。状态已在 SurveyStore（只搬行为）；
  // 巡天开关回写 LayerStore、UI 提示经 hooks 回注。
  private surveyCtl(): SurveyController {
    if (this.surveyControllerImpl === null) {
      const hooks: SurveyHostHooks = {
        applySurveyFlags: (hipsEnabled: boolean, toastEnabled: boolean): void => {
          this.layerStore.hipsSurveys = hipsEnabled
          this.layerStore.toastSurvey = toastEnabled
        },
        flashHint: (text: ResourceStr): void => this.flashHint(text)
      }
      this.surveyControllerImpl = new SurveyController(this.surveyStore, this.commandPort(), hooks)
    }
    return this.surveyControllerImpl
  }

  // AR 实景观星与预研控制器惰性构造。状态已在 ARStore；相机启动/陀螺仪联动/星图恢复经 hooks 回注。
  private arCtl(): ARController {
    if (this.arControllerImpl === null) {
      const hooks: ARHostHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        canStartCamera: (): boolean => this.privacyNativeStartupAllowed && this.applicationInForeground && hasCurrentPrivacyConsent(),
        abilityContext: (): common.UIAbilityContext | undefined => {
          try {
            return this.getUIContext().getHostContext() as common.UIAbilityContext
          } catch (_err) {
            return undefined
          }
        },
        isGyroEnabled: (): boolean => this.gyroStore.gyroscopeEnabled,
        enableGyroForAr: (): void => { this.gyroCtl().toggleGyroscope(true) },
        setArLowLatencyGyro: (enabled: boolean): void => { this.gyroCtl().setArLowLatencyMode(enabled) },
        readSkyRestoreState: (): ArSkyRestoreSnapshot => ({
          atmosphere: this.layerStore.atmosphere,
          landscape: this.layerStore.ground,
          mistHorizon: this.layerStore.mistHorizon,
          fogEffect: this.layerStore.fogEffect,
          auroraEnabled: this.layerStore.auroraEnabled,
          projection: this.currentProjection,
          fovDeg: Number.isFinite(this.fovSliderValue) && this.fovSliderValue >= 5 ? this.fovSliderValue : 60
        }),
        applySkyRestoreState: (snap: ArSkyRestoreSnapshot): void => {
          this.layerStore.atmosphere = snap.atmosphere
          this.layerStore.ground = snap.landscape
          this.layerStore.mistHorizon = snap.mistHorizon
          this.layerStore.fogEffect = snap.fogEffect
          this.layerStore.auroraEnabled = snap.auroraEnabled
          if (snap.projection.length > 0) {
            this.currentProjection = snap.projection
          }
          this.fovSliderValue = snap.fovDeg
          this.currentFovText = snap.fovDeg.toFixed(1) + '°'
          this.refreshState()
        },
        onArCameraActiveChanged: (active: boolean): void => {
          if (active) {
            this.layerStore.atmosphere = false
            this.layerStore.ground = false
            this.layerStore.mistHorizon = false
            this.layerStore.fogEffect = false
            this.layerStore.auroraEnabled = false
            this.currentProjection = 'ProjectionPerspective'
            this.fovSliderValue = this.arStore.arCameraFovDeg
            this.currentFovText = this.arStore.arCameraFovDeg.toFixed(1) + '°'
          }
        }
      }
      this.arControllerImpl = new ARController(this.arStore, this.gyroStore, this.commandPort(), hooks)
    }
    return this.arControllerImpl
  }

  // 键盘快捷键控制器惰性构造。状态已在 KeyboardShortcutStore（只搬行为）。
  private keyboardShortcutCtl(): KeyboardShortcutController {
    if (this.keyboardShortcutControllerImpl === null) {
      const hooks: KeyboardShortcutHostHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text)
      }
      this.keyboardShortcutControllerImpl = new KeyboardShortcutController(this.keyboardShortcutStore, this.commandPort(), hooks)
    }
    return this.keyboardShortcutControllerImpl
  }

  // 时间平滑过渡控制器惰性构造。
  private timeTransitionCtl(): TimeTransitionController {
    if (this.timeTransitionControllerImpl === null) {
      const hooks: TimeTransitionHostHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        getSimulationTime: (onOk: (jd: number, timeRate: number) => void, onFailure: () => void): void => {
          this.commandPort().requestInteractive('getSimulationTime', '', (r: StellariumBridgeResponse) => {
            if (r.ok !== true) { onFailure(); return }
            onOk(Number(r.jd), Number(r.timeRate ?? 0))
          }, () => onFailure())
        },
        setTimeRate: (rate: number): void => { this.timeCtl().setTimeRate(rate) },
        syncTimeRateState: (rate: number): void => { this.timeCtl().syncTimeRateState(rate) },
        syncWheelFromSimulation: (jd: number): void => {
          this.lastSimulationJd = jd
          this.syncSimulatedDateLabel(jd)
          this.wheel().syncFromSimulation(jd)
        },
        refreshTimeNow: (): void => { this.timeCtl().refreshTimeNow() },
        refreshState: (): void => { this.refreshState() }
      }
      this.timeTransitionControllerImpl = new TimeTransitionController(this.commandPort(), hooks)
    }
    return this.timeTransitionControllerImpl
  }

  // 录制/回放/录屏控制器惰性构造。状态已在 ScriptStore（只搬行为与定时器）；
  // recordBuffer 属 保留字段，经 hooks 读写。
  private recordingCtl(): RecordingController {
    if (this.recordingControllerImpl === null) {
      const hooks: RecordingHostHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        sessionBusy: (): boolean => this.scriptStore.scriptSessionActive(this.tools.recording, this.guideStore.guideState.active),
        hidePanelAndInfo: (): void => {
          this.panelVisible = false
          this.infoWindowStore.infoWinVisible = false
        },
        openScriptsPanel: (): void => { this.setPanel('scripts') },
        changeScriptRate: (direction: number): void => { this.scriptPlaybackCtl().changeScriptRate(direction) },
        loadRecordings: (): void => { this.scriptPlaybackCtl().loadRecordings() },
        startVideoStatePolling: (): void => { this.scriptPlaybackCtl().startVideoStatePolling() },
        stopVideoStatePolling: (): void => { this.scriptPlaybackCtl().stopVideoStatePolling() },
        recordBufferLength: (): number => this.recordBuffer.length,
        recordBufferSnapshot: (): Array<RecordCmd> => this.recordBuffer,
        recordBufferPush: (cmd: RecordCmd): void => { this.recordBuffer.push(cmd) },
        recordBufferClear: (): void => { this.recordBuffer = [] }
      }
      this.recordingControllerImpl = new RecordingController(
        this.scriptStore, this.tools, this.commandPort(), this.hostMediaPort, hooks
      )
    }
    return this.recordingControllerImpl
  }

  // 对象检查器三维模型渲染器惰性构造。MediaPort / 三个 store / UI 与媒体管线保留字段
  // 经 hooks 注入，控制器不 import NAPI/UI。
  private objectModelRendererCtl(): ObjectModelRenderer {
    if (this.objectModelRendererImpl === null) {
      const hooks: ObjectModelRendererHostHooks = {
        publishModelView: (json: string): void => { AppStorage.setOrCreate('stellariumObjectModelView', json) },
        animateOverlay: (open: boolean, body: () => void, onFinish: () => void): void => {
          this.getUIContext().animateTo(open
            ? { duration: 220, curve: Curve.EaseOut }
            : { duration: 180, curve: Curve.EaseIn, onFinish: onFinish }, body)
        },
        mediaDecodeGeneration: (): number => this.objectInspectorMediaCtl().mediaDecodeGeneration(),
        proceduralParticles: (): number[][] => this.objectInspectorMediaCtl().proceduralParticles(),
        resetProcedural: (): void => { this.objectInspectorMediaCtl().resetProcedural() }
      }
      this.objectModelRendererImpl = new ObjectModelRenderer(
        this.objectMediaStore, this.objectDetailStore, this.infoWindowStore, this.hostMediaPort, hooks
      )
    }
    return this.objectModelRendererImpl
  }

  // /天空输入控制器惰性构造。桥 fire 经同一 HostCommandPort；宿主保留动作（isUiPoint /
  // skyZoomButtonAt / dockActionAt 热路径、路由/选中/缩放/详情刷新收放/Dock/陀螺退出/面板拖动落盘）
  // 经 SkyInputHostHooks 具名注入，控制器不 import NAPI/UI。
  private skyInputCtl(): SkyInputController {
    if (this.skyInputControllerImpl === null) {
      const hooks: SkyInputHostHooks = {
        isUiPoint: (x: number, y: number): boolean => this.isUiPoint(x, y),
        flashHint: (text: string): void => this.flashHint(text),
        skyWidth: (): number => this.skyWidth,
        skyHeight: (): number => this.skyHeight,
        navigationMouseEnabled: (): boolean => this.navigationStore.navigationMouseEnabled,
        navigationMouseZoomEnabled: (): boolean => this.navigationStore.navigationMouseZoomEnabled,
        gyroscopeEnabled: (): boolean => this.gyroStore.gyroscopeEnabled,
        stopGyroscope: (updateStatus: boolean): void => {
          this.gyroCtl().stopGyroscope(updateStatus)
          if (this.arStore.arCameraActive) {
            void this.arCtl().disableArCamera(true)
          }
        },
        angleMeasureEnabled: (): boolean => this.tools.angleMeasureEnabled,
        measureAngleAt: (x: number, y: number): void => this.measureAngleAt(x, y),
        requestSkySelection: (x: number, y: number, source: string): void => this.requestSkySelection(x, y, source),
        clearSkySelectionFromDoubleTap: (x: number, y: number): void => this.clearSkySelectionFromDoubleTap(x, y),
        zoomStep: (factor: number): void => this.zoomStep(factor),
        setPanel: (panel: string): void => this.setPanel(panel),
        closePanel: (): void => this.closePanel(),
        moveToSelectedObject: (): void => this.moveToSelectedObject(),
        centerSelectedObjectFromKeyboard: (): void => this.centerSelectedObjectFromKeyboard(),
        persistNightMode: (): void => this.nightModeStore.persistNightMode(),
        modelImmersive: (): boolean => this.objectMediaStore.objectInspectorModelImmersive,
        setModelImmersive: (value: boolean): void => this.objectModelRendererCtl().setObjectInspectorModelImmersive(value),
        // ── 触屏主路径（handleSkyTouch / emitFluidDrag）hooks ──
        isExpandedLayout: (): boolean => this.isExpandedLayout,
        isFoldHoverLayout: (): boolean => this.isFoldHoverLayout,
        isFoldTabletLayout: (): boolean => this.isFoldTabletLayout,
        panelVisible: (): boolean => this.panelVisible,
        panelWidth: (): number => this.panelWidth,
        panelOffsetX: (): number => this.panelOffsetX,
        panelOffsetY: (): number => this.panelOffsetY,
        edgeMargin: (): number => this.EDGE_MARGIN,
        fovSliderValue: (): number => this.fovSliderValue,
        setFovSliderValue: (value: number): void => { this.fovSliderValue = value },
        polarScopeVisible: (): boolean => this.polarScopeStore.polarScopeVisible,
        compactDockWidthPercent: (): number => this.compactDockWidthPercent(),
        dockTop: (): number => this.dockTop(),
        dockHeight: (): number => this.dockHeight(),
        keyboardTextInputFocused: (): boolean => this.keyboardTextInputFocused,
        compactTopQuickX: (): number => this.compactTopQuickX(),
        isCompactTopQuickPoint: (x: number, y: number): boolean => this.isCompactTopQuickPoint(x, y),
        compactQuickIdAt: (x: number, y: number): string => this.compactQuickIdAt(x, y),
        onSkyHoverMove: (x: number, y: number): void => { this.handleSkyHoverMove(x, y) },
        onSkyHoverClear: (): void => { this.clearSkyHoverPeek() },
        lastInfoWinCloseMs: (): number => this.lastInfoWinCloseMs,
        touchStartedOnUi: (): boolean => this.touchStartedOnUi,
        setTouchStartedOnUi: (value: boolean): void => { this.touchStartedOnUi = value },
        skyTouchActive: (): boolean => this.skyTouchActive,
        setSkyTouchActive: (value: boolean): void => { this.skyTouchActive = value },
        setSkyDragging: (value: boolean): void => { this.skyDragging = value },
        dockTouchActive: (): boolean => this.dockTouchActive,
        setDockTouchActive: (value: boolean): void => { this.dockTouchActive = value },
        skyTouchFeedback: (): boolean => this.skyTouchFeedback,
        setSkyTouchFeedback: (value: boolean): void => { this.skyTouchFeedback = value },
        setSkyTouchPoint: (x: number, y: number): void => { this.skyTouchX = x; this.skyTouchY = y },
        setSkyTouchPoint2: (x: number, y: number): void => { this.skyTouchX2 = x; this.skyTouchY2 = y },
        skyTouchX2: (): number => this.skyTouchX2,
        skyTouchY2: (): number => this.skyTouchY2,
        setSkyTouchFeedbackMulti: (value: boolean): void => { this.skyTouchFeedbackMulti = value },
        setCurrentFovText: (text: string): void => { this.currentFovText = text },
        setPanelOffset: (offsetX: number, offsetY: number): void => { this.panelOffsetX = offsetX; this.panelOffsetY = offsetY },
        cancelSelectedObjectUiChange: (): void => this.cancelSelectedObjectUiChange(),
        pauseDetailRefreshForSkyDrag: (): void => this.detailRefreshCtl().pauseDetailRefreshForSkyDrag(),
        resumeDetailRefreshAfterSkyDrag: (): void => this.detailRefreshCtl().resumeDetailRefreshAfterSkyDrag(),
        scheduleSelectedObjectForUiChange: (delay: number): void => this.scheduleSelectedObjectForUiChange(delay),
        scheduleSkyTextureStatusCheck: (): void => this.skyTextureStatusCtl().start(),
        scheduleRecordingViewCheckpoint: (delay: number): void => this.recordingCtl().scheduleRecordingViewCheckpoint(delay),
        resetPanelIdle: (): void => this.resetPanelIdle(),
        toggleMusic: (): void => this.audioStore.toggleMusic(),
        musicHintText: (): string => this.audioStore.musicEnabled ? I18n.t('music_on_hint') : I18n.t('music_off_hint'),
        toggleGyroscope: (value: boolean): void => this.gyroCtl().requestGyroscopeToggle(value),
        skyZoomButtonAt: (x: number, y: number): string => this.skyZoomButtonAt(x, y),
        dockActionAt: (x: number, y: number): ShellAction | null => this.dockActionAt(x, y),
        activateDockAction: (item: ShellAction): void => this.activateDockAction(item),
        requestFieldOfView: (onResult: (fov: number) => void): void => {
          this.callInteractive('getFieldOfView', '', (r: StellariumBridgeResponse) => {
            if (r.ok === true && r.fov !== undefined) { onResult(r.fov) }
          })
        },
        starBrightnessValue: (): number => absoluteScaleToStarBrightness(this.layerViewStore.starBrightnessScale),
        onStarBrightnessChange: (normalized: number, dragging: boolean): void => {
          this.handleStarBrightnessChange(normalized, dragging)
        },
        // 现实星等开启时星点亮度固定 1.0×，双指上下滑只保留 AR 天空抠像调节。
        starBrightnessGestureEnabled: (): boolean => !this.layerStore.realisticStarVisibility,
        arCameraActive: (): boolean => AR_FEATURE_ENABLED && this.arStore.arCameraActive,
        arSkyBlendValue: (): number => this.arStore.arSkyBlend,
        onArSkyBlendChange: (value: number, dragging: boolean): void => {
          this.arCtl().setSkyBlend(value)
          if (!dragging) {
            const pct = Math.round(value * 100)
            this.flashHint(pct >= 90 ? ('夜空透叠 ' + String(pct) + '%') : ('天空融合 ' + String(pct) + '%'))
          }
        },
        onArAlignDrag: (deltaAzDeg: number, deltaAltDeg: number, dragging: boolean): void => {
          this.arCtl().applyAlignDrag(deltaAzDeg, deltaAltDeg, dragging)
        }
      }
      this.skyInputControllerImpl = new SkyInputController(this.commandPort(), this.nightModeStore, hooks)
    }
    return this.skyInputControllerImpl
  }

  // 从引擎回读已持久化的大气参数；进入位置/图层页时调用，避免面板显示
  // AtmosphereStore 的初始默认值（引擎 config.ini 中其实已经是用户值）。
  // 启动时面板可能先于 Qt 引擎就绪挂载（上次面板被恢复），首次请求会失败，
  // 故用 requestWhenReady 重试；回包只在 ok 时写入 store。
  private loadAtmosphereParams(): void {
    this.commandPort().requestWhenReady('getAtmosphereParams', '', (response: StellariumBridgeResponse) => {
      this.atmosphereStore.applyAtmosphereResponse(response)
    }, undefined, 0, 200, 30)
  }

  // 位置域控制器惰性构造。NAPI（权限/定位/preferences）经 HostLocationPort；跨域写
  // （SessionToolStore.observerPlanet、位置头部三 @State）与 GPS 门禁经 LocationHostHooks 注入。
  private locationCtl(): LocationController {
    if (this.locationControllerImpl === null) {
      const hooks: LocationHostHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        refreshState: (): void => { this.refreshState() },
        loadObserverInfo: (): void => { this.locationPickerStore.loadObserverInfo(true) },
        setObserverPlanetCrossStore: (name: string): void => { this.sessionToolStore.observerPlanet = name },
        setSkyCultureObserverLatitude: (latitude: number): void => {
          this.skyCultureSettingsStore.skyCultureObserverLatitude = latitude
        },
        refreshTonightData: (): void => {
          // 位置变化会让月出/日落/行星可见性全部失效；先清缓存，面板可见时再静默重算。
          this.sessionToolStore.invalidateTonight()
          this.astroStore.tonightAstro = null
          setTimeout(() => {
            if (this.activePanel === 'place' && this.panelVisible) {
              this.sessionToolStore.refreshTonight(true, true)
            }
            if (this.activePanel === 'astro' && this.panelVisible && this.astroStore.astroTab === 5) {
              this.astroCalcCtl().loadTonightAstro()
            }
          }, 260)
        },
        setLocationTexts: (location: string, coordinate: string, altitude: string, coordsChanged: boolean = true): void => {
          this.locationText = location
          this.coordinateText = coordinate
          this.altitudeText = altitude
          if (!coordsChanged) return
          // 延后错峰同步通知与桌面卡片，避免定位/切换星球瞬间叠加阻塞星图 OpenGL 渲染线程。
          this.scheduleLocationFollowupSync(true)
        },
        privacyAllowed: (): boolean => this.privacyNativeStartupAllowed,
        inForeground: (): boolean => this.applicationInForeground,
        hasPrivacyConsent: (): boolean => this.cachedPrivacyConsent || this.refreshPrivacyConsentCache()
      }
      this.locationControllerImpl = new LocationController(
        this.commandPort(), this.hostLocationPort, this.locationPickerStore, this.locationStore, this.sessionToolStore, hooks
      )
    }
    return this.locationControllerImpl
  }

  // 行为控制器共享宿主 hook（STATE-；后续 D 轨道控制器接口 extends BehaviorHostHooks）。
  private behaviorHooks(): BehaviorHostHooks {
    return {
      refreshState: (): void => { this.refreshState() },
      flashHint: (text: ResourceStr): void => { this.flashHint(text) },
      panelChange: (panel: string, visible: boolean): void => {
        this.activePanel = panel
        this.panelVisible = visible
        this.syncDockClockTimer()
      }
    }
  }

  // 详情刷新定时器控制器惰性构造。面板/星图状态与宿主保留收口点
  // （refreshSelectedObject / scheduleSkyTextureStatusCheck）经 hooks 注入。
  private detailRefreshCtl(): DetailRefreshController {
    if (this.detailRefreshControllerImpl === null) {
      const hooks: DetailRefreshHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        activePanel: (): string => this.activePanel,
        panelVisible: (): boolean => this.panelVisible,
        skyDragging: (): boolean => this.skyDragging
          || this.timeWheelStore.timeWheelDragging
          || (this.timeWheelController !== undefined && this.timeWheelController.isInteracting()),
        refreshSelectedObject: (): void => { this.refreshSelectedObject() },
        scheduleSkyTextureStatusCheck: (): void => { this.skyTextureStatusCtl().start() }
      }
      this.detailRefreshControllerImpl = new DetailRefreshController(this.objectDetailStore, this.infoWindowStore, hooks)
    }
    return this.detailRefreshControllerImpl
  }

  // 图层 / 视图标签控制器惰性构造。桥经 HostCommandPort；标签 @State 与两组过渡量由宿主持有、
  // 经 hooks 读写；标签切换动画的 getUIContext().animateTo 归宿主，经
  // animateTabIn / animateTabOut 注入（控制器不 import UI）。
  private layerCtl(): LayerController {
    if (this.layerControllerImpl === null) {
      const hooks: LayerHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        setTrackingText: (value: string): void => { this.trackingText = value },
        setLandscapeDetailOpen: (value: boolean): void => { this.landscapeDetailOpen = value },
        persistEquatorialMount: (): void => { this.telescopeStore.persistEquatorialMount() },
        persistNightMode: (): void => { this.nightModeStore.persistNightMode() },
        applyNightMode: (enabled: boolean): void => { this.nightModeStore.applyNightMode(enabled, true) },
        noteLayerPresetManualChange: (): void => { this.layerPresetStore.noteManualChange() },
        syncSkyCultureTimeFollowTimer: (): void => { this.skyCultureCtl().syncSkyCultureTimeFollowTimer() },
        refreshNotificationStatus: (): void => { this.notificationCtl().refreshStatus() },
        loadSurveyState: (): void => { this.surveyCtl().loadSurveyState() },
        loadKeyboardShortcuts: (): void => { this.keyboardShortcutCtl().load() },
        viewTab: (): number => this.viewTab,
        setViewTab: (value: number): void => { this.viewTab = value },
        viewTabContentOpacity: (): number => this.viewTabContentOpacity,
        setViewTabContentOpacity: (value: number): void => { this.viewTabContentOpacity = value },
        viewTabContentOffsetX: (): number => this.viewTabContentOffsetX,
        setViewTabContentOffsetX: (value: number): void => { this.viewTabContentOffsetX = value },
        configTab: (): number => this.configTab,
        setConfigTab: (value: number): void => { this.configTab = value },
        configTabContentOpacity: (): number => this.configTabContentOpacity,
        setConfigTabContentOpacity: (value: number): void => { this.configTabContentOpacity = value },
        configTabContentOffsetX: (): number => this.configTabContentOffsetX,
        setConfigTabContentOffsetX: (value: number): void => { this.configTabContentOffsetX = value },
        animateTabIn: (durationMs: number, onFinish: () => void, action: () => void): void => {
          this.getUIContext().animateTo({ duration: durationMs, curve: Curve.EaseIn, onFinish: onFinish }, action)
        },
        animateTabOut: (durationMs: number, action: () => void): void => {
          this.getUIContext().animateTo({ duration: durationMs, curve: Curve.EaseOut }, action)
        }
      }
      this.layerControllerImpl = new LayerController(
        this.commandPort(), this.hostMediaPort, this.layerViewStore, this.layerStore,
        this.sceneryStore, this.objectDetailStore, this.viewSettingsStore,
        this.scriptStore, this.pluginStore, hooks
      )
    }
    return this.layerControllerImpl
  }

  // SkyTexture 状态观察控制器惰性构造。桥经 HostCommandPort；状态条四字段写 ToolsStore；
  // 定时器自持 start()/stop()，宿主生命周期（aboutToDisappear / 缩放后触发）改调入口。
  private skyTextureStatusCtl(): SkyTextureStatusController {
    if (this.skyTextureStatusControllerImpl === null) {
      const hooks: SkyTextureStatusHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        }
      }
      this.skyTextureStatusControllerImpl = new SkyTextureStatusController(this.commandPort(), this.tools, hooks)
    }
    return this.skyTextureStatusControllerImpl
  }

  // 星云纹理控制器惰性构造。桥经 HostCommandPort；picker/fileIo 导入段经 HostMediaPort；
  // 状态整体写 NebulaTextureStore（面板 @ObjectLink 消费）。
  private nebulaTextureCtl(): NebulaTextureController {
    if (this.nebulaTextureControllerImpl === null) {
      const hooks: NebulaTextureHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        }
      }
      this.nebulaTextureControllerImpl = new NebulaTextureController(
        this.commandPort(), this.hostMediaPort, this.nebulaTextureStore, hooks
      )
    }
    return this.nebulaTextureControllerImpl
  }

  // 星空文化行为控制器惰性构造（选择/标签/视觉 + 时间跟随 + Art 预览）。桥经 HostCommandPort；
  // fileIo/image 经 HostMediaPort / common/media/ImageDecoder；详情加载器（永久保由宿主持有）与共享请求
  // 序号、渐进字段、UI 上下文派生量、标签下拉动画、锚点校正滚动经 hooks 注入。
  private skyCultureCtl(): SkyCultureController {
    if (this.skyCultureControllerImpl === null) {
      const hooks: SkyCultureHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        loadSkyCultureDetails: (): void => { this.loadSkyCultureDetails() },
        skyCultureDetailsRequestId: (): number => this.skyCultureDetailsRequestId,
        nextSkyCultureDetailsRequestId: (): number => { return ++this.skyCultureDetailsRequestId },
        skyCultureActiveColorTarget: (): string => this.skyCultureActiveColorTarget(),
        skyCultureArtStates: (): Record<string, string> => this.skyCultureArtStates,
        setSkyCultureArtStates: (next: Record<string, string>): void => { this.skyCultureArtStates = next },
        skyCultureArtThumbnailPixelMaps: (): Record<string, image.PixelMap> => this.skyCultureViewStore.artThumbnails,
        setSkyCultureArtThumbnailPixelMaps: (next: Record<string, image.PixelMap>): void => { this.skyCultureViewStore.artThumbnails = next },
        stellariumFilesDir: (): string => this.stellariumFilesDir(),
        pathToUri: (path: string): string => fileUri.getUriFromPath(path),
        resolveDetailMediaAsset: (relativePath: string): Promise<string> => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext
          return resolveStellariumDetailMediaAsset(context.getApplicationContext(), relativePath)
        },
        shouldFollowSkyCultureSimulationTime: (): boolean => this.shouldFollowSkyCultureSimulationTime(),
        animatePickerCollapse: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 180, curve: curves.springMotion(0.46, 0.86) }, action)
        },
        correctSkyCultureRowScroll: (id: string, delta: number): void => { this.correctSkyCultureRowScroll(id, delta) }
      }
      this.skyCultureControllerImpl = new SkyCultureController(
        this.commandPort(), this.hostMediaPort, this.skyCultureViewStore, this.skyCultureSettingsStore, hooks
      )
    }
    return this.skyCultureControllerImpl
  }

  // 星空文化制作器控制器惰性构造。桥经 HostCommandPort；picker/fileIo 经 HostMediaPort；
  // 图片解码经 common/media/ImageDecoder；filesDir 经 hooks 注入；自动保存定时器与画布触摸草稿自持。
  private skyCultureMakerCtl(): SkyCultureMakerController {
    if (this.skyCultureMakerControllerImpl === null) {
      const hooks: SkyCultureMakerHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        stellariumFilesDir: (): string => this.stellariumFilesDir()
      }
      this.skyCultureMakerControllerImpl = new SkyCultureMakerController(
        this.commandPort(), this.hostMediaPort, this.skyCultureMakerStore, hooks
      )
    }
    return this.skyCultureMakerControllerImpl
  }

  // 目镜/拼接相机/均时差/古天文线写回控制器惰性构造。桥经 HostCommandPort；
  // 状态整体写 TelescopeStore / MosaicStore / EquationOfTimeStore / ArchaeoStore；
  // 器材 CRUD 的错误提示经 flashHint hook 回注。
  private ocularCtl(): OcularController {
    if (this.ocularControllerImpl === null) {
      this.ocularControllerImpl = new OcularController(
        this.commandPort(), this.telescopeStore, this.mosaicStore, this.equationOfTimeStore, this.archaeoStore,
        { flashHint: (text: ResourceStr): void => { this.flashHint(text) } }
      )
    }
    return this.ocularControllerImpl
  }

  // LX200 望远镜编辑器/控制命令控制器惰性构造。桥经 HostCommandPort；状态写 TelescopeStore；
  // live-position 定时器簇由控制器自持；「是否应刷新实时位置」谓词经 hooks 注入。
  private telescopeCtl(): TelescopeController {
    if (this.telescopeControllerImpl === null) {
      const hooks: TelescopeHostHooks = {
        shouldRefreshTelescopePosition: (): boolean => this.shouldRefreshTelescopePosition()
      }
      this.telescopeControllerImpl = new TelescopeController(this.commandPort(), this.telescopeStore, hooks)
    }
    return this.telescopeControllerImpl
  }

  // 极轴镜行为控制器惰性构造。桥经 HostCommandPort；状态写 PolarScopeStore；
  // 面板路由 / refreshState / flashHint 经 BehaviorHostHooks；叠层几何与桥回包 flags 抽取
  //（宿主 getUIContext().px2vp 与 `as Record<...>`）经宿主 hooks 注入（控制器禁 as）。
  private polarScopeCtl(): PolarScopeController {
    if (this.polarScopeControllerImpl === null) {
      const hooks: PolarScopeHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        applicationInForeground: (): boolean => this.applicationInForeground,
        skyHeight: (): number => this.skyHeight,
        screenSafeTopPixels: (): number => this.screenSafeTopPixels,
        polarScopeTopInset: (): number => this.polarScopeTopInset(),
        polarScopeFooterHeight: (): number => this.polarScopeFooterHeight(),
        polarScopeSessionFlags: (response: StellariumBridgeResponse): PolarScopeSessionFlags => {
          const flags = response.flags as Record<string, Object>
          const location = response.location as Record<string, Object>
          const result: PolarScopeSessionFlags = {
            horizontalFlip: flags !== undefined && flags['flipHorz'] === true,
            verticalFlip: flags !== undefined && flags['flipVert'] === true,
            planetName: response.location && location['planetName'] !== undefined ? String(location['planetName']) : 'Earth'
          }
          return result
        }
      }
      this.polarScopeControllerImpl = new PolarScopeController(this.commandPort(), this.polarScopeStore, hooks)
    }
    return this.polarScopeControllerImpl
  }

  // 视图中心坐标叠层行为控制器惰性构造。桥经 HostCommandPort；开关/坐标系/历元写 OverlayStore；
  // 叠层 4 个 @State 与 5 个 A-保留几何方法经宿主 hooks 读写；
  // applicationInForeground / saveAppSettings / stopSkyInertia 经 hooks 注入。
  private viewCoordinateCtl(): ViewCoordinateController {
    if (this.viewCoordinateControllerImpl === null) {
      const hooks: ViewCoordinateHostHooks = {
        applicationInForeground: (): boolean => this.applicationInForeground,
        saveAppSettings: (): void => { this.saveAppSettings() },
        stopSkyInertia: (): void => { this.skyInputCtl().stopSkyInertia() },
        viewCoordinateOffsetX: (): number => this.viewCoordinateOffsetX,
        setViewCoordinateOffsetX: (value: number): void => { this.viewCoordinateOffsetX = value },
        viewCoordinateOffsetY: (): number => this.viewCoordinateOffsetY,
        setViewCoordinateOffsetY: (value: number): void => { this.viewCoordinateOffsetY = value },
        setViewCoordinatePrimaryText: (text: string): void => { this.viewCoordinatePrimaryText = text },
        setViewCoordinateSecondaryText: (text: string): void => { this.viewCoordinateSecondaryText = text },
        viewCoordinateRestOffsetX: (): number => this.clampedViewCoordinateOffsetX(Math.max(16, (this.skyWidth - this.viewCoordinateOverlayWidth()) / 2)),
        viewCoordinateRestOffsetY: (): number => this.clampedViewCoordinateOffsetY(this.isFoldHoverLayout ? 52 : (this.isExpandedLayout ? 64 : 102))
      }
      this.viewCoordinateControllerImpl = new ViewCoordinateController(this.commandPort(), this.overlayStore, hooks)
    }
    return this.viewCoordinateControllerImpl
  }

  // 卫星行为控制器惰性构造。桥经 HostCommandPort；状态整体写 SatelliteStore；
  // 分组过渡动画与 CLI 发布点 publishSatellitePanelState（保留）经宿主 hooks 注入。
  private satelliteCtl(): SatelliteController {
    if (this.satelliteControllerImpl === null) {
      const hooks: SatelliteHostHooks = {
        publishSatellitePanelState: (error: string): void => { this.publishSatellitePanelState(error) },
        animateSatelliteGroupChange: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, action)
        },
        checkSourceUrlSafety: async (url: string): Promise<SatelliteUrlSafetyOutcome> => {
          const res: UrlSafetyCheckResult = await checkExternalUrlSafety(url)
          if (!res.allowed) {
            return {
              allowed: false,
              threat: res.threat,
              message: urlThreatMessage(res.threat, I18n.getLanguage().startsWith('zh'))
            }
          }
          return { allowed: true, threat: res.threat }
        },
        persistSatelliteSourceTitles: (json: string): void => { this.persistSatelliteSourceTitles(json) }
      }
      this.satelliteControllerImpl = new SatelliteController(this.commandPort(), this.satelliteStore, hooks)
    }
    return this.satelliteControllerImpl
  }

  // 天文计算行为控制器惰性构造。桥经 HostCommandPort；picker/fileIo 经 HostMediaPort；
  // 状态在 astro/ephemeris/wut/search store；DatePicker/animateTo/Scroller/tab 过渡与保由宿主持有方法
  // （publishAstroPanelState / applySelectedObject）经宿主 hooks 注入；applyAtmosphereResponse 直接写
  // AtmosphereStore（并回 store）。
  private astroCalcCtl(): AstroCalcController {
    if (this.astroCalcControllerImpl === null) {
      const hooks: AstroCalcHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        publishAstroPanelState: (): void => { this.publishAstroPanelState() },
        astroPanelContextActive: (): boolean => this.applicationInForeground && this.activePanel === 'astro' && this.panelVisible,
        astroPanelOnScreen: (): boolean => this.panelVisible && this.activePanel === 'astro',
        scrollAstroPanelToTop: (): void => {
          this.astroPanelScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false })
          this.resetPanelScroll(this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller)
        },
        saveAppSettings: (): void => { this.saveAppSettings() },
        animateAstroIn: (durationMs: number, onFinish: () => void, action: () => void): void => {
          this.getUIContext().animateTo({ duration: durationMs, curve: Curve.EaseIn, onFinish: onFinish }, action)
        },
        animateAstroOut: (durationMs: number, onFinish: () => void, action: () => void): void => {
          this.getUIContext().animateTo({ duration: durationMs, curve: Curve.EaseOut, onFinish: onFinish }, action)
        },
        showDatePicker: (selected: Date, onAccept: (year: number | undefined, month: number | undefined, day: number | undefined) => void): void => {
          this.getUIContext().showDatePickerDialog({
            start: new Date('1900-01-01'),
            end: new Date('2100-12-31'),
            selected: selected,
            onAccept: (value: DatePickerResult) => { onAccept(value.year, value.month, value.day) },
            onCancel: () => {}
          })
        },
        applySelectedObject: (result: StellariumBridgeResponse, fromRefresh: boolean, placement: string, userReselect: boolean): void => {
          this.applySelectedObject(result, fromRefresh, placement, userReselect)
        },
        setPanel: (panel: string): void => { this.setPanel(panel) },
        applyAtmosphereResponse: (result: StellariumBridgeResponse): void => {
          this.atmosphereStore.applyAtmosphereResponse(result)
        },
        hasSelectedObject: (): boolean => this.objectDetailStore.hasSelectedObject(),
        selectedObjectName: (): string => this.objectDetailStore.selectedName,
        hecLayoutPositions: (positions: Array<HeliocentricPosition>): Array<HeliocentricPosition> => hecLayoutPositions(positions),
        animateTimeToJd: (targetJd: number, label: string, onFinished?: () => void): void => { this.timeTransitionCtl().animate(targetJd, label, onFinished) },
        persistAlmanacCardSnapshot: (): void => { this.persistAlmanacCardSnapshot() }
      }
      this.astroCalcControllerImpl = new AstroCalcController(
        this.commandPort(), this.hostMediaPort, this.astroStore, this.ephemerisStore, this.wutStore, this.searchStore, hooks)
    }
    return this.astroCalcControllerImpl
  }

  // 交互导览行为控制器惰性构造。状态在 GuideStore（纯数据：guideState / speechStatus）；
  // 播放器与 250ms tick 定时器由控制器自持；桥经 HostCommandPort；面板/陀螺仪/后台任务互斥/
  // 刷新与重载/animateTo 经宿主 hooks 注入（控制器不触碰 UI 上下文）。
  private guideCtl(): GuideController {
    if (this.guideControllerImpl === null) {
      const hooks: GuideControllerHooks = {
        flashHint: (text: ResourceStr): void => this.flashHint(text),
        publishGuideState: (): void => this.publishGuideState(),
        sessionBusy: (): boolean => this.scriptStore.scriptSessionActive(this.tools.recording, this.guideStore.guideState.active),
        polarScopeVisible: (): boolean => this.polarScopeStore.polarScopeVisible,
        panelVisible: (): boolean => this.panelVisible,
        setPanelVisible: (value: boolean): void => { this.panelVisible = value },
        hideInfoWindow: (): void => { this.infoWindowStore.infoWinVisible = false },
        applicationInForeground: (): boolean => this.applicationInForeground,
        gyroscopeEnabled: (): boolean => this.gyroStore.gyroscopeEnabled,
        setGyroscopeEnabled: (value: boolean): void => { this.gyroStore.gyroscopeEnabled = value },
        startGyroscope: (): void => this.gyroCtl().startGyroscope(),
        stopGyroscope: (updateStatus: boolean): void => {
          this.gyroCtl().stopGyroscope(updateStatus)
          if (this.arStore.arCameraActive) {
            void this.arCtl().disableArCamera(true)
          }
        },
        stopSkyInertia: (): void => this.skyInputCtl().stopSkyInertia(),
        stopCompetingTasks: (): void => {
          this.detailRefreshCtl().stopDetailAutoRefresh()
          this.timeCtl().stopPanelTimers()
          this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
          this.astroCalcCtl().stopAstroCalcContextTimer()
          this.telescopeCtl().stopTelescopeLivePosition(false)
        },
        refreshState: (): void => { this.refreshState() },
        reloadObserverInfo: (): void => { this.locationPickerStore.loadObserverInfo(true) },
        animateTo: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, action)
        }
      }
      this.guideControllerImpl = new GuideController(this.commandPort(), this.guideStore, hooks)
    }
    return this.guideControllerImpl
  }

  // 设置「配置回读」控制器惰性构造：桥经 HostCommandPort；本域字段写 TimeSettingsStore；
  // 跨域字段经 TimeSettingsHostHooks 具名 setter 写入各域 store；无 publish* 发布点，故无 onChanged。
  // 控制器不 import UI/NAPI。
  private settingsCtl(): SettingsController {
    if (this.settingsControllerImpl === null) {
      const hooks: TimeSettingsHostHooks = {
        setUseMetricUnits: (value: boolean): void => { this.viewSettingsStore.useMetricUnits = value },
        setConfigDitheringMode: (mode: string): void => { this.viewSettingsStore.configDitheringMode = mode },
        setAutoZoomResets: (value: boolean): void => { this.viewSettingsStore.autoZoomResets = value },
        setNavigationMouseEnabled: (value: boolean): void => { this.navigationStore.navigationMouseEnabled = value },
        setNavigationMouseZoomEnabled: (value: boolean): void => { this.navigationStore.navigationMouseZoomEnabled = value },
        setNavigationMoveKeysEnabled: (value: boolean): void => { this.navigationStore.navigationMoveKeysEnabled = value },
        setNavigationZoomKeysEnabled: (value: boolean): void => { this.navigationStore.navigationZoomKeysEnabled = value },
        setNavigationGravityLabelsEnabled: (value: boolean): void => { this.navigationStore.navigationGravityLabelsEnabled = value },
        setNavigationStartupFov: (value: number): void => { this.navigationStore.navigationStartupFov = value },
        setNavigationStartupAzimuth: (value: number): void => { this.navigationStore.navigationStartupAzimuth = value },
        setNavigationStartupAltitude: (value: number): void => { this.navigationStore.navigationStartupAltitude = value },
        setNavigationMaxFov: (value: number): void => { this.navigationStore.navigationMaxFov = value },
        setEphemerisAvailability: (de430Available: boolean, de431Available: boolean, de440Available: boolean, de441Available: boolean): void => {
          this.ephemerisStore.ephemerisDe430Available = de430Available
          this.ephemerisStore.ephemerisDe431Available = de431Available
          this.ephemerisStore.ephemerisDe440Available = de440Available
          this.ephemerisStore.ephemerisDe441Available = de441Available
        },
        setEphemerisActive: (de430Active: boolean, de431Active: boolean, de440Active: boolean, de441Active: boolean): void => {
          this.ephemerisStore.ephemerisDe430Active = de430Active
          this.ephemerisStore.ephemerisDe431Active = de431Active
          this.ephemerisStore.ephemerisDe440Active = de440Active
          this.ephemerisStore.ephemerisDe441Active = de441Active
        },
        informationMode: (): string => this.infoWindowStore.informationMode,
        setInformationMode: (mode: string): void => { this.infoWindowStore.informationMode = mode },
        setInformationCustomMask: (mask: number): void => { this.infoWindowStore.informationCustomMask = mask },
        applySelectedInfoMode: (mode: string): void => this.applySelectedInfoMode(mode),
        applyTimeSettings: (response: StellariumBridgeResponse): void => this.timeCtl().applyTimeSettings(response)
      }
      this.settingsControllerImpl = new SettingsController(this.commandPort(), this.timeSettingsStore, hooks)
    }
    return this.settingsControllerImpl
  }

  // 插件功能行为控制器惰性构造。桥经 HostCommandPort；状态整体写 PluginStore；跨域路由
  // （astro/search store、viewTab 宿主 @State、openSubPanel 壳层路由）经宿主 hooks 注入。
  private pluginFeatureCtl(): PluginFeatureController {
    if (this.pluginFeatureControllerImpl === null) {
      const hooks: PluginFeatureHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        refreshCatalogCategoriesIfSearchVisible: (): void => {
          if (this.activePanel === 'search') this.catalogStore.loadObjectCatalogCategories(this.languageStore.languageRefreshSerial)
        },
        setViewTab: (value: number): void => { this.viewTab = value },
        openAstroTab: (tab: number, graphMode?: number): void => {
          const targetGroup = (tab === 0 || tab === 1 || tab === 6) ? 1 : ((tab === 3 || tab === 7 || tab === 8) ? 2 : 0)
          if (graphMode !== undefined) this.astroStore.graphMode = graphMode
          this.astroStore.astroGroup = targetGroup
          this.astroStore.astroTab = tab
          this.openSubPanel('astro')
          setTimeout(() => {
            this.astroStore.astroGroup = targetGroup
            this.astroCalcCtl().selectAstroTab(tab)
          }, 160)
        },
        openRemoteControlSettings: (): void => {
          this.configTab = 0
          this.openSubPanel('settings')
          this.flashHint(I18n.getLanguage().startsWith('zh') ? '已定位主设置 · 下滑即可开启无线控制' : 'Opened Main Settings for Remote Control')
        },
        openSubPanel: (panel: string): void => { this.openSubPanel(panel) }
      }
      this.pluginFeatureControllerImpl = new PluginFeatureController(
        this.commandPort(), this.pluginStore, this.searchStore, this.astroStore, hooks)
    }
    return this.pluginFeatureControllerImpl
  }

  // 对象检查器媒体控制器惰性构造。解码经 MediaPort/ImageDecoder；UI 上下文派生量（filesDir /
  // pathToUri / 预热状态 / 媒体解析 / 准备失败）、三维渲染器实例经宿主 hooks 注入（控制器不 import NAPI/UI）。
  private objectInspectorMediaCtl(): ObjectInspectorMediaController {
    if (this.objectInspectorMediaControllerImpl === null) {
      const hooks: ObjectInspectorMediaHostHooks = {
        filesDir: (): string => this.stellariumFilesDir(),
        pathToUri: (path: string): string => fileUri.getUriFromPath(path),
        warmupStatus: (): DeepSkyWarmupStatus => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext
          return getDeepSkyResourceWarmupStatus(context.getApplicationContext())
        },
        resolveDetailMediaAsset: (relativePath: string): Promise<string> => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext
          return resolveStellariumDetailMediaAsset(context.getApplicationContext(), relativePath)
        },
        isPreparationFailed: (relativePath: string): boolean => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext
          return isStellariumDetailMediaPreparationFailed(context.getApplicationContext(), relativePath)
        },
        objectModelRenderer: (): ObjectModelRenderer => this.objectModelRendererCtl()
      }
      this.objectInspectorMediaControllerImpl = new ObjectInspectorMediaController(
        this.objectMediaStore, this.objectDetailStore, this.hostMediaPort, hooks)
    }
    return this.objectInspectorMediaControllerImpl
  }

  // 脚本录制回放 UI 控制器惰性构造。桥经 HostCommandPort；脚本/录制状态在 ScriptStore、录制 UI
  // 开关在 ToolsStore；控制条几何/拖动落位、UI 动画、收尾重载经宿主 hooks 注入（控制器不 import UI）。
  private scriptPlaybackCtl(): ScriptPlaybackController {
    if (this.scriptPlaybackControllerImpl === null) {
      const hooks: ScriptPlaybackHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        scriptControlSafeTop: (): number => this.scriptControlSafeTop(),
        isExpandedLayout: (): boolean => this.isExpandedLayout,
        skyWidth: (): number => this.skyWidth,
        skyHeight: (): number => this.skyHeight,
        guideCardWidth: (): number => this.guideCardWidth(),
        stopSkyInertia: (): void => this.skyInputCtl().stopSkyInertia(),
        guideActive: (): boolean => this.guideStore.guideState.active,
        dismissScriptOverlays: (): void => {
          this.panelVisible = false
          this.infoWindowStore.infoWinVisible = false
          this.gyroStore.gyroCalibPanelOpen = false
        },
        reloadObserverInfo: (): void => { this.locationPickerStore.loadObserverInfo(true) },
        loadPlanetList: (): void => { this.sessionToolStore.loadPlanetList() },
        sessionBusy: (): boolean => this.scriptStore.scriptSessionActive(this.tools.recording, this.guideStore.guideState.active),
        requestStopGuide: (): void => { this.guideCtl().executeGuideRequest('guideAction', 'stop') },
        finishReplay: (message: string): void => this.recordingCtl().finishRecordingReplay(message),
        stopBackgroundTimers: (): void => {
          this.timeCtl().stopPanelTimers()
          this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
          this.polarScopeCtl().stopPolarScopeTimer()
        },
        logScriptError: (filename: string, error: string): void => {
          hilog.error(0x0000, 'StellariumArkUI', 'playScript failed %{public}s err=%{public}s', filename, error)
        },
        stopVideoRecording: (): void => { this.recordingCtl().stopVideoRecording() },
        animateWaiting: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 180, curve: curves.springMotion(0.55, 0.90) }, action)
        },
        animateCaptions: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 160, curve: Curve.EaseOut }, action)
        }
      }
      this.scriptPlaybackControllerImpl = new ScriptPlaybackController(
        this.scriptStore, this.tools, this.commandPort(), this.hostMediaPort, hooks)
    }
    return this.scriptPlaybackControllerImpl
  }

  // 时间操作控制器惰性构造。桥经 HostCommandPort；状态在 time/timeSettings/deltaT store；
  // 时间轮/儒略日同步、utcOffsetHours、timeSettingsPending 门控、UI 动画与 chip 跨域动作经 hooks 注入。
  private timeCtl(): TimeController {
    if (this.timeControllerImpl === null) {
      const hooks: TimeHostHooks = {
        refreshState: (): void => { this.refreshState() },
        flashHint: (text: ResourceStr): void => { this.flashHint(text) },
        panelChange: (panel: string, visible: boolean): void => {
          this.activePanel = panel
          this.panelVisible = visible
          this.syncDockClockTimer()
        },
        utcOffsetHours: (): number => this.utcOffsetHours,
        timeSettingsPending: (): boolean => this.timeSettingsPending,
        setTimeSettingsPending: (value: boolean): void => { this.timeSettingsPending = value },
        animateOption: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut }, action)
        },
        syncWheelFromSimulation: (jd: number): void => {
          this.lastSimulationJd = jd
          this.syncSimulatedDateLabel(jd)
          this.wheel().syncFromSimulation(jd)
        },
        syncJulianDateFields: (response: StellariumBridgeResponse, jd: number): void => { this.julianStore.syncJulianDateFields(response, jd) },
        refreshSelectedObject: (): void => { this.refreshSelectedObject() },
        moveToSelectedObject: (): void => { this.moveToSelectedObject() },
        setViewLockState: (locked: boolean): void => { this.layerCtl().setViewLockState(locked) },
        triggerAction: (actionId: string): void => { this.triggerAction(actionId) },
        searchObject: (name: string): void => { this.searchObject(name) },
        stopTracking: (): void => { this.stopTracking() },
        setLocation: (name: string, lat: number, lon: number, alt: number): void => { this.locationCtl().setLocation(name, lat, lon, alt) },
        isTimeWheelInteracting: (): boolean => this.timeWheelStore.timeWheelDragging ||
          (this.timeWheelController !== undefined && this.timeWheelController.isInteracting()),
        stopTimeWheel: (): void => { this.wheel().stop() },
        cancelSelectedObjectUiChange: (): void => { this.cancelSelectedObjectUiChange() }
      }
      this.timeControllerImpl = new TimeController(
        this.timeStore, this.timeSettingsStore, this.deltaTStore, this.commandPort(), hooks)
    }
    return this.timeControllerImpl
  }

  // 搜索 / 筛选行为控制器惰性构造。桥经 HostCommandPort；可观测状态写 SearchStore；
  // 面板滚动复位 / animateTo 过渡（宿主 getUIContext）/ CLI 发布点 / 选中入口经 hooks 注入。
  private searchCtl(): SearchController {
    if (this.searchControllerImpl === null) {
      const hooks: SearchHostHooks = {
        animateFilterChange: (action: () => void): void => {
          this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, action)
        },
        resetSearchScroll: (): void => { this.searchPanelScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false }) },
        publishSearchBrowserState: (error: string): void => { this.publishSearchBrowserState(error) },
        searchObject: (name: string, catalogModuleId: string, exactSelectionPayload: string): void => {
          this.searchObject(name, catalogModuleId, exactSelectionPayload)
        }
      }
      this.searchControllerImpl = new SearchController(
        this.commandPort(), this.searchStore, this.catalogStore, this.languageStore, hooks)
    }
    return this.searchControllerImpl
  }

  // 自检行为控制器惰性构造（桥经 HostCommandPort；SELFTEST_ACTION_IDS 随控制器）。
  private selfTestCtl(): SelfTestController {
    if (this.selfTestControllerImpl === null) {
      this.selfTestControllerImpl = new SelfTestController(this.commandPort())
    }
    return this.selfTestControllerImpl
  }

// ===== AppStorage 发布/镜像与持久化助手 =====

  private saveAppSettings(): void {
    AppStorage.setOrCreate("stellariumSettings", JSON.stringify({
      nightMode: this.nightModeStore.nightMode,
      equatorialMount: this.telescopeStore.equatorialMount,
      gyroscopeEnabled: this.gyroStore.gyroscopeVisualEnabled(),
      gyroscopeSensitivityText: this.gyroStore.gyroscopeSensitivityText,
      selectedLanguage: this.languageStore.selectedLanguage,
      useMetricUnits: this.viewSettingsStore.useMetricUnits,
      musicEnabled: this.audioStore.musicEnabled,
      sfxEnabled: this.audioStore.sfxEnabled,
      audioVolume: this.audioStore.audioVolume,
      viewCoordinatesVisible: this.overlayStore.viewCoordinatesVisible,
      viewCoordinateFamily: this.overlayStore.viewCoordinateFamily,
      viewEquatorialEpoch: this.overlayStore.viewEquatorialEpoch,
      astroTab: this.astroStore.astroTab.toString(),
      astroGroup: this.astroStore.astroGroup.toString(),
      positionMode: this.astroStore.positionMode.toString(),
      celestialPositionCategory: this.astroStore.celestialPositionCategory,
      celestialPositionMagnitude: this.astroStore.celestialPositionMagnitude.toString(),
      celestialPositionHorizontal: this.astroStore.celestialPositionHorizontal.toString(),
      ephemerisMode: this.astroStore.ephemerisMode.toString(),
      ephemerisDays: this.astroStore.ephemerisDays.toString(),
      ephemerisStepHours: this.astroStore.ephemerisStepHours.toString(),
      rtsCalendarDays: this.astroStore.rtsCalendarDays.toString(),
      graphMode: this.astroStore.graphMode.toString(),
      eclipseMonths: this.astroStore.eclipseMonths.toString(),
      moonPhaseDays: this.astroStore.moonPhaseDays.toString()
    }))
    // 统一持久化：纯 UI 偏好写入 Preferences（stellarium_ui）。夜间模式、赤道仪是
    // 引擎行为，由各自的 C++ setter 写 config.ini，不进入 UI 仓库。
    this.settingsRepository.patch(this.collectUiSettings())
  }

  // 聚合当前纯 UI 偏好。字段与 SettingsRepository.UiSettings 一一对应。
  private collectUiSettings(): UiSettings {
    const current = this.settingsRepository.snapshot()
    const next: UiSettings = {
      schemaVersion: current.schemaVersion,
      musicEnabled: this.audioStore.musicEnabled,
      sfxEnabled: this.audioStore.sfxEnabled,
      audioVolume: this.audioStore.audioVolume,
      useMetricUnits: this.viewSettingsStore.useMetricUnits,
      viewCoordinatesVisible: this.overlayStore.viewCoordinatesVisible,
      viewCoordinateFamily: this.overlayStore.viewCoordinateFamily,
      viewEquatorialEpoch: this.overlayStore.viewEquatorialEpoch,
      astroTab: this.astroStore.astroTab,
      astroGroup: this.astroStore.astroGroup,
      positionMode: this.astroStore.positionMode,
      celestialPositionCategory: this.astroStore.celestialPositionCategory,
      celestialPositionMagnitude: this.astroStore.celestialPositionMagnitude,
      celestialPositionHorizontal: this.astroStore.celestialPositionHorizontal,
      ephemerisMode: this.astroStore.ephemerisMode,
      ephemerisDays: this.astroStore.ephemerisDays,
      ephemerisStepHours: this.astroStore.ephemerisStepHours,
      rtsCalendarDays: this.astroStore.rtsCalendarDays,
      graphMode: this.astroStore.graphMode,
      eclipseMonths: this.astroStore.eclipseMonths,
      moonPhaseDays: this.astroStore.moonPhaseDays,
      touchPickRadiusVp: this.viewSettingsStore.touchPickRadiusVp,
      uiFontScaleMode: this.uiFontScaleMode,
      calendarFilterCategories: this.calendarStore.selectedCategories.join(','),
      calendarHighlightOnly: this.calendarStore.highlightOnly,
      calendarSatSubFilter: this.calendarStore.satelliteSubFilter,
      calendarRegionId: this.calendarStore.regionId
    }
    return next
  }

  // 统筹同步全应用字号比例与按钮控件缩放倍率：
  // - 'system' 模式下 ArkUI 原生按 configuration.json(followSystem) 缩放 fp，应用内字号倍率保持 1.0 避免双重放大，
  //   同时把控制栏高度倍率同步为系统倍率，确保按钮/行高随系统字体一起自适应伸展不截断。
  // - 'standard' / 'large' / 'xlarge' 在当前基础上提供清晰可控的三档实时缩放。
  private syncUiTypographyScale(): void {
    const sys = clampUiScale(this.systemFontScale)
    let fontScale = 1.0
    if (this.uiFontScaleMode === 'large') fontScale = 1.15
    else if (this.uiFontScaleMode === 'xlarge') fontScale = 1.30
    const controlScale = clampUiScale(Math.max(fontScale, sys * fontScale))
    AppStorage.setOrCreate<number>('stellariumUiFontScale', fontScale)
    AppStorage.setOrCreate<number>('stellariumControlScale', controlScale)
  }

  private setUiFontScaleMode(mode: string): void {
    if (mode !== 'system' && mode !== 'standard' && mode !== 'large' && mode !== 'xlarge') return
    if (this.uiFontScaleMode === mode) return
    this.uiFontScaleMode = mode
    this.syncUiTypographyScale()
    this.saveAppSettings()
    const label = mode === 'system' ? '跟随系统' : (mode === 'standard' ? '标准' : (mode === 'large' ? '偏大' : '大号'))
    this.flashHint('界面字体与按钮已切换为：' + label)
  }

  // 按华为 HarmonyOS 标题栏动态模糊规范（0 -> 24vp 渐进）更新顶部毛玻璃背板进度。
  // onDidScroll 可能在 build/布局阶段触发；此时直接写 @State 会报
  // "State variable changed during render" 并中断本帧命中测试，表现为面板上滑时
  // 星图仍跟着拖动。合并到下一轮事件循环再更新，避免在渲染中改状态。
  private updatePanelScrollBlur(offsetY: number): void {
    this.pendingPanelScrollBlurOffsetY = offsetY
    if (this.panelScrollBlurUpdatePending) return
    this.panelScrollBlurUpdatePending = true
    setTimeout(() => {
      this.panelScrollBlurUpdatePending = false
      const pending = this.pendingPanelScrollBlurOffsetY
      const raw = Number.isFinite(pending) ? clamp(pending / 24, 0, 1) : 0
      if (Math.abs(raw - this.panelScrollBlurProgress) >= 0.04
        || (raw === 0 && this.panelScrollBlurProgress !== 0)
        || (raw === 1 && this.panelScrollBlurProgress !== 1)) {
        this.panelScrollBlurProgress = raw
      }
    }, 0)
  }

  private panelTopChromeHeight(isCompact: boolean): number {
    const hasSubtitle = this.timeStore.panelSubtitle(this.activePanel).length > 0
    const controlScale = clampUiScale(AppStorage.get<number>('stellariumControlScale') ?? 1.0)
    const headerH = uiControlHeight(hasSubtitle ? 54 : 44, this.isLargeDesktopCanvas(), controlScale)
    // 顶部内边距（18/12）+ PanelHandle(30) + PanelHeader + 底部柔和留白(10)
    return (isCompact ? 12 : 18) + 30 + headerH + 10
  }

  // 恢复默认设置成功后退出应用：main/restore_defaults 只在下一次启动时生效。
  // 退出前再清空一次 UI 偏好，覆盖退出窗口内可能发生的 saveAppSettings 回写。
  private exitAppAfterRestore(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    setTimeout(() => {
      // 触觉偏好存在独立的 stellarium_haptics 存储，SettingsRepository.resetToDefaults()
      // 不会清它；恢复默认时要显式写回默认值（开启 + 默认力度），而不是写关闭。
      this.changeHapticEnabled(DEFAULT_HAPTIC_ENABLED).then((saved: boolean) => {
        if (!saved) throw new Error('haptic preference reset failed')
        return this.haptics().setIntensity(DEFAULT_HAPTIC_INTENSITY)
      }).then((saved: boolean) => {
        if (!saved) throw new Error('haptic intensity reset failed')
        return this.settingsRepository.resetToDefaults()
      }).then(() => {
        return this.clearUiBehaviorPreferences()
      }).then(() => {
        context.terminateSelf().catch(() => {})
      }).catch(() => {
        this.flashHint('恢复默认设置未完成，请重试')
      })
    }, 800)
  }

  // 「恢复默认」必须连 UI 行为缓存一起清掉：夜间模式/快捷面板排序/信息窗模式各自
  // 存在独立 Preferences 里，只清 stellarium_ui 会让下次启动继续用夜间首帧主题。
  private async clearUiBehaviorPreferences(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const storeNames: string[] = [NIGHT_MODE_STORE, QUICK_PANEL_STORE, INFO_WINDOW_STORE]
    for (let index = 0; index < storeNames.length; index++) {
      try {
        const store = await preferences.getPreferences(ctx, storeNames[index])
        await store.clear()
        await store.flush()
      } catch (error) {
        hilog.warn(0x0000, 'StellariumArkUI', '[reset] clear preference failed: %{public}s', storeNames[index])
      }
    }
    this.nightModeStore.nightMode = false
    AppStorage.setOrCreate('stellariumNightMode', false)
  }

  // 启动时从 Preferences 载入 UI 偏好；有数据时填充 AppStorage 镜像并触发现有恢复流程。
  private async loadPersistedUiSettings(): Promise<void> {    const hasPersisted = await this.settingsRepository.load()
    if (!hasPersisted || this.persistedSettingsApplied) {
      return
    }
    this.persistedSettingsApplied = true
    const settings = this.settingsRepository.snapshot()
    AppStorage.setOrCreate('stellariumSettings', JSON.stringify({
      useMetricUnits: settings.useMetricUnits,
      musicEnabled: settings.musicEnabled,
      sfxEnabled: settings.sfxEnabled,
      audioVolume: settings.audioVolume,
      viewCoordinatesVisible: settings.viewCoordinatesVisible,
      viewCoordinateFamily: settings.viewCoordinateFamily,
      viewEquatorialEpoch: settings.viewEquatorialEpoch,
      astroTab: settings.astroTab.toString(),
      astroGroup: settings.astroGroup.toString(),
      positionMode: settings.positionMode.toString(),
      celestialPositionCategory: settings.celestialPositionCategory,
      celestialPositionMagnitude: settings.celestialPositionMagnitude.toString(),
      celestialPositionHorizontal: settings.celestialPositionHorizontal.toString(),
      ephemerisMode: settings.ephemerisMode.toString(),
      ephemerisDays: settings.ephemerisDays.toString(),
      ephemerisStepHours: settings.ephemerisStepHours.toString(),
      rtsCalendarDays: settings.rtsCalendarDays.toString(),
      graphMode: settings.graphMode.toString(),
      eclipseMonths: settings.eclipseMonths.toString(),
      moonPhaseDays: settings.moonPhaseDays.toString()
    }))
    this.viewSettingsStore.touchPickRadiusVp = settings.touchPickRadiusVp
    this.uiFontScaleMode = settings.uiFontScaleMode
    this.calendarStore.selectedCategories = settings.calendarFilterCategories.length > 0
      ? settings.calendarFilterCategories.split(',').filter((v: string) => v.trim().length > 0)
      : []
    this.calendarStore.highlightOnly = settings.calendarHighlightOnly
    this.calendarStore.satelliteSubFilter = settings.calendarSatSubFilter
    // 日历暂时专注当前地球观测位置，重置任何历史自定义区域为跟随当前位置
    this.calendarStore.regionId = 'follow'
    this.syncUiTypographyScale()
    if (this.engineReady) {
      this.callInteractive('setTouchPickRadius', settings.touchPickRadiusVp.toString(), () => {})
      if (this.startupBridgeImpl !== null) {
        this.startupBridge().restoreStartupSettings()
      }
    }
  }

  // "返回可消费"镜像：ApplicationRoot.onBackPress 据此决定系统返回是否由应用接管。
  // 恒为 true：主界面也接管（两次确认才退出，避免夜间误返回打断暗视力），退出由 handleHomeBackConfirm 显式执行。
  private publishBackConsumable(): void {
    if (AppStorage.get<boolean>('stellariumBackConsumable') !== true) {
      AppStorage.setOrCreate<boolean>('stellariumBackConsumable', true)
    }
  }

  private onPanelVisibilityChanged(): void {
    this.publishBackConsumable()
    this.syncDetailCardForPanel()
  }

  private onActivePanelChangedForDetail(): void {
    this.syncDetailCardForPanel()
  }

  // 时间面板是唯一启用轻量详情卡的状态；进入时顺带收起「临时展开」，退出后恢复极简大卡。
  // 几何形变由壳层容器的 .animation 完成，这里只切状态。
  private syncDetailCardForPanel(): void {
    if (this.isTimePanelActive()) {
      this.infoWindowStore.infoWinExpanded = false
      this.infoWindowStore.observeExpanded = false
    } else {
      this.infoWindowStore.infoWinExpanded = true
    }
  }

  //（桥经 CommandPort.request，UI 提示经 CatalogHostHooks.flashHint）。

  // ===== 书签本地持久化（@ohos.data.preferences）=====
  private async saveObservingListToStorage(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, OBSERVING_STORE)
      await store.put('observingList', this.obsListStore.serializePayload())
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save observing list failed: %{public}s', String(e))
    }
  }

  //（AppStorage 写入 + Preferences 经 ObservingListHostHooks.saveObservingListStorage 注入）。

  // 删除/替换观测列表配图时清理沙箱文件。
  private cleanupObservingHeroImage(path: string): void {
    if (path.length === 0) return
    try {
      if (fileIo.accessSync(path)) fileIo.unlinkSync(path)
    } catch (_e) {
      hilog.warn(0x0000, 'StellariumArkUI', '[observing-share] cleanup failed: %{public}s', path)
    }
  }

  // Preferences 原始读取助手：供 ObservingListStore.loadObservingListFromStorage 经 hooks 调用
  //（store 不 import NAPI/UI 上下文）。
  private async readObservingListStorage(): Promise<string> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, OBSERVING_STORE)
    const jsonStr: Object = await store.get('observingList', '')
    return typeof jsonStr === 'string' ? jsonStr : ''
  }

  // Preferences 迁移写回助手：供 store 首次读取到空库时把内存值写回。
  private async writeObservingListStorage(json: string): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, OBSERVING_STORE)
    await store.put('observingList', json)
    await store.flush()
  }

  // ===== 书签本地持久化（@ohos.data.preferences）=====
  private async saveBookmarksToStorage(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, BOOKMARK_STORE)
      const jsonStr: string = JSON.stringify(this.bookmarkStore.list)
      await store.put('bookmarks', jsonStr)
      await store.flush()
    } catch (e) {
      hilog.warn(0xD002, 'Stellarium', 'save bookmarks failed: %{public}s', String(e))
    }
  }

  // Preferences 原始读取助手：供 BookmarkStore.loadBookmarksFromStorage 经 hooks 调用。
  private async readBookmarksStorage(): Promise<string> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, BOOKMARK_STORE)
    return (await store.get('bookmarks', '[]')) as string
  }

  // Preferences 原始读写助手：供 SearchStore.loadSearchHistoryFromStorage / saveSearchHistoryToStorage
  // 经 hooks 调用（；与 readBookmarksStorage 同型，承载 getUIContext + @ohos.data.preferences）。
  private async readSearchHistoryStorage(): Promise<string> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, SEARCH_HISTORY_STORE)
    return (await store.get('history', '[]')) as string
  }

  private async writeSearchHistoryStorage(json: string): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, SEARCH_HISTORY_STORE)
    await store.put('history', json)
    await store.flush()
  }

  // （NAPI 细节收在顶层 HostMediaPort 适配器）。

  // ===== 目镜 / 拼接相机 / 均时差 / 古天文线写回 =====
  // setOcularMode / setMosaicCamera / setEquationOfTime / setArchaeoLineSetting / applyArchaeoLineSetting /
  // setTelrad / setCrosshairs / setCCD / selectOcularInstrument / setOcularSetting /


  // ===== 卫星（Satellites 插件桥）=====
  private publishSatellitePanelState(error: string = ''): void {
    AppStorage.setOrCreate('stellariumSatellitePanelState', JSON.stringify({
      ok: error.length === 0, error: error, panel: this.activePanel, group: this.satelliteStore.activeSatGroup,
      loading: this.satelliteStore.satelliteListLoading, matchedCount: this.satelliteStore.satMatchedCount,
      section: this.satelliteStore.satPanelSection, updateStatus: this.satelliteStore.satSourceStatus,
      updateSettings: this.satelliteStore.satUpdateSettings, newestUpdate: this.satelliteStore.satNewestUpdate,
      count: this.satelliteStore.satCount,
      ids: this.satelliteStore.satItems.map((item: SatelliteListItem) => item.id),
      groups: this.satelliteStore.satGroups, requestId: this.satelliteStore.satelliteListRequestId,
      orbitLines: this.satelliteStore.satOrbitLines, hints: this.satelliteStore.satHints,
      elapsedMs: this.satelliteStore.satelliteListElapsedMs,
      scrollY: this.activePanelScroller().currentOffset()?.yOffset ?? 0,
      groupScrollY: this.satelliteGroupScroller.currentOffset()?.yOffset ?? 0
    }))
  }

  // 保留的 CLI 发布点：本体由宿主持有，「天文计算」tab 过渡态经 控制器回读
  //（requestedAstroTab / astroTransitionSerial 即原 astroRequestedTab / astroTransitionId）。
  private publishAstroPanelState(): void {
    const requestedTab = this.astroCalcCtl().requestedAstroTab()
    AppStorage.setOrCreate('stellariumAstroPanelState', JSON.stringify({
      ok: true, group: this.astroStore.astroGroup, tab: this.astroStore.astroTab,
      requestedTab: requestedTab, transitionId: this.astroCalcCtl().astroTransitionSerial(),
      transitioning: requestedTab >= 0,
      loading: this.wutStore.wutLoading,
      period: this.wutStore.wutPeriod, altitude: this.wutStore.wutMinAltitude,
      magnitude: this.wutStore.wutMaxMagnitude, direction: this.wutStore.wutDirection,
      scrollY: this.activePanel === 'astro' && this.panelVisible ? this.astroPanelScroller.currentOffset().yOffset : 0
    }))
  }

  // 「当前面板」的只读回读（CLI getUiPanelState）：openUiPanel / closeUiPanel 只返回 accepted，
  // 断言「面板确实开了」需要这条命令（此前只能退回坐标点击验证）。与 getAstroPanelState 同一套
  // AppStorage 发布方式，由页面在面板状态变化时写入。
  private publishUiPanelState(): void {
    this.publishUiLayoutState()
    this.syncObservingProximityShare()
    AppStorage.setOrCreate('stellariumUiPanelState', JSON.stringify({
      ok: true, panel: this.activePanel, visible: this.panelVisible,
      expanded: this.isExpandedLayout, foldHover: this.isFoldHoverLayout,
      panelTop: this.isExpandedLayout ? this.expandedPanelTop() : this.compactPanelTop(),
      panelHeight: this.isExpandedLayout ? this.expandedPanelHeight() : this.compactPanelHeight(),
      dockTop: this.dockTop(),
      navigationDepth: this.panelNavigationDepth, backAvailable: this.canGoBackPanel(),
      editable: this.activePanel === 'quick' ? this.quickPanelStore.editable : false
    }))
  }

  private publishSearchBrowserState(error: string = ''): void {
    AppStorage.setOrCreate('stellariumSearchBrowserState', JSON.stringify({
      ok: error.length === 0, error: error, page: this.searchStore.searchFilterPage || 'browse',
      category: this.searchStore.searchCategory, moduleId: this.searchStore.categoryModuleId,
      visibility: this.searchStore.searchVisibilityFilter, instrument: this.searchStore.searchInstrumentFilter,
      categories: this.catalogStore.searchAllCategoryOptions(), scrollY: this.searchPanelScroller.currentOffset()?.yOffset ?? 0
    }))
  }

  private publishGuideState(): void {
    AppStorage.setOrCreate('stellariumGuideState', JSON.stringify({
      ok: true, state: this.guideStore.guideState, lastRequestId: this.guideCtl().lastRequestId(),
      result: this.guideCtl().lastResult(), guides: ASTRONOMY_GUIDES
    }))
  }

// ===== 面板路由与返回 =====

  private openPanelFromCli(panel: string): void {
    if (panel === 'settingsInformation' || panel === 'settingsExtra' || panel === 'settingsTime' || panel === 'settingsPrivacy') {
      this.openPanelFromCli('settings')
      this.layerCtl().selectConfigTab(panel === 'settingsInformation' ? 1
        : (panel === 'settingsExtra' ? 2 : (panel === 'settingsTime' ? 3 : -1)))
      return
    }
    const parent = panelRouteParent(panel)
    this.panelNavigationStack = parent.length > 0 ? [parent] : []
    this.panelNavigationDepth = this.panelNavigationStack.length
    this.setPanel(panel, true, true)
  }

  private cardSnapshotSyncTimer: number = -1
  private locationNotificationSyncTimer: number = -1
  // 卫星目录更新后标记天象日历过境数据待刷新（若日历尚未构造，待打开天象日历或探索页时补刷）。
  private satelliteCalendarDirty: boolean = false

  // 定位或切换观测点后的低优先级错峰同步：避免定位瞬间与星图重绘、今夜天象争抢 Qt 渲染线程。
  private scheduleLocationFollowupSync(needCardSnapshot: boolean): void {
    if (this.locationNotificationSyncTimer >= 0) {
      clearTimeout(this.locationNotificationSyncTimer)
    }
    this.locationNotificationSyncTimer = setTimeout(() => {
      this.locationNotificationSyncTimer = -1
      if (this.engineReady && this.applicationInForeground) {
        void this.notificationCtl().refreshSubscriptions()
        if (this.calendarController !== undefined && this.calendarStore.loaded) {
          this.calendarController.refreshSatellitePasses()
        }
      }
    }, 1200)
    if (needCardSnapshot) {
      this.scheduleCardSnapshotSync(2200)
    } else if (this.cardSnapshotSyncTimer >= 0) {
      clearTimeout(this.cardSnapshotSyncTimer)
      this.cardSnapshotSyncTimer = -1
    }
  }

  // 防抖触发桌面卡片快照同步与按星球分键缓存（启动后、卡片点击入端、切换观测星球/位置时自动执行）。
  private scheduleCardSnapshotSync(delayMs: number = 400): void {
    if (!WIDGETS_FEATURE_ENABLED) return
    if (!this.engineReady || !this.cachedPrivacyConsent) return
    if (this.cardSnapshotSyncTimer >= 0) {
      clearTimeout(this.cardSnapshotSyncTimer)
    }
    this.cardSnapshotSyncTimer = setTimeout(() => {
      this.cardSnapshotSyncTimer = -1
      this.persistAlmanacCardSnapshot()
    }, Math.max(80, delayMs))
  }

  // 直接复用已拉取好的 TonightEvents 发布桌面卡片，省去一次阻塞渲染线程的 getTonightEvents。
  private publishAlmanacCardFromTonight(tonight: TonightEvents): void {
    if (!WIDGETS_FEATURE_ENABLED) return
    if (!this.engineReady || !this.cachedPrivacyConsent) return
    if (this.cardSnapshotSyncTimer >= 0) {
      clearTimeout(this.cardSnapshotSyncTimer)
      this.cardSnapshotSyncTimer = -1
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    void publishAstronomyCard(context, tonight as CardTonightData).then((result) => {
      hilog.info(0xD003, 'Stellarium', '[form-update] planet=%{public}s updated=%{public}d failed=%{public}d',
        result.snapshot['observerPlanet'] ?? 'Earth', result.updatedForms, result.failedForms)
    }).catch((error: Error) => {
      hilog.warn(0xD003, 'Stellarium', 'save card snapshot failed: %{public}s', error.message)
    })
  }

  // 年历加载完成后，拉取今夜天象并刷新桌面卡片快照。
  private persistAlmanacCardSnapshot(): void {
    this.callNativeWhenReady('getTonightEvents', '', (response: StellariumBridgeResponse) => {
      if (response.ok !== true || response.tonight === undefined) return
      this.publishAlmanacCardFromTonight(response.tonight as TonightEvents)
    })
  }

  // 时间变更顶部悬浮胶囊：仅在日历查看/通知跳转更改了仿真时间后展示「时间已更改 + 日期」，
  // 轻点整枚胶囊即可一键恢复实时时间并短暂反馈「已重新设置时间」后自动淡出。
  private showLandingBanner(
    title: string,
    source: string,
    target: string,
    hasTimeShift: boolean,
    eventId: string,
    eventAt: string
  ): void {
    if (this.landingTimeResetTimer !== 0) {
      clearTimeout(this.landingTimeResetTimer)
      this.landingTimeResetTimer = 0
    }
    const cleanTitle = title.trim()
    this.landingBannerTitle = cleanTitle.length > 0 ? cleanTitle : (target.length > 0 ? zhNameOf(target) : '星穹定位')
    this.landingBannerSource = source
    this.landingBannerTarget = target
    this.landingBannerHasTimeShift = hasTimeShift
    this.landingTimeResetConfirmed = false
    this.landingBannerEventId = eventId
    this.landingBannerEventAt = eventAt
    this.landingBannerVisible = hasTimeShift
    if (this.activePanel === '') {
      this.panelVisible = false
    }
  }

  private landingChangedDateLabel(): string {
    const zh = I18n.getLanguage().startsWith('zh')
    const ms = Date.parse(this.landingBannerEventAt)
    if (!Number.isFinite(ms)) {
      return zh ? '点击恢复实时时间' : 'Tap to reset to live time'
    }
    const d = new Date(ms)
    const now = new Date()
    const y = d.getFullYear()
    const mo = d.getMonth() + 1
    const da = d.getDate()
    const hh = d.getHours().toString().padStart(2, '0')
    const mm = d.getMinutes().toString().padStart(2, '0')
    const sameDay = y === now.getFullYear() && d.getMonth() === now.getMonth() && da === now.getDate()
    if (sameDay) {
      return zh ? `${y}年${mo}月${da}日 ${hh}:${mm}` : `${y}-${mo.toString().padStart(2, '0')}-${da.toString().padStart(2, '0')} ${hh}:${mm}`
    }
    return zh ? `${y}年${mo}月${da}日` : `${y}-${mo.toString().padStart(2, '0')}-${da.toString().padStart(2, '0')}`
  }

  private dismissLandingBanner(): void {
    if (this.landingTimeResetTimer !== 0) {
      clearTimeout(this.landingTimeResetTimer)
      this.landingTimeResetTimer = 0
    }
    this.clearMeteorShowcase()
    this.landingBannerVisible = false
    this.landingTimeResetConfirmed = false
    this.meteorShowcaseResetConfirmed = false
  }

  private liveViewCtl(): LiveViewController {
    if (this.liveViewControllerImpl === undefined) {
      this.liveViewControllerImpl = new LiveViewController((snap: LiveViewActiveSnapshot) => {
        this.liveViewActiveEventId = snap.running ? snap.eventId : ''
        this.liveViewActiveTitle = snap.running ? snap.title : ''
      })
      void this.liveViewControllerImpl.syncActiveState()
    }
    return this.liveViewControllerImpl
  }

  private startLiveViewForRequest(req: LiveViewCountdownRequest, silentIfUnauthorized: boolean = false): void {
    const zh = I18n.getLanguage().startsWith('zh')
    this.liveViewStatusText = zh ? '正在开启实况窗…' : 'Starting Live View...'
    void this.liveViewCtl().start(req).then((res: LiveViewStartResult) => {
      if (res.ok) {
        this.liveViewStatusText = zh
          ? `已开启「${req.title}」实况窗（状态栏与锁屏同步倒计时）`
          : `Live View active for ${req.title}`
        if (!silentIfUnauthorized && this.flashHint !== undefined) {
          this.flashHint(zh ? `已开启实况窗 · ${req.title}` : `Live View started · ${req.title}`)
        }
      } else if (silentIfUnauthorized && (res.unauthorized || res.disabled)) {
        this.liveViewStatusText = ''
      } else {
        const msg = res.error ?? (zh ? '开启实况窗失败' : 'Live View failed')
        this.liveViewStatusText = res.code !== undefined ? `${msg} (${res.code})` : msg
        if (!silentIfUnauthorized && this.flashHint !== undefined) {
          this.flashHint(msg)
        }
      }
    })
  }

  private startLiveViewForEvent(event: AstronomyCalendarEvent, silentIfUnauthorized: boolean = false): void {
    const req = buildLiveViewRequestFromCalendarEvent(event, I18n.getLanguage())
    this.startLiveViewForRequest(req, silentIfUnauthorized)
  }

  private startBestSatelliteLiveView(): void {
    const lang = I18n.getLanguage()
    const now = Date.now()
    const bestSat = this.calendarStore.events.find((ev: AstronomyCalendarEvent) =>
      ev.kind === 'satellite-pass' && isEventEligibleForLiveView(ev, now))
    if (bestSat !== undefined) {
      this.startLiveViewForEvent(bestSat, false)
      return
    }
    const demoReq = buildDemoSatellitePassLiveViewRequest(lang)
    this.startLiveViewForRequest(demoReq, false)
  }

  private startDarkAdaptLiveView(): void {
    const req = buildDarkAdaptLiveViewRequest(20, I18n.getLanguage())
    this.startLiveViewForRequest(req, false)
  }

  private stopActiveLiveView(): void {
    const zh = I18n.getLanguage().startsWith('zh')
    void this.liveViewCtl().stop().then(() => {
      this.liveViewStatusText = zh ? '已停止实况窗倒计时' : 'Live View stopped'
      if (this.flashHint !== undefined) {
        this.flashHint(zh ? '实况窗已结束' : 'Live View stopped')
      }
    })
  }

  private refreshUpcomingSatellitePassPrompt(eventsOverride?: AstronomyCalendarEvent[]): void {
    if (!this.notificationStore.inAppSatellitePassAlertEnabled) {
      this.satPromptEvent = undefined
      if (this.satPromptScanTimer !== 0) {
        clearInterval(this.satPromptScanTimer)
        this.satPromptScanTimer = 0
      }
      return
    }
    const planet = (this.sessionToolStore?.observerPlanet ?? 'Earth').trim().toLowerCase()
    if (planet.length > 0 && planet !== 'earth') {
      this.satPromptEvent = undefined
      return
    }
    const now = Date.now()
    if (this.satPromptEvent !== undefined && this.satPromptEvent.id.endsWith('-preview')) {
      const endMs = this.satPromptEvent.satEndAt ?? (this.satPromptEvent.at + 5 * 60 * 1000)
      if (endMs > now) return
    }
    const list = eventsOverride ?? this.calendarStore.events
    const windowMs = 30 * 60 * 1000
    let soonest: AstronomyCalendarEvent | undefined = undefined
    for (const ev of list) {
      if (ev.kind !== 'satellite-pass') continue
      const startMs = ev.satStartAt ?? ev.at
      const endMs = ev.satEndAt ?? (ev.at + 5 * 60 * 1000)
      if (endMs <= now) continue
      if (startMs - now > windowMs) continue
      if (ev.id === this.satPromptDismissedId && this.liveViewActiveEventId !== ev.id) continue
      if (soonest === undefined || startMs < (soonest.satStartAt ?? soonest.at)) {
        soonest = ev
      }
    }
    this.satPromptEvent = soonest
    if (this.satPromptScanTimer === 0 && list.some((e: AstronomyCalendarEvent) => e.kind === 'satellite-pass')) {
      this.satPromptScanTimer = setInterval(() => {
        this.refreshUpcomingSatellitePassPrompt()
      }, 60000)
    }
  }

  private satAlertCardCompactHeight(): boolean {
    return this.skyHeight > 0 && this.skyHeight < 580
  }

  private satAlertCardWidth(): number {
    return Math.min(352, Math.max(296, this.skyWidth - 28))
  }

  private satAlertCardHeight(): number {
    return this.satAlertCardCompactHeight() ? 404 : 454
  }

  private satAlertCardTopY(): number {
    const minTop = Math.max(52, this.landingTimePillY())
    const cardH = this.satAlertCardHeight()
    const maxTop = Math.max(minTop, this.skyHeight - cardH - 108)
    const centered = Math.round((this.skyHeight - cardH) * 0.38)
    return Math.min(maxTop, Math.max(minTop, centered))
  }

  private previewSatellitePassAlertCard(): void {
    const zh = I18n.getLanguage().startsWith('zh')
    const now = Date.now()
    const realSoon = this.calendarStore.events.find((ev: AstronomyCalendarEvent) => {
      if (ev.kind !== 'satellite-pass') return false
      const startMs = ev.satStartAt ?? ev.at
      const endMs = ev.satEndAt ?? (startMs + 360000)
      return endMs > now && startMs - now <= 60 * 60 * 1000
    })
    let cardEvent: AstronomyCalendarEvent
    if (realSoon !== undefined) {
      cardEvent = realSoon
    } else {
      const riseMs = now + (4 * 60 + 35) * 1000
      const durSec = 360
      const endMs = riseMs + durSec * 1000
      const peakMs = riseMs + Math.round(durSec * 500)
      cardEvent = {
        id: 'satellite-pass-48274-preview',
        kind: 'satellite-pass',
        title: zh ? '中国空间站 天宫' : 'Tiangong CSS',
        at: peakMs,
        jd: peakMs / 86400000 + 2440587.5,
        body: zh ? '西北升起 · 过顶仰角 72° · 东南落下' : 'Rises NW · Peak 72° · Sets SE',
        target: 'CSS (TIANHE)',
        panel: 'satellites',
        tab: 0,
        satCatalogId: '48274',
        satArchetype: 'station',
        satMaxAlt: 72,
        satVisible: true,
        satDurationSec: durSec,
        satAzimuthSummary: zh ? '西北 308° → 东南 132°' : 'NW 308° → SE 132°',
        satStartAt: riseMs,
        satEndAt: endMs,
        satStartAz: 308,
        satEndAz: 132,
        satMag: -3.2
      }
    }
    this.setPanel('', true, true)
    this.satPromptDismissedId = ''
    this.satPromptEvent = cardEvent
  }

  private trackSatellitePassEvent(ev: AstronomyCalendarEvent): void {
    this.satPromptDismissedId = ev.id
    this.satPromptEvent = undefined
    const satId = (ev.satCatalogId ?? '').trim()
    const target = (ev.target ?? '').trim()
    const searchArg = satId.length > 0 ? `object|Satellite|${satId}` : target
    this.satelliteCtl().setSatelliteFlag('hints', true)
    if (this.satelliteStore !== undefined && !this.satelliteStore.satOrbitLines) {
      this.satelliteCtl().setSatelliteFlag('orbitLines', true)
    }
    if (searchArg.length === 0) return
    this.callInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
      this.applySelectedObject(response, false, '', true)
      if (response.found !== false) {
        this.callInteractive('moveToSelected', '', () => {
          if (response.aboveHorizon === false && this.flashHint !== undefined) {
            this.flashHint(I18n.getLanguage().startsWith('zh')
              ? '该卫星即将升起，已开启轨道线并锁定目标'
              : 'Satellite rising soon; orbit line enabled and target locked')
          }
          this.refreshState()
        })
      } else {
        this.refreshState()
      }
    })
  }

  // 判断卫星过境是否处于“实时观测窗口”（正在过境中，或距升起 ≤ 15 分钟 / 距最高点 ≤ 20 分钟）。
  // 窗口内点击通知或天象日历查看时，保持真实实时星空而不快进仿真时间，便于对照真实天空观测。
  private isSatellitePassInLiveWindow(
    nowMs: number,
    peakOrAtMs: number,
    satStartMs?: number,
    satEndMs?: number
  ): boolean {
    const leadBeforeStartMs = 15 * 60 * 1000
    const leadBeforePeakMs = 20 * 60 * 1000
    const graceAfterPeakMs = 10 * 60 * 1000
    const startMs = satStartMs !== undefined && Number.isFinite(satStartMs) && satStartMs > 0 ? satStartMs : NaN
    const endMs = satEndMs !== undefined && Number.isFinite(satEndMs) && satEndMs > 0 ? satEndMs : NaN
    if (Number.isFinite(startMs) && Number.isFinite(endMs) && endMs >= startMs) {
      return nowMs >= startMs - leadBeforeStartMs && nowMs <= endMs
    }
    if (Number.isFinite(startMs)) {
      const deltaStart = startMs - nowMs
      return deltaStart <= leadBeforeStartMs && deltaStart >= -graceAfterPeakMs
    }
    if (Number.isFinite(peakOrAtMs)) {
      const deltaPeak = peakOrAtMs - nowMs
      return deltaPeak <= leadBeforePeakMs && deltaPeak >= -graceAfterPeakMs
    }
    return false
  }

  private satelliteLiveRisingHint(nowMs: number, satStartMs?: number, peakOrAtMs?: number): string {
    const zh = I18n.getLanguage().startsWith('zh')
    const refMs = satStartMs !== undefined && Number.isFinite(satStartMs) && satStartMs > nowMs
      ? satStartMs
      : (peakOrAtMs !== undefined && Number.isFinite(peakOrAtMs) && peakOrAtMs > nowMs ? peakOrAtMs : NaN)
    if (Number.isFinite(refMs)) {
      const mins = Math.max(1, Math.round((refMs - nowMs) / 60000))
      return zh
        ? `该卫星约 ${mins} 分钟后升起，当前显示实时星空（已开启轨道线并锁定）`
        : `Satellite rises in ~${mins} min; showing live sky with orbit line locked`
    }
    return zh
      ? '该卫星即将升起，当前显示实时星空（已开启轨道线并锁定）'
      : 'Satellite rising soon; showing live sky with orbit line locked'
  }

  private handleSatelliteLandingLiveView(eventId: string, satId: string, eventAtMs: number, _landingSource: string): void {
    if (!this.notificationStore.inAppSatellitePassAlertEnabled) return
    const matchedPass = this.calendarStore.events.find((ev: AstronomyCalendarEvent) =>
      ev.kind === 'satellite-pass' && (ev.id === eventId || (satId.length > 0 && ev.satCatalogId === satId && Math.abs(ev.at - (Number.isFinite(eventAtMs) ? eventAtMs : ev.at)) < 3600000)))
    if (matchedPass !== undefined && isEventEligibleForLiveView(matchedPass)) {
      this.satPromptDismissedId = ''
      this.satPromptEvent = matchedPass
    }
  }

  private satPromptBannerVisible(): boolean {
    if (this.satPromptEvent === undefined) return false
    if (this.panelVisible || this.locationMapFullscreen) return false
    if (this.landingBannerVisible && (this.landingBannerHasTimeShift || this.landingTimeResetConfirmed)) return false
    const endMs = this.satPromptEvent.satEndAt ?? (this.satPromptEvent.at + 5 * 60 * 1000)
    return endMs > Date.now()
  }

  private landingTimePillY(): number {
    if (this.isExpandedLayout || this.isFoldHoverLayout) {
      return 52
    }
    return (this.infoWindowStore.infoWinVisible && !this.infoWindowStore.infoWinExpanded)
      ? (this.selectionPillY() + this.selectionPillHeight() + 10)
      : 52
  }

  private queryEclipseAtLocation(kind: 'solar' | 'lunar', jd: number, lat: number, lon: number): Promise<EclipseLocalProbeResult | undefined> {
    return new Promise<EclipseLocalProbeResult | undefined>((resolve) => {
      const payload = JSON.stringify({ kind: kind, jd: jd, lat: lat, lon: lon })
      this.callInteractive('getEclipseAtLocation', payload, (resp: StellariumBridgeResponse) => {
        const raw = resp as Object as EclipseLocalProbeResult
        resolve(raw && raw.ok === true ? raw : undefined)
      }, () => {
        resolve(undefined)
      })
    })
  }

  private queryMeteorShowerForecast(
    showerCode: string,
    peakJD: number,
    lat: number,
    lon: number,
    bortle: number
  ): Promise<MeteorShowerForecastResult | undefined> {
    return new Promise<MeteorShowerForecastResult | undefined>((resolve) => {
      const payload = JSON.stringify({
        showerCode: showerCode,
        peakJD: peakJD,
        lat: lat,
        lon: lon,
        bortle: bortle
      })
      this.callInteractive('getMeteorShowerForecast', payload, (resp: StellariumBridgeResponse) => {
        const raw = resp as Object as MeteorShowerForecastResult
        resolve(raw && raw.ok === true ? raw : undefined)
      }, () => {
        resolve(undefined)
      })
    })
  }

  private activateMeteorShowcase(showerCode: string, displayLabel: string): void {
    const code = showerCode.trim()
    this.commandPort().fire('setMeteorShowersFlag', 'enabled:1')
    this.commandPort().fire('setMeteorShowersFlag', 'marker:1')
    this.commandPort().fire('setMeteorShowersFlag', 'labels:1')
    if (code.length > 0) {
      const cleanLabel = displayLabel.replace(/极大$/, '').trim()
      this.meteorShowcaseActive = true
      this.meteorShowcaseLabel = cleanLabel.length > 0 ? cleanLabel : code
      this.meteorShowcaseResetConfirmed = false
      this.commandPort().fire('setMeteorShowersFlag', `showcase:${code}:4.2`)
    }
    this.timeCtl().resetRateToRealTime()
  }

  private clearMeteorShowcase(): void {
    if (!this.meteorShowcaseActive) return
    this.meteorShowcaseActive = false
    this.meteorShowcaseLabel = ''
    this.commandPort().fire('setMeteorShowersFlag', 'showcase:off')
  }

  private jumpToMeteorTime(jd: number, showerCode: string, targetName: string): void {
    if (!Number.isFinite(jd) || jd <= 0) return
    this.closePanel(true)
    const displayLabel = targetName.trim().length > 0 ? targetName.trim() : showerCode
    this.activateMeteorShowcase(showerCode, displayLabel)
    this.callInteractive('setJD', jd.toString(), () => {
      this.refreshDockClock()
      this.syncSimulatedDateLabel(jd)
      const searchArg = showerCode.trim().length > 0
        ? `object|MeteorShower|${showerCode.trim()}`
        : (targetName.trim().length > 0 ? `object|MeteorShower|${targetName.trim()}` : '')
      if (searchArg.length > 0) {
        this.callInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
          this.applySelectedObject(response, false, '', true)
          if (!this.gyroStore.gyroscopeEnabled && response.found !== false) {
            this.callInteractive('moveToSelected', '', () => {
              this.callInteractive('setFOV', '74', () => {
                this.refreshState()
              })
            })
          } else {
            this.refreshState()
          }
        })
      } else {
        this.refreshState()
      }
    })
    const eventAtIso = new Date((jd - 2440587.5) * 86400000).toISOString()
    this.showLandingBanner(displayLabel, 'meteor_peak', showerCode, true, '', eventAtIso)
  }

  private simulateEclipseAtLocation(lat: number, lon: number, label: string, jd: number, target: string, isSolar: boolean): void {
    this.clearMeteorShowcase()
    // 首次进入试看时备份用户真实观测点，确保连续点选多个城市试看后仍能一键恢复原位置。
    if (!this.eclipsePreviewActive) {
      this.eclipsePreviewSavedLat = Number.isFinite(this.observerLatLive) ? this.observerLatLive : 39.9
      this.eclipsePreviewSavedLon = Number.isFinite(this.observerLonLive) ? this.observerLonLive : 116.4
      this.eclipsePreviewSavedAlt = Number.isFinite(this.locationPickerStore.locationPickerAltitude)
        ? this.locationPickerStore.locationPickerAltitude
        : 44
      this.eclipsePreviewSavedName = this.locationPickerStore.locationPickerName || ''
      this.eclipsePreviewSavedPlanet = this.sessionToolStore.observerPlanet || 'Earth'
    }
    this.eclipsePreviewActive = true
    this.eclipsePreviewLabel = label
    this.eclipsePreviewResetWasLocation = false
    this.closePanel(true)
    const safeLabel = label.replace(/\|/g, ' ').trim() || 'Eclipse Site'
    this.callInteractive('setObserverPlanet', `Earth|${lat}|${lon}|0|${safeLabel}`, () => {
      this.callInteractive('setJD', jd.toString(), () => {
        this.refreshDockClock()
        this.syncSimulatedDateLabel(jd)
        const searchArg = `object|Planet|${target}`
        this.callInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
          this.applySelectedObject(response, false, '', true)
          if (!this.gyroStore.gyroscopeEnabled && response.found !== false) {
            this.callInteractive('moveToSelected', '', () => {
              this.callInteractive('setFOV', isSolar ? '4.5' : '2.6', () => {
                this.refreshState()
              })
            })
          } else {
            this.refreshState()
          }
        })
      })
    })
    const eventAtIso = new Date((jd - 2440587.5) * 86400000).toISOString()
    this.showLandingBanner(safeLabel, 'eclipse_preview', target, true, '', eventAtIso)
  }

  private returnToNowFromLanding(): void {
    if (this.landingTimeResetConfirmed) {
      return
    }
    this.cancelSelectedObjectUiChange()
    const restoreLoc = this.eclipsePreviewActive
    const wasMeteorShowcase = this.meteorShowcaseActive
    this.clearMeteorShowcase()
    this.eclipsePreviewResetWasLocation = restoreLoc
    this.meteorShowcaseResetConfirmed = wasMeteorShowcase
    const finishTimeReset = (): void => {
      this.callInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
        this.timeCtl().resetRateToRealTime()
        this.landingBannerHasTimeShift = false
        this.landingTimeResetConfirmed = true
        this.landingBannerVisible = true
        this.refreshDockClock()
        this.refreshState()
        this.refreshSelectedObject()
        if (this.landingTimeResetTimer !== 0) {
          clearTimeout(this.landingTimeResetTimer)
        }
        this.landingTimeResetTimer = setTimeout(() => {
          this.landingTimeResetTimer = 0
          this.landingBannerVisible = false
          this.landingTimeResetConfirmed = false
          this.eclipsePreviewResetWasLocation = false
          this.meteorShowcaseResetConfirmed = false
        }, 1500) as number
      })
    }
    if (restoreLoc) {
      this.eclipsePreviewActive = false
      const planet = this.eclipsePreviewSavedPlanet.length > 0 ? this.eclipsePreviewSavedPlanet : 'Earth'
      const safeName = this.eclipsePreviewSavedName.replace(/\|/g, ' ').trim() || 'Observer'
      const payload = `${planet}|${this.eclipsePreviewSavedLat}|${this.eclipsePreviewSavedLon}|${Math.round(this.eclipsePreviewSavedAlt)}|${safeName}`
      this.callInteractive('setObserverPlanet', payload, () => {
        finishTimeReset()
      })
      return
    }
    finishTimeReset()
  }

  private toggleFindStarFromLanding(): void {
    if (!this.gyroStore.gyroscopeEnabled) this.syncEquatorialOffForGyro()
    this.gyroCtl().toggleGyroscope(!this.gyroStore.gyroscopeEnabled)
  }

  private openCalendarFromLanding(): void {
    const evId = this.landingBannerEventId
    const evAt = this.landingBannerEventAt
    this.landingBannerVisible = false
    if (evId.startsWith('satellite-pass-') || evId.startsWith('pass:')) {
      this.openSubPanel('satellites')
      return
    }
    if (evId.length > 0 && evAt.length > 0) {
      const route: Record<string, Object> = {
        'panel': 'calendar',
        'eventId': evId,
        'eventAt': evAt,
        'routeId': Date.now().toString()
      }
      AppStorage.setOrCreate('stellariumCardRoute', JSON.stringify(route))
    } else {
      this.openSubPanel('calendar')
    }
  }

  private previewReminderLanding(item: AstronomyReminderItem): void {
    const route: Record<string, Object> = {
      'panel': item.panel === 'satellites' && item.kind === 'satellite-pass' ? 'satellites' : 'sky',
      'eventId': item.eventId,
      'kind': item.kind,
      'target': item.target ?? '',
      'landingTitle': item.title,
      'landingSource': 'reminder',
      'routeId': Date.now().toString()
    }
    if (item.eventAt !== undefined && item.eventAt.length > 0) route['eventAt'] = item.eventAt
    if (item.jd !== undefined && Number.isFinite(item.jd) && item.jd > 0) route['jd'] = item.jd
    AppStorage.setOrCreate('stellariumCardRoute', JSON.stringify(route))
  }

  // 天象卡片点击路由：QAbility 写入 AppStorage('stellariumCardRoute')，此处消费并打开对应面板。
  private onCardRouteChanged(): void {
    this.consumeCardRoute()
  }

  private lastConsumedCardRouteId: string = ''

  private clearConsumedCardRoute(): void {
    clearPendingCardRoute()
    if (this.cardRoute.length > 0) {
      this.cardRoute = ''
    }
    if ((AppStorage.get<string>('stellariumCardRoute') ?? '').length > 0) {
      AppStorage.setOrCreate('stellariumCardRoute', '')
    }
  }

  private consumeCardRoute(): void {
    const directRoute = peekPendingCardRoute()
    const rawRoute = directRoute.length > 0
      ? directRoute
      : (this.cardRoute.length > 0 ? this.cardRoute : (AppStorage.get<string>('stellariumCardRoute') ?? ''))
    if (rawRoute.length === 0) return
    const nativeReady = isEngineReady()
    const readyNow = this.engineReady || this.splashGone || nativeReady
    const consentOk = this.cachedPrivacyConsent || hasCurrentPrivacyConsent()
    if (!readyNow || !consentOk) {
      hilog.info(0x0000, 'StellariumArkUI', '[push-route] defer rawLen=%{public}d engineReady=%{public}s splashGone=%{public}s nativeReady=%{public}s consent=%{public}s',
        rawRoute.length, String(this.engineReady), String(this.splashGone), String(nativeReady), String(consentOk))
      return
    }
    try {
      const route = JSON.parse(rawRoute) as Record<string, Object>
      const routeId = typeof route['routeId'] === 'string' ? String(route['routeId']).trim() : ''
      if (routeId.length > 0 && routeId === this.lastConsumedCardRouteId) {
        this.clearConsumedCardRoute()
        return
      }
      if (routeId.length > 0) {
        this.lastConsumedCardRouteId = routeId
      }
      const panel = String(route['panel'] ?? '').trim()
      const kind = typeof route['kind'] === 'string' ? String(route['kind']).trim() : ''
      const landingSource = typeof route['landingSource'] === 'string' ? String(route['landingSource']).trim() : ''
      // 小组件下线期间仅屏蔽桌面卡片路由，保留本地提醒 / 云端推送 / 天象日历内部跳转。
      if (!WIDGETS_FEATURE_ENABLED) {
        const isWidgetCardRoute = landingSource === 'card' ||
          (landingSource.length === 0 && panel !== 'calendar' && panel !== 'notification-settings' && kind !== 'satellite-pass')
        if (isWidgetCardRoute) {
          this.clearConsumedCardRoute()
          return
        }
      }
      hilog.info(0x0000, 'StellariumArkUI', '[push-route] consume panel=%{public}s kind=%{public}s source=%{public}s',
        panel, kind, landingSource)
      const rawTarget = typeof route['target'] === 'string' ? String(route['target']).trim() : ''
      const rawRoutePlanet = typeof route['observerPlanet'] === 'string' ? String(route['observerPlanet']).trim() : ''
      const isSunFocusRoute = rawRoutePlanet.toLowerCase() === 'sun'
      const target = rawTarget.length > 0 ? rawTarget : (isSunFocusRoute ? 'Sun' : '')
      const routePlanet = isSunFocusRoute ? 'Earth' : rawRoutePlanet
      const landingTitle = typeof route['landingTitle'] === 'string' ? String(route['landingTitle']).trim() : ''
      if (routePlanet.length > 0) {
        // 卡片显式携带星球视角时始终切换并立即同步刷新该星球桌面卡片缓存
        this.callInteractive('setObserverPlanet', routePlanet, () => {
          if (this.sessionToolStore) this.sessionToolStore.observerPlanet = routePlanet
          this.refreshState()
          if (this.scheduleCardSnapshotSync !== undefined) this.scheduleCardSnapshotSync(320)
        })
      } else if (this.scheduleCardSnapshotSync !== undefined) {
        this.scheduleCardSnapshotSync(450)
      }
      const rawJd = route['jd'] === undefined ? NaN : Number(route['jd'])
      const eventAtIso = typeof route['eventAt'] === 'string' ? String(route['eventAt']) : ''
      const eventAtMs = new Date(eventAtIso).getTime()
      const targetJd = Number.isFinite(rawJd) && rawJd > 0 ? rawJd
        : (Number.isFinite(eventAtMs) ? eventAtMs / 86400000 + 2440587.5 : NaN)

      // 扩展落地页：通知设置直达、星图直飞 / 找星（陀螺仪）、卫星过境直达目标卫星与过境时刻。
      if (panel === 'notification-settings') {
        this.clearConsumedCardRoute()
        this.pendingCalendarEvent = ''
        if (this.dismissLandingBanner !== undefined) this.dismissLandingBanner()
        this.configTab = -1
        this.openPanelFromCli('settings')
        return
      }
      const hasValidTargetJd = Number.isFinite(targetJd) && targetJd > 0
      if (panel === 'sky' || (panel === 'satellites' && kind === 'satellite-pass' && target.length > 0)) {
        this.clearConsumedCardRoute()
        this.pendingCalendarEvent = ''
        this.setPanel('', true, true)
        const eventId = typeof route['eventId'] === 'string' ? String(route['eventId']).trim() : ''
        const satMatch = /^(?:satellite-pass-|pass:)(\d+)(?:[-:]|$)/.exec(eventId)
        const satId = satMatch ? satMatch[1] : (/^\d+$/.test(target) ? target : '')
        const isSatelliteLanding = panel === 'satellites' || kind === 'satellite-pass'
        const cardinalAltAz = target === 'North' ? '180|18|0.8'
          : (target === 'East' ? '90|18|0.8'
            : (target === 'South' ? '0|18|0.8'
              : (target === 'West' ? '270|18|0.8' : '')))
        const searchArg = cardinalAltAz.length > 0 ? ''
          : ((isSatelliteLanding && satId.length > 0) ? `object|Satellite|${satId}` : target)
        if (isSatelliteLanding) {
          this.satelliteCtl().setSatelliteFlag('hints', true)
          if (this.satelliteStore !== undefined && !this.satelliteStore.satOrbitLines) {
            this.satelliteCtl().setSatelliteFlag('orbitLines', true)
          }
        } else if (kind === 'aurora-alert' && !this.layerStore.auroraEnabled) {
          this.layerStore.auroraEnabled = true
          this.commandPort().fire('setSkyDisplaySetting', 'auroraEnabled|1')
        }
        const focusTarget = (liveRisingHint: string): void => {
          if (searchArg.length > 0) {
            this.callInteractive('searchObject', searchArg, (response: StellariumBridgeResponse) => {
              this.applySelectedObject(response, false, '', true)
              // 若着陆横幅标题仍是纯 NORAD 编号（如桌面卡片路由 target=20580），回填本地化卫星名。
              if (isSatelliteLanding && landingTitle.length === 0 && typeof response.name === 'string' && response.name.trim().length > 0) {
                this.landingBannerTitle = '卫星过境 · ' + response.name.trim()
              }
              if (kind === 'find') {
                this.gyroCtl().toggleGyroscope(true)
                this.refreshState()
              } else {
                const gyroActive = this.gyroStore !== undefined && this.gyroStore.gyroscopeEnabled === true
                if (!gyroActive && response.found !== false) {
                  // 通知/卡片/日历天象落地主动把相关星体平滑居中聚焦到画面中心；不调用 setTracking(1)，
                  // 以保留鸿蒙版默认的「固定星体」（s_viewLock）在居中动画结束后自动锁定目标位置。
                  this.callInteractive('moveToSelected', '', () => {
                    if (isSatelliteLanding && response.aboveHorizon === false && this.flashHint !== undefined) {
                      this.flashHint(liveRisingHint.length > 0
                        ? liveRisingHint
                        : (I18n.getLanguage().startsWith('zh')
                          ? '该卫星当前位于地平线以下，可点击下方详情预演下次过境'
                          : 'Satellite is currently below the horizon; open details to preview its next pass'))
                    }
                    this.refreshState()
                  })
                } else {
                  // 若云端推送的目标星体（如 MPC 新收录亮彗星）暂不在本机星表中，自动回退打开天象日历并定位该事件
                  if (response.found === false && landingSource === 'push') {
                    const calendar = this.calendarCtl()
                    calendar.showMonthEvents()
                    this.calendarStore.selectedCategories = ['dynamic']
                    this.calendarStore.highlightOnly = false
                    this.calendarStore.searchQuery = ''
                    this.calendarStore.filterRevision += 1
                    const at = Number.isFinite(eventAtMs) ? eventAtMs : Date.now()
                    const date = new Date(at)
                    if (eventId.length > 0) {
                      this.pendingCalendarEvent = JSON.stringify({
                        eventId: eventId,
                        eventAt: at,
                        kind: kind,
                        target: target,
                        landingSource: 'push',
                        waitingRemote: true
                      })
                    }
                    calendar.loadMonth(date.getFullYear(), date.getMonth() + 1)
                    this.syncRemoteCalendarFeed(true)
                    this.openPanelFromCli('calendar')
                  }
                  this.refreshState()
                }
              }
            })
          } else if (cardinalAltAz.length > 0 && !(this.gyroStore !== undefined && this.gyroStore.gyroscopeEnabled === true)) {
            this.callNativeFire('moveToAltAz', cardinalAltAz)
            this.refreshState()
          } else {
            if (kind === 'find') this.gyroCtl().toggleGyroscope(true)
            this.refreshState()
          }
        }
        // 通知落地时间校验：
        // - 若通知对应的天象/卫星过境时效已过（超过宽限窗口），保持实时星空，不再把时间倒回过去，也不弹出「时间已更改」胶囊；
        // - 卫星过境在实时观测窗口内（正在过境中，或距升起 ≤ 15 分钟 / 距最高点 ≤ 20 分钟，完整覆盖提前 5/10/15 分钟提醒）
        //   或普通天象在 ±5 分钟内，保持真实实时星空，不改仿真时间、不弹「时间已更改」胶囊，并正常露出实时倒计时引导卡；
        // - 仅当需要跳往较远的未来预演时刻时才调用 setJD 并展示「时间已更改」胶囊。
        const isNotificationLanding = landingSource === 'reminder' || landingSource === 'push' ||
          (landingSource.length === 0 && isSatelliteLanding)
        const targetMs = Number.isFinite(eventAtMs)
          ? eventAtMs
          : (hasValidTargetJd ? (targetJd - 2440587.5) * 86400000 : NaN)
        const nowMs = Date.now()
        const deltaMs = Number.isFinite(targetMs) ? targetMs - nowMs : NaN
        const matchedSatPass = isSatelliteLanding
          ? this.calendarStore.events.find((ev: AstronomyCalendarEvent) =>
              ev.kind === 'satellite-pass' && (ev.id === eventId ||
                (satId.length > 0 && ev.satCatalogId === satId && Number.isFinite(targetMs) && Math.abs(ev.at - targetMs) < 3600000)))
          : undefined
        const satEndMs = matchedSatPass?.satEndAt
        const expiredGraceMs = isSatelliteLanding ? 10 * 60 * 1000 : 15 * 60 * 1000
        const notificationExpired = isNotificationLanding && (
          (satEndMs !== undefined && Number.isFinite(satEndMs) && nowMs > satEndMs + 2 * 60 * 1000) ||
          (satEndMs === undefined && Number.isFinite(deltaMs) && deltaMs < -expiredGraceMs)
        )
        const satInLiveWindow = isSatelliteLanding && !notificationExpired &&
          this.isSatellitePassInLiveWindow(nowMs, targetMs, matchedSatPass?.satStartAt, satEndMs)
        const nearLiveWindowMs = 5 * 60 * 1000
        const nearLiveNow = satInLiveWindow || (Number.isFinite(deltaMs) && Math.abs(deltaMs) < nearLiveWindowMs)
        const shouldShiftTime = hasValidTargetJd && !notificationExpired && !nearLiveNow
        const liveRisingHint = satInLiveWindow
          ? this.satelliteLiveRisingHint(nowMs, matchedSatPass?.satStartAt, targetMs)
          : ''
        const runSkyLanding = (): void => {
          if (shouldShiftTime) {
            // 直接跳转至事件时刻，不做缓慢的时间旋转动画，随后立即选中并平滑居中目标星体。
            this.callInteractive('setJD', targetJd.toString(), () => {
              if (this.refreshDockClock !== undefined) this.refreshDockClock()
              if (this.syncSimulatedDateLabel !== undefined) this.syncSimulatedDateLabel(targetJd)
              focusTarget('')
            })
          } else {
            if (notificationExpired && this.flashHint !== undefined) {
              this.flashHint(I18n.getLanguage().startsWith('zh')
                ? '该提醒事件已过，当前显示实时星空'
                : 'This reminder has passed; showing live sky')
            }
            if (this.landingBannerHasTimeShift) {
              this.landingBannerHasTimeShift = false
              this.callInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
                this.timeCtl().resetRateToRealTime()
                if (this.refreshDockClock !== undefined) this.refreshDockClock()
                focusTarget(liveRisingHint)
              })
            } else {
              focusTarget(liveRisingHint)
            }
          }
        }
        const targetPlanet = typeof route['observerPlanet'] === 'string' ? String(route['observerPlanet']).trim() : ''
        const currentPlanet = this.sessionToolStore !== undefined ? (this.sessionToolStore.observerPlanet?.trim() || 'Earth') : 'Earth'
        if (targetPlanet.length > 0 && targetPlanet.toLowerCase() !== currentPlanet.toLowerCase()) {
          this.callInteractive('setObserverPlanet', targetPlanet, () => {
            if (this.sessionToolStore !== undefined) {
              this.sessionToolStore.observerPlanet = targetPlanet
            }
            runSkyLanding()
          })
        } else {
          runSkyLanding()
        }
        if (this.showLandingBanner !== undefined) {
          const fallbackTitle = landingTitle.length > 0
            ? landingTitle
            : (isSatelliteLanding ? ('卫星过境 · ' + target) : target)
          this.showLandingBanner(
            fallbackTitle,
            landingSource.length > 0 ? landingSource : (isSatelliteLanding ? 'reminder' : 'card'),
            target,
            shouldShiftTime,
            eventId,
            eventAtIso
          )
        }
        if (satInLiveWindow) {
          this.handleSatelliteLandingLiveView(eventId, satId, targetMs, landingSource)
        }
        return
      }

      if (!isCliPanelName(panel)) {
        this.clearConsumedCardRoute()
        return
      }
      this.clearConsumedCardRoute()
      const tab = route['tab'] === undefined ? NaN : Number(String(route['tab']))
      this.pendingCalendarEvent = ''
      if (panel === 'calendar') {
        const at = eventAtMs
        const id = typeof route['eventId'] === 'string' ? String(route['eventId']).trim() : ''
        const calendar = this.calendarCtl()
        calendar.showMonthEvents()
        if (id.length > 0 && Number.isFinite(at)) {
          const date = new Date(at)
          this.pendingCalendarEvent = JSON.stringify({
            eventId: id,
            eventAt: at,
            kind: kind,
            target: target,
            landingSource: landingSource,
            waitingRemote: landingSource === 'push'
          })
          calendar.loadMonth(date.getFullYear(), date.getMonth() + 1)
        } else if (landingSource === 'push') {
          const now = new Date()
          calendar.loadMonth(now.getFullYear(), now.getMonth() + 1)
        } else if (id.length > 0 || route['eventAt'] !== undefined) {
          this.calendarStore.actionMessage = I18n.getLanguage().startsWith('zh')
            ? '通知缺少有效事件信息，请查看天象列表。' : 'This notification has incomplete event details. Please check the event list.'
        }
        if (landingSource === 'push') {
          if (kind === 'spaceflight' || kind === 'rocket') {
            this.calendarStore.selectedCategories = ['rocket']
            this.calendarStore.highlightOnly = false
            this.calendarStore.searchQuery = ''
            this.calendarStore.filterRevision += 1
          } else if (kind === 'comet-alert' || kind === 'aurora-alert' || kind === 'transient') {
            this.calendarStore.selectedCategories = ['dynamic']
            this.calendarStore.highlightOnly = false
            this.calendarStore.searchQuery = ''
            this.calendarStore.filterRevision += 1
          } else if (kind === 'meteor-peak') {
            this.calendarStore.selectedCategories = ['meteor']
            this.calendarStore.highlightOnly = false
            this.calendarStore.searchQuery = ''
            this.calendarStore.filterRevision += 1
          }
          this.syncRemoteCalendarFeed(true)
          if (landingTitle.length > 0) {
            this.flashHint(landingTitle)
          }
        }
      }
      if (panel === 'astro') {
        const posMode = route['positionMode'] === undefined ? NaN : Number(String(route['positionMode']))
        const targetGroup = (tab === 0 || tab === 1 || tab === 6) ? 1 : ((tab === 3 || tab === 7 || tab === 8) ? 2 : 0)
        if (Number.isInteger(posMode) && posMode >= 0 && posMode <= 2) {
          this.astroStore.positionMode = posMode
        }
        if (Number.isInteger(tab) && tab >= 0 && tab <= 9) {
          this.astroStore.astroTab = tab
          this.astroStore.astroGroup = targetGroup
        }
        this.openPanelFromCli(panel)
        const applyAstroRoute = (): void => {
          if (Number.isInteger(posMode) && posMode >= 0 && posMode <= 2) {
            this.astroStore.positionMode = posMode
          }
          if (Number.isInteger(tab) && tab >= 0 && tab <= 9) {
            this.astroStore.astroTab = tab
            this.astroStore.astroGroup = targetGroup
            this.astroCalcCtl().selectAstroTab(tab)
          }
          if (posMode === 1) {
            this.astroCalcCtl().loadHeliocentricPositions()
          }
        }
        if (Number.isFinite(targetJd) && targetJd > 0) {
          this.timeTransitionCtl().animate(targetJd, landingTitle.length > 0 ? landingTitle : '太阳系日心轨盘', () => {
            setTimeout(applyAstroRoute, 200)
          })
        } else {
          setTimeout(applyAstroRoute, 260)
        }
      } else {
        this.openPanelFromCli(panel)
      }
    } catch (error) {
      this.clearConsumedCardRoute()
      hilog.warn(0x0000, 'StellariumArkUI', '[form-route] ignored malformed route: %{public}s', String(error))
    }
  }

  private onSharedLocationChanged(): void {
    this.consumeSharedLocation()
  }

  private onObservingShareUriChanged(): void {
    this.consumeObservingShareUri()
  }

  // App Linking / 深链 → 星象仪：消费 QAbility 写入的观测列表分享链接，
  // 切到观测列表面板并合并导入其中的目标；冷启动时等引擎与隐私就绪再消费。
  private consumeObservingShareUri(): void {
    if (this.observingShareUri.length === 0 || !this.engineReady || !hasCurrentPrivacyConsent()) return
    const raw = this.observingShareUri
    AppStorage.setOrCreate('stellariumObservingShareUri', '')
    let uri = ''
    try {
      const route = JSON.parse(raw) as Record<string, Object>
      if (typeof route['uri'] === 'string') {
        uri = String(route['uri']).trim()
      }
    } catch (_e) {
      uri = raw.trim()
    }
    if (uri.length === 0) return
    const focusTarget = parseObservingFocusLink(uri)
    if (focusTarget !== null) {
      this.setPanel('', true, false)
      const nowJd = Date.now() / 86400000.0 + 2440587.5
      const focusNow = (): void => {
        this.searchObject(focusTarget.query)
        this.flashHint(I18n.format('obj_share_focus_toast', [focusTarget.displayName]))
      }
      const hasRemoteSimTime = focusTarget.jd > 2000000 &&
        Math.abs(focusTarget.jd - nowJd) * 86400.0 > 120.0
      if (hasRemoteSimTime) {
        const targetJd = focusTarget.jd
        this.callInteractive('setJD', targetJd.toString(), () => {
          this.refreshDockClock()
          this.syncSimulatedDateLabel(targetJd)
          focusNow()
        })
        const eventAtIso = new Date((targetJd - 2440587.5) * 86400000).toISOString()
        this.showLandingBanner(focusTarget.displayName, 'share_focus', focusTarget.query, true, '', eventAtIso)
      } else {
        // 发送端处于实时星空：先收起旧的「时间已更改」胶囊；若接收端自身停在模拟时间，静默对齐回实时。
        const receiverWasShifted = this.landingBannerHasTimeShift ||
          (Number.isFinite(this.lastSimulationJd) && this.lastSimulationJd > 2000000 &&
            Math.abs(this.lastSimulationJd - nowJd) * 86400.0 > 120.0)
        this.dismissLandingBanner()
        this.landingBannerHasTimeShift = false
        if (receiverWasShifted) {
          this.callInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
            this.timeCtl().resetRateToRealTime()
            this.refreshDockClock()
            focusNow()
          })
        } else {
          focusNow()
        }
      }
      return
    }
    this.openPanelFromCli('observing')
    this.applyObservingImportText(uri, 'merge')
  }

  // 地图 → 星象仪：消费 QAbility 解析出的观测点，直接切到地球并注入星图。
  // 与卡片路由一样，冷启动时若引擎/隐私门禁未就绪则保留 payload，待引擎就绪后再消费。
  private consumeSharedLocation(): void {
    if (this.sharedLocation.length === 0 || !this.engineReady || !hasCurrentPrivacyConsent()) return
    // 上一次观测点命令仍在桥队列里时 setLocation 会拒绝新请求；保留 payload
    // 短暂重试，避免分享的坐标被静默丢弃。
    if (this.sessionToolStore.observerPlanetPending) {
      if (this.sharedLocationRetries >= 8) {
        this.sharedLocationRetries = 0
        AppStorage.setOrCreate('stellariumLocationShare', '')
        this.flashHint(I18n.t('loc_share_busy'))
        return
      }
      this.sharedLocationRetries += 1
      if (this.sharedLocationRetryTimer >= 0) clearTimeout(this.sharedLocationRetryTimer)
      this.sharedLocationRetryTimer = setTimeout(() => {
        this.sharedLocationRetryTimer = -1
        this.consumeSharedLocation()
      }, 350) as number
      return
    }
    this.sharedLocationRetries = 0
    if (this.sharedLocationRetryTimer >= 0) {
      clearTimeout(this.sharedLocationRetryTimer)
      this.sharedLocationRetryTimer = -1
    }
    const raw = this.sharedLocation
    AppStorage.setOrCreate('stellariumLocationShare', '')
    try {
      const route = JSON.parse(raw) as Record<string, Object>
      if (route['ok'] === false) {
        this.flashHint(I18n.t('loc_share_unrecognized'))
        return
      }
      const latitude = Number(route['latitude'])
      const longitude = Number(route['longitude'])
      if (!Number.isFinite(latitude) || !Number.isFinite(longitude) ||
        latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
        this.flashHint(I18n.t('loc_share_unrecognized'))
        return
      }
      const rawName = typeof route['name'] === 'string' ? String(route['name']).trim() : ''
      const name = rawName.length > 0 ? rawName : I18n.t('loc_shared_point')
      const rawAltitude = Number(route['altitude'])
      const altitude = Number.isFinite(rawAltitude) ? rawAltitude : 0
      this.locationMapFullscreen = false
      this.setPanel('', true, true)
      // setLocation 的桥命令同时携带目标星球；若当前停在外星观测点，
      // 这一条命令会把观测星球切回地球并应用分享坐标。
      this.locationCtl().setLocation(name, latitude, longitude, altitude, 'Earth', false, 'share')
      setTimeout(() => { this.scheduleSpacetimeCultureSuggest('location') }, 450)
    } catch (error) {
      this.flashHint(I18n.t('loc_share_unrecognized'))
    }
  }

  // 分享大弹窗入口：路线规划统一交给系统，查看地点保留花瓣/百度适配和 geo 系统出口。
  private openLocationSharePanel(name: string, latitude: number, longitude: number): void {
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return
    this.mapActionPickerApps = loadMapApps()
    this.mapActionName = this.locationMapLabel(name)
    this.mapActionLatitude = latitude
    this.mapActionLongitude = longitude
    this.mapActionPickerOpen = true
  }

  private mapViewApps(): MapAppEntry[] {
    return this.mapActionPickerApps.filter((app: MapAppEntry) => app.installed)
  }

  // 规划路线：系统 startAbilityByType('navigation', sceneType: 1) 统一应用选择。
  private launchRoutePlanningSystemPanel(): void {
    const name = this.mapActionName
    const latitude = this.mapActionLatitude
    const longitude = this.mapActionLongitude
    this.mapActionPickerOpen = false
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return
    const gcj = wgs84ToGcj02Point(latitude, longitude)
    const wantParam: Record<string, Object> = {
      'sceneType': 1,
      'destinationName': name,
      'destinationLatitude': gcj[0],
      'destinationLongitude': gcj[1],
      'vehicleType': 0
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const abilityStartCallback: common.AbilityStartCallback = {
      onError: (code: number, callbackName: string, message: string): void => {
        hilog.warn(0x0000, 'StellariumArkUI',
          `[location-map] navigation panel failed: ${code} ${callbackName} ${message}`)
        this.flashHint(I18n.t('loc_map_unavailable'))
      }
    }
    context.startAbilityByType('navigation', wantParam, abilityStartCallback).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[location-map] opened system route-planning app panel')
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] navigation panel unavailable: ${error.message}`)
      this.flashHint(I18n.t('loc_map_unavailable'))
    })
  }

  private launchPlaceAction(vendor: string): void {
    const name = this.mapActionName
    const latitude = this.mapActionLatitude
    const longitude = this.mapActionLongitude
    this.mapActionPickerOpen = false
    if (vendor === 'petal') this.openPlaceInPetalMaps(name, latitude, longitude)
    else if (vendor === 'baidu') this.openPlaceInBaiduMaps(name, latitude, longitude)
    else if (vendor === 'other') this.openPlaceInOtherMaps(name, latitude, longitude)
  }

  private petalCoordinateAllowed(latitude: number, longitude: number): boolean {
    if (Number.isFinite(latitude) && Number.isFinite(longitude) &&
      latitude >= -85.2 && latitude <= 85.2 && longitude >= -180 && longitude <= 180) return true
    this.flashHint(I18n.t('loc_map_unavailable'))
    return false
  }

  private openPlaceInPetalMaps(name: string, latitude: number, longitude: number): void {
    if (!this.petalCoordinateAllowed(latitude, longitude)) return
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    petalMaps.openMapPoiDetail(context, {
      destinationPosition: { latitude: latitude, longitude: longitude },
      destinationName: name,
      coordinateType: mapCommon.CoordinateType.WGS84
    }).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', '[location-map] opened Petal Maps place details')
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] Petal Maps place details unavailable: ${error.message}`)
      this.flashHint(I18n.t('loc_map_unavailable'))
    })
  }

  // 百度：GCJ-02 + coord_type=gcj02。
  private openPlaceInBaiduMaps(name: string, latitude: number, longitude: number): void {
    const gcj = wgs84ToGcj02Point(latitude, longitude)
    const uri = 'baidumap://map/marker?location=' + gcj[0] + ',' + gcj[1] +
      '&title=' + encodeURIComponent(name) + '&content=' + encodeURIComponent(name) +
      '&coord_type=gcj02&src=skyinstrument'
    this.openMapDeepLink(uri, 'Baidu Maps place details')
  }

  // 其他支持 geo: 的应用：标准 geo URI（RFC 5870，WGS84），由系统选择打开方式。
  // 花瓣地图不会解码 q 参数标签中的百分号编码，编码后的中文会原样显示成
  // “%E5%BD%93...”，因此标签直接使用未编码文本，只折叠换行/制表符。
  private openPlaceInOtherMaps(name: string, latitude: number, longitude: number): void {
    const point = latitude + ',' + longitude
    const label = name.replace(/[\r\n\t]+/g, ' ').trim()
    const uri = 'geo:' + point + '?q=' + point + (label.length > 0 ? '(' + label + ')' : '')
    this.openMapDeepLink(uri, 'system place chooser')
  }

  private openMapDeepLink(uri: string, tag: string): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    context.startAbility({
      action: 'ohos.want.action.viewData',
      uri: uri
    }).then((): void => {
      hilog.info(0x0000, 'StellariumArkUI', `[location-map] opened ${tag}`)
    }).catch((error: Error): void => {
      hilog.warn(0x0000, 'StellariumArkUI', `[location-map] ${tag} unavailable: ${error.message}`)
      this.flashHint(I18n.t('loc_map_unavailable'))
    })
  }

  private locationMapLabel(name: string): string {
    const trimmed = name.trim()
    if (trimmed.length > 0 && trimmed !== I18n.t('loc_shared_point') &&
      trimmed !== I18n.t('custom_location')) return trimmed
    return I18n.t('loc_shared_point')
  }

  // 红光手电：纯红全屏叠层 + 可调窗口亮度 + 屏幕常亮；关闭时恢复系统亮度。
  // 亮度写入串行化，避免快速开关/拖动滑块时旧请求最后落地。
  private setRedLight(enabled: boolean): void {
    if (this.redLightOn === enabled) return
    this.redLightOn = enabled
    if (!enabled && this.redLightBrightnessTimer >= 0) {
      clearTimeout(this.redLightBrightnessTimer)
      this.redLightBrightnessTimer = -1
    }
    this.redLightWindowChain = this.redLightWindowChain
      .then(() => this.applyRedLightWindow(enabled))
      .catch((error: Error): void => {
        hilog.warn(0x0000, 'StellariumArkUI', `[red-light] window update failed: ${error.message}`)
      })
  }

  private changeRedLightBrightness(value: number, mode: SliderChangeMode): void {
    this.redLightBrightness = Math.max(0.05, Math.min(1.0, value))
    if (this.redLightOn) this.scheduleRedLightBrightness()
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.saveRedLightBrightness()
  }

  // 拖动时以约 30 ms 合并一次窗口亮度写入，避免每帧都跨线程设置亮度。
  private scheduleRedLightBrightness(): void {
    if (!this.redLightOn || this.redLightBrightnessTimer >= 0) return
    this.redLightBrightnessTimer = setTimeout(() => {
      this.redLightBrightnessTimer = -1
      if (!this.redLightOn) return
      this.redLightWindowChain = this.redLightWindowChain
        .then(() => this.applyRedLightBrightness())
        .catch((error: Error): void => {
          hilog.warn(0x0000, 'StellariumArkUI', `[red-light] brightness update failed: ${error.message}`)
        })
    }, 32) as number
  }

  private async applyRedLightBrightness(): Promise<void> {
    if (!this.redLightOn) return
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const win = await window.getLastWindow(context)
    await win.setWindowBrightness(this.redLightBrightness)
  }

  private async applyRedLightWindow(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    const win = await window.getLastWindow(context)
    await win.setWindowBrightness(enabled ? this.redLightBrightness : -1.0)
    await win.setWindowKeepScreenOn(enabled)
  }

  // 协作会话分享：把会话信封落盘到 cacheDir 后拉起系统分享。
  private shareCollaborationSession(json: string): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const path = context.cacheDir + '/stellarium-observation-handoff-' + Date.now().toString() + '.json'
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE)
      const encoder = new util.TextEncoder('utf-8')
      const bytes = encoder.encodeInto(json)
      fileIo.writeSync(file.fd, bytes.buffer)
      fileIo.closeSync(file)
      shareFile(this.hostMediaPort, this.hostPlatformPort, path, utd.UniformDataType.PLAIN_TEXT,
        I18n.t('session_share'), I18n.t('session_share_description'), 'session-share',
        { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout })
    } catch (error) {
      hilog.error(0x0000, 'StellariumArkUI', 'Session share failed: %{public}s', String(error))
      this.flashHint(I18n.t('m_session_export_failed'))
    }
  }

  // 导出配置并落盘后拉起系统分享。
  private shareConfigBackup(): void {
    this.callNativeWhenReady('exportConfig', '', (r: StellariumBridgeResponse) => {
      const resp = r as ExportConfigResponse
      const content = resp.ok === true ? (resp.content ?? '') : ''
      if (content.length === 0) {
        this.flashHint(I18n.t('config_export_failed'))
        return
      }
      try {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext
        const path = context.cacheDir + '/stellarium-config-backup-' + Date.now().toString() + '.json'
        const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE)
        const encoder = new util.TextEncoder('utf-8')
        const bytes = encoder.encodeInto(content)
        fileIo.writeSync(file.fd, bytes.buffer)
        fileIo.closeSync(file)
        shareFile(this.hostMediaPort, this.hostPlatformPort, path, utd.UniformDataType.PLAIN_TEXT,
          I18n.t('config_share'), I18n.t('config_share_description'), 'config-share',
          { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout })
      } catch (error) {
        hilog.error(0x0000, 'StellariumArkUI', 'Config share failed: %{public}s', String(error))
        this.flashHint(I18n.t('config_export_failed'))
      }
    })
  }

  // 恢复默认 TLE 来源前先确认。
  private confirmRestoreSatelliteSources(): void {    this.getUIContext().showAlertDialog({
      title: I18n.t('sat_source_restore_title'),
      message: I18n.t('sat_source_restore_message'),
      primaryButton: { value: I18n.t('sat_source_cancel'), action: () => {} },
      secondaryButton: { value: I18n.t('sat_source_restore'), action: () => { this.satelliteCtl().restoreSatelliteSources() } }
    })
  }

  private setPanel(panel: string, preserveHistory: boolean = false, forceVisible: boolean = false, routeDirection: number = 0): void {
    if ((!AR_FEATURE_ENABLED && panel === 'ar') || (!WIDGETS_FEATURE_ENABLED && panel === 'widgets')) {
      return
    }
    if (!preserveHistory) {
      this.panelNavigationStack = []
      this.panelNavigationDepth = 0
    }
    // “应用配置”由“设置”；保留旧面板名兼容历史命令和书签。
    if (panel === 'config') panel = 'settings'
    // 天体详情是跨设备的独立浮动卡片，不再打开第二个“对象”面板。
    if (panel === 'object') {
      this.toggleObjectInspector()
      return
    }
    // 插件管理和设置共用同一套界面，直达入口只负责选中对应标签。
    if (panel === 'pluginManager') {
      this.configTab = 6
      panel = 'settings'
    } else if (panel === 'settings' && ((this.configTab >= 4 && this.configTab <= 6) || (this.activePanel === 'more' && routeDirection >= 0))) {
      this.configTab = -1
    }
    if (panel === 'polarScope') {
      this.polarScopeCtl().enterPolarScope()
      return
    }
    const currentPanel = this.activePanel
    const resolvedRouteDirection = routeDirection === 0
      ? inferredPanelRouteDirection(currentPanel, panel)
      : (routeDirection < 0 ? -1 : 1)
    hilog.info(0x0000, 'StellariumArkUI', 'setPanel ' + panel)
    const nextVisible = panel.length === 0 ? false : (forceVisible ? true : (this.activePanel === panel ? !this.panelVisible : true))
    // 观测列表页签不持久化：每次打开面板回到默认「观测列表」。
    if (panel === 'observing' && nextVisible) this.obsListStore.setActiveTab('list')
    // 面板可能在上次会话结束时保持挂载，aboutToAppear 不会再触发；每次打开
    // 位置/图层页都重新回读引擎中的大气参数，确保手动行与“当前大气模型”一致。
    if (nextVisible && (panel === 'place' || panel === 'layers')) this.loadAtmosphereParams()
    this.panelDragging = false
    this.panelScrolling = false
    this.panelTouching = false
    this.timeWheelTouchPending = false
    this.timeWheelTouchDragging = false
    // 时间面板首帧必须已经是当前模拟时间：用缓存的 JD 预填时间轮与手动时间，
    // 不要等面板动画后的 125ms 轮询（否则会先闪一下旧日期/空刻度）。
    if (panel === 'time' && nextVisible) this.prepareTimePanel()
    // 快捷面板保留用户的长/短限位状态（关闭再打开不重置 expanded），仅清零临时阻尼偏移。
    if (panel === 'quick' && nextVisible) {
      this.resetQuickDampingImmediate()
    }
    // 手机端“更多功能”默认以加高高度打开；从它进入的子面板沿用当前高度，
    // 其他入口仍回到标准 0.6。
    const preserveMorePanelHeight = this.panelVisible && panelRouteRoot(currentPanel) === 'more' &&
      panelRouteRoot(panel) === 'more'
    if (nextVisible) {
      if (panel === 'more') {
        this.compactPanelSnapRatio = 0.9
      } else if (!preserveMorePanelHeight) {
        this.compactPanelSnapRatio = 0.6
      }
      this.compactPanelDragOffsetY = 0
      this.expandedPanelDragOffsetY = 0
    }
    const switchingPanel = this.panelVisible && nextVisible && this.activePanel !== panel
    this.panelRouteDirection = resolvedRouteDirection
    if (switchingPanel) {
      hilog.info(0x0000, 'StellariumArkUI', '[panel-transition] direction=%{public}d from=%{public}s to=%{public}s',
        resolvedRouteDirection, currentPanel, panel)
    }
    const routeSerial = nextVisible ? this.beginPanelRouteTransition(switchingPanel) : 0
    // 菜单面板与展开态大星体详情卡保持独立、不互斥：打开或切换菜单面板时保留当前详情卡展开状态。
    this.timeCtl().stopPanelTimers()
    this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
    this.polarScopeCtl().stopPolarScopeTimer()
    this.astroCalcCtl().stopAstroCalcContextTimer()
    this.telescopeCtl().stopTelescopeLivePosition(false)
    if (!nextVisible) {
      this.saveCurrentDockPanelMemory()
      this.schedulePanelDataLoad(panel, false)
      const closeSerial = ++this.panelContentKey
      const closeDirection = this.panelRouteDirection
      this.getUIContext().animateTo({ duration: 170, curve: Curve.EaseIn, onFinish: () => {
        if (this.panelContentKey !== closeSerial) return
        if (panel.length === 0) this.activePanel = ''
        this.panelVisible = false
        this.panelRouteOpacity = 1
        this.panelRouteOffsetX = 0
        this.panelPresentationOpacity = 1
        this.panelPresentationOffsetY = 0
        if (panel === 'object') {
          this.fullInspectorRequested = false
        }
        this.publishUiPanelState()
      } }, () => {
        this.panelRouteOpacity = 0
        this.panelRouteOffsetX = -closeDirection * 18
        this.panelPresentationOpacity = 0
        this.panelPresentationOffsetY = this.isExpandedLayout ? 0 : 18
      })
      this.scheduleSelectedObjectForUiChange(220)
      return
    }
    if (switchingPanel) {
      const direction = this.panelRouteDirection
      this.schedulePanelDataLoad(panel, false)
      this.getUIContext().animateTo({ duration: 145, curve: Curve.EaseIn, onFinish: () => {
        if (this.panelContentKey !== routeSerial) return
        if (this.pendingClearCalendarSelection && panel !== 'calendar') {
          this.pendingClearCalendarSelection = false
          this.calendarCtl().showMonthEvents()
        }
        this.activePanel = panel
        this.panelVisible = true
        // 与新面板同帧提交返回栈深度，避免顶栏左箭头在旧页面淡出期间提前弹出或提前消失。
        this.panelNavigationDepth = this.panelNavigationStack.length
        this.panelRouteOpacity = 0
        this.panelRouteOffsetX = direction * 10
        this.resetPanelIdle()
        this.schedulePanelDataLoad(panel, true)
        this.scheduleSelectedObjectForUiChange(380)
        this.publishUiPanelState()
        this.finishPanelRouteTransition(routeSerial)
      } }, () => {
        if (this.panelContentKey !== routeSerial) return
        this.panelRouteOpacity = 0
        this.panelRouteOffsetX = -direction * 18
      })
      return
    }
    if (this.pendingClearCalendarSelection && panel !== 'calendar') {
      this.pendingClearCalendarSelection = false
      this.calendarCtl().showMonthEvents()
    }
    this.activePanel = panel
    this.panelVisible = true
    this.panelNavigationDepth = this.panelNavigationStack.length
    this.resetPanelIdle()
    this.schedulePanelDataLoad(panel, true)
    this.scheduleSelectedObjectForUiChange(380)
    this.publishUiPanelState()
    this.finishPanelRouteTransition(routeSerial)
  }

  // 无线控制：同步或应用 RemoteControl 插件状态（http://<平板IP>:<端口>，强制密钥鉴权）。
  private updateRemoteControlFromReply(reply: StellariumBridgeResponse): void {
    this.remoteControlEnabled = reply.enabled === true
    if (typeof reply.port === 'number' && reply.port > 0 && reply.port < 65536) {
      this.remoteControlPort = String(Math.round(reply.port))
    }
    if (typeof reply.password === 'string') {
      this.remoteControlPassword = reply.password
    }
    this.remoteControlCors = reply.enableCors === true
    const url = typeof reply.url === 'string' ? reply.url : ''
    this.remoteControlUrl = url
    if (this.remoteControlEnabled) {
      this.remoteControlStatus = url.length > 0
        ? '浏览器访问 ' + url + '（登录密码填访问密钥，用户名留空或任意填写）；API 清单：' + url + '/api/info'
        : '服务已开启，但暂未获取到 Wi-Fi 局域网 IP，请连接 Wi-Fi 后重试'
    } else {
      this.remoteControlStatus = '服务已关闭'
    }
  }

  private syncRemoteControlState(): void {
    const serial = ++this.remoteControlRequestSerial
    this.callLongRunningInteractive(
      'getRemoteControlState',
      '',
      (reply: StellariumBridgeResponse) => {
        if (serial !== this.remoteControlRequestSerial) return
        this.updateRemoteControlFromReply(reply)
      },
      undefined,
      undefined,
      25,
      (): boolean => serial !== this.remoteControlRequestSerial
    )
  }

  private applyRemoteControl(enabled: boolean, regeneratePassword: boolean = false, successHint: string = ''): void {
    const port = Number(this.remoteControlPort.trim())
    const portText = Number.isFinite(port) && port > 0 && port < 65536 ? String(Math.round(port)) : '8090'
    const passwordText = this.remoteControlPassword.replace(/\|/g, '').trim()
    const payload = (enabled ? '1' : '0') + '|0.0.0.0|' + portText + '|' + passwordText + '|' +
      (this.remoteControlCors ? '1' : '0') + '|*|' + (regeneratePassword ? '1' : '0')
    const serial = ++this.remoteControlRequestSerial
    this.remoteControlStatus = enabled ? '正在启动无线控制服务…' : '正在关闭无线控制服务…'
    this.callLongRunningInteractive(
      'setRemoteControl',
      payload,
      (reply: StellariumBridgeResponse) => {
        if (serial !== this.remoteControlRequestSerial) return
        this.updateRemoteControlFromReply(reply)
        if (regeneratePassword) {
          this.flashHint('已生成新的访问密钥')
        } else if (successHint.length > 0) {
          this.flashHint(successHint)
        }
      },
      (reply: StellariumBridgeResponse) => {
        if (serial !== this.remoteControlRequestSerial) return
        this.remoteControlEnabled = false
        this.remoteControlStatus = '开启失败：' + (reply.error ?? '未知错误')
      },
      undefined,
      30,
      (): boolean => serial !== this.remoteControlRequestSerial
    )
  }

  private schedulePanelDataLoad(panel: string, visible: boolean): void {
    if (this.panelDataLoadTimer >= 0) {
      clearTimeout(this.panelDataLoadTimer)
      this.panelDataLoadTimer = -1
    }
    if (!visible) return
    this.panelDataLoadTimer = setTimeout(() => {
      this.panelDataLoadTimer = -1
      if (!this.panelVisible || this.activePanel !== panel) return
      this.skyCultureCtl().syncSkyCultureTimeFollowTimer()
      this.polarScopeCtl().syncPolarScopeTimer()
      if (panel === 'place') {
        // getTonightEvents 是同步桥调用（约 10 次升落搜索），放到面板进场动画之后再算，
        // 否则会在打开「位置」页的瞬间掉帧；10 分钟内的重复打开由 store 的 TTL 缓存短路。
        setTimeout(() => { this.sessionToolStore.refreshTonight() }, 320)
      }
      if (panel === 'observing' && !this.wutStore.wutHasResult && !this.wutStore.wutLoading) {
        this.wutStore.loadWutTargets()
      }
      if (panel === 'search') {
        this.catalogStore.loadObjectCatalogCategories(this.languageStore.languageRefreshSerial)
        if (this.searchStore.categoryObjects.length === 0) this.searchStore.loadCategoryObjects(this.searchStore.searchCategory)
        this.ensureCalendarPreviewLoaded()
      }
      if (panel === 'settings') {
        this.syncRemoteControlState()
      }
      if (panel === 'time') {
        this.timeStore.loadTimeExtras()
        this.pluginFeatureCtl().ensurePluginLoaded('EquationOfTime', () => { this.equationOfTimeStore.loadEquationOfTime() })
        this.timeCtl().startPanelTimers()
      }
      if (panel === 'calendar' && !this.calendarStore.loading) {
        this.refreshState()
        void this.notificationCtl().refreshStatus()
        const activePlanet = this.sessionToolStore.observerPlanet?.trim() || 'Earth'
        if (!this.calendarStore.loaded || this.calendarStore.observerPlanet.toLowerCase() !== activePlanet.toLowerCase()) {
          this.satelliteCalendarDirty = false
          this.calendarCtl().reload()
        } else if (this.satelliteCalendarDirty) {
          this.satelliteCalendarDirty = false
          this.calendarCtl().refreshSatellitePasses()
        }
      } else if (WIDGETS_FEATURE_ENABLED && panel === 'widgets') {
        this.refreshState()
        void this.notificationCtl().refreshStatus()
      }
      if (panel === 'astro') {
        this.publishAstroPanelState()
        this.astroCalcCtl().loadAstroTab(this.astroStore.astroTab)
      } else if (panel === 'layers') {
        this.refreshState()
        if (this.viewTab === 4) this.layerViewStore.loadLandscapeList()
      } else if (AR_FEATURE_ENABLED && panel === 'ar') {
        this.arCtl().loadCapabilities()
      } else if (panel === 'settings') {
        this.refreshState()
        this.catalogStore.loadCatalogHealth()
        this.settingsCtl().loadConfigurationSettings()
        if (this.configTab === -1) void this.notificationCtl().refreshStatus()
        if (this.configTab === 6) this.pluginStore.loadPluginList()
      } else if (panel === 'place') {
        this.refreshState()
        this.sessionToolStore.loadPlanetList()
        this.locationPickerStore.loadObserverInfo()
        this.locationStore.loadSavedLocations()
      } else if (panel === 'catalogs') {
        // 离线与在线模式都加载：面板统一显示 9 级星表（引擎 checked 状态为准，桥不可用回退静态快照）。
        this.catalogStore.loadStarCatalogs()
      } else if (panel === 'bookmarks') {
        this.bookmarkStore.loadBookmarks()
      } else if (panel === 'oculars') {
        this.pluginFeatureCtl().ensurePluginLoaded('Oculars', () => { this.telescopeStore.loadOculars(false) })
      } else if (panel === 'mosaicCamera') {
      this.pluginFeatureCtl().ensurePluginLoaded('MosaicCamera', () => { this.mosaicStore.loadMosaicCamera() })
    } else if (panel === 'archaeoLines') {
      this.pluginFeatureCtl().ensurePluginLoaded('ArchaeoLines', () => { this.archaeoStore.loadArchaeoLines() })
      } else if (panel === 'angleMeasure') {
        this.pluginFeatureCtl().ensurePluginLoaded('AngleMeasure', () => { this.tools.loadAngleMeasure() })
      } else if (panel === 'navStars') {
        this.pluginFeatureCtl().ensurePluginLoaded('NavStars', () => { this.navStarsStore.loadNavStars(false) })
      } else if (panel === 'satellites') {
        this.catalogStore.loadCatalogHealth()
        this.pluginFeatureCtl().ensurePluginLoaded('Satellites', () => { this.satelliteStore.loadSatellites(true, true) })
      } else if (panel === 'meteorshowers') {
        this.pluginFeatureCtl().ensurePluginLoaded('MeteorShowers', () => { this.meteorStore.loadMeteorShowers() })
      } else if (panel === 'scenery3d') {
        this.pluginFeatureCtl().ensurePluginLoaded('Scenery3d', () => { this.sceneryStore.loadScenery3d() })
      } else if (panel === 'nebulaTextures') {
        this.pluginFeatureCtl().ensurePluginLoaded('NebulaTextures', () => { this.nebulaTextureStore.loadNebulaTextureStatus() })
      } else if (panel === 'calendars') {
        this.pluginFeatureCtl().ensurePluginLoaded('Calendars', () => { this.calendarsStore.load() })
      } else if (panel === 'minorBodies') {
        const minorDir = this.stellariumFilesDir()
        if (minorDir.length > 0) {
          this.minorBodiesStore.initDir(minorDir)
        }
        this.pluginFeatureCtl().ensurePluginLoaded('SolarSystemEditor', () => { this.minorBodiesStore.load() })
      } else if (panel === 'nomenclature') {
        this.nomenclatureStore.load()
      } else if (panel === 'skyCultureMaker') {
        this.skyCultureMakerStore.loadSkyCultureMakerDraft()
      } else if (panel === 'pointerCoordinates') {
        this.pluginFeatureCtl().ensurePluginLoaded('PointerCoordinates', () => { this.overlayStore.loadPointerCoordinates() })
      } else if (panel === 'observing') {
      } else if (panel === 'commands') {
        this.commandStore.loadCommandCatalog()
      } else if (panel === 'scripts') {
        this.scriptPlaybackCtl().loadScriptList()
        this.scriptPlaybackCtl().loadRecordings()
        this.scriptPlaybackCtl().loadVideoRecordingState()
      } else if (panel === 'telescope') {
        this.telescopeCtl().loadTelescopeControlStatus()
      }
    }, 280) as number
  }

  private beginPanelRouteTransition(switchingPanel: boolean): number {
    const serial = this.panelContentKey + 1
    this.panelContentKey = serial
    this.panelRouteOpacity = switchingPanel ? 1 : 0
    this.panelRouteOffsetX = 0
    if (!switchingPanel) {
      this.panelPresentationOpacity = 0
      this.panelPresentationOffsetY = this.isExpandedLayout ? 0 : 24
    }
    hilog.info(0x0000, 'StellariumArkUI', '[panel-transition] begin serial=%{public}d switching=%{public}s', serial, switchingPanel.toString())
    return serial
  }

  private finishPanelRouteTransition(serial: number): void {
    if (serial <= 0) return
    setTimeout(() => {
      if (this.panelContentKey !== serial) return
      this.applyPanelScrollPosition(this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller)
      this.getUIContext().animateTo({ duration: 320, curve: curves.springMotion(0.46, 0.86) }, () => {
        if (this.panelContentKey !== serial) return
        this.panelRouteOpacity = 1
        this.panelRouteOffsetX = 0
        this.panelPresentationOpacity = 1
        this.panelPresentationOffsetY = 0
        hilog.info(0x0000, 'StellariumArkUI', '[panel-transition] finish serial=%{public}d panel=%{public}s', serial, this.activePanel)
      })
    }, 16)
  }

  private currentPanelScrollKey(panel: string = this.activePanel): string {
    if (panel === 'calendar') {
      return this.calendarStore.selectedEventId.length > 0
        ? ('calendar:detail:' + this.calendarStore.selectedEventId)
        : 'calendar:list'
    }
    return panel
  }

  private currentDockRootOwner(): string {
    // 以“当前可见面板”为准。跨入口子页（更多 → 设置 → 天空图层、快捷 → 位置）
    // 会让 panelNavigationStack[0] 仍指向原 Dock 入口；继续用它会把图层面板
    // 记在“更多”名下，之后点击“更多”就恢复成图层面板。
    if (this.activePanel.length > 0) return panelRouteRoot(this.activePanel)
    if (this.panelNavigationStack.length > 0) {
      const rootEntry = this.panelNavigationStack[0].split('#')[0]
      if (rootEntry === 'search' || rootEntry === 'time' || rootEntry === 'quick' || rootEntry === 'layers' || rootEntry === 'more') {
        return rootEntry
      }
    }
    return ''
  }

  private dockActivePanel(): string {
    return this.panelVisible ? this.currentDockRootOwner() : this.activePanel
  }

  private activePanelScroller(): Scroller {
    return this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller
  }

  private recordPanelScrollOffset(yOffset: number): void {
    if (!this.panelVisible || this.restoringPanelScroll || this.pendingScrollRestoreOffsetY >= 0 || this.panelRouteOpacity < 0.5) {
      return
    }
    const key = this.currentPanelScrollKey()
    if (key.length > 0 && Number.isFinite(yOffset) && yOffset >= 0) {
      this.panelScrollOffsets.set(key, yOffset)
    }
  }

  private captureCurrentPanelScroll(): void {
    if (!this.panelVisible || this.activePanel.length === 0) return
    const key = this.currentPanelScrollKey()
    if (key.length === 0) return
    try {
      const y = this.activePanelScroller().currentOffset()?.yOffset ?? 0
      if (Number.isFinite(y) && y >= 0) {
        this.panelScrollOffsets.set(key, y)
      }
    } catch (_) {}
  }

  private saveCurrentDockPanelMemory(): void {
    if (!this.panelVisible || this.activePanel.length === 0) return
    this.captureCurrentPanelScroll()
    const owner = this.currentDockRootOwner()
    if (owner.length === 0) return
    // 跨入口子页会把原入口的返回栈带进来；栈根与当前面板域名不一致时丢弃，
    // 避免下次从 Dock 恢复出一个跨域返回链。
    const stackRoot = this.panelNavigationStack.length > 0
      ? this.panelNavigationStack[0].split('#')[0]
      : ''
    const stack = stackRoot.length === 0 || stackRoot === owner
      ? this.panelNavigationStack.slice()
      : []
    this.dockPanelMemory.set(owner, {
      activePanel: this.activePanel,
      stack: stack,
      viewTab: this.viewTab,
      configTab: this.configTab
    })
  }

  private applyPanelScrollPosition(scroller: Scroller): void {
    const targetY = this.pendingScrollRestoreOffsetY >= 0 ? this.pendingScrollRestoreOffsetY : 0
    this.pendingScrollRestoreOffsetY = -1
    if (targetY <= 0.5) {
      this.resetPanelScroll(scroller)
      return
    }
    this.restoringPanelScroll = true
    this.updatePanelScrollBlur(targetY)
    const doScroll = (): void => {
      try {
        scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: false })
        this.updatePanelScrollBlur(targetY)
      } catch (error) {
        hilog.warn(0x0000, 'StellariumArkUI', 'restore panel scroll failed: %{public}s', String(error))
      }
    }
    doScroll()
    setTimeout(() => {
      doScroll()
      this.restoringPanelScroll = false
    }, 48)
  }

  private restoreScrollKeyAsync(key: string, delayMs: number = 32): void {
    const targetY = this.panelScrollOffsets.get(key) ?? 0
    this.restoringPanelScroll = true
    setTimeout(() => {
      const scroller = this.activePanelScroller()
      try {
        scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: false })
        this.updatePanelScrollBlur(targetY)
      } catch (_) {}
      setTimeout(() => { this.restoringPanelScroll = false }, 36)
    }, delayMs)
  }

  private ensureCalendarPreviewLoaded(): void {
    if (this.calendarStore.loading) return
    const activePlanet = this.sessionToolStore.observerPlanet?.trim() || 'Earth'
    const now = new Date()
    const onCurrentMonth = this.calendarStore.year === now.getFullYear() && this.calendarStore.month === (now.getMonth() + 1)
    if (!this.calendarStore.loaded || this.calendarStore.observerPlanet.toLowerCase() !== activePlanet.toLowerCase() || !onCurrentMonth) {
      this.satelliteCalendarDirty = false
      this.calendarCtl().goToCurrentMonth()
      return
    }
    if (this.satelliteCalendarDirty) {
      this.satelliteCalendarDirty = false
      this.calendarCtl().refreshSatellitePasses()
    }
    if (!this.calendarStore.loadingMore &&
      this.calendarStore.throughYear === this.calendarStore.year &&
      this.calendarStore.throughMonth === this.calendarStore.month) {
      const upcomingCount = this.calendarStore.events.filter((ev: AstronomyCalendarEvent) =>
        ev.kind !== 'satellite-pass' && ev.at >= Date.now() - 3600000).length
      if (upcomingCount < 4) {
        this.calendarCtl().loadMore()
      }
    }
  }

  private maybeAutoLoadCalendarMore(): void {
    if (!this.panelVisible || this.activePanel !== 'calendar') return
    if (this.calendarStore.selectedEventId.length > 0 || this.calendarStore.selectedDay !== 0) return
    if (this.calendarStore.loading || this.calendarStore.loadingMore || !this.calendarStore.loaded) return
    this.calendarCtl().loadMore()
  }

  private openCalendarFromSearch(eventId: string): void {
    this.captureCurrentPanelScroll()
    this.pendingClearCalendarSelection = false
    if (eventId.length > 0) {
      this.calendarDetailOpenedDirectly = true
      this.calendarCtl().selectEvent(eventId)
      this.pendingScrollRestoreOffsetY = 0
    } else {
      this.calendarDetailOpenedDirectly = false
      this.calendarCtl().showMonthEvents()
      this.pendingScrollRestoreOffsetY = this.panelScrollOffsets.get('calendar:list') ?? 0
    }
    this.openSubPanel('calendar')
  }

  // 设置页所有标签共用宿主面板 Scroll；切换标签时回到顶部。
  private resetActivePanelScroll(): void {
    this.resetPanelScroll(this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller)
  }

  private resetPanelScroll(scroller: Scroller): void {
    this.panelScrollBlurProgress = 0
    this.pendingPanelScrollBlurOffsetY = 0
    try {
      scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false })
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'reset panel scroll failed: %{public}s', String(error))
    }
  }

  // ===== 返回栈（面板 + 面板内标签）=====
  // 栈条目编码为 'panel#viewTab#configTab'（兼容仅 'panel' 的旧式条目）。这样"在同一个面板里换了
  // 界面"（图层面板的视图标签、设置面板的页签、更多菜单进入子面板）都能被返回手势/返回按钮撤销；
  // 此前只记面板名，换过标签后返回会因栈空而直接关面板。
  private encodePanelRoute(panel: string, viewTab: number, configTab: number): string {
    return panel + '#' + viewTab.toString() + '#' + configTab.toString()
  }

  private pushPanelRoute(syncDepth: boolean = true): void {
    if (!this.panelVisible || this.activePanel.length === 0) return
    const entry = this.encodePanelRoute(this.activePanel, this.viewTab, this.configTab)
    const n = this.panelNavigationStack.length
    if (n > 0 && this.panelNavigationStack[n - 1] === entry) return
    let next = this.panelNavigationStack.concat([entry])
    if (next.length > 32) next = next.slice(next.length - 32)
    this.panelNavigationStack = next
    if (syncDepth) {
      this.panelNavigationDepth = next.length
    }
  }

  // 面板内标签切换（UI 回调经此进入）：先压返回栈，再交给 LayerController 切标签。
  private switchViewTab(id: number): void {
    if (id === this.viewTab) return
    this.pushPanelRoute()
    this.layerCtl().selectViewTab(id)
  }

  private switchConfigTab(id: number): void {
    if (id === this.configTab) return
    this.pushPanelRoute()
    this.layerCtl().selectConfigTab(id)
  }

  // 系统返回请求（ApplicationRoot.onBackPress → AppStorage → 此处执行应用内返回）。
  // 顺序 = 叠层由上到下：全屏叠层 → 信息窗 → 极轴镜 → 面板 → 主界面两次确认退出。
  private onRequestBack(): void {
    if (this.requestBackToken === 0) return
    // 分享大弹窗是宿主级叠层：返回手势先关弹窗，再处理它下面的位置面板。
    if (this.mapActionPickerOpen) { this.mapActionPickerOpen = false; return }
    if (this.redLightOn) { this.setRedLight(false); return }
    if (this.objectMediaStore.objectInspectorMediaFullscreen) {
      this.objectInspectorMediaCtl().closeObjectInspectorMediaPreview()
      return
    }
    if (this.objectMediaStore.objectInspectorModelImmersive) {
      this.objectModelRendererCtl().setObjectInspectorModelImmersive(false)
      return
    }
    if (this.skyCultureViewStore.artPreviewOpen) {
      this.skyCultureCtl().closeSkyCultureArtPreview()
      return
    }
    if (this.infoWindowStore.infoWinVisible) { this.dismissObjectInspector(); return }
    if (this.polarScopeStore.polarScopeVisible) { this.polarScopeCtl().closePolarScope(); return }
    if (this.panelVisible) { this.handlePanelBackTap(); return }
    this.handleHomeBackConfirm()
  }

  // 已在主界面（无面板/无叠层）时按返回：夜间误触直接退回桌面会打断暗视力，所以改为两次确认。
  private handleHomeBackConfirm(): void {
    const now = Date.now()
    if (now - this.lastHomeBackAt < this.HOME_BACK_CONFIRM_MS) {
      this.lastHomeBackAt = 0
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      void context.terminateSelf().catch((err: Error) => {
        hilog.error(0x0000, 'StellariumArkUI', 'Failed to terminate on back confirm: %{public}s', JSON.stringify(err))
      })
      return
    }
    this.lastHomeBackAt = now
    this.flashHint(I18n.t('back_again_to_exit'))
  }

  private openSubPanel(panel: string): void {
    if (this.activePanel !== panel && this.panelVisible) {
      // 跨面板切换时把 panelNavigationDepth 延迟到 setPanel 换页瞬间同步，避免左箭头抢先弹出与淡出标题打架。
      this.pushPanelRoute(false)
    }
    this.setPanel(panel, true, true)
  }

  private canGoBackPanel(): boolean {
    if (this.activePanel === 'calendar' && this.calendarStore.selectedEventId.length > 0) {
      return true
    }
    return this.panelNavigationDepth > 0 || panelRouteParent(this.activePanel).length > 0
  }

  private handlePanelBackTap(): void {
    const now = Date.now()
    if (now - this.lastPanelBackAt < 240) return
    this.lastPanelBackAt = now
    // 快捷面板处于自定义编辑态时，返回键先「丢弃编辑」而不关面板：编辑态需要一条明确的取消路径，
    // 否则误拖无处撤回（见计划 §13.5）。
    if (this.activePanel === 'quick' && this.quickPanelStore.editable) {
      this.quickPanelStore.discardEdit()
      return
    }
    // 天文日历处于单条天象详情时：
    // - 若由「探索」大卡片直达详情（未经过日历列表），直接返回上级（探索主界面），并在换页瞬间再清选中态避免闪回列表；
    // - 若由日历列表点入详情，则先退回日历列表（并恢复列表滚动位置），再点一次才回上级菜单。
    if (this.activePanel === 'calendar' && this.calendarStore.selectedEventId.length > 0) {
      if (this.calendarDetailOpenedDirectly && this.panelNavigationStack.length > 0) {
        this.calendarDetailOpenedDirectly = false
        this.pendingClearCalendarSelection = true
        this.goBackPanel()
        return
      }
      this.captureCurrentPanelScroll()
      this.calendarCtl().showMonthEvents()
      this.restoreScrollKeyAsync('calendar:list', 32)
      return
    }
    hilog.info(0x0000, 'StellariumArkUI', '[panel-back] panel=%{public}s stack=%{public}d parent=%{public}s',
      this.activePanel, this.panelNavigationStack.length, panelRouteParent(this.activePanel))
    this.goBackPanel()
  }

  private goBackPanel(): void {
    let entry = ''
    if (this.panelNavigationStack.length > 0) {
      entry = this.panelNavigationStack[this.panelNavigationStack.length - 1]
      this.panelNavigationStack = this.panelNavigationStack.slice(0, this.panelNavigationStack.length - 1)
    } else {
      entry = panelRouteParent(this.activePanel)
    }
    if (entry.length === 0) {
      this.panelNavigationDepth = this.panelNavigationStack.length
      this.closePanel(true)
      return
    }
    const parts: string[] = entry.split('#')
    const targetPanel: string = parts.length > 0 ? parts[0] : ''
    if (targetPanel.length === 0) {
      this.panelNavigationDepth = this.panelNavigationStack.length
      this.closePanel(true)
      return
    }
    if (targetPanel === this.activePanel) {
      // 同一面板内返回上一个标签：只恢复标签，不重开面板。
      this.panelNavigationDepth = this.panelNavigationStack.length
      if (parts.length >= 3) {
        const v = Number(parts[1])
        const c = Number(parts[2])
        if (Number.isFinite(v)) this.viewTab = v
        if (Number.isFinite(c)) this.configTab = c
      }
      return
    }
    this.pendingScrollRestoreOffsetY = this.panelScrollOffsets.get(this.currentPanelScrollKey(targetPanel)) ?? 0
    this.setPanel(targetPanel, true, true, -1)
    if (parts.length >= 3) {
      const v = Number(parts[1])
      const c = Number(parts[2])
      if (Number.isFinite(v)) this.viewTab = v
      if (Number.isFinite(c)) this.configTab = c
    }
    this.publishUiPanelState()
  }

  private closePanel(force: boolean = false): void {
    if (this.viewSettingsStore.uiLocked && !force) {
      return
    }
    if (this.polarScopeStore.polarScopeVisible) {
      this.polarScopeCtl().closePolarScope()
      return
    }
    // 关闭前保存当前 Dock 入口的页面路径与滚动偏移，再点同一菜单时无缝恢复原位。
    this.saveCurrentDockPanelMemory()
    // 关面板即丢弃未提交的快捷面板自定义（点面板外 / 关按钮 / 切路由都会走到这里）。
    this.quickPanelStore.discardEdit()
    // 关面板时停掉时间面板定时器，避免后台空转
    this.timeCtl().stopPanelTimers()
    this.skyCultureCtl().stopSkyCultureTimeFollowTimer()
    this.polarScopeCtl().stopPolarScopeTimer()
    this.astroCalcCtl().stopAstroCalcContextTimer()
    this.telescopeCtl().stopTelescopeLivePosition(false)
    if (this.panelDataLoadTimer >= 0) {
      clearTimeout(this.panelDataLoadTimer)
      this.panelDataLoadTimer = -1
    }
    if (this.activePanel === 'search') {
      this.astroCalcCtl().clearTargetPickerFlags()
    }
    const closingObjectPanel = this.activePanel === 'object'
    this.panelNavigationStack = []
    this.panelNavigationDepth = 0
    const closeSerial = ++this.panelContentKey
    const closeDirection = this.panelRouteDirection
    this.getUIContext().animateTo({ duration: 170, curve: Curve.EaseIn, onFinish: () => {
      if (this.panelContentKey !== closeSerial) return
      this.panelVisible = false
      this.panelRouteOpacity = 1
      this.panelRouteOffsetX = 0
      this.panelPresentationOpacity = 1
      this.panelPresentationOffsetY = 0
      if (closingObjectPanel) {
        this.fullInspectorRequested = false
      }
      this.publishUiPanelState()
    } }, () => {
      this.panelRouteOpacity = 0
      this.panelRouteOffsetX = -closeDirection * 18
      this.panelPresentationOpacity = 0
      this.panelPresentationOffsetY = this.isExpandedLayout ? 0 : 18
    })
    this.scheduleSelectedObjectForUiChange(220)
    this.publishUiPanelState()
  }

// ===== 命中测试与触摸分发 =====

  private resetPanelIdle(): void {
    if (this.panelIdleTimer >= 0) {
      clearTimeout(this.panelIdleTimer)
    }
    this.panelIdleOpacity = 1.0
    this.panelIdleGlass = false
    this.panelIdleTimer = setTimeout(() => {
      if (!this.viewSettingsStore.uiLocked) {
        this.panelIdleOpacity = 0.88
        this.panelIdleGlass = true
      }
      this.panelIdleTimer = -1
    }, 5000)
  }

  private notePanelTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      // 先置位再恢复空闲态：这次 build 用 duration 0 直接切回 opacity 1 / 清晰背景，
      // 不启动 320ms 过渡，避免与接下来的滚动争用 UI 线程。
      this.panelTouching = true
      this.resetPanelIdle()
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.panelTouching = false
      this.resetPanelIdle()
    }
  }

  // 时间轮横向拖动的时间面板级路由。轮盘 Canvas 设成 HitTestMode.None，
  // 不拦截触摸；这里在面板的被动 onTouch 中按轮盘矩形识别横向意图：
  // 横向 → 时间轮拖动；竖向 → 不消费，面板 Scroll 正常翻看。
  private handleTimeWheelTouch(event: TouchEvent): void {
    if (!this.panelVisible || this.activePanel !== 'time' ||
      this.timeWheelRectW <= 0 || this.timeWheelRectH <= 0) {
      return
    }
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) return
    const point = points[0]
    const x = point.windowX
    const y = point.windowY
    if (event.type === TouchType.Down) {
      const inside = x >= this.timeWheelRectX && x <= this.timeWheelRectX + this.timeWheelRectW &&
        y >= this.timeWheelRectY && y <= this.timeWheelRectY + this.timeWheelRectH
      this.timeWheelTouchPending = inside
      this.timeWheelTouchDragging = false
      if (inside) {
        this.timeWheelTouchStartX = x
        this.timeWheelTouchStartY = y
        this.wheel().captureSpinOnTouchDown()
      }
      return
    }
    if (event.type === TouchType.Move) {
      if (this.timeWheelTouchDragging) {
        this.wheel().updatePan(x)
        return
      }
      if (!this.timeWheelTouchPending) return
      const dx = x - this.timeWheelTouchStartX
      const dy = y - this.timeWheelTouchStartY
      if (Math.abs(dx) < 6 && Math.abs(dy) < 6) return
      if (Math.abs(dx) <= Math.abs(dy) * 1.2) {
        // 竖向翻看：退出时间轮路由，交给面板 Scroll，并恢复原先飞轮自转。
        this.timeWheelTouchPending = false
        this.wheel().resumeCapturedSpinIfVerticalScroll()
        return
      }
      this.timeWheelTouchPending = false
      this.timeWheelTouchDragging = true
      this.wheel().beginPan(this.timeWheelTouchStartX, this.timeWheelTouchStartY)
      this.wheel().updatePan(x)
      if (this.timeWheelHapticEnabled && !this.timeWheelHapticStarted) {
        this.timeWheelHapticStarted = true
        this.haptics().beginRuler(0)
      }
      return
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      const wasPending = this.timeWheelTouchPending
      const wasDragging = this.timeWheelTouchDragging
      this.timeWheelTouchPending = false
      this.timeWheelTouchDragging = false
      if (!wasDragging) {
        if (wasPending) {
          // 轻点正在旋转的时间轴：稳稳刹停飞轮。
          this.wheel().brakeFromTap()
        }
        return
      }
      this.wheel().endPan(event.type === TouchType.Cancel)
      if (event.type === TouchType.Cancel && this.timeWheelHapticEnabled) this.haptics().endRuler()
      this.timeWheelHapticStarted = false
    }
  }

  private isUiPoint(x: number, y: number): boolean {
    // 录制聚焦态（控制条收起）：除顶部录制控制条外，面板/详情卡/搜索/Dock/底部条等界面
    // 全部隐藏，不得留下“幽灵命中区”吞掉拖动。此前只有录制条被排除，其余隐藏界面的命中区
    // 仍在，导致星图（含中央）多处拖不动。
    if (this.tools.recording && !this.tools.recordingUiExpanded &&
      !this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active)) {
      return x >= 16 && x <= Math.max(266, this.skyWidth - 16) &&
        y >= this.EDGE_MARGIN - 8 && y <= this.EDGE_MARGIN + 58
    }
    if (this.guideStore.guideState.active) {
      return x >= guideCardX(this.isExpandedLayout, this.skyWidth, this.guideCardWidth(), this.scriptStore.scriptControlOffsetX) && x <= guideCardX(this.isExpandedLayout, this.skyWidth, this.guideCardWidth(), this.scriptStore.scriptControlOffsetX) + this.guideCardWidth() &&
        y >= guideCardY(this.skyHeight, guideCardHeight(this.skyHeight, this.scriptControlSafeTop()), this.scriptControlSafeTop(), this.scriptStore.scriptControlOffsetY) && y <= guideCardY(this.skyHeight, guideCardHeight(this.skyHeight, this.scriptControlSafeTop()), this.scriptControlSafeTop(), this.scriptStore.scriptControlOffsetY) + guideCardHeight(this.skyHeight, this.scriptControlSafeTop())
    }
    if (this.polarScopeStore.polarScopeVisible) {
      const headerTop = this.polarScopeTopInset()
      const left = (this.skyWidth - this.polarScopeControlWidth()) / 2
      if (x >= left && x <= left + this.polarScopeControlWidth() &&
        ((y >= headerTop && y <= headerTop + 60) ||
          (y >= this.skyHeight - this.polarScopeFooterHeight() - 12 && y <= this.skyHeight - 12))) {
        return true
      }
      return false
    }
    if (this.tools.recording && !this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active) &&
      x >= 16 && x <= Math.max(266, this.skyWidth - 16) &&
      y >= this.EDGE_MARGIN - 8 && y <= this.EDGE_MARGIN + 58) {
      return true
    }
    if (isDockPoint(x, y, this.polarScopeStore.polarScopeVisible, this.isExpandedLayout, this.skyWidth, this.skyHeight, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent(), this.dockTop(), this.dockHeight())) {
      return true
    }
    if (this.overlayStore.viewCoordinatesVisible) {
      const coordinateLeft = this.viewCoordinateOverlayLeft()
      const coordinateTop = this.viewCoordinateOverlayTop()
      const coordinateWidth = this.viewCoordinateOverlayWidth()
      if (x >= coordinateLeft - 8 && x <= coordinateLeft + coordinateWidth + 8 &&
        y >= coordinateTop - 8 && y <= coordinateTop + 92) {
        return true
      }
    }
    // 顶部搜索栏：点击区域不穿透到星图
    if (this.isCompactTopQuickPoint(x, y)) {
      return true
    }
    if (!this.panelVisible && !this.polarScopeStore.polarScopeVisible) {
      if (this.skyZoomButtonAt(x, y).length > 0) {
        return true
      }
      const rowY = this.chromeRowY()
      if (y >= rowY - 6 && y <= rowY + 42) {
        const rowW = dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent())
        const leftX = chromeRowPosXLeft(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent())
        const rightEnd = chromeRowPosXRight(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()) + rowW
        if (x >= leftX && x <= leftX + 100) {
          return true
        }
        if (x >= rightEnd - 110 && x <= rightEnd + 4) {
          return true
        }
      }
    }
    if (this.isExpandedLayout) {
      const sbX = this.EDGE_MARGIN + 64
      const sbY = this.EDGE_MARGIN
      const sbW = 300
      const sbH = 44
      if (x >= sbX && x <= sbX + sbW && y >= sbY && y <= sbY + sbH) {
        return true
      }
    } else {
      if (this.isFoldHoverLayout && y >= this.hoverConsoleTop() - 8) {
        return true
      }
      if (x >= 16 && x <= 16 + 280 && y >= 50 && y <= 50 + 44) {
        return true
      }
      if (this.isCompactTopQuickPoint(x, y)) {
        return true
      }
      if (this.isCompactMorePoint(x, y)) {
        return true
      }
    }
    if (this.landingBannerVisible && (this.landingBannerHasTimeShift || this.landingTimeResetConfirmed) &&
      !this.panelVisible && !this.locationMapFullscreen) {
      const pillW = (this.eclipsePreviewActive || this.meteorShowcaseActive) ? 340 : 224
      const pillH = 56
      const pillX = (this.skyWidth - pillW) / 2
      const pillY = this.landingTimePillY()
      if (x >= pillX - 10 && x <= pillX + pillW + 10 && y >= pillY - 6 && y <= pillY + pillH + 6) {
        return true
      }
    }
    if (AR_FEATURE_ENABLED && this.arStore.arCameraActive && !this.panelVisible) {
      const arPillW = 412
      const arPillH = 44
      const arPillX = (this.skyWidth - arPillW) / 2
      const arPillY = this.landingTimePillY()
      if (x >= arPillX - 14 && x <= arPillX + arPillW + 14 && y >= arPillY - 8 && y <= arPillY + arPillH + 8) {
        return true
      }
    }
    if (this.satPromptBannerVisible()) {
      const promptW = this.satAlertCardWidth()
      const promptH = this.satAlertCardHeight()
      const promptX = (this.skyWidth - promptW) / 2
      const promptY = this.satAlertCardTopY()
      if (x >= promptX - 10 && x <= promptX + promptW + 10 && y >= promptY - 10 && y <= promptY + promptH + 10) {
        return true
      }
    }
    if (this.objectDetailStore.isObjectDetailCardRendered(this.infoWindowStore.infoWinVisible)) {
      // 大卡与时间面板轻量卡共用同一容器，几何随 isTimePanelActive() 切换。
      if (isObjectDetailCardPoint(x, y, true, this.detailCardX(), this.detailCardY(), this.detailCardWidth(), this.detailCardHeight())) {
        return true
      }
    }
    if (this.isExpandedLayout) {
      // 浮动面板区域（含 30vp 余量，覆盖圆角/边距，杜绝点面板却拖星图）
      if (this.panelVisible) {
        const pl = panelLeft(this.isExpandedLayout, this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
        const pr = panelRight(this.isExpandedLayout, this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
        const pt = this.panelTop()
        if (x >= pl - 30 && x <= pr + 30 && y >= pt - 30 && y <= pt + this.expandedPanelHeight() + 30) {
          return true
        }
      }
      return false
    }
    if (this.panelVisible) {
      const panelW = this.isFoldHoverLayout ? this.skyWidth * 0.72 : this.skyWidth * 0.94
      const panelX = (this.skyWidth - panelW) / 2
      const panelBottom = this.compactPanelBottom()
      const panelY = panelBottom - this.compactPanelHeight()
      if (x >= panelX - 12 && x <= panelX + panelW + 12 && y >= panelY - 18 && y <= panelBottom + 10) {
        return true
      }
    }
    if (this.isCompactTopQuickPoint(x, y)) {
      return true
    }
    return y >= this.skyHeight - 80
  }

  private handleUiTap(x: number, y: number): boolean {
    // 防闪退保护：确保所有数组和状态变量有效
    try {
	    if (typeof x !== 'number' || typeof y !== 'number' || isNaN(x) || isNaN(y)) { return false }
	    if (this.handleCompactTopQuickTap(x, y)) { return true }
    const dockItem = this.dockActionAt(x, y)
    if (dockItem !== null) {
      this.activateDockAction(dockItem)
      return true
    }
    if (this.polarScopeStore.polarScopeVisible) {
      const headerTop = this.polarScopeTopInset()
      const right = (this.skyWidth + this.polarScopeControlWidth()) / 2 - 6
      if (y >= headerTop + 6 && y <= headerTop + 54) {
        if (x >= right - 48 && x <= right) {
          this.polarScopeCtl().closePolarScope()
          return true
        }
        if (x >= right - 104 && x <= right - 56) {
          this.polarScopeCtl().recenterPolarScope()
          return true
        }
      }
    }
	    // 顶部搜索栏已移除，搜索功能通过左侧图标进入分类面板
    // 浮动详情窗优先处理（其区域内已由 isUiPoint 拦截，不会落到星图选星）
      if (this.isExpandedLayout && this.handleExpandedDetailSummaryTap(x, y)) { return true }
      if ((!this.panelVisible || !useExpandedDetailSummary()) && this.handleInfoWinTap(x, y)) { return true }

    if (!this.panelVisible) {
		      return false
		    }

    const left = panelLeft(this.isExpandedLayout, this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
    const top = this.panelTop()
    const right = panelRight(this.isExpandedLayout, this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
    if (isPanelBackPoint(x, y, this.canGoBackPanel(), this.isExpandedLayout, this.isFoldHoverLayout, this.panelWidth, this.skyWidth, this.compactPanelTop(), this.panelOffsetX, this.EDGE_MARGIN, this.expandedPanelTop())) {
      this.handlePanelBackTap()
      return true
    }
    if (x >= right - 60 && x <= right && y >= top && y <= top + 60) {
      if (!this.viewSettingsStore.uiLocked) {
        this.closePanel(true)
      }
      return true
    }

    if (x < left || x > right || y < top || y > top + 900) {
      return false
    }
    this.resetPanelIdle()

    // Layer toggles are handled by Toggle.onChange in the LayerSwitchRow component
    // Hardcoded coordinates removed - layout changed with grouped sections

    if (this.activePanel === 'search') {
      if (y >= 505 && y <= 562) {
        if (x >= 1095 && x < 1165) { this.searchObject('Moon'); return true }
        if (x >= 1165 && x < 1230) { this.searchObject('Mars'); return true }
        if (x >= 1230 && x <= 1345) { this.searchObject('Jupiter'); return true }
      }
    } else if (this.activePanel === 'time') {
      if (y >= 545 && y <= 595) {
        // 循环升档按钮：倒带 | 停止 | 实时 | 减速 | 快进（快进/倒带可连点升档）
        if (x >= 1040 && x < 1110) { this.timeCtl().handleChip('rewind'); return true }
        if (x >= 1110 && x < 1180) { this.timeCtl().handleChip('stop'); return true }
        if (x >= 1180 && x < 1250) { this.timeCtl().handleChip('realtime'); return true }
        if (x >= 1250 && x < 1320) { this.timeCtl().handleChip('slower'); return true }
        if (x >= 1320 && x <= 1400) { this.timeCtl().handleChip('fast'); return true }
      }
      if (y >= 610 && y <= 660) {
        if (x >= 1095 && x < 1220) { this.timeCtl().advanceTime(12); return true }
        if (x >= 1220 && x <= 1345) { this.timeCtl().advanceTime(-12); return true }
      }
    } else if (this.activePanel === 'object') {
      if (y >= 560 && y <= 615) {
        if (x >= 1095 && x < 1160) { this.refreshSelectedObject(); this.refreshState(); return true }
        if (x >= 1160 && x < 1225) { this.moveToSelectedObject(); return true }
        if (x >= 1225 && x <= 1310) { this.callInteractive('setTracking', '0', () => { this.refreshState() }); return true }
      }
      if (!OFFLINE_APPGALLERY_BUILD && y >= 630 && y <= 690) {
        if (x >= 1095 && x < 1175) { this.telescopeCtl().lx200GotoSelected(); return true }
        if (x >= 1175 && x < 1245) { this.telescopeCtl().lx200SyncSelected(); return true }
        if (x >= 1245 && x <= 1320) { this.telescopeCtl().lx200Abort(); return true }
      }
    }

    return true
    } catch (e) {
      hilog.error(0x0000, 'StellariumArkUI', 'handleUiTap crash: ' + (e instanceof Error ? e.message : String(e)))
      return false
    }
  }

  private handleOverlayTouch(event: TouchEvent): void {
    if (event.source === SourceType.Mouse) { return }
    try {
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) {
      return
    }
    const x = touchWindowX(points[0])
    const y = touchWindowY(points[0])
    // Do not rebuild the whole ArkUI shell for every Move event. Refresh the
    // chrome idle timers on gesture start/end, and at most twice per second
    // while a long drag is in progress.
    const activityNow = Date.now()
    if (event.type !== TouchType.Move || activityNow - this.lastOverlayActivityMs >= 500) {
      this.lastOverlayActivityMs = activityNow
      this.resetPanelIdle()
    }
    if (event.type === TouchType.Down) {
      this.touchStartedOnUi = this.isUiPoint(x, y)
      if (this.touchStartedOnUi) {
        this.skyTouchFeedback = false
        this.skyTouchActive = false
      }
      hilog.info(0x0000, 'StellariumArkUI', 'overlay touch down ' + Math.round(x).toString() + ',' + Math.round(y).toString() + ' ui=' + (this.touchStartedOnUi ? '1' : '0') + ' sky=' + this.skyWidth.toString() + 'x' + this.skyHeight.toString())
    }
    if (this.touchStartedOnUi) {
      if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.handleUiTap(x, y)
        this.touchStartedOnUi = false
      }
      return
    }
    this.handleSkySurfaceTouch(event)
    } catch (e) {
      hilog.error(0x0000, 'StellariumArkUI', 'handleOverlayTouch crash: ' + (e instanceof Error ? e.message : String(e)))
    }
  }

  private focusSkyKeyboard(x: number, y: number): void {
    if (!this.isUiPoint(x, y)) {
      this.getUIContext().getFocusController().requestFocus('sky-keyboard-target')
    }
  }

  private handleSkySurfaceTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down && this.startupChoreographyActive) {
      this.skipStageBChoreography()
    }
    if (event.type === TouchType.Down && event.source !== SourceType.Mouse && event.touches.length > 0) {
      this.focusSkyKeyboard(event.touches[0].x, event.touches[0].y)
    }
    this.skyInputCtl().handleSkyTouch(event)
  }

  private handleSkySurfaceMouse(event: MouseEvent): void {
    if (event.action === MouseAction.Press && this.startupChoreographyActive) {
      this.skipStageBChoreography()
    }
    if (event.action === MouseAction.Press) { this.focusSkyKeyboard(event.x, event.y) }
    this.skyInputCtl().handleSkyMouse(event)
  }

  private lastCleanStopTapAt: number = 0

  private isCleanScreenRecording(): boolean {
    return this.scriptStore.screenVideoRecording && this.scriptStore.screenVideoHideUi
  }

  private handleCleanStopCornerTap(): void {
    const now = Date.now()
    if (now - this.lastCleanStopTapAt <= 450) {
      this.lastCleanStopTapAt = 0
      void this.recordingCtl().stopScreenVideoRecording()
      return
    }
    this.lastCleanStopTapAt = now
  }

  private handleSkyKeyboard(event: KeyEvent, panelOnly: boolean = false): boolean {
    if (event.type === KeyType.Down && event.keyCode === 2070 && this.scriptStore.screenVideoRecording) {
      void this.recordingCtl().stopScreenVideoRecording()
      return true
    }
    if (event.type === KeyType.Down && this.startupChoreographyActive) {
      this.skipStageBChoreography()
    }
    const hooks: KeyboardShortcutInputHooks = {
      skyWidth: (): number => this.skyWidth,
      skyHeight: (): number => this.skyHeight,
      zoomStep: (factor: number): void => this.zoomStep(factor),
      centerSelectedObjectFromKeyboard: (): void => this.centerSelectedObjectFromKeyboard(),
      moveToSelectedObject: (): void => this.moveToSelectedObject(),
      closeKeyboardOverlay: (): void => {
        if (this.objectMediaStore.objectInspectorModelImmersive) this.objectModelRendererCtl().setObjectInspectorModelImmersive(false)
        else this.closePanel()
      }
    }
    return panelOnly ? this.keyboardShortcutCtl().handlePanelKey(event, hooks) : this.keyboardShortcutCtl().handleSkyKey(event, hooks)
  }

  private requestSkySelection(x: number, y: number, source: string = 'touch'): void {
    const requestSerial = ++this.skySelectionRequestSerial
    const payload = Math.round(x).toString() + '|' + Math.round(y).toString() + '|' +
      Math.round(this.skyWidth).toString() + '|' + Math.round(this.skyHeight).toString() + '|' + source
    this.callInteractive('selectAt', payload, (result) => {
      if (requestSerial !== this.skySelectionRequestSerial) {
        hilog.info(0x0000, 'StellariumArkUI', 'selectAt result ignored after newer selection gesture')
        return
      }
      hilog.info(0x0000, 'StellariumArkUI', 'selectAt result: ' + JSON.stringify(result))
      this.applySelectedObject(result, false, '', true)
      if (result.found === true) {
        void this.haptics().selection(this.objectDetailStore.selectedName)
        // 卫星等重遥测对象在 selectAt 回包里刻意省略动态值；若回包未带星等/高度，立刻补一次轻量刷新。
        if (result.magnitude === undefined && result.altitude === undefined) {
          this.refreshSelectedDynamicValues()
        }
      } else {
        void this.haptics().selection('')
        // 单击空白天区直接静默取消当前选中并重置双击序列，避免后续快速点选附近天体被误判为双击取消，
        // 也不再弹出打断观测的「这里没有天体」提示。
        this.skyInputCtl().resetSkyTapSequence()
      }
    })
  }

  private clearSkySelectionFromDoubleTap(x: number, y: number): void {
    void this.haptics().selection('')
    const requestSerial = ++this.skySelectionRequestSerial
    this.skyInputCtl().resetSkyTapSequence()
    this.detailRefreshCtl().stop()
    AudioEngine.getInstance().playUiCue('deselect')
    this.applySelectedObject({ ok: true, found: false } as StellariumBridgeResponse)
    hilog.info(0x0000, 'StellariumArkUI', 'double tap cleared sky selection at ' +
      Math.round(x).toString() + ',' + Math.round(y).toString())
    this.callInteractive('clearSelection', '', (result) => {
      if (requestSerial !== this.skySelectionRequestSerial) { return }
      this.applySelectedObject(result)
    })
  }

  private centerSelectedObjectFromKeyboard(): void {
    const now = Date.now()
    if (now - this.lastCenterKeyAt < 220) { return }
    this.lastCenterKeyAt = now
    if (this.objectDetailStore.selectedStatus !== 'Selected' || this.objectDetailStore.selectedName.length === 0) {
      this.flashHint('请先选择天体')
      return
    }
    if (this.gyroStore.gyroscopeEnabled) {
      this.gyroCtl().updateGyroTargetGuide(true)
      return
    }
    this.navigateSelectedObjectTo(this.skyWidth / 2, this.skyHeight / 2, 'keyboard-center')
    this.flashHint('已居中')
  }

  /**
 * 手机端右上角常驻快捷区：陀螺仪 + 音频控制。
 * 这两项是观星高频功能，手机端保留顶部快捷入口；它们与底部 Dock
 * 共享同一状态和命令，不再依赖已经弃用的左侧栏。
 */
  private stopSkyHoverRefresh(): void {
    if (this.skyHoverRefreshTimer >= 0) {
      clearInterval(this.skyHoverRefreshTimer)
      this.skyHoverRefreshTimer = -1
    }
    this.skyHoverProbeInFlight = false
  }

  private startSkyHoverRefresh(probeX: number, probeY: number, seq: number): void {
    if (this.skyHoverRefreshTimer >= 0) return
    // 浮标显示期间每 200ms 在静止光标处轻量复检：卫星等移动目标离开鼠标尖后立即消隐（或切换为新目标）。
    this.skyHoverRefreshTimer = setInterval(() => {
      if (seq !== this.skyHoverReqSeq || !this.skyHoverPeekVisible || this.skyDragging ||
        this.polarScopeStore.polarScopeVisible || this.tools.angleMeasureEnabled ||
        this.redLightOn || this.isUiPoint(probeX, probeY)) {
        this.stopSkyHoverRefresh()
        if (this.skyHoverPeekVisible && (this.skyDragging || this.isUiPoint(probeX, probeY))) {
          this.skyHoverPeekVisible = false
        }
        return
      }
      this.probeSkyHoverAt(probeX, probeY, seq, true)
    }, 200) as number
  }

  private probeSkyHoverAt(probeX: number, probeY: number, seq: number, isRefresh: boolean): void {
    if (isRefresh && this.skyHoverProbeInFlight) return
    if (seq !== this.skyHoverReqSeq || this.skyDragging || this.isUiPoint(probeX, probeY)) return
    this.skyHoverProbeInFlight = true
    const payload = probeX.toString() + '|' + probeY.toString() + '|' +
      Math.round(this.skyWidth).toString() + '|' + Math.round(this.skyHeight).toString() + '|mouse'
    this.commandPort().requestInteractive('probeSelectAt', payload, (raw: StellariumBridgeResponse) => {
      this.skyHoverProbeInFlight = false
      if (seq !== this.skyHoverReqSeq || this.skyDragging || this.isUiPoint(probeX, probeY)) return
      const r = raw as SkyHoverProbeResponse
      const list = r.pickCandidates
      if (r.ok !== true || r.found !== true || list === undefined || list.length === 0) {
        this.skyHoverPeekVisible = false
        this.stopSkyHoverRefresh()
        return
      }
      const first = list[0]
      const rawName = (first.name && first.name.trim().length > 0)
        ? first.name.trim()
        : (first.englishName ? first.englishName.trim() : '')
      if (rawName.length === 0) {
        this.skyHoverPeekVisible = false
        this.stopSkyHoverRefresh()
        return
      }
      // 已选中并展开详情卡的同一天体不再重复叠加微预览气泡。
      if (this.infoWindowStore.infoWinVisible &&
        (this.objectDetailStore.selectedName === rawName ||
          (first.englishName !== undefined && this.objectDetailStore.selectedName === first.englishName))) {
        this.skyHoverPeekVisible = false
        this.stopSkyHoverRefresh()
        return
      }
      const displayName = zhNameOf(rawName)
      const typeLabel = zhType((first.type && first.type.length > 0) ? first.type : (first.objectType ?? ''))
      let meta = typeLabel
      if (typeof first.magnitude === 'number' && Number.isFinite(first.magnitude) && first.magnitude < 30) {
        const magText = first.magnitude.toFixed(1) + ' 等'
        meta = meta.length > 0 ? (meta + ' · ' + magText) : magText
      }
      this.skyHoverAnchorX = probeX
      this.skyHoverAnchorY = probeY
      if (this.skyHoverPeekName !== displayName) this.skyHoverPeekName = displayName
      if (this.skyHoverPeekMeta !== meta) this.skyHoverPeekMeta = meta
      // 按中英文字符宽度估算浮标实际宽度，近右缘时自动翻到光标左侧，避免长星名（如 Gaia DR3 19 位编号）被窗口右缘挤裁。
      const maxTextW = Math.min(340, Math.max(200, this.skyWidth - 48))
      let nameEst = 0
      for (let i = 0; i < displayName.length; i++) {
        nameEst += displayName.charCodeAt(i) > 255 ? 13.0 : 7.8
      }
      let metaEst = 0
      for (let i = 0; i < meta.length; i++) {
        metaEst += meta.charCodeAt(i) > 255 ? 11.0 : 6.6
      }
      const estPillW = Math.min(maxTextW + 36, Math.max(104, Math.max(nameEst, metaEst) + 38))
      const preferRightX = probeX + 16
      const rawX = (preferRightX + estPillW <= this.skyWidth - 12) ? preferRightX : (probeX - estPillW - 14)
      this.skyHoverPeekX = clamp(rawX, 12, Math.max(12, this.skyWidth - estPillW - 12))
      this.skyHoverPeekY = clamp(probeY - 48, 14, Math.max(14, this.skyHeight - 108))
      this.skyHoverPeekVisible = true
      this.startSkyHoverRefresh(probeX, probeY, seq)
    }, () => {
      this.skyHoverProbeInFlight = false
    })
  }

  private clearSkyHoverPeek(): void {
    this.skyHoverReqSeq += 1
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    this.stopSkyHoverRefresh()
    if (this.skyHoverPeekVisible) {
      this.skyHoverPeekVisible = false
    }
  }

  private handleSkyHoverMove(x: number, y: number): void {
    if (this.polarScopeStore.polarScopeVisible || this.tools.angleMeasureEnabled ||
      this.redLightOn || this.skyDragging ||
      this.skyWidth <= 0 || this.skyHeight <= 0) {
      this.clearSkyHoverPeek()
      return
    }
    if (this.skyHoverPeekVisible && distance(x, y, this.skyHoverAnchorX, this.skyHoverAnchorY) > 16) {
      this.skyHoverPeekVisible = false
      this.stopSkyHoverRefresh()
    }
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    const probeX = Math.round(x)
    const probeY = Math.round(y)
    const seq = ++this.skyHoverReqSeq
    this.stopSkyHoverRefresh()
    this.skyHoverTimer = setTimeout(() => {
      this.skyHoverTimer = -1
      this.probeSkyHoverAt(probeX, probeY, seq, false)
    }, 260) as number
  }

  // 常驻时钟胶囊悬停滚轮微调时间（±10 分钟 / 格），实时更新时钟显示与星空姿态。
  private scrubTimeByMinutes(deltaMinutes: number): void {
    this.clearSkyHoverPeek()
    const baseJd = this.lastSimulationJd > 2000000 ? this.lastSimulationJd : (Date.now() / 86400000.0 + 2440587.5)
    const nextJd = baseJd + deltaMinutes / 1440.0
    this.lastSimulationJd = nextJd
    this.dockClockText = jdToLocalTimeText(nextJd + this.utcOffsetHours / 24.0).substring(11, 16)
    this.syncSimulatedDateLabel(nextJd)
    this.commandPort().fire('setTimeToJD', nextJd.toFixed(8))
    this.resetPanelIdle()
  }

  // 视场 FOV 胶囊悬停滚轮精细缩放。
  private scrubFovFine(zoomIn: boolean): void {
    this.clearSkyHoverPeek()
    this.zoomStep(zoomIn ? 0.90 : 1.11)
    this.resetPanelIdle()
  }

  private detectGyroscopeHardwareSupported(): boolean {
    const gyroInfo = this.hostSensorPort.probeSensor('gyroscope')
    if (gyroInfo === undefined || HostSensorPort.isVirtualSensor(gyroInfo)) {
      hilog.info(0x0000, 'StellariumArkUI', '[gyro-probe] hardwareGyroSupported=false reason=%{public}s',
        gyroInfo === undefined ? 'no-gyro-sensor' : ('virtual:' + gyroInfo.sensorName))
      return false
    }
    const hasOrientation =
      this.hostSensorPort.probeSensor('rotation-vector') !== undefined ||
      this.hostSensorPort.probeSensor('orientation-fallback') !== undefined
    hilog.info(0x0000, 'StellariumArkUI', '[gyro-probe] hardwareGyroSupported=%{public}s gyro=%{public}s',
      hasOrientation.toString(), gyroInfo.sensorName)
    return hasOrientation
  }

  private toggleMusicFromQuickControl(): void {
    const now = Date.now()
    if (now - this.lastAudioQuickToggleMs < 250) { return }
    this.lastAudioQuickToggleMs = now
    this.resetPanelIdle()
    this.audioStore.toggleMusic()
    this.flashHint(this.audioStore.musicEnabled ? I18n.t('music_on_hint') : I18n.t('music_off_hint'))
  }

  /** 右上快捷区左上角 X（紧凑与展开/平板模式共用，靠右缘 18vp） */
  private compactTopQuickX(): number {
    return this.skyWidth - 18 - 44
  }

  private topQuickY(): number {
    return this.isExpandedLayout ? this.scriptControlSafeTop() : compactTopQuickY()
  }

  private topQuickHeight(): number {
    return this.gyroHardwareSupported ? 98 : 44
  }

  private isCompactTopQuickPoint(x: number, y: number): boolean {
    if (this.polarScopeStore.polarScopeVisible) { return false }
    if (this.isExpandedLayout && !this.expandedUiAllowed()) { return false }
    const qx = this.compactTopQuickX()
    const qy = this.topQuickY()
    const qh = this.topQuickHeight()
    return x >= qx - 8 && x <= qx + 52 && y >= qy - 8 && y <= qy + qh + 10
  }

  /**
 * 星图缩放按钮命中（vp）：返回 'in'（+放大）| 'out'（−缩小）| ''。
 * 几何必须与 panels/shell/PanelChromeExtras.ets 的 SkyZoomLayer 保持一致：
 * posX=dockLeft, posY=dockTop-104, padding-left 4, 两个 44x44 按钮间距 8。
 */
  private skyZoomButtonAt(x: number, y: number): string {
    if (this.panelVisible || this.polarScopeStore.polarScopeVisible) { return '' }
    // 几何与 SkyZoomLayer 共用 common/ui/ChromeGeometry：绘制位置和命中区域必须同源，
    // 否则两者会各自漂移（曾出现"点 + 无响应、点 − 变成放大"的整列错位）。
    const horizontal = this.chromeZoomHorizontal()
    const rowY = this.chromeRowY()
    const inTop = chromeZoomButtonTop(rowY, horizontal, 0)
    const outTop = chromeZoomButtonTop(rowY, horizontal, 1)
    const inLeft = chromeZoomButtonLeft(chromeRowPosXLeft(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()), horizontal, 0)
    const outLeft = chromeZoomButtonLeft(chromeRowPosXLeft(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()), horizontal, 1)
    const within = (v: number, start: number): boolean => v >= start && v <= start + CHROME_ZOOM_BUTTON_SIZE
    if (horizontal) {
      // 横排两枚按钮同一行、左右并排，靠 x 区分。
      if (within(y, inTop)) {
        if (within(x, inLeft)) { return 'in' }
        if (within(x, outLeft)) { return 'out' }
      }
      return ''
    }
    // 竖排两枚按钮同一列、上下排列，靠 y 区分（上 + 下 −）。
    if (within(x, inLeft)) {
      if (within(y, inTop)) { return 'in' }
      if (within(y, outTop)) { return 'out' }
    }
    return ''
  }

  private compactQuickIdAt(x: number, y: number): string {
    if (!this.isCompactTopQuickPoint(x, y)) { return '' }
    const qx = this.compactTopQuickX()
    const qy = this.topQuickY()
    if (x < qx || x > qx + 44) { return '' }
    if (!this.gyroHardwareSupported) {
      return (y >= qy && y <= qy + 44) ? 'audio' : ''
    }
    if (y >= qy && y <= qy + 44) { return 'gyro' }
    if (y >= qy + 54 && y <= qy + 98) { return 'audio' }
    return ''
  }

  // The native sky XComponent can consume ArkUI Button.onClick on phones.
  // Route these two high-frequency controls through the same coordinate path
  // as the tablet rail so their visual and touch regions always agree.
  private handleCompactTopQuickTap(x: number, y: number): boolean {
    if (!this.isCompactTopQuickPoint(x, y)) {
      return false
    }
    const quickId = this.compactQuickIdAt(x, y)
    if (quickId === 'gyro') {
      this.resetPanelIdle()
      if (!this.gyroStore.gyroscopeVisualEnabled()) this.syncEquatorialOffForGyro()
      this.gyroCtl().requestGyroscopeToggle(!this.gyroStore.gyroscopeVisualEnabled())
      return true
    }
    if (quickId === 'audio') {
      this.toggleMusicFromQuickControl()
      return true
    }
    return false
  }

  private handleCompactTopQuickTouch(event: TouchEvent): void {
    if (event.type === TouchType.Cancel) {
      this.compactQuickPressed = ''
      return
    }
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) { return }
    const windowX = points[0].windowX
    const windowY = points[0].windowY
    const x = typeof windowX === 'number' ? windowX : this.compactTopQuickX() + (points[0].x ?? 0)
    const y = typeof windowY === 'number' ? windowY : compactTopQuickY() + (points[0].y ?? 0)
    if (event.type === TouchType.Down) {
      this.skyInputCtl().stopSkyInertia()
      this.skyTouchFeedback = false
      this.compactQuickPressed = this.compactQuickIdAt(x, y)
      return
    }
    if (event.type === TouchType.Up) {
      this.compactQuickPressed = ''
      this.handleCompactTopQuickTap(x, y)
    }
  }

  private isExpandedDetailSummaryPoint(x: number, y: number): boolean {
    if (!useExpandedDetailSummary() || !canShowExpandedDetailSummary(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)) { return false }
    const sx = this.expandedDetailSummaryX()
    const sy = this.expandedDetailSummaryY()
    return x >= sx - 8 && x <= sx + expandedDetailSummaryWidth(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN) + 8 && y >= sy - 8 && y <= sy + expandedDetailSummaryHeight() + 8
  }

  private handleExpandedDetailSummaryTap(x: number, y: number): boolean {
    if (!this.isExpandedDetailSummaryPoint(x, y)) { return false }
    const sx = this.expandedDetailSummaryX()
    const sy = this.expandedDetailSummaryY()
    const sw = expandedDetailSummaryWidth(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
    if (y <= sy + 42 && x >= sx + sw - 40) {
      this.dismissObjectInspector()
      return true
    }
    return true
  }

  private handleObjectInspectorDragTouch(event: TouchEvent): void {
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) { return }
    const point = points[0]
    const x = touchScreenX(point)
    const y = touchScreenY(point)
    if (event.type === TouchType.Down) {
      this.objectCardDragging = true
      this.objectCardDragStartX = x
      this.objectCardDragStartY = y
      this.objectCardDragStartOffsetX = this.cardOffsetX
      this.objectCardDragStartOffsetY = this.cardOffsetY
      this.skyInputCtl().stopSkyInertia()
      this.resetPanelIdle()
      return
    }
    if (event.type === TouchType.Move && this.objectCardDragging) {
      this.cardOffsetX = this.objectCardDragStartOffsetX + x - this.objectCardDragStartX
      this.cardOffsetY = this.objectCardDragStartOffsetY + y - this.objectCardDragStartY
      return
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.objectCardDragging = false
      const baseX = baseBottomCardX(this.isExpandedLayout, this.isFoldHoverLayout, this.skyWidth, this.EDGE_MARGIN, this.bottomCardWidth())
      const baseY = this.isFoldHoverLayout ? this.baseHoverBottomCardY() : baseBottomCardY(this.isExpandedLayout, this.skyHeight, this.EDGE_MARGIN, this.scriptControlSafeTop())
      const width = this.detailCardWidth()
      const height = this.detailCardHeight()
      this.cardOffsetX = this.clampedObjectCardOffsetX(baseX, width)
      this.cardOffsetY = this.clampedObjectCardOffsetY(baseY, height)
    }
  }

  private isCompactMorePoint(x: number, y: number): boolean {
    if (this.isExpandedLayout) {
      return false
    }
    return y >= this.skyHeight - 92 && x >= this.skyWidth * 0.72 && x <= this.skyWidth - 18
  }

  private dockActionAt(x: number, y: number): ShellAction | null {
    if (!isDockPoint(x, y, this.polarScopeStore.polarScopeVisible, this.isExpandedLayout, this.skyWidth, this.skyHeight, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent(), this.dockTop(), this.dockHeight())) {
      return null
    }
    const actions = this.canonicalDockActions()
    if (actions.length === 0) {
      return null
    }
    const padding = this.isExpandedLayout ? 8 : 12
    const usableLeft = dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()) + padding
    const usableWidth = Math.max(1, dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()) - padding * 2)
    const itemWidth = usableWidth / actions.length
    const index = Math.floor((x - usableLeft) / itemWidth)
    return index >= 0 && index < actions.length ? actions[index] : null
  }

  private activateDockAction(item: ShellAction): void {
    const now = Date.now()
    if (item.panel === this.lastDockActionPanel && now - this.lastDockActionAt < 360) {
      return
    }
    this.lastDockActionPanel = item.panel
    this.lastDockActionAt = now
    void this.haptics().menu()
    AudioEngine.getInstance().playUiCue(
      (this.panelVisible && this.currentDockRootOwner() === item.panel) ? 'panel_close' : 'panel_open'
    )
    if (item.panel === 'object') {
      this.showFullObjectInspector()
      return
    }
    // 再次点击当前已打开的同一 Dock 入口：保存当前页面/滚动状态并收起面板。
    if (this.panelVisible && this.currentDockRootOwner() === item.panel) {
      this.closePanel(true)
      return
    }
    // 切换到另一个 Dock 入口前，先保留原入口的页面位置。
    if (this.panelVisible) {
      this.saveCurrentDockPanelMemory()
    }
    const saved = this.dockPanelMemory.get(item.panel)
    if (saved !== undefined && saved.activePanel.length > 0 &&
        panelRouteRoot(saved.activePanel) === item.panel) {
      this.panelNavigationStack = saved.stack.slice()
      this.panelNavigationDepth = saved.stack.length
      this.viewTab = saved.viewTab
      this.configTab = saved.configTab
      const scrollKey = this.currentPanelScrollKey(saved.activePanel)
      this.pendingScrollRestoreOffsetY = this.panelScrollOffsets.get(scrollKey) ?? 0
      this.setPanel(saved.activePanel, true, true)
      return
    }
    // 旧会话可能留下跨域记忆（例如“更多”名下存了图层）；丢弃后打开入口本页。
    if (saved !== undefined) this.dockPanelMemory.delete(item.panel)
    this.pendingScrollRestoreOffsetY = this.panelScrollOffsets.get(this.currentPanelScrollKey(item.panel)) ?? 0
    this.setPanel(item.panel)
  }

  private activateDockAtLocal(x: number, y: number): void {
    const actions = this.canonicalDockActions()
    const width = dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent())
    const index = dockItemIndex(x, y, width, this.dockHeight(), actions.length, this.isExpandedLayout ? 8 : 12)
    if (index >= 0) this.activateDockAction(actions[index])
  }

  private handleDockTouch(event: TouchEvent, localToDock: boolean = false): void {
    event.stopPropagation()
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) { return }
    this.notePanelTouch(event)
    const x = touchScreenX(points[0])
    const y = touchScreenY(points[0])
    if (event.type === TouchType.Down) {
      this.dockTouchActive = true
      this.skyInputCtl().stopSkyInertia()
      hilog.info(0x0000, 'StellariumArkUI', '[DOCK] down screen=%{public}d,%{public}d left=%{public}d top=%{public}d width=%{public}d', Math.round(x), Math.round(y), Math.round(dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent())), Math.round(this.dockTop()), Math.round(dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent())))
      return
    }
    if (event.type === TouchType.Up) {
      if (this.dockTouchActive) {
        this.dockTouchActive = false
        if (localToDock) {
          this.activateDockAtLocal(points[0].x, points[0].y)
          return
        }
        const item = this.dockActionAt(x, y)
        hilog.info(0x0000, 'StellariumArkUI', '[DOCK] up screen=%{public}d,%{public}d item=%{public}s', Math.round(x), Math.round(y), item === null ? 'none' : item.panel)
        if (item !== null) { this.activateDockAction(item) }
      }
      return
    }
    if (event.type === TouchType.Cancel) {
      this.dockTouchActive = false
    }
  }

  // 底部详情卡片触摸交互：只处理头部关闭按钮，
  // Swiper body 区域返回 false，让 Swiper 自身手势系统处理水平滑动。
  private handleInfoWinTap(x: number, y: number): boolean {
    if (!isObjectDetailCardPoint(x, y, this.objectDetailStore.isObjectDetailCardRendered(this.infoWindowStore.infoWinVisible), this.detailCardX(), this.detailCardY(), this.detailCardWidth(), this.detailCardHeight())) { return false }
    const bcX = this.detailCardX()
    const bcY = this.detailCardY()
    const bcW = this.detailCardWidth()
    // 只处理头部区域（前 ~48px：名称 + 类型 + 关闭按钮）
    const headerH = 48
    if (y <= bcY + headerH) {
      const closeW = 40
      if (x >= bcX + bcW - closeW) {
        this.dismissObjectInspector()
        return true
      }
      // 头部其他区域点击不做任何操作
      return true
    }
    // Swiper body 区域也消费触摸，防止详情卡内点击穿透到星图选星。
    // Swiper 的水平滑动仍由 ArkUI 组件自身处理。
    return true
  }

// ===== 几何与布局 =====

  // （定时器自持；面板路由 / refreshState / flashHint 经 BehaviorHostHooks，叠层几何与桥回包 flags
  // 抽取经 PolarScopeHostHooks）。宿主保留叠层几何 polarScopeTopInset / polarScopeControlWidth /
  // polarScopeFooterHeight（A-保留 51，PolarScopeOverlay 以 @Prop 消费）与命中区。

  private polarScopeTopInset(): number {
    const safeTop = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    return Math.max(8, safeTop + 8)
  }

  private polarScopeControlWidth(): number {
    return Math.max(0, Math.min(520, this.skyWidth - 32))
  }

  private polarScopeFooterHeight(): number {
    return this.isExpandedLayout ? 148 : 176
  }

  private mediaPreviewTopInset(): number {
    const safeTop = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    return Math.max(18, safeTop + 12)
  }

  private viewCoordinateOverlayWidth(): number {
    return Math.min(this.isExpandedLayout ? 310 : 270, Math.max(210, this.skyWidth - 32))
  }

  private viewCoordinateOverlayLeft(): number {
    const base = Math.max(16, (this.skyWidth - this.viewCoordinateOverlayWidth()) / 2)
    return base + this.clampedViewCoordinateOffsetX(base)
  }

  private viewCoordinateOverlayTop(): number {
    const base = this.isFoldHoverLayout ? 52 : (this.isExpandedLayout ? 64 : 102)
    return base + this.clampedViewCoordinateOffsetY(base)
  }

  private clampedViewCoordinateOffsetX(base: number): number {
    const width = this.viewCoordinateOverlayWidth()
    return clamp(this.viewCoordinateOffsetX, 8 - base, this.skyWidth - width - 8 - base)
  }

  private clampedViewCoordinateOffsetY(base: number): number {
    const height = 92
    return clamp(this.viewCoordinateOffsetY, 8 - base, this.skyHeight - height - 8 - base)
  }

  // 顶层 HostLocationPort 适配器）。


  private scriptControlSafeTop(): number {
    const safeTop = this.getUIContext().px2vp(Math.max(0, this.screenSafeTopPixels))
    return Math.max(this.EDGE_MARGIN, safeTop + 12)
  }

  private guideCardWidth(): number { return Math.max(200, Math.min(440, this.skyWidth - 24)) }

  // ── 顶部搜索栏（中等宽度，点击打开搜索面板） ──
  private bottomCardX(): number {
    const base = baseBottomCardX(this.isExpandedLayout, this.isFoldHoverLayout, this.skyWidth, this.EDGE_MARGIN, this.bottomCardWidth())
    return base + this.clampedObjectCardOffsetX(base, this.bottomCardWidth())
  }

  private bottomCardY(): number {
    const base = baseBottomCardY(this.isExpandedLayout, this.skyHeight, this.EDGE_MARGIN, this.scriptControlSafeTop())
    return base + this.clampedObjectCardOffsetY(base, this.bottomCardHeight())
  }

  // 时间面板打开时，详情卡切换为轻量卡（原一阶段浮标形态）：位置/尺寸沿用浮标几何，
  // 关闭时间面板后回到极简大卡几何；两套几何共用同一个卡片容器，由壳层动画做真实形变。
  private isTimePanelActive(): boolean {
    return this.panelVisible && this.activePanel === 'time'
  }

  private detailCardX(): number {
    return this.isTimePanelActive() ? this.selectionPillX() : this.bottomCardX()
  }

  private detailCardY(): number {
    if (this.isTimePanelActive()) {
      return this.selectionPillY()
    }
    return this.isFoldHoverLayout ? this.hoverBottomCardY() : this.bottomCardY()
  }

  private detailCardWidth(): number {
    return this.isTimePanelActive() ? this.selectionPillWidth() : this.bottomCardWidth()
  }

  private detailCardHeight(): number {
    return this.isTimePanelActive() ? this.selectionPillHeight() : this.bottomCardHeight()
  }

  private selectionPillWidth(): number {
    if (this.isExpandedLayout) {
      const dockW = expandedDockWidth(this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
      const desired = clamp(this.skyWidth * 0.56, 356, 400)
      if (this.panelVisible) {
        const freeLeft = expandedDockOccupiedLeft(true, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
        const freeW = Math.max(220, this.skyWidth - this.EDGE_MARGIN - freeLeft)
        return clamp(desired, Math.min(240, freeW), Math.min(dockW, freeW))
      }
      // 面板关闭时给左下 FOV+横排缩放、右下时钟留出对称余量，同时保证标题与星等完整显示。
      const centerSpan = Math.max(240, this.skyWidth - (this.EDGE_MARGIN + 104) * 2)
      return clamp(desired, Math.min(248, centerSpan), Math.min(dockW, centerSpan))
    }
    if (this.isFoldHoverLayout) {
      return clamp(this.skyWidth * 0.50, 276, 380)
    }
    // 手机紧凑模式：紧贴顶部左缘，右侧为右上角陀螺仪/音频快捷列留出 10vp 间距。
    const avail = this.compactTopQuickX() - 16 - 10
    return clamp(avail, Math.min(220, Math.max(190, avail)), 340)
  }

  private selectionPillHeight(): number {
    return this.selectionPillWidth() < 310 ? 76 : 58
  }

  private selectionPillX(): number {
    const w = this.selectionPillWidth()
    if (this.isExpandedLayout) {
      const dockL = expandedDockLeft(this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
      const dockW = expandedDockWidth(this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
      const freeLeft = this.panelVisible
        ? expandedDockOccupiedLeft(true, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
        : this.EDGE_MARGIN
      const centered = dockL + Math.max(0, (dockW - w) / 2)
      return Math.max(freeLeft, Math.min(this.skyWidth - w - this.EDGE_MARGIN, centered))
    }
    if (this.isFoldHoverLayout) {
      return Math.max(12, Math.min(this.skyWidth - w - 12, (this.skyWidth - w) / 2))
    }
    return 16
  }

  private selectionPillY(): number {
    const h = this.selectionPillHeight()
    if (this.isExpandedLayout) {
      const safeTop = this.scriptControlSafeTop()
      const aboveDock = this.dockTop() - h - 14
      return Math.max(safeTop, aboveDock)
    }
    if (this.isFoldHoverLayout) {
      return Math.max(this.hoverConsoleTop() + 10, this.dockTop() - h - 12)
    }
    // 手机紧凑模式：对齐右上角快捷区顶部基线并尊重状态栏安全区，展开为顶部大详情卡时原地衔接。
    return Math.max(compactTopQuickY(), this.scriptControlSafeTop())
  }

  private clampedObjectCardOffsetX(base: number, width: number): number {
    return clamp(this.cardOffsetX, 8 - base, this.skyWidth - width - 8 - base)
  }

  private clampedObjectCardOffsetY(base: number, height: number): number {
    const top = this.scriptControlSafeTop()
    const bottom = this.isExpandedLayout ? this.skyHeight - 8 : this.compactPanelBottom()
    return clamp(this.cardOffsetY, top - base, Math.max(top, bottom - height) - base)
  }

  private bottomCardWidth(): number {
    // 手机详情卡保持左右对称留白，避免视觉上贴住右侧边框。
    if (!this.isExpandedLayout && !this.isFoldHoverLayout) { return Math.min(380, Math.max(286, this.skyWidth - 58)) }
    if (!this.isExpandedLayout) { return Math.min(318, Math.max(280, this.skyWidth - 52)) }
    // Keep the same responsive width while other panels open and close.
    return clamp(this.skyWidth * 0.38, 340, 480)
  }

  private bottomCardHeight(): number {
    // 观测极简卡：内容只有页头 + 三 tag + 按钮行（见 ObjectDetailCardHeader 的取值），
    // 高度必须与内容一致，否则卡内会留大片空底（展开态仍走下面的全量高度）。
    if (this.infoWindowStore.observeCompact()) {
      return this.observeCompactCardHeight()
    }
    if (this.isExpandedLayout) { return Math.min(440, Math.max(360, this.skyHeight - 176)) }
    const available = Math.max(120, this.compactPanelBottom() - this.scriptControlSafeTop())
    if (this.isFoldHoverLayout) { return Math.min(380, available, Math.max(120, this.compactPanelBottom() - this.hoverConsoleTop() - 20)) }
    return Math.min(available, clamp(this.skyHeight * 0.56, 320, 420))
  }

  // 观测极简卡高度 = 拖拽柄 26 + 标题行 (16 内边距 + 36 聚焦圈) + 三 tag 行 (3+46+7) + 下沿箭头条 28。
  private observeCompactCardHeight(): number {
    return 26 + 52 + 56 + 28
  }

  private expandedDetailSummaryX(): number {
    const base = baseExpandedDetailSummaryX(this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)
    return base + this.clampedObjectCardOffsetX(base, expandedDetailSummaryWidth(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN))
  }

  private expandedDetailSummaryY(): number {
    // 上移：原先 +84 使小详情卡偏中，遮挡视野中心；贴近顶部留出更多星空可视区
    const base = baseExpandedDetailSummaryY(this.EDGE_MARGIN)
    return base + this.clampedObjectCardOffsetY(base, expandedDetailSummaryHeight())
  }

  // 平板检查器固定贴在左侧：保留大部分星图，并给底部 Dock 留出触控空间。
  private tabletInspectorWidth(): number {
    return clamp(this.skyWidth * 0.32, 340, 390)
  }

  private tabletInspectorX(): number {
    const base = baseTabletInspectorX(this.EDGE_MARGIN)
    return base + this.clampedObjectCardOffsetX(base, this.tabletInspectorWidth())
  }

  private tabletInspectorY(): number {
    const base = baseTabletInspectorY(this.EDGE_MARGIN)
    return base + this.clampedObjectCardOffsetY(base, tabletInspectorHeight(this.skyHeight, this.EDGE_MARGIN))
  }

  private compactObjectPeekWidth(): number {
    // Keep the selected-object peek entirely clear of the right-side gyro and
    // audio controls. On narrow phones the old 250vp minimum overlapped them.
    const quickLeft = this.compactTopQuickX()
    return Math.min(Math.max(210, quickLeft - 34), 320)
  }

  private compactObjectPeekX(): number {
    const base = this.baseCompactObjectPeekX()
    return base + this.clampedObjectCardOffsetX(base, this.compactObjectPeekWidth())
  }

  private baseCompactObjectPeekX(): number {
    const quickLeft = this.compactTopQuickX()
    const rightBound = quickLeft - 14
    return Math.max(16, Math.min((this.skyWidth - this.compactObjectPeekWidth()) / 2, rightBound - this.compactObjectPeekWidth()))
  }

  private compactObjectPeekY(): number {
    const base = baseCompactObjectPeekY()
    return base + this.clampedObjectCardOffsetY(base, 72)
  }

  private hoverBottomCardY(): number {
    const base = this.baseHoverBottomCardY()
    return base + this.clampedObjectCardOffsetY(base, this.bottomCardHeight())
  }

  private baseHoverBottomCardY(): number {
    return Math.max(this.scriptControlSafeTop(), this.compactPanelBottom() - this.bottomCardHeight())
  }

  private compactPanelUsableHeight(): number {
    if (this.isFoldHoverLayout) {
      return Math.max(120, Math.min(520, this.compactPanelBottom() - this.hoverConsoleTop() - 12))
    }
    return Math.max(120, this.compactPanelBottom() - this.scriptControlSafeTop() - 16)
  }

  private hoverSkyPaneHeight(): number {
    const angle = clamp(this.responsiveFoldAngle(), 55, 150)
    const ratio = clamp(0.43 + ((angle - 55) / 95) * 0.13, 0.43, 0.56)
    return clamp(this.skyHeight * ratio, 240, Math.max(280, this.skyHeight - 320))
  }

  private hoverConsoleTop(): number {
    return this.hoverSkyPaneHeight() + 10
  }

  private hoverPanelTop(): number {
    return this.compactPanelTop()
  }

  // ── 快捷面板二期：自定义（拖动-替换）──
  // 12 格顺序（条目 id 序列，长度恒 12）。编辑态只在内存里改，「完成」才落盘；返回 / 点面板外即丢弃。
  // 顺序与编辑态全部收在面板自己的 store（QuickPanelStore，定义在 panels/panels/QuickPanel.ets）：
  // 进入 / 提交 / 丢弃 / 恢复默认 / 拖动-替换都是 store 的方法，宿主只持有实例并注入落盘与提示 hooks。
  @State private quickPanelStore: QuickPanelStore = new QuickPanelStore()
  // 快捷面板扩展候选区滚动器（有限位可视区内部滚动，顶部 12 格始终锚定）。
  private quickCandidateScroller: Scroller = new Scroller()
  // 快捷面板阻尼拉升偏移（vp）与视觉蓄力进度（0..1）：上滚/上拉越过阻尼阈值后弹入长限位。
  @State private quickDampOffset: number = 0
  @State private quickDampProgress: number = 0
  // 快捷面板二梯队特殊星表开关态与桌面沉浸全屏态。
  @State private quickExoplanetsOn: boolean = false
  @State private quickPulsarsOn: boolean = false
  @State private quickQuasarsOn: boolean = false
  @StorageProp('stellariumDesktopFullscreen') private desktopFullscreenOn: boolean = false
  private quickWheelAccum: number = 0
  private quickWheelResetTimer: number = -1
  private quickTouchActive: boolean = false
  private quickTouchStartY: number = 0
  private quickTouchSnapped: boolean = false

  private quickRubberBand(raw: number, maxSpan: number, coeff: number): number {
    if (raw <= 0) return 0
    return maxSpan * (1 - Math.exp(-raw / coeff))
  }

  private resetQuickDampingImmediate(): void {
    if (this.quickWheelResetTimer >= 0) {
      clearTimeout(this.quickWheelResetTimer)
      this.quickWheelResetTimer = -1
    }
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    this.stopSkyHoverRefresh()
    this.quickWheelAccum = 0
    this.quickTouchActive = false
    this.quickTouchSnapped = false
    this.quickDampOffset = 0
    this.quickDampProgress = 0
  }

  private snapQuickDampingBack(): void {
    if (this.quickWheelResetTimer >= 0) {
      clearTimeout(this.quickWheelResetTimer)
      this.quickWheelResetTimer = -1
    }
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    this.stopSkyHoverRefresh()
    this.quickWheelAccum = 0
    if (this.quickDampOffset === 0 && this.quickDampProgress === 0) return
    this.getUIContext().animateTo({
      duration: 280, curve: curves.springMotion(0.46, 0.86)
    }, () => {
      this.quickDampOffset = 0
      this.quickDampProgress = 0
    })
  }

  private commitQuickExpandState(expanded: boolean): void {
    if (this.quickWheelResetTimer >= 0) {
      clearTimeout(this.quickWheelResetTimer)
      this.quickWheelResetTimer = -1
    }
    if (this.skyHoverTimer >= 0) {
      clearTimeout(this.skyHoverTimer)
      this.skyHoverTimer = -1
    }
    this.stopSkyHoverRefresh()
    this.quickWheelAccum = 0
    void this.haptics().menu()
    this.getUIContext().animateTo({
      duration: 340, curve: curves.springMotion(0.46, 0.86),
      onFinish: () => { this.panelDragging = false }
    }, () => {
      this.quickDampOffset = 0
      this.quickDampProgress = 0
      this.compactPanelDragOffsetY = 0
      this.expandedPanelDragOffsetY = 0
      this.quickPanelStore.setExpanded(expanded)
    })
    this.publishUiPanelState()
    this.scheduleSelectedObjectForUiChange(360)
  }

  private isQuickCandidateAtTop(): boolean {
    try {
      const off = this.quickCandidateScroller.currentOffset()
      return !off || off.yOffset <= 1
    } catch (_) {
      return true
    }
  }

  // 鼠标滚轮 / 触控板双指滚动：短限位下上滚（展示下方内容）带阻尼拉长，越过阈值后整体弹开变长；
  // 展开态滚回顶部后再反向滚动越过阻尼则收回短限位。
  private handleQuickPanelAxis(event: AxisEvent): void {
    if (this.activePanel !== 'quick' || this.quickPanelStore.editable) return
    if (event.action === AxisAction.CANCEL || event.action === AxisAction.END) {
      this.snapQuickDampingBack()
      return
    }
    const vertical = event.getVerticalAxisValue()
    if (!Number.isFinite(vertical) || Math.abs(vertical) < 0.001) return
    const EXPAND_THRESHOLD = 42
    const COLLAPSE_THRESHOLD = 52
    if (!this.quickPanelStore.expanded) {
      if (vertical > 0) {
        this.quickWheelAccum += vertical
        const progress = clamp(this.quickWheelAccum / EXPAND_THRESHOLD, 0, 1)
        if (this.quickWheelAccum >= EXPAND_THRESHOLD) {
          this.commitQuickExpandState(true)
          return
        }
        this.quickDampOffset = this.quickRubberBand(this.quickWheelAccum * 0.65, 28, 30)
        this.quickDampProgress = progress
        if (this.quickWheelResetTimer >= 0) clearTimeout(this.quickWheelResetTimer)
        this.quickWheelResetTimer = setTimeout(() => {
          this.quickWheelResetTimer = -1
          this.snapQuickDampingBack()
        }, 280) as number
      } else if (this.quickWheelAccum > 0) {
        this.snapQuickDampingBack()
      }
      return
    }
    // 展开态：候选区在顶部且继续向上回滚时给反向阻尼，越过阈值收起。
    if (vertical < 0 && this.isQuickCandidateAtTop()) {
      this.quickWheelAccum += Math.abs(vertical)
      if (this.quickWheelAccum >= COLLAPSE_THRESHOLD) {
        this.commitQuickExpandState(false)
        return
      }
      this.quickDampOffset = -this.quickRubberBand(this.quickWheelAccum * 0.45, 22, 28)
      if (this.quickWheelResetTimer >= 0) clearTimeout(this.quickWheelResetTimer)
      this.quickWheelResetTimer = setTimeout(() => {
        this.quickWheelResetTimer = -1
        this.snapQuickDampingBack()
      }, 280) as number
    } else if (vertical > 0 && this.quickWheelAccum > 0) {
      this.snapQuickDampingBack()
    }
  }

  // 触屏上滑/下滑阻尼限位（面板正文内任意位置上滑即可越过阻尼展开，无需精准抓顶部细条）。
  private handleQuickPanelTouch(event: TouchEvent): void {
    if (this.activePanel !== 'quick' || this.quickPanelStore.editable) return
    const points = event.touches.length > 0 ? event.touches : event.changedTouches
    if (points.length === 0) return
    const y = touchWindowY(points[0])
    if (event.type === TouchType.Down) {
      this.quickTouchActive = true
      this.quickTouchStartY = y
      this.quickTouchSnapped = false
      return
    }
    if (event.type === TouchType.Move && this.quickTouchActive && !this.quickTouchSnapped) {
      const dy = y - this.quickTouchStartY
      if (!this.quickPanelStore.expanded && dy < -6) {
        const raw = -dy - 6
        if (raw >= 44) {
          this.quickTouchSnapped = true
          this.commitQuickExpandState(true)
          return
        }
        this.quickDampOffset = this.quickRubberBand(raw, 28, 34)
        this.quickDampProgress = clamp(raw / 44, 0, 1)
      } else if (this.quickPanelStore.expanded && dy > 10 && this.isQuickCandidateAtTop()) {
        const raw = dy - 10
        if (raw >= 52) {
          this.quickTouchSnapped = true
          this.commitQuickExpandState(false)
          return
        }
        this.quickDampOffset = -this.quickRubberBand(raw, 22, 34)
      }
      return
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.quickTouchActive = false
      if (!this.quickTouchSnapped) {
        this.snapQuickDampingBack()
      }
      this.quickTouchSnapped = false
    }
  }

  private toggleDesktopFullscreen(enable: boolean): void {
    void (async (): Promise<void> => {
      try {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext
        const mainWin = await window.getLastWindow(context)
        if (enable) {
          if (canIUse('SystemCapability.Window.SessionManager')) {
            await mainWin.maximize(window.MaximizePresentation.ENTER_IMMERSIVE)
            try { await mainWin.setTitleAndDockHoverShown(true, true) } catch (_) {}
          } else {
            await mainWin.setWindowLayoutFullScreen(true)
          }
          AppStorage.setOrCreate('stellariumDesktopFullscreen', true)
        } else {
          if (canIUse('SystemCapability.Window.SessionManager')) {
            await mainWin.recover()
          } else {
            await mainWin.setWindowLayoutFullScreen(false)
          }
          AppStorage.setOrCreate('stellariumDesktopFullscreen', false)
        }
      } catch (err) {
        hilog.warn(0x0000, 'StellariumArkUI', '[fullscreen] toggle failed: %{public}s', JSON.stringify(err))
      }
    })()
  }

  // 标题栏动作按钮的标签：图层面板 = 清除坐标与标记；快捷面板 = 进入 / 退出自定义（编辑态）。
  // 空串即不渲染该按钮（PanelHeader 既有约定）。
  private panelHeaderActionLabel(): string {
    if (this.activePanel === 'layers') return '清除坐标与标记'
    // Location panel: one-tap GPS on the title bar, left of the close button.
    // Earth-only; other bodies keep only the close button.
    if (this.activePanel === 'place') {
      return this.sessionToolStore.observerPlanet === 'Earth' ? I18n.t('i0052') : ''
    }
    if (this.activePanel === 'quick') {
      return I18n.t(this.quickPanelStore.editable ? 'quick_customize_done' : 'quick_customize')
    }
    return ''
  }

  // 快捷面板要求动作按钮「只出图标不出文字」：自定义=铅笔、完成=勾。其余面板返回空串走文字路径。
  private panelHeaderActionIcon(): string {
    if (this.activePanel !== 'quick') return ''
    return this.quickPanelStore.editable ? 'check' : 'edit'
  }

  private handlePanelHeaderAction(): void {
    if (this.activePanel === 'quick') {
      this.quickPanelStore.toggleEdit()
      this.publishUiPanelState()
      return
    }
    if (this.activePanel === 'layers') { this.layerCtl().clearMarkingLayers(); return }
    if (this.activePanel === 'place' && this.sessionToolStore.observerPlanet === 'Earth') {
      void this.locationCtl().useDeviceLocation()
    }
  }

  // 快捷面板高度按内容算（标题栏 + 两行图标；编辑态再加候选带与操作条），只用于该面板（见 QUICK-ACTIONS-PANEL-PLAN §6/§13.5）。
  // 单元格宽由面板内宽均分（QuickActionCell 是 layoutWeight(1) + aspectRatio(1)），所以高度可预知；
  // 容器高度与内容一致时 Scroll 不会把内容垂直居中，图标就贴着标题栏。
  //
  // 但格子宽度是「均分后的浮点值」，ArkUI 落布局时会把它对齐到整物理像素，且取整方向不保证向下：
  // 直接拿理论值当高度就会比真实两行矮一点点（计划 §12.6 第 4 条实测视口 112.7vp < 真实两行 113.3vp，
  // 密度 3.5 下差约 2px），第二行下沿随即被 Scroll 视口切掉。故这里把格子显式**向上**对齐到整物理像素，
  // 让由它推出的面板高度必定不小于图标的真实高度 —— 宁可多出不足 1px 的空白，也不切掉图标。
  private quickPanelGridCellSize(): number {
    const inner = this.isExpandedLayout
      ? this.panelWidth - 36
      : (this.isFoldHoverLayout ? this.skyWidth * 0.64 : this.skyWidth * 0.94) - this.compactPanelHorizontalPadding() * 2
    // 分子扣掉 5 个格间隙（QuickActionGrid 的 Row space = 4）。
    const cell = Math.max((inner - 20) / 6, 40)
    const density = this.getUIContext().vp2px(1)
    if (!(density > 0)) return cell
    return Math.ceil(cell * density) / density
  }

  private quickPanelContentHeight(): number {
    const cell = this.quickPanelGridCellSize()
    // 槽位固定两行（行宽 6）。
    const slots = cell * 2 + 6
    // 展开/编辑态才出现：分隔线（上距 10 + 高 1）+ 有限位候选区（最多展示 QUICK_EXPANDED_VISIBLE_ROWS 行，
    // 其余行在独立 Scroll 内顺滑滚动，避免面板无限撑高）。
    const showMore = this.quickPanelStore.expanded || this.quickPanelStore.editable
    const visibleCandidateRows = showMore ? quickCandidateVisibleRowsFor(this.quickPanelStore.order) : 0
    const candidates = visibleCandidateRows > 0
      ? (10 + 1 + 12 + visibleCandidateRows * cell + (visibleCandidateRows - 1) * 6 + 4)
      : 18
    const editableExtra = this.quickPanelStore.editable ? (8 + 28) : 0
    // 开启转动手机（陀螺仪）且非编辑态时，下方伸出 38vp 的「AR 实景相机」快捷标签（受 AR_FEATURE_ENABLED 门控）。
    const arTabExtra = (AR_FEATURE_ENABLED && this.gyroStore.gyroscopeVisualEnabled() && !this.quickPanelStore.editable) ? (10 + 38) : 0
    const grid = slots + arTabExtra + candidates + editableExtra + this.getUIContext().px2vp(4)
    const header = this.timeStore.panelSubtitle(this.activePanel).length > 0 ? 56 : 44
    const damp = this.quickPanelStore.editable ? 0 : this.quickDampOffset
    if (this.isExpandedLayout) {
      // PanelHandle 高 30（28 + margin 2），floatingPanel 内边距 18。
      const height = 18 + 30 + header + 14 + grid + 18 + damp
      return clamp(height, 160, this.expandedPanelUsableHeight())
    }
    // PanelHandle 高 30（28 + margin 2），compactPanel 内边距 top 12 / bottom 16。
    const height = 12 + 30 + header + 14 + grid + 16 + damp
    return clamp(height, 160, this.compactPanelUsableHeight())
  }

  private compactPanelHeight(): number {
    if (this.activePanel === 'quick') {
      // quick 的高度完全由内容决定（展开态切换时由面板的 .animation 过渡），
      // 拖动只负责跨阈值切换展开态。
      return this.quickPanelContentHeight()
    }
    const usable = this.compactPanelUsableHeight()
    if (this.activePanel === 'time') {
      // 与平板共用同一套时间面板高度：只展开到“时间轮 + 倒带/停止/实时”一行；
      // 日出/中天/日落及以下内容留在面板内 Scroll，不再用 0.6/0.9 的通用吸附高度。
      return this.timePanelSpeedHeight(usable, true)
    }
    const minH = Math.min(usable, 280)
    if (this.activePanel === 'more' && this.morePanelContentHeight > 0) {
      // 内容实测前沿用 0.9 吸附高度；实测后按内容收口，末行直接贴齐面板
      // 底边，不再保留固定高度差或额外底部留白。
      const fitted = this.panelTopChromeHeight(true) + this.morePanelContentHeight
      return clamp(Math.min(fitted, usable * this.compactPanelSnapRatio), minH, usable)
    }
    return clamp(usable * this.compactPanelSnapRatio - this.compactPanelDragOffsetY, minH, usable)
  }

  // 紧凑面板滚动内容的底部留白：快捷/时间只留少量呼吸空间；
  // 「更多功能」高度仍按内容收口，50vp 只作为滚到末尾时的尾部空间，打开时不会露出空白。
  private compactPanelBottomPadding(): number {
    if (this.activePanel === 'quick') return 16
    if (this.activePanel === 'time') return 20
    return 50
  }

  // 时间面板（手机紧凑 / 平板展开）共用的展开高度：实际顶部 chrome + 时间轮/速度栏
  // 内容高度 + 少量底部留白。块高度未测得时按可用高度的 0.6 兜底。
  // 不能再叠加固定标题栏常量：控制缩放/副标题会改变 header 高度，手算会多出
  // 约 20vp，把下一行快捷 chips 的顶部露在面板底边。
  private timePanelSpeedHeight(usable: number, isCompact: boolean): number {
    const block = this.timeSpeedBlockHeight
    if (block <= 0) return Math.min(usable * 0.6, usable)
    const bottomInset = isCompact ? 8 : 18
    return Math.min(this.panelTopChromeHeight(isCompact) + block + bottomInset, usable)
  }

  // 抓手拖动或面板内容滚动时，整块 backdropBlur 每帧都要重算滤镜缓存；
  // 两者都先关掉模糊/阴影，静止后再恢复（见下方 Scroll 的 onScrollStart/Stop）。
  private panelChromeBusy(): boolean {
    return this.panelDragging || this.panelScrolling || this.timeWheelStore.timeWheelDragging
  }

  private updateCompactPanelDrag(offsetY: number): void {
    if (!this.panelDragging) this.panelDragging = true
    const usable = this.compactPanelUsableHeight()
    this.compactPanelDragOffsetY = clamp(offsetY, -usable * 0.34, usable * 0.12)
    if (this.activePanel === 'quick') {
      // 阻尼拉升预览：越过阈值前只做阻尼拉长，不提前跳变；松手或越过限位后再弹入目标态。
      if (!this.quickPanelStore.expanded && offsetY < 0) {
        const raw = -offsetY
        this.quickDampOffset = this.quickRubberBand(raw, 28, 34)
        this.quickDampProgress = clamp(raw / 36, 0, 1)
      } else if (this.quickPanelStore.expanded && offsetY > 0) {
        this.quickDampOffset = -this.quickRubberBand(offsetY, 22, 34)
        this.quickDampProgress = 0
      } else {
        this.quickDampOffset = 0
        this.quickDampProgress = 0
      }
    }
  }

  private settleCompactPanelDrag(): void {
    if (this.activePanel === 'quick') {
      const expand = !this.quickPanelStore.expanded && this.compactPanelDragOffsetY < -32
      const collapse = this.quickPanelStore.expanded && this.compactPanelDragOffsetY > 32
      if (expand) {
        this.commitQuickExpandState(true)
      } else if (collapse) {
        this.commitQuickExpandState(false)
      } else {
        this.getUIContext().animateTo({
          duration: 300, curve: curves.springMotion(0.46, 0.86),
          onFinish: () => { this.panelDragging = false }
        }, () => {
          this.quickDampOffset = 0
          this.quickDampProgress = 0
          this.compactPanelDragOffsetY = 0
        })
      }
      return
    }
    const usable = this.compactPanelUsableHeight()
    const effectiveRatio = (usable * this.compactPanelSnapRatio - this.compactPanelDragOffsetY) / usable
    const nextRatio = this.compactPanelDragOffsetY > 32 ? 0.6 : (effectiveRatio >= 0.74 ? 0.9 : 0.6)
    this.getUIContext().animateTo({
      duration: 360, curve: curves.springMotion(0.46, 0.86),
      onFinish: () => { this.panelDragging = false }
    }, () => {
      this.compactPanelSnapRatio = nextRatio
      this.compactPanelDragOffsetY = 0
    })
    this.scheduleSelectedObjectForUiChange(390)
  }

  private updateExpandedPanelDrag(offsetY: number): void {
    // 仅快捷面板需要拖拽展开；搜索/图层/设置沿用全高，不参与高度拖拽。
    if (this.activePanel !== 'quick') return
    if (!this.panelDragging) this.panelDragging = true
    const usable = this.expandedPanelUsableHeight()
    this.expandedPanelDragOffsetY = clamp(offsetY, -usable * 0.34, usable * 0.12)
    if (!this.quickPanelStore.expanded && offsetY < 0) {
      const raw = -offsetY
      this.quickDampOffset = this.quickRubberBand(raw, 28, 34)
      this.quickDampProgress = clamp(raw / 36, 0, 1)
    } else if (this.quickPanelStore.expanded && offsetY > 0) {
      this.quickDampOffset = -this.quickRubberBand(offsetY, 22, 34)
      this.quickDampProgress = 0
    } else {
      this.quickDampOffset = 0
      this.quickDampProgress = 0
    }
  }

  private settleExpandedPanelDrag(): void {
    if (this.activePanel !== 'quick') return
    const expand = !this.quickPanelStore.expanded && this.expandedPanelDragOffsetY < -32
    const collapse = this.quickPanelStore.expanded && this.expandedPanelDragOffsetY > 32
    if (expand) {
      this.commitQuickExpandState(true)
    } else if (collapse) {
      this.commitQuickExpandState(false)
    } else {
      this.getUIContext().animateTo({
        duration: 300, curve: curves.springMotion(0.46, 0.86),
        onFinish: () => { this.panelDragging = false }
      }, () => {
        this.quickDampOffset = 0
        this.quickDampProgress = 0
        this.expandedPanelDragOffsetY = 0
      })
    }
  }

  private expandedUiAllowed(): boolean {
    // updateResponsiveLayout() has already classified this window as expanded.
    // Do not apply a second, stricter size threshold here: the physical Pad
    // reports a 673vp short side in landscape and otherwise loses its rail.
    return this.isExpandedLayout
  }

  // 快捷面板标题栏文案 = 位置面板「位置」行的同一字符串（引擎轮询在 handleEngineState 里
  // 按「来源 + 观测星球」持续刷新 locationText），两处显示必须完全一致。
  private quickPanelLocationLabel(): string {
    return this.locationText
  }

  // 快捷操作面板各项当前值（一律读既有 store，与池中 id 一一对应）。
  // 入口类（type === 'entry'）**刻意不入表**：查不到即恒为 false，格子永远不会显示成「永久点亮」。
  // ---- 图层预设：Preferences / 快照读写 ----

  // 读取失败（UIAbility 上下文尚未就绪）不能当成“没有预设”：否则 store 会回退到
  // 出厂预设，下一次手动变更再把出厂列表写回 Preferences，导致自定义预设丢失。
  // 读取抛错时交给 loadLayerPresetJson 重试；只有键确实不存在时才返回空串。
  private async readLayerPresetStorage(): Promise<string> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, LAYER_PRESET_STORE)
    return (await store.get('presets', '')) as string
  }

  private async writeLayerPresetStorage(json: string): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, LAYER_PRESET_STORE)
      await store.put('presets', json)
      await store.flush()
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'save layer presets failed')
    }
  }

  private loadLayerPresetJson(done: (json: string) => void, attempt: number = 0): void {
    this.readLayerPresetStorage().then((json: string) => {
      done(json)
      this.schedulePendingDefaultLayerPreset()
    }).catch(() => {
      // 启动早期 getHostContext 可能尚未可用；最多重试约 2 秒，避免误判为空数据。
      if (attempt < 12) {
        setTimeout(() => { this.loadLayerPresetJson(done, attempt + 1) }, 150)
        return
      }
      hilog.warn(0x0000, 'StellariumArkUI', 'read layer presets failed')
      done('')
      this.schedulePendingDefaultLayerPreset()
    })
  }

  private schedulePendingDefaultLayerPreset(): void {
    if (!this.engineReady || !this.layerPresetStore.hasPendingDefault() || this.pendingDefaultPresetTimer !== 0) return
    // 错峰到 runStartupBridgeTasks（含 actionShow_Zenith_Nadir 等约 530ms 批次任务）落地之后，
    // 再静默切入更新后的默认「绚丽星空」预设（含星座自动连线），避免被启动任务回写覆盖。
    this.pendingDefaultPresetTimer = setTimeout(() => {
      this.pendingDefaultPresetTimer = 0
      hilog.info(0x0000, 'StellariumArkUI', '[layer-preset] applying pending default preset')
      this.layerPresetStore.applyPendingDefaultIfReady(this.engineReady)
    }, 900) as number
  }

  private persistLayerPresetJson(json: string): void {
    void this.writeLayerPresetStorage(json)
  }

  // ---- 卫星自定义来源标题：Preferences 持久化 ----

  private async readSatelliteSourceTitles(): Promise<string> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const store = await preferences.getPreferences(ctx, SATELLITE_SOURCE_TITLE_STORE)
    return (await store.get('titles', '')) as string
  }

  private async writeSatelliteSourceTitles(json: string): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, SATELLITE_SOURCE_TITLE_STORE)
      await store.put('titles', json)
      await store.flush()
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', 'save satellite source titles failed')
    }
  }

  private persistSatelliteSourceTitles(json: string): void {
    void this.writeSatelliteSourceTitles(json)
  }

  // 启动早期 UIAbility 上下文可能尚未就绪；与图层预设同样做有限重试。
  private loadSatelliteSourceTitles(attempt: number = 0): void {
    this.readSatelliteSourceTitles().then((json: string) => {
      this.satelliteStore.applySatelliteSourceTitlesJson(json)
    }).catch(() => {
      if (attempt < 12) {
        setTimeout(() => { this.loadSatelliteSourceTitles(attempt + 1) }, 150)
      }
    })
  }

  private captureLayerPresetSnapshot(done: (snapshot: LayerPresetSnapshot) => void): void {
    const captureSerial = (++this.presetCaptureSerial).toString()
    this.commandPort().requestInteractive('getState', captureSerial, (response: StellariumBridgeResponse): void => {
      const raw = response as Record<string, Object>
      const actions: Record<string, boolean> = {}
      const actionIds = MARKING_LAYER_ACTION_IDS.concat(CONTENT_LAYER_ACTION_IDS)
      for (const id of actionIds) actions[id] = raw[id] === true
      const intensity = typeof raw['milkyWayIntensity'] === 'number' ? raw['milkyWayIntensity'] as number : 1
      const finish = (constellationArt3d: boolean, constellationLineCenterAnim: boolean): void => {
        done({
          actions: actions,
          vividAtmosphere: response.vividAtmosphere === true,
          milkyWayBright: Math.max(0, Math.min(6, Math.round(intensity * 3))),
          realisticStarVisibility: response.realisticStarVisibility === true,
          nightMode: this.nightModeStore.nightMode,
          equatorialMount: this.telescopeStore.equatorialMount,
          telrad: this.telescopeStore.telradOn,
          ccd: this.telescopeStore.ccdOn,
          dsoLabels: response.dsoLabels === true,
          constellationArt3d: constellationArt3d,
          constellationLineCenterAnim: constellationLineCenterAnim,
          starMagLimit: this.layerViewStore.starMagLimit
        })
      }
      this.commandPort().requestInteractive('getSkyCultureVisualSettings', 'capture|' + captureSerial,
        (visual: StellariumBridgeResponse): void => {
          const visualRaw = visual as Record<string, Object>
          finish(visualRaw['constellationArt3d'] === true, visualRaw['constellationLineCenterAnim'] === true)
        }, (): void => {
          finish(
            this.skyCultureSettingsStore.skyCultureConstellationArt3d,
            this.skyCultureSettingsStore.skyCultureConstellationLineCenterAnim
          )
        })
    })
  }

  private applyLayerPresetSnapshot(snapshot: LayerPresetSnapshot, done: () => void): void {
    const states: Array<LayerPresetState> = []
    const actionIds = MARKING_LAYER_ACTION_IDS.concat(CONTENT_LAYER_ACTION_IDS)
    for (const id of actionIds) states.push({ id: id, enabled: snapshot.actions[id] === true })
    this.commandPort().requestInteractive('setActionStates', JSON.stringify(states), (response: StellariumBridgeResponse): void => {
      if (response.ok !== true) {
        this.flashHint(I18n.t('msg_apply_failed'))
        done()
        return
      }
      this.layerCtl().setSkyDisplaySetting('vividAtmosphere', snapshot.vividAtmosphere)
      this.layerCtl().setSkyDisplaySetting('realisticStarVisibility', snapshot.realisticStarVisibility)
      if (snapshot.starMagLimit !== undefined) this.layerCtl().applyStarMagLimit(snapshot.starMagLimit)
      this.layerCtl().applyMilkyWayBright(snapshot.milkyWayBright)
      this.commandPort().requestInteractive('setDsoLabels', snapshot.dsoLabels ? '1' : '0', (): void => {})
      this.layerStore.dsoLabels = snapshot.dsoLabels
      this.skyCultureCtl().setSkyCultureVisualSetting('constellationArt3d', snapshot.constellationArt3d ? 1 : 0)
      this.skyCultureCtl().setSkyCultureVisualSetting('constellationLineCenterAnim', snapshot.constellationLineCenterAnim === true ? 1 : 0)
      this.nightModeStore.applyNightMode(snapshot.nightMode, true)
      this.telescopeStore.equatorialMount = snapshot.equatorialMount
      this.commandPort().requestInteractive('setActionChecked',
        'actionSwitch_Equatorial_Mount|' + (snapshot.equatorialMount ? '1' : '0'), (): void => {
          this.telescopeStore.persistEquatorialMount()
        })
      const applyOculars = (): void => {
        this.ocularCtl().setTelrad(snapshot.telrad)
        this.ocularCtl().setCCD(snapshot.ccd)
        done()
      }
      if (snapshot.telrad || snapshot.ccd) {
        this.pluginFeatureCtl().ensurePluginLoaded('Oculars', applyOculars, () => done())
      } else {
        applyOculars()
      }
    }, () => {
      this.flashHint(I18n.t('msg_apply_failed'))
      done()
    })
  }

  private async persistNightModePreference(night: boolean): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      const store = await preferences.getPreferences(ctx, NIGHT_MODE_STORE)
      await store.put('nightMode', night)
      await store.flush()
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[night] persist preference failed')
    }
  }

  private quickActionValues(): Record<string, boolean> {
    return {
      'constellation_lines': this.layerStore.constellationLines,
      'constellation_labels': this.layerStore.constellationLabels,
      'constellation_art': this.layerStore.constellationArt,
      'equatorial_grid': this.layerStore.equatorialGrid,
      'azimuthal_grid': this.layerStore.azimuthGrid,
      'ground': this.layerStore.ground,
      'atmosphere': this.layerStore.atmosphere,
      'cardinal_points': this.layerStore.cardinalPoints,
      'nebulae': this.layerStore.nebulae,
      'satellites': this.satelliteStore.satHints,
      'gyroscope': this.gyroStore.gyroscopeVisualEnabled(),
      'night_mode': this.nightModeStore.nightMode,
      'equatorial_mount': this.telescopeStore.equatorialMount,
      'flip_horizontal': this.polarScopeStore.polarScopeHorizontalFlip,
      'red_light': this.redLightOn,
      // 第一梯队
      'constellation_boundaries': this.layerStore.constellationBoundaries,
      'meteor_showers': this.meteorStore.msEnabled || this.layerStore.meteors,
      'angle_measure': this.tools.angleMeasureEnabled,
      'asterism_lines': this.layerStore.asterismLines,
      'hips_surveys': this.layerStore.hipsSurveys,
      'flip_vertical': this.polarScopeStore.polarScopeVerticalFlip || this.layerStore.flipVert,
      // 第二梯队
      'ccd_sensor': this.telescopeStore.ccdOn,
      'telrad': this.telescopeStore.telradOn,
      'compass_marks': this.layerStore.compassMarks,
      'ecliptic_grid': this.layerStore.eclipticGrid,
      'galactic_grid': this.layerStore.galacticGrid,
      'planets': this.layerStore.planets,
      'archaeo_lines': this.archaeoStore.archaeoLinesEnabled,
      'nav_stars': this.navStarsStore.navStarsEnabled,
      'exoplanets': this.quickExoplanetsOn,
      'pulsars': this.quickPulsarsOn,
      'quasars': this.quickQuasarsOn,
      'fullscreen': this.desktopFullscreenOn
    }
  }

  // 陀螺仪驱动时引擎会强制 Alt-Az；先清掉赤道仪开关，避免两个模式同时写星图。
  private syncEquatorialOffForGyro(): void {
    if (this.telescopeStore.equatorialMount) {
      this.telescopeStore.equatorialMount = false
      this.telescopeStore.persistEquatorialMount()
      this.layerCtl().applyLayerSwitch('actionSwitch_Equatorial_Mount', '', false)
    }
  }

  // 快捷操作面板的动作分发：入口类跳面板，开关类各走本域既有入口，图层类走 applyLayerSwitch。
  private quickToggle(id: string, value: boolean): void {
    const item = quickActionById(id)
    if (item === undefined) return
    // 红光手电是纯 UI 照明，不属于星图/图层预设，不应把预设标记为已修改。
    if (item.type !== 'entry' && id !== 'red_light') this.layerPresetStore.noteManualChange()
    if (item.type === 'entry') {
      // 入口类不切换开关态，只跳面板（格子恒不高亮，见 quickActionValues 注释）。
      this.openSubPanel(item.openPanel)
      return
    }
    // Quick-panel switches are user-visible toggles; give them the same menu
    // pulse as other panel controls before dispatching the actual action.
    void this.haptics().menu()
    AudioEngine.getInstance().playUiCue('toggle')
    if (id === 'satellites') {
      this.satelliteCtl().setSatelliteFlag('hints', value)
      return
    }
    if (id === 'gyroscope') {
      if (value) {
        this.syncEquatorialOffForGyro()
      } else if (this.arStore.arCameraActive) {
        void this.arCtl().disableArCamera(true)
      }
      this.gyroCtl().requestGyroscopeToggle(value)
      return
    }
    if (id === 'night_mode') {
      this.nightModeStore.applyNightMode(value, true)
      return
    }
    if (id === 'red_light') {
      this.setRedLight(value)
      return
    }
    if (id === 'equatorial_mount') {
      // 陀螺仪会持续把引擎拉回 Alt-Az，选赤道仪前先停掉它，避免来回切换。
      if (value && this.gyroStore.gyroscopeVisualEnabled()) {
        this.gyroCtl().requestGyroscopeToggle(false)
      }
      this.telescopeStore.equatorialMount = value
      this.layerCtl().applyLayerSwitch('actionSwitch_Equatorial_Mount', '', value)
      return
    }
    if (id === 'flip_horizontal') {
      // 引擎那一位是**全局**镜像，应用内唯一真值就是极轴镜那一份（由会话 flags.flipHorz 回读），
      // 故复用其写入入口：含乐观写与失败回滚，快捷面板与极轴镜叠层天然同步（见计划 §13.6）。
      this.polarScopeCtl().setPolarScopeHorizontalFlip(value)
      return
    }
    if (id === 'flip_vertical') {
      this.polarScopeCtl().setPolarScopeVerticalFlip(value)
      return
    }
    if (id === 'meteor_showers') {
      this.meteorStore.setMeteorShowersFlag('enabled', value)
      this.layerCtl().applyLayerSwitch('actionShow_MeteorShowers', '', value)
      return
    }
    if (id === 'angle_measure') {
      this.tools.toggleAngleMeasure(value)
      return
    }
    if (id === 'ccd_sensor') {
      this.ocularCtl().setCCD(value)
      return
    }
    if (id === 'telrad') {
      this.ocularCtl().setTelrad(value)
      return
    }
    if (id === 'archaeo_lines') {
      this.ocularCtl().setArchaeoLineSetting('enabled', value ? '1' : '0')
      return
    }
    if (id === 'nav_stars') {
      this.navStarsStore.setNavStarsSetting('enabled', value ? '1' : '0')
      return
    }
    if (id === 'exoplanets') {
      this.quickExoplanetsOn = value
      this.layerCtl().applyLayerSwitch('actionShow_Exoplanets', '', value)
      return
    }
    if (id === 'pulsars') {
      this.quickPulsarsOn = value
      this.layerCtl().applyLayerSwitch('actionShow_Pulsars', '', value)
      return
    }
    if (id === 'quasars') {
      this.quickQuasarsOn = value
      this.layerCtl().applyLayerSwitch('actionShow_Quasars', '', value)
      return
    }
    if (id === 'fullscreen') {
      this.toggleDesktopFullscreen(value)
      return
    }
    // 其余图层类：走公开入口 applyLayerSwitch（与图层面板同一路径，附带「已显示/已隐藏」提示）。
    if (item.actionId.length > 0) { this.layerCtl().applyLayerSwitch(item.actionId, '', value) }
  }

  private canonicalDockActions(): ShellAction[] {
    return [
      primaryDockActions()[0],
      primaryDockActions()[1],
      primaryDockActions()[2],
      primaryDockActions()[3],
      { label: I18n.t('c_more_functions'), icon: 'more', panel: 'more' }
    ] as ShellAction[]
  }

  // 手机与半折：左右两端取同一个 x，等价于跟随 dock 两端（与改造前，回归安全）。
  // 平板：改贴屏幕左右缘 —— 平板 dock 宽度封顶 640，且面板打开时会被挤到面板右侧，
  // 继续跟随 dock 两端会让三件套随面板开合整体横移，读数位置"漂"。
  private chromeRowY(): number {
    return this.dockTop() - CHROME_ROW_OFFSET
  }

  // 竖排（手机·半折，列高 96）还是横排（平板，一行 44 高）：平板 dock 只有 54 高，
  // 96 高的竖排压在它上方过于突兀，横排更贴近平板的工具条语汇。
  private chromeZoomHorizontal(): boolean {
    return this.isExpandedLayout
  }

  // 顶部提示气泡（actionHint / 文化推荐）的基准 Y：平板/悬停态贴近安全区，手机端让开状态栏。
  private topHintY(): number {
    return (this.isExpandedLayout || this.isFoldHoverLayout) ? 16 : 58
  }

  // 文化推荐带“切换/×”按钮，比 actionHint 宽：手机端给右上角陀螺仪/音频按钮让出右侧空位。
  private skyCultureSuggestWidth(): number {
    if (this.isExpandedLayout) return 340
    return Math.max(240, Math.round(this.skyWidth - 92))
  }

  private skyCultureSuggestLeft(): number {
    const width = this.skyCultureSuggestWidth()
    return this.isExpandedLayout ? Math.max(16, Math.round((this.skyWidth - width) / 2)) : 22
  }

  private compactDockWidthPercent(): number {
    if (this.isFoldHoverLayout) {
      return 58
    }
    // Keep the phone Dock a stable width when a panel opens instead of letting
    // it jump between a panel-visible and idle percentage.
    const width = Math.max(1, this.skyWidth)
    const targetWidth = Math.min(420, Math.max(288, width - 48))
    return clamp(targetWidth * 100 / width, 82, 92)
  }

  private compactDockLabelFontSize(): number {
    if (this.isExpandedLayout) return this.isLargeDesktopCanvas() ? 14 : 12
    return this.isFoldHoverLayout ? 11 : 12
  }

  private compactDockIconSize(): number {
    if (this.isExpandedLayout) return this.isLargeDesktopCanvas() ? 28 : 24
    return this.isFoldHoverLayout ? 22 : 23
  }

  private compactDockItemHeight(): number {
    if (this.isExpandedLayout) return this.isLargeDesktopCanvas() ? 68 : 62
    return this.isFoldHoverLayout ? 52 : 56
  }

  private compactPanelHorizontalPadding(): number {
    return this.isFoldHoverLayout ? 14 : 18
  }

  private dockTop(): number {
    return Math.max(0, this.skyHeight - this.dockHeight() - this.dockBottomClearance())
  }

  private dockHeight(): number {
    return this.isExpandedLayout ? (this.isLargeDesktopCanvas() ? 78 : 72) : 66
  }

  private isLargeDesktopCanvas(): boolean {
    // Freeform HarmonyOS PC windows report vp dimensions after display density
    // conversion, so a visually large 2-in-1 window can be ~540vp wide even
    // though it covers >1000 physical pixels. Keep phones out of this branch
    // while treating that PC window as a readable large canvas.
    return this.isExpandedLayout && (this.skyWidth >= 520 || (this.skyWidth >= 700 && this.skyHeight >= 500))
  }

  private publishUiLayoutState(): void {
    AppStorage.setOrCreate('stellariumUiLayoutState', JSON.stringify({
      ok: true, ready: this.skyWidth > 1 && this.skyHeight > 1,
      width: this.skyWidth, height: this.skyHeight, mode: this.responsiveLayoutMode,
      override: this.uiLayoutOverride, expanded: this.isExpandedLayout,
      readable: this.isLargeDesktopCanvas(), touchCoordinateSpace: 'component',
      dockLeft: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
      dockTop: this.dockTop(), dockHeight: this.dockHeight(),
      dockWidth: dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
      dockLabelFontSize: this.compactDockLabelFontSize()
    }))
  }

  private dockBottomClearance(): number {
    return this.getUIContext().px2vp(Math.max(0, this.screenSafeBottomPixels)) + 30
  }

  private dockBottom(): number {
    return this.dockTop() + this.dockHeight()
  }

  private compactPanelBottom(): number {
    return this.dockTop() - 10
  }

  private compactPanelTop(): number {
    return this.compactPanelBottom() - this.compactPanelHeight()
  }

  private panelTop(): number {
    return this.isExpandedLayout ? this.expandedPanelTop() : (this.EDGE_MARGIN + this.panelOffsetY)
  }

  // 展开布局的底部面板可用高度：Dock 上沿 - 10vp 间距 - 顶部安全边距。
  private expandedPanelUsableHeight(): number {
    return Math.max(220, this.dockTop() - 10 - this.EDGE_MARGIN)
  }

  // 展开布局面板高度：quick 由内容决定并可拖拽展开；时间与手机一致，默认 0.6
  // 可用高度（显示到倒带-实时一行，其余交给滚动）；搜索/图层/设置沿用平板全高。
  private expandedPanelHeight(): number {
    const usable = this.expandedPanelUsableHeight()
    if (this.activePanel === 'quick') {
      return Math.min(this.quickPanelContentHeight(), usable)
    }
    if (this.activePanel === 'time') {
      return this.timePanelSpeedHeight(usable, false)
    }
    return usable
  }

  // 底部对齐：面板下沿固定在 Dock 上方 10vp。
  private expandedPanelTop(): number {
    return Math.max(this.EDGE_MARGIN, this.dockTop() - 10 - this.expandedPanelHeight())
  }

  private objectInspectorInlineModelSize(): number {
    return Math.min(200, Math.max(80, this.bottomCardWidth() - 112))
  }

  // 手机上的常驻控件随空闲状态变为轻透玻璃；展开和平板悬停布局保持各自的面板规则。
  private phoneChromeOpacity(): number {
    const base = (!this.isExpandedLayout && !this.isFoldHoverLayout) ? this.panelIdleOpacity : 1.0
    return base * this.startupChromeOpacity
  }

  private phoneChromeIsGlass(): boolean {
    return !this.isExpandedLayout && !this.isFoldHoverLayout && this.panelIdleGlass
  }

// ===== 各域行为 =====

// ----- 对象选中 / 详情 -----

  // 拉取当前选中天体的信息并刷新详情面板。
  // 加防重入：避免自动刷新(1Hz)与手动“刷新”按钮重叠，导致 consume-on-read 结果被互相冲掉。
  // callNativeWhenReady 放弃轮询时不会回调，所以配 detailRefreshGuard 兜底复位，防止永久卡死。
  // detailRefreshing / detailRefreshGuard 的所有权在 capability/DetailRefreshController.ets。
  private refreshSelectedObject(): void {
    if (this.detailRefreshCtl().isDetailRefreshing()) { return }
    const expectedName = this.objectDetailStore.selectedName
    const selectionSerial = this.skySelectionRequestSerial
    this.detailRefreshCtl().beginDetailRefresh()
    const detailsNeeded = !this.objectDetailStore.selectedDetailLoaded && (this.fullInspectorRequested || useTabletObjectInspector())
    if (detailsNeeded && this.objectDetailStore.selectedDetailRequestPending) {
      this.detailRefreshCtl().endDetailRefresh()
      return
    }
    const details = detailsNeeded ? 'details' : ''
    if (details === 'details') { this.objectDetailStore.selectedDetailRequestPending = true }
    this.callInteractive('getSelectedObjectInfo', details, (r) => {
      if (details === 'details') { this.objectDetailStore.selectedDetailRequestPending = false }
      this.detailRefreshCtl().endDetailRefresh()
      if (selectionSerial !== this.skySelectionRequestSerial || expectedName !== this.objectDetailStore.selectedName) {
        return
      }
      this.applySelectedObject(r, true)
    }, () => {
      if (details === 'details') { this.objectDetailStore.selectedDetailRequestPending = false }
      this.detailRefreshCtl().endDetailRefresh()
    })
  }

  private objectDetailMarkerSize(): number {
    const fov = clamp(this.fovSliderValue > 0 ? this.fovSliderValue : 60, 4, 180)
    return clamp(32 * Math.pow(60 / fov, 0.35), 24, 58)
  }

  // 只补「动态值」的即时刷新（星等 / 大气消光后星等 / 方位 / 距离 …）。
  //
  // 触摸点选的 `selectAt` 回包是**刻意轻量**的：C++ 侧走 `selectedObjectJson(core, false, false)`，
  // 即 `includeDynamic = false`（卫星的 getInfoMap 会在渲染线程同步算遥测，带上它会拖慢选中绘制），
  // 所以它只有名称 / 类型 / 媒体字段 —— 星等一类全都不在回包里。
  //
  // 原先这些动态值只由 `requestSelectedDetails` 的 550ms 定时器发出，而那条请求带 `details`
  // （要等结构化字段全量收集完）→ 星等于是排在「550ms + 全量收集」之后才出现，比名称慢一大截。
  // 这里在选中回包落地后立刻用**同一条命令但不带 details**补一次：动态值随即可用，
  // 全量结构化字段仍走原来的 550ms 那条路（两者互不覆盖：不带 details 的回包没有 detailFields 键）。
  private refreshSelectedDynamicValues(): void {
    // 刻意**不**做 `isDetailRefreshing()` 短路：每次选中都会换 `skySelectionRequestSerial`，上一轮
    // 180ms 轮询的在途回包本就会被丢弃，不必等它收尾；若等，点选恰好落在轮询在途窗口（约占一次
    // 180ms 周期的 100ms）时这次补拉会被挡掉，星等又退回 550ms 之后。直接发起并重置守卫即可。
    const expectedName = this.objectDetailStore.selectedName
    const selectionSerial = this.skySelectionRequestSerial
    this.detailRefreshCtl().beginDetailRefresh()
    this.callInteractive('getSelectedObjectInfo', '', (r) => {
      this.detailRefreshCtl().endDetailRefresh()
      if (selectionSerial !== this.skySelectionRequestSerial || expectedName !== this.objectDetailStore.selectedName) {
        return
      }
      this.applySelectedObject(r, true)
    }, () => {
      this.detailRefreshCtl().endDetailRefresh()
    })
  }

  private requestSelectedDetails(expectedName: string): void {
    if (this.objectDetailStore.selectedDetailTimer !== 0) {
      clearTimeout(this.objectDetailStore.selectedDetailTimer)
    }
    this.objectDetailStore.selectedDetailRequestPending = true
    // Let selection, initial layout, and navigation start finish before asking
    // Qt to collect the complete structured field set.
    this.objectDetailStore.selectedDetailTimer = setTimeout(() => {
      this.objectDetailStore.selectedDetailTimer = 0
      if (!this.infoWindowStore.infoWinVisible || this.objectDetailStore.selectedName !== expectedName) {
        this.objectDetailStore.selectedDetailRequestPending = false
        return
      }
      if (this.skyDragging) {
        this.requestSelectedDetails(expectedName)
        return
      }
      this.callInteractive('getSelectedObjectInfo', 'details', (r) => {
        const returnedName = r.name && r.name.length > 0 ? r.name : r.englishName
        if (r.ok === true && r.found === true && returnedName === this.objectDetailStore.selectedName) {
          this.applySelectedObject(r, true)
        }
        this.objectDetailStore.selectedDetailRequestPending = false
      }, () => {
        this.objectDetailStore.selectedDetailRequestPending = false
      })
    }, 550) as number
  }

  private moveToSelectedObject(fromLayoutChange: boolean = false): void {
    if (!this.objectDetailStore.hasSelectedObject()) {
      this.flashHint(I18n.t('center_requires_selection'))
      return
    }
    // Sensor pose is the camera owner while gyro mode is active. Starting a
    // second auto-move here creates a visible jump when the next pose sample
    // correctly takes control back, so center/track only refresh the guide.
    if (this.gyroStore.gyroscopeEnabled) {
      this.gyroCtl().updateGyroTargetGuide(true)
      this.flashHint(I18n.t('center_unavailable_gyro'))
      return
    }
    if (fromLayoutChange) {
      this.placeSelectedObjectInSafeArea('layout')
      return
    }
    AudioEngine.getInstance().playFlyTo(false)
    this.navigateSelectedObjectTo(this.skyWidth / 2, this.skyHeight / 2, 'center')
  }

  private navigateSelectedObjectTo(x: number, y: number, mode: string = 'focus'): void {
    if (this.skyWidth <= 1 || this.skyHeight <= 1) { return }
    const payload = `${Math.round(x)}|${Math.round(y)}|${Math.round(this.skyWidth)}|${Math.round(this.skyHeight)}|${mode}`
    const navigationKey = this.objectDetailStore.selectedName + '|' + payload
    hilog.info(0x0000, 'StellariumArkUI', 'safe-target request mode=%{public}s compact=%{public}s panel=%{public}s drawer=%{public}s info=%{public}s target=%{public}s',
      mode, (!this.isExpandedLayout).toString(), this.panelVisible.toString(), 'false', this.infoWindowStore.infoWinVisible.toString(), payload)
    const now = Date.now()
    // A layout callback can re-fire long after its animation has settled.
    // Repeating the same safe point would move a time-anchored target for no
    // visible UI change. Focus commands still pass through after the short
    // debounce so the explicit centre action remains available.
    if (mode === 'layout' && navigationKey === this.lastSafeNavigationPayload) {
      hilog.info(0x0000, 'StellariumArkUI', 'safe-target skipped unchanged layout')
      return
    }
    if (navigationKey === this.lastSafeNavigationPayload && now - this.lastSafeNavigationAt < 420) {
      return
    }
    this.lastSafeNavigationPayload = navigationKey
    this.lastSafeNavigationAt = now
    this.callInteractive('moveToSelectedAt', payload, (r) => {
      if (r.ok !== true) {
        this.flashHint(r.error ?? I18n.t('msg_apply_failed'))
        return
      }
      this.applySelectedObject(r)
      if (mode === 'center') {
        this.flashHint(I18n.t('center_applied'))
      }
    }, (r) => {
      this.flashHint(r.error ?? I18n.t('msg_apply_failed'))
    })
  }

  private placeSelectedObjectInSafeArea(mode: string = 'focus'): void {
    const fallback = this.isExpandedLayout ? this.expandedSafeTargetPoint() : this.compactSafeTargetPoint()
    if (mode === 'selection' || mode === 'layout') {
      const localTarget = this.selectedObjectLayoutAvoidanceTarget(fallback)
      if (localTarget.length === 2) {
        this.navigateSelectedObjectTo(localTarget[0], localTarget[1], mode)
      }
      return
    }
    this.navigateSelectedObjectTo(fallback[0], fallback[1], mode)
  }

  private selectedObjectUiObstacles(): SkyUiObstacle[] {
    const obstacles: SkyUiObstacle[] = []
    obstacles.push({
      label: 'bottom-dock', left: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()), top: this.dockTop(),
      right: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()) + dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()), bottom: this.skyHeight
    })
    if (this.isExpandedLayout) {
      if (this.panelVisible) {
        obstacles.push({
          label: 'panel', left: expandedMainPanelLeft(this.EDGE_MARGIN, this.panelOffsetX), top: this.panelTop(),
          right: expandedMainPanelLeft(this.EDGE_MARGIN, this.panelOffsetX) + this.panelWidth,
          bottom: this.panelTop() + this.expandedPanelHeight()
        })
      }
      if (this.infoWindowStore.infoWinVisible) {
        if (useTabletObjectInspector()) {
          obstacles.push({
            label: 'object-inspector', left: this.tabletInspectorX(), top: this.tabletInspectorY(),
            right: this.tabletInspectorX() + this.tabletInspectorWidth(), bottom: this.tabletInspectorY() + tabletInspectorHeight(this.skyHeight, this.EDGE_MARGIN)
          })
        } else if (useExpandedDetailSummary() && canShowExpandedDetailSummary(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN)) {
          obstacles.push({
            label: 'summary', left: this.expandedDetailSummaryX(), top: this.expandedDetailSummaryY(),
            right: this.expandedDetailSummaryX() + expandedDetailSummaryWidth(this.skyWidth, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN),
            bottom: this.expandedDetailSummaryY() + expandedDetailSummaryHeight()
          })
        } else {
          obstacles.push({
            label: 'object-card', left: this.bottomCardX(), top: this.bottomCardY(),
            right: this.bottomCardX() + this.bottomCardWidth(),
            bottom: this.bottomCardY() + this.bottomCardHeight()
          })
        }
      }
      return obstacles
    }

    if (this.panelVisible) {
      const sheetTop = this.compactPanelTop()
      obstacles.push({ label: 'sheet', left: 0, top: sheetTop, right: this.skyWidth, bottom: this.compactPanelBottom() })
    }
    if (!this.panelVisible && this.infoWindowStore.infoWinVisible) {
      if (isPhoneDetailPeek()) {
        obstacles.push({
          label: 'object-peek', left: this.compactObjectPeekX(), top: this.compactObjectPeekY(),
          right: this.compactObjectPeekX() + this.compactObjectPeekWidth(), bottom: this.compactObjectPeekY() + 64
        })
      } else {
        obstacles.push({
          label: 'object-card', left: this.bottomCardX(), top: this.bottomCardY(),
          right: this.bottomCardX() + this.bottomCardWidth(), bottom: this.bottomCardY() + this.bottomCardHeight()
        })
      }
    }
    return obstacles
  }

  private selectedObjectLayoutAvoidanceTarget(fallback: number[]): number[] {
    const projection = this.callNative('getGyroGuidePosition') as GyroGuideProjection
    if (projection.ok !== true || projection.valid !== true || projection.visible !== true ||
      typeof projection.xRatio !== 'number' || typeof projection.yRatio !== 'number') {
      hilog.info(0x0000, 'StellariumArkUI', 'safe-target skipped unavailable projection')
      return []
    }
    const currentX = (projection.xRatio as number) * this.skyWidth
    const currentY = (projection.yRatio as number) * this.skyHeight
    const obstacles = this.selectedObjectUiObstacles()
    let collision: SkyUiObstacle | undefined = undefined
    for (let index = 0; index < obstacles.length; index++) {
      if (pointOverlapsUiObstacle(currentX, currentY, obstacles[index])) {
        collision = obstacles[index]
        break
      }
    }
    if (collision === undefined) {
      hilog.info(0x0000, 'StellariumArkUI', 'safe-target skipped clear x=%{public}d y=%{public}d', Math.round(currentX), Math.round(currentY))
      return []
    }

    const edge = 18
    const gap = 30
    const minX = edge
    const maxX = this.skyWidth - edge
    const minY = edge
    const maxY = this.skyHeight - edge
    const candidates: number[][] = [
      [collision.left - gap, currentY], [collision.right + gap, currentY],
      [currentX, collision.top - gap], [currentX, collision.bottom + gap]
    ]
    let best: number[] = []
    let bestDistance = Number.MAX_VALUE
    for (let index = 0; index < candidates.length; index++) {
      const candidateX = clamp(candidates[index][0], minX, maxX)
      const candidateY = clamp(candidates[index][1], minY, maxY)
      let clear = true
      for (let obstacleIndex = 0; obstacleIndex < obstacles.length; obstacleIndex++) {
        if (pointOverlapsUiObstacle(candidateX, candidateY, obstacles[obstacleIndex], 12)) {
          clear = false
          break
        }
      }
      const distance = Math.pow(candidateX - currentX, 2) + Math.pow(candidateY - currentY, 2)
      if (clear && distance < bestDistance) {
        best = [candidateX, candidateY]
        bestDistance = distance
      }
    }
    if (best.length !== 2 || !Number.isFinite(best[0]) || !Number.isFinite(best[1])) {
      if (!Number.isFinite(fallback[0]) || !Number.isFinite(fallback[1])) {
        hilog.info(0x0000, 'StellariumArkUI', 'safe-target skipped no clear candidate')
        return []
      }
      best = fallback
    }
    hilog.info(0x0000, 'StellariumArkUI', 'safe-target collision %{public}s at=%{public}d|%{public}d target=%{public}d|%{public}d',
      collision.label, Math.round(currentX), Math.round(currentY), Math.round(best[0]), Math.round(best[1]))
    return best
  }

  // UI layout changes only resync the detail-card form (big card vs time-panel
  // light card). The selected object owns its current sky position; opening a
  // panel must never move the sky behind it.
  private scheduleSelectedObjectForUiChange(delay: number = 360): void {
    if (this.objectDetailStore.selectedUiLayoutTimer !== 0) {
      clearTimeout(this.objectDetailStore.selectedUiLayoutTimer)
      this.objectDetailStore.selectedUiLayoutTimer = 0
    }
    if (this.objectDetailStore.selectedStatus !== 'Selected') {
      return
    }
    this.objectDetailStore.selectedUiLayoutTimer = setTimeout(() => {
      this.objectDetailStore.selectedUiLayoutTimer = 0
      if (this.objectDetailStore.selectedStatus === 'Selected') {
        this.syncDetailCardForPanel()
      }
    }, delay) as number
  }

  private cancelSelectedObjectUiChange(): void {
    if (this.objectDetailStore.selectedUiLayoutTimer !== 0) {
      clearTimeout(this.objectDetailStore.selectedUiLayoutTimer)
      this.objectDetailStore.selectedUiLayoutTimer = 0
    }
  }

  private compactSafeTargetPoint(): number[] {
    // Phone inspectors deliberately live at the top, not at the bottom.
    // Calculate the vertical gap from their real rendered bounds so a locked
    // target never lands inside either the inspector, the bottom dock, or an
    // open sheet. The centre x is clear of the left zoom controls and the
    // right quick controls.
    let top = 38
    let bottom = this.compactPanelBottom()

    // Compact panels replace the detailed object card. Reserving the hidden
    // card's area made a 9/10 sheet calculate a target underneath itself.
    if (this.infoWindowStore.infoWinVisible && !this.panelVisible) {
      if (isPhoneDetailPeek()) {
        top = Math.max(top, this.compactObjectPeekY() + 72 + 28)
      } else {
        top = Math.max(top, this.bottomCardY() + this.bottomCardHeight() + 28)
      }
    }
    let sheetTop = -1
    if (this.panelVisible) {
      sheetTop = this.compactPanelTop()
      bottom = Math.min(bottom, sheetTop - 32)
    }

    // On very short screens, preserve a reachable sky target even when the
    // detail card and a 9/10 sheet leave no conventional vertical gap.
    if (bottom - top < 96) {
      bottom = Math.max(bottom, top + 96)
    }
    const targetY = clamp((top + bottom) / 2, top + 20, bottom - 20)
    hilog.info(0x0000, 'StellariumArkUI', 'compact-safe h=%{public}d usable=%{public}d snap=%{public}s drag=%{public}s sheetTop=%{public}d top=%{public}d bottom=%{public}d targetY=%{public}d',
      Math.round(this.skyHeight), Math.round(this.compactPanelUsableHeight()), this.compactPanelSnapRatio.toString(), this.compactPanelDragOffsetY.toString(), Math.round(sheetTop), Math.round(top), Math.round(bottom), Math.round(targetY))
    return [this.skyWidth / 2, targetY]
  }

  private expandedSafeTargetPoint(): number[] {
    const left = this.panelVisible ? expandedMainPanelLeft(this.EDGE_MARGIN, this.panelOffsetX) + this.panelWidth + 18 : this.EDGE_MARGIN + 64
    const right = this.panelVisible ? this.skyWidth - this.EDGE_MARGIN
      : (this.infoWindowStore.infoWinVisible ? this.bottomCardX() - 18 : this.skyWidth - this.EDGE_MARGIN)
    let top = this.EDGE_MARGIN + 24
    // With both cards open, keep the target below the compact object summary
    // and inside the unobstructed sky to the right of the Pad panel.
    if (this.panelVisible && this.infoWindowStore.infoWinVisible && useExpandedDetailSummary()) {
      top = this.expandedDetailSummaryY() + expandedDetailSummaryHeight() + 28
    }
    const bottom = this.skyHeight - this.EDGE_MARGIN
    if (right - left < 120 || bottom - top < 120) {
      return [this.skyWidth / 2, this.skyHeight / 2]
    }
    return [(left + right) / 2, (top + bottom) / 2]
  }

  private applySelectedInfoMode(mode: string): void {
    this.infoWindowStore.informationMode = mode
    if (mode === 'all') {
      this.infoWindowStore.infoLevel = 0
    } else if (mode === 'default') {
      this.infoWindowStore.infoLevel = 1
    } else if (mode === 'short') {
      this.infoWindowStore.infoLevel = 2
    } else if (mode === 'none') {
      this.infoWindowStore.infoLevel = 3
    } else if (mode === 'custom') {
      this.infoWindowStore.infoLevel = 0
    }
  }

  // applyCustomInformationMask 已于 并回 state/ObjectDetailStore.ets（30 个被清字段全在该 store，
  // 掩码判定以谓词传入）。

  private updateSelectedLiveDetails(fields: Array<ObjectDetailField>): void {
    const previous = this.objectDetailStore.selectedDetailFields
    const updated = previous
      .filter((field: ObjectDetailField) => field.live !== true || fields.some((item: ObjectDetailField) => item.key === field.key))
      .map((field: ObjectDetailField) => field.live === true
        ? (fields.find((item: ObjectDetailField) => item.key === field.key) ?? field) : field)
    this.objectDetailStore.selectedDetailFields = updated.concat(fields.filter((field: ObjectDetailField) =>
      !previous.some((item: ObjectDetailField) => item.key === field.key)))
  }

  // fromRefresh=true 时来自“详情自动刷新”等后台轮询：仅刷新数值，绝不重置展开态、也绝不因瞬时未命中而关窗。
  // userReselect=true 表示这是一次“用户主动选择”（星图点选 / 搜索结果 / WUT 行）：
  // 若用户此前手动关闭了同一目标的详情卡，再次选中它时必须重新弹出，而不是继续抑制。
  private applySelectedObject(result: StellariumBridgeResponse, fromRefresh: boolean = false, placement: string = '', userReselect: boolean = false): void {
    if (result.ok !== true) {
      this.objectDetailStore.selectedStatus = result.error ? result.error : 'Core not ready'
      return
    }
    if (result.found === true) {
      const incomingName = result.name && result.name.length > 0 ? result.name
        : (result.englishName && result.englishName.length > 0 ? result.englishName
          : (result.catalogId && result.catalogId.length > 0 ? result.catalogId : ''))
      // 核心的 type 已经由 StelObject::getObjectTypeI18n() 按官方 .qm
      // 资源本地化。objectType 只保留给音频和旧桥接数据，不应覆盖显示文本。
      const incomingType = (result.type && result.type.length > 0)
        ? result.type
        : ((result.objectType && (result.objectType as string).length > 0) ? (result.objectType as string) : 'Object')
      // 只有真正换了目标才重开详情。用户手动关闭同一目标后，任何后续刷新/误触
      // 都只更新数值，不能把卡片重新弹回来。
      const targetChanged = (this.objectDetailStore.selectedName !== incomingName) || (this.objectDetailStore.selectedType !== incomingType)
      const reopenDismissedDetail = userReselect && !targetChanged && !this.infoWindowStore.infoWinVisible
        && this.dismissedObjectName === incomingName
      const preserveClosedDetail = !userReselect && !this.infoWindowStore.infoWinVisible && !targetChanged && this.dismissedObjectName === incomingName
      const isNewSelection = targetChanged
      this.objectDetailStore.selectedName = incomingName
      this.objectDetailStore.selectedEnglishName = result.englishName && result.englishName.length > 0 ? result.englishName : ''
      this.objectDetailStore.selectedCatalogId = result.catalogId && result.catalogId.length > 0 ? result.catalogId : ''
      this.objectDetailStore.selectedDetailMediaPath = result.detailMediaPath && result.detailMediaPath.length > 0 ? result.detailMediaPath : ''
      this.objectDetailStore.selectedDetailMediaKind = result.detailMediaKind && result.detailMediaKind.length > 0 ? result.detailMediaKind : ''
      this.objectDetailStore.selectedDetailMediaLabel = result.detailMediaLabel && result.detailMediaLabel.length > 0 ? result.detailMediaLabel : ''
      this.objectDetailStore.selectedDetailModel = result.detailModel
      this.objectModelRendererCtl().refreshObjectInspectorModelLighting()
      this.objectDetailStore.selectedConstellationCultureId = result.constellationCultureId && result.constellationCultureId.length > 0 ? result.constellationCultureId : ''
      this.objectDetailStore.selectedConstellationCultureName = result.constellationCultureName && result.constellationCultureName.length > 0 ? result.constellationCultureName : ''
      this.objectDetailStore.selectedConstellationCultureDescription = result.constellationCultureDescription && result.constellationCultureDescription.length > 0 ? result.constellationCultureDescription : ''
      this.objectDetailStore.selectedConstellationCultureDescriptionBlocks = result.constellationCultureDescriptionBlocks !== undefined ? result.constellationCultureDescriptionBlocks : []
      this.objectDetailStore.selectedConstellationCultureDescriptionSource = result.constellationCultureDescriptionSource && result.constellationCultureDescriptionSource.length > 0 ? result.constellationCultureDescriptionSource : ''
      this.objectDetailStore.selectedObjectType = result.objectType && result.objectType.length > 0 ? result.objectType : ''
      this.objectDetailStore.selectedTemperatureK = typeof result.temperatureK === 'number' ? result.temperatureK : 0
      this.objectDetailStore.selectedType = incomingType
      this.objectInspectorMediaCtl().refreshObjectInspectorMedia()
      if (result.infoMode !== undefined) {
        if (result.infoMode === 'custom' && result.customInfoMask !== undefined) {
          this.infoWindowStore.informationCustomMask = Number(result.customInfoMask)
        }
        this.applySelectedInfoMode(result.infoMode)
      }
      this.objectDetailStore.selectedStatus = 'Selected'
      const mag = (typeof result.magnitude === 'number') ? (result.magnitude as number) : 99
      const showBasicInfo = this.infoWindowStore.infoLevel <= 2
      const showObservedInfo = this.infoWindowStore.infoLevel <= 1
      this.objectDetailStore.selectedMagnitude = showBasicInfo && mag < 98 ? mag.toFixed(2) : ''
      const apparentMag = (typeof result.apparentMagnitude === 'number') ? (result.apparentMagnitude as number) : 99
      this.objectDetailStore.selectedApparentMagnitude = showObservedInfo && apparentMag < 98 ? apparentMag.toFixed(2) : ''
      this.objectDetailStore.selectedAirmass = showObservedInfo && typeof result.airmass === 'number' ? (result.airmass as number).toFixed(2) : ''
      this.objectDetailStore.selectedExtinction = showObservedInfo && typeof result.extinction === 'number' ? (result.extinction as number).toFixed(2) : ''
      if (result.detailFields !== undefined) {
        this.objectDetailStore.selectedDetailFields = result.detailFields
        this.objectDetailStore.selectedDetailLoaded = true
      } else if (result.liveDetailFields !== undefined && this.objectDetailStore.selectedDetailLoaded) {
        this.updateSelectedLiveDetails(result.liveDetailFields)
      }
      if (result.satellitePasses !== undefined) {
        this.objectDetailStore.selectedSatellitePasses = result.satellitePasses
        this.objectDetailStore.selectedSatellitePassesLoaded = true
      }
      if (result.stationComplex !== undefined) {
        this.objectDetailStore.selectedStationComplex = result.stationComplex
      } else if (isNewSelection) {
        this.objectDetailStore.selectedStationComplex = undefined
      }
      if (isNewSelection) {
        const crewPrimaryId = this.objectDetailStore.selectedStationComplex !== undefined
          ? this.objectDetailStore.selectedStationComplex.primaryId
          : ''
        if (resolveStationCrewKey(
          this.objectDetailStore.selectedCatalogId,
          this.objectDetailStore.selectedEnglishName,
          this.objectDetailStore.selectedName,
          crewPrimaryId
        ) !== '') {
          const crewDir = this.stellariumFilesDir()
          if (crewDir.length > 0) {
            StationCrewService.getInstance().initDir(crewDir)
          }
          void StationCrewService.getInstance().syncIfNeeded(false).then((changed: boolean) => {
            if (changed) {
              this.objectDetailStore.stationCrewRevision += 1
            }
          })
        }
      }
      const ra: string = result.ra ? result.ra : ''
      const dec: string = result.dec ? result.dec : ''
      this.objectDetailStore.selectedCoordEq = showBasicInfo && result.equatorialOfDate
        ? result.equatorialOfDate
        : (showBasicInfo && (ra.length > 0 || dec.length > 0) ? (ra + '  ' + dec).trim() : '')
      this.objectDetailStore.selectedCoordEqJ2000 = showBasicInfo && result.equatorialJ2000 ? result.equatorialJ2000 : ''
      this.objectDetailStore.selectedCoordApparentAltAz = showObservedInfo && result.apparentAltAz ? result.apparentAltAz : ''
      this.objectDetailStore.selectedCoordGeometricAltAz = showObservedInfo && result.geometricAltAz ? result.geometricAltAz : ''
      this.objectDetailStore.selectedCoordEcliptic = showBasicInfo && result.eclipticCurrent ? result.eclipticCurrent : ''
      this.objectDetailStore.selectedCoordEclipticJ2000 = showBasicInfo && result.eclipticJ2000 ? result.eclipticJ2000 : ''
      this.objectDetailStore.selectedCoordGalactic = showBasicInfo && result.galactic ? result.galactic : ''
      this.objectDetailStore.selectedCoordSupergalactic = showBasicInfo && result.supergalactic ? result.supergalactic : ''
      this.objectDetailStore.selectedCoordParallactic = showObservedInfo && result.parallacticAngle ? result.parallacticAngle : ''
      const hasAlt: boolean = typeof result.altitude === 'number'
      const hasAz: boolean = typeof result.azimuth === 'number'
      this.gyroCtl().setGuideTarget(hasAz ? result.azimuth as number : Number.NaN, hasAlt ? result.altitude as number : Number.NaN)
      // A stationary device may not pass the sensor movement threshold again
      // after a search. Recalculate the edge guide at selection time instead
      // of waiting for the next meaningful orientation delta.
      if (this.gyroStore.gyroscopeEnabled) {
        this.gyroCtl().updateGyroTargetGuide(true)
      }
      this.objectDetailStore.selectedCoordAlt = showObservedInfo && (hasAlt || hasAz)
        ? (I18n.t('coord_alt') + ' ' + (hasAlt ? fmtDegMin(result.altitude as number) : '--') + '  ' + I18n.t('coord_az') + ' ' + (hasAz ? fmtDegMin(result.azimuth as number) : '--'))
        : ''
      this.objectDetailStore.selectedHourAngle = showObservedInfo && result.hourAngle && result.hourAngle.length > 0 ? result.hourAngle : ''
      this.objectDetailStore.selectedMeanSiderealTime = showObservedInfo && result.meanSiderealTime && result.meanSiderealTime.length > 0 ? result.meanSiderealTime : ''
      this.objectDetailStore.selectedApparentSiderealTime = showObservedInfo && result.apparentSiderealTime && result.apparentSiderealTime.length > 0 ? result.apparentSiderealTime : ''
      this.objectDetailStore.selectedConstellation = showBasicInfo && result.constellation && result.constellation.length > 0 ? result.constellation : ''
      this.objectDetailStore.selectedDistance = showObservedInfo && result.distance && result.distance.length > 0 ? result.distance : ''
      this.objectDetailStore.selectedDistanceCompact = result.distanceCompact ?? result.distance ?? ''
      this.objectDetailStore.selectedDistanceStatus = result.distanceStatus ?? 'unavailable'
      this.objectDetailStore.selectedTleOutdated = result.tleOutdated === true
      this.objectDetailStore.selectedCometTailBestJD = typeof result.cometTailBestJD === 'number' && Number.isFinite(result.cometTailBestJD) ? result.cometTailBestJD : 0
      this.objectDetailStore.selectedCometTailBestDate = typeof result.cometTailBestDate === 'string' ? result.cometTailBestDate : ''
      this.objectDetailStore.selectedCometTailBestFov = typeof result.cometTailBestFov === 'number' && Number.isFinite(result.cometTailBestFov) && result.cometTailBestFov > 0 ? result.cometTailBestFov : 24
      this.objectDetailStore.selectedReentrySpacecraftId = typeof result.reentrySpacecraftId === 'string' ? result.reentrySpacecraftId : ''
      this.objectDetailStore.selectedReentryLandingSiteId = typeof result.reentryLandingSiteId === 'string' ? result.reentryLandingSiteId : ''
      this.objectDetailStore.selectedUpcomingReturnUtc = typeof result.upcomingReturnUtc === 'string' ? result.upcomingReturnUtc : ''
      // 过滤接近0的角直径（小行星等天体角直径极小，显示0无意义）
      const rawSize = result.size && result.size.length > 0 ? result.size : ''
      if (showObservedInfo && rawSize.length > 0) {
        const sizeMatch = rawSize.match(/([\d.]+)/)
        if (sizeMatch && parseFloat(sizeMatch[1]) === 0) {
          this.objectDetailStore.selectedSize = ''
        } else {
          this.objectDetailStore.selectedSize = rawSize
        }
      } else {
        this.objectDetailStore.selectedSize = ''
      }
      this.objectDetailStore.selectedRise = showObservedInfo && result.rise && result.rise.length > 0 ? result.rise : ''
      this.objectDetailStore.selectedSet = showObservedInfo && result.set && result.set.length > 0 ? result.set : ''
      this.objectDetailStore.selectedTransit = showObservedInfo && result.transit && result.transit.length > 0 ? result.transit : ''
      this.objectDetailStore.selectedPhase = showObservedInfo && typeof result.phase === 'number' ? (result.phase as number).toFixed(0) + '%' : ''
      this.objectDetailStore.selectedElongation = showObservedInfo && typeof result.elongation === 'number' ? (result.elongation as number).toFixed(1) + '°' : ''
      this.objectDetailStore.applyCustomInformationMask(this.infoWindowStore.informationMode, (key: string): boolean => this.infoWindowStore.informationMaskHas(key))
      // 选中成功后弹出独立浮动详情卡（新目标默认极简大卡 / 时间面板下为轻量卡；同一目标刷新时保留展开态）
      if (targetChanged) {
        this.dismissedObjectName = ''
        this.objectDetailStore.selectedConstellationCultureDescriptionExpanded = false
        // 换了目标就回到极简形态：观测模式下的「展开」只对当前这颗天体有效。
        this.infoWindowStore.resetObserveExpand()
      }
      // 时间面板打开时卡片只能是轻量卡，不允许再次点选把大卡顶出来。
      const timeLight = this.isTimePanelActive()
      // 再次点选同一目标：
      // - 若已关闭：恢复为极简大卡（时间面板打开时为轻量卡）；
      // - 若正处于轻量卡：不展开，避免与时间面板叠层。
      const expandFromPillOnRetap = userReselect && !targetChanged && this.infoWindowStore.infoWinVisible
        && !this.infoWindowStore.infoWinExpanded && !timeLight
      if (reopenDismissedDetail) {
        this.dismissedObjectName = ''
        this.infoWindowStore.infoWinExpanded = !timeLight
        this.fullInspectorRequested = true
      } else if (expandFromPillOnRetap) {
        this.infoWindowStore.infoWinExpanded = true
        this.fullInspectorRequested = true
        if (this.objectDetailStore.selectedObjectIsArtificialSatellite()) {
          this.objectDetailStore.loadSelectedSatellitePasses()
        }
      }
      if (!preserveClosedDetail) {
        this.infoWindowStore.infoWinVisible = true
      }
      if (isNewSelection) {
        // 普通界面固定显示观测模式的极简大卡；只有时间面板打开时才退化为轻量卡。
        this.infoWindowStore.infoWinExpanded = !timeLight
        this.fullInspectorRequested = true
        this.objectMediaStore.objectInspectorMoreOpen = false
        this.objectDetailStore.bottomCardIndex = 2
        // The lightweight tap/search response deliberately has no detailFields.
        // Never leave the previous target's structured data visible while loading.
        this.objectDetailStore.selectedDetailFields = []
        this.objectDetailStore.selectedDetailLoaded = false
        this.objectDetailStore.selectedDetailRequestPending = false
        this.objectDetailStore.selectedSatellitePasses = []
        this.objectDetailStore.selectedSatellitePassesLoaded = false
        this.objectDetailStore.selectedSatellitePassesRequested = false
        // 点选时不立即触发 48 小时 SGP4 过境预测（会阻塞渲染线程 100ms+ 拖慢卫星轨道展开）；
        // 仅在用户打开资料页或主动刷新过境列表时按需加载。
        // Sensor tracking owns the camera. A gyro-mode search selects the
        // target and opens its card, but never starts a safe-area fly-to.
        if (!this.gyroStore.gyroscopeEnabled && !this.sessionToolStore.isObserverPlanetSelection(incomingName)) {
          if (placement === 'center') {
            this.navigateSelectedObjectTo(this.skyWidth / 2, this.skyHeight / 2, 'center')
          }
        }
      }
      this.gyroCtl().updateGyroTargetGuide(true)
      // 天体名称和资料均来自核心；不再用本地手写别名表覆盖官方名称。
      this.objectDetailStore.selectedInfo = ''
      // 换了新天体 → 按天体语义与光谱性格触发对应的和弦反馈
      if (isNewSelection) {
        AudioEngine.getInstance().chimeForSelection(result)
      }
      this.detailRefreshCtl().startDetailAutoRefresh()
      if (isNewSelection && !this.objectDetailStore.selectedDetailLoaded) {
        this.requestSelectedDetails(this.objectDetailStore.selectedName)
      }
    } else {
      this.objectDetailStore.selectedName = ''
      this.objectDetailStore.selectedEnglishName = ''
      this.objectDetailStore.selectedCatalogId = ''
      this.objectDetailStore.selectedDetailMediaPath = ''
      this.objectDetailStore.selectedDetailMediaKind = ''
      this.objectDetailStore.selectedDetailMediaLabel = ''
      this.objectDetailStore.selectedDetailModel = undefined
      this.objectDetailStore.selectedConstellationCultureId = ''
      this.objectDetailStore.selectedConstellationCultureName = ''
      this.objectDetailStore.selectedConstellationCultureDescription = ''
      this.objectDetailStore.selectedConstellationCultureDescriptionBlocks = []
      this.objectDetailStore.selectedConstellationCultureDescriptionSource = ''
      this.objectDetailStore.selectedObjectType = ''
      this.objectDetailStore.selectedTemperatureK = 0
      this.objectDetailStore.selectedType = ''
      this.objectDetailStore.selectedSatellitePasses = []
      this.objectDetailStore.selectedSatellitePassesLoaded = false
      this.objectDetailStore.selectedSatellitePassesRequested = false
      this.objectDetailStore.selectedStationComplex = undefined
      this.objectDetailStore.selectedStatus = result.query && result.query.length > 0 ? 'Try English name' : 'No match'
      this.objectDetailStore.selectedMagnitude = ''
      this.objectDetailStore.selectedApparentMagnitude = ''
      this.objectDetailStore.selectedAirmass = ''
      this.objectDetailStore.selectedExtinction = ''
      this.objectDetailStore.selectedDetailFields = []
      this.objectDetailStore.selectedDetailLoaded = false
      this.objectDetailStore.selectedDetailRequestPending = false
      this.objectDetailStore.selectedCoordEq = ''
      this.objectDetailStore.selectedCoordEqJ2000 = ''
      this.objectDetailStore.selectedCoordApparentAltAz = ''
      this.objectDetailStore.selectedCoordGeometricAltAz = ''
      this.objectDetailStore.selectedCoordEcliptic = ''
      this.objectDetailStore.selectedCoordEclipticJ2000 = ''
      this.objectDetailStore.selectedCoordGalactic = ''
      this.objectDetailStore.selectedCoordSupergalactic = ''
      this.objectDetailStore.selectedCoordParallactic = ''
      this.objectDetailStore.selectedCoordAlt = ''
      this.objectDetailStore.selectedHourAngle = ''
      this.objectDetailStore.selectedMeanSiderealTime = ''
      this.objectDetailStore.selectedApparentSiderealTime = ''
      this.objectDetailStore.selectedConstellation = ''
      this.objectDetailStore.selectedDistance = ''
      this.objectDetailStore.selectedDistanceCompact = ''
      this.objectDetailStore.selectedDistanceStatus = ''
      this.objectDetailStore.selectedTleOutdated = false
      this.objectDetailStore.selectedCometTailBestJD = 0
      this.objectDetailStore.selectedCometTailBestDate = ''
      this.objectDetailStore.selectedCometTailBestFov = 24
      this.objectDetailStore.selectedReentrySpacecraftId = ''
      this.objectDetailStore.selectedReentryLandingSiteId = ''
      this.objectDetailStore.selectedUpcomingReturnUtc = ''
      this.gyroCtl().clearGuideTarget()
      this.gyroStore.gyroGuideVisible = false
      this.objectDetailStore.selectedSize = ''
      this.objectDetailStore.selectedRise = ''
      this.objectDetailStore.selectedSet = ''
      this.objectDetailStore.selectedTransit = ''
      this.objectDetailStore.selectedPhase = ''
      this.objectDetailStore.selectedElongation = ''
      this.objectMediaStore.objectInspectorMoreOpen = false
      this.objectMediaStore.objectInspectorMediaPath = ''
      this.objectMediaStore.objectInspectorMediaKind = 'none'
      this.objectMediaStore.objectInspectorMediaLabel = ''
      this.objectMediaStore.objectInspectorMediaLoading = false
      this.objectMediaStore.objectInspectorMediaDecoding = false
      this.objectInspectorMediaCtl().clearObjectInspectorDecodedImage()
      this.objectMediaStore.objectInspectorMediaLoadFailed = false
      this.objectMediaStore.objectInspectorMediaPreparationFailed = false
      this.objectInspectorMediaCtl().stopObjectInspectorMediaWarmup()
      this.objectInspectorMediaCtl().clearResolutionState()
      this.objectMediaStore.objectInspectorMediaFullscreen = false
      this.objectMediaStore.objectInspectorMediaPreviewPath = ''
      this.objectMediaStore.objectInspectorMediaPreviewLoading = false
      this.objectMediaStore.objectInspectorMediaPreviewFailed = false
      this.infoWindowStore.infoWinVisible = false
      this.objectDetailStore.selectedInfo = '当前位置没有可选天体，请放大或使用搜索'
      this.astroCalcCtl().clearRtsSelectionResults()
    }
    this.syncObservingProximityShare()
  }

  /** 儒略日 -> 'YYYY-MM-DD HH:mm:ss' 本地显示文本（入参需已含 UTC 偏移）。 */

  private formatObservationTime(raw: string): string {
    if (!raw || raw.length === 0) {
      return '--'
    }
    // C++ has already applied the observation location's UTC offset before it
    // serializes timeText. Parsing the ISO value as a device-local Date applied
    // a second timezone conversion every 3 seconds, racing the lightweight JD
    // refresh and making the digits visibly jump. Preserve that local clock.
    let text = raw.trim()
    if (text.endsWith('Z')) {
      text = text.slice(0, -1)
    } else {
      const plus = text.lastIndexOf('+')
      const minus = text.lastIndexOf('-')
      const zoneStart = Math.max(plus, minus)
      if (zoneStart > 10) {
        text = text.slice(0, zoneStart)
      }
    }
    return text.replace('T', ' ')
  }

  private dismissObjectInspector(): void {
    const dismissFromPill = !this.infoWindowStore.infoWinExpanded
    if (this.objectDetailStore.selectedUiLayoutTimer !== 0) {
      clearTimeout(this.objectDetailStore.selectedUiLayoutTimer)
      this.objectDetailStore.selectedUiLayoutTimer = 0
    }
    this.infoWindowStore.infoWinVisible = false
    this.infoWindowStore.infoWinExpanded = false
    this.objectMediaStore.objectInspectorMoreOpen = false
    this.dismissedObjectName = this.objectDetailStore.selectedName
    // 关卡片即结束本次「临时展开」，下次选星仍以极简形态出现。
    this.infoWindowStore.resetObserveExpand()
    this.lastInfoWinCloseMs = Date.now()
    this.skyTouchActive = false
    this.skyTouchFeedback = false
    this.skyDragging = false
    if (dismissFromPill) {
      // 从时间面板轻量卡点 ✕ 时一并清除当前选中与准星，避免残留空准星。
      const requestSerial = ++this.skySelectionRequestSerial
      this.detailRefreshCtl().stop()
      this.applySelectedObject({ ok: true, found: false } as StellariumBridgeResponse)
      this.callInteractive('clearSelection', '', (result) => {
        if (requestSerial !== this.skySelectionRequestSerial) { return }
        this.applySelectedObject(result)
      })
    }
    // Closing the inspector must not alter the camera mode. Tracking and
    // fixed-position anchoring are independent of the card's visibility.
    this.syncObservingProximityShare()
  }

  private showFullObjectInspector(): void {
    this.infoWindowStore.infoWinVisible = true
    // 时间面板打开时详情卡保持轻量形态；关闭时间面板后自动恢复极简大卡。
    this.infoWindowStore.infoWinExpanded = !this.isTimePanelActive()
    this.fullInspectorRequested = true
    this.objectMediaStore.objectInspectorMoreOpen = false
    this.objectDetailStore.bottomCardIndex = 2
    this.dismissedObjectName = ''
    this.resetPanelIdle()
    this.refreshSelectedObject()
    this.scheduleSelectedObjectForUiChange(320)
    this.syncObservingProximityShare()
  }

  private toggleObjectInspector(): void {
    if (!this.objectDetailStore.hasSelectedObject()) {
      this.flashHint(I18n.t('center_requires_selection'))
      return
    }
    if (this.infoWindowStore.infoWinVisible) {
      this.dismissObjectInspector()
    } else {
      this.showFullObjectInspector()
    }
  }

  private selectedDisplayValue(key: string): string {
    switch (key) {
      case 'selectedAirmass': return this.objectDetailStore.selectedAirmass
      case 'selectedApparentMagnitude': return this.objectDetailStore.selectedApparentMagnitude
      case 'selectedApparentSiderealTime': return this.objectDetailStore.selectedApparentSiderealTime
      case 'selectedConstellation': return zhNameOf(this.objectDetailStore.selectedConstellation)
      case 'selectedCoordAlt': return this.objectDetailStore.selectedCoordAlt
      case 'selectedCoordApparentAltAz': return this.objectDetailStore.selectedCoordApparentAltAz || this.objectDetailStore.selectedCoordAlt
      case 'selectedCoordEcliptic': return this.objectDetailStore.selectedCoordEcliptic
      case 'selectedCoordEclipticJ2000': return this.objectDetailStore.selectedCoordEclipticJ2000
      case 'selectedCoordEq': return this.objectDetailStore.selectedCoordEq.trim()
      case 'selectedCoordEqJ2000': return this.objectDetailStore.selectedCoordEqJ2000.trim()
      case 'selectedCoordGalactic': return this.objectDetailStore.selectedCoordGalactic
      case 'selectedCoordGeometricAltAz': return this.objectDetailStore.selectedCoordGeometricAltAz
      case 'selectedCoordParallactic': return this.objectDetailStore.selectedCoordParallactic
      case 'selectedCoordSupergalactic': return this.objectDetailStore.selectedCoordSupergalactic
      case 'selectedDistance': return this.objectDetailStore.selectedDistance
      case 'selectedElongation': return this.objectDetailStore.selectedElongation
      case 'selectedEnglishName': return this.objectDetailStore.selectedEnglishName
      case 'selectedExtinction': return this.objectDetailStore.selectedExtinction
      case 'selectedHourAngle': return this.objectDetailStore.selectedHourAngle
      case 'selectedMagnitude': return this.objectDetailStore.selectedMagnitude
      case 'selectedMeanSiderealTime': return this.objectDetailStore.selectedMeanSiderealTime
      case 'selectedPhase': return this.objectDetailStore.selectedPhase
      case 'selectedRise': return this.objectDetailStore.selectedRise
      case 'selectedSet': return this.objectDetailStore.selectedSet
      case 'selectedSize': return this.objectDetailStore.selectedSize
      case 'selectedTransit': return this.objectDetailStore.selectedTransit
      case 'extinctionUnits': return this.objectDetailStore.selectedExtinction.length > 0 ? this.objectDetailStore.selectedExtinction + ' 等' : ''
      case 'atmosphere': return this.objectDetailStore.expandedAtmosphereSummary()
      default: return ''
    }
  }

  private selectObjectDetailTab(index: number): void {
    if (index === this.objectDetailStore.bottomCardIndex) return
    const direction = index > this.objectDetailStore.bottomCardIndex ? 1 : -1
    const transitionId = ++this.objectDetailTabTransitionId
    this.getUIContext().animateTo({ duration: 100, curve: Curve.EaseIn, onFinish: () => {
      if (transitionId !== this.objectDetailTabTransitionId) return
      this.objectDetailStore.bottomCardIndex = index
      this.objectDetailContentTranslateX = 0 - direction * 10
      this.getUIContext().animateTo({ duration: 170, curve: Curve.EaseOut }, () => {
        this.objectDetailContentOpacity = 1
        this.objectDetailContentTranslateX = 0
      })
    } }, () => {
      this.objectDetailContentOpacity = 0
      this.objectDetailContentTranslateX = direction * 8
    })
  }

  // 详情卡/搜索面板「加入观测列表」：key 优先用引擎英文名（WUT/桌面查找键），
  // 显示名快照用当前本地化名；元数据一并写入，分享/导出时不再临时猜。
  private selectedObservingKey(): string {
    const english = this.objectDetailStore.selectedEnglishName.trim()
    return english.length > 0 ? english : this.objectDetailStore.selectedName
  }

  private selectedObservingMeta(): ObservingTargetMeta {
    const magnitudeText = this.objectDetailStore.selectedMagnitude.trim()
    const magnitude = magnitudeText.length > 0 ? Number(magnitudeText) : NaN
    const type = this.objectDetailStore.selectedType.length > 0
      ? this.objectDetailStore.selectedType : this.objectDetailStore.selectedObjectType
    const meta: ObservingTargetMeta = {
      catalogId: this.objectDetailStore.selectedCatalogId,
      objectType: type,
      objectTypeI18n: type.length > 0 ? zhType(type) : '',
      magnitude: Number.isFinite(magnitude) ? magnitude : -999,
      constellation: this.objectDetailStore.selectedConstellation
    }
    return meta
  }

  private selectedInObservingList(): boolean {
    return this.obsListStore.hasTarget(this.objectDetailStore.selectedName) ||
      this.obsListStore.hasTarget(this.objectDetailStore.selectedEnglishName)
  }

  private toggleSelectedObservingList(): void {
    const key = this.selectedObservingKey()
    if (key.length === 0) return
    const existing = this.obsListStore.recordByName(key)
    if (existing !== null) {
      this.obsListStore.removeTarget(existing.key)
      this.flashHint(I18n.t('i0079'))
    } else {
      this.obsListStore.addKnownTarget(key, this.objectDetailStore.selectedName, this.selectedObservingMeta())
      this.flashHint(I18n.t('i0080'))
    }
  }

// ----- 搜索 -----

  // Retained as a reference implementation for diagnosing sensor-fusion
  // differences. The active implementation above intentionally does not
  // anchor the sky view to an arbitrary startup pose.
  private searchObject(name: string, catalogModuleId: string = '', exactSelectionPayload: string = '', placement: string = ''): void {
    const query = name.trim()
    if (query.length === 0) {
      return
    }
    this.flashHint(I18n.t('i0070').replace('%s', query))
    // 保存搜索历史（去重，最多保留 20 条）
    const hist = this.searchStore.searchHistory.filter(h => h !== query)
    hist.unshift(query)
    this.searchStore.searchHistory = hist.slice(0, 20)
    this.searchStore.saveSearchHistoryToStorage()
    const gyroSelection = this.gyroStore.gyroscopeEnabled
    let payload = exactSelectionPayload.length > 0
      ? exactSelectionPayload
      : (catalogModuleId.length > 0 ? 'catalog|' + catalogModuleId + '|' + query : query)
    if (gyroSelection) { payload += '|selectOnly' }
    this.callInteractive('searchObject', payload, (result) => {
      if (result.found === true) {
        const selectedEnglishName = result.englishName ?? result.name ?? query
        const observerPlanetSelection = this.sessionToolStore.isObserverPlanetSelection(selectedEnglishName)
        const returnToGraph = this.astroCalcCtl().graphPickerActive()
        const returnToRts = this.astroCalcCtl().rtsPickerActive()
        const returnToEphemeris = this.astroCalcCtl().ephemerisPickerActive()
        const returnToAstroCalc = returnToGraph || returnToRts || returnToEphemeris
        // Close the search sheet before calculating the target's final safe
        // point. Otherwise the first navigation avoids the old 9/10 sheet,
        // then visibly performs a second correction for the top detail card.
        if (this.activePanel === 'search' && !returnToAstroCalc) {
          // Do this in-place instead of closePanel(): that generic helper
          // schedules a later recenter for the closing sheet, which can race
          // the newly opened object card and undo its safe target.
          this.timeCtl().stopPanelTimers()
          this.getUIContext().animateTo({ duration: 260, curve: curves.springMotion(0.45, 0.9) }, () => {
            this.panelVisible = false
          })
        }
        const selectionPlacement = placement.length > 0 ? placement : (returnToAstroCalc ? '' : 'center')
        this.applySelectedObject(result, false, selectionPlacement, true)
        if (returnToGraph) {
          this.astroCalcCtl().clearTargetPickerFlags()
          this.astroStore.astroTab = 4
          this.setPanel('astro')
        } else if (returnToRts) {
          this.astroCalcCtl().clearTargetPickerFlags()
          this.astroStore.astroTab = 2
          this.setPanel('astro')
        } else if (returnToEphemeris) {
          this.astroCalcCtl().clearTargetPickerFlags()
          this.astroStore.astroTab = 1
          this.setPanel('astro')
          this.astroCalcCtl().loadEphemeris()
        }
        // Search navigation and safe-area placement already own the camera.
        // Enabling tracking here would call moveToObject() a second time after
        // the detail card is laid out, pulling a safely placed target back to
        // the screen centre. Keep gyro/observer selections explicitly stopped;
        // normal searches remain anchored at the position reached by navigation.
        if (gyroSelection || observerPlanetSelection) {
          this.setTrackingState(false)
        } else {
          this.trackingText = 'Off'
        }
        const displayName = zhNameOf(this.objectDetailStore.selectedName.length > 0 ? this.objectDetailStore.selectedName : query)
        this.flashHint(I18n.t('i0071').replace('%s', displayName))
      } else {
        this.applySelectedObject(result)
        this.flashHint(I18n.t('i0072').replace('%s', query))
      }
    })
  }

// ----- 位置 / 观测点 -----

  private observingListCtl(): ObservingListController {
    if (this.observingListControllerImpl === null) {
      this.observingListControllerImpl = new ObservingListController()
      this.observingListControllerImpl.attachPort(this.commandPort())
    }
    return this.observingListControllerImpl
  }

  private addWutTargetToObservingList(target: WutTarget): void {
    const name = (target.englishName ?? '').trim()
    if (name.length === 0 || this.obsListStore.hasTarget(name)) { return }
    const type = target.type ?? ''
    const meta: ObservingTargetMeta = {
      catalogId: '',
      objectType: type,
      objectTypeI18n: type.length > 0 ? zhType(type) : '',
      magnitude: target.magnitude ?? -999,
      constellation: target.constellation ?? ''
    }
    this.obsListStore.addKnownTarget(name, target.name ?? '', meta)
    this.flashHint(I18n.t('i0080'))
  }

  private removeObservingTarget(name: string): void {
    this.obsListStore.removeTargetByName(name)
    this.flashHint(I18n.t('i0079'))
  }

  // 标记/撤销已观测：单条写入 + toast；随后 best-effort 补写模拟时间与地点时区。
  // 观测时间用记录时区偏移（东正）显示，不随设备之后改时区而漂移。
  private markObservingTargetObserved(key: string, observed: boolean, timestamp: number): void {
    const at = this.obsListStore.setObserved(key, observed, timestamp)
    if (at < 0) return
    const offset = -new Date(at).getTimezoneOffset()
    this.flashHint(I18n.format('obs_observed_toast', [formatObservedTime(at, offset)]))
  }

  private clearObservingTimestamps(): void {
    this.obsListStore.clearObservedTimestamps()
    this.flashHint(I18n.t('obs_times_cleared'))
  }

  // 观测列表行居中：已知目标走 searchObject；自定义/带记录坐标的目标走 gotoRADec（J2000），
  // 固定第三参 0 关闭 select_nearest，并先清旧选中，避免视角移到空白天区后旧目标仍高亮。
  private centerObservingRecord(record: ObservingTargetRecord): void {
    if (record.custom || record.hasManualCoords) {
      this.callInteractive('clearSelection', '', () => {})
      const payload = record.raHours.toString() + '|' + record.decDegrees.toString() + '|0'
      this.callInteractive('gotoRADec', payload, (r: StellariumBridgeResponse) => {
        this.flashHint(r.ok === true ? I18n.t('msg_goto_coord') : I18n.t('msg_navigation_failed'))
      })
      return
    }
    this.searchObject(record.englishName.length > 0 ? record.englishName : record.key)
  }

  private newCustomObservingKey(): string {
    return 'custom:' + Date.now().toString(36) + Math.floor(Math.random() * 1679616).toString(36)
  }

  // 自定义目标 / 已知目标记录实际坐标：面板已做纯语法校验，这里再次解析并负责换算与写入。
  // mode=date/hourangle 经 ObservingListController.convertCoords 转为 J2000；
  // 桥不可达时回 'convert'，面板提示「坐标换算需要引擎支持」。
  private submitObservingCustomTarget(input: ObservingCustomTargetInput,
    onResult: (ok: boolean, errorCode: string) => void): void {
    const raValue = parseHoursValue(input.raText)
    const decValue = parseDegreesValue(input.decText)
    const mode = input.mode === 'date' || input.mode === 'hourangle' ? input.mode : 'j2000'
    if (mode === 'hourangle') {
      if (!isValidHourAngleHours(raValue)) {
        onResult(false, 'ra')
        return
      }
    } else if (!isValidRaHours(raValue)) {
      onResult(false, 'ra')
      return
    }
    if (!isValidDecDegrees(decValue)) {
      onResult(false, 'dec')
      return
    }
    const apply = (raJ2000: number, decJ2000: number, coordSource: string): void => {
      let target: ObservingTargetRecord | null = null
      if (input.overrideKey.length > 0) {
        this.obsListStore.setManualCoords(input.overrideKey, raJ2000, decJ2000, coordSource)
        target = this.obsListStore.recordByKey(input.overrideKey)
        this.flashHint(I18n.t('obs_custom_coords_saved'))
      } else {
        const name = input.name.trim()
        const key = this.newCustomObservingKey()
        const record: ObservingTargetRecord = {
          key: key,
          englishName: '',
          displayName: name,
          custom: true,
          designation: name,
          catalogId: '',
          objectType: 'custom',
          objectTypeI18n: I18n.t('obs_custom_type'),
          magnitude: -999,
          constellation: '',
          raHours: raJ2000,
          decDegrees: decJ2000,
          hasManualCoords: true,
          coordSource: coordSource,
          observedAt: -1,
          observedAtOffsetMinutes: -1,
          observedTimeZone: '',
          observedJd: -1,
          observedTimeMode: 'live',
          notes: input.notes,
          addedAt: Date.now(),
          heroImagePath: ''
        }
        this.obsListStore.addCustomTarget(record)
        target = this.obsListStore.recordByKey(key)
        this.flashHint(I18n.format('obs_custom_added', [name]))
      }
      if (input.centerAfter && target !== null) this.centerObservingRecord(target)
      onResult(true, '')
    }
    if (mode === 'j2000') {
      apply(raValue, decValue, 'j2000')
      return
    }
    this.observingListCtl().convertCoords(mode, raValue, decValue,
      (ok: boolean, raJ2000: number, decJ2000: number) => {
        if (!ok) {
          onResult(false, 'convert')
          return
        }
        apply(raJ2000, decJ2000, mode)
      })
  }

  // 地点快照（§7）：source 取持久化观测点来源；GPS 优先用已持久化的县区名，
  // 缺失时才调用系统逆地理编码；其余来源走本地城市库，非地球只显示引擎名。
  private resolveObservingLocation(onDone: (snapshot: ObservingLocationSnapshot) => void): void {
    // 必须恰好收口一次：getObserverInfo 在渲染泵忙碌/启动期可能超过交互式轮询预算，
    // 若不交回常规就绪轮询并给出最终兜底，分享/导出管线会静默悬挂。
    const deliver = (r: StellariumBridgeResponse): void => {
      const latitude = Number(r.latitude)
      const longitude = Number(r.longitude)
      const altitude = Number(r.altitude)
      const planet = r.planet !== undefined && r.planet !== null && String(r.planet).length > 0 ? String(r.planet) : 'Earth'
      const engineName = r.name !== undefined && r.name !== null ? String(r.name).trim() : ''
      const source = this.locationPickerStore.locationSource.length > 0 ? this.locationPickerStore.locationSource : 'named'
      const done = (name: string, countyName: string): void => {
        onDone({
          source: source,
          name: name,
          countyName: countyName,
          latitude: Number.isFinite(latitude) ? latitude : 0,
          longitude: Number.isFinite(longitude) ? longitude : 0,
          altitude: Number.isFinite(altitude) ? altitude : 0,
          planet: planet
        })
      }
      if (planet !== 'Earth') {
        // 非地球只显示引擎名；名称为空时仅显示坐标，不伪造地点名。
        done(engineName, '')
        return
      }
      const engineNameUsable = engineName.length > 0 && engineName !== I18n.t('custom_location') &&
        engineName !== I18n.t('m_current_location')
      if (source !== 'gps' && engineNameUsable) {
        done(engineName, '')
        return
      }
      const localFallback = (): void => {
        const city = nearestCityName(latitude, longitude)
        done(city.length > 0 ? city : (engineNameUsable ? engineName : ''), '')
      }
      if (source === 'gps') {
        const storedCounty = this.locationPickerStore.gpsPlaceDetail.trim()
        if (storedCounty.length > 0) {
          done(storedCounty + I18n.t('obs_location_gps_suffix'), storedCounty)
          return
        }
        this.hostLocationPort.reverseGeocodeCountyName(latitude, longitude).then((county: string) => {
          if (county.length > 0) {
            done(county + I18n.t('obs_location_gps_suffix'), county)
          } else {
            localFallback()
          }
        }).catch(() => { localFallback() })
        return
      }
      localFallback()
    }
    this.callInteractive('getObserverInfo', '', deliver, () => {
      // 交互式预算耗尽后改用常规就绪轮询（约 6s）；仍失败则用位置面板缓存坐标收口。
      this.callNativeWhenReady('getObserverInfo', '', deliver, 0, 200, 30, () => {
        const source = this.locationPickerStore.locationSource.length > 0 ? this.locationPickerStore.locationSource : 'named'
        onDone({
          source: source,
          name: '',
          countyName: '',
          latitude: this.locationPickerStore.locationPickerLatitude,
          longitude: this.locationPickerStore.locationPickerLongitude,
          altitude: this.locationPickerStore.locationPickerAltitude,
          planet: 'Earth'
        })
      })
    })
  }

  private copyObservingList(): void {
    const records = this.obsListStore.records
    if (records.length === 0) return
    this.resolveObservingLocation((location: ObservingLocationSnapshot) => {
      const text = buildObservingCopyText(records, location, new Date(), I18n.t('obs_unobserved'),
        (record: ObservingTargetRecord): string => record.displayName.length > 0 ? record.displayName
          : this.wutStore.observingDisplayName(record.englishName.length > 0 ? record.englishName : record.key),
        I18n.t('obs_copied_title'), I18n.t('obs_copy_location_label'), I18n.t('obs_location_unknown'))
      copyTextToClipboard(this.hostPlatformPort, text, I18n.format('obs_copied', [records.length.toString()]),
        { flashHint: (hint: ResourceStr): void => this.flashHint(hint) })
    })
  }

  // 导出 JSON（「另存为」）：完整记录块 + 桌面兼容块。
  private exportObservingJsonToUser(): void {
    this.resolveObservingLocation((location: ObservingLocationSnapshot) => {
      const now = new Date()
      const json = buildObservingExportJson(this.obsListStore.records, this.obsListStore.heroKey, location, now,
            I18n.t('obs_copied_title'))
      this.hostMediaPort.saveTextFileAs(json, observingExportFileName(now), 'JSON|.json', (result: MediaSaveResult) => {
        if (result === MediaSaveResult.Saved) this.flashHint(I18n.t('obs_exported'))
        else if (result === MediaSaveResult.Failed) this.flashHint(I18n.t('obs_share_failed'))
      })
    })
  }

  // CLI exportObservingJson 固定缓存路径（不弹 picker）。
  private writeObservingExportCache(json: string): string {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
    const dir = ctx.cacheDir + '/observing-share'
    try {
      fileIo.mkdirSync(dir, true)
    } catch (_e) {
      // 目录已存在时 mkdirSync 会抛 EEXIST；继续写入。
    }
    const path = dir + '/observing-log.json'
    const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    try {
      fileIo.writeSync(file.fd, json)
    } finally {
      fileIo.closeSync(file)
    }
    return path
  }

  // 导入 JSON：格式检测与对象逆映射在纯函数，宿主负责 picker/扫码、合并策略与提示。
  private applyObservingImportText(text: string, mode: string): void {
    let parsed: ObservingImportResult
    try {
      parsed = parseObservingImportText(text)
    } catch (_e) {
      this.flashHint(I18n.t('obs_import_failed'))
      return
    }
    if (!parsed.ok) {
      this.flashHint(parsed.error === 'newer_version' ? I18n.t('obs_import_newer') : I18n.t('obs_import_failed'))
      return
    }
    this.flashHint(I18n.t('obs_import_resolving'))
    this.observingListCtl().resolveImportedRecords(parsed.records,
      (imported: ObservingTargetRecord[], _resolvedCount: number, skippedByResolver: number) => {
        try {
          if (mode === 'replace') {
            const heroKey = parsed.heroKey.length > 0 && imported.some((record: ObservingTargetRecord) =>
              record.key === parsed.heroKey) ? parsed.heroKey : ''
            this.obsListStore.replaceAll(imported, heroKey)
          } else {
            const merged = mergeImportedRecords(this.obsListStore.records, imported)
            const currentHero = this.obsListStore.heroKey
            const heroExists = currentHero.length > 0 && merged.some((record: ObservingTargetRecord) =>
              record.key === currentHero)
            this.obsListStore.replaceAll(merged, heroExists ? currentHero : parsed.heroKey)
          }
          const skipped = parsed.skipped + skippedByResolver
          const suffix = skipped > 0 ? '，' + I18n.format('obs_import_skipped', [skipped.toString()]) : ''
          this.flashHint(I18n.format('obs_imported', [imported.length.toString()]) + suffix)
        } catch (_e) {
          this.flashHint(I18n.t('obs_import_failed'))
        }
      })
  }

  private importObservingJsonFromFile(mode: string): void {
    this.hostMediaPort.pickDocumentToDir('observing-imports',
      ['JSON|.json', 'Stellarium 观测列表|.sol', 'Stellarium 观测列表|.ol'], 'observing-log.json')
      .then((result: MediaImportResult) => {
        if (result.cancelled) return
        try {
          const text = this.hostMediaPort.readTextFile(result.path, 1048576, 'observing list')
          this.hostMediaPort.deleteFile(result.path)
          this.applyObservingImportText(text, mode)
        } catch (_e) {
          this.flashHint(I18n.t('obs_import_failed'))
        }
      })
  }

  // 扫码导入：系统 ScanKit 默认 UI，扫分享卡二维码后复用同一 JSON 解析/合并管线。
  private scanObservingImportQr(mode: string): void {
    this.requestCameraPermission().then((granted: boolean) => {
      if (!granted) {
        this.flashHint(I18n.t('obs_import_permission_denied'))
        return
      }
      try {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext
        scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE] })
          .then((result: scanBarcode.ScanResult) => {
            const text = result.originalValue !== undefined && result.originalValue !== null
              ? String(result.originalValue) : ''
            if (text.length === 0) {
              this.flashHint(I18n.t('obs_import_scan_failed'))
              return
            }
            this.applyObservingImportText(text, mode)
          })
          .catch((error: BusinessError) => {
            if (error.code === 1000500002) {
              this.flashHint(I18n.t('obs_import_scan_cancelled'))
            } else {
              this.flashHint(I18n.t('obs_import_scan_failed'))
            }
          })
      } catch (_e) {
        this.flashHint(I18n.t('obs_import_scan_failed'))
      }
    }).catch(() => {
      this.flashHint(I18n.t('obs_import_scan_failed'))
    })
  }

  private async requestCameraPermission(): Promise<boolean> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const atManager = abilityAccessCtrl.createAtManager()
      const permissions: Array<Permissions> = ['ohos.permission.CAMERA']
      const result = await atManager.requestPermissionsFromUser(context, permissions)
      return result.authResults.length > 0 && result.authResults[0] === 0
    } catch (_e) {
      return false
    }
  }

  // ---- 观测记录分享图（§8.6–§8.9）----

  private observingShareName(record: ObservingTargetRecord): string {
    if (record.displayName.length > 0) return record.displayName
    return this.wutStore.observingDisplayName(record.englishName.length > 0 ? record.englishName : record.key)
  }

  private currentObservingShareLinkPayload(): ObservingShareLinkPayload | null {
    return buildObservingShareLinkPayload(
      this.obsListStore.records,
      this.obsListStore.heroKey,
      I18n.t('obs_export_list_name'),
      (record: ObservingTargetRecord): string => this.observingShareName(record),
      (firstName: string): string => I18n.format('obs_share_link_single_title', [firstName]),
      (firstName: string, count: number): string =>
        I18n.format('obs_share_link_multi_title', [firstName, count.toString()]),
      I18n.t('obs_share_link_desc_prefix')
    )
  }

  private currentSelectedObjectSharePayload(): ObservingShareLinkPayload | null {
    if (this.objectDetailStore.selectedStatus !== 'Selected' || !this.infoWindowStore.infoWinVisible) {
      return null
    }
    const query = this.objectDetailStore.selectedEnglishName.trim().length > 0
      ? this.objectDetailStore.selectedEnglishName.trim()
      : (this.objectDetailStore.selectedCatalogId.trim().length > 0
        ? this.objectDetailStore.selectedCatalogId.trim()
        : this.objectDetailStore.selectedName.trim())
    const displayName = this.objectDetailStore.selectedName.trim().length > 0
      ? this.objectDetailStore.selectedName.trim()
      : query
    if (query.length === 0) return null
    const objectType = this.objectDetailStore.selectedType.trim()
    const metaParts: string[] = []
    if (this.objectDetailStore.selectedConstellation.trim().length > 0) {
      metaParts.push(this.objectDetailStore.selectedConstellation.trim())
    }
    const mag = this.objectDetailStore.selectedMagnitude.trim()
    if (mag.length > 0 && mag !== '--') {
      metaParts.push(I18n.format('obs_share_magnitude', [mag]))
    }
    const nowJd = Date.now() / 86400000.0 + 2440587.5
    const hasValidSimJd = Number.isFinite(this.lastSimulationJd) && this.lastSimulationJd > 2000000
    // 与真实当前时刻偏差超过 2 分钟才携带模拟儒略日；实时星空不带 j，接收端保持实时且不弹「时间已更改」。
    const simJd = (hasValidSimJd && Math.abs(this.lastSimulationJd - nowJd) * 86400.0 > 120.0)
      ? this.lastSimulationJd
      : -1
    return buildObjectShareLinkPayload(
      query,
      displayName,
      objectType,
      metaParts,
      (name: string, typeText: string): string => typeText.length > 0
        ? I18n.format('obj_share_title_with_type', [name, typeText])
        : I18n.format('obj_share_title', [name]),
      I18n.t('obj_share_desc_prefix'),
      simJd
    )
  }

  private currentProximitySharePayload(): ObservingShareLinkPayload | null {
    if (this.panelVisible && this.activePanel === 'observing' && this.obsListStore.records.length > 0) {
      return this.currentObservingShareLinkPayload()
    }
    return this.currentSelectedObjectSharePayload()
  }

  private syncObservingProximityShare(): void {
    const observingReady = this.panelVisible && this.activePanel === 'observing' && this.obsListStore.records.length > 0
    const objectCardReady = this.objectDetailStore.selectedStatus === 'Selected' &&
      this.infoWindowStore.infoWinVisible &&
      (this.objectDetailStore.selectedEnglishName.trim().length > 0 || this.objectDetailStore.selectedName.trim().length > 0)
    const active = this.applicationInForeground &&
      hasCurrentPrivacyConsent() &&
      (observingReady || objectCardReady)
    this.observingProximityShare.syncProximityListeners(active)
  }

  private shareObservingListLink(): void {
    const payload = this.currentObservingShareLinkPayload()
    if (payload === null) {
      this.flashHint(I18n.t('obs_empty'))
      return
    }
    this.observingProximityShare.shareLink(payload, 'obs-share', this.isExpandedLayout, (ok: boolean) => {
      if (!ok) {
        this.flashHint(I18n.t('obs_share_link_failed'))
      }
    })
  }

  private shareSelectedObjectLink(): void {
    const payload = this.currentSelectedObjectSharePayload()
    if (payload === null) {
      this.flashHint(I18n.t('center_requires_selection'))
      return
    }
    this.observingProximityShare.shareLink(payload, 'obj-share-link', this.isExpandedLayout, (ok: boolean) => {
      if (!ok) {
        this.flashHint(I18n.t('obs_share_link_failed'))
      }
    })
  }

  private renderObservingShareCard(saveOnly: boolean, fixedPath: boolean, requestId: string): void {
    this.observingShareCtl().render(saveOnly, fixedPath, requestId)
  }

  // 分享编排下沉到 ObservingShareController；宿主只提供端口、快照卡与跨域动作。
  private observingShareCtl(): ObservingShareController {
    if (this.observingShareControllerImpl === null) {
      const hooks: ObservingShareHostHooks = {
        displayName: (record: ObservingTargetRecord): string => this.observingShareName(record),
        resolveLocation: (onDone: (snapshot: ObservingLocationSnapshot) => void): void =>
          this.resolveObservingLocation(onDone),
        flashHint: (text: string): void => this.flashHint(text),
        publishState: (json: string): void => {
          AppStorage.setOrCreate('stellariumObservingShareState', json)
        },
        setCardMounted: (mounted: boolean): void => { this.observingShareCardMounted = mounted },
        isCardReady: (): boolean => this.observingShareCardReady
      }
      this.observingShareControllerImpl = new ObservingShareController()
      this.observingShareControllerImpl.attach(this.hostObservingSharePort, this.commandPort(),
        () => selectObservingShareTargets(this.obsListStore.records, this.obsListStore.heroKey),
        this.observingShareCard, hooks)
    }
    return this.observingShareControllerImpl
  }

  private pickObservingHeroImage(key: string): void {
    this.hostObservingSharePort.pickHeroImage().then((path: string) => {
      if (path.length === 0) return
      this.obsListStore.setHeroImagePath(key, path)
      this.obsListStore.setHeroKey(key)
      this.flashHint(I18n.t('obs_image_picked'))
    }).catch(() => { this.flashHint(I18n.t('obs_share_failed')) })
  }

  private removeObservingHeroImage(key: string): void {
    this.obsListStore.clearHeroImage(key)
    this.flashHint(I18n.t('obs_image_removed'))
  }

  // 标记后的 best-effort 元数据补写（getSimulationTime / getObserverInfo）。
  // 桥不可达（UI-only 模拟器）时保持 -1/''，不阻塞标记；store 会校验 observedAt 未变才写。
  private enrichObservedRecord(key: string, observedAt: number, detectTimeMode: boolean = true): void {
    this.callInteractive('getSimulationTime', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      const jd = Number(r.jd)
      if (Number.isFinite(jd)) this.obsListStore.setObservedJd(key, observedAt, jd)
      // 核心判据：isRealtime 容忍启动时钟偏移；字段缺失（旧引擎）按实时处理，
      // 显式时间戳（CLI/恢复数据）强制实时。
      this.obsListStore.setObservedTimeMode(key, observedAt,
        detectTimeMode && r.isRealtime === false ? 'simulated' : 'live')
    })
    this.callInteractive('getObserverInfo', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true) return
      const timeZone = r.timeZone !== undefined && r.timeZone !== null ? String(r.timeZone) : ''
      if (timeZone.length > 0) this.obsListStore.setObservedTimeZone(key, observedAt, timeZone)
    })
  }

  // 精确到角秒：地球自转约 15″/秒，300ms 刷新时用户能直接看到坐标连续变化。

  // 天体名称由核心的官方 .qm 资源提供。ArkUI 只负责排版，不再维护
  // 第二套恒星、行星或深空天体译名。

  private wutTargetTitle(target: WutTarget): string {
    return celestialTitle(target.name ?? '', target.englishName ?? '')
  }

  // 前者迁至 common/derive/labels.ets（纯函数），后者迁至 LocationPickerStore。


  // 虚拟指星笔（多设备联动）目标端测试入口：输入高度角/方位角，调 pointAtSky
  // 把星图中心转到该方向并选中那颗星。手表/分布式未来只是另一种触发方式。
  private pointAtSkyTest(): void {
    const alt = this.sessionToolStore.pointAlt.trim()
    const az = this.sessionToolStore.pointAz.trim()
    this.callNativeWhenReady('pointAtSky', alt + '|' + az, (r: StellariumBridgeResponse) => {
      if (!r.ok) {
        this.sessionToolStore.pointResult = '指星笔命令未响应'
        this.flashHint('指星笔命令未响应')
        return
      }
      this.sessionToolStore.pointResult = '已指向 高度角' + alt + '° 方位角' + az + '°（星图下一帧转过去并选中中心星）'
      this.flashHint('星图已转向 ' + alt + '°/' + az + '°')
      // 等一帧让 pointAtSky 完成中心选中，再读选中天体
      setTimeout(() => {
        this.callNativeWhenReady('getSelectedObjectInfo', '', (r2: StellariumBridgeResponse) => {
          if (!r2.ok) return
          if (r2.found) {
            const nm = (r2.name !== undefined && r2.name !== null) ? String(r2.name) : '未知'
            const tp = (r2.type !== undefined && r2.type !== null) ? String(r2.type) : ''
            this.sessionToolStore.pointResult = '指向命中：' + nm + '（' + tp + '）'
            this.flashHint('指向命中：' + nm)
          } else {
            this.sessionToolStore.pointResult = '指向方向：' + alt + '°/' + az + '° 该处暂无可选中天体'
            this.flashHint('该处暂无可选中天体')
          }
        })
      }, 400)
    })
  }

  // （实测：该路径为桥驱动 pointAtSky，归 CommandPort）。

  // Jump to specific RA/Dec coordinates (J2000 equatorial).
  // 解析提取为 common/derive/coords.ets 纯函数（§6.4），支持十进制/冒号/字母/空格格式。
  private goToCoordinates(): void {
    const raStr: string = this.searchStore.coordInputRA.trim()
    const decStr: string = this.searchStore.coordInputDec.trim()
    if (raStr.length === 0 || decStr.length === 0) { return }
    const raHours = parseHoursValue(raStr)
    const decDeg = parseDegreesValue(decStr)
    if (!isValidRaHours(raHours) || !isValidDecDegrees(decDeg)) { return }
    this.callInteractive('gotoRADec', `${raHours}|${decDeg}`, (r: StellariumBridgeResponse) => {
      if (!r.ok) {
        this.flashHint(I18n.t('msg_navigation_failed'))
        return
      }
      this.flashHint(I18n.t('msg_goto_coord'))
    })
  }

  // 多设备接续 / 无缝流转（能力 A 的"会话搬运"目标端 + 脚手架）
  // 把当前星图会话(视线/FOV/时间/位置/选中星)导出成 JSON，可在另一台鸿蒙设备导入接续；
  // 完整跨设备一键流转需华为分布式软总线(Distributed Hardware Kit)。当前基础 SDK 已把
  // "导出/导入"做成统一命令桥，切到含分布式能力的 SDK 后这里即可改为设备发现+拉起目标 Ability。


  // 点击今晚天象卡片：跳到事件发生时刻，并锁定主角(lock)、框入卫星(月球)
  private gotoTonightEvent(jd: number, lock: string, title: string): void {
    const label = title.replace(/[^0-9A-Za-z\u4e00-\u9fa5]/g, '')
    this.flashHint(I18n.t('msg_navigating'))
    this.callNativeWhenReady('setJD', jd.toString(), () => {
      this.callNativeWhenReady('searchObject', lock, (r2: StellariumBridgeResponse) => {
        this.satelliteCtl().frameSatellite()
        const found = r2.found === true
        this.flashHint(found
          ? ('已跳至『' + label + '』时刻，锁定『' + lock + '』并框入月球(卫星)')
          : ('已跳至『' + label + '』时刻，但未找到『' + lock + '』'))
      })
    })
  }

// ----- 星空文化 -----

  private shouldFollowSkyCultureSimulationTime(): boolean {
    return this.applicationInForeground && this.activePanel === 'layers' && this.panelVisible &&
      this.viewTab === 5 && this.skyCultureSettingsStore.skyCultureTimeFiltering && !this.skyCultureSettingsStore.skyCultureRangeFiltering && this.skyCultureSettingsStore.skyCultureTimeFollowSimulation
  }

  // 宿主保留上面的前后台/面板路由谓词 shouldFollowSkyCultureSimulationTime 经 SkyCultureHostHooks 注入。
  // 锚点校正滚动的宿主侧（Scroller / 展开布局判定）经 correctSkyCultureRowScroll 注入。
  private correctSkyCultureRowScroll(id: string, delta: number): void {
    try {
      const scroller = this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller
      const offset = scroller.currentOffset()
      const targetOffset = Math.max(0, offset.yOffset + delta)
      scroller.scrollTo({ xOffset: offset.xOffset, yOffset: targetOffset, animation: false })
      hilog.info(0x0000, 'StellariumArkUI',
        '[sky-culture-anchor] id=%{public}s delta=%{public}s offset=%{public}s',
        id, delta.toFixed(1), targetOffset.toFixed(1))
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI',
        '[sky-culture-anchor] correction failed id=%{public}s error=%{public}s', id, String(error))
    }
  }

  private loadSkyCultureDetails(): void {
    if (this.skyCultureViewStore.currentSkyCultureId.length === 0) return
    const requestId = ++this.skyCultureDetailsRequestId
    this.skyCultureViewStore.detailsLoading = true
    this.skyCultureViewStore.detailError = ''
    this.callInteractive('getSkyCultureDetails', '', (r: StellariumBridgeResponse) => {
      if (requestId !== this.skyCultureDetailsRequestId) return
      if (r.ok !== true) {
        this.skyCultureViewStore.detailError = '未能读取该文化的资料。'
        this.skyCultureViewStore.detailsLoading = false
        this.skyCultureCtl().clearSkyCultureAnchor()
        return
      }
      this.skyCultureViewStore.currentSkyCultureId = r.id !== undefined ? r.id : this.skyCultureViewStore.currentSkyCultureId
      this.skyCultureCtl().armSkyCultureAnchor(this.skyCultureViewStore.currentSkyCultureId, requestId)
      this.skyCultureViewStore.currentSkyCulture = r.name !== undefined ? this.skyCultureSettingsStore.skyCultureDisplayName(this.skyCultureViewStore.currentSkyCultureId, r.name) : this.skyCultureViewStore.currentSkyCulture
      this.skyCultureSettingsStore.skyCultureLabelPickerOpen = ''
      this.skyCultureSettingsStore.skyCultureRegions = r.region !== undefined ? r.region : []
      this.skyCultureSettingsStore.skyCultureClassification = r.classification !== undefined ? r.classification : ''
      this.skyCultureSettingsStore.skyCultureLicense = r.license !== undefined ? r.license : ''
      this.skyCultureSettingsStore.skyCultureBoundariesType = r.boundariesType !== undefined ? r.boundariesType : 'none'
      this.skyCultureSettingsStore.skyCultureUsesCommonNames = r.usesCommonNames === true
      this.skyCultureSettingsStore.skyCultureBeginTime = r.beginTime !== undefined ? r.beginTime : 0
      this.skyCultureSettingsStore.skyCultureEndTime = r.endTime !== undefined ? r.endTime : 0
      this.skyCultureSettingsStore.skyCultureConstellationCount = r.constellationCount !== undefined ? r.constellationCount : 0
      this.skyCultureSettingsStore.skyCultureAsterismCount = r.asterismCount !== undefined ? r.asterismCount : 0
      this.skyCultureSettingsStore.skyCultureNativeNameCount = r.nativeNameCount !== undefined ? r.nativeNameCount : 0
      this.skyCultureSettingsStore.skyCultureArtCount = r.artCount !== undefined ? r.artCount : 0
      this.skyCultureSettingsStore.skyCultureHasAsterisms = r.hasAsterisms === true
      this.skyCultureSettingsStore.skyCultureHasZodiac = r.hasZodiac === true
      this.skyCultureSettingsStore.skyCultureHasLunarSystem = r.hasLunarSystem === true
      this.skyCultureSettingsStore.skyCultureShortLabels = r.abbreviatedNames === true
      this.skyCultureSettingsStore.skyCultureOverrideCommonNames = r.overrideCommonNames === true
      this.skyCultureSettingsStore.skyCultureDefaultId = r.defaultId !== undefined ? r.defaultId : ''
      this.skyCultureSettingsStore.skyCultureScreenStyleMask = this.skyCultureSettingsStore.skyCultureStyleMaskFromBridge(r.screenLabelStyle)
      this.skyCultureSettingsStore.skyCultureInfoStyleMask = this.skyCultureSettingsStore.skyCultureStyleMaskFromBridge(r.infoLabelStyle)
      this.skyCultureSettingsStore.skyCultureScreenLabelMode = this.skyCultureSettingsStore.skyCultureScreenLabelModeFromBridge(r.screenLabelStyle)
      this.skyCultureSettingsStore.skyCultureInfoLabelMode = this.skyCultureSettingsStore.skyCultureScreenLabelModeFromBridge(r.infoLabelStyle)
      this.skyCultureSettingsStore.skyCultureZodiacLabelMode = this.skyCultureSettingsStore.skyCultureScreenLabelModeFromBridge(r.zodiacLabelStyle)
      this.skyCultureSettingsStore.skyCultureLunarLabelMode = this.skyCultureSettingsStore.skyCultureScreenLabelModeFromBridge(r.lunarSystemLabelStyle)
      this.skyCultureViewStore.narration = cleanSkyCultureNarration(r.narration !== undefined ? r.narration : '')
      this.skyCultureViewStore.description = cleanSkyCultureDescription(r.description !== undefined ? r.description : '')
      this.skyCultureViewStore.descriptionBlocks = r.descriptionBlocks !== undefined ? r.descriptionBlocks : []
      this.skyCultureCtl().clearSkyCultureArtThumbnails()
      this.skyCultureViewStore.artItems = r.constellationArt !== undefined ? r.constellationArt : []
      this.skyCultureArtStates = {}
      this.skyCultureCtl().closeSkyCultureArtPreview()
      this.skyCultureCtl().prepareSkyCultureArtResources(this.skyCultureViewStore.artItems, requestId)
      this.skyCultureSettingsStore.skyCultureHasTerritoryArchive = r.hasTerritoryArchive === true
      this.skyCultureSettingsStore.skyCultureTerritorySegmentCount = r.territorySegmentCount !== undefined ? r.territorySegmentCount : 0
      this.skyCultureSettingsStore.skyCultureTerritoryArchive = r.territoryArchive !== undefined ? r.territoryArchive : []
      if (r.territorySimulationYear !== undefined) {
        this.skyCultureSettingsStore.skyCultureSimulationYear = r.territorySimulationYear
        if (this.skyCultureSettingsStore.skyCultureTimeFollowSimulation) this.skyCultureSettingsStore.setSkyCultureTimeYear(this.skyCultureSettingsStore.skyCultureSimulationYear)
        if (!this.skyCultureSettingsStore.skyCultureTerritoryMapExpanded) this.skyCultureSettingsStore.setSkyCultureTerritoryMapYear(r.territorySimulationYear)
      }
      this.skyCultureViewStore.detailsReady = true
      this.skyCultureViewStore.pendingId = ''
      this.skyCultureViewStore.detailsLoading = false
      this.skyCultureSettingsStore.loadSkyCultureConstellationSelectionFlags()
      this.skyCultureSettingsStore.loadSkyCultureVisualSettings()
    }, () => {
      if (requestId !== this.skyCultureDetailsRequestId) return
      this.skyCultureViewStore.pendingId = ''
      this.skyCultureViewStore.detailsLoading = false
      this.skyCultureViewStore.detailError = '未能读取该文化的资料。'
      this.skyCultureCtl().clearSkyCultureAnchor()
    })
  }

  // 登记宿主控制器：可用配色目标（读 layerStore 图层开关 + hasZodiac/hasLunarSystem）。
  private skyCultureColorOptions(): ConfigurationOption[] {
    const options: ConfigurationOption[] = []
    if (this.layerStore.constellationLines) options.push({ id: 'constellationLines', label: '星座连线' })
    if (this.layerStore.constellationLabels) options.push({ id: 'constellationLabels', label: '星座标签' })
    if (this.layerStore.constellationBoundaries) options.push({ id: 'constellationBoundaries', label: '星座边界' })
    if (this.layerStore.constellationHulls) options.push({ id: 'constellationHulls', label: '星座区域边界' })
    if (this.layerStore.asterismLines) options.push({ id: 'asterismLines', label: '星群连线' })
    if (this.layerStore.asterismLabels) options.push({ id: 'asterismLabels', label: '星群标签' })
    if (this.layerStore.rayHelpers) options.push({ id: 'rayHelpers', label: '辅助射线' })
    if (this.layerStore.zodiac && this.skyCultureSettingsStore.skyCultureHasZodiac) options.push({ id: 'zodiac', label: '文化黄道' })
    if (this.layerStore.lunarSystem && this.skyCultureSettingsStore.skyCultureHasLunarSystem) options.push({ id: 'lunarSystem', label: '月宿系统' })
    return options
  }

  private skyCultureActiveColorTarget(): string {
    const options = this.skyCultureColorOptions()
    for (const option of options) {
      if (option.id === this.skyCultureSettingsStore.skyCultureColorTarget) return option.id
    }
    return options.length > 0 ? options[0].id : 'constellationLines'
  }

  private stellariumFilesDir(): string {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    return context.getApplicationContext().filesDir
  }

  private drawSkyCultureTerritoryMap(): void {
    const width = this.skyCultureMapRenderWidth
    const height = this.skyCultureMapRenderHeight
    if (width <= 0 || height <= 0) return
    this.skyCultureMapContext.clearRect(0, 0, width, height)
    this.skyCultureMapContext.lineWidth = 1.2
    this.skyCultureMapContext.strokeStyle = AstroColors.cultureMapStroke
    this.skyCultureMapContext.fillStyle = AstroColors.cultureMapFill
    for (let polygonIndex = 0; polygonIndex < this.skyCultureSettingsStore.skyCultureTerritoryMapPolygons.length; polygonIndex++) {
      const points = this.skyCultureSettingsStore.skyCultureTerritoryMapPolygons[polygonIndex].points
      if (points.length < 3) continue
      let started = false
      let crossesDateLine = false
      let previousLongitude = 0
      this.skyCultureMapContext.beginPath()
      for (let pointIndex = 0; pointIndex < points.length; pointIndex++) {
        const point = points[pointIndex]
        if (point.length < 2) continue
        const longitude = point[0]
        const latitude = point[1]
        const x = (longitude + 180) / 360 * width
        const y = (90 - latitude) / 180 * height
        if (!started || Math.abs(longitude - previousLongitude) > 180) {
          if (started) crossesDateLine = true
          this.skyCultureMapContext.moveTo(x, y)
          started = true
        } else {
          this.skyCultureMapContext.lineTo(x, y)
        }
        previousLongitude = longitude
      }
      if (!started) continue
      this.skyCultureMapContext.closePath()
      if (!crossesDateLine) this.skyCultureMapContext.fill()
      this.skyCultureMapContext.stroke()
    }
  }

// ----- 天文计算 -----

  private resetAngleMeasure(): void {
    this.callInteractive('resetAngleMeasure', '', (r: StellariumBridgeResponse) => {
      if (r.ok === true) {
        this.tools.angleMeasureHasStart = false
        this.tools.angleMeasureHasEnd = false
        this.tools.angleMeasureText = ''
      }
    })
  }

  private measureAngleAt(x: number, y: number): void {
    const payload = Math.round(x).toString() + '|' + Math.round(y).toString() + '|' +
      Math.round(this.skyWidth).toString() + '|' + Math.round(this.skyHeight).toString()
    this.callInteractive('angleMeasurePoint', payload, (r: StellariumBridgeResponse) => {
      if (r.ok !== true) {
        this.flashHint('测量点无效，请重新点击')
        return
      }
      this.tools.angleMeasureHasStart = r.hasStart === true
      this.tools.angleMeasureHasEnd = r.hasEnd === true
      this.tools.angleMeasureText = r.angleText ?? ''
      this.flashHint(this.tools.angleMeasureHasEnd ? '角距离：' + this.tools.angleMeasureText : '已记录第一个位置，请点击第二个位置')
    })
  }

  private jdToDateStr(jd: string): string {
    if (jd.indexOf('T') >= 0) {
      const match = jd.match(/^(?:\d{4}-)?(\d{2})-(\d{2})T(\d{2}):(\d{2})/)
      if (match !== null) return parseInt(match[1]).toString() + '/' + parseInt(match[2]).toString() + ' ' + match[3] + ':' + match[4]
    }
    const numJd = parseFloat(jd);
    if (numJd <= 0) return '--'
    const date = new Date((numJd - 2440587.5) * 86400000)
    return (date.getMonth() + 1).toString() + '/' + date.getDate().toString()
      + ' ' + date.getHours().toString().padStart(2, '0') + ':' + date.getMinutes().toString().padStart(2, '0')
  }

  // 大气参数回包写入 AtmosphereStore（已于 并回 store.applyAtmosphereResponse）；
  // TimeStore.loadTimeExtras 与 AstroCalcController 经 hooks 路由到 store。

  // ---- 天文计算辅助：高度曲线 ----

  private planetTimeSeriesValueLabel(value: number | undefined, metric: string): string {
    return (value ?? 0).toFixed(metric === 'angularSize' ? 0 : 1) + planetMetricUnit(metric)
  }

  private celestialPositionSubtitle(position: CelestialPosition): string {
    if (position.catalogId.length > 0 && position.catalogId !== celestialTitle(position.name, position.englishName)) return position.catalogId
    return position.type
  }

// ----- 卫星 -----

  private requestSatellitePasses(expectedName: string): void {
    if (this.objectDetailStore.selectedName !== expectedName || this.objectDetailStore.selectedSatellitePassesLoaded) return
    const payload = JSON.stringify({ hours: 48, limit: 5, minElevation: 10, visibleOnly: false })
    this.callInteractive('getSatellitePasses', payload, (r) => {
      if (this.objectDetailStore.selectedName !== expectedName) return
      if (r.ok === true) {
        this.objectDetailStore.selectedSatellitePasses = r.satellitePassList ?? []
      } else {
        this.objectDetailStore.selectedSatellitePasses = []
      }
      this.objectDetailStore.selectedSatellitePassesLoaded = true
    }, () => {
      if (this.objectDetailStore.selectedName === expectedName) {
        this.objectDetailStore.selectedSatellitePasses = []
        this.objectDetailStore.selectedSatellitePassesLoaded = true
      }
    })
  }

  private jumpToSatellitePass(pass: SatellitePass): void {
    const startJD = typeof pass.startJD === 'number' && Number.isFinite(pass.startJD) ? pass.startJD : 0
    const peakJD = typeof pass.peakJD === 'number' && Number.isFinite(pass.peakJD) ? pass.peakJD : 0
    const endJD = typeof pass.endJD === 'number' && Number.isFinite(pass.endJD) ? pass.endJD : 0
    let targetJD = 0
    if (startJD > 0 && peakJD > startJD) {
      // Land ~25% into the rising pass arc so the satellite is cleanly above horizon and climbing
      targetJD = startJD + (peakJD - startJD) * 0.25
    } else if (peakJD > 0) {
      targetJD = peakJD
    } else if (startJD > 0) {
      targetJD = startJD
    }
    if (targetJD <= 0) return
    if (!this.satelliteStore.satOrbitLines) {
      this.satelliteCtl().setSatelliteFlag('orbitLines', true)
    }
    const nowMs = Date.now()
    const startMs = startJD > 0 ? (startJD - 2440587.5) * 86400000 : undefined
    const peakMs = (peakJD > 0 ? peakJD : targetJD - 0) > 0 ? ((peakJD > 0 ? peakJD : targetJD) - 2440587.5) * 86400000 : NaN
    const endMs = endJD > 0 ? (endJD - 2440587.5) * 86400000 : undefined
    if (this.isSatellitePassInLiveWindow(nowMs, peakMs, startMs, endMs)) {
      this.dismissLandingBanner()
      if (this.landingBannerHasTimeShift) {
        this.landingBannerHasTimeShift = false
        this.callInteractive('triggerAction', 'actionReturn_To_Current_Time', () => {
          this.timeCtl().resetRateToRealTime()
          this.refreshDockClock()
          this.moveToSelectedObject()
        })
      } else {
        this.moveToSelectedObject()
      }
      if (this.flashHint !== undefined) {
        this.flashHint(this.satelliteLiveRisingHint(nowMs, startMs, peakMs))
      }
      return
    }
    this.callNativeWhenReady('setJD', targetJD.toString(), () => {
      this.refreshDockClock()
      this.moveToSelectedObject()
    })
  }

  private jumpToCometBestTail(): void {
    const targetJD = this.objectDetailStore.selectedCometTailBestJD
    if (!Number.isFinite(targetJD) || targetJD <= 0) return
    const targetFov = this.objectDetailStore.selectedCometTailBestFov > 0 ? this.objectDetailStore.selectedCometTailBestFov : 24
    this.callNativeWhenReady('setJD', targetJD.toString(), () => {
      this.callNativeWhenReady('setFOV', targetFov.toFixed(1), () => {
        this.refreshDockClock()
        this.moveToSelectedObject()
      })
    })
  }

  @Builder
  private reentryGlobeModalBuilder() {
    ReentryPetalGlobeModal({
      simulation: this.reentryActiveSim,
      language: this.i18nLang,
      earthMapUri: this.stellariumFilesDir().length > 0 ? ('file://' + this.stellariumFilesDir() + '/stellarium/textures/earth_cmap.png') : '',
      onlineMapAllowed: this.privacyNativeStartupAllowed && this.applicationInForeground && this.cachedPrivacyConsent,
      onPreviewInSky: (useBestVantage: boolean) => {
        if (this.reentryActiveSim !== undefined) {
          this.startReentrySkyReplay(this.reentryActiveSim, useBestVantage)
        }
      },
      onClose: () => { this.reentryGlobeOpen = false }
    })
  }

  private startReentryPollTimer(): void {
    if (this.reentryPollTimer !== 0) {
      clearInterval(this.reentryPollTimer)
      this.reentryPollTimer = 0
    }
    this.reentryPollTimer = setInterval(() => {
      if (this.reentryPreviewState === undefined || !this.reentryPreviewState.active) {
        if (this.reentryPollTimer !== 0) {
          clearInterval(this.reentryPollTimer)
          this.reentryPollTimer = 0
        }
        return
      }
      this.commandPort().requestInteractive('setReentryPreview', JSON.stringify({ action: 'status' }), (resp: StellariumBridgeResponse) => {
        const st = resp as Object as ReentryPreviewState
        if (st && st.active) {
          this.reentryPreviewState = st
        }
      })
    }, 260) as number
  }

  private startReentrySkyReplay(sim: ReentrySimulationData, useBestVantage: boolean): void {
    const isZh = this.i18nLang.toLowerCase().startsWith('zh')
    this.reentryActiveSim = sim
    this.closePanel()
    this.dismissObjectInspector()

    let obsLat = sim.observer.latDeg
    let obsLon = sim.observer.lonDeg
    let obsAlt = sim.observer.altM
    if (useBestVantage) {
      if (!this.reentrySavedLocValid && Number.isFinite(this.observerLatLive) && Number.isFinite(this.observerLonLive)) {
        this.reentrySavedLocValid = true
        this.reentrySavedLocName = this.locationPickerStore.locationPickerName || (isZh ? '原观测点' : 'Original Location')
        this.reentrySavedLocLat = this.observerLatLive
        this.reentrySavedLocLon = this.observerLonLive
        this.reentrySavedLocAlt = 0
      }
      obsLat = sim.landingSite.bestVantageLatDeg
      obsLon = sim.landingSite.bestVantageLonDeg
      obsAlt = sim.landingSite.altM
      this.reentryVantageLabel = isZh ? sim.landingSite.bestVantageNameZh : sim.landingSite.bestVantageNameEn
      this.locationCtl().setLocation(this.reentryVantageLabel, obsLat, obsLon, obsAlt, 'Earth', false)
    } else {
      this.reentryVantageLabel = isZh ? '当前观测地' : 'My Location'
    }

    const req: ReentrySimulationRequest = {
      spacecraftId: sim.spacecraft.id,
      landingSiteId: sim.landingSite.id,
      landingTimeUtc: sim.landingTimeUtc,
      ascendingPass: sim.ascendingPass,
      timeOffsetMin: 0,
      observerLatDeg: obsLat,
      observerLonDeg: obsLon,
      observerAltM: obsAlt,
      titleZh: sim.titleZh,
      titleEn: sim.titleEn,
      includeFullTrack: true,
      activatePreview: true,
      autoPlay: true,
      speed: 8,
      followCapsule: true
    }

    this.commandPort().requestLongRunning('simulateSpacecraftReentry', JSON.stringify(req), (resp: StellariumBridgeResponse) => {
      const liveSim = resp as Object as ReentrySimulationData
      const activeSim = (liveSim && liveSim.ok) ? liveSim : sim
      this.reentryActiveSim = activeSim
      const targetJd = activeSim.landingJd + activeSim.summary.peakPlasmaSec / 86400.0
      const compassAz = activeSim.summary.visibleFromObserver
        ? activeSim.summary.maxAltAzDeg
        : activeSim.summary.peakPlasmaAzDeg
      // Stellarium moveToAltAz expects internal azimuth (0=South, 90=East, 180=North, 270=West)
      const stelAz = ((180.0 - compassAz) % 360.0 + 360.0) % 360.0
      const targetAlt = Math.max(18, Math.min(58, activeSim.summary.visibleFromObserver
        ? activeSim.summary.maxAltDeg
        : Math.max(22, activeSim.summary.peakPlasmaAltDeg)))

      this.reentryPreviewState = {
        active: true,
        playing: true,
        followCapsule: true,
        timeSec: activeSim.summary.peakPlasmaSec - 45,
        speed: 8,
        loopStartSec: Math.max(-1050, activeSim.summary.peakPlasmaSec - 220),
        loopEndSec: Math.min(0, activeSim.summary.peakPlasmaSec + 220),
        simulationId: activeSim.simulationId,
        titleZh: activeSim.titleZh,
        titleEn: activeSim.titleEn,
        phase: 'plasma',
        altKm: activeSim.summary.peakPlasmaAltKm,
        speedKmS: 6.2
      }
      this.startReentryPollTimer()

      this.callNativeFire('setTracking', 'false')
      this.callInteractive('setJD', targetJd.toString(), () => {
        this.refreshDockClock()
        this.syncSimulatedDateLabel(targetJd)
        this.callNativeFire('setFOV', '68.0')
        setTimeout(() => {
          if (!this.gyroStore.gyroscopeEnabled) {
            this.callNativeFire('moveToAltAz', `${stelAz.toFixed(1)}|${targetAlt.toFixed(1)}|0.7`)
          }
          this.refreshState()
        }, 220)
      })
    }, () => {}, undefined, 160)
  }

  private updateReentryPlayback(timeSec: number, playing: boolean, speed: number, followCapsule?: boolean): void {
    const payload: Record<string, Object> = {
      'action': 'playback',
      'playing': playing
    }
    if (timeSec <= 0.5) payload['timeSec'] = timeSec
    if (speed > 0) payload['speed'] = speed
    if (followCapsule !== undefined) payload['followCapsule'] = followCapsule
    this.commandPort().requestInteractive('setReentryPreview', JSON.stringify(payload), (resp: StellariumBridgeResponse) => {
      const st = resp as Object as ReentryPreviewState
      if (st && st.active) {
        this.reentryPreviewState = st
      }
    })
  }

  private exitReentrySkyReplay(): void {
    if (this.reentryPollTimer !== 0) {
      clearInterval(this.reentryPollTimer)
      this.reentryPollTimer = 0
    }
    this.reentryPreviewState = undefined
    this.reentryVantageLabel = ''
    this.commandPort().fire('setReentryPreview', JSON.stringify({ action: 'clear' }))
    if (this.reentrySavedLocValid) {
      const name = this.reentrySavedLocName
      const lat = this.reentrySavedLocLat
      const lon = this.reentrySavedLocLon
      const alt = this.reentrySavedLocAlt
      this.reentrySavedLocValid = false
      this.locationCtl().setLocation(name, lat, lon, alt, 'Earth', false)
    }
  }

  private openReentryFromSelectedObject(): void {
    const scId = this.objectDetailStore.selectedReentrySpacecraftId
    if (!scId || scId.length === 0) return
    const siteId = this.objectDetailStore.selectedReentryLandingSiteId || 'dongfeng'
    const retUtc = this.objectDetailStore.selectedUpcomingReturnUtc || '2026-12-10T13:30:00Z'
    const req: ReentrySimulationRequest = {
      spacecraftId: scId,
      landingSiteId: siteId,
      landingTimeUtc: retUtc,
      ascendingPass: scId === 'shenzhou' || scId === 'soyuz',
      includeFullTrack: true
    }
    this.commandPort().requestLongRunning('simulateSpacecraftReentry', JSON.stringify(req), (resp: StellariumBridgeResponse) => {
      const sim = resp as Object as ReentrySimulationData
      if (sim && sim.ok) {
        this.reentryActiveSim = sim
        this.reentryGlobeOpen = true
      }
    }, () => {}, undefined, 160)
  }

// ----- 时间 -----

  // 4 个 @State 与几何方法经 ViewCoordinateHostHooks 注入）。宿主保留 5 个 A-保留几何方法
  //（viewCoordinateOverlayWidth / Left / Top + clampedViewCoordinateOffsetX / Y，G 类逐帧读数，
  //）与命中区。

  private stopDockClockTimer(): void {
    if (this.dockClockTimer !== 0) {
      clearInterval(this.dockClockTimer)
      this.dockClockTimer = 0
    }
  }

  /** Dock 常驻时钟：1s 轮询 getSimulationTime，只写 dockClockText 一个 @State。 */
  private syncDockClockTimer(): void {
    this.stopDockClockTimer()
    if (this.timeWheelController !== undefined) { this.timeWheelController.stop() }
    if (!this.applicationInForeground) { return }
    this.refreshDockClock()
    this.dockClockTimer = setInterval(() => {
      this.refreshDockClock()
    }, 1000)
  }

  private refreshDockClock(): void {
    // 引擎未就绪时 command() 会同步等待 Qt 线程（启动期还在加载插件），
    // 反复轮询会把 UI 线程占满并触发 appfreeze。就绪由 StartupBridge 事件置位。
    if (!this.engineReady) { return }
    this.callInteractive('getSimulationTime', '', (r: StellariumBridgeResponse) => {
      if (r.ok !== true || r.jd === undefined) { return }
      const jd: number = r.jd as number
      this.lastSimulationJd = jd
      this.syncSimulatedDateLabel(jd)
      // 固定走本地 jd 格式化：jdToLocalTimeText 返回定长 'YYYY-MM-DD HH:mm:ss'，截取后 5 位为 HH:mm
      const text: string = jdToLocalTimeText(jd + this.utcOffsetHours / 24.0).substring(11, 16)
      if (text !== this.dockClockText) {
        this.dockClockText = text
      }
    })
    // The FOV chip above the dock reads the same @State the zoom paths write, but
    // a programmatic view change (restoring the saved view, safe-area recentring)
    // never goes through changeFovBySlider/zoomStep, so the chip could sit on a
    // stale value. Refresh it on the same 1 s tick as the clock and only write on
    // change, so an unchanged FOV costs no re-render.
    this.callInteractive('getFieldOfView', '', (f: StellariumBridgeResponse) => {
      if (f.ok !== true || f.fov === undefined) { return }
      const fovText: string = (f.fov as number).toFixed(1) + '°'
      if (fovText !== this.currentFovText) { this.currentFovText = fovText }
    })
  }

// ----- 望远镜 / 目镜 -----

  private shouldRefreshTelescopePosition(): boolean {
    return this.telescopeStore.lx200LivePositionEnabled && this.applicationInForeground && this.panelVisible &&
      this.activePanel === 'telescope' && !this.telescopeStore.lx200EditingNew
  }

  // Catalogs may contain many thousands of entries. Request small pages so the
  // first page is usable immediately and append more only when the user scrolls.

  private stopTracking(): void {
    this.setTrackingState(false)
  }

  // ---- 选中天体的独立浮动详情窗口 ----
  // 默认收起（仅一行概要），点头部展开为可滚动的富详情卡（约半屏）。
  // 它独立于右侧菜单面板（activePanel），选中天体时不再强制切换菜单，
  // 因此不会打扰用户正在进行的操作。
  private setTrackingState(enabled: boolean): void {
    if (enabled && !this.objectDetailStore.hasSelectedObject()) {
      this.flashHint(I18n.t('tracking_requires_selection'))
      return
    }
    if (this.gyroStore.gyroscopeEnabled) {
      this.gyroCtl().updateGyroTargetGuide(true)
      this.flashHint(I18n.t('tracking_unavailable_gyro'))
      return
    }
    const requestSerial = ++this.trackingRequestSerial
    this.trackingRequestPending = true
    this.trackingText = enabled ? 'On' : 'Off'
    if (enabled) {
      // Native tracking owns the camera centre, so it supersedes the optional
      // fixed-screen-position mode. The native response is authoritative and
      // refreshState() will confirm the final toggle state.
      this.viewSettingsStore.viewLock = false
    }
    this.callInteractive('setTracking', enabled ? '1' : '0', (result: StellariumBridgeResponse) => {
      if (requestSerial !== this.trackingRequestSerial) { return }
      this.trackingRequestPending = false
      if (result.tracking !== undefined) {
        this.trackingText = result.tracking === true ? 'On' : 'Off'
      }
      if (result.viewLock !== undefined) {
        this.viewSettingsStore.viewLock = result.viewLock === true
      }
      this.trackingStateIgnoreUntilMs = Date.now() + 450
      this.flashHint(this.trackingText === 'On' ? I18n.t('tracking_enabled') : I18n.t('tracking_disabled'))
    }, () => {
      if (requestSerial !== this.trackingRequestSerial) { return }
      this.trackingRequestPending = false
      this.trackingText = enabled ? 'Off' : 'On'
      this.flashHint('跟踪状态更新失败，请重试')
    })
  }

// ----- 图层 / 显示 -----

  private dismissSkyCultureSuggest(): void {
    if (this.skyCultureSuggestTimer !== 0) {
      clearTimeout(this.skyCultureSuggestTimer)
      this.skyCultureSuggestTimer = 0
    }
    this.skyCultureSuggestId = ''
    this.skyCultureSuggestName = ''
    this.skyCultureSuggestReason = ''
  }

  private scheduleSpacetimeCultureSuggest(trigger: string, explicitYear?: number): void {
    if (!this.skyCultureSettingsStore.skyCultureSmartRecommend) return
    if (this.sessionToolStore.observerPlanet !== 'Earth') return
    const year = explicitYear !== undefined ? Math.round(explicitYear) : Math.round(this.skyCultureSettingsStore.skyCultureSimulationYear)
    // 时间场景仅在手动大幅跨越历史年代（≥80年且非快进播放态）时推荐，避免打扰日常调时。
    if (trigger === 'time') {
      if (Math.abs(year - this.lastSuggestedEraYear) < 80) return
      if (Number.isFinite(this.timeStore.lastSyncedTimeRate) && Math.abs(this.timeStore.lastSyncedTimeRate) > 10) return
    }
    this.lastSuggestedEraYear = year
    const recs = recommendSkyCultures({
      latitude: this.locationPickerStore.locationPickerLatitude,
      longitude: this.locationPickerStore.locationPickerLongitude,
      simulationYear: year,
      earthObserver: true,
      currentCultureId: this.skyCultureViewStore.currentSkyCultureId,
      items: this.skyCultureViewStore.skyCultureList
    })
    if (recs.length === 0) return
    const top = recs[0]
    if (top.id === this.skyCultureViewStore.currentSkyCultureId) return
    // 位置切换只推荐强地域匹配；年代跳跃只推荐强年代匹配。
    if (trigger === 'location' && !top.isLocalMatch) return
    if (trigger === 'time' && !top.isEraMatch) return
    let displayName = this.skyCultureSettingsStore.skyCultureDisplayName(top.id, top.id)
    for (const item of this.skyCultureViewStore.skyCultureList) {
      if (item.id === top.id) {
        displayName = this.skyCultureSettingsStore.skyCultureDisplayName(item.id, item.name)
        break
      }
    }
    this.dismissSkyCultureSuggest()
    this.skyCultureSuggestId = top.id
    this.skyCultureSuggestName = displayName
    this.skyCultureSuggestReason = top.reasonZh
    this.skyCultureSuggestTimer = setTimeout(() => {
      this.dismissSkyCultureSuggest()
    }, 4800) as number
  }

  private jumpToSkyCultureYear(year: number): void {
    const jd = yearToJulianDay(year)
    this.callNativeFire('setTimeToJD', jd.toFixed(4))
    this.skyCultureSettingsStore.skyCultureSimulationYear = year
    this.lastSuggestedEraYear = year
    const label = year < 0 ? ('公元前 ' + Math.abs(year) + ' 年') : ('公元 ' + year + ' 年')
    this.flashHint('已跳转至' + label + '星空')
    setTimeout(() => { this.refreshState(); this.skyCultureCtl().refreshSkyCultureSimulationYear(true) }, 380)
  }

  private changeFovBySlider(val: number): void {
    this.callInteractive('setFOV', Math.round(val).toString(), (r: StellariumBridgeResponse) => {
      hilog.info(0x0000, 'StellariumArkUI', 'changeFovBySlider %{public}d ok=%{public}s', Math.round(val), r.ok === true ? '1' : '0')
    })
  }

  private syncSimulatedDateLabel(jd: number): void {
    if (!Number.isFinite(jd) || jd <= 0) return
    const simDate = jdToLocalTimeText(jd + this.utcOffsetHours / 24.0).substring(0, 10)
    const nowJd = Date.now() / 86400000.0 + 2440587.5
    const todayDate = jdToLocalTimeText(nowJd + this.utcOffsetHours / 24.0).substring(0, 10)
    const nextLabel = simDate === todayDate ? '' : simDate
    if (AppStorage.get<string>('stellariumSimDateLabel') !== nextLabel) {
      AppStorage.setOrCreate('stellariumSimDateLabel', nextLabel)
    }
  }

  private wheel(): TimeWheelController {
    if (this.timeWheelController === undefined) {
      this.timeWheelController = new TimeWheelController(
        this.timeWheelStore,
        (jd: number) => {
          this.callNativeFire('setTimeToJD', jd.toFixed(8))
          this.lastSimulationJd = jd
          this.syncSimulatedDateLabel(jd)
          // 转动时间轴时紧随 setTimeToJD 立刻拉一次选中天体数据，保证坐标/星等/大气/升落/轨道参数即时刷新。
          if (this.infoWindowStore.infoWinVisible && this.objectDetailStore.selectedStatus === 'Selected') {
            this.refreshSelectedObject()
          }
        },
        () => { this.timeCtl().stopTimeWheelSpeed() },
        () => { return this.utcOffsetHours },
        (index: number) => {
          // 拨动时间转轴仅保留细腻触感反馈，不再触发音效/背景提示音。
          if (this.timeWheelHapticEnabled) void this.haptics().rulerTick(index)
        }
      )
    }
    return this.timeWheelController
  }

  private prepareTimePanel(): void {
    // 引擎尚未就绪时退回设备当前时刻，至少不显示硬编码旧日期。
    const jd = this.lastSimulationJd > 0
      ? this.lastSimulationJd
      : (Date.now() / 86400000.0 + 2440587.5)
    this.wheel().seedFromSimulation(jd)
    this.timeStore.syncManualTimeFromJd(jd, this.utcOffsetHours)
  }

  private zoomStep(factor: number): void {
    hilog.info(0x0000, 'StellariumArkUI', 'zoomStep factor=%{public}s', factor.toString())
    // Discrete zoom is a direct view command. Do not route it through the
    // result-polling cache, which can make a tap appear to do nothing.
    this.callNativeFire('zoomStep', factor.toString())
    this.skyTextureStatusCtl().start()
    setTimeout(() => {
      this.refreshState()
      this.callInteractive('getFieldOfView', '', (r: StellariumBridgeResponse) => {
        if (r.ok === true && r.fov !== undefined) {
          const fovDeg = r.fov as number
          // 只更新常驻的 FOV 读数（dock 上方的胶囊），不再弹 "视场 xx°" 提示：
          // 胶囊一直可见，提示属于重复反馈，且会盖住星图中央。
          this.currentFovText = fovDeg.toFixed(1) + '°'
          this.fovSliderValue = fovDeg
        }
      })
    }, 450)
  }

// ----- 导入导出 / 配置 -----

  // 的「设置面板选项 / 配置行为」控制器已于 解散：18 法按字段归属并回

  // 设置选项分组判定（原 SettingsController.settingsChoiceSelected，跨 4 个 store 的谓词，由宿主持有；零副作用）。
  private settingsChoiceSelected(group: string, value: string): boolean {
    if (group === 'information') return this.infoWindowStore.informationMode === value
    if (group === 'date') return this.timeSettingsStore.configDateFormat === value
    if (group === 'time') return this.timeSettingsStore.configTimeFormat === value
    if (group === 'startup') return this.timeSettingsStore.startupTimeMode === value
    return false
  }

  // 设置选项分派（原 SettingsController.selectSettingsChoice）：跨域分派由宿主持有，调各 store 新方法 / timeCtl()。
  private selectSettingsChoice(group: string, value: string): void {
    if (this.settingsChoiceSelected(group, value)) return
    if (group === 'information') this.infoWindowStore.setInformationMode(value)
    else if (group === 'date') this.timeCtl().saveTimePreference('setDateFormat', value, 'time_settings_applied')
    else if (group === 'time') this.timeCtl().setConfigurationTimeFormat(value)
    else if (group === 'startup') this.timeCtl().setStartupTimeSetting('startupMode', value)
  }

  //（picker/fileIo 经 MediaPort.importLandscapeDocument；名称清洗收在 HostMediaPort 适配器）。

  private async saveFileAs(path: string, fileName: string, suffixLabel: string): Promise<void> {
    if (path.length === 0 || !this.hostMediaPort.fileExists(path)) {
      this.flashHint('没有可导出的文件')
      return
    }
    this.hostMediaPort.saveFileAs(path, fileName, suffixLabel, (result: MediaSaveResult) => {
      if (result === MediaSaveResult.Saved) {
        this.flashHint('文件已导出')
      } else if (result === MediaSaveResult.Failed) {
        this.flashHint('导出失败')
      }
    })
  }

  private setLanguage(lang: string): void {
    // Map to I18n code (handle codes like pt_BR, zh_HK that C++ may not support)
    const i18nCode = I18n.fromStellariumCode(lang)
    // 幂等短路：避免 CLI 回执或重复点击触发二次整页重建与 C++ 重复翻译
    if (this.languageStore.selectedLanguage === lang && this.i18nLang === i18nCode) {
      return
    }
    // 同步 I18n 模块（触发 AppStorage 变更 → UI 重渲染）
    I18n.setLanguage(i18nCode)
    // The panel contains many static text nodes. Updating this local storage
    // link and the panel identity makes the open panel rebuild immediately,
    // rather than waiting for it to be closed and opened again.
    this.i18nLang = i18nCode
    this.languageStore.selectedLanguage = lang
    const languageSerial = ++this.languageStore.languageRefreshSerial
    this.languageStore.languageRevision++
    this.panelContentKey++
    // 立即提示，不等 C++ 确认（避免阻塞触摸和星图交互）
    this.flashHint(I18n.t('msg_lang_switched_done') + ': ' + (LANGUAGE_DISPLAY[lang] ?? LANGUAGE_DISPLAY[i18nCode] ?? lang))
    // 将设置持久化与日历文本重译移出点击主帧，降低单帧 ArkUI 峰值耗时
    setTimeout(() => {
      if (this.languageStore.languageRefreshSerial !== languageSerial) return
      this.calendarController?.setLanguage(I18n.getLanguage())
      try {
        const settings = AppStorage.get<string>('stellariumSettings')
        const s: Record<string, Object> = settings ? JSON.parse(settings) as Record<string, Object> : {} as Record<string, Object>
        s.selectedLanguage = lang
        AppStorage.setOrCreate('stellariumSettings', JSON.stringify(s))
      } catch (e) { }
    }, 16)
    // 防抖异步同步 C++ 侧语言，避免快速连切或同步 N-API 调用阻塞星图渲染。
    if (this.languageSwitchTimer >= 0) {
      clearTimeout(this.languageSwitchTimer)
      this.languageSwitchTimer = -1
    }
    this.languageSwitchTimer = setTimeout(() => {
      this.languageSwitchTimer = -1
      this.callNativeWhenReady('setLanguage', lang, () => {
        if (this.languageStore.languageRefreshSerial !== languageSerial) return
        const selectedCategoryModuleId = this.searchStore.categoryModuleId
        this.catalogStore.objectCatalogCategories = []
        this.searchStore.categoryObjects = []
        this.searchStore.searchSuggestions = []
        // 仅在搜索面板处于打开状态时立即重拉目录，避免在设置页切语言时额外触发重查询
        if (this.activePanel === 'search') {
          this.catalogStore.loadObjectCatalogCategories(languageSerial)
          this.searchStore.loadCategoryObjects(this.searchStore.searchCategory, selectedCategoryModuleId)
          const query = this.searchStore.searchText.trim()
          if (query.length > 0) this.searchCtl().fetchSuggestions(query, languageSerial)
        }
      }, 0, 300, 3)
    }, 80)
  }

// ----- 杂项 -----

  // 所有设备共享同一动作模型。布局只决定面板如何呈现，不改变入口和语义。

  private moreActionStartsSection(item: ShellAction, index: number): boolean {
    if (index === 0) return true
    const actions = moreActions()
    return actions[index - 1].section !== item.section
  }

  // 状态写 SatelliteStore；分组 180ms 过渡动画与 CLI 发布点经 SatelliteHostHooks）。
  // publishSatellitePanelState（`publish*` 保留项）与 requestSatellitePasses（选中管线 ）由宿主持有。
  private catalogHealthText(title: string, health: CatalogHealthEntry): string {
    if (!this.catalogHealthLoaded) return title + '状态检查中'
    if (!this.catalogManifestPresent || health.status === 'unknown') return title + '状态不可用'
    const checkedAt = health.checkedAt ? health.checkedAt.replace('T', ' ').replace('Z', ' UTC') : '未记录'
    if (health.status === 'stale') return title + '已过期，请在下次发布前更新或复核（上次：' + checkedAt + '）'
    if (health.status === 'attention') return title + '部分更新，建议下次发布前完整复核（上次：' + checkedAt + '）'
    return title + '已核验（' + checkedAt + '）'
  }

  // 宿主直属 UI 的取色入口：nightMode 变化时重建一次槽位缓存。
  private hostSlots(): ThemeSlots {
    const night = this.nightModeStore.nightMode
    if (this.hostSlotsNight !== night) {
      this.hostSlotsNight = night
      this.hostSlotsCache = slotsForNightMode(night)
    }
    return this.hostSlotsCache
  }

  private catalogHealthColor(health: CatalogHealthEntry): ResourceColor {
    const c = this.hostSlots()
    if (!this.catalogHealthLoaded || !this.catalogManifestPresent || health.status === 'unknown') return c.sub
    if (health.status === 'stale' || health.status === 'attention') return c.warning
    return c.tertiary
  }

  // 确保插件已加载，未加载时先 loadPlugin 再回调


  // ===== 帮助面板：关于 / 日志 / 配置导入导出 =====
  // exportConfig / importConfig 已于 并回 state/ToolsStore.ets（桥经 CommandPort，剪贴板经 hooks）。

  // ===== 朗读 / 语音播报 =====
  // 说明：当前构建基于 OpenHarmony 基础 SDK（API 24），其 kit 列表不含
  // @kit.CoreSpeechKit（语音合成仅存在于华为 HarmonyOS 的 HMS SDK），因此
  // 无法在此环境做真正的 TTS 音频播报。这里保留 C++ 侧生成的"可读中文描述"
  // （getObjectSpokenText 命令），点按按钮即在面板中显示该文本，验证命令通道，
  // 待切换到含 CoreSpeechKit 的 SDK 后即可接真实语音合成。
  private refreshState(): void {
    this.publishBackConsumable()
    if (this.stateRefreshRequestPending) {
      this.stateRefreshQueued = true
      return
    }
    if (this.stateRefreshTimer >= 0) return
    this.stateRefreshTimer = setTimeout(() => {
      this.stateRefreshTimer = -1
      this.refreshStateNow()
    }, 48) as number
  }

  private refreshStateNow(): void {
    if (this.stateRefreshRequestPending) {
      this.stateRefreshQueued = true
      return
    }
    this.stateRefreshRequestPending = true
    const nightEpoch = this.nightModeStore.nightModeEpoch()
    const stateNonce = (++this.stateRefreshSerial).toString()
    this.callInteractive('getState', stateNonce, (result) => {
    if (result.selectedInfoMode !== undefined) {
      this.applySelectedInfoMode(result.selectedInfoMode)
    }
    this.layerStore.stars = result.actionShow_Stars === true
    this.layerStore.planets = result.actionShow_Planets === true
    this.layerStore.planetOrbits = result.actionShow_Planets_Orbits === true
    this.layerStore.planetHints = result.actionShow_Planets_Hints === true
    if (result.cometAnalyticalTail !== undefined) this.layerStore.cometAnalyticalTail = result.cometAnalyticalTail === true
    if (result.actionShow_Planets_Trails !== undefined) this.layerStore.planetTrails = result.actionShow_Planets_Trails === true
    if (result.actionShow_Planets_EnlargeMoon !== undefined) this.layerStore.enlargeMoon = result.actionShow_Planets_EnlargeMoon === true
    this.layerStore.nebulae = result.actionShow_Nebulas === true
    this.layerStore.milkyWay = result.actionShow_MilkyWay === true
    this.layerStore.ground = result.actionShow_Ground === true
    this.layerStore.mistHorizon = result.actionShow_MistHorizon === true
    if (result.landscapeAutoSelection !== undefined) {
      this.layerStore.landscapeAutoSelection = result.landscapeAutoSelection === true
    }
    this.layerStore.constellationLines = result.actionShow_Constellation_Lines === true
    this.layerStore.constellationLabels = result.actionShow_Constellation_Labels === true
    this.layerStore.constellationBoundaries = result.actionShow_Constellation_Boundaries === true
    this.layerStore.constellationArt = result.actionShow_Constellation_Art === true
    this.layerStore.constellationHulls = result.actionShow_Constellation_Hulls === true
    this.layerStore.atmosphere = result.actionShow_Atmosphere === true
    this.layerStore.cardinalPoints = result.actionShow_Cardinal_Points === true
    this.layerStore.intercardinalPts = result.actionShow_Intercardinal_Points === true
    this.layerStore.secondaryIntercardinalPts = result.actionShow_Secondary_Intercardinal_Points === true
    this.layerStore.tertiaryIntercardinalPts = result.actionShow_Tertiary_Intercardinal_Points === true
    this.layerStore.compassMarks = result.actionShow_Compass_Marks === true
    this.layerStore.gridlinesMaster = result.actionShow_Gridlines === true
    this.layerStore.fovMarker = result.actionShow_FOV_Center_Marker === true
    this.layerStore.fovCircularMarker = result.actionShow_FOV_Circular_Marker === true
    this.layerStore.fovRectangularMarker = result.actionShow_FOV_Rectangular_Marker === true
    if (result.fovCircularMarkerSize !== undefined) this.layerViewStore.fovCircularMarkerSize = result.fovCircularMarkerSize
    if (result.fovRectangularMarkerWidth !== undefined) this.layerViewStore.fovRectangularMarkerWidth = result.fovRectangularMarkerWidth
    if (result.fovRectangularMarkerHeight !== undefined) this.layerViewStore.fovRectangularMarkerHeight = result.fovRectangularMarkerHeight
    if (result.fovRectangularMarkerRotation !== undefined) this.layerViewStore.fovRectangularMarkerRotation = result.fovRectangularMarkerRotation
    this.layerStore.azimuthGrid = result.actionShow_Azimuthal_Grid === true
    this.layerStore.equatorialGrid = result.actionShow_Equatorial_Grid === true
    this.layerStore.equatorialJ2000Grid = result.actionShow_Equatorial_J2000_Grid === true
    this.layerStore.eclipticGrid = result.actionShow_Ecliptic_Grid === true
    this.layerStore.meridianLine = result.actionShow_Meridian_Line === true
    this.layerStore.horizonLine = result.actionShow_Horizon_Line === true
    this.planetLabels = result.actionShow_Planets_Labels === true
    this.layerStore.starLabels = result.actionShow_Stars_Labels === true
    this.layerStore.dsoLabels = result.dsoLabels === true
    this.layerStore.dsoTextures = result.actionShow_DSO_Textures === true
    this.layerStore.enlargePlanets = result.actionShow_Planets_EnlargePlanets === true
    this.layerStore.enlargeSun = result.actionShow_Planets_EnlargeSun === true
    this.layerStore.minorBodyMarkers = result.actionShow_Planets_ShowMinorBodyMarkers === true
    this.layerStore.planetNomenclature = result.actionShow_Planets_Nomenclature === true
    this.layerStore.fogEffect = result.actionShow_Fog === true
    if (result.actionShow_Ecliptic_Line !== undefined) this.layerStore.eclipticLine = result.actionShow_Ecliptic_Line === true
    if (result.actionShow_Equator_Line !== undefined) this.layerStore.equatorLine = result.actionShow_Equator_Line === true
    if (result.actionShow_Galactic_Grid !== undefined) this.layerStore.galacticGrid = result.actionShow_Galactic_Grid === true
    if (result.actionShow_Galactic_Equator_Line !== undefined) this.layerStore.galacticEquator = result.actionShow_Galactic_Equator_Line === true
    if (result.actionShow_Supergalactic_Equator_Line !== undefined) this.layerStore.supergalacticEq = result.actionShow_Supergalactic_Equator_Line === true
    if (result.actionShow_Equator_J2000_Line !== undefined) this.layerStore.equJ2000Line = result.actionShow_Equator_J2000_Line === true
    if (result.actionShow_Ecliptic_J2000_Line !== undefined) this.layerStore.eclJ2000Line = result.actionShow_Ecliptic_J2000_Line === true
    if (result.actionShow_Celestial_Poles !== undefined) this.layerStore.celestialPoles = result.actionShow_Celestial_Poles === true
    if (result.actionShow_Ecliptic_Poles !== undefined) this.layerStore.eclipticPoles = result.actionShow_Ecliptic_Poles === true
    if (result.actionShow_Galactic_Poles !== undefined) this.layerStore.galacticPoles = result.actionShow_Galactic_Poles === true
    if (result.actionShow_Equinox_Points !== undefined) this.layerStore.equinoxPoints = result.actionShow_Equinox_Points === true
    if (result.actionShow_Solstice_Points !== undefined) this.layerStore.solsticePoints = result.actionShow_Solstice_Points === true
    if (result.actionShow_Antisolar_Point !== undefined) this.layerStore.antisolarPoint = result.actionShow_Antisolar_Point === true
    if (result.actionShow_Umbra_Circle !== undefined) this.layerStore.umbraCircle = result.actionShow_Umbra_Circle === true
    if (result.actionShow_Penumbra_Circle !== undefined) this.layerStore.penumbraCircle = result.actionShow_Penumbra_Circle === true
    if (result.actionShow_Compass_Marks !== undefined) this.layerStore.compassMarks = result.actionShow_Compass_Marks === true
    if (result.actionShow_FOV_Center_Marker !== undefined) this.layerStore.fovMarker = result.actionShow_FOV_Center_Marker === true
    if (result.actionShow_FOV_Circular_Marker !== undefined) this.layerStore.fovCircularMarker = result.actionShow_FOV_Circular_Marker === true
    if (result.actionShow_FOV_Rectangular_Marker !== undefined) this.layerStore.fovRectangularMarker = result.actionShow_FOV_Rectangular_Marker === true
    if (result.actionShow_Intercardinal_Points !== undefined) this.layerStore.intercardinalPts = result.actionShow_Intercardinal_Points === true
    if (result.actionShow_Secondary_Intercardinal_Points !== undefined) this.layerStore.secondaryIntercardinalPts = result.actionShow_Secondary_Intercardinal_Points === true
    if (result.actionShow_Tertiary_Intercardinal_Points !== undefined) this.layerStore.tertiaryIntercardinalPts = result.actionShow_Tertiary_Intercardinal_Points === true
    if (result.actionShow_Prime_Vertical_Line !== undefined) this.layerStore.primeVerticalLine = result.actionShow_Prime_Vertical_Line === true
    if (result.actionShow_Current_Vertical_Line !== undefined) this.layerStore.currentVerticalLine = result.actionShow_Current_Vertical_Line === true
    if (result.actionShow_Colure_Lines !== undefined) this.layerStore.colureLines = result.actionShow_Colure_Lines === true
    if (result.actionShow_Precession_Circles !== undefined) this.layerStore.precessionCircles = result.actionShow_Precession_Circles === true
    if (result.actionShow_Circumpolar_Circles !== undefined) this.layerStore.circumpolarCircles = result.actionShow_Circumpolar_Circles === true
    if (result.actionShow_Invariable_Plane_Line !== undefined) this.layerStore.invariantPlaneLine = result.actionShow_Invariable_Plane_Line === true
    if (result.actionShow_Solar_Equator_Line !== undefined) this.layerStore.solarEquatorLine = result.actionShow_Solar_Equator_Line === true
    if (result.actionShow_Ecliptic_J2000_Grid !== undefined) this.layerStore.eclipticJ2000Grid = result.actionShow_Ecliptic_J2000_Grid === true
    if (result.actionShow_Supergalactic_Grid !== undefined) this.layerStore.supergalacticGrid = result.actionShow_Supergalactic_Grid === true
    if (result.actionShow_Fixed_Equatorial_Grid !== undefined) this.layerStore.fixedEquatorialGrid = result.actionShow_Fixed_Equatorial_Grid === true
    if (result.actionShow_Fixed_Equator_Line !== undefined) this.layerStore.fixedEquatorLine = result.actionShow_Fixed_Equator_Line === true
    if (result.actionShow_Zenith_Nadir !== undefined) this.layerStore.zenithNadir = result.actionShow_Zenith_Nadir === true
    if (result.actionShow_Celestial_J2000_Poles !== undefined) this.layerStore.celestialJ2000Poles = result.actionShow_Celestial_J2000_Poles === true
    if (result.actionShow_Ecliptic_J2000_Poles !== undefined) this.layerStore.eclipticJ2000Poles = result.actionShow_Ecliptic_J2000_Poles === true
    if (result.actionShow_Equinox_J2000_Points !== undefined) this.layerStore.equinoxJ2000Pts = result.actionShow_Equinox_J2000_Points === true
    if (result.actionShow_Solstice_J2000_Points !== undefined) this.layerStore.solsticeJ2000Pts = result.actionShow_Solstice_J2000_Points === true
    if (result.actionShow_Galactic_Center !== undefined) this.layerStore.galacticCenter = result.actionShow_Galactic_Center === true
    if (result.actionShow_Supergalactic_Poles !== undefined) this.layerStore.supergalacticPoles = result.actionShow_Supergalactic_Poles === true
    if (result.actionShow_Apex_Points !== undefined) this.layerStore.apexPoints = result.actionShow_Apex_Points === true
    if (result.actionShow_Umbra_Center_Point !== undefined) this.layerStore.umbraCenter = result.actionShow_Umbra_Center_Point === true
    if (result.actionShow_Longitude_Line !== undefined) this.layerStore.longitudeLine = result.actionShow_Longitude_Line === true
    if (result.actionShow_Quadrature_Line !== undefined) this.layerStore.quadratureLine = result.actionShow_Quadrature_Line === true
    if (result.actionShow_Ray_Helpers !== undefined) this.layerStore.rayHelpers = result.actionShow_Ray_Helpers === true
    if (result.actionShow_LandscapeIllumination !== undefined) this.layerStore.landscapeIllum = result.actionShow_LandscapeIllumination === true
    if (result.actionShow_LandscapeLabels !== undefined) this.layerStore.landscapeLabels = result.actionShow_LandscapeLabels === true
    if (result.actionShow_Zodiac !== undefined) this.layerStore.zodiac = result.actionShow_Zodiac === true
    if (result.actionShow_LunarSystem !== undefined) this.layerStore.lunarSystem = result.actionShow_LunarSystem === true
    if (result.actionShow_Asterism_Lines !== undefined) this.layerStore.asterismLines = result.actionShow_Asterism_Lines === true
    if (result.actionShow_Asterism_Labels !== undefined) this.layerStore.asterismLabels = result.actionShow_Asterism_Labels === true
    if (result.actionShow_Hips_Surveys !== undefined) this.layerStore.hipsSurveys = result.actionShow_Hips_Surveys === true
    if (result.actionShow_Toast_Survey !== undefined) this.layerStore.toastSurvey = result.actionShow_Toast_Survey === true
    this.layerStore.meteors = result.meteors === true
    if (result.satHints !== undefined) this.satelliteStore.satHints = result.satHints === true
    if (result.bortleScale !== undefined) this.layerViewStore.bortleScale = Math.round(result.bortleScale as number)
    if (result.milkyWayIntensity !== undefined) this.layerViewStore.milkyWayBright = Math.max(0, Math.min(6, Math.round((result.milkyWayIntensity as number) * 3)))
    if (result.luminanceAdaptation !== undefined) this.layerStore.luminanceAdaptation = result.luminanceAdaptation === true
    if (result.realisticStarVisibility !== undefined) this.layerStore.realisticStarVisibility = result.realisticStarVisibility === true
    if (result.absoluteStarScale !== undefined) {
      const scale = result.absoluteStarScale as number
      this.layerViewStore.starBrightnessScale = scale
      this.starBrightnessValue = absoluteScaleToStarBrightness(scale)
    }
    // 现实星等开启时星点亮度固定 1.0×：修正旧配置/旧预设遗留的偏移，回写引擎归位。
    if (this.layerStore.realisticStarVisibility &&
        Math.abs(this.layerViewStore.starBrightnessScale - 1.0) > 0.01) {
      this.layerViewStore.starBrightnessScale = 1.0
      this.starBrightnessValue = 0.5
      this.starBrightnessHudVisible = false
      this.commandPort().requestInteractive('setSkyDisplaySetting', 'starBrightnessReset|1', (): void => {})
    }
    if (result.toneDisplayAdaptationLuminance !== undefined) {
      this.layerViewStore.toneDisplayAdaptationLuminance = Math.round(result.toneDisplayAdaptationLuminance as number)
    }
    if (result.toneMaxDisplayLuminance !== undefined) {
      this.layerViewStore.toneMaxDisplayLuminance = Math.round(result.toneMaxDisplayLuminance as number)
    }
    if (result.toneDisplayGamma !== undefined) {
      this.layerViewStore.toneDisplayGamma = Math.round((result.toneDisplayGamma as number) * 100) / 100
    }
    if (result.toneUseTmGamma !== undefined) {
      this.layerViewStore.toneUseTmGamma = result.toneUseTmGamma === true
    }
    if (result.grsLongitude !== undefined) {
      this.layerViewStore.grsLongitude = ((Math.round(result.grsLongitude as number) % 360) + 360) % 360
    }
    if (result.grsDrift !== undefined) {
      this.layerViewStore.grsDrift = Math.round((result.grsDrift as number) * 10) / 10
    }
    if (result.grsJd !== undefined) {
      this.layerViewStore.grsJd = result.grsJd as number
    }
    if (result.vividAtmosphere !== undefined) this.layerStore.vividAtmosphere = result.vividAtmosphere === true
    if (result.zoomFadeEnvironment !== undefined) this.layerStore.zoomFadeEnvironment = result.zoomFadeEnvironment === true
    if (result.auroraEnabled !== undefined) this.layerStore.auroraEnabled = result.auroraEnabled === true
    if (result.auroraStyle !== undefined) this.layerStore.auroraStyle = Math.max(0, Math.min(3, Math.round(result.auroraStyle as number)))
    if (result.environmentMode !== undefined) this.layerStore.environmentMode = result.environmentMode
    if (result.starTwinkle !== undefined) this.layerStore.starTwinkle = result.starTwinkle === true
    if (result.forcedStarTwinkle !== undefined) this.layerStore.forcedStarTwinkle = result.forcedStarTwinkle === true
    if (result.bigStarHalo !== undefined) this.layerStore.bigStarHalo = result.bigStarHalo === true
    if (result.starSpiky !== undefined) this.layerStore.starSpiky = result.starSpiky === true
    if (result.starMotionTrails !== undefined) this.layerStore.starMotionTrails = result.starMotionTrails === true
    if (result.meteorZhr !== undefined) this.layerViewStore.meteorZhr = Math.round(result.meteorZhr as number)
    if (result.meteorZhrMax !== undefined) this.layerViewStore.meteorZhrMax = Math.max(1000, Math.round(result.meteorZhrMax as number))
    if (result.meteorDrawSuppression !== undefined) this.layerViewStore.meteorDrawSuppression = result.meteorDrawSuppression as string
    if (result.meteorGenSuppression !== undefined) this.layerViewStore.meteorGenSuppression = result.meteorGenSuppression as string
    if (result.zodiacalLight !== undefined) this.layerStore.zodiacalLight = result.zodiacalLight === true
    if (result.zodiacalIntensity !== undefined) this.layerViewStore.zodiacalIntensity = result.zodiacalIntensity as number
    this.viewSettingsStore.autoZoomResets = result.autoZoomResets === true
    if (result.decimalDegreesCoords !== undefined || result.decimalDegreesOther !== undefined) {
      this.viewSettingsStore.syncDecimalDegreesFromState(
        result.decimalDegreesCoords !== undefined ? result.decimalDegreesCoords === true : this.viewSettingsStore.decimalDegreesCoords,
        result.decimalDegreesOther !== undefined ? result.decimalDegreesOther === true : this.viewSettingsStore.decimalDegreesOther)
    }
    // The native Stellarium property is authoritative. The QAction is not
    // guaranteed to update when the time-panel uses the direct bridge command.
    if (result.nightMode !== undefined) {
      this.nightModeStore.syncNightModeFromEngine(result.nightMode === true, nightEpoch)
          } else if (result.actionShow_Night_Mode !== undefined) {
      this.nightModeStore.syncNightModeFromEngine(result.actionShow_Night_Mode === true, nightEpoch)
          }
    this.layerStore.flipHoriz = result.actionHorizontal_Flip === true
    this.layerStore.flipVert = result.actionVertical_Flip === true
    if (result.timeRate !== undefined) {
      this.timeCtl().syncTimeRateState(result.timeRate as number)
    }
    if (result.jd !== undefined) {
      this.lastSimulationJd = result.jd as number
      this.syncSimulatedDateLabel(result.jd as number)
    }
    if (result.timeText !== undefined) {
      this.timeStore.observationTimeText = result.formattedTime ?? this.formatObservationTime(result.timeText)
      // 顺便校准 UTC 偏移（timeText 已含观测地偏移，jd 是纯 UTC；差值即偏移小时数）
      // 供轻量刷新 refreshSimTimeLight 使用，避免每次都跑全量 getState
      if (result.jd !== undefined) {
        const localMs = Date.parse(result.timeText.endsWith('Z') ? result.timeText : result.timeText + 'Z')
        const utcMs = ((result.jd as number) - 2440587.5) * 86400000
        if (!Number.isNaN(localMs)) {
          this.utcOffsetHours = Math.round((localMs - utcMs) / 3600000 * 4) / 4 // 取到一刻钟精度
        }
      }
    }
    // 只有当原生确实返回了观测者经纬度时，才用原生值刷新头部位置字段，
    // 否则保留 setLocation 已应用到头部的值（避免被 planetName 等字段清成“未命名”或空值）。
    if (result.latitude !== undefined && result.longitude !== undefined) {
      const prevLat = this.observerLatitude
      const prevLon = this.observerLonLive
      this.observerLatitude = result.latitude
      this.observerLatLive = result.latitude
      this.observerLonLive = result.longitude
      if (!this.eclipsePreviewActive && this.notificationStore.satellitePassEnabled &&
        (Math.round(prevLat * 20) !== Math.round(result.latitude * 20) ||
          Math.round(prevLon * 20) !== Math.round(result.longitude * 20))) {
        this.notificationCtl().scheduleCloudPushSync(800)
      }
      this.coordinateText = this.locationStore.formatDegrees(result.latitude, 'N', 'S') + ' / ' + this.locationStore.formatDegrees(result.longitude, 'E', 'W')
      if (result.locationName !== undefined && result.locationName.length > 0) {
        const planetName = result.planetName && result.planetName.length > 0 ? result.planetName : 'Earth'
        // 位置名按来源 + 观测星球取值（GPS / 自定义位置 / 名称），与快捷面板标题栏同一规则；
        // 否则引擎回读的「自定义位置」会把自动定位结果冲掉。
        this.locationText = quickLocationLabel(this.locationPickerStore.locationSource,
          this.locationPickerStore.locationDisplayName(result.locationName), planetName,
          this.locationPickerStore.locationSource === 'gps' ? this.locationPickerStore.gpsPlaceDetail : '') +
          // 与「观测星球」下拉使用同一标签：木卫、地球全览点等引擎本地化名称
          // 不能只走 planetZh 的十大天体表，否则位置条目会退回英文。
          ' · ' + this.sessionToolStore.observerPlanetLabel(planetName)
      }
      if (result.altitude !== undefined) {
        this.altitudeText = result.altitude.toFixed(0) + ' m'
      }
      if (result.planetName !== undefined && result.planetName.length > 0) {
        const previousPlanet = this.sessionToolStore.observerPlanet
        this.sessionToolStore.observerPlanet = result.planetName
        if (this.activePanel === 'calendar' && !this.calendarStore.loading &&
          previousPlanet.toLowerCase() !== result.planetName.toLowerCase() &&
          this.calendarStore.observerPlanet.toLowerCase() !== result.planetName.toLowerCase()) {
          this.calendarCtl().reload()
        }
      }
    }
    if (result.fov !== undefined) {
      this.fovText = result.fov.toFixed(1) + '°'
      this.fovSliderValue = result.fov
      this.currentFovText = result.fov.toFixed(1) + '°'
    }
    if (result.tracking !== undefined && !this.trackingRequestPending && Date.now() >= this.trackingStateIgnoreUntilMs) {
      this.trackingText = result.tracking ? 'On' : 'Off'
    }
    if (result.viewLock !== undefined) {
      this.viewSettingsStore.viewLock = result.viewLock === true
    }
      this.stateRefreshRequestPending = false
      if (this.stateRefreshQueued) {
        this.stateRefreshQueued = false
        this.refreshState()
      }
    }, () => {
      this.stateRefreshRequestPending = false
      if (this.stateRefreshQueued) {
        this.stateRefreshQueued = false
        this.refreshState()
      }
    })
  }

  // 写 ViewSettingsStore；trackingText 经 LayerHostHooks.setTrackingText 注入）。


  // setProjection → ViewSettingsStore / setEphemerisEnabled → EphemerisStore / setInformationMode /
  // setInformationField → InfoWindowStore / setNavigationBoolean / setNavigationMaxFov →
  // NavigationSettingsStore / saveAllCoreSettings / restoreCoreDefaults → ToolsStore /
  // setConfigurationDithering / setDistanceUnit → ViewSettingsStore / applyCustomInformationMask →
  // ObjectDetailStore。以上均于 解散 SettingsController 时并回各 store；跨域分派
  // settingsChoiceSelected / selectSettingsChoice 由宿主持有（上方薄分派）。

  private triggerAction(actionId: string): void {
    hilog.info(0x0000, 'StellariumArkUI', 'triggerAction send %{public}s', actionId)
    this.flashHint(I18n.t('msg_command_sent'))
    this.callInteractive('triggerAction', actionId, (r: StellariumBridgeResponse) => {
      hilog.info(0x0000, 'StellariumArkUI', 'triggerAction %{public}s ok=%{public}s err=%{public}s', actionId, r.ok === true ? '1' : '0', r.error ?? '')
      this.refreshState()
      if (actionId.indexOf('actionDisplayInfo_') === 0) {
        this.refreshSelectedObject()
      }
    })
  }

  // setFovMarkerSetting 已于 并回 state/ViewSettingsStore.ets。


  private selectCommandEntry(item: CommandCatalogEntry): void {
    this.commandStore.commandNameInput = item.name
    this.commandStore.commandPayloadInput = item.examplePayload ?? ''
    this.commandStore.commandPendingConfirmation = ''
    this.commandStore.commandResultText = ''
  }

  private executeCommandFromPanel(force: boolean = false): void {
    const commandName = this.commandStore.commandNameInput.trim()
    if (!/^[A-Za-z][A-Za-z0-9_]*$/.test(commandName)) {
      this.commandStore.commandResultText = JSON.stringify({ ok: false, error: '请输入合法命令名' }, null, 2)
      return
    }
    const selected = this.commandStore.commandCatalog.find((item: CommandCatalogEntry) => item.name === commandName)
    if (selected === undefined) {
      this.commandStore.commandResultText = JSON.stringify({ ok: false, error: '命令不在当前版本目录中，请先刷新目录' }, null, 2)
      return
    }
    if (selected.requiresConfirmation && !force) {
      this.commandStore.commandPendingConfirmation = commandName
      this.commandStore.commandResultText = '该命令可能修改文件、插件、录制或外部设备状态，请确认后执行。'
      return
    }
    this.commandStore.commandPendingConfirmation = ''
    this.commandStore.commandBusy = true
    this.callInteractive(commandName, this.commandStore.commandPayloadInput, (r: StellariumBridgeResponse) => {
      this.commandStore.commandBusy = false
      this.commandStore.commandResultText = JSON.stringify(r, null, 2)
      this.refreshState()
    }, (r: StellariumBridgeResponse) => {
      this.commandStore.commandBusy = false
      this.commandStore.commandResultText = JSON.stringify({ ok: false, error: r.error ?? '命令执行超时' }, null, 2)
    })
  }

  // 搜索建议 / 筛选行为（scheduleSuggestions / fetchSuggestions / selectSearchSuggestion /
  //（建议去抖定时器自持；面板滚动复位 / animateTo / CLI 发布点 / searchObject 经 SearchHostHooks 注入）。

  private openConstellationGuide(name: string, moduleId: string = 'ConstellationMgr', displayName: string = ''): void {
    this.flashHint('已开启星座名称和连线，正在定位' + (displayName.length > 0 ? displayName : zhNameOf(name)))
    this.callInteractive('setActionChecked', 'actionShow_Constellation_Boundaries|0', () => {
      this.layerStore.constellationBoundaries = false
      this.callInteractive('setActionChecked', 'actionShow_Constellation_Lines|1', () => {
        this.layerStore.constellationLines = true
        this.callInteractive('setActionChecked', 'actionShow_Constellation_Labels|1', () => {
          this.layerStore.constellationLabels = true
          this.searchObject(name, moduleId)
        })
      })
    })
  }

  private flashHint(text: ResourceStr): void {
    this.clearHint()
    this.actionHint = text
    this.hintTimer = setTimeout(() => {
      this.clearHint()
    }, 1600) as number
  }

  private clearHint(): void {
    if (this.hintTimer !== 0) {
      clearTimeout(this.hintTimer)
      this.hintTimer = 0
    }
    this.actionHint = ''
  }

  private clearStarBrightnessHudTimer(): void {
    if (this.starBrightnessHudTimer !== 0) {
      clearTimeout(this.starBrightnessHudTimer)
      this.starBrightnessHudTimer = 0
    }
  }

  private handleStarBrightnessChange(normalized: number, dragging: boolean): void {
    // 现实星等开启时星点亮度固定 1.0×（双指手势已在 SkyInputController 屏蔽）。
    if (this.layerStore.realisticStarVisibility) return
    const clamped = Math.max(0, Math.min(1, normalized))
    this.starBrightnessValue = clamped
    this.layerViewStore.starBrightnessScale = starBrightnessToAbsoluteScale(clamped)
    this.starBrightnessHudVisible = true
    this.clearStarBrightnessHudTimer()
    if (!dragging) {
      this.starBrightnessHudTimer = setTimeout(() => {
        this.starBrightnessHudTimer = 0
        this.starBrightnessHudVisible = false
      }, 1400) as number
    }
  }

  private syncStarBrightnessFromEngine(): void {
    this.callInteractive('getAbsoluteStarScale', '', (r: StellariumBridgeResponse) => {
      if (r.ok === true && r.scale !== undefined) {
        this.layerViewStore.starBrightnessScale = r.scale
        this.starBrightnessValue = absoluteScaleToStarBrightness(r.scale)
      }
    })
  }

  // 用系统浏览器打开外部链接（星表下载页等）。宿主持有 UI 上下文，面板只回调 URL。
  private openExternalUrl(url: string): void {
    if (url.length === 0) {
      return
    }
    const launch = (): void => {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      }
      context.startAbility(want).then((): void => {
        hilog.info(0x0000, 'StellariumArkUI', 'opened external url %{public}s', url)
      }).catch((): void => {
        this.flashHint(I18n.t('catalog_open_source_failed'))
      })
    }
    checkExternalUrlSafety(url).then((res: UrlSafetyCheckResult): void => {
      if (!res.allowed) {
        this.flashHint(urlThreatMessage(res.threat, I18n.getLanguage().startsWith('zh')))
        return
      }
      launch()
    }).catch((): void => {
      launch()
    })
  }

  // 在线下载大星表前检测移动数据网络（>= 50 MB 且走蜂窝流量时弹出二次确认，避免误耗大额流量）。
  private requestStarCatalogDownload(item: StarCatalogItem): void {
    const start = (): void => {
      this.catalogStore.startCatalogDownload(item.id)
    }
    if (this.catalogStore.catalogBusy || this.catalogStore.hasMissingPrerequisite(item.id)) {
      start()
      return
    }
    if (item.sizeMb < 50) {
      start()
      return
    }
    const zh = I18n.getLanguage().toLowerCase().startsWith('zh')
    connection.getDefaultNet().then((netHandle: connection.NetHandle) => {
      return connection.getNetCapabilities(netHandle)
    }).then((caps: connection.NetCapabilities) => {
      const bearers = caps?.bearerTypes ?? []
      const isCellular = bearers.includes(connection.NetBearType.BEARER_CELLULAR) &&
        !bearers.includes(connection.NetBearType.BEARER_WIFI) &&
        !bearers.includes(connection.NetBearType.BEARER_ETHERNET)
      if (!isCellular) {
        start()
        return
      }
      const sizeText = item.size.length > 0 ? item.size : (item.sizeMb.toString() + ' MB')
      this.getUIContext().showAlertDialog({
        title: zh ? '移动网络下载提醒' : 'Cellular Data Download',
        message: zh
          ? `当前正在使用移动数据，星表 ${item.id} 约 ${sizeText}，建议连接 Wi-Fi 后下载。是否继续？`
          : `You are on cellular data. Catalog ${item.id} is about ${sizeText}. Continue downloading?`,
        primaryButton: {
          value: I18n.t('cancel'),
          action: () => {}
        },
        secondaryButton: {
          value: zh ? '继续下载' : 'Continue',
          action: () => { start() }
        }
      })
    }).catch(() => {
      start()
    })
  }

  // 卸载已下载的用户扩展星表（stars5..stars8）前弹出二次确认。
  private confirmRemoveStarCatalog(item: StarCatalogItem): void {
    const zh = I18n.getLanguage().toLowerCase().startsWith('zh')
    const sizeText = item.size.length > 0 ? item.size : (item.sizeMb.toString() + ' MB')
    this.getUIContext().showAlertDialog({
      title: zh ? '卸载扩展星表' : 'Remove Extra Star Catalog',
      message: zh
        ? `确定卸载 ${item.id}（约 ${sizeText}）并释放存储空间？卸载后可随时重新下载或手动导入。`
        : `Remove ${item.id} (~${sizeText}) to free storage? You can download or import it again anytime.`,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: zh ? '确认卸载' : 'Remove',
        action: () => { this.catalogStore.removeStarCatalog(item.id) }
      }
    })
  }

  // 手动导入星表：选本地 .cat（不看文件名，桥按 MD5 识别目标级），异步拷到用户目录再交桥导入。
  private importCatalogFile(): void {
    if (this.catalogStore.catalogImporting) {
      hilog.warn(0xD002, 'Stellarium', '[star-catalog] picker skipped: an import is already running')
      return
    }
    const run = async (): Promise<void> => {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      const options = new picker.DocumentSelectOptions()
      options.fileSuffixFilters = [I18n.t('catalog_file_filter') + '|.cat']
      options.maxSelectNumber = 1
      let selectedUris: string[] = []
      try {
        selectedUris = await new picker.DocumentViewPicker(context).select(options)
      } catch (error) {
        hilog.info(0xD002, 'Stellarium', '[star-catalog] picker dismissed: %{public}s',
          JSON.stringify(error))
        this.flashHint(I18n.t('catalog_import_cancelled'))
        return
      }
      if (selectedUris.length === 0 || selectedUris[0].length === 0) {
        hilog.info(0xD002, 'Stellarium', '[star-catalog] picker returned no file')
        this.flashHint(I18n.t('catalog_import_cancelled'))
        return
      }
      hilog.info(0xD002, 'Stellarium', '[star-catalog] picked uri=%{public}s', selectedUris[0])
      this.stageAndImportCatalog(selectedUris[0], context)
    }
    run().catch((error: Error) => {
      hilog.error(0xD002, 'Stellarium', '[star-catalog] picker flow failed: %{public}s',
        JSON.stringify(error))
      this.flashHint(I18n.t('catalog_import_failed'))
    })
  }

  // 把沙箱外的 .cat（picker / 打开方式给的 URI）先落到独立暂存目录（cache/catalog-import/），
  // 绝不直接写入或覆盖 stars/hip_gaia3/ 里的已加载星表；校验通过后由 C++ 侧原子转正，任何失败路径都清理暂存文件。
  private stageAndImportCatalog(uri: string, context: common.UIAbilityContext): void {
    const run = async (): Promise<void> => {
      let baseName = uri.substring(uri.lastIndexOf('/') + 1)
      const queryIndex = baseName.indexOf('?')
      if (queryIndex >= 0) baseName = baseName.substring(0, queryIndex)
      try {
        baseName = decodeURIComponent(baseName)
      } catch (_error) {
      }
      baseName = baseName.trim().replace(/[\/\\]+/g, '_')
      if (!baseName.toLowerCase().endsWith('.cat')) {
        baseName = 'catalog-import.cat'
      }
      const stageDir = context.cacheDir + '/catalog-import'
      const stagedPath = stageDir + '/import-' + Date.now().toString() + '-' + baseName
      const cleanupStaged = (): void => {
        try {
          if (fileIo.accessSync(stagedPath)) fileIo.unlinkSync(stagedPath)
        } catch (_e) {}
      }
      // 先 access 再按需 mkdir：真机上 mkdirSync(recursion) 会抛 13900015（文件存在）。
      try {
        if (!fileIo.accessSync(stageDir)) fileIo.mkdirSync(stageDir, true)
        cleanupStaged()
      } catch (error) {
        hilog.error(0xD002, 'Stellarium', '[star-catalog] prepare stage dir failed dir=%{public}s err=%{public}s',
          stageDir, JSON.stringify(error))
        this.flashHint(I18n.t('catalog_import_failed'))
        return
      }
      hilog.info(0xD002, 'Stellarium', '[star-catalog] staging uri=%{public}s -> %{public}s',
        uri, stagedPath)
      try {
        await fileIo.copy(uri, fileUri.getUriFromPath(stagedPath))
      } catch (error) {
        cleanupStaged()
        hilog.error(0xD002, 'Stellarium', '[star-catalog] copy failed err=%{public}s',
          JSON.stringify(error))
        this.flashHint(I18n.t('catalog_import_failed'))
        return
      }
      this.catalogStore.importLocalCatalog(stagedPath, cleanupStaged)
    }
    run().catch((error: Error) => {
      hilog.error(0xD002, 'Stellarium', '[star-catalog] stage flow failed: %{public}s',
        JSON.stringify(error))
      this.flashHint(I18n.t('catalog_import_failed'))
    })
  }

  // 「打开方式」收到的 .cat：Qt 就绪后按文件名匹配星表并导入（引擎未就绪先挂起）。
  private onOpenCatalogUriChanged(): void {
    const uri = this.openCatalogUri
    if (uri.length === 0) {
      return
    }
    this.openCatalogUri = ''
    hilog.info(0xD002, 'Stellarium', '[star-catalog] open-with uri=%{public}s qtReady=%{public}s',
      uri, String(this.qtContentReadyForCatalog))
    if (this.qtContentReadyForCatalog) {
      this.handleOpenCatalogUri(uri)
    } else {
      this.pendingOpenCatalogUri = uri
    }
  }

  private onQtContentReadyForCatalog(): void {
    if (!this.qtContentReadyForCatalog || this.pendingOpenCatalogUri.length === 0) {
      return
    }
    const uri = this.pendingOpenCatalogUri
    this.pendingOpenCatalogUri = ''
    this.handleOpenCatalogUri(uri)
  }

  // 「打开方式」收到的 .cat：打开星表面板并把文件交导入（桥按 MD5 识别目标级）。
  private handleOpenCatalogUri(uri: string): void {
    this.setPanel('catalogs')
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    this.stageAndImportCatalog(uri, context)
  }

  private currentGuide(): AstronomyGuide {
    return ASTRONOMY_GUIDES.find((guide: AstronomyGuide) => guide.id === this.guideStore.guideState.guideId) ?? ASTRONOMY_GUIDES[0]
  }

  private currentGuideStep(): GuideStep { return this.currentGuide().steps[this.guideStore.guideState.index] }

  private currentGuideStepTitle(): string {
    const raw = this.currentGuideStep().title
    return raw.startsWith('guide_') ? I18n.t(raw) : planetZh(raw)
  }

  // 夜间模式颜色方案

  private selectedStatusZh(en: string): string {
    return I18n.selectedStatus(en)
  }

// ===== 页面渲染入口与内联 @Builder =====

  build() {
    WithTheme({ theme: stellariumTheme(this.nightModeStore.nightMode) }) {
    Stack() {
      // Language refresh anchor: reading i18nLang creates a reactive
      // dependency on AppStorage('i18nLang'). When language changes,
      // ArkUI re-executes build() and all I18n.t() calls re-evaluate.
      // Using a real (but invisible) element ensures the dependency is tracked.
      Text(this.i18nLang)
        .fontSize(0.1)
        .opacity(0)
        .width(0)
        .height(0)
        .zIndex(-1)
      Text('')
        .fontSize(1)
        .width(1)
        .height(1)
        .position({ x: 0, y: 0 })
        .id('sky-keyboard-target')
        .hitTestBehavior(HitTestMode.None)
        .focusable(true)
        .defaultFocus(true)
        .onFocus(() => { this.keyboardShortcutCtl().setSkyFocused(true) })
        .onBlur(() => { this.keyboardShortcutCtl().setSkyFocused(false) })
        .onKeyEvent((event: KeyEvent): boolean => this.handleSkyKeyboard(event))
      XComponent({
        type: XComponentType.SURFACE,
        id: 'stellarium_entry_gl_probe',
        libraryname: 'entry'
      })
        .width('100%')
        .height('100%')
        .zIndex(0)
        .hitTestBehavior(HitTestMode.None)
        .onAppear(() => { this.onQtSurfaceAppear() })

      if (this.createInfo !== undefined && this.privacyNativeStartupAllowed) {
        XComponent({
          type: XComponentType.NODE,
          id: this.createInfo.xComponentId,
          libraryname: 'qohos'
        })
          .onAttach(() => { this.onQtNativeNodeAttach() })
          .onAppear(() => { this.onQtNativeNodeAppear() })
          .onDisAppear(() => { this.onQtNativeNodeDisappear() })
          .width('100%')
          .height('100%')
          .zIndex(-1)
          .opacity(0.01)
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)
          .enabled(false)
      }

      if (this.skyTouchFeedback) {
        Row()
          .width(120)
          .height(120)
          .borderRadius(60)
          .radialGradient({
            center: [60, 60],
            radius: 60,
            colors: [[this.hostSlots().accentSoft, 0.0], [this.hostSlots().chipInactiveBg, 0.55], [Color.Transparent, 1.0]]
          })
          .border({ width: 1, color: this.hostSlots().border })
          .align(Alignment.Center)
          .offset({ x: this.skyTouchX - this.skyWidth / 2, y: this.skyTouchY - this.skyHeight / 2 })
          .hitTestBehavior(HitTestMode.None)
          .zIndex(0)
          .animation({ duration: 0, curve: Curve.Linear })
      }
      if (this.skyTouchFeedbackMulti) {
        Row()
          .width(120)
          .height(120)
          .borderRadius(60)
          .radialGradient({
            center: [60, 60],
            radius: 60,
            colors: [[this.hostSlots().accentSoft, 0.0], [this.hostSlots().chipInactiveBg, 0.55], [Color.Transparent, 1.0]]
          })
          .border({ width: 1, color: this.hostSlots().border })
          .align(Alignment.Center)
          .offset({ x: this.skyTouchX2 - this.skyWidth / 2, y: this.skyTouchY2 - this.skyHeight / 2 })
          .hitTestBehavior(HitTestMode.None)
          .zIndex(0)
          .animation({ duration: 0, curve: Curve.Linear })
      }

        // 画布触摸层：与 toolbar/panel 平级（都是 1234 根 Stack 的子），
      // 承接 selectAt/onTouch。关键：不能挂在 1352 全屏 UI 父上，
      // 否则会抑制其子组件（toolbar/面板按钮）的 onClick。
      // 参考已验证的 compactShell：onTouch 挂在独立 Blank 上而非全屏 UI 父。
      Stack() { }
        .width('100%')
        .height('100%')
        // 星图触摸由各布局内部的专属触摸面处理，禁止全屏层穿透 UI。
        .hitTestBehavior(HitTestMode.None)
        .onTouch((event: TouchEvent) => {
          this.handleOverlayTouch(event)
        })

      if (this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active)) {
        if (this.guideStore.guideState.active) {
          InteractiveGuideShell({
            guidePhase: this.guideStore.guideState.phase,
            guideIndex: this.guideStore.guideState.index,
            guideCount: this.guideStore.guideState.count,
            guideAutomatic: this.guideStore.guideState.automatic,
            guideRemaining: this.guideStore.guideState.remaining,
            guideTitle: I18n.t(this.currentGuide().title),
            guideCredit: I18n.t(this.currentGuide().credit),
            guideStepTitle: this.currentGuideStepTitle(),
            guideStepText: this.currentGuideStep().text,
            guideStepKey: this.guideStore.guideState.guideId + ':' + this.guideStore.guideState.index.toString(),
            guideSimulationHint: guideHasSkyAtmosphere(this.currentGuide(), this.guideStore.guideState.index) ? 'guide_simulation_sky' : 'guide_simulation',
            cardWidth: this.guideCardWidth(),
            cardHeight: guideCardHeight(this.skyHeight, this.scriptControlSafeTop()),
            cardX: guideCardX(this.isExpandedLayout, this.skyWidth, this.guideCardWidth(), this.scriptStore.scriptControlOffsetX),
            cardY: guideCardY(this.skyHeight, guideCardHeight(this.skyHeight, this.scriptControlSafeTop()), this.scriptControlSafeTop(), this.scriptStore.scriptControlOffsetY),
            onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
            onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
            onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
            onControlDragTouch: (event: TouchEvent) => { this.scriptPlaybackCtl().handleScriptControlDragTouch(event) },
            onAction: (action: string) => { this.guideCtl().executeGuideRequest('guideAction', action) }
          })
        } else {
          ScriptFocusShell({
            scriptStore: this.scriptStore,
            playbackVisible: this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active),
            compact: this.scriptStore.scriptControlCompact(this.skyWidth),
            displayName: scriptZh(this.scriptStore.scriptId.length > 0 ? this.scriptStore.scriptId : (this.scriptStore.scriptLaunchingName.length > 0 ? this.scriptStore.scriptLaunchingName : this.scriptStore.replayName)),
            hasCaptions: this.scriptStore.visibleScriptCaptions().length > 0,
            captionText: this.scriptStore.visibleScriptCaptionText(),
            waitText: this.scriptStore.scriptWaitDisplayText(),
            rateText: (this.scriptStore.replaying ? this.scriptStore.replayRate : this.scriptStore.scriptRate).toFixed((this.scriptStore.replaying ? this.scriptStore.replayRate : this.scriptStore.scriptRate) < 1 ? 2 : 1) + 'x',
            keyButtonWidth: this.scriptStore.scriptKeyButtonWidth(this.skyWidth),
            controlWidth: scriptControlWidth(this.skyWidth, this.scriptStore.replaying),
            controlHeight: this.scriptStore.scriptControlHeight(),
            controlX: scriptControlX(this.skyWidth, this.scriptStore.replaying, this.scriptStore.scriptControlOffsetX),
            controlY: scriptControlY(this.skyHeight, this.scriptControlSafeTop(), this.scriptStore.scriptControlHeight(), this.scriptStore.scriptControlOffsetY),
            onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
            onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
            onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
            onControlDragTouch: (event: TouchEvent) => { this.scriptPlaybackCtl().handleScriptControlDragTouch(event) },
            onContinue: () => { this.scriptPlaybackCtl().continueNativeScript() },
            onChangeRate: (delta: number) => { this.recordingCtl().changePlaybackRate(delta) },
            onToggleReplayPause: () => { this.recordingCtl().toggleReplayPause() },
            onStop: () => { this.scriptPlaybackCtl().stopScriptPlayback() },
            onSendKey: (k: string) => { this.scriptPlaybackCtl().sendScriptKey(k) }
          })
        }
      }
      if (!this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active) && ((this.tools.recording && !this.tools.recordingUiExpanded) || this.isCleanScreenRecording())) {
        RecordingFocusShell({
          onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
          onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
          onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) }
        })
      }
      if (!this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active) && !(this.tools.recording && !this.tools.recordingUiExpanded) && !this.isCleanScreenRecording() && !this.polarScopeStore.polarScopeVisible) {
        Stack() {
          if (this.isFoldHoverLayout) {
            Stack() {
              HoverObservatoryShell({
                objectDetailStore: this.objectDetailStore,
                objectMediaStore: this.objectMediaStore,
                observationTimeText: this.timeStore.observationTimeText,
                currentFovText: this.currentFovText,
                skyWidth: this.skyWidth,
                skyHeight: this.skyHeight,
                hoverSkyPaneHeight: this.hoverSkyPaneHeight(),
                dockTop: this.dockTop(),
                panelIdleGlass: this.panelIdleGlass,
                panelVisible: this.panelVisible,
                isExpandedLayout: this.isExpandedLayout,
                activePanel: this.dockActivePanel(),
                languageRevision: this.languageStore.languageRevision,
                actions: this.canonicalDockActions(),
                chromeOpacity: this.phoneChromeOpacity(),
                chromeIsGlass: this.phoneChromeIsGlass(),
                dockWidthPercent: this.compactDockWidthPercent(),
                dockIconSize: this.compactDockIconSize(),
                dockLabelFontSize: this.compactDockLabelFontSize(),
                dockItemHeight: this.compactDockItemHeight(),
                infoWinVisible: this.infoWindowStore.infoWinVisible,
                infoWinExpanded: this.infoWindowStore.infoWinExpanded,
                detailTimeLight: this.isTimePanelActive(),
                bottomCardIndex: this.objectDetailStore.bottomCardIndex,
                liveInfoVisible: this.infoWindowStore.selectedLiveInfoVisible(),
                contentOpacity: this.objectDetailContentOpacity,
                contentTranslateX: this.objectDetailContentTranslateX,
                cardWidth: this.detailCardWidth(),
                cardHeight: this.detailCardHeight(),
                viewLock: this.viewSettingsStore.viewLock,
                speechStatus: this.guideStore.speechStatus,
                inObservingList: this.selectedInObservingList(),
                iconName: this.objectDetailStore.objectInspectorIcon(),
                detailDisplayMode: this.infoWindowStore.detailDisplayMode,
                observeExpanded: this.infoWindowStore.observeExpanded,
                distanceText: this.objectDetailStore.objectDistanceNoticeText(this.infoWindowStore.distanceInformationVisible()),
                distanceSummaryText: this.objectDetailStore.objectDistanceSummary(this.infoWindowStore.distanceInformationVisible()),
                imageHeight: this.objectMediaStore.objectInspectorImageHeight(),
                inlineModelSize: this.objectInspectorInlineModelSize(),
                modelReady: this.objectModelRendererCtl().modelReady(),
                modelRendering: this.objectModelRendererCtl().isRendering(),
                hasModelTexture: this.objectModelRendererCtl().hasTexture(),
                modelNotice: this.objectMediaStore.objectInspectorModelNotice(),
                warmupText: this.objectMediaStore.objectInspectorMediaWarmupText(),
                fallbackKind: objectInspectorFallbackVisualKind(this.objectDetailStore.selectedObjectType, this.objectDetailStore.selectedType),
                satelliteVisible: this.objectDetailStore.selectedObjectIsArtificialSatellite(),
                tleEpoch: this.objectDetailStore.selectedSatelliteTleEpoch(),
                cultureVisible: this.objectDetailStore.selectedObjectIsConstellation(),
                detailX: this.detailCardX(),
                detailY: this.detailCardY(),
                detailWidth: this.detailCardWidth(),
                detailHeight: this.detailCardHeight(),
                scroller: this.objectDetailScroller,
                onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
                onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
                onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
                onDockTouch: (event: TouchEvent) => { this.handleDockTouch(event) },
                onDockTap: (item: ShellAction) => { this.activateDockAction(item) },
                onPanelTouch: (event: TouchEvent) => { this.notePanelTouch(event) },
                resolve: (key: string) => this.selectedDisplayValue(key),
                nameOf: (name: string) => zhNameOf(name),
                typeOf: (type: string) => zhType(type),
                onDragTouch: (event: TouchEvent) => { this.handleObjectInspectorDragTouch(event) },
                onDismiss: () => { this.dismissObjectInspector() },
                onSelectTab: (index: number) => { this.selectObjectDetailTab(index) },
                onLoadPasses: () => { this.objectDetailStore.loadSelectedSatellitePasses() },
                onJumpToPass: (pass: SatellitePass) => { this.jumpToSatellitePass(pass) },
                onJumpToCometTail: () => { this.jumpToCometBestTail() },
                onOpenReentrySim: () => { this.openReentryFromSelectedObject() },
                onSelectComplexMember: (member: StationComplexMember) => { this.searchObject(member.name, '', 'object|Satellite|' + member.id) },
                onMediaOpen: () => { this.objectInspectorMediaCtl().openObjectInspectorMediaPreview() },
                onMediaRetry: () => { this.objectInspectorMediaCtl().retryObjectInspectorMedia() },
                onModelExpand: () => { this.objectModelRendererCtl().setObjectInspectorModelImmersive(true) },
                onModelTouch: (event: TouchEvent) => { this.objectModelRendererCtl().handleObjectInspectorModelTouch(event) },
                onCenter: () => { this.moveToSelectedObject() },
                onCenterObject: () => { this.moveToSelectedObject() },
                onExpandObserve: () => { this.infoWindowStore.setObserveExpanded(true) },
                onCollapseObserve: () => { this.infoWindowStore.setObserveExpanded(false) },
                onToggleLock: () => { this.layerCtl().toggleViewLock() },
                onToggleObserving: () => { this.toggleSelectedObservingList() },
                onRefresh: () => { this.refreshSelectedObject(); this.refreshState() },
                onReselect: () => { this.triggerAction('actionGoto_ReSelect_Last_Selected_Object'); this.refreshSelectedObject() },
                onSpeak: () => { speakSelectedObject(this.commandPort(), { flashHint: (text: ResourceStr): void => this.flashHint(text), setSpeechStatus: (text: string): void => { this.guideStore.speechStatus = text } }) },
                onShareObject: () => { this.shareSelectedObjectLink() }
              })
              if (this.panelVisible) {
                Stack() { this.compactPanel() }
                  .position({ x: 0, y: this.hoverPanelTop() })
                  .width('100%')
                  .hitTestBehavior(HitTestMode.Default)
                  .zIndex(30)
              }
            }
              .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
                .combine(TransitionEffect.scale({ x: 0.985, y: 0.985 }).animation({ duration: 220, curve: curves.springMotion(0.55, 0.88) })))
          } else if (this.isExpandedLayout) {
            Stack() {
              ExpandedShell({
                objectDetailStore: this.objectDetailStore,
                objectMediaStore: this.objectMediaStore,
                gyroStore: this.gyroStore,
                expandedUiAllowed: this.expandedUiAllowed(),
                panelVisible: this.panelVisible,
                isExpandedLayout: this.isExpandedLayout,
                activePanel: this.dockActivePanel(),
                languageRevision: this.languageStore.languageRevision,
                actions: this.canonicalDockActions(),
                chromeOpacity: this.phoneChromeOpacity(),
                chromeIsGlass: this.phoneChromeIsGlass(),
                dockWidthPercent: this.compactDockWidthPercent(),
                dockIconSize: this.compactDockIconSize(),
                dockLabelFontSize: this.compactDockLabelFontSize(),
                dockItemHeight: this.compactDockItemHeight(),
                skyHeight: this.skyHeight,
                polarScopeVisible: this.polarScopeStore.polarScopeVisible,
                dockClockText: this.dockClockText,
                dockWidth: dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                dockLeft: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                dockTop: this.dockTop(),
                expandedDockWidth: expandedDockWidth(this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN),
                dockHeight: this.dockHeight(),
                expandedDockLeft: expandedDockLeft(this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN),
                musicEnabled: this.audioStore.musicEnabled,
                showGyro: this.gyroHardwareSupported,
                compactQuickPressed: this.compactQuickPressed,
                quickX: this.compactTopQuickX(),
                quickY: this.topQuickY(),
                gyroPanelLeft: this.EDGE_MARGIN + 64,
                gyroPanelTop: railTop(this.EDGE_MARGIN) + 120,
                infoWinVisible: this.infoWindowStore.infoWinVisible,
                infoWinExpanded: this.infoWindowStore.infoWinExpanded,
                detailTimeLight: this.isTimePanelActive(),
                bottomCardIndex: this.objectDetailStore.bottomCardIndex,
                liveInfoVisible: this.infoWindowStore.selectedLiveInfoVisible(),
                contentOpacity: this.objectDetailContentOpacity,
                contentTranslateX: this.objectDetailContentTranslateX,
                cardWidth: this.detailCardWidth(),
                cardHeight: this.detailCardHeight(),
                viewLock: this.viewSettingsStore.viewLock,
                speechStatus: this.guideStore.speechStatus,
                inObservingList: this.selectedInObservingList(),
                iconName: this.objectDetailStore.objectInspectorIcon(),
                detailDisplayMode: this.infoWindowStore.detailDisplayMode,
                observeExpanded: this.infoWindowStore.observeExpanded,
                distanceText: this.objectDetailStore.objectDistanceNoticeText(this.infoWindowStore.distanceInformationVisible()),
                distanceSummaryText: this.objectDetailStore.objectDistanceSummary(this.infoWindowStore.distanceInformationVisible()),
                imageHeight: this.objectMediaStore.objectInspectorImageHeight(),
                inlineModelSize: this.objectInspectorInlineModelSize(),
                modelReady: this.objectModelRendererCtl().modelReady(),
                modelRendering: this.objectModelRendererCtl().isRendering(),
                hasModelTexture: this.objectModelRendererCtl().hasTexture(),
                modelNotice: this.objectMediaStore.objectInspectorModelNotice(),
                warmupText: this.objectMediaStore.objectInspectorMediaWarmupText(),
                fallbackKind: objectInspectorFallbackVisualKind(this.objectDetailStore.selectedObjectType, this.objectDetailStore.selectedType),
                satelliteVisible: this.objectDetailStore.selectedObjectIsArtificialSatellite(),
                tleEpoch: this.objectDetailStore.selectedSatelliteTleEpoch(),
                cultureVisible: this.objectDetailStore.selectedObjectIsConstellation(),
                detailX: this.detailCardX(),
                detailY: this.detailCardY(),
                detailWidth: this.detailCardWidth(),
                detailHeight: this.detailCardHeight(),
                scroller: this.objectDetailScroller,
                onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
                onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
                onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
                onDockTouch: (event: TouchEvent) => { this.handleDockTouch(event) },
                onDockTap: (item: ShellAction) => { this.activateDockAction(item) },
                onPanelTouch: (event: TouchEvent) => { this.notePanelTouch(event) },
                onOpenTime: () => { this.setPanel('time') },
                onScrubTime: (deltaMinutes: number) => { this.scrubTimeByMinutes(deltaMinutes) },
                onScrubFov: (zoomIn: boolean) => { this.scrubFovFine(zoomIn) },
                onZoomIn: () => { this.zoomStep(0.8) },
                onZoomOut: () => { this.zoomStep(1.25) },
                fovText: this.currentFovText,
                chromeRowY: this.chromeRowY(),
                chromeRowWidth: dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                chromeRowPosXLeft: chromeRowPosXLeft(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()),
                chromeRowPosXRight: chromeRowPosXRight(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()),
                chromeZoomHorizontal: this.chromeZoomHorizontal(),
                onGyro: () => {
                  hilog.info(0x0000, 'StellariumArkUI', '[DIAG] expanded gyro button CLICKED gyroscopeEnabled=%{public}s', this.gyroStore.gyroscopeEnabled.toString())
                  this.resetPanelIdle()
                  if (!this.gyroStore.gyroscopeVisualEnabled()) this.syncEquatorialOffForGyro()
                  this.gyroCtl().requestGyroscopeToggle(!this.gyroStore.gyroscopeVisualEnabled())
                },
                onAudio: () => {
                  hilog.info(0x0000, 'StellariumArkUI', '[DIAG] expanded audio button CLICKED musicEnabled=%{public}s', this.audioStore.musicEnabled.toString())
                  this.toggleMusicFromQuickControl()
                },
                onFlashHint: (text: string) => { this.flashHint(text) },
                onCalibrate: () => { this.gyroCtl().calibrateGyroscope() },
                onToggleGyroscope: (enabled: boolean) => { this.gyroCtl().requestGyroscopeToggle(enabled) },
                resolve: (key: string) => this.selectedDisplayValue(key),
                nameOf: (name: string) => zhNameOf(name),
                typeOf: (type: string) => zhType(type),
                onDragTouch: (event: TouchEvent) => { this.handleObjectInspectorDragTouch(event) },
                onDismiss: () => { this.dismissObjectInspector() },
                onSelectTab: (index: number) => { this.selectObjectDetailTab(index) },
                onLoadPasses: () => { this.objectDetailStore.loadSelectedSatellitePasses() },
                onJumpToPass: (pass: SatellitePass) => { this.jumpToSatellitePass(pass) },
                onJumpToCometTail: () => { this.jumpToCometBestTail() },
                onOpenReentrySim: () => { this.openReentryFromSelectedObject() },
                onSelectComplexMember: (member: StationComplexMember) => { this.searchObject(member.name, '', 'object|Satellite|' + member.id) },
                onMediaOpen: () => { this.objectInspectorMediaCtl().openObjectInspectorMediaPreview() },
                onMediaRetry: () => { this.objectInspectorMediaCtl().retryObjectInspectorMedia() },
                onModelExpand: () => { this.objectModelRendererCtl().setObjectInspectorModelImmersive(true) },
                onModelTouch: (event: TouchEvent) => { this.objectModelRendererCtl().handleObjectInspectorModelTouch(event) },
                onCenter: () => { this.moveToSelectedObject() },
                onCenterObject: () => { this.moveToSelectedObject() },
                onExpandObserve: () => { this.infoWindowStore.setObserveExpanded(true) },
                onCollapseObserve: () => { this.infoWindowStore.setObserveExpanded(false) },
                onToggleLock: () => { this.layerCtl().toggleViewLock() },
                onToggleObserving: () => { this.toggleSelectedObservingList() },
                onRefresh: () => { this.refreshSelectedObject(); this.refreshState() },
                onReselect: () => { this.triggerAction('actionGoto_ReSelect_Last_Selected_Object'); this.refreshSelectedObject() },
                onSpeak: () => { speakSelectedObject(this.commandPort(), { flashHint: (text: ResourceStr): void => this.flashHint(text), setSpeechStatus: (text: string): void => { this.guideStore.speechStatus = text } }) },
                onShareObject: () => { this.shareSelectedObjectLink() }
              })
              if (this.panelVisible) {
                Stack({ alignContent: Alignment.TopStart }) { this.floatingPanel() }
                  .width(this.panelWidth)
                  .height(this.expandedPanelHeight())
                  .position({ x: expandedMainPanelLeft(this.EDGE_MARGIN, this.panelOffsetX), y: this.expandedPanelTop() })
                  .animation({ duration: 320, curve: curves.springMotion(0.46, 0.86) })
                  // Default keeps the panel above the sibling sky surface while still
                  // letting its deepest child (Button, Slider, Scroll, TextInput) own
                  // the gesture. Block would stop those controls at this outer shell.
                  .hitTestBehavior(HitTestMode.Default)
                  .zIndex(30)
              }
            }
              .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
                .combine(TransitionEffect.scale({ x: 1.015, y: 1.015 }).animation({ duration: 220, curve: curves.springMotion(0.55, 0.88) })))
          } else {
            // 手机/折叠半折壳已组件化（CompactShell）；面板仍是宿主薄 @Builder（compactPanel），
            // 无法跨组件调用，故在同一过渡包裹内由宿主渲染。
            Stack() {
              CompactShell({
                objectDetailStore: this.objectDetailStore,
                objectMediaStore: this.objectMediaStore,
                gyroStore: this.gyroStore,
                skyHeight: this.skyHeight,
                panelVisible: this.panelVisible,
                isExpandedLayout: this.isExpandedLayout,
                polarScopeVisible: this.polarScopeStore.polarScopeVisible,
                activePanel: this.dockActivePanel(),
                languageRevision: this.languageStore.languageRevision,
                actions: this.canonicalDockActions(),
                chromeOpacity: this.phoneChromeOpacity(),
                chromeIsGlass: this.phoneChromeIsGlass(),
                dockWidthPercent: this.compactDockWidthPercent(),
                dockIconSize: this.compactDockIconSize(),
                dockLabelFontSize: this.compactDockLabelFontSize(),
                dockItemHeight: this.compactDockItemHeight(),
                dockClockText: this.dockClockText,
                dockWidth: dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                dockLeft: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                dockTop: this.dockTop(),
                musicEnabled: this.audioStore.musicEnabled,
                showGyro: this.gyroHardwareSupported,
                compactQuickPressed: this.compactQuickPressed,
                quickX: this.compactTopQuickX(),
                quickY: compactTopQuickY(),
                infoWinVisible: this.infoWindowStore.infoWinVisible,
                infoWinExpanded: this.infoWindowStore.infoWinExpanded,
                detailTimeLight: this.isTimePanelActive(),
                bottomCardIndex: this.objectDetailStore.bottomCardIndex,
                liveInfoVisible: this.infoWindowStore.selectedLiveInfoVisible(),
                contentOpacity: this.objectDetailContentOpacity,
                contentTranslateX: this.objectDetailContentTranslateX,
                cardWidth: this.detailCardWidth(),
                cardHeight: this.detailCardHeight(),
                viewLock: this.viewSettingsStore.viewLock,
                speechStatus: this.guideStore.speechStatus,
                inObservingList: this.selectedInObservingList(),
                iconName: this.objectDetailStore.objectInspectorIcon(),
                detailDisplayMode: this.infoWindowStore.detailDisplayMode,
                observeExpanded: this.infoWindowStore.observeExpanded,
                distanceText: this.objectDetailStore.objectDistanceNoticeText(this.infoWindowStore.distanceInformationVisible()),
                distanceSummaryText: this.objectDetailStore.objectDistanceSummary(this.infoWindowStore.distanceInformationVisible()),
                imageHeight: this.objectMediaStore.objectInspectorImageHeight(),
                inlineModelSize: this.objectInspectorInlineModelSize(),
                modelReady: this.objectModelRendererCtl().modelReady(),
                modelRendering: this.objectModelRendererCtl().isRendering(),
                hasModelTexture: this.objectModelRendererCtl().hasTexture(),
                modelNotice: this.objectMediaStore.objectInspectorModelNotice(),
                warmupText: this.objectMediaStore.objectInspectorMediaWarmupText(),
                fallbackKind: objectInspectorFallbackVisualKind(this.objectDetailStore.selectedObjectType, this.objectDetailStore.selectedType),
                satelliteVisible: this.objectDetailStore.selectedObjectIsArtificialSatellite(),
                tleEpoch: this.objectDetailStore.selectedSatelliteTleEpoch(),
                cultureVisible: this.objectDetailStore.selectedObjectIsConstellation(),
                detailX: this.detailCardX(),
                detailY: this.detailCardY(),
                detailWidth: this.detailCardWidth(),
                detailHeight: this.detailCardHeight(),
                scroller: this.objectDetailScroller,
                onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
                onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
                onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
                onDockTouch: (event: TouchEvent) => { this.handleDockTouch(event) },
                onDockTap: (item: ShellAction) => { this.activateDockAction(item) },
                onPanelTouch: (event: TouchEvent) => { this.notePanelTouch(event) },
                onOpenTime: () => { this.setPanel('time') },
                onScrubTime: (deltaMinutes: number) => { this.scrubTimeByMinutes(deltaMinutes) },
                onScrubFov: (zoomIn: boolean) => { this.scrubFovFine(zoomIn) },
                onZoomIn: () => { this.zoomStep(0.8) },
                onZoomOut: () => { this.zoomStep(1.25) },
                fovText: this.currentFovText,
                chromeRowY: this.chromeRowY(),
                chromeRowWidth: dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()),
                chromeRowPosXLeft: chromeRowPosXLeft(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()),
                chromeRowPosXRight: chromeRowPosXRight(this.isExpandedLayout, this.EDGE_MARGIN, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.compactDockWidthPercent()),
                chromeZoomHorizontal: this.chromeZoomHorizontal(),
                onGyro: () => {
                  hilog.info(0x0000, 'StellariumArkUI', '[DIAG] gyro button CLICKED gyroscopeEnabled=%{public}s', this.gyroStore.gyroscopeEnabled.toString())
                  this.resetPanelIdle()
                  if (!this.gyroStore.gyroscopeVisualEnabled()) this.syncEquatorialOffForGyro()
                  this.gyroCtl().requestGyroscopeToggle(!this.gyroStore.gyroscopeVisualEnabled())
                },
                onAudio: () => {
                  hilog.info(0x0000, 'StellariumArkUI', '[DIAG] audio button CLICKED musicEnabled=%{public}s', this.audioStore.musicEnabled.toString())
                  this.toggleMusicFromQuickControl()
                },
                onCompactTopQuickTouch: (event: TouchEvent) => { this.handleCompactTopQuickTouch(event) },
                onFlashHint: (text: string) => { this.flashHint(text) },
                onCalibrate: () => { this.gyroCtl().calibrateGyroscope() },
                onToggleGyroscope: (enabled: boolean) => { this.gyroCtl().requestGyroscopeToggle(enabled) },
                resolve: (key: string) => this.selectedDisplayValue(key),
                nameOf: (name: string) => zhNameOf(name),
                typeOf: (type: string) => zhType(type),
                onDragTouch: (event: TouchEvent) => { this.handleObjectInspectorDragTouch(event) },
                onDismiss: () => { this.dismissObjectInspector() },
                onSelectTab: (index: number) => { this.selectObjectDetailTab(index) },
                onLoadPasses: () => { this.objectDetailStore.loadSelectedSatellitePasses() },
                onJumpToPass: (pass: SatellitePass) => { this.jumpToSatellitePass(pass) },
                onJumpToCometTail: () => { this.jumpToCometBestTail() },
                onOpenReentrySim: () => { this.openReentryFromSelectedObject() },
                onSelectComplexMember: (member: StationComplexMember) => { this.searchObject(member.name, '', 'object|Satellite|' + member.id) },
                onMediaOpen: () => { this.objectInspectorMediaCtl().openObjectInspectorMediaPreview() },
                onMediaRetry: () => { this.objectInspectorMediaCtl().retryObjectInspectorMedia() },
                onModelExpand: () => { this.objectModelRendererCtl().setObjectInspectorModelImmersive(true) },
                onModelTouch: (event: TouchEvent) => { this.objectModelRendererCtl().handleObjectInspectorModelTouch(event) },
                onCenter: () => { this.moveToSelectedObject() },
                onCenterObject: () => { this.moveToSelectedObject() },
                onExpandObserve: () => { this.infoWindowStore.setObserveExpanded(true) },
                onCollapseObserve: () => { this.infoWindowStore.setObserveExpanded(false) },
                onToggleLock: () => { this.layerCtl().toggleViewLock() },
                onToggleObserving: () => { this.toggleSelectedObservingList() },
                onRefresh: () => { this.refreshSelectedObject(); this.refreshState() },
                onReselect: () => { this.triggerAction('actionGoto_ReSelect_Last_Selected_Object'); this.refreshSelectedObject() },
                onSpeak: () => { speakSelectedObject(this.commandPort(), { flashHint: (text: ResourceStr): void => this.flashHint(text), setSpeechStatus: (text: string): void => { this.guideStore.speechStatus = text } }) },
                onShareObject: () => { this.shareSelectedObjectLink() }
              })
              if (this.panelVisible) {
                Stack({ alignContent: Alignment.Bottom }) {
                  this.compactPanel()
                }
                  .width('100%')
                  .height(this.compactPanelHeight() + 10)
                  .position({ x: 0, y: this.compactPanelTop() })
                  .hitTestBehavior(HitTestMode.Transparent)
                  .zIndex(30)
              }
            }
              .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
                .combine(TransitionEffect.scale({ x: 0.985, y: 0.985 }).animation({ duration: 220, curve: curves.springMotion(0.55, 0.88) })))
          }

          // Dock uses a dedicated top-level hit target. The expanded sky surface
          // intentionally blocks gestures, so relying on the visual Dock's child
          // handlers lets tablet touches be intercepted before they reach it.
          Stack() { }
            .width(dockWidthPixels(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()))
            .height(this.dockHeight())
            .position({ x: dockLeft(this.isExpandedLayout, this.skyWidth, this.panelVisible, this.panelWidth, this.panelOffsetX, this.EDGE_MARGIN, this.compactDockWidthPercent()), y: this.dockTop() })
            .hitTestBehavior(HitTestMode.Block)
            .zIndex(80)
            .onTouch((event: TouchEvent) => {
              this.handleDockTouch(event, true)
            })

          // 桌面端星图悬停微预览浮标（P1）：非阻塞展示天体名 + 类型/星等，不干扰点击与拖拽。
          if (this.skyHoverPeekVisible && this.skyHoverPeekName.length > 0 && !this.polarScopeStore.polarScopeVisible) {
            Row({ space: 7 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.hostSlots().accent)
              Column({ space: 1 }) {
                Text(this.skyHoverPeekName)
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.hostSlots().textStrong)
                  .maxLines(2)
                  .wordBreak(WordBreak.BREAK_ALL)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.skyHoverPeekMeta.length > 0) {
                  Text(this.skyHoverPeekMeta)
                    .fontSize(10.5)
                    .fontColor(this.hostSlots().sub)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
                .alignItems(HorizontalAlign.Start)
                .constraintSize({ maxWidth: Math.min(340, Math.max(200, this.skyWidth - 48)) })
            }
              .padding({ left: 10, right: 12, top: 6, bottom: 6 })
              .backgroundColor(this.hostSlots().isNight ? '#F0220908' : '#EB132234')
              .border({ width: 0.8, color: this.hostSlots().border })
              .borderRadius(16)
              .shadow({ radius: 14, color: this.hostSlots().shadowSoft, offsetX: 0, offsetY: 6 })
              .alignItems(VerticalAlign.Center)
              .position({ x: this.skyHoverPeekX, y: this.skyHoverPeekY })
              .hitTestBehavior(HitTestMode.None)
              .zIndex(45)
              .transition(TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseOut }))
          }

            HarmonyShell({
              overlayStore: this.overlayStore,
              gyroStore: this.gyroStore,
              isExpandedLayout: this.isExpandedLayout,
            viewCoordinatesVisible: this.overlayStore.viewCoordinatesVisible,
            primaryText: this.viewCoordinatePrimaryText,
            secondaryText: this.viewCoordinateSecondaryText,
            overlayWidth: this.viewCoordinateOverlayWidth(),
            overlayLeft: this.viewCoordinateOverlayLeft(),
            overlayTop: this.viewCoordinateOverlayTop(),
            hintTop: this.topHintY(),
            actionHint: this.actionHint,
            starBrightnessHudVisible: this.starBrightnessHudVisible,
            starBrightnessValue: this.starBrightnessValue,
            onHandleViewCoordinateTouch: (event: TouchEvent) => { this.viewCoordinateCtl().handleViewCoordinateTouch(event) }
          })
        }
          .width('100%')
          .height('100%')
          .zIndex(3)
          .hitTestBehavior(HitTestMode.Default)
      }
      if (!this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active) && this.tools.recording && !this.isCleanScreenRecording()) {
        RecordingControlBar({
          store: this.tools, recordCount: this.scriptStore.recordCount, skyWidth: this.skyWidth, safeTop: this.scriptControlSafeTop(),
          onToggleUi: () => { this.scriptPlaybackCtl().toggleRecordingUi() },
          onTogglePause: () => { this.recordingCtl().toggleRecordingPause() },
          onStop: () => { this.recordingCtl().stopRecording() }
        })
      }
      if (this.scriptStore.screenVideoRecording && this.scriptStore.screenVideoHideUi) {
        // 纯净录屏模式下零视觉污染的隐形停止热区：双击屏幕右上角即可停止并弹出导出选项（PC 也可直接按 Esc）。
        Stack() { }
          .width(72)
          .height(72)
          .position({ x: Math.max(0, this.skyWidth - 72), y: 0 })
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.Default)
          .zIndex(140)
          .onClick(() => { this.handleCleanStopCornerTap() })
      } else if (this.scriptStore.screenVideoRecording && !this.scriptStore.screenVideoHideUi) {
        Row({ space: 8 }) {
          Circle({ width: 8, height: 8 }).fill(this.hostSlots().error)
          Text('正在录制 MP4').fontSize(12).fontColor(this.hostSlots().textStrong)
          Button('停止并生成')
            .fontSize(11).fontColor(this.hostSlots().onAccent).backgroundColor(this.hostSlots().error)
            .borderRadius(UI_RADIUS_CONTROL).height(30).padding({ left: 10, right: 10 })
            .onClick(() => { void this.recordingCtl().stopScreenVideoRecording() })
        }
          .padding({ left: 12, right: 8, top: 6, bottom: 6 })
          .backgroundColor(this.hostSlots().overlayPanel)
          .backdropBlur(24)
          .border({ width: 1, color: this.hostSlots().errorBg })
          .borderRadius(UI_RADIUS_PANEL)
          .position({ x: Math.max(12, (this.skyWidth - 216) / 2), y: this.scriptControlSafeTop() })
          .zIndex(135)
      }
      if (!this.scriptStore.scriptPlaybackVisible(this.guideStore.guideState.active) && (!this.tools.recording || this.tools.recordingUiExpanded) && !this.isCleanScreenRecording()) {
        if (this.polarScopeStore.polarScopeVisible) {
            PolarScopeOverlay({
              polarScopeStore: this.polarScopeStore,
              controlWidth: this.polarScopeControlWidth(),
            topInset: this.polarScopeTopInset(),
            footerHeight: this.polarScopeFooterHeight(),
            skyWidth: this.skyWidth,
            skyHeight: this.skyHeight,
            isExpandedLayout: this.isExpandedLayout,
            onSkyTouch: (event: TouchEvent) => { this.handleSkySurfaceTouch(event) },
            onSkyMouse: (event: MouseEvent) => { this.handleSkySurfaceMouse(event) },
            onSkyAxis: (event: AxisEvent) => { this.skyInputCtl().handleSkyAxis(event) },
            onRecenter: () => { this.polarScopeCtl().recenterPolarScope() },
            onClose: () => { this.polarScopeCtl().closePolarScope() },
            onHorizontalFlipChange: (value: boolean) => { this.polarScopeCtl().setPolarScopeHorizontalFlip(value) },
            onVerticalFlipChange: (value: boolean) => { this.polarScopeCtl().setPolarScopeVerticalFlip(value) }
          })
        }
        if (this.skyCultureViewStore.artPreviewOpen) {
            SkyCultureArtPreviewOverlay({
              skyCultureViewStore: this.skyCultureViewStore,
              topInset: this.mediaPreviewTopInset(),
            closeSkyCultureArtPreview: () => { this.skyCultureCtl().closeSkyCultureArtPreview() },
            onSkyCultureArtLoaded: () => { this.skyCultureCtl().onSkyCultureArtLoaded() },
            onSkyCultureArtError: () => { this.skyCultureCtl().onSkyCultureArtError() },
            onRetrySkyCultureArtPreview: () => { this.skyCultureCtl().retrySkyCultureArtPreview() }
          })
        }
        if (this.objectMediaStore.objectInspectorMediaFullscreen) {
            ObjectInspectorMediaPreviewOverlay({
              objectMediaStore: this.objectMediaStore,
              titleText: zhNameOf(this.objectDetailStore.selectedName),
            topInset: this.mediaPreviewTopInset(),
            closeObjectInspectorMediaPreview: () => { this.objectInspectorMediaCtl().closeObjectInspectorMediaPreview() },
            onObjectInspectorMediaPreviewLoaded: () => { this.objectInspectorMediaCtl().onObjectInspectorMediaPreviewLoaded() },
            onObjectInspectorMediaPreviewError: () => { this.objectInspectorMediaCtl().onObjectInspectorMediaPreviewError() },
            retryObjectInspectorMediaPreview: () => { this.objectInspectorMediaCtl().retryObjectInspectorMediaPreview() }
          })
        }
        if (this.objectMediaStore.objectInspectorModelImmersive) {
            ObjectInspectorModelOverlay({
              objectMediaStore: this.objectMediaStore,
              titleText: this.objectDetailStore.selectedName,
            noticeText: this.objectMediaStore.objectInspectorModelNotice(),
            topInset: this.mediaPreviewTopInset(),
            onCloseOverlay: () => { this.objectModelRendererCtl().setObjectInspectorModelImmersive(false) },
            onResetView: () => { this.objectModelRendererCtl().resetObjectInspectorModelView() },
            onStageTouch: (event: TouchEvent) => { this.objectModelRendererCtl().handleObjectInspectorModelTouch(event) }
          })
        }
      }

      // 自动定位 / 切换观测星球时的非阻塞原生鸿蒙加载胶囊（LoadingProgress），
      // 即使操作中收起面板或正在看星图，也能清楚感知当前进度，不再「一脸懵」。
      if (this.locationPickerStore.deviceLocating || this.sessionToolStore.observerPlanetSwitching) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(20)
            .height(20)
            .color(this.hostSlots().accent)
          Text(this.locationPickerStore.deviceLocating
            ? I18n.t('m_getting_location')
            : I18n.t('m_switching_planet').replace('%s',
                this.sessionToolStore.observerPlanetLabel(
                  this.sessionToolStore.observerPlanetTarget.length > 0
                    ? this.sessionToolStore.observerPlanetTarget
                    : this.sessionToolStore.observerPlanet)))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.hostSlots().textStrong)
            .maxLines(1)
        }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
          .padding({ left: 16, right: 18, top: 9, bottom: 9 })
          .backgroundColor(this.hostSlots().panelGlassStrong)
          .border({ width: 0.7, color: this.hostSlots().border })
          .borderRadius(UI_RADIUS_PILL)
          .position({
            x: '50%',
            y: this.landingTimePillY()
          })
          .markAnchor({ x: '50%', y: 0 })
          .hitTestBehavior(HitTestMode.None)
          .zIndex(96)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      if (this.landingBannerVisible && (this.landingBannerHasTimeShift || this.landingTimeResetConfirmed) && !this.panelVisible && !this.locationMapFullscreen) {
        if (this.landingTimeResetConfirmed) {
          Row() {
            Text(this.eclipsePreviewResetWasLocation
              ? (I18n.getLanguage().startsWith('zh') ? '已恢复原位置与时间' : 'Location & Time Reset')
              : (this.meteorShowcaseResetConfirmed
                ? (I18n.getLanguage().startsWith('zh') ? '已结束流星雨演示并还原实时' : 'Showcase Ended · Real-Time Restored')
                : (I18n.getLanguage().startsWith('zh') ? '已重新设置时间' : 'Time Reset')))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.hostSlots().textStrong)
              .maxLines(1)
          }
            .alignItems(VerticalAlign.Center)
            .justifyContent(FlexAlign.Center)
            .padding({ left: 22, right: 22, top: 10, bottom: 10 })
            .backgroundColor(this.hostSlots().panelGlassStrong)
            .backdropBlur(24)
            .border({ width: 0.7, color: this.hostSlots().border })
            .borderRadius(UI_RADIUS_PILL)
            .position({
              x: '50%',
              y: this.landingTimePillY()
            })
            .markAnchor({ x: '50%', y: 0 })
            .zIndex(93)
            .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
        } else {
          Row({ space: 12 }) {
            Image($r('app.media.ic_time_reset'))
              .width(22)
              .height(22)
              .fillColor(this.hostSlots().textStrong)
            Column({ space: 2 }) {
              Text(this.eclipsePreviewActive
                ? (I18n.getLanguage().startsWith('zh')
                  ? `临时试看 · ${this.eclipsePreviewLabel}`
                  : `Preview · ${this.eclipsePreviewLabel}`)
                : (this.meteorShowcaseActive
                  ? (I18n.getLanguage().startsWith('zh')
                    ? `流星雨演示 · ${this.meteorShowcaseLabel}`
                    : `Meteor Showcase · ${this.meteorShowcaseLabel}`)
                  : (I18n.getLanguage().startsWith('zh') ? '时间已更改' : 'Time Changed')))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.hostSlots().textStrong)
                .maxLines(1)
              Text(this.eclipsePreviewActive
                ? (I18n.getLanguage().startsWith('zh')
                  ? `${this.landingChangedDateLabel()} · 点此还原位置与时间`
                  : `${this.landingChangedDateLabel()} · Tap to restore`)
                : (this.meteorShowcaseActive
                  ? (I18n.getLanguage().startsWith('zh')
                    ? `${this.landingChangedDateLabel()} · 点此还原实时`
                    : `${this.landingChangedDateLabel()} · Tap to reset`)
                  : this.landingChangedDateLabel()))
                .fontSize(12)
                .fontColor(this.hostSlots().sub)
                .maxLines(1)
            }
              .alignItems(HorizontalAlign.Start)
          }
            .alignItems(VerticalAlign.Center)
            .padding({ left: 18, right: 22, top: 9, bottom: 9 })
            .backgroundColor(this.hostSlots().panelGlassStrong)
            .backdropBlur(24)
            .border({ width: 0.7, color: this.hostSlots().border })
            .borderRadius(UI_RADIUS_PILL)
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => { this.returnToNowFromLanding() })
            .position({
              x: '50%',
              y: this.landingTimePillY()
            })
            .markAnchor({ x: '50%', y: 0 })
            .zIndex(93)
            .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
        }
      }

      if (AR_FEATURE_ENABLED && this.arStore.arCameraActive && !this.panelVisible) {
        Row({ space: 6 }) {
          Button(this.arStore.arPreviewMode === 'portal'
            ? '门户'
            : (this.arStore.arPreviewMode === 'overlay'
              ? '叠加'
              : (this.arStore.arPreviewMode === 'sky-only' ? '纯星' : '遮挡')))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.hostSlots().accent)
            .backgroundColor(this.hostSlots().accentSoft)
            .borderRadius(UI_RADIUS_PILL)
            .height(26)
            .padding({ left: 9, right: 9 })
            .onClick(() => { this.arCtl().cycleLiveMode() })
          if (this.arStore.arPreviewMode === 'portal' || this.arStore.arPreviewMode === 'sky-only') {
            Slider({ value: this.arStore.arRevealProgress, min: 0, max: 1, step: 0.02, style: SliderStyle.OutSet })
              .width(120)
              .blockColor(this.hostSlots().accent)
              .trackColor(this.hostSlots().bgStrong)
              .selectedColor(this.hostSlots().accent)
              .onChange((v: number) => { this.arCtl().setRevealProgress(v) })
          } else {
            Slider({ value: this.arStore.arSkyBlend, min: 0, max: 1, step: 0.02, style: SliderStyle.OutSet })
              .width(120)
              .blockColor(this.hostSlots().accent)
              .trackColor(this.hostSlots().bgStrong)
              .selectedColor(this.hostSlots().accent)
              .onChange((v: number) => { this.arCtl().setSkyBlend(v) })
          }
          Button(this.arStore.arFocusMode === 'infinity' ? '∞焦' : 'AF')
            .fontSize(11)
            .fontColor(this.arStore.arFocusMode === 'infinity' ? this.hostSlots().accent : this.hostSlots().text)
            .backgroundColor(this.hostSlots().soft)
            .borderRadius(UI_RADIUS_PILL)
            .height(26)
            .padding({ left: 8, right: 8 })
            .onClick(() => {
              this.arCtl().setFocusMode(this.arStore.arFocusMode === 'infinity' ? 'auto' : 'infinity')
            })
          Button('校准')
            .fontSize(11)
            .fontColor(this.hostSlots().text)
            .backgroundColor(this.hostSlots().soft)
            .borderRadius(UI_RADIUS_PILL)
            .height(26)
            .padding({ left: 8, right: 8 })
            .onClick(() => { this.setPanel('ar') })
          Button('×')
            .fontSize(13)
            .fontColor(this.hostSlots().text)
            .backgroundColor(this.hostSlots().errorBg)
            .borderRadius(UI_RADIUS_PILL)
            .width(28)
            .height(26)
            .padding({ left: 0, right: 0 })
            .onClick(() => { void this.arCtl().disableArCamera(true) })
        }
          .padding({ left: 10, right: 8, top: 6, bottom: 6 })
          .backgroundColor(this.hostSlots().overlayPanel)
          .border({ width: 0.5, color: this.hostSlots().border })
          .borderRadius(UI_RADIUS_PILL)
          .shadow({ radius: 16, color: this.hostSlots().shadowSoft, offsetX: 0, offsetY: 4 })
          .alignItems(VerticalAlign.Center)
          .position({ x: '50%', y: this.landingTimePillY() })
          .markAnchor({ x: '50%', y: 0 })
          .zIndex(94)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      if (this.satPromptBannerVisible() && this.satPromptEvent !== undefined) {
        SatellitePassAlertCard({
          event: this.satPromptEvent,
          language: this.i18nLang,
          observerLat: this.observerLatLive,
          observerLon: this.observerLonLive,
          earthMapUri: this.stellariumFilesDir().length > 0 ? ('file://' + this.stellariumFilesDir() + '/stellarium/textures/earth_cmap.png') : '',
          liveViewActive: this.liveViewActiveEventId === this.satPromptEvent.id,
          cardWidth: this.satAlertCardWidth(),
          compactHeight: this.satAlertCardCompactHeight(),
          onTrackInSky: () => {
            const ev = this.satPromptEvent
            if (ev !== undefined) {
              this.trackSatellitePassEvent(ev)
            }
          },
          onToggleLiveView: () => {
            const ev = this.satPromptEvent
            if (ev === undefined) return
            if (this.liveViewActiveEventId === ev.id) {
              this.stopActiveLiveView()
            } else {
              this.startLiveViewForEvent(ev, false)
            }
          },
          onDismiss: () => {
            if (this.satPromptEvent !== undefined) {
              this.satPromptDismissedId = this.satPromptEvent.id
            }
            this.satPromptEvent = undefined
          }
        })
          .position({
            x: '50%',
            y: this.satAlertCardTopY()
          })
          .markAnchor({ x: '50%', y: 0 })
          .zIndex(93)
      }

      if (this.reentryPreviewState !== undefined && this.reentryPreviewState.active) {
        ReentryPlaybackHud({
          state: this.reentryPreviewState,
          language: this.i18nLang,
          vantageLabel: this.reentryVantageLabel,
          onTogglePlay: () => {
            const st = this.reentryPreviewState
            if (!st) return
            this.updateReentryPlayback(100, !st.playing, st.speed)
          },
          onSeek: (tSec: number) => {
            const st = this.reentryPreviewState
            if (!st) return
            this.updateReentryPlayback(tSec, st.playing, st.speed)
          },
          onCycleSpeed: () => {
            const st = this.reentryPreviewState
            if (!st) return
            const speeds: number[] = [1, 5, 10, 25]
            const idx = speeds.findIndex((s: number) => Math.abs(s - st.speed) < 0.5)
            const nextSpeed = speeds[(idx + 1) % speeds.length]
            this.updateReentryPlayback(100, st.playing, nextSpeed)
          },
          onToggleFollow: () => {
            const st = this.reentryPreviewState
            if (!st) return
            this.updateReentryPlayback(100, st.playing, st.speed, !st.followCapsule)
          },
          onOpenGlobe: () => {
            if (this.reentryActiveSim !== undefined) {
              this.reentryGlobeOpen = true
            }
          },
          onExit: () => { this.exitReentrySkyReplay() }
        })
          .position({ x: '50%', y: '100%' })
          .markAnchor({ x: '50%', y: '100%' })
          .translate({ y: -110 })
          .zIndex(95)
      }

      Column()
        .width(0).height(0)
        .bindContentCover($$this.reentryGlobeOpen, this.reentryGlobeModalBuilder(), {
          modalTransition: ModalTransition.DEFAULT
        })

      if (this.tools.skyTextureStatusVisible) {
        Row({ space: 8 }) {
          if (!this.tools.skyTextureStatusError) {
            LoadingProgress().width(16).height(16).color(this.hostSlots().spinner)
          }
          Text(this.tools.skyTextureStatusText)
            .fontSize(11).fontColor(this.hostSlots().textStrong).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.tools.skyTextureStatusError) {
            Button('重试')
              .height(28).fontSize(10).fontColor(this.hostSlots().textStrong)
              .backgroundColor(this.hostSlots().overlayButton).borderRadius(UI_RADIUS_PILL)
              .onClick(() => { this.skyTextureStatusCtl().retrySkyTextureStatus() })
          }
        }
          .height(38).padding({ left: 12, right: 10 })
          .backgroundColor(this.tools.skyTextureStatusError ? this.hostSlots().errorBg : this.hostSlots().panelGlassStrong)
          .backdropBlur(18).borderRadius(UI_RADIUS_PILL)
          .position({ x: 16, y: (this.isExpandedLayout || this.isFoldHoverLayout) ? 58 : 98 })
          .constraintSize({ maxWidth: Math.max(220, this.skyWidth - 32) })
          .zIndex(92).hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }

      if (this.locationMapFullscreen && !this.sessionToolStore.isObserverOverviewPoint()) {
        Stack() {
          LocationFullScreenMap({
            locationStore: this.locationStore,
          observerPlanet: this.sessionToolStore.observerPlanet,
          latitude: this.locationPickerStore.locationPickerLatitude,
          longitude: this.locationPickerStore.locationPickerLongitude,
          mapTexture: this.sessionToolStore.observerPlanetMapTexture(),
          mapAllowed: this.privacyNativeStartupAllowed && this.applicationInForeground && this.cachedPrivacyConsent,
          // The local globe needs no native engine or online map service; it
          // still follows the app's privacy consent, but not the native startup
          // gate that the online Petal map requires.
          localGlobeAllowed: this.applicationInForeground && this.cachedPrivacyConsent,
          expandedLayout: this.isExpandedLayout,
          dialogMode: this.isExpandedLayout,
          skyWidth: this.skyWidth,
          skyHeight: this.skyHeight,
          altitude: this.locationPickerStore.locationPickerAltitude,
          altitudeSource: this.locationPickerStore.locationSource,
          locationName: this.locationPickerStore.locationPickerName,
          locationPort: this.hostLocationPort,
          // Named surface sites for non-Earth bodies: show every offline place
          // as a labelled marker so it can be picked without the hierarchy tab.
          namedPlaces: this.sessionToolStore.observerPlanet === 'Earth'
            ? [] : this.locationPickerStore.planetPlaces(this.sessionToolStore.observerPlanet),
          placeLabel: (name: string) => this.locationPickerStore.hierarchyItemLabel(
            'city', name, this.sessionToolStore.observerPlanet),
          // 全屏选点标题/搜索占位/离线分区与「观测星球」下拉共用同一中文标签。
          planetLabel: (en: string) => this.sessionToolStore.observerPlanetLabel(en),
          contextOf: (item: LocSearchItem) => this.locationPickerStore.locationResultContext(item, this.sessionToolStore.observerPlanet),
          onPick: (latitude: number, longitude: number, altitude: number, name: string, source: string) => {
            this.locationPickerStore.locationPickerName = name
            this.locationPickerStore.locationPickerAltitude = Math.round(altitude)
            this.locationPickerStore.locationSource = source
            this.locationPickerStore.applyPickedCoordinates(latitude, longitude)
            // 平板/折叠屏弹窗保持打开，右侧星图即时更新；手机全屏仍自动返回。
            if (!this.isExpandedLayout) this.locationMapFullscreen = false
            // "选此点" now applies the observer immediately; previously it
            // only filled the draft and the user had to press Apply again.
            this.locationCtl().applyPickerLocation()
            if (source === 'gps' && this.sessionToolStore.observerPlanet === 'Earth') {
              this.locationCtl().enrichGpsPlaceName(latitude, longitude)
            }
            setTimeout(() => { this.scheduleSpacetimeCultureSuggest('location') }, 450)
          },
          onShare: (latitude: number, longitude: number, name: string) => {
            this.openLocationSharePanel(name, latitude, longitude)
          },
          onClose: () => { this.locationMapFullscreen = false }
        })
          .width('100%').height('100%')
        }
          .width(this.isExpandedLayout ? this.panelWidth : '100%')
          .height(this.isExpandedLayout ? this.expandedPanelUsableHeight() : '100%')
          .position(this.isExpandedLayout
            ? { x: expandedMainPanelLeft(this.EDGE_MARGIN, this.panelOffsetX), y: this.EDGE_MARGIN }
            : { x: 0, y: 0 })
          .borderRadius(this.isExpandedLayout ? 24 : 0)
          .clip(true)
          .id('location-map-overlay')
          .zIndex(200)
      }

      if (this.mapActionPickerOpen) {
        this.mapActionPicker()
      }

      if (this.skyCultureSuggestId.length > 0 && !this.locationMapFullscreen) {
        Row({ space: 8 }) {
          Text('✦').fontSize(12).fontColor(this.hostSlots().accent)
          Column({ space: 1 }) {
            Text('推荐「' + this.skyCultureSuggestName + '」')
              .fontSize(12).fontColor(this.hostSlots().text).fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.skyCultureSuggestReason)
              .fontSize(10).fontColor(this.hostSlots().sub).maxLines(1)
          }.layoutWeight(1)
          Button('切换')
            .fontSize(11).fontColor(this.hostSlots().onAccent).backgroundColor(this.hostSlots().accent)
            .borderRadius(UI_RADIUS_PILL).height(28).padding({ left: 12, right: 12 })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
            .onClick(() => {
              const targetId = this.skyCultureSuggestId
              const targetName = this.skyCultureSuggestName
              this.dismissSkyCultureSuggest()
              this.skyCultureCtl().selectSkyCulture(targetId)
              this.flashHint('已切换至「' + targetName + '」')
            })
          Button('×')
            .fontSize(13).fontColor(this.hostSlots().sub).backgroundColor(Color.Transparent)
            .width(26).height(26).padding(0)
            .onClick(() => { this.dismissSkyCultureSuggest() })
        }
        .width(this.skyCultureSuggestWidth())
        .padding({ left: 14, right: 10, top: 9, bottom: 9 })
        .backgroundColor(this.hostSlots().panelGlassStrong)
        .border({ width: 0.5, color: this.hostSlots().border })
        .borderRadius(UI_RADIUS_PILL)
        .shadow({ radius: 18, color: 'rgba(0,0,0,0.28)', offsetY: 6 })
        // 固定在普通提示（actionHint）下方 44 vp，不随提示出现/消失移动。
        .position({ x: this.skyCultureSuggestLeft(), y: this.topHintY() + 44 })
        .zIndex(140)
      }

      // 红光手电：纯红全屏叠层覆盖所有面板与 Dock，轻触任意位置关闭。
      // 使用 #FF0000（长波长）以尽量保护暗适应；提示与亮度滑块压低亮度，避免成为新的光源。
      if (this.redLightOn) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column({ space: 10 }) {
            Text(I18n.t('quick_red_light_hint'))
              .fontSize(12)
              .fontColor('rgba(40,0,0,0.72)')
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .backgroundColor('rgba(0,0,0,0.10)')
              .borderRadius(UI_RADIUS_PILL)
            Column({ space: 4 }) {
              Row() {
                Text(I18n.t('quick_red_light_brightness'))
                  .fontSize(11).fontColor('rgba(60,0,0,0.75)')
                Blank()
                Text(Math.round(this.redLightBrightness * 100).toString() + '%')
                  .fontSize(11).fontColor('rgba(60,0,0,0.75)')
              }
                .width('100%')
              Slider({ value: this.redLightBrightness, min: 0.05, max: 1, step: 0.01, style: SliderStyle.OutSet })
                .width('100%')
                .blockColor('rgba(90,0,0,0.85)')
                .trackColor('rgba(70,0,0,0.40)')
                .selectedColor('rgba(120,0,0,0.75)')
                .accessibilityText(I18n.t('quick_red_light_brightness'))
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.changeRedLightBrightness(value, mode)
                })
            }
              .width('78%')
              .constraintSize({ maxWidth: 340 })
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor('rgba(0,0,0,0.10)')
              .borderRadius(UI_RADIUS_PANEL)
              // 吞掉滑块卡片内的点按，避免拖完亮度顺手把红光关掉。
              .onClick(() => {})
          }
            .width('100%')
            .padding({ bottom: 30 })
            .alignItems(HorizontalAlign.Center)
        }
          .width('100%')
          .height('100%')
          .backgroundColor('#FF0000')
          .zIndex(400)
          .id('red-light-overlay')
          .onClick(() => { this.setRedLight(false) })
          .accessibilityText(I18n.t('quick_red_light_hint'))
      }

      // 观测记录分享卡：仅在分享渲染期间挂载（§16.2.9）。屏幕外定位避免截出透明图，
      // hitTestBehavior 关闭触摸，仅 componentSnapshot 按 id 取图。
      if (this.observingShareCardMounted) {
        ObservingShareCard({
          model: this.observingShareCard,
          onReady: (): void => { this.observingShareCardReady = true }
        })
          .width('1080px').height('2160px')
          // 屏幕外安全位置：不随设备宽度变化，宽屏/折叠屏也不会露出卡片（§16.1.5）。
          .position({ x: '100000px', y: 0 })
          .hitTestBehavior(HitTestMode.None)
          .zIndex(-1)
      }

    }
      .width('100%')
      .height('100%')
      .backgroundColor(AstroColors.windowBase)
      .onKeyEvent((event: KeyEvent): boolean => this.handleSkyKeyboard(event, true))
      .onAreaChange((oldArea: Area, newArea: Area) => {
        // 布局硬回调：稳定触发。冷启动期 ArkUI setTimeout 重试不可靠，
        // 这里借 onAreaChange 反复尝试把启动命令送到 Qt 线程。
        this.startupBridge().startupBridgeSync()
        this.skyWidth = Number(newArea.width) > 1 ? Number(newArea.width) : 1
        this.skyHeight = Number(newArea.height) > 1 ? Number(newArea.height) : 1
        this.refreshFoldState('onAreaChange')
        this.updateResponsiveLayout('onAreaChange')
        if (this.polarScopeStore.polarScopeVisible) this.polarScopeCtl().syncNativePolarScopeOverlay(true)
        if (this.isFoldTabletLayout) {
          this.panelWidth = Math.min(Math.max(this.skyWidth * 0.42, 300), 340)
        } else if (this.isExpandedLayout) {
          // Pad and 2-in-1 windows share the same panel. Extra-wide PC
          // canvases can use a little more room without covering the sky.
          const expandedPanelMax = this.isLargeDesktopCanvas() ? 520 : (this.skyWidth >= 1440 ? 480 : 420)
          this.panelWidth = Math.min(Math.max(this.skyWidth * 0.33, 340), expandedPanelMax)
        } else {
          this.panelWidth = Math.min(Math.max(this.skyWidth * 0.28, 280), 400)
        }
        // 首次布局即发布一次面板状态，保证 getUiPanelState 在用户还没开关过面板时也有可读值。
        this.publishUiPanelState()
      })
    }
  }

  // 收起当前页面按钮：把右侧浮动面板收回到左侧栏
  // 「更多」按钮：与搜索、时间、位置和图层共用同一主面板。

  // 音乐开关按钮（左侧栏底部）：开着时音符亮起，静音时变暗

  // 陀螺仪按钮（平板左侧栏，与手机端 compactQuickButton 共用 ic_gyro.svg）

  // 「地图与导航」大弹窗：仿系统“选择导航方式”面板。
  // 顶部两个能力卡片（规划路线/查看地点），下方按安装状态与支持矩阵列出地图应用。
  @Builder
  mapActionPicker() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor(this.hostSlots().isNight ? 'rgba(0,0,0,0.46)' : 'rgba(0,0,0,0.30)')
        .onClick(() => { this.mapActionPickerOpen = false })
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(I18n.t('loc_map_share_title'))
              .fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.hostSlots().textStrong)
            Text(this.mapActionName)
              .fontSize(11).fontColor(this.hostSlots().sub).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button('×').fontSize(20).fontColor(this.hostSlots().sub)
            .width(34).height(34).padding(0).backgroundColor(this.hostSlots().soft)
            .borderRadius(UI_RADIUS_PILL)
            .id('map-app-close')
            .onClick(() => { this.mapActionPickerOpen = false })
        }.width('100%').padding({ left: 4, right: 2, bottom: 2 })
        Row({ space: 8 }) {
          this.mapPickerCapability('route', $r('sys.symbol.map'), I18n.t('loc_map_route_plan'), false,
            () => { this.launchRoutePlanningSystemPanel() })
          this.mapPickerCapability('view', $r('sys.symbol.pin_fill'), I18n.t('loc_map_view_place'), true,
            () => {})
        }.width('100%')
        Row().width('100%').height(0.5).backgroundColor(this.hostSlots().border)
        if (this.mapViewApps().length === 0) {
          Text(I18n.t('loc_map_unavailable'))
            .fontSize(12).fontColor(this.hostSlots().sub).width('100%')
            .textAlign(TextAlign.Center).padding({ top: 18, bottom: 18 })
        } else {
          ForEach(this.mapViewApps(), (app: MapAppEntry) => {
            this.mapPickerAppRow(app)
          }, (app: MapAppEntry) => app.id)
        }
        Button(I18n.t('loc_cancel'))
          .fontSize(14).fontColor(this.hostSlots().text)
          .width('100%').height(44)
          .backgroundColor(this.hostSlots().softStrong)
          .borderRadius(UI_RADIUS_CONTROL)
          .margin({ top: 2 })
          .id('map-app-cancel')
          .onClick(() => { this.mapActionPickerOpen = false })
      }
        .width(this.isExpandedLayout ? 440 : '100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 18 })
        // 磨砂玻璃：强玻璃底色保证可读性，背景模糊只做质感，不大量透出底层内容。
        .backgroundColor(this.hostSlots().panelGlassStrong)
        .backdropBlur(36)
        .border({ width: 1, color: this.hostSlots().border })
        .borderRadius({
          topLeft: 28, topRight: 28,
          bottomLeft: this.isExpandedLayout ? 28 : 0,
          bottomRight: this.isExpandedLayout ? 28 : 0
        })
        .shadow({ radius: 26, color: 'rgba(0,0,0,0.34)', offsetY: -6 })
        .transition(TransitionEffect.OPACITY.animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })
          .combine(TransitionEffect.translate({ y: 24 }).animation({ duration: UI_OPTION_ANIMATION_MS, curve: Curve.EaseOut })))
    }
      .width('100%').height('100%')
      .zIndex(320)
  }

  @Builder
  mapPickerCapability(id: string, icon: Resource, label: string, selected: boolean, action: () => void) {
    Column({ space: 4 }) {
      SymbolGlyph(icon)
        .fontSize(22)
        // 600 字重让系统线形图标与 Dock/面板里的实心 SVG 图标粗细一致。
        .fontWeight(600)
        .fontColor([selected ? this.hostSlots().accent : this.hostSlots().sub])
      Text(label)
        .fontSize(12)
        .fontColor(selected ? this.hostSlots().textStrong : this.hostSlots().sub)
    }
      .layoutWeight(1).height(66)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(selected ? this.hostSlots().chipActiveBg : this.hostSlots().chipInactiveBg)
      .border({
        width: 1,
        color: selected ? this.hostSlots().chipActiveBorder : this.hostSlots().chipInactiveBorder
      })
      .borderRadius(UI_RADIUS_CONTROL)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .id('map-app-mode-' + id)
      .accessibilityText(label)
      .onClick(() => { action() })
  }

  @Builder
  mapPickerAppRow(app: MapAppEntry) {
    Row({ space: 14 }) {
      Stack() {
        SymbolGlyph(app.iconSymbol)
          .fontSize(22)
          .fontWeight(600)
          .fontColor([Color.White])
      }
        .width(40).height(40)
        .backgroundColor(app.iconColor)
        .borderRadius(10)
      Text(I18n.t(app.labelKey)).fontSize(15).fontColor(this.hostSlots().text).layoutWeight(1)
      Text('›').fontSize(18).fontColor(this.hostSlots().tertiary)
    }
      .width('100%').height(60).padding({ left: 10, right: 12 })
      .borderRadius(UI_RADIUS_CONTROL)
      .backgroundColor(this.hostSlots().soft)
      .clickEffect({ level: ClickEffectLevel.LIGHT })
      .id('map-app-' + app.id)
      .accessibilityText(I18n.t(app.labelKey))
      .onClick(() => { this.launchPlaceAction(app.id) })
  }

  // 平板/桌面浮动面板与手机底部面板：体内调用 this.panelContent()。
  // ArkUI 不能在子组件里调用宿主 @Builder（会整应用退出，，
  // 故二者是刻意的宿主薄 @Builder，不是遗漏（定论，复核仍然成立）。

  @Builder
  floatingPanel() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll(this.widePanelScroller) {
        Column() {
          Column() {
            this.panelContent()
          }
            .width('100%')
            .opacity(this.panelRouteOpacity)
            .translate({ x: this.panelRouteOffsetX, y: 0 })
        }
          .width('100%')
          .padding({ top: this.panelTopChromeHeight(false), left: 18, right: 18, bottom: 24 })
      // Keep the route host stable. Changing its id on every navigation makes
      // ArkUI replace the node and bypass the explicit out/swap/in animation.
      .id('panel-content-' + this.i18nLang)
      }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollable(ScrollDirection.Vertical)
        .id('panel-scroll-' + this.i18nLang)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          const offsetY = this.widePanelScroller.currentOffset().yOffset
          this.updatePanelScrollBlur(offsetY)
          this.recordPanelScrollOffset(offsetY)
        })
        .onScrollStart(() => { if (!this.panelScrolling) this.panelScrolling = true })
        .onScrollStop(() => {
          this.panelScrolling = false
          const offsetY = this.widePanelScroller.currentOffset().yOffset
          this.updatePanelScrollBlur(offsetY)
          this.recordPanelScrollOffset(offsetY)
          if (this.widePanelScroller.isAtEnd()) this.maybeAutoLoadCalendarMore()
        })
        .onReachEnd(() => { this.maybeAutoLoadCalendarMore() })
        .onAppear(() => { this.applyPanelScrollPosition(this.widePanelScroller) })

      // 华为 HarmonyOS 标题栏滚动渐进模糊层：内容上滑穿过标题栏下方时，柔和毛玻璃背板与极细底边随距离渐现。
      Stack({ alignContent: Alignment.Top }) {
        Column()
          .width('100%')
          .height('100%')
          .backdropBlur(this.panelScrollBlurProgress > 0.02 ? Math.round(this.panelScrollBlurProgress * 22) : 0)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [
              [this.hostSlots().panelGlassStrong, 0.0],
              [this.hostSlots().panelGlassStrong, 0.78],
              [Color.Transparent, 1.0]
            ]
          })
          .opacity(this.panelScrollBlurProgress)
          .hitTestBehavior(HitTestMode.None)

        Column() {
          // 平板/展开布局也用顶部抓手：快捷面板自下而上展开，上拉显示更多按钮。
          PanelHandle({ onDrag: (offsetY: number) => { this.updateExpandedPanelDrag(offsetY) }, onDragFinish: () => { this.settleExpandedPanelDrag() } })
          PanelHeader({
            title: panelTitleFor(this.activePanel, this.configTab, this.isExpandedLayout, this.timeStore.timePanelClockText(), this.quickPanelLocationLabel(), this.calendarStore.selectedEventId.length > 0), subtitle: this.timeStore.panelSubtitle(this.activePanel), canGoBack: this.canGoBackPanel(),
            routeOpacity: this.panelRouteOpacity, routeOffsetX: this.panelRouteOffsetX,
            headerActionLabel: this.panelHeaderActionLabel(),
            headerActionIcon: this.panelHeaderActionIcon(),
            headerActionAccent: this.activePanel === 'place',
            headerActionLoading: this.activePanel === 'place' && this.locationPickerStore.deviceLocating,
            titleAsButton: this.activePanel === 'quick',
            compactMargin: true,
            onBack: () => { this.handlePanelBackTap() },
            onClose: () => { this.closePanel(true); this.resetPanelIdle() },
            onHeaderAction: () => { this.handlePanelHeaderAction() },
            onTitleTap: () => { this.openSubPanel('place') }
          })
          Blank()
          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.hostSlots().border)
            .opacity(this.panelScrollBlurProgress * 0.65)
            .hitTestBehavior(HitTestMode.None)
        }
          .width('100%')
          .height('100%')
          .padding({ top: 18, left: 18, right: 18, bottom: 0 })
      }
        .width('100%')
        .height(this.panelTopChromeHeight(false))
        .zIndex(12)
    }
      .width(this.panelWidth)
      .height(this.activePanel === 'quick' ? this.quickPanelContentHeight() : this.expandedPanelHeight())
      .constraintSize({ maxHeight: this.activePanel === 'quick' ? this.quickPanelContentHeight() : this.expandedPanelHeight() })
      .backgroundColor(this.panelIdleGlass ? this.hostSlots().panelGlass : this.hostSlots().panelGlassStrong)
      .backdropBlur(this.panelChromeBusy() ? 0 : 30)
      .border({ width: 0.5, color: this.hostSlots().border })
      .borderRadius(UI_RADIUS_SHEET)
      .clip(true)
      .shadow({ radius: this.panelChromeBusy() ? 0 : 34, color: this.hostSlots().shadowSoft, offsetX: 0, offsetY: 18 })
      .onTouch((event: TouchEvent) => {
        this.notePanelTouch(event)
        this.handleTimeWheelTouch(event)
        this.handleQuickPanelTouch(event)
      })
      .onAxisEvent((event: AxisEvent) => {
        this.handleQuickPanelAxis(event)
      })
      .scale({ x: this.panelIdleOpacity < 1 ? 0.97 : 1.0, y: this.panelIdleOpacity < 1 ? 0.97 : 1.0 })
      .opacity(this.panelIdleOpacity * this.panelPresentationOpacity)
      .translate({ y: this.panelPresentationOffsetY })
      .animation({ duration: (this.panelChromeBusy() || this.panelTouching) ? 0 : 320, curve: curves.springMotion(0.46, 0.86) })
      .transition(TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.animation({ duration: 260, curve: curves.springMotion(0.46, 0.86) })
          .combine(TransitionEffect.translate({ x: -22, y: 0 }).animation({ duration: 320, curve: curves.springMotion(0.46, 0.86) })),
        TransitionEffect.OPACITY.animation({ duration: 190, curve: Curve.EaseIn })
          .combine(TransitionEffect.translate({ x: -14, y: 0 }).animation({ duration: 220, curve: Curve.EaseIn }))
      ))
  }

  @Builder
  compactPanel() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll(this.compactPanelScroller) {
        Column() {
          Column() {
            this.panelContent()
          }
            .width('100%')
            .opacity(this.panelRouteOpacity)
            .translate({ x: this.panelRouteOffsetX, y: 0 })
        }
          .width('100%')
          .padding({
            top: this.panelTopChromeHeight(true),
            left: this.compactPanelHorizontalPadding(),
            right: this.compactPanelHorizontalPadding(),
            bottom: this.compactPanelBottomPadding()
          })
          .id('panel-content-' + this.i18nLang)
      }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .id('panel-scroll-' + this.i18nLang)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          const offsetY = this.compactPanelScroller.currentOffset().yOffset
          this.updatePanelScrollBlur(offsetY)
          this.recordPanelScrollOffset(offsetY)
        })
        .onScrollStart(() => { if (!this.panelScrolling) this.panelScrolling = true })
        .onScrollStop(() => {
          this.panelScrolling = false
          const offsetY = this.compactPanelScroller.currentOffset().yOffset
          this.updatePanelScrollBlur(offsetY)
          this.recordPanelScrollOffset(offsetY)
          if (this.compactPanelScroller.isAtEnd()) this.maybeAutoLoadCalendarMore()
        })
        .onReachEnd(() => { this.maybeAutoLoadCalendarMore() })
        .onAppear(() => { this.applyPanelScrollPosition(this.compactPanelScroller) })

      // 紧凑态（手机/半折）同步启用华为标题栏渐进式动态模糊。
      Stack({ alignContent: Alignment.Top }) {
        Column()
          .width('100%')
          .height('100%')
          .backdropBlur(this.panelScrollBlurProgress > 0.02 ? Math.round(this.panelScrollBlurProgress * 22) : 0)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [
              [this.hostSlots().panelGlassStrong, 0.0],
              [this.hostSlots().panelGlassStrong, 0.78],
              [Color.Transparent, 1.0]
            ]
          })
          .opacity(this.panelScrollBlurProgress)
          .hitTestBehavior(HitTestMode.None)

        Column() {
          PanelHandle({ onDrag: (offsetY: number) => { this.updateCompactPanelDrag(offsetY) }, onDragFinish: () => { this.settleCompactPanelDrag() } })
          PanelHeader({
            title: panelTitleFor(this.activePanel, this.configTab, this.isExpandedLayout, this.timeStore.timePanelClockText(), this.quickPanelLocationLabel(), this.calendarStore.selectedEventId.length > 0), subtitle: this.timeStore.panelSubtitle(this.activePanel), canGoBack: this.canGoBackPanel(),
            routeOpacity: this.panelRouteOpacity, routeOffsetX: this.panelRouteOffsetX,
            headerActionLabel: this.panelHeaderActionLabel(),
            headerActionIcon: this.panelHeaderActionIcon(),
            headerActionAccent: this.activePanel === 'place',
            headerActionLoading: this.activePanel === 'place' && this.locationPickerStore.deviceLocating,
            titleAsButton: this.activePanel === 'quick',
            compactMargin: true,
            onBack: () => { this.handlePanelBackTap() },
            onClose: () => { this.closePanel(true); this.resetPanelIdle() },
            onHeaderAction: () => { this.handlePanelHeaderAction() },
            onTitleTap: () => { this.openSubPanel('place') }
          })
          Blank()
          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.hostSlots().border)
            .opacity(this.panelScrollBlurProgress * 0.65)
            .hitTestBehavior(HitTestMode.None)
        }
          .width('100%')
          .height('100%')
          .padding({
            top: 12,
            left: this.compactPanelHorizontalPadding(),
            right: this.compactPanelHorizontalPadding(),
            bottom: 0
          })
      }
        .width('100%')
        .height(this.panelTopChromeHeight(true))
        .zIndex(12)
    }
      .width(this.isFoldHoverLayout ? '64%' : '94%')
      .height(this.compactPanelHeight())
      .backgroundColor(this.panelIdleGlass ? this.hostSlots().panelGlass : this.hostSlots().panelGlassStrong)
      .backdropBlur(this.panelChromeBusy() ? 0 : 30)
      .border({ width: 0.5, color: this.hostSlots().border })
      .borderRadius(UI_RADIUS_SHEET)
      .clip(true)
      .shadow({ radius: this.panelChromeBusy() ? 0 : 30, color: this.hostSlots().shadowSoft, offsetX: 0, offsetY: 14 })
      .margin({ bottom: 10 })
      .hitTestBehavior(HitTestMode.Default)
      .onTouch((event: TouchEvent) => {
        this.notePanelTouch(event)
        this.handleTimeWheelTouch(event)
        this.handleQuickPanelTouch(event)
      })
      .onAxisEvent((event: AxisEvent) => {
        this.handleQuickPanelAxis(event)
      })
      .alignSelf(ItemAlign.Center)
      .scale({ x: this.panelIdleOpacity < 1 ? 0.98 : 1.0, y: this.panelIdleOpacity < 1 ? 0.98 : 1.0 })
      .opacity(this.panelIdleOpacity * this.panelPresentationOpacity)
      .translate({ y: this.panelPresentationOffsetY })
      .animation({ duration: (this.panelChromeBusy() || this.panelTouching) ? 0 : 320, curve: curves.springMotion(0.46, 0.86) })
  }

  @Builder
  panelContent() {
    if (this.activePanel === 'more') {
      MorePanel({
        actions: moreActions(),
        languageRevision: this.languageStore.languageRevision,
        startsSection: (item: ShellAction, index: number) => this.moreActionStartsSection(item, index),
        onOpenPanel: (panel: string) => { this.openSubPanel(panel) },
        onContentHeight: (height: number) => {
          if (Math.abs(height - this.morePanelContentHeight) > 0.5) this.morePanelContentHeight = height
        }
      })
    } else if (DEV_TOOLS_ENABLED && this.activePanel === 'devTools') {
      DevToolsPanel({
        sessionToolStore: this.sessionToolStore,
        onPoint: () => { this.pointAtSkyTest() },
        onSend: () => { this.gyroCtl().watchGyroSend() },
        onStart: () => { this.gyroCtl().watchGyroStart() },
        onStop: () => { this.gyroCtl().watchGyroStop() }
      })
    } else if (this.activePanel === 'observeHub') {
      HubActionList({
        actions: observingHubActions(), description: I18n.t('more_workspace_observing_desc'),
        languageRevision: this.languageStore.languageRevision,
        onOpenPanel: (panel: string) => { this.openSubPanel(panel) }
      })
    } else if (this.activePanel === 'dataHub') {
      HubActionList({
        actions: skyDataHubActions(), description: I18n.t('more_sky_data_desc'),
        languageRevision: this.languageStore.languageRevision,
        onOpenPanel: (panel: string) => { this.openSubPanel(panel) }
      })
    } else if (this.activePanel === 'automationHub') {
      HubActionList({
        actions: automationHubActions(), description: I18n.t('more_automation_desc'),
        languageRevision: this.languageStore.languageRevision,
        onOpenPanel: (panel: string) => { this.openSubPanel(panel) }
      })
    } else if (this.activePanel === 'object') {
      ObjectPanel({
        objectDetailStore: this.objectDetailStore,
        objectMediaStore: this.objectMediaStore,
        telescopeStore: this.telescopeStore,
        fullInspectorRequested: this.fullInspectorRequested,
        viewLock: this.viewSettingsStore.viewLock,
        speechStatus: this.guideStore.speechStatus,
        observingListStore: this.obsListStore,
        isPlannedModel: this.objectDetailStore.selectedDetailModel !== undefined && this.objectDetailStore.selectedDetailModel.state === 'planned',
        imageHeight: this.objectMediaStore.objectInspectorImageHeight(),
        iconName: this.objectDetailStore.objectInspectorIcon(),
        inlineModelSize: this.objectInspectorInlineModelSize(),
        modelReady: this.objectModelRendererCtl().modelReady(),
        modelRendering: this.objectModelRendererCtl().isRendering(),
        hasModelTexture: this.objectModelRendererCtl().hasTexture(),
        modelNotice: this.objectMediaStore.objectInspectorModelNotice(),
        warmupText: this.objectMediaStore.objectInspectorMediaWarmupText(),
        fallbackKind: objectInspectorFallbackVisualKind(this.objectDetailStore.selectedObjectType, this.objectDetailStore.selectedType),
        satVisible: this.objectDetailStore.selectedObjectIsArtificialSatellite(),
        tleEpoch: this.objectDetailStore.selectedSatelliteTleEpoch(),
        nameOf: (raw: string) => zhNameOf(raw),
        typeOf: (type: string) => zhType(type),
        statusOf: (en: string) => this.selectedStatusZh(en),
        displayValue: (key: string) => this.selectedDisplayValue(key),
        onChip: (id: string) => { this.timeCtl().handleChip(id) },
        onToggleObserving: () => { this.toggleSelectedObservingList() },
        onGotoReselect: () => { this.triggerAction('actionGoto_ReSelect_Last_Selected_Object') },
        onSpeak: () => { speakSelectedObject(this.commandPort(), { flashHint: (text: ResourceStr): void => this.flashHint(text), setSpeechStatus: (text: string): void => { this.guideStore.speechStatus = text } }) },
        onOpenMedia: () => { this.objectInspectorMediaCtl().openObjectInspectorMediaPreview() },
        onRetryMedia: () => { this.objectInspectorMediaCtl().retryObjectInspectorMedia() },
        onModelExpand: () => { this.objectModelRendererCtl().setObjectInspectorModelImmersive(true) },
        onModelTouch: (event: TouchEvent) => { this.objectModelRendererCtl().handleObjectInspectorModelTouch(event) },
        onLoadSatPasses: () => { this.objectDetailStore.loadSelectedSatellitePasses() },
        onJumpToPass: (pass: SatellitePass) => { this.jumpToSatellitePass(pass) },
        onJumpToCometTail: () => { this.jumpToCometBestTail() },
        onSelectComplexMember: (member: StationComplexMember) => { this.searchObject(member.name, '', 'object|Satellite|' + member.id) },
        onGoto: () => { this.telescopeCtl().lx200GotoSelected() },
        onSync: () => { this.telescopeCtl().lx200SyncSelected() },
        onAbort: () => { this.telescopeCtl().lx200Abort() }
      })
    } else if (this.activePanel === 'time') {
      // 不经参数传递，变化可正常触发重建）；面板首屏直接给时间转轴与时间控制按钮
      // Sky Guide 风格时间拖动滑块（-365天 ~ +365天）：置于面板最前，手机端打开即可直接拖动
      TimePanel({
        timeWheelStore: this.timeWheelStore,
        timeStore: this.timeStore,
        equationOfTimeStore: this.equationOfTimeStore,
        julianStore: this.julianStore,
        nightModeStore: this.nightModeStore,
        manualYear: this.timeStore.manualYear,
        manualMonth: this.timeStore.manualMonth,
        manualDay: this.timeStore.manualDay,
        manualHour: this.timeStore.manualHour,
        manualMinute: this.timeStore.manualMinute,
        onSelectUnit: (unit: string) => { this.wheel().selectUnit(unit) },
        onWheelRect: (x: number, y: number, width: number, height: number) => {
          this.timeWheelRectX = x
          this.timeWheelRectY = y
          this.timeWheelRectW = width
          this.timeWheelRectH = height
        },
        onChip: (id: string) => { this.timeCtl().handleChip(id) },
        onEquationToggle: (setting: string, enabled: boolean) => { this.ocularCtl().setEquationOfTime(setting, enabled) },
        onAdjustJulian: (scale: string, direction: number) => { this.julianStore.adjustJulianDate(scale, direction) },
        onApplyJulian: (scale: string) => { this.julianStore.applyJulianDateInput(scale) },
        onNightMode: (enabled: boolean) => { this.layerPresetStore.noteManualChange(); this.nightModeStore.applyNightMode(enabled, true) },
        onPickDate: (year: number, monthIndex: number, day: number) => {
          this.timeStore.manualYear = year; this.timeStore.manualMonth = monthIndex + 1; this.timeStore.manualDay = day
        },
        onPickTime: (hour: number, minute: number) => { this.timeStore.manualHour = hour; this.timeStore.manualMinute = minute },
        onApplyManual: () => {
          this.timeCtl().applyManualTime()
          const targetYear = this.timeStore.manualYear
          setTimeout(() => { this.scheduleSpacetimeCultureSuggest('time', targetYear) }, 500)
        },
        onResetManual: () => { this.timeCtl().syncManualTimeFromState(); this.flashHint(I18n.t('i0081')) },
        onSpeedBlockHeight: (height: number) => {
          if (Math.abs(height - this.timeSpeedBlockHeight) > 0.5) this.timeSpeedBlockHeight = height
        }
      })
    } else if (this.activePanel === 'place') {
      PlacePanel({
        locationPickerStore: this.locationPickerStore,
        locationStore: this.locationStore,
        sessionToolStore: this.sessionToolStore,
        atmosphereStore: this.atmosphereStore,
        locationText: this.locationText,
        coordinateText: this.coordinateText,
        altitudeText: this.altitudeText,
        expandedLayout: this.isExpandedLayout,
        skyWidth: this.skyWidth,
        fixedObserverPoint: this.sessionToolStore.isObserverOverviewPoint(),
        previewMapAllowed: this.privacyNativeStartupAllowed && this.applicationInForeground && this.cachedPrivacyConsent,
        mapSuspended: this.locationMapFullscreen,
        onOpenFullMap: () => { this.locationMapFullscreen = true },
        planetLabel: (en: string) => this.sessionToolStore.observerPlanetLabel(en),
        contextOf: (item: LocSearchItem) => this.locationPickerStore.locationResultContext(item, this.sessionToolStore.observerPlanet),
        onSearchLocations: (query: string) => { this.locationStore.searchLocations(query) },
        onInputFocus: () => { this.keyboardTextInputFocused = true },
        onInputBlur: () => { this.keyboardTextInputFocused = false },
        onPickSearchItem: (item: LocSearchItem) => { this.locationStore.selectSearchLocation(item) },
        onApply: () => {
          this.locationCtl().applyPickerLocation()
          setTimeout(() => { this.scheduleSpacetimeCultureSuggest('location') }, 450)
        },
        onSelectContinent: (c: string) => { this.locationCtl().selectContinent(c) },
        onSelectCountry: (c: string) => { this.locationCtl().selectCountry(c) },
        onSelectRegion: (r: string) => { this.locationCtl().selectRegion(r) },
        onSelectCity: (c: string) => {
          this.locationCtl().selectCityByName(c)
          setTimeout(() => { this.scheduleSpacetimeCultureSuggest('location') }, 550)
        },
        onSaveCurrent: () => { this.locationStore.saveCurrentLocation() },
        onApplyLocation: (name: string, lat: number, lon: number, alt: number, planet: string) => { this.locationCtl().setLocation(name, lat, lon, alt, planet) },
        onDeleteLocation: (key: string) => { this.locationStore.deleteSavedLocation(key) },
        onShareCurrent: () => {
          // 当前观测点以引擎回读的观测者坐标为准；pickerStore 可能仍是未应用的
          // 搜索/地图草稿，不能拿来当“当前位置”。
          this.openLocationSharePanel(I18n.t('m_current_location'),
            this.observerLatLive, this.observerLonLive)
        },
        onShareLocation: (name: string, lat: number, lon: number) => { this.openLocationSharePanel(name, lat, lon) },
        onSelectPlanet: (name: string) => { this.locationCtl().setObserverPlanet(name) },
        onApplyEnvironment: (pressure: number, temperature: number) => {
          this.astroCalcCtl().applyAtmosphere(pressure, temperature, this.atmosphereStore.atmoExtinction)
        },
        onLoadAtmosphere: () => { this.loadAtmosphereParams() },
        onRefreshTonight: () => { this.sessionToolStore.refreshTonight(true) },
        onJump: (jd: number, lock: string, title: string) => { this.gotoTonightEvent(jd, lock, title) }
      })
    } else if (this.activePanel === 'layers') {
      LayersPanel({
        layerStore: this.layerStore,
        layerViewStore: this.layerViewStore,
        presetStore: this.layerPresetStore,
        skyCultureViewStore: this.skyCultureViewStore,
        skyCultureSettingsStore: this.skyCultureSettingsStore,
        atmosphereStore: this.atmosphereStore,
        overlayStore: this.overlayStore,
        surveyStore: this.surveyStore,
        nightModeOn: this.nightModeStore.nightMode,
        observerLatitude: this.observerLatLive,
        observerLongitude: this.observerLonLive,
        observerAltitude: this.locationPickerStore.locationPickerAltitude,
        earthObserver: this.sessionToolStore.observerPlanet === 'Earth',
        viewTab: this.viewTab,
        expandedLayout: this.isExpandedLayout,
        foldTablet: this.isFoldTabletLayout,
        viewTabContentOpacity: this.viewTabContentOpacity,
        viewTabContentOffsetX: this.viewTabContentOffsetX,
        layerTabs: this.layerCtl().layerTabItems(),
        skyCultureArtStates: this.skyCultureArtStates,
        narrationParagraphs: this.skyCultureViewStore.skyCultureNarrationParagraphs(),
        previewMapAllowed: this.privacyNativeStartupAllowed && this.applicationInForeground && this.cachedPrivacyConsent,
        mapContext: this.skyCultureMapContext,
        onSelectTab: (id: number) => { this.switchViewTab(id) },
        onToggleLayer: (actionId: string, cmd: string, value: boolean) => { this.layerCtl().applyLayerSwitch(actionId, cmd, value) },
        onRefreshSurvey: () => { this.surveyCtl().loadSurveyState() },
        onSelectSpectral: (id: string) => { this.surveyCtl().setSpectralDataset(id) },
        onCloseSpectral: () => { this.surveyCtl().closeSpectralView() },
        onSetSkyDisplay: (setting: string, value: boolean | number) => {
          // 开启现实星等时立即收起星点亮度 HUD；亮度随后固定为 1.0×。
          if (setting === 'realisticStarVisibility' && value === true) {
            this.clearStarBrightnessHudTimer()
            this.starBrightnessHudVisible = false
            this.starBrightnessValue = 0.5
          }
          this.layerCtl().setSkyDisplaySetting(setting, value)
        },
        onLoadAtmosphere: () => { this.loadAtmosphereParams() },
        onStarMagLimit: (value: number) => { this.layerCtl().applyStarMagLimit(value) },
        onMilkyWayBright: (value: number) => { this.layerCtl().applyMilkyWayBright(value) },
        onAtmosphere: (pressure: number, temperature: number, extinction: number) => { this.astroCalcCtl().applyAtmosphere(pressure, temperature, extinction) },
        onSetOrbitFlag: (setting: string, enabled: boolean) => { this.layerCtl().setOrbitDisplayFlag(setting, enabled) },
        onSetOrbitThickness: (value: number) => { this.layerCtl().setOrbitDisplayThickness(value) },
        onSetOrbitColorStyle: (index: number) => { this.layerCtl().setOrbitColorStyle(index) },
        onLoadOrbitSettings: () => { this.layerViewStore.loadOrbitDisplaySettings() },
        onLoadDsoSettings: () => { this.layerViewStore.loadNebulaDisplaySettings() },
        onSetDsoSetting: (setting: string, value: boolean | number) => { this.layerCtl().setNebulaSetting(setting, value) },
        onSetDsoCatalogMask: (mask: number) => { this.layerCtl().setNebulaCatalogMask(mask) },
        onSetDsoTypeMask: (mask: number) => { this.layerCtl().setNebulaTypeMask(mask) },
        onSetTrailFlag: (setting: string, enabled: boolean) => { this.layerCtl().setTrailDisplayFlag(setting, enabled) },
        onSetTrailNumber: (setting: string, value: number) => { this.layerCtl().setTrailDisplayNumber(setting, value) },
        onLoadTrailSettings: () => { this.layerViewStore.loadTrailDisplaySettings() },
        onApplyTrailColor: () => { this.layerCtl().applyTrailColor() },
        onTriggerAction: (actionId: string) => { this.triggerAction(actionId) },
        onSetFovMarker: (setting: string, value: number) => { this.viewSettingsStore.setFovMarkerSetting(setting, value) },
        onToggleViewCoordinates: (visible: boolean) => { this.viewCoordinateCtl().setViewCoordinatesVisible(visible) },
        onSelectViewCoordinateFamily: (family: string) => { this.viewCoordinateCtl().setViewCoordinateFamily(family) },
        onSelectViewEquatorialEpoch: (epoch: string) => { this.viewCoordinateCtl().setViewEquatorialEpoch(epoch) },
        onToggleLandscapeAutoSelection: (enabled: boolean) => { this.layerCtl().setLandscapeAutoSelection(enabled) },
        onSetLandscapeFadeWithZoom: (isOn: boolean) => { this.layerCtl().setLandscapeFadeWithZoom(isOn) },
        onImportLandscape: () => { this.layerCtl().importLandscapeFile() },
        onSelectLandscape: (id: string, name: string) => { this.layerCtl().selectLandscape(id, name) },
        onChangeLandscapeTransparency: (val: number) => { this.layerCtl().changeLandscapeTransparency(val) },
        onLoadList: () => { this.skyCultureViewStore.loadSkyCultureList() },
        onSelectCulture: (id: string) => { this.skyCultureCtl().selectSkyCulture(id) },
        onRowArea: (id: string, area: Area) => { this.skyCultureCtl().handleSkyCultureRowArea(id, area) },
        onReloadList: () => { this.callInteractive('reloadSkyCulture', '', () => { this.skyCultureViewStore.loadSkyCultureList() }) },
        onSelectLabelMode: (target: string, index: number) => { this.skyCultureCtl().selectSkyCultureLabelMode(target, index) },
        onSetShortLabels: (enabled: boolean) => { this.skyCultureCtl().setSkyCultureShortLabels(enabled) },
        onSetCommonNames: (enabled: boolean) => { this.skyCultureCtl().setSkyCultureCommonNames(enabled) },
        onSetIsolation: (enabled: boolean) => { this.skyCultureCtl().setSkyCultureConstellationIsolation(enabled) },
        onSetSinglePick: (enabled: boolean) => { this.skyCultureCtl().setSkyCultureConstellationSinglePick(enabled) },
        onConstellationSelection: (actionId: string, hint: string) => { this.skyCultureCtl().applySkyCultureConstellationSelection(actionId, hint) },
        onSetStyleOption: (target: string, optionIndex: number, enabled: boolean) => { this.skyCultureCtl().setSkyCultureStyleOption(target, optionIndex, enabled) },
        getColorOptions: () => this.skyCultureColorOptions(),
        onSetVisualColor: (setting: string, color: string) => { this.skyCultureCtl().setSkyCultureVisualColor(setting, color) },
        onSetVisualSetting: (setting: string, value: number) => {
          if (setting === 'constellationArt3d' || setting === 'constellationLineCenterAnim') {
            this.layerPresetStore.noteManualChange()
          }
          this.skyCultureCtl().setSkyCultureVisualSetting(setting, value)
        },
        onSetDefault: () => { this.skyCultureCtl().setCurrentSkyCultureAsDefault() },
        onSyncTimeFollowTimer: () => { this.skyCultureCtl().syncSkyCultureTimeFollowTimer() },
        onRefreshSimulationYear: () => { this.skyCultureCtl().refreshSkyCultureSimulationYear(true) },
        onLoadTerritoryMap: () => { this.skyCultureSettingsStore.loadSkyCultureTerritoryMap() },
        onMapReady: () => { this.drawSkyCultureTerritoryMap() },
        onMapAreaChange: (width: number, height: number) => { this.skyCultureMapRenderWidth = width; this.skyCultureMapRenderHeight = height; this.drawSkyCultureTerritoryMap() },
        onLoadObserverInfo: (force: boolean) => { this.locationPickerStore.loadObserverInfo(force) },
        onArtDecodeError: (rawPath: string) => { this.skyCultureCtl().setSkyCultureArtStatus(rawPath, 'decodeFailed') },
        onOpenArtPreview: (art: SkyCultureArtItem) => { this.skyCultureCtl().openSkyCultureArtPreview(art) },
        onJumpToCultureYear: (year: number) => { this.jumpToSkyCultureYear(year) }
      })
    } else if (this.activePanel === 'quick') {
      QuickPanel({
        store: this.quickPanelStore,
        nightModeStore: this.nightModeStore,
        values: this.quickActionValues(),
        gyroActive: this.gyroStore.gyroscopeVisualEnabled(),
        arCameraActive: this.arStore.arCameraActive,
        arCameraStarting: this.arStore.arCameraStarting,
        cellSize: this.quickPanelGridCellSize(),
        dampProgress: this.quickDampProgress,
        candidateScroller: this.quickCandidateScroller,
        onToggle: (id: string, value: boolean) => { this.quickToggle(id, value) },
        onToggleExpand: () => { this.commitQuickExpandState(!this.quickPanelStore.expanded) },
        onToggleArCamera: () => {
          const willEnable = !this.arStore.arCameraActive
          void this.arCtl().toggleArCamera().then(() => {
            if (willEnable && this.arStore.arCameraActive) {
              this.closePanel()
            }
          })
        },
        onHint: (text: string) => { this.flashHint(text) }
      })
    } else if (this.activePanel === 'pointerCoordinates') {
      PointerCoordinatesPanel({
        store: this.overlayStore,
        onSetSetting: (setting: string, value: string) => { this.viewCoordinateCtl().setPointerCoordinates(setting, value) }
      })
    } else if (this.activePanel === 'commands') {
      CommandsPanel({
        commandStore: this.commandStore,
        onSearchTextChange: (value: string) => { this.commandStore.commandSearchText = value },
        onNameInputChange: (value: string) => { this.commandStore.commandNameInput = value; this.commandStore.commandPendingConfirmation = '' },
        onPayloadInputChange: (value: string) => { this.commandStore.commandPayloadInput = value },
        onSelectEntry: (item: CommandCatalogEntry) => { this.selectCommandEntry(item) },
        onRefreshCatalog: () => { this.commandStore.loadCommandCatalog() },
        onExecute: (force: boolean) => { this.executeCommandFromPanel(force) }
      })
    } else if (this.activePanel === 'settings_quick_legacy') {
      SettingsQuickLegacyPanel({
        gyroStore: this.gyroStore,
        nightModeStore: this.nightModeStore,
        telescopeStore: this.telescopeStore,
        viewSettingsStore: this.viewSettingsStore,
        liveMode: this.viewSettingsStore.liveMode,
        fovSliderValue: this.fovSliderValue,
        currentProjection: this.currentProjection,
        selectedLanguage: this.languageStore.selectedLanguage,
        skyCultureViewStore: this.skyCultureViewStore,
        satelliteCatalogHealth: this.satelliteStore.satelliteCatalogHealth,
        starCatalogHealth: this.catalogStore.starCatalogHealth,
        gyroSensitivityText: sensZh(this.gyroStore.gyroscopeSensitivityText),
        onToggleGyroscope: (v: boolean) => { this.gyroCtl().toggleGyroscope(v); this.flashHint(v ? I18n.t('s0719') : I18n.t('s0720')) },
        onRevoke: () => { this.confirmPrivacyRevocation() },
        onApplyLayerSwitch: (actionId: string, cmd: string, value: boolean) => { this.layerCtl().applyLayerSwitch(actionId, cmd, value) },
        onSpeedDown: () => { this.timeCtl().speedDown() },
        onTogglePause: () => { this.timeCtl().togglePause() },
        onSpeedUp: () => { this.timeCtl().speedUp() },
        onFovChange: (val: number) => { this.fovSliderValue = Math.round(val); this.changeFovBySlider(val) },
        onSetProjection: (name: string) => { this.viewSettingsStore.setProjection(name) },
        onSetLanguage: (lang: string) => { this.setLanguage(lang) },
        onSetSkyCulture: (name: string) => { this.skyCultureCtl().setSkyCulture(name) },
        onSetUnits: (metric: boolean) => { this.viewSettingsStore.useMetricUnits = metric; this.callInteractive('setConfigString', 'astronomy/flag_use_km_for_distance=' + metric, () => {}) },
        catalogHealthTextOf: (title: string, health: CatalogHealthEntry) => this.catalogHealthText(title, health),
        catalogHealthColorOf: (health: CatalogHealthEntry) => this.catalogHealthColor(health)
      })
    } else if (this.activePanel === 'search') {
      SearchPanel({
        store: this.searchStore,
        calendarStore: this.calendarStore,
        language: this.i18nLang,
        languageRevision: this.languageStore.languageRevision,
        visibilityLabel: this.searchStore.searchVisibilityLabel(),
        instrumentLabel: this.searchStore.searchInstrumentLabel(),
        categories: this.catalogStore.searchAllCategoryOptions(),
        categoryIconKey: this.catalogStore.searchCategoryIcon(this.searchStore.searchCategory),
        categoryLabel: this.catalogStore.searchCategoryLabel(this.searchStore.searchCategory),
        scroller: this.searchPanelScroller,
        onInput: (value: string) => { this.searchCtl().scheduleSuggestions(value.trim()) },
        onSubmit: (text: string) => {
          this.searchCtl().submitSearch(text)
        },
        onInputFocus: () => {
          // 聚焦搜索框时，天空键盘处理器让位给输入法。
          this.keyboardTextInputFocused = true
          // 手机上把候选结果留在软键盘之上；用户仍可把面板拖回 6/10 吸附点。
          if (!this.isExpandedLayout && !this.isFoldHoverLayout && this.compactPanelSnapRatio < 0.9) {
            this.getUIContext().animateTo({ duration: 260, curve: curves.springMotion(0.48, 0.90) }, () => {
              this.compactPanelSnapRatio = 0.9
              this.compactPanelDragOffsetY = 0
            })
            this.scheduleSelectedObjectForUiChange(300)
          }
        },
        onInputBlur: () => { this.keyboardTextInputFocused = false },
        onSetPage: (page: string) => { this.searchCtl().setSearchFilterPage(page) },
        onSelectCategory: (code: string) => { this.searchCtl().selectSearchFilterCategory(code) },
        onSelectVisibility: (filter: string) => { this.searchCtl().selectSearchVisibilityFilter(filter) },
        onSelectInstrument: (filter: string) => { this.searchCtl().selectSearchInstrumentFilter(filter) },
        suggestionSubtitle: (title: string, englishName: string) => { return this.searchStore.celestialSubtitle(title, englishName) },
        onSelectSuggestion: (item: SearchSug) => { this.searchCtl().selectSearchSuggestion(item) },
        iconFor: (item: NameItem) => { return this.catalogStore.categoryObjectIcon(item, this.searchStore.searchCategory) },
        categorySubtitle: (item: NameItem) => { return this.searchStore.categoryObservationSubtitle(item) },
        onOpenCategories: () => { this.searchCtl().setSearchFilterPage('categories') },
        onOpenFilters: () => { this.searchCtl().setSearchFilterPage('root') },
        onRetry: () => { this.searchStore.loadCategoryObjects(this.searchStore.searchCategory) },
        onLoadMore: () => { this.searchStore.loadMoreCategoryObjects() },
        onSelectCategoryObject: (item: NameItem) => {
          if (this.searchStore.searchCategory === 'constellation') {
            this.openConstellationGuide(item.name ?? '', this.searchStore.categoryModuleId)
          } else {
            this.searchObject(item.name ?? '', this.searchStore.categoryModuleId)
          }
        },
        onClearVisibility: () => { this.searchCtl().selectSearchVisibilityFilter('all') },
        onClearInstrument: () => { this.searchCtl().selectSearchInstrumentFilter('all') },
        onGoCoordinates: () => { this.goToCoordinates() },
        onOpenCalendar: () => { this.openCalendarFromSearch('') },
        onOpenCalendarEvent: (id: string) => { this.openCalendarFromSearch(id) }
      })
    } else if (this.activePanel === 'settings') {
      SettingsPanel({
        uiFontScaleMode: this.uiFontScaleMode,
        setUiFontScaleMode: (mode: string) => { this.setUiFontScaleMode(mode) },
        gyroStore: this.gyroStore,
        overlayStore: this.overlayStore,
        deltaTStore: this.deltaTStore,
        timeSettingsStore: this.timeSettingsStore,
        ephemerisStore: this.ephemerisStore,
        navigationStore: this.navigationStore,
        viewSettingsStore: this.viewSettingsStore,
        notificationStore: this.notificationStore,
        keyboardShortcutStore: this.keyboardShortcutStore,
        toolsStore: this.tools,
        remoteControlEnabled: this.remoteControlEnabled,
        remoteControlStatus: this.remoteControlStatus,
        remoteControlPort: this.remoteControlPort,
        remoteControlUrl: this.remoteControlUrl,
        remoteControlPassword: this.remoteControlPassword,
        remoteControlCors: this.remoteControlCors,
        onToggleRemoteControl: (enabled: boolean, port: string) => {
          this.remoteControlPort = port.length > 0 ? port : '8090'
          this.applyRemoteControl(enabled)
        },
        onRemotePortInput: (port: string) => { this.remoteControlPort = port },
        onRemotePasswordInput: (password: string) => { this.remoteControlPassword = password },
        onToggleRemoteCors: (enabled: boolean) => {
          this.remoteControlCors = enabled
          if (this.remoteControlEnabled) this.applyRemoteControl(true)
        },
        onRegenerateRemotePassword: () => {
          this.applyRemoteControl(this.remoteControlEnabled, true)
        },
        onApplyRemoteControl: () => {
          this.applyRemoteControl(true, false, '无线控制配置已生效')
        },
        onCopyRemoteText: (text: string, hint: string) => {
          copyTextToClipboard(this.hostPlatformPort, text, hint, { flashHint: (msg: ResourceStr): void => this.flashHint(msg) })
        },
        configTab: this.configTab,
        configTabContentOpacity: this.configTabContentOpacity,
        configTabContentOffsetX: this.configTabContentOffsetX,
        i18nLang: this.i18nLang,
        selectedLanguage: this.languageStore.selectedLanguage,
        isExpandedLayout: this.isExpandedLayout,
        informationMode: this.infoWindowStore.informationMode,
        informationSettingPending: this.infoWindowStore.informationSettingPending,
        currentProjection: this.currentProjection,
        configDitheringMode: this.viewSettingsStore.configDitheringMode,
        timeSettingsPending: this.timeSettingsPending,
        observationTimeText: this.timeStore.observationTimeText,
        pluginStore: this.pluginStore,
        fovText: this.fovText,
        informationMaskHas: (key: string) => { return this.infoWindowStore.informationMaskHas(key) },
        pluginMetaLine: (plugin: PluginItem) => { return this.pluginFeatureCtl().pluginMetaLine(plugin) },
        pluginFeatureDestination: (id: string) => { return this.pluginFeatureCtl().pluginFeatureDestination(id) },
        pluginFeatureIsActionable: (id: string) => { return this.pluginFeatureCtl().pluginFeatureIsActionable(id) },
        pluginFeatureActionLabel: (id: string) => { return this.pluginFeatureCtl().pluginFeatureActionLabel(id) },
        hasSelectedObject: () => { return this.objectDetailStore.hasSelectedObject() },
        selectConfigTab: (tabId: number) => { this.switchConfigTab(tabId) },
        onRequestScrollTop: () => { this.resetActivePanelScroll() },
        setLanguage: (lang: string) => { this.setLanguage(lang) },
        setEphemerisEnabled: (key: string, available: boolean, enabled: boolean) => { this.ephemerisStore.setEphemerisEnabled(key, available, enabled) },
        setDistanceUnit: (useMetric: boolean) => { this.viewSettingsStore.setDistanceUnit(useMetric) },
        setConfigurationDithering: (value: string) => { this.viewSettingsStore.setConfigurationDithering(value) },
        setDecimalDegreesCoords: (enabled: boolean) => { this.viewSettingsStore.setDecimalDegrees(enabled, this.viewSettingsStore.decimalDegreesOther) },
        setDecimalDegreesOther: (enabled: boolean) => { this.viewSettingsStore.setDecimalDegrees(this.viewSettingsStore.decimalDegreesCoords, enabled) },
        setProjection: (name: string) => { this.viewSettingsStore.setProjection(name) },
        saveAppSettings: () => { this.saveAppSettings() },
        flashHint: (text: ResourceStr) => { this.flashHint(text) },
        restoreCoreDefaults: () => { this.tools.restoreCoreDefaults() },
        saveCurrentViewAsStartup: () => { this.startupBridge().saveCurrentViewAsStartup() },
        setViewLockState: (enabled: boolean) => { this.layerCtl().setViewLockState(enabled) },
        setNavigationBoolean: (setting: string, enabled: boolean) => { this.navigationStore.setNavigationBoolean(setting, enabled) },
        setNavigationMaxFov: (value: number) => { this.navigationStore.setNavigationMaxFov(value) },
        selectSettingsChoice: (group: string, value: string) => { this.selectSettingsChoice(group, value) },
        setStartupTimeSetting: (key: string, value: string) => { this.timeCtl().setStartupTimeSetting(key, value) },
        setInformationField: (key: string, enabled: boolean) => { this.infoWindowStore.setInformationField(key, enabled) },
        toggleGyroscope: (enabled: boolean) => { this.gyroCtl().toggleGyroscope(enabled) },
        confirmPrivacyRevocation: () => { this.confirmPrivacyRevocation() },
        requestNotificationAccess: () => { this.notificationCtl().requestAccess() },
        openAstronomyCalendar: () => this.openSubPanel('calendar'),
        refreshReminders: () => this.notificationCtl().refreshStatus(),
        previewReminder: (item: AstronomyReminderItem) => this.previewReminderLanding(item),
        cancelReminder: (id: number) => this.notificationCtl().cancelReminder(id),
        hapticEnabled: this.hapticEnabled,
        hapticAvailable: this.hapticAvailable,
        hapticFailed: this.hapticFailed,
        hapticBusy: this.hapticBusy,
        hapticErrorCode: this.hapticErrorCode,
        hapticSystemFeedback: this.hapticSystemFeedback,
        hapticIntensity: this.hapticIntensity,
        setHapticEnabled: (enabled: boolean) => { void this.changeHapticEnabled(enabled) },
        setHapticIntensity: (value: number, commit: boolean) => { void this.changeHapticIntensity(value, commit) },
        openSystemHapticSettings: () => { this.openSystemHapticSettings() },
        previewHaptic: () => { this.previewHaptic() },
        scheduleNextSolarTermReminder: () => { this.notificationCtl().scheduleNextSolarTerm() },
        scheduleNextMoonPhaseReminder: () => { this.notificationCtl().scheduleNextMoonPhase() },
        scheduleNextMeteorReminder: () => { this.notificationCtl().scheduleNextMeteorShower() },
        scheduleCountdownReminder: (minutes: number) => { this.notificationCtl().scheduleCountdown(minutes) },
        scheduleCalendarReminder: (timestamp: number) => { this.notificationCtl().scheduleAtDateTime(timestamp) },
        scheduleDailyAlarmReminder: (hour: number, minute: number) => { this.notificationCtl().scheduleDailyAlarm(hour, minute) },
        pushTokenText: this.pushTokenText,
        liveViewActiveTitle: this.liveViewActiveTitle,
        liveViewStatusText: this.liveViewStatusText,
        fetchPushToken: () => {
          PushTokenFetcher.getToken().then((r: PushTokenResult) => {
            this.pushTokenText = r.ok ? (r.token ?? '') : ('失败 ' + (r.code ?? 0) + ' ' + (r.error ?? ''))
          })
        },
        startSatLiveView: () => { this.startBestSatelliteLiveView() },
        startDarkAdaptLiveView: () => { this.startDarkAdaptLiveView() },
        stopLiveView: () => { this.stopActiveLiveView() },
        previewSatPassCard: () => { this.previewSatellitePassAlertCard() },
        toggleAstronomyEvents: (v: boolean) => { void this.changeSubscriptionFromUi('astronomy', v) },
        toggleSatellitePass: (v: boolean) => { void this.changeSubscriptionFromUi('satellite', v) },
        toggleDigest: (v: boolean) => { this.notificationStore.digestEnabled = v },
        toggleNotificationTopic: (topic: NotificationTopicId, v: boolean) => { this.notificationCtl().setTopicEnabled(topic, v) },
        toggleInAppSatellitePassAlert: (v: boolean) => {
          this.notificationCtl().setInAppSatellitePassAlertEnabled(v)
          this.refreshUpcomingSatellitePassPrompt()
        },
        toggleNotificationHighlightOnly: (v: boolean) => { this.notificationCtl().setSubscriptionHighlightOnly(v) },
        applyNotificationPreset: (presetId: SubscriptionPresetId) => { this.notificationCtl().applySubscriptionPreset(presetId) },
        setNotificationTimingMode: (mode: string) => { this.notificationCtl().setTimingMode(mode) },
        setNotificationRegionId: (regionId: string) => { this.notificationCtl().setRegionId(regionId) },
        setPassLeadMinutes: (minutes: number) => { this.notificationCtl().setPassLeadMinutes(minutes) },
        openWidgetStudio: () => { this.openSubPanel('widgets') },
        followLocationName: this.locationPickerStore.locationPickerName,
        toggleNotificationDnd: (v: boolean) => { this.notificationStore.dndEnabled = v; this.notificationCtl().persistPreferences() },
        toggleNotificationDndSatelliteOnly: (v: boolean) => { this.notificationCtl().setDndSatelliteOnly(v) },
        setNotificationDndStart: (m: number) => { this.notificationStore.dndStartMinutes = m; this.notificationCtl().persistPreferences() },
        setNotificationDndEnd: (m: number) => { this.notificationStore.dndEndMinutes = m; this.notificationCtl().persistPreferences() },
        changePassLead: (d: number) => {
          const next = this.notificationStore.passLeadMinutes + d
          this.notificationStore.passLeadMinutes = Math.min(60, Math.max(0, next))
          this.notificationCtl().persistPreferences()
        },
        clearAstronomyReminders: () => { this.notificationCtl().clearReminders() },
        keyboardShortcutQueryChange: (value: string) => { this.keyboardShortcutStore.keyboardShortcutQuery = value; this.keyboardShortcutCtl().load() },
        keyboardShortcutSelectChange: (item: KeyboardShortcutItem) => { this.keyboardShortcutCtl().select(item) },
        keyboardShortcutPrimaryChange: (value: string) => { this.keyboardShortcutStore.keyboardShortcutPrimary = value },
        keyboardShortcutAlternateChange: (value: string) => { this.keyboardShortcutStore.keyboardShortcutAlternate = value },
        keyboardShortcutSaveChange: () => { this.keyboardShortcutCtl().save() },
        keyboardShortcutResetSelectedChange: () => { this.keyboardShortcutCtl().resetSelected() },
        keyboardShortcutResetAllChange: () => { this.keyboardShortcutCtl().resetAll() },
        loadPluginList: () => { this.pluginStore.loadPluginList() },
        openPluginFeature: (id: string) => { this.pluginFeatureCtl().openPluginFeature(id) },
        triggerAction: (actionId: string) => { this.triggerAction(actionId) },
        moveToSelectedObject: () => { this.moveToSelectedObject() },
        onOpenLayersSky: () => { this.viewTab = 0; this.openSubPanel('layers') },
        openExternalUrl: (url: string) => { this.openExternalUrl(url) },
        refreshNotificationStatus: () => { void this.notificationCtl().refreshStatus() },
        flashPermissionHint: (text: string) => { this.flashHint(text) }
      })
    } else if (this.activePanel === 'calendar') {
      AstronomyCalendarPanel({
        calendarStore: this.calendarStore,
        language: this.i18nLang,
        panelFontSize: this.isExpandedLayout ? 16 : 14,
        textColor: this.hostSlots().text, secondaryColor: this.hostSlots().sub,
        accentColor: this.hostSlots().accent, cardColor: this.hostSlots().softStrong,
        followLocationName: this.locationPickerStore.locationPickerName,
        remindedEventIds: this.notificationStore.remindedEventIds,
        notificationTimingMode: this.notificationStore.timingMode,
        notificationPassLeadMinutes: this.notificationStore.passLeadMinutes,
        observerLatitude: this.observerLatLive,
        observerLongitude: this.observerLonLive,
        bortleScale: this.layerViewStore.bortleScale,
        earthMapUri: this.stellariumFilesDir().length > 0 ? ('file://' + this.stellariumFilesDir() + '/stellarium/textures/earth_cmap.png') : '',
        onlineMapAllowed: this.privacyNativeStartupAllowed && this.applicationInForeground && this.cachedPrivacyConsent,
        activeLiveViewEventId: this.liveViewActiveEventId,
        liveViewStatusText: this.liveViewStatusText,
        remoteFeedStatus: this.remoteCalendarFeedStatus,
        remoteFeedSyncing: this.remoteCalendarFeedSyncing,
        host: {
          previousMonth: () => this.calendarCtl().previousMonth(),
          nextMonth: () => this.calendarCtl().nextMonth(),
          selectDay: (day: number) => this.calendarCtl().selectDay(day),
          selectEvent: (id: string) => {
            this.calendarDetailOpenedDirectly = false
            this.captureCurrentPanelScroll()
            this.calendarCtl().selectEvent(id)
            this.restoreScrollKeyAsync('calendar:detail:' + id, 0)
          },
          showMonthEvents: () => {
            this.captureCurrentPanelScroll()
            this.calendarCtl().showMonthEvents()
            this.restoreScrollKeyAsync('calendar:list', 32)
          },
          viewSky: (id: string) => this.calendarCtl().viewSky(id),
          remind: (id: string) => this.calendarCtl().remind(id),
          reload: () => this.calendarCtl().reload(),
          loadMore: () => this.calendarCtl().loadMore(),
          toggleCategory: (category: string) => this.calendarCtl().toggleCategory(category),
          setSatelliteSubFilter: (mode: string) => this.calendarCtl().setSatelliteSubFilter(mode),
          setHighlightOnly: (enabled: boolean) => this.calendarCtl().setHighlightOnly(enabled),
          setSearchQuery: (query: string) => this.calendarCtl().setSearchQuery(query),
          applyQuickPreset: (presetId: string) => this.calendarCtl().applyQuickPreset(presetId),
          setRegionId: (regionId: string) => this.calendarCtl().setRegionId(regionId),
          subscribeCurrentFilter: () => {
            const mapping = calendarFilterToSubscriptionMapping(this.calendarStore.filterState(), this.calendarStore.observerPlanet)
            this.notificationCtl().subscribeFromCalendarFilter(mapping, this.calendarStore.regionId)
          },
          clearFilters: () => this.calendarCtl().clearFilters(),
          goToCurrentMonth: () => this.calendarCtl().goToCurrentMonth(),
          startLiveView: (event: AstronomyCalendarEvent) => { this.startLiveViewForEvent(event, false) },
          stopLiveView: () => { this.stopActiveLiveView() },
          syncRemoteFeed: () => { this.syncRemoteCalendarFeed(true) },
          queryEclipseAtLocation: (kind: 'solar' | 'lunar', jd: number, lat: number, lon: number): Promise<EclipseLocalProbeResult | undefined> => {
            return this.queryEclipseAtLocation(kind, jd, lat, lon)
          },
          describePlace: (lat: number, lon: number): string => {
            const m = this.locationStore.describePointFast(lat, lon)
            return m.found ? m.label : ''
          },
          simulateEclipseAtLocation: (lat: number, lon: number, label: string, jd: number, target: string, isSolar: boolean): void => {
            this.simulateEclipseAtLocation(lat, lon, label, jd, target, isSolar)
          },
          queryMeteorShowerForecast: (
            showerCode: string,
            peakJD: number,
            lat: number,
            lon: number,
            bortle: number
          ): Promise<MeteorShowerForecastResult | undefined> => {
            return this.queryMeteorShowerForecast(showerCode, peakJD, lat, lon, bortle)
          },
          jumpToMeteorTime: (jd: number, showerCode: string, targetName: string): void => {
            this.jumpToMeteorTime(jd, showerCode, targetName)
          },
          rocketSimHost: {
            loadCatalog: (onDone: (catalog: RocketCatalogData | undefined) => void) => {
              this.commandPort().requestLongRunning('getRocketLaunchCatalog', '', (resp: StellariumBridgeResponse) => {
                const raw = resp as Object as RocketCatalogData
                onDone(raw && raw.ok === true ? raw : undefined)
              }, () => { onDone(undefined) }, undefined, 160)
            },
            runSimulation: (req: RocketSimulationRequest, onDone: (sim: RocketSimulationData | undefined) => void) => {
              this.commandPort().requestLongRunning('simulateRocketLaunch', JSON.stringify(req), (resp: StellariumBridgeResponse) => {
                const raw = resp as Object as RocketSimulationData
                onDone(raw && raw.ok === true ? raw : undefined)
              }, () => { onDone(undefined) }, undefined, 160)
            },
            previewInSky: (sim: RocketSimulationData) => {
              // Activate preview in RocketLaunchMgr, jump sky time to launch T0 + peak visibility,
              // and slew camera straight to rocket azimuth & elevation
              const previewReq: RocketSimulationRequest = {
                siteId: sim.site.id,
                vehicleId: sim.vehicle.id,
                launchTimeUtc: sim.launchTimeUtc,
                azimuthDeg: sim.launchAzimuthDeg,
                timeOffsetMin: 0,
                dispersionSamples: 0,
                includeFullTrack: false,
                activatePreview: true,
                autoPlay: true,
                speed: 5
              }
              this.commandPort().fire('simulateRocketLaunch', JSON.stringify(previewReq))
              const jumpSec = sim.summary.peakPlumeSec > 0 ? sim.summary.peakPlumeSec : (sim.summary.maxAltSec > 0 ? sim.summary.maxAltSec : 60)
              const targetJd = sim.launchJd + jumpSec / 86400.0
              const targetAz = sim.summary.peakPlumeSec > 0 ? sim.summary.peakPlumeAzDeg : sim.summary.maxAltAzDeg
              const targetAlt = Math.max(8, Math.min(75, sim.summary.peakPlumeSec > 0 ? sim.summary.peakPlumeAltDeg : Math.max(15, sim.summary.maxAltDeg)))
              this.closePanel()
              this.callInteractive('setJD', targetJd.toString(), () => {
                this.refreshDockClock()
                this.syncSimulatedDateLabel(targetJd)
                if (!this.gyroStore.gyroscopeEnabled) {
                  this.callNativeFire('moveToAltAz', `${targetAz.toFixed(1)}|${targetAlt.toFixed(1)}|0.9`)
                }
                this.refreshState()
              })
            }
          },
          reentrySimHost: {
            loadCatalog: (onDone: (catalog: ReentryCatalogData | undefined) => void) => {
              this.commandPort().requestLongRunning('getReentryCatalog', '', (resp: StellariumBridgeResponse) => {
                const raw = resp as Object as ReentryCatalogData
                onDone(raw && raw.ok === true ? raw : undefined)
              }, () => { onDone(undefined) }, undefined, 160)
            },
            runSimulation: (req: ReentrySimulationRequest, onDone: (sim: ReentrySimulationData | undefined) => void) => {
              this.commandPort().requestLongRunning('simulateSpacecraftReentry', JSON.stringify(req), (resp: StellariumBridgeResponse) => {
                const raw = resp as Object as ReentrySimulationData
                onDone(raw && raw.ok === true ? raw : undefined)
              }, () => { onDone(undefined) }, undefined, 160)
            },
            previewInSky: (sim: ReentrySimulationData, useBestVantage: boolean) => {
              this.startReentrySkyReplay(sim, useBestVantage)
            }
          }
        }
      })
    } else if (WIDGETS_FEATURE_ENABLED && this.activePanel === 'widgets') {
      WidgetStudioPanel({
        language: this.i18nLang,
        followLocationName: this.locationPickerStore.locationPickerName,
        remindedCount: this.notificationStore.astronomyReminderCount,
        onSyncAllWidgets: () => { this.scheduleCardSnapshotSync(100) },
        onOpenNotifications: () => {
          this.configTab = -1
          this.openSubPanel('settings')
        },
        onFlashHint: (msg: string) => { this.flashHint(msg) }
      })
    } else if (this.activePanel === 'astro') {
      AstroPanel({
        store: this.astroStore,
        wutStore: this.wutStore,
        objectDetailStore: this.objectDetailStore,
        sessionToolStore: this.sessionToolStore,
        scroller: this.astroPanelScroller,
        host: {
          almanacHoursLabel: (key: string) => this.astroStore.almanacHoursLabel(key),
          altAzMaxLabel: () => this.astroStore.altAzMaxLabel(),
          altAzMidpointLabel: () => this.astroStore.altAzMidpointLabel(),
          altAzNowLabel: () => this.astroStore.altAzNowLabel(),
          altAzRangeLabel: () => this.astroStore.altAzRangeLabel(),
          altAzVisibleHours: () => this.astroStore.altAzVisibleHours(),
          altBarHeight: (alt: number | undefined) => this.astroStore.altBarHeight(alt),
          altBarWidth: () => this.astroStore.altBarWidth(),
          altCurveSegmentWidth: () => this.astroStore.altCurveSegmentWidth(),
          altitudeCurveColor: (altitude: number | undefined, color: ResourceColor) => this.astroStore.altitudeCurveColor(altitude, color),
          annualBarHeight: (altitude: number | undefined) => this.astroStore.annualBarHeight(altitude),
          annualBarWidth: () => this.astroStore.annualBarWidth(),
          annualMaxLabel: () => this.astroStore.annualMaxLabel(),
          astroNeedsSelectedObject: () => this.astroStore.astroNeedsSelectedObject(),
          azimuthNowLabel: () => this.astroStore.azimuthNowLabel(),
          callNative: (name: string, payload?: string) => { this.callNative(name, payload) },
          celestialPositionSubtitle: (position: CelestialPosition) => this.celestialPositionSubtitle(position),
          celestialPositionTitle: (position: CelestialPosition) => celestialTitle(position.name, position.englishName),
          chooseEclipseStartDate: () => { this.astroCalcCtl().chooseEclipseStartDate() },
          chooseEphemerisStartDate: () => { this.astroCalcCtl().chooseEphemerisStartDate() },
          chooseGraphStartDate: () => { this.astroCalcCtl().chooseGraphStartDate() },
          chooseRtsCalendarStartDate: () => { this.astroCalcCtl().chooseRtsCalendarStartDate() },
          eclipseStartOptionLabel: (offsetDays: number) => this.astroStore.eclipseStartOptionLabel(offsetDays),
          ephemerisStartOptionLabel: (offsetDays: number) => this.ephemerisStore.ephemerisStartOptionLabel(offsetDays),
          exportCurrentAstroCsv: () => this.astroCalcCtl().exportCurrentAstroCsv(),
          filteredEclipses: () => this.astroStore.filteredEclipses(),
          fmtClock: (s: string | undefined) => this.astroCalcCtl().fmtClock(s),
          fmtDateTime: (s: string | undefined) => this.astroCalcCtl().fmtDateTime(s),
          fmtEphemerisDate: (s: string | undefined) => this.astroCalcCtl().fmtEphemerisDate(s),
          fmtNum: (v: number | undefined, digits: number, suffix: string) => this.astroCalcCtl().fmtNum(v, digits, suffix),
          graphCustomStartLabel: () => this.astroStore.graphCustomStartLabel(),
          graphTargetLabel: () => this.astroStore.graphTargetLabel(),
          hasSelectedObject: () => this.objectDetailStore.hasSelectedObject(),
          hecPointColor: (position: HeliocentricPosition) => hecPointColor(position, accentForNightMode(this.nightModeStore.nightMode)),
          hecPointLeft: (position: HeliocentricPosition) => hecPointLeft(position),
          hecPointTop: (position: HeliocentricPosition) => hecPointTop(position),
          hecTitle: (position: HeliocentricPosition) => celestialTitle(position.name, position.englishName),
          jdToDateStr: (jd: string) => this.jdToDateStr(jd),
          jumpToAlmanacSeason: (event: SeasonEvent) => { this.astroCalcCtl().jumpToAlmanacSeason(event) },
          jumpToEphemerisRow: (row: EphemerisRow) => { this.astroCalcCtl().jumpToEphemerisRow(row) },
          jumpToJdSmooth: (jd: number, label: string) => { this.astroCalcCtl().jumpToJdSmooth(jd, label) },
          jumpToMoonPhase: (item: MoonPhaseItem) => { this.astroCalcCtl().jumpToMoonPhase(item) },
          jumpToObservabilityDay: (day: ObservabilityDay) => { this.astroCalcCtl().jumpToObservabilityDay(day) },
          jumpToPhenomenon: (item: PhenomenonItem) => { this.astroCalcCtl().jumpToPhenomenon(item) },
          jumpToRts: (key: string) => { this.astroCalcCtl().jumpToRts(key) },
          jumpToRtsCalendar: (day: RtsCalendarDay) => { this.astroCalcCtl().jumpToRtsCalendar(day) },
          jumpToWutTarget: (target: WutTarget) => { this.astroCalcCtl().jumpToWutTarget(target) },
          loadAlmanac: () => { this.astroCalcCtl().loadAlmanac() },
          loadAltAzCurve: () => { this.astroCalcCtl().loadAltAzCurve() },
          loadAnnualElevation: () => { this.astroCalcCtl().loadAnnualElevation() },
          loadCelestialPositions: () => { this.astroCalcCtl().loadCelestialPositions() },
          loadEclipses: () => { this.astroCalcCtl().loadEclipses() },
          loadEphemeris: () => { this.astroCalcCtl().loadEphemeris() },
          loadHeliocentricPositions: () => { this.astroCalcCtl().loadHeliocentricPositions() },
          loadLunarElongation: () => { this.astroCalcCtl().loadLunarElongation() },
          loadMoonPhases: () => { this.astroCalcCtl().loadMoonPhases() },
          loadObservabilityCalendar: () => { this.astroCalcCtl().loadObservabilityCalendar() },
          loadPhenomena: () => { this.astroCalcCtl().loadPhenomena() },
          loadPlanetCalc: () => { this.astroCalcCtl().loadPlanetCalc() },
          loadPlanetPairDistance: () => { this.astroCalcCtl().loadPlanetPairDistance() },
          loadPlanetPositions: () => { this.astroCalcCtl().loadPlanetPositions() },
          loadPlanetTimeSeries: () => { this.astroCalcCtl().loadPlanetTimeSeries() },
          loadPlanetaryTransits: () => { this.astroCalcCtl().loadPlanetaryTransits() },
          loadRTS: () => { this.astroCalcCtl().loadRTS() },
          loadRtsCalendar: () => { this.astroCalcCtl().loadRtsCalendar() },
          loadTonightAstro: () => { this.astroCalcCtl().loadTonightAstro() },
          loadWutTargets: () => { this.wutStore.loadWutTargets() },
          lunarElongationBarWidth: () => this.astroStore.lunarElongationBarWidth(),
          lunarElongationClosestLabel: () => this.astroStore.lunarElongationClosestLabel(),
          lunarElongationLineTop: () => this.astroStore.lunarElongationLineTop(),
          lunarElongationNowLabel: () => this.astroStore.lunarElongationNowLabel(),
          markRtsCalendarForRegeneration: () => { this.astroCalcCtl().markRtsCalendarForRegeneration() },
          onScrollY: (offsetY: number) => {
            const outer = (this.isExpandedLayout ? this.widePanelScroller : this.compactPanelScroller).currentOffset().yOffset
            this.updatePanelScrollBlur(Math.max(outer, offsetY))
          },
          openAstroTargetPicker: () => { this.astroCalcCtl().openAstroTargetPicker() },
          openEphemerisTargetPicker: () => { this.astroCalcCtl().openEphemerisTargetPicker() },
          openGraphTargetPicker: () => { this.astroCalcCtl().openGraphTargetPicker() },
          openRtsTargetPicker: () => { this.astroCalcCtl().openRtsTargetPicker() },
          phenomenaBodyName: (body: string) => this.astroStore.phenomenaBodyName(body),
          planetPairBarWidth: () => this.astroStore.planetPairBarWidth(),
          planetPairCurrentIndex: () => this.astroStore.planetPairCurrentIndex(),
          planetPairSegmentWidth: () => this.astroStore.planetPairSegmentWidth(),
          planetTimeSeriesBarWidth: () => this.astroStore.planetTimeSeriesBarWidth(),
          planetTimeSeriesSegmentWidth: () => this.astroStore.planetTimeSeriesSegmentWidth(),
          planetTimeSeriesValueLabel: (value: number | undefined, metric: string) => this.planetTimeSeriesValueLabel(value, metric),
          publishAstroPanelState: () => { this.publishAstroPanelState() },
          reloadCurrentGraph: () => { this.astroCalcCtl().reloadCurrentGraph() },
          reloadEclipses: () => { this.astroCalcCtl().reloadEclipses() },
          rtsCalendarStartOptionLabel: (offsetDays: number) => this.astroStore.rtsCalendarStartOptionLabel(offsetDays),
          searchObject: (name: string, catalogModuleId?: string, exactSelectionPayload?: string, placement?: string) => { this.searchObject(name, catalogModuleId, exactSelectionPayload, placement) },
          sessionExport: () => { this.sessionToolStore.sessionExport() },
          sessionApply: () => { this.sessionToolStore.sessionApply() },
          sessionHandoff: () => { this.sessionToolStore.sessionHandoff() },
          selectAstroFilter: (key: string, value: string) => { this.astroCalcCtl().selectAstroFilter(key, value) },
          selectAstroGroup: (group: number) => { this.astroCalcCtl().selectAstroGroup(group) },
          selectAstroTab: (tab: number) => { this.astroCalcCtl().selectAstroTab(tab) },
          switchObserverPlanet: (planetEn: string) => { this.astroCalcCtl().switchObserverPlanet(planetEn) },
          openCalendarsPanel: () => { this.openSubPanel('calendars') },
          wutCategoryTitle: () => this.wutStore.wutCategoryTitle(),
          wutTargetSubtitle: (target: WutTarget) => this.searchStore.wutTargetSubtitle(target),
          wutTargetTitle: (target: WutTarget) => this.wutTargetTitle(target),
        }
      })
        } else if (this.activePanel === 'help') {
      HelpPanel({
        onOpenTools: () => { this.openSubPanel('tools') }
      })
	    } else if (this.activePanel === 'catalogs') {
      CatalogsPanel({
        catalogStore: this.catalogStore,
        onDownload: (item: StarCatalogItem) => { this.requestStarCatalogDownload(item) },
        onCancelDownload: () => { this.catalogStore.cancelCatalogDownload() },
        onRemoveCatalog: (item: StarCatalogItem) => { this.confirmRemoveStarCatalog(item) },
        onOpenCatalogSource: (url: string) => { this.openExternalUrl(url) },
        onImportCatalog: () => { this.importCatalogFile() }
      })
    } else if (this.activePanel === 'bookmarks') {
      BookmarkPanel({
        store: this.bookmarkStore,
        selectedName: this.objectDetailStore.selectedName,
        onSaveView: () => { this.bookmarkStore.addCurrentBookmark() },
        onGoto: (id: string) => { this.bookmarkStore.gotoBookmark(id) },
        onDelete: (id: string) => { this.bookmarkStore.deleteBookmark(id) }
      })
    } else if (this.activePanel === 'oculars') {
      OcularsPanel({
        store: this.telescopeStore,
        editorRequest: this.ocularEditorRequest,
        scrollRequest: this.ocularsScrollRequest,
        onOpenSubPanel: (name: string) => { this.openSubPanel(name) },
        onSetOcularMode: (isOn: boolean) => { this.ocularCtl().setOcularMode(isOn) },
        onSetTelrad: (isOn: boolean) => { this.layerPresetStore.noteManualChange(); this.ocularCtl().setTelrad(isOn) },
        onSetCrosshairs: (isOn: boolean) => { this.ocularCtl().setCrosshairs(isOn) },
        onSetCcd: (isOn: boolean) => { this.layerPresetStore.noteManualChange(); this.ocularCtl().setCCD(isOn) },
        onSelectInstrument: (kind: string, index: number) => { this.ocularCtl().selectOcularInstrument(kind, index) },
        onChangeCcdRotation: (value: number, mode: SliderChangeMode) => { this.ocularCtl().changeOcularCcdRotation(value, mode) },
        onChangePrismRotation: (value: number, mode: SliderChangeMode) => { this.ocularCtl().changeOcularPrismRotation(value, mode) },
        onResetInstrument: (target: string) => { this.ocularCtl().resetOcularInstrument(target) },
        onSetReticlePreset: (preset: string) => { this.ocularCtl().setOcularReticlePreset(preset) },
        onRotateReticle: (dir: string) => { this.ocularCtl().rotateOcularReticle(dir) },
        onSetOcularSetting: (setting: string, isOn: boolean) => { this.ocularCtl().setOcularSetting(setting, isOn) },
        onChangeMaskOpacity: (value: number, mode: SliderChangeMode) => { this.ocularCtl().changeOcularMaskOpacity(value, mode) },
        onChangeCropSize: (setting: string, value: number, mode: SliderChangeMode) => { this.ocularCtl().changeOcularCropSize(setting, value, mode) },
        onSetTelradFov: (values: number[]) => { this.ocularCtl().setTelradFov(values) },
        onAddEquipment: (kind: string, payload: string) => { this.ocularCtl().addOcularEquipment(kind, payload) },
        onUpdateEquipment: (kind: string, payload: string) => { this.ocularCtl().updateOcularEquipment(kind, payload) },
        onDeleteEquipment: (kind: string, payload: string) => { this.ocularCtl().deleteOcularEquipment(kind, payload) },
        onMoveEquipment: (kind: string, payload: string) => { this.ocularCtl().moveOcularEquipment(kind, payload) },
        onExportEquipment: (done: (json: string, ok: boolean) => void) => { this.ocularCtl().exportEquipment(done) },
        onImportEquipment: (json: string, append: boolean, done: (ok: boolean) => void) => {
          this.ocularCtl().importEquipment(json, append, done)
        },
        onSaveEquipmentFile: (json: string, fileName: string, done: (result: MediaSaveResult) => void) => {
          this.hostMediaPort.saveTextFileAs(json, fileName, 'JSON|.json', done)
        },
        onPickEquipmentFile: (done: (text: string, cancelled: boolean, failed: boolean) => void) => {
          this.hostMediaPort.pickDocumentToDir('ocular-equipment-imports', ['JSON|.json'], 'ocular-equipment.json')
            .then((result: MediaImportResult) => {
              if (result.cancelled) {
                done('', true, false)
                return
              }
              try {
                const text = this.hostMediaPort.readTextFile(result.path, 524288, 'ocular equipment')
                this.hostMediaPort.deleteFile(result.path)
                done(text, false, false)
              } catch (error) {
                this.hostMediaPort.deleteFile(result.path)
                done('', false, true)
              }
            })
            .catch(() => { done('', false, true) })
        },
        onFlashHint: (text: ResourceStr) => { this.flashHint(text) },
        onEditorRequestHandled: () => { this.ocularEditorRequest = '' }
      })
    } else if (this.activePanel === 'mosaicCamera') {
      MosaicCameraPanel({
        mosaicStore: this.mosaicStore,
        onSetSetting: (setting: string, value: string) => { this.ocularCtl().setMosaicCamera(setting, value) }
      })
    } else if (this.activePanel === 'archaeoLines') {
      ArchaeoLinesPanel({
        archaeoStore: this.archaeoStore,
        onSetSetting: (setting: string, value: string) => { this.ocularCtl().setArchaeoLineSetting(setting, value) },
        onLineWidthPreview: (value: number) => { this.archaeoStore.archaeoLineWidth = value },
        onSetLineWidth: (value: number) => { this.ocularCtl().setArchaeoLineSetting('lineWidth', value.toString()) }
      })
    } else if (this.activePanel === 'angleMeasure') {
      AngleMeasurePanel({
        store: this.tools,
        onToggle: (enabled: boolean) => { this.tools.toggleAngleMeasure(enabled) },
        onReset: () => { this.resetAngleMeasure() }
      })
    } else if (this.activePanel === 'navStars') {
      NavStarsPanel({
        navStarsStore: this.navStarsStore,
        onSetSetting: (setting: string, value: string) => { this.navStarsStore.setNavStarsSetting(setting, value) }
      })
    } else if (this.activePanel === 'satellites') {
      SatellitesPanel({
        satelliteStore: this.satelliteStore,
        groupScroller: this.satelliteGroupScroller,
        onPublishState: () => { this.publishSatellitePanelState() },
        onRequestScrollTop: () => { this.resetActivePanelScroll() },
        catalogHealthTextOf: (title: string, health: CatalogHealthEntry) => this.catalogHealthText(title, health),
        catalogHealthColorOf: (health: CatalogHealthEntry) => this.catalogHealthColor(health),
        onDeleteSource: (index: number) => { this.satelliteCtl().deleteSatelliteSource(index) },
        onEditSource: (index: number) => { this.satelliteCtl().editSatelliteSource(index) },
        onToggleSourceEnabled: (index: number, enabled: boolean) => { this.satelliteCtl().setSatelliteSourceEnabled(index, enabled) },
        onRestoreSources: () => { this.confirmRestoreSatelliteSources() },
        onSourceInput: (value: string) => { this.satelliteStore.satSourceInput = value },
        onSourceTitleInput: (value: string) => { this.satelliteStore.satSourceTitleInput = value },
        onSourceAddNew: (value: boolean) => { this.satelliteStore.satSourceAddNew = value },
        onBeginAddSource: () => { this.satelliteCtl().beginAddSatelliteSource() },
        onCancelSourceEdit: () => { this.satelliteCtl().cancelSatelliteSourceEdit() },
        onAddSource: () => { this.satelliteCtl().addSatelliteSource() },
        onRefreshCatalog: () => { this.satelliteCtl().refreshSatelliteCatalog() },
        onTleFileInput: (value: string) => { this.satelliteStore.satTleFileInput = value },
        onImportTle: () => { this.satelliteCtl().importSatelliteTleFile() },
        // 平板/手机上没法手输沙箱路径：弹出系统文件选择器，把选中的 TLE/CSV 拷进沙箱再导入。
        onPickTleFile: () => { this.pickTleDocumentAndImport() },
        // 一键开/关全部 TLE 来源（镜像分组多时省事）
        onSetAllSources: (enabled: boolean) => { this.satelliteCtl().setAllSatelliteSourcesEnabled(enabled) },
        onCountdownTarget: (target: string) => { this.satelliteCtl().setCountdownTarget(target) },
        onCountdownAdjust: (delta: number) => { this.satelliteCtl().adjustCountdown(delta) },
        onCountdownStart: () => { this.satelliteCtl().startCountdown() },
        onCountdownStop: () => { this.satelliteCtl().stopCountdown() },
        onCountdownRemind: (minutes: number) => { this.notificationCtl().scheduleCountdown(minutes) },
        onSetUpdateSetting: (key: string, value: boolean | number) => { this.satelliteCtl().setSatelliteUpdateSetting(key, value) },
        onUpdateFrequencyInput: (value: string) => { this.satelliteStore.satUpdateFrequencyInput = value },
        onSubmitUpdateFrequency: () => {
          const hours = Number(this.satelliteStore.satUpdateFrequencyInput)
          if (Number.isFinite(hours)) this.satelliteCtl().setSatelliteUpdateSetting('updateFrequencyHours', Math.round(hours))
        },
        onSetFlag: (flag: string, isOn: boolean) => { this.satelliteCtl().setSatelliteFlag(flag, isOn) },
        onSelectGroup: (group: string) => { this.satelliteCtl().selectSatelliteGroup(group) },
        onQueryChange: (value: string) => { this.satelliteStore.satQuery = value; this.satelliteStore.loadSatellites() },
        onSubmitQuery: () => { this.satelliteStore.loadSatellites(false, true) },
        onSearchObject: (item: SatelliteListItem) => { this.searchObject(item.name, '', 'object|Satellite|' + item.id) }
      })
    } else if (this.activePanel === 'meteorshowers') {
      MeteorShowersPanel({
        meteorStore: this.meteorStore,
        onSetFlag: (flag: string, value: boolean) => { this.meteorStore.setMeteorShowersFlag(flag, value) },
        onSearch: (name: string) => { this.searchObject(name, '', '', 'center') }
      })
    } else if (this.activePanel === 'scenery3d') {
      Scenery3dPanel({
        sceneryStore: this.sceneryStore,
        onToggleEnabled: (enabled: boolean) => { this.layerCtl().setScenery3dEnabled(enabled) },
        onSelectScene: (id: string) => { this.layerCtl().setScenery3dScene(id) }
      })
    } else if (AR_FEATURE_ENABLED && this.activePanel === 'ar') {
      ARPreviewPanel({
        arStore: this.arStore,
        gyroStore: this.gyroStore,
        onToggleCamera: () => { void this.arCtl().toggleArCamera() },
        onSetSkyBlend: (value: number) => { this.arCtl().setSkyBlend(value) },
        onSetCameraFov: (fovDeg: number) => { this.arCtl().setCameraFov(fovDeg) },
        onResetAutoFov: () => { this.arCtl().resetAutoCameraFov() },
        onSetZoomPreset: (zoomRatio: number) => { this.arCtl().setZoomPreset(zoomRatio) },
        onSetFocusMode: (mode: string) => { this.arCtl().setFocusMode(mode) },
        onSetExposureBias: (ev: number) => { this.arCtl().setExposureBias(ev) },
        onSetSceneLighting: (lighting: string) => { this.arCtl().setSceneLighting(lighting) },
        onNudgeCompass: (deltaDeg: number) => { this.arCtl().nudgeCompassOffset(deltaDeg) },
        onNudgeAltitude: (deltaDeg: number) => { this.arCtl().nudgeAltitudeOffset(deltaDeg) },
        onResetCompass: () => { this.arCtl().resetCompassOffset() },
        onClosePanelForFullAr: () => { this.closePanel() },
        onSetMode: (mode: string) => { this.arCtl().setMode(mode) },
        onSetRevealProgress: (value: number) => { this.arCtl().setRevealProgress(value) }
      })
    } else if (this.activePanel === 'skyCultureMaker') {
      SkyCultureMakerPanel({
        store: this.skyCultureMakerStore,
        panelWidth: this.panelWidth,
        onEdited: () => { this.skyCultureMakerCtl().scheduleSkyCultureMakerSave() },
        onAdd: () => { this.skyCultureMakerCtl().addSkyCultureMakerConstellation() },
        onSelect: (index: number) => { this.skyCultureMakerCtl().selectSkyCultureMakerConstellation(index) },
        onUpdate: (updated: SkyCultureMakerConstellation) => { this.skyCultureMakerCtl().updateSkyCultureMakerConstellation(updated) },
        onRemoveSelected: () => { this.skyCultureMakerCtl().removeSelectedSkyCultureMakerConstellation() },
        onRemoveLine: (lineIndex: number) => { this.skyCultureMakerCtl().removeSkyCultureMakerLine(lineIndex) },
        onAddHipLine: () => { this.skyCultureMakerCtl().addSkyCultureMakerHipLine() },
        onAddSelectedStar: () => { this.skyCultureMakerCtl().addSelectedStarToSkyCultureMaker() },
        onImportArtwork: () => { this.skyCultureMakerCtl().importSkyCultureMakerArtworkFile() },
        onRemoveArtwork: () => { this.skyCultureMakerCtl().removeSkyCultureMakerArtwork() },
        onArtworkTouch: (event: TouchEvent) => { this.skyCultureMakerCtl().handleSkyCultureMakerArtworkTouch(event) },
        onValidate: () => { this.skyCultureMakerCtl().validateSkyCultureMaker() },
        onImport: () => { this.skyCultureMakerCtl().importSkyCultureMakerFile() },
        onExport: () => { this.skyCultureMakerCtl().exportSkyCultureMaker() },
        onShare: () => { shareFile(this.hostMediaPort, this.hostPlatformPort, this.skyCultureMakerStore.exportPath, utd.UniformDataType.ZIP_ARCHIVE, this.skyCultureMakerStore.exportFileName, I18n.t('sky_culture_maker_share_description'), 'sky-culture-maker-share', { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout }) },
        onSaveAs: () => { this.saveFileAs(this.skyCultureMakerStore.exportPath, this.skyCultureMakerStore.exportFileName, 'ZIP 压缩包|.zip') },
        onSaveDraft: () => { this.skyCultureMakerCtl().saveSkyCultureMakerDraft(false) },
        onUndo: () => { this.skyCultureMakerCtl().undoSkyCultureMaker() },
        onReset: () => { this.skyCultureMakerCtl().resetSkyCultureMaker() }
      })
        } else if (this.activePanel === 'nebulaTextures') {
      NebulaTexturesPanel({
        store: this.nebulaTextureStore,
        onSetVisible: (enabled: boolean) => { this.nebulaTextureCtl().setNebulaTextureVisible(enabled) },
        onRefresh: () => { this.nebulaTextureCtl().refreshNebulaTextures() },
        onImport: () => { this.nebulaTextureCtl().importNebulaTextureFile() },
        onSetConflictAvoidance: (value: boolean) => { this.nebulaTextureCtl().setNebulaTextureFlag('setNebulaTextureConflictAvoidance', value, this.nebulaTextureStore.nebulaTextureStatus?.avoidAreaConflict === true) },
        onGoto: (imageUrl: string) => { this.nebulaTextureCtl().gotoNebulaTexture(imageUrl) },
        onRemove: (imageUrl: string) => { this.nebulaTextureCtl().removeNebulaTexture(imageUrl) }
      })
    } else if (this.activePanel === 'calendars') {
      CalendarsPanel({
        store: this.calendarsStore,
        onChooseGregorianDate: (onAccept: (y: number, m: number, d: number) => void) => {
          this.getUIContext().showDatePickerDialog({
            start: new Date(1582, 9, 15),
            end: new Date(2100, 11, 31),
            selected: new Date(),
            onDateAccept: (val: Date) => {
              onAccept(val.getFullYear(), val.getMonth() + 1, val.getDate())
            }
          })
        }
      })
    } else if (this.activePanel === 'minorBodies') {
      MinorBodiesPanel({
        store: this.minorBodiesStore,
        onlineMirrorAllowed: !OFFLINE_APPGALLERY_BUILD && this.privacyNativeStartupAllowed && this.cachedPrivacyConsent,
        onLocateObject: (englishName: string) => { this.searchObject(englishName, 'SolarSystem', '', 'center') },
        onInspect3dModel: (englishName: string) => {
          this.objectDetailStore.bottomCardIndex = 2
          this.searchObject(englishName, 'SolarSystem', '', 'center')
        }
      })
    } else if (this.activePanel === 'nomenclature') {
      NomenclaturePanel({
        store: this.nomenclatureStore
      })
    } else if (this.activePanel === 'scripts') {
      ScriptsPanel({
        tools: this.tools,
        guideSessionActive: this.scriptStore.scriptSessionActive(this.tools.recording, this.guideStore.guideState.active),
        scriptStore: this.scriptStore,
        scriptMetaLine: (filename: string) => { return this.scriptStore.scriptMetaLine(filename) },
        scriptSourceLine: (filename: string) => { return this.scriptStore.scriptSourceLine(filename) },
        onStartGuide: (id: string) => { this.guideCtl().executeGuideRequest('startGuide', id) },
        onStopPlayback: () => { this.scriptPlaybackCtl().stopScriptPlayback() },
        onImportScript: () => { this.scriptPlaybackCtl().importScriptFile() },
        onNewScript: () => { this.scriptPlaybackCtl().openNewScriptEditor() },
        onEditScript: (name: string) => { this.scriptPlaybackCtl().openScriptForEdit(name) },
        onSetScriptEditorFile: (value: string) => { this.scriptStore.scriptEditorFile = value },
        onSetScriptEditorContent: (value: string) => { this.scriptStore.scriptEditorContent = value },
        onSaveEditedScript: (runAfterSave: boolean) => { this.scriptPlaybackCtl().saveEditedScript(runAfterSave) },
        onDeleteEditedScript: () => { this.scriptPlaybackCtl().deleteEditedScript() },
        onCloseScriptEditor: () => { this.scriptPlaybackCtl().closeScriptEditor() },
        onPlayScript: (name: string) => { this.scriptPlaybackCtl().playScriptByName(name) },
        onToggleRecording: () => { this.tools.recording ? this.recordingCtl().stopRecording() : this.recordingCtl().startRecording() },
        onSaveRecording: () => { this.recordingCtl().saveCurrentRecording() },
        onSetRecordName: (value: string) => { this.scriptStore.recordName = value },
        onPlayRecording: (file: string) => { this.recordingCtl().playRecording(file) },
        onLoadRecording: (file: string, name: string) => { this.scriptPlaybackCtl().loadRecordingByName(file, name) },
        onRemoveLoadedRecordingStep: (index: number) => { this.recordingCtl().removeLoadedRecordingStep(index) },
        onSaveLoadedRecording: () => { this.recordingCtl().saveLoadedRecordingEdits() },
        onCloseLoadedRecording: () => { this.recordingCtl().closeLoadedRecordingEditor() },
        onShareRecording: (rec: RecordingEntry, idx: number) => {
          shareFile(this.hostMediaPort, this.hostPlatformPort, rec.path ?? '', utd.UniformDataType.PLAIN_TEXT, rec.name,
            'Stellarium 操作录制', 'recording-share-' + idx.toString(),
            { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout })
        },
        onDeleteRecording: (file: string) => { this.recordingCtl().deleteRecording(file) },
        onToggleScreenVideoHideUi: (value: boolean) => { this.scriptStore.screenVideoHideUi = value },
        onToggleScreenVideoHideCursor: (value: boolean) => { this.scriptStore.screenVideoHideCursor = value },
        onToggleScreenVideo: () => {
          if (this.scriptStore.screenVideoRecording) this.recordingCtl().stopScreenVideoRecording()
          else this.recordingCtl().startScreenVideoRecording()
        },
        onSaveScreenVideoToGallery: (result: SaveButtonOnClickResult) => { void this.recordingCtl().saveScreenVideoToGallery(result === SaveButtonOnClickResult.SUCCESS) },
        onShareScreenVideo: () => {
          shareFile(this.hostMediaPort, this.hostPlatformPort, this.scriptStore.screenVideoPath, utd.UniformDataType.VIDEO, this.scriptStore.screenVideoFileName,
            'Stellarium 屏幕视频', 'screen-video-share',
            { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout })
        },
        onSaveScreenVideoAs: () => { this.saveFileAs(this.scriptStore.screenVideoPath, this.scriptStore.screenVideoFileName, 'MP4 视频|.mp4') },
        onSetVideoFps: (value: string) => { this.scriptStore.videoFps = value },
        onSetVideoDuration: (value: string) => { this.scriptStore.videoDuration = value },
        onToggleVideoRecording: () => { this.scriptStore.videoRecording ? this.recordingCtl().stopVideoRecording() : this.recordingCtl().startVideoRecording() },
        onShareVideoArchive: () => {
          shareFile(this.hostMediaPort, this.hostPlatformPort, this.scriptStore.videoArchivePath, utd.UniformDataType.ZIP_ARCHIVE,
            this.scriptStore.videoArchiveFileName, 'Stellarium 高质量星图帧序列', 'video-frames-share',
            { flashHint: (text: ResourceStr): void => this.flashHint(text), isExpandedLayout: (): boolean => this.isExpandedLayout })
        },
        onExportVideoArchive: () => { this.saveFileAs(this.scriptStore.videoArchivePath, this.scriptStore.videoArchiveFileName, 'ZIP 压缩包|.zip') }
      })
    } else if (this.activePanel === 'observing') {
      ObservingPanel({
        wutStore: this.wutStore,
        observingListStore: this.obsListStore,
        onOpenSearch: () => { this.openSubPanel('search') },
        onClearAll: () => {
          this.obsListStore.clearAll()
          this.flashHint(I18n.t('i0302'))
        },
        onSelectCategory: (category: string) => {
          if (this.wutStore.wutCategory !== category) {
            this.wutStore.wutCategory = category
            this.wutStore.loadWutTargets()
          }
        },
        onRefreshTargets: () => { this.wutStore.loadWutTargets() },
        onJumpTarget: (target: WutTarget) => { this.astroCalcCtl().jumpToWutTarget(target) },
        onAddTarget: (target: WutTarget) => { this.addWutTargetToObservingList(target) },
        onRemoveTarget: (key: string) => { this.removeObservingTarget(key) },
        onCenterRecord: (record: ObservingTargetRecord) => { this.centerObservingRecord(record) },
        onToggleObserved: (key: string, observed: boolean, timestamp: number) => {
          this.markObservingTargetObserved(key, observed, timestamp)
        },
        onSetNotes: (key: string, notes: string) => { this.obsListStore.setNotes(key, notes) },
        onClearObservedTimes: () => { this.clearObservingTimestamps() },
        onCopyList: () => { this.copyObservingList() },
        onExportJson: () => { this.exportObservingJsonToUser() },
        onImportJson: (mode: string) => { this.importObservingJsonFromFile(mode) },
        onScanImport: (mode: string) => { this.scanObservingImportQr(mode) },
        onSetTab: (tab: string) => { this.obsListStore.setActiveTab(tab) },
        onSetHero: (key: string) => {
          this.obsListStore.setHeroKey(key)
          this.flashHint(I18n.t('obs_set_hero'))
        },
        onShareCard: () => { this.renderObservingShareCard(false, false, '') },
        onShareLink: () => { this.shareObservingListLink() },
        onSaveShareImage: () => { this.renderObservingShareCard(true, false, '') },
        onPickHeroImage: (key: string) => { this.pickObservingHeroImage(key) },
        onRemoveHeroImage: (key: string) => { this.removeObservingHeroImage(key) },
        onSubmitCustomTarget: (input: ObservingCustomTargetInput,
          onResult: (ok: boolean, errorCode: string) => void) => {
          this.submitObservingCustomTarget(input, onResult)
        },
        targetTitleOf: (target: WutTarget) => this.wutTargetTitle(target),
        targetSubtitleOf: (target: WutTarget) => this.searchStore.wutTargetSubtitle(target),
        typeOf: (type: string) => zhType(type),
        displayNameOf: (name: string) => this.wutStore.observingDisplayName(name)
      })
    } else if (this.activePanel === 'telescope') {
      TelescopePanel({
        store: this.telescopeStore,
        onBeginNew: () => { this.telescopeCtl().beginNewTelescopeProfile() },
        onSelectProfile: (slot: number) => { this.telescopeCtl().selectTelescopeProfile(slot) },
        onSelectProtocol: (protocol: string) => { this.telescopeCtl().selectTelescopeProtocol(protocol) },
        onValidateEditor: () => { this.telescopeCtl().validateTelescopeEditorStatus() },
        onSave: () => { this.telescopeCtl().saveTelescopeProfile() },
        onDelete: () => { this.telescopeCtl().deleteTelescopeProfile() },
        onTest: () => { this.telescopeCtl().testTelescopeConnection() },
        onGoto: () => { this.telescopeCtl().lx200GotoSelected() },
        onSync: () => { this.telescopeCtl().lx200SyncSelected() },
        onAbort: () => { this.telescopeCtl().lx200Abort() },
        onReadPosition: (center: boolean) => { this.telescopeCtl().readTelescopePosition(center) },
        onSetLivePosition: (enabled: boolean) => { this.telescopeCtl().setTelescopeLivePosition(enabled) }
      })
    } else if (this.activePanel === 'tools') {
      ToolsPanel({
        store: this.tools,
        configImportText: this.tools.configImportText,
        sessionImportText: this.tools.sessionImportText,
        onScreenshot: () => { saveScreenshot(this.commandPort(), this.hostMediaPort, { flashHint: (text: ResourceStr): void => this.flashHint(text), screenshotSaving: (): boolean => this.tools.screenshotSaving, setScreenshotSaving: (saving: boolean): void => { this.tools.screenshotSaving = saving } }) },
        onExportConfig: () => { this.tools.exportConfig() },
        onShareConfig: () => { this.shareConfigBackup() },
        onImportConfig: () => { this.tools.importConfig() },
        onConfigImportText: (value: string) => { this.tools.configImportText = value },
        onSessionExport: () => { this.sessionToolStore.sessionExport() },
        onSessionShare: () => { this.sessionToolStore.sessionShare() },
        onSessionApply: () => { this.sessionToolStore.sessionApply() },
        onSessionImportText: (value: string) => { this.tools.sessionImportText = value },
        onLoadLog: () => { this.tools.loadLog() },
        onCollapseLog: () => { this.tools.logVisible = false }
      })
    } else if (this.activePanel === 'audio') {
      AudioPanel({
        audioStore: this.audioStore,
        onToggleMusic: (enabled: boolean) => {
          this.audioStore.setMusicEnabled(enabled, false)
          this.flashHint(enabled ? I18n.t('music_on_hint') : I18n.t('music_off_hint'))
        },
        onToggleSfx: (enabled: boolean) => {
          this.audioStore.setSfxEnabled(enabled)
          this.flashHint(enabled ? I18n.t('sfx_on_hint') : I18n.t('sfx_off_hint'))
        },
        onVolumeChange: (value: number) => {
          this.audioStore.setAudioVolume(value)
        },
        onSelectMood: (mood: AetherisMoodId) => {
          this.audioStore.setAudioMood(mood)
        },
        onSelectMaterial: (preset: AetherisMaterialPreset) => {
          this.audioStore.setAudioMaterial(preset)
        },
        onRandomizeDna: () => {
          this.audioStore.randomizeDna()
        },
        onSkipNextAct: () => {
          this.audioStore.skipNextAct()
        },
        onPlayLogo: () => {
          this.audioStore.playAudioLogo()
        }
      })
    } else {
      ConfigFallbackPanel({
        gyroStore: this.gyroStore,
        layerStore: this.layerStore,
        nightModeStore: this.nightModeStore,
        telescopeStore: this.telescopeStore,
        isExpandedLayout: this.isExpandedLayout,
        fovText: this.fovText,
        selectedLanguage: this.languageStore.selectedLanguage,
        viewSettingsStore: this.viewSettingsStore,
        observingListStore: this.obsListStore,
        skyCultureViewStore: this.skyCultureViewStore,
        observingDisplayName: (name: string) => { return this.wutStore.observingDisplayName(name) },
        selectObservingTarget: (name: string) => { this.searchObject(name); this.flashHint(I18n.t('i0082')) },
        removeObservingTarget: (name: string) => { this.removeObservingTarget(name) },
        clearObservingList: () => { this.obsListStore.clearAll(); this.flashHint(I18n.t('i0302')) },
        setLegacyDistanceUnit: (useMetric: boolean) => {
          this.viewSettingsStore.useMetricUnits = useMetric
          this.callInteractive('setConfigString', 'astronomy/flag_use_km_for_distance=' + (useMetric ? 'true' : 'false'), () => {})
        },
        handleChip: (id: string) => { this.timeCtl().handleChip(id) },
        toggleGyroscope: (enabled: boolean) => { this.gyroCtl().toggleGyroscope(enabled) },
        flashHint: (text: ResourceStr) => { this.flashHint(text) },
        setLanguage: (lang: string) => { this.setLanguage(lang) },
        setSkyCulture: (culture: string) => { this.skyCultureCtl().setSkyCulture(culture) },
        triggerAction: (actionId: string) => { this.triggerAction(actionId) },
        refreshState: () => { this.refreshState() },
        saveScreenshot: () => { saveScreenshot(this.commandPort(), this.hostMediaPort, { flashHint: (text: ResourceStr): void => this.flashHint(text), screenshotSaving: (): boolean => this.tools.screenshotSaving, setScreenshotSaving: (saving: boolean): void => { this.tools.screenshotSaving = saving } }) }
      })
    }
  }
}
