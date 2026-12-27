import { getDockBackdropLuma, setDockBackdropSampleRect } from 'libentry.so'
import { DockBackdropPort } from '../DockBackdropPort'

export class HostDockBackdropPort implements DockBackdropPort {
  readLuma(): number {
    return getDockBackdropLuma()
  }

  setSampleRect(left: number, top: number, width: number, height: number): void {
    setDockBackdropSampleRect(left, top, width, height)
  }
}
