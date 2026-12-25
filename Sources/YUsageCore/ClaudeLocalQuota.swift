import Foundation

public enum ClaudeQuotaMode: String, Codable, CaseIterable, Sendable {
    case automatic, desktop, statusLine
}

// All Claude quota entry points, including manual checks, stop at local files.
// Keep this reader synchronous and independent of HTTP, subprocesses and Keychain.
enum ClaudeLocalQuota {
    static func read(files: UsageFiles, home: URL, at date: Date,
                     environment: [String: String] = ProcessInfo.processInfo.environment,
                     mode: ClaudeQuotaMode = .automatic) -> ProbeReport {
        let paths = ClaudeQuotaPaths(files: files, home: home)
        let cli = mode == .desktop ? nil : ClaudeCacheIdentity.current(home: home, environment: environment)
        let hasDesktopProfile = mode != .statusLine && FileManager.default.fileExists(atPath: paths.desktopProfile.path)
        let desktop = hasDesktopProfile ? ClaudeCacheIdentity.desktop(at: paths.desktopProfile) : nil
        // A scoped CLI login must never silently fall back to another account.
        if mode == .automatic, cli == nil, ClaudeCacheIdentity.hasSessionOverride(environment) {
            return ProbeReport(issue: .noLocalSnapshot)
        }
        let identity = cli ?? desktop
        guard let account = identity?.accountKey ?? identity?.organizationKey else {
            return ProbeReport(issue: .noLocalSnapshot)
        }
        let saved = cli == nil ? nil : files.read(QuotaReading.self, from: ClaudeQuotaPaths.snapshotName)
        let snapshot = saved.flatMap { reading -> QuotaReading? in
            guard reading.agent == .claude, reading.source == .claudeStatusLine,
                  reading.capturedAt <= date, reading.account == account, reading.claudeDetails == nil,
                  reading.groups.contains(where: { !$0.windows.isEmpty }) else { return nil }
            return reading
        }
        var cache = ProbeReport()
        var history: [QuotaReading] = []
        // Older installations may only have a CLI profile. If Desktop supplies a
        // profile, require an exact match before reading any history or cards.
        if mode != .statusLine, !hasDesktopProfile || desktop?.accountKey == account,
           let organization = identity?.organizationUuid, !organization.isEmpty {
            cache = ClaudeDesktopCache.read(directory: paths.cache,
                                            organization: organization, account: account, now: date)
            if let data = boundedData(paths.history) {
                history = (try? ProviderDecoders.claudeDesktop(data, organization: organization, at: date)) ?? []
            }
        }
        // Prefer a fresh Desktop response. Do not let an older cache mask a newer
        // status line once stale, and keep the inventory's own observation time.
        let candidates = [cache.reading, snapshot, history.last].compactMap { $0 }
        var latest = candidates.first { !$0.isStale(at: date) } ?? candidates.max { $0.capturedAt < $1.capturedAt }
        if let selected = latest, let desktop = cache.reading, desktop.account == account,
           selected.source != .claudeDesktopCache {
            // Both inputs are filtered by active organization. Preserve history's
            // organization key so seeding and recording use the same series.
            latest = enriched(selected, with: desktop, now: date)
            if selected.source == .claudeDesktop, !history.isEmpty, let latest {
                history[history.count - 1] = latest
            }
        }
        return ProbeReport(reading: latest, issue: latest == nil ? .noLocalSnapshot : nil,
                           historicalReadings: history, credits: cache.credits)
    }

    private static func enriched(_ selected: QuotaReading, with desktop: QuotaReading, now: Date) -> QuotaReading {
        guard selected.capturedAt >= desktop.capturedAt,
              let group = selected.groups.first, let old = desktop.groups.first else { return selected }
        var windows = group.windows
        var reuseWeek = false
        for period in [QuotaPeriod.fiveHours, .week] {
            guard let current = windows[period], let prior = old.windows[period],
                  let reset = prior.resetAt, reset > now, reset > selected.capturedAt,
                  reset.timeIntervalSince(desktop.capturedAt) <= Double(period.windowMinutes * 60) + 300,
                  current.resetAt.map({ abs($0.timeIntervalSince(reset)) < 2 }) ?? true else { continue }
            let rounded = selected.source == .claudeDesktop && current.used == prior.used.rounded()
            guard current.used >= prior.used || rounded else { continue }
            if period == .week { reuseWeek = true }
            windows[period] = QuotaWindow(used: rounded ? prior.used : current.used,
                resetAt: current.resetAt ?? reset, startAt: current.startAt ?? prior.startAt)
        }
        var result = QuotaReading(agent: .claude, account: selected.account, source: selected.source,
                                  capturedAt: selected.capturedAt,
                                  groups: [QuotaGroup(id: group.id, name: group.name, windows: windows)])
        if reuseWeek { result.claudeDetails = desktop.claudeDetails }
        return result
    }
}

extension LocalProviders {
    public nonisolated static func captureClaudeStatusLine(_ data: Data, into files: UsageFiles) throws {
        try captureClaudeStatusLine(data, into: files, identity: ClaudeCacheIdentity.current(), at: .now)
    }

    static func captureClaudeStatusLine(_ data: Data, into files: UsageFiles, identity: ClaudeCacheIdentity?, at date: Date) throws {
        guard let identity,
              let reading = try ProviderDecoders.claudeStatusLine(data, identity: identity, at: date),
              reading.account == (identity.accountKey ?? identity.organizationKey) else { return }
        try files.write(reading, to: ClaudeQuotaPaths.snapshotName)
    }
}

struct ClaudeCacheIdentity: Decodable, Sendable {
    let accountUuid: String?
    let organizationUuid: String?
    let emailAddress: String?
    var profileFetchedAt: Double?

    static func desktop(at url: URL) -> Self? {
        struct DesktopProfile: Decodable {
            let lastKnownAccountUuid: String
            let lastActiveOrgUuid: String
        }
        guard let data = boundedData(url),
              let profile = try? JSONDecoder().decode(DesktopProfile.self, from: data),
              UUID(uuidString: profile.lastKnownAccountUuid) != nil,
              UUID(uuidString: profile.lastActiveOrgUuid) != nil else { return nil }
        return Self(accountUuid: profile.lastKnownAccountUuid, organizationUuid: profile.lastActiveOrgUuid,
                    emailAddress: nil)
    }

    static func hasSessionOverride(_ environment: [String: String]) -> Bool {
        ["CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR",
         "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_API_KEY"].contains { environment[$0] != nil }
    }

    func statusLineKey(durationMS: Double?, at date: Date) -> String? {
        // A running session can keep rendering old limits after another session switches accounts.
        // Only use a disk profile that was already current when this session began.
        if let profileFetchedAt {
            guard let durationMS, durationMS.isFinite, durationMS >= 0,
                  date.timeIntervalSince1970 * 1_000 - durationMS >= profileFetchedAt else { return nil }
        }
        return accountKey ?? organizationKey
    }

    var accountKey: String? { Self.accountKey(accountUuid, organization: organizationUuid) }
    var organizationKey: String? { organizationUuid.flatMap(Self.organizationKey) }

    static func accountKey(_ uuid: String?, organization: String?) -> String? {
        guard let uuid, !uuid.isEmpty else { return nil }
        return opaqueID(uuid + ":" + (organization ?? ""))
    }

    static func organizationKey(_ uuid: String) -> String? {
        uuid.isEmpty ? nil : "org-" + opaqueID(uuid)
    }

    static func current(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                        environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        let account = environment["CLAUDE_CODE_ACCOUNT_UUID"]
        let org = environment["CLAUDE_CODE_ORGANIZATION_UUID"]
        if account != nil || org != nil {
            return Self(accountUuid: account, organizationUuid: org, emailAddress: environment["CLAUDE_CODE_USER_EMAIL"])
        }
        // A session-specific credential can belong to someone other than the saved login.
        guard !hasSessionOverride(environment) else { return nil }
        let directory: URL
        if let custom = environment["CLAUDE_CONFIG_DIR"], !custom.isEmpty {
            guard custom.hasPrefix("/") else { return nil }
            directory = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            directory = home
        }
        struct Config: Decodable { let oauthAccount: ClaudeCacheIdentity? }
        let url = directory.appending(path: ".claude.json")
        guard let data = boundedData(url),
              var profile = (try? JSONDecoder().decode(Config.self, from: data))?.oauthAccount else { return nil }
        if profile.profileFetchedAt == nil {
            guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            profile.profileFetchedAt = modified.timeIntervalSince1970 * 1_000
        }
        if let email = environment["CLAUDE_CODE_USER_EMAIL"], profile.emailAddress?.lowercased() != email.lowercased() {
            return nil
        }
        return profile
    }
}
