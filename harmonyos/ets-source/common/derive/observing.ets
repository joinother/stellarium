// 分享主图辅助：模拟状态判断与行星预渲染资源名。
// 观测计划/记录的业务逻辑在 observationShare.ets 与 C++ 插件；这里只服务分享渲染。

import { ObservingTargetRecord } from '../types/StellariumTypes'

export function isSimulatedObserved(record: ObservingTargetRecord): boolean {
  return record.observedTimeMode === 'simulated' && record.observedJd > 0
}

export function observingHeroPlanetArtName(englishName: string, displayName: string): string {
  const text = (englishName + ' ' + displayName).toLowerCase()
  if (text.includes('mercury') || text.includes('水星')) return 'calendar_mercury_detail'
  if (text.includes('venus') || text.includes('金星')) return 'calendar_venus_detail'
  if (text.includes('mars') || text.includes('火星')) return 'calendar_mars_detail'
  if (text.includes('jupiter') || text.includes('木星')) return 'calendar_planet_detail'
  if (text.includes('saturn') || text.includes('土星')) return 'calendar_saturn_detail'
  if (text.includes('uranus') || text.includes('天王星')) return 'calendar_uranus_detail'
  if (text.includes('neptune') || text.includes('海王星')) return 'calendar_neptune_detail'
  if (text.includes('moon') || text.includes('月球') || text.includes('月亮')) return 'calendar_moon_2_detail'
  return ''
}
