// 掩星/凌日/日月食接触时刻统一契约（纯派生，无 UI/NAPI/store 依赖）。
//
// 使用几何角色而非固定 C1–C4 编号：不同现象的术语不同（初亏/食既/食甚/生光/复圆、
// 凌始外切/凌始内切/凌甚/凌终内切/凌终外切、掩始 D/掩甚/掩终 R），缺失数据不伪造。
import {
  OccultationContact,
  OccultationContactRole,
  OccultationContactSet
} from '../../pages/StellariumTypes'

export {
  OccultationContact,
  OccultationContactRole,
  OccultationContactSet
} from '../../pages/StellariumTypes'

export const OCCULTATION_CONTACT_SCOPE_GLOBAL: string = 'global'
export const OCCULTATION_CONTACT_SCOPE_LOCAL: string = 'local'

export function occultationContactRoleOrder(role: OccultationContactRole): number {
  if (role === 'penumbralStart') return 10
  if (role === 'exteriorIngress') return 20
  if (role === 'interiorIngress') return 30
  if (role === 'disappearance') return 40
  if (role === 'ingress') return 50
  if (role === 'greatest') return 60
  if (role === 'interiorEgress') return 70
  if (role === 'egress') return 80
  if (role === 'exteriorEgress') return 90
  if (role === 'reappearance') return 100
  return 110
}

export function occultationIsValidContactJd(jd: number | undefined): boolean {
  return jd !== undefined && Number.isFinite(jd) && jd > 0
}

export function occultationContact(role: OccultationContactRole, jd: number | undefined,
  visible: boolean | undefined = undefined): OccultationContact | undefined {
  if (!occultationIsValidContactJd(jd)) return undefined
  const contact: OccultationContact = { role: role, jd: jd as number }
  if (visible !== undefined) contact.visible = visible
  return contact
}

export function occultationContactsSorted(contacts: Array<OccultationContact>): Array<OccultationContact> {
  const clean: Array<OccultationContact> = []
  const seen: Array<string> = []
  for (let i = 0; i < contacts.length; i++) {
    const c = contacts[i]
    if (!occultationIsValidContactJd(c.jd)) continue
    if (seen.indexOf(c.role) >= 0) continue
    seen.push(c.role)
    clean.push(c)
  }
  clean.sort((left: OccultationContact, right: OccultationContact) =>
    occultationContactRoleOrder(left.role) - occultationContactRoleOrder(right.role) ||
    left.jd - right.jd)
  return clean
}

export function occultationContactsOrUndefined(contacts: Array<OccultationContact>): Array<OccultationContact> | undefined {
  const sorted = occultationContactsSorted(contacts)
  return sorted.length > 0 ? sorted : undefined
}

function isOccultationKind(eventKind: string): boolean {
  return eventKind === 'lunar-occultation' || eventKind === 'lunar-planet-occultation' ||
    eventKind === 'planet-satellite-occultation' || eventKind === 'planet-star-occultation' ||
    eventKind === 'asteroid-occultation'
}

function isPointStarOccultation(eventKind: string): boolean {
  return eventKind === 'lunar-occultation' || eventKind === 'asteroid-occultation' ||
    eventKind === 'planet-star-occultation'
}

function isFiniteDiskOccultation(eventKind: string): boolean {
  return eventKind === 'lunar-planet-occultation' || eventKind === 'planet-satellite-occultation'
}

function isSatelliteKind(eventKind: string): boolean {
  return eventKind === 'satellite-solar-transit' || eventKind === 'satellite-lunar-transit' ||
    eventKind === 'satellite-planet-transit'
}

export function occultationContactLabel(role: OccultationContactRole, eventKind: string,
  subtype: string = '', language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  const cleanKind = eventKind.trim().toLowerCase()
  const cleanSubtype = subtype.trim().toLowerCase()

  if (cleanKind === 'planetary-transit') {
    if (role === 'exteriorIngress') return zh ? '凌始外切（初亏）' : 'Ingress exterior (C1)'
    if (role === 'interiorIngress') return zh ? '凌始内切' : 'Ingress interior (C2)'
    if (role === 'greatest') return zh ? '凌甚（食甚）' : 'Greatest (Max)'
    if (role === 'interiorEgress') return zh ? '凌终内切' : 'Egress interior (C3)'
    if (role === 'exteriorEgress') return zh ? '凌终外切（复圆）' : 'Egress exterior (C4)'
    if (role === 'ingress') return zh ? '凌始' : 'Ingress'
    if (role === 'egress') return zh ? '凌终' : 'Egress'
  }

  if (cleanKind === 'solar-eclipse') {
    if (role === 'exteriorIngress') return zh ? '初亏' : 'First contact'
    if (role === 'interiorIngress') return cleanSubtype === 'annular' ? (zh ? '环食始' : 'Annularity begins')
      : (zh ? '食既' : 'Totality begins')
    if (role === 'greatest') return zh ? '食甚' : 'Greatest eclipse'
    if (role === 'interiorEgress') return cleanSubtype === 'annular' ? (zh ? '环食终' : 'Annularity ends')
      : (zh ? '生光' : 'Totality ends')
    if (role === 'exteriorEgress') return zh ? '复圆' : 'Last contact'
  }

  if (cleanKind === 'lunar-eclipse') {
    if (role === 'penumbralStart') return zh ? '半影食始' : 'Penumbral eclipse begins'
    if (role === 'exteriorIngress') return zh ? '初亏' : 'Partial eclipse begins'
    if (role === 'interiorIngress') return zh ? '食既' : 'Totality begins'
    if (role === 'greatest') return zh ? '食甚' : 'Greatest eclipse'
    if (role === 'interiorEgress') return zh ? '生光' : 'Totality ends'
    if (role === 'exteriorEgress') return zh ? '复圆' : 'Partial eclipse ends'
    if (role === 'penumbralEnd') return zh ? '半影食终' : 'Penumbral eclipse ends'
  }

  if (cleanKind === 'planet-star-occultation') {
    if (role === 'disappearance') return zh ? '掩始（D）' : 'Disappearance (D)'
    if (role === 'greatest') return zh ? '掩甚（Max）' : 'Greatest (Max)'
    if (role === 'reappearance') return zh ? '掩终（R）' : 'Reappearance (R)'
    if (role === 'exteriorIngress') return zh ? '掩始外切' : 'Exterior ingress'
    if (role === 'interiorIngress') return zh ? '掩始内切' : 'Interior ingress'
    if (role === 'interiorEgress') return zh ? '掩终内切' : 'Interior egress'
    if (role === 'exteriorEgress') return zh ? '掩终外切' : 'Exterior egress'
  }

  if (isPointStarOccultation(cleanKind)) {
    if (role === 'disappearance') return zh ? '掩始（D）' : 'Disappearance (D)'
    if (role === 'greatest') return zh ? '掩甚（Max）' : 'Greatest (Max)'
    if (role === 'reappearance') return zh ? '掩终（R）' : 'Reappearance (R)'
    if (role === 'exteriorIngress' || role === 'ingress') return zh ? '掩始' : 'Ingress'
    if (role === 'exteriorEgress' || role === 'egress') return zh ? '掩终' : 'Egress'
  }

  if (isFiniteDiskOccultation(cleanKind)) {
    if (role === 'exteriorIngress') return zh ? '掩始外切' : 'Exterior ingress'
    if (role === 'greatest') return zh ? '掩甚' : 'Greatest'
    if (role === 'exteriorEgress') return zh ? '掩终外切' : 'Exterior egress'
    if (role === 'disappearance' || role === 'ingress') return zh ? '掩始' : 'Ingress'
    if (role === 'reappearance' || role === 'egress') return zh ? '掩终' : 'Egress'
    if (role === 'interiorIngress') return zh ? '掩始内切' : 'Interior ingress'
    if (role === 'interiorEgress') return zh ? '掩终内切' : 'Interior egress'
  }

  if (isSatelliteKind(cleanKind)) {
    if (role === 'ingress' || role === 'exteriorIngress' || role === 'disappearance') return zh ? '凌始' : 'Ingress'
    if (role === 'greatest') return zh ? '凌甚' : 'Greatest'
    if (role === 'egress' || role === 'exteriorEgress' || role === 'reappearance') return zh ? '凌终' : 'Egress'
  }

  // 通用兜底：不把 C1–C4 编号当成所有现象通用的术语。
  if (role === 'greatest') return zh ? '极大' : 'Maximum'
  if (role === 'penumbralStart') return zh ? '半影始' : 'Penumbral start'
  if (role === 'penumbralEnd') return zh ? '半影终' : 'Penumbral end'
  if (role === 'interiorIngress') return zh ? '始内切' : 'Interior ingress'
  if (role === 'interiorEgress') return zh ? '终内切' : 'Interior egress'
  if (role === 'exteriorIngress' || role === 'disappearance' || role === 'ingress' ||
    role === 'exteriorEgress' || role === 'reappearance' || role === 'egress') {
    if (isOccultationKind(cleanKind)) {
      return (role === 'exteriorIngress' || role === 'disappearance' || role === 'ingress')
        ? (zh ? '掩始' : 'Ingress') : (zh ? '掩终' : 'Egress')
    }
    return (role === 'exteriorIngress' || role === 'disappearance' || role === 'ingress')
      ? (zh ? '开始' : 'Start') : (zh ? '结束' : 'End')
  }
  return role
}

export function occultationContactCode(role: OccultationContactRole, eventKind: string,
  subtype: string = ''): string {
  const cleanKind = eventKind.trim().toLowerCase()
  const cleanSubtype = subtype.trim().toLowerCase()
  if (cleanKind === 'lunar-eclipse') {
    if (role === 'penumbralStart') return 'P1'
    if (role === 'exteriorIngress') return 'U1'
    if (role === 'interiorIngress') return 'U2'
    if (role === 'greatest') return 'Max'
    if (role === 'interiorEgress') return 'U3'
    if (role === 'exteriorEgress') return 'U4'
    if (role === 'penumbralEnd') return 'P4'
  }
  if (role === 'exteriorIngress') return 'C1'
  if (role === 'interiorIngress') return 'C2'
  if (role === 'greatest') return 'Max'
  if (role === 'interiorEgress') return 'C3'
  if (role === 'exteriorEgress') return 'C4'
  if (role === 'disappearance') return 'D'
  if (role === 'reappearance') return 'R'
  if (role === 'ingress') return cleanKind === 'solar-eclipse' || cleanKind === 'lunar-eclipse' ? 'C1' : 'Start'
  if (role === 'egress') return cleanKind === 'solar-eclipse' || cleanKind === 'lunar-eclipse' ? 'C4' : 'End'
  if (role === 'penumbralStart') return cleanSubtype === 'annular' ? 'C2' : 'P1'
  if (role === 'penumbralEnd') return cleanSubtype === 'annular' ? 'C3' : 'P4'
  return ''
}

export function occultationContactsForOccultationKind(eventKind: string, ingressJd: number | undefined,
  maxJd: number | undefined, egressJd: number | undefined, visible: boolean | undefined = undefined): Array<OccultationContact> {
  const contacts: Array<OccultationContact> = []
  if (eventKind === 'lunar-occultation' || eventKind === 'asteroid-occultation' ||
    eventKind === 'planet-star-occultation') {
    const ingress = occultationContact('disappearance', ingressJd, visible)
    const greatest = occultationContact('greatest', maxJd, visible)
    const egress = occultationContact('reappearance', egressJd, visible)
    if (ingress !== undefined) contacts.push(ingress)
    if (greatest !== undefined) contacts.push(greatest)
    if (egress !== undefined) contacts.push(egress)
    return occultationContactsSorted(contacts)
  }
  const ingress = occultationContact('exteriorIngress', ingressJd, visible)
  const greatest = occultationContact('greatest', maxJd, visible)
  const egress = occultationContact('exteriorEgress', egressJd, visible)
  if (ingress !== undefined) contacts.push(ingress)
  if (greatest !== undefined) contacts.push(greatest)
  if (egress !== undefined) contacts.push(egress)
  return occultationContactsSorted(contacts)
}

export function occultationContactsForTransit(firstJd: number | undefined, secondJd: number | undefined,
  middleJd: number | undefined, thirdJd: number | undefined, lastJd: number | undefined,
  firstVisible: boolean | undefined = undefined, secondVisible: boolean | undefined = undefined,
  middleVisible: boolean | undefined = undefined, thirdVisible: boolean | undefined = undefined,
  lastVisible: boolean | undefined = undefined): Array<OccultationContact> {
  const contacts: Array<OccultationContact> = []
  const c1 = occultationContact('exteriorIngress', firstJd, firstVisible)
  const c2 = occultationContact('interiorIngress', secondJd, secondVisible)
  const greatest = occultationContact('greatest', middleJd, middleVisible)
  const c3 = occultationContact('interiorEgress', thirdJd, thirdVisible)
  const c4 = occultationContact('exteriorEgress', lastJd, lastVisible)
  if (c1 !== undefined) contacts.push(c1)
  if (c2 !== undefined) contacts.push(c2)
  if (greatest !== undefined) contacts.push(greatest)
  if (c3 !== undefined) contacts.push(c3)
  if (c4 !== undefined) contacts.push(c4)
  return occultationContactsSorted(contacts)
}

// 空间站/人造卫星凌掩持续时间极短：只保留凌甚时刻，不计算/展示凌始与凌终。
export function occultationContactsForSatellite(maxJd: number | undefined,
  visible: boolean | undefined = undefined): Array<OccultationContact> {
  const greatest = occultationContact('greatest', maxJd, visible)
  return greatest !== undefined ? [greatest] : []
}

export function occultationContactUnavailableText(eventKind: string, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (isSatelliteKind(eventKind) || eventKind === 'planetary-transit') {
    return zh ? '当前数据不含可用接触时刻' : 'No contact times available in the current data'
  }
  return zh ? '预报数据不含接触时刻' : 'Forecast data contains no contact times'
}
