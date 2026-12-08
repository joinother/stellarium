#!/usr/bin/env node
// 构建星象仪空间站在轨航天员中文化静态源（/v1/spaceflight/crew.json + manifest.json）。
// 数据来源：本地镜像 /srv/tle-mirror/v1/catalogs/spaceflight/people-in-space.json（零重复抓上游、已去外链脱敏）；
// 查名优先级：人工权威表 overrides.json > 永久缓存 > 国内权威源（中国载人航天官网 cmse.gov.cn/hty + 百度百科开放 API）
// + DeepSeek 联网搜索（deepseek-flash + deepseek_web_search）核验正名；严禁离线大模型盲猜中国籍航天员拼音姓名；
// 发布前强制执行中国主权与规范地名校验（中国香港特别行政区/中国澳门特别行政区/中国台湾地区/西藏/新疆等）及内容安全门禁。

import { createHash, createPrivateKey, randomUUID, sign as cryptoSign } from 'node:crypto'
import { access, mkdir, open, readFile, rename, rm } from 'node:fs/promises'
import { constants as fsConstants } from 'node:fs'
import { basename, dirname, join } from 'node:path'
import { pathToFileURL } from 'node:url'

const COUNTRY_ZH = {
  cn: '中国', china: '中国', "people's republic of china": '中国', prc: '中国',
  us: '美国', 'united states': '美国', 'united states of america': '美国', usa: '美国',
  ru: '俄罗斯', russia: '俄罗斯', 'russian federation': '俄罗斯',
  ca: '加拿大', canada: '加拿大',
  jp: '日本', japan: '日本',
  de: '德国', germany: '德国',
  fr: '法国', france: '法国',
  it: '意大利', italy: '意大利',
  gb: '英国', 'united kingdom': '英国', uk: '英国',
  in: '印度', india: '印度',
  ae: '阿联酋', 'united arab emirates': '阿联酋', uae: '阿联酋',
  sa: '沙特阿拉伯', 'saudi arabia': '沙特阿拉伯',
  se: '瑞典', sweden: '瑞典',
  dk: '丹麦', denmark: '丹麦',
  by: '白俄罗斯', belarus: '白俄罗斯',
  pl: '波兰', poland: '波兰',
  hu: '匈牙利', hungary: '匈牙利',
  pk: '巴基斯坦', pakistan: '巴基斯坦',
  kz: '哈萨克斯坦', kazakhstan: '哈萨克斯坦',
  tr: '土耳其', turkey: '土耳其', 'türkiye': '土耳其',
  es: '西班牙', spain: '西班牙',
  nl: '荷兰', netherlands: '荷兰',
  be: '比利时', belgium: '比利时',
}

// 中国港澳台及边疆/自治区主权与规范表述强制映射（统一归口中国 flag_code='cn'，不与主权国家并列）。
const CHINA_REGION_RULES = [
  {
    codes: new Set(['hk']),
    names: new Set(['hong kong', 'hong kong sar', 'hong kong, china', '香港', '香港特别行政区', '中国香港', '中国香港特别行政区']),
    countryEn: 'Hong Kong, China',
    countryZh: '中国香港特别行政区',
    flagCode: 'cn',
  },
  {
    codes: new Set(['mo']),
    names: new Set(['macau', 'macao', 'macau sar', 'macao sar', 'macao, china', 'macau, china', '澳门', '澳門', '澳门特别行政区', '中国澳门', '中国澳门特别行政区']),
    countryEn: 'Macao, China',
    countryZh: '中国澳门特别行政区',
    flagCode: 'cn',
  },
  {
    codes: new Set(['tw']),
    names: new Set(['taiwan', 'taiwan, china', 'republic of china', 'roc', 'chinese taipei', 'formosa', '台湾', '台灣', '中华民国', '中華民國', '中国台湾', '中国台湾地区', '中华台北']),
    countryEn: 'Taiwan, China',
    countryZh: '中国台湾地区',
    flagCode: 'cn',
  },
  {
    codes: new Set([]),
    names: new Set(['tibet', 'xizang', 'xizang, china', 'tibet autonomous region', '西藏', '西藏自治区', '中国西藏', '中国西藏自治区']),
    countryEn: 'Xizang, China',
    countryZh: '中国西藏自治区',
    flagCode: 'cn',
  },
  {
    codes: new Set([]),
    names: new Set(['xinjiang', 'xinjiang, china', 'east turkestan', 'east turkistan', '新疆', '新疆维吾尔自治区', '中国新疆', '中国新疆维吾尔自治区', '东突', '东突厥斯坦']),
    countryEn: 'Xinjiang, China',
    countryZh: '中国新疆维吾尔自治区',
    flagCode: 'cn',
  },
  {
    codes: new Set([]),
    names: new Set(['inner mongolia', 'inner mongolia, china', '内蒙古', '内蒙古自治区', '中国内蒙古自治区']),
    countryEn: 'Inner Mongolia, China',
    countryZh: '中国内蒙古自治区',
    flagCode: 'cn',
  },
]

const AGENCY_ZH = {
  cmsa: '中国载人航天',
  cnsa: '中国国家航天局',
  nasa: '美国航天局',
  roscosmos: '俄罗斯航天局',
  csa: '加拿大航天局',
  esa: '欧洲航天局',
  jaxa: '日本宇宙航空研究开发机构',
  isro: '印度空间研究组织',
  mbrsc: '阿联酋航天中心',
  ssa: '沙特航天局',
  axiom: '公理航天',
  spacex: '太空探索技术公司',
  tasa: '中国台湾地区航天机构',
  nspo: '中国台湾地区航天机构',
}

const POSITION_ZH = {
  commander: '指令长',
  'flight engineer': '飞行工程师',
  pilot: '驾驶员',
  'payload specialist': '载荷专家',
  'mission specialist': '任务专家',
  'spaceflight participant': '太空飞行参与者',
}

const HARD_SAFETY_PATTERNS = [
  /https?:\/\//i,
  /<\s*\/?\s*(?:script|iframe|a\b|img\b|style|object|embed)/i,
  /[\x00-\x08\x0b\x0c\x0e-\x1f]/,
  /(?:台独|港独|藏独|疆独|东突|中华民国|中華民國|台湾国|台灣國|满洲国|滿洲國)/,
  /(?:颠覆国家|推翻政府|分裂国家|煽动颠覆|色情|裸聊|约炮|赌博|博彩|刷单|杀猪盘|洗钱|毒品|冰毒|仿真枪)/,
]

function hasCjk(text) {
  return typeof text === 'string' && /[\u4e00-\u9fff]/.test(text)
}

function cleanZhName(raw) {
  if (typeof raw !== 'string') return ''
  const cleaned = raw
    .replace(/\s*[（(][^）)]*[）)]\s*$/g, '')
    .replace(/[·•・.\s]+/g, (m) => (m.includes('·') || m.includes('•') || m.includes('・') ? '·' : ''))
    .trim()
  if (!hasCjk(cleaned) || cleaned.length > 24 || /https?:\/\/|[<>{}[\]]/.test(cleaned)) {
    return ''
  }
  return cleaned
}

export function normalizeRegionCompliance(country, flagCode) {
  const rawCountry = String(country || '').trim()
  const lowCountry = rawCountry.toLowerCase()
  const lowCode = String(flagCode || '').trim().toLowerCase()
  for (const rule of CHINA_REGION_RULES) {
    if ((lowCode && rule.codes.has(lowCode)) || rule.names.has(lowCountry)) {
      return {
        country: rule.countryEn,
        countryZh: rule.countryZh,
        flagCode: rule.flagCode,
      }
    }
  }
  const countryZh = COUNTRY_ZH[lowCode] || COUNTRY_ZH[lowCountry] || rawCountry
  return {
    country: rawCountry,
    countryZh,
    flagCode: lowCode,
  }
}

function translateAgencyZh(agency) {
  const raw = String(agency || '').trim()
  if (!raw) return ''
  return AGENCY_ZH[raw.toLowerCase()] || raw
}

function translatePositionZh(position) {
  const raw = String(position || '').trim()
  if (!raw) return ''
  return POSITION_ZH[raw.toLowerCase()] || raw
}

function translateSpacecraftZh(spacecraft) {
  const raw = String(spacecraft || '').trim()
  if (!raw) return ''
  const sz = /^Shenzhou\s+(\d+)$/i.exec(raw)
  if (sz) return `神舟${sz[1]}号`
  const soyuz = /^Soyuz\s+(.+)$/i.exec(raw)
  if (soyuz) return `联盟 ${soyuz[1]}`
  const crewDragon = /^(Crew-\d+)\s+Dragon$/i.exec(raw)
  if (crewDragon) return `龙飞船 ${crewDragon[1]}`
  if (/^Dragon\s+/i.test(raw)) return `龙飞船 ${raw.slice(7)}`
  if (/starliner/i.test(raw)) return `星际客机 ${raw.replace(/starliner/i, '').trim()}`.trim()
  return raw
}

export function assertSafeCrewOutput(doc) {
  if (!doc || typeof doc !== 'object' || !Array.isArray(doc.people)) {
    throw new Error('safety_check_failed: invalid crew document structure')
  }
  for (const person of doc.people) {
    if (!person || typeof person !== 'object') {
      throw new Error('safety_check_failed: invalid person record')
    }
    const code = String(person.flag_code || '').trim().toLowerCase()
    if (code === 'tw' || code === 'hk' || code === 'mo') {
      throw new Error(`safety_check_failed: non-compliant sovereign flag_code=${code}`)
    }
    const cz = String(person.countryZh || '').trim()
    if (/^(?:台湾|台灣|香港|澳门|澳門|西藏|新疆)$/.test(cz)) {
      throw new Error(`safety_check_failed: non-compliant standalone region label=${cz}`)
    }
    for (const [field, val] of Object.entries(person)) {
      if (typeof val !== 'string') continue
      if (val.length > 120) {
        throw new Error(`safety_check_failed: field ${field} exceeds max length`)
      }
      for (const pattern of HARD_SAFETY_PATTERNS) {
        if (pattern.test(val)) {
          throw new Error(`safety_check_failed: blocked content in field ${field}`)
        }
      }
    }
  }
}

async function parseKeyValueConf(filePath) {
  const conf = {}
  try {
    const raw = await readFile(filePath, 'utf8')
    for (const line of raw.split('\n')) {
      const trimmed = line.trim()
      if (!trimmed || trimmed.startsWith('#')) continue
      const idx = trimmed.indexOf('=')
      if (idx <= 0) continue
      const key = trimmed.slice(0, idx).trim()
      let val = trimmed.slice(idx + 1).trim()
      if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
        val = val.slice(1, -1)
      }
      conf[key] = val
    }
  } catch {}
  return conf
}

async function lookupZhWikiNames(people) {
  const titleToKey = new Map()
  for (const p of people) {
    const u = typeof p.url === 'string' ? p.url : ''
    const idx = u.indexOf('/wiki/')
    if (idx < 0) continue
    try {
      const title = decodeURIComponent(u.slice(idx + 6)).replaceAll('_', ' ')
      if (title) titleToKey.set(title, p)
    } catch {}
  }
  const result = new Map()
  if (titleToKey.size === 0) return result
  try {
    const titles = [...titleToKey.keys()].join('|')
    const url = `https://en.wikipedia.org/w/api.php?action=query&prop=langlinks&lllang=zh&lllimit=50&format=json&titles=${encodeURIComponent(titles)}`
    const resp = await fetch(url, {
      signal: AbortSignal.timeout(8000),
      headers: { 'user-agent': 'SkyInstrumentMirror/1.0 (+https://skyinstrument.cn)' },
    })
    if (!resp.ok) return result
    const data = await resp.json()
    const pages = data?.query?.pages || {}
    for (const page of Object.values(pages)) {
      const title = page?.title
      const zhRaw = page?.langlinks?.[0]?.['*']
      const zh = cleanZhName(zhRaw)
      if (title && zh && titleToKey.has(title)) {
        const person = titleToKey.get(title)
        result.set(`${person.name}|${person.country}`, zh)
      }
    }
  } catch (err) {
    console.warn(`[crew-feed] zh-wiki lookup skipped: ${err?.message || err}`)
  }
  return result
}

function toChineseNumeral(num) {
  const n = Number(num)
  if (!Number.isInteger(n) || n <= 0 || n >= 100) return String(num)
  const digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九']
  if (n < 10) return digits[n]
  if (n < 20) return `十${n % 10 ? digits[n % 10] : ''}`
  const tens = Math.floor(n / 10)
  const ones = n % 10
  return `${digits[tens]}十${ones ? digits[ones] : ''}`
}

function isChineseRegionPerson(person) {
  const norm = normalizeRegionCompliance(person?.country, person?.flag_code)
  return norm.flagCode === 'cn'
}

async function lookupCmseAstronauts() {
  const names = new Set()
  try {
    const resp = await fetch('https://www.cmse.gov.cn/hty/', {
      signal: AbortSignal.timeout(8000),
      headers: { 'user-agent': 'SkyInstrumentMirror/1.0 (+https://skyinstrument.cn)' },
    })
    if (!resp.ok) return []
    const html = await resp.text()
    for (const m of html.matchAll(/航天员\s*([\u4e00-\u9fff·]{2,12})/g)) {
      const cleaned = cleanZhName(m[1])
      if (cleaned && cleaned.length >= 2 && cleaned.length <= 12) names.add(cleaned)
    }
  } catch (err) {
    console.warn(`[crew-feed] cmse.gov.cn lookup skipped: ${err?.message || err}`)
  }
  return [...names]
}

async function lookupBaiduBaikeCrews(unresolved) {
  const keys = new Set()
  for (const p of unresolved) {
    const sc = String(p?.spacecraft || '').trim()
    const sz = /^Shenzhou\s+(\d+)$/i.exec(sc)
    if (sz) {
      keys.add(`神舟${toChineseNumeral(sz[1])}号`)
    } else if (/^Soyuz\s+/i.test(sc)) {
      keys.add(translateSpacecraftZh(sc).replace(/\s+/g, ''))
    }
  }
  const results = []
  for (const bkKey of keys) {
    try {
      const url = `https://baike.baidu.com/api/openapi/BaikeLemmaCardApi?scope=103&format=json&appid=379020&bk_key=${encodeURIComponent(bkKey)}&bk_length=400`
      const resp = await fetch(url, {
        signal: AbortSignal.timeout(8000),
        headers: { 'user-agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36' },
      })
      if (!resp.ok) continue
      const data = await resp.json()
      if (!data || !data.title) continue
      const crewNames = []
      for (const card of (Array.isArray(data.card) ? data.card : [])) {
        const cname = String(card?.name || '')
        if (!/(乘组|航天员|宇航员)/.test(cname)) continue
        for (const v of (Array.isArray(card?.value) ? card.value : [])) {
          const plain = String(v || '').replace(/<[^>]*>/g, '').replace(/\[\d+\]/g, '').trim()
          for (const part of plain.split(/[、,，\s/]+/)) {
            const c = cleanZhName(part)
            if (c && c.length >= 2) crewNames.push(c)
          }
        }
      }
      if (crewNames.length > 0 || data.abstract) {
        results.push({
          spacecraft: bkKey,
          crew: [...new Set(crewNames)],
          abstract: String(data.abstract || '').slice(0, 240),
        })
      }
    } catch (err) {
      console.warn(`[crew-feed] baike lookup (${bkKey}) skipped: ${err?.message || err}`)
    }
  }
  return results
}

function parseLlmTranslationList(content, unresolved, sourceTag) {
  const out = new Map()
  const stripped = String(content || '').replace(/^```(?:json)?|```$/gm, '').trim()
  const match = stripped.match(/\{[\s\S]*\}/)
  if (!match) return out
  const parsed = JSON.parse(match[0])
  const list = Array.isArray(parsed?.translations) ? parsed.translations : []
  for (const row of list) {
    const name = typeof row?.name === 'string' ? row.name.trim() : ''
    const nameZh = cleanZhName(row?.nameZh)
    if (!name || !nameZh) continue
    const matchPerson = unresolved.find((p) => p.name === name)
    if (!matchPerson) continue
    out.set(`${matchPerson.name}|${matchPerson.country}`, {
      nameZh,
      agencyZh: hasCjk(row?.agencyZh) && row.agencyZh.length <= 24 ? row.agencyZh.trim() : '',
      spacecraftZh: hasCjk(row?.spacecraftZh) && row.spacecraftZh.length <= 24 ? row.spacecraftZh.trim() : '',
      source: sourceTag,
    })
  }
  return out
}

async function translateBatchWithLlm(unresolved, conf, grounding = {}) {
  const out = new Map()
  if (unresolved.length === 0 || !conf.LLM_KEY) return out
  const endpoint = conf.LLM_ENDPOINT || 'https://api.deepseek.com/chat/completions'
  const searchModel = conf.LLM_SEARCH_MODEL || 'deepseek-flash'
  const fallbackModel = conf.LLM_MODEL || 'deepseek-chat'
  const items = unresolved.map((p) => {
    const norm = normalizeRegionCompliance(p.country, p.flag_code)
    return {
      name: p.name,
      country: norm.countryZh,
      agency: p.agency || '',
      spacecraft: p.spacecraft || '',
    }
  })
  const groundingParts = []
  if (Array.isArray(grounding.cmseNames) && grounding.cmseNames.length > 0) {
    groundingParts.push(`中国载人航天工程官网（cmse.gov.cn）官方航天员名录参考：${grounding.cmseNames.join('、')}`)
  }
  if (Array.isArray(grounding.baikeCrews) && grounding.baikeCrews.length > 0) {
    groundingParts.push(`百度百科飞船飞行乘组参考：${JSON.stringify(grounding.baikeCrews)}`)
  }
  const groundingBlock = groundingParts.length > 0
    ? `\n权威中文参考资料（请优先按拼音与任务精确匹配以下官方正名）：\n${groundingParts.join('\n')}\n`
    : ''

  const prompt =
    '请把以下在轨航天员信息核实并翻译为简体中文标准正名（遵循中国载人航天工程办公室及新华社官方译名；外国姓名用中间点“·”连接，不要保留英文）。\n' +
    '核验规则（极其重要）：\n' +
    '1. 优先从下方提供的中国载人航天官网名录或百度百科飞行乘组中按拼音与任务精确匹配；\n' +
    '2. 若参考资料中未覆盖某位航天员，请务必调用联网搜索工具（deepseek_web_search）查询中国载人航天官网、新华社或权威百科确认真实官方中文姓名；\n' +
    '3. 对于中国籍航天员（含港澳台），严禁凭拼音猜测汉字！如联网搜索仍无法 100% 确认官方姓名，该条 nameZh 必须返回空字符串 ""。\n' +
    '合规红线：严格遵循中华人民共和国主权与官方规范地名表述（香港→中国香港特别行政区、澳门→中国澳门特别行政区、台湾→中国台湾地区、西藏→中国西藏自治区、新疆→中国新疆维吾尔自治区）；严禁输出网址、HTML标签或任何不当表述。\n' +
    groundingBlock +
    '\n待核验列表：\n' + JSON.stringify(items) + '\n\n' +
    '只返回一个 JSON 对象，格式为 {"translations":[{"name":"原英文名","nameZh":"标准中文姓名","agencyZh":"中文机构名","spacecraftZh":"中文飞船名"}]}，不要输出任何解释或代码块标记。'

  // 1) 首选 DeepSeek 联网搜索模式（deepseek-flash + deepseek_web_search）
  try {
    const resp = await fetch(endpoint, {
      method: 'POST',
      signal: AbortSignal.timeout(45000),
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${conf.LLM_KEY}`,
      },
      body: JSON.stringify({
        model: searchModel,
        tools: [{ type: 'deepseek_web_search', name: 'deepseek_web_search' }],
        messages: [
          { role: 'system', content: '你是严谨的中文航天科技翻译与事实核查专家。遇到新航天员务必先参考权威名单或联网搜索确认官方正名，严禁猜测中国籍人名汉字，只输出严格 JSON。' },
          { role: 'user', content: prompt },
        ],
        temperature: 0.1,
        max_tokens: 1000,
        stream: false,
      }),
    })
    if (resp.ok) {
      const data = await resp.json()
      const content = String(data?.choices?.[0]?.message?.content || '').trim()
      const parsedMap = parseLlmTranslationList(content, unresolved, 'deepseek-web-search')
      if (parsedMap.size > 0) return parsedMap
    } else {
      console.warn(`[crew-feed] deepseek web-search HTTP ${resp.status}`)
    }
  } catch (err) {
    console.warn(`[crew-feed] deepseek web-search skipped: ${err?.message || err}`)
  }

  // 2) 降级兜底：仅对非中国籍航天员允许离线音译；中国籍绝不离线盲猜汉字
  const nonChinese = unresolved.filter((p) => !isChineseRegionPerson(p))
  if (nonChinese.length === 0) return out
  try {
    const nonCnItems = nonChinese.map((p) => {
      const norm = normalizeRegionCompliance(p.country, p.flag_code)
      return { name: p.name, country: norm.countryZh, agency: p.agency || '', spacecraft: p.spacecraft || '' }
    })
    const resp = await fetch(endpoint, {
      method: 'POST',
      signal: AbortSignal.timeout(25000),
      headers: {
        'content-type': 'application/json',
        authorization: `Bearer ${conf.LLM_KEY}`,
      },
      body: JSON.stringify({
        model: fallbackModel,
        messages: [
          { role: 'system', content: '你是严谨的中文航天科技翻译专家，严格遵循新华社外文人名译名规范，只输出严格 JSON。' },
          { role: 'user', content: '请将以下外籍在轨航天员信息翻译为简体中文（姓名用中间点“·”连接）：\n' + JSON.stringify(nonCnItems) + '\n只返回 JSON：{"translations":[{"name":"原英文名","nameZh":"标准中文姓名","agencyZh":"中文机构名","spacecraftZh":"中文飞船名"}]}' },
        ],
        temperature: 0.1,
        max_tokens: 800,
        stream: false,
      }),
    })
    if (!resp.ok) {
      console.warn(`[crew-feed] LLM fallback HTTP ${resp.status}`)
      return out
    }
    const data = await resp.json()
    const content = String(data?.choices?.[0]?.message?.content || '').trim()
    return parseLlmTranslationList(content, nonChinese, 'deepseek-ai-fallback')
  } catch (err) {
    console.warn(`[crew-feed] LLM fallback skipped: ${err?.message || err}`)
  }
  return out
}

export function buildEnrichedCrewDocument(rawDoc, cache = {}) {
  const enrichedPeople = rawDoc.people.map((p, index) => {
    const name = String(p.name || '').trim()
    const rawCountry = String(p.country || '').trim()
    const rawFlagCode = String(p.flag_code || '').trim().toLowerCase()
    const region = normalizeRegionCompliance(rawCountry, rawFlagCode)
    const agency = String(p.agency || '').trim()
    const position = String(p.position || '').trim()
    const spacecraft = String(p.spacecraft || '').trim()
    const key = `${name}|${rawCountry}`
    const cached = cache[key] || {}
    const nameZh = cleanZhName(cached.nameZh) || name
    const agencyZh = translateAgencyZh(agency) || cached.agencyZh || agency
    const spacecraftZh = translateSpacecraftZh(spacecraft) || cached.spacecraftZh || spacecraft
    return {
      id: typeof p.id === 'number' && Number.isFinite(p.id) ? p.id : index + 1,
      name,
      nameZh,
      country: region.country,
      countryZh: region.countryZh,
      flag_code: region.flagCode,
      agency,
      agencyZh,
      position,
      positionZh: translatePositionZh(position),
      spacecraft,
      spacecraftZh,
      iss: p.iss === true,
      launched: typeof p.launched === 'number' && Number.isFinite(p.launched) ? p.launched : 0,
    }
  })

  const outputDoc = {
    schemaVersion: 1,
    number: enrichedPeople.length,
    iss_expedition: typeof rawDoc.iss_expedition === 'number' ? rawDoc.iss_expedition : 0,
    people: enrichedPeople,
  }
  assertSafeCrewOutput(outputDoc)
  return outputDoc
}

async function atomicWrite(destination, text, mode = 0o644) {
  await mkdir(dirname(destination), { recursive: true })
  const tmp = join(dirname(destination), `.${basename(destination)}.${randomUUID()}.tmp`)
  try {
    const handle = await open(tmp, 'wx', mode)
    try {
      await handle.writeFile(text, 'utf8')
      await handle.sync()
    } finally {
      await handle.close()
    }
    await rename(tmp, destination)
  } finally {
    await rm(tmp, { force: true })
  }
}

function sha256Hex(bufferOrText) {
  return createHash('sha256').update(bufferOrText).digest('hex')
}

function parseArgs(argv) {
  const args = {
    input: '/srv/tle-mirror/v1/catalogs/spaceflight/people-in-space.json',
    out: '/srv/tle-mirror/v1/spaceflight',
    cache: '/var/lib/skyinstrument/crew-zh-cache.json',
    overrides: '/opt/tle-mirror/crew-feed/overrides.json',
    auditConf: '/etc/skyinstrument/audit.conf',
    dryRun: false,
  }
  for (let i = 0; i < argv.length; i++) {
    const k = argv[i]
    if (k === '--input') args.input = argv[++i]
    else if (k === '--out') args.out = argv[++i]
    else if (k === '--cache') args.cache = argv[++i]
    else if (k === '--overrides') args.overrides = argv[++i]
    else if (k === '--audit-conf') args.auditConf = argv[++i]
    else if (k === '--dry-run') args.dryRun = true
  }
  return args
}

async function main() {
  const args = parseArgs(process.argv.slice(2))
  const rawDoc = JSON.parse(await readFile(args.input, 'utf8'))
  if (!rawDoc || typeof rawDoc !== 'object' || !Array.isArray(rawDoc.people)) {
    throw new Error('invalid input people-in-space.json')
  }

  let cache = {}
  try {
    const loaded = JSON.parse(await readFile(args.cache, 'utf8'))
    if (loaded && typeof loaded === 'object' && !Array.isArray(loaded)) cache = loaded
  } catch {}

  let overrides = {}
  try {
    const loadedOv = JSON.parse(await readFile(args.overrides, 'utf8'))
    if (loadedOv && typeof loadedOv === 'object' && !Array.isArray(loadedOv)) overrides = loadedOv
  } catch {}

  // 人工权威覆写表最高优先级，永不被缓存或 AI 覆盖
  let cacheDirty = false
  for (const [k, v] of Object.entries(overrides)) {
    const zh = cleanZhName(typeof v === 'string' ? v : v?.nameZh)
    if (!zh) continue
    if (cache[k]?.nameZh !== zh || cache[k]?.source !== 'manual-override') {
      cache[k] = {
        nameZh: zh,
        agencyZh: typeof v === 'object' ? (v?.agencyZh || '') : '',
        spacecraftZh: typeof v === 'object' ? (v?.spacecraftZh || '') : '',
        source: 'manual-override',
        updatedAt: new Date().toISOString(),
      }
      cacheDirty = true
    }
  }

  const needLookup = []
  for (const p of rawDoc.people) {
    if (!p || typeof p.name !== 'string' || !p.name.trim()) continue
    const key = `${p.name.trim()}|${String(p.country || '').trim()}`
    if (!cleanZhName(cache[key]?.nameZh)) {
      needLookup.push(p)
    }
  }

  if (needLookup.length > 0) {
    // 1) 国内权威源预查（中国载人航天官网 + 百度百科开放 API）+ 英文维基跨语言
    const [cmseNames, baikeCrews, wikiMap] = await Promise.all([
      lookupCmseAstronauts(),
      lookupBaiduBaikeCrews(needLookup),
      lookupZhWikiNames(needLookup),
    ])
    const stillUnresolved = []
    for (const p of needLookup) {
      const key = `${p.name.trim()}|${String(p.country || '').trim()}`
      if (wikiMap.has(key)) {
        cache[key] = {
          nameZh: wikiMap.get(key),
          source: 'zh-wikipedia',
          updatedAt: new Date().toISOString(),
        }
        cacheDirty = true
      } else {
        stillUnresolved.push(p)
      }
    }
    if (stillUnresolved.length > 0) {
      const conf = await parseKeyValueConf(args.auditConf)
      const aiMap = await translateBatchWithLlm(stillUnresolved, conf, { cmseNames, baikeCrews })
      for (const p of stillUnresolved) {
        const key = `${p.name.trim()}|${String(p.country || '').trim()}`
        const aiEntry = aiMap.get(key)
        if (aiEntry && cleanZhName(aiEntry.nameZh)) {
          cache[key] = {
            nameZh: cleanZhName(aiEntry.nameZh),
            agencyZh: aiEntry.agencyZh || '',
            spacecraftZh: aiEntry.spacecraftZh || '',
            source: aiEntry.source || 'deepseek-web-search',
            updatedAt: new Date().toISOString(),
          }
          cacheDirty = true
        }
      }
    }
  }

  const outputDoc = buildEnrichedCrewDocument(rawDoc, cache)
  const payloadText = `${JSON.stringify(outputDoc, null, 2)}\n`
  const payloadBuf = Buffer.from(payloadText, 'utf8')
  const payloadSha = sha256Hex(payloadBuf)

  if (args.dryRun) {
    console.log(payloadText)
    return
  }

  if (cacheDirty) {
    await atomicWrite(args.cache, `${JSON.stringify(cache, null, 2)}\n`, 0o600)
  }

  const crewPath = join(args.out, 'crew.json')
  const manifestPath = join(args.out, 'manifest.json')
  let previousManifest = null
  try {
    previousManifest = JSON.parse(await readFile(manifestPath, 'utf8'))
  } catch {}

  async function signManifestIfKeyAvailable(targetManifestPath) {
    const keyPath = process.env.MANIFEST_SIGN_KEY || '/etc/skyinstrument-manifest-signing/manifest-signing-k1.pem'
    const keyId = process.env.MANIFEST_SIGN_KEY_ID || 'k1'
    try {
      await access(keyPath, fsConstants.R_OK)
    } catch {
      return false
    }
    const [manifestBytes, pem] = await Promise.all([readFile(targetManifestPath), readFile(keyPath, 'utf8')])
    const privateKey = createPrivateKey(pem)
    const sig = cryptoSign(null, manifestBytes, privateKey).toString('base64')
    await atomicWrite(`${targetManifestPath}.sig`, `${JSON.stringify({ alg: 'Ed25519', keyId, sig }, null, 2)}\n`, 0o644)
    return true
  }

  if (previousManifest?.sha256 === payloadSha && previousManifest?.bytes === payloadBuf.length) {
    let sigExists = true
    try { await access(`${manifestPath}.sig`, fsConstants.R_OK) } catch { sigExists = false }
    if (!sigExists) await signManifestIfKeyAvailable(manifestPath)
    console.log(`crew-feed unchanged (${outputDoc.people.length} astronauts, sha256=${payloadSha.slice(0, 12)})`)
    return
  }

  await atomicWrite(crewPath, payloadText, 0o644)
  const manifest = {
    schemaVersion: 1,
    updatedAt: new Date().toISOString(),
    feedPath: '/v1/spaceflight/crew.json',
    bytes: payloadBuf.length,
    sha256: payloadSha,
    count: outputDoc.people.length,
  }
  await atomicWrite(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`, 0o644)
  await signManifestIfKeyAvailable(manifestPath)
  console.log(`crew-feed published (${outputDoc.people.length} astronauts, sha256=${payloadSha.slice(0, 12)})`)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((err) => {
    console.error(`[crew-feed] fatal: ${err?.message || err}`)
    process.exit(1)
  })
}
