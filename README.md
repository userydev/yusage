# YUsage

简体中文 · [English](README.en.md)

<img src="Artwork/YUsage.iconset/icon_128x128.png" width="72" height="72" alt="YUsage 应用图标">

**在 Mac 菜单栏查看 Codex、Claude Code 等编程 Agent 还剩多少额度、几点重置。** YUsage 复用本机客户端的登录，汇总 Token 用量，并跟踪面向用户的重置与发卡消息。

[下载 macOS 版](https://github.com/userydev/yusage/releases/latest) · [支持的客户端](#支持的客户端) · [重置消息数据源](#重置消息数据源)

![YUsage 额度一览，显示各 Agent 的剩余额度、重置时间、消耗热力图和重置消息](docs/screenshots/quotas-zh-Hans.png)

*界面配图使用示例额度、用量和消息。*

## 安装与连接

1. 在 [GitHub Releases](https://github.com/userydev/yusage/releases/latest) 下载 DMG，打开后把 YUsage 拖到「应用程序」。通用安装包支持 **macOS 14.0 或以上**，适用于 Apple 芯片和 Intel Mac。
2. 登录要监控的 Agent，再打开 YUsage。菜单栏图标点开后会显示剩余额度，底部窗口按钮打开主窗口。
3. 在主窗口的 **Agent 与登录** 查看连接状态。点 **重新检测** 获取新读数。Claude Code 可点 **授权登录 Claude Code…** 发起终端登录。 [Claude Code 登录说明](https://code.claude.com/docs/en/authentication)

Release 页随 DMG 提供 SHA-256 校验文件。安装包使用临时签名，遇到首次打开的验证提示时，可先核对校验值。 [Apple 打开应用的说明](https://support.apple.com/zh-cn/102445)

## 功能

### 菜单栏与额度一览

菜单栏外框的粗边表示剩余额度，格点表示距重置的时间。点开弹窗可查看各周期的剩余百分比和近期消息。**额度一览** 对比各 Agent 的 5 小时、周或月额度，显示重置时间和消耗热力图。账户提供数据时，也会显示 Codex 积分和可用卡片张数。支持多个额度组时，可在 Agent 行切换。

齿轮可调整颜色、方形或圆形外框、像素标记及语言。显示模式支持最多两个 Agent 常驻、单格轮询、事件优先和跟随应用。**跟随应用** 会为每个正在运行且启用了监控的桌面 Agent 显示单独的额度项。额度显示可同时展示可用周期，也可每 5 秒轮换一格。

<img src="docs/screenshots/menu-zh-Hans.png" width="382" alt="菜单栏弹窗里的新消息和五个 Agent 的剩余额度">

### 用量日历与分析

- **用量日历** 在一张 12 个月热力图上显示本机每日 Token 用量。点选日期可查看各 Agent 的用量、额度重置和重置卡到期时间。
- **用量分析** 可按 Agent、模型、项目和时间段筛选，从用量趋势下钻到会话。面板会分析长上下文、缓存重建或子代理等消耗原因，覆盖程度取决于客户端日志提供的字段。
- **等价 API 费用** 按已标价模型的公开 API 费率折算，用来比较不同会话或模型的用量，也可切到 Token 视图。实际账单请查看对应用量服务。

![用量日历及用量分析摘要，包含每日热力图、当日数据、API 费用估算和上下文指标](docs/screenshots/calendar-zh-Hans.png)

### 消息与提醒

在 **消息** 页查看公开预告、全员重置、发卡消息和个人到账，也可按 Agent 或未读状态筛选。能解析的生效时间以系统时区显示，并在需要时附上太平洋时间。消息保留原文链接，点通知即可打开原帖，个人到账则打开对应 Agent 的消息页。

读取公开消息默认开启。需要通知时，在 **消息 → 开启系统通知** 授权。在 **额度一览 → Agent 行 → …** 可单独设置该 Agent 的 **周期重置提醒** 和 **公开重置消息通知**。

![消息页中的 Codex 重置预告、Antigravity 全员重置、Codex 示例个人到账和公开发卡公告](docs/screenshots/messages-zh-Hans.png)

## 支持的客户端

| Agent | 额度与登录 | 本机 Token 记录 |
| --- | --- | --- |
| Codex | 使用已登录的 Codex App Server 查询周期额度与账户读数。 | 会话与归档中的 `rollout-*.jsonl` / `.jsonl.zst`。 |
| Claude Code | 优先读订阅用量接口，再按登录和数据可用情况使用 CLI `/usage`、状态栏 `rate_limits` 或 Claude Desktop 快照。 | Claude Code 项目会话的 `.jsonl` 日志。 |
| Antigravity | Antigravity CLI `agy` **1.1.11 或以上**，通过 `/quota` 读取模型组额度。 | 桌面端和 CLI 的 `transcript.jsonl` 会话日志。 |
| Cursor | 复用桌面登录读订阅用量。验证为同一已迁移账户时，会提示额度由 Grok Build 提供。 | Cursor 本机 `state.vscdb`。 |
| Grok Build | 统一 CLI 使用 `grok usage --json`，旧 CLI 通过 `grok agent stdio` 查询订阅额度。 | 各会话的 `usage.json`，按轮次统计。 |
| OpenCode | 检测本机鉴权配置。 | `opencode.db` 中随消息记录的 Token 数。 |
| Kimi Code | 检测本机鉴权配置。 | `wire.jsonl` 会话日志。 |
| GitHub Copilot | 检测桌面应用。 | 客户端写入本机 `session-store.db` 的 Token 数。 |
| DeepSeek TUI | 检测本机鉴权配置，提供配置命令。 | — |

[额度采集实现](Sources/YUsageCore/LocalProviders.swift) · [Token 日志与数据库读取实现](Sources/YUsageCore/DailyTokenSources.swift)

## 重置消息数据源

### 公开消息

公开来源提供**预告、全员重置和发卡公告**。下表列出客户端实际轮询的地址和通常间隔。消息页的来源入口可查看实际读取状态。齿轮设置中的 **读取公开重置消息** 控制订阅。

| 对应 Agent | 来源 | 实际读取地址与方式 | 间隔 |
| --- | --- | --- | --- |
| Codex | [Tibo · X @thsottiaux](https://x.com/thsottiaux) | 第三方服务 [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) 转取 X 原帖。 | 10 分钟 |
| Codex | [Tibo · Bluesky 镜像机器人](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky 公开作者订阅](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) 补充 Tibo 的帖子。 | 15 分钟 |
| Claude Code | [ClaudeDevs · X @ClaudeDevs](https://x.com/ClaudeDevs) | 通过 [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) 读取公开发卡帖。 | 10 分钟 |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | 第三方 [RSS](https://geminireset.com/feed.xml)，收录 `@_mohansolo`、`@_anshulr` 和 `@antigravity` 发布的一次性重置消息。 | 10 分钟 |
| 全部 Agent | YUsage 精选 | 维护者通过 GitHub [`feed/resets.json`](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json) 补充消息、校准生效时间或撤回条目。 | 15 分钟 |

同一消息的原帖、镜像或精选条目会尽可能合并。遇到上游限流或故障会延后重试。公开订阅使用匿名请求，账户读数使用本机已有登录。 [公开源配置](Sources/YUsageCore/PublicResetPost.swift) · [精选源格式](docs/feed.md)

### 个人额度和卡片

| 数据 | 账户来源 | YUsage 如何判断 |
| --- | --- | --- |
| Codex 重置卡 | 本机 Codex App Server 的 `account/rateLimits/read` → `rateLimitResetCredits`。 | 显示可用张数和账户返回的到期信息。新的可用卡或同一账户的库存增加可触发到账提醒。Codex 积分余额来自同一响应的 `credits` 字段，单独显示。 [Codex 重置说明](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code 重置卡 | 已登录的 Claude Code 用量接口 `api.anthropic.com/api/oauth/usage?cedar_ember=1` → `cedar_ember.grants`。 | 根据账户读数显示可用张数、待生效批次和到期时间，比较同一账户读数识别到账。 [Claude 重置说明](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) |
| Antigravity 个人用量 | 已登录的 `agy /quota` 额度读数及 `/credits` 返回的 Google AI 积分。 | `/quota` 提供个人模型额度，Google AI 积分单列为余额。 |
| 日常周期重置 | 支持额度监控的 Agent 返回的周期和已用比例。 | 预计时间到了会先显示 **到点待确认**，收到新周期的读数并确认额度恢复后才提醒。 |

首次卡片库存读数会建立基线，日历的到期标记使用账户报告的时间。 [账户数据解析](Sources/YUsageCore/ProviderDecoders.swift) · [到账判断](Sources/YUsageCore/CreditMonitoring.swift)

## 本机数据与开发

YUsage 在本机读取并增量索引客户端日志。额度快照、设置、消息和索引保存在 `~/Library/Application Support/YUsage/`。可用 `YUSAGE_DATA_DIR` 指定独立数据目录。

<details>
<summary>从源码构建与排查</summary>

需要 Swift 6 与 macOS 开发工具（含 `iconutil` 和 `codesign`）。使用 Xcode 16 搭建构建环境需要 macOS 14.5 或以上，macOS 14.0–14.4 可用独立 Swift 6 工具链配合本机 SDK。 [Swift 安装说明](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

- `swift run YUsage --probe` 检查本机额度来源、读数时间和可用卡片。
- `swift run YUsage --probe-public-feeds` 检查五个公开订阅的读取状态。
- 要复用现有的 Claude Code 状态栏，可把 `YUsage --capture-claude-statusline` 用绝对路径接到原命令的管道前端，原始输入会继续传给后续命令。
- 可将经过核实的官方活动写入数据目录下的 `credit-announcements.json`。文件是对象数组，每条含 `id`、`agent`、`title`、`sourceURL`、`opensAt`、`eligibility`。`sourceURL` 使用受支持的官方 HTTPS 链接，`opensAt` 使用未来的 ISO 8601 时间。
- `swift test` 运行测试。打包使用仓库内的图标，重新生成图标时才需要对应的设计工具。 [发布流程](docs/releasing.md) · [图标生成脚本](Artwork/make-icon.cjs)

</details>

## 许可证

YUsage 使用 MIT 许可证。依赖 `libzstd` 及其中的 xxHash 使用 BSD 许可。Agent 标志来自 Lobe Icons，历史原型中的 RunCat365 和 Lucide 各自适用其授权。 [MIT](LICENSE) · [第三方图标](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) · [zstd](scripts/licenses/zstd.txt) · [xxHash](scripts/licenses/xxhash.txt) · [RunCat365](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) · [Lucide](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
