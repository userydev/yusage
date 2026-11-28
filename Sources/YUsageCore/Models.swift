import CryptoKit
import Foundation

public enum Agent: String, CaseIterable, Codable, Identifiable, Sendable {
    case codex, claude, antigravity

    public var id: Self { self }

    public var name: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .antigravity: "Antigravity"
        }
    }
}

public enum QuotaPeriod: String, CaseIterable, Codable, Identifiable, Sendable {
    case fiveHours, week

    public var id: Self { self }
    public var name: String { self == .fiveHours ? "5 小时额度" : "周额度" }
    public var windowMinutes: Int { self == .fiveHours ? 300 : 10_080 }
    public var bucketMinutes: Int { self == .fiveHours ? 5 : 180 }
    public var columns: Int { windowMinutes / bucketMinutes / Self.rows }
    public var bucketCaption: String { self == .fiveHours ? "5 分/格" : "3 时/格" }
    public static let rows = 4
}

public struct QuotaWindow: Codable, Hashable, Sendable {
    public let used: Double
    public let resetAt: Date?
    public var remaining: Double { 100 - used }

    public init?(used: Double, resetAt: Date?) {
        guard used.isFinite, used >= 0 else { return nil }
        self.used = min(100, used)
        self.resetAt = resetAt
    }
}

public enum QuotaSource: String, Codable, Sendable {
    case codexAppServer, claudeOAuth, claudeStatusLine, claudeDesktop, antigravityCLI

    public var label: String {
        switch self {
        case .codexAppServer: "Codex CLI"
        case .claudeOAuth: "Claude Code 登录"
        case .claudeStatusLine: "Claude Code 状态栏"
        case .claudeDesktop: "Claude Desktop 快照"
        case .antigravityCLI: "Antigravity CLI"
        }
    }

    public var canConfirmReset: Bool { self != .claudeDesktop }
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

public struct QuotaReading: Codable, Sendable {
    public let agent: Agent
    public let account: String
    public let source: QuotaSource
    public let capturedAt: Date
    public let groups: [QuotaGroup]

    public init(agent: Agent, account: String, source: QuotaSource, capturedAt: Date, groups: [QuotaGroup]) {
        self.agent = agent
        self.account = account
        self.source = source
        self.capturedAt = capturedAt
        self.groups = groups
    }

    public func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(capturedAt) > (source == .claudeStatusLine ? 1_800 : 900)
    }
}

public enum ProbeIssue: String, Error, Codable, Sendable {
    case missingClient, unsupportedClient, signInRequired, credentialsUnavailable, noWindows
    case unavailable, throttled, timedOut, invalidResponse

    public var label: String {
        switch self {
        case .missingClient: "未找到本机 CLI"
        case .unsupportedClient: "CLI 版本不支持只读额度查询"
        case .signInRequired: "需要在本机客户端登录"
        case .credentialsUnavailable: "本机登录凭据暂不可读"
        case .noWindows: "账户未返回 5 小时或周额度"
        case .unavailable: "暂时读不到额度"
        case .throttled: "额度接口暂时限流"
        case .timedOut: "额度查询超时"
        case .invalidResponse: "额度接口返回了未知格式"
        }
    }
}

public struct ProbeReport: Sendable {
    public var reading: QuotaReading?
    public var issue: ProbeIssue?
    public var historicalReadings: [QuotaReading]
    public var credits: CreditReading?

    public init(
        reading: QuotaReading? = nil, issue: ProbeIssue? = nil,
        historicalReadings: [QuotaReading] = [], credits: CreditReading? = nil
    ) {
        self.reading = reading
        self.issue = issue
        self.historicalReadings = historicalReadings
        self.credits = credits
    }
}

func opaqueID(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

func epoch(_ seconds: Double?) -> Date? {
    guard let seconds, seconds.isFinite, seconds > 946_684_800, seconds < 4_102_444_800 else { return nil }
    return Date(timeIntervalSince1970: seconds)
}

func isoDate(_ text: String?) -> Date? {
    guard let text else { return nil }
    let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
        ?? (try? Date.ISO8601FormatStyle().parse(text))
    return epoch(date?.timeIntervalSince1970)
}
