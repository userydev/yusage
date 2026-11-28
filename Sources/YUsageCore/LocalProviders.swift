import Foundation
import LocalAuthentication
import Security

public actor LocalProviders {
    private let files: UsageFiles
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private let http = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    private var supportedAGY: URL?
    private var claudeBackoff: Date?
    private var claudeIdentity: (credential: String, account: String)?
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
        }
    }

    public func readAntigravityCredits() async -> CreditReading? {
        guard let output = try? await agy("/credits") else { return nil }
        return try? ProviderDecoders.antigravityCredits(output, at: .now)
    }

    public nonisolated static func captureClaudeStatusLine(_ data: Data, into files: UsageFiles) throws {
        guard let reading = try ProviderDecoders.claudeStatusLine(data, at: .now) else { return }
        try files.write(reading, to: "claude-statusline.json")
    }

    private func codex() async -> ProbeReport {
        let bundlePaths = [
            "/Applications/Codex.app/Contents/Resources/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        ].map { URL(fileURLWithPath: $0) }
        guard let url = LocalCommand.locate("codex", extra: bundlePaths) else { return ProbeReport(issue: .missingClient) }
        do {
            let data = try await LocalCommand.run(url, ["app-server", "--listen", "stdio://"], mode: .codexRateLimits)
            return try ProviderDecoders.codex(data, at: .now)
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse)
        }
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
        guard let url = LocalCommand.locate("agy") else { throw ProbeIssue.missingClient }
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
        var issue: ProbeIssue = .signInRequired
        if let backoff = claudeBackoff, backoff > .now {
            issue = .throttled
        } else {
            do {
                let oauth = try claudeCredentials()
                var (data, response) = try await http.data(for: oauthRequest(token: oauth.accessToken, path: "/api/oauth/usage?cedar_ember=1"))
                if let reply = response as? HTTPURLResponse, [400, 403].contains(reply.statusCode) {
                    (data, response) = try await http.data(for: oauthRequest(token: oauth.accessToken, path: "/api/oauth/usage"))
                }
                guard let response = response as? HTTPURLResponse else { throw ProbeIssue.invalidResponse }
                switch response.statusCode {
                case 200:
                    let identity = await claudeAccount(oauth.accessToken)
                    return try ProviderDecoders.claudeOAuth(data, account: identity, at: .now)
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
                issue = (error as? ProbeIssue) ?? .unavailable
            }
        }

        let bridge = files.read(QuotaReading.self, from: "claude-statusline.json")
        if let bridge, bridge.agent == .claude, bridge.source == .claudeStatusLine, !bridge.isStale(at: .now) {
            return ProbeReport(reading: bridge)
        }
        let location = home.appending(path: "Library/Application Support/Claude/plan-usage-history.json")
        let history = boundedData(location).flatMap { try? ProviderDecoders.claudeDesktop($0, at: .now) } ?? []
        return ProbeReport(reading: [bridge, history.last].compactMap { $0 }.max { $0.capturedAt < $1.capturedAt },
                           issue: issue, historicalReadings: history)
    }

    private func oauthRequest(token: String, path: String, timeout: Double = 12) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com" + path)!)
        request.timeoutInterval = timeout
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func claudeAccount(_ token: String) async -> String {
        let credential = opaqueID(token)
        if let claudeIdentity, claudeIdentity.credential == credential { return claudeIdentity.account }
        guard let (data, response) = try? await http.data(for: oauthRequest(token: token, path: "/api/oauth/profile", timeout: 3)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let profile = try? JSONDecoder().decode(ClaudeProfile.self, from: data) else {
            return credential
        }
        guard let account = profile.account?.uuid else { return credential }
        let key = opaqueID(account + ":" + (profile.organization?.uuid ?? ""))
        claudeIdentity = (credential, key)
        return key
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
        // Classic login Keychains also have an ACL outside the LocalAuthentication context.
        SecKeychainSetUserInteractionAllowed(false)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { throw ProbeIssue.signInRequired }
        guard status == errSecSuccess, let data = value as? Data else { throw ProbeIssue.credentialsUnavailable }
        guard let oauth = try JSONDecoder().decode(ClaudeCredential.self, from: data).claudeAiOauth,
              oauth.isCurrent else { throw ProbeIssue.signInRequired }
        return oauth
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

private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
