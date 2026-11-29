# YUsage

YUsage 是一个原生 macOS 工具，在菜单栏查看 Agent 额度、重置时间与发卡消息。

菜单栏用 22 点方框显示额度。有色边框长度表示剩余比例，框内实心像素表示距离重置的小时或天数。前台是已启用额度监控的 Agent 桌面应用时，菜单栏显示该 Agent。切到其他应用后恢复所选的显示方式，单格轮询每 12 秒切换。未读重置卡预告或到账消息会在对应方框左侧显示粉色票券，打开卡片记录即可清除提示。

主窗口有「额度一览」和「Agent 与登录」侧栏。额度一览用有色数字显示当前余量，横向热力图用色深记录各时段消耗，可切换方块、实心圆、拼豆环。重置时间单独占一行，已确认重置和未读发卡消息显示为大字卡片。每个 Agent 的重置与发放到账使用独立铃铛。

## 启动

```sh
sh scripts/build-app.sh
open .build/YUsage.app
```

需要 macOS 14 或以上及 Swift 6 工具链。构建在本机生成带临时签名的 `.app`。点菜单栏图标打开快捷面板，再点右上角的窗口按钮打开主窗口。齿轮菜单内有登录管理、通知测试和退出。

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

系统通知由面板按钮授予权限。额度到点时先显示待确认，源数据进入新周期后再提示。5 小时、周、月热力图分别按五分钟、三小时、十二小时分格，记录相邻本机观察的实际额度消耗。首次使用会逐步积累历史，空白格可悬停查看观测状态。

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
