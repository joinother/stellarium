# 上游 Stellarium 26.4 合并：构建结果与真机测试清单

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

- 引擎交叉编译（`powershell -File scripts/build-ohos-hap-windows.ps1 -NetworkMode online`）：**通过**；`libstellarium.so` 49,974,464 bytes（约 47.7 MB）。
- HAP 打包：**BUILD SUCCESSFUL**；signed HAP **828.0 MB**（868,202,889 bytes）。
- 已知既有环境警告（非本次合并引入）：`build/qt-platform-patch/manifest.json` 缺失、`libjpeg.so` 缺失。
- Node 全量 OHOS 测试：`node --test scripts/test-ohos-*.mjs` **1084 项：1080 通过 / 0 失败 / 4 跳过**。
- 检查脚本：
  - `node scripts/check-ohos-ui-contract.mjs`：通过（40 面板、223 静态 id、85 动态前缀、309 锚点、494 文件）。
  - `node scripts/check-ohos-i18n.mjs`：通过。
  - `node scripts/check-ohos-command-catalog.mjs`：通过（542 命令）。
  - `node scripts/check-ohos-network-sources.mjs`：通过（27 项）。
  - `node scripts/update-ohos-astronomy-data.mjs --check --offline`：通过（3134 条 TLE 全部有效；清单 57 天，仅提示建议构建机更新）。
- 相关非 OHOS 前缀测试：
  - `scripts/test-landscape-seam.mjs`、`scripts/test-texture-frame-budget.mjs`、`scripts/test-ohos-satellite-refresh-safety.mjs` 通过（19 通过 / 1 跳过）。
  - `scripts/test-nebula-rendering.mjs` 在合并前 `HEAD` 基线上即以相同语法错误失败，属既有问题，本次未改动该测试。

## 3. 真机测试清单（待执行，2026-12-31）

### A. 启动与引擎

- [ ] 安装签名的 828 MB HAP 到 arm64 真机（手机/平板）
- [ ] 启动后星图正常渲染，非黑屏；无 `[ui-only]` 日志
- [ ] Qt 命令桥加载，`getState`/`getAppState` 返回数据
- [ ] 时间面板/地景/星图首帧正常，无启动崩溃
- [ ] 版本/关于页正常

### B. 26.4 新功能与重点回归

- [ ] 搜索：恒星编号（Bayer/希腊字母/Flamsteed/WDS）与普通名称搜索，结果确定、无慢搜索
- [ ] 渲染：高画质模式下星图/地景/HiPS 颜色与 sRGB 表现；`StelPainter` 细线/宽线（轨道线拐角无尖刺）
- [ ] 纹理加载：深空纹理/HiPS Allsky 优先加载、视口外瓦片不抢占、启动与详情纹理速度无明显退化
- [ ] 月食着色、行星环接缝、木星/冥王星数据表现（`planet.frag`/行星修复）
- [ ] 星群（Asterism）详情显示 narration 描述
- [ ] 卫星：在线更新（Celestrak 2h 间隔提示、HTTP/2 关闭、UA、错误日志）、TLE/CSV 导入、凌日日历、轨道线显示
- [ ] SolarSystemEditor：小行星/彗星发现信息首次加载、MPC 导入
- [ ] AstroCalc 计算：行星卫星凌掩、合相步长、小时/角度舍入
- [ ] 定位：离线/OHOS 早退 guard 生效，无自动 IP/GPS 请求；非 OHOS 路径不受影响
- [ ] 脚本：`waitForKeypress` 文案与继续按钮正常
- [ ] HiPS 在线巡天：用户主动打开时新目录源可用，离线/失败回退正常

### C. OHOS 既有功能回归

- [ ] 隐私门控、首次启动、离线资源、语言切换、设置持久化
- [ ] 夜间模式、Dock 命中、面板打开/关闭/返回、compact/expanded 布局
- [ ] 搜索（中文/英文/多语言别名）、选中天体、详情卡
- [ ] 观测计划/日历/通知落地/冷启动选中保持
- [ ] 触摸/拖动/缩放手势、陀螺仪/指南针（如适用）
- [ ] 卫星面板（分类、SATCAT、OEM 等）与离线数据
- [ ] 帧率、内存、长时间运行稳定性
- [ ] 无新增网络请求或权限；NETWORK-INVENTORY 与实际请求一致

### D. 既有遗留/后续

- 上游 12-26 系外行星目录（较 OHOS 2026-11-03 多约 191 颗恒星）留待独立数据批次，用 `scripts/update-ohos-astronomy-data.mjs --update-catalogs --source-mode local --source-root .` 刷新 manifest。
- 上游 26.4 之后 master 的 23 个提交（Android 存储权限、纹理内存估算、`StarMgr::getMaxSearchLevel` 重命名等）另行小同步。
- 上游新翻译（po）按天区文化审校流程导入，不直接覆盖本地译文。
- 真机验证通过后再将 `merge/upstream-26.4` 合并回 `ohos-dev`。
