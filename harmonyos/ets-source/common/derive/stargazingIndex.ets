// 离线观星指数与城市光污染评估（纯函数，无 UI/NAPI/store 依赖）。
// 融合：当前 Bortle 等级（或本地离线估算 Bortle）、太阳高度（日间/暮光/黑夜）与月面高度/照度，
// 输出直观的 0-100 分观星指数、估算肉眼极限星等（NELM）、一句人话观测建议，
// 并判断是否需要提醒用户“匹配本地真实肉眼星等”（避免强光害城区星图暗星过多与肉眼脱节）。

export type StargazingGrade = 'daylight' | 'excellent' | 'good' | 'fair' | 'poor'

// 暗空/观星指数等级强调色：日间多色区分；夜间独立使用无蓝/绿的暖红-琥珀配色，降低夜间屏幕蓝光刺激。
export function stargazingGradeAccent(grade: StargazingGrade, night: boolean): string {
  if (night) {
    if (grade === 'excellent') return '#E6B85C'
    if (grade === 'good') return '#D08A4A'
    if (grade === 'fair') return '#B85C3A'
    if (grade === 'poor') return '#9C3A28'
    return '#8A3020'
  }
  if (grade === 'excellent') return '#4CD995'
  if (grade === 'good') return '#5BC0FF'
  if (grade === 'fair') return '#F5B841'
  if (grade === 'poor') return '#FF7A59'
  return '#94A3B8'
}

export interface StargazingConditionInput {
  onEarth: boolean
  sunAltitudeDeg: number
  moonAltitudeDeg: number
  moonIlluminationPct: number
  bortleScale: number
  estimatedBortle: number
  estimatedBortleCity: string
  // NASA Black Marble VIIRS 离线实测连续 Bortle（1.0..9.0）；未就绪传 -1，自动回退城市库估算。
  viirsBortleFloat?: number
  realisticStarVisibility: boolean
  language?: string
}

export interface StargazingIndexSummary {
  available: boolean
  score: number
  grade: StargazingGrade
  gradeLabel: string
  nelm: number
  effectiveBortle: number
  estimatedBortle: number
  estimatedBortleFloat: number
  estimatedBortleSource: 'viirs' | 'city'
  estimatedBortleCity: string
  headline: string
  advice: string
  skyStatusTag: string
  moonStatusTag: string
  shouldSuggestRealisticMatch: boolean
  mismatchWithEstimated: boolean
}

// Bortle 1..9 对应的无月黑夜基准肉眼极限星等（NELM）。
const BORTLE_BASE_NELM: number[] = [
  7.1, // 1: 顶级暗夜
  6.6, // 2: 典型暗空
  6.2, // 3: 乡村星空
  5.7, // 4: 郊区过渡
  5.2, // 5: 郊区
  4.8, // 6: 亮郊区
  4.3, // 7: 城市边缘
  3.9, // 8: 城市
  3.5  // 9: 核心城区
]

export function bortleBaseNelm(bortle: number): number {
  const idx = Math.max(1, Math.min(9, Math.round(Number.isFinite(bortle) ? bortle : 4))) - 1
  return BORTLE_BASE_NELM[idx]
}

export function clampBortle(bortle: number, fallback: number = 4): number {
  if (!Number.isFinite(bortle) || bortle <= 0) return fallback
  return Math.max(1, Math.min(9, Math.round(bortle)))
}

// 「匹配肉眼星等」恢复入口判定：仅当存在匹配前快照、当前状态仍是本次匹配应用的状态
// （手动改 Bortle、关现实星等、应用预设后自动失效），且恢复确实会改变当前状态时可用。
export function isStargazingMatchRestorable(
  preBortle: number, preRealistic: boolean, matchedBortle: number,
  currentBortle: number, currentRealistic: boolean): boolean {
  if (!Number.isFinite(preBortle) || preBortle < 1) return false
  if (!Number.isFinite(matchedBortle) || matchedBortle < 1) return false
  if (!currentRealistic || Math.round(currentBortle) !== Math.round(matchedBortle)) return false
  return Math.round(preBortle) !== Math.round(matchedBortle) || !preRealistic
}

function isZhLanguage(lang?: string): boolean {
  if (!lang || lang.length === 0) return true
  const lower = lang.toLowerCase()
  return lower.startsWith('zh')
}

export function computeStargazingIndex(input: StargazingConditionInput): StargazingIndexSummary {
  const zh = isZhLanguage(input.language)
  const bortle = clampBortle(input.bortleScale, 4)
  const hasViirs = input.viirsBortleFloat !== undefined &&
    Number.isFinite(input.viirsBortleFloat) &&
    input.viirsBortleFloat >= 1.0
  const estBortleFloat = hasViirs
    ? Math.max(1.0, Math.min(9.0, Math.round((input.viirsBortleFloat as number) * 10) / 10))
    : clampBortle(input.estimatedBortle, bortle)
  const estBortle = clampBortle(estBortleFloat, bortle)
  const estSource: 'viirs' | 'city' = hasViirs ? 'viirs' : 'city'
  const city = input.estimatedBortleCity ? input.estimatedBortleCity.trim() : ''

  if (!input.onEarth) {
    return {
      available: false,
      score: 100,
      grade: 'excellent',
      gradeLabel: zh ? '地外无光害' : 'Off-Earth',
      nelm: 7.5,
      effectiveBortle: 1,
      estimatedBortle: 1,
      estimatedBortleFloat: 1.0,
      estimatedBortleSource: 'city',
      estimatedBortleCity: '',
      headline: zh ? '地外天体视角 · 无大气光污染' : 'Off-Earth sky · No light pollution',
      advice: zh ? '当前处于地球以外的观测点，不受城市光污染与月光散射影响。' : 'Observing from beyond Earth without urban light pollution.',
      skyStatusTag: zh ? '太空暗空' : 'Space',
      moonStatusTag: '',
      shouldSuggestRealisticMatch: false,
      mismatchWithEstimated: false
    }
  }

  const sunAlt = Number.isFinite(input.sunAltitudeDeg) ? input.sunAltitudeDeg : -30
  const moonAlt = Number.isFinite(input.moonAltitudeDeg) ? input.moonAltitudeDeg : -30
  const moonIllum = Math.max(0, Math.min(100, Number.isFinite(input.moonIlluminationPct) ? input.moonIlluminationPct : 0))

  // 对齐「今夜星」Score.ets 的天空分（暗空分）口径：bF = (10 - bortle) / 9 × 100
  // （B1=100, B4=67, B7=33, B8=22, B8.6=16, B9=11），使星象仪离线「暗空分」与今夜星
  // 「观星指数 = 天气分 × 天空分 ÷ 100」里的天空分严格同源；仅不含云量/气象折算。
  const effectiveBortleFloat = input.realisticStarVisibility
    ? (hasViirs && Math.abs(bortle - estBortle) <= 1 ? estBortleFloat : bortle)
    : Math.max(bortle, estBortleFloat)
  const effectiveBortle = clampBortle(effectiveBortleFloat, bortle)
  const baseNelm = bortleBaseNelm(effectiveBortle)
  const skyBase = Math.max(0.05, Math.min(1.0, (10.0 - effectiveBortleFloat) / 9.0))
  let score = Math.round(skyBase * 100)
  let nelm = baseNelm

  // 月光惩罚：与今夜星同源，月亮在地平以上按仰角与照度压制暗空分与肉眼极限星等。
  let moonPenaltyMag = 0
  let moonFactor = 1.0
  let moonStatusTag = zh ? '无月光干扰' : 'No moon glare'
  if (moonAlt > 0) {
    const altFactor = Math.min(1.0, Math.sin(Math.min(90, moonAlt) * Math.PI / 180) * 1.25)
    const illumFactor = Math.pow(moonIllum / 100, 1.35)
    moonPenaltyMag = Math.min(1.3, 1.35 * altFactor * illumFactor)
    moonFactor = Math.max(0.38, 1.0 - 0.62 * (moonIllum / 100) * altFactor)
    if (moonIllum >= 75) {
      moonStatusTag = zh ? `强月光 ${Math.round(moonIllum)}%` : `Bright Moon ${Math.round(moonIllum)}%`
    } else if (moonIllum >= 35) {
      moonStatusTag = zh ? `月光 ${Math.round(moonIllum)}%` : `Moon ${Math.round(moonIllum)}%`
    } else {
      moonStatusTag = zh ? `微弱月光 ${Math.round(moonIllum)}%` : `Faint Moon ${Math.round(moonIllum)}%`
    }
  } else if (moonIllum >= 70) {
    moonStatusTag = zh ? '月亮在地平下' : 'Moon below horizon'
  }

  // 太阳暮光/白昼状态判定。
  let skyStatusTag = zh ? '天文黑夜' : 'Dark night'
  let grade: StargazingGrade = 'good'
  if (sunAlt >= -0.8) {
    // 白天
    score = 0
    nelm = -1.5
    grade = 'daylight'
    skyStatusTag = zh ? '日间天光' : 'Daylight'
  } else if (sunAlt >= -6) {
    // 民用晨昏蒙影
    score = Math.min(20, Math.max(5, Math.round(20 - (sunAlt + 6) * 2.5)))
    nelm = Math.min(nelm, 1.8)
    grade = 'daylight'
    skyStatusTag = zh ? '民用暮光' : 'Civil twilight'
  } else if (sunAlt >= -12) {
    // 航海晨昏蒙影
    const twiFactor = Math.max(0.35, 1.0 - ((sunAlt + 12) / 6.0) * 0.55)
    score = Math.max(5, Math.round(score * moonFactor * twiFactor))
    nelm = Math.max(2.0, nelm - 1.2 - moonPenaltyMag * 0.4)
    skyStatusTag = zh ? '航海暮光' : 'Nautical twilight'
  } else if (sunAlt >= -18) {
    // 天文晨昏蒙影
    const twiFactor = Math.max(0.75, 1.0 - ((sunAlt + 18) / 6.0) * 0.20)
    score = Math.max(5, Math.round(score * moonFactor * twiFactor))
    nelm = Math.max(2.2, nelm - 0.35 - moonPenaltyMag)
    skyStatusTag = zh ? '天文暮光' : 'Astro twilight'
  } else {
    // 真正天文黑夜（与今夜星 sky = 100 * skyBase * moonF 完全同源）
    score = Math.max(5, Math.min(100, Math.round(score * moonFactor)))
    nelm = Math.max(2.4, nelm - moonPenaltyMag)
  }

  nelm = Math.round(nelm * 10) / 10
  // 等级阈值与今夜星 Score.ets 对齐：≥70 极佳 / ≥50 良 / ≥30 一般 / <30 差
  if (grade !== 'daylight') {
    if (score >= 70) grade = 'excellent'
    else if (score >= 50) grade = 'good'
    else if (score >= 30) grade = 'fair'
    else grade = 'poor'
  }

  let gradeLabel = ''
  let headline = ''
  let advice = ''
  if (grade === 'daylight') {
    gradeLabel = sunAlt >= -0.8 ? (zh ? '日间' : 'Daylight') : (zh ? '暮光' : 'Twilight')
    headline = sunAlt >= -0.8
      ? (zh ? '当前为白天 · 建议待入夜后观星' : 'Daytime · Wait for nightfall')
      : (zh ? `当前${skyStatusTag} · 仅亮行星与一等星可见` : `${skyStatusTag} · Bright planets & stars only`)
    advice = zh
      ? '天光未暗，普通星座尚难辨认；可先看月亮、金星或提前规划今晚目标。'
      : 'Sky is still bright; focus on the Moon, Venus, or plan targets for after dark.'
  } else if (grade === 'excellent') {
    gradeLabel = zh ? '极佳暗夜' : 'Excellent'
    headline = zh ? `极佳暗夜 · 肉眼约 ${nelm.toFixed(1)} 等` : `Dark sky · NELM ~${nelm.toFixed(1)}`
    advice = zh
      ? '光害与月光干扰极低，晴空时适合看银河、暗弱星座与深空天体（云量请以今夜星为准）。'
      : 'Minimal light & moon glare — great for the Milky Way and deep-sky when skies are clear.'
  } else if (grade === 'good') {
    gradeLabel = zh ? '良' : 'Good'
    headline = zh ? `暗空良好 · 肉眼约 ${nelm.toFixed(1)} 等` : `Good sky · NELM ~${nelm.toFixed(1)}`
    advice = moonPenaltyMag >= 0.45
      ? (zh ? '受月光影响暗星略减，但主要星座与亮星团依然清晰，背月方向效果更好。' : 'Moonlight dims faint stars, though major constellations remain clear away from the Moon.')
      : (zh ? '主要星座轮廓清晰，适合看亮星团、行星与空间站过境（不含实时云量）。' : 'Major constellations are clear; great for planets, bright clusters, and passes (excludes clouds).')
  } else if (grade === 'fair') {
    gradeLabel = zh ? '偏亮' : 'Fair'
    headline = zh ? `郊区偏亮 · 肉眼约 ${nelm.toFixed(1)} 等` : `Bright sky · NELM ~${nelm.toFixed(1)}`
    advice = zh
      ? '暗星较难辨认，建议优先看月亮、木星/金星等亮行星、1–2 等亮星及空间站过境。'
      : 'Faint stars wash out here — prioritize the Moon, bright planets, 1st-2nd mag stars, and passes.'
  } else {
    gradeLabel = zh ? '差 · 强光害' : 'Poor · Heavy Glow'
    headline = zh ? `强光害城区 · 肉眼约 ${nelm.toFixed(1)} 等` : `Heavy light pollution · NELM ~${nelm.toFixed(1)}`
    advice = zh
      ? '城市光污染严重，几乎看不到暗星；建议开启「匹配肉眼星等」，优先看月亮、行星与亮星。'
      : 'Severe city glow hides faint stars. Match realistic magnitude and focus on the Moon, planets, and brightest stars.'
  }

  const mismatchWithEstimated = Math.abs(bortle - estBortle) >= 2
  const shouldSuggestRealisticMatch = grade !== 'daylight' && (
    (effectiveBortle >= 6 && !input.realisticStarVisibility) ||
    (estBortle >= 6 && bortle + 2 <= estBortle)
  )

  return {
    available: true,
    score,
    grade,
    gradeLabel,
    nelm,
    effectiveBortle,
    estimatedBortle: estBortle,
    estimatedBortleFloat: estBortleFloat,
    estimatedBortleSource: estSource,
    estimatedBortleCity: city,
    headline,
    advice,
    skyStatusTag,
    moonStatusTag,
    shouldSuggestRealisticMatch,
    mismatchWithEstimated
  }
}
