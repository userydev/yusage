import Foundation
import SQLite3
import XCTest
@testable import YUsage

final class CodexSessionLocatorTests: XCTestCase {
    private func home() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "sessions"), withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder.resolvingSymlinksInPath()
    }

    private func run(_ file: URL, _ sql: String) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    private func route(_ home: URL, _ path: String, scope: String = "a") {
        run(home.appending(path: ".codex-global-state.sqlite"), """
            CREATE TABLE IF NOT EXISTS settings(scope TEXT PRIMARY KEY, key TEXT, value TEXT);
            INSERT OR REPLACE INTO settings VALUES ('\(scope)','desktop-last-route-v1','{"route":"\(path)"}');
            """)
    }

    private func populate(_ home: URL, count: Int) throws -> [String] {
        let ids = (0..<count).map { _ in UUID().uuidString.lowercased() }
        var sql = """
            CREATE TABLE threads(id TEXT PRIMARY KEY, name TEXT, cwd TEXT, rollout_path TEXT,
                                 updated_at INT, updated_at_ms INT, source TEXT, thread_source TEXT, archived INT);
            """
        for (i, id) in ids.enumerated() {
            let url = home.appending(path: "sessions/rollout-\(id).jsonl")
            try Data().write(to: url)
            sql += """
                INSERT INTO threads VALUES ('\(id)', 'Sample \(i)', '/project/work', '\(url.path)',
                                            100, \(100000 + i), 'vscode', 'user', 0);
                """
        }
        run(home.appending(path: "state_5.sqlite"), sql)
        return ids
    }

    func testDesktopRouteBeatsRecencyAndKeepsManualSelectionAvailable() throws {
        let root = try home(), ids = try populate(root, count: 70)
        route(root, "/local/" + ids[0])
        let opened = CodexSessionLocator.read(home: root, desktopRunning: true, including: ids[1])
        XCTAssertEqual(opened.focusedID, ids[0])
        XCTAssertEqual(opened.sessions.first?.id, ids[0])
        XCTAssertEqual(opened.sessions.first?.project, "work")
        XCTAssertEqual(opened.sessions.first?.title, "Sample 0")
        XCTAssertEqual(opened.sessions.dropFirst().first?.id, ids.last)
        XCTAssertEqual(opened.sessions.last?.id, ids[1])
        XCTAssertEqual(opened.sessions.count, 12)

        route(root, "/local/" + ids[2])
        XCTAssertEqual(CodexSessionLocator.read(home: root, desktopRunning: true).focusedID, ids[2])
        let closed = CodexSessionLocator.read(home: root, desktopRunning: false, including: ids[0])
        XCTAssertNil(closed.focusedID)
        XCTAssertEqual(closed.sessions.first?.id, ids.last)
        XCTAssertEqual(closed.sessions.last?.id, ids[0])
    }

    func testCompressedLogStillResolvesWhenPathInDatabaseIsUnchanged() throws {
        let root = try home(), ids = try populate(root, count: 2)
        route(root, "/local/" + ids[0])
        let original = root.appending(path: "sessions/rollout-\(ids[0]).jsonl")
        let archive = original.appendingPathExtension("zst")
        try FileManager.default.moveItem(at: original, to: archive)
        let value = CodexSessionLocator.read(home: root, desktopRunning: true)
        XCTAssertEqual(value.focusedID, ids[0])
        XCTAssertEqual(value.sessions.first?.logURL, archive)
    }

    func testRevertedRolloutMustIdentifyTheThreadInItsBoundedFirstLine() throws {
        let root = try home(), ids = try populate(root, count: 2)
        route(root, "/local/" + ids[0])
        let file = root.appending(path: "sessions/rollout-\(UUID().uuidString).jsonl")
        run(root.appending(path: "state_5.sqlite"), "UPDATE threads SET rollout_path='\(file.path)' WHERE id='\(ids[0])'")
        let header = #"{"type":"session_meta","payload":{"id":"\#(ids[0])"}}"#
        try Data((String(repeating: " ", count: 34_000) + header + "\n{}\n").utf8).write(to: file)
        let restored = CodexSessionLocator.read(home: root, desktopRunning: true)
        XCTAssertEqual(restored.focusedID, ids[0])
        XCTAssertEqual(restored.sessions.first?.logURL, file)
        for invalid in [header.replacingOccurrences(of: ids[0], with: ids[1]),
                        header.replacingOccurrences(of: "session_meta", with: "event_msg"),
                        "{}\n" + header, String(repeating: " ", count: 256 * 1024) + header] {
            try Data(invalid.utf8).write(to: file)
            let value = CodexSessionLocator.read(home: root, desktopRunning: true)
            XCTAssertNil(value.focusedID)
            XCTAssertEqual(value.sessions.map(\.id), [ids[1]])
        }
    }

    func testUnknownOrAmbiguousDesktopRouteUsesExplicitRecencyFallback() throws {
        let root = try home(), ids = try populate(root, count: 2)
        for path in ["/cloud/" + ids[0], "/local/invalid", "/local/" + UUID().uuidString] {
            route(root, path)
            let value = CodexSessionLocator.read(home: root, desktopRunning: true)
            XCTAssertNil(value.focusedID)
            XCTAssertEqual(value.sessions.first?.id, ids.last)
        }
        route(root, "/local/" + ids[0])
        route(root, "/local/" + ids[1], scope: "b")
        XCTAssertNil(CodexSessionLocator.read(home: root, desktopRunning: true).focusedID)
    }

    func testIgnoresScriptsSubagentsArchivesAndInvalidLogPaths() throws {
        let root = try home(), ids = try populate(root, count: 8)
        route(root, "/local/" + ids[1])
        run(root.appending(path: "state_5.sqlite"), """
            UPDATE threads SET source='cli', name=NULL WHERE id='\(ids[0])';
            UPDATE threads SET thread_source='subagent' WHERE id='\(ids[1])';
            UPDATE threads SET source='exec' WHERE id='\(ids[2])';
            UPDATE threads SET archived=1 WHERE id='\(ids[3])';
            UPDATE threads SET source='{"subagent":{}}' WHERE id='\(ids[4])';
            UPDATE threads SET rollout_path='\(root.path)/sessions/rollout-\(ids[0]).jsonl' WHERE id='\(ids[5])';
            """)
        try FileManager.default.removeItem(at: root.appending(path: "sessions/rollout-\(ids[6]).jsonl"))
        let name = "rollout-\(ids[7]).jsonl"
        let original = root.appending(path: "sessions/" + name), outside = root.appending(path: name)
        try FileManager.default.moveItem(at: original, to: outside)
        try FileManager.default.createSymbolicLink(at: original, withDestinationURL: outside)
        let value = CodexSessionLocator.read(home: root, desktopRunning: true)
        XCTAssertNil(value.focusedID)
        XCTAssertEqual(value.sessions.map(\.id), [ids[0]])
    }

    func testMissingDatabasesAreNotCreatedAndLegacyTitleIsNotReadAsPrompt() throws {
        let root = try home()
        XCTAssertTrue(CodexSessionLocator.read(home: root, desktopRunning: true).sessions.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["sessions"])
        let id = UUID().uuidString.lowercased()
        let file = root.appending(path: "sessions/rollout-\(id).jsonl")
        try Data().write(to: file)
        run(root.appending(path: "state_4.sqlite"), """
            CREATE TABLE threads(id TEXT, title TEXT, cwd TEXT, rollout_path TEXT, updated_at INT, source TEXT, archived INT);
            INSERT INTO threads VALUES ('\(id)', 'private prompt', '/work', '\(file.path)', 30, 'cli', 0);
            """)
        let item = try XCTUnwrap(CodexSessionLocator.read(home: root, desktopRunning: true).sessions.first)
        XCTAssertFalse(item.title.contains("private prompt"))
        XCTAssertEqual(item.updatedAt, Date(timeIntervalSince1970: 30))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: ".codex-global-state.sqlite").path))
    }

    @MainActor
    func testLiveCodexSessionLocator() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["YUSAGE_LIVE_CODEX"] == "1" else { throw XCTSkip("Set YUSAGE_LIVE_CODEX=1 to inspect local Codex metadata.") }
        let value = await CodexSessionLocator.snapshot()
        let matched = value.focusedID != nil && value.focusedID == value.sessions.first?.id
        print("Codex sessions=\(value.sessions.count), desktop matched=\(matched)")
        XCTAssertFalse(value.sessions.isEmpty)
        XCTAssertTrue(value.focusedID == nil || matched)
        if let expected = env["YUSAGE_EXPECTED_CODEX_ID"] {
            XCTAssertTrue(value.focusedID == expected.lowercased())
        }
    }
}
