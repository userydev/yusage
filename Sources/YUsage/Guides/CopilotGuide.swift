extension UsageGuide {
    static let copilot: [GuideSection] = [Copilot.usage, Copilot.plans, Copilot.tools, Copilot.teams]

    static let copilotCategories: [GuideCategory] = [
        .init("积分与账单", "Credits and billing", "模型明细、超额、消费提醒", "Models, overages, alerts",
              highlights: [
                  .init("按模型", "By model", "个人 AI 用量与费用明细", "Personal AI usage and cost"),
                  .init("100 积分", "100 credits", "每 1 美元额外用量", "Per $1 of additional usage"),
                  .init("可设预算", "Set a budget", "额外消费与停用条件", "Overages and stop conditions")
              ],
              icon: "coins", Copilot.usage),
        .init("个人套餐与福利", "Plans and perks", "个人订阅、学生、开源维护者", "Plans, students, maintainers",
              highlights: [
                  .init("2,000 次", "2,000", "Free 每月代码补全", "Free completions per month"),
                  .init("不限次", "Unlimited", "Student 代码补全", "Student code completions"),
                  .init("免费 Pro", "Free Pro", "符合条件的教师与开源维护者", "Eligible teachers, maintainers")
              ],
              icon: "gift", Copilot.plans),
        .init("工具与自动化", "Tools and tasks", "聊天、CLI、GitHub Actions", "Chat, CLI, GitHub Actions",
              highlights: [
                  .init("共用积分", "Shared pool", "IDE、网页与 CLI", "IDE, web and CLI"),
                  .init("省 10%", "10% off", "付费 Chat 自动选模型费用", "Paid Chat · Auto model fees"),
                  .init("Actions", "Actions", "云任务可能另耗算力", "Cloud tasks may use compute")
              ],
              icon: "terminal", Copilot.tools),
        .init("组织与企业", "Organizations", "企业席位、成员预算、超额", "Seats, budgets, overages",
              highlights: [
                  .init("1,900 积分", "1,900 credits", "Business 每席月共享额", "Business pool · per seat/month"),
                  .init("3,900 积分", "3,900 credits", "企业版每席月共享额", "Enterprise pool per seat/month"),
                  .init("无内含积分", "No credits", "Copilot access", "Copilot access · metered")
              ],
              icon: "folder", Copilot.teams)
    ]

    private enum Copilot {
        private static let copilotSettings = "https://github.com/settings/copilot"
        private static let githubBilling = "https://github.com/settings/billing"
        private static let copilotUsage = "https://docs.github.com/en/copilot/how-tos/manage-and-track-spending/monitor-ai-usage"
        private static let copilotPlans = "https://docs.github.com/en/copilot/get-started/plans"
        private static let copilotPersonal = "https://docs.github.com/en/copilot/concepts/billing-and-usage/individuals/billing"
        private static let copilotOrg = "https://docs.github.com/en/copilot/concepts/billing-and-usage/organizations-and-enterprises/billing"

        static let usage = GuideSection("本月用量与账单", "This month’s usage and billing", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "Copilot 月度额度", "Monthly Copilot limits",
                  "CLI 分别报告 AI 积分、高级请求、聊天或补全的剩余比例和重置时间。只显示有明确上限的项目。旧客户端的名称和计费方式可能已过时。",
                  "The CLI reports remaining percentages and reset dates for AI credits, premium requests, chat or completions. Only finite limits appear. Older clients may use outdated billing labels.",
                  "Copilot 设置", "Copilot settings", copilotSettings, copilotUsage, copilotPersonal,
                  icon: .quota),
            .init(.web, "个人积分与模型明细", "Personal credits by model",
                  "登录个人账号后在 Billing and licensing 打开 AI usage，按模型查套餐内、额外用量和费用。VS Code 状态栏的 Copilot 图标也会显示进度和重置日。组织席位请看 Copilot 设置。",
                  "For a personal plan, sign in and select AI usage under Billing and licensing to see included and extra usage and cost by model. The VS Code status bar also shows progress and reset dates. For a workplace seat, use Copilot settings.",
                  "账单概览", "Billing overview", githubBilling, copilotUsage,
                  icon: .activity,
                  visual: .table(.init("入口", "Where", "查看项目", "Details", "适用范围", "Where to look"), [
                      .init("AI usage", "AI usage", "分模型的用量与费用", "Usage and cost by model", "登录个人账号，在 Billing and licensing 里查套餐内和额外用量", "Sign in to your personal account. Under Billing and licensing, check included and additional usage."),
                      .init("VS Code", "VS Code", "进度和重置日", "Progress and reset date", "点状态栏 Copilot 图标", "Select the Copilot status bar icon"),
                      .init("组织席位", "Workplace seat", "席位用量", "Seat usage", "查看 Copilot 设置", "Check Copilot settings")
                  ])),
            .init(.web, "额外消费与提醒", "Additional usage and alerts",
                  "积分耗尽后可等下月，或在 Budgets and alerts 核对额外用量预算与停止条件。每 1 美元可支付 100 积分。额外用量可能需先结清才能继续，调低预算或取消不免除已用费用。",
                  "Wait for the next reset or check additional usage and stop settings under Budgets and alerts. USD 1 covers 100 credits. You may have to settle existing charges to continue. Lowering a budget or canceling leaves incurred charges due.",
                  "账单与预算", "Billing & budgets", githubBilling, "https://docs.github.com/en/billing/how-tos/set-up-budgets", copilotPersonal,
                  icon: .billing,
                  visual: .steps([
                      .init(.calendar, "等待或继续", "Wait or continue", "积分用完可等下月，或选择额外用量。", "When credits run out, wait until next month or choose additional usage."),
                      .init(.settings, "核对预算", "Check budget", "在 Budgets and alerts 核对预算和停止条件，每 $1 可支付 100 积分。", "Check Budgets and alerts for budgets and stop conditions. $1 covers 100 credits."),
                      .init(.billing, "结清费用", "Settle charges", "可能需先结清费用才能继续。调低预算或取消仍需支付已用费用。", "You may need to pay before continuing. Lowering a budget or canceling leaves incurred charges due.")
                  ]))
        ])

        static let plans = GuideSection("个人套餐与领取资格", "Personal plans and free access", symbol: "person.crop.rectangle", [
            .init(.plan, "Free 与 Student", "Free and Student",
                  "Free 每月 2,000 次代码补全，Student 补全不限次。两者均含一定 AI 积分，仅支持自动选模型。具体积分看个人用量页，短时间密集请求仍可能限速。",
                  "Free includes 2,000 completions a month. Student has unlimited completions. Both include an account-specific AI credit allowance with automatic model selection only. Bursts can still trigger temporary rate limits.",
                  "套餐比较", "Compare plans", copilotPlans, copilotPersonal,
                  "https://docs.github.com/en/copilot/concepts/billing-and-usage/individuals/usage-limits",
                  icon: .school),
            .init(.plan, "Pro、Pro+ 与 Max", "Pro, Pro+ and Max",
                  "每月基础＋弹性积分分别为 Pro 1,000＋500、Pro+ 3,900＋3,100、Max 10,000＋10,000。基础用完自动用弹性，弹性数量可能调整。付费档补全与下一处编辑建议不限次，不扣积分。Pro+ 增加高级模型，Max 享优先访问。",
                  "Monthly base + flex credits are 1,000 + 500 on Pro, 3,900 + 3,100 on Pro+ and 10,000 + 10,000 on Max. Variable flex follows base automatically. Paid plans include unlimited completions and next edit suggestions outside credits. Pro+ adds premium models and Max gets priority.",
                  "每月积分表", "Monthly allowances", copilotPersonal, copilotPlans,
                  chart: .init("个人付费套餐每月基础积分（不含弹性积分）", "Monthly base credits on paid personal plans (excludes flex)", [
                      .init("Pro", "Pro", 1000),
                      .init("Pro+", "Pro+", 3900),
                      .init("Max", "Max", 10000)
                  ]),
                  icon: .plans),
            .init(.plan, "结转、升级与取消", "Resets and plan changes",
                  "个人和组织的套餐积分均在每月 1 日 UTC 00:00 补满，不结转，日期独立于续费日。个人升档按差价计费，当月已用量计入新额度。取消在当前账期结束时生效。",
                  "Included personal and pooled credits reset at 00:00 UTC on the first of each month, independently of renewal. Unused credits expire. Upgrading costs the difference and retains this month’s usage. Cancellation takes effect at cycle end.",
                  "套餐管理", "Manage plan", copilotSettings, copilotPersonal, copilotOrg,
                  icon: .calendar),
            .init(.web, "学生免费资格", "Claim Copilot Student",
                  "先通过 GitHub Education 学生认证，再在教育福利页打开开发者资源，按提示启用 Copilot Student。认证后可能需要几天才生效，每月复核资格。",
                  "Verify student status with GitHub Education. Then open developer resources in Education benefits to activate Copilot Student. Access can take several days to appear. Eligibility is checked monthly.",
                  "教育福利", "Education benefits", "https://github.com/settings/education/benefits",
                  "https://docs.github.com/en/copilot/how-tos/copilot-on-github/set-up-copilot/enable-copilot/set-up-for-students",
                  icon: .school,
                  visual: .steps([
                      .init(.school, "验证学生身份", "Verify student status", "通过 GitHub Education 学生认证。", "Verify your student status with GitHub Education."),
                      .init(.gift, "启用福利", "Activate benefit", "在教育福利页打开开发者资源，按提示启用 Copilot Student。", "Open developer resources in Education benefits and activate Copilot Student."),
                      .init(.calendar, "确认生效", "Check access", "认证后可能需等几天，每月复核资格。", "Access can take several days. Eligibility is checked monthly.")
                  ])),
            .init(.web, "教师与开源维护者的免费 Pro", "Free Pro for teachers and maintainers",
                  "认证教师或热门开源项目维护者可在 Copilot 设置检查免费 Pro 资格。看到邀请后领取并保存使用策略，GitHub 每月复核资格。",
                  "Verified teachers and maintainers of popular open source projects can check Copilot settings for a free Pro offer. Accept the offer and save your policies to activate. GitHub reassesses eligibility monthly.",
                  "查看资格", "Check eligibility", copilotSettings,
                  "https://docs.github.com/en/copilot/how-tos/copilot-on-github/set-up-copilot/enable-copilot/set-up-for-teachers-and-os-maintainers",
                  icon: .gift),
            .init(.plan, "仍按高级请求计费的旧年付", "Legacy annual plans",
                  "仅限仍按请求计费的旧年付 Pro / Pro+，每月 300 / 1,500 次，按模型倍率扣减，代码审查每次扣 13 次。每月 1 日 UTC 00:00 清零重发。用完可用内含模型，设预算后超额每次 0.04 美元。原年期结束转 Free。",
                  "Legacy request-based annual Pro / Pro+ include 300 / 1,500 premium requests monthly. Model multipliers apply. Each review uses 13. Requests reset without rollover on the first at 00:00 UTC. Use included models or budget USD 0.04 per extra request. The annual term ends on Free.",
                  "旧版请求规则", "Legacy requests",
                  "https://docs.github.com/en/copilot/reference/copilot-billing/request-based-billing-legacy/copilot-requests",
                  "https://docs.github.com/en/copilot/reference/copilot-billing/request-based-billing-legacy/what-changed-with-billing",
                  icon: .time,
                  visual: .table(.init("旧年付方案", "Legacy annual plan", "每月高级请求", "Premium requests/month", "适用条件", "Applies to"), [
                      .init("Pro", "Pro", "300 次", "300", "仍按请求计费的年付订阅", "Annual plans still billed per request"),
                      .init("Pro+", "Pro+", "1,500 次", "1,500", "仍按请求计费的年付订阅", "Annual plans still billed per request")
                  ], note: .init("按模型倍率扣减，代码审查每次扣 13 次。每月 1 日 UTC 00:00 清零重发。用完可用内含模型，设预算后每次超额 $0.04。原年期结束转 Free。", "Model multipliers apply. Each review uses 13 requests. Limits reset without rollover on the first at 00:00 UTC. Use included models or set a budget for $0.04 per extra request. The annual term ends on Free.")))
        ])

        static let tools = GuideSection("工具消耗与附带费用", "Tools and related costs", symbol: "square.grid.2x2", [
            .init(.plan, "聊天、CLI、云端与第三方 Agent", "Chat, CLI, cloud and partner agents",
                  "IDE、网页、CLI 共用积分。Chat、云端 Agent、代码审查、Spaces、Spark 及获准使用的 Claude Code、Codex 等都可能消耗积分。按模型和输入、输出、缓存 Token 计费，1 积分折合 0.01 美元，一次任务可能多次调用。",
                  "IDE, web and CLI share credits. Chat, cloud agent, reviews, Spaces, Spark and eligible partner agents such as Claude Code and Codex can spend them. Models price input, output and cached tokens separately. Each credit covers USD 0.01 and a task can involve many calls.",
                  "模型费率", "Model rates", "https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing",
                  copilotPersonal, "https://github.com/features/copilot/plans",
                  icon: .bot,
                  visual: .table(.init("范围", "Scope", "计量方式", "Metering", "计入内容", "What counts"), [
                      .init("IDE、网页与 CLI", "IDE, web and CLI", "共用积分", "Shared pool", "聊天、云端 Agent、代码审查、Spaces 和 Spark 均可能消耗", "Chat, cloud agent, reviews, Spaces and Spark can all use credits."),
                      .init("第三方 Agent", "Partner agents", "可能扣积分", "Can use credits", "包括获准使用的 Claude Code 和 Codex", "Includes eligible Claude Code and Codex use."),
                      .init("模型调用", "Model calls", "每积分 $0.01", "$0.01 per credit", "按模型分别计输入、输出和缓存 Token，一次任务可能调用多次", "Models price input, output and cached tokens separately. One task may make multiple calls.")
                  ])),
            .init(.plan, "自动选模型与 Fusion 优惠", "Auto and Fusion discounts",
                  "付费计划在 Copilot Chat 或云端 Agent 自动选模型，模型费用减 10%。Copilot Fusion 模型费用减 30% 的活动截至 2026-12-31。不要把优惠相加，实际折扣看账单。",
                  "Paid plans get 10% off model costs with Auto in Copilot Chat or cloud agent. The Copilot Fusion 30% model discount runs through Dec 31, 2026. Check actual billing without assuming discounts combine.",
                  "优惠规则", "Discounts", copilotPersonal,
                  icon: .speed,
                  visual: .table(.init("选项", "Option", "模型费优惠", "Model discount", "适用范围", "Terms"), [
                      .init("自动选模型", "Auto", "减 10%", "10% off", "付费计划在 Copilot Chat 或云端 Agent 中使用 Auto", "Paid plans using Auto in Copilot Chat or cloud agent"),
                      .init("Copilot Fusion", "Copilot Fusion", "减 30%", "30% off", "活动截至 2026 年 12 月 31 日", "Offer ends Dec 31, 2026")
                  ], note: .init("不要将两项优惠相加，实际折扣请查账单。", "Check your bill for the actual discount. Do not add the two discounts together."))),
            .init(.web, "Actions 算力与自动化", "Actions compute and automations",
                  "云端自动化和代码审查还可能占用仓库所有者的 Actions 算力。私有仓库共享的每账期算力按 GitHub 套餐计算，Free 12、Pro / Team 18、Enterprise Cloud 300 美元，超出另计。公开仓库的标准托管运行器免费。",
                  "Cloud automations and reviews may also use the repository owner’s Actions compute. Private repos draw on the GitHub plan’s shared cycle allowance in USD, Free 12, Pro / Team 18, Enterprise Cloud 300. Overage costs extra. Standard hosted runners are free in public repos.",
                  "查看账单", "View billing", githubBilling, "https://docs.github.com/en/billing/concepts/product-billing/github-actions",
                  "https://docs.github.com/en/copilot/concepts/agent-capabilities/agent-powered-workflows-and-operations/about-automations",
                  chart: .init("私有仓库每账期共享的 Actions 算力额度（美元）", "Shared Actions compute per cycle for private repos (USD)", [
                      .init("Free", "Free", 12),
                      .init("Pro / Team", "Pro / Team", 18),
                      .init("Enterprise Cloud", "Enterprise Cloud", 300)
                  ]),
                  icon: .cloud)
        ])

        static let teams = GuideSection("组织与企业席位", "Organization and enterprise seats", symbol: "person.2", [
            .init(.plan, "Business、Enterprise 与 Copilot access", "Business, Enterprise and Copilot access",
                  "Business 每席每月贡献 1,900 积分，Enterprise 贡献 3,900，按付费组织或企业共享。月中增席即时增加，减席下月调整。Copilot access 无内含积分，首次计量即收费。获派组织席位会替代正在付费的个人计划，未用期限按比例退款。",
                  "Business contributes 1,900 credits per seat monthly and Enterprise 3,900, pooled by billing entity. Added seats count immediately, removals next month. Copilot access meters from first use with no credits included. Assigned seats replace personal paid plans with a prorated refund.",
                  "组织套餐", "Organization plans", copilotOrg, copilotPlans, copilotPersonal,
                  icon: .team,
                  visual: .table(.init("方案", "Plan", "每席每月积分", "Monthly credits per seat", "使用方式", "Billing"), [
                      .init("Business", "Business", "1,900", "1,900", "按付费组织或企业共享", "Pooled by billing entity"),
                      .init("Enterprise", "Enterprise", "3,900", "3,900", "按付费组织或企业共享", "Pooled by billing entity"),
                      .init("Copilot access", "Copilot access", "无内含积分", "None included", "首次计量即收费", "Billed from first use")
                  ], note: .init("月中增席即时增加，减席下月调整。获派组织席位会替代付费个人计划，未用期限按比例退款。", "Added seats count immediately and removals next month. An assigned seat replaces a personal paid plan with a prorated refund for unused time."))),
            .init(.web, "个人预算与组织超额", "Seat budgets and organization overage",
                  "在 Usage this cycle 核对个人消耗。个人预算包含共享积分，达到即停，可向管理员申请增加。Business 和 Enterprise 默认允许共享额度用尽后另计费用，管理员可关掉付费用量或设置强制停止的预算。",
                  "Check Usage this cycle. A user budget includes pooled usage and stops metered tools at the cap. Ask your admin for more. Business and Enterprise allow paid overage by default. Admins can disable it or enforce a spending limit.",
                  "席位用量", "Seat usage", copilotSettings, copilotOrg, copilotUsage,
                  icon: .billing,
                  visual: .table(.init("预算范围", "Budget", "达限后", "At the cap", "核对与处理", "What to do"), [
                      .init("个人", "Individual", "停止计量工具", "Metered tools stop", "预算包含共享积分。在 Usage this cycle 查用量，可向管理员申请增加", "Your budget includes pooled credits. Check Usage this cycle and ask an admin to raise it."),
                      .init("组织共享池", "Organization pool", "默认可付费超额", "Paid overage by default", "Business 和 Enterprise 管理员可关闭付费用量或设强制停止预算", "Business and Enterprise admins can disable paid usage or enforce a stop budget.")
                  ]))
        ])
    }
}
