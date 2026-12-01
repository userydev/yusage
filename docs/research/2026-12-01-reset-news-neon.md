### 1. 主流程

**结论**：建立「后台轮询与精选源拉取 → 解析去重入库 → 分级触达（菜单栏/弹窗/主窗口/可选系统通知）→ 直达原文与单条已读」的闭环，并区分「实时提醒」与「离线补录」。

**理由**：
1. **拉取**：App 启动及系统唤醒（`didWakeNotification`）时立刻触发一次拉取，随后每 5 分钟调度，按各源冷却间隔请求（只拉取未暂停监控的 Agent，即 [AppStore.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/AppStore.swift) 的 `activeAgents`）。
2. **解析与合并**：自动源经 [PublicResetPost.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsageCore/PublicResetPost.swift) 解析，与维护者精选 JSON 合并去重（同一原帖合并字段，不重复建条）。
3. **离线补录**：App 没开超过 12 小时时，靠放宽后的 72 小时入库窗口补抓。若发现时距发布超过 24 小时，仅入库标未读并在菜单栏显示静态角标，不弹系统通知，避免打开电脑时被旧闻轰炸。
4. **阅读与已读**：用户从菜单栏角标 → 左键弹窗或系统通知（实现 `UNUserNotificationCenterDelegate.didReceive`）直达原文或主窗口消息页；点击「打开原文」或「标为已读」仅消除该条未读，避免展开即全清导致漏看同 Agent 的第二条消息。

---

### 2. 默认开关

**结论**：公开源轮询、界面消息、菜单栏提醒默认**全部开启**；系统通知默认**关闭**，仅在用户主动打开通知开关或点「发送测试通知」时才请求系统授权。

**理由**：现状把轮询、提醒与通知授权全绑在 `settings.credits` 上（[AppStore.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/AppStore.swift#L308-L331)），导致默认从未轮询、且拒绝通知权限就无法接收站内消息。两者解耦后，无侵入的菜单栏角标与界面消息即可默认送达；系统弹窗属于高打扰渠道，按需开启并在开启瞬间索权，权限被拒也不影响轮询和界面展示。

---

### 3. 消息分类

**结论**：消息中心拆为 4 类高价值重置消息，高频的本机周期重置（`kind == .reset`）保持独立、不进消息中心。

**理由**：

| 分类 | 标题格式 | 正文要点 | 菜单栏与系统通知 |
| --- | --- | --- | --- |
| **全员额度已重置** | `{Agent} 全员额度已重置` | 来源/作者、适用范围与模型、发布时间、原帖链接、提示以本机刷新为准 | 高优：菜单栏角标 + 开启通知时推送一次 |
| **全员额度重置预告** | `{Agent} 计划全员重置` | 预计本地时间与倒计时（或原帖时间短语）、适用范围、来源、原帖链接 | 入库提醒一次；到点流转状态并可选二次提醒 |
| **重置卡发放/到账** | `{Agent} 重置卡发放公告 / 已到账` | 公开源写适用计划、时间与原帖；账户读数写张数、卡名、到期时间 | 账户实测到账优先级高于公开预告 |
| **个人卡到期** | `{Agent} 重置卡即将到期` | 剩余张数、精确到期时间、倒计时（到期前 24h 触发一次） | 菜单栏弱提示，每批到期窗口仅通知一次 |

- **与个人周期重置区分**：5 小时/周/月常规重置频繁且属于预期周期，继续留在 [QuotaMonitoring.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsageCore/QuotaMonitoring.swift) 的 `lastResets`、额度一览行内灰条及日历中，由独立的 `settings.resets` 控制，不计入未读红点。

---

### 4. 识别规则与时间解析

**结论**：在官方白名单作者前提下，将 Codex 拆出「全员重置」分支、补全 Antigravity 别名 `AGY`、增加严格否定/疑问门禁，并引入显式时区表解析绝对时刻（标明近似值）。

**理由**：
- **覆盖新增表述**：
  - Codex 在现有 `banked/saved reset` 外，增加全员重置模式：`\b(?:global|full|everyone'?s|all[- ]users?)\s+(?:usage\s+|quota\s+|rate[- ]limit\s+)?resets?\b` 及 `\breset(?:ting)?\s+(?:everyone'?s?\s+)?(?:quotas?|usage|limits?)\b`。对白名单作者的短句（如 `"Global reset tomorrow around 4pm PST"`），允许「强重置短语 + 明确时间/状态词」判定为 `.announced`/`.rollout`，但无动作也无时间词（如讨论假设）直接忽略。
  - Antigravity 在现有 `antigravity`/`gemini quota` 之外补 `\bagy\b`，继续排除 `gemini cli/api` 及 GeminiReset 的 `[Limit change]` 前缀。
  - Claude 在现有 `claudeCard` 外补全员限额重置分支（须同时含用户群体词与重置动作）。
- **控制误报**：只解析白名单账号的原创帖/自回复；排除问句（`?`）、虚拟/否定词（`if/maybe/might/wish/would/not/no/didn't/never`）及常规周期词（`every N hours/weekly/automatically`）。[recent-posts.md](file:///private/tmp/claude-502/reset-news-neon/recent-posts.md) 中的计费说明帖与 `[Limit change]` 均不会命中。
- **绝对时刻与时区解析**：保留 `in N hours/minutes`，补充 `(today|tomorrow|tonight|MMM d)` + `(around|at|~)? H(:MM)? (am|pm)` + 时区缩写。使用内置显式映射表（`UTC/GMT`、`PST=-8`、`PDT=-7`、`EST=-5`、`EDT=-4`、`PT`/`ET` 按 `America/Los_Angeles` / `America/New_York` 自动判夏令时；避免直接信任歧义缩写如 `CST`）。**关键细节**：基准日必须在目标时区日历下计算；遇到 `around` 或发布时间落在目标时区深夜/跨 UTC 午夜的 `tomorrow`（如 Tibo 帖发布于 `Dec 01 06:13 UTC` = `Nov 30 22:13 PST`，跨日存在 24h 理解歧义），标记 `isApproximate = true`，UI 显示「约 …」并保留原帖时间短语。

---

### 5. “推送到产品”的维护者精选源

**结论**：**要加**。在 `userydev/yusage` 仓库发布静态只读 JSON（通过 GitHub Raw 读取），作为零服务端的兜底与纠偏通道。

**理由**：现有自动源存在结构性断层（ClaudeDevs 经 FxTwitter 200/404 交替、UsageBar 停更、Cursor/Grok 无公开抓取源、负责人措辞多变）。自动源负责快，精选源负责补漏、修正歧义时间及撤回误报。
- **格式**：顶层 `schemaVersion`、`updatedAt`、`items`；每条含 `id`、`agent`、`category`、`stage`、`publishedAt`、`effectiveAt?`、`isApproximateTime?`、`scope?`、`summary?`、`sourceURL`、`author`、`retracted?`。
- **可信校验**：客户端硬编码仓库 HTTPS URL、禁重定向（复用 [PublicResetPolling.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsageCore/PublicResetPolling.swift) 的 `NoRedirect`）、限体量 ≤ 256 KB；`sourceURL` 必须过客户端白名单（X 白名单作者 + 官方域名表），X 链接仍校验雪花 ID 时间戳误差 < 2 秒，防止仓库被误填引入任意外链。仓库侧配 schema CI 校验。
- **频率与合并**：每 15 分钟走 `ETag` / `If-None-Match` 轮询（304 几乎零开销）。与自动源按**规范化原帖 URL**（归一 `x.com/{handle}/status/{id}`）及 `(agent, author, ±2s publishedAt)` 去重合并：同一事件只保留一条消息、不重复提醒；精选源的 `effectiveAt`/`scope`/`category` 优先覆盖自动猜测，原帖链接优先保留 X 链接；`retracted: true` 时静默撤回或标记失效。

---

### 6. 页面结构与菜单栏提醒

**结论**：形成「菜单栏角标 → 左键弹窗摘要 → 主窗口独立『重置消息』页 + 额度一览轻入口」三层结构，彻底改掉“闪烁红票券替换 Agent 图标”的做法。

**理由**：
1. **主窗口新增侧栏项「重置消息」**（[WorkspacePanel.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/WorkspacePanel.swift) 置于「额度一览」下方，带未读数字红标）：跨 Agent 统一时间线，支持按 Agent / 未读筛选；每条展示 Agent 图标、分类标签、标题、范围/时间/确认状态、「打开原文」按钮与「标为已读」；顶部提供「全部标为已读」，数据源链接与失败状态折叠进右上角状态 popover。
2. **「额度一览」瘦身**（[QuotaPanel.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/QuotaPanel.swift)）：对应 Agent 行下仅保留 1 条未读或生效前预告横幅，提供「原文」快捷链接与「查看全部」跳转消息页，不再将消息中心埋在折叠区里。
3. **菜单栏左键弹窗补消息区**（[MenuQuotaPanel.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/MenuQuotaPanel.swift)）：在额度网格与 footer 之间，有未读或 24h 内预告时展示最多 2 条紧凑卡片（Agent 图标 + 标题/时间 + 原文外链按钮，点击即打开原文并标该条已读）；超出 2 条显示「查看全部 N 条 →」直达主窗口消息页。
4. **菜单栏图标提醒**（[MenuGlyph.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/MenuGlyph.swift) + [YUsageMain.swift](file:///Users/Admin/Code/y/yusage/yusage-dev/Sources/YUsage/YUsageMain.swift)）：
   - **保留 Agent 图标**：在有未读的可见 Agent 图标右上角叠 5×5pt 高对比度红点，不再替换成票券，避免丢失 Agent 身份；尊重「减少动态效果」，非减弱模式下仅新消息到达前 15 秒做轻微呼吸，随后保持静态角标，避免持续闪烁干扰。
   - **覆盖当前未显示的 Agent**：`事件优先` 模式仍切出未读 Agent；在 `自选常驻`、`单格轮询` 或前台应用锁定模式下，若未读 Agent 不在当前可见槽位，则在状态栏图像最右侧追加一个独立的 6pt 全局未读圆点，并在 tooltip 首行列出未读消息摘要，保证任何模式下都不会漏看。

---

### 7. 时效、保留与预告状态流转

**结论**：入库窗口扩至 72 小时，主动提醒窗口设为 24 小时，历史保留 30 天，预告到点后结合本机额度读数自动确认。

**理由**：
- **入库窗口**：已发生重置发布后 **72 小时内**入库；带 `effectiveAt` 的预告在 `effectiveAt` 前 14 天至 `effectiveAt + 24h` 均允许入库，解决关机/周末错过。
- **提醒窗口**：发布 ≤ 24 小时或未过期的未来预告才触发系统通知与菜单栏短时呼吸；24–72 小时补录消息仅静默入库标未读。
- **保留**：消息列表保留 **30 天**（上限 120 条），`seenAnnouncements` 去重记录维持 90 天。
- **预告到点变化**：`upcoming`（倒计时）→ 到达 `effectiveAt` 转为 `due`（「已到预计时间，等待确认」）并触发一次额度刷新 → 若在 `[effectiveAt - 2h, effectiveAt + 6h]` 内本机 `QuotaReading` 观测到该 Agent 剩余额度显著回升/回满或新周期提前替换，转为 `confirmed`（「本机已确认重置」）；超时未观测到则转为 `elapsed`（「已过预计时间，请以客户端为准」），48 小时后移出额度一览横幅。

---

### 8. 数据和接口调整

**结论**：所有新增持久化字段均设为 `Optional`，保持现有 `credits.json` 与 `settings.json` 直接反序列化兼容，无需迁移脚本。

**理由**：
- **`PublicResetSource`**：新增 `.curated`。
- **`PublicCreditLead`**：新增可选 `category`（区分 `globalReset` / `cardGrant`，旧数据 `nil` 按 `agent == .antigravity` 推断）、`isApproximateTime: Bool?`、`summary: String?`、`retracted: Bool?`。
- **`UsageNotice`**：保留 `kind` 兼容，新增可选 `category: NoticeCategory?`、`effectiveAt: Date?`、`confirmedAt: Date?`；`NoticeDetails` 补 `.cardExpiring(quantity: Int, expiresAt: Date)`。
- **`CreditLedger`（`credits.json`）**：新增 `markRead(id:)`、`markAllRead(agent:)`；新增可选 `notifiedIDs: [String: Date]?`（分离「未读」与「已弹系统通知」）。
- **`UsageSettings`（`settings.json`）**：保留 `resets`、`credits` 作为系统通知开关；新增 `mutedAnnouncements: Set<Agent>?`（默认 `nil`，即默认全开公告轮询与站内/菜单栏提醒）。
- **`SystemNotifications`**：写入 `userInfo["sourceURL"]` 与 `noticeID`，实现 `didReceive` 回调直开原文或定位主窗口消息页并标记已读。

---

### 9. 风险与分期

**结论**：主要风险在外部源波动、误报损信任与升级首刷打扰；分两期交付，第一期用最小改动即可解决 Varun 与 Tibo 两条真实帖子。

**理由**：
- **核心风险与缓解**：① FxTwitter 等公开源不稳定 → 精选源兜底 + 折叠显示源状态；② 正则误报 → 严守「宁漏勿误」+ 精选源 `retracted` 撤回；③ GitHub Raw 约 5 分钟缓存延迟 → 仅作兜底不替代自动源；④ 升级后补抓历史旧帖轰炸 → 默认关系统通知 + 24h 提醒窗口。
- **第一期（MVP，解决本次两条真实帖子）**：
  1. 解耦轮询与系统通知授权，默认开启监控中 Agent 的公开源轮询与站内/菜单栏提醒。
  2. 升级 `ResetPostParser`（Codex `global reset`、Antigravity `AGY`、绝对时间与时区解析）并将入库窗口扩至 72 小时。
  3. 接入仓库精选 JSON 源（白名单校验 + ETag + 按原帖 URL 合并）。
  4. 菜单栏改角标（不遮 Agent 图标，补不可见 Agent 全局点）+ 左键弹窗加消息区与直开原文 + 单条已读 + 系统通知点击跳转。
- **第二期（完整体验）**：
  1. 主窗口新增「重置消息」独立侧栏页（跨 Agent 筛选、源状态折叠、全部已读）。
  2. 预告到点自动刷新并结合 `QuotaLedger` 标记「本机已确认重置」。
  3. 补齐个人重置卡到期前 24h 提醒与全量中英双语词条。

---

### 我认为最容易做错的 3 件事

1. **继续把“轮询/界面提醒”与“系统通知授权”绑在一起（或启动就弹通知授权框）**：绑在一起会让未授权用户彻底收不到站内消息（正是当前两条帖子全漏的根因）；启动即弹授权又会招致拒绝。必须默认开启轮询与无打扰站内/菜单栏提醒，仅在用户主动开系统通知时索权。
2. **用 UTC 日历算 `tomorrow around 4pm PST`，或把近似时间当精确时刻**：Tibo 发帖于 `Dec 01 06:13 UTC`，折算 PST 仍是 `Nov 30 22:13`，按不同时区算「tomorrow」直接差整整 24 小时。必须在目标时区日历解析、对 `around` 与跨午夜 `tomorrow` 标明「约」并保留原帖时间原文，必要时靠精选源人工校准。
3. **继续用闪烁红票券替换 Agent 图标，且忽略当前未显示的 Agent**：替换图标在轮换模式下让人分不清是哪个 Agent 重置，持续每秒闪烁也干扰工作；而在常驻 2 个或前台锁定模式下，第三个 Agent 的重置消息在菜单栏完全不可见。必须保留 Agent 图标改叠静态角标，并为不可见 Agent 增加右侧全局未读圆点与 tooltip 摘要。

