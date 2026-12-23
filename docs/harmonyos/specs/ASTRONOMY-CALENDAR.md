# Local astronomy calendar

## 2026-12-23 天象详情单条导入观测计划（备注注入，无 C++ 改动）

- **入口：** 天象日历掩星/凌掩结果详情复用共享 `OccultationDetailPage` 动作 `occultation-event-import-plan`；日月食通用详情新增 `calendar-eclipse-import-plan`（仅太阳/月球食事件显示）。tab 10/11 与 tab 7 日月食、行星凌日详情同步提供同一导入按钮；无有效主体或事件时间时禁用。
- **映射：** 纯函数并入 `common/derive/observingPlan.ets`。目标为凌/被掩天体（日食/行星凌日/卫星凌日→太阳，月食/卫星凌月→月亮，卫星凌行星→该行星，月掩行星/行星掩卫星→被掩行星/卫星，月掩星/小行星掩星/行星掩星→被掩恒星）；`plannedDate` 取事件日期（非地球观测按 UTC），备注由当前语言预报信息组成且 ≤300 字。日历事件映射复用 `event.occultation.item` 与 `event.satelliteTransit.resultItem`，无原始结果时可由 `satelliteTransit` 元数据构造最小目标。
- **导入语义：** 不改 C++、不新增 sidecar/store；复用 `addPlanTarget`/`updatePlanTarget`，同一活动计划已有同 `type|designation` 目标时仅更新 `plannedDate`/`notes` 并保留 `priority`，通过现有 `flashHint` 反馈。已知限制：同一主体不同事件更新同一目标条目，不保存事件 occurrence、预览卡片或事件级观测状态；`.sol/.ol` 导出与普通记录流程不变。
- **语义 CLI 缺口：** 日历详情导入按钮暂无专用语义 CLI；真机通过 `uitest dumpLayout` 定位边界做命中测试，未新增坐标导航命令。详见 `CLI.md`。

## 2026-12-23 详情页单条事件导入/移除与持久化隐藏记录（已实施）

- **共享详情页操作行：** `OccultationDetailPage` 通过 `OccultationDetailBuildOptions.calendarImport?: { enabled, imported }` 控制事件级导入/移除按钮；卫星凌掩沿用动作 id `occultation-satellite-save-calendar`，掩星预报新增 `occultation-forecast-calendar-toggle`，标签动态为“导入本条到天象日历”/“从天象日历移除”。tab 10/11 仅在地球观测点传入该选项；天象日历详情不传，故日历详情不显示导入/移除行。`OccultationDetailPage` 操作按钮 ForEach key 包含 `label/enabled/style`，面板详情 key 纳入保存存储 revision/message/loading/predictRunning，`:label` 变化会立即重建按钮。
- **单条条目：** 点击导入时由 `buildSatelliteTransitSingleEntry` / `buildOccultationCalendarSingleEntry` 生成 `singleEvent:true` 条目：确定性 ID `single-sat-<hash>` / `single-occ-<hash>`、`fingerprint:'single|'+identityKey`、`windowMode:'fixed'`、`autoSync:false`、`autoUpdate:false`、结果仅含当前事件（卫星 `sourceKind:'single-event'`；掩星保留当前快照的站点/来源/条件元数据）。单条条目与整次条目独立限额（卫星普通条目 20 + 单条条目 40，掩星普通条目 12 + 单条条目 40，单条不挤占整次条目）；不参与扫描指纹匹配、stale 标记、自动重算或 `autoUpdate`。
- **事件级移除与隐藏记录：** 点击“从天象日历移除”时不修改/删除自动条目（`auto-current`、`auto-lunar-bright`）或包含多事件的手动条目，而是写入持久化 `hiddenEvents`（保存文件 schema v1 可选字段，上限 200，旧文件缺省 `[]`）并删除匹配单条条目。隐藏记录包含 `physicalId`、共享次身份 `identityKey`、`kind`、`targetKey`、`satelliteId`/`occulterKey`、`jd`、`hiddenAt`；匹配条件为物理 ID 相等、次身份相等，或同 `kind/target/satelliteId|occulterKey` 且 JD 在容差内（卫星 ±600 s、掩星 ±1800 s），重算后 ID/秒级抖动仍保持隐藏。日历投影（`calendarEventsFromSavedSatelliteTransits` / `calendarEventsFromSavedOccultations` 的尾参数 `hiddenEvents`）与本地卫星订阅投影均过滤隐藏事件；自动同步/重新扫描、自动月掩亮星刷新/重试与目录更新不清除隐藏记录。
- **恢复与整次导入：** 详情页再次点击“导入本条到天象日历”（或对单条条目重新启用）会清除匹配隐藏记录并创建/更新单条条目。显式整次导入（`saveAndImportToCalendar`、`saveOccultationToCalendar` 及 CLI 同名命令）保持整表快照语义，但会从隐藏记录中恢复其快照包含的事件（`upsertEntry(entry, reinstateItems)` / `importSnapshot`）。`setEntryIncludeInCalendar`/`removeEntry` 对单条条目走事件级显隐；`removeSavedEntry` 单条路径同样走事件隐藏，避免自动条目重新显示该事件。
- **选项弹窗与提示：** 保存条目列表对单条条目标注“单条导入 · ”，隐藏 `autoUpdate`/重新计算操作；删除/开关保持其他保存条目不变；详情页显示保存/移除提示消息。普通条目/单条条目/隐藏记录上限独立，单条条目数量不影响既有多事件条件快照。
- **语义 CLI 缺口：** 详情页单条切换按钮暂无专用语义 CLI 命令；现有 `saveSatelliteTransitToCalendar`/`saveOccultationToCalendar` 保持整次导入语义并恢复隐藏事件，`set*Entry` 仅管理条目级开关/删除。真机验证通过 `uitest dumpLayout` 定位按钮边界后做命中测试，未新增坐标导航命令。
- **验证记录（2026-12-23）：** 真机 `192.168.1.5:36717` 验证 tab 10/11 导入↔移除切换、按钮标签与选项弹窗刷新、自动同步/自动月掩重算后隐藏保持、整次导入恢复隐藏事件、日历详情不显示导入行；测试后清理测试条目。相关 Node 测试见 CHANGELOG。

## 2026-12-22 掩星结果复用、日历卡片视觉统一、卫星自动窗口收敛与掩星导入（已实施）

### 共享结果视图与卡片

- `common/derive/occultationResultView.ets` 提供掩星/卫星凌掩共用结果视图（标题、类型、状态、精确时间、示意图参数/配色、指标与详情文本）；`panels/astro/OccultationResultCard.ets` 用于列表/搜索卡片，唯一完整详情页 `panels/astro/OccultationDetailPage.ets`（数据由纯派生 `common/derive/occultationDetailModel.ets` 构造）同时服务「天体计算」tab 10/11 与天象日历结果详情，不再在任一面板内维护独立详情或全屏地图实现。
- `AstronomyCalendarPanel` 列表对带原始结果（`event.occultation` 或 `event.satelliteTransit.resultItem`）的凌掩/掩星事件渲染共享结果卡（高度 108），详情只调用 `OccultationDetailPage`（`showHeader:false`，带条件/站点/来源附加行、日期元信息、预约提醒/查看星图动作与智能提醒说明）；页面内统一渲染共享示意图 hero（高度 176）、摘要、地图预览（经 `MapSceneController.overlayScene()`）、接触时刻、来源详情与提示；无原始结果的旧事件降级为摘要卡或原日历详情。
- **共享详情页与全屏地图弹窗：** `OccultationDetailPage` 内统一承载可选详情顶栏、hero/摘要/地图预览/图例/接触条、附加与详情文本、本地重算状态与接触条、太阳安全/可见性提示、IOTA 指引、来源署名字段、页面元信息与声明式操作行；面板只装配模型和回调。点击 `occultation-map-preview` 由页面内同一 `bindContentCover` 打开 `CalendarEclipsePetalModal({ mapMode:'generic', ... })`，日历单事件只保留图例/图层/外部导航并在无事件切换回调时隐藏上下箭头；overlay 未就绪显示可关闭的加载占位且不出现日食标题/图例；地图事件数组按内容 token 缓存，父面板重渲染不会使 TaskPool 场景请求复用失效；卫星保存条件把 `radiusKm` 写入日历元数据供地图观测半径使用。
- `OccultationEventsPanel` 列表与详情改用共享结果卡/详情；`SearchCalendarStrip` 的卫星凌日/凌月/凌行星与掩星事件使用共享结果示意图作为满幅背景，CSS 凌日不再落入行星插画兜底，精选条至多保留 1 条卫星过境与 1 条凌掩/掩星结果卡。
- 合成卡片（卫星过境、卫星/掩星结果、搜索条）统一使用 `common/ui/CalendarCardTokens.ts` 的深空底色、标题遮罩与底部暗角，不再各自使用独立蓝/紫色板。

### 掩星结果导入与自动月掩亮星

- 新增版本化快照文件 `filesDir/occultation_calendar_v1.json`（schema v1，原子临时文件→替换写，最多 12 条目 / 120 条事件 / 8 MiB；损坏或未知版本容错），由 `OccultationCalendarStore` 持久化，`OccultationCalendarController` 管理导入/删除/开关与自动任务（不 import ArkUI/@ohos，自持计时与 generation）。
- 「天体计算 → 掩星计算」预报列表新增「导入天象日历」（`saveOccultationToCalendar`）；筛选选项新增「天象日历导入」区：自动月掩亮星开关（`setOccultationCalendarAutoLunar`）、保存条目的日历导入开关（`setOccultationCalendarEntry`）与手动条目删除（`removeOccultationCalendarEntry`）。
- 自动月掩亮星默认开启，滚动计算未来 30 天、当前观测地、月掩恒星、极限星等 ≤ 3.0（1–3 等亮星）、目标高度 ≥ 10°、太阳高度 ≤ −6°、`maxDistanceKm=300`，请求直接走 `predictLocalOccultations`（不联网）；结果写入 `auto-lunar-bright` 条目，失败保留旧快照并记录 `lastAttemptError`/`stale` 与 60 s 重试；与手动本机预报互斥（手动计算开始即让路，结束再调度），并与卫星自动同步/保存重算/长任务通过共享 `AstroWorkerCoordinator` 排队，避免原生单活动槽 latest-wins 互杀。
- 日历新增 `occultation` 筛选类别（掩星 / Occultations，圆点 `#B39DDB`）、物理 ID 去重/条件名合并、搜索与高亮（本地可见优先）；`viewSky` 与通知落地识别五种掩星预报 kind（含 `unknown-occultation`），经 `OccultationCalendarController.jumpToEvent()` 找回原始条目与来源并复用统一 `OccultationViewRequest` 预览。

### 卫星凌掩自动窗口

- 天象日历自动计算的人造卫星凌掩最多覆盖 5 天（`SATELLITE_TRANSIT_CALENDAR_AUTO_MAX_DAYS = 5`）：`auto-current` 滚动条目、自动触发扫描、目录更新与开启 `autoUpdate` 等自动触发的固定条目重算均把 `days` 与 `toJd` 收敛到 `fromJd + 5 天` 并回写实际窗口；用户手动重算固定条目与手动扫描/保存条件仍按上方设置保留最多 15 天，选项弹窗补充文案说明。


## 2026-12-22 空间站凌掩保存条件结果导入、自动重算与凌掩优先提醒（一期已实施）

### 当前基线补注

下方 2026-11-11 章节中“日食/月食及卫星过境尚未加入此列表”为历史描述。当前代码基线为：

- 原生日历（`getAstronomyCalendarEvents`）已包含 `solar-term`、`moon-phase`、`meteor-peak`、`planetary-event`、`solar-eclipse`、`lunar-eclipse`；非地球观测点另有 `companion-phase`、`companion-eclipse`、`planetary-season`。
- ArkTS `AstronomyCalendarController.mergeEventsWithSatellites()` 叠加快照/目录来源：近 48 小时 `satellite-pass`（`getTonightEvents`）、`rocket-launch` / `spacecraft-reentry` 目录、远端 `RemoteCalendarFeed`。
- 原生月响应由 `AstronomyCalendarCache` 落盘缓存；筛选/高亮/搜索在 `AstronomyCalendarFilter.ts`；提醒与通知落地走 `NotificationController` / `AstronomyNotificationTiming` / `CalendarLandingController`。
- 空间站凌掩工具（astro tab 10）在 2026-12-22 一期前仅持久化最后一次扫描选项；一期后由 `SatelliteTransitSavedStore`（`filesDir/satellite_transit_saved_v1.json`）持久化条件与结果快照并投影到天象日历 `transit` 类别，`occultation-forecasts.json` 外部预报白名单仍不接受 `satellite-*` kind。
- 应用内卫星提醒在 2026-12-22 一期后由 `pickUpcomingSatelliteAlert()`（复用 `SatellitePassAlertCard`）同时覆盖 `satellite-pass` 与本地可见凌掩，本地通知/订阅管线（`AstronomySubscriptionFeedLoader`/`Policy`/`Timing`）已接受 `satellite-pass` 与三种 `satellite-*` 并执行凌掩优先覆盖过境。工程尚未接入 `WorkSchedulerExtensionAbility`，也无系统 Calendar Kit 接入（二期）。
- 卫星数据更新已有触发：`SatelliteStore.notifyCatalogUpdated()` 在目录刷新、TLE 导入、OEM 导入/移除后触发，宿主已据此刷新日历过境/订阅。

### 目标、分期与范围

把“保存条件”下空间站凌掩（含卫星凌日/凌月/凌行星）的计算结果导入天象日历并持久化展示，并让当前筛选设置可自动计算/自动重算、本地可见凌掩事件接入既有应用内提醒。分两期工程：

- **一期（当前设计实施范围；仅使用应用代码已具备的通知/订阅能力）：**
  1. 条件/结果快照 + 天象日历叠加层（ArkTS 投影，不改原生日历契约）。
  2. **自动计算与自动重算**：应用在前台/进程存活期间，后台（worker，不阻塞 UI）按当前筛选设置自动计算；卫星数据（目录/TLE/OEM）更新后自动重算并刷新日历叠加、应用内提醒与现有本地订阅。
  3. **凌掩优先的应用内提醒**：复用 `SatellitePassAlertCard` 过境提醒弹窗管线提醒本地可见凌掩；同一卫星同一时段有本地可见凌掩时优先显示凌掩、覆盖过境弹窗与提醒；没有凌掩才降级为过境提醒。
  4. 现有本地通知/订阅管线（`NotificationController` + `AstronomySubscriptionFeedLoader` 的 `satellite` 类别 + `AstronomySubscriptionPolicy` + `AstronomyNotificationTiming` + `reminderAgentManager` 本地代理提醒 + `CalendarLandingController`）纳入本地可见凌掩事件并应用同一优先级；不新增云推送主题、不改 Push Kit 云端订阅。
- **二期（后续另行评估，不在本次实施）：** 更深度嵌入系统的能力：系统日历（Calendar Kit）写入/订阅、华为 Push Kit 云端推送与后台触达、`WorkSchedulerExtensionAbility`/终止进程后的后台自动计算、桌面卡片/实况窗/表单扩展、跨设备同步、外部 JSON 导入导出、原生 `getAstronomyCalendarEvents` 直接返回凌掩事件。
- 一期“后台自动计算”明确边界：仅指**应用进程存活时的后台（worker/无面板阻塞）自动任务**，不是应用被杀后的系统后台任务；杀进程后的自动更新属二期。
- 地点语义：保存结果按保存地点计算；显示地点与当前观测地不一致时必须写“按保存地点计算（不可见/可见）”，不得声称“当前地点可见”。本地可见凌掩提醒只在保存/计算站点与当前观测地一致或按当前观测地自动重算结果为 `localVisible:true` 时触发。

### 自动计算与卫星数据更新重算（一期）

- **计算条件来源：** 使用当前筛选设置 `SatelliteTransitController.settingsJson()`（`selectedSats/targets/customIds/radiusKm/days/minAltitudeDeg/localVisibleOnly`）+ 当前观测地（Earth；lat/lon/alt）+ 当前设备系统时间，形成**滚动窗口** `[now, now + days]`。自动结果归入一个专用自动同步条目（如 `auto-current`，`includeInCalendar` 默认跟随用户开启“自动导入天象日历”），不覆盖用户手动保存的多条命名条件快照；命名条件可保留 `autoUpdate` 选项，默认只对“当前筛选设置”自动重算。
- **触发时机（应用进程存活 + 引擎就绪 + 隐私同意 + Earth 观测点）：**
  1. 应用启动/回到前台/引擎就绪；
  2. 当前筛选设置应用/恢复变化；
  3. 观测点或海拔变化（需重新按当前站点计算 `localVisible`）；
  4. 卫星数据更新：`SatelliteStore.notifyCatalogUpdated()`（在线目录刷新、TLE 导入、OEM 导入/移除）以及 OEM 有效窗口/TLE 历元/来源指纹变化；
  5. 自动结果窗口过期或临近滚动（例如打开应用时已超出原 `toJd`，或超过 `days` 窗口的起始时间）。
- **调度与执行：** 事件合并防抖（如 800–1500 ms）+ 单飞 + 最新优先；沿用 worker `getSatelliteTransitEvents`（`requestLongRunning`，可取消）。同一时刻只允许一个自动扫描，新的触发取消/替换旧任务；不占用 Qt 主线程、不因自动计算阻塞面板/星图；失败保留上一次有效结果并记录 `lastAttemptError/lastSuccessAt`，指数退避，不静默清空日历。
- **结果更新：** 成功后原子替换自动条目快照（记录实际 `fromJd/toJd`、`generatedAt`、站点、来源/TLE/OEM revision、`warnings`），写入 persisted snapshot，触发 `AstronomyCalendarController.refreshSavedTransitOverlay()`、应用内凌掩/过境提醒重选、`NotificationController.refreshSubscriptions()` 重排既有本地订阅；若用户未开启自动导入日历，则只更新工具/提醒数据源。
- **与手动快照的关系：** 手动保存的命名条件 + 快照仍按原设计支持“重新计算并更新”；其星历更新默认仅标记过期，不静默替换（自动同步条目与当前筛选设置例外，按上述规则自动重算）。
- **不触发重新扫描的场景：** 仅浏览/翻页/切换日历月份、语言切换、打开详情、设置手动提醒——日历只读本地快照做纯内存投影。

### 条件与结果快照

独立版本化文件 `filesDir/satellite_transit_saved_v1.json`（临时文件→替换的原子写；条数与文件大小上限；损坏 JSON 容错），不占用 Preferences：

```text
SatelliteTransitSavedEntry {
  schemaVersion: 1, id, name, includeInCalendar,
  autoSync?: boolean,                  // true = 当前筛选设置自动同步条目（auto-current）
  windowMode: 'fixed' | 'rolling',     // fixed=保存的 fromJd/toJd；rolling=[now, now+days]
  autoUpdate?: boolean,                // 命名条目是否随卫星数据更新自动重算（默认 false）
  condition: {
    observer: { planet: 'Earth', latitude, longitude, altitudeM, label? },
    fromJd, toJd,                      // 实际最近一次扫描窗口（响应回显）
    satellites: string[], targets: string[], customIds,
    radiusKm, days, minAltitudeDeg, localVisibleOnly
  },
  result: {
    resultId, generatedAt, sourceKind: 'local-scan',
    warnings: string[], skippedSatellites: string[],
    eventCount, truncated: boolean,
    sourceFingerprint?: string,        // TLE 目录/OEM 目录代次/轨道指纹（变化触发自动重算）
    lastSuccessAt?: number, lastAttemptError?: string,
    items: SatelliteTransitItem[]       // 完整字段：id/maxJd/bestJd/bestPoint/geometry/PA/OEM/TLE 元数据
  },
  fingerprint, updatedAt
}
```

- `SatelliteTransitController.load()` 记录响应中的 `fromJd/toJd/site/generatedAt/warnings` 与请求选项为本次扫描上下文，保存的是实际计算条件而非仅面板设置值。
- `fingerprint` 由 `observer + fromJd/toJd + satellites/targets/radius/days/minAlt/localVisibleOnly` 生成；同指纹更新既有 entry。自动同步条目使用 `windowMode:'rolling'`，每次按 `[now, now+days]` 重算并回写实际 `fromJd/toJd`；手动保存条目默认 `windowMode:'fixed'`、`autoUpdate:false`。
- 快照为当前工具可见结果（应用 `localVisibleOnly` 后），`condition` 保留完整条件用于重算；上限沿用原生扫描 `limit=60`。
- 工具动作：自动同步开关、保存并导入/更新、`recomputeSavedEntry(entryId)`（按保存的 `fromJd/toJd`（或 rolling 的当前时间窗口）、站点、选项重新调用 `getSatelliteTransits`，成功后替换快照并刷新日历）、开关 `includeInCalendar`、删除。UI 放在卫星凌掩详情操作行/搜寻选项，并提供紧凑的已导入条目管理区（自动命名、事件数、来源/时间、开关、重算、删除）；不新增网络行为。

### 日历投影与合并

- 新增纯派生模块 `common/derive/satelliteTransitCalendar.ts`：saved entries + 已加载月范围 + 语言 + 当前观测上下文 → `AstronomyCalendarEvent[]`；仅 Earth 且 `includeInCalendar`，按 `at` 落在已加载区间过滤。
- 事件字段：`kind` 沿用 `satellite-solar-transit` / `satellite-lunar-transit` / `satellite-planet-transit`；`jd`/`at` 使用精确 `maxJd`（不取整）；`panel='astro'`、`tab=10`；新增嵌套 `satelliteTransit` 元数据：`conditionId/conditionName/satelliteId/satelliteName/targetKey/ingressAt/egressAt/durationSec/localVisible/targetAltitudeDeg/sunAltitudeDeg/savedSite{lat,lon,alt,label}/propagationSource/oem/tle 摘要/confidence/generatedAt/geometryAvailable`。
- 物理事件 ID 沿用原生 `occl:<kind>:<target>:<sat>:<utcToken>`（缺失按同规则合成）；**条件 ID 不进入物理 ID**。跨条件重复按物理 ID（或 `kind|target|sat|round(maxJd 秒)`）去重并合并 `conditionNames`；不与 `satellite-pass` 去重。
- 标题/正文按当前语言生成（统一凌掩标题规则 + 条件名 + 保存地点 + 快照来源说明）。
- `AstronomyCalendarController` 新增 host hook `savedTransitEntries?()`，在 `mergeEventsWithSatellites()` 中与远端 feed 同级合并；远端 enrich 的逐字段克隆需保留 `satelliteTransit`；新增 `refreshSavedTransitOverlay()`（基于缓存原生响应重建，不重算原生日历），保存/更新/删除/切换语言均走该路径；`loadMore` 与预载月份自然包含 overlay；覆盖说明文案补“已导入凌掩”。
- 筛选/展示：`AstronomyCalendarFilter.ts` 新增 `transit` 类别（“卫星凌掩 / Satellite Transits”），`calendarCategoryOfKind()` 显式映射三种 `satellite-*`（否则默认落入 `planet`）；高亮规则默认覆盖空间站或保存地点可见事件；搜索包含卫星名、目标、条件名；不触发 48h 过境窗口警告与 `satelliteSubFilter`。面板新增凌掩卡片/详情与视觉配色，显示精确时间、持续时间、保存地点可见性、条件名、OEM/TLE 快照来源与置信度。

### 查看星图、提醒与落地（一期）

#### 查看星图

- `MainWindowNativeNode.viewSky` 识别三种 `satellite-*` kind 或 `event.satelliteTransit`：从保存存储按事件 ID 取回原始 `SatelliteTransitItem` 与保存条件，构造扩展后的 `OccultationViewRequest`（显式站点/海拔/精确时刻：前往保存地点用 `bestJd`，保存地点与当前观测地一致时用 `maxJd`），交给现有 `executeOccultationView` 复用统一时间过渡、卫星选中、轨道预览与地点恢复。查看前按 §10.2 校验/重算最新 OEM 精确 `maxJd`。
- `gotoOccultationEvent` CLI 若需支持已导入事件，先查保存存储或把 entry 载入工具列表。

#### 应用内凌掩提醒弹窗（复用现有过境提醒弹窗）

- 复用现有 `MainWindowNativeNode.refreshUpcomingSatellitePassPrompt()` / `satPromptEvent` / 60s 扫描定时器 / 30 分钟提前窗口 / `satPromptDismissedId` 与 `SatellitePassAlertCard` 弹窗（卡片尺寸、入场动画、3D 地球与轨道环视觉、倒计时、关闭、点击跳转），不新建平行弹窗。把选择器泛化为 `pickUpcomingSatelliteAlert(events, now, dismissedId, liveViewEventId, windowMs)`：
  - 候选包含 `satellite-pass`，以及**本地可见**的凌掩事件（`satellite-solar-transit` / `satellite-lunar-transit` / `satellite-planet-transit`，且 `satelliteTransit.localVisible === true`、事件计算站点与当前观测地一致；自动同步条目按当前站点重算后天然满足）。
  - `SatellitePassAlertCard` 增加凌掩模式：标题为“卫星 + 凌日/凌月/凌行星”，显示目标、精确实时时刻/倒计时、目标高度、持续时间、来源与置信度（OEM/TLE 快照）、凌日太阳安全警告；主按钮“查看星图”调用统一 `executeOccultationView`（精确 `maxJd`/`bestJd` 与站点），关闭按物理事件 ID 记录。凌掩弹窗以倒计时/跳转预览为主，不提供过境实时实况窗切换（或仅保留同款倒计时外观）。
- **同一事件优先级（凌掩 > 过境，覆盖原有过境推送）：**
  - “同一事件/同一时段”判定：同一卫星（`satCatalogId` / `satelliteTransit.satelliteId`）且本地可见凌掩时刻落在该卫星过境窗口 `[satStartAt, satEndAt]` 内（允许前后约 2 分钟数值容差）。
  - 选择顺序：先移除被任一合格本地可见凌掩覆盖的过境候选（被覆盖的过境弹窗不显示、不预约过境提醒），再在剩余候选中取最近者；存在合格凌掩时优先显示凌掩。用户关闭凌掩弹窗后，被其覆盖的过境也不降级补弹；凌掩过期或不在当前观测地可见后，过境候选恢复正常。
  - 多个保存条件产生同一物理凌掩时按物理事件 ID 去重（条件名仅作来源），不会重复弹窗/提醒。
- 设置开关复用 `inAppSatellitePassAlertEnabled`（语义扩为“空间站过境/凌掩应用内提醒”，保留原 key 兼容）；仅当应用在前台且引擎就绪时触发，与现有过境弹窗一致。

#### 现有本地通知/订阅管线纳入凌掩（一期不改系统日历/Push）

- 复用现有 `NotificationController.refreshSubscriptions()` + `AstronomySubscriptionFeedLoader.load('satellite')` + `AstronomySubscriptionPolicy.subscriptionCandidates()` + `AstronomyNotificationTiming` + `AstronomyReminderService`（`reminderAgentManager` 本地代理提醒），不新建通知系统：
  - `AstronomySubscriptionFeedLoader` 的 `satellite` 类别除 `getSatellitePasses` 外，合并本地可见凌掩事件（来自已保存/自动同步条目的快照，按当前观测地）；`AstronomySubscriptionPolicy` 的 `satellite` 类别允许三种 `satellite-*` kind，并在候选选择阶段执行与弹窗相同的“凌掩覆盖同卫星过境”过滤（覆盖的过境不注册提醒；同一物理凌掩去重；无凌掩时过境照常）。
  - `AstronomyNotificationTiming`：`topicOfEventKind()` 将三种 `satellite-*` 归入 `satellite`；`isMajorAstronomyEvent()` 纳入；`resolveReminderTimingPlan()` 为凌掩使用短提前量（跟随现有 `passLeadMinutes` 或默认 10 分钟，并受静默时段约束）；文案包含目标/精确时刻/来源与“保存地点可见”语义（太阳事件含滤光警告）。
  - 手动单场提醒沿用 `NotificationController.toggleEventReminder`/`scheduleEvent` 与 `eventId` 去重；通知点击落地经 `CalendarLandingController.ets` / `common/derive/calendarLanding.ets` 识别 `occl:satellite-...` 与 `event.satelliteTransit`，定位日历事件详情或调用统一 `executeOccultationView`，不误走 `Sun/Moon` 普通目标或过境实时分支。
  - 一期不修改 `CloudPushSubscriptionService`/Push Kit 云端主题、不接入系统 Calendar Kit、不实现桌面卡片/实况窗的凌掩提醒；这些属于二期。

### 验证

- 新增 `scripts/test-ohos-satellite-transit-calendar.mjs`：投影、跨月边界、精确时间、ID/去重（跨条件、与 `satellite-pass` 不冲突）、多语言、地点语义、`transit` 筛选/搜索/高亮、快照持久化（损坏/版本/上限/原子写）、自动同步滚动窗口与触发/防抖/单飞/失败保留旧结果、手动重算替换。
- 新增/扩展提醒优先级测试：`pickUpcomingSatelliteAlert`（凌掩覆盖过境、仅凌掩、仅过境、凌掩不本地可见时不过滤过境、关闭后不降级、过期恢复、同物理凌掩去重）、`SatellitePassAlertCard` 凌掩模式字段与跳转、`AstronomySubscriptionFeedLoader`/`AstronomySubscriptionPolicy` 的 `satellite` 类别接受凌掩并执行同一覆盖过滤、`AstronomyNotificationTiming` 主题/高亮/提前量、`CalendarLandingController` 凌掩落地路由。
- 扩展 `test-ohos-astronomy-calendar.mjs`、`test-ohos-calendar-filter.mjs`、`test-ohos-calendar-landing.mjs`、`test-ohos-reminder-contract.mjs`、`test-ohos-occultation-events.mjs`、`test-ohos-subscription-feed.mjs`；确认 `CloudPushSubscriptionService` 与系统 Calendar Kit 无新增依赖/网络行为。
- 真机：扫描 OEM 窗口内 CSS/ISS 凌日/凌月 → 保存并导入 → 天象日历对应月份出现事件、类别筛选可用、详情可提醒；点“查看星图”按保存地点与精确时刻进入统一预览且目标/轨迹一致；切换语言、观测地、重启应用后条目保留；删除/关闭开关/重新计算后日历正确刷新；构造过境 + 同卫星本地可见凌掩场景，确认应用内只弹凌掩卡、无过境降级弹窗，订阅提醒同理；卫星目录/TLE/OEM 更新后自动重算并刷新日历与提醒。
- 文档同步：`CLI.md`（如扩展命令/状态字段）、`CHANGELOG.md`。

## 2026-11-11 最终界面修订（取代下方初版说明）

- 按用户视频改为图文时间线：月份左右切换，“更多天象”追加下一月，点击卡片显示详情及“查看”。查看后关闭面板并前往星图事件时刻。移除月历格子及普通 UI 的逐条提醒按钮，改由设置按类别订阅；提醒 CLI 保留用于诊断。
- 数据已扩展为节气、主要月相、流星雨预计极大和行星合/冲/大距。流星雨为目录模型估算；日食/月食及卫星过境尚未加入此列表，卫星订阅使用独立预测。全局时刻不等于当地可见。
- `scripts/generate-calendar-art.mjs` 生成原创 SVG 插图，未复制 SkyGuide 私有素材；夜间使用现有主题遮罩与文字色。日历本身不联网。中文/英文，其余语言暂回退英文。
- Controller 增加 `loadMore()`，追加月份并保留已选详情，序号守卫防止陈旧响应覆盖新月份。只由明确“查看”操作改变星图；数据读取/订阅不改模拟时间。
- 语义 CLI 增加 `loadMoreCalendarEvents`、`closeCalendarEvent`。通知传稳定 eventId/eventAt，加载对应月份后打开详情，未找到不得声称成功。
- 当前纯逻辑验证：calendar 16 项、native calendar 14 项通过；集成构建与真机结果见 CHANGELOG。下方保留初版实现背景，不代表最终交互或最终覆盖范围。

## 初版实现背景（已被上述修订部分取代）

Implemented 2026-11-11. Calendar ownership is limited to the new state/model, controller, panel, text helper, this document and `scripts/test-ohos-astronomy-calendar.mjs`. Parent task owns shell/CLI/notification integration and Dirac owns the native endpoint. No build, installation or commit was performed by the calendar task. Existing disabled desktop forms remain disabled.

## Behavioral scope and provenance

Only section 5 of the user-specified `notifications-widgets-tours.md` was consulted for SkyGuide behavior: a local month feed, event navigation and a reusable source. No decompiled implementation, proprietary assets, remote custom feed or remote event imagery is used. There is no runtime network access in this feature.

The calendar displays device-local Gregorian months, previous/next navigation, day selection, full-month event list, event detail, View sky and Remind me. Available groups are native solar terms (including equinoxes/solstices) and the four principal lunar phases. Eclipses, planetary events, meteor peaks, comets and satellite passes are explicitly not offered. Global event instants do not imply local visibility.

## Parent integration contract

- State: `state/AstronomyCalendarStore.ets`, instantiated once as host `@State`; panel receives it as `@ObjectLink calendarStore`.
- Controller: `new AstronomyCalendarController(port, store, hooks)` with the existing `CommandPort`.
- Hooks: `viewSky(event): void`, `remind(event): Promise<AstronomyCalendarReminderResult>`, `feedChanged(events): void`. The result extends `AstronomyReminderResult` with optional localized `message`; `ok`, `error`, `reason`, `code`, reminder IDs and partial replacement metadata come from the service, never from interpreting message text. The calendar blocks past events and duplicate in-flight reminders with explicit failure results.
- Methods: `loadMonth(year, month)` (month 1–12), `reload()`, `previousMonth()`, `nextMonth()`, `selectDay(day)`, `selectEvent(id)`, `showMonthEvents()`, `viewSky(id)`, `remind(id): Promise<AstronomyCalendarReminderResult>`, `setLanguage(language)`, `dispose()`.
- Panel: `AstronomyCalendarPanel({ calendarStore, host, language, panelFontSize })`; host has the corresponding action methods except loadMonth/setLanguage/dispose. `remind` returns the same structured result. Root is a Column: the host provides scrolling. The fixed calendar Grid has both row and column templates and does not create a second scrolling area.
- Theme: `onWillApplyTheme` derives `ThemeSlots`; text/sub/softStrong/accent/onAccent come from theme. The four initially proposed color props remain accepted for source compatibility but are superseded by theme slots. `panelFontSize` is the base size, default 14.
- Route: host panel ID `calendar`. No host builder is passed into this component. Host CLI should call these same controller methods and report store `loading/error/loaded`, selected day/ID and events; do not treat initial command acceptance as load completion.
- Language: pass current language to the panel and call controller `setLanguage` at initialization and on language changes. Chinese uses `zh*`; other languages fall back to English. This regenerates titles/body and feed without native recalculation. It does not modify the general I18n table.
- Lifecycle: call `dispose()` when destroying controller ownership, not simply when closing a panel that will reuse the same instance. Create a fresh controller if ownership restarts. Refresh after device time-zone changes or application resume as appropriate.

The feed callback is the currently requested month, cleared immediately when a new query starts. It is not a persistence or reminder-cancellation signal. Notification/card consumers may reuse the model, but must not cancel scheduled reminders because this visible-month feed changes. No desktop form is enabled here.

`state/AstronomyCalendarEvent.ts` exports `AstronomyCalendarEvent` with `{id,kind,title,at,jd,body,target,panel,tab,timeScale?}`. `at` is Unix milliseconds derived from `jd`; `jd` is the native UT instant (application UTC convention), `timeScale` is `UT`. Native IDs are retained across language changes. `kind` is `solar-term` or `moon-phase`. `target` is Sun/Moon; detail destinations are `astro/8` (almanac) and `astro/6` (lunar phases). The shell entry remains `calendar`.

Only the explicit View sky hook may animate simulation time and select a target. Loading, changing month/day, inspecting detail, localizing and scheduling a reminder never perform time/selection writes.

## Native query

The controller uses only `getAstronomyCalendarEvents`, via `requestLongRunning`, with JSON `{year,month,startJD,endJD}`. The bounds represent local midnight at the first of the month and the first of the following month, converted to UT JD. They are half-open and account for daylight saving changes; no fixed 30-day or 24-hour iteration is used. Years 1–3000 are supported independently of the simulation year. The native string `YYYY-MM` form represents UTC months and is intentionally not used by this local-month UI.

Response requires `{ok:true,year,month,startJD,endJD,timeScale:'UT',events:[...]}` matching the request. Rows require native `id`, `kind`, integer `index` (solar 0–23; phase 0–3), and finite `jd`. Unknown groups are ignored, duplicate IDs are suppressed, and rows outside the exact month are excluded. Corrupt supported rows or wrong response context produce an error, not an empty-success claim. `at`, title, body and routing are normalized locally, with Chinese/English explanations of visibility limitations. No fake sample events are used at runtime.

Older `getMoonPhases`, `getEclipses`, `getPhenomena` and even `getAlmanac` (via Planet RTS) temporarily modify shared simulation time. They are not fallback sources. An early seasonal-only prototype was replaced completely. See `NATIVE-ASTRONOMY-CALENDAR.md` for native algorithm and precision constraints.

## Verification

`node --test scripts/test-ohos-astronomy-calendar.mjs scripts/test-ohos-notification-controller.mjs scripts/test-ohos-notification-services.mjs`: 44 passing tests, including 14 calendar tests for date boundaries, DST/offset requests, routing, read-only queries, stale callbacks and structured reminder results. Integration mocks execute NotificationController → calendar → the actual CLI reminder block, checking permission, quiet-hours, quota and partial replacement failures, ID zero, duplicate requests and successful scheduling despite list-refresh failure. Localized text does not determine success. Tests execute TypeScript-stripped source; they do not compile ArkUI or execute production C++ ephemerides.

`node scripts/check-ohos-ui-contract.mjs` passes with the parent's updated baseline (36 panels, 53 ID anchors). The structured-result follow-up changes NotificationController scheduling, calendar controller/panel types, and the host hook/import plus exact CLI reminder block by explicit user authorization. CLI returns top-level `ok`, failure `error`/`reason`/`code`, and the full nested `reminder` result. No build, device action or commit was performed; device behavior and ArkTS compilation remain parent verification.

## Official API evidence

MCP query: `ArkUI Grid columnsTemplate GridItem @Observed @ObjectLink 嵌套对象 数组 V1`. Full documents retrieved before UI implementation:

- `alliance/document/cn/harmonyos-guides/arkts-observed-and-objectlink`: https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-observed-and-objectlink — V1 host @State to child @ObjectLink; replace arrays at the observed store's first level, never reassign the ObjectLink itself.
- `alliance/document/cn/harmonyos-references/ts-container-grid`: https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-container-grid — Grid/GridItem and string column/row templates, supported from API 7, compatible with project API 24. No API 26-only container or V2 state is introduced.

Grid keys include event count so asynchronous data updates replace plain-data cells. Event keys include localized titles so language changes rebuild plain-data row content. Selected state is driven by observed store values, including onAccent text for accent backgrounds.
