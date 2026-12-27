// 人造卫星显示名：天象日历过境预报与空间站凌掩标题共用同一套中文译名映射。
// 纯函数，无 UI/NAPI/store 依赖，可被 ArkTS 与 Node 测试直接执行。

function normalizedSatelliteKey(raw: string): string {
  return raw.trim().toUpperCase()
}

export function localizedSatelliteDisplayName(
  rawName: string,
  englishName: string,
  catalogId: string,
  chinese: boolean
): string {
  const raw = (rawName ?? '').trim()
  const english = (englishName ?? '').trim()
  const cid = (catalogId ?? '').trim()
  if (!chinese) {
    return english.length > 0 ? english : (raw.length > 0 ? raw : cid)
  }
  if (cid === '25544') return '国际空间站 ISS'
  if (cid === '48274') return '中国空间站 天宫'
  if (cid === '20580') return '哈勃空间望远镜'
  if (raw.length > 0 && raw !== english) return raw
  const upper = normalizedSatelliteKey(english.length > 0 ? english : raw)
  if (upper.includes('NOAA 19')) return 'NOAA 19 气象卫星'
  if (upper.includes('NOAA 20')) return 'NOAA 20 气象卫星'
  if (upper.includes('LANDSAT 8')) return '陆地卫星 8 号'
  if (upper.includes('SENTINEL-2A')) return '哨兵-2A 观测卫星'
  if (upper === 'AQUA') return 'Aqua 地球观测卫星'
  if (upper === 'TERRA') return 'Terra 地球观测卫星'
  if (upper === 'ISS' || upper.startsWith('ISS ') || upper.includes('ISS (ZARYA)')) return '国际空间站 ISS'
  if (upper === 'CSS' || upper.startsWith('CSS ') || upper.startsWith('TIANGONG') || upper === 'TIANHE') return '中国空间站 天宫'
  if (upper === 'HST' || upper.includes('HUBBLE')) return '哈勃空间望远镜'
  if (raw.length > 0) return raw
  if (english.length > 0) return english
  return cid.length > 0 ? '卫星 ' + cid : ''
}
