// 面板入口高度：由启动动作声明，换算为紧凑面板的吸附比例。
// 这里不读面板名、页面记忆或宿主状态；恢复哪个页面不参与打开高度的决定。

import { PanelEntryHeight, ShellAction } from '../types/StellariumTypes'

export const PANEL_ENTRY_STANDARD_RATIO: number = 0.6
export const PANEL_ENTRY_RAISED_RATIO: number = 0.9

export function panelEntrySnapRatio(height: PanelEntryHeight): number {
  return height === PanelEntryHeight.Raised ? PANEL_ENTRY_RAISED_RATIO : PANEL_ENTRY_STANDARD_RATIO
}

// 没有入口高度就是面板内继续浏览：当前比例原样保留，包括用户刚拖出的高度。
export function panelOpenSnapRatio(currentRatio: number, entryHeight?: PanelEntryHeight): number {
  return entryHeight === undefined ? currentRatio : panelEntrySnapRatio(entryHeight)
}

export function panelActionEntryHeight(action: ShellAction): PanelEntryHeight {
  return action.openHeight ?? PanelEntryHeight.Standard
}
