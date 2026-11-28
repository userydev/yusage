# YUsage

YUsage 是一个原生 macOS 菜单栏工具，查看本机 Codex、Claude Code 和 Antigravity 的额度与重置时间。

菜单栏用一对 22 点方框显示额度与重置倒计时。前台是 Codex、Claude 或 Antigravity 桌面应用时，菜单栏显示该 Agent。切到其他应用后恢复所选的显示方式，单格轮询每 12 秒切换。未读重置卡预告或到账消息会在对应方框左侧显示粉色票券，打开该 Agent 的卡片记录即可清除提示。

主面板用横向热力图，可切换方块、实心圆、拼豆环。每个 Agent 的重置与发放到账使用独立铃铛。

## 启动

```sh
sh scripts/build-app.sh
open .build/YUsage.app
```

需要 macOS 14 或以上及 Swift 6 工具链。构建在本机生成带临时签名的 `.app`，菜单栏图标可打开面板。齿轮菜单内有通知测试和退出。

## 本机数据

| Agent | 来源 |
| --- | --- |
| Codex | 已登录的 Codex App Server。按实际周期长度识别窗口，同时读取账号报告的重置卡库存。 |
| Claude Code | 优先用现有 Claude Code 登录读取 OAuth 用量；也可读取 Claude Code 状态栏提供的 `rate_limits`。缺少实时登录时显示 Claude Desktop 保留的最近快照与更新时间。 |
| Antigravity | 从 Antigravity CLI 的只读 `/quota` 和 `/credits` 读取模型额度和 AI 积分。需要至少 1.1.11 版 CLI。 |

系统通知由面板按钮授予权限。额度到点时先显示待确认，源数据进入新周期后再提示。热力图每五分钟或三小时一格，记录相邻本机观察中的实际额度消耗。首次使用会逐步积累历史，空白格可悬停查看观测状态。

如果 Claude Code 现有状态栏已接入，`.build/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline` 可放在现有状态栏命令的管道前端。它只保存额度字段，并将原始 stdin 传给后续命令。App 启动时读取 `~/Library/Application Support/YUsage` 中的本机状态。

开启 Codex 发放提醒会轮询 UsageBar 的公共线索源。个人到账来自账户库存。可核验的公开活动可按下列结构写到同一目录下的 `credit-announcements.json`，时间使用 ISO-8601，`agent` 填 `codex`、`claude` 或 `antigravity`。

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
