// 原生 AstroCalcWorker 单活动槽（latest-wins）协作状态机：
// 前台长任务开始时抢占/中止后台自动轮询循环；后台自动任务仅在前台空闲且无其它后台任务时启动；
// 前台全部结束后恢复后台自动任务。纯状态机，无 ArkUI/@ohos/NAPI/store 依赖，可 Node 测试。
export interface AstroWorkerBackgroundRegistration {
  owner: string
  interrupt: () => void
  resume: () => void
}

export class AstroWorkerCoordinator {
  private foregroundOwners: Array<string> = []
  private backgrounds: Array<AstroWorkerBackgroundRegistration> = []
  private activeBackground: string = ''

  registerBackground(owner: string, interrupt: () => void, resume: () => void): void {
    for (let i = 0; i < this.backgrounds.length; i++) {
      if (this.backgrounds[i].owner === owner) {
        this.backgrounds[i] = { owner: owner, interrupt: interrupt, resume: resume }
        return
      }
    }
    this.backgrounds.push({ owner: owner, interrupt: interrupt, resume: resume })
  }

  isForegroundBusy(): boolean {
    return this.foregroundOwners.length > 0
  }

  foregroundOwnersSnapshot(): Array<string> {
    return this.foregroundOwners.slice()
  }

  activeBackgroundOwner(): string {
    return this.activeBackground
  }

  beginForeground(owner: string): void {
    const wasBusy = this.foregroundOwners.length > 0
    if (this.foregroundOwners.indexOf(owner) < 0) this.foregroundOwners.push(owner)
    if (!wasBusy) this.interruptBackgrounds()
  }

  endForeground(owner: string): void {
    const before = this.foregroundOwners.length
    this.foregroundOwners = this.foregroundOwners.filter((item: string) => item !== owner)
    if (before === this.foregroundOwners.length) return
    if (this.foregroundOwners.length > 0) return
    const snapshot = this.backgrounds.slice()
    for (let i = 0; i < snapshot.length; i++) snapshot[i].resume()
  }

  tryBeginBackground(owner: string): boolean {
    if (this.foregroundOwners.length > 0) return false
    if (this.activeBackground.length > 0 && this.activeBackground !== owner) return false
    this.activeBackground = owner
    return true
  }

  endBackground(owner: string): void {
    if (this.activeBackground === owner) this.activeBackground = ''
  }

  isBackgroundActive(): boolean {
    return this.activeBackground.length > 0
  }

  reset(): void {
    this.foregroundOwners = []
    this.activeBackground = ''
  }

  private interruptBackgrounds(): void {
    this.activeBackground = ''
    const snapshot = this.backgrounds.slice()
    for (let i = 0; i < snapshot.length; i++) snapshot[i].interrupt()
  }
}
