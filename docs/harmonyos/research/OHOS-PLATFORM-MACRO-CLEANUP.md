# HarmonyOS C++ 平台宏清理记录（待审阅）

- 日期：2026-12-19
- 状态：**暂缓执行其余文件，待审阅**。本次主线仅处理卫星轨迹相关的 `plugins/Satellites/src/Satellites.cpp`，其余 `Q_OS_OHOS` 保持原样，后续单独提交/验证。
- 目标：统一使用编译器预定义宏 `__OHOS__`，清理未被工具链或 Qt 定义的 `Q_OS_OHOS`。

## 1. 根因与历史

- OHOS clang 预定义的是 `__OHOS__`（已通过 `clang++ --target=aarch64-linux-ohos -dM -E` 核对）。
- Qt 6.12 的 `qsystemdetection.h` 在 `__OHOS__` 下定义的是 `Q_OS_HARMONY`，**没有** `Q_OS_OHOS`。
- 仓库的 CMake、构建脚本和 `build.ninja` 均未定义 `Q_OS_OHOS`；最初的 HarmonyOS C++ 接入提交 `4fe02d1cf8`（2026-07-19）使用的是 `#if defined(__OHOS__)`。
- `Q_OS_OHOS` 首次出现在 `c32fc3b892`（2026-09-06，`perf(harmonyos): offload detail model rendering...`），之后被 `b19faa9557`、`c1f5af7e2f`、`3127351206`、`1844ed8bba`、`1a6241b224` 等提交沿用。
- 从 `1a6241b224`（2026-11-23）开始部分代码使用 `defined(Q_OS_OHOS) || defined(__OHOS__)` 兼容写法，但 `Satellites.cpp` 之外仍未统一。

结论：`Q_OS_OHOS` 是历史误引入的多余宏；后续统一为 `__OHOS__`，不采用 `Q_OS_HARMONY`（依赖 Qt 头文件且当前仓库未使用），也不在 CMake 中补 `-DQ_OS_OHOS`。

## 2. 主线已处理

- `plugins/Satellites/src/Satellites.cpp`：全部 OHOS 条件统一为 `#if defined(__OHOS__)` / `#if !defined(__OHOS__)` / `#elif defined(__OHOS__)`。
- 该文件中的 OHOS 分支此前从未生效，开启后：
  - 选中卫星的 `orbitPreview` 和 `orbitExpandProgress` 才会更新，任意选中卫星可显示过去实线 + 未来虚线轨迹；
  - OHOS 默认配置、marker layer / station complex 默认值、帧预算更新路径也一并生效。
- 轨迹渲染已在本次主线同步简化为统一轨道线样式（只保留过去实线、未来虚线，无箭头/刻度/菱形装饰），见 `plugins/Satellites/src/Satellite.cpp` 的 `drawOrbit()`。

## 3. 待清理清单（暂不动）

以下文件仍含 `Q_OS_OHOS`，留待审阅后统一替换：

| 文件 | 行号 | 当前写法 | 替换为 |
|---|---|---|---|
| `src/core/modules/HipsMgr.cpp` | 387 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
| `src/core/StelLocationMgr.cpp` | 957 | `#if defined(STELLARIUM_OHOS_OFFLINE) \|\| defined(Q_OS_OHOS)` | `#if defined(STELLARIUM_OHOS_OFFLINE) \|\| defined(__OHOS__)` |
| `plugins/Exoplanets/src/Exoplanets.cpp` | 222 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 747、794 | `#if defined(STELLARIUM_OHOS_OFFLINE) \|\| defined(Q_OS_OHOS)` | 追加 `defined(__OHOS__)` 替换 |
| `plugins/MeteorShowers/src/MeteorShowersMgr.cpp` | 109 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 332、641 | 同上组合条件 | 同上 |
| `plugins/Novae/src/Novae.cpp` | 182 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 578、606 | 同上组合条件 | 同上 |
| `plugins/Pulsars/src/Pulsars.cpp` | 220 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 638、682 | 同上组合条件 | 同上 |
| `plugins/Quasars/src/Quasars.cpp` | 221 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 599、637 | 同上组合条件 | 同上 |
| `plugins/Supernovae/src/Supernovae.cpp` | 188 | `#ifndef Q_OS_OHOS` | `#if !defined(__OHOS__)` |
|  | 571、599 | 同上组合条件 | 同上 |

## 4. 统一宏后的预期行为变化（需审阅）

当前构建缓存为联网模式（`STELLARIUM_OHOS_OFFLINE=OFF`）。由于上述 `Q_OS_OHOS` 分支此前全部未生效，替换为 `__OHOS__` 后会首次激活以下逻辑：

- **HiPS（`HipsMgr.cpp`）**：启动时不再自动执行 `loadSources()`，需要用户操作或已审核入口触发；与离线优先/未同意不联网原则一致。
- **深空星表插件（Exoplanets / MeteorShowers / Novae / Pulsars / Quasars / Supernovae）**：OHOS 上不再创建后台自动更新定时器，自动更新检查直接返回；已保存配置中的 `updatesEnabled` 不再恢复为 `true`，首次初始化默认关闭。手动导入/本地目录仍应可用，需核对面板行为。
- **定位（`StelLocationMgr.cpp`）**：`locationFromIP()` 在 OHOS 直接返回，不发起 IP 定位。
- **卫星（`Satellites.cpp`，主线已启用）**：OHOS 预算化更新路径、默认配置迁移、选中轨道预览生效；需关注真机帧率与启动设置迁移。

## 5. 测试与文档同步项（后续执行）

- `scripts/test-ohos-hips-online-catalog.mjs`：断言从 `#ifndef Q_OS_OHOS` 更新为 `#if !defined(__OHOS__)`。
- `scripts/test-ohos-satellite-orbit-and-streaks.mjs`：已更新为 `__OHOS__` 守卫（主线已做）。
- 增加回归断言：`src/`、`plugins/` 中不得再出现 `Q_OS_OHOS`。
- `docs/harmonyos/NETWORK-INVENTORY.md`：更新旧门控修复说明，并登记上述行为变化（每个插件触发方式、默认状态、隐私边界与本地回退）。
- `docs/harmonyos/SATELLITE-INGESTION-2026-11-12.md`：已合并入 `docs/harmonyos/specs/SATELLITE.md` 并删除旧稿；历史 `Q_OS_OHOS` 分支未生效说明保留在历史记录/CHANGELOG，不重写历史验收。
- 历史 CHANGELOG 不改写，新条目说明本次清理与生效影响。

## 6. 后续验证建议

1. 定向 Node 测试：`test-ohos-hips-online-catalog.mjs`、`test-ohos-network-mode.mjs`、`test-ohos-satellite-orbit-and-streaks.mjs` 及深空插件/日历相关测试。
2. 仓库检查：`check-ohos-network-localization.mjs`、`check-ohos-ui-contract.mjs`、`check-ohos-command-catalog.mjs`、`check-ohos-i18n.mjs`，并确认 `Q_OS_OHOS` 零残留。
3. 完整原生构建（`scripts/build-ohos-hap-windows.ps1 -SkipResources`）及联网/离线两种模式配置检查。
4. 真机检查：启动无额外网络请求；HiPS 面板需用户触发；深空插件本地目录正常；卫星选中轨迹和帧率正常。
