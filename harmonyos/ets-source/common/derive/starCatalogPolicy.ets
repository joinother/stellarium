import { StarCatalogItem } from '../../pages/MainWindowModels'

// 星表下载/卸载策略的纯判定：逐级前置、移动数据二次确认阈值、蜂窝网络判定。
// 宿主只负责取网络能力与弹窗，控制器只负责桥调用与轮询。

// stars0…stars8 必须逐级连续加载；目标级之前存在未加载级时不可下载。
export function starCatalogHasMissingPrerequisite(catalogs: StarCatalogItem[], id: string): boolean {
  for (const item of catalogs) {
    if (item.id === id) return false
    if (!item.checked) return true
  }
  return false
}

// 大星表（>= 50 MB）在蜂窝流量下需要二次确认，避免误耗大额流量。
export function starCatalogNeedsCellularConfirm(sizeMb: number): boolean {
  return Number.isFinite(sizeMb) && sizeMb >= 50
}

// 仅蜂窝、且没有 Wi-Fi / 以太网时视为计费网络。
export function starCatalogCellularOnly(bearers: number[], cellular: number,
  wifi: number, ethernet: number): boolean {
  return bearers.includes(cellular) && !bearers.includes(wifi) && !bearers.includes(ethernet)
}
