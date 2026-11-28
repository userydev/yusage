# 重置卡发放消息调研

2026-11-28 · 洛杉矶时间

## 现有工具的监控方式

| 工具 | 监控方式 | 能确认的内容 |
| --- | --- | --- |
| UsageBar · Tibo Watch | 客户端每五分钟读取两个 Bluesky 镜像，唤醒或打开面板后补查。解析原文的时间、适用计划和重置措辞，再合并 GitHub Actions 写入的事件 JSON。镜像之间按帖子时间去重。 | 公共发放线索可在执行前出现。镜像有延迟或漏帖，定时 Actions 也可能迟到。本机额度历史是另一条观测路径。 [UsageBar 实现说明](https://github.com/abdelrahmanmagdii/usage-tracker#tibo-watch) · [公开事件样本](https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/data/resets.json) |
| CodexBar | Codex 读取本地 App Server。Claude 在已有登录可用时请求 OAuth 用量和重置卡库存，并保留 Web 或 CLI 的额度回退路径。重置卡、额外用量和现金类积分有各自的显示项。 | 已登录账户报告的可用库存与部分到期记录。Claude 的扩展库存从返回的 grant 和可用起止时间计算。 [Codex 来源](https://github.com/steipete/CodexBar/blob/main/docs/codex.md) · [Claude 来源](https://github.com/steipete/CodexBar/blob/main/docs/claude.md) · [库存解析](https://github.com/steipete/CodexBar/blob/main/Sources/CodexBarCore/Providers/Claude/ClaudeRateLimitResetCredits.swift) |
| changedetection.io | 按 URL 设置检查间隔，提取指定 HTML 或 JSON 区域，对结果运行变更条件，再发送带来源的提醒。 | 适合给固定帮助页和活动条款生成待核查线索。网页模板变化、相对日期和地区变体仍需核查。 [项目说明](https://github.com/dgtlmoon/changedetection.io) · [检查与通知字段](https://github.com/dgtlmoon/changedetection.io/blob/master/docs/api-spec.yaml) |

## 各 Agent 可核实的入口

| Agent | 发放预告 | 账户确认 |
| --- | --- | --- |
| Codex | 官方活动条款有资格、交付窗口或截止时间时，可录入具体时间。Tibo Watch 提供值得跟看的公开线索，样本里有标注 Business 的消息，也有只说即将发放的消息。 | `account/rateLimits/read` 返回 `rateLimitResetCredits.availableCount` 和可选明细，明细包含 ID、授予时间、到期时间和状态。账户收到一张卡和常规额度刷新分别有独立证据。 [发放与到账规则](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) · [App Server 数据契约](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt) |
| Claude Code | Claude Help Center 会发布活动规则和适用计划。授权用量响应里，未来才可用的未暂停 grant 可用 `starts_at` 给该账户提示。 | 已登录且授权范围可用时，`/api/oauth/usage?cedar_ember=1` 的 `cedar_ember` 返回可用库存。额度页面和 CLI 共享订阅额度。本机状态栏与桌面快照可补额度，其中桌面历史文件只存读数。 [重置卡说明](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) · [活动实例](https://support.claude.com/en/articles/17506494-claude-fable-5-2-launch-offers) · [Claude Code 状态栏](https://code.claude.com/docs/en/statusline) |
| Antigravity | 优先监控 Google 官方活动条款和会员通知。当前查到的产品条款列出一次性促销积分，用于核对适用计划。 | 最新 CLI 的只读 `/quota` 报告实际额度组，`/credits` 报告积分余额。本机余额响应没有赠送流水、授予 ID 或计划生效时间。 [Antigravity 计划](https://antigravity.google/docs/plans) · [CLI 只读命令](https://antigravity.google/docs/changelog?tab=cli) · [Google One 积分说明](https://support.google.com/googleone/answer/14534406) |

## 首版落地

- 每个 Agent 可独立启用额度重置提醒和发放到账提醒。账户首次读到的已有库存只建立基线。Codex 用新可用明细确认到账，只有总数时用「可用重置卡增加」。Claude 的账户生效时间以响应为准，余额式的 Google AI 积分只展示实际余额。
- Codex 发放提醒开启后，App 每五分钟读取 UsageBar 的公共事件 JSON，筛选近期或明确未来发生的 banked/saved reset 线索，显示原链接、来源和已知范围。账户读数用于确认个人到账。两条提醒分别去重。
- 已核验的官方活动可写入本机 `credit-announcements.json`，携带首发时间、适用范围和官方原文。客户端发现未来开始的活动时发一次预告。Claude 的账户级计划生效消息也复用同一个通知入口。
- 后续增加来源时，优先接有事件 ID 和有效期的官方结构化入口，再用网页变更监控收集线索。邮件来源需要用户单独授权，可限定发件人和标签。跨来源合并依赖原帖或活动 ID，保留发布时间、发放窗口、适用规则和最近检查时间。
- 24 小时监测需要一直运行的客户端或独立工作进程。若后续使用云端，公开公告采集可在云端运行，账号额度和到账验证留在本机。

本次本机核验覆盖 Codex 的实际周额度与账户重置卡库存、Antigravity 两个模型组与积分余额、Claude Desktop 已保留的额度快照。Claude 的登录态用量和重置卡路径用样本验证，实时账户接口仍待这台 Mac 的 Claude Code 登录授权。
