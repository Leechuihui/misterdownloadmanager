# Libre Download Manager 架构分析报告

> 本文基于仓库源码（`docs/ARCHITECTURE.md`、`Cargo.toml`、`crates/**`）整理，是对自由高速下载器（Libre Download Manager，简称 LDM）技术架构的独立分析。文档只描述已经存在的设计，不含规划性内容。

## 1. 项目概述

LDM 是一款以 Rust 编写的跨平台下载管理器，图形界面使用 egui，支持 Windows、Linux 与 macOS，另有一条 Android 分支链路（`crates/android`、`crates/adblock`）。项目以 GPL-3.0-or-later 发布，采用 Cargo 工作区组织，当前 workspace 版本为 `0.6.0-pre.1`，`rust-version = 1.98`，`edition = 2024`。

规模基线（本仓库统计）：20 个 crate、375 个 `.rs` 文件、约 34.4 万行 Rust、87 种界面语言、37 篇用户文档。

工程上最值得注意的不是功能罗列，而是它的几条硬约束：

- **依赖单向向内**：`app`、`cli`、`mcp`、`nmhost`、`remote` 依赖 `engine` 与 `ipc`，而引擎对 UI 一无所知；应用只通过引擎的事件（进度、分段表快照、完成、失败）观察它。
- **平台差异被隔离在边界之后**：Windows 专有调用只出现在 `win32.rs`，Linux/macOS 对应物只在 `unix.rs`，其余文件是安全的可移植 Rust。
- **纯函数优先**：分段规划器、ZIP 目录解析、站点页解析等关键逻辑都是无 I/O 的纯函数，可被随机模拟与 fuzz 直接验证。

## 2. 仓库分层

| 路径 | crate | 职责 |
|---|---|---|
| `crates/engine` | `LDM-engine` | 单文件下载：探测、分段规划、连接工作线程、续传状态、按主机限速、令牌桶、校验和、代理脚本 |
| `crates/app` | `LDM-app` | 桌面应用（`libredownloadmanager.exe`，egui）：列表、分类、队列、计划任务、对话框、托盘、设置 |
| `crates/cli` | `LDM-cli` | 无头下载（`get`、`resume`）、视频、种子与自动化 API 命令 |
| `crates/mcp` | `LDM-mcp` | MCP 服务器，让 AI 助手通过自动化 API 列出、添加、控制下载 |
| `crates/remote` | `LDM-remote` | 局域网远程控制（#141）：HTTPS 服务、配对码、设备令牌、自签证书 |
| `crates/aria2` | `LDM-aria2` | aria2 JSON-RPC（#2171）：`/jsonrpc` 的 HTTP 与 WebSocket 端点 |
| `crates/nmhost` | `LDM-nmhost` | 浏览器原生消息主机，把扩展捕获的下载交给应用 |
| `crates/ipc` | `LDM-ipc` | 单实例通道、数据目录、捕获规则、站点规则（UA、请求头、连接数、代理） |
| `crates/debrid` | `LDM-debrid` | 离线下载服务（Real-Debrid、AllDebrid、Premiumize、TorBox、Mega-Debrid）把网盘链接换成直链 |
| `crates/cnl` | `LDM-cnl` | Click'n'Load 2（#37）：监听 `127.0.0.1:9666`，把链接站点的提交读成包 |
| `crates/extract` | `LDM-extract` | 解压：zip/tar/gz/xz 进程内处理，7z/RAR 走外部 7-Zip；归档测试（`check.rs`） |
| `crates/geo` | `LDM-geo` | 服务器归属国家（#140）：由 DB-IP Lite 数据生成的 IP 段表，本机查询 |
| `crates/tools` | `LDM-tools` | 经 yt-dlp/ffmpeg 取视频、经 gallery-dl 取图集；绑定网卡时走本地代理中继 |
| `crates/crash` | `LDM-crash` | 崩溃与卡死报告：监视进程、进程外 minidump、符号化栈 |
| `crates/torrent` | `LDM-torrent` | 经 librqbit 的 BitTorrent 与磁力链接 |
| `crates/labserver` | `LDM-labserver` | 带故障注入的 HTTP Range / FTP 测试服务器 |
| `crates/adblock` | `LDM-adblock` | Android 浏览器广告与追踪拦截，基于 adblock-rust |
| `crates/android`、`crates/filedialog`、`crates/version` | — | JNI 桥、文件对话框、版本号形式 |
| `extension/` | — | Chromium（MV3）与 Firefox 扩展 |
| `docs/`、`website/` | — | 用户指南、架构文档、基准数据；官网把指南做成帮助页 |

## 3. 下载引擎

引擎是整个系统的重心，其数据流可以概括为：

```text
Download
 ├─ probe()            取大小、是否可续传、校验器（ETag / Last-Modified）、文件名
 ├─ Planner（纯函数）   分段表：首轮按连接数等分；空闲连接到来时对半切分最大剩余段
 │                     （除非该段在约 4 个首字节时间内会被其连接读完），否则接管静默连接的末段
 ├─ Worker × N         每连接一条 HTTP/1.1，跨段复用；远慢于同伴者、
 │                     或其他连接仍在收数据而自己静默 2 s 者重连
 │    └─ 按偏移写入 <name>.LDM.part（稀疏创建）
 ├─ HostLimits         学习每个服务器可接受的连接数
 ├─ Limiter（共享）     单下载与全局令牌桶
 ├─ State              分段表原子落盘（craft-atomic），崩溃安全续传
 └─ events → channel   Progress / Done / Failed
```

关键机制与取舍：

- **分段只由规划器决定**：`planner.rs` 实现 IDM 文档化的规则，工作线程写盘前必须 `claim` 字节、写后 `commit`，切分点从已认领位置起算，因此永不切进正在写入的区间；切分点尽量对齐 4 KiB。
- **顺序预览单独成模**：Preview 模式下每连接至少取 4 MiB 或自身 4 秒的吞吐（上限 64 MiB）后交给下一个空闲连接，保持连接贴近文件开头。
- **无 Range 的服务器降级**：返回无长度、无范围时走单连接顺序写（`single_stream`），并标记为可能永不结束（网络电台、摄像头）；`Download::keep` 能在当前位置收尾（#1780）。
- **归档先测后信**：`check.rs` 把每个条目读回并对 CRC（7-Zip 在装有时测 7z/RAR，ZIP 进程内自测），结果落成 `Verdict`；重叠条目的 ZIP 不读即判损坏。
- **损坏归档可自愈**：归档测试发现可定位的损坏后，把文件重新变回 part 文件（`repair.rs`），只保留受损区间重取，每段提前几个字节做重叠校验；服务器端文件变了则以 `FileChanged` 失败。
- **链接到地址的站点模块**：`sites/` 下各站点模块（Google Drive、MediaFire、Rapidgator、LuluStream 等）把链接变成文件地址、读取确认表单与错误页，并在地址过期时取新地址；各站点知识留在自己的模块里，引擎保持通用，解析函数不碰网络。Gofile 只认浏览器给出的直链，Internet Archive 则把 302 重定向与 `archive.org` 域内 Cookie 一并带过去，让受限条目也能取到。
- **FTP/FTPS 复用同一骨架**：分段 = `REST` + `RETR`（控制会话），`SIZE`/`MDTM` 代替响应头，会话按下载池化复用。
- **内存与磁盘背压**：批量缓冲、`hold_cap`/`hold_budget`/`hold_ceiling` 限制在途字节，`slowdisk.rs` 模拟慢盘并据此调整冲刷节奏。

## 4. 应用层与界面

单个 egui 窗口绘制到固定像素坐标，每个对话框各占一个即时 viewport。`app.rs` 持有状态（下载、队列、设置、选中项）并把菜单、工具栏、按键与 IPC 命令翻译成动作；每个对话框是独立模块并返回 `Outcome`。

- **主题系统**（#45）：`palette.rs` 以稳定键声明每个颜色/尺寸角色并给出经典外观的明暗值；`derive.rs` 用 OKLab 从少量种子推导整套调色板并守住 WCAG 对比度（文本 4.5:1、边线 3:1）；主题文件可继承、可只覆盖极少项，未知键只警告。
- **图标体系**：`themeicons.rs` 按用途命名绘制主题图标（16/24/32/48 px），缺失需求回退经典图标；文件名前的图标来自系统的 shell/Finder/图标主题。
- **绘制后端**：OpenGL（eframe glow）或经 wgpu 的系统图形 API，二者只取其一；首选后端无法启动时回退，卡死或连续两次丢卡会被记忆并在菜单中给出原因（#1974、#2128）。
- **数据与密钥**：列表与设置原子写入数据目录（`downloads.json`）；登录密钥存系统钥匙串（Windows 凭据管理器、Secret Service、macOS keychain），设置里只留 `keychain:` 引用。
- **被拒证书的提示**（#1964）：引擎交出 `CertInfo`，应用侧把证书暂存为 `once_certs`（“仍要继续”只对本次下载生效），并按 `cert_asks` 队列逐个弹出；只有交互启动的下载（`interactive_starts`，非队列或计划任务）才会提示。
- **自带工具自更新**（#1544、#1570）：yt-dlp、gallery-dl、ffmpeg 与 Node.js 的副本由程序自行下载。校验发布方签名（yt-dlp、gallery-dl、Node.js）或程序自己签名的构建清单（ffmpeg），只换更新版本、不降级，新版本先落到各自的版本目录，且要等没有下载、查询或其他运行中的任务时才切换。检查时机存 `<tools>/updates.json`，失败只记日志、不弹错。
- **无头模式**：`--headless` 用同一个 `App` 跑 `tick`，不建窗口，供 Docker 部署（`Dockerfile`、`docker/`）。

## 5. 浏览器集成

```text
page ──► extension ──native messaging──► LDM-nmhost ──ipc──► app
```

扩展先问主机该接管哪些类型，逐条比对，只有应用接受后才取消浏览器自身的下载。单条消息上限 1 MB；超出的链接按浏览器实际写入的宽度切段、携带 referrer 与 Cookie 分批送交（`wireSize`、`LinksPart`），应用收齐后再打开 Link grabber。工具栏弹窗按秒轮询最近下载，只经 `LDM_ipc` 问答，不会拉起应用。主机只服务 LDM 自己的扩展，扩展 ID 集中在 `crates/ipc/src/extension.rs`。

## 6. 远程控制与 aria2 RPC

两者都走同一条命令通道，请求都被校验后转成 `LDM_ipc::Command`，应用在下一帧作答：

- **远程控制**：每个局域网地址一个监听器，校验 `Host`、`Origin`、配对令牌，页面与文案都内置。
- **aria2 RPC**：`rpc.rs` 读请求或批处理，逐调用校验 `token:` 秘密（`system.multicall` 里的每个也校验），认参数与选项后按 GID 提问；`http.rs` 先校验世代、`Host`（防 DNS rebinding）、来源与错误秘密的节奏限制，WebSocket 以同样方式应答并推送通知。

## 7. 国际化

所有界面文本经 `crate::i18n`（craft-i18n catalog）取出。`tools/i18n/extract.py` 从源码重建 `en.tsv` 并为译者附注语境；`tools/i18n/translate.py` 只填 `#, machine` 行，人工复核过的行永不被覆盖，CI 的 `reviewed_guard.py` 拦住回退。catalog 按语言分别压缩进程序，运行时只解包当前界面语言。

## 8. 质量保障

- `cargo test` 除单元测试外，还借助 `LDM-labserver` 注入慢连接、断连、拒连、无范围、文件变更等故障做端到端下载测试。
- 纯函数被随机模拟与 fuzz 覆盖（如 `fuzz/fuzz_targets/zip_directory.rs`、规划器的随机仿真）。
- `tools/bench` 跑公开发布的测速对比，原始数据在 `docs/bench/`。
- 帮助页图片由 `tools/shots` 从无障碍树自动裁剪标注，CI 保持清单、页面与文件同步。

## 9. 设计原则小结

1. **纯逻辑与 I/O 分离**，让最难的部分可以被穷举与模糊测试。
2. **单一职责的 crate 边界**，依赖只向内，UI 换不掉引擎。
3. **平台差异集中封装**，其余代码可移植。
4. **失败可恢复**：崩溃安全状态、损坏归档自愈、后端回退、站点过期地址重取。
5. **隐私默认**：密钥进钥匙串，地理查询只在本机。
6. **开放协作**：GPL-3.0-or-later，文档、基准与截图流程都可复现。

---

本文与 `docs/ARCHITECTURE.md` 互补：后者按模块给出实现级说明，本文给出分层视角与设计取舍。
