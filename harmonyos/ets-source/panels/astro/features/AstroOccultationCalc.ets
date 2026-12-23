// 掩星计算工具页（tab 11 / occultationCalc）。
// 过渡期承接既有本地掩星预报导入/重算列表与详情（切片 3/4 替换为端侧本机计算）；
// 通过窄接口 AstroOccultationCalcHost 与宿主隔离，不依赖旧食凌现象页。

import { ObservationPlanTargetInput, SatelliteTransitItem, OccultationForecastItem, OccultationGenericProbe } from '../../../pages/StellariumTypes'
import { OccultationViewRequest } from '../../../common/derive/occultationView'
import { MapDialogLayout, defaultMapDialogLayout } from '../../../common/derive/mapChrome'
import { SatelliteTransitStore } from '../../../state/SatelliteTransitStore'
import { SatelliteTransitSavedStore } from '../../../state/SatelliteTransitSavedStore'
import { OccultationPredictStore } from '../../../state/OccultationPredictStore'
import { OccultationCalendarStore } from '../../../state/OccultationCalendarStore'
import { OccultationEventsPanel } from '../OccultationEventsPanel'

export interface AstroOccultationCalcHost {
  setOccultationLocalVisibleOnly: (enabled: boolean) => void
  loadOccultationForecasts: () => void
  pickOccultationForecast: () => void
  removeImportedForecastData: () => void
  openExternalMap: (name: string, latitude: number, longitude: number) => void
  executeOccultationView: (request: OccultationViewRequest) => void
  computeForecastLocal: () => void
  selectOccultationEvent: (id: string) => void
  cycleOccultationEvent: (direction: number) => void
  setOccultationMapFilter: (filter: string) => void
  toggleOccultationMapLayer: (layer: string) => void
  setOccultationMapOpen: (open: boolean) => void
  jumpToForecastEvent: (item: OccultationForecastItem, localOnly: boolean, phase?: string) => void
  probeOccultationLocalAt: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  describePlace: (lat: number, lon: number) => string
  setOccultationForecastKindFilter: (filter: string) => void
  startLocalPredict: () => void
  cancelLocalPredict: () => void
  setPredictKind: (kind: string) => void
  setPredictTargetType: (targetType: string) => void
  applyPredictOptions: (days: number, magLimit: number, minAltitudeDeg: number, maxSunAltitudeDeg: number,
    maxDistanceKm: number, minDurationSec: number, minDiameterKm: number, minDropMag: number,
    objectQuery: string) => void
  openOccultationDetail: (eventId: string) => void
  closeOccultationDetail: () => void
  openOccultationOptions: () => void
  closeOccultationOptions: () => void
  openExternalUrl: (url: string) => void
  saveOccultationToCalendar: () => void
  toggleSatelliteTransitEventInCalendar: (item: SatelliteTransitItem) => void
  toggleOccultationForecastEventInCalendar: (item: OccultationForecastItem) => void
  setOccultationCalendarAutoLunar: (enabled: boolean) => void
  setOccultationCalendarEntryInCalendar: (entryId: string, enabled: boolean) => void
  removeOccultationCalendarEntry: (entryId: string) => void
  importEventTarget: (target: ObservationPlanTargetInput) => boolean
}

function noopAstroOccultationCalcHost(): AstroOccultationCalcHost {
  return {
    setOccultationLocalVisibleOnly: () => {},
    loadOccultationForecasts: () => {},
    pickOccultationForecast: () => {},
    removeImportedForecastData: () => {},
    openExternalMap: () => {},
    executeOccultationView: () => {},
    computeForecastLocal: () => {},
    selectOccultationEvent: () => {},
    cycleOccultationEvent: () => {},
    setOccultationMapFilter: () => {},
    toggleOccultationMapLayer: () => {},
    setOccultationMapOpen: () => {},
    jumpToForecastEvent: () => {},
    probeOccultationLocalAt: () => Promise.resolve(undefined),
    describePlace: () => '',
    setOccultationForecastKindFilter: () => {},
    startLocalPredict: () => {},
    cancelLocalPredict: () => {},
    setPredictKind: () => {},
    setPredictTargetType: () => {},
    applyPredictOptions: () => {},
    openOccultationDetail: () => {},
    closeOccultationDetail: () => {},
    openOccultationOptions: () => {},
    closeOccultationOptions: () => {},
    openExternalUrl: () => {},
    saveOccultationToCalendar: () => {},
    toggleSatelliteTransitEventInCalendar: () => {},
    toggleOccultationForecastEventInCalendar: () => {},
    setOccultationCalendarAutoLunar: () => {},
    setOccultationCalendarEntryInCalendar: () => {},
    removeOccultationCalendarEntry: () => {},
    importEventTarget: () => false
  }
}

@Component
export struct AstroOccultationCalc {
  @ObjectLink satelliteStore: SatelliteTransitStore
  @ObjectLink satelliteTransitSavedStore: SatelliteTransitSavedStore
  @ObjectLink occultationStore: OccultationPredictStore
  @ObjectLink occultationCalendarStore: OccultationCalendarStore
  @Prop language: string = 'zh'
  @Prop observerPlanet: string = 'Earth'
  @Prop observerLat: number = 39.9
  @Prop observerLon: number = 116.4
  @Prop earthMapUri: string = ''
  @Prop onlineMapAllowed: boolean = false
  @Prop localGlobeAllowed: boolean = false
  @Prop mapDialog: MapDialogLayout = defaultMapDialogLayout()
  host: AstroOccultationCalcHost = noopAstroOccultationCalcHost()

  build() {
    OccultationEventsPanel({
      satelliteStore: this.satelliteStore,
      satelliteTransitSavedStore: this.satelliteTransitSavedStore,
      occultationStore: this.occultationStore,
      occultationCalendarStore: this.occultationCalendarStore,
      language: this.language,
      mode: 'forecast',
      observerPlanet: this.observerPlanet,
      observerLat: this.observerLat,
      observerLon: this.observerLon,
      earthMapUri: this.earthMapUri,
      onlineMapAllowed: this.onlineMapAllowed,
      localGlobeAllowed: this.localGlobeAllowed,
      mapDialog: this.mapDialog,
      detailOpen: this.occultationStore.extraDetailOpen,
      optionsOpen: this.occultationStore.optionsOpen,
      host: {
        setOccultationLocalVisibleOnly: (enabled: boolean) => { this.host.setOccultationLocalVisibleOnly(enabled) },
        loadSatelliteTransits: () => {},
        loadOccultationForecasts: () => { this.host.loadOccultationForecasts() },
        pickOccultationForecast: () => { this.host.pickOccultationForecast() },
        removeImportedForecastData: () => { this.host.removeImportedForecastData() },
        openExternalMap: (name: string, lat: number, lon: number) => { this.host.openExternalMap(name, lat, lon) },
        executeOccultationView: (request: OccultationViewRequest) => { this.host.executeOccultationView(request) },
        computeSatelliteLocal: () => {},
        computeForecastLocal: () => { this.host.computeForecastLocal() },
        selectOccultationEvent: (id: string) => { this.host.selectOccultationEvent(id) },
        cycleOccultationEvent: (direction: number) => { this.host.cycleOccultationEvent(direction) },
        setOccultationMapFilter: (filter: string) => { this.host.setOccultationMapFilter(filter) },
        toggleOccultationMapLayer: (layer: string) => { this.host.toggleOccultationMapLayer(layer) },
        setOccultationMapOpen: (open: boolean) => { this.host.setOccultationMapOpen(open) },
        jumpToSatelliteTransit: () => {},
        jumpToForecastEvent: (item: OccultationForecastItem, localOnly: boolean, phase?: string) => { this.host.jumpToForecastEvent(item, localOnly, phase) },
        probeOccultationLocalAt: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
          return this.host.probeOccultationLocalAt(lat, lon)
        },
        describePlace: (lat: number, lon: number): string => this.host.describePlace(lat, lon),
        applySatelliteSearchOptions: () => {},
        satelliteTransitSavedAction: () => {},
        setOccultationForecastKindFilter: (filter: string) => { this.host.setOccultationForecastKindFilter(filter) },
        startLocalPredict: () => { this.host.startLocalPredict() },
        cancelLocalPredict: () => { this.host.cancelLocalPredict() },
        setPredictKind: (kind: string) => { this.host.setPredictKind(kind) },
        setPredictTargetType: (targetType: string) => { this.host.setPredictTargetType(targetType) },
        applyPredictOptions: (days: number, magLimit: number, minAltitudeDeg: number, maxSunAltitudeDeg: number,
          maxDistanceKm: number, minDurationSec: number, minDiameterKm: number, minDropMag: number,
          objectQuery: string) => {
          this.host.applyPredictOptions(days, magLimit, minAltitudeDeg, maxSunAltitudeDeg,
            maxDistanceKm, minDurationSec, minDiameterKm, minDropMag, objectQuery)
        },
        openOccultationDetail: (eventId: string) => { this.host.openOccultationDetail(eventId) },
        closeOccultationDetail: () => { this.host.closeOccultationDetail() },
        openOccultationOptions: () => { this.host.openOccultationOptions() },
        closeOccultationOptions: () => { this.host.closeOccultationOptions() },
        openExternalUrl: (url: string) => { this.host.openExternalUrl(url) },
        saveOccultationToCalendar: () => { this.host.saveOccultationToCalendar() },
        toggleSatelliteTransitEventInCalendar: (item: SatelliteTransitItem) => {
          this.host.toggleSatelliteTransitEventInCalendar(item)
        },
        toggleOccultationForecastEventInCalendar: (item: OccultationForecastItem) => {
          this.host.toggleOccultationForecastEventInCalendar(item)
        },
        setOccultationCalendarAutoLunar: (enabled: boolean) => { this.host.setOccultationCalendarAutoLunar(enabled) },
        setOccultationCalendarEntryInCalendar: (entryId: string, enabled: boolean) => { this.host.setOccultationCalendarEntryInCalendar(entryId, enabled) },
        removeOccultationCalendarEntry: (entryId: string) => { this.host.removeOccultationCalendarEntry(entryId) },
        importEventTarget: (target: ObservationPlanTargetInput) => this.host.importEventTarget(target)
      }
    })
  }
}
