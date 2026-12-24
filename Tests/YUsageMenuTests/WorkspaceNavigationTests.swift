import XCTest
import YUsageCore
@testable import YUsage

@MainActor
final class WorkspaceNavigationTests: XCTestCase {
    func testSavingQuotaSettingsPreservesPreviousPreferencesAndIndex() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let index = directory.appending(path: "daily-tokens.sqlite")
        let original = Data("previous usage index".utf8)
        try original.write(to: index)
        let settings = directory.appending(path: "settings.json")
        try Data(#"{"pinned":["claude"],"shape":"bead","language":"en","mutedPublicNotifications":["codex"],"longContextThreshold":400000}"#.utf8)
            .write(to: settings)

        let files = UsageFiles(directory: directory)
        let store = UsageStore(files: files, offline: true)
        store.setMenuFrame(.round)
        let saved = try XCTUnwrap(files.read(UsageSettings.self, from: "settings.json"))
        XCTAssertEqual(saved.selectedMenuFrame, .round)
        XCTAssertEqual(saved.selectedLanguage, .english)
        XCTAssertEqual(saved.pinned, [.claude])
        XCTAssertEqual(saved.shape, .bead)
        XCTAssertEqual(saved.mutedPublicNotifications, [.codex])
        XCTAssertEqual(saved.longContextThreshold, 400_000)
        XCTAssertEqual(try Data(contentsOf: index), original)
    }

    func testWorkspaceOpensOnQuotasAndKeepsAgentLinks() {
        let navigation = WorkspaceNavigation()
        XCTAssertEqual(navigation.selection, .overview)

        navigation.compactSidebar = true
        navigation.select(.messages(.cursor))
        XCTAssertEqual(navigation.selection, .messages(.grok))
        XCTAssertFalse(navigation.compactSidebar)

        navigation.unreadOnly = true
        navigation.showsSources = true
        navigation.select(.account(.cursor))
        XCTAssertEqual(navigation.selection, .account(.grok))
        XCTAssertFalse(navigation.unreadOnly)
        XCTAssertFalse(navigation.showsSources)

        navigation.select(.messages(nil))
        XCTAssertEqual(navigation.selection, .messages(nil))
        navigation.select(.overview)
        XCTAssertEqual(navigation.selection, .overview)
    }

    func testMethodsShortcutFocusesOnlyTheSelectedAgent() {
        let navigation = WorkspaceNavigation()
        navigation.showMethods(for: .cursor)
        XCTAssertEqual(navigation.selection, .account(.grok))
        XCTAssertTrue(navigation.focusMethods)
        navigation.selection = .account(.codex)
        XCTAssertFalse(navigation.focusMethods)
        navigation.showMethods(for: .claude)
        navigation.select(.overview)
        XCTAssertFalse(navigation.focusMethods)
    }
}
