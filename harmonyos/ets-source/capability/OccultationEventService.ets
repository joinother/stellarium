// 掩凌事件服务（阶段 A）：把现有日/月食与行星凌日结果统一适配为 OccultationEvent，
// 供天文计算 UI、状态发布与语义 CLI 共用。只做纯数据转换与查询，不 import UI/NAPI/store。
import { EclipseItem, PlanetaryTransitItem } from '../pages/StellariumTypes'
import { CalendarEclipseMapData } from '../state/AstronomyCalendarEvent'
import {
  OccultationEvent,
  OccultationEventQuery,
  OccultationJumpPlan,
  OccultationNativeEclipseQuery,
  occultationEclipseMatchesFilter,
  occultationEventFromEclipse,
  occultationEventFromPlanetaryTransit,
  occultationEventMatchesTypeFilter,
  occultationEventWithGeometry,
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
}
