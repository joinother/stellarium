# 天象日历（Astronomy Calendar）

> 现状基线：2026-12-29。原生日历 feed 只提供基础天象；卫星过境、卫星凌掩/掩星、火箭发射、航天器再入与云端动态天象由 ArkTS 叠加。日历本身不直接联网、不接入系统 Calendar Kit，也不使用 `WorkSchedulerExtensionAbility`；后台自动计算仅指应用进程存活时的后台任务。
>
> 关联文档：原生算法与精度见 [NATIVE-ASTRONOMY-CALENDAR.md](NATIVE-ASTRONOMY-CALENDAR.md)；订阅/提醒契约见 [ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md](ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md)；冷启动恢复守卫见 [SCRIPT-DESIGN.md](SCRIPT-DESIGN.md)；卫星轨道与锚定见 [SATELLITE.md](SATELLITE.md)、[SCREEN-ANCHOR-2026-09-09.md](SCREEN-ANCHOR-2026-09-09.md)；命令与字段见 [../CLI.md](../CLI.md)。

## 1. 范围与数据来源

- 面板 ID 为 `calendar`，按设备本地时区的公历月展示，支持 1–3000 年；搜索页“日历”横滑条复用同一数据。地球观测点与其它观测星球使用不同类别和原生日历 feed。
- 月视图事件来源：

| 来源 | 事件/投影 | 约束 |
| --- | --- | --- |
| 原生日历 `getAstronomyCalendarEvents` | 节气、月相、流星雨极大、行星事件、日/月食；其它观测星球为行星事件、伴星相位/食、行星季节 | 不包含卫星过境；地球支持 `solar-term` / `moon-phase` / `meteor-peak` / `planetary-event` / `solar-eclipse` / `lunar-eclipse` |
| 近 48 小时卫星过境 | `satellite-pass`，由 `getTonightEvents` 经 `parseTonightSatellitePassesToCalendarEvents` 转换 | 仅地球；目录更新或天气/位置上下文中刷新；仅覆盖与当前 48 小时窗口相交的月份 |
| 保存的卫星凌掩/凌日 | `satellite-solar-transit` / `satellite-lunar-transit` / `satellite-planet-transit`，`satelliteTransit` 元数据 | 仅地球；含整次快照条目与单条条目；按物理事件 ID 去重合并条件名 |
| 保存的掩星预报 | `occultation` 元数据及五种 `occultation-*` 预报 kind（含未知掩星） | 自动月掩亮星 + 用户保存条目/单条条目；共享 `OccultationDetailPage` |
| 火箭发射 / 航天器再入 | `rocket-launch`、`spacecraft-reentry`，ID 为 `rocket:<id>` / `reentry:<id>` | 仅地球；火箭发射受 `ROCKET_LAUNCH_FEATURE_ENABLED` 门控；目录经长任务命令载入 |
| 云端动态天象 `RemoteCalendarFeed` | 远端条目的 `upsert` / `enrich` / `retract`，带 `isRemote`、徽标、highlight、revision | 按区域/有效期过滤；火箭发射功能关闭时过滤 `rocket-launch` / `spaceflight`；只做字段级 enrich，不清除嵌套结果元数据 |

## 2. 数据契约

- `state/AstronomyCalendarEvent.ts` 定义 `AstronomyCalendarEvent`：核心字段 `id/kind/title/at/jd/body/target/panel/tab`（及 `timeScale`），并按类别扩展月相/日月食、流星/行星、卫星过境、远端动态、火箭/再入、`satelliteTransit`、`occultation` 等字段。`id` 跨语言稳定；`at` 为 Unix 毫秒，`jd` 为 UT 瞬时。
- 月边界由 `calendarMonth(year, month)` 计算本地月初/次月初的 `[start, end)`，再转为 UT JD 传给原生。`calendarQuery` 仅在地球以外附加 `planet`。
- `calendarNativeEvents` 校验响应上下文：`ok`、年月一致、`timeScale === 'UT'`、起止 JD 与本地月边界误差 ≤1 ms、事件为数组；上下文不符或受支持事件损坏返回错误，不伪装为空成功。逐事件校验 `index`（节气 0–23、月相 0–3）、有限 `jd`、去重并剔除月外事件；未知 kind 忽略。
- 地球 feed 响应 `supportedKinds` 为六类基础天象，`unsupportedKinds` 含 `satellite-pass`；非地球响应 `supportedKinds` 为 `planetary-event` / `companion-phase` / `companion-eclipse` / `planetary-season`，`unsupportedKinds` 含 `meteor-peak` / `satellite-pass` / `solar-term`。满月且近地点（约 ≤360000 km 或原生标记）生成“超级满月”标题。
- 原生实现位于 `src/StelMainView.cpp` 的 `getAstronomyCalendarEvents`（`ohosAstronomyCalendarEvents`），带最多 64 条内存缓存；ArkTS 缓存见下节。原生计算直接用共享星历，不改变星图模拟时间；旧 `getMoonPhases` / `getEclipses` / `getPhenomena` / `getAlmanac` 会改共享时间，不能作为回退源。

## 3. 模块划分与数据流

| 模块 | 职责 |
| --- | --- |
| `state/AstronomyCalendarEvent.ts` | 事件模型、月/日计算、原生响应校验与本地化规范化 |
| `state/AstronomyCalendarStore.ets` | `@Observed` 状态：年月/选中日/选中事件、事件与日期格、加载/错误/覆盖文案、`throughYear`/`throughMonth`、观测行星、筛选状态、过境加载与 `reminderPendingId`；提供 `filteredEvents/visibleEvents/selectedEvents` |
| `capability/AstronomyCalendarController.ets` | 月份加载与序号守卫、缓存命中/唤醒、叠加层合并与刷新、预取、筛选/搜索/预设、查看星图与提醒 |
| `state/AstronomyCalendarCache.ets` | 磁盘缓存 `astronomy_calendar_cache_v4.json`（schema 4）：48 个月 LRU，键 `<planet>|<YYYY-MM>|<1° lat>|<1° lon>`，仅缓存 `ok` 响应，最大 4 MiB，380 ms 防抖落盘 |
| `state/AstronomyCalendarFilter.ts` | 纯函数：类别、预设、高亮、搜索、订阅映射、过境事件转换、48 小时窗口判断 |
| `panels/panels/AstronomyCalendarPanel.ets`、`panels/calendar/**` | 月份网格/列表、筛选与订阅入口、详情、日月食/火箭/再入弹窗与地图预览 |
| `capability/CalendarLandingController.ets`、`common/derive/calendarLanding.ets` | 通知/推送路由解析、落地时机判定、星图/日历/天文计算落地 |
| `common/derive/{satelliteTransitCalendar,occultationCalendar,observingPlan}.ets` | 保存条目投影、隐藏事件匹配、结果详情模型、事件导入观测计划 |

- 加载：`loadMonth` 递增 `sequence`、重置当前月选择/错误/附加响应，先读缓存并应用可用月份，否则调用长任务 `getAstronomyCalendarEvents`；`applyLoaded` 写入事件、日期格与覆盖说明，回调 `feedChanged`，再触发卫星过境/火箭/再入叠加刷新，并预取后续 2–3 个月。`loadMore` 追加下一月并保留选择。`setLanguage` 仅基于已有原生响应重建本地化文案，不重算原生数据；位置/区域变化触发 `setRegionId` 与叠加刷新。`dispose` 后过期回调一律丢弃。
- `feedChanged` 只表示当前可见月 feed 变化，不是提醒取消信号；提醒由 `NotificationController` 管理。

## 4. 叠加层合并规则

- 有效观测上下文由 host hook 提供，地球下 `regionId` 非 `follow` 时以区域预设覆盖经纬度；地球以外隐藏地球专属叠加层。
- 近 48 小时卫星过境、保存凌掩和保存掩星只在事件落入已加载月范围时合并；保存条目显示“按保存地点计算”与本地可见性，只有条目站点与当前观测地一致（或自动条目按当前站点重算）才可标为当前地点可见。本地订阅提醒同样要求站点一致或当前站点重算为 `localVisible:true`。
- 保存凌掩快照位于 `filesDir/satellite_transit_saved_v1.json`，单条条目使用确定性 ID `single-sat-<hash>`；整次条目上限 20、单条 40；自动同步条目 `auto-current` 使用 `[now, now+days]` 滚动窗口且自动窗口最多 5 天，手动固定条目最多 15 天；事件级隐藏记录上限 200，重算/自动同步不清除。显式整次导入会恢复其快照包含的隐藏事件；“导入/移除本条”切换单条条目并维护隐藏记录。
- 保存掩星快照位于 `filesDir/occultation_calendar_v1.json`（整次条目上限 12、单条 40、隐藏 200）；自动月掩亮星默认开启、无网络、滚动 30 天，条件为当前观测地月掩 1–3 等亮星、目标高度 ≥10°、太阳高度 ≤−6°、`maxDistanceKm=300`。隐藏记录匹配物理 ID / 次身份，或同 kind+目标+卫星/遮掩体且卫星 ±600 s、掩星 ±1800 s 内。
- 同一物理凌掩跨条件按物理 ID（或 `kind|target|sat|round(maxJd 秒)`）去重并合并条件名；不与 `satellite-pass` 去重。远端 enrich 克隆字段时保留 `satelliteTransit` / `occultation` 元数据。
- 叠加层均为 ArkTS 投影，不改变原生月历响应契约；布局/详情支持日月食地图、火箭和再入模拟卡片与共享掩星结果。

## 5. 筛选、高亮、搜索与订阅

- 地球类别：`dynamic`、`eclipse`、`moon`、`planet`、`meteor`、`solar`、`satellite`、`transit`、`occultation`；其它观测星球类别：`planet`、`companion`、`eclipse`、`season`。各类 kind 经 `calendarCategoryOfKind` 显式映射（未识别 kind 回落 `planet`）。
- 快速预设：`highlights`（仅高亮）、`stations`（`satellite` + 空间站过境）、`dark_sky`（`meteor/moon/planet`）。卫星子筛选为 `all` / `stations` / `visible` / `high_alt`（最大高度 ≥30°）。
- 高亮规则包括远端 `remoteHighlight`、火箭/再入/极光/彗星、日月食/流星雨极大/双星食、超级满月、行星冲/大距/合、空间站或高高度可见过境、站点本地可见的凌掩与掩星预报。
- 搜索覆盖 `title/target/body/satCatalogId`，并深入凌掩元数据（卫星名、目标标签/键、条件名/Id）与掩星元数据（目标、遮掩体、条目名、来源、版本、站点标签）。筛选状态保存在 host 设置中，修改递增 `filterRevision`。
- `calendarFilterToSubscriptionMapping` 将当前类别/高亮映射到订阅类别（流星、行星、月相、节气、卫星及 highlightOnly），供“订阅当前筛选”使用；旧筛选接口仍驱动月视图显示。当前月不落入未来 48 小时窗口时显示过境预报窗口提示和“回到本月”。

## 6. 界面、详情与观测计划

- `AstronomyCalendarPanel` 提供月份前后切换/回到本月、月历网格与列表切换、日选择、整月事件列表、过去事件折叠、加载更多、搜索和筛选抽屉、订阅当前筛选、覆盖范围说明与远端同步状态；grid 键包含事件数/本地化标题以正确刷新。主题走 `ThemeSlots`，中文/其它语言回退英文；插图由 `scripts/generate-calendar-art.mjs` 生成原创 SVG。
- 日月食、火箭、再入和普通事件有各自详情卡片；卫星凌掩与掩星有原始结果时复用 `OccultationResultCard` / 共享 `OccultationDetailPage`、示意图和地图预览（`MapSceneController.overlayScene()`），没有原始结果的旧条目降级为摘要详情。详情操作提供预约提醒、查看星图和（适用时）导入观测计划。
- **单条导入观测计划：** 通过共享动作 `occultation-event-import-plan`（凌掩/掩星结果）或 `calendar-eclipse-import-plan`（日/月食）调用 `common/derive/observingPlan.ets`；目标按事件类型映射到被凌/被掩天体，`plannedDate` 取事件日期（非地球按 UTC），备注为当前语言预报摘要且 ≤300 字。复用 `addPlanTarget/updatePlanTarget`，同一活动计划已有同 `type|designation` 目标时只更新 `plannedDate`/`notes` 并保留 `priority`；不保存 occurrence 或事件级观测状态，不新增 sidecar。日历详情不显示“导入/移除本条”行；该按钮目前无专用语义 CLI。

## 7. 提醒、查看星图与通知落地

### 7.1 提醒与查看星图

- 只有显式“查看星图”与通知落地可以改变星图时间/选择；加载月份、翻页、切换日期/语言、打开详情、筛选与预约提醒本身不写时间或选择。
- `remind(id)` 通过 host hook 调 `NotificationController.toggleEventReminder`，返回结构化 `{ok, reason?, error?, code?, message?}`；日历侧在 `disposed`、未知事件、已有请求进行中（`busy`）或事件已过去（`past-event`）时明确失败，不只看文案判断成功。CLI 返回顶层 `ok`、错误字段与完整 `reminder` 对象；提醒还受通知授权、分类订阅、静默时段、配额、权益及系统排程结果约束。
- 查看星图：卫星凌掩/掩星/预报走 `OccultationViewRequest` 与 `occultationCalendarController.jumpToEvent()`，恢复保存站点、精确 `maxJd`/`bestJd` 与最新 OEM/TLE 校验后复用统一时间过渡、目标选中和轨道预览；日月食选中事件时设置 `mapSceneController.eclipseScene`；普通事件由 host `viewSky` 跳至事件时刻并定位目标。

### 7.2 通知入口汇合与卫星落地（2026-12-29）

- 应用内 `SatellitePassAlertCard`（“星图追踪”→ `trackSatellitePassEvent`）、本地代理提醒（`panel=satellites`、`kind=satellite-pass`、`eventId=pass:<norad>:<observer>:<sec>`、`landingSource` 为空）与云端推送 `clickData`（`panel=sky`、`landingSource=push`、`eventId=pass:<norad>:<peakSec>`）统一进入 `QAbility.routeCardWant` → `consumeCardRoute()` → `CalendarLandingController.handle()`。
- 卫星落地动作：不再依据 UI store 的 `satOrbitLines` 门控，无条件发送幂等的 `setSatelliteHints()` + `enableSatelliteOrbitLines()`；非实时窗口先 `setJD` 到事件时刻（实时窗口与前后 5 分钟保持实时）；按路由需要切换观测星球；`searchObject('object|Satellite|<NORAD>')` 选中后与其他目标一致默认固定当前屏幕位置，再 `moveToSelected` 居中并按卫星调整 FOV，居中动画结束后在居中位置重新锚定（详见 `SCREEN-ANCHOR-2026-09-09.md`）；实时窗口内继续显示应用内浮窗。
- 落地时机：卫星实时窗口以过境窗口及容差判定；已过期容差为卫星 10 分钟（有 `satEnd` 时取 `satEnd+2 分钟`）、其它事件 15 分钟；通知/推送需 `decideCalendarLandingTiming` 决定是否跳时。日历/推送事件落地由 `handleCalendar` 载入目标月份、套用类别筛选、同步远端 feed 并打开事件详情；pending 匹配优先 `id` 且 `eventAt` 误差 ≤1 s，`push` 允许放宽（同 id、`meteor-peak` 同目标/±7 天、`rocket-launch` 同窗口/±24 小时），首次缺远端条目时保留 `waitingRemote` 再匹配一次；仍找不到不得声称成功，本地通知会显示未找到提示。
- 提示与锚定：选中卫星 `displayed=false` 时提示“该卫星当前未在星图中显示，请在卫星面板开启显示”；`searchObject` 返回 `found:false` 时提示“未找到该卫星或目录尚未就绪，请稍后重试”（push 分支仍打开日历等待远端事件）。卫星选中、固定与恒星/行星一致：选中后默认固定当前屏幕位置（`viewLock=true` 并捕获锚点），`moveToSelected` 居中动画结束后在居中位置重新锚定；用户显式 `setViewLock` 或双指选中缩放锚定照常生效。
- **冷启动恢复竞态：** `startup.ssc` 结束调用 `restoreSessionState()`，会立即及 0/120 ms 后调用 `applyRestoredState()`（空启动快照会 `unSelect()`），可能与路由 `searchObject/moveToSelected` 竞态。`src/scripting/StelScriptMgr.cpp` 的 `__OHOS__` 分支在立即恢复时记录恢复后的选中身份列表与 `ohosGetViewSessionEpoch()`；延迟回调发现选中变化或白名单视图/选择/时间命令推进代际时跳过恢复，并输出 `[Scripting] deferred restore skipped after state change; selectionChanged=... viewEpoch A -> B`。代际只由 `isOhosViewSessionCommand` 推进，不因语言/选项刷新等后台命令误跳过；非 OHOS 保留原逻辑。
- 卫星状态：`SatelliteStore.satFlagsHydrated` 在 `getSatellites` 响应前为 false，控制器 hydration 前不做同值短路；`getSelectedObjectInfo.displayed` 与 `getSatellites.selectedOrbit.displayed` 同源于 `Satellite::getOrbitLineStatus()`，用于隐藏提示。详见卫星轨道规格。
- 回归工具：`previewSatellitePassCard` 弹出过境提醒样卡，不依赖真实通知栏；`test-ohos-calendar-landing.mjs`、`test-ohos-notification-integration.mjs`、`test-ohos-session-restore-guard.mjs` 等覆盖静态与纯逻辑行为。真机 192.168.1.3:36717：普通无路由冷启动无跳过日志；本地/云端点击形态冷启动矩阵各 10/10 通过（`orbitLines=true`、`selectedOrbit.enabled=true`、`drawCount` 83–142）；预置 `orbitLines=0` 后冷启动落地恢复 `orbitLines=true`、`pointCount=181`、`drawCount=112`。当时修复分支曾对卫星禁用默认锚定（记录为 `viewLock=false`）；现按基线恢复默认锚定，`viewLock` 在选中后为 `true`。

## 8. CLI、验证与约束

- 语义 CLI（要求前台且隐私同意缓存有效）：`getAstronomyCalendarEvents`、`setCalendarMonth`、`getCalendarState`、`selectCalendarDay`、`selectCalendarEvent`、`remindCalendarEvent`、`viewCalendarEvent`、`loadMoreCalendarEvents`、`closeCalendarEvent`；卫星/掩星导入沿用 `saveSatelliteTransitToCalendar` / `saveOccultationToCalendar` 及条目管理命令。`setCalendarMonth`/`loadMoreCalendarEvents` 只表示发起请求，需查询 `getCalendarState` 的 `loaded/loading/loadingMore/error` 判完成；命令验收不代表时间过渡结束。字段与边界见 [../CLI.md](../CLI.md)。
- 重点 Node 测试：`test-ohos-astronomy-calendar.mjs`、`test-ohos-calendar-filter.mjs`、`test-ohos-calendar-landing.mjs`、`test-ohos-satellite-transit-calendar.mjs`、`test-ohos-occultation-events.mjs`、`test-ohos-reminder-contract.mjs`、`test-ohos-session-restore-guard.mjs`、`test-ohos-screen-anchor.mjs`、`test-ohos-satellite-panel.mjs`、`test-ohos-satellite-store.mjs`、`test-ohos-notification-integration.mjs`。
- 约束：月历读取/缓存/本地叠加不触发运行时网络；凡涉及远端动态 feed、火箭目录等网络行为须在 [../NETWORK-INVENTORY.md](../NETWORK-INVENTORY.md) 登记并保持“显式用户动作、隐私提示、本地回退”。日历不修改桌面 disabled 表单；不新增系统 Calendar Kit、Push 主题或后台调度能力（均属后续阶段）。修改 UI 后运行 `node scripts/check-ohos-ui-contract.mjs`，修改 CLI/面板方法后同步测试与 `CHANGELOG.md`。
