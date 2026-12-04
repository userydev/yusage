import Foundation
import LocalAuthentication
import Security

public actor LocalProviders {
    private let files: UsageFiles
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private let http = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    private var supportedAGY: URL?
    private var claudeBackoff: Date?
    private var claudeIdentity: (credential: String, account: String, organization: String?)?
    private static let classicKeychainLock = NSLock()
    private var agyBusy = false
    private var agyWaiters: [CheckedContinuation<Void, Never>] = []

    public init(files: UsageFiles = UsageFiles()) {
        self.files = files
    }

    public func read(_ agent: Agent) async -> ProbeReport {
        switch agent {
        case .codex: await codex()
        case .claude: await claude()
        case .antigravity: await antigravity()
        case .cursor: await cursor()
        case .grok: await grok()
        case .opencode: openCode()
        case .kimi: kimi()
        case .copilot: ProbeReport()
        case .deepseek: await deepSeek()
        }
    }

    public nonisolated static func executable(for agent: Agent) -> URL? {
        switch agent {
        case .codex:
            let bundlePaths = [
                "/Applications/Codex.app/Contents/Resources/codex",
                "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
            ].map { URL(fileURLWithPath: $0) }
            return LocalCommand.locate("codex", extra: bundlePaths)
        case .claude: return LocalCommand.locate("claude")
        case .antigravity: return LocalCommand.locate("agy")
        case .cursor: return LocalCommand.locate("cursor-agent")
        case .grok:
            let bundled = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".grok/bin/grok")
            return LocalCommand.locate("grok", extra: [bundled])
        case .opencode: return LocalCommand.locate("opencode")
        case .kimi: return LocalCommand.locate("kimi")
        case .copilot: return LocalCommand.locate("copilot")
        case .deepseek: return LocalCommand.locate("deepseek")
        }
    }

    public func readAntigravityCredits() async -> CreditReading? {
        guard let output = try? await agy("/credits") else { return nil }
        return try? ProviderDecoders.antigravityCredits(output, at: .now)
    }

    public nonisolated static func captureClaudeStatusLine(_ data: Data, into files: UsageFiles) throws {
        try captureClaudeStatusLine(data, into: files, identity: ClaudeCacheIdentity.current(), at: .now)
    }

    static func captureClaudeStatusLine(_ data: Data, into files: UsageFiles, identity: ClaudeCacheIdentity?, at date: Date) throws {
        guard let reading = try ProviderDecoders.claudeStatusLine(data, identity: identity, at: date) else { return }
        try files.write(reading, to: "claude-statusline.json")
    }

    private func codex() async -> ProbeReport {
        guard let url = Self.executable(for: .codex) else { return ProbeReport(issue: .missingClient) }
        do {
            let data = try await LocalCommand.run(url, ["app-server", "--listen", "stdio://"], mode: .codexRateLimits)
            return try ProviderDecoders.codex(data, at: .now)
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse)
        }
    }

    private func cursor() async -> ProbeReport {
        let database = home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        do {
            guard let credential = try CursorCredential.read(from: database) else {
                guard let cli = Self.executable(for: .cursor) else {
                    return ProbeReport(issue: FileManager.default.fileExists(atPath: database.path) ? .signInRequired : .missingClient)
                }
                if cli.resolvingSymlinksInPath() == Self.executable(for: .grok)?.resolvingSymlinksInPath() {
                    return ProbeReport(issue: .signInRequired)
                }
                let output = try? await LocalCommand.run(cli, ["status"], timeout: 8)
                let status = output.map { String(decoding: $0, as: UTF8.self).lowercased() } ?? ""
                if status.contains("logged in as") {
                    return ProbeReport(issue: .credentialsUnavailable, login: .authenticated)
                }
                return ProbeReport(issue: .signInRequired)
            }

            // Reuse the IDE's active login for Cursor's own read-only period-usage RPC.
            var request = URLRequest(url: URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 10
            request.httpBody = Data("{}".utf8)
            request.setValue("Bearer " + credential.token, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
            let (data, response) = try await http.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            switch statusCode {
            case 200:
                return try SubscriptionProvider.cursor(data, account: credential.account, at: .now,
                                                       previous: files.read(QuotaLedger.self, from: "quota.json")?.readings[.cursor])
            case 401, 403:
                if credential.unifiedEmailID != nil, let cli = Self.executable(for: .grok),
                   let account = try? await unifiedGrokAccount(cli), account.matchesCursor(credential) {
                    return ProbeReport(issue: .sharedGrokAccount, login: .authenticated)
                }
                return ProbeReport(issue: statusCode == 401 ? .signInRequired : .credentialsUnavailable)
            case 429: return ProbeReport(issue: .throttled)
            default: return ProbeReport(issue: .unavailable)
            }
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .unavailable)
        }
    }

    private func grok() async -> ProbeReport {
        guard let executable = Self.executable(for: .grok) else { return ProbeReport(issue: .missingClient) }
        do {
            if let account = try await unifiedGrokAccount(executable) {
                guard account.isAuthenticated else { return ProbeReport(issue: .signInRequired) }
                do {
                    let usage = try await LocalCommand.run(executable, ["usage", "--json"])
                    return try SubscriptionProvider.unifiedGrok(usage, account: account.account, at: .now)
                } catch {
                    return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse, login: .authenticated)
                }
            }
            let response = try await LocalCommand.run(executable, ["agent", "stdio"], mode: .grokBilling)
            return try SubscriptionProvider.grok(response, at: .now, previous: files.read(QuotaLedger.self, from: "quota.json")?.readings[.grok])
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse)
        }
    }

    private func unifiedGrokAccount(_ executable: URL) async throws -> GrokCLIAccount? {
        let help = try? await LocalCommand.run(executable, ["--help"], timeout: 5)
        guard let help, let commands = String(decoding: help, as: UTF8.self)
            .components(separatedBy: "\nCommands:\n").dropFirst().first else { return nil }
        let names = Set(commands.split(whereSeparator: \.isNewline).compactMap { $0.split(whereSeparator: \.isWhitespace).first })
        guard names.contains("whoami"), names.contains("usage") else { return nil }
        let data = try await LocalCommand.run(executable, ["whoami", "--format", "json"], timeout: 10, allowedExitCodes: [0, 1])
        return try JSONDecoder().decode(GrokCLIAccount.self, from: data)
    }

    private func openCode() -> ProbeReport {
        guard Self.executable(for: .opencode) != nil else { return ProbeReport(issue: .missingClient) }
        let base = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appending(path: ".local/share", directoryHint: .isDirectory)
        let file = base.appending(path: "opencode/auth.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return ProbeReport(issue: .signInRequired) }
        guard let data = boundedData(file),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ProbeReport(issue: .credentialsUnavailable)
        }
        return entries.isEmpty ? ProbeReport(issue: .signInRequired) : ProbeReport(login: .localConfiguration)
    }

    private func kimi() -> ProbeReport {
        guard Self.executable(for: .kimi) != nil else { return ProbeReport(issue: .missingClient) }
        let base = ProcessInfo.processInfo.environment["KIMI_SHARE_DIR"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appending(path: ".kimi", directoryHint: .isDirectory)
        let file = base.appending(path: "credentials/kimi-code.json")
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return ProbeReport(login: size > 0 ? .localConfiguration : nil)
    }

    private func deepSeek() async -> ProbeReport {
        guard let executable = Self.executable(for: .deepseek) else { return ProbeReport(issue: .missingClient) }
        guard let data = try? await LocalCommand.run(executable, ["auth", "get", "--provider", "deepseek"], timeout: 5)
        else { return ProbeReport() }
        let status = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let configured = status.range(of: #"(?i)\bset\s+\("#, options: .regularExpression) != nil &&
            !status.localizedCaseInsensitiveContains("not set")
        return ProbeReport(login: configured ? .localConfiguration : nil)
    }

    private func antigravity() async -> ProbeReport {
        do {
            let data = try await agy("/quota")
            return try ProviderDecoders.antigravity(data, at: .now)
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse)
        }
    }

    private func agy(_ command: String) async throws -> Data {
        if agyBusy {
            await withCheckedContinuation { agyWaiters.append($0) }
        } else {
            agyBusy = true
        }
        defer {
            if agyWaiters.isEmpty { agyBusy = false }
            else { agyWaiters.removeFirst().resume() }
        }
        guard let url = Self.executable(for: .antigravity) else { throw ProbeIssue.missingClient }
        if supportedAGY != url {
            let output = try await LocalCommand.run(url, ["--version"], timeout: 4)
            let version = String(decoding: output, as: UTF8.self)
                .split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { part -> [Int]? in
                    let numbers = part.split(separator: ".").compactMap { Int($0) }
                    return numbers.count >= 3 ? Array(numbers.prefix(3)) : nil
                }.first
            // Earlier releases may send a print-mode slash command as a model prompt.
            guard let version, !version.lexicographicallyPrecedes([1, 1, 11]) else { throw ProbeIssue.unsupportedClient }
            supportedAGY = url
        }
        return try await LocalCommand.run(url, ["-p", command, "--output-format", "json", "--print-timeout", "12s"])
    }

    private func claude() async -> ProbeReport {
        let executable = Self.executable(for: .claude)
        var login: ClaudeCodeUsage.Login?
        if let executable { login = try? await ClaudeCodeUsage.loginStatus(executable) }
        if let login, !login.loggedIn {
            return ProbeReport(issue: .signInRequired)
        }
        let cliAccount = login.flatMap { ClaudeCacheIdentity.account(for: $0, profile: ClaudeCacheIdentity.current()) }
        if let login, !login.hasSubscriptionLogin {
            return claudeFallback(ProbeReport(issue: .noWindows, login: .authenticated), account: cliAccount, organization: login.orgId)
        }

        let oauth = await claudeOAuth()
        var report = oauth.report
        if report.reading != nil { return report }
        if let executable, let login {
            do {
                let directory = files.directory.appending(path: "ClaudeQuotaProbe", directoryHint: .isDirectory)
                let reading = try await ClaudeCodeUsage.read(executable, login: login, in: directory)
                return ProbeReport(reading: reading, credits: report.credits, login: .authenticated)
            } catch {
                report.issue = (error as? ProbeIssue) ?? .unavailable
                report.login = report.issue == .signInRequired ? nil : .authenticated
            }
        }
        // The CLI identity takes precedence when both clients report a login.
        let organization = login?.orgId ?? oauth.organization
        let oauthMatchesOrganization = login?.orgId == nil || login?.orgId == oauth.organization
        return claudeFallback(report, account: cliAccount ?? (oauthMatchesOrganization ? oauth.account : nil),
                              organization: organization)
    }

    private func claudeOAuth() async -> (report: ProbeReport, account: String?, organization: String?) {
        var account: String?
        var organization: String?
        do {
            let oauth = try claudeCredentials()
            let credential = opaqueID(oauth.accessToken)
            account = credential
            if let cached = claudeIdentity, cached.credential == credential {
                account = cached.account
                organization = cached.organization
            }
            if let backoff = claudeBackoff, backoff > .now { throw ProbeIssue.throttled }
            var (data, response) = try await http.data(for: oauthRequest(token: oauth.accessToken, path: "/api/oauth/usage?cedar_ember=1"))
            if let reply = response as? HTTPURLResponse, [400, 403].contains(reply.statusCode) {
                (data, response) = try await http.data(for: oauthRequest(token: oauth.accessToken, path: "/api/oauth/usage"))
            }
            guard let response = response as? HTTPURLResponse else { throw ProbeIssue.invalidResponse }
            switch response.statusCode {
            case 200:
                let identity = await claudeAccount(oauth.accessToken)
                account = identity.account
                organization = identity.organization
                var report = try ProviderDecoders.claudeOAuth(data, account: identity.account, at: .now)
                report.login = .authenticated
                return (report, account, organization)
            case 401:
                throw ProbeIssue.signInRequired
            case 403:
                throw ProbeIssue.credentialsUnavailable
            case 429:
                let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 900
                claudeBackoff = .now.addingTimeInterval(min(7_200, max(300, seconds)))
                throw ProbeIssue.throttled
            default:
                throw ProbeIssue.unavailable
            }
        } catch {
            return (ProbeReport(issue: (error as? ProbeIssue) ?? .unavailable), account, organization)
        }
    }

    private func claudeFallback(_ report: ProbeReport, account: String?, organization: String?) -> ProbeReport {
        Self.claudeFallback(report, account: account, organization: organization, files: files,
                            desktop: home.appending(path: "Library/Application Support/Claude/plan-usage-history.json"), at: .now)
    }

    static func claudeFallback(_ report: ProbeReport, account: String?, organization: String?,
                               files: UsageFiles, desktop: URL, at date: Date) -> ProbeReport {
        guard report.issue != .signInRequired else { return ProbeReport(issue: .signInRequired) }
        var report = report
        let bridge = files.read(QuotaReading.self, from: "claude-statusline.json").flatMap { reading -> QuotaReading? in
            guard reading.agent == .claude, reading.source == .claudeStatusLine else { return nil }
            if let account {
                guard reading.account == account else { return nil }
            } else if let organization {
                guard reading.account == ClaudeCacheIdentity.organizationKey(organization) else { return nil }
            } else if reading.account != "local-claude-statusline" {
                return nil
            }
            return reading
        }
        if let bridge, !bridge.isStale(at: date) {
            report.reading = bridge
            report.issue = nil
            return report
        }
        let history: [QuotaReading]
        if account == nil || organization?.isEmpty == false {
            history = boundedData(desktop).flatMap { try? ProviderDecoders.claudeDesktop($0, organization: organization, at: date) } ?? []
        } else {
            history = []
        }
        report.reading = [bridge, history.last].compactMap { $0 }.max { $0.capturedAt < $1.capturedAt }
        report.historicalReadings = history
        return report
    }

    private func oauthRequest(token: String, path: String, timeout: Double = 12) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com" + path)!)
        request.timeoutInterval = timeout
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func claudeAccount(_ token: String) async -> (account: String, organization: String?) {
        let credential = opaqueID(token)
        if let claudeIdentity, claudeIdentity.credential == credential { return (claudeIdentity.account, claudeIdentity.organization) }
        guard let (data, response) = try? await http.data(for: oauthRequest(token: token, path: "/api/oauth/profile", timeout: 3)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let profile = try? JSONDecoder().decode(ClaudeProfile.self, from: data) else {
            return (credential, nil)
        }
        guard let key = ClaudeCacheIdentity.accountKey(profile.account?.uuid, organization: profile.organization?.uuid) else {
            return (credential, nil)
        }
        claudeIdentity = (credential, key, profile.organization?.uuid)
        return (key, profile.organization?.uuid)
    }

    private func claudeCredentials() throws -> ClaudeCredential.OAuth {
        let config = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appending(path: ".claude", directoryHint: .isDirectory)
        if let data = boundedData(config.appending(path: ".credentials.json")),
           let token = try? JSONDecoder().decode(ClaudeCredential.self, from: data).claudeAiOauth,
           token.isCurrent { return token }

        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        var value: CFTypeRef?
        let status = try Self.withNoninteractiveKeychain {
            SecItemCopyMatching(query as CFDictionary, &value)
        }
        if status == errSecItemNotFound { throw ProbeIssue.signInRequired }
        guard status == errSecSuccess, let data = value as? Data else { throw ProbeIssue.credentialsUnavailable }
        guard let oauth = try JSONDecoder().decode(ClaudeCredential.self, from: data).claudeAiOauth,
              oauth.isCurrent else { throw ProbeIssue.signInRequired }
        return oauth
    }

    // Classic login Keychain ACLs also consult the process-wide interaction setting.
    static func withNoninteractiveKeychain<T>(_ query: () throws -> T) throws -> T {
        try classicKeychainLock.withLock {
            var allowed = DarwinBoolean(false)
            guard SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess,
                  SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
                throw ProbeIssue.credentialsUnavailable
            }
            defer { SecKeychainSetUserInteractionAllowed(allowed.boolValue) }
            return try query()
        }
    }
}

struct ClaudeCacheIdentity: Decodable, Sendable {
    let accountUuid: String?
    let organizationUuid: String?
    let emailAddress: String?
    var profileFetchedAt: Double?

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
        guard environment["CLAUDE_CODE_OAUTH_TOKEN"] == nil, environment["CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR"] == nil,
              environment["ANTHROPIC_AUTH_TOKEN"] == nil, environment["ANTHROPIC_API_KEY"] == nil else { return nil }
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

    static func account(for login: ClaudeCodeUsage.Login, profile: Self?) -> String? {
        guard let email = login.email, !email.isEmpty else { return nil }
        if let profile, profile.emailAddress?.lowercased() == email.lowercased(),
           profile.organizationUuid == login.orgId, let key = profile.accountKey {
            return key
        }
        return login.account
    }
}

private struct ClaudeCredential: Decodable {
    let claudeAiOauth: OAuth?

    struct OAuth: Decodable {
        let accessToken: String
        let expiresAt: Double?
        var isCurrent: Bool {
            !accessToken.isEmpty && (expiresAt.map { $0 / 1_000 > Date.now.timeIntervalSince1970 } ?? true)
        }
    }
}

private struct ClaudeProfile: Decodable {
    let account: Identity?
    let organization: Identity?
    struct Identity: Decodable { let uuid: String? }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
