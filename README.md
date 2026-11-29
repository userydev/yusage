# YUsage

YUsage 是一个原生 macOS 工具，在菜单栏查看 Agent 额度、重置时间与发卡消息。

界面支持简体中文和英文，默认跟随 macOS 语言。菜单栏弹窗的齿轮菜单内可切换「产品语言」，立即应用到界面和之后发送的通知。中文用量按万、亿显示，英文按 K、M、B 显示，两种语言都可悬停查看完整数字。

菜单栏可在齿轮菜单的「菜单栏风格」中选黑色或彩色，初始沿用彩色。「额度外框」可选方形或圆形，默认方形，并可搭配任意计时格形状。每个 Agent 的图标放在 22 点额度外框左侧，粗边长度表示剩余比例，框内计时格表示距重置的时间。未读重置卡预告或到账时，Agent 图标原位换成闪烁的红票券，打开该 Agent 的卡片记录即恢复。开启系统「减少动态效果」时红票券常亮。前台是已启用监控的 Agent 时优先显示该 Agent，切到其他应用后恢复所选方式，单格轮询每 12 秒切换。

主窗口默认打开「用量日历」。同一张热力图直接显示连续 12 个月，每列一周，每格一天。点「今天」选中当天。用量颜色深浅按区间内每天的 token 总量分级，月合计与右侧明细使用万和亿，悬停可看完整计数。日期上的彩色圈标表示额度重置，票券标记表示重置卡到期。点选一天，右侧可查看各 Agent 的用量、重置周期以及账户报告的到期时间和张数。窄窗口在热力图下方显示明细。

日历按本机时区汇总客户端记录的 token，包含来源计入的缓存用量。首次打开会在后台扫描，之后增量更新本机索引。可读取 Codex、Claude Code、Antigravity、Grok Build 的会话，以及 Cursor、OpenCode、Kimi Code 和 GitHub Copilot 客户端提供的计数。缺少计数的 Agent 显示在「未取得记录」中。

侧栏的「额度一览」每个 Agent 一行。5 小时额度和周 / 月额度各占一列，最右侧的「使用信息」按周期显示已用比例和时段消耗。热力图按列从左往右，每列从上往下，淡色空心表示未观测。日历工具栏和齿轮菜单均可设置全局像素形状，像素、实心圆和带孔拼豆应用到菜单栏计时格、两种热力图和侧栏状态灯。未读发卡消息可直接点开，已确认的额度重置显示在对应 Agent 名下。「…」菜单可分别设置额度重置和发放到账提醒，或查看卡片记录。[Agent 图标来源](https://github.com/lobehub/lobe-icons)

用示例额度拍摄的 Mac 实机截图。[早期额度一览](docs/research/native-ui/overview.png) · [540 点窄窗口](docs/research/native-ui/narrow.png) · [黑色菜单栏](docs/research/native-ui/black.png) · [彩色菜单栏](docs/research/native-ui/color.png) · [未读票券动图](docs/research/native-ui/color-unread.gif)

## 启动

```sh
sh scripts/build-app.sh
open .build/YUsage.app
```

- **运行要求**：macOS 14.0 或以上。
- **构建要求**：Swift 6 工具链及 macOS 命令行工具（`iconutil`、`codesign`）。若通过 Xcode 16 安装工具链与 SDK，构建机需 macOS 14.5 或以上；macOS 14.0–14.4 需改用独立 Swift 6 工具链（如 [Swift.org 工具链](https://www.swift.org/install/macos/)）配合现有 SDK。
- **图标生成**：常规打包直接使用仓库自带的 `Artwork/YUsage.iconset` PNG，不需要 Node.js 或浏览器。仅在重新生成 `Artwork/YUsage.iconset` 内的 PNG 时，才需要 Node.js、Playwright（`playwright` 或 `playwright-core`）与配套 Chromium（在干净检出中先运行 `npm install --no-save playwright && npx playwright install chromium`，或用环境变量 `PLAYWRIGHT_MODULE` 指向已安装的模块路径并确保配套 Chromium 就绪，再执行 `node Artwork/make-icon.cjs`）；`node Artwork/make-icon.cjs --svg` 仅需 Node.js。

构建在本机生成带临时签名的 `.app`。点菜单栏图标查看各 Agent 的剩余额度。弹窗底部的窗口图标打开主窗口，齿轮图标打开快捷设置，可调整菜单栏风格、全局像素形状、额度外框、显示模式和常驻 Agent。点面板外收起，右键菜单栏图标可打开主窗口或退出。主窗口的额度一览齿轮菜单也可测试通知。

## 本机数据

| Agent | 来源 |
| --- | --- |
| Codex | 已登录的 Codex App Server。按实际周期长度识别窗口，同时读取账号报告的重置卡库存。 |
| Claude Code | 检查本机 Claude Code 登录并读取实时订阅额度。支持 CLI 的 `/usage` 和状态栏提供的 `rate_limits`。缺少实时额度时显示 Claude Desktop 的最近快照与更新时间。 |
| Antigravity | 从 Antigravity CLI 的只读 `/quota` 和 `/credits` 读取模型额度和 AI 积分。需要至少 1.1.11 版 CLI。 |
| Cursor | 用本机 Cursor 桌面登录查询该账号的订阅额度与实际周期。CLI 登录状态单独检测。 [鉴权说明](https://prod.cursor.com/docs/cli/reference/authentication) |
| Grok Build | 通过已登录的 Grok CLI 查询订阅额度与实际周期。 [Grok CLI 文档](https://docs.x.ai/build/overview) |
| OpenCode、Kimi Code、DeepSeek TUI | 检测本机鉴权配置，提供各自的登录或配置命令。 |
| GitHub Copilot | 检测桌面应用，登录状态可在客户端查看。 [GitHub Copilot 桌面应用](https://github.com/github/app) |

登录在对应客户端完成。主窗口可重新检测本机连接、打开桌面应用或复制 CLI 登录命令。额度读取、重新授权与停用监控可分别操作。

Claude Code 显示「待登录」时，在「Agent 与登录」点「授权登录 Claude Code…」。终端会启动官方登录，成功后 YUsage 自动查询本机额度。 [Claude Code 登录说明](https://code.claude.com/docs/en/authentication)

首次开启提醒时可授予系统通知权限。额度到点时先显示待确认，源数据进入新周期后再提示。5 小时、周、月热力图分别按五分钟、三小时、十二小时分格，记录相邻本机观察的实际额度消耗。首次使用会逐步积累历史，已有热力图可悬停每一格查看时间和消耗。

如果 Claude Code 现有状态栏已接入，`.build/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline` 可放在现有状态栏命令的管道前端。它只保存额度字段，并将原始 stdin 传给后续命令。App 启动时读取 `~/Library/Application Support/YUsage` 中的本机状态。

开启对应 Agent 的发放铃铛后，Codex 跟踪 Tibo 的 X 发卡消息，并用 Bluesky 镜像和 UsageBar 补充。Claude Code 跟踪 @ClaudeDevs 的公开发卡消息。Antigravity 跟踪 Varun Mohan 的 X 消息和 GeminiReset 收录的一次性额度重置。三条 X 时间线都经 FxTwitter 的免费公开接口读取。展开记录可查看来源、原帖发布时间、适用范围和个人到账记录。Antigravity 的 Google AI 积分单列为余额。`swift run YUsage --probe-public-feeds` 可单独检查六个公开来源。 [时间与覆盖范围](docs/research/2026-11-28-credit-announcements.md)

个人到账以账户库存为准。可核验的官方活动可按下列结构写到同一目录下的 `credit-announcements.json`，时间使用 ISO-8601，`agent` 填 `codex`、`claude` 或 `antigravity`。

```json
[
  {
    "id": "verified-offer-id",
    "agent": "codex",
    "title": "活动标题",
    "sourceURL": "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex",
    "opensAt": "2026-12-15T18:00:00Z",
    "eligibility": "录入原公告明确的适用条件"
  }
]
```

上面的内容是格式示例。账户额度、卡片库存、消息和设置保存在本机。运行 `swift test` 验证采集解析与提醒规则，运行 `.build/YUsage.app/Contents/MacOS/YUsage --probe` 核对实际数据源。

当前设计可离线试用。[双窗清单交互原型](docs/research/menu-prototypes/index.html) · [方案与交互说明](docs/research/menu-prototypes/README.md)

项目资料见 [产品范围](docs/product.md)、[Mac 额度工具对比](docs/research/2026-11-28-macos-quota-tools.md) 与 [重置卡发放消息调研](docs/research/2026-11-28-credit-announcements.md)。

## 许可证

- **YUsage**：[MIT](LICENSE)（打包脚本会一并复制到 `.app/Contents/Resources/LICENSE.txt`）。
- **zstd 与 xxHash**：`libzstd` 1.6.0 采用 BSD 许可，详见 [scripts/licenses/zstd.txt](scripts/licenses/zstd.txt)；其 `lib/common/xxhash.*` 所含 xxHash 的上游署名（Yann Collet - Meta Platforms, Inc）与 BSD 条款见 [scripts/licenses/xxhash.txt](scripts/licenses/xxhash.txt)。
- **Agent 图标**：内置的 Agent 图标来自 [Lobe Icons](https://github.com/lobehub/lobe-icons)（MIT），各 Agent 的名称和标志归其各自所有者。
- **原型素材（`docs/research/menu-prototypes/`）**：`docs/research/menu-prototypes/assets/` 附带原型使用的第三方素材许可，包括 RunCat365（Apache 2.0，[RunCat365-LICENSE.txt](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt)）和 Lucide（ISC，[Lucide-LICENSE.txt](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)）。
- **应用图标**：由 `node Artwork/make-icon.cjs` 生成（常规打包直接使用仓库内已有 PNG）。
