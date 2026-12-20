import Foundation
import XCTest
@testable import YUsageCore

final class LocalCommandTests: XCTestCase {
    func testCopilotReadsFramedLoginAndMonthlyQuotaReplies() async throws {
        let script = #"""
        read_frame() {
            local header length blank
            IFS=' ' read -r header length || return 1
            length=$(printf '%s' "$length" | tr -d '\r')
            IFS= read -r blank || return 1
            IFS= read -r -n "$length" payload
        }
        send_frame() {
            local count
            count=$(printf '%s' "$1" | wc -c)
            printf 'Content-Length: %d\r\n\r\n%s' "$count" "$1"
        }
        read_frame || exit 1
        [[ "$payload" == *'"method":"auth.getStatus"'* ]] || exit 1
        send_frame '{"jsonrpc":"2.0","id":1,"result":{"isAuthenticated":true,"login":"fixture","host":"github.com"}}'
        read_frame || exit 1
        [[ "$payload" == *'"method":"account.getQuota"'* ]] || exit 1
        send_frame '{"jsonrpc":"2.0","id":2,"result":{"quotaSnapshots":{"chat":{"hasQuota":true,"isUnlimitedEntitlement":false,"entitlementRequests":50,"remainingPercentage":65,"resetDate":"2099-01-01T00:00:00Z"},"premium_interactions":{"hasQuota":false},"ai_credits":null}}}'
        """#
        let data = try await LocalCommand.run(URL(fileURLWithPath: "/bin/bash"), ["-c", script], mode: .copilotQuota)
        let reading = try XCTUnwrap(CopilotQuota.read(data, at: .now).reading)
        let window = try XCTUnwrap(reading.groups.first?.windows[.month])
        XCTAssertEqual(reading.agent, .copilot)
        XCTAssertEqual(reading.groups.map(\.id), ["chat"])
        XCTAssertEqual(window.remaining, 65)
        XCTAssertEqual(window.resetAt, ISO8601DateFormatter().date(from: "2099-01-01T00:00:00Z"))
    }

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
