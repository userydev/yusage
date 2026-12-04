# YUsage

简体中文 · [English](README.en.md)

<img src="Artwork/YUsage.iconset/icon_128x128.png" width="88" height="88" alt="YUsage 应用图标">

**YUsage 是一款原生 macOS 菜单栏工具，用来查看 AI Agent 的剩余额度、重置倒计时和发卡消息。** 它复用本机客户端的登录，把每日 Token 用量汇总进 12 个月日历，并通过 macOS 通知中心发送你开启的额度和重置卡提醒。

[开始使用](#开始使用) · [功能介绍](#功能介绍) · [支持的客户端](#支持的客户端) · [重置卡监控](#重置卡监控)

![YUsage 中文用量日历。左侧是 Agent 列表，中间是 12 个月热力图，右侧是当日用量、额度重置与卡片到期。](docs/screenshots/calendar-zh-Hans.png)

*用量日历。界面配图来自开发版，额度、用量和个人到账记录为示例，重置卡记录同时展示一条历史公开预告。*

## 开始使用

运行需要 **macOS 14.0 或以上**。在 [GitHub Releases](https://github.com/userydev/yusage/releases/latest) 下载通用版 DMG，打开后把 YUsage 拖到「应用程序」。安装包使用临时签名。首次打开时如遇 macOS 验证提示，请核对发布页的校验值，并参阅 [Apple 的打开说明](https://support.apple.com/zh-cn/102445)。

从源码构建需要 **Swift 6** 和 macOS 开发工具（含 `iconutil`、`codesign`）。使用 Xcode 16 搭建构建环境时需 macOS 14.5 或以上。macOS 14.0–14.4 可用独立 Swift 6 工具链配合本机 SDK。[Swift macOS 安装说明](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

1. 在要监控的 Agent 客户端登录，打开 YUsage。
2. 点菜单栏图标查看剩余额度。点弹窗底部的窗口按钮打开主窗口，或右键菜单栏图标选择打开主窗口。
3. 在侧栏的 **Agent 与登录** 检查连接状态，必要时点 **重新检测**。Claude Code 可用 **授权登录 Claude Code…** 在终端完成官方登录。[Claude Code 登录说明](https://code.claude.com/docs/en/authentication)
4. 在 **额度一览** 对应 Agent 的 **…** 菜单开启所需提醒，并允许 macOS 通知。可在页面右上角的齿轮菜单发送测试通知。

## 功能介绍

### 菜单栏

- **一眼扫过额度与时间**。每个 Agent 的图标旁显示对应的额度周期。外框粗边表示剩余比例，框内计时格表示距重置的时间。点开弹窗后可查看各周期的精确百分比。
- **选择显示方式**。可常驻最多两个 Agent、每 12 秒轮换显示一个 Agent，或优先显示有事件的 Agent。受监控的 Agent 桌面应用位于前台时，菜单栏优先显示它。
- **跟随应用**。每个正在运行且启用了额度监控的桌面 Agent 各有一个独立的额度项，最多两格宽。未读红点在额度项右上角。按住 ⌘ 可把额度项拖到对应应用的菜单栏图标右侧。悬停可查看额度归属。 [Apple 菜单栏说明](https://support.apple.com/guide/mac-help/mchlp1446/mac)
- **选择额度显示**。所有菜单栏模式共用一个设置，可同时显示 5 小时和周额度，也可每 5 秒轮换显示一格。
- **调整外观与语言**。菜单栏弹层和主窗口「用量日历」的齿轮都能打开设置。点击图标预览即可应用显示方式、额度组合、颜色、外框或标记形状。标记形状也会同步到两种热力图和侧栏状态灯。界面及后续通知可选择简体中文、English 或跟随系统。

<img src="docs/screenshots/menu-zh-Hans.png" width="352" alt="彩色菜单栏外框、未读红票券，以及五个 Agent 各自的剩余额度">

*菜单栏读数与弹窗。*

### 用量日历

- 主窗口默认打开连续 **12 个月**的日历，包含过去九个月、当月和未来两个月。每列一周、每格一天，颜色越深代表当天记录的 Token 越多。点 **今天** 可回到当天。
- 点选日期查看各 Agent 的 Token 数、额度重置周期、卡片到期时间和张数。**彩色描边**表示额度重置，**票券**表示卡片到期。窄窗口将明细放到热力图下方。
- 首次打开时在后台扫描本机记录，之后增量更新索引。Token 按本机时区汇总，并计入各来源所报告的缓存用量。中文使用万、亿，英文使用 K、M、B，悬停可查看完整数字。已检测到的客户端若在所选日期没有可读取的计数，会列在 **未取得记录** 中。

### 额度一览与登录

- **额度一览**按 Agent 对比 5 小时、周或月的剩余额度、已用比例和重置时间。支持模型组的 Agent 可切换模型组。开发版也会显示 Codex 返回的积分余额。
- **使用信息**的热力图根据本机观察到的额度变化逐步积累。5 小时、周、月分别以 5 分钟、3 小时、12 小时为一格，淡色空心格表示该时段还没有读数。悬停可查时间和消耗的百分点。
- 在 **Agent 与登录** 查看本机桌面应用、CLI 和数据读取状态。可打开客户端、复制登录命令、重新检测，或按 Agent 暂停额度监控及相关提醒。

![YUsage 中文额度一览。五个 Agent 各有一行，展示剩余额度、重置倒计时及用量热力图。](docs/screenshots/quotas-zh-Hans.png)

## 支持的客户端

| Agent | 额度与登录 | 日历的 Token 来源 |
| --- | --- | --- |
| Codex | 已登录 Codex App Server 的 `account/rateLimits/read`，含额度周期和用量。可使用已安装的 CLI 或应用所带的可执行文件。 | 本机会话和归档的 `rollout-*.jsonl` / `.jsonl.zst`。 |
| Claude Code | 优先读已登录账号的订阅用量接口，随后尝试 CLI 的 `/usage`、已接入状态栏的 `rate_limits`、Claude Desktop 的本地快照。 | Claude Code 项目会话的 `.jsonl` 日志。 |
| Antigravity | 已登录的 Antigravity CLI `agy`（至少 **1.1.11**）。`/quota` 返回模型额度，`/credits` 返回 Google AI 积分。 | Antigravity 桌面端与 CLI 的本机会话 `transcript.jsonl`。 |
| Cursor | 复用 Cursor 桌面登录查询 `GetCurrentPeriodUsage`。本机旧账号已迁移且与已验证的 Grok Build 账号匹配时，额度由 Grok Build 提供。[Grok Build 合并说明](https://docs.grok.com/build/whats-new) | Cursor 本机 `state.vscdb` 中的用量记录。 |
| Grok Build | 统一 CLI 使用 `grok whoami` 验证登录，并用 `grok usage --json` 读取订阅额度。旧 CLI 继续通过 `grok agent stdio` 查询 `_x.ai/billing`。[Grok Build 文档](https://docs.grok.com/build/whats-new) | 本机会话的 `usage.json`。 |
| OpenCode | 检查本机鉴权配置并提供登录命令。 | OpenCode 本机 `opencode.db` 中随消息记录的 Token 数。 |
| Kimi Code | 检查本机鉴权配置并提供登录命令。 | 本机会话的 `wire.jsonl`。 |
| GitHub Copilot | 检测本机桌面应用，登录状态在客户端内查看。[GitHub Copilot 桌面应用](https://github.com/github/app) | 本机 `session-store.db` 中客户端写入的计数。 |
| DeepSeek TUI | 检查本机鉴权配置并提供配置命令。 | — |

[额度读取实现](Sources/YUsageCore/LocalProviders.swift) · [Token 日志与数据库读取实现](Sources/YUsageCore/DailyTokenSources.swift)

## 重置卡监控

重置卡可恢复卡片适用的额度，具体周期和有效期由供应商决定。YUsage 提供三种监控信息。

- **全员重置、重置预告或发卡公告**来自公开消息源，说明发放时间和适用范围。
- **待生效和个人到账**来自已登录账户的卡片数据。获得卡片后，可在相应服务的用量页面使用。
- **额度周期重置**根据对应账户的额度读数确认。到点后先显示 **到点待确认**，读到新周期及用量重置后才发出提醒。

YUsage 默认读取重置消息。在**额度一览**下方的**消息**页可查看即将生效的预告、按 Agent 或未读状态筛选，以及查看消息来源。菜单栏中，近期未读全员重置或预告显示红喇叭，卡片消息显示红票券。未显示的 Agent 有提醒时，最右侧出现红点。系统开启**减少动态效果**时标记常亮。

在 **额度一览 → Agent 行 → …** 中分别设置**周期重置提醒**和**公开重置消息通知**。在**消息**页开启系统通知，点通知会打开原帖并标为已读。没有原帖的到账消息会打开该 Agent 的消息页。

![Codex 中文重置卡记录。显示两张可用卡、最早到期时间、Tibo 经 FxTwitter 获取的历史预告，以及示例个人到账记录。](docs/screenshots/cards-zh-Hans.png)

### 个人账户读数

| Agent | 实际读取的账户数据 | 可以确认什么 |
| --- | --- | --- |
| Codex | 本机 Codex App Server 的 `account/rateLimits/read` → `rateLimitResetCredits`。开发版从 `rateLimitsByLimitId["codex"].credits` 或 `rateLimits.credits` 读取单独显示的积分余额。 | 当响应提供相应字段时，显示可用卡张数、可用卡明细和到期时间。到账根据新增卡记录或同一账户的库存增长识别。[OpenAI 重置卡说明](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code | 以本机 Claude Code 登录读取 `api.anthropic.com/api/oauth/usage?cedar_ember=1` 返回的 `cedar_ember.grants`。遇到 HTTP 400 或 403 时，YUsage 尝试不带查询参数的用量接口。 | 当账号返回授权数据时，显示可用张数、待生效批次和到期时间。到账根据同一账户的可用张数增长识别。CLI `/usage`、状态栏和 Desktop 快照提供额度数据。[Claude 重置卡说明](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) |
| Antigravity | 已登录的 Antigravity CLI `/quota` 与 `/credits`。 | `/quota` 是个人额度的依据，`/credits` 只返回 Google AI 积分余额。一次性额度重置的公开消息见下表。 |

启用监控的额度和卡片库存约每 3 分钟刷新一次。Antigravity 的积分余额约每 15 分钟读取一次。首次读到的库存作为后续对比的基线，卡片到期标记使用账户返回的时间。在消息页可查看发布时间及原帖链接。[账户字段解析](Sources/YUsageCore/ProviderDecoders.swift) · [到账与到期规则](Sources/YUsageCore/CreditMonitoring.swift) · [刷新规则](Sources/YUsage/AppStore.swift)

### 4 个公开来源与 YUsage 精选

| Agent | 原帖账号或整理来源 | YUsage 实际读取 | 类型 | 通常间隔 |
| --- | --- | --- | --- | --- |
| Codex | [Tibo · X @thsottiaux](https://x.com/thsottiaux) | [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) | 原帖账号，第三方转取 | 10 分钟 |
| Codex | [Tibo · Bluesky 镜像机器人](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky 公开作者订阅](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) | 自动镜像 | 15 分钟 |
| Claude Code | [ClaudeDevs · X @ClaudeDevs](https://x.com/ClaudeDevs) | [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) | 原帖账号，第三方转取 | 10 分钟 |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | [GeminiReset RSS](https://geminireset.com/feed.xml) | 第三方整理，筛选带原帖引用的已确认或已承诺重置 | 10 分钟 |
| 全部 Agent | [YUsage 精选](https://github.com/userydev/yusage/tree/feed) | [resets.json](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json) | 维护者发布、校准和撤回 | 15 分钟 |

- FxTwitter 时间线请求最近 20 条帖子（含回复），Bluesky 请求最近 50 条。GeminiReset 经 RSS 补充 Antigravity 相关的 X 原帖，取自 `@_mohansolo`、`@_anshulr` 或 `@antigravity`。公开请求不携带 Agent 账户凭据。相同消息会去重，可确认原帖时优先链接原帖。[公开源配置](Sources/YUsageCore/PublicResetPost.swift) · [订阅解析](Sources/YUsageCore/PublicCreditFeed.swift)
- YUsage 约每 5 分钟检查哪些源到了刷新时间。表中是各源正常的最短轮询间隔，限流或不可用时会延迟重试。[轮询与重试实现](Sources/YUsageCore/PublicResetPolling.swift)
- 读取公开来源会访问 FxTwitter、Bluesky、GeminiReset、GitHub，不带账户信息。在齿轮菜单关闭**读取公开重置消息**即可停止访问。暂停某个 Agent 的额度监控也会停读其来源及精选消息。[精选源地址与格式](docs/feed.md)

<details>
<summary>手动录入有官方来源的发放预告</summary>

把 `credit-announcements.json` 放到 `~/Library/Application Support/YUsage/`。使用 ISO 8601 时间及受支持的官方 HTTPS 链接，`agent` 使用 Agent ID，例如 `codex`、`claude` 或 `antigravity`。程序读取未来生效的条目，并将其显示在对应 Agent 的消息页中。下面是格式示例。

```json
[
  {
    "id": "example-offer-id",
    "agent": "codex",
    "title": "示例活动",
    "sourceURL": "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex",
    "opensAt": "2030-01-01T18:00:00Z",
    "eligibility": "填写原公告明确的适用条件"
  }
]
```

</details>

## 本机数据与排查

额度快照、卡片记录、提醒设置和日历索引默认保存在 `~/Library/Application Support/YUsage/`。YUsage 在本机读取和汇总客户端的 Token 记录，账户额度查询使用各供应商的接口或已登录 CLI。可用 `YUSAGE_DATA_DIR` 指定独立的 YUsage 数据目录。

- **检查个人额度来源**。运行 `.build/YUsage.app/Contents/MacOS/YUsage --probe`，查看当前机器的来源、读数时间、额度周期和可用卡张数。
- **检查公开源**。运行 `swift run YUsage --probe-public-feeds`，逐个查看五个来源的读取结果以及最近识别到的原帖。
- **接入已有的 Claude Code 状态栏**。可将 `.build/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline`（使用绝对路径）置于现有状态栏命令的管道前端。它保存额度读数，并把原始 stdin 交给后续命令。
- **运行测试与打包**。`swift test` 覆盖采集解析、额度重置和提醒规则。打包脚本使用仓库内的图标 PNG，为本机生成带临时签名的应用。仅在重新生成 PNG 时才需要 Node.js 和配置好 Chromium 的 Playwright。`node Artwork/make-icon.cjs --svg` 可只生成 SVG。[图标生成脚本](Artwork/make-icon.cjs)

[产品范围](docs/product.md) · [额度工具对比](docs/research/2026-11-28-macos-quota-tools.md) · [历史交互原型](docs/research/menu-prototypes/)

## 许可证

- YUsage 采用 MIT 许可证，许可证随应用打包。[MIT](LICENSE)
- `libzstd` 1.6.0 及其包含的 xxHash 采用 BSD 条款。[zstd 许可](scripts/licenses/zstd.txt) · [xxHash 许可](scripts/licenses/xxhash.txt)
- Agent 图标来自 Lobe Icons（MIT），名称和商标归各自权利人。[Lobe Icons](https://github.com/lobehub/lobe-icons) · [随仓库附带的许可](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt)
- 历史原型的第三方素材包括 RunCat365（Apache 2.0）和 Lucide（ISC）。[RunCat365 许可](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) · [Lucide 许可](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
