import Foundation

enum AppResources {
    private final class Token {}

    /// The SwiftPM resource bundle, looked up without `Bundle.module` (which calls `fatalError` when the bundle
    /// is not at the build-time path). Covers the packaged `.app` (`Contents/Resources`), `swift run` (next to the
    /// executable) and `swift test` (next to the `.xctest` bundle that hosts this code).
    static let bundle = find(resourceURL: Bundle.main.resourceURL, bundleURL: Bundle.main.bundleURL,
                             hostURL: Bundle(for: Token.self).bundleURL)

    static func find(resourceURL: URL?, bundleURL: URL, hostURL: URL? = nil) -> Bundle? {
        let directories = [resourceURL, bundleURL, hostURL, hostURL?.deletingLastPathComponent()]
        for directory in directories.compactMap({ $0 }) {
            if let bundle = Bundle(url: directory.appendingPathComponent("YUsage_YUsage.bundle", isDirectory: true)) {
                return bundle
            }
        }
        return nil
    }
}
