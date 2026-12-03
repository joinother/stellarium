#!/usr/bin/env node
/**
 * Unified one-click ops & distribution report for SkyInstrument (星象仪).
 *
 * Combines in parallel:
 *   1. ECS snapshot via Aliyun Workbench CLI (/usr/local/sbin/skyinstrument-ops-snapshot)
 *   2. Huawei AppGallery Connect official status & download/install reports (Service Account JWT)
 *
 * Usage:
 *   node scripts/ops-report.mjs                # Markdown report (last 7 days + coarse regions)
 *   node scripts/ops-report.mjs --days 14      # 14-day window
 *   node scripts/ops-report.mjs --no-geo       # Skip coarse IP region lookup (faster)
 *   node scripts/ops-report.mjs --json         # Machine-readable JSON output for AI/automation
 */

import { execFile } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { promisify } from 'node:util'

const execFileAsync = promisify(execFile)

const INSTANCE_ID = process.env.SKYINSTRUMENT_ECS_INSTANCE || 'i-uf68vk358s8l58afzswt'
const WORKBENCH_BIN = process.env.WORKBENCH_BIN || path.join(os.homedir(), '.local/bin/workbench')
const AGC_APP_ID = process.env.SKYINSTRUMENT_AGC_APP_ID || '6917612145896121937'
const AGC_SA_PATH = process.env.AGC_SA_CREDENTIALS || path.join(os.homedir(), '.agc/agc_private.json')
const CONNECT_CLI_JS =
  process.env.CONNECT_API_CLI_JS ||
  path.join(
    os.homedir(),
    '.gemini/config/plugins/harmonyos/skills/hmos-connect-api-cli-skill/scripts/connect-api-cli.js'
  )

const RELEASE_STATE_LABEL = {
  0: '已上架 (Released)',
  1: '审核不通过',
  2: '正在发布',
  3: '准备提交',
  4: '已删除',
  5: '正在升级',
  6: '已下架',
  7: '草稿',
  8: '更新审核中',
  9: '更新审核不通过',
  10: '已撤销审核',
  11: '已取消发布',
  12: '审核中',
}

function parseArgs(argv) {
  const opts = { days: 7, geo: true, json: false }
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    if (arg === '--json') opts.json = true
    else if (arg === '--no-geo') opts.geo = false
    else if (arg === '--days' && argv[i + 1]) {
      const n = Number(argv[++i])
      if (Number.isFinite(n)) opts.days = Math.max(1, Math.min(30, Math.trunc(n)))
    } else if (arg === '--help' || arg === '-h') {
      console.log('Usage: node scripts/ops-report.mjs [--days N] [--no-geo] [--json]')
      process.exit(0)
    }
  }
  return opts
}

function formatCst(ms) {
  if (!Number.isFinite(ms) || ms <= 0) return '-'
  return new Date(ms).toLocaleString('sv-SE', { timeZone: 'Asia/Shanghai' })
}

function ymdOffsetDays(offsetDays) {
  const d = new Date(Date.now() + offsetDays * 86400000)
  return d.toLocaleDateString('en-CA', { timeZone: 'Asia/Shanghai' }).replaceAll('-', '')
}

function createAgcJwt(sa) {
  const b64u = (v) => Buffer.from(v).toString('base64url')
  const now = Math.floor(Date.now() / 1000)
  const header = b64u(JSON.stringify({ alg: 'PS256', typ: 'JWT', kid: sa.key_id }))
  const payload = b64u(
    JSON.stringify({
      iss: sa.sub_account,
      aud: sa.token_uri || 'https://connect-api.cloud.huawei.com/api/oauth2/v1/token',
      iat: now,
      exp: now + 1800,
    })
  )
  const input = `${header}.${payload}`
  const sig = crypto
    .sign('sha256', Buffer.from(input), {
      key: sa.private_key,
      padding: crypto.constants.RSA_PKCS1_PSS_PADDING,
      saltLength: 32,
    })
    .toString('base64url')
  return `${input}.${sig}`
}

async function fetchAgcCsv(jwt, startTime, endTime, groupBy) {
  const url =
    `https://connect-api.cloud.huawei.com/api/report/distribution-operation-quality/v1/appDownloadExport/${AGC_APP_ID}` +
    `?language=zh-CN&startTime=${startTime}&endTime=${endTime}&groupBy=${groupBy}&exportType=CSV`
  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
  })
  const doc = await res.json()
  if (!res.ok || doc?.ret?.code !== 0 || !doc.fileURL) {
    throw new Error(`appDownloadExport(${groupBy}) failed: ${doc?.ret?.msg || res.status}`)
  }
  const csvRes = await fetch(doc.fileURL)
  const csvText = await csvRes.text()
  const lines = csvText.trim().split(/\r?\n/)
  if (lines.length <= 1) return []
  return lines.slice(1).map((line) => {
    const c = line.split(',')
    return {
      key: c[0],
      totalDownload: Number(c[4] || 0),
      updateDownload: Number(c[5] || 0),
      newDownload: Number(c[6] || 0),
      installSuccess: Number(c[8] || 0),
      newInstallSuccess: Number(c[13] || 0),
      totalUninstall: Number(c[14] || 0),
    }
  })
}

async function fetchAgcReport(days) {
  const result = { ok: false, appId: AGC_APP_ID }
  try {
    if (!fs.existsSync(AGC_SA_PATH)) {
      return { ...result, error: `Service account file not found: ${AGC_SA_PATH}` }
    }
    const sa = JSON.parse(fs.readFileSync(AGC_SA_PATH, 'utf8'))
    const jwt = createAgcJwt(sa)
    const endYmd = ymdOffsetDays(0)
    const startRecentYmd = ymdOffsetDays(-days)
    const start180Ymd = ymdOffsetDays(-179)

    const [daily, byVersion, appInfoRes] = await Promise.all([
      fetchAgcCsv(jwt, startRecentYmd, endYmd, 'date'),
      fetchAgcCsv(jwt, start180Ymd, endYmd, 'appVersion'),
      fs.existsSync(CONNECT_CLI_JS)
        ? execFileAsync(process.execPath, [CONNECT_CLI_JS, 'publish', 'app-info', '--app-id', AGC_APP_ID], {
            timeout: 20000,
            maxBuffer: 4 * 1024 * 1024,
          })
            .then(({ stdout }) => JSON.parse(stdout))
            .catch(() => null)
        : Promise.resolve(null),
    ])

    const totals180d = byVersion.reduce(
      (acc, r) => ({
        totalDownload: acc.totalDownload + r.totalDownload,
        newDownload: acc.newDownload + r.newDownload,
        updateDownload: acc.updateDownload + r.updateDownload,
        installSuccess: acc.installSuccess + r.installSuccess,
        newInstallSuccess: acc.newInstallSuccess + r.newInstallSuccess,
        totalUninstall: acc.totalUninstall + r.totalUninstall,
      }),
      { totalDownload: 0, newDownload: 0, updateDownload: 0, installSuccess: 0, newInstallSuccess: 0, totalUninstall: 0 }
    )

    const cmpSemverDesc = (a, b) => {
      const pa = a.key.split('.').map(Number)
      const pb = b.key.split('.').map(Number)
      const aNum = pa.length >= 2 && pa.every(Number.isFinite)
      const bNum = pb.length >= 2 && pb.every(Number.isFinite)
      if (aNum && bNum) {
        for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
          const diff = (pb[i] || 0) - (pa[i] || 0)
          if (diff !== 0) return diff
        }
        return 0
      }
      if (aNum !== bNum) return aNum ? -1 : 1
      return b.totalDownload - a.totalDownload
    }
    const ai = appInfoRes?.appInfo || {}
    return {
      ok: true,
      appId: AGC_APP_ID,
      versionNumber: ai.versionNumber || null,
      releaseState: ai.releaseState ?? null,
      releaseStateLabel: RELEASE_STATE_LABEL[ai.releaseState] || String(ai.releaseState ?? 'unknown'),
      totals180d,
      byVersion: byVersion.filter((r) => r.totalDownload > 0 || r.totalUninstall > 0).sort(cmpSemverDesc),
      daily,
    }
  } catch (err) {
    return { ...result, error: err instanceof Error ? err.message : String(err) }
  }
}

async function fetchEcsSnapshot(days, geo) {
  try {
    const cmd = `/usr/local/sbin/skyinstrument-ops-snapshot --days ${days}${geo ? ' --with-geo' : ''}`
    const { stdout } = await execFileAsync(
      WORKBENCH_BIN,
      ['exec', '-i', INSTANCE_ID, '--timeout', '60', '--output', 'json', '--command', cmd],
      { timeout: 70000, maxBuffer: 8 * 1024 * 1024 }
    )
    const wrapper = JSON.parse(stdout)
    if (wrapper.exit_code !== 0) {
      return { ok: false, error: wrapper.stderr || `exit_code=${wrapper.exit_code}` }
    }
    return { ok: true, ...JSON.parse(wrapper.output) }
  } catch (err) {
    return { ok: false, error: err instanceof Error ? err.message : String(err) }
  }
}

function collectAlerts(ecs, agc) {
  const alerts = []
  if (!ecs.ok) {
    alerts.push(`ECS 快照拉取失败: ${ecs.error}`)
  } else {
    const svc = ecs.host?.services || {}
    if (!svc.websiteNginxAlive) alerts.push('站点 nginx 未存活')
    if (svc.pushService !== 'active') alerts.push(`skyinstrument-push.service 状态异常: ${svc.pushService}`)
    if ((ecs.host?.diskRoot?.usedPct ?? 0) >= 85) alerts.push(`根分区磁盘占用过高: ${ecs.host.diskRoot.usedPct}%`)
    if ((ecs.mirror?.nonFreshSources?.length ?? 0) > 0) {
      const ids = ecs.mirror.nonFreshSources.map((s) => `${s.id}(${s.error || s.status})`).join(', ')
      alerts.push(`镜像存在非 fresh 源: ${ids}`)
    }
    if ((ecs.contentAudit?.highOrMedium?.length ?? 0) > 0) {
      alerts.push(`内容巡检存在 ${ecs.contentAudit.highOrMedium.length} 项中/高风险项`)
    }
    const today = ecs.traffic?.daily?.[0]
    if (today) {
      if (today.anomalies.app429 > 0) alerts.push(`今日 APP 接口出现 ${today.anomalies.app429} 次 HTTP 429 限流`)
      if (today.anomalies.app5xx > 0) alerts.push(`今日 APP 接口出现 ${today.anomalies.app5xx} 次 HTTP 5xx 错误`)
    }
  }
  if (!agc.ok) {
    alerts.push(`AGC 报表拉取失败: ${agc.error}`)
  }
  return alerts
}

function renderMarkdown(report) {
  const { generatedAt, days, alerts, agc, ecs } = report
  const out = []
  out.push(`# 星象仪全盘运维与分发简报（近 ${days} 天）`)
  out.push(`> 生成时间：${generatedAt}`)
  out.push('')

  if (alerts.length === 0) {
    out.push('**健康状态：✅ 全部正常（零中/高告警，今日 APP 接口零 429 / 5xx）**')
  } else {
    out.push('**⚠️ 待关注告警：**')
    for (const a of alerts) out.push(`- ${a}`)
  }
  out.push('')

  // 1. AGC Distribution
  out.push('## 1. 华为应用市场分发（AGC 官方 T+1 报表）')
  if (!agc.ok) {
    out.push(`- 拉取失败：${agc.error}`)
  } else {
    const t = agc.totals180d
    out.push(
      `- 当前版本：**${agc.versionNumber || '-'}**（${agc.releaseStateLabel}） | 近 180 天累计：总下载 **${t.totalDownload}**（新下载 **${t.newDownload}** / 更新 **${t.updateDownload}**），总卸载 **${t.totalUninstall}**`
    )
    out.push('')
    out.push('| 日期 | 总下载 | 新下载 | 更新下载 | 总卸载 |')
    out.push('|---|---:|---:|---:|---:|')
    for (const r of agc.daily.slice(0, days)) {
      out.push(`| ${r.key} | ${r.totalDownload} | ${r.newDownload} | ${r.updateDownload} | ${r.totalUninstall} |`)
    }
    if (agc.byVersion.length > 0) {
      out.push('')
      out.push('**按版本累计：** ' + agc.byVersion.slice(0, 6).map((v) => `\`${v.key}\`(${v.totalDownload}下载/${v.newDownload}新)`).join(' · '))
    }
  }
  out.push('')

  // 2. ECS Traffic & Anomalies
  out.push('## 2. 后端接口请求与推送（`skyinstrument.cn`）')
  if (!ecs.ok) {
    out.push(`- 拉取失败：${ecs.error}`)
  } else {
    const daily = ecs.traffic?.daily || []
    out.push('| 日期 | APP 请求（独立 IP） | 卫星 | 日历 | 空间站 | `.sig` | 推送 | 官网 200 | APP 429/5xx |')
    out.push('|---|---:|---:|---:|---:|---:|---:|---:|---:|')
    for (const d of daily) {
      const a = d.appApi
      const anom = d.anomalies
      out.push(
        `| ${d.date} | ${a.requests}（${a.uniqueIps}） | ${a.satellites} | ${a.calendar} | ${a.spaceflight} | ${a.sig} | ${a.push} | ${d.website200.requests}（${d.website200.uniqueIps} IP） | ${anom.app429} / ${anom.app5xx} |`
      )
    }

    const p = ecs.push || {}
    out.push('')
    out.push(
      `- **云端推送订阅**：总设备 **${p.subscriberCount ?? 0}** 台（24h 活跃 ${p.updatedLast24h ?? 0} / 7d 活跃 ${p.updatedLast7d ?? 0}），主题分布：\`${JSON.stringify(p.enabledTopics || {})}\`，缓存事件 ${p.cachedEventsCount ?? 0} 条，回执 ${p.receiptsCount ?? 0} 条`
    )

    const regions = ecs.traffic?.appRegions || []
    if (regions.length > 0) {
      out.push(
        `- **近 ${days} 天 APP 地域分布（粗粒度）**：` +
          regions
            .slice(0, 12)
            .map((r) => `${r.region}(${r.uniqueIps}IP)`)
            .join('、')
      )
    }

    // 3. Mirror, Calendar, Audit & Host
    out.push('')
    out.push('## 3. 镜像、在线日历、巡检与主机健康')
    const m = ecs.mirror || {}
    const ms = m.sources || {}
    out.push(
      `- **数据镜像**：\`${m.status}\`（fresh ${ms.fresh ?? '-'}/${m.sourceCount ?? '-'}，stale ${ms.stale ?? 0}，unavail ${ms.unavailable ?? 0}，清单龄 ${Math.round((m.manifestAgeSeconds || 0) / 60)} 分钟）`
    )
    if ((m.nonFreshSources || []).length > 0) {
      out.push(`  - 非 fresh 源：${m.nonFreshSources.map((s) => `\`${s.id}\`(${s.error || s.status})`).join('、')}`)
    }
    const cal = ecs.calendarFeed || {}
    out.push(
      `- **在线天象日历**：更新于 ${formatCst(cal.updatedAtMs)}，共 ${cal.entryCount ?? 0} 条动态条目` +
        ((cal.entries || []).length > 0 ? `（${cal.entries.map((e) => `${e.kind}:${e.title}`).join('；')}）` : '')
    )
    const ca = ecs.contentAudit || {}
    if (ca.available) {
      out.push(
        `- **内容巡检**：最近检查 ${ca.checkedAt}，共 ${ca.totalFiles} 文件，分级统计 \`${JSON.stringify(ca.byLevel || {})}\`（中/高告警 **${(ca.highOrMedium || []).length}** 项）`
      )
    }
    const h = ecs.host || {}
    out.push(
      `- **主机状态**：负载 \`${(h.loadAvg || []).join('/')}\` | 内存 ${h.memory?.usedMB}/${h.memory?.totalMB} MB (${h.memory?.usedPct}%) | 磁盘 ${h.diskRoot?.usedGB}/${h.diskRoot?.totalGB} GB (${h.diskRoot?.usedPct}%) | 站点 nginx=${h.services?.websiteNginxAlive ? 'UP' : 'DOWN'} · push=${h.services?.pushService}`
    )
  }
  return out.join('\n')
}

async function main() {
  const opts = parseArgs(process.argv.slice(2))
  const [ecs, agc] = await Promise.all([
    fetchEcsSnapshot(opts.days, opts.geo),
    fetchAgcReport(opts.days),
  ])
  const report = {
    schemaVersion: 1,
    generatedAt: formatCst(Date.now()),
    days: opts.days,
    alerts: collectAlerts(ecs, agc),
    agc,
    ecs,
  }
  if (opts.json) {
    console.log(JSON.stringify(report, null, 2))
  } else {
    console.log(renderMarkdown(report))
  }
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : String(err))
  process.exit(1)
})
