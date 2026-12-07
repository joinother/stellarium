import { sensor } from '@kit.SensorServiceKit'
import hilog from '@ohos.hilog'
import { SensorPort, SensorProbeInfo } from '../SensorPort'

export class HostSensorPort implements SensorPort {
  // 控制器只给 label（不 import sensor 命名空间），适配器在此映射到 SensorId。
  private static sensorIdForLabel(label: string): sensor.SensorId {
    if (label === 'gyroscope') return sensor.SensorId.GYROSCOPE
    if (label === 'gravity') return sensor.SensorId.GRAVITY
    if (label === 'magnetic-field') return sensor.SensorId.MAGNETIC_FIELD
    if (label === 'orientation-fallback') return sensor.SensorId.ORIENTATION
    return sensor.SensorId.ROTATION_VECTOR
  }

  // 2in1 桌面设备（如 MateBook Pro）的 SensorService 会暴露 virtual_gyro / virtual_acc 占位传感器，
  // 并非真实物理陀螺仪；据此过滤虚拟/模拟传感器，避免在无硬件陀螺仪设备上误显示陀螺仪入口。
  static isVirtualSensor(info: SensorProbeInfo | undefined): boolean {
    if (info === undefined) return false
    const name = (info.sensorName || '').toLowerCase()
    return name.indexOf('virtual') >= 0 || name.indexOf('mock') >= 0
  }

  probeSensor(label: string): SensorProbeInfo | undefined {
    const sensorType = HostSensorPort.sensorIdForLabel(label)
    try {
      const info = sensor.getSingleSensorSync(sensorType)
      hilog.info(0x0000, 'StellariumArkUI', '[gyro-probe] sensor=%{public}s supported=true name=%{public}s vendor=%{public}s',
        label, info.sensorName, info.vendorName)
      return { sensorName: info.sensorName, vendorName: info.vendorName }
    } catch (error) {
      hilog.warn(0x0000, 'StellariumArkUI', '[gyro-probe] sensor=%{public}s supported=false error=%{public}s', label, JSON.stringify(error))
      return undefined
    }
  }

  subscribeRotationVector(callback: (data: sensor.RotationVectorResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.ROTATION_VECTOR, callback, { interval: intervalNs })
  }

  unsubscribeRotationVector(callback: (data: sensor.RotationVectorResponse) => void): void {
    sensor.off(sensor.SensorId.ROTATION_VECTOR, callback)
  }

  subscribeOrientation(callback: (data: sensor.OrientationResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.ORIENTATION, callback, { interval: intervalNs })
  }

  unsubscribeOrientation(callback: (data: sensor.OrientationResponse) => void): void {
    sensor.off(sensor.SensorId.ORIENTATION, callback)
  }

  subscribeGravity(callback: (data: sensor.GravityResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.GRAVITY, callback, { interval: intervalNs })
  }

  unsubscribeGravity(callback: (data: sensor.GravityResponse) => void): void {
    sensor.off(sensor.SensorId.GRAVITY, callback)
  }

  subscribeMagneticField(callback: (data: sensor.MagneticFieldResponse) => void, intervalNs: number): void {
    sensor.on(sensor.SensorId.MAGNETIC_FIELD, callback, { interval: intervalNs })
  }

  unsubscribeMagneticField(callback: (data: sensor.MagneticFieldResponse) => void): void {
    sensor.off(sensor.SensorId.MAGNETIC_FIELD, callback)
  }
}
