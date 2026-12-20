# YUsage Chrome 扩展

在 Chrome 登录要监控的 Google 账号。只在一个 Chrome 个人资料中加载扩展。多个个人资料共用同一份本机快照，账号切换后应核对余额的采集时间。

## 安装与更新

1. 安装包含 Chrome 接收功能的新版应用到 `/Applications/YUsage.app`。
2. 从 [GitHub Releases](https://github.com/userydev/yusage/releases/latest) 下载同一版本下的 Chrome 扩展 ZIP，解压并在终端进入解压后的文件夹。也可直接使用项目根目录。运行 `sh scripts/install-chrome.sh`。脚本将扩展放入 `~/Library/Application Support/YUsage/ChromeExtension`，注册当前用户的 [Chrome 原生消息](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) 主机。
3. 打开 `chrome://extensions/`。开启开发者模式，点击「加载已解压的扩展程序」，选择上述目录。更新时再次运行脚本，然后只重新加载 YUsage 扩展。
4. 点击 Chrome 工具栏的 YUsage 查看读数。点「刷新全部」立即联网查询，连续两次刷新至少间隔 30 秒。桌面端「读取本地」只检查本机快照和已授权的面板。

## 后台查询

Chrome 运行且已登录时，扩展每 10 分钟检查一次以下来源。使用默认账号，无需打开网页、展开面板或授权辅助功能。扩展不注入页面脚本，不读取浏览历史，也不会生成对话、创建视频或连接 Colab 运行时。

| 来源 | 查询方式 | 保存内容 |
| --- | --- | --- |
| [Gemini 用量](https://gemini.google.com/usage) | 网页的 `UsagePageQuery` | 5 小时和周已用百分比、重置时间、明确返回的 AI 点数 |
| [Google One](https://one.google.com/ai/activity) | `GET /ai/activity?hl=en`，识别活动列表前的余额 | Google AI 点数 |
| [Flow](https://flow.google.com/) | `GET /` 后在同一站点调用只读 `nzlxg` 查询 | Flow 可用总额、有效的下次重置时间 |
| [Colab](https://github.com/googlecolab/google-colab-cli/blob/main/src/colab_cli/client.py) | `GET /tun/m/ccu-info?authuser=0` | `currentBalance` 可用计算单元 |

Flow 可用总额可能包含 Google AI 点数，不能把两项相加。Google One 和 Gemini 都明确返回 AI 点数时，使用时间较新的读数。各来源分别显示上次成功时间，查询失败时保留原值和时间，没有读数则显示「—」。

网页接口可能随 Google 更新而变化。Gemini 查询标识失效时从官方用量页与静态资源中重新定位，静态资源只按文本解析。参考 [Gemini Usage 的网页用量说明](https://github.com/lobner/gemini-usage#how-the-extension-reads-the-page)。Flow 表单参数只用于当次同站请求。扩展不保存或转发网页正文、登录凭据和活动明细。

Chrome 退出或系统休眠时无法按时轮询。各来源独立重试，登录失效延后一小时，限流延后 20 至 120 分钟。手动刷新也遵守限流等待时间。扩展不弹登录提示。

## 本机存储与暂停

扩展只通过原生消息传递来源、数值及时间，不传令牌、Cookie、对话或网页内容。Chrome 本地保存查询标识、同步状态和最近读数。应用的原生接收程序按来源写入 `~/Library/Application Support/YUsage/chrome-{gemini,ai,flow,colab}.json`，桌面端合并到本机额度记录。后台不监听网络端口。

在「Agent 管理 → Gemini」关闭额度监控后，扩展在下次联网前检查暂停设置。退出桌面应用或以 `--offline` 启动只改变桌面应用的行为。要停用整个扩展，在 Chrome 扩展管理页关闭 YUsage。卸载后可移除扩展安装目录和 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/work.ydev.yusage.json`，不会删除历史额度。

## 开发验证

运行 `node --test Tests/Chrome/*.test.mjs` 和 `swift test`。完成应用构建后运行 `python3 Tests/Chrome/native.py`，使用临时数据目录验证消息格式、来源限制、权限和暂停行为。
