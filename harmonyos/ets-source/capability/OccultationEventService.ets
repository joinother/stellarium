// 掩凌事件服务（阶段 A）：把现有日/月食与行星凌日结果统一适配为 OccultationEvent，
// 供天文计算 UI、状态发布与语义 CLI 共用。只做纯数据转换与查询，不 import UI/NAPI/store。
import { EclipseItem, PlanetaryTransitItem, SatelliteTransitItem, OccultationForecastItem } from '../pages/StellariumTypes'

import { CalendarEclipseMapData } from '../state/AstronomyCalendarEvent'
import {
  OccultationEvent,
  OccultationEventSource,
  OccultationEventQuery,
  OccultationJumpPlan,
  OccultationNativeEclipseQuery,
  occultationEclipseMatchesFilter,
  occultationEventFromEclipse,
  occultationEventFromPlanetaryTransit,
  occultationEventMatchesTypeFilter,
  occultationEventWithGeometry,
  occultationEventFromSatelliteTransit,
  occultationEventFromForecast,
  occultationEventsFromSatelliteTransits,
  occultationEventsFromForecasts,
  occultationJumpPlanForEvent,
  occultationEventsFromEclipses,
  occultationEventsFromPlanetaryTransits,
  occultationJumpPlan,
  occultationMapLayers,
  occultationNativeEclipseQuery,
  queryOccultationEvents
} from '../common/derive/occultationEvents'

export class OccultationEventService {
  eventsFromEclipses(items: Array<EclipseItem>, language: string = 'zh'): Array<OccultationEvent> {
    return occultationEventsFromEclipses(items, language)
  }

  eventsFromTransits(items: Array<PlanetaryTransitItem>, language: string = 'zh'): Array<OccultationEvent> {
    return occultationEventsFromPlanetaryTransits(items, language)
  }

  eventFromEclipse(item: EclipseItem, language: string = 'zh'): OccultationEvent {
    return occultationEventFromEclipse(item, language)
  }

  eventFromTransit(item: PlanetaryTransitItem, language: string = 'zh'): OccultationEvent {
    return occultationEventFromPlanetaryTransit(item, language)
  }

  withGeometry(event: OccultationEvent, map: CalendarEclipseMapData | undefined): OccultationEvent {
    return occultationEventWithGeometry(event, map)
  }

  query(events: Array<OccultationEvent>, query: OccultationEventQuery): Array<OccultationEvent> {
    return queryOccultationEvents(events, query)
  }

  eclipseMatchesFilter(item: EclipseItem, typeFilter: number, localVisibleOnly: boolean): boolean {
    return occultationEclipseMatchesFilter(item, typeFilter, localVisibleOnly)
  }

  eventMatchesTypeFilter(event: OccultationEvent, typeFilter: number): boolean {
    return occultationEventMatchesTypeFilter(event, typeFilter)
  }

  mapLayers(map: CalendarEclipseMapData | undefined): Array<string> {
    return occultationMapLayers(map)
  }

  nativeEclipseQuery(query: OccultationEventQuery): OccultationNativeEclipseQuery {
    return occultationNativeEclipseQuery(query)
  }

  jumpPlan(item: EclipseItem, localOnly: boolean, label: string): OccultationJumpPlan {
    return occultationJumpPlan(item, localOnly, label)
  }

  eventsFromSatelliteTransits(items: Array<SatelliteTransitItem>, language: string = 'zh'): Array<OccultationEvent> {
    return occultationEventsFromSatelliteTransits(items, language)
  }

  eventFromSatelliteTransit(item: SatelliteTransitItem, language: string = 'zh'): OccultationEvent {
    return occultationEventFromSatelliteTransit(item, language)
  }

  eventsFromForecasts(items: Array<OccultationForecastItem>, language: string = 'zh',
    sourceOverride?: OccultationEventSource): Array<OccultationEvent> {
    return occultationEventsFromForecasts(items, language, sourceOverride)
  }

  eventFromForecast(item: OccultationForecastItem, language: string = 'zh',
    sourceOverride?: OccultationEventSource): OccultationEvent {
    return occultationEventFromForecast(item, language, sourceOverride)
  }

  jumpPlanForEvent(event: OccultationEvent, localOnly: boolean, language: string = 'zh'): OccultationJumpPlan {
    return occultationJumpPlanForEvent(event, localOnly, language)
  }
}
