# 星象仪在线数据镜像（TLE + 目录）

把国外的星历/目录源（CelesTrak、SatNOGS、Stellarium 各插件目录）在**自己的 ECS** 上抓一份，
再以静态站点对外提供。App 端用 `--source-mode mirror --mirror-base-url https://<域名>` 构建，
就只依赖自家域名，不再直连国外。

## 目录内容

| 文件 | 作用 |
|---|---|
| `sources.json` | 要镜像的源清单（由仓库 `data/ohos/network-sources.json` 导出，含 `mirrorPath`） |
| `fetch-mirror.mjs` | 抓取脚本：原子落盘 + 格式校验 + 失败保留上一版 + 写 `manifest.json` |
| `build-satcat-enrichment.mjs` | 生成 `satcat_meta.dat` / `launch_enrichment.json` / `docking_events.json` |
| `build-station-oem.mjs` | 抓取 NASA ISS & CMSE/BACC 天宫官方 CCSDS OEM 并清洗分段输出 `stations_oem.json`（无变更跳过写盘保留 ETag） |
| `run-mirror.sh` | `flock` 互斥总入口；即使 `fetch-mirror.mjs` 部分源失败（exit 1）仍继续执行富集与 OEM 抓取 |
| `nginx-tle-mirror.conf` | 只读静态站点（`/v1/catalogs/...`，支持 gzip + `ETag` / `Last-Modified` / `304`） |
| `tle-mirror.service` / `tle-mirror.timer` | systemd，每 2 小时刷新一次（`MemoryMax=256M` / `CPUQuota=50%`） |

当前镜像的路径约定：

```
/v1/catalogs/satellites/stations.3le
/v1/catalogs/satellites/stations_oem.json
/v1/catalogs/satellites/satcat_meta.dat
/v1/catalogs/satellites/launch_enrichment.json
/v1/catalogs/satellites/docking_events.json
/v1/catalogs/satellites/visual.3le
/v1/catalogs/satellites/active.3le
/v1/catalogs/satellites/satnogs.json
/v1/catalogs/exoplanets.json
/v1/catalogs/meteor-showers.json
/v1/catalogs/novae.json
/v1/catalogs/supernovae.json
/v1/catalogs/pulsars.json
/v1/catalogs/quasars.json
/v1/manifest.json
```

## 加固版本（2026-11-12 已部署）

已完成 Linux 身份迁移、历史文件隔离和状态接口部署。上线记录及回退边界见 `docs/harmonyos/server/TLE-DEPLOYMENT-2026-11-12.md`。以下描述为当前版本；文末 11 月 3 日及 11 日记录保留历史语境。

抓取器只接受注册的 HTTPS 源，每源总超时 60 秒；先检查 Content-Length，再对解压后的响应流计数，最多 16 MiB，拒绝无效 UTF-8。原始响应字节用于文件、大小与 SHA-256，避免编码转换导致校验值不一致。

- CSV 必须有完整 GP 列头、至少一行数据、有效 NORAD 编号/日期/数值和轨道范围；支持引号、转义双引号、逗号和 CRLF。
- TLE 必须是完整 3LE 三行组、同一编号、69 字符轨道行、正确校验和及基本轨道字段；SatNOGS 必须是非空数组，编号与有效 TLE 对相符。
- 六类 JSON 目录验证各自集合键、版本、条目对象和最低数量；支持既有数字/数字字符串版本。它不是各目录全部科学字段的验证器。
- 未支持的格式（包括当前 MPC 页面）返回 `unsupported_format`，不发起下载；不再把任意文本当作有效资源。

公开清单只包含公共 `/v1/catalogs/...` 路由和白名单元数据，不输出服务器 root、上游地址或原始异常。`ok` 表示该源最近记录的刷新结果，`status` 为 `fresh` / `stale` / `unavailable`；`available` 表示磁盘文件经过本轮重新验证，`stale` 明确标注失败回退。`fresh` 只表示抓取验证成功，不保证轨道历元足够新。

失败保留有效原文件。仅在旧文件通过新格式校验、且已有 SHA-256/大小与文件相符时，保留其 `bytes`、`sha256`、`lastSuccessAt`；只有旧版成功清单才可用 `generatedAt` 迁移成功时间。旧版失败记录若没有哈希，可从有效文件恢复哈希/大小，但 `lastSuccessAt` 为 null，不以文件修改时间伪造新鲜度。损坏文件移入公开目录外的 `.quarantine`（0700），原 URL 返回 404；不能只修改清单却继续公开坏文件。

每个资源与清单通过同文件系统临时文件、fsync、rename 发布，临时文件放在 root 而非公开的 `root/v1` 内。生产刷新统一通过 `run-mirror.sh` 的进程级 flock 互斥锁运行，取得锁后才能清理崩溃遗留的 `.refresh.lock`。禁止绕过包装器直接运行 Node 写生产目录。每批网络预算 600 秒，单源最多再占 60 秒，systemd 总限时 900 秒。root 数据目录必须可信，不含指向目录外的符号链接。

`--validate-only` 只复核已有文件并隔离坏数据，不访问上游。`publish-status.mjs` 每 5 分钟本地生成 `/v1/status.json`；清单超过 12 小时不再报告 fresh。清单和状态 HTTP 缓存为 60 秒，资源沿用已有缓存。状态发布器无网络权限、不使用付费 API、不持有通知凭据。

任一选中源失败返回退出码 1，但仍写入完整清单并发布其他有效源。`--only` 保留并复核未选中的注册资源，不清空它们；`--dry-run` 仍抓取并验证，但不写文件或获取写锁。清单原子替换不等于多文件事务：固定 URL/缓存仍可能跨代，签名、不可变版本 URL、整体激活和客户端回滚留给后续 v2。

## 身份迁移流程（本实例已执行）

按 `docs/harmonyos/server/SERVER-SECURITY.md` 在获准维护窗口内执行，Workbench 必须验证实际 OS 身份；日常 skyops 不负责提权。

1. 先确认刷新没有运行，备份原 unit、drop-in、脚本、注册表与清单；记录 owner/mode。暂停后续 timer 调度需纳入维护授权。
2. 建立无登录 shell、无密码、无 sudo/附加权限的系统用户和组 `tle-mirror`。保持 `/opt/tle-mirror` 和脚本为 root 所有且服务用户不可写；仅 `/srv/tle-mirror` 数据树交给该账号，目录 0755、公开文件 0644，保持 nginx 可读。不要递归改动网站目录或凭据。
3. 安装新 unit 后检查合并配置：空 capabilities、NoNewPrivileges、严格只读系统、私有临时目录/设备、唯一持久可写数据目录；MemoryHigh 192 MiB、MemoryMax 256 MiB、CPUQuota 50%、TasksMax 32、NOFILE 256。这些是初始限制，需维护环境验证峰值和 900 秒整批时限。
4. 当前线上有 `health.conf`，使用忽略错误的 `ExecStartPost` 并引用可选通知环境文件。刷新现在会在部分失败时退出 1，普通 ExecStartPost 不会执行；迁移时应另设受限的失败通知/状态检查单元，或先禁用旧 hook。核对它的读写目录与凭据访问需求，不要为兼容 hook 放宽抓取器权限或把通知密钥交给抓取器。
5. 在目标 Linux 上运行 `systemd-analyze verify`，检查 effective User/Group、目录可写/不可写边界。先用本地 fixtures 测试，再按维护授权进行一次刷新；核对成功/失败、清单、静态读取和 timer 下次时间。当前 MPC 不支持仍会导致非零，不能以全成功作为预期。
6. 若失败，保留诊断和上一版数据；按记录恢复原文件、身份归属和 unit 配置。不要自动退回 root 重跑；回退旧 root 单元必须作为明确维护决定。2026-11-12 已通过 `deploy-hardened.sh` 完成此流程，旧通知 hook 移入服务器备份，独立状态 timer 已启用。

## 离线测试

从仓库根执行 `node --test deploy/tle-mirror/test/fetch-mirror.test.mjs`。网络入口全部注入 mock fetch；测试仅使用本地 fixtures、现有随包 JSON 和临时目录，不访问生产或上游。Node 18+ 可运行抓取器；本次实测 Node 26.7.0。审计与测试结果见 `docs/harmonyos/server/SERVER-RESOURCE-AUDIT-2026-11-11.md`。

## 抓取失败的两种已知情况

- `satellites.tle.active` 常返回 **HTTP 403**：CelesTrak 对 `GROUP=active` 这类大分组限制自动抓取。
  脚本会保留上一版文件；首次部署时可用仓库里已构建的 `satellites.json` 兜底，或降低刷新频率到每天一次。
- `catalog.mpc` 返回的不是预期格式（页面变动/需要不同参数）：脚本按“格式不符”拒收，不会写坏文件。

## App 侧怎么接

```bash
# 用镜像构建（替换 upstream）
node scripts/update-ohos-astronomy-data.mjs --all \
  --source-mode mirror \
  --mirror-base-url https://<域名>
```

镜像地址与 `data/ohos/network-sources.json` 里的 `mirrorPath` 一一对应，改域名只改 `--mirror-base-url`。

## 已部署实例（2026-11-03）

| 项 | 值 |
|---|---|
| 实例 | `i-uf68vk358s8l58afzswt`（cn-shanghai，2 vCPU / 1.8 GiB / 40 GiB，Alibaba Cloud Linux 3） |
| 脚本 | `/opt/tle-mirror/`（`fetch-mirror.mjs` + `sources.json`） |
| 数据 | `/srv/tle-mirror/`（约 7.7 MB） |
| 对外 | `https://skyinstrument.cn/v1/...`（挂在既有站点的 apex server 块里） |
| 刷新 | `tle-mirror.timer`，每 3 小时；`systemctl list-timers tle-mirror.timer` |
| 配置备份 | `/etc/skyinstrument-website/nginx.conf.bak-20261103015512` |

注意这台机器上跑了**两个** nginx 实例，pid 文件不同，别混：

- `/etc/skyinstrument-website/nginx.conf` → 80/443，site（`skyinstrument.cn`），镜像就挂在这里
- `/etc/skyinstrument/nginx.conf` → 仅 127.0.0.1:8080

改完配置只重载站点那个：

```bash
nginx -t -c /etc/skyinstrument-website/nginx.conf && \
  nginx -s reload -c /etc/skyinstrument-website/nginx.conf
```

回滚：把 `.bak-*` 覆盖回去再 reload 即可（`/v1/` 那一块是唯一改动）。

2026-11-11 只读复核：即使每 3 小时刷新，`satellites.csv.active` 仍返回上游 403，公开文件停留在 11 月 4 日；不能承诺三小时间隔避免限流。`catalog.mpc` 无有效镜像。以上部署表是历史记录，本地加固尚未上线。
