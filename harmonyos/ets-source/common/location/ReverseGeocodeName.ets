import { site } from '@kit.MapKit'

// Return only the smallest administrative division from a reverse-geocode
// address component: adminLevel5 → adminLevel4 → adminLevel3 → adminLevel2 →
// adminLevel1. Some regions leave adminLevel5 empty and expose the street/town
// as subLocality2/subLocality1 or a neighborhood, so try those next; locality
// and city are the last resort and must never be the primary name.
// Streets/house numbers/formatted addresses are intentionally not concatenated;
// the pick card and the GPS label stay short.
export function smallestAdminDivision(component: site.AddressComponent): string {
  const levels: Array<string | undefined> = [
    component.adminLevel5,
    component.adminLevel4,
    component.adminLevel3,
    component.adminLevel2,
    component.adminLevel1,
    component.subLocality2,
    component.subLocality1,
    component.neighborhoods !== undefined && component.neighborhoods.length > 0
      ? component.neighborhoods[0] : undefined
  ]
  for (const level of levels) {
    if (level !== undefined && level.length > 0) return level
  }
  return component.locality ?? component.city?.cityName ?? ''
}
