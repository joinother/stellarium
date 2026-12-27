import { HelpHome } from '../help/HelpHome'
import { HelpTaskView } from '../help/HelpTaskView'
import { HelpStore } from '../../state/HelpStore'

// 帮助面板，对应 `activePanel === 'help'`：首页任务目录 + 任务详情。
//
// 当前任务 ID 放在宿主共享的 HelpStore：宿主据此让侧滑/返回键先从任务页退回
// 帮助首页，再关闭面板。任务内容来自离线目录；打开相关面板与工具面板经回调
// 交还宿主，本面板不执行任何变更命令。

@Component
export struct HelpPanel {
  @ObjectLink helpStore: HelpStore
  onOpenTools: () => void = () => {}
  onOpenPanel: (panel: string, layerTab?: number) => void = () => {}

  build() {
    Column() {
      if (this.helpStore.selectedTaskId.length === 0) {
        HelpHome({
          onSelectTask: (taskId: string) => { this.helpStore.selectedTaskId = taskId },
          onOpenTools: () => { this.onOpenTools() }
        })
      } else {
        HelpTaskView({
          taskId: this.helpStore.selectedTaskId,
          onBack: () => { this.helpStore.selectedTaskId = '' },
          onOpenPanel: (panel: string, layerTab?: number) => { this.onOpenPanel(panel, layerTab) }
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
