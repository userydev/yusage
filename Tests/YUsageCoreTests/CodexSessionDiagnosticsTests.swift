import Foundation
import XCTest
@testable import YUsageCore

final class CodexSessionDiagnosticsTests: XCTestCase {
    private func log(_ text: String, suffix: String = "jsonl") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "rollout-\(UUID()).\(suffix)")
        try Data(text.utf8).write(to: url)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func append(_ text: String, to file: URL) throws {
        let stream = try FileHandle(forWritingTo: file)
        defer { try? stream.close() }
        try stream.seekToEnd()
        try stream.write(contentsOf: Data(text.utf8))
    }

    private let response = """
    {"type":"token_usage_record","timestamp":"2026-02-01T00:00:02Z","payload":{"response_id":"a","usage":{"input_tokens":90,"cached_input_tokens":40,"cache_write_input_tokens":10,"output_tokens":10,"reasoning_output_tokens":6,"total_tokens":100}}}
    """ + "\n"

    func testCompletionWithErrorAndMemoryAndToolSections() async throws {
        let file = try log("""
        {"type":"response_item","payload":{"type":"message","role":"developer","content":[{"text":"## Memory"},{"text":"<tools>example</tools>"}]}}
        {"type":"event_msg","payload":{"type":"task_complete","error":{"message":"test error"}}}
        """ + "\n")
        let reader = CodexSessionReader()
        let result = try await reader.read(file)
        XCTAssertEqual(result.status, .failed)
        XCTAssertEqual(result.estimates.memory, 3)
        XCTAssertEqual(result.estimates.tools, 6)
        XCTAssertEqual(result.estimates.developer, 0)
        try append(#"{"type":"event_msg","payload":{"type":"turn_complete","error":null}}"# + "\n", to: file)
        let completed = try await reader.read(file)
        XCTAssertEqual(completed.status, .completed)
    }

    func testOpeningContextCountsCatalogOnceAndSeparatesObservedSkillReadsFromMentions() async throws {
        let file = try log(#"""
        {"type":"session_meta","payload":{"id":"main","base_instructions":{"text":"base"}}}
        {"type":"event_msg","payload":{"type":"task_started","model_context_window":2048}}
        {"type":"turn_context","payload":{"model":"test-model"}}
        {"type":"response_item","payload":{"type":"message","role":"developer","content":[{"text":"base"},{"text":"note"},{"text":"<skills_instructions>\n- a: (file: r0/a/SKILL.md)\n- b: (file: r1/b/SKILL.md)\n</skills_instructions>"}]}}
        {"type":"response_item","payload":{"type":"message","role":"user","content":[{"text":"# AGENTS.md instructions for /test"},{"text":"<environment_context>test</environment_context>"},{"text":"b/SKILL.md"}]}}
        """# + "\n" + response)
        let reader = CodexSessionReader()
        let start = try await reader.read(file)
        XCTAssertEqual(start.status, .running)
        XCTAssertEqual(start.model, "test-model")
        XCTAssertEqual(start.contextWindow, 2048)
        XCTAssertEqual(start.estimates.base, 1)
        XCTAssertEqual(start.estimates.developer, 1)
        XCTAssertEqual(start.estimates.project, 9)
        XCTAssertGreaterThan(start.estimates.environment, 0)
        XCTAssertEqual(start.estimates.availableSkills, 2)
        XCTAssertGreaterThan(start.estimates.skills, 0)
        XCTAssertEqual(start.estimates.user, 3)
        XCTAssertEqual(start.estimates.loadedSkills, [])

        try append("""
        {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","status":"failed","exit_code":1,"parsed_cmd":[{"type":"read","path":"/b/SKILL.md"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","status":"completed","exit_code":0,"parsed_cmd":[{"type":"read","path":"/a/SKILL.md"}]}}}
        {"type":"response_item","payload":{"type":"message","role":"user","content":[{"text":"<skill><name>a</name></skill>"}]}}
        {"type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"x"}}
        {"type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"x","output":[{"type":"text","text":"123456789"},{"type":"image","image_url":"omitted"}]}}
        {"type":"response_item","payload":{"type":"function_call_output","output":"中文"}}
        {"type":"compacted","payload":{}}
        {"type":"event_msg","timestamp":"2026-02-01T00:00:05.000Z","payload":{"type":"task_complete"}}
        """ + "\n", to: file)
        let end = try await reader.read(file)
        XCTAssertEqual(end.estimates.loadedSkills, ["a"])
        XCTAssertEqual(end.estimates.toolCalls, 2)
        XCTAssertEqual(end.estimates.toolOutput, 5)
        XCTAssertEqual(end.estimates.largestToolOutput, 3)
        XCTAssertEqual(end.estimates.largestToolName, "exec")
        XCTAssertEqual(end.compactions, 1)
        XCTAssertEqual(end.status, .completed)
        XCTAssertEqual(end.updatedAt, isoDate("2026-02-01T00:00:05Z"))
        XCTAssertEqual(end.requests, 1)
        XCTAssertFalse(end.isPartial)
        let cached = try await reader.read(file)
        XCTAssertEqual(cached, end)
    }

    func testStatusDeltasReconcileAcrossPollsAndNeverAddCacheOrReasoningTwice() async throws {
        let initial = #"{"type":"event_msg","timestamp":"2026-02-01T00:00:00Z","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":75},"last_token_usage":{"total_tokens":15}}}}"# + "\n"
        let provisional = #"{"type":"event_msg","timestamp":"2026-02-01T00:00:01Z","payload":{"type":"token_count","response_id":"a","info":{"total_token_usage":{"total_tokens":174},"last_token_usage":{"total_tokens":99}}}}"# + "\n"
        let file = try log(initial + initial + provisional)
        let reader = CodexSessionReader()
        let before = try await reader.read(file)
        XCTAssertEqual(before.requests, 2)
        XCTAssertEqual(before.usage.total, 114)
        try append(response + response + initial, to: file)
        let after = try await reader.read(file)
        XCTAssertEqual(after.requests, 2)
        XCTAssertEqual(after.usage.total, 115)
        XCTAssertEqual(after.usage.unclassified, 15)
        XCTAssertEqual(after.usage.input, 90)
        XCTAssertEqual(after.usage.cached, 40)
        XCTAssertEqual(after.usage.written, 10)
        XCTAssertEqual(after.usage.output, 10)
        XCTAssertEqual(after.usage.reasoning, 6)
        XCTAssertEqual(after.last?.total, 100)
        XCTAssertNil(after.openingInput)
    }

    func testForkExcludesParentResponsesToolsAndTaskEvents() async throws {
        let file = try log("""
        {"type":"session_meta","payload":{"id":"child","forked_from_id":"parent","subagent_history_start_ordinal":5}}
        {"type":"session_meta","payload":{"id":"parent"}}
        {"type":"event_msg","payload":{"type":"task_complete"}}
        {"type":"response_item","payload":{"type":"function_call_output","output":"parent"}}
        {"type":"token_usage_record","timestamp":"2026-02-01T00:00:00Z","payload":{"response_id":"old","usage":{"total_tokens":51}}}
        {"type":"token_usage_record","timestamp":"2026-02-01T00:00:01Z","payload":{"thread_id":"parent","response_id":"other","usage":{"total_tokens":99}}}
        """ + "\n" + response)
        let result = try await CodexSessionReader().read(file)
        XCTAssertTrue(result.isFork)
        XCTAssertEqual(result.status, .unknown)
        XCTAssertEqual(result.requests, 1)
        XCTAssertEqual(result.openingInput, 90)
        XCTAssertEqual(result.estimates.toolCalls, 0)
        XCTAssertEqual(result.usage.total, 100)
    }

    func testDelayedCorrectionPreservesLatestRequestAndRejectsUndatedUsage() async throws {
        let file = try log("""
        {"type":"event_msg","timestamp":"2026-02-01T00:00:00Z","payload":{"type":"token_count","response_id":"a","info":{"total_token_usage":{"total_tokens":80}}}}
        {"type":"event_msg","timestamp":"2026-02-01T00:00:01Z","payload":{"type":"token_count","response_id":"b","info":{"total_token_usage":{"total_tokens":85}}}}
        """ + "\n" + response)
        let reader = CodexSessionReader()
        let corrected = try await reader.read(file)
        XCTAssertEqual(corrected.requests, 2)
        XCTAssertEqual(corrected.usage.total, 105)
        XCTAssertEqual(corrected.openingInput, 90)
        XCTAssertEqual(corrected.last?.total, 5)
        XCTAssertFalse(corrected.isPartial)
        try append(#"{"type":"token_usage_record","payload":{"response_id":"c","usage":{"total_tokens":2}}}"#, to: file)
        let invalid = try await reader.read(file)
        XCTAssertTrue(invalid.isPartial)
        XCTAssertEqual(invalid.usage, corrected.usage)
    }

    func testSplitTailOversizedLineAndAtomicReplacement() async throws {
        let reader = CodexSessionReader()
        let file = try log(String(response.prefix(20)))
        let partial = try await reader.read(file)
        XCTAssertEqual(partial.requests, 0)
        try append(String(response.dropFirst(20)), to: file)
        let whole = try await reader.read(file)
        XCTAssertFalse(whole.isPartial)
        XCTAssertEqual(whole.usage.total, 100)
        let large = String(repeating: "a", count: 3 * 1024 * 1024)
        try append(large + "\n" + #"{"type":"event_msg","payload":{"type":"turn_aborted"}}"#, to: file)
        let skipped = try await reader.read(file)
        XCTAssertTrue(skipped.isPartial)
        XCTAssertEqual(skipped.status, .interrupted)
        XCTAssertEqual(skipped.usage.total, 100)
        try Data().write(to: file, options: .atomic)
        let replaced = try await reader.read(file)
        XCTAssertEqual(replaced, CodexSessionDiagnostics())
    }

    func testZstdArchiveUsesTheSameUsageSemanticsAsTheIndex() async throws {
        // Same 17-token frame as the daily-index archive test.
        let encoded = "KLUv/QRYxQMAMggaGnBp2yZfZSuJfaRBlbfXcFVXYjApGF5KP+uKgKZRK7Ud+qcZIDwrJHv7DP7nS5m1sWSN49ehlJVlrO0MfuUiS7Kfr7aGNqWG5IRSFLF9vLKlf164wztMiJBQIbgikC4dz5Js1uToMwEEAEw/EIbVJlyfuFVnQqygGQ=="
        let file = try log("", suffix: "jsonl.zst")
        try XCTUnwrap(Data(base64Encoded: encoded)).write(to: file)
        let result = try await CodexSessionReader().read(file)
        XCTAssertEqual(result.requests, 1)
        XCTAssertEqual(result.usage.total, 17)
    }
}
