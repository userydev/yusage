# 发布 YUsage

在 `scripts/Info.plist` 更新版本。发布标签 `vX.Y.Z` 与 `CFBundleShortVersionString` 一致，每次发布递增 `CFBundleVersion`。发布提交和注解标签使用发布账号的 GitHub noreply 地址。

公开版以 `main` 为基线。`dev` 保留完整开发功能，从中选取改动时核对公开版范围。确认菜单栏直接显示额度、主窗口默认打开「额度一览」，并检查消息、提醒和 Agent 管理。在待发布的 `main` 上运行 `swift test` 和 `node --test Tests/Chrome/*.test.mjs`，通过后为发布提交添加注解标签。在该标签对应的源码中运行下面的命令。

```sh
sh scripts/package-release.sh
```

脚本在 `dist/` 下生成 Apple 芯片和 Intel 通用的 DMG 及 SHA-256 校验文件。DMG 内含 YUsage.app 和「应用程序」快捷入口。核对包内的版本、构建号及架构，打开镜像检查可拖拽安装，再将 DMG 和校验文件上传到该标签对应的 GitHub Release。

从同一标签用 `git archive` 打包可选的 Chrome 扩展。ZIP 内保留 `ChromeExtension/`、`scripts/install-chrome.sh` 和 `docs/chrome.md` 的相对路径，扩展版本取自 `ChromeExtension/manifest.json`。在临时用户目录验证安装脚本并核对扩展内容，将 ZIP 的 SHA-256 追加到同一校验文件后一起上传。
