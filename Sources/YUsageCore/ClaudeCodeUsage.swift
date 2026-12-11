import Darwin
import Foundation

enum ClaudeCodeUsage {
    struct Login: Decodable, Sendable {
        let loggedIn: Bool
        let apiProvider: String?
        let authMethod: String?
        let email: String?
        let orgId: String?

        var hasSubscriptionLogin: Bool {
            loggedIn && (apiProvider == nil || apiProvider == "firstParty") &&
                authMethod?.lowercased().contains("api") != true
        }

        var account: String {
            let identity = [orgId, email?.lowercased()].compactMap { $0 }.joined(separator: ":")
            return identity.isEmpty ? "local-claude-cli" : opaqueID(identity)
        }
    }

    static func loginStatus(_ executable: URL) async throws -> Login {
        let data = try await LocalCommand.run(executable, ["auth", "status", "--json"], timeout: 8, allowedExitCodes: [0, 1])
        do { return try JSONDecoder().decode(Login.self, from: data) }
        catch { throw ProbeIssue.unsupportedClient }
    }

    static func read(_ executable: URL, login: Login, in directory: URL) async throws -> QuotaReading {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result {
                    try runUsage(executable, account: login.account, in: directory)
                })
            }
        }
    }

    private static func runUsage(_ executable: URL, account: String, in directory: URL) throws -> QuotaReading {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Only the app's empty probe directory can receive the CLI's workspace-trust answer.
        guard (try manager.contentsOfDirectory(atPath: directory.path)).isEmpty else { throw ProbeIssue.unavailable }
        var master: Int32 = -1
        var slave: Int32 = -1
        var size = winsize(ws_row: 45, ws_col: 140, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { throw ProbeIssue.unavailable }
        defer { close(master) }
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--safe-mode", "--ax-screen-reader", "--strict-mcp-config", "--tools", "", "--no-chrome"]
        process.currentDirectoryURL = directory
        process.standardInput = terminal
        process.standardOutput = terminal
        process.standardError = terminal
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "xterm-256color"
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["DISABLE_AUTOUPDATER"] = "1"
        environment.removeValue(forKey: "CLAUDECODE")
        process.environment = environment
        try process.run()
        try? terminal.close()
        defer {
            if process.isRunning {
                process.terminate()
                for _ in 0..<4 where process.isRunning { usleep(25_000) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }

        let start = ProcessInfo.processInfo.systemUptime
        var raw = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var trusted = false
        var typedAt: TimeInterval?
        var submitted = false
        var foundAt: TimeInterval?
        while ProcessInfo.processInfo.systemUptime - start < 18 {
            var event = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, 120)
            if ready < 0, errno == EINTR { continue }
            guard ready >= 0 else { throw ProbeIssue.unavailable }
            if ready > 0 {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(master, $0.baseAddress, $0.count) }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                raw.append(contentsOf: buffer.prefix(count))
                guard raw.count < 1_000_000 else { throw ProbeIssue.invalidResponse }
            }

            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let text = plainText(raw)
            let lower = text.lowercased()
            if lower.contains("unknown option") { throw ProbeIssue.unsupportedClient }
            if lower.contains("please run /login") || lower.contains("not logged in") {
                throw ProbeIssue.signInRequired
            }
            if submitted {
                if let reading = reading(from: text, account: account, at: .now) {
                    if foundAt == nil { foundAt = elapsed }
                    let hasBothResets = reading.groups.first?.windows.values.filter { $0.resetAt != nil }.count == 2
                    if hasBothResets || elapsed - (foundAt ?? elapsed) >= 1.5 { return reading }
                } else if lower.contains("usage limits are only available") || lower.contains("no subscription usage") {
                    throw ProbeIssue.noWindows
                }
            } else if let typedAt {
                if elapsed - typedAt >= 0.25 {
                    try write("\r", to: master)
                    submitted = true
                }
            } else if !trusted, let reply = probeFolderTrustReply(in: lower) {
                try write(reply, to: master)
                trusted = true
                raw.removeAll(keepingCapacity: true)
            } else if commandPromptIsReady(in: text) {
                try write("/usage", to: master)
                typedAt = elapsed
            }
        }
        if submitted, let reading = reading(from: plainText(raw), account: account, at: .now) { return reading }
        throw process.isRunning ? ProbeIssue.timedOut : ProbeIssue.unavailable
    }

    static func probeFolderTrustReply(in screen: String) -> String? {
        let text = screen.lowercased()
        guard text.contains("trust") || text.contains("safety check") else { return nil }
        // Screen-reader prompts wait for an explicit yes/no choice before Enter.
        if text.contains("enter y/n:"), text.contains("y. yes, i trust this folder") { return "y\r" }
        return text.contains("yes, proceed") ? "\r" : nil
    }

    static func commandPromptIsReady(in screen: String) -> Bool {
        let text = screen.lowercased()
        guard !text.contains("quick safety check"), !text.contains("enter y/n:") else { return false }
        if screen.contains("❯") || text.contains("for shortcuts") ||
            screen.range(of: #"(?m)^\s*>\s"#, options: .regularExpression) != nil { return true }
        return text.contains("claude code v") &&
            screen.range(of: #"(?m)^[ \t]*\$+[ \t]*$"#, options: .regularExpression) != nil
    }

    private static func write(_ text: String, to handle: Int32) throws {
        let data = Data(text.utf8)
        guard data.withUnsafeBytes({ Darwin.write(handle, $0.baseAddress, $0.count) }) == data.count else {
            throw ProbeIssue.unavailable
        }
    }

    private static func plainText(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{001B}\\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\\\)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{001B}\\[[0-?]*[ -/]*[@-~]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r", with: "\n")
    }

    static func reading(from text: String, account: String, at now: Date) -> QuotaReading? {
        let sections = try? NSRegularExpression(
            pattern: #"(?im)^\s*(?:Current session|Current week(?:\s*\([^)]+\))?)(?=[:\s]|$)[^\n]*"#
        )
        guard let sections else { return nil }
        let input = text as NSString
        let matches = sections.matches(in: text, range: NSRange(location: 0, length: input.length))
        var windows: [QuotaPeriod: QuotaWindow] = [:]
        for (index, match) in matches.enumerated() {
            let header = input.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let period: QuotaPeriod
            if header.hasPrefix("current session") { period = .fiveHours }
            else if header.contains("(all models)") || (!header.hasPrefix("current week (") && !header.contains(" only")) {
                period = .week
            } else { continue }

            let end = index + 1 < matches.count ? matches[index + 1].range.location : input.length
            let block = input.substring(with: NSRange(location: match.range.location, length: end - match.range.location))
            let lines = block.split(separator: "\n").prefix(6)
            let body = lines.joined(separator: "\n")
            guard let percent = body.firstMatch(of: /(?i)\b([0-9]{1,3}(?:\.[0-9]+)?)\s*%\s*(used|left|remaining)\b/),
                  let amount = Double(percent.1), amount <= 100 else { continue }
            let used = percent.2.lowercased() == "used" ? amount : 100 - amount
            let reset = lines.lazy.compactMap { resetDate(in: String($0), at: now) }.first
            windows[period] = QuotaWindow(used: used, resetAt: reset)
        }
        guard !windows.isEmpty else { return nil }
        return QuotaReading(agent: .claude, account: account, source: .claudeCLI, capturedAt: now,
                            groups: [QuotaGroup(id: "claude", name: "共用额度", windows: windows)])
    }

    private static func resetDate(in line: String, at now: Date) -> Date? {
        // Claude Code can append elapsed window progress after a middle dot.
        guard let match = line.firstMatch(of: /(?i)\bresets?\s+(?:(?:on|at)\s+)?([^·]+?)(?:\s*\(([^()]+)\))?(?:\s*·.*)?\s*$/)
        else { return nil }
        let timeZoneName = match.2.map(String.init)
        let zone = timeZoneName.flatMap { TimeZone(identifier: $0) ?? TimeZone(abbreviation: $0) } ?? .current
        let text = String(match.1).lowercased()
            .replacingOccurrences(of: " at ", with: " ")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "a.m.", with: "am")
            .replacingOccurrences(of: "p.m.", with: "pm")
            .replacingOccurrences(of: #"(?<=\d)\s+(?=[ap]m)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let iso = isoDate(text.uppercased()) { return iso }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.defaultDate = calendar.startOfDay(for: now)
        let clocks = ["h:mma", "ha", "HH:mm"]
        for prefix in ["MMM d ", "MMMM d ", "MMM d yyyy ", ""] {
            for clock in clocks {
                formatter.dateFormat = prefix + clock
                guard let parsed = formatter.date(from: text) else { continue }
                if parsed < now.addingTimeInterval(-60) {
                    if prefix.isEmpty { return calendar.date(byAdding: .day, value: 1, to: parsed) }
                    if !prefix.contains("yyyy"), parsed < now.addingTimeInterval(-180 * 86_400) {
                        return calendar.date(byAdding: .year, value: 1, to: parsed)
                    }
                }
                return parsed
            }
        }
        return nil
    }
}
