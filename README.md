# <img src="Artwork/YUsage.iconset/icon_128x128.png" width="48" alt=""> YUsage

简体中文 · [English](README.en.md)

**在 Mac 菜单栏看各个 AI 编程工具还剩多少额度、什么时候重置。** 点开图标就能比较 Codex、Claude Code、Gemini 等工具的余量。只想知道重置卡有没有到账，也可以单独开启提醒。

[下载 v0.1.7](https://github.com/userydev/yusage/releases/tag/v0.1.7) · [支持的客户端](#支持的客户端) · [安装与连接](#安装与连接) · [菜单栏样式](#菜单栏样式) · [重置消息数据源](#重置消息数据源)

**macOS 14+ · Apple 芯片和 Intel**　v0.1.7 仅有临时签名，未经 Apple 公证。首次打开可能被 macOS 拦截，请先看[证书与首次打开](#证书与首次打开)。

<img src="docs/screenshots/menu-zh-Hans.png" width="381" alt="YUsage 弹窗中的重置预告、剩余额度、到点待确认、时间未知和上次读数">

*截图均使用示例数据。0% 表示额度已用完，「—」表示这个周期没有可显示的读数。*

## 支持的客户端

| 客户端 | 需要什么 | 可查看的内容和提醒 |
| --- | --- | --- |
| Codex | 已登录的 Codex App Server | 5 小时和周额度、套餐、积分、重置卡。可提醒周期重置、公开消息和个人到账。 |
| Claude Code | Claude Desktop 缓存，或已配置的 Claude Code 状态栏 | 5 小时、周和模型额度。可提醒周期重置、公开消息和个人到账。卡片只来自 Desktop 缓存。 |
| Gemini | [Chrome 扩展](docs/chrome.md)、已授权的面板或手动导入 | 5 小时和周额度、重置时间、Google AI 和 Flow 点数、Colab 计算单元。仅展示读数，无周期推送。 |
| Antigravity | 已登录的 `agy` 1.1.11 或更高版本 | 模型组额度、重置时间和独立的 Google AI 点数。支持周期重置和公开消息。 |
| Grok Build / Cursor | 已登录的 Grok Build CLI | 两者共享登录、额度和提醒偏好。按返回周期显示，按量付费另列。 |
| Kimi Code | 已登录的 Kimi CLI | 5 小时和周额度、周期提醒。 |
| GitHub Copilot | 已登录的 Copilot CLI | 月度额度和周期提醒。 |
| OpenCode | 本机鉴权配置 | 仅检测配置，无额度读数。 |

## 安装与连接

1. 下载 `YUsage-v0.1.7-macOS.dmg`。升级时先退出旧版，将 YUsage 拖入「应用程序」并替换原应用。无需删除旧数据。
2. 在要监控的官方客户端登录，再打开 YUsage。它常驻屏幕顶部的菜单栏。点图标看余量，点弹窗底部的窗口按钮进入 **额度一览**。
3. 在侧栏 **Agent 管理** 选择客户端，查看获取步骤并开启监控。点 **刷新额度** 可以单独检查。Gemini 的 **读取本地** 会重读快照，联网刷新请用扩展的 **刷新全部**。

### 证书与首次打开

v0.1.7 使用临时签名（ad hoc），没有使用 [Developer ID Application 分发证书](https://developer.apple.com/help/account/certificates/certificates-overview/)签名，也没有经过 Apple 公证。Apple Development 证书用于开发调试，不能替代分发证书。首次打开时，macOS 可能提示无法验证开发者，或 Apple 无法检查此 App 是否包含恶意软件。

请从[项目发布页](https://github.com/userydev/yusage/releases/tag/v0.1.7)下载 DMG 和 `YUsage-v0.1.7-SHA256SUMS.txt`，放在同一目录，在该目录运行以下命令。检查扩展时，将 DMG 文件名换成 `YUsage-Chrome-v1.1.2.zip`。

```sh
grep 'YUsage-v0.1.7-macOS.dmg$' YUsage-v0.1.7-SHA256SUMS.txt | shasum -a 256 -c -
```

输出 `OK` 只说明文件与校验清单一致，无法验证发布者身份。**校验失败、来源不明，或系统提示文件已损坏、会损害电脑时，请停止安装。**

如果只遇到上面的开发者或公证提示，且你确认来源可信、文件未经改动，可在尝试打开后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445)前往「系统设置 → 隐私与安全性」，仅对 YUsage 选择「仍要打开」。无需关闭系统安全保护。

### 从旧版本升级

覆盖安装保留设置、额度历史、消息和原有用量索引。从 v0.1.6 升级会保留公开消息和个人到账提醒各自的开关。从 v0.1.5 或更早版本升级时，已静音公开消息的 Agent 默认也会静音个人到账提醒，可在行菜单分别调整。

Chrome 扩展仍为 1.1.2，已安装此版本无需操作。使用 1.1.1 时，请按[扩展升级说明](docs/chrome.md)更新并重新加载。

## 额度一览

**额度一览** 是主窗口默认页。可以对比 5 小时、周或月额度，查看下次重置时间、可用重置卡和积分余额。
右侧热力图根据相邻两次额度读数计算消耗，颜色越深表示消耗越多，空心格表示该时段没有读数。

![额度一览中的剩余额度、重置卡、刷新按钮和时段消耗热力图](docs/screenshots/quotas-zh-Hans.png)

点带箭头的 Agent 名称展开详情，悬停可查看读数来源和时间。热力图只使用额度前后两次的变化。应用不读取对话日志，也不做 Token 分析。

## 菜单栏样式

![彩色方框、彩色圆框、黑色方框、黑色圆框，以及像素、圆形和拼豆计时格](docs/screenshots/menu-styles-zh-Hans.png)

*示例读数，图标已放大。上方每个 Agent 的两格依次显示 5 小时和周额度。*

**粗边越长，剩余额度越多。实心格越多，离重置越久。** 5 小时、周、月额度的每格分别约为 1 小时、1 天、5 天。框内短横线表示重置时间未知。空心计时格可能表示到点后还在等待新读数，点开可看「待确认」或「上次」时间。

点击 **菜单栏图标 → 齿轮** 即可更换样式。默认常驻 Codex 和 Claude Code，最多选四个。前台受监控的应用可以优先显示。

<details>
<summary>样式、轮换方式和常驻 Agent 设置</summary>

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

常驻、轮询和事件优先模式下，前台受监控的 Agent 优先显示。Grok Build 和 Cursor 共用 Grok Build 登录及额度，在「跟随应用」中也共用一个菜单栏项。
Orca、T3 Code、cmux 或 YDouble 在前台时，菜单栏显示自选常驻的额度。离开这些应用后，恢复所选模式。
有未读公开重置或发卡消息时，菜单栏还会显示红喇叭、红票券或红点。

<img src="docs/screenshots/menu-settings-zh-Hans.png" width="381" alt="YUsage 设置面板显示可点击的外框、计时格、颜色和显示模式预览">

</details>

## 消息与提醒

打开 **消息 → 开启系统通知** 授权。在 **额度一览 → Agent 行 → …** 单独选择需要的提醒。

| 开关 | 何时通知 |
| --- | --- |
| 周期重置提醒 | 对应账号已进入新周期，读取到额度恢复。 |
| 公开重置消息通知 | 订阅源发布匹配的预告、全员重置或公开发卡消息。静音后仍可在消息页阅读。 |
| 个人重置卡到账提醒 | Codex 或 Claude Code 账户显示新卡、库存增长或有卡待生效。独立于公开通知。 |

**消息** 汇总公开重置、发卡公告和个人到账记录。可按 Agent 或未读状态筛选，查看本地时区的生效时间，也能打开原帖。

<details>
<summary>查看消息页</summary>

![消息页中的公开重置预告、全员重置、发卡公告和示例账户到账](docs/screenshots/messages-zh-Hans.png)

</details>

## 常见问题

**登录了，为什么还是「—」或旧读数？**　到 Agent 管理核对登录来源、监控状态和上次读取时间。Claude 只读本机数据，先在 Claude Desktop 打开用量页，或配置 Claude Code 状态栏后再刷新。登录 CLI 不会自动生成 Desktop 的卡片缓存。[Claude 登录说明](https://code.claude.com/docs/en/authentication)

**发卡公告出来了，为什么没到账？**　公告表示活动开始，资格和实际库存取决于账户。第一次看到库存只建立基线。余额、积分和重置卡是不同的数据。

**到了时间为什么还没恢复？**　倒计时结束后先显示「待确认」。下一次读到新周期和恢复的额度才会确认。限流时手动刷新也要等待。

**怎么测试通知？**　打开主窗口右上角的齿轮，点 **发送测试通知**。如果没有收到，检查系统设置的「通知」和专注模式。测试通知成功后，还要确认对应 Agent 的监控与提醒开关。

**怎样暂停所有联网查询？**　先停用 Chrome 扩展或关闭 Gemini 监控，再退出 YUsage。需要离线查看时按下文的命令启动桌面端。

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

## 隐私与本机数据

设置、额度、消息默认保存在 `~/Library/Application Support/YUsage/`。查询使用现有客户端登录或本机快照。公开消息默认匿名读取，可在齿轮设置中关闭 **读取公开重置消息**。关闭订阅不影响个人卡片库存。升级会保留旧版本创建的用量索引，公开版不再读写该索引。

**桌面端离线模式仅对本次启动生效。** 退出应用后运行下面的命令。下次正常启动恢复原设置。Chrome 扩展独立运行，桌面端退出或离线时仍可每 10 分钟查询一次，详见[扩展的联网范围和暂停方式](docs/chrome.md)。

```sh
open /Applications/YUsage.app --args --offline --show-quotas
```

[额度读取与刷新规则](docs/product.md) · [订阅协议](docs/feed.md) · [发布与验收](docs/releasing.md)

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
