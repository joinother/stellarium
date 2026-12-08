import { CommandPort } from '../CommandPort'
import { StellariumBridgeResponse } from '../../common/types/StellariumTypes'

export class HostCommandPort implements CommandPort {
  private readonly requestFn: (name: string, payload: string) => StellariumBridgeResponse
  private readonly whenReadyFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number) => void
  private readonly interactiveFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void) => void
  private readonly longRunningFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean) => void
  private readonly fireFn: (name: string, payload: string) => void

  constructor(
    requestFn: (name: string, payload: string) => StellariumBridgeResponse,
    whenReadyFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number) => void,
    interactiveFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void) => void,
    longRunningFn: (name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean) => void,
    fireFn: (name: string, payload: string) => void
  ) {
    this.requestFn = requestFn
    this.whenReadyFn = whenReadyFn
    this.interactiveFn = interactiveFn
    this.longRunningFn = longRunningFn
    this.fireFn = fireFn
  }

  request(name: string, payload: string = ''): StellariumBridgeResponse {
    return this.requestFn(name, payload)
  }

  requestWhenReady(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, attempt?: number, intervalMs?: number, maxAttempts?: number): void {
    this.whenReadyFn(name, payload, onOk, onFailure, attempt, intervalMs, maxAttempts)
  }

  requestInteractive(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void): void {
    this.interactiveFn(name, payload, onOk, onFailure)
  }

  requestLongRunning(name: string, payload: string, onOk: (r: StellariumBridgeResponse) => void, onFailure?: (r: StellariumBridgeResponse) => void, onProgress?: (r: StellariumBridgeResponse) => void, maxAttempts?: number, isCancelled?: () => boolean): void {
    this.longRunningFn(name, payload, onOk, onFailure, onProgress, maxAttempts, isCancelled)
  }

  fire(name: string, payload: string = ''): void {
    this.fireFn(name, payload)
  }
}
