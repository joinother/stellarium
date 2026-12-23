#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QStringList>

namespace StellariumOhosCommandCatalog
{

inline QStringList names()
{
	return QStringLiteral(
		"convertCoords,copyTextToClipboard,getAppFilingInfo,getNotificationStatus,requestNotificationAuthorization,publishAstronomyNotification,cancelAstronomyNotification,getAstronomyReminderStatus,getAstronomyReminders,scheduleAstronomyReminder,scheduleNextSolarTermReminder,cancelAstronomyReminder,clearAstronomyReminders,getGuideState,startGuide,guideAction,beginGuidedSession,endGuidedSession,setGuideOverlayLines,"
		"getHapticState,setHapticEnabled,playHapticFeedback,getAstronomyCalendarEvents,getEclipseAtLocation,getSolarEclipseMap,getLunarEclipseMap,getMeteorShowerForecast,getCalendarState,setCalendarMonth,selectCalendarDay,selectCalendarEvent,remindCalendarEvent,viewCalendarEvent,loadMoreCalendarEvents,closeCalendarEvent,getNotificationSubscriptionState,setNotificationSubscription,setNotificationQuietHours,"
		"setAstroTab,setAstroGroup,setAstroFilter,setAstroScroll,setAstroEclipseMode,getOccultationEvents,getOccultationEvent,computeOccultationLocal,getOccultationMapState,getOccultationBand,getOccultationDataStatus,getOccultationForecasts,importOccultationData,removeOccultationData,getSatelliteTransits,computeSatelliteTransitLocal,computeOccultationForecastLocal,computePlanetaryTransitLocal,predictLocalOccultations,getLocalOccultationPredictions,getOccultationPredictorDataStatus,setOccultationFilter,gotoOccultationEvent,selectOccultationEvent,openOccultationDetail,closeOccultationDetail,openOccultationMap,closeOccultationMap,openOccultationOptions,closeOccultationOptions,setOccultationMapFilter,setOccultationMapLayer,setOccultationSearch,setOccultationPredictKind,setOccultationPredictOptions,saveSatelliteTransitToCalendar,setSatelliteTransitAutoSync,setSatelliteTransitSavedEntry,recomputeSatelliteTransitSaved,removeSatelliteTransitSaved,saveOccultationToCalendar,setOccultationCalendarAutoLunar,setOccultationCalendarEntry,removeOccultationCalendarEntry,getAstroPanelState,getUiPanelState,getFormSnapshot,refreshFormSnapshot,"
		"addDay,addHour,addMinute,addMonth,addYear,advanceTime,angleMeasurePoint,applyCollaborationSession,applySessionState,"
		"beginGyroViewTransition,beginSkyGesture,cancelGyroViewTransition,clearSelection,cycleCCD,cycleLens,cycleOcular,cycleTelescope,getViewAnchorState,setViewAnchorProbe,"
		"deleteRecording,downloadStarCatalog,cancelStarCatalogDownload,removeStarCatalog,dragView,endPinch,exportConfig,getAboutInfo,"
		"getAbsoluteStarScale,getActionState,getAlmanac,getAltAzCurve,getAngleMeasure,getAnnualElevation,getAppState,"
		"getARCapabilities,getARState,"
		"getAppVersion,getAstroCalcContext,getAtmosphereBrightness,getAtmosphereFlags,getAtmosphereIntensity,getAtmosphereParams,"
		"getAutoMoveDuration,getAutoZoom,getAutoZoomResets,getBasicInfo,getCatalogHealth,getCelestialPositions,getConfigString,"
		"getConstellationArtStatus,getConstellationFlags,getConstellationForPosition,getConstellationInfo,getConstellationList,getCurrentViewInfo,"
		"getDSOCounts,getDateFormat,getDateTimeLocal,getDeepSkyImageStatus,getDeltaT,getDeltaTAlgorithmDescription,getNebulaTextureStatus,"
		"getDistanceInfo,getDitheringMode,getDsoLabels,getEclipses,getEphemeris,getFOV,getFPS,getFieldOfView,"
		"getFlagClearSky,getFlagGravityLabels,getGridFlags,getGyroGuidePosition,getHeliocentricEclipticPositions,"
		"getIsDaylight,getLandscapeCount,getLandscapeInfo,getLandscapeList,getLandscapeAutoSelection,getEnvironmentAutoEnable,applyDeepSkyDefaults,applyLandscapeDefaults,applyEnvironmentDefaults,setEnvironmentAutoEnable,restoreSavedEarthLandscape,getScenery3dList,getLandscapeOpacity,getLightPollution,getStargazingCondition,"
		"getLimitMagnitude,getLoadedModuleNames,getLocationList,getLog,getLunarElongationCurve,getMemoryUsage,"
		"getMeteorDiagnostics,getMeteorShowers,getMeteors,getMilkyWayFlags,getMilkyWayIntensity,getMoonPhases,getMountMode,getNebulaFlags,"
		"getNightMode,getObjectCatalogCategories,getObjectInfo,getObjectPositions,getObjectSpokenText,getObservabilityCalendar,getObserverInfo,"
		"getObserverPlanetList,getOculars,exportOcularEquipment,getMosaicCamera,getEquationOfTime,getArchaeoLines,getNavStars,getOrbitDisplaySettings,getPhenomena,getPlanetCalc,getPlanetPairDistanceCurve,"
		"getPlanetPositions,getPlanetTimeSeries,getPlanetaryTransits,getPluginList,getPointerCoordinates,getPolarScopeData,getProjectionInfo,getProjectionList,"
		"getRTS,getRTSCalendar,getSatellites,getSatelliteSources,getSatelliteDetail,getSatellitePasses,getStarlinkTrainPasses,getScreenInfo,getScriptList,getScriptRate,getScriptStatus,getScriptCaptions,"
		"getSelectedObjectInfo,getSelectedObjects,getSelectedType,getObjectDetailModel,getCollaborationState,getSessionState,getSiderealTime,getSimulationTime,"
		"getSkyCultureDetails,getSkyCultureInfo,getSkyCultureList,getSkyCultureMakerDraft,getSkyCultureState,getSkyCultureTerritoryGeometry,getSkyCultureVisualSettings,getLocationMapState,"
		"getSkyCultures,getSolarElongation,getSolarSystemFlags,getStarCatalogStatus,getStarCatalogs,getStarCount,"
		"getStarCountFull,getStarFlags,getStarScale,getState,getSurveyState,getSpectralDatasets,listSpectralDatasets,getSpectralState,loadHipsCatalog,getHipsCatalog,setHipsSurvey,manageCustomHipsSource,getTimeFormat,getTimeInfo,getTimeNavigationTarget,getTonightEvents,"
		"getTracking,getTrailDisplaySettings,getVMagnitude,getVideoRecordingState,getViewCenterCoordinates,getViewDirection,getViewportOffset,getNavigationSettings,getKeyboardShortcuts,getInformationSettings,getTimeSettings,getEphemerisSettings,getVividRenderingState,getCometAnalyticalTail,"
		"getViewportSize,getUiLayout,getWutTargets,gotoNebulaTexture,gotoRADec,gyroDiagnostic,importCollaborationSession,importConfig,importNebulaTexture,importScript,readScript,saveScript,deleteScript,importStarCatalog,listMatchingObjects,listNebulaTextures,listObjects,"
		"getObservingPlannerState,observingPlannerSelftest,getObservationPlans,createObservationPlan,updateObservationPlan,deleteObservationPlan,setActiveObservationPlan,addPlanTarget,removePlanTarget,updatePlanTarget,getObservationLists,createObservationList,renameObservationList,deleteObservationList,getObservationEntries,appendObservationEntry,updateObservationEntry,deleteObservationEntry,getTargetObservationHistory,importObservations,exportObservationList,migrateLegacyObservingRecords,replayObservation,clearReplayObservation,getReplayObservationState,"
		"listRecordings,loadPlugin,loadRecording,moveToAltAz,moveToSelected,moveToSelectedAt,panBy,pauseScript,playScript,"
		"pointAtSky,pointAtSkyStop,refreshNebulaTextures,reloadSkyCulture,removeNebulaTexture,resetAngleMeasure,retryDeepSkyImages,resumeScript,saveRecording,saveScreenShot,captureObservingHero,searchObject,"
		"selectAt,probeSelectAt,getObjectScreenPosition,getTouchPickRadius,setTouchPickRadius,setPointerPosition,selftestActions,setAbsoluteStarScale,setActionChecked,setActionStates,setApplicationForeground,setRemoteControl,getRemoteControlState,"
		"setARMode,setARRevealProgress,setAtmosphereFlag,setAtmosphereParams,setAutoMoveDuration,setAutoZoom,setAutoZoomResets,setBortleScale,setCCD,"
		"setCometAnalyticalTail,setConfigString,setConstellationFlag,setCrosshairs,setDate,setDateFormat,setDecimalDegrees,setDitheringMode,setDsoLabels,setFOV,"
		"setFieldOfView,setFlagClearSky,setFlagGravityLabels,setFlatHorizon,setFovMarkerSetting,setGridFlag,setGyroView,"
		"setJD,setLandscape,setLandscapeAutoSelection,setLandscapeFadeWithZoom,setLandscapeOpacity,setLandscapeTransparency,setLandscapeUseTransparency,"
		"setLanguage,setLightPollution,setLimitMagnitude,setLocation,setLocationByName,setLocationCoords,setMeteorShowersFlag,setPolarScopeOverlay,centerPolarScope,setScreenSafeArea,"
		"setSatelliteSources,setSatelliteUpdateSetting,importSatelliteTle,importSatelliteOem,listSatelliteOems,removeSatelliteOem,refreshSatelliteCatalog,restoreSatelliteSources,"
		"setMeteors,setMilkyWayFlag,setMilkyWayIntensity,setMountMode,setNebulaFlag,setNebulaTextureConflictAvoidance,setNebulaTexturesVisible,setNightMode,setObserverPlanet,"
		"selectOcularInstrument,addOcularEquipment,updateOcularEquipment,deleteOcularEquipment,moveOcularEquipment,importOcularEquipment,setTelradFov,setOcularMode,setOcularSetting,rotateOcularReticle,resetOcularInstrument,setMosaicCamera,setEquationOfTime,setArchaeoLineSetting,setNavStarsSetting,setOrbitDisplaySetting,setPluginLoadAtStartup,setPointerCoordinates,setProjectionType,setSatellitesFlag,setScenery3dEnabled,setScenery3dScene,setScriptRate,setSkyCulture,"
		"setSkyCultureCommonNames,setSkyCultureDefault,setSkyCultureLabelStyle,setSkyCultureScreenLabelStyle,"
		"setSkyCultureShortLabels,setSkyCultureVisualColor,setSkyCultureVisualSetting,setSkyDisplaySetting,setSolarSystemFlag,"
        "setStarFlag,setStarLabelsAmount,setStarScale,setSpectralView,setSpectralLens,getSpectralLensState,setTelrad,setTimeFormat,setTimeRate,setTimeToJD,setJulianDate,setTracking,"
		"setTrailDisplaySetting,setVerticalClamp,setViewLock,setViewportOffset,setNavigationSetting,setInformationSetting,setTimeSetting,setEphemerisSetting,setKeyboardShortcut,resetKeyboardShortcuts,setTelescopeLivePosition,setLocationMapProvider,setUiLayoutMode,saveCurrentView,saveAllSettings,restoreDefaultSettings,startPanInertia,startVideoRecording,openPluginFeature,"
		"stopPanInertia,stopScript,continueScript,sendKey,stopVideoRecording,createCollaborationSession,exportCollaborationSession,previewCollaborationSession,importLandscape,getTelescopeControl,getTelescopeProfiles,saveTelescopeProfile,deleteTelescopeProfile,selectTelescopeProfile,testTelescopeConnection,getTelescopePosition,centerScreenOnTelescope,telescopeLx200Abort,telescopeLx200GotoSelected,telescopeLx200SyncSelected,"
            "triggerAction,unloadPlugin,validateNebulaTexture,closeSpectralView,zoomBy,zoomStep,getCommandCatalog,getCommandSchema,getCommandStatus,"
			"saveSkyCultureMakerDraft,resetSkyCultureMakerDraft,addSkyCultureMakerConstellation,updateSkyCultureMakerConstellation,removeSkyCultureMakerConstellation,"
			"addSkyCultureMakerLine,addSkyCultureMakerSelectedStar,importSkyCultureMakerArtwork,setSkyCultureMakerArtworkAnchor,removeSkyCultureMakerArtwork,"
			"undoSkyCultureMakerEdit,validateSkyCultureMakerDraft,exportSkyCultureMaker,importSkyCultureMaker,"
			"getCalendarsData,setCalendarSetting,getMinorBodies,importMinorBodies,"
			"getPlanetaryNomenclature,flyToNomenclature,setNomenclatureSetting,"
			"getRocketLaunchCatalog,parseRocketNotam,simulateRocketLaunch,setRocketLaunchPreview,"
			"getReentryCatalog,simulateSpacecraftReentry,setReentryPreview,"
			"beginStartupAnimation,replayStartupAnimation,skipStartupAnimation,getStartupAnimationState,getStartupSkyTargets").split(',');
}

inline QString categoryFor(const QString& name)
{
	if (name.startsWith("get") || name.startsWith("list") || name == "selftestActions") return QStringLiteral("查询");
	if (name.endsWith("Script") || name == "playScript" || name == "stopScript" || name == "pauseScript" || name == "resumeScript" || name == "continueScript" || name == "sendKey" || name == "getScriptCaptions") return QStringLiteral("脚本");
	if (name.contains("Plugin") || name.startsWith("telescope") || name.startsWith("cycleOcular") || name.startsWith("cycleLens") || name.startsWith("cycleCCD")) return QStringLiteral("插件");
	if (name.contains("Recording") || name.contains("Video")) return QStringLiteral("录制");
	if (name.startsWith("getCommand")) return QStringLiteral("CLI");
	if (name.startsWith("set") || name.startsWith("add") || name.startsWith("delete") || name.startsWith("clear") || name.startsWith("select") || name.startsWith("goto") || name.startsWith("move") || name.startsWith("zoom") || name.startsWith("pan") || name.startsWith("advance")) return QStringLiteral("控制");
	return QStringLiteral("工具");
}

inline bool isRestricted(const QString& name)
{
	if (name == "remindCalendarEvent" || name == "setHapticEnabled" || name == "playHapticFeedback" ||
		name == "setNotificationSubscription" || name == "setNotificationQuietHours") return true;
	if (name == "importObservations" || name == "migrateLegacyObservingRecords") return true;
	return name == "setConfigString" || name == "importConfig" || name == "importScript" || name == "importStarCatalog" || name == "exportConfig" || name == "applyCollaborationSession" || name == "importCollaborationSession" ||
		name == "downloadStarCatalog" || name == "removeStarCatalog" || name == "loadPlugin" || name == "unloadPlugin" || name == "setPluginLoadAtStartup" ||
		name.startsWith("telescope") || name == "setTelescopeLivePosition" || name == "startVideoRecording" || name == "stopVideoRecording" ||
		name == "requestNotificationAuthorization" || name == "publishAstronomyNotification" || name == "cancelAstronomyNotification" ||
		name == "scheduleAstronomyReminder" || name == "scheduleNextSolarTermReminder" || name == "cancelAstronomyReminder" || name == "clearAstronomyReminders" ||
			name == "importNebulaTexture" || name == "removeNebulaTexture" || name == "resetSkyCultureMakerDraft" ||
				name == "removeSkyCultureMakerConstellation" || name == "importSkyCultureMaker" || name == "exportSkyCultureMaker" ||
				name == "importSkyCultureMakerArtwork" || name == "removeSkyCultureMakerArtwork";
}

inline QJsonObject item(const QString& name)
{
	QJsonObject value;
	value["name"] = name;
	value["category"] = categoryFor(name);
	value["description"] = QStringLiteral("通过统一命令总线调用 Stellarium 的 %1 能力").arg(name);
	value["mutatesState"] = !(name.startsWith("get") || name.startsWith("list") || name == "selftestActions");
	value["requiresConfirmation"] = isRestricted(name);
	value["offline"] = name != "downloadStarCatalog";
	if (name.contains("AstronomyReminder") || name == "getNotificationStatus" || name == "requestNotificationAuthorization" || name == "publishAstronomyNotification" || name == "cancelAstronomyNotification")
	{
		value["transport"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("使用 HarmonyOS 通知/后台代理提醒；仅在用户主动授权后执行，不读取设备序列号，不依赖公网。");
		value["offline"] = true;
	}
	value["payload"] = QJsonObject{{"type", "string"}, {"required", false}, {"encoding", "legacy-or-json"}};
	if (name.contains("Haptic") || name == "getCalendarState" || name == "setCalendarMonth" ||
		name == "selectCalendarDay" || name == "selectCalendarEvent" || name == "remindCalendarEvent" || name == "viewCalendarEvent" ||
		name == "loadMoreCalendarEvents" || name == "closeCalendarEvent" || name == "getNotificationSubscriptionState" ||
		name == "setNotificationSubscription" || name == "setNotificationQuietHours")
	{
		value["transport"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("前台天象日历与可关闭的轻触反馈；查询返回实际状态，支持性由设备报告。");
	}
	if (name == "getFormSnapshot" || name == "refreshFormSnapshot")
	{
		value["transport"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("查询本地天象卡片快照，或在前台重算并刷新已添加的卡片；不联网、不读取设备标识，数据按当前星图观测日期和地点计算。");
	}
	if (name == "copyTextToClipboard")
	{
		value["transport"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("主动复制指定文本到系统剪贴板；要求有效隐私同意且应用前台，只写不读，响应返回实际完成结果，不回显文本。CLI 文本上限 32768 字符。");
	}
	if (name == "startGuide" || name == "guideAction" || name == "getGuideState")
	{
		value["category"] = QStringLiteral("交互式天文导览");
		value["executionLayer"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("startGuide: solar-neighbours / deep-sky-discovery; guideAction: next, previous, pause, resume, explore, return, closer, wider, center, auto-on, auto-off, retry, stop. accepted仅受理，getGuideState返回state及lastRequestId/result核对实际完成。");
		if (name == "startGuide") value["examplePayload"] = "solar-neighbours";
		if (name == "guideAction") value["examplePayload"] = "explore";
	}
	if (name == "getAstroPanelState" || name == "setAstroTab" || name == "setAstroGroup" || name == "setAstroFilter" || name == "setAstroScroll" || name == "setAstroEclipseMode" || name == "setOccultationFilter" || name == "gotoOccultationEvent" || name == "selectOccultationEvent" || name == "openOccultationDetail" || name == "closeOccultationDetail" || name == "openOccultationMap" || name == "closeOccultationMap" || name == "openOccultationOptions" || name == "closeOccultationOptions" || name == "setOccultationMapFilter" || name == "setOccultationMapLayer" || name == "setOccultationSearch" || name == "setOccultationPredictKind" || name == "setOccultationPredictOptions" || name == "saveSatelliteTransitToCalendar" || name == "setSatelliteTransitAutoSync" || name == "setSatelliteTransitSavedEntry" || name == "recomputeSatelliteTransitSaved" || name == "removeSatelliteTransitSaved" || name == "saveOccultationToCalendar" || name == "setOccultationCalendarAutoLunar" || name == "setOccultationCalendarEntry" || name == "removeOccultationCalendarEntry")
	{
		value["category"] = QStringLiteral("ArkUI 天文计算");
		value["executionLayer"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("鸿蒙 UI 命令：先打开天文计算面板；accepted 仅表示接收，getAstroPanelState 返回最近面板状态，transitioning=false 表示切换结束而非计算完成；saveOccultationToCalendar [name] 保存当前掩星结果快照并导入天象日历；setOccultationCalendarAutoLunar on|off 开关自动月掩亮星（≤3 等、滚动 30 天、当前站点）；setOccultationCalendarEntry <entryId>|include|on|off 切换掩星保存条目的日历导入；removeOccultationCalendarEntry <entryId> 删除手动掩星保存条目；getAstroPanelState 回读 occultationCalendar* 字段；setAstroEclipseMode 0..2 进入食凌现象工具页并切换日食/月食/行星凌日模式（3/4 为兼容别名，分别转到卫星凌掩/掩星计算页）；openOccultationDetail selected|first|next|prev|<occl事件ID> 打开日月食/行星凌日/卫星/预报统一事件详情页（含接触时刻、地图与过境详情）；closeOccultationDetail 返回列表；openOccultationMap/closeOccultationMap 打开/关闭当前详情的事件全屏地图（行星凌日与卫星/预报掩星）；openOccultationOptions/closeOccultationOptions 打开/关闭弹窗式筛选选项；setOccultationSearch satellites=...;targets=...;custom=...;radius=...;days=...;minAlt=...;localVisible=0|1 直接应用卫星搜寻参数并重新扫描；setOccultationPredictKind lunar|planet|asteroid 切换掩星计算遮掩体类别；setOccultationPredictOptions days=30;magLimit=10;minAlt=10;maxSunAlt=-6;maxDistanceKm=300;minDurationSec=0;minDiameterKm=0;minDropMag=0;localVisible=0|1 应用本机掩星预报参数并重算；gotoOccultationEvent first|<jd>|occl事件ID[|local] 统一查看日月食/行星凌日/卫星/预报事件：日食默认移动到最佳观测点（local 留本地），先落到食前一天再星轨过场；月食留当前观测点；setOccultationFilter all|localVisible 切换事件列表的本地可见筛选，setOccultationFilter kind|all|... 切换掩星预报类型筛选；saveSatelliteTransitToCalendar [name] 保存当前卫星凌掩条件与结果快照并导入天象日历；setSatelliteTransitAutoSync on|off 开关当前筛选自动计算同步；setSatelliteTransitSavedEntry <entryId>|include|on|off 或 <entryId>|autoUpdate|on|off 切换保存条目日历导入/星历更新自动重算；recomputeSatelliteTransitSaved auto|first|<entryId> 重新计算保存条目；removeSatelliteTransitSaved <entryId> 删除命名条目；getAstroPanelState 回读 satelliteTransitSaved* 字段；getAstroPanelState/getOccultationMapState 回读 occultationDetailEventId/eclipseMapJd/eclipseMapReady/occultationMapLayers/occultationPredictKind/occulter/targetType 等状态");
		if (name == "setAstroTab") value["examplePayload"] = "7";
		else if (name == "setAstroGroup") value["examplePayload"] = "0";
		else if (name == "setAstroFilter") value["examplePayload"] = "period|morning";
		else if (name == "setAstroScroll") value["examplePayload"] = "380";
		else if (name == "setAstroEclipseMode") value["examplePayload"] = "1";
		else if (name == "gotoOccultationEvent") value["examplePayload"] = "first";
		else if (name == "setOccultationFilter") value["examplePayload"] = "localVisible";
		else if (name == "openOccultationDetail") value["examplePayload"] = "selected";
		else if (name == "setOccultationSearch") value["examplePayload"] = "satellites=48274,25544,20580;targets=sun,moon;radius=50;days=15;minAlt=0";
		else if (name == "setOccultationPredictKind") value["examplePayload"] = "moon";
		else if (name == "setOccultationPredictOptions") value["examplePayload"] = "days=30;magLimit=10;minAlt=10;maxSunAlt=-6";
		else if (name == "saveOccultationToCalendar") value["examplePayload"] = "Bright lunar occultations";
		else if (name == "setOccultationCalendarAutoLunar") value["examplePayload"] = "on";
		else if (name == "setOccultationCalendarEntry") value["examplePayload"] = "auto-lunar-bright|include|off";
		else if (name == "removeOccultationCalendarEntry") value["examplePayload"] = "manual-occ-1234";
	}
	if (name == "getOccultationEvents" || name == "getOccultationEvent" || name == "computeOccultationLocal" || name == "getOccultationMapState")
	{
		value["category"] = QStringLiteral("ArkUI 天文计算");
		value["executionLayer"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("统一掩凌事件 CLI：getOccultationEvents 查询事件 JSON（fromJd/toJd/kinds/observerPlanet/localVisibleOnly/limit，支持日/月食、行星凌日、卫星凌日/凌月与本地掩星预报）；getOccultationEvent 按 eventId 或 jd 取最近事件；computeOccultationLocal 按事件/类型+JD+经纬度重算本地食况/行星凌日 C1–C4/卫星凌日/掩星接触；getOccultationMapState 回读统一地图状态（mapPhase/layers/eventId 等）");
		if (name == "getOccultationEvents") value["examplePayload"] = R"({"fromJd":2461340.5,"toJd":2461370.5,"kinds":["solar-eclipse","lunar-eclipse"],"limit":20})";
		else if (name == "getOccultationEvent") value["examplePayload"] = R"({"eventId":"occl:solar-eclipse:sun:moon:20260812T172446Z"})";
		else if (name == "computeOccultationLocal") value["examplePayload"] = R"({"kind":"planetary-transit","planet":"Mercury","jd":2461340.5,"lat":22.5431,"lon":114.0579})";
		else if (name == "getOccultationMapState") value["examplePayload"] = "";
	}
	if (name == "getSatelliteTransits" || name == "computeSatelliteTransitLocal" || name == "importOccultationData" ||
		name == "getOccultationForecasts" || name == "getOccultationDataStatus" || name == "computeOccultationForecastLocal" ||
		name == "computePlanetaryTransitLocal" ||
		name == "getOccultationBand" || name == "predictLocalOccultations" || name == "getLocalOccultationPredictions" ||
		name == "getOccultationPredictorDataStatus")
	{
		value["category"] = QStringLiteral("掩凌事件");
		value["executionLayer"] = QStringLiteral("native");
		if (name == "getSatelliteTransits")
		{
			value["description"] = QStringLiteral("扫描卫星凌日/凌月/凌行星走廊：JSON satellites/fromJd/toJd/lat/lon/travelRadiusKm/targets=[sun|moon|mercury|venus|mars|jupiter|saturn]/minTargetAltitudeDeg/limit（最长 15 天）；CSS/ISS 等已绑定有效 OEM 时优先用 OEM 高精度星历（用户导入 > 官方在线），窗口外或其他卫星自动回退 TLE/SGP4；返回稳定事件 ID、中心线/南北界、持续时间、角直径、受照/地影、propagationSource/oem* 元数据与置信度，以及 satellites 来源状态；不联网。");
			value["examplePayload"] = R"({"satellites":["25544"],"fromJd":2461350.5,"toJd":2461351.5,"lat":39.9,"lon":116.4,"travelRadiusKm":300})";
		}
		else if (name == "computeSatelliteTransitLocal")
		{
			value["description"] = QStringLiteral("对任意 WGS84 站点重算卫星凌日/凌月局部接触时刻、持续时间、角直径、方位高度、太阳高度与地影状态；支持 satelliteId+target+jd 或 eventId+lat/lon；优先 OEM（窗口内）否则回退 TLE/SGP4，并返回 propagationSource/oem* 来源与置信度字段。");
		}
		else if (name == "importOccultationData")
		{
			value["description"] = QStringLiteral("导入本地掩星预报 JSON（content 或 path；schema ohos-occultation-forecast-v1），校验并合并到用户目录，返回 added/updated/removed/unchanged/failed 预览；不联网。");
			value["requiresConfirmation"] = true;
			value["mutatesState"] = true;
		}
		else if (name == "getOccultationForecasts")
		{
			value["description"] = QStringLiteral("查询已导入的月掩星/小行星掩星预报（kind/fromJd/toJd/limit），返回规范化事件、来源/许可/署名与 revision；不联网。");
		}
		else if (name == "getOccultationDataStatus")
		{
			value["description"] = QStringLiteral("回读卫星 TLE 目录年龄/来源、OEM 可用性/覆盖/来源/有效期与置信度，以及本地掩星预报库的 provider/revision/license/attribution/计数；不联网。");
		}
		else if (name == "computeOccultationForecastLocal")
		{
			value["description"] = QStringLiteral("对预报事件按站点重算：月掩星输出平均月缘 D/R、目标/太阳/月亮高度与月光；小行星掩星在星位/轨道速率/直径/距离齐全时输出接触时刻/弦长/持续时间，不足时仅给可见性与带内判断并标记 limitedData。");
		}
		else if (name == "computePlanetaryTransitLocal")
		{
			value["description"] = QStringLiteral("按行星（水星/金星）+事件 JD/事件 ID + WGS84 站点计算行星凌日当地 C1–C4 接触时刻、内外接触可见性、食分、太阳高度与可见时长；不联网。");
		}
		else if (name == "getOccultationBand")
		{
			value["description"] = QStringLiteral("按 eventId 返回简化带形（centralPath/northLimit/southLimit/graze/uncertaintyPolygon/bestPoint）；卫星事件按 OEM 优先（窗口外回退 TLE/SGP4）重算走廊并返回 propagationSource/oem*/source/revision，掩星预报取本地库。");
		}
		else if (name == "predictLocalOccultations")
		{
			value["description"] = QStringLiteral("端侧本机掩星预报：LocalOccultationPredictionRequest JSON（kind/lat/lon/altitudeM/fromJd/toJd/magLimit/minAltitudeDeg/maxSunAltitudeDeg 等）；分片长任务返回 pending/progress/total，完成返回 events；payload {\"cancel\":true} 取消；不联网。");
			value["examplePayload"] = R"({"kind":"lunar-occultation","latitude":22.915,"longitude":113.204,"fromJd":2461390.5,"toJd":2461420.5,"magLimit":10,"minAltitudeDeg":10,"maxSunAltitudeDeg":-6})";
		}
		else if (name == "getLocalOccultationPredictions")
		{
			value["description"] = QStringLiteral("读取最近一次本机掩星预报结果（可按 kind 过滤）；不联网。");
		}
		else if (name == "getOccultationPredictorDataStatus")
		{
			value["description"] = QStringLiteral("回读本机预报数据状态：lunar-stars / sky-stars 星表索引版本、星数、星等上限、历元、sha256、来源/许可/署名；不联网。");
		}
	}
	if (name == "getUiPanelState")
	{
		value["category"] = QStringLiteral("ArkUI 面板");
		value["executionLayer"] = QStringLiteral("ArkUI");
		value["description"] = QStringLiteral("鸿蒙 UI 命令：回读主窗口当前面板状态（panel/visible/expanded/navigationDepth/editable）。openUiPanel 与 closeUiPanel 只返回 accepted，断言面板是否真的打开/关闭需要读这一条。");
	}
	else if (name == "captureObservingHero")
	{
		value["description"] = QStringLiteral("按记录时刻离屏渲染目标天区为 PNG（观测列表分享主图）。JSON: name/raHours/decDegrees/jd/marginPercent/width/height/satellite；行星按含环角径加留白取景，卫星使用宽视野并保留轨道线；渲染后恢复时间、视角、FOV 与显示开关。");
		value["examplePayload"] = R"({"name":"Pleiades","jd":2461045.123,"marginPercent":80,"width":1080,"height":1920,"satellite":false})";
	}
	else if (name == "getObservingPlannerState")
	{
		value["description"] = QStringLiteral("读取观测计划、活动计划目标（含跨全部观测列表推导的已观测次数/最近时间/地点/星等摘要）、观测记录列表与活动列表条目快照。");
	}
	else if (name == "appendObservationEntry")
	{
		value["description"] = QStringLiteral("记录一次观测：C++ 采集当前 UTC JD、StelLocation 行、J2000 坐标、星等、FOV 与地景；JSON 可覆盖 listId/target/magnitude/notes/jd/timeMode，addToPlan 默认 true。重复目标保留为独立条目。");
		value["examplePayload"] = R"({"listId":"","target":{"designation":"M 42","name":"Great Orion Nebula","type":"Nebula"},"notes":"","addToPlan":true})";
	}
	else if (name == "replayObservation")
	{
		value["description"] = QStringLiteral("复现一次观测：恢复记录的地点行/UTC JD/FOV/地景并居中目标；带 TLE 的人造卫星安装临时回放卫星，按记录 TLE 绘制该时刻与前后轨道且不写入卫星目录。JSON: jd/locationLine/landscapeID/fov/target{designation,name,nameI18n,type,objtype,ra,dec}/tle{line1,line2}。");
		value["examplePayload"] = R"replay({"jd":2461386.2,"locationLine":"Beijing\tBeijing\tEastern Asia\tX\t18960\t39.904202N\t116.407402E\t43\t0.0066\tAsia/Shanghai\tEarth\t","fov":1.2,"target":{"designation":"ISS (ZARYA)","name":"ISS (ZARYA)","type":"Artificial","ra":"12h28m29s","dec":"+07d34m00s"},"tle":{"line1":"1 25544U ...","line2":"2 25544 ..."}})replay";
	}
	else if (name == "clearReplayObservation")
	{
		value["description"] = QStringLiteral("清除 replayObservation 注入的临时回放卫星；不写入卫星目录、不影响实时卫星列表。");
	}
	else if (name == "getReplayObservationState")
	{
		value["description"] = QStringLiteral("查询临时回放卫星是否仍有效；回包 {ok, active, name?}。时间恢复/跳转或观测地点改变后原生自动清理，ArkUI 用它隐藏“复现中”退出条。");
	}
	else if (name == "importObservations" || name == "exportObservationList")
	{
		value["description"] = QStringLiteral("导入 .sol/.ol/旧 JSON（strategy=append|replace|copy，mode=logs|plan）或导出当前 .sol/全部 .ol；只处理 JSON 内容，文件选择与保存路径由 ArkTS 端口负责。");
	}
	else if (name == "migrateLegacyObservingRecords")
	{
		value["description"] = QStringLiteral("把旧 OHOS Preferences observingList 负载迁移为默认观测计划目标与「历史观测记录」条目；迁移前写备份，成功后记录版本。");
	}
	else if (name == "searchObject") value["examplePayload"] = "M31";
	else if (name == "setFOV" || name == "setFieldOfView") value["examplePayload"] = "45";
	else if (name == "setJulianDate")
	{
		value["description"] = QStringLiteral("设置模拟时间；payload 使用 jd|数值 或 mjd|数值，MJD = JD - 2400000.5");
		value["examplePayload"] = "mjd|51544.50000";
	}
	else if (name == "getObserverPlanetList")
	{
		value["description"] = QStringLiteral("返回原版 LocationDialog 的全部天体：planets 为英文名数组；observerPlanets 为 {name,displayName,mapTexture} 数组，地图使用引擎纹理相对文件名，Earth 为空串。");
	}
	else if (name == "setObserverPlanet")
	{
		value["description"] = QStringLiteral("planetName[|lat|lon|alt[|name]]；只传天体名保留当前坐标。经纬度须有限且在 ±90/±180 度内，海拔为 int32 整数米。跨天体复用引擎自动地景及 observer 跟踪，同天体微调保留地景。返回 planetName/locationName/latitude/longitude/altitude 和实际 landscapeID。");
		value["examplePayload"] = "Mars|18.65|77.58|-2500|Jezero";
	}
	else if (name == "setLocation")
	{
		value["description"] = QStringLiteral("name|lat|lon|alt；在当前观测天体上设置坐标，保留地景。经纬度须有限且在 ±90/±180 度内，海拔为 int32 整数米；返回全局状态。");
		value["examplePayload"] = "Beijing|39.9042|116.4074|43";
	}
	else if (name == "setLocationCoords")
	{
		value["description"] = QStringLiteral("lat,lon[,alt] 或 lat|lon[|alt]；在当前观测天体微调坐标，保留地景；省略海拔为 0。经纬度须有限且在 ±90/±180 度内，海拔为 int32 整数米。");
		value["examplePayload"] = "39.9042|116.4074|43";
	}
	else if (name == "setSkyDisplaySetting")
	{
		value["description"] = QStringLiteral("setting|value；environmentMode:0无/1仅地面/2大气和地面；realisticStarVisibility:1真实可见性/0白天恒星教学显示；vividAtmosphere:1绚丽大气/0原始渲染；zoomFadeEnvironment:1缩放特写(FOV 10°→2°)自动淡出大气与实景地景/0保留物理模拟；auroraEnabled:1极光视觉效果/0关闭；auroraStyle:0经典绿幕/1红绿磁暴/2紫韵光柱/3蓝绿极夜。其它天空参数兼容原有设置。getState回读当前值，environmentMode=3表示自定义仅大气。");
		value["examplePayload"] = "vividAtmosphere|1";
	}
	else if (name == "setPluginLoadAtStartup")
	{
		value["description"] = QStringLiteral("兼容旧客户端的插件启动命令；当前内置插件统一随应用启动加载，payload 中的 0 不再关闭插件");
		value["examplePayload"] = "Satellites|1";
	}
	else if (name == "selectAt") value["examplePayload"] = "720|480|1440|960|touch";
	else if (name == "probeSelectAt") value["examplePayload"] = "720|480|1440|960|touch";
	else if (name == "setTouchPickRadius") value["examplePayload"] = "66";
	else if (name == "setPointerPosition")
	{
		value["description"] = QStringLiteral("更新星图上的触摸/鼠标指针位置，供指针坐标插件实时投影；仅保存在本地，不读取设备标识");
		value["examplePayload"] = "720|480";
	}
	else if (name == "setActionChecked") value["examplePayload"] = "actionShow_Stars|1";
	else if (name == "getConstellationArtStatus")
	{
		value["description"] = QStringLiteral("诊断当前星空文化的插画、3D 模型顶点/三角形数量、实际绘制模式和视口可见状态");
		value["examplePayload"] = "Ori";
	}
	else if (name == "setSkyCultureVisualSetting")
	{
		value["description"] = QStringLiteral("设置星空文化视觉参数；constellationArt3d|1 启用本地 3D 模型预览，constellationLineCenterAnim|1 启用居中连线动画（仅在星座与模型同现画面中心时播放）");
		value["examplePayload"] = "constellationArt3d|1";
	}
	else if (name == "getSatelliteDetail")
	{
		value["description"] = QStringLiteral("读取单颗卫星的离线身份、发射资料、当前观测、轨道参数和下一次过境");
		value["examplePayload"] = "25544";
	}
	else if (name == "getSatellitePasses")
	{
		value["description"] = QStringLiteral("使用本地 TLE 计算指定卫星未来过境；不下载数据");
		value["examplePayload"] = "{\"id\":\"25544\",\"hours\":24,\"limit\":5,\"minElevation\":10,\"visibleOnly\":true}";
	}
	else if (name == "getStarlinkTrainPasses")
	{
		value["description"] = QStringLiteral("基于本地星历实时检测新发射的紧致星链列车编队并计算高仰角可见过境；不下载数据");
		value["examplePayload"] = "{\"hours\":48,\"minElevation\":20}";
	}
	else if (name == "getSatelliteSources")
	{
		value["description"] = QStringLiteral("读取卫星 TLE 来源和更新策略；远程来源在鸿蒙离线包中只保存不下载");
		value["examplePayload"] = "";
	}
	else if (name == "setSatelliteSources")
	{
		value["description"] = QStringLiteral("保存卫星 TLE 来源；支持 file/http/https，重复或含用户信息的 URL 会被拒绝");
		value["examplePayload"] = "{\"sources\":[{\"url\":\"file:///data/local/tmp/stations.tle\",\"addNew\":true}]}";
	}
	else if (name == "setSatelliteUpdateSetting")
	{
		value["description"] = QStringLiteral("设置卫星自动添加、自动删除、自动显示、更新周期和在线更新开关；鸿蒙离线包强制关闭在线更新");
		value["examplePayload"] = "{\"autoAddEnabled\":true,\"autoRemoveEnabled\":false,\"autoDisplayEnabled\":true,\"updateFrequencyHours\":72}";
	}
	else if (name == "importSatelliteTle")
	{
		value["description"] = QStringLiteral("导入本地 TLE/CSV 文件并更新卫星目录；不访问网络");
		value["examplePayload"] = "{\"paths\":[\"/data/local/tmp/stations.tle\"]}";
	}
	else if (name == "importSatelliteOem")
	{
		value["description"] = QStringLiteral("导入本地 CCSDS OEM 高精度星历（支持 KVN/XML/ZIP/GZ、多坐标系与多时间系自动换算），并持久化覆盖指定卫星的轨道递推；不访问网络");
		value["examplePayload"] = "{\"path\":\"/data/local/tmp/CSS_OEM.zip\",\"noradId\":\"48274\"}";
	}
	else if (name == "listSatelliteOems")
	{
		value["description"] = QStringLiteral("列出当前生效的所有高精度 OEM 星历（含用户手动导入与官方在线镜像），不访问网络");
		value["examplePayload"] = "";
	}
	else if (name == "removeSatelliteOem")
	{
		value["description"] = QStringLiteral("移除指定 NORAD 编号的用户导入 OEM 星历，并自动回退到官方镜像 OEM 或 SGP4/TLE");
		value["examplePayload"] = "{\"noradId\":\"48274\"}";
	}
	else if (name == "refreshSatelliteCatalog")
	{
		value["description"] = QStringLiteral("按已配置来源刷新卫星目录；鸿蒙离线包明确拒绝网络刷新，请改用本地 TLE 导入");
		value["examplePayload"] = "";
	}
	else if (name == "getObjectDetailModel")
	{
		value["description"] = QStringLiteral("读取选中天体详情媒体的 3D 模型能力契约；星座暂无已安装模型时返回 planned 和二维绘图回退");
	}
	else if (name == "getTelescopeControl")
	{
		value["description"] = QStringLiteral("读取所选 LX200 设备的传输方式和本机/局域网范围；只做校验，不建立连接");
		value["examplePayload"] = "{\"slot\":1}";
	}
	else if (name == "getTelescopeProfiles")
		value["description"] = QStringLiteral("列出 1–9 号望远镜设备槽、默认设备及当前构建可用和未移植的协议；不建立连接");
	else if (name == "saveTelescopeProfile")
	{
		value["description"] = QStringLiteral("新增或更新一个本地持久化的 LX200 TCP 设备配置；保存配置不建立连接");
		value["examplePayload"] = "{\"slot\":1,\"name\":\"LX200\",\"protocol\":\"lx200_tcp\",\"deviceModel\":\"Meade LX200 (compatible)\",\"host\":\"192.168.1.80\",\"port\":4030,\"equinox\":\"J2000\",\"commandDelayMs\":0,\"circles\":[1,2,4]}";
	}
	else if (name == "deleteTelescopeProfile" || name == "selectTelescopeProfile")
		value["examplePayload"] = "1";
	else if (name == "testTelescopeConnection")
	{
		value["description"] = QStringLiteral("仅在用户主动调用时测试所选设备的 TCP 可达性，不发送转向或同步命令；拒绝公网和未分类端点");
		value["examplePayload"] = "{\"slot\":1}";
	}
	else if (name == "getTelescopePosition")
	{
		value["description"] = QStringLiteral("用户主动读取所选望远镜的当前赤经赤纬；真实 LX200 使用 :GR/:GD，离线模拟设备返回模拟位置");
		value["examplePayload"] = "{\"slot\":1}";
	}
	else if (name == "centerScreenOnTelescope")
	{
		value["description"] = QStringLiteral("读取所选望远镜当前位置并将星图平滑居中到该位置");
		value["examplePayload"] = "{\"slot\":1}";
	}
	else if (name == "retryDeepSkyImages")
		value["description"] = QStringLiteral("重新尝试解码当前视野中失败的离线深空资料图，不重载整套图库");
	else if (name == "getNebulaTextureStatus")
		value["description"] = QStringLiteral("诊断星云纹理插件的离线配置、图片文件、解码、四角映射和运行时图层状态");
	else if (name == "getSurveyState")
		value["description"] = QStringLiteral("读取 HiPS 与 TOAST 巡天图层的开关、目录加载状态和当前选中数量；不主动下载巡天瓦片");
	else if (name == "getSpectralDatasets" || name == "listSpectralDatasets")
		value["description"] = QStringLiteral("列出首批真实多波段巡天数据集及覆盖、来源和当前加载状态；不自动请求数据");
	else if (name == "getSpectralState")
		value["description"] = QStringLiteral("读取当前多波段图层、加载状态和错误；与普通 HiPS 巡天状态分开");
	else if (name == "setSpectralView")
	{
		value["description"] = QStringLiteral("用户主动打开或关闭一个真实多波段 HiPS 图层；首次打开才请求对应 properties 和可见瓦片");
		value["examplePayload"] = "{\"id\":\"rass-xray\",\"enabled\":true}";
	}
	else if (name == "loadHipsCatalog")
	{
		value["description"] = QStringLiteral("用户主动拉取在线 HiPS 巡天目录（默认优先 China-VO 国内节点，可选 ESA/全源）");
		value["examplePayload"] = "{\"source\":\"china-vo\",\"force\":false}";
	}
	else if (name == "getHipsCatalog")
	{
		value["description"] = QStringLiteral("读取已拉取的在线 HiPS 巡天列表与自定义源（支持关键词检索，不主动联网）");
		value["examplePayload"] = "{\"query\":\"sdss\",\"limit\":60}";
	}
	else if (name == "setHipsSurvey")
	{
		value["description"] = QStringLiteral("按 URL 打开或关闭指定在线/自定义 HiPS 巡天（与内置 9 波段单选互斥）");
		value["examplePayload"] = "{\"url\":\"https://hips.china-vo.org/m/CDS_P_SDSS9_color\",\"enabled\":true}";
	}
	else if (name == "manageCustomHipsSource")
	{
		value["description"] = QStringLiteral("添加或移除用户自定义在线 HiPS 巡天 URL 并持久化到本地配置");
		value["examplePayload"] = "{\"action\":\"add\",\"url\":\"https://hips.china-vo.org/bass-dr3-image\",\"title\":\"BASS DR3\"}";
	}
	else if (name == "closeSpectralView")
		value["description"] = QStringLiteral("关闭多波段图层并取消其可见瓦片绘制，不删除缓存");
	else if (name == "setSpectralLens")
	{
		value["description"] = QStringLiteral("控制 Sky Guide 风格圆形多光谱透视放大镜的位置、半径、波段与 1x/2x 放大倍率");
		value["examplePayload"] = "1|finkbeiner-ha|0.50|0.44|0.22|1.0";
	}
	else if (name == "getSpectralLensState")
		value["description"] = QStringLiteral("读取当前多光谱透视放大镜的开关、波段、归一化屏幕坐标、半径与倍率状态");
	else if (name == "listNebulaTextures")
		value["description"] = QStringLiteral("列出用户导入的星云纹理及图片、解码、映射状态；不包含内置深空图库");
	else if (name == "importNebulaTexture")
	{
		value["description"] = QStringLiteral("导入本地图片并立即刷新自定义深空纹理；省略坐标时使用当前视野中心和 FOV 建立初始映射，全程离线");
		value["examplePayload"] = "{\"sourcePath\":\"/data/storage/el2/base/files/imports/m42.png\",\"angularWidthDeg\":2.0,\"maxBrightness\":13.5}";
	}
	else if (name == "gotoNebulaTexture" || name == "removeNebulaTexture" || name == "validateNebulaTexture")
		value["examplePayload"] = "m42_20260901_120000_000.png";
	else if (name == "importScript")
	{
		value["description"] = QStringLiteral("从设备可读路径导入离线 .ssc 脚本到用户脚本目录；不执行脚本内容");
		value["examplePayload"] = "/data/local/tmp/example.ssc";
	}
	else if (name == "importStarCatalog")
	{
		value["description"] = QStringLiteral("手动导入本地星表 .cat 并热加载；按 MD5 识别目标级（不看文件名），并校验前置级，识别或加载失败即拒绝（payload 为沙箱内源文件路径）");
		value["examplePayload"] = "/data/storage/el2/base/files/imports/stars_6_1v0_4.cat";
	}
	else if (name == "cancelStarCatalogDownload")
		value["description"] = QStringLiteral("取消当前进行中的星表下载并保留 .part 断点缓存以便后续续传");
	else if (name == "removeStarCatalog")
	{
		value["description"] = QStringLiteral("卸载并删除最高已加载的扩展星表（stars5..stars8）以释放设备存储空间");
		value["examplePayload"] = "stars5";
	}
	else if (name == "getSkyCultureMakerDraft")
		value["description"] = QStringLiteral("读取离线星空文化制作器草稿、撤销状态和草稿路径");
	else if (name == "saveSkyCultureMakerDraft")
	{
		value["description"] = QStringLiteral("保存完整星空文化制作器 JSON 草稿，并返回结构化校验结果");
		value["examplePayload"] = QStringLiteral("{\"id\":\"custom_example\",\"name\":\"示例星空文化\",\"author\":\"作者\",\"license\":\"CC BY 4.0\",\"region\":\"Eastern Asia\",\"classification\":[\"traditional\"],\"native_lang\":\"zh_CN\",\"constellations\":[]}");
	}
	else if (name == "addSkyCultureMakerConstellation")
		value["examplePayload"] = QStringLiteral("{\"id\":\"example\",\"english\":\"Example\",\"native\":\"示例\"}");
	else if (name == "updateSkyCultureMakerConstellation")
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\",\"native\":\"新名称\"}");
	else if (name == "removeSkyCultureMakerConstellation") value["examplePayload"] = "example";
	else if (name == "addSkyCultureMakerLine")
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\",\"hips\":[32349,30438]}");
	else if (name == "addSkyCultureMakerSelectedStar")
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\",\"lineIndex\":0}");
	else if (name == "importSkyCultureMakerArtwork")
	{
		value["description"] = QStringLiteral("把本地图片复制到星空文化草稿并关联指定星座；全程离线，返回图片尺寸和草稿");
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\",\"sourcePath\":\"/data/storage/el2/base/files/imports/example.png\"}");
	}
	else if (name == "setSkyCultureMakerArtworkAnchor")
	{
		value["description"] = QStringLiteral("设置艺术图的三个像素锚点之一；可传 hip，省略时使用星图当前选中的 HIP 恒星");
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\",\"anchorIndex\":0,\"x\":120,\"y\":80,\"hip\":32349}");
	}
	else if (name == "removeSkyCultureMakerArtwork")
		value["examplePayload"] = QStringLiteral("{\"constellationId\":\"example\"}");
	else if (name == "validateSkyCultureMakerDraft")
		value["description"] = QStringLiteral("严格校验文化元数据、年代、星座 ID、折线和本地 HIP 星表引用；payload 留空时校验已保存草稿");
	else if (name == "exportSkyCultureMaker")
		value["description"] = QStringLiteral("在应用用户目录导出标准 Stellarium 星空文化 ZIP，包含 index.json、description.md 和可继续编辑的草稿");
	else if (name == "importSkyCultureMaker")
	{
		value["description"] = QStringLiteral("从设备可读路径导入标准 Stellarium 星空文化 ZIP 为离线草稿");
		value["examplePayload"] = "/data/storage/el2/base/files/imports/example.zip";
	}
	else if (name == "getScriptList")
	{
		value["description"] = QStringLiteral("列出内置和用户脚本；默认返回完整元数据，payload=summary 只返回文件名和数量，适合日志传输");
		value["examplePayload"] = "summary";
	}
	else if (name == "getScriptCaptions")
		value["description"] = QStringLiteral("读取脚本运行时的已本地化屏幕字幕；鸿蒙端由 ArkUI 在安全区内统一显示");
	else if (name == "getPluginList")
	{
		value["description"] = QStringLiteral("列出随 HAP 编译的插件；默认返回完整元数据，payload=summary 只返回运行/启动状态，适合日志传输");
		value["examplePayload"] = "summary";
	}
	else if (name == "pauseScript" || name == "resumeScript")
	{
		value["description"] = QStringLiteral("控制原生脚本暂停或继续；Qt 6 脚本引擎不支持这两项操作，会返回 supported=false");
	}
	else if (name == "getWutTargets") value["examplePayload"] = "{\"category\":\"planets\"}";
	else if (name == "getPolarScopeData") value["description"] = QStringLiteral("读取实时极轴镜分划数据，包括天极/极星屏幕投影、时角和钟面位置；星空由 Stellarium 原生渲染");
	else if (name == "getAstroCalcContext") value["description"] = QStringLiteral("读取离线天文计算上下文，包括观测星体、地点、时区、儒略日、平/视恒星时、时间方程和太阳/伴星当前高度方位");
	else if (name == "getCalendarsData")
	{
		value["description"] = QStringLiteral("读取当前或指定儒略日的世界多历法对照（公历、儒略历、中国农历、伊斯兰历、希伯来历、波斯历、藏历、印度历、玛雅历等）");
		value["examplePayload"] = "{\"jd\":2460780.0}";
	}
	else if (name == "setCalendarSetting")
	{
		value["description"] = QStringLiteral("切换世界历法屏幕叠加显示，或按公历/儒略历日期跳转星图时刻（enabled|1、jumpGregorian|2026-06-21、jumpJulian|1582-10-04）");
		value["examplePayload"] = "enabled|1";
	}
	else if (name == "getMinorBodies")
	{
		value["description"] = QStringLiteral("离线查询已加载的太阳系小天体（彗星、小行星、矮行星、外海王星天体）与实时星等、日心距离和轨道周期");
		value["examplePayload"] = "{\"category\":\"comet\",\"query\":\"\",\"limit\":80}";
	}
	else if (name == "importMinorBodies")
	{
		value["description"] = QStringLiteral("离线管理太阳系小天体目录：一键导入内置千颗彗星库、解析 MPC 单行轨道根数、移除自定义小天体或恢复默认目录");
		value["examplePayload"] = "{\"action\":\"importBundledComets\"}";
	}
	else if (name == "getPlanetaryNomenclature")
	{
		value["description"] = QStringLiteral("离线检索随包 16,000+ IAU 行星表面地貌（月球、火星、水星、金星、谷神星、灶神星、火卫一及木土冥卫星等环形山、月海、火山、峡谷与着陆点）");
		value["examplePayload"] = "{\"planet\":\"Moon\",\"category\":\"all\",\"query\":\"\",\"limit\":80}";
	}
	else if (name == "flyToNomenclature")
	{
		value["description"] = QStringLiteral("一键飞抵指定行星表面地貌（自动开启地貌标注与环形山轮廓并缩放至合适望远镜视场）");
		value["examplePayload"] = "{\"planet\":\"Moon\",\"englishName\":\"Tycho\"}";
	}
	else if (name == "setNomenclatureSetting")
	{
		value["description"] = QStringLiteral("设置行星表面地貌标注选项（showLabels、outlineCraters、terminatorOnly、hideLocal）");
		value["examplePayload"] = "{\"setting\":\"outlineCraters\",\"value\":true}";
	}
	else if (name == "setPolarScopeOverlay")
	{
		value["description"] = QStringLiteral("在原生星图渲染帧中显示或隐藏极轴镜分划；payload 使用 active|水平翻转|垂直翻转");
		value["examplePayload"] = "1|0|0";
	}
	else if (name == "getStargazingCondition")
	{
		value["description"] = QStringLiteral("读取当前离线观星条件快照（太阳/月亮高度、月面照度、当前光害 Bortle 等级与按城市库人口/距离离线估算的本地 Bortle）");
	}
	else if (name == "getCommandSchema") value["examplePayload"] = "getTimeInfo";
	return value;
}

inline QJsonArray all()
{
	QJsonArray result;
	for (const QString& name : names()) result.append(item(name));
	return result;
}

inline QJsonObject schema(const QString& command)
{
	if (!names().contains(command)) return QJsonObject();
	QJsonObject result = item(command);
	result["protocol"] = QStringLiteral("StellariumOhos_command");
	result["transport"] = QStringLiteral("local-hdc-aa-want");
	result["result"] = QJsonObject{{"type", "object"}, {"required", QJsonArray{"ok"}}};
	return result;
}

}
