extension UsageGuide {
    static let claude: [GuideSection] = [
        Claude.usage, Claude.plans, Claude.api, Claude.tools,
        Claude.teams, Claude.offers, Claude.institutions
    ]

    static let claudeCategories: [GuideCategory] = [
        .init("个人套餐与用量", "Plans and usage", "终端消耗、模型限额、积分", "CLI usage, models, credits",
              highlights: [
                  .init("5 倍", "5×", "Max 周额度相对 Pro", "Max weekly quota vs Pro"),
                  .init("10 倍", "10×", "Ultra 周额度相对 Pro", "Ultra weekly quota vs Pro"),
                  .init("最多 50%", "Up to 50%", "Max 的 Fable 周占比", "Fable share of Max weekly cap")
              ],
              icon: "stars", Claude.usage, Claude.plans),
        .init("API 与赠金", "API and grants", "赠金领取、SDK、用量账单", "Grants, Agent SDK, billing",
              highlights: [
                  .init("$100", "$100", "Max 每月 API 赠金", "Max monthly API grant"),
                  .init("$200", "$200", "Ultra 每月 API 赠金", "Ultra monthly API grant"),
                  .init("最多 $500", "Up to $500", "Team 每月 API 赠金池", "Team monthly API grant pool")
              ],
              icon: "terminal", Claude.api),
        .init("工具与自动化", "Tools and tasks", "Cowork、设计、云端任务", "Cowork, Design, cloud tasks",
              highlights: [
                  .init("共用额度", "Shared quota", "Cowork 与 Design", "Cowork and Design"),
                  .init("最多 20 个", "Up to 20", "每次对话的附件数", "Attachments per chat"),
                  .init("10 GB", "10 GB", "每个项目的文件总容量", "File storage per project")
              ],
              icon: "layers", Claude.tools),
        .init("团队与企业", "Team and Enterprise", "席位、超额、组织预算", "Seats, overages, budgets",
              highlights: [
                  .init("2–150 席", "2–150 seats", "Team 支持的席位数", "Team size"),
                  .init("约 5 倍", "About 5×", "高级席位会话额度相对标准席", "Premium vs Standard session"),
                  .init("12 个月", "12 months", "Team 已购使用积分有效期", "Team usage credit validity")
              ],
              icon: "folder", Claude.teams),
        .init("活动与赠礼", "Offers and gifts", "节日加量、体验券、邀请", "Boosts, passes, referrals",
              highlights: [
                  .init("7 天", "7 days", "合格新用户受邀试用 Pro", "Pro trial for eligible guests"),
                  .init("通常 90 天", "About 90 days", "常规邀请奖励积分有效期", "Referral credit validity"),
                  .init("365 天", "365 days", "获赠订阅自购买起兑换期限", "Gift claim window from sale")
              ],
              icon: "gift", Claude.offers),
        .init("专项优惠", "Special programs", "初创公司、开源、科研", "Startups, open source, science",
              highlights: [
                  .init("6 个月", "6 months", "获批开源贡献者免费 Ultra", "Ultra for open-source grantees"),
                  .init("12 个月", "12 months", "获批科研团队免费标准席", "Approved labs · free Standard"),
                  .init("$8 / 月", "$8/month", "认证非营利组织通常每席", "Typical nonprofit seat price")
              ],
              icon: "school", Claude.institutions)
    ]

    private enum Claude {
        static let usage = GuideSection("账户用量与重置", "Account usage and resets", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "会话、周额度与模型上限", "Session, weekly and model limits",
                  "有短周期的账号从首条消息起 5 小时后恢复。周额度按账户固定时间重置，覆盖全部模型。部分模型还有自己的周上限。Claude 和 Claude Code 共用额度，长对话、附件和高强度推理会加快消耗。",
                  "Where applicable, the five-hour window starts with the first message. All models count toward a weekly limit that resets at a fixed account time. Some also have a weekly cap. Claude and Claude Code share usage. Long chats, files and higher effort consume more.",
                  "查看用量", "View usage", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work",
                  icon: .quota),
            .init(.inventory, "重置卡与到期时间", "Limit resets and expiry",
                  "YUsage 从 Claude Desktop 缓存读取，只有 CLI 登录时没有库存读数。卡片可在到期前通过网页、桌面端或手机的「设置 → 用量」提前兑换。按类型恢复 5 小时或周额度，不改变固定周重置日，不退还已扣费用。兑换不可撤销，降档或取消生效后可能失去未用卡。",
                  "YUsage reads Desktop cache. CLI sign-in alone provides no inventory. Redeem before expiry under Settings → Usage on web, desktop or mobile, even before hitting a limit. Resets restore the stated window, preserve the weekly schedule and do not refund charges. Redemption is final. Downgrading or canceling can forfeit unused resets.",
                  "查看重置卡", "View resets", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/17007452-what-is-a-limit-reset",
                  icon: .time),
            .init(.claudeExtra, "额外用量与月度支出", "Extra usage and monthly spend",
                  "Pro、Max 和 Ultra 可启用额外用量并预存使用积分。触及会话、周或模型上限后可按标准 API 费率继续扣款，直到月度支出上限或余额耗尽。自动充值可能产生新扣款。账户用量页可查余额和调整上限。",
                  "Pro, Max and Ultra can enable and fund usage credits. After a session, weekly or model cap, eligible work can continue at API rates until the monthly spend cap or balance runs out. Auto-reload may charge you again. Check funds and caps in Usage.",
                  "消费设置", "Spending settings", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/12429409-manage-usage-credits-for-paid-claude-plans",
                  icon: .billing),
            .init(.web, "终端中的本次消耗", "Current CLI session",
                  "在 Claude Code 输入 /usage 查看套餐进度、活动和本次会话的 Token。个人订阅下 Estimated cost 按费率估算，实际额外扣款看账户用量页。若使用 ANTHROPIC_API_KEY，可能直接走 API 计费。",
                  "Run /usage in Claude Code for plan bars, activity and session tokens. Estimated cost on a personal subscription is a rate-based estimate. Check Usage for actual extra charges. An ANTHROPIC_API_KEY setting can route usage to API billing.",
                  "命令说明", "CLI guide", "https://code.claude.com/docs/en/costs",
                  "https://support.claude.com/en/articles/11145838-use-claude-code-with-your-pro-max-or-ultra-plan",
                  icon: .terminal)
        ])

        static let plans = GuideSection("个人套餐与模型权益", "Personal plans and model access", symbol: "person.crop.rectangle", [
            .init(.plan, "Free 与 Pro", "Free and Pro",
                  "Free 有 5 小时及周上限，可用 Sonnet、Haiku、搜索、文件、记忆和 Artifacts。Pro 提高两项上限，增加 Claude Code、Opus、项目、计划任务、Chrome 和 Microsoft 365 集成。两档都不含每月 API 赠金。",
                  "Free has five-hour and weekly caps with Sonnet, Haiku, search, files, memory and Artifacts. Pro raises both caps and adds Claude Code, Opus, projects, scheduled tasks, Chrome and Microsoft 365 integration. Neither includes monthly API credits.",
                  "套餐对比", "Compare plans", "https://claude.com/pricing",
                  icon: .plans),
            .init(.plan, "Max 与 Ultra", "Max and Ultra",
                  "Max 的 5 小时和周额度均为 Pro 的 5 倍。Ultra（原 Max 20x）周额度为 Pro 的 10 倍，通过自动验证后取消 5 小时限制，验证前有临时限制。两档均含高峰优先、Fable 和可单独领取的每月 API 赠金。",
                  "Max offers five times Pro’s five-hour and weekly allowances. Ultra, formerly Max 20x, offers ten times Pro’s weekly usage. A temporary five-hour cap lifts after automatic verification. Both include priority access, Fable and a monthly API grant to claim separately.",
                  "Ultra 说明", "Ultra details", "https://support.claude.com/en/articles/17728952-what-is-the-ultra-plan",
                  "https://claude.com/pricing",
                  icon: .plans,
                  visual: .table(.init("套餐", "Plan", "周额度", "Weekly quota", "5 小时限额", "5-hour cap"), [
                      .init("Max", "Max", "Pro 的 5 倍", "5× Pro", "Pro 的 5 倍", "5× Pro"),
                      .init("Ultra（原 Max 20x）", "Ultra (formerly Max 20x)", "Pro 的 10 倍", "10× Pro", "自动验证前暂时受限，通过后解除", "Temporary cap until automatic verification, then uncapped")
                  ], note: .init("两档都含高峰优先、Fable 和需单独领取的每月 API 赠金。", "Both include peak-time priority, Fable and a monthly API grant to claim separately."))),
            .init(.plan, "Fable 模型共用上限", "Fable model allowance",
                  "Max、Ultra、Team Premium 与旧按席位计费 Enterprise Premium 可将总周额度的最多 50% 用于 Fable 系列。达到模型上限可切换其他模型使用剩余总额。Pro 和相应 Standard 席位使用 Fable 从开始就扣额外使用积分。",
                  "Fable models together can use up to half the overall weekly allowance on Max, Ultra, Team Premium and legacy seat-based Enterprise Premium. Switch models to use remaining general allowance. Pro and corresponding Standard seats pay with usage credits from the first Fable request.",
                  "Fable 规则", "Fable limits", "https://support.claude.com/en/articles/15424964-claude-fable-models-on-your-plan",
                  icon: .quota),
            .init(.plan, "达到上限时的收尾额度", "Finishing an in-progress step",
                  "5 小时额度耗尽时，Claude Code 可能短暂继续完成当前步骤，仍扣周额度，不能发起新请求。Pro 每周最多触发 1 次。Max 和仍受临时限制的 Ultra 每个短周期均有机会，已验证的 Ultra 无此限制。",
                  "Claude Code may finish a step after reaching a five-hour limit. This still counts toward the week and cannot start a new request. Pro allows this at most once a week. Max and temporarily capped Ultra may qualify each session. Verified Ultra has no five-hour cap.",
                  "收尾规则", "Wrap-up rules", "https://support.claude.com/en/articles/11145838-use-claude-code-with-your-pro-max-or-ultra-plan",
                  icon: .time,
                  visual: .table(.init("套餐", "Plan", "收尾机会", "Finish a step", "适用情况", "When it applies"), [
                      .init("Pro", "Pro", "每周最多 1 次", "Up to once a week", "5 小时额度耗尽时", "At the 5-hour cap"),
                      .init("Max / Ultra", "Max / Ultra", "每个短周期均有机会", "Possible each session", "Ultra 仅限仍有临时上限时", "Ultra only while temporarily capped"),
                      .init("已验证的 Ultra", "Verified Ultra", "无需收尾额度", "Not needed", "已解除 5 小时限制", "No 5-hour cap")
                  ], note: .init("Claude Code 可能短暂继续完成当前步骤，仍扣周额度，不能发起新请求。", "Claude Code may briefly finish the current step. It still uses weekly quota and cannot start a new request."))),
            .init(.web, "使用积分有效期与折扣包", "Credit expiry and bundles",
                  "个人在 2026 年 12 月 7 日前购买的积分不过期，此后通常 12 个月有效，地区有例外。折扣包每月可享优惠的购买额度为个人 2,000 美元、Team 全队 3,000 美元，跨过上限的整笔不打折。实际折扣以结账页为准。",
                  "Personal credits bought before Dec 7, 2026 do not expire. Later purchases generally last 12 months, subject to local exceptions. Discounted bundles are capped at $2,000 per month for individuals and $3,000 per Team. A purchase crossing the cap loses the entire discount. Rates vary.",
                  "余额与期限", "Balance & expiry", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/12429409-manage-usage-credits-for-paid-claude-plans",
                  "https://support.claude.com/en/articles/14246112-buy-usage-bundles",
                  icon: .credits)
        ])

        static let api = GuideSection("API 赠金与开发者用量", "API grants and developer usage", symbol: "chevron.left.forwardslash.chevron.right", [
            .init(.web, "领取 Max 或 Ultra 的 API 赠金", "Claim Max or Ultra API credits",
                  "符合条件的套餐生效满 7 天后在网页版账单页绑定一个 Console 组织。Max 每月 100 美元，Ultra 每月 200 美元。需该组织的所有者、管理员或账单权限。每个组织只可接收一份套餐赠金，绑定后无法自行更换。",
                  "After seven days on an eligible plan, link one Console organization in web Billing. Max includes $100 monthly and Ultra $200. You need Owner, Admin or Billing access. Each organization can receive grants from only one plan. Changing it requires support.",
                  "个人账单", "Personal billing", "https://claude.ai/settings/billing",
                  "https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans",
                  icon: .gift,
                  visual: .steps([
                      .init(.calendar, "确认资格", "Check eligibility", "符合条件的套餐生效满 7 天。Max 每月 $100，Ultra 每月 $200。", "After seven days on an eligible plan, Max grants $100 a month and Ultra $200."),
                      .init(.key, "核对权限", "Check access", "需有 Console 组织的所有者、管理员或账单权限。", "You need Owner, Admin or Billing access to the Console organization."),
                      .init(.link, "绑定组织", "Link organization", "在网页版账单页绑定一个组织。每个组织只能接收一份套餐赠金。", "Link one organization in web Billing. Each organization accepts grants from one plan only.")
                  ], note: .init("绑定后无法自行更换组织。", "Changing organizations requires support."))),
            .init(.web, "领取 Team 的 API 赠金", "Claim Team API credits",
                  "Team 满 7 天后由所有者或主要所有者为全队绑定一个 Console 组织。每次发放按席位数计算，Standard 每席 20 美元、Premium 每席 100 美元，合计最多 500 美元/月。科研和非营利折扣 Team 也适用，Enterprise 不含此赠金。",
                  "After seven days, a Team Owner or Primary Owner links a single Console organization for everyone. Each Standard seat contributes $20 and each Premium seat $100 at grant time, capped at $500 monthly. Discounted science and nonprofit Teams qualify. Enterprise does not.",
                  "组织账单", "Team billing", "https://claude.ai/admin-settings/billing",
                  "https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans",
                  chart: .init("每席每月为团队贡献的 API 赠金（美元，全队上限 500）", "Monthly API grant per seat (USD, $500 team cap)", [
                      .init("Standard", "Standard", 20),
                      .init("Premium", "Premium", 100)
                  ]),
                  icon: .team),
            .init(.web, "赠金余额、续领和失效", "Grant balance and renewal",
                  "绑定后每月发放，年付也按月，未用完不结转。API、Playground、Managed Agents 等合格消费先扣赠金，再扣已购余额。自动充值或后付费可能产生额外费用。预付余额耗尽且未充值时请求暂停。",
                  "Linked grants renew monthly even on annual plans and do not roll over. Eligible API, Playground and Managed Agents charges use grants first, then purchased funds. Auto-reload or invoicing can incur additional charges. Prepaid requests stop at zero without a top-up.",
                  "赠金明细", "Console balance", "https://platform.claude.com/spending/billing",
                  "https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans",
                  icon: .credits),
            .init(.plan, "Agent SDK 与 claude -p", "Agent SDK and claude -p",
                  "用订阅登录时，Agent SDK 和 claude -p 走套餐。自己用已绑定组织的密钥运行才可抵扣 API 赠金。交互式 Claude Code、GitHub Action、IDE 或桌面端发起的运行、第三方关联计费及套餐超额费用都不能用这笔赠金。",
                  "Plan sign-in charges the subscription for Agent SDK and claude -p. To use the API grant, run them yourself with a linked organization key. Interactive Code, GitHub Action, IDE and desktop launches, linked third-party billing and subscription overages are excluded.",
                  "抵扣范围", "Coverage", "https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans",
                  "https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan",
                  icon: .key,
                  visual: .table(.init("运行方式", "How you run it", "扣费来源", "Billing", "适用条件", "Conditions"), [
                      .init("订阅登录", "Plan sign-in", "套餐额度", "Subscription", "Agent SDK 与 claude -p 使用订阅登录时", "Agent SDK and claude -p with your subscription login"),
                      .init("自行使用密钥", "Own API key", "可用 API 赠金", "API grant eligible", "需自行使用已绑定组织的密钥运行", "Run them yourself with a key from the linked organization"),
                      .init("其他入口", "Other launches", "不能用赠金", "Grant excluded", "交互式 Claude Code、GitHub Action、IDE 和桌面端发起的运行", "Interactive Claude Code, GitHub Action, IDE and desktop launches")
                  ], note: .init("第三方关联计费和套餐超额费用也不能使用该赠金。", "Linked third-party billing and plan overages are also excluded."))),
            .init(.web, "Claude API 用量与预付费", "Claude API usage and prepayment",
                  "在 Console 按组织和工作区核对请求、模型及 Token。API、Playground 与通过 Console 使用的 Claude Code 记入 API 账单。已购 API 余额有效期 1 年，自动充值可在账单页核对触发值和目标余额。",
                  "Check requests, models and tokens in Console for the selected organization and workspace. The API bill includes Playground and Console-based Claude Code activity. Purchased API credits last one year. Review the auto-reload threshold and target in Billing.",
                  "API 用量", "API usage", "https://platform.claude.com/spending/api-usage",
                  "https://support.claude.com/en/articles/8977456-how-do-i-pay-for-my-claude-api-usage",
                  "https://platform.claude.com/spending/billing",
                  icon: .billing),
            .init(.web, "API 速率与组织支出上限", "API rate and spend limits",
                  "按模型核对每分钟请求数、输入和输出 Token。Start、Build、Scale 的组织自然月支出上限分别为 500、1,000、200,000 美元，Custom 看合同。这些上限不含赠金，工作区可再设更低的预算。",
                  "Check per-model requests, input tokens and output tokens per minute. Organization spend ceilings per calendar month are $500 on Start, $1,000 on Build and $200,000 on Scale. Custom terms vary. These ceilings grant no funds. Workspaces can set lower budgets.",
                  "查看速率", "Rate limits", "https://platform.claude.com/spending/rate-limits",
                  "https://platform.claude.com/docs/en/api/rate-limits",
                  "https://platform.claude.com/spending/spend-limits",
                  icon: .speed),
            .init(.plan, "批处理与提示缓存折扣", "Batch and prompt caching rates",
                  "适用的异步 Batch API 输入和输出 Token 均按半价。缓存命中读取的单价因模型而异，例如 Opus 5.6 和 Sonnet 5.6 按基础输入价的 5% 计，写缓存另计。长提示、加速模式、指定地区推理和工具可能增加费用。",
                  "Eligible asynchronous Batch API input and output tokens are half price. Cache reads vary by model, for example 5% of base input on Opus 5.6 and Sonnet 5.6. Cache writes cost extra. Long prompts, faster modes, regional inference and tools can add charges.",
                  "API 费率", "API prices", "https://platform.claude.com/docs/en/about-claude/pricing",
                  icon: .speed)
        ])

        static let tools = GuideSection("跨产品与自动化", "Connected products and automation", symbol: "square.grid.2x2", [
            .init(.plan, "Cowork、Design、Duet 与 IDE", "Cowork, Design, Duet and IDEs",
                  "同账号的网页、桌面、IDE 和 Cowork 共用套餐。Design 已并入共享额度，多轮设计和代码任务通常比短问答消耗多。Duet 的早间摘要和主动跟进计入周额度，不计入 5 小时窗口。Duet 可用地区取决于账单国家。",
                  "Web, desktop, IDE and Cowork share the plan. Design now draws from the same pool. Iterative designs and coding often cost more than short chats. Proactive Duet briefs and check-ins count against the week only. Duet availability depends on billing country.",
                  "共享规则", "Shared limits", "https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work",
                  "https://support.claude.com/en/articles/14604416-get-started-with-claude-design",
                  "https://support.claude.com/en/articles/16761823-claude-cowork-and-chat-are-one-claude",
                  icon: .tools,
                  visual: .table(.init("产品", "Product", "额度来源", "Allowance", "计量规则", "Usage rules"), [
                      .init("网页、桌面端与 IDE", "Web, desktop and IDE", "共用套餐", "Shared plan", "同账号与 Cowork 共用", "Shared with Cowork on the same account"),
                      .init("Cowork / Design", "Cowork / Design", "共用套餐", "Shared plan", "多轮设计和编程通常比短问答消耗多", "Iterative design and coding often use more than short chats"),
                      .init("Duet", "Duet", "仅扣周额度", "Weekly only", "早间摘要和主动跟进不占 5 小时额度，开放地区取决于账单国家", "Briefs and check-ins skip the 5-hour cap. Availability depends on billing country.")
                  ])),
            .init(.web, "云端计划任务", "Scheduled cloud tasks",
                  "运行消耗套餐额度，超额时可能扣使用积分。另有不可付费突破的每小时上限。账户的定时运行、手动运行和 API 触发各限 100 次。单任务的手动、再次执行及 API 触发合计 30 次。定时超限会等待，其余操作失败。",
                  "Runs use plan allowance and may incur credit overage. Separate hourly caps cannot be extended by paying. Scheduled, manual and API runs each allow 100 per account. Manual starts, reruns and API triggers share 30 per task. Excess scheduled runs wait. Other starts fail.",
                  "任务列表", "View tasks", "https://claude.ai/code/routines",
                  "https://code.claude.com/docs/en/routines",
                  icon: .calendar,
                  visual: .table(.init("范围", "Scope", "每小时上限", "Hourly cap", "适用操作", "What counts"), [
                      .init("账号", "Account", "每类 100 次", "100 per type", "定时运行、手动运行、API 触发分别计数", "Scheduled, manual and API runs each have their own cap"),
                      .init("单个任务", "One task", "合计 30 次", "30 total", "手动运行、再次执行和 API 触发共用", "Manual starts, reruns and API triggers share this cap")
                  ], note: .init("运行消耗套餐，超额可能扣积分。不能付费突破每小时上限。定时超限会等待，其他操作失败。", "Runs use the plan and may incur credit overages. Paying cannot raise hourly caps. Excess scheduled runs wait. Other starts fail."))),
            .init(.web, "组织代码审查", "Organization Code Review",
                  "托管的 Code Review 按 Token 扣组织使用积分，独立于普通会话。默认没有专属月上限。组织可设置服务预算，下一账期恢复。服务上限、组织支出上限或余额任一耗尽就跳过审查。分析页可按仓库核对每次估算费用。",
                  "Hosted Code Review charges organization credits by token outside ordinary sessions. It has no default service cap. Admins can set one that resets next billing period. Reviews skip when the service budget, organization cap or credits run out. Analytics estimates cost by repository.",
                  "审查明细", "Review analytics", "https://claude.ai/analytics/code-review",
                  "https://code.claude.com/docs/en/code-review-costs",
                  "https://claude.ai/admin-settings/usage",
                  icon: .code),
            .init(.plan, "聊天附件和项目存储", "Chat files and project storage",
                  "每个对话最多 20 个文件，通常每个 500 MB，企业检查策略可更低。项目文件每个限 30 MB，最多 2,000 个以原格式保存的文件，合计 10 GB，包含缩略图等副本。文本转换或同步文件不计入 2,000 个原件。",
                  "Each chat allows up to 20 files, generally 500 MB each. Enterprise policies may lower this. Projects allow 30 MB per file, 2,000 originals and 10 GB total including generated copies. Converted text and synced files do not count toward the 2,000 originals.",
                  "上传规则", "Upload limits", "https://support.claude.com/en/articles/8241126-upload-files-to-claude",
                  chart: .init("常规单文件大小上限（MB）", "Standard size limit per file (MB)", [
                      .init("对话附件", "Chat attachment", 500),
                      .init("项目文件", "Project file", 30)
                  ]),
                  icon: .storage)
        ])

        static let teams = GuideSection("团队与企业", "Teams and enterprises", symbol: "person.2", [
            .init(.plan, "Team 标准与高级席位", "Team Standard and Premium",
                  "Team 支持 2–150 个席位，两档都含 Claude Code。Standard 单次会话额度高于 Pro，Premium 约为 Standard 的 5 倍。部分团队另有共用日限额和周限额，团队达限时个人剩余或重置卡都无法解除团队限制。",
                  "Teams support 2–150 seats. Both include Claude Code. Standard has more session usage than Pro and Premium offers five times Standard usage. Some teams also have shared daily and weekly caps. Personal allowance and resets cannot override those caps.",
                  "席位说明", "Seat details", "https://support.claude.com/en/articles/9266767-what-is-the-team-plan",
                  "https://claude.com/pricing",
                  "https://support.claude.com/en/articles/12005970-manage-usage-credits-for-team-and-seat-based-enterprise-plans",
                  icon: .team,
                  visual: .table(.init("Team 席位", "Team seat", "会话额度", "Session quota", "Claude Code", "Claude Code"), [
                      .init("Standard", "Standard", "高于 Pro", "Above Pro", "包含", "Included"),
                      .init("Premium", "Premium", "约为 Standard 的 5 倍", "About 5× Standard", "包含", "Included")
                  ], note: .init("Team 支持 2–150 席。部分团队另有共用日限额和周限额，团队达限后，个人余量和重置卡均无法解除限制。", "Team supports 2–150 seats. Some teams also share daily and weekly caps. Personal quota and resets cannot override a team cap."))),
            .init(.web, "组织额外用量与预算", "Organization overages and budgets",
                  "Team 与按席位计费的 Enterprise 由所有者启用使用积分，购买后 12 个月到期。月度上限可覆盖整个组织、席位组或成员，部分团队不支持成员单独限制。达到上限时可申请调整，或等重置。",
                  "Owners enable usage credits for Team and seat-based Enterprise. Purchases expire after 12 months. Monthly caps can apply to the organization, seat group or member. Individual limits are unavailable to some Teams. Request an adjustment or wait at the cap.",
                  "组织用量", "Org usage", "https://claude.ai/admin-settings/usage",
                  "https://support.claude.com/en/articles/12005970-manage-usage-credits-for-team-and-seat-based-enterprise-plans",
                  icon: .billing),
            .init(.web, "Enterprise 计费方式", "Enterprise billing models",
                  "新 Enterprise 席位含 Claude Code 使用权。按量方案的席位费不含固定 Token，按 API 费率另计，预付或按月结算。旧版须确认是 Chat + Claude Code 还是按席位计费的 Premium。管理员可在账单查看产品与模型明细。",
                  "New Enterprise seats include Code access. On metered plans the seat fee includes no tokens. Usage is billed at API rates against prepayment or monthly invoices. Legacy access requires Chat + Claude Code or seat-based Premium. Admins can inspect product and model charges.",
                  "组织账单", "Org billing", "https://claude.ai/admin-settings/billing",
                  "https://support.claude.com/en/articles/11526368-how-am-i-billed-for-my-enterprise-plan",
                  "https://support.claude.com/en/articles/11845131-use-claude-code-with-your-team-or-enterprise-plan",
                  icon: .plans,
                  visual: .table(.init("Enterprise 方案", "Enterprise plan", "席位权益", "Seat access", "计费与核对", "Billing and checks"), [
                      .init("新按量方案", "New metered plan", "含 Claude Code", "Includes Claude Code", "席位费不含固定 Token，按 API 费率预付或月结", "No tokens are included in the seat price. Pay API rates upfront or monthly."),
                      .init("旧方案", "Legacy plan", "按席位类型", "Depends on seat", "确认是 Chat + Claude Code 还是按席位计费的 Premium", "Check for Chat + Claude Code or seat-based Premium")
                  ], note: .init("新 Enterprise 席位均含 Claude Code 使用权。管理员可在账单核对产品与模型明细。", "All new Enterprise seats include Claude Code access. Admins can review product and model charges in Billing.")))
        ])

        static let offers = GuideSection("限时活动与专项福利", "Promotions and special programs", symbol: "gift", [
            .init(.web, "2026 节日双倍与重置", "2026 holiday boost and reset",
                  "太平洋时间 2026 年 12 月 21 日 11 时至 2027 年 1 月 3 日 16 时，符合条件的 Pro、Max、Ultra、Team 和按席位计费的 Enterprise 套餐自动减半计量，不含 API 或积分。账号或组织须在 12 月 21 日 10 时前建立，另有排除条件。此前已生效的合格订阅或席位可获 1 次重置，须在 12 月 24 日 23:59 前使用。",
                  "Dec 21, 2026 at 11 am to Jan 3, 2027 at 4 pm PT, eligible Pro, Max, Ultra, Team and seat-based Enterprise usage counts half automatically. API and credits are excluded. Accounts or organizations must predate Dec 21 at 10 am PT. Eligible plans or seats active by that cutoff get one reset through Dec 24 at 11:59 pm PT. Exclusions apply.",
                  "核对到账", "Check Usage", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion",
                  icon: .calendar,
                  visual: .table(.init("2026 节日活动", "2026 holiday offer", "优惠", "Benefit", "太平洋时间", "Pacific time"), [
                      .init("套餐用量", "Plan usage", "自动减半计量", "Usage counts half", "2026 年 12 月 21 日 11:00 至 2027 年 1 月 3 日 16:00，不含 API 和积分", "Dec 21, 2026 at 11 am to Jan 3, 2027 at 4 pm. API and credits excluded."),
                      .init("额度重置", "Quota reset", "1 次", "One reset", "套餐或席位须在资格截止前生效，2026 年 12 月 24 日 23:59 前使用", "Eligible plan or seat active by the cutoff. Use by Dec 24, 2026 at 11:59 pm.")
                  ], note: .init("限符合条件的 Pro、Max、Ultra、Team 与按席位计费 Enterprise。账号或组织须在太平洋时间 2026 年 12 月 21 日 10:00 前创建，另有排除条件。", "Eligible Pro, Max, Ultra, Team and seat-based Enterprise only. Accounts or organizations must predate the Dec 21, 2026 cutoff at 10 am PT. Exclusions apply."))),
            .init(.web, "Fable 5.2 发布重置卡", "Fable 5.2 launch resets",
                  "2026 年 11 月 9 日太平洋时间 10 时前符合付费等条件的 Max、Ultra、Team 或旧按席位计费 Enterprise 的 Premium，按订阅期不足 6 个月、6–12 个月、超过 12 个月分别获 1、2、3 张。2027 年 3 月 8 日 23:59 太平洋时间失效。恢复 Fable 占用的周额度及整个 5 小时窗口。",
                  "Eligible Max, Ultra and Premium Team or legacy seat-based Enterprise accounts at the Nov 9, 2026, 10 am PT cutoff received 1, 2 or 3 resets for under 6, 6–12 or over 12 months since first billing. Use by Mar 8, 2027 at 11:59 pm PT to restore Fable’s weekly spend and the entire five-hour window.",
                  "核对卡片", "Check resets", "https://claude.ai/settings/usage",
                  "https://support.claude.com/en/articles/17506494-claude-fable-5-2-launch-offers",
                  icon: .time),
            .init(.web, "好友体验券与邀请积分", "Guest passes and rewards",
                  "从账号的 Guest Pass 邀请链接领取，通常仅限从未试用或付费的新用户，每人 1 次 Pro 体验 7 天。到期未取消会续费。名额与期限看活动，常规奖励积分一般 90 天失效。2026 节日活动向指定地区网页订阅满 31 天的 Max、Ultra 另赠 1、2 张，好友转付费后可获 10 美元使用积分，有效期 1 年。",
                  "Guest links typically give first-time users one seven-day Pro trial. It renews unless canceled. Check pass counts and deadlines in the offer. Standard reward credits usually last 90 days. The 2026 holiday offer gives eligible Max and Ultra web subscribers of 31+ days one or two extra passes respectively and $10 in credits valid for a year after a friend pays.",
                  "体验券条款", "Pass terms", "https://www.anthropic.com/legal/guest-pass-terms",
                  "https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion",
                  icon: .gift,
                  visual: .table(.init("类型", "Offer", "权益", "Benefit", "限制与期限", "Terms"), [
                      .init("好友体验券", "Guest Pass", "7 天 Pro", "7 days of Pro", "通常限从未试用且从未付费的新用户通过 Guest Pass 链接领取一次，未取消会续费", "Usually one trial via guest link for users with no prior trial or paid plan. Renews unless canceled."),
                      .init("常规邀请", "Standard referral", "奖励积分", "Reward credits", "通常 90 天有效", "Usually valid for 90 days"),
                      .init("2026 节日邀请", "2026 holiday referral", "Max 加 1 张，Ultra 加 2 张", "1 extra for Max, 2 for Ultra", "限指定地区网页订阅满 31 天的用户，好友转付费后可获 $10 积分，1 年有效", "Eligible regions and 31+ days of web subscription. A friend converting to paid can earn you $10 in credits, valid for a year.")
                  ], note: .init("在活动页核对名额和期限。", "Check the offer for pass counts and deadlines."))),
            .init(.web, "Claude Code 节日贴纸", "Claude Code holiday stickers",
                  "2026 年节日信中的领取入口面向年满 18 岁的 Pro、Max、Ultra 和 Team 用户，含试用。每人 1 份，最迟 2027 年 1 月 3 日，受库存及配送地区限制。第三方 Brilliant 处理收件信息和配送。",
                  "The 2026 holiday letter offers one pack per adult aged 18+ on Pro, Max, Ultra or Team, including trials. Order by Jan 3, 2027 while available in supported destinations. Third-party provider Brilliant handles shipping details and delivery.",
                  "领取说明", "Offer details", "https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion",
                  icon: .gift),
            .init(.web, "兑换获赠订阅", "Redeem a gift subscription",
                  "用邮件链接或在网页输入礼品码，购买后 365 天内兑换，不能叠加。移动商店订阅须先到期。网页同档赠礼通常抵后续账单，升档赠礼通常立即生效，到期后原订阅可能自动恢复扣费。",
                  "Follow the email link or enter a code online within 365 days of purchase. Gifts cannot stack. App store subscriptions must end first. Same-tier web gifts usually credit future invoices. Higher tiers typically start immediately and the original paid plan may resume afterward.",
                  "兑换入口", "Gift redemption", "https://claude.ai/gift/redeem",
                  "https://support.claude.com/en/articles/12938695-how-to-redeem-a-claude-gift-subscription",
                  icon: .gift)
        ])

        static let institutions = GuideSection("开源、科研与机构优惠", "Open source, research and organizations", symbol: "graduationcap", [
            .init(.web, "初创公司会员福利", "Claude Startups offers",
                  "现有会员可查看合作公司提供的工具折扣和抵扣金，合计价值最高 45,000 美元。每项须单独核对领取条件和期限，不能视为 Claude API 余额。本轮名额已满，下一轮以计划页为准。",
                  "Members can review partner tool discounts and credits worth up to $45,000 combined. Check each offer for activation and expiry. These offers do not represent Claude API funds. The current cohort is full. Check the program page for new openings.",
                  "会员权益", "Member offers", "https://platform.claude.com/claude-startups-program/offers",
                  "https://claude.com/programs/startups",
                  icon: .store),
            .init(.web, "开源贡献者免费 Ultra", "Ultra for open source",
                  "符合条件的开源维护者、活跃贡献者和社区建设者可申请 6 个月免费 Ultra。例如过去 12 个月有至少 100 个 PR 被他人仓库合并，或自己的仓库合并了至少 20 位外部贡献者的 PR。是否获批以审核为准。",
                  "Eligible maintainers, contributors and community builders can apply for six free months of Ultra. Examples include 100 merged pull requests to other repositories or contributions merged from 20 external contributors in your repository over the last 12 months. Approval is required.",
                  "开源申请", "Apply for OSS", "https://claude.com/contact-sales/claude-for-oss",
                  icon: .code,
                  visual: .table(.init("申请示例", "Examples", "过去 12 个月", "Past 12 months", "统计口径", "What counts"), [
                      .init("贡献他人项目", "Contribute to others", "至少 100 个 PR", "100+ PRs", "他人仓库合并了你的 PR", "Your pull requests merged in others’ repositories"),
                      .init("维护自己的项目", "Maintain a project", "至少 20 位贡献者", "20+ contributors", "你的仓库合并了这些外部贡献者的 PR", "External contributors whose PRs you merged in your repository")
                  ], note: .init("以上是两种示例。符合条件的维护者、活跃贡献者和社区建设者可申请 6 个月免费 Ultra，须经审核。", "These are examples. Eligible maintainers, active contributors and community builders can apply for six free months of Ultra, subject to approval."))),
            .init(.web, "科研团队折扣", "Team for scientists",
                  "高校或非营利研究机构的合格课题负责人可验证申请，名额有限。折扣期 12 个月，Standard 免费，Premium 每席 15 美元/月，到期按届时价格续费。可另领 Team 每月 API 赠金。",
                  "Eligible principal investigators at universities and nonprofit labs can apply for limited places. For 12 months Standard is free and Premium costs $15 per seat per month. Renewal uses then-current prices. Team API grants are separately claimable.",
                  "科研认证", "Science program", "https://claude.com/programs/team-plan-for-scientists",
                  "https://support.claude.com/en/articles/16634237-claude-team-plan-for-scientists",
                  icon: .research,
                  visual: .steps([
                      .init(.research, "验证资格", "Verify eligibility", "限高校或非营利研究机构的合格课题负责人申请，名额有限。", "Eligible principal investigators at universities or nonprofit labs can apply. Places are limited."),
                      .init(.team, "选择席位", "Choose seats", "优惠期 12 个月，Standard 免费，Premium 每席每月 $15。", "For 12 months, Standard is free and Premium costs $15 per seat each month."),
                      .init(.credits, "另领赠金", "Claim grants", "可另领 Team 每月 API 赠金。优惠到期按届时价格续费。", "Claim monthly Team API grants separately. Renewal uses then-current prices.")
                  ])),
            .init(.web, "非营利组织折扣", "Nonprofit pricing",
                  "Team 至少 2 席，最多 150 席可通过 Goodstack 认证。通常每人每月 8 美元，符合条件的中低收入国家组织每人每月 3 美元。含 Claude Code，可另领 Team API 赠金。更大规模需咨询企业方案。",
                  "Teams of 2–150 can verify nonprofit status via Goodstack. Standard nonprofit pricing is $8 per user monthly, or $3 for qualifying organizations in low- and middle-income countries. Claude Code is included. Claim Team API credits separately. Larger groups can request Enterprise terms.",
                  "机构认证", "Verify nonprofit", "https://claude.com/solutions/nonprofits",
                  "https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans",
                  icon: .team)
        ])
    }
}
