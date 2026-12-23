// Shared calendar card surfaces for synthetic (non-illustration) cards:
// satellite transits/occultations/result cards/search strip use the same deep-sky palette
// as the generated calendar_* artwork backdrops, instead of isolated blue/purple plates.

export function calendarSyntheticCardBackdrop(isNight: boolean): Array<[string, number]> {
  if (isNight) {
    return [
      ['#251411', 0.0],
      ['#140D0C', 0.62],
      ['#0B0808', 1.0]
    ]
  }
  return [
    ['#132235', 0.0],
    ['#101827', 0.58],
    ['#0B1320', 1.0]
  ]
}

export function calendarCardTitleScrim(isNight: boolean): Array<[string, number]> {
  if (isNight) {
    return [
      ['rgba(30,6,5,0.92)', 0.0],
      ['rgba(30,6,5,0.76)', 0.48],
      ['rgba(30,6,5,0.10)', 0.80],
      ['rgba(30,6,5,0.0)', 1.0]
    ]
  }
  return [
    ['rgba(12,20,34,0.92)', 0.0],
    ['rgba(12,20,34,0.76)', 0.48],
    ['rgba(12,20,34,0.10)', 0.80],
    ['rgba(12,20,34,0.0)', 1.0]
  ]
}

export function calendarCardBottomVignette(): Array<[string, number]> {
  return [
    ['rgba(8,12,22,0.0)', 0.0],
    ['rgba(8,12,22,0.48)', 0.55],
    ['rgba(8,12,22,0.90)', 1.0]
  ]
}
