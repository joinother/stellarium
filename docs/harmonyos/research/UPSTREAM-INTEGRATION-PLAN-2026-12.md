# 上游 Stellarium 26.4 合并到 OHOS 分支的计划

更新时间：2026-12-30

> 执行说明：合并开始时 `ohos-dev` 的最新签出点为 `6a20b7b5c3`（新增 `16c501f380` 等提交），预演冲突集合不变（仍为 93 个文件）。本轮集成分支 `merge/upstream-26.4` 自 `6a20b7b5c3` 签出。

- 合并目标分支：`ohos-dev`（`6a20b7b5c3`）
- 上游合并对象：`v26.4`（`3035e7d558`，2026-12-28）；备选 `stellarium_upstream/master`（`12886e2405`，v26.4 + 23 个提交）
- 合并基线（merge-base）：`3f23cf3a1a`（Releasing version 26.3，2026-09-28）
- 集成分支：`merge/upstream-26.4`（沿用 `merge/upstream-26.3` 的命名）
- 上一轮合并：`556bfa45ca`（2026-10-28，Merge upstream Stellarium 26.3 into OHOS branch）

> 说明：2026-10-01 的审计结论“与上游没有共同祖先、禁止整树 merge”已被 26.3 合并（`556bfa45ca`）取代。当前 `ohos-dev` 与上游共享 v26.3 基线，可以对 v26.4 做正常的三方合并；但裁剪原则不变：**上游负责核心、插件逻辑、数据和翻译；本仓库负责 HarmonyOS 适配层、CLI、ArkUI、隐私/联网边界和移动端资源装载**。冲突处理见 §5。

## 1. 基线核对


| 项目                              | 值                                                               |
| ----------------------------------- | ------------------------------------------------------------------ |
| `ohos-dev`                        | `6a20b7b5c3`（相对基线 1161 个提交）                             |
| 上游 `v26.4`                      | `3035e7d558`（相对基线 1621 个提交）                             |
| 上游 `stellarium_upstream/master` | `12886e2405`（v26.4 之后 +23 个提交）                            |
| 预演工具                          | `git merge-tree --write-tree ohos-dev v26.4`（只读，不改工作区） |

**合并对象取舍**：预演显示合并 `v26.4` 与合并 `stellarium_upstream/master` 的非 po 冲突集合完全一致（29 个文件）。master 多出的 23 个提交中仅 6 个非翻译提交：Android 存储权限/提示（`src/main.cpp`）、纹理内存估算修正（`StelTexture.cpp`）、`StarMgr::getMaxSearchLevel()` → `getMaxVisibleGridLevel()` 重命名、Zenodo 链接。重命名会影响 OHOS 侧调用点（`src/core/modules/StarMgr.cpp:1433/2179`、`StarMgr.hpp:590`）及 `scripts/test-ohos-realistic-star-visibility.mjs`（正文字解析旧函数名）。**本轮先合并 `v26.4` tag**，23 个后续提交留待下一次小同步。

## 2. 上游 26.4 变更范围


| 类别                    | 文件数 | 变更量                   | 说明                                                            |
| ------------------------- | -------- | -------------------------- | ----------------------------------------------------------------- |
| po 翻译                 | 519    | +2,288,427 / −1,689,246 | 全语言翻译与新增 msgid；删除 `arn/ay/mi/qu/rap/shi` 6 个语种 po |
| `plugins/RemoteControl` | 208    | +112,467 / −7,705       | 主要是 `webroot/` 前端资源，C++ 改动小                          |
| 其余代码/数据           | 555    | +36,377 / −11,509       | 核心、插件、数据                                                |

功能性主题（用户可感知）：

- **搜索与天体识别**：统一 designation 搜索、确定性排序（#5308）；修复恒星编号（Bayer/希腊字母/Flamsteed/WDS）搜索；慢搜索修复（#5311）；SIMBAD 失败快速结束（#5242）；Gaia 使用最深已加载星表（#5303）；修复空天区描述启动死循环、关闭 DSO 目录版本提示后的启动崩溃（#5305）。
- **渲染与画质**：高画质模式线性色彩（sRGB）渲染与 sRGB 纹理（`192712808e`、`5087ba86e1`）；纹理优先在视口内、跳过屏外天空瓦片、按 bind 次数排序（#5206）；跳过过暗 DSO（#4437）；宽线斜接/切角修复轨道线尖刺（#5269）；土星环投影接缝（#5267）、木星相位星等公式（#5156）、冥王星小卫星尺寸与发现日期（#5312）；黄昏银河/黄道光再平衡；HiPS Surveys 即时显示与刷新。
- **天区文化 2.0**：星群（asterism）新增描述/narration（#5205）、星群名称修正；星座描述前置；SCM 移除 Sky Culture Converter（#5170）、覆盖前备份、补齐黄道/缩写 po 条目。
- **卫星插件**：Celestrak 防封禁（2 小时最小间隔、HTTP 错误告警、禁用 HTTP/2、UA、`FORMAT=TLE`→`CSV`，`2d0357e4ad` 等）；下载源异常/空结果时不自动删除卫星（`0240df3b17`）并拆分 missing/removed（`21325c29fa`）；CSV epoch 跨年修正（`d0148657c9`）；不再逐星复制 observer 位置（`55bc92344c`）；隐藏导入对话框不重复请求（`12978ffbd8`）。
- **太阳系编辑器/小行星**：发现信息改为首次使用时紧凑加载（#5279）；彗星发现数据解析修复（#5147）；彗星发现情况、行星地貌、默认地点、DSO 名称、系外行星（12-26）、流星雨（12-15）、脉冲星（10-25）数据更新；hip_gaia3 HR 交叉编号修正。
- **天文计算**：行星卫星凌/掩缺失修复（#5266）；合相搜索步长恒定；az/alt 星历统一步长；月高度表跨午夜；流星雨新增 Solar Longitude J2000（#5078）；移除 C++ `getBortleScaleIndex()` 改为脚本暴露 LP 亮度；HMS/DMS 舍入修复。
- **其它**：截图 EXIF 元数据（#5146，依赖 EXIV2）；RemoteControl 综合增强（#4956）与路径越界/multipart/XSS 安全修复；TelescopeControl 新增 ASCOM Alpaca（#5208）与 NexStar TCP/IP；定位 Qt 6.6 权限流重构与回退；CJK 信息面板换行、Devanagari 重力标签、Oculars 拖动卡死、字体/进度条随字号、图标统一；OctahedronPolygon use-after-free 修复（#5287）。

### 2.1 与 OHOS 定制的关系


| 上游变化                                                            | OHOS 现状                                              | 处理原则                                                                                  |
| --------------------------------------------------------------------- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| sRGB / 线性色彩渲染                                                 | 自定义折纸启动着色器、月食物理着色器、暗尘两遍混合     | 保留 OHOS 着色器语义，叠加 `makeSRGBUtilsShader()`/`colorToShader()`；实机核验颜色        |
| 纹理加载调度重写                                                    | `StelTexture::bind(slot, prioritizeUpload)` 定制       | 保留 `prioritizeUpload` 语义并映射进新上传调度；同步 `StelTextureParams` → `Params` 改名 |
| Satellites 修复                                                     | 4000+ 行移动端定制（SATCAT、分类、OEM 星历、凌日日历） | 保留 ours 结构，手工移植上游修复                                                          |
| 定位权限流                                                          | `STELLARIUM_OHOS_OFFLINE                               |                                                                                           |
| 天区文化审校/翻译                                                   | 28 个 `description.md` 重写、中文译文与 QM 链路        | 以 OHOS 审校结果为准，上游新翻译另走审校流程                                              |
| 星群旁白、搜索、DSO 裁剪、宽线斜接                                  | 核心层直接复用                                         | 直接采用                                                                                  |
| EXIF 截图、RemoteControl Web UI、ASCOM Alpaca/NexStar、Android 专项 | OHOS 有独立 ArkUI/命令桥/适配器                        | 不直接带入；需要时另立需求                                                                |

## 3. 预演冲突面

`git merge-tree --write-tree ohos-dev v26.4` 结果：**93 个冲突文件 = 64 个 po（58 content + 6 modify/delete）+ 29 个非 po（全部 content）**。双方都改过但自动合并成功的文件 158 个。

### 3.1 非 po 冲突与处理建议


| 文件                                                    | 冲突规模        | 处理策略                                                                                                                                                             |
| --------------------------------------------------------- | ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `src/StelMainView.cpp`                                  | 3 hunks / 32 行 | 组合：保留 OHOS include 与 `#if defined(Q_OS_WIN) || defined(__OHOS__)` 触摸注册；接纳上游 `QFile` include 与主循环改动                                              |
| `src/StelMainView.hpp`                                  | 1 / 39          | 组合：OHOS `captureOhosSkyHero` 与上游 `HAVE_EXIV2` 块并存                                                                                                           |
| `src/core/StelPainter.cpp`                              | 3 / 61          | 组合：上游 `makeSRGBUtilsShader()`、`colorToShader()`、斜接宽线；保留 OHOS `highp vec2 texc`、`circularClip` uniform、`vertexOffset` 索引                            |
| `src/core/StelTexture.cpp`                              | 1 / 13          | 组合（重点）：上游 `uploadScheduler` + sRGB 内部格式；`prioritizeUpload` 跳过 `isUploadTurn`/预算延迟                                                                |
| `src/core/StelHips.cpp`                                 | 2 / 41          | 组合：上游 `Params()` 链式 API、linearColor、`tiles.insert` 修复；保留 OHOS `allskyOrder` 与小瓦片缓存                                                               |
| `src/core/StelSkyImageTile.cpp`                         | 3 / 74          | 组合：上游 `toDraw`/`tilesInView` 视口裁剪；保留 OHOS 两遍混合（暗尘先画）与性能探针                                                                                 |
| `src/core/StelLocationMgr.cpp`                          | 4 / 144         | 组合：保留 OHOS 离线 guard/GPS 包裹；采用上游 `doGetLocationFromIP()/locationFromIpOldMethod()`                                                                      |
| `src/core/modules/AtmosphereLightweight.cpp`            | 1 / 8           | 组合：`makeSRGBUtilsShader()` + OHOS `AtmosphereVivid/Planetary/Mist` 着色器源                                                                                       |
| `src/core/modules/AtmospherePreetham.cpp`               | 1 / 9           | 组合同上，保留 vivid/planetary 输出包装                                                                                                                              |
| `src/core/modules/ConstellationMgr.cpp`                 | 1 / 7           | 组合：`Params().enableMipmapGen()` + OHOS `lazyLoading=false`                                                                                                        |
| `src/core/modules/ConstellationMgr.hpp`                 | 2 / 32          | 组合：保留 OHOS 导览 overlay 与 `emphasizedModelId`；合并上游 `selected` 注释，避免重复成员                                                                          |
| `src/core/modules/HipsMgr.cpp`                          | 1 / 8           | 组合：保留 `china-vo`/`esa` 源，采用上游 `alasky.cds.unistra.fr`；同步联网台账                                                                                       |
| `src/core/modules/Landscape.cpp`                        | 10 / 193        | 组合：OHOS 折纸启动/透明度 `visibility` + 上游 `highp` 与 `colorToShader(...)`                                                                                       |
| `src/core/modules/MilkyWay.cpp`                         | 1 / 6           | 组合：两个 include 都保留                                                                                                                                            |
| `src/core/modules/Nebula.cpp`                           | 2 / 48          | 组合：保留 OHOS Chaikin 平滑；采用上游 `getOutlineVisibilityLevelByMagnitude()`                                                                                      |
| `src/core/modules/NebulaMgr.cpp`                        | 2 / 298         | 组合（重点）：保留 OHOS drawIndex/性能计时/`markBuiltInTexturedDSOs`；采用上游 `maxDrawLevel` 与新 `processIntersectingPointInRegions(..., maxDrawLevel, func)` 签名 |
| `src/core/modules/Asterism.hpp`                         | 1 / 18          | 组合：上游公开 `isStarIn/getBrightestStarInAsterism/setNarration/getNarration`、`narration` 成员；保留 OHOS 访问器，修正 `private:` 位置                             |
| `src/main.cpp`                                          | 2 / 15          | 组合：OHOS `startOhosRenderPump()` 紧接 `mainWin.show()`                                                                                                             |
| `src/scripting/StelMainScriptAPI.cpp`                   | 3 / 37          | 组合：上游 `mustShowContinueMessage`；保留 OHOS `__OHOS__` 分支                                                                                                      |
| `plugins/Calendars/src/Calendars.cpp`                   | 1 / 11          | 组合：上游新式 connect + OHOS `conversionInputsValid` lambda                                                                                                         |
| `plugins/RemoteControl/src/gui/RemoteControlDialog.cpp` | 1 / 26          | 组合：上游新式 connect + OHOS `hostChanged`（新式写法）                                                                                                              |
| `plugins/SolarSystemEditor/src/SolarSystemEditor.cpp`   | 1 / 16          | 组合：上游紧凑解析 + OHOS `processEvents(ExcludeUserInputEvents)` 让出                                                                                               |
| `plugins/Satellites/src/Satellites.cpp`                 | 32 / 671        | 保留 ours，手工移植上游修复（见 §3.3）                                                                                                                              |
| `data/shaders/planet.frag`                              | 1 / 60          | 保留 ours 月食物理着色器；上游仅注释/sRGB 采样说明，实机核对颜色                                                                                                     |
| `cmake/default_cfg.ini.cmake`                           | 1 / 10          | 组合：保留 `flag_search_online = false`，采用 `https://simbad.cds.unistra.fr/`                                                                                       |
| `.github/workflows/ci.yml`                              | 7 / 266         | 取 `theirs`（上游 CI 更新；OHOS 原改动仅降 checkout 版本、删 Haiku/BSD 任务），需要时再精简                                                                          |
| `plugins/Exoplanets/resources/exoplanets.json`          | 整文件          | 取 ours（见 §3.2）                                                                                                                                                  |
| `plugins/Pulsars/resources/pulsars.json`                | 整文件          | 取 ours（见 §3.2）                                                                                                                                                  |
| `plugins/MeteorShowers/resources/MeteorShowers.json`    | 整文件          | 取 ours（见 §3.2）                                                                                                                                                  |

### 3.2 数据目录 JSON

`ohos-dev` 在 `ebc1452640`（2026-11-03）整表刷新过目录（2 空格缩进），并写入 `data/ohos/catalog-manifest.json`（sha256 / fetchedAt），由 `scripts/update-ohos-astronomy-data.mjs` 维护。


| 文件                 | ohos-dev（2026-11-03）         | 上游 v26.4                            | 本轮处理                                                       |
| ---------------------- | -------------------------------- | --------------------------------------- | ---------------------------------------------------------------- |
| `exoplanets.json`    | 5682 颗恒星                    | 5867 颗（2026-12-26 更新，多 191 颗） | 取 ours；上游 12 月目录另开数据批次，用脚本导入并刷新 manifest |
| `pulsars.json`       | 3660 条，2026-11-03            | 3660 条，2026-10-25（更旧）           | 取 ours                                                        |
| `MeteorShowers.json` | 44 场，已含 STA 2025/2026 峰值 | 仅新增 STA 2025/2026 两行（共 8 行）  | 取 ours（内容已覆盖上游）                                      |

### 3.3 Satellites.cpp：保留 OHOS，移植上游修复

`ohos-dev` 在该文件有移动端定制（SATCAT 元数据、分类图标、CCSDS OEM 星历、凌日日历、TLE 导入、离线源等）。逐条对照上游提交移植：

- `7beb93da4e`：`disableHttp2ForCelestrak(QNetworkRequest&)`，Celestrak 禁用 HTTP/2
- `2d0357e4ad`：更新间隔下限 2 小时、Celestrak HTTP 错误码告警（上游用 `QMessageBox::warning`，OHOS 改用既有命令桥/ArkUI 提示）、`&FORMAT=TLE`→`CSV` 迁移
- `0240df3b17` + `21325c29fa`：下载失败/空结果时跳过自动删除；拆分 missing/removed；`tleUpdateComplete` 改为 5 参信号（同步 OHOS 侧 receiver）
- `d0148657c9`：CSV epoch 跨年修正
- `55bc92344c`：observer 位置不再逐星复制
- `9b462de059`：User-Agent 字符串
- `d40a581ca0` / `98b8932bd6`：卫星测光数据（随资源更新）

### 3.4 po 翻译（64 文件）

- **6 个 modify/delete**（`arn/ay/mi/qu/rap/shi.po`，上游删除、ours 修改）：接受删除 `git rm`。
- **58 个 content 冲突**：`ohos-dev` 对 28 个 `skycultures/*/description.md` 做过内容审校改写（msgid 全语言同步，zh_CN 有重写译文，个别语种补译）；上游更新全语言翻译。按既定原则（上游翻译不覆盖本地审校的中文地名、民族名称和文化呈现说明）：**描述域 po 取 ours**，上游新翻译另走审校/QM 构建流程。
- `po/stellarium/zh_CN.po`、`po/stellarium-scripts/zh_CN.po`：手工合并——保留 OHOS 新增条目（如 `CSS (TIANHE)` 等），吸收上游新增 msgid。
- 解决后重建 QM：`node scripts/build-ohos-official-translations.mjs`，并跑 `node scripts/check-ohos-i18n.mjs`、`scripts/i18n_regression_test.py`、天区文化审校回归，确认 QM/rawfile 镜像一致。

### 3.5 自动合并成功但需复核的风险点

- `src/CMakeLists.txt` / `CMakeLists.txt`：上游新增 `core/StelVersion.hpp`、`${CMAKE_CURRENT_BINARY_DIR}/StelVersion.cpp`、`StelTextureLoadQueue.hpp`；确认 OHOS 交叉编译会生成并编入 `StelVersion.cpp`，且 `HAVE_EXIV2` 关闭。
- 预演合并树中 `StelTextureParams` 残留仅在 `StelHips.cpp`、`ConstellationMgr.cpp`、`HipsMgr.cpp`（均为冲突文件），解决冲突时同步改为 `StelTexture::Params()` 链式写法。
- `plugins/RemoteControl/webroot` 新增大量文件：检查 OHOS 资源同步脚本是否会打包进 rawfile/HAP（体积影响），必要时排除。
- `skycultures/balinese/description.md` 双方都改但自动合并成功，按 AGENTS 文化表述规则人工复核。
- 其余自动合并的 158 个文件（`StelApp`、`StelObject`、`StelSkyCultureMgr`、`StelMovementMgr`、`StelOpenGL`、`StelTextureMgr`、`StelToast`、各插件源等）以编译结果为准。

## 4. 合并步骤

### 4.1 前置：处理脏工作区

当前未提交修改必须先提交或 `git stash push -u`（其中 `src/StelMainView.cpp`、`docs/harmonyos/CHANGELOG.md` 等与合并相关）：

```text
docs/harmonyos/CHANGELOG.md
docs/harmonyos/CLI.md
docs/harmonyos/specs/ASTRONOMY-CALENDAR.md
docs/harmonyos/specs/SCREEN-ANCHOR-2026-09-09.md
scripts/test-ohos-screen-anchor.mjs
src/StelMainView.cpp
未跟踪：docs/harmonyos/HANDOFF-SATELLITE-PASS-NOTIFICATION.md
```

### 4.2 创建集成分支并合并

```bash
git fetch stellarium_upstream --tags
git switch -c merge/upstream-26.4 ohos-dev
git merge --no-ff v26.4 -m "Merge upstream Stellarium 26.4 into OHOS branch"
```

预期冲突：93 个（29 非 po + 64 po）。

### 4.3 分批解冲突（数据 → 构建/配置 → 小组件 → 渲染/纹理 → 卫星）

**① po**

```bash
git rm po/stellarium-skycultures-descriptions/{arn,ay,mi,qu,rap,shi}.po
git checkout --ours -- po/stellarium-skycultures-descriptions/
# po/stellarium/zh_CN.po、po/stellarium-scripts/zh_CN.po 手工合并（保留 ours，再按上游 diff 补新 msgid）
```

**② 数据 JSON / 配置 / CI**

```bash
git checkout --ours -- \
  plugins/Exoplanets/resources/exoplanets.json \
  plugins/Pulsars/resources/pulsars.json \
  plugins/MeteorShowers/resources/MeteorShowers.json
git checkout --theirs -- .github/workflows/ci.yml
# cmake/default_cfg.ini.cmake 手工：flag_search_online=false + 新 simbad URL
```

**③ 小规模 C++ 冲突（手工组合）**：`Calendars.cpp`、`RemoteControlDialog.cpp`、`SolarSystemEditor.cpp`、`Asterism.hpp`、`MilkyWay.cpp`、`AtmosphereLightweight.cpp`、`AtmospherePreetham.cpp`、`ConstellationMgr.*`、`HipsMgr.cpp`、`StelLocationMgr.cpp`、`StelMainScriptAPI.cpp`、`main.cpp`、`StelMainView.hpp`。

**④ 渲染/纹理核心（手工组合，风险最高）**：`StelPainter.cpp`、`StelTexture.cpp`、`StelHips.cpp`、`StelSkyImageTile.cpp`、`Landscape.cpp`、`Nebula.cpp`、`NebulaMgr.cpp`、`planet.frag`、`StelMainView.cpp`。

- 三处残留 `StelTextureParams` 改为 `StelTexture::Params()...`。
- `NebulaMgr.cpp` 的 `nebGrid.processIntersectingPointInRegions` 补 `maxDrawLevel` 参数并核对 `DrawNebulaFuncObject` 构造参数。

**⑤ Satellites**

```bash
git checkout --ours -- plugins/Satellites/src/Satellites.cpp plugins/Satellites/src/Satellites.hpp
# 再按 §3.3 逐条移植上游修复
```

每阶段 `git diff --check`，解决后 `git add` 对应文件。

### 4.4 编译驱动收尾

引擎 C++ 有改动，需全量构建（不能 `-SkipEngine`）；按项目约定使用在线模式：

```powershell
powershell -File scripts/build-ohos-hap-windows.ps1 -NetworkMode online
```

首次编译重点处理：`StelTexture::Params` 残留调用、`NebulaMgr` 网格新签名、`StelVersion.cpp` 生成、EXIV2 与 RemoteControl 插件开关、OHOS 侧 `Satellites::tleUpdateComplete` 新信号签名。

### 4.5 验证清单

- Node 回归：

```bash
node scripts/check-ohos-ui-contract.mjs
node scripts/check-ohos-i18n.mjs
node scripts/check-ohos-command-catalog.mjs
node scripts/check-ohos-network-sources.mjs
node scripts/update-ohos-astronomy-data.mjs --check --offline
node scripts/test-ohos-screen-anchor.mjs
```

- 真机冒烟（sRGB/纹理调度是本次最大行为变更，需截图核对）：
  - 启动/首帧、折纸启动动画（Landscape）、星图颜色与夜视模式（`StelPainter` `colorToShader`）
  - 深空纹理/Allsky/HiPS 加载顺序与帧率（`StelSkyImageTile`/`StelHips`/`StelTexture` + `prioritizeUpload`）
  - 月食着色（`planet.frag`）、大气/银河
  - 卫星：在线更新（Celestrak 告警）、TLE 导入、凌日日历、观测计划
  - 脚本 continue 提示、离线定位 guard、中文 UI 与天区文化描述
- 文档：
  - 更新 `docs/harmonyos/CHANGELOG.md`（合并提交、冲突处理、验证结果）
  - 补 `docs/harmonyos/testing/UPSTREAM-26.4-MERGE-SMOKE-*.md`（仿 26.3 的 `UPSTREAM-26.3-MERGE-SMOKE-2026-10-28.md`）
  - 若默认 URL 有变更（HiPS `alasky.cds.unistra.fr`、SIMBAD 新域名），同步 `docs/harmonyos/NETWORK-INVENTORY.md`

## 5. 冲突处理原则（沿用）

- 上游核心算法优先保留；HarmonyOS 命令桥、线程/Worker、ArkUI 布局和隐私边界优先保留本地实现。
- 生成工程不手工编辑；改 `harmonyos/ets-source` 后运行同步脚本。
- 不把 `build/` 里的临时产物、HAP、签名、Profile 或服务器密钥当作上游代码。
- 上游翻译不覆盖本地人工审核的中文地名、民族名称和文化呈现说明；保留未翻译回退和来源署名。
- 上游网络请求不自动进入应用；每一个 URL、外发字段、缓存、权限和关闭入口先登记到 `NETWORK-INVENTORY.md`。
- `StelMainView.cpp` 保持组合根定位，不新增功能代码；按 §17 模块边界把改动放进 panels/state/capability/adapters。

## 6. 风险与回滚


| 风险                       | 等级 | 说明                                                                 |
| ---------------------------- | ------ | ---------------------------------------------------------------------- |
| sRGB 色彩管理迁移          | 高   | 影响自定义着色器与纹理格式，OHOS GLES 需实机看色                     |
| 纹理上传调度重写           | 高   | 与 OHOS `prioritizeUpload` 性能定制交互，处理不当会拖慢启动/详情纹理 |
| `Satellites.cpp` 32 处冲突 | 中高 | 只允许手工移植，禁止 `--theirs`                                      |
| po/JSON 大文件冲突         | 中   | 策略明确后机械化，防误覆盖审校内容与 manifest                        |
| 自动合并的 158 个文件      | 中   | 以编译 + 真机冒烟为准                                                |

回滚：合并全程在 `merge/upstream-26.4` 分支进行，`ohos-dev` 不受影响；放弃时 `git merge --abort`（未完成时）或直接切回 `ohos-dev`、删除集成分支。

## 7. 后续工作（不在本次合并内）

1. 上游 master 在 v26.4 之后的 23 个提交（Android 存储权限相关 `main.cpp`、纹理内存估算、`StarMgr::getMaxSearchLevel` → `getMaxVisibleGridLevel` 重命名及测试脚本同步）单独做一次小同步。
2. 系外行星目录 2026-12-26 更新（较 OHOS 2026-11-03 刷新多约 191 颗恒星）：走数据批次，`node scripts/update-ohos-astronomy-data.mjs --update-catalogs --source-mode local --source-root .` 刷新 manifest 与 sha256。
3. 上游新翻译（po）经天区文化审校流程后按批导入，不直接覆盖本地译文。
4. EXIF 截图、RemoteControl 综合增强、TelescopeControl ASCOM Alpaca/NexStar TCP、Android 专项等按需单独立项。

## 8. 执行状态（2026-12-30）

- 集成分支与合并提交：`merge/upstream-26.4`（自 `ohos-dev` `6a20b7b5c3` 签出），合并 `v26.4` 的提交为 `93f6c0ce8b`。
- 全部 93 个冲突已按本计划解决（`po`、资源 JSON、C++ 组合与 Satellites 修复移植、测试脚本与联网台账同步）。
- 构建：`powershell -File scripts/build-ohos-hap-windows.ps1 -NetworkMode online` 通过，signed HAP 828.0 MB（`libstellarium.so` 49,974,464 bytes）。
- 静态/自动化验证：`node --test scripts/test-ohos-*.mjs` 1084 项 1080 通过 / 0 失败 / 4 跳过；`check-ohos-ui-contract`、`check-ohos-i18n`、`check-ohos-command-catalog`、`check-ohos-network-sources`、`update-ohos-astronomy-data --check --offline` 通过；相关非 OHOS 前缀测试除既有 `test-nebula-rendering.mjs` 语法问题外均通过。
- 真机验证与调试（2026-12-30，设备 `192.168.1.3:36717`）：按 `docs/harmonyos/testing/UPSTREAM-26.4-MERGE-SMOKE-2026-12-30.md` 完成启动/引擎、26.4 新功能、OHOS 既有回归（详见该文档 §3–§4）。发现并修复：星群 narration 未接入详情卡（`StelMainView.cpp` + `ObjectDetailStore.ets` + `MainWindowNativeNode.ets`）、旧安装沙箱 `description.md` 未随 26.4 刷新（`SKYCULTURE_EDITORIAL_MARKER` 提升为 `20261230_v5`）、搜索建议缺少 Bayer/希腊字母替代写法（`listMatchingObjects` 对齐上游 `substituteGreekReverse`/`unpadDesignationIndex`/`designationMatchesQuery`）、`setObjectDetailTab` 在观测极简卡上需先展开、Dock 五标签 43 语言单词化（`dock_quick`/新增 `dock_more` 等）。修复后重建安装 HAP 828.0 MB，全量 Node 测试 1087 项 1083 通过 / 0 失败 / 4 跳过，真机复测通过。待 `merge/upstream-26.4` 合入 `ohos-dev`（当前仍在工作分支，等待用户确认）。

- 后续事项完成（2026-12-30 晚，详见 `UPSTREAM-26.4-MERGE-SMOKE-2026-12-30.md` §5）：
  - **关于页上游版本：** `getAboutInfo` 返回 `STELLARIUM_PUBLIC_VERSION`（26.4），ArkTS 显示引擎回包并以 `UPSTREAM_STELLARIUM_VERSION='26.4'` 兜底。版本 patch 规则：`STELLARIUM_RELEASE_BUILD=1`（默认）为 `26.4.0`；开发快照（当前 `build/CMakeCache.txt` 残留 `=0`）为 `26.4.<年内第几天>-<短哈希> [分支]`，2026-12-30 即 `.364`；是否固定发行版构建待定。
  - **系外行星目录：** `exoplanets.json` 更新到上游 26.4（2026-12-26）5867 颗恒星并仅更新 manifest 的 `catalog.exoplanets`；`Exoplanets.cpp` 在 OHOS 启动时比较内置资源与沙箱副本并刷新旧拷贝；真机沙箱已刷新为 3,516,044 字节。
  - **翻译审校：** 新增 `modern-asterisms.json`（82 星群、优先 10 语言）与 `potawatomi-intro.json`；`StelSkyCultureMgr.cpp` 的 Asterisms 分支始终拆分并以整段官方译文回退到逐星群 narration；`SKYCULTURE_EDITORIAL_MARKER` 提升为 `20261230_v6`；16 个描述 `.qm` 重编；`review-skyculture-passages.py --check`、`test-skyculture-section-translations.py`、`audit-skyculture-coverage.py --require-priority-intros`、`check-skyculture-compiled-intros.py` 通过；真机中文星群叙述与 Modern Asterisms 段落显示中文。
  - **保留待后续：** 26.4 之后 master 23 个提交按评估仍建议留到 26.5（无 OHOS 紧急收益）；其余非优先语言（含 `ar`/`zh_HK`）星群段仍为英文回退，待母语审校。
