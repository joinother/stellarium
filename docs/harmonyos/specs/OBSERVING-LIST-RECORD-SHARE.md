# HarmonyOS 观测计划与观测记录（插件 + ArkUI）设计方案

- **状态：** 实施中（2026-12-10）。C++ 无头插件、模型持久化、`.sol`/`.ol` 编解码、OHOS 命令面、ArkTS store/controller、观测计划页、观测记录页、记录观测弹窗、旧 Preferences 自动迁移、记录分享图（目标聚合 + v2 QR + PNG iTXt）与「从分享图导入」已完成；时间栏按观测地时区刷新按用户要求挂起。
- **范围：** C++ `ObservingPlanner` 无头插件、OHOS ArkUI 观测面板、`.sol`/`.ol` 兼容、观测记录分享图/二维码/PNG iTXt。
- **依据：** 桌面 Stellarium `ObsListDialog` 的观测列表语义、用户提供的 `observingList_测试.sol`、现行 OHOS 观测列表面板。
- **实施进度（2026-12-10）：** 阶段 1（插件骨架、模型、JSON 持久化、`.sol`/`.ol` codec、sample 回环测试）完成；阶段 2 的命令分发、快照接口与旧 Preferences 迁移命令完成；阶段 3 的 `ObservationPlanStore` / `ObservationLogStore` / `ObservingPlannerController` 完成；阶段 4 的观测计划页、观测记录页、记录观测弹窗、历史/优先级/日期/备注、WUT 与详情两个加入入口、记录导入导出与真机验收完成；旧观测列表页及 `ObjectPanel` / `ConfigFallbackPanel` 中的旧 store 入口已移除。阶段 5 的记录分享图完成：分享卡按目标聚合重复条目并显示观测次数/最近时间/地点，v2 QR 带目标 + 秒级观测时间 + 模拟标记，PNG 在 IEND 前写入 keyword `stellarium-observing` 的完整 `.sol`，记录页提供「从分享图导入」；v2 深链导入为独立 `shared-*` 列表；`exportObservingShareCard [listId]` 可按列表导出固定路径 PNG 供 CLI 验收。旧 `ObservingListStore` / `ObservingListController`、旧 v1 分享链接与旧分享/扫码/导出包装已删除，不再保留兼容层。宿主测试：`plugins/ObservingPlanner/test/CodecRoundTrip`、`StoreRoundTrip`、`scripts/test-ohos-observing-planner.mjs`、`test-ohos-observing-plan-ui.mjs`、`test-ohos-observation-share.mjs`；命令目录 489 条；完整引擎/HAP 构建与真机计划/记录/分享/扫码导入流程通过。

## 0. 背景与结论

桌面 Stellarium 的观测列表不是“待观测清单”，而是**观测事件记录**：

- 可以存在多个观测列表；
- 进入编辑状态后，`Add object` 把当前选中天体作为一次观测加入；
- 每条记录保存当前 `jd`、`StelLocation` 行、J2000 `ra/dec`、`magnitude`、`fov`、`landscapeID` 等；
- 同一目标可以重复加入，表示不同时间/地点的重复观测；
- `.sol` 导出单个列表，`.ol` 导出全部列表；`.json` 仅作为旧格式导入入口。

用户提供的 sample 中有 4 条记录，其中 `HIP 32349` 出现两次，`jd` 与地点行不同，直接证明重复观测语义。

因此 OHOS 端拆成两层：

| 层 | 名称 | 语义 |
|---|---|---|
| 计划层 | **观测计划** | 准备观测什么；目标唯一；多计划，一个 active |
| 记录层 | **观测记录** | 实际观测了什么；多列表，条目可重复；桌面 `.sol`/`.ol` 兼容 |

“已观测”不是计划目标的持久布尔值，而是由观测记录推导。

## 1. 范围与非目标

### 1.1 本期范围

- 新增 C++ `ObservingPlanner` 插件，无头运行，不提供桌面 Qt UI。
- 观测计划：多计划、目标、优先级、备注、可选计划日期；不做自动提醒/排程。
- 观测记录：多列表、重复条目、桌面 `.sol`/`.ol` 导入导出。
- OHOS ArkUI：观测计划页、观测记录页、记录观测弹窗、天体详情入口。
- 旧 OHOS 观测列表数据迁移。
- 观测记录分享图/二维码/PNG iTXt 完整数据。
- 观测记录复现：恢复记录的时间/地点/FOV/地景并居中目标；带记录 TLE 的人造卫星绘制记录时刻前后轨道。
- 移除原有书签功能（面板、存储、命令、资源与入口）。
- 修复“地点切换后时间栏仍使用设备时区”的显示问题。

### 1.2 非目标

- 不提供 PC 端 Qt 插件 UI（后续补）。
- 不做观测计划文件导出；后续若做，使用独立 schema 和扩展名，不复用 `.sol`/`.ol`。
- 不做计划自动提醒、排程、云同步。
- 不保留书签功能；原书签面板、存储和命令一并移除。
- 不新增联网行为。

## 2. 领域模型

```text
ObservationPlan（观测计划）
  └─ PlanTarget[]（唯一目标）
ObservationList（观测记录列表，桌面兼容）
  └─ ObservationEntry[]（观测事件，可重复）

PlanTarget.status 由 ObservationEntry 推导：
  是否存在记录 / 最近记录时间 / 记录次数 / 最近地点与星等
```

### 2.1 观测计划

- 支持多个计划，只有一个 `activePlanId`。
- 目标在计划内唯一；同一目标可出现在多个计划。
- 计划字段：
  - 名称、描述、创建/修改时间；
  - 目标：目标身份、优先级（高/中/低）、计划备注、可选计划日期；
  - 不存“已观测”布尔值。
- 默认计划：“我的观测计划”；用户可新建/重命名/删除。

### 2.2 观测记录

- 支持多个列表；默认列表“我的观测记录”。
- 每个条目 = 一次观测事件；同一目标可重复。
- 条目字段严格对齐 `.sol` 官方对象，扩展为 `ohos.notes`、`ohos.timeMode`、`ohos.tle`。
- 列表导入/导出为 `.sol`（单列表）/ `.ol`（全部列表）。

## 3. 数据结构

### 3.1 观测记录

```cpp
struct ObservationEntry {
  QString entryId;            // 本地 UUID，不导出
  QString designation;
  QString name;               // 英文名
  QString nameI18n;           // 本地化名
  QString type;               // 英文对象类，如 Star/Nebula/Planet/CustomObject
  QString objtype;            // 本地化类型描述
  QString ra;                 // J2000 HMS，对应 jd
  QString dec;                // J2000 DMS
  QString magnitude;          // 唯一记录视星等，可为空
  QString constellation;
  double jd = 0;              // UTC 观测时刻；0 = 未记录时间
  QString locationLine;       // StelLocation::serializeToLine() 原样
  QString landscapeID;
  double fov = 0;
  bool isVisibleMarker = false;
  QString notes;              // ohos 扩展
  QString timeMode;           // "live" | "simulated"；实时省略导出
  QString tleLine1;           // ohos.tle 扩展：记录时刻的 TLE 第一行
  QString tleLine2;           // ohos.tle 扩展：记录时刻的 TLE 第二行
};

struct ObservationList {
  QString id;                 // OLUD
  QString name;
  QString description;
  QString creationDate;
  QString lastEdit;
  QString sorting;
  QVector<ObservationEntry> entries;
};
```

### 3.2 观测计划

```cpp
struct PlanTarget {
  QString targetKey;          // 规范化目标身份
  QString designation;
  QString name;
  QString nameI18n;
  QString type;
  QString objtype;
  QString catalogId;
  double magnitude = -999;    // 计划展示用目录星等
  QString constellation;
  double raHours = 0;         // 仅自定义/手动坐标目标
  double decDegrees = 0;
  bool hasManualCoords = false;
  QString priority;           // high/medium/low
  QString plannedDate;        // 可选 YYYY-MM-DD
  QString notes;              // 计划备注
  qint64 addedAt = 0;         // 内部排序，不导出
};

struct ObservationPlan {
  QString id;
  QString name;
  QString description;
  QString creationDate;
  QString lastEdit;
  QVector<PlanTarget> targets;
};

struct PlanTargetSummary {
  bool observed;
  int observationCount;
  double latestJd;
  QString latestLocationLine;
  QString latestMagnitude;
  QString latestNotes;
};
```

### 3.3 持久化

插件用户数据目录下：

```text
observing-planner/
  observation-plans.json      # { version, activePlanId, plans: [...] }
  observation-lists.json      # { version, defaultListId, lists: [...] }
  backups/                    # 迁移/写入前备份
```

- 原子写：临时文件 + rename。
- 文件带 `version`，向后兼容增量字段。
- 不把大列表放入 Preferences；ArkUI 只通过命令读取快照。

## 4. C++ 插件设计（无头）

```text
plugins/ObservingPlanner/
  src/ObservingPlanner.hpp/.cpp        StelModule 入口、命令分发
  src/ObservationPlanStore.hpp/.cpp    计划模型/持久化
  src/ObservationLogStore.hpp/.cpp     记录列表/条目/重复观测
  src/ObservingPlannerCodec.hpp/.cpp   .sol/.ol JSON 编解码
  src/ObservingPlannerTypes.hpp
```

职责：

- 持有计划与记录数据；
- 采集当前观测快照（JD、location 行、J2000 坐标、星等、FOV、地景、模拟状态）；
- `.sol`/`.ol` 导入导出与旧格式兼容；
- 为 OHOS 暴露只读快照与写入命令；
- 不 import ArkUI/NAPI，不创建 Qt UI。

桌面端加载该插件时无界面、无副作用；后续再补 Qt UI。

### 4.1 记录采集

`appendObservationEntry` 在 C++ 内完成：

- `jd = core->getJD()`；
- `locationLine = core->getCurrentLocation().serializeToLine()` 原样；
- `ra/dec` 取选中天体当前 J2000 坐标；
- `magnitude` 优先用户覆盖值，否则当前视星等/目录星等；
- `constellation = core->getIAUConstellation(...)`；
- `fov = movementMgr->getCurrentFov()`；
- `landscapeID = landscapeMgr->getCurrentLandscapeID()`；
- `timeMode`：调用方显式传入时原样保留；否则以“当前 JD 与系统时间相差 < 60 秒且时间速率为 1×”判定 `live`，其余写 `simulated`（不再使用只有 1 秒容差的 `getIsTimeNow()`，避免 OHOS 渲染循环启动偏移把即时观测误记为模拟）；
- `isVisibleMarker` 与桌面一致。

ArkTS 不重组 `locationLine`，不拼 `.sol` 字段。

OHOS 记录页在打开时即调用 `appendObservationEntry` 生成草稿条目（先 `searchObject|selectOnly` 选中目标），因此采集时刻是“打开记录页”而非“点击保存”；保存只调用 `updateObservationEntry` 写星等/备注，取消则 `deleteObservationEntry` 删除草稿。跨列表保存由宿主按草稿的 `jd/location/ra/dec/fov/landscapeID/timeMode` 追加到新列表后删除旧条目，不重新采集。

## 5. OHOS 命令面

| 命令 | 语义 |
|---|---|
| `getObservingPlannerState` | 聚合计划、活动列表、摘要、活动记录列表 |
| `getObservationPlans` | 计划列表 |
| `createObservationPlan` / `updateObservationPlan` / `deleteObservationPlan` | 计划管理 |
| `setActiveObservationPlan` | 切换 active 计划 |
| `addPlanTarget` / `removePlanTarget` / `updatePlanTarget` | 计划目标 |
| `getObservationLists` | 记录列表 |
| `createObservationList` / `renameObservationList` / `deleteObservationList` | 列表管理 |
| `getObservationEntries` | 条目快照 |
| `appendObservationEntry` | 记录一次观测 |
| `updateObservationEntry` / `deleteObservationEntry` | 编辑/删除条目 |
| `getTargetObservationHistory` | 某目标跨列表历史 |
| `importObservations` | 导入 `.sol` / `.ol` / 旧 `.json` |
| `exportObservationList` | 导出 `.sol` 或 `.ol` |
| `migrateLegacyObservingRecords` | 旧 OHOS 数据迁移 |
| `replayObservation` | 按记录快照恢复地点/UTC JD/FOV/地景并居中目标；带 TLE 时注入临时回放卫星 |
| `clearReplayObservation` | 清除临时回放卫星，不动卫星目录 |
| `getReplayObservationState` | 查询临时回放卫星是否仍有效（退出条轮询） |

响应统一为 JSON；写入命令返回 `ok/error` 与必要的刷新快照。文件选择器与保存路径由 ArkTS port 处理，C++ 只处理内容。

## 6. `.sol` / `.ol` 兼容

### 6.1 导出

- 当前列表 → `.sol`：
  - `defaultListOlud: ""`；
  - `shortName: "Observing list for Stellarium"`；
  - `version: "2.1"`；
  - 一个 `observingLists` 条目，包含列表元数据和 `objects`；
  - 条目按存储顺序输出，重复目标保留。
- 全部列表 → `.ol`：完整 `observingLists` + `defaultListOlud`。
- 条目字段：
  - `designation/name/nameI18n/type/objtype/ra/dec/magnitude/constellation/jd/location/landscapeID/fov/isVisibleMarker`；
  - `location` 为上游 `StelLocation::serializeToLine()` 原样；
  - `ohos` 仅 `notes`、`timeMode`（模拟时）、`tle`（有记录 TLE 时，含 `line1`/`line2`）；
  - 不写 `observedAt`、`observedJd`、经纬度副本、`offsetMinutes`、`coordSource`、`addedAt`。

### 6.2 导入

- 支持 `.sol`、`.ol`、旧 `.json`；
- 保留列表元数据、条目顺序和重复条目；
- 解析 `jd`、`location`、`ra/dec`、`magnitude`、`fov`、`landscapeID`、`isVisibleMarker`；
- 生成新的 entry UUID（桌面对象无本地 UUID）；
- 同 ID 列表冲突时提供“追加 / 替换 / 新建副本”，不静默覆盖；
- 导入到计划时按目标去重；导入到记录时保留重复。

### 6.3 桌面端限制

- 桌面读取 `.sol` 时忽略 `ohos`，正常显示目标/坐标/星等/日期/地点；
- 桌面编辑并保存列表会按 `observingListItem` 重建对象，`ohos` 扩展丢失；
- 需要在文档中说明“完整记录请保留星象仪导出的原文件”。

### 6.4 计划导出（本期不做）

本期不提供计划文件导出。后续若实现：

- 使用独立 schema，不复用 `.sol`/`.ol`；
- 顶层增加 `ohos.fileKind: "observation-plan"` 和 `schemaVersion`；
- 建议扩展名如 `.oplan`，避免桌面误认为观测记录；
- 字段以计划目标为主，不写 `jd`/`location` 等观测字段。

## 7. 观测计划功能

### 7.1 计划管理

- 多计划列表；当前 active 计划。
- 新建：名称（必填）、描述/可选日期。
- 重命名、删除；删除需二次确认。
- 默认计划“我的观测计划”。

### 7.2 计划目标

- 来源：今晚推荐、搜索、天体详情。
- 字段：目标、优先级、计划备注、可选计划日期。
- 目标去重：同一计划内同一目标只保留一条。
- 状态展示：
  - 未观测；
  - 已观测 · 最近时间 · N 次；
  - 最近地点/星等摘要。
- 观测状态全局推导，不随计划切换改变。

### 7.3 与记录的交联

- 记录观测后，目标自动加入 active 计划（默认开启，弹窗可取消）。
- 计划目标“记录观测”打开同一记录弹窗。
- 计划目标“历史”打开跨列表记录列表。
- 删除观测记录条目后，计划状态自动重新推导。

## 8. ArkUI 界面设计

### 8.1 信息架构

```text
观测面板
├─ 观测计划
│  ├─ 计划切换 / 新建 / 管理
│  ├─ 今晚可见摘要
│  ├─ 筛选：全部 / 未观测 / 已观测
│  └─ 目标卡片
├─ 观测记录
│  ├─ 列表切换 / 新建 / 导入 / 导出
│  ├─ 记录卡片（按时间倒序）
│  └─ 记录当前目标
└─ 今晚推荐（WUT，保留）
```

原书签面板与入口已移除。

### 8.2 观测计划页（手机优先）

- 计划选择器 + 新建/管理文字按钮（不再使用含义不明的 `+` / `···`）。
- 摘要：`N 个目标 · M 已观测`，今晚可见数量。
- 目标卡片：
  - 第一行：名称、类型/星等/星座；
  - 第二行：今晚高度/方位或计划日期；
  - 状态徽标：未观测 / 已观测 · 时间 · 次数；
  - 主按钮：`记录观测` / `再次记录`；
  - 溢出菜单：历史、计划备注、移除。
- 筛选 chip：全部 / 未观测 / 已观测。
- 空状态：提示从今晚推荐/搜索/详情加入。

### 8.3 观测记录页

- 列表选择器 + 新建/重命名/删除。
- 记录卡片（紧凑行，参考旧面板已观测区）：
  - 第一行目标名 + 当地观测时间 + 溢出菜单；
  - 第二行类型/星等/星座 + 地点名；
  - 备注最多一行；有人造卫星 TLE 时目标名后显示 `TLE` 角标；
  - 重复目标显示为独立卡片，不额外占一整行；
  - 点击恢复观测状态；溢出菜单提供“复现观测 / 编辑 / 移除”，复现逻辑见 §15。
- 顶部主按钮：`记录当前目标`。
- 导入/导出入口：
  - 导出当前 `.sol`；
  - 导出全部 `.ol`；
  - 导入 `.sol/.ol/.json`，选择“作为观测记录 / 仅加入观测计划”。

### 8.4 记录观测弹窗

入口共用：

1. 计划目标卡 `记录` / `再次记录`；
2. 观测记录页 `记录` / `记录当前`；
3. 天体详情操作面板 `记录观测`。

打开语义（草稿即记录）：

- 用户点击记录按钮时，先在星图选中目标（`searchObject|selectOnly`），使 J2000 坐标来自该天体；
- 随即由 C++ `appendObservationEntry` 创建一条草稿条目，采集打开时刻（UTC JD，实时/模拟自动判定）、地点行、J2000 坐标、星等、FOV、地景；表单中的时间即该采集值；
- 草稿默认加入 active 计划（`planTargetAdded` 回包记录是否新加入）。

字段：

- 目标（只读）；
- 观测列表（最顶部，默认当前/默认列表，可切换；切到别的列表保存时按采集时刻原样搬移，不重新采集）；
- 时间：打开记录页时已采集，只读显示；
- 地点：记录条目的地点快照，只读显示；必须保存具体地名，不能只写“当前位置”。GPS 逆地理精修完成后把行政区名同步到引擎 `StelLocation.name`；启动恢复时若持久化 `detail` 存在则以其作为引擎地点名；历史记录中的“当前位置”在记录页加载后按当前 GPS 精修名或离线最近城市回填 `location` 行首字段；
- J2000 坐标 / FOV / 地景 / 时间模式：打开时采集、只读；桌面版同为由选中天体记录，不提供手工坐标输入；
- 星等：可编辑；默认星图值，可清除；使用 `InputType.NUMBER_DECIMAL` 数字小键盘，只接受数字与一个小数点；负号由输入框左侧 `±` 按钮切换（`NUMBER_DECIMAL` 不支持直接输入负号），保存时与绝对值合成，如 `5.61` + 负号 = `-5.61`；
- 备注：多行、可编辑，上限 1000 字；人造卫星记录在备注标签行显示「添加两行轨道参数」，从当前选中卫星的详情字段读取 `tleLine1`/`tleLine2`，确认选中目标与记录目标一致后，以本地化的“两行轨道参数（TLE）:”标题追加到备注；同一组 TLE 不重复追加；
- 编辑已有记录时，目标、时间、地点、坐标、FOV、地景、时间模式、列表均为只读快照，仅星等/备注可改。

保存：`updateObservationEntry` 更新星等/备注（换列表则搬移）；刷新计划状态，提示“已记录到《列表》”。

取消（按钮、返回、下滑关闭 sheet 均同）：删除草稿条目；若打开时自动加入了计划目标，也一并回滚。

移动端：

- 记录/编辑表单用同一个 `ObservingRecordForm` 和同一个 `bindSheet` 承载（`SheetKeyboardAvoidMode.RESIZE_ONLY`，只压缩内容区，不改 sheet 高度）；`bindContentCover` 不支持软键盘避让，故不再用于这两个表单；
- 手机为底部 sheet（`SheetType.BOTTOM`，LARGE，全宽）；平板/桌面（`stellariumReadableUi=true`）为居中 sheet（`SheetType.CENTER`，560vp 宽、86% 高），四周保留遮罩，不侧边弹出、不整屏覆盖；
- 响应式备注：键盘收起时备注 `TextArea` 撑满字段区到按钮行之间的空间；任一输入框（备注或星等）获焦、或宿主 `keyboardHeightChange` 报告键盘高度 > 0 时，同一个备注节点压缩为 76vp，`Blank` 把备注推到按钮行上方，按钮行贴住键盘上沿（底部 16vp），按钮下方无留白；键盘关闭事件到达后清除焦点状态并恢复撑满布局；
- 备注只保留一个 `TextArea` 节点，收起/弹出只改变 `layoutWeight` 和最小高度，不在键盘状态间切换 builder 分支，避免焦点与输入法被销毁；
- 星等获焦同样触发压缩布局，数字键盘与保存/取消按钮全部位于键盘上方；
- 居中卡片/底部面板，主按钮大尺寸；
- 卡片列表，不使用桌面表格；
- 删除/清空二次确认。

### 8.5 天体详情面板

- 主操作：`记录观测`；
- 次操作：`加入观测计划`（未加入时）；
- 已在计划：显示“已在计划 · 已观测 N 次”；
- 记录后默认自动加入 active 计划。

## 9. 时间与地点

### 9.1 记录

- `jd`：UTC Julian Day；
- `locationLine`：上游 `StelLocation::serializeToLine()` 原样；
- 不存墙钟时间、不存 `offsetMinutes`；
- `coordSource`、`addedAt` 仅内部使用，不进入 `.sol`。

### 9.2 `location` 行

12 个制表符字段，与上游一致：

1. name
2. state
3. region
4. role
5. population/1000
6. 纬度 `N/S`
7. 经度 `E/W`
8. 光污染亮度（科学计数法）
9. IANA 时区
10. 星球
11. landscapeKey
12. 结束空字段

导入解析遵循 `StelLocation::createFromLine()`；第 8 字段存在上游“写入亮度、解析 Bortle 指数”的不对称，读取时可兼容整数 1–9 与浮点亮度。

### 9.3 显示

- 记录页与编辑弹窗用 `jd + location` 第 9 字段的 IANA 时区换算当地民用时间；
- 分享图地点使用主图所属记录的地点坐标逆地理编码（Map Kit，隐私同意后），失败时回退记录地点名；
- 时区为空/无效时回退 UTC 或设备时区，并明确标注；
- 非地球观测点使用 UTC 或任务时间；
- 修复时间栏/地点面板时区不一致：
  - 自定义/地图/GPS 点不再默认 `system_default`；
  - 解析最近地点时区或显式 `UTC±N`/LMST 回退；
  - 地点切换后立即刷新时间栏与 Dock 时钟。

## 10. 分享图 / 二维码 / PNG iTXt

### 10.1 观测记录分享

- 选择观测记录列表（会话）。分享图地点必须取主图记录的 `location` 坐标逆地理编码，不能使用当前观测点；离线/失败回退记录地点名。
- 分享弹窗提供“主目标”纵向列表：按当前列表的目标聚合去重，默认最近一次观测目标；列表占满弹窗中部并随目标数量自适应行高（56–96vp，目标多时内部滚动），行内显示目标名、类型/星等/次数与观测时间，选中行高亮并显示勾选。所选主目标同时决定分享卡主图、地点逆地理编码来源与 QR/App Linking 的第一目标。
- 分享卡主图取景：普通行星/恒星/深空按名称让 native 解析目标并使用真实角直径（或 `getCloseViewFov`）放大截图；只有自定义/手动坐标目标才回退 RA/Dec 和 20° 点目标视图。点目标准星只用于人造卫星、无法解析的目标或角半径 < 12px 的目标，深空天体不再因 RA/Dec 字段存在而误走点目标逻辑。
- 卡片按目标聚合重复条目，显示最近一次时间/地点/星等，并标注“观测 N 次”。
- QR：紧凑 App Linking（仅 v2），目标 + 观测时间（秒级）+ 模拟标记；容量不足时按目标截断，主目标优先保留。旧 v1 分享链接不兼容，导入时提示无法识别。
  - ScanKit 的 string 重载限制二维码内容 ≤512 字符；v2 App Link 在 7 个目标时已约 635 字符，必须把 UTF-8 字节交给 `createBarcode(ArrayBuffer, options)` 重载（LEVEL_M 建议 ≤2048 字节）。仅当内容超过 2048 字节时才报错。
  - 归一化前若 ScanKit 返回 RGB_565 等非 RGBA/BGRA 位图，先编码为 PNG 再按 `desiredPixelFormat: RGBA_8888` 重新解码，再按模块色找符号包围盒；归一化失败仍置 `qrFailed`，不回退黑底原图。
  - 归一化必须按**整数像素/模块**输出（`qrRenderPlan()`：93 模块 → 3px/模块、符号 279px、偏移 6px），并在逐模块取样后画整数方块；2.86px 这类非整数网格会让浏览器内置扫码在模块边界误采样、显示“无法识别二维码”。`qrRenderPlan()` 同时保证烘焙静区 + 卡片白边 ≥4 模块；模块数无法估算时才退回连续缩放。
- App Linking / 分享码导入先弹出“导入方式”选择：导入为观测记录或观测计划。记录模式写入独立 `shared-*` 列表；计划模式把条目转换为计划目标加入当前 active 计划并自动去重。
- PNG iTXt：
  - keyword：`stellarium-observing`；
  - 内容：该列表的完整 `.sol` JSON（含所有重复条目、notes、timeMode）；
  - 默认开启；分享弹窗在开关下方说明 `.ol` 会写入图片、可从图片离线导入；关闭时明确提示图片仅含分享卡与二维码；
  - 分享卡二维码右侧固定三行：标题“扫码导入观测记录”、第二行“已安装直达 · 未安装下载”、第三行“桌面兼容”；本次确实写入 iTXt 时第三行合并为“桌面兼容 · 图片含完整列表”。第二、三行同为 28px，不折行；
  - 导入入口“从分享图导入”，读取 iTXt；无数据块时提示图片被压缩；
  - 聊天软件压缩/截图会丢失数据块，QR 仍可导入目标/时间。

### 10.2 观测计划分享

后续可选。若实现：

- 分享卡展示计划目标与计划日期；
- QR 只带目标；
- PNG iTXt 使用独立 `ohos.fileKind: "observation-plan"`，不与 `.sol` 混淆；
- 本期不实现计划文件导出。

### 10.3 隐私

- 图片 iTXt 会包含备注和地点，默认开启但分享界面说明；
- 不新增网络；数据只随用户分享的图片外发；
- 建议提供“嵌入完整记录”开关，默认勾选；
- “保存图片”默认拉起系统图库保存确认（`photoAccessHelper.showAssetsCreationDialog`），用户确认后把原始 PNG 字节写入媒体库，保留 iTXt 内嵌记录；图库保存不可用时回退到“另存为”文件选择器。

## 11. 迁移

1. 读取旧 Preferences `observingList`（`{version:1, records, heroKey}`）。
2. 调用 `migrateLegacyObservingRecords`：
   - 所有目标 → 默认计划“我的观测计划”（去重）；
   - `observedAt >= 0` 的记录 → 默认记录列表“历史观测记录”的条目；
   - 保留时间、地点、坐标、星等、备注、模拟状态；
   - 旧 `notes` 复制到最近观测条目，同时保留计划备注（如需要）。
3. 迁移前备份旧 JSON；迁移成功后在设置中记录版本。
4. 旧书签数据不再读取，也不迁移；书签 Preferences 与 `bookmarks.json` 保留在用户目录中，不做静默删除。

## 12. 测试与验收

### 13.1 C++ codec

- 使用 `observingList_测试.sol` 回环：
  - 4 条记录完整保留；
  - `HIP 32349` 两条记录不合并；
  - `jd`、`location` 原字符串一致；
  - `type/objtype` 语言字段一致；
  - `.sol` 导出 `defaultListOlud: ""`；
  - `.ol` 导出全部列表。

### 13.2 计划/记录

- 多计划创建/切换/删除；
- 计划目标唯一、跨计划可重复；
- 记录条目不合并；删除后计划状态重新推导；
- 两个记录入口产生相同结构；
- 导入 `.sol` 为记录时保留重复；为计划时去重；
- 旧 Preferences 迁移成功且可回滚。

### 13.3 ArkUI / 真机

- 手机端计划/记录/今晚推荐三页签；
- 计划卡片记录按钮、详情面板记录入口；
- 星等滚轮、备注、列表切换；
- 分享图 PNG iTXt 可被“从分享图导入”读取（纯函数回环 + PNG 解析测试）；
- QR 导入目标/时间/模拟标记（v2 App Linking → 新观测记录列表）；
- 时间栏跟随地点时区（按用户要求挂起，不属于本轮验收）；
- UI contract 锚点、i18n、命令目录、构建通过。

## 13. 实施阶段

1. **C++ 插件骨架**：CMake、StelModule、模型、JSON 持久化、`.sol`/`.ol` codec；sample 回环测试。
2. **命令与迁移**：OHOS 命令分发、旧数据迁移、快照接口。
3. **ArkTS 基础**：`ObservationPlanStore`、`ObservationLogStore`、`ObservingPlannerController`、端口与 hooks。
4. **ArkUI**：计划页、记录页、记录弹窗、详情面板入口；移除原书签入口。
5. **分享/时间**：记录分享图、QR、PNG iTXt、时区显示修复。
6. **真机验收**：sample 导入、跨时区、重复观测、迁移、分享图导入。

## 14. 待定与后续

- PC Qt 插件 UI（后续）。
- 计划文件导出（后续，独立 schema/扩展名）。
- 计划自动提醒/排程。
- 多设备同步/云备份（不新增网络前不实施）。
- 计划分享图（后续）。

## 15. 观测复现（2026-12-12 增补）

### 15.1 数据

- `ObservationEntry` 新增 `tleLine1`/`tleLine2`，只在**记录目标为人造卫星且当前选中卫星与记录目标一致**时自动采集；用户可在表单里用“添加两行轨道参数”手工补录到备注。TLE 角标与复现只读取结构化 `ohos.tle`，不解析备注文本。采集必须使用 `getSelectedObjectInfo details` 的 `rawTleLine1`/`rawTleLine2` 原始 69 字符行；`detailFields` 的 `tleLine1/2` 是 `simplified()` 后的展示文本，多空格被折叠，不能用于 SGP4。
- `.sol`/`.ol` 写入 `ohos.tle: {line1, line2}`；两行任一为空则整体省略。旧文件无该字段不报错；桌面端忽略未知 `ohos` 字段。TLE 是记录时刻的快照，不随卫星目录更新。

### 15.2 命令与编排

- `replayObservation` 是原子命令：校验 `jd`/`locationLine` 后，按顺序切换观测地点、暂停时间（`timeRate=0`）、恢复地景、选择/居中目标、恢复 FOV。
- 有 TLE 的人造卫星：`Satellites::setReplaySatellite()` 用合成 ID（`REPLAY-<ms>`）创建临时卫星，`Satellite::update()` 在记录 JD 用记录 TLE 计算位置，`orbitPreview` 绘制该时刻前后的自适应轨道段；设置 `forceVisibleOrbit`，避免历史 TLE 偏差导致轨道被地平线裁掉。临时对象不进入 `satellites.json`、不参与目录刷新、不出现在卫星面板列表。
- 无 TLE 的人造卫星：不按名称选中实时目录对象，直接以记录 J2000 坐标居中，避免把“当时位置”误认为“现在位置”。
- 普通目标：先按 `designation/name/nameI18n` 查找并选中，再以记录 J2000 坐标居中；自定义目标只按坐标居中。
- 返回 `{ok, jd, locationName, planet, selected, satelliteOrbit, hasTle, centered}`，ArkTS 控制器据此关闭观测面板、刷新时间/地点显示并给出顶部提示。

### 15.3 界面与提示

- 记录卡片溢出菜单新增“复现观测”（锚点 `obs-records-rowmenu-replay-<index>`），有人造卫星 TLE 时目标名后显示 `TLE` 角标。
- 提示文案：
  - 普通目标：`obs_replay_done`（已复现该次观测）；
  - 有 TLE 卫星：`obs_replay_satellite_tle`（已按记录 TLE 复现轨道，实际轨道可能已有变动）；
  - 无 TLE 卫星：`obs_replay_satellite_no_tle`（已跳转到指定坐标，人造卫星轨道可能有变动，历史观测轨道记录以备注的 TLE 数据为准）；
  - 缺少时间/地点或命令失败：`obs_replay_missing_context` / `obs_replay_failed`。
- 卫星警告文案较长，宿主 `flashHintFor()` 展示 6 秒；普通提示仍为 1.6 秒。
- 生命周期：每次复现先清掉上一条临时卫星；**时间恢复/跳转或观测地点改变**后，原生 `Satellites::update()` 发现回放上下文失效即自动清理；返回观测面板（`openPanelFromCli('observing')`）、点退出条或应用切后台时调用 `clearReplayObservation`。重启后内存对象自然消失。复现不新增网络请求，也不写入卫星目录。
- 退出条：TLE 轨道回放期间顶部显示常驻“复现中：<目标> · 退出”（锚点 `obs-replay-exit`），每秒轮询 `getReplayObservationState`；原生因时间/地点变化清理后，退出条随之消失。普通复现或无 TLE 卫星不显示退出条。

### 15.4 验收

- `scripts/test-ohos-observation-replay.mjs`：结构化 TLE 优先、备注回退、无 TLE/零 FOV、缺少时间/地点拒绝。
- `scripts/test-ohos-observation-replay-controller.mjs`：三类提示、面板关闭/刷新、失败保留面板、退出条轮询、退出清理。
- 真机：TLE 卫星显示记录时刻轨道与 TLE 提示，顶部出现“复现中 · 退出”；时间恢复/跳转或地点改变后轨道与退出条自动消失；点“退出”立即清理；无 TLE 卫星跳到记录坐标并显示完整警告；普通目标恢复时间/地点/FOV 并选中居中；再次复现另一条记录时旧回放卫星消失；返回记录页或切后台后 `getById('REPLAY-*')` 不再命中，卫星目录条目数不变。
