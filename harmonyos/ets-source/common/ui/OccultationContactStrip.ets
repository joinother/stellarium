// 统一接触时刻模板：日月食、行星凌日、掩星与卫星凌掩的详情页/地图详情共用。
// 纯展示组件：只读取传入的接触集合，通过回调通知选中阶段；不读写 store/桥。
import { LengthMetrics, Theme } from '@kit.ArkUI'
import { ThemeSlots, DEFAULT_SLOTS, slotsFromTheme } from '../../state/StellariumTheme'
import { UI_RADIUS_CONTROL } from './UiTokens'
import {
  OccultationContact,
  occultationContactLabel,
  occultationContactsSorted,
  occultationContactUnavailableText
} from '../derive/occultationContacts'
import { occultationFormatClock } from '../derive/occultationFormat'

function pad2(v: number): string {
  return v < 10 ? '0' + v.toString() : v.toString()
}

function localDayKey(jd: number): string {
  const ms = Math.round((jd - 2440587.5) * 86400000)
  const d = new Date(ms)
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate())
}

function shortDate(jd: number): string {
  const ms = Math.round((jd - 2440587.5) * 86400000)
  const d = new Date(ms)
  return pad2(d.getMonth() + 1) + '-' + pad2(d.getDate())
}

@Component
export struct OccultationContactStrip {
  @Prop contacts: Array<OccultationContact> = []
  @Prop eventKind: string = ''
  @Prop eventSubtype: string = ''
  @Prop language: string = 'zh'
  @Prop scopeLabel: string = ''
  @Prop selectedRole: string = ''
  @Prop selectable: boolean = false
  @Prop referenceJd: number = 0
  @Prop dense: boolean = false
  @Prop hideWhenEmpty: boolean = false
  onSelect?: (role: string) => void

  @State private c: ThemeSlots = DEFAULT_SLOTS

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  private isZh(): boolean {
    return this.language.toLowerCase().startsWith('zh')
  }

  private t(zh: string, en: string): string {
    return this.isZh() ? zh : en
  }

  private visibleContacts(): Array<OccultationContact> {
    const sorted = occultationContactsSorted(this.contacts)
    const out: Array<OccultationContact> = []
    for (let i = 0; i < sorted.length; i++) {
      if (Number.isFinite(sorted[i].jd) && sorted[i].jd > 0) out.push(sorted[i])
    }
    return out
  }

  private labelFor(contact: OccultationContact): string {
    const label = occultationContactLabel(contact.role, this.eventKind, this.eventSubtype, this.language)
    if (contact.visible === false) return label + this.t(' · 不可见', ' · not visible')
    return label
  }

  private timeFor(contact: OccultationContact, items: Array<OccultationContact>): string {
    const clock = occultationFormatClock(contact.jd)
    const refJd = this.referenceJd > 0 ? this.referenceJd : (items.length > 0 ? items[0].jd : contact.jd)
    if (localDayKey(contact.jd) !== localDayKey(refJd)) return shortDate(contact.jd) + ' ' + clock
    return clock
  }

  private isSelected(contact: OccultationContact): boolean {
    if (this.selectedRole.length > 0) return contact.role === this.selectedRole
    return false
  }

  private handleSelect(contact: OccultationContact): void {
    if (!this.selectable) return
    if (this.onSelect !== undefined) this.onSelect(contact.role)
  }

  build() {
    Column({ space: this.dense ? 3 : 5 }) {
      if (!this.hideWhenEmpty || this.visibleContacts().length > 0) {
        if (this.scopeLabel.length > 0) {
          Text(this.scopeLabel)
            .fontSize(this.dense ? 10 : 10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.c.sub)
            .width('100%')
        }
        if (this.visibleContacts().length === 0) {
          Text(occultationContactUnavailableText(this.eventKind, this.language))
            .fontSize(this.dense ? 10.5 : 11)
            .fontColor(this.c.sub)
            .width('100%')
        } else {
          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(5), cross: LengthMetrics.vp(5) } }) {
            ForEach(this.visibleContacts(), (contact: OccultationContact) => {
              Column({ space: 1 }) {
                Text(this.labelFor(contact))
                  .fontSize(this.dense ? 9.5 : 10)
                  .fontColor(this.isSelected(contact) ? '#FFE082' : this.c.sub)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.timeFor(contact, this.visibleContacts()))
                  .fontSize(this.dense ? 10.5 : 11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.isSelected(contact) ? '#FFF3C4' : this.c.text)
                  .maxLines(1)
              }
                .padding({
                  left: this.dense ? 6 : 8,
                  right: this.dense ? 6 : 8,
                  top: this.dense ? 4 : 5,
                  bottom: this.dense ? 4 : 5
                })
                .backgroundColor(this.isSelected(contact) ? 'rgba(255, 213, 79, 0.18)' : this.c.soft)
                .border({
                  width: this.isSelected(contact) ? 1.1 : 0.6,
                  color: this.isSelected(contact) ? '#FFD54F' : this.c.border
                })
                .borderRadius(UI_RADIUS_CONTROL)
                .alignItems(HorizontalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT })
                .onClick(() => { this.handleSelect(contact) })
            }, (contact: OccultationContact) =>
              `${contact.role}:${contact.jd}:${contact.visible === false ? 0 : 1}:${this.selectedRole}:${this.language}`)
          }
            .width('100%')
        }
      }
    }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
  }
}
