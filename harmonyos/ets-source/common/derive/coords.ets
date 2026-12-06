// 赤道/时角坐标解析与格式化纯函数（OBSERVING-LIST-RECORD-SHARE.md §6.4）。
// 解析提取自宿主 goToCoordinates 的内联逻辑并扩展格式；不 import 桥、store 或 UI。

function coordPadTwo(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString()
}

// 解析赤经/时角/赤纬的六十进制或十进制文本 → 数值（小时或度）。
// 支持：十进制 "5.588"、冒号 "5:35:17.3"、字母 "5h35m17.3s" / "41d16m09s"、
// 角度符号 "41°16′09″"、空格 "5 35 17"；末尾 N/E 为正、S/W 为负。
// 返回 NaN 表示不可解析。
function parseSexagesimal(text: string): number {
  let body = text.trim()
  if (body.length === 0) return NaN
  let sign = 1
  // 只有不含 h/d/m/° 等单位的文本才把末尾 N/S/E/W 当作方位后缀；
  // "5h35m17.3s" / "41d16m09s" 的 s 是秒单位，不能误判为 South。
  const hasUnitLetters = /[hHdD°º′″mM]/.test(body)
  if (!hasUnitLetters) {
    const point = body.substring(body.length - 1).toUpperCase()
    if (point === 'S' || point === 'W') {
      sign = -1
      body = body.substring(0, body.length - 1).trim()
    } else if (point === 'N' || point === 'E') {
      body = body.substring(0, body.length - 1).trim()
    }
  }
  if (body.startsWith('-')) {
    sign = -sign
    body = body.substring(1).trim()
  } else if (body.startsWith('+')) {
    body = body.substring(1).trim()
  }
  if (body.length === 0) return NaN
  const normalized = body
    .replace(/[hHdD°º]/g, ':')
    .replace(/[mM′]/g, ':')
    .replace(/[sS″]/g, ':')
    .replace(/['’"]/g, ':')
  let parts: string[] = []
  if (normalized.indexOf(':') >= 0) {
    parts = normalized.split(':')
  } else if (/\s+/.test(normalized.trim())) {
    parts = normalized.trim().split(/\s+/)
  } else {
    const value = Number(normalized)
    return Number.isFinite(value) ? sign * value : NaN
  }
  while (parts.length > 0 && parts[parts.length - 1].length === 0) parts.pop()
  if (parts.length === 0 || parts.length > 3) return NaN
  const numbers: number[] = []
  for (const part of parts) {
    const value = Number(part)
    if (!Number.isFinite(value) || value < 0) return NaN
    numbers.push(value)
  }
  if (numbers.length > 1 && numbers[1] >= 60) return NaN
  if (numbers.length > 2 && numbers[2] >= 60) return NaN
  let magnitude = numbers[0]
  if (numbers.length > 1) magnitude += numbers[1] / 60
  if (numbers.length > 2) magnitude += numbers[2] / 3600
  return sign * magnitude
}

export function parseHoursValue(text: string): number {
  return parseSexagesimal(text)
}

export function parseDegreesValue(text: string): number {
  return parseSexagesimal(text)
}

export function isValidRaHours(value: number): boolean {
  return Number.isFinite(value) && value >= 0 && value < 24
}

// 时角西正（子午圈以西为正），范围 (−12, 12]。
export function isValidHourAngleHours(value: number): boolean {
  return Number.isFinite(value) && value > -12 && value <= 12
}

export function isValidDecDegrees(value: number): boolean {
  return Number.isFinite(value) && value >= -90 && value <= 90
}

// J2000 数值 → 桌面兼容字符串（StelUtils::radToHmsStr / radToDmsStr 同风格）。
export function raHoursToHms(raHours: number): string {
  if (!Number.isFinite(raHours)) return ''
  const normalized = ((raHours % 24) + 24) % 24
  const totalSeconds = Math.round(normalized * 3600)
  let hours = Math.floor(totalSeconds / 3600)
  let minutes = Math.floor((totalSeconds % 3600) / 60)
  let seconds = totalSeconds % 60
  if (hours === 24) hours = 0
  if (minutes === 60) { minutes = 0; hours = (hours + 1) % 24 }
  return hours.toString() + 'h' + coordPadTwo(minutes) + 'm' + coordPadTwo(seconds) + 's'
}

export function decDegreesToDms(decDegrees: number): string {
  if (!Number.isFinite(decDegrees)) return ''
  const clamped = Math.max(-90, Math.min(90, decDegrees))
  const sign = clamped < 0 ? '-' : '+'
  const totalSeconds = Math.round(Math.abs(clamped) * 3600)
  const degrees = Math.floor(totalSeconds / 3600)
  const minutes = Math.floor((totalSeconds % 3600) / 60)
  const seconds = totalSeconds % 60
  return sign + degrees.toString() + 'd' + coordPadTwo(minutes) + 'm' + coordPadTwo(seconds) + 's'
}

// 面板行内短格式：05h35m / −05°23′。
export function raHoursToHmsShort(raHours: number): string {
  if (!Number.isFinite(raHours)) return ''
  const normalized = ((raHours % 24) + 24) % 24
  const totalMinutes = Math.round(normalized * 60)
  const hours = Math.floor(totalMinutes / 60) % 24
  const minutes = totalMinutes % 60
  return coordPadTwo(hours) + 'h' + coordPadTwo(minutes) + 'm'
}

export function decDegreesToDmsShort(decDegrees: number): string {
  if (!Number.isFinite(decDegrees)) return ''
  const clamped = Math.max(-90, Math.min(90, decDegrees))
  const sign = clamped < 0 ? '-' : '+'
  const totalMinutes = Math.round(Math.abs(clamped) * 60)
  const degrees = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  return sign + coordPadTwo(degrees) + '°' + coordPadTwo(minutes) + '′'
}
