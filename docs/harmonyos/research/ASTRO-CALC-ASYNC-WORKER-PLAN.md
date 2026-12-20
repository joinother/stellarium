# 天文计算减重与异步化：工作线程、两阶段本地食况与轻量星历

- **状态：** 已评审，待修订批准（2026-12-20）。本文只做规划，尚未包含源码、测试或资源改动。
- **日期：** 2026-12-20
- **版本：** v2（评审修订）
- **修订记录：**
  - v2（2026-12-20）：根据 `ASTRO-CALC-ASYNC-WORKER-PLAN-REVIEW-2026-12-20.md` 重新梳理：把切片重排为 G0–G5（纯计算层先于产品算法变更，星表索引与工作线程分轨）；定案单长期 worker + 单活动 job 槽 + `shared_ptr<JobState>` + generation token 的线程/生命周期模型；新增唯一实现归属表、输入快照、命令/分支范围表、字段 × 类型 × 阶段矩阵；补充端到端序列化/NAPI/ArkTS 预算、运行时星表索引细节、数值容差与 fixture、线程安全验证、G3 拆分与 feature flag、以及完整资源同步的最终构建验证。
  - v1（2026-12-20）：初版，识别根因、线程安全障碍、重复星表 bin 与两阶段方向。
- **范围：** `src/StelMainView.cpp` 中日月食/行星凌日/掩星相关命令与计算、`src/core/SolarEclipseComputer.{hpp,cpp}`、`src/core/occultation/OccultationEngine.{hpp,cpp}`、`src/core/modules/Planet.cpp`、`src/core/planetsephems/precession.c`、桌面参考 `src/gui/AstroCalcDialog.{hpp,cpp}`、`data/ohos/occultation/`、`scripts/build-occultation-star-index.py`、`harmonyos/ets-source/qability/StellariumResourceBootstrap.ets`、相关 ArkTS 控制器、测试与文档。
- **依据：** 设备与 CLI 实测耗时、`docs/harmonyos/specs/OCCULTATION-TRANSIT-BAND-SYSTEM.md`、桌面 `src/gui/AstroCalcDialog.cpp` 源码、当前源码的线程模型与资源打包路径、`ASTRO-CALC-ASYNC-WORKER-PLAN-REVIEW-2026-12-20.md`。
- **相关规划：** `research/ASTROCALC-PANEL-REFACTOR-PLAN.md`（面板信息架构与早期分片背景）、`research/ARKTS-PAGES-REFACTOR-PLAN.md` §17（ArkTS 模块边界）。

## 1. Context

桌面端日月食/行星凌日列表可在秒级完成，鸿蒙端 20 年行星凌日 UI 约 15 s / CLI 约 9.2 s，36 个月日月食分片前曾触发 AppFreeze。诊断结论：

1. **月度 `refinePhase` 是主要额外算法开销**：`src/StelMainView.cpp` 的 `getEclipses` 每个朔望月做 12 次三元迭代 × 每次 2 次 `phaseDistance` + 1 次收尾 = 25 次 `core->setJD(jd); core->update(0)`。它只用于得到新月/满月较准初值（12 次迭代区间宽度约 33 分钟）；日食的真正精确时刻仍由 `getJDofMinimumDistance()` 牛顿迭代得到，桌面不用 `refinePhase`；月食分支却直接把该 `fullMoonJD` 当事件时刻，和桌面的最大食时刻牛顿算法口径不同。
2. **本地食况只在真实日食事件内计算，但计算很重**：`magnitude > 0` 的真实日食调用 `refineLocalContact()`、`visibleSolarEclipseWindow()` 等循环，每次 `localSolarEclipse()` 都 `setJD + update(0)`，单事件可追加数百次 update；普通月份没有这部分。
3. **每次采样都触发全太阳系重算**：计算循环使用 `core->setJD(jd); core->update(0)`；`StelCore::update()`（`src/core/StelCore.cpp:552`）→ `updateTime()` → `SolarSystem::computePositions()`（`src/core/StelCore.cpp:2361`、`src/core/modules/SolarSystem.cpp:1586`）遍历 `systemPlanetsByLevel` 中全部已加载太阳系天体，执行 VSOP87/ELP82 位置、默认多遍光行时/光行差迭代、变换矩阵/旋转修正，还会更新 `updateTransformMatrices`/`movementMgr`/`skyDrawer`。手机约 2–3 ms/次，桌面约 1 ms/次。
4. **分片+轮询把计算节流在 UI 节拍上**：QtMainThread 受 AppFreeze 3 s/6 s 限制，当前任务按 18 ms 切片并返回 `pending`；宿主每 100 ms（CLI 80 ms）轮询，consume-on-read 跨线程往返使约每 160–200 ms 才推进一片 18 ms 计算（有效占空比约 10%）。每片结尾还要 `setJD(originalJD)+update(0)` 恢复。
5. **根本解法是把重计算从主线程移到工作线程**：主线程只负责提交任务、读取原子进度/结果和响应命令，计算线程连续全速运行。一个仅负责定时假回复的保活线程不能替代主线程响应事件循环，若重活仍在主线程上，AppFreeze 仍会触发；而计算移到工作线程后，主线程天然实时响应，不需要假心跳。工作线程必须使用工作线程自有的轻量星历上下文，不能触碰 Qt/GL/StelCore 共享状态。
6. **两阶段架构可行但属于可独立终止的产品变更**：先只算全球事件（精确食甚/最大食时刻、类型、食分、伽马、路径等），再只对真实事件计算本地食况；完整本地接触可延迟到详情/地图打开时按需计算。注意当前列表的 `localVisible` 不是“一次高度采样”，而是由本地接触区间 + 太阳高度窗口（`altitude >= -0.3`）推导；`AstroStore.filteredPlanetaryTransits` 直接按 `localVisible` 过滤，详情还展示 `localMoonAltitude`、`visibility` 等。不能把它静默替换成近似值。
7. **掩星引擎是另一套更轻的架构（可直接复用）**：`src/core/occultation/OccultationEngine.cpp` 从不调用 `core->setJD + core->update(0)`；它直接调用 `Planet::computePosition(jde, ...)`，通过 `helioState/bodyGeocentricKm/buildLunarEphemerisFast/buildTargetEphemeris` 预计算并插值所需天体，自带光行时、光行差、岁差章动（`vsopToEqMatrix`/`temeToMeanOfDateMatrix`）、GMST 和观测者几何；扫描时用星表 RA 区间 + 预计算 `approxDateUnits` 锥形预筛，只对候选星做精确几何/二分细化。因“涉及天体多”不等于每步重算全部太阳系，常态下未触发 AppFreeze；但首次初始化同步构建 30–180 天月球/行星星历表、`loadStarIndex` 磁盘加载、全星表 `approxDateUnits` 循环、`AsteroidSkyGrid::build` 全星网格，以及 `computeSatelliteTransitEvents` 整段同步执行（仅靠 `timer.elapsed() > 5000` 截止，距离 6 s AppFreeze 阈值很近）仍是风险；且同样受 JS 100 ms 轮询 + consume-on-read 节流。
8. **掩星星表 bin 是重复派生数据，应移除**：`data/ohos/occultation/` 的 `lunar-stars-v1.bin`（244,494 颗星，5.6 MB）和 `sky-stars-v1.bin`（932,359 颗星，22 MB）及两份 metadata JSON 由 `scripts/build-occultation-star-index.py` 从应用已经自带的 `stars/hip_gaia3/stars_0..4*.cat`（2,328,377 条记录）抽取、量化、排序生成；`.cat` 源星表本就会随包发布给 StarMgr。额外 bin 形成第二份数据真相：多约 28 MB 包体、`StellariumResourceBootstrap.ets` 启动复制（`OCCULTATION_DATA_FILES`/marker）、升级维护与格式同步成本；lunar 是 sky 子集，asteroid 又另建 `AsteroidSkyGrid`。应从随包 `.cat` 运行时构建只读内存 `StarCatalogIndex`，lunar/sky/asteroid 共用。`asteroid-pack-v1.json` 是不可由内置星表推导的真实额外源数据，保留。
9. **桌面端同样阻塞 GUI 主线程，不是后台线程**：`src/gui/AstroCalcDialog.cpp` 的 `generateSolarEclipses()`（3515）、`generateLunarEclipses()`（2859）、`generateTransits()`（4654）、`generateSolarEclipsesLocal()`（3763）都是按钮槽函数，在 Qt GUI 主线程同步执行，没有 `QThread`/`QtConcurrent`/进度对话框/`processEvents`；循环内同样 `core->setJD + core->update(0)`，只是用 `enableBottomStelBarUpdates(false)` 减少界面更新，结束后一次性恢复 `currentJD`/topocentric。桌面计算期间窗口事件循环同样卡住、画面冻结，只是没有 AppFreeze 看门狗、CPU 快且没有鸿蒙的轮询/跨线程往返。桌面代码只能作为数值口径参考，不能直接搬入 worker。
10. **现有实现分散，且命令分支比早期计划覆盖的更广**：
    - `src/StelMainView.cpp` 已有一套轻量 helper：`ohosCalendarHelioState`（7583）、`ohosCalendarDirectionFrom`（7605）、`ohosCalendarTopocentricAlt`（7883），用于日历、行星凌日快速扫描、`ohosEclipseAtLocation`（9886）等；`OccultationEngine.cpp` 又有一套 `helioState`/`bodyGeocentricKm` 等同类几何，存在两套数值口径。
    - 月食几何在 `Planet::getLunarEclipseMagnitudes()`（`Planet.cpp:2401-2453`）、桌面 `LunarEclipseBessel::computeElements()`（`AstroCalcDialog.cpp:2763`）和 OHOS `getEclipses` 月食分支中重复；若只新建 `EphemerisContext` 而不处理旧实现归属，会变成第四/第五套口径。
    - `getEclipses` 还有非地球观察者同步分支（月球看地球/行星卫星看太阳/行星观察卫星入影，约 28072–28428 行，不进入 `s_ohosEclipseJob`）；`getPlanetaryTransits` 也有非地球分支（约 27329 行起）；`getEclipseAtLocation`、`computeOccultationForecastLocal`、`getOccultationBand`、`getSatelliteTransits`、`computeSatelliteTransitLocal` 等均为同步路径。
11. **复核发现的线程安全障碍**：`getPrecessionAnglesVondrak()`/`getNutationAngles()`（`src/core/planetsephems/precession.c:121,394`）把结果缓存在无锁全局静态变量；`StelCore::computeDeltaT()` 的 Custom 分支写 `deltaTnDot` 成员；`SolarEclipseComputer::getJDofMinimumDistance()`、`LunarEclipseBessel::computeElements()`、`TransitBessel::computeElements()`、`Planet::getLunarEclipseMagnitudes()` 等内部直接 `core->setJD/update(0)` 并读取 `getEquinoxEquatorialPos(core)`/`getEclipticPos()`/`StelApp::getInstance()`；`Planet::computePosition()` 的 `orbitPtr`/VSOP/ELP 底层也需审计。纯计算层必须先解决这些问题，不能把现有函数直接放进 worker。

目标：保持并修正精确事件时刻，把日月食/行星凌日计算降到桌面量级；主线程始终响应，无 AppFreeze / 掉帧 / 轮询空等；移除重复预构建星表产物，星表与星历数据只保留随包源数据；保留列表/详情/地图/CLI 现有语义和字段（产品变更只在 G4 单独批准）。

## 2. 目标、非目标与验收原则

- **目标**
  1. 所有重计算在主线程之外连续执行；主线程只做参数快照、提交、紧凑进度读取、一次性结果交付和取消标志置位。
  2. 数值口径唯一：每类算法只有一个纯计算实现来源，其他位置是薄包装或调用方。
  3. 运行时数据只保留随包源数据：星表来自 `stars/hip_gaia3/*.cat`；移除重复派生的 `lunar-stars-v1.bin`/`sky-stars-v1.bin` 及其 metadata。
  4. 端到端（计算 → 序列化 → 桥接 → ArkTS 解析 → store 刷新）在目标设备上不阻塞主线程、不触发 AppFreeze。
- **非目标 / 分离原则**
  - G1–G3 是**输出保持型重构**：不改变字段、事件 ID、排序、数值口径、文案；先用旧实现输出作为回归基线。
  - 两阶段本地字段懒加载与月食最大食时刻修正属于 **G4 可选产品变更**：只有在 G2/G3 完成并测量后，确实需要进一步提速或用户明确批准时才实施；若 G2/G3 已满足性能目标，可缩减或取消 G4。不得把 G4 作为线程迁移的前置。
  - 星表索引移除（G5）是数据层工作流，可并行设计/在测试中验证，但上线依赖 G2 的工作线程与 G1 的等价回归；不得让星表索引阻塞线程迁移关键路径。
- **验收指标（G0 冻结基线并写入测试）**
  - 主线程（QtMainThread / ArkUI 线程）单次同步工作目标 ≤ 16 ms（同帧预算），硬上限 ≤ 50 ms；交互期间无 ≥ 100 ms 的长阻塞；无 AppFreeze。
  - 取消响应：主线程立即返回；worker 在 ≤ 100 ms 内观察到取消并退出（在长循环内按 ≤ 2 ms 或小批量检查）；快速切换不产生并发堆积的旧任务。
  - 进度回复仅含小型计数（目标 < 1 KiB，不含事件数组）；最终结果一次性交付；最大负载（180 天掩星、20 年行星凌日、36 个月日月食、多卫星凌日）的最终载荷大小与 ArkTS `JSON.parse`/store 刷新耗时在 G0 实测并设预算；若最终 JSON > 512 KiB 或 ArkTS 解析+store 刷新 > 16 ms，必须分页/分段交付（见 §3.4），不得静默截断。
  - 运行时星表索引冷构建在目标设备 worker 中测量；若冷构建体验不可接受，允许启用运行时缓存（仅 `cacheDir`，见 §3.5）；不得阻塞启动首帧。

## 3. 架构设计

### 3.1 纯计算层 `EphemerisContext` 与唯一实现归属

新增/抽取共享只读计算层（建议路径 `src/core/astro/AstroEphemeris.{hpp,cpp}` 与 `src/core/astro/AstroGeometry.{hpp,cpp}`，最终命名实现时定）。纯层只返回**数值结构体**（JD、食分、伽马、接触 JD、方向向量、角距、类型枚举等），不返回本地化文案/颜色/日期字符串；格式化由独立序列化层完成（见 §3.4）。

| 能力/算法 | 唯一实现来源 | 目标接口 | 旧实现处置 | 使用方 |
|---|---|---|---|---|
| 单天体日心位置、地心方向、光行时/光行差、预计算插值星历、观测者几何、岁差章动矩阵 | 合并 `src/core/occultation/OccultationEngine.cpp` 的 `helioState`/`bodyGeocentricKm`/`buildLunarEphemerisFast`/`buildTargetEphemeris`/`vsopToEqMatrix`/`temeToMeanOfDateMatrix`/`observerGeocentricKm` 与 `src/StelMainView.cpp` 的 `ohosCalendarHelioState`/`ohosCalendarDirectionFrom`/`ohosCalendarTopocentricAlt`/`ohosCalendarVsopToEq` | `EphemerisContext`：只读星历/几何/上下文缓存；提供按需天体位置、方向、观测者站心/地心转换、时间尺度转换 | 两套 helper 合并为一套；`ohosCalendar*` 改为薄包装或迁移后删除重复实现；`OccultationEngine` 改调用共享层（保留掩星算法本身） | 天文日历、掩星、卫星凌日、日月食、行星凌日 |
| 太阳食 Bessel、最大食时刻（最小轴距）、食分/路径/全局字段 | `src/core/SolarEclipseComputer.{hpp,cpp}` 的 `calcSolarEclipseBessel`、`calcSolarEclipseData`、`getJDofMinimumDistance`（当前 core 耦合） | 纯 `SolarEclipseGeometry`，接受 `EphemerisContext`/输入快照；牛顿最小距离与 Bessel 参数为纯函数 | 纯层为唯一数值来源；`SolarEclipseComputer` 与桌面 `generateSolarEclipses` 改为薄包装调用纯层（桌面保持现有同步 UI）；OHOS `getEclipses` 不再直接调用 core 版 `getJDofMinimumDistance`；`ohosEclipseAtLocation` 的重复本地太阳食公式迁入共享本地评估 | 日月食列表、详情、地图、桌面参考 |
| 月食最大时刻、食分/类型、接触几何 | **以 `Planet::getLunarEclipseMagnitudes()`（`src/core/modules/Planet.cpp:2401-2453`）的阴影/月球几何为主**，而非复制桌面 `LunarEclipseBessel` | 纯 `LunarEclipseGeometry`：最大食、半影/本影食分、接触、方向/距离；不调用 `StelApp`/`StelCore` | `Planet::getLunarEclipseMagnitudes` 改为薄包装转调纯层；桌面 `LunarEclipseBessel` 改为包装同一纯层（消除桌面/移动漂移）；OHOS 月食分支改调纯层；G2/G3 仍保留当前 `fullMoonJD` 时刻行为，G4 才切换精确最大食时刻 | 月食列表、月食图、详情、桌面参考 |
| 行星凌日 Bessel、最大/接触、本地凌日、非地球内侧行星扫描 | 以现有 OHOS `getPlanetaryTransits` 的 `TransitElements`/`computeElements`/`refineLocalTransit`/`processPlanetaryConjunction`（`StelMainView.cpp:27288+`，注释注明与桌面 `TransitBessel` 同系）为移动端回归基线，抽取纯 `PlanetTransitGeometry`；非地球分支的 planetocentric 快速扫描同样走共享星历 | `PlanetTransitGeometry`：给定 observer/target 位置与观测者输入，输出 Bessel 元素、接触 JD、食分、可见性判定依据（数值） | 桌面 `TransitBessel` 保留为独立数值对照（后续可改包装纯层）；OHOS 旧 core 迭代与重复公式删除；G2 保持旧 OHOS 输出为基线，Earth Mercury/Venus 同时对照桌面 `TransitBessel` | 行星凌日列表、详情、桌面参考 |
| 掩星预测（月球/行星/恒星/小行星）、卫星凌日/凌月、掩星带与小行星 N 体/网格 | `src/core/occultation/OccultationEngine.cpp` 现有算法（保持当前数值为回归基线） | 改为消费 `EphemerisContext` + `StarCatalogIndex`；自身只保留掩星/卫星几何与候选筛选 | 不保留另一套星历 helper；删除失效的 `update`/切片依赖；星表来源切换见 §3.5 | 掩星面板、卫星凌日、地图/带、CLI |
| 天文日历与 `ohosCalendar*` 消费方 | 共享 `EphemerisContext` | 日历重命令/helper 改调用共享层 | `ohosCalendar*` 函数逐个改为薄包装，确认无调用后删除；避免日历、月相、食计算各算一套 | 日历/月相/其他天文命令 |

**数值口径与外部文案分离**：纯计算层只产出数值结构；本地时间格式、中文类别/备注、颜色、可见性文案由序列化/格式化层根据主线程提供的不可变 `FormattingSnapshot`（语言、时区/UTC 偏移规则、标签表）生成；不要在纯计算层中使用 `QLocale`、`StelApp::getInstance()`、`core->getUTCOffset` 等全局/可变状态。

### 3.2 任务输入快照与 worker 边界

主线程在提交任务前构造不可变输入快照（值拷贝），worker 只读取快照，不访问活动引擎对象：

- 观测者与目标天体：观察者行星/卫星标识、半径/父天体/轨道周期等元数据、所需天体集合；通过快照持有只读轨道数据副本或经审计可安全只读共享的 `Orbit`/VSOP/ELP 数据句柄。工作线程不调用 `StelApp::getInstance()`、`GETSTELMODULE()`、`searchByEnglishName()`。
- 站点与模式：经纬度、海拔、地心/站心开关（列表计算所需的 `topocentric` 语义）、岁差/章动开关、时间尺度/DeltaT 算法及自定义系数（含 `deltaTnDot` 等可变成员的值拷贝）、DE431/DE440/DE441 使用标志。
- 请求参数：`months`/`years`/`jd`/`kind`/`observerPlanet`/筛选阈值/`limit`/是否取消等；取消由 job 状态单独承载。
- 数据路径与版本：星表源目录、`defaultStarsConfig.json` 路径/版本、缺失级别处理策略、小行星包路径/版本、必要时卫星 TLE/OEM 的深拷贝（不能持有会被插件重载并发修改的 `StationOemTrackP` 或全局 `gSatTEME` 共享对象）。
- 格式化快照：语言标签、时区/UTC 规则、预解析的类别/标签/attribution 文案；若某字段无法安全快照，保留主线程格式化并计入端到端预算。
- **worker 禁止**：`QObject`/信号槽/定时器/`QSettings`/`QLocale`/Qt GUI/GL/QSG、`StelApp`、`StelCore`、`GETSTELMODULE`、插件单例、`getEquinoxEquatorialPos`/`getEclipticPos`/`getAltAzPosAuto`、`core->computeDeltaT()` 原函数、旧 `getPrecessionAnglesVondrak`/`getNutationAngles` 全局缓存函数。
- **worker 允许**：纯 C++/STL 数学、worker 自有 `EphemerisContext`（含自有岁差章动/插值缓存）、本地创建和销毁的 Qt 值类型（`QString`/`QByteArray`/`QVector`/`QJsonObject`/`QJsonDocument` 等，只在线程内使用并按值交给完成槽）、通过快照传入的只读数据与文件路径。
- **线程安全修复前置**：先实现无全局状态的岁差章动纯函数/上下文自有缓存，供 worker 使用（主线程渲染可继续用旧包装或统一迁移）；审计 `Planet::computePosition`/`Orbit`/VSOP/ELP 数据与 `Planet` 成员缓存；确认不会与主线程 `SolarSystem::update` 争用同一可变缓存；否则构造 worker 自有只读副本。审计范围还包括 `precession.c` 全局变量、`StelCore::computeDeltaT` 的成员写入、`Planet::getLunarEclipseMagnitudes()` 的静态 core/app 引用、`get_apparent_sidereal_time`、全局星表/小行星包/`g_lastLocalPredictions`/旧 job 指针。

### 3.3 工作线程与作业生命周期（定案模型）

采用**单个长驻计算 worker（`std::thread`）+ 全局单活动 job 槽 + latest-wins**，不使用 `QThread`/`QObject`：

- **运行时**：`AstroCalcWorker` 在首次提交重任务时惰性启动，线程名 `astro-calc-worker`（或等价），后台等待条件变量。全局同一时刻只运行一个重计算 job（列表、预测、卫星扫描、星表索引构建等串行），避免快速切换导致多个 20 年凌日/180 天掩星任务并发占满 CPU；后续若实测需要可扩展为固定小线程池，但 V1 保持单一 worker 和单活动槽。每个 job 类型最多保留最新一个请求（latest-wins）。
- **所有权**：每次请求创建 `shared_ptr<JobState>`，包含 `uint64_t generation`、`std::atomic<bool> cancel{false}`、`std::atomic<int> progress/total`、`std::mutex mutex`、`bool completed`、`bool delivered`、最终结果载荷 `std::string finalJson`（或等价所有权类型）以及错误信息。主线程只保存“最新槽”的 `shared_ptr`；旧 job 被替换时只置其 `cancel=true`、递增 generation、唤醒 worker，绝不 `delete` 或等待仍被引用的状态。旧 `shared_ptr` 在所有引用释放后由最后一个持有者（worker 或主线程）析构。
- **主线程命令路径**：
  - 请求键（命令名 + 参数 + 站点/天体/数据版本等）与活动槽一致且未完成：返回紧凑进度（`ok:false, pending:true, progress, total`）；不带事件数组。
  - 请求键一致且已完成未交付：一次性取走结果（`delivered=true`，移动载荷字符串），返回 `ok:true` + 结果；再次相同调用视为新一轮请求（保持现有 `requestLongRunning` + consume-on-read 语义）。
  - 请求键不同或取消后新请求：置旧 job `cancel=true`、generation 递增、把新 `JobState` 放入活动槽并 `notify_one()`；返回 `pending`（或首轮进度）。旧 worker 醒来后检测 generation/cancel，立即退出且不写结果。
  - 取消命令（`cancel:true`）：只置 `cancel=true` 并清空活动槽引用/标记 generation，返回 `cancelled:true`；不 join、不 delete 仍运行的 job 状态、不等待。
- **worker 路径**：收到 job 后按 generation 领取；在长循环（星表解析、`TargetEphemeris` 构建、Newton 迭代、N 体积分、候选星遍历、JSON 构建）内按小批量/≤2 ms 检查 `cancel` 或 generation 变化；发现后停止并退出，不发布结果；正常完成时在锁内只交换结果指针/设置 `completed=true`，锁内不做计算或大 JSON 构建；发布后线程回到等待。结果可能很大，采用 `std::move`/值转移，避免重复拷贝。
- **并发上限与快速切换**：单 worker 天然限制并发；新请求替换槽并取消旧任务，旧任务在下一个检查点退出；不允许“每次切换开一个新线程且不回收”。若未来增加 worker 数，必须按 job 类限制仅最新一个活动，并对星历/星表共享数据做明确只读/加锁。
- **生命周期/退出**：
  - 正常面板关闭/切 tab/再次提交：只取消 job/token，worker 常驻，不销毁。
  - Ability/窗口销毁或进程退出：由现有 OHOS 生命周期钩子（`QAbility`/窗口销毁/`aboutToQuit` 等，实现时按现有钩子选择）调用 `AstroCalcWorker::shutdown()`：置全局 `stopping=true`、唤醒 worker、拒绝任何新 submit；worker 在检查点退出并释放自身持有的 `JobState`。主线程**不阻塞等待**；运行时对象采用进程期不析构的堆单例，shutdown 后释放/ detach `std::thread` 句柄（或在非主线程回收路径做有界清理），避免可 join 线程析构触发 `std::terminate`。因 worker 只访问 job 自持状态/纯上下文，不访问 Qt/StelApp/全局模块，退出期间不会触碰正在析构的引擎对象。
  - 退出测试：长计算进行中触发 shutdown/进程退出、面板销毁、Activity 重新进入；无悬挂线程、无访问已析构对象的崩溃。
- **测试计划**：快速重复提交（同命令/不同命令）、取消后立即提交、旧结果晚到被忽略、结果只交付一次、进度响应无事件数组、取消响应时间、worker CPU 停止、面板销毁/进程退出时正在长计算、旧/新 generation 交接；在桌面测试构建用 TSan/ASan 验证并发路径。

### 3.4 序列化、NAPI 桥接与 ArkTS 端到端交付

- **分层**：纯计算层返回数值事件结构体；独立格式化/序列化层（可在 worker 内运行）使用主线程预构造的 `FormattingSnapshot` 将数值结构转为现有兼容字段的紧凑 JSON 字符串；worker 不访问 `QLocale`/`StelApp`/`core`。
- **进度与结果**：进度回复只由主线程读取原子计数生成紧凑 JSON（不含事件数组、不含大对象）；最终结果由 worker **一次性**序列化为 `std::string`/`QByteArray` 并存入 `JobState`；主线程取走/移动后直接交给 `StellariumOhos_command` 的响应序列化路径，不重复构造事件数组，不在锁内序列化。
- **端到端预算**：验收必须包括 worker 计算 + 最终 JSON 序列化 + NAPI/字符串拷贝 + ArkTS `JSON.parse` + store 更新 + 列表渲染触发；不只是 worker 计算耗时。G0 在目标机上用最大负载（180 天掩星、20 年行星凌日、36 个月日月食、多卫星凌日）记录各阶段耗时与载荷大小。
- **分页/上限**：若最终 JSON（暂定预算 > 512 KiB）或 ArkTS 解析/store 刷新（暂定 > 16 ms）超过预算，必须采用按时间窗口或稳定游标的分页/分段交付，或提供明确的“加载更多”契约；CLI 同步支持分页参数，UI 显示加载更多/部分结果状态。不得静默截断事件；现有 `limit` 类上限保留并测试。最终分页接口/字段在 G0 与 UI/CLI 确认后再定。
- **兼容**：JSON 字段名、事件 `id`、排序、可见性文案保持现有消费者兼容；若 G4 改变字段语义，必须同步更新 `AstroStore`、面板、CLI、测试与文档。

### 3.5 共享运行时星表索引（`StarCatalogIndex`）

- **产物与来源**：删除随仓库/HAP 分发的 `lunar-stars-v1.bin`/`sky-stars-v1.bin` 及其 metadata JSON；native 侧直接从已随包的 `stars/hip_gaia3/defaultStarsConfig.json` + `stars_0..4*.cat` 解析（type 0/1/2 解码规则与现有 Python 脚本一致，先用旧 bin 做 count/样本/检索等价验证）。不新增任何派生 `.bin` 或 metadata 文件。
- **触发时机**：首次使用掩星/行星掩星/小行星预测（或相关详情/地图需要时）才在 worker 懒构建；不在应用启动/首帧构建。提供“星表准备中”状态、进度与取消；构建期间其他重任务排队等待（单 worker 自然串行）。
- **路径与就绪协议**：主线程在提交任务前解析源星表目录、配置文件与所有 `.cat` 绝对路径，传入快照；worker 不调用 `StelFileMgr`/`StelApp`。必须等待/检查 `stars_4_1v0_6.cat` 延迟安装完成（文件存在、大小/头部/校验符合预期；安装中不可读半成品）；缺失级别时返回明确错误或触发重新安装后重建，不能静默返回不完整星表。`defaultStarsConfig.json` 的版本（当前 v27）进入快照与索引版本。
- **结构与内存**：统一不可变记录存储 + 查询视图（RA 排序数组 + 共享空间网格，替代 `g_lunarStarIndex`/`g_skyStarIndex`/`g_asteroidSkyGrid` 三套结构）；lunar/sky/asteroid 共享同一索引；若单个全天 mag≤12 索引内存高于按需视图，按需筛选视图（保留星等/黄道带过滤）避免无条件全量常驻。移除每任务全星表 `approxDateUnits` 预计算，改为只对 RA/角距预筛后的候选星做日期坐标变换（保持岁差/自行安全边界并通过候选不丢失测试）。测量峰值 RSS：解析临时缓冲、排序/网格数组与 StarMgr 自身星表并存时的总占用。
- **版本/缓存键**：`StarCatalogIndex.revision` 由源星表配置版本 + 解析器/索引 schema 版本 + 过滤参数决定；`revision`/`dataEpoch`、`getOccultationPredictorDataStatus` 返回字段与各预测缓存失效键改用该 revision，不再引用 `lunar-stars-v1`/`sky-stars-v1` 文件名；保持现有状态接口字段形状/面板兼容（字段来源改为运行时状态、源星表版本、count、attribution）。
- **运行时缓存**：默认仅常驻内存，不落盘。只有在目标机冷构建测量证明体验不可接受时，才允许写入应用 `cacheDir` 的运行时派生缓存（包含源星表版本+参数校验，损坏/版本不符可删除重建）；绝不进入仓库或安装资源。
- **升级清理**：删除 HAP 资源后，老用户 `filesDir` 中仍可能残留旧 bin/JSON；在 `StellariumResourceBootstrap` 增加一次性升级清理（删除 legacy `data/ohos/occultation/lunar-stars-v1.bin`、`sky-stars-v1.bin` 及对应 metadata/marker），并保留 `asteroid-pack-v1.json`/meta。清理失败可接受残留但不得被新代码读取。
- **脚本处置**：明确**删除** `scripts/build-occultation-star-index.py` 及 `data/ohos/occultation/{lunar,sky}-stars-v1.{bin,json}` 从生产流程与打包清单；在删除前将旧 bin 的预期 count、样本记录、检索结果与事件结果固化为测试 fixtures（不再保留生成脚本作为构建依赖）。`asteroid-pack-v1.json` 与其 meta 是真实额外源数据，保留。

## 4. 命令/分支范围与字段契约

### 4.1 命令/分支范围表

| 命令/分支 | 现状 | 目标归属 | 迁移阶段 | 验收/测试 |
|---|---|---|---|---|
| `getEclipses` 地球太阳/月食（`s_ohosEclipseJob` 切片） | 18 ms 切片 + 轮询；含本地太阳/月食字段；G2 前保留精确字段 | worker，输出保持 | G2 | 12/36 个月基线逐字段/数值等价；取消/快速切换；主线程阻塞预算 |
| `getEclipses` 非地球观察者分支（月球看地球、行星卫星看太阳、行星观察卫星入影，28072–28428） | 同步分支，不在 `s_ohosEclipseJob`，可能长阻塞 | worker 同一作业框架，输出保持 | G2（与地球分支一起迁移，避免主线程残留） | Moon/Mars/Jupiter 等 fixtures；输出字段/note/local 字段不变；取消 |
| `getPlanetaryTransits` 地球 Mercury/Venus 分支 | 切片 + 部分使用 `ohosCalendar*` 快速扫描 + core 迭代 | worker，输出保持；纯化后抽取 `PlanetTransitGeometry` | G2 | 20 年基线；桌面 `TransitBessel` 数值对照；主线程响应 |
| `getPlanetaryTransits` 非地球观察者分支（27329 起） | 同步/切片混合，planetocentric 快速扫描 | worker，同一命令作业，输出保持 | G2 | 非地球 fixtures；字段/取消/进度 |
| `getEclipseAtLocation`（`ohosEclipseAtLocation`，9886） | 同步本地太阳/月食计算；详情/地图路径 | worker；复用共享本地纯几何；界面显示加载/失败 | G3a | 本地字段与旧输出等价；主线程预算；取消 |
| `getSolarEclipseMap`/`getLunarEclipseMap` | 同步地图计算 | G3a 审计；重型地图计算迁 worker/按需，输出保持；无变更前不删路径 | G3a | 地图事件 fixtures；主线程响应 |
| `predictLocalOccultations` 5 类（lunar、asteroid、lunar-planet、planet-sat、planet-star） | 45 ms 切片 + 全局 job 指针 + 同步初始化 + 100 ms 轮询 | worker，逐个类型迁移；保持现有事件字段；删除切片/全局 `delete` | G3b | 每类基线与 worker 结果等价；180 天冷构建/取消/进度；星表见 §3.5 |
| `computeOccultationForecastLocal`（单事件本地重算） | 同步 | worker（详情路径） | G3b | 与旧结果等价；详情加载态/取消 |
| `computeSatelliteTransitLocal`、`getSatelliteTransits`、`getOccultationBand` | 同步扫描（卫星扫描 5000 ms 内部截止）/同步带重算 | worker；删除 5000 ms 同步上限；TLE/OEM 在主线程深拷贝快照 | G3c | 多卫星/多目标基线与结果等价；主线程预算；取消 |
| `getOccultationForecasts`/`importOccultationData`/`removeOccultationData`/本地 store 读取 | 文件/store 操作，非天文重计算 | 保留主线程；设单次预算，超大导入超预算时再评估 | 不迁移 | 耗时/UI 响应测试；不引入长计算 |
| `getAstronomyCalendarEvents` 及其他 `ohosCalendar*` 重命令 | 使用独立 `ohosCalendar*` helper；部分已有切片 | G1 统一底层星历；后续按测量迁 worker，不在 G2 强行扩张 | G1 统一 / 后续 | helper 数值等价；不重复口径；既有测试通过 |
| `getEphemeris`/`getAltAzCurve` 等其他切片任务 | 现有 `OHOS_ASTRO_SAMPLE_SLICE_MS` 分片 | 本计划不全部迁移；G3 之后按需要复用 worker 容器 | 后续 | 回归保持；`OHOS` 轮询收敛见 G3 清理 |

所有迁移命令在新旧路径之间用**编译/运行时 feature flag**（如 `astro-worker-jobs`、`runtime-star-index`）切换；同一时刻只能有一条路径操作 job 全局状态，flag 默认关闭直到该阶段验收通过，便于独立回滚。

### 4.2 字段 × 事件类型 × 阶段矩阵

| 字段组 | 事件类型 | 当前计算阶段/方式 | 列表筛选/显示是否必需 | G2/G3 策略（输出保持） | G4 懒加载缺失语义（仅在批准时） | 消费方/测试 |
|---|---|---|---|---|---|---|
| 全球字段：`jd`、`date`、`kind`、`type`、`magnitude`、`gamma`、`saros`、`pathWidthKm`、`durationMin`、`centralLat/Lng`、`penumbralMagnitude`、`umbralMagnitude` | 日食/月食（地球与非地球） | 列表阶段（全球/卫星几何） | 必需（显示/排序/导出） | 始终在列表计算并保持字段 | 不懒加载 | `AstroStore`、`AstroEclipseTransit`、CLI、测试 |
| `localVisible` | 地球太阳食 | 列表阶段：本地最大/接触二分 + `visibleSolarEclipseWindow()` 18 采样+18 二分，太阳高度阈值 `>= -0.3` | 必需：筛选/显示/导出（`AstroStore.filteredEclipses` 等） | **保留精确语义并在列表计算**；不得用一次高度采样代替；G2 输出与旧实现一致 | 若 G4 变更，须同步更新所有筛选/显示/测试与 CLI，并明确新语义；不得默认改为近似 | `AstroStore`、`AstroEclipseTransit`、CLI、测试 |
| 本地太阳食细节：`localMagnitude`、`localMax`、`localSunAltitude`、`localFirstContact`/`localLastContact`（含 Label）、`localCentralType`、`localCentralStart/End` | 地球太阳食 | 列表阶段 | 列表/导出/详情显示 | 保留在列表并保持输出 | 可移到详情/本地视图按需加载；需定义加载中/失败/缺失回退、请求缓存、列表必要字段保留与事件 ID 稳定 | `AstroEclipseTransit`、导出/CLI、地图 |
| `localMoonAltitude`、`visibility`（及月食可见性派生文案） | 地球月食 | 列表阶段（月亮高度、阈值文案） | 详情/导出显示；保持数值与文案规则 | 保留在列表；文案由格式化层用快照生成且数值/阈值完全一致 | 可 G4 懒加载，需保留详情加载/错误语义和导出行为 | `AstroEclipseTransit`、`AstroStore`、CLI |
| 非地球分支字段：`localVisible`、`localMax`、`localMagnitude`、`localSunAltitude`、`localFirstContact`/`lastContact`、`localMoonAltitude`、`visibility`、`note` | 月球/行星卫星/行星观察者日食、卫食/入影 | 同步列表分支 | 显示/导出/CLI | G2 迁 worker 并逐字段保留（含现有阈值/文案） | 暂不适用；如未来合并需单独评估 | 非地球 fixtures、CLI、面板 |
| 行星凌日字段：`jd`/`middleJd`、`first/second/third/lastContact(JD)`、`magnitude`、`minimumSeparation`、`durationMin`、`observableDurationMin`、`localVisible`、`sunAltitude`、`*Visible` | 地球与非地球行星凌日 | 列表阶段 | `localVisible` 被 `AstroStore.filteredPlanetaryTransits()` 过滤；其余显示/导出 | G2 迁 worker，全部保留；`localVisible` 判定与旧实现一致 | 本计划不改变行星凌日字段语义；若分页则只改变交付方式不改字段 | `AstroStore`、`AstroEclipseTransit`、CLI |
| 掩星预测/卫星凌日/掩星带事件字段（接触、食分、路径/带、来源/版本等） | 掩星/卫星凌日 | 当前预测引擎 | 列表/详情/地图/CLI | G3 迁 worker 保持字段；仅 star index 版本/来源字段按 §3.5 更新 | 掩星已有按需本地重算模型；不改变本地/全球字段语义 | `OccultationPredictController`、`OccultationEventsPanel`、`SatelliteTransitController`、CLI |

**契约规则**：

1. G2/G3 是输出保持型迁移：相同输入必须得到相同字段、事件 ID、排序、文案（浮点容差见 §5）；旧输出保存为 fixtures。
2. `localVisible` 的精确定义、阈值和日出/日落/擦边食边界必须由专门测试锁定；任何近似化或懒加载都是 G4 产品变更，需要单独批准并更新所有消费方。
3. 事件 ID/排序/通知时间在 G4 月食精确时刻口径改变时会变化，必须单独列出变更清单、迁移/兼容策略与通知/日历测试；G2/G3 不改这些行为。

## 5. 数值基准、容差与线程安全验证

- **真值与口径**：
  - 太阳食（地球）：桌面 `AstroCalcDialog::generateSolarEclipses`/`SolarEclipseComputer` 的 Bessel 牛顿口径为数值真值；旧 OHOS 输出作为 G2/G3 兼容基线；G4（若启用）以桌面真值修正并记录差异。
  - 月食：`Planet::getLunarEclipseMagnitudes()` 的阴影几何 + 桌面最大食牛顿口径为真值；当前 OHOS `fullMoonJD` 为已知近似，G2/G3 保持输出，G4（若启用）才切换并说明 `jd`/`date`/排序/通知/ID 变化。
  - 行星凌日：Earth Mercury/Venus 以桌面 `TransitBessel` 为独立数值参照；OHOS 现有 `getPlanetaryTransits` 输出为回归基线（二者若已有差异，G0 记录并把抽取后的纯实现与桌面真值核对，G4 再决定是否纠正）；非地球无桌面等价，保留现有 OHOS 输出基线并做几何不变量测试。
  - 掩星/卫星凌日：沿用现有 `OccultationEngine` 输出作为数值基线（无桌面等价）；星表切换以旧索引的检索/事件结果为一致性基线。
- **容差（G0 记录并冻结为测试断言）**：
  - G1–G3 输出保持型回归：与原 OHOS 实现相同输入的 `jd`/接触时间差 ≤ 0.05 s；食分/伽马/角距/数值字段差 ≤ 1e-6（或原字段精度）；字符串/事件 ID/排序完全一致。掩星/卫星凌日与旧输出同容差。
  - G1 纯层 vs 当前计算路径（同算法）：数值差在浮点误差级别（JD ≤ 0.01 s，食分/gamma ≤ 1e-6）；星表 count/样本量化字段/检索候选集合完全一致，事件时间与旧 bin 路径差 ≤ 0.05 s。
  - G4（仅批准后）vs 桌面真值：日/月食/行星凌日全球时刻与接触 ≤ 1 s（本地接触 ≤ 2 s），食分/伽马 ≤ 0.005；已知参考值（NASA/ Explanatory Supplement 参考）按记录容差校验。超出容差必须记录并修正实现/明确产品决策，不得放宽测试掩盖。
- **固定 fixtures**（G0 生成并长期保留）：
  - 时间/几何：2026–2030 多个月食/日食（含半影/擦边/全食/环食/混合食如有）、20 年行星凌日（Mercury/Venus）；固定起点/站点（含高纬、极区、赤道、东西半球、高海拔、DST/时区切换、日出/日落接触、擦边食）。
  - 非地球：月球看地球、Mars/Phobos/Deimos、Jupiter/Io/Europa/Ganymede/Callisto、Saturn/Titan、行星观察卫星入影等。
  - 掩星/卫星：月球掩星典型日月，行星掩星，小行星 N 体与开普勒边界，180 天大范围，轨道/带边界，高自行恒星，清晨/黄昏/高纬/极区，`stars_4` 延迟安装/缺失，旧 bin 检索样本。
  - 并发：主线程持续改变 JD/地点/选择的同时 worker 计算、快速切换/取消、面板销毁、进程退出。
- **线程安全审计清单与工具**：
  - 审计 `precession.c` 全局缓存（`getPrecessionAnglesVondrak`/`getNutationAngles`/`getPrecessionAnglesVondrakPQXYe`/sidereal time 依赖）、`StelCore::computeDeltaT` 可写成员、`Planet::computePosition`/`Orbit`/VSOP/ELP 缓存与 `Planet::getLunarEclipseMagnitudes` 静态 core/app、`get_apparent_sidereal_time`、全局星表/小行星包/`g_lastLocalPredictions`、旧 job 指针。
  - 桌面测试构建使用 TSan/ASan 运行“主线程持续渲染/改 JD+站点 + worker 计算”并发压力测试；真机使用 normal launch 进行 AppFreeze/帧时序验证（debug 启动会关闭超时检测，不能作为 AppFreeze 验收）。
  - 纯计算层与 worker 输入快照必须覆盖 §3.2 全部字段；不得在 worker 中读 `core`/`StelApp`/模块单例/locale。

## 6. 实施切片 G0–G5

每个切片写明前置条件、产物、独立回滚点和完成门槛。执行顺序遵循 G0 → G1 → G2 → G3 →（可选 G4）→ G5；星表索引 G5 的实现/测试 harness 可与 G1/G2 并行准备，但其上线/删 bin 必须在 G1/G2 就绪后。

### G0 基线与契约（无行为变更）

- **前置**：无。
- **产物**：
  - 固定站点/日期/设备（含普通启动，不用 debug 启动）记录 `getEclipses`（solar/lunar/all，12/36 个月）、`getPlanetaryTransits`（20 年，地球/非地球）、`getEclipseAtLocation`、掩星 5 类、`getSatelliteTransits`/`computeSatelliteTransitLocal`/`getOccultationBand` 的输出快照、耗时、切片/轮询次数。
  - 输出字段/事件 ID/排序/消费方矩阵；§4.1/4.2 表在实现前审计确认。
  - 数值真值基准、容差、fixtures、主线程阻塞/取消/载荷/星表冷构建/内存预算数字。
- **回滚**：只增测试/fixtures/文档，无产品行为。
- **完成门槛**：fixtures 可重复生成并与当前版本对拍通过；所有消费方（至少 `AstroStore.filteredPlanetaryTransits`、`AstroStore.filteredEclipses`、`AstroEclipseTransit`、CLI、相关测试）清单确认。

### G1 纯计算层（不改输出）

- **前置**：G0。
- **产物**：
  1. 线程安全基础：纯/上下文自有岁差章动实现（或线程局部缓存），避免 worker 与主线程共享旧全局静态；`computeDeltaT` 快照/纯函数；`Planet`/`Orbit` 只读审计及必要的 worker 自有副本。
  2. `EphemerisContext` 与共享星历/几何 helper，合并 `OccultationEngine` 与 `ohosCalendar*` 重复实现（唯一实现归属表 §3.1）。
  3. 纯化的太阳食 `SolarEclipseGeometry`、月食 `LunarEclipseGeometry`（以 `Planet::getLunarEclipseMagnitudes` 几何为主）、行星凌日 `PlanetTransitGeometry` 与共享本地食评估；旧 core 包装保留给未迁移调用方/桌面参考，但功能路径逐步切换。
  4. 数值事件结构体 + `FormattingSnapshot` 边界；用旧输出与桌面参考做等价回归（§5 容差）。
- **回滚**：纯层通过 feature flag/包装切换，旧实现保留；若数值回归不通过，回退包装调用旧路径，不进入 G2。
- **完成门槛**：纯层在 worker 测试 harness 中无 `StelApp`/`StelCore`/全局缓存访问；主线程渲染与 worker 并发的 TSan/ASan 压力测试通过；所有数值 fixtures 在 G1 容差内；`ohosCalendar*`、`Planet::getLunarEclipseMagnitudes`、桌面 `LunarEclipseBessel`/`TransitBessel` 的旧实现归属/处置已落实，无第四套口径。

### G2 工作线程 + `getEclipses`/`getPlanetaryTransits` 迁移

- **前置**：G0、G1。
- **产物**：
  - `AstroCalcWorker`（单长驻 `std::thread` + 单活动槽 + `shared_ptr<JobState>` + generation token + latest-wins + 非阻塞取消/退出模型，§3.3）。
  - `getEclipses`（地球与非地球全部分支）与 `getPlanetaryTransits`（地球与非地球全部分支）迁入 worker；输出字段/数值/文案与 G0 完全兼容（输出保持型），移除这些命令的 `s_ohosEclipseJob`/`s_ohosPlanetaryTransitJob` 与主线程切片/现场恢复；feature flag `astro-worker-jobs` 可切回旧路径（同一时刻只有一条路径操作状态）。
  - 进度仅紧凑计数；最终结果一次性交付（worker 序列化，见 §3.4）；取消/切换/退出生命周期测试。
- **回滚**：关闭 `astro-worker-jobs` 回退到旧路径；旧路径仅在 flag 关闭时可达，不与新路径共享全局指针。
- **完成门槛**：G0 所有 fixtures 输出等价；主线程单次阻塞预算/无 AppFreeze；快速切换/取消/退出测试通过；20 年凌日/36 个月日月食计算与端到端耗时显著改善并达到 G0 冻结目标；无 Qt 跨线程告警、无残留线程/CPU。

### G3 其余重计算迁移（可独立开关，按类别拆分）

- **前置**：G2（worker 容器/生命周期稳定）；G1 纯层。
- **G3a 详情/地图本地计算**：`getEclipseAtLocation`、`getSolarEclipseMap`/`getLunarEclipseMap`（按 G0 审计决定是否迁）；详情命令异步化并保留字段/加载失败/取消状态。
- **G3b 掩星预测**：5 类 `predictLocalOccultations` 逐类迁移（lunar → planet-star → lunar-planet → planet-sat → asteroid，按实测复杂度顺序）；`computeOccultationForecastLocal` 迁 worker；删除 45 ms 切片、5 个全局 job 指针与 `delete` 取消；每类有独立开关/回滚点；输出与 G0 基线等价。
- **G3c 卫星凌日/掩星带与星表索引上线**：`getSatelliteTransits`/`computeSatelliteTransitLocal`/`getOccultationBand` 迁 worker，删除 5000 ms 同步扫描；TLE/OEM 在主线程深拷贝快照；`StarCatalogIndex` 运行时构建上线（feature flag `runtime-star-index`，默认在 G3c 验证后启用），移除同步初始化/全星表 `approxDateUnits`/`AsteroidSkyGrid` 重复结构；旧 bin 仍保留到 G5 验证后删除。
- **G3 清理（非功能性）**：所有 `OHOS_*` 切片路径不得残留长主线程初始化；未迁移的切片任务缩短 UI/CLI 轮询间隔或改为原生帧自续，避免空等；每步可关闭。
- **回滚**：每个命令/预测类别独立 feature flag；G3a/b/c 可分别关闭回到旧路径；运行时星表索引可回退旧 bin 读取（在 G5 删除前）。
- **完成门槛**：各命令 fixtures 与 G0 等价；180 天掩星/多卫星凌日/详情路径主线程阻塞与取消达标；端到端序列化/ArkTS 解析/载荷预算达标；旧/新路径不并存操作同一状态；线程/退出压力测试通过。

### G4 可选产品变更：两阶段本地字段与月食精确时刻（需单独批准）

- **前置**：G2/G3 完成并测量；若其性能/响应已满足目标，可缩减或取消本阶段。**本阶段不自动开工，需用户批准字段/时间口径变更。**
- **产物（仅在批准时）**：
  - 本地食况按需加载：列表仅保留全球字段与经批准的稳定字段；详情/地图加载完整 `localMagnitude/localMax/本地接触/localCentral*` 与月食本地字段；定义加载/错误/取消/缓存/缺失回退；更新 `AstroStore` 筛选/导出、面板、CLI、测试；`localVisible` 如改变语义必须同步所有消费方并保留文档。
  - 月食事件时刻从 `fullMoonJD` 改为精确最大食时刻（桌面真值口径）；更新 `jd`/`date`/排序/事件 ID/通知/日历逻辑影响清单与兼容/迁移说明；独立回归 fixtures 与通知测试。
- **回滚**：按事件类型/字段独立开关或 revert；G2/G3 的旧列表行为保持可恢复。
- **完成门槛**：用户批准变更；新旧字段契约测试、UI/CLI 契约检查、通知/日历/导出回归通过；数值对桌面真值在 §5 G4 容差内。

### G5 数据与资源收尾（运行时星表索引等价验证后）

- **前置**：G1/G2/G3c；`StarCatalogIndex` 与旧 bin 的 count/样本/检索/事件等价验证通过；运行时星表索引在目标机稳定。
- **产物**：
  - 删除 `data/ohos/occultation/lunar-stars-v1.bin`、`sky-stars-v1.bin` 与对应 `*-v1.json`、`scripts/build-occultation-star-index.py`（fixtures 已固化）；删除 `StellariumResourceBootstrap.ets` 的 `OCCULTATION_DATA_FILES`/`refreshOccultationDataPackages`/旧 marker 和打包/资源清单条目；保留 `asteroid-pack-v1.json`/meta。
  - 增加老安装 `filesDir` 旧 bin/metadata 一次性清理；更新 `getOccultationPredictorDataStatus`、事件 `revision`/`dataEpoch`、面板回退文案、CLI 与文档；更新测试断言无预构建 bin。
- **回滚**：G5 为数据/资源清理，回滚需恢复旧 bin/脚本与 bootstrap 条目（保留在版本历史）；切换前功能已由运行时索引承担，不依赖旧文件。
- **完成门槛**：完整资源同步构建（见 §7）成功；HAP 归档检查不含两个 bin/旧 metadata；旧设备升级安装后旧文件清理（或不被读取）；运行时星表冷构建/内存/搜索/事件回归达标；包体减少约 28 MB 记录。

## 7. 测试、构建与最终验收

- **Node/脚本回归**：
  - 更新：`test-ohos-astrocalc-eclipse-job.mjs`、`test-ohos-astro-sample-jobs.mjs`、`test-ohos-astro-tool-cancel.mjs`、`test-ohos-occultation-events.mjs`、`test-ohos-occultation-bands.mjs`、`test-ohos-local-occultation-predict.mjs`、`test-ohos-astro-eclipse-map.mjs` 及相关资源/UI 契约测试。
  - 新增：`AstroCalcWorker` 生命周期/单活动槽/generation/取消/结果一次性交付测试；`EphemerisContext`/纯几何数值等价测试；`StarCatalogIndex` 与旧 bin 的 count/样本/检索/事件等价与无 bin 资源清单测试；非地球分支/月食/`localVisible` 精确语义/字段矩阵回归；端到端载荷/分页测试；旧 `filesDir` 升级清理测试。
- **并发与内存**：桌面测试构建 TSan/ASan 压力测试（主线程持续改 JD/站点 + worker 计算、快速提交/取消/退出）；目标设备 normal launch 下检查主线程阻塞、帧时序、AppFreeze、fatal/tombstone、Qt 跨线程告警。
- **完整资源构建与 HAP 检查**：
  - 本计划修改 `data/ohos/occultation/` 与 `StellariumResourceBootstrap.ets`，最终验收**不得使用 `-SkipResources`**（`scripts/build-ohos-hap-windows.ps1` 的 `-SkipResources` 会复用旧 rawfile 树，导致旧 bin 残留、包体验证失真）。执行完整资源同步构建（如 `scripts/build-ohos-hap-windows.ps1 -SkipDeploy`，不加 `-SkipResources`），或先彻底清理生成资源树再构建；安装 HAP 前解开/检查归档，确认不含 `lunar-stars-v1.bin`/`sky-stars-v1.bin` 及旧 metadata。
  - 用普通安装/启动方式真机验证（不用 DevEco Debug 启动，因会关闭 AppFreeze 检测）；同时验证从旧版本升级的设备清理旧 `filesDir` 残留。
  - 运行 `node scripts/check-ohos-ui-contract.mjs`、`node scripts/check-ohos-command-catalog.mjs`、`node scripts/check-ohos-i18n.mjs` 与相关 Node 回归。
- **性能验收拆分**：分别记录 worker 纯计算、JSON 序列化、桥接/NAPI、ArkTS `JSON.parse`/store 刷新、渲染帧时序；对比 G0 基线时区分“线程/调度收益”和“算法/数据层收益”，避免把多因素混为单一指标。
- **文档**：更新 `docs/harmonyos/CHANGELOG.md`、`docs/harmonyos/CLI.md`、`docs/harmonyos/specs/OCCULTATION-TRANSIT-BAND-SYSTEM.md`、`research/ASTROCALC-PANEL-REFACTOR-PLAN.md` 中旧成本/分片/bin 说明，以及本文计划状态。

## 8. 仍需用户决策

1. **G4 是否实施/范围**：两阶段本地食况懒加载与月食精确最大食时刻会改变列表字段、事件时间/ID/排序/通知/日历行为。建议先在 G2/G3 验证性能，只有仍不满足目标或产品明确需要时再批准 G4；G4 不阻塞线程迁移。
2. **数值真值偏离时的处理**：Earth 日/月食/行星凌日采用桌面算法为真值、OHOS 非地球/掩星保持现有基线；若 G0 发现旧 OHOS 与桌面差异超出 §5 容差，是在 G4 统一纠正（改变旧输出）还是保持兼容双口径，需确认。
3. **最大结果分页契约**：若 G0 测得 20 年凌日/180 天掩星等最终载荷超过 §2/§3.4 预算，需确认 UI“加载更多”/CLI 分页参数与字段设计，以及是否接受浏览器/导出路径改为分页交付。
4. **脚本处置确认**：本计划选择删除 `scripts/build-occultation-star-index.py`，仅保留固化的测试 fixtures；如希望保留脚本仅作离线校验工具（不参与构建/打包），需明确。

## 评审意见落实对照

| 评审项 | 落实位置 |
|---|---|
| P0-1 切片顺序/可回滚 | §6 G0–G5（G1 纯层先于 G2/G3/G4；G5 数据层并行验证、后置删除）；每阶段前置/产物/回滚/门槛；feature flag |
| P0-2 线程与生命周期 | §3.3（单长驻 `std::thread`、单活动槽、`shared_ptr<JobState>`、generation token、latest-wins、非阻塞取消/退出、结果一次性交付、worker 边界、生命周期测试） |
| P0-3 唯一实现来源/输入快照 | §3.1 唯一实现归属表、§3.2 输入快照与禁止边界、数值结构与格式化分离、§5 线程安全审计 |
| P0-4 命令范围/两阶段字段语义 | §4.1 命令/分支范围表、§4.2 字段 × 类型 × 阶段矩阵、`localVisible` 精确语义、非地球/月食/详情路径覆盖 |
| P1-1 端到端成本 | §2 验收指标、§3.4 序列化/NAPI/ArkTS 预算、进度无事件数组、载荷上限/分页、§7 验收拆分 |
| P1-2 星表运行期细节 | §3.5（懒构建、路径/就绪、`stars_4`、峰值内存、revision/缓存键、旧文件清理、脚本处置） |
| P1-3 数值基准/容差/fixtures/线程安全 | §5（真值、容差表、fixtures、TSan/ASan/真机验证） |
| P1-4 切片 4 拆分与回退 | §6 G3a/G3b/G3c 子切片、每命令/类别 feature flag、G4 可选且不阻塞 |
| P1-5 最终构建资源验证 | §7 不使用 `-SkipResources`、HAP 归档检查、旧 `filesDir` 升级清理测试 |

## 实施状态（2026-12-20）

- **G0 基线/契约：** 已记录固定站点（Earth 北京）的日月食/行星凌日/掩星基线，字段与事件 ID/排序契约保持；新增 `scripts/fixtures/occultation-star-catalog-v1.json` 固化旧星表索引 count/sha256/首尾记录与期望运行时 count。
- **G1 纯计算层与线程安全：** 已完成 `astro::AstroCalcContext`（ΔT、岁差/章动、光行时/光行差、顶心偏移、折射、地球阴影、格式化快照）与 `AstroEclipseGeometry`/`AstroTransitGeometry`；“两阶段/月食精确时刻”数值口径按用户 2026-12-20「桌面端为真值」指令实施：太阳列表用 Bessel 牛顿最小距离与桌面类型分类，本地食况采用桌面 `generateSolarEclipsesLocal`/`localSolarEclipse` 算法，月食采用桌面阴影中心牛顿最大食与 `lunarEclipseContact` 接触迭代，行星凌日采用桌面 `TransitBessel`/`localTransit` 公式；`precession.c` 与 VSOP87/ELP82/GUST86/MarsSat/TASS17 可变缓存改为线程局部。
- **G2 工作线程 + 列表迁移：** `AstroCalcWorker` 单长驻线程 + latest-wins + 原子取消/进度 + 结果一次性交付已落地；Earth 与非地球 `getEclipses`/`getPlanetaryTransits` 全部迁入 worker（旧分片路径仅在 `STELLARIUM_OHOS_ASTRO_WORKER=0` 回退）；非地球使用快照旋转元素与线程局部 `RotationElements::planetCorrections`，Moon/Mars 真机回归通过。
- **G3a 详情/地图：** `getEclipseAtLocation`、`getSolarEclipseMap`、`getLunarEclipseMap` 已使用纯上下文 + worker；日食本地详情复用桌面本地接触算法，月食详情使用桌面最大食与六接触迭代，地图保持既有字段（solar `bessel-basis-v1`/73 样本/中心路径，lunar 5 个接触月下点）。两阶段本地字段懒加载未启用：当前 worker 在列表阶段仍计算既有本地字段，以保持字段/筛选/事件 ID 契约（计划 G4 的可选产品变更需单独批准）。
- **G3b/G3c 掩星、卫星凌日与星表：** 5 类 `predictLocalOccultations`、`computeOccultationForecastLocal`、`getSatelliteTransits`、`computeSatelliteTransitLocal`、`getOccultationBand` 已迁入 worker；`StarCatalogIndex` 运行时构建（取消/准备状态/缺表错误）已上线，lunar/sky 共用记录存储；旧 bin 与生成脚本已删除，启动引导一次清理旧 `filesDir` 残留，仅保留 asteroid pack；`requestLongRunning` 与回退版本字符串已更新。
- **G4 真值修正：** 已按用户指令实施（不再等待可选批准）：桌面与 OHOS 原有差异（月食最大食时刻、太阳/月食列表与本地接触、行星凌日顶心/折射/位置角、太阳类型分类）均以桌面公式为准；保留 OHOS 既有 JSON 字段名与排序/ID 生成规则。
- **G5 资源收尾与验证：** 完整资源同步构建（无 `-SkipResources`）已移除 rawfile 中旧 bin/metadata，仅保留 `asteroid-pack-v1.json/.meta.json`；HAP 归档仅含 `asteroid-pack-v1.json/.meta.json`，升级设备 `filesDir` 旧 bin 已删除并写入 `.occultation_legacy_star_index_cleanup_20261220_v1`；Node 回归（含新增 `test-ohos-astro-calc-worker.mjs`、更新后的本地掩星/食带地图测试）、`check-ohos-ui-contract.mjs`、`check-ohos-command-catalog.mjs`、`check-ohos-i18n.mjs` 全部通过。真机回归：`getEclipses` 36 个月全类型 13 事件约 1.06 s、`getPlanetaryTransits` 20 年 2 事件约 1.17 s（含 CLI 往返）；冷启动首次掩星预报约 1.39 s（`elapsedMs:340`，加载 2,328,377 条源记录后 lunar 244,494、sky 932,359、共享记录 1,078,518）；本地食况（西班牙日全食 93 s 全食，北京月食 1.1558 等）、日/月食地图、五类预测、卫星凌日/本地重算/食带均通过。
- **待续事项：** 运行时星表构建期间仅暴露 `preparing` 状态（尚无细粒度百分比进度）；尚未单独隔离记录星表索引峰值内存（当前只记录整进程 RSS）。G4 的可选两阶段本地字段懒加载未启用，以保持既有字段/事件 ID/排序契约；数值口径真值修正已实施。
