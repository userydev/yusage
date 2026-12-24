private enum OpenCodePage {
    static let console = "https://opencode.ai/console"
    static let go = "https://opencode.ai/console/go"
    static let goHelp = "https://opencode.ai/docs/console/go/"
    static let billing = "https://opencode.ai/docs/console/billing/"
    static let providers = "https://opencode.ai/docs/providers/"
    static let models = "https://opencode.ai/docs/console/models/"
}

extension UsageGuide {
    static let opencode: [GuideSection] = [OpenCode.usage, OpenCode.plans, OpenCode.billing, OpenCode.providers]

    static let opencodeCategories: [GuideCategory] = [
        .init("用量与模型", "Usage and models", "工作区、免费模型、Console", "Workspaces, free models, Zen",
              highlights: [
                  .init("My usage", "My usage", "查看个人支出与限额", "Personal spend and limits"),
                  .init("每日限次", "Daily caps", "免费模型按型号核对", "Check each free model"),
                  .init("按量扣费", "Metered", "付费模型扣工作区余额", "Paid models use shared funds")
              ],
              icon: "stars", OpenCode.usage),
        .init("Go 订阅与赠礼", "Go plans and gifts", "周期额度、团队、赠礼领取", "Limits, teams, gift claims",
              highlights: [
                  .init("20%", "20%", "前 5 小时可用的月额度上限", "5-hour cap on monthly quota"),
                  .init("50%", "50%", "每周可用的月额度上限", "Weekly cap on monthly quota"),
                  .init("30 天内", "30 days", "收到 Go 赠礼后领取", "Go gift claim window")
              ],
              icon: "gift", OpenCode.plans),
        .init("余额与费用", "Balance and costs", "自动充值、成员预算、搜索", "Top-ups, budgets, search",
              highlights: [
                  .init("4.6% + $0.31", "4.6% + $0.31", "每笔充值手续费", "Fee per top-up"),
                  .init("$0.01", "$0.01", "每次成功联网搜索", "Per successful web search"),
                  .init("5 次 / 秒", "5 searches/s", "工作区成员和密钥共享", "Shared by all members and keys")
              ],
              icon: "coins", OpenCode.billing),
        .init("外部订阅与密钥", "External access", "自带密钥、ChatGPT、Ultra", "API keys, ChatGPT, Ultra",
              highlights: [
                  .init("供应商收费", "Vendor billed", "自带 API 密钥", "Your own API key"),
                  .init("扣 Codex 额度", "Codex limits", "ChatGPT Plus 或 Pro 登录", "ChatGPT Plus or Pro sign-in"),
                  .init("额外月额度", "Monthly pool", "Google AI Ultra 试点用户", "Google AI Ultra pilot users")
              ],
              icon: "terminal", OpenCode.providers)
    ]

    private enum OpenCode {
        static let usage = GuideSection("使用明细与模型", "Usage and models", symbol: "gauge.with.dots.needle.67percent", [
            .init(.web, "工作区与个人用量", "Workspace and personal usage",
                  "YUsage 只检查本机登录配置。用 /connect 确认提供商和工作区，/models 查看模型。进入相同工作区，打开 Usage → My usage 查看个人支出和限制，管理员在 Billing → Balance 查看共享余额。",
                  "YUsage only detects local sign-in configuration. Check the provider and workspace with /connect and the model with /models. In that workspace, Usage → My usage shows personal spend and limits. Admins can check Billing → Balance for shared funds.",
                  "打开控制台", "Open console", OpenCodePage.console, OpenCodePage.billing, "https://opencode.ai/docs/console/",
                  icon: .activity, visual: .steps([
                      .init(.terminal, "确认工作区", "Check workspace", "用 /connect 核对供应商和工作区，用 /models 查看模型。", "Check the provider and workspace with /connect and the model with /models."),
                      .init(.activity, "查看个人用量", "Check personal usage", "在同一工作区的 Usage → My usage 查个人支出和限制。", "Open Usage → My usage in that workspace for personal spend and limits."),
                      .init(.credits, "核对共享余额", "Check shared funds", "管理员在 Billing → Balance 看工作区余额。", "Admins can see workspace funds under Billing → Balance.")
                  ], note: .init("YUsage 仅检查本机登录配置。", "YUsage only checks local sign-in configuration."))),
            .init(.plan, "免费模型与每日请求", "Free models and daily requests",
                  "无需购买 Go。限时免费模型有每日请求限制，部分单独计数，具体名额随模型变化。免费聊天模型要在 OpenCode 内使用。管理员可关闭，地区、训练和留存条件也因模型而异。",
                  "Go is optional. Limited-time free models have daily request limits, sometimes tracked separately. Check the current model list. Free chat models require OpenCode. Admin settings, region, training and retention rules affect access.",
                  "模型与限制", "Models & limits", OpenCodePage.models, OpenCodePage.go,
                  icon: .quota),
            .init(.web, "Console 按量模型（原 Zen）", "Metered Console models (formerly Zen)",
                  "按模型检查每百万输入、输出和缓存 Token 的费率及长上下文分档。用工作区的付费模型会扣预付余额。一次会话可能多次调用，费率表中的金额不能当作剩余额度。",
                  "Check per-million input, output and cached token rates and long-context tiers by model. Metered workspace models draw from prepaid credit. A session can trigger many calls. List prices do not indicate your remaining balance.",
                  "模型费率", "Model rates", OpenCodePage.models, OpenCodePage.billing,
                  icon: .billing)
        ])

        static let plans = GuideSection("Go 订阅、超额与赠礼", "Go plans, overage and gifts", symbol: "person.crop.rectangle", [
            .init(.web, "5 小时、每周与每月用量", "Five-hour, weekly and monthly usage",
                  "在工作区的 Go subscription 查已用比例和恢复时间。首次消耗起 5 小时内最多用月额度的 20%，每周最多 50%，周一 UTC 00:00 重置。月额度按订阅账期恢复，长约也按月发放。",
                  "Open Go subscription for usage and reset times. The five hours from first use allow 20% of the monthly pool. The weekly limit is 50% and resets Monday at 00:00 UTC. Monthly usage resets by subscription month even on longer terms.",
                  "订阅用量", "Go usage", OpenCodePage.console, OpenCodePage.goHelp,
                  icon: .calendar, visual: .table(.init("周期", "Period", "月额度占比上限", "Monthly share cap", "计时规则", "Timing"), [
                      .init("5 小时", "5 hours", "20%", "20%", "首次消耗时开始计时", "Starts at first use"),
                      .init("每周", "Weekly", "50%", "50%", "周一 UTC 00:00 重置", "Resets Monday at 00:00 UTC"),
                      .init("每月", "Monthly", "100%", "100%", "按订阅月恢复，长约也按月发放", "Refills each subscription month, including longer terms")
                  ], note: .init("请在工作区的 Go subscription 查已用比例和恢复时间。", "Check usage percentages and reset times under Go subscription in the workspace."))),
            .init(.plan, "Go 与 Go Plus", "Go and Go Plus",
                  "每月分别为 10 和 40 美元，覆盖订阅人和工作区 API 密钥。受邀成员另用免费模型或工作区余额。预付 3、6、12 个月分别优惠 5%、7.5%、10%，取消后可用至已付期限结束。",
                  "USD 10 and 40 per month cover the subscriber and workspace API keys. Invitees use free models or workspace funds. Prepaying 3, 6 or 12 months saves 5%, 7.5% or 10%. Cancellation preserves access until the paid term ends.",
                  "对比方案", "Compare plans", OpenCodePage.go, OpenCodePage.goHelp,
                  chart: .init("Go 与 Go Plus 预付优惠（%）", "Go and Go Plus prepayment savings (%)", [
                      .init("3 个月", "3 months", 5),
                      .init("6 个月", "6 months", 7.5),
                      .init("12 个月", "12 months", 10)
                  ]),
                  icon: .plans),
            .init(.plan, "模型之间怎样折算", "How models share the pool",
                  "付费模型共用 100% 月额度。以 GPT-6 Luna 为例，单用时 Go / Plus 月限额为 15 / 60 美元，用掉 1.50 / 6 美元都占 10%。不同模型的月限额不能相加。每 5 小时请求数是估算值，实时表按模型列出。",
                  "Paid models share one monthly pool. For example, GPT-6 Luna alone has Go / Plus limits of USD 15 / 60, so USD 1.50 / 6 uses 10%. Model limits cannot be added. Five-hour request counts in the model table are estimates.",
                  "逐模型额度", "Model limits", OpenCodePage.go, OpenCodePage.goHelp,
                  icon: .quota),
            .init(.plan, "Go Teams 成员额度", "Go Teams member limits",
                  "每人每月 20 美元，各成员各用一份额度。每个模型的单用月限额比 Go 高 5 美元。月中加入按天折算费用和月额度，最低收费 1 美元。服务账号不在内。",
                  "USD 20 per member per month buys separate allowances. Each model’s exclusive-use monthly limit is USD 5 above Go. Joining mid-cycle prorates the monthly limit and charge, with a USD 1 minimum. Service accounts are excluded.",
                  "成员规则", "Member rules", OpenCodePage.goHelp,
                  icon: .team),
            .init(.web, "用尽后的自动扣款", "Fallback to paid usage",
                  "任一周期到限可等重置或换免费模型。Go subscription 的 Use balance / Extra Usage 开启后会改扣工作区余额，Teams 默认开启。用余额支付订阅续费是独立设置。",
                  "At any limit, wait for a reset or switch to a free model. Use balance / Extra Usage under Go subscription draws on workspace credit after a limit. Teams enables it by default. Paying renewals with credit is a separate setting.",
                  "查看设置", "View settings", OpenCodePage.console, OpenCodePage.goHelp, OpenCodePage.go,
                  icon: .settings),
            .init(.web, "领取或管理 Go 赠礼", "Claim or manage Go gifts",
                  "符合条件的账号可赠 1、3、6 或 12 个月。收到邮件后 30 天内用原收件邮箱验证登录，在自己拥有或管理的合资格工作区领取，未领自动退款。已有 Go 则顺延，最多排期 12 个月。Plus、Teams 和月结工作区不适用。",
                  "Eligible accounts can gift 1, 3, 6 or 12 months. Follow the email link with that verified address within 30 days or the gift refunds. Claim as workspace owner or admin. Up to 12 months queue after existing Go. Plus, Teams and invoiced workspaces are excluded.",
                  "Billing → Gifts", "Billing → Gifts", OpenCodePage.console, OpenCodePage.goHelp, OpenCodePage.billing,
                  icon: .gift, visual: .steps([
                      .init(.gift, "选择赠礼", "Choose a gift", "合资格账号可赠 1、3、6 或 12 个月的 Go。", "Eligible accounts can gift 1, 3, 6 or 12 months of Go."),
                      .init(.email, "验证邮箱", "Verify email", "收到邮件后 30 天内用收件邮箱验证登录，未领自动退款。", "Sign in with the verified recipient email within 30 days. Unclaimed gifts refund automatically."),
                      .init(.team, "领取到工作区", "Claim in workspace", "在自己拥有或管理的合资格工作区领取。已有 Go 则顺延，最多排期 12 个月。", "Claim as owner or admin in an eligible workspace. Up to 12 months can queue after existing Go.")
                  ], note: .init("Plus、Teams 和月结工作区不适用。", "Plus, Teams and invoiced workspaces are excluded.")))
        ])

        static let billing = GuideSection("工作区余额与其他费用", "Workspace balance and other charges", symbol: "creditcard", [
            .init(.web, "预付、自动充值与月结", "Prepayment, auto top-up and invoices",
                  "Console 本身不收席位费。充值另加 4.6% 和 0.31 美元手续费，自动充值按所设余额阈值触发。余额用尽会拒绝付费请求。签有月结协议的工作区改看信用额度和到期账单。",
                  "Console has no seat fee. Top-ups add a 4.6% plus USD 0.31 processing fee. Auto top-up charges at the configured threshold. Paid requests stop at zero. Invoiced workspaces use a credit limit and must keep invoices current.",
                  "余额与账单", "Billing", OpenCodePage.console, OpenCodePage.billing,
                  icon: .billing, visual: .table(.init("项目", "Item", "费用或额度", "Cost or limit", "条件", "Terms"), [
                      .init("Console", "Console", "无席位费", "No seat fee", "预付余额用尽即拒绝付费请求", "Prepaid requests stop at zero balance"),
                      .init("充值", "Top-up", "4.6% + $0.31", "4.6% + $0.31", "每笔另收手续费，自动充值按余额阈值触发", "Processing fee per top-up. Auto top-up triggers at the set balance threshold."),
                      .init("月结", "Invoicing", "信用额度", "Credit limit", "需签月结协议，按期支付账单", "Requires a billing agreement and timely invoice payments")
                  ])),
            .init(.web, "工作区、成员与密钥预算", "Workspace, member and key budgets",
                  "每月 1 日 UTC 00:00 重置，调整预算会保留当月支出。所有适用预算均有余量才可继续。默认计入付费模型、有定价的自带供应商、搜索和 Go 超额，不含免费模型和 Go 套餐内用量。进行中的请求可能略超上限。",
                  "Budgets reset on the first at 00:00 UTC. Edits preserve month-to-date spend. Every applicable budget must allow the request. Metered models, priced external providers, search and Go overage count by default. Free and included Go use are excluded. In-flight requests can overshoot.",
                  "个人支出", "My usage", OpenCodePage.console, "https://opencode.ai/docs/console/budgets/",
                  icon: .credits, visual: .table(.init("项目", "Item", "预算规则", "Budget rule", "适用范围", "Scope"), [
                      .init("计入", "Included", "默认扣减", "By default", "付费模型、已定价的自带供应商、搜索和 Go 超额", "Paid models, priced external providers, search and Go overages"),
                      .init("排除", "Excluded", "不扣减", "No deduction", "免费模型和 Go 套餐内用量", "Free models and included Go usage"),
                      .init("重置", "Reset", "每月 1 日", "First of month", "UTC 00:00 重置。调整预算保留当月支出", "Resets at 00:00 UTC. Edits preserve spend for the month.")
                  ], note: .init("工作区、成员和密钥的所有适用预算均须有余量。已开始的请求可能导致小幅超支。", "All applicable workspace, member and key budgets must have room. In-flight requests may slightly exceed a cap."))),
            .init(.plan, "Console 联网搜索", "Console web search",
                  "启用工作区搜索后，每次成功搜索扣 0.01 美元并计入总预算。所有成员和密钥每秒共享 5 次，重试按新搜索计。",
                  "Each successful workspace search costs USD 0.01 and counts against all-spend budgets. Members and keys share five searches per second. A retry is a new search.",
                  "搜索规则", "Search limits", "https://opencode.ai/docs/console/websearch/",
                  icon: .search)
        ])

        static let providers = GuideSection("外部订阅与密钥", "External plans and keys", symbol: "key", [
            .init(.web, "自带密钥与供应商账单", "Bring your own key",
                  "本机直连的密钥请到对应供应商查额度和账单。通过 Console 的 API → BYOK 接入时，同样由供应商收费。Console 会按配置价格统计成本和预算，不重复扣 Token 费用。",
                  "Check the selected provider’s usage and billing for local keys. API → BYOK in Console also bills through that provider. Console records configured costs for reporting and budgets without charging tokens a second time.",
                  "供应商设置", "Provider settings", OpenCodePage.console, "https://opencode.ai/docs/console/providers/", OpenCodePage.providers,
                  icon: .key),
            .init(.web, "ChatGPT 订阅登录", "ChatGPT subscription sign-in",
                  "通过 /connect 选择 OpenAI 并以 ChatGPT Plus 或 Pro 登录时消耗对应订阅。即使工具显示费用为零，仍受 Codex 限额约束。使用 API 密钥则看平台账单。",
                  "Using /connect → OpenAI with ChatGPT Plus or Pro draws on the subscription. A zero cost display can still use Codex quota. For an API key, check developer platform billing.",
                  "Codex 用量", "Codex usage", "https://chatgpt.com/codex/settings/usage", OpenCodePage.providers,
                  icon: .link, visual: .table(.init("登录方式", "Sign-in", "扣减来源", "Billed to", "核对方式", "How to check"), [
                      .init("Plus / Pro", "Plus / Pro", "Codex 额度", "Codex quota", "用 /connect → OpenAI 登录 ChatGPT。费用显示为零时也可能消耗额度", "Use /connect → OpenAI to sign in with ChatGPT. Even a zero cost display can use quota."),
                      .init("API 密钥", "API key", "开发者平台", "API account", "在平台账单核对 API 消费", "Check API spend in platform billing")
                  ])),
            .init(.plan, "Google AI Ultra 第三方试点", "Google AI Ultra pilot",
                  "截至 2027-01-09，Ultra 个人订阅人或付费家庭管理员可连接 Google 账号，第三方应用和模型共享额外月额度，不占 Gemini、AI Studio 或 Antigravity 原额度。家庭受邀成员不适用。按免费服务数据条款处理内容。到限或结束后可改用另计费的 API 密钥。",
                  "Through Jan 9, 2027, personal Ultra subscribers and paying family managers can connect Google. Eligible third-party apps and models share an extra monthly pool separate from Gemini, AI Studio and Antigravity. Invited family members are excluded. Unpaid service data terms apply. An API key uses separate billing.",
                  "试点与用量", "Pilot terms", "https://aistudio.google.com/docs/google-ai-plan-in-other-apps", OpenCodePage.providers,
                  icon: .globe, visual: .table(.init("项目", "Item", "试点规则", "Pilot terms", "条件", "Eligibility and limits"), [
                      .init("参与资格", "Eligibility", "连接 Google 账号", "Link Google", "仅 Ultra 个人订阅人及付费家庭管理员，受邀家庭成员不适用", "Ultra individuals and paying family managers only. Invited family members are excluded."),
                      .init("第三方应用", "Third-party apps", "额外月额度", "Extra monthly pool", "适用应用与模型共享，不占 Gemini、AI Studio 或 Antigravity 原额度", "Eligible apps and models share a pool separate from Gemini, AI Studio and Antigravity."),
                      .init("截止日期", "End date", "2027-01-09", "Jan 9, 2027", "到限或试点结束后可改用另计费的 API 密钥", "At the limit or after the pilot, an API key is billed separately.")
                  ], note: .init("试点内容按免费服务数据条款处理。", "Unpaid service data terms apply to pilot content.")))
        ])
    }
}
