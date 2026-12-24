# YUsage

简体中文 · [English](README.en.md)

在 Mac 菜单栏一键比较 Codex、Claude Code、Gemini 等编程工具的**剩余额度和重置时间**。你也可以单独开启重置卡到账提醒。

[**下载 v0.1.8**](https://github.com/userydev/yusage/releases/tag/v0.1.8) · macOS 14 及以上 · Apple 芯片与 Intel · [首次打开提示](#证书与首次打开)

![YUsage 菜单栏示意图。左侧放大 Codex 的额度外框和倒计时格，右侧弹窗显示 5 小时额度剩余 63%、周额度剩余 39%，并提示一张重置卡到账。](docs/screenshots/overview.png)

## 菜单栏样式

图中用 Codex 的示例数据演示读法。云朵旁的左框是 5 小时额度（剩 63%），右框是周额度（剩 39%）。红色票券表示有未读的卡片消息。

- **粗边越长，剩余额度越多。** 点开图标看准确百分比。`0%` 表示已用完，百分比栏的 `—` 表示暂无读数。
- **实心格越多，离重置越久。** 5 小时、周、月额度的每格分别约为 1 小时、1 天、5 天。框内的短横线表示重置时间未知。
- **点齿轮调整样式。** 可选彩色或单色、方框或圆框，计时格有像素、圆形和拼豆三种。最多常驻四个工具，也可选择[单格轮询、事件优先或跟随应用](docs/guide.md#菜单栏样式)。

## 安装与连接

1. 打开 `YUsage-v0.1.8-macOS.dmg`，将 YUsage 拖到「应用程序」。升级时先退出旧版，再替换应用，原有设置和数据会保留。
2. 登录要查看的客户端，打开 YUsage。右键点菜单栏图标，进入 **Agent 管理**，选择客户端并开启监控。
3. 在 **额度一览** 对比各周期的余量、重置时间和积分。点带箭头的名称展开详情，悬停可查看数据来源和读取时间。

本分支在每个 Agent 首页展示[额度获取方式与内置权益资料](docs/product.md#在-agent-管理查看用量与权益)。主窗口侧栏底部的[检查更新](docs/product.md#更新-yusage)可查询并下载新版 YUsage。

### 证书与首次打开

v0.1.8 使用临时签名（ad hoc），没有 Developer ID 分发签名，也未经过 Apple 公证。macOS 可能拦截首次启动。请先[校验安装包](docs/guide.md#校验安装包)。若仅提示无法验证开发者，确认来源可信后再按 [Apple 的说明](https://support.apple.com/zh-cn/102445)操作。校验失败或系统提示已损坏、会损害电脑时，请停止安装。

## 支持的客户端

| 客户端 | 读取来源 | 可查看的内容 |
| --- | --- | --- |
| Codex | 已登录的 Codex App Server | 5 小时和周额度、套餐、积分、重置卡 |
| Claude Code | Claude Desktop 缓存或 Claude Code 状态栏 | 5 小时、周和模型额度。仅 Desktop 提供卡片 |
| Gemini | [Chrome 扩展 v1.1.2](docs/chrome.md)、已授权的面板或手动导入 | 5 小时和周额度、Google AI 和 Flow 点数、Colab 计算单元。无周期提醒 |
| Antigravity | `agy` 1.1.11 及以上 | 模型组额度、重置时间、独立的 Google AI 点数 |
| Grok Build / Cursor | Grok Build CLI | 共享额度和提醒设置，按量费用单列 |
| Kimi Code | Kimi CLI | 滚动 5 小时限额。会员月度积分请到官网查看 |
| GitHub Copilot | Copilot CLI | 月度额度 |
| OpenCode | 本机鉴权配置 | 仅检测配置，无额度读数 |

## 消息与提醒

在 **消息** 页点击 **开启系统通知**，再到 **额度一览** 点击对应行的 **…**。周期重置、公开消息和个人重置卡到账提醒可以分别开关。只关心自己的卡片时，保留「个人重置卡到账提醒」即可。

## 重置消息数据源

**发卡公告与个人到账分开判断。** 首次读取时，YUsage 记下账户已有的卡片。之后发现新卡或可用次数增加才会提示到账。日常额度倒计时结束后先显示「待确认」，读到新周期且额度恢复后再提醒。

- **Codex** 从 App Server 的 `account/rateLimits/read` 读取 `rateLimitResetCredits`。`credits` 单独显示为积分余额。
- **Claude Code** 从 Claude Desktop 本地缓存的 `cedar_ember.grants` 读取剩余次数、生效和到期时间。仅登录 CLI 无法获取卡片库存。

**请升级到 v0.1.8 或更高版本以继续接收 YUsage 精选公告。** 精选源已迁到主分支，其他四个公开源和个人卡片监控不受影响。

公开重置和发卡公告来自以下五个来源。可在 **消息** 查看各源状态，在设置中关闭 **读取公开重置消息**。关闭后仍可监控个人卡片。

| 适用工具 | 公开来源 | 读取方式 | 通常间隔 |
| --- | --- | --- | --- |
| Codex | [Tibo · X](https://x.com/thsottiaux) | [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) | 30 分钟 |
| Codex | [Tibo · Bluesky 镜像](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky 公开订阅](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) | 60 分钟 |
| Claude Code | [ClaudeDevs · X](https://x.com/ClaudeDevs) | [FxTwitter 时间线](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) | 30 分钟 |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | [RSS](https://geminireset.com/feed.xml) | 30 分钟 |
| 全部工具 | YUsage 维护者精选 | [GitHub 订阅文件](https://raw.githubusercontent.com/userydev/yusage/main/resets.json) | 60 分钟 |

## 隐私与文档

设置、额度和消息保存在本机。YUsage 不扫描对话日志，也不分析 Token。公开订阅使用匿名请求。可选的 Chrome 扩展独立运行，[退出桌面端后仍可能联网](docs/chrome.md)。

[使用指南与常见问题](docs/guide.md) · [额度来源与刷新规则](docs/product.md) · [订阅协议](docs/feed.md) · [源码构建](docs/guide.md#源码构建与排查) · [发布流程](docs/releasing.md) · [MIT 许可证](LICENSE)
