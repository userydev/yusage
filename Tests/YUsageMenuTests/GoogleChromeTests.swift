import XCTest
import YUsageCore
@testable import YUsage

final class GoogleChromeTests: XCTestCase {
    func testRestrictedPayloadAndIndependentSnapshots() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = UsageFiles(directory: folder)
        let now = Date(timeIntervalSince1970: 1800000000)
        for input in [
            #"{"type":"gemini","shortUsed":40.5,"weekUsed":0,"shortReset":1800003000,"weekReset":1800090000,"value":0,"extra":"never-save"}"#,
            #"{"type":"flow","value":410,"reset":1800090000}"#,
            #"{"type":"colab","value":55.25}"#
        ] {
            let snapshot = try GoogleChrome(data: Data(input.utf8), now: now)
            try files.write(snapshot, to: GoogleChrome.filename(snapshot.source))
            XCTAssertFalse(String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).contains("never-save"))
        }
        let saved = GoogleChrome.read(files: files, now: now)
        XCTAssertEqual(saved.reading?.source, .geminiWeb)
        XCTAssertEqual(saved.reading?.groups.first?.windows[.fiveHours]?.remaining, 59.5)
        XCTAssertEqual(saved.reading?.groups.first?.windows[.week]?.resetAt?.timeIntervalSince1970, 1800090000)
        XCTAssertEqual(saved.googleBalances[.ai]?.value, 0)
        XCTAssertEqual(saved.googleBalances[.flow]?.value, 410)
        XCTAssertEqual(saved.googleBalances[.colab]?.value, 55.25)
        XCTAssertNil(GoogleChrome.read(files: files, now: now.addingTimeInterval(-1000)).reading)
    }

    @MainActor
    func testGoogleOneCanUpdateWithoutGeminiAndRetainsItsOwnTime() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = UsageFiles(directory: folder)
        let store = UsageStore(files: files, offline: true)
        let now = Date.now
        let balance = try GoogleChrome(data: Data(#"{"type":"ai","value":0}"#.utf8), now: now)
        try files.write(balance, to: GoogleChrome.filename(.ai))
        let gemini = try GoogleChrome(data: Data(#"{"type":"gemini","shortUsed":5,"weekUsed":90,"value":22}"#.utf8),
                                      now: now.addingTimeInterval(-90))
        try files.write(gemini, to: GoogleChrome.filename(.gemini))
        XCTAssertTrue(store.acceptGoogleUsage(GoogleChrome.read(files: files, now: now)))
        XCTAssertEqual(store.quota.googleBalances?[.ai]?.value, 0)
        XCTAssertEqual(store.quota.googleBalances?[.ai]?.capturedAt, now)
        let newer = try GoogleChrome(data: Data(#"{"type":"ai","value":43}"#.utf8), now: now.addingTimeInterval(5))
        XCTAssertTrue(store.acceptGoogleUsage(try XCTUnwrap(newer.report(now: now))))
        XCTAssertEqual(store.quota.googleBalances?[.ai]?.value, 43)
        XCTAssertEqual(store.quota.readings[.gemini]?.capturedAt, now.addingTimeInterval(-90))
        XCTAssertFalse(store.acceptGoogleUsage(GoogleChrome.read(files: files, now: now)))
    }

    func testBadValuesAndUnexpectedSourcesAreRejected() {
        for input in [#"{"type":"colab","value":-1}"#, #"{"type":"flow"}"#, #"{"type":"gemini","shortUsed":105,"weekUsed":20}"#,
                      #"{"type":"gemini","shortUsed":0}"#, #"{"type":"../other","value":83}"#, String(repeating: "a", count: 2050)] {
            XCTAssertThrowsError(try GoogleChrome(data: Data(input.utf8)))
        }
    }
}
