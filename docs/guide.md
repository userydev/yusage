# YUsage 使用指南

[返回首页](../README.md) · [English](guide.en.md) · [常见问题](#常见问题) · [离线查看](#离线查看) · [源码构建](#源码构建与排查)

## 校验安装包

v0.1.10 使用临时签名（ad hoc），没有使用 [Developer ID Application 分发证书](https://developer.apple.com/help/account/certificates/certificates-overview/)签名，也没有经过 Apple 公证。Apple Development 证书用于开发调试，不能替代分发证书。首次打开时，macOS 可能提示无法验证开发者，或 Apple 无法检查此 App 是否包含恶意软件。

请从[项目发布页](https://github.com/userydev/yusage/releases/latest)下载 DMG 和 `YUsage-v0.1.10-SHA256SUMS.txt`，放在同一目录，在该目录运行以下命令。检查扩展时，将 DMG 文件名换成 `YUsage-Chrome-v1.1.2.zip`。

```sh
grep 'YUsage-v0.1.10-macOS.dmg$' YUsage-v0.1.10-SHA256SUMS.txt | shasum -a 256 -c -
```

输出 `OK` 只说明文件与校验清单一致，无法验证发布者身份。**校验失败、来源不明，或系统提示文件已损坏、会损害电脑时，请停止安装。**

如果只遇到上面的开发者或公证提示，且你确认来源可信、文件未经改动，可在尝试打开后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445)前往「系统设置 → 隐私与安全性」，仅对 YUsage 选择「仍要打开」。无需关闭系统安全保护。

### 从旧版本升级

**v0.1.0 至 v0.1.3 用户请优先升级。** 旧版可能使用 Claude 登录令牌发起额度查询。退出旧版，下载[最新发布包](https://github.com/userydev/yusage/releases/latest)并校验。v0.1.4 起，Claude 个人额度只在本机读取。升级无需删除数据目录，也无需向 YUsage 提供密钥。

从 v0.1.8 或更早的版本升级时，请从发布页下载安装包。自 v0.1.9 起，可以在主窗口侧栏底部点[检查更新](product.md#更新-yusage)，下载并校验新版。打开安装包后，先退出 YUsage，再将新版拖到「应用程序」并选择替换。

覆盖安装保留设置、额度历史、消息和原有用量索引。从 v0.1.6 至 v0.1.8 升级会保留公开消息和个人到账提醒各自的开关。从 v0.1.5 或更早版本升级时，已静音公开消息的 Agent 默认也会静音个人到账提醒，可在行菜单分别调整。

v0.1.8 及以上版本从[主分支](feed.md)读取精选消息。Chrome 扩展仍为 1.1.2，已安装此版本无需操作。使用 1.1.1 时，请按[扩展升级说明](chrome.md)更新并重新加载。

## 查看额度

左键点菜单栏图标，打开[额度弹窗](screenshots/menu-zh-Hans.png)。百分比表示剩余额度。看到「上次」时请留意读数时间，看到「待确认」时请等待下一次刷新。框内的短横线表示重置时间未知，百分比栏的横线表示这个周期没有可显示的读数。

右键点菜单栏图标，或点弹窗底部的窗口按钮，打开[额度一览](screenshots/quotas-zh-Hans.png)。

- 点带箭头的名称展开套餐、模型额度、重置卡和余额等详情。不同客户端提供的字段见[支持的客户端](../README.md#支持的客户端)。
- 把指针放在名称上查看来源和时间。点 **刷新额度** 单独查询。Gemini 的 **读取本地** 仅重读快照和已授权的面板，要联网获取新数据，请用 [Chrome 扩展](chrome.md)的 **刷新全部**。
- 右侧热力图根据同一账户、同一周期相邻两次额度读数的差值计算消耗。颜色越深表示消耗越多，空心格表示该时段没有读数。

## 选择 Claude 额度来源

打开 **Agent 管理 → Claude Code**，在本地读取说明旁选择来源。升级后默认「自动选择」。三种方式都只读本机数据，YUsage 不主动请求 Claude API。每轮检查后等待 10 分钟，唤醒和「刷新本地」也只重读文件。

| 选项 | 适合谁 | 可以看到什么 |
| --- | --- | --- |
| 自动选择 | 同时用 Desktop 和 CLI | 先看 15 分钟内的 Desktop 缓存，再看 30 分钟内的状态栏快照，最后看 Desktop 历史。重置卡独立读取 |
| 仅 Desktop | 使用桌面应用，或需要查看重置卡 | 缓存中的模型详情、消费、卡片和周期额度。历史可补充用量比例。无需安装 CLI 或配置状态栏 |
| 仅 CLI 状态栏 | 只用 Claude Code CLI | 5 小时和周额度、重置时间。跳过 Desktop 文件，无法监控个人卡片到账 |

**使用 Desktop**　登录 Claude Desktop，打开「设置 → 用量」，再回到 YUsage 点 **刷新本地**。Desktop 需要留下可识别的账号、组织和用量数据。没有缓存时，YUsage 会等待快照或标出上次读数。卡片显示横线表示库存未知。

**使用 CLI**　[Status Line](https://code.claude.com/docs/en/statusline) 是 Claude Code CLI 的可选功能。已有状态栏命令时，保留原命令，在它前面加上下面这段（包括末尾的管道符）。仅登录 CLI 或打开 Desktop 都不会接入这条管道。

```sh
/Applications/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline |
```

Claude Code 更新状态栏时会传入 JSON。YUsage 提取其中的额度字段，原始输入继续传给原命令。请仅连接可信的后续命令。切到「仅 Desktop」后，管道仍原样传递输入，YUsage 停止写入状态栏快照。

**两个客户端的账号不同**　自动模式不会拼接不同账号或组织的数据。此时它只接受与 CLI 匹配的快照。要看桌面端账号，请切到「仅 Desktop」。切换来源保留历史、消息和提醒偏好，暂停监控时可手动刷新。[账号匹配与联网范围](product.md#联网与登录凭据)

## 菜单栏样式

点 **菜单栏图标 → 齿轮** 打开[样式设置](screenshots/menu-settings-zh-Hans.png)。默认常驻 Codex 和 Claude Code。可对照[放大的样式示例](screenshots/menu-styles-zh-Hans.png)选择外观，图中各工具的左框为 5 小时额度，右框为周额度。

| 设置 | 效果 |
| --- | --- |
| 菜单栏风格 | **彩色**保留各 Agent 的颜色。**黑色**使用随菜单栏明暗变化的单色。 |
| 额度外框 | 在**方形**和**圆形**之间切换。 |
| 全局像素形状 | **像素**是方块，**圆形**是实心圆点，**拼豆**带圆孔。设置也会应用到热力图和侧栏状态灯。 |
| 额度显示 | 可**同时显示**额度周期，或**每 5 秒轮换**显示一个周期。 |

### 选择显示哪些 Agent

| 菜单栏显示 | 行为 |
| --- | --- |
| 自选常驻 | 在一个 YUsage 菜单栏项中显示最多四个选定的 Agent。 |
| 单格轮询 | 每 12 秒换一个 Agent。 |
| 事件优先 | 优先显示有未读重置消息或近期重置的 Agent。 |
| 跟随应用 | 给每个正在运行且启用监控的桌面 Agent 单独显示额度项。按住 ⌘ 可把它拖到对应应用的菜单栏图标旁。 |

常驻、轮询和事件优先模式下，前台受监控的 Agent 优先显示。Grok Build 和 Cursor 共用 Grok Build 登录及额度，在「跟随应用」中也共用一个菜单栏项。
Orca、T3 Code、cmux 或 YDouble 在前台时，菜单栏显示自选常驻的额度。离开这些应用后，恢复所选模式。
有未读公开重置或发卡消息时，菜单栏还会显示红喇叭、红票券或红点。

## 消息与提醒

在[消息页](screenshots/messages-zh-Hans.png)点 **开启系统通知**，再到 **额度一览** 点对应行的 **…**。各项开关独立生效，周期重置提醒默认关闭。

| 开关 | 何时通知 |
| --- | --- |
| 周期重置提醒 | 对应账号已进入新周期，读取到额度恢复。 |
| 公开重置消息通知 | 订阅源发布匹配的预告、全员重置或公开发卡消息。静音后仍可在消息页阅读。 |
| 个人重置卡到账提醒 | Codex 或 Claude Code 账户显示新卡、库存增长或有卡待生效。独立于公开通知。 |

**消息** 汇总公开重置、发卡公告和个人到账记录。可按 Agent 或未读状态筛选，查看本地时区的生效时间，也能打开原帖。

### 如何核对来源

- [五个公开源及读取间隔](../README.md#重置消息数据源)由[订阅配置](../Sources/YUsageCore/PublicResetPost.swift)决定。两个 X 账号经第三方 FxTwitter 读取。GeminiReset 的 RSS 收录 `@_mohansolo`、`@_anshulr` 和 `@antigravity` 的一次性重置。同一活动的原帖、镜像和[精选消息](feed.md)会合并。
- [Codex 重置卡](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex)与普通积分分开计算。Claude 只从 Desktop 缓存获取卡片，不计入已暂停、过期或不可用的卡。缺少库存信息时保持未知。首次读取或切换账户时建立基准。[账户数据解析](../Sources/YUsageCore/ProviderDecoders.swift) · [到账判断](../Sources/YUsageCore/CreditMonitoring.swift)
- Antigravity 使用 `agy` 1.1.11 及以上版本，分别通过 `-p /quota` 和 `-p /credits` 读取模型额度和 Google AI 点数。Google AI 和 Flow 的余额可能重叠，不能直接相加。[各客户端的读取与刷新规则](product.md)

## 常见问题

**登录了，为什么还是「—」或旧读数？**　到 Agent 管理核对来源、监控状态和上次读取时间。Claude 用户请检查[所选来源](#选择-claude-额度来源)。本地快照缺失、格式改变或账号不匹配时，YUsage 不会改用网络查询。[Claude 登录说明](https://code.claude.com/docs/en/authentication)

**发卡公告出来了，为什么没到账？**　公告表示活动开始，资格和实际库存取决于账户。第一次看到库存只建立基线。余额、积分和重置卡是不同的数据。

**到了时间为什么还没恢复？**　倒计时结束后先显示「待确认」。下一次读到新周期和恢复的额度才会确认。限流时手动刷新也要等待。

**怎么测试通知？**　打开主窗口右上角的齿轮，点 **发送测试通知**。如果没有收到，检查系统设置的「通知」和专注模式。测试通知成功后，还要确认对应 Agent 的监控与提醒开关。

**怎样暂停所有联网查询？**　先停用 Chrome 扩展或关闭 Gemini 监控，再退出 YUsage。需要离线查看时按下文的命令启动桌面端。

## 离线查看

设置、额度和消息默认保存在 `~/Library/Application Support/YUsage/`。旧版用量索引会保留，公开版不再读写该索引。

**桌面端离线模式仅对本次启动生效。** 退出应用后运行下面的命令。下次正常启动恢复原设置。Chrome 扩展独立运行，桌面端退出或离线时仍可每 10 分钟查询一次，详见[扩展的联网范围和暂停方式](chrome.md)。

```sh
open /Applications/YUsage.app --args --offline --show-quotas
```

## 源码构建与排查

需要 Swift 6 和 macOS 开发工具。Xcode 16 需要 macOS 14.5 或以上，macOS 14.0–14.4 可改用独立 Swift 6 工具链。 [Swift 安装说明](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

- `swift run YUsage --probe-claude-local` 离线检查 Claude 的来源、时间、剩余额度、重置时间及卡片摘要。
- `swift run YUsage --probe` 检查所有来源，其他 Agent 可能联网。
- `swift run YUsage --probe-public-feeds` 检查公开订阅的读取状态。
- 已有 Claude Code 状态栏可用绝对路径在管道最前添加 `YUsage --capture-claude-statusline`。原始输入会传给后面的命令。
- 已核实的官方活动可写入数据目录中的 `credit-announcements.json`。
  每个对象包含 `id`、`agent`、`title`、`sourceURL`、`opensAt`、`eligibility`，
  使用受支持的官方 HTTPS 链接和未来的 ISO 8601 时间。
- `swift test` 运行测试。 [发布流程](releasing.md) · [图标生成脚本](../Artwork/make-icon.cjs)

## 许可证

YUsage 使用 MIT 许可证。依赖 `libzstd` 及其中的 xxHash 使用 BSD 许可。
Agent 标志来自 Lobe Icons，历史原型包含 RunCat365 和 Lucide 素材。
[MIT](../LICENSE) · [Lobe Icons](../Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) ·
[zstd](../scripts/licenses/zstd.txt) · [xxHash](../scripts/licenses/xxhash.txt) ·
[RunCat365](research/menu-prototypes/assets/RunCat365-LICENSE.txt) ·
[Lucide](research/menu-prototypes/assets/Lucide-LICENSE.txt)
