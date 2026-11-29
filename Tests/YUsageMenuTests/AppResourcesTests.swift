import Foundation
import XCTest
@testable import YUsage

final class AppResourcesTests: XCTestCase {
    func testPackagedAppPrefersContentsResources() throws {
        let root = try temporaryDirectory()
        let app = root.appendingPathComponent("YUsage.app", isDirectory: true)
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        let expected = try makeResourceBundle(in: resources)
        _ = try makeResourceBundle(in: app)

        let found = AppResources.find(resourceURL: resources, bundleURL: app, hostURL: app)
        XCTAssertEqual(found?.bundleURL.resolvingSymlinksInPath().path, expected.resolvingSymlinksInPath().path)
    }

    func testSwiftPMFindsResourcesBesideExecutable() throws {
        let build = try temporaryDirectory()
        let expected = try makeResourceBundle(in: build)

        let found = AppResources.find(resourceURL: nil, bundleURL: build, hostURL: nil)
        XCTAssertEqual(found?.bundleURL.resolvingSymlinksInPath().path, expected.resolvingSymlinksInPath().path)
    }

    func testXCTestFindsResourcesBesideTestBundle() throws {
        let root = try temporaryDirectory()
        let runner = root.appendingPathComponent("tools", isDirectory: true)
        let build = root.appendingPathComponent("debug", isDirectory: true)
        let tests = build.appendingPathComponent("YUsageMenuTests.xctest", isDirectory: true)
        try FileManager.default.createDirectory(at: tests, withIntermediateDirectories: true)
        let expected = try makeResourceBundle(in: build)

        let found = AppResources.find(resourceURL: runner, bundleURL: runner, hostURL: tests)
        XCTAssertEqual(found?.bundleURL.resolvingSymlinksInPath().path, expected.resolvingSymlinksInPath().path)
    }

    func testMissingResourceBundleReturnsNil() throws {
        let root = try temporaryDirectory()
        let app = root.appendingPathComponent("YUsage.app", isDirectory: true)
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        XCTAssertNil(AppResources.find(resourceURL: resources, bundleURL: app, hostURL: app))
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func makeResourceBundle(in directory: URL) throws -> URL {
        let bundle = directory.appendingPathComponent("YUsage_YUsage.bundle", isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("Resources", isDirectory: true),
                                                withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "test.yusage." + UUID().uuidString, "CFBundlePackageType": "BNDL"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return bundle
    }
}
