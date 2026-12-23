# 帮助中心、知识图谱与小艺辅助系统设计

- 日期：2026-12-14
- 状态：设计文档（待实施；未改代码、未提交）
- 适用工程：`harmonyos/`（ArkTS 侧）
- 约束前提：
  1. 目前为**个人开发者主体**；
  2. **不自建、不自购付费云服务**（不申请自建服务器、云函数、MCP 公网服务或付费大模型 API）；
  3. 继续遵守仓库的离线优先、隐私同意、联网台账与模块边界约定（`AGENTS.md`、`docs/harmonyos/NETWORK-INVENTORY.md`）。

---

## 0. 结论摘要

1. **「更多 → 帮助」应该做，但定位是“任务式帮助中心”**：用可执行的界面引导解决“怎么做”，用本地知识图谱与知识卡解决“是什么/有什么关系”，权威外链作为二级延伸阅读；不把桌面版说明书完整搬进应用。
2. **知识内容采用三源分工，不互相替代**：
   - **应用内知识图谱（离线、结构化、可追溯）**：负责确定的实体/关系、应用内操作知识和“与我的观测记录相关”的内容；
   - **权威链接（用户主动点击、系统浏览器打开）**：负责深度、原始、更新频繁的专业资料与出处核验；
   - **小艺泛化在线搜索（在线、由华为侧提供）**：负责开放域、长尾、时效性问题；在应用内经**小艺开放平台单 Agent（LLM 模式）+ 官方文档示例中的「AI联网增强」能力**提供，不自建搜索服务。
3. **个人开发者阶段的小艺路径**：
   - 可以走 **Agent Framework Kit 的应用内 `FunctionComponent` + 小艺开放平台已上架智能体**，应用内入口显式点击、登录华为账号且联网时可用；不需要自建云服务；
   - **Intents Kit（意图框架）的意图能力申请与注册明确仅面向企业开发者**，个人阶段不能走“系统小艺对话/小艺搜索/小艺建议直接调用应用意图”的完整路径；设计保留适配层，将来切换企业主体即可接入；
   - 平台“端插件”、云 A2A、MCP、ArkAF Skill / 端侧 A2A 分别受个人主体政策、云侧服务、API 版本（24/26）约束，列为待实测或后续阶段，不作为首期依赖。
4. **所有可执行动作仍统一收敛到现有命令桥**：帮助引导、本地指令、未来的小艺端插件/意图都调用同一套 `CommandPort`/CLI 能力；不新增第二套业务逻辑。

---

## 1. 现状与约束核对

### 1.1 应用现状（可直接复用）

| 现有基础 | 位置 | 设计用途 |
| --- | --- | --- |
| 帮助面板为静态文本 | `harmonyos/ets-source/panels/panels/HelpPanel.ets` | 改为帮助中心首页 + 任务/知识卡内部路由 |
| 「更多」已有帮助入口 | `harmonyos/ets-source/common/derive/actions.ets`（`panel: 'help'`） | 不新增一级面板入口 |
| 交互式天文导览 | `common/derive/AstronomyGuide.ts`、`capability/GuideController.ets`、`panels/guide/GuideLibrary.ets` | 借鉴状态机、步骤命令执行、开始/停止/恢复；其内容是天区导览，不是界面操作教练 |
| 语义 CLI / 命令桥 | `docs/harmonyos/CLI.md`、`harmonyos/ets-source/qability/QAbility.ets` 的 `skyinstrument.cli.*`、C++ 命令目录 | 所有帮助/助手动作最终映射到既有命令 |
| 外链安全出口 | `MainWindowNativeNode.ets` 的 `openExternalUrl()`（URL 安全校验 + 系统浏览器 `ohos.want.action.viewData`） | 权威链接统一出口 |
| 对象详情/天象/星空文化数据 | `getSelectedObjectInfo`、`getObjectDetailModel`、`getTonightEvents`、`getWutTargets`、`getAlmanac`、`getSatellitePasses`、`getMeteorShowers`、`getSkyCulture*`、`common/derive/SkyCultureStoriesZh.ts`、观测计划/记录存储 | 知识图谱的引擎侧与编辑侧数据锚点 |
| 联网台账 | `docs/harmonyos/NETWORK-INVENTORY.md` | 外链、小艺智能体等新增联网行为必须登记 |
| 构建配置 | `harmonyos/build-profile.json5`（`compatibleSdkVersion 6.1.0(23)`、`compileSdkVersion 26.0.0`） | API 20 的能力可用；API 24/26 能力需运行时门控 |

### 1.2 平台与账号约束（个人开发者视角）

> 官方约束核对自本机 `devecocli docs`（DevEco 本地文档）与华为官方文档索引 `docs-celia.txt`；链接见第 6 节。

| 能力 | 个人开发者可行性 | 关键约束与官方依据 |
| --- | --- | --- |
| 本地帮助/交互引导/知识图谱/离线搜索 | ✅ 可用 | 纯本地，无新权限、无联网 |
| 权威外链（系统浏览器打开） | ✅ 可用 | 只做用户主动跳转；需登记联网台账；复用现有 `openExternalUrl()` |
| **Agent Framework Kit：`FunctionComponent` 拉起小艺开放平台智能体** | ✅ 设计上可行，需平台实测与审核 | `FunctionComponent` / `FunctionController` 起始 API 20；<br>当前支持 Phone、Tablet（2in1 需隐藏/回退）；仅中国境内（港澳台除外）；不支持模拟器；<br>要求设备已登录华为账号且联网（`isAgentSupport` 错误码包含隐私协议未同意、未登录华为账号、网络错误）；<br>智能体需已上架并完成**关联应用**（包名、AppID 一致；关联应用文档指出需**手动签名**，自动签名会导致 AppID 不一致）；<br>文档：`hmaf-introduction`、`hmaf-function`、`hmaf-function-component`、`faqs-agent-framework-3`、`faqs-machine-learning-1` |
| 小艺开放平台**单 Agent（LLM 模式）+ 知识库 + 「AI联网增强」插件** | ✅ 无需自建云服务（平台配额/计费以平台为准） | 官方《单Agent模式》文档给出了添加「AI联网增强」插件做联网搜索的完整案例；知识库由平台托管，需创建、测试并发布；<br>文档：`quickstart-0000002762985731`、`llm-mode-gent-0000002762843985`、`create-a-knowledge-base-0000002471344153`、`test-and-publish-the-knowledge-base-0000002471264281`、`add-knowledge-base-in-intelligent-agents-0000002437625898` |
| 小艺开放平台**工作流模式** | ✅/可选 | 适合固定多步骤流程；平台能力对照中知识库主要由单 Agent 模式支持（以平台当前版本为准）；<br>文档：`workflow-mode-agent-0000002733284470` |
| 小艺开放平台**端插件**（让智能体调用设备侧应用能力） | ⚠️ 待实测 | 官方文档说明了端插件的创建、权限管控与 `insight_intent.json`/`InsightIntentExecutor` 端侧实现；当前平台对个人开发者创建端插件的限制据官方开发者问答已放开，但可能随政策/审核变化，需上线前用真实账号实测。若不可用，降级为“智能体只问答，不直接操作星图”；<br>文档：`end-plug-in-0000002763006531`、`create-side-plug-in-0000002733447008`、`end-plug-in-permissions-0000002763006535`、`bpta-agent` |
| **Intents Kit / 意图框架**（系统小艺对话/搜索/建议调用应用意图、意图装饰器、`InsightIntentUIExtensionAbility`、`JumpFunctionPage`） | ❌ 个人阶段不可申请 | `intents-introduction` 明确：**仅面向企业开发者，个人开发者无法进行意图能力申请和注册等操作**；另需 AGC 能力申请、真机调试、AppGallery 上架、小艺开放平台意图注册审核。设计保留能力注册表与适配层，企业主体后接入；<br>文档：`intents-introduction`、`intents-access-flow`、`intents-kit-listing-standard-protocol`、`js-apis-app-ability-insightintentdecorator` |
| 小艺开放平台**云插件 / MCP** | ❌ 当前约束下不采用 | 云插件 / MCP 需要公网 HTTPS/WSS 服务与自建后端，与“不自建付费云服务”冲突；MCP 还需审核；<br>文档：`intents-kit-listing-mcp-protocol`、`faqs-agent-framework-6` |
| 云 A2A / 端侧 A2A / AgentExtensionAbility / ArkAF Skill | ⏳ 后续阶段 | A2A 与云侧智能体/云服务相关；ArkAF Skill 从 API 26 起，AgentExtensionAbility 从 API 24 起；当前 `compatibleSdkVersion` 为 6.1.0(23)，需按运行 API 做能力门控；<br>文档：`arkaf-overview`、`arkts-skill-development-guide`、`agent-overview`、`agent-extension-ability`、`hmaf-a2a-dev-guide` |
| Core Speech Kit 离线语音识别/播报 | ✅ 可选 | 语音识别支持中文普通话、离线模型、需麦克风权限与隐私说明；仅中国境内；非小艺在线能力；<br>文档：`core-speech-introduction`、`hms-ai-speechrecognizer` |
| Natural Language Kit 分词/实体抽取 | ✅ 可选 | 端侧文本处理，可辅助本地帮助搜索/简单查询解析；<br>文档：`natural-language-introduction` |
| Data Augmentation Kit RAG / `localChatModel` | ⚠️ 不作为基线 | `localChatModel` 文档说明当前仅支持 PC/2in1；RAG 需要模型与知识库，Phone/Tablet 基线不依赖；<br>文档：`data-augmentation-rag-overview`、`dataaugmentation-localchatmodel` |

**结论：**个人开发者阶段的主路径是“**离线帮助/知识图谱 + 权威外链 + 应用内 `FunctionComponent` 拉起小艺平台智能体做泛化在线问答**”；不依赖自建云服务；不把 Intents Kit、端插件、云插件、A2A、Skill 当作首期必需条件。

---

## 2. 帮助中心设计（更多 → 帮助）

### 2.1 信息架构

保持单一顶层面板 `activePanel === 'help'`，内部用 `HelpStore` 维护子页面（首页 / 任务页 / 知识卡页 / 搜索），避免新增多个顶层面板导致三处路由表与 `.id()` 契约扩散。

```
帮助（HelpPanel）
├─ 搜索框：想做什么？例如“找到土星”“今晚看什么”“记录一次观测”
├─ 快速开始
│   ├─ 3 分钟上手（首次启动可选触发，可重播）
│   └─ 按场景浏览：基础观星 / 找天体 / 时间与地点 / 观测计划与记录 / 分享与望远镜 / 显示与设置
├─ 任务卡列表（首期 8～12 个）
│   └─ 目标一句话 + 预计步骤数 + [开始引导] + [看图文] + [相关知识]
├─ 知识图谱入口（离线知识卡、相关实体）
├─ 延伸阅读（权威链接，二级入口）
└─ 问小艺（在线增强，显式点击；不可用时明确置灰/隐藏并回退本地搜索）
```

每个任务卡关联：
- 步骤列表（可执行引导或图文）；
- 知识图谱节点 ID 列表（例如 `kg:concept:apparent-magnitude`、`kg:object:M31`）；
- 少量权威链接（可空）；
- 可选上下文：“相关面板”用于面板内 `?` 帮助直接定位。

### 2.2 任务数据模型

建议放在纯数据层（`common/derive/help/*` 或由内容脚本生成的 JSON，见 §4.6），不 import store/NAPI：

```ts
interface HelpTask {
  id: string;                 // 'find-object'
  category: string;           // 'basics' | 'observing' | ...
  titleKey: string;           // I18n key 或内容包 key
  goalKey: string;
  panelHint?: string;         // 关联面板名，用于上下文帮助
  steps: HelpStep[];
  knowledgeIds: string[];     // 知识图谱节点
  linkIds: string[];          // 权威链接注册表 ID（白名单）
  version: number;
}

interface HelpStep {
  kind: 'command' | 'anchor' | 'read' | 'wait';
  textKey: string;
  command?: { name: string; payload: string }; // 仅允许白名单命令
  anchorId?: string;          // 现有 .id() 契约
  waitFor?: 'tap' | 'manual';
}
```

首期任务示例（具体命令与锚点以实施时命令目录/UI contract 为准）：

| 任务 ID（建议） | 目标 | 主要复用命令/面板 | 关联知识 |
| --- | --- | --- | --- |
| `find-object` | 找到并认识一颗星 | `openUiPanel search` / 搜索面板操作、`searchObject`、`moveToSelected` | `kg:concept:apparent-magnitude`、目标对象节点 |
| `tonight-sky` | 看看今晚适合看什么 | 今晚推荐/年历面板（现有 `getTonightEvents` / 日历数据） | 流星雨、月相、行星可见性概念 |
| `set-time-place` | 调整时间与观测地点 | 时间/位置面板；不做自动修改 | 时区、地平坐标、恒星时 |
| `start-guide` | 体验交互式天文导览 | `startGuide`（沿用 `GuideController`） | 导览相关星座/天体 |
| `plan-and-record` | 制定观测计划并记录一次观测 | `openUiPanel observing` + `setObservingTab` | 观测记录、目标高度、暗夜窗口 |
| `telescope-eyepiece` | 使用望远镜/目镜辅助 | 望远镜/目镜面板（只打开，不自动连接设备） | 视场、倍率、极限星等 |
| `night-display` | 夜间模式与显示图层 | 快捷面板 / 图层设置 | 星等、光污染、大气消光 |
| `share-record` | 截图/分享观测记录 | 观测分享入口（需用户主动操作） | 观测记录格式与分享链接 |

### 2.3 交互式界面引导机制

与现有 `AstronomyGuide`（天区导览）分开实现，避免把“会修改星图时间/视角/隐藏面板”的导览逻辑套到界面教学上。

- **数据**：`HelpTask`/`HelpStep` 纯描述（§2.2）。
- **状态**：`state/HelpStore.ets`（`@Observed`）：当前子页、任务/步骤、搜索词、结果、本地完成标记；不 import UI/NAPI，只整体赋值。
- **控制器**：`capability/HelpController.ets`：
  - 推进步骤、调用 `CommandPort` 执行白名单 UI/桥命令；
  - 通过最小 `HelpHostHooks` 回注 UI 效果（打开面板、高亮锚点、`flashHint`、`animateTo`、恢复进入前状态）；
  - 不 import ArkUI/`@ohos.*`/`getUIContext()`；不持有整个 store；定时器如需使用由控制器自持 start/stop。
- **UI**：`panels/panels/HelpPanel.ets` + `panels/help/**`：
  - `HelpHome` / `HelpTaskView` / `KnowledgeCard` / `KnowledgeLinks` 等组件；
  - 高亮层为宿主级薄 overlay，按 `.id()` 锚点定位；**不得**把宿主 `@Builder` 传入子组件（会触发整页渲染/退出问题，见 `AGENTS.md` §13.1 规则 9）；
  - 改动任何 UI 后运行 `node scripts/check-ohos-ui-contract.mjs`，不得改锚点名称或随意删除既有锚点。
- **行为约束**：
  - 一次只进行一个任务；任何时刻可退出并恢复进入前的面板/时间/陀螺仪快照；
  - 不自动执行删除记录、分享、连接望远镜、修改地点/时间等变更操作，只指向入口或让用户亲自完成；
  - 步骤命令如果失败，停在当前步骤并给出 `flashHint`，不静默跳过；
  - 本地完成状态仅存本机 Preferences，不上传、不做远端统计。

### 2.4 帮助中的知识入口

- 每个任务步骤/结束页可展示“相关知识”卡片（来自知识图谱节点），点击进入知识卡或展开内联摘要；不跳离当前引导状态，返回后继续。
- 任务卡与知识卡都可包含“延伸阅读”区：**先显示本地摘要与出处说明，再提供权威原文按钮**；外链在用户点击后通过系统浏览器打开（复用 `openExternalUrl()`）。
- 帮助首页“问小艺”入口只做在线增强：调用前显示联网/隐私说明；离线或智能体不可用时降级为本地搜索，不阻塞帮助主流程。

### 2.5 首期内容与验收

- 首期范围：8～12 个任务、15～25 张本地知识卡、不超过 20 个权威链接（宁少勿滥，均可核验）。
- 验收：
  - 飞行模式可完成全部任务引导、知识卡阅读与本地搜索；
  - 每个任务步骤通过 `node scripts/check-ohos-command-catalog.mjs` 与 UI contract 检查；
  - 无障碍文本完整；手机/平板窄宽屏可滚动、不遮挡关键操作；
  - 外链页在联网台账有登记，且断网/浏览器不可用有提示。

---

## 3. 知识体系设计

### 3.1 三源职责边界

| 维度 | 应用内知识图谱（离线） | 权威链接（二级外链） | 小艺泛化在线搜索（在线） |
| --- | --- | --- | --- |
| 解决的问题 | 应用内操作知识；实体/概念的确定事实与关系；与用户观测记录/计划的关联 | 深度阅读、原始出处、机构最新专业资料 | 开放域、长尾、时效性强、图谱未收录的问题 |
| 数据形态 | 版本化结构化数据（节点/边/属性/出处），随包发布 | 白名单链接注册表（标题、机构、节点映射、核验日期） | 小艺平台大模型 + 联网增强插件返回的对话式回答 |
| 刷新方式 | 随应用版本更新；编辑审核后发版 | 随应用版本更新；发版前人工核验 | 平台实时检索；结果不写入本地图谱 |
| 网络/隐私 | 完全离线；个人观测图谱仅存本地 | 应用不发起请求；点击后由系统浏览器直接访问目标网站 | 用户显式点击；问题与对话发送至小艺/华为侧云端处理 |
| 可靠性 | 高：有出处、可测试、可回退 | 高：来自指定权威机构；但可能链接失效 | 中：覆盖面广但可能不准确，必须标注“在线回答，仅供参考” |
| 应用角色 | 知识主页、知识卡、搜索、任务关联、记录关联 | “查看权威原文”按钮；不抓取正文入库（除有明确许可） | “问小艺”入口；不替代本地知识，不直接操作星图 |

**硬规则：**

1. 在线搜索回答**不自动写入**知识图谱、帮助内容或观测记录；内容更新只能走编辑审核与发版。
2. 任何应用状态、星历数值、今晚可见性必须由本地命令桥/引擎计算返回，不能由在线模型推算。
3. 权威链接只提供元数据与本地摘要，不内嵌 WebView、不在帮助页打开时预取、不自动抓取目标页面。

### 3.2 应用内知识图谱

#### 3.2.1 两层图

1. **公共知识图谱（随包、离线、可审计）**
   - 节点来自现有引擎对象/天象/星空文化数据 + 编辑整理的概念与帮助任务；
   - 以稳定 ID 与应用内对象关联，不依赖本地化显示名。
2. **个人观测图谱（本机、用户数据，绝不上传）**
   - 由观测计划、观测记录、完成/进行中的导览、最近查看对象派生；
   - 与公共图叠加展示（例如“你记录过 2 次”“在你的计划中”“相关导览”），可清空、不参与任何联网请求。

#### 3.2.2 节点与边

| 类型 | 示例 ID | 说明 |
| --- | --- | --- |
| `solar_system_body` | `kg:object:Saturn` | 行星/卫星/太阳/月球，映射引擎英文名/ID |
| `star` / `constellation` / `deep_sky_object` / `satellite` | `kg:object:M31`、`kg:constellation:And` | 引擎可搜索对象；`engineRef` 指向引擎标识/目录号 |
| `event` | `kg:event:meteor-shower:quadrantids` | 流星雨、日月食、节气等；数值结果仍由现有命令实时计算 |
| `sky_culture` | `kg:culture:modern` | 星空文化图谱/故事（遵守 `AGENTS.md` 文化与地域表述规范） |
| `concept` | `kg:concept:apparent-magnitude` | 天文/观测概念，作为知识卡与任务解释的最小单元 |
| `help_task` | `kg:help:plan-and-record` | 与帮助任务互链，不复制步骤正文 |
| `authoritative_link` | `kg:link:<id>` | 链接注册表条目，按来源与节点关联 |
| `observation_record` / `observation_plan`（个人层） | 本地记录 ID | 仅本地；以 `observed_by` / `planned_for` 连接到公共对象节点 |

主要边类型：
- `member_of`（M31 → 仙女座）、`part_of`（概念/天体层级）、`related_to`、`explains`（概念 → 对象/事件）、`visible_in`（对象 → 天区/季节/文化）、`has_help_task`、`featured_in_guide`、`has_authoritative_link`；
- 个人层：`observed_in`、`planned_for`、`viewed_in_guide`（全部本地派生）。

#### 3.2.3 数据结构与出处

```json
{
  "schemaVersion": 1,
  "contentVersion": "2026.12",
  "nodes": [
    {
      "id": "kg:object:M31",
      "type": "deep_sky_object",
      "names": { "zh_CN": "仙女座星系", "en": "Andromeda Galaxy" },
      "aliases": ["M31", "NGC 224"],
      "engineRef": { "engineId": "M31", "catalog": "Messier", "designation": "M31" },
      "summaryKey": "kg_m31_summary",
      "provenance": {
        "source": "engine+editorial",
        "attribution": "Stellarium 引擎目录与项目编辑内容",
        "editorialVersion": "2026.12",
        "reviewStatus": "reviewed"
      }
    }
  ],
  "edges": [
    { "from": "kg:object:M31", "to": "kg:constellation:And", "type": "member_of" },
    { "from": "kg:concept:apparent-magnitude", "to": "kg:object:M31", "type": "explains" }
  ]
}
```

约束：
- 显示名走本地化资源/内容包，稳定 ID 与语言无关；缺失语言回退 `zh_CN`/`en`。
- 每条编辑内容有出处/许可/编辑版本；引擎原始目录数据不在应用内二次改写事实；不批量复制未获许可的第三方正文。
- 文化与地域内容严格执行 `AGENTS.md`：中国相关表述使用官方术语；区分历史来源措辞与应用自身描述；保留作者/来源署名，不把作者第一人称当作应用口吻。
- 公开图谱只覆盖适合浅度用户的精选子集（首期可先做约 50～100 个对象、20～30 个概念、现有星空文化与导览关联）；未收录对象仍走引擎对象详情与搜索，不伪造长文。

#### 3.2.4 查询与使用场景

纯函数放 `common/derive/knowledge/*`（无 `this`、无 store 导入、无模块级可变状态）：
- `findKnowledgeForObject(engineNameOrDesignation)`：对象详情页“知识卡/相关概念”；
- `searchKnowledge(query, lang)`：帮助内的本地搜索，与引擎 `searchObject` 结果合并展示（对象结果 → 星图，概念结果 → 知识卡）；
- `knowledgeForHelpTask(taskId)`：帮助任务页的相关知识；
- `personalOverlay(objectId, records/plans)`：个人观测图谱叠加（由控制器/UI 传入只读快照，derive 层不读 store）；
- `linksForNode(nodeId)`：返回权威链接注册表条目，只用于渲染按钮，不在控制器里自动打开。

### 3.3 权威链接

#### 3.3.1 注册表结构

```json
{
  "id": "link:example-institution-m31",
  "titleKey": "kg_link_example_m31_title",
  "institution": "机构/项目名称",
  "url": "https://...",
  "language": "zh-CN",
  "nodeIds": ["kg:object:M31"],
  "topic": "galaxy",
  "summaryKey": "kg_link_example_m31_summary",
  "lastVerified": "2026-12-14",
  "reviewStatus": "approved",
  "domesticReachability": "已验证/待验证"
}
```

#### 3.3.2 交互与合规

- 知识卡先给出**本地摘要**（离线可用），再显示“查看权威原文”按钮；按钮文案明确将离开应用（系统浏览器）。
- 统一走 `openExternalUrl()`（已含 `checkExternalUrlSafety` + 系统 `ohos.want.action.viewData`）；不新增 WebView、第三方 SDK 或 URL 预取；打开失败用 `flashHint` 提示，不改变当前页面。
- 每个新增来源/URL 必须在 `docs/harmonyos/NETWORK-INVENTORY.md` 登记：触发方式（用户点击）、默认状态（不自动请求）、外发字段（应用不发送；浏览器访问目标站会携带常规请求信息如 IP/UA）、隐私告知、超时/失败回退、国内可达性与镜像评估。
- 候选来源优先选择：国家级天文机构/天文馆/学会的公开科普页、国际天文组织与航天机构官方任务/科普页、项目官方文档等。**具体 URL 必须经编辑核验后写入注册表**，不把第三方聚合站或未授权转载页作为权威来源。
- 链接治理：每季度/每次发版前核验可达性、标题与归属；失效时隐藏按钮或替换，不破坏本地摘要。离线环境不进行网络检查；开发期可选手动脚本检查但不属于应用运行时行为。

### 3.4 小艺泛化在线搜索

#### 3.4.1 平台机制（不依赖自建云服务）

- 在**小艺开放平台**创建**单 Agent（LLM 模式）**智能体（官方文档 `quickstart-0000002762985731` / `llm-mode-gent-0000002762843985`）；
- 官方《单Agent模式》文档提供了添加**「AI联网增强」**插件进行联网搜索、总结回答的完整示例；具体插件名称、可用性与审核要求以平台当前控制台为准；
- 把应用导出的帮助任务与知识卡精简文本上传为平台**知识库**并发布（`create-a-knowledge-base-0000002471344153`、`test-and-publish-the-knowledge-base-0000002471264281`），用于回答应用操作与已收录天文概念，减少在线搜索的随意性；
- 无需自建服务器、云函数、MCP 或大模型 API；平台侧配额、审核与潜在计费政策以华为平台当前规则为准，接入前需在平台确认。

#### 3.4.2 应用内入口与可用性

- 入口：帮助面板“问小艺”、知识卡底部“问小艺：解释这个概念”、对象详情“问小艺：这个天体是什么”；均由用户显式点击。
- 使用 `AgentFrameworkKit` 的 `FunctionComponent`（`hmaf-function` / `hmaf-function-component`），可先通过 `FunctionController.isAgentSupport(context, agentId)` 查询可用性；不可用时显示原因并回退本地帮助搜索。
  - 常见错误码：`1022400011` 未同意隐私协议、`1022400012` 未登录华为账号、`1022400013` 网络错误、`1022400014` 内部错误。
- **上下文最小化**：`options.queryText` 只在初始化时生效。仅传用户问题文本，或经用户确认的当前选中天体名称等最小上下文；**不传观测地点、经纬度、时间设置、观测记录/计划历史、SN/UDID、账号信息**。组件参数变化需重新初始化组件实例（用条件渲染切换），不试图动态修改 `options`。
- 入口显示条件：联网构建、已同意当前隐私协议、设备为 Phone/Tablet（`FunctionComponent` 当前支持范围）、非模拟器不强制拦截但不可用提示；离线构建隐藏在线入口；2in1 回退本地帮助并说明原因。
- 结果标识：智能体回答开头/结尾需声明“来自小艺在线回答，仅供参考”；涉及星图状态、星历数值时提示以应用内本地计算为准；不自动执行星图动作（个人阶段没有意图执行通道）。

#### 3.4.3 智能体角色与边界（建议提示词要点）

- 身份：星象仪（Stellarium for HarmonyOS）的使用与天文知识助手。
- 应用操作问题：优先基于已加载的平台知识库回答；明确说明入口路径；不编造应用不存在的功能。
- 已收录天文实体/概念：优先使用知识库内容回答；不编造数值；不推测用户当前星图状态。
- 超纲/时效性问题：使用平台提供的联网增强能力搜索并总结；注明信息为在线查询结果、可能随时间变化。
- 不索要或记录用户位置、账号、设备标识、观测历史；不提供星图直接操控承诺；遇到需要应用内操作/观测记录时，引导用户回到应用的帮助/本地功能。

### 3.5 查询路由与降级

```
用户提问 / 点击知识入口
├─ 关于本应用操作、本机记录、当前已选对象状态
│    └─ 本地 Help / 个人观测图谱 / 引擎命令（离线）
├─ 命中本地知识图谱节点
│    ├─ 展示本地知识卡（离线）+ 可执行入口（帮助任务/星图/详情）
│    └─ 需深入阅读 → 用户点击权威链接 → 系统浏览器
├─ 未命中且属于开放域 / 时效性 / 长尾问题
│    └─ 用户点击“问小艺” → 小艺平台智能体（平台知识库 + AI联网增强）
└─ 离线 / 未登录华为账号 / 智能体不可用
     └─ 本地搜索与知识卡；明确提示在线能力不可用，提供稍后重试或复制问题
```

路由职责由控制器/纯函数完成，不让 UI 组件自行 scattered 判断；具体示例：

| 用户需求 | 首选来源 | 降级 |
| --- | --- | --- |
| “怎么记录一次观测？” | 本地帮助任务 `plan-and-record` | 本地常见问题 |
| “M31 是什么/属什么星座？” | 本地知识图谱 + 引擎对象数据 | 对象详情结构化字段 |
| “我记录过哪些目标？” | 本地个人观测图谱/观测记录 | 空状态提示 |
| “今晚适合看什么？” | 本地 `getTonightEvents`/年历计算 | 离线显示已计算快照与原因 |
| “今年象限仪座流星雨几点极大？” | 若本地有数据 → 本地计算；否则“问小艺”在线 | 本地知识卡摘要/提示联网 |
| “最近有什么天文新闻/新发现？” | “问小艺”泛化在线搜索 | 提示需要联网 |
| “为什么星星会闪烁？” | 本地概念卡（若已收录） | 未收录时“问小艺” |

---

## 4. 小艺辅助系统架构

### 4.1 总体架构（个人开发者阶段 + 未来企业扩展位）

```
                 ┌──────────────────────────────────────────────┐
                 │            用户界面（ArkUI 面板）              │
                 │ HelpPanel / 知识卡 / 对象详情 / 问小艺入口     │
                 └───────────────┬──────────────────────────────┘
                                 │ 回调/只读 props（薄装配）
                 ┌───────────────▼──────────────────────────────┐
                 │ 状态层：HelpStore / AssistantStore(@Observed) │
                 └───────────────┬──────────────────────────────┘
                                 │
      ┌──────────────────────────┼───────────────────────────────┐
      ▼                          ▼                               ▼
 HelpController           AssistantController             知识纯函数层
 (任务引导/状态恢复/      (本地搜索路由/在线入口门控/       common/derive/knowledge
  白名单命令执行)          隐私提示编排)                    (图谱查询/链接查询)
      │                          │                               │
      │ CommandPort              │ XiaoyiAgentPort               │
      ▼                          ▼ (bridge/ohos 具名实现)        │
 现有 C++ 命令桥         AgentFrameworkKit FunctionComponent    │
 (CLI/星图/观测/年历)     + FunctionController.isAgentSupport   │
                                 │
                                 ▼
                     小艺开放平台智能体（平台托管）
                     ├─ 单 Agent（LLM 模式）
                     ├─ 平台知识库（由应用内容源导出上传）
                     └─ AI联网增强（官方单Agent模式示例能力）
                     
 内容源（版本化）：
 任务/知识卡/概念 → 打包进 HAP（离线） + 构建脚本导出知识库文件（人工上传平台）
```

**个人阶段不包含**：Intents Kit 意图注册、系统小艺对话/搜索/建议入口、`InsightIntentUIExtensionAbility`、端插件（待实测可选）、云插件、MCP、A2A、ArkAF Skill。能力注册表与网关先作为本地/未来接口设计（§4.2），不启用平台注册。

### 4.2 能力注册表与安全网关（本地现在可用，未来平台复用）

即使个人阶段小艺不能直接调用应用能力，也建议先把“能力目录”做出来，供帮助引导、本地搜索/指令、未来端插件/意图共用。

```ts
interface AssistantCapability {
  id: string;                 // 'show-tonight-sky'
  titleKey: string;
  llmDescription: string;     // 给模型/意图注册使用的边界与示例
  keywords: string[];
  parameters: object;         // JSON Schema
  risk: 'readonly' | 'navigate' | 'mutating' | 'sensitive';
  requiresConfirm: boolean;
  plan: Array<{ command: string; payload: string }>; // 仅映射已有命令
}
```

首批能力（内部本地路由现在可用；未来再映射为意图/端插件工具）：

| 能力 | 风险 | 映射到现有能力 | 是否需应用内确认 |
| --- | --- | --- | --- |
| `OpenHelpTopic` | 导航 | 打开帮助面板并定位任务/知识卡 | 否 |
| `ShowTonightSky` | 导航/只读 | 打开今晚推荐/年历相关页 | 否 |
| `SearchCelestialObject` | 导航 | `searchObject` + `moveToSelected`（+ `setFOV`） | 否 |
| `ExplainSelectedObject` | 只读 | `getSelectedObjectInfo` 等返回结构化数据 | 否 |
| `StartAstronomyGuide` | 导航 | `startGuide` | 否 |
| `OpenObservationPlanner` | 导航 | 打开观测面板对应页签 | 否 |
| `PlanObservationTarget` / `RecordObservation` | 变更 | 写入观测计划/记录 | **是** |
| `SetObserverLocation` / `SetSimulatedTime` | 变更/敏感 | 建议仅打开面板预填，用户确认 | **是** |

原则：
- 不把数百条 CLI 命令暴露给模型；只暴露少量高层能力；
- 参数白名单校验；结果返回 `{ok, code, message, data}`；失败可解释；
- 变更/敏感操作必须应用内确认；模型不能直接执行；
- **注意**：`QAbility.ets` 当前通过导出 Want 的 `skyinstrument.cli.command`/`payload` 执行 CLI，代码中未见调用方校验。**不要把这条件调试通道直接当成正式意图/第三方入口**；未来若通过端插件/意图接入，应经独立 `AssistantGateway` 做来源、参数、白名单与确认校验。

### 4.3 小艺智能体设计（个人阶段可落地部分）

#### 4.3.1 模式与能力

- **编排模式**：选择**单 Agent（LLM 模式）**（支持知识库；可按平台能力使用插件；官方《单Agent模式》演示了添加「AI联网增强」插件做联网搜索）。
- **知识库**：上传由应用内容源导出的帮助任务摘要、知识卡、术语表（Markdown/文本文件，人工在平台创建/发布知识库）。平台托管，无需自建服务器。
- **插件**：仅使用平台提供/文档示例中的联网增强能力；**不创建云插件、不配置 MCP 服务器**（避免自建公网服务）。端插件在个人阶段仅作实测可选，不进入首期。
- **提示词**：按 §3.4.3 约束；要求区分“本地知识库回答 / 在线搜索回答 / 应用内不可由助手执行的操作”。
- **发布**：按平台审核规范提交（`audit-specifications-0000002469548113`）；应用与智能体完成**关联应用**（`related-applications-0000002437785706`），关联应用使用的签名/AppID 与发布包保持一致（手动签名，避免自动签名导致 AppID 变化）。智能体未上架/未关联会报“智能体未授权给该应用”（`faqs-agent-framework-3`）。

#### 4.3.2 应用内拉起与状态机

```
帮助页/知识卡/对象详情
  └─ 用户点击“问小艺”
       ├─ 检查：联网构建？隐私同意？Phone/Tablet？网络？
       ├─ 首次/会话前隐私提示（说明问题将发送到小艺云端处理，可取消）
       ├─ AssistantController.checkAgentSupport() → XiaoyiAgentPort（isAgentSupport）
       │     ├─ 不可用（未登录/网络/隐私/内部错误）→ 本地回退提示
       │     └─ 可用 → 渲染 FunctionComponent(agentId, options.queryText)
       └─ agentDialogOpened / agentDialogClosed 仅用于本地状态展示
```

- `FunctionComponent` 参数仅初始化生效：不同入口/预设问题使用不同实例（条件分支重建），不在运行中修改 `options`。
- 只监听 `FunctionController` 的 `on('agentDialogOpened')` / `on('agentDialogClosed')`；不要假设存在后台静默调用或程序化关闭接口（官方 FAQ 说明 `queryText` 未生效时检查关联应用与登录/联网状态：`faqs-machine-learning-1`）。
- `agentId`、提示文案等配置放 `common/derive` 或构建配置，不散落在 UI 组件中；上线前替换为正式 AgentID（参考 `faqs-agent-framework-5`）。

### 4.4 个人开发者接入步骤（不搭建付费云服务）

1. **准备应用**：确保 `com.joinother.skyinstrument` 在 AGC/华为开发者账号下已创建/上架；发布签名使用与 AGC 一致的**手动签名**配置（AGENTS/构建说明：签名材料不入库，使用本机配置；注意自动签名会导致 AppID 不一致）。
2. **创建智能体**：登录小艺开放平台（平台入口见 §6.2），创建单 Agent（LLM 模式），按官方快速开始与单 Agent 模式文档配置角色指令、开场对话、预置问题。
3. **准备并发布知识库**：用 `scripts/build-ohos-help-content.mjs`（规划中，见 §4.6）从帮助/知识图谱内容源导出上传文件；在小艺开放平台创建知识库 → 测试并发布 → 在 Agent 中添加知识库。
4. **添加联网增强**：按《单Agent模式》官方文档示例添加「AI联网增强」插件（平台当前可用性与名称以控制台为准），配置输入/输出参数与提示词。
5. **关联应用**：在 Agent 编排页关联应用，核对包名/应用名/AppID 与 HAP 一致并开启关联；保存后重新发布 Agent。
6. **真机测试与审核**：真机（HarmonyOS 5.1.0 Release+，小艺 App 版本满足平台要求）完成调试与真机测试；提交端侧/智能体审核（以平台要求为准）。
7. **应用端门控**：`FunctionComponent` 入口按 §4.3.2 门控；上线前在 `NETWORK-INVENTORY.md` 增加条目并更新隐私说明；离线构建隐藏入口。

### 4.5 数据、隐私、联网台账与安全

#### 4.5.1 各入口外发边界

| 入口 | 触发 | 默认状态 | 应用外发字段 | 隐私/门禁 | 失败回退 |
| --- | --- | --- | --- | --- | --- |
| 本地帮助/知识图谱/个人观测图谱 | 用户进入帮助或点击知识项 | 离线可用 | 无 | 无 | 不适用 |
| 权威链接 | 用户点击“查看权威原文” | 不自动请求；默认只显示本地摘要 | 应用不发送；系统浏览器访问目标网站（IP/常规请求头由浏览器处理） | 明确说明将打开外部浏览器；目标站受其隐私政策约束 | 浏览器不可用/被拦截时 `flashHint`，保留本地摘要 |
| 小艺智能体（泛化在线搜索） | 用户点击“问小艺”并确认提示 | 不自动拉起；离线构建隐藏 | 用户输入的问题/对话；经用户确认的最小上下文（如选中天体名称）；不发送 SN/UDID、账号、位置、观测历史、时间设置 | 已有隐私同意 + 在线说明；需登录华为账号；仅中国境内；Phone/Tablet | 未登录/网络错误/不可用 → 返回本地搜索与知识卡 |

#### 4.5.2 联网台账（`docs/harmonyos/NETWORK-INVENTORY.md`）新增条目模板

- **权威知识外链**：触发=用户点击知识卡“查看权威原文”；默认=不请求；外发=无（应用侧）；承载=系统浏览器；隐私告知=帮助页说明；超时/回退=浏览器不可用提示；国内镜像评估=逐来源记录可达性；列出来源站点的白名单域名/URL 清单。
- **小艺智能体在线问答**：触发=用户点击“问小艺”并通过在线提示；默认=关闭/不自动；外发=用户输入与对话、可选最小上下文（明确字段）；不发送字段清单；隐私同意=当前隐私协议 + 在线说明；超时/回退=本地知识搜索；国内服务=华为小艺平台（境内）。
- **平台知识库同步**：仅发布时由开发者人工上传导出文件，应用运行时不联网同步；不属于运行时联网行为，但需记录内容来源与版本。

#### 4.5.3 安全与内容治理

- 不把通用 `skyinstrument.cli.*` Want 调试通道作为生产助手 API；正式入口必须经 `AssistantGateway` 白名单/确认。
- 外链白名单与 `checkExternalUrlSafety` 必须保留；不接受模型返回的任意 URL 直接打开；模型推荐链接不自动变为可点击外链。
- 在线回答标注来源与不确定性；不展示为本地计算/官方知识；不允许在线结果修改本地图谱/记录。
- 天文数值与用户状态只来自本地命令桥；在线问答不触碰星图状态。
- 内容编辑遵守 `AGENTS.md`：中国相关地理/民族/文化表述规范、来源署名、区分历史来源措辞与应用自身描述；知识图谱/知识卡需有编辑审校状态。
- 个人观测图谱仅本地存储、可清空、不上传；不新增设备标识/剪贴板读取/后台采集。

### 4.6 工程落点与代码边界（按 `AGENTS.md`）

| 层 | 建议位置 | 职责 |
| --- | --- | --- |
| 内容源（唯一来源） | `harmonyos/content/help/**`（或仓库约定位置） | Markdown/JSON 任务、知识卡、概念、链接元数据；构建脚本生成运行时资源与平台知识库导出；不含代码逻辑 |
| 运行时数据 | `harmonyos/ets-source/resources/rawfile/help/**`（生成或随包） | 离线内容包；schemaVersion/contentVersion |
| 纯数据/算法 | `common/derive/help/*`、`common/derive/knowledge/*`、`common/derive/assistantCapabilities.ets` | 任务表、知识图谱查询、链接/能力描述；无 `this`、无 store/NAPI |
| 状态 | `state/HelpStore.ets`、`state/AssistantStore.ets`（如需要） | `@Observed` 纯状态；无 UI/NAPI/CommandPort/定时器 |
| 控制器 | `capability/HelpController.ets`、`capability/AssistantController.ets` | 引导推进、搜索路由、可用性/隐私门控编排、状态恢复；不 import ArkUI/`@ohos.*`/`getUIContext()`；依赖通过端口/hooks |
| 平台适配 | `bridge/ohos/XiaoyiAgentPort.ets`、`bridge/ohos/KnowledgeLinkPort.ets`（如需）、可选 `CoreSpeechPort.ets` | `FunctionController`/`isAgentSupport`/系统浏览器/语音适配；具名类，无匿名对象字面量与 `as` |
| 意图入口（未来） | `ets/intents/*`、`insight_intent.json`（仅企业/端插件阶段） | 薄适配到 `AssistantGateway`；不复制业务逻辑；不可混淆 |
| 面板 UI | `panels/panels/HelpPanel.ets`、`panels/help/**`、可选 `panels/help/XiaoyiOnlineEntry.ets` | 帮助首页/任务/知识卡/链接按钮/`FunctionComponent` 入口；不把宿主 `@Builder` 传子组件；保持 `.id()` 语义 |
| 宿主 | `MainWindowNativeNode.ets` | 仅 overlay/面板路由与端口装配的薄接线，不增加功能方法簇 |

**内容构建脚本（规划）**：`scripts/build-ohos-help-content.mjs`
- 校验任务/步骤引用的命令名存在于命令目录、知识节点/链接 ID 引用完整、本地化文案键齐全；
- 生成 HAP 用 JSON/资源；
- 生成供小艺平台知识库上传的纯文本/Markdown 导出到 `build/`（不入库或不含敏感信息），并打印内容版本号；
- 不访问网络。

**测试（规划）**：
- `scripts/test-ohos-help-content.mjs`：任务/步骤/命令白名单/ID 引用/i18n/内容版本；
- `scripts/test-ohos-knowledge-graph.mjs`：节点关系、引擎映射、离线查询、个人叠加、回退语言；
- `scripts/test-ohos-assistant-router.mjs`：三源路由、离线/不可用降级、隐私门控（纯逻辑模拟）；
- 既有门禁：`node scripts/check-ohos-command-catalog.mjs`、`node scripts/check-ohos-ui-contract.mjs`、i18n 检查、`scripts/build-ohos-hap-windows.ps1 -SkipEngine -SkipDeploy -SkipResources`；
- 真机（接机后）：帮助任务走查、外链跳转、小艺智能体可用性/错误码/断网回退；不把模拟器结果当作意图/智能体验证。

### 4.7 分阶段路线图与验收

| 阶段 | 内容 | 依赖 | 验收标准 |
| --- | --- | --- | --- |
| **P0 本地帮助 + 知识图谱** | 帮助中心改版、8～12 任务卡、`HelpController` 界面引导、本地知识卡/概念/图谱、外链注册表与展示、内容构建/测试脚本 | 无新权限、无联网 | 飞行模式完成全部任务；`check-ohos-ui-contract`/命令目录/i18n 通过；HAP 构建通过；外链有台账登记 |
| **P1 本地搜索与上下文帮助** | 帮助搜索（图谱+对象合并）、面板内 `?` 定位任务、个人观测图谱叠加；可选离线语音输入（CoreSpeechKit，权限与隐私单独评审） | P0；语音需麦克风权限说明 | 搜索/上下文入口可用；语音可关闭且失败不影响文本；个人数据仅本地 |
| **P2 小艺平台智能体（在线问答）** | 创建单 Agent（LLM 模式）+ 知识库 + 「AI联网增强」；关联应用/手动签名；发布审核；`FunctionComponent` 入口、`isAgentSupport` 门控、隐私提示、离线回退；更新 `NETWORK-INVENTORY.md` | 个人账号、真机、AGC 应用、平台审核；无需自建云 | 真机可拉起并问答；未登录/断网/隐私拒绝有明确回退；不传位置/记录/标识；离线构建无入口 |
| **P3 小艺端插件/应用动作（待实测可选）** | 若个人账号可创建端插件且审核通过，暴露少量高层能力到平台智能体；经 `AssistantGateway` 白名单/确认；更新台账 | P2；端插件个人资格需实测；端侧 `insight_intent.json`/执行器 | 只读/导航可执行；变更操作必须应用内确认；失败可解释；无通用 CLI 暴露 |
| **P4 企业主体/后续扩展** | Intents Kit 意图注册、系统小艺对话/搜索/建议、`JumpFunctionPage`、`InsightIntentUIExtensionAbility`、意图共享；端侧 A2A/AgentExtensionAbility（API 24+）、ArkAF Skill（API 26+） | 企业开发者主体、AGC 能力申请、意图注册审核、设备 API 门控 | 按平台要求联调；能力网关/内容图谱可直接复用；不重写业务逻辑 |

---

## 5. 风险与待验证清单

1. **个人开发者平台政策**：小艺开放平台“端插件”对个人开发者的实际创建/上架资格、智能体关联应用与审核口径可能变化；以上线前真实账号实测与平台文档为准。若端插件不可用，P3 不阻塞 P0～P2。
2. **小艺智能体可用性前提**：设备需登录华为账号、联网、智能体已上架并正确关联应用（包名/AppID/手动签名一致）；真机调试需白名单/有效测试版本；当前 `FunctionComponent` 仅支持 Phone/Tablet，2in1 需回退。
3. **在线能力与离线优先**：在线搜索依赖华为平台与网络；需明确提示用户并保留完整离线路径；平台配额/计费与插件可用性需在平台确认。
4. **内容质量与版权**：知识图谱/知识卡的编辑内容与引擎目录数据的许可边界需逐项标注；外链只链权威原文，不批量抓取正文；链接可能失效，需发版前核验。
5. **事实与数值**：所有星历、可见性、过境等数值必须由本地命令桥计算；模型/在线搜索不得产生数值事实。
6. **隐私与合规**：任何外链/智能体/意图行为必须更新 `NETWORK-INVENTORY.md`；不发送 SN/UDID/账号/位置/观测历史；对外链与在线问答给出清晰告知。
7. **旧调试通道**：`QAbility` 的 `skyinstrument.cli.*` Want 入口当前缺少调用方校验；在正式接入小艺/端插件前必须隔离或加白名单校验，避免成为公开命令入口。
8. **API 版本门控**：当前 `compatibleSdkVersion` 为 `6.1.0(23)`；Agent Framework Kit（API 20）可用；AgentExtensionAbility（API 24）与 ArkAF Skill（API 26）需运行时判断并仅在支持设备启用。
9. **`queryText` 初始化限制**：`FunctionComponent` 参数初始化后不可动态修改；若入口上下文变化，需重建组件实例；`queryText` 未生效先检查关联应用、账号与网络。

---

## 6. 官方文档参考链接

> 链接核对日期：2026-12-14；来自本机 `devecocli docs` 文档 ID 与华为官方文档索引 `docs-celia.txt`，均以 `curl -L` 复核可达（返回 HTTP 200）。平台文档与个人开发者政策以访问时平台页面为准。

### 6.1 HarmonyOS 开发指南 / API 参考 / 最佳实践 / FAQ

**Intents Kit（意图框架，个人阶段不可申请，保留未来扩展）**

- [Intents Kit 简介（含“仅面向企业开发者”约束）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-introduction)（本地 ID：`intents-introduction`）
- [Intents Kit 接入流程](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-access-flow)（`intents-access-flow`）
- [@ohos.app.ability.InsightIntentDecorator（意图装饰器定义）](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-app-ability-insightintentdecorator)（`js-apis-app-ability-insightintentdecorator`）
- [自定义意图相关信息定义规范](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-skill-all-rec-specification)（`intents-skill-all-rec-specification`）
- [任务执行类场景方案（配置文件接入方式）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-skill-all-rec-configuration)（`intents-skill-all-rec-configuration`）
- [功能一步达 / 功能搜索方案（JumpFunctionPage）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-skill-all-rec-function-search)（`intents-skill-all-rec-function-search`）
- [意图标准协议上架指导](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-kit-listing-standard-protocol)（`intents-kit-listing-standard-protocol`）
- [InsightIntentUIExtensionAbility（意图调用 UI 扩展能力）](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/intents-arkts-api-insightintent-uiextension)（`intents-arkts-api-insightintent-uiextension`）
- [FAQ：自定义意图如何上架](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-intents-kit-4)（`faqs-intents-kit-4`）
- [FAQ：小艺开放平台意图注册审核 APP 名称不一致](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-intents-kit-2)（`faqs-intents-kit-2`）
- [MCP 协议上架指导（当前个人/无云方案不采用）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-kit-listing-mcp-protocol)（`intents-kit-listing-mcp-protocol`）

**Agent Framework Kit（应用内拉起小艺智能体）**

- [Agent Framework Kit 简介](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/hmaf-introduction)（`hmaf-introduction`）
- [通过 Function 组件拉起智能体](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/hmaf-function)（`hmaf-function`）
- [FunctionComponent（功能组件）API 参考](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/hmaf-function-component)（`hmaf-function-component`）
- [通过 AgentAbilityExtension 实现智能体间 A2A 协议通信](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/hmaf-a2a-dev-guide)（`hmaf-a2a-dev-guide`）
- [智能体场景开发案例（LLM/工作流/A2A 模式、知识库、端插件）](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-agent)（`bpta-agent`）
- [FAQ：应用内呼出智能体提示“智能体未授权给该应用”](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-agent-framework-3)（`faqs-agent-framework-3`）
- [FAQ：通过 queryText 预设的问题未生效](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-machine-learning-1)（`faqs-machine-learning-1`）

**ArkAF / Skill / 端侧 A2A（后续阶段）**

- [方舟智能开发框架概述（ArkAF）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkaf-overview)（`arkaf-overview`）
- [基于 ArkTS 脚本的应用 Skill 开发指导](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-skill-development-guide)（`arkts-skill-development-guide`）
- [端侧 A2A 框架概述](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/agent-overview)（`agent-overview`）
- [使用 AgentExtensionAbility 组件实现智能体服务](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/agent-extension-ability)（`agent-extension-ability`）
- [@ohos.app.agent.AgentExtensionAbility API 参考](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-app-agent-agentextensionability)（`js-apis-app-agent-agentextensionability`）

**离线语音、文本与知识问答（可选/参考）**

- [Core Speech Kit 简介（离线语音识别与文本转语音）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/core-speech-introduction)（`core-speech-introduction`）
- [speechRecognizer（语音识别）API 参考](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/hms-ai-speechrecognizer)（`hms-ai-speechrecognizer`）
- [Natural Language Kit 简介（分词/实体抽取）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/natural-language-introduction)（`natural-language-introduction`）
- [RAG 概述（Data Augmentation Kit）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/data-augmentation-rag-overview)（`data-augmentation-rag-overview`）
- [端侧问答模型（localChatModel）](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/dataaugmentation-localchatmodel)（`dataaugmentation-localchatmodel`）

### 6.2 小艺开放平台官方文档

- [小艺开放平台入口（需登录华为开发者账号）](https://developer.huawei.com/consumer/cn/hag/hagindex.html)
- [小艺开放平台文档全量索引（docs-celia.txt）](https://developer.huawei.com/consumer/cn/llms/docs-celia.txt)
- [入门指南 - 快速开始（Agent 编排模式与能力对照）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/quickstart-0000002762985731)
- [单 Agent 模式（含添加「AI联网增强」插件做联网搜索的官方示例）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/llm-mode-gent-0000002762843985)
- [云工作流模式](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/workflow-mode-agent-0000002733284470)
- [知识库总览](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/develop-a-knowledge-base-0000002435989624)
- [创建知识库](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/create-a-knowledge-base-0000002471344153)
- [测试并发布知识库](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/test-and-publish-the-knowledge-base-0000002471264281)
- [在 Agent 中添加知识库](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/add-knowledge-base-in-intelligent-agents-0000002437625898)
- [端插件总览](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/end-plug-in-0000002763006531)
- [创建端插件](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/create-side-plug-in-0000002733447008)
- [端插件权限管控](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/end-plug-in-permissions-0000002763006535)
- [关联应用（Agent）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/related-applications-0000002437785706)
- [关联应用（云 A2A 模式，参考）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/related-applications-0000002735939528)
- [Agent 上架审核规范](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/audit-specifications-0000002469548113)

### 6.3 本地 SDK 声明与核验记录

- 本机 SDK 声明：
  - `E:/code/Huawei/DevEco Studio/sdk/default/hms/ets/kits/@kit.AgentFrameworkKit.d.ts`
  - `E:/code/Huawei/DevEco Studio/sdk/default/hms/ets/kits/@kit.IntentsKit.d.ts`
  - `E:/code/Huawei/DevEco Studio/sdk/default/openharmony/ets/api/@ohos.app.ability.InsightIntentDecorator.d.ts`
  - `E:/code/Huawei/DevEco Studio/sdk/default/openharmony/ets/api/@ohos.app.agent.AgentExtensionAbility.d.ts`
  - `E:/code/Huawei/DevEco Studio/sdk/default/hms/ets/api/@hms.ai.AgentFramework.d.ets`
- 本地 DevEco 文档检索命令示例：
  - `devecocli docs search "小艺"`
  - `devecocli docs read "开发指南/Agent_Framework_Kit_智能体框架服务/通过Function组件拉起智能体/hmaf-function"`
  - `devecocli docs read "开发指南/Intents_Kit_意图框架服务/Intents_Kit简介/intents-introduction"`
- 标准意图 Schema 本地目录：`E:/code/Huawei/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/insight_intents/schema/`（当前含 101 个标准意图；未发现天文/星图垂类，相关自定义意图与企业接入留待企业主体阶段）。

---

## 7. 知识技能化：观星教练 Skill（补充设计，2026-12-14）

> 本节回答：有没有人把《夜观星空》等天文入门指南提炼成 Skill；以及把类似资料提炼成 Skill 并与星象仪星图功能结合是否可行、如何落地。
> Skill 不是第四种知识源，而是把“既有的方法/流程/边界”组织成 Agent 可调用的能力单元；它调用上一节的三源知识（本地图谱、权威链接、小艺在线搜索）与星图命令。

### 7.1 公开调研：已有做法与空白

截至 2026-12-14 的公开检索结果：

| 已有项目/资料 | 形态与内容 | 与星象仪结合度 |
| --- | --- | --- |
| `naked-eye-observing`（Tibsfox/gsd-skill-creator） | 社区 Agent Skill（单个 SKILL.md，约 14 KB）：裸眼/双筒观测、暗适应、极限星等/Bortle、星座识别、星桥法、梅西耶/科德韦尔目标、月球、行星、流星雨、极光与观测伦理 | 仅是知识/流程指南，不连接星图；仓库许可证为 `Other`，使用前须核对授权 |
| `stargazing-tonight`（mohitagw15856/pm-claude-skills，MIT） | “今晚观星”规划 Skill：输入地点、日期时间、光污染、器材、经验，输出目标清单、何时/何方看、器材建议，明确提示“位置每晚变化，需用实时星图 App 确认” | 流程与本项目高度接近，但把“验证/定位”外包给星图 App，没有自己的计算与执行闭环 |
| `astronomy`（skills-on-ai） | 入门级天文爱好 Skill：先不用望远镜、暗空比器材重要、先看什么、常见误区 | 仍是纯文本建议；仓库许可证为 `Other` |
| `Go Stargazing`（360 SkillHub，中文） | 区域级拍星天气/云量/月光推荐，偏气象筛选 | 非天文观测教学，非华为官方能力 |
| StarWhisper Telescope（中科院团队，arXiv:2412.06412；Communications Engineering 2025） | 研究型 LLM Agent 框架，把观测计划、NINA 列表、望远镜控制、瞬变源查看等做成“技能”，实现端到端观测自动化 | 证明“观星方法技能化 + 设备执行”可行，但面向天文台/望远镜自动化，不是通用入门书 Skill |
| 小艺开放平台 Skill（华为官方） | 已有标准化 Skill 体系：`SKILL.md` + `module.json` + 可选 `scripts/`、`references/`、`assets/`；内置 `web_search`/`web_fetch` 等系统工具，可挂插件/Agent/系统 CLI/附件/生态 Skill；支持 Vibe Coding、导入、真机测试、上架审核 | 为“个人开发者把方法提炼成 Skill”提供直接落点；官方文档未列出仅限企业开发者的限制（与 Intents Kit 不同），但需实名、平台审核与账号实测 |

**结论：**
- 已有若干社区“观星/今天看什么/天文入门”Skills，也有研究级天文观测 Agent；
- **没有检索到公开的、获得授权的《夜观星空》等版权入门书的“图书 Skill”**；现有同类作品没有与星象仪的本地星历计算、对象搜索、视角控制、观测计划/记录打通；
- 这正是一个差异化机会：**通用观星 Skill 负责“判断与方法”，星象仪负责“确定性计算、定位演示、记录闭环”**。

### 7.2 版权与平台审核红线（必须前置处理）

1. **“方法/流程/事实”可以学习，“具体表达”不能复制。** 图书的正文、译文、目录编排、图表、星图、照片、插图、练习题等受版权保护；可提炼的是观测方法、决策流程、检查表思路等，但应以**原创重写**方式表达，并注明参考书目与出处。法律边界最终以专业法律意见为准。
2. **不直接摘录原文、不复制图表/星图/封面/版式**；不把书名、作者名用作 Skill 名称、图标或暗示其官方/授权关系；需要直接改编、引用片段或使用图书品牌时，应取得出版社/权利人授权。
3. **小艺开放平台审核要求**：《Skill信息安全审核&上架审核规范》第十节明确“开发者在 Skill 内使用他人拥有版权的内容时，应事先获得授权，不得在无授权的情况下使用”。发布前需逐项检查知识产权、隐私、诱导性指令、功能描述与实际行为一致等要求。
4. **内容治理沿用 `AGENTS.md`**：中国地域/民族/文化内容使用官方术语与表述；区分历史来源措辞与应用自身描述；保留来源署名；不把来源作者第一人称当作应用口吻。
5. 社区 Skill 的许可证各不相同（MIT / Other 等），即使可获得源码也**不要直接复制**；只可作为结构与选题参考，内容需自写或确认授权。

### 7.3 为什么“Skill + 星象仪”成立

| 能力 | 通用观星 Skill | 星象仪（可补的短板） |
| --- | --- | --- |
| 判断“今晚看什么/什么时候看” | 依赖用户输入或模型知识，易泛泛而谈 | 本地 `getTonightEvents`、`getAlmanac`、天体位置/升落查询，能按真实时间、地点、月相、地平高度计算 |
| “怎么找/怎么认” | 文字描述星桥法、方向 | `searchObject`、`moveToSelected`、`setFOV`、`startGuide`、导览覆盖线、星空文化故事可见可操作 |
| 观测期望管理 | 文字提示 | 真实渲染 FOV、深空/行星视角、夜间模式，帮助理解“目视不是照片” |
| 记录与复盘 | 建议记笔记 | 现有观测计划/记录、今晚推荐、分享与回放 |
| 离线可用性 | 大多数依赖在线模型 | 本地规则/图谱/星历可完全离线；在线仅作可选增强 |

**产品闭环**：`用户目标 → Skill 追问/方法论判断 → 本地引擎可见性校验 → 生成观测计划卡 → 星图“带我去看”/导览步骤 → 加入观测计划或记录 → 复盘/延伸阅读`。

### 7.4 目标 Skill 设计：`stargazing-coach`

#### 7.4.1 定位与边界

- 名称建议：`stargazing-coach`（中文展示名“观星入门教练”或“星象仪观星教练”，不使用图书名，避免暗示授权）。
- 面向：第一次观星、只有肉眼/双筒的浅度用户，以及需要“今晚怎么安排 20～60 分钟”的普通用户。
- 不做：不替代专业星历/望远镜控制；不做医疗或视力建议；不保证天气、光污染、遮挡条件下的可见性；不直接执行删除记录、修改位置/时间、分享等变更操作。
- 输出风格：先结论后步骤、少术语、解释“为什么”、给出可执行下一步（在星象仪里点击/跳转）。

#### 7.4.2 包结构（符合小艺开放平台 Skill 规范）

官方规范要求目录包含 `SKILL.md` 与 `module.json`，可选 `scripts/`、`references/`、`assets/`；`SKILL.md` 正文硬上限 500 行（建议 ≤5000 tokens），description 中文硬上限 512 字符；系统预置工具包含 `exec/invoke/read/write/web_search/web_fetch/load_skill`，`references/` 按需加载。首期建议**纯知识+工具声明型 Skill**（不写脚本；执行留给应用本地或未来的端插件）。

```
stargazing-coach/
├─ SKILL.md
├─ module.json
├─ references/
│  ├─ first-session.md            # 第一次观星：准备/暗适应/安全/30 分钟流程
│  ├─ naked-eye-and-binocular.md  # 肉眼与双筒：能看什么、期望管理、常见目标
│  ├─ star-hopping.md             # 星桥法：步骤、示例、方向判断
│  ├─ moon-planets-deepsky.md     # 月面/行星/深空/流星雨观测方法
│  ├─ troubleshooting.md          # 找不到/看不到/太亮/天气/月光等排查
│  └─ glossary-zh.md              # 星等、视场、地平高度、方位、月相、光污染等术语
└─ assets/
   └─ observation-plan.template.json  # 输出计划结构示例（不使用他人图表）
```

> 内容均原创编写，参考书目仅作为“延伸阅读”链接列出；每条内容保留来源与编辑版本元数据。

#### 7.4.3 `SKILL.md` 内容块（按官方规范组织）

- **元数据（frontmatter）**：`name: stargazing-coach`；`description` 说明“观星入门规划与引导：首次观星、今晚看什么、如何用肉眼/双筒找目标、观测记录”；列出适用情形（口语/缩略/隐式）与不适用情形（专业研究、设备控制、天气保证）；不含营销词或内部实现细节。
- **领域知识（3～5 条）**：
  - 暗适应需要约 20～30 分钟，屏幕白光会破坏暗适应；
  - 目视观测与长曝光照片差异很大，先管理期望；
  - 目标是否可见由时间、地点、地平高度、月光、天气/遮挡共同决定，必须用工具校验后再下结论；
  - 月相/月光对深空影响大，城市光污染下优先月亮与亮行星；
  - 北/南半球季节星座不同；用稳定 ID 而非模糊昵称。
- **工具定义（Tools）**：声明本 Skill 依赖的高层能力（见 §7.4.4）；平台侧使用平台注册工具/插件或内置 `web_search`，应用本地镜像使用同一能力契约调用 `CommandPort`。
- **经验攻略（5～15 条）**：见 §7.4.5 的典型话术与流程。
- **操作规程（SOP）**：
  - **SOP-1 可见性校验**：推荐任何目标前，先取当前/用户指定时间地点 → 校验太阳高度/暮光、目标地平高度与升落、月相/月距（按目标类型）→ 不满足时说明原因并给替代目标/时间；禁止凭印象宣布“可见”。
  - **SOP-2 变更确认**：任何添加观测计划、写入记录、修改观测地点/时间等，必须复述并等待用户明确确认；只读导航可直接执行。
  - **SOP-3 信息分层**：本地引擎/本地图谱结果与 `web_search` 在线结果分开标注；在线结果不能作为星历数值依据，不能写回本地图谱/记录。
- **安全红线**：
  - 禁止编造星历、高度、升落、过境时间或“保证能看到”；
  - 未确认时间/地点/视野条件时不得给出肯定可见结论；
  - 禁止无认证滤镜直视太阳，禁止危险地点/危险天气观星，提醒儿童需成人陪同；
  - 不输出内部字段、工具参数或不可见实现细节；
  - 不索取/外发位置、账号、观测历史等隐私数据；在线搜索不带精确坐标。
- **与人协作**：最多追问 2～3 个关键问题（经验、器材、时长/地点）；用户要快速答案时用本地信息给默认方案并注明假设；语言通俗，术语首次出现时解释。

#### 7.4.4 能力契约（应用本地与平台 Skill 共用）

| 能力 | 输入 | 输出 | 实现位置（个人阶段） | 风险 |
| --- | --- | --- | --- | --- |
| `get_tonight_summary` | 时间范围（默认当前夜） | 月相、日月升落/暮光、可见目标候选、事件摘要 | 应用本地命令桥（`getTonightEvents`/`getAlmanac`/位置查询） | 只读 |
| `get_object_visibility` | 目标标识/名称、时间、地点上下文 | 高度/方位、升落、是否在阈值内、原因 | 应用本地计算（按实际命令目录） | 只读 |
| `search_celestial_object` | 名称/别名 | 匹配对象、类型、引擎 ID、别名 | `searchObject`/目录查询 | 只读/导航 |
| `get_object_info` | 对象 ID | 类型、星等、星座、简要说明、知识图谱节点 | `getSelectedObjectInfo`/`getObjectDetailModel` + KG | 只读 |
| `show_object_in_sky` | 对象 ID、可选 FOV | 是否成功选中/定位 | `searchObject` + `moveToSelected` + `setFOV`（只读导航） | 导航 |
| `start_astronomy_guide` | 导览 ID | 启动结果 | `startGuide`（已有导览） | 导航 |
| `open_help_topic` | 任务/知识卡 ID | 打开面板结果 | `openUiPanel help` + HelpStore 路由 | 导航 |
| `add_to_observation_plan` | 对象/计划 ID | 添加结果 | 观测计划接口（需用户确认） | 变更 |
| `record_observation` | 对象/备注草稿 | 记录结果 | 观测记录接口（需用户确认） | 变更 |
| `web_search` | 查询词 | 在线摘要/链接 | 小艺平台系统预置工具（仅在线；需标注） | 在线只读 |

> 个人阶段：应用本地教练直接实现上述契约并离线运行；小艺平台 Skill 若无法通过端插件/应用通道访问星图，则只使用知识/流程 + `web_search`，并明确提示“在星象仪内使用该计划”。端插件接入资格以平台实测为准。

#### 7.4.5 首批场景示例

| 用户说 | Skill 行为 | 星象仪动作 |
| --- | --- | --- |
| “我第一次看星星，今晚只有 30 分钟，怎么安排？” | 追问地点/经验/器材（最多 2～3 问）→ 调 `get_tonight_summary` → 选 2～3 个适合目标 → 给 30 分钟流程（暗适应/先看什么/怎么找/什么时候看）+ 期望管理 | 展示计划卡；每个目标“带我去看”→ `show_object_in_sky`；可确认后加入观测计划 |
| “帮我找 M31” | 先校验本地高度/月光/时间；不在视野则解释并给替代时间或目标；在视野则给星桥法步骤（按当地朝向动态转述） | `search_celestial_object` → `get_object_info` → `show_object_in_sky`（FOV 适配） |
| “天上最亮那颗是什么？” | 若应用内有当前选中/指向上下文则调用 `get_object_info`；没有则请用户在星图点选或描述方位，不凭空猜测 | 打开对象详情/知识卡；可跳转到相关导览 |
| “今晚适合看流星雨吗？” | 查本地流星雨极大/月相/天气未知提示；天气/最新信息可 `web_search`（标注在线）或让用户确认天气 | 打开年历/今晚推荐并定位辐射点（若已有数据） |
| “怎么看土星环？为什么看不到？” | 器材/期望说明 + 可见性/高度检查 + 视场/倍率概念解释；必要时引导检查时间、天气、遮挡、调焦 | 定位土星并设置合适 FOV；打开目镜/设备辅助面板 |

观测计划输出结构（供 UI 卡片与命令编排）：

```json
{
  "planId": "coach-2026-12-14-01",
  "context": { "timeSource": "local", "locationSource": "app-current" },
  "window": { "start": "19:30", "end": "20:00", "note": "本地时间；已校验太阳高度" },
  "targets": [
    {
      "objectId": "M31",
      "nameKey": "kg_m31_name",
      "instrument": "binocular",
      "reasonKey": "coach_reason_m31",
      "altitudeNote": "由本地命令返回",
      "action": "show_object_in_sky"
    }
  ],
  "checklist": ["暗适应 20 分钟", "红灯", "防寒"],
  "safetyKey": "coach_safety_general"
}
```

### 7.5 落地架构：Skill × 星象仪

#### 7.5.1 单一内容源与构建产物

- 唯一内容源：`harmonyos/content/skills/stargazing-coach/`（`SKILL.md`、`module.json`、`references/`、`assets/`，加 `provenance.json` 记录参考书目/编辑版本/授权状态）。
- 构建脚本（规划）：`scripts/build-ohos-coach-skill.mjs`
  - 校验 `SKILL.md` frontmatter/行数/Token、`module.json`、引用文件与链接白名单；
  - 生成应用离线资源（任务、知识卡、规则表）到 `harmonyos/ets-source/resources/rawfile/coach/`；
  - 生成小艺平台 Skill 包（zip，含 `SKILL.md` + `module.json` + `references/`），供开发者本人在小艺开放平台【导入 Skill】上传；
  - 生成知识库导出文本（如需给小艺智能体）——全程离线脚本，不访问网络、不上传。

#### 7.5.2 应用内本地“观星教练”

- 纯规则/编排：`common/derive/coach/*`（步骤、可见性阈值、目标选择规则、模板），不 import store/NAPI；阈值/算法与 `SKILL.md` 保持一致，避免线上/线下行为漂移。
- 状态：`state/CoachStore.ets`（计划/当前步骤/候选目标/错误）。
- 控制器：`capability/StargazingCoachController.ets`：调用 `CommandPort` 获取本地天象/对象数据并生成/更新计划；不 import ArkUI/`@ohos.*`；UI 经 hooks 回注。
- UI：可复用帮助中心入口（`panels/help/coach/**`）或独立 Panel；输出计划卡、逐步清单、“带我去看”按钮（只读导航）、“加入观测计划/记录”（二次确认）。
- 离线基线：无网络、无账号时完整可用；所有位置/记录数据留在设备。

#### 7.5.3 小艺开放平台 Skill 与星象仪的连接选项

| 方案 | 个人开发者可行性 | 能力范围 | 说明 |
| --- | --- | --- | --- |
| A. 应用内本地教练（默认） | ✅ 完全可行 | 全链路：本地计算 + 星图定位 + 记录 | 不依赖平台 Skill；离线优先；交付确定性最高 |
| B. 小艺开放平台 Skill（知识+流程） | ✅ 按平台账号实测/审核 | 观星教学、计划生成、内置 `web_search` 在线补充 | 通过【导入 Skill】上传，真机测试、上架；不与星图直接通信时只输出计划并引导回应用 |
| C. 平台 Skill + 端插件桥接星图 | ⚠️ 待实测 | B + 调用应用只读/导航能力（确认后变更） | 端插件创建资格与 Skill→端插件绑定需在平台实测；经 `AssistantGateway` 白名单，不暴露通用 CLI |
| D. 小艺平台 Skill + 应用内 Agent/知识库 | ✅ 可行（需关联应用/上架） | 应用内 `FunctionComponent` 入口可问答；星图控制取决于端插件 | 注意平台 Skill 市场发布不等于应用内自动调用；需平台配置与实测 |
| E. 企业 Intents Kit / ArkAF Skill / 端侧 A2A | ❌ 个人阶段不可用/未到 API 基线 | 系统级入口与深度设备能力 | 保留能力契约与适配层，企业主体后接入 |

> 推荐组合：**A 为产品主干**（离线、完整闭环），**B 为小艺生态分发与在线增强**；C/D 在个人账号实测通过后再开，且先做只读/导航、变更必须确认。

### 7.6 分阶段落地与验收

| 阶段 | 内容 | 验收 |
| --- | --- | --- |
| **P0 本地教练 MVP** | 3 个流程：首次 30 分钟观星 / 找指定目标（M31 等）/ 今晚可见目标；内容源 + 本地规则 + 帮助中心入口 + 计划卡 | 飞行模式全流程可用；每个推荐目标均经过本地可见性校验；无编造数值；`check-ohos-command-catalog`/UI contract/i18n 通过；HAP 构建通过 |
| **P1 小艺 Skill 包** | 按官方规范产出 `SKILL.md`/`module.json`/`references/`；个人账号导入、真机测试、上架审核；`web_search` 仅用于在线/时效问题并标注；核对版权/审核规范 | Skill 可通过平台校验；离线/在线边界清晰；不传精确位置/记录；审核资料完整 |
| **P2 端插件/接口桥（待实测）** | 若个人账号可创建端插件并绑定 Skill：经 `AssistantGateway` 暴露只读/导航能力；变更操作需应用内确认 | 真机验证 Skill→端插件→CommandPort；失败/拒绝有回退；不暴露通用 CLI |
| **P3 生态扩展** | 企业主体后接入 Intents Kit/系统小艺入口/ArkAF Skill/端侧 A2A；多设备/卡片提醒 | 复用同一能力契约与内容源，不重写逻辑 |

### 7.7 本节补充的官方文档链接

- [小艺开放平台 Skill 总览](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-0000002592931540)
- [HarmonyOS Skill 开发规范（SKILL.md/module.json、渐进加载、工具与预算）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-development-standards-0000002592931546)
- [创建 Skill（Vibe Coding）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/vibe-skill-0000002623211165)
- [导入 Skill（上传 Skill 包）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/import-skill-0000002592931542)
- [Skill 真机测试](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-real-machine-testing-0000002592771628)
- [上架 & 下架流程](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-process-introduction-0000002623211171)
- [Skill 信息安全审核 & 上架审核规范（含知识产权条款）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-review-standards-0000002623371049)
- [Skill 能力拓展：插件（云插件/端插件/MCP）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-plugin-0000002592771624)
- [Skill 能力拓展：附件（Markdown/脚本/压缩包，≤10 个、单个 ≤1MB）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-attachment-0000002592771626)
- [Skill 能力拓展：生态 Skill（引用已有 Skill）](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-skill-0000002623211167)
- [Skill 能力拓展：系统 CLI](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skil-cli-0000002623371047)

社区调研参考（非官方，内容与许可证使用前须自行核对）：
- [naked-eye-observing / Tibsfox gsd-skill-creator](https://github.com/tibsfox/gsd-skill-creator/blob/dd0b45929d7fe8c2ed22f3827fa0378dfb82548b/examples/skills/astronomy/naked-eye-observing/SKILL.md)
- [stargazing-tonight / pm-claude-skills](https://github.com/mohitagw15856/pm-claude-skills/blob/main/skills/stargazing-tonight/SKILL.md)
- [astronomy / skills-on-ai](https://skillsmp.com/creators/skills-on-ai/skills-on-ai/skills-astronomy)
- [Go Stargazing / 360 SkillHub](https://skillhub.360.com/skills/clhwbd/go-stargazing)
- [StarWhisper Telescope（Communications Engineering, 2025）](https://www.nature.com/articles/s44172-025-00520-4)

---

## 8. 参考案例解读：StarWhisper Telescope 论文（补充，2026-12-15）

> 本地 PDF：`E:/code/Stellarium-mobile/s44172-025-00520-4.pdf`
> 论文：*StarWhisper Telescope: an AI framework for automating end-to-end astronomical observations*，*Communications Engineering*（Nature Portfolio）2025, 4:184，DOI：`10.1038/s44172-025-00520-4`，CC BY 4.0 开放获取。代码、提示词与工具：`https://github.com/Yu-Yang-Li/StarWhisper/tree/main/NGSS`。

### 8.1 核心结论

StarWhisper Telescope（SWT）把 **LLM Agent（NGSS Agent，基础模型 Qwen-2.5）+ 模块化工作流 + 专业工具/数据管线** 接入真实望远镜阵列，形成“观测规划 → 望远镜控制 → 图像处理找瞬变源 → 汇报与后续建议”的半自动闭环。其贡献主要是**工程集成与工作流设计**，而不是新模型或新天文算法。

### 8.2 背景与痛点

- 面向时域天文学：中国 **GOTTA（司天项目）** 计划建设 60 台 1 米望远镜，人工观测不可扩展；先导项目 **NGSS（Nearby Galaxy Supernovae Survey）** 以 10 台业余级望远镜（兴隆、甘肃、云南、新疆）开展近邻星系超新星巡天。
- 传统流程：天文学家需从 >10 万条输入星表为每台望远镜生成观测列表（考虑站点位置、可见性、月相/月距等）；每台望远镜每晚约 20 GB 原始图像需人工检查确认瞬变源；规划耗时（论文对比为每台 1～1.5 小时）、易疲劳、依赖个人经验。

### 8.3 系统结构

中枢 **NGSS Agent** 负责理解自然语言请求、管理上下文并调度工作流；论文描述 8 个专用工作流，归纳为四个顺序阶段：

1. **观测规划（Observation Planning）**：按配置（曝光、跟踪、调焦、导星、滤镜、指向/读出时间等）生成空列表，从输入星表或前日列表填充目标，考虑站点位置、可见性、月相与月距约束，结果可由天文学家人工复核。
2. **观测控制（Observation Control）**：基于 **N.I.N.A.** 插件加载 `ninaTargetSet` 列表，通过 UDP 启停观测；默认每 2 小时自动调焦并拍 30 张 bias；天文暮光结束开始、天文晨光开始结束；接入气象站 API，恶劣天气可自动暂停。
3. **数据处理（Data Pipeline）**：使用 **X-OPSTEP** 实时处理：bias/flat 校正 → Astrometry.net 定位 → SExtractor 测光 + Gaia DR3 交叉定标 → SWarp 多帧合并 → HOTPANTS 模板差分 → 64×64 差分图输入 ResNet + attention 的 real-bogus 模型（论文报告验证准确率 99.12%）。
4. **Agent 汇报与建议（Suggestions）**：根据差分/测光结果建议保留、移除或替换监测星系，高亮瞬变源并延续监测；通过 Web 界面与兴隆聊天群通知；查不到目标信息时建议提交 TNS；后续光谱观测（216 cm 望远镜）仍需人工。

### 8.4 主要结果与数据

- 2024 年 10 月起在 NGSS 实际运行，论文表 2 列出 9 个检测到的瞬变源：SN2024xin、SN2024xlh、SN2024xli、SN2024xqe、SN2024xvg、AT2024abqt、SN2024advj、SN2025bl、AT2025pk。早期因人工维护只有 2～3 台望远镜，检测相对 TNS 滞后约一天；部署后较亮源滞后缩短到数小时；AT2025pk（flare star 候选）是 SWT 首个成功识别的瞬变事件。
- 兴隆同条件人工 vs SWT 规划对比（论文表 3）：每台望远镜规划时间 **1～1.5 小时 → <1 分钟**；同日星系覆盖 **2000～2500 → 2500～3000**；单列表冲突率 **1～3 → 0**；人工调整由“经常”变为“不需要”；一致性与可复现性由“依赖操作者”变为“完全确定”；可同时考虑站点/可见性/月相约束。
- 两天测试统计：交互 7620 轮，4194 轮涉及工具调用，成功 2962 次，整体成功率约 **70.5%**；规划/列表查询工具 100%，加载瞬变源/输入源及望远镜控制 60%～70%，加载观测计划工具约 **30%**（主要因网络延迟超时）；累计约 871.6 分钟、约 5860 万 tokens，按云服务约 14 美元。

### 8.5 论文自述局限与未来工作

- **硬件**：圆顶需人工开关、flat 场需人工拍摄；偏远业余台站无法远程控制；调焦器低温卡死、接线断开、内存崩溃等仍需人工处理。
- **软件**：缺少自动恢复；Agent 高权限监控有安全风险，GUI Agent 资源开销大。
- **标准化**：不同望远镜视场/口径/可靠性差异大，规划按最小视场裁剪导致覆盖重叠；计划开发“最大化天区覆盖”工具。
- **网络**：加载计划约 30% 成功率受延迟影响；未来用边缘计算（本地工控机/Jetson）和轻量本地模型降低依赖。
- **仍需人类**：计划需天文学家复核，后续光谱观测未接入。
- **未来工作**：观测监控传感器、基于观测手册/日志/说明书的 RAG/知识图谱与 MCP 运维建议、望远镜软硬件标准化，以及 **AI Astronomer** 闭环（AstroInsight 选题 → 观测获取数据 → AutoASTRO 处理 → StarWhisper 科学写作 → 反馈选题）。

### 8.6 评价

- **亮点**：真实部署并发现瞬变源；LLM 只做编排/表达，数值与图像处理交给确定性工具；量化了时间、覆盖、冲突率与工具调用成功率，工程信息密度高；模块化/函数调用/工作流便于扩展。
- **局限**：单一项目、短周期测试，缺少不同 LLM/工作流消融对比；“完全确定”主要指规划约束工具链，整体仍受 LLM 工具调用成功率（约 70.5%）与网络影响；“端到端”尚未覆盖后续光谱观测与全部硬件；成本、延迟、安全、台站异构性仍是落地关键。

### 8.7 对星象仪与“观星教练 Skill”的可借鉴设计

| SWT 组件/原则 | 星象仪对应设计 | 说明 |
| --- | --- | --- |
| LLM 中枢仅做意图理解、调度与表达；不直接算星历 | `AssistantController`/`StargazingCoachController` 编排；数值由本地命令桥计算 | 继续遵守“数据真相在本地引擎” |
| 模块化工作流 + 函数调用 | Skill 的 SOP/经验攻略 + 统一能力契约（`get_tonight_summary`、`show_object_in_sky` 等） | 不把数百条底层 CLI 直接暴露给模型 |
| 观测规划和约束校验（站点、可见性、月相） | 本地 `getTonightEvents`/`getAlmanac`/位置与升落查询 + SOP-1 可见性校验门 | 推荐目标前必须校验，失败给原因与替代方案 |
| 人工复核与确认门 | 只读/导航直接执行；加入计划、写记录、改地点/时间必须应用内确认 | 高安全边界 |
| 观测控制通过稳定接口（N.I.N.A. 插件） | `CommandPort` / 未来端插件/意图入口经 `AssistantGateway` 白名单 | 不把 `skyinstrument.cli.*` 调试 Want 通道直接作为生产 API |
| 工具成功率与网络超时是真实瓶颈 | 本地方案优先、离线可用；在线为显式增强；超时/重试/降级/回滚设计 | 避免把关键星图操作交给云端 |
| 规划 → 执行 → 处理 → 反馈闭环 | 目标 → 教练计划 → 星图“带我去看”/导览 → 观测记录 → 复盘/下次建议 | 消费级不需要图像管线与望远镜控制 |
| “Skill”概念辨析 | SWT 的 `skill` 是 Agent 提示词中的能力划分 + 工作流/函数调用，不是 `SKILL.md + module.json` 标准包 | 借鉴其 SOP 与能力划分；平台迁移时再按小艺 Skill 规范封装 |

**实施提醒：** SWT 的多台站、望远镜控制、图像管线复杂度不应照搬；星象仪应聚焦“单人单机、离线优先、本地确定性计算 + 轻量 Skill 教练”，把 SWT 的“中枢调度 + 小工具 + 校验门 + 汇报建议”抽象为可测试的本地能力契约。
