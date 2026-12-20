import CryptoKit
import Foundation

public enum Agent: String, CaseIterable, Codable, Identifiable, Sendable {
    case codex, claude, gemini, antigravity, cursor, grok, opencode, kimi, copilot, deepseek

    public var id: Self { self }

    public var name: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        case .cursor: "Cursor"
        case .grok: "Grok Build"
        case .opencode: "OpenCode"
        case .kimi: "Kimi Code"
        case .copilot: "GitHub Copilot"
        case .deepseek: "DeepSeek TUI"
        }
    }

    public var desktopBundleIdentifier: String? {
        switch self {
        case .codex: "com.openai.codex"
        case .claude: "com.anthropic.claudefordesktop"
        case .gemini: "com.google.GeminiMacOS"
        case .antigravity: "com.google.antigravity"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .grok: "com.anysphere.sand"
        case .copilot: "com.github.githubapp"
        case .opencode, .kimi, .deepseek: nil
        }
    }

    public var quotaOwner: Agent { self == .cursor ? .grok : self }
    public static let supportedAgents = allCases.filter { $0 != .deepseek }
    public static let displayedAgents = supportedAgents.filter { $0.quotaOwner == $0 }

    public var monitorsQuota: Bool {
        switch self {
        case .codex, .claude, .gemini, .antigravity, .cursor, .grok, .kimi, .copilot: true
        case .opencode, .deepseek: false
        }
    }

    public func periods(in group: QuotaGroup?) -> [QuotaPeriod] {
        switch self {
        case .codex, .claude, .gemini, .antigravity, .kimi:
            return [.fiveHours, .week]
        case .cursor, .grok, .copilot:
            return QuotaPeriod.allCases.filter { group?.windows[$0] != nil }
        case .opencode, .deepseek:
            return []
        }
    }
}

public enum QuotaPeriod: String, CaseIterable, Codable, Identifiable, Sendable {
    case fiveHours, week, month

    public var id: Self { self }
    public var name: String {
        switch self {
        case .fiveHours: "5 小时额度"
        case .week: "周额度"
        case .month: "月额度"
        }
    }

    public var windowMinutes: Int {
        switch self {
        case .fiveHours: 300
        case .week: 10_080
        case .month: 43_200
        }
    }

    public var bucketMinutes: Int {
        switch self {
        case .fiveHours: 5
        case .week: 180
        case .month: 720
        }
    }

    public var columns: Int { windowMinutes / bucketMinutes / Self.rows }
    public var bucketCaption: String {
        switch self {
        case .fiveHours: "5 分/格"
        case .week: "3 时/格"
        case .month: "12 时/格"
        }
    }

    public static let rows = 4
}

public struct QuotaWindow: Codable, Hashable, Sendable {
    public let used: Double
    public let resetAt: Date?
    public let startAt: Date?
    public var remaining: Double { 100 - used }

    public init?(used: Double, resetAt: Date?, startAt: Date? = nil) {
        guard used.isFinite, used >= 0 else { return nil }
        self.used = min(100, used)
        self.resetAt = resetAt
        self.startAt = startAt
    }
}

public enum QuotaSource: String, Codable, Sendable {
    case geminiUsage, geminiImport, geminiWeb, codexAppServer, claudeOAuth, claudeCLI, claudeStatusLine, claudeDesktopCache, claudeDesktop, antigravityCLI, cursorDesktop, grokCLI, kimiCode, copilotCLI

    public var label: String {
        switch self {
        case .geminiWeb: "Gemini 网页 · Chrome 扩展"
        case .geminiUsage: "Gemini 用量限额"
        case .geminiImport: "手动导入 Gemini 用量"
        case .codexAppServer: "Codex CLI"
        case .claudeOAuth: "Claude Code 登录"
        case .claudeCLI: "Claude Code /usage"
        case .claudeStatusLine: "Claude Code Status Line"
        case .claudeDesktopCache: "Claude Desktop 本地缓存"
        case .claudeDesktop: "Claude Desktop 用量历史"
        case .antigravityCLI: "Antigravity CLI"
        case .cursorDesktop: "Cursor 本机登录"
        case .grokCLI: "Grok Build CLI"
        case .kimiCode: "Kimi Code 登录"
        case .copilotCLI: "GitHub Copilot CLI"
        }
    }

    public var canConfirmReset: Bool { self != .claudeDesktop && self != .geminiUsage && self != .geminiImport && self != .geminiWeb }
}

public struct QuotaGroup: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let windows: [QuotaPeriod: QuotaWindow]

    public init(id: String, name: String, windows: [QuotaPeriod: QuotaWindow]) {
        self.id = id
        self.name = name
        self.windows = windows
    }
}

public enum CodexCreditBalance: Codable, Equatable, Sendable {
    case amount(Double)
    case unlimited
}

public struct QuotaReading: Codable, Sendable {
    public let agent: Agent
    public let account: String
    public let source: QuotaSource
    public let capturedAt: Date
    public let groups: [QuotaGroup]
    public let codexCreditBalance: CodexCreditBalance?
    public internal(set) var claudeDetails: ClaudeDetails?
    public internal(set) var codexDetails: CodexDetails?
    public internal(set) var grokDetails: GrokDetails?
    /// Last cadence identified by both endpoints of this subscription.
    var confirmedSubscriptionPeriod: QuotaPeriod?

    public init(agent: Agent, account: String, source: QuotaSource, capturedAt: Date, groups: [QuotaGroup],
                codexCreditBalance: CodexCreditBalance? = nil) {
        self.agent = agent
        self.account = account
        self.source = source
        self.capturedAt = capturedAt
        self.groups = groups
        self.codexCreditBalance = codexCreditBalance
    }

    public func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(capturedAt) > (source == .claudeStatusLine ? 1_800 : 900)
    }
}

public enum ProbeIssue: String, Error, Codable, Sendable {
    case missingClient, unsupportedClient, signInRequired, credentialsUnavailable, noWindows
    case unavailable, throttled, timedOut, invalidResponse, noLocalSnapshot

    public var label: String {
        switch self {
        case .missingClient: "未找到本机 CLI"
        case .unsupportedClient: "CLI 版本不支持只读额度查询"
        case .signInRequired: "需要在本机客户端登录"
        case .credentialsUnavailable: "本机登录凭据暂不可读"
        case .noWindows: "账户未返回可识别的额度周期"
        case .noLocalSnapshot: "等待本地额度快照"
        case .unavailable: "暂时读不到额度"
        case .throttled: "额度接口暂时限流"
        case .timedOut: "额度查询超时"
        case .invalidResponse: "额度接口返回了未知格式"
        }
    }
}

public enum LoginEvidence: Equatable, Sendable {
    case authenticated, localConfiguration
}

public struct ProbeReport: Sendable {
    public var reading: QuotaReading?
    public var issue: ProbeIssue?
    public var historicalReadings: [QuotaReading]
    public var credits: CreditReading?
    public var googleBalances: [GoogleUnit: GoogleBalance] = [:]
    public var login: LoginEvidence?

    public init(
        reading: QuotaReading? = nil, issue: ProbeIssue? = nil,
        historicalReadings: [QuotaReading] = [], credits: CreditReading? = nil,
        login: LoginEvidence? = nil
    ) {
        self.reading = reading
        self.issue = issue
        self.historicalReadings = historicalReadings
        self.credits = credits
        self.login = login
    }
}

func opaqueID(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

let earliestUsageTimestamp = 946_684_800.0
let latestUsageTimestamp = 4_102_444_800.0

func epoch(_ seconds: Double?) -> Date? {
    guard let seconds, seconds.isFinite, seconds > earliestUsageTimestamp, seconds < latestUsageTimestamp else { return nil }
    return Date(timeIntervalSince1970: seconds)
}

/// Numeric log clocks use Unix seconds, milliseconds, or microseconds. The accepted
/// date interval is the same as for provider timestamps and is disjoint in these units.
func unixSeconds(_ value: Double) -> Double? {
    for divisor in [1.0, 1_000, 1_000_000] {
        let seconds = value / divisor
        if epoch(seconds) != nil { return seconds }
    }
    return nil
}

func isoDate(_ text: String?) -> Date? {
    guard let text else { return nil }
    let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
        ?? (try? Date.ISO8601FormatStyle().parse(text))
    return epoch(date?.timeIntervalSince1970)
}
