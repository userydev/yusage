// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YUsage",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "YUsage", targets: ["YUsage"])],
    targets: [
        .target(name: "YUsageCore"),
        .executableTarget(name: "YUsage", dependencies: ["YUsageCore"], resources: [.copy("AgentMarks")]),
        .testTarget(name: "YUsageCoreTests", dependencies: ["YUsageCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "YUsageMenuTests", dependencies: ["YUsage", "YUsageCore"])
    ]
)
