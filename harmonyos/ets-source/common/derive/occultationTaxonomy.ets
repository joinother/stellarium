// 掩星计算分类契约（纯派生，无 UI/NAPI/store 依赖）。
//
// 顶层只区分“遮掩体”：月掩星 / 行星掩星 / 小行星掩星；
// “被掩天体类型”作为筛选条件挂在对应遮掩体下，最终映射到端侧 predictor kind。

export type OccultationOcculter = 'moon' | 'planet' | 'asteroid'
export type OccultationTargetType = 'star' | 'planet' | 'satellite'

export interface OccultationQuery {
  occulter: OccultationOcculter
  targetType: OccultationTargetType
  predictorKind: string
}

export interface OccultationTargetOption {
  targetType: OccultationTargetType
  labelZh: string
  labelEn: string
  predictorKind: string
}

export interface OccultationOcculterOption {
  occulter: OccultationOcculter
  labelZh: string
  labelEn: string
  defaultTargetType: OccultationTargetType
  targets: Array<OccultationTargetOption>
}

export const OCCULTATION_PREDICTOR_KIND_LUNAR_STAR: string = 'lunar-occultation'
export const OCCULTATION_PREDICTOR_KIND_LUNAR_PLANET: string = 'lunar-planet-occultation'
export const OCCULTATION_PREDICTOR_KIND_PLANET_STAR: string = 'planet-star-occultation'
export const OCCULTATION_PREDICTOR_KIND_PLANET_SATELLITE: string = 'planet-satellite-occultation'
export const OCCULTATION_PREDICTOR_KIND_ASTEROID_STAR: string = 'asteroid-occultation'

function option(occulter: OccultationOcculter, targetType: OccultationTargetType): OccultationTargetOption {
  if (occulter === 'moon' && targetType === 'star') {
    return {
      targetType: targetType,
      labelZh: '恒星',
      labelEn: 'Star',
      predictorKind: OCCULTATION_PREDICTOR_KIND_LUNAR_STAR
    }
  }
  if (occulter === 'moon' && targetType === 'planet') {
    return {
      targetType: targetType,
      labelZh: '行星',
      labelEn: 'Planet',
      predictorKind: OCCULTATION_PREDICTOR_KIND_LUNAR_PLANET
    }
  }
  if (occulter === 'planet' && targetType === 'star') {
    return {
      targetType: targetType,
      labelZh: '恒星',
      labelEn: 'Star',
      predictorKind: OCCULTATION_PREDICTOR_KIND_PLANET_STAR
    }
  }
  if (occulter === 'planet' && targetType === 'satellite') {
    return {
      targetType: targetType,
      labelZh: '卫星',
      labelEn: 'Satellite',
      predictorKind: OCCULTATION_PREDICTOR_KIND_PLANET_SATELLITE
    }
  }
  return {
    targetType: 'star',
    labelZh: '恒星',
    labelEn: 'Star',
    predictorKind: OCCULTATION_PREDICTOR_KIND_ASTEROID_STAR
  }
}

export function occultationOcculterOptions(): Array<OccultationOcculterOption> {
  return [
    {
      occulter: 'moon',
      labelZh: '月掩星',
      labelEn: 'Lunar occultation',
      defaultTargetType: 'star',
      targets: [option('moon', 'star'), option('moon', 'planet')]
    },
    {
      occulter: 'planet',
      labelZh: '行星掩星',
      labelEn: 'Planetary occultation',
      defaultTargetType: 'satellite',
      targets: [option('planet', 'star'), option('planet', 'satellite')]
    },
    {
      occulter: 'asteroid',
      labelZh: '小行星掩星',
      labelEn: 'Asteroid occultation',
      defaultTargetType: 'star',
      targets: [option('asteroid', 'star')]
    }
  ]
}

export function occultationOcculters(): Array<OccultationOcculter> {
  return ['moon', 'planet', 'asteroid']
}

export function occultationOcculterLabel(occulter: OccultationOcculter, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (occulter === 'moon') return zh ? '月掩星' : 'Lunar occultation'
  if (occulter === 'planet') return zh ? '行星掩星' : 'Planetary occultation'
  return zh ? '小行星掩星' : 'Asteroid occultation'
}

export function occultationTargetTypeLabel(targetType: OccultationTargetType, language: string = 'zh'): string {
  const zh = language.toLowerCase().startsWith('zh')
  if (targetType === 'star') return zh ? '恒星' : 'Star'
  if (targetType === 'planet') return zh ? '行星' : 'Planet'
  return zh ? '卫星' : 'Satellite'
}

export function occultationTargetOptions(occulter: OccultationOcculter): Array<OccultationTargetOption> {
  if (occulter === 'moon') return [option('moon', 'star'), option('moon', 'planet')]
  if (occulter === 'planet') return [option('planet', 'star'), option('planet', 'satellite')]
  return [option('asteroid', 'star')]
}

export function occultationTargetTypes(occulter: OccultationOcculter): Array<OccultationTargetType> {
  const options = occultationTargetOptions(occulter)
  const types: Array<OccultationTargetType> = []
  for (let i = 0; i < options.length; i++) types.push(options[i].targetType)
  return types
}

export function occultationTargetTypeSupported(occulter: OccultationOcculter,
  targetType: OccultationTargetType): boolean {
  const types = occultationTargetTypes(occulter)
  for (let i = 0; i < types.length; i++) {
    if (types[i] === targetType) return true
  }
  return false
}

export function occultationDefaultTargetType(occulter: OccultationOcculter): OccultationTargetType {
  if (occulter === 'planet') return 'satellite'
  return 'star'
}

export function occultationPredictorKind(occulter: OccultationOcculter,
  targetType: OccultationTargetType): string | undefined {
  if (!occultationTargetTypeSupported(occulter, targetType)) return undefined
  const options = occultationTargetOptions(occulter)
  for (let i = 0; i < options.length; i++) {
    if (options[i].targetType === targetType) return options[i].predictorKind
  }
  return undefined
}

export function occultationQuery(occulter: OccultationOcculter,
  targetType: OccultationTargetType): OccultationQuery {
  const resolved = occultationTargetTypeSupported(occulter, targetType)
    ? targetType : occultationDefaultTargetType(occulter)
  const kind = occultationPredictorKind(occulter, resolved)
  return {
    occulter: occulter,
    targetType: resolved,
    predictorKind: kind !== undefined ? kind : OCCULTATION_PREDICTOR_KIND_ASTEROID_STAR
  }
}

const LEGACY_KIND_MAP: Record<string, OccultationQuery> = {
  'lunar-occultation': { occulter: 'moon', targetType: 'star', predictorKind: 'lunar-occultation' },
  'lunar': { occulter: 'moon', targetType: 'star', predictorKind: 'lunar-occultation' },
  'moon': { occulter: 'moon', targetType: 'star', predictorKind: 'lunar-occultation' },
  'lunar-planet-occultation': { occulter: 'moon', targetType: 'planet', predictorKind: 'lunar-planet-occultation' },
  'lunar-planet': { occulter: 'moon', targetType: 'planet', predictorKind: 'lunar-planet-occultation' },
  'moon-planet': { occulter: 'moon', targetType: 'planet', predictorKind: 'lunar-planet-occultation' },
  'planet-star-occultation': { occulter: 'planet', targetType: 'star', predictorKind: 'planet-star-occultation' },
  'planet-star': { occulter: 'planet', targetType: 'star', predictorKind: 'planet-star-occultation' },
  'planet-satellite-occultation': { occulter: 'planet', targetType: 'satellite', predictorKind: 'planet-satellite-occultation' },
  'planet-satellite': { occulter: 'planet', targetType: 'satellite', predictorKind: 'planet-satellite-occultation' },
  'asteroid-occultation': { occulter: 'asteroid', targetType: 'star', predictorKind: 'asteroid-occultation' },
  'asteroid': { occulter: 'asteroid', targetType: 'star', predictorKind: 'asteroid-occultation' }
}

export function occultationQueryFromLegacyKind(kind: string): OccultationQuery | undefined {
  const clean = kind.trim().toLowerCase()
  if (clean.length === 0) return undefined
  const mapped = LEGACY_KIND_MAP[clean]
  if (mapped === undefined) return undefined
  return {
    occulter: mapped.occulter,
    targetType: mapped.targetType,
    predictorKind: mapped.predictorKind
  }
}

export function occultationQueryFromOcculterValue(value: string): OccultationOcculter | undefined {
  const clean = value.trim().toLowerCase()
  if (clean === 'moon' || clean === 'lunar' || clean === '月掩星' || clean === '月掩行星') return 'moon'
  if (clean === 'planet' || clean === 'planetary' || clean === '行星掩星' || clean === '行星掩卫星') return 'planet'
  if (clean === 'asteroid' || clean === '小行星掩星') return 'asteroid'
  return undefined
}

export function occultationQueryFromRequest(occulterValue: string | undefined,
  targetValue: string | undefined, kindValue: string | undefined): OccultationQuery | undefined {
  const kindClean = kindValue !== undefined ? kindValue.trim().toLowerCase() : ''
  if (kindClean.length > 0 && kindClean !== 'all') {
    const fromKind = occultationQueryFromLegacyKind(kindClean)
    if (fromKind !== undefined) return fromKind
  }
  const occulter = occulterValue !== undefined ? occultationQueryFromOcculterValue(occulterValue) : undefined
  if (occulter === undefined) return undefined
  const targetClean = targetValue !== undefined ? targetValue.trim().toLowerCase() : ''
  let targetType: OccultationTargetType = occultationDefaultTargetType(occulter)
  if (targetClean === 'star' || targetClean === '恒星' || targetClean === 'stars') targetType = 'star'
  else if (targetClean === 'planet' || targetClean === '行星' || targetClean === 'planets') targetType = 'planet'
  else if (targetClean === 'satellite' || targetClean === '卫星' || targetClean === 'satellites') targetType = 'satellite'
  return occultationQuery(occulter, targetType)
}

export function occultationPredictorKindIsKnown(kind: string): boolean {
  return occultationQueryFromLegacyKind(kind) !== undefined
}

export function occultationOcculterForPredictorKind(kind: string): OccultationOcculter | undefined {
  const query = occultationQueryFromLegacyKind(kind)
  return query !== undefined ? query.occulter : undefined
}

export function occultationTargetTypeForPredictorKind(kind: string): OccultationTargetType | undefined {
  const query = occultationQueryFromLegacyKind(kind)
  return query !== undefined ? query.targetType : undefined
}
