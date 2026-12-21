import { LayerStore } from '../../state/LayerStore'
import { LayerViewStore } from '../../state/LayerViewStore'
import { StargazingIndexCard } from '../layers/StargazingIndexCard'

// 快捷面板标题栏内的 42vp 观星条件条：复用完整观星指数组件的 compact 形态。
// 宿主在标题栏 chrome（PanelHeader 下方、滚动内容之上）挂载本组件，内容区不再重复显示。
@Component
export struct QuickStargazingStrip {
  @ObjectLink layerStore: LayerStore
  @ObjectLink layerViewStore: LayerViewStore
  @Prop routeOpacity: number = 1
  @Prop routeOffsetX: number = 0
  onMatchRealisticSky: (bortle: number) => void = () => {}
  onRestoreRealisticMatch: () => void = () => {}
  onOpenDetail: () => void = () => {}

  build() {
    Column() {
      StargazingIndexCard({
        layerStore: this.layerStore,
        layerViewStore: this.layerViewStore,
        onEarth: true,
        compact: true,
        onMatchRealisticSky: (bortle: number) => { this.onMatchRealisticSky(bortle) },
        onRestoreRealisticMatch: () => { this.onRestoreRealisticMatch() },
        onOpenDetail: () => { this.onOpenDetail() }
      })
    }
      .width('100%')
      .opacity(this.routeOpacity)
      .translate({ x: this.routeOffsetX, y: 0 })
  }
}
