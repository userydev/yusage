// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YUsage",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "YUsage", targets: ["YUsage"])],
    dependencies: [.package(url: "https://github.com/facebook/zstd.git", exact: "1.6.0")],
    targets: [
        .target(name: "ZstdDecoder", dependencies: [.product(name: "libzstd", package: "zstd")]),
        .target(name: "YUsageCore", dependencies: ["ZstdDecoder"]),
        .executableTarget(name: "YUsage", dependencies: ["YUsageCore"],
                          resources: [.copy("AgentMarks"), .copy("GuideIcons"), .process("Localization")]),
        .testTarget(name: "YUsageCoreTests", dependencies: ["YUsageCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "YUsageMenuTests", dependencies: ["YUsage", "YUsageCore"])
    ]
)
