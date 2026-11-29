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
| Codex | 官方活动条款有资格、交付窗口或截止时间时，可录入具体时间。Tibo 的 X 时间线可早于发放数小时；UsageBar 和 Bluesky 镜像提供补充。具体样本见下表。 | `account/rateLimits/read` 返回 `rateLimitResetCredits.availableCount` 和可选明细，明细包含 ID、授予时间、到期时间和状态。账户收到一张卡和常规额度刷新分别有独立证据。 [发放与到账规则](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) · [App Server 数据契约](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt) |
| Claude Code | @ClaudeDevs 会发布公开发卡消息，Claude Help Center 提供活动规则和适用计划。授权用量响应里，未来才可用的未暂停 grant 可用 `starts_at` 给该账户提示。 | 已登录且授权范围可用时，`/api/oauth/usage?cedar_ember=1` 的 `cedar_ember` 返回可用库存。额度页面和 CLI 共享订阅额度。本机状态栏与桌面快照可补额度，其中桌面历史文件只存读数。 [重置卡说明](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) · [活动实例](https://support.claude.com/en/articles/17506494-claude-fable-5-2-launch-offers) · [Claude Code 状态栏](https://code.claude.com/docs/en/statusline) |
| Antigravity | Varun Mohan 的 X 原帖、产品账号和团队成员可发布一次性额度重置。Google 促销积分的适用计划另查活动条款。 | 最新 CLI 的只读 `/quota` 报告实际额度组，`/credits` 报告积分余额。本机余额响应没有赠送流水、授予 ID 或计划生效时间。 [Antigravity 计划](https://antigravity.google/docs/plans) · [CLI 只读命令](https://antigravity.google/docs/changelog?tab=cli) · [Google One 积分说明](https://support.google.com/googleone/answer/14534406) |

## 用原帖核对提前量

下表均为 2026 年 UTC。逐一读取已知 X 原帖页面的作者、正文与 `article:published_time`，用 X oEmbed 核对署名，再对照 FxTwitter 的帖子 ID 和时间。两帖间隔衡量公众提前能知道多久，账户实际生效时间需要账户证据。

| Agent 与发帖人 | 原帖发布时间 | 对象及发放时间 | YUsage 的处理 |
| --- | --- | --- | --- |
| Codex · Tibo | 11-26 02:50:10 → 07:26:16 | 第一帖承诺给 Go、Plus、Pro、Business 各一张；第二帖说已上线。相隔 **4 小时 36 分 06 秒**。 | 首帖发预告，后帖记公开进展。后帖未重列适用范围。 [预告原帖](https://x.com/thsottiaux/status/2125784147889393806) · [上线原帖](https://x.com/thsottiaux/status/2125853628250599730) |
| Codex · Tibo | 11-24 18:43:21 | 仅点名 ChatGPT Business 团队。12 月 31 日是免费 Fast Mode 截止日；原帖未给卡的到账时刻或到期日。 | 显示 Business 团队。 [原帖](https://x.com/thsottiaux/status/2125299248782778588) |
| Codex · Tibo | 11-11 06:57:08；11-12 21:59:39 | 前帖用“或许”提到周四；后帖明确已激活，预计陆续到达。 | 前帖仅供人工关注，后帖可触发发放公告。 [试探性原帖](https://x.com/thsottiaux/status/2120410480204525936) · [激活原帖](https://x.com/thsottiaux/status/2120999993079451919) |
| Claude Code · @ClaudeDevs | 11-10 21:59:58 | Pro、Max、Ultra 和 Team 各一张全量重置卡，原帖注明 12 月 10 日 14:00 PT 使用截止。 | 记录公开发放公告和使用截止。 [原帖](https://x.com/ClaudeDevs/status/2120275296637321476) |
| Antigravity · Varun Mohan | 11-20 18:38:40 → 11-21 09:18:53 | 承诺在 Neon 缓存更新完成后重置，前帖未给具体时间或计划。后帖报告所有人的 Gemini 额度已重置。相隔 **14 小时 40 分 13 秒**。 | 分别显示条件式预告与额外额度重置公告。 [预告原帖](https://x.com/_mohansolo/status/2123848516581892181) · [后续原帖](https://x.com/_mohansolo/status/2124070033534161407) |
| Antigravity · Varun Mohan | 11-23 20:16:58；11-26 07:19:24 | 两帖的重置对象都是所有 Antigravity 用户的 Gemini 额度。11-23 文中 Pro 限定的是 Carbon 访问权限。感恩节帖宣布开始重置，未列各账户完成时刻。 | 记录额外额度公告。11-25 的缓存优化帖只说同等额度可完成更多任务，跳过。 [模型升级原帖](https://x.com/_mohansolo/status/2124960419429458207) · [感恩节原帖](https://x.com/_mohansolo/status/2125851902009311306) · [缓存优化原帖](https://x.com/_mohansolo/status/2125641696377712968) |

OpenAI 将 Thibault “Tibo” Sottiaux 列为 Codex 负责人。Antigravity 优先跟 Varun Mohan（`@_mohansolo`），Google 的 I/O 文章列其为 Google DeepMind 工程总监。产品官网链接 `@antigravity`。Anshul Ramachandran（`@_anshulr`）在 06-11 19:47:37 独立宣布过所有人的每周 Gemini 额度重置。GeminiReset 这期收录的 17 条重置里，16 条由 Varun 首发，1 条由 Anshul 首发。Kevin Hou、Logan Kilpatrick、Google AI Developers 等转发可作佐证。 [OpenAI 讲者介绍](https://forum.openai.com/en/public/events/codex-is-for-everyone-why-codex-matters-beyond-code-fa40puy7wi) · [Google 作者署名](https://blog.google/innovation-and-ai/technology/developers-tools/google-io-2026-developer-highlights/) · [Antigravity 官网](https://antigravity.google/) · [Anshul 原帖](https://x.com/_anshulr/status/2065159034869830019) · [GeminiReset 收录规则](https://geminireset.com/methodology/)

## 读取方式、实测延迟与漏报

11 月 28 日洛杉矶晚间，从本机匿名 GET。表中时间差取自原帖时间、公开索引、Git 提交或频道转发时间。HTTP 响应耗时、订阅轮询间隔和源站收录延迟分别计算。

| 来源 | 可访问性与实测 | 接入方式及限制 |
| --- | --- | --- |
| X 官方 API v2 | 对 Tibo 的用户查询与作者时间线不带令牌均返回 HTTP 401。X 提供应用级 Bearer Token；读取第三方帖子标价每条 $0.005，用户资料每条 $0.010。 | 作为可选升级。须由用户决定开发者应用、预购读取额度和费用上限；例如 1,000 条计费帖子约 $5，资料查询另计。 [作者时间线](https://docs.x.com/x-api/posts/timelines/introduction) · [应用令牌](https://docs.x.com/fundamentals/authentication/oauth-2-0/bearer-tokens) · [X 官方价格](https://docs.x.com/x-api/getting-started/pricing) |
| X 公开页面、oEmbed | 本机能从原帖 HTML 读到完整长文、作者和精确 UTC 时间。oEmbed 给出署名和内容摘录，11-26 的长帖在给出四档计划前被截断。检索工具打开同一原帖时返回过 403。本机两个未登录主页各只呈现 6 个不同帖子 ID。 | 用于核查已发现的链接。主页快照和 oEmbed 均缺少可依赖的增量时间线。 [原帖](https://x.com/thsottiaux/status/2125784147889393806) · [匿名 oEmbed 样本](https://publish.twitter.com/oembed?url=https%3A%2F%2Fx.com%2Fthsottiaux%2Fstatus%2F2125784147889393806) |
| FxTwitter 公开作者时间线 | Tibo 与 Varun 的 `count=20&with_replies=1` 请求均为 200，返回的 Tibo 页面有预告和上线帖，Varun 页面有感恩节帖。Tibo 的一次 50 条请求返回 404。Varun 的一轮发布包探针读取失败，同轮 RSS 仍给出原帖，随后对时间线的独立 GET 恢复 200。时间线也混有其他作者。 | 接入 Tibo、Varun 和 @ClaudeDevs，每 10 分钟检查。限定原作者 ID、账号、原帖 URL、帖子 ID 和由 ID 核对的发布时间。只读最近一页，密集发帖或休眠期间会漏。镜像没有公开首次收录时间。 [FxTwitter 接口说明](https://docs.fxembed.com/api/introduction/) |
| Tibo 的两个 Bluesky 镜像 | 两个公开作者源均返回 200。11-26 长帖的发卡段落在主镜像 02:52:32、第二镜像 03:00:24 已索引，比 X 原帖约晚 **2 分 22 秒、10 分 15 秒**。主镜像将这篇长帖拆为多段，第 3 段的记录时间较 X 晚 2 秒。11-24 的 Business 帖出现在主镜像；第二镜像当次最新 100 条里未找到。 | 接入主镜像，每 15 分钟读取最近 50 条，包含回复，按镜像 DID 与 handle 核对作者。对暂缺 X 链接的帖子展示镜像链接。 [主镜像样本](https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/3n36o6izq3n2w) · [第二镜像样本](https://bsky.app/profile/thsottiaux-mirr.selfhosted.social/post/26uuvg5eccw24) |
| UsageBar 事件 JSON | 200，39 条记录。11-24 的 Business 帖入 Git 比首发晚 **2 小时 25 分 23 秒**；11-26 的上线帖晚 **7 小时 54 分**，四档计划的提前帖缺失。上游镜像查询使用 `posts_no_replies`，拆在回复中的发卡段落会被过滤。 | 保留为 Codex 每小时的补充。 [公开事件](https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/data/resets.json) · [Business 提交](https://github.com/abdelrahmanmagdii/usage-tracker/commit/83cdc7d65c3a7112d0a4b9008d28056f34272439) · [上线帖提交](https://github.com/abdelrahmanmagdii/usage-tracker/commit/133b1f4248c926007ea69bff5539d0ca25b78cca) · [采集代码](https://github.com/abdelrahmanmagdii/usage-tracker/blob/main/tools/tibo-watch/lib.mjs) |
| GeminiReset RSS | 200，24 条中有 17 条额外重置、2 条承诺和 5 条限额调整。将当次完整 RSS 交给生产解析器回放，识别全部 19 条重置或承诺，排除 5 条调整。11-20、21、26 的 RSS 时间与 X 原帖时间相同。上游标称每 10 分钟检查镜像，每 30 分钟用其他跟踪器补查。同一服务的 Telegram 频道在 11-26 07:20:33 转发感恩节帖，实测晚 **69 秒**。11-23 的帖在频道创建后回填，相隔 37 小时 28 分 46 秒。RSS 的首次入库时刻仍未知。 | 接入，每 10 分钟检查，覆盖 Varun、产品账号和 Anshul。只取引述原文、允许的署名、与 GUID 相符的 X 链接，排除限额调整。其主要发现通道也用 FxTwitter，两源可同时漏报。 [RSS](https://geminireset.com/feed.xml) · [感恩节频道时间戳](https://t.me/geminireset/3) · [较早帖的回填](https://t.me/geminireset/2) · [收录方法](https://geminireset.com/methodology/) |
| whenreset 的 Codex RSS | 200，74 条。11-26 有上线帖，缺少同日更早的发卡承诺。 | 仅作研究对照。网页编辑的“到账”时刻、RSS 的发帖时刻、个人到账时刻各有不同出处。 [RSS](https://whenreset.dev/api/reset-feed?provider=codex) · [网页记录](https://whenreset.dev/codex) |

## 客户端的通知与账户证据

- 在对应 Agent 的额度卡片展开记录，可以查看公开来源和逐条原帖。开启发放铃铛后才采集该 Agent 的公开消息。公开卡片标注原帖发布时间；缺少时间的承诺保留“时刻未公布”，计划取自重置条款。客户端提醒近 12 小时的帖子，或有具体未来时刻且距今至多 14 天的预告；已过预定时刻的预告跳过。已订阅且还没有记录时，面板也提供最近一条历史公告的链接，历史回看不会触发未读或系统提醒。
- 同一原帖优先认 X 链接。Codex 镜像缺少原帖 ID 时，按作者、发放阶段、发卡措辞和最多 2 秒的时间差比对。原帖随后到达可更新原卡链接，保留已读状态。预告和独立的上线后续帖各留一条；账户到账另用库存记录去重。
- 成功响应按来源的间隔轮询，有 ETag 或 Last-Modified 时发送条件请求。失败按 5、10、20、40、60 分钟退避，并尊重更长的 Retry-After。手动刷新、唤醒和快速开关铃铛共用请求时限。App 退出、设备休眠或来源改版可能造成遗漏。
- Codex 和 Claude Code 的首次库存观察建立基线；新可用 grant、可信账户库存净增、Claude 即将生效的 grant 分别有各自的消息。只有额度提供方进入新周期、额度读数支持重置时，常规额度重置铃铛才提醒。Claude 公开发卡由 @ClaudeDevs 提供，也可用本机 `credit-announcements.json` 录入有明确开始时间的官方活动。
- 11-28 19:20 PST，单独用本机 Antigravity CLI 1.5.19 的只读 `/credits` 核验，返回 `remaining_credits = 0`，`num_turns = 0`。返回字段为余额及升级链接，没有授予流水、卡 ID 或原因。公开额度重置、常规 `/quota` 周期与这个余额各自记录。本次账户测试使用可重复样本，未进行登录核验或跨账号联调。 [Google CLI 命令](https://antigravity.google/docs/slash-commands)

11-28 19:41 PST 又只读核对了 YUsage 已保存的本机读数。Codex App Server 有周额度和重置卡库存；Antigravity CLI 有两个模型组的五小时与周额度，以及独立积分余额；Claude Desktop 留有 11-27 的五小时和周额度快照。Cursor Desktop 和 Grok CLI 各有周额度。缓存中有库存的 Agent 为 Codex，Claude 的库存与待生效分支用已记录的响应格式测试。

## 复验

在本工作树运行 `swift test --filter PublicResetTests` 回放三个产品的公开帖子、单源故障、304、退避、重启后的去重和余额变化。样本保留原帖 ID 与 UTC 秒，只保留解析所需字段和文字片段。运行 `swift test` 检查完整套件。运行 `swift run YUsage --probe-public-feeds` 用与 App 相同的传输和解析器读取六个公共源，打印每个来源最新可识别帖子的时间与链接，任何一路失败时返回非零退出码。探针仅运行公开读取流程。
