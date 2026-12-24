// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hrana",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CMultitouch"),
        .target(name: "HranaCore"),
        .executableTarget(name: "Hrana", dependencies: ["CMultitouch", "HranaCore"]),
        .testTarget(name: "HranaCoreTests", dependencies: ["HranaCore"]),
    ],
    swiftLanguageModes: [.v5]
)
