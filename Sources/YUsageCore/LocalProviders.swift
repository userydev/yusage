import Foundation

public actor LocalProviders {
    private let files: UsageFiles
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private lazy var http = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    private var supportedAGY: URL?
    private var agyBusy = false
    private var agyWaiters: [CheckedContinuation<Void, Never>] = []

    public init(files: UsageFiles = UsageFiles()) {
        self.files = files
    }

    public func read(_ agent: Agent, claudeMode: ClaudeQuotaMode = .automatic) async -> ProbeReport {
        var login: LoginEvidence?
        do {
            func executable() throws -> URL {
                guard let url = Self.executable(for: agent) else { throw ProbeIssue.missingClient }
                return url
            }
            switch agent {
            case .claude: return ClaudeLocalQuota.read(files: files, home: home, at: .now, mode: claudeMode)
            case .opencode: return openCode()
            case .kimi: return await kimi()
            case .gemini: return ProbeReport(issue: .noLocalSnapshot)
            case .deepseek: return ProbeReport(issue: .unsupportedClient)
            case .antigravity:
                let data = try await agy(QuotaQuery.agyQuota)
                return try ProviderDecoders.antigravity(data, at: .now)
            case .codex:
                let data = try await LocalCommand.run(executable(), QuotaQuery.codex, mode: .codexRateLimits)
                return try ProviderDecoders.codex(data, at: .now)
            case .copilot:
                let data = try await LocalCommand.run(executable(), QuotaQuery.copilot, mode: .copilotQuota)
                return try CopilotQuota.read(data, at: .now)
            case .cursor, .grok:
                let url = try executable()
                guard let account = try await unifiedGrokAccount(url) else { throw ProbeIssue.unsupportedClient }
                guard account.isAuthenticated else { throw ProbeIssue.signInRequired }
                login = .authenticated
                let usage = try await LocalCommand.run(url, QuotaQuery.grokUsage)
                return try SubscriptionProvider.unifiedGrok(usage, account: account.account, at: .now)
            }
        } catch {
            return ProbeReport(issue: (error as? ProbeIssue) ?? .invalidResponse, login: login)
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
        case .claude, .opencode, .kimi, .copilot: return LocalCommand.locate(agent.rawValue)
        case .antigravity: return LocalCommand.locate("agy")
        case .cursor, .grok:
            let bundled = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".grok/bin/grok")
            return LocalCommand.locate("grok", extra: [bundled])
        case .gemini, .deepseek: return nil
        }
    }

    public func readAntigravityCredits() async -> CreditReading? {
        guard let output = try? await agy("/credits") else { return nil }
        return try? ProviderDecoders.antigravityCredits(output, at: .now)
    }

    private func unifiedGrokAccount(_ executable: URL) async throws -> GrokCLIAccount? {
        let help = try? await LocalCommand.run(executable, QuotaQuery.grokHelp, timeout: 5)
        guard let help, let commands = String(decoding: help, as: UTF8.self)
            .components(separatedBy: "\nCommands:\n").dropFirst().first else { return nil }
        let names = Set(commands.split(whereSeparator: \.isNewline).compactMap { $0.split(whereSeparator: \.isWhitespace).first })
        guard names.contains("whoami"), names.contains("usage") else { return nil }
        let data = try await LocalCommand.run(executable, QuotaQuery.grokAccount, timeout: 10, allowedExitCodes: [0, 1])
        return try JSONDecoder().decode(GrokCLIAccount.self, from: data)
    }

    private func openCode() -> ProbeReport {
        guard Self.executable(for: .opencode) != nil else { return ProbeReport(issue: .missingClient) }
        let file = QuotaQuery.openCodeLogin
        guard FileManager.default.fileExists(atPath: file.path) else { return ProbeReport(issue: .signInRequired) }
        guard let data = boundedData(file),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ProbeReport(issue: .credentialsUnavailable)
        }
        return entries.isEmpty ? ProbeReport(issue: .signInRequired) : ProbeReport(login: .localConfiguration)
    }

    private func kimi() async -> ProbeReport {
        guard Self.executable(for: .kimi) != nil else { return ProbeReport(issue: .missingClient) }
        let base = ProcessInfo.processInfo.environment["KIMI_SHARE_DIR"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appending(path: ".kimi", directoryHint: .isDirectory)
        let file = base.appending(path: "credentials/kimi-code.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return ProbeReport(issue: .signInRequired) }
        guard let data = boundedData(file, maximum: 64_000),
              let credentials = try? JSONDecoder().decode(KimiCodeQuota.Credentials.self, from: data) else {
            return ProbeReport(issue: .credentialsUnavailable)
        }
        guard credentials.isCurrent(at: .now) else { return ProbeReport(issue: .signInRequired) }

        var request = URLRequest(url: QuotaQuery.kimi)
        request.timeoutInterval = 10
        request.setValue("Bearer " + credentials.accessToken, forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await http.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return try KimiCodeQuota.read(data, account: credentials.account, at: .now)
            case 401: return ProbeReport(issue: .signInRequired)
            case 403: return ProbeReport(issue: .credentialsUnavailable)
            case 429: return ProbeReport(issue: .throttled)
            default: return ProbeReport(issue: .unavailable)
            }
        } catch {
            return ProbeReport(issue: error is DecodingError ? .invalidResponse : .unavailable)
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
            let output = try await LocalCommand.run(url, QuotaQuery.agyVersion, timeout: 4)
            let version = String(decoding: output, as: UTF8.self)
                .split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { part -> [Int]? in
                    let numbers = part.split(separator: ".").compactMap { Int($0) }
                    return numbers.count >= 3 ? Array(numbers.prefix(3)) : nil
                }.first
            // Earlier releases may send a print-mode slash command as a model prompt.
            guard let version, !version.lexicographicallyPrecedes([1, 1, 11]) else { throw ProbeIssue.unsupportedClient }
            supportedAGY = url
        }
        return try await LocalCommand.run(url, QuotaQuery.agy(command))
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
