// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "XM5Control",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "XM5Control", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "XM5ControlTests", dependencies: ["XM5Control"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
