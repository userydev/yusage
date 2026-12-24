import Foundation
import XCTest
@testable import YUsage

@MainActor
final class ProductUpdateTests: XCTestCase {
    private let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    private func metadata(version: String = "0.1.10", copies: Int = 1) -> String {
        let asset = """
            {"name":"YUsage-v\(version)-macOS.dmg","state":"uploaded","size":3,"digest":"sha256:\(digest)",
             "browser_download_url":"https://github.com/userydev/yusage/releases/download/v\(version)/YUsage-v\(version)-macOS.dmg"}
            """
        return """
            {"draft":false,"prerelease":false,"tag_name":"v\(version)",
             "html_url":"https://github.com/userydev/yusage/releases/tag/v\(version)",
             "assets":[{"name":"YUsage-Chrome.zip","state":"uploaded","size":12,"browser_download_url":"https://example.com"},
                       \(Array(repeating: asset, count: copies).joined(separator: ","))]}
            """
    }

    private func service(_ json: String, current: String = "0.1.9", file: String = "abc") -> ProductUpdate {
        ProductUpdate(offline: false, current: current) { url, limit, _ in
            if url == ProductUpdate.endpoint {
                XCTAssertEqual(limit, 1_000_000)
                return Data(json.utf8)
            }
            XCTAssertEqual(url.absoluteString, "https://github.com/userydev/yusage/releases/download/v0.1.10/YUsage-v0.1.10-macOS.dmg")
            XCTAssertEqual(limit, 3)
            return Data(file.utf8)
        }
    }

    func testNumericVersionsAndSeparateDownload() async throws {
        let update = service(metadata())
        let result = try await update.check()
        let release = try XCTUnwrap(result)
        XCTAssertEqual(release.version, "0.1.10")
        XCTAssertEqual(release.checksum, digest)
        let download = try await update.download(release)
        let url = download.file
        defer { download.discard() }
        XCTAssertEqual(url.lastPathComponent, "YUsage-v0.1.10-macOS.dmg")
        XCTAssertEqual(try Data(contentsOf: url), Data("abc".utf8))
        let saved = URL(fileURLWithPath: url.path)
        XCTAssertNotNil(try saved.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        download.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
        for version in ["0.1.10", "0.2.0", "1.0.0"] {
            let result = try await service(metadata(), current: version).check()
            XCTAssertNil(result)
        }
    }

    func testFinderHandoffKeepsVerifiedFileAfterClosingSheet() async throws {
        let update = service(metadata())
        let result = try await update.check()
        let release = try XCTUnwrap(result)
        let download = try await update.download(release)
        defer { download.discard() }
        let ready = ProductUpdateSheet.Phase.ready(download)
        var selected: [URL] = []
        let fallback = ready.handOff(open: { _ in false }, reveal: { selected = $0 })
        XCTAssertEqual(fallback, .revealed)
        XCTAssertEqual(selected, [download.file])
        fallback.discardUnclaimedDownload()
        XCTAssertTrue(FileManager.default.fileExists(atPath: download.file.path))
        let opened = ready.handOff(open: { _ in true }, reveal: { _ in XCTFail("Unexpected Finder handoff") })
        XCTAssertEqual(opened, .opened)
        opened.discardUnclaimedDownload()
        XCTAssertTrue(FileManager.default.fileExists(atPath: download.file.path))
        ready.discardUnclaimedDownload()
        XCTAssertFalse(FileManager.default.fileExists(atPath: download.file.path))
    }

    func testRejectsUnexpectedMetadataAndDownloads() async throws {
        let original = metadata()
        let malformed = [
            "bad JSON", metadata(version: "0.1.10-beta"), metadata(version: "1.2"),
            metadata(version: "0.01.10"), metadata(version: "0.-1.9"), metadata(copies: 2),
            original.replacingOccurrences(of: "\"draft\":false", with: "\"draft\":true"),
            original.replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true"),
            original.replacingOccurrences(of: "download/v", with: "download/other/v"),
            original.replacingOccurrences(of: "github.com", with: "github.com.example.com"),
            original.replacingOccurrences(of: "macOS.dmg", with: "macOS.zip"),
            original.replacingOccurrences(of: digest, with: "wrong"),
            original.replacingOccurrences(of: "uploaded", with: "starter"),
            original.replacingOccurrences(of: "\"size\":3", with: "\"size\":999999999")
        ]
        for json in malformed {
            do {
                _ = try await service(json).check()
                XCTFail("Invalid release accepted: \(json)")
            } catch ProductUpdate.Failure.invalidRelease {}
        }
        let result = try await service(original).check()
        let release = try XCTUnwrap(result)
        for file in ["abd", "ab", "abcd"] {
            do {
                _ = try await service(original, file: file).download(release)
                XCTFail("Unexpected file accepted")
            } catch ProductUpdate.Failure.integrity {}
        }
    }

    func testOfflineAndDevelopmentDoNotContactGitHub() async throws {
        var update = ProductUpdate(offline: true, current: "0.1.9") { _, _, _ in
            XCTFail("Unexpected network request")
            throw ProductUpdate.Failure.unavailable
        }
        let result = try await service(metadata()).check()
        let release = try XCTUnwrap(result)
        do { _ = try await update.check(); XCTFail() } catch ProductUpdate.Failure.offline {}
        do { _ = try await update.download(release); XCTFail() } catch ProductUpdate.Failure.offline {}
        update = ProductUpdate(offline: false, current: nil, fetch: update.fetch)
        do { _ = try await update.check(); XCTFail() } catch ProductUpdate.Failure.development {}
    }

    func testAssetRedirectsMustStayOnGitHubAssetHost() throws {
        XCTAssertTrue(UpdateRedirects.allows(try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com/attachment?sig=test"))))
        for url in ["http://release-assets.githubusercontent.com/a", "https://release-assets.githubusercontent.com.example.org/",
                    "https://release-assets.githubusercontent.com:81/", "https://user@release-assets.githubusercontent.com/",
                    "https://github.com/userydev/yusage"] {
            XCTAssertFalse(UpdateRedirects.allows(try XCTUnwrap(URL(string: url))))
        }
    }
}
