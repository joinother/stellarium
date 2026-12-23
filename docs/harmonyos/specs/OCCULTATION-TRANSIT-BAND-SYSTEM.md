# 掩星与凌日事件系统设计（当前基线 + 一期/二期计划，2026-12-22）

> 本文是掩星/凌日/日月食/行星凌日/空间站凌掩事件子系统的设计基准。命令字段与回包以 `docs/harmonyos/CLI.md` 为权威；天象日历叠加与保存条件结果导入细节见 `docs/harmonyos/specs/ASTRONOMY-CALENDAR.md`（2026-12-22 节）；轨道线/卫星预览渲染约定见 `docs/harmonyos/specs/SATELLITE-PANEL-ORBIT-UX.md`；历次落地记录见 `docs/harmonyos/CHANGELOG.md`。

## 2026-12-23 补注：天象详情单条导入观测计划（主体 + 预报备注，无 C++ 改动）

- **各天象入口：** tab 10 卫星凌掩、tab 11 掩星预报、日历掩星/凌掩结果详情共用 `occultation-event-import-plan`；tab 7 日月食/行星凌日分别 `astro-eclipse-import-plan`/`astro-planetary-transit-import-plan`；日历日月食通用详情 `calendar-eclipse-import-plan`。按钮全宽，缺少有效主体或时间时禁用。
- **目标映射：** 目标始终为凌/被掩天体：卫星凌日/凌月/凌行星 → 太阳/月亮/该行星（不是人造卫星）；月掩星/小行星或行星掩恒星 → 被掩恒星（优先 `targetId` 作目录编号）；月掩行星/行星掩卫星 → 被掩行星/天然卫星；日月食 → 太阳/月亮；行星凌日 → 太阳。非地球观测事件允许导入，备注注明观测星球且 `plannedDate` 用 UTC。
- **备注与导入：** 纯映射在 `common/derive/observingPlan.ets`，备注按当前语言汇总现象/遮掩体/时刻、接触与持续时间、星等/角距/高度/可见性、来源与置信度，≤300 字并安全截断；导入复用 `addPlanTarget`/`updatePlanTarget`，同一活动计划已有同 `type|designation` 目标时更新日期与备注并保留优先级，不新增 C++ 命令、sidecar 或事件级状态。详情按钮暂无专用语义 CLI（已在 `CLI.md` 记录）；无新增网络行为。

## 2026-12-23 补注：详情页单条事件导入/移除与持久化隐藏记录

- 共享详情页 `OccultationDetailPage` 在 tab 10 卫星凌掩（动作 id `occultation-satellite-save-calendar`）与 tab 11 掩星预报（新增 `occultation-forecast-calendar-toggle`）增加事件级切换按钮：未导入显示“导入本条到天象日历”，已导入显示“从天象日历移除”；日历详情不传 `calendarImport` 而不渲染该行。导入创建 `singleEvent:true` 单条条目（`single-sat-<hash>`/`single-occ-<hash>`、`fingerprint:'single|'+identityKey`、固定窗口、`autoSync/autoUpdate:false`、仅含当前事件），移除写入持久化 `hiddenEvents` 并仅删除匹配单条条目，不修改/删除 `auto-current`、`auto-lunar-bright` 或多事件手动条目。
- 事件主身份为物理 ID，次身份 `satelliteTransitEventIdentityKey`/`occultationEventIdentityKey` 抽为共享纯函数；隐藏匹配支持物理 ID、次身份或同 `kind/target/satelliteId|occulterKey` 且 JD 容差（卫星 ±600 s、掩星 ±1800 s）。`hiddenEvents` 上限 200，存入 `satellite_transit_saved_v1.json` / `occultation_calendar_v1.json`（schema v1 可选字段）；日历投影与卫星本地订阅过滤隐藏事件，自动同步/自动月掩重算及目录更新不清除隐藏；显式整次导入（`saveAndImportToCalendar`/`saveOccultationToCalendar` 与 CLI 同名命令）恢复其快照包含的隐藏事件。
- 单条条目独立上限 40，不挤占普通整次条目额度（卫星普通 20 / 掩星普通 12），单条条目不参与扫描指纹、stale、自动重算或 autoUpdate；选项弹窗标注“单条导入 · ”并隐藏自动更新/重算操作。详情切换按钮暂无专用语义 CLI 命令（已记录）；现有 CLI 整次导入/条目管理语义不变。详见 `ASTRONOMY-CALENDAR.md` 2026-12-23 节与 CHANGELOG。

## 2026-12-22 补注：掩星结果共享视图、导入天象日历与自动月掩亮星（≤3 等）

- 新增纯派生 `common/derive/occultationResultView.ets`、`occultationDetailModel.ets` 与共享组件 `OccultationResultCard`、唯一完整详情页 `OccultationDetailPage`（tab 10/11 与天象日历结果详情共用同一页面及通用 `CalendarEclipsePetalModal` 地图弹窗），搜索条复用同一结果视图；详细字段与日历约定见 `ASTRONOMY-CALENDAR.md`。
- 新增 `OccultationCalendarTypes.ts` / `occultationCalendar.ets` / `OccultationCalendarStore` / `OccultationCalendarController`：手动导入当前预报（`saveOccultationToCalendar`）、条目开关/删除；自动月掩亮星默认开启（`auto-lunar-bright`，滚动 30 天、当前站点、`magLimit=3.0`，本机 `predictLocalOccultations`，与交互计算互斥、失败保留旧快照并重试）；文件 `occultation_calendar_v1.json`。
- 原生预报器的 `magLimit` 下限保持 3.0（`OccultationEngine.cpp`），与应用自动月掩“3 等以下（极限星等 ≤ 3.0）”一致。
- 卫星凌掩自动同步窗口收敛为最多 5 天（`auto-current`、自动触发扫描、目录更新与开启 `autoUpdate` 的自动触发固定条目重算均同步收敛 `days` 与 `toJd`；手动扫描/保存/手动重算固定条目仍可 15 天）。
- 新增 CLI：`saveOccultationToCalendar`、`setOccultationCalendarAutoLunar`、`setOccultationCalendarEntry`、`removeOccultationCalendarEntry`；`getAstroPanelState` 回读 `occultationCalendar*` 字段；详见 `CLI.md`。


## 0. 文档状态、分期总览与目录

### 0.1 当前已落地基线（截至 2026-12-22）

- **事件类型**：日食、月食、行星凌日（tab 7「食凌现象」）；空间站/人造卫星凌日、凌月、凌行星（tab 10「空间站凌掩天体」）；月掩星/月掩行星/小行星掩星/行星掩星/行星掩卫星本机预报与外部预报对照（tab 11「掩星计算」）。
- **计算内核**：`src/core/occultation/OccultationEngine.{hpp,cpp}`、`StarCatalogIndex.{hpp,cpp}`；`src/core/astro/AstroCalcContext`、`AstroEclipseGeometry`、`AstroTransitGeometry`、`AstroDeltaT`；OHOS 适配 `src/StelOhosOccultationEngine.*`、纯 worker 作业 `src/StelOhosAstroJobs.*`、线程 `src/StelOhosAstroWorker.*`。日月食/行星凌日/卫星凌掩/5 类本机掩星预报/食带与本地食况在 `AstroCalcWorker` 单线程连续计算（单活动槽 latest-wins），主线程只提交并读取原子进度/置取消；旧分片路径仅 `STELLARIUM_OHOS_ASTRO_WORKER=0` 回退。数值以桌面 `AstroCalcDialog.cpp` 及核心算法为真值对齐。
- **数据资产**：运行时 `StarCatalogIndex` 从随包 `stars/hip_gaia3/defaultStarsConfig.json` + 已启用 `stars_0..4*.cat` 构建 lunar/sky 视图（无预构建星表 bin）；`data/ohos/occultation/asteroid-pack-v1.json/.meta.json`（344 颗）、`data/asteroid_elements.json`；TLE 卫星目录/导入 + CSS/ISS 等 CCSDS OEM（用户导入 > 官方在线 > SGP4/TLE 回退）。
- **事件模型与 UI**：统一 `OccultationEvent` 适配与 `occultationMap`/`occultationFormat`/`occultationDiagram`；tab 7/10/11 独立 store/controller/feature 组件；沉浸式飞掠示意图、内嵌 `OccultationMapPreview`、全屏 `CalendarEclipsePetalModal` 地图（详情内 `mapMode:'generic'`，未就绪时显示可关闭占位且不回退日食模式）、唯一共享详情页 `OccultationDetailPage` 与 `gotoOccultationEvent`/`executeOccultationView` + `TimeTransitionController` 跳转。
- **通知基础**：应用内过境提醒弹窗（`pickUpcomingSatellitePass` + `SatellitePassAlertCard`）、本地通知/订阅（`NotificationController` + `AstronomySubscriptionFeedLoader` + `AstronomySubscriptionPolicy` + `AstronomyNotificationTiming` + `reminderAgentManager`）、手动单场提醒与 `CalendarLandingController` 落地；尚未接入 `WorkSchedulerExtensionAbility`、系统 Calendar Kit、Push Kit 凌掩主题、GNSS 地理围栏。

### 0.2 一期工程（当前实施范围，仅使用应用现有通知/订阅能力）

1. **预览与 OEM 一致性修复**：精确 `maxJd`/新增 `bestJd` 与站点/海拔配对跳转；OEM revision 指纹、跳转前最新 OEM 校验；星图观测者 ECI/轨道点缓存按站点与 OEM 代次失效；轨道预览弧单一传播源（见 §10.2、§4.4）。
2. **保存条件结果导入天象日历**：多条命名保存条件 + 结果快照（`satellite_transit_saved_v1.json`）→ ArkTS 日历叠加；`transit` 类别、凌掩卡片/详情、物理 ID 去重；见 `ASTRONOMY-CALENDAR.md`。
3. **自动计算与自动重算**：应用进程存活时，worker 按当前筛选设置 + 当前观测地滚动窗口 `[now, now+days]` 自动计算；卫星目录/TLE/OEM 更新（`SatelliteStore.notifyCatalogUpdated()`）或观测地/窗口变化时自动重算并刷新日历、提醒与本地订阅；见 §7.1。
4. **凌掩优先提醒**：复用应用内过境提醒弹窗（`SatellitePassAlertCard` 管线）提醒本地可见凌掩；同一卫星同一时段凌掩优先并覆盖过境（应用内弹窗与现有 `satellite` 本地订阅提醒均不降级补发，无合格凌掩才回退过境）；现有本地通知/订阅管线纳入三种 `satellite-*` 并执行同一优先级；见 §8.1。
5. **全屏地图大屏小窗化（已实施）**：日月食/行星凌日/卫星凌掩/掩星/日历食域全屏地图在大屏设备上改为与位置选点一致的小窗呈现（共享 `MapDialogLayout`，`dialogMode` 包装）；见 §9.3。

### 0.3 二期工程（后续再议，不在当前实施范围）

- `WorkSchedulerExtensionAbility`/服务端任务等终止进程后的后台自动计算与机会式刷新（§7.2）。
- 系统级触达：系统日历（Calendar Kit）、Push Kit 云端推送主题/后台触达、桌面卡片、实况窗/表单、GNSS 地理围栏（§8.2）。
- 原生 `getAstronomyCalendarEvents` 直接返回凌掩事件、跨设备同步、外部 JSON 导入导出、上游化拆分 PR（§14.3）。

### 0.4 文档目录

1. 需求与范围（§1）
2. 总体架构（§2）
3. 事件分类与掩凌带语义（§3）
4. 计算引擎（§4）
5. 数据模型、ID 与存储（§5）
6. 数据来源、更新与许可（§6）
7. 后台计算与自动重算：一期/二期（§7）
8. 事件通知、订阅与提醒：一期/二期（§8）
9. 地图界面与大屏小窗布局（§9）
10. 事件跳转与星图预览（§10）
11. API 与语义 CLI（§11）
12. 权限、隐私与合规（§12）
13. 验证与回归（§13）
14. 实施状态与待办（§14）
15. 参考资料（§15）

---

## 1. 需求与范围

### 1.1 用户故事

1. 在给定日期范围与观测地附近查看可能可见的日食、月食、行星凌日、月掩星/月掩行星、小行星掩星、行星掩星/行星掩卫星与空间站/卫星凌日、凌月、凌行星。
2. 由软件用本地星表/历表/轨道数据端侧计算掩星与卫星凌掩预报，外部预报导入仅作可选对照。
3. 在内嵌/全屏地图看到可见带、中心线、南北界、不确定区/可见区、当前搜索半径圈，并点选任意位置得到“这里能不能看、几点、持续多久、目标多高”。
4. 对关注事件配置提醒与订阅（应用内弹窗、本地通知/订阅、手动单场提醒）；有本地可见凌掩时优先提醒凌掩而非同卫星过境。
5. 从事件、地图或日历一键跳转星图预览（精确时间/地点/FOV），退出恢复；卫星/掩凌事件有 OEM 时优先 OEM。
6. 查看来源、版本、历元、许可与置信度；离线核心可用；联网刷新为显式增强且登记 `NETWORK-INVENTORY.md`。
7. 把当前筛选设置下计算出的空间站凌掩结果保存/自动同步并导入天象日历；卫星数据更新时自动重算。

### 1.2 范围与状态表

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 日月食计算/详情/食域地图/最佳点与本地查看/降速星轨过场 | 已落地 | tab 7；桌面真值公式；worker 后台计算 |
| 行星凌日列表/示意图/统一详情/地图/本地接触 | 已落地 | tab 7；非地球视角支持 |
| 空间站/卫星凌日/凌月/凌行星走廊、筛选、卡片、详情、地图、本地重算、OEM 优先 | 已落地 | tab 10；worker 后台；OEM 窗口外 TLE/SGP4 回退 |
| 统一事件模型/适配/CLI/地图覆盖物/跨反经线 | 已落地 | `occultationEvents/map/format/diagram` |
| 月掩星/月掩行星/小行星/行星掩恒星/行星掩卫星本机预报 | 已落地 | tab 11；运行时星表索引；外部预报移入筛选弹窗作可选对照 |
| 预览与 OEM 一致性修复（精确时刻/站点/缓存/单一来源弧/对拍） | **已实施（2026-12-22）** | 见 §4.4、§10.2 |
| 保存条件结果导入天象日历 + `transit` 类别 | **已实施（2026-12-22）** | 见 §5.4、`ASTRONOMY-CALENDAR.md` |
| 进程内自动计算/卫星数据更新自动重算 | **已实施（2026-12-22）** | 见 §7.1 |
| 应用内凌掩提醒（复用 `SatellitePassAlertCard`，凌掩优先覆盖过境）+ 现有本地订阅/提醒纳入 | **已实施（2026-12-22）** | 见 §8.1 |
| 全屏事件地图大屏小窗化（与位置选点一致） | **已实施（2026-12-22）** | 共享 `MapDialogLayout`；`CalendarEclipsePetalModal` `dialogMode` 小窗包装，见 §9.3 |
| WorkScheduler/终止进程后台、系统 Calendar Kit、Push Kit、桌面卡片/实况窗、地理围栏 | **二期再议** | 未接入，见 §7.2、§8.2 |
| 原生 `getAstronomyCalendarEvents` 返回凌掩、外部 JSON 导入导出、跨设备同步、上游拆分 | **二期/后续** | 未实施 |

### 1.3 非目标与约束

- 不重写桌面已有且已验证的 Bessel/月食/行星凌日核心算法；OHOS 与其共享数据口径，以桌面结果为真值。
- 不引入新的公网端点；复用既有 TLE/OEM/星表镜像；离线可用为默认前提。
- 地图大陆区域按 GCJ-02 显示/反算，写回 store/Stellarium/事件几何前必须回 WGS84；不以文化分布图/可见区地图改变中国领土表述。
- 太阳事件在所有入口显示滤光/禁止裸眼警告，不提供自动指向太阳。

---

## 2. 总体架构

### 2.1 原生层

```text
src/core/occultation/OccultationEngine.*     掩凌引擎（日/月食本地与列表、行星凌日、卫星走廊/本地/带形、5 类本机掩星预报、外部预报存储/重算；线程局部上下文/取消）
src/core/occultation/StarCatalogIndex.*      运行时读取随包星表构建 lunar/sky 索引（无预构建 bin）
src/core/astro/AstroCalcContext.*            不可变时间/位置/行星/观测者旋转/大气快照（worker 纯计算）
src/core/astro/AstroEclipseGeometry.*        太阳 Bessel/最小距离/分类、月食 Newton 极值与接触（桌面真值移植）
src/core/astro/AstroTransitGeometry.*        行星凌日几何、本地接触、天球 PA
src/core/astro/AstroDeltaT.hpp               ΔT 快照
src/StelOhosAstroWorker.*                    AstroCalcWorker 单线程 latest-wins 作业
src/StelOhosAstroJobs.*                      地球/非地球食、凌日、食带、本地食况纯作业构造
src/StelOhosOccultationEngine.*              OHOS 适配：命令参数/JSON、TLE/OEM 快照、worker 提交、旧路径回退
src/StelMainView.cpp / StelOhosCommandCatalog.hpp  命令分发/JSON 兼容/CLI 目录
plugins/Satellites                            数据源与星图轨道/卫星图标（OEM 优先，`StationOemEphemeris`、`gSatWrapper`）
```

- 核心不得依赖 Qt GUI/ArkUI/OHOS NDK；线程安全依赖 `ASTRO_TLS`/thread_local 历表缓存与 `RotationElements::planetCorrections` 线程局部化（worker 与主线程并发安全）。
- OHOS 适配仍直接 include `plugins/Satellites` 头文件（快照构建/尺寸/OEM）；中性化重命名与上游拆分归后续，不在当前核心包内混入 ArkUI/CLI/中文硬编码。

### 2.2 ArkTS 分层（遵循 `AGENTS.md`）

- **纯派生 `common/derive/`**：`occultationEvents.ets`（统一事件/跳转计划/卫星适配）、`occultationView.ets`（保留条件/时间/站点校验的 `OccultationViewRequest`）、`occultationMap.ets`（覆盖物/图层/反经线）、`occultationFormat.ets`、`occultationDiagram.ets`、`occultationContacts.ets`（空间站凌掩仅凌甚）、`satellitePass.ets`（过境/将扩展凌掩提醒选择）；不读写 store/UI/NAPI。
- **状态 `state/`**：`AstroStore`、`SatelliteTransitStore`、`OccultationPredictStore`；新增（一期）保存结果/自动同步 store；只持数据与纯派生。
- **控制器 `capability/`**：`AstroCalcController`、`SatelliteTransitController`、`OccultationPredictController`（+ 自动同步/保存条目控制器）；不 import ArkUI/`@ohos.*`/`getUIContext()`，不接收整 store，自持计时/请求序号/取消；依赖 `CommandPort` 与最小 host hooks。
- **面板 `panels/astro/`**：`AstroPanel` 路由 `hub`/`eclipseTransit`/`satelliteTransits`/`occultationCalc`；feature 组件 `AstroEclipseTransit`、`AstroSatelliteTransits`、`AstroOccultationCalc`；共享 `OccultationEventsPanel`（卫星/预报列表与详情装配）、`OccultationResultCard`、唯一完整详情页 `OccultationDetailPage`（纯派生模型 `occultationDetailModel.ets`，同时服务天象日历结果详情）、`OccultationTransitDiagram`、`OccultationMapPreview`；`CalendarEclipsePetalModal` 复用为统一事件地图组件（显式 `mapMode:'eclipse'|'generic'`）。
- **宿主 `pages/MainWindowNativeNode.ets`**：只做控制器构造/桥接线/公共弹窗与覆盖层；新特性代码按归属下沉；`.id()` anchors 为跨会话契约，UI 改动后运行 `node scripts/check-ohos-ui-contract.mjs`。
- 状态管理只用 V1 `@Observed/@ObjectLink/@Prop`；不混 V2。

### 2.3 线程、请求与数据流

- 原生 worker 命令：`getEclipses`、`getPlanetaryTransits`、`getLunarEclipseMap`、`getSolarEclipseMap`、`getEclipseAtLocation`、`getSatelliteTransits`、`computeSatelliteTransitLocal`、`getOccultationBand`、`computeOccultationForecastLocal`、`predictLocalOccultations` 等经 `AstroCalcWorker`/`runOccultationWorkerJob`；主线程提交后立即返回，轮询读取 `pending/progress/total/unit/error` 或结果；重复同键读取同任务进度/结果，新任务取消旧活动槽；旧切片路径仅 `STELLARIUM_OHOS_ASTRO_WORKER=0`。
- 其余星历/曲线/时序/月相/天象长任务经 `CommandPort.requestLongRunning` 分片轮询；离开页面/切换请求发送取消。
- 桥接轮询：`QAbility` 待处理轮询上限约 1200 次（~96 s）；CLI 对 `getEclipses/getPlanetaryTransits/getAstronomyCalendarEvents` 等未显式 `--timeout` 默认 120000 ms。
- 缓存/状态：星空/掩凌状态在各 store；控制器持请求序号防串台；`SatelliteTransitController.load()` 起点使用设备当前系统 JD（`currentSystemJD()`），不跟随星图仿真时间；天文计算面板其余计算同样使用系统时间上下文（CLI 传 `jd` 时查询后恢复星图状态）。

---

## 3. 事件分类与“掩凌带”语义

| 类型 ID | UI 名称 | 遮挡体 → 目标 | 地面区域 | 主要图层 | 归属 |
| --- | --- | --- | --- | --- | --- |
| `solar-eclipse` | 日食（全/环/全环/偏） | 月球 → 太阳 | 本影/伪本影带/半影可见区 | 本影多边形、中心线、南北界、半影界线、升落线、昼夜线 | tab 7 |
| `lunar-eclipse` | 月食 | 地球影 → 月球 | 无窄带；夜半球/可见区 | 昼夜线、可见区、月下点 | tab 7 |
| `planetary-transit` | 水星/金星凌日 | 行星 → 太阳 | 昼半球可见 | 昼夜线、太阳照亮半球、日下点 | tab 7 |
| `satellite-solar-transit` | 卫星凌日 | 卫星 → 太阳 | 卫星视线地面走廊 | 中心线、南北界、不确定/可见区、搜索半径圈 | tab 10 |
| `satellite-lunar-transit` | 卫星凌月 | 卫星 → 月球 | 同上 | 同上 | tab 10 |
| `satellite-planet-transit` | 卫星凌行星 | 卫星 → 水/金/火/木/土/天王/海王 | 窄走廊 | 同上 | tab 10 |
| `lunar-occultation` | 月掩恒星 | 月球 → 恒星 | 月球可见半球（不画全球窄中心线） | 可见半球/夜半球、目标高度 | tab 11 |
| `lunar-planet-occultation` | 月掩行星 | 月球 → 行星 | 同上；掠掩带 V2 | 同上 | tab 11 |
| `asteroid-occultation` | 小行星掩星 | 小行星 → 恒星 | 标称带/中心线/南北界（有 σ 才画不确定区） | 带形、中心线、南北界、不确定区 | tab 11 |
| `planet-satellite-occultation` | 行星掩卫星 | 行星 → 行星卫星 | 行星可见半球（圆盘模型） | 可见区/昼夜线 | tab 11 |
| `planet-star-occultation` | 行星掩恒星 | 行星 → 恒星 | 行星可见半球（圆盘模型） | 可见区/昼夜线 | tab 11 |
| `unknown-occultation` | 外部预报未知类型（兼容） | — | 仅导入对照 | — | tab 11 |

- **语义**：掩凌带是地面可见区域，不是统一几何对象；可见区（半球/夜半球）、食带（本影/伪本影）、卫星走廊（视线走廊）、小行星影带各不相同；地图文案必须说清，不把全球事件时刻说成当地可见。
- **坐标**：WGS84 唯一存储/计算基准；UTC 瞬时 + IANA 时区展示；星历计算用 TT/TDB（复用 Stellarium ΔT）；视位置统一处理光行时/周年光行差/岁差/章动/顶心视差；卫星 TEME 经 IAU-2000B 章动 + EqEq 转平赤道/平春分点 of date 与太阳系历表比较。
- **天球切面 PA**：`skyOffsetPositionAngleDeg`（目标→卫星偏移）与 `skyTrackPositionAngleDeg`（卫星相对目标视运动，中心差分 0.5 s）均自天球北起向东量 0–360°；示意图统一北向上/东向左，真实 PA 无随机斜率；无方向旧事件回退统一朝向。
- **中国内容合规**：地图/地名/跨区域展示遵守官方术语与地理表述；文化分布仅作研究覆盖层；中国台湾地区/中国香港特别行政区/中国澳门特别行政区等按官方称谓；不因掩凌带/可见区绘图改变领土范围表述。

---

## 4. 计算引擎

### 4.1 基准与时间

- WGS84：`a=6378137.0 m`、`f=1/298.257223563`；地面路径 `h=0` 标 `pathHeightDatum:"WGS84-ellipsoid"`；本站点高度用观测地 MSL（`altKm=altitudeM/1000`）并在事件/跳转中显式传递。
- `core->getJD()` 按 UTC 瞬时（约定为 UT）；OEM/TLE 历元为 UTC；ΔT 由 `AstroDeltaT`/`core->snapshotAstroDeltaT()` 快照到 `AstroCalcContext`；记录 `deltaTSeconds`/来源，远期事件标 ΔT 不确定度。
- 观测地：扫描/预报使用明确 WGS84 站点（lat/lon/alt）；顶心几何不复用 `gSatWrapper::getAltAz()` 的全局地表缓存（星图另按 §4.4 修正缓存键）。

### 4.2 日月食

- 日食：沿用桌面 Bessel 公式（`solarBesselAt`/最小距离/分类）；`getEclipses` 输出全球事件（含非中心全/环/偏与混合→“中心食”分类）；`getSolarEclipseMap` 返回 `fieldEncoding:"bessel-basis-v1"` 与 73×15 Bessel 时间基样本（客户端连续食分场自适应等值线）；`getEclipseAtLocation` 按桌面 `generateSolarEclipsesLocal` 迭代（20 次、可见高度阈值 −0.3、日出日落修正、中心食 C2/C3 交换）返回食分/遮蔽率/持续时间/太阳高度/类型/接触时刻。
- 月食：`lunarEclipseMaximumAt`（0.1/86400 阈值 20 次迭代）与 `lunarEclipseContactAt`（0.00002 h 阈值 10 次迭代）对齐桌面；接触 P1/U1/U2/U3/U4/P4；`getLunarEclipseMap` 给 5 个接触时刻月下点；本地详情按站点给可见性（全/带食升/带食落/偏食/不可见）、食分/半影食分、折射后高度。
- UI 全屏/内嵌地图共用 `CalendarEclipseMapCard`/`CalendarEclipsePetalModal`；统一详情/接触条/时间过渡如 §10。

### 4.3 行星凌日

- 地球观测：`getPlanetaryTransits`（水星/金星多年扫描）输出 C1–C4、可见性、日下点、目标/遮掩体视直径、偏移/视运动 PA（天球北起向东量）；本地接触 `computePlanetaryTransitLocal` 与 `computeOccultationLocal {"kind":"planetary-transit"}`；非地球观测点使用 `AstroCalcContext` 非地球分支。
- 列表卡复用 `OccultationTransitDiagram` 飞掠示意图；详情/内嵌与全屏地图接入统一事件模型（`occl:planetary-transit:sun:<planet>:<UTC秒>Z`）。

### 4.4 空间站/人造卫星凌日、凌月、凌行星

- **传播**：本地 TLE 目录/导入 + CCSDS OEM（用户导入 > 官方在线）；`SatelliteInput.propagateTeme` 在 `oemCoversJd(jd)` 覆盖时用 `StationOemEphemeris::evaluateTeme`（五次 Hermite 拟合 J2000 + 岁差/章动/时间系转换到 TEME），否则回退 `gSatTEME`(SGP4)；`SatContext::propagate` 再把 TEME 转平赤道/平春分点 of date。星图 `gSatWrapper::setEpoch` 同样 OEM 优先。
- **角半径/条件**：卫星角半径 `asin(R_sat/d)`；目标角半径由视距离/半径给出；凌条件 `sep(t) < θ_target + θ_sat`；中心线/南北界用三维几何+黄金分割细化；近旁未穿视面事件保留（`durationSec:0`、`localVisible:false`），给最近中心线点 `bestPoint` 与 `nearestDistanceKm`。
- **扫描参数**：卫星 CSS 48274/ISS 25544/哈勃 20580/BlueWalker 3 53807/自定义 NORAD；目标太阳/月亮/水星/金星/火星/木星/土星；半径默认 50 km（档位 1–10 步长 1、10–130 步长 20、200/300/500 km）；天数 1/3/7/15 天；最低目标高度 0–60°；本地可见性；结果上限 60（原生允许 1–100）、跨度上限 15 天。
- **OEM 元数据**：事件/本地/带形/状态含 `propagationSource`（`oem|tle|hybrid`）、`oemAvailable/oemActive/oemSource/oemOriginator/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemPoints/oemSegments/oemUserImported`、`confidence`（OEM `high`，hybrid `medium`，TLE 按年龄 high≤2d/medium≤7d/low≤14d/stale>14d）与 `revision`。2026-12-22 设计修订：`oemActive` 仅表示事件/本地时刻覆盖；`revision` 加入 OEM 轨道指纹与 `oemCatalogEpoch`；跨 OEM 边界不笼统显示全程 OEM（见 §10.2）。
- **事件 ID/时间**：`occl:satellite-<solar|lunar|planet>-transit:<target>:<NORAD>:<YYYYMMDDTHHMMSSZ>`（秒级仅作稳定 ID/展示）；精确 `maxJd` 保留；2026-12-22 设计新增 `bestJd`（走廊最近点精确时刻）并明确局部量站点 `site{lat,lon,altKm}`（见 §10.2）。
- **星图轨道预览**：`computeOrbitPoints`/`drawOrbit` 经 `gSatWrapper` 采样（OEM 优先），实线=过去/虚线=未来以卫星实时位置投影锚定；2026-12-22 设计改为单一传播源弧（OEM 窗口边界截断而非中途切 TLE）并按站点/OEM 代次失效缓存（见 `SATELLITE-PANEL-ORBIT-UX.md`、§10.2）。
- **尺寸**：ISS ~109 m、CSS ~50 m 保守值、HST ~13.2 m、BlueWalker 3 ~8 m；其余按 RCS 等效直径，无尺寸不生成伪带（`skippedSatellites`/`skippedNoSizeCount`）。

### 4.5 掩星本机预报（tab 11）

- **星表索引**：`StarCatalogIndex` 首次使用时解析 `defaultStarsConfig.json` 与启用的 `stars_0..4*.cat`，共享记录存储，导出 lunar（黄纬 ±7.5°、|mag|≤12；对应旧索引 244,494 颗）与 sky（全天 |mag|≤11；932,359 颗）有序视图，源版本 v27；只跳过未勾选星表，缺失/损坏返回明确错误；启动引导清理旧预构建 bin（`LEGACY_OCCULTATION_DATA_FILES` + marker）。
- **月掩恒星**：ELP2000-82B 月球 + 运行时 lunar 视图；站点顶心最小角距 + 二分/Newton 求 D/R（目标 0.01 s），输出 D/R、持续时间、最小角距、接触 PA/月尖角、月相/照亮、升降高度、太阳高度、`nearGraze/grazeCandidate`；平均月缘模型（V2 月缘地形暂缓）。
- **月掩行星**：ELP2000-82B + VSOP87 水/金/火/木/土/天王/海王；外切接触与近掠候选；输出目标/月球角直径、分离角、目标/月球/太阳高度、月相、月下点、接触 PA/月尖角。
- **小行星掩星**：`asteroid-pack-v1`（344 颗；34 已知直径/310 估计；无可靠 σ 不伪造 Rank/概率）；近日历元（±1200 天）太阳+八大行星 RK4 数值积分 + 0.5 天 Hermite 插值，过旧历元降级开普勒并标低置信度；运行时 sky 视图 RA/Dec 分桶 + 视差/带宽搜索；WGS84 圆柱-椭球求交生成中心线/南北界，站心接触根求解；输出 D/R、时长、弦长、星等下降、带距/带内、高度、置信度、数据历元。
- **行星掩恒星**：VSOP87 行星 + 运行时 sky 视图，几何圆盘模型，输出分离角、接触 PA/月尖角（适用时）、高度等。
- **行星掩卫星**：随包主要行星卫星历表（L1/TASS17/GUST86/Kepler：木 4、土 8、天王 5、海王 2、火 2、冥王星 1）；圆盘模型忽略光环/大气；本机事件 `supportsLocalRecompute:false`（仅可见性，不伪造接触时刻）。
- **外部预报对照**：`occultation-forecasts.json`（`ohos-occultation-forecast-v1`，兼容别名）；收纳在筛选弹窗「外部预报（可选）」，校验失败计数、替换/删除、站点重算 `computeOccultationForecastLocal`；不冒充本机计算。
- **精度/限制**：平均月缘、小行星等效圆直径、轨道误差、TLE 年龄、OEM 窗口与数据包历元必须在 UI 明示；无可靠误差不显示概率/Rank；行星掩卫星不展示虚假接触。

### 4.6 置信度与误差表达

- `confidence`：`high|medium|low|stale` 综合来源（OEM/TLE 年龄/本地预报数据版本/数据包历元/误差）。
- 事件/详情/提醒必须显示数据来源、版本、历元/有效窗口与“事件前复核”提示；`stale` 不用于可靠推荐/提醒；太阳事件显示安全警告；月掩近掠标“平均月缘需边缘地形确认”。

---

## 5. 数据模型、ID 与存储

### 5.1 统一事件模型（ArkTS `occultationEvents.ets`）

- 统一 `OccultationEvent` 字段：`id/kind/subtype/title/jdUtc/observerPlanet/target/occulter/localVisible/bestPoint/geometryAvailable/bands/angularDiameterArcsec/durationSec/targetAngularDiameterArcsec/maxJd/ingressJd/egressJd/tleAgeDays/propagationSource/oemAvailable/oemActive/oemSource/oemOriginator/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemPoints/oemSegments/oemUserImported/satelliteId/supportsLocalRecompute/source/provider/product/version/license/attribution/revision/confidence/skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg/skyDirectionSource/legacyKind/legacyJd` 等；新增 2026-12-22 设计字段 `bestJd`、局部量站点与 `observerAltitudeM`（见 §10.2）。
- 卫星事件字段沿用 `getSatelliteTransits` 输出（`StellariumTypes.SatelliteTransitItem`）；预报事件字段见 `CLI.md` 各 `predictLocalOccultations` 条目；列表卡/详情/地图/日历消费同一事件模型。
- 2026-12-22 设计新增 `AstronomyCalendarEvent.satelliteTransit` 嵌套元数据用于日历投影（见 `ASTRONOMY-CALENDAR.md`）。

### 5.2 事件 ID 与 revision

- 稳定 ID 前缀 `occl:`：日月食/行星凌日/卫星凌日/月掩/小行星/行星掩卫星/行星掩恒星各按 `CLI.md` 约定；卫星/月掩等 ID 中的 UTC 秒 token 仅用于稳定标识与显示，不用于精确计算时刻（精确值由 `maxJd`/`bestJd`/`greatestJdUTC` 携带）。
- `revision`：几何/数据版本；当前 OEM 为 `oem-<validUntil>|geom-1`、TLE 为 `tle-<epoch>|geom-1`，本机预报含星表/历表/模式版本（如 `hip-gaia3-v27|elp82|mean-limb`）；2026-12-22 设计扩展 OEM revision 含轨道指纹与 `oemCatalogEpoch`（见 §10.2），ID 不变。
- 提醒/日历/通知绑定 ID；数据更新按 ID 替换不重复。

### 5.3 存储现状

| 数据 | 位置/形态 | 说明 |
| --- | --- | --- |
| 星表索引 | 内存运行时构建（`StarCatalogIndex`） | 无预构建 bin；随包 `stars/hip_gaia3` |
| 小行星数据包 | `data/ohos/occultation/asteroid-pack-v1.json/.meta.json` | 344 颗；构建脚本 `scripts/build-occultation-asteroid-pack.py` |
| 小行星根数快照 | `data/asteroid_elements.json`、`data/ssystem_minor.ini` | 随包历表/半径数据 |
| 外部掩星预报 | `<userDir>/occultation-forecasts.json` | `ohos-occultation-forecast-v1`；导入/替换/删除原子写 |
| 本机预报结果 | 内存 `g_lastLocalPredictions`（加锁） | 进程内；UI store 持当前结果 |
| 卫星目录/TLE/OEM | 卫星数据目录：`satellites.json`、`user_oem.json`、`stations_oem.json`、本地 TLE 导入 | 用户导入 OEM > 官方在线；保留旧版回退 |
| 卫星凌掩设置 | Preferences `stellarium_satellite_transit_settings/settings` | `selectedSats/targets/customIds/radiusKm/days/minAltitudeDeg/localVisibleOnly`；启动恢复并按需重扫 |
| 天文计算缓存 | 内存（`s_calendarCache`、worker 活动槽/待处理工作缓存、AstroCalcController 页签缓存） | 跨月/跨任务缓存按需失效；代码版本/路径变化需清理 |
| 保存条件结果（一期） | 计划 `filesDir/satellite_transit_saved_v1.json` | 原子写、条数/大小上限、schemaVersion；见 §5.4 |
| 掩凌地图/详情状态 | store（`transitMapOpen`/`mapOpen`/`eclipseMapData`） | UI 状态不持久化 |

- 写入统一：临时文件→替换；失败保留旧版；不把精确位置写入日志；CLI 只返回显式请求的站点/参数。

### 5.4 保存条件与结果快照（一期）

- 结构/字段/上限/滚动窗口/自动同步条目见 `ASTRONOMY-CALENDAR.md` 2026-12-22 节：`SatelliteTransitSavedEntry { schemaVersion, id, name, includeInCalendar, autoSync?, windowMode:'fixed'|'rolling', autoUpdate?, condition{observer{planet,latitude,longitude,altitudeM,label?}, fromJd,toJd, satellites, targets, customIds, radiusKm, days, minAltitudeDeg, localVisibleOnly}, result{resultId, generatedAt, sourceKind, warnings, skippedSatellites, eventCount, truncated, sourceFingerprint?, lastSuccessAt?, lastAttemptError?, items[]}, fingerprint, updatedAt }`。
- 自动同步条目 `auto-current`：当前筛选设置 + 当前观测地 + `[now, now+days]` 滚动窗口；手动命名条目默认 `fixed` 不静默改写；同条件指纹覆盖更新；日历只读快照投影不重扫。

---

## 6. 数据来源、更新与许可

### 6.1 人造天体 TLE/OEM

- TLE：本地目录/导入 TLE、CelesTrak 兼容组源、自建镜像（`skyinstrument.cn/v1/catalogs/satellites/*`），保留 CelesTrak/18 SDS/US Space Force 署名、历元、SHA-256、回退；刷新/导入后 `SatelliteStore.notifyCatalogUpdated()` 触发日历/提醒/自动重算（一期）。
- CCSDS OEM：CSS（CMSE/BACC 官方）、ISS（NASA JSC TOPO OEM）等经官方在线缓存 `stations_oem.json` 或用户导入 `user_oem.json`（KVN/XML/ZIP/GZ，多坐标系/时间系自动换算，五次 Hermite J2000/EME2000→TEME，`StationOemEphemeris`）；用户导入覆盖官方；移除后回退官方/TLE。有效窗口由 `StationOemTrack::coversJd` 判定。
- 精度：SGP4 几天沿轨误差数十公里；事件前数小时中心线约百米/时间零点几秒；OEM 窗口内高精度；窗口外/其他卫星按 TLE 年龄降置信度并提示更新/复核。

### 6.2 星表、历表与小行星包

- 星表：随包 `stars/hip_gaia3` 的 `defaultStarsConfig.json` + `stars_0..4*.cat`（V≈−2～12），运行时索引（lunar 244,494 / sky 932,359，源 v27）；不再分发预构建 `.bin`；旧安装残留清理。
- 历表：ELP2000-82B 月球、VSOP87 行星、主要行星卫星表（L1/TASS17/GUST86/Kepler）、Stellarium ΔT；均随包/核心现有实现。
- 小行星包：344 颗（34 已知直径、310 H+反照率 0.15 估计，标 `diameterKnown:false`）；无可靠 σ 不伪造概率；轨道来自随包历元/元素快照。

### 6.3 更新优先级、网络与安全

- 更新优先级：用户显式导入 > 最近有效缓存/随包镜像 > 境内静态镜像 > 上游；所有网络请求登记 `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json`；HTTPS、大小上限、超时、ETag/Last-Modified、SHA-256、schema 校验、原子替换、旧版回退；压缩包限制解压大小/文件数、禁路径穿越。
- 离线构建/离线模式拒绝远程刷新，仅本地导入/计算；联网增强需用户显式动作 + 隐私说明 + 本地回退；不上传精确位置/设备 SN/序列号/账号。
- 一期新增功能（日历导入/自动重算/凌掩提醒/保存快照）不新增网络行为。

### 6.4 许可与署名

| 数据 | 署名/注意 |
| --- | --- |
| CelesTrak/TLE | CelesTrak / 18 SDS / US Space Force；保留历元/校验/来源 |
| CCSDS OEM | 官方来源（NASA JSC TOPO / CMSE-BACC 等）与用户导入来源；不伪造 OEM 来源 |
| Gaia/Hipparcos 星表索引 | ESA/Gaia/DPAC / Hipparcos；随包元数据 |
| JPL Horizons/MPC/小行星包 | 构建期数据来源与许可核对；无可靠 σ 不生成概率 |
| IOTA/ILOC/LuckyStar 外部预报 | 仅可选对照，保留原作者/来源/许可 |
| 花瓣地图 | 华为地图署名/条款，仅在线底图；大陆 GCJ-02 显示不写回 |
| 卫星尺寸/亮度 | 标准 RCS/stdMag/官方尺寸估算，标未知不伪造 |

---

## 7. 后台计算与自动重算：一期 / 二期

### 7.1 一期（已实施 2026-12-22）：应用进程存活期间的 worker 自动计算与自动重算

- **条件来源**：当前筛选设置（`SatelliteTransitController.settingsJson()`）+ 当前 Earth 观测地（lat/lon/alt）+ 当前设备系统时间滚动窗口 `[now, now+days]`；结果写入自动同步条目（`auto-current`，`windowMode:'rolling'`，`includeInCalendar` 跟随用户“自动导入天象日历”开关），不覆盖手动命名快照。
- **触发时机**（应用进程存活 + 引擎就绪 + 隐私同意 + Earth 观测点）：
  1. 应用启动/回到前台/引擎就绪；
  2. 当前筛选设置应用/恢复变化；
  3. 观测点或海拔变化；
  4. 卫星数据更新：`SatelliteStore.notifyCatalogUpdated()`（在线目录刷新、TLE 导入、OEM 导入/移除）及 OEM 有效窗口/TLE 历元/来源指纹变化；
  5. 自动同步快照窗口过期/滚动（当前系统时间推进出原窗口）。
- **调度**：事件合并防抖（约 800–1500 ms）+ 单飞 + 最新优先；复用 worker `getSatelliteTransits`（`requestLongRunning`，可取消）；同一时刻只允许一个自动扫描，新触发取消/替换旧任务；不阻塞 Qt 主线程/星图/面板；失败保留上次有效快照与 `lastSuccessAt`，记录 `lastAttemptError` 并指数退避，不清空日历。
- **worker 单活动槽协调（`AstroWorkerCoordinator`）**：宿主注入单一纯状态机；卫星手动扫描/本地重算/保存条目重算/跳转/探测、掩星本机预报/本地重算/探测、日月食/行星凌日/食带地图长任务作为前台租约，开始时令后台自动同步/自动月掩失效并停表（不额外发送 cancel，避免误取消前台新任务），全部前台结束后恢复后台按需调度；卫星自动同步与日历自动月掩各自只持有一个后台租约，前台或另一后台运行时让路并延迟重试。保存条目重算区分触发来源：自动/目录更新/`autoUpdate` 等自动触发把滚动或固定条件的 `days` 与 `toJd` 收敛到 5 天，手动重算保留 15 天；宿主观测地上下文由 `resolveEarthObserverContext()` 统一地球观测点门控与回退。
- **成功后处理**：原子替换自动条目快照（记录实际 `fromJd/toJd`、`generatedAt`、站点、来源/TLE/OEM revision、`warnings`）并落盘；刷新天象日历叠加（`refreshSavedTransitOverlay()`）；重选应用内凌掩/过境提醒候选；重排现有本地订阅提醒（`NotificationController.refreshSubscriptions()`）。
- **手动快照**：命名条件 + 快照默认不随星历更新静默替换；显示过期/需重算状态，用户可手动“重新计算并更新”或显式开启 `autoUpdate`。
- **不触发扫描**：仅浏览/翻页/切换日历月份、切换语言、打开详情、设置手动提醒；日历只读本地快照做纯内存投影。
- **边界**：一期“后台自动计算”仅指应用进程存活时的 worker 后台自动任务，不是应用被杀后的系统后台调度。

### 7.2 二期：系统级后台（再议）

- `WorkSchedulerExtensionAbility` 机会式任务（每日窗口、持久化、条件约束）只做数据下载/校验/标记 `computePending=true`，不初始化 Qt/不生成完整路径/不重建全部提醒；应用前台恢复时补偿完整计算。
- 服务端静态目录/每日任务（派生事件目录）与 Push 仅作为后续评估方向；需遵守 `SERVER-SECURITY.md`，不开放公网端口、不发送精确位置/设备标识。
- 长时任务不可用于静默后台同步；`reminderAgentManager` 只做精确提醒不做计算；不承诺“每天”保证，写清平台限制。

### 7.3 缓存失效

- 应用升级、schema/资源版本变化、TLE/OEM 目录变化（revision/sourceFingerprint/`oemCatalogEpoch`）、观测地/海拔/时区变化、系统时间变化、订阅/筛选变化、数据过期/许可状态变化、事件 revision 变化、地图底图/主题/语言变化（仅显示不改变几何）。
- 一期新增：保存条目删除/禁用/重算/自动同步完成、日历语言变化 → 重建投影；命名浏览器月份不使缓存失效。

---

## 8. 事件通知、订阅与提醒：一期 / 二期

### 8.1 一期（已实施 2026-12-22）：复用现有应用内提醒与本地通知/订阅能力

#### 8.1.1 应用内凌掩/过境提醒弹窗（复用 `SatellitePassAlertCard`）

- 复用现有宿主管线 `MainWindowNativeNode.refreshUpcomingSatellitePassPrompt()` / `satPromptEvent` / 60 s 扫描 / 30 分钟提前窗口 / `satPromptDismissedId` / `SatellitePassAlertCard`（3D 地球与轨道环、倒计时、关闭、跳转动画），不新建平行弹窗。
- 选择器泛化为 `pickUpcomingSatelliteAlert(events, now, dismissedId, liveViewEventId, windowMs)`：候选含 `satellite-pass` 与本地可见凌掩（三种 `satellite-*`，`satelliteTransit.localVisible === true`，计算/保存站点与当前观测地一致）。
- `SatellitePassAlertCard` 增加凌掩模式：标题“卫星 + 凌日/凌月/凌行星”、目标、精确实时时刻/倒计时、目标高度、持续时间、来源/置信度、凌日太阳安全警告；主按钮“查看星图”调用统一 `executeOccultationView`（精确 `maxJd`/`bestJd` 与站点）；关闭按物理事件 ID 记录；不提供过境实时实况窗切换。
- **优先级（凌掩 > 过境，覆盖原有过境推送）**：同一卫星且本地可见凌掩时刻落在该卫星过境窗口 `[satStartAt, satEndAt]` 内（约 2 分钟数值容差）时，移除被覆盖的过境候选；有关联凌掩只显示凌掩；无合格凌掩才降级为原过境弹窗。关闭凌掩弹窗不降级补弹过境；凌掩过期或不再本地可见后过境恢复。多个保存条件产生同一物理凌掩按物理事件 ID 去重。
- 开关复用 `inAppSatellitePassAlertEnabled`（语义扩展为“空间站过境/凌掩应用内提醒”，保留 key 兼容）；仅应用前台且引擎就绪时触发。

#### 8.1.2 现有本地通知/订阅管线（`NotificationController` + `AstronomySubscriptionFeedLoader` + `AstronomySubscriptionPolicy` + `AstronomyNotificationTiming` + `reminderAgentManager`）

- `AstronomySubscriptionFeedLoader.load('satellite')` 除 `getSatellitePasses` 外，合并本地可见凌掩事件（来自保存/自动同步快照，按当前观测地）；`AstronomySubscriptionPolicy.subscriptionCandidates()` 的 `satellite` 类别接受三种 `satellite-*` kind，并执行与弹窗相同的“凌掩覆盖同卫星过境”过滤（覆盖过境不注册提醒；同物理凌掩去重；无凌掩时过境照常）。
- `AstronomyNotificationTiming`：`topicOfEventKind()` 将三种 `satellite-*` 归入 `satellite`；`isMajorAstronomyEvent()` 纳入；`resolveReminderTimingPlan()` 给凌掩使用短提前量（跟随 `passLeadMinutes` 或默认 10 分钟，受静默时段约束）；文案包含目标、精确时刻、来源/置信度与保存地点可见语义，凌日附滤光安全警告。
- 手动单场提醒沿用 `NotificationController.toggleEventReminder`/`scheduleEvent` 与 `eventId` 去重；通知点击落地经 `CalendarLandingController` / `common/derive/calendarLanding.ets` 识别 `occl:satellite-...` 与 `event.satelliteTransit`，定位日历凌掩事件/统一预览，不误走 `Sun/Moon` 普通目标或过境实时分支。
- 既有 `satellite-pass` 行为、勿扰/静默时段/权限/每日条数限制、现有云推送 `CloudPushSubscriptionService` 主题保持不变；一期不新增 Push Kit 主题、不写系统日历、不做桌面卡片/实况窗凌掩提醒。

#### 8.1.3 提前量与通知内容（卫星凌掩）

- 提前量默认（现有本地模式可用）：凌掩/过境使用 `passLeadMinutes`（默认 10 分钟）或普通事件提前量；手动提醒按用户选择；勿扰时段与每日条数沿用现有策略。
- 通知内容必须含：事件类型、卫星/目标、地点、精确本地时刻、目标高度/持续时间、距中心线或本地可见性、数据来源/年龄/置信度；太阳事件附“禁止裸眼/无滤光片观测太阳”；`stale`/低置信度不写“可靠可见”或直接不注册。

### 8.2 二期：系统级推送与卡片（未接入，再议）

- **系统日历（Calendar Kit）**：推送到系统日程/订阅（事件提醒、去重、更新/取消、权限流程）——二期评估。
- **Push Kit 云端推送**：按类别/粗区域（不含精确坐标/设备标识）推送“即将发生”，需配额/权益/隐私评审；不把推送当数据同步通道。
- **桌面卡片/实况窗/表单**：过境/凌掩倒计时与跳转；与 `SatellitePassAlertCard` 共用纯派生模型，不在卡片内做完整计算。
- **GNSS 地理围栏**：站点围栏（到达观测点提醒）优先，走廊近似圆链后置；需后台定位权限，不强求。
- **跨设备/外部导入导出**：保存条件/结果 JSON 导出/分享/同步——二期再议。

### 8.3 订阅/提醒通用原则

- 事件 revision 变化/取消/过期：取消旧提醒并按新事件重排；不静默把旧时间配新星历；失败在 UI 显示；勿扰/权限/条数上限沿用现有策略。
- 同一事件同一提前量只提醒一次；同一天同类事件默认条数受限可配置；不复用代理提醒做营销。
- 提醒点击不得直接改全局时间/位置，先展示详情/确认；跳转复用统一 `executeOccultationView`。

---

## 9. 地图界面与大屏小窗布局

### 9.1 组件与入口

- 统一地图组件 `CalendarEclipsePetalModal`（在线花瓣地图 3D 球 + 离线 Canvas/本地地球球回退；观测点/最佳点/月下点、阶段/接触选择、图层筛选、点选本地食况/卫星本地重算、上一/下一事件、搜索半径圈 `addCircle`、外部导航、宽屏内部分栏）。
- 入口：tab 7 日月食 `CalendarEclipseMapCard`（`AstroEclipseTransit`）与行星凌日详情 `transitMapModal`；tab 10/11 与天象日历结果详情统一经 `OccultationDetailPage` 的内嵌 `OccultationMapPreview` → `bindContentCover` 通用 `CalendarEclipsePetalModal({ mapMode:'generic' })`（日历单事件无切换箭头/筛选，tab 10/11 保留过滤、多事件切换、探测/模拟回调；overlay 就绪前显示可关闭加载占位）；天象日历日/月食 `CalendarEclipseMapCard` → `zoomModalBuilder`。
- 覆盖物派生：`occultationMap.ets`（带形/中心线/南北界/不确定区/可见区/昼夜线/观测点/搜索半径圈；测地线标志与填充一致；跨反经线按经度裁剪闭合）；地图点击坐标经 `rectifyCoordinate` 回算 WGS84，不自动改全局观测点。

### 9.2 手机布局

- 全屏地图：顶部唯一玻璃卡（返回/标题/副标题 + 图例或事件切换/筛选）、地图全屏、右侧图标列（定位/重置/外部导航/缩放等）、底部卡（食况模拟卡或通用事件卡/图例）；避让状态栏/导航条安全区；夜间模式覆盖 `mapNightTint` 且控件可读；打开后 500 ms 内忽略穿透首击。

### 9.3 大屏/平板布局：与位置选点一致的小窗呈现（检查结论与落地实现）

**位置选点现有逻辑（参考基准）：**

- 宿主 `MainWindowNativeNode` 在根 `Stack` 内直接渲染 `LocationFullScreenMap`（`location-map-overlay`，zIndex 200）：当 `isExpandedLayout`（大屏/展开态）时 `width = panelWidth`、`height = expandedPanelUsableHeight()`、`position = expandedMainPanelLeft(EDGE_MARGIN, panelOffsetX), EDGE_MARGIN`、`borderRadius 24`、`clip(true)`，并传 `dialogMode: isExpandedLayout`、`expandedLayout`、`skyWidth/skyHeight`；左侧面板区域变成浮窗，右侧星空仍可见；手机仍为 `100% × 100%` 全屏。
- `LocationFullScreenMap` 在 `dialogMode` 下：安全区用 `mapChromeSafeInset(inset, true)`，`mapChromePadding(..., dialogMode=true, wide=false, ...)`；地名标签/相机投影用 `onAreaChange` 实测容器 `measuredWidth/measuredHeight`；不展示仅大屏（`expandedLayout && !dialogMode`）的侧栏/宽度分支；背景透明圆角与阴影/边框由外层承载。

**当前事件全屏地图实现（检查结果）：**

- 日月食/行星凌日/卫星凌掩/掩星/日历食域地图全部复用 `CalendarEclipsePetalModal`，但均由各自入口用 `bindContentCover(...)` 打开：`AstroEclipseTransit.ets`（`transitMapModal`/`overlayCover` 与 `CalendarEclipseMapCard`）、`OccultationDetailPage.ets`（`resultMapModalBuilder`，统一 tab 10/11 与日历结果详情，使用 `mapMode:'generic'`）、`CalendarEventVisuals.ets`（`CalendarEclipseMapCard.zoomModalBuilder`）。
- `CalendarEclipsePetalModal` 根 `Column` 固定 `.width('100%').height('100%')`；`isWideLayout` 在 `aboutToAppear()` 取 `display.getDefaultDisplaySync()` 宽度 `>= 720vp`，不是当前窗口/面板容器宽度；无 `dialogMode`/`expandedLayout`/`panelWidth` 属性；`safeTop()/safeBottom()` 固定 `mapChromeSafeInset(inset, false)`；`applyMapPadding()` 固定 `mapChromePadding(..., false, this.isWideLayout, ...)`；底部食况/通用卡片按 `isWideLayout` 分左右/底部布局。
- 结果：大屏（平板/展开态/2in1/悬浮窗）打开事件全屏地图时会 `bindContentCover` 覆盖整个窗口，而不是位置选点那样的面板区域浮窗；面板右侧星空不可见；`isWideLayout` 依据整块默认显示器/整窗宽度，自由窗口或分屏宽度与显示宽度不一致时布局判断可能错误；小窗化后若不改内部分支，宽屏左右分栏会挤在窄窗内。
- 另：`AstronomyCalendarPanel` 内经 `CalendarEventVisuals` 打开的地图、tab 7 的 `CalendarEclipseMapCard` 与行星凌日地图、tab 10/11 的地图均属同一问题，需要统一处理，不能只改某一个入口。

**落地实现（2026-12-22）：** 已新增共享 `common/derive/mapChrome.ets` 的 `MapDialogLayout`/`makeMapDialogLayout`，宿主计算 `eventMapDialogLayout()` 并透传 `mapDialog` 到 `AstroPanel`/`AstronomyCalendarPanel` → `AstroEclipseTransit`/`AstroSatelliteTransits`/`AstroOccultationCalc`/`OccultationEventsPanel` → `CalendarEclipsePetalModal`；`CalendarEclipsePetalModal` 新增 `isDialogMode()`，在 `dialogMode` 下于原覆盖层内渲染与位置选点一致的面板坐标/尺寸小窗（圆角 24、裁剪、阴影、透明外层根、紧凑底部卡布局、`dialogMode` 安全区与内边距），`isWideLayout` 改用容器实测宽度；手机保持全屏。事件地图入口仍经 `bindContentCover`，待二期评估改为宿主根 Stack 非模态 overlay。

1. **统一大屏小窗容器（与位置选点同几何）**：事件地图在大屏/展开态以面板区域浮窗呈现：`width = panelWidth`、`height = expandedPanelUsableHeight()`、`position = expandedMainPanelLeft(EDGE_MARGIN, panelOffsetX), EDGE_MARGIN`、圆角 24、clip；手机/非展开态保持全屏。优先把打开的 event map 叠加层提升到宿主根 `Stack`（类似 `location-map-overlay`，非模态、可透出右侧星空）并由统一 map-overlay 控制状态/当前事件来源；若一期先保留 `bindContentCover`，也必须在覆盖层内复刻同尺寸/位置的小窗并显式传 `dialogMode`，不能继续铺满全屏。
2. **`CalendarEclipsePetalModal` 增加 `dialogMode`/容器宽度适配**：`isWideLayout` 改为按实测容器宽度/传入布局判断（`dialogMode` 下窄窗使用手机式底部卡布局，不启用大屏左右分栏）；`safeTop/safeBottom` 与 `mapChromePadding` 传入 `dialogMode`；标签/相机 padding 用实测 `measuredWidth/measuredHeight`；地图底图/覆盖物仍按 WGS84/GCJ-02 坐标转换与现有 500 ms 防穿透逻辑。
3. **布局信息透传**：`AstroPanel`、`OccultationEventsPanel`/`AstroEclipseTransit`、`AstronomyCalendarPanel`/`CalendarEventVisuals` 从宿主接收 `isExpandedLayout`、`panelWidth`、`panelOffsetX`、`expandedPanelUsableHeight`、`skyWidth/skyHeight`（或通过统一挂载点），不在子面板重复推断设备类型。
4. **回归**：手机全屏地图与现有 `.id()` anchors 不变；大屏小窗下地图顶栏/图例/底部卡/点选重算/模拟此地/外链/关闭手势正常；切换展开/折叠/悬浮窗尺寸后尺寸与 `isWideLayout` 同步；位置选点行为不变。

### 9.4 图层、性能与离线

- 图层：带形填充、中心线、南北界、不确定区、昼夜线/照亮半球、观测点、最佳点、月下点、搜索半径圈；图例统一（品红圈=当前搜索半径）；窄带（卫星凌行星/小行星掩星）填充与界/中心线均使用测地线；跨昼夜/跨反经线裁剪闭合。
- 性能：覆盖物仅首尾/接触关键点传回并简化；卫星默认视野拟合搜索半径圈；地图操作/点击只对当前选中事件重算；大量点不逐帧重建；LRU ≤50 MB（按需加载）。**2026-12-22 落地：** 日/月食、掩星、卫星凌星、行星凌日统一由 `common/derive/eclipseMapScene.ets` + `occultationMap.ets` 生成 `OccultationMapOverlay` 场景，`capability/MapSceneController.ets` 持有有界 LRU（16 个场景/权重预算）与单飞缓存，`bridge/ohos/MapSceneWorkerPort.ets` 通过 TaskPool 在后台线程运行 `MapSceneConcurrent.computeMapScene`（调用前对 ArkUI Proxy 做 JSON 扁平化）；组件 build/onWillApplyTheme/Canvas.onReady 不再直接调用轮廓/可见半球构建，图层开关只从缓存场景筛选可见层，主题切换只重绘。`StellariumTheme` 的日/夜 `ThemeSlots` 改为缓存单例，降低宿主重建时的主题槽写入。
- 离线/失败：花瓣地图不可用自动切本地地球球/离线 Canvas 平图；底图缺失/隐私未同意/前台门禁时显示可重试错误而非静默空白；外部导航复用宿主导航/地图选择面板。

---

## 10. 事件跳转与星图预览

### 10.1 统一执行器与时间过渡

- 所有事件（日月食/行星凌日/掩星预报/卫星凌掩/地图“模拟此地观测”）经 `executeOccultationView` 与 `TimeTransitionController.animate()`：距离 >10 天先 `setJD` 收缩到目标前 10 天再由原生高速率推进最后 10 天（预置不能用清零速率的 `setTimeToJD`），3–10 天按实际天数原生高速率推进，<3 天逐帧 smoothstep；过渡前清空选中并临时拉宽 FOV 以满足星轨条件；到达后保持暂停，选中目标/FOV 并恢复/设置图层；退出恢复进入前时间/地点/速率/选中/FOV/临时图层，不写持久设置。
- 日食默认移动到最佳观测点（`local` 留当前点）；月食/非地球保持当前点；卫星“当前地点/前往走廊点/地图模拟”不静默写全局观测点（临时地点退出恢复）；掩星“本地查看/前往预报点/地图模拟”。
- 深链 `skyinstrument://occultation/event/<id>?phase=max&site=current|map`、`/map/<id>?site=lat,lon,alt`、`/reminder/<id>?lead=10` 解析入 AppStorage 路由，冷启动隐私未同意先挂起；事件不存在/过期提示最近列表；日历/通知使用稳定 `eventId`。
- 星图预览：暂停时间、定位事件时刻、指向目标、适当 FOV；卫星凌日临时显示卫星标记并保留轨道线；太阳事件显示滤光/禁止裸眼警告；小角直径对象用标记/提示不伪造放大。

### 10.2 卫星凌掩精确时间、站点、海拔与 OEM 一致性（2026-12-22 采纳，一期）

**静态审查结论（真机暂未复现，作为不变量与回归防线落地）：** 引擎与星图都已 OEM 优先、窗口外回退 TLE；偏差来源是秒级取整 `jd` 用于跳转、走廊站点/时间/海拔错配、星图缓存不随站点失效、OEM 快照与实时轨道可能不同源、OEM/TLE 边界混采样。

- **时间字段唯一化**：`jd`（秒级）仅用于稳定 ID、列表/日历显示、提醒 `at`；`maxJd`/`local.maxJd` 为本站点精确局部极值；新增 `bestJd` 为 `bestPoint` 对应的精确中心线时刻；事件 JSON 记录局部量站点 `site{latitude,longitude,altKm}`。`occultationEventFromSatelliteTransit` 的 `jdUtc` 优先精确：`item.local?.maxJd ?? item.maxJd ?? item.jd`；`subtype` 按真实目标区分（卫星凌行星不得写成 `solar`）。
- **时间/站点/海拔原子配对**：本地查看用当前站点精确 `maxJd`（已算好的同站点 `localResult.maxJd` 优先）；前往走廊点用 `bestPoint + bestJd + 同一 altitudeM`；地图模拟必须用该地图点 probe 精确 `maxJd`，probe 未完成不回退旧站点接触；海拔贯穿 `SatelliteTransitItem/OccultationEvent → OccultationJumpPlan → OccultationViewRequest.altitudeM → applyTransientObserverLocation`（不得写死 0）；扫描、本地重算、地图 probe/星图预览同口径。
- **OEM revision/快照**：`revision` 加入 OEM 轨道指纹（source/originator/points/validFrom/validUntil/userImported 或内容哈希）与 `oemCatalogEpoch`，同窗口替换 OEM 也变化；`oemActive` 只表示事件/本地时刻是否 OEM 覆盖，`hybrid` 明确显示混合来源与边界提示；跳转/预览前比对事件快照与当前实时 OEM，不一致先对目标站点调用 `computeSatelliteTransitLocal` 取最新精确 `maxJd`/局部量再跳转并提示，失败则提示重扫。
- **星图缓存与单一来源弧**：`gSatWrapper` 观测者 ECI 缓存键 = `(epoch, site(lat/lon/alt))`，站点变化重算并失效 Sun ECI；`orbitPoints` 缓存键含站点签名、OEM 目录代次/轨道身份；位置变化清空所有卫星轨道缓存。预览弧单一传播源：中心/当前时刻 OEM 覆盖时整段可见弧只用 OEM，采样越出 OEM 窗口即截断，不中途切 TLE；中心未覆盖时整段 TLE；实线/虚线分界继续以卫星实时位置锚定。
- **数值对拍与回归**：同一 UTC JD、同一站点（含 >0 海拔）、同一卫星比较引擎 `buildSatelliteLocalResult` 的 separation/PA/高度与星图 `gSatWrapper` 高度方位（OEM/TLE/窗口边界/非整秒 `maxJd`/换站点/重复跳同一时刻）；容差角秒级，超过 0.01° 需统一章动/EqEq/恒星时/扁率口径并记录 UT/UTC 处理。更新 `test-ohos-occultation-bands.mjs`（fixture `jd != maxJd` 跳转期望改精确 `maxJd`）、`test-ohos-occultation-events.mjs`、`test-ohos-station-oem.mjs`、`test-ohos-satellite-orbit-and-streaks.mjs`；示意图 `diagramKey` 纳入 PA/角距/直径/`localVisible`/revision，本地重算后立即重绘。
- **真机验证**：CLI 取 OEM 窗口内 CSS/ISS 事件，分别“当前地点/前往走廊点/地图模拟”截图确认目标中心、卫星标记与轨道线重合；同刻切站点、重复跳同一事件、导入/替换 OEM 后复测；OEM 边界事件确认无中途混线。

---

## 11. API 与语义 CLI（摘要）

> 完整 payload/回包/状态字段以 `docs/harmonyos/CLI.md` 为权威；所有 UI 测试优先语义 CLI，不用坐标点击做常规导航。UI 改动后运行 `node scripts/check-ohos-ui-contract.mjs` 与 `scripts/check-ohos-command-catalog.mjs`。

- **面板/路由**：`openUiPanel astro`；`setAstroTab`（0–11，tab 7 `eclipseTransit`、10 `satelliteTransits`、11 `occultationCalc`）；`setAstroEclipseMode 0..2`（日食/月食/行星凌日）及兼容别名 3→tab 10、4→tab 11；`getAstroPanelState` 回读 page/tab/page 状态。
- **统一事件**：`getOccultationEvents`（混查日/月食、卫星、预报等）、`getOccultationEvent`、`computeOccultationLocal`（按事件 kind 路由日/月食/卫星/预报/行星凌日）、`openOccultationDetail`/`closeOccultationDetail`、`openOccultationMap`/`closeOccultationMap`、`openOccultationOptions`/`closeOccultationOptions`、`selectOccultationEvent`、`setOccultationMapFilter`/`setOccultationMapLayer`、`gotoOccultationEvent first|<id>|<jd>[|local]`、`getOccultationMapState`。
- **食/凌日**：`getEclipses`、`getEclipseAtLocation`、`getSolarEclipseMap`、`getLunarEclipseMap`、`getPlanetaryTransits`、`computePlanetaryTransitLocal`、`getOccultationBand`。
- **卫星凌掩**：`getSatelliteTransits`、`computeSatelliteTransitLocal`、`setOccultationSearch satellites=...;targets=...;custom=...;radius=...;days=...;minAlt=...;localVisible=0|1`、`setOccultationFilter`、`getOccultationDataStatus`；结果含 OEM `propagationSource/oem*/source/revision/confidence`；设置持久化 Preferences。
- **本机掩星预报**：`predictLocalOccultations`（月掩星/月掩行星/小行星/行星掩恒星/行星掩卫星，进度/取消）、`getLocalOccultationPredictions`、`getOccultationPredictorDataStatus`、`setOccultationPredictKind`/`setOccultationPredictOptions`、`computeOccultationForecastLocal`、`importOccultationData`/`removeOccultationData`/`getOccultationForecasts`。
- **观测/清单**：`listSatelliteOems`/`importSatelliteOem`/`removeSatelliteOem`、`getSatelliteDetail`、`refreshSatelliteCatalog`、`importSatelliteTle`。
- **一期新增（已实施）**：`saveSatelliteTransitToCalendar`、`setSatelliteTransitAutoSync`、`setSatelliteTransitSavedEntry`、`recomputeSatelliteTransitSaved`、`removeSatelliteTransitSaved`；`getAstroPanelState` 回读 `satelliteTransitSaved*` 字段；详见 `CLI.md`。

---

## 12. 权限、隐私与合规

- 权限增量：仅现有定位/地图/通知权限；一期不新增权限（不接 Calendar Kit、Push、后台定位、WorkScheduler 权限）。
- 联网最小化：不上传精确位置/设备 SN/序列号/账号；下载不带位置；网络端点必须登记；离线模式/离线构建拒绝远程刷新。
- 地图与地理表述：花瓣底图大陆按 GCJ-02 显示与反算，绝不把 GCJ-02 写回 store/Stellarium/事件几何；港澳台/海外按官方文档/实测；中国地图/地名/边界/民族文化遵守官方规范（“西藏自治区”“中国西藏”“藏族”“中国台湾地区”“中国香港特别行政区”“中国澳门特别行政区”等）。
- 太阳安全：所有太阳事件入口显示禁止裸眼/无滤光片警告；不允许自动指向太阳；地图/示意图/通知/日历卡片同步。
- 许可/署名：见 §6.4；无许可数据不进入发布包/镜像，不提供完整原始数据下载；不伪造 OEM/Rank/概率。

---

## 13. 验证与回归

- **Node 回归**（核心现行用例）：
  - `scripts/test-ohos-astro-calc-worker.mjs`：worker 生命周期/取消/最新优先、纯作业边界、桌面公式、线程局部缓存、运行时星表 fixture、无预构建 bin。
  - `scripts/test-ohos-local-occultation-predict.mjs`、`test-ohos-occultation-bands.mjs`、`test-ohos-occultation-events.mjs`、`test-ohos-astro-eclipse-map.mjs`、`test-ohos-astrocalc-multiworld.mjs`、`test-ohos-astro-sample-jobs.mjs`、`test-ohos-astro-hub.mjs`：事件模型/地图/带形/预报/worker 路径。
  - `scripts/test-ohos-station-oem.mjs`、`test-ohos-satellite-orbit-and-streaks.mjs`、`test-ohos-satellite-pass-alert.mjs`、`test-ohos-satellite-panel.mjs`：OEM/TLE 回退、轨道预览、过境提醒与面板。
  - `scripts/test-ohos-astronomy-calendar.mjs`、`test-ohos-calendar-filter.mjs`、`test-ohos-calendar-landing.mjs`、`test-ohos-reminder-contract.mjs`、`test-ohos-subscription-feed.mjs`：日历/筛选/提醒/订阅。
  - 计划新增/扩展：卫星凌掩日历投影/自动同步/保存条目、提醒优先级（凌掩覆盖过境/关闭不降级/过期恢复/非本地可见不过滤/去重）、OEM 指纹/精确跳转/缓存失效/单一来源弧/对拍。
- **真机回归基线**：`getEclipses` 36 个月 ~1.0 s、`getPlanetaryTransits` 20 年 ~1.2 s、冷启动首次掩星预报 ~1.4 s；运行时索引 lunar 244,494/sky 932,359；升级清理旧 bin；本地食况/地图 73 Bessel 样本/5 月下点；5 类本机预报；卫星事件/本地/带形 OEM 元数据；CSS/ISS 真机事件与轨道显示。
- **UI 契约**：`node scripts/check-ohos-ui-contract.mjs`、命令目录/i18n 检查；新增 `.id()` anchors 不得破坏已有契约。
- **性能/稳定性**：主线程不阻塞（worker 连续计算，进度/取消/最新优先）；地图/列表不逐条全量重算；AppFreeze/ANR 回归；内存/RSS 记录。

---

## 14. 实施状态与待办

### 14.1 已落地（截至 2026-12-22）

- 日月食/行星凌日桌面真值公式与异步 worker（列表/本地/地图/非地球）；卫星凌掩 OEM 优先与来源元数据；本机掩星预报 5 类与运行时星表索引、旧 bin 清理；统一事件/跳转/接触/地图/示意图；`054d022676` worker 与桌面真值、`f76b5ec228` OEM 优先、`c101d833b9` 统一跳转等提交已落地（细节见 CHANGELOG）。
- 应用内过境提醒弹窗、本地通知/订阅、手动提醒、日历与远端 feed/火箭/再入叠加、`getSatelliteTransits` 设置持久化。
- **2026-12-22 一期落地**：卫星凌掩精确时间/站点/海拔配对、OEM 指纹 revision、星图站点/OEM 缓存失效与单一来源预览弧；`satellite_transit_saved_v1.json` 保存条件/结果快照与天象日历 `transit` 类别/卡片/详情/去重/查看星图；进程内自动同步（滚动窗口、防抖单飞、失败保留旧快照、`notifyCatalogUpdated` 触发重算）；应用内凌掩优先提醒与现有本地订阅/通知纳入及落地路由；大屏事件地图小窗化。详见 CHANGELOG 与 `test-ohos-satellite-transit-calendar.mjs`。

### 14.2 一期实施项（2026-12-22 已完成）

1. §10.2 预览/OEM 一致性（时间/站点/海拔、OEM revision、缓存失效、单一来源弧、对拍测试）。
2. 保存条件结果导入天象日历 + `transit` 类别/卡片/详情 + 跳转（见 `ASTRONOMY-CALENDAR.md`）。
3. 进程内自动计算/卫星数据更新自动重算 + 保存条目管理。
4. 应用内凌掩提醒复用 `SatellitePassAlertCard` + 凌掩优先覆盖过境 + 现有本地订阅/通知纳入 + 通知落地。
5. 全屏事件地图大屏小窗化（与位置选点一致，§9.3）。
6. 文档/测试/CHANGELOG/HAP 真机验证（按在线模式构建约定）。

### 14.3 二期/后续（再议）

- 系统 Calendar Kit、Push Kit 云端推送/后台触达、WorkScheduler/终止进程后台、桌面卡片/实况窗/表单、GNSS 地理围栏、跨设备同步、外部 JSON 导入导出。
- 原生 `getAstronomyCalendarEvents` 返回保存凌掩事件；核心/适配中性化命名（`SatelliteTransitEngine` 等）与上游拆分 PR；`STELLARIUM_OHOS_OFFLINE` 中性参数化/中文化清理；V2 月缘地形、光环/大气/双星小行星模型等科学增强。

### 14.4 待决事项

- 全屏地图小窗化采用“宿主根 Stack 统一 overlay”还是“面板内 dialogMode 包装”（推荐前者与位置选点完全一致，需统一事件地图状态/回调接线）。
- 自动同步默认行为（是否默认 `includeInCalendar=true`、失败/过期提示形式、手动快照 `autoUpdate` 默认值）。
- 凌掩提醒是否覆盖所有本地可见目标或仅空间站；提前量默认值与文案；应用内弹窗开关/订阅开关文案统一。

---

## 15. 参考资料

- 项目内：`docs/harmonyos/CLI.md`、`docs/harmonyos/specs/ASTRONOMY-CALENDAR.md`、`docs/harmonyos/specs/ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md`、`docs/harmonyos/specs/SATELLITE-PANEL-ORBIT-UX.md`、`docs/harmonyos/specs/ASTRO-CALC-MOTION.md`、`docs/harmonyos/specs/NATIVE-ASTRONOMY-CALENDAR.md`、`docs/harmonyos/CHANGELOG.md`、`docs/harmonyos/NETWORK-INVENTORY.md`、`docs/harmonyos/server/SERVER-SECURITY.md`。
- 算法参考：Explanatory Supplement to the Astronomical Almanac（Bessel/食相）、Occult 4（IOTA/David Herald 月掩星与小行星掩星流程）、Transit-Finder（卫星凌掩规划信息结构）、NASA Eclipse/GSFC（日食校验）、JPL Horizons/MPC（轨道校验）、Celestrak/18 SDS（TLE/SGP4）、CCSDS OEM 505.0-B（OEM 格式）、IAU 2000B 章动/岁差。
- 数据与许可说明见 §6.4；HarmonyOS 能力以本地 DevEco 文档/SDK `.d.ts` 为准（`devecocli docs`）。

---

## 附录 A：事件 JSON 关键字段速查

- **卫星凌日/凌月/凌行星（`getSatelliteTransits` 事件）**：`id/kind/subtype/title/jd/maxJd/(bestJd 一期)/ingressJd/egressJd/observerPlanet/target/targetName/occulter/occulterId/satelliteId/satelliteName/localVisible/bestPoint/nearestDistanceKm/durationSec/angularDiameterArcsec/separationDeg/transitRadiusDeg/targetAngularDiameterArcsec/targetAltitudeDeg/targetAzimuthDeg/sunAltitudeDeg/satelliteAltitudeDeg/satelliteAzimuthDeg/satelliteRangeKm/satelliteSpeedKmS/skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg/skyDirectionSource/satelliteLit/shadowState/tleEpoch/tleAgeDays/propagationSource/oemAvailable/oemActive/oemSource/oemOriginator/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemPoints/oemSegments/oemUserImported/confidence/supportsLocalRecompute/geometryAvailable/geometry{centralPath,north,south,bestPoint}/local{...}/source{provider,product,version,license,attribution}/revision`。
- **本机掩星预报（`predictLocalOccultations` 事件）**：按类型分别含 `id/kind/source/jd/greatestJdUTC/ingressJd/egressJd/durationSec/localDurationSec/target*/occulter*/separation*/contactPaDeg/cuspAngleDeg/localVisible/nearGraze/confidence/dataEpoch/revision/note/supportsLocalRecompute`；月掩含 `subLunarLatDeg/subLunarLonDeg/moonIllumination/moonElongationDeg`；小行星含 `dropMag/bandWidthKm/distanceToCenterKm/inBand/centralPath/northLimit/southLimit/targetAltitudeDeg/sunAltitudeDeg/...`；行星掩卫星仅给可见性/`limitedData`。
- **日月食/行星凌日**：`getEclipses`/`getPlanetaryTransits`/统一事件字段与本地食况字段见 `CLI.md` `getEclipses`/`getPlanetaryTransits`/`getEclipseAtLocation`/`computePlanetaryTransitLocal`；食域地图 `getSolarEclipseMap`（`besselSamples`/`fieldEncoding:"bessel-basis-v1"`）与 `getLunarEclipseMap`（`subLunarPoints`）。
