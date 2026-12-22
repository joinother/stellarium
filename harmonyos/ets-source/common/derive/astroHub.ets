// 天文计算 Hub 目录的纯数据与路由映射。
//
// Hub 只描述“有哪些工具、每个工具属于哪个分区、旧 astroTab 是多少”，
// 不读取 store、不发桥命令、不格式化时间；UI 与宿主都按这些纯函数做路由，
// 避免把 12 个工具的名字/说明/前置条件散落在 AstroPanel 与 MainWindowNativeNode。

export interface AstroHubTool {
  tab: number
  page: string
  group: number
  titleZh: string
  titleEn: string
  descZh: string
  descEn: string
  prereqZh?: string
  prereqEn?: string
}

export interface AstroHubSection {
  group: number
  titleZh: string
  titleEn: string
  summaryZh: string
  summaryEn: string
  tools: AstroHubTool[]
}

export const ASTRO_HUB_SECTIONS: AstroHubSection[] = [
  {
    group: 0,
    titleZh: '观测',
    titleEn: 'Observing',
    summaryZh: '今晚看什么、什么时候升起，以及高度与月相的可视化。',
    summaryEn: 'What to see tonight, rise and set times, altitude charts and lunar phases.',
    tools: [
      {
        tab: 5,
        page: 'tonight',
        group: 0,
        titleZh: '今晚推荐',
        titleEn: 'Tonight',
        descZh: '按当前地点与时间，挑出今晚值得观测的行星与流星雨。',
        descEn: 'Picks the best planets and meteor showers for the current place and time.'
      },
      {
        tab: 2,
        page: 'rts',
        group: 0,
        titleZh: '升降中天',
        titleEn: 'Rise, transit and set',
        descZh: '查看选中天体的升起、中天、落下时刻与高度变化。',
        descEn: 'Rise, transit, set and altitude evolution for the selected object.',
        prereqZh: '需先选中天体',
        prereqEn: 'Select an object first'
      },
      {
        tab: 4,
        page: 'graph',
        group: 0,
        titleZh: '观测图表',
        titleEn: 'Observing charts',
        descZh: '高度曲线、全年高度、月度可观测性、月距角与行星时序。',
        descEn: 'Altitude curves, annual elevation, monthly observability, lunar elongation and planet timelines.',
        prereqZh: '需先选中天体',
        prereqEn: 'Select an object first'
      },
      {
        tab: 9,
        page: 'moonPhases',
        group: 0,
        titleZh: '月相日历',
        titleEn: 'Moon phase calendar',
        descZh: '未来月相、照亮比例与每月月面日期一览。',
        descEn: 'Upcoming phases, illumination and monthly moon dates at a glance.'
      }
    ]
  },
  {
    group: 1,
    titleZh: '位置与数据',
    titleEn: 'Position and data',
    summaryZh: '行星坐标、星历表与行星物理数据的数值查询。',
    summaryEn: 'Planet coordinates, ephemeris tables and numerical planetary data.',
    tools: [
      {
        tab: 0,
        page: 'positions',
        group: 1,
        titleZh: '行星位置',
        titleEn: 'Planet positions',
        descZh: '行星地平坐标、日心黄道位置与目录天体坐标。',
        descEn: 'Horizontal, heliocentric ecliptic and catalog positions.'
      },
      {
        tab: 1,
        page: 'ephemeris',
        group: 1,
        titleZh: '星历表',
        titleEn: 'Ephemeris',
        descZh: '按日或按小时生成赤经、赤纬、距离与相位表。',
        descEn: 'Daily or hourly right ascension, declination, distance and phase tables.'
      },
      {
        tab: 6,
        page: 'planetCalc',
        group: 1,
        titleZh: '行星计算',
        titleEn: 'Planet calculator',
        descZh: '行星物理数据，以及两颗行星之间的距离曲线。',
        descEn: 'Planetary physical data and the distance curve between two planets.',
        prereqZh: '部分模式需选中天体',
        prereqEn: 'Some modes need a selected object'
      }
    ]
  },
  {
    group: 2,
    titleZh: '事件与历法',
    titleEn: 'Events and calendars',
    summaryZh: '天象事件、日月食与行星凌日、空间站凌掩、掩星计算与年度事件汇总。',
    summaryEn: 'Phenomena, eclipses and transits, satellite transits, occultation calculator and the annual almanac.',
    tools: [
      {
        tab: 3,
        page: 'phenomena',
        group: 2,
        titleZh: '天象',
        titleEn: 'Phenomena',
        descZh: '行星合、冲、大距与亮星合相等事件列表。',
        descEn: 'Conjunctions, oppositions, greatest elongations and bright-star events.'
      },
      {
        tab: 7,
        page: 'eclipseTransit',
        group: 2,
        titleZh: '食凌现象',
        titleEn: 'Eclipses and transits',
        descZh: '日食、月食与行星凌日；含食域地图与查看最佳观测点。',
        descEn: 'Solar and lunar eclipses plus planetary transits, with visibility maps and best-site view.'
      },
      {
        tab: 10,
        page: 'satelliteTransits',
        group: 2,
        titleZh: '空间站凌掩天体',
        titleEn: 'Satellite transits',
        descZh: '计算卫星凌日、凌月与凌行星的地面走廊、本地可见性与过境详情。',
        descEn: 'Satellite solar, lunar and planetary transit corridors, local visibility and event details.'
      },
      {
        tab: 11,
        page: 'occultationCalc',
        group: 2,
        titleZh: '掩星计算',
        titleEn: 'Occultation calculator',
        descZh: '计算月掩星与小行星掩星预报，筛选观测条件并查看路径与详情。',
        descEn: 'Lunar and asteroid occultation predictions, local filters, path details and maps.'
      },
      {
        tab: 8,
        page: 'almanac',
        group: 2,
        titleZh: '年历',
        titleEn: 'Almanac',
        descZh: '按年汇总太阳、月亮与行星的主要事件。',
        descEn: 'Annual overview of the main solar, lunar and planetary events.'
      }
    ]
  }
]

export function astroPageForTab(tab: number): string {
  if (tab === 5) return 'tonight'
  if (tab === 2) return 'rts'
  if (tab === 4) return 'graph'
  if (tab === 9) return 'moonPhases'
  if (tab === 0) return 'positions'
  if (tab === 1) return 'ephemeris'
  if (tab === 6) return 'planetCalc'
  if (tab === 3) return 'phenomena'
  if (tab === 7) return 'eclipseTransit'
  if (tab === 8) return 'almanac'
  if (tab === 10) return 'satelliteTransits'
  if (tab === 11) return 'occultationCalc'
  return 'hub'
}

export function astroTabForPage(page: string): number {
  for (let s = 0; s < ASTRO_HUB_SECTIONS.length; s++) {
    const tools = ASTRO_HUB_SECTIONS[s].tools
    for (let i = 0; i < tools.length; i++) {
      if (tools[i].page === page) return tools[i].tab
    }
  }
  return -1
}

export function astroToolForPage(page: string): AstroHubTool | undefined {
  for (let s = 0; s < ASTRO_HUB_SECTIONS.length; s++) {
    const tools = ASTRO_HUB_SECTIONS[s].tools
    for (let i = 0; i < tools.length; i++) {
      if (tools[i].page === page) return tools[i]
    }
  }
  return undefined
}

export function astroToolTitle(page: string, zh: boolean): string {
  const tool = astroToolForPage(page)
  if (tool === undefined) return zh ? '工具' : 'Tool'
  return zh ? tool.titleZh : tool.titleEn
}

export function astroToolDescription(page: string, zh: boolean): string {
  const tool = astroToolForPage(page)
  if (tool === undefined) return ''
  return zh ? tool.descZh : tool.descEn
}

export function astroToolPrerequisite(page: string, zh: boolean): string {
  const tool = astroToolForPage(page)
  if (tool === undefined) return ''
  if (zh) return tool.prereqZh ?? ''
  return tool.prereqEn ?? ''
}

export function astroToolGroupTitle(page: string, zh: boolean): string {
  const tool = astroToolForPage(page)
  if (tool === undefined) return ''
  for (let s = 0; s < ASTRO_HUB_SECTIONS.length; s++) {
    if (ASTRO_HUB_SECTIONS[s].group === tool.group) {
      return zh ? ASTRO_HUB_SECTIONS[s].titleZh : ASTRO_HUB_SECTIONS[s].titleEn
    }
  }
  return ''
}
