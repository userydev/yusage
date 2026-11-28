# Mac 上怎样看清 agent 额度

2026-11-28 · 竞品能力、公开反馈与首版界面方向

UsageBar 已经提供菜单栏额度、重置倒计时和新周期通知。YUsage 值得验证的体验是，三个 agent 同时使用时，打开同一个面板即可判断哪一个还能继续工作，订阅后可以放心离开。这个方向仍是设计假设。[UsageBar 产品说明](https://github.com/abdelrahmanmagdii/usage-tracker)

## 三个值得实际看一眼的界面

| 产品 | 目前能做什么 | 对 YUsage 有价值的细节 |
| --- | --- | --- |
| CodexBar | 切换供应商，查看会话、周额度和模型限额，也提供成本、账号、服务状态和多种通知。 | 官方截图里，Claude 的 Session、Weekly 和 Sonnet 各自有名称与读数。保留这种区分，把常用 agent 的摘要放在同一屏，可以少几次切换。[产品](https://github.com/steipete/CodexBar) · [面板原图](https://raw.githubusercontent.com/steipete/CodexBar/main/docs/codexbar.png) |
| UsageBar | 菜单栏可合并多个读数，显示剩余比例和倒计时，支持新窗口通知，也能标记过期读数。 | 最接近我们的范围。截图把剩余数字放大，重置行同时给出相对时间与本地钟点。几个数字挤在菜单栏时，进入面板仍应能立即认出各自的 agent 和周期。[产品](https://github.com/abdelrahmanmagdii/usage-tracker) · [面板原图，演示数据](https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/docs/usagebar-popover.png) |
| QuotaBar | 用品牌图标和数字在菜单栏、刘海两侧或屏幕边缘显示额度。周期重置有视觉反馈，上一周期使用超过 90% 时另发系统通知。 | 小图标能帮助用户认出 agent。它的提醒门槛也说明，屏上显示重置与打断用户是两个不同的选择。我们可以把选择简化为每个 agent 旁的一只铃铛。[官网与界面](https://quota.bar/) · [通知规则](https://github.com/QuotaBar/QuotaBar) |

## 会让用户做错决定的三个瞬间

1. **看到「剩 63%」，发请求却被拒。** CodexBar 的一条问题记录中，5 小时额度还剩 63%，同时起约束作用的周额度已经用完。建议把「周额度已用完 · 周四重置」放到该 agent 的摘要里。若限制只适用于某个模型，摘要也应写出模型名。[额度窗口互相约束的报告](https://github.com/steipete/CodexBar/issues/2840)
2. **已经看到 0%，仍要点开找时间。** 有用户希望菜单栏在耗尽后直接显示离重置还有多久。另有用户反馈，同一工具里交替出现已用、剩余和预测值，需要反复辨认。建议平时统一写「剩余」，用完后把「18 分钟后重置」放到最醒目的位置。[耗尽后的倒计时请求](https://github.com/steipete/CodexBar/issues/2028) · [百分比与信息密度反馈](https://github.com/steipete/CodexBar/issues/1738)
3. **钟到了，提醒说恢复，实际还不知道。** Claude Code 的官方状态栏在会话首次收到 API 响应后才提供符合条件的额度数据，某个窗口到点后还可能直接消失。QuotaBar 的更新记录也记载过登录刷新失败后继续展示旧数值的情况。建议根据证据写「已到预计重置时间」或「5 小时额度已重置」，并在过期读数旁写明上次更新时间。[Claude Code 官方说明](https://code.claude.com/docs/en/statusline) · [QuotaBar 更新记录](https://quota.bar/changelog.html)

## 一张清单如何工作

菜单栏放一个单色图标。打开后按固定顺序排列本机的 agent，每个占一行，左侧用小图标和名称帮助定位，右侧对齐「剩余」数字和铃铛。下一行用小字标出周期和重置时间。充足时用系统文字色，耗尽时用琥珀色配上「已用完」。从浅色切到深色，或只看黑白，用户都应能读懂状态。

| 同一面板里的示例 | 第一眼看到 | 需要时展开 |
| --- | --- | --- |
| Codex | 周额度剩余 64% | 周五 18:00 重置 |
| Claude Code | 5 小时额度已用完 · 18 分钟后重置 | 今天 14:30 重置，周额度仍有余量 |
| Antigravity | Gemini 组剩余 38% | 其他模型组各自的额度 |

以上为示意数据。对启用铃铛的 agent，每次周期重置提醒一次。同一 agent 的多个周期同时重置时合并为一条，通知点名周期。如果只恢复了短周期、该账号仍受周额度限制，通知可写「5 小时额度已重置，周额度周四恢复」。

## 调研边界与替代方案

此次查看了公开产品说明、官方界面示例和具体问题记录。个别反馈描述报告时的版本，适合用作界面验证场景。一次本机只读抽查中，Codex 和 Grok 返回了周窗口，Antigravity 同时返回多个模型组，部分窗口的重置时间为 1970-01-01。这类占位值在界面上应写「重置时间未知」。接入名单需要逐个验证。

个人也可以看各家自带的用量入口，或通过 Codex App Server、Claude 状态栏和 SwiftBar 脚本自行汇总。Codex 的订阅额度查询需要受支持的登录身份，普通 API key 有自己的计费口径。[Codex 官方接口](https://developers.openai.com/codex/app-server/) · [SwiftBar 脚本](https://github.com/athiriot/ai-usage-tracker)

Tokaware 的个人用量页免费，收费方案面向团队的席位与成本管理。独立反方审查认为，现有免费替代已覆盖这两项功能，单独收费的依据不足。技术上，有明确额度和重置时间的数据源足以验证这款本地小工具。[Tokaware 产品](https://tokaware.com/) · [团队方案](https://tokaware.com/pricing)
