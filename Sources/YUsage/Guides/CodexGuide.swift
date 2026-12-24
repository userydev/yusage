extension UsageGuide {
    static let codex: [GuideSection] = [
        Codex.usage, Codex.plans, Codex.offers, Codex.institutions,
        Codex.tools, Codex.api
    ]

    static let codexCategories: [GuideCategory] = [
        .init("共享与备用额度", "Shared limits", "ChatGPT、Luna 备用额度", "ChatGPT, Luna Reserve",
              highlights: [
                  .init("共享额度", "Shared", "Pro 与 ChatGPT", "Pro · ChatGPT and Codex"),
                  .init("不占额度", "No quota used", "Instant 纯文字回复", "Instant text-only replies"),
                  .init("Luna", "Luna", "部分 Plus/Pro 可用", "Reserve on select Plus/Pro")
              ],
              icon: "stars", Codex.usage),
        .init("套餐与费率", "Plans and rates", "个人、团队席位、模型扣费", "Plans, seats, model rates",
              highlights: [
                  .init("约 18–150 条", "~18–150 msgs", "Plus 本地 Astra 每 5 小时", "Plus · local Astra per 5 hours"),
                  .init("仅设周限额", "Weekly cap", "Pro 的共享额度", "Pro · no shared 5-hour cap"),
                  .init("通常 2 倍", "Usually 2×", "个人 Fast 积分费率", "Personal Fast credit rate")
              ],
              icon: "notes", Codex.plans),
        .init("可领取福利", "Offers and gifts", "API 赠金、学生积分、邀请", "API grants, students, referrals",
              highlights: [
                  .init("$100–500", "$100–500", "Pro 完整账期 API 赠金", "Pro API grant per full cycle"),
                  .init("2,500 积分", "2,500 credits", "美加学生验证后限领一次", "Verified US/CA students · once"),
                  .init("6 个月", "6 months", "开源维护者可申请 Pro", "Pro for approved maintainers")
              ],
              icon: "gift", Codex.offers),
        .init("教育与机构", "Education and grants", "教师、科研、初创公司", "Teachers, research, startups",
              highlights: [
                  .init("免费", "Free", "认证美国中小学教师工作区", "Verified US K–12 educators"),
                  .init("3 席", "3 seats", "获批科研团队的 Plus 席位", "Plus for approved researchers"),
                  .init("最高 $1,000", "Up to $1,000", "研究项目可申请 API 赠金", "Research API grant by approval")
              ],
              icon: "school", Codex.institutions),
        .init("ChatGPT 工具", "ChatGPT tools", "出图、语音、文件与托管", "Images, voice, files, Sites",
              highlights: [
                  .init("约 3–5 倍", "~3–5×", "Codex 出图相对纯文字消耗", "Codex images vs similar text"),
                  .init("3 小时", "3 hours", "Go 语音每滚动 24 小时", "Go voice per rolling 24 hours"),
                  .init("20 GB", "20 GB", "Plus 网页文件库容量", "Plus web library storage")
              ],
              icon: "layers", Codex.tools),
        .init("开发者平台", "OpenAI API", "API 用量、预付费、限额", "Usage, prepayment, limits",
              highlights: [
                  .init("优先抵扣", "Applied first", "合格 API 消费先用赠金", "Grants for eligible API use"),
                  .init("通常 1 年", "Usually 1 yr", "已购 API 额度有效期", "Prepaid API credit validity"),
                  .init("每月 $500", "$500/month", "Build 月度支出上限", "Build spending limit")
              ],
              icon: "terminal", Codex.api)
    ]

    private enum Codex {
        static let usage = GuideSection("订阅余量与重置", "Allowance and resets", symbol: "gauge.with.dots.needle.67percent", [
            .init(.windows, "Codex 订阅额度", "Codex allowance",
                  "本地对话与云端任务共用订阅额度。若有 5 小时和周两个窗口，两者都要有余量才能继续。各自独立恢复。长上下文、推理、工具调用和模型选择都会影响消耗。",
                  "Local chats and cloud tasks share the allowance. Where both five-hour and weekly limits apply, you need room in both. Each resets separately. Context, reasoning, tools and model choice affect usage.",
                  "查看用量", "View usage", "https://chatgpt.com/codex/settings/usage",
                  "https://learn.chatgpt.com/docs/pricing",
                  icon: .quota),
            .init(.inventory, "重置卡与到期时间", "Banked resets and expiry",
                  "到账后需在到期前到用量页或 CLI 的 /usage 兑换。至少一项适用额度须剩余不足 80%，最后 48 小时放宽至不足 100%。完整重置会补满覆盖的窗口，可能改变下次恢复时间。自动发放并直接生效的重置不入库存。",
                  "Redeem in Usage or CLI /usage before expiry. One covered allowance must be below 80%, or below 100% in the last 48 hours. A full reset refills covered windows and may shift their next refresh. Automatically applied resets never enter inventory.",
                  "查看重置卡", "View resets", "https://chatgpt.com/codex/settings/usage",
                  "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex",
                  icon: .time),
            .init(.codexCredits, "积分与自动充值", "Credits and auto-reload",
                  "Plus 和 Pro 先用套餐，达到上限后继续操作可能自动扣已有积分。关闭自动充值仍会消耗余额。充值月上限只限制自动购买。购买的积分通常 12 个月失效，日本在 2026 年 11 月 13 日后购买的为 180 天。活动积分另看条款。",
                  "Plus and Pro use included usage first. Continuing after a limit can spend existing credits even with auto-reload off. Its monthly cap covers automatic purchases only. Purchased credits expire after 12 months, or 180 days in Japan for purchases after Nov 13, 2026. Offers can differ.",
                  "余额与消费", "Credits & spending", "https://chatgpt.com/codex/settings/usage",
                  "https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business",
                  icon: .credits),
            .init(.web, "ChatGPT 共享用量", "Shared ChatGPT usage",
                  "Pro 和符合条件的 Business 已共享，Plus 分批开放。高级推理、语音和生成图片都会占用同一份额度。Instant 纯文字回复不扣，自动转入推理的步骤仍扣。用完可新开 Instant 对话或等恢复。",
                  "Pro and eligible Business accounts share usage, with Plus rolling out. Reasoning, voice and image generation draw from the same pool. Instant text replies are exempt, but automatic reasoning still counts. At the limit, start an Instant text chat or wait.",
                  "共享余量", "Shared usage", "https://chatgpt.com/settings/usage",
                  "https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits",
                  icon: .chat,
                  visual: .table(.init("功能", "Feature", "计入共享额度", "Counts toward usage", "范围", "Scope"), [
                      .init("推理", "Reasoning", "计入", "Yes", "高级推理和自动转入的推理", "Advanced and automatic reasoning"),
                      .init("语音与出图", "Voice and images", "计入", "Yes", "与其他功能共享", "Same pool as reasoning"),
                      .init("Instant", "Instant", "不计入", "No", "仅纯文字回复", "Text-only replies")
                  ], note: .init("Pro 和符合条件的 Business 已共享，Plus 分批开放。用完可新开 Instant 文字对话或等恢复。", "Pro and eligible Business accounts share usage. Plus is rolling out. At the cap, start an Instant text chat or wait for a reset."))),
            .init(.web, "Luna 备用额度", "Luna Reserve",
                  "部分 Plus 和 Pro 个人账号用完常规额度后会出现月亮标志，可继续用 Luna。备用额度有自己的上限和恢复时间，不能恢复其他模型或抵扣 API。Business 和 Enterprise 工作区不提供。",
                  "Some personal Plus and Pro accounts show a moon icon at the regular limit. Continue with Luna until its own limit, then check the next refresh. This reserve cannot restore other models or fund the API. Business and Enterprise workspaces are excluded.",
                  "适用条件", "Eligibility", "https://help.openai.com/en/articles/20001499-luna-reserve-in-codex-and-chatgpt",
                  icon: .quota,
                  visual: .steps([
                      .init(.quota, "查资格", "Check access", "部分 Plus 或 Pro 个人账号用完常规额度后会显示月亮标志。", "Some personal Plus or Pro accounts show a moon icon at the regular cap."),
                      .init(.chat, "切换 Luna", "Use Luna", "可继续使用 Luna，受其独立上限和重置时间约束。", "Continue with Luna until its own cap. Check its separate reset time.")
                  ], note: .init("Business 和 Enterprise 工作区不适用。备用额度不能恢复其他模型或抵扣 API。", "Business and Enterprise workspaces are excluded. Luna cannot restore other models or pay for API calls.")))
        ])

        static let plans = GuideSection("套餐、席位与费率", "Plans, seats and rates", symbol: "person.crop.rectangle", [
            .init(.plan, "Free 与 Go", "Free and Go",
                  "桌面端分批提供有限的 Luna 标准速度额度，两档都不含 Codex Cloud。Go 的完整重置覆盖月度额度。两档均可日常文字对话，Go 的上传、图片生成、数据分析和语音额度更高。",
                  "Limited Standard-speed Luna access is rolling out on desktop. Neither plan includes Codex Cloud. A full Go reset covers its monthly allowance. Both offer everyday text chat. Go raises file, image, analysis and voice limits.",
                  "比较套餐", "Compare plans", "https://chatgpt.com/pricing/",
                  "https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan",
                  "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex",
                  "https://help.openai.com/en/articles/11989085-what-is-chatgpt-go",
                  icon: .plans),
            .init(.plan, "Plus 与云端任务", "Plus and cloud tasks",
                  "支持 CLI、IDE、网页和移动端。符合条件的账号还可用云任务、GitHub 自动审查和 Slack。Plus 与 Business Standard 每 5 小时本地消息估算为 GPT-6.3 Astra 18–150 条，GPT-6.2 Sol 17–180 条。实际次数随任务变化，另有周上限。",
                  "Use the CLI, IDE, web and mobile, plus cloud tasks, GitHub reviews and Slack where enabled. Five-hour estimates for Plus and Business Standard are 18–150 local messages with GPT-6.3 Astra or 17–180 with GPT-6.2 Sol. Actual counts vary and weekly limits also apply.",
                  "消息估算", "Task estimates", "https://learn.chatgpt.com/docs/pricing",
                  "https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan",
                  icon: .cloud,
                  visual: .table(.init("模型", "Model", "每 5 小时本地消息估算", "Est. local messages per 5h", "适用套餐", "Plans"), [
                      .init("GPT-6.3 Astra", "GPT-6.3 Astra", "18–150 条", "18–150", "Plus、Business Standard", "Plus, Business Standard"),
                      .init("GPT-6.2 Sol", "GPT-6.2 Sol", "17–180 条", "17–180", "Plus、Business Standard", "Plus, Business Standard")
                  ], note: .init("次数随任务变化，另有周上限。支持 CLI、IDE、网页和移动端。符合条件的账号还可用云任务、GitHub 自动审查和 Slack。", "Actual counts vary by task and weekly limits apply. Use CLI, IDE, web and mobile. Eligible accounts also get cloud tasks, automatic GitHub reviews and Slack."))),
            .init(.plan, "Pro 100、200 与 500", "Pro 100, 200 and 500",
                  "三档共享周额度依次增加，均无共享的 5 小时上限。100 不含 Ultrafast，200 仅支持 GPT-6.2 Sol，500 最多再支持三款模型。另购积分不能解锁速度或模型。单独提示的功能限制仍有效。",
                  "Shared weekly usage rises by tier, without a shared five-hour cap. Pro 100 excludes Ultrafast. Pro 200 offers it on GPT-6.2 Sol, and Pro 500 on up to three more models. Credits cannot unlock models or speeds. Feature-specific limits still apply.",
                  "Pro 权益", "Pro tiers", "https://help.openai.com/en/articles/9793128-about-chatgpt-pro-tiers",
                  icon: .speed),
            .init(.plan, "Business 席位与共享积分", "Business seats and credits",
                  "共享方案下 Standard 看 5 小时和周额度，Premium 只看周额度。超出后可扣工作区积分，仍受个人支出上限约束。旧 Codex 专用席位从首个请求就扣工作区积分。可用时点 Request usage 向管理员申请。",
                  "Shared Standard seats have five-hour and weekly limits. Premium has a weekly limit. Eligible overages draw workspace credits within your spending cap. Legacy Codex-only seats spend workspace credits from the first request. Use Request usage where available.",
                  "工作区用量", "Workspace usage", "https://chatgpt.com/settings/usage",
                  "https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business",
                  icon: .team,
                  visual: .table(.init("席位", "Seat", "共享限额", "Shared limits", "工作区积分", "Workspace credits"), [
                      .init("Standard", "Standard", "5 小时及每周", "5-hour and weekly", "超出后可扣积分", "May cover overages"),
                      .init("Premium", "Premium", "仅每周", "Weekly only", "超出后可扣积分", "May cover overages"),
                      .init("旧 Codex 专用", "Legacy Codex-only", "按请求计费", "Metered", "首次请求即扣积分", "Charged from the first request")
                  ], note: .init("超额消费受个人支出上限约束。若有 Request usage 选项，可向管理员申请。", "Personal spend caps apply to overages. Select Request usage where available to ask an admin."))),
            .init(.plan, "Enterprise 与 Edu", "Enterprise and Edu",
                  "灵活计费方案按合同使用组织积分，部分 Enterprise 按美元计费。非灵活计费席位的大部分功能限额与 Plus 相同，GPT-6.3 Astra 例外。管理员可在控制台核对合同额度、到期和成员上限。",
                  "Flexible plans use contracted credits. Some Enterprise agreements bill in USD. Most non-flexible seats follow Plus limits except for GPT-6.3 Astra. Admins can review allocations, expiry and member caps against their agreement.",
                  "管理控制台", "Admin console", "https://admin.openai.com/",
                  "https://learn.chatgpt.com/docs/pricing",
                  "https://help.openai.com/en/articles/11487671-flexible-pricing-for-the-enterprise-edu-and-business-plans",
                  icon: .school),
            .init(.web, "模型、速度与扣费明细", "Models, speed and charges",
                  "桌面端「用量与账单 → 分析」可查积分历史和模型。标准速度下 GPT-6.2 Sol 每百万普通输入、缓存输入、输出 Token 分别扣 50、2.5、250 积分。个人 Fast 通常按 2 倍积分计，Ultrafast 的套餐和积分倍率可能不同。",
                  "On desktop, open Usage & billing → Analytics for credit history and models. Standard GPT-6.2 Sol costs 50, 2.5 and 250 credits per million uncached input, cached input and output tokens respectively. Personal Fast usually costs double. Ultrafast multipliers can differ for allowance and credits.",
                  "完整费率", "Rate card", "https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business",
                  "https://help.openai.com/en/articles/20001516-managing-usage-with-gpt-6-astra-in-chatgpt-and-codex",
                  icon: .billing)
        ])

        static let offers = GuideSection("可领取的福利与活动", "Benefits and offers", symbol: "gift", [
            .init(.web, "Pro 每月 API 赠金", "Monthly Pro API credits",
                  "付费满 7 天后，在账单页领取。Pro 100、200、500 每完整账期分别赠 100、200、500 美元。用同一邮箱以所有者身份绑定一个 API 组织，首期按剩余时间折算。符合条件时续费自动发放，当期到期，不结转。",
                  "After seven paid days, claim in Billing. Pro 100, 200 and 500 include $100, $200 and $500 per full cycle. Link one API organization you own under the same email. The first grant is prorated. Eligible renewals reissue it automatically. Unused funds expire each cycle.",
                  "领取入口", "Claim in Billing", "https://chatgpt.com/settings/billing",
                  "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions",
                  chart: .init("每完整账期的 API 赠金（美元）", "API grant per full billing cycle (USD)", [
                      .init("Pro 100", "Pro 100", 100),
                      .init("Pro 200", "Pro 200", 200),
                      .init("Pro 500", "Pro 500", 500)
                  ]),
                  icon: .gift),
            .init(.web, "Business 团队 API 赠金", "Business API credit pool",
                  "付费满 7 天后，由工作区和 API 组织的共同所有者绑定。月付 Standard 每席 20 美元、Premium 每席 100 美元，合计最多 500 美元/月。预付年约一次发放，最多 6,000 美元/年。首期折算，到期清零。试用和旧 Codex 席位不计。",
                  "After seven paid days, an owner of both organizations can link them. Monthly Standard seats contribute $20 and Premium $100, capped at $500 per month. Annual prepayment grants up to $6,000 upfront. The first grant is prorated and expires at cycle end. Trials and legacy Codex seats do not qualify.",
                  "管理赠金", "Manage benefit", "https://admin.openai.com/",
                  "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions",
                  icon: .credits,
                  visual: .table(.init("付费方式", "Billing", "API 赠金", "API grant", "发放上限", "Cap"), [
                      .init("月付 Standard", "Monthly Standard", "每席 $20", "$20 per seat", "全队合计每月 $500", "$500/month across all seats"),
                      .init("月付 Premium", "Monthly Premium", "每席 $100", "$100 per seat", "全队合计每月 $500", "$500/month across all seats"),
                      .init("预付年约", "Annual prepay", "一次发放", "Upfront", "全队每年 $6,000", "$6,000/year for the team")
                  ], note: .init("付费满 7 天后，由工作区和 API 组织的共同所有者绑定。首期按比例发放，期末清零。试用和旧 Codex 席位不计。", "After seven paid days an owner of both the workspace and API organization can link them. The first grant is prorated. Unused funds expire each cycle. Trials and legacy Codex seats are excluded."))),
            .init(.web, "美国与加拿大学生积分", "US and Canadian student credits",
                  "在美加居住并就读当地学位授予高校的在读学生，可用个人 Free、Go、Plus 或 Pro 账号通过学校邮箱完成 SheerID 验证。每人一次，到账 2,500 积分（100 美元），可补充 Codex 用量，通常 12 个月到期。",
                  "Students living and enrolled at a degree-granting university in the US or Canada can verify a school email via SheerID on personal Free, Go, Plus or Pro. One grant of 2,500 credits ($100) per student extends Codex usage, normally for 12 months.",
                  "学生认证", "Verify student", "https://chatgpt.com/codex/offers/students",
                  "https://help.openai.com/en/articles/20001147-codex-credits-for-students-terms-of-service",
                  icon: .school,
                  visual: .steps([
                      .init(.school, "查资格", "Check eligibility", "在美国或加拿大居住并就读当地可授学位的高校。", "Live in the US or Canada and attend a local degree-granting university."),
                      .init(.email, "验证邮箱", "Verify email", "个人 Free、Go、Plus 或 Pro 账号用学校邮箱通过 SheerID 验证。", "Verify a school email via SheerID on personal Free, Go, Plus or Pro."),
                      .init(.gift, "领取积分", "Claim credits", "每人一次，2,500 积分（$100）可补充 Codex 用量，通常 12 个月有效。", "One grant per student of 2,500 credits ($100) for Codex, normally valid for 12 months.")
                  ])),
            .init(.web, "开源维护者计划", "Open-source maintainers",
                  "核心维护者可提交公开项目及贡献说明，申请 6 个月含 Codex 的 ChatGPT Pro、项目自动化的 API 积分。具备写权限的维护者还有机会获 Codex Security。申请须审核，授予范围和期限看获批通知。",
                  "Core maintainers can describe their project and contributions to apply for six months of Pro with Codex and API credits for project automation. Those with write access may qualify for Codex Security. Approval determines coverage and expiry.",
                  "提交申请", "Application", "https://openai.com/form/codex-for-oss/",
                  "https://developers.openai.com/community/codex-for-oss",
                  icon: .code),
            .init(.web, "桌面端邀请奖励", "Desktop referrals",
                  "在桌面端头像菜单找邀请好友或同事。对方接受并完成指定任务且通过资格核验后，才可能获积分、重置卡或临时加量。邀请所得重置卡一般须在到账 30 天内使用。名额、地区、工作区及例外看活动页。",
                  "Check the desktop profile menu for invitations. Rewards can include credits, resets or temporary usage after an eligible recipient accepts and completes the required task. Referral resets normally expire after 30 days. Check the offer for caps, region, workspace and exceptions.",
                  "邀请条款", "Offer terms", "https://help.openai.com/en/articles/20001271-chatgpt-desktop-referral-promotions",
                  icon: .gift),
            .init(.web, "获赠使用积分", "Gifted usage credits",
                  "获赠积分用原链接在 30 天内一次性领取，需符合条件的同币种个人账号。领取后一般 12 个月到期，日本在 2026 年 11 月 13 日后领取的为 180 天。不能用于 API 或换成现金。",
                  "Use the original gift link once within 30 days with an eligible same-currency personal account. Credits generally expire after 12 months, or 180 days in Japan if redeemed after Nov 13, 2026. These credits cannot be exchanged for cash or used for API calls.",
                  "账单记录", "Billing history", "https://chatgpt.com/settings/billing",
                  "https://help.openai.com/en/articles/20001417-gifting-credits-in-chatgpt",
                  icon: .gift),
            .init(.web, "ChatGPT 礼品卡与美元余额", "ChatGPT gift cards and USD balance",
                  "仅在美国使用以美元结算的账号在网页全额兑换。礼品卡不过期，兑换后不能转给其他账号。美元余额可支付符合条件的网页订阅、续费和积分购买，不能直接抵扣 API 或应用商店账单。",
                  "Redeem the entire card on the web in the US with a USD account. Gift cards do not expire. Redeemed funds cannot move between accounts. Use them for eligible web subscriptions, renewals and credit purchases. API and app store bills are excluded.",
                  "礼品卡兑换", "Redeem gift card", "https://chatgpt.com/redeem",
                  "https://help.openai.com/en/articles/20001491-buying-and-redeeming-openai-gift-cards",
                  "https://help.openai.com/en/articles/20001508-using-your-chatgpt-balance",
                  icon: .store),
            .init(.web, "Business 试用与限时加量", "Business trial and temporary boost",
                  "符合条件的新工作区可试用最多 5 个 Standard 席位 1 个月，需绑卡，未取消会续费，个人订阅仍保留。2026 年 11 月 23 日至 12 月 7 日创建的部分工作区，符合条件的 Standard 和 Premium 席位截至 12 月 31 日享双倍周额度。",
                  "Eligible new workspaces can trial up to five Standard seats for one month. A card is required. It renews unless canceled and personal plans stay active. Eligible Standard and Premium seats in workspaces created Nov 23–Dec 7, 2026 get double weekly usage through Dec 31, 2026.",
                  "活动条件", "Check offer", "https://help.openai.com/en/articles/8980713-sign-up-for-chatgpt-business",
                  icon: .calendar)
        ])

        static let institutions = GuideSection("教育、科研与机构优惠", "Education, research and organizations", symbol: "graduationcap", [
            .init(.web, "美国 K–12 教师工作区", "US K–12 educators",
                  "符合条件的美国中小学教师和学校职员可用学校邮箱验证，创建或加入同一学区的免费教师工作区。免费期以认证页为准。学生不适用，教师席位不能创建 Codex 云环境。",
                  "Eligible US K–12 educators and school staff can verify a school email to create or join a free district workspace. Check the offer for its end date. Students are excluded. K–12 seats cannot create Codex cloud environments.",
                  "教师认证", "Teacher verification", "https://chatgpt.com/k12-verification",
                  "https://help.openai.com/en/articles/12844995-chatgpt-for-teachers",
                  "https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan",
                  icon: .school),
            .init(.web, "学术研究团队 Plus 席位", "Academic research seats",
                  "符合地区等条件的高校科研人员和博士后可按批次申请。获批的自助方案提供 3 个 Plus 席位，申请人及最多 2 位合格学术合作者可使用最长 12 个月。模型和功能按获批工作区执行，不含 API 赠金。",
                  "Eligible research faculty and postdocs apply in rounds. Approved self-service awards offer three Plus seats for up to 12 months for the applicant and up to two eligible academic collaborators. Models and tools depend on the award. API grants are excluded.",
                  "研究申请", "Research application", "https://chatgpt.com/academic-researchers/apply",
                  "https://help.openai.com/en/articles/20001406-chatgpt-for-academic-researchers",
                  "https://openai.com/science/researcher-access/",
                  icon: .team),
            .init(.web, "Rosalind 实验室计划", "Rosalind Academic Plan",
                  "课题负责人或指定实验室负责人可为团队申请。获批实验室最多可获 30 个 Business Standard 席位，免费期最长 12 个月，需绑卡，不含 API 用量或积分。免费期后的安排看获批条款。",
                  "A principal investigator or lab lead can apply for up to 30 Business Standard seats at no charge for up to 12 months. Setup requires a card. API usage and credits are excluded. Review the award for what follows the free period.",
                  "实验室申请", "Lab application", "https://chatgpt.com/rosalind/lab/application",
                  "https://openai.com/science/researcher-access/",
                  icon: .research),
            .init(.web, "研究项目 API 赠金", "Research API grants",
                  "高校、研究机构或研究型非营利组织的研究人员可提交项目提案，申请最多 1,000 美元 API 额度，用于公开模型。每年 3、6、9、12 月评审。获批后通常 4–6 周到账，12 个月有效，不能延期。",
                  "Researchers affiliated with academic, research or nonprofit research institutions can propose a project for up to $1,000 in public-model API credits. Reviews run in March, June, September and December. Awards typically arrive in 4–6 weeks and expire after 12 months without extension.",
                  "项目申请", "Apply for credits", "https://openai.com/form/researcher-access-program/",
                  "https://openai.com/science/researcher-access/",
                  icon: .research,
                  visual: .steps([
                      .init(.research, "提交提案", "Submit a proposal", "高校、研究机构或研究型非营利组织的研究人员可申请。", "Researchers at academic, research or nonprofit research institutions can apply."),
                      .init(.calendar, "等候评审", "Wait for review", "每年 3、6、9、12 月评审，获批后通常 4–6 周到账。", "Reviews run in March, June, September and December. Approved grants usually arrive in 4–6 weeks."),
                      .init(.credits, "使用赠金", "Use the grant", "公开模型 API 赠金最高 $1,000，12 个月有效，不能延期。", "Up to $1,000 in public-model API credits, valid for 12 months with no extensions.")
                  ])),
            .init(.web, "非营利组织折扣", "Nonprofit pricing",
                  "用组织邮箱按说明完成资格验证。Business Standard 年付折合每席每月 8 美元，月付 10 美元。已有订阅当期按比例折算，Premium 不适用。Enterprise 可联系销售申请最高 75% 折扣。",
                  "Verify eligibility using the organization’s email. Standard seats cost $8 per month on annual billing or $10 month to month. Approved existing plans get a prorated discount. Premium is excluded. Enterprise discounts can reach 75% through sales.",
                  "认证入口", "Verify eligibility", "https://help.openai.com/en/articles/9359041-openai-for-nonprofits",
                  chart: .init("非营利组织 Business Standard 每席月费（美元）", "Nonprofit Business Standard per seat per month (USD)", [
                      .init("年付折算", "Annual billing", 8),
                      .init("按月付费", "Monthly billing", 10)
                  ]),
                  icon: .billing),
            .init(.web, "初创公司合作权益", "Startup partner offers",
                  "获得指定合作投资机构支持的初创团队，可向投资方核对积分、技术支持与市场支持。没有统一公布的积分数或失效时间，以合作方活动和获批条件为准。",
                  "Startups backed by participating investors can check with their VC for credits, technical and go-to-market support. The program lists no universal grant or expiry. Check the partner offer and approval terms.",
                  "合作计划", "Startup program", "https://openai.com/business/why-openai/startups/",
                  icon: .tools)
        ])

        static let tools = GuideSection("ChatGPT 工具与托管", "ChatGPT tools and hosting", symbol: "square.grid.2x2", [
            .init(.plan, "深度研究、出图与 Dots", "Research, images and Dots",
                  "共享方案中深度研究和出图都计入用量。若另有研究报告月计数，从首次使用起每 30 天恢复。Codex 出图平均消耗约为类似纯文字任务的 3–5 倍。Dot 独立处理的工作暂不扣共享额度，转交 ChatGPT 或 Codex 的任务会扣。",
                  "Research and images draw on shared usage. Separate monthly research counters refresh every 30 days from first use. Codex image turns average 3–5 times a similar text turn. A dot’s own work is currently exempt, but tasks handed to ChatGPT or Codex count.",
                  "研究用量", "Research limits", "https://help.openai.com/en/articles/10500283-deep-research-in-chatgpt",
                  "https://learn.chatgpt.com/docs/pricing",
                  "https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits",
                  icon: .image,
                  visual: .table(.init("功能", "Feature", "共享额度", "Shared usage", "计量规则", "Rules"), [
                      .init("深度研究", "Deep research", "计入", "Counts", "如另有报告月计数，从首次使用起每 30 天恢复", "Separate monthly report counters reset every 30 days from first use"),
                      .init("出图", "Images", "计入", "Counts", "Codex 出图平均约为同类纯文字任务的 3–5 倍", "Codex image turns average 3–5× a similar text turn"),
                      .init("Dots", "Dots", "独立处理暂免", "Own work exempt", "转交 ChatGPT 或 Codex 的任务会扣", "Work delegated to ChatGPT or Codex counts")
                  ], note: .init("以上规则适用于共享方案。", "These rules apply to shared plans."))),
            .init(.plan, "语音、视频与屏幕共享", "Voice, video and screen sharing",
                  "网页与手机的 Free 语音额度浮动，Go 每滚动 24 小时可用 3 小时。共享套餐按账户额度计，视频和屏幕共享还可能单独受限。桌面语音扣积分时每连接 1 分钟耗 1.25 积分，发起的任务另计。",
                  "Free voice access varies on web and mobile. Go gets three hours per rolling 24 hours. Shared plans draw from their allowance. Video and screen sharing may have separate limits. When billed in credits, desktop voice costs 1.25 per connected minute, plus any tasks started.",
                  "语音规则", "Voice rules", "https://help.openai.com/en/articles/20001274-chatgpt-voice",
                  "https://learn.chatgpt.com/docs/pricing",
                  icon: .voice,
                  visual: .table(.init("场景", "Context", "语音计量", "Voice usage", "适用条件", "Terms"), [
                      .init("Free", "Free", "额度浮动", "Variable", "网页与手机", "Web and mobile"),
                      .init("Go", "Go", "3 小时", "3 hours", "每滚动 24 小时", "Per rolling 24 hours"),
                      .init("共享套餐", "Shared plans", "扣账户额度", "Shared quota", "视频和屏幕共享可能另有限制", "Video and screen sharing may have extra limits"),
                      .init("桌面语音", "Desktop voice", "每分钟 1.25 积分", "1.25 credits/min", "按积分结算时看连接时长，发起的任务另计", "When billed in credits, based on connected time. Tasks cost extra.")
                  ])),
            .init(.plan, "Skydive 实时协作", "Skydive live sessions",
                  "Pro 在欧洲经济区、英国和瑞士以外开放，Business 须有 Premium 席位。与 Codex 共用周额度，后台监听也计入。若按积分结算，每秒计费，Default 每分钟 50 积分，Pro 500 的 Fastest 每分钟 500 积分。",
                  "Available to Pro outside the EEA, UK and Switzerland, and to Business Premium seats. Listening in the background counts toward shared weekly usage. Credit billing is per second at 50 credits per minute on Default or 500 on Pro 500’s Fastest.",
                  "实时费率", "Live rates", "https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business",
                  icon: .video),
            .init(.plan, "办公插件与工作区智能体", "Office add-ins and workspace agents",
                  "支持的 Word、Excel、Sheets 和 PowerPoint 操作可占用套餐额度。按积分计时，表格每条约 5–20 积分，演示文稿约 10–50。通过 API 触发的应计费工作区智能体直接使用工作区积分。",
                  "Supported Word, Excel, Sheets and PowerPoint actions can use included usage. Credit estimates per message are 5–20 for spreadsheets and 10–50 for presentations. Billable workspace agents triggered by API draw workspace credits directly.",
                  "插件费率", "Add-in rates", "https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business",
                  icon: .file),
            .init(.web, "文件库空间", "Library storage",
                  "网页文件库的「设置 → 存储空间」显示已用和剩余。上限为 Free 512 MB、Go 4 GB、Plus 与 Business 20 GB、Pro 100 GB，Enterprise、Edu 和 Healthcare 每人 25 GB。上传次数恢复不会腾出空间。",
                  "On the web, open Library → Settings → Storage. Limits are 512 MB on Free, 4 GB on Go, 20 GB on Plus and Business, 100 GB on Pro, and 25 GB per user on Enterprise, Edu and Healthcare. Upload resets do not free space.",
                  "打开文件库", "Open Library", "https://chatgpt.com/library",
                  "https://help.openai.com/en/articles/20001052-using-library-to-manage-files-in-chatgpt",
                  icon: .storage),
            .init(.plan, "上传次数与项目文件", "Uploads and project files",
                  "Free 每天 3 个文件，常规上限每 3 小时 80 个，高峰可能降低。单文件最多 512 MB，文本和文档另限 200 万 Token。每个项目 Free 最多 5 个，Go 和 Plus 25 个，Pro、Business、Enterprise 和 Edu 40 个。",
                  "Free allows three uploads a day. The general cap is 80 per three hours and may drop at peak times. Files are capped at 512 MB, text and documents also at 2M tokens. Per project, Free allows five files, Go and Plus 25, Pro, Business, Enterprise and Edu 40.",
                  "文件限制", "File limits", "https://help.openai.com/en/articles/8555545-uploading-files-audio-and-videos-to-chatgpt",
                  chart: .init("个人套餐每个项目的文件上限（个）", "Personal plans · maximum files per project", [
                      .init("Free", "Free", 5),
                      .init("Go / Plus", "Go / Plus", 25),
                      .init("Pro", "Pro", 40)
                  ]),
                  icon: .file),
            .init(.web, "Sites 网站托管", "Sites hosting",
                  "官方计划免费托管至 2027 年 1 月 31 日，2 月 1 日起超额计费。每月所有站点共用托管额度，Plus 125 积分、Pro 375 积分、Business 每席 125 积分。流量、数据库、文件和域名分别计量。Enterprise 按合同。",
                  "Hosting is scheduled to be free through Jan 31, 2027, with overage billing from Feb 1. All sites share 125 hosting credits per month on Plus, 375 on Pro or 125 per Business seat. Traffic, databases, files and domains are metered separately. Enterprise terms vary.",
                  "托管估算", "Cost calculator", "https://learn.chatgpt.com/docs/sites/usage-and-cost",
                  icon: .cloud)
        ])

        static let api = GuideSection("OpenAI 开发者平台", "OpenAI API platform", symbol: "chevron.left.forwardslash.chevron.right", [
            .init(.web, "API 赠金明细与适用范围", "API grants and exclusions",
                  "选择绑定的组织查看发放和到期。订阅赠金优先抵扣支持的 API 及 Playground 消费，不覆盖通过 API 密钥使用 Codex，也不补充 ChatGPT 订阅。解绑立即失去剩余赠金，换组织须等续费。",
                  "Choose the linked organization to check grants and expiry. Subscription grants apply first to eligible API and Playground charges. They exclude Codex via API key and do not refill ChatGPT. Unlinking forfeits the remainder immediately. Switching organizations requires waiting for renewal.",
                  "赠金明细", "Credit grants", "https://platform.openai.com/settings/organization/billing/credit-grants",
                  "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions",
                  icon: .credits,
                  visual: .table(.init("用途", "Use", "订阅赠金", "Plan grants", "规则", "Terms"), [
                      .init("API 和 Playground", "API and Playground", "优先抵扣", "Applied first", "仅限符合条件的消费", "Eligible charges only"),
                      .init("Codex", "Codex", "不抵扣", "Excluded", "通过 API 密钥使用时", "When using an API key"),
                      .init("ChatGPT", "ChatGPT", "不补充", "No refill", "不能增加订阅额度", "Cannot extend plan usage")
                  ], note: .init("选择已绑定组织查看发放和到期。解绑会立即失去剩余赠金，换组织须等续费。", "Select the linked organization for grant amounts and expiry. Unlinking forfeits the remaining grant immediately. Wait for renewal to switch organizations."))),
            .init(.web, "API 密钥用量与费用", "API key usage and cost",
                  "Codex 使用自己的 API 密钥时，本地任务按 API 费率计，不能单靠密钥使用云端审查和 Slack。按组织、项目和日期查看 Token 与费用。费用报表列出消耗，实际付款还要扣除适用的抵扣金。",
                  "Local Codex tasks using your own API key are charged at API rates. A key alone cannot enable cloud reviews or Slack. Filter tokens and costs by organization, project and date. Reported costs may differ from payments after eligible credits.",
                  "API 用量", "API usage", "https://platform.openai.com/usage",
                  "https://learn.chatgpt.com/docs/pricing",
                  "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions",
                  icon: .key),
            .init(.web, "API 预付余额与自动充值", "Prepaid API billing",
                  "预付组织的赠金额度耗尽后会使用已购余额。余额耗尽时请求可能失败，已启用自动充值则可能扣款。充值月上限仅约束自动购买。购买的 API 额度通常 1 年有效，日本在 2026 年 11 月 13 日后购买的为 180 天。",
                  "Prepaid organizations use purchased credits after grants. Requests can fail at zero or trigger a charge if auto-recharge is enabled. Its monthly cap only limits automatic purchases. API purchases normally expire after one year, or 180 days in Japan for purchases after Nov 13, 2026.",
                  "API 账单", "API billing", "https://platform.openai.com/settings/organization/billing/overview",
                  "https://help.openai.com/en/articles/8264644-setting-up-and-managing-prepaid-api-billing",
                  icon: .billing),
            .init(.web, "API 速率与月度限额", "API rate and spend limits",
                  "按组织和项目核对模型每分钟及每天的请求数、Token 数和图片速率，任一项都可能先达限。公开月度支出上限 Free、Build、Launch、Grow 依次为 100、500、5,000、200,000 美元。这些金额不会作为赠金到账。",
                  "Check per-model request, token and image rates for your organization and project. Any limit can bind first. Published monthly spend ceilings are $100 on Free, $500 on Build, $5,000 on Launch and $200,000 on Grow. They grant no funds.",
                  "项目限额", "API limits", "https://platform.openai.com/settings/organization/limits",
                  "https://developers.openai.com/api/docs/guides/rate-limits",
                  icon: .speed),
            .init(.web, "自愿共享数据的 API 优惠", "Opt-in API data sharing",
                  "仅已获资格、余额为正且所有者同意共享输入输出的项目适用。两组模型每日各共享一份额度，Build 最多 25 万和 250 万 Token，Launch、Grow 最多 100 万和 1,000 万。UTC 零点恢复，越界请求整笔计费。共享评估数据另有每周最多 7 次免费评估。",
                  "Eligible projects require a positive balance and owner consent to share inputs and outputs. The two model pools allow up to 250K and 2.5M tokens daily on Build or 1M and 10M on Launch and Grow. They reset at midnight UTC. Crossing requests are fully billed. Sharing eval data separately covers up to seven runs weekly.",
                  "核对资格", "Check eligibility", "https://platform.openai.com/settings/organization/data-controls/sharing",
                  "https://help.openai.com/en/articles/10306912-sharing-feedback-evaluation-and-fine-tuning-data-and-api-inputs-and-outputs-with-openai",
                  icon: .security,
                  visual: .table(.init("套餐", "Plan", "第一组每日上限", "Pool 1 daily cap", "第二组每日上限", "Pool 2 daily cap"), [
                      .init("Build", "Build", "25 万 Token", "250K tokens", "250 万 Token", "2.5M tokens"),
                      .init("Launch / Grow", "Launch / Grow", "100 万 Token", "1M tokens", "1,000 万 Token", "10M tokens")
                  ], note: .init("仅限有资格、余额为正且所有者同意共享输入输出的项目。各组模型共用组内额度，UTC 零点恢复，越界请求整笔计费。另共享评估数据每周最多免费评估 7 次。", "Projects must qualify, have a positive balance and have owner consent to share inputs and outputs. Models share each pool. Caps reset at midnight UTC. Requests crossing a cap are billed in full. Sharing evaluation data separately covers up to seven runs a week.")))
        ])
    }
}
