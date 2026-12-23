// 掩凌详情页纯派生模型：天体计算 tab 10/11 与天象日历详情共用同一份页面数据
// （标题、摘要、详情文本、提示、本地重算、操作区、地图配置），避免面板各自拼装详情内容。
// 不读写 store、不 import UI/NAPI，可被 Node 测试直接执行。
import {
  OccultationContact,
  OccultationForecastItem,
  OccultationForecastLocalResult,
  SatelliteTransitItem,
  SatelliteTransitLocalResult
} from '../../pages/StellariumTypes'
import {
  OccultationEventSource,
  occultationEventFromForecast,
  occultationEventFromSatelliteTransit,
  occultationVisibilityHint
} from './occultationEvents'
import {
  OccultationForecastSourceInfo,
  OccultationResultPlaceLookup,
  OccultationResultView,
  emptyOccultationResultView,
  isLunarOccultationKind,
  occultationEventSourceFromInfo,
  occultationForecastDetailTextLines,
  occultationResultText,
  occultationResultViewFromForecast,
  occultationResultViewFromSatellite,
  occultationSatelliteDetailTextLines,
  occultationSatelliteHeroSummary
} from './occultationResultView'
import {
  forecastLocalLines,
  occultationFormatDuration,
  satelliteLocalLines
} from './occultationFormat'
import {
  occultationContactsForOccultationKind,
  occultationContactsForSatellite
} from './occultationContacts'

export interface OccultationDetailActionSpec {
  id: string
  label: string
  style: 'accent' | 'soft'
  enabled: boolean
  fullWidth: boolean
}

export interface OccultationDetailActionRow {
  key: string
  actions: Array<OccultationDetailActionSpec>
}

export interface OccultationDetailNotice {
  id: string
  text: string
}

export interface OccultationDetailLocalRecompute {
  loading: boolean
  error: string
  hasResult: boolean
  loadingText: string
  lines: Array<string>
  contacts: Array<OccultationContact>
  showContacts: boolean
  resultTitle: string
  referenceJd: number
  eventKind: string
  eventSubtype: string
  hint: string
}

export interface OccultationDetailCalendarOptions {
  timeText: string
  tipTitle: string
  tip: string
  note: string
  reminded: boolean
  reminderEnabled: boolean
}

export interface OccultationDetailCalendarImportOptions {
  enabled: boolean
  imported: boolean
}

export interface OccultationDetailBuildOptions {
  extraLines?: Array<string>
  extraLinesTitle?: string
  statusMessages?: Array<string>
  sourceInfo?: OccultationForecastSourceInfo
  placeLookup?: OccultationResultPlaceLookup
  localLoading?: boolean
  localError?: string
  satelliteLocalResult?: SatelliteTransitLocalResult
  forecastLocalResult?: OccultationForecastLocalResult
  placeLabel?: string
  calendarImport?: OccultationDetailCalendarImportOptions
  // 天象单条导入观测计划：undefined 不显示；false 显示但禁用；true 可点击。
  observingPlanEnabled?: boolean
  forecastHasBestPoint?: boolean
  calendar?: OccultationDetailCalendarOptions
  mapRadiusKm?: number
  mapFilters?: Array<string>
  mapFilter?: string
  mapEventCount?: number
}

export interface OccultationDetailModel {
  mode: 'satellite' | 'forecast'
  pageTitle: string
  view: OccultationResultView
  summaryText: string
  detailLinesTitle: string
  detailLines: Array<string>
  extraLinesTitle: string
  extraLines: Array<string>
  statusMessages: Array<string>
  notices: Array<OccultationDetailNotice>
  showIotaGuide: boolean
  localRecompute?: OccultationDetailLocalRecompute
  metaTimeText: string
  metaTipTitle: string
  metaTip: string
  metaNote: string
  metaActions: Array<OccultationDetailActionSpec>
  actionRows: Array<OccultationDetailActionRow>
  contacts: Array<OccultationContact>
  eventKind: string
  eventSubtype: string
  referenceJd: number
  mapRadiusKm: number
  mapFilters: Array<string>
  mapFilter: string
  mapEventCount: number
}

export function emptyOccultationDetailModel(): OccultationDetailModel {
  return {
    mode: 'forecast',
    pageTitle: '',
    view: emptyOccultationResultView(),
    summaryText: '',
    detailLinesTitle: '',
    detailLines: [],
    extraLinesTitle: '',
    extraLines: [],
    statusMessages: [],
    notices: [],
    showIotaGuide: false,
    metaTimeText: '',
    metaTipTitle: '',
    metaTip: '',
    metaNote: '',
    metaActions: [],
    actionRows: [],
    contacts: [],
    eventKind: '',
    eventSubtype: '',
    referenceJd: 0,
    mapRadiusKm: 0,
    mapFilters: [],
    mapFilter: 'selected',
    mapEventCount: 0
  }
}

function t(language: string, zh: string, en: string): string {
  return occultationResultText(language, zh, en)
}

function makeAction(id: string, label: string, style: 'accent' | 'soft',
  enabled: boolean, fullWidth: boolean): OccultationDetailActionSpec {
  return { id: id, label: label, style: style, enabled: enabled, fullWidth: fullWidth }
}

export function occultationDetailSatelliteNeedsSolarWarning(item: SatelliteTransitItem): boolean {
  const target = (item.target ?? item.subtype ?? '').trim().toLowerCase()
  return target !== 'moon' && target !== 'lunar'
}

export function occultationDetailForecastHeroSummary(item: OccultationForecastItem,
  language: string = 'zh'): string {
  return t(language, '目标 ', 'Target ') + (item.target ?? '--') +
    (item.durationSec !== undefined ? t(language, ' · 持续时间 ', ' · Duration ') +
      occultationFormatDuration(item.durationSec) : '') +
    (item.targetAltitudeDeg !== undefined ? t(language, ' · 高度 ', ' · Alt ') +
      item.targetAltitudeDeg.toFixed(0) + '°' : '') +
    (item.moonIllumination !== undefined && isLunarOccultationKind(item.kind)
      ? t(language, ' · 月面 ', ' · Moon ') + (item.moonIllumination * 100).toFixed(0) + '%' : '') +
    (item.dropMag !== undefined ? ' · Δm ' + item.dropMag.toFixed(1) : '')
}

function calendarImportLabel(language: string,
  calendarImport: OccultationDetailCalendarImportOptions): string {
  return calendarImport.imported
    ? t(language, '从天象日历移除', 'Remove from calendar')
    : t(language, '导入本条到天象日历', 'Import this event to calendar')
}

function satelliteActionRows(language: string,
  localLoading: boolean, calendarImport?: OccultationDetailCalendarImportOptions,
  observingPlanEnabled?: boolean): Array<OccultationDetailActionRow> {
  const rows: Array<OccultationDetailActionRow> = []
  const viewRow: OccultationDetailActionRow = {
    key: 'satellite-view',
    actions: [
      makeAction('occultation-satellite-local-view', t(language, '当前地点', 'Stay local'), 'soft', true, false),
      makeAction('occultation-satellite-jump', t(language, '前往走廊点', 'Go to corridor'), 'accent', true, false),
      makeAction('occultation-satellite-local', localLoading ? '…' : t(language, '本地重算', 'Local'),
        'soft', true, false)
    ]
  }
  rows.push(viewRow)
  if (calendarImport !== undefined) {
    const saveRow: OccultationDetailActionRow = {
      key: 'satellite-save',
      actions: [makeAction('occultation-satellite-save-calendar', calendarImportLabel(language, calendarImport),
        'soft', calendarImport.enabled, true)]
    }
    rows.push(saveRow)
  }
  if (observingPlanEnabled !== undefined) {
    rows.push({
      key: 'satellite-observing-plan',
      actions: [makeAction('occultation-event-import-plan',
        t(language, '导入观测计划', 'Import to observing plan'), 'soft', observingPlanEnabled, true)]
    })
  }
  return rows
}

function forecastActionRows(language: string, localLoading: boolean,
  hasBestPoint: boolean, sourceKindLocal: boolean,
  calendarImport?: OccultationDetailCalendarImportOptions,
  observingPlanEnabled?: boolean): Array<OccultationDetailActionRow> {
  const rows: Array<OccultationDetailActionRow> = []
  const first: OccultationDetailActionRow = {
    key: 'forecast-jump',
    actions: [
      makeAction('occultation-forecast-jump', t(language, '查看开始', 'View start'), 'accent', true, false),
      makeAction('occultation-forecast-jump-end', t(language, '查看结束', 'View end'), 'soft', true, false)
    ]
  }
  rows.push(first)
  const secondActions: Array<OccultationDetailActionSpec> = []
  if (hasBestPoint) {
    secondActions.push(makeAction('occultation-forecast-local-view',
      t(language, '本地查看', 'Local view'), 'soft', true, false))
  }
  if (!sourceKindLocal) {
    secondActions.push(makeAction('occultation-forecast-local',
      localLoading ? '…' : t(language, '本地重算', 'Local'), 'soft', true, false))
  }
  if (secondActions.length > 0) {
    rows.push({ key: 'forecast-local', actions: secondActions })
  }
  if (calendarImport !== undefined) {
    rows.push({
      key: 'forecast-calendar',
      actions: [makeAction('occultation-forecast-calendar-toggle', calendarImportLabel(language, calendarImport),
        'soft', calendarImport.enabled, true)]
    })
  }
  if (observingPlanEnabled !== undefined) {
    rows.push({
      key: 'forecast-observing-plan',
      actions: [makeAction('occultation-event-import-plan',
        t(language, '导入观测计划', 'Import to observing plan'), 'soft', observingPlanEnabled, true)]
    })
  }
  return rows
}

function calendarMetaActions(language: string, calendar: OccultationDetailCalendarOptions):
  Array<OccultationDetailActionSpec> {
  const remind = makeAction('calendar-occultation-remind',
    calendar.reminded ? t(language, '✓ 已预约', '✓ Booked') : t(language, '预约提醒', 'Remind'),
    calendar.reminded ? 'accent' : 'soft', calendar.reminderEnabled, false)
  const viewSky = makeAction('calendar-occultation-view-sky',
    t(language, '查看', 'View sky'), 'accent', true, false)
  return [remind, viewSky]
}

function forecastEventSource(sourceInfo: OccultationForecastSourceInfo | undefined,
  language: string): OccultationEventSource | undefined {
  return sourceInfo !== undefined ? occultationEventSourceFromInfo(sourceInfo) : undefined
}

function satelliteLocalRecompute(item: SatelliteTransitItem, language: string,
  options: OccultationDetailBuildOptions, eventKind: string, eventSubtype: string):
  OccultationDetailLocalRecompute {
  const place = (options.placeLabel !== undefined ? options.placeLabel : '').trim()
  const loading = options.localLoading === true
  const error = options.localError !== undefined ? options.localError.trim() : ''
  const result = options.satelliteLocalResult
  const loadingText = t(language, '正在当前观测点重算见凌情况…', 'Recomputing transit at current site…')
  const hint = t(language, '在当前观测点（', 'At current site (') + place +
    t(language, '）点击「本地重算」，计算见凌时刻、持续时间、高度与卫星光照。',
      '), tap Local to compute contact times, altitude and satellite illumination.')
  const resultTitle = t(language, '本地重算 · ', 'Local recompute · ') + place
  if (loading || error.length > 0 || result === undefined) {
    const out: OccultationDetailLocalRecompute = {
      loading: loading, error: error, hasResult: false, loadingText: loadingText,
      lines: [], contacts: [], showContacts: false, resultTitle: resultTitle,
      referenceJd: item.jd ?? item.maxJd ?? 0, eventKind: eventKind, eventSubtype: eventSubtype,
      hint: hint
    }
    return out
  }
  const contacts: Array<OccultationContact> = result.geometricTransit === true
    ? occultationContactsForSatellite(result.maxJd, result.localVisible === true) : []
  const out: OccultationDetailLocalRecompute = {
    loading: false, error: '', hasResult: true, loadingText: loadingText,
    lines: satelliteLocalLines(result, language), contacts: contacts, showContacts: true,
    resultTitle: resultTitle,
    referenceJd: result.maxJd !== undefined && Number.isFinite(result.maxJd) && result.maxJd > 0
      ? result.maxJd : (item.jd ?? item.maxJd ?? 0),
    eventKind: eventKind, eventSubtype: eventSubtype, hint: hint
  }
  return out
}

function forecastLocalRecompute(item: OccultationForecastItem, language: string,
  options: OccultationDetailBuildOptions, eventKind: string, eventSubtype: string,
  eventMaxJd: number): OccultationDetailLocalRecompute {
  const place = (options.placeLabel !== undefined ? options.placeLabel : '').trim()
  const loading = options.localLoading === true
  const error = options.localError !== undefined ? options.localError.trim() : ''
  const result = options.forecastLocalResult
  const loadingText = t(language, '正在当前观测点重算掩星接触…', 'Recomputing occultation contacts at current site…')
  const hint = item.sourceKind !== 'local'
    ? t(language, '在当前观测点（', 'At current site (') + place +
      t(language, '）点击「本地重算」，按预报数据计算月掩星 D/R 或小行星掩星接触时刻与带内位置。',
        '), tap Local to compute lunar D/R or asteroid contacts and band position.')
    : ''
  const resultTitle = t(language, '本地重算 · ', 'Local recompute · ') + place
  if (loading || error.length > 0 || result === undefined) {
    const out: OccultationDetailLocalRecompute = {
      loading: loading, error: error, hasResult: false, loadingText: loadingText,
      lines: [], contacts: [], showContacts: false, resultTitle: resultTitle,
      referenceJd: item.jd ?? 0, eventKind: eventKind, eventSubtype: eventSubtype, hint: hint
    }
    return out
  }
  const out: OccultationDetailLocalRecompute = {
    loading: false, error: '', hasResult: true, loadingText: loadingText,
    lines: forecastLocalLines(result, language), contacts: [], showContacts: false,
    resultTitle: resultTitle,
    referenceJd: result.maxJd !== undefined && Number.isFinite(result.maxJd) && result.maxJd > 0
      ? result.maxJd : (eventMaxJd > 0 ? eventMaxJd : (item.jd ?? 0)),
    eventKind: eventKind, eventSubtype: eventSubtype, hint: hint
  }
  return out
}

function forecastLocalContactsForSelected(item: OccultationForecastItem, language: string,
  sourceInfo: OccultationForecastSourceInfo | undefined,
  local: OccultationForecastLocalResult | undefined): Array<OccultationContact> {
  if (local === undefined || local.limitedData === true || local.geometricTransit !== true) return []
  const matches = local.eventId === undefined || local.eventId.length === 0 || (item.id ?? '') === local.eventId
  if (!matches) return []
  const event = occultationEventFromForecast(item, language, forecastEventSource(sourceInfo, language))
  const maxJd = local.maxJd !== undefined && Number.isFinite(local.maxJd) && local.maxJd > 0
    ? local.maxJd : event.jdUtc
  return occultationContactsForOccultationKind(event.kind, local.ingressJd, maxJd, local.egressJd,
    local.localVisible === true)
}

function baseModel(language: string, mode: 'satellite' | 'forecast', pageTitle: string,
  view: OccultationResultView, summaryText: string, detailLinesTitle: string,
  detailLines: Array<string>, options: OccultationDetailBuildOptions,
  contacts: Array<OccultationContact>, eventKind: string, eventSubtype: string,
  referenceJd: number, notices: Array<OccultationDetailNotice>): OccultationDetailModel {
  const extra = options.extraLines !== undefined ? options.extraLines : []
  const calendar = options.calendar
  const model: OccultationDetailModel = {
    mode: mode,
    pageTitle: pageTitle,
    view: view,
    summaryText: summaryText,
    detailLinesTitle: detailLinesTitle,
    detailLines: detailLines,
    extraLinesTitle: options.extraLinesTitle !== undefined ? options.extraLinesTitle : '',
    extraLines: extra,
    statusMessages: options.statusMessages !== undefined ? options.statusMessages.slice() : [],
    notices: notices,
    showIotaGuide: mode === 'forecast',
    metaTimeText: calendar !== undefined ? calendar.timeText : '',
    metaTipTitle: calendar !== undefined ? calendar.tipTitle : '',
    metaTip: calendar !== undefined ? calendar.tip : '',
    metaNote: calendar !== undefined ? calendar.note : '',
    metaActions: calendar !== undefined ? calendarMetaActions(language, calendar) : [],
    actionRows: [],
    contacts: contacts,
    eventKind: eventKind,
    eventSubtype: eventSubtype,
    referenceJd: referenceJd,
    mapRadiusKm: options.mapRadiusKm !== undefined ? Math.max(0, options.mapRadiusKm) : 0,
    mapFilters: options.mapFilters !== undefined ? options.mapFilters.slice() : [],
    mapFilter: options.mapFilter !== undefined ? options.mapFilter : 'selected',
    mapEventCount: options.mapEventCount !== undefined ? options.mapEventCount : 0
  }
  return model
}

export function occultationDetailModelFromSatellite(item: SatelliteTransitItem,
  language: string = 'zh', options: OccultationDetailBuildOptions = {}): OccultationDetailModel {
  const view = occultationResultViewFromSatellite(item, language)
  const event = occultationEventFromSatelliteTransit(item, language)
  const contacts: Array<OccultationContact> = event.contacts !== undefined ? event.contacts : []
  const notices: Array<OccultationDetailNotice> = []
  if (occultationDetailSatelliteNeedsSolarWarning(item)) {
    notices.push({
      id: 'occultation-solar-safety-warning',
      text: t(language, '观测太阳或靠近太阳的目标请使用合格滤光设备，禁止肉眼或未加防护的望远镜直视太阳。',
        'Use certified solar filters when observing the Sun or targets near it; never view the Sun with naked eyes or unfiltered optics.')
    })
  }
  const localRecompute = satelliteLocalRecompute(item, language, options, event.kind, event.subtype)
  const model = baseModel(language, 'satellite',
    t(language, '卫星凌日 / 凌月详情', 'Satellite Transit Detail'), view,
    occultationSatelliteHeroSummary(item, language), t(language, '过境详情', 'Transit details'),
    occultationSatelliteDetailTextLines(item, language, options.placeLookup), options,
    contacts, event.kind, event.subtype, item.jd ?? 0, notices)
  model.localRecompute = localRecompute
  model.actionRows = satelliteActionRows(language, options.localLoading === true,
    options.calendarImport, options.observingPlanEnabled)
  return model
}

export function occultationDetailModelFromForecast(item: OccultationForecastItem,
  language: string = 'zh', options: OccultationDetailBuildOptions = {}): OccultationDetailModel {
  const source = forecastEventSource(options.sourceInfo, language)
  const view = occultationResultViewFromForecast(item, language)
  const event = occultationEventFromForecast(item, language, source)
  const localContacts = forecastLocalContactsForSelected(item, language, options.sourceInfo,
    options.forecastLocalResult)
  const contacts: Array<OccultationContact> = localContacts.length > 0
    ? localContacts : (event.contacts !== undefined ? event.contacts : [])
  const notices: Array<OccultationDetailNotice> = []
  const hint = occultationVisibilityHint(event, language)
  if (hint.length > 0) {
    notices.push({ id: 'occultation-forecast-global-hint', text: hint })
  }
  const localRecompute = forecastLocalRecompute(item, language, options, event.kind, event.subtype,
    event.maxJd !== undefined ? event.maxJd : 0)
  const model = baseModel(language, 'forecast',
    t(language, '掩星预报详情', 'Occultation Forecast Detail'), view,
    occultationDetailForecastHeroSummary(item, language),
    t(language, '掩星预报详情', 'Occultation forecast details'),
    occultationForecastDetailTextLines(item, language, options.sourceInfo), options,
    contacts, event.kind, event.subtype, item.jd ?? 0, notices)
  model.localRecompute = localRecompute
  model.actionRows = forecastActionRows(language, options.localLoading === true,
    options.forecastHasBestPoint === true, item.sourceKind === 'local', options.calendarImport,
    options.observingPlanEnabled)
  return model
}
