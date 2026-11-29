import Darwin
import Foundation
import os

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
        let deadline = Deadline(end: ProcessInfo.processInfo.systemUptime + timeout)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try execute(executable, arguments, mode: mode, deadline: deadline, allowedExitCodes: allowedExitCodes)
                    })
                }
            }
        } onCancel: {
            deadline.cancelled.withLock { $0 = true }
        }
    }

    private struct Deadline: Sendable {
        let end: TimeInterval
        let cancelled = OSAllocatedUnfairLock(initialState: false)

        func remaining() throws -> TimeInterval {
            if cancelled.withLock({ $0 }) { throw CancellationError() }
            let time = end - ProcessInfo.processInfo.systemUptime
            guard time > 0 else { throw ProbeIssue.timedOut }
            return time
        }

        func wait(_ fd: Int32, for events: Int16) throws {
            while true {
                // Periodically check for cancellation even when the pipe is idle.
                let milliseconds = Int32(ceil(min(try remaining(), 0.1) * 1_000))
                var event = pollfd(fd: fd, events: events, revents: 0)
                let ready = poll(&event, 1, milliseconds)
                if ready > 0 {
                    _ = try remaining()
                    return
                }
                if ready < 0, errno != EINTR { throw ProbeIssue.unavailable }
            }
        }
    }

    private static func execute(
        _ url: URL, _ arguments: [String], mode: Mode, deadline: Deadline, allowedExitCodes: Set<Int32>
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
        _ = try deadline.remaining()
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
            let fd = stdin.fileHandleForWriting.fileDescriptor
            guard fcntl(fd, F_SETNOSIGPIPE, 1) != -1 else { throw ProbeIssue.unavailable }
            try setNonblocking(fd)
            try write(initialize, to: fd, deadline: deadline)
        }

        let fd = stdout.fileHandleForReading.fileDescriptor
        try setNonblocking(fd)
        var initialized = false
        var accumulator = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            try deadline.wait(fd, for: Int16(POLLIN))
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR || errno == EAGAIN { continue }
            guard count >= 0 else { throw ProbeIssue.unavailable }
            if count == 0 {
                guard mode == .output, !accumulator.isEmpty else { throw ProbeIssue.unavailable }
                while process.isRunning {
                    _ = try deadline.remaining()
                    usleep(20_000)
                }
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
                if id == 1, !initialized {
                    guard object["result"] != nil else { throw ProbeIssue.invalidResponse }
                    initialized = true
                    for request in mode.requests {
                        try write(request, to: stdin.fileHandleForWriting.fileDescriptor, deadline: deadline)
                    }
                } else if id == 2 {
                    return line
                }
            }
        }
    }

    private static func setNonblocking(_ fd: Int32) throws {
        let flags = fcntl(fd, F_GETFL)
        guard flags != -1, fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 else { throw ProbeIssue.unavailable }
    }

    private static func write(_ line: String, to fd: Int32, deadline: Deadline) throws {
        try Data((line + "\n").utf8).withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                try deadline.wait(fd, for: Int16(POLLOUT))
                let count = Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR || errno == EAGAIN { continue }
                guard count > 0 else { throw ProbeIssue.unavailable }
                offset += count
            }
        }
    }
}
