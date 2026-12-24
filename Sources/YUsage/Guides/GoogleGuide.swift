// Google One entitlements overlap across products. Reuse the rules, but attach
// readings only to the Agent whose source supplied them.
private enum GooglePages {
    static let plans = "https://one.google.com/about/google-ai-plans/"
    static let plus = "https://support.google.com/googleone/answer/16882689"
    static let pro = "https://support.google.com/googleone/answer/14534406"
    static let ultra = "https://support.google.com/googleone/answer/16286513"
    static let benefits = "https://one.google.com/benefits"
    static let claim = "https://support.google.com/googleone/answer/9003266"
    static let restrictions = "https://support.google.com/googleone/answer/16105039"
    static let family = "https://support.google.com/googleone/answer/9004015"
    static let activity = "https://one.google.com/ai/activity"
    static let credits = "https://support.google.com/googleone/answer/16287445"
    static let reload = "https://support.google.com/googleone/answer/17103110"
    static let gemini = "https://gemini.google.com/"
    static let usage = "https://gemini.google.com/usage"
    static let limits = "https://support.google.com/gemini/answer/16275805"
    static let flow = "https://support.google.com/flow/answer/16526234"
    static let colab = "https://research.google.com/colaboratory/faq.html"
    static let notebook = "https://notebook.google.com/"
    static let antigravity = "https://antigravity.google/docs/plans/"
    static let pricing = "https://antigravity.google/pricing/"
    static let developers = "https://me.developers.google.com/benefits"
    static let developerFAQ = "https://developers.google.com/profile/help/benefits"
    static let studio = "https://aistudio.google.com/docs/google-ai-plans"
    static let billing = "https://ai.google.dev/gemini-api/docs/billing"
}

extension UsageGuide {
    static let gemini: [GuideSection] = [
        .init("Gemini 与 Google One 读数", "Gemini and Google One readings", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "Gemini 对话与工具", "Gemini chats and tools",
                  "个人版每 5 小时恢复，达到周上限后需等周额度恢复。模型、历史对话长度和工具都会影响消耗。在「设置 → 用量限制」看两个时间。Pro 和 Ultra 若开启额外用量，超限后会自动扣 AI 点数。",
                  "Personal usage refreshes every 5 hours until you hit the weekly cap. Models, chat length and tools affect cost. Check both timers in Settings → Usage limits. On Pro or Ultra, enabling extra usage automatically spends AI credits after a limit.",
                  "查看用量", "View usage", GooglePages.usage, GooglePages.limits, GooglePages.pro,
                  icon: .chat),
            .init(.google(.ai), "Google AI 点数", "Google AI credits",
                  "Google One 明细按日期和产品列出增减。Gemini、Flow 和 Antigravity 有各自的基础额度，超出后可能使用同一笔 AI 点数。先核对浏览器和 agy 登录账号及时间，两个余额不要相加。",
                  "Google One records additions and deductions by date and product. Gemini, Flow and Antigravity have separate allowances but may draw on the same credits for extra usage. Compare browser and agy accounts and timestamps. Never add the balances.",
                  "点数明细", "Credit activity", GooglePages.activity, GooglePages.credits,
                  icon: .credits),
            .init(.google(.flow), "Flow 可用点数", "Available Flow credits",
                  "点 Flow 右上角头像看余量。可用总额可能已包含 Google AI 点数，不能再加一次。Flow 专用点数按日或按月恢复，购买的通用点数另有到期日。生成前在提示框的设置中看预计花费。",
                  "Open your Flow profile for the balance. This total may include Google AI credits, so do not add them again. Flow allowances refresh daily or monthly. Purchased AI credits have their own expiry. Check the cost in prompt settings before generating.",
                  "打开 Flow", "Open Flow", "https://flow.google.com/", GooglePages.flow, GooglePages.credits,
                  icon: .video),
            .init(.google(.colab), "Colab 计算单元", "Colab compute units",
                  "在笔记本的资源面板查看计算单元（CCU）及当前消耗速度。硬件不同，每小时扣量不同。余额不是可运行的小时数，也不能换成 AI 点数。GPU 和 TPU 仍受供给限制。",
                  "Check compute units (CCUs) and the current burn rate in the notebook’s Resources panel. Hardware determines units per hour. Units cannot be exchanged for AI credits or guaranteed runtime. GPU and TPU availability varies.",
                  "查看资源", "View resources", "https://colab.research.google.com/notebooks/pro.ipynb", GooglePages.colab,
                  icon: .terminal)
        ]),
        googleOne,
        geminiFeatures,
        aiCredits,
        googleMedia,
        googleNotebook,
        googleDevelopment,
        googleAPI,
        googleCoding,
        googleOrganizations,
        googleWorkspace,
        googleExtras
    ]

    static let antigravity: [GuideSection] = [
        .init("Antigravity 读数", "Antigravity readings", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "模型组额度", "Model group quotas",
                  "同一组的模型合用额度，换组内模型不会重置。网页或桌面端选「设置 → 用量」，CLI 输入 /usage 查看各组余量和倒计时。会话上下文占用与账户剩余额度分开计算。",
                  "Models in one group draw from the same quota. Switching within the group does not reset it. Open Settings → Usage on web or desktop, or run /usage in the CLI for remaining quota and reset timers. Context usage is separate.",
                  "网页版用量", "Open web app", "https://antigravity.google.com/", "https://antigravity.google/docs/cli/commands/usage/", GooglePages.antigravity,
                  icon: .quota),
            .init(.balance, "Google AI 点数", "Google AI credits",
                  "agy 的 /credits 显示本次 CLI 登录的点数。Google One 明细能查各产品扣减。浏览器可能登录了其他账号，同一账号的余额也可能因读取时间而不同，不要与 Gemini 页的读数相加。",
                  "Run /credits in agy for this CLI account. Check deductions by product in Google One. Browser accounts and capture times can differ. Do not add this balance to the reading on the Gemini page.",
                  "点数明细", "Credit activity", GooglePages.activity, "https://antigravity.google/docs/cli/credits/", GooglePages.credits,
                  icon: .credits)
        ]),
        googleCoding,
        aiCredits,
        googleTeams,
        googleOne,
        googleDevelopment,
        googleAPI,
        googleMedia,
        googleNotebook,
        googleExtras
    ]

    private static let googleSubscriptions = GuideCategory(
        "订阅与福利", "Plans and perks", "Google One、家庭共享、赠礼", "Google One, family, gifts",
        highlights: [
            .init("2× / 4×", "2× / 4×", "Plus 与 Pro 相对免费版的算力", "Gemini compute vs Free · Plus / Pro"),
            .init("最多 5 人", "Up to 5", "可添加的同一国家家庭成员", "Family members in your country"),
            .init("12 个月", "12 months", "美国大学生可申请 Pro 试用", "US college Pro trial on request")
        ],
        icon: "gift", googleOne, googleExtras)
    private static let googleCreative = GuideCategory(
        "创作与研究", "Media and research", "Flow、相册、NotebookLM", "Flow, Photos, NotebookLM",
        highlights: [
            .init("50 点/日", "50/day", "Flow 首次生成起发放", "Flow credits from first use"),
            .init("1,000 点/月", "1,000/mo", "Pro 额外 Flow 点数", "Extra Flow credits on Pro"),
            .init("500 本", "500 notebooks", "Pro/Ultra 每人笔记本上限", "NotebookLM per Pro/Ultra user")
        ],
        icon: "layers", googleMedia, googleNotebook)
    private static let googleDeveloper = GuideCategory(
        "开发者福利", "Developer benefits", "Colab、Cloud 抵扣金、课程", "Colab, Cloud credits, courses",
        highlights: [
            .init("200 单元/月", "200 units/mo", "付费 Pro 主账号 Colab", "Colab for paid Pro managers"),
            .init("1 年", "1 year", "每笔 Cloud 月赠抵扣金有效期", "Expiry of each Cloud grant"),
            .init("35 点/月", "35 credits/mo", "Innovators 或 GEAR 学习点数", "Skills for Innovators or GEAR")
        ],
        icon: "coupon", googleDevelopment)

    static let geminiCategories: [GuideCategory] = [
        googleSubscriptions,
        .init("Gemini 与点数", "Gemini and credits", "模型限额、工具、点数规则", "Models, tools, credit rules",
              highlights: [
                  .init("100 万", "1M tokens", "Pro/Ultra 上下文 Token 上限", "Pro / Ultra context limit"),
                  .init("最多 10 个", "Up to 10", "每次提示可附的文件数", "Files per prompt"),
                  .init("每天最多 5 次", "Up to 5/day", "启用自动充值后的扣款上限", "Auto-reload charges if enabled")
              ],
              icon: "stars", geminiFeatures, aiCredits),
        googleCreative,
        googleDeveloper,
        .init("编程与 API", "Coding and API", "Antigravity、AI Studio", "Antigravity, AI Studio",
              highlights: [
                  .init("不限次", "Unlimited", "Antigravity 个人版 Tab 补全", "Personal Antigravity Tab"),
                  .init("每日刷新", "Daily reset", "AI Studio 个人版网页额度", "AI Studio personal web usage"),
                  .init("太平洋时间零点", "Midnight PT", "Gemini API 日限重置", "Gemini API daily request reset")
              ],
              icon: "terminal", googleCoding, googleAPI),
        .init("办公与教育", "Work and school", "Workspace、搜索、学校账号", "Workspace, Search, Education",
              highlights: [
                  .init("最多 100 人", "Up to 100", "Plus 2 TB 起 Meet 参会人数", "Meet users on AI Plus 2 TB+"),
                  .init("500 秒/月", "500 sec/mo", "Pro 的 Vids AI 片段上限", "Vids AI clip limit on Pro"),
                  .init("5 份/4 小时", "5 reports/4h", "教育版 AI Pro 成人深度研究", "Deep Research, Edu Pro adults")
              ],
              icon: "folder", googleWorkspace, googleOrganizations)
    ]

    static let antigravityCategories: [GuideCategory] = [
        .init("编程与点数", "Coding and credits", "模型限额、编程工具、充值", "Models, tools, top-ups",
              highlights: [
                  .init("每周刷新", "Weekly reset", "免费版与 Plus 模型额度", "Free and Plus model limits"),
                  .init("每 5 小时", "Every 5 hours", "付费 Pro 刷新，另有周上限", "Paid Pro, also capped weekly"),
                  .init("可选扣点", "Opt-in", "Pro/Ultra 超额用点数", "Pro/Ultra overage credits")
              ],
              icon: "terminal", googleCoding, aiCredits),
        .init("团队与企业", "Team and Enterprise", "团队席位、预付费、共享额度", "Seats, prepayment, sharing",
              highlights: [
                  .init("5×", "5×", "团队版 Premium 相对标准席位", "Team Premium vs Standard seat"),
                  .init("需管理员开通", "Admin opt-in", "Workspace 按量付费", "Workspace metered billing"),
                  .init("滚动 7 天", "7-day window", "企业版标准与 Plus 共享额度", "Enterprise Std/Plus model pool")
              ],
              icon: "folder", googleTeams),
        googleSubscriptions,
        googleDeveloper,
        .init("API 与云服务", "API and Cloud", "AI Studio、速率、账单", "AI Studio, rates, billing",
              highlights: [
                  .init("按项目共享", "Per project", "Gemini API 模型限额", "Gemini API limits across keys"),
                  .init("12 个月", "12 months", "API 预付余额有效期", "Gemini API prepayment validity"),
                  .init("$300/90天", "$300 / 90d", "Cloud 合资格新客试用金", "Cloud trial for new customers")
              ],
              icon: "cloud", googleAPI),
        googleCreative
    ]

    private static let googleTeams = GuideSection("团队与组织额度", "Team and organization quotas", symbol: "person.2", [
        .init(.plan, "Gemini Team Standard 与 Premium", "Gemini Team Standard and Premium",
              "每席与 Gemini Agent 共用该席的 5 小时和周额度，首次发出请求开始计时。Premium 每席用量为 Standard 的 5 倍。管理员若允许超额，触顶后会自动用团队预付余额，否则等重置。",
              "Each seat shares its own 5-hour and weekly quotas with Gemini agent. Both start at the first prompt. Premium gives 5× Standard usage per seat. At a limit, enabled overages use prepaid team funds automatically. Otherwise wait for reset.",
              "团队规则", "Team plans", "https://antigravity.google/docs/teams/",
              icon: .team, visual: .table(.init("席位", "Seat", "单席用量", "Per seat", "与 Gemini Agent 共享", "Shared with Gemini Agent"), [
                  .init("Standard", "Standard", "基准", "Baseline", "5 小时及周额度", "5-hour and weekly limits"),
                  .init("Premium", "Premium", "5× Standard", "5× Standard", "同样按 5 小时及周计", "Same 5-hour and weekly windows")
              ], note: .init("首次请求开始计时。管理员允许超额时，触顶后自动扣团队预付余额，否则需等重置。", "The first prompt starts both timers. At a limit, enabled overages automatically draw on team prepaid funds. Otherwise wait for reset."))),
        .init(.web, "Workspace 预付费", "Workspace prepaid usage",
              "普通 Workspace 订阅不自动包含 Antigravity。管理员可在 Gemini 管理控制台的 Usage & spend 开启按量付费，单独使用或补充 Team 席位。第三方模型需另行启用，也会消耗预付余额。",
              "Standard Workspace subscriptions do not automatically include Antigravity. Admins can enable prepaid usage alone or alongside Team seats under Usage & spend. Third-party models require separate enablement and draw from prepaid funds.",
              "管理控制台", "Admin console", "https://gemini.admin.google.com/", "https://antigravity.google/docs/workspace/", "https://antigravity.google/docs/teams/",
              icon: .billing, visual: .steps([
                  .init(.settings, "管理员设置", "Admin settings", "在 Gemini 管理控制台打开 Usage & spend。", "Open Usage & spend in the Gemini admin console."),
                  .init(.billing, "按量付费", "Metered usage", "可单独启用，也可补充 Team 席位。", "Enable it alone or alongside Team seats."),
                  .init(.tools, "第三方模型", "Partner models", "需单独开启，也会扣预付余额。", "Enable separately. Usage draws on prepaid funds too.")
              ], note: .init("普通 Workspace 订阅不自动包含 Antigravity。", "A standard Workspace subscription does not include Antigravity automatically."))),
        .init(.web, "Gemini Enterprise 与 Google Cloud", "Gemini Enterprise and Google Cloud",
              "Enterprise Standard 和 Plus 将各席位的自有 Gemini 模型额度合并，按滚动 7 天计算，Gemini 和 Antigravity 共用。纯按量方案无基础额度，按 Token 收费。个人额度条可能隐藏，由管理员查看结算报告。",
              "Enterprise Standard and Plus pool first-party Gemini usage across seats, Gemini and Antigravity over 7 rolling days. Pure pay-as-you-go has no included quota and bills by token. Personal meters may be hidden. Admins can check Cloud Billing reports.",
              "云账单", "Cloud Billing", "https://console.cloud.google.com/billing", "https://antigravity.google/docs/enterprise/", GooglePages.antigravity,
              icon: .cloud)
    ])

    private static let googleOne = GuideSection("Google One 套餐与领取", "Google One plans and claims", symbol: "gift", [
        .init(.web, "可领取权益与试用", "Benefits and trials to claim",
              "用订阅账号打开「权益」，逐张查看领取条件、截止日和已兑换记录。部分福利全家只能领取一次。试用、设备赠送和第三方代付可能少一些权益，领取前核对账单地区及到期续费价格。",
              "Sign in with the subscriber account. Check each benefit’s terms, deadline and redemption history. Some offers are once per family. Trials, device bundles and third-party billing can limit benefits. Check billing region and renewal price first.",
              "我的权益", "My benefits", GooglePages.benefits, GooglePages.claim, GooglePages.restrictions,
              icon: .gift, visual: .steps([
                  .init(.key, "登录", "Sign in", "用订阅账号打开「权益」。", "Open Benefits with the subscriber account."),
                  .init(.gift, "查资格", "Check eligibility", "逐项看领取条件、截止日和兑换记录。", "Check terms, deadlines and redemption history for each offer."),
                  .init(.billing, "核对续费", "Check renewal", "领取前确认账单地区和续费价格。", "Confirm the billing region and renewal price before claiming.")
              ], note: .init("部分福利全家限领一次。试用、设备赠送或第三方代付的权益可能较少。", "Some offers are once per family. Trials, device bundles and third-party billing may limit benefits."))),
        .init(.plan, "免费、Plus、Pro 与 Ultra", "Free, Plus, Pro and Ultra",
              "个人版 Gemini 的额度按计算量分配。以免费版为基准，Plus 为 2 倍，Pro 为 4 倍。Ultra 5x、20x 分别按 Pro 的 5 倍、20 倍计算。它们不代表固定消息数，也不适用于所有产品。高峰时免费版可能先受限。",
              "Personal Gemini limits measure compute. Plus offers 2× the standard allowance and Pro 4×. Ultra 5x and 20x use Pro as the baseline. These ratios do not guarantee message counts or apply to every product. Free users may face peak-time limits first.",
              "对比套餐", "Compare plans", GooglePages.plans, GooglePages.limits,
              icon: .plans, visual: .table(.init("个人版", "Personal plan", "Gemini 算力", "Gemini compute", "对比基准", "Reference plan"), [
                  .init("免费", "Free", "1×", "1×", "基准，高峰时可能先受限", "Baseline. May be limited first at peak times."),
                  .init("Plus", "Plus", "2×", "2×", "免费版", "Free"),
                  .init("Pro", "Pro", "4×", "4×", "免费版", "Free"),
                  .init("Ultra 5x", "Ultra 5x", "5×", "5×", "Pro", "Pro"),
                  .init("Ultra 20x", "Ultra 20x", "20×", "20×", "Pro", "Pro")
              ], note: .init("按计算量分配，不能换算成固定消息数，也不适用于所有产品。", "Limits measure compute. These ratios do not imply fixed message counts or apply to all products."))),
        .init(.plan, "基础存储与 Workspace Individual", "Basic storage and Workspace Individual",
              "Google One Basic 的 100 GB 已包含个人免费 15 GB，开启家庭共享后其余 85 GB 由全家共用。购买纯存储套餐不会自动获得 AI 套餐的开发者抵扣金。另有 Workspace Individual 的 1 TB 可与 Google One 空间叠加。",
              "Google One Basic includes the account’s free 15 GB within 100 GB, leaving 85 GB for the family pool when shared. Storage alone does not unlock developer credits. Workspace Individual’s 1 TB stacks with Google One.",
              "存储方案", "Storage plans", "https://one.google.com/about/plans", "https://support.google.com/googleone/answer/9004014", GooglePages.developerFAQ,
              icon: .storage),
        .init(.web, "云端硬盘、Gmail 与相册空间", "Drive, Gmail and Photos storage",
              "三者合用总空间，已计入免费 15 GB。Plus 为 400 GB 或 2 TB，Pro 通常 5 TB，部分为 10 TB，Ultra 5x / 20x 为 20 / 30 TB。超额会限制上传、备份和邮件，持续 2 年可能触发内容删除。",
              "All three share a total that includes the free 15 GB. Plus has 400 GB or 2 TB, Pro usually 5 TB or sometimes 10 TB, Ultra 5x / 20x have 20 / 30 TB. Overages limit uploads, backups and email. After 2 years over quota, content may be deleted.",
              "空间明细", "Storage usage", "https://one.google.com/storage", GooglePages.plans, GooglePages.pro, "https://support.google.com/googleone/answer/9312312",
              chart: .init("存储空间（TB，不含 Plus 400 GB 档）", "Total storage in TB, excluding the 400 GB Plus plan", [
                  .init("Plus", "Plus", 2),
                  .init("Pro 常规", "Pro typical", 5),
                  .init("Pro 部分账号", "Pro select", 10),
                  .init("Ultra 5x", "Ultra 5x", 20),
                  .init("Ultra 20x", "Ultra 20x", 30)
              ]),
              icon: .storage),
        .init(.web, "家庭共享与成员限制", "Family sharing and exclusions",
              "管理员在 Google One 设置开启共享，最多添加 5 名居住在同一国家的成员。成员先用个人空间，再占共享空间，文件默认私密。Flow 和 Antigravity 用量全家共用。Colab、开发者高级权益、Home 和 YouTube Lite 限管理员。",
              "Enable family sharing in Google One settings for up to 5 members in the same country. Personal storage fills first and files stay private. Flow and Antigravity quotas are shared. Colab, premium developer benefits, Home and YouTube Lite are manager-only.",
              "共享设置", "Sharing settings", "https://one.google.com/settings", GooglePages.family,
              icon: .team, visual: .table(.init("项目", "Benefit", "适用对象", "Who", "共享规则", "Sharing rules"), [
                  .init("添加成员", "Members", "最多 5 人", "Up to 5", "管理员在 Google One 设置开启共享，成员需住在同一国家。", "The manager enables sharing in Google One settings. Members must live in the same country."),
                  .init("存储空间", "Storage", "家庭成员", "Each member", "先用个人空间，再使用共享空间。文件默认私密。", "Personal space fills first, then shared storage. Files stay private by default."),
                  .init("用量", "Usage", "全家共用", "Shared pool", "Flow 和 Antigravity 的限额全家共用。", "The family shares Flow and Antigravity limits."),
                  .init("专属权益", "Exclusions", "仅管理员", "Manager only", "Colab、开发者高级权益、Home 和 YouTube Lite", "Colab, premium developer benefits, Home and YouTube Lite")
              ])),
        .init(.web, "高校学生优惠", "Higher education offers",
              "使用个人账号和有效付款方式，通过 SheerID 验证。符合条件的美国高校学生可申请 12 个月 Pro 试用。部分地区有 Plus、Pro 折扣或 YouTube 学生组合。Pro 学生优惠通常每年复验，最多 4 年，结束后一般按原价续费。",
              "Use a personal account, eligible payment method and SheerID. Eligible US students can apply for a 12-month Pro trial. Regional offers include Plus or Pro discounts and YouTube student bundles. Pro discounts generally require annual checks for up to 4 years, then renew at standard rates.",
              "查看资格", "Check eligibility", "https://one.google.com/ai-student", "https://support.google.com/googleone/answer/17422238",
              icon: .school)
    ])

    private static let geminiFeatures = GuideSection("Gemini 功能限额", "Gemini feature limits", symbol: "square.grid.2x2", [
        .init(.plan, "模型与上下文窗口", "Models and context size",
              "免费、Plus、Pro 和 Ultra 单次可处理的上下文分别为 32K、128K、100 万和 100 万 Token。Plus 有 Helium，Pro 增加 Neon，Ultra 提高 Carbon 等模型的可用量。长对话会重复读取历史，换主题时可另开对话。",
              "Free, Plus, Pro and Ultra context windows are 32K, 128K, 1M and 1M tokens. Plus includes Helium, Pro adds Neon, and Ultra expands access to models such as Carbon. Start a new chat for new topics to avoid reprocessing long histories.",
              "功能对照", "Feature limits", GooglePages.limits, GooglePages.plans,
              icon: .quota, visual: .table(.init("套餐", "Plan", "上下文上限", "Context limit", "模型权益", "Model access"), [
                  .init("免费", "Free", "32K Token", "32K tokens", "基础上下文窗口", "Base context window"),
                  .init("Plus", "Plus", "128K Token", "128K tokens", "可用 Helium", "Includes Helium"),
                  .init("Pro", "Pro", "100 万 Token", "1M tokens", "新增 Neon", "Adds Neon"),
                  .init("Ultra", "Ultra", "100 万 Token", "1M tokens", "提高 Carbon 等模型的用量", "Higher limits for Carbon and other models")
              ], note: .init("以上为单次处理上限。长对话会重复读取历史，换主题时可另开对话。", "Limits apply per prompt. Start a new chat for new topics to avoid reprocessing long histories."))),
        .init(.plan, "附件、代码库与音视频", "Attachments, code and media",
              "一次提示最多附 10 个文件，单个视频上限 2 GB，其他文件 100 MB。视频合计 5 分钟、音频 10 分钟，Pro 和 Ultra 提至 1 小时、3 小时。每个聊天可加 1 个代码目录或 GitHub 仓库，最多 5,000 个文件且合计不超 100 MB。上传另受滚动限制。",
              "Attach up to 10 files per prompt, 2 GB per video or 100 MB per other file. Total video / audio limits are 5 / 10 minutes, or 1 / 3 hours on Pro and Ultra. A chat accepts one code folder or GitHub repo up to 5,000 files and 100 MB total. Rolling upload limits also apply.",
              "附件规则", "File limits", "https://support.google.com/gemini/answer/14903178",
              chart: .init("每次提示的音频总时长上限（分钟）", "Total audio limit per prompt (minutes)", [
                  .init("免费 / Plus", "Free / Plus", 10),
                  .init("Pro / Ultra", "Pro / Ultra", 180)
              ]),
              icon: .file),
        .init(.web, "任务、定时执行与每日简报", "Tasks, schedules and Daily brief",
              "任务面向受支持地区开启历史记录的成年人，与持续 Agent 对话共享计算额度。最多同时运行 15 个任务，满额时定时任务也不会执行。个人 AI 付费方案可在菜单管理最多 10 项有效日程。每日简报按地区逐步并入 Agent 对话。",
              "Tasks require an adult account, History and a supported region. They share compute with ongoing agent chat. At 15 running tasks, even scheduled runs stop. Personal AI plans support 10 active schedules in the menu. Daily brief is moving into agent chat where available.",
              "管理任务", "Open Gemini", GooglePages.gemini, "https://support.google.com/gemini/answer/17094507", "https://support.google.com/gemini/answer/16316416", GooglePages.limits,
              icon: .calendar, visual: .table(.init("类型", "Type", "上限", "Limit", "使用条件", "Conditions"), [
                  .init("同时运行", "Running tasks", "15 项", "15 tasks", "与持续 Agent 对话共用算力。满额时定时任务也无法运行。", "Shares compute with ongoing agent chat. Scheduled tasks also stop at the cap."),
                  .init("有效日程", "Schedules", "10 项", "10 active", "个人 AI 付费方案可在菜单管理。", "Paid personal AI subscribers can manage schedules in the menu.")
              ], note: .init("任务限受支持地区开启历史记录的成年人。每日简报正按地区逐步并入 Agent 对话。", "Tasks require an adult account, History and a supported region. Daily brief is moving into agent chat by region."))),
        .init(.web, "Deep Research、Canvas 与学习工具", "Deep Research, Canvas and study tools",
              "各档个人账号均可使用深度研究、Canvas、技能、故事书、测验、抽认卡和音频概览。深度研究反复搜索、推理，比短问答消耗更多，高峰时免费账号可能暂不可用。在用量页看剩余算力。",
              "All tiers offer Deep Research, Canvas, skills, storybooks, quizzes, flashcards and audio overviews. Repeated searches and reasoning make research costlier than short chats. Free accounts may lose access at busy times. Check usage for remaining capacity.",
              "用量限制", "Usage limits", GooglePages.usage, GooglePages.limits, "https://support.google.com/gemini/answer/15719111",
              icon: .research),
        .init(.web, "图片、视频与音乐生成", "Image, video and music generation",
              "各档可用 Nano Banana 生成和编辑图片、生成音乐。视频需 Plus 或以上方案，模型以界面为准。视频通常耗量最高。这里使用 Gemini 的计算额度，不能按 Flow 每月点数推算可生成的次数。",
              "All tiers offer Nano Banana image creation and editing, plus music generation. Video requires Plus or higher. Check the model picker for availability. Video typically uses the most compute. Monthly Flow credits do not predict how many Gemini generations remain.",
              "打开 Gemini", "Open Gemini", GooglePages.gemini, GooglePages.limits, GooglePages.plans,
              icon: .image)
    ])

    private static let aiCredits = GuideSection("AI 点数与额外消费", "AI credits and extra spending", symbol: "creditcard", [
        .init(.web, "扣减、到期与降级", "Deductions, expiry and downgrades",
              "Gemini 或 Antigravity 超额使用时，按模型价格与请求复杂度扣点。工具失败后点数回补可能延迟。每笔有效期以获得时条款为准，降至不支持购买的方案仍可在支持的产品用完有效余额。",
              "Gemini and Antigravity overages depend on model pricing and request complexity. Failed jobs can take time to credit back. Check expiry for each grant. If you downgrade, unexpired purchased credits remain usable in supported products.",
              "收支记录", "Activity", GooglePages.activity, GooglePages.credits, GooglePages.antigravity,
              icon: .time),
        .init(.web, "家庭点数和两个刷新日", "Family credits and two refresh dates",
              "开启共享后，成员可在应用内选择使用家庭点数。家人能看到每位成员的总用量，不显示具体操作。若同时有个人和家庭方案，显示的额度可包含两者，各自刷新，个人用量不会共享。",
              "Members can opt into shared credits in supported apps. The family sees each member’s totals, not individual actions. With both personal and family plans, balances can combine but refresh separately. Personal usage stays private.",
              "家庭用量", "Family activity", GooglePages.activity, GooglePages.credits, GooglePages.reload,
              icon: .team),
        .init(.web, "一次性加购与自动充值", "One-time top-ups and auto-reload",
              "只有符合条件的 Pro 或 Ultra 管理员能加购。Plus、日本、Apple 代扣、Pixel Pass 和第三方订阅不支持。满 18 岁且已买过点数才可设自动充值。低于阈值会真实扣款，每日最多自动充值 5 次，可到点数页取消。",
              "Only eligible Pro or Ultra managers can buy credits. Plus, Japan, Apple billing, Pixel Pass and third-party subscriptions are excluded. After a first purchase, adults can opt into auto-reload. Falling below the threshold triggers a charge, up to 5 times daily. Manage it on the credits page.",
              "充值设置", "Credit settings", "https://one.google.com/ai/credits", GooglePages.reload, GooglePages.credits,
              icon: .billing, visual: .table(.init("操作", "Action", "资格或上限", "Eligibility or cap", "条件", "Conditions"), [
                  .init("加购点数", "Buy credits", "Pro / Ultra", "Pro / Ultra", "仅限符合条件的管理员。Plus、日本、Apple 代扣、Pixel Pass 和第三方订阅均不支持。", "Only eligible managers. Excludes Plus, Japan, Apple billing, Pixel Pass and third-party subscriptions."),
                  .init("设置自动充值", "Auto-reload", "年满 18 岁", "Age 18+", "须已购买过点数，可在点数页取消。", "Requires a previous credit purchase. Cancel on the credits page."),
                  .init("自动扣款", "Charges", "每日最多 5 次", "Up to 5/day", "开启后，余额低于阈值会实际扣款。", "When enabled, a low balance below the threshold triggers a real charge.")
              ]))
    ])

    private static let googleMedia = GuideSection("Flow、音乐与影像", "Flow, music and media", symbol: "film", [
        .init(.web, "Flow 每日与每月额度", "Flow daily and monthly grants",
              "所有用户从首次生成起每天有 50 点。Plus、Pro、Ultra 5x、Ultra 20x 每月另有 200、1,000、10,000、25,000 点。日额度次日恢复，月额度按账期开始日恢复，两者均不结转。家庭共享时留意全组消耗。",
              "The first generation starts a daily allowance of 50. Plus, Pro, Ultra 5x and Ultra 20x add 200, 1,000, 10,000 and 25,000 Flow credits monthly. Daily grants refresh the next day and monthly grants at the billing cycle start. Neither rolls over. Family usage is shared.",
              "Flow 明细", "Flow activity", GooglePages.activity, GooglePages.flow, GooglePages.plans, GooglePages.family,
              icon: .credits, visual: .table(.init("适用对象", "Plan", "Flow 点数", "Flow credits", "刷新时间", "Reset"), [
                  .init("所有用户", "All users", "50 点/日", "50/day", "首次生成起，次日恢复", "Starts at first generation, resets the next day"),
                  .init("Plus", "Plus", "另加 200 点/月", "+200/month", "账期开始日", "Start of billing cycle"),
                  .init("Pro", "Pro", "另加 1,000 点/月", "+1,000/month", "账期开始日", "Start of billing cycle"),
                  .init("Ultra 5x", "Ultra 5x", "另加 10,000 点/月", "+10,000/month", "账期开始日", "Start of billing cycle"),
                  .init("Ultra 20x", "Ultra 20x", "另加 25,000 点/月", "+25,000/month", "账期开始日", "Start of billing cycle")
              ], note: .init("日额度与月额度均不结转。家庭共享时请留意全组消耗。", "Neither allowance rolls over. With family sharing, check the group’s total usage."))),
        .init(.plan, "Flow 视频生成与放大", "Flow video and upscaling",
              "以 Omni Flash 1.2 为例，前 10 秒按 360p 每秒 1 点、720p 每秒 3 点，订阅用户做第 11 至 15 秒时这部分单价翻倍。Ultra 放大到 4K，前 10 秒共 50 点，之后每秒再加 5 点。费用以生成前设置为准。",
              "For example, Omni Flash 1.2 costs 1 credit/sec at 360p or 3 at 720p for the first 10 seconds. Subscribers pay double for seconds 11–15. Ultra 4K upscaling costs 50 credits for up to 10 seconds, then 5 per extra second. Check settings first.",
              "点数价目", "Credit rates", GooglePages.flow,
              icon: .video, visual: .table(.init("分辨率", "Resolution", "前 10 秒", "First 10 sec", "后续计费", "Later charges"), [
                  .init("360p", "360p", "1 点/秒", "1 credit/sec", "订阅用户第 11–15 秒单价翻倍", "Subscribers pay double for seconds 11–15"),
                  .init("720p", "720p", "3 点/秒", "3 credits/sec", "订阅用户第 11–15 秒单价翻倍", "Subscribers pay double for seconds 11–15"),
                  .init("Ultra 放大至 4K", "Ultra 4K upscale", "共 50 点", "50 credits total", "之后每秒另加 5 点", "5 additional credits per second")
              ], note: .init("以 Omni Flash 1.2 为例，实际费用请在生成前查看设置。", "Example for Omni Flash 1.2. Check the actual price in settings before generating."))),
        .init(.plan, "Flow 低优先级生成", "Lower priority in Flow",
              "Veo 3.1 Lite 每段 4、6 或 8 秒的 720p 视频通常收 10 点，Ultra 收 5 点。Ultra 20x 付费人可查看低优先级模式，符合条件时为 0 点。免费用户在高峰时段可能无法生成视频。",
              "A 4, 6 or 8 second 720p Veo 3.1 Lite clip costs 10 credits, or 5 on Ultra. Eligible Ultra 20x subscribers and plan managers can use Lower Priority mode for 0 credits. Free video generation may be unavailable at peak times.",
              "模式限制", "Mode limits", GooglePages.flow,
              icon: .speed),
        .init(.web, "Flow Music 独立点数", "Separate Flow Music credits",
              "使用订阅账号登录并授权校验会员。免费版有每日补充，Plus、Pro、Ultra 分别含 Starter、Plus、Member，每月 3,000、10,000、30,000 点，最多同时生成 8、12、16 项。付费用户可另购，不能与 AI 点数互换。",
              "Sign in and allow membership verification. Free includes daily refills. Plus, Pro and Ultra include Starter, Plus and Member with 3,000, 10,000 and 30,000 credits per month and 8, 12 or 16 concurrent generations. Paid members can buy packs. AI credits are separate.",
              "打开音乐", "Flow Music", "https://www.flowmusic.app/", "https://www.flowmusic.app/pricing", GooglePages.plus,
              chart: .init("Flow Music 每月专用点数（点）", "Monthly Flow Music credits by Google AI plan", [
                  .init("Plus", "Plus", 3000),
                  .init("Pro", "Pro", 10000),
                  .init("Ultra", "Ultra", 30000)
              ]),
              icon: .music),
        .init(.web, "Google 相册转视频与 Remix", "Photos animations and Remix",
              "在支持地区的手机或平板上打开相册的创作工具。照片转视频和风格改编受每日次数限制，Plus、Pro、Ultra 逐档增加。家庭成员各有每日额度，不能借用他人余量。实际次数看设备提示。",
              "Open creation tools in Photos on a supported phone or tablet. Photo to video and Remix have daily limits that rise through Plus, Pro and Ultra. Each family member has their own daily allowance. Check the device for availability and counts.",
              "Google 相册", "Photos", "https://photos.google.com/", GooglePages.pro, GooglePages.plans,
              icon: .image)
    ])

    private static let googleNotebook = GuideSection("Gemini Notebook（NotebookLM）", "Gemini Notebook (NotebookLM)", symbol: "book.closed", [
        .init(.web, "笔记本问答、音频与报告", "Notebook chat, audio and reports",
              "在「设置 → 用量」查 5 小时和周额度。Plus 和 Pro 为标准用量的 2 倍和 4 倍，Ultra 为 Pro 的 5 或 20 倍。Studio 会预估音频概览等生成消耗。用尽后网页版可选稍后生成。首次加来源时系统自动生成的内容不扣限额。",
              "Check Settings → Usage for 5-hour and weekly limits. Plus and Pro offer 2× and 4× standard compute. Ultra offers 5× or 20× Pro. Studio previews costs for audio and other outputs. On web, choose Generate later when capped. Automatic first-source outputs do not count.",
              "打开笔记本", "Notebooks", GooglePages.notebook, "https://support.google.com/gemininotebook/answer/17670842", "https://support.google.com/gemininotebook/answer/16213268",
              icon: .book),
        .init(.plan, "笔记本数量、来源与共享", "Notebook, source and sharing limits",
              "免费、Plus、Pro、Ultra 每人最多 100、200、500、500 本，每本普通来源上限 50、100、300、500 至 600 个。笔记类来源另计，分别为 500、500、500、600 个。共享不增加协作者的来源上限。部分旧版日、月额度按 24 小时、30 天重置。",
              "Free, Plus, Pro and Ultra allow 100, 200, 500 and 500 notebooks per user. Non-note sources per notebook are capped at 50, 100, 300 and 500–600. Note sources allow 500, 500, 500 and 600. Sharing does not raise limits. Daily or monthly quotas, where shown, reset after 24 hours or 30 days.",
              "来源上限", "Source limits", "https://support.google.com/gemininotebook/answer/16213268",
              icon: .file, visual: .table(.init("套餐", "Plan", "每人笔记本上限", "Notebooks per user", "每本来源上限（普通 / 笔记）", "Sources per notebook (other / notes)"), [
                  .init("免费", "Free", "100 本", "100", "50 / 500", "50 / 500"),
                  .init("Plus", "Plus", "200 本", "200", "100 / 500", "100 / 500"),
                  .init("Pro", "Pro", "500 本", "500", "300 / 500", "300 / 500"),
                  .init("Ultra", "Ultra", "500 本", "500", "500 至 600 / 600", "500–600 / 600")
              ], note: .init("笔记类来源单独计算。共享不增加协作者的来源上限。部分旧版日、月额度分别按 24 小时、30 天重置。", "Note sources count separately. Sharing does not increase collaborators’ limits. Legacy daily and monthly allowances reset after 24 hours and 30 days respectively."))),
        .init(.plan, "高级共享与组织许可", "Advanced sharing and organization licenses",
              "自定义聊天和分析向所有档位开放，付费方案增加高级共享。学校或公司账号以 Workspace 许可证为准。管理员通过 Cloud 授权的合资格企业版，音视频概览和报告等生成上限可提升至 5 倍或更多。",
              "Custom chat and analytics are available to all. Paid plans add advanced sharing. Work and school access depends on Workspace licensing. Eligible enterprise licenses assigned through Cloud can offer 5× or more audio and video overviews, reports and other outputs.",
              "许可说明", "Compare licenses", "https://support.google.com/gemininotebook/answer/16213268", "https://support.google.com/gemininotebook/answer/16337734",
              icon: .link)
    ])

    private static let googleDevelopment = GuideSection("Colab 与开发者权益", "Colab and developer benefits", symbol: "terminal", [
        .init(.web, "Colab 每月发放与叠加", "Colab grants and stacking",
              "支持地区的成年付费管理员自动获得每月计算单元。Plus 50、Pro 200、Ultra 5x 1,000、Ultra 20x 2,000。试用、仅存储套餐和共享成员不含。按权益生效日每月发放，与同账号 Colab Pro 或 Pro+ 合并余额，发放日可不同。",
              "Eligible adult paid plan managers automatically get monthly units. Plus gets 50, Pro 200, Ultra 5x 1,000 and Ultra 20x 2,000. Trials, storage-only plans and shared members are excluded. Grants follow the entitlement date and stack with Colab Pro or Pro+ on independent schedules.",
              "订阅与资源", "Colab plans", "https://colab.research.google.com/signup", GooglePages.plans, GooglePages.colab, GooglePages.family,
              icon: .quota, visual: .table(.init("来源", "Source", "每月计算单元", "Monthly units", "发放与叠加", "Grant and stacking rules"), [
                  .init("Plus / Pro", "Plus / Pro", "50 / 200", "50 / 200", "按权益生效日自动发放", "Automatic from the activation date"),
                  .init("Ultra 5x / 20x", "Ultra 5x / 20x", "1,000 / 2,000", "1,000 / 2,000", "按权益生效日自动发放", "Automatic from the activation date"),
                  .init("Colab Pro / Pro+", "Colab Pro / Pro+", "可叠加", "Stackable", "同账号合并余额，发放日可不同。", "Balances combine on the same account. Grant dates may differ.")
              ], note: .init("Google AI 每月赠送的计算单元限支持地区的成年付费管理员。试用、纯存储套餐和共享成员不含。", "Monthly Google AI grants are for adult paid managers in supported regions. Trials, storage-only plans and shared members are excluded."))),
        .init(.plan, "Colab 运行时与额外购买", "Colab runtime and add-ons",
              "免费 GPU 使用受限，付费方案优先，Ultra 还支持更长后台运行。资源、闲置和余额都会影响连接，单位耗尽可能中断运行。另购按量计算单元需付费，独立订阅在原购买渠道管理，到期以账号明细为准。",
              "Free GPU use is limited. Paid plans get priority and Ultra includes longer background execution. Capacity, idleness or depleted units can interrupt a runtime. Pay As You Go units cost extra. Manage separate subscriptions where purchased and check account-specific expiry.",
              "运行限制", "Runtime limits", GooglePages.colab, GooglePages.ultra,
              icon: .speed),
        .init(.web, "领取每月 Google Cloud 抵扣金", "Claim monthly Google Cloud credits",
              "Pro、Ultra 5x、Ultra 20x 主订阅人每月分别有 10、40、100 美元。用同一账号建立 Developer Program 资料，选择结算账号并兑换。按首次激活日逐月发放，每笔有效 1 年。AI Studio 的领取入口对应同一笔，Plus 和共享成员没有。",
              "Pro, Ultra 5x and Ultra 20x primary subscribers get US$10, $40 and $100 monthly. Create a Developer Program profile with the same account and redeem to a billing account. Grants recur from first activation and last a year each. AI Studio offers the same grant. Plus and shared members are excluded.",
              "开发者权益", "My benefits", GooglePages.developers, GooglePages.developerFAQ, GooglePages.studio,
              chart: .init("主订阅人每月可领的 Cloud 抵扣金（美元）", "Monthly Cloud credits for plan owners (USD)", [
                  .init("Pro", "Pro", 10),
                  .init("Ultra 5x", "Ultra 5x", 40),
                  .init("Ultra 20x", "Ultra 20x", 100)
              ]),
              icon: .gift),
        .init(.web, "Cloud 抵扣范围与账单", "Eligible Cloud services and billing",
              "打开结算账号的抵扣金与报告，确认 Gemini API、AI Studio、Firebase、Maps 等符合条件的用量是否已抵扣。以美元发放，兑换时按当日汇率换算。超出可用余额或不适用的项目仍可能收费。",
              "Check credits and reports in the linked billing account for eligible Gemini API, AI Studio, Firebase and Maps charges. Grants convert from USD at redemption. Ineligible usage and charges above available credits can still cost money.",
              "Cloud 账单", "Cloud Billing", "https://console.cloud.google.com/billing", GooglePages.developerFAQ, GooglePages.billing,
              icon: .billing),
        .init(.web, "自动抵扣与兑换码", "Auto-apply and promo codes",
              "勾选 Always use this billing account 后，未兑和将来发放的有效抵扣金自动用于该结算账号，否则每月手动领。已绑定金额无法转移。若显示兑换码，用 Cloud 兑换页选择唯一结算账号。没有选项时请管理员核对兑换权限。",
              "Always use this billing account automatically applies eligible outstanding and future credits. Otherwise redeem each month. Applied grants cannot move. If shown a code, redeem it to one Cloud Billing account. Ask your billing admin about redemption permissions if none appear.",
              "兑换码入口", "Redeem a code", "https://console.cloud.google.com/billing/redeem", GooglePages.developerFAQ,
              icon: .credits, visual: .table(.init("操作", "Option", "领取方式", "Redemption", "适用规则", "Conditions"), [
                  .init("自动抵扣", "Auto-apply", "勾选绑定", "Opt in", "选中 Always use this billing account，未兑及今后发放的有效抵扣金自动计入该账号。", "Select Always use this billing account to apply eligible unclaimed and future grants automatically."),
                  .init("手动领取", "Manual", "每月一次", "Monthly", "未勾选时，每月手动领取。", "Redeem each month if you leave the option unchecked."),
                  .init("兑换码", "Promo code", "单个账号", "One account", "如有兑换码，在 Cloud 兑换页选择一个结算账号。", "If given a code, select one billing account on the Cloud redemption page.")
              ], note: .init("绑定后金额不可转移。若没有兑换选项，请管理员核对权限。", "Applied credits cannot be moved. Ask the billing admin to check permissions if no redemption option appears."))),
        .init(.web, "Google Skills 与实验室活动", "Google Skills and codelabs",
              "免费 Developer Program 会员加入 Google Cloud Innovators 或 GEAR，可获每月 35 个 Google Skills 学习点数。部分实验和活动另发体验金，无需付款方式，每项限领一次，受名额及领取期限制。学习点数不能充抵 API 账单。",
              "Free Developer Program members joining Google Cloud Innovators or GEAR get 35 Google Skills learning credits each month. Eligible codelabs and events offer separate one-time grants without a payment method, subject to availability and claim windows. Learning credits do not pay API bills.",
              "我的社区", "Communities", "https://developers.google.com/profile/u/me/my-community", GooglePages.developerFAQ,
              icon: .school),
        .init(.plan, "旧版开发者 Premium", "Legacy Developer Program Premium",
              "独立 Premium 和 Enterprise 已停止新购与续订。旧 Premium 年付用户按剩余账期保留原权益，最晚至 2027-09-18。认证券、专家咨询和无限 Google Skills 属旧版权益，不能计入 Google AI Pro 或 Ultra。",
              "Standalone Premium and Enterprise are closed to new subscriptions and renewals. Existing annual Premium benefits last through the current term, no later than 2027-09-18. Certification vouchers, expert sessions and unlimited Google Skills are legacy benefits excluded from AI Pro and Ultra.",
              "旧版规则", "Legacy terms", GooglePages.developerFAQ,
              icon: .plans),
        .init(.web, "Firebase Studio 旧工作区", "Existing Firebase Studio workspaces",
              "套餐页列出的 30 个工作区是旧上限。Firebase Studio 已停止注册和新建工作区。现有项目请在 2027-03-22 停用前导出或迁移。已部署的 Firebase 服务和对应费用独立。",
              "The 30 workspaces listed in plan benefits are a legacy cap. Firebase Studio has closed signups and workspace creation. Export or migrate existing projects before shutdown on 2027-03-22. Deployed Firebase services and their charges continue separately.",
              "迁移说明", "Migration guide", "https://firebase.google.com/docs/studio/migrating-project", "https://firebase.google.com/support/release-notes/firebase-studio", GooglePages.pro,
              icon: .cloud)
    ])

    private static let googleAPI = GuideSection("AI Studio、Gemini API 与 Cloud", "AI Studio, Gemini API and Cloud", symbol: "cloud", [
        .init(.web, "AI Studio 网页额度", "AI Studio web allowance",
              "用个人账号在 Playground 和 Build 试用模型，每天恢复。付费 Pro 提高每日限额，可用 Neon，Ultra 进一步提高并开放 Carbon。试用和赠送方案可能只有基础模型。调用托管 Agent 或选用付费密钥会进入 API 计费。",
              "Personal Playground and Build allowances reset daily. Paid Pro raises the daily quota and adds Neon. Ultra adds Carbon and higher limits. Trials and bundles may offer only basic models. Managed agents require paid API access, and selecting a paid key enables API billing.",
              "打开 AI Studio", "AI Studio", "https://aistudio.google.com/", GooglePages.studio, GooglePages.billing,
              icon: .tools),
        .init(.web, "Gemini API 项目速率", "Gemini API project limits",
              "同一项目的密钥共用各模型限额，任一项触顶即可暂停。看每分钟请求数（RPM）、输入 Token 数（TPM）和每日请求数（RPD），日限按太平洋时间零点重置。部分模型另限图片或每日 Token，部分账号还受滚动 10 分钟支出限制。",
              "Keys in a project share model limits. Hitting any one can pause requests. Check requests per minute (RPM), input tokens per minute (TPM) and daily requests (RPD). RPD resets at midnight Pacific. Image, daily token or rolling 10-minute spend limits may also apply.",
              "项目限额", "Rate limits", "https://aistudio.google.com/rate-limit?timeRange=last-28-days", "https://ai.google.dev/gemini-api/docs/rate-limits",
              icon: .speed, visual: .table(.init("指标", "Metric", "时间窗口", "Window", "计算内容", "What counts"), [
                  .init("RPM", "RPM", "每分钟", "Per minute", "请求次数", "Requests"),
                  .init("TPM", "TPM", "每分钟", "Per minute", "输入 Token 数", "Input tokens"),
                  .init("RPD", "RPD", "每日", "Per day", "请求次数，太平洋时间零点重置", "Requests, reset at midnight Pacific")
              ], note: .init("同一项目的密钥共用各模型限额，任一项触顶即可暂停。部分模型另限图片或每日 Token，部分账号还受滚动 10 分钟支出限制。", "Keys in a project share each model’s limits. Any cap can pause requests. Some models limit images or daily tokens. Some accounts also have rolling 10-minute spend caps."))),
        .init(.web, "API 调用量与计费档位", "API usage and billing tiers",
              "在 AI Studio 按项目核对用量。免费层仅含部分模型和有限调用。付费层按模型、输入输出、缓存与工具分别定价。付费 Tier 1 至 3 取决于结算账号的充值或付款历史，和 Google AI 订阅档位分开。",
              "Filter API usage by project. The free tier covers limited calls to select models. Paid rates vary by model, input, output, cache and tools. Paid tiers 1–3 depend on Cloud Billing deposits or payment history, independently of a Google AI subscription.",
              "API 用量", "API usage", "https://aistudio.google.com/usage", "https://ai.google.dev/gemini-api/docs/pricing", "https://ai.google.dev/gemini-api/docs/rate-limits",
              icon: .activity),
        .init(.web, "API 预付、后付与赠金额度", "API prepay, postpay and grants",
              "结算页分列开发者抵扣金、到期日和付费余额。预付通常首充至少 5 美元，有正余额才会先用适用的 Cloud 抵扣金。预付款 12 个月到期，归零会暂停关联项目，开启自动充值则可能扣款。后付按实际费用结算。",
              "Billing shows promotional credits, expiry and paid funds. Prepay usually starts at US$5. Eligible Cloud grants are used first while paid funds remain positive. Prepaid funds expire after 12 months. Zero pauses linked projects. Auto-reload may charge you. Postpay bills accrued costs.",
              "余额与到期", "Billing", "https://aistudio.google.com/billing", GooglePages.studio, GooglePages.billing,
              icon: .billing, visual: .table(.init("资金来源", "Source", "计费规则", "Billing rule", "使用条件", "Conditions"), [
                  .init("预付余额", "Prepaid", "12 个月到期", "12-month expiry", "首次通常至少 5 美元。余额归零会暂停关联项目，开启自动充值可能扣款。", "First top-up usually starts at US$5. Zero pauses linked projects. Auto-reload may charge you."),
                  .init("Cloud 抵扣金", "Cloud grants", "优先抵扣", "Applied first", "预付余额大于零时，才先用适用的抵扣金。", "Eligible grants apply first only while the prepaid balance is positive."),
                  .init("后付费", "Postpaid", "按实际费用", "Actual cost", "根据已发生的用量结算。", "Billed for usage incurred.")
              ], note: .init("结算页分列开发者抵扣金、到期日和付费余额。", "Billing lists developer credits, expiry dates and paid funds separately."))),
        .init(.web, "API 支出上限", "API spending limits",
              "在 Spend 核对单项目月上限。结算账号还会汇总全部关联项目，Tier 1、2 默认月上限分别为 250、2,000 美元，Tier 3 和特批额度看本人账号。达到账号上限通常等到次月 1 日。账单约有 10 分钟延迟，长任务仍可能超支。",
              "Review monthly project caps in Spend. Account limits span linked projects, normally US$250 for Tier 1 and $2,000 for Tier 2. Check Tier 3 or custom caps in your account. Account limits reset on the first. Roughly 10 minutes of reporting delay and long jobs can cause overages.",
              "支出明细", "Spend", "https://aistudio.google.com/spend", GooglePages.billing,
              chart: .init("API 结算账号默认月支出上限（美元）", "Default monthly API spend cap per billing account (USD)", [
                  .init("Tier 1", "Tier 1", 250),
                  .init("Tier 2", "Tier 2", 2000)
              ]),
              icon: .quota),
        .init(.web, "Cloud 试用金与每月免费层", "Cloud trial and Free Tier",
              "在 Cloud Billing 选结算账号查看抵扣金和报告。合资格新客的 300 美元欢迎金有效 90 天，不能用于 Gemini API 或 AI Studio。免费层按结算账号和服务设每月上限。未升级的试用到期会停用，付费账号超出抵扣后按量计费。",
              "Choose a Cloud Billing account for credits and reports. The US$300 welcome credit for eligible new users lasts 90 days and excludes Gemini API and AI Studio. Free Tier limits vary by service and billing account each month. Unconverted trials stop at expiry. Paid accounts incur overages.",
              "云账单", "Cloud Billing", "https://console.cloud.google.com/billing", "https://docs.cloud.google.com/free/docs/free-cloud-features", GooglePages.billing,
              icon: .gift)
    ])

    private static let googleCoding = GuideSection("Antigravity 与编程工具", "Antigravity and coding tools", symbol: "chevron.left.forwardslash.chevron.right", [
        .init(.plan, "免费、Plus 与 Pro 试用", "Free, Plus and Pro trials",
              "免费和 Plus 使用 Helium、Hydrogen，按周恢复。个人套餐含不限次 Tab 补全，Agent 另按实际工作量消耗。普通 Pro 试用或促销的额度和模型可能较少，部分高端设备附赠试用有更高权限，以账号为准。",
              "Free and Plus offer Helium and Hydrogen with weekly resets. Personal plans include unlimited Tab completions. Agent usage varies by work performed. Standard Pro trials and promotions can have fewer models and lower limits. Some premium device trials qualify for more.",
              "套餐规则", "Plan rules", GooglePages.antigravity, GooglePages.pricing,
              icon: .plans),
        .init(.plan, "付费 Pro 与 Ultra 编程额度", "Paid Pro and Ultra coding quotas",
              "付费 Pro 每 5 小时恢复，另有周上限。Ultra 的两个上限更高，并优先使用新模型。可用模型包括 Neon、Carbon 和部分第三方模型。远程 Agent、深度推理和多 Agent 任务也要看实际消耗。家庭共享成员使用同一份 Antigravity 限额。",
              "Paid Pro refreshes every 5 hours up to a weekly cap. Ultra raises both limits and gets priority model access. Options include Neon, Carbon and partner models. Monitor work done by remote agents, deep reasoning and multi-agent tasks. Family members share Antigravity limits.",
              "比较档位", "Compare tiers", GooglePages.pricing, GooglePages.antigravity, GooglePages.family,
              icon: .quota),
        .init(.web, "模型超额扣点开关", "Model overage controls",
              "Pro 或 Ultra 在「设置 → 用量」或 CLI 的 /config 查看 Use AI Credits。关闭时该组用完需等恢复。开启后先用基础额度，再按模型消费价格自动扣 AI 点数，基础额度刷新后会切回。购买点数的自动充值另有开关。",
              "On Pro or Ultra, check Settings → Usage or Use AI Credits in CLI /config. Off means waiting at the limit. On spends baseline quota first, switches to AI credits at model consumption rates, then returns to baseline after reset. Auto-reload is a separate setting.",
              "用量设置", "Usage settings", "https://antigravity.google.com/", GooglePages.antigravity, "https://antigravity.google/docs/cli/credits/",
              icon: .settings, visual: .steps([
                  .init(.settings, "查看开关", "Check settings", "Pro 或 Ultra 在「设置 → 用量」或 CLI 的 /config 找到 Use AI Credits。", "On Pro or Ultra, find Use AI Credits in Settings → Usage or CLI /config."),
                  .init(.credits, "达到上限", "At the limit", "开启后，基础额度用完会按模型价格自动扣点。关闭则等该组额度恢复。", "If enabled, overages automatically use credits at model rates. Otherwise wait for the group reset."),
                  .init(.time, "额度恢复", "After reset", "恢复后自动切回基础额度。", "Usage returns to the included quota automatically.")
              ], note: .init("购买点数的自动充值由另一个开关控制。", "A separate setting controls automatic purchases of credits."))),
        .init(.web, "自带 Gemini API 密钥", "Personal Gemini API key",
              "个人用户可在桌面版 2.38.0 起或 CLI 使用自己的密钥。桌面本地对话和提交说明可按 API 计费，云端对话仍用订阅。密钥会话不显示在 agy usage 的套餐额度中，在 AI Studio 查项目费用。",
              "Personal accounts can use their own key in the CLI or desktop 2.38.0+. Local desktop chats and commit messages can bill the API. Cloud chats keep using the subscription. Key sessions are outside agy usage. Check project costs in AI Studio.",
              "密钥用量", "API usage", "https://aistudio.google.com/usage", GooglePages.antigravity,
              icon: .key),
        .init(.plan, "Android Studio 与旧版 Gemini CLI", "Android Studio and legacy Gemini CLI",
              "付费 Pro 与 Ultra 可在 Android Studio 获得更高补全和推理额度。使用 Antigravity 扩展时可在聊天中输入 /usage。自 2026-06-18 起，原个人版 Code Assist 和 Gemini CLI 的 Google 订阅登录已停用，不再另算旧版请求额度。",
              "Paid Pro and Ultra increase completion and reasoning limits in Android Studio. Run /usage in Antigravity extension chat. Consumer Code Assist and Gemini CLI stopped serving Google subscription logins on 2026-06-18. Old request allowances no longer apply.",
              "编辑器说明", "Android Studio", "https://antigravity.google/docs/ide/extensions/android-studio/", GooglePages.pro, "https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals",
              icon: .code),
        .init(.plan, "组织版 Code Assist 与 GitHub 审查", "Code Assist for organizations and GitHub",
              "组织版 Agent 模式与 Gemini CLI 合用每人每日模型请求。Standard 上限 1,500 次，Enterprise 2,000 次，单次提示可触发多次请求。项目内每人每天另限代码请求 6,000 次，聊天等请求 960 次。GitHub 预览版每个安装实例每天至少 100 次 PR 审查，单独计算。",
              "Agent mode and Gemini CLI share 1,500 daily model requests per Standard user or 2,000 per Enterprise user. A prompt can trigger multiple requests. Per-project daily caps include 6,000 coding and 960 chat or similar requests per user. GitHub preview separately allows at least 100 PR reviews per installation daily.",
              "组织配额", "Cloud quotas", "https://docs.cloud.google.com/gemini/docs/quotas",
              icon: .terminal, visual: .table(.init("类别", "Category", "每日请求上限", "Daily request cap", "计算范围", "Scope"), [
                  .init("Standard", "Standard", "1,500 次", "1,500", "每人，Agent 模式与 Gemini CLI 共用", "Per user, shared by agent mode and Gemini CLI"),
                  .init("Enterprise", "Enterprise", "2,000 次", "2,000", "每人，Agent 模式与 Gemini CLI 共用", "Per user, shared by agent mode and Gemini CLI"),
                  .init("代码请求", "Code", "6,000 次", "6,000", "每个项目内每人另计", "Separate per user per project"),
                  .init("聊天等请求", "Chat and similar", "960 次", "960", "每个项目内每人另计", "Separate per user per project")
              ], note: .init("单次提示可触发多个模型请求。GitHub 预览版每个安装实例每天至少 100 次 PR 审查，单独计算。", "A prompt may trigger multiple model requests. GitHub preview separately allows at least 100 PR reviews per installation each day."))),
        .init(.plan, "Ultra 第三方编程试点", "Ultra third-party coding pilot",
              "官方试点截至 2027-01-09。个人 Ultra 付费人可在 OpenCode 等指定工具中选择 Google AI Ultra 登录。各工具和模型共用一份额外月额度，独立于 Gemini、AI Studio 和 Antigravity。用尽或到期后，改用 API 密钥会按 API 规则计费。",
              "The pilot runs through 2027-01-09. Personal Ultra subscribers and paying family managers can sign in through Google AI Ultra in approved tools such as OpenCode. All apps and models share one extra monthly allowance independent of Gemini, AI Studio and Antigravity. Switching to an API key invokes API billing.",
              "试点规则", "Pilot details", "https://aistudio.google.com/docs/google-ai-plan-in-other-apps", GooglePages.ultra,
              icon: .link)
    ])

    private static let googleOrganizations = GuideSection("公司与学校的 Gemini", "Gemini for work and school", symbol: "graduationcap", [
        .init(.web, "Workspace 标准访问与 Pro", "Workspace standard and Pro access",
              "登录工作账号看 Gemini 顶部徽章。Business Starter 等标准访问的模型上限动态变化，每 4 小时可做 1 份深度研究。Business 或 Enterprise 的 Standard、Plus 席位有 Pro 访问，每 4 小时最多 25 条 Pro、80 条 Thinking 和 5 份深度研究。网页、手机与 Chrome 共用。",
              "Check the badge on your work account. Standard access such as Business Starter has variable model limits and 1 research report per 4 hours. Business or Enterprise Standard and Plus get Pro access with up to 25 Pro prompts, 80 Thinking prompts and 5 reports per 4 hours across web, mobile and Chrome.",
              "查看徽章", "Check badge", GooglePages.gemini, "https://support.google.com/gemini/answer/14620100",
              icon: .team),
        .init(.plan, "Expanded 与 Ultra 工作许可", "Expanded and Ultra work licenses",
              "管理员分配 AI Expanded 或 AI Ultra Access 后，Argon 每天最多 200 或 500 条，Thinking 每天 600 或 1,500 条。Omni 视频每天 3 或 5 段，Nano Banana Pro 重做图片每天 200 或 1,000 张。深度研究两档均为每 4 小时 5 份。",
              "Admin-assigned AI Expanded and AI Ultra Access allow up to 200 or 500 Argon prompts per day, and 600 or 1,500 Thinking prompts. Daily caps are 3 or 5 Omni clips and 200 or 1,000 Nano Banana Pro redos. Both allow 5 research reports per 4 hours.",
              "工作许可", "Work limits", "https://support.google.com/gemini/answer/14620100",
              icon: .plans, visual: .table(.init("功能", "Feature", "AI Expanded", "AI Expanded", "AI Ultra Access", "AI Ultra Access"), [
                  .init("Argon", "Argon", "200 条/天", "200 prompts/day", "500 条/天", "500 prompts/day"),
                  .init("Thinking", "Thinking", "600 条/天", "600 prompts/day", "1,500 条/天", "1,500 prompts/day"),
                  .init("Omni 视频", "Omni clips", "3 段/天", "3/day", "5 段/天", "5/day"),
                  .init("Nano Banana Pro 重做", "Nano Banana Pro redos", "200 张/天", "200 images/day", "1,000 张/天", "1,000 images/day"),
                  .init("深度研究", "Deep Research", "5 份/4 小时", "5 reports/4h", "5 份/4 小时", "5 reports/4h")
              ], note: .init("以上为管理员分配对应许可后的使用上限。", "These caps apply after an administrator assigns the relevant license."))),
        .init(.plan, "Education 与教师学生账号", "Education and school accounts",
              "学校的 Fundamentals、Standard 和 Plus 每 4 小时最多 1 份深度研究，Nano Banana 2 每天最多 20 张。18 岁以上获配 AI Pro for Education 后分别提升到 5 份和 100 张，另有每日 3 段 Omni 视频、最多 10 项有效日程。个人学生优惠另算。",
              "Education Fundamentals, Standard and Plus allow up to 1 research report per 4 hours and 20 Nano Banana 2 images daily. AI Pro for Education for adults raises those limits to 5 and 100, plus 3 Omni clips per day and 10 active schedules. Personal student offers are separate.",
              "教育许可", "School limits", "https://support.google.com/gemini/answer/14620100?co=DASHER._Family%3DEducation&hl=en",
              icon: .school, visual: .table(.init("功能", "Feature", "学校基础许可", "School plans", "AI Pro 教育版", "AI Pro for Education"), [
                  .init("深度研究", "Deep Research", "1 份/4 小时", "1 report/4h", "5 份/4 小时", "5 reports/4h"),
                  .init("Nano Banana 2", "Nano Banana 2", "20 张/天", "20 images/day", "100 张/天", "100 images/day")
              ], note: .init("学校基础许可含 Fundamentals、Standard 和 Plus。18 岁以上获配 AI Pro for Education 的用户另有每日 3 段 Omni 视频、最多 10 项有效日程。个人学生优惠另算。", "School plans include Fundamentals, Standard and Plus. Users aged 18+ with AI Pro for Education also get 3 Omni clips a day and up to 10 active schedules. Personal student offers are separate.")))
    ])

    private static let googleWorkspace = GuideSection("办公、搜索与浏览器", "Productivity, Search and Chrome", symbol: "macwindow", [
        .init(.web, "Gmail、Docs、Drive 与 Meet", "Gmail, Docs, Drive and Meet",
              "Plus 可在 Gmail 写信、总结和润色。Pro 与 Ultra 还可搜索邮件摘要，在 Docs、Sheets、Slides、Drive 和 Forms 中整理内容，在 Meet 生成会议记录。部分功能需开启 Workspace 智能功能。工作或学校账号由管理员分配许可。",
              "Plus offers drafting, summaries and proofreading in Gmail. Pro and Ultra add email search summaries, assistance in Docs, Sheets, Slides, Drive and Forms, and Meet notes. Some features need Workspace smart features enabled. Work and school access depends on assigned licenses.",
              "功能对照", "Feature table", "https://support.google.com/docs/answer/13952129", GooglePages.restrictions,
              icon: .email, visual: .table(.init("应用", "App", "适用套餐", "Plans", "可用功能", "Features"), [
                  .init("Gmail", "Gmail", "Plus 及以上", "Plus and up", "写信、总结和润色。Pro 和 Ultra 另可搜索邮件摘要。", "Draft, summarize and proofread. Pro and Ultra add email search summaries."),
                  .init("办公套件", "Workspace", "Pro / Ultra", "Pro / Ultra", "在 Docs、Sheets、Slides、Drive 和 Forms 中整理内容。", "Organize content in Docs, Sheets, Slides, Drive and Forms."),
                  .init("Meet", "Meet", "Pro / Ultra", "Pro / Ultra", "生成会议记录", "Generate meeting notes")
              ], note: .init("部分功能需开启 Workspace 智能功能。工作或学校账号由管理员分配许可。", "Some features require Workspace smart features. Work and school accounts need admin-assigned licenses."))),
        .init(.plan, "2 TB 起的会议与预约", "Meet and Calendar from 2 TB",
              "Google AI Plus 2 TB 及更高方案含 Meet 录制、降噪和长会议，最多 100 人、24 小时。Calendar 支持预约安排和自动提醒。可随家庭共享开放，Plus 400 GB 不含这组升级。",
              "AI Plus 2 TB and higher plans include Meet recording, noise cancellation and calls for up to 100 participants and 24 hours. Calendar adds appointment scheduling and automatic reminders. These can be shared with family. Plus 400 GB excludes this upgrade.",
              "会议权益", "Meet benefits", "https://support.google.com/googleone/answer/12351029", GooglePages.plus, GooglePages.family,
              icon: .calendar),
        .init(.web, "Vids 视频与虚拟人", "Vids clips and avatars",
              "Plus、Pro、Ultra 5x、Ultra 20x 的 AI 视频片段月上限依次为 60、500、2,500、10,000 秒。虚拟人每月可生成 6、25、125、500 次。每月 1 日太平洋时间零点重置，Pro 和 Ultra 开启家庭共享后视频片段共用限额。",
              "Plus, Pro, Ultra 5x and Ultra 20x offer 60, 500, 2,500 and 10,000 seconds of AI clips per month, and 6, 25, 125 and 500 avatar generations. Limits reset at midnight Pacific on the first. Pro and Ultra families share video clip limits.",
              "打开 Vids", "Open Vids", "https://vids.google.com/", "https://support.google.com/docs/answer/15609411", "https://support.google.com/docs/answer/16143507", "https://support.google.com/docs/answer/16334946",
              chart: .init("Vids 每月虚拟人生成上限（次）", "Monthly Vids avatar generation limit (runs)", [
                  .init("Plus", "Plus", 6),
                  .init("Pro", "Pro", 25),
                  .init("Ultra 5x", "Ultra 5x", 125),
                  .init("Ultra 20x", "Ultra 20x", 500)
              ]),
              icon: .video),
        .init(.plan, "Vids 图片、配音与音乐", "Vids images, voiceovers and music",
              "Plus 每月有 50 点，不能共享或结转。配音或图片操作各 1 点，辅助创作或幻灯片转视频各 5 点。Pro、Ultra 5x、20x 的图片月限分别为 30、300、1,000 次，30 秒音乐片段为 50、250、500 段，完整歌曲为 20、100、300 首。",
              "Plus gets 50 non-shareable credits monthly without rollover. Voiceovers and image actions cost 1 each. Help me create and Slides to Vids cost 5. Pro, Ultra 5x and 20x offer 30, 300 and 1,000 image actions monthly, 50, 250 and 500 short music clips, and 20, 100 and 300 full songs.",
              "Vids 限额", "Vids limits", "https://support.google.com/docs/answer/15609411",
              icon: .music, visual: .table(.init("套餐", "Plan", "图片操作/月", "Image actions/mo", "音乐/月（30 秒片段 / 完整歌曲）", "Music/mo (30s clips / full songs)"), [
                  .init("Pro", "Pro", "30 次", "30", "50 段 / 20 首", "50 / 20"),
                  .init("Ultra 5x", "Ultra 5x", "300 次", "300", "250 段 / 100 首", "250 / 100"),
                  .init("Ultra 20x", "Ultra 20x", "1,000 次", "1,000", "500 段 / 300 首", "500 / 300")
              ], note: .init("Plus 每月 50 点，不能共享或结转。配音或图片操作每次 1 点，辅助创作或幻灯片转视频每次 5 点。", "Plus gives 50 monthly credits without sharing or rollover. Voiceovers and image actions cost 1 credit each. Help me create and Slides to Vids cost 5 each."))),
        .init(.web, "AI 搜索、Chrome 与 Finance", "AI Mode, Chrome and Finance",
              "AI 方案逐档增加搜索 AI 模式和自动浏览用量。美国与印度符合条件的成年人可在 Chrome 144 或更新版本使用自动浏览。美国另有 Finance 深度搜索，部分 Pro 和 Ultra 用户可让搜索致电商家询价。具体功能以地区为准。",
              "AI plans increase AI Mode and browsing allowances by tier. Eligible adults in the US and India can use auto browse on Chrome 144+. The US also has Finance Deep Search, and eligible Pro and Ultra members can ask Search to call businesses for quotes.",
              "搜索模式", "AI Mode", "https://www.google.com/aimode", GooglePages.plans, GooglePages.plus, GooglePages.pro,
              icon: .search)
    ])

    private static let googleExtras = GuideSection("附带订阅与其他福利", "Bundled subscriptions and perks", symbol: "gift", [
        .init(.web, "YouTube Premium Lite 与家庭版", "YouTube Premium Lite and Family",
              "支持地区的付费 Pro 管理员自动获个人 Lite，部分视频可离线、后台播放，音乐和 Shorts 仍可能有广告，不含 Music Premium。Ultra 家庭管理员可与最多 5 名同住成员共享完整 Premium 和 Music。试用不含，另购附加包会收费。",
              "Eligible paid Pro managers automatically get individual Lite with offline and background playback on select videos. Music and Shorts may show ads. Music Premium is excluded. Ultra family managers can share full Premium and Music with up to 5 household members. Trials exclude this benefit. Add-ons cost extra.",
              "查看会员", "Memberships", "https://www.youtube.com/paid_memberships", GooglePages.pro, GooglePages.ultra, GooglePages.restrictions,
              icon: .video, visual: .table(.init("套餐", "Plan", "附带订阅", "Included", "适用范围", "Coverage"), [
                  .init("付费 Pro", "Paid Pro", "个人 Lite", "Individual Lite", "支持地区的管理员自动获得。部分视频支持离线、后台播放。音乐和 Shorts 仍可能有广告，不含 Music Premium。", "Eligible managers get Lite automatically. Select videos support offline and background play. Music and Shorts may show ads. Music Premium is excluded."),
                  .init("Ultra", "Ultra", "完整 Premium", "Full Premium", "家庭管理员可与最多 5 名同住成员共享 Premium 和 Music。", "Family managers can share Premium and Music with up to 5 household members.")
              ], note: .init("试用不含此福利，另购附加包需付费。", "Trials exclude this benefit. Add-ons cost extra."))),
        .init(.web, "Google Home Premium", "Google Home Premium",
              "支持地区的 Pro 管理员可在权益页激活 Standard，兼容摄像头有 30 天事件记录。Ultra 含 Advanced，最长 60 天事件和 10 天连续记录。Pro 升级 Advanced 另收费。替换已有订阅前核对住所和录像保留规则。",
              "Eligible Pro managers can activate Standard for 30 days of event history on compatible cameras. Ultra includes Advanced with up to 60 days of events and 10 days of continuous recording. Advanced costs extra on Pro. Check your home and recording retention before replacing a plan.",
              "查看权益", "Benefits", GooglePages.benefits, "https://support.google.com/googleone/answer/14674938", "https://support.google.com/googlehome/answer/9233159", GooglePages.family,
              icon: .home, visual: .table(.init("套餐", "Plan", "Home 版本", "Home tier", "摄像头录像保留期", "Camera history"), [
                  .init("Pro", "Pro", "Standard", "Standard", "支持地区的管理员可在权益页激活。兼容摄像头保留 30 天事件记录。", "Eligible managers can activate in Benefits for 30 days of event history on compatible cameras."),
                  .init("Ultra", "Ultra", "Advanced", "Advanced", "最长 60 天事件记录和 10 天连续录像。", "Up to 60 days of event history and 10 days of continuous recording.")
              ], note: .init("Pro 升级 Advanced 另收费。替换已有订阅前请核对住所和录像保留规则。", "Advanced costs extra on Pro. Check the home and recording retention rules before replacing an existing plan."))),
        .init(.web, "Google Health Premium", "Google Health Premium",
              "部分地区的 Pro 和 Ultra 成年用户及合资格家庭成员可激活健康教练功能。需使用 Google Health 应用并配对 Pixel Watch 或 Fitbit。已有独立订阅时先查原付款渠道的替换和退款规则。",
              "Eligible adults on Pro and Ultra, including qualifying family members in supported regions, can activate coaching. Pair a Pixel Watch or Fitbit with Google Health. Check replacement and refund terms for existing subscriptions with the original billing provider.",
              "激活入口", "Benefits", GooglePages.benefits, "https://support.google.com/googleone/answer/14674938", GooglePages.family,
              icon: .health),
        .init(.web, "Google Store 购物返还", "Google Store rewards",
              "美国、加拿大、英国、德国和澳大利亚符合条件的付费管理员，用同一账号购买指定硬件可获商店余额。200 或 400 GB 方案一般返 3%，2 TB 及以上 AI 方案返 10%。仅限购买国，发放后 365 天失效，金额上限和到账日看当地条款。",
              "Eligible paid managers in the US, Canada, UK, Germany and Australia can earn store credit on qualifying hardware with the same account. Typically 3% on 200 or 400 GB and 10% on AI plans of 2 TB or more. Use in the purchase country within 365 days of issue. Local caps and timing vary.",
              "商店余额", "Store credit", "https://store.google.com/account", GooglePages.claim, GooglePages.family,
              icon: .store),
        .init(.plan, "Earth、Dreambeans 与电视创作", "Earth, Dreambeans and TV",
              "美国 Pro 和 Ultra 用户可获更高的 Earth 网页地理分析用量，成年人可授权 Dreambeans 生成每日故事。美国兼容 Gemini 的 TCL Google TV 上，Plus 及以上方案还提供 Create Hub 图片和视频生成额度，受设备限制。",
              "In the US, Pro and Ultra raise web-based Earth analysis limits. Adults can authorize Dreambeans for daily stories. Plus and higher plans also include Create Hub image and video generation on eligible Gemini-enabled TCL Google TVs in the US.",
              "产品权益", "Product perks", GooglePages.pro, GooglePages.plus, GooglePages.ultra, "https://support.google.com/labs/answer/17070161",
              icon: .globe),
        .init(.web, "Project Genie 与游戏实验", "Project Genie and game experiments",
              "Ultra 成年用户可在 Project Genie 用文字或图片创建互动世界，容量有限。Playground 和 Pillowfort 按区域和方案开放，后者还会检查管理员身份。以各实验当前开放名额为准。",
              "Adults with Ultra can create interactive worlds from text or images in Project Genie, subject to capacity. Playground and Pillowfort depend on region and plan. Pillowfort also checks manager status. Check each experiment for availability.",
              "Project Genie", "Project Genie", "https://labs.google/projectgenie/", GooglePages.ultra, GooglePages.restrictions,
              icon: .game),
        .init(.web, "Hypothesis Generation 研究实验", "Hypothesis Generation experiment",
              "Ultra 权益表列有此实验，仍需在 Google Labs 登记意向并获准使用。最多同时运行 3 项标准研究和 1 项高级研究。运行前确认点数消耗，标为失败但仍被扣点时可联系 Google One 支持。",
              "Listed with Ultra, this experiment still requires access via the Google Labs interest form. Run up to 3 standard and 1 advanced study concurrently. Check the credit cost first. Contact Google One support if a run marked Failed was charged.",
              "实验入口", "Science labs", "https://labs.google.com/science", "https://support.google.com/hypothesis-generation/answer/17106281", GooglePages.ultra,
              icon: .research)
    ])
}
