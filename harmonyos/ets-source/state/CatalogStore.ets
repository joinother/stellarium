import { StarCatalogItem, CatalogHealthEntry, StarCatalogRaw } from '../pages/MainWindowModels'
import { CatOption, NameItem } from '../pages/StellariumTypes'
import { I18n } from '../pages/I18n'
import { catalogIconForObjectType } from '../common/derive/catalog'
import { starCatalogHasMissingPrerequisite } from '../common/derive/starCatalogPolicy'

// —— 内置星表静态快照 ——
// 镜像 `stars/hip_gaia3/defaultStarsConfig.json` 的 9 级星表。引擎桥不可用时（UI-only 模拟器、
// 桥未就绪、或引擎未回包）用它渲染面板，保证始终能看到完整级表；桥回包到达后以引擎的
// `checked` 状态为准替换。`source` 由 url 派生，离线构建下用于标注下载渠道。
const STAR_SOURCEFORGE_BASE = 'https://sourceforge.net/projects/stellarium/files/Extra-data-files/stars-3.0/'
const STATIC_STAR_CATALOGS: StarCatalogRaw[] = [
  { id: 'stars0', fileName: 'stars_0_0v0_21.cat', count: 0.005, magRange: [-2, 6], sizeMb: 0.2, checked: true },
  { id: 'stars1', fileName: 'stars_1_0v0_16.cat', count: 0.022, magRange: [6, 7.5], sizeMb: 1.0, checked: true },
  { id: 'stars2', fileName: 'stars_2_0v0_17.cat', count: 0.14, magRange: [7.5, 9], sizeMb: 6.5, checked: true },
  { id: 'stars3', fileName: 'stars_3_0v0_10.cat', count: 0.42, magRange: [9, 10.5], sizeMb: 12.8, checked: true },
  { id: 'stars4', fileName: 'stars_4_1v0_6.cat', count: 1.7, magRange: [10.5, 12], sizeMb: 53.1, checked: true, url: STAR_SOURCEFORGE_BASE + 'stars_4_1v0_6.cat/download' },
  { id: 'stars5', fileName: 'stars_5_1v0_6.cat', count: 8.0, magRange: [12, 13.75], sizeMb: 245, checked: false, url: STAR_SOURCEFORGE_BASE + 'stars_5_1v0_6.cat/download' },
  { id: 'stars6', fileName: 'stars_6_1v0_4.cat', count: 29.8, magRange: [13.75, 15.5], sizeMb: 912, checked: false, url: STAR_SOURCEFORGE_BASE + 'stars_6_1v0_4.cat/download' },
  { id: 'stars7', fileName: 'stars_7_1v0_4.cat', count: 57.5, magRange: [15.5, 16.75], sizeMb: 1710, checked: false, url: STAR_SOURCEFORGE_BASE + 'stars_7_1v0_4.cat/download' },
  { id: 'stars8', fileName: 'stars_8_2v0_3.cat', count: 122.9, magRange: [16.75, 18], sizeMb: 1830, checked: false, url: STAR_SOURCEFORGE_BASE + 'stars_8_2v0_3.cat/download' }
]

// 星等整数补 ".0"（-2 -> -2.0），小数原样（13.75 -> 13.75）。
function catalogMagnitude(value: number): string {
  return Number.isInteger(value) ? value.toFixed(1) : value.toString()
}

function catalogMagRange(raw: number[] | undefined): string {
  if (raw === undefined || raw.length < 2) return ''
  return catalogMagnitude(raw[0]) + ' ~ ' + catalogMagnitude(raw[1])
}

function catalogSizeLabel(sizeMb: number | undefined): string {
  if (sizeMb === undefined || sizeMb <= 0) return ''
  return sizeMb >= 1024 ? (sizeMb / 1024).toFixed(1) + ' GB' : sizeMb.toString() + ' MB'
}

// count 以"百万"为单位；<1M 显示 K，>=1M 显示 M。
function catalogCountLabel(countMillions: number | undefined): string {
  if (countMillions === undefined || countMillions <= 0) return ''
  return countMillions < 1 ? Math.round(countMillions * 1000).toString() + 'K' : countMillions.toString() + 'M'
}

function catalogSourceLabel(url: string): string {
  const lower = url.toLowerCase()
  if (lower.indexOf('sourceforge') >= 0) return 'SourceForge'
  if (lower.indexOf('github') >= 0) return 'GitHub'
  return ''
}

// 从直链派生可浏览的"下载页面"（目录页）：去掉尾部 `/download` 与文件名，保留到目录。
// 例：.../stars-3.0/stars_5_1v0_6.cat/download -> .../stars-3.0/
function catalogSourcePage(url: string): string {
  if (url.length === 0) return ''
  let page = url
  const downloadSuffix = '/download'
  if (page.endsWith(downloadSuffix)) {
    page = page.substring(0, page.length - downloadSuffix.length)
  }
  const slash = page.lastIndexOf('/')
  return slash > 0 ? page.substring(0, slash + 1) : page
}

export function mapStarCatalogRaw(raw: StarCatalogRaw): StarCatalogItem {
  const url = raw.url ?? ''
  const partialBytes = typeof raw.partialBytes === 'number' && Number.isFinite(raw.partialBytes) && raw.partialBytes > 0
    ? raw.partialBytes : 0
  return {
    id: raw.id ?? '',
    name: raw.name ?? (raw.id ?? I18n.t('catalog_fallback')),
    size: catalogSizeLabel(raw.sizeMb),
    key: raw.key ?? '',
    fileName: raw.fileName ?? '',
    url: url,
    html: raw.html ?? '',
    checked: raw.checked === true || raw.checked === 'true' || raw.checked === 1,
    magRange: catalogMagRange(raw.magRange),
    count: catalogCountLabel(raw.count),
    sizeMb: raw.sizeMb ?? 0,
    checksum: raw.checksum ?? '',
    source: catalogSourceLabel(url),
    sourcePage: catalogSourcePage(url),
    removable: raw.removable === true,
    partialBytes: partialBytes
  }
}

export function buildStarCatalogFallback(): StarCatalogItem[] {
  return STATIC_STAR_CATALOGS.map((raw: StarCatalogRaw): StarCatalogItem => mapStarCatalogRaw(raw))
}

// 星表域只保留 @Observed 数据、纯 helper 与面板读值。
// 桥查询 / 下载轮询 / 导入 / 卸载 / 三类 loader 在 StarCatalogController；
// 列表顺序（stars0…stars8）的前置判定在 common/derive/starCatalogPolicy.ets。
@Observed
export class CatalogStore {
  // 启动即以静态 9 级快照填充，保证面板/模拟器立即可渲染；桥回包到达后替换为引擎状态。
  catalogList: StarCatalogItem[] = buildStarCatalogFallback()
  catalogLoading: boolean = false
  catalogBusy: boolean = false
  catalogDownloadingId: string = ''
  catalogErrorId: string = ''
  catalogRemovingId: string = ''
  catalogProgressBytes: number = 0
  catalogTotalBytes: number = 0
  catalogSpeedBps: number = 0
  catalogProgressPercent: number = 0
  catalogMsg: string = ''
  // 手动导入进行中（按 MD5 识别，与下载态分开）。
  catalogImporting: boolean = false
  starCatalogHealth: CatalogHealthEntry = {}
  objectCatalogCategories: CatOption[] = []

  // stars0…stars8 必须逐级连续加载；判定在纯函数模块，面板/控制器共用。
  hasMissingPrerequisite(id: string): boolean {
    return starCatalogHasMissingPrerequisite(this.catalogList, id)
  }

  // ==== 搜索域分类 chips 的「取值 / 选项」助手 ====
  //
  // 读本 store 的 `objectCatalogCategories`；`searchCategoryLabel` / `categoryObjectIcon`
  // 另需搜索域当前分类，经显式入参传入，避免 store 相互 import。

  // 目录 moduleId → 本地化标签；查不到回退 fallback。
  private catalogLabelForModule(moduleId: string, fallback: ResourceStr): ResourceStr {
    for (const option of this.objectCatalogCategories) {
      if (option.moduleId === moduleId) return option.label
    }
    return fallback
  }

  // 搜索面板内置分类表。
  searchCategoryOptions(): Array<CatOption> {
    const core: CatOption[] = [
      { code: 'planet', label: this.catalogLabelForModule('SolarSystem:planet', I18n.t('i0103')), moduleId: 'SolarSystem:planet', iconKey: 'catalog_planet' },
      { code: 'moon', label: this.catalogLabelForModule('SolarSystem:moon', I18n.objectType('Moon')), moduleId: 'SolarSystem:moon', iconKey: 'catalog_moon' },
      { code: 'comet', label: this.catalogLabelForModule('SolarSystem:comet', I18n.objectType('Comet')), moduleId: 'SolarSystem:comet', iconKey: 'catalog_comet' },
      { code: 'asteroid', label: this.catalogLabelForModule('SolarSystem:asteroid', I18n.objectType('Asteroid')), moduleId: 'SolarSystem:asteroid', iconKey: 'catalog_asteroid' },
      { code: 'star', label: this.catalogLabelForModule('StarMgr', I18n.t('i0104')), moduleId: 'StarMgr', iconKey: 'catalog_star' },
      { code: 'variable', label: this.catalogLabelForModule('StarMgr:1', I18n.objectType('Variable star')), moduleId: 'StarMgr:1', iconKey: 'catalog_variable_star' },
      { code: 'constellation', label: this.catalogLabelForModule('ConstellationMgr', I18n.objectType('Constellation')), moduleId: 'ConstellationMgr', iconKey: 'catalog_constellation' },
      { code: 'galaxy', label: this.catalogLabelForModule('NebulaMgr:0', I18n.objectType('Galaxy')), moduleId: 'NebulaMgr:0', iconKey: 'catalog_galaxy' },
      { code: 'cluster', label: this.catalogLabelForModule('NebulaMgr:5', I18n.objectType('Cluster')), moduleId: 'NebulaMgr:5', iconKey: 'catalog_cluster' },
      { code: 'nebula', label: this.catalogLabelForModule('NebulaMgr:200', I18n.t('i0107')), moduleId: 'NebulaMgr:200', iconKey: 'catalog_nebula' },
      { code: 'messier', label: this.catalogLabelForModule('NebulaMgr:100', I18n.t('i0108')), moduleId: 'NebulaMgr:100', iconKey: 'catalog_messier' },
      { code: 'artificial', label: this.catalogLabelForModule('ArtificialObjects', I18n.t('search_artificial_objects')), moduleId: 'ArtificialObjects', iconKey: 'catalog_satellite' },
      { code: 'satellite', label: this.catalogLabelForModule('Satellites', I18n.objectType('Artificial satellite')), moduleId: 'Satellites', iconKey: 'catalog_satellite' }
    ]
    return core
  }

  // 插件目录动态追加的分类。
  searchDynamicCategoryOptions(): Array<CatOption> {
    const core = this.searchCategoryOptions()
    const knownModules: Record<string, boolean> = {}
    for (const option of core) knownModules[option.moduleId ?? ''] = true
    const dynamic: CatOption[] = []
    for (const option of this.objectCatalogCategories) {
      if (!knownModules[option.moduleId ?? ''] && option.isPluginCatalog === true) dynamic.push(option)
    }
    dynamic.sort((left: CatOption, right: CatOption) => String(left.label).localeCompare(String(right.label)))
    return dynamic
  }

  // 内置 + 动态分类去重合并。
  searchAllCategoryOptions(): Array<CatOption> {
    const result: CatOption[] = []
    const modules: Record<string, boolean> = {}
    for (const option of [...this.searchCategoryOptions(), ...this.searchDynamicCategoryOptions()]) {
      const key = option.moduleId || option.code
      if (!modules[key]) {
        modules[key] = true
        result.push(option)
      }
    }
    return result
  }

  // 分类 code → 图标键。
  searchCategoryIcon(category: string): string {
    for (const option of this.searchCategoryOptions()) {
      if (option.code === category) return option.iconKey ?? 'catalog_plugin'
    }
    for (const option of this.objectCatalogCategories) {
      if (option.code === category) return option.iconKey ?? 'catalog_plugin'
    }
    return 'catalog_plugin'
  }

  // 分类 code → 目录 moduleId。
  categoryModuleIdFor(category: string): string {
    for (const option of this.searchCategoryOptions()) {
      if (option.code === category) return option.moduleId ?? ''
    }
    for (const option of this.objectCatalogCategories) {
      if (option.code === category) return option.moduleId ?? ''
    }
    return ''
  }

  // 当前分类的显示标签（当前分类经显式入参传入）。
  searchCategoryLabel(category: string): string {
    for (const option of this.searchCategoryOptions()) {
      if (option.code === category) return String(option.label)
    }
    for (const option of this.objectCatalogCategories) {
      if (option.code === category) return String(option.label)
    }
    return I18n.t('search_browse_categories')
  }

  // 分类浏览条目的图标（当前分类经显式入参传入）。
  categoryObjectIcon(item: NameItem, category: string): string {
    return catalogIconForObjectType(item.type ?? '', this.searchCategoryIcon(category))
  }
}
