export type LifecycleListener = (foreground: boolean) => void
export type CardRouteListener = (routeJson: string) => void

let listener: LifecycleListener | undefined = undefined
let cardRouteListener: CardRouteListener | undefined = undefined
let pendingCardRoute: string = ''

export function setLifecycleListener(next: LifecycleListener | undefined): void {
  listener = next
}

export function notifyLifecycle(foreground: boolean): void {
  if (listener !== undefined) {
    listener(foreground)
  }
}

export function setCardRouteListener(next: CardRouteListener | undefined): void {
  cardRouteListener = next
  if (cardRouteListener !== undefined && pendingCardRoute.length > 0) {
    cardRouteListener(pendingCardRoute)
  }
}

export function publishPendingCardRoute(routeJson: string): void {
  pendingCardRoute = routeJson
  if (cardRouteListener !== undefined && routeJson.length > 0) {
    cardRouteListener(routeJson)
  }
}

export function peekPendingCardRoute(): string {
  return pendingCardRoute
}

export function clearPendingCardRoute(): void {
  pendingCardRoute = ''
}
