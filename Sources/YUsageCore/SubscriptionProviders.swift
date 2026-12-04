import Foundation
import SQLite3

enum SubscriptionProvider {
    static func cursor(_ data: Data, account: String, at date: Date, previous: @autoclosure () -> QuotaReading? = nil) throws -> ProbeReport {
        let usage = try JSONDecoder().decode(CursorUsage.self, from: data)
        let percent = usage.planUsage?.totalPercentUsed ?? usage.planUsage?.percentUsed
        let start = usage.billingCycleStart?.date ?? usage.planUsage?.billingCycleStart?.date
        let end = usage.billingCycleEnd?.date ?? usage.planUsage?.billingCycleEnd?.date
        return report(.cursor, source: .cursorDesktop, account: account, start: start, end: end, used: percent, at: date, previous: previous)
    }

    static func grok(_ data: Data, at date: Date, previous: @autoclosure () -> QuotaReading? = nil) throws -> ProbeReport {
        let reply = try JSONDecoder().decode(GrokReply.self, from: data)
        if let error = reply.error {
            if error.code == -32601 { throw ProbeIssue.unsupportedClient }
            let message = error.message.lowercased()
            if message.contains("unauthenticated") || message.contains("not logged in") || message.contains("sign in") {
                throw ProbeIssue.signInRequired
            }
            throw ProbeIssue.unavailable
        }
        guard let config = reply.result?.config else { throw ProbeIssue.invalidResponse }
        let start = config.currentPeriod?.start?.date ?? config.billingPeriodStart?.date
        let end = config.currentPeriod?.end?.date ?? config.billingPeriodEnd?.date
        let account = config.accountId?.hash ?? config.userId?.hash ?? "local-grok"
        return report(.grok, source: .grokCLI, account: account, start: start, end: end,
                      used: config.creditUsagePercent, at: date, previous: previous)
    }

    static func unifiedGrok(_ data: Data, account: String, at date: Date) throws -> ProbeReport {
        let usage = try JSONDecoder().decode(UnifiedGrokUsage.self, from: data)
        let period: QuotaPeriod?
        switch usage.period {
        case "five_hours", "5h": period = .fiveHours
        case "weekly": period = .week
        case "monthly": period = .month
        default: period = nil
        }
        guard usage.status == "ok", let period else { return ProbeReport(issue: .noWindows, login: .authenticated) }
        return report(.grok, source: .grokCLI, account: account, start: nil, end: usage.resetsAt?.date,
                      used: usage.usedPercent, at: date, previous: { nil }, reportedPeriod: period)
    }

    private static func report(
        _ agent: Agent, source: QuotaSource, account: String, start: Date?, end: Date?, used: Double?,
        at date: Date, previous: () -> QuotaReading?, reportedPeriod: QuotaPeriod? = nil
    ) -> ProbeReport {
        let windowPeriod: QuotaPeriod?
        if let reportedPeriod {
            windowPeriod = reportedPeriod
        } else if let start, let end, start <= date {
            windowPeriod = period(length: end.timeIntervalSince(start))
        } else if start == nil, !account.isEmpty, !(agent == .grok && account == "local-grok"),
                  let prior = previous(), prior.agent == agent, prior.account == account, prior.source == source,
                  let windows = prior.groups.first(where: { $0.id == "subscription" })?.windows, windows.count == 1,
                  let window = windows.values.first {
            if let start = window.startAt, let end = window.resetAt {
                windowPeriod = period(length: end.timeIntervalSince(start))
            } else {
                windowPeriod = prior.confirmedSubscriptionPeriod
            }
        } else { windowPeriod = nil }
        guard let end, date < end, let period = windowPeriod, let used,
              let window = QuotaWindow(used: used, resetAt: end, startAt: start) else {
            return ProbeReport(issue: .noWindows, login: .authenticated)
        }
        let group = QuotaGroup(id: "subscription", name: "订阅额度", windows: [period: window])
        var reading = QuotaReading(agent: agent, account: account, source: source, capturedAt: date, groups: [group])
        reading.confirmedSubscriptionPeriod = period
        return ProbeReport(reading: reading, login: .authenticated)
    }

    private static func period(length: TimeInterval) -> QuotaPeriod? {
        switch length {
        case 16_200...19_800: .fiveHours
        case (6 * 86_400)...(8 * 86_400): .week
        case (27 * 86_400)...(32 * 86_400): .month
        default: nil
        }
    }

    private struct CursorUsage: Decodable {
        let billingCycleStart: WireDate?
        let billingCycleEnd: WireDate?
        let planUsage: Plan?

        struct Plan: Decodable {
            let totalPercentUsed: Double?
            let percentUsed: Double?
            let billingCycleStart: WireDate?
            let billingCycleEnd: WireDate?
        }
    }

    private struct UnifiedGrokUsage: Decodable {
        let status: String
        let period: String?
        let usedPercent: Double?
        let resetsAt: WireDate?
    }

    private struct GrokReply: Decodable {
        let result: Result?
        let error: RPCError?

        struct RPCError: Decodable {
            let code: Int
            let message: String
        }

        struct Result: Decodable { let config: Config? }

        struct Config: Decodable {
            let accountId: QuotaAccountID?
            let userId: QuotaAccountID?
            let creditUsagePercent: Double?
            let currentPeriod: Cycle?
            let billingPeriodStart: WireDate?
            let billingPeriodEnd: WireDate?
        }

        struct Cycle: Decodable {
            let start: WireDate?
            let end: WireDate?
        }
    }

    private struct WireDate: Decodable {
        let date: Date?
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            let text = try? value.decode(String.self)
            let number = (try? value.decode(Double.self)) ?? text.flatMap(Double.init)
            if let number {
                date = unixSeconds(number).map(Date.init(timeIntervalSince1970:))
            } else {
                date = isoDate(text)
            }
        }
    }
}

struct GrokCLIAccount: Decodable, Sendable {
    let isAuthenticated: Bool
    let userInfo: UserInfo?

    struct UserInfo: Decodable, Sendable {
        let userId: QuotaAccountID?
        let email: String?
    }

    var account: String { userInfo?.userId?.hash ?? "local-grok" }

    func matchesCursor(_ credential: CursorCredential) -> Bool {
        guard isAuthenticated, let emailID = credential.unifiedEmailID else { return false }
        return Self.emailID(userInfo?.email) == emailID
    }

    static func emailID(_ email: String?) -> String? {
        guard let email = email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              email.contains("@"), !email.contains(where: \.isWhitespace) else { return nil }
        return opaqueID(email)
    }
}

struct CursorCredential: Sendable {
    let token: String
    let account: String
    let unifiedEmailID: String?

    static func read(from database: URL) throws -> CursorCredential? {
        guard FileManager.default.fileExists(atPath: database.path) else { return nil }
        var db: OpaquePointer?
        let openResult = sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { if let db { sqlite3_close(db) } }
        guard openResult == SQLITE_OK, let db else { throw ProbeIssue.credentialsUnavailable }
        sqlite3_busy_timeout(db, 700)
        var statement: OpaquePointer?
        defer { if let statement { sqlite3_finalize(statement) } }
        let sql = """
            SELECT token.value, profile.value, migration.value
            FROM ItemTable token
            LEFT JOIN ItemTable profile ON profile.key = 'cursorAuth/cachedEmail'
            LEFT JOIN ItemTable migration ON migration.key = 'cursorAuth/hasInvalidatedMembershipForUnifiedSemanticsV2'
            WHERE token.key = 'cursorAuth/accessToken' LIMIT 1
            """
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw ProbeIssue.credentialsUnavailable
        }
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW: break
        default: throw ProbeIssue.credentialsUnavailable
        }
        guard let bytes = sqlite3_column_text(statement, 0), sqlite3_column_bytes(statement, 0) <= 24_000 else { return nil }
        let token = String(cString: bytes).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains(where: \.isWhitespace) else { return nil }
        var unifiedEmailID: String?
        if let migration = sqlite3_column_text(statement, 2),
           ["1", "true"].contains(String(cString: migration).lowercased()),
           let email = sqlite3_column_text(statement, 1), sqlite3_column_bytes(statement, 1) <= 1024 {
            unifiedEmailID = GrokCLIAccount.emailID(String(cString: email))
        }
        return CursorCredential(token: token, account: opaqueID(subject(token) ?? token), unifiedEmailID: unifiedEmailID)
    }

    private static func subject(_ token: String) -> String? {
        let fields = token.split(separator: ".")
        guard fields.count == 3 else { return nil }
        var payload = fields[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONDecoder().decode(Claims.self, from: data) else { return nil }
        return claims.sub
    }

    private struct Claims: Decodable { let sub: String? }
}
