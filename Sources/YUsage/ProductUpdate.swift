import CoreServices
import CryptoKit
import Foundation

/// A foreground, user-initiated check. No connection to quota providers or the static guide.
struct ProductUpdate: Sendable {
    static let installedVersion: String? = {
        // SwiftPM and XCTest can provide a host application version unrelated to YUsage.
        guard Bundle.main.bundleURL.pathExtension == "app",
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              parts(version) != nil else { return nil }
        return version
    }()
    static let latestPage = URL(string: "https://github.com/userydev/yusage/releases/latest")!
    static let endpoint = URL(string: "https://api.github.com/repos/userydev/yusage/releases/latest")!

    enum Failure: Error {
        case offline, development, unavailable, rateLimited, invalidRelease, integrity, save
    }

    struct Release: Equatable, Sendable {
        let version: String
        let size: Int
        let checksum: String
        fileprivate init(version: String, size: Int, checksum: String) {
            self.version = version
            self.size = size
            self.checksum = checksum
        }
        var name: String { "YUsage-v\(version)-macOS.dmg" }
        var page: URL { URL(string: "https://github.com/userydev/yusage/releases/tag/v\(version)")! }
        var url: URL { URL(string: "https://github.com/userydev/yusage/releases/download/v\(version)/\(name)")! }
    }

    struct Download: Equatable, Sendable {
        let file: URL
        let release: Release
        fileprivate init(file: URL, release: Release) {
            self.file = file
            self.release = release
        }

        func discard() {
            try? FileManager.default.removeItem(at: file)
            // Never delete other files that may have been put in the directory.
            _ = rmdir(file.deletingLastPathComponent().path)
        }
    }

    private struct Metadata: Decodable {
        struct Asset: Decodable {
            let name, browser_download_url, state: String
            let size: Int
            let digest: String?
        }
        let tag_name, html_url: String
        let draft, prerelease: Bool
        let assets: [Asset]
    }

    typealias Progress = @Sendable (Double) async -> Void
    typealias Fetch = @Sendable (URL, Int, Progress?) async throws -> Data
    let offline: Bool
    var current: String? = installedVersion
    var fetch: Fetch = request

    /// The packaging script and release tags use exactly three non-negative decimal components.
    private static func parts(_ value: String) -> [Int]? {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        let numbers = fields.compactMap { field -> Int? in
            guard let number = Int(field), number >= 0, String(number) == field else { return nil }
            return number
        }
        return numbers.count == 3 ? numbers : nil
    }

    func check() async throws -> Release? {
        guard !offline else { throw Failure.offline }
        guard let current, let installed = Self.parts(current) else { throw Failure.development }
        let data = try await fetch(Self.endpoint, 1_000_000, nil)
        try Task.checkCancellation()
        guard let info = try? JSONDecoder().decode(Metadata.self, from: data),
              !info.draft, !info.prerelease, info.tag_name.hasPrefix("v") else { throw Failure.invalidRelease }
        let version = String(info.tag_name.dropFirst())
        guard let latest = Self.parts(version),
              info.html_url == "https://github.com/userydev/yusage/releases/tag/v\(version)" else {
            throw Failure.invalidRelease
        }
        guard installed.lexicographicallyPrecedes(latest) else { return nil }
        let assets = info.assets.filter { $0.name == "YUsage-v\(version)-macOS.dmg" }
        guard assets.count == 1, let image = assets.first, image.state == "uploaded",
              (1...64 * 1024 * 1024).contains(image.size),
              let digest = image.digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71,
              digest.dropFirst(7).utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw Failure.invalidRelease
        }
        let release = Release(version: version, size: image.size, checksum: String(digest.dropFirst(7)))
        guard image.browser_download_url == release.url.absoluteString else { throw Failure.invalidRelease }
        return release
    }

    /// Keep the DMG in its own private temporary directory. Opening it is a separate user action.
    func download(_ release: Release, progress: Progress? = nil) async throws -> Download {
        guard !offline else { throw Failure.offline }
        let data = try await fetch(release.url, release.size, progress)
        try Task.checkCancellation()
        guard data.count == release.size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == release.checksum else {
            throw Failure.integrity
        }

        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "YUsage-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { throw Failure.save }
        var file = directory.appending(path: release.name)
        do {
            try data.write(to: file, options: .withoutOverwriting)
            var values = URLResourceValues()
            values.quarantineProperties = [
                kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
                kLSQuarantineDataURLKey as String: release.url,
                kLSQuarantineOriginURLKey as String: release.page
            ]
            try file.setResourceValues(values)
            guard try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.quarantinePropertiesKey])
                .quarantineProperties != nil else { throw Failure.save }
            try Task.checkCancellation()
            return Download(file: file, release: release)
        } catch {
            try? files.removeItem(at: directory)
            try Task.checkCancellation()
            throw Failure.save
        }
    }

    static func request(_ url: URL, limit: Int, progress: Progress?) async throws -> Data {
        let metadata = url == endpoint
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = metadata ? 15 : 180
        let session = URLSession(configuration: config, delegate: UpdateRedirects(asset: !metadata), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: metadata ? 12 : 30)
        request.setValue("YUsage-Update", forHTTPHeaderField: "User-Agent")
        if metadata { request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, let finalURL = http.url,
              finalURL == url || (!metadata && UpdateRedirects.allows(finalURL)) else { throw Failure.invalidRelease }
        if [403, 429].contains(http.statusCode) { throw Failure.rateLimited }
        guard http.statusCode == 200 else { throw Failure.unavailable }
        guard http.expectedContentLength <= limit else { throw Failure.integrity }

        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.integrity }
            data.append(byte)
            if data.count.isMultiple(of: 65_536) {
                try Task.checkCancellation()
                await progress?(Double(data.count) / Double(limit))
            }
        }
        return data
    }
}

/// GitHub serves release attachments from a signed URL on its asset host.
final class UpdateRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let asset: Bool
    init(asset: Bool) { self.asset = asset }

    static func allows(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "release-assets.githubusercontent.com"
            && url.port == nil && url.user == nil && url.password == nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard asset, let url = request.url, Self.allows(url) else { completionHandler(nil); return }
        completionHandler(request)
    }
}
