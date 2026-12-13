// 观测输入纯函数：星等只保留可解析的十进制数。
// 允许前导负号、一个小数点；最多 8 个字符，避免输入法混入字母/空格/多个符号。
export function sanitizeMagnitudeInput(value: string): string {
  let result = ''
  let hasDot = false
  let index = 0
  while (index < value.length && result.length < 8) {
    const ch = value.charAt(index)
    index += 1
    if (ch >= '0' && ch <= '9') {
      result += ch
      continue
    }
    if (ch === '-' && result.length === 0) {
      result += '-'
      continue
    }
    if (ch === '.' && !hasDot) {
      hasDot = true
      if (result.length === 0) {
        result = '0.'
      } else if (result === '-') {
        result = '-0.'
      } else {
        result += '.'
      }
    }
  }
  return result
}

// 数字小键盘只承载绝对值，负号由 ± 状态合成；末尾孤立的小数点在保存前去掉。
export function signedMagnitudeInput(value: string, negative: boolean): string {
  const sanitized = sanitizeMagnitudeInput(value.trim())
  let draft = sanitized.startsWith('-') ? sanitized.substring(1) : sanitized
  if (draft.endsWith('.')) draft = draft.substring(0, draft.length - 1)
  if (draft.length === 0) return ''
  return negative ? '-' + draft : draft
}

// 把当前卫星 TLE 追加到备注；空行或已存在同一组 TLE 时保持原文，避免重复。
export function appendTleToNotes(notes: string, line1: string, line2: string, label: string): string {
  const first = line1.trim()
  const second = line2.trim()
  if (first.length === 0 || second.length === 0) return notes
  if (notes.includes(first) && notes.includes(second)) return notes
  const existing = notes.trim()
  const separator = existing.length > 0 ? '\n\n' : ''
  return existing + separator + label + ':\n' + first + '\n' + second
}

export interface ObservationTle {
  line1: string
  line2: string
}

// 记录条目的结构化 TLE（ohos.tle）；两行必须同时存在。备注里的 TLE 文本
// 只作为用户备注展示，不参与角标或复现，避免把任意两行文本误判为轨道。
export function observationEntryTle(line1: string | undefined,
  line2: string | undefined): ObservationTle | null {
  const first = (line1 ?? '').trim()
  const second = (line2 ?? '').trim()
  return first.length > 0 && second.length > 0 ? { line1: first, line2: second } : null
}

// 与记录表单“添加两行轨道参数”同一判据：自然卫星/月球不采集 TLE。
export function observationTargetIsSatellite(type: string, objtype: string): boolean {
  const value = (type + ' ' + objtype).toLowerCase()
  return value.includes('satellite') || value.includes('artificial') || objtype.includes('人造')
}

// 记录表单打开后用户可能改选其他天体；确认当前选中对象仍是记录目标。
export function observationTleTargetMatches(target: string, candidates: string[]): boolean {
  const wanted = target.trim().toLowerCase()
  if (wanted.length === 0) return true
  for (const raw of candidates) {
    const candidate = raw.trim().toLowerCase()
    if (candidate.length > 0 &&
      (candidate === wanted || candidate.includes(wanted) || wanted.includes(candidate))) {
      return true
    }
  }
  return false
}
