import { image } from '@kit.ImageKit'

// 分享图底部「其他观测目标」行（已观测、hero 除外、时间升序、≤5 行）。
export interface ObservingShareRow {
  key: string
  displayName: string
  metaText: string
  timeText: string
  // 模拟记录在分享卡时间旁加一个小号「模拟」标记。
  simulated: boolean
}

// 观测记录分享卡模型：宿主 @State 持有，ObservingShareCard 以 @ObjectLink 消费。
// PixelMap 放在 @Observed 类里而不是 @Prop，避免深拷贝图像句柄（§8.6 第 9 条）。
@Observed
export class ObservingShareCardModel {
  titleText: string = ''
  heroDisplayName: string = ''
  heroDatetimeText: string = ''
  heroMetaText: string = ''
  summaryText: string = ''
  locationLine: string = ''
  rows: ObservingShareRow[] = []
  overflowText: string = ''
  qrPixelMap: image.PixelMap | undefined = undefined
  // 小二维码：应用市场下载入口（APPGALLERY_APP_URL）。生成失败或离线分发时保持 undefined。
  downloadQrPixelMap: image.PixelMap | undefined = undefined
  qrPartialText: string = ''
  qrFailed: boolean = false
  // 题图必须先解码为 PixelMap 再交给隐藏卡片：Image(沙箱路径) 在离屏快照中
  // 可能加载失败而静默落到 fallback（真机 1.0.12 已复现）。
  backgroundPixelMap: image.PixelMap | undefined = undefined
  // 初始不加载 fallback 资源（避免应用启动时在屏幕外同步解码 1280×720）；
  // 渲染分享图时由宿主置 true。
  useFallbackResource: boolean = false
  useGradient: boolean = false
}
