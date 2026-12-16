# 掩星与凌日事件系统设计（掩凌带 / 地图 / 订阅 / 后台计算）

> 日期：2026-10-25
> 修订：2026-12-16（按当前天文计算、食域地图、天象日历与通知/卡片实现重审）
> 状态：设计稿 v2；本文不包含源码改动、构建或签名变更。
> 适用平台：HarmonyOS NEXT，当前工程 `targetSdkVersion=26.0.0`、`compatibleSdkVersion=6.1.0(23)`。
> 关联文档：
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

## 0. 结论摘要

1. **“掩凌带”不是一种几何对象，而是四类事件的地面可见区域。** 日食是月影本影带；月掩星的主可见区是月球可见半球，只有“掠掩”才是约 2–3 km 的窄带；小行星掩星是小行星影子带；空间站凌日/凌月是卫星视线的地面走廊。产品与地图必须分别表达，不能把所有事件都画成同一种“中心线 + 等宽带”。

2. **日食链路已经在现有天文计算/天象日历中闭环，后续重点是统一而不是重建。** `getEclipses` 与按月分片的 `OhosEclipseJob` 已有进度/取消和局部接触/可见性；`getSolarEclipseMap` / `getLunarEclipseMap` 已向 ArkTS 提供食带网格、中心线、南北界、最佳食甚点/月下点；`AstroEclipseTransit` 已复用 `CalendarEclipseItemCard` / `CalendarEclipseMapCard` 与食域地图；日食支持「查看最佳点」「本地查看」，月食保持当前观测点。余下工作是把日/月食适配进统一事件模型与通用地图/查询接口，而不是从零写一套日食算法或新建平行面板。

3. **空间站凌日/凌月需要新增“地面走廊”计算。** 现有卫星插件已有 SGP4/TEME 传播、卫星目录和本地可见性判断，但 `getAltAz()` 只针对当前观测点，不能直接生成任意地点的可见带。应新增一个以任意 WGS84 地面点为输入的卫星凌日引擎，复用 `gSatTEME` 的传播结果。

4. **月掩星和小行星掩星的首版应“消费预报、重算本地”。** 全天空小行星掩星预报需要小行星轨道协方差、Gaia 星位、形状模型和误差传播；月掩掠掩还需要月球边缘地形。首版不应在手机上从 MPCORB 全量重算，而应导入/下载 IOTA、ILOC、Occult4 等标准化预报，客户端只做本地接触时刻、可见性和地图裁剪。全量本地计算放到后续阶段。

5. **后台“每天计算”在 HarmonyOS 上不能保证。** `WorkScheduler` 是机会式延迟任务，不是精确每日定时器；应用不常被使用时会降频到 24–48 小时甚至禁止。精确提醒应交给 `reminderAgentManager`，每日重算应采用“前台补偿 + WorkScheduler 机会刷新 + 可选服务端每日任务”的混合方案。若业务要求“每天一定更新”，只有服务端定时任务 + 应用拉取/推送能提供这种保证。

6. **轨道数据更新必须同时解决技术、许可和网络合规三个问题。** NORAD 是历史称谓，当前 TLE/GP 由美国太空军第 18 太空防御中队（18 SDS）维护，经 Space-Track/CelesTrak 分发；MPC/IAU 的小天体轨道数据与 IOTA 的掩星预报各有不同的使用条款。**TLE 数据源已通过自建镜像站点镜像 CelesTrak 解决**（2026-12-16 确认），可作为客户端/构建期的优先来源；仍须保留 CelesTrak/18 SDS 署名、历元、校验、旧版回退与 `NETWORK-INVENTORY.md` 登记。MPC/IOTA 等掩星预报的再分发边界仍需单独确认。

7. **坐标必须以 WGS84 为唯一事实源。** 花瓣地图在中国大陆使用 GCJ-02（“火星坐标”）；香港、澳门、台湾地区和海外的具体坐标系以目标版本官方文档与实测为准（官方英文文档曾将港澳列为 GCJ-02）。所有天文计算、围栏、缓存、分享都存 WGS84；只在送地图渲染前按实际底图坐标系转换。BD-09 只在导入国内来源时转换；CGCS2000 在本应用精度下按 WGS84 处理。不能把 GCJ-02 写回 Stellarium 观测点。

8. **全屏地图已经有可复用实现，不再从零建设。** `CalendarEclipsePetalModal` 已是全屏 3D 球面矢量地图（花瓣地图 `MapPolygon`/`MapPolyline`/`MapCircle`/`MapMarker`），具备离线 Canvas 全球平图回退、点选任意位置本地食况查询与一键模拟。下一步应把它泛化为可承载多事件走廊、不确定区、图层过滤与点选重算的「事件可见区域地图」，而不是再造一个页面，也不把 240 px 位置选点地图放大。参考 Transit-Finder 截图的“多带叠加 + 过滤 + 点选重算”交互可以直接借鉴，但底图必须继续使用已接入的花瓣地图（及现有离线回退），不能复制其 OSM/Leaflet 瓦片。

9. **联网与数据更新仍受显式入口和来源清单约束。** 当前工作树 `harmonyos/module.json5` 已声明 `INTERNET`/`GET_NETWORK_INFO`，开发构建的 ArkUI `OFFLINE_APPGALLERY_BUILD=false`、CMake `STELLARIUM_OHOS_OFFLINE=OFF`；但 `data/ohos/network-sources.json` 的默认策略仍是本地优先/构建期镜像，卫星目录刷新也受构建模式约束。新增 TLE/预报/静态目录下载仍必须由用户显式触发、登记 `NETWORK-INVENTORY.md` 与 `network-sources.json`、提供隐私说明与超时/回退，并保留随包/本地导入回退。

10. **建议首版落在现有「食凌现象」页，按 A–E 推进：** A 把日/月食与行星凌日统一进事件模型、通用地图和跳转底座；B 新增 ISS/中国空间站/哈勃的凌日/凌月走廊与多带地图；C 接入 IOTA/ILOC 类预报与月掩/小行星本地重算；D 扩展规则订阅、提醒、Calendar Kit、地理围栏、小组件与深链；E 做后台刷新与可选服务端目录。不新建平行面板，保持离线优先与太阳安全提示；全量小行星/月掩本地预报、Push 推送放到后续阶段。

---

## 1. 需求拆解与产品范围

### 1.1 用户故事

1. 我想在某个日期范围内，看到**我所在位置附近**可能可见的日食、月掩星、小行星掩星、空间站凌日/凌月。
2. 我想在全屏地图上看到**可见带/中心线/南北界/不确定区**，并点地图上的任意位置，立即知道“这里能不能看到、几点、持续多久、目标多高”。
3. 我想为某类事件或某个目标设置**订阅**：提前 24 小时、1 小时、10 分钟提醒；只在目标高于一定高度、太阳低于一定高度、距中心线小于一定距离时提醒。
4. 我想把事件**加入系统日程**，并在日程里看到地点、时刻、观测要点和回到应用的入口。
5. 我想在桌面卡片上看到**下一次掩凌事件**及倒计时，点卡片直接进入事件详情或地图。
6. 我想从通知/卡片/日程点进来后，应用**跳到事件时刻、观测地点、目标方位高度和合适视场**，直接在星图里看到事件。
7. 我想在联网时**每天/每几天更新 TLE 和小天体预报**；在不能联网时，能自己下载文件导入。
8. 我想知道数据是**什么时候的、准不准、路径可能偏多少**，而不是被一个看似精确的线误导。

### 1.2 参考产品与可借鉴点

#### CalSky

CalSky（calsky.com，2020 年停止原站，后继 calsky.io）的核心不是“星图”，而是**按观测者位置生成个性化天象日历**：

- 日食、月食、掩星、凌日、流星雨、彗星、小行星、行星现象；
- ISS/HST 等卫星的过境、凌日/凌月、与行星/亮星的近距离事件；
- 可按事件类别、观测者等级、最低高度、最大日高、是否可见、是否凌日/掩星等筛选；
- 邮件/日历式提醒；
- ISS 凌日/凌月提供两天的地图，显示卫星穿过日面/月面的地面区域；
- 明确提示轨道会变、太阳观测必须使用合格滤光片。

借鉴：**事件优先、位置相关、可订阅、地图只回答“去哪里看”**。不照搬：邮件订阅、过时的网页交互、把所有天象都塞进一个长列表。

#### Transit-Finder

Transit-Finder（transit-finder.com）是 ISS/HST/中国空间站凌日/凌月的规划工具。其帮助页明确：

- 输入观测点、日期范围、旅行半径（1–240 km）、是否包含 HST/中国空间站；
- 结果列表给出卫星角直径、距离、与目标中心角距、方位/高度、到中心线距离、可见带宽度、凌日持续时间、凌日弦长；
- 地图上用窄带表示可见走廊，中心线表示卫星穿过目标中心的轨迹；太阳凌日为红色、月亮凌日为蓝色；
- 点地图任意位置可重新计算该点的凌日；可显示全部或仅选中事件；
- 明确说明轨道会变：10–14 天以外的预报只能粗略参考；事件前数小时中心线可精确到约 100 m；事件前几分钟时间可精确到零点几秒。

借鉴：**窄带 + 中心线 + 点选重算 + 数据新鲜度警告**。不照搬：其 OSM/Leaflet 底图、广告、仅卫星的单一场景。

#### 用户提供的参考图（2026-10-25）

参考图文件：`docs/harmonyos/transit-finder.png`（用户提供，2472×1387）。它是一张全屏卫星凌日规划地图，关键元素如下：

- 浅色底图，覆盖珠三角；多条红色（太阳）和蓝紫色（月亮）半透明带相互重叠；
- 顶部右侧：`HIDE CENTER LINES`、`HIDE OBSERVER`、`CLOSE MAP`；
- 底部右侧：`ALL TRANSITS`、`ONLY LUNAR`、`ONLY SOLAR`、`ONLY SELECTED`；
- 绿色观测点图钉，外围一圈绿色虚线（活动/旅行半径，即用户设定的预报半径 `travelRadiusKm`）；
- 带内弹窗：`Center line of a lunar transit (3/14)`，上一/下一事件；卫星角直径 6.35″；当地时刻；方位 128.7°、高度 84.8°；持续时间 0.63 s；观测点经纬度、海拔；到当前点距离 1.09 km；`RECALCULATE FOR THIS LOCATION`；
- 带本身有边界和中心线，多个事件同时显示时用颜色和透明度区分。

本设计在现有 `CalendarEclipsePetalModal` 已落地的全屏在线/离线地图骨架上，将这一套“多事件叠加 + 过滤 + 点选重算”的交互扩展为**卫星凌日/掩星通用地图模式**，并把同一套骨架覆盖日食、小行星掩星和月掩掠掩。底图使用花瓣地图及现有离线回退，不复制参考站的瓦片与品牌元素。

### 1.3 范围与优先级

| 能力 | 当前基线 | 首版（A–E） | 后续（V2） |
| --- | --- | --- | --- |
| 日食 | 列表/详情、局部 C1–C4、食域地图、最佳点/本地查看、天象日历卡片复用 | 适配统一事件模型、通用地图与事件级查询/CLI；保持现有体验回归 | 月球边缘地形精化、历史/未来千年目录、动画导出 |
| 月掩星 | 尚无 | IOTA/ILOC 类预报导入；可见区、南北界、掠掩带显示；本地 D/R 重算 | 本地全量预报、Watts/LOLA 边缘地形、多站掩星观测计划 |
| 小行星掩星 | 尚无 | IOTA/ISDA 类预报导入；标称带/不确定区/中心线；本地接触时刻 | 从 MPCORB + Gaia 本地全量预报、形状模型、概率排序 |
| 空间站凌日/凌月 | 卫星面板已有目录/导入/过境；无任意点走廊 | ISS、中国空间站、HST；TLE 新鲜度/导入；走廊、中心线、点选重算；太阳/月亮分色 | 更多大型卫星、自定义卫星尺寸、卫星姿态/尺寸不确定度 |
| 行星凌日/月食 | 列表已有；月食已有食域地图，行星凌日暂无可见区地图 | 统一进事件列表；月食/行星凌日昼夜可见区（无“带”）；非地球观测点保持列表模式 | 与掩凌统一事件流、更多局部现象 |
| 订阅/提醒 | 已有主题订阅/代理提醒/勿扰/小组件快照，非事件级规则 | 类别/目标/距离/高度/太阳高度/提前量规则；系统代理提醒；滚动窗口 | 服务端 Push、实况窗 |
| 地图 | `CalendarEclipsePetalModal` 全屏 3D 球面矢量 + 离线 Canvas 回退 + 点选食况 | 复用该模态泛化为通用事件地图：带形/中心线/南北界/不确定区/观测点/旅行半径/多点重算 | 地形/光害/云量图层、路线规划 |
| 后台 | 无 WorkScheduler；前台已有计算/缓存 | 前台补偿 + WorkScheduler 机会刷新；卡片快照 | 服务端每日全球目录、推送 |
| 日程 | 无 Calendar Kit 接入 | 单事件写入 Calendar Kit；去重/更新/删除；`.ics` 回退 | 批量同步订阅事件 |
| 地理围栏 | 无 | 选定站点圆形围栏；V1.1 走廊近似 | 更精细的多边形/服务端围栏 |
| 数据 | 卫星目录/随包 TLE 与构建期镜像；天象日历已有事件/提醒链路 | 随包 + 用户导入 + 可选静态镜像；新增来源登记与回退 | 服务端每日计算/分发 |

**不在本设计范围：** 天气预报、云量、光害地图、望远镜自动指向太阳、直播/摄影控制、社交分享、观测报告归档、所有卫星的实时轨道可视化。它们可以复用事件模型，但需要单独评审。

---

## 2. 当前代码与平台能力审计

### 2.1 已有能力（2026-12-16 基线）

| 能力 | 当前实现 | 可复用点 | 缺口 |
| --- | --- | --- | --- |
| 天文计算入口/工具页 | `astroHub.ets`、`AstroCalcHub`、`AstroPanel` | 3 个分区、10 个工具；「食凌现象」已有日食/月食/行星凌日三模式；支持切换到非地球观测点（遮日/凌日、卫食、内行星凌日）；长任务分片进度/取消 | 尚无卫星凌日/凌月、月掩星、小行星掩星模式；`astroHub.ets` 描述“日食带可在天象日历中查看”已过期 |
| 日/月食列表与局部食相 | `getEclipses`、`OhosEclipseJob`、`AstroStore` / `AstroCalcController` | 按月分片，进度/取消；局部 C1–C4、最大食、日出日落裁剪、类型/食分/沙罗、`localVisible`/中心点；结果缓存 | 非地球观测点以外的地面带仍是日/月食专用模型；未统一为可查询/CLI 的事件对象 |
| 食域地图数据 | `getSolarEclipseMap`、`getLunarEclipseMap`；`AstroCalcController` 按 `jd` 缓存并通过 `requestInteractive` 请求 | 日食：144×72 可见性网格 + `centralPath`/南北界/最大食点；月食：`subLunarPoints` 可见性序列 | 无卫星走廊/掩星带几何；不是统一 GeoJSON/事件几何契约；无按事件 revision 的失效策略 |
| 食域地图 UI | `CalendarEclipseMapCard`、`CalendarEclipsePetalModal`、`EclipseContourBuilder.ts` | 列表内缩略卡 + 全屏 3D 球面矢量图（`MapPolygon`/`MapPolyline`/`MapCircle`/`MapMarker`）；离线 Canvas 全球平图回退；点选任意位置查询本地食况并模拟；观测点/最佳点/月下点定位；阶段 chip；宽屏悬浮布局 | 仅服务日/月食；无多事件走廊叠加、不确定区、卫星过滤、多带上一/下一与通用覆盖物上限控制 |
| 日月食列表/详情与查看 | `AstroEclipseTransit`、`CalendarEclipseItemCard`、`viewAstroEclipse`、`viewEclipseAtLocation`、`TimeTransitionController` | 列表与详情复用天象日历卡片/详情与食域地图卡；「查看最佳点」移动观测点到食甚点并选中太阳；「本地查看」留在当前点；月食保持当前点；先落到事件前一天再做短暂星轨过场（约 1.1 s）；太阳 FOV 4.5、月食 FOV 2.6 | 查看逻辑仍为日/月食专用（`AstroCalcController` + 宿主 `viewEclipseAtLocation` 编排）；无统一事件跳转命令、卫星/掩星跳转规则与事件预览横幅 |
| 卫星 | `SatelliteController`、卫星面板、`getSatellites`/`getSatellitePasses`、`importSatelliteTle`、`setSatelliteSources`/`refreshSatelliteCatalog` | SGP4/TEME 传播、卫星目录/来源配置、本地 TLE 导入、过境与提醒基础、卫星桌面卡片 | 无任意 WGS84 地面点的凌日/凌月走廊、中心线、接触/持续时间、卫星受照/地影；运行时刷新受构建模式与安全策略约束 |
| 天象日历 | `AstronomyCalendarController`、`AstronomyCalendarEvent`、日历面板/卡片 | 已有日月食、月相、节气、流星雨、行星事件等模型与事件卡；日/月食已与天文计算共用 `CalendarEclipseItemCard`/`CalendarEclipseMapCard` | 无卫星凌日/月掩/小行星事件类型与对应卡片/筛选；地图卡仅按日月食渲染 |
| 通知/订阅 | `NotificationController`、`AstronomyReminderService`、`AstronomySubscriptionPolicy` | 通知授权、代理提醒、静默时段、按主题的 astronomy/satellite 订阅刷新、卫星过境提醒、每次有限条数滚动窗口 | 非事件级规则（无距中心线/高度/太阳高度/持续时间/Rank/提前量组合）；无掩凌事件路由与 revision 重排语义 |
| 桌面卡片/小组件 | `form/*`、`AstronomyCardService`、现有卡片（含天象日历/卫星过境等） | FormExtensionAbility、快照读写、点击路由基础 | 无掩凌事件卡片与快照字段；卡片刷新周期仍是系统节奏 |
| 深链/路由 | `QAbility.routeCardWant`、通知/卡片路由、`AppStorage` | WantAgent/路由挂起与窗口消费基础 | 无 `skyinstrument://occultation/...` 事件级 URI、冷启动隐私门禁后恢复、事件不存在/过期降级 |
| 系统日历/围栏/后台 | 无 | — | 无 Calendar Kit 写入/去重、无 `addGnssGeofence`/后台定位、无 `WorkSchedulerExtensionAbility` |
| 联网/数据来源 | `harmonyos/module.json5` 已含 `INTERNET`/`GET_NETWORK_INFO`；`data/ohos/network-sources.json` 默认 `local-only`/构建期 TLE 镜像；卫星内置快照与来源元数据；**CelesTrak TLE 已通过自建镜像站点镜像**（2026-12-16 确认） | 网络模式脚本、构建期镜像/校验、离线资源回退、来源配置页、自建 CelesTrak 镜像 | 新增 TLE/预报/目录下载需逐项登记 `NETWORK-INVENTORY.md`、`network-sources.json`、隐私说明和超时回退；掩星预报（IOTA/ILOC）仍无掩凌数据仓库与许可字段 |

### 2.2 当前平台约束

- **食域地图已走通花瓣地图 + 离线双态，但通用覆盖物仍需实测。** `CalendarEclipsePetalModal` 已有在线 `MapComponent` 矢量图层与离线 Canvas 平图回退，并以 `mapLoad`/超时驱动切换；新增多事件走廊、不确定区、过滤与上一/下一时，要单独回归真机 `mapLoad`、覆盖物数量/性能、多边形跨反经线和离线回退一致性。
- **花瓣地图在中国大陆使用 GCJ-02；香港、澳门、台湾地区和海外的具体坐标系以官方文档/实测为准。** 现有食域地图与 `LocationOnlineMap` 沿用 WGS84→GCJ-02 转换边界，并在境外回退 WGS84。新增图层必须沿用同一转换边界，跨境带单独测试。
- **后台执行受限。** `WorkScheduler` 是延迟任务，不是精确闹钟；普通应用后台进程会被冻结；精确提醒用 `reminderAgentManager`；后台定位需要 `LOCATION_IN_BACKGROUND`，且用户必须在系统设置中选择“始终允许”，不能仅靠运行时弹窗。当前工程尚未接入 `WorkSchedulerExtensionAbility` 与地理围栏。
- **代理提醒权益未完成。** 现有 `PUBLISH_AGENT_REMINDER` 已声明且已有天象/卫星提醒链路，但 AGC 开放能力/Profile/真机授权仍待确认；没有权益时只能做普通通知预览，不能声称可靠后台提醒。
- **日历权限是敏感权限。** 工程尚未接入 Calendar Kit；接入时只能在用户主动点“加入日程”时申请 `READ_CALENDAR` / `WRITE_CALENDAR`，不能默认申请或静默写入。
- **联网构建已具备基础；TLE 数据源通过自建 CelesTrak 镜像解决，但新数据源仍需逐项登记。** 当前工作树 `module.json5` 已含 `INTERNET`/`GET_NETWORK_INFO`，开发构建 ArkUI 离线开关为 `false`、CMake 离线开关为 `OFF`；`data/ohos/network-sources.json` 仍为 `local-only` 默认策略，卫星刷新在离线构建下会被原生守卫拒绝。TLE 更新后续优先走已建立的自建 CelesTrak 镜像（保留来源/历元/校验/署名）；MPC/IOTA 等新增预报源仍必须按当前构建模式评审、更新 `NETWORK-INVENTORY.md` 和 `data/ohos/network-sources.json`，并保留随包/本地导入回退。

### 2.3 设计原则

1. **事件层与渲染层分离。** 事件引擎只回答“何时、何地、可见性、误差”；星图/地图只按当前 JD 和几何绘制。
2. **WGS84 唯一事实源。** GCJ-02/BD-09 只出现在地图显示/导入边界。
3. **先算可见性，再谈带。** 带内不等于可见：目标高度、太阳高度、月光、卫星是否被地影遮挡、数据是否过期都要单独判断。
4. **不伪造精度。** 每条带都带数据年龄、误差/置信度、路径可能偏移量；过期时降级或停止提醒。
5. **离线优先、联网可选。** 随包/导入数据永远可用；联网更新是显式、可关闭、可回退的增强。
6. **所有 UI 操作有语义 CLI。** 地图选点、图层开关、事件跳转都必须能通过命令复现，不用坐标点击做常规验收。
7. **安全优先。** 太阳观测警告、望远镜太阳禁指、通知文案都不能鼓励无滤镜观测。
8. **地图合规。** 底图使用官方花瓣地图；不叠加未经批准的边界数据；科学带形不是政治边界。
9. **复用优先，不新建平行面板。** 事件中心落在现有「天文历算 → 天文计算 → 食凌现象」入口内；复用 `CalendarEclipseItemCard`、`CalendarEclipseMapCard`、`CalendarEclipsePetalModal`、天象日历事件模型以及现有通知/卡片/卫星目录基础，避免复制一套日食、地图和提醒实现。日/月食已有行为与 CLI 必须保持兼容。

---

## 3. 事件分类与“掩凌带”语义

### 3.1 分类表

| 类型 ID | UI 名称 | 遮挡体 → 目标 | 地面“带” | 主要图层 | 当前/阶段 |
| --- | --- | --- | --- | --- | --- |
| `solar-eclipse` | 日食（日全食/日环食/日偏食/全环食） | 月球 → 太阳 | 本影/伪本影带；半影区为可见区 | 本影多边形、中心线、南北界、半影界线、升落线 | 已有，A 阶段统一 |
| `lunar-occultation` | 月掩星/月掩行星 | 月球 → 恒星/行星 | 无单一中心带；可见半球 + 南北界限；掠掩为窄带 | 月面可见区、南北界限、掠掩带、昼夜线 | C 阶段（预报导入） |
| `asteroid-occultation` | 小行星掩星 | 小行星 → 恒星 | 小行星影子带（宽度≈直径）+ 不确定区 | 标称带、中心线、南北界、不确定区、概率/等级 | C 阶段（预报导入） |
| `satellite-solar-transit` | 空间站/卫星凌日 | 人造卫星 → 太阳 | 卫星视线地面走廊 | 红色带、中心线、观测点、旅行半径 | B 阶段（新增） |
| `satellite-lunar-transit` | 空间站/卫星凌月 | 人造卫星 → 月球 | 卫星视线地面走廊 | 蓝色带、中心线、观测点、旅行半径 | B 阶段（新增） |
| `planetary-transit` | 水星/金星凌日 | 行星 → 太阳 | 无窄带；昼半球可见 | 昼夜线、可见区 | 列表已有；A 阶段统一并补可见区 |
| `lunar-eclipse` | 月食 | 地球影 → 月球 | 无窄带；夜半球可见 | 昼夜线、可见区 | 列表/食域地图已有；A 阶段统一 |
| `satellite-star-occultation` | 卫星掩恒星/行星 | 人造卫星 → 恒星/行星 | 点事件/近距离，无带 | 星图标记 | V2 |

### 3.2 术语约定

- **掩凌带**：产品层的统称，指“掩星/凌日事件在地面上的可见区域”。具体 UI 必须用具体名称：
  - 日食：**全食带 / 环食带 / 全环食带**；偏食区称**半影可见区**，不叫“偏食带”。
  - 月掩星：**可见区**、**北界限/南界限**；只有**掠掩带**是窄带。
  - 小行星掩星：**掩星带**、**不确定区**。
  - 空间站：**凌日带 / 凌月带**，或称**可见走廊**。
- **中心线**：目标中心与遮挡体中心重合的地面轨迹；只有日食、小行星掩星、卫星凌日/凌月有明确中心线。
- **南北界**：带的两侧边缘；日食为本影/伪本影切触，小行星为影子边缘，卫星为角半径和。
- **不确定区**：由轨道/星位/月球边缘误差得到的概率范围；不能画成“保证可见”。
- **带内**：只表示几何上可能看到遮挡；还要通过本地可见性/天气/设备检查。

### 3.3 为什么不能统一成一条带

- 月掩星的可见区是**月球可见的半个地球**，不是窄带；把月掩星画成一条 100 km 带会严重误导。
- 日食偏食区有几千公里宽，但“带”通常指本影带；如果把半影区叫“偏食带”，用户会误以为必须进入窄带才能看到偏食。
- 卫星凌日带只有几公里宽，且随 TLE 更新会整体平移；必须显示数据年龄和“事件前复核”。
- 小行星掩星带可能只有 10–100 km 宽，但不确定区可能有几个带宽度；标称带和概率带要同时显示。

---

## 4. 总体架构

### 4.1 分层

```text
┌─────────────────────────────────────────────────────────────────────┐
│ ArkUI（复用现有宿主/面板结构，不新建平行面板）                      │
│ AstroPanel → 食凌现象（AstroEclipseTransit 扩展为事件列表/模式）    │
│ 天象日历（CalendarEclipseItemCard / CalendarEventVisuals）          │
│ 事件全屏地图（CalendarEclipsePetalModal 泛化，在线地图+离线平图）   │
│ 卡片 / 通知 / 日程 / 深链入口                                       │
└───────────────────────────┬─────────────────────────────────────────┘
                            │ @ObjectLink / 窄接口 Host
┌───────────────────────────▼─────────────────────────────────────────┐
│ 现有 AstroStore + AstroCalcController（日/月食既有链路，保持兼容）   │
│ 新增 OccultationStore + OccultationController（非日食事件/地图/动作）│
└──────┬────────────────────┬────────────────────┬──────────────────┘
       │                    │                    │
       ▼                    ▼                    ▼
┌───────────────┐ ┌────────────────────┐ ┌──────────────────────────┐
│ EventService  │ │ DataRepository     │ │ Delivery                 │
│ 事件适配/合并/│ │ TLE/预报/导入/镜像 │ │ NotificationController + │
│ 缓存/订阅匹配 │ │ /校验/许可/回退    │ │ AstronomyReminderService │
│               │ │                    │ │ CalendarKitService(新)   │
│               │ │                    │ │ GeofenceService(新)      │
│               │ │                    │ │ AstronomyCardService(扩展)│
└───────┬───────┘ └─────────┬──────────┘ └────────────┬─────────────┘
        │                   │                         │
        ▼                   ▼                         ▼
┌───────────────┐ ┌──────────────────┐ ┌────────────────────────────┐
│ C++ 计算       │ │ 本地存储         │ │ 系统能力                   │
│ 现有日/月食    │ │ preferences/事件 │ │ reminderAgent / CalendarKit│
│ SatelliteTransit│ │ 索引/几何缓存/  │ │ LocationKit / FormKit      │
│ Occultation    │ │ 快照             │ │                            │
└───────────────┘ └──────────────────┘ └────────────────────────────┘
```

- 日/月食的现有数据流（`AstroStore` 的 `eclipse*` 字段、`AstroCalcController` 的分片与地图缓存）保留；新事件服务通过适配器把 `EclipseItem` / `CalendarEclipseMapData` 转为统一事件模型，不搬动已验收的算法和 UI。
- 非日食事件放在独立 `OccultationStore` / `OccultationController`，避免继续膨胀 `AstroCalcController` 和 `AstroStore`；「食凌现象」组件只呈现合并后的统一事件视图。

### 4.2 模块边界

| 模块 | 位置建议 | 职责 | 禁止 |
| --- | --- | --- | --- |
| `OccultationEventService` | ArkTS `capability/` | 合并内置/导入/在线事件，适配现有 `EclipseItem`，排序、去重、缓存、订阅匹配、CLI/UI 共用 | 不直接操作地图覆盖物 |
| `OccultationController` / `OccultationStore` | ArkTS `capability/`、`state/`（V1） | 非日食事件的列表/筛选/详情/地图/动作编排；保持既有 `AstroCalcController` 不变 | 日食专用逻辑不重复实现；不 import UI/NAPI；不把 GCJ-02 写回 store |
| `OccultationEngine` | `src/core/` 或独立 `src/core/occultation/` | 抽取共享日/月食局部接触；月掩/小行星几何、局部 D/R、事件几何 JSON/GeoJSON | 不读 UI、不发网络、不写 preferences |
| `SatelliteTransitEngine` | `plugins/Satellites/src/` | 任意地面点的卫星凌日/凌月走廊、中心线/南北界、接触时刻、卫星角直径/受照 | 不改变全局观测点；不依赖当前 `getAltAz()` 静态缓存；不重复 SGP4 传播 |
| `OccultationDataRepository` | ArkTS `capability/` 或 `common/` | 联网下载、文件导入、清单/哈希/签名、原子写入、旧版回退、来源许可元数据 | 不接受任意 URL；不记录用户位置 |
| `OccultationMapOverlay` | 从 `CalendarEclipsePetalModal` 抽出的面板组件/覆盖物辅助（`panels/**` + `common/derive`） | `MapComponent` 生命周期、通用覆盖物（带/中心线/不确定区/观测点/旅行圈）、相机、点选 WGS84 反算 | 不做天文计算；不把 GCJ-02 写回 store；不复制现有食域地图逻辑；承载 ArkUI/MapKit 的代码不放进 `capability/*Controller` |
| 提醒/订阅 | 扩展现有 `NotificationController`、`AstronomyReminderService`、`AstronomySubscriptionPolicy` | 事件级规则匹配、滚动窗口、代理提醒、勿扰、revision 重排 | 不用应用内定时器冒充后台提醒；不破坏现有天象/卫星订阅 |
| `CalendarKitService` | 新 `capability/CalendarKitService.ets` | 权限、写入、更新、删除、去重、`.ics` 回退 | 不自动批量写日程 |
| `GeofenceService` | 新 `capability/GeofenceService.ets` | 站点/走廊圆形围栏、生命周期 | 不持续上传位置；不做多边形伪围栏 |
| 卡片快照 | 扩展现有 `AstronomyCardService` 与 `form/*` | 掩凌卡片快照、更新卡片、点击路由 | 卡片扩展不初始化 Qt/不联网 |
| 深链/路由 | 扩展 `QAbility` 与宿主路由消费 | 事件级 URI、隐私门禁挂起、打开 `astro` 面板对应模式/事件地图 | 冷启动不得绕过隐私同意 |

### 4.3 线程与状态

- 长任务沿用现有日/月食已验证模式：原生分片任务（如 `OhosEclipseJob` 按月切片）、`requestInteractive`/长任务轮询、进度与取消、序列号防止过期响应覆盖新状态；卫星走廊扫描与掩星本地重算复用该模式，不阻塞 UI 线程。
- 路径/走廊生成可能耗时数百毫秒到数秒；列表先用轻量事件索引，用户打开地图/详情再按需生成并缓存完整几何；日食现有 `AstroCalcController` 的 `jd` 缓存与食域地图缓存继续保留。
- 地图覆盖物只能在 UI 线程创建/更新；几何计算/坐标转换在后台准备好，批量提交。沿用 `CalendarEclipsePetalModal` 的在线 `MapComponent` + 离线 Canvas 双态与超时回退。
- 所有 store 遵循现有 V1 约定：`@Observed` 类 + 宿主 `@State` + 子组件 `@ObjectLink`/`@Prop`；不混用 V1/V2。新增 `OccultationStore` 不 import ArkUI/NAPI。
- 宿主 `@Builder` 不得传入子组件（现有架构红线）；新 UI 放进独立 feature 组件，不复制 `panelContent()` 模式到地图页。
- 所有新 UI 加稳定 `.id()`，已有 `astro-*`、食域地图相关 `.id()` 不得改名/删除；完成前运行 `node scripts/check-ohos-ui-contract.mjs`。

### 4.4 关键数据流

**现有日/月食路径（保持）：**

1. `AstroCalcController` 按月分片加载 `getEclipses`，写入 `AstroStore.eclipseData`；详情复用 `AstroEclipseTransit` + `CalendarEclipseItemCard`。
2. 打开详情时 `openEclipseDetail` 调用 `ensureEclipseMap`，通过 `requestInteractive` 请求 `getSolarEclipseMap` / `getLunarEclipseMap` 并缓存结果；`CalendarEclipseMapCard` 内嵌缩略图，点击进入 `CalendarEclipsePetalModal` 全屏地图。
3. 查看按钮与 `viewAstroEclipse` 语义：日食最佳点移动观测点并选中太阳，日食本地查看保持站点，月食保持站点；先跳至事件前一天再作短暂星轨过场，到事件时刻后设置目标与 FOV。
4. 统一事件层通过适配器读取上述现有数据，不重复计算日/月食；地图泛化后日/月食图层走同一覆盖物控制器，但保留现有视觉效果与离线回退。

**新事件（卫星/掩星）数据流：**

1. `OccultationEventService` 合并随包/导入/在线规范化事件与既有日/月食适配项，写入 `OccultationStore` 事件索引和几何缓存。
2. 列表 → 详情 → 事件地图：从事件服务取 WGS84 几何，由通用地图覆盖物组件按当前底图坐标系转换并创建覆盖物；点选地图反算 WGS84 后调用 `computeOccultationLocal` 更新弹窗，不自动改全局观测点。
3. 事件地图沿用现有全屏模态交互：在线 `MapComponent`、超时/失败回退离线 Canvas、观测点/最佳点定位、图层过滤、上一/下一事件。

**启动/前台恢复：**

1. `OccultationStore` 读取本地事件索引和快照元数据。
2. 若 `validUntil` 过期或数据版本变化，`EventService` 触发前台补偿计算（不阻塞首屏）。
3. 列表先显示缓存并标记“更新中”；计算完成后原子替换并刷新卡片。
4. 若用户未同意隐私或应用不在前台，不初始化 Qt、不联网、不申请通知/日历/定位权限。

**后台刷新：**

1. `WorkSchedulerExtensionAbility` 在系统允许的窗口内运行，只做网络下载、清单校验、缓存写入和“待计算”标记。
2. 不初始化 Qt/OpenGL，不生成完整日食路径，不注册大量代理提醒。
3. 用户下次打开应用时前台补偿完成重算；卡片显示“数据已更新，待本地计算”而不是伪造结果。

---

## 5. 计算引擎

### 5.1 时间、坐标与观测者基准

#### 5.1.1 坐标

- 唯一存储/计算基准：**WGS84 大地坐标**（纬度、经度、椭球高 `h`），单位度/米。
- WGS84 常量：`a = 6378137.0 m`，`f = 1/298.257223563`，`e² = f(2-f)`。
- 地面路径点默认 `h=0`（海平面/椭球面），并在事件元数据标注 `pathHeightDatum:"WGS84-ellipsoid"`；局部食相使用观测者海拔。
- 观测者海拔当前来自 Stellarium `StelLocation.altitude`（米，按 MSL 使用）。V1 将 `heightDatum` 标为 `MSL`，不做全球大地水准面改正；在高原/精密掠掩场景提示“海拔基准可能带来米级差异”。V2 可引入 EGM96/局部高程。
- 地图显示：大陆/港澳按花瓣地图要求转 GCJ-02；台湾/海外 WGS84。**绝不把 GCJ-02 存入事件、围栏、订阅、分享或 Stellarium 观测点。**

大地坐标 → ECEF：

```text
N = a / sqrt(1 - e² sin²φ)
X = (N + h) cosφ cosλ
Y = (N + h) cosφ sinλ
Z = (N(1 - e²) + h) sinφ
```

ECEF → 站点 ENU（东、北、天）：

```text
e = -sinλ·dx + cosλ·dy
n = -sinφ cosλ·dx - sinφ sinλ·dy + cosφ·dz
u =  cosφ cosλ·dx + cosφ sinλ·dy + sinφ·dz
```

#### 5.1.2 时间

- UI/深链/日程使用 **UTC 瞬时 + IANA 时区**；事件 JSON 同时给 `jdUTC`、`unixMs`、`timeZone`。
- 星历计算使用 TT/TDB；Stellarium 内部 JD 与 ΔT 逻辑复用。事件元数据记录 `deltaTSeconds` 或 `deltaTSource`。
- 闰秒：事件时刻按 UTC 存储；转 Unix ms 时按系统时区/闰秒表处理；不把“UTC 秒”与“Unix 秒”混用。
- 跨时区事件：地图弹窗显示**该点所在时区**的本地时刻；事件列表显示用户当前观测点时区；同时提供 UTC 切换。
- 所有“今晚/当晚”文案只用于用户本地夜间的观测窗口；全球事件用“本次事件/事件时刻”。

#### 5.1.3 视位置

- 太阳/月球/行星/恒星：使用 Stellarium 的视位置（光行时、周年光行差、章动、岁差、折射按需）。
- 卫星：SGP4 给出 TEME；转 ECEF 需要 UT1/GMST。设计使用核心已有的时间/地球自转实现，避免另写一套岁差/章动。
- 折射：地平线附近（目标高度 < 5°）标注“折射影响较大”；凌日/掩星计算默认使用几何位置，显示高度可给视高度并注明。
- 光行时：卫星距离 < 2000 km 时约 < 7 ms，对带形影响小；月球 ~1.3 s、太阳 ~8.3 min 对本地接触有影响，使用视位置即可。小行星需按距离做光行时迭代。

### 5.2 日食

#### 5.2.1 复用现有实现

- `calcSolarEclipseBessel()`：给定当前 core JD，返回 `x,y,d,mu,tf1,tf2,L1,L2`。
- `calcBesselParameters(penumbra)`：返回 `xdot,ydot,ddot,mudot,ldot,etadot,bdot,cdot`。
- `calcSolarEclipseData(JD,...)`：返回食甚经纬度、路径宽度、中心持续时间、食分。
- `SolarEclipseComputer::generateEclipseMap(JDMid)`：返回完整 `EclipseMapData`，包括中心线、南北界、本影轮廓、P1/P4、升落线。
- `getEclipses` 已有局部 C1/C4、最大食、日出日落裁剪、中心食开始/结束；现有按月分片任务（`OhosEclipseJob`）与 `AstroCalcController` 缓存已在使用。
- **已桥接的路径数据：** `getSolarEclipseMap`（144×72 可见性网格、`centralPath`/南北界/最大食点）与 `getLunarEclipseMap`（`subLunarPoints`）已向 ArkTS 提供；`CalendarEclipseMapCard`/`CalendarEclipsePetalModal` 已完成渲染与点选本地食况。
- **剩余工作：** 把 `EclipseItem`/`CalendarEclipseMapData` 适配到统一事件模型，并抽取共享简化/缓存键/revision 逻辑；无需重新实现日食 Bessel 算法或重建地图 UI。

#### 5.2.2 路径生成

1. 用新月/朔的近似时刻作为初值，`getJDofMinimumDistance` 迭代到最大食。
2. 在最大食前后按固定时间步长采样（例如 30–60 s；远日/高速段可加密）。
3. 每个时刻用 Bessel 参数求中心线、南北界、本影轮廓；对地球椭球求交，处理日出/日落端点。
4. 将经度归一化到 [-180,180]，跨 180° 时拆分多边形；极点附近裁剪。
5. 以 Douglas–Peucker 简化（容差 0.5–1 km），保留端点和最大曲率点；地图最多约 2,000 顶点/多边形。
6. 缓存以 `eventId + revision + simplifyTolerance` 为键；事件更新/星历版本变化时失效。

#### 5.2.3 局部食相

对站点 `(φ,λ,h)`，令 `ρc, ρs` 为站点地心坐标在 Bessel 基本平面中的两个分量（以地球赤道半径为单位，沿用现有 `getEclipses` 实现）：

```text
θ = μ + λ
ξ = ρc sinθ
η = ρs cos d - ρc sin d cosθ
ζ = ρs sin d + ρc cos d cosθ
u = X - ξ, v = Y - η
L1' = L1 - ζ tan f1
L2' = L2 - ζ tan f2
```

接触条件 `u² + v² = L'²`；对外切/偏食使用 `L1'`，对内切/全食/环食使用 `L2'`。迭代求 C1–C4；若接触时刻太阳在地平线下，裁剪到日出/日落并替换标签。输出：

- C1/C4（偏食始/终）、C2/C3（全食/环食始/终，若中心食）；
- 最大食时刻、食分、遮蔽率、太阳高度/方位、持续时间；
- 中心线距离、带内/带外、路径宽度；
- 月球边缘/ΔT 误差提示。

#### 5.2.4 精度与限制

- 使用平均月球边缘时，路径边缘/接触时刻有几百米到公里级误差；高精度全食边缘需 LRO/实测月缘。V1 标注“平均月缘”，V2 可选月缘地形。
- ΔT 不确定性对远未来日食的经度/时刻有影响；事件元数据带 `deltaTUncertaintySeconds`，UI 在远期事件显示“路径可能偏移”。
- `generateEclipseMap()` 计算量大，列表不要逐条调用；只在详情/地图按需生成。

### 5.3 月掩星与掠掩

#### 5.3.1 两类“带”

- **总掩可见区**：月球在地平线上、目标在月球后方；范围是半个地球，不是窄带。地图应显示月球可见区/夜半球、目标高度，不应画中心线窄带。
- **掠掩带**：目标从月球边缘掠过，只有靠近北/南界限的约 2–3 km 区域可见多次接触；需要月球边缘地形。地图画窄带 + 界限，不画“全球中心线”。

#### 5.3.2 几何

设目标视方向单位向量 `s`，月球中心视方向 `m`，月球视半径 `R_m/Δ`：

```text
ρ(t) = arccos(s(t)·m(t))
接触：ρ(t) = R_m/Δ + limb(PA, libration)
```

- `limb(PA)` 是月球边缘相对平均半径的偏移，随位置角 `PA`、天平动变化；V1 用平均边缘，V2 用 Watts/LOLA 表。
- 总掩：求解 ρ 进入/离开月球圆盘的 D/R 时刻；掠掩：目标路径与边缘相切，可能产生多次 D/R；用边缘剖面求接触序列。
- 南北界限：对地球表面求“目标路径与月球平均边缘相切”的轨迹；对边缘剖面做偏移得到实际掠掩带。
- 可见性：月球高度、太阳高度、目标亮度/望远镜极限、月光；白天亮星掩星可观测但需提示。

#### 5.3.3 首版策略

- 导入 IOTA/ILOC/Occult4 的标准化预报（事件、星、月球、界限/掠掩路径、接触时刻、误差、等级）。
- 客户端用 Stellarium 的月球/恒星视位置对用户站点重算 D/R、高度/方位、太阳高度、月光。
- 若预报只给中心线/界限，客户端用几何插值 + 局部重算，不伪造未提供的边缘细节。
- 全量本地预报（星表 + 月球边缘 + 地球投影）放到 V2；需要 Gaia 子集、月缘表和数值误差传播。

### 5.4 小行星掩星

#### 5.4.1 输入

- 恒星：Gaia/Hipparcos 位置、 proper motion、星等、位置误差；
- 小行星：轨道（MPCORB/JPL）、协方差、形状/等效直径；
- 事件：IOTA/ISDA 预报的时刻、中心线、南北界、宽度、不确定度、Rank、持续时间、星等下降。

#### 5.4.2 本地重算

1. 计算小行星和恒星在事件时刻的视赤经/赤纬（含光行时、视差）。
2. 转站点地平坐标，求两者角距及其变化率。
3. 最小角距 < 小行星视半径时发生掩星；接触时刻为角距 = 视半径。
4. 输出 D/R、持续时间、弦长、最小角距、目标高度、太阳高度、到中心线距离、带内概率。
5. 用预报的协方差/不确定区给“概率带”，不只画标称线。

#### 5.4.3 带形

- 标称带宽度约等于小行星投影直径；低高度时地面投影拉长，严格用三维求交而非平面近似。
- 不确定区 = 标称带沿横向按 `σ_cross` 扩展；UI 用虚线/斜线填充，标注“概率区，不是保证可见”。
- Rank/概率来自预报源；没有概率时不要自造精确百分比，只显示“低/中/高置信度”。

#### 5.4.4 首版策略

- 消费 IOTA/ISDA/LuckyStar 等预报；客户端做本地接触和地图裁剪。
- 不首版全量扫描 MPCORB；数据量大、协方差/形状模型复杂、许可待确认。
- V2 再评估本地全量预报和形状模型（DAMIT 等）。

### 5.5 空间站/人造卫星凌日与凌月

> 当前基线：卫星面板已有 `getSatellites`/`getSatellitePasses`、目录/来源配置与本地 TLE 导入，`getAltAz()`/过境预测面向当前观测点；本节新增的是以任意 WGS84 地面点为输入的凌日/凌月走廊引擎，而不是重写过境提醒。

#### 5.5.1 传播

- 解析 TLE（3LE/2LE/OMM）→ `gSatTEME`/SGP4，得到 TEME 位置/速度（km, km/s）。
- 用核心的 UT1/GMST 把 TEME 转到 ECEF；站点 ECEF 由 WGS84 计算；得到站心向量。
- 太阳/月球用 Stellarium 视位置；对任意站点计算站心方向（不能复用 `gSatWrapper::getAltAz()` 的全局观测点静态缓存）。
- 卫星角半径 `θ_sat = asin(R_sat / d)`；目标角半径 `θ_target` 由视距离/半径给出。
- 凌日条件：`sep(t) < θ_target + θ_sat`；中心线：`sep(t) = 0`（数值上最小化）。

#### 5.5.2 走廊生成

建议用“沿轨参数 + 横轨偏移”的数值方法，而不是解析近似：

1. 在卫星过境窗口内以 0.5–2 s 步长采样，计算卫星星下点/地面轨迹。
2. 对每个沿轨采样 `s`，在垂直轨迹方向参数化地面偏移 `x`。
3. 对每个 `(s,x)` 求该站点到卫星/目标的角距随时间的极小值；用一维根求解找到 `min sep = 0` 的 `x_center(s)`。
4. 在同一 `s` 求 `min sep = θ_target + θ_sat` 的左右边界 `x_left/x_right`；得到带宽。
5. 连接 `x_center` 得中心线，连接左右边界得多边形；跨 180° 拆分；简化。
6. 对选中站点，另做一次高精度时间扫描，输出 ingress/max/egress、持续时间、弦长、方位/高度、卫星距离/角直径、到中心线距离。

近似关系（仅用于量级/初值，不用于最终几何）：

```text
带宽 ≈ 2 · d · tan(θ_target + θ_sat)
```

其中 `d` 为站星距离。ISS 在 500 km 高度、太阳角半径 0.267° 时，带宽约 5 km 量级；卫星角直径会加宽几十到几百米。最终用三维求交/根求解。

#### 5.5.3 卫星尺寸与可见性

| 卫星 | NORAD ID | 典型最大角直径 | 说明 |
| --- | ---: | ---: | --- |
| ISS | 25544 | ~40–70″ | 含太阳翼，姿态变化；用保守包围尺寸 |
| 中国空间站（天和核心舱） | 48274 | ~10–30″ | 组合体构型会变化 |
| Hubble | 20580 | ~5–7″ | 细长镜筒，姿态影响 |
| 其他大型卫星 | 目录 | 按 `RCS/stdMag/尺寸` 估算 | 无尺寸数据时不默认生成带 |

- 角直径阈值：目视/双筒至少 ~5″；望远镜可到 1–2″。地图默认只显示“值得规划”的事件，用户可调阈值。
- 凌月时计算卫星是否在地影/半影：被地影遮挡时是暗剪影；被太阳照亮时是亮点，但月面亮度可能使其不可见。UI 标注“卫星受照/在地影”。
- 凌日时卫星总是暗剪影；必须显示太阳观测安全警告。

#### 5.5.4 TLE 年龄与精度

- TLE 是拟合到 SGP4 的简化模型；低轨阻力导致沿轨误差几天内可达数十公里；`transit-finder` 也明确 10–14 天外只能粗略参考。
- 事件前数小时中心线可到约 100 m；事件前几分钟时间可到零点几秒。UI 必须显示：
  - TLE 历元/年龄；
  - 数据获取时间；
  - 置信度（高/中/低）；
  - “事件前请重新更新并复核”。
- 规则：TLE 年龄 > 7 天，凌日事件标“低置信度”；> 14 天停止注册可靠提醒，只保留“参考事件”。具体阈值可配置。

### 5.6 行星凌日与月食

- 复用现有 `getPlanetaryTransits`、`getEclipses` 的月食部分。
- 没有窄带；地图显示昼/夜半球、目标高度、可见区。
- 事件列表可纳入统一“掩凌”页，但地图不画中心线/带，避免误导。

### 5.7 本地可见性与评分

本地可见性至少包含：

- 目标高度（太阳/月球/恒星/行星）> 用户最低高度；
- 太阳高度（月掩/小行星/卫星凌月）低于阈值；
- 月球距目标的角度/月光影响；
- 卫星是否在地影（凌月）；
- 事件持续时间/食分/星等下降是否达到阈值；
- 到中心线距离/是否在带内/在不确定区内；
- 数据年龄/置信度。

推荐评分（仅用于排序，不替代硬性可见性）：

```text
score = w_v · visibilityScore
      + w_p · proximityScore
      + w_d · durationScore
      + w_c · confidenceScore
      + w_r · rarityScore
```

- `visibilityScore`：目标高度、太阳高度、月光、卫星受照的归一化；
- `proximityScore`：`1 - min(1, distanceToCenterKm / travelRadiusKm)`；
- `durationScore`：对数归一化持续时间；
- `confidenceScore`：数据年龄/Rank/误差；
- `rarityScore`：事件类型/目标稀有度（可选）。
- 硬性条件不满足时直接标记“不可见/不建议”，不靠评分掩盖。

### 5.8 精度与置信度

| 事件 | 时间精度（典型） | 路径/位置精度 | 主要误差源 | UI 表达 |
| --- | --- | --- | --- | --- |
| 日食 | 接触 ±1 s 量级 | 路径边缘 ±0.5–2 km | ΔT、月缘、地形 | “平均月缘/路径可能偏移” |
| 月掩星 | D/R ±0.1–1 s | 掠掩带 ±0.5–1 km | 星位、月历、月缘 | “掠掩带/边缘地形” |
| 小行星掩星 | ±1–10 s（视源） | 0.1–2 个带宽度 | 小行星轨道、星位、形状 | Rank/概率/不确定区 |
| 卫星凌日 | 事件前数小时 <1 s | 数小时 ~100 m；数天 km | TLE 年龄、SGP4、姿态 | TLE 年龄/置信度/“事件前复核” |
| 行星凌日 | 秒级 | 全球可见，无窄带 | 星历 | 高 |
| 月食 | 秒级 | 全球夜半球 | 星历 | 高 |

置信度枚举：`high | medium | low | stale`。`stale` 不用于“推荐”或可靠提醒；只显示“参考”。

### 5.9 性能预算

| 操作 | 目标 | 备注 |
| --- | --- | --- |
| 事件列表（缓存 100 条） | < 100 ms | 不生成完整几何 |
| 日食完整路径 | < 2 s（中端机） | 后台线程；按需；缓存 |
| 单站点局部食相 | < 100 ms | 复用 Bessel 参数 |
| 卫星走廊（单卫星/单事件） | < 500 ms | 数值采样 + 根求解；可缓存 |
| 地图覆盖物创建/更新 | < 150 ms | 简化几何；批量；不逐帧重建 |
| 卡片快照读取 | < 50 ms | 不初始化 Qt |
| 内存（事件+几何缓存） | < 50 MB | 限制顶点/事件数；LRU |

---

## 6. 数据模型与存储

> 当前基线：日/月食使用 `EclipseItem`、`CalendarEclipseMapData`、`AstronomyCalendarEvent` 等既有字段，并通过 `CalendarEclipseItemCard`/`CalendarEclipseMapCard` 展示；统一 `OccultationEvent` 是新增事件层，需提供与既有字段的双向/单向适配，不要求一次性重写天象日历的持久化格式。

### 6.1 类型定义

以下为 ArkTS 侧基线契约；C++ 桥返回同义 JSON。字段可增加，不得改变既有含义。

```ts
export type OccultationKind =
  'solar-eclipse' | 'lunar-occultation' | 'asteroid-occultation' |
  'satellite-solar-transit' | 'satellite-lunar-transit' |
  'planetary-transit' | 'lunar-eclipse';

export type Confidence = 'high' | 'medium' | 'low' | 'stale';

export interface GeoPoint {
  latitude: number;    // WGS84, degrees
  longitude: number;   // WGS84, degrees, [-180, 180]
  heightM?: number;    // ellipsoid or MSL; see heightDatum
}

export interface GeoPolygon {
  exterior: GeoPoint[];
  holes?: GeoPoint[][];
  // Split polygons at the antimeridian; each ring is a separate polygon.
}

export interface OccultationBand {
  kind: OccultationKind;
  // Optional: lunar total occultation has no central band; it uses visibleRegion.
  polygons: GeoPolygon[];
  centerline?: GeoPoint[];
  northLimit?: GeoPoint[];
  southLimit?: GeoPoint[];
  uncertaintyPolygons?: GeoPolygon[];
  visibleRegion?: GeoPolygon;      // lunar/eclipse day-night or hemisphere
  widthKm?: number;                // nominal width at greatest/central
  lengthKm?: number;
  directionDeg?: number;           // path direction at center
  pathHeightDatum: 'WGS84-ellipsoid' | 'MSL';
  simplifiedToleranceM: number;
}

export interface LocalContact {
  label: string;                   // C1/C2/C3/C4, D/R, ingress/max/egress
  jdUTC: number;
  unixMs: number;
  altitudeDeg: number;
  azimuthDeg: number;
  sunAltitudeDeg?: number;
  moonAltitudeDeg?: number;
}

export interface LocalCircumstances {
  site: GeoPoint;
  siteName?: string;
  timeZone: string;                // IANA, e.g. Asia/Shanghai
  insideBand: boolean;
  insideUncertainty: boolean;
  distanceToCenterKm: number;
  side: 'north' | 'south' | 'center' | 'unknown';
  contacts: LocalContact[];
  maxJdUTC: number;
  durationSec?: number;
  magnitude?: number;
  obscuration?: number;
  minSeparationArcsec?: number;
  targetAngularDiameterArcsec?: number;
  satelliteAngularDiameterArcsec?: number;
  satelliteDistanceKm?: number;
  satelliteIlluminated?: boolean;
  visible: boolean;
  visibleReason?: string;          // below-horizon / daylight / cloud-unknown / stale
  qualityStars: 1 | 2 | 3 | 4 | 5;
  warnings: string[];              // solar-safety, stale-data, low-altitude, ...
}

export interface EventSource {
  provider: string;                // celesTrak / spaceTrack / mpc / iota / iloc / nasa / builtin
  product: string;                 // e.g. stations.3le, asteroid-predictions
  version: string;
  fetchedAt: number;               // unix ms
  validUntil: number;              // unix ms
  epoch?: string;                  // TLE epoch / prediction epoch
  sha256?: string;
  license?: string;
  attribution?: string;
}

export interface OccultationEvent {
  id: string;                      // stable base id, see §6.2
  revision: string;                // geometry/data revision
  kind: OccultationKind;
  subtype?: string;                // total / annular / hybrid / graze / ...
  titleKey: string;
  titleArgs?: Record<string, string | number>;
  occulter: { id: string; name: string; type: string };
  target: { id: string; name: string; type: string; magnitude?: number };
  greatestJdUTC: number;
  startJdUTC?: number;
  endJdUTC?: number;
  timeZone: string;
  band?: OccultationBand;
  local?: LocalCircumstances;      // optional; computed per selected site
  confidence: Confidence;
  dataAgeSeconds: number;
  uncertainty?: {
    timeSec?: number;
    crossTrackKm?: number;
    pathWidths?: number;
    rank?: number;                 // IOTA rank / probability proxy
    note?: string;
  };
  source: EventSource;
  deepLink: string;
  updatedAt: number;
}
```

### 6.2 事件 ID 与版本

- 稳定 ID 不包含数据版本：
  ```text
  occl:<kind>:<targetKey>:<occulterKey>:<greatestUTC-yyyyMMddTHHmmssZ>
  ```
  例：`occl:satellite-solar-transit:sun:25544:20261027T001020Z`。
- `targetKey`/`occulterKey` 对卫星用 NORAD ID，对恒星用 catalog ID，对行星用稳定英文名。
- `revision` 是几何/数据源版本哈希；TLE 更新、预报更新、星历版本变化会改变 `revision`，但 `id` 不变。
- 提醒、日历、围栏、书签都绑定 `id`；更新时按 `id` 替换内容，不产生重复事件。

### 6.3 存储

| 数据 | 位置 | 说明 |
| --- | --- | --- |
| 事件索引/订阅/提醒映射 | RDB（`@ohos.data.relationalStore`） | 可查询、可事务；字段见 §6.1 的扁平化列 |
| 带形/中心线几何 | 应用沙箱 JSON 文件（可 gzip） | 大字段不塞 RDB；按 `eventId/revision` 命名 |
| 数据源清单 | `occultation/manifest.json` | provider/version/sha256/license/validUntil |
| TLE/预报原始文件 | `occultation/cache/` | 原子写入；保留最近 2 版 |
| 卡片快照 | Preferences（现有 `sky_instrument_card` 同库或新键） | 仅轻量字段，无几何 |
| UI 偏好 | Preferences | 图层、过滤器、地图主题、上次站点 |

- 原子写入：临时文件 → fsync/rename（或先写临时文件再替换）；失败保留旧版本。
- 保留策略：过去事件 +7 天删除；卫星事件 14 天；日食/小行星/月掩 90 天；几何 LRU 上限 50 MB。
- 数据版本变化：`manifest.revision` 或 `event.revision` 变化时使相关几何/本地食相缓存失效。
- 不把精确位置写入日志；CLI 返回位置时仅返回用户明确请求的站点。

### 6.4 时间与显示字段

- `greatestJdUTC` 是 UTC JD；`unixMs` 用于日历/代理提醒；`timeZone` 是展示时区。
- `dataAgeSeconds` 由 `now - source.fetchedAt` 计算，卡片/列表显示“数据 6 小时前”。
- `confidence` 由数据年龄、TLE 年龄、预报 Rank、误差综合；不要用单一字段冒充精度。

---

## 7. 轨道与小天体数据获取

### 7.1 人造天体：NORAD/18 SDS、CelesTrak、Space-Track

#### 命名纠正

- **NORAD** 是历史称谓；当前美国太空军第 18 太空防御中队（18th Space Defense Squadron, 18 SDS）维护空间目标编目和 TLE/GP 数据。UI 可继续使用“NORAD ID”作为用户熟悉的编号，但数据说明应写“18 SDS / US Space Force”。
- TLE 是 NORAD/18 SDS 的公开产品；GP（General Perturbations）是更现代的总称，OMM 是 XML/JSON 形式。

#### 数据源

| 来源 | 内容 | 访问方式 | 频率/限制 | 许可注意 |
| --- | --- | --- | --- | --- |
| CelesTrak `gp.php` | 分组 TLE/3LE/CSV/OMM | 公开 HTTPS | 官方要求更新不超过每 2 小时；不要高频轮询；有每日流量/错误限制 | 使用政策是运营政策，不是明确开源许可；原始数据再分发需确认 |
| Space-Track | 完整编目、历史 TLE、SGP4-XP | 账号 + 使用协议 | 账号/配额/协议 | 商业再分发限制更严格；不要把账号写入客户端 |
| 卫星插件内置目录 | 随包 `satellites.json` | 本地 | 构建时快照 | 已有 3134 条目录；显示历元/年龄/哈希 |
| 用户导入 | 3LE/2LE/OMM | 文件选择器 | 用户负责 | 记录来源与校验；不静默替换 |

#### 更新策略

- **现状约束：** 当前卫星面板已有内置/来源配置/本地 TLE 导入与刷新入口，运行时刷新受构建模式与原生离线守卫约束；`data/ohos/network-sources.json` 默认 `local-only`/构建期镜像。新增运行时下载必须按 7.4 登记并保留离线导入回退。
- **空间站/大型卫星**：每 6–24 小时更新一次足够；事件前 24 小时再更新一次；不要每 2 小时无脑全量拉取。
- **离线包**：随包 TLE 必须有历元；超过 `valid_epoch_age` 显示过期；凌日提醒在过期时停止。
- **导入**：支持 3LE/2LE/OMM JSON；解析后预览“新增/更新/移除/校验失败”，用户确认再合并；保留原始文件哈希。
- **自建镜像（已解决数据源）：** CelesTrak TLE 已通过自建镜像站点镜像；客户端/构建期优先从该镜像获取版本化 TLE 清单，保留 CelesTrak/18 SDS 署名、历元、SHA-256 校验、失败回退与来源页展示，并在 `NETWORK-INVENTORY.md`/`data/ohos/network-sources.json` 登记镜像地址和出站字段。
- **失败回退**：网络失败/清单签名失败/解析失败时保留旧快照，标“更新失败，使用 X 小时前数据”；不把下载日期伪装成 TLE 历元。

#### 许可与工程建议

- 商用应用不要默认把 CelesTrak/Space-Track 原始 TLE 随包或镜像分发；先确认使用条款/授权。
- 更稳妥的模式：**服务端取原始数据 → 计算派生事件/走廊 → 客户端下载派生结果**；或在取得书面许可后分发原始 TLE。
- 若必须客户端本地 SGP4（用户自定义卫星、离线计算），可随包少量 TLE 并明确署名/条款，或让用户自行导入。
- 记录 `provider/product/version/fetchedAt/epoch/sha256/license/attribution`，在“数据与更新”页可查。

### 7.2 小天体与掩星预报：IAU/MPC、JPL、Gaia、IOTA/ILOC

#### 命名澄清

需求中的 **“IOAA”** 不是轨道数据源：

- 若指国际掩星计时协会，正确缩写是 **IOTA**（International Occultation Timing Association）；
- 若指国际天文学联合会的小天体数据，使用 **IAU MPC**（Minor Planet Center）；
- **IOAA**（International Olympiad on Astronomy and Astrophysics）是天文奥林匹克竞赛，不提供小行星轨道/掩星预报。

本文按 **IOTA + IAU/MPC** 设计；如果用户原意是其他机构，需要在立项时确认。

#### 数据源

| 来源 | 内容 | 频率 | 用途 | 许可注意 |
| --- | --- | --- | --- | --- |
| IAU MPC `MPCORB.DAT` | 全量小行星轨道 | 每日 | V2 本地预报/筛选 | MPC 数据页要求致谢；历史目录政策对再分发/商业使用有限制，需确认 |
| MPC NEA/PHA/Daily | 近地小行星/潜在威胁 | 每日/每周 | 重点目标 | 同上 |
| JPL SBDB / Horizons | 高精度轨道/星历 | 按需 | 校验/高精度 | API 使用条款；不要批量滥用 |
| Gaia DR3 | 恒星位置/自行/误差 | 静态版本 | 小行星/月掩星位 | ESA/Gaia 数据许可需核对；使用子集并署名 |
| IOTA 预报 | 小行星/月掩/掠掩 | 事件级更新 | V1 主来源 | 免费访问，但未看到明确再分发许可；商用前联系 |
| ILOC | 月掩预报 | 事件级 | 月掩 | 需确认使用条款 |
| Occult4 / OccultWatcher | 预报生成/协调 | 工具 | 格式参考/导入 | 软件许可独立；不直接复制其数据文件 |
| LuckyStar / Gaiamoons | 高精度小行星/卫星掩星 | 事件级 | 重点事件 | 需确认条款 |

#### 首版数据形态

建议定义自己的规范化 JSON，不让客户端直接解析所有上游格式：

```json
{
  "schema": "skyinstrument.occultation.predictions/1",
  "kind": "asteroid-occultation",
  "generatedAt": "2026-10-25T00:00:00Z",
  "source": {
    "provider": "IOTA",
    "product": "normalized-feed",
    "version": "2026-10-24",
    "license": "pending-review",
    "attribution": "IOTA / prediction authors"
  },
  "events": [
    {
      "id": "occl:asteroid-occultation:gaia-dr3-123456:433:20270115T221500Z",
      "target": { "id": "gaia-dr3-123456", "name": "TYC ...", "magnitude": 10.2 },
      "occulter": { "id": "433", "name": "(433) Eros", "diameterKm": 16.8 },
      "greatestJdUTC": 2460000.0,
      "band": {
        "widthKm": 17.2,
        "centerline": [{ "latitude": 30.1, "longitude": 120.2 }],
        "northLimit": [{ "latitude": 30.2, "longitude": 120.2 }],
        "southLimit": [{ "latitude": 30.0, "longitude": 120.2 }],
        "uncertaintyPolygons": []
      },
      "uncertainty": { "crossTrackKm": 9.0, "pathWidths": 0.5, "rank": 92 },
      "source": { "provider": "IOTA", "version": "2026-10-24" }
    }
  ]
}
```

- 客户端只信任**规范化 schema**；上游格式变化由服务端/构建脚本转换。
- 未知字段保留；缺字段时降级，不猜测。
- 每条事件带 `license/attribution`，在详情页可展开。
- **小行星本地重算的最低数据：** 事件时刻附近的小行星地心赤经/赤纬及变化率（或轨道状态/根数）、恒星的 ICRS 位置/自行/误差、小行星视直径。只有中心线/边界坐标的预报只能做地图插值，不能算任意点的 D/R 和接触时刻；schema 必须明确标注 `supportsLocalRecompute`。

#### 更新频率

- 小行星预报：每日/每周按源更新；高价值事件在事件前 7 天、1 天复核。
- 月掩/掠掩：按 IOTA/ILOC 发布节奏；掠掩带对月球边缘敏感，事件前复核。
- Gaia/MPCORB：静态/每日；不需要每次打开应用都下载。
- 日食：不需要运行时网络；NASA 五千年目录/Bessel 元素可在构建时内置或本地计算。

### 7.3 日食数据

- 现有 Bessel 算法与本地桥接（`getEclipses`/`getSolarEclipseMap`/`getLunarEclipseMap`）已能生成列表与路径/食域数据；用 NASA Five Millennium Canon / 2027 路径表做回归基准。
- 如未来补内置 NASA 日食目录（日期、类型、Gamma、食分、路径宽度）只用于列表快速索引；详细路径仍本地计算。
- 日食数据没有“每天更新”的需求；不要为日食增加后台网络任务。

### 7.4 更新优先级与安全

```text
用户导入（显式）
  > 随包/最近一次有效缓存
  > 自建 CelesTrak 镜像（已解决 TLE 数据源；版本化/校验/署名）
  > 境内其他静态镜像（经授权）
  > 上游（MPC/IOTA / 其他）
```

- 不自动从任意 URL 下载；来源白名单在 `data/ohos/network-sources.json`。
- 所有下载：HTTPS、大小上限、超时、ETag/Last-Modified、SHA-256、schema 校验、原子替换、旧版回退。
- 压缩包：限制解压后大小/文件数，防 zip bomb；禁止路径穿越。
- 清单签名/哈希失败：丢弃新包，保留旧包，显示明确错误。
- 上传字段：默认无；下载请求不带位置、设备 ID、账号。若服务端按区域裁剪，必须单独评审“区域即位置”的隐私影响。
- 每个新 URL/来源先登记 `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json`；未登记不实现。

### 7.5 许可、署名与商用边界

| 数据 | 建议使用 | 署名 | 风险 |
| --- | --- | --- | --- |
| CelesTrak/Space-Track TLE | **已验证：通过自建镜像站点镜像 CelesTrak**；服务端派生事件或客户端/构建期镜像 | “CelesTrak / 18 SDS / US Space Force” | 数据源已解决；仍按条款保留署名、历元与来源记录 |
| MPC MPCORB | 服务端筛选/派生；不随包全量 | “IAU Minor Planet Center” | 目录版权/个人科研使用条款 |
| Gaia | 子集/派生星位 | “ESA/Gaia/DPAC” | 数据许可需核对 |
| IOTA/ILOC 预报 | 规范化事件；保留来源 | “IOTA / ILOC / 预报作者” | 无明确再分发许可；商用前联系 |
| NASA 日食 | 本地计算/参考 | “NASA/GSFC/F. Espenak” | 政府作品通常可用，但仍需署名/核对 |
| 花瓣地图 | 在线底图 | 华为地图署名/条款 | 地图服务条款、AGC 能力 |

**门禁：** 没有明确许可的数据不进入发布包、不部署镜像、不向用户提供“完整原始数据下载”。设计可以先用占位/随包测试数据，但发布前必须完成法务/授权确认。

**卫星走廊的特殊约束：** 任意点重算需要客户端持有可传播的 TLE（或等价轨道状态）。如果许可只允许服务端使用原始 TLE、不允许分发给客户端，那么服务端必须提供“按粗区域/按事件预计算的走廊 + 本地可见性插值”，客户端不能承诺任意点精确重算；或者只允许随包/用户导入 TLE 的离线重算。不能既不分发 TLE、又承诺地图任意点都能算出秒级接触时刻。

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
  "sourceRevision": "tle-2026-10-25|pred-2026-10-24",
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
- 点击路由：复用现有路由机制打开 `astro` 面板的食凌现象模式、事件详情或事件地图（事件 id 作为稳定参数）；`QAbility.routeCardWant` 扩展解析，不新增平行一级面板。

---

## 12. 全屏地图页

### 12.1 信息架构

- 入口与现有结构：
  - 更多 → 天文与扩展 → 天文历算 → 天文计算 → 食凌现象 → 事件列表/详情 → 食域地图；首版不新增一级面板，在现有 `AstroPanel` / `AstroEclipseTransit` 内扩展事件模式与筛选。
  - 天象日历 → 日/月食事件卡 → `CalendarEclipseMapCard` → `CalendarEclipsePetalModal`（现有入口保持）。
  - 事件详情 → 地图按钮/“在地图上查看”；后续接入桌面卡片/通知/日程深链。
  - 卫星面板 → 某卫星 → “凌日/凌月地图”（B 阶段，复用同一全屏地图）。
- **复用现有全屏地图基础：** `CalendarEclipsePetalModal` 已经是独立全屏 3D 球面矢量地图 + 离线 Canvas 平图双态，带全屏模态、观测点/最佳点/月下点定位、阶段 chip、点选本地食况查询与模拟、宽屏悬浮布局。本设计不新建一套平行地图页，也不复用 240 px 位置选点地图；把现有组件泛化为通用事件可见区域地图，保留已有 `.id()` 与交互回归。
- 地图页只负责“去哪里看/这里能不能看”；详细参数仍在底部弹窗/详情页，避免地图上堆文字。日/月食沿用现有 `CalendarEclipseMapCard` 与全屏模态，新事件类型在新的统一地图中按事件类型切换图层并复用同一套在线/离线骨架。

### 12.2 手机布局

```text
┌──────────────────────────────────────────────┐
│ ←  掩凌地图 · 2026-10-27 ISS 凌日      ⋯     │  56vp 顶栏 + 渐变 scrim
│                                              │
│  [带] [中心线] [南北界] [不确定区] [昼夜]     │  图层 chip
│                                              │
│                                              │
│         MapComponent（全屏）                  │
│     半透明带 / 中心线 / 观测点 / 旅行圈       │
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
| 中心线 | 实线/虚线可切换；默认只显示选中事件，多事件时避免蜘蛛网 |
| 绿色观测点 + 虚线圆 | 观测点 marker + `MapCircle` 旅行半径，虚线样式；复用现有观测点 marker 与定位逻辑 |
| 顶部 HIDE CENTER LINES / HIDE OBSERVER / CLOSE MAP | 图层开关 + 关闭按钮；保留现有全屏模态关闭与观测点/最佳点定位按钮 |
| 底部 ALL / ONLY LUNAR / ONLY SOLAR / ONLY SELECTED | 全部/仅凌日/仅凌月/仅选中；扩展为按事件类型与卫星目标过滤 |
| 弹窗 3/14、上一/下一、角直径、时刻、方位/高度、持续时间、坐标、距离、重算 | 事件 callout/底部弹窗同字段；上一/下一切换；复用现有食况卡/阶段 chip 样式与本地查询动作 |
| 带边界 | 标称带边界 + 不确定区（虚线/斜线）；日食已有本影/伪本影真宽度轮廓 |

#### 颜色与透明度

| 元素 | 建议 |
| --- | --- |
| 日食/太阳凌日 | `#FFB454` 填充 0.18–0.26；`#FFD27A` 中心线 |
| 月掩/凌月 | `#6EC6FF` 填充 0.16–0.24；`#9ADBFF` 中心线 |
| 小行星掩星 | `#B58CFF` 填充 0.16–0.24 |
| 行星凌日/月食 | `#FFD166` 可见区/昼夜线 |
| 不确定区 | 同色 0.08 填充 + 虚线边界；不要用实心高饱和 |
| 观测点 | `#5BE49B` 图钉 + 白色描边 |
| 旅行半径 | `#5BE49B` 虚线圆，1.5 vp |
| 危险/过期 | `#FF6B6B` 文字/角标，不用于大面积填充 |

- 不依赖颜色区分：带标签/线型/图例；色弱模式下用蓝/橙/紫 + 不同虚线。
- 底图压暗：夜间模式使用深色地图样式；日间规划模式保证带与道路对比度。
- 不复制参考站的品牌、字体、图标；只借鉴信息结构。

### 12.5 交互

1. **打开**：按事件包围盒 `fitBounds`；若事件跨 180°，分段 fit；动画 300–500 ms。
2. **图层 chip**：带/中心线/南北界/不确定区/昼夜/观测点/旅行圈；状态持久化。
3. **点带/点事件**：选中事件，弹窗显示摘要；再点“详情”展开底部抽屉。
4. **点地图空白**：弹窗显示该点坐标/距离；“在此点计算”触发 `computeLocal`；不自动改全局观测点。
5. **长按/按钮设点**：把该点设为“事件观测点”（仅本事件），显示 marker + 旅行圈；可“设为全局观测点”需二次确认。
6. **上一/下一**：在当前位置附近的事件间切换（参考图 3/14）；保持地图缩放，更新覆盖物/弹窗。
7. **过滤**：全部/仅太阳/仅月亮/仅小行星/仅选中；卫星模式再加“仅凌日/仅凌月”；过滤只影响显示，不删数据。
8. **重算**：点击“在此点重算”后，后台计算该点局部接触；显示 loading，不阻塞地图；结果写入弹窗，不改变其他点。
9. **时间滑块**：日食显示本影椭圆沿中心线移动；卫星显示卫星星下点/事件时刻；拖动时 10 Hz 节流，松手后高精度重算。
10. **关闭**：返回来源页；保留筛选/图层；清理未完成请求。

### 12.6 多事件叠加（卫星模式）

参考图的核心价值是“同一天多个卫星凌日/凌月带叠在一起，用户挑一个”。实现要点：

- 事件列表按时间/质量排序；地图默认显示**未来 7 天、用户旅行半径内**的事件带，最多 30–50 条。
- 每条带一个 `MapPolygon`，中心线默认只画选中；避免几十条中心线糊成一片。
- 选中事件：提高填充/描边，弹窗显示 `第 N / 共 M`，上一/下一在该点附近事件间切换。
- 过滤：全部/仅太阳/仅月亮/仅选中；卫星模式再按卫星过滤（ISS/CSS/HST）。
- 重叠带：低透明度 + 选中高亮；不要用不透明填充遮住底图。
- 事件太多时：先按“距中心线/可见性/角直径”筛选，再显示；列表仍可查看全部。
- 图例说明“红=太阳、蓝=月亮、紫=小行星；虚线=不确定区/旅行半径”。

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

- 每个事件：1 个带 Polygon + 1 个不确定区 Polygon + 1 条中心线 + 2 条界限 + 1 个观测点 Marker + 1 个 Circle；约 7 个覆盖物。
- 30 个事件约 210 个覆盖物；Map Kit 的覆盖物上限以官方文档为准（参考 Java 侧圆圈/多边形×2+折线/地面覆盖 ≤1450；ArkTS 需实测）。不要为每个顶点建 Marker。
- 几何简化：容差 0.5–1 km；每多边形 ≤2,000 顶点；复杂日食带按段拆分。
- 更新：选中/过滤时只改样式或增删覆盖物，不重建整张地图；时间动画只更新本影/卫星覆盖物。
- 相机：`fitBounds` 后不要每帧 `animateCamera`；用户手势期间停止自动跟随。
- 内存：页面退出移除覆盖物、清空几何缓存引用；大图不常驻。

### 12.9 离线/失败回退

- 复用现有 `CalendarEclipsePetalModal` 的双态实现：
  - 花瓣地图未初始化/无网络/加载失败时，显示本地离线 Canvas 平图（现有全球底图）并仍绘制带/中心线/不确定区/观测点/旅行圈（本地坐标投影）；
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

## 13. 事件跳转与星图预览

### 13.1 深链

建议 URI：

```text
skyinstrument://occultation/event/<eventId>?phase=max&site=current
skyinstrument://occultation/map/<eventId>?site=<lat>,<lon>,<alt>
skyinstrument://occultation/reminder/<eventId>?lead=10
```

- `QAbility.onCreate/onNewWant` 解析；写入 `AppStorage` 路由（沿用现有卡片/提醒路由机制）；主窗口消费后打开现有 `astro` 面板的食凌现象模式、事件详情或事件地图，而不是新建平行面板。
- 冷启动时若隐私未同意，先挂起路由，同意后再执行；不能绕过隐私门禁。
- 事件不存在/已过期：显示“事件已结束/不存在”，提供最近事件列表。
- 日历/通知/卡片 URL 使用稳定 `eventId`，不使用可能变化的几何参数。现有 `skyinstrument://astronomy/reminder` 与 `routeCardWant` 行为保持兼容。

### 13.2 原子跳转命令

**当前已实现的行为（日/月食，保持回归）：** `viewAstroEclipse`、`viewEclipseAtLocation` 与 `TimeTransitionController` 已完成日食最佳点/本地查看、月食留在当前观测点、先落到事件前一天再作约 1.1 s 星轨过场到事件时刻，随后选中太阳/月球并设置 FOV（日食 4.5°、月食 2.6°）。新增事件的 `gotoOccultationEvent` 应泛化这条成功链路，不重写或破坏现有日/月食命令。

新增桥命令 `gotoOccultationEvent`，一次完成：

1. 校验事件/站点/数据置信度；过期事件拒绝或要求确认。
2. 按事件类型选择站点模式：日食「最佳点」可移动观测点；月食与日食「本地查看」保持当前点；卫星/掩星默认保持当前点或仅使用“事件观测点”，任何修改全局观测点都需用户确认，不静默更改。
3. `setJD` 到 `phase`（start/max/end）；暂停时间；沿用现有“先到事件前一天再短暂星轨过场到事件时刻”的过场逻辑。
4. 计算目标（太阳/月亮/恒星/行星）的站心方位/高度。
5. 若目标在地平线下：返回 `belowHorizon:true`，不移动视角；UI 提示改站点/时间。
6. `moveToAltAzi` 指向目标；`setFOV`（日食/月食 1–3° 或沿用现有 4.5°/2.6°，卫星 1–2°，小行星/月掩 0.5–2°）；选中目标；开启跟踪。卫星凌日临时显示卫星标记。
7. 返回 `{ok, eventId, jd, site, azimuth, altitude, fov, selected}`。
8. UI 显示“事件预览”横幅；退出时恢复原时间/地点/速率/图层（用户确认后）。

不要用多个独立命令由 ArkTS 顺序拼接；否则会出现“时间已跳、地点未跳、视角指向旧地点”的中间态。统一命令落地前，新事件可暂由控制器复用现有 `viewEclipseAtLocation` 的宿主流程，但 CLI/UI 必须共享同一语义实现。

### 13.3 星图预览模式

- 进入：暂停时间、定位事件时刻、指向目标、适当 FOV；卫星凌日临时显示卫星/标记（即使默认星等过滤会隐藏），并显示“事件预览”角标。
- 太阳事件：屏幕渲染安全，但显示“禁止裸眼/无滤光片观测太阳”；望远镜控制必须拦截太阳指向（若未来接入）。
- 卫星凌日：卫星在日面/月面前很小；用标记/放大提示，不伪造放大卫星。
- 小行星掩星：小行星可能不可见；显示目标星 + 小行星标记 + 倒计时。
- 月掩星：显示月球/目标星；掠掩时提示“边缘多次接触”。
- 退出：恢复进入前的时间、地点、速率、选中对象、FOV、临时图层；不把预览状态写入持久设置。
- 已有日/月食查看链路（选中太阳/月球、FOV、星轨过场、落地横幅/可返回）继续作为预览模式的回归基准。

---

## 14. API 与语义 CLI

### 14.1 命令表

**现有已实现且必须保留的命令（日/月食基线）：**

- 原生/数据：`getEclipses`、`getEclipseAtLocation`、`getSolarEclipseMap`、`getLunarEclipseMap`、`getPlanetaryTransits`。
- UI/模式：`openUiPanel astro`、`setAstroTab`、`setAstroEclipseMode`、`setAstroEclipseMap`、`setAstroEclipseDetail`、`viewAstroEclipse`、`getAstroPanelState`、`setAstroFilter` 等。
- 现有语义：`viewAstroEclipse first|<jd>[|local]` 中，日食默认移动到最佳观测点，`local` 留在本地；月食保持当前点；先落到事件前一天再星轨过场。新增命令不得破坏这些行为与现有 `.id()` 锚点。

**新增事件命令（统一掩凌事件中心）：**

| 命令 | 作用 | 修改状态 |
| --- | --- | --- |
| `getOccultationEvents` | 查询事件（时间/类型/站点/半径/订阅） | 否 |
| `getOccultationEvent` | 单事件详情（含可选本地食相） | 否 |
| `computeOccultationLocal` | 计算指定站点局部接触/可见性 | 否（缓存可写） |
| `getOccultationBand` | 返回 GeoJSON/简化带形 | 否 |
| `getOccultationDataStatus` | TLE/预报/manifest/年龄/许可状态 | 否 |
| `refreshOccultationData` | 用户主动更新数据 | 是 |
| `importOccultationData` | 导入 TLE/预报文件 | 是 |
| `getOccultationSubscriptions` | 读取订阅 | 否 |
| `setOccultationSubscription` | 新增/更新订阅 | 是 |
| `deleteOccultationSubscription` | 删除订阅 | 是 |
| `getOccultationReminderPlan` | 预览未来提醒 | 否 |
| `refreshOccultationReminders` | 重排代理提醒 | 是 |
| `addOccultationToCalendar` | 写入系统日程 | 是 |
| `removeOccultationFromCalendar` | 删除系统日程 | 是 |
| `getGeofencePlan` | 查看围栏计划/状态 | 否 |
| `refreshOccultationGeofences` | 注册/清理围栏 | 是 |
| `gotoOccultationEvent` | 原子跳转（时间/地点/视角/FOV） | 是（模拟状态） |
| `getOccultationMapState` | 事件地图状态（在线/离线回退、选中、图层、覆盖物数、上一/下一） | 否 |
| `setOccultationMapLayer` | 图层开关/过滤 | 是（UI 状态） |
| `selectOccultationEvent` | 选中事件（列表/地图同步） | 是（UI 状态） |
| `openUiPanel astro` + 食凌现象模式/事件选择命令 | 打开现有天文计算面板并进入食凌现象模式/事件；事件地图沿用现有全屏模态入口 | 是（UI 状态） |

### 14.2 请求/响应约定

```json
{
  "ok": true,
  "requestId": "occ-...",
  "generatedAt": "2026-10-25T12:00:00Z",
  "warnings": ["tle-age-6h", "path-may-shift"],
  "data": {}
}
```

- 错误：`{ok:false, code:"...", error:"...", retryable:true}`。
- 所有列表返回稳定排序；分页用 `cursor/limit`，不要一次返回数千事件。
- CLI 与 UI 共用 `OccultationEventService`，不允许“界面能看、CLI 不能查”。
- 修改系统提醒/日历/围栏的命令标记 `mutatesState:true`，批处理需确认。
- 地图导航/选点用 `selectOccultationEvent`/`setOccultationMapSite` 等语义命令；不要用坐标点击做常规测试。

### 14.3 关键示例

**查询：**

```json
{
  "fromJd": 2461340.5,
  "toJd": 2461370.5,
  "kinds": ["solar-eclipse", "satellite-solar-transit", "satellite-lunar-transit"],
  "site": { "latitude": 22.5431, "longitude": 114.0579, "heightM": 0 },
  "travelRadiusKm": 80,
  "includeSubscribed": true,
  "limit": 100
}
```

**本地计算：**

```json
{ "eventId": "occl:satellite-solar-transit:sun:25544:20261027T001020Z",
  "site": { "latitude": 22.5431, "longitude": 114.0579, "heightM": 10 } }
```

**跳转：**

```json
{ "eventId": "occl:satellite-solar-transit:sun:25544:20261027T001020Z",
  "phase": "max", "siteMode": "event-site", "fovDeg": 1.2, "animate": true }
```

### 14.4 UI 契约

- 不新建平行面板：首版事件中心在现有 `AstroPanel` / `食凌现象` 内扩展；新增模式、筛选、事件卡和地图弹窗只追加稳定 `.id()`，不得改名/删除既有 `astro-*`、日月食详情/食域地图相关锚点。
- 新增锚点示例：事件模式/筛选 chip、事件详情返回、事件地图图层开关、事件地图 canvas/列表、上一/下一事件、点选重算按钮等；具体命名在实现时登记到 UI 契约基线。
- 完成前运行 `node scripts/check-ohos-ui-contract.mjs`；不得重命名/删除既有锚点。
- 地图状态通过 `getOccultationMapState` 与现有 `getAstroPanelState` 读回，包括在线/离线回退、选中事件、过滤、图层、覆盖物数量、上一/下一；截图只做视觉验证，不用坐标点击代替语义操作。
- 新增命令按探测驱动流程验证：`getAstroPanelState`/`getUiPanelState` 确认面板与模式，再执行事件选择/地图图层/跳转，最后回读状态；CLI 与 UI 共用同一事件服务。

---

## 15. 权限、隐私与合规

### 15.1 权限增量

| 权限 | 用途 | 授权方式 | 何时申请 | 备注 |
| --- | --- | --- | --- | --- |
| `ohos.permission.INTERNET` | 下载 TLE/预报/静态镜像 | normal | 仅用户显式触发更新 | 当前 `harmonyos/module.json5` 已声明；新增来源仍需登记 `NETWORK-INVENTORY.md`/`network-sources.json` 并提供回退 |
| `ohos.permission.GET_NETWORK_INFO` | 判断在线/离线以切换地图回退与更新状态 | normal | 已有声明 | 不用于画像；仅本地网络状态判断 |
| `ohos.permission.LOCATION` + `APPROXIMATELY_LOCATION` | 当前点/站点/围栏 | user_grant | 用户点定位/到达提醒 | 已在工程中，保持现有流程 |
| `ohos.permission.LOCATION_IN_BACKGROUND` | 后台围栏 | user_grant（系统设置“始终允许”） | 用户开启到达提醒后引导 | 新；不能仅靠弹窗 |
| `ohos.permission.READ_CALENDAR` | 读取可写日历/去重 | user_grant | 点“加入日程” | 新；当前工程未接入 Calendar Kit |
| `ohos.permission.WRITE_CALENDAR` | 写入/更新日程 | user_grant | 点“加入日程” | 新；API 21+ 可评估 `WRITE_WHOLE_CALENDAR` |
| `ohos.permission.PUBLISH_AGENT_REMINDER` | 系统代理提醒 | AGC 权益 + Profile | 现有 | 已声明且已有天象/卫星提醒；权益待确认 |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | 长时任务 | — | 不使用 | 避免为围栏申请常驻 |
| `ohos.permission.MICROPHONE` | 不使用 | — | 不申请 | 与 SkyTiming 分开 |
| `ohos.permission.CAMERA` | 本功能不使用 | — | 不新增申请 | 工程已有声明（其他功能使用），掩凌功能不依赖相机 |

- 所有权限申请前有解释文案；拒绝后提供可理解的状态与系统设置入口，不反复弹。
- 首次隐私同意前不初始化 Qt、不联网、不读取位置/日历、不申请通知。

### 15.2 联网与数据最小化

- 下载请求不带：精确位置、设备 SN/UDID、账号、日历/订阅内容、查询词。卫星/TLE 更新仅由用户主动触发或经登记的构建期镜像流程提供，离线构建下继续拒绝远程刷新、只允许本地导入（与当前原生守卫一致）。
- 现有 `CalendarEclipsePetalModal` 的在线花瓣底图与离线 Canvas 回退分别处理网络/隐私失败；新增事件地图不得在隐私未同意或后台创建 `MapComponent`。
- 若服务端按区域提供事件目录，区域粒度应粗（如 5°×5° 或省级），并在隐私说明中写明“区域请求可能推断大致位置”；优先全球目录/客户端筛选。
- 地图底图请求由花瓣地图处理；隐私说明写明地图服务会收到地图区域/设备网络信息，按华为地图条款。
- 不接入第三方统计/广告 SDK；不把事件订阅用于画像/营销。
- 日志不记录精确坐标；错误日志可用事件 ID/站点哈希。

### 15.3 地图与地理表述

- 底图使用已接入的花瓣地图；不下载/叠加 OSM 瓦片、不使用参考站底图。
- 科学带形/中心线是天文可见区域，不是行政边界；不得用其暗示领土/边界。
- 中国相关地名、区域、民族/文化表述遵循项目规范；中国台湾地区、中国香港特别行政区、中国澳门特别行政区使用官方表述。
- 不在应用内绘制未经批准的边界/领土数据；文化/历史叠加与掩凌科学图层分开。
- 地图截图/分享如包含底图，需遵守地图服务条款；默认分享可只分享带形+文字，不带底图。

### 15.4 数据许可与署名

- 详情页“数据来源”展示 provider/product/version/epoch/license/attribution。
- 未确认许可的数据不随包/不镜像；测试阶段使用占位/公开样例并标注“测试数据”。
- 服务端派生事件仍保留上游署名；不删除水印/版权信息。
- 商用发布前完成法务评审：CelesTrak/Space-Track、MPC、Gaia、IOTA/ILOC、NASA、花瓣地图。

### 15.5 太阳安全

- 所有太阳事件（日食、凌日）显示“必须使用合格太阳滤光片；禁止裸眼/普通望远镜直接观测”。
- 若未来接入望远镜控制，必须在固件/应用层阻止无滤光片指向太阳；本设计不实现自动太阳指向。
- 通知/卡片/日程描述都带安全提示；不因“事件罕见”弱化警告。

---

## 16. 验证与验收

### 16.0 现有基线回归（改造不得破坏）

- 日食/月食/行星凌日三模式与切换，包括非地球观测点模式标签与列表；现有菜单/面板入口和 `astroHub.ets` 工具/分区列表。
- `getEclipses` 按月分片、进度/取消、按日期/类型筛选；`OhosEclipseJob` 长任务轮询不阻塞 UI。
- `getSolarEclipseMap`/`getLunarEclipseMap` 缓存与加载状态；`CalendarEclipseMapCard` 内嵌图与 `CalendarEclipsePetalModal` 全屏在线/离线双态、点选本地食况、模拟观看、阶段 chip、观测点/最佳点定位。
- 日月食列表/详情复用 `CalendarEclipseItemCard` 及详情布局；「查看最佳点」「本地查看」「查看」按钮语义；`viewAstroEclipse first|<jd>[|local]` 与 `viewAstroEclipse` 回读状态（移动观测点/留在本地/月食保持站点、先落到事件前一天再星轨过场、目标与 FOV）。
- 现有天象日历卡片、通知/订阅、卫星面板、桌面卡片和现有测试（含 `scripts/test-ohos-*`、`node scripts/check-ohos-ui-contract.mjs`）保持通过。

### 16.1 黄金样例

| 类型 | 样例 | 对比基准 |
| --- | --- | --- |
| 日全食 | 2027-08-02（埃及/西班牙） | NASA 路径表/中心线/宽度/持续时间；本机 `generateEclipseMap` |
| 日全食 | 2024-04-08（北美） | NASA 路径/接触时刻 |
| 日环食 | 选一已知环食 | NASA 路径/环食带宽度 |
| 月掩星 | 2026/2027 亮星事件 | IOTA/ILOC 预报；本地 D/R |
| 月掩掠掩 | IOTA 2026 掠掩 | 掠掩带/接触序列 |
| 小行星掩星 | IOTA 高 Rank 事件 | 路径/宽度/时刻/Rank |
| ISS 凌日 | 用户参考图 2026-10-27 深圳附近 HST/ISS 事件（若可复现） | Transit-Finder/Orbitron；本地走廊 |
| 中国空间站凌日 | 已知事件 | 同上 |
| 月食/行星凌日 | 现有 `getEclipses`/`getPlanetaryTransits` | 现有结果一致性 |

### 16.2 功能矩阵

- 事件列表：类型/日期/距离/高度/订阅过滤；空状态；过期状态；现有日月食列表与模式筛选不回归；非地球观测点只读列表、不显示地面带地图。
- 日食：已有食域地图/中心线/南北界/本影轮廓/最佳点跳转/本地 C1–C4；统一事件后地图与查看行为回归；本影动画等 V2 项另列。
- 月食/行星凌日：现有列表/月食食域地图回归；新增行星凌日昼夜可见区（如纳入 V1）。
- 月掩：可见区/界限/掠掩带/本地 D/R/白天提示。
- 小行星：带/不确定区/Rank/本地接触/星等下降。
- 卫星：ISS/CSS/HST 太阳/月亮；多带叠加；点选重算；TLE 年龄；卫星受照/地影；低置信度。
- 地图：复用现有花瓣地图全屏模态的在线/离线双态；新事件覆盖物 ready/fallback；大陆/港澳/台湾/海外坐标；跨境带；反经线；点选；图层；过滤；覆盖物上限/性能；退出释放。
- 订阅：规则匹配/提前量/勿扰/滚动窗口/更新重排/过期停止。
- 提醒：授权/拒绝/代理权益缺失/点击深链/通知文案。
- 日历：授权/拒绝/写入/更新/删除/系统删除后恢复/去重。
- 围栏：前台/后台权限/进入通知/过期/清理/失败降级。
- 卡片：无事件/过期/低置信度/点击路由/刷新。
- 跳转：冷启动/热启动/隐私未同意/事件过期/目标地平线下/退出恢复。
- 离线/导入：断网、坏文件、校验失败、旧版回退、用户导入覆盖。

### 16.3 坐标测试

- WGS84→GCJ02→WGS84 往返：北京、上海、深圳、香港、澳门、台北、东京、纽约；误差 < 2 m 量级（地图 API 精度内）。
- 跨境带：大陆—香港/澳门—海外；显示接缝/裁剪；不出现整体偏移。
- 反经线：日食/卫星带跨 180°；多边形不横穿整张地图。
- BD-09 导入：已知点转换到 WGS84；标注来源/误差。
- 观测点海拔：0/1000/4000 m 对接触时刻的影响；标高基准提示。
- 时区：跨时区事件列表/弹窗/日历；DST 地区；UTC 切换。

### 16.4 性能与稳定性

- 100 条列表 <100 ms（缓存）；日食路径 <2 s；卫星走廊 <500 ms；地图覆盖物更新 <150 ms。
- 地图页 30 条带：滚动/缩放无明显卡顿；覆盖物数量不超限；退出无泄漏。
- 后台任务 2 分钟内结束；失败可恢复；不 ANR。
- 断网/弱网/超时/坏 JSON/坏 TLE/大文件/压缩炸弹测试。
- 低电量/后台冻结/进程被杀/重启后的提醒/围栏/卡片状态。

### 16.5 安全与合规验收

- 太阳事件所有入口有安全提示；无自动太阳指向。
- 不把 GCJ02 写入天文/围栏/分享。
- 不上传精确位置/设备 ID/日历内容；网络请求字段审计通过。
- 数据来源/许可/署名可见；未授权数据不随包/不镜像。
- 地图底图/边界/地名符合规范；不出现把中国台湾地区等表述为独立国家的文案。
- `node scripts/check-ohos-ui-contract.mjs` 通过；语义 CLI 可完成导航/选点/图层/跳转验证。

---

## 17. 分阶段实施（按当前基线重排）

> 现有日/月食列表、详情、食域地图与最佳点跳转已经落地，不再是待实现项。下面的 A–E 不重做这些能力，而是先把它们纳入统一底座，再扩展卫星与掩星事件；原 S0 中的地图基础验证缩小为现有地图模态的通用覆盖物/性能/合规回归与 AGC 权益验证。
>
> 实施进展（2026-12-16）：阶段 A 的统一事件模型/适配服务、本地可见筛选、通用地图图层计划、事件级跳转命令与状态/CLI 查询已落地；日/月食最佳点跳转后快捷面板地点名称随动问题同步修复。阶段 B 已落地：原生 `StelOhosOccultationEngine` 复用卫星插件 SGP4/TEME 做任意 WGS84 站点的卫星凌日/凌月走廊扫描、中心线/南北界根求解、局部接触/持续时间/角直径/目标与太阳高度/受照与地影、TLE 年龄/置信度/过期降级；本地 TLE 来源复用卫星目录与导入，不新增网络入口。阶段 C 已落地：规范化 `ohos-occultation-forecast-v1` 预报 schema、本地导入/合并/替换/校验失败预览与用户目录持久化、来源/许可/署名/revision；月掩星平均月缘本地 D/R、高度与月光重算；小行星掩星在数据充分时本地接触/弦长/星等下降，不足时 `limitedData` 仅给可见性与带内判断。食凌现象页新增「卫星凌日」「掩星预报」模式，复用 `CalendarEclipsePetalModal` 通用覆盖物模式实现全屏走廊/带形地图（筛选、中心线/界限/不确定区/昼夜图层、上一/下一、点选重算、离线平图回退与 30 条覆盖物上限）。2026-12-16 二次修订：卫星扫描扩展至太阳/月亮/水星/金星/火星/木星/土星目标（事件 kind `satellite-planet-transit`、行星颜色/筛选 `planet`、Planet 跳转）、可见带/天数/高度角与卫星/目标多选参数；列表改为封面卡点击进入详情页（内嵌 `OccultationMapPreview` 地图预览 + 过境/预报详情 + 本地重算 + 跳转），主界面参数收进参照桌面端「搜寻选项」的居中弹窗筛选器（卫星/目标天体 chips、可见带/天数/轨道数据/数据版本行、高度角滑条、取消/确定草稿语义；OEM 明确未接入不伪造）。2026-12-16 算法复核：可见半径默认 50 公里，挡位改为 1–10 公里（步长 1）、10–130 公里（步长 20：30/50/70/90/110/130）与 200/300/500 公里；修正卫星走廊最近点与地图采样缺陷——原几何仅 21 个采样点（约 700–800 km 间距），导致 50 公里范围漏掉近旁事件并高估距中心线距离，现走廊中心线约每 30 s 采样、约 21 个关键点求解南北界后插值，最近中心线点/时刻用黄金分割细化；事件本地量改在观测点计算（与天文通/桌面端一致）：最小角距、目标/卫星高度方位、距离、速度、实际见凌时长与 localVisible，搜索半径内未实际见凌的近旁走廊事件也保留（durationSec 0），并输出距走廊中心线距离与最近中心线点。与天文通 2026-12-16 21:32 截图（北滘 22.91N,113.21E，中国空间站/国际空间站，太阳/月亮，15 天，50 公里）逐条核对：三条太阳事件时间 12-18 15:21:02、12-21 11:39:47、12-25 11:48:59（参考 15:21:01、11:39:47、11:48:59），距中心线 31.2/12.0/3.1 km（参考 30.7/10.5/2.62 km），目标高度 26.8/42.4/42.8°、方位 225.9/165.9/168.1°（与参考一致），差异处于本地 TLE 历元差异范围内。2026-12-16 精度细化与界面复查：原生 `StelOhosOccultationEngine` 将 SGP4/TEME 卫星状态经 IAU-2000B 章动与分点差 EqEq 旋转到平赤道/平春分点 of date 后再与太阳系星历、站点比较；测地距离改 WGS84 Vincenty，走廊偏移用 WGS84 子午圈/卯酉圈半径，中心线固定点迭代收敛至 1 mm。复测北滘三条太阳事件时间 12-18 15:21:02、12-21 11:39:48、12-25 11:48:59，距中心线 31.35/11.88/2.85 km（参考 30.7/10.5/2.62），最小角距 137.9′/62.8′/12.9′（参考 135.1′/55.6′/11.8′），事件 3 本地可见、持续 0.473 s；剩余 0.2–1.4 km 差异主要来自本地 TLE 与参考官方星历/OEM 的轨道精度，继续细化需接入 OEM/OPM 官方星历或更新 TLE。地图与列表：卫星/预报列表改为沉浸式飞掠示意图卡（`OccultationTransitDiagram` 融入卡片底图右侧，详情页同图作题图），`当前位置可见 / 近旁经过` 状态内置于 item（不再外部分组）；详情视图按事件 ID 重建修复 ISS 详情残留 CSS 数据；全屏地图用 `addCircle` 绘制品红粗描边当前搜索半径圈、按半径自适应缩放，移除卫星金色双圈标记；`splitOccultationRingAtDateline` 修正 ISS 跨反经线走廊环被拆成开放条带导致地图带形畸变/线条重叠的问题。示意图进一步按相对距离/大小与月相细化：圆盘视半径由目标角直径归一与角距视场自适应决定，近旁经过圆盘缩小、轨迹随角距移动，卫星标记按卫星/目标角直径比缩放；月球按事件 `jd` 计算光照比例与盈亏方向并绘制真实月相（残月/弦月/凸月/满月），暗面为地照色且移除日食式光环；图例更正为「品红圈=当前搜索半径」。方向统一：原生 `satelliteSkyDirection` 在观测点天球切面输出 `skyOffsetPositionAngleDeg`（目标→卫星偏移位置角）与 `skyTrackPositionAngleDeg`（卫星相对目标视运动方向位置角，均自天球北起向东量）；示意图统一天球北向上、东向左，删除 seed 随机斜率并用真实方向绘制轨迹线与箭头，详情页题图右上角加 `↑N` 徽章（不加说明文字），列表 item 不标注北向；预报事件由小行星 RA/Dec 速率或月球向东运动近似方向，缺字段时回退统一东西向。行星凌日列表 item 同步改为同款沉浸式飞掠示意图卡：原生 `getPlanetaryTransits` 增加目标/遮掩体视直径与天球切面偏移/轨迹位置角（`ohosPlanetaryTransitSkyDirection`），卡片以太阳圆盘 + 水星/金星真实轨迹方向绘制，内嵌「当前位置可见/当前地点不可见」状态徽章、食分/距日/时长与 C1·食甚·C4。细节与验证见 `docs/harmonyos/CHANGELOG.md`。

### 阶段 A：统一事件底座与现有日/月食收口

1. 定义统一 `OccultationEvent` / 几何模型，在 `OccultationEventService` 中把现有 `EclipseItem`、`CalendarEclipseMapData` 适配为事件对象；保留现有 `AstroStore`/`AstroCalcController` 日/月食链路与缓存。
2. 在现有「食凌现象」页扩展事件模式/筛选与统一列表项/详情（继续复用 `CalendarEclipseItemCard`）；暂不新增一级面板；非地球观测点保持列表模式。
3. 从 `CalendarEclipsePetalModal` / `EclipseContourBuilder` 抽出通用地图覆盖物控制器，先让日/月食图层走通用接口并保持现有 UI/离线回退/点选食况回归，再支持通用事件选择、过滤、上一/下一。
4. 泛化跳转：保留现有 `viewAstroEclipse`/`viewEclipseAtLocation` 行为，抽出事件级 `gotoOccultationEvent` 与会话语义（最佳点/本地/月食规则、星轨过场、FOV、落地横幅/恢复、目标地平线下降级）。
5. 新增事件查询/本地重算/地图状态等语义 CLI 与状态回读；更新过期文案（`astroHub.ets` 等）；补回归测试与 UI 契约基线。
6. 验收：`scripts/test-ohos-astro-eclipse-map.mjs` 等现有测试与 2027/2024 日食金样例通过；现有天象日历卡片与日月食命令不回退；统一事件查询能列出并返回现有日月食。

### 阶段 B：卫星凌日/凌月 + 多走廊地图

1. 新增 `SatelliteTransitEngine`（复用 SGP4/TEME 传播）：任意 WGS84 站点/旅行半径的走廊扫描、中心线与南北界、接触时刻/持续时间/卫星角直径/高度/太阳高度/卫星受照与地影。
2. 事件数据准备：复用卫星目录/来源配置/本地 TLE 导入；补事件所需的历元年龄、过期降级、置信度/来源署名；新增下载入口按 `NETWORK-INVENTORY.md`/`network-sources.json` 登记，保持离线回退。
3. 多事件全屏地图（沿用现有全屏模态）：全部/仅太阳/仅月亮/仅选中、中心线/观测点/旅行圈开关、上一/下一、点选任意点重算、离线平图回退与覆盖物上限控制。
4. 卫星事件详情与跳转：最佳/最近走廊点、持续时间、角直径、卫星受照/地影、TLE 有效期提示、事件预览与星图跳转。
5. 验收：ISS/中国空间站/HST 黄金事件与 Transit-Finder/独立基准对比；TLE 年龄/过期；多带性能、坐标转换与离线回退。

### 阶段 C：月掩星与小行星掩星（预报消费 + 本地重算）

1. 规范化预报 schema、导入/解析/预览“新增/更新/移除/校验失败”、版本 revision、来源/许可/署名字段；首版消费 IOTA/ILOC 等预报，不在手机全量重算轨道。
2. 月掩星：可见半球/昼夜线、南北界限、掠掩窄带；本地 D/R、目标高度、太阳高度、月光影响；平均月缘 V1。
3. 小行星掩星：标称带、中心线、南北界、不确定区、Rank/置信度；在预报提供足够星位/轨道数据时做本地接触时刻、弦长/持续时间/星等下降；明确 `supportsLocalRecompute`，不足时只做地图插值与标注。
4. 地图图层/过滤/详情与置信度表达；订阅规则/统计字段准备；验收 IOTA/ILOC 黄金事件与不确定区表达。

### 阶段 D：订阅规则、提醒与系统触达

1. 扩展现有 `NotificationController` / `AstronomyReminderService` / `AstronomySubscriptionPolicy`：事件级规则（类型、目标、距中心线、目标高度、最高太阳高度、最短持续时间、最低 Rank、提前量、勿扰、站点），滚动窗口与 revision 变化重排；保留现有天象/卫星主题订阅。
2. `CalendarKitService`：用户主动“加入日程”时申请权限、写入/更新/删除/去重、拒绝后 `.ics` 回退；当前工程尚未接入。
3. `GeofenceService`：首版站点圆形围栏、后台定位权限引导/拒绝降级、过期清理。
4. 扩展 `AstronomyCardService`/`form`：掩凌卡片快照与点击路由；扩展 `QAbility` 事件级深链与隐私门禁后路由恢复。
5. 验收：权限矩阵、勿扰、代理提醒权益缺失降级、通知/卡片/日程深链、事件 revision 更新、系统删除日历/围栏清理。

### 阶段 E：后台刷新与服务端可选

1. WorkScheduler 只做下载/校验/缓存/`computePending`，不初始化 Qt；前台启动/回前台补偿计算与刷新卡片。
2. 静态镜像/清单/哈希/签名/回退；如获授权，部署服务端每日派生事件目录（不接收精确位置/设备 ID）。
3. 监控/告警/运维文档与服务端安全评审；数据来源页展示 provider/version/epoch/license/attribution。
4. 性能/弱网/长期稳定性/本地化/可访问性收口。
5. 验收：断网/弱网/进程被杀/重启/时区变化/数据更新与旧版回退。

---

## 18. 风险与待决事项

| 风险 | 影响 | 概率 | 缓解 |
| --- | --- | --- | --- |
| 数据许可不明确（MPC/IOTA；TLE 已通过自建镜像解决） | 无法随包/镜像/商用 | 中（TLE 已缓解，掩星预报仍高） | TLE 使用自建 CelesTrak 镜像并保留署名/历元/校验；MPC/IOTA 做许可确认或服务端派生事件 |
| 统一事件改造回归破坏现有日/月食体验或命令 | 既有推荐路径退化 | 中 | A 阶段只做适配和抽象，保留现有 `AstroStore`/`AstroCalcController` 链路与命令；先跑 16.0 回归再扩新事件 |
| 现有食域地图的通用覆盖物/多事件性能超出现验证范围 | 地图卡顿/超限/视觉偏差 | 中 | 沿用 `CalendarEclipsePetalModal` 双态与离线回退；限制同时显示事件数、简化几何、选中高亮；真机实测覆盖物上限与吞吐 |
| 跨境坐标转换错误 | 带形整体偏移 | 中 | WGS84 唯一源；沿用现有食域地图转换边界并做跨境/反经线回归；必要时分段裁剪 |
| WorkScheduler 不按日执行 | 数据/事件不更新 | 高 | 前台补偿；卡片过期提示；服务端可选；不承诺每日 |
| 代理提醒权益未批 | 后台提醒不可靠 | 中高 | 普通通知预览；明示限制；不伪造 |
| TLE 过期/路径偏移 | 用户去错地点 | 高 | 年龄/置信度；事件前复核；过期停止提醒 |
| 小行星预报不确定 | 带内也看不到 | 高 | 不确定区/Rank/概率；不承诺 |
| 月掩边缘地形误差 | 掠掩带偏移 | 中 | 标注平均月缘；V2 LOLA；事件前复核 |
| 地理围栏只有圆形 | 无法精确表达带 | 高 | 站点围栏优先；走廊圆链近似并明示；不声称精确 |
| 后台定位权限被拒 | 围栏不工作 | 高 | 前台检查降级；解释；不反复弹 |
| 日历写重复/用户删除 | 重复提醒/脏数据 | 中 | eventId 映射；更新/删除；not found 清理 |
| 地图覆盖物过多 | 卡顿/超限 | 中 | 简化/过滤/选中高亮；限制事件数；实测 |
| 网络/隐私合规 | 上架/审核风险 | 高 | NETWORK-INVENTORY、隐私政策、数据最小化、AGC |
| 太阳安全 | 用户受伤 | 低概率/高影响 | 强警告；望远镜禁指；通知/日程/卡片均提示 |
| 中国地图/地名合规 | 审核/合规风险 | 中 | 官方底图；不叠加边界；官方表述；评审 |

### 待决事项

1. **A–E 的启动范围**：现有日/月食已落地，建议先做 A（统一底座）和 B（卫星走廊）形成可用闭环，C（掩星预报）随后；是否把 C 纳入同一版本需确认。
2. **数据许可路线**：TLE 数据源已通过自建 CelesTrak 镜像解决，后续按镜像/署名/历元/校验规范接入即可；MPC/IOTA 掩星预报仍需确认“服务端派生事件 vs 原始数据再分发”。
3. **是否部署服务端每日任务**：当前服务器可托管静态文件；每日计算需要新服务、监控、安全评审。
4. **后台定位**：是否接受“始终允许”权限引导；若产品不接受，围栏只能前台检查。
5. **日历策略**：写入用户默认日历还是应用专用日历；是否需要批量同步。
6. **地图底图风格**：现有食域地图为全屏 3D 球面 + 离线平图；是否在卫星规划模式提供浅色默认与夜间深色，需确认视觉方向。
7. **“IOAA”原意**：确认是 IOTA 还是 IAU/MPC，避免接错数据源。
8. **卫星范围**：仅 ISS/中国空间站/HST，还是所有大型卫星；影响目录、计算量和许可。
9. **高程基准**：V1 用 MSL 近似是否可接受；精密掠掩是否需要 EGM96/局部 DEM。
10. **是否支持分享/导出带形**：涉及地图底图版权/坐标/隐私，需单独设计。
11. **订阅呈现方式**：是在现有天象日历订阅设置中增加“掩凌事件”规则页，还是独立入口；倾向复用现有 `NotificationController` 设置结构，避免两套通知权限/勿扰逻辑。

---

## 19. 参考资料

### 产品/事件

- CalSky（Wikipedia）：https://en.wikipedia.org/wiki/CalSky
- CalSky 后继站：https://calsky.io/
- Transit-Finder 帮助：https://transit-finder.com/help
- Transit-Finder 主站：https://transit-finder.com/

### 日食/掩星

- NASA Five Millennium Canon of Solar Eclipses：https://eclipse.gsfc.nasa.gov/SEcat5/SEcatalog.html
- NASA 2027-08-02 日全食路径表：https://eclipse.gsfc.nasa.gov/SEpath/SEpath2001/SE2027Aug02Tpath.html
- NASA Besselian elements 概览：https://eclipse.gsfc.nasa.gov/SEcat5/beselm.html
- IOTA（International Occultation Timing Association）：https://occultations.org/
- IOTA 2026 月掩/掠掩手册：https://occultations.org/publications/rasc/2026/lunar26.pdf
- GRAZPREP 手册：https://occultations.org/publications/rasc/2025/GRAZPREP5p0Manual.pdf
- Occult4 / OccultWatcher：https://occultations.org/（软件入口以站点为准）

### 轨道数据

- CelesTrak 使用政策：https://celestrak.org/usage-policy.php
- CelesTrak GP 数据格式：https://celestrak.org/NORAD/documentation/gp-data-formats.php
- Space-Track：https://www.space-track.org/
- IAU Minor Planet Center 数据页：https://www.minorplanetcenter.net/data
- JPL SBDB：https://ssd.jpl.nasa.gov/tools/sbdb_lookup.html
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

- `docs/harmonyos/specs/ASTRONOMY-CALENDAR.md`
- `docs/harmonyos/specs/NATIVE-ASTRONOMY-CALENDAR.md`
- `docs/harmonyos/specs/ASTRONOMY-NOTIFICATION-SUBSCRIPTIONS.md`
- `docs/harmonyos/specs/ASTRO-CALC-MOTION.md`
- `docs/harmonyos/specs/SATELLITE-PANEL-ORBIT-UX.md`
- `docs/harmonyos/research/NOTIFICATION-AND-FORM-ROADMAP.md`
- `docs/harmonyos/research/SATELLITE-TRANSIT-SHADOW-ROADMAP.md`
- `docs/harmonyos/specs/TOUCH-PICKING-OPTIMIZATION.md`
- `docs/harmonyos/NETWORK-INVENTORY.md`
- `docs/harmonyos/server/SERVER-SECURITY.md`

---

## 附录 A：事件 JSON 示例（卫星凌日）

```json
{
  "id": "occl:satellite-solar-transit:sun:25544:20261027T001020Z",
  "revision": "tle-2026-10-25T06:00Z|geom-3",
  "kind": "satellite-solar-transit",
  "subtype": "solar",
  "titleKey": "occ_satellite_solar_transit",
  "titleArgs": { "satellite": "ISS", "target": "太阳" },
  "occulter": { "id": "25544", "name": "ISS (ZARYA)", "type": "satellite" },
  "target": { "id": "sun", "name": "太阳", "type": "star" },
  "greatestJdUTC": 2461340.50625,
  "startJdUTC": 2461340.50624,
  "endJdUTC": 2461340.50626,
  "timeZone": "Asia/Shanghai",
  "band": {
    "kind": "satellite-solar-transit",
    "polygons": [
      { "exterior": [
        { "latitude": 22.5301, "longitude": 114.0412 },
        { "latitude": 22.5482, "longitude": 114.0611 },
        { "latitude": 22.5560, "longitude": 114.0720 },
        { "latitude": 22.5380, "longitude": 114.0520 }
      ] }
    ],
    "centerline": [
      { "latitude": 22.5350, "longitude": 114.0460 },
      { "latitude": 22.5520, "longitude": 114.0660 }
    ],
    "northLimit": [],
    "southLimit": [],
    "widthKm": 4.8,
    "lengthKm": 3.1,
    "directionDeg": 62.0,
    "pathHeightDatum": "WGS84-ellipsoid",
    "simplifiedToleranceM": 30
  },
  "confidence": "medium",
  "dataAgeSeconds": 21600,
  "uncertainty": {
    "timeSec": 0.4,
    "crossTrackKm": 0.8,
    "note": "TLE 6h; recheck before event"
  },
  "source": {
    "provider": "CelesTrak",
    "product": "stations.3le",
    "version": "2026-10-25T06:00Z",
    "fetchedAt": 1790000000000,
    "validUntil": 1790086400000,
    "epoch": "2026-10-25T05:12:00Z",
    "sha256": "...",
    "license": "pending-review",
    "attribution": "CelesTrak / 18 SDS / US Space Force"
  },
  "deepLink": "skyinstrument://occultation/event/occl%3Asatellite-solar-transit%3Asun%3A25544%3A20261027T001020Z?phase=max"
}
```

> 示例数值仅示意字段结构，不是可用的真实预报；实现时必须返回计算值。

## 附录 B：地图页关键文案

| key | 中文 | 英文 |
| --- | --- | --- |
| `occ_map_title` | 掩凌地图 | Occultation map |
| `occ_map_all` | 全部 | All |
| `occ_map_only_solar` | 仅凌日 | Solar only |
| `occ_map_only_lunar` | 仅凌月 | Lunar only |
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
| `occ_event_add_calendar` | 加入日程 | Add to calendar |
| `occ_event_arrival_reminder` | 到达提醒 | Arrival reminder |
| `occ_event_subscribe` | 订阅提醒 | Subscribe |
| `occ_event_view_sky` | 在星图中查看 | View in sky |

## 附录 C：实施前检查清单

- [ ] 现有基线回归通过：日/月食列表/详情、食域地图、最佳点/本地/月食查看、星轨过场、天象日历卡片复用、现有 `test-ohos-*` 测试。
- [ ] 复用 `CalendarEclipsePetalModal` 全屏模态；新增通用覆盖物/多事件在真机验证覆盖物上限、性能、坐标转换与离线回退。
- [ ] 数据许可/署名/镜像边界确认；未授权数据不随包；TLE/预报来源可追溯。
- [ ] `NETWORK-INVENTORY.md` 与 `data/ohos/network-sources.json` 已登记新来源；联网构建/隐私政策/权限说明与离线导入回退一致。
- [ ] 代理提醒权益/上限/点击路由验证；无权益时 UI 明示；现有天象/卫星订阅不回归。
- [ ] Calendar Kit 权限/写入/更新/删除/去重验证（当前工程尚未接入）。
- [ ] `addGnssGeofence` 前后台/权限/通知/清理验证（当前工程尚未接入）。
- [ ] 坐标转换/跨境/反经线/时区/海拔测试。
- [ ] 日食/卫星/小行星/月掩黄金样例对比；卫星走廊与掩星本地重算有独立基准。
- [ ] 地图多带叠加/过滤/点选重算/性能测试；离线 Canvas 与在线 `MapComponent` 双态一致。
- [ ] 太阳安全提示/望远镜禁指（如接入）验证；通知/卡片/日程/详情均覆盖太阳事件。
- [ ] 非地球观测点模式保持现有列表行为，不错误显示地面带地图。
- [ ] `node scripts/check-ohos-ui-contract.mjs`、`scripts/test-ohos-panel-builders.mjs` 与语义 CLI 通过。
- [ ] 中国地图/地名/边界合规评审。
