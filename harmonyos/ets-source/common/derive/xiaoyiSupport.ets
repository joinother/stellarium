// 应用内小艺入口的纯判断：设备范围、配置检查与错误码映射。
//
// 不访问 SDK、网络或 UI；平台适配与组件只调用这里的纯函数，便于 Node 测试。
// 错误码来自 @hms.ai.AgentFramework.d.ets 的 AgentController.isAgentSupport 声明。

export type XiaoyiReasonCode =
  'available' | 'unsupported-device' | 'not-configured' | 'privacy-not-accepted' |
  'not-signed-in' | 'network' | 'internal' | 'parameter' | 'timeout' |
  'unavailable' | 'launch-failed'

export function xiaoyiAgentConfigured(agentId: string): boolean {
  return agentId.trim().length > 0
}

export function isXiaoyiDeviceSupported(deviceType: string): boolean {
  return deviceType === 'phone' || deviceType === 'tablet'
}

export function xiaoyiReasonFromError(code: number): XiaoyiReasonCode {
  if (code === 1022400010) return 'parameter'
  if (code === 1022400011) return 'privacy-not-accepted'
  if (code === 1022400012) return 'not-signed-in'
  if (code === 1022400013) return 'network'
  if (code === 1022400014) return 'internal'
  return 'unavailable'
}

export function xiaoyiFailureMessageKey(reason: XiaoyiReasonCode): string {
  if (reason === 'unsupported-device') return 'help_xiaoyi_error_device'
  if (reason === 'not-configured') return 'help_xiaoyi_error_config'
  if (reason === 'privacy-not-accepted') return 'help_xiaoyi_error_privacy'
  if (reason === 'not-signed-in') return 'help_xiaoyi_error_signin'
  if (reason === 'network') return 'help_xiaoyi_error_network'
  if (reason === 'internal') return 'help_xiaoyi_error_internal'
  if (reason === 'parameter') return 'help_xiaoyi_error_config'
  if (reason === 'timeout') return 'help_xiaoyi_error_timeout'
  if (reason === 'launch-failed') return 'help_xiaoyi_launch_failed'
  return 'help_xiaoyi_error_unavailable'
}
