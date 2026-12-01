# 发布 YUsage 精选重置消息

客户端每 15 分钟读取 [feed 分支的 resets.json](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json)。每份文件最多 256 KiB，支持 ETag 和 HTTP 304。读取时拒绝重定向，遇到网络或格式错误会退避重试。

## 文件格式

顶层对象包含整数 `schemaVersion`（目前为 `1`）、ISO 8601 时间 `updatedAt` 和条目数组 `items`。每条消息使用稳定、唯一的 `id`。同一 `id` 再次发布会替换原条目。

| 字段 | 填写规则 |
| --- | --- |
| `id`、`agent` | 必填。`id` 为 1–160 字符。`agent` 为 `codex`、`claude`、`antigravity`、`cursor`、`grok`、`opencode`、`kimi`、`copilot`、`deepseek`。 |
| `category`、`stage` | 必填。全员额度重置用 `quotaReset`，重置卡发放用 `cardAnnouncement`。预告用 `announced`，已发生用 `rollout`。客户端据此生成标题。 |
| `publishedAt`、`sourceURL` | 必填。原帖发布时间和可核实的 HTTPS 原文链接。 |
| `effectiveAt`、`approximate`、`timeZone` | 可选。生效时刻使用带偏移的 ISO 8601 时间，约数填 `true`，原帖所在时区用 IANA 名称，例如 `America/Los_Angeles`。 |
| `scope`、`note`、`retracted` | 可选。按语言提供文本，例如 `{"zh-Hans":"全部用户","en":"All users"}`，每种语言 1–80 字符。`note` 写补充说明，`retracted` 写撤回原因。 |
| `author`、`quote` | 可选。作者名省略 `@`，原文引文最多 200 字符。 |
| `aliases` | 可选。与同一事件对应的其他可信原帖 URL 数组，例如 Tibo 的 Bluesky 镜像。 |

X 原帖接受 Codex 的 `@thsottiaux`、Claude 的 `@ClaudeDevs`，以及 Antigravity 的 `@_mohansolo`、`@_anshulr`、`@antigravity`。X 雪花 ID 的时间与 `publishedAt` 须相差小于 2 秒。Codex 也接受登记的 Bluesky 镜像账号。其他原文链接须属于该 Agent 在 `CreditAnnouncement` 中登记的确切官方域名。原帖和别名均检查白名单。

不支持的版本、无效顶层结构或超大文件会整份拒收。客户端跳过有错的条目，继续读取同一文件里的合格条目。维护命令只要发现一个错误就会以非零状态退出，逐条列出结果。

## 发布与撤回

先在项目根目录运行 `zsh .build/ui-verify/spm build`。下面的命令预览 Tibo 的全员重置预告，脚本从原帖 ID 推算 `publishedAt`。其他来源须传 `--published`。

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
