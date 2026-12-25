# 发布与验收

简体中文 · [English](releasing.en.md) · [返回首页](../README.md)

## 准备版本

公开版从 `main` 发布。只挑选符合[产品范围](product.md)的改动。核对工作树、远端和发布账号。更新 `scripts/Info.plist` 的短版本号和递增的构建号。扩展有改动时同步更新 `ChromeExtension/manifest.json`、两种语言的指南和下载文件名。保留扩展 ID 及现有数据路径。

定期按官方来源手动核对 [Guides](../Sources/YUsage/Guides) 中的中英文正文、卡片摘要、图表和链接。完成全量核对后，在 [AgentUsageGuide.swift](../Sources/YUsage/AgentUsageGuide.swift) 更新 `UsageGuide.reviewed`。资料随应用打包，无需单独部署。

## 测试与打包

使用 macOS、Swift 6、Xcode 命令行工具、Node.js 和 Python 3。在待发布提交的干净工作树中运行下列命令。设置截图目录可以执行界面截图测试。

```sh
export YUSAGE_SNAPSHOT_DIR="$(mktemp -d)"
swift test
node --test Tests/Chrome/*.test.mjs
bash Tests/push-reset.sh
.build/debug/YUsage --validate-feed resets.json
sh scripts/package-release.sh
```

默认制作临时签名的通用 DMG、Chrome ZIP 和覆盖两者的 SHA-256 清单。脚本最后打印 DMG 路径。用它所在的目录运行 `sh scripts/verify-release.sh <目录>`。脚本会检查校验值、镜像、签名、架构、最低系统版本、Claude 本地读取、Chrome 原生通信和 ZIP 内容。运行安装脚本测试需要本机已有 `/Applications/YUsage.app`，测试只写临时用户目录。

**Claude 本地读取回归**　`verify-release.sh` 在 DMG 内运行 [verify-claude-local.sh](../scripts/verify-claude-local.sh)。沙箱在尝试联网或创建子进程时终止测试进程。测试使用隔离目录和模拟身份，覆盖无 CLI 的 Desktop、仅 CLI、自动选择、连续刷新、快照缺失和切换账号。状态栏原始输入必须原样传递，保存的快照权限为 `0600`，不含原始会话或账号标识。结合缓存解析、跨账号和唤醒单元测试检查。公开消息源可用性另行记录。

**Developer ID 分发**　如有可用的 Developer ID Application 证书和钥匙串中的 notarytool 配置，打包前同时设置 `YUSAGE_DEVELOPER_ID` 和 `YUSAGE_NOTARY_PROFILE`。前者是证书完整名称，后者是配置名。脚本会对应用启用强化运行时、签名应用和 DMG、提交 Apple 公证并装订票据。任一步骤失败即停止。不要把凭据写入项目。[Apple 公证流程](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

**调试符号**　打包脚本只从应用内的可执行文件副本移除本地符号，再签名。SwiftPM 的原始二进制和 `YUsage.dSYM` 留在构建目录。发布前用 `xcrun dwarfdump --uuid` 逐架构核对应用和 dSYM，按版本保存匹配的 dSYM，便于还原崩溃调用栈。

## 发布清单

- [ ] 离线检查各 Agent 的额度获取步骤、命令复制和中英文权益目录。确认浏览资料和离线检查更新均不发请求。
- [ ] 用浏览器在干净环境下载，保留下载属性，检查系统提示和首次打开入口。分别记录 Apple 芯片、Intel 和最低支持系统的实测范围。
- [ ] 用旧版模拟设置覆盖升级，核对语言、固定项、静音选择、额度历史、消息与旧索引。确认无日历、会话或 Token 分析入口。
- [ ] 检查五种额度状态、深浅色和中英文。核对周期、公开和到账三类开关，覆盖拒绝授权、重新授权和测试通知。
- [ ] 在隔离浏览器配置中加载扩展，检查暂停、恢复、限流退避。用 `swift run YUsage --probe-public-feeds` 检查五个公开源，回放单源失败测试并验证[精选示例](feed.md)。
- [ ] 检查双语 README、本地链接、图片和版本号。发布提交和注解标签使用发布账号的 GitHub noreply 地址。标签 `vX.Y.Z` 必须与短版本一致。
- [ ] 从同一提交打包并复核。在发布页上传 DMG、ZIP 和校验文件，写明签名及公证状态、升级保留项和扩展重载步骤。发布后重新下载并核验文件、标签与远端 `main`。
- [ ] 确认 GitHub 最新正式版包含 `YUsage-vX.Y.Z-macOS.dmg`，附件元数据中的 `size` 和 `digest` 与本地文件大小和 SHA-256 一致。验证「检查更新」只提供更高版本，校验失败时不能打开安装包。
