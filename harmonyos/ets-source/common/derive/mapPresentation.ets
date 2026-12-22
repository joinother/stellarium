// 全屏事件地图的顶部玻璃面板展示模型（纯派生，无 UI/NAPI/store 依赖）。
// 图例颜色/形状与顶部面板形态由这里统一给出，地图 modal 只负责按模型渲染到顶部玻璃卡内部。
import { MapTopPanelKind } from './mapChrome'

export type MapLegendShape = 'bar' | 'square' | 'dot'

export interface MapLegendItem {
  key: string
  label: string
  shape: MapLegendShape
  color: string
  borderColor: string
}

export interface MapTopPanelModel {
  kind: MapTopPanelKind
  legend: Array<MapLegendItem>
  switcherVisible: boolean
  eventSubtitle: string
  eventTime: string
  filters: Array<string>
  activeFilter: string
}

export function eclipseMapLegend(mapKind: string, language: string): Array<MapLegendItem> {
  const zh = language.toLowerCase().startsWith('zh')
  if (mapKind === 'lunar') {
    return [
      { key: 'full', label: zh ? '全程可见' : 'Full', shape: 'square', color: '#CE4A2E', borderColor: '' },
      { key: 'rise-set', label: zh ? '带食月出/落' : 'Rise/Set', shape: 'square', color: '#DE7A52', borderColor: '' }
    ]
  }
  return [
    { key: 'central', label: zh ? '全食/环食带' : 'Central', shape: 'bar', color: '#FF4500', borderColor: '' },
    { key: 'deep-partial', label: zh ? '≥50% 深偏食' : '≥50%', shape: 'square',
      color: 'rgba(255, 130, 48, 0.72)', borderColor: '#FFB870' },
    { key: 'partial', label: zh ? '偏食区' : 'Partial', shape: 'square',
      color: 'rgba(34, 62, 108, 0.78)', borderColor: '#7CB8FF' }
  ]
}

export function eclipseMapTopPanelModel(mapKind: string, language: string): MapTopPanelModel {
  const zh = language.toLowerCase().startsWith('zh')
  const items = eclipseMapLegend(mapKind, language)
  items.push({
    key: 'best',
    label: mapKind === 'lunar' ? (zh ? '月下中心' : 'Zenith') : (zh ? '最佳点' : 'Max'),
    shape: 'dot',
    color: '#FFD54F',
    borderColor: ''
  })
  items.push({
    key: 'observer',
    label: zh ? '当前' : 'You',
    shape: 'dot',
    color: '#2979FF',
    borderColor: '#FFFFFF'
  })
  return {
    kind: 'eclipse',
    legend: items,
    switcherVisible: false,
    eventSubtitle: '',
    eventTime: '',
    filters: [],
    activeFilter: ''
  }
}

export function genericMapTopPanelModel(eventSubtitle: string, eventTime: string,
  filters: Array<string>, activeFilter: string): MapTopPanelModel {
  return {
    kind: 'generic',
    legend: [],
    switcherVisible: true,
    eventSubtitle: eventSubtitle,
    eventTime: eventTime,
    filters: filters.slice(),
    activeFilter: activeFilter
  }
}
