import { Theme } from '@kit.ArkUI'
import { DEFAULT_SLOTS, ThemeSlots, slotsFromTheme } from '../../state/StellariumTheme'
import { panelFontSize } from './UiTypography'
import { UI_RADIUS_CONTROL } from './UiTokens'

// 弹窗模板：视觉基准为目镜器材编辑浮层（Commit 9f2129405fe）——
// 全屏 0.55 黑色遮罩 + 不透明卡片（日间 #101E2C / 夜间 #150505）+ 18vp 圆角 + 阴影。
//
// ArkUI 的 @Component struct 不支持继承，且宿主 @Builder 不能经 @BuilderParam 传入子组件
// （重构计划 §13.1 规则 9，真机会整页退出），@Styles / @Extend 又不支持跨文件导出。
// 因此模板由「样式令牌 + AttributeModifier + 无内容结构组件」组成：
// 卡片表面由 ModalCardModifier 统一设置，遮罩/标题栏由无内容组件提供，
// 弹窗自己的表单内容仍留在调用方 @Builder，天然规避规则 9。

export const MODAL_SCRIM_COLOR: string = 'rgba(0,0,0,0.55)'
export const MODAL_CARD_RADIUS: number = 18
export const MODAL_CARD_PADDING: number = 16
export const MODAL_CARD_SHADOW: ShadowOptions = { radius: 24, color: 'rgba(0,0,0,0.45)' }
export const MODAL_WIDTH_FORM: string = '90%'
export const MODAL_WIDTH_COMPACT: string = '86%'
export const MODAL_HEIGHT_FORM: string = '76%'
export const MODAL_MAX_WIDTH: number = 560
export const MODAL_BUTTON_HEIGHT: number = 38

export function modalCardSurface(isNight: boolean): ResourceColor {
  return isNight ? '#150505' : '#101E2C'
}

// 标准操作按钮配色：primary=强调色，danger=错误色文字 + 常规底，其余为常规次按钮。
export function modalButtonBackground(c: ThemeSlots, kind: string): ResourceColor {
  return kind === 'primary' ? c.accent : c.softStrong
}

export function modalButtonTextColor(c: ThemeSlots, kind: string): ResourceColor {
  if (kind === 'primary') return c.onAccent
  if (kind === 'danger') return c.errorText
  return c.text
}

export class ModalCardModifier implements AttributeModifier<ColumnAttribute> {
  isNight: boolean = false
  cardWidth: string = MODAL_WIDTH_FORM
  padding: number = MODAL_CARD_PADDING
  maxWidth: number = 0
  cardHeight: string = ''
  borderColor: ResourceColor = 'rgba(147,215,255,0.10)'

  constructor(isNight: boolean, cardWidth: string, padding: number, maxWidth: number, cardHeight: string,
    borderColor: ResourceColor) {
    this.isNight = isNight
    this.cardWidth = cardWidth
    this.padding = padding
    this.maxWidth = maxWidth
    this.cardHeight = cardHeight
    this.borderColor = borderColor
  }

  applyNormalAttribute(instance: ColumnAttribute): void {
    instance.width(this.cardWidth)
    instance.backgroundColor(modalCardSurface(this.isNight))
    instance.border({ width: 1, color: this.borderColor })
    instance.borderRadius(MODAL_CARD_RADIUS)
    instance.padding(this.padding)
    instance.shadow(MODAL_CARD_SHADOW)
    if (this.cardHeight.length > 0) {
      instance.height(this.cardHeight)
    }
    if (this.maxWidth > 0) {
      instance.constraintSize({ maxWidth: this.maxWidth })
    }
  }
}

// 半模态（bindSheet）内使用的卡片修饰：sheet 自身提供背景与圆角，
// 内容只需铺满可用区域并保留内边距，避免出现“卡片里再套卡片”。
// 手机上卡片不必铺满整屏：限制高度让按钮上移，剩余区域由 sheet 背景承接。
export class ModalSheetModifier implements AttributeModifier<ColumnAttribute> {
  padding: number = MODAL_CARD_PADDING
  contentHeight: string = ''
  bottomPadding: number = -1

  constructor(padding: number, contentHeight: string = '', bottomPadding: number = -1) {
    this.padding = padding
    this.contentHeight = contentHeight
    this.bottomPadding = bottomPadding
  }

  applyNormalAttribute(instance: ColumnAttribute): void {
    instance.width('100%')
    instance.height(this.contentHeight.length > 0 ? this.contentHeight : '100%')
    if (this.bottomPadding >= 0) {
      instance.padding({ top: this.padding, left: this.padding, right: this.padding, bottom: this.bottomPadding })
    } else {
      instance.padding(this.padding)
    }
  }
}

// 记录/编辑表单：普通弹窗与半模态共用同一组件，由派生函数选择卡片修饰。
export function modalFormModifier(sheetMode: boolean, isNight: boolean,
  borderColor: ResourceColor, sheetContentHeight: string = '',
  sheetBottomPadding: number = -1): AttributeModifier<ColumnAttribute> {
  if (sheetMode) return new ModalSheetModifier(MODAL_CARD_PADDING, sheetContentHeight, sheetBottomPadding)
  return new ModalCardModifier(isNight, MODAL_WIDTH_FORM, MODAL_CARD_PADDING, MODAL_MAX_WIDTH,
    MODAL_HEIGHT_FORM, borderColor)
}

@Component
export struct ModalScrim {
  onDismiss: () => void = () => {}

  build() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(MODAL_SCRIM_COLOR)
      .onClick(() => { this.onDismiss() })
  }
}

@Component
export struct ModalDialogHeader {
  @StorageProp('stellariumReadableUi') readableUi: boolean = false
  @Prop title: string = ''
  @Prop subtitle: string = ''
  @Prop showClose: boolean = true
  @Prop busy: boolean = false
  // 观测记录/编辑等“面板级”表单：标题字号与面板标题一致（18/13）。
  @Prop panelStyle: boolean = false
  @State private c: ThemeSlots = DEFAULT_SLOTS
  onClose: () => void = () => {}

  onWillApplyTheme(theme: Theme): void {
    this.c = slotsFromTheme(theme)
  }

  build() {
    Row({ space: 8 }) {
      Column({ space: this.panelStyle ? 4 : 2 }) {
        Text(this.title)
          .fontSize(panelFontSize(this.panelStyle ? 18 : 15, this.readableUi))
          .fontColor(this.c.text)
          .fontWeight(FontWeight.Medium)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(panelFontSize(this.panelStyle ? 13 : 11, this.readableUi))
            .fontColor(this.c.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (this.showClose) {
        Text('✕')
          .fontSize(15)
          .fontColor(this.c.sub)
          .width(30)
          .height(30)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.c.softStrong)
          .borderRadius(UI_RADIUS_CONTROL)
          .onClick(() => { if (!this.busy) this.onClose() })
      }
    }
    .width('100%')
  }
}
