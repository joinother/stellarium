# 观测列表 · 观测记录与分享设计（OBSERVING-LIST-RECORD-SHARE）

- **状态：** 第 2.3.1 版（2026-12-06 代码走查）。S1–S4 已落地并完成真机验收（1080×2160、双二维码、模拟时间、卫星轨迹、二维码去内黑框）。§15 实现架构与 §16 走查发现/优化清单作为后续维护契约；§16.0 记录执行进度（22 项全部已修）。
- **日期：** 2026-10-24（首版）；2026-12-06 走查更新
- **代码基线：** 2026-12-06（分享卡 v2.3.1 已提交 `f56b9f7763`，导入解析 `d7cf8b9c5d`，A4 原生捕获异步化 `274ae85482`）
- **需求来源：** 用户 2026-10-09 口述——观测列表页签分离、已观测时间戳标记、导出本次观测记录（截图分享 + JSON）、分享图片模板（主目标贴图/用户上传图 + 记录列表 + 地点坐标 + 二维码）、复制列表、一键清空观测时间、新增自定义目标、赤道/时角坐标输入（不接受地平坐标）。
- **配套版型：** [observing-list-share-template.html](observing-list-share-template.html)（同目录，分享图片构图版型的 HTML 描述，本设计的可视化配套）。
- **关联文档：** `SEARCH-BROWSER-UX.md`（搜索面板加入列表入口）、`OBJECT-DETAIL-OBSERVE-MODE.md`（详情卡「加入观测列表」入口）、`DEEP-SKY-RESOURCE-INVENTORY.md`（主目标贴图资源）、`I18N-ARCHITECTURE.md`（文案键流程）、`CLI.md`（语义命令契约）。
- **合规：** 全部功能本地完成（二维码本地生成、分享图本地渲染），经系统分享面板（systemShare）外发，**不新增任何联网行为**，NETWORK-INVENTORY 不受影响。唯一例外是 §7.1 的 GPS 逆地理编码（系统位置服务代理，需登记）。

> **v2.1 校对摘要：** ① 数据模型补 `designation/catalogId/objectType/objectTypeI18n/magnitude/constellation/observedAtOffsetMinutes/observedTimeZone/hasManualCoords` 与 store 级 `heroKey`，修正 `decDegrees=-1` 哨兵；② `convertCoords` 修正 `getLocalSiderealTime()` 弧度单位；③ 桌面兼容块对齐 `ObsListDialog` 的 `version:"2.1"`/`creation date`/`last edit`/`sorting:""` 与字段映射；④ 分享图改用 `getUIContext().getComponentSnapshot().get` / `createFromBuilder`，预解码图片、释放 PixelMap，并新增 `ObservingSharePort`；⑤ 二维码改用 `scanType: scanCore.ScanType.QR_CODE`、`LEVEL_M`、304px、700 UTF-8 字节预算；⑥ 补 `ObjectPanel`/`ConfigFallbackPanel`/宿主消费者、行菜单、时间语义、导入/清理/隐私与验证项；⑦ HTML 对齐 T2 802、QR 320/304、padding、scrim、fallback token 与“本次记录”文案。

---

## 1. 需求与范围

### 1.1 需求映射

| # | 用户需求 | 设计落点 |
|---|---|---|
| R1 | 「已添加的天体位于推荐列表下方，标记略困难。用 tag 分开，默认观测列表，tag 切换到推荐」 | §4 双页签信息架构 |
| R2 | 「标记已观测/未观测，标记已观测时同步记录当前时间戳」 | §5 已观测标记 |
| R3 | 「导出本次观测记录并分享：生成截图分享，也可导出 json 记录文件」（「本次记录」由一键清空观测时间的工作流界定，见 §8.5） | §8.2 JSON / §8.6 分享图 |
| R4 | 分享图含「主要/重点观测天体」（贴图或用户上传图）、其他被观测天体、每个天体的记录时间、观测地点经纬度（城市名更佳） | §8.7 主目标 / §7 地点 / 版型 HTML |
| R5 | 「二维码，可以供 stellarium 直接导入」 | §8.8 二维码（桌面兼容 schema） |
| R6 | 「复制列表、一键清空观测记录时间，供重新观测和记录」 | §8.4 / §8.5 |
| R7 | 「星表当中未列明的天体，允许新增未知目标」 | §6.1 自定义目标表单 |
| R8 | 「已知和未知目标允许输入实际记录的天体坐标，赤道/时角坐标，不接受地平坐标」 | §6.2–§6.5 |

### 1.2 非目标（本期不做，登记后续）

- **三维模型渲染截图进分享图**：主目标图不走模型渲染管线。
- **观测笔记富文本 / 多图**：备注限纯文本，主目标图限一张。
- **多列表管理**：沿用单列表（与桌面「多列表」不同构，桌面兼容块固定导出为单列表）。
- **观测时间自动按「夜」分段**：跨午夜记录按各自时间戳的自然日归属；「本次记录」由用户的**一键清空观测时间**工作流保证（见 §8.5）。

---

## 2. 现状与差距

| 现状 | 位置 | 差距 |
|---|---|---|
| 用户列表 = `string[]` 英文名，持久化 Preferences `observingList` 键 | `state/ObservingListStore.ets` | 无时间戳/坐标/自定义目标/备注结构，需升级为记录模型并兼容迁移 |
| WUT 推荐区在上、用户列表在下，同屏堆叠 | `panels/panels/ObservingPanel.ets`（组件 `ObservingPanel`） | 用户标记已观测需滚过推荐区（R1 痛点），需页签分离 |
| 观测列表的读取点分散：宿主、`ObjectPanel`、`ConfigFallbackPanel`、`ObservingPanel` | `pages/MainWindowNativeNode.ets`（`toggleObservingTarget`/`addObservingTarget`/`removeObservingTarget` 等）、`panels/panels/ObjectPanel.ets`、`panels/panels/ConfigFallbackPanel.ets` | 改 `records` 时必须同步这些消费者，或先提供 `hasTarget/targetNames` 兼容只读 API（§12 S1） |
| 详情卡 / 搜索面板 / 设置面板「加入观测列表」按名增删 | `pages/MainWindowNativeNode.ets` 的观测列表写入路径 | 保留；写入侧统一改走新记录模型，并传入对象元数据快照（§3.1） |
| 推荐行「居中」= setJD + searchObject + applySelectedObject('center') | `capability/AstroCalcController.ets` `jumpToWutTarget` | 保留 |
| 坐标跳转已存在：RA/Dec 解析内联在宿主 + `gotoRADec` 桥命令（J2000） | 宿主 `goToCoordinates()`；C++ `StelMainView.cpp` `gotoRADec`（约 L7266） | 解析逻辑提取为 `common/derive` 纯函数并扩展格式；自定义目标跳转复用 `gotoRADec`（`select_nearest=0`）并清除旧选中 |
| `getObserverInfo` 返回 `name`/`latitude`/`longitude`/`altitude`/`region`/`state`/`timeZone`/`planet` | C++ `StelMainView.cpp` `getObserverInfo`（约 L11866） | 地点快照数据源；`name` 为空时用本地城市库反查（§7） |
| `getLocalSiderealTime()` 返回**弧度**，不是小时 | `src/core/StelCore.cpp` `getLocalSiderealTime`（约 L2234）；现有换算见 `src/StelMainView.cpp`（约 L14613） | `convertCoords` 的时角模式必须先 `* 12 / π`（§6.3） |
| 本地城市库 `LOCATION_HIERARCHY`（名称/经纬度/海拔/人口，约 81,903 行） | `common/location/hierarchy.ts` | 城市名反查数据源（无网络反地理编码）；导出时按经纬度取整缓存 |
| 代码库尚无 `componentSnapshot`/`generateBarcode`/`PhotoViewPicker` 先例 | 全仓 grep 无业务使用 | 分享图与二维码属于新能力，S0 必须先做可行性 spike（§8.6/§8.8/§12） |
| JSON 文本导出 / 系统分享已有端口 | `bridge/MediaPort.ets` `FileExportPort.saveTextFileAs`；`common/platform/Share.ets` `shareFile` | 复用 |
| 截图导出已有范式（桥截图 + DocumentViewPicker） | `common/platform/Screenshot.ets` | 分享图不走星图截图，走自绘卡片快照（§8.6） |
| 桌面 ObsList JSON 格式：顶层 `shortName`/`version`（`FILE_VERSION="2.1"`）/`defaultListOlud`/`observingLists`；每个 list 有 `name`/`description`/`sorting`/`creation date`/`last edit`/`objects`；对象按 `designation` 查找，自定义目标 `type:"CustomObject"`；`sorting` 非空会覆盖导入后的显示顺序；`magnitude`/`constellation` 直接读 JSON | C++ `src/gui/ObsListDialog.cpp`（`prepareCurrentList`、`importListButtonPressed`、`FILE_VERSION`、`KEY_*`） | 二维码 / JSON 导出的兼容目标格式；必须按 §8.2 的字段映射与 §8.8 的字节预算生成 |

---

## 3. 数据模型

### 3.1 观测目标记录 `ObservingTargetRecord`

新增于 `common/types/StellariumTypes.ets`：

```ts
// 观测列表条目：已知目标（引擎名查找）或自定义目标（J2000 坐标）。
// observedAt 为真实世界时间戳（epoch ms），observedJd 为标记时刻的模拟时间（可选）。
export interface ObservingTargetRecord {
  key: string              // 已知目标 = englishName；自定义 = 'custom:' + 短 uuid
  englishName: string      // 已知目标引擎英文名；自定义目标为 ''
  displayName: string      // 显示名快照（加入时本地化名；自定义目标 = 用户输入名）
  custom: boolean          // 是否自定义目标
  designation: string      // 桌面 ObsList 查找键：catalogId || englishName；自定义 = displayName
  catalogId: string        // 引擎目录号（M 31 / NGC 224 / HIP 91262；可空）
  objectType: string       // 引擎类型（Star/Planet/Nebula/...）；自定义 = 'custom'
  objectTypeI18n: string   // 类型显示名快照（“星系”“行星”等）
  magnitude: number        // 视星等快照；-999 = 未知（合法星等可为负，不能用 -1）
  constellation: string    // 星座/星官名称快照；'' = 未知
  raHours: number          // J2000 赤经（小时）；仅 hasManualCoords 时有效
  decDegrees: number       // J2000 赤纬（度）；仅 hasManualCoords 时有效
  hasManualCoords: boolean // 是否有用户记录/覆盖的坐标（不能用 decDegrees=-1 判断，-1° 是合法赤纬）
  coordSource: string      // 'none' | 'j2000' | 'date' | 'hourangle'
  observedAt: number       // 已观测时间戳（epoch ms）；-1 = 未观测
  observedAtOffsetMinutes: number // 观测时区偏移（本地时间 − UTC，东正；如 +480）；-1 = 未知（旧数据）
  observedTimeZone: string // 观测地点 IANA 时区（getObserverInfo.timeZone；可空）
  observedJd: number       // 标记时刻模拟时间 JD；-1 = 未附加（桥不可达时不阻塞标记）
  observedTimeMode: string // 'live' | 'simulated'；标记时由引擎 getIsTimeNow 判定，旧数据/失败默认 'live'
  hasObservedLocation: boolean // 是否记录了观测地点（旧记录/仅导入目标时 false）
  observedLatitude: number // 标记时的观测点纬度；仅 hasObservedLocation 时有效
  observedLongitude: number// 标记时的观测点经度；仅 hasObservedLocation 时有效
  observedAltitude: number // 标记时的观测点海拔（米）
  observedLocationName: string // 标记时的观测点显示名
  observedPlanet: string   // 标记时的观测天体（通常 Earth）
  notes: string            // 备注（可后加，本期表单可留空）
  addedAt: number          // 加入时间（epoch ms；迁移旧数据填 0）
  heroImagePath: string    // 主目标自定义配图沙箱路径（'' = 未上传）
}
```

> 缺省值一律用显式字段或安全哨兵：`magnitude=-999`、`observedAt=-1`、`observedAtOffsetMinutes=-1`、`hasManualCoords=false`。**不要用 `decDegrees=-1` 表示“未覆盖”**，因为 −1° 是合法赤纬；`coordSource` 只表示输入模式，是否采用坐标看 `hasManualCoords`。
>
> `key` 仍用 `englishName` 兼容旧数据，但新增 `catalogId`/`designation`；后续如果英文名变化，桌面导出优先用 `catalogId`，本地解析用 `englishName` 回退。

### 3.2 Store 升级与迁移

`state/ObservingListStore.ets`：

- 字段 `observingList: string[]` **改为** `records: ObservingTargetRecord[]`；新增 store 级 `heroKey: string = ''`（空 = 自动选最早 `observedAt`）、`activeTab: string = 'list'`（不持久化）；保留 `observingListReady`。
- **兼容只读 API（S1 先落地，供旧消费者迁移）**：`hasTarget(name: string): boolean`、`targetNames(): string[]`、`observedCount(): number`、`recordByName(name): ObservingTargetRecord | null`。`ObjectPanel`、`ConfigFallbackPanel`、宿主中的 `observingList.includes(...)`/`ForEach(observingList)` 先改走这些方法。
- **写入路径统一**：`addKnownTarget(englishName, displayName, meta?)` / `addCustomTarget(record)` / `removeTarget(key)` / `setObserved(key, observed, timestamp?, offsetMinutes?, timeZone?)` / `clearObservedTimestamps()` / `clearAll()` / `setNotes(key, notes)` / `setHeroKey(key)` / `setHeroImagePath(key, path)` / `clearHeroImage(key)` / `setManualCoords(key, raHours, decDegrees, coordSource)`。所有写入均为**数组整体赋值**（沿用本 store 现状，无原地变更），写后 `persistObservingList()`。
- **`addKnownTarget` 去重**：以 `englishName` 去重；已存在时只更新 `displayName`/元数据快照，**保留** `observedAt`、`notes`、`heroImagePath`，不把已观测记录重置为未观测。
- **元数据来源**：WUT 行加入时传 `target.type`/`target.magnitude`/`target.name`；详情卡/搜索结果加入时传 `getSelectedObjectInfo` 的 `type`/`magnitude`/`constellation`/`catalogId`。拿不到的字段留空/-999，不要在分享时临时猜。
- **删除/清空清理**：`removeTarget`/`clearAll` 删除记录时同时清 `heroKey`（若指向被删记录）并删除对应 `heroImagePath` 文件；`clearObservedTimestamps` 保留记录与配图，只清时间戳（`heroKey` 若指向已变为未观测的记录，分享时回退自动主目标）。
- **兼容迁移**（`parseObservingList` 升级为 `parseObservingRecords`，`common/derive/skycult.ets`）：
  - 旧格式元素 `typeof item === 'string'` → 完整记录：`key/englishName = name`，`displayName = ''`，`custom = false`，`designation = name`，`catalogId = ''`，`objectType = ''`，`objectTypeI18n = ''`，`magnitude = -999`，`constellation = ''`，`raHours/decDegrees = 0`，`hasManualCoords = false`，`coordSource = 'none'`，`observedAt/observedJd = -1`，`observedAtOffsetMinutes = -1`，`observedTimeZone = ''`，`notes = ''`，`addedAt = 0`，`heroImagePath = ''`。
  - 新格式对象逐字段 `typeof` 校验后拷入（`JSON.parse` 一次性 cast 到 raw 模型再逐字段归一，遵守 ArkTS opaque-data 纪律）；缺失字段用安全默认值。
  - **持久化键不变**（Preferences `observingList`），但负载从数组升级为 `{ version: 1, records: [...], heroKey: '' }`；首次读到旧数组即迁移写回（沿用现有 `writeObservingListStorage` 通道）。
  - `displayName` 为空的旧记录：运行时由 `WutStore.observingDisplayName(englishName)` 回填显示；分享/导出/复制统一走 `resolveDisplayName(record)`（`displayName || observingDisplayName || englishName || key`），不回写旧记录。
- **去重键**：`addKnownTarget` 以 `englishName` 去重；`addCustomTarget` 以 `key` 天然唯一（uuid）；导入的自定义目标必须重映射为新 `custom:` uuid，避免与本地冲突。

### 3.3 持久化

沿用 `ObservingListHostHooks` 三方法与宿主 Preferences 适配器（`observingList` 键，`OBSERVING_STORE` store 名），**不新增 Preferences 键**。负载从 `string[]` 升级为：

```json
{ "version": 1, "records": [ /* ObservingTargetRecord[] */ ], "heroKey": "" }
```

`AppStorage` 的 `observingList` 键仍保留，但值改为同一对象 JSON；启动时 `MainWindowNativeNode` 不再直接把 `parseObservingList` 赋给 `observingList`，而是交给 store 的 `loadObservingListFromStorage()` 统一迁移。旧数组格式在首次读取时迁移并写回新对象格式。

---

## 4. 面板信息架构（双页签）

### 4.1 页签结构

`ObservingPanel` 重构为两页签（推荐与用户列表彻底分离，R1）：

```
ObservingPanel
├─ 头部行：标题「观测列表」+ 已保存徽标（现状保留）
├─ 页签行：[观测列表 (n已观测/总数)] [今晚推荐]          ← 新增，默认「观测列表」
├─ 页签 1 · 我的观测列表（默认）
│   ├─ 工具行：[+ 添加目标] [分享] [···]
│   ├─ 未观测组（添加序）
│   ├─ 「已观测 (M)」分隔行
│   └─ 已观测组（observedAt 升序）
└─ 页签 2 · 今晚推荐（现有 WUT 区整体迁移：分类 chips / 刷新 / 目标行 / 居中 / 加入列表）
```

- 页签状态存 store：`ObservingListStore.activeTab: string = 'list'`（`'list' | 'tonight'`），**不持久化**（面板每次打开回到默认「观测列表」）。
- 页签样式沿用现有 chips 视觉（选中 `accentColor`，未选中 `panelColor`，`UI_RADIUS_CONTROL` 圆角）。
- 「今晚推荐」页签 = 现状 L52–100 的 WUT 区**原样迁移**（分类 chips、刷新、加载进度、hint、目标行、居中、加入列表），行为零变化。

### 4.2 观测列表页签 · 行布局

```
┌──────────────────────────────────────────────────────────────┐
│ 名称(14px Medium)                         [✓标记] [···] │
│ 类型标签(9px) · 已观测时间(10px, accent)                        │
│ （仅自定义/有坐标目标）J2000 05h35m / −05°23′ (10px sub)        │
└──────────────────────────────────────────────────────────────┘
```

- 已观测行：标记按钮变实心勾 + 名称行下追加「记录于 MM-dd HH:mm · 地点」时间文本；文本右侧提供「观测时」按钮（`obs-jump-observed-<key>-<index>`），一键恢复记录中的观测地点、记录时刻并选中居中目标（旧记录缺观测地点时仅恢复时刻并居中）。整行沉入「已观测」组。
- 行点击 = 居中（现状 `onSearchName` 语义）：已知目标 `searchObject` + `applySelectedObject('center')`；自定义目标 `gotoRADec ra|dec|0`（**`select_nearest=0`**，并先清除旧选中，避免旧目标仍高亮）。
- 行内按钮：`标记/撤销`（§5）、`···` 行菜单；居中由点击条目内容区触发（不再单独占按钮）。
- **`···` 行菜单**（补 review 缺失入口）：`观测备注`（所有记录类型）、`记录实际坐标`（§6.1）、`设为分享主图`（§8.7）、`更换配图`/`移除配图`（§8.7）、`删除`。锚点 `obs-rowmenu-<key>`。菜单项不得只在长按里提供，必须有可见按钮；长按可作为额外快捷方式。删除操作需确认或由菜单二次触发，避免与标记按钮误触。
- **观测备注**：备注不再只属于自定义目标表单。任意记录（已知/自定义、已观测/未观测）都可从 `···` 行菜单单独打开备注编辑器；备注编辑器与坐标编辑器统一使用 `bindContentCover` 全屏弹窗面板（半透明 scrim + 居中卡片），不再内联展开。备注 `TextArea` 上限 500 字，保存/清除/取消，保存写 store `setNotes(key, notes)` 并持久化；行内在坐标下方显示前两行备注。备注随 JSON 导出/导入，分享卡不展示。`setObservingNotes key|notes` 或 JSON payload 供 CLI 断言。
- 行点击与子按钮点击：Button 通常消费点击，但 ArkUI 父 Row 的 `onClick` 仍可能触发；实现时在子按钮点击后阻止冒泡（或把行点击只绑在名称区域），并用真机验证“点删除不居中”。

### 4.3 工具行与「···」菜单

- **[+ 添加目标]**（primary 样式）：打开自定义目标表单（§6.1）。
- **[分享]**（`obs-share`，至少 1 条已观测时可用，否则置灰）：生成分享图并弹系统分享（§8.6）。
- **[···]**（菜单，复用现有面板菜单样式）：
  - 复制列表（§8.4）
  - 导出 JSON 文件（§8.2，弹「另存为」）
  - 导入 JSON 文件（§8.3）
  - 保存分享图为文件（§8.6，弹「另存为」）
  - 清空观测时间（§8.5，确认弹窗）
  - 清空列表（现状 `clearObservingList` 迁入菜单，确认弹窗沿用现状提示文案）

> 现状头部行的 [搜索] / [清空] 两按钮取消：[搜索] 收进「+ 添加目标」表单的「改为搜索」入口 + 空态按钮保留；[清空] 进「···」菜单。

### 4.4 空态

- 无任何记录：居中提示 + [去搜索] [添加自定义目标] 两按钮。
- 有记录但全部未观测：[分享] 置灰，hint「标记已观测后可分享本次记录」。

---

## 5. 已观测标记与时间戳

### 5.1 交互

| 操作 | 行为 |
|---|---|
| 未观测行 → 点「标记」 | `observedAt = Date.now()`、`observedAtOffsetMinutes = -new Date(observedAt).getTimezoneOffset()`（东正，如 +480），`observedTimeMode = 'live'`，立即写入并持久化；行沉入已观测组；toast「已记录 MM-dd HH:mm」。**同时**异步 best-effort：`getSimulationTime` 补写 `observedJd` 与 `isTimeNow`（`true` → `observedTimeMode='live'`，否则 `'simulated'`，见 §5.3）、`getObserverInfo` 补写 `observedTimeZone` 以及 `hasObservedLocation/observedLatitude/observedLongitude/observedAltitude/observedLocationName/observedPlanet`；回包后携带 `(key, observedAt)` 请求序号校验，若记录仍存在且时间戳未变才写（桥不可达/UI-only 模拟器保持 `-1`/`'live'`/`hasObservedLocation=false`，不阻塞标记；撤销/清空后不得回写） |
| 已观测行 → 点「撤销」 | `AlertDialog` 确认（文案含原时间戳，防误触丢数据）→ `observedAt = -1, observedAtOffsetMinutes = -1, observedTimeZone = '', observedJd = -1, observedTimeMode = 'live', hasObservedLocation = false` 并清空观测地点字段；行回到未观测组原添加序 |
| 「···」清空观测时间 | `AlertDialog` 确认 → 全部 `observedAt/observedAtOffsetMinutes/observedTimeZone/observedJd = -1/''`、`observedTimeMode = 'live'`，列表保留；`heroKey` 若指向已变为未观测的记录，分享时回退自动主目标（§8.5） |

### 5.2 时间显示规则（`formatObservedTime`，`common/derive` 新纯函数）

```ts
// offsetMinutes 为记录时的本地时区偏移（东正，如 +480）；-1 时回退当前设备偏移。
export function formatObservedTime(observedAt: number, offsetMinutes: number): string
// 分享图/复制列表专用：始终带日期，避免脱离会话语境后只剩 HH:mm。
export function formatObservedTimeForShare(observedAt: number, offsetMinutes: number): string
```

| 与当前时间关系 | `formatObservedTime` | `formatObservedTimeForShare` |
|---|---|---|
| 同一自然日（记录时区） | `HH:mm` | `MM-dd HH:mm` |
| 同年不同日 | `MM-dd HH:mm` | `MM-dd HH:mm` |
| 跨年 | `yyyy-MM-dd HH:mm` | `yyyy-MM-dd HH:mm` |

- 显示时使用记录里的 `observedAtOffsetMinutes`（观测地点时区），不要用当前设备时区；旧记录 `-1` 时回退当前设备偏移。
- `observedAtOffsetMinutes` 的取值：`-new Date(observedAt).getTimezoneOffset()`（东正）。`getTimezoneOffset()` 本身是“UTC − 本地”，取负后才是常见的 `+08:00` 风格。
- 分享图 T3（主目标时间）用全格式 `yyyy年M月d日 HH:mm`；B 区其他行用 `formatObservedTimeForShare`，避免跨日歧义。
- 复制列表与分享图使用同一规则，保证“截图、文本、JSON”三者时间一致。
- **实时 / 模拟**：`observedTimeMode === 'simulated'` 的记录，展示时间取 `observedJd` 换算的模拟观测时间，而非 `observedAt` 的真实记录时间；`'live'` 记录展示 `observedAt`。已观测组与分享卡行按**显示时间**（即有效时间）升序，模拟记录因此按模拟观测时间排序；自动主目标也取有效时间最早者。模拟记录在列表行、分享卡主目标时间后加「模拟」徽标/后缀，其余行时间前加短徽标；不额外显示与真实时间的差值（该功能用于预期观测效果展示与科普交流）。旧数据一律按 `'live'` 处理，不做迁移推断。

### 5.3 “当晚”与“本次记录”的语义

`observedAt` 是真实世界时间；用户通过「清空观测时间」开始新一次记录（§8.5）。因此：

- 分享图/复制列表默认文案使用**“本次记录”**（`obs_share_count` = “本次记录 N 条已观测”），而不是“当晚”，避免用户未清空时把前几天的记录误称为“当晚”；
- 如果产品坚持“当晚”，必须在分享卡上同时显示记录日期范围（如 `2026-10-09 21:47 — 23:18`），并在实现里定义“夜”的起止（当地日落/日出或清空时间），不能只靠一个 `tonight` 文案；
- 跨午夜记录按各自时间戳的自然日显示；分享图 B 区始终带 `MM-dd`，不依赖用户记忆。
- **模式判定**：标记时读取原生 `getSimulationTime` 的 `isRealtime`（核心计算：与系统 JD 相差 <60 秒且 `StelCore::getRealTimeSpeed()` 为真，即 1× 时间速率）。`true` → `'live'`；`false` → `'simulated'`，并记录该次标记的 `observedJd`。不直接使用上游 `isTimeNow` 的 1 秒容差：OHOS 渲染循环启动时可能带固定 ~1 秒偏移，会把 1× 时钟永久判成模拟。桥不可达或字段缺失时按 `'live'` 记录，不阻塞标记。

### 5.4 已观测计数

页签 1 标题显示 `(M/n)`（M = 已观测数，n = 总数），供 CLI 断言与用户速览。

---

## 6. 自定义目标与坐标输入

### 6.1 自定义目标表单

面板内底部弹层（沿用仓库现有面板内弹层样式，不引入系统弹窗）：

| 字段 | 控件 | 校验 |
|---|---|---|
| 名称 | TextInput | 必填，1–32 字符；去首尾空白 |
| 坐标模式 | 三个 chip：`J2000` / `当年` / `时角`（默认 J2000） | — |
| 赤经 / 时角值 | TextInput，占位与标签随模式切换：`赤经（时，0–24）` / `时角（时，−12–+12）` | §6.4 解析 + 范围校验 |
| 赤纬值 | TextInput：`赤纬（°，−90–+90）` | §6.4 解析 + 范围校验 |
| 备注 | TextInput（可选，64 字符内） | — |
| [验证并添加] | Button | 通过后 `addCustomTarget` + 关闭表单 + toast；[并居中] 复选（默认勾选）立即 `gotoRADec` |

- **已知目标坐标覆盖**：观测列表行「···」内（行内长按菜单或行菜单，简化为行菜单）新增「记录实际坐标」，以**全屏弹窗面板**（`bindContentCover` + scrim + 居中卡片）打开同一表单（名称只读），提交后 `setManualCoords` 覆盖该目标 `raHours/decDegrees/coordSource`（R8 对已知目标的要求）。跳转与导出坐标优先用覆盖值。
- **不接受地平坐标**：表单无高度角/方位角入口；解析层拒绝 `°` 前后带 alt/az 语义输入（不提供换算）。

### 6.2 坐标模式语义

| 模式 | 输入含义 | 处理 |
|---|---|---|
| `j2000` | J2000 平赤道坐标（星表标准，如 NGC 2000.0） | 数值直存 `raHours/decDegrees`，无桥调用 |
| `date`（当年） | 视历元赤道坐标（当年春分点） | 新桥命令 `convertCoords` 换算为 J2000（§6.3） |
| `hourangle`（时角） | 时角 HA + 当年赤纬 Dec | `convertCoords` 内部：RA(当年) = LST − HA，再转 J2000（§6.3）；HA 西正（子午圈以西为正），与赤道仪读数习惯一致 |

### 6.3 新桥命令 `convertCoords`（C++ 侧）

- **命令：** `convertCoords`
- **参数：** `mode|value1|value2`，`mode ∈ {date, hourangle}`；`value1` = RA 小时（date）或 HA 小时（hourangle）；`value2` = Dec 度。均十进制。
- **返回：** `{ ok, raJ2000Hours, decJ2000Degrees }`
- **实现要点（`StelMainView.cpp` 命令目录新增 ~40 行）：**
  1. `hourangle`：`StelCore::getLocalSiderealTime()` 返回**弧度**（`src/core/StelCore.cpp` 约 L2234；现有桥已在 `StelMainView.cpp` 约 L14613 做 `* 12 / M_PI` 换算）：
     ```cpp
     const double lstHours = core->getLocalSiderealTime() * 12.0 / M_PI;
     double raDateHours = lstHours - haHours;
     raDateHours = std::fmod(raDateHours + 24.0, 24.0);
     ```
  2. 两模式统一：`StelUtils::spheToRect(raRad, decRad, v)`（RA 小时→弧度 `* M_PI / 12`，Dec 度→弧度）→ `core->equinoxEquToJ2000(v, StelCore::RefractionOff)` → `rectToSphe` → 小时/度回包。
  3. 输入校验：RA/HA/Dec 必须有限；`mode` 只接受 `date|hourangle`；失败返回 `ok:false, error`，不要静默生成 0。
- **ArkTS 侧**：`ObservingListStore` 不持桥（端口边界见 §8.6），换算调用经新控制器方法 `ObservingListController.convertCoords(mode, v1, v2, onDone)`（capability，持 `CommandPort`；与 `AstroCalcController` 同构）。桥不可达时（UI-only 模拟器）表单提示「坐标换算需要引擎支持」，仅 `j2000` 模式可用。

### 6.4 解析助手（提取 + 扩展）

宿主 `goToCoordinates()` 的内联解析提取为 `common/derive/coords.ets` 纯函数并扩展：

```ts
// 解析赤经/时角字符串 → 小时。支持：
//   十进制 "5.588" / 冒号 "5:35:17.3" / 字母 "5h35m17.3s" / 空格 "5 35 17"
// 返回 NaN 表示不可解析。
export function parseHoursValue(text: string): number
// 解析赤纬字符串 → 度。支持：
//   十进制 "+41.27" / 冒号 "41:16:09" / 字母 "+41d16m09s" "41°16′09″" / 空格 "-41 16 9"
export function parseDegreesValue(text: string): number
// J2000 数值 → 桌面兼容字符串（"0h42m44s" / "+41d16m07s"，StelUtils::radToHmsStr 同风格）
export function raHoursToHms(raHours: number): string
export function decDegreesToDms(decDegrees: number): string
```

范围校验：RA ∈ [0, 24)，HA ∈ (−12, 12]，Dec ∈ [−90, +90]；越界给出字段级错误文案（不弹窗，表单行内红字）。

### 6.5 自定义目标跳转

`gotoRADec`（已存在，J2000）：`raHours|decDegrees|0`——**固定第三参 `0`**（关闭 `select_nearest`），自定义坐标处不强制选中最近天体（该处可能是空白天区，选中反而误导）。实现时在调用前先 `clearSelection`/`unSelect`，避免旧目标仍保持高亮而视角已移到空白天区；`gotoRADec` 本身不清选中。命令实现见 `src/StelMainView.cpp` `gotoRADec`（约 L7266）。

---

## 7. 观测地点与城市名

导出 / 分享 / 复制时做一次**地点快照**（`getObserverInfo` + 观测点来源 `source`，经 `ObservingListController`）：

1. **来源字段 `source`**：取自宿主持久化的 `ObserverLocationRecord.source`（`common/types/MainWindowModels.ets`，由 `LocationController` 落地；取值 `'gps' | 'map' | 'named'`，旧记录缺省回落 `'named'`。快捷面板标题已用同一字段，见 `common/derive/labels.ets` `quickLocationLabel`）。
2. **名称解析（按来源分派）**：
   - 引擎 `name` 非空（城市列表 / 搜索 / 预设落地时引擎已带名）→ 直接用 `name`。
   - **`source === 'gps'` 且 `planet === 'Earth'`** → **设备定位逆地理编码**：`geoLocationManager.getAddressesFromLocation` 取**县一级行政区划名**（`subLocality`，空则回落 `locality` 市名），展示为 `县名（GPS）`；失败 / 离线 / `isGeocoderAvailable() === false` → 退回下一条（静默回退，不弹错）。
   - 其余情况（`named` / `map` / 上一条的回退）→ **本地城市库反查**：`common/derive/location.ets` 新增 `nearestCityName(lat, lon)`，遍历 `LOCATION_HIERARCHY` 各洲各城市（实际约 81,903 行，不是 82,947），取球面距离 ≤ 0.5°（≈55 km）内最近城市名；无命中返回 `''`。全表扫描约一次导出/复制一次，需在真机确认 UI 线程耗时可接受；建议按经纬度取整（如 0.01°）缓存结果，避免连续分享重复扫描。
3. **快照字段**：`{ source, name, countyName, latitude, longitude, altitude, planet }`；名称参与展示（「📍 南京」/「📍 栖霞区（GPS）」），海拔与坐标始终展示（`海拔 12 m · N32.06° E118.78°`；海拔在前，单行省略时优先保留）。
4. **非地球**（月球 / 火星等）只显示引擎 `name`，不做任何反查。

> 逆地理编码**仅对 GPS 来源**启用（用户主动定位的结果）；`map` / `named` 来源仍走本地库。权限与联网边界见 §7.1。

### 7.1 系统逆地理编码的使用边界（仅 GPS 来源）

HarmonyOS 能返回行政区划名；2026-10-09 核对官方文档的结论：

- **能力**：`@kit.LocationKit` → `geoLocationManager.getAddressesFromLocation(ReverseGeoCodeRequest)` 返回 `GeoAddress[]`，含 `locality`（城市，一般是市）/ `subLocality`（区/县，**本设计取此级作「县一级行政区划名」**）/ `administrativeArea`（省/州）/ `subAdministrativeArea`/ `placeName`/ `countryName`。系统能力 `SystemCapability.Location.Location.Geocoder`。（来源：`API参考/Location_Kit_位置服务/.../js-apis-geolocationmanager`）
- **权限**：该 API 声明权限为 `ohos.permission.LOCATION`，**不要求 `ohos.permission.INTERNET`**。`INTERNET` 是给**应用自身网络栈**（`@ohos.net.http`、Web 在线页、Image 在线图、`connection` 网络管理等）用的；地理编码的联网**由系统位置服务代理**，应用侧不新增网络权限，`module.json5` 不必改。
- **但设备必须联网**：官方开发指导（`开发指南/Location_Kit_位置服务/正地理编码与逆地理编码开发指导/geocode-guidelines`）原文——「正地理编码与逆地理编码功能**需要访问后端服务，请确保设备联网**」。即**数据外发发生在系统侧**。
- **地区限制**：非穿戴设备仅支持中国境内（不含港澳台），见 `FAQ/位置服务_Location_Kit/位置服务支持范围和能力说明`；另有 `isGeocoderAvailable()` 前置可用性判断（并非所有设备都具备该能力）。

**本期决策：仅对 `source === 'gps'`（用户主动 GPS 定位）启用逆地理编码**，`map` / `named` 来源一律走本地城市库。理由：

1. GPS 定位本身即**用户主动触发**的动作，逆地理编码紧接其后，符合仓库根 `AGENTS.md` 的联网功能登记约定（用户主动触发、隐私说明、超时、失败回退）；
2. 外发内容仅限用户刚定位的坐标，且有**本地库 → 仅坐标**两级回退，离线 / 不支持时功能不缺失、无白屏；
3. `map` / `named` 来源保持默认离线，不引入额外联网面。

**接入约束**：`module.json5` **无需**新增 `ohos.permission.INTERNET`；须在 `NETWORK-INVENTORY.md` 登记为「计划采用的联网功能（仅 GPS 来源）」——外发字段 = 观测经纬度、触发方式 = 用户主动 GPS 定位、超时、失败回退 = 本地库。GPS 逆地理编码的实现落在 `ObservingListController`（经 `LocationPort` 同款端口，不触碰 store；端口边界见 §8.6）。

**用户可见说明**：首次在 GPS 来源下触发反查时，应在设置/分享流程中提供一次性说明（或纳入现有隐私政策）：坐标会发送给系统位置服务用于解析行政区划名；离线/不支持时仅使用本地城市库。不要静默外发，也不要把“仅坐标”回退说成“已完全离线”。

> 三件事区分：**权限申请**（不需要 INTERNET）、**设备联网条件**（需要，系统侧发起）、**数据外发登记**（需要，`NETWORK-INVENTORY.md`）。

---

## 8. 导出与分享

### 8.1 总览

| 动作 | 入口 | 通道 |
|---|---|---|
| 复制列表 | 「···」→ 复制列表 | 宿主 pasteboard 写入（§8.4） |
| 导出 JSON | 「···」→ 导出 JSON | `FileExportPort.saveTextFileAs`（弹「另存为」） |
| 导入 JSON | 「···」→ 导入 JSON | `DocumentImportPort.pickDocumentToDirNamed`（§8.3） |
| 保存分享图 | 「···」→ 保存分享图 | 渲染管线（§8.6）→ `saveFileAs` |
| 分享图片 | 工具行 [分享] | 渲染管线 → `Share.ets shareFile`（`image/png`，系统分享面板） |
| 分享 JSON | 导出后由用户经系统分享转发（同截图现状） | 可选：导出成功 toast 附「分享」入口，复用 `shareFile(path, 'application/json')` |

### 8.2 JSON Schema（导出文件）

单文件同时含**完整记录块**与**桌面兼容块**。桌面块严格对齐 `src/gui/ObsListDialog.cpp` 的当前 schema（`FILE_VERSION = "2.1"`；list 字段 `name`/`description`/`sorting`/`creation date`/`last edit`/`objects`）：

```jsonc
{
  "format": "stellarium-ohos-observing-log",
  "formatVersion": 2,
  "exportedAt": "2026-10-24T21:30:00+08:00",     // ISO 8601 本地时区
  "heroKey": "custom:5d5d...",                    // 可空；仅内部往返，不含沙箱路径
  "location": { "source": "named", "name": "南京", "countyName": "", "latitude": 32.06, "longitude": 118.78, "altitude": 12, "planet": "Earth" },
  "records": [ /* ObservingTargetRecord[] 逐字段序列化（§3.1）；不含 heroImagePath 等本机沙箱路径 */ ],
  "stellariumCompatible": {
    "shortName": "Observing list for Stellarium",
    "version": "2.1",                             // 与 ObsListDialog::FILE_VERSION 一致
    "defaultListOlud": "ohos-observing",
    "observingLists": {
      "ohos-observing": {
        "name": "观测记录 2026-10-24",
        "description": "Exported from Stellarium for HarmonyOS",
        "sorting": "",                            // 空 = 保留 objects 顺序；不要写 "name"
        "creation date": "2026-10-24 21:30:00",
        "last edit": "2026-10-24 21:30:00",
        "objects": [
          // 已知目标：designation 为桌面查找键，ra/dec 留空由桌面按 designation 重新解析
          { "name": "M 31", "nameI18n": "仙女座星系", "designation": "M 31", "type": "", "objtype": "", "ra": "", "dec": "", "magnitude": "3.4", "constellation": "Andromeda", "isVisibleMarker": false },
          // 自定义目标（或已知目标有坐标覆盖时同构）：type = "CustomObject"，ra/dec 必填（HMS/DMS 字符串，§6.4）
          { "name": "我的目标", "nameI18n": "我的目标", "designation": "我的目标", "type": "CustomObject", "objtype": "", "ra": "5h35m17s", "dec": "-5d23m28s", "magnitude": "", "constellation": "", "isVisibleMarker": false }
        ]
      }
    }
  }
}
```

**字段映射（必须按此表实现）：**

| 我们的字段 | 桌面字段 | 说明 |
|---|---|---|
| `designation || englishName || displayName` | `designation` | 桌面 `findAndSelect` 的查找键；custom 用 `displayName` |
| `englishName || displayName` | `name` | 桌面会按 `designation` 重新解析并覆盖；作 fallback |
| `displayName` | `nameI18n` | 本地化显示名 |
| `objectType` | `type` | 可空；桌面会回填；custom/覆盖坐标写 `"CustomObject"` |
| `objectTypeI18n` | `objtype` | 可空；桌面会回填 |
| `hasManualCoords ? raHoursToHms(raHours) : ""` | `ra` | HMS 字符串（§6.4）；已知目标无覆盖留空 |
| `hasManualCoords ? decDegreesToDms(decDegrees) : ""` | `dec` | DMS 字符串；同上 |
| `magnitude !== -999 ? String(magnitude) : ""` | `magnitude` | 桌面直接读 JSON，不会替你补；保持字符串 |
| `constellation` | `constellation` | 桌面直接读 JSON |
| 固定 `false` | `isVisibleMarker` | 本期不导出可见标记 |

- `objects` 顺序 = 列表顺序（未观测在前、已观测按时间升序）；`sorting: ""` 保证桌面导入后不被按名称重排。时间戳只进 `records` 块。
- 已知目标有坐标覆盖（`hasManualCoords === true` 或 `coordSource != 'none'`）时按自定义同构输出（`type:"CustomObject"` + 覆盖坐标），保证「实际记录坐标」随导出生效（R8）。
- `magnitude`/`constellation` 为空时输出空字符串；不要把 `-999` 写进桌面块。
- `location.source` ∈ `gps` / `map` / `named`（§7）；`source === 'gps'` 时 `countyName` = 逆地理编码得到的**县一级行政区划名**（§7.1），其余来源为空。
- **不要导出 `heroImagePath`**、Preferences 路径、设备标识或任何本机沙箱路径；`records` 块只保留可移植字段。
- **完整记录块**除目标字段外还携带标记时的观测地点：`hasObservedLocation/observedLatitude/observedLongitude/observedAltitude/observedLocationName/observedPlanet`。这些字段是 v2 schema 的向后兼容增量（`formatVersion` 仍为 2）；旧版本读取时忽略，新版本读取旧文件时默认 `hasObservedLocation=false`。
- 文件名：`observing-log-YYYYMMDD-HHmm.json`。
- **QR 精简变体**：二维码不按上表全量输出。已知目标只写 `designation`（桌面按目录号解析）；自定义目标写 `designation/name/type/ra/dec`，且最多 3 条。详见 §8.8。

### 8.3 导入 JSON

- **格式检测顺序**：① 我们的 `format === 'stellarium-ohos-observing-log'` + `formatVersion` → 读 `records`（同时读 `heroKey`）；② 任意含 `stellariumCompatible` 的文件 → 按该块逆映射；③ 纯桌面 `.sol` / `.ol` / `.json`（顶层直接含 `observingLists`）→ 同 ②；④ 其余报错。不要只按扩展名判断。
- **桌面对象逆映射**：`designation` 优先用引擎 `searchObject`/`findAndSelect` 解析为已知目标；解析失败且 `type === "CustomObject"` 或 `ra`/`dec` 非空时，按自定义目标导入（解析 HMS/DMS，复用 §6.4）；两者都失败则跳过并计数。不要假定 `designation` 一定等于我们的 `englishName`。
- **key 重映射**：导入的自定义目标一律生成新的 `custom:` uuid，避免与本地/彼此冲突；已知目标按解析后的 `englishName` 合并。
- **导入时忽略**：`heroImagePath`、本机沙箱路径、未知字段；`observedAtOffsetMinutes` 缺失时按 -1 处理。
- **`formatVersion`**：大于当前支持版本时提示“文件由更新版本导出”，可只读导入 `records` 的已知字段或拒绝；不要静默丢字段。
- **导入方式（先于合并策略询问）**：`仅导入观测目标列表`（清除导入记录的 `observedAt/observedJd/observedTimeZone/观测地点/备注/heroImagePath`，只保留目标定义与手动坐标，`heroKey` 置空）/ `完整观测记录`（保留时间戳、观测地点、备注等全部记录字段）。二维码与桌面 JSON 不含 `records` 块，选择完整记录时自动按“仅目标”导入并提示 `obs_import_full_unavailable`。
- **完整记录导入后的跳转**：合并/替换完成后，取导入记录中有效观测时间最新、且带观测地点的一条，应用其观测地点（`setObserverPlanet` 路径经 `LocationController`，静默）并选中居中该条目标；不修改模拟时间（时间/地点/目标的完整恢复由行内「观测时」按钮完成）。
- **合并策略（AlertDialog 三选一）**：`合并（保留本地记录）`（同 key：本地已观测则保留本地时间戳与观测地点，否则采用导入；`notes`/`heroImagePath` 本地非空优先）/ `替换全部` / `取消`。结果 toast「已导入 n 条（合并 m / 跳过 k）」。

### 8.4 复制列表

纯文本（pasteboard，宿主实现）：

```
Stellarium 观测记录 · 2026-10-24
地点：南京 (N32.06° E118.78°)
M 31 仙女座星系 — 10-24 21:47
土星 — 10-24 22:03
彗星 C/2026 X1 — 未观测（J2000 01h12m +07°34′）
```

- 顺序同 §8.2；已观测时间用 `formatObservedTimeForShare`（始终带 `MM-dd`），避免跨日只看到 `HH:mm`；未观测项不写时间。
- 自定义目标附坐标 `（J2000 05h35m −05°23′）`；已知目标有坐标覆盖时同样附上，并标注“记录坐标”。
- 地点行按 §7 来源取名：GPS 来源显示「县名（GPS）」，如 `地点：栖霞区（GPS） (N32.06° E118.78°)`；其余来源显示城市名或仅坐标。
- 文案标题用“本次记录”，不要写“当晚记录”，除非已按 §5.3 定义日期范围。

### 8.5 一键清空观测时间

「···」→ 清空观测时间 → `AlertDialog` 确认（文案说明「列表保留，仅清除记录时间」）→ `clearObservedTimestamps()`。**这是用户「本次记录」工作流的复位键**：新的一晚开始前清空，此后所有时间戳即本次记录，导出/分享天然构成「本次观测记录」。清空时：

- 保留 `records`、`notes`、`heroImagePath`；
- 清空 `observedAt/observedAtOffsetMinutes/observedTimeZone/observedJd`；
- 若 `heroKey` 指向的记录已变为未观测，分享时回退到自动主目标（最早 `observedAt`）；不要删除 `heroKey`，以免用户下次重新标记后失去选择。

### 8.6 分享图片管线

**端口边界（先定，再写 S4）：** 新增 `ObservingSharePort`（宿主实现；`ObservingListController` 只依赖端口，不 import ArkUI/ScanKit/image/photoAccessHelper/fileIo）：

| 端口方法 | 宿主实现 |
|---|---|
| `pickHeroImage()` / `copyToSandbox(uri)` | `photoAccessHelper.PhotoViewPicker` + `fileIo` |
| `decodeImage(path, maxW, maxH)` | `image.createImageSource` + `createPixelMap({ desiredSize })` |
| `generateQr(text, size, level)` | `@kit.ScanKit` `generateBarcode.createBarcode` |
| `captureCard(id, options)` | `getUIContext().getComponentSnapshot().get`（备选 `createFromBuilder`） |
| `packPng(pixelMap, path)` | `image.createImagePacker().packToFile` |
| `shareFile/saveFileAs` | 现有 `common/platform/Share.ets` / `MediaPort` |
| `releasePixelMap(pixelMap)` | `pixelMap.release()` |

1. **隐藏卡片**：新组件 `ObservingShareCard`（`panels/share/ObservingShareCard.ets`，纯展示 `@Component`）挂载于宿主根 `Stack` 最外层，**屏幕外定位**（`position` 移出可视区；宽高用 `'1080px'`/`'2160px'` 字符串，与版型 HTML 一致，**不要**再 `px2vp` 换算），`.id('observing-share-card')`、`.hitTestBehavior(HitTestMode.None)`、负 `zIndex`。不使用 `Visibility.None`/`opacity(0)`（可能截出透明图）；用 `onAreaChange`/`onAppear` 确认布局完成。全局只保留一个实例。
2. **数据装配**：当前由宿主 `MainWindowNativeNode.renderObservingShareCard()` 编排（`ObservingListController` 目前只负责 `convertCoords`）；已观测记录、地点快照（§7）、主目标（§8.7）与 QR 文本由 `common/derive/observing*.ets` 纯函数生成。无已观测记录时入口已置灰（§4.4），管线不会被触发。把管线收进独立分享控制器的建议见 §16。
3. **图片预加载**：题图（用户上传/DSO 贴图）先解码为 `PixelMap`（限制到 1080×2160 以内），或用 `Image.syncLoad(true)`；QR 已是 `PixelMap`。所有图片在快照前完成解码，避免截到占位图。
4. **快照**：使用**已挂载组件** API：
   ```ts
   const snapshot = this.getUIContext().getComponentSnapshot()
   const pixelMap = await snapshot.get('observing-share-card', {
     waitUntilRenderFinished: true
   })
   ```
   `get(id)` 只查已挂载组件；不要用 `getSync`（阻塞 UI 线程）。若真机上隐藏卡不可截，备选 `createFromBuilder(builder, 300–500, true, options)`（builder 必须在组件内定义，不能传全局 `@Builder`）；S0 先对比两条路径。
5. **编码**：创建 `cacheDir/observing-share/` 目录（`fileIo.mkdirSync`），`image.createImagePacker().packToFile(pixelMap, cachePath, { format: 'image/png' })`；完成后 `release()` packer 与 PixelMap，避免连续分享内存增长。
6. **出口**：[分享] → `PlatformPort.shareFile(..., utd.UniformDataType.PNG, ...)`；「···」保存分享图 → `MediaPort.saveFileAs`。CLI `exportObservingShareCard` 写固定缓存路径并回包 `path/bytes`，不弹分享面板；宿主 35s 看门狗，QAbility 轮询 40s。
7. **风格**：v2「无边界 · 题图全出血」版型——主目标题图作**整卡底图**（cover 中心裁切，无画框/药丸/圆角卡片），文字直接叠图；顶部/底部双 scrim（固定深空配色 token）保证任意亮度题图上的可读性，不随夜间模式红移（分享面向他人，品牌一致性优先）。构图以版型 HTML（§8.9）为契约。
8. **主目标图来源**（§8.7）与**失败回退**：贴图解码失败 → `observing_share_fallback` 默认底图 → 最终回退深空渐变（版型 HTML token），**布局与分区在任何降级形态下不变**；QR 生成失败 → 版型降级（瓦片替换为提示文案），不阻塞整图导出。
9. **模型传递**：`ObservingShareCard` 的 `ShareCardModel` 含 `PixelMap`，不要用 `@Prop` 深拷贝；用 `@Observed` 模型 + `@ObjectLink`，或把字符串字段与 `PixelMap` 分开传递。S0 用最小模型验证。

### 8.7 主目标（hero）与贴图

- **主目标选择**：store 级 `heroKey: string`（默认空串 = 自动）。自动规则 = `observedAt` **最早**的已观测目标；用户可通过记录行菜单「设为分享主图」写 `setHeroKey(key)`。若 `heroKey` 指向的目标已删除/已撤销观测，分享时回退自动主目标，不弹错。
- **配图优先级**：
  1. `heroImagePath` 用户上传图（记录行菜单「更换配图」→ `ObservingSharePort.pickHeroImage()` → 拷贝沙箱 `filesDir/observing-hero/<hash>.<ext>`；「移除配图」清空字段并删除文件）；
  2. **引擎天空截图（主方案）**：原生命令 `captureObservingHero` 按记录时刻离屏渲染目标天区为 1080×2160 PNG（§8.7.1）；任何天体类型都走这一路径，恒星/星云/行星环/卫星轨道线一次成像；
  3. 素材兜底（引擎不可用/对象找不到/超时）：行星/月球 `app.media.calendar_*_detail` 预渲染艺术图 → 本地 DSO 贴图（`nebulae/default/*`，无 `catalogId` 的 WUT 记录先经 `listMatchingObjects` 匹配）→ 本地天体纹理 `textures/*.png`；
  4. 默认底图：静态资源 `app.media.observing_share_fallback`（深空插画风底图，1280×720 png，一期一张通用星空图）；
  5. 最终回退：资源解码仍失败时，底图改为版型 HTML 的深空渐变（纯渐变，无图片资源）。
- **8.7.1 天空截图取景**：模拟记录（`observedTimeMode='simulated'` 且 `observedJd>0`）用 `observedJd`，实时记录一律用 `observedAt/86400000 + 2440587.5`，避免旧记录里隐藏的 JD 把实时分享图取景到另一时刻；FOV = `getAngularRadius()*2*(1+marginPercent/100)`（行星的 `getAngularRadius` 已含环外径），零尺寸目标用 `getCloseViewFov`，卫星固定 30°。捕获期间关闭标签/网格/地景/大气/DSO 轮廓、开启 `flagClearSky`；保持恒星/银河/DSO 贴图/行星。卫星需强制 `flagOrbitLines`，并临时选中目标卫星且保持卫星 hints 开启（`Satellites::update()` 在 hints 关闭时会提前返回，`orbitPreview` 不生效）；同时临时为选中卫星置 `SatOrbit` 位（`orbitDisplayed=true`），跳过预览轨道约 240ms 的展开动画，并临时关闭 `hideInvisible`、为该卫星打开 capture-only 的 `forceVisibleOrbit`（卫星在地平线下时仍按可见卫星的既有 alpha 绘制）；捕获期间把该卫星的轨迹线宽乘以 `3.0`（`Satellite::setOrbitLineThicknessMultiplier()`，仅影响本次离屏捕获，线色不变，结束后恢复，用于补偿 `devicePixelsPerPixel=1.0` 下屏幕缩放缺失导致的线宽变细）；结束后恢复原选中对象、卫星 flags、`forceVisibleOrbit`、`hideInvisible` 与 hints/标签。**夜空适应**：捕获前把 `StelSkyDrawer` 亮度基线设为与实时星图一致的 `3.75`（`LandscapeMgr` 实时基线 `3.75 + effectiveAtmoLum*3.5` 的常数部分），`captureLuminance = satellite ? 0.05f : 3.75f`；旧的 `0.001` 会让大 FOV 下的恒星过曝、与星图所见差异明显，不得再用。渲染前预热 24 帧加载恒星分块与 DSO 贴图，渲染后恢复时间、视角、FOV、投影、夜间模式、`flagClearSky` 及全部显示开关；命令在独立 FBO 上执行，不改变用户可见画面。取景中心由 `centerYRatio`（距图片顶部的比例；1080×2160 版式下 0.37，即目标 y≈799）指定，native 内部按 OpenGL 底左原点换算为 `height×(1−ratio)`，把目标放在卡片 T 簇与 B 栈之间的留白区中心；点状目标（卫星、恒星、小天体，判据为目标角半径 <12px 或卫星）在截图上叠加冰蓝选中准星（半径 26px 圆 + 四向外刻度 + 中心十字）。卫星轨迹不另写采样/绘制代码：临时选中目标卫星并开启 `flagOrbitLines` 后，由现有 `Satellite::drawOrbit()` 按记录时刻自动绘制贯通整个截图的轨迹（已划过实线、未划过虚线，与星图一致），不设 ±2 分钟窗口；仅叠加本节所述的 3.0 倍轨迹线宽系数（其余强调/颜色不变）。所有叠加只写入离屏 FBO。
- **捕获耗时与并发**：`captureOhosSkyHero` 在离屏 FBO 上预热 24 帧（每帧 `QThread::msleep(40)`，约 ≥1s）后再取图；宿主 35s 看门狗兜底。低端机/冷启动时可能造成短暂 UI 停顿，且 native 捕获未做进程内互斥（固定输出 `observing-hero.png`），详见 §16.4、§16.16。
- **用户配图文件**：文件名用 `hash(key)` 或新 uuid + 扩展名，**不要**用 `<key>.<ext>`（`key` 可能含 `/`、`:`、空格、中文，如 `C/2026 X1`）。选图后解码到不超过 1080×2160 的 `PixelMap`，处理 EXIF 方向；替换/删除记录时清理旧文件。导出 JSON 不写沙箱路径。
- **主目标元信息**：`hero.metaText` 由 `objectTypeI18n`、`magnitude`、`constellation` 拼装；未知项省略，不要显示 `-999`。`hero.datetimeText` = `yyyy年M月d日 HH:mm`（记录时区，§5.2）+ 已记录后缀。`summaryText` 使用“本次记录 N 条已观测”（§5.3），不要写死“当晚”。
- 主目标区展示（v2 无边界版型）：题图作**整卡全出血底图**（`ImageFit.Cover` 中心裁切，无画框）；显示名 = 左上主标题（**最多两行**，第三行溢出省略）；全格式记录时间与元信息 = 副标题，地点行固定显示“地点 · 海拔 N m · 坐标”（海拔在坐标前，单行省略时优先保留）；“本次记录 N 条已观测”独立成行；记录时间徽章取消；右上角由竖排「观测记录」改为 app 图标。页脚只保留「`about_app_name` + 生成」一行，不显示版本号；二维码区首行展示 app 图标 + `about_app_name`，导入提示 38px，右列底部另加应用市场下载小二维码。构图与尺寸见版型 HTML。

### 8.8 二维码

- **内容**：§8.2 `stellariumCompatible` 块的**精简 minified JSON**（无空白；桌面 ObsList 导入对话框可直接消费）。QR 使用**精简对象 schema**，与完整 JSON 导出不同：
  - **已知目标**：只写 `{ "designation": "<catalogId || englishName>" }`。桌面按 `designation` 查找并回填名称/类型/坐标；不要再写 `name`/`nameI18n`/`type`/`magnitude`/`constellation`/`ra`/`dec`。
  - **自定义目标**：写 `{ "designation": "<名称>", "name": "<名称>", "type": "CustomObject", "ra": "<HMS>", "dec": "<DMS>" }`；`nameI18n`/`objtype`/`magnitude`/`constellation` 可省略，桌面会用 `designation`/`name` 显示。
  - 顶层仍保留 `shortName`/`version`/`defaultListOlud`/`observingLists`，list 保留 `name`/`sorting`/`objects`；省略 `description`/`creation date`/`last edit`。
  - **桌面回填边界**：已知目标只写 `designation` 时，桌面能回填名称、类型、坐标；但 `magnitude`/`constellation` 两列可能为空（桌面不会重新计算）。需要完整列时用 JSON 导出，不要为了 QR 容量把星等/星座写回去。
- **自定义目标上限**：`QR_MAX_CUSTOM_TARGETS = 3`（默认；可配置）。自定义目标带 `ra/dec`，单条约 115 字节（是已知目标约 25 字节的 4–5 倍）；3 条连同固定开销约 504 字节。不设上限会把已知目标全部挤掉；超限时只放前 3 个自定义目标，分享卡显示“自定义目标 ≤3”，完整列表走 JSON。
- **生成**：使用 `@kit.ScanKit` 的 `scanCore` + `generateBarcode`：
  ```ts
  import { scanCore, generateBarcode } from '@kit.ScanKit'
  const rawSize = Math.max(256, size * 2)     // 先按 2× 生成，再归一化
  const raw = await generateBarcode.createBarcode(content, {
    scanType: scanCore.ScanType.QR_CODE,      // 不是 barcodeType
    width: rawSize, height: rawSize,          // 200–4096，正方形
    margin: 1,
    level: generateBarcode.ErrorCorrectionLevel.LEVEL_M
  })
  const pixelMap = normalizeQrToSymbol(raw, size) // 见下
  ```
  注意：`createBarcode` 返回 `Promise<PixelMap>`；`level` 默认是 **LEVEL_H**，不要按 L 估算容量。
- **固定静区**：ScanKit 的 `margin` 实际留白随 QR 版本/位图尺寸变化（同一 `margin:2` 可能得到 22px 或 10px 边距）。真机实测 `createBarcode` 返回**蓝模块 + 黑色/透明背景**，直接 `crop`/`scale` 会保留黑底，灰度相机无法识别。`normalizeQrToSymbol` 读取 `getImageInfoSync` → `readPixelsToBuffer`，按 alpha 或蓝色模块识别符号包围盒。真机上 ScanKit 可能把静区也画成模块色（蓝/黑），直接裁包围盒会在 QR 与白底之间留下**一圈模块色/黑色内框**；因此先逐行/逐列剔除“整行/整列均为模块色”的外框（两行/两列起判，避免误吃 QR 自身边缘），再**重建**一张深蓝黑模块（#0B1220）+ 纯白底的新 PixelMap（最近邻采样，不依赖 `PixelMap.scale`）。大码符号 **292×292**、小码 **146×146**；静区由卡片原有冷白衬底提供（大码单边 **14px**、小码 **7px**），玻璃外框保持原设计。
  > **静区风险（2026-12-06 走查）：** 14/7px 是固定像素，不等于 QR 规范建议的 4 个模块。低版本 QR（模块较大）时可能不足 4 模块；当前真机扫码通过，但社交压缩后的可靠性需继续观察。优化方向见 §16.8。`normalizeQrToSymbol` 失败时会退回 ScanKit 原始位图（可能重新带入黑底），见 §16.9。
- **容量预算（按 UTF-8 字节，不按字符）**：ScanKit 官方建议 QR 文本 ≤ **512 字符**；字节数组推荐上限 `LEVEL_H` 1,024 字节、`LEVEL_L/M` 2,048 字节。本设计取 **LEVEL_M + 292 px + 700 UTF-8 字节** 作为初始预算（留出扫码余量）；S0 用真实列表实测，若 292 px 不稳再升到 384/512 或下调到 600 字节。**不要再用“2,600 字符”这个数字。**
- **信息量实例（精简 schema：已知只写 designation，自定义写 designation/name/type/ra/dec；实测字节）**：

  | 列表 | UTF-8 字节 | 字符数 | 700 B 预算 |
  |---|---:|---:|---|
  | 20 个已知目标（仅 designation） | 627 | 619 | 可装下；超过 512 字符建议 |
  | 15 个已知目标（仅 designation） | 511 | 503 | 可装下且 ≤512 字符 |
  | 3 个自定义目标（含 RA/Dec） | 504 | 448 | 可装下；达到上限 |
  | 8 已知 + 3 自定义 | 693 | 637 | 可装下（默认组合的实际上限） |
  | 10 已知 + 2 自定义 | 623 | 583 | 可装下 |
  | 20 已知 + 3 自定义 | 970 | 914 | 超过 700 B；需更大 QR/JSON |
  | 4 个自定义目标 | 619 | 547 | 字节可装，但超过自定义上限 3 |

  这些数字说明：**已知目标约 25 字节/条，自定义目标约 115 字节/条（3 条连同固定开销约 504 字节）**。700 字节下，已知-only 列表可装约 20 条；带 3 个自定义目标时，已知目标只能再装约 8 条。512 字符建议更保守：15 个已知-only 或约 2 个已知 + 3 个自定义；S0 需要决定用 700 B（实测）还是 512-char 保守值。
- **限制的实际效果**：
  1. **已知目标几乎不再是瓶颈**：20 条已知-only 仅 627 字节；大多数“看星星”列表可以完整进 QR。
  2. **自定义目标是主要约束**：单条约 115 字节，3 条连同固定开销约 504 字节；第 4 条会把已知目标挤到只剩 3 条左右，或直接超预算。因此默认上限 3 条，超出的自定义目标走 JSON。
  3. QR 可能仍是**部分列表**（尤其自定义目标多时）；分享卡必须显示“二维码含 N / 共 M 条（自定义目标 ≤3）”，否则用户会以为导入的是完整记录。
  4. 20 已知 + 3 自定义约 970 字节，292 px 会过密；要完整装下需 384/512 px 或 LEVEL_L，牺牲题图留白/鲁棒性，不能“既要完整又要小”。
  5. 二维码过密时，聊天软件二次压缩、屏幕反光或拍摄距离都会让扫码失败；失败回退只能提示“用 JSON 导出”，不能悄悄给不完整数据。
  6. 截断必须是对象级；字符串截断会产生非法 JSON，桌面导入直接失败。
- **超限截断**：按对象级截断，不是字符串截断。构造顺序：
  1. 主目标（hero）优先；若 hero 是自定义目标，占用 1 个自定义名额；
  2. 其余自定义目标按已观测时间升序，最多 `QR_MAX_CUSTOM_TARGETS = 3` 条；
  3. 剩余预算装已知目标（按已观测时间升序）；
  4. 仍超预算时从尾部丢弃已知目标（不丢已放入的自定义目标，除非连 hero + 3 自定义都超预算，此时按自定义时间从后往前丢非 hero 项）。
  最后重新 `JSON.stringify`；永远不要切断 JSON 字符串。分享卡 QR 区下方显示「二维码含 N / 共 M 条（自定义目标 ≤3）· 完整请导出 JSON」（`obs_qr_partial` 整句包含后缀）。
- **降级**：QR 生成失败 → 白瓦片替换为 `SC_SURFACE` 占位 + `obs_share_qr_failed`，不阻塞整图导出；QR 内容超预算时使用截断文案，不把整图标记为失败。
- **应用下载小二维码**：二维码区右列底部另生成一个 **146×146** 的应用市场下载码，内容为 `APPGALLERY_APP_URL`（`https://appgallery.huawei.com/app/detail?id=com.joinother.skyinstrument`，与「关于」面板同源）；衬底 160×160 + 玻璃框 184×184（单边 7px），同样走 `normalizeQrToSymbol`；旁注“扫码下载 App / 华为应用市场”。生成失败或 `OFFLINE_APPGALLERY_BUILD=true` 时只隐藏该行，不影响导入码与整图。
- **扫码导入**：`···` 菜单「导入观测列表」与列表页可见的「导入」按钮都先弹出来源单（文件 / 扫码 / 取消）。扫码走 `@kit.ScanKit` 的 `scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE] })`，读取 `originalValue` 后与文件导入共用 `parseObservingImportText` + `mergeImportedRecords`（策略仍为替换/合并）。运行时申请 `ohos.permission.CAMERA`，拒绝时提示 `obs_import_permission_denied`；取消扫码错误码 `1000500002` 静默处理为 `obs_import_scan_cancelled`。`module.json5` 已登记 CAMERA 权限与用途说明，隐私政策 v2.4 同步补充相机扫码条款。

### 8.9 构图版型

分享图的**构图、分层/分区、字号、配色、降级形态**全部以 [observing-list-share-template.html](observing-list-share-template.html) 描述（v2.3.1「无边界 · 题图全出血」版型，2026-10-10 按用户反馈重构；2026-10-24 修正 T2 区宽、QR 320/304、时间文案与 token 一致性；2026-12-05 画布拉长到 1080×2160、字号整体上调、T1 改 app 图标、summary 独立成行、QR 区加玻璃框与下载小码；2026-12-06 v2.3 大码 292/衬底 320/玻璃框 360、小码 146/160/184、单边 14/7px、剔除 QR 内黑框、模拟时间徽标；2026-12-06 代码走查同步为 v2.3.1）。要点：

- **无边界设计**：主目标题图（§8.7 四级优先级链）作为整卡底图**全出血**铺满 1080×2160（cover 中心裁切），无画框/药丸/圆角卡片；文字直接叠于题图。唯一保留的浅色块是二维码衬底（扫码对比度功能件），外层再包半透明玻璃框。
- **可读性 scrim**：顶部与底部两层固定深空渐变压暗（token 见 HTML），保证任意亮度题图上的白字对比；不随夜间模式变化。
- **构图**（L0 底图 → L1/L2 scrim → L3 内容层）：
  - 左上主标题 = 天体显示名；副标题 = 全格式记录时间 + 类型/星等/星座；“本次记录 N 条已观测”独立成行；下接地点行（城市/县名 · 海拔 N m · GPS 坐标，§7/§7.1）；
  - 右上角 App 图标（104×104，替代原竖排「观测记录」文字）；
  - 中部留白展示题图（flex ≥320px；1080×2160 下 B 满载时约 540–720px，见 HTML 高度预算）；
  - 底部信息栈 = 其他观测目标列表（表头 + ≤5 行 + 尾行）→ 二维码主行（**360×360 半透明玻璃框 + 320×320 冷白衬底 + 292×292 QR**，右列底部 **184×184 玻璃框 + 160×160 衬底 + 146×146 下载小码**）→ 基线（发丝线 + 生成行，不显示版本号）。
- **尺寸契约修正**：T2 可用宽度 = 1080 − 64×2 − 150 = **802px**（右上图标仍占 150px 侧栏，图标本体 104px 贴右）；内容层 padding = 上 56 / 右 64 / 下 48 / 左 64；底部 scrim 的 ArkTS `angle:180` stops `0.28/0.52/0.74/1` 与 CSS `0deg` 的 `0/26/48/72%` 等价（按 top→bottom 反转 stop），实现时逐 stop 对照。
- **占位说明**：HTML 中 `.qr-corner`/棋盘纹仅用于模拟 QR，**不是版型契约**；ArkTS 只放真实 QR `PixelMap`，不要叠加装饰方块。二维码本体必须保持不透明冷白（`#F4F8FD`）静区，半透明只用于外层玻璃框，避免星空透出降低扫码率。`.photo-bg` 的星点/星云辉光是题图占位；最终回退只使用 `SC_BG_TOP/MID/BOTTOM` 三段渐变。

实现时以该文件为**版型契约**：ArkTS `ObservingShareCard` 的分层/分区结构、比例与 token 值与 HTML 一致，差异仅字体渲染（HarmonyOS Sans vs 浏览器栈）允许 ±2% 视觉偏差。

---

## 9. 语义 CLI 命令

按 `DEVELOPMENT-MCP-WORKFLOW.md` 约定，先语义 CLI 后坐标自动化。新增命令（`QAbility.ets` `isUiCliCommand` 白名单 + 宿主处理 + `CLI.md` 登记）：

| 命令 | 侧 | payload | 语义 |
|---|---|---|---|
| `setObservingTab` | UI | `list` \| `tonight` | 切页签 |
| `setObservingTargetObserved` | UI | `key\|0` / `key\|1` / `key\|<epochMs>` | 标记 / 取消 / 指定时间标记 |
| `clearObservingTimestamps` | UI | 空 | 一键清空观测时间 |
| `addObservingCustomTarget` | UI | `name\|ra\|dec[\|mode]`，mode ∈ `j2000`(默认)/`date`/`hourangle`，ra/dec 为 §6.4 任意受支持格式 | 添加自定义目标 |
| `setObservingHero` | UI | `key`（空字符串 = 自动） | 指定分享主目标；对应 store `setHeroKey`，不是设置配图路径 |
| `setObservingNotes` | UI | `key\|notes`（第一个 `\|` 分割）或 JSON `{"key","notes"}` | 为任意记录设置/清除观测备注 |
| `getObservingListState` | UI | 空 | 读 AppStorage `stellariumObservingListState` |
| `exportObservingJson` | UI | 空 | 写缓存固定路径 `cacheDir/observing-share/observing-log.json`（**不弹 picker**）并回 path，供自动化断言 |
| `exportObservingShareCard` | UI | 空 | 渲染 PNG 到缓存固定路径（不弹分享面板）并回 path + 字节大小 |
| `convertCoords` | 桥（C++） | `mode\|v1\|v2`（§6.3） | 当年/时角 → J2000 换算 |

- **状态发布**：store 写操作后宿主发布 `stellariumObservingListState`（JSON：`activeTab`、`total`、`observedCount`、`records` 摘要数组（key/displayName/notes/observedAt/observedAtOffsetMinutes/observedJd/observedTimeMode/coordSource/magnitude/constellation）、`heroKey`）到 AppStorage——沿用 `stellariumSearchBrowserState` 模式。`observedTimeMode` 供 CLI 断言实时/模拟判定。
- **payload 转义**：`addObservingCustomTarget` 用 `|` 分隔 `name|ra|dec|mode`；名称中的 `|` 必须先拒绝或转义（建议同时支持 JSON payload 变体）。`exportObservingJson`/`exportObservingShareCard` 的固定缓存路径可覆盖写，但要在回包里带 `path` + `bytes`，便于自动化断言。
- **错误码**沿用 CLI.md 风格（`ok:false, error:'...'`）。

---

## 10. i18n 新增键（`capability/I18n.ets`，en/zh_CN 必填，其余回退 en）

```
obs_tab_tonight            今晚推荐 / Tonight's best
obs_mark                   标记 / Mark
obs_unmark                 撤销 / Unmark
obs_observed_at            记录于 / Logged at
obs_group_observed         已观测 (N) / Observed (N)
obs_add_target             添加目标 / Add target
obs_custom_title           自定义观测目标 / Custom target
obs_custom_name            名称 / Name
obs_custom_ra_j2000        赤经（时，0–24）/ RA (hours, 0–24)
obs_custom_ra_hourangle    时角（时，−12–+12）/ Hour angle (hours)
obs_custom_dec             赤纬（°，−90–+90）/ Dec (degrees)
obs_mode_j2000 / obs_mode_date / obs_mode_hourangle     J2000 / 当年 / 时角（Of date / Hour angle）
obs_custom_bad_ra / obs_custom_bad_dec                  赤经/赤纬格式或范围有误
obs_custom_goto_now        添加后居中 / Center after adding
obs_menu_copy              复制列表 / Copy list
obs_menu_export_json       导出 JSON / Export JSON
obs_menu_import_json       导入 JSON / Import JSON
obs_menu_save_image        保存分享图 / Save share image
obs_menu_clear_times       清空观测时间 / Clear logged times
obs_menu_clear_list        清空列表 / Clear list
obs_share                  分享 / Share
obs_share_need_observed    标记已观测后可分享 / Mark observations to share
obs_confirm_unmark         取消标记？原记录时间 HH:mm 将丢失
obs_confirm_clear_times    清空全部观测时间？列表保留。
obs_confirm_clear_list     清空观测列表？（沿用 i0302 语义，确认弹窗）
obs_confirm_import_replace / obs_confirm_import_merge    导入策略确认
obs_copied                 已复制 n 条
obs_exported / obs_imported / obs_share_failed          导出/导入/分享结果提示
obs_qr_partial             二维码含 N / 共 M 条（自定义目标 ≤K）· 完整请导出 JSON / QR contains N of M (custom targets ≤K) · export JSON for the full list
obs_share_date_range       记录范围 / Logged range
obs_set_hero               设为分享主图 / Set as share highlight
obs_menu_notes / obs_notes_title   观测备注 / Observing notes（行菜单与编辑器标题）
obs_notes_save / obs_notes_clear   保存备注 / 清除备注（编辑器按钮）
obs_record_coords          记录实际坐标 / Record actual coordinates
obs_pick_image / obs_remove_image   更换配图 / 移除配图
obs_location_unknown       未知地点 / Unknown location
obs_location_gps_suffix    （GPS） / (GPS)（GPS 来源的地点名后缀，§7）
obs_convert_unavailable    坐标换算需要引擎支持（j2000 模式不受影响）
obs_share_title            观测记录 / Observing log（旧版右上竖排标签；v2.2 改为 App 图标）
obs_share_list_header      其他观测目标 / Other observations（B 区表头左）
obs_share_list_col_time    记录时间 / Logged at（B 区表头右）
obs_share_list_more        …另有 N 条未展示 / …N more not shown（B 区尾行）
obs_share_count            本次记录 N 条已观测 / N logged this session（T 区独立成行）
obs_share_qr_hint          扫码导入观测列表 / Scan to import the list（QR 区行 1）
obs_share_qr_sub           Stellarium 桌面版 · 观测列表兼容 / Works with Stellarium desktop（QR 区行 2）
obs_share_download_title   扫码下载 App / Download the app（小 QR 旁行 1）
obs_share_download_sub     华为应用市场 / Huawei AppGallery（小 QR 旁行 2）
obs_share_only_hero        本次仅记录主目标 / Only the highlight was logged this time（B 区空形态）
obs_share_qr_failed        二维码生成失败，请使用 JSON 导出（QR 失败占位，S4 形态）
obs_share_footer           由 Stellarium for HarmonyOS 生成 / Made with Stellarium for HarmonyOS（旧版兼容，不再用于页脚）
obs_share_generated_by     %1 生成 / %1 · Generated（B 区基线；%1 = about_app_name，随「关于」面板同源）
obs_time_simulated_short   模拟 / Simulated（B2 行时间前徽标）
obs_share_simulated_suffix · 模拟时间 / · Simulated time（T3 主目标时间后缀）
obs_import                 导入 / Import（列表面板可见按钮）
obs_import_source_title    导入观测记录 / Import observing log
obs_import_source_file     从文件导入 / Import from file
obs_import_source_scan     相机扫码导入 / Scan with camera
obs_import_permission_denied  需要相机权限才能扫码 / Camera permission is required to scan
obs_import_scan_failed     扫码失败，请重试或改用文件导入 / Scan failed; retry or import a file
obs_import_scan_cancelled  已取消扫码 / Scan cancelled
```

> 分享图相关键（`obs_share_*`）的落位与文案以版型 HTML（§8.9）的 i18n 登记为准。

---

## 11. 契约锚点（`.id()`，实施时 `check-ohos-ui-contract.mjs --update` 重建）

| 类型 | id |
|---|---|
| 静态 | `obs-tab-list`、`obs-tab-tonight`、`obs-add-target`、`obs-share`、`obs-import`、`obs-import-source-file/-scan/-cancel`、`obs-import-merge/-replace`、`obs-notes-input/-save/-clear/-cancel`、`obs-menu`（+ 菜单内 `obs-menu-*` 六项）、表单 `obs-custom-name/-ra/-dec/-mode-j2000/-mode-date/-mode-hourangle/-notes/-submit`、`observing-share-card`（宿主隐藏快照卡） |
| 动态前缀 | `obs-row-`（key 清洗：非 `[A-Za-z0-9_-]` → `_`）、`obs-mark-`、`obs-jump-observed-`、`obs-rowmenu-`、`obs-rowmenu-remove-` |

既有锚点不删除（`panel-close`、`panel-header-*` 等由壳层继续提供）。

动态 id 的 `key` 清洗（非 `[A-Za-z0-9_-]` → `_`）可能碰撞（如 `M 31` 与 `M-31` 都变 `M_31`）；必须追加短 hash（如 `obs-row-M_31-a1b2`）或用数组索引保证唯一。`obs-rowmenu-` 对应 §4.2 的可见 `···` 按钮，不是长按专属。

---

## 12. 实施切片

| 片 | 内容 | 主要文件 |
|---|---|---|
| **S0 可行性 spike** | `componentSnapshot.get` vs `createFromBuilder`（隐藏卡 1080×2160，含图片/PixelMap）；`generateBarcode` 真实 15/20 已知-only 与 8 已知+3 自定义 payload 测 `LEVEL_M/L`、304/384/512 px 扫码成功率；`PhotoViewPicker` 选图/拷贝/解码；结论回写 §8.6/§8.8/§8.9 | 临时 demo 组件、`ScanKit`、`ImageKit`、`photoAccessHelper`；不改业务代码 |
| **S1 数据与页签** | `ObservingTargetRecord` + store 升级迁移 + 双页签重构 + 标记交互 + 分组 + 复制/清空时间 + 兼容只读 API + CLI（tab/observed/clearTimes/state） + i18n + 契约 | `StellariumTypes.ets`、`skycult.ets`（parse 升级）、`ObservingListStore.ets`、`ObservingPanel.ets`、`ObjectPanel.ets`、`ConfigFallbackPanel.ets`、宿主接线（所有 `observingList` 读写点）、`QAbility.ets` |
| **S2 自定义目标** | `common/derive/coords.ets`（解析提取扩展）+ 表单 + `convertCoords` 桥命令（C++，**LST 弧度→小时**）+ `ObservingListController` + 坐标覆盖 + `gotoRADec|0` 跳转（先清选中）+ CLI（addCustom） | `coords.ets`、`ObservingPanel.ets`（表单）、`ObservingListController.ets`（新）、`StelMainView.cpp`、`hello.cpp`（若目录需登记） |
| **S3 导出导入** | JSON schema（桌面 2.1）+ 导出/导入 + 桌面兼容块 + 字段映射 + `nearestCityName`（81,903 行 + 缓存）+ **GPS 逆地理编码（仅 `source='gps'`，§7.1，经 `LocationPort`，登记 NETWORK-INVENTORY + 用户可见说明）** + CLI（exportJson）+ `CLI.md` 登记 | `ObservingListController.ets`、`location.ets`、`ObservingPanel.ets`（菜单）、`CLI.md` |
| **S4 分享图** | `ObservingShareCard` + `ObservingSharePort`（pick/capture/QR/pack/share）+ `resolveObjectTexturePath` 提取（designation/catalogId）+ hero 上传/选择 + QR（ScanKit）+ `componentSnapshot` 管线 + 分享/保存 + CLI（shareCard/setHero）+ 版型 HTML 对照走查 | `ObservingShareCard.ets`（新，建议 `panels/share/`）、`ObservingSharePort.ets`（新，宿主实现）、`ObjectInspectorMediaController.ets`（提取）、宿主（隐藏挂载 + 适配器）、`module.json5`（CAMERA，用于扫码导入）、媒体资源 fallback 图 |

每片独立可交付：build + 契约 + 真机冒烟 + CHANGELOG。

> **实施状态（2026-12-06）：** S1–S4 已落地并真机验收；v2.3.1 修复二维码内黑框、自然卫星误判与地平线下卫星轨迹。2026-12-05 版式升级为 1080×2160（字体上调、右上图标、summary 独立行、双二维码与海拔行），产物 1080×2160、M31/ISS 目标中心 y≈799、ISS 准星与过境轨迹可见、大/小 QR 在 PNG 与 JPEG 80% 后均可解码。2026-12-06 代码走查补充 §15 实现架构与 §16 风险/优化清单；`scripts/test-ohos-observing-list.mjs` 11/11。系统分享面板、GPS 断网回退仍需单独回归。

---

## 13. 验证清单

| # | 项 | 手段 |
|---|---|---|
| 1 | 旧数据迁移：预置旧格式 `["M 31","Saturn"]` 启动 → 列表正确、重写为新格式、再启动稳定 | 真机（预置 preferences）+ `getObservingListState` |
| 2 | 页签切换 / 默认页签 / 计数 | 语义 CLI `setObservingTab` + `getObservingListState` |
| 3 | 标记→时间戳→撤销（含确认）→分组沉浮 | CLI `setObservingTargetObserved` + 真机走查 |
| 4 | 自定义目标三模式：`5h35m17s`/`5:35:17`/`5.588` 解析；用同一已知天体的 J2000 与 of-date 坐标分别输入，`date`/`hourangle` 经 `convertCoords` 的输出应与该天体 J2000 一致（< 1′）；`hourangle` 另用“已知星过中天 HA=0”验证 LST 弧度→小时换算 | CLI + 桥回读 |
| 5 | 自定义目标跳转不劫持选中（`|0`）且先清除旧选中 | 真机 + `getSelectedObjectInfo` |
| 6 | 已知目标坐标覆盖后导出为 CustomObject 块（`hasManualCoords` 判定，不用 `dec=-1`） | 导出 JSON 断言 |
| 7 | 导出 JSON → 桌面 Stellarium ObsList 导入可解析：`version:"2.1"`、`creation date`/`last edit`、`sorting:""` 保持顺序、`designation` 查找、`magnitude`/`constellation` 显示、CustomObject 落位 | 桌面端手工验证（登记为人工项） |
| 8 | 二维码：`scanType/level/width` 参数正确；扫码解码后的 JSON 与 `stellariumCompatible` **语义相等**（不比较字节）；304 px + `LEVEL_M` + 700 字节下：20 已知-only（627 B/619 chars）、15 已知-only（511 B/503 chars）、8 已知+3 自定义（693 B/637 chars）可扫；第 4 个自定义目标被排除且文案显示“自定义 ≤3”；20 已知+3 自定义（970 B）触发截断且仍是合法 JSON；桌面导入能按 designation 解析已知、按 ra/dec 落位自定义 | 手机相机/微信扫码 + CLI `exportObservingShareCard` 产物比对 + 桌面 ObsList 导入 |
| 9 | 分享图：`getUIContext().getComponentSnapshot().get(id,{waitUntilRenderFinished:true})` 产物非空、1080×2160、题图全出血底图 + 顶部信息簇 / 右上 App 图标 / 底部信息栈（列表 · 双 QR · 基线）齐全；summary 独立成行、地点行含海拔；下载小码内容为 `APPGALLERY_APP_URL`，导入码内容与 §8.8 语义相等；PNG 与 JPEG 80% 压缩后两码均可解码；**隐藏卡不闪现、不拦截触摸**；图片预加载完成；无贴图降级（fallback 底图 / 最终渐变）形态；极端亮图上 scrim 可读性；英文版式与长名称省略 | CLI `exportObservingShareCard` + 真机走查（版型 HTML 对照）+ 本地 QR 解码 |
| 10 | 地点：城市列表定位名 / **GPS 来源县一级名（逆地理编码，显示「县名（GPS）」）** / GPS 离线或不支持（`isGeocoderAvailable()===false`）时回退本地库 / `named`·`map` 走本地库（南京 ±0.5° 命中）/ 非地球只显示引擎名；首次 GPS 反查有用户可见说明；全表扫描/缓存耗时可接受 | 真机 + `getObserverInfo` + 断网回归 |
| 13 | 时间：记录时区偏移、跨午夜、跨年、设备时区变化后显示稳定；分享图 B 区带 `MM-dd`；“本次记录”不误写“当晚” | CLI + 修改设备时区/时间 + 真机走查 |
| 14 | store 改型：`ObjectPanel`、`ConfigFallbackPanel`、宿主所有 `observingList` 读取点编译通过、行为不退化；旧 `string[]` 启动迁移到 `{version,records,heroKey}` | 构建 + 模拟器 + 真机 |
| 15 | 导入：纯桌面 `.sol`/`.ol`/`.json`、我们的 `records` 文件、custom key 冲突重映射、未知 `formatVersion`、sandbox 路径忽略 | CLI + 手工文件 |
| 16 | 分享图用户配图：中文/带斜杠 key、超大图、EXIF 旋转、替换/删除后文件清理 | 真机 |
| 11 | UI-only 模拟器（无引擎）：j2000 自定义目标可用、date/hourangle 提示降级、标记/导出/分享图正常 | 模拟器冒烟 |
| 12 | 契约 `check-ohos-ui-contract.mjs` 全绿（`--update` 重建后） | 脚本 |

---

## 14. 风险与对策

| 风险 | 对策 |
|---|---|
| `componentSnapshot` 对隐藏/屏幕外组件快照不可靠 | 用已挂载组件 `get(id,{waitUntilRenderFinished:true})`，S0 对比 `createFromBuilder`；备选 `OffscreenCanvas` 手绘同版型；隐藏卡用 `position` 出屏 + `hitTestBehavior(None)`，不用 `Visibility.None`/`opacity(0)` |
| 题图过亮/过暗导致叠字对比不足 | 版型契约固定双 scrim（顶 0.78→0 / 底 0→0.97 深空黑蓝）+ 主标题纯白 + 次级文字 ≥0.72 白；极端亮图随验证项 9 真机回归 |
| QR 超限（自定义目标多/列表长） | 已知目标只写 `designation`（约 25 B/条）；自定义目标约 115 B/条（3 条+固定开销约 504 B）且默认上限 3 条。700 B 下可装约 20 已知-only 或 8 已知+3 自定义；20+3 约 970 B 会截断。§8.8 对象级截断 + “自定义 ≤3”提示；完整数据走 JSON；S0 实测 700 B vs 512-char 建议 |
| QR API 参数/纠错级别写错 | 使用 `scanType: scanCore.ScanType.QR_CODE`、`level: LEVEL_M`；`level` 默认 H，不能按 L 估算；`createBarcode` 返回 Promise |
| `getLocalSiderealTime` 返回弧度 | §6.3 必须 `* 12 / π`；真机用已知星过中天 HA=0 回归 |
| 旧格式迁移丢数据 | `parseObservingRecords` 对未知元素**跳过不报错**并 hilog；迁移写回前原值保留在内存直至成功 flush；数组/对象两种格式都接受 |
| 记录模型缺少分享/导出元数据 | §3.1 增加 `objectType/objectTypeI18n/magnitude/constellation/designation/catalogId`；未知值用安全哨兵，不伪造 |
| 桌面 schema 不匹配 | 按 §8.2 字段映射、`version:"2.1"`、`sorting:""`、`creation date`/`last edit`；桌面真机导入回归 |
| store 改型遗漏消费者 | S1 明列 `ObjectPanel`/`ConfigFallbackPanel`/宿主所有 `observingList` 读写点；先加 `hasTarget/targetNames` 兼容 API |
| 时区/“当晚”语义错误 | 记录 `observedAtOffsetMinutes`/`observedTimeZone`；分享图用“本次记录”+ 带日期时间；跨日/跨年验证 |
| 分享图在低端机渲染耗时 | 单次快照 ≤ 目标 800ms；「分享」按钮点击即出 `screenshot_preparing` 同款提示，防重复点击；图片预解码到 1080×2160 以内 |

### 14.1 平台 API 依据

- **ComponentSnapshot**：已挂载组件用 `getUIContext().getComponentSnapshot().get(id, options)`；未挂载/离屏用 `createFromBuilder`（API 12+）或 `createFromComponent`（API 18+）；`get(id)` 只查已挂载组件，`Visibility.Hidden`/`opacity(0)` 可能截出透明图；`waitUntilRenderFinished` 建议开启，`PixelMap` 用完释放。参考：[ComponentSnapshot 指南](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-uicontext-component-snapshot)、[API 参考](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-arkui-componentsnapshot)。
- **generateBarcode**：`scanType: scanCore.ScanType.QR_CODE`；`level` 默认 `LEVEL_H`；文本建议 ≤ 512 字符；字节数组上限 `LEVEL_H` 1,024 / `LEVEL_L/M` 2,048；`width/height` 200–4096；返回 `Promise<PixelMap>`。参考：[Scan Kit generateBarcode](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/scan-generatebarcode)。
- **桌面 ObsList**：`src/gui/ObsListDialog.cpp` 的 `FILE_VERSION="2.1"`、`prepareCurrentList`、`importListButtonPressed`、`KEY_*` 常量；导入按 `designation` 查找，`sorting` 非空会重排。

---

## 15. 实现架构（2026-12-06 代码走查）

### 15.1 代码地图

| 层 | 文件 | 职责 |
|---|---|---|
| 数据模型 | `common/types/StellariumTypes.ets` | `ObservingTargetRecord`、`ObservingLocationSnapshot` |
| 纯函数 | `common/derive/observing.ets` | 时间格式化、有效时间排序、锚点后缀、主图艺术图资源名 |
| 纯函数 | `common/derive/observingExport.ets` | JSON/桌面兼容块、导入逆映射、复制文本、QR 内容与对象级截断 |
| 纯函数 | `common/derive/location.ets` | 本地城市库反查（0.01° 缓存） |
| 纯函数 | `common/derive/coords.ets` | RA/Dec/HMS/DMS 解析与格式化 |
| store | `state/ObservingListStore.ets` | `records`/`heroKey`/`heroImagePath` 持久化、迁移、配图清理 |
| 视图模型 | `state/ObservingShareStore.ets` | 分享卡文本、`rows`、QR/PixelMap、降级标志（`@Observed`） |
| 端口 | `bridge/ObservingSharePort.ets` | 选图、解码、QR、快照、PNG、分享/另存、文件清理 |
| 宿主适配 | `pages/MainWindowNativeNode.ets` `HostObservingSharePort` | PhotoViewPicker、ImageKit、ScanKit、`componentSnapshot`、PlatformPort/MediaPort |
| 宿主编排 | `pages/MainWindowNativeNode.ets` `renderObservingShareCard()` 等 | hero 选择、native 捕获、素材回退、地点快照、模型装配、QR、快照、出口 |
| 卡片 | `panels/share/ObservingShareCard.ets` | 1080×2160 纯展示 `@Component`，`@ObjectLink` 消费模型 |
| 原生 | `src/StelMainView.cpp` `captureOhosSkyHero()` | 离屏 FBO 天区渲染、显示状态保存/恢复、点状目标准星 |
| 版型契约 | `specs/observing-list-share-template.html` | 构图、字号、尺寸、token 的可视化契约 |

### 15.2 分享图数据流

```text
ObservingListStore.records
  → 宿主筛选已观测记录 + 选 hero
  → captureObservingHero（native：记录时刻/坐标/FOV/中心比例/卫星标记）
      ├─ 成功：PNG → HostObservingSharePort.decodeImage → PixelMap
      └─ 失败/超时：用户配图 → 行星艺术图 → DSO 贴图 → fallback 资源 → 渐变
  → resolveObservingLocation（getObserverInfo + GPS 逆地理编码/本地城市库）
  → ObservingShareCardModel（标题、时间、元信息、地点、rows、overflow）
  → buildObservingQrContent（纯函数，700B 预算/自定义 ≤3/对象级截断）
      → ScanKit generateBarcode → normalizeQrToSymbol → QR PixelMap
      → 应用市场下载小码（146px，可失败隐藏）
  → 隐藏 ObservingShareCard（id='observing-share-card'）
  → componentSnapshot.get(id,{waitUntilRenderFinished:true}) → PNG
  → PlatformPort.shareFile（分享）或 MediaPort.saveFileAs（保存）
```

### 15.3 架构评价

**成立的部分：**

- 纯函数（排序、时间格式、JSON/QR、地点名）与 UI/NAPI 分离，`scripts/test-ohos-observing-list.mjs` 可在主机直接测试。
- `ObservingSharePort` 把 picker/ImageKit/ScanKit/快照/文件能力收在宿主，卡片只做展示，符合端口边界。
- 原生捕获用 `RestoreGuard` 保存/恢复时间、视角、FOV、投影、选中对象、卫星 flags 与全部显示开关；异常返回也能恢复。
- 降级链完整：用户配图/引擎天图/行星艺术图/DSO 贴图/fallback/渐变，QR 失败也有占位。
- QR 归一化处理了真机 ScanKit 的蓝模块+黑底/静区模块色问题，并保留白色衬底。

**架构债与薄弱点：**

- **编排已收敛（2026-12-06）**：分享管线约 470 行已迁入 `capability/ObservingShareController.ets`，宿主只保留 `HostObservingSharePort`、HostHooks 与快照卡挂载；fake port 单测覆盖成功/QR 失败/无记录/素材兜底/重入。
- **顺序有两套实现**：宿主按真实 `observedAt` 排序/选 hero，纯函数 `orderedObservingRecords()` 按有效时间（模拟记录用 `observedJd`）；QR 与分享卡可能不一致（见 §16.1）。
- **导入缺少引擎解析**：桌面 `designation` 未回引擎解析，已知目标可能重复/元数据缺失（见 §16.3）。
- **native 捕获无互斥（A4 已修）**：已改为请求级 `requestId`、独立输出文件、结果表/运行集合与 capture-only 原子互斥；捕获移到 Qt 命令泵执行，不再在 ArkTS 业务线程阻塞（见 §16.1.4/§16.2.10）。

### 15.4 建议的目标架构与迁移顺序

**原则：不要一次性搬空宿主。** 先把领域逻辑收敛成纯函数，再用仓库已有的 `Controller + Port + HostHooks` 模式抽取分享控制器；每一片都能独立构建、真机验证、单独提交。

**目标结构：**

- `common/derive/observingShare.ets`（新，纯函数）：`selectObservingShareHero(records, heroKey)`、`buildObservingShareRows(records, hero)`、`buildObservingShareViewModel(...)`；主目标、行序、QR 共用 `observedEffectiveEpoch()`，消除宿主/纯函数两套排序。
- `capability/ObservingShareController.ets`（新）：持有 render token、`rendering` 标志、35s 看门狗，编排“捕获→素材回退→地点→模型→QR→快照→PNG→分享/保存”；依赖 `ObservingSharePort`、`ObservingListStore`（读）、`ObservingShareCardModel`（写）与 `ObservingShareHostHooks`（发布 CLI 状态、`flashHint`、挂载/卸载隐藏卡）。
- `bridge/ObservingSharePort.ets`：增加 `captureSkyHero(requestId, payload): Promise<SkyHeroCapture>`（封装 native 命令与 pending 轮询），媒体/QR/快照/分享/保存方法保持；如接口继续膨胀，再拆出 `ObservingSkyCapturePort`。
- `capability/ObservingListController.ets`：增加 `resolveImportedRecords(records, onDone)`，用 `CommandPort` 对桌面 `designation` 做引擎解析；导入与分享两个域分开。
- `pages/MainWindowNativeNode.ets`：只保留 `HostObservingSharePort`、HostHooks 实现、卡片挂载与状态 sink；删除 `renderObservingShareCard`/`fillObservingShareModel`/`captureObservingSkyHero`/`renderObservingHeroFromAssets` 等约 450 行编排。

**迁移切片（按风险从低到高）：**

1. **纯逻辑统一（不改结构，已完成 2026-12-06）**：宿主选择 hero/rows 改用 `observedRecordsSorted()`/`observedEffectiveEpoch()`；`qrKnownObject()` 处理手动坐标。补“实时较晚 + 模拟较早”和“已知目标手动坐标 QR 往返”测试。对应 §16.1.1/§16.1.2。
2. **纯视图模型抽取（已完成 2026-12-06）**：新增 `buildObservingShareViewModel()`，宿主只把结果赋给 `ObservingShareCardModel`；真机分享冒烟。此片为控制器铺路，不改变行为。
3. **Controller 抽取（已完成 2026-12-06）**：建立 `ObservingShareController` 与 fake port 测试（成功/QR 失败/超时/无观测记录），宿主删除编排代码，只留 hooks；真机 A/B 分享、保存、CLI 导出。
4. **导入解析（已完成 2026-12-06）**：`ObservingListController.resolveImportedRecords()`；导入改异步 busy 状态；验证 `M 31` 与本地 `Andromeda Galaxy` 合并、元数据补齐。
5. **Native/生命周期（已完成）**：`captureSkyHero` 已增加 `requestId`、独立文件名、native 互斥与 Qt 命令泵异步执行（2026-12-06）；隐藏卡按需挂载已完成；平板/折叠屏、低端机耗时仍待真机矩阵。冷启动期间并发导出仍应避免与原生启动阻塞叠加（见 KNOWN-ISSUES 启动 AppFreeze 条目）。

**不建议：**

- 不抽通用 `ShareFramework`/“弹窗基类”式抽象；分享只有一条领域管线，过度泛化会把 QR/JSON/图片/系统分享耦在一起。
- 不把 `UIContext`/`componentSnapshot`/`fileIo`/ScanKit 放进 controller；它们属于 `ObservingSharePort` 的宿主实现。
- 不把 QR/JSON/排序等纯逻辑搬进 controller；controller 只做流程与状态机，纯函数继续留在 `common/derive`。
- 不为“未来可能的多分享类型”提前拆多个 port；先让 `ObservingSharePort` 稳定，再按实际调用方拆分。

---

## 16. 走查发现与优化清单

> 级别按“用户可见错误/数据丢失 > 稳定性/扫描可靠性 > 清理项”划分。行号以 2026-12-06 工作区为准，后续改动可能漂移，定位以函数名为准。

### 16.0 执行进度（2026-12-06）

> 行前缀 `已修` / `部分` 表示代码与本文档已同步；未加前缀的行仍是开放项。

| 方案切片（§15.4） | 覆盖条目 | 状态 | 提交 / 说明 |
|---|---|---|---|
| 1. 纯逻辑统一 | 16.1.1、16.1.2 | 已修 | `f56b9f7763`；宿主统一走 `selectObservingShareTargets()`；QR 已知目标手动坐标走 `qrCustomObject()`；单测覆盖 |
| 2. 纯视图模型抽取 | §15.4-2 | 已修 | 新增 `common/derive/observingShare.ets`；宿主只赋值视图模型；单测覆盖 |
| 3. Controller 抽取 | §15.4-3、16.3.6 | 已修 | 新增 `capability/ObservingShareController.ets`；宿主只留端口/HostHooks/快照卡；fake port 单测 5/5 |
| 4. 导入解析 | 16.1.3、16.3.1 | 已修 | `d7cf8b9c5d`；逐条 `listMatchingObjects` 解析并按 key 去重 |
| 5. Native/生命周期 | 16.1.4、16.1.6、16.2.9、16.2.10 | 已修 | `274ae85482` + 后续提交；请求级文件、Qt 命令泵异步、互斥、8×20ms 预热、非卫星隐藏轨道线；隐藏卡仅渲染期间挂载 |
| 附加：P1/P2/P3 清单 | 16.1.5、16.2.1–16.2.8、16.3.2–16.3.5 | 已修 | 逆地理超时、QR 静区模块数/归一化失败占位/超预算兜底、卫星类型引擎兜底、失败文案、类型本地化、行名收缩、titleText 清理、缓存保留 10 个、分享标题/过滤器 i18n；详见 CHANGELOG |

**统计：** §16 共 22 项全部已修（P0 5/5、P1 4/4、P2 7/7、P3 6/6）。

**真机验收（2026-12-06）：** 16.2.2/16.2.4/16.2.8/16.2.9 已在 192.168.3.95:36717 通过：二维码大码/小码及 JPEG 80% 重压缩后可解码；自定义目标分享图中心准星可见；自定义类型显示「自定义」；分享完成后隐藏卡不在 UI 树。启动 AppFreeze 由协作式让出修复（见 KNOWN-ISSUES）。

### 16.1 高风险

| # | 位置 | 问题 | 触发场景/影响 | 建议 |
|---|---|---|---|---|
| 16.1.1（A1 已修） | `MainWindowNativeNode.renderObservingShareCard()`（`observed.filter(...).sort((a,b)=>a.observedAt-b.observedAt)`）与 `fillObservingShareModel()` | 分享卡 hero/rows 按真实 `observedAt` 排序，而 QR 与列表使用 `orderedObservingRecords()` 的有效时间（模拟记录用 `observedJd`） | 22:00 实时记录 + 20:00 模拟记录：分享主图/行序选 22:00，QR/列表却把 20:00 排前；与 `CLI.md` “最早有效观测时间”不符 | 宿主改用 `observedRecordsSorted()`/`observedEffectiveEpoch()`；hero 默认取排序后第一条；补“实时较晚 + 模拟较早”的单测 |
| 16.1.2（A1 已修） | `common/derive/observingExport.ets` `qrKnownObject()` / `buildObservingQrContent()` | 已知目标即使 `hasManualCoords=true`，QR 也只写 `designation`；桌面按目录号解析，丢失用户记录的实际坐标 | 土星/彗星等已知目标记录实际坐标后扫码导入，桌面得到星表坐标而非记录坐标；与 JSON 导出 `CustomObject` 行为不一致（R8） | `hasManualCoords` 时改走 `qrCustomObject()`（带 `type:'CustomObject'`、`ra/dec`、`name`），自定义名额照常计算；补 QR 往返测试 |
| 16.1.3（A3 已修） | `common/derive/observingExport.ets` `importDesktopObjects()` + `MainWindowNativeNode.applyObservingImportText()` | 桌面 `designation` 直接作为 `key/englishName`，未按 §8.3 调 `searchObject`/`findAndSelect` 解析为引擎对象 | 本地已有 `Andromeda Galaxy` 时导入 `M 31` 会产生两条记录；分享/QR 名称、类型、星等/星座可能为空；捕获依赖引擎按 designation 搜索 | 导入管线增加宿主侧解析（`listMatchingObjects`/`getObjectInfo`），成功时写入 `englishName/catalogId/objectType...`；解析失败再保留 designation |
| 16.1.4（A4 已修） | `src/StelMainView.cpp` `captureObservingHero()` 固定 `screenshot-export/observing-hero.png`；`MainWindowNativeNode.callNativeCommand()`（150×80ms≈12s）与 35s 看门狗 | native 捕获未做进程内互斥；ArkTS 超时放弃轮询后 native 仍可能运行，下一次分享会再次进入 native | 冷启动/低端机捕获 >12s，用户重试：两个捕获共享固定输出文件和引擎全局状态（时间/视角/图层/选中），恢复顺序可能互相覆盖 | 已改为请求级 `requestId` + 独立输出文件、结果表/运行集合互斥、Qt 命令泵异步捕获与 `busy` 终态；详见 §15.3 与 CHANGELOG A4 |
| 16.1.5（已修） | `MainWindowNativeNode.ets` 约 L13713-13717：`.position({ x: '2000px', y: 0 })` | 隐藏分享卡在 1280px 手机上位于屏外；在 2560px 平板/折叠屏上可能部分进入可视区 | 宽屏设备上卡片可能闪现、被用户看到，或快照区域受父层裁剪影响 | 使用与屏幕宽度无关的安全位置（如 `x:'100000px'`），或仅在 `observingShareRendering` 时挂载并在 `onAppear` 后截图；补平板/折叠屏走查 |
| 16.1.6（A4 已修） | `StelMainView.cpp` `captureOhosSkyHero()` 中 `satellites->setFlagOrbitLines(satellite ? true : savedSatOrbitLines)` | 非卫星目标捕获保留用户当前的卫星轨道线开关 | 用户平时开启卫星轨道线时，恒星/深空分享图会混入卫星轨迹，破坏“干净星空”构图 | 非卫星捕获强制 `setFlagOrbitLines(false)`，结束后恢复；卫星捕获保持 `true` |

### 16.2 中风险

| # | 位置 | 问题 | 触发场景/影响 | 建议 |
|---|---|---|---|---|
| 16.2.1（已修） | `MainWindowNativeNode.resolveObservingLocation()` 调用 `HostLocationPort.reverseGeocodeCountyName()`（`getAddressesFromLocation`） | 逆地理编码没有超时；Promise 不 settle 时只能等 35s 看门狗 | GPS 来源、首次分享/导出时网络/系统服务卡住，用户等待 35s 后失败，且不回退本地城市库 | `Promise.race` 加 3–5s 超时并回退 `nearestCityName`；与 §7.1 的失败回退一致 |
| 16.2.2（已修） | `ObservingShareCard` QR 衬底（292/320、146/160）与 §8.8 静区 | 14/7px 是固定像素，不保证 4 个模块；低版本 QR（模块大）时静区不足 | 小列表/下载码在低版本 QR 下静区偏窄，社交压缩、屏幕反光或拍摄距离稍大时扫码率下降 | 按符号模块数计算 ≥4 模块静区（或增大衬底、缩小符号）；真机覆盖低/中/高密度 QR 与 JPEG 80% |
| 16.2.3（已修） | `HostObservingSharePort.normalizeQrToSymbol()` 失败分支 `return raw` | 归一化失败时直接返回 ScanKit 原始位图（可能蓝模块+黑底/黑框） | 特定设备/格式下用户再次看到黑边，且该二维码可能无法被灰度相机识别 | 失败时不要回退原始位图；将 `qrFailed` 置 true 显示占位，或返回明确的白色衬底版本 |
| 16.2.4（已修） | `StelMainView.cpp` `pointLike = target && ...`；`captureObservingSkyHero()` 在 `target` 为空时只按 RA/Dec 取景 | 自定义目标/已知目标手动坐标没有引擎对象，`target` 为 null，不画准星 | 分享图只知道天区、不知道具体目标位置；用户难以确认记录点 | 在无 target 但有 RA/Dec 时按 `viewDir` 投影位置绘制同一准星；保留 12px 点状判据 |
| 16.2.5（已修） | `MainWindowNativeNode.captureObservingSkyHero()` 的 `satellite` 判定仅看 `objectType/objectTypeI18n` 快照 | 导入或旧记录可能没有“人造”类型快照；英文类型可能是 `Satellite` 而非 `Artificial` | 卫星被按普通目标取景（没有 30° FOV、没有轨道线、没有 forceVisibleOrbit） | 先按 `objectType` 判定，再用引擎 `getObjectInfo` 的类型/名称兜底；或把 `satellite` 作为记录元数据在导入/加入时固化 |
| 16.2.6（已修） | `common/derive/observingExport.ets` `buildObservingQrContent()` 尾部循环 | 若 hero 单条（含长名称/坐标）已超 700B，循环无法再删，函数仍返回超预算内容 | 极端长名称/异常导入数据生成过密 QR，扫码失败且 `truncated` 可能为 false/true 不准确 | 加最终兜底：超预算时返回空 objects 或仅最小 hero 的合法 JSON，并置 `truncated=true`；补边界测试 |
| 16.2.7（已修） | `ObservingShareCard.qrBlock()` 与 `continueObservingShare()` | `qrFailed=true` 时仍显示 `qrPartialText`（“二维码含 N/共 M 条…”） | 二维码失败占位与“二维码含 N 条”提示同时出现，语义矛盾 | `qrFailed` 时隐藏 `qrPartialText`，只显示失败提示与 JSON 导出建议 |
| 16.2.8（已修） | `MainWindowNativeNode.fillObservingShareModel()` 优先使用 `objectTypeI18n` 快照 | 记录加入时的语言快照在切换语言后不更新 | 中文加入、英文分享的卡片显示中文类型（名称快照同理，属既有设计） | 类型用 `I18n.objectType(objectType)` 按当前语言渲染；名称保留快照并在文档中说明 |
| 16.2.9（已修） | `MainWindowNativeNode.ets` 根 Stack 常驻 1080×2160 `ObservingShareCard` | 卡片即使不分享也参与布局/合成，含两层全屏渐变、文本与图标 | 低端机启动/常驻渲染开销；宽屏设备还有 §16.1.5 的可见性风险 | 仅在分享渲染期间挂载（渲染前 setState，`onAppear` 后 nextFrame 截图），或评估 `createFromBuilder`；用帧率/内存对比验证 |
| 16.2.10（A4 已修） | `StelMainView.cpp` `captureOhosSkyHero()` 24 帧预热（每帧 `msleep(40)`） | 至少约 1s 的渲染线程占用，冷启动/低端机更久；期间 UI 可能冻结 | 用户点分享后星图卡住，提示可能来不及显示；与“单次快照 ≤800ms”目标不符 | 已降为 8×20ms 并移到 Qt 命令泵异步执行；真机捕获回包约 2.0s，待低端机/平板复测自适应预热 |

### 16.3 低风险/清理项

| # | 位置 | 问题 | 建议 |
|---|---|---|---|
| 16.3.1（A3 已修） | `importDesktopObjects()` / `applyObservingImportText()` | 导入列表内部不按 key 去重；`replaceAll` 可暂时写入重复 key（下次启动 `parseObservingRecords` 才去重） | 导入后按 key 去重并计数 `skipped` |
| 16.3.2（已修） | `ObservingShareCard.recordRow()` | 名称 `Text` 未设 `flexShrink/layoutWeight`，超长名称可能挤压元信息/时间 | 名称设 `layoutWeight(1)` 或 `flexShrink(1)`，时间保持固定 |
| 16.3.3（已修） | `ObservingShareStore.titleText` / `fillObservingShareModel()` | `titleText` 写入但卡片未渲染（右上角已改 App 图标） | 删除字段或用于无障碍描述 |
| 16.3.4（已修） | `captureObservingShareCard()` 缓存文件 | UI 分享文件名精确到分钟，重复分享覆盖；旧文件不清理 | 定期清理 `cacheDir/observing-share` 或使用带 requestId 的文件名并保留最近 N 个 |
| 16.3.5（已修） | `HostObservingSharePort.sharePng()` / `savePngAs()` | 系统分享标题硬编码 `'Stellarium observing log'`；保存过滤器 `'PNG 图片|.png'` 为中文 | 改用 i18n 键，避免英文界面出现中文过滤器 |
| 16.3.6（已修） | `ObservingListController` | 目前只有 `convertCoords`，分享装配仍在宿主 | 新建 `ObservingShareController`（依赖 `ObservingSharePort` + 纯函数），宿主只做接线；与 §15.3 的架构债一起处理 |

### 16.4 建议处理顺序

1. **P0（先修正确性/竞态）——5/5 已完成**：16.1.1 有效时间排序（A1）、16.1.2 QR 手动坐标（A1）、16.1.3 导入解析（A3）、16.1.4 native 互斥（A4）、16.1.6 非卫星轨道线（A4）。
2. **P1（扫描/稳定性）——4/4 已完成**：16.2.1 逆地理编码超时、16.2.3 归一化失败回退、16.1.5 宽屏隐藏卡、16.2.2 静区模块数均已修。
3. **P2（体验/一致性）——7/7 已完成**：16.2.10（A4）、16.2.6 QR 超预算兜底、16.2.7 失败文案、16.2.8 类型本地化、16.2.9 隐藏卡按需挂载、16.2.5 卫星类型引擎兜底、16.2.4 自定义目标准星均已修。
4. **P3（清理）——6/6 已完成**：16.3.1 导入去重（A3）、16.3.2 行名收缩、16.3.3 titleText 清理、16.3.4 分享缓存命名/保留 10 个、16.3.5 分享标题/过滤器 i18n、16.3.6 分享控制器抽取均已修。

**收口状态：** §15.4 切片 1–5 与 §16 全部 22 项代码修改已完成；剩余为真机验收（16.2.2 扫码率、16.2.4 准星视觉、平板/折叠屏与低端机矩阵），当前受冷启动 AppFreeze 阻塞。

新增回归建议：`test-ohos-observing-list.mjs` 增加“实时较晚 + 模拟较早”的分享排序、已知目标手动坐标 QR 往返、桌面 `designation` 导入去重、QR 静区模块数边界；真机增加平板/折叠屏隐藏卡与低密度 QR 压缩扫码。
