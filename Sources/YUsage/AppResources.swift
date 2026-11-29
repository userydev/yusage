import Foundation

enum AppResources {
    private final class Token {}

    /// The SwiftPM resource bundle, looked up without `Bundle.module` (which calls `fatalError` when the bundle
    /// is not at the build-time path). Covers the packaged `.app` (`Contents/Resources`), `swift run` (next to the
    /// executable) and `swift test` (next to the `.xctest` bundle that hosts this code).
    static let bundle: Bundle? = {
        let host = Bundle(for: Token.self).bundleURL
        return find(in: [Bundle.main.resourceURL, Bundle.main.bundleURL, host, host.deletingLastPathComponent()])
    }()

    static func find(resourceURL: URL?, bundleURL: URL) -> Bundle? {
        find(in: [resourceURL, bundleURL])
    }

    static func find(in directories: [URL?]) -> Bundle? {
        for directory in directories.compactMap({ $0 }) {
            if let bundle = Bundle(url: directory.appendingPathComponent("YUsage_YUsage.bundle", isDirectory: true)) {
                return bundle
            }
        }
        return nil
    }
}
