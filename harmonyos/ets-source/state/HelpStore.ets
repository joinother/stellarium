// 帮助中心的当前子页任务 ID（纯状态）。
//
// 帮助任务页是面板内子页，宿主需要知道它是否打开，才能把侧滑/返回键先用于
// 从任务页退回帮助首页，而不是直接关闭帮助面板或退回上一级面板。
// 只保存稳定任务 ID；文案与步骤由 common/derive/help/HelpCatalog 提供。
@Observed
export class HelpStore {
  selectedTaskId: string = ''
}
