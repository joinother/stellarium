// PNG iTXt 纯函数：在 IEND 前插入 UTF-8 文本块，或按 keyword 读取。
// 不 import UI/桥；宿主只负责文件读写。用于 OBSERVING-LIST-RECORD-SHARE.md §10.1。

const PNG_SIGNATURE: number[] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

function utf8Bytes(text: string): number[] {
  const bytes: number[] = []
  for (let index = 0; index < text.length; index++) {
    let code = text.charCodeAt(index)
    if (code >= 0xD800 && code <= 0xDBFF && index + 1 < text.length) {
      const low = text.charCodeAt(index + 1)
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (low - 0xDC00) + 0x10000
        index += 1
      }
    }
    if (code < 0x80) {
      bytes.push(code)
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F))
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    } else {
      bytes.push(0xF0 | (code >> 18), 0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    }
  }
  return bytes
}

function decodeUtf8(bytes: Uint8Array, start: number, end: number): string {
  let text = ''
  let index = start
  while (index < end) {
    const first = bytes[index]
    let code = 0
    let size = 1
    if (first < 0x80) {
      code = first
    } else if ((first & 0xE0) === 0xC0) {
      code = first & 0x1F
      size = 2
    } else if ((first & 0xF0) === 0xE0) {
      code = first & 0x0F
      size = 3
    } else if ((first & 0xF8) === 0xF0) {
      code = first & 0x07
      size = 4
    } else {
      text += String.fromCharCode(0xFFFD)
      index += 1
      continue
    }
    if (index + size > end) {
      text += String.fromCharCode(0xFFFD)
      break
    }
    for (let offset = 1; offset < size; offset++) {
      code = (code << 6) | (bytes[index + offset] & 0x3F)
    }
    if (code <= 0xFFFF) {
      text += String.fromCharCode(code)
    } else {
      const adjusted = code - 0x10000
      text += String.fromCharCode(0xD800 + (adjusted >> 10))
      text += String.fromCharCode(0xDC00 + (adjusted & 0x3FF))
    }
    index += size
  }
  return text
}

function readU32(bytes: Uint8Array, offset: number): number {
  return ((bytes[offset] << 24) | (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) | bytes[offset + 3]) >>> 0
}

function writeU32(bytes: number[], value: number): void {
  bytes.push((value >>> 24) & 0xFF, (value >>> 16) & 0xFF, (value >>> 8) & 0xFF, value & 0xFF)
}

function crc32(bytes: Uint8Array, start: number, end: number): number {
  let crc = 0xFFFFFFFF
  for (let index = start; index < end; index++) {
    crc ^= bytes[index]
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc & 1) !== 0 ? (0xEDB88320 ^ (crc >>> 1)) : (crc >>> 1)
    }
  }
  return (crc ^ 0xFFFFFFFF) >>> 0
}

function isPng(bytes: Uint8Array): boolean {
  if (bytes.length < 20) return false
  for (let index = 0; index < PNG_SIGNATURE.length; index++) {
    if (bytes[index] !== PNG_SIGNATURE[index]) return false
  }
  return true
}

function chunkType(bytes: Uint8Array, offset: number): string {
  return String.fromCharCode(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
}

// iTXt: keyword\0 compressionFlag(0) compressionMethod(0) languageTag\0 translatedKeyword\0 text(UTF-8)
function buildChunk(keyword: string, text: string): Uint8Array {
  const data: number[] = []
  for (let index = 0; index < keyword.length; index++) data.push(keyword.charCodeAt(index) & 0x7F)
  data.push(0, 0, 0, 0, 0)
  const textBytes = utf8Bytes(text)
  for (const value of textBytes) data.push(value)
  const type = [0x69, 0x54, 0x58, 0x74]
  const body: number[] = []
  for (const value of type) body.push(value)
  for (const value of data) body.push(value)
  const crcSource = new Uint8Array(body)
  const crc = crc32(crcSource, 0, crcSource.length)
  const chunk: number[] = []
  writeU32(chunk, data.length)
  for (const value of body) chunk.push(value)
  writeU32(chunk, crc)
  return new Uint8Array(chunk)
}

// 返回插入后的新 PNG；文件不是合法 PNG 或找不到 IEND 时返回 null。
export function insertPngText(png: Uint8Array, keyword: string, text: string): Uint8Array | null {
  if (!isPng(png) || keyword.length === 0) return null
  let offset = 8
  while (offset + 12 <= png.length) {
    const length = readU32(png, offset)
    const type = chunkType(png, offset + 4)
    const end = offset + 12 + length
    if (end > png.length) return null
    if (type === 'IEND') {
      const chunk = buildChunk(keyword, text)
      const output = new Uint8Array(png.length + chunk.length)
      output.set(png.subarray(0, offset), 0)
      output.set(chunk, offset)
      output.set(png.subarray(offset), offset + chunk.length)
      return output
    }
    offset = end
  }
  return null
}

// 读取指定 keyword 的 iTXt 文本；无该块/压缩/损坏时返回 ''。
export function extractPngText(png: Uint8Array, keyword: string): string {
  if (!isPng(png)) return ''
  let offset = 8
  while (offset + 12 <= png.length) {
    const length = readU32(png, offset)
    const type = chunkType(png, offset + 4)
    const dataStart = offset + 8
    const dataEnd = dataStart + length
    if (dataEnd + 4 > png.length) return ''
    if (type === 'IEND') break
    if (type === 'iTXt' && length > 0) {
      let cursor = dataStart
      let decodedKeyword = ''
      while (cursor < dataEnd && png[cursor] !== 0) {
        decodedKeyword += String.fromCharCode(png[cursor])
        cursor += 1
      }
      if (decodedKeyword === keyword && cursor + 2 <= dataEnd) {
        const compressionFlag = png[cursor + 1]
        const compressionMethod = png[cursor + 2]
        if (compressionFlag !== 0 || compressionMethod !== 0) return ''
        cursor += 3
        while (cursor < dataEnd && png[cursor] !== 0) cursor += 1
        cursor += 1
        while (cursor < dataEnd && png[cursor] !== 0) cursor += 1
        cursor += 1
        return cursor < dataEnd ? decodeUtf8(png, cursor, dataEnd) : ''
      }
    }
    offset = dataEnd + 4
  }
  return ''
}
