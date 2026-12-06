import { CommandPort } from '../bridge/CommandPort'
import { ObservingTargetRecord, StellariumBridgeResponse } from '../common/types/StellariumTypes'
import { cloneObservingRecord } from '../common/derive/observing'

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

  // 桌面导入的 designation 可能是目录号（M 31）或别名；用引擎搜索解析为规范英文名，
  // 这样本地已有 "Andromeda Galaxy" 时能合并，而不是多出一条 "M 31"。
  // 解析失败保留原 designation，导入不阻塞。
  private applyImportedMatch(record: ObservingTargetRecord, query: string,
    response: StellariumBridgeResponse): boolean {
    if (response.ok !== true) return false
    const keys = response.keys !== undefined ? response.keys : []
    const ids = response.ids !== undefined ? response.ids : []
    const typeIds = response.typeIds !== undefined ? response.typeIds : []
    const localizedTypes = response.types !== undefined ? response.types : []
    const items = response.items !== undefined ? response.items : []
    const normalized = query.trim().toLowerCase()
    let matchIndex = -1
    for (let index = 0; index < keys.length; index++) {
      const id = ids.length > index ? ids[index].toLowerCase() : ''
      const key = keys[index].toLowerCase()
      const rawItem = items.length > index ? items[index] : undefined
      const item = typeof rawItem === 'string' ? rawItem.toLowerCase() : ''
      if (id === normalized || key === normalized || item === normalized) {
        matchIndex = index
        break
      }
    }
    if (matchIndex < 0) return false
    const englishName = keys[matchIndex].trim()
    if (englishName.length === 0) return false
    const catalogId = ids.length > matchIndex ? ids[matchIndex].trim() : ''
    record.key = englishName
    record.englishName = englishName
    record.catalogId = catalogId
    record.designation = catalogId.length > 0 ? catalogId : englishName
    record.objectType = typeIds.length > matchIndex ? typeIds[matchIndex] : ''
    if (localizedTypes.length > matchIndex && localizedTypes[matchIndex].length > 0) {
      record.objectTypeI18n = localizedTypes[matchIndex]
    }
    const rawItem = items.length > matchIndex ? items[matchIndex] : undefined
    if (typeof rawItem === 'string' && rawItem.trim().length > 0) {
      record.displayName = rawItem.trim()
    }
    return true
  }

  // 批量解析导入记录：逐条 query 引擎，精确命中才改写；结果按 key 去重，
  // 重复项计入 skipped。桥不可达时原样返回。
  resolveImportedRecords(records: ObservingTargetRecord[],
    onDone: (records: ObservingTargetRecord[], resolved: number, skipped: number) => void): void {
    const next = records.map((record: ObservingTargetRecord) => cloneObservingRecord(record))
    let resolved = 0
    const finish = (): void => {
      const seen = new Set<string>()
      const deduped: ObservingTargetRecord[] = []
      let skipped = 0
      for (const record of next) {
        if (seen.has(record.key)) {
          skipped += 1
          continue
        }
        seen.add(record.key)
        deduped.push(record)
      }
      onDone(deduped, resolved, skipped)
    }
    const port = this.port
    if (port === null) {
      finish()
      return
    }
    const step = (index: number): void => {
      if (index >= next.length) {
        finish()
        return
      }
      const record = next[index]
      if (record.custom || record.designation.trim().length === 0) {
        advance(index)
        return
      }
      const query = record.designation.trim()
      port.requestWhenReady('listMatchingObjects', query + '|10', (r: StellariumBridgeResponse) => {
        if (this.applyImportedMatch(record, query, r)) resolved += 1
        advance(index)
      }, () => { advance(index) })
    }
    const advance = (index: number): void => {
      setTimeout(() => { step(index + 1) }, 0)
    }
    step(0)
  }
}
