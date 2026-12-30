# 上游 Stellarium 26.4 合并：构建结果与真机测试记录

## 1. 合并信息

- 合并分支：`merge/upstream-26.4`
- 合并提交：`93f6c0ce8b`（基于 `ohos-dev` `6a20b7b5c3`）
- 上游版本：Stellarium **26.4**，tag `v26.4`（commit `3035e7d558`，2026-12-28）
- 合并基线（merge-base）：`3f23cf3a1a`（Releasing version 26.3，2026-09-28）
- 冲突：93 个（64 个 `po` [58 content + 6 modify/delete]、29 个非 po）

关键冲突处理：

| 范围 | 处理 |
|---|---|
| `po/stellarium-skycultures-descriptions/*` | 保留本地审校/msgid（ours）；`arn/ay/mi/qu/rap/shi.po` 接受上游删除 |
| `po/stellarium/{zh_CN,zh_HK,zh_TW}.po`、`po/stellarium-scripts/zh_CN.po` | 保留 ours 内容（含 Object Visibility 移除）；脚本 po 采用上游 `POT-Creation-Date` |
| `plugins/{Exoplanets,MeteorShowers,Pulsars}/resources/*.json` | 保留 OHOS 2026-11-03 刷新版本（manifest 一致）；上游 12 月系外行星更新留待数据批次 |
| `cmake/default_cfg.ini.cmake` | `flag_search_online=false`（OHOS）+ 上游新 SIMBAD 域名 `simbad.cds.unistra.fr` |
| `.github/workflows/ci.yml` | 取上游 |
| `data/shaders/planet.frag` | 保留 OHOS 物理线性月食着色器 |
| `src/StelMainView.cpp/.hpp` | 组合：OHOS include/触摸注册/`captureOhosSkyHero` + 上游 EXIF 截图函数与 `QFile` getter |
| `src/core/StelPainter.cpp` | 组合：上游 `makeSRGBUtilsShader()`/`colorToShader()`/斜接宽线（改为 `vertexOffset` 索引）+ OHOS `highp`、`circularClip` |
| `src/core/StelTexture.cpp` | 组合：上游上传调度/`budgetExceeded` + OHOS `prioritizeUpload` 跳过预算与调度延迟 |
| `src/core/StelHips.cpp` | 组合：`StelTexture::Params` 链式 API/去重修复 + OHOS allsky/小瓦片缓存/remoteReady 纹理补建 |
| `src/core/StelSkyImageTile.cpp` | 组合：上游 `toDraw` 视口裁剪 + OHOS 暗尘两遍混合/探针；保留 `prj` 实际视口裁剪 |
| `src/core/StelLocationMgr.cpp` | 组合：上游 `doGetLocationFromIP()`/`locationFromIpOldMethod()` + OHOS 离线 guard；`ENABLE_GPS` 未定义时回退旧方法（OHOS 无 Qt Positioning） |
| `src/core/modules/Landscape.cpp` | 组合：OHOS 折纸启动/`visibility` + 上游 `highp`/`colorToShader()` |
| `src/core/modules/{AtmosphereLightweight,AtmospherePreetham,MilkyWay,Nebula,NebulaMgr}.cpp` | 组合：OHOS 自定义着色器/轮廓平滑/drawIndex + 上游 sRGB 工具与 `maxDrawLevel` 网格裁剪 |
| `src/core/modules/{Asterism,ConstellationMgr,HipsMgr}.*` | 组合：OHOS 访问器/导览 overlay/导览纹理 + 上游公开 API、`Params`、`alasky.cds.unistra.fr` |
| `src/core/modules/HipsMgr.cpp`、`src/StelMainView.cpp` | 适配上游新 API：`StelTexture::Params`、`StelCore::luminanceToBortleScaleIndex(getLightPollutionLuminance())` |
| `plugins/Satellites/src/Satellites.cpp` | 保留 OHOS 实现；移植上游修复：`formatTleEpoch` 跨年、2 小时最小间隔、`FORMAT=TLE`→`CSV` 迁移、`User-Agent`、Celestrak 禁 HTTP/2、HTTP 错误提示（OHOS 仅日志）、下载失败标记、`tleUpdateComplete` 5 参信号、`parse*` 返回 bool、`removeWithoutModelReset` 返回 int、Alpha-5 `O/I` 过滤 |
| `plugins/RemoteControl/src/APIController.cpp` | OHOS 自定义 `/api/info` 改为 `PACKAGE_VERSION`（`StelVersion.hpp`） |
| `src/{main.cpp,scripting/StelMainScriptAPI.cpp}`、`plugins/{Calendars,RemoteControl,RemoteControlDialog,SolarSystemEditor}` | 组合 OHOS 分支/参数与上游新式 connect、`mustShowContinueMessage`、紧凑解析 |

其它随合并调整：

- `scripts/test-satellite-manifest.py`：同步新信号/字段/`parseDataFile` 返回 bool/`handleErrorReply` 桩。
- `scripts/test-texture-frame-budget.mjs`：断言适配上游 `beginFrame` 与新版上传预算条件。
- `scripts/test-ohos-satellite-refresh-safety.mjs`：解析函数签名更新为 `bool Satellites::parse*`。
- `docs/harmonyos/NETWORK-INVENTORY.md`：登记 HiPS 新增 `alasky.cds.unistra.fr`、SIMBAD 默认地址更新、卫星 UA/HTTP2 调整。

## 2. 构建与静态验证结果

- 引擎交叉编译（`powershell -File scripts/build-ohos-hap-windows.ps1 -NetworkMode online`）：**通过**；修复后 `libstellarium.so` 49,979,384 bytes（约 47.7 MB）。
- HAP 打包：**BUILD SUCCESSFUL**；signed HAP **828.0 MB**。
- 已知既有环境警告（非本次合并引入）：`build/qt-platform-patch/manifest.json` 缺失、`libjpeg.so` 缺失。
- Node 全量 OHOS 测试：`node --test scripts/test-ohos-*.mjs` **1087 项：1083 通过 / 0 失败 / 4 跳过**（含真机修复新增的 3 项断言）。
- 检查脚本：
  - `node scripts/check-ohos-ui-contract.mjs`：通过（40 面板、223 静态 id、85 动态前缀、309 锚点、494 文件）。
  - `node scripts/check-ohos-i18n.mjs`：通过。
  - `node scripts/check-ohos-command-catalog.mjs`：通过（542 命令）。
  - `node scripts/check-ohos-network-sources.mjs`：通过（27 项）。
  - `node scripts/update-ohos-astronomy-data.mjs --check --offline`：通过（3134 条 TLE 全部有效；清单 57 天，仅提示建议构建机更新）。
- 相关非 OHOS 前缀测试：
  - `scripts/test-landscape-seam.mjs`、`scripts/test-texture-frame-budget.mjs`、`scripts/test-ohos-satellite-refresh-safety.mjs` 通过（19 通过 / 1 跳过）。
  - `scripts/test-nebula-rendering.mjs` 在合并前 `HEAD` 基线上即以相同语法错误失败，属既有问题，本次未改动该测试。

## 3. 真机测试记录（2026-12-30）

环境：HarmonyOS 手机，设备 `192.168.1.3:36717`（画布 366×809 vp，dpr 3.5）；安装签名的 828.0 MB HAP，版本 `26.4.364-105ebd0 [merge/upstream-26.4]`，Qt 6.12.0。

### A. 启动与引擎

- [x] 安装签名的 828 MB HAP 到 arm64 真机（`install bundle successfully.` / `start ability successfully.`，进程存活）
- [x] 启动后星图正常渲染，非黑屏；`[ui-only]` 日志计数 0（截图确认恒星/星云/卫星/地景与底部 Dock 正常）
- [x] Qt 命令桥加载，`getState`/`getAppState`/`getAppVersion`/`getAboutInfo`/`getAppFilingInfo` 返回数据
- [x] 时间面板打开/关闭正常；地景 16 套已加载；`replayStartupAnimation` 启动动画播放完成无崩溃
- [x] 版本/关于页显示 26.4（`26.4.364-105ebd0`；后续上游版本显示改为引擎 `STELLARIUM_PUBLIC_VERSION`，见 §5.1）

### B. 26.4 新功能与重点回归

- [x] 搜索：`searchObject` 验证 `HIP 91262`、`alpha Lyr`、`alpha Cen`、`beta Ori`、`alf01 CVn`、`alpha1 CVn`、`WDS J00003+0800`、`50 Per`、`M 31`、`SolarSystem` 等命中正确；`listMatchingObjects` 修复后 `alpha Cen` → 南门二/Rigil Kentaurus、Toliman、Proxima Centauri（4 条，均非 fuzzy），`beta Ori` → 参宿七，`alf01 CVn`/`alpha1 CVn` → α1 CVn，`alpha Lyr` → 织女一；`M31`、`仙女座星系` 结果稳定。CLI 往返含 hdc 开销约 1.1–1.2 s，未见异常慢搜索。注：仓库旧版 `scripts/verify-ohos-search.mjs` 未同步当前“本地化名称为 items、英文名/编号在 keys/ids”的契约，58 例中 49 例通过，其余 9 例为旧断言/旧别名目标（`M31`/`Ｍ３１` 检查 items 文本、`Androméda galaxie` 期望 fuzzy、gu/ml/mr 期望星名作 key、ne 别名指向 `Kepler's Supernova` 而实际星名为 `Kepler's supernova remnant`、zh_CN/zh_HK 本地名称 crossLanguage 标记）；`alpha Cen` 修复后已通过。
- [x] 渲染：高画质/日间/夜间模式截图颜色正常，无异常色偏；卫星轨道虚线平滑（宽线斜接无尖刺）；无 GLSL 编译/链接错误日志。sRGB 色准为主观目视确认，未做仪器比色。
- [x] 纹理加载：`getDeepSkyImageStatus` 返回 `referenced=636 onDisk=642 missing=0`，`activeReady=59`、`activeErrors=0`；Qt 日志 `[dso-textures] viewport candidates= 74 pending= 0`；HiPS Allsky 实测加载成功（SDSS9 color 663,374 bytes）；帧率约 20–29 fps（`windowFps` 20.8，`renderTimeMs` 约 29 ms）；`getMemoryUsage.mallocSize` 为 0（该口径在 OHOS 不可用，未取得内存数值）。
- [x] 月食着色、行星环、木星/冥王星：2029-01-01 月全食时刻（`setJD 2462137.20283391`，本地高度 85°）实测月面呈深红褐色并保留月海细节，验证 OHOS 物理线性月食着色器；土星（环近侧视，FOV 0.3°）、木星、冥王星、月面均可选中并正常渲染；测试后已恢复原 JD/FOV。
- [x] 星群（Asterism）详情显示 narration：搜索 `Summer Triangle` 选中「夏季大三角」，`getSelectedObjectInfo details` 返回 `constellationCultureDescription` 228 字符/1 个 block；展开「资料」页后 UI 读屏显示「天空文化介绍 / 现代 / The Summer Triangle appears first mentioned in 1913… / Stellarium 天空文化 description.md」。中文界面正文暂为英文回退（上游 `zh_CN` 描述 po 尚无星群段落译文，留待翻译审校批次）。
- [x] 卫星：在线刷新 `refreshSatelliteCatalog` 返回 `ok:true, offline:false, sourceCount:43`，数秒后完成（`updateState:2`, `lastCheckResult:2`, `mirrorStatus:"fresh"`, `lastCheckedAt:2026-12-30T11:53:06Z`, `secondsToUpdate:43199`）；源 URL 已为 `FORMAT=CSV`；目录条目 17841→17868，`getSatellitePanelState` 显示 `matchedCount:17851`。`getSatelliteDetail 25544` 返回 ISS OEM 高精度过境；`getSatelliteTransits` 扫描 25544/48274 返回 1 次事件（44 ms，CMSE/BACC OEM，窗口 2026-12-29～2027-01-05）。CSV 刷新路径已在真机走通；TLE 手动文件导入未在真机注入样例，由 `test-ohos-satellite-refresh-safety.mjs` 与 `test-satellite-manifest.py` 覆盖。
- [x] SolarSystemEditor：`getPluginList` 显示已随包加载；`getMinorBodies` 返回 `all:1383`（asteroid 344 / comet 1018 / dwarf 4 / tno 17）；`getPlanetaryNomenclature` 返回 9081 条月球地貌等数据。MPC 导入窗口为桌面 Qt 对话框，OHOS 无对应界面入口，本次未执行。
- [x] AstroCalc 计算：`getPlanetPositions`、`getMoonPhases`（下弦等）、`getRTS`、`getEquationOfTime`（-2.47 min）、`getPhenomena`、`getEclipses`（含 8 次月食）、`getPlanetaryTransits`（2032-11-13 水星凌日）、`getSatelliteTransits` 返回正常，未见舍入/步长异常。
- [x] 定位：`getObserverInfo` 返回已保存的北滘镇（22.912157, 113.205421），启动/运行日志无 IP/GPS 定位请求；OHOS 离线 guard 与无 `ENABLE_GPS` 回退路径生效。
- [x] 脚本：`saveScript` 创建临时 `smoke_wait_test.ssc`（`core.waitForKeypress("Smoke wait test")`）→ `playScript` → `getScriptStatus` 返回 `running:true, waiting:true, waitMessage:"Smoke wait test"`；UI 读屏显示「需要你的操作 / smoke_wait_test.ssc / Smoke wait test / 继续播放 / 停止」；`continueScript` 后 `running:false`；测试脚本已删除。（`importScript` 从 `/data/local/tmp` 读取按文档被沙箱拒绝，改用 `saveScript` 注入。）
- [x] HiPS 在线巡天：`loadHipsCatalog {"source":"china-vo","force":true}` 完成后 `loaded:true, totalCount:20`（首项 `SDSS9 color`，`hips.china-vo.org`）；`setHipsSurvey enabled:true` 后 `hipsEnabled:true, hipsVisibleCount:1` 并获取 Allsky；关闭后 `hipsEnabled:false, hipsVisibleCount:0`。

### C. OHOS 既有功能回归

- [x] 隐私门控、首次启动、离线资源、语言切换、设置持久化：启动直达星图（隐私已同意）；语言切 en/zh_CN 后 Dock/文案即时更新；`en` 经强制停止后重启保持（`getAppState.language=en`），测试后已恢复 `zh_CN`。
- [x] 夜间模式：`setNightMode 1` → `nightMode:true, revision:2`，截图整体红黑；`setNightMode 0` → `false, revision:3`。
- [x] Dock 命中、面板打开/关闭/返回、compact/expanded 布局：Dock 五项读屏正常；`openUiPanel time/satellites` 与 `getUiPanelState`/`getSatellitePanelState` 可见、`closeUiPanel` 关闭；自动 compact；`setUiLayoutMode expanded` 回读 `expanded:true`，恢复 `auto` 后回 `compact`。
- [x] 搜索（中文/英文/多语言别名）、选中天体、详情卡：M31、仙女座星系、多语言 Andromeda 别名等命中；详情卡头部、展开页签（观测/坐标/资料/操作）、资料页滚动、天空文化区、关闭/重新选中均正常。
- [x] 观测计划/日历/通知落地/冷启动选中保持：`getObservationPlans` 返回既有计划、`getCalendarState` 返回 12 月事件、`getTonightEvents` 正常；`getNotificationStatus enabled:true`、`getAstronomyReminderStatus reminderCount:2`、订阅状态正常。通知点击落地的冷启动矩阵沿用 2026-12-29 真机记录，本次合并未改该链路；本次另验证正常强制停止重启无崩溃、设置持久化。
- [x] 触摸/拖动/缩放手势、陀螺仪/指南针：测试期间真实触摸选星/双指缩放日志（`selectAt input "touch"`、`beginSkyGesture`、`endPinch`，FOV 随缩放变化）正常；陀螺仪/指南针需实体运动，未做专项验证。
- [x] 卫星面板（分类、SATCAT、OEM 等）与离线数据：`openUiPanel satellites` 正常，`count:17868`、`matchedCount:17851`、分组/分区字段完整，更新状态“轨道更新完成。”。
- [x] 帧率、内存、长时间运行稳定性：多轮重装/重启/脚本/月食跳转/在线目录刷新期间无崩溃、无 appfreeze；帧率 20–29 fps；内存口径 `mallocSize=0` 不可用。Qt 日志在进度条/浮窗出现时有既有 `QWidget::paintEngine: Should no longer be called`/`QPainter` 警告（`QProgressBarClassWindow` 平台浮窗，不影响功能，非本次合并引入）。
- [x] 无新增网络请求或权限：`harmonyos/module.json5` 相对合并前无差异；联网行为均为用户主动触发（卫星刷新、HiPS 目录/巡天），与 `NETWORK-INVENTORY.md` 一致。

### D. 既有遗留/后续

- [x] 上游 12-26 系外行星目录（较 OHOS 2026-11-03 多约 191 颗恒星）已作为独立数据批次完成，见 §5.2（因本机缺少 `mirror-cache`，未用全量 local 重写以免改写其他目录；改为 canonical 规范化 + 仅更新 exoplanets manifest 条目，并补 OHOS 升级刷新逻辑）。
- [ ] 上游 26.4 之后 master 的 23 个提交（Android 存储权限、纹理内存估算、`StarMgr::getMaxSearchLevel` 重命名等）另行小同步。
- [x] 上游新翻译（po）已按天区文化审校流程导入；`zh_CN` 星群描述段落（Great Diamond/Summer Triangle 等）及 Potawatomi 简介已审校补译，见 §5.3。
- [ ] 真机验证通过后再将 `merge/upstream-26.4` 合并回 `ohos-dev`。

## 4. 真机发现的集成问题与修复

1. **星群 narration 未显示**：`src/StelMainView.cpp` 的 `constellationCultureDescriptionJson` 原仅处理 `Constellation`；扩展为同时处理 `Asterism::ASTERISM_TYPE`（调用 `Asterism::getNarration` 并复用天空文化 description 分段）。`ObjectDetailStore.ets` 新增 `selectedObjectIsAsterism()`/`selectedObjectShowsCultureSection()`，`MainWindowNativeNode.ets` 三处详情卡 `cultureVisible` 改用它（星座始终显示，星群仅在存在叙述时显示）。
2. **旧安装升级后沙箱内 `description.md` 仍是 26.3 版**：`StellariumResourceBootstrap.ets` 的 `SKYCULTURE_EDITORIAL_MARKER` 原为 `20260908_v4` 已存在，升级安装不会刷新文化描述；按 `SKY-CULTURE-EDITORIAL-GUIDELINES.md` 提升为 `data/ohos/.skyculture_editorial_20261230_v5`，首次启动重抽 `description.md`、描述 `.qm` 与 editorial context。
3. **搜索建议缺少 Bayer/希腊字母替代写法**：`src/StelMainView.cpp` `listMatchingObjects` 参照上游 26.4 `SearchDialog::onSearchTextChanged`，增加 `substituteGreekReverse`、`unpadDesignationIndex` 及去零填充后的双向变体；新增 `addVariantCandidate` 按命中变体评级（rank 3–5，非 fuzzy），并用 `designationMatchesQuery` 接受省略编号的 Bayer 匹配（如 `α Cen`→`α1 Cen`）。
4. **语义命令 `setObjectDetailTab` 在观测极简卡上不可见**：`MainWindowNativeNode.ets` 处理该命令时先 `setObserveExpanded(true)` 再切页签，使 0/1/2/3 页签与资料页文化区可被 CLI/读屏验证。
5. **Dock 文案过长**：`I18n.ets` 将 `dock_quick` 压缩为 43 语言的单词（en `Quick`、ja `クイック`、ko `빠른`、fr `Rapide` 等），新增 `dock_more`（en `More`、ja `その他`、ko `더보기`、fr `Plus` 等 43 语言单词），`dock_search`/`dock_time` 的 vi 分别压为 `Tìm`/`Giờ`；`MainWindowNativeNode.ets` Dock「更多」标签改用 `dock_more`，面板标题继续使用 `c_more_functions`；英文真机截图确认 `Search / Time / Quick / Layers / More` 单行显示。
6. **测试**：新增 `scripts/test-ohos-search-designation-and-asterism.mjs`、`scripts/test-ohos-dock-label-brevity.mjs`，并在 `scripts/test-ohos-skyculture-refresh.mjs` 增加升级标记断言。

修复后重新构建并安装（HAP 828.0 MB，`BUILD SUCCESSFUL`），复测上述星群、搜索、Dock、详情页签与月食均通过；全量 Node 测试 1087 项 1083 通过 / 0 失败 / 4 跳过。

## 5. 后续事项完成记录（2026-12-30 晚）

### 5.1 关于页上游版本

- `src/StelMainView.cpp` `getAboutInfo` 新增 `upstreamVersion = STELLARIUM_PUBLIC_VERSION`（`#include "core/StelVersion.hpp"`）；`UPSTREAM_STELLARIUM_VERSION` 兜底由 `26.3` 更新为 `26.4`，`AboutResponse`/`ToolsStore`/`AboutSection` 改为优先使用引擎回包，缺失时回退常量。
- 真机 `getAboutInfo` 返回 `upstreamVersion: "26.4"`、`version: "26.4.364-<rev> [merge/upstream-26.4]"`、`qtVersion: "6.12.0"`。
- **patch 口径：** `CMakeLists.txt:27` 默认 `STELLARIUM_RELEASE_BUILD=1` → `STELLARIUM_PATCH=0`，版本 `26.4.0` 且无 git 后缀；非正式构建（`STELLARIUM_RELEASE_BUILD=0`）时 `STELLARIUM_PATCH` 取构建当日在年内的 day-of-year（`STRING(TIMESTAMP CDNUMBER "%j")`），2026-12-30 为第 364 天，故当前开发缓存构造成 `26.4.364-<短哈希> [分支]`。当前 `build/CMakeCache.txt` 残留 `STELLARIUM_RELEASE_BUILD:BOOL=0`；是否需要把 OHOS 构建固定为发行版 `26.4.0` 待定，未改 CMake/构建脚本。

### 5.2 系外行星目录 2026-12-26 数据批次

- `plugins/Exoplanets/resources/exoplanets.json` 更新为上游 `v26.4` 数据并规范为仓库 2-space 格式：5867 颗母恒星（原 5682，+185，-6），3,516,044 字节，SHA-256 `7df9f801aaf779e289ae012bcbfbc48e72ffa5b71da81758082606618d474f73`。
- `data/ohos/catalog-manifest.json` 仅更新 `catalog.exoplanets` 条目（`fetchedAt`/`bytes`/`entries`/`sha256`/`verified`），保留 `sourceMode: upstream` 与其他 5 个目录条目；未按 `update-ohos-astronomy-data.mjs --source-mode local` 全量重写（本机无 `mirror-cache`，全量重写会改写无关目录）。
- `plugins/Exoplanets/src/Exoplanets.cpp`：离线沙箱会保留旧版默认 `exoplanets.json`，新增 OHOS 分支（`__OHOS__`/`OHOS_PLATFORM`）在启动时比较编译进二进制的 `:/Exoplanets/exoplanets.json` 与沙箱副本，内容不同则备份/移除旧文件并调用 `restoreDefaultJsonFile()` 刷新；`restoreDefaultJsonFile()` 备份失败时回退删除目标后重拷。
- 验证：`update-ohos-astronomy-data --check --offline`、`check-ohos-star-catalog`、`check-ohos-network-sources`、新增 `test-ohos-exoplanets-refresh.mjs` 通过；真机日志 `[Exoplanets] Version of the format of the catalog: 1`、`loading catalog file: …/Exoplanets/exoplanets.json` 正常，沙箱 `exoplanets.json` 已由 3,554,437 字节（2026-11-24）刷新为 3,516,044 字节，插件正常载入。

### 5.3 天空文化翻译审校导入（星群 + Potawatomi）

- 新增 `docs/harmonyos/json/culture-review-batches/modern-asterisms.json`：登记上游 26.4 整段 `## Asterisms`（82 个星群）优先 10 语言译文。`zh_CN` 采用上游官方译文并按 `po/stellarium-skycultures/zh_CN.po` 官方星群名统一标题（大钻石、夏季大三角、冬季六边形（冬季大椭圆）、大斗杓 (犁) 等），修正“北银极”“天文仪器”等措辞；`pt_BR` 采用上游官方译文并统一标题；`zh_TW`/`es`/`fr`/`de`/`ru`/`ja`/`ko` 为编辑草案，待母语审校；其余语言（含 `ar`、`zh_HK`）保持显式英文回退。
- 新增 `potawatomi-intro.json`：补齐 Potawatomi 简介优先 10 语言（`zh_TW`/`de`/`fr`/`ja`/`ko` 原缺译），`audit-skyculture-coverage.py --require-priority-intros` 的 `priorityIntroductionFailures` 由 5 项降为 0。
- 修复审校记录与 26.4 源文/上游译文的漂移：更新 Aztec（标点修订）与 Egyptian (Dendera)（上游 “two zodiacs” 段落 + 1790-1832 / 卢浮宫目录断代）审校记录及各语言译文；恢复被上游 26.4 译文覆盖的优先语言审校译文；清理重复 PO 条目与旧源译文回退；为尚无母语审校译文的规则增加 `preservedTranslationHashes`（仅当现存整条目译文哈希匹配时允许保留，改动即需重审）。`po/stellarium-skycultures-descriptions/` 78 个 PO 已由 `review-skyculture-passages.py` 规范化（新增每批 section key；`modern-asterisms` 与 `potawatomi-intro` 写入优先 10 语言译文）。
- `src/core/StelSkyCultureMgr.cpp`：修复 `## Asterisms` 分支只在整段译文为空时才拆分的问题。上游 26.4 POT 只生成一个整段条目、没有逐星群条目：原逻辑（1）无整段译文时逐段 `qtranslate` 必然回退英文 narration；（2）导入整段译文后 `textTr` 非空反而跳过整个分支，`<h4>` 与 `setNarration` 都不会执行。现改为 `sectionName == "Asterisms"` 时始终拆分；优先逐星群条目译文，否则把整段官方译文按相同 `#####` 标题解析并按索引对齐（数量不一致则放弃），将本地化正文同时用于资料 HTML 与 `setNarration(bodyTr)`。
- 资源升级：`StellariumResourceBootstrap.ets` 的 `SKYCULTURE_EDITORIAL_MARKER` 再提升为 `.skyculture_editorial_20261230_v6`，使已安装 v5 的设备在升级后重抽新描述 `.qm` 与 `description.md`；`test-ohos-skyculture-refresh.mjs` 同步断言。
- 编译与检查：Qt 6.12.0 `lrelease` 重编 16 个变更的描述 `.qm`（其余 27 个内容未变）；`review-skyculture-passages.py --check`（18 rules / 65 sections / 79 catalogs / changedFiles 0）、`test-skyculture-section-translations.py`（13 tests OK）、`audit-skyculture-coverage.py --require-priority-intros`、`check-skyculture-compiled-intros.py --lconvert … --output …`（64 cultures × 10 languages / 640 matched）通过；新增 `test-ohos-skyculture-asterisms.mjs`。
- 真机（`192.168.1.3:36717`，zh_CN）：`searchObject Summer Triangle` → `getSelectedObjectInfo` 的 `name` 为「夏季大三角」，`constellationCultureDescription` 为中文「夏季大三角最早由 Alice Mary Matlock Griffith 于1913年提及。…」；`getSkyCultureDetails`（modern）描述包含「大钻石」「夏季大三角」「冬季六边形（冬季大椭圆）」「北银极」「天文仪器」及 4 个 Asterisms 标题 block（如 level 4「大钻石」）。
