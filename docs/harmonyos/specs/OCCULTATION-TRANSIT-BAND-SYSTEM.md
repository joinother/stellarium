# 掩星与凌日事件系统设计（核心规范：掩凌带 / 本机预报 / 地图 / 订阅 / 后台计算）

> 日期：2026-12-17
> 修订：v3（整合「食凌现象拆分与 Hub/插件边界」「本地月掩星/小行星掩星预报」「跨平台核心引擎」计划；删除已废弃方案与历史进度流水）
> 状态：设计与实施基线。各节标注“已落地 / 计划中 / 可选”；实际实现以代码与 `docs/harmonyos/CHANGELOG.md` 为准。
> 适用平台：HarmonyOS NEXT（当前工程 `targetSdkVersion=26.0.0`、`compatibleSdkVersion=6.1.0(23)`）；核心计算引擎按跨平台中性设计，可作为 PC/上游功能复用。
> 参考：Occult 4 / IOTA 工作流参考《掩星软件OCCULT使用指南》（张学军，2019-10-21，本地文件 `harmonyos/掩星软件OCCULT使用指南,天体收藏家.html`）。
> 关联文档：
> - `docs/harmonyos/CLI.md`
> - `docs/harmonyos/specs/ASTRONOMY-CALENDAR.md`
> - `docs/harmonyos/specs/NATIVE-ASTRONOMY-CALENDAR.md`
> - `docs/harmonyos/specs/ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md`
> - `docs/harmonyos/specs/ASTRO-CALC-MOTION.md`
> - `docs/harmonyos/specs/SATELLITE-PANEL-ORBIT-UX.md`
> - `docs/harmonyos/research/NOTIFICATION-AND-FORM-ROADMAP.md`
> - `docs/harmonyos/research/SATELLITE-TRANSIT-SHADOW-ROADMAP.md`
> - `docs/harmonyos/specs/TOUCH-PICKING-OPTIMIZATION.md`
> - `docs/harmonyos/NETWORK-INVENTORY.md`
> - `docs/harmonyos/server/SERVER-SECURITY.md`
> - `docs/harmonyos/CHANGELOG.md`

## 0. 结论摘要

1. **“掩凌带”不是一种几何对象，而是四类事件的地面可见区域。** 日食是月影本影带；月掩星的主可见区是月球可见半球，只有“掠掩”才是约 2–3 km 的窄带；小行星掩星是小行星影子带；空间站/卫星凌日凌月是卫星视线的地面走廊。产品与地图必须分别表达，不能把所有事件都画成同一种“中心线 + 等宽带”。

2. **当前已落地基线：** 日月食（含食域地图、最佳点/本地查看、星轨过场）与行星凌日（`getPlanetaryTransits`、飞掠示意图卡）；统一事件视图模型 `OccultationEvent` 及适配；卫星凌日/凌月/凌行星走廊原生命令、列表卡/详情/筛选弹窗/内嵌与全屏地图；外部掩星预报 JSON 导入与站点重算（过渡能力，将降级为可选对照）；沉浸式飞掠示意图（相对尺度、真实月相、真实天球方向/北向徽章）；品红当前搜索半径圈与跨反经线走廊修复。

3. **天文计算 Hub 拆成三个索引项（计划中，切片 1）：**
   - 原 Stellarium 风格索引项保留：**tab 7 / `eclipseTransit`**（日食 / 月食 / 行星凌日，含非地球观测点的遮日/凌日、卫食、内行星凌日）；
   - 新增 **tab 10 / `satelliteTransits`「空间站凌掩天体」**：卫星凌日/凌月/凌行星走廊（原 mode 3）；
   - 新增 **tab 11 / `occultationCalc`「掩星计算」**：端侧本机计算月掩星/小行星掩星预报（原 mode 4 的导入列表仅作过渡，随后替换）。
   - 原 `AstroEclipseTransit.ets` 收缩为日月食 + 行星凌日；抽出 `AstroSatelliteTransits.ets` 与 `AstroOccultationCalc.ets`；共享飞掠示意图、地图与事件派生。非地球观测点行为只保留在 tab 7。旧 `setAstroEclipseMode 3/4` 作为兼容别名路由到 tab 10/11；tab 0–9 与现有 `.id()` anchors 兼容保留。

4. **月掩星与小行星掩星的主路径是“软件自行计算预报”，导入外部预报仅作筛选弹窗内可选对照。** 月掩星 V1 用随包黄道带恒星索引（由 `stars/hip_gaia3` 星表派生）+ ELP2000-82B 月球历表 + 站点视差，求站点顶心 D/R、持续时间、月相/照亮、目标/月球/太阳高度、月缘接触 PA/CA（平均月缘，掠掩带 V2 用 LOLA/Watts 月缘地形）。小行星掩星 V1 用随包“精选小行星数据包”（建议约 200～500 颗大/亮主带与亮 NEA：H/G、等效直径、历元状态/根数、可选不确定度）+ 端侧受摄数值积分 + 全天星索引，搜索接近、三维圆柱-椭球求交生成标称带中心线/南北界、站点条件与本地接触；无可靠 σ 不伪造 Rank/概率，超出数据窗口/历元过旧降级并提示复核。

5. **引擎定位为跨平台内核模块，而不是单个 `Occultation` 插件。** 平台无关代码放 `src/core/occultation/`（共享几何、`SatelliteTransitEngine`、预报存储/本地重算、后续 `OccultationPredictor`）；保留 OHOS 薄适配（`StelMainView.cpp` 命令/JSON、ArkUI/CLI）。插件会带来元数据/插件中心/静态启动加载/开关状态与 Satellites 插件跨依赖，而计算引擎没有渲染 `StelModule` 需求；上游先例是 `src/core/SolarEclipseComputer` 与 `src/gui/AstroCalc*`。仅当产品明确要求插件中心出现可开关条目或上游要求插件化时，才在核心引擎外加一个类似 `ObservingPlanner` 的无头 `Occultation` 薄包装；不要拆两个插件，也不把凌掩计算塞进 `Satellites` 插件。

6. **跨平台化必须解耦 `Satellites` 插件内部访问并中性化命名。** 现有 `src/StelOhosOccultationEngine.cpp` 仅依赖 QtCore + Stellarium 核心，无 OHOS NDK/ArkUI 代码；需改为接收 TLE/卫星参数输入的 `SatelliteTransitEngine`，由适配层从 `Satellites` 插件目录/导入取数（核心不得 include `plugins/Satellites/src/*`）；去掉 `ohos` 前缀/硬编码中文/`STELLARIUM_OHOS_OFFLINE`；`ohos-occultation-forecast-v1` 等 schema 改中性名前需保留旧格式读取兼容；上游按核心引擎/单测小 PR 拆分提交。

7. **坐标与时间基准唯一且一致：** WGS84 为唯一存储/计算基准；UTC 瞬时 + IANA 时区展示；星历计算用 TT/TDB（复用 Stellarium ΔT）；视位置统一考虑自行、岁差、章动、周年光行差、光行时与顶心视差；月球/小行星/恒星比较必须采用同一参考架口径。花瓣地图大陆按 GCJ-02 转换（港澳台/海外按官方文档实测），绝不把 GCJ-02 写回 store/Stellarium/事件几何。

8. **空间站/卫星凌掩已落地能力与边界：** 复用本地 TLE 目录与 SGP4/TEME 传播；TEME→平赤道/平春分点 of date（IAU-2000B 章动 + 分点差 EqEq）；WGS84 Vincenty 测地线、WGS84 子午/卯酉圈偏移；走廊中心线约 30 s 采样、约 21 个关键点求南北界后插值，最近点/时刻黄金分割；在观测点计算最小角距、高度/方位、距离/速度、实际见凌时长与 `localVisible`，搜索半径内近旁事件保留并给距中心线距离/最近中心线点；目标支持太阳/月球/水星/金星/火星/木星/土星；输出 `skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg`（天球北起向东量）。已接入官方在线与用户导入 CCSDS OEM（CSS/ISS 等；用户导入 > 官方在线 > SGP4/TLE），事件或采样时刻处于 OEM 有效窗口内时优先用五次 Hermite OEM 递推，窗口外或其他卫星自动回退 TLE/SGP4，并在事件/本地重算中输出 `propagationSource`（`oem|tle|hybrid`）、`oemSource/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemUserImported` 等真实来源字段；OEM 覆盖事件置信度为 `high`、跨边界 `medium`，TLE 越旧误差越大：high≤2d / medium≤7d / low≤14d / stale>14d；不伪造来源；缺少尺寸不生成伪带。

9. **示意图、卡片与地图（已落地）：** 列表项为 132vp 沉浸式 `OccultationTransitDiagram` 卡片（底图右侧目标圆盘 + 轨迹，左侧渐变遮罩信息与状态徽章置入卡内，无外部分组）；圆盘按目标视直径/角距自适应缩放，近旁经过缩小圆盘并移动轨迹，卫星标记按角直径比缩放；月球按事件 `jd` 绘制真实月相（残月/弦月/凸月/满月）；统一天球北向上、东向左，轨迹/偏移用真实 PA（无 seed 随机斜率），列表不标北向，详情题图右上角 `↑N` 徽章且不附说明；行星凌日卡同款（太阳/水星/金星视直径与偏移/轨迹 PA）。全屏/内嵌地图复用 `CalendarEclipsePetalModal` 在线花瓣底图 + 离线 Canvas 平图；卫星当前搜索半径用 `MapController.addCircle` 品红半透明填充 `0x24FF66CC` + 高对比描边 `0xF0FF8ADF`（6 px），图例统一「品红圈=当前搜索半径」；跨反经线走廊环用经度裁剪拆成闭合多边形。

10. **数据来源与网络合规：** TLE 源已通过自建 CelesTrak 镜像解决（保留 CelesTrak / 18 SDS / US Space Force 署名、历元、SHA-256、回退、来源页）；星表/月球历表复用随包资产；小行星掩星数据包需核对 JPL Horizons / MPC / 直径来源再分发许可；外部 IOTA/ILOC/LuckyStar/Occult4 预报仅作可选对照；所有新增 URL/数据下载须登记 `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json`，显式用户动作、隐私说明、超时/回退、国内镜像评估、本地回退；不上传精确位置/设备标识/账号。

11. **后台与系统触达（切片 6，原 D/E 步骤）：** WorkScheduler 为机会式任务，不能保证每日刷新；精确提醒用 `reminderAgentManager`；日历（Calendar Kit）、GNSS 围栏（`addGnssGeofence`）、桌面卡片扩展当前尚未接入；订阅/提醒复用现有 `NotificationController`/`AstronomyReminderService`/`AstronomySubscriptionPolicy`，不另建平行系统。

12. **诚实表达与合规底线：** 平均月缘、小行星等效圆直径/轨道误差、TLE 年龄、数据包历元年龄、不确定区必须显式标注；无可靠误差数据不显示精确概率/Rank；太阳事件全入口显示滤光片/禁止裸眼警告；无自动指向太阳；中国地图/地名/边界与文化描述遵守官方规范。

---

## 1. 需求拆解与产品范围

### 1.1 用户故事

1. 我想在某个日期范围内看到**当前地点附近**可能可见的日食、月食、月掩星、小行星掩星、空间站/卫星凌日凌月（含凌行星）与行星凌日。
2. 我想让软件用本地星表/历表/轨道数据**自行计算掩星预报**（月掩星、小行星掩星），而不是先由外部导入预测事件；外部预报导入只作为对照/高精度补充。
3. 我想在全屏/内嵌地图上看到**可见带/中心线/南北界/不确定区/当前搜索半径圈**，并点地图任意位置立刻知道“这里能不能看、几点、持续多久、目标多高”。
4. 我想为某类事件/目标设置订阅与提醒（提前量、高度、太阳高度、距中心线等），并把事件加入观测计划/系统日程/桌面卡片。
5. 我想在星图中一键预览事件（时间/地点/视角/FOV 原子跳转），退出后恢复原状态。
6. 我想查看事件数据来源、版本、历元、许可与置信度；离线时核心预报仍可用（使用随包数据），联网更新是显式可选增强。
7. 我作为开发者/上游贡献者，希望核心算法是平台无关、可测试、可复用到 PC/Stellarium 上游的代码，而不是绑定 OHOS 或某个插件的私有实现。

### 1.2 参考产品与可借鉴点

- **CalSky（历史产品）/ Transit-Finder**：卫星凌日/凌月规划；多带叠加、过滤、点选重算、相对飞掠示意图、搜索半径圈、真实天球朝向。只借鉴信息结构与科学表达，不复制其瓦片、品牌或代码。
- **Occult 4（David Herald / IOTA）**：桌面太阳系掩星计算，是“软件自行计算掩星”的核心参考。其工作流与采纳范围：

| Occult 4 能力 | 本应用范围 |
| --- | --- |
| 月掩星本机搜索 + 站点 D/R 预报（D/R/Gr、星表号、星等、月面照亮、日月距、目标/月/日高度、CA/PA/VA/月轴角/天平动、位置改正等） | **V1 必做核心**；V1 输出 D/R、持续时间、月相、高度、接触 PA/CA；月面图/天平动细节 V2 |
| 小行星掩星本机搜索 + 带形 + 站点条件（距带距离、最小角距、星等下降、时长、直径、编号/名称等筛选；中心线/南北界/1σ、路径坐标、多站点概率） | **V1 必做（精选数据包范围）**；标称带/中心线/南北界/不确定区（有 σ 时）；文本路径表/多站点 V2 |
| 筛选器（星等、高度、太阳高度、距带、时长、星等下降、直径、编号、时间范围） | **V1 必做**；手机端居中深色弹窗 |
| 列表→详情→内嵌/全屏地图→站点重算 | **V1 必做**；复用卫星/预报 UI 与地图骨架 |
| 星野图 finder chart、月面图、多月台/站点文件、KML/HTM 导出、动画/GIF | **V2/暂缓** |
| 月球边缘地形（Watts/LOLA）、月掩行星、双星/小行星形状模型、观测计时/录像分析/IOTA 上报 | **V2/后续阶段**；V1 用平均月缘与等效圆直径并明确标注 |

### 1.3 范围与优先级

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 日月食计算/详情/食域地图/最佳点与本地查看/星轨过场 | **已落地** | 原 Stellarium 风格索引项（tab 7）继续保留 |
| 行星凌日列表/示意的真实方向与尺度 | **已落地** | 留在 tab 7 |
| 卫星凌日/凌月/凌行星走廊、筛选弹窗、沉浸式卡片、详情、内嵌/全屏地图、本地重算 | **已落地（切片 1/2：tab 10 空间站凌掩天体）** | 不新增网络端点，复用本地 TLE + CSS/ISS OEM 优先（窗口外回退 TLE） |
| 统一事件模型/适配/CLI 查询/地图覆盖物/跨反经线修复 | **已落地** | 切片 1/2 完成边界整理 |
| 外部掩星预报导入 + 站点重算 | **已落地但降级为可选对照** | 收进 tab 11 筛选弹窗「外部预报（可选）」 |
| Hub 拆分（tab 7/10/11）与状态/控制器整理 | **已落地（切片 1/2）** | tab 7 只留日/月食/行星凌日；tab 10/11 独立 store/controller |
| 月掩星本机预报 V1（星表索引 + ELP82 + 站点 D/R） | **已落地（切片 3）** | 运行时 `StarCatalogIndex` lunar 视图（hip_gaia3 v27）+ `predictLocalOccultations`；见 §5.3/§7.2/§17.5 |
| 小行星掩星本机预报 V1（精选数据包 + 受摄传播 + 全天星索引 + 带形） | **已落地（切片 4）** | `asteroid-pack-v1`（344 颗，34 已知直径/310 估计）；RK4 太阳+行星传播、全天索引、WGS84 带形；无 σ 不伪造 Rank；见 §5.4/§7.2/§17.6 |
| 跨平台内核中性化（去 ohos 前缀、解耦 Satellites 内部、上游拆分 PR） | **切片 2 已落地；上游拆分待切片 7** | 见 §4.2/§17.9 |
| 订阅/提醒/日历/围栏/卡片/后台刷新 | **计划中（切片 6，原 D/E 步骤）** | 复用现有通知/卡片基础；WorkScheduler、Calendar Kit、Geofence 尚未接入 |

---

## 2. 现状基线、Hub 拆分与核心模块目标

### 2.1 当前基线与目标状态（2026-12-17）

| 领域 | 当前实现 | 最新状态/目标 |
| --- | --- | --- |
| 天文计算 Hub | 3 分区、12 工具；tab 7「食凌现象」仅含日食/月食/行星凌日（+非地球三模式），tab 10 `satelliteTransits`「空间站凌掩天体」，tab 11 `occultationCalc`「掩星计算」（`astroHub.ets`、`AstroCalcHub.ets`、`AstroPanel.ets`、`AstroEclipseTransit.ets`、`AstroSatelliteTransits.ets`、`AstroOccultationCalc.ets`） | **已落地（切片 1–4）**：`setAstroTab 0..11`；`setAstroEclipseMode 3/4` 保留 CLI 兼容别名；见 §2.2/§4.1/§17 |
| 统一事件层 | `common/derive/occultationEvents.ets`（`OccultationEventKind` 含 solar/lunar/planetary/satellite-*/lunar-occultation/asteroid-occultation）、`OccultationEventService.ets`、`occultationMap.ets`、`occultationFormat.ets`、`AstroStore`/`AstroCalcController` 混合状态 | 继续复用统一事件模型；切片 2 把卫星/掩星状态与动作拆到独立 store/controller；`AstroStore.eclipseMode` 收缩为 0/1/2 |
| 日月食链路 | `getEclipses`（按月分片 `OhosEclipseJob` 进度/取消）、`getEclipseAtLocation`、`getSolarEclipseMap`/`getLunarEclipseMap`；`CalendarEclipseItemCard`/`CalendarEclipseMapCard`/`CalendarEclipsePetalModal`；统一事件 ID 详情 `openOccultationDetail`/`closeOccultationDetail` 与跳转 `gotoOccultationEvent`（旧 `viewAstroEclipse` 等已移除） | 保持并作为回归基线；tab 7 只保留日/月食 + 行星凌日；行星凌日详情/地图已接入统一事件模型与接触条 |
| 行星凌日 | `getPlanetaryTransits` + `AstroEclipseTransit` 列表卡；原生补充 `targetAngularDiameterArcsec/occulterAngularDiameterArcsec/skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg`（`ohosPlanetaryTransitSkyDirection`） | 卡片样式与卫星/预报卡统一（沉浸式飞掠示意图）；留在 tab 7 |
| 卫星凌掩 | `src/StelOhosOccultationEngine.cpp/.hpp` 原生命令 `getSatelliteTransits`/`computeSatelliteTransitLocal`/`getOccultationBand`；`OccultationEventsPanel` 卫星分支（列表/详情/筛选弹窗/全屏地图/本地重算） | 切片 1 抽为 `AstroSatelliteTransits.ets` + tab 10；切片 2 核心改中性命名 `SatelliteTransitEngine`，经适配层读取 `Satellites` 插件 TLE/OEM（OEM 优先，窗口外 TLE 回退），不再直接 include 插件内部；保留命令与 UI 契约 |
| 掩星导入/重算 | `importOccultationData`/`getOccultationForecasts`/`computeOccultationForecastLocal`/`getOccultationDataStatus`、`ohos-occultation-forecast-v1` schema、`OccultationEventsPanel` forecast 分支 | 过渡到 `AstroOccultationCalc.ets`（tab 11）；切片 3/4 替换为主计算 UI，导入降级到筛选弹窗「外部预报（可选）」；schema 中性化并兼容旧格式 |
| 本地预报资产 | `stars/hip_gaia3/stars_0..4`（V≈−2～12，合计约 229 万条）；`EphemWrapper.cpp` ELP2000-82B 月球历表；`data/asteroid_elements.json`（Ceres/Pallas/Juno/Vesta 多历元快照）；`data/ssystem_minor.ini`（344 颗小行星根数/H/G/部分半径） | 不再分发预构建星表 `.bin`/metadata；原生 `StarCatalogIndex` 在首次使用时从随包 `defaultStarsConfig.json` + 已启用 `.cat` 运行时构建共享记录存储与 lunar（244,494 颗，黄纬 ±7.5°、|mag|≤12）/ sky（932,359 颗，全天 |mag|≤11）视图，源版本 v27；仅保留不可推导的 `asteroid-pack-v1.json/.meta.json`（344 颗）；资源引导仅清理旧星表 bin 残留并按 revision 分发小行星包；详见 §7.2 |
| 核心引擎 | `src/StelOhosOccultationEngine.cpp` 直接 include `../plugins/Satellites/src/...`，调用 `getRcs()/isIssPlatform()`（本分支 `d768cbd89a` 加入 `plugins/Satellites/src/Satellite.hpp`）；含硬编码中文标题、`STELLARIUM_OHOS_OFFLINE`、`ohos-*` schema/函数名 | **切片 2 跨平台化**：`src/core/occultation/` 中性模块 + OHOS 薄适配；解耦 Satellites 插件内部；详细方案见 §4.2 |
| 地图/示意图/卡片 | `OccultationTransitDiagram`（Canvas 132vp 沉浸卡/136vp 详情题图，`↑N` 徽章）、`OccultationMapPreview`、`CalendarEclipsePetalModal` 通用覆盖物双态、`occultationMap.ets` 反经线裁剪、`addCircle` 品红半径圈、图例「品红圈=当前搜索半径」 | 保持并复用；拆分后三页共享；不改既有 `.id()` anchors |
| 平台/网络/触达 | `module.json5` 已声明 INTERNET/GET_NETWORK_INFO；`data/ohos/network-sources.json` 本地优先、CelesTrak 自建镜像；现有 NotificationController/AstronomyReminderService；无 WorkScheduler/Calendar Kit/Geofence | 新增网络端点必须登记 `NETWORK-INVENTORY.md` 与 `network-sources.json`；D/E 计划见 §17.8（切片 6） |

### 2.2 目标天文计算 Hub（切片 1）

| 顺序 | Hub 索引项 | tab | page | 范围 | 组件/来源 |
| --- | --- | --- | --- | --- | --- |
| 现有 | 天象 | 3 | `phenomena` | 行星合/冲/大距/亮星合等 | 不变 |
| 现有 | 食凌现象（原 Stellarium 索引项） | 7 | `eclipseTransit` | 日食/月食/行星凌日；非地球：遮日/凌日、卫食、内行星凌日 | `AstroEclipseTransit.ets`（去掉 mode 3/4） |
| 新增 | 空间站凌掩天体 | 10 | `satelliteTransits` | 卫星凌日/凌月/凌行星走廊、筛选弹窗、详情/地图 | 抽出 `AstroSatelliteTransits.ets`（原 mode 3） |
| 新增 | 掩星计算 | 11 | `occultationCalc` | 端侧月掩星/小行星掩星本机计算；外部预报可选对照 | 新增 `AstroOccultationCalc.ets`（过渡承接 forecast 分支后替换） |
| 现有 | 年历 | 8 | `almanac` | 年度事件汇总 | 不变 |

- 原项名称可沿用「食凌现象」或改「日月食与行星凌日」；**待确认**原项是否继续含行星凌日（推荐继续含；如拆分需另定行星凌日归属）。「空间站凌掩天体」沿用用户命名，范围支持现有 CSS/ISS/哈勃/BlueWalker 3/自定义 TLE 与行星目标。
- `astroPageForTab(10)='satelliteTransits'`、`astroTabForPage('satelliteTransits')=10`，11/`occultationCalc` 同理；tab 0–9 与页面标识不变。
- 兼容：`setAstroTab` 范围扩为 0–11；`setAstroEclipseMode 0..2` 仍进 tab 7；旧 `setAstroEclipseMode 3/4` 作为兼容别名分别路由到 tab 10/11；旧保存状态 `eclipseTransit + eclipseMode 3/4` 迁移到新页或回 hub；`getAstroPanelState` 增加新 page/tab/tool 字段；CLI 详细迁移见 §14。
- 非地球观测点仅 tab 7 支持；进入 tab 10/11 时显示地球观测点提示/禁用相应计算；观测星体快切条在非地球回归时不得破坏 tab 7 行为。

---

## 3. 事件分类与“掩凌带”语义

### 3.1 分类表

| 类型 ID | UI 名称 | 遮挡体 → 目标 | 地面“带” | 主要图层 | 状态/归属 |
| --- | --- | --- | --- | --- | --- |
| `solar-eclipse` | 日食（全/环/全环/偏） | 月球 → 太阳 | 本影/伪本影带；半影区可见区 | 本影多边形、中心线、南北界、半影界线、升落线 | 已落地；tab 7 |
| `lunar-eclipse` | 月食 | 地球影 → 月球 | 无窄带；夜半球可见 | 昼夜线、可见区 | 已落地；tab 7 |
| `planetary-transit` | 水星/金星凌日 | 行星 → 太阳 | 无窄带；昼半球可见 | 昼夜线、可见区 | 已落地（列表/卡片）；tab 7 |
| `satellite-solar-transit` | 空间站/卫星凌日 | 人造卫星 → 太阳 | 卫星视线地面走廊 | 暖色带、中心线、观测点、搜索半径圈 | 已落地；拆到 tab 10 |
| `satellite-lunar-transit` | 空间站/卫星凌月 | 人造卫星 → 月球 | 卫星视线地面走廊 | 蓝色带、中心线、观测点、搜索半径圈 | 已落地；拆到 tab 10 |
| `satellite-planet-transit` | 空间站/卫星凌行星 | 人造卫星 → 行星 | 卫星视线地面走廊 | 行星色带、中心线、观测点、搜索半径圈 | 已落地；拆到 tab 10 |
| `lunar-occultation` | 月掩星/月掩行星 | 月球 → 恒星/行星 | 无单一中心带；可见半球 + 南北界限；掠掩为窄带 | 月面可见区、南北界限、掠掩带（V2）、昼夜线 | 本机 V1 计划；tab 11 |
| `asteroid-occultation` | 小行星掩星 | 小行星 → 恒星 | 小行星影子带（宽度≈投影直径）+ 不确定区 | 标称带、中心线、南北界、不确定区、概率/等级 | 本机 V1 计划；tab 11 |

### 3.2 术语约定

- **事件食甚/最近时刻**：`greatestJdUTC`/`jd` 统一为 UTC JD；本地时刻同时给 IANA 时区。
- **本地接触**：日/月食 C1–C4；月掩星 D（掩始）/R（掩终）；小行星掩星 ingress/egress 或 D/R；卫星 ingress/max/egress。
- **月掩星参数**：`PA` 月缘接触位置角（自天球北起向东量）、`CA` 月尖角（相对亮缘/暗缘）、`Elon` 日月角距、月球照亮比例/盈亏、天平动/月轴角（V2 月面图展开）。
- **小行星掩星参数**：星等下降 `dropMag`、最大持续时间、标称带宽 `widthKm`、横向不确定度 `σ`/`uncertaintyKm`、Rank（仅外部源提供时显示，不伪造）、到中心线距离/带内判断。
- **搜索半径 vs 可见半径**：地图品红圈表示“当前搜索半径”（卫星搜索参数，不是可视半径/观测量）；图例统一“品红圈=当前搜索半径 / Magenta = search radius”。
- **事件 ID**：`occl:<kind>:<targetKey>:<occulterKey>:<greatestUTC-yyyyMMddTHHmmssZ>`；`targetKey`/`occulterKey` 用 NORAD ID、星表 ID、小行星编号或稳定英文名；`revision` 为几何/数据版本哈希，ID 不随数据更新变化。卫星行星目标段用目标名（如 `jupiter`）。

### 3.3 为什么不能统一成一条带

- 月掩星总掩是“月球可见半球内目标从月后经过”，画成几十公里窄带会严重误导；只有掠掩是窄带且依赖月缘地形。
- 小行星带只有等效直径宽度（常 10–100 km），但轨道/星位不确定区可能数个带宽；标称带与不确定区必须同时表达，且无 σ 时不编造概率。
- 卫星走廊宽度 ≈ 目标视直径 + 卫星视直径投影到地面，随高度/距离变化；太阳事件有强安全约束，月面事件有受照/地影语义。
- 日食复用已有本影/半影层；行星凌日/月食无窄带，仅昼夜/可见区。

---

## 4. 总体架构

### 4.1 Hub、ArkUI 页面与共享层（遵循 `AGENTS.md` 模块边界）

**拆分后组件归属（计划，切片 1）：**

| 文件/模块 | 职责与边界 |
| --- | --- |
| `common/derive/astroHub.ets` | 纯数据：3 分区、12 工具（原 10 + tab 10/11）、`astroPageForTab`/`astroTabForPage`/标题/描述/前置条件；不读 store、不发桥 |
| `panels/astro/hub/AstroCalcHub.ets` | Hub 目录；工具卡 `.id('astro-tab-' + tab)` 自动出现 `astro-tab-10/11`；只导航不加载计算 |
| `panels/astro/AstroPanel.ets` | 工具页路由：`hub` / `eclipseTransit` / `satelliteTransits` / `occultationCalc` 等；每个分支只调用一个 feature 组件；`readyPages`/工具标题/非地球提示；不内联面板体 |
| `panels/astro/features/AstroEclipseTransit.ets` | 收缩为 tab 7：日食/月食/行星凌日（地球 mode 0/1/2；非地球三模式）；复用日月食卡/详情/食域地图/最佳点与本地查看；移除卫星/预报回调 |
| `panels/astro/features/AstroSatelliteTransits.ets`（新） | tab 10「空间站凌掩天体」：从 `OccultationEventsPanel` 抽出的卫星分支（扫描/列表/详情/筛选弹窗/内嵌与全屏地图/本地重算/跳转）；窄 host 接口 `AstroSatelliteTransitsHost`；保留原动态 anchors（`occultation-satellite-item-*`、`occultation-satellite-scan/options`、`occultation-options-*`、`occultation-detail-back`、`occultation-map-*` 等） |
| `panels/astro/features/AstroOccultationCalc.ets`（新） | tab 11「掩星计算」：月掩星/小行星掩星类型切换、计算/取消/进度、筛选弹窗、参数摘要、数据版本、沉浸式卡片、详情、地图、跳转；切片 1 先承接旧 forecast 导入分支过渡，切片 3/4 换成本机预报 UI（外部导入移入筛选弹窗内可选对照） |
| `panels/astro/OccultationEventsPanel.ets` | 逐步抽空移除；共享部件下沉；不再作为卫星/预报混合面板 |
| 共享 UI：`OccultationTransitDiagram.ets`、`OccultationMapPreview.ets`、`common/derive/occultationEvents.ets`、`occultationMap.ets`、`occultationFormat.ets`、`occultationDiagram.ets` | 供三页复用；纯派生不读写 store/UI/NAPI；示意图北向/月相/尺度/状态语义统一；地图覆盖物/反经线拆分/图例统一；可后续整理到 `panels/occultation/`（不在切片 1 强行迁移） |
| `panels/calendar/CalendarEclipsePetalModal.ets` | 全屏通用覆盖物地图（在线花瓣 + 离线 Canvas 双态、点选重算、图层、上一/下一、观察半径圈 `addCircle`）；保留所有 `.id()` |
| 状态/控制器（计划，切片 2） | `state/SatelliteTransitStore.ets` + `capability/SatelliteTransitController.ets`；`state/OccultationPredictStore.ets` + `capability/OccultationPredictController.ets`；从 `AstroStore`/`AstroCalcController` 抽离卫星/掩星字段与动作；纯派生进 `common/derive/`；控制器不 import ArkUI/`@ohos.*`/`getUIContext()`、不接收整 store、自己持计时/取消；宿主 `MainWindowNativeNode.ets` 只做控制器构造与桥/port 接线（关注行数约束，不新增业务私有方法簇/常量） |
| 过渡方案 | 切片 1 可先保留 `AstroStore` 字段与 `AstroCalcController` 现有方法，仅把 mode 3/4 分支改为按 page/tool/事件 kind 分发；切片 2 再独立 store/controller，减少单次改动风险 |

**非地球观测点与平台约束：** 非地球模式仅 tab 7；tab 10/11 页内提示需地球观测点（隐藏/禁用只适用非地球的控件）；`MainWindowNativeNode` 的观测星体切换/上下文栏需回归，不把非地球模式误带入新页。

### 4.2 原生核心模块与插件边界（结论）

**结论：放内核跨平台模块 `src/core/occultation/`，不做单个 `Occultation` 插件、不做两个插件。**

| 方案 | 评价 | 结论 |
| --- | --- | --- |
| 两个独立插件（SatelliteTransits + Occultation） | 共享模型/UI/几何需复制或跨插件依赖；卫星凌掩依赖 `Satellites` 内部 TLE/SGP4，存在静态加载顺序/生命周期风险；两套元数据、路由、i18n、启动加载；ArkUI 页面仍不在插件中 | 不推荐 |
| 一个共享插件 `Occultation` | 一处插件中心入口/可标志化，但仍有插件元数据/路由/i18n/启动加载与 Satellites 依赖；两功能绑在同一开关；对 Hub 拆分与核心复用无收益 | 仅当产品要求插件中心可开关条目或上游坚持插件化时采用为**薄外壳**（类似 `ObservingPlanner` 无头插件） |
| 不新增插件，内核共享模块 | 与现有 `SolarEclipseComputer`（`src/core/`）及 `AstroCalc*`（`src/gui/`）组织一致；OHOS/PC/桌面 UI/未来日历通知/观测计划共用；无插件生命周期与开关分歧；上游 PR 可直接提交核心引擎与单测 | **采用** |

**目标代码结构：**

```text
src/core/occultation/                       ← 跨平台内核（无 UI、无插件依赖、无 OHOS 头文件）
  OccultationGeometry / OccultationEphemeris    WGS84、测地、时间、岁差章动、站点基、天球 PA
  SatelliteTransitEngine                        卫星凌日/凌月/凌行星走廊 + 本地接触（输入 TLE/卫星参数）
  OccultationForecastStore / LocalRecompute     外部预报规范化存储 + 站点重算（后续 schema 中性化）
  OccultationPredictor（新，切片 3/4）          月掩星/小行星掩星本机预报

src/StelMainView.cpp / src/StelOhosCommandCatalog.hpp   ← OHOS 薄适配：命令分发/JSON 参数、兼容别名
src/StelOhosOccultationEngine.*                         ← 过渡包装/适配（命令保持兼容，逐步转为薄层）
plugins/Satellites                                      ← 数据源：TLE 目录/导入、SGP4/TEME、卫星面板
```

- **核心不得反向依赖插件**：`SatelliteTransitEngine` 接收中性输入（id、name、TLE 行、历元、尺寸/RCS 等），OHOS/PC 适配层从 `Satellites` 插件目录/导入或测试数据填入；当前直接 include `plugins/Satellites/src/*`、使用分支内新增的 `getRcs()/isIssPlatform()`（`d768cbd89a` 加入 `Satellite.hpp`）的做法在切片 2 移除/改经适配；上游所需访问器单独小 PR 或适配层自算。
- **跨平台中性化**：去 `ohos` 前缀/函数名/文件名；去硬编码中文事件标题（返回结构化 target/satellite/时间/几何，由 UI i18n 生成）；`STELLARIUM_OHOS_OFFLINE` 改为显式参数/元数据；schema/source 中性名读侧兼容旧 `ohos-occultation-forecast-v1`/`ohos-sgp4`（用户目录已有数据）。
- **上游贡献拆分**：① 平台无关卫星凌掩核心 + 独立单测（输入 TLE，无 Qt GUI/插件依赖）；② 外部预报导入/本地重算；③ 月掩星/小行星本机预测器；上游包装（核心模块 + 桌面 GUI/可选插件）另 PR；避免混入 ArkUI/OHOS CLI/资源引导/中文硬编码；GPLv2 头、风格、Qt 版本兼容、上游测试框架按上游要求。
- **若选薄插件**：`plugins/Occultation/` 仅含 `StelPluginInterface`/`StelPluginInfo`/无头 `StelModule` 与命令转发；`CMakeLists.txt` `ADD_PLUGIN(Occultation 1)`、`src/CMakeLists.txt`/`StelApp.cpp` 静态注册、`labels.ets` 的 `pluginZh/pluginConciseSummary/pluginCategoryFor/pluginFeatureRoute`（需扩展路由到 astro page/tab）、`test-ohos-plugin-center-routes.mjs`、`CLI.md`、i18n；明确插件未加载时 Hub 入口状态（`ensurePluginLoaded('Occultation')` 或核心命令兜底，避免两套真相）。当前不创建。

### 4.3 线程与状态

- 前台交互与计算不阻塞主线程：长任务（日月食分片、卫星扫描、本机掩星预报）使用原生分片/轮询与 `requestLongRunning`（进度/取消/序列号防串台）；离开页面取消请求；控制器持计时器；store 不持计时/NAPI。
- 状态变更只由控制器/命令处理；UI 组件经 `@ObjectLink`/`@Prop`（V1，不混 V2）；不把 GCJ-02 写回 store/事件。
- 缓存键：日月食沿用按月分片缓存；卫星扫描按（站点+参数+TLE 版本）；本机预报按（站点+坐标+筛选参数+数据包/星表版本）；地图/详情按需加载，LRU 上限 50 MB。
- 宿主 `MainWindowNativeNode.ets` 不新增特性代码/私有方法簇；新代码按归属进 `panels/**`、`state/*Store.ets`、`capability/*Controller.ets`、`common/derive/*.ets`、`bridge/ohos/*Port.ets`；`@Builder` 不传入子组件；`.id()` anchors 迁移保持兼容并跑 `check-ohos-ui-contract.mjs`。

### 4.4 关键数据流

**日月食（保持）：** `AstroCalcController` 按月分片 `getEclipses` → `AstroStore.eclipseData` → tab 7 `AstroEclipseTransit` 复用 `CalendarEclipseItemCard`/详情；详情 `ensureEclipseMap` 请求 `getSolarEclipseMap`/`getLunarEclipseMap` 缓存；`CalendarEclipseMapCard`/`CalendarEclipsePetalModal` 展示；统一事件查看 `executeOccultationView` 按最佳点/本地/月食规则跳转（统一时间过渡：>10 天先收缩到目标前 10 天再原生高速推进，3~10 天按实际天数，<3 天逐帧缓动；再选目标/FOV 并暂停）。

**空间站凌掩（已落地，切片 1/2 整理）：** tab 10 `AstroSatelliteTransits` → `loadSatelliteTransits` → `getSatelliteTransits`（原生核心 `SatelliteTransitEngine`，从本地 TLE 目录/导入与 OEM 缓存/用户导入取数，OEM 优先/TLE 回退 → 走廊/本地量/天球方向）→ 列表沉浸式卡片 → 详情 `OccultationTransitDiagram` + `OccultationMapPreview` → 全屏 `CalendarEclipsePetalModal` 通用覆盖物；本地重算 `computeSatelliteTransitLocal`；跳转保持当前点或走廊点（`gotoOccultationEvent`）；不新增网络。

**掩星计算（目标）：** tab 11 `AstroOccultationCalc` → 类型切换（月掩星/小行星掩星）→ 「计算预报」/取消/进度 → 原生 `OccultationPredictor`（月掩星：星表条带索引 + ELP82 + 站点视差；小行星：数据包 + 受摄传播 + 全天星索引 + 带形/站点条件）→ 结果写入独立 store 并缓存 → 列表/详情/地图；`computeLocalOccultation…`（单事件站点重算）；跳转（恒星/月球/事件时刻）；筛选弹窗含「外部预报（可选）」导入/对照，来源徽标区分 `本机计算` vs `外部预报`；外部事件保留 `computeOccultationForecastLocal` 站点重算。

**地图/详情：** 事件服务统一 `OccultationEvent` → `occultationMap.ets` 派生覆盖物（WGS84）→ 地图组件按底图坐标系转换（大陆 GCJ-02，其它按官方/实测）；点选地图反算 WGS84 调本地重算，不自动改全局观测点；反经线环经 `splitOccultationRingAtDateline` 裁剪闭合。

**启动/恢复/后台：** 启动/回前台检查缓存/数据版本，过期则前台补偿计算（不阻塞首屏）；订阅/提醒/围栏/卡片消费事件索引与快照（切片 6，原 D/E 步骤）；后台 `WorkScheduler` 仅做数据下载/校验/标记，不初始化 Qt/不生成完整路径（尚未接入）。

---

## 5. 计算引擎

### 5.1 时间、坐标与观测者基准

- **WGS84 唯一基准**：`a=6378137.0 m`、`f=1/298.257223563`、`e²=f(2-f)`；地面路径默认 `h=0` 并标 `pathHeightDatum:"WGS84-ellipsoid"`；本地食相/观测点用 `StelLocation.altitude`（MSL 近似，标 `heightDatum:"MSL"`；高原/精密掠掩提示米级差异，EGM96/DEM 为 V2）。
- ECEF/ENU 转换沿用项目既有公式与工具（`observerGeocentricKm`、`siteBasis`）；测地距离用 WGS84 Vincenty；站点横/纵偏移用 WGS84 子午圈/卯酉圈曲率半径。
- **时间**：UI/深链/日程用 UTC 瞬时 + IANA 时区；事件 JSON 同时给 `jdUTC`/`unixMs`/`timeZone`；星历用 TT/TDB，复用 Stellarium `core->computeDeltaT`；记录 `deltaTSeconds`/`deltaTSource`；跨时区列表/弹窗按相应时区显示并支持 UTC 切换。
- **视位置一致性**：太阳/月球/行星用 Stellarium 视位置（光行时、周年光行差、章动、岁差）；恒星 J2000/ICRS → 自行（按目录/索引可用数据）→ 岁差/章动 → 周年光行差（视差按需），与月球/小行星采用同一参考架与时间尺度，避免相对角距系统性偏差；小行星按距离迭代光行时；折射默认几何位置，目标高度 <5° 标注折射影响，显示高度可注重视高度；卫星 TEME 经 IAU-2000B 章动 + 分点差 EqEq 转到平赤道/平春分点 of date 与核心历表比较。
- **观测者**：事件列表/地图点选使用明确站点（WGS84 经纬度/海拔）；卫星/掩星计算始终针对给定站点顶心几何，不复用全局 `getAltAz()` 缓存；事件几何可全球生成，站点接触/可见性按需重算。

### 5.2 日食

#### 5.2.1 复用现有实现（已落地）

- `calcSolarEclipseBessel()`、`calcBesselParameters(penumbra)`、`calcSolarEclipseData(JD,...)`、`SolarEclipseComputer::generateEclipseMap(JDMid)`。
- `getEclipses` 已有局部 C1/C4、最大食、日出日落裁剪、中心食起止；按月分片 `OhosEclipseJob` 与 `AstroCalcController` 缓存；`getSolarEclipseMap`（144×72 网格 + `centralPath`/南北界/最大食点）与 `getLunarEclipseMap`（`subLunarPoints`）已桥接；`CalendarEclipseMapCard`/`CalendarEclipsePetalModal` 已渲染与点选本地食况。**不重写 Bessel 算法或地图 UI。**
- 统一事件层已通过 `occultationEventFromEclipse` 等适配 `EclipseItem`/`CalendarEclipseMapData`。

#### 5.2.2 路径生成

1. 以朔时刻为初值，`getJDofMinimumDistance` 迭代最大食；
2. 最大食前后固定步长采样（30–60 s，高速/远日段加密）；
3. 每时刻 Bessel 参数求中心线/南北界/本影轮廓，地球椭球求交，处理日出/日落端点；
4. 经度归一化并跨 180° 拆分，极点裁剪；
5. Douglas–Peucker 简化（0.5–1 km），保留端点/最大曲率点，每多边形 ≤约 2,000 顶点；
6. 缓存键 `eventId + revision + simplifyTolerance`，数据/星历变化失效。

#### 5.2.3 局部食相

对站点 `(φ,λ,h)` 在 Bessel 基本平面：

```text
θ = μ + λ
ξ = ρc sinθ
η = ρs cos d - ρc sin d cosθ
ζ = ρs sin d + ρc cos d cosθ
u = X - ξ, v = Y - η
L1' = L1 - ζ tan f1
L2' = L2 - ζ tan f2
```

接触条件 `u²+v²=L'²`；外切/偏食用 `L1'`，内切/全食/环食用 `L2'`；迭代求 C1–C4，接触时刻太阳低于地平线时裁剪到日出/日落并替换标签。输出 C1–C4、最大食时刻、食分、遮蔽率、太阳高度/方位、持续时间、距中心线/带内/带宽、月缘/ΔT 提示。

#### 5.2.4 精度与限制

平均月缘下路径边缘/接触时刻误差数百米～公里级；V1 标“平均月缘”，V2 可选 LRO/实测月缘；ΔT 对远未来经度/时刻有影响，事件带 `deltaTUncertaintySeconds` 并在远期提示“路径可能偏移”；`generateEclipseMap` 计算量大，列表不逐条调用，仅详情/地图按需。

### 5.3 月掩星与掠掩（本机预报 V1 计划）

#### 5.3.1 两类“带”与地图语义

- **总掩可见区**：月球在地平线上、目标经过月面后方；可见范围是约半个地球，地图显示月球可见半球/夜半球、目标高度，**不画全球窄中心线**。
- **掠掩带**：目标从月缘掠过，仅北/南界限附近约 2–3 km 可见多次接触，依赖月缘地形；地图画窄带 + 界限（V2）；V1 仅对站点近掠候选标注“平均月缘需边缘地形确认”。
- 月面照亮/月相影响背景：暗缘掩星更易观测但需注意月面亮度；白天亮星掩星可观测但提示强月光/日光影响。

#### 5.3.2 几何

设目标视方向 `s(t)`、月球中心视方向 `m(t)`、月球视半径 `R_m/Δ`（平均月半径 1737.4 km）：

```text
ρ(t) = arccos(s(t)·m(t))
接触：ρ(t) = R_m/Δ + limb(PA, libration)
```

`limb(PA)` 为相对平均月缘的偏移（V1=0，平均边缘；V2 Watts/LOLA 表）。总掩求 `ρ(t)` 进入/离开圆盘的 D/R；掠掩求与边缘相切的多重 D/R/剖面（V2）。南北界限为地球表面“路径与月缘相切”的轨迹（V2 精确）。

#### 5.3.3 本机计算流程（V1）

1. **月球历表采样**：`buildTargetEphemeris(core, earth, "moon", ...)` / ELP2000-82B，亚日步长采样 + 插值；月球视半径随地心距变化；同时求照亮比例/盈亏。
2. **候选恒星检索**：按时间逐段沿月球地心视轨迹，在运行时 `StarCatalogIndex` lunar 视图（黄道带筛选）中检索安全范围（月球视半径 + 最大视差 + 余量 ≈ ±1.3°，按轨道/赤道分桶）内的恒星；恒星视位置含自行/岁差/章动/光行差。
3. **站点相对几何**：粗扫 + 黄金分割/抛物线求 `sep(t)=angle(topocentricMoon(t), starApparent(t))` 最小角距与时刻 `t_min`；`R_moon(t)` 为视半径。
4. **事件判定/接触**：`sep_min < R_moon` → 掩星，二分/Newton 求 D/R 根到 0.01 s；`sep_min ≈ R_moon` 容差内 → 「近掠候选」（平均月缘下需边缘地形确认）。输出 D/R、持续时间、最小角距、接触位置角 PA、月尖角 CA、月相照亮/盈亏、天平动参数（如低成本则 V1 提供，否则 V2 与月面图一起）。
5. **本地可见性/筛选**：事件中点目标高度、月球高度/方位、太阳高度、日月角距 Elon、月光照亮比例；按星等上限、最低高度、太阳高度上限、仅本地可见等过滤。
6. **月掩行星（V2）**：同一几何把目标换成行星视位置（复用 `buildTargetEphemeris`）。
7. **精度与限制**：V1 平均月缘，中心掩对中心区接触误差小，掠掩可达秒/公里级；UI 标「平均月缘」；暗星/高自行/双星按星表索引能力标注；V2 Gaia DR3 子集。

#### 5.3.4 数据/索引与外部预报

- 数据索引与构建见 §7.2；结果结构见 §6.1。
- **外部预报（可选对照）**：IOTA/ILOC/Occult4 标准化 JSON 导入保留在筛选弹窗内「外部预报（可选）」，保留来源/版本/许可/署名与站点重算；与本机事件合并时带来源徽标（`本机计算` / `外部预报: ...`），去重按 ID/时间/目标；空状态/主按钮不再提导入。

### 5.4 小行星掩星（本机预报 V1 计划）

#### 5.4.1 输入与数据包

- **恒星**：Gaia/Hipparcos 位置、自行（若索引可得）、星等、编号；误差/视差在 V2 Gaia DR3 子集完善。
- **小行星数据包**：编号/名称、类型（主带/NEA/TNO/双星标记）、H/G、等效直径 `diameterKm` + `diameterSigmaKm`（来源/未知标记）、历元状态向量或根数、可选轨道协方差/横向 σ 或残差、版本/覆盖窗/来源/许可/署名/sha256。V1 建议先覆盖约 200～500 颗大/亮主带小行星与亮 NEA；不随包全量 MPCORB。
- **外部预报（可选）**：IOTA/ISDA/LuckyStar 等作为筛选弹窗内可选对照/补充，保留来源；不伪造成本机计算。

#### 5.4.2 本机计算流程（V1）

1. **轨道传播**：从数据包状态/根数出发，端侧受摄数值积分（太阳 + 主要行星，取自 Stellarium 行星星历；RK4/DOP853，步长按天/按需插值并缓存分段状态/速度）；与 JPL Horizons 检查点对比验证；超出数据窗口/历元过旧降置信度或仅粗筛。
2. **视位置与亮度**：地心视位置（光行时迭代、周年光行差、岁差章动）→ 视 RA/Dec、地心距 AU、每小时 RA/Dec 变化率、视差；H/G 相位模型给视星等；等效直径/距离给角直径；计算星等下降 `Δm ≈ -2.5 log10(1 + 10^(-0.4(m_ast - m_star)))`（说明合成/几何近似）。
3. **星候选搜索**：运行时 `StarCatalogIndex` 全天视图（`sky`，|mag|≤11；按 RA/Dec 排序/分桶）；小行星视轨迹分段采样，查询 `R_search = 角半径 + 轨道误差余量 + 安全边` 内恒星；细化最小角距时刻；`|sep_min| < R_ast(t_geo) + 误差余量` 生成候选事件。
4. **掩食带三维求交**：恒星无穷远平行光，掩食轴为过小行星中心沿恒星方向（反向）的直线；`t` 时刻半径=物理等效半径的圆柱与 WGS84 椭球求交：求轴-椭球交线/切点随时间 → **中心线**；两侧边缘 → **北界/南界**（低高度/极区自然拉长）；输出经纬度序列、UT、目标高度/方位、太阳高度，跨反经线裁剪闭合、简化；带宽随投影/距离/高度变化。数据有可靠 σ 时按 σ 扩展不确定区；无 σ 不画概率区、不造假 Rank/百分比。
5. **站点条件/本地接触**：站点距中心线/带内判断（复用 `assessBand`/折线距离）；对带内/筛选距离内事件，在 `t_geo` 附近求站点顶心 `sep_site(t)=R_ast(t)` 根得 D/R、持续时间/弦长、最小角距、目标高度、太阳高度；带外标注「距中心线 X km」；有 σ 时按横迹高斯给概率（并标注为不确定度估计），否则仅置信度等级 + 数据包历元年龄。
6. **筛选/排序**：星等、星等下降、最短时长、最小直径、站点距带、目标/太阳高度、时间范围（§5.7）；按时间排序。
7. **限制**：形状为等效圆，双星/卫星/环不建模；轨道误差随时间增长，事件前需更新数据包复核并提示历元年龄；月球/太阳/行星掩星不在 V1 小行星搜索内（另设类别后续）。

#### 5.4.3 带形与置信度

- 标称带宽度≈投影直径但严格三维求交；不确定区=横向 σ 扩展（UI 半透明填充 + 实线描边，标“概率区，不是保证可见”）；无 σ 不生成伪不确定带。
- 置信度 `high|medium|low|stale` 综合轨道包历元年龄、数据窗口、数据误差（若有）、高度/太阳高度条件；`stale` 不用于推荐/可靠提醒。

### 5.5 空间站/人造卫星凌日与凌月（已落地）

#### 5.5.1 数据与传播

- 本地 TLE 目录/导入（3LE/2LE/OMM 解析/来源配置/快照）与 CCSDS OEM（官方在线缓存/用户导入，`StationOemEphemeris`）经 `Satellites` 插件提供；`SatContext` 由适配层经 `propagateTeme` 优先使用 OEM 五次 Hermite（`EME2000→TEME`），窗口外回退 `gSatTEME`（SGP4）传播得到 TEME 位置/速度（km, km/s）；核心仅接收中立 `SatelliteInput`/`SatelliteOemInfo` 与 `oemCoversJd` 回调，不 include 插件头文件。
- **TEME→MOD**：用 IAU-2000B 章动与分点差 EqEq 构造 `N * zrotation(EqEq)` 矩阵，转到平赤道/平春分点 of date 后再与太阳系星历、站点几何比较（与现有 `StelOhosOccultationEngine` 实现一致；独立测试验证）。
- 目标太阳/月球/水星/金星/火星/木星/土星：目标历表共享缓存，按目标类型设置采样步长（月球 600s、太阳 900s、行星 3600s，区间前后余量）；对任意站点计算站心方向，不用 `gSatWrapper::getAltAz()` 全局站点缓存。
- 卫星角半径 `θ_sat=asin(R_sat/d)`，目标角半径 `θ_target` 由视距离/半径给出；凌条件 `sep(t) < θ_target + θ_sat`；中心线为最小化 `sep(t)=0`（数值/根求解）。

#### 5.5.2 走廊生成（已实现）

1. 沿轨采样：中心线约每 30 s 采样；对每个关键沿轨时刻求最近接近/`min sep` 条件，用黄金分割细化最近点与最近时刻；
2. 垂直轨迹方向参数化地面偏移 `x`：求 `min sep = θ_target + θ_sat` 的左右边界（约 21 个关键点求南北界后插值），连接得中心线/南北界多边形，跨 180° 用 `splitOccultationRingAtDateline` 裁剪闭合；
3. 带宽随站星距离/高度变化，三维几何求出，不用近似公式作为最终几何；
4. 观测点本地量（与天文通/桌面逻辑一致）：最小角距、目标/卫星高度方位、距离/速度、实际见凌时长、`localVisible`；搜索半径内未穿视面的近旁事件仍保留（`durationSec:0`），给最近走廊点 `bestPoint` 与 `nearestDistanceKm`；
5. 天球切面方向：观测点最近时刻以目标切面东/北基计算 `skyOffsetPositionAngleDeg`（目标→卫星偏移 PA）与 `skyTrackPositionAngleDeg`（卫星相对目标视运动 PA，中心差分 0.5s），均自天球北起向东量 0–360°，`skyDirectionSource:"computed"`；无方向字段的旧事件回退统一朝向。

#### 5.5.3 卫星尺寸与可见性

| 卫星 | NORAD ID | 典型角直径/尺寸 | 说明 |
| --- | ---: | ---: | --- |
| ISS | 25544 | ~40–70″ | 含太阳翼，保守包围尺寸 109 m 量级 |
| 中国空间站（CSS） | 48274 | ~10–30″ | 构型变化，保守尺寸 50 m 量级 |
| Hubble | 20580 | ~5–7″ | 细长镜筒，姿态影响（13 m 量级） |
| BlueWalker 3 | 53807 | 较小 | 8 m 量级相控阵；其他卫星按 RCS/stdMag/尺寸估算 |
| 其他大型卫星 | 目录 | 按 RCS/尺寸估算 | 无尺寸数据时不生成伪带（进入 `skippedSatellites`/`skippedNoSizeCount`） |

- 角直径阈值：目视/双筒至少 ~5″，望远镜 1–2″；默认只显示值得规划的事件，可调阈值/最小角直径。
- 凌月：计算卫星地影/半影（剪影/受照状态），提示月面亮度可能淹没亮点；凌日：卫星恒为暗剪影，必须太阳安全警告；凌行星：按行星颜色/筛选 `planet` 处理，跳转可用行星目标。

#### 5.5.4 TLE 年龄与精度

- SGP4 简化模型 + 低轨阻力：几天沿轨误差可达数十公里；事件前数小时中心线约 100 m 级、时间零点几秒级；UI 必须显示 TLE 历元/年龄、数据获取时间、置信度（high≤2d、medium≤7d、low≤14d、stale>14d）与“事件前重新更新并复核”。
- 规则：>7 天低置信度；>14 天停止可靠提醒/只留参考；已接入 CSS/ISS 官方及用户导入 CCSDS OEM：事件/接触时刻在 OEM 有效窗口内优先 OEM（高精度、`confidence:high`），跨边界为 `hybrid`（`medium`），窗口外或其他卫星回退 TLE/SGP4 并保留 TLE 年龄置信度；不伪造 OEM 来源；精度继续细化需更新 TLE 或导入 OEM。

#### 5.5.5 搜索参数（已落地）

- 卫星多选：CSS 48274 / ISS 25544 / 哈勃 20580 / BlueWalker 3 53807 / 自定义 NORAD（本地 TLE）；目标多选：太阳/月亮/水星/金星/火星/木星/土星；可见半径默认 50 km：1–10 km（步长 1）、10–130 km（步长 20：30/50/70/90/110/130）、200/300/500 km；天数 1/3/7/15 天；高度角滑条 0–60°（不限=0）；本地可见性；参数在居中深色弹窗筛选器草稿编辑（取消丢弃、确定应用并重扫）。

### 5.6 行星凌日与月食

- **行星凌日**：复用 `getPlanetaryTransits`；原生补充目标/遮掩体视直径（角秒）与天球切面 `skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg`（`ohosPlanetaryTransitSkyDirection`，食甚时刻太阳切面东/北基）；列表使用沉浸式飞掠示意图（太阳圆盘 + 水星/金星轨迹，状态徽章「当前位置可见/当前地点不可见」，食分/距日/时长、C1·食甚·C4），点击 `jumpToJdSmooth`；留在 tab 7。
- **月食**：复用 `getEclipses` 月食部分、既有食域地图；保持当前观测点语义；留在 tab 7。
- 两者无窄带；地图显示昼/夜半球/可见区，不画中心线/带；非地球观测点遮蔽/卫星食/内行星凌日列表保留 tab 7。

### 5.7 本地可见性与筛选语义

**硬性筛选（按类型，保留“不伪造”原则）：**

| 类型 | 筛选字段（V1/已落地） | 说明 |
| --- | --- | --- |
| 月掩星（本机 V1） | 时间范围（7/30/90 天默认 30）；极限星等 6–11（默认建议 9.0/10.0，待确认）；最低目标高度 0/10/20/30/45°（默认 10°）；太阳高度上限 ≤−12°/−6°/0°/不限（默认 −6°）；仅本地可见/包含近旁 | 平均月缘标注；掠掩候选单独提示；月相反馈 |
| 小行星掩星（本机 V1） | 时间范围；极限星等 8–12°；站点距带中心 100/300/500 km（默认 300）；最短持续时间 ≥0/1/2/5 s；最小直径 ≥10/20/50/100 km；最小星等下降 ≥0.2/0.5/1.0 mag；编号/名称过滤；最低目标高度；太阳高度上限；仅本地可见/包含带外 | 无 σ 不显示概率/Rank；数据包历元/年龄/覆盖窗提示 |
| 空间站凌掩（已落地） | 卫星/目标多选、自定义 TLE、可见半径挡位（默认 50 km）、天数 1/3/7/15、最低目标高度 0–60°、本地可见开关、最小角直径（CLI/可选）；已应用设置持久化到 Preferences（`stellarium_satellite_transit_settings`），重启恢复并自动重扫 | 近旁事件（`durationSec:0`）保留并显示；轨道来源（OEM/TLE/混合）/置信度 |
| 日月食/行星凌日（已落地） | 现有日期/类型/食分/本地可见筛选、非地球模式 | 不回归 |

- **本地可见性因素**：目标高度、太阳高度、月光/月相、卫星地影/受照、持续时间/食分/星等下降/带宽/距中心线/带内/不确定区、数据年龄/置信度、地形/折射（低空提示）。
- **排序评分（可选，不替代硬性筛选）**：`score = w_v·visibilityScore + w_p·proximityScore + w_d·durationScore + w_c·confidenceScore + w_r·rarityScore`；硬条件不满足直接标“不可见/不建议”，不靠评分掩盖；无可靠误差不生成伪概率/Rank。

### 5.8 精度与置信度

| 事件 | 时间精度（典型） | 路径/位置精度 | 主要误差源 | UI 表达 |
| --- | --- | --- | --- | --- |
| 日食 | 接触 ±1 s 量级 | 路径边缘 ±0.5–2 km | ΔT、月缘、地形 | “平均月缘/路径可能偏移” |
| 月掩星（本机 V1） | 中心掩 D/R 亚秒～1 s 级；掠掩秒级 | 掠掩带 V2 ±0.5–1 km 级 | 星位/自行、ELP82 截断、平均月缘 | “平均月缘”；掠掩候选需边缘地形 |
| 小行星掩星（本机 V1） | 视数据包轨道精度 ±1–10 s 级 | 0.1–2 个带宽度 | 轨道历元/误差、星位、等效圆形状 | 数据包历元/年龄、置信度；σ 存在时不确定区/概率；无 σ 不显示 Rank/百分比 |
| 卫星凌日/凌月 | 事件前数小时 <1 s 级 | 数小时 ~100 m 级；数天 km 级 | OEM 有效期、TLE 年龄/置信度、姿态/尺寸 | 轨道来源/置信度、事件前复核 |
| 行星凌日/月食 | 秒级 | 全球可见/无窄带 | 星历 | 高 |
| 外部外部预报 | 取决于源 | 取决于源/协方差 | 源数据/算法 | 来源/版本/许可/rank 原样标注，与本机事件区分 |

置信度枚举：`high | medium | low | stale`；`stale` 不用于推荐或可靠提醒，仅保留参考。数据源格式/版本/历元/许可/署名可在详情“数据来源”展开。

### 5.9 性能预算（原型后校准）

| 操作 | 目标 | 备注 |
| --- | --- | --- |
| 事件列表（缓存 100 条） | <100 ms | 不生成完整几何 |
| 日食完整路径 | <2 s（中端机） | 后台线程，按需，缓存 |
| 单站点局部食相 | <100 ms | 复用 Bessel 参数 |
| 卫星走廊（单卫星/单事件） | <500 ms（扫描受 5s 上限/limit 约束） | 数值采样+根求解；缓存 |
| 月掩星本机预报（30 天、单站、星等≤10） | 中端机 ≤2–3 s | 后台分片进度/取消；预采样月球历表后单候选微秒～毫秒级 |
| 小行星掩星本机预报（30 天、约 300 目标） | 中端机 ≤3–5 s | 传播预计算+候选检索；按数据包规模调整 |
| 单事件站点重算 | <50 ms | 月掩/小行星/卫星 |
| 小行星带形/地图几何（单事件） | <200 ms | 缓存/LRU |
| 地图覆盖物创建/更新 | <150 ms | 简化几何，批量，不逐帧重建 |
| 星表索引内存 | 共享不可变记录存储 + lunar/sky 索引视图；运行时从随包 `.cat` 构建 | 旧 bin 版约 28 MB 包体已移除；运行时峰值与构建耗时由真机基准记录 |
| 内存（事件+几何缓存） | <50 MB | LRU 上限；限制顶点/事件数 |
| 卡片快照读取 | <50 ms | 不初始化 Qt |

---

## 6. 数据模型与存储

### 6.1 统一事件模型与类型

当前 ArkTS 统一视图（`common/derive/occultationEvents.ets`）：

```ts
export type OccultationEventKind =
  'solar-eclipse' | 'lunar-eclipse' | 'planetary-transit' |
  'satellite-solar-transit' | 'satellite-lunar-transit' | 'satellite-planet-transit' |
  'lunar-occultation' | 'asteroid-occultation';
```

`OccultationEvent` 包含 `id/kind/subtype/title/jdUtc/observerPlanet/target/occulter/localVisible/magnitude/localMagnitude/localMax/localAltitude/bestPoint/geometryAvailable/geometry/bands/angularDiameterArcsec/durationSec/tleAgeDays/rank/uncertaintyKm/dropMag/satelliteId/supportsLocalRecompute/source/revision/confidence/legacyKind/legacyJd`；来源含 `provider/product/version/license/attribution`。新增事件类型（本机预测）继续以可选字段扩展，不改既有字段语义。

**目标边界模型（规范基线，实现可按需裁剪并保持字段兼容）：**

```ts
export interface OccultationBand {
  kind: OccultationEventKind
  polygons?: GeoPolygon[]            // 标称带（月掩星总掩可无）
  centerline?: GeoPoint[]
  northLimit?: GeoPoint[]
  southLimit?: GeoPoint[]
  uncertaintyPolygons?: GeoPolygon[]
  visibleRegion?: GeoPolygon         // 月掩/食的可见半球/昼夜
  widthKm?: number
  lengthKm?: number
  directionDeg?: number
  pathHeightDatum: 'WGS84-ellipsoid' | 'MSL'
  simplifiedToleranceM: number
}
// LocalCircumstances：站点、时区、带内/不确定区、距中心线、side、
// contacts（C1–C4/D/R/ingress-max-egress、alt/az/sunAlt/moonAlt）、
// maxJdUTC、durationSec、magnitude、obscuration、minSeparationArcsec、
// 目标/卫星角直径、卫星距离/受照、visible/reason、qualityStars、warnings。
```

**本机掩星预报请求/结果（切片 3/4 计划；命名实现时定稿）：**

```ts
export interface LocalOccultationPredictionRequest {
  kind: 'lunar-occultation' | 'asteroid-occultation'
  latitude: number; longitude: number; altitudeM?: number
  fromJd: number; toJd: number
  magLimit: number; minAltitudeDeg: number; maxSunAltitudeDeg: number
  // 小行星筛选
  maxDistanceKm?: number; minDurationSec?: number
  minDiameterKm?: number; minDropMag?: number; objectQuery?: string
}

export interface LocalOccultationPredictionItem {
  id: string
  kind: 'lunar-occultation' | 'asteroid-occultation'
  source: 'local' | 'external-import'
  jd: number
  target: { id?: string; name?: string; raDeg: number; decDeg: number; mag?: number }
  occulter: { id?: string; name?: string; diameterKm?: number; angularDiameterArcsec?: number;
    mag?: number; distanceAu?: number }
  durationSec?: number; dropMag?: number; maxDurationSec?: number
  bandWidthKm?: number; uncertaintyKm?: number
  targetAltitudeDeg?: number; sunAltitudeDeg?: number; moonAltitudeDeg?: number
  moonIllumination?: number; separationArcsec?: number
  ingressJd?: number; egressJd?: number; localDurationSec?: number
  contactPaDeg?: number; cuspAngleDeg?: number
  distanceToCenterKm?: number; inBand?: boolean
  centralPath?: number[][]; northLimit?: number[][]; southLimit?: number[][]
  uncertaintyPolygon?: number[][]
  confidence?: 'high' | 'medium' | 'low' | 'stale'
  dataEpoch?: string; note?: string
}
```

- 外部预报 JSON `OccultationForecastItem` 继续保留 `supportsLocalRecompute`、`targetRaDeg/targetDecDeg/targetMag`、`durationSec/dropMag/rank/uncertaintyKm/widthKm/occulterDiameterKm/occulterDistanceAu/occulterRaDeg/occulterDecDeg/occulterRaRateDegPerHour/occulterDecRateDegPerHour`、`centralPath/northLimit/southLimit/grazeNorth/grazeSouth/uncertaintyPolygon/bestPoint/note` 等字段；`computeOccultationForecastLocal` 输出 `limitedData`/`localRecompute`/`supportsLocalRecompute` 与本地接触字段，数据不足只给可见性/带位置，不伪造接触。
- 卫星事件字段沿用 `getSatelliteTransits` 输出（见 §14/§附录 A）；行星凌日字段见 §5.6。
- 数据包/索引元数据（顶层 JSON/二进制头）：`schemaVersion`、`kind`、`generatedAt`、`source/provider/product/version/license/attribution`、`epoch`、`coverageFromJd/toJd`、`magLimit`、`count`、`sha256`、`notes`。

### 6.2 事件 ID 与版本

- 稳定 ID（见 §3.2）；`revision` 为几何/数据版本哈希；TLE/预报/星历/OEM/数据包变化改变 `revision`（OEM 为 `oem-<validUntil>|geom-1`，TLE 为 `tle-<epoch>|geom-1`），ID 不变。
- 提醒/日历/围栏/卡片绑定 ID，更新按 ID 替换不重复；本机事件 ID 标记 `generation:"local"` 与数据包/星表版本（`source`）。

### 6.3 存储

| 数据 | 位置 | 说明 |
| --- | --- | --- |
| 事件索引/订阅/提醒映射 | RDB（`@ohos.data.relationalStore`，计划）或现有 store/Preferences 过渡 | 可查询/事务；小字段 |
| 带形/中心线几何 | 应用沙箱 JSON（可 gzip）或内存缓存 | 按 `eventId/revision` 命名；LRU ≤50 MB |
| 数据源清单/数据包元数据 | `occultation/manifest.json`、`data/ohos/occultation/*.json` | provider/version/sha256/license/validUntil/coverage |
| 掩星预报索引 | 运行时 `StarCatalogIndex.lunarOrder()` | 从随包 hip_gaia3 `.cat` 构建的黄道带恒星视图（无预构建 bin） |
| 小行星掩星数据包 | `data/ohos/occultation/asteroid-pack-v1.*`（计划） | 精选小天体状态/直径/不确定度/来源 |
| 本机预报缓存 | 内存/用户目录 `occultation-local-predictions.json`（计划） | 以站点+坐标+参数+数据版本为键；不联网 |
| 外部预报库 | `<userDir>/occultation-forecasts.json`（已有） | `ohos-occultation-forecast-v1`（兼容读取）；可选对照 |
| TLE/卫星原始文件 | 卫星目录/用户目录（已有） | 随包快照 + 用户导入 + 镜像更新；保留最近 2 版 |
| 卡片快照 | Preferences（现有 `sky_instrument_card` 同库/新键） | 轻量字段，无几何 |
| UI 偏好 | Preferences | 图层、筛选、地图主题、上次站点、本机预报参数草稿/已应用 |

- 原子写入（临时文件→fsync/rename），失败保留旧版；保留策略：过去事件 +7 天删除；卫星 14 天；日食/小行星/月掩 90 天；几何 LRU ≤50 MB；版本变化/站点/时区/系统时间/订阅变化使相关缓存失效。
- 不把精确位置写入日志；CLI 仅返回用户显式请求的站点/参数。

### 6.4 时间与显示字段

- `greatestJdUTC`/`jd` 为 UTC JD；`unixMs` 用于日历/提醒；`timeZone` 为展示时区（列表跟随当前观测点，地图弹窗用该点/事件时区，支持 UTC 切换）。
- `dataAgeSeconds` = `now - source.fetchedAt`；小行星另给数据包历元年龄 `dataEpochAgeDays`；卫星给 TLE 年龄；月掩给索引/历表版本。`confidence` 综合数据年龄/TLE 年龄/数据包误差/源 Rank（若有）等，不用单一字段冒充精度。

---

## 7. 数据获取与许可

### 7.1 人造天体：TLE/GP 数据

- **命名**：NORAD 为历史称谓；当前由美国太空军第 18 太空防御中队（18 SDS）维护编目与 TLE/GP；UI 可保留“NORAD ID”，数据说明写“18 SDS / US Space Force”；GP 为现代总称，OMM 为 XML/JSON 形式。
- **来源**：CelesTrak GP（公开 HTTPS，官方要求更新不超过每 2 小时、避免高频轮询/流量限制）、Space-Track（账号+使用协议，商业再分发受限，不把账号写客户端）、卫星插件随包 `satellites.json`（构建快照，显示历元/年龄/哈希）、用户导入 3LE/2LE/OMM（记录来源/校验，不静默替换）。
- **自建镜像（已解决）**：CelesTrak TLE 已通过自建镜像站点镜像；客户端/构建期优先从镜像获取版本化 TLE 清单，保留 CelesTrak / 18 SDS / US Space Force 署名、历元、SHA-256、失败回退、来源页展示，并在 `NETWORK-INVENTORY.md`/`data/ohos/network-sources.json` 登记地址与出站字段。
- **更新/回退**：空间站/大型卫星 6–24 小时一次足够，事件前 24 小时再更新；离线随包 TLE 必须带历元，超过 `valid_epoch_age` 显示过期，凌日提醒过期停止；失败/清单签名/解析失败保留旧快照并标“更新失败，使用 X 小时前数据”；不把下载日期伪装为 TLE 历元。
- **许可与工程**：商用前确认 CelesTrak/Space-Track 条款；更稳妥模式为服务端取原始数据→派生事件/走廊→客户端下载派生结果，或获书面许可分发原始 TLE；本地 SGP4 场景随包少量 TLE + 署名/条款或用户导入；记录 provider/product/version/fetchedAt/epoch/sha256/license/attribution。

### 7.2 掩星本机预报数据（核心）

#### 7.2.1 星表与月球历表

- **随包星表基础**：`stars/hip_gaia3/stars_0..4` 5 档星等 −2～12、合计约 229 万条（`defaultStarsConfig.json`）；`Star.hpp` 部分类型带自行/视差，编译渲染星表暗星档位未必保存自行/误差；原型阶段确认字段与历元（`STAR_CATALOG_JDEPOCH 2457389.0`）。
- **运行时星表索引**（`StarCatalogIndex`：从随包 `stars/hip_gaia3/defaultStarsConfig.json` + 已启用 `.cat` 构建共享记录存储，提供 lunar 黄道带视图与 sky 全天视图；不再生成或分发 `lunar-stars-v1.bin`/`sky-stars-v1.bin`）：
  - 选取黄纬 `|β| ≤ 7.5°` 黄道带（月球赤纬 ±28.7° + 视差覆盖范围）；星等上限与 UI 最高档一致（建议 11.0 或 12.0）；字段为 ICRS/星表历元方位、自行（若有）、视星等、星表编号（HIP/Gaia DR3/TYC 可获取者）、标志位；按黄经分桶索引；
  - 预计约 13% 天空、到 12 等约 30 万颗、12–16 字节/条 ≈ 4–5 MB（原型后定稿）；
  - 运行时读取随包 `stars/hip_gaia3/defaultStarsConfig.json` + 已启用 `.cat`（v27）构建；状态元数据含源版本、星数、星等范围、历元、来源/许可/署名（ESA/Gaia/DPAC、Hipparcos 等）；旧 index 的 count/sha256/首尾记录固定在 `scripts/fixtures/occultation-star-catalog-v1.json`；缺失/失败时引擎明确报错（不静默输出不完整结果）；
  - **V2**：Gaia DR3 掩星专用子集（自行、视差、星位误差），提升暗星/高自行/长期预报；现有渲染星表字段不足时由该子集重建索引。
- **全天星视图**（小行星/行星掩恒星用）：由同一运行时 `StarCatalogIndex` 的 sky 视图提供（|mag|≤11，按 RA/Dec 排序），与 lunar 视图共享记录存储；不另建预构建索引文件。
- **月球历表**：复用 Stellarium `EphemWrapper.cpp` 的 ELP2000-82B（`GetElp82bCoor`/`get_lunar_parent_coordsv`），无需新数据文件。
- **许可/署名**：星表索引派生自应用已随包 Gaia/HIP 数据，保留原来源与 ESA/Gaia/DPAC、Hipparcos 署名；新增元数据说明。

#### 7.2.2 小行星掩星数据包（切片 4）

- **范围（V1 建议）**：约 200～500 颗掩星候选小天体：大/亮主带小行星（按等效直径/亮度，如直径 ≥50 km 或 H 足够亮，覆盖 Ceres/Pallas/Vesta/Juno 等）、近地/潜在威胁天体（H ≤约 18–20 且视亮度可观测）、可选高价值 TNO/双星/已观测目标；可扩展。
- **字段**：标识（MPC 编号、名称/临时编号、类型、双星标记）；H/G；等效直径 `diameterKm` + 来源/`diameterSigmaKm`（无可靠值为未知并限制带宽/时长显示）；初始日心状态向量或根数 + 历元 TDB；可选轨道拟合残差/协方差/横向 σ；版本/覆盖时间窗/生成时间/来源/许可/署名/sha256。
- **生成**：构建期脚本 `scripts/build-occultation-asteroid-pack.py`（扩展 `util/fetch_asteroid_elements.py` 的 Horizons 拉取思路）为精选列表拉取历元状态/根数、直径、H/G，输出紧凑 JSON/二进制（几百 KB 量级）；现有 `data/asteroid_elements.json` 仅 4 颗且 1 年间隔快照，不足以做小行星掩星预报（仅复用生成器思路）。
- **端侧传播（推荐）**：状态向量 + 历元，设备上受摄数值积分（太阳 + 主要行星，取自现有行星星历；RK4/DOP853 按天步长/按需插值），不随包存多年度位置表；超出窗口/历元过旧自动降置信度或仅粗筛。
- **更新**：V1 完全离线随包；V2 可选自建镜像增量/全量更新（须按 §7.4 登记 `NETWORK-INVENTORY.md`/`network-sources.json`、隐私/超时/回退/国内镜像评估）；后续可支持用户导入 MPCORB/Astorb 子集（解析器另设计）；不首版做全量 MPCORB 扫描、形状模型（DAMIT 等）。
- **精度与诚实**：未知形状按等效圆；双星/卫星/环不建模；轨道误差随时间增长；无可靠误差数据不显示概率百分比/Rank，只显示置信度与历元年龄；数据许可（JPL Horizons/MPC/直径来源）发布前完成核对。

#### 7.2.3 外部预报（可选对照）

- 规范化 JSON schema（现有 `ohos-occultation-forecast-v1`，中性化后兼容旧名）：顶层 `provider/product/license/attribution/revision/events[]`；事件 `kind` 为 `lunar-occultation`/`asteroid-occultation`，必填 `jd/target`，可选 `id`（规范 `occl:`）、星位/星等、时长/星等下降/rank/不确定度/带宽/小行星直径/距离/位置/速率、几何路径/界限/掠掩/不确定区/最佳点/说明；未知字段保留，缺字段降级不猜测，每条带许可/署名，详情可展开。
- 若源只给中心线/界限而缺星位/小行星位置/速率，客户端只可做地图插值/可见性，不得声称任意点精确接触；`supportsLocalRecompute` 必须明确。
- 更新频率由源决定（IOTA/ILOC/LuckyStar 发布节奏），高价值事件事件前复核；不再作为模式主入口；不复制 Occult4/OccultWatcher 软件数据或代码。

### 7.3 日食数据

复用现有 Bessel 算法与本地桥接（`getEclipses`/`getSolarEclipseMap`/`getLunarEclipseMap`）；以 NASA Five Millennium Canon / 2027 路径表做回归基准；未来如内置目录只作列表快速索引，详细路径仍本地计算；日食不需要每日网络更新。

### 7.4 更新优先级与安全

```text
本机计算（随包星表/历表/小行星数据包；离线可用）
  > 用户显式导入（外部预报/TLE/数据包）
  > 最近一次有效缓存/构建期镜像（含 CelesTrak 自建镜像）
  > 境内其他静态镜像（经授权）
  > 上游（MPC/IOTA/JPL / 其他）
```

- 不自动从任意 URL 下载；来源白名单在 `data/ohos/network-sources.json`；所有下载 HTTPS、大小上限、超时、ETag/Last-Modified、SHA-256、schema 校验、原子替换、旧版回退；压缩包限制解压后大小/文件数、禁止路径穿越；失败丢弃新包保留旧包并明示错误。
- 上传字段默认无；下载不带精确位置/设备 ID/账号；服务端按区域裁剪须单独评审“区域即位置”隐私；每个新 URL/来源先登记 `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json`，否则不实现。
- 离线构建继续拒绝远程刷新，只允许本地导入/本地计算；联网增强必须显式用户动作 + 隐私说明 + 本地回退。

### 7.5 许可、署名与商用边界

| 数据 | 使用方式 | 署名 | 风险/注意 |
| --- | --- | --- | --- |
| CelesTrak/Space-Track TLE | 已验证：自建镜像镜像 CelesTrak；服务端派生或客户端/构建期镜像 | “CelesTrak / 18 SDS / US Space Force” | 数据源已解决；保留署名/历元/校验/来源记录 |
| 随包星表（Gaia/HIP）派生星索引 | 子集/派生星位；随包元数据 | “ESA/Gaia/DPAC / Hipparcos” | 星表数据许可核对；字段/自行可用性原型确认 |
| MPC MPCORB / NEA/PHA | 服务端筛选/构建期派生精选数据包；不随包全量 | “IAU Minor Planet Center” | 目录版权/科研使用条款；再分发前确认 |
| JPL SBDB / Horizons | 构建期生成轨道/状态/校验基准 | “JPL Horizons / NASA” | API 使用条款，不批量滥用；再分发核对 |
| 直径/光度数据（NEOWISE/IRAS等） | 数据包字段 + 来源 | 依来源 | 许可/精度核对；无可靠值标未知 |
| IOTA/ILOC/LuckyStar 外部预报 | 可选对照，规范化事件保留来源 | “IOTA / ILOC / LuckyStar / 预报作者” | 无明确再分发许可；商用前联系；不作为主入口 |
| NASA 日食 | 本地计算/参考 | “NASA/GSFC/F. Espenak” | 政府作品通常可用，仍署名核对 |
| 花瓣地图 | 在线底图 | 华为地图署名/条款 | 地图服务条款、AGC 能力 |

**门禁**：未确认许可的数据不进入发布包、不部署镜像、不提供完整原始数据下载；设计先用随包测试数据/公开样例并标“测试数据”，发布前完成法务/授权确认。

**卫星走廊的特殊约束**：任意点重算需客户端持有可传播 TLE（或等价轨道状态）；若许可不允许分发原始 TLE，则服务端须提供粗区域/预计算走廊 + 本地可见性插值，或仅允许随包/导入 TLE 离线重算；不能既不分发 TLE 又承诺秒级任意点接触。当前本地方案使用本地卫星目录/导入 TLE，无新网络端点。

---

## 8. 后台计算：每天能不能算？

> 当前基线：前台已有日/月食分片计算与结果缓存，但工程尚未接入 `WorkSchedulerExtensionAbility`；本节设计后台下载/补偿机制，不能把前台计算能力当成已具备后台调度。

### 8.1 平台事实

| 机制 | 能做什么 | 不能做什么 | 对本功能的影响 |
| --- | --- | --- | --- |
| 前台计算 | 应用打开时完整计算、地图、跳转 | 用户不打开就不运行 | 主路径；启动/回前台补偿 |
| `WorkScheduler` | 系统在满足条件时延迟执行；可持久化；约 2 分钟回调 | 不是精确每日定时器；受应用活跃度/电量/网络限制；少用应用可能 24–48 小时一次或禁止 | 只能做“机会刷新/下载”，不能承诺每天 |
| `reminderAgentManager` | 系统代理的精确日历/闹钟提醒；进程被杀也能触发 | 不负责计算；有条数上限（API 26 约 64，旧版约 30） | 用精确提醒，不用它算事件 |
| 长时任务 | 用户可感知的持续任务（导航/录音等） | 不能用于静默后台同步；需常驻通知/权限 | 不适用 |
| Push Kit | 服务端推送通知 | 分类/配额/权限限制；数据消息在进程被杀时不可靠展示 | 可选 V2；不作为 V1 依赖 |
| 服务端 cron | 每天定时计算/生成目录 | 需要服务器、运维、合规、成本 | 唯一能保证“每天更新”的方案 |

### 8.2 方案对比

| 方案 | 每天保证 | 离线可用 | 隐私 | 成本 | 建议 |
| --- | --- | --- | --- | --- | --- |
| 仅前台计算 | 否 | 是 | 最好 | 低 | 必做 |
| 前台 + WorkScheduler | 否（机会式） | 是（缓存） | 好 | 低 | V1 必做 |
| 前台 + 服务端静态目录 | 服务端每天生成，客户端拉取 | 缓存后可用 | 好（不上传位置） | 中 | V1.5 推荐 |
| 服务端每日计算 + Push | 是 | 通知可用，详情需缓存 | 需订阅/令牌 | 高 | 仅在业务要求“保证每天”时 |
| 纯客户端定时器/常驻 | 否/不合规 | — | — | — | 禁止 |

### 8.3 推荐架构

**V1：**

```text
应用启动/回前台
  → 检查缓存 validUntil / TLE 年龄
  → 过期则前台补偿计算（后台线程）
  → 写事件索引/几何/卡片快照
  → 重排代理提醒/围栏（最近 30 条）
  → 刷新桌面卡片

WorkScheduler（每日机会窗口）
  → 只下载 TLE/规范化预报 + 校验 + 写缓存
  → 标记 "computePending=true"
  → 不初始化 Qt、不生成日食路径、不重建全部提醒
```

**V1.5（可选）：**

- 服务端每日 cron 生成**全球事件目录**（日食/月食/小行星/月掩），版本化静态 JSON。
- 客户端按需下载；本地只做用户站点的局部食相/地图裁剪。
- 服务端不接收用户精确位置；如果按区域切片，切片粒度要粗（如 5°×5°）并明确隐私影响。

**V2（仅当业务要求）：**

- 服务端根据用户订阅（类别/目标/粗区域，不含精确坐标）推送“事件即将发生”；Push 分类选 `SUBSCRIPTION`/`WORK` 等并申请权益。
- 推送只负责“提醒”，详情仍由客户端本地计算/缓存；不能把推送当数据同步通道。

### 8.4 WorkScheduler 设计

- `WorkSchedulerExtensionAbility` 注册在 `module.json5`，`type:"workScheduler"`。
- `WorkInfo`：
  - `workId` 固定（如 `occultation-daily`），`bundleName` 当前包名；
  - `isRepeat:true`，`repeatCycleTime: 24h`（按目标 API 文档；不要依赖最小间隔，设计只用 24h）；
  - `isPersisted:true`（如当前 SDK 支持），重启后保留；
  - 条件：网络连接（必须）；可选充电/电量/存储；
  - 最多 10 个待处理任务；本功能只注册 1 个。
- `onWorkStart`：
  1. 检查隐私同意/联网开关/用户是否启用自动更新；
  2. 下载清单（ETag）；若未变化，直接结束；
  3. 下载 TLE/预报（大小上限、超时）；
  4. 校验 schema/哈希/许可标记；原子写缓存；
  5. 写 `computePending=true`、`lastFetchAt`；
  6. 不生成完整事件、不初始化 Qt、不操作地图；
  7. 2 分钟内结束；失败写错误状态，不无限重试。
- 应用前台补偿：检测 `computePending` 或缓存过期，执行完整计算/SGP4 走廊/本地食相/提醒重排。
- 卡片：如果只有下载没有计算，显示“轨道已更新，打开应用完成预报”，不显示假倒计时。

### 8.5 服务端每日任务（可选）

- 现有服务器 `skyinstrument.cn` 已有 443 静态站点；资源镜像服务仍在 `127.0.0.1:8080` staging，未公开。新增每日任务必须按 `SERVER-SECURITY.md`：
  - 不开放新公网端口；
  - 定时器以普通用户运行，输出目录只读；
  - 下载源白名单、超时、大小限制、哈希；
  - 不把凭据写入仓库/命令；
  - 监控失败、磁盘、证书。
- 产物：
  ```text
  /v1/occultation/manifest.json
  /v1/occultation/events/solar-2026.json
  /v1/occultation/events/asteroid-2026-W43.json
  /v1/occultation/events/lunar-2026-11.json
  ```
- 服务端只发布**派生事件**（不是原始 TLE/MPCORB），降低再分发/许可风险；日食可由客户端本地算，不必服务端。
- 卫星走廊仍建议客户端本地算（依赖用户选择的卫星/TLE/站点，且计算量可控）；服务端可发布“候选过境窗口”减少扫描。

### 8.6 缓存失效触发

- 应用升级、schema 版本变化；
- TLE/预报清单 revision 变化；
- 用户切换观测点/时区；
- 系统时间/时区变化；
- 订阅规则变化；
- 数据过期/许可状态变化；
- 事件 revision 变化（路径更新）；
- 地图主题/语言变化（只影响显示，不影响几何）。

---

## 9. 订阅与提醒

> 当前基线：工程已有 `NotificationController`、`AstronomyReminderService`、`AstronomySubscriptionPolicy`，按 astronomy/satellite 主题、提前模式、静默时段与有限条数滚动窗口工作，并已有卫星过境提醒。本节规则是事件级扩展目标，不是从零新建提醒系统；实现时优先扩展上述策略与设置页，保留现有渠道/勿扰/权限行为。

### 9.1 订阅规则

```ts
export interface OccultationSubscription {
  id: string;
  enabled: boolean;
  kinds: OccultationKind[];
  targetIds?: string[];            // 卫星 NORAD ID / 小行星编号 / 星表 ID
  satelliteIds?: string[];
  maxCenterlineKm: number;          // 0 = 必须在带内
  minTargetAltitudeDeg: number;
  maxSunAltitudeDeg?: number;       // 月掩/小行星/凌月
  minDurationSec?: number;
  minMagnitudeDrop?: number;
  minRank?: number;
  leadMinutes: number[];            // e.g. [1440, 60, 10]
  channels: { notification: boolean; calendar: boolean; card: boolean };
  quietHours?: { start: string; end: string }; // local HH:mm
  locationMode: 'current' | 'saved' | 'event-site';
  siteId?: string;
  travelRadiusKm: number;
  updatedAt: number;
}
```

### 9.2 匹配流程

1. 事件刷新/订阅变化后，取未来 N 天事件。
2. 对每条规则做硬性过滤：kind/target、距离、目标高度、太阳高度、持续时间、Rank、数据置信度。
3. 对每个提前量生成提醒候选 `eventId + lead + siteId`，去重。
4. 按时间排序，取最近 30 条（API 26 可评估 64；不要一次注册全部）。
5. 调 `reminderAgentManager.publishReminder` 注册日历提醒；失败则记录并在 UI 显示。
6. 事件 revision 变化/取消/过期时，取消旧提醒并重排；不要全量删除造成闪动。
7. 通知点击 → `skyinstrument://occultation/event/<id>?phase=max&site=...`。

### 9.3 提前量默认值

| 事件 | 默认提前量 | 说明 |
| --- | --- | --- |
| 日食 | 7 天、1 天、1 小时、10 分钟 | 远距离旅行需要更早；10 分钟用于最后准备 |
| 月掩星 | 1 天、1 小时、10 分钟 | 亮星/行星；望远镜准备 |
| 小行星掩星 | 7 天、1 天、1 小时、10 分钟 | 路径可能更新；提前复核 |
| 空间站凌日/凌月 | 1 天、1 小时、10 分钟、2 分钟 | TLE 会变；事件前必须复核 |
| 行星凌日/月食 | 1 天、1 小时 | 全球事件，不需要 10 分钟 |

### 9.4 通知内容

示例（空间站凌日）：

```text
标题：ISS 凌日 · 10 分钟后
内容：深圳 10:32:18，太阳高度 48°，距中心线 1.2 km；TLE 6 小时前，事件前请复核。
```

- 必须包含：事件类型、地点、本地时刻、目标高度、距中心线、数据年龄/置信度。
- 太阳事件追加“禁止裸眼/无滤光片观测太阳”。
- 数据 `stale`/`low` 时，不写“可见”，改写“参考事件，数据已过期”；或直接不注册。
- 点击行为：打开事件详情；若用户已订阅地图，可直达地图。不要直接改全局时间/位置，先展示确认。

### 9.5 滚动窗口与系统限制

- API 26 普通应用最多 64 条有效代理提醒；API 25 及以下 30 条。首版按 30 条设计，确认目标设备能力后再扩到 64。
- 每次只注册最近窗口；事件超出窗口时，在下次刷新时滚动补入。
- 去重键：`event.id|leadMinutes|siteId`；同一事件不同提前量是不同提醒。
- 勿扰时段：默认不注册落在勿扰时段的提醒；用户可选“推迟到勿扰结束”，但不能绕过系统勿扰。
- 通知授权：首次开启订阅时检查/请求；拒绝后不反复弹，提供系统设置入口。
- 代理提醒权益：未获 AGC 能力时，UI 明示“可靠后台提醒尚未启用”，只做普通通知预览；不要用应用内定时器冒充。

### 9.6 数据更新后的提醒

- 事件 revision 变化：取消旧提醒，按新时间/新路径重排；若用户已不在带内，发一条“路径更新，当前点不再位于带内”的普通通知（若已授权），而不是继续发“可见”。
- TLE 过期：停止该卫星的可靠提醒；在“我的订阅”显示“数据过期，等待更新”。
- 事件取消/过去：清理提醒和围栏。

### 9.7 防打扰

- 同一事件同一提前量只发一次；同一天同类事件默认最多 3 条（可配置）。
- 不在通知里放广告/推广；代理提醒不得用于营销。
- 允许按类别、目标、站点一键关闭；提供“全部清除”。

---

## 10. 地理围栏

> 当前基线：工程只使用前台位置 `geoLocationManager`（定位/地址/逆地理编码），尚未接入 `addGnssGeofence` 与后台定位权限；以下是新增能力设计。

### 10.1 平台能力

HarmonyOS `@ohos.geoLocationManager` 提供 GNSS 地理围栏：

- `addGnssGeofence(request: GnssGeofenceRequest): Promise<number>`；
- `removeGnssGeofence(geofenceId: number)`；
- 围栏是**圆形**：`latitude/longitude/radius(m)/expiration(ms)`；
- `monitorTransitionEvents` 支持进入/离开/停留，数组长度不超过 3；
- `notifications` 与事件一一对应；可带 `WantAgent`；
- 需要精确位置（`APPROXIMATELY_LOCATION` + `LOCATION`）和 GNSS 芯片支持；开阔室外才可靠；
- 后台检测需要 `LOCATION_IN_BACKGROUND`，用户必须在系统设置中选择“始终允许”，不能只靠运行时弹窗。

### 10.2 两种围栏

| 模式 | 几何 | 适用 | 精度 | 电池 |
| --- | --- | --- | --- | --- |
| 站点围栏 | 以选定观测点为中心、半径 500–2000 m 的圆 | “到达观测点提醒” | 高（圆内） | 低 |
| 走廊近似 | 沿中心线布一串圆，半径=局部半宽+300 m，间距≤1.5r | “进入掩凌带提醒” | 近似；圆链不能精确表达多边形 | 中高 |

- 首版**只做站点围栏**：用户在地图/详情选定观测点，开启“到达提醒”；圆半径由用户/默认 800 m 决定。
- V1.1 再做走廊近似：最多 8 个圆/事件，只覆盖用户旅行半径内的一段；不要声称“精确带内”。
- 不建议对全球事件注册大量围栏；只对用户明确订阅/选中的最近事件注册。

### 10.3 权限流程

1. 用户点“到达提醒” → 解释“需要在后台获取位置，离开应用后也能提醒”。
2. 先请求前台精确位置权限（`APPROXIMATELY_LOCATION` + `LOCATION`）。
3. 授权后，引导用户到系统设置将位置权限改为“始终允许”（`LOCATION_IN_BACKGROUND` 不能弹窗授权）。
4. 未授权：降级为“打开应用时检查”，在事件详情显示状态；不反复弹窗。
5. 用户关闭后台位置/系统定位：移除围栏并显示“围栏已暂停”。

### 10.4 生命周期

- 注册：用户点“开启”后，前台调用 `addGnssGeofence`；`expiration = event.end + 2h`。
- 通知：进入事件发系统通知；内容含事件、地点、距中心线、数据年龄；点击深链。
- 更新：事件 revision/站点变化时，先移除旧围栏再注册新的；不要叠加。
- 清理：事件结束、订阅取消、应用重置、权限撤回、数据失效时移除；过期由系统清理。
- 数量：每事件站点 1 个；走廊最多 8 个；总活动围栏建议 ≤24；具体上限以设备/API 为准，失败时降级。
- 电池：仅在用户主动开启时使用；不在后台持续高频定位；不申请 `KEEP_BACKGROUND_RUNNING` 长时任务。

### 10.5 隐私

- 围栏坐标只存本地；不上传服务器、不写入日志、不分享。
- 地图底图请求可能暴露大致区域；在隐私说明中写明“使用在线地图时，地图服务提供方会收到地图区域请求”。
- 关闭围栏/删除事件后清理坐标；保留期不超过事件结束 +7 天。

---

## 11. 日程与桌面卡片

> 当前基线：工程尚未接入 Calendar Kit；桌面卡片已有 `form/*`、`AstronomyCardService`、现有卡片（含天象日历/卫星过境等）与快照机制，新增掩凌卡片应在现有机制上扩展。

### 11.1 推送到系统日程（Calendar Kit）

#### 权限

- `ohos.permission.READ_CALENDAR`、`ohos.permission.WRITE_CALENDAR`（API 21+ 可用 `WRITE_WHOLE_CALENDAR` 替代写权限，按目标 SDK 确认）。
- 只在用户主动点“加入日程”时申请；拒绝后提供 `.ics` 导出/系统分享，不静默失败。

#### 写入字段

```ts
const event: calendarManager.Event = {
  type: calendarManager.EventType.NORMAL,
  title: '日全食 · 2027-08-02',
  startTime: startMs,              // 事件开始前 30–60 分钟
  endTime: endMs,                  // 事件结束后 30 分钟
  reminderTime: [60, 10],          // 分钟；可按用户选择
  location: { location: siteName, latitude: lat, longitude: lon },
  description: '...本地接触时刻、中心线距离、数据来源/年龄、深链...'
};
```

- 时间用绝对 Unix ms；跨时区事件描述里同时写站点本地时间与 UTC。
- 描述包含：事件类型、C1–C4/最大食、目标高度、到中心线距离、数据年龄、置信度、深链、太阳安全警告。
- 站点坐标写 WGS84；日历应用显示时由系统处理。

#### 去重/更新/删除

- 本地映射表：`eventId → { calendarId, systemEventId, lastRevision, lastSyncedAt }`。
- 更新：`Calendar.updateEvent`（以系统 API 为准）；若用户已在系统日历删除，捕获 not found 并清除映射。
- 删除：用户取消订阅/删除事件时询问是否删除系统日程；不自动删除用户手动改过的日程。
- 避免重复提醒：若已写入日历且日历提醒开启，默认不再注册同一事件同提前量的应用代理提醒；在 UI 明示。

#### 批量

- 默认单事件；V2 可“同步未来 30 天订阅事件”，必须逐条确认/可撤销，不自动写满用户日历。

### 11.2 桌面卡片

> 当前基线：工程已有 `FormExtensionAbility` 与 `AstronomyCardService`、现有卡片（含天象日历/卫星过境等）及快照机制；本节新增掩凌卡片应复用该机制，新建独立快照字段/卡片而非改造现有卡片。

#### 新卡片

| 项 | 值 |
| --- | --- |
| name | `sky_instrument_occultation_card` |
| 显示名 | 掩凌预报 |
| 尺寸 | `2*4`、`4*4` |
| 主结论 | 下一次事件名称/倒计时 |
| 次要信息 | 本地时刻、目标高度、距中心线、数据年龄 |
| 点击 | 事件详情；有地图则直达地图 |
| 刷新 | 主应用计算后写快照；系统周期刷新只读快照 |

#### 快照 schema（建议 v4）

```json
{
  "schemaVersion": 4,
  "generatedAt": 1790000000000,
  "validUntil": 1790086400000,
  "locationId": "shenzhen",
  "timezone": "Asia/Shanghai",
  "sourceRevision": "tle-2026-12-17|data-2026-12-17",
  "nextEvent": {
    "id": "occl:satellite-solar-transit:sun:25544:20261027T001020Z",
    "kind": "satellite-solar-transit",
    "title": "ISS 凌日",
    "startAt": 1790000000000,
    "maxAt": 1790000600000,
    "endAt": 1790000601000,
    "target": "太阳",
    "siteName": "深圳",
    "centerlineKm": 1.2,
    "altitudeDeg": 48.0,
    "confidence": "medium",
    "dataAgeSeconds": 21600,
    "deepLink": "skyinstrument://occultation/event/..."
  },
  "upcoming": [],
  "staleReason": ""
}
```

- 无事件：显示“未来 30 天暂无掩凌事件”；不要空白。
- 过期：显示“预报已过期 · 打开应用更新”；不显示倒计时。
- 数据低置信度：角标“参考/低置信度”；不显示“推荐”。
- 卡片扩展不初始化 Qt、不联网、不读 SN；只读 preferences 快照。
- 刷新：`formProvider.updateForm`；现有 `updateDuration` 以 30 分钟为单位，按卡片类型设置；不要用 5 分钟模拟秒级倒计时。
- 点击路由：复用现有路由机制按事件类型打开 `astro` 面板对应 Hub 索引项（日/月食与行星凌日 tab 7、卫星凌掩 tab 10、掩星计算 tab 11）的事件详情或事件地图（事件 id 作为稳定参数）；`QAbility.routeCardWant` 扩展解析，不新增平行一级面板。

---

## 12. 全屏地图页

### 12.1 信息架构

- 入口与现有结构：
  - 更多 → 天文与扩展 → 天文计算 → 对应 Hub 索引项：**食凌现象（tab 7）** 日/月食/行星凌日；**空间站凌掩天体（tab 10）** 卫星凌日/凌月/凌行星；**掩星计算（tab 11）** 月掩星/小行星掩星（切片 1 拆分，目前仍嵌在 tab 7 的 mode 3/4，行为与 anchors 保持兼容）→ 列表/详情 → 内嵌 `OccultationMapPreview` / 全屏 `CalendarEclipsePetalModal`。不新增平行顶级面板。
  - 天象日历 → 日/月食事件卡 → `CalendarEclipseMapCard` → `CalendarEclipsePetalModal`（现有入口保持）。
  - 事件详情 → 地图按钮/“在地图上查看”；后续接入桌面卡片/通知/日程深链。
  - 卫星面板 → 某卫星 → 过境/可见性入口保持；卫星凌掩走廊入口在 tab 10（可后续在卫星面板加直达深链）。
- **复用现有全屏地图基础：** `CalendarEclipsePetalModal` 已经是独立全屏 3D 球面矢量地图 + 离线 Canvas 平图双态，带全屏模态、观测点/最佳点/月下点定位、阶段 chip、点选本地食况查询与模拟、宽屏悬浮布局。本设计不新建一套平行地图页，也不复用 240 px 位置选点地图；把现有组件泛化为通用事件可见区域地图，保留已有 `.id()` 与交互回归。
- 地图页只负责“去哪里看/这里能不能看”；详细参数仍在底部弹窗/详情页，避免地图上堆文字。日/月食沿用现有 `CalendarEclipseMapCard` 与全屏模态，新事件类型在新的统一地图中按事件类型切换图层并复用同一套在线/离线骨架。

### 12.2 手机布局

```text
┌──────────────────────────────────────────────┐
│ ←  掩凌地图 · 2026-12-17 ISS 凌日      ⋯     │  56vp 顶栏 + 渐变 scrim
│                                              │
│  [带] [中心线] [南北界] [不确定区] [昼夜]     │  图层 chip
│                                              │
│                                              │
│         MapComponent（全屏）                  │
│   半透明带 / 中心线 / 观测点 / 搜索半径圈    │
│                                              │
│                    ┌──────────────┐          │
│                    │ 事件弹窗      │          │
│                    │ 3/14  ‹ ›    │          │
│                    │ 角直径/时刻   │          │
│                    │ 方位/高度     │          │
│                    │ 距中心线/重算 │          │
│                    └──────────────┘          │
│                                              │
│  ┌────────────────────────────────────────┐  │
│  │ 底部抽屉（收起 120vp / 展开 55%）        │  │
│  │ 事件标题 · 本地时刻 · 可见性 · 置信度    │  │
│  │ [在星图中查看] [订阅] [加入日程] [到达提醒]│  │
│  └────────────────────────────────────────┘  │
└──────────────────────────────────────────────┘
```

- 时间滑块：日食本影动画/卫星事件时刻；放在底部抽屉上方，播放/暂停 + 本地/UTC 切换。
- 图例：颜色/线型含义，可折叠；小屏默认收起。
- 比例尺/指北针：左下角；地图保持北向上，禁用旋转/倾斜（科学地图减少误读）。
- 安全区：顶栏避让状态栏；底部抽屉避让导航条。

### 12.3 平板/2in1

- 左侧 360–420 vp：事件列表/筛选/详情；右侧地图。
- 或地图全屏 + 左侧悬浮卡片；宽度 > 840 vp 时使用双栏。
- 同一 `OccultationStore`/`MapController`；不为平板复制业务逻辑。
- 键盘：Esc 关闭弹窗/返回；方向键切换事件；`+/-` 缩放（如现有快捷键体系支持）。

### 12.4 图层与视觉

#### 参考图映射

| 参考图元素 | 本设计 |
| --- | --- |
| 浅色全屏底图 | 复用现有花瓣地图全屏模态（在线 `MapComponent`）与离线 Canvas 平图回退；卫星规划模式默认浅色底图（接近参考图），夜间模式切换深色；`dayNightMode` 可跟随应用/系统 |
| 多条红/蓝半透明带 | 太阳事件暖红/橙，月亮事件蓝/青，小行星紫；未选中低透明度，选中提高透明度 + 描边；日食沿用 `EclipseContourBuilder` 现有偏食区/全食带/最佳点图层 |
| 中心线 | 实线（较粗）；默认只显示选中事件，多事件时避免蜘蛛网 |
| 绿色观测点 + 虚线圆 | 观测点 marker + 当前搜索半径圈：在线用 `MapController.addCircle` 品红半透明填充 `0x24FF66CC` + 高对比描边 `0xF0FF8ADF`（宽 6 px），离线/内嵌 Canvas 同步品红加粗；图例「品红圈=当前搜索半径」；复用现有观测点 marker 与定位逻辑 |
| 顶部 HIDE CENTER LINES / HIDE OBSERVER / CLOSE MAP | 图层开关 + 关闭按钮；保留现有全屏模态关闭与观测点/最佳点定位按钮 |
| 底部 ALL / ONLY LUNAR / ONLY SOLAR / ONLY SELECTED | 全部/仅凌日/仅凌月/仅选中；扩展为按事件类型与卫星目标过滤 |
| 弹窗 3/14、上一/下一、角直径、时刻、方位/高度、持续时间、坐标、距离、重算 | 事件 callout/底部弹窗同字段；上一/下一切换；复用现有食况卡/阶段 chip 样式与本地查询动作 |
| 带边界 | 标称带南北界与掠界一律实线描边（按事件类型着色、线宽区分中心线/界限）；不确定区与昼夜线也用实线/描边区分；日食已有本影/伪本影真宽度轮廓 |

#### 颜色与透明度

| 元素 | 建议 |
| --- | --- |
| 日食/太阳凌日 | `#FFB454` 填充 0.18–0.26；`#FFD27A` 中心线 |
| 月掩/凌月 | `#6EC6FF` 填充 0.16–0.24；`#9ADBFF` 中心线 |
| 小行星掩星 | `#B58CFF` 填充 0.16–0.24 |
| 行星凌日/月食 | `#FFD166` 可见区/昼夜线 |
| 不确定区 | 同色 0.08 填充 + 实线边界；不要用实心高饱和 |
| 观测点 | `#5BE49B` 图钉 + 白色描边 |
| 当前搜索半径圈 | 品红 `#FF66CC` 半透明填充（0x24）+ 亮描边 `#FF8ADF`（0xF0，6 px）；离线 Canvas 同步品红加粗；旧绿色虚线圆已移除 |
| 危险/过期 | `#FF6B6B` 文字/角标，不用于大面积填充 |

- 不依赖单一颜色区分：带标签/线宽/图例；可观测带界限与不确定区一律实线描边，不使用虚线（虚线拆分在窄带高缩放下容易与填充边偏离）；色弱模式下用蓝/橙/紫 + 不同线宽/透明度。
- 底图压暗：夜间模式使用深色地图样式；日间规划模式保证带与道路对比度。
- 不复制参考站的品牌、字体、图标；只借鉴信息结构。

### 12.5 交互

1. **打开**：按事件包围盒 `fitBounds`；若事件跨 180°，分段 fit；动画 300–500 ms。
2. **图层 chip**：带/中心线/南北界/不确定区/昼夜/观测点/当前搜索半径圈；状态持久化。
3. **点带/点事件**：选中事件，弹窗显示摘要；再点“详情”展开底部抽屉。
4. **点地图空白**：弹窗显示该点坐标/距离；“在此点计算”触发 `computeLocal`；不自动改全局观测点。
5. **长按/按钮设点**：把该点设为“事件观测点”（仅本事件），显示 marker + 当前搜索半径圈；可“设为全局观测点”需二次确认。
6. **上一/下一**：在当前位置附近的事件间切换（参考图 3/14）；保持地图缩放，更新覆盖物/弹窗。
7. **过滤**：全部/仅太阳/仅月亮/仅小行星/仅选中；卫星模式再加“仅凌日/仅凌月”；过滤只影响显示，不删数据。
8. **重算**：点击“在此点重算”后，后台计算该点局部接触；显示 loading，不阻塞地图；结果写入弹窗，不改变其他点。
9. **时间滑块**：日食显示本影椭圆沿中心线移动；卫星显示卫星星下点/事件时刻；拖动时 10 Hz 节流，松手后高精度重算。
10. **关闭**：返回来源页；保留筛选/图层；清理未完成请求。

### 12.6 多事件叠加（卫星模式）

参考图的核心价值是“同一天多个卫星凌日/凌月带叠在一起，用户挑一个”。实现要点：

- 事件列表按时间/质量排序；地图默认显示**未来 7 天、用户搜索半径内**的事件带，最多 30–50 条。
- 每条带一个 `MapPolygon`，中心线默认只画选中；避免几十条中心线糊成一片。
- 选中事件：提高填充/描边，弹窗显示 `第 N / 共 M`，上一/下一在该点附近事件间切换。
- 过滤：全部/仅太阳/仅月亮/仅选中；卫星模式再按卫星过滤（ISS/CSS/HST）。
- 重叠带：低透明度 + 选中高亮；不要用不透明填充遮住底图。
- 事件太多时：先按“距中心线/可见性/角直径”筛选，再显示；列表仍可查看全部。
- 图例说明“红/橙=太阳事件、蓝=月亮事件、紫=小行星；粗实线=中心线、实线=界限/不确定区/昼夜线；品红圈=当前搜索半径”。

### 12.7 坐标转换与地图数据

- 事件几何存 WGS84；显示前按花瓣地图坐标系转换。
- 中国大陆：`map.rectifyCoordinate(context, [{coordinateType: WGS84, location}])` 或 `map.convertCoordinateSync(WGS84, GCJ02, point)`；批量转换并缓存。
- 香港、澳门、台湾地区、海外：按目标版本官方文档/实测确定是否转换；不能把“大陆规则”直接套到所有区域。
- 跨境带：必须测试“同一多边形跨大陆/海外”的显示；若地图底图不能混合 datum，按边界裁剪成两段，允许 1–2 px 接缝，并在文档记录。现有食域地图已采用境外 WGS84/境内 GCJ-02 的切换逻辑，新增事件图层沿用并回归。
- 反经线：拆分多边形；不要在 [-180,180] 直接连边。
- 极点：裁剪；带在极区可能退化，显示“极区路径需专门处理”。
- 地图点击：`mapClick` 返回的坐标系随地图区域（GCJ-02/WGS84）；用 `rectifyCoordinate` 反算 WGS84，校验往返误差 < 2 m 量级；失败则不计算。
- 海拔：地图点击默认 0 m；用户可编辑；掠掩/高精度场景提示“海拔影响接触时刻”。
- 不把 GCJ02 写回 `OccultationStore`/Stellarium/围栏/分享；只在 `MapOverlayController` 内部使用。

### 12.8 性能与覆盖物上限

- 每个事件：1 个带 Polygon + 1 个不确定区 Polygon + 1 条中心线 + 2 条界限；约 5 个覆盖物。全图共享 1 个观测点 Marker + 1 个当前搜索半径圈（在线 `MapController.addCircle` 原生圆形，离线 Canvas 品红粗圈），不按事件重复绘制。
- 30 个事件约 150 个事件级覆盖物（外加共享观测点 Marker 与当前搜索半径圈）；Map Kit 覆盖物上限以官方文档为准（参考 Java 侧圆圈/多边形×2+折线/地面覆盖 ≤1450；ArkTS 需实测）。不要为每个顶点建 Marker。
- 几何简化：容差 0.5–1 km；每多边形 ≤2,000 顶点；复杂日食带按段拆分。
- 卫星全屏地图默认缩放按可见半径自适应（`5.9 - log2(radius/50)`，限制 3.2–10）；更新时选中/过滤只改样式或增删覆盖物，不重建整张地图；时间动画只更新本影/卫星覆盖物。
- 相机：`fitBounds` 后不要每帧 `animateCamera`；用户手势期间停止自动跟随。
- 内存：页面退出移除覆盖物、清空几何缓存引用；大图不常驻。

### 12.9 离线/失败回退

- 复用现有 `CalendarEclipsePetalModal` 的双态实现：
  - 花瓣地图未初始化/无网络/加载失败时，显示本地离线 Canvas 平图（现有全球底图）并仍绘制带/中心线/不确定区/观测点/当前搜索半径圈（本地坐标投影）；
  - 离线时禁用街道级搜索/逆地理编码；允许手动输入经纬度或地图点选；
  - 顶部/弹窗提示“在线地图不可用，显示离线示意；带形仍可查看”；
  - 不把“离线示意”当精确底图，比例/形状误差要说明。
- 现有模态使用约 12 s 地图加载超时后回退离线态；新增事件地图沿用该机制，不要无限转圈。
- 事件几何失败：列表/详情仍可用；地图显示错误状态和“重试”。
- 隐私未同意/应用后台：不创建 MapComponent。

### 12.10 可访问性与合规

- 触控目标 ≥48 vp；弹窗可滚动；文字支持大字体；不把关键信息只放在地图颜色上。
- 屏幕阅读器：底部抽屉/弹窗提供完整文本摘要；地图覆盖物提供可聚焦列表替代。
- 地图底图使用官方花瓣地图；不叠加未经批准的边界/领土数据；科学带形明确标注“天文可见区域，不是行政边界”。
- 中国相关地名/区域使用官方中文表述；中国台湾地区、中国香港特别行政区、中国澳门特别行政区按规范显示。
- 太阳事件在页面顶部显示安全警告；不提供“自动指向太阳”的一键操作。

---

---

## 13. 事件跳转与星图预览

### 13.1 深链

```text
skyinstrument://occultation/event/<eventId>?phase=max&site=current
skyinstrument://occultation/map/<eventId>?site=<lat>,<lon>,<alt>
skyinstrument://occultation/reminder/<eventId>?lead=10
```

- `QAbility.onCreate/onNewWant` 解析后写入 AppStorage 路由（沿用卡片/提醒路由机制），主窗口消费后按事件类型打开对应工具页：日/月食/行星凌日 → tab 7；卫星凌日/凌月/凌行星 → tab 10；月掩星/小行星掩星 → tab 11；再进入事件详情/地图。不新建平行面板。
- 冷启动隐私未同意时先挂起路由，同意后执行；事件不存在/已过期提示并给最近事件列表；日历/通知/卡片使用稳定 `eventId`，不使用可能变化的几何参数；现有 `skyinstrument://astronomy/reminder`、`routeCardWant` 行为保持兼容。

### 13.2 原子跳转命令

**已实现（回归基线）：** `gotoOccultationEvent`（统一事件查看 `executeOccultationView`，旧 `viewAstroEclipse`/`viewEclipseAtLocation` 已移除）与 `TimeTransitionController` 实现日食最佳点/本地查看、月食留当前观测点，选中太阳/月球并设 FOV（日食 4.5°、月食 2.6°）；日/月食最佳点跳转后快捷面板地点名随动。所有日月食/行星凌日/掩星预报/卫星凌掩/地图“模拟此地观测”事件都经 `TimeTransitionController.animate()` 走统一跳转：距离 >10 天先用 `setJD` 直接收缩到目标前 10 天再由原生高速率分支推进最后 10 天（不能用会清零速率的 `setTimeToJD` 做预置），3~10 天按实际天数由原生高速率分支推进，<3 天逐帧 smoothstep 推进；过渡前清空选中并临时拉宽 FOV 以满足 StarMgr 星轨条件，到达事件时刻后保持暂停并由 `selectAndFrame` 重新选中目标、收束 FOV 与卫星轨迹。不再有静态 `setJD` 快速分支，也没有日月食专属的 `preRollDays=1` 提前一日过场。

**`gotoOccultationEvent`（卫星/掩星/小行星，逐步统一）：**

1. 校验事件/站点/数据置信度；过期事件拒绝或需确认。
2. 站点模式：日食最佳点可移动观测点；月食/日食本地保持当前点；卫星/掩星默认保持当前点或仅用“事件观测点”，修改全局观测点须用户确认，不静默修改。
3. 经统一 `TimeTransitionController.animate()` 过渡到 `phase`（start/max/end）并保持暂停：距离 >10 天先收缩到目标前 10 天再原生高速推进，3~10 天按实际天数原生高速推进，<3 天逐帧缓动；若事件已有本地/本机预报则复算接触。
4. 计算目标（太阳/月亮/恒星/行星）站心方位/高度；目标在地平线下返回 `belowHorizon:true`，不移动视角并提示改站点/时间。
5. `moveToAltAzi` 指向目标；设置 FOV（日/月食 1–3° 或沿用 4.5°/2.6°，卫星 1–2°，小行星/月掩 0.5–2°）；选中目标；开启跟踪；卫星凌日临时显示卫星标记。
6. 返回 `{ok, eventId, jd, site, azimuth, altitude, fov, selected}`；UI 显示“事件预览”横幅，退出恢复原时间/地点/速率/图层（用户确认后）。
7. 不用多个独立命令由 ArkTS 拼接（避免时间已跳/地点未跳/视角指向旧地点的中间态）；新事件复用统一 `executeOccultationView` 宿主流程（旧 `viewEclipseAtLocation` 已移除），CLI/UI 必须共享同一语义实现。

### 13.3 星图预览模式

- 进入：暂停时间、定位事件时刻、指向目标、适当 FOV；卫星凌日临时显示卫星/标记（即使默认星等过滤隐藏），显示“事件预览”角标。
- 太阳事件：屏幕渲染安全，但显示禁止裸眼/无滤光片警告；未来接入望远镜控制必须在固件/应用层阻止无滤光片指向太阳。
- 卫星凌日/月面事件提示角直径很小，用标记/提示，不伪造放大卫星；小行星掩星显示目标星 + 小行星标记 + 倒计时；月掩星显示月球/目标星，掠掩提示边缘多次接触（V2）。
- 退出：恢复进入前时间/地点/速率/选中/ FOV/临时图层，不写持久设置；现有日月食查看链路为回归基准。

---

## 14. API 与语义 CLI

> 命令完整 payload/回包/状态字段以 `docs/harmonyos/CLI.md` 为权威；本节给出分类、最新状态与计划命名。所有 UI 操作优先使用语义 CLI，不用坐标点击做常规测试。

### 14.1 命令分类与状态

**已实现的日月食/行星凌日基线（回归保持）：**

- 原生/数据：`getEclipses`、`getEclipseAtLocation`、`getSolarEclipseMap`、`getLunarEclipseMap`、`getPlanetaryTransits`。
- UI/模式：`openUiPanel astro`、`setAstroGroup`、`setAstroTab`、`setAstroFilter`、`setAstroEclipseMode`、`openOccultationDetail`、`closeOccultationDetail`、`gotoOccultationEvent`、`getAstroPanelState`（旧 `setAstroEclipseMap`/`setAstroEclipseDetail`/`viewAstroEclipse` 已移除）。
- 语义：日食默认最佳点、`local` 留本地、月食保持当前点、统一时间过渡（>10 天先收缩到目标前 10 天再原生高速推进，3~10 天按实际天数，<3 天逐帧缓动）；`setAstroTab 7` 进入当前 eclipse mode；`setAstroEclipseMode 0..2` 进入日食/月食/行星凌日；旧 `3/4` 当前仍切卫星/掩星模式，拆分后作为兼容别名路由到 tab 10/11。

**已实现的卫星/掩星/统一事件命令：**

- 卫星：`getSatelliteTransits`（payload 支持 `satellites/targets/fromJd/toJd/lat/lon/travelRadiusKm/minTargetAltitudeDeg/limit/minDiameterArcsec` 等，扫描上限 15 天；返回事件含带形、本地量、天球 PA、轨道来源 `propagationSource`/OEM 元数据/置信度/来源；默认 25544/48274/20580；近旁事件 `durationSec:0/localVisible:false`；“缺尺寸不生成伪带”；OEM 优先、窗口外 TLE 回退）；`computeSatelliteTransitLocal`；`getOccultationBand`。
- 外部预报（过渡/可选）：`importOccultationData`（`ohos-occultation-forecast-v1`，本地 `<userDir>/occultation-forecasts.json`，`failed[]` 校验失败，全部失败不写库）；`getOccultationForecasts`；`computeOccultationForecastLocal`；`getOccultationDataStatus`。
- 统一查询/重算：`getOccultationEvents`（solar/lunar 食、satellite-*、lunar/asteroid 预报混查排序，limit 截断）、`getOccultationEvent`、`computeOccultationLocal`（按 eventId/kind 自动路由）。
- 地图/详情/选项：`getOccultationMapState`、`setOccultationMapFilter`、`setOccultationMapLayer`、`selectOccultationEvent`、`cycleOccultationEvent`、`openOccultationDetail`、`closeOccultationDetail`、`openOccultationOptions`、`closeOccultationOptions`、`setOccultationSearch`、`setOccultationFilter`、`gotoOccultationEvent`、`probeOccultationLocalAt`、`getAstroPanelState` 回读卫星/预报状态（`satelliteTransit*`、`occultationForecast*`、`occultationExtraDetailOpen/OptionsOpen/MapFilter` 等）。

**计划中（Hub 拆分，切片 1）：**

| 命令/字段 | 变化 |
| --- | --- |
| `setAstroTab 0..11` | 0–9 不变；10=`satelliteTransits`、11=`occultationCalc`；`AstroCalcController.selectAstroTab` 上限更新 |
| `setAstroEclipseMode 0..2` | 只进 tab 7 并切日食/月食/行星凌日；非地球三模式语义保持 |
| `setAstroEclipseMode 3/4` | 兼容别名：3→打开 tab 10 `satelliteTransits`（触发卫星加载）；4→打开 tab 11 `occultationCalc`（过渡期触发 forecast 加载）；CLI.md 标弃用，新脚本用 `setAstroTab 10/11` 或新命令 |
| `getAstroPanelState` | `page/tab/tool` 权威；新 page 标识；保留旧字段兼容（`eclipseMode` 对 tab7 为 0–2；新页可报告兼容值或 -1，CLI.md 写清）；`readyPages` 使用 `satelliteTransits`/`occultationCalc` |
| 详情/地图/选项/事件命令 | 按当前工具页或事件 kind/ID 分发，必要时自动打开对应 tab；tab 7 统一使用 `openOccultationDetail`/`closeOccultationDetail` 与 `gotoOccultationEvent`（覆盖日月食与行星凌日）；卫星/掩星复用同一事件 ID 命令、按当前工具页路由不串台 |
| 保存/恢复旧状态 | 旧 `eclipseTransit + eclipseMode 3/4` 迁移到 `satelliteTransits`/`occultationCalc` 或回 hub |

**计划中（掩星本机预报，切片 3/4）：**

| 命令 | 作用 |
| --- | --- |
| `predictLocalOccultations` | payload 为 `LocalOccultationPredictionRequest`；长任务返回 `pending/progress/total`（月按日、小行星按目标/时间片），支持 `{cancel:true}`；最终 `{ok,kind,count,events}` |
| `getLocalOccultationPredictions` | 读取上次结果/缓存（可按 kind 过滤） |
| `setOccultationPredictKind lunar|asteroid` | 切换「掩星计算」子类型（保留各自参数与缓存） |
| `setOccultationPredictOptions ...` | 设置并应用筛选参数（星等/范围/高度/太阳高度/距带/时长/直径/星等下降/编号等）并触发重算 |
| `getOccultationPredictorDataStatus` | 星表/月球历表/小行星数据包版本、历元、覆盖范围、来源/许可/署名、sha256 状态 |
| 外部预报 | 保留现有 `importOccultationData` 等作为可选对照（入口收进筛选弹窗）；读侧兼容旧 schema |

### 14.2 请求/响应约定

```json
{
  "ok": true,
  "requestId": "occ-...",
  "generatedAt": "2026-12-17T12:00:00Z",
  "warnings": ["tle-age-6h", "path-may-shift"],
  "data": {}
}
```

- 错误：`{ok:false, code:"...", error:"...", retryable:true}`；列表稳定排序，分页 `cursor/limit` 不一次返回数千事件；CLI 与 UI 共用服务/控制器派生，不允许“界面能看、CLI 不能查”。
- 修改系统提醒/日历/围栏/订阅的命令标 `mutatesState:true`；地图/选点用语义命令（`selectOccultationEvent`/`setOccultationMapFilter` 等），不用坐标点击。

### 14.3 关键示例

**查询：** `{"fromJd":2461340.5,"toJd":2461370.5,"kinds":["solar-eclipse","satellite-solar-transit","satellite-lunar-transit"],"site":{"latitude":22.5431,"longitude":114.0579,"heightM":0},"travelRadiusKm":80,"includeSubscribed":true,"limit":100}`

**本机月掩星预报（计划）：**

```json
{
  "kind": "lunar-occultation",
  "latitude": 22.915, "longitude": 113.204, "altitudeM": 20,
  "fromJd": 2461390.5, "toJd": 2461420.5,
  "magLimit": 10.0, "minAltitudeDeg": 10, "maxSunAltitudeDeg": -6
}
```

**本机小行星掩星预报（计划）：**

```json
{
  "kind": "asteroid-occultation",
  "latitude": 22.915, "longitude": 113.204,
  "fromJd": 2461390.5, "toJd": 2461480.5,
  "magLimit": 11.0, "minAltitudeDeg": 10, "maxSunAltitudeDeg": -6,
  "maxDistanceKm": 300, "minDurationSec": 1, "minDiameterKm": 20, "minDropMag": 0.5
}
```

**本地重算：** `{"eventId":"occl:satellite-solar-transit:sun:25544:...","site":{"latitude":22.5431,"longitude":114.0579,"heightM":10}}`

**跳转：** `{"eventId":"occl:satellite-solar-transit:sun:25544:...","phase":"max","siteMode":"event-site","fovDeg":1.2,"animate":true}`

### 14.4 UI 契约

- 不新建平行顶级面板；拆分后在现有 `AstroPanel` 内有 3 个 Hub 索引项（tab 7/10/11）；新增工具卡 `astro-tab-10`/`astro-tab-11` 由现有 `AstroCalcHub` 自动生成；现有 `astro-tab-*`、`astro-group-*`、日月食/详情/食域地图相关 anchors 不改名/不删除。
- 拆分移动组件时保留卫星/预报既有动态 anchors（`occultation-satellite-item-*`、`occultation-forecast-item-*`、`occultation-satellite-scan/options`、`occultation-forecast-options/reload/import`（过渡）、`occultation-detail-back`、`occultation-options-*`、`occultation-map-*` 等）；新增掩星计算页控件用稳定新 ID（计算按钮、取消、进度、筛选弹窗字段、类型切换、参数摘要等）。
- 完成前运行 `node scripts/check-ohos-ui-contract.mjs`；基线 `docs/harmonyos/json/ui-contract-baseline.json` 仅做必要新增/迁移；截图只做视觉核对，不代替语义操作。
- 地图状态经 `getOccultationMapState`/`getAstroPanelState` 回读（在线/离线、选中、过滤、图层、覆盖物数量、上一/下一）；探测驱动流程：确认面板/page → 选择/计算 → 回读状态。

---

## 15. 权限、隐私与合规

### 15.1 权限增量

| 权限 | 用途 | 授权方式 | 何时申请 | 状态/备注 |
| --- | --- | --- | --- | --- |
| `ohos.permission.INTERNET` | 下载 TLE/数据包/静态镜像 | normal | 仅用户显式触发更新 | 已声明；新增来源须登记 `NETWORK-INVENTORY.md`/`network-sources.json` 并保留回退；本机掩星预报不联网 |
| `ohos.permission.GET_NETWORK_INFO` | 在线/离线地图回退与更新状态 | normal | 已有声明 | 仅本地网络状态判断，不画像 |
| `LOCATION` + `APPROXIMATELY_LOCATION` | 当前点/站点/围栏 | user_grant | 用户点定位/到达提醒 | 已在工程中，保持现有流程 |
| `LOCATION_IN_BACKGROUND` | 后台围栏 | user_grant（系统设置“始终允许”） | 用户开启到达提醒后引导 | 新；不能只靠运行时弹窗 |
| `READ_CALENDAR`/`WRITE_CALENDAR` | 系统日程写入/去重 | user_grant | 点“加入日程” | 新；Calendar Kit 尚未接入；API 21+ 可评估 `WRITE_WHOLE_CALENDAR` |
| `PUBLISH_AGENT_REMINDER` | 代理提醒 | AGC 权益 + Profile | 现有 | 已声明且已有天象/卫星提醒；权益待确认 |
| `KEEP_BACKGROUND_RUNNING` | 长时任务 | — | 不使用 | 避免围栏常驻 |
| `CAMERA`/`MICROPHONE` | 本功能不使用 | — | 不新增申请 | 工程已有声明用于其他功能 |

- 所有权限申请前解释；拒绝后给状态/系统设置入口，不反复弹；首次隐私同意前不初始化 Qt、不联网、不读位置/日历、不申请通知。

### 15.2 联网与数据最小化

- 本机掩星预报（星表索引/ELP82/小行星数据包）完全离线；外部预报/TLE 更新/数据包镜像仅在用户显式动作或登记构建期流程下发生；下载不带精确位置/设备 SN/UDID/账号/订阅内容/查询词。
- 离线构建继续拒绝远程刷新，只允许本地导入/本地计算；地图底图由花瓣地图处理，隐私说明写明地图服务会收到区域/网络信息；隐私未同意/后台不创建 `MapComponent`。
- 服务端若提供区域目录：粗粒度（5°×5° 或省级）并明示隐私影响，优先全球目录/客户端筛选；不接入第三方统计/广告 SDK；日志不记精确坐标（用事件 ID/站点哈希）。

### 15.3 地图与地理表述

- 底图使用已接入的花瓣地图（及离线 Canvas 回退），不下载/叠加 OSM 瓦片、不使用参考站底图/品牌。
- 科学带形/中心线/可见区是天文学区域，不是行政边界；不得暗示领土/边界；不在应用内绘制未经批准的边界/领土数据；文化/历史叠加与科学图层分开。
- 中国相关地名/区域遵循官方表述；中国台湾地区、中国香港特别行政区、中国澳门特别行政区按规范显示；民族/文化描述遵循项目规范；分享含底图需遵守地图条款（默认可只分享几何+文字）。

### 15.4 数据许可与署名

- 详情页“数据来源”展示 provider/product/version/epoch/license/attribution；未确认许可不随包/不镜像/不提供完整原始下载；测试数据明示“测试数据”；服务端派生事件保留上游署名；发布前完成法务评审（CelesTrak/Space-Track、MPC、Gaia/HIP、JPL/直径来源、IOTA/ILOC、NASA、花瓣地图）。

### 15.5 太阳安全

- 所有太阳事件（日食、凌日含卫星/行星凌日）显示“必须使用合格太阳滤光片；禁止裸眼/普通望远镜直接观测”；通知/卡片/日程/详情均带提示；未来望远镜控制必须阻止无滤光片指向太阳；本设计不实现自动太阳指向；不因事件罕见弱化警告。

---

## 16. 验证与验收

### 16.0 现有基线回归（改造不得破坏）

- 日/月食/行星凌日三模式（tab 7 拆分后仍含三模式 + 非地球三模式）与切换、列表/详情复用 `CalendarEclipseItemCard`、食域地图 `CalendarEclipseMapCard`/`CalendarEclipsePetalModal` 双态/点选食况/阶段 chip/观测点/最佳点/月下点定位。
- `getEclipses` 按月分片/进度/取消/筛选；`OhosEclipseJob` 不阻塞 UI；`gotoOccultationEvent first|<jd>[|local]` 最佳点/本地/月食规则、统一时间过渡、目标与 FOV、快捷面板地点名随动。
- 卫星凌掩：`getSatelliteTransits`/`computeSatelliteTransitLocal`/`getOccultationBand`、列表沉浸式卡、详情、筛选弹窗、内嵌/全屏地图（品红搜索半径圈/反经线修复/离线回退）、本地重算、跳转；旧 `.id()` anchors 不丢。
- 外部预报（过渡）：`importOccultationData`/`getOccultationForecasts`/`computeOccultationForecastLocal`/`getOccultationDataStatus` 校验/失败/本地存储/`limitedData` 语义（切片 3 起移入可选入口但仍保持后端兼容）。
- 现有天象日历卡片、通知/订阅、卫星面板、桌面卡片与测试：`scripts/test-ohos-*`（含 `test-ohos-astro-hub.mjs`、`test-ohos-astro-motion.mjs`、`test-ohos-occultation-bands.mjs`、`test-ohos-occultation-events.mjs`、`test-ohos-astro-eclipse-map.mjs`、`test-ohos-astrocalc-eclipse-job.mjs`、`test-ohos-occultation-*` 等）、`check-ohos-ui-contract.mjs`、`check-ohos-command-catalog.mjs`、`check-ohos-i18n.mjs`。
- 拆分后新增/更新：Hub 12 工具与 tab/page 可逆映射、旧 `setAstroEclipseMode 3/4` 别名、旧状态迁移、非地球页提示、新组件窄 host（无 `AstroPanelHost`/`@ohos.*`）；`test-ohos-astro-hub.mjs` 预期同步更新（10→12、features 列表加两个组件）。

### 16.1 黄金样例

| 类型 | 样例 | 对比基准 |
| --- | --- | --- |
| 日全食 | 2027-08-02（埃及/西班牙）、2024-04-08（北美）、已知日环食 | NASA 路径表/中心线/宽度/持续时间；本机 `generateEclipseMap` |
| 月食/行星凌日 | 现有 `getEclipses`/`getPlanetaryTransits` | 现有结果一致性；行星凌日方向/视直径与原生字段 |
| 卫星凌日 | 北滘 2026-12-18/21/25 CSS/ISS 太阳事件（与天文通/Transit-Finder/Orbitron 对比）；已知 CSS/ISS/HST 事件 | 当前实测最小角距/距中心线/高度/持续 0.2–1.4 km 差异在 TLE 精度内；天球 PA 验证（CSS 12-18 偏移 323.7°/轨迹 53.7°、ISS 12-21 222.4°/132.4°、CSS 12-25 147.3°/57.3°） |
| 月掩星（本机 V1） | 亮星/任意可用事件 | Occult 4 / IOTA 预报 / JPL Horizons 独立视位置 + 恒星视位置；D/R、持续时间、高度、PA/CA 在平均月缘预期误差内（阈值原型确定，如中心掩 D/R ±0.5–1 s 量级） |
| 月掩掠掩 | IOTA 2026 掠掩样例 | V2 月缘地形/掠掩带/接触序列（V1 仅标近掠候选） |
| 小行星掩星（本机 V1） | 精选数据包内已知事件 | 公开 IOTA/LuckyStar 预报或独立工具；带位置/宽度/时长/站点可见性在数据包轨道精度/不确定度预期内；无 σ 不显示 Rank/概率 |
| 跨平台内核 | 合成 TLE + 已知站点/目标；固定播种日期 | 独立数值/几何单测；中性输入输出与 OHOS 包装解耦验证 |

### 16.2 功能矩阵

- Hub/页面：三索引项落点、tab 0–11、`astroPageForTab`/`astroTabForPage`、`readyPages`/上次查看、非地球提示、旧 CLI 别名、旧状态迁移、UI anchors 保留。
- 日月食/行星凌日：列表/详情/食域地图/最佳点与本地查看/非地球三模式/行星凌日卡与方向；不回归。
- 卫星：CSS/ISS/HST/自定义 TLE、太阳/月亮/行星目标多选、可见半径挡位、天数/高度/本地可见、多带叠加/点选重算/TLE 年龄/受照地影/低置信度、缺尺寸不生成；详情/地图/跳转。
- 月掩星本机：计算/取消/进度/缓存、筛选弹窗（星等/高度/太阳高度/时间范围/可见性）、月相/PA/CA/高度、详情/地图/跳转、数据版本/平均月缘标注、空/错误/数据缺失状态；外部预报可选入口。
- 小行星本机：数据包版本/历元/覆盖窗、传播/搜索/带形/站点接触、筛选弹窗（星等/距带/时长/直径/星等下降/编号）、σ 有/无时不确定区/置信度表达、数据过期降级、地图/详情/跳转。
- 地图：在线/离线双态、大陆/港澳台/海外坐标、跨境带、反经线、点选、图层、过滤、覆盖物上限/性能、退出释放；图例“品红圈=当前搜索半径”。
- 订阅/提醒/日历/围栏/卡片/跳转：规则匹配/提前量/勿扰/滚动窗口/更新重排/过期停止；授权/拒绝/权益缺失/深链/落点；权限/写入/更新/删除/去重/清理；无事件/过期/低置信度/点击路由；冷启动/热启动/隐私未同意/事件过期/目标地平线下/退出恢复。
- 离线/导入/数据：断网可用本机预报；坏文件/校验失败/旧版回退；`networkUsed:false`；来源不可用/数据包缺失提示。

### 16.3 坐标测试

- WGS84→GCJ02→WGS84 往返：北京/上海/深圳/香港/澳门/台北/东京/纽约，误差 <2 m 量级（地图 API 精度内）。
- 跨境带（大陆—港澳—海外）显示接缝/裁剪；反经线带/多边形不横穿整图；BD-09 导入转换并标注；观测点海拔 0/1000/4000 m 对接触时刻影响与基准提示；跨时区/DST/UTC 切换。

### 16.4 性能与稳定性

- 列表/日食路径/局部食相/卫星走廊/本机预报/单事件重算/带形/地图更新达到 §5.9 预算；地图 30 条带缩放/滚动流畅、覆盖物不超限、退出无泄漏；星表索引加载峰值内存受控；30 天本机预报（月掩 ≤2–3 s、约 300 小行星 ≤3–5 s，分片进度/取消）。
- 后台任务 2 分钟内结束；断网/弱网/超时/坏 JSON/TLE/大文件/压缩炸弹；低电量/后台冻结/进程被杀/重启后提醒/围栏/卡片状态；不 ANR。

### 16.5 安全与合规验收

- 太阳事件所有入口安全提示；无自动太阳指向；不把 GCJ02 写入天文/围栏/分享；不上传精确位置/设备 ID/日历内容；网络字段审计通过；数据来源/许可/署名可见；未授权数据不随包/不镜像；地图/边界/地名符合规范；`node scripts/check-ohos-ui-contract.mjs` 与语义 CLI 通过。

### 16.6 跨平台内核验证（切片 2 起）

- `src/core/occultation/` 不 include `plugins/`/`@ohos`/Qt GUI；不出现 `ohos` 前缀/硬编码中文/`STELLARIUM_OHOS_OFFLINE`（适配层除外）；中性 TLE 输入可独立单测（无需加载 Satellites 插件）；旧 schema/source 兼容读取测试；OHOS 命令名/UI 行为回归；上游风格单元测试（公开参考/合成样例）随核心模块提交。

---

## 17. 实施状态与分切片计划

### 17.1 已落地（截至 2026-12-17，细节见 CHANGELOG）

- 日/月食计算/详情/食域地图/最佳点与本地查看/星轨过场；行星凌日原生命令与沉浸式卡片（含真实方向/视直径、状态徽章、C1·食甚·C4）。
- 统一事件模型/适配、事件级 CLI/状态、通用地图覆盖物、反经线裁剪修复、离线 Canvas 回退。
- 卫星凌掩原生命令与 UI：SGP4/TEME→MOD、WGS84 Vincenty、走廊中心线/南北界/本地量/天球 PA、TLE 置信度、目标多选、搜索半径挡位/天数/高度、列表沉浸式卡/详情/筛选弹窗/内嵌全屏地图/品红搜索半径圈/本地重算/跳转。
- 外部掩星预报 JSON 导入/存储/校验/本地重算（过渡能力，后续降级为可选对照）。
- 规划文档整合：本文成为唯一核心规范（原独立计划文件已合并移除）。

### 17.2 切片 0：确认与范围冻结（无代码）

- 确认原 tab 7 是否保留行星凌日（水星/金星）及全部非地球模式、原索引项名称（食凌现象 / 日月食与行星凌日）。
- 确认插件方案：采用 **内核模块**（推荐）；薄 `Occultation` 插件仅在需要插件中心条目/上游要求时再议。
- 确认 tab 11 过渡期先保留旧 forecast 导入列表（切片 1）再替换为 本机预测（切片 3/4），或拆分上线时隐藏未完成部分。
- 确认 `§18` 中的本机预报默认参数/小行星数据包范围/外部导入保留/数据更新方式（随包离线 vs 后续镜像）。

### 17.3 切片 1：Hub 与页面拆分（行为不变）

**改动：**

- `common/derive/astroHub.ets`：新增 tab 10/11 两个工具项，更新 `astroPageForTab`/`astroTabForPage`/描述/分组；组成 12 工具。
- `AstroCalcHub.ets`/`AstroPanel.ets`：新 page 分支、`readyPages`、工具头部自动取标题/描述/分组、非地球提示/星体快切条；hub 卡片生成 `astro-tab-10/11`。
- `features/AstroEclipseTransit.ets`：收缩为日/月食 + 行星凌日（mode 0–2；非地球三模式），删除 `OccultationEventsPanel` 嵌入及卫星/预报 host 回调/类型 import；保留全部日月食/行星凌日行为、详情、食域地图、跳转。
- 抽离 `features/AstroSatelliteTransits.ets`：搬运 `OccultationEventsPanel` 卫星分支（列表卡/详情/筛选弹窗/地图预览/全屏地图/本地重算/跳转），保留现有 `.id()` 与样式；保留自定义 TLE/目标多选/半径/天数/高度等。
- 新建 `features/AstroOccultationCalc.ets`：过渡期承载现 forecast 导入列表/详情/弹窗/地图/本地重算；之后删除/瘦身 `OccultationEventsPanel.ets`。
- `AstroCalcController`/`MainWindowNativeNode`：`selectAstroTab` 支持 0–11 与加载映射（tab 10→`loadSatelliteTransits`；tab 11→过渡 `loadOccultationForecasts`）；`selectEclipseMode` 仅 0–2；`setAstroEclipseMode 3/4` 重定向 tab 10/11；`selectOccultationEvent`/`openOccultationDetail`/`cycleOccultationEvent`/`setOccultationMapFilter`/`setOccultationMapLayer`/`gotoOccultationEvent`/`openOccultationOptions`/`closeOccultationOptions` 等按当前工具页或事件 kind 分发；`getAstroPanelState`/保存恢复兼容。
- 测试/文档：更新 `test-ohos-astro-hub.mjs`（12 工具/新 features/窄 host 断言）、`test-ohos-astro-motion.mjs`、`test-ohos-occultation-bands.mjs` 等；UI contract 基线新增 anchors；`CLI.md` 更新；`CHANGELOG.md`。

**验收：** Hub 事件与历法出现三个索引项，`setAstroTab 7/10/11` 落点正确、映射可逆；日月食/行星凌日（含非地球、食域地图、最佳点跳转）无回归；卫星凌掩（含本地重算/全屏地图/跳转）无回归；forecast 过渡页行为不变；旧 `setAstroEclipseMode 3/4` 可用且 tab 7 不再显示卫星/掩星标签；UI contract/命令目录/i18n/相关测试通过；HAP 构建 + 真机语义走查三页。

### 17.4 切片 2：状态/控制器与跨平台内核整理（行为不变）

**改动：**

- 抽离 `state/SatelliteTransitStore.ets` + `capability/SatelliteTransitController.ets`、`state/OccultationPredictStore.ets` + `capability/OccultationPredictController.ets`（最终命名实现定）；迁移 `AstroStore` 卫星/预报字段与 `AstroCalcController` 对应方法/命令；`AstroStore.eclipseMode` 收缩 0–2；`AstroCalcController` 保留工具路由与轻量上下文；`MainWindowNativeNode` 仅控制器接线，不新增私有业务方法簇（目标 ≤12,000 行，当前 14,401 行，需下降/至少不增）。
- 纯派生（筛选/卡片格式化/事件适配/参数摘要/默认值）进 `common/derive/`；控制器不 import ArkUI/`@ohos.*`/`getUIContext()`、不接收整 store、自持计时/取消；host 接口最小化；遵守 `AGENTS.md` 边界规则。
- 原生：新 `src/core/occultation/` 共享/引擎模块（见 §4.2）：把 `StelOhosOccultationEngine` 的几何/卫星凌掩/预报存储重算改为跨平台中性实现；`SatelliteTransitEngine` 接收 TLE/OEM/卫星参数中性输入，不再 include `plugins/Satellites/src/*`；OHOS 薄适配在 `StelMainView.cpp`/`StelOhosCommandCatalog.hpp`；命令名/JSON 输出兼容；去掉中文硬编码、`STELLARIUM_OHOS_OFFLINE`、`ohos` 前缀（适配层除外）；schema/source 中性化并兼容旧格式读取；为共享工具添加独立单测，`Satellites` 所需访问器经适配/单独上游小改动。
- 清理 `OccultationEventsPanel.ets` 残留（若已抽空则删除）；理顺共享 UI 依赖。

**验收：** 现有 occultation/eclipse/astro/卫星测试全过；新增控制器/派生/核心单测；真机三页功能、全屏地图、详情深链无回归；宿主行数不增或下降；UI contract/命令目录/i18n 通过；核心模块无插件/OHOS 头文件依赖（代码检查断言）。

### 17.5 切片 3：「掩星计算」页——月掩星本机预报（`LOCAL` 阶段 1）

**改动：**

- 数据：原生 `StarCatalogIndex` 从随包 `stars/hip_gaia3/defaultStarsConfig.json` 与已启用 `stars_0..4*.cat` 运行时构建共享记录存储（源版本 v27）；`StellariumResourceBootstrap.ets` 仅清理旧版星表 bin 残留；索引缺失/损坏明确报错（不静默降级），旧 benchmark 结果固化在 `scripts/fixtures/occultation-star-catalog-v1.json`。
- 原生 `OccultationPredictor`（月掩星）：ELP82 月球表/采样、星索引检索、站点顶心几何、D/R 根求解、月相/PA/CA/高度/太阳高度；异步分片任务（进度/取消/超时/缓存）+ CLI 命令（§14.1）；数据状态命令。
- UI `AstroOccultationCalc.ets` 替换为月掩星本机计算：
  - 类型切换（月掩星/小行星掩星——小行星在切片 4 前禁用/占位）；主按钮「计算预报」/「取消计算」+ 进度；「筛选选项」弹窗；参数摘要行；数据版本行（星表/ELP82 平均月缘）；无导入主按钮。
  - 筛选弹窗月掩星字段（§5.7）：时间范围、极限星等、最低目标高度、太阳高度上限、仅本地可见等；草稿语义（取消丢弃、确定应用并重算）。
  - 结果卡：沉浸式 `OccultationTransitDiagram`（`lunar-occultation`，月相 + 恒星轨迹/弦线）+ 状态徽章（本地可见/近掠候选）+ 日期时间、D/R、时长、目标高度、日月距/月相/太阳高度；点击详情。
  - 详情页：示意图题图（`↑N` 徽章）+ 恒星/波列/接触/高度/日月距/月相/置信度（平均月缘）+ 地图预览/全屏（可见半球/夜半球/观测点等，V1 总掩不画窄带）+ 跳转；数据来源/版本/平均月缘提示。
  - 外部预报收进筛选弹窗「外部预报（可选）」，保留导入/来源/版本/本地重算/来源徽标；空状态/主入口不再提导入。
  - 缓存：站点+坐标+参数+数据版本；切回即时显示；修改位置/筛选重算；不联网/不上传位置。
- 测试：更新 `test-ohos-occultation-bands.mjs`（旧 forecast UI 断言迁移到可选入口）、`test-ohos-local-occultation-predict.mjs`（新：索引元数据/请求筛选/卡片详情断言/空状态/取消/CLI 字段/无导入主入口回归）；核心月掩基准脚本（对照 Occult4/Horizons 参考，开发期外部校验，不随运行时联网）。

**验收：** 真机选择任一地球站点、30 天默认筛选 2–3 s 内完成/可取消；有结果与无结果状态正确；随机事件与 Occult 4/独立星历核对在平均月缘误差内；星等/时间/高度/太阳高度筛选生效；卡片/详情/示意图/地图/跳转符合视觉规范；外部预报可选入口可用且不是主入口；无新增网络；UI contract/命令目录/i18n/测试/构建/真机通过。

### 17.6 切片 4：「掩星计算」页——小行星掩星本机预报（`LOCAL` 阶段 2）

**改动：**

- 数据：schema + 生成脚本 `scripts/build-occultation-asteroid-pack.py` 与随包精选数据包（约 200～500 颗，范围/许可确认后定稿）+ 元数据/许可/署名/校验；`OccultationPredictor` 端侧受摄积分、分段缓存；全天星索引（原型定规模，见 §7.2.1）。
- 原生：小行星视位置/亮度/角直径/时变、星候选检索、最小角距、三维圆柱-椭球带形（中心线/南北界/不确定区）、站点距离/带内判据/本地接触/时长/弦长/星等下降/高度/太阳高度/置信度/概率（仅 σ 可靠时）；异步任务（按目标/时间片进度/取消）；CLI 命令支持 `kind:"asteroid-occultation"` 及筛选字段；数据状态命令。
- UI：小行星筛选弹窗字段（极限星等 8–12、距带 100/300/500 km、最短持续、最小直径、最小星等下降、编号/名称、目标/太阳高度、时间范围、仅本地可见/含带外）；卡片（恒星 + 遮掩体轨迹/示意、状态徽章「带内可见 / 距中心线 X km / 带外」、最大时长/星等下降/带宽/高度/太阳/月光）；详情（恒星/小行星参数、带中心线/宽度、站点距离/接触/置信度/数据包历元年龄、地图中心线/南北界/不确定区（有 σ）、跳转）；无 σ 不显示伪造 Rank/概率；数据窗口/过期降级提示。
- 测试/验证：传播与 Horizons 校验点、带形/站点条件与公开事件/Occult 对照、性能预算、数据许可核对、`test-ohos-local-occultation-predict.mjs` 扩展、真机走查；文档/CHANGELOG。

**验收：** 小行星数据包范围/许可确认；无网络可完成筛选范围计算；已知事件带/时长/站点条件量级一致；无 σ 不伪造概率/Rank；过期/缺失数据有明确降级；性能/内存达预算；测试/UI contract/构建/真机通过。若后续启用自建镜像数据包更新，须先登记 `NETWORK-INVENTORY.md`/`network-sources.json` 并完成国内镜像/隐私/回退评审（默认 V1 随包离线）。

### 17.7 切片 5：清理与回归

**改动：**

- 删除切片 1 过渡保留的旧 5 模式兼容代码与死状态（旧 `eclipseMode 3/4` 内部分支、`OccultationEventsPanel.ets` 残留、旧 forecast 主入口等）；保留必要的 CLI 别名（`setAstroEclipseMode 3/4` → tab 10/11）与旧 UI anchors 迁移策略并写入 `CLI.md`。
- 清理过渡期不再使用的 store 字段/控制器方法/派生分支/死资源与注释；复核切片 2 控制器、store、derive 边界与宿主行数（不增或下降）。
- 全量相关测试（occultation/eclipse/astro/卫星/Hub/CLI/本机预测/UI contract/命令目录/i18n）+ 完整构建 + 真机双类型（月掩星/小行星掩星）与本机预报数据包走查（含无网络、空结果、取消、缓存、详情/地图/跳转）。
- 更新 `ui-contract-baseline.json`、`CLI.md`、本文档与 `CHANGELOG.md`。

**验收：** 旧 5 模式死代码与死状态移除，CLI 兼容别名与旧 UI anchors 迁移不回归；全量相关测试/完整构建/UI contract/命令目录/i18n 通过；真机月掩星与小行星掩星两类预报及数据包走查通过；无新增网络。

### 17.8 切片 6：事件通知与系统触达（原 D/E 步骤）

**改动（保留原 D/E 设计）：**

- **D 订阅/提醒/系统触达：**
  1. 扩展 `NotificationController`/`AstronomyReminderService`/`AstronomySubscriptionPolicy`：事件级规则（kind/target、距中心线、目标高度、最高太阳高度、最短时长、最低星等下降/Rank（仅外部源）、提前量、勿扰、站点），滚动窗口与 revision 重排；保留现有天象/卫星主题订阅。
  2. `CalendarKitService`（未接入）：用户主动“加入日程”时申请权限、写入/更新/删除/去重、拒绝 `.ics` 回退；批量需逐条确认。
  3. `GeofenceService`（未接入）：首版站点圆形围栏（半径 500–2000 m，默认 800 m）、后台定位权限引导/拒绝降级、过期/取消/权限撤回清理；走廊近似（最多 8 圆/事件）V1.1；总活动围栏 ≤24 并实测、不常驻定位。
  4. 扩展 `AstronomyCardService`/`form`：掩凌卡片（`sky_instrument_occultation_card`，2*4/4*4，快照仅轻量字段，无事件/过期/低置信度状态，不初始化 Qt/不联网）；`QAbility` 事件级深链与隐私门禁后路由恢复。
  5. 验收：权限矩阵、勿扰、代理提醒权益缺失降级、通知/卡片/日程深链、revision 更新、系统删除日历/围栏清理。
- **E 后台刷新与服务端可选：**
  1. `WorkScheduler`（未接入）只做下载/校验/缓存/`computePending`（不初始化 Qt、不生成路径、不注册大量提醒）；前台启动/回前台补偿本地计算并刷新卡片/提醒；2 分钟内结束、失败可恢复；不承诺每日。
  2. 服务端可选：静态镜像/清单/哈希/签名/回退；如获授权部署每日派生事件目录（不接收精确位置/设备 ID、不开放新公网端口、`SERVER-SECURITY.md`）；服务端产物 `/v1/occultation/manifest.json`、派生事件 JSON；卫星走廊仍推荐客户端本地算（服务端仅可选候选窗口）。
  3. 性能/弱网/长期稳定性/本地化/可访问性收口；验收断网/弱网/进程被杀/重启/时区变化/数据更新旧版回退。
- 新增/变更的网络行为（订阅数据源、服务端可选目录、后台下载等）须先登记 `NETWORK-INVENTORY.md` 与 `network-sources.json`；权限均用户主动触发，拒绝有本地降级。

**验收：** D/E 权限矩阵、勿扰、代理提醒权益缺失降级、通知/卡片/日程深链、revision 更新、系统删除日历/围栏清理均通过；`WorkScheduler` 不承诺每日且失败可恢复；断网/弱网/进程被杀/重启/时区变化/数据更新旧版回退通过；无未登记网络行为。

### 17.9 切片 7：上游化

**改动：**

- 按 §4.2 从独立核心引擎与单测开始拆小 PR：① 卫星凌掩核心（几何/SGP4→MOD/走廊/本地量/天球 PA，中性 TLE 输入）；② 预报存储与本地重算；③ 本机预测器（月掩星/小行星，切片 3/4 完成后）。每个 PR 自包含、附上游风格单测与公开参考/合成样例；不携带 OHOS UI/CLI/宏/硬编码中文/旧 schema 前缀。
- 上游所需 `Satellites` 访问器（如 `getRcs()/isIssPlatform()`）单独小 PR 或由适配层自算；核心不得反向依赖插件（§4.2）。
- 上游打包（核心模块 + 桌面 GUI 或薄插件）另议；如产品最终要求插件中心条目，仅加一个无头 `Occultation` 薄包装（§4.2），不复制核心代码。
- 维护上游 PR 描述与回馈清单，不改变 OHOS 行为与命令。

**验收：** 各小 PR 可独立编译/单测通过并进入上游评审；核心模块无 `plugins/`、`@ohos`、Qt GUI、`STELLARIUM_OHOS_OFFLINE`、硬编码中文依赖（代码检查断言）；OHOS 侧回归无变化；如加薄插件，仅包装核心且不复制代码。

---

## 18. 风险与待决事项

### 18.1 风险

| 风险 | 影响 | 概率 | 缓解 |
| --- | --- | --- | --- |
| 数据许可不明确（MPC/JPL/Gaia/直径来源/外部预报；TLE 已通过镜像解决） | 无法随包/镜像/商用 | 中（TLE 已缓解，小行星数据包/外部预报仍高） | TLE 镜像保留署名/历元/校验；小行星/星表数据包发布前完成许可核对或仅随包最小可用集/用户导入；外部预报仅可选对照；未授权不随包 |
| Hub 拆分/CLI 迁移漏改 mode 3/4 分支 | 旧命令串台/回归 | 中 | 冻结映射表（§2.2/§14.1）；page/tool 单一判断入口；切片 1 行为不变测试；旧别名回归；全量相关测试 |
| 混合 `OccultationEventsPanel` 共享状态/地图互相影响 | 拆分后卫星/掩星状态串 | 中 | 按分支边界拆组件，共享纯派生/示意图/地图覆盖，不共享状态；切片 2 独立 store/controller |
| 宿主 `MainWindowNativeNode.ets` 已 14,401 行（目标 ≤12,000，禁止新增特性/私有簇） | 边界恶化 | 高 | 新功能全部进 feature/store/controller/derive；宿主仅接线；每切片检查净行数 |
| UI 契约 anchors 丢失/改名 | 跨会话自动化回归失败 | 中 | 移动组件保留原 `.id()`；`check-ohos-ui-contract.mjs` 强制；基线仅必要新增/迁移 |
| 跨平台内核仍耦合 Satellites 插件/硬编码中文/OHOS 宏/schema | 无法编译到 PC/上游退回 | 中 | 切片 2 先解耦中性输入/适配层/兼容旧 schema；代码检查断言；独立单测；上游小 PR（切片 7） |
| 小行星数据包规模/轨道精度/形状模型不足 | 漏报/误报/带宽偏差 | 中 | 精选大/亮/近地目标；端侧受摄传播 + Horizons 校验；无 σ 不伪造 Rank/概率；数据历元年龄/置信度/过期降级；V2 形状/数据更新另评 |
| 月掩平均月缘误差/掠掩地形缺失 | 掠掩带偏移/接触误差 | 中 | V1 标平均月缘/近掠候选；V2 LOLA/Watts 月缘；事件前复核 |
| 本机预报性能（30 天/300 小行星）不达标 | UI 卡顿/超时 | 中 | 分片+进度/取消；预采样 ELP 表/积分缓存/分桶索引；§5.9 预算原型后校准 |
| 现有食域地图通用覆盖物/多事件性能超限 | 地图卡顿/超限 | 中 | 沿用双态/离线回退；限制同时显示事件数、简化几何、选中高亮；真机实测上限 |
| 跨境坐标转换错误 | 带形整体偏移 | 中 | WGS84 唯一源；现有转换边界 + 跨境/反经线回归；必要时分段裁剪 |
| WorkScheduler 不按日执行/代理提醒权益未批 | 数据不更新/后台提醒不可靠 | 高/中高 | 前台补偿；卡片过期提示；服务端可选；普通通知预览/明示限制/不伪造 |
| TLE 过期/路径偏移 | 用户去错地点 | 高 | CSS/ISS OEM 优先，窗口外回退 TLE；年龄/置信度与轨道来源标注；事件前复核；过期停止提醒；不伪造 OEM |
| 地理围栏仅圆形/后台定位被拒 | 无法精确带内/围栏不工作 | 高 | 站点围栏优先；走廊圆链近似并明示；权限解释/降级/不反复弹 |
| 日历重复/用户删除/地图覆盖物过多/网络隐私合规/太阳安全/中国地图地名合规 | 重复提醒/脏数据/卡顿/审核或安全风险 | 中～高 | 映射表/更新删除/not found 清理；过滤/简化/实测；NETWORK-INVENTORY/隐私/数据最小化；强太阳警告/禁指；官方底图/表述/评审 |

### 18.2 待决事项

1. **原 tab 7 范围与命名**：是否继续保留行星凌日（水星/金星）及全部非地球模式？名称保持「食凌现象」还是改「日月食与行星凌日」？
2. **插件最终形态**：采用推荐的**内核模块**（不做插件），还是需要在插件中心出现一个共享无头 `Occultation` 薄插件？两个独立插件不推荐。
3. **「掩星计算」过渡方式**：切片 1 先以旧 forecast 导入列表过渡，还是拆分上线时直接隐藏未完成部分直至切片 3/4？
4. **本机预报默认值**：月掩星默认时间范围 30 天、星等 ≤9.0 还是 ≤10.0？是否首版仅恒星、月掩行星 V2？
5. **小行星数据包范围/许可**：首版约 200～500 颗（大/亮主带 + 亮 NEA）是否接受？JPL Horizons/MPC/直径来源再分发许可核对；是否接受随包数据包扩展。
6. **小行星数据更新**：V1 仅随包离线，还是同时设计 V2 自建镜像增量更新（需登记 `NETWORK-INVENTORY.md` 与国内镜像评估）？
7. **外部导入去留**：确认降级为筛选弹窗内「外部预报（可选）/对照」，还是彻底移除导入界面仅保留后端兼容？
8. **观测工作流范围**：本次先只做预报（列表/详情/地图/站点重算），观测计时/上报/多站点/星野图/月面图放后续/V2，是否接受？
9. **切片 6（原 D/E 步骤）待决**：是否部署服务端每日任务；是否接受后台定位“始终允许”引导；日历写入默认日历/专用日历/批量策略；地图底图浅色/深色风格；高程基准 MSL 近似是否可接受；是否支持分享/导出带形；订阅呈现方式（复用现有通知设置结构）。
10. **外部预报/服务端派生数据许可**：IOTA/ILOC/LuckyStar 等再分发边界；若未来提供外部预报下载/镜像，是否仅服务端派生事件而非原始数据。

---

## 19. 参考资料

### 产品/事件

- CalSky（Wikipedia）：https://en.wikipedia.org/wiki/CalSky
- CalSky 后继站：https://calsky.io/
- Transit-Finder 帮助：https://transit-finder.com/help
- Transit-Finder 主站：https://transit-finder.com/
- Occult 4 / OccultWatcher（IOTA）：https://occultations.org/
- 本地参考：《掩星软件OCCULT使用指南》（张学军，2019-10-21，`harmonyos/掩星软件OCCULT使用指南,天体收藏家.html`）

### 日食/掩星

- NASA Five Millennium Canon of Solar Eclipses：https://eclipse.gsfc.nasa.gov/SEcat5/SEcatalog.html
- NASA 2027-08-02 日全食路径表：https://eclipse.gsfc.nasa.gov/SEpath/SEpath2001/SE2027Aug02Tpath.html
- NASA Besselian elements 概览：https://eclipse.gsfc.nasa.gov/SEcat5/beselm.html
- IOTA（International Occultation Timing Association）：https://occultations.org/
- IOTA 2026 月掩/掠掩手册：https://occultations.org/publications/rasc/2026/lunar26.pdf
- GRAZPREP 手册：https://occultations.org/publications/rasc/2025/GRAZPREP5p0Manual.pdf

### 轨道/星表数据

- CelesTrak 使用政策：https://celestrak.org/usage-policy.php
- CelesTrak GP 数据格式：https://celestrak.org/NORAD/documentation/gp-data-formats.php
- Space-Track：https://www.space-track.org/
- IAU Minor Planet Center 数据页：https://www.minorplanetcenter.net/data
- JPL SBDB：https://ssd.jpl.nasa.gov/tools/sbdb_lookup.html
- JPL Horizons：https://ssd.jpl.nasa.gov/horizons/
- Gaia 数据：https://www.cosmos.esa.int/web/gaia

### HarmonyOS

- Map Kit 模块说明：https://developer.huawei.com/consumer/cn/doc/harmonyos-references/map-module-desc
- Map Kit 坐标纠偏：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/map-convert-coordinate
- Map Kit 隐私：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/map-personal-privacy
- Location Kit 地理围栏：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/geofence-guidelines
- geoLocationManager API：https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-geolocationmanager
- WorkScheduler：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/work-scheduler
- WorkSchedulerExtensionAbility：https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-workschedulerextensionability
- 代理提醒：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/agent-powered-reminder
- reminderAgentManager API：https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-reminderagentmanager
- Notification Kit：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/notification-overview
- Calendar Kit：https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-calendarmanager
- Form Kit：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/formkit-overview
- Push Kit 限制：https://developer.huawei.com/consumer/en/doc/HMSCore-Guides/restrictions-0000001050040064

### 项目内文档

- `docs/harmonyos/CLI.md`
- `docs/harmonyos/CHANGELOG.md`
- `docs/harmonyos/NETWORK-INVENTORY.md`
- `docs/harmonyos/server/SERVER-SECURITY.md`
- `docs/harmonyos/specs/ASTRONOMY-CALENDAR.md`
- `docs/harmonyos/specs/NATIVE-ASTRONOMY-CALENDAR.md`
- `docs/harmonyos/specs/ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md`
- `docs/harmonyos/specs/ASTRO-CALC-MOTION.md`
- `docs/harmonyos/specs/SATELLITE-PANEL-ORBIT-UX.md`
- `docs/harmonyos/research/NOTIFICATION-AND-FORM-ROADMAP.md`
- `docs/harmonyos/research/SATELLITE-TRANSIT-SHADOW-ROADMAP.md`
- `docs/harmonyos/specs/TOUCH-PICKING-OPTIMIZATION.md`
- `docs/harmonyos/json/ui-contract-baseline.json`

---

## 附录 A：事件 JSON 示例

### A.1 卫星凌日（已落地格式）

```json
{
  "id": "occl:satellite-solar-transit:sun:25544:20261027T001020Z",
  "revision": "tle-2026-12-17T06:00Z|geom-3",
  "kind": "satellite-solar-transit",
  "subtype": "solar",
  "title": "ISS 凌日",
  "titleKey": "occ_satellite_solar_transit",
  "titleArgs": { "satellite": "ISS", "target": "sun" },
  "occulter": { "id": "25544", "name": "ISS (ZARYA)", "type": "satellite" },
  "target": { "id": "sun", "name": "Sun", "type": "star" },
  "jd": 2461340.50625,
  "greatestJdUTC": 2461340.50625,
  "startJdUTC": 2461340.50624,
  "endJdUTC": 2461340.50626,
  "timeZone": "Asia/Shanghai",
  "separationDeg": 0.0012,
  "transitRadiusDeg": 0.0041,
  "targetAltitudeDeg": 48.0,
  "targetAzimuthDeg": 210.0,
  "sunAltitudeDeg": 31.0,
  "satelliteRangeKm": 540.0,
  "satelliteSpeedKmS": 7.6,
  "durationSec": 0.47,
  "localVisible": true,
  "skyOffsetPositionAngleDeg": 222.4,
  "skyTrackPositionAngleDeg": 132.4,
  "skyDirectionSource": "computed",
  "geometricTransit": true,
  "tleEpoch": "2026-12-17T05:12:00Z",
  "tleAgeDays": 0.4,
  "confidence": "high",
  "source": {
    "provider": "local-tle-sgp4",
    "product": "Stellarium satellite transit",
    "version": "ohos-sgp4",
    "license": "TLE catalog terms",
    "attribution": "Satellite TLE catalog (configured sources / local import)"
  },
  "band": {
    "centralPath": [[22.5350, 114.0460], [22.5520, 114.0660]],
    "north": [[22.5380, 114.0460], [22.5550, 114.0660]],
    "south": [[22.5320, 114.0460], [22.5490, 114.0660]],
    "bestPoint": { "latitude": 22.5431, "longitude": 114.0579 }
  }
}
```

> 数值仅示意字段结构，不是可用真实预报；实际以原生命令输出为准。

### A.2 本机月掩星预报项（切片 3 计划）

```json
{
  "id": "occl:lunar-occultation:hip-12345:moon:20270104T183015Z",
  "kind": "lunar-occultation",
  "source": "local",
  "jd": 2461400.2636,
  "target": { "id": "HIP 12345", "raDeg": 120.5, "decDeg": 20.2, "mag": 7.3 },
  "occulter": { "id": "moon", "name": "Moon", "angularDiameterArcsec": 1820.0 },
  "durationSec": 48.2,
  "separationArcsec": 482.0,
  "ingressJd": 2461400.2633,
  "egressJd": 2461400.2638,
  "targetAltitudeDeg": 38.0,
  "sunAltitudeDeg": -14.0,
  "moonIllumination": 0.38,
  "contactPaDeg": 72.0,
  "cuspAngleDeg": 35.0,
  "confidence": "high",
  "dataEpoch": "hip-gaia3-v27 / ELP82 mean-limb",
  "note": "mean-limb"
}
```

### A.3 本机小行星掩星预报项（切片 4 计划）

```json
{
  "id": "occl:asteroid-occultation:gaia-dr3-123456:433:20270115T221500Z",
  "kind": "asteroid-occultation",
  "source": "local",
  "jd": 2461403.9271,
  "target": { "id": "Gaia DR3 123456", "raDeg": 45.2, "decDeg": -10.5, "mag": 10.2 },
  "occulter": { "id": "433", "name": "(433) Eros", "diameterKm": 16.8,
    "angularDiameterArcsec": 0.08, "mag": 12.1, "distanceAu": 1.3 },
  "maxDurationSec": 3.2,
  "dropMag": 2.1,
  "bandWidthKm": 17.0,
  "uncertaintyKm": 0.0,
  "distanceToCenterKm": 0.0,
  "inBand": true,
  "ingressJd": 2461403.92708,
  "egressJd": 2461403.92712,
  "localDurationSec": 3.2,
  "targetAltitudeDeg": 42.0,
  "sunAltitudeDeg": -18.0,
  "confidence": "medium",
  "dataEpoch": "asteroid-pack-v1@2026-12-01",
  "note": "sphere-equivalent-diameter; orbit sigma unavailable"
}
```

## 附录 B：地图页关键文案

| key | 中文 | 英文 |
| --- | --- | --- |
| `occ_map_title` | 掩凌地图 | Occultation map |
| `occ_map_all` | 全部 | All |
| `occ_map_only_solar` | 仅凌日 | Solar only |
| `occ_map_only_lunar` | 仅凌月 | Lunar only |
| `occ_map_only_planet` | 仅凌行星 | Planet only |
| `occ_map_only_selected` | 仅选中 | Selected only |
| `occ_map_hide_centerlines` | 隐藏中心线 | Hide centerlines |
| `occ_map_hide_observer` | 隐藏观测点 | Hide observer |
| `occ_map_close` | 关闭地图 | Close map |
| `occ_map_recalculate` | 在此点重新计算 | Recalculate for this location |
| `occ_map_centerline_distance` | 距中心线 | Distance from centerline |
| `occ_map_data_age` | 数据年龄 | Data age |
| `occ_map_low_confidence` | 低置信度，事件前请复核 | Low confidence; recheck before event |
| `occ_map_outside_band` | 当前点不在带内 | Outside the band |
| `occ_map_solar_warning` | 禁止裸眼/无滤光片观测太阳 | Never view the Sun without a certified filter |
| `occ_map_fallback` | 在线地图不可用，显示离线示意 | Online map unavailable; showing offline schematic |
| `occ_map_legend_radius` | 品红圈=当前搜索半径 | Magenta = search radius |
| `occ_event_add_calendar` | 加入日程 | Add to calendar |
| `occ_event_arrival_reminder` | 到达提醒 | Arrival reminder |
| `occ_event_subscribe` | 订阅提醒 | Subscribe |
| `occ_event_view_sky` | 在星图中查看 | View in sky |

## 附录 C：实施检查清单

- [ ] 现有基线回归通过：日/月食列表/详情/食域地图/最佳点与本地/月食查看/星轨过场/天象日历卡片复用；行星凌日卡与真实方向；卫星凌掩全流程；现有 `test-ohos-*` 测试。
- [ ] Hub 拆分：tab 7/10/11 落点与映射、12 工具、旧 `setAstroEclipseMode 3/4` 别名、旧状态迁移、非地球提示、旧 `.id()` anchors 保留、`check-ohos-ui-contract.mjs` 更新通过。
- [ ] 状态/控制器拆分：独立 store/controller、纯派生、控制器边界（不 import UI/`@ohos`）、宿主行数下降/不增。
- [ ] 跨平台内核：`src/core/occultation/` 无插件/OHOS 依赖、无 `ohos` 前缀/硬编码中文/`STELLARIUM_OHOS_OFFLINE`、TLE 中性输入单测、旧 schema 兼容、上游 PR 拆分准备。
- [x] 月掩星本机预报：运行时 `StarCatalogIndex`（hip_gaia3 源星表、许可/署名、lunar/sky 视图）、ELP82 与站点 D/R/PA/CA/月相、筛选弹窗/计算取消进度/卡片/详情/地图/跳转、外部预报可选入口、Occult/Horizons 基准、性能预算、无网络。
- [ ] 小行星本机预报：精选数据包/许可/历元/σ、受摄传播/Horizons 校验、全天星索引、带形三维求交、站点条件、筛选弹窗/卡片/详情/地图/跳转、无 σ 不伪造 Rank/概率、过期降级、性能预算。
- [ ] 数据许可/署名/镜像边界确认；未授权数据不随包；新增网络端点登记 `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json`；隐私政策/离线回退一致。
- [ ] 代理提醒权益/上限/点击路由；无权益明示；现有天象/卫星订阅不回归；Calendar Kit 权限/写入/更新/删除/去重（未接入）；`addGnssGeofence` 前后台/权限/通知/清理（未接入）。
- [ ] 坐标/跨境/反经线/时区/海拔测试；地图多带叠加/过滤/点选/性能/离线双态；品红搜索半径圈与图例文案。
- [ ] 太阳安全提示/望远镜禁指（如接入）；通知/卡片/日程/详情均覆盖太阳事件。
- [ ] `node scripts/check-ohos-ui-contract.mjs`、`scripts/check-ohos-command-catalog.mjs`、`scripts/check-ohos-i18n.mjs`、相关 `scripts/test-ohos-*` 与构建/真机语义走查通过。
- [ ] 中国地图/地名/边界与民族/文化表述合规评审。

## 附录 D：2026-12-19 行星凌日分片、统一跳转与月掩星/IOTA 对齐

- **行星凌日分片：** `src/StelMainView.cpp` 的 `getPlanetaryTransits`（Earth 与非 Earth 分支）改为可恢复 `OhosPlanetaryTransitJob`，按候选/合相处理并以 slice timer 返回 `pending/progress/total`；ArkTS `AstroCalcController.loadPlanetaryTransits()` 改用 `requestLongRunning` 并显示进度，切换范围/离开面板时取消原生任务。
- **统一事件接口：** 行星凌日经 `occultationEventFromPlanetaryTransit()` 补齐 `firstContactJd/middleJd/lastContactJd`、`ingressJd/egressJd` 与行星搜索 id，详情页复用事件跳转计划 `occultationJumpPlanForEvent`；点击列表进入详情，不再走 `jumpToJdSmooth` 旧路径。
- **事件跳转暂停时间：** `TimeTransitionController.animate()` 新增完成时 `holdPaused` 模式；空间站凌日、月掩星/预报、行星凌日查看与模拟观测在到达事件时刻后显式 `setTimeRate(0)`，不再恢复旧速率导致越过事件。月掩星默认查看跳到 `startJd`（掩始优先），详情提供“查看开始/查看结束”。
- **统一事件查看架构：** 新增 `common/derive/occultationView.ets` 的 `OccultationViewRequest` 及 builders（日月食/行星凌日/掩星预报/卫星/地图点选/食相模拟）；三个控制器和地图模拟统一走 `executeOccultationView` hook，宿主单一 `executeOccultationView(request)` 统一处理 static/animated 时间、stay/event-best/map-point 地点、对象选择/视场、卫星轨迹与落地横幅；旧 `viewEclipseAtLocation`/`simulateEclipseAtLocation` 为薄兼容适配。
- **空间站凌掩统一查看入口：** 详情“当前地点/前往走廊点”与地图“模拟此地观测”经 `occultationViewFromSatellite()`/`occultationViewFromMapSelection()` 生成同一请求形状，进入静态事件时刻并暂停、按需瞬态切换观测点、开启卫星提示与轨道线（`orbitLines`）、选中卫星居中并设置视场，使静态时间下可见卫星轨迹。
- **月掩星海拔与 IOTA 对齐：** `computeOccultationForecastLocal`、probe、CLI 与卫星本地重算统一传 `altitudeM/altKm`；站心几何保持 WGS84 椭球+站高；本机局部重算恒星方向补上周年光行差（与主预报路径一致），月缘仍为平均月缘并在近掠事件提示需月缘地形确认。
- **可见性提示与图示：** 新增 `occultationVisibilityHint()`，对全球可见但当前地点不可见的月掩/凌日事件在列表状态与详情提示；本机月掩星事件输出 `skyTrackPositionAngleDeg/skyOffsetPositionAngleDeg/minimumSeparationDeg/observerAltitudeM`，`occultationDiagramModel()` 按真实最小角距/月视直径/轨迹角绘制月掩轨迹（遮挡虚线 + D/R 目标点），不再固定 90°/0.42 或套用卫星箭头。
- **IOTA 指引与外链：** 掩星详情提供离线 IOTA 观测指引及“IOTA 官网/月掩星手册”按钮，用户点击后经既有 `openExternalUrl` 交给系统浏览器；`occultations.org` 加入 `UrlSafetyGuard` 可信域名，并登记 `network-sources.json`、`network-localization.json` 与 `NETWORK-INVENTORY.md`。

## 附录 E：2026-12-19 天文计算系统时间起点与空间站凌掩设置持久化

- **系统时间起点：** 新增 `currentSystemJD()`（`common/derive/astro.ets`）；`AstroCalcController` 的 RTS 日期表/星历/曲线/可观测/食相/行星凌日/天象/月相/行星距离，以及物体位置、行星实时数据、年历、今夜/WUT、日心/目录位置、天文上下文全部将 `jd` 设为设备当前系统时间，不再读取星图仿真时间 `getState`。原生 `getAlmanac/getObjectPositions/getRTS/getPlanetCalc/getTonightEvents/getWutTargets/getHeliocentricEclipticPositions/getCelestialPositions/getAstroCalcContext` 支持可选 `jd` 并在 `OhosCalculationJDScope` 内临时切换、结束恢复星图 JD 与视角；未传 `jd` 的既有调用（时间栏等）保持原语义。
- **空间站凌掩设置持久化：** `SatelliteTransitController` 输出/恢复设置快照（`selectedSats/targets/customIds/radiusKm/days/minAltitudeDeg/localVisibleOnly`）并经 `persistSatelliteTransitSettings` hook 写入 Preferences；宿主启动异步恢复，若面板已按默认设置加载则自动重扫；筛选弹窗确认与本地可见开关均保存；修正卫星页筛选弹窗草稿读取 `satelliteStore.localVisibleOnly` 而非共享预报 store。
- **统一入口回归：** 详情跳转（`occultationViewFromSatellite`）与地图“模拟此地观测”（`occultationViewFromMapSelection`）继续统一经宿主 `executeOccultationView` 进入静态事件时刻 + 暂停 + 卫星轨迹（`hints`、`orbitLines`）。


## 附录 F：2026-12-19 掩星分类、行星凌日统一详情/地图、接触时刻模板与可见区修复

- **掩星分类：** 顶层只保留遮掩体（月掩星/行星掩星/小行星掩星）；被掩天体类型在「筛选选项」弹窗按遮掩体动态选择（`occultation-predict-target-*`）：月=恒星/行星，行星=恒星/卫星（新增 `planet-star-occultation` 本机预报，使用运行时 `StarCatalogIndex` 全天视图 + VSOP87，几何圆盘，支持行星/恒星名称过滤），小行星=恒星。`OccultationPredictStore` 维护 `predictOcculter/predictTargetType` 与每类上次目标类型记忆；`OccultationPredictController` 按规范 predictor kind 缓存/计算，请求体带 `occulter/targetType`；`setOccultationPredictKind` 接受 `moon|planet|asteroid` 并兼容旧四 kind，`setOccultationPredictOptions` 支持 `occulter/targetType`。`getOccultationPredictorDataStatus` 增加 `planetStars`。
- **行星凌日统一：** `getPlanetaryTransits` 项补充 `subSolarLatDeg/subSolarLonDeg`；原生新增 `computePlanetaryTransitLocal` 与 QAbility `computeOccultationLocal kind=planetary-transit` 分支；`occultationEventFromPlanetaryTransit` 保留 C1–C4/可见性/日下点；tab 7 列表点击与统一 `openOccultationDetail(eventId)` 打开详情（题图、`OccultationContactStrip`、内嵌预览、全屏地图、查看按钮），全屏地图绘制事件时刻太阳照亮半球 + 昼夜线，点选地图计算当地接触。`gotoOccultationEvent` 覆盖行星凌日事件 ID/JD/首条。
- **接触时刻模板：** `common/derive/occultationContacts.ets` 定义角色顺序/标签（日月食、行星凌日 C1–C4、点源 D/Max/R、有限圆盘外切、卫星凌始/凌甚/凌终）且缺数据不伪造；`OccultationContactStrip` 用于日月食地图点选卡、通用掩星/凌日地图详情与各详情页。日月食 `OccultationEvent` 保留接触时刻与 eclipse map adapter 字段。
- **可见区修复：** 抽取 `common/derive/sphericalField.ts`（八分仪标量场提取）供 `EclipseContourBuilder.ts` 与 `occultationMap.ets` 共用；删除 `occultationVisibleHemisphere` 单一半球多边形，改由 `buildVisibleHemisphereLayer` 生成闭合填充（`geodesic:false`）与反经线切分轮廓；覆盖物新增显式 `geodesic/zIndex/layer/dashed`，渲染端移除猜测式切分并以渲染序号防止旧异步覆盖物残留；>30 事件保留选中事件；北/南界配对校验；`dayNight` 图例明确“可见区/昼夜线”。
- **旧接口清理：** 删除 `viewAstroEclipse`/`setAstroEclipseMap`/`setAstroEclipseDetail`、`openEclipseDetail`/`closeEclipseDetail`、`openPlanetaryTransitDetail`/`closePlanetaryTransitDetail`、`viewEclipseAtLocation`、`occultationViewFromLegacyParams`、`eclipseDetailJd`/`planetaryTransitDetailJd`；地图模拟回调改为事件驱动 `simulateEclipseAtLocation(event, lat, lon, label, targetJd)`；详情状态统一 `AstroStore.detailEventId`。
- **本机重算与不伪造：** 本机月掩星/小行星/月掩行星/行星掩恒星事件标记 `supportsLocalRecompute:true`，`computeOccultationForecastLocal` 可查最近本机结果并重算；行星掩卫星本机事件仅返回可见性 `limitedData:true`，不伪造接触。
- **真机测试修复：** ① 行星凌日 20 年超时：移除 `computeElements()` 中重复的 `core->update(0)`/行星位置重复计算；`loadPlanetaryTransits()` 同范围重复触发直接返回、切换范围取消旧任务，传 `isCancelled` 与 1800 次轮询预算；QAbility CLI `getPlanetaryTransits` 轮询预算 1200 次。真机 20 年 UI 约 15 s、CLI 约 9.2 s 完成。② 全屏地图点选：`CalendarEclipsePetalModal` 在线花瓣地图点击先经 `inverseMapPoint + rectifyCoordinate` 反算 WGS84（本地地球跳过），打开后 500 ms 内忽略穿透首击，避免误点选或 `0,0`；`toMapCoordinate` 本地地球模式跳过 GCJ 偏移。③ 新增 `openOccultationMap`/`closeOccultationMap` 语义命令与 `getAstroPanelState` 的 `planetaryTransit*`/`occultationMapOpen` 回读（面板开关经宿主发布）；`gotoOccultationEvent` 行星凌日事件 ID 不再被 tab 11 预报分支截获。④ 中文遮掩体名本地化（金星/木星等），行星掩恒星近掠说明改为几何行星圆盘文案。
- **验证：** ArkTS 与引擎构建通过（签名 HAP 851.7 MB）；定向 Node 回归 42/42（occultation-events 7、bands 13、astro-eclipse-map 6、local-occultation-predict 11、astro-sample-jobs 5）及 `test-ohos-astrocalc-multiworld.mjs` 通过，全量脚本 136/143（7 个既有无关失败），UI contract/命令目录/network-localization 通过；真机 `192.168.3.95:36717` 解锁验证：三类别与被掩天体类型动态筛选/记忆、行星掩恒星 7 天预报（1 事件）与本地重算、月掩星 7 天 25 事件与详情 D/Max/R 接触条、行星凌日 20 年 83/83 与统一详情 C1–C4 接触条/全屏地图 `dayNight` 可见半球/点选当地接触/统一事件跳转、在线地图 GCJ-02→WGS84 点选反算与预览轻点打开无穿透首击均通过。


## 附录 G：2026-12-19 掩星统一接触时刻选择、空间站凌掩仅凌甚与日月食地图导航

- **空间站凌掩：** 只保留凌甚接触（`occultationContactsForSatellite(maxJd, visible)`），卫星事件不再输出 `ingressJd/egressJd`，本地文字改为“本地凌甚 HH:MM:SS 最长 …”，详情/地图只显示单个凌甚时刻与本地可见状态。
- **掩星/通用地图接触时刻：** 本地优先统一接触条（本地 probe 完成显示本地接触并标注 `· 不可见`，未完成/未选点回退事件接触），`OccultationContactStrip` 可点击选中；底部模拟按钮显示 `模拟此地<时刻> ↗` 并把所选接触 JD 通过 `onSimulateGenericAtLocation(..., targetJd)` → `occultationViewFromMapSelection(..., targetJd)` 跳转到该时刻。预报详情顶部接触条同样本地优先统一并移除重复本地条。
- **列表布局：** `forecastListCard` 顶行移除类型徽章，优先完整显示时间，解决行星掩恒星长标题/状态徽章挤压时间的问题。
- **日月食地图导航：** 全屏地图探针卡并排增加 `eclipse-map-external-nav`，空态卡增加 `eclipse-map-external-nav-empty`；`CalendarEclipseMapCard`、`AstroEclipseTransit`（含凌日地图）、`AstroPanel`、`AstronomyCalendarPanel` 与宿主均接通 `openLocationSharePanel()`。
- **验证：** 定向 Node 测试 44/44（occultation-events 7、occultation-bands 14、astro-eclipse-map 7、local-occultation-predict 11、astro-sample-jobs 5）及 multiworld 通过；全量脚本 136/143（既有 7 个无关失败）；UI contract/command-catalog/i18n 通过；真机验证卫星仅凌甚、行星掩恒星列表时间完整、掩星地图统一接触条/选中时刻摘要/模拟按钮文案与跳转 JD、日月食地图导航按钮与系统地图应用选择均通过。
