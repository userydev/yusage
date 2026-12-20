# YUsage

简体中文 · [English](README.en.md)

YUsage 把 Codex、Claude Code、Antigravity 等 AI 编程工具的剩余额度和重置时间放进 macOS 菜单栏。
扫一眼就能决定继续用哪个 Agent，也能回看本机 Token 用量，订阅公开重置和发卡消息。

[下载 macOS 版](https://github.com/userydev/yusage/releases/latest) · [安装说明](#安装与连接) ·
[菜单栏样式](#菜单栏样式) · [重置消息数据源](#重置消息数据源)

## 菜单栏样式

![彩色方框、彩色圆框、黑色方框、黑色圆框，以及像素、圆形和拼豆计时格](docs/screenshots/menu-styles-zh-Hans.png)

*示例读数，图标已放大。上方每个 Agent 的两格依次显示 5 小时和周额度。*

**怎么看**　外框粗边的长度代表剩余额度比例。实心计时格越多，离重置越久。
5 小时、周、月额度的每个实心格分别代表约 1 小时、1 天、5 天。点击图标可看具体比例和近期消息。

**怎么换**　点击 **菜单栏 YUsage 图标 → 齿轮**，直接点预览应用样式。主窗口 **用量日历 → 齿轮** 也能打开设置。

| 设置 | 效果 |
| --- | --- |
| 菜单栏风格 | **彩色**保留各 Agent 的颜色。**黑色**使用随菜单栏明暗变化的单色。 |
| 额度外框 | 在**方形**和**圆形**之间切换。 |
| 全局像素形状 | **像素**是方块，**圆形**是实心圆点，**拼豆**带圆孔。设置也会应用到热力图和侧栏状态灯。 |
| 额度显示 | 可**同时显示**额度周期，或**每 5 秒轮换**显示一个周期。 |

### 选择显示哪些 Agent

| 菜单栏显示 | 行为 |
| --- | --- |
| 自选常驻 | 在一个 YUsage 菜单栏项中显示最多四个选定的 Agent。 |
| 单格轮询 | 每 12 秒换一个 Agent。 |
| 事件优先 | 优先显示有未读重置消息或近期重置的 Agent。 |
| 跟随应用 | 给每个正在运行且启用监控的桌面 Agent 单独显示额度项。按住 ⌘ 可把它拖到对应应用的菜单栏图标旁。 |

常驻、轮询和事件优先模式下，前台受监控的 Agent 优先显示。Grok Bot 和 Cursor 共用 Grok Build 登录及额度，在「跟随应用」中也共用一个菜单栏项。
Orca、T3 Code、cmux 或 YDouble 在前台时，菜单栏显示自选常驻的额度。离开这些应用后，恢复所选模式。
有未读公开重置或发卡消息时，菜单栏还会显示红喇叭、红票券或红点。

<details>
<summary>查看菜单栏弹窗和设置界面</summary>

<img src="docs/screenshots/menu-zh-Hans.png" width="381" alt="菜单栏弹窗中的新消息与剩余额度">

<img src="docs/screenshots/menu-settings-zh-Hans.png" width="381" alt="YUsage 设置面板显示可点击的外框、计时格、颜色和显示模式预览">

</details>

## 安装与连接

1. 从 [GitHub Releases](https://github.com/userydev/yusage/releases/latest) 下载 DMG，把 YUsage 拖到「应用程序」。
   支持 **macOS 14 或以上**，兼容 Apple 芯片与 Intel Mac。
2. 登录要监控的 Agent 后打开 YUsage。点菜单栏图标看额度，点弹窗底部的窗口按钮进主窗口。
3. 在 **Agent 管理** 查看获取步骤、开启监控或单独刷新。在 **额度一览** 查看额度和重置卡。Claude Code 请在官方客户端登录。 [Claude Code 登录说明](https://code.claude.com/docs/en/authentication)

发布页提供 DMG 的 SHA-256 校验文件。安装包使用临时签名。 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)

## 查看会话消耗

- **菜单栏 → Codex 会话** 优先跟随 Codex 桌面端最近打开的本机会话。无法确认时标为「最近活动」，也可手动选择。面板打开时每 3 秒检查本机日志，显示本轮状态、模型、请求数、缓存命中、推理用量，以及最近一次输入占模型窗口的比例。
- **用量日历 → 查看当日会话** 按选中日期查看。会话列表还可以筛选时间范围、项目，按最近请求、费用或 Token、上下文、时长排序。列表按筛选范围统计，右侧显示完整会话。窄窗口的详情在列表下方。
- **会话详情 → 上下文来源** 从 Codex 日志识别开局指令、记忆、项目规则、Skill 目录和工具回传。可用目录与实际检测到的 Skill 读取分开列出。缓存属于输入，推理属于输出，均只计一次。可见文本按每 4 个 UTF-8 字节约 1 Token 粗估，不能和实测用量相加。

会话分析只在本机进行，无需上传对话或授权辅助功能。

## 主窗口能看什么

- **额度一览** 对比 5 小时、周和月额度，以及重置时间和消耗热力图。账户提供相应字段时，还会显示可用重置卡和积分余额。
- **用量日历与分析** 在 12 个月热力图上按天查看 Token、额度重置和卡片到期。可按 Agent、模型、项目和时间筛选，再进入会话。等价 API 费用按公开标价估算，也可切换到 Token。
- **消息** 汇总公开重置、发卡预告和个人到账。可按 Agent 或未读筛选，并打开原帖。生效时间按系统时区显示，需要时也标出太平洋时间。

![用量日历显示每日 Token 热力图、选中日期的读数，以及用量分析摘要](docs/screenshots/calendar-zh-Hans.png)

<details>
<summary>查看额度一览与消息页</summary>

![额度一览中的剩余额度、重置时钟与消耗热力图](docs/screenshots/quotas-zh-Hans.png)

![消息页中的公开重置预告、全员重置、发卡公告和示例账户到账](docs/screenshots/messages-zh-Hans.png)

</details>

界面示例使用合成的账户额度和用量。

## 支持的客户端

| Agent | 额度或登录状态 | Token 用量记录 |
| --- | --- | --- |
| Codex | 已登录的 Codex App Server。 | 会话和归档日志。 |
| Claude Code | 优先读取 Claude Desktop 本地响应缓存，再看状态栏和同组织的用量历史。 | 项目会话的 `.jsonl`。 |
| Gemini | 5 小时与周额度、重置时间、Google AI 点数、Flow 可用点数和 Colab 计算单元。 | 暂不采集。 |
| Antigravity | 已登录的 `agy` **1.1.11+**，通过 `/quota` 读取。 | 桌面端与 CLI 的会话日志。 |
| Cursor | 共用 Grok Build CLI 登录和额度。 | 本机 `state.vscdb`。 |
| Grok Build | `grok whoami --format json` 识别登录，`grok usage --json` 读取额度。 | 本机 `usage.json`，按轮次统计。 |
| OpenCode | 检测鉴权配置。 | 本机 `opencode.db`。 |
| Kimi Code | 读取 CLI 登录的 5 小时和周额度。 | 本机 `wire.jsonl`。 |
| GitHub Copilot | 通过已登录的 Copilot CLI 读取账户的月度额度。 | 本机 `session-store.db`。 |

**[YUsage Chrome 扩展](docs/chrome.md) 每 10 分钟后台同步 Gemini 用量、Google AI 点数、Flow 可用点数和 Colab 计算单元。** 保持 Chrome 运行并登录 Google 即可，无需打开网页或授权辅助功能。扩展里的「刷新全部」立即联网查询，YUsage 的「读取本地」只读本机快照与已授权的面板。Flow 可用总额可能包含 Google AI 点数，两项不能相加。关闭 Gemini 额度监控可暂停扩展查询。

在「额度一览」点击带箭头的 Agent 名称，展开该账号返回的详情。Claude 显示模型周限额、消耗构成、使用进度和额外消费。Codex 显示套餐和订阅可用状态，Cursor 与 Grok 显示按量付费情况，Antigravity 列出各模型组。Google AI 点数并排核对来源，相同数值显示一次，保留独立时间，不推断为同一账号。展开不触发查询。

**Claude 个人额度全程离线。** YUsage 按当前组织定位 Claude Desktop 已缓存的用量响应，校验后在本机解压。额度和卡片分别保留原响应时间。优先使用 15 分钟内的 Desktop 响应，其次使用 30 分钟内的 Claude Code 状态栏快照或近期桌面端历史。新历史样本缺少重置时间时，只沿用同组织、同周期且用量未回退的有效缓存时间。没有新数据时标出旧读数，缓存格式变化或缺失也不会触发联网。公开消息独立订阅。

在 **额度一览** 悬停刷新按钮可预览命令、接口或文件路径。点击获取方式可查看各步骤并复制命令或路径。悬停 Agent 名称可查看当次数据来源和读数时间。客户端未启动时也能点 **刷新额度** 单独查一次，仍需有效登录并遵守限流。手动查询不改变自动监控设置。Claude 的 **刷新本地** 只重读 Desktop 缓存、Claude Code Status Line（状态栏）快照和 Desktop 用量历史。显示“无新数据”时，读数时间保持不变。

用 `open /Applications/YUsage.app --args --offline --show-quotas` 启动已退出的应用，本次运行将暂停所有 Agent 的联网查询及公开消息，直接打开额度页。下次普通启动恢复原有设置。

**自动刷新** 每轮额度检查结束后等待 10 分钟。Claude 只重读本地文件，Status Line 快照由 Claude Code 在状态栏更新时写入。其他 Agent 优先显示缓存。前台应用和已识别的 CLI 通常每 10 分钟查询一次，后台应用至少间隔 15 分钟，通常在第 20 分钟查询。关闭后暂停定时查询，已知重置点到达后查一次，仍可手动刷新。识别到限流后等待 15 至 120 分钟，期间手动刷新也不会重试。

[额度采集实现](Sources/YUsageCore/LocalProviders.swift) · [Token 读取实现](Sources/YUsageCore/DailyTokenSources.swift)

## 重置消息数据源

### 公开预告、全员重置和发卡公告

以下是客户端实际轮询的 **5 个来源**。可在 **消息** 页查看各源读取状态，在齿轮设置中关闭 **读取公开重置消息**。

| 对应 Agent | 发布或整理方 | YUsage 读取方式 | 通常间隔 |
| --- | --- | --- | --- |
| Codex | [Tibo · X](https://x.com/thsottiaux) | 经第三方 [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) 取原帖。 | 30 分钟 |
| Codex | [Tibo · Bluesky 镜像](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | 读 [Bluesky 公开作者订阅](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50)。 | 60 分钟 |
| Claude Code | [ClaudeDevs · X](https://x.com/ClaudeDevs) | 经 [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) 取公开发卡帖。 | 30 分钟 |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | 读第三方 [RSS](https://geminireset.com/feed.xml)，收录 `@_mohansolo`、`@_anshulr` 和 `@antigravity` 的一次性重置。 | 30 分钟 |
| 全部 Agent | YUsage 精选 | 维护者通过 GitHub [`feed/resets.json`](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json) 发布、校准和撤回。 | 60 分钟 |

公开订阅使用匿名请求，匹配到的原帖、镜像和精选条目会合并。 [公开源配置](Sources/YUsageCore/PublicResetPost.swift) · [精选源格式](docs/feed.md)

### 个人到账、卡片到期和日常周期

| 数据 | 用来确认的账户来源 |
| --- | --- |
| Codex 重置卡 | Codex App Server 的 `account/rateLimits/read` 返回 `rateLimitResetCredits`。同一响应的 `credits` 会另显示为积分余额。 [Codex 重置说明](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code 重置卡 | 仅从 Desktop 缓存中的 `cedar_ember.grants` 读取剩余次数、生效及到期时间。跳过暂停、失效或当前不可用的卡，未返回卡片信息时不推断为零。 |
| Antigravity 的个人额度与积分 | `agy /quota` 返回模型额度，`/credits` 返回独立的 Google AI 积分余额。 |
| 日常额度重置 | 读取对应账户的周期和已用比例。到点先显示待确认，读到新周期及恢复后的额度时才会提醒。 |

首次读取个人卡片库存会建立基线，后续新增卡片或库存增长可触发到账提醒。到期时间取自账户。 [账户数据解析](Sources/YUsageCore/ProviderDecoders.swift) · [到账判断](Sources/YUsageCore/CreditMonitoring.swift)

**开启提醒**　公开消息默认读取。在 **消息 → 开启系统通知** 授权后，可以收到通知。在 **额度一览 → Agent 行 → …** 设置该 Agent 的周期重置和公开消息通知。

## 本机数据与开发

用量日志在本机增量索引。设置、消息、额度快照与索引默认保存在 `~/Library/Application Support/YUsage/`，可用 `YUSAGE_DATA_DIR` 指定目录。

<details>
<summary>源码构建与排查</summary>

需要 Swift 6 和 macOS 开发工具。Xcode 16 需要 macOS 14.5 或以上，macOS 14.0–14.4 可改用独立 Swift 6 工具链。 [Swift 安装说明](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

- `swift run YUsage --probe-claude-local` 离线检查 Claude 的来源、时间、剩余额度、重置时间及卡片摘要。
- `swift run YUsage --probe` 检查所有来源，其他 Agent 可能联网。
- `swift run YUsage --probe-public-feeds` 检查公开订阅的读取状态。
- 已有 Claude Code 状态栏可用绝对路径在管道最前添加 `YUsage --capture-claude-statusline`。原始输入会传给后面的命令。
- 已核实的官方活动可写入数据目录中的 `credit-announcements.json`。
  每个对象包含 `id`、`agent`、`title`、`sourceURL`、`opensAt`、`eligibility`，
  使用受支持的官方 HTTPS 链接和未来的 ISO 8601 时间。
- `swift test` 运行测试。 [发布流程](docs/releasing.md) · [图标生成脚本](Artwork/make-icon.cjs)

</details>

## 许可证

YUsage 使用 MIT 许可证。依赖 `libzstd` 及其中的 xxHash 使用 BSD 许可。
Agent 标志来自 Lobe Icons，历史原型包含 RunCat365 和 Lucide 素材。
[MIT](LICENSE) · [Lobe Icons](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) ·
[zstd](scripts/licenses/zstd.txt) · [xxHash](scripts/licenses/xxhash.txt) ·
[RunCat365](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) ·
[Lucide](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
