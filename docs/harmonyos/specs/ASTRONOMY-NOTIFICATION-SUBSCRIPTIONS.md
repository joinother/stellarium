# 天象与卫星通知订阅（Astronomy Notification Subscriptions）

> 现状基线：2026-12-30。本文描述当前实现，已合并并取代 2026-11-11 的订阅与手动提醒旧稿及 2026-10-14 的 `NOTIFICATION-CONTENT-EXTENSION-DESIGN.md`、`NOTIFICATION-EVENT-CATALOG-DESIGN.md`（旧稿均已删除，历史见 git 与 CHANGELOG）；底层手动提醒 API 仍保持兼容，细节并入 §6。通知落地与选中锚定见 [ASTRONOMY-CALENDAR.md](ASTRONOMY-CALENDAR.md)、[SCREEN-ANCHOR-2026-09-09.md](SCREEN-ANCHOR-2026-09-09.md)；卫星凌掩元数据与优先级见 [OCCULTATION-TRANSIT-BAND-SYSTEM.md](OCCULTATION-TRANSIT-BAND-SYSTEM.md)；字段与命令以 [../CLI.md](../CLI.md) 为准，云端外发字段另见 [../../PRIVACY-POLICY.md](../../PRIVACY-POLICY.md)。

## 1. 通道、范围与持久化

- **本地代理提醒（`reminderAgentManager`）**：负责天象自动订阅、卫星过境/凌掩自动订阅以及用户手动预约的单场提醒；离线计算与调度，系统到点触发。
- **应用内卫星过境浮窗**：打开应用时若 30 分钟内有 ISS/天宫可见过境，在星图上方弹出 3D 过境卡；不依赖系统通知权限，独立于订阅开关。
- **华为 Push 云端订阅（`CloudPushSubscriptionService`）**：负责火箭发射、亮彗星/极光等突发动态、本地权限受限时的流星雨兜底，以及空间站过境的云端续接；需用户开启对应主题并同意隐私协议。
- 三通道互不冒充：云端推送失败不影响本地提醒；本地通知失败不会伪造云端成功。
- 新安装默认所有自动订阅与云端主题关闭；偏好文件 `stellarium_astronomy_reminders`、键 `manual_preferences_v1`，带 `subscriptionsVersion:1`。旧版手动偏好迁移时关闭自动订阅分类，保留静默时段与提前量等用户设置；非法或损坏偏好读取失败并阻止排程，不回退为“已开启”。
- 默认策略：`timingMode='smart'`、静默 22:30–06:30 且仅限卫星（`dndEnabled=true`、`dndSatelliteOnly=true`）、卫星提前量 `passLeadMinutes=10`、应用内浮窗开启、通知默认跟随当前地球观测位置（`regionId` 读取时归一为 `follow`）。

## 2. 模块与编排

| 模块 | 职责 |
| --- | --- |
| `state/NotificationStore.ets` | `@Observed` 状态：授权、偏好/主题/时机/静默、分类订阅结果、云端状态、提醒列表与规范化事件 ID |
| `capability/NotificationController.ets` | 偏好串行读写与回滚、授权、订阅对账（revision/防抖/单飞）、手动提醒、提醒列表与小组件同步、云端同步节流 |
| `capability/AstronomySubscriptionFeed.ets` | 天象月历与卫星过境/凌掩/星链列车订阅源加载、缓存、失效代际、观察者一致性检查 |
| `qability/AstronomySubscriptionPolicy.ts` | 远程消息门禁、候选校验/去重/优先级/上限、主题映射 |
| `qability/AstronomyNotificationTiming.ts` | 预设、主题归属、高亮事件判定、提醒时机/文案（智能窗口、提前一天、临场 1 小时） |
| `qability/AstronomyNotificationPolicy.ts` | 提醒/普通通知校验、路径规范化、指纹/事件键、静默判定、系统错误码映射 |
| `qability/AstronomyReminderService.ets`、`AstronomyReminderMetadata.ts` | 发布/替换/核验/取消代理提醒，持久化所有权日志、旧记录保护、诊断 |
| `qability/AstronomyNotificationService.ets` | 普通本地通知发布/取消/授权与系统状态查询 |
| `capability/CloudPushSubscriptionService.ets` | Push 订阅同步/退订、摘要去重、粗粒度坐标与本地覆盖时间计算 |
| `panels/settings/NotificationSection.ets` | 设置页通知区：主题/预设/高亮、应用内浮窗、时机/静默/提前量、已注册提醒列表 |

- 偏好保存：串行写队列 `preferenceQueue`，写入前递增 `subscriptionRevision` 并记录待对账分类；落盘/刷新失败回滚到上次已保存值并显示错误。写入成功后在防抖时间触发对账与云端同步。
- 对账：`reconcileSubscriptions` 按分类加载系统已注册提醒、读取系统通知状态与隐私同意，再加载订阅源并计算候选；前台、隐私同意、隐私缓存与 revision 在异步前后重复校验，过期请求不得发布。并发刷新合并为单飞；被忙碌操作挡住或退后台的刷新保留 `subscriptionRequested`，在前台/操作结束后恢复一次，不做定时轮询或后台自重试。
- 构造与读取偏好本身不写存储、不申请权限、不排程；用户打开主题/预设/日历筛选订阅且尚未授权时，先请求系统通知授权，拒绝则撤回开关。
- 触发对账的实际时机：引擎就绪回前台、位置/卫星目录/保存凌掩条件变化、设置项或静默/提前量变更、日历“订阅当前筛选”、显式 CLI 切换分类。

## 3. 订阅源与缓存

### 3.1 天象（`astronomy`）

- 以真实当前时间为基准向后加载 45 天，最多读取 3 个设备本地公历月（`getAstronomyCalendarEvents`），经共享 `calendarNativeEvents` 转换；月缓存键包含年、月、本地月 `[start,end)` 与语言，LRU 6 条、TTL 6 小时，同一在途请求共享 Promise，失败不缓存；`invalidate()` 清空缓存与在途引用并递增代际，旧响应不得回填或返回。
- 每次加载返回新的 `generatedAt`，候选筛选仍按真实当前时间重新过滤，不能把缓存中的过期事件当未来事件。
- 云端动态天象（亮彗星、极光地磁暴、突发天象）在天象日历正常展示并支持手动单场预约，但不进入本地自动提醒对账；自动触达统一由云端 `topicTransient` 独占，避免本地与云双响。`digest` 分类不参与本地自动排程。

### 3.2 卫星（`satellite`）

- 必须取得有效地球观测者（`getObserverInfo` 返回地球、有限经纬高）；观察者键为 `纬度(5位小数):经度(5位小数):海拔(取整)`。默认卫星 ID 为 `['25544','48274']`，允许 1–8 个纯数字 NORAD ID。
- 对每颗卫星以真实时间调用 `getSatellitePasses`，payload 为 `{id,hours:48,limit:32,minElevation:10,visibleOnly:true,startJD}`；`startJD` 由真实起算时间换算，原生 `Satellite::getPassPredictionsAtEpoch()` 以只读方式独立推演（OEM 优先、窗口外回退 TLE/SGP4，不改共享模拟时钟或星历缓存）。旧 UI 无 `startJD` 的模拟时间接口保持不变。
- loader 仍保留对 `reason:'explicit_epoch_prediction_unsupported'` 的失败封闭分支：遇到该错误直接失败，绝不省略 `startJD` 回退到会修改共享状态的旧预测器。该分支是兼容保护，不代表当前原生未实现只读显式历元预测（详见 [SATELLITE.md](SATELLITE.md)）。
- 响应必须 `ok:true`、`satelliteId` 与请求一致、`orbitValid:true`、`dataStatus==='local'`、`calculatedAt` 距真实起算时间 ≤120 秒且 `passes` 为数组；`stale`、`invalid_orbit`、使用模拟时间或计算期间观察者变化均明确失败，不编造过境。
- 只接受 `visible:true` 且非 `ongoing`、峰值（优先 `peakJD`，缺省回退 `startJD`）位于 `[from,until)` 内的事件；事件 ID 为 `pass:<norad>:<observer.key>:<floor(峰值秒)>`，`panel:'satellites'`、`tab:0`、`kind:'satellite-pass'`，保留开始/结束时间与最高仰角；单星 48 小时窗口、缓存键 `observer.key|ids`、TTL 3 分钟、LRU 4 条，加载结束后再次确认观察者键未变。
- 星链列车作为附加项：`getStarlinkTrainPasses`（48 小时、最低仰角 20°）只保留 `isTrain`、可见、最高仰角 ≥20° 的批次，每批次取最高一场；失败不影响空间站主链。
- 合并本地保存的卫星凌掩/凌日：只取当前站点重算/保存且 `localVisible:true`、未被隐藏的记录；在候选选择前应用 `applySatelliteAlertPriority()`——同一卫星的合格本地可见凌掩落在过境窗口内时移除该过境（多个保存条件按物理 ID 去重），只提醒凌掩，不降级补发过境；凌掩不再本地可见或过期后过境恢复。

## 4. 候选、主题与时机

- 分类 `astronomy` 与 `satellite` 分开；天象主开关管理 `topicMeteor/Planet/Moon/SolarTerm`，卫星过境单独管理，火箭发射（受 `ROCKET_LAUNCH_FEATURE_ENABLED` 门控）与突发天象为云端主题。`highlightOnly` 只把本地天象限定到重大事件，并随云端请求上传；本地卫星候选不受高亮过滤。
- 预设：`recommended`（流星、行星、月相、卫星、突发，智能窗口、仅卫星静默）、`stations`（仅卫星）、`dark_sky`（不带卫星，提前一天）、`paused`（全部关闭）；应用预设设置主题与时机（`paused`/`stations` 不改时机），不覆盖用户的静默时段与卫星提前量。预设同步也受通知授权门禁。
- `subscriptionCandidates()` 校验 feed 结构、`generatedAt` 距当前 ≤5 分钟、卫星 `observerKey`、分类隔离及 `jd/at` 误差 ≤1 秒；去重键 `kind:id:floor(at/1000)`，要求 `fireAt > now+30000` 且事件未超过 `until`。每分类最多保留 6 条：非节气优先于节气、各自按实际时间排序，截断后再按时间排序。
- 时机：`smart` 按事件类型选择最佳观测窗口（如日月食提前一天 18:30 或临场 30 分钟、流星雨极大 19:00、满月 17:30、节气 09:00、行星冲合/大距按观测时段）；`day_before` 统一前一日 19:00；`just_in_time` 事件前 1 小时。卫星过境与凌掩使用 `passLeadMinutes`（0–60，默认 10）提前量并附目标/地点/来源/置信度文案，太阳凌日附滤光安全提示。
- 静默：卫星过境/凌掩在提醒时刻落入静默时直接跳过（`skippedByQuietHours`），不顺延；天文事件在 `dndSatelliteOnly=false` 时由时机引擎移到静默前安全窗口（优先前一日 19:30，其次静默前 30 分钟/结束后 15 分钟），无法移出则跳过。用户从日历手动预约的单场提醒不受静默时段限制。
- 定时发布统一按分钟向下取整后再检查“必须晚于当前 30 秒”，最多可早于事件 59.999 秒触发；原始事件时刻、JD、事件标识与落地路由保持精确。该分钟截断是应用发布策略，不冒充系统 API 契约。

## 5. 事件类型、主题、文案与通知形态现状

### 5.1 事件类型与主题映射

- **原生日历事件**：地球为 `solar-term`、`moon-phase`、`meteor-peak`、`planetary-event`（`subtype` 为 `opposition`/`conjunction`/`greatest-elongation`，月合行星、行星与亮星合相也使用 `planetary-event`+`conjunction`）、`solar-eclipse`、`lunar-eclipse`；非地球为 `planetary-event`、`companion-phase`、`companion-eclipse`、`planetary-season`。物态细分由 `phaseIndex`、`isSupermoon`、`subtype`、`direction` 等字段表达，不拆成独立 kind。
- **本地叠加与远端事件**：`satellite-pass`（星链列车带 `satArchetype:'starlink_train'`）、`satellite-solar-transit` / `satellite-lunar-transit` / `satellite-planet-transit`、掩星预报 kind、`rocket-launch`、`spacecraft-reentry`、远端动态 `aurora-alert` / `comet-event` / `comet-alert` / `spaceflight` / `transient` / `editorial`。本地自动天象订阅只读取原生日历；卫星自动订阅额外合并卫星过境与当前站点本地可见的保存凌掩/凌日；火箭、突发与远端动态不进入本地自动天文对账（火箭/突发由云端主题负责，其余仅日历展示与手动预约）。
- `topicOfEventKind()` 映射：`satellite-pass` 与三类卫星凌掩 → `satellite`；`meteor-peak` → `meteor`；`moon-phase`/`companion-phase` → `moon`；`solar-term`/`planetary-season` → `solar_term`；`rocket-launch`/`spaceflight` → `rocket`；`comet-event`/`comet-alert`/`aurora-alert`/`transient` → `transient`；其余为 `planet`。`spacecraft-reentry`、掩星与 `editorial` 等不参与本地自动订阅。
- `highlightOnly` 将本地天象限定为重大事件：日月食；指定主要流星雨代码或关键词；新月/满月/超级满月；二分二至；行星冲日/大距/合相；全部卫星过境与凌掩；以及远端高亮/彗星/极光/航天/突发事件。预设、主题开关与云端主题见 §4、§6。

### 5.2 文案与点击路由

- 当前代理提醒使用 `title` + `content` + `expiredContent`（后两者相同）和 WantAgent 路由；没有设计稿的 `detailLines`/`progress`/`category` 独立字段，主题由事件 `kind` 推导。
- 标题：订阅与手动提醒为 `星象仪 · <事件标题>`（非地球加 `【行星】` 前缀）；卫星过境标题取卫星名称，星链列车为本地化的 `星链列车（N 颗）`；卫星凌掩使用保存条件结果事件标题。
- 正文由 `resolveReminderTimingPlan()` 生成单句，按 `smart`/`day_before`/`just_in_time` 与事件类别变化：日月食（准备/当日或食相说明）、流星雨（月距近似月光判断与 Bortle 建议）、月相（新月/满月/超级满月/微满月）、行星（冲日/东西大距/合相方位）、分至点（南北半球语义）；卫星过境为峰值前提前量与最高仰角提示，卫星凌掩附加保存地点、目标高度/持续时间、轨道来源、置信度与太阳凌日滤光警告。
- 文案通常不出现经纬度；例外是卫星凌掩保存地点缺少名称时，`siteLabel` 回退为 `纬度°, 经度°`（两位小数）。该边界行为不等同于云端 Push 的粗粒度位置外发（见 §6）。
- 点击：天文类订阅/手动提醒走 `panel:'calendar'` 精确事件定位；卫星过境走 `panel:'satellites'`、卫星凌掩走 `panel:'sky'`，由 `CalendarLandingController` 统一进入星图落地；云端推送 `clickData` 走同一控制器。设计稿中“日月食→天文计算食页面、流星雨→流星雨面板、月相→月相面板”的分类型页面路由未采用。

### 5.3 通知形态现状

| 形态 | 当前状态 |
| --- | --- |
| 基础文本通知 | `AstronomyNotificationService.publish` 支持基础文本与多行文本，供通用发布 CLI 使用；自动订阅与手动预约走 `reminderAgentManager` 代理提醒的标题/正文 |
| 多行文本 | 通用服务与 `publishAstronomyNotification` CLI 支持 `lines`/`additionalText`；自动订阅与代理提醒未使用多行模板 |
| 代理提醒 | 已实现；代理提醒开放能力 2026-11-03 审核通过，Debug Profile 与设备发布/触发已在 2026-11-11 验证（仍受每设备系统通知、配额与权益约束） |
| 图片通知 | 未实现，无图片类型调用 |
| 自定义通知 slot / 分类静音 | 未实现；无按八大类建立 slot 或应用主题与系统类别一一映射，仅小组件发布提醒时使用 `SlotType.CONTENT_INFORMATION` |
| 实况窗 | 不可用：仅有休眠代码骨架（见 §10），无用户可达入口、无功能测试；AGC 已于 2026-10-09 以场景不符退回 |
| 应用内卫星过境浮窗 | 已实现，为星图内 3D 卡片（提前 30 分钟），不是系统通知或实况窗 |

## 6. 本地代理提醒：发布、所有权与失败

- 提醒校验：标题 ≤1024 字节、正文 ≤3072 字节、无控制字符；路由字段与 `eventAt/jd` 一致；`eventKey` 含 `subscription:<category>:` 命名空间，手动与订阅互不覆盖。
- 所有权：应用私有 Preferences `stellarium_reminder_metadata_v1` 的 `journal`（版本 1），保存单调递增的 `nextNotificationId`（≥1e9）与最多 128 条条目。发布顺序为“写入待定条目（reminderId=-1）→ 系统发布 → 回读核验系统 ID/请求指纹 → 绑定 reminderId”，再取消同事件旧提醒；每一步失败都保留旧提醒并报告实际错误。
- 不可变指纹包含 notificationId、提醒类型、标题/正文、目标 bundle/ability、日历日期时间（秒缺省按 0）、闹钟 hour/minute/daysOfWeek 等；timer 剩余秒数不参与核验，但原始请求时长参与替换签名。系统返回字段不足或回读不一致时 `partial`/`metadata-unverified` 失败封闭，后续显式操作可恢复唯一匹配的待定条目。
- 旧记录无所有权日志时不会被自动认领或取消；与候选请求完全匹配（仅忽略新分配 notificationId）的旧日历提醒以 `legacy-reminder-unverified` 阻塞重复发布，由用户显式处理。
- 取消：关闭分类或替换提醒只取消本分类拥有的条目；`cancelOwned()` 先重新查询系统提醒并复核指纹/ID（包含 ID 0）再取消，绝不 `cancelAll` 代替分类取消。隐私同意撤回只阻止新发布，不阻止取消已关闭的订阅提醒。手动“清除全部”才调用 `cancelAll`。
- 配额与错误：订阅发布每次最多允许 24 条本应用有效系统提醒（含手动提醒，在串行队列内计数）；相同事件去重不占新名额，替换需先有空位。`1700001` 表示系统通知未开启，`1700002` 表示数量/权益配额不足，`201` 表示代理提醒权限被拒；`1700002` 停止本批，单条已过近（30 秒内）只跳过该条。无任何有效系统提醒时关闭并持久化对应分类开关、展示真实错误；部分成功的批次保留并明确标记失败，不伪造订阅成功。
- 冷启动/重启：从系统提醒列表与 journal 恢复所有权和路由，不重复发布；系统已删除的条目清理所有权记录。`list()` 合并桌面小组件预约条目（按 reminderId 映射 eventId/source），同步回写小组件提醒集合与规范化 `remindedEventIds`。
- 点击路由：同时写入 WantAgent `parameters` 与 URI 回退 `skyinstrument://astronomy/reminder?notificationId=<id>&route=<encoded-json>`；QAbility 校验格式与面板白名单后消费，缺参数时仍保留精确 `eventId/eventAt/jd/target/observerPlanet` 语义。
- 诊断：`getAstronomyReminders diagnostics` 或 `{"diagnostics":true}` 要求前台且隐私同意（异步前后各检查一次），只读返回白名单回读字段、实际/期望指纹、所有权与 WantAgent 参数/URI 是否存在、journal 摘要与修复状态；不输出任意 WantAgent 参数、原始 URI、token 或文件路径，且不修复/改写日志。
- **手动单场与父层接口**：`NotificationController.scheduleEvent(event)` 接收日历事件，固定路由 `panel:'calendar'` 并保留 `eventId/eventAt`，返回带 `message?` 的结构化结果；`calendar.remind(id)`、`remindCalendarEvent` 与面板 host 使用同一结果，排程后的列表刷新失败不覆盖排程结果。旧 `refreshStatus/requestAccess/scheduleCountdown/scheduleAtDateTime/scheduleDailyAlarm/clearReminders` 及 DND/提前量入口保持兼容；三个旧快捷方法只调用 `openCalendar?()` 打开日历。`NotificationSection` 保留提醒列表/偏好 props 与刷新、查看、取消、清除回调；列表合并订阅、日历预约与小组件条目。手动单场预约在 Controller 侧传 `dndEnabled:false` 豁免静默（见 §4）。
- **底层服务校验**：`AstronomyReminderService.schedule(payload, bundleName?, preferences?, canInteract?, maxActiveReminders?)`；`bundleName` 为运行时包名，`maxActiveReminders` 可选 1–30（订阅对账传 24，手动不传），`canInteract` 拒绝返回 `interaction-unavailable`。payload 字段含 `eventAt/jd/target/observerPlanet/subscription/leadMinutes/quietHours`，`leadMinutes` 仅 calendar 可用且为 0–525600；`at` 与 `eventAt`/`leadMinutes` 差 ≤1 秒且不得晚于事件，触发时间先按分钟取整再检查 `>now+30000`（见 §4）。偏好校验含 `dndSatelliteOnly`：为真时偏好静默仅作用于 `kind:'satellite-pass'` 或 `subscription:'satellite'`；静默起点包含、终点不包含；`startMinutes===endMinutes` 在服务纯校验中不视为静默，`setQuietHours(true)` 拒绝相同起止。结果 reason 另含 `local-budget`、`metadata-unavailable`、`metadata-unverified`、`metadata-id-exhausted`、`metadata-commit-failed`、`ownership-mismatch`、`legacy-reminder-unverified`、`interaction-unavailable`。
- **普通通知与平台边界**：`AstronomyNotificationService.publish` 校验 `id` 为非负 32 位整数、`title` ≤1024 字节、`text` ≤3072 字节、`lines` 最多 3 行（每行 ≤1024 字节）；带 route 时必须传运行时 bundle；`cancel(id)` 异步等待且 ID 0 有效。代理提醒系统配额为 API ≤25 共 30 条、API 26+ 共 64 条（未获权益可能为 0）；calendar 提醒使用设备本地 `LocalDateTime`，无 API 26 固定时区能力，设备时区变化后需重新选择/排程。

## 7. 云端 Push 与本地/云端分工

- 端点：`POST https://skyinstrument.cn/push/v1/subscription` 与 `/push/v1/subscription/unsubscribe`，连接/读取超时各 6 秒；离线构建或未同意隐私时跳过。仅在系统通知已开启且至少一个云端主题有效时同步；关闭全部主题或撤回隐私同意时自动退订，本地提醒不受云端失败影响。
- 云端主题：`rocket`（受功能门控）、`transient`、`satellite`、`meteor`（仅当 `localReminderUnavailable`，即本地代理提醒权限被拒 201）；`planet/moon` 固定为 `false`。请求携带匿名 Huawei Push Token（`PushTokenFetcher`，缓存在内存）、主题开关、`highlightOnly`、`timingMode`、`passLeadMinutes`、静默时段、设备 UTC 偏移与语言。
- 位置最少化：仅开启卫星过境时上传四舍五入到 `0.05°`（约 5 km 网格）的纬度/经度，并上传 `localSatelliteCoveredUntilMs` 供云端跳过本机已覆盖的过境；未开卫星但开 `transient` 时只上传 1° 整数纬度、经度为空；其余情况经纬度均为 `null`。服务端只保存匿名订阅偏好，不接收 SN/UDID/账号/精确位置；完整外发字段登记于 `PRIVACY-POLICY.md`。
- 去重：请求摘要包含 token、所有主题/时机/静默/提前量、UTC 偏移、粗坐标、覆盖时间 6 小时分桶与语言；摘要未变不重复请求。并发同步合并为最新一次输入，单飞执行。
- 本地覆盖时间：本机卫星订阅正常对账后，默认上报 `now+46h` 为覆盖线；若 48 小时窗口候选达到 6 条上限而被截断，则上报最后实际排程峰值 +5 分钟（不超过 46 小时）。冷启动时若卫星开关开启且未标记本地提醒权限被拒，按实际活跃的本地卫星提醒最大峰值 +5 分钟恢复覆盖线，避免本地与云端同场双响；权限被拒、开关关闭或无法恢复时覆盖为 0，交由云端续接。
- 卫星本地与云端混合：本地 feed 失败时先取消本分类拥有的本地提醒并清空覆盖线；若云端通道可用，保持卫星开关开启并提示“本地轨道数据待更新，已交由华为云端按 5 km 模糊网格推送过境”；仅在没有云端通道时才关闭并持久化卫星开关。期间本地权限被拒（201）同样允许云端接管；系统通知被关闭时回滚对应分类，配额/权益失败（`1700002`）停止本批并保留已有提醒，卫星在云端通道可用时继续由云端接管。
- 远程消息门禁：`acceptsRemoteAstronomyMessage(ContentNotice, Preferences, consent, notificationsEnabled, now)` 是纯校验函数，检查隐私同意、系统通知、`subscriptionsVersion===1`、`ContentNotice` 有效期与类别（仅 `astronomy`/`digest`），并在全类别静默时拦截；仅卫星静默不拦截远程消息，紧急事件也不绕过这些门禁。云端实际投递与客户端接收路径由服务端/后续接入负责，本模块不从远程通知生成本地代理提醒。

## 8. 通知落地

- 卫星落地（本地通知 `panel=satellites`、`kind=satellite-pass`/凌掩、云端 `clickData` `panel=sky`、`landingSource=push`）统一进入 `QAbility.routeCardWant` → `CalendarLandingController.handle()`：无条件开启 hints 与轨道线并保持幂等；非实时窗口先跳至事件时刻，实时窗口保持当前时间；`searchObject('object|Satellite|<NORAD>')` 选中后默认固定当前屏幕位置，再 `moveToSelected` 居中并调整 FOV，动画结束后在居中位置重新锚定；目标 `displayed=false` 或未找到时给出明确提示。
- 日历类提醒按 `eventId/eventAt` 进入日历：先加载目标月份，再以精确 ID 且时间误差 ≤1 秒匹配；不匹配不伪造选中。推送允许既有放宽规则并在首次缺远端条目时等待一次。URI 回退保留同一事件身份与时间。
- 冷启动延迟会话恢复与通知落地的竞态由 `StelScriptMgr.cpp` 的 `__OHOS__` 守卫处理；详见 `ASTRONOMY-CALENDAR.md` §7.2 与 `SCRIPT-DESIGN.md`。

## 9. CLI、验证与已知限制

- 语义 CLI（前台且隐私同意有效）：`getNotificationSubscriptionState`、`setNotificationSubscription`（`astronomy|on/off` 或 `satellite|on/off`，等待持久化与重排，失败回滚/取消失败返回 `ok:false` 及 `reason/error/state`）、`setNotificationQuietHours`（JSON `{enabled,startMinutes,endMinutes}`，0–1439 整数且起止不同，等待落盘校验）。提醒诊断走 `getAstronomyReminders`；`scheduleAstronomyReminder` 缺省 `leadMinutes` 取已保存的 `passLeadMinutes`；`scheduleNextSolarTermReminder` 按真实时钟查询原生日历未来 1–2 个月取下一节气；手动提醒/普通通知命令保持兼容。
- 重点 Node 测试：`test-ohos-notification-services.mjs`、`test-ohos-notification-controller.mjs`、`test-ohos-subscription-feed.mjs`、`test-ohos-notification-integration.mjs`、`test-ohos-notification-timing-and-studio.mjs`、`test-ohos-reminder-contract.mjs`。测试使用真实源码与 mock 平台 API，不等同于 ArkTS 编译、原生构建、真机代理提醒或华为推送投递验证；真机验收结果记录在 `CHANGELOG.md` 与测试文档。
- 已知限制：本地代理提醒依赖系统通知权限、AGC 权益与配额（可能为 0），系统通知关闭时会回滚对应自动订阅；提醒冻结/无回读字段时失败封闭，旧无日志提醒需用户手动确认；卫星源依赖最新本地 TLE/OEM、有效地球观测者与真实瞬时窗口，过期/模拟时间/无轨道数据时失败或转云端；云端推送依赖 Push Token 与 `skyinstrument.cn` 服务可用性，且离线构建不启用；应用未运行时不做本地后台刷新或轮询。

## 10. 附录：已核实未实施/已替代设计（2026-10-14 稿）

> 下表是对已删除的 `NOTIFICATION-CONTENT-EXTENSION-DESIGN.md` 与 `NOTIFICATION-EVENT-CATALOG-DESIGN.md` 的逐项核实结果，不构成未来实施承诺；现行契约以 §1–9 为准。

| 设计项 | 核实状态与当前实际 |
| --- | --- |
| 统一字段 `title/body/detailLines/progress/category/route` | **部分实现**：实际为 `title/content/expiredContent` + 路由参数；`detailLines`、`progress`、`category` 独立字段未实现，类别由 `kind` 与主题映射表达 |
| 多行通知 | **部分实现**：`AstronomyNotificationService.publish` 与 `publishAstronomyNotification` CLI 支持 `lines`/`additionalText`；自动订阅与代理提醒只用标题/正文 |
| 卫星过境提前提醒 | **部分实现**：支持峰值提前量（默认 10 分钟，0–60）、最高仰角提示、卫星名称标题与星图落地；没有开始/最高/落下时刻与起止方位 `detailLines` |
| 卫星过境过程提示（实况窗） | **未实现/不可用**：仅休眠代码骨架（见下），没有用户可达入口；不发送过程普通通知 |
| 卫星 TLE 可信度文案 | **不同**：loader 对 `dataStatus !== 'local'`（`stale`/`invalid_orbit`）直接失败，不追加“轨道数据截至日期”文案；云端可用时保持开关并提示云端续接；不在通知内输出 TLE 日期 |
| `iss`/`bright`/普通过境模板 | **未实现**：过境通知使用卫星名称/星链列车标题，不按 ISS、明亮过境分类，也不为订阅过境计算亮度分级 |
| 日月食、流星雨、月相、行星、节气 `detailLines` 与本地可见性 | **部分实现/不同**：时机引擎单句已覆盖日月食、流星雨（近似月距/暗空建议）、月相/超级满月/微满月、行星冲合大距、分至点半球语义；无初亏/食甚/复圆、辐射点、月出月落/照明比例或多行结构；日历事件模型已有日月食本地可见性/接触字段并用于日历详情，但自动订阅文案未消费、也未按本地不可见过滤或降级 |
| 可见性过滤规则 | **部分实现**：卫星过境有原生 `visibleOnly` + `minElevation=10°`、观察者键与真实时间校验；没有用户规则 `minimumAltitudeDeg` 或统一地平线/昼夜过滤；位置变化会触发对账与云端同步；真实时间与模拟时间隔离已实现 |
| 22 类事件目录与变体契约 | **未实现/不同**：当前按 §5.1 的 kind + `phaseIndex`/`subtype`/`direction` 表达；不存在 `AstronomyEventKind` 22 值、`AstronomyNotificationRule`、`variants`、`minimumAltitudeDeg` 契约；合相已有 `planetary-event` 子类型但无独立类型 ID；彗星最亮时刻与合相最近时刻等精确缺口未实现且未登记 `KNOWN-ISSUES.md`；订阅排序为每分类最多 6 条、非节气优先，不按设计稿的固定罕见度顺序 |
| 系统通知 slot / 分类静音 | **未实现**：未建八大类通知 slot 或应用主题与系统类别一一映射；仅小组件提醒路径使用 `SlotType.CONTENT_INFORMATION` |
| 同类型同目标 24 小时折叠、同晚多卫星汇总 | **未实现**：当前按事件路径/时间去重替换、每分类最多 6 条及 24 条总预算；不同事件不会合并为一条汇总 |
| 重要提醒豁免静默勾选 | **未实现**：静默对卫星过境/凌掩直接跳过，对全类别静默下的天文事件尝试提前到静默前安全窗口；手动预约单场提醒豁免静默，但没有按类型勾选的“重要提醒”开关 |
| 分类型点击路由 | **不同**：统一 WantAgent + URI 回退；卫星过境/凌掩走星图落地，天文事件按精确 ID/时刻进入天象日历；未实现“日月食→天文计算食页面、流星雨→流星雨面板、月相→月相面板” |
| 图片通知 | **未实现**：无 `NOTIFICATION_CONTENT_PICTURE` 调用 |
| 实况窗代码骨架 | **休眠/未获批**：存在 `LiveViewController.ets`（TIMER + 卫星 FlightLayout、暗适应/演示请求）、host 私有处理、面板 props 与静态源码测试；但 `NotificationSection`、`AstronomyCalendarPanel`、`SatellitePassAlertCard` 均未在模板中消费对应回调/属性，没有用户可达入口与功能测试；AGC 于 2026-10-09 以“天文观测不在开放场景内”退回，整改文档明确不得用 NAVIGATION/TIMER 变相申报；Debug Profile 中出现 `com.huawei.service.liveView.entry` 不等于获批或可用 |
| 远端通知门禁与内容推送 | **部分实现/边界不同**：`acceptsRemoteAstronomyMessage` 仅为纯函数并被测试调用，未接入运行期远端消息接收或本地提醒转换；当前云端订阅同步/点击与本地自动提醒分离，不把远端通知转成代理提醒 |
| 隐私与 Push 边界 | **已替代**：旧稿“不接入 Push、不上传位置”不再成立；当前云端订阅同步的字段、粗粒度网格与隐私门禁见 §7 与 `PRIVACY-POLICY.md`；本地通知文案通常不含经纬度，卫星凌掩保存站点无名称时存在坐标回退例外 |
| 代理提醒权益状态 | **已更新**：旧稿“权益待批”过时；代理提醒开放能力 2026-11-03 审核通过、2026-11-11 Profile 与发布/触发已验证，当前仍有设备配额与系统通知权限约束 |
| 过期清理与关闭分类 | **部分实现/不同**：关闭分类或关闭主题会取消拥有的提醒；过期/不再需要的 owned 提醒在下次显式对账、前台恢复或设置变更时处理，没有后台定时清理或“下次快照刷新静默取消”机制 |
