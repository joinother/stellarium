# 卫星系统（数据更新、轨道预览与通知落地）

> 现状基线：2026-12-30。原 `SATELLITE-REFRESH-SAFETY.md`、`SATELLITE-INGESTION-2026-11-12.md` 与 `SATELLITE-PANEL-ORBIT-UX.md` 已合并入本文并删除。关联：通知订阅见 [ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md](ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md)，日历与通知落地见 [ASTRONOMY-CALENDAR.md](ASTRONOMY-CALENDAR.md)，屏幕锚定见 [SCREEN-ANCHOR-2026-09-09.md](SCREEN-ANCHOR-2026-09-09.md)，凌掩/掩星见 [OCCULTATION-TRANSIT-BAND-SYSTEM.md](OCCULTATION-TRANSIT-BAND-SYSTEM.md)，命令字段见 [../CLI.md](../CLI.md)，联网边界见 [../NETWORK-INVENTORY.md](../NETWORK-INVENTORY.md)。历史设备验收与服务器变更追溯见 [../CHANGELOG.md](../CHANGELOG.md) 与 [../KNOWN-ISSUES.md](../KNOWN-ISSUES.md)。

## 1. 目录导入、在线更新与刷新安全

- 以 NORAD 编号识别卫星，比较 TLE 轨道历元：较旧或相同历元不覆盖现有记录；多来源的“允许新增”标志独立合并，不再决定轨道覆盖顺序。用户显式导入文件允许新增卫星，不受在线自动新增开关影响；`userDefined` 条目不被覆盖；来源中缺失或轨道无效的现有对象保留（即使曾开启自动移除），手动删除仍可用。刷新保留已有单星元数据，提交后只应用变化记录；无变化刷新可只推进检查时间而不重写目录。
- **事务：** 文件导入批次先在 `updateFromFiles` 暂存并验证，任一文件不可读、解析不完整或异常则整批拒绝；验证通过后以 `QSaveFile` 原子保存并在提交成功后变更运行目录。在线批次逐来源隔离坏源：每个来源必须完整下载、完整写入临时文件、成功打开并解析，解析器用 `QFile` 属性 `tleParseComplete` 报告整来源完整性，整来源成功后才把暂存记录合并进批次；正常来源继续合并，部分失败返回 `CompletePartial (5)`，全部失败返回 `DownloadError`。目录提交失败（打开/写入/序列化/原子提交）保留现有目录与运行态并返回失败，刷新调用方发出 `OtherError`；仅新增卫星的刷新也会持久化。`saveCatalog()` 保持 void 签名并通过 `updateStateChanged(OtherError)` 报告保存失败，其 GUI 编辑调用方在保存前已修改编辑状态，个别手动编辑不自动回滚。更新进行中拒绝另一次导入、刷新、来源修改或恢复默认来源，返回 `satellite_update_busy`。
- **解析器与限制：** 接受命名 3LE、未命名 2LE、BOM/CRLF 与带引号 CSV；校验编号匹配、Alpha-5、原始行校验和、基础轨道数值范围与不完整 TLE 对。未命名记录（含上一条状态重置后）为 `StatusUnknown`；兼容空格填充数字编号与内置行第 34 列 `0` 导数写法；CSV 支持带引号表头、含逗号名称和双引号转义（如 `"ISS, ""ZARYA"""`），畸形引号、字段数量/数值错误或其他 CSV 警告使整来源失败；CSV 历元按每条记录自身年份计算 1 月 1 日。输入文件/单源响应上限 32 MiB、单行上限 4096 字节、ZIP 解压总量不超过 32 MiB；网络请求传输超时 30 秒、总时限 60 秒。`html`/错误文本（含 `invalid query`）拒绝解析。
- **自动更新与镜像：** 离线包强制关闭联网更新；联网版首次空来源种子默认来源（`stations`/`visual`/`active`/`last-30-days`/`satnogs` 默认启用），默认开启镜像加速，设置中保留官方 CelesTrak URL 展示，请求时透明经 `skyinstrument.cn` 镜像并按清单校验 SHA-256/大小；未变来源按缓存哈希跳过重复下载，镜像状态区分 `fresh/stale/unavailable` 并汇总部分失败；用户自定义来源始终按原地址请求。v1 静态镜像未接入签名清单，校验只保护格式、轨道字段、事务与冲突，不认证来源真实性。
- 自动更新设置与 `last_update`、`updates_enabled`、`update_frequency_hours`、`next_automatic_update_attempt` 均落盘；联网版默认开启自动更新，OHOS 默认周期 2 小时（旧配置 72h/≤0 首次迁移为 2h 并开启），界面常用 2/6/12/24 小时，底层可设 1–8760 小时。核心每 13 秒只判断本地到期条件（当前时间同时满足上次成功周期与下次自动尝试期限）；每次发起在线更新即写入 30 分钟后的 `next_automatic_update_attempt` 并落盘，全部失败后至少间隔 30 分钟重试并继续遵守上次成功后的正常周期；手动刷新可立即发起。进程退出后不继续下载，重新打开恢复设置与到期判断；不冒充系统后台任务。
- 卫星面板可见时每 5 秒轻量回读 `getSatelliteSources` 本地状态；更新中每 1 秒回读（最多 90 次）直至完成，完成后重载目录并按需通知订阅/日历刷新；面板关闭且空闲后停止轮询。数据详情区分最近检查/导入结果、检查时间、镜像状态、轨道最近实际变更、内置目录版本/快照时间。

## 2. 显式历元预测与订阅衔接

- `getSatellitePasses` / `getSatelliteDetail` 保留 JSON object 信封并支持可选 `startJD`：只接受有限正数，非法值返回 `startJD must be a finite positive Julian Day`；不带 `startJD` 的旧 UI/CLI 请求保持既有相对模拟时间的预测与回包形状。
- 带 `startJD` 时调用 `Satellite::getPassPredictionsAtEpoch(core, startJD, hours, limit, minElevation, ...)`：使用局部 `gSatTEME`/TLE(SGP4) 与本地观测者、地球和太阳几何计算，不调用 `core->setJD`/`core->update`，不修改运行中卫星、共享 `gSatWrapper` 缓存或星图模拟时间。OEM 目录覆盖预测时刻时优先使用 `StationOemEphemeris::evaluateTeme()` 五次 Hermite 外推，窗口外回退 TLE。
- 显式历元响应含 `passes`/`allPasses`、`satelliteId`、`calculatedAt`（由 `startJD` 换算的 ISO 时间）、`orbitValid`、`propagationStatus`、`tleAgeDays` 与 `dataStatus`（`invalid_orbit`/`stale`/`local`）；`getStarlinkTrainPasses` 同样只读显式历元预测并在原生侧限制 `hours`/`limit`/`minElevation`。
- 卫星订阅 loader 始终发送真实起算 `startJD`，校验卫星身份、`orbitValid`、`dataStatus==='local'`、`calculatedAt` 与真实时间差 ≤120 秒及观察者未变化；保留 `reason:'explicit_epoch_prediction_unsupported'` 失败封闭分支（遇到即失败，绝不省略 `startJD` 回退到旧可变状态预测器）；该分支只是兼容保护，不代表原生缺少只读显式历元能力。订阅候选、静默、本地/云端续接见 [ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md](ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md)。

## 3. 面板、轨道显示与 OEM/TLE 缓存

- 轨道显示受全局 `orbitLinesFlag` 与单星保存偏好 `orbitDisplayed` 两层控制；打开总开关不代表所有卫星都绘制轨道。选中卫星使用临时预览 `orbitPreview`（不改写保存的单星偏好），仍受总开关、有效轨道、`displayed`、观测位置、时间速率与渲染条件限制；选择其他目标/取消选择后结束预览，不一次为全目录生成轨道。位置传播并行，轨道采样单独串行并遵守共享状态限制；采样失败清空该轨道，不连接异常位置，预览结束后恢复历元。
- `displayed=false` 的卫星当前不会因选中而临时显示（隐藏卫星临时显示未实施，无 `configuredDisplayed`/`temporarilyDisplayed` 字段）：选中后无标记/轨道，只保留选中框与“在卫星面板开启显示”的落地提示。`Satellite::getOrbitLineStatus()` 提供 `id/enabled/configured/selectedPreview/requested/orbitValid/displayed/pointCount/drawCount/lastDrawJD/expandProgress/stepSeconds`；`getSatellites.selectedOrbit` 与 `getSelectedObjectInfo.displayed` 同源；绘制计数只代表提交渲染路径，不保证位于视野内或未被地景遮挡。
- 卫星面板分为 `main`/`settings`/`sources`/`imports`/`display`/`countdown`/`diagnostics` 分节（`setSatellitePanelSection` 校验名称）。分组区固定在可变结果列表之前，分组行 44vp、稳定分组键、独立 Scroller；选中态只以 `UIContext.animateTo` 的 180ms EaseOut 改变颜色与透明度，不销毁页面或重置滚动。筛选调度立即推进请求序号使旧响应失效；忽略同值 Toggle 回调；`SatelliteStore.satFlagsHydrated` 仅在 `getSatellites` 成功且 `flagMutationId` 未变时置真，未 hydration 前不做同值短路。当前分组/结果规模沿用 `ForEach`，不把 `LazyForEach` 放入普通 Scroll 后宣称虚拟化。
- **单一传播源：** 卫星图标（`Satellite::update`）与选中预览轨道线（`computeOrbitPoints`）均经 `gSatWrapper::setEpoch/getAltAz`，OEM 优先（`StationOemEphemeris::evaluateTeme`）、窗口外回退 TLE/SGP4，不存在“图标 OEM、轨道线固定 TLE”的分叉。预览时刻（含凌掩事件精确时刻）在 OEM 覆盖内时整段可见弧只用 OEM，超出 OEM 有效窗口在边界截断；预览时刻不在 OEM 覆盖内时整段回退 TLE；实线（过去）/虚线（未来）分界以卫星实时位置投影锚定。
- **缓存失效：** 观测者 ECI 缓存键加入站点签名（lat/lon/alt）；轨道点缓存键加入站点签名与 OEM 目录代次/轨道身份；观测点变化或 OEM 目录更新时清空全部卫星轨道缓存并重置 Sun ECI 缓存。轨道/详情来源徽标区分 `oem`/`tle`/`hybrid`；`hybrid` 只表示事件/采样跨 OEM 边界；实时星历优先，OEM 快照不一致时提示事件需重算。

## 4. 通知落地与冷启动

- **开关写入：** UI `satOrbitLines` 初始值只是占位；`CalendarLandingController` 不再以 store 值门控，卫星落地无条件发送幂等 `setSatelliteHints()` + `enableSatelliteOrbitLines()`。宿主日历选中、过境浮窗追踪、日食/卫星轨迹预览、过境详情跳转等自动显示路径均无条件发 `orbitLines=1`；`setSatellitesFlag orbitLines` 同步 ArkUI，不清洗保存的单星偏好。
- **显示与提示：** 落地目标 `displayed=false` 时提示在卫星面板开启显示；`searchObject` 返回 `found=false` 时提示未找到或目录尚未就绪，不静默失败；当前不把隐藏卫星改为可显示。
- **选中与锚定：** 卫星与恒星/行星等目标一致，选中时默认固定当前屏幕位置（`viewLock=true` 并捕获锚点）；`moveToSelected` 仅负责居中并调整卫星 FOV，动画结束后在居中位置重新锚定。没有独立的卫星居中锁定状态或专用分支。详见 [SCREEN-ANCHOR-2026-09-09.md](SCREEN-ANCHOR-2026-09-09.md)。
- **冷启动：** 延迟会话恢复与通知落地竞态由 `StelScriptMgr.cpp` 的 `__OHOS__` 守卫处理；落地后恢复 `orbitLines=true` 与选中轨道预览。

## 5. CLI、测试与边界

- 语义 CLI：`openUiPanel satellites`、`setSatellitePanelGroup <group-id>`（空字符串取消）、`setSatellitePanelScroll <非负vp>`、`setSatellitePanelSection <main|settings|sources|imports|display|countdown|diagnostics>`、`getSatellitePanelState`、`setSatellitesFlag orbitLines:1/0`、`getSatellites`（含 `elapsedMs`、`selectedOrbit`）、`previewSatellitePassCard`（应用内过境样卡：1 小时内有真实事件用真实数据，否则 4 分 35 秒后的天宫样例）、`getSatellitePasses`/`getSatelliteDetail`/`getStarlinkTrainPasses`（显式 `startJD`）。设置类命令 accepted 后需查询状态或回读确认。
- 当前测试：`scripts/test-ohos-satellite-refresh-safety.mjs`（刷新事务、解析拒绝、对象保留、显式历元路由；Host 缺 Qt6 时原生解析类测试跳过）、`scripts/test-satellite-ingestion.py`（主机 Qt 编译执行实际 C++ 解析器/合并/调度条件）、`scripts/test-ohos-satellite-panel.mjs`、`test-ohos-satellite-store.mjs`、`test-ohos-satellite-orbit-and-streaks.mjs`、`test-ohos-station-oem.mjs`、`test-ohos-calendar-landing.mjs`、`test-ohos-notification-integration.mjs`、`test-ohos-screen-anchor.mjs`。Node/mock 与主机 Qt 测试不等同于 ArkTS 编译或真机验收；历史设备记录不再写入本文，按日期追溯见 `CHANGELOG.md`、`KNOWN-ISSUES.md` 与 `NETWORK-INVENTORY.md`。
