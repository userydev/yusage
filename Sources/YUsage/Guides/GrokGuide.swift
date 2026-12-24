private enum GrokPage {
    static let usage = "https://grok.com/dashboard"
    static let billing = "https://grok.com/dashboard/billing"
    static let pricing = "https://grok.com/pricing"
    static let plans = "https://grok.com/help/account-and-billing/pricing"
    static let limits = "https://grok.com/help/models-and-usage/usage-limits"
    static let weekly = "https://docs.grok.com/x-subscription/usage-limits"
    static let prepaid = "https://docs.grok.com/x-subscription/prepaid-balance"
    static let legacy = "https://docs.grok.com/build/agents-window/account/pricing/legacy-cursor-plans"
    static let team = "https://docs.grok.com/build/agents-window/account/teams/pricing"
    static let bot = "https://docs.grok.com/grok-bot/faq"
    static let referral = "https://grok.com/help/account-and-billing/referral-program"
    static let api = "https://docs.grok.com/console/billing"
    static let cursorUsage = "https://cursor.com/dashboard/usage"
    static let cursorSpend = "https://cursor.com/dashboard/spending"
    static let cursorBilling = "https://cursor.com/dashboard/billing"
}

extension UsageGuide {
    static let grok: [GuideSection] = [
        Grok.usage, Grok.plans, Grok.offers, Grok.cursorPlans,
        Grok.tools, Grok.legacy, Grok.api
    ]

    static let grokCategories: [GuideCategory] = [
        .init("Grok 统一订阅", "Grok plans", "X 会员、周额度、团队席位", "X perks, weekly limits, teams",
              highlights: [
                  .init("每周重置", "Weekly reset", "付费席位的共享额度", "Shared quota per paid seat"),
                  .init("Premium 起", "From Premium", "含视频、Bot 和云端 Agent", "Video, Bot and Cloud Agents"),
                  .init("另行收费", "Billed extra", "第三方模型用量", "Third-party model usage")
              ],
              icon: "stars", Grok.plans),
        .init("Cursor 旧订阅", "Cursor plans", "月度余量、请求明细、账单", "Legacy usage and billing",
              highlights: [
                  .init("2 类月额度", "2 pools", "Pro 起自有与第三方模型", "Monthly model pools from Pro"),
                  .init("不限次", "Unlimited", "Pro 起的 Tab 补全", "Tab completion from Pro"),
                  .init("5 倍", "5×", "团队 Premium 对比标准席", "Teams Premium vs Standard")
              ],
              icon: "notes", Grok.usage, Grok.cursorPlans),
        .init("Grok 消费与赠金", "Grok credits", "预付费、邀请奖励、试用", "Top-ups, referrals, trials",
              highlights: [
                  .init("365 天", "365 days", "每笔充值有效期", "Validity of each top-up"),
                  .init("2 周", "2 weeks", "受邀好友的 Bot 试用期", "Bot trial for invited friends"),
                  .init("6 个月", "6 months", "邀请奖励重置卡有效期", "Referral reset validity")
              ],
              icon: "gift", Grok.offers),
        .init("Cursor 云端工具", "Cursor cloud tools", "自动化、Bugbot、代码托管", "Automations, Bugbot, Origin",
              highlights: [
                  .init("共享额度", "Shared pool", "云端、编辑器与 CLI", "Cloud Agents, editor and CLI"),
                  .init("按云端计费", "Cloud rates", "Bugbot 自动修复", "Bugbot Autofix"),
                  .init("按模型计费", "API rates", "每次自动化任务", "Per automation run")
              ],
              icon: "cloud", Grok.tools),
        .init("Grok 旧版权益", "Legacy Grok", "SuperGrok、Bot 账号关联", "SuperGrok, Bot linking",
              highlights: [
                  .init("$5 起", "From $5", "SuperGrok 网页充值", "SuperGrok web top-ups"),
                  .init("通常 1 年", "Usually 1 yr", "额外积分有效期", "Extra credit validity"),
                  .init("按较高档", "Higher tier", "关联后 Bot 周额度", "Linked Bot weekly allowance")
              ],
              icon: "coupon", Grok.legacy),
        .init("Grok API", "Grok API", "团队账单、充值、速率等级", "Billing, top-ups, rate limits",
              highlights: [
                  .init("$5 起", "From $5", "每笔自动充值", "Per auto top-up"),
                  .init("最多 5 次", "Up to 5", "每 24 小时自动充值", "Auto top-ups per 24 hours"),
                  .init("$0", "$0", "默认后付费月上限", "Default monthly invoice cap")
              ],
              icon: "terminal", Grok.api)
    ]

    private enum Grok {
        static let usage = GuideSection("Grok Build 与 Cursor 的用量", "Grok Build and Cursor usage", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "当前订阅与重置时间", "Current plan usage and reset",
                  "YUsage 只展示 Grok CLI 当前账号返回的周期。统一订阅在 Grok 的 Usage 下核对周额度，终端和桌面端编程用量都记在 Cursor 名下。仍用旧套餐时，去 Cursor 查看月度明细。",
                  "YUsage shows the period reported for the current Grok CLI account. For a unified plan, check Usage in Grok for the weekly allowance. Both terminal and desktop coding appear under Cursor. Legacy customers can check monthly details in Cursor.",
                  "Grok 用量", "Grok usage", GrokPage.usage, GrokPage.weekly, GrokPage.limits,
                  icon: .quota),
            .init(.grokSpend, "按量付费状态与已用金额", "Pay-as-you-go status and spend",
                  "CLI 如有返回，这里列出付费模式或已用美元金额。统一订阅请在 Billing 核对预付余额和月上限，旧套餐在 Cursor 的 Spending 看后付账单。已消费金额与可用余额分开看。",
                  "The CLI may report a payment mode or US dollars spent. Check Billing for unified prepaid credit and the monthly cap, or Cursor Spending for legacy on-demand charges. The amount spent and the available balance are separate figures.",
                  "Grok 账单", "Grok billing", GrokPage.billing, "https://grok.com/help/account-and-billing/overages", GrokPage.cursorSpend,
                  icon: .billing),
            .init(.web, "Cursor 请求明细与月度余量", "Cursor requests and monthly balance",
                  "原 Cursor 账号在 Usage 逐项核对日期、模型与用量，在 Spending 看自有模型和第三方模型的剩余额度。两类按账单周期每月重置，余量不结转。不要与统一订阅的周额度相加。",
                  "For a legacy Cursor account, review requests by date and model under Usage. Spending shows remaining first-party and third-party allowances. Both reset on the monthly billing cycle with no carryover. Keep these separate from the unified weekly allowance.",
                  "Cursor 用量", "Cursor usage", GrokPage.cursorUsage, GrokPage.cursorSpend, GrokPage.limits,
                  icon: .activity, visual: .steps([
                      .init(.activity, "核对请求", "Review requests", "用旧版 Cursor 账号在 Usage 按日期、模型逐项查看用量。", "Open Usage on the legacy Cursor account to check requests by date and model."),
                      .init(.credits, "查看余量", "Check balances", "在 Spending 分别查看自有模型和第三方模型的剩余额度。", "Check Spending for remaining first-party and third-party allowances.")
                  ], note: .init("两类额度都按月度账期重置，余量不结转。请勿与统一订阅的周额度相加。", "Both reset on the monthly billing cycle with no rollover. Keep them separate from the unified weekly pool.")))
        ])

        static let plans = GuideSection("Grok · The X Subscription", "Grok · The X Subscription", symbol: "person.crop.rectangle", [
            .init(.plan, "Free 与 Plus · 基础额度", "Free and Plus · base allowance",
                  "Free 可限量使用聊天、图片、Agent 与 Tab 补全。Plus 有每周基础额度，含聊天、语音、图片和编程。编程使用 Grok 或 Composer，固定中等推理、标准速度。两档都不含视频、Bot、云端 Agent 或第三方模型。",
                  "Free includes limited chat, images, Agent and Tab. Plus adds the base weekly pool for chat, voice, images and coding, with Grok or Composer at medium effort and standard speed in Build. Neither tier includes video, Bot, Cloud Agents or third-party models.",
                  "对比套餐", "Compare plans", GrokPage.pricing, GrokPage.plans, "https://docs.grok.com/build/agents-window/models-and-pricing",
                  icon: .plans, visual: .table(.init("档位", "Plan", "额度", "Allowance", "涵盖功能", "Included features"), [
                      .init("Free", "Free", "限量使用", "Limited use", "聊天、图片、Agent 和 Tab 补全", "Chat, images, Agent and Tab completion"),
                      .init("Plus", "Plus", "基础周额度", "Base weekly pool", "聊天、语音、图片和编程。编程限 Grok 或 Composer，中等推理、标准速度", "Chat, voice, images and coding. Build uses Grok or Composer at medium effort and standard speed.")
                  ], note: .init("两档均不含视频、Bot、云端 Agent 和第三方模型。", "Neither plan includes video, Bot, Cloud Agents or third-party models."))),
            .init(.plan, "Premium、Super、Ultra · 4、15、50 倍", "Premium, Super, Ultra · 4×, 15×, 50×",
                  "周额度分别是 Plus 的 4、15、50 倍。Premium 起含视频、Grok Bot、Auto、云端 Agent、自动化、Bugbot 和代码托管。Super 增加高峰优先与新功能抢先体验，Ultra 可最早体验新品。第三方模型另收费。",
                  "Weekly usage is 4×, 15× or 50× Plus respectively. Premium adds video, Grok Bot, Auto, Cloud Agents, Automations, Bugbot and code hosting. Super adds priority at peak times and early feature access. Ultra gets the earliest releases. Third-party models cost extra.",
                  "套餐明细", "Plan details", GrokPage.pricing, GrokPage.plans,
                  chart: .init("每周额度（相对 Plus 的倍数）", "Weekly quota (× Plus)", [
                      .init("Plus", "Plus", 1),
                      .init("Premium", "Premium", 4),
                      .init("Super", "Super", 15),
                      .init("Ultra", "Ultra", 50)
                  ]),
                  icon: .speed),
            .init(.web, "聊天、视频、Bot 与编程共享周额度", "Weekly pool for chat, video, Bot and Build",
                  "同一付费席位上的 Grok 应用、Bot、编辑器、终端和云端 Agent 共用周额度，按功能和模型消耗，长编程任务和视频通常更费额度。每周恢复，未用部分清零。用完后可扣预付余额，否则等下一次恢复。",
                  "Eligible Grok apps, Bot, editor, terminal and Cloud Agents draw on one weekly pool per paid seat. Video and long coding jobs usually cost more than chats. Unused usage expires at reset. Continued use needs prepaid credit or the next refill.",
                  "按产品查看", "By product", GrokPage.usage, GrokPage.limits, GrokPage.bot,
                  icon: .calendar),
            .init(.web, "X 会员权益与账号关联", "X benefits and account linking",
                  "关联个人 X 账号后，Plus 可获得认证标记、创作者工具、分析和更少广告，Premium 起享 X Premium+ 权益。团队成员需各自关联。已有付费订阅可选择合并，合并会换套餐且不可撤销，请先核对原订阅和应用商店续费。",
                  "Link a personal X account for Plus benefits such as a checkmark, creator tools, analytics and fewer ads. Premium and above include X Premium+. Each team member links separately. Combining existing subscriptions is optional and permanent. Check existing plans and app-store renewals first.",
                  "关联说明", "Linking guide", "https://docs.grok.com/x-subscription/x-premium", "https://docs.grok.com/x-subscription/overview", GrokPage.pricing,
                  icon: .link),
            .init(.plan, "Teams 席位与 Enterprise 共享额度", "Teams seats and Enterprise pooling",
                  "Teams 可混用 Premium、Super、Ultra。每席按同档个人周额度独立使用，不可互转，额外消费共用团队预付款。免费席位用自己的个人或免费额度。管理员可设全队及个人上限。Enterprise 可按合同共享用量。",
                  "Teams can mix Premium, Super and Ultra seats. Each gets its own matching weekly allowance. Extra usage draws from team prepaid funds. Free seats use personal or free allowances. Admins can cap team and individual spending. Enterprise pooling depends on the contract.",
                  "团队用量", "Team usage", GrokPage.usage, GrokPage.team, GrokPage.weekly,
                  icon: .team, visual: .table(.init("席位", "Seat", "额度归属", "Allowance", "使用规则", "Terms"), [
                      .init("Teams 付费席", "Paid Teams", "每席独立", "Per seat", "Premium、Super、Ultra 可混用，各按同档个人周额度，不可互转", "Mix Premium, Super and Ultra. Each gets the matching individual weekly pool, with no transfers."),
                      .init("免费席", "Free seat", "个人或免费额度", "Personal or free", "使用成员自己的额度", "Uses the member’s own allowance"),
                      .init("Enterprise", "Enterprise", "按合同共享", "By contract", "是否共享取决于合同", "Pooling depends on the contract")
                  ], note: .init("Teams 额外消费共用团队预付款，管理员可设团队和个人上限。", "Teams extra usage draws on shared prepaid funds. Admins can cap team and individual spend.")))
        ])

        static let offers = GuideSection("Grok · 额外消费与赠送", "Grok · extra usage and grants", symbol: "gift", [
            .init(.web, "预付余额、自动充值与月上限", "Prepaid balance, auto top-up and cap",
                  "每笔充值有效 365 天，周重置不清空。自动充值默认关闭，开启后低于阈值会扣款。月上限按额外用量消费计算，充值金额不计入。即使有余额，达到上限后也要等下月或调整限额。",
                  "Each top-up lasts 365 days across weekly resets. Optional Auto Top-up charges the saved payment method below a threshold. The monthly cap tracks extra usage, excluding purchases of credit. At the cap, paid usage pauses until next month or a cap change, even with credit left.",
                  "余额与上限", "Balance and cap", GrokPage.billing, GrokPage.prepaid, GrokPage.limits,
                  icon: .credits, visual: .table(.init("项目", "Item", "规则", "Rule", "使用条件", "Terms"), [
                      .init("预付余额", "Prepaid funds", "365 天有效", "365 days", "每笔充值单独计算，周重置不清空", "Each top-up lasts across weekly resets"),
                      .init("自动充值", "Auto top-up", "默认关闭", "Off by default", "开启后，低于余额阈值会扣款", "When enabled, charges the saved payment method below the threshold"),
                      .init("月上限", "Monthly cap", "只计额外消费", "Extra usage only", "充值金额不计入。达限后即使有余额也需等下月或调整上限", "Top-ups do not count. At the cap, wait for next month or adjust it, even with funds left.")
                  ])),
            .init(.plan, "第三方模型、Auto 与子任务", "Third-party models, Auto and subagents",
                  "Premium 起选 GPT 或 Claude 等第三方模型，从首次请求就按 API 标价扣预付款。Auto 的 Cost 模式按自有模型计费。团队的 Balance、Intelligence 模式和指定第三方模型的子任务可能另扣费，即使周额度还没用完。",
                  "On Premium and above, third-party models such as GPT or Claude use prepaid credit at API list price from the first request. Auto in Cost mode counts as first-party use. Team Balance or Intelligence routing and named third-party subagents may cost extra even with weekly usage left.",
                  "计费规则", "Model charges", GrokPage.limits, GrokPage.weekly,
                  icon: .bot),
            .init(.plan, "自带密钥与团队 Token 附加费", "Your own key and team token fees",
                  "支持自带密钥的个人套餐由模型商直接收费，不扣套餐额度。Teams 和 Enterprise 使用适用的第三方模型时另收每百万 Token $0.25，自带密钥也适用。所有价格档的缓存读取都低于每百万 $0.10 的第三方模型可豁免。",
                  "On eligible personal plans your provider bills requests made with your key, without drawing down included usage. Teams and Enterprise pay an extra $0.25 per million tokens for eligible third-party models, even with their own key. Models with cache reads under $0.10 per million at every tier are exempt.",
                  "密钥规则", "Key billing", GrokPage.limits, GrokPage.team,
                  icon: .key),
            .init(.web, "活动赠金与到期日", "Promotional grants and expiry",
                  "在 Billing & invoices 的 Credit grants 查看每笔赠金和到期日。赠金与自购余额分列，按活动范围自动抵扣符合条件的 Grok、Grok Build 或 Grok Bot 用量。",
                  "Check Credit grants under Billing & invoices for each award and its expiry. Promotional funds are listed separately from purchased credits and apply automatically to eligible Grok, Grok Build or Grok Bot usage under each offer.",
                  "我的赠金", "My grants", GrokPage.billing, GrokPage.prepaid,
                  icon: .gift),
            .init(.web, "Grok Bot 邀请奖励与重置卡", "Grok Bot referrals and usage resets",
                  "美国计费、官网购买个人 Premium 及以上满 7 天后，部分账号可在 Referrals 邀请。好友试用 2 周，首次付款 7 天后邀请人获 1 次重置，有效 6 个月，退款或争议会撤销。可用时在 Usage resets 查看。",
                  "Some US-billed individual Premium or higher accounts get Referrals 7 days after web checkout. Friends get two weeks free. A reset valid for 6 months appears 7 days after their first payment, subject to reversal for refunds or disputes. Check Usage resets as it rolls out.",
                  "邀请与重置", "Referrals", GrokPage.usage, GrokPage.referral,
                  icon: .team, visual: .steps([
                      .init(.link, "核对资格", "Check eligibility", "美国计费的个人 Premium 或更高档，官网购买满 7 天后部分账号可在 Referrals 邀请。", "Some US-billed individual Premium or higher accounts get Referrals 7 days after web checkout."),
                      .init(.gift, "好友试用", "Friend’s trial", "受邀好友可免费试用 2 周。", "Invited friends get a two-week free trial."),
                      .init(.calendar, "查看重置卡", "Find your reset", "好友首次付款 7 天后，邀请人可在 Usage resets 查收 1 次重置，6 个月内有效。", "Check Usage resets 7 days after their first payment for one reset valid for 6 months.")
                  ], note: .init("退款或付款争议会撤销奖励。", "Refunds or payment disputes revoke the reward."))),
            .init(.web, "Grok Bot 试用额度", "Grok Bot trial credit",
                  "看到 Start trial 的账号可在 7 天窗口内按任务步骤与 Token 消耗试用额度，用尽即止。此类试用不自动转付费，提前取消会失去余量且不能重开。iOS 的 App Store 试用另有续费规则，未取消可能扣费。",
                  "If offered, Start trial gives a 7-day window and a credit budget metered by steps and tokens. It ends when exhausted and does not convert to paid. Cancelling forfeits unused credit and prevents restarting. Separate iOS App Store trials may renew for a fee.",
                  "试用说明", "Trial terms", GrokPage.bot,
                  icon: .time),
            .init(.web, "学生、教师与科研额度", "Student and research credits",
                  "原学生折扣已停止新申请，已领取的优惠延续至本期结束，之后按常规价格续费。本科生可在校园或线上活动查找优惠，研究生、科研人员和教师可通过官方说明中的表单申请额度。",
                  "The former student discount is closed to new applicants. Existing discounts last through the current term, then regular pricing applies. Undergraduates can check campus and online offers. Graduate students, researchers and educators can request credits through the linked form.",
                  "申请说明", "Eligibility", "https://grok.com/help/account-and-billing/student-discount",
                  icon: .school),
            .init(.web, "创业团队跨产品赠金", "Startup credits across products",
                  "Grok for Startups 审核通过后可获赠金，Grok、Build、Bot 和 Grok API 共用这笔额度。后续额度需符合项目条件，金额与到期日按获批通知核对。",
                  "Approved Grok for Startups applicants receive a shared grant across Grok, Build, Bot and the Grok API. Further credits depend on program eligibility. Check the award for the amount and expiry.",
                  "项目申请", "Startup program", "https://grok.com/startups",
                  icon: .gift)
        ])

        static let cursorPlans = GuideSection("Cursor · 旧订阅与账单", "Cursor · legacy subscriptions and billing", symbol: "creditcard", [
            .init(.plan, "Hobby 与印度 Start", "Hobby and India Start",
                  "Hobby 限量提供 Agent、Chat 和 Tab。印度 Start 含自有模型月额度、云端 Agent、插件、MCP 与技能，使用标准速度。两者均无第三方模型额度。Start 不支持按量追加、Bugbot、Auto 或自动化。",
                  "Hobby offers limited Agent, Chat and Tab. India’s Start adds monthly first-party usage at standard speed, Cloud Agents, plugins, MCP and skills. Neither includes third-party usage. Start excludes on-demand spend, Bugbot, Auto and Automations.",
                  "旧版套餐", "Legacy plans", GrokPage.legacy,
                  icon: .plans),
            .init(.plan, "Pro、Pro+、Ultra · 两类月度额度", "Pro, Pro+, Ultra · two monthly pools",
                  "每档都有 Grok 和 Composer 的自有模型额度，另有按供应商 API 单价扣减的 Other Models 额度。Pro+ 和 Ultra 两类都比 Pro 高，具体余量看 Spending。均含不限次 Tab、Bugbot、云端 Agent、自动化、Origin 和 SDK。",
                  "All three include Grok and Composer usage plus an Other Models pool charged at provider API rates. Pro+ and Ultra raise both allowances above Pro. Check Spending for your amounts. All include unlimited Tab, Bugbot, Cloud Agents, Automations, Origin and SDK access.",
                  "分项余额", "Allowances", GrokPage.cursorSpend, GrokPage.legacy,
                  icon: .credits),
            .init(.plan, "旧版 Teams · Standard 与 Premium", "Legacy Teams · Standard and Premium",
                  "Standard 每席有两类月度额度，Premium 为 Standard 的 5 倍。成员按团队账期同时重置，不可互转。旧版免费管理席位无付费用量。团队按量付费默认开启，管理员可关闭或设团队上限。",
                  "Standard includes two monthly pools per seat. Premium offers 5× Standard. Allowances reset together on the team billing cycle and cannot be transferred. Unpaid Admin seats have no paid allowance. On-demand billing defaults on. Admins can disable or cap it.",
                  "团队消费", "Team spend", GrokPage.cursorSpend, GrokPage.team, GrokPage.legacy,
                  icon: .team, visual: .table(.init("旧版席位", "Legacy seat", "每席月额度", "Monthly allowance", "规则", "Terms"), [
                      .init("Standard", "Standard", "两类额度", "Two pools", "按团队账期一起重置，成员间不可转让", "Resets on the team cycle, with no transfers"),
                      .init("Premium", "Premium", "Standard 的 5 倍", "5× Standard", "与 Standard 同步重置，成员间不可转让", "Resets with Standard, with no transfers"),
                      .init("免费管理席", "Free Admin", "无付费额度", "None paid", "仅限旧版免费管理席位", "Applies to unpaid legacy admin seats")
                  ], note: .init("旧版团队默认开启按量付费，管理员可关闭或设置团队上限。", "Legacy Teams enables on-demand billing by default. Admins can disable it or cap team spend."))),
            .init(.web, "旧版按量付费与发票", "Legacy on-demand charges and invoices",
                  "个人 Pro、Pro+ 和 Ultra 需主动开启按量付费，可设月上限。对应额度用完后，开启则按模型费率月末结算，未开启则等恢复。Billing & Invoices 可分别核对订阅费、额外消费和付款方式。",
                  "Pro, Pro+ and Ultra users must opt in to on-demand charges and can set a monthly cap. Exhausted pools then switch to metered billing in arrears. Otherwise wait for a refill. Review subscription fees, extra charges and payment methods under Billing & Invoices.",
                  "Cursor 账单", "Cursor billing", GrokPage.cursorBilling, GrokPage.legacy, "https://grok.com/help/account-and-billing/overages",
                  icon: .billing),
            .init(.plan, "早期按请求计数的套餐", "Older request-based plans",
                  "如账单仍按请求计数，每张许可有月请求数。此类套餐的超额按量使用和 Max Mode 按 API 价格加收 20%。云端 Agent 以 Max Mode 运行，折算扣减请求数，续订时按官方迁移规则核对。",
                  "On request-based plans each license has a monthly request count. On-demand usage and Max Mode cost API rates plus 20%. Cloud Agents run in Max Mode and use request equivalents. Check migration terms at renewal.",
                  "旧版规则", "Request rules", "https://docs.grok.com/build/agents-window/account/pricing/request-based-legacy", "https://grok.com/help/ai-features/cloud-agents",
                  icon: .quota),
            .init(.web, "旧版推荐赠金", "Existing referral credits",
                  "原 Grok Build 推荐计划已结束，旧链接不再发奖。已到账的推荐赠金仍可抵扣符合条件的账款，在 Cursor 的 Billing 核对记录。Grok Bot 的新邀请奖励另算。",
                  "The former Grok Build referral program has closed. Old links no longer grant rewards. Existing credits still apply to eligible charges. Review billing history in Cursor. The newer Grok Bot referral offer is separate.",
                  "账单记录", "Billing history", GrokPage.cursorBilling, GrokPage.referral,
                  icon: .gift)
        ])

        static let tools = GuideSection("Cursor · 云端工具", "Cursor · cloud tools", symbol: "cloud", [
            .init(.web, "Cloud Agents 与应用托管", "Cloud Agents and app hosting",
                  "在支持的套餐中连接代码仓库并配置云环境。云端 Agent 与编辑器、CLI 按所选模型共用额度，较大上下文可能增加费用。网页版附件每份文档或图片上限 4 MB，视频 15 MB。应用托管可在 Apps 中查发布状态和访问权限。",
                  "On eligible plans, connect a repository and configure a cloud environment. Cloud Agents draw on editor and CLI usage at model rates. Larger contexts can cost more. Web uploads allow 4 MB per document or image and 15 MB per video. Check hosted apps and access under Apps.",
                  "云端设置", "Cloud settings", "https://cursor.com/dashboard/cloud-agents", "https://grok.com/help/ai-features/cloud-agents", "https://docs.grok.com/build/agents-window/cloud-agent/apps",
                  chart: .init("网页版单个附件上限（MB）", "File size limit per web upload (MB)", [
                      .init("文档或图片", "Doc or image", 4),
                      .init("视频", "Video", 15)
                  ]),
                  icon: .cloud),
            .init(.web, "Automations 自动化任务扣费", "Automations and billing",
                  "定时或事件触发的自动化每次都会创建云端 Agent 任务，按所选模型的 API 价格计算。团队内可查看 Share → Run as，Me 计入个人，Service account 计入团队。只有管理员可选团队服务账号。",
                  "Each scheduled or event-triggered automation starts a Cloud Agent run at the selected model’s API rate. For teams, check Share → Run as. Me bills the individual and Service account bills the team. Only admins can select that service account.",
                  "自动化任务", "Automations", "https://cursor.com/automations", "https://grok.com/help/ai-features/automations",
                  icon: .tools, visual: .table(.init("Run as", "Run as", "计费对象", "Billed to", "权限", "Access"), [
                      .init("Me", "Me", "个人", "Individual", "团队中在 Share → Run as 核对", "Check Share → Run as in the team"),
                      .init("Service account", "Service account", "团队", "Team", "仅管理员可选团队服务账号", "Only admins can select the team service account")
                  ], note: .init("每次定时或事件触发均会启动云端 Agent 任务，按所选模型的 API 价格计费。", "Each scheduled or event-triggered automation starts a Cloud Agent run at the selected model’s API rate."))),
            .init(.web, "Bugbot 代码审查与自动修复", "Bugbot review and Autofix",
                  "启用仓库审查的个人或团队承担费用，规则学习也消耗用量。个人套餐内用量用完后可扣预付款或旧版按量额度。团队版可直接扣团队预付款或旧版按量费用。Autofix 按云端 Agent 计费。",
                  "The account enabling repository reviews pays for reviews and rule learning. After included individual usage, reviews can draw on prepaid credit or legacy on-demand spend. Teams can be charged directly against these balances. Autofix uses Cloud Agent pricing.",
                  "审查设置", "Integrations", "https://cursor.com/dashboard/integrations", "https://docs.grok.com/build/agents-window/bugbot", "https://grok.com/help/account-and-billing/bugbot-usage-based-billing",
                  icon: .code, visual: .table(.init("项目", "Item", "付费方或费率", "Payer or rate", "扣费规则", "Billing rules"), [
                      .init("个人审查", "Individual review", "个人", "Individual", "套餐额度用完后，可扣预付款或旧版按量额度", "After included usage, reviews may draw on prepaid credit or legacy on-demand spend"),
                      .init("团队审查", "Team review", "团队", "Team", "可直接扣团队预付款或旧版按量费用", "May charge team prepaid funds or legacy on-demand spend directly"),
                      .init("Autofix", "Autofix", "云端 Agent 费率", "Cloud Agent rate", "用于自动修复", "Applies to automatic fixes")
                  ], note: .init("由启用仓库审查的个人或团队付费，规则学习也消耗用量。", "The person or team enabling reviews pays for the reviews and rule learning."))),
            .init(.plan, "旧版 Bugbot 审查席位", "Legacy Bugbot seats",
                  "旧版每人每月的附赠审查用完后暂停至下一账期。旧付费团队许可按当月收到审查的 PR 作者分配，按每许可每月 200 个 PR 合并计算保护上限。已改为按量计费的账号按新版规则查看。",
                  "Legacy included reviews pause at each user’s monthly cap. Older paid team licenses were assigned to authors of reviewed PRs each month, with a pooled safeguard of 200 PRs per license per month. Metered accounts follow current pricing.",
                  "席位规则", "Seat rules", "https://docs.grok.com/build/agents-window/bugbot/legacy-pricing",
                  icon: .team),
            .init(.web, "Origin 代码托管", "Origin code hosting",
                  "Premium 及以上和符合条件的旧套餐可在 Origin 存储仓库。团队首次使用需领取代码库名称并由管理员授权，管理员也可停用。可通过标准 Git 与其他编程客户端协作，具体权限按工作区核对。",
                  "Premium and above and eligible legacy plans include repository hosting. Teams first claim a codebase name. Admins grant repository access and can disable Origin. Other coding clients can use standard Git with the workspace’s permissions.",
                  "打开 Origin", "Open Origin", "https://cursor.com/codebase", "https://docs.grok.com/build/agents-window/origin",
                  icon: .storage)
        ])

        static let legacy = GuideSection("旧版 Grok 权益", "Legacy Grok benefits", symbol: "bolt", [
            .init(.web, "SuperGrok 周额度与额外积分", "SuperGrok weekly usage and credits",
                  "在 Grok 的设置 → 用量查看聊天、语音、图像、视频等消耗。付费周额度用尽后，免费聊天和语音按各自周期恢复。网页额外积分从 $5 起购，通常一年有效，可开启自动充值。旧版 Bot 用量另查。",
                  "Open Settings → Usage in Grok for chat, voice, images and video. When the paid weekly pool runs out, free chat and voice still refresh independently. Web top-ups start at $5, usually expire after a year and support auto top-up. Check legacy Bot usage separately.",
                  "Grok 应用", "Open Grok", "https://grok.com/", "https://docs.grok.com/grok/faq",
                  icon: .chat),
            .init(.web, "旧版 Grok Bot 关联与叠加", "Legacy Grok Bot linking and limits",
                  "旧版 Pro、Pro+、Ultra 的 Bot 周额度分别对应 SuperGrok、SuperGrok Plus 和 Heavy，X Premium+ 对应 Pro。关联后按较高档生效，两个订阅各自扣款。链接不可自行转移。用量在 Bot 的设置中查看，超限可触发旧版按量计费。",
                  "Legacy Pro, Pro+ and Ultra match SuperGrok, SuperGrok Plus and Heavy for Bot weekly usage. X Premium+ matches Pro. Linking applies the higher tier while both subscriptions continue billing. You cannot transfer a link yourself. Check Bot settings for usage and possible on-demand charges.",
                  "关联说明", "Linking rules", GrokPage.bot, "https://docs.grok.com/x-subscription/grok-bot",
                  icon: .bot, visual: .table(.init("旧版档位", "Legacy tier", "Bot 周额度对应档位", "Bot weekly equivalent", "关联后的额度", "After linking"), [
                      .init("Pro 或 X Premium+", "Pro or X Premium+", "SuperGrok", "SuperGrok", "取较高档", "Higher tier applies"),
                      .init("Pro+", "Pro+", "SuperGrok Plus", "SuperGrok Plus", "取较高档", "Higher tier applies"),
                      .init("Ultra", "Ultra", "Heavy", "Heavy", "取较高档", "Higher tier applies")
                  ], note: .init("关联后两个订阅各自扣款，不能自行转移关联。在 Bot 设置查看用量，超限可能触发旧版按量计费。", "Both linked subscriptions still bill separately. You cannot transfer the link yourself. Check Bot settings for usage. Legacy on-demand charges may apply at the limit.")))
        ])

        static let api = GuideSection("Grok API · xAI 控制台", "Grok API · xAI Console", symbol: "chevron.left.forwardslash.chevron.right", [
            .init(.web, "API 用量与团队账单", "API usage and team billing",
                  "Plus 起含 Grok API 访问权。使用 API 密钥时在控制台选择对应团队，查看 Usage 中的实际费用。请求先扣该团队 API 预付额度，余额用尽且未开放后付费时请求停止。编程周额度无法推算 API 余额。",
                  "Plus and above include Grok API access. For API keys, select the correct team in the console and check Usage. Requests use team API credits first and stop at zero if invoicing is disabled. Weekly coding usage cannot tell you the API balance.",
                  "API 用量", "API usage", "https://console.x.ai/team/default/usage", GrokPage.api, GrokPage.pricing,
                  icon: .billing, visual: .steps([
                      .init(.key, "核对团队", "Select team", "Plus 起含 API 访问权。使用密钥时，在控制台选择对应团队。", "Plus and above include API access. For a key, select its team in the console."),
                      .init(.activity, "查看费用", "Check costs", "在 Usage 查实际费用。请求先扣该团队的 API 预付额度。", "Usage shows actual charges. Requests draw on that team’s prepaid API credit first."),
                      .init(.billing, "确认后付费", "Check invoicing", "余额用尽且未开放后付费时，请求停止。", "Requests stop at zero credit if invoicing is disabled.")
                  ], note: .init("不能用编程周额度推算 API 余额。", "Weekly coding usage does not indicate the API balance."))),
            .init(.web, "兑换码、自动充值与后付上限", "Promo codes, auto top-up and invoices",
                  "在 API spend management 查看含赠金的余额或兑换优惠码。可选自动充值每笔至少 $5，每 24 小时最多 5 次。后付月上限默认 $0，调高后，超出预付款的消费会在月底扣款，达到上限时请求暂停。",
                  "Check the balance including grants and redeem codes under API spend management. Optional auto top-ups have a $5 minimum and a limit of 5 per 24 hours. The invoiced cap defaults to $0. A higher cap enables month-end billing after prepaid funds run out. Requests pause at the cap.",
                  "API 账单", "API billing", "https://console.x.ai/team/default/billing", GrokPage.api,
                  icon: .credits, visual: .table(.init("项目", "Item", "金额", "Amount", "限制", "Limits"), [
                      .init("自动充值", "Auto top-up", "每笔至少 $5", "$5 minimum", "可选，每 24 小时最多 5 次", "Optional, up to 5 times per 24 hours"),
                      .init("后付月上限", "Invoice cap", "默认 $0", "$0 by default", "调高后，超出预付款的部分月底扣款。达到上限时请求暂停", "Raise the monthly cap to pay overages at month-end. Requests pause at the cap.")
                  ], note: .init("在 API spend management 查看含赠金的余额，或兑换优惠码。", "Use API spend management to see funds including grants or redeem promo codes."))),
            .init(.web, "按模型查看 API 速率等级", "API rate tiers by model",
                  "文本和语音等级 0 至 4 自 2026 年起的累计付款门槛为 $0、$50、$250、$1,000、$5,000。文本按模型限制每秒请求和每分钟 Token，语音另看并发会话。图像与视频提额需另申请，突发流量也可能触发限速。",
                  "Text and voice tiers 0–4 unlock at $0, $50, $250, $1,000 and $5,000 in cumulative payments since Jan 1, 2026. Check requests per second and tokens per minute by model, or concurrent sessions for voice. Image and video increases need separate approval. Bursts may also be throttled.",
                  "模型限额", "Model limits", "https://console.x.ai/team/default/models", "https://docs.grok.com/developers/rate-limits",
                  chart: .init("文本与语音升档门槛（2026 年起累计付款，美元）", "Text and voice upgrades (USD paid since 2026)", [
                      .init("等级 1", "Tier 1", 50),
                      .init("等级 2", "Tier 2", 250),
                      .init("等级 3", "Tier 3", 1000),
                      .init("等级 4", "Tier 4", 5000)
                  ]),
                  icon: .speed)
        ])
    }
}
