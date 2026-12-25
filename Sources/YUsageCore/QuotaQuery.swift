import Foundation

// Keep the command preview and the provider on the same arguments.
public enum QuotaQuery {
    public static let codex = ["app-server", "--listen", "stdio://"]
    public static let codexMethod = "account/rateLimits/read"
    public static let copilot = ["--headless", "--stdio", "--no-auto-update", "--no-custom-instructions",
                                 "--disable-builtin-mcps", "--log-level", "error"]
    public static let copilotAuth = "auth.getStatus"
    public static let copilotMethod = "account.getQuota"
    public static let grokHelp = ["--help"]
    public static let grokAccount = ["whoami", "--format", "json"]
    public static let grokUsage = ["usage", "--json"]
    public static let agyVersion = ["--version"]
    public static let agyQuota = "/quota"
    public static func agy(_ command: String) -> [String] {
        ["-p", command, "--output-format", "json", "--print-timeout", "12s"]
    }
    public static let kimi = URL(string: "https://api.kimi.com/coding/v1/usages")!

    public static var openCodeLogin: URL {
        let base = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share", directoryHint: .isDirectory)
        return base.appending(path: "opencode/auth.json")
    }
}

public struct ClaudeQuotaPaths: Sendable {
    public static let snapshotName = "claude-statusline.json"
    let desktopProfile: URL
    public let cache: URL
    public let statusLine: URL
    public let history: URL

    public init(files: UsageFiles, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let desktop = home.appending(path: "Library/Application Support/Claude")
        desktopProfile = desktop.appending(path: "config.json")
        cache = desktop.appending(path: "Cache.noindex/Cache_Data")
        statusLine = files.directory.appending(path: Self.snapshotName)
        history = desktop.appending(path: "plan-usage-history.json")
    }
}
