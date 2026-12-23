# 重置消息提醒改版 · 合成方案

> 历史设计记录，保留当时的讨论与方案。当前来源、间隔和行为见[公开版订阅协议](../../feed.md)。

2026-12-01 · 主流程第 3 步合成稿。两份原稿：Claude（`~/.claude/handoffs/yusage/reset-news/claude-plan.md`）、Gemini Neon（[docs/research/2026-12-01-reset-news-neon.md](../../research/2026-12-01-reset-news-neon.md)）。每条后面标采纳了谁：〔C〕Claude、〔N〕Neon、〔合〕两边合并。

## 起因

| 帖子 | 时间 | 产品里为什么没有 |
| --- | --- | --- |
| Varun @_mohansolo “Resetting Gemini quota on AGY for all users” | 12-01 06:19 UTC（北京 14:19），已发生 | 规则能识别，但公开源只为开了「发放和到账提醒」的 Agent 轮询，本机一个都没开，从没轮询过 |
| Tibo @thsottiaux “Global reset tomorrow around 4pm PST” | 12-01 06:13 UTC 发帖 = 太平洋时间 11-30 22:13，所以“明天 4pm”≈ **12-02 00:00 UTC（北京 08:00）** | 同上；另外 Codex 规则只认 “banked reset” 重置卡，不认 “global reset” 全员清零 |

其他缺口：入库窗口只有 12 小时，app 没开着就丢；点系统通知不开原帖；消息只埋在「额度一览」某一行下面，没有统一消息页；菜单栏只在该 Agent 正在显示时才有红票券，常驻模式下第三个 Agent 的消息看不到。

## 1 主流程〔合〕

公开源（6 个自动源 + 新增官方精选源）→ 识别、去重 → 进消息列表（未读）→ 菜单栏提醒 → 已授权则发系统通知 → 用户在菜单栏弹窗或主窗口「消息」页看到 → 点「查看原帖」打开浏览器，**只把这一条**标为已读〔N：现在展开记录就整组清零，容易漏看第二条〕。

- 启动、系统唤醒时立刻拉一次，之后按现有 5 分钟调度〔N〕。
- 错过的补录：发布 72 小时内仍入库，超过 24 小时的只进列表、不发系统通知〔合：C 提 72h 入库，N 提 24h 通知线〕。
- 预告到点：`即将生效`（倒计时）→ 到 `effectiveAt` 变 `等待确认` 并立即刷新一次额度 → 在 `[effectiveAt−2h, effectiveAt+6h]` 内本机读数看到额度回满或周期提前替换，变 `本机已确认`，再提醒一次「可以开工」；超时未观测到变 `已过预计时间`〔合：C 提确认后再提醒，N 给出状态和时间窗〕。

## 2 默认开关〔合〕

| 项 | 默认 | 说明 |
| --- | --- | --- |
| 公开源轮询 | **开**（未暂停监控的 Codex / Claude / Antigravity） | 不再绑在通知开关上〔C、N 一致〕。齿轮菜单加总开关「读取公开重置消息」，README 写明会访问 FxTwitter、Bluesky、GeminiReset、GitHub。 |
| 界面消息、菜单栏提醒 | 开 | 跟随轮询 |
| 系统通知 | 已授权通知的用户默认开；没授权的不在后台弹授权框，在消息页顶部放「开启系统通知」按钮，点了才索权 | 〔合：N 主张默认关、只在用户主动开时索权；C 主张已授权就默认开。采纳 C 的默认值 + N 的“不主动弹授权”。理由：这类消息一个月只有几条，价值高，用户这次明确要“有提醒”〕 |

现有逐 Agent 的「发放和到账提醒」改名「公开重置消息通知」，「额度重置提醒」改名「周期重置提醒」，只管系统通知（设计稿评审后定名，见 spec.md §9）。

## 3 消息分类〔C、N 一致〕

| 类型 | 标题例 | 正文要点 |
| --- | --- | --- |
| 全员额度已重置 | Antigravity 全员额度已重置 | 范围与模型、@作者 · 来源、发布时间、「以本机读数为准」 |
| 全员重置预告 | Codex 计划全员重置 · 约 12月2日 08:00 | 本地时间 + 倒计时（约数标「约」，保留原帖时间原文）、范围、状态 |
| 重置卡发放公告 / 预告 | Codex 重置卡发放公告 | 适用计划、时间、原帖（现有） |
| 个人卡到账 | Codex 到账 1 张重置卡 | 张数、到期时间（现有） |
| 个人卡即将到期（二期） | Codex 1 张重置卡 24 小时内到期 | 张数、到期时刻；每批只提醒一次 |

5 小时 / 周 / 月的例行重置不进消息页、不计未读，维持现状和 `settings.resets` 开关。

## 4 识别〔合〕

- `PublicCreditLead` 加 `category`（`quota` 全员额度 / `card` 重置卡）。
- Codex、Claude 新增全员重置说法：`global|full|everyone's|all users (usage|quota|rate limit)? reset`、`reset(ting) (everyone's)? (quotas|usage|limits)`、`(limits|usage) (have been|will be) reset for (everyone|all)`。白名单作者的短句允许「强重置短语 + 时间或状态词」成立〔N〕。沿用问句、否定、假设、例行周期词的排除；“reach your limits 40% faster” 这类计费帖、GeminiReset 的 `[Limit change]` 不能命中〔C、N〕。
- Antigravity 补别名 `\bagy\b`〔N〕。
- 绝对时刻：`(today|tonight|tomorrow|MMM d)? (around|at|~)? H(:MM)? am|pm` + 时区（UTC/GMT、PST/PDT/EST/EDT 固定偏移，PT/ET 按 `America/Los_Angeles` / `America/New_York` 算夏令时，不认 CST 这类歧义缩写）。**基准日在目标时区的日历上算**；`around` 标约数〔N：C 原稿按 UTC 日期算错了 24 小时〕。
- 每条新规则配真实帖子正例（今天两条 + Bluesky / UsageBar 历史）和反例夹具〔C〕。

## 5 推送到产品：官方精选源〔合〕

- 位置：仓库 `userydev/yusage` 单开 orphan 分支 `feed`，文件 `resets.json`，经 raw.githubusercontent.com 读〔C：不走 main，推一条消息不用走发布流程〕。
- 频率：每 15 分钟，带 `ETag` / `If-None-Match`，304 几乎零开销；启动、唤醒时也读〔N〕。
- 格式：顶层 `schemaVersion`、`updatedAt`、`items`；条目 `id, agent, category, stage, publishedAt, effectiveAt?, approximate?, scope?, note?（≤80 字，中英各一）, sourceURL, author, retracted?`〔合〕。
- 可信校验：硬编码地址、禁重定向、≤256 KB〔N〕；`sourceURL` 必须过现有原帖白名单（指定账号的 x.com status，校验雪花 ID 时间）或官方域名表〔C、N〕；标题由 app 按类型模板生成，`note` 只作补充，不显示任意标题，防止仓库被盗时推钓鱼〔C〕。
- 合并：按归一后的原帖 URL 去重，同一事件只一条、不重复提醒；精选条目的类型、生效时间、范围覆盖自动识别结果；`retracted: true` 撤回误报〔N〕。
- 维护：`scripts/push-reset.sh <原帖URL> --agent --category --stage [--at]` 本地校验后提交推送到 `feed`〔C〕。不用 GitHub Actions 做 schema 检查（按 2026-11-27 的约定不用 Actions），校验放在脚本里〔N 提 CI，改为脚本〕。

## 5a 自动源精简（12-01 按用户提问补）

12-01 实测各源：

| 源 | 现状 | 处理 |
| --- | --- | --- |
| UsageBar 索引 | 停在 11-26，今天 Tibo 那条没有；内容只是 Tibo 帖子的二手索引 | **删** |
| Varun · X（FxTwitter） | 能用 | **删**：GeminiReset 已收录他的帖子（今天那条同一时刻入 RSS，带原帖链接），还多覆盖 @_anshulr、@antigravity，并自带“已确认重置 / 额度调整”分类 |
| GeminiReset RSS | 能用，近实时 | 留，Antigravity 唯一自动源 |
| Tibo · X（FxTwitter） | 能用 | 留，Codex 主源 |
| Tibo · Bluesky 镜像 | 能用，帖子 1–2 分钟内同步，走 Bluesky 官方公开接口 | 留，作 FxTwitter 的备份：FxTwitter 抓 X 最容易坏（ClaudeDevs 同一请求 200 / 404 交替），已有去重，用户只看到一条 |
| ClaudeDevs · X（FxTwitter） | 时好时坏 | 留，Claude 唯一自动源，靠现有重试 + 精选源兜底 |

结果：6 个自动源减到 4 个，加官方精选源覆盖全部 Agent。

**不做逐个源的开关**：用户判断不了哪个源靠谱，关掉某个源只会漏消息；只留齿轮菜单的总开关「读取公开重置消息」（隐私）；某个 Agent 不想看，用现有的「暂停额度监控」，它的来源跟着停读；只想少打扰，关它的「重置消息通知」。消息页右上角的状态弹层只读地列出各源最近一次成功时间和主页链接，坏了看得见，不用用户操作。

## 6 页面结构〔合〕

- **主窗口「消息」页**（侧栏新项，放「额度一览」下面，未读数从「额度一览」挪过来）：跨 Agent 时间线，按今天 / 本周 / 更早分组，可按 Agent、未读筛选。每行：Agent 图标、类型标签、标题、范围 / 生效时间 / 状态、@作者 · 来源、「查看原帖」「复制链接」、未读点。顶部：系统通知状态、「全部标为已读」，源异常收进右上角状态弹层〔合〕。
- **菜单栏左键弹窗**：额度网格和底栏之间加消息区，只在有未读或 24 小时内有预告时出现，最多 3 条（Agent 图标 + 标题 + 时间 + 「原帖 ↗」），点整行开原帖并标该条已读；更多时「查看全部 N 条」开消息页〔合：条数设计稿里定〕。
- **额度一览**：Agent 行下保留一条未读或预告横幅，带「原帖」链接和「查看全部」跳消息页并按该 Agent 筛选；卡片余量记录保留〔合〕。
- **菜单栏图标**（用户 12-01 定保留现行换图标方案 A，见 spec.md §1）：
  - 正在显示的 Agent 有未读：沿用已拍板的“图标换红色标记”，重置卡类用红票券，全员重置类用红色重置箭头；减少动态效果时常亮。
  - 有未读的 Agent 当前没显示（常驻模式、前台锁定）：状态项最右侧加一个小红点，tooltip 首行写未读摘要〔N〕。
  - 菜单栏只为 72 小时内的未读变红，旧未读只留在消息页〔C〕。
  - 不采纳 N 的“改成在 Agent 图标右上角叠红点、不再替换图标”：红票券是产品范围里已拍板的设计，替换图标的身份问题由弹窗和 tooltip 补；原型阶段可以并排给你看两种。
- **系统通知**：写入 `noticeID` 和 `sourceURL`，实现 `didReceive`，点通知开原帖并标已读，加「查看原帖」按钮〔C、N〕。

## 7 时效与保留〔合〕

入库：已发生 72h；预告从生效前 14 天到生效后 24h；无时间的 72h。系统通知：发布 24h 内或未到期的预告〔N〕。保留：消息 90 天、最多 200 条〔C：量很小，留着可回看〕；去重记录 90 天。

## 8 数据和接口〔N 为主〕

新增字段全部可选，现有 `credits.json`、`settings.json` 直接兼容，不写迁移。

- `PublicResetSource` 加 `.curated`，它的 agent 取条目自身（现在按源固定，要改）。
- `PublicCreditLead` 加 `category?`（旧数据按 Agent 推断：antigravity → quota，其余 → card）、`approximate?`、`note?`、`retracted?`。
- `UsageNotice` 加 `category?`、`effectiveAt?`、`state?`（upcoming / due / confirmed / elapsed）、`confirmedAt?`；`NoticeDetails` 加 `.cardExpiring`。
- `CreditLedger` 加 `markRead(id:)`、`markAllRead(agent:)`、`notifiedIDs?`（未读和已发通知分开记）。
- `UsageSettings` 加 `publicFeeds: Bool?`（nil = 开）；`credits` 改为只管系统通知，nil/空集合按“已授权则全开”解释。
- `AppStore.creditSubscriptions` = 支持公开源且未暂停监控的 Agent。

## 9 风险与分期

风险：放宽规则带来误报（夹具 + 精选源撤回）；默认轮询让第三方看到用户 IP、请求量上升（README 说明 + 总开关，沿用退避）；精选源被篡改（地址固定 + URL 白名单 + 模板标题）；GitHub raw 有约 5 分钟缓存（只作兜底）；升级后一次补进多条旧消息（24h 通知线 + 72h 菜单栏线）。

- **第一期**：第 1–8 节除下面二期的全部：解耦轮询、识别扩展和时区解析、72h 窗口、单条已读、系统通知点开原帖、消息页、弹窗消息区、菜单栏标记和全局红点、精选源和推送脚本、开关改名、中英文案。
- **第二期**：预告到点的本机确认和「可以开工」提醒、日历上标预告重置、卡到期提醒、定时 agent 盯源并起草精选条目。

〔N 把消息页放二期；没采纳，你这次明确要“UI 里要有消息”。〕

## 对比时才发现的问题

- Tibo 那条的生效时间：按发帖人所在时区算是北京时间 12-02 08:00，C 原稿按 UTC 日期算成了 12-03，差 24 小时（N 发现）。
- ClaudeDevs 经 FxTwitter 时好时坏，同一请求 200 / 404 交替；Cursor、Grok 没有公开源。精选源是这几家唯一稳定的补位。
- 精选源要有人推：第一期是你或我在本机跑脚本；想做到无人值守要靠二期的定时 agent。
