import { OnlineHipsSurveyItem, SpectralDataset } from '../common/types/StellariumTypes'

// HiPS / TOAST 巡天域状态 store：持有巡天状态文案、多波段数据集列表、当前多波段图层 id 与状态文案，
// 以及可折叠的「更多在线 HiPS 巡天（China-VO / 自定义源）」目录状态。
// 消费方以 @ObjectLink 订阅；字段随桥回包更新，宿主与组件的刷新语义不变。
@Observed
export class SurveyStore {
  surveyStateText: string = ''
  spectralDatasets: Array<SpectralDataset> = []
  spectralActiveId: string = ''
  spectralStateText: string = ''
  // 更多在线 HiPS 巡天（默认收起，用户主动展开后才联网拉取 China-VO 目录）
  hipsCatalogExpanded: boolean = false
  hipsCatalogLoading: boolean = false
  hipsCatalogLoaded: boolean = false
  hipsCatalogSource: string = 'china-vo'
  hipsCatalogError: string = ''
  hipsCatalogActiveUrl: string = ''
  hipsCatalogActiveTitle: string = ''
  hipsCatalogTotalCount: number = 0
  hipsCatalogMatchedCount: number = 0
  hipsCatalogCustomCount: number = 0
  hipsCatalogQuery: string = ''
  hipsCatalogItems: Array<OnlineHipsSurveyItem> = []
}
