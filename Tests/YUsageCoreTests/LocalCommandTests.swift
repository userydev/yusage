import Foundation
import XCTest
@testable import YUsageCore

final class LocalCommandTests: XCTestCase {
    func testDuplicateInitializeRepliesSendQuotaRequestOnlyOnce() async throws {
        let script = #"""
        IFS= read -r initialization || exit 1
        printf '%s\n' '{"id":1,"result":{}}' '{"id":1,"result":{}}'
        IFS= read -r initialized || exit 1
        [[ "$initialized" == *'"method":"initialized"'* ]] || exit 1
        IFS= read -r quota || exit 1
        [[ "$quota" == *'"method":"account/rateLimits/read"'* ]] || exit 1
        if IFS= read -r -t 1 duplicate; then
            printf '%s\n' '{"id":2,"requests":2}'
        else
            printf '%s\n' '{"id":2,"requests":1}'
        fi
        """#
        let reply = try await LocalCommand.run(URL(fileURLWithPath: "/bin/bash"), ["-c", script], mode: .codexRateLimits)
        XCTAssertEqual(String(decoding: reply, as: UTF8.self), #"{"id":2,"requests":1}"#)
    }

    func testIdleHandshakeExpiresAtProbeDeadline() async throws {
        do {
            _ = try await LocalCommand.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "read -r init && read -r next"],
                                           mode: .codexRateLimits, timeout: 0.25)
            XCTFail("Expected the idle handshake to time out")
        } catch let issue as ProbeIssue {
            XCTAssertEqual(issue, .timedOut)
        }
    }

    func testCancelledProbeInterruptsPipeWait() async throws {
        let probe = Task {
            try await LocalCommand.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "read -r init && read -r next"],
                                       mode: .codexRateLimits, timeout: 5)
        }
        try await Task.sleep(for: .milliseconds(100))
        probe.cancel()
        do {
            _ = try await probe.value
            XCTFail("Expected the probe to observe cancellation")
        } catch is CancellationError {}
    }
}
