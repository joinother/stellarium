# 弹窗模板（Modal Dialog Template）设计与实施计划

- **状态：** 已实现（Phase 1–3 已完成，2026-12-06；Phase 4 文档与回归见 CHANGELOG）
- **参考样式：** Commit `9f2129405fe` 的目镜器材编辑浮层，当前实现见 `harmonyos/ets-source/panels/telescope/OcularEquipmentForm.ets`
- **首个迁移对象：** `harmonyos/ets-source/panels/panels/ObservingPanel.ets` 的备注 / 自定义目标弹窗
- **关联文档：** `docs/harmonyos/specs/OBSERVING-LIST-RECORD-SHARE.md`、`docs/harmonyos/specs/OCULARS-EQUIPMENT.md`

## 1. 背景与问题

观测列表的备注编辑器与坐标编辑器已统一为 `bindContentCover` 弹窗，但卡片背景使用主题槽 `c.bg`。该槽默认值是 `rgba(255,255,255,0.04)`（`state/StellariumTheme.ets:220`），在 `rgba(0,0,0,0.55)` 遮罩上几乎全透明，底层列表会透出来；同时卡片没有阴影、圆角写成 `'18px'`、内边距只有 6vp，视觉上与目镜器材编辑弹窗不一致。

目镜器材编辑浮层（参考样式）的规格：

| 元素 | 规格 |
| --- | --- |
| 全屏遮罩 | `rgba(0,0,0,0.55)`，点击遮罩关闭 |
| 卡片表面 | 日间 `#101E2C`、夜间 `#150505`（不透明） |
| 边框 | 1vp，颜色 `c.border` |
| 圆角 | 18vp |
| 阴影 | `radius: 24`，`rgba(0,0,0,0.45)` |
| 内边距 | 16vp |
| 标题区 | 标题 15vp Medium，副标题 11vp `c.sub`，右侧 30×30 `✕`（`c.softStrong` 底、`UI_RADIUS_CONTROL`） |
| 表单主体 | `Scroll` 占满剩余高度，滚动条 `Auto` / 宽度 3 |
| 底部操作 | 取消（`c.softStrong`）+ 保存（`c.accent`），高 38vp，`layoutWeight(1)`，间距 10vp |
| 尺寸 | 宽 90%，高 76% |

仓库内已有若干弹窗采用了相同或接近的视觉（`OcularsPanel.importSheet`、`SatellitesPanel` 卫星源编辑、`LayerPresetTab` 预设重命名、`ObservationAidBlock` 大气参数编辑），但样式常量在各文件重复，圆角/宽度/内边距已经出现分叉（例如预设重命名用 12vp 圆角、86% 宽）。需要一个统一模板，后续新弹窗直接复用。

## 2. ArkTS 约束与模板形态

### 2.1 不能使用组件继承或 `@BuilderParam` 包装

- ArkUI 的 `@Component struct` 不支持类继承，无法定义字面意义上的“弹窗基类”。
- `docs/harmonyos/research/ARKTS-PAGES-REFACTOR-PLAN.md` §13.1 规则 9：**宿主 `@Builder` 经 `@BuilderParam` 传入子组件会在真机渲染时整个应用退出**，构建与静态检查都不会报错。因此不能实现“模板组件 + 任意内容插槽”的包装器。
- `@Styles` / `@Extend` 是编译期能力，**不支持跨文件 export**（本地 FAQ `faqs-arkui-222`）。因此不能把卡片样式写成可导出的 `@Extend(Column)`。

### 2.2 采用“样式模板 + 少量无内容组件 + 组合约定”

模板由三部分组成，避免上述限制：

1. **样式令牌与属性修改器**（可跨文件复用）：`AttributeModifier<ColumnAttribute>` 是官方推荐的跨文件样式复用方式（本地文档 `ts-universal-attributes-attribute-modifier`，API 11+），可一次性设置宽、背景、边框、圆角、阴影、内边距。
2. **无内容的结构组件**：遮罩、标题栏、标准按钮。它们只接收数据与回调，不接收 builder。
3. **组合约定**：每个弹窗自己的 `@Builder` 仍负责“遮罩 + 卡片 Column + 内容 + 底部按钮”的骨架，但卡片样式、标题栏、按钮与遮罩全部来自模板。内容留在调用方，天然规避规则 9。

新弹窗的标准写法：

```ts
Stack({ alignContent: Alignment.Center }) {
  ModalScrim({ onDismiss: () => { this.closeDialog() } })
  Column({ space: 8 }) {
    ModalDialogHeader({
      title: I18n.t('...'), subtitle: this.subtitle, closeId: '...-close',
      onClose: () => { this.closeDialog() }
    })
    Scroll() {
      Column({ space: 8 }) { /* 该弹窗自己的表单内容 */ }.width('100%')
    }
    .layoutWeight(1).scrollBar(BarState.Auto).scrollBarWidth(3)
    Row({ space: 10 }) {
      Button(I18n.t('loc_cancel'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'secondary'))
        .backgroundColor(modalButtonBackground(this.c, 'secondary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .id('...-cancel')
        .onClick(() => { this.closeDialog() })
      Button(I18n.t('loc_confirm'))
        .fontSize(13).fontColor(modalButtonTextColor(this.c, 'primary'))
        .backgroundColor(modalButtonBackground(this.c, 'primary'))
        .borderRadius(UI_RADIUS_CONTROL).height(MODAL_BUTTON_HEIGHT).layoutWeight(1)
        .id('...-confirm')
        .onClick(() => { this.submit() })
    }.width('100%')
  }
  .attributeModifier(new ModalCardModifier(this.c, '90%', 16, 0, '76%'))
}
```

## 3. 模板模块设计

新增 `harmonyos/ets-source/common/ui/ModalDialog.ets`：

### 3.1 令牌

```ts
export const MODAL_SCRIM_COLOR: string = 'rgba(0,0,0,0.55)'
export const MODAL_CARD_RADIUS: number = 18
export const MODAL_CARD_PADDING: number = 16
export const MODAL_CARD_SHADOW: ShadowOptions = { radius: 24, color: 'rgba(0,0,0,0.45)' }
export const MODAL_WIDTH_FORM: string = '90%'
export const MODAL_WIDTH_COMPACT: string = '86%'
export const MODAL_HEIGHT_FORM: string = '76%'
export const MODAL_MAX_WIDTH: number = 560

export function modalCardSurface(isNight: boolean): ResourceColor {
  return isNight ? '#150505' : '#101E2C'
}
```

### 3.2 `ModalCardModifier`

```ts
export class ModalCardModifier implements AttributeModifier<ColumnAttribute> {
  // isNight / cardWidth / padding / maxWidth / height / borderColor
  applyNormalAttribute(instance: ColumnAttribute): void {
    instance.width(this.cardWidth)
    instance.backgroundColor(modalCardSurface(this.isNight))
    instance.border({ width: 1, color: this.borderColor })
    instance.borderRadius(MODAL_CARD_RADIUS)
    instance.padding(this.padding)
    instance.shadow(MODAL_CARD_SHADOW)
    if (this.height.length > 0) instance.height(this.height)
    if (this.maxWidth > 0) instance.constraintSize({ maxWidth: this.maxWidth })
  }
}
```

- `maxWidth = 0` 表示不限制；观测弹窗传入 560，目镜弹窗保持 0 以逐像素对齐参考样式。
- 若真机上 `AttributeModifier` 对某个属性不生效，回退方案是保留令牌函数、在调用方逐条写同样 6 个属性；模板 API 不变。

### 3.3 结构组件

- `ModalScrim`：全屏 `Column`，背景 `MODAL_SCRIM_COLOR`，`onClick` 调用 `onDismiss`。
- `ModalDialogHeader`：标题/副标题/`✕`，字号与间距对齐目镜表单；`@StorageProp('stellariumReadableUi')` 参与字号；可选 `closeId` 供 UI 契约断言（默认不设置 id，避免多个弹窗重复锚点）。
- 按钮不做成组件，而是导出 `modalButtonBackground(c, kind)` / `modalButtonTextColor(c, kind)` 与 `MODAL_BUTTON_HEIGHT`；调用方保留自己的 `Button(...).id('字面量')`，避免 UI 契约检查把锚点判定为删除。
- 遮罩/标题栏/按钮内部颜色通过 `onWillApplyTheme` 读取 `ThemeSlots`，与现有组件一致。

### 3.4 尺寸模式

| 模式 | 适用 | 卡片高度 | 主体 |
| --- | --- | --- | --- |
| `form` | 字段较多的表单（目镜器材、坐标） | 76% | `Scroll` + `layoutWeight(1)` |
| `compact` | 单个输入框/短表单（备注、重命名） | 内容自适应 | 直接 `Column` |
| `choice` | 纯文案 + 按钮（导入方式） | 内容自适应 | 直接 `Column` |

## 4. 实施阶段

### Phase 1 — 模板基础（已完成）

- 新增 `common/ui/ModalDialog.ets`（令牌、`ModalCardModifier`、`ModalScrim`、`ModalDialogHeader`、按钮配色助手）。
- 不迁移任何弹窗；先做一次 ArkTS-only 构建，确认 `AttributeModifier`、`ShadowOptions`、`@StorageProp` 与 ArkTS 严格模式无编译问题。
- **验收：** `BUILD SUCCESSFUL`；模板文件纳入 UI 契约检查（若新增静态 id 则更新基线）。

### Phase 2 — 观测弹窗迁移（已完成，修复透明度过高）

- `ObservingPanel.editorCover` 改用模板：
  - 卡片：不透明 `#101E2C` / `#150505`、18vp 圆角、阴影、16vp 内边距、宽 90% / 最大 560vp。
  - 标题区改为 `ModalDialogHeader`（标题 + 目标名副标题 + `✕`）。
  - 备注（compact）：`TextArea` 500 字上限；**操作行位于输入框上方**，软键盘弹出时仍可保存/清除/取消；保留 `obs-notes-input/-save/-clear/-cancel`。
  - 自定义目标（form）：操作行（改为搜索/验证并添加）固定在字段 `Scroll` 上方，`Scroll` 使用 `align(Alignment.Top)`；高度 76%；表单内「备注」为多行 `TextArea`（88vp、500 字）；保留 `obs-custom-form` 及全部 `obs-custom-*` 锚点。
  - 遮罩点击关闭与 `onDisappear` 复位逻辑不变。
- **验收：** 真机 `ohos-ui-dump.mjs` 读卡片背景为 `#FF101E2C`（日间）/ `#FF150505`（夜间）；备注保存/清除、坐标添加/取消、系统返回键均正常；软键盘弹出时操作行可见；底层列表不再透出。

### Phase 3 — 既有弹窗统一（已完成）

按“参考样式优先、风险从低到高”迁移：

1. `OcularsPanel.importSheet`（choice）。
2. `OcularEquipmentForm`（form；迁移后必须与迁移前截图逐像素对比，确保参考样式本身不漂移）。
3. `SatellitesPanel` 卫星源编辑（form/compact）。
4. `LayerPresetTab` 预设重命名（compact；圆角从 12vp 统一到 18vp）。
5. `ObservationAidBlock` 大气参数编辑（form）。

每个文件保留原有 `.id()`；`bindContentCover` 的 `onDisappear` 复位逻辑逐字保留。

**不迁移：** 日历页的图片放大/火箭地球/火箭模拟等全屏图像叠层（`CalendarEventVisuals`、`CalendarRocketDetailCard`、`RocketLaunchSimModal`、`AstronomyCalendarPanel` 的 `rocketSimModalBuilder`），它们不是表单弹窗，使用独立视觉。

**验收：** 每个弹窗真机打开一次，`ohos-ui-dump` 确认卡片不透明；原有交互与锚点不变；目镜表单迁移前后视觉一致。

### Phase 4 — 文档与回归

- 本文件标记为“已实现”，补充最终 API 与迁移清单。
- `docs/harmonyos/CHANGELOG.md` 记录样式修复与模板抽取。
- 若新增共享锚点，更新 `docs/harmonyos/json/ui-contract-baseline.json`。
- 运行 `node scripts/check-ohos-ui-contract.mjs`、`node scripts/check-ohos-i18n.mjs`、`node scripts/check-ohos-privacy-artifact.mjs`、`node --test scripts/test-ohos-observing-list.mjs`。
- 可选：新增 `scripts/check-ohos-modal-template.mjs` 静态检查——扫描所有 `bindContentCover` 宿主，要求遮罩/卡片使用模板令牌，禁止弹窗卡片再使用 `c.bg` 这类半透明表面；日历图像叠层列入白名单。

### 实现结果（2026-12-06）

- 实际导出：`MODAL_*` 令牌、`modalCardSurface`、`modalButtonBackground/TextColor`、`ModalCardModifier`、`ModalScrim`、`ModalDialogHeader`；按钮继续由调用方用 `Button + 配色助手 + .id()` 组合，未做成组件。
- 已迁移：观测备注/自定义目标、目镜导入选择、目镜器材编辑、卫星 TLE 来源编辑、图层预设重命名、大气参数编辑；日历图像/火箭叠层保持原样。
- 真机验证：卡片背景 `#FF101E2C`；备注在键盘打开时保存成功并即时回显；自定义目标备注为多行 `TextArea`，键盘打开时「验证并添加」可见。
- 已知限制：`ModalPage` 在软键盘弹出时裁剪卡片下半部且不重新居中。观测弹窗已把操作行移到输入区上方；其他表单的底部操作行在键盘打开时可能需先收起键盘。

## 5. 风险与回退

| 风险 | 影响 | 应对 |
| --- | --- | --- |
| `AttributeModifier` 某属性在真机不生效 | 卡片样式缺失 | 保留令牌函数，调用方逐条写属性；模板 API 不变 |
| 共享组件内 `@StorageProp` / `onWillApplyTheme` 更新时机 | 字号/颜色不刷新 | 与前例 `OcularEquipmentForm` 相同的模式；真机切换夜间模式验证 |
| 底部按钮被软键盘遮挡 | 保存/取消点不到 | form 模式用固定高度 + `Scroll`；compact 模式 `maxHeight` 约束；必要时把操作行放在输入框上方（备注弹窗的既有做法可作为回退） |
| 迁移引入锚点重复 | 契约检查失败 | 共享组件默认不设 id，由调用方传入唯一 id |
| 目镜表单视觉漂移 | 与参考样式不一致 | Phase 3 迁移前后截图对比；先完成 Phase 1/2 再动参考文件 |

## 6. 验证清单

- 构建：`scripts/build-ohos-hap-windows.ps1 -SkipEngine -SkipDeploy -SkipResources -Install`。
- 静态：`check-ohos-ui-contract.mjs`、`check-ohos-i18n.mjs`、`check-ohos-privacy-artifact.mjs`、`test-ohos-observing-list.mjs`。
- 真机：
  - 日间/夜间各打开一次备注弹窗，`ohos-ui-dump` 断言卡片背景 `#FF101E2C` / `#FF150505`。
  - 备注：输入→保存→行内显示；清除→状态为空、行内备注行消失。
  - 坐标：打开→添加→面板居中；取消/返回键关闭。
  - 目镜器材编辑：打开→修改→保存，视觉与迁移前截图一致。
  - 小屏/软键盘：底部按钮可见可点。

## 7. 非目标

- 不改变 `bindContentCover` 的弹出转场、系统返回键行为。
- 不引入新的联网、权限或存储。
- 不重构弹窗背后的业务表单逻辑，仅统一外观与结构骨架。
