# YUsage Chrome 扩展

简体中文 · [English](chrome.en.md)

需要 **Chrome 120 或更高版本**。弹窗跟随 Chrome 的界面语言。下图为示例读数。

<img src="screenshots/chrome-zh-Hans.png" width="356" alt="扩展显示 Gemini 余量、三种余额、读取时间和刷新全部按钮">

在 Chrome 登录要监控的 Google 账号。只在一个 Chrome 个人资料中加载扩展。多个个人资料共用同一份本机快照，账号切换后应核对余额的采集时间。

## 安装与更新

1. 安装包含 Chrome 接收功能的新版应用到 `/Applications/YUsage.app`。
2. 从 [v0.1.6 发布页](https://github.com/userydev/yusage/releases/tag/v0.1.6) 下载 `YUsage-Chrome-v1.1.2.zip`，解压并在终端进入解压后的文件夹。也可直接使用项目根目录。运行 `sh scripts/install-chrome.sh`。脚本将扩展放入 `~/Library/Application Support/YUsage/ChromeExtension`，注册当前用户的 [Chrome 原生消息](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) 主机。
3. 打开 `chrome://extensions/`。开启开发者模式，点击「加载已解压的扩展程序」，按 **⌘⇧G** 粘贴脚本输出的目录并选中。
4. 点击 Chrome 工具栏的 YUsage 查看读数。点「刷新全部」立即联网查询，连续两次刷新至少间隔 30 秒。桌面端「读取本地」只检查本机快照和已授权的面板。

**从 1.1.1 升级**　运行新脚本，在 Chrome 的扩展管理页找到已有的 YUsage，点「重新加载」。扩展 ID、权限和原有读数保持不变。只替换桌面应用不会更新扩展。

**退出 YUsage 或以 `--offline` 启动，Chrome 仍会独立查询。** 在「Agent 管理 → Gemini」关闭监控，扩展会在下一轮请求前检查。也可以直接在 Chrome 里停用扩展。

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

卸载 Chrome 扩展后可移除扩展安装目录和 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/work.ydev.yusage.json`，不会删除历史额度。

## 常见问题

- **未连接本机 YUsage**　确认应用位于 `/Applications/YUsage.app`，用当前用户重新运行脚本并在 Chrome 重新加载扩展。
- **登录已失效**　检查 Chrome 默认 Google 账号。切换账号后按各条读数的采集时间核对。
- **页面有余额，扩展没读到**　确认没有暂停、休眠或限流。网页响应格式可能变化，核对来源网站与上次成功时间。

## 开发验证

运行 `node --test Tests/Chrome/*.test.mjs` 和 `swift test`。完成应用构建后运行 `python3 Tests/Chrome/native.py`，使用临时数据目录验证消息格式、来源限制、权限和暂停行为。
