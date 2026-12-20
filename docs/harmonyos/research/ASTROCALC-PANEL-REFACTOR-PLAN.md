# 天文计算面板重构方案：Hub / 工具页 / 食凌现象拆分

- **状态：** 待审阅（2026-12-13）。本文只做规划；除 §9 记录的未提交原型外，不包含新的源码改动。
- **日期：** 2026-12-13
- **范围：** `harmonyos/ets-source/panels/astro/**`、`capability/AstroCalcController.ets`、`state/AstroStore.ets`、`common/types/StellariumTypes.ets`、`src/StelMainView.cpp` 中天文计算相关命令。
- **依据：** 真机 AppFreeze faultlog（Mate 80 Pro，2026-12-13）、设备实测耗时、桌面 `AstroCalcDialog` 代码与其中文翻译、`AGENTS.md` §17 模块边界规则。
> **2026-12-20 架构更新：** 本文 §2–§5 中关于日月食/行星凌日主线程分片、每朔望月 `refinePhase` 成本、掩星星表同步加载的旧说明已被 `research/ASTRO-CALC-ASYNC-WORKER-PLAN.md` 替代：日月食/行星凌日/掩星 5 类/卫星凌日/食带与本地食况已迁入原生 `AstroCalcWorker` 工作线程（主线程只轮询原子进度，取消置原子标志），桌面端公式作为日月食/行星凌日数值真值，星表改为运行时 `StarCatalogIndex`（不再分发预构建 `.bin`）。本文的面板信息架构、模块边界与 `.id()` 契约仍然有效。

- **与既有规划的关系：** 面板命名与归属服从 `research/PANEL-PLUGIN-ARCHITECTURE-ROADMAP.md`；代码结构服从 `research/ARKTS-PAGES-REFACTOR-PLAN.md` §17；本文解决天文计算面板的**信息架构与计算拆分**，不改变天文算法和精度。

## 1. 结论摘要

1. **闪退已定位：** 日食计算在 QtMainThread 上连续执行 `calcBesselParameters → SolarEclipseComputer::getJDofMinimumDistance → StelCore::update → SolarSystem::computePositions`，超过 6 秒后被 HarmonyOS AppFreeze 机制以 `BUSSINESS_THREAD_BLOCK_6S` 杀死。它不是 JS 异常，也不是应用自定义的错误码。
2. **重构方向：** 把「一级分组横条 + 二级页签横条」改为「**Hub 目录页 → 工具页 → 工具内模式**」。打开面板只进 Hub，不触发任何重计算；进入工具页只加载该工具的数据集。
3. **食凌现象拆分：** 参考桌面版「Eclipses / 食凌现象」，工具页内拆成 **日食 / 月食 / 行星凌日** 三个独立模式；原生命令增加 `kind`，不再让只要日食的用户为月食付费，反之亦然。
4. **分片：** 重命令统一 `pending + progress` + `requestLongRunning`；日食每片一个朔望月，目标单条命令 ≤1 秒、绝不连续阻塞超过 3 秒。
5. **兼容：** `astroGroup` / `astroTab`、`setAstroGroup` / `setAstroTab`、现有 `.id()` 锚点和插件直达全部保留。

## 2. 现状取证

### 2.1 导航结构

当前 `AstroPanel.ets` 使用两层水平导航，共 10 个页签：

| 一级分组 | 二级页签（`astroTab`） |
|---|---|
| 观测 | 今晚(5)、升降(2)、图表(4)、月相(9) |
| 位置与数据 | 位置(0)、星历(1)、行星(6) |
| 事件与历法 | 天象(3)、日食(7)、年历(8) |

分组定义见 `common/derive/astro.ets` 的 `astroGroupItems()` / `astroTabItemsForGroup()`。

### 2.2 现有加载触发点

| 触发 | 行为 | 位置 |
|---|---|---|
| 打开天文计算面板 | 直接 `loadAstroTab(astroStore.astroTab)`；若上次停在日食，会立即重算 36 个月 | `pages/MainWindowNativeNode.ets` 面板切换分支 |
| 点击一级分组 | `selectAstroGroup → selectAstroTab → loadAstroTab`，切组即加载组内当前页签 | `capability/AstroCalcController.ets:346-363` |
| 点击二级页签 | 预加载目标页签（命中缓存则 0 ms） | 同上 `selectAstroTab` |
| 修改参数/筛选 | 只重算当前页签 | 各 loader |

问题：用户只是「打开看看」或「切换分组」也可能触发重计算；日食/图表等重任务会在没有明确意图时启动。

### 2.3 顶部占用与代码体量

| 指标 | 现状 |
|---|---|
| 一级分组条 | 约 46 vp（32 最小高度 + padding/margin） |
| 二级页签条 | 约 38 vp（30 最小高度 + margin），手机需横向滚动 |
| 合计顶部导航 | 约 **84 vp** |
| `AstroPanel.ets` | **2,553 行** |
| `AstroPanel` 宿主回调 | 100+（`MainWindowNativeNode` 内联注入） |

### 2.4 闪退根因（真机实测）

2026-12-13 三份 `appfreeze-com.joinother.skyinstrument-*` faultlog 均为同一原因：

```
Reason:BUSSINESS_THREAD_BLOCK_6S
Tid:14629, Name:QtMainThread
#10 calcBesselParameters(bool)
#11 SolarEclipseComputer::getJDofMinimumDistance(double) const
#14 StelMainView::renderOhosFrameNow()
#09 StelCore::update(double)
#08 StelCore::updateTime(double)
#07 SolarSystem::computePositions(...)
#06 Planet::computePosition(...)
#03 KeplerOrbit::positionAtMeanAnomalyInVSOP87Coordinates(...)
```

- `getEclipses {"months":36}` 在 17:44:51.865 开始执行，17:44:56.575 触发 `BUSSINESS_THREAD_BLOCK_3S`，17:44:59.530 以 `BUSSINESS_THREAD_BLOCK_6S` 被 AMS 杀死（`FOREGROUND=1`）。
- 17:17 两次记录同样是 `getEclipses {"months":36}` + `getJDofMinimumDistance` 堆栈。
- 该事件名、3 秒/6 秒阈值、杀进程行为均由 HarmonyOS/OpenHarmony AppFreeze 框架定义，应用代码只出现在注释中，没有定义任何相关常量。
- 官方本地文档：`FAQ/技术质量/稳定性/AppFreeze-主线程卡死_THREAD_BLOCK_6S_故障定位/faq-stability-66`、`.../AppFreeze_应用冻屏_检测/appfreeze-guidelines`。
- 注意：用 DevEco Studio 的 Debug 按钮启动会自动关闭超时检测，无法复现；需正常安装启动验证。

### 2.5 性能差距（设备实测 vs 桌面）

| 场景 | 结果 |
|---|---|
| 设备：12 个月日食+月食（约 16 个朔望月） | 净计算约 **4.2 秒**（CLI 总计 4.9 秒） |
| 设备：36 个月 | 超过 6 秒，触发 AppFreeze（上述日志） |
| 设备：本地可见日食所在月份 | 净计算约 **1.2 秒**（CLI 总计 1.9 秒） |
| 桌面：10 年日食（约 120 个朔望月） | 用户实测 2–3 秒 |

差距来自三部分：

1. **算法范围不同。** 桌面「日食」页每个朔望月只做 `getJDofMinimumDistance → calcSolarEclipseData`，约 20 次 `core->update(0)`；鸿蒙版 `getEclipses` 把**日食、月食、本地可见性/接触点**合并到同一个 36 个月循环，并额外做了两次 `refinePhase`（新月 25 次 update、满月 25 次 update），每个朔望月约 **80–140 次 update**。
2. **单次 update 更贵。** `core->update(0)` 走 `StelCore::updateTime → SolarSystem::computePositions`，会计算太阳系全体天体并做光行时/光行差迭代；设备上约 2–3 ms/次，桌面约 1 ms/次。
3. **执行线程不同。** 桌面是普通 GUI 线程，卡顿只影响界面；鸿蒙的 QtMainThread 是 AppFreeze 监控的业务线程，连续 6 秒不返回事件循环就被系统杀死。

结论：即使完成分片，36 个月也不会回到桌面 2–3 秒；拆分日食/月食并去掉冗余计算后，目标是把单模式耗时降到可接受范围（见 §5.2）。

## 3. 目标与非目标

### 3.1 目标

- 打开天文计算面板**不触发任何重计算**，只展示轻量观测上下文。
- 一次只加载一个工具；离开工具页可取消未完成任务。
- 食凌现象拆成日食 / 月食 / 行星凌日，分别计算、分别缓存。
- 重命令可恢复、可进度、可取消；单片 ≤1 秒，任何情况下不连续阻塞 QtMainThread 超过 3 秒。
- 保留 `astroGroup` / `astroTab`、CLI 命令、`.id()` 锚点、插件与日历直达语义。
- 把 `AstroPanel.ets` 拆成 Hub + 10 个 feature 组件，host 只做壳层与端口注入。

### 3.2 非目标

- 不修改日食/月食/凌日的天文算法、精度或事件判定标准。
- 不新增 10 个 host 面板名（仍只有一个 `astro` 面板）。
- 不在本期做桌面版「全部日食 / 本地日食」四子页签的完整对齐。
- 不重写 i18n、不改变观测点切换、导出 CSV、时间跳转等既有功能语义。

## 4. 目标信息架构

### 4.1 第 1 级：Hub 目录页

```
更多功能
└─ 天象与数据
   └─ 天文计算（activePanel='astro'）
      └─ Hub 目录页
         ├─ 观测
         │  ├─ 今晚推荐
         │  ├─ 升降中天
         │  ├─ 观测图表
         │  └─ 月相日历
         ├─ 位置与数据
         │  ├─ 行星位置
         │  ├─ 星历表
         │  └─ 行星计算
         └─ 事件与历法
            ├─ 天象
            ├─ 食凌现象
            └─ 年历
```

手机纵向排列；平板可两列（左分区、右工具描述或最近结果）。每行包含：

- 工具名；
- 一行说明；
- 前置条件徽标（如「需先选中天体」）；
- 缓存状态（如「已生成 · 2026-12-13」）。

Hub 只调用轻量的 `getAstroCalcContext`（观测点、时间、太阳高度），**不调用任何 `get*` 计算命令**。

### 4.2 第 2 级：工具页模板

```
┌ [←] 食凌现象                    地球 · 深圳 17:44 ┐
│ [日食] [月食] [行星凌日]         ← 仅本工具的模式 │
│ 预测范围 [1年] [3年] [5年]  开始 [当前] [指定…]  │
│                                                  │
│ [正在推算… 23/41]  ← pending/progress 进度       │
│ ┌ 结果列表 ───────────────────────────────────┐ │
│ │ 2027-02-06 环食 · 沙罗 131 · 本地不可见      │ │
│ │ 2027-08-02 全食 · 沙罗 136 · 本地不可见      │ │
│ └─────────────────────────────────────────────┘ │
│ [重新计算] [导出 CSV]                            │
└──────────────────────────────────────────────────┘
```

规则：

- 返回箭头回 Hub；标题 + 观测点上下文常驻。
- 只显示当前工具需要的参数；高级参数收进「参数」折叠区。
- 只有确实存在多种算法的工具才保留模式分段。
- 重计算显示原生 `progress/total`，不只显示转圈。
- 模式切换触发对应命令；已完成的结果留在缓存，回切 0 ms。

### 4.3 工具/模式映射

| 新分区 | 工具页 | 工具内模式 | 旧 `astroTab` | 数据命令 | 前置条件 |
|---|---|---|---|---|---|
| 观测 | 今晚推荐 | — | 5 | `getTonightAstro` / `getWutTargets` | 无 |
| 观测 | 升降中天 | — | 2 | `getRTSCalendar` | 需选中天体 |
| 观测 | 观测图表 | 高度曲线 / 年度高度 / 可观测性 / 月距角 / 行星时序 | 4 | `getAltAzCurve` / `getAnnualElevation` / `getObservabilityCalendar` / `getLunarElongation` / `getPlanetTimeSeries` | 需选中天体 |
| 观测 | 月相日历 | — | 9 | `getMoonPhases` | 无（地球） |
| 位置与数据 | 行星位置 | 行星位置 / 日心位置 / 天体坐标 | 0 | `getPlanetPositions` / `getHeliocentricPositions` / `getCelestialPositions` | 无 |
| 位置与数据 | 星历表 | — | 1 | `getEphemeris` | 无 |
| 位置与数据 | 行星计算 | 行星数据 / 行星间距 | 6 | `getPlanetCalc` / `getPlanetPairDistanceCurve` | 按现有 `astroNeedsSelectedObject` |
| 事件与历法 | 天象 | — | 3 | `getPhenomena` | 无 |
| 事件与历法 | 食凌现象 | 日食 / 月食 / 行星凌日 | 7 | `getEclipses`（`kind`）/ `getPlanetaryTransits` | 无 |
| 事件与历法 | 年历 | — | 8 | `getAlmanac` | 无 |

### 4.4 食凌现象三模式与 PC 对照

桌面版该页签的正式中文名是「食凌现象」（`po/stellarium/zh_CN.po`：`msgid "Eclipses"` → `msgstr "食凌现象"`；`src/gui/astroCalcDialog.ui`：`Eclipses and transits`）。其子页签为：

| 桌面子页签 | 中文 | 鸿蒙对应 |
|---|---|---|
| All Solar Eclipses | 全部日食 | 日食模式（全球日食 + 本地可见性字段） |
| Local Solar Eclipses | 本地日食 | 日食模式（现有逐行本地字段，不再拆页签） |
| Lunar Eclipses | 月食 | 月食模式 |
| Planetary transits | 行星凌日 | 行星凌日模式 |

推荐三个模式放在「食凌现象」工具页内部，不拆成三个 Hub 条目：

- 与 PC 版「一个主页签 + 子页签」的形态一致；
- 不增加 Hub 行数与导航层级；
- 现有日食列表已经逐行携带 `localVisible` / 本地食甚 / 初亏复圆，拆成「全部/本地」只会变成同数据过滤，反而多一层。
- 不保留「全部」合并模式；`kind=all` 仅作为 CLI/旧调用的兼容默认值。

## 5. 计算拆分与分片

### 5.1 `getEclipses` 增加 `kind`

payload：

```json
{"months":36,"jd":2461387.9,"kind":"solar"}
```

- `kind`：`"solar" | "lunar" | "all"`，默认 `"all"`（兼容旧 UI、CLI、测试）。
- 地球观测者分支按 kind 跳过不用的那支：

```cpp
const bool wantSolar = (kind == "all" || kind == "solar");
const bool wantLunar = (kind == "all" || kind == "lunar");
...
if (wantSolar) { /* 新月 → getJDofMinimumDistance → 日食 + 本地字段 */ }
if (wantLunar) { /* 满月 → refinePhase(180°) → 月食字段 */ }
```

- `OhosEclipseJob` 的 key 加入 `kind`；不同 kind 不共享分片状态。
- 非地球观测者的快速分支照常计算，结果按 kind 过滤。
- 进度仍按朔望月计：`progress` / `totalLunations`。

### 5.2 成本估算

以设备实测（约 2–3 ms/次 `core->update`）折算：

| 计算 | 每朔望月 update 次数（约） | 36 个月分片后预计 |
|---|---:|---:|
| 当前合并（日月食） | 80–140（含本地精化尖峰） | 12–15 秒 |
| 仅日食 | 60–80 | 8–10 秒 |
| 仅月食 | ~30 | 3–5 秒 |
| 行星凌日 | 独立、轻量 | 秒级 |

说明：数值来自 12 个月/本地可见月份实测的外推；实施后需在真机重新采样确认。

### 5.3 全命令分片清单

| 命令 | 规模 | 当前状态 | 计划 |
|---|---|---|---|
| `getEclipses` | 12/36/60 个月，数千次 update | 工作区原型已按朔望月分片 | 增加 `kind`，保持每片一个朔望月 |
| `getRTSCalendar` | ≤366 天 | 已按天分片（18 ms） | 保持 |
| `getObservabilityCalendar` | 每天 25 采样 | 已按天分片（18 ms） | 保持 |
| `getWutTargets` / 今晚 | 候选对象扫描 | 已按候选分片（18 ms） | 保持 |
| `getAltAzCurve` | ≤72 h、步长 ≥5 min → ≤864 采样 | 未分片 | 按采样批次分片（如 24 点/片） |
| `getAnnualElevation` | 367 天、每 3 天 → 123 采样 | 未分片 | 按月/季度分片 |
| `getPlanetTimeSeries` | `days` ≤3650、`stepHours` 1–240 | 未分片 | 按天批次分片，并给 UI 范围上限 |
| `getMoonPhases` | ≤365 天 + 相位搜索 | 未分片 | 按 30 天批次分片 |
| `getEphemeris` | ≤31 天 × 多天体 | 未分片 | 实测后决定，必要时按天分片 |
| `getPhenomena` / `getAlmanac` | 月/年跨度 | 未分片 | 按月分片 |
| `getPlanetPairDistanceCurve` | 按天采样 | 未分片 | 按天批次分片 |
| `getPlanetCalc` 等 | ≤10 天体 | 同步 | 保持 |

### 5.4 长任务协议

重命令统一：

- 返回 `{ok:false, pending:true, progress:<已完成>, total<...>:<总量>}`；
- ArkTS 使用 `CommandPort.requestLongRunning`（100 ms 轮询 + progress + `isCancelled`）；
- 原生侧保存可恢复状态（cursor、累计结果、原始 JD/topocentric），每片结束恢复模拟时间；
- 参数/观测点/选中对象变化时，新 key 取代旧任务；离开工具页通过 `isCancelled` 停止轮询；
- 目标：单片 ≤1 秒；任何一片不得接近 3 秒告警阈值。

### 5.5 加载、缓存与取消规则

1. 打开 `astro` 面板只进 Hub，调用 `getAstroCalcContext`；不再调用 `loadAstroTab`。
2. 进入工具页才加载该工具；一次只加载一个数据集。
3. 参数变化只重算当前工具；其他工具结果保留。
4. 离开工具页/回 Hub：停止轮询；原生任务在收到不同 key 或显式取消时丢弃。
5. 同一时刻最多一个重计算任务；切换工具时新任务取代旧任务。
6. 缓存键 = 工具 id + 观测点/地点 + 选中对象 + 参数 + kind；回访已算过的工具 0 ms。
7. 已完成的结果可在 Hub 行显示「已生成」徽标，但不代表会自动重算。

## 6. 代码落点

### 6.1 文件布局

```
harmonyos/ets-source/panels/astro/
  AstroPanel.ets                  # 壳/路由：Hub ↔ 工具页、滚动、上下文、导出
  hub/AstroCalcHub.ets            # 目录列表（3 个分区、10 个工具行）
  features/AstroTonight.ets
  features/AstroRts.ets
  features/AstroGraph.ets
  features/AstroMoonPhases.ets
  features/AstroPlanetPositions.ets
  features/AstroEphemeris.ets
  features/AstroPlanetCalc.ets
  features/AstroPhenomena.ets
  features/AstroEclipseTransit.ets
  features/AstroAlmanac.ets
  common/AstroFeatureHost.ets     # 窄接口：每个工具只注入自己需要的回调
```

- `AstroPanel.ets` 保留 Hub/工具页切换、返回、滚动、观测点切换、导出、动画；不再包含各工具 UI 主体。
- 每个 feature 组件自持模式分段与参数行；host 只传递窄接口，不再把 100+ 回调灌入一个组件。
- 新增代码遵守 `AGENTS.md` §17：feature UI 是组件，不是 host `@Builder`；宿主 `@Builder` 只做薄适配；纯格式化/决策放 `common/derive`。

### 6.2 状态与路由

- 保留 `astroGroup` / `astroTab`（CLI、`publishAstroPanelState`、插件直达依赖）。
- 新增 `astroPage: 'hub' | 'tonight' | 'rts' | 'graph' | 'moonPhases' | 'positions' | 'ephemeris' | 'planetCalc' | 'phenomena' | 'eclipseTransit' | 'almanac'`。
- `astroPage` 与 `astroTab` 双向映射：进入工具页时同步设置 `astroGroup` / `astroTab`；Hub 状态保留最后一次工具页的 tab 值。
- 启动恢复的 `astroTab` 只用于在 Hub 中高亮「上次查看」，**不直接打开工具页、不触发加载**。
- 插件/日历/卡片直达通过 `astroRequestedTab` 或显式 `openAstroTab` 标记，直接进入工具页（保持现有深度链接体验）。

### 6.3 Host 边界

- 宿主仍只在 `activePanel === 'astro'` 分支挂载 `AstroPanel`；不新增面板名。
- 每个 feature 的 host 回调按需注入，例如日食只需要 `loadEclipses` / `reloadEclipses` / `chooseEclipseStartDate` / `fmtClock` / `jumpToJdSmooth`，不再共享整个 100+ 回调对象。
- 模式切换、参数变化、进度展示由 feature 组件调用 `AstroCalcController` 的具名 loader；控制器不 import ArkUI。

### 6.4 CLI 与 `.id()` 契约

- `setAstroGroup 0..2`：定位 Hub 分区（不再自动选中并加载组内页签）。
- `setAstroTab 0..9`：直接打开对应工具页并触发该工具加载（保持自动化脚本可用）。
- `setAstroFilter` / `setAstroScroll` / `getAstroPanelState` 保持；`getAstroPanelState` 增加 `page` 字段（`hub` 或工具 id），保留 `tab` / `group` / `transitioning`。
- `.id()` 锚点不删不改：
  - `astro-group-N` 放在 Hub 分区标题；
  - `astro-tab-N` 放在工具行；
  - `astro-planet-switcher`、`astro-open-calendars-btn`、`astro-content`、各结果行 id 等保留。
- 每次 UI 改动后运行 `node scripts/check-ohos-ui-contract.mjs`。

### 6.5 测试

- 更新 `scripts/test-ohos-astro-motion.mjs`：分组切换从「加载组内页签」改为「进入 Hub 分区且不加载」；工具页切换仍保留预加载/动画/取消断言。
- 更新 `scripts/test-ohos-astrocalc-multiworld.mjs`：保留多天体断言；新增 `kind` 分支、分片状态、`requestLongRunning`、进度字段断言。
- 新增 Hub 导航测试：10 个工具行 → 对应 `astroPage` / `astroTab`；`setAstroGroup` 不触发加载；`setAstroTab` 触发对应 loader。
- 新增日食/月食拆分测试：`kind=solar` 不执行月食分支，`kind=lunar` 不执行日食分支，`all` 仍产生两种事件。
- CLI 冒烟：`openUiPanel astro` → Hub；`setAstroGroup 2` → 事件与历法分区；`setAstroTab 7` → 食凌现象页；等待 `transitioning=false`，只验证页面切换，不以 tab 一致代替计算完成。

## 7. 兼容性与迁移

### 7.1 旧 `astroTab` 映射

| 旧 tab | 新工具页 | 新 `astroPage` | 工具内模式 |
|---:|---|---|---|
| 5 | 今晚推荐 | `tonight` | — |
| 2 | 升降中天 | `rts` | — |
| 4 | 观测图表 | `graph` | 5 种（沿用 `graphMode` 1–5） |
| 9 | 月相日历 | `moonPhases` | — |
| 0 | 行星位置 | `positions` | 3 种（沿用 `positionMode` 0–2） |
| 1 | 星历表 | `ephemeris` | — |
| 6 | 行星计算 | `planetCalc` | 2 种（沿用 `planetCalcMode` 0–1） |
| 3 | 天象 | `phenomena` | — |
| 7 | 食凌现象 | `eclipseTransit` | 3 种（新 `eclipseMode` 0=日食、1=月食、2=行星凌日） |
| 8 | 年历 | `almanac` | — |

### 7.2 持久化

- `SettingsRepository` 持久化 `astroTab` / `astroGroup`（默认 5/0）。重构后：
  - 启动恢复只用于 Hub 高亮，不自动加载；
  - 若旧值非法，回落默认并保持 Hub。
- `eclipseMode` 目前不持久化；0/1 → 0/1/2 的语义调整不需要迁移已保存数据。
- `eclipseKindFilter`（全部/日食/月食）在 UI 中移除；CLI 兼容字段可保留但由模式派生，不再单独驱动加载。

### 7.3 插件、日历与卡片直达

- `PluginFeatureController.openAstroTab(tab, graphMode?)`：保持设置 `astroGroup` / `astroTab` 后直接打开对应工具页。
- `CalendarLandingController.handleAstro(card)`：保持按事件类型落地到工具页与时间。
- 桌面卡片/通知路由中的 `panel=astro` 语义不变；只在工具页内部改变呈现。

### 7.4 i18n

- `a0007`：zh_CN 由「日食」改为「食凌现象」；en 由 `Eclipses` 改为 `Eclipses & transits`（与桌面 `astroCalcDialog.ui` 一致）。
- 新增/复用键：
  - 工具页标题：食凌现象；
  - 模式：日食 / 月食 / 行星凌日；
  - Hub 说明与前置条件徽标；
  - 进度文案「正在推算… x/y」。
- 其他语言至少回落到 en，避免出现空标签；更新 `i18n-changelog.md`（如有新增 key）。

## 8. 实施切片

| 切片 | 内容 | 验收 |
|---|---|---|
| **S1 壳与路由** | 新增 Hub、`astroPage`、返回；隐藏两条横 nav；保留所有 id/CLI；打开面板不再 `loadAstroTab` | 10 个工具经 `setAstroTab` 均可打开；`setAstroGroup` 不加载；UI 契约通过 |
| **S2 组件拆分** | 逐个抽出 feature 组件，先日月食与图表；host 收窄为 `AstroFeatureHost` | ArkTS 编译；UI 契约；真机走查 Hub↔工具页 |
| **S3 加载/缓存/取消** | 工具进入才加载；参数变化只重算当前工具；离开停止轮询；Hub 缓存徽标 | 切换工具旧任务取消；进程无 AppFreeze |
| **S4a 日食/月食拆分** | `getEclipses` 增加 `kind`；循环按 kind 跳过另一支；job key 含 kind；非地球结果过滤 | 真机：日食/月食/全部三种结果的并集等于旧全部结果；日食耗时明显低于合并 |
| **S4b 三模式 UI** | 日食 / 月食 / 行星凌日；移除 kind 筛选器；分模式缓存 | 模式切换正确；回切 0 ms；`setAstroTab 7` 落点正确 |
| **S4c 其余分片** | 曲线、年高度、时序、月相、星历、天象、年历按 §5.3 分片 | 每命令单片 ≤1 秒；进度可见；无 3 秒告警 |
| **S5 收尾** | 文档、CHANGELOG、CLI 说明、测试更新、真机验收 | `check-ohos.sh`；真机全页签走查；无 AppFreeze |

说明：S4a 的部分原生/ArkTS 原型已在工作区（见 §9），审核后在其上继续补齐 `kind` 与 UI。

**实施状态（2026-12-13 落地，2026-12-14 真机确认）：** S1 壳与路由已落地——新增 `astroHub.ets` / `AstroCalcHub.ets`、`astroPage` 路由、Hub ↔ 工具页返回、打开面板只进 Hub 且只刷新 `getAstroCalcContext`；旧横条移入 Hub，`astro-group-N` / `astro-tab-N` 与 CLI 继续可用。`getAstroPanelState` 已增加 `page`。真机 `192.168.1.5:36717` 已确认 Hub 三分区/十入口渲染、`openUiPanel astro` 不触发日月食计算、`setAstroGroup` 只切分区不加载、`setAstroTab 7` 进入「食凌现象」工具页且工具标题/返回键可见、系统返回键回 Hub；S2–S5 尚未开始。

**实施进展（2026-12-14 续）：** S4a 已实现 `getEclipses` 的 `kind=solar/lunar/all` 拆分与分片键；S4b 已实现「日食 / 月食 / 行星凌日」三模式与分模式缓存；S3 已补长任务取消（RTS 日历 / 可观测性日历 / 月相 / 日月食 / WUT）与 Hub「已生成」徽标；S2 已先抽出 `AstroEclipseTransit`、`AstroGraph` 两个窄 host feature 组件。真机已确认 `setAstroTab 7` 落点、三模式标签与无类别筛选、Hub「已生成」徽标、图表页渲染，以及固定 JD 下 12 个月 `solar(2) ∪ lunar(3) = all(5)` 且拆分后耗时低于合并。

**实施进展（2026-12-15 续）：** S2 已完成全部 10 个工具页组件化（`features/Astro*` 各持窄 host 接口，`AstroPanel.ets` 约 716 行），真机确认 10 个工具页全部可进入并渲染；新增 `setAstroEclipseMode 0..2` 语义 CLI（命令目录 493 条），真机验证月食/行星凌日/日食切换与模式 1 缓存命中。S3 的取消范围扩展到新的长任务加载器；S4c 已为 `getEphemeris`、`getAltAzCurve`、`getLunarElongationCurve`、`getPlanetTimeSeries`、`getAnnualElevation`、`getPlanetPairDistanceCurve`、`getPhenomena`、`getMoonPhases` 增加可恢复原生分片任务（`pending/progress/totalSamples|totalDays`、`cancel`、每片恢复模拟 JD），ArkTS 改用 `requestLongRunning` 并显示进度；`getAlmanac` 经真机实测（地球 744 ms、土星 728 ms，含 CLI 往返，与 `getTimeInfo` 868 ms 同量级）保持同步单次调用。S5 收尾：S4c 构建在真机完成全部 10 个工具页走查、星历/图表/天象/月相长任务结果与月相进度显示、取消回 Hub 及进程存活检查；相关 astro 单元测试、UI contract 与命令目录通过。`check-ohos.sh` 因本机缺少生成的 `build/qt-platform-patch/manifest.json` 在首步退出，另有既有 `check-ohos-bundle-identity.mjs`（脚本自身命中禁用前缀）与 `check-ohos-network-localization.mjs` 失败，未在本轮改动范围处理。
**实施进展（2026-12-15 续 2）：** 用户要求修复遗留项并迁移日食可观测区域绘图。已新增原生 `getSolarEclipseMap`（复用日历同款 73 采样 / 144×72 贝塞尔网格）与 `setAstroEclipseMap first|<jd>` 语义 CLI（目录 495 条）；`AstroCalcController.toggleEclipseMap()` 经 `requestInteractive` 懒加载缓存，`AstroEclipseTransit` 地球日食结果卡内嵌/全屏复用 `CalendarEclipseMapCard` 与 `CalendarEclipsePetalModal`，地图数据全离线、在线全屏沿用既有隐私门禁；CLI 长任务默认 120 s、QAbility 轮询 1200 次；`check-ohos-bundle-identity` 与 `check-ohos-network-localization` 已修复，日历/位置既有测试失败已修复。主机编译、HAP 构建（821.0 MB）与相关测试通过；真机安装因设备在安装前离线待补测，`check-ohos-platform-patch` 仍受 Qt SDK 版本与补丁基线不一致阻塞。
**实施进展（2026-12-15 续 3）：** 日月食列表与详情已复用天象日历样式：`CalendarEclipseItemCard` 封面 item、日历详情结构（头图/观测说明/正文/成因简析/安全观看提示/食域地图），并新增月食 `getLunarEclipseMap`（5 个接触时刻月下点）与 `setAstroEclipseDetail first|<jd|back>`；`eclipseDetailJd` 与地图状态可经 `getAstroPanelState` 回读。主机构建 821.1 MB 并已在真机 `192.168.1.5:36717` 验证日食列表 8 条、月食列表 7 条、日/月食详情地图与返回列表、非法 payload 拒绝。

**实施进展（2026-12-15 续 4）：** 日月食「查看」按桌面端逻辑优化并缩短时间旅行过场：详情操作行按事件显示「查看最佳点」（地球日食且有合法 `centralLat/centralLng`）、「本地查看」（`localVisible === true`）或「查看」（月食等）；`AstroCalcController.viewEclipse()` 与宿主 `viewEclipseAtLocation()` 对应桌面 `AstroCalcDialog.cpp` 行为——日食默认移动到食甚最佳观测点（`selectCurrentSolarEclipseDate`/`selectCurrentSolarEclipseContact`），本地日食（`selectCurrentSolarEclipseLocal`）、月食（`selectCurrentLunarEclipseDate`/`selectCurrentLunarEclipseContact`）及非地球视角保持当前观测点。`TimeTransitionController.animate()` 新增 `preRollDays`：先直接落到目标前一日，再做约 1.1 s 的 1 天星轨平滑推进；到达后选中并居中太阳/月亮（FOV 日食 4.5、月食 2.6）。新增语义 CLI `viewAstroEclipse first|<jd>[|local]`（命令目录 498 条）。真机 `192.168.1.5:36717` 验证：最佳点查看把观测点移至 2027-02-06 食甚点 `(-31.3076, -48.4756)`，0.5 s 已到食前一天、约 1.7 s 到达食甚并选中太阳/FOV 4.5；月食查看保持原观测点、选中月亮/FOV 2.6；本地查看保持观测点；详情按钮与非法 payload 校验通过。

## 9. 工作区原型与真机验证（2026-12-13）

### 9.1 原型改动（未提交）

| 文件 | 改动 |
|---|---|
| `src/StelMainView.cpp` | 新增 `OhosEclipseJob`；地球分支按朔望月分片；每片恢复 JD/topocentric；返回 `pending` / `progress` / `totalLunations`；job key 含 months/startJD/地点；每片显式使用地心坐标 |
| `capability/AstroCalcController.ets` | `loadEclipses` 改用 `requestLongRunning`，接收 progress，`isCancelled` 防旧轮询；进度/完成/失败时发布面板状态 |
| `state/AstroStore.ets` | 新增 `eclipseProgress` / `eclipseTotal` |
| `common/types/StellariumTypes.ets` | 新增 `totalLunations?` |
| `panels/astro/AstroPanel.ets` | loading 行显示 `x/y` |
| `pages/MainWindowNativeNode.ets` | `getAstroPanelState` 增加 `eclipseLoading/eclipseProgress/eclipseTotal/eclipseDataCount` |
| `scripts/test-ohos-astrocalc-eclipse-job.mjs` | 分片、地心坐标、进度发布与 `requestLongRunning` 契约测试 |

原型**尚未包含 `kind` 拆分**：每片仍同时算日食和月食。审核本方案后按 S4a 补齐，再进入 S1–S5。

### 9.2 真机验证结果

- 设备：Mate 80 Pro，`192.168.3.95:36717`，`com.joinother.skyinstrument`。
- 构建：引擎 + ArkTS + 签名 HAP（820.7 MB），安装并启动成功。
- 旧基线：分片前在相同地点用 `getEclipses {"months":12}` 保存的 5 个事件（`build/ecl12.json`）。

| 用例 | 结果 |
|---|---|
| 12 个月 vs 旧基线 | **5/5 事件一致**（日期/类型/kind 相同）；max `|ΔJD|` = 1.7×10⁻⁷ 天，max `|Δ食分|` = 1.6×10⁻⁶ |
| 2030-06-01 本地可见日食 | `localVisible=true`，localMag 0.21929，太阳高度 37.28°，与基线一致 |
| 36 个月直接 CLI | 15 个事件，9.94 秒 |
| 60 个月直接 CLI | 25 个事件（含 2030-06-01、2031-05-21 两个本地可见），16.9 秒 |
| 36 个月 UI 路径 | `progress` 从 1 连续推进到 41/41，`loading=false`，`eclipseDataCount=15`，全程约 20 秒 |
| AppFreeze | 修复后测试期间**无新增 appfreeze faultlog、无 `BUSSINESS_THREAD_BLOCK`**；进程 PID 存活 |

### 9.3 验证中发现并修复的问题

1. **topocentric 状态泄漏导致浅半影食丢失。** 旧连续实现中 `localSolarEclipse()` 把 topocentric 置为 false 且不恢复，后续满月相位搜索一直按地心坐标；分片后每片恢复用户状态（默认 true），2027-07-19 的极浅半影食（食分 0.0255）被算到 0 以下而丢失。修复：每片开始显式 `setUseTopocentricCoordinates(false); update(0)`，片尾恢复，与桌面 `generateSolarEclipses` / `generateLunarEclipses` 的地心口径一致。修复后 12 个月结果与基线完全一致。
2. **进度不发布到 AppStorage。** `onProgress` 更新了 store，但 `getAstroPanelState` 读的是最近一次发布的快照，导致进度一直显示 0。修复：加载开始、progress、完成、失败时调用 `publishAstroPanelState()`；并给状态增加进度字段，便于 CLI 验证。
3. **结果列表被裁在紧凑面板下方（用户可见问题）。** 两个原因叠加：
   - AstroPanel 自建的内层 `Scroll` 被设为 `.scrollable(ScrollDirection.None)`，内容超出面板高度时既不滚动、也不计入外层滚动高度；`setAstroScroll` 指向这个不可滚动的内层 Scroller。
   - `ForEach(this.host.filteredEclipses())` 通过宿主闭包读取数据，绕过了 `@ObjectLink` 的依赖追踪；`eclipseData` 到达后列表元素不会被标记为脏，结果区保持空。
   
   修复：移除 AstroPanel 内层 Scroll，内容直接参与宿主外层面板滚动；`setAstroScroll` 与 `scrollY` 改读外层 `compactPanelScroller`/`widePanelScroller`；`ForEach` 和空结果判断改为直接调用 `this.store.filteredEclipses()`。真机确认滑动后可见 2027–2029 的食凌结果卡片（日期、沙罗周期、食分、本地高度）。

4. **冷启动竞态（未在原型修复）：** 应用刚启动、`AstroCalcController` 尚未注入桥端口时进入日食页，`loadEclipses()` 会因 `port === null` 静默返回，需要切页或点「计算日月食」才会真正加载。正常用户路径（应用已预热后进入）不受影响，建议在 Hub 重构时加端口就绪后的重试。

### 9.4 结论

- 分片方案在真机上消除了 `BUSSINESS_THREAD_BLOCK_6S`：36/60 个月任务均完成，进程存活，结果与旧基线一致。
- 结果列的可见性问题已修复并真机确认；冷启动端口竞态作为后续项登记。
- 原型仍待：`kind` 日食/月食拆分（S4a）、Hub 重构（S1–S5）、冷启动重试、CHANGELOG。
- 所有改动仍**未提交**，等待方案审阅与合并决定。

## 10. 风险与回退

| 风险 | 应对 |
|---|---|
| 分片状态与模拟时间/观测点变化不一致 | job key 含 startJD、地点、months、kind；任一变化重启任务 |
| 分片改变旧实现的状态泄漏语义（如 topocentric） | 每片显式设置地心坐标并在片尾恢复；用旧基线做事件集合与 JD/食分对比 |
| UI 滚动/内容裁切 | 已修复：移除内层 Scroll，结果列表直接参与外层滚动；ForEach 直读 `@ObjectLink` store，避免闭包绕过依赖追踪 |
| 冷启动端口竞态 | 应用刚启动时 `loadEclipses` 可能因 `port === null` 静默返回；Hub 重构时增加端口就绪重试 |
| 用户切模式后旧轮询继续 | `isCancelled` + 原生 key 取代；显式 cancel 兜底 |
| 拆分后与旧结果不一致 | S4a 做并集对比：`solar ∪ lunar == all`，事件 JD/类型/食分一致 |
| UI 契约被破坏 | 保留所有 id；每次跑 `check-ohos-ui-contract.mjs` |
| CLI/自动化失效 | `setAstroTab` 语义不变；`setAstroGroup` 改为 Hub 分区并更新测试 |
| 分片仍接近 3 秒 | 采样实测；必要时进一步细分（如日食按相位/接触点迭代分片） |
| 增量重构引入回归 | 每个切片单独构建/真机验证，保留回退到旧 `astroTab` 导航的开关（开发期） |

## 11. 待确认决策

1. **Hub 放在 `astro` 面板内部**（推荐）还是新增 10 个独立面板名？
2. **食凌现象三模式放在工具页内**（推荐，接近 PC 版）还是拆成三个 Hub 条目？
3. **是否保留「全部」合并模式？** 推荐不保留；`kind=all` 只作为 CLI 兼容默认值。
4. i18n 是否按「食凌现象 / Eclipses & transits」统一修改 `a0007`？
5. 是否先合并 §9 的工作区原型（仅分片、无 kind），再按 S1–S5 推进？推荐先评审原型，避免长期保留未提交的大改动。

### 11.1 「`astro` 内部 Hub」与「10 个独立面板」的差异

「10 个独立面板」有两种落地方式：

- **A. 顶层独立**：10 个工具面板直接挂在 `dataHub` 下；
- **B. 宿主级目录**：新增一个 `astroHub` 面板 + 10 个工具面板，共 11 个新面板名。

两者与本方案推荐的「`astro` 内部 Hub」主要差异如下：

| 维度 | `astro` 内部 Hub（推荐） | 10 个独立面板（A/B） |
|---|---|---|
| 面板身份 | 仍只有 `activePanel='astro'`；工具页是内部路由 `astroPage` | 新增 10 个面板名；B 方案再加 1 个 `astroHub` |
| 入口 | 更多功能 → 天象与数据 → 天文计算 → Hub | A：需另做菜单分组或 10 个入口；B：天文计算 → `astroHub` → 工具 |
| 标题栏 | host 标题固定「天文计算」，工具页内部显示工具名/面包屑 | host 标题天然是工具名；B 方案可自然形成两级标题 |
| 返回键/系统返回 | 需在 `handlePanelBackTap` 加一条：`astro` 工具页 → Hub；再返回 → `dataHub` | A：返回直接到 `dataHub`（跳过天文计算目录）；B：通过 `panelRouteParent` 挂到 `astroHub`，宿主返回栈天然工作 |
| 深链/卡片/通知 | `panel=astro` + `astroTab` 不变 | 需把 `panel=astro` 映射到 10 个新面板；或保留 `astro` 作为兼容 facade |
| CLI | `setAstroGroup` 改为定位 Hub 分区；`setAstroTab` 直接进工具页 | 需把 10/11 个面板名加入 `isCliPanelName`；旧脚本、文档、测试迁移，或保留 `astro` facade |
| Host 改动面 | 保留 1 个内容分支 + 返回拦截 + 可选动态副标题 | 10/11 个内容分支、`isCliPanelName`、`isPanelContentHandled`、`panelTitleFor`、`panelRouteParent`、`test-ohos-panel-builders.mjs` 预期列表，以及多处 `activePanel==='astro'` 检查 |
| 滚动 | 同一个 `astroPanelScroller`；需按 `astroPage` 保存/恢复偏移 | 宿主按面板自动保存/恢复滚动 |
| 生命周期 | `AstroPanel` 常驻，Hub/工具页切换只换内容；上下文栏、动画、局部 UI 状态保留 | 每次切工具都是宿主级面板切换：卸载/重建 `AstroPanel`、停/启 astro 上下文定时器、播放面板转场 |
| 计算量 | 无差异；两者都应在进入工具时才加载 | 无差异；同样懒加载 |
| 组件拆分 | 仍建议 Hub + 10 个 feature 组件 | 10 个面板组件 + 1 个 Hub（同样需要拆分） |
| 测试面 | 更新 astro motion 测试 + 新增 Hub 导航测试 | 额外更新面板 builder/路由/CLI/深链测试 |
| 主要风险 | 返回拦截、滚动恢复要补齐 | 漏配 allowlist 会触发 `ConfigFallbackPanel` 兜底页；路由/深链回归面大 |
| 适合阶段 | 当前阶段：低风险、保留自动化、快速落地 | 长期：每个工具成为一等面板，支持独立入口/独立记忆 |

结论：两种方式的**计算拆分与懒加载能力相同**，差异集中在宿主路由、返回栈、标题和状态生命周期。当前代码库面板系统要求每个面板名同时登记 `isCliPanelName`、`isPanelContentHandled`、`panelContent*` 分组、`panelTitleFor`、`panelRouteParent` 和面板 builder 测试；10/11 个新面板会显著放大改动面和回归风险，因此推荐先做 `astro` 内部 Hub，保留以后把某个工具升级为一等面板的空间。

## 12. 证据与参考

- 闪退 faultlog：
  - `appfreeze-com.joinother.skyinstrument-20020346-20261213174459`
  - `appfreeze-com.joinother.skyinstrument-20020346-20261213171756`
  - `appfreeze-com.joinother.skyinstrument-20020346-20261213171710`
  - 关键字段：`Reason:BUSSINESS_THREAD_BLOCK_6S`、`Tid:14629, Name:QtMainThread`、`calcBesselParameters` / `getJDofMinimumDistance` / `renderOhosFrameNow`。
- 设备实测命令：`scripts/stellarium-cli.mjs --command getEclipses --payload-json '{"months":12}' ...`。
- 原型真机验证（2026-12-13）：
  - 基线对比产物：`build/ecl12.json`（旧）vs `build/verify2-ecl12.json`（新），5/5 事件一致。
  - 本地可见对比：`build/ecl-heavy-2030.json` vs `build/verify2-ecl-2030.json`。
  - 36/60 个月结果：`build/verify2-ecl36-first.json`（15 事件）、`build/verify2-ecl60-first.json`（25 事件）。
  - UI 进度采样：`build/verify3-progress.txt`（1→41/41，完成后 `eclipseDataCount=15`）。
  - 结果可见性：`build/res4.jpeg`，`ohos-ui-dump` 匹配到“沙罗周期 136/148/115…”与“2027-08-02 18:06”等结果行；`eclipseFilteredCount=15`、`eclipseFirstDate=2027-02-06T23:59:37`。
  - 修复后未新增 `appfreeze-*` faultlog，hilog 无 `BUSSINESS_THREAD_BLOCK`。
  - 契约测试：`scripts/test-ohos-astrocalc-eclipse-job.mjs`。
- 桌面参考：`src/gui/AstroCalcDialog.cpp`（`generateSolarEclipses` 3515、`generateLunarEclipses` 2859、`generateSolarEclipsesLocal` 3763）、`src/gui/astroCalcDialog.ui`（`tabWidgetEclipses` / `Eclipses and transits`）、`po/stellarium/zh_CN.po`（`Eclipses` → `食凌现象`）。
- 原生计算链：`src/core/SolarEclipseComputer.cpp`（`calcBesselParameters` 624、`getJDofMinimumDistance` 1882）、`src/core/StelCore.cpp`（`update` 552、`updateTime` 2323）、`src/core/modules/SolarSystem.cpp`（`computePositions` 1586）。
- 现有分片范式：`OhosRtsCalendarJob`、`OhosObservabilityCalendarJob`、`OhosWutJob`、`OhosEclipseJob`。
- 模块边界与 UI 契约：`AGENTS.md`、`docs/harmonyos/research/ARKTS-PAGES-REFACTOR-PLAN.md` §17、`scripts/check-ohos-ui-contract.mjs`。
