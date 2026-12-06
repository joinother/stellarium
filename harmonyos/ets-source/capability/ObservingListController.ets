import { CommandPort } from '../bridge/CommandPort'
import { StellariumBridgeResponse } from '../common/types/StellariumTypes'

// 观测列表域控制器：只依赖 CommandPort，不 import UI/ScanKit/文件系统。
// 负责需要引擎参与的动作（当年/时角 → J2000 换算、后续导出/分享的数据装配）。
export class ObservingListController {
  private port: CommandPort | null = null

  attachPort(port: CommandPort): void {
    this.port = port
  }

  // 当年赤道坐标 / 时角 → J2000。mode = 'date' | 'hourangle'；
  // hourangle 时 value1 为时角（小时，西正），否则为当年赤经（小时）。
  convertCoords(mode: string, value1: number, value2: number,
    onDone: (ok: boolean, raHours: number, decDegrees: number, error: string) => void): void {
    const port = this.port
    if (port === null) {
      onDone(false, 0, 0, 'engine unavailable')
      return
    }
    const payload = mode + '|' + value1.toString() + '|' + value2.toString()
    port.requestWhenReady('convertCoords', payload, (r: StellariumBridgeResponse) => {
      const raHours = r.raJ2000Hours ?? NaN
      const decDegrees = r.decJ2000Degrees ?? NaN
      if (r.ok === true && Number.isFinite(raHours) && Number.isFinite(decDegrees)) {
        onDone(true, raHours, decDegrees, '')
      } else {
        onDone(false, 0, 0, r.error ?? 'coordinate conversion failed')
      }
    }, (r: StellariumBridgeResponse) => {
      onDone(false, 0, 0, r.error ?? 'coordinate conversion failed')
    })
  }
}
