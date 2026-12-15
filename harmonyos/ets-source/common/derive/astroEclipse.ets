// AstroCalc 日月食结果 → 天象日历事件视图模型与纯显示助手。
// 供 AstroEclipseTransit 复用天象日历的 item 样式与详情页；不读写 store、无副作用。
import { EclipseItem } from '../../pages/StellariumTypes'
import { AstronomyCalendarEvent, calendarAt } from '../../state/AstronomyCalendarEvent'
import { calendarEclipseBody, calendarText } from '../../state/AstronomyCalendarText'

export function astroEclipseIsEarth(e: EclipseItem): boolean {
  const occulterEmpty = e.occulter === undefined || e.occulter.length === 0
  const planet = (e.observerPlanet ?? '').trim().toLowerCase()
  return occulterEmpty && (planet.length === 0 || planet === 'earth') &&
    (e.kind === 'solar' || e.kind === 'lunar')
}

export function astroEclipseSubtype(e: EclipseItem): string {
  const type = e.type ?? ''
  if (e.kind === 'lunar') {
    if (type === '全食' || type === 'total') return 'total'
    if (type === '偏食' || type === 'partial') return 'partial'
    return 'penumbral'
  }
  if (type === '环食' || type === 'annular') return 'annular'
  if (type === '偏食' || type === 'partial') return 'partial'
  return 'total'
}

export function astroEclipseTitle(e: EclipseItem, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  const type = e.type ?? ''
  if (e.occulter !== undefined && e.occulter.length > 0) {
    const suffix = e.kind === 'solar' ? '日' : '卫'
    return zh ? (e.occulter + suffix + (type.length > 0 ? type : '食')) : (e.occulter + ' eclipse')
  }
  const subtype = astroEclipseSubtype(e)
  if (e.kind === 'solar') {
    if (subtype === 'annular') return zh ? '日环食' : 'Annular Solar Eclipse'
    if (subtype === 'partial') return zh ? '日偏食' : 'Partial Solar Eclipse'
    return zh ? '日全食' : 'Total Solar Eclipse'
  }
  if (subtype === 'total') return zh ? '月全食' : 'Total Lunar Eclipse'
  if (subtype === 'partial') return zh ? '月偏食' : 'Partial Lunar Eclipse'
  return zh ? '半影月食' : 'Penumbral Lunar Eclipse'
}

function parseLocalIsoMs(value: string | undefined): number | undefined {
  if (value === undefined || value.length < 16) return undefined
  const parsed = Date.parse(value)
  return Number.isFinite(parsed) ? parsed : undefined
}

function eclipseBody(e: EclipseItem, event: AstronomyCalendarEvent, isEarth: boolean, language: string): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (!isEarth) {
    return e.note !== undefined && e.note.length > 0 ? e.note : ''
  }
  if (e.kind === 'solar') {
    return calendarEclipseBody(language, {
      kind: 'solar-eclipse',
      subtype: event.subtype,
      atMs: event.at,
      eclipseMagnitude: e.magnitude,
      localVisible: event.localVisible,
      localMagnitude: e.localMagnitude,
      localMaxAlt: e.localSunAltitude,
      eclipseStartAt: event.eclipseStartAt,
      eclipseEndAt: event.eclipseEndAt
    })
  }
  // 月食没有本地接触时刻数据：按本地最大高度/可见性标签给出一致的日历式说明，
  // 不臆测“全程可见”或月出带食。
  const d = new Date(event.at)
  const dateZh = `${d.getMonth() + 1}月${d.getDate()}日`
  const dateEn = `${d.getMonth() + 1}/${d.getDate()}`
  const clock = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
  const labelZh = event.title
  const labelEn = event.title.toLowerCase()
  const alt = e.localMoonAltitude !== undefined ? Math.max(0, Math.round(e.localMoonAltitude)) : 0
  if (event.localVisible === true) {
    const cond = e.visibility !== undefined && e.visibility.length > 0 ? e.visibility : ''
    return calendarText(language,
      `本次${labelZh}食甚在 ${dateZh} ${clock}，当前地点月球高度约 ${alt}°，观测条件：${cond}。可参考下方食域图查看本次可见区域。`,
      `This ${labelEn} reaches maximum on ${dateEn} at ${clock} with the Moon about ${alt}° above your horizon. Use the visibility map below to inspect the viewing zone.`)
  }
  return calendarText(language,
    `本次${labelZh}食甚在 ${dateZh} ${clock}，食程期间月球位于当前地平线以下，本地暂无法直击；可参考下方食域图定位可见观测区。`,
    `This ${labelEn} reaches maximum on ${dateEn} at ${clock} while the Moon remains below your horizon. Refer to the visibility map below for viewing regions.`)
}

export function astroEclipseCalendarEvent(e: EclipseItem, language: string): AstronomyCalendarEvent {
  const jd = e.jd ?? 0
  const at = jd > 0 ? calendarAt(jd) : 0
  const isSolar = e.kind === 'solar'
  const subtype = astroEclipseSubtype(e)
  const isEarth = astroEclipseIsEarth(e)
  const localVisible = isSolar
    ? e.localVisible === true
    : (e.visibility !== undefined && e.visibility !== '不可见')
  const startAt = parseLocalIsoMs(e.localFirstContact ?? e.localCentralStart)
  const endAt = parseLocalIsoMs(e.localLastContact ?? e.localCentralEnd)
  const event: AstronomyCalendarEvent = {
    id: (isSolar ? 'astro-solar-eclipse-' : 'astro-lunar-eclipse-') + (jd > 0 ? jd.toFixed(6) : '0'),
    kind: isSolar ? 'solar-eclipse' : 'lunar-eclipse',
    title: astroEclipseTitle(e, language),
    at: at,
    jd: jd,
    body: '',
    target: isSolar ? 'Sun' : 'Moon',
    panel: 'astro',
    tab: 7,
    timeScale: 'UT',
    subtype: subtype,
    eclipseMagnitude: e.magnitude,
    umbralMagnitude: e.umbralMagnitude,
    penumbralMagnitude: e.penumbralMagnitude,
    localVisible: localVisible,
    localFullVisible: false,
    localDaytime: false,
    localMagnitude: e.localMagnitude,
    localMaxAlt: isSolar ? e.localSunAltitude : e.localMoonAltitude,
    eclipseStartAt: startAt,
    eclipseEndAt: endAt
  }
  event.body = eclipseBody(e, event, isEarth, language)
  return event
}
