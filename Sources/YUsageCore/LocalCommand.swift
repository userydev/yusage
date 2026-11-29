import Darwin
import Foundation

enum LocalCommand {
    enum Mode: Sendable {
        case output, codexRateLimits, grokBilling

        var initialize: String? {
            switch self {
            case .output: nil
            case .codexRateLimits:
                #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"yusage","version":"0.1.0"}}}"#
            case .grokBilling:
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1,"clientCapabilities":{},"clientInfo":{"name":"YUsage","version":"0.1.0"}}}"#
            }
        }

        var requests: [String] {
            switch self {
            case .output: []
            case .codexRateLimits: [#"{"method":"initialized"}"#, #"{"id":2,"method":"account/rateLimits/read"}"#]
            case .grokBilling: [#"{"jsonrpc":"2.0","id":2,"method":"_x.ai/billing","params":{}}"#]
            }
        }
    }

    static func locate(_ name: String, extra: [URL] = []) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let usual = [
            home.appending(path: ".local/bin").path,
            home.appending(path: "bin").path,
            "/opt/homebrew/bin", "/usr/local/bin"
        ]
        let path = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let candidates = (usual + path.filter { $0.hasPrefix("/") }).map {
            URL(fileURLWithPath: $0, isDirectory: true).appending(path: name)
        }
        return (candidates + extra).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func run(
        _ executable: URL, _ arguments: [String], mode: Mode = .output, timeout: Double = 15,
        allowedExitCodes: Set<Int32> = [0]
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result {
                    try execute(executable, arguments, mode: mode, timeout: timeout, allowedExitCodes: allowedExitCodes)
                })
            }
        }
    }

    private static func execute(
        _ url: URL, _ arguments: [String], mode: Mode, timeout: Double, allowedExitCodes: Set<Int32>
    ) throws -> Data {
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let home = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        let additions = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        environment["PATH"] = ((environment["PATH"].map { [$0] } ?? []) + additions).joined(separator: ":")
        process.environment = environment

        let stdout = Pipe()
        let initialize = mode.initialize
        let stdin = initialize == nil ? nil : Pipe()
        process.standardOutput = stdout
        process.standardInput = stdin.map { $0 as Any } ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        try? stdout.fileHandleForWriting.close()
        try? stdin?.fileHandleForReading.close()
        defer {
            try? stdin?.fileHandleForWriting.close()
            try? stdout.fileHandleForReading.close()
            if process.isRunning {
                process.terminate()
                for _ in 0..<4 where process.isRunning { usleep(25_000) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }

        if let stdin, let initialize {
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try write(initialize, to: stdin)
        }

        let fd = stdout.fileHandleForReading.fileDescriptor
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var accumulator = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let time = deadline - ProcessInfo.processInfo.systemUptime
            guard time > 0 else { throw ProbeIssue.timedOut }
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, Int32(time * 1_000))
            if ready == -1, errno == EINTR { continue }
            guard ready > 0 else { throw ready == 0 ? ProbeIssue.timedOut : ProbeIssue.unavailable }
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw ProbeIssue.unavailable }
            if count == 0 {
                guard mode == .output, !accumulator.isEmpty else { throw ProbeIssue.unavailable }
                while process.isRunning, ProcessInfo.processInfo.systemUptime < deadline { usleep(20_000) }
                guard !process.isRunning else { throw ProbeIssue.timedOut }
                guard process.terminationReason == .exit, allowedExitCodes.contains(process.terminationStatus)
                else { throw ProbeIssue.unavailable }
                return accumulator
            }
            accumulator.append(contentsOf: buffer.prefix(count))
            guard accumulator.count <= 4_000_000 else { throw ProbeIssue.invalidResponse }
            guard let stdin else { continue }
            while let lineEnd = accumulator.firstIndex(of: 10) {
                let line = Data(accumulator[..<lineEnd])
                accumulator.removeSubrange(...lineEnd)
                guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let id = object["id"] as? Int else { continue }
                if id == 1 {
                    guard object["result"] != nil else { throw ProbeIssue.invalidResponse }
                    for request in mode.requests { try write(request, to: stdin) }
                } else if id == 2 {
                    return line
                }
            }
        }
    }

    private static func write(_ line: String, to pipe: Pipe) throws {
        try pipe.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
    }
}
