private enum KimiPage {
    static let console = "https://www.kimi.com/code/console"
    static let subscription = "https://www.kimi.com/membership/subscription"
    static let pricing = "https://www.kimi.com/membership/pricing"
    static let globalPlans = "https://www.kimi.ai/help/membership/membership-overview"
    static let globalPricing = "https://www.kimi.ai/membership/pricing"
    static let globalUsage = "https://www.kimi.ai/membership/subscription"
    static let globalCode = "https://www.kimi.ai/help/kimi-code/benefits"
    static let code = "https://www.kimi.com/en/help/kimi-code/benefits"
    static let plans = "https://www.kimi.com/en/help/membership/membership-overview"
    static let credits = "https://www.kimi.com/en/help/membership/membership-update-rules"
    static let extra = "https://www.kimi.com/en/help/membership/membership-extra-usage"
    static let platform = "https://platform.kimi.com/docs/guide/account-and-payments"
}

extension UsageGuide {
    static let kimi: [GuideSection] = [
        Kimi.usage, Kimi.china, Kimi.globalPlans, Kimi.teams,
        Kimi.offers, Kimi.api
    ]

    static let kimiCategories: [GuideCategory] = [
        .init("共享积分", "Shared credits", "会员用量、研究、PPT、3D", "Usage, research, slides, 3D",
              highlights: [
                  .init("每月重发", "Monthly", "会员积分不结转", "Credits expire at refill"),
                  .init("约 1%–2%", "≈1–2%", "中国区 Plus 每份简单 PPT", "China Plus per simple deck"),
                  .init("约 5%–10%", "≈5–10%", "中国区 Plus 每次深度研究", "China Plus per Deep Research")
              ],
              icon: "coins", Kimi.usage),
        .init("赠送与加量包", "Rewards and top-ups", "邀请、赠送次数、消费上限", "Referrals, bonuses, caps",
              highlights: [
                  .init("各抽 1 次", "1 draw each", "邀请双方完成活动条件后", "Qualifying referral pairs"),
                  .init("¥25 起", "From ¥25", "中国区加量包单笔充值", "China pack top-ups"),
                  .init("默认不限", "No preset cap", "加量包每月消费上限", "Extra Usage monthly spend")
              ],
              icon: "gift", Kimi.offers),
        .init("中国区套餐", "Plans in China", "个人订阅、各档额度、旧版", "Personal and legacy plans",
              highlights: [
                  .init("Plus 起", "From Plus", "新套餐含 Kimi Code", "Kimi Code on current plans"),
                  .init("2× / 4×", "2× / 4×", "Plus / Pro 智能体额度", "Plus / Pro Agent credits"),
                  .init("14× / 28×", "14× / 28×", "Max / Ultra 智能体额度", "Max / Ultra Agent credits")
              ],
              icon: "notes", Kimi.china),
        .init("海外套餐", "Global plans", "并行任务、积分、额外用量", "Tasks, credits, overages",
              highlights: [
                  .init("2 个并行", "2 at a time", "Plus、Pro 智能体任务", "Plus and Pro Agent tasks"),
                  .init("5× / 10×", "5× / 10×", "Max / Ultra 智能体积分", "Max / Ultra Agent credits"),
                  .init("$10 起", "From $10", "海外加量包单笔充值", "Extra Usage top-ups")
              ],
              icon: "stack", Kimi.globalPlans),
        .init("云端与企业", "Cloud and teams", "项目、云主机、企业席位", "Projects, hosting, seats",
              highlights: [
                  .init("最多 50 份", "Up to 50", "每个项目的参考文件", "Reference files per project"),
                  .init("约 0.6%/天", "≈0.6% / day", "Claw 待机消耗的会员额度", "Claw idle cost in plan credits"),
                  .init("2 席起", "2 seats min.", "Business 年付订阅", "Annual Business plan")
              ],
              icon: "cloud", Kimi.teams),
        .init("Kimi API", "Kimi API", "首充券、预算、调用限额", "Vouchers, budgets, limits",
              highlights: [
                  .init("¥15 券", "¥15 voucher", "中国区认证后首充可领", "Verified China first top-up"),
                  .init("每日预算", "Daily budget", "海外项目可单独设置", "Per global API project"),
                  .init("独立限速", "Separate caps", "普通搜索与专业搜索", "Standard vs Pro search")
              ],
              icon: "terminal", Kimi.api)
    ]

    private enum Kimi {
        static let usage = GuideSection("编程限额与共享积分", "Coding limits and shared credits", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "Kimi Code 编程限额", "Kimi Code rate limits",
                  "CLI、桌面端、VS Code 和第三方工具使用同一会员或其 Kimi Code 密钥时共用限额。新旧套餐均为滚动 5 小时限额，无会员周限额。若接口另报 7 天窗口，在此单列。短时用尽后看控制台的恢复时间，月度积分用尽也会暂停套餐内编程。",
                  "CLI, desktop, VS Code and third-party tools share the limit across devices and Kimi Code keys on the account. Both current and legacy plans have a rolling 5-hour limit and no weekly membership cap. A separate 7-day window appears only if explicitly reported. Check the console for recovery time. Running out of monthly credits also pauses included coding.",
                  "编程控制台", "Code console", KimiPage.console, KimiPage.code,
                  icon: .quota),
            .init(.web, "会员月度积分与最近 1,000 笔用量", "Monthly credits and last 1,000 uses",
                  "包月和包年都按订阅周期每月重发积分，中国区连续包月按 30 天计算，海外按订阅日刷新，余额不结转。到「我的额度」查剩余百分比、下次刷新时间和每项消耗。用完后新任务需等刷新或使用其他可用额度。",
                  "Monthly and annual plans refill each subscription month with no rollover. Recurring monthly plans use 30-day cycles in China and the subscription date internationally. My Credits shows the remaining percentage, next refill and usage by feature. New tasks need a refill or another eligible balance.",
                  "我的额度", "My credits", KimiPage.subscription, KimiPage.credits, KimiPage.plans, "https://www.kimi.ai/help/membership/update-rules",
                  icon: .calendar, visual: .table(.init("订阅", "Subscription", "刷新周期", "Refill", "规则", "Terms"), [
                      .init("包月或包年", "Monthly or annual", "按月重发", "Monthly", "按订阅月发放，余量不结转", "Issued each subscription month with no rollover"),
                      .init("中国区", "China", "30 天", "30 days", "连续包月按 30 天计算", "Applies to recurring monthly plans"),
                      .init("海外", "Global", "订阅日", "Billing date", "每月在订阅日恢复", "Refills on the monthly subscription date")
                  ], note: .init("「我的额度」列出剩余百分比、下次刷新时间和最近 1,000 笔用量。用完后新任务需等待刷新或使用其他可用额度。", "My Credits shows the remaining percentage, next refill and last 1,000 uses. New tasks need a refill or another eligible balance once exhausted."))),
            .init(.plan, "K3、办公、研究和编程共用积分", "K3, office, research and code share credits",
                  "K3 系列对话、Agent 与集群、深度研究、文档、表格、PPT、网站部署、Kimi Work、Claw 和 Code 共用月度积分。按实际 Token 消耗扣减，模型、上下文和工具调用会影响每次用量。",
                  "K3 chats, Agent and Swarm, Deep Research, Docs, Sheets, slides, website deployments, Kimi Work, Claw and Code use one monthly balance. Token usage varies by model, context and tool calls.",
                  "扣减规则", "Credit rules", KimiPage.credits, KimiPage.plans,
                  icon: .credits),
            .init(.plan, "PPT、深度研究与失败任务", "Slides, Deep Research and failed tasks",
                  "以中国区 Plus 的官方示例估算，一份简单 PPT 可能用掉约 1%–2% 的积分，一次深度研究约 5%–10%。实际消耗看明细。Agent 任务成功后按实际用量扣减，失败任务不扣。",
                  "Kimi’s China Plus examples estimate about 1–2% of credits for a simple slide deck and 5–10% for one Deep Research task. Check actual usage in your history. Agent tasks incur charges on success. Failed tasks do not.",
                  "任务计费", "Task charges", "https://www.kimi.com/en/help/agent/agent-quota-and-billing",
                  icon: .research),
            .init(.web, "3D Make 生成与编辑", "3D Make generation and edits",
                  "新建 3D 场景和后续编辑都会消耗会员共享额度。使用 Tripo 等插件前在输入框旁的插件面板核对可用性和单独限制。若提示会话数已满，先检查进行中的任务。",
                  "Both creating and editing 3D scenes use shared membership credits. Check the plugin panel for availability and any separate limits on tools such as Tripo. If you hit a session cap, check active tasks first.",
                  "打开 3D Make", "Open 3D Make", "https://www.kimi.com/en/make3d", "https://www.kimi.com/en/help/3d-make/3d-make-overview",
                  icon: .image),
            .init(.web, "登录设备、密钥与海外账号", "Devices, keys and international accounts",
                  "在控制台核对设备和密钥，CLI 输入 /usage 可查用量。设备停用超过 30 天会自动解绑，输入 /login 可重新连接。海外账号请使用对应站点，会员密钥与开放平台密钥分别计费。",
                  "Check devices and keys in the console or run /usage in the CLI. Inactive devices unlink after 30 days. Run /login to reconnect. Use your regional console. Membership and Open Platform keys follow different billing rules.",
                  "海外控制台", "Global console", "https://www.kimi.ai/code/console", KimiPage.globalCode, KimiPage.code, "https://www.kimi.com/en/help/kimi-code/faq",
                  icon: .devices, visual: .steps([
                      .init(.key, "核对密钥", "Check keys", "在对应地区的控制台核对已登录设备和密钥。", "Check signed-in devices and keys in your regional console."),
                      .init(.terminal, "查询用量", "View usage", "在 CLI 输入 /usage。", "Run /usage in the CLI."),
                      .init(.devices, "重新连接", "Reconnect", "设备停用超过 30 天会自动解绑，输入 /login 重新连接。", "Devices unlink after 30 days of inactivity. Run /login to reconnect.")
                  ], note: .init("会员密钥与开放平台密钥分别计费。", "Membership and Open Platform keys are billed separately.")))
        ])

        static let china = GuideSection("中国区个人套餐", "Personal plans in China", symbol: "person.crop.rectangle", [
            .init(.plan, "Free 与 Go · 文档和研究", "Free and Go · documents and research",
                  "Free 可建 2 个项目，共 500 MB。Go 含 Office 文件处理、深度研究和网站部署，支持 1 个 Agent 任务，定时和小组件任务各 6 个，20 个项目、20 GB。两档均不含 Kimi Code。",
                  "Free allows 2 projects and 500 MB. Go includes Office file processing, Deep Research and website deployment, with one active Agent task, 6 scheduled and 6 widget tasks, 20 projects and 20 GB. Neither tier includes Kimi Code.",
                  "对比套餐", "Compare plans", KimiPage.pricing, KimiPage.plans, "https://www.kimi.com/en/help/features/project",
                  chart: .init("中国区付费套餐并行 Agent 任务上限（个）", "China paid plans · concurrent Agent task limit (count)", [
                      .init("Go", "Go", 1),
                      .init("Plus", "Plus", 2),
                      .init("Pro", "Pro", 2),
                      .init("Max", "Max", 4),
                      .init("Ultra", "Ultra", 4)
                  ]),
                  icon: .file),
            .init(.plan, "Plus · 2 倍 Agent 额度", "Plus · 2× Agent credits",
                  "在 Go 基础上增加 Kimi Code、K3.1 Pro、K3 和 Agent 集群。支持 2 个 Agent 任务并行，定时和小组件任务各 10 个，20 个项目、20 GB。任务上限指可用名额，月内执行次数取决于积分消耗。",
                  "Adds Kimi Code, K3.1 Pro, K3 and Agent Swarm to Go. Supports 2 parallel Agent tasks, 10 scheduled and 10 widget tasks, 20 projects and 20 GB. These are slots. Monthly runs depend on credit use.",
                  "套餐详情", "Plan details", KimiPage.pricing, KimiPage.plans, KimiPage.code,
                  icon: .plans),
            .init(.plan, "Pro · 4 倍 Agent 额度", "Pro · 4× Agent credits",
                  "增加目标模式和专属 Kimi Claw。编程可用 K3.1 Pro 与 K3 的 100 万 Token 上下文及指定 HighSpeed 模型。支持 2 个 Agent 任务并行，定时和小组件任务各 15 个，20 个项目、20 GB。",
                  "Adds Goal Mode and a dedicated Kimi Claw. Code supports 1M-token context for K3.1 Pro and K3 and access to select HighSpeed models. Includes 2 parallel Agent tasks, 15 scheduled and 15 widget tasks, 20 projects and 20 GB.",
                  "套餐详情", "Plan details", KimiPage.pricing, KimiPage.plans, KimiPage.code,
                  icon: .code),
            .init(.plan, "Max 与 Ultra · 14 倍和 28 倍", "Max and Ultra · 14× and 28×",
                  "两档均含 Pro 功能，支持 4 个 Agent 任务并行、100 个项目和 50 GB。Max 有 14 倍 Agent 额度，定时和小组件任务各 20 个。Ultra 有 28 倍，两类任务各 25 个。",
                  "Both include Pro features, 4 parallel Agent tasks, 100 projects and 50 GB. Max offers 14× Agent credits and 20 slots each for scheduled and widget tasks. Ultra offers 28× and 25 slots each.",
                  "套餐详情", "Plan details", KimiPage.pricing, KimiPage.plans,
                  icon: .speed, visual: .table(.init("中国区档位", "China plan", "Agent 额度", "Agent credits", "定时与小组件任务", "Scheduled and widget tasks"), [
                      .init("Max", "Max", "14 倍", "14×", "两类各 20 个名额", "20 slots each"),
                      .init("Ultra", "Ultra", "28 倍", "28×", "两类各 25 个名额", "25 slots each")
                  ], note: .init("两档均含 Pro 功能，支持 4 个 Agent 任务并行、100 个项目和 50 GB 空间。", "Both include Pro features, 4 concurrent Agent tasks, 100 projects and 50 GB of storage."))),
            .init(.plan, "旧版 Andante 至 Allegro", "Legacy Andante through Allegro",
                  "旧会员可按原权益续订。Andante 起含 Code，Moderato 起可用 K3.1 Pro 和 K3，Allegretto 与 Allegro 支持这两款模型的 100 万 Token 上下文、指定高速模型和一键部署 Claw。具体积分看原套餐。",
                  "Existing memberships can renew on their original terms. Code starts at Andante, K3.1 Pro and K3 at Moderato. Allegretto and Allegro add 1M-token context for both, select high-speed models and one-click Claw deployment. Check your original credit allowance.",
                  "原订阅", "My plan", KimiPage.subscription, KimiPage.code, "https://www.kimi.com/en/help/kimi-claw/overview",
                  icon: .calendar, visual: .table(.init("旧版档位", "Legacy plan", "新增权益", "Adds", "适用范围", "Scope"), [
                      .init("Andante", "Andante", "Kimi Code", "Kimi Code", "从此档起可用编程功能", "Coding is available from this tier"),
                      .init("Moderato", "Moderato", "K3.1 Pro 和 K3", "K3.1 Pro and K3", "从此档起可用两款模型", "Both models are available from this tier"),
                      .init("Allegretto / Allegro", "Allegretto / Allegro", "100 万 Token", "1M tokens", "两款模型均支持长上下文，另含指定高速模型和一键部署 Claw", "Long context for both models, select high-speed models and one-click Claw deployment")
                  ], note: .init("旧会员可按原权益续订，具体积分以原套餐为准。", "Existing members can renew on original terms. Check your original plan for credits.")))
        ])

        static let globalPlans = GuideSection("海外个人套餐", "International personal plans", symbol: "globe", [
            .init(.plan, "海外 Plus 与 Pro · 2 个并行任务", "Global Plus and Pro · 2 parallel tasks",
                  "两档均含 Code、集群、Office 文件处理、研究与网站部署，可建 20 个项目、共 20 GB。Plus 有定时和小组件任务各 10 个。Pro 有 2 倍 Agent 积分、两类任务各 15 个，增加目标模式、专属 Claw、长上下文与高速编程模型。",
                  "Both include Code, Swarm, Office files, research, website deployment, 20 projects and 20 GB. Plus has 10 scheduled and 10 widget slots. Pro offers 2× Agent credits and 15 slots each, adding Goal Mode, dedicated Claw, longer context and high-speed coding models.",
                  "海外套餐", "Global plans", KimiPage.globalPricing, KimiPage.globalPlans, KimiPage.globalCode,
                  chart: .init("海外套餐定时任务名额（个）", "Global plans · scheduled task slots (count)", [
                      .init("Plus", "Plus", 10),
                      .init("Pro", "Pro", 15),
                      .init("Max", "Max", 20),
                      .init("Ultra", "Ultra", 25)
                  ]),
                  icon: .tools),
            .init(.plan, "海外 Max 与 Ultra · 5 倍和 10 倍", "Global Max and Ultra · 5× and 10×",
                  "两档均含 Pro 功能，支持 4 个并行 Agent 任务、100 个项目和 50 GB。Max 有 5 倍 Agent 积分，定时和小组件任务各 20 个。Ultra 有 10 倍，两类任务各 25 个。倍数以海外套餐表为准。",
                  "Both include Pro features with 4 parallel Agent tasks, 100 projects and 50 GB. Max offers 5× Agent credits and 20 slots each for scheduled and widget tasks. Ultra offers 10× and 25 slots each on the international plan table.",
                  "海外套餐", "Global plans", KimiPage.globalPricing, KimiPage.globalPlans,
                  icon: .speed, visual: .table(.init("海外档位", "Global plan", "Agent 积分", "Agent credits", "定时与小组件任务", "Scheduled and widget tasks"), [
                      .init("Max", "Max", "5 倍", "5×", "两类各 20 个名额", "20 slots each"),
                      .init("Ultra", "Ultra", "10 倍", "10×", "两类各 25 个名额", "25 slots each")
                  ], note: .init("倍数按海外套餐表计算。两档均含 Pro 功能、4 个并行 Agent 任务、100 个项目和 50 GB 空间。", "Multipliers follow the global plan table. Both include Pro features, 4 concurrent Agent tasks, 100 projects and 50 GB."))),
            .init(.web, "海外用量与旧版 Moderato 至 Vivace", "Global usage and legacy plans",
                  "在订阅页查看本地档位、月度积分和刷新日。旧版 Moderato、Allegretto、Allegro 和 Vivace 可按原条件续订，均含 Code、K3.1 Pro 和 K3。从 Allegretto 起支持 100 万 Token 上下文和指定 HighSpeed 模型。",
                  "Check the subscription page for your tier, monthly credits and reset. Legacy Moderato, Allegretto, Allegro and Vivace can renew on their original terms. All include Code, K3.1 Pro and K3. Allegretto and above offer 1M-token context and select HighSpeed models.",
                  "海外用量", "Global usage", KimiPage.globalUsage, KimiPage.globalPlans, KimiPage.globalCode,
                  icon: .globe),
            .init(.web, "海外加量包与消费上限", "International Extra Usage limits",
                  "订阅者在网页管理美元余额，单笔至少 $10，每日最多 10 笔、合计 $1,000，余额上限 $2,000。网页、扩展、桌面、移动端与 Code 共用，月消费上限默认关闭。余额不过期，会员失效后仍可使用但不能充值。",
                  "Subscribers manage the USD wallet on the web. Each top-up is at least $10, with up to 10 a day totaling up to $1,000 and a $2,000 balance cap. Web, extension, desktop, mobile and Code share it. Monthly caps default off. Funds never expire and can be spent, but not replenished, after a lapse.",
                  "海外加量包", "Global wallet", KimiPage.globalUsage, "https://www.kimi.ai/help/membership/membership-extra-usage", KimiPage.globalCode,
                  icon: .billing, visual: .table(.init("海外加量包", "Global pack", "金额", "Amount", "使用规则", "Terms"), [
                      .init("单笔充值", "Top-up", "至少 $10", "$10 minimum", "会员在网页管理美元余额", "Subscribers manage USD funds on the web"),
                      .init("每日充值", "Daily total", "最多 $1,000", "Up to $1,000", "每天最多 10 笔", "Up to 10 top-ups a day"),
                      .init("余额上限", "Balance cap", "$2,000", "$2,000", "网页、扩展、桌面、移动端与 Code 共享", "Shared by web, extension, desktop, mobile and Code")
                  ], note: .init("月消费上限默认关闭。余额不过期，会员失效后可继续使用，不能充值。", "The monthly spend cap defaults off. Funds never expire. After membership lapses you can spend them but cannot top up.")))
        ])

        static let teams = GuideSection("项目、云端与企业席位", "Projects, hosting and business seats", symbol: "person.2", [
            .init(.web, "项目文件与空间", "Project files and storage",
                  "在项目右侧「文件」底部看容量条。项目最多上传 50 个参考文件，每个不超过 100 MB，同时受套餐总空间限制。空间满后需先腾出容量，月度积分刷新不会增加存储空间。",
                  "Check the capacity bar below Files in the project sidebar. Upload up to 50 reference files per project, up to 100 MB each, within your storage allowance. A monthly credit refill does not free disk space.",
                  "项目说明", "Project limits", "https://www.kimi.com/en/help/features/project",
                  icon: .storage, visual: .table(.init("范围", "Scope", "上限", "Limit", "核对方式", "How to check"), [
                      .init("每个项目", "Per project", "50 份", "50 files", "适用于参考文件", "Reference files only"),
                      .init("单个文件", "Per file", "100 MB", "100 MB", "同时受套餐总空间限制", "Your plan’s total storage cap also applies")
                  ], note: .init("容量条在项目右侧「文件」底部。空间已满需先腾出容量，月度积分刷新不会增加空间。", "See the bar below Files in the project sidebar. Free up space when full. A monthly credit refill does not add storage."))),
            .init(.web, "Kimi Claw 云主机待机扣费", "Kimi Claw cloud standby cost",
                  "云主机闲置也会保留环境，官方估算每天约扣会员额度的 0.6%，16 时结算。停用前先备份重要文件，删除云主机后停止扣费。会员到期后云端暂停，数据保留 7 天后永久删除。",
                  "A deployed cloud host keeps its environment even when idle. Kimi estimates about 0.6% of membership credits per day, settled at 4 pm. Back up files before removing a host to stop charges. Cloud service pauses at membership expiry and data is deleted after 7 days.",
                  "查扣费", "View charges", KimiPage.subscription, "https://www.kimi.com/en/help/kimi-claw/overview",
                  icon: .cloud, visual: .table(.init("云主机状态", "Cloud host", "费用或期限", "Cost or duration", "处理方式", "What to do"), [
                      .init("待机", "Idle", "约 0.6%/天", "≈0.6% daily", "保留环境，按会员额度估算，每天 16 时结算", "Keeps the environment. Estimated share of plan credits, settled at 4 pm."),
                      .init("停用", "Deactivation", "删除后停扣", "Delete to stop", "先备份重要文件，再删除云主机", "Back up important files before deleting the host."),
                      .init("会员到期", "Membership ends", "保留 7 天", "7-day retention", "云端服务暂停，保留期后永久删除数据", "Service pauses. Data is permanently deleted after 7 days.")
                  ])),
            .init(.web, "Agent 网站托管扣费", "Agent website hosting",
                  "已发布的网站持续占用云资源。用量明细中的网站云服务费约为会员额度的 0.08%，官方未标明固定扣费频率。无需继续对外提供服务时，可在原网站选择「取消发布」停止扣费。",
                  "Published sites keep using cloud resources. Kimi cites about 0.08% of membership credits for the website cloud service entry without specifying a fixed frequency. Unpublishing the site stops those charges.",
                  "查扣费", "View charges", KimiPage.subscription, "https://www.kimi.com/en/help/membership/membership-pricing",
                  icon: .globe),
            .init(.plan, "Kimi Business 企业席位", "Kimi Business seats",
                  "年付 2 席起。受邀后在网页或桌面端切换企业空间，含 Code、Work、集群、仪表板、插件和最长 100 万 Token 对话。新席位当期领全额，按企业周期每月刷新，个人加量包不通用。移出即失去权益，企业订阅到期则冻结。",
                  "Annual plans start at 2 seats. Accept the invite and switch workspaces on web or desktop for Code, Work, Swarm, dashboards, plugins and up to 1M-token chats. New seats get the full period allowance, refreshed monthly on the company cycle. Personal packs stay separate. Removal ends access and expiry freezes benefits.",
                  "企业套餐", "Business plans", "https://www.kimi.com/membership/pricing?tab=business", "https://www.kimi.com/en/help/kimi-business/kimi-business", "https://www.kimi.ai/help/kimi-business/kimi-business", KimiPage.extra,
                  icon: .team)
        ])

        static let offers = GuideSection("赠送额度与额外消费", "Rewards and extra usage", symbol: "gift", [
            .init(.web, "邀请活动与奖品有效期", "Referral rewards and expiry",
                  "活动开放时，个人好友确认邀请并在 24 小时内首次完成订阅任务，双方可各抽 1 次。奖品按 Go 的 3、7、15 天或 1 个月、1 年折算积分。非会员在 Kimi Work 桌面端使用。本期标注 2026-12-31 到期，以「我的奖品」为准。",
                  "While available, invite a personal user who confirms and completes their first subscription task within 24 hours. Both get one draw for Go credits equivalent to 3, 7 or 15 days, one month or one year. Non-members use Kimi Work desktop. Check My Prizes for expiry, listed as Dec 31, 2026 for this campaign.",
                  "我的奖品", "My prizes", "https://www.kimi.com/activities/en/invite", "https://www.kimi.com/en/help/kimi-blackboard/moon-companion-plan", "https://www.kimi.ai/activities/invite",
                  icon: .gift, visual: .steps([
                      .init(.link, "确认邀请", "Confirm invite", "活动期间，个人好友确认邀请后，须在 24 小时内首次完成订阅任务。", "During the campaign, a friend confirms the personal invite and completes a first subscription task within 24 hours."),
                      .init(.gift, "双方抽奖", "Draw prizes", "双方各抽 1 次，奖品按 Go 的 3、7、15 天，或 1 个月、1 年折算为积分。", "Each gets one draw for Go credits worth 3, 7 or 15 days, one month or one year."),
                      .init(.calendar, "核对到期日", "Check expiry", "本期标注 2026-12-31 到期，以「我的奖品」为准。", "This campaign lists Dec 31, 2026. Confirm expiry in My Prizes.")
                  ], note: .init("非会员在 Kimi Work 桌面端使用奖品积分。", "Non-members use prize credits in Kimi Work desktop."))),
            .init(.web, "赠送次数、积分与扣减顺序", "Bonus uses and credit priority",
                  "先扣最早到期的额度。同日同刻到期时，依次扣赠送次数、赠送积分、会员或免费积分，最后扣加量包。触发短时限额时，已开启的加量包也可能直接接替。",
                  "The earliest expiry goes first. For equal expiry times, bonus uses precede bonus credits, then membership or free credits, then Extra Usage. An enabled pack can also cover a short-term rate limit.",
                  "额度明细", "Credit history", KimiPage.subscription, KimiPage.extra,
                  icon: .time),
            .init(.web, "加量包余额与每月消费上限", "Extra Usage balance and monthly cap",
                  "个人会员在网页版开启后，5 小时或月度额度用完可自动按量扣费。网页和 Code 共享余额，CLI 可用 /usage 查询。默认无月上限，可在加量包设置中限制消费，达到后当月暂停。关闭开关保留余额。",
                  "Personal subscribers can enable Extra Usage on the web. Hitting either limit can trigger automatic charges to the shared web and Code balance. Check /usage in the CLI. There is no default monthly cap. Set one to pause spending when reached. Turning the feature off preserves funds.",
                  "加量包设置", "Pack settings", KimiPage.subscription, KimiPage.extra, KimiPage.code,
                  icon: .settings),
            .init(.plan, "中国区加量包叠加与到期", "China pack top-ups and validity",
                  "中国区每笔至少 ¥25，每日最多 10 笔、合计 ¥3,000，余额上限 ¥10,000。多次充值可累加，余额长期有效，会员到期后仍可用，续订后才能再次充值。每次费用随输入、输出和缓存命中率变化。",
                  "In China, top-ups start at ¥25 with up to 10 per day totaling up to ¥3,000. The balance cap is ¥10,000. Funds stack and do not expire. A lapsed member can spend the balance but must renew to top up. Cost depends on input, output and cache hits.",
                  "充值规则", "Top-up rules", KimiPage.extra, KimiPage.code,
                  icon: .credits, visual: .table(.init("中国区加量包", "China pack", "金额", "Amount", "使用规则", "Terms"), [
                      .init("单笔充值", "Top-up", "至少 ¥25", "¥25 minimum", "多次充值可叠加", "Top-ups stack"),
                      .init("每日充值", "Daily total", "最多 ¥3,000", "Up to ¥3,000", "每天最多 10 笔", "Up to 10 top-ups a day"),
                      .init("余额上限", "Balance cap", "¥10,000", "¥10,000", "长期有效，会员到期可用，续订后才能充值", "No expiry. Spend after a lapse, renew to top up.")
                  ], note: .init("每次费用取决于输入、输出和缓存命中率。", "Cost varies by input, output and cache hit rate.")))
        ])

        static let api = GuideSection("Kimi API 开放平台", "Kimi Open Platform API", symbol: "chevron.left.forwardslash.chevron.right", [
            .init(.web, "中国区 API 余额与首充券", "China API balance and first top-up voucher",
                  "开放平台密钥按量扣 API 余额。中国区认证后首次充值可领取 ¥15 代金券，适用 K3.1 Pro、K3，不含 K3.1 Pro Highspeed。有效期看券面，代金券不计入累计充值等级。",
                  "Open Platform keys draw from a metered API balance. Verified users in China can claim a ¥15 voucher after their first top-up for K3.1 Pro and K3, excluding K3.1 Pro Highspeed. Check voucher expiry in the console. Vouchers do not increase your top-up tier.",
                  "国内控制台", "China console", "https://platform.kimi.com/console/", KimiPage.platform, "https://platform.kimi.com/docs/pricing/limits",
                  icon: .gift, visual: .steps([
                      .init(.security, "完成认证", "Verify account", "在中国区开放平台完成认证。", "Verify your account on the China Open Platform."),
                      .init(.gift, "首充领券", "Claim voucher", "认证后首次充值可领 ¥15 代金券，有效期看券面。", "Claim a ¥15 voucher after the first verified top-up. Check the voucher for expiry."),
                      .init(.code, "核对模型", "Check model", "适用 K3.1 Pro 和 K3，不含 K3.1 Pro Highspeed。", "Valid for K3.1 Pro and K3, excluding K3.1 Pro Highspeed.")
                  ], note: .init("平台密钥按量扣 API 余额，代金券不计入累计充值等级。", "Platform keys draw from metered API funds. Vouchers do not count toward top-up tiers."))),
            .init(.web, "海外 API 余额与项目预算", "Global API balance and project budgets",
                  "在对应地区的开放平台按账户查余额和账单。API 按模型、输入、输出和缓存分别计费。可在项目设置中设每日预算，到达后该项目停止接受请求，结算延迟可能使限制约 10 分钟后才生效。",
                  "Check balances and invoices in the regional API console. Rates vary by model, input, output and cache use. Set a daily budget in project settings to block further requests for that project once reached. Metering can delay enforcement by about 10 minutes.",
                  "海外控制台", "Global console", "https://platform.kimi.ai/console/", "https://platform.kimi.ai/docs/guide/account-and-payments", KimiPage.platform,
                  icon: .billing),
            .init(.plan, "API 并发、Token 与联网搜索", "API concurrency, tokens and search",
                  "累计充值决定并发、每分钟请求数、每分钟和每日 Token 限额。普通与专业搜索各按每秒请求数独立限速，与对话限额分开。超限返回 429，可按响应中的恢复时间稍后重试。",
                  "Cumulative top-ups set concurrent requests, requests per minute, and tokens per minute and per day. Standard and Pro search each have separate per-second limits, independent of chat. If rate-limited, check the 429 response for reset timing.",
                  "限速表", "Rate table", "https://platform.kimi.com/docs/pricing/limits", "https://platform.kimi.ai/docs/pricing/limits",
                  icon: .speed, visual: .table(.init("类别", "Category", "计量单位", "Measure", "限速规则", "Rate limits"), [
                      .init("对话请求", "Chat requests", "并发、请求/分", "Concurrency, RPM", "按累计充值等级限制", "Based on cumulative top-ups"),
                      .init("对话 Token", "Chat tokens", "每分钟、每日", "Per minute and day", "按累计充值等级限制", "Based on cumulative top-ups"),
                      .init("联网搜索", "Web search", "请求/秒", "Requests/sec", "普通和专业搜索各自限速，独立于对话", "Standard and Pro search have separate limits independent of chat")
                  ], note: .init("超限返回 429，按响应中的恢复时间重试。", "If rate-limited, retry at the reset time in the 429 response.")))
        ])
    }
}
