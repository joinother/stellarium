// 空间站凌掩天体（tab 10 / satelliteTransits）域纯数据 store。
// 从 AstroStore 抽离的卫星凌日/凌月/凌行星扫描参数、结果与本地重算状态。
// 只保留数据与纯派生；桥调用、请求序号与取消由 SatelliteTransitController 持有。
import { SatelliteTransitItem, SatelliteTransitLocalResult, SatelliteTransitSourceStatus } from '../pages/StellariumTypes'

@Observed
export class SatelliteTransitStore {
  data: Array<SatelliteTransitItem> = []
  oemStatus: Array<SatelliteTransitSourceStatus> = []
  loaded: boolean = false
  loading: boolean = false
  error: string = ''
  days: number = 15
  radiusKm: number = 50
  selectedSats: Array<string> = ['48274', '25544']
  targets: Array<string> = ['sun', 'moon']
  customIds: string = ''
  minAltitudeDeg: number = 0
  selectedId: string = ''
  localResult: SatelliteTransitLocalResult | undefined = undefined
  localLoading: boolean = false
  localError: string = ''
  localVisibleOnly: boolean = false
  savedMessage: string = ''
  savedBusyId: string = ''
  autoSyncRunning: boolean = false
  autoSyncLastError: string = ''
  autoSyncLastSuccessAt: number = 0

  filtered(): Array<SatelliteTransitItem> {
    if (!this.localVisibleOnly) return this.data
    return this.data.filter((item: SatelliteTransitItem) => item.localVisible === true)
  }

  resetForObserverChange(): void {
    this.data = []
    this.oemStatus = []
    this.loading = false
    this.loaded = false
    this.error = ''
    this.selectedId = ''
    this.localResult = undefined
    this.localError = ''
    this.localLoading = false
  }
}
