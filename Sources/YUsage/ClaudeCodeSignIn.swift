import AppKit

@MainActor
enum ClaudeCodeSignIn {
    static func run(executable: URL) async throws -> Bool {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        else { throw CocoaError(.fileNoSuchFile) }
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "YUsage-Claude-\(UUID().uuidString)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }
        let launcher = directory.appending(path: "Claude Code Login.command")
        let completion = directory.appending(path: "result")
        let config = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map {
            "export CLAUDE_CONFIG_DIR=" + shellQuote($0)
        } ?? "unset CLAUDE_CONFIG_DIR"
        let script = """
        #!/bin/sh
        umask 077
        record_result() {
            (printf '%s\\n' "$1" > \(shellQuote(completion.path))) 2>/dev/null
        }
        trap 'record_result 130; exit 130' HUP INT TERM
        \(config)
        cd "$HOME" || { record_result 1; exit 1; }
        \(shellQuote(executable.path)) auth login --claudeai
        result=$?
        record_result "$result"
        exit "$result"
        """
        try Data(script.utf8).write(to: launcher, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
        _ = try await NSWorkspace.shared.open([launcher], withApplicationAt: terminal, configuration: .init())

        let deadline = Date.now.addingTimeInterval(300)
        while Date.now < deadline {
            if let status = try? String(contentsOf: completion, encoding: .utf8),
               let exit = Int(status.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return exit == 0
            }
            try await Task.sleep(for: .seconds(1))
        }
        return false
    }

    private static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
