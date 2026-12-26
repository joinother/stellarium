# Dock 接入系统沉浸材质调研

> 日期：2026-12-24 / 更新：2026-12-26  
> 当前选择：手机紧凑布局使用 ArkUI 标准 `Tabs` 悬浮底部页签 + `uiMaterial.ImmersiveMaterial`（`lightEffect.color` 按昼夜取色，日间白色、夜间深红 `#B3261E`；材质关闭时用 85% 不透明度深色兜底胶囊）承接系统沉浸材质和触摸反馈；主设置提供「夜间模式开启沉浸光感」开关（默认关闭）。前景明暗由应用侧低频采样星图帧缓冲、ArkUI 侧平滑迟滞决定，不再依赖系统自动反色。展开/悬停布局继续保留现有自绘 Dock。

## 1. 范围

应用不能把入口放进系统手势导航条。底部导航能使用系统沉浸光感的正式组件是 UI Design Kit 的 `HdsTabs`；普通 ArkUI 组件也有 API 26 的 `systemMaterial`，但官方推荐用 HDS 组件承接导航栏材质，以获得随系统策略适配的材质和交互。

目标是验证两条路线在当前星图叠加窗口中的实际表现，不改变应用入口语义和面板逻辑。

## 2. 普通组件 `systemMaterial` 的验证

API 26 的 `ImmersiveMaterial` 支持材质厚度、赋色、自动反色、按压形变和光感交互。理论上可以在现有自绘 Dock 外面直接加材质，但当前结构下没有生效：

- 真机 API 26，`isImmersiveMaterialSupported()` 为 `true`，材质等级为高算力，`MaterialState` 为 `ENABLE`；
- 外层容器保留透明背景、移除 `backgroundEffect`/边框/阴影，直接设置 `systemMaterial` 或通过 API 版本判断的 `AttributeModifier` 设置，Dock 背景均完全不可见，没有材质或赋色表面；
- 保留不透明红色背景对照时红色正常显示，系统材质没有覆盖它。

结论只限当前窗口结构：Qt/GL `XComponent` 星图和 ArkUI 覆盖层在同一个页面中，通用组件材质没有呈现。不能据此断言所有应用都不支持，但这条路线不能直接用于当前 Dock。

## 3. `HdsTabs` 与旧分支问题

`HdsTabs` 从 6.1.0(23) 起支持悬浮底部页签和系统材质。它由系统组件自身绘制胶囊、选中态和按压反馈，是当前可用的系统导航路线。

`feat/nav-dock-dev` 的尝试暴露了以下问题：

| 现象 | 原因 |
| --- | --- |
| 材质是静态的，没有系统按压和光感 | 页签组件设了 `hitTestBehavior(None)`，触摸全由宿主命中层模拟，组件收不到按压 |
| 暗色背景出现蒙层白带 | 把默认渐变蒙层删掉时设置 `maskHeight: 0`，接口要求蒙层高度不能为 0 |
| 夜间和日间颜色都不受控 | 系统材质按硬件和周围内容着色；不能用 `materialColor` 指定品牌底色，`lightColor` 只控制高光 |
| 平板宽度与面板/读数行错位 | 默认四项以上栏宽上限 328vp，需要 `barWidth` 和 `onBarStyleChange` 回填实际宽度 |
| 夜间偏色或发亮 | 只设置 `IMMERSIVE` 而没有使用推荐的 `ADAPTIVE`，应用夜间红黑也不是系统深色模式 |

## 4. 前景明暗方案与选中背板

### 4.1 系统自动反色未采用的结论

系统沉浸光感的自动反色在 API 上叫 `colorInvert`。本窗口结构下未能让该能力在 `HdsTabs` 上产生可见效果：

- `HdsTabs.systemMaterialEffect` 只暴露 `materialType` 与 `materialLevel`；`MaterialLevel` 是设备算力档位（EXQUISITE/GENTLE/SMOOTH/ADAPTIVE），不是材质厚度，也没有 `colorInvert` 参数。
- 普通 ArkUI `Tabs`/`Column` 上直接设置 `uiMaterial.ImmersiveMaterial({ style: ULTRA_THIN, colorInvert: true })` 在当前 Qt/GL `XComponent` + ArkUI 覆盖层窗口中没有呈现材质表面；在宿主根节点叠加全屏 ArkUI 探针层、切换 `barOverlap` 默认模糊样式等尝试同样无效。系统自动反色需要材质实际生效且前景使用特殊 `sys.color.*` 语义资源。
- 真机相册截图（系统沉浸光感「均衡」设置）证明系统自动反色本身在该设备上可用：深色缩略图区域底部栏为深色底白图标，浅色页面为浅色底深图标。因此问题限定在当前应用窗口/组件组合，不是设备设置问题。
- 用户最终决定放弃系统自动反色，改用应用内自行探测 Dock 背后明暗，再配合 `HdsTabs` 切换前景配色。

### 4.2 应用侧背景明暗探测

- **原生低频采样：** 渲染线程在 `submitOhosFramebuffer` 中、zero-copy 提前返回之前，约每 300ms 从星图主帧缓冲 `mainFBO` 按 ArkUI 下发的归一化 Dock 矩形读取若干像素行（Dock 垂直中心附近 2–8 行，宽度覆盖 Dock 区域），计算 `0.299R + 0.587G + 0.114B` 的 0–100 感知亮度；排序后去掉最亮 10% 再求均值，避免单颗亮星或月面把整条 Dock 误判为浅色背景。读取前后保存/恢复 `GL_READ_FRAMEBUFFER_BINDING` 与 `GL_PACK_ALIGNMENT`，结果写入 `libentry.so` 原子量，不改变既有零拷贝/CPU 读回路径。
- **ArkTS 控制器：** `DockContrastController` 每 250ms 经 `DockBackdropPort` 读取原生亮度，并用 hooks 获取当前 Dock 布局换算归一化采样矩形；自动模式下以系数 0.35 短时平滑，围绕阈值（默认 55，调试可调 30–80）±7 迟滞，连续两次越过阈值才切换背景色调，无有效样本时保留上次状态。强制调试模式跳过采样与平滑直接给出目标色调。配色切换时控制器发布 `dockToneFrom` / `dockToneTo` / `dockToneProgress`，在约 320ms 内按 smoothstep 曲线插值；切换中途目标反转时从当前视觉进度折返，避免跳色。
- **纯决策：** `common/derive/dockContrast.ets` 提供 `resolveDockBackdropTone`、`smoothDockLuminance`、`stepDockTone`、`resolveDockDisplayTone`、`resolveDockTabColors`、`easeDockToneBlend`、`blendDockColor`、`blendDockTabColors` 等纯函数，不读组件、不访问存储。
- **前景配色：** 日间深色背景选中用主题蓝 `dockActive`（`#70C8FF`）、未选中白色；日间浅色背景（深色图标模式）：未选中用标题栏按钮（关闭/编辑/地点/暗空/B3）实屏灰蓝色系 `dockIdleOnLight`（`#3A4657`，实测约 rgb(40,49,64)），选中用真机调色定稿的深蓝色 `dockActiveOnLight`（`#245BAE`）；夜间固定红黑阶（选中 `dockActive` 亮红、未选中 `idleIcon` `#8A3020`），不随浅色背景变化；关闭面板时选中色回落到未选中色，由面板状态而非页签索引决定选中。
- **主设置开关：** 「设置 › 主设置」保留「夜间模式开启沉浸光感」开关（`@StorageLink('dockNightImmersiveEnabled')`，默认关闭），即夜间默认关闭 Dock 系统沉浸材质并使用 85% 不透明度深色兜底胶囊；DevTools 中的 Dock 调试开关及调试期临时的配色选色器均已剥离，不随正式代码提交。
- **切换/关闭后再打开页签闪选修复：** 本地 SDK `tabs.d.ts` 说明标准 `Tabs` 在“Tabs 重建、系统资源切换或组件属性变化时，会跳转到 `index` 对应的页面”。面板关闭/打开会改变 `panelVisible` 与 `BottomTabBarStyle` 颜色，加上宿主逐帧重建传入新 `actions` 数组，都会触发该行为；而关闭面板后 `activePanel` 仍保留旧面板（如 `'search'`），子组件用 `pendingTabIndex + @Watch(activePanel)` 回退计算索引存在同帧时序窗口，且关闭后原生 Tabs 内部选中态可能回到默认 0（「搜索」），再打开时会从搜索动画到目标页签，表现为「搜索」先高亮一瞬（HdsTabs 内部逻辑不同，无此现象）。最终修复分两层：① 宿主新增 `dockSelectedPanel` 与 `dockSelectedTabIndex`（`setDockSelectedPanel()` 在 `activateDockAction` 点击当帧、`setPanel` 可见路由、`onActivePanelChangedForDetail` 旁路写入），通过 `dockDisplayPanel()` / `selectedDockTabIndex` 传给壳层；② `SystemBottomNav` 删除所有乐观索引与 `@Watch`，选中色**不再依赖 Tabs 原生选中态**：`tabBarStyle(item, index)` 按宿主同步的 `selectedTabIndex` 把当前选中页签的 `selectedColor` 与 `unselectedColor` 都设为选中色，其余页签两者都设为未选中色。原生 Tabs 内部即使重建/跳转/动画，每个页签两种状态同色，旧页签不会再闪选中色。

### 4.3 选中背板

药丸形选中背板在系统里的名称是**背板模式**（`SelectedMode.BOARD`），通过 `SubTabBarStyle.selectedMode(...).board({ ... })` 由系统绘制。它只属于 ArkUI 的子页签样式；HdsTabs 只支持 `BottomTabBarStyle` 和 CustomBuilder，没有背板 API。自定义页签内容会失去 HDS 原生页签内容，因此本实现不添加背板，也不自绘。

## 5. 本轮 HdsTabs 真机验证

在 API 26 手机 `192.168.1.5:36717` 上把手机紧凑布局的 Dock 换成 `HdsTabs`，保留空 `TabContent`，并使用 `barPosition(End)`、`vertical(false)`、`barOverlap(true)`、`scrollable(false)` 以及：

```ts
systemMaterialEffect: {
  materialType: hdsMaterial.MaterialType.ADAPTIVE,
  materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
}
```

实现中不设置 `hitTestBehavior(None)`，由 `onTabBarClick` 把点击交回宿主的 Dock 入口；宿主的 Dock 命中层在手机紧凑布局改为不拦截，展开和悬停仍保留原命中层。

验证结果：

- 点击搜索、图层、更多等页签可以直接打开对应面板，再次点击已选页签可以关闭；系统页签组件实际收到了触摸，不再是纯视觉叠层。
- 脱离 Dock 区域横向拖拽星空后，方位角从约 `1.84°` 变为 `10.21°`，宿主命中层放开后星空手势仍正常。
- 黑色星空背景下系统材质呈半透明灰蓝，日间明亮地景下会按系统互补色染成黄绿/橄榄色。`HdsTabs` 没有整块材质赋色参数，不能把日间强制成现有深蓝；在上方叠加蓝色透明层只能让颜色变暗并遮住流光，在夜间还会把红色压坏。
- 应用夜间模式下，全屏红色约束会让页签变成暗红，选中图标和标签仍可读；没有出现旧分支的白带和亮色。
- 手机栏宽与现有 Dock 接近；平板仍需要按 `onBarStyleChange` 回填宽度后再验收。

### 5.1 向下弹性拖动生硬边界修复

紧凑 `HdsTabs` 原本放在高 66vp 的 Dock `Row` 中，`barFloatingStyle.barBottomMargin` 默认为 0，悬浮栏贴组件底边，向下弹性拖动时会被组件/容器底边裁切出硬边界。

修复方式：紧凑 HdsTabs 模式下，把 Dock `Row` 与 `HdsTabs` 向下延伸到窗口/天空区域底部（高度 `skyHeight - dockTop`，即原 66vp 加上 `dockBottomClearance`），顶部位置 `y = dockTop` 保持不变；`SystemBottomNav` 把 `barFloatingStyle.barBottomMargin` 设为新增的底部余量，静止时悬浮栏位置与原来完全一致。`BottomDock` 回退路径与展开/悬停布局仍保持 66vp/原布局。

### 5.2 回归官方最小材质配置（2026-12-26）

真机对比系统「沉浸光感」档位（新机设置页实际为「强 / 均衡 / 弱」）发现：给 `barFloatingStyle` 叠加 `barOpacity: 1`、自定义 `lightColor`、`gradientMask`，或在 HdsTabs 上设置 `barBackgroundColor` / `barBackgroundStyle`，会在系统材质内部额外叠出一层填充/背板，使强档和弱档都呈现白色不透明磨砂。

重新核对本地文档确认：

- 官方 HdsTabs 沉浸材质示例（`ui-design-hds-component-material`、`faqs-arkui-1095` 场景三、`bpta-spatiality-immersive`）只配置 `barBottomMargin` 与 `systemMaterialEffect`（`materialType: ADAPTIVE`，`materialLevel` 默认 `ADAPTIVE`；不支持 `IMMERSIVE` 时降级 `SMOOTH`），未设置 `barOpacity`、`lightColor`、`gradientMask`、`barBackgroundColor`、`barBackgroundStyle`。
- `ui-design-hds-tabs-fuzzy-style` 明确：`barOverlap(true)` 会把 `barBackgroundBlurStyle` 默认设为 `BlurStyle.COMPONENT_THICK`；设置 `barBackgroundColor` 后 HdsTabs 默认模糊仍会保留 80vp 模糊半径，形成内部磨砂背板；自定义模糊/透明背景需要显式 `barBackgroundBlurStyle(BlurStyle.NONE)`。
- HdsTabs API 文档：`barOpacity` 的 1 表示不透明；`gradientMask` 默认是浅色 `#CCF1F3F5` / 深色 `#99000000`、高度为页签栏高度加 16vp 的背板蒙层（不设置时会在 Dock 下方呈现半块黑色/浅色透明区域，需用透明 maskColor 关闭）；`lightColor` 是额外光效颜色。

最终配置：`barFloatingStyle` 只保留 `barBottomMargin`、透明 `gradientMask: { maskColor: '#00000000' }`（仅去掉默认背板蒙层的像素颜色，保留默认非零 maskHeight；否则 Dock 下方会出现半块黑色/浅色透明蒙层）、透明 `lightColor: '#00000000'`（关闭按压白色高光，避免系统浅色模式点按时短暂闪出浅色/白色光效）与 `systemMaterialEffect`；HdsTabs 显式设置 `.barBackgroundBlurStyle(BlurStyle.NONE)` 去掉 `barOverlap(true)` 的默认 `COMPONENT_THICK` 模糊；移除 `barOpacity`、`barBackgroundColor`、`barBackgroundStyle` 及对应调试滑块（光感强度/栏不透明度）。`aboutToAppear` 通过 `hdsMaterial.getSystemMaterialTypes()` 探测 `IMMERSIVE` 支持，不支持时材质等级回退 `SMOOTH`。

系统深浅色固定：仅调用 `ApplicationContext.setColorMode(COLOR_MODE_DARK)` 会被页面根节点的 `WithTheme` 默认 `ThemeColorMode.SYSTEM` 覆盖；因此根节点改为 `WithTheme({ theme: stellariumTheme(...), colorMode: ThemeColorMode.DARK })` 并保留应用级深色设置。该设置使应用内组件保持深色风格，但后续验证确认系统沉浸材质本身按系统深浅色自适应，应用颜色模式不能改变它（见 §5.3）。夜间模式默认开启「夜间模式开启沉浸光感」关闭状态（`dockNightImmersiveEnabled=false`，即夜间关闭系统材质）：HdsTabs 系统材质无法染成严格红光，点触还会发出蓝白/明亮白光，因此夜间使用应用红黑配色并关闭系统材质；主设置可切换为夜间开启沉浸光感。

> 注：本小节末段此前记录的「`lightColor: '#00000000'` 解决点按闪白」仅在长时间按压测试中得出，后续对照用户录屏与真实点击复现证实不成立（`lightColor` 只控制按压高光，整条胶囊发白是材质自带光效），已由 §5.3 替代。

真机验证（`192.168.3.95:36717`，日间明亮天空/草地与暗夜星空）：系统「强 / 均衡 / 弱」下 Dock 均为通透系统材质，无白色不透明磨砂或内部背板；应用关闭沉浸材质时回到无色/深色半透明回落而非白色磨砂；深色星空下为深色通透玻璃并保持白色前景，明亮背景保持橄榄/背景着色材质。文档中提示的亮色 `EXQUISITE` 白层在当前配置下未复现。

### 5.3 系统浅色模式点按白色底色：改用标准 Tabs + ImmersiveMaterial（2026-12-26）

真机录屏 `docs/SVID_20261226_121847_1.mp4`（系统浅色模式）逐帧分析及真机复现确认：

- 系统浅色模式下点击 Dock 页签时，整条胶囊在按压/面板切换动画期间从深色玻璃（约 `rgb(91,95,45)`）瞬时被提亮约 40%（约 `rgb(159,162,129)`），可持续约 0.3–1s，白色前景几乎不可读；系统深色模式无此现象。
- 把 `barFloatingStyle.lightColor` 临时改为 `#FF00FF00` 后，按压高光变成绿色（用户真机确认），但整条胶囊基底仍发白；设为 `#00000000` 也不能消除。`lightColor` 只控制页签按压高光，整条发白来自 HdsTabs `systemMaterialEffect` 系统材质的按压光效（材质等级 GENTLE 仅减弱约一半；`materialType` 为 ADAPTIVE/IMMERSIVE 均存在；关闭材质后不再出现）。HdsTabs `SystemMaterialParams` 只暴露 `materialType` / `materialLevel`，无法关闭该光效。
- 应用颜色模式已锁定深色（`QAbility` 调用 `ApplicationContext.setColorMode(COLOR_MODE_DARK)`，根节点 `WithTheme({ ..., colorMode: ThemeColorMode.DARK })`）；但系统沉浸材质按系统深浅色模式自适应（`arkts-immersive-light-sense`「深浅色自适应」），不受应用颜色模式影响。

改用标准 ArkUI `Tabs`（API 26 `tabs.d.ts` 的 `barFloatingStyle` / `FloatingTabBarStyle`），其 `systemMaterial` 可直接传入可配置的 `uiMaterial.ImmersiveMaterial`：

```ts
.barFloatingStyle({
  barBottomMargin: this.bottomMargin,
  maskColor: '#00000000',
  systemMaterial: new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    applyShadow: true,
    interactive: true,
    lightEffect: { color: resolveDockPressGlowColor(this.c.isNight) }
  })
})
.barBackgroundColor(this.materialOn() ? Color.Transparent : resolveDockFallbackBarColor(this.c.isNight, DOCK_FALLBACK_OPACITY_DEFAULT))
.barBackgroundBlurStyle(BlurStyle.NONE)
```

- 最终材质参数固定：`style: THIN`、`applyShadow: true`、`interactive: true` 保留按压形变；`lightEffect.color` 经 `resolveDockPressGlowColor(night)` 取色（日间 `#FFFFFF`、夜间深红 `#B3261E`）；材质缓存键为 `night` / `day`，昼夜切换时重建 `ImmersiveMaterial`。`aboutToAppear` 通过 `uiMaterial.isImmersiveMaterialSupported()` 判断能力。
- 标准 `Tabs` 与 HdsTabs 的页签位置、尺寸与胶囊几何一致（真机控件树：搜索 `[182,2545][366,2713]`、图层 `[731,2545][915,2713]`）；静止材质观感一致（草地背景胶囊采样同为约 `rgb(90,95,45)` 深色玻璃）；`onTabBarClick` 打开/关闭面板正常。
- 材质关闭（夜间默认或设备不支持）时用 `resolveDockFallbackBarColor(this.c.isNight, DOCK_FALLBACK_OPACITY_DEFAULT)` 计算兜底胶囊底色，避免 HdsTabs 默认浅色栏底或透明无底：基色沿用主题 overlayPanel（夜间深红黑 `190604`、日间深蓝黑 `0F141E`），不透明度固定 `DOCK_FALLBACK_OPACITY_DEFAULT = 85%`。
- 真机验证（系统浅色模式，`192.168.3.95:36717`）：静止、点按页签、面板打开/关闭与 CLI 关面板动画逐帧采样胶囊均保持约 `rgb(90,95,45)`，无白色提亮；夜间默认关闭材质时 85% 深红黑胶囊与红色前景正常（较 95% 略透）；夜间开启沉浸材质时按压区域呈红色偏移而非白色。
- 调试面板与主设置：原 DevTools「Dock 沉浸光感调试」区域（`DockMaterialDebugSection`）及其余 Dock 调试开关、滑块、读数已删除；仅「设置 › 主设置」保留「夜间模式开启沉浸光感」开关（默认关闭）。调试期间曾临时使用 DevTools 配色调色器（RGB/HSL/明度滑块与 AppStorage 覆盖）确定深色图标模式终色 `#245BAE` / `#3A4657`，该调色功能已剥离并从正式代码移除，仅保留固化的主题默认色。`DEV_TOOLS_ENABLED` 仍为测试期临时开启，收尾恢复 `false`。

## 6. 当前结论

- 手机紧凑布局使用 ArkUI 标准 `Tabs` 悬浮页签 + `uiMaterial.ImmersiveMaterial`（`THIN`、`interactive: true`，按压光晕日间白/夜间深红 `#B3261E`）获得真实系统材质、按压形变和悬浮栏弹性。前景颜色不再依赖系统自动反色，而由应用侧低频采样星图帧缓冲、ArkUI 侧平滑迟滞决定深浅配色。
- 夜间固定红黑阶，日间按 Dock 背后采样亮度在“主题蓝 + 白”和“深蓝 + 深色”两套配色间切换；关闭面板时取消选中高亮。深色图标模式默认未选中 `#3A4657`、选中 `#245BAE`。
- Dock 页签选中态由宿主同步维护的 `dockSelectedPanel` / `dockSelectedTabIndex` 单一事实源决定；`SystemBottomNav` 按 `selectedTabIndex` 为每个页签把 `selectedColor/unselectedColor` 设为同色（选中页签两者都为选中色、其余两者都为未选中色），不依赖标准 Tabs 的内部选中状态，避免面板切换/关闭后再打开及 Tabs 重建、属性变化时旧页签（「搜索」）闪选。
- 「设置 › 主设置」保留「夜间模式开启沉浸光感」开关（默认关闭）：夜间默认关闭系统沉浸材质并改用 85% 不透明度深色兜底胶囊；开启后才在夜间使用系统沉浸材质（按压光晕为深红 `#B3261E`）。DevTools 中其余 Dock 调试开关已移除。

展开/悬停布局继续使用现有自绘 Dock。平板星图表面会阻止底层 Dock 接收触摸，必须先把系统页签放到命中层之上或改造宿主命中结构，并处理实际栏宽，才适合扩大范围。`feat/nav-dock-dev` 的通用皮肤抽象可以以后借鉴，不能原样并入。

## 7. 参考

- 本地指南：`开发指南/UI_Design_Kit_UI设计套件/沉浸光感/ui-design-hds-component-material`
- 本地指南：`最佳实践/沉浸光感/bpta-spatiality-immersive`
- 本地 API：`API参考/UI_Design_Kit_UI设计套件/ArkTS组件/HdsTabs_底部页签/ui-design-hdstabs`
- 本地 API：`API参考/UI_Design_Kit_UI设计套件/ArkTS_API/hdsMaterial_hds沉浸光感材质/ui-design-hdsmaterial`
- 本地 API：`API参考/ArkUI_方舟UI框架/ArkTS_API/UI界面/ohos_arkui_uiMaterial_系统材质_/arkts-apis-uimaterial`
- 本地指南：`开发指南/UI_Design_Kit_UI设计套件/底部页签/设置页签栏的悬浮样式/ui-design-hds-tabs-bar-floating`、`开发指南/UI_Design_Kit_UI设计套件/底部页签/设置页签栏的模糊样式/ui-design-hds-tabs-fuzzy-style`
- 本地 FAQ：`FAQ/UI框架/UI界面/HarmonyOS下HdsNavigation与HdsTabs实现滚动模糊及沉浸光感材质效果的解决方案/faqs-arkui-1095`
- 本地 FAQ：`开发指南/ArkUI_方舟UI框架/UI开发调试调优/UI开发常见问题/沉浸光感常见问题/arkts-immersive-light-sense-faq`
- 声明文件：`E:/code/Huawei/DevEco Studio/sdk/default/openharmony/ets/component/common.d.ts`、`.../ets/api/@ohos.arkui.uiMaterial.d.ts`
- 旧分支记录：`feat/nav-dock-dev` 的 `docs/harmonyos/research/DOCK-MATERIAL-TABBAR-FEASIBILITY.md`
