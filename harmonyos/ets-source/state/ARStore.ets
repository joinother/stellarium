// AR 实景观星与预研域状态 store：
// 持有实景相机融合状态、混合比例、镜头 FOV、焦段/对焦/曝光、昼夜抠像策略、硬件能力探测摘要与四模式参数。
// 消费方以 @ObjectLink 订阅；字段随用户操作与桥回包更新，宿主与组件的刷新语义不变。
@Observed
export class ARStore {
  arCameraActive: boolean = false
  arCameraStarting: boolean = false
  arSkyBlend: number = 0.55
  // Stellarium setFOV 对应屏幕短边视场角；开启相机后按 lensEquivalentFocalLength / focalLength 自动标定。
  arCameraFovDeg: number = 45
  arOpticalFovAutoDeg: number = 45
  arOpticalFovCalibrated: boolean = false
  arEquivalentFocalMm: number = 0
  arZoomRatio: number = 1.0
  arZoomPresets: number[] = [1.0]
  arFocusMode: string = 'infinity'         // 'infinity' | 'auto'
  arFocusStatusText: string = '无穷远锁焦'
  arExposureBias: number = 0
  arExposureMin: number = -2
  arExposureMax: number = 2
  arExposureSupported: boolean = false
  arSceneLighting: string = 'auto'         // 'auto' | 'night' | 'day'
  arHardwareSummary: string = ''
  arEngineSlamSupported: boolean = false
  arEngineDepthSupported: boolean = false
  arEngineMeshSupported: boolean = false
  arCameraSupported: boolean = true
  arPreviewMode: string = 'depth'          // 'depth' | 'overlay' | 'portal' | 'sky-only'
  arRevealProgress: number = 0.72
  arPreviewStatus: string = ''
}
