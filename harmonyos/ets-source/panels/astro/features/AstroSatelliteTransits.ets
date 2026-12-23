// 空间站凌掩天体工具页（tab 10 / satelliteTransits）。
// 复用既有卫星凌日/凌月/凌行星列表、详情、筛选弹窗与全屏地图；
// 通过窄接口 AstroSatelliteTransitsHost 与宿主隔离，不依赖旧食凌现象页。

import { ObservationPlanTargetInput, SatelliteTransitItem, OccultationForecastItem, OccultationGenericProbe } from '../../../pages/StellariumTypes'
import { OccultationViewRequest } from '../../../common/derive/occultationView'
import { MapDialogLayout, defaultMapDialogLayout } from '../../../common/derive/mapChrome'
import { SatelliteTransitStore } from '../../../state/SatelliteTransitStore'
import { SatelliteTransitSavedStore } from '../../../state/SatelliteTransitSavedStore'
import { OccultationPredictStore } from '../../../state/OccultationPredictStore'
import { OccultationCalendarStore } from '../../../state/OccultationCalendarStore'
import { OccultationEventsPanel } from '../OccultationEventsPanel'

export interface AstroSatelliteTransitsHost {
  setOccultationLocalVisibleOnly: (enabled: boolean) => void
  loadSatelliteTransits: () => void
  computeSatelliteLocal: () => void
  selectOccultationEvent: (id: string) => void
  cycleOccultationEvent: (direction: number) => void
  setOccultationMapFilter: (filter: string) => void
  toggleOccultationMapLayer: (layer: string) => void
  setOccultationMapOpen: (open: boolean) => void
  jumpToSatelliteTransit: (item: SatelliteTransitItem, localOnly: boolean) => void
  probeOccultationLocalAt: (lat: number, lon: number) => Promise<OccultationGenericProbe | undefined>
  describePlace: (lat: number, lon: number) => string
  applySatelliteSearchOptions: (satellites: Array<string>, targets: Array<string>, customIds: string,
    radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean) => void
  satelliteTransitSavedAction: (action: string, entryId: string, enabled: boolean) => void
  openExternalMap: (name: string, latitude: number, longitude: number) => void
  executeOccultationView: (request: OccultationViewRequest) => void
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

function noopAstroSatelliteTransitsHost(): AstroSatelliteTransitsHost {
  return {
    setOccultationLocalVisibleOnly: () => {},
    loadSatelliteTransits: () => {},
    computeSatelliteLocal: () => {},
    selectOccultationEvent: () => {},
    cycleOccultationEvent: () => {},
    setOccultationMapFilter: () => {},
    toggleOccultationMapLayer: () => {},
    setOccultationMapOpen: () => {},
    jumpToSatelliteTransit: () => {},
    probeOccultationLocalAt: () => Promise.resolve(undefined),
    describePlace: () => '',
    applySatelliteSearchOptions: () => {},
    satelliteTransitSavedAction: () => {},
    openExternalMap: () => {},
    executeOccultationView: () => {},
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
export struct AstroSatelliteTransits {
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
  host: AstroSatelliteTransitsHost = noopAstroSatelliteTransitsHost()

  build() {
    OccultationEventsPanel({
      satelliteStore: this.satelliteStore,
      satelliteTransitSavedStore: this.satelliteTransitSavedStore,
      occultationStore: this.occultationStore,
      occultationCalendarStore: this.occultationCalendarStore,
      language: this.language,
      mode: 'satellite',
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
        loadSatelliteTransits: () => { this.host.loadSatelliteTransits() },
        loadOccultationForecasts: () => {},
        pickOccultationForecast: () => {},
        removeImportedForecastData: () => {},
        openExternalMap: (name: string, lat: number, lon: number) => { this.host.openExternalMap(name, lat, lon) },
        executeOccultationView: (request: OccultationViewRequest) => { this.host.executeOccultationView(request) },
        computeSatelliteLocal: () => { this.host.computeSatelliteLocal() },
        computeForecastLocal: () => {},
        selectOccultationEvent: (id: string) => { this.host.selectOccultationEvent(id) },
        cycleOccultationEvent: (direction: number) => { this.host.cycleOccultationEvent(direction) },
        setOccultationMapFilter: (filter: string) => { this.host.setOccultationMapFilter(filter) },
        toggleOccultationMapLayer: (layer: string) => { this.host.toggleOccultationMapLayer(layer) },
        setOccultationMapOpen: (open: boolean) => { this.host.setOccultationMapOpen(open) },
        jumpToSatelliteTransit: (item: SatelliteTransitItem, localOnly: boolean) => { this.host.jumpToSatelliteTransit(item, localOnly) },
        jumpToForecastEvent: () => {},
        probeOccultationLocalAt: (lat: number, lon: number): Promise<OccultationGenericProbe | undefined> => {
          return this.host.probeOccultationLocalAt(lat, lon)
        },
        describePlace: (lat: number, lon: number): string => this.host.describePlace(lat, lon),
        applySatelliteSearchOptions: (satellites: Array<string>, targets: Array<string>, customIds: string,
          radiusKm: number, days: number, minAltitudeDeg: number, localVisibleOnly: boolean) => {
          this.host.applySatelliteSearchOptions(satellites, targets, customIds, radiusKm, days,
            minAltitudeDeg, localVisibleOnly)
        },
        satelliteTransitSavedAction: (action: string, entryId: string, enabled: boolean) => {
          this.host.satelliteTransitSavedAction(action, entryId, enabled)
        },
        toggleSatelliteTransitEventInCalendar: (item: SatelliteTransitItem) => {
          this.host.toggleSatelliteTransitEventInCalendar(item)
        },
        toggleOccultationForecastEventInCalendar: (item: OccultationForecastItem) => {
          this.host.toggleOccultationForecastEventInCalendar(item)
        },
        setOccultationForecastKindFilter: () => {},
        startLocalPredict: () => {},
        cancelLocalPredict: () => {},
        setPredictKind: () => {},
        setPredictTargetType: () => {},
        applyPredictOptions: () => {},
        openOccultationDetail: (eventId: string) => { this.host.openOccultationDetail(eventId) },
        closeOccultationDetail: () => { this.host.closeOccultationDetail() },
        openOccultationOptions: () => { this.host.openOccultationOptions() },
        closeOccultationOptions: () => { this.host.closeOccultationOptions() },
        saveOccultationToCalendar: () => { this.host.saveOccultationToCalendar() },
        setOccultationCalendarAutoLunar: (enabled: boolean) => { this.host.setOccultationCalendarAutoLunar(enabled) },
        setOccultationCalendarEntryInCalendar: (entryId: string, enabled: boolean) => { this.host.setOccultationCalendarEntryInCalendar(entryId, enabled) },
        removeOccultationCalendarEntry: (entryId: string) => { this.host.removeOccultationCalendarEntry(entryId) },
        importEventTarget: (target: ObservationPlanTargetInput) => this.host.importEventTarget(target),
        openExternalUrl: (url: string) => { this.host.openExternalUrl(url) }
      }
    })
  }
}
