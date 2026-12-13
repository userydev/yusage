# YUsage 公开重置订阅协议

YUsage 定义兼容的订阅格式，YNews 负责采集、核对和发布公开的额度重置及重置卡公告。个人账户的卡片到账和常规额度周期由 YUsage 读取。模型发布、功能更新和技术文章走新闻站的 `/api/v1/news`。

## 订阅入口

YNews 提供 [`GET https://news.ytriple.dev/api/v1/resets`](https://news.ytriple.dev/api/v1/resets)。YUsage 使用无查询参数的完整订阅。YNews 可用 `?agent=codex` 等参数筛选已支持的产品，未知产品返回 `400`。

已安装的 YUsage 通过 [GitHub 精选订阅](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json)读取同一份 schema 1 格式。接入验证完成后，YUsage 侧可以将这个入口切换到 YNews。客户端在公开消息启用且运行时，正常每 15 分钟读取精选订阅。网络或格式错误会触发退避，并保留上一次有效结果。

## HTTP 约定

- 使用可直接读取的公开 HTTPS 地址，返回 UTF-8 JSON 和 `Content-Type: application/json; charset=utf-8`。客户端拒绝重定向。JSON 正文解压后最多 **256 KiB（262,144 字节）**。
- `200` 返回完整快照。带 `ETag` 的快照支持 `If-None-Match`。内容一致时返回 `304` 和空正文。内容发生改动时生成新的 ETag。
- 源读取失败时继续提供最近一次有效快照。无法提供有效快照时返回 `503`。限流时可返回 `429` 并带 `Retry-After`。
- 确认当前订阅范围内无记录时，`200` 返回 `items: []`。仍提供合法的版本和时间字段。

## JSON 字段

顶层必填 `schemaVersion`（整数 `1`）、`updatedAt`（ISO 8601 时间字符串）和 `items`（数组）。快照按 `publishedAt` 从新到旧。当前 YNews 用最新收录条目的发布时间填 `updatedAt`，空快照也使用稳定的有效时间。内容稳定时保持相同的 `updatedAt`。

| 字段 | 填写规则 |
| --- | --- |
| `id` | 必填字符串，非空且最多 160 字符。首次收录后保持稳定，在同一快照内唯一。 |
| `agent` | 必填。YUsage 识别 `codex`、`claude`、`antigravity`、`cursor`、`grok`、`opencode`、`kimi`、`copilot`、`deepseek`。 |
| `category` | 必填。公开额度重置填 `quotaReset`，公开重置卡发放填 `cardAnnouncement`。 |
| `stage` | 必填。`announced` 表示预告，`rollout` 表示官方已宣布执行、确认落地或已开放重置卡。 |
| `publishedAt` | 必填。原帖发布时间，使用带时区偏移的 ISO 8601 时间，推荐 UTC 的 `Z` 格式。 |
| `sourceURL` | 必填。可核实的 HTTPS 原文地址，适用下方的来源白名单。 |
| `effectiveAt`、`approximate`、`timeZone` | 可选。仅在原帖给出明确或约略的生效时刻时填 `effectiveAt`。约略时间填 `approximate: true`，原帖时区使用 IANA 名称。 |
| `scope`、`note`、`retracted` | 可选。分别表示适用范围、补充说明、撤回原因。使用 `zh-Hans` 和 `en` 的字符串映射。每种语言 1–80 字符，至少提供一种。 |
| `author`、`quote` | 可选。作者名省略 `@`，客户端显示最多 40 字符。引文最多 200 字符。 |
| `aliases` | 可选。只接受同一原帖在客户端白名单中的镜像 URL。Codex 支持登记的 Tibo Bluesky 镜像，Antigravity 支持符合格式的 GeminiReset 事件链接。 |

### 确认、截止时间和撤回

- 预告和后来发出的完成确认是两条消息，分别用各自的 `id`、`sourceURL` 和 `publishedAt`。确认帖使用 `rollout`，引文可记录原帖明确的完成措辞。同一条原帖修订时沿用原 `id`。
- 原帖的「最晚于某时」写入 `note`。只有明确或约略的生效时刻才填 `effectiveAt`。预告时间到点后，继续用原帖证据判断是否有完成确认。
- 适用范围按原帖填写。范围未知时可省略 `scope`，或写「适用范围未公布」。
- 发布撤回时保留原 `id`、`sourceURL`、`publishedAt` 和已有的有效镜像别名，填写 `retracted`。旧记录从列表滚出时，撤回仍通过明确的记录传达。

### 来源与去重

X 原帖形式为 `https://x.com/<账号>/status/<数字 ID>`。Codex 接受 `@thsottiaux`，Claude 接受 `@ClaudeDevs`，Antigravity 接受 `@_mohansolo`、`@_anshulr` 和 `@antigravity`。X 雪花 ID 对应的时间和 `publishedAt` 必须相差小于 2 秒。其他官方 HTTPS 链接以 YUsage 的确切域名白名单为准。 [客户端来源白名单](https://github.com/userydev/yusage/blob/dev/Sources/YUsageCore/CreditMonitoring.swift)

同一原帖只输出一条。主链接采用原文地址，保留已发布的稳定 ID 和符合白名单的镜像别名。预告与完成确认各有独立原帖地址，分别收录。切换数据源时沿用既有原文地址和别名，客户端据此识别已经收到的帖子。

## 可直接校验的示例

下面是同一轮 Codex 重置的两条真实 X 原帖。确认帖位于数组首位，预告中的最晚时间以中英文 `note` 返回。

~~~json
{
  "schemaVersion": 1,
  "updatedAt": "2026-12-12T04:09:55.000Z",
  "items": [
    {
      "id": "codex-tibo-mirror-3n4h24j4rym2a",
      "agent": "codex",
      "category": "quotaReset",
      "stage": "rollout",
      "publishedAt": "2026-12-12T04:09:55.000Z",
      "sourceURL": "https://x.com/thsottiaux/status/2131602423676641488",
      "quote": "Reset landed.",
      "scope": {
        "zh-Hans": "适用范围未公布",
        "en": "Eligibility not announced"
      },
      "aliases": [
        "https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/3n4h24j4rym2a"
      ]
    },
    {
      "id": "codex-reset-2026-12-11",
      "agent": "codex",
      "category": "quotaReset",
      "stage": "announced",
      "publishedAt": "2026-12-11T21:00:18Z",
      "sourceURL": "https://x.com/thsottiaux/status/2131494304573215049",
      "quote": "Reset lands by 8pm PST.",
      "note": {
        "zh-Hans": "预计太平洋时间 12 月 11 日 20:00 前重置",
        "en": "Reset expected by 8:00 PM Pacific on December 11"
      }
    }
  ]
}
~~~

## 接入验收

用本机安装版 YUsage 校验实际响应。发布前应逐条通过，报告显示「跳过 0」。客户端会整份拒收不支持的版本、无效顶层结构和超大正文，单条错误会跳过该条。校验命令遇到一条错误就以非零状态退出。 [客户端解码器](https://github.com/userydev/yusage/blob/dev/Sources/YUsageCore/CuratedResetFeed.swift)

~~~sh
curl --fail --silent --show-error https://news.ytriple.dev/api/v1/resets -o /tmp/yusage-resets.json
/Applications/YUsage.app/Contents/MacOS/YUsage --validate-feed /tmp/yusage-resets.json
~~~

再核对预告和完成确认各显示一条，同一帖重复采集仍只出现一次，重复读取能返回 `304`，撤回保留原身份。YNews 验收这份订阅后，YUsage 再切换精选入口。

## GitHub 精选分支维护

在 YUsage 仓库根目录运行 `zsh .build/ui-verify/spm build`。下面的命令预览 Tibo 的全员重置预告，脚本从原帖 ID 推算 `publishedAt`。其他来源须传 `--published`。

~~~sh
scripts/push-reset.sh https://x.com/thsottiaux/status/2127647342405054646 \
  --id 2026-12-01-codex-global-reset --agent codex \
  --category quotaReset --stage announced \
  --effective 2026-12-02T00:00:00Z --approximate --tz America/Los_Angeles \
  --scope-zh 全部用户 --scope-en "All users" \
  --quote "Global reset tomorrow around 4pm PST. We're so back" --dry-run
~~~

`--alias <URL>` 可以重复使用。使用 `--note-zh` 和 `--note-en` 添加说明。省略 `--id` 时，脚本根据 Agent 和输入 URL 生成稳定标识。更新时沿用原 `id`，并传入希望保留的所有字段。

去掉 `--dry-run` 即发布到当前仓库 `origin` 的 `feed` 分支。脚本在临时克隆中准备文件，调用 `.build/debug/YUsage --validate-feed resets.json` 校验，成功后提交并推送。如果该分支尚未创建，会建立只含订阅文件和说明的独立分支。推送发生并发冲突时，重新运行命令即可基于最新分支生成更新。

撤回时沿用同一条目的参数，加上 `--retract-zh "撤回原因" --retract-en "Reason"`。已有消息会保留原 ID 并标为已读，数据层会返回需要从通知中心移除的 ID。新安装的客户端跳过仅含撤回记录的事件。
