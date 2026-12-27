// 人造卫星类型图标资源：日间使用原始彩色 SVG，夜间切换为无蓝光的暖红/琥珀夜间配色 SVG。
export function satelliteIconAsset(archetype: string | undefined, night: boolean): Resource {
  if (night) {
    if (archetype === 'iss') return $r('app.media.sat_icon_iss_night')
    if (archetype === 'tiangong') return $r('app.media.sat_icon_tiangong_night')
    if (archetype === 'telescope') return $r('app.media.sat_icon_telescope_night')
    if (archetype === 'comms') return $r('app.media.sat_icon_comms_night')
    if (archetype === 'earth_obs') return $r('app.media.sat_icon_earth_obs_night')
    return $r('app.media.sat_icon_constellation_night')
  }
  if (archetype === 'iss') return $r('app.media.sat_icon_iss')
  if (archetype === 'tiangong') return $r('app.media.sat_icon_tiangong')
  if (archetype === 'telescope') return $r('app.media.sat_icon_telescope')
  if (archetype === 'comms') return $r('app.media.sat_icon_comms')
  if (archetype === 'earth_obs') return $r('app.media.sat_icon_earth_obs')
  return $r('app.media.sat_icon_constellation')
}
