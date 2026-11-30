// Push Kit V3 云端订阅同步服务（与 https://skyinstrument.cn/push/v1/subscription 同步）。
// 仅在用户同意隐私协议、开启系统通知且启用云端推送主题（火箭发射 / 彗星与突发天象 / 流星雨极大）时，
// 上传匿名 Push Token、所选主题开关、静默时段与可选粗粒度纬度（整数度，用于极光可见纬度过滤）；
// 当用户全部关闭或撤回隐私同意时自动退订并删除云端记录。

import { http } from '@kit.NetworkKit'
import hilog from '@ohos.hilog'
import { hasCurrentPrivacyConsent } from '../qability/PrivacyConsent'
import { OFFLINE_APPGALLERY_BUILD } from '../common/types/MainWindowModels'
import { MIRROR_ORIGIN } from './MirrorManifestClient'
import { PushTokenFetcher } from './PushTokenFetcher'

const PUSH_SUBSCRIPTION_URL: string = MIRROR_ORIGIN + '/push/v1/subscription'
const PUSH_UNSUBSCRIBE_URL: string = MIRROR_ORIGIN + '/push/v1/subscription/unsubscribe'
const REQUEST_TIMEOUT_MS: number = 6000

export interface CloudPushSyncInput {
  notificationEnabled: boolean
  topicRocket: boolean
  topicTransient: boolean
  topicMeteor: boolean
  topicPlanet: boolean
  topicMoon: boolean
  /** 仅当端侧本地代理提醒权限不可用时，才把年度流星雨极大交给云端兜底，避免与本地提醒双响。 */
  localReminderUnavailable?: boolean
  highlightOnly: boolean
  timingMode: string
  dndEnabled: boolean
  dndSatelliteOnly: boolean
  dndStartMinutes: number
  dndEndMinutes: number
  coarseLat?: number
  language: string
}

export interface CloudPushSyncResult {
  ok: boolean
  subscribed: boolean
  skipped?: boolean
  statusText: string
  token?: string
}

interface CloudPushTopicPayload {
  rocket: boolean
  transient: boolean
  meteor: boolean
  planet: boolean
  moon: boolean
}

interface CloudPushRequestBody {
  token: string
  topics: CloudPushTopicPayload
  highlightOnly: boolean
  timingMode: string
  dndEnabled: boolean
  dndSatelliteOnly: boolean
  dndStartMinutes: number
  dndEndMinutes: number
  utcOffsetMinutes: number
  coarseLat: number | null
  language: string
}

interface CloudPushServerResponse {
  ok?: boolean
  subscribed?: boolean
  activeTopics?: string[]
  upcomingCount?: number
  error?: string
}

export class CloudPushSubscriptionService {
  private static instance: CloudPushSubscriptionService | null = null
  private cachedToken: string = ''
  private lastSyncedDigest: string = ''
  private hasSyncedActive: boolean = false
  private inFlight: Promise<CloudPushSyncResult> | null = null
  private pendingInput: CloudPushSyncInput | null = null

  public static getInstance(): CloudPushSubscriptionService {
    if (CloudPushSubscriptionService.instance === null) {
      CloudPushSubscriptionService.instance = new CloudPushSubscriptionService()
    }
    return CloudPushSubscriptionService.instance
  }

  public getCachedToken(): string {
    return this.cachedToken
  }

  private cloudMeteorEnabled(input: CloudPushSyncInput): boolean {
    return input.topicMeteor && input.localReminderUnavailable === true
  }

  private hasActiveCloudTopics(input: CloudPushSyncInput): boolean {
    return input.notificationEnabled && (input.topicRocket || input.topicTransient || this.cloudMeteorEnabled(input))
  }

  private computeDigest(input: CloudPushSyncInput, token: string): string {
    const coarseLat = input.coarseLat !== undefined && Number.isFinite(input.coarseLat)
      ? Math.round(input.coarseLat)
      : 'none'
    const utcOffset = -new Date().getTimezoneOffset()
    return [
      token,
      input.notificationEnabled ? '1' : '0',
      input.topicRocket ? '1' : '0',
      input.topicTransient ? '1' : '0',
      this.cloudMeteorEnabled(input) ? '1' : '0',
      input.highlightOnly ? '1' : '0',
      input.timingMode,
      input.dndEnabled ? '1' : '0',
      input.dndSatelliteOnly ? '1' : '0',
      String(input.dndStartMinutes),
      String(input.dndEndMinutes),
      String(utcOffset),
      String(coarseLat),
      input.language
    ].join('|')
  }

  public sync(input: CloudPushSyncInput): Promise<CloudPushSyncResult> {
    if (this.inFlight !== null) {
      this.pendingInput = input
      return this.inFlight
    }
    this.inFlight = this.runSyncLoop(input).finally(() => {
      this.inFlight = null
    })
    return this.inFlight
  }

  private async runSyncLoop(initial: CloudPushSyncInput): Promise<CloudPushSyncResult> {
    let current: CloudPushSyncInput | null = initial
    let lastResult: CloudPushSyncResult = { ok: true, subscribed: false, skipped: true, statusText: '' }
    while (current !== null) {
      const next = current
      this.pendingInput = null
      lastResult = await this.performSync(next)
      current = this.pendingInput
    }
    return lastResult
  }

  private async performSync(input: CloudPushSyncInput): Promise<CloudPushSyncResult> {
    const isZh = !input.language.toLowerCase().startsWith('en')
    if (OFFLINE_APPGALLERY_BUILD) {
      return { ok: true, subscribed: false, skipped: true, statusText: '' }
    }
    if (!hasCurrentPrivacyConsent()) {
      return { ok: true, subscribed: false, skipped: true, statusText: '' }
    }

    const wantCloud = this.hasActiveCloudTopics(input)
    if (!wantCloud && !this.hasSyncedActive && this.cachedToken.length === 0) {
      return { ok: true, subscribed: false, skipped: true, statusText: '' }
    }

    let token = this.cachedToken
    if (token.length === 0) {
      const fetched = await PushTokenFetcher.getToken()
      if (!fetched.ok || !fetched.token || fetched.token.length < 16) {
        hilog.warn(0x0000, 'StellariumArkUI', '[cloud-push] getToken skipped: %{public}s', fetched.error ?? 'empty')
        return {
          ok: false,
          subscribed: false,
          statusText: wantCloud
            ? (isZh ? '云端推送通道初始化中，请稍后重试。' : 'Cloud push channel initializing, please retry.')
            : ''
        }
      }
      token = fetched.token
      this.cachedToken = token
    }

    const digest = this.computeDigest(input, token)
    if (digest === this.lastSyncedDigest) {
      return {
        ok: true,
        subscribed: wantCloud,
        skipped: true,
        token,
        statusText: wantCloud ? this.formatActiveStatus(input, isZh) : ''
      }
    }

    if (!wantCloud) {
      const removed = await this.postJson(PUSH_UNSUBSCRIBE_URL, JSON.stringify({ token }))
      if (removed.ok) {
        this.hasSyncedActive = false
        this.lastSyncedDigest = digest
        hilog.info(0x0000, 'StellariumArkUI', '[cloud-push] unsubscribed cleanly')
        return {
          ok: true,
          subscribed: false,
          token,
          statusText: isZh ? '云端推送已暂停。' : 'Cloud push paused.'
        }
      }
      return {
        ok: false,
        subscribed: false,
        token,
        statusText: ''
      }
    }

    const coarseLat = input.coarseLat !== undefined && Number.isFinite(input.coarseLat)
      ? Math.min(90, Math.max(-90, Math.round(input.coarseLat)))
      : null
    const body: CloudPushRequestBody = {
      token,
      topics: {
        rocket: input.topicRocket,
        transient: input.topicTransient,
        meteor: this.cloudMeteorEnabled(input),
        planet: false,
        moon: false
      },
      highlightOnly: input.highlightOnly,
      timingMode: input.timingMode,
      dndEnabled: input.dndEnabled,
      dndSatelliteOnly: input.dndSatelliteOnly,
      dndStartMinutes: input.dndStartMinutes,
      dndEndMinutes: input.dndEndMinutes,
      utcOffsetMinutes: -new Date().getTimezoneOffset(),
      coarseLat,
      language: isZh ? 'zh' : 'en'
    }

    const resp = await this.postJson(PUSH_SUBSCRIPTION_URL, JSON.stringify(body))
    if (!resp.ok) {
      hilog.warn(0x0000, 'StellariumArkUI', '[cloud-push] sync failed: %{public}s', resp.error ?? 'network')
      return {
        ok: false,
        subscribed: false,
        token,
        statusText: isZh ? '云端推送暂未连上服务器，本地提醒不受影响。' : 'Cloud push offline; local reminders remain active.'
      }
    }

    this.hasSyncedActive = true
    this.lastSyncedDigest = digest
    hilog.info(0x0000, 'StellariumArkUI', '[cloud-push] synced active topics')
    return {
      ok: true,
      subscribed: true,
      token,
      statusText: this.formatActiveStatus(input, isZh)
    }
  }

  public async unsubscribeIfRegistered(): Promise<void> {
    if (OFFLINE_APPGALLERY_BUILD || this.cachedToken.length < 16) return
    const token = this.cachedToken
    this.lastSyncedDigest = ''
    this.hasSyncedActive = false
    await this.postJson(PUSH_UNSUBSCRIBE_URL, JSON.stringify({ token }))
  }

  private formatActiveStatus(input: CloudPushSyncInput, isZh: boolean): string {
    const names: string[] = []
    if (input.topicRocket) names.push(isZh ? '火箭发射' : 'Launches')
    if (input.topicTransient) names.push(isZh ? '彗星/极光突发' : 'Comets & Aurora')
    if (this.cloudMeteorEnabled(input)) names.push(isZh ? '流星雨极大(云端兜底)' : 'Meteors (cloud fallback)')
    if (names.length === 0) return ''
    return isZh
      ? `华为云端推送已同步：${names.join('、')}`
      : `Huawei Push synced: ${names.join(', ')}`
  }

  private async postJson(url: string, jsonBody: string): Promise<CloudPushServerResponse> {
    const client = http.createHttp()
    try {
      const response = await client.request(url, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        extraData: jsonBody,
        connectTimeout: REQUEST_TIMEOUT_MS,
        readTimeout: REQUEST_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      })
      if (response.responseCode < 200 || response.responseCode >= 300) {
        return { ok: false, error: `http_${response.responseCode}` }
      }
      const text = typeof response.result === 'string' ? response.result : ''
      if (text.length === 0) return { ok: true }
      try {
        const parsed = JSON.parse(text) as CloudPushServerResponse
        return parsed.ok === false ? parsed : { ok: true, subscribed: parsed.subscribed, activeTopics: parsed.activeTopics, upcomingCount: parsed.upcomingCount }
      } catch (_) {
        return { ok: true }
      }
    } catch (err) {
      return { ok: false, error: String(err) }
    } finally {
      client.destroy()
    }
  }
}
