# 星象仪（SkyInstrument）开发与运维工具链：MCP、Skill 与 CLI 清单

> 本文档记录星象仪 HarmonyOS 客户端与服务端（`deploy/`）日常开发、文档核验、3D 资产制作、真机调试、AGC 上架与 ECS 运维使用的 MCP 与 Skill 清单。
> 所有工具仅运行在开发机上，**不随 HAP/APP 打包，也不改变应用运行时的离线/隐私边界**。任何 Token、AK/SK、密码或证书文件均不得提交到仓库。
> 配套查阅：[DEVELOPMENT-MCP-WORKFLOW.md](DEVELOPMENT-MCP-WORKFLOW.md)、[RECOVERY.md](../ops/RECOVERY.md)。

---

## 1. MCP Servers（Model Context Protocol）

| MCP 名称 | 来源 / 接入方式 | 端点或启动方式 | 在星象仪中的用途 |
| --- | --- | --- | --- |
| `harmonyos_developer_knowledge` | `harmonyos` 插件内置 | `https://connect-api.cloud.huawei.com/api/developerknowledge/mcp` | 核对 HarmonyOS / ArkTS / ArkUI / Window / Kit 官方文档、API 版本约束与 `hidumper` 排障（`searchDocuments` → `getDocumentsById`） |
| `tripo-studio` | 本地 Node MCP 服务 | 本地 `tripo-studio-mcp/src/index.mjs` | 3D 星座/航天器模型生成、纹理与导出（配套 [CONSTELLATION-MODELS-2026-11-12.md](CONSTELLATION-MODELS-2026-11-12.md) 等 3D 资产管线） |
| `chrome-devtools` | 本地 CLI / `chrome-devtools-plugin` 插件 | `npx -y chrome-devtools-mcp@latest` | 官网站点与隐私页调试、性能（LCP）、无障碍与网络请求排查 |
| `gemini-api-docs` | `gemini-api` 插件内置 | `https://gemini-api-docs-mcp.dev` | 查询 Gemini API / SDK 官方文档 |
| `suno` | 远端 MCP | `https://api.suno.com/mcp` | 按需用于音频/配乐原型制作（非构建必需） |

---

## 2. 已安装插件与核心 Skills

### 2.1 插件内置 Skills（`~/.gemini/config/plugins/`）

| 插件 | Skill 名称 | 用途 |
| --- | --- | --- |
| `harmonyos` | `harmonyos-knowledge-mcp` | 鸿蒙官方文档查证规范（禁止凭记忆拼 API） |
| `harmonyos` | `hmos-connect-api-cli-skill` | 内嵌 `connect-api-cli` 脚本管理华为 AGC：登录、查 App ID、打包 `assembleApp`/`assembleHap`、真机 `hdc` 安装、上传 APP、邀请/公开测试与审核 |
| `harmonyos` | `agc-profile-acl` | 核对华为 AGC 证书、`.p7b` Profile 与 ACL 受限权限生效状态 |
| `chrome-devtools-plugin` | `chrome-devtools` / `debug-optimize-lcp` / `a11y-debugging` / `cookie-debugging` / `memory-leak-debugging` / `troubleshooting` | 官网与 Web 页面性能/兼容性调试 |
| `gemini-api` | `gemini-api-dev` / `gemini-api-cli` / `gemini-live-api-dev` / `gemini-omni-flash-api` / `genie-4-live-world` | Gemini SDK/CLI 开发参考 |

### 2.2 本机自定义 Skills（`~/.gemini/config/skills/`）

| Skill 名称 | 用途 | 本地凭据位置（不入库，权限 `0600`） |
| --- | --- | --- |
| `workbench-aliyun-ecs` | 阿里云 Workbench CLI 运维 ECS（部署 `deploy/server/*`、`deploy/crew-feed/*`、`deploy/calendar-feed/*`、TLE 镜像刷新、日报/内容巡检与备份核验） | `~/.workbench/config.json` |
| `harmony-dashboard-api` | 通过开源鸿蒙应用市场第三方看板 API 按需实时查询应用下载量、评分、增长榜与市场总量（无密钥、仅带 `User-Agent`，遵循不原样落盘/不宣称官方数据条款） | 无需凭据 |
| `clash-verge-control` | 诊断本机代理网络与测速切节点，保障 GitHub / CelesTrak / NASA / Wikipedia 等上游数据与文档访问 | 本机 Clash Verge 配置 |

---

## 3. 项目内配套 CLI 与镜像脚本

| 脚本 | 路径 | 用途 |
| --- | --- | --- |
| 星象仪语义 CLI | `scripts/stellarium-cli.mjs` | 通过原生命令目录驱动面板、状态查询与回归测试 |
| 读屏控件树断言 | `scripts/ohos-ui-dump.mjs` | 基于 `uitest dumpLayout` 做真机 UI 自动化断言 |
| Gitee 源码快照镜像 | `deploy/server/gitee-mirror-auto.sh` + `gitee-mirror.sh` | Mac `launchd` 定时把 `harmonyos/deploy/docs/scripts` 同步到私有 Gitee 镜像仓（令牌存 `~/.config/skyinstrument/gitee.token`） |
| ECS 运维与容灾脚本 | `deploy/server/skyinstrument-*` | 健康检查、每日简报、AI 内容巡检、静态完整性校验、本地与 Gitee 运维记录备份 |

---

## 4. 换机恢复与安全红线

- **严禁入库**：`~/.agc/agc_private.json`、`~/.workbench/config.json`、`~/.config/skyinstrument/gitee.token`、签名 `.p12`/`.p7b`/`.cer`、ECS `/etc/skyinstrument/*.conf`、`/etc/nightwindow-api.env`。
- 完整灾备与服务端重建步骤见 [docs/ops/RECOVERY.md](../ops/RECOVERY.md)。
