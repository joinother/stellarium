# Stellarium 鸿蒙 CLI

## 观测计划与观测记录（2026-12-10）

观测面板为「观测计划 / 观测记录 / 今晚推荐」三页签；计划与记录由无头 `ObservingPlanner` 插件持久化。旧观测列表 store、旧 v1 分享链接和旧 UI 命令已删除。

- `setObservingTab plan|records|tonight`：切换页签；面板未打开时先打开。
- `openObservationRecordForm [targetKey]`：打开记录表单；缺省使用当前选中天体，指定 `targetKey` 时记录该计划目标。打开时会先在星图选中目标并立即创建草稿条目（采集时刻/地点/J2000 坐标），保存只更新星等/备注；取消（或关闭 sheet）会删除草稿并回滚自动加入的计划目标。自动化测试若直接结束，需用 `deleteObservationEntry` 清理残留草稿，或通过 `obs-record-cancel` / `obs-records-record-cancel` 点击取消。
- `openObservationEditForm [listId|]entryId`：打开观测记录页并弹出该条目的编辑表单；listId 缺省为默认列表。
- `getObservingPlannerState`：返回计划、活动列表、目标摘要、列表摘要与当前列表条目。
- `getObservationPlans` / `createObservationPlan` / `updateObservationPlan` / `deleteObservationPlan` / `setActiveObservationPlan`：多计划与 active 计划。
- `getObservationLists` / `createObservationList` / `renameObservationList` / `deleteObservationList`：多记录列表。
- `getObservationEntries` / `appendObservationEntry` / `updateObservationEntry` / `deleteObservationEntry`：条目快照与增删改；`appendObservationEntry` 由 C++ 采集 UTC JD、地点行、J2000 坐标、星等、FOV、地景与模拟状态；目标为人造卫星且当前选中对象与记录目标一致时自动采集 `tleLine1`/`tleLine2`（JSON 也可显式传入）。
- `replayObservation`（JSON `{jd, locationLine, landscapeID?, fov?, target{...}, tle?{line1,line2}}`）：一次性恢复记录地点/UTC JD（暂停）/地景/FOV 并居中目标；带 TLE 的卫星注入临时回放卫星并绘制记录时刻前后轨道，不写卫星目录；回包 `{ok, jd, locationName, planet, selected, satelliteOrbit, hasTle, centered}`。回放会话绑定记录 JD 与观测地点：时间恢复/跳转或地点改变后原生自动清理临时卫星。`clearReplayObservation` 清除该临时卫星（返回 `{ok, cleared}`）；`getReplayObservationState` 返回 `{ok, active, name?}`，供顶部“复现中 · 退出”条轮询。
- `addPlanTarget` / `removePlanTarget` / `updatePlanTarget`：计划目标；同一计划内按 `type|designation` 去重。
- 天象详情“导入观测计划”（`occultation-event-import-plan` / `astro-eclipse-import-plan` / `astro-planetary-transit-import-plan` / `calendar-eclipse-import-plan`）复用 `addPlanTarget`/`updatePlanTarget`：目标为凌/被掩天体，预报信息注入计划备注（≤300 字），活动计划已有同主体目标时更新计划日期与备注并保留优先级；不新增原生命令或事件级字段。该按钮暂无专用语义 CLI 命令，真机验证通过 `uitest dumpLayout` 定位按钮边界后做命中测试，未新增坐标导航命令。
- `getTargetObservationHistory`：跨列表观测历史。
- `importObservations`（JSON payload `{content, mode:'logs'|'plan', strategy:'append'|'replace'|'copy'}`）/ `exportObservationList`（`{all, listId}`）：`.sol`/`.ol`/旧 `.json` 导入导出；导出内容通过回包交给宿主保存。
- `migrateLegacyObservingRecords`：读取旧 Preferences 负载，迁移计划目标与历史记录；幂等。
- `applyObserverLocation name|lat|lon|alt`：经 `LocationController` 应用观测地点（同步位置面板状态并持久化），供自动化恢复测试前的观测点。
- `exportObservingShareCard [listId]`：按观测记录列表（缺省为默认列表）渲染 1080×2160 PNG 到 `cacheDir/observing-share/observing-share.png`（不弹分享面板），PNG 内嵌 keyword `stellarium-observing` 的完整 `.sol`；回包 `{ok, requestId, path, bytes, embeddedBytes}`，无观测条目或渲染失败返回 `ok:false/error`。冷启动后立即导出可能等待引擎/天图，建议 `--timeout 60000`；宿主 35s 看门狗，QAbility 轮询 40s。
- 导入入口（观测记录页「导入」菜单）：`从文件导入` 选择 `.sol/.ol/旧 .json`，或 `从分享图导入` 从相册选择 PNG 并按 keyword `stellarium-observing` 读取完整 `.sol`；随后选择合并策略（追加 / 替换 / 副本）。聊天软件压缩或截图会丢失 PNG 数据块，此时提示改用原图或二维码。v2 观测记录分享链接（App Linking `?d=`）导入前会弹出“导入方式”选择：导入为观测记录时写入独立 `shared-*` 列表并保留观测时间/模拟标记；导入为观测计划时把目标加入当前 active 计划并自动去重。
- 旧 Preferences `observingList` 只在启动迁移时读取；迁移规则见 `specs/OBSERVING-LIST-RECORD-SHARE.md` §11。

桥命令：

- `convertCoords mode|value1|value2`：`mode=date` 时 `value1` 为当年赤经（小时）、`value2` 为当年赤纬（度）；`mode=hourangle` 时 `value1` 为时角（小时，西正，子午圈以西为正）。返回 `{ok, raJ2000Hours, decJ2000Degrees}`；输入非有限数、参数不足或未知 mode 返回 `ok:false/error`。实现使用 `getLocalSiderealTime()` 的**弧度**值乘 `12/π` 换算为小时（§6.3 风险项）。
- `captureObservingHero`（JSON payload）：按记录时刻离屏渲染目标天区为 PNG（`<userDir>/screenshot-export/observing-hero.png`），回包 `{ok,path,bytes,width,height,fovDegrees,objectFound,targetName,captureLuminance}`。字段 `name/raHours/decDegrees/jd/marginPercent/width/height/centerYRatio/satellite`；分享卡固定 `width=1080,height=2160,centerYRatio=0.37`（距图片顶部的比例，native 内部换算为 OpenGL 底左原点），已知目标按名称查找，自定义目标传 J2000 赤经/赤纬。FOV = 目标角径（行星含环外径）×(1+margin)，恒星等零尺寸目标用 `getCloseViewFov`，卫星固定 30° 并强制轨道线。渲染前关闭标签/网格/地景/大气/DSO 轮廓、开启 `flagClearSky`、保持恒星/银河/DSO 贴图/行星；卫星临时选中目标并保持 hints 开启（否则 `Satellites::update()` 提前返回，`orbitPreview` 不生效），同时临时置 `SatOrbit` 位以跳过预览轨道展开动画，并临时关闭 `hideInvisible`，再为该卫星打开 capture-only 的 `forceVisibleOrbit`（卫星在地平线下时按可见卫星的既有 alpha 绘制），并把该卫星的轨迹线宽乘以 `3.0`（`Satellite::setOrbitLineThicknessMultiplier()`，仅本次离屏捕获，线色不变，结束后恢复；补偿捕获期间 `devicePixelsPerPixel=1.0` 造成的线宽变细），夜间适应 DSO/行星 3.75、卫星 0.05（`3.75` 与实时星图亮度基线一致，避免大 FOV 恒星过曝；旧值 0.001 已废弃）；预热 24 帧加载恒星分块与 DSO 贴图。最终帧在离屏 FBO 内叠加点状目标冰蓝准星；卫星轨迹由现有 `Satellite::drawOrbit()` 绘制（已划过实线、未划过虚线，贯通全图，无 ±2 分钟窗口），然后恢复时间、视角、FOV、投影、夜间模式、`flagClearSky`、选中对象和全部显示开关。对象找不到且无 RA/Dec 时返回 `object not found`。

## 绚丽渲染门控与彗尾独立开关（2026-11-24）

- `getVividRenderingState` 返回 `{ok, vivid, vividGeneration, starTrails, meteorAtmosphereGate, cometAnalytical}`。`vivid` 来自 `landscape/flag_vivid_atmosphere`；`starTrails` 是独立拖尾开关的实际值，不受绚丽模式门控；`cometAnalytical` 来自 `astro/flag_analytical_comet_tail`。
- `getCometAnalyticalTail` 返回 `{ok, cometAnalyticalTail}`；`setCometAnalyticalTail 0|1` 独立控制解析式彗尾。打开绚丽模式时该开关联动打开；关闭绚丽模式不强制关闭，因此经典模式也可单独启用解析式彗尾。
- 流星 `getMeteorDiagnostics.drawSuppression` 在无大气层且未开启强制流星活动时返回 `atmosphere-disabled`；普通流星与预览 salvo 共用该门控。
- 卫星 `getSatellites` 增加 `markerLayer`、`stationComplexes`；`setSatellitesFlag markerLayer:0|1`、`setSatellitesFlag stationComplexes:0|1` 控制独立 OHOS UX 标记层/空间站编组。标记层默认 OHOS 开、桌面关；点源、标签、详情卡星等和 `getPickState().magnitude` 仍按上游光度语义。
- 卫星 `getPickState` 新增 `markerDrawn`，TouchPicker 用该字段判断标记命中；标记评分夹取不写回光度星等。
- `setSkyDisplaySetting vividAtmosphere|1` 会联动打开程序化彗尾；`LayerViewTabs` 的“程序化彗尾”开关直接调用 `setCometAnalyticalTail`。

## 目镜器材配置与导入导出（2026-11-22）

目镜插件新增器材 CRUD、Telrad 四圈视场与传感器中心标记命令。器材配置仍写入可写用户目录的 `ocular.ini`，每次增删改后立即 `sync()`；导入导出是用户主动触发的本地文件操作，不联网。

- `addOcularEquipment` / `updateOcularEquipment` / `deleteOcularEquipment` / `moveOcularEquipment` 的 payload 为 JSON：
  `{"kind":"ocular|telescope|lens|ccd","index":0,"item":{...}}`；`move` 另带 `"delta":-1|1`。
- `item` 字段：目镜 `name/apparentFov/focalLength/fieldStop/binocular/permanentCrosshair`；增倍镜 `name/multiplier`；望远镜 `name/diameter/focalLength/horizontalFlipped/verticalFlipped/equatorial`；传感器 `name/resolutionX/resolutionY/chipWidth/chipHeight/binningX/binningY/rotation/hasOAG/prismHeight/prismWidth/prismDistance/prismPosAngle`。
- 范围校验与 PC 版一致（目镜视场 1–120°、焦距 1–500 mm；增倍倍率 0.01–9；传感器分辨率 1–100000、合并 1–4、OAG 棱镜尺寸 ≥0.1 mm）。名称空白、索引越界、删除最后一件目镜/望远镜/传感器分别返回 `name_empty`、`bad_index`、`last_item`。
- 成功回包 `{ok:true,index}`；`add` 的 `index` 为新增项下标。UI 事件会刷新目镜面板。
- `setTelradFov` 接受四元素 JSON 数组（每项 0–30°，0 表示隐藏该圈），例如 `[0.5,2,4,0]`；`setOcularSetting ccdCenter|1` 控制传感器中心十字标记。
- `exportOcularEquipment` 返回 `{ok:true,json}`，文档格式为 `stellarium-ohos-oculars-equipment` v1，含 `oculars/lenses/telescopes/ccds/selected`。
- `importOcularEquipment` 接受原始文档或信封 `{"append":true|false,"document":{...}}`。原生侧先完整校验再原子替换或追加；文件上限 512 KB、每类最多 500 项。错误码：`bad_document/bad_format/bad_version/item_invalid/file_too_large/too_many_items`。
- 手机端「目镜 → 通用 → 配置管理」提供导出/导入按钮，导入前选择替换或追加；文件选择与读写由宿主 `HostMediaPort` 完成。
- UI 语义命令：`setOcularsTab 0..5` 切换页签（0 通用、1 目镜、2 增倍镜、3 传感器、4 望远镜、5 关于）；`setOcularsScroll <非负vp>` 滚动当前页；`openOcularEquipmentEditor kind|index` 打开器材编辑器（`index=-1` 为新增，省略同 `-1`）；`closeOcularEquipmentEditor` 关闭。这些命令只改变界面状态，读写仍走上述原生命令。

## 选星调时与绚丽夜间诊断（2026-11-15）

`getViewAnchorState` 增加 `jd/timeRate/gyroActive/tracking/autoMove`、`viewMount/upMount/viewAltAz/upAltAz` 三维向量、`horizonRollDefined/horizonRollDeg` 与选中对象投影信息；`rollErrorDeg` 仍表示相对当前 mount 规范向上的误差。非地平坐标架的自然极轴倾斜不能当成地平线 bug。极点附近地平滚转可能无定义，应先检查 `horizonRollDefined`。

`viewLock` 默认行为对所有选中目标一致（包括 `Satellite`）：选中后默认固定当前屏幕位置并捕获锚点；`moveToSelected`（含通知/浮窗落地）或 `moveToSelectedAt` 居中后，在动画与 hold 结束后于新位置重新锚定。`setViewLock true/false` 可显式固定或解除，详见 `specs/SCREEN-ANCHOR-2026-09-09.md`。冷启动日志出现 `[Scripting] deferred restore skipped after state change` 是脚本延迟恢复让权给通知落地的正常守卫提示，不是错误。

`getLandscapeInfo` 增加 `atmosphereVisualStrength`、`starLimitMagnitude`、`limitMagnitude`、`extinctionCoefficient`（用户配置的物理系数）。绚丽模式下太阳−6°至−18°间视觉大气权重平滑降至0；夜间与关闭大气使用相同曝光/平均亮度基线，保留折射。普通模式不变。

## 大气表现与白天恒星（2026-11-12）

`setSkyDisplaySetting` 增加 `environmentMode|0/1/2`（无/仅地面/大气和地面）、`vividAtmosphere|0/1`（原始/绚丽大气）、`realisticStarVisibility|0/1`（教学显示/现实星等）。`getState` 回读同名字段与恒星专用 `starLimitingMagnitude`；`environmentMode=3` 是单独操作其他开关产生的“仅大气层”状态。环境组合兼容雾山、照片及当前三维场景，详细恢复规则见 [大气表现规格](specs/ATMOSPHERE-PRESENTATION.md)。两个新布尔开关保存偏好，无联网或权限申请。

## 原生观测天体与坐标命令

- `moveToAltAz` 接受 `az|alt[|duration[|upX|upY|upZ]]`；零时长立即更新完整相机基，天顶/天底使用稳定切向up。显式up须包含三个可解析的有限分量、长度至少0.01且不能与视线近平行；失败返回`ok:false/error`，不改变相机或取消原来的移动。合法up先正交化、归一化。`getViewDirection`限制反三角函数输入，精确极点也返回有限高度。
- 非零时长的 AltAz 非目标跟踪移动逐帧保持正交相机基；保留起始滚转，并按最短角连续过渡到目标 up，包括精确 ±90°。不能只凭方位/高度回读判断极点画面正常，需同时检查截图。

- `getObserverPlanetList` 返回 `{ok:true, planets:string[], observerPlanets:Array<{name:string, displayName:string, mapTexture:string}>}`。两个数组按引擎相同顺序覆盖 `LocationDialog` 的全部天体，包含卫星、小天体和 observer 虚拟观测点；不做八星白名单过滤。`name` 是命令使用的英文名，`displayName` 来自 `getNameI18n()`，随当前引擎语言和天空文化变化。
- `mapTexture` 是 `getTextMapName()` 的原始相对文件名，不带 `assets/` 或 `stellarium/textures/` 前缀。Earth 返回空串，使用内置 worldmap；其他天体可使用 `$rawfile('stellarium/textures/' + mapTexture)`。这是地图纹理引用，不保证具有真实地表，也不宣称每个天体都有独立实测地图。
- `setObserverPlanet` 接受 `planetName`、`planetName|lat|lon|alt` 或 `planetName|lat|lon|alt|name`。只传天体名时保留当前经纬度、海拔；跨天体未传名称或名称为空白时使用本地化天体名，避免沿用旧城市名或把气态天体称为实体地表。同天体未传名称时保留当前地点名；第五项可指定已保存地点的名称，前后空白会被去掉。名称不能包含分隔符 `|`。
- `setObserverPlanet` 成功返回 `{ok:true, planetName:string, locationName:string, latitude:number, longitude:number, altitude:number, landscapeID:string}`，来自移动完成后的实际引擎状态。经纬度读取原始观测坐标（observer 虚拟点也不替换为内部视角用的极点），`landscapeID` 是实际生效地景 ID。只传当前天体名为幂等操作；同天体调坐标不重置视角或地景。
- 跨天体且开启自动选择时，第四个引擎参数传英文天体名；关闭时传空参数，避免自定义地景 ID 恰好同名而绕过开关。地景、环境自动启用及大气/雾偏好由 `LandscapeMgr::onTargetLocationChanged` 处理；无匹配地景由引擎回退到 zero horizon。不强制映射到某个地景 ID。普通天体按原版重置初始视角，若所选目标就是新观测天体则取消选择；observer 虚拟点通过 `role='o'` 复用 `StelCore::moveObserverTo` 的父天体选择和跟踪。
- `setLocation name|lat|lon|alt` 和 `setLocationCoords lat,lon[,alt]` 现在都保留当前观测天体；后者同时接受 `lat|lon[|alt]`，省略海拔仍取 `0`。二者均在原地景中微调，不强制回地球。`setLocation` 保留原全局状态响应；`setLocationCoords` 返回 `ok/planetName/locationName/latitude/longitude/altitude`。`setLocationByName` 仍按位置数据库中记录的天体移动。
- `setObserverPlanet` 返回 Earth（含只传天体名）或设置 Earth 显式坐标时，与 `setLocation` 共用地名元数据解析：数据库 ID/地名匹配且角距离不超过 `0.5°` 时采用记录的 region/state/ianaTimeZone，保留输入坐标、海拔和地点名。纯地名存在多个近邻时选最近记录；没有合理匹配时清空旧 region/state 并使用 `system_default`，不继承 Moon 等天体的 `LMST`。新切换到非 Earth 天体时地点时区设为 `LMST`。引擎自定义时区开关保持不变，启用时有效显示时区仍由用户的自定义设置决定。
- 三条坐标命令统一要求有限十进制数、纬度 `[-90,90]`、经度 `[-180,180]`，海拔为 int32 整数米（可为负）。拒绝空字段、非数字、NaN/Infinity、越界、海拔小数/溢出、缺项和多余参数；失败返回 `{ok:false,error:string}`，不移动或清理选择。`setLocationCoords` 不接受混合分隔符。

独立源码契约回归：`node --test scripts/test-ohos-observer-planet-contract.mjs`。该测试核对原生命令与上游委托契约，不构建应用、不连接设备，不能代替真机渲染或地景视觉验收。

## APP 备案查询（2026-09-23）

- `getAppFilingInfo` 为 ArkUI CLI 只读入口，返回 `type=app`、`number=新ICP备2026008516号-2A`、`verificationUrl=https://beian.miit.gov.cn/`。与设置/关于共用常量，不请求网络、不读取个人信息。
- 号码由阿里云“我的备案 → App”核实；不是网站的 `-1` 编号。命令需要安装本轮新构建，旧包不具备此入口。

## 本地通知命令（2026-09-15）

- `getNotificationStatus` 查询系统通知授权状态。
- `requestNotificationAuthorization` 由用户主动触发系统授权页面。
- `publishAstronomyNotification` 发布本地普通或多行通知，payload 为 `{"id":1,"title":"...","text":"..."}`，可选 `additionalText` 和 `lines`。
- `cancelAstronomyNotification` 按通知 ID 取消通知。

这些命令只操作本地 Notification Kit，不联网、不读取 SN 或位置；自动天象/卫星订阅与云端推送走下述通知订阅命令，不通过此普通通知命令排程。

## 后台代理提醒（2026-09-23）

- `getAstronomyReminderStatus` 查询通知授权和系统代理提醒数量。
- `getAstronomyReminders` 列出当前应用仍有效的代理提醒，不返回设备标识或观测位置；payload 可为 `diagnostics` 或 `{"diagnostics":true}` 获取只读诊断（需前台与隐私同意）。
- `scheduleAstronomyReminder` 通过 JSON 注册一次真实时间提醒：`{"at":"2026-09-24T08:00:00+08:00","title":"星象仪","content":"下一节气即将到来","eventId":"solar-term-1","kind":"solar-term","panel":"astro","tab":8}`。
- `scheduleNextSolarTermReminder` 按真实设备时间查询原生日历未来 1–2 个月的 `getAstronomyCalendarEvents`，取 60 秒后的下一节气并按已保存提前量注册一次提醒；不请求网络，不使用 `getAlmanac` 或模拟时间快照。
- `cancelAstronomyReminder` 按提醒 ID 取消，`clearAstronomyReminders` 清理本应用全部代理提醒。注册、取消和授权请求属于改变系统状态的命令，调用方应要求用户确认。

这些命令使用 HarmonyOS `reminderAgentManager`，不是应用内定时器；应用被挂起或进程结束后由系统负责触发。使用前需用户开启系统通知并使用包含“代理提醒”开放能力的 Profile（Debug 材料已于 2026-11-11 验证，设备配额仍以系统实际返回为准）；权限/权益不可用时 CLI 返回明确错误，不回退为后台轮询。

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command getAstronomyReminderStatus --json
node scripts/stellarium-cli.mjs --device <设备ID> --command scheduleNextSolarTermReminder --json
node scripts/stellarium-cli.mjs --device <设备ID> --command getAstronomyReminders --json
```

## 二十四节气（2026-09-23）

- `getAlmanac` 返回 `almanac.solarTerms`，包含 `index`、`key`、`label`、`jd` 和本地化 `date`。索引从小寒 `0` 到冬至 `23`，每项代表太阳视黄经每增加 15° 的交节时刻。
- 该计算使用随包太阳系模型，不联网、不读取 SN/位置上传；设备观测位置只影响年历中的本地时间换算，不改变节气的全球交节时刻。
- 目前查询和点击跳转默认不注册提醒；需要时通过 `scheduleNextSolarTermReminder` 主动注册一次系统代理提醒，不会因为读取年历而自动订阅。

### 桌面服务卡片（2026-10-01）

- 生成工程已注册 `SkyInstrumentFormAbility` 和五张 ArkTS 卡片。卡片数据来自应用天象计算成功加载后写入的本地偏好快照，不联网、不加载 Qt、不读取 SN。
- 默认卡片展示“今晚天象 / 月相 / 行星 / 暗夜观测窗口 / 流星雨 / 卫星”摘要；独立卡片分别承载暗夜观测、卫星、月相和流星雨入口。节气仍由年历页和提醒功能负责，不再占据桌面卡片的主信息位。用户点按卡片通过 `postCardAction` 打开对应业务页；卡片不是通知，也不是实况窗。
- `AstronomyCardSurface` 根据系统提供的卡片宽高切换紧凑/展开信息层级；小尺寸只保留一个核心结论和一个操作按钮，避免标题、事实行或更新时间被裁切。
- `form_config.json` 启用 30 分钟被动刷新；它只刷新最近一次本地快照，不代表后台重新计算了星历。首次使用应先在应用内打开并刷新年历。
- 代理提醒代码和 CLI 已接入；卫星过境倒计时、锁屏实况窗仍未接入。代理提醒仍需要单独的用户订阅、AGC 开放能力审查和包含能力的新 Profile。

## AR 星空与地景递进预研（2026-09-23）

AR 预研面板验证“抠除地面、只保留星空”的交互，不会在当前版本启动摄像头或读取真实地景。真实设备接入时，需要由 AR Engine 的平面、深度或环境 Mesh 生成遮罩；普通星图模式不受影响：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command openUiPanel --payload ar --json
node scripts/stellarium-cli.mjs --device <设备ID> --command getARCapabilities --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setARMode --payload portal --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setARRevealProgress --payload 0.75 --json
node scripts/stellarium-cli.mjs --device <设备ID> --command getARState --json
```

`overlay` 是星空叠加，`portal` 是从地景递进到星空的门户预览，`depth` 是未来的深度遮挡契约，`sky-only` 是只保留星空的预览状态。`setARRevealProgress` 接受 `0–1`，1 表示预览中地景遮罩完全抠除。真实 AR 还需用户主动授权相机、能力检测和真机验收，不会把“预览模式”报告为已启动 AR。

## 剪贴板写入回归（2026-09-08）

- `copyTextToClipboard` 的 payload 为待复制文本（CLI 最多 32768 字符）。仅当前隐私同意且前台可用，调用与界面复制按钮相同的异步服务，不读取现有剪贴板。
- 完成返回 `{ok:true,characters:字符数}`，失败返回通用错误；不返回被复制内容。会覆盖系统当前剪贴板，测试只使用无敏感信息的固定文本。
- 配合 Qt 原生 `[clipboard-probe] ... contentRead=false` 验证变化通知不再同步读取；响应成功不代表未来任意原生 Qt 粘贴功能已验收。

## 地景自动选择（2026-11-19）

- `getLandscapeAutoSelection` 返回 `{ok, enabled}`；`setLandscapeAutoSelection` 接受 `0|1|true|false`，写回 `viewing/flag_landscape_autoselection`（上游同名键），无新增权限或联网。
- `applyLandscapeDefaults` 为 OHOS 首次运行迁移：配置中不存在 `viewing/flag_landscape_autoselection` 时写为开启；用户已显式保存的 true/false 不会被覆盖。
- 开启后，`setObserverPlanet` 仅在观测星球变化时触发自动匹配：非地球天体按英文名匹配同名地景，无匹配回落 `zero`；Earth 不参与名称匹配，而是恢复配置的默认地景（盖兰）。该行为已提升为跨平台核心修复：`LandscapeMgr::onTargetLocationChanged()` 在地球无同名地景时加载 `defaultLandscapeID`，桌面 `LocationDialog::moveToAnotherPlanet()` 使用同一回落；其他星球无匹配仍使用 zero。
- `StelApp::init` 在所有平台上不再用启动 `ZeroColor` 覆盖已加载的真实地球地景；默认地景缺失时 `LandscapeMgr::init` 回落到盖兰。显式默认 `zero` 时仍走原有 `ZeroColor` 地形着色路径。
- OHOS 桥在离开地球时把当前地景 ID 记到 `landscape/saved_earth_landscape_id`，返回地球时作为显式地景 ID 传入。`getAllLandscapeNames().indexOf(...) > 0` 的上游边界 bug 已在单独 commit 中修为 `>= 0`；其余自动选择行为与 PC 一致。地球恢复不受 `viewing/flag_landscape_autoselection` 开关影响。
- 手动 `setLandscape` 在地球上成功后会立即写入 `landscape/saved_earth_landscape_id`（包括显式选择 `zero`）；无效 ID 回落到 zero 时不写入。手动选择不修改自动开关，下一次非地球观测星球变化仍按自动开关处理。
- `restoreSavedEarthLandscape` 为 OHOS 启动兜底命令：引擎加载默认地景后，地球且当前地景与“记忆值（无效则默认盖兰）”不同时应用目标值；不再要求自动选择开启或当前为 zero。`LocationController.restoreObserverLocation()` 即使没有持久化观测点也会调用一次。
- `getSessionState` 新增 `landscapeID`；`applySessionState` 优先使用会话携带的地景，旧会话缺少该字段时 Earth 回落到本机记忆/默认盖兰，不再硬编码 `garching`。
- 「图层 → 地景」新增「随观测星球自动选择地景」行；非地球观测点时「动态雾山地景」行置灰并提示“动态雾山仅在地球可用”，但保留原开关偏好，返回地球后继续生效。

## 自动大气与雾（2026-11-19）

- PC「位置」对话框的“自动启用大气”（`viewing/flag_environment_auto_enable`）在 OHOS 没有对应 UI，固定开启：启动时 `applyEnvironmentDefaults` 写为 true；`getEnvironmentAutoEnable` 返回 `{ok, enabled}`，`setEnvironmentAutoEnable` 接受 `0|1|true|false`，仅用于诊断/回归（下次启动仍会恢复 true）。
- 核心修复：`LandscapeMgr::setFlagAtmosphereAndFogForEnvironment` 专供自动环境切换，只改运行时状态，不写 `landscape/flag_atmosphere` / `landscape/flag_fog`。用户主动切换（工具栏、`setActionChecked`、脚本）仍由原 setter 持久化。
- 因此切到无大气天体时大气/雾自动关闭，返回有大气天体时按保存的用户偏好恢复，不会再把“外星自动关闭”误存为偏好。`StelCore::returnToHome()` 与 PC 位置对话框的预览路径也使用同一非持久化入口。
- `LocationController` 旧的“返回地球强制开大气”钩子已移除；返回地球的运行时状态只由核心自动切换按用户偏好恢复。已保存/最近地点列表中的星球名与观测星球下拉共用 `observerPlanetLabel` 本地化标签，持久化数据仍保留英文名。

## 动态雾山地景（2026-09-08）

- `setActionChecked actionShow_MistHorizon|1` 开雾山同时关地面/三维场景，`|0` 关闭雾山；`actionShow_Ground|1` 开地面同时关雾山。两项都关为无地景。首次没有照片地景与保存偏好时雾山默认开，保留用户之后的明确关闭。
- `setLandscape <id>` 在地面关闭时只预选资源，不启用地面、不随资源移动观测位置；相同 ID 幂等成功，实际失败才返回 false。
- `getLandscapeInfo` 新增 `mistHorizonEnabled`、`mistHorizonOpacity`、`mistHorizonDecorative`，区分开关偏好、渐变状态与装饰用途；opacity 不替代 GPU 视觉验收。`atmosphereModel` 返回实际大气模型，`atmosphereAverageLuminance` 返回当前平均亮度（cd/m²），用于识别实际渲染路径和昼夜跳转回归。
- `openUiPanel layers` 后 `setLayerTab 4` 打开同一设置入口。实现和测试见 `MIST-HORIZON.md`。

## 启动呈现诊断（2026-09-08）

- `getPresentationState` 是鸿蒙呈现桥的只读命令，返回 `ok`、`ready`、`width`、`height`；通过现有 `stellarium-cli.mjs --command getPresentationState --json` 调用，无参数、无联网。
- `ready` 只在两次真正成功提交且与当前 Surface 比例匹配的星图帧后为真；创建、调整或销毁 Surface 时清零。不以启动背景、FPS 数字、固定计时器或待处理的 Qt 命令响应冒充首帧就绪。
- 状态通过单个原子快照读取，不等待 Qt 命令队列、不加载 Qt 库、不获取设备标识；目前为鸿蒙专有诊断入口，桌面核心的命令目录尚不包含它。

## 详情模型检查（2026-09-06）

- `setObjectModelView open` 打开选中目标的资料模型区；`immersive` 全屏查看，`close` 关闭全屏返回原详情，`reset` 重置视角，`dx|dy` 旋转。
- `getObjectModelView` 返回已完成的实际渲染帧：`kind`、`schematic`、`temperatureK`、`immersive`、`rotation`、`viewToBody`、`lighting`、`renderSize`、`renderedAt`。渲染是异步的，写入命令的 accepted 不代表新帧已完成，测试需等待目标和时间戳匹配。
- 无模型目标或取消选择时返回不可用，不拿上一目标的帧冒充成功。模型仅为详情检查，不改变主星图朝向、时间或位置。
- 类型和科学边界见 `PROCEDURAL-OBJECT-MODELS.md`；真实图片优先，程序化模型明确标识示意，未知物理参数不推算。

## 范围

CLI 通过 DevEco 自带的 `hdc` 和鸿蒙官方 `aa start --ps` 启动参数控制应用。它不启动 HTTP 服务、不访问公网、不上传观测位置或设备标识，适合未备案版本的本地调试和自动化测试。

应用收到命令后，会等待隐私同意、Qt 初始化和原生命令桥就绪，再执行命令；结果通过带请求 ID 的 `hilog` 记录返回给 CLI。首次启动若尚未同意隐私政策，CLI 会等待至超时，完成同意后重新执行即可。

`searchObject`、`selectAt` 和 `clearSelection` 的 CLI 结果同时同步到 ArkUI 详情卡；因此通过 CLI 选中行星时，会自动打开与应用内点选相同的详情媒体区域，不需要额外注入触摸事件。

对象详情统一使用一张可拖动的资料卡：普通界面固定显示观测模式的极简大卡，时间面板打开时形变为轻量卡；连接线功能已移除。

星座被选中后，可读取详情媒体未来切换为本地 3D 模型所需的能力契约：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command getObjectDetailModel --json
```

当前返回 `state: planned`、实际 `assetKey`、`glTF 2.0` 格式、J2000 坐标锚点和二维文化绘图回退路径。只有未来离线模型完成授权、校验与渲染接入后才能改为 `ready`；该命令本身不会下载模型或访问网络。

## 信息级别与自定义字段

- `getInformationSettings` 返回 `infoMode`、保存的 `customInfoMask` 和当前生效的 `activeInfoMask`。预设模式不覆盖自定义字段；两种掩码不应混为一谈。
- `setInformationSetting` 的 `mode|custom` 恢复自定义字段，`mode|all/default/short/none` 使用预设；`mask|整数` 保存并启用自定义字段。
- 自定义掩码为 0 或恰好等于预设也继续标记为 `custom`，不会被误判为“无”或“全部”。使用上游 `custom_selected_info/flag_show_*` 保存，重启和切回自定义均恢复原选择。
- 掩码只控制信息展示，不删除选中天体身份、定位/导航计算数据或模型资源。原始 CLI 天体数据仍保留，ArkTS 根据同一掩码筛选展示字段。
- 实测脚本：`python3 scripts/test-ohos-information-settings.py --device <设备ID> --restart --output /tmp/information-test.json`；结束恢复原信息设置。

## 使用

在仓库根目录执行：

```bash
node scripts/stellarium-cli.mjs --command getAppState
node scripts/stellarium-cli.mjs --command searchObject --payload M31
node scripts/stellarium-cli.mjs --command setFOV --payload 60 --json
```

包含空格、中文或 JSON 的 payload 会由 CLI 自动进行 URI 百分号编码，并在 `QAbility` 内解码；调用方应直接使用 `--payload-json`，不要自行拼接 shell 引号或编码。旧版 `__STEL_CLI_PAYLOAD__` 前缀继续兼容。

搜索回归可在已解锁、已同意隐私政策的设备上执行：

```bash
node scripts/verify-ohos-search.mjs --device 7LZBB26323200303
```

该脚本验证梅西耶、NGC、HIP 星表目录号、中文官方名称、希腊字母名称、一级近似匹配与法语/德语官方译名的跨语言反查均会进入候选，不改变观测时间、位置或当前选中目标。

多设备连接时必须指定设备：

```bash
node scripts/stellarium-cli.mjs --device 7LZBB26323200303 --command getTimeInfo --json
node scripts/stellarium-cli.mjs --device 7LZBB26323200303 --command getDeepSkyImageStatus --json
node scripts/stellarium-cli.mjs --device 7LZBB26323200303 --command getDeepSkyImageStatus --payload 'all|0|32' --json
```

`--payload` 沿用 `StellariumOhos_command` 的原有字符串格式。例如 `selectAt` 使用 `x|y|skyW|skyH|touch` 或 `x|y|skyW|skyH|mouse`（第五段缺省为 `touch`），`setActionChecked` 使用 `actionId|1`。CLI 会自动处理 `aa --ps` 对负号开头字符串的限制，并对 payload 做 shell 转义，保证竖线分隔参数不会被 `hdc` 远端 shell 当成管道。命令名不在 CLI 中硬编码，桥接层已支持的命令均可直接调用；可执行 `--help` 查看工具参数。

## 触控/鼠标拾取与 DSO 设置（2026-11-07）

- `selectAt` 第五段为输入源：`touch` 使用触控 profile（默认 66 vp 基准，可切 48 vp，10° 角度上限）；`mouse` 使用共享引擎的鼠标 profile（25 device px ÷ DPR，2° 角度上限）。两者共享候选、渲染态过滤、DSO RenderState 与排序；未绘制的 DSO/卫星不会进入候选。
- `probeSelectAt` 接受可选第五段 `touch|mouse`，返回与 `selectAt` 相同的候选排名，以及 `inputMode`、`baseRadiusVp`、`effectiveRadiusVp`；不改变选中、不打开详情卡。
- `selectAt`/`probeSelectAt` 同时返回搜索诊断：`fovDeg`、`degPerVp`、`searchRadiusDeg`、`starSearchCount`、`starMagnitudeFiltered`、`starRadiusFiltered`、`starDistanceFiltered`、`starCandidateCount`、`starLimit`、`customStarLimit`。提示“这里没有天体”时先用 `probeSelectAt` 复现：`starSearchCount=0` 指向 `StarMgr::searchAround`/星表层问题；搜索数大于 0 但候选为 0 则看三个过滤计数。
- `getTouchPickRadius` 返回触控基准半径；`setTouchPickRadius 66|48` 仅保留为诊断/回归命令。设置页已移除“触控拾取范围”，应用固定使用默认 66 vp。宽视场下实际半径可能因 10° 上限小于基准值，以 `effectiveRadiusVp` 为准。
- `getNebulaFlags` / `setNebulaFlag` 扩展为完整 DSO 设置：`show`、`hints`、`catalogFilters`（掩码或 `all|standard|none`；`standard` = M/NGC/IC/PGC/Other）、`typeFilterUsage`、`typeFilters`（掩码或 `all|none`）、`labelsAmount`、`hintsAmount`、`labelsBrightness`、`hintsBrightness`、`designations`、`additionalNames`、`showOnlyNamed`、`outlines`、`hintsProportional`、`surfaceBrightness`、`sizeLimits`、`minSizeLimit`、`maxSizeLimit`、`nebulaMagnitudeLimit`、`nebulaMagnitude`。
- 图层 → 深空面板提供星表/类型筛选、标签/提示数量与亮度、目录编号、附加名称、仅显示有名称、轮廓、比例提示、表面亮度、尺寸限制和 DSO 星等限制；本轮不提供 DSO 颜色自定义。
- `applyDeepSkyDefaults` 为 OHOS 首次运行迁移：`ohos/defaults/deep_sky_v1` 标记缺失时开启 `astro/flag_nebula_display_no_texture=false`（深空背景图）并设置 `astro/flag_nebula_hints_proportional=true`（比例标识）；写入标记后保留用户后续选择。

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command getTouchPickRadius --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setTouchPickRadius --payload 48 --json
node scripts/stellarium-cli.mjs --device <设备ID> --command probeSelectAt --payload '183|404|366|809|touch' --json
node scripts/stellarium-cli.mjs --device <设备ID> --command probeSelectAt --payload '183|404|366|809|mouse' --json
node scripts/stellarium-cli.mjs --device <设备ID> --command getNebulaFlags --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setNebulaFlag --payload 'catalogFilters|7' --json
```

流星诊断使用与桌面端相同的理论流星率范围（`0–240000` ZHR）。鸿蒙设置页的滑杆前段对 `0–1000` 做精细调整，后段按对数映射到桌面端上限；显示值仍是真实 ZHR，不是滑杆位置。用以下命令可核对当前生成条件、预期速率、实际接受数量和绘制抑制原因：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command getMeteorDiagnostics --json
```

重点字段：`zhr`/`maxZhr` 为配置值和上限，`realTimeSpeed` 与 `generationSuppression` 判断是否允许生成，`drawSuppression` 判断是否因白天过亮或图层关闭而不绘制，`activeCount` 为当前存活流星数，`acceptedCount`/`rejectedCount` 用于判断随机辐射点和地平线过滤造成的损失。该诊断只读取本地运行状态，不联网。

导入脚本前，先把文件发送到设备可读路径，再调用导入命令：

```bash
hdc -t <设备ID> file send ./example.ssc /data/local/tmp/example.ssc
node scripts/stellarium-cli.mjs --device <设备ID> --command importScript \
  --payload /data/local/tmp/example.ssc --json
```

## 机器可读目录

命令桥提供统一目录、单命令 schema 和当前状态查询：

```bash
node scripts/stellarium-cli.mjs --list --json
node scripts/stellarium-cli.mjs --describe getWutTargets --json
node scripts/stellarium-cli.mjs --command getCommandStatus --payload getWutTargets --json
```

目录中的每项包含命令名、中文分类、是否修改状态、是否需要确认、离线属性、payload 编码和示例。所有新命令都必须登记到 `src/StelOhosCommandCatalog.hpp`，可在改动后执行：

```bash
node scripts/check-ohos-command-catalog.mjs
```

这个检查会比较 C++ 分发器中的命令和目录，避免新增功能无法被 CLI、AI 或应用内命令面板发现。

## 多光谱巡天

多光谱入口使用真实 HiPS 巡天图层，不对可见光星图做伪彩染色。目录查询不会联网；只有明确打开数据集时才请求该数据集的 `properties` 与当前视场瓦片。当前首批目录为 `rass-xray`（RASS X 射线）、`galex-nuv`（GALEX NUV 紫外）和 `2mass-color`（2MASS J/H/K 近红外合成）：

```bash
node scripts/stellarium-cli.mjs --command listSpectralDatasets --json
node scripts/stellarium-cli.mjs --command getSpectralState --json
node scripts/stellarium-cli.mjs --command setSpectralView --payload-json '{"id":"rass-xray","enabled":true}' --json
node scripts/stellarium-cli.mjs --command closeSpectralView --json
```

`setSpectralView` 只负责显式切换当前图层；`closeSpectralView` 隐藏图层但保留进程内缓存。退出时不会把这些远程数据源写入普通 HiPS 自动恢复列表，因此不会因曾经查看过多光谱而在下次启动时静默联网。离线包导入、镜像源和 FITS 科学分析仍是后续阶段。

## 目录筛选

`listObjects` 可对分类目录在原生分页前筛选。其 payload 为 `模块ID|每页数量|偏移量|可见度|观测方式`，最后两段可省略并默认不过滤：

```bash
node scripts/stellarium-cli.mjs --command listObjects --payload 'NebulaMgr|60|0|above|binocular' --json
node scripts/stellarium-cli.mjs --command listObjects --payload 'NebulaMgr|60|0|good|naked' --json
```

- `可见度`：`all`（不限）、`above`（高度不低于 0 度）、`good`（高度不低于 20 度）。
- `观测方式`：`all`（不限）、`naked`（消光后视星等不高于 6）、`binocular`（不高于 10）、`telescope`（不加星等上限）。
- 返回的每个结果同时含有 `altitudes`、`magnitudes` 与 `visibleNow`，均基于当前本地观测位置和模拟时间计算；不会访问网络或读取设备标识。

浏览分类还提供两个统一目录：`ArtificialObjects` 合并太阳系人工航天器和卫星插件的离线目录；`NebulaMgr:200` 表示全部星云相关深空类型。两者都支持相同的分页和可见性筛选参数，虚拟人造天体目录中的卫星仍可通过 `searchObject` 的 `catalog|ArtificialObjects|<ID>` 选中。

`getStarCount` 返回 `counts.visible`（当前视场内恒星数）、`counts.catalogTotal`（已加载星表的真实条目总数）和 `counts.named`（按稳定天体 ID 去重后的可检索命名恒星数）。这三个数字用途不同，不能互相替代；`getStarCountFull` 还会返回已加载星表级别数和 `catalogReady`。

## 卫星目录

`getSatellites` 查询内置卫星目录，不会触发 TLE 下载。payload 为 `分组|搜索词|最多返回条数`；三段都可留空，条数默认 40、最大 100：

```bash
node scripts/stellarium-cli.mjs --command getSatellites --payload 'stations|ISS|20' --json
node scripts/stellarium-cli.mjs --command getSatellites --payload '||40' --json
```

卫星面板支持 `openUiPanel satellites`、`setSatellitePanelGroup <group-id>`（空字符串取消筛选）、`setSatellitePanelScroll <非负vp>` 和 `getSatellitePanelState`。设置命令的 accepted 只是受理；用状态查询确认实际分组、匹配结果、加载状态、滚动偏移及轨道线开关。`setSatellitesFlag orbitLines:1/0` 同步现有 ArkUI，开启后自动预览选中的有效卫星，不修改保存的单星轨道设置。`getSatellites` 返回查询 `elapsedMs` 和选中卫星的 `selectedOrbit`（实际采样点数、绘制计数、保存设置与临时预览）。详细语义与验证见 `SATELLITE.md`。

`previewSatellitePassCard` 不经系统通知或真实过境窗口，直接在应用内弹出过境提醒样例卡：若 1 小时内有真实过境事件则使用真实事件，否则构造 4 分 35 秒后的天宫样例（`-preview`，持续 6 分钟）。用于验证 3D 卡片显示、动画、稍后再看/星图追踪以及落地后的选中与轨道状态；返回 `accepted` 只表示已受理，需以界面/日志为准。卫星过境通知、应用内浮窗与日历选中落地会无条件发送幂等 `orbitLines=1`（不依赖冷启动尚未同步的 UI store 值），并提示隐藏/未找到卫星，详见 `specs/SATELLITE.md` 与 `specs/ASTRONOMY-CALENDAR.md`。

选中卫星的详情和过境预测使用同一套本地卫星数据。`getSatelliteDetail` 返回卫星身份、发射资料、当前轨道参数和未来过境；`getSatellitePasses` 只计算超过指定地平高度的过境，不下载 TLE：

```bash
node scripts/stellarium-cli.mjs --command getSatelliteDetail --payload '25544' --json
node scripts/stellarium-cli.mjs --command getSatellitePasses \
  --payload-json '{"id":"25544","hours":24,"limit":5,"minElevation":10,"visibleOnly":true}' --json
```

两条命令都支持 `id`、`hours`（1–168 小时）、`limit`（1–32）和 `minElevation`（−5–89°）。`getSatelliteDetail` 默认计算 48 小时并返回最多 8 条过境，另含 `nextPass` 和 `nextVisiblePass`；`getSatellitePasses` 默认计算 24 小时并返回 `satellitePasses`。每条过境包含出现、最高点、消失时间（本地时间与 UTC）、三处方位角、最大高度、最大星等、可见性、TLE 历元及 `offline/source` 字段。

卫星来源和更新策略也通过 CLI 管理。`getSatelliteSources` 只读取配置，不触发下载；每个来源返回 `url`、`scheme`、`local`、`network`、`valid` 和 `addNew`。`setSatelliteSources` 接受 JSON 数组或 `{"sources":[{"url":"...","addNew":true}]}`，仅允许 `file://`、`http://` 和 `https://`，会拒绝无效、重复或带用户信息的 URL。传入 `{"sources":[]}` 可以清空来源：

```bash
node scripts/stellarium-cli.mjs --command getSatelliteSources --json
node scripts/stellarium-cli.mjs --command setSatelliteSources \
  --payload-json '{"sources":[{"url":"https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=CSV","addNew":true}]}' --json
node scripts/stellarium-cli.mjs --command setSatelliteUpdateSetting \
  --payload-json '{"autoAddEnabled":true,"autoRemoveEnabled":false,"updateFrequencyHours":72}' --json
```

`importSatelliteTle` 只读取设备上的本地 TLE/CSV 文件，不访问网络；`refreshSatelliteCatalog` 在 HarmonyOS 离线包中始终返回失败和明确原因，避免把保存的远程 URL 误当成可用网络。导入示例：

```bash
node scripts/stellarium-cli.mjs --command importSatelliteTle \
  --payload-json '{"paths":["/data/local/tmp/stations.tle"]}' --json
```

发射日期严格区分精度：当前内置 TLE/COSPAR 数据通常只能提供发射年份，详情会显示年份，不会把 TLE 历元或目录更新时间冒充完整发射日期。精确日期、运营方、运载火箭、任务和载荷字段只有在离线富化目录提供时才出现。

返回内容含内置目录的更新时间、TLE 过期数量、当前观测位置是否为地球、模拟日期是否在目录有效范围及精确 NORAD 编号。应用界面选中卫星也通过 `object|Satellite|NORAD编号` 精确定位，不按名称猜测。

## 望远镜控制

当前鸿蒙包提供轻量望远镜控制桥，不等同于源码完整 `TelescopeControl` 插件。设备配置使用原生配置层持久化，ArkUI 和 CLI 共用同一份 1–9 号设备槽。支持明确标注的离线模拟设备和 LX200 TCP 设备；读取、保存、删除和选择配置都不会建立连接：

```bash
node scripts/stellarium-cli.mjs --command getTelescopeProfiles --json
node scripts/stellarium-cli.mjs --command saveTelescopeProfile --payload-json \
  '{"slot":1,"name":"Observatory LX200","protocol":"lx200_tcp","deviceModel":"Meade LX200 (compatible)","host":"192.168.1.80","port":4030,"equinox":"J2000","commandDelayMs":0,"circles":[1,2,4]}' --json
node scripts/stellarium-cli.mjs --command selectTelescopeProfile --payload '1' --json
node scripts/stellarium-cli.mjs --command getTelescopeControl --payload-json '{"slot":1}' --json
```

不接真实硬件时，可创建离线模拟设备验证控制、脚本和 CLI 链路。模拟器不会建立 socket，也不会控制真实赤道仪：

```bash
node scripts/stellarium-cli.mjs --command saveTelescopeProfile --payload-json \
  '{"slot":9,"name":"Offline simulator","protocol":"simulated","deviceModel":"Offline LX200 Simulator","host":"","port":0,"equinox":"J2000","commandDelayMs":0,"circles":[1,2,4]}' --json
```

用户主动测试连接、转向、同步或中止时才创建短连接，操作后立即断开。连接测试会发送只读的 LX200 `:GR#` 赤经探针，只有返回合法坐标格式才标记设备可用，避免把无关 TCP 服务误判为望远镜。支持选中天体和屏幕中心两种目标来源：

```bash
node scripts/stellarium-cli.mjs --command testTelescopeConnection --payload-json '{"slot":1}' --json
node scripts/stellarium-cli.mjs --command telescopeLx200GotoSelected \
  --payload-json '{"slot":1,"targetSource":"selected"}' --json
node scripts/stellarium-cli.mjs --command telescopeLx200SyncSelected \
  --payload-json '{"slot":1,"targetSource":"screen_center"}' --json
node scripts/stellarium-cli.mjs --command telescopeLx200Abort --payload-json '{"slot":1}' --json
node scripts/stellarium-cli.mjs --command getTelescopePosition --payload-json '{"slot":1}' --json
node scripts/stellarium-cli.mjs --command centerScreenOnTelescope --payload-json '{"slot":1}' --json
node scripts/stellarium-cli.mjs --command openUiPanel --payload telescope --json
node scripts/stellarium-cli.mjs --command setTelescopeLivePosition --payload on --json
node scripts/stellarium-cli.mjs --command setTelescopeLivePosition --payload off --json
```

兼容旧的 `host|port` 参数，但新功能应使用设备槽。真实连接只允许回环、RFC1918 IPv4、链路本地地址和 IPv6 ULA；公网 IP、主机名和未分类地址在创建 socket 前拒绝。连接状态区分未测试、可用和不可用，错误响应不会再显示为发送成功。`getTelescopePosition` 使用 LX200 `:GR`/`:GD` 按需读取位置，`centerScreenOnTelescope` 读取后平滑居中星图。“实时位置”默认关闭；用户在面板点击“转向”成功后会自动开启，也可通过开关或 CLI 单独控制。它仅在应用前台且望远镜面板可见时约每秒读取一次，面板关闭或应用转入后台会立即停止。星图使用 J2000 投影绘制望远镜十字标记、配置视场圈和屏外方向指示；离线模拟器按球面路径平滑转向，真实设备只按回传坐标移动。当前可选真实设备型号仅来自原版 `device_models.json` 中使用 LX200 协议的五项。串口 LX200、NexStar、INDI、ASCOM 和 RTS2 尚未移植。

## 批量与结构化调用

简单命令仍使用字符串 payload；需要对象或数组的命令使用 `--payload-json`：

```bash
node scripts/stellarium-cli.mjs --command getWutTargets \
  --payload-json '{"category":"planets","minAltitude":20}' --json
```

批量文件按顺序执行，单项失败不会阻止后续项：

```json
[
  {"command":"setFOV","payload":"45"},
  {"command":"getTimeInfo"},
  {"command":"getSelectedObjectInfo"}
]
```

```bash
node scripts/stellarium-cli.mjs --batch commands.json --json
```

交互模式使用 JSONL，适合 AI Agent 或脚本保持一个本地控制会话：

```bash
node scripts/stellarium-cli.mjs --interactive
{"command":"searchObject","payload":"M31"}
{"command":"getSelectedObjectInfo"}
exit
```

ArkUI 菜单也使用同一个本地 Want 通道，可直接打开、返回或关闭，无需模拟点击 Dock：

```bash
node scripts/stellarium-cli.mjs --command openUiPanel --payload time
node scripts/stellarium-cli.mjs --command openUiPanel --payload astro
node scripts/stellarium-cli.mjs --command openUiPanel --payload dataHub
node scripts/stellarium-cli.mjs --command openUiPanel --payload settingsInformation
node scripts/stellarium-cli.mjs --command openUiPanel --payload settingsTime
node scripts/stellarium-cli.mjs --command openUiPanel --payload settingsPrivacy
node scripts/stellarium-cli.mjs --command openUiPanel --payload settingsPlugins
node scripts/stellarium-cli.mjs --command backUiPanel
node scripts/stellarium-cli.mjs --command closeUiPanel
```

陀螺仪可通过 ArkUI CLI 直接控制，便于真机姿态和性能回归，不需要模拟点击：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command setGyroscopeEnabled --payload 1 --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setGyroscopeEnabled --payload 0 --json
```

`openUiPanel` 只接受应用内已登记的面板名；这些命令不进入 Stellarium C++ 命令目录，不监听端口，也不产生联网行为。开发测试面板可用 `openUiPanel devTools` 打开，仅在 `DEV_TOOLS_ENABLED` 为真的开发构建中可用；正式发布用 `-DisableDevTools`（Windows）或 `OHOS_DEV_TOOLS=0`（bash）隐藏入口并拒绝该面板名。

`settingsInformation`、`settingsTime` 是设置子页语义入口，复用 `selectConfigTab` 的正常转场；不需要寻找标签坐标。打开后可用 `setInformationSetting`、`setDateFormat`、`setTimeFormat`、`setTimeSetting` 修改选项，以对应查询命令确认结果。`accepted` 仍只代表路由请求已接收，截图/布局树用于确认子页实际呈现，不能把该回执当成动画已完成。

`settingsPrivacy` 打开设备与隐私子页，复用 `selectConfigTab(-1)`；不会撤回或授予同意，隐私决定仍由用户操作。隐私尚未同意时，普通 CLI 不得绕过启动门禁进入 Qt。`settingsPlugins` 打开设置「插件管理」子页（`configTab 6`），供插件中心路由与卡片状态回归，不触达任何网络能力。

插件入口也可以通过同一条本机 UI 命令回归：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command openPluginFeature --payload ObjectVisibility --json
node scripts/stellarium-cli.mjs --device <设备ID> --command openPluginFeature --payload SkyCultureMaker --json
node scripts/stellarium-cli.mjs --device <设备ID> --command openUiPanel --payload skyCultureMaker --json
node scripts/stellarium-cli.mjs --device <设备ID> --command setSkyCultureMakerTab --payload 1 --json
```

`openPluginFeature` 与插件管理卡片共用 `pluginFeatureRoute`；控制型插件、目录型插件和宿主型插件会进入对应页面，未移植或离线禁用的模块只显示状态提示，不会猜测性跳转。

### 星空文化制作器

星空文化制作器与桌面插件共用 Stellarium 标准 `index.json`、`description.md` 和 `illustrations/` 结构。草稿和图片只保存在应用沙箱，不访问网络。`setSkyCultureMakerTab` 的 `0/1/2` 分别对应概况、星座、校验与导出。

```bash
node scripts/stellarium-cli.mjs --command getSkyCultureMakerDraft --json
node scripts/stellarium-cli.mjs --command saveSkyCultureMakerDraft --payload-json \
  '{"id":"custom_example","name":"示例星空文化","author":"原作者或贡献者","license":"CC BY 4.0","region":"Eastern Asia","classification":["traditional"],"native_lang":"zh_CN","constellations":[]}' --json
node scripts/stellarium-cli.mjs --command addSkyCultureMakerConstellation --payload-json \
  '{"id":"example","english":"Example","native":"示例"}' --json
node scripts/stellarium-cli.mjs --command addSkyCultureMakerLine --payload-json \
  '{"constellationId":"example","hips":[32349,30438]}' --json
node scripts/stellarium-cli.mjs --command importSkyCultureMakerArtwork --payload-json \
  '{"constellationId":"example","sourcePath":"/data/storage/el2/base/files/imports/example.png"}' --json
node scripts/stellarium-cli.mjs --command setSkyCultureMakerArtworkAnchor --payload-json \
  '{"constellationId":"example","anchorIndex":0,"x":120,"y":80,"hip":32349}' --json
node scripts/stellarium-cli.mjs --command validateSkyCultureMakerDraft --json
node scripts/stellarium-cli.mjs --command exportSkyCultureMaker --json
```

`setSkyCultureMakerArtworkAnchor` 必须设置 `0–2` 三个锚点。自动化可显式传 `hip`；触摸界面和交互式 CLI 也可省略 `hip`，改用星图当前选中的 HIP 恒星。导入 ZIP 会恢复可编辑草稿及其引用图片；导出前会检查元数据、年代、唯一 ID、折线、已安装 HIP 星表、图片文件和三点锚定。

## 普通用户入口

## 儒略日时间控制

`setJulianDate` 明确要求时间标度，避免把修正儒略日当作完整儒略日。该命令只修改本地模拟时间，并将时间速率暂停：

```bash
node scripts/stellarium-cli.mjs --command setJulianDate --payload 'jd|2451545.00000'
node scripts/stellarium-cli.mjs --command setJulianDate --payload 'mjd|51544.50000'
```

两种输入表示同一时刻，`MJD = JD - 2400000.5`。`getSimulationTime` 返回 `jd`、`mjd`、`calendarSystem`、`isTimeNow`（`StelCore::getIsTimeNow()` 原始值，容差 1 秒）及 `isRealtime`（观测列表实际使用的核心判据：与系统 JD 相差 <60 秒且 `getRealTimeSpeed()` 为真，即 1× 时间速率；1 秒容差会被 OHOS 渲染循环的固定启动偏移误判）。当 JD 小于 `2299161.0` 时，日期面板按儒略历提示，否则按格里历提示。

`stellarium-cli.mjs` 是开发机和自动化使用的本地 CLI；应用不监听 HTTP 端口、不开放公网控制，也不把 `hdc` 当作普通用户权限。应用抽屉中已增加“命令”入口，直接读取同一目录并执行同一命令桥，支持筛选、payload、JSON 结果和高风险命令确认。这样普通用户、AI 和 ArkUI 点击操作最终走同一套命令实现，不会产生三套行为。

脚本和插件也通过同一命令总线调用：脚本使用 `playScript`/`stopScript`/`setScriptRate`；插件清单使用 `getPluginList`，当前进程载入使用 `loadPlugin`/`unloadPlugin`。内置插件统一随应用启动载入，旧客户端仍可调用 `setPluginLoadAtStartup`（例如 `Satellites|1`）但该命令只保留兼容性，不再允许 `|0` 关闭内置插件；各插件功能则使用自己的命令。三类状态不得混用。未备案版本保持离线，网络更新和外部设备命令必须继续受目录权限标记约束。

### sendKey 键盘阶段扩展（2026-10-25）

`sendKey` 已在原生命令目录登记，名称与原有键名/修饰键保持不变。旧 payload `CTRL+N`、`LEFT` 等仍在一次调用中发送 KeyPress + KeyRelease，返回 `ok/key/accepted`。可选新 payload 为 `LEFT|down`、`LEFT|up`、`CTRL+UP|down`、`CTRL+UP|up`：down 仅按下，up 仅释放；重复 down 不再次触发动作，未按下的 up 不分发。原生按键码保存初始修饰键，释放仍使用初始值。调用者必须为每次 down 配对 up，并在失焦/进入后台时释放所有持有键。

阶段命令从 ArkUI/CLI 线程进入有序无缓存队列，立即返回 `{"ok":true,"queued":true}`，仅表示入队，不表示动作接受或画面已变化；不要轮询同一个阶段 payload。Qt 线程直接执行时返回 `ok/key/phase/accepted`，重复 down 另有 `duplicate=true`。未知阶段或多余字段在执行端返回 `usage: key or key|down or key|up`；异步 queued 回包不承诺键名有效。`getNavigationSettings` 的 `moveKeys/zoomKeys` 控制原生导航，动作绑定仍优先执行；关闭这些开关会停止相应持续移动。验收读取视角/FOV，并在 finally/测试收尾释放按键。示例：`--command sendKey --payload 'LEFT|down'`，经过渲染帧后查询视角，最后 `--command sendKey --payload 'LEFT|up'`。这不等同于向 ArkUI 输入框输入字符；输入框 N/Delete 回归使用实体键盘或 uinput，见 `testing/KEYBOARD-ROUTING-2026-10-25.md`。

`getPluginList` 的每个条目还返回原版 `StelPluginInfo` 的 `description`、`authors`、`contact`、`version`、`license`、`acknowledgements`、`hasPreviewImage` 和 `source`。`getLandscapeList` 的每个条目返回 `landscape.ini` 中的 `author`、`description`、`source`、地点/星球/时区字段；`getLandscapeInfo` 返回当前地景的完整说明。`getScriptList` 的 `items` 仍是旧的 `.ssc` 文件名数组，同时新增 `details` 数组，逐项返回 `Name`、`Author`、`License`、`Version`、`Description`、`Shortcut` 和来源路径，旧 CLI 无需改动即可继续使用。

导入脚本使用系统文档选择器，应用只接受 `.ssc` 文件并复制到应用沙箱中的用户脚本目录，完成后立即刷新脚本列表。CLI 或自动化流程也可以调用：

```bash
node scripts/stellarium-cli.mjs --device <设备ID> --command importScript \
  --payload /data/local/tmp/example.ssc --json
```

`importScript` 只复制脚本，不执行脚本；同名文件和超过 2 MiB 的文件会被拒绝。鸿蒙版本的插件随 HAP 静态编译，`loadPlugin` 只负责当前进程内即时初始化已随包发布的插件，不支持从文件管理器安装任意 `.so` 插件。这样可以保持签名、权限和离线边界可审计。

设备端响应通过带序号的 `responseChunk` 日志分片传输，CLI 会自动重组完整 JSON；因此 `getScriptList`、`getPluginList` 等长查询不再因为 `hilog` 单行长度而出现“无法解析设备响应”。`pauseScript` 和 `resumeScript` 在 Qt 6 原生脚本引擎下会明确返回 `ok=false`、`supported=false`，不能把不支持的操作报告为成功。

CLI 的 `importScript` 只适用于应用进程可读取的路径。普通应用通常不能读取开发机通过 `hdc file send` 放入的 `/data/local/tmp`，所以开发机传文件与应用导入不是同一步；用户端请使用脚本面板的 HarmonyOS 系统文档选择器。插件仍不能通过文件管理器导入任意 native 二进制。

## 官方依据

鸿蒙官方 `aa` 工具支持显式启动 Ability 以及 `--ps <key> <value>` 字符串 Want 参数；官方 Want 文档将 `parameters` 定义为应用间传递自定义键值的载体。当前实现使用这些参数，不注册自定义 URI，不新增网络端口。

官方开发建议还包括：

- 使用 `aa start -W -b <包名> -a <Ability>` 测量 Ability 从启动请求到首帧或前台的耗时，适合定位“正在唤醒星空”或启动卡顿。
- 使用 `aa force-stop <包名>` 清理上一次进程状态，再执行冷启动测试；不要用强制停止代替正常生命周期测试。
- 使用 `hdc shell hilog` 查看系统日志，按请求 ID、包名和日志标签过滤，避免把完整日志流直接回传到主机造成丢行。
- 使用官方 `uitest` 命令进行界面级自动化：`screenCap` 截图、`dumpLayout` 获取控件树、`uiInput click/swipe/drag/keyEvent` 注入触摸和键鼠事件。

例如，启动耗时和界面检查可以这样执行：

```bash
hdc -t 7LZBB26323200303 shell aa start -W -b com.joinother.skyinstrument -a QAbility
hdc -t 7LZBB26323200303 shell uitest screenCap -p /data/local/tmp/skyinstrument.png
hdc -t 7LZBB26323200303 shell uitest dumpLayout -b com.joinother.skyinstrument -p /data/local/tmp/skyinstrument-layout.json
hdc -t 7LZBB26323200303 shell uitest uiInput keyEvent 2050
```

上述 `uitest` 命令属于设备端调试工具，不是应用运行时能力；正式包不会因此增加端口或网络权限。官方文档：[`aa工具`](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/aa-tool)、[`SDK命令行工具简介`](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/command-line-tools-overview)、[`UI测试`](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/uitest-guidelines)。

> 包名解析：`stellarium-cli.mjs` 的默认包名取跟踪真源 `harmonyos/AppScope/app.json5` 的发布身份
> （`com.joinother.skyinstrument`）。本机调试签名若用其它包名，请显式 `--bundle <包名>` 或设环境变量
> `STELLARIUM_BUNDLE`；`scripts/build-ohos-hap-windows.ps1 -Install` 会打印并从 `pack.info` 读取它实际安装的
> 包名，不写死任何签名身份。

## 限制

- CLI 需要已连接、已授权的 `hdc` 设备和可调试安装包。
- 结果通过日志回传，超大结果可能受系统日志单行长度限制；查询类命令建议按范围或数量参数分批调用。
- `getDeepSkyImageStatus` 默认检查重点图片；传入 `--payload 'all|偏移|数量'` 分页列出已复制 PNG，单页数量最多 64。`onDisk` 只代表资源已复制，`textureReady` 才代表当前惰性纹理树已经取得可绑定纹理；`textureLoading` 表示正在后台读取，`textureNotStarted` 表示尚未开始绑定。没有进入当前视场的图片可能保持未实例化，不应据此判定资源缺失。
- `getConstellationArtStatus` 接受星座缩写或名称（例如 `Ori`），也可传 `all`；返回艺术文件是否落盘、纹理是否未启动/加载中/可绑定/失败，以及当前视口相交和有效亮度，用于区分资源、解码与绘制问题。
- 模型诊断另含 `modelSpanDegrees/modelZoomOpacity/modelYawDegrees/modelPitchDegrees/modelRollDegrees`、`centerArrivalActive`、`emphasized`；`modelCenterAzimuth/modelCenterAltitude` 为无折射模型锚点方向，使用与 `moveToAltAz` 相同的坐标约定。`probeSelectAt/selectAt` 候选的 `modelHit` 表示可见模型三角网格命中。测试触摸时用 `getUiLayout` 的 ArkUI 画布尺寸，不能把物理屏幕像素直接当 vp，否则候选容差不同。
- `getFPS` 返回真实帧间隔 `frameTimeMs`、当前帧绘制 `renderTimeMs`，以及非重叠 120 帧窗口的 `windowFps/frameTimeP50Ms/frameTimeP95Ms/windowSamples/windowSequence/pendingSamples`。窗口尚未攒满时不能把 0 当实际帧率；停留与连续交互需分别测试。
- `getNebulaFlags.drawing` 提供上一绘制帧的 `visited/eligible/projected/maxMagHints/maxMagLabels/layerOpacity`；`hints/labels/outlines` 各含候选数、避让接受数、实际绘制数与 `alphaSum/alphaMax`。淡出期间 drawn 可能暂时大于 accepted，轮廓不参与矩形避让。
- `getNebulaFlags.skyLabelGroups` 返回同一原生帧中各标签组的 `group/candidates/accepted/visible`；visible 以实际 alpha >0.05 统计，包含恒星、星座、深空、卫星及当前行星名称。此接口只读，不触发下载。跨组按绘制顺序占位，选中对象可例外；不可把 accepted 理解成全局亮度最优解。
- `setSkyCultureVisualSetting constellationArt3d|1/0` 持久化切换本地星座模型预览；`getSkyCultureVisualSettings` 回读 `constellationArt3d`。`getConstellationArtStatus` 的 `modelReady/modelVertices/modelTriangles/renderMode/renderReady/presentationWeight` 描述几何与实际模式；原 `ready/state/loadingCount` 仍只表示插画纹理，不代表模型加载状态。缺少模型或其他文化回退插画，模型随包离线提供。
- 连续视图命令（如 `dragView`、`zoomBy`）返回“已入队”，不等待逐帧完成。
- 这是开发者控制通道，不是面向普通用户的应用内命令行界面；Release 包也不会因此监听网络端口。

## 选中天体的实时详情

卫星传播诊断：`getSelectedObjectInfo` 返回 `orbitValid`、`propagationStatus`、`tleAgeDays`、`tleOutdated`、`sgp4Error`、`displayed`（选中卫星是否在星图中显示，与 `getSatellites.selectedOrbit.displayed` 同源；false 时无标记与轨道）。失效轨道不提供当前坐标/距离，不绘制星图标记，仍可通过目录选择查看资料。居中或开启跟踪返回 `errorCode=invalid_orbit`；`getSatelliteDetail/getSatellitePasses` 的 `dataStatus` 区分 `invalid_orbit/stale/local`。包更新时间不是单条 TLE 历元，详见 `SATELLITE-PROPAGATION-AUDIT.md`。

跨天体距离统一契约：`getSelectedObjectInfo` 的 `distance` 是展示字符串，`distanceCompact` 为省略误差的摘要；数值读取 `distanceValue` 并同时读取 `distanceUnit`，跨单位比较使用 `distanceLightYears`。可用时另含 `distanceErrorLightYears`、`distanceMethod`。`getDistanceInfo` 保留数值 `distance`，单位不再一律视为 AU，格式化值为 `distanceText`。无可靠数据不返回伪造的 0；状态还包括 `catalog`、`estimated`、`low_confidence`、`redshift_only`、`unsupported_unit`。类星体红移不直接当作距离。完整映射见 `OBJECT-DISTANCE-AUDIT.md`。

`setObjectDetailTab` 参数 `0/1/2/3` 分别进入观测、坐标、资料、操作；需要已有选中对象，不改变星图视角。若当前为观测极简卡，命令会先展开详情卡再切换页签（便于无线读屏与资料页天空文化区验证）。返回 accepted 仅为入队确认，需检查后续详情或实际布局确认完成。

人造卫星的 `distance` 为按公里显示的观测者斜距，与补充资料的 `range` 一致；`distanceKm` 为未格式化数值，`distanceReference=observer`，不能当作离地高度。`distanceStatus` 为 `computed`、`unavailable` 或 `invalid_orbit`；后两者不返回伪造的距离。这个状态说明当前是否有可用计算值，不是 TLE 时效或测量精度评级，计算仍依赖本地轨道数据、模拟时间与观测位置。自然卫星（月球等）不走人造卫星字段映射，保留太阳系 AU 距离。

`getSelectedObjectInfo` 的轻量响应包含实时坐标及 `liveDetailFields`；`getSelectedObjectInfo details` 才返回完整 `detailFields`。字段的 `live: true` 表示应由下一份实时快照替换，消失的动态字段不得继续显示旧值。轨道光照、月面、卫星斜距/速率/星下点等走该通道；说明、目录编号、TLE 保持首次资料加载，不在心跳里重复分发。过境预测仍需显式请求 `getSatellitePasses`，不再阻塞坐标刷新。

UI 空闲时按 180ms 周期尝试更新；桥接未返回或用户拖动星图时跳过，不承诺每帧都采样。数字显示仍遵守原精度，所以静态字段、暂停时间，以及在该精度下尚未改变的值不会跳动。`scripts/test-ohos-detail-live.py` 通过 CLI 驱动时间与选星、读取实际 UI 文本，核验坐标页、资料方块和卫星补充字段；最后恢复时间速率与选择。

## 拼接相机与离线纹理探针

- `openUiPanel mosaicCamera/nebulaTextures` 可直接打开对应 ArkTS 面板；`openPluginFeature MosaicCamera/NebulaTextures` 保持插件入口兼容。
- `getMosaicCamera` 中 visible/enabled 均为布尔值；`setMosaicCamera` 支持相机名、显隐、赤经赤纬、旋转及位置操作。没有选中对象时 setToSelected 返回错误，而不是静默成功。
- `getNebulaTextureStatus` 中 imageDecodeCount 为本进程文件校验解码次数，layerRebuildCount 为自定义图层成功重建次数。ready 仍仅表示文件和映射校验通过，不等于 GPU 纹理就绪；layerLoaded 仅表示图层已注册。
- 连续调用状态、显隐和冲突避让不得增加以上两项计数；显式 refreshNebulaTextures 重建一次，未改动文件复用校验缓存。文件大小/修改时间变化自动重新校验。
- `importNebulaTexture` 仅接受应用能读取的路径；/data/local/tmp 不能当成应用沙箱内的可读路径。GUI 通过系统选择器授权后复制到临时目录，再导入插件目录。原图按字节保存，不改变分辨率、质量或编码。
- 自定义列表不包含内置深空图库；离线当前视野映射为近似放置，精确放置需提供 corners 等坐标参数，不启用上传图片的在线板解。
- 回归：`python3 scripts/test-ohos-plugin-panels.py --device <设备> --output <报告.json>`。复制内置图片作为独立临时测试条目，最后删除该条目、恢复开关及当前相机；不删除或改写内置源图。

## 时间偏好与启动时间

- `getTimeSettings` 返回实际生效的日期/时间格式、格式化预览 `formattedTime`、观测地时区、启动模式/暂停、`todayTime`、`presetLocalTime` 和完整 ΔT 算法列表/自定义参数。
- `setDateFormat` 接受 `system_default/yyyymmdd/ddmmyyyy/mmddyyyy/wwyyyymmdd/wwddmmyyyy/wwmmddyyyy`；`setTimeFormat` 接受 `system_default/24h/12h`。立即影响原生和 ArkTS 星图时钟、时间面板；ISO 输入与机器字段保持稳定，不按显示格式解析。
- `setTimeSetting startupMode|actual/today/preset` 与 `startupStop|0/1` 自动保存，通常下次启动生效，不移动当前模拟时间。
- `todayTime|HH:mm[:ss]`：设备当天日期、观测地时区下的指定钟点。`presetLocal|YYYY-MM-DDTHH:mm:ss`：固定的观测地本地日期与时刻，不带 UTC 后缀。
- `presetCurrent|1` 把当前星图模拟时刻按观测地时区保存，并选中 preset 模式（与原版“使用当前时间”一致）；不能把 UTC JD 直接写成上游本地预设 JD。
- `applyStartup|1` 明确将已保存的启动来源立即应用到当前模拟，并按启动暂停设置恢复 0 或 1 倍时间流速；不使用尚未保存的输入框内容。
- `deltaT|算法键` 即时应用。`deltaCustom|基准年,ndot,a,b,c` 编辑并保存自定义公式参数（有限数值，绝对值不超过 1e6）；仅选中 Custom 时用于计算。ΔT 秒数 = a+b·u+c·u²，u=(年份−基准年)/100。
- 写入后返回权威设置快照并同步 ArkTS；错误输入不改变已保存设置。`getState`/`getSimulationTime` 同时返回 `formattedTime`，保持全量与轻量刷新一致，原始 `timeText`/`jd` 不变。
- 真机回归：`python3 scripts/test-ohos-time-settings.py --device <设备> --restart --output <报告.json>`，测试结束恢复原始时间偏好和模拟时刻/流速。

## 角度显示格式（2026-10-30）

- `setDecimalDegrees coords|other`：`coords`/`other` 均为 `0/1` 或 `false/true`。分别对应 `StelApp.flagUseDecDegreesCoords` 与 `flagUseDecDegreesOther`；坐标（RA/Dec、Alt/Az、时角、黄道/银河/超银河）与其它角度值（黄赤交角、视差角、自行、角直径、距角等）可独立使用十进制度。命令立即生效并写入 `gui/flag_use_decimal_degrees_coords` / `..._other`，回包返回两个实际值。
- `getState` 同时返回 `decimalDegreesCoords` / `decimalDegreesOther`，ArkUI 设置面板“更多功能 → 设置 → 附加”用它们显示当前状态。
- 兼容旧配置 `gui/flag_show_decimal_degrees`：首次启动时两个新键都继承旧值。

# 天文计算动效操作补充（2026-09-06）

`openUiPanel astro` 后使用 `setAstroGroup 0..2`、`setAstroTab 0..9`；今晚筛选使用 `setAstroFilter`（如 `period|morning`）。打开面板默认进 Hub（`getAstroPanelState` 的 `page` 为 `hub`），只刷新轻量上下文；`setAstroGroup` 只定位 Hub 分区、不加载任何工具数据；`setAstroTab` 直接进入对应工具页（`page` 为工具 id）并触发该工具加载。`setAstroEclipseMode 0..2` 进入「食凌现象」工具页并切换日食/月食/行星凌日（0/1/2）模式，触发该模式加载或命中缓存；工具页的预测条件（预测范围、开始日期、食的类型、本地可见性）统一收进「筛选选项」弹窗（`astro-eclipse-options-open` → `astro-eclipse-options-sheet`，取消/确认按钮 id 为 `astro-eclipse-options-cancel` / `astro-eclipse-options-confirm`）。统一入口 `openOccultationDetail selected|first|next|prev|<occl事件ID>` 打开日月食/行星凌日/卫星/预报统一事件详情页（按统一事件 ID `detailEventId` 维护；天象日历同款头图/正文/成因简析/安全提示），`closeOccultationDetail` 返回列表；详情自动懒加载食域地图，日食用 `getSolarEclipseMap {jd}`（`fieldEncoding: "bessel-basis-v1"` 与 73×15 预旋转 Bessel 时间基 `besselSamples`；客户端连续食分场自适应等值线：1° 种子网格只定拓扑，二分吸附零点 + 牛顿投影自适应细分 0.02/0.5 阈值边界，不再传输量化栅格），月食用 `getLunarEclipseMap {jd}`（5 个接触时刻月下点），`getAstroPanelState` 回读 `occultationDetailEventId/eclipseMapJd/eclipseMapLoading/eclipseMapReady/eclipseMapGridSize/eclipseMapError`（`eclipseMapGridSize` 在 Bessel 场下为时间基样本数，旧网格载荷下为网格字符数）。旧 `viewAstroEclipse`/`setAstroEclipseMap`/`setAstroEclipseDetail` 已移除；事件详情改走统一事件 ID，跳转改走 `gotoOccultationEvent`（见下文）。事件跳转规则保持不变：日食默认移动到最佳观测点并在 `local` 时留在当前观测点，月食与非地球视角不移动观测点；所有日月食/行星凌日/掩星预报/卫星凌掩/地图“模拟此地观测”统一走 `TimeTransitionController.animate()`：距离 >10 天先收缩到目标前 10 天再由原生高速率推进最后 10 天，3~10 天按实际天数原生高速率推进，<3 天逐帧缓动；到达事件时刻后保持暂停，选中并居中太阳/月亮（日食 FOV 4.5、月食 FOV 2.6）。`getAstroPanelState` 返回最近面板状态（含 `page`、`tab`、`group`、`eclipseMode` 及日月食进度字段），等待 `transitioning=false` 和目标 tab 一致才表示页面切换完成，不代表计算完成或动画帧率。`setAstroTab 7` 进入当前 `eclipseMode` 对应的模式。日月食/行星凌日/掩星 5 类预报/卫星凌日/食带与食况详情地图在原生天文工作线程连续全速计算（`AstroCalcWorker` 单活动槽 latest-wins，主线程只提交/读取原子进度/置原子取消，不再按 18/45 ms 分片并等待 100/80 ms 轮询节拍，结果一次性交付；旧分片路径仅在 `STELLARIUM_OHOS_ASTRO_WORKER=0` 回退）；其余曲线/星历/时序/月相/天象等长任务通过桥 `requestLongRunning` 多次轮询原生分片（返回 `pending/progress/totalSamples` 或 `totalDays`，工具页加载行显示进度，离开工具页或切换请求会发送 `{cancel:true}`）；CLI 对 `getEclipses`/`getPlanetaryTransits`/`getAstronomyCalendarEvents` 等长任务命令未显式传 `--timeout` 时默认等待 120000 ms（显式 `--timeout` 优先），QAbility 内置待处理轮询上限相应为 1200 次（约 96 s），不再在约 10 s 时提前返回 `command timeout/pending:true`；工具页内行星凌日 `loadPlanetaryTransits` 使用 `isCancelled` 与 1800 次轮询预算（同范围重复触发不会重启任务）；`getAlmanac` 实测为轻量单次调用。`getPlanetaryTransits` 结果项补充 `targetAngularDiameterArcsec/occulterAngularDiameterArcsec`（目标/遮掩体视直径，角秒）与 `skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg`（天球北起向东量的偏移/视运动位置角），供行星凌日列表卡片复用沉浸式飞掠示意图（`kind:'planetary-transit'`、目标太阳、与卫星/预报卡同款布局与状态徽章）。完整参数与边界见 `ASTRO-CALC-MOTION.md`。

## 掩凌事件统一 CLI（阶段 A，2026-12-16）

阶段 A 把现有日/月食（以及视图中统一适配的行星凌日）映射为 `OccultationEvent`；查询命令当前由 `getEclipses` 结果适配，不新增并行计算引擎。

- `getOccultationEvents`：payload 为 JSON，支持 `fromJd/toJd/kinds/observerPlanet/localVisibleOnly/limit`；`kinds` 接受 `solar-eclipse`/`solar`、`lunar-eclipse`/`lunar`（其他类型返回 `unsupportedKinds`）。回包 `{ok, kind, months, events, count}`，事件含 `id/kind/title/jdUtc/observerPlanet/localVisible/supportsLocalRecompute/legacyJd` 等。查询时间跨度对应原生分片范围上限 60 个月。
- `getOccultationEvent`：payload `{"eventId":"occl:..."}` 或 `{"jd":...}`，返回最近的单个统一事件（匹配容差 0.05 天）。
- `computeOccultationLocal`：payload `{"kind":"solar|lunar","jd":...,"lat":...,"lon":...}`（或给 `eventId`），转发 `getEclipseAtLocation` 并在回包加 `eventId/eventKind/localRecompute`。
- `getOccultationMapState`：回读 `stellariumOccultationMapState`，包含 `eventId/selectedEventId/kind/detailOpen/mapPhase`（`idle|loading|ready|error`）、`layers`（如 `partial-fill/deep-partial-fill/umbra-corridor/greatest`）、`gridSize`（Bessel 场下为时间基样本数，旧网格载荷下为网格字符数）、`centralPathPoints/subLunarPoints/eventCount/localVisibleOnly`。先打开天文计算日月食详情并等待地图加载再读取。
- `setOccultationFilter all|localVisible`：切换食凌现象列表的本地可见筛选；`getAstroPanelState` 的 `occultationFilteredEventCount/occultationLocalVisibleOnly` 可回读。
- `gotoOccultationEvent first|<jd>|occl事件ID[|local]`：统一事件跳转（覆盖日月食、行星凌日、卫星与预报事件，替代旧 `viewAstroEclipse`）；日食默认移动到最佳观测点，`local` 留本地，月食保持当前点。所有事件统一时间过渡：距离 >10 天先收缩到目标前 10 天再高速推进，3~10 天按实际天数推进，<3 天逐帧缓动，到达后暂停并选中目标。跳转后 `getObserverInfo` 与快捷面板标题同步显示「最佳观测点」。

## 掩凌事件 CLI（阶段 B/C，2026-12-16）

阶段 B 增加基于本地卫星目录/TLE 的卫星凌日/凌月走廊与任意站点本地重算；阶段 C 增加本地月掩星/小行星掩星预报导入、查询与站点重算。不新增网络端点：卫星事件复用现有卫星目录/来源与 `importSatelliteTle`，预报只读本地文件/本地内容；所有计算在设备内完成（`networkUsed:false`）。

**卫星凌日/凌月（原生命令，直接可用）：**

- `getSatelliteTransits`：JSON payload `{"satellites":["48274","25544"],"fromJd":...,"toJd":...,"lat":22.91,"lon":113.21,"travelRadiusKm":50,"targets":["sun","moon"],"minTargetAltitudeDeg":0,"limit":20,"minDiameterArcsec":0}`（兼容旧 `target:"all|sun|moon"` 单目标字段）。`targets` 支持 `sun/moon/mercury/venus/mars/jupiter/saturn`；不传 `satellites` 时默认扫描 25544/48274/20580；无 `fromJd` 用当前引擎时刻，扫描跨度上限 15 天。`travelRadiusKm` 为可见半径：按观测点到走廊中心线的最近距离过滤（`nearestDistanceKm` 即该中心线距离）；最近点/最近时刻用黄金分割细化（不再依赖几何采样网格），走廊中心线约每 30 s 采样一次并在约 21 个关键点求解南北界后插值，保证地图带形贴合地球曲率。传播优先使用已绑定有效 OEM（用户导入 OEM > 官方在线 OEM，CSS 48274/ISS 25544 等；事件或采样时刻由 `StationOemTrack::coversJd()` 覆盖时用五次 Hermite OEM，窗口外或其他卫星自动回退 TLE/SGP4），事件含 `propagationSource`（`oem|tle|hybrid`）、`oemAvailable/oemActive/oemSource/oemOriginator/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemPoints/oemSegments/oemUserImported` 与真实 `source`/`revision`；OEM 覆盖事件 `confidence:"high"`，跨边界混合 `medium`，纯 TLE 仍按 `high≤2d, medium≤7d, low≤14d, stale>14d`。响应另含 `satellites[]` 当前选中卫星的 OEM 可用/覆盖/有效期与 `confidenceAtNow`。事件本地情况在**观测点**计算：`maxJd/jd` 为观测点最近时刻，`separationDeg/transitRadiusDeg` 为卫星与目标中心最小角距及目标+卫星总视半径，`targetAltitudeDeg/targetAzimuthDeg/sunAltitudeDeg/satelliteAltitudeDeg/satelliteAzimuthDeg/satelliteRangeKm/satelliteSpeedKmS` 为观测点高度/方位/距离/速度；`skyOffsetPositionAngleDeg/skyTrackPositionAngleDeg` 为观测点天球切面上从目标指向卫星的偏移位置角与卫星相对目标视运动方向位置角（均从**天球北起向东量**，0–360°，`skyDirectionSource:"computed"`；便于示意图统一天球北向上、东向左绘制真实轨迹方向与偏移侧）；`durationSec` 为观测点实际见凌时长（近旁经过但未穿目标视面时为 0），`localVisible` 仅在观测点真正穿视面时为 true。搜索半径内未实际见凌的走廊近旁事件仍会返回（`durationSec:0`、`localVisible:false`），并给出 `bestPoint`（最近走廊中心线点）与 `nearestDistanceKm`。输出统一 `occl:satellite-<solar|lunar|planet>-transit:<target>:<NORAD>:<UTC秒>Z` 事件（行星目标目标段为 `jupiter` 等），含 `geometry.centralPath/north/south`、`angularDiameterArcsec`、`satelliteLit/shadowState`、`tleEpoch/tleAgeDays/confidence` 与 `source`。缺少尺寸数据的卫星会进入 `skippedSatellites/skippedNoSizeCount`，不生成伪带。
- `computeSatelliteTransitLocal`：JSON payload `{"satelliteId":"25544","target":"sun|moon|jupiter|...","jd":...,"latitude":...,"longitude":...}` 或 `{"eventId":"occl:satellite-...","latitude":...,"longitude":...}`（`eventId` 自动解码 NORAD/目标/时刻，含行星目标）；返回本地 `ingressJd/egressJd/durationSec/maxJd`、`geometricTransit`、`localVisible`、目标/卫星方位高度、太阳高度、距离、角直径、受照/地影、TLE 年龄以及 `propagationSource`/OEM 来源与有效期字段；传播优先 OEM（事件时刻在有效窗口内）否则回退 TLE/SGP4，`confidence` 随来源为 `high`/`medium`/TLE 年龄规则；可按 `searchMinutes` 扩大事件附近搜索窗口（默认 60 分钟）。
- `getOccultationBand`：`{"eventId":"occl:satellite-..."}` 按 OEM 优先（窗口外回退 TLE/SGP4）重算并返回简化带形 `{centralPath,north,south,bestPoint}` 及 `propagationSource/oem*/source/revision`；预报事件直接返回本地库中的 `centralPath/northLimit/southLimit/graze*/uncertaintyPolygon/bestPoint`。

**掩星预报导入与本地重算：**

- `importOccultationData`：JSON payload `{"content":"<JSON文本>","fileName":"forecast.json","replace":false}`（或 `{"path":"..."}`）。预报 schema 为 `ohos-occultation-forecast-v1`：顶层 `provider/product/license/attribution/revision/events[]`；事件 `kind` 为 `lunar-occultation`、`lunar-planet-occultation`、`asteroid-occultation`、`planet-satellite-occultation` 或 `planet-star-occultation`（兼容 `lunar-planet` / `planet-satellite` / `planet-star` 等别名），必填 `jd/target`，可选 `id`（规范 `occl:` ID）、`targetRaDeg/targetDecDeg/targetMag`、`durationSec/dropMag/rank/uncertaintyKm/widthKm/occulterDiameterKm/occulterDistanceAu/occulterRaDeg/occulterDecDeg/occulterRaRateDegPerHour/occulterDecRateDegPerHour`、`centralPath/northLimit/southLimit/grazeNorth/grazeSouth/uncertaintyPolygon/bestPoint/note`。`replace:true` 移除本次未出现的事件；校验失败事件进入 `failed[]`（含 `index/reason`），全部失败不写库。回包 `{ok,added,updated,removed,unchanged,failedCount,total,revision,provider,license,attribution,updatedAt,events}`。存储位于 `<userDir>/occultation-forecasts.json`，只存规范化后的本地数据。
- `removeOccultationData`：JSON payload `{"all":true}` 或 `{"eventId":"occl:..."}`（空 payload 等同全部删除）。删除本地导入预报库 `<userDir>/occultation-forecasts.json`；删除全部或删除最后一条后移除存储文件，否则重写剩余事件。回包 `{ok,removed,remaining,events,revision,provider,product,license,attribution,updatedAt}`；不联网。
- `getOccultationForecasts`：`{"kind":"lunar-occultation|lunar-planet-occultation|asteroid-occultation|planet-satellite-occultation","fromJd":...,"toJd":...,"limit":...}`，返回本地规范化事件、`revision/provider/product/license/attribution/updatedAt/count/total/source:"local-import"`。
- `computeOccultationForecastLocal`：`{"eventId":"occl:...","latitude":...,"longitude":...}`。月掩星用平均月缘对站点重算掩始/掩终/持续时间/最小角距、目标/月球/太阳高度、月光照亮比例、带内/不确定区位置；小行星掩星在星位、小行星位置/速率/直径/距离齐全时输出本地接触、弦长、持续时间、星等下降与 Rank，否则返回 `limitedData:true`、仅给可见性和带内判断（不伪造接触时刻），`supportsLocalRecompute` 标明是否足够重算。
- `getOccultationDataStatus`：回读预报库元数据/计数与卫星 TLE 目录状态及 25544/48274/20580 的历元年龄、置信度、来源/许可/署名，以及 OEM 可用性/当前覆盖/`oemSource/oemFrame/oemTimeSystem/oemValidFromUtc/oemValidUntilUtc/oemPoints/oemSegments/oemUserImported`（OEM 覆盖当前时刻时 `confidenceAtNow:"high"`）；不联网。

**本机掩星预报（月掩星 V1，2026-12-17 切片 3；离线）：**

- `predictLocalOccultations`：JSON payload `{"kind":"lunar-occultation","latitude":...,"longitude":...,"altitudeM":...,"fromJd":...,"toJd":...,"magLimit":10,"minAltitudeDeg":10,"maxSunAltitudeDeg":-6}`（兼容 `kind:"lunar"`；`toJd-fromJd` ≤ 400 天）。工作线程任务：轮询中间返回 `{ok:false,pending:true,error:"pending",progress,total}`，完成后返回 `{ok:true,kind,count,events[],source{provider,product,version,license,attribution},revision,dataEpoch,limbModel:"mean-limb",elapsedMs,networkUsed:false}`；发送 `{"cancel":true}` 丢弃当前任务。默认 30 天、极限星等 10、目标高度 ≥10°、太阳高度 ≤−6°；与任务键一致的重复调用会读取同一工作线程任务进度/结果；`getOccultationPredictorDataStatus` 在冷构建期间报告 `preparing:true`。事件字段：`id`（`occl:lunar-occultation:<slug>:moon:<UTC秒>Z`）、`source:"local"`、`jd/greatestJdUTC/ingressJd/egressJd/durationSec/localDurationSec`、`target/targetId/targetRaDeg/targetDecDeg/targetMag`、`occulter:"Moon"/occulterId/occulterAngularDiameterArcsec/occulterDistanceAu`、`separationArcsec`、`targetAltitudeDeg/targetAzimuthDeg/moonAltitudeDeg/sunAltitudeDeg`、`moonIllumination/moonElongationDeg`、`contactPaDeg/cuspAngleDeg`、`localVisible`、`nearGraze/grazeCandidate`、`confidence`、`subLunarLatDeg/subLunarLonDeg`（可见半球）、`dataEpoch`、`revision`、`note`（平均月缘/近掠候选）、`supportsLocalRecompute:false`、`geometryAvailable:false`。星表由原生 `StarCatalogIndex` 在首次使用时从随包 `stars/hip_gaia3/defaultStarsConfig.json` 与已启用 `stars_0..4*.cat` 运行时构建（不再分发预构建 `.bin`/metadata；lunar 视图为黄纬 ±7.5°、|mag|≤12，sky 视图为全天 |mag|≤11；源版本 v27，`revision` 形如 `hip-gaia3-v27|elp82|mean-limb`，`dataEpoch` 形如 `hip-gaia3-v27 / ELP82 mean-limb`），月历表复用 ELP2000-82B；缺失/损坏时返回明确错误，不静默输出不完整结果，旧安装的 `filesDir` 残留 bin 由启动引导一次性清理。
- `getLocalOccultationPredictions`：`{"kind":"lunar-occultation"}` 回读最近一次完成的本机预报结果；`getOccultationPredictorDataStatus` 返回 `lunarIndex/skyIndex` 的 `available/count/magLimit/epochJd/sha256/indexVersion/limbModel/ephemeris/source/error`。
- UI 命令：`setOccultationPredictKind moon|planet|asteroid` 切换掩星计算遮掩体类别（兼容旧 `lunar|lunar-planet|asteroid|planet-satellite` 与规范 predictor kind），保留每个类别上次被掩天体类型及各自缓存；`setOccultationPredictOptions days=30;magLimit=10;minAlt=10;maxSunAlt=-6;maxDistanceKm=300;minDurationSec=0;minDiameterKm=0;minDropMag=0;localVisible=0|1;query=...;occulter=moon|planet|asteroid;targetType=star|planet|satellite` 设置并应用筛选参数（`targetType` 在“筛选选项”弹窗中按遮掩体动态提供：月=恒星/行星，行星=恒星/卫星，小行星=恒星）、触发端侧重算。`getAstroPanelState` 额外回读 `occultationPredictKind/occulter/targetType/Unit/Running/Progress/Total/Error/LocalLoaded/LocalCount/UseLocalResults/PredictDays/PredictMagLimit/PredictMinAltitudeDeg/PredictMaxSunAltitudeDeg/DataIndexAvailable/DataIndexCount/DataIndexVersion/PlanetStarIndexAvailable/PlanetStarIndexCount/PlanetStarIndexVersion/AsteroidPackAvailable/AsteroidPackCount/AsteroidPackKnownDiameterCount/AsteroidPackEstimatedDiameterCount/AsteroidPackVersion/AsteroidPackError`；`getOccultationMapState.mapSource` 在采用本机结果时为 `"local-predict"`。tab 11「掩星计算」主界面只保留「计算预报/取消计算」+进度、「筛选选项」、参数摘要与数据版本行；外部预报 JSON 导入/来源/版本收进「筛选选项 → 外部预报（可选）」作对照，不再作为主入口。
- 小行星掩星本机 V1（2026-12-17 切片 4，离线）：`data/ohos/occultation/asteroid-pack-v1.json` + `asteroid-pack-v1.meta.json`（344 颗编号/指定小行星，字段 `id/number/name/designation/label/absoluteMagnitude/slopeParameter/diameterKm/diameterKnown/diameterSource/diameterSigmaKm/elements[]/orbitSource`；34 颗直径来自 `ssystem_minor.ini` radius，其余 310 颗为 H+假设反照率 0.15 估计并标记 `diameterKnown:false`；1–4 号含 `asteroid_elements.json` 现代多历元快照；无可靠 σ，不生成概率/Rank；构建脚本 `scripts/build-occultation-asteroid-pack.py` 完全离线读取随包数据）。`predictLocalOccultations` 支持 `kind:"asteroid-occultation"`，payload 额外接受 `maxDistanceKm/minDurationSec/minDiameterKm/minDropMag/objectQuery`；原生端侧对近日历元（±1200 天）以太阳+八大行星做 RK4 数值积分并按 0.5 天 Hermite 插值，过旧历元降级为开普勒传播并标记低置信度；用运行时 `StarCatalogIndex` 全天视图做 RA/Dec 分桶 + 视差/带宽搜索，逐候选做站心接触根求解；输出 `occl:asteroid-occultation:<star>:<number>:<UTC秒>Z`、`jd/greatestJdUTC/ingressJd/egressJd/durationSec/localDurationSec/maxDurationSec`、`target*`、`occulterId/occulterName/occulterRaDeg/occulterDecDeg/occulterRaRateDegPerHour/occulterDecRateDegPerHour/occulterDiameterKm/diameterKnown/diameterSource/occulterDistanceAu/occulterAngularDiameterArcsec/occulterMag/dropMag/bandWidthKm/distanceToCenterKm/inBand/inBandVisible`、`centralPath/northLimit/southLimit`（WGS84 椭球与阴影轴/南北界交点）、`targetAltitudeDeg/targetAzimuthDeg/sunAltitudeDeg/moonAltitudeDeg/moonIllumination`、`confidence/dataEpoch/dataEpochAgeDays/revision/note`、`supportsLocalRecompute:false`。无结果显示空列表；任务进度单位 `unit:"objects"`。`getOccultationPredictorDataStatus` 增加 `asteroid/asteroidPack` 状态及 sha256/epoch 范围/已知与估计直径计数。
- 月掩行星与行星掩卫星（2026-12-17 追加，离线）：`predictLocalOccultations` 支持 `kind:"lunar-planet-occultation"`（别名 `lunar-planet`/`moon-planet`）与 `kind:"planet-satellite-occultation"`（别名 `planet-satellite`/`planet-moon`/`planetary-satellite-occultation`）。月掩行星使用 ELP2000-82B 月球 + VSOP87 水星/金星/火星/木星/土星/天王星/海王星，平均月缘、外切接触与近掠候选；事件 `id` 为 `occl:lunar-planet-occultation:<planet>:moon:<UTC秒>Z`，含 `target/occulter/targetMag/targetAngularDiameterArcsec/occulterAngularDiameterArcsec/separationArcsec/separationDeg`、目标/月球/太阳高度、月相/日月角距、`subLunarLatDeg/subLunarLonDeg/contactPaDeg/cuspAngleDeg/nearGraze`、`supportsLocalRecompute:false`。行星掩卫星使用随包主要行星卫星历表（L1/TASS17/GUST86/Kepler：木星 Io/Europa/Ganymede/Callisto、土星 Mimas/Enceladus/Tethys/Dione/Rhea/Titan/Hyperion/Iapetus、天王星 Miranda/Ariel/Umbriel/Titania/Oberon、海王星 Triton/Proteus、火星 Phobos/Deimos、冥王星 Charon），几何圆盘模型（忽略光环/大气），可用 `objectQuery` 按行星或卫星名称过滤；事件 `id` 为 `occl:planet-satellite-occultation:<moon>:<planet>:<UTC秒>Z`，含 `target(卫星)/occulter(行星)/targetAngularDiameterArcsec/occulterAngularDiameterArcsec/separationArcsec/contactPaDeg/...`、`supportsLocalRecompute:false`；进度单位 `days`。`getOccultationPredictorDataStatus` 增加 `lunarPlanets`（7 个行星）与 `planetSatellites`（22 个卫星）状态。UI 类型选择行提供月掩星/月掩行星/小行星掩星/行星掩卫星四项，详情/卡片/示意图与行星凌日列表卡支持新类型/夜间主题。

**统一查询/本地重算扩展：**

- `getOccultationEvents` 现支持 `kinds` 混查：`solar-eclipse/lunar-eclipse`（原日/月食引擎）、`satellite-solar-transit/satellite-lunar-transit/satellite-planet-transit`（`getSatelliteTransits`，需 `lat/lon/travelRadiusKm` 等站点字段与可选 `satellites`/`targets`/`minTargetAltitudeDeg`）、`lunar-occultation/asteroid-occultation`（本地预报库）；结果统一排序并按 `limit` 截断。`getOccultationEvent` 支持按卫星/预报 `eventId` 查询（卫星事件回退按同一 NORAD/目标与 0.05 天窗口匹配）。
- `computeOccultationLocal` 按 `eventId`/`kind` 自动路由：卫星事件转发 `computeSatelliteTransitLocal`，掩星预报转发 `computeOccultationForecastLocal`，日/月食保留 `getEclipseAtLocation` 路径。
- UI 语义命令：`setAstroEclipseMode 0..2`（地球：日食/月食/行星凌日；`3` 兼容别名 → tab 10 卫星凌掩，`4` 兼容别名 → tab 11 掩星计算）；`selectOccultationEvent first|next|prev|<eventId>`；`setOccultationMapFilter all|solar|lunar|planet|asteroid|selected`；`setOccultationMapLayer centerline|bounds|uncertainty|dayNight`（切换开关）；`gotoOccultationEvent first|<eventId>|<jd>[|local]`（模式 3/4 下作用于当前选中卫星/预报事件，`local` 留当前点，否则卫星到最近走廊点、小行星到预报中心点）。
- **列表→详情页与弹窗式筛选器（2026-12-16 重设计）：** 卫星/预报列表项为 132vp 沉浸式飞掠示意图卡（`OccultationTransitDiagram` 直接铺入卡片底图、右侧自然呈现目标天体圆盘与飞掠轨迹；状态徽标「当前位置可见 / 近旁经过」位于卡片内部；`occultation-satellite-item-*` / `occultation-forecast-item-*`），点击进入详情页（`openOccultationDetail selected|first|next|prev|<eventId>`，`closeOccultationDetail` 返回列表）；详情页含 `OccultationTransitDiagram` 飞掠示意图题图、标题/日期/置信度摘要、`OccultationMapPreview` 离线内嵌地图预览（带形/中心线/界限/不确定区/昼夜线/观测点与品红当前搜索半径圈，轻点打开 `CalendarEclipsePetalModal` 全屏地图支持筛选/图层/上一事件/下一事件/点选重算）、「过境详情 / 预报详情」卡片、本地重算结果卡与跳转按钮（卫星：当前地点 / 前往走廊点 / 本地重算；预报：本地查看 / 前往预报点 / 查看 / 本地重算）。主界面只保留扫描（或导入/筛选/刷新）按钮与「搜寻选项」入口；卫星搜索参数在居中深色弹窗筛选器中编辑（`openOccultationOptions`/`closeOccultationOptions` 可经 CLI 打开/关闭）：卫星多选（中国空间站 48274 / 国际空间站 25544 / 哈勃望远镜 20580 / BlueWalker 3 53807 / 自定义 TLE 输入 NORAD 编号）、目标天体多选（太阳/月亮/水星/金星/火星/木星/土星）、可见半径（默认 50 公里；挡位 1–10 公里每 1 公里、10–130 公里每 20 公里（30/50/70/90/110/130），另含 200/300/500 公里）、天数 1/3/7/15 天、轨道数据行（OEM 优先（用户导入 > 官方在线），窗口外自动回退 TLE/SGP4，自动策略展示当前所选卫星 OEM 状态）、数据版本行（自动最新：优先 OEM 有效期，回退 TLE 最新历元）、高度角滑条 0–60°（不限=0）与本地可见性；默认选中国空间站、国际空间站与太阳、月亮，15 天。取消丢弃草稿，确定后应用并重新扫描。近旁经过但观测点未穿目标视面的记录仍列出（列表显示距目标角距、详情显示最小角距、距走廊中心线、高度/方位/距离/速度，持续时间仅在真正见凌时显示）。预报模式同款弹窗提供被掩天体类型筛选（按遮掩体动态：月=恒星/行星，行星=恒星/卫星，小行星=恒星）、数据源与数据版本说明；顶层类型为月掩星/行星掩星/小行星掩星。`setOccultationSearch satellites=...;targets=...;custom=...;radius=...;days=...;minAlt=...;localVisible=0|1` 直接应用卫星参数并重新扫描；`setOccultationFilter kind|all|lunar-occultation|lunar-planet-occultation|planet-star-occultation|planet-satellite-occultation|asteroid-occultation` 可切换预报类型筛选；筛选弹窗「外部预报（可选）」在有导入数据时显示「删除导入数据」（`occultation-forecast-delete`）调用 `removeOccultationData` 清空并回到本机结果；预报类型筛选增加行星掩恒星（`planet-star-occultation`）。全屏地图默认视野在存在搜索半径（卫星模式）时拟合观测点半径圈（`map.newLatLngBounds`），点选卡片提供「重置观测点」（回到当前观测点并重算）与「外部导航」（复用宿主导航/地图选择面板），地图控件与示意图支持夜间主题。
- **飞掠示意图、沉浸式卡片与地图带修复（2026-12-16 追加）：** `common/derive/occultationDiagram.ets` 派生飞掠示意模型（太阳/月亮/行星/恒星圆盘、按 `separationDeg` 与目标视半径计算轨迹偏移：`localVisible` 或穿视面时穿越圆盘、近旁经过时贴近/越过边缘）；`OccultationTransitDiagram` Canvas 组件用于卫星/预报列表项（`bleed: true`，背景与轨迹融入卡片底图，不再嵌套图标框）及详情页题图（高 136vp）。列表项状态（`当前位置可见` / `近旁经过`）直接显示在 item 内部徽标中，移除列表外部分组标题；详情视图按选中事件 ID 重建，修复切换事件后 ISS 详情残留 CSS/三水数据的问题。全屏地图卫星事件默认缩放按可见半径自适应（`5.9 - log2(radius/50)`，限制 3.2–10）；当前搜索半径圈使用 `MapController.addCircle` 绘制（品红半透明填充 `0x24FF66CC`、高对比描边 `0xF0FF8ADF`、宽 6px；离线/内嵌 Canvas 同步品红加粗），移除卫星地图金色最近点双圈标记。`splitOccultationRingAtDateline` 使用经度裁剪把跨反经线的走廊环拆成两侧闭合多边形，修复原开放条带被地图 SDK 以长弦闭合导致的 ISS 带形畸变/线条重叠。原生精度细化：SGP4/TEME 经 IAU-2000B 章动与分点差旋转到平赤道/平春分点 of date；距离改用 WGS84 Vincenty 椭球测地线，站点偏移用 WGS84 子午圈/卯酉圈曲率半径；走廊中心线迭代收敛到 1 mm。示意图相对尺度与月相：圆盘视半径按目标角直径归一与 `separationDeg/目标视半径` 自适应视场缩放（中心过凌圆盘大、近旁经过随角距增大而缩小并把轨迹推向画面边缘），卫星标记大小按卫星/目标角直径比缩放；月球按 item 的 `jd` 计算事发时刻日月黄经差得到光照比例与盈亏方向，Canvas 以圆弧+半椭圆terminator 绘制真实月相（残月/弦月/凸月/满月），暗面为地照色且不再使用日食式外晕光环；`eventJd` 由 item.jd 传入组件。图例统一为「品红圈=当前搜索半径 / Magenta = search radius」。方向统一：示意图按天球北向上、东向左投影；轨迹斜率/箭头方向取卫星事件原生 `skyTrackPositionAngleDeg`（运动方向），近旁经过偏移侧取 `skyOffsetPositionAngleDeg`，不再使用随机 seed 斜率；预报事件用 `occulterRaRateDegPerHour/occulterDecRateDegPerHour`（月掩星按月球向东视运动）推导方向，缺字段时回退固定东西向一致朝向。列表 item 图标不标注北向；详情页题图右上角绘制紧凑 `↑N` 北向徽章（不附说明文字）。
- `getOccultationMapState` 在模式 3/4 下回读 `mapSource:"satellite-tle"|"local-predict"|"forecast-import"`、`mapPhase`、`layers`、`eventCount`、`selectedIndex`、`filter`、`detailOpen`、`optionsOpen` 与选中事件 ID；`getAstroPanelState` 增加 `satelliteTransitLoaded/Loading/Error/Count/SelectedId/SelectedSats/Targets/CustomIds/RadiusKm/Days/MinAltitudeDeg`、`occultationForecastLoaded/Loading/Error/Count/SelectedId/Revision/KindFilter`、`occultationExtraDetailOpen`、`occultationOptionsOpen`、`occultationMapFilter`。全屏地图点选通过 `probeOccultationLocalAt` 返回当前选中事件的本地重算文本摘要。
- **凌掩详情地图选点样式改版与模拟此地观测（2026-12-17 追加）：** `CalendarEclipsePetalModal` 通用覆盖物模式改用地点选点界面风格底栏：底部玻璃信息卡显示当前选点/观测点名称与坐标、定位当前地点（`occultation-map-reset-observer`）与图层面板（`occultation-map-layers`，展开标准/地形/卫星地图类型与中心线/南北界/不确定区/昼夜线开关）；「此地观测」可展开区（`occultation-map-detail-toggle` / `occultation-map-detail-card`）在选点变化时自动展开，仅显示变更地点的本地重算结果；底部按钮栏「模拟此地观测」（`occultation-map-simulate-here`）位于「地图与导航」（`occultation-map-external-nav`）左侧。模拟会切换瞬态观测点到当前选点、跳转到事件开始时间（`ingressJd` 优先，否则 `jd - durationSec/2/86400`）并选中较小天体（月掩星/小行星掩星→被掩星 `Star`，月掩行星→行星 `Planet`，行星掩卫星→卫星如 `Io`，空间站凌→卫星 `Satellite`）。全屏地图移除缩放按钮，支持双指与鼠标滚轮缩放（`onAxisEvent` 绑定至地图组件与离线平图）；夜间主题叠加 `mapNightTint` 遮罩。最佳观测点/食甚点改用半透明黄色的原生 `MapCircle` 圆形信标（不再使用不透明黄色填充或多边形圆盘）；带形多边形使用 `geodesic:true` 与南北界测地线对齐。内嵌预览新增 `occultation-map-preview` 锚点。
- **天文计算系统时间起点与卫星设置持久化（2026-12-19 追加）：** 天文计算面板所有计算的起始/上下文 `jd` 使用设备当前系统时间（`currentSystemJD()`），不再读取星图仿真时间；对应原生命令（`getObjectPositions/getRTS/getPlanetCalc/getTonightEvents/getAlmanac/getWutTargets/getHeliocentricEclipticPositions/getCelestialPositions/getAstroCalcContext` 等）接受可选 `jd` 并在查询后恢复星图 JD/视角，未传 `jd` 的 CLI/时间栏调用保持原语义。卫星凌掩的已应用搜索设置（卫星/目标/自定义编号/半径/天数/最低高度/本地可见）经 Preferences 持久化，`setOccultationSearch`、筛选弹窗确认与本地可见开关变化后自动保存，重启恢复并重扫。


## 掩星分类、行星凌日统一详情/地图与接触时刻（2026-12-19）

- **掩星计算分类：** 顶层只区分遮掩体「月掩星 / 行星掩星 / 小行星掩星」，被掩天体类型收进「筛选选项」弹窗（`occultation-predict-target-<star|planet|satellite>`）：月掩星可选恒星/行星，行星掩星可选恒星/卫星（新增行星掩恒星本机预报 `planet-star-occultation`，使用运行时 `StarCatalogIndex` 全天视图 + VSOP87 行星历表，几何圆盘模型，按行星/恒星名称过滤），小行星掩星为恒星。`predictLocalOccultations` 请求体新增 `occulter`/`targetType` 并兼容旧 kind；`getOccultationPredictorDataStatus` 返回 `planetStars`（星表可用性/计数/版本 + `planetCount:7`）。本机月掩星/小行星/月掩行星/行星掩恒星事件标记 `supportsLocalRecompute:true`，`computeOccultationForecastLocal` 可回查最近本机结果并按新站点重算；行星掩卫星本机事件只返回 `limitedData:true` 的可见性，不伪造接触时刻。
- **行星凌日统一详情/地图：** 行星凌日进入统一事件模型（ID `occl:planetary-transit:sun:<planet>:<UTC秒>Z`，保留 C1–C4、可见性标志与 `subSolarLatDeg/subSolarLonDeg`）。`openOccultationDetail <eventId>` 打开 tab 7 统一详情（题图、C1–C4 统一接触条、内嵌 `OccultationMapPreview`、全屏地图入口与查看按钮），`closeOccultationDetail` 返回；`openOccultationMap` / `closeOccultationMap` 打开/关闭当前详情的事件全屏地图（行星凌日与卫星/预报掩星；日月食详情内嵌 `CalendarEclipseMapCard` 继续通过卡片打开全屏地图）；`gotoOccultationEvent` 覆盖行星凌日事件 ID/JD；`computeOccultationLocal {"kind":"planetary-transit","jd":...,"planet":"Mercury|Venus","lat":...,"lon":...}` 与原生 `computePlanetaryTransitLocal` 返回当地 C1–C4 接触/可见性与日下点；`getPlanetaryTransits` 列表项包含日下点字段；`getAstroPanelState` 回读 `planetaryTransitLoaded/planetaryTransitLoading/planetaryTransitProgress/planetaryTransitTotal/planetaryTransitError/planetaryTransitCount/planetaryTransitYears` 与 `occultationMapOpen`。全屏/内嵌地图绘制事件时刻太阳照亮半球（共享八分仪球面标量场提取）与昼夜线，点选地图先将花瓣地图点击坐标按 `rectifyCoordinate` 反算为 WGS84 再计算当地接触；打开全屏地图后的 500 ms 内忽略穿透的首击。
- **接触时刻统一模板：** `common/derive/occultationContacts.ets` 以几何角色（初亏/食既/食甚/生光/复圆、凌始外切/内切/凌甚/凌终内切/外切、掩始 D/掩甚/掩终 R、掩始外切/掩终外切等）提供 `occultationContactLabel`/`occultationContactsFor*`；`OccultationContactStrip` 用于日月食地图选点卡、通用掩星/凌日地图详情、掩星/卫星/预报详情页与行星凌日详情，跨日补日期，缺失接触不伪造。
- **月球可见区球面绘制：** 月掩星/月掩行星/行星掩恒星/行星凌日的可见半球改用 `common/derive/sphericalField.ts` 的八分仪标量场提取（`buildVisibleHemisphereLayer`），输出闭合填充多边形（`geodesic:false`）与按 ±180° 切分的轮廓线；地图覆盖物带显式 `geodesic/zIndex/layer/dashed`，全屏地图按序号防止旧异步覆盖物残留；虚线由短折线段实现。
- **旧接口清理：** `viewAstroEclipse`/`setAstroEclipseMap`/`setAstroEclipseDetail`、`openEclipseDetail`/`closeEclipseDetail`、`openPlanetaryTransitDetail`/`closePlanetaryTransitDetail`、`viewEclipseAtLocation`、`occultationViewFromLegacyParams` 与 `eclipseDetailJd`/`planetaryTransitDetailJd` 已删除；地图模拟回调改为事件/阶段驱动，详情状态统一为 `detailEventId`。

## 空间站凌掩保存条件导入天象日历、自动计算与凌掩优先提醒（2026-12-22，一期）

- **掩星结果导入天象日历与自动月掩亮星（2026-12-22）：**
  - `saveOccultationToCalendar [name]`：把当前「掩星计算」可见结果（本机结果或外部导入预报）与观测地/来源元数据保存到 `filesDir/occultation_calendar_v1.json` 并导入天象日历（`includeInCalendar=true`）；同条件指纹更新既有手动条目。仍为整次/整表导入：不会创建单条条目，并会从该快照包含的事件中清除持久化 `hiddenEvents`（恢复此前用详情按钮移除的事件）。
  - **详情页单条事件切换（无专用语义 CLI 命令）：** tab 11 掩星详情按钮 `occultation-forecast-calendar-toggle`（与 tab 10 卫星详情 `occultation-satellite-save-calendar` 同构）按当前事件是否在日历中在“导入本条到天象日历”/“从天象日历移除”间切换；导入写入 `singleEvent:true` 单条条目（`single-occ-<hash>`/`single-sat-<hash>`、仅含当前事件、不参与自动重算），移除写入持久化 `hiddenEvents` 并删除匹配单条条目，不删除/修改 `auto-lunar-bright`、`auto-current` 或多事件手动条目；自动同步/自动月掩重算不清除隐藏。该按钮目前没有专用 CLI 命令（按 UI 约定记录缺口；真机测试以控件树边界命中验证，不新增坐标导航）；需在脚本中整次导入/恢复隐藏项时仍用 `saveOccultationToCalendar`。
  - `setOccultationCalendarAutoLunar on|off`：开关自动月掩亮星（`auto-lunar-bright`）：滚动 30 天、月掩恒星、`magLimit=3.0`（1–3 等亮星）、目标高度 ≥ 10°、太阳高度 ≤ −6°、当前站点离线本机计算；关闭移除自动条目并保留手动条目（不清除 `hiddenEvents`）。
  - `setOccultationCalendarEntry <entryId>|include|on|off`：切换保存掩星条目的日历导入开关；`removeOccultationCalendarEntry <entryId>`：删除手动保存条目（自动条目由开关管理；单条条目按事件级隐藏并移除，其他条目保留）。保存文件上限：普通条目 12、单条条目 40、隐藏事件 200、总事件 120、8 MiB。
  - `getAstroPanelState` 回读 `occultationCalendarMessage`、`occultationCalendarAutoLunarEnabled`、`occultationCalendarAutoSyncRunning`、`occultationCalendarAutoSyncLastError`、`occultationCalendarAutoSyncLastSuccessAt`、`occultationCalendarCount`、`occultationCalendarIds`、`occultationCalendarIncludeIds`；`getCalendarState` 事件新增五种掩星预报 kind（筛选类别 `occultation`“掩星 / Occultations”）。


- **新 CLI 命令（前台 UI 命令，`getAstroPanelState` 回读状态）：**
  - `saveSatelliteTransitToCalendar [name]`：把当前卫星凌掩扫描的筛选条件与结果快照（含精确 `maxJd/bestJd`、站点/海拔、来源/置信度、OEM 元数据）保存到 `filesDir/satellite_transit_saved_v1.json` 并导入天象日历（`includeInCalendar=true`）；同名/同条件指纹覆盖更新。仍为整次导入：会从该快照包含的事件中清除持久化 `hiddenEvents` 并恢复此前用详情按钮移除的事件，不创建单条条目。
  - **详情页单条事件切换（无专用语义 CLI 命令）：** tab 10 卫星详情按钮 `occultation-satellite-save-calendar`（与 tab 11 `occultation-forecast-calendar-toggle` 同构）按当前事件已导入/未导入在“导入本条到天象日历”/“从天象日历移除”间切换；导入写入 `singleEvent:true` 单条条目（`single-sat-<hash>`、`sourceKind:'single-event'`、仅含当前事件，不参与扫描/自动重算），移除写入 `hiddenEvents` 并仅删除匹配单条条目，不修改/删除 `auto-current` 或多事件手动条目；日历投影与本地订阅过滤隐藏事件，自动同步/目录更新不清除隐藏。该按钮未提供专用 CLI 命令（记录缺口；真机验证用控件树边界命中）；脚本整次导入/恢复隐藏项继续使用 `saveSatelliteTransitToCalendar`。
  - `setSatelliteTransitAutoSync on|off`：开关当前筛选设置的滚动窗口自动同步条目 `auto-current`（默认开；应用进程存活且引擎就绪/回前台/观测地或窗口变化/`SatelliteStore.notifyCatalogUpdated()` 卫星目录、TLE、OEM 更新时防抖单飞自动重算，失败保留上次有效快照并 60 s 重试；不清除 `hiddenEvents`）。
  - `setSatelliteTransitSavedEntry <entryId>|include|on|off`：切换保存条目的日历导入开关（单条条目按事件级隐藏/恢复）；`<entryId>|autoUpdate|on|off`：命名条目是否随卫星数据更新自动重算（默认关，数据更新仅标记过期；单条条目拒绝开启）。保存文件上限：普通条目 20、单条条目 40、隐藏事件 200、总事件 60。
  - `recomputeSatelliteTransitSaved auto|first|<entryId>`：按保存条件/当前滚动窗口重新计算并替换快照（失败保留旧快照）。
  - `removeSatelliteTransitSaved <entryId>`：删除命名条目（`auto-current` 不可删除，通过自动同步开关关闭）。
- **`getAstroPanelState` 新增状态字段：** `satelliteTransitSavedMessage`、`satelliteTransitSavedBusyId`、`satelliteTransitSavedAutoSyncEnabled`、`satelliteTransitSavedAutoSyncRunning`、`satelliteTransitSavedAutoSyncLastError`、`satelliteTransitSavedAutoSyncLastSuccessAt`、`satelliteTransitSavedCount`、`satelliteTransitSavedIds`、`satelliteTransitSavedIncludeIds`。
- **天象日历：** `getCalendarState` 事件包含 `kind: satellite-solar-transit|satellite-lunar-transit|satellite-planet-transit` 与 `satelliteTransit` 元数据（物理事件 ID、条件 ID/名称、卫星/目标、精确时刻、持续时间、保存地点可见性、来源/置信度、`savedAtCurrentSite`、`stale`）；新增筛选类别 `transit`；跨条件同物理事件按物理 ID 去重并合并条件名；`viewCalendarEvent` 按保存地点精确时刻走统一凌掩预览（地点不一致时按最新 OEM/TLE 在该保存地点重算精确 `maxJd`）。
- **提醒与本地订阅：** 应用内过境弹窗（`SatellitePassAlertCard`）复用为过境/凌掩共用，同一卫星本地可见凌掩落在过境窗口内时优先显示凌掩并覆盖该过境；关闭凌掩后不降级补弹，凌掩过期/不再本地可见后恢复过境。现有 `satellite` 本地通知/订阅纳入三种 `satellite-*` 事件并执行同一覆盖优先级。`CalendarLandingController` 识别 `occl:satellite-*` 落地路由。
- **大屏事件地图：** 日月食/行星凌日/卫星凌掩/掩星/日历食域地图在展开布局（大屏）下改用与位置选点一致的小窗呈现（宿主 `makeMapDialogLayout()` 传给 `CalendarEclipsePetalModal` 的 `dialogMode`，窗口锚点/尺寸与面板坐标一致，圆角裁剪与阴影；手机仍为全屏）。

## 交互式天文导览（2026-09-08）

`startGuide solar-neighbours` 或 `startGuide deep-sky-discovery` 启动原生触屏导览；`guideAction` 接受 `next/previous/pause/resume/explore/return/closer/wider/center/auto-on/auto-off/retry/stop`。`getGuideState` 返回状态、导览清单和最近请求结果：必须核对 `lastRequestId`、`result.ok` 与 `state.phase`，不能把命令 accepted 当作完成。导览默认手动推进，后台暂停，退出恢复原生完整脚本快照。`beginGuidedSession/endGuidedSession` 是播放器内部快照接口，不直接替代 startGuide/guideAction。详见 `INTERACTIVE-ASTRONOMY-GUIDES.md`。

## 多设备协同与应用接续

接续包与完整配置备份分开。接续包只恢复当前观测状态，默认不包含精确位置；完整配置仍使用 `exportConfig/importConfig`，导入前应明确确认会覆盖配置项。

```bash
node scripts/stellarium-cli.mjs --command createCollaborationSession --payload-json '{"includeLocation":false}' --json
node scripts/stellarium-cli.mjs --command previewCollaborationSession --payload '<接续包 JSON>' --json
node scripts/stellarium-cli.mjs --command applyCollaborationSession --payload '<接续包 JSON>' --json
```

- `createCollaborationSession` 和 `getCollaborationState` 生成版本化接续包；`exportCollaborationSession` 传入 `{"copy":true}` 时复制到系统剪贴板。
- `previewCollaborationSession` 只校验类型、版本、大小和有效期并返回摘要，不改变当前星图；`importCollaborationSession` 是同样的校验入口。
- `applyCollaborationSession` 通过现有 `applySessionState` 恢复视线、视场、模拟时间、选中目标和图层状态；位置只有在接续包明确包含时才应用。
- 接续包不会携带 SN、UDID、账号、密码或望远镜主机凭据，默认 24 小时过期，最长 7 天。
- 系统 Ability 接续接口已预研但当前未开启（`continuable=false`）；完成 Profile、AGC 接续服务和双设备验收后再启用。当前剪贴板、系统分享或本地文件是兼容路径。
- ArkUI“分享接续包”会生成临时本地 JSON 后调用系统分享面板；分享内容先脱敏，临时文件只用于分享，不作为完整配置备份。
- ArkUI“分享备份”只在用户主动点击时调用系统分享面板；完整配置可能包含位置和插件设置，因此不与“接续包”混用，也不后台发送。

完整设计、配对、局域网和未来云端边界见 `research/COLLABORATION-AND-CONTINUATION-ROADMAP.md`。

## 天象日历与触觉反馈（2026-11-11）

以下 ArkUI 命令要求应用前台且隐私同意缓存有效；触觉服务只在回前台/初始化/隐私流程等低频边界刷新 `privacyManager`，震动脉冲路径不再同步查询隐私服务。调用不会自动启用振动或申请通知授权。

| 命令 | payload | 返回语义 |
| --- | --- | --- |
| `getHapticState` | 空 | `state` 含 enabled/available/foreground/consent/supportedEffects/lastFailure/lastErrorCode/lastOutcome/systemFeedback；`systemFeedback` 直接读取系统 `physic_navi_haptic_feedback_enabled`（false 时平台会以 `IGNORE_FEEDBACK` 丢弃 touch 振动）；会查询设备支持性但不振动 |
| `setHapticEnabled` | `true/false`，兼容 `on/off/1/0` | `ok` 表示偏好保存结果，返回最新 state；未保存过时默认开启 |
| `playHapticFeedback` | `selection/menu/confirmation/error` | `played` 表示系统 API 接受，不证明实际有物理震感；关闭/不支持/后台不播放。`14600101` 表示系统触感反馈关闭或振动服务忙，预览可直接重试 |
| `getAstronomyCalendarEvents` | `YYYY-MM` 或 `{year,month,startJD,endJD}` | 本地节气/月相/目录流星雨极大/行星合冲及大距；字符串为 UTC 月，JSON 可给本地月的 UT 边界，不改变星图时间 |
| `setCalendarMonth` | `YYYY-MM` | 发起月历加载；随后查询 `getCalendarState` 的 loaded/loading/error 判定完成 |
| `getCalendarState` | 空 | 当前月份、日期网格、事件、选择与提醒结果 |
| `selectCalendarDay` | 1–当月天数 | 选择当天事件 |
| `selectCalendarEvent` | 当前月事件 ID | 显示事件详情，不改变模拟时间 |
| `remindCalendarEvent` | 当前月事件 ID | 返回真实系统排程结果；过去事件、静默时段、授权/权益问题为失败 |
| `viewCalendarEvent` | 当前月事件 ID | 使用已有时间过渡前往事件时刻；命令接受不表示过渡已结束 |
| `loadMoreCalendarEvents` | 空 | 追加下一月；查询 loadingMore/throughYear/throughMonth 验证完成 |
| `closeCalendarEvent` | 空 | 返回已载入的图文事件时间线 |
| `getNotificationSubscriptionState` | 空 | 读取偏好、分类状态、真实排程结果及错误 |
| `setNotificationSubscription` | `astronomy|on/off` 或 `satellite|on/off` | 等待持久化及分类重排；失败回退/取消失败均返回 ok:false |
| `setNotificationQuietHours` | JSON `{enabled,startMinutes,endMinutes}` | 分钟为 0–1439 整数；保存静默时段并返回实际结果，仅前台且隐私已同意可用 |

`openUiPanel calendar` 打开图文时间线；`openUiPanel settingsPrivacy` 打开触觉/通知设置。天象日历已叠加日月食、卫星过境、保存凌掩/掩星、火箭/再入与云端动态事件，流星雨时间为目录模型估算。卫星订阅传显式真实历元 `startJD`，原生 `getPassPredictionsAtEpoch()` 以只读方式独立预测（OEM 优先、窗口外回退 TLE/SGP4）；`explicit_epoch_prediction_unsupported` 仅保留为兼容失败封闭，不回退到修改模拟时间的旧预测器。提醒 CLI 与界面共同读取本地偏好，保留系统 ID、事件时刻和返回路由；不可用时明确失败，不能把“请求已接收”当作提醒生效。日历详情当前没有专用语义滚动命令（`setAstroScroll` 仅用于天文计算面板），真机验证详情下方操作按钮时使用 `uitest uiInput swipe` 手势滚动后按 `ohos-ui-dump` 边界命中；详见 `specs/HAPTIC-FEEDBACK-TRIAL.md`、`specs/ASTRONOMY-CALENDAR.md`。

## PC 响应式布局与触控诊断

```bash
node scripts/stellarium-cli.mjs --command getUiLayout --json
node scripts/stellarium-cli.mjs --command setUiLayoutMode --payload expanded --json
node scripts/stellarium-cli.mjs --command setUiLayoutMode --payload auto --json
```

`getUiLayout` 返回当前 ArkUI 画布尺寸、`compact/hover/expanded` 布局、覆盖模式和触摸坐标系。`setUiLayoutMode` 只用于测试和自动化复现，不改变系统窗口的真实尺寸；PC 窗口大小仍由 HarmonyOS/桌面窗口管理器调整。正式使用应恢复 `auto`。
