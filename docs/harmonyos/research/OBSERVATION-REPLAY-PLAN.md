# 观测记录复现（Replay Observation）设计与实施计划

- **状态：** 已实现并完成真机验收（2026-12-12）；临时回放卫星在时间/地点离开记录上下文、下次复现、返回观测面板、点退出条或应用切后台时清理。
- **范围：** 观测记录条目菜单“复现观测”、记录地点/时间/目标/FOV/地景恢复、人造卫星 TLE 扩展字段与历史轨道绘制。
- **非目标：** 不改变记录的观测时刻与地点快照；不修改桌面版 `.sol`/`.ol` 的既有字段语义；不复刻当时的相机朝向/手势（只恢复到记录坐标并居中）。

## 1. 用户故事与交互

1. 观测记录列表的条目三点菜单，在“编辑 / 删除”之上新增 **“复现观测”**（`obs-record-replay`）。
2. 点击后关闭观测面板、回到星图，并一次性恢复：
   - 观测地点：`location` 行中的地点名、经纬度、海拔、星球、时区；
   - 观测时间：`jd`（UTC Julian Day），时间速率设为 0（暂停）；
   - 目标：选中记录目标并居中；
   - 视场：若记录 `fov` 有效（0.01°–360°），恢复该 FOV；
   - 地景：若 `landscapeID` 仍存在，恢复地景。
3. 非卫星/普通目标：恢复后顶部提示“已复现该次观测”。
4. 人造卫星：
   - **有 TLE 数据**：按记录 TLE 计算观测时刻的卫星位置，选中并居中；在星图上绘制该时刻前后一段轨道；顶部提示“已按记录 TLE 复现轨道，实际轨道可能已有变动”。
   - **无 TLE 数据**：跳到记录中的 J2000 赤经/赤纬并居中；顶部提示用户指定文案：
     > 已跳转到指定坐标，人造卫星轨道可能有变动，历史观测轨道记录以备注的 TLE 数据为准。
5. 复现不自动恢复复现前的视角；用户可用时间面板/位置面板继续操作。再次复现另一条记录时替换临时卫星与视图。
6. 记录行增加小型 `TLE` 角标（仅当条目有结构化 `ohos.tle`），帮助用户判断能否绘制轨道。

## 2. 现状与差距

| 能力 | 现状 | 差距 |
|---|---|---|
| 记录时间/地点/目标/坐标/FOV/地景 | `ObservationEntry` 已保存 `jd`、`locationLine`、`ra/dec`、`fov`、`landscapeID` | 缺“一键恢复”编排 |
| 定位/时间/选目标/居中 | 原生已有 `setLocation`、`setJulianDate`、`searchObject`、`moveToSelected` 等命令 | 需要原子化组合，避免命令链中间态 |
| TLE | 仅以本地化文本块写在 `notes` | 无结构化字段，解析依赖语言；不便于轨道复现 |
| 卫星轨道绘制 | `plugins/Satellites` 的 `Satellite::drawOrbit()` 已能按 TLE 绘制当前/选中轨道 | 历史 TLE 不能覆盖现网目录；需要临时回放对象 |
| 顶部提示 | `flashHint()` 写入顶部提示 | 长文案需要更长的展示时间/换行样式 |

## 3. 数据模型：TLE 单列为鸿蒙扩展字段

### 3.1 字段

在 `plugins/ObservingPlanner/src/ObservingPlannerTypes.hpp` 的 `ObservationEntry` 中新增：

```cpp
QString tleLine1;   // 记录时刻的 TLE 第 1 行（仅人造卫星）
QString tleLine2;   // 记录时刻的 TLE 第 2 行
```

导出到 `.sol`/`.ol` 的 `ohos` 扩展对象（桌面版忽略未知字段）：

```json
"ohos": {
  "notes": "...",
  "timeMode": "simulated",
  "tle": { "line1": "1 25544U ...", "line2": "2 25544 ..." }
}
```

导入时读取 `ohos.tle`；缺失时保持空，不猜测备注文本，**不静默改写历史条目**。

### 3.2 采集

- `appendObservationEntry` 时，如果当前选中对象是 `Satellite`，由 C++ 直接读取引擎 TLE：
  - `Satellite::getTleLine2()` 已存在；
  - 新增 `Satellite::getTleLine1()`；
  - 写入条目的 `tleLine1/tleLine2`。
- 保留现有“添加两行轨道参数到备注”按钮：TLE 同时可写入备注供人阅读/分享；结构化字段独立存在，不依赖备注。
- 客户端 `entryToClient()` 增加只读副本 `tleLine1`、`tleLine2`（不进入 `.sol` 文本字段）。
- ArkTS 采集使用 `getSelectedObjectInfo details` 顶层 `rawTleLine1`/`rawTleLine2`；`detailFields` 的 TLE 是展示文本（`simplified()` 折叠空格），不能用于 SGP4。

## 4. 复现编排

### 4.1 原生命令 `replayObservation`

在 `src/StelMainView.cpp` 命令面新增一个原子命令，输入一条记录快照（JSON）：

```json
{
  "jd": 2461386.209,
  "locationLine": "清水河街道\t...\tEarth\t",
  "landscapeID": "guereins",
  "fov": 1.2,
  "target": {
    "designation": "ISS (ZARYA)",
    "name": "ISS (ZARYA)",
    "type": "Artificial",
    "ra": "12h28m29.2s",
    "dec": "+07d34m00s"
  },
  "tle": { "line1": "...", "line2": "..." }
}
```

返回：

```json
{
  "ok": true,
  "locationName": "清水河街道",
  "planet": "Earth",
  "selected": true,
  "satelliteOrbit": true,
  "warning": "satellite_tle"
}
```

执行顺序：

1. `StelLocation::createFromLine(locationLine)` → `core->moveObserverTo(loc, 0, 0)`；保留记录星球/时区/海拔；地球地点可复用现有地景恢复逻辑。
2. `core->setJD(jd)`，`core->setTimeRate(0)`（暂停），确保卫星位置与轨道窗口固定在记录时刻。
3. 若 `fov` 有效，`movementMgr->setFov(fov)`；若 `landscapeID` 存在且已安装，切换地景。
4. 目标定位（按优先级）：
   - 有 TLE：配置临时回放卫星（见 §5），按 TLE 在 `jd` 计算 J2000 坐标；选中该对象并居中。
   - 无 TLE 的卫星：以记录 `ra/dec` 为视图中心（J2000），不强行按名称选中（卫星可能已不在目录）。
   - 普通目标：先尝试按 `designation/name` 选中（复用现有 `searchObject`/`findAndSelect`），再以记录 `ra/dec` 为视图中心；名称解析失败时仅按坐标居中，仍算成功。
   - 自定义目标：直接按 `ra/dec` 居中，不查找目录。
5. 居中：复用 `StelMovementMgr` 的选中目标/坐标居中路径（`moveToSelected` 或 `goToCoordinates` 等价实现）。
6. 返回 `satelliteOrbit`、`warning` 等标志，由 ArkUI 决定顶部提示文案。

> 设计取舍：不复用 ArkTS 命令链（setLocation → setJD → searchObject → moveToSelected），因为中间任一命令失败会留下“时间/地点已变但目标未居中”的半复现状态；单命令便于原子收口、CLI 验证和 C++ 单测。

### 4.2 ArkTS 编排

- 新增 `capability/ObservationReplayController.ets`（纯编排，不 import ArkUI/NAPI）：
  - 输入 `ObservationLogEntry` + `listId`；
  - 通过 `CommandPort.requestWhenReady('replayObservation', payload)` 调用；
  - 通过 `ObservationReplayHostHooks` 执行：关闭观测面板、刷新时间/位置显示、顶部提示、发布 CLI 状态。
- 宿主 `MainWindowNativeNode`：
  - 把记录条目的 `onReplay` 回调接到控制器；
  - hook 内调用 `closeUiPanel`/`openUiPanel` 的现有方法返回星图；
  - 顶部提示使用 `flashHint`；长文案用 `flashHintFor(text, ms)` 展示 ≥6 秒；TLE 轨道回放期间显示常驻“复现中 · 退出”条。
- `ObservingRecordsTab`：
  - 条目菜单新增 `obs-record-replay` 按钮；
  - 行内 `TLE` 角标；
  - 增加 `onReplayEntry(entry, listId)` 属性。
- CLI（可选但推荐）：
  - `replayObservationEntry listId|entryId`：按条目查找并调用同一命令，返回 `{ok, jd, locationName, satelliteOrbit, warning}`，便于自动化验收。
  - `CLI.md` 登记。

## 5. 历史卫星轨道绘制

### 5.1 推荐方案：Satellites 插件中的临时“回放卫星”

在 `plugins/Satellites` 中增加一个 **不进入目录、不持久化** 的回放对象：

```cpp
void setReplaySatellite(const QString& name, const QString& tle1, const QString& tle2);
void clearReplaySatellite();
```

实现要点：

- 新增 `QList<SatelliteP> replaySatellites`（或单个 `SatelliteP`），与正式目录分开；`draw()`、`listMatchingObjects()`、`getById()`、触摸拾取遍历两份列表。
- 用 `Satellite` 构造一个合成 ID（如 `replay:<hash>`）的对象，名称使用记录名并加“记录回放 · ”前缀；TLE 两行保持原样，便于 SGP4 计算。
- 设置 `visible=true`、`orbitDisplayed=true`、`orbitPreview=true`（或专用回放窗口），`forceVisibleOrbit=true` 避免因历史 TLE 偏差被地平线裁剪；轨道窗口由现有 `orbitLineSegments`/`orbitLineSegmentDuration` 控制（默认前后各约 45 分钟，可在命令里配置）。
- 选中并居中后，`Satellite::update()` 在记录 `jd` 用记录 TLE 计算位置；`computeOrbitPoints()` 绘制该时刻前后的轨道。回放对象不经过目录选中动画，`draw()` 前需设 `orbitExpandProgress=1`，否则 `drawOrbit()` 的 reveal 进度为 0 会跳过。
- 生命周期：回放上下文绑定记录 JD/观测地点；时间恢复/跳转或地点改变、下一次复现、返回观测面板、点退出条、应用切后台时 `clearReplaySatellite()`。不写入 `satellites.json`、不参与 `refreshSatelliteCatalog`、不出现在“卫星”面板列表中。
- 若记录 TLE 无法解析（缺行/校验失败）：不创建回放对象，退化为“记录坐标居中 + 警告”。

### 5.2 备选方案

| 方案 | 做法 | 优点 | 缺点 |
|---|---|---|---|
| A. 临时回放卫星（推荐） | 分离 replay 列表，复用 `Satellite` + SGP4 + 轨道绘制 | 不改现网目录；支持已消失卫星；精度最高 | 需改 `Satellites` 的 draw/lookup/pick 遍历 |
| B. 临时替换现网卫星 TLE | `getById` 后 `setNewTleElements(recorded)`，复现结束用现网 TLE 恢复 | 改动小 | 仅支持仍在目录的卫星；崩溃可能留下历史 TLE；污染实时目录 |
| C. ArkTS 自行 SGP4 + 屏幕投影 | 纯前端计算轨道点，调用投影 API 绘制 | 不动 C++ 卫星目录 | 需移植 SGP4；逐点投影性能差；无法复用现有轨道样式 |
| D. 仅居中不画轨道 | 跳记录坐标 + 警告 | 最简单 | 不满足“绘制前后轨道”的需求 |

结论：采用 **A**；B 仅作为时间紧、卫星仍在目录时的降级路径，不进入正式设计。

## 6. 提示文案与 i18n

新增 i18n（10 语言：en / zh_CN / zh_HK / zh_TW / ja / ko / fr / de / es / ru）：

| key | zh_CN |
|---|---|
| `obs_record_replay` | 复现观测 |
| `obs_replay_done` | 已复现该次观测 |
| `obs_replay_satellite_tle` | 已按记录 TLE 复现轨道，实际轨道可能已有变动 |
| `obs_replay_satellite_no_tle` | 已跳转到指定坐标，人造卫星轨道可能有变动，历史观测轨道记录以备注的 TLE 数据为准 |
| `obs_replay_missing_context` | 该记录缺少时间或地点，无法复现 |
| `obs_replay_target_fallback` | 目标未在当前星表命中，已按记录坐标居中 |
| `obs_record_tle_badge` | TLE |

- `obs_replay_satellite_no_tle` 为长文案，顶部提示支持 2–3 行、≥6 秒（已用 `flashHintFor`）。
- 复现成功不弹对话框，避免遮挡星图；失败给出简短顶部提示。

## 7. 实施阶段

### Phase 1：TLE 扩展字段与兼容（C++ + 纯函数）

- `ObservationEntry` 增加 TLE；codec 读写 `ohos.tle`；`entryToClient` 只读副本。
- `Satellite::getTleLine1()`；`appendObservationEntry` 自动采集卫星 TLE。
- 结构化 TLE 纯函数与单测：两行齐全才生效，备注文本不参与角标或复现。
- `.sol`/`.ol` 回环测试、桌面忽略未知字段验证。

### Phase 2：复现编排（无轨道）

- 新增 `replayObservation` 原生命令：地点/时间/FOV/地景/目标/居中。
- 新增 `ObservationReplayController` + host hooks + 记录菜单按钮 + i18n。
- 非卫星记录真机验收；普通目标/自定义目标/不同地点时区。
- 卫星无 TLE：记录坐标 + 指定警告文案。

### Phase 3：历史卫星轨道

- `Satellites` 临时回放对象与生命周期；命令中接入；轨道窗口配置。
- 卫星有 TLE：记录时刻位置 + 前后轨道；选中/居中；顶部提示。
- 已消失卫星（仅 TLE）验证；回放后目录不变、重启后无残留。

### Phase 4：收口

- CLI `replayObservationEntry` + `CLI.md`；UI contract 锚点/i18n；CHANGELOG/规范更新。
- 全量回归（记录/计划/分享/卫星面板/时间栏）。

## 8. 测试与验收

### 8.1 自动测试

- `observingPlan` / `observationShare` 纯函数：结构化 TLE、payload 构造、FOV 边界。
- C++ 单测或 CLI selftest：`replayObservation` 对已知 ISS TLE 与历史 JD 返回的位置与记录 `ra/dec` 偏差 < 0.5°；无 TLE 返回 `satelliteOrbit=false`。
- codec 回环：`ohos.tle` 保留；客户端副本存在；旧记录无字段不报错。
- 卫星回放生命周期：注入后 `getSatellites` 列表不变、`satellites.json` 不变、clear 后拾取不到。

### 8.2 真机验收

1. 普通目标（木星/深空）：复现后时间、地点、FOV、目标居中与记录一致。
2. 自定义目标：按记录 RA/Dec 居中，不误选同名字符串。
3. 卫星有 TLE：位置与记录坐标一致；星图显示前后轨道；顶部提示为 `obs_replay_satellite_tle`。
4. 卫星无 TLE：跳到记录坐标；顶部提示为 `obs_replay_satellite_no_tle`。
5. 已消失/目录外卫星：TLE 回放仍可绘制，卫星面板列表不新增条目。
6. 再次复现另一条记录：旧回放卫星消失，新轨道替换。
7. 复现后改变时间/地点、点“复现中 · 退出”、返回观测面板、切后台或重启：无残留回放对象、无目录变化；退出条随原生 active 状态消失。

## 9. 风险与开放问题

- **历史 TLE 精度：** SGP4 在 TLE 历元附近准确；观测距 TLE 历元过远时位置有偏差，提示文案已覆盖。记录时应尽量保存“观测时刻附近”的 TLE。
- **TLE 采集时机：** 记录草稿创建时自动读取当前选中卫星的 TLE；若用户在表单打开后改选其他对象，TLE 仍属于记录目标（与现有 TLE 备注按钮的校验一致）。
- **回放对象身份：** 合成 ID 不得与 NORAD ID 冲突；`getById`/搜索需区分“目录卫星”和“回放卫星”，避免污染卫星面板。
- **时间速率：** 复现必须暂停时间（rate=0），否则卫星与轨道会持续移动；用户恢复播放由时间面板控制。
- **地景：** `landscapeID` 可能已被用户删除，缺失时保持当前地景，不报错。
- **FOV：** 记录 FOV 可能为 0（旧记录/导入），此时保持当前 FOV；不把 0 当合法值。
- **需要确认：** 是否接受“复现后不自动恢复原视角”；是否默认恢复 FOV/地景；是否把 TLE 自动采集扩展到所有卫星记录（推荐是）。
