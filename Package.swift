// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AllConverter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AllConverter",
            path: "Sources/AllConverter",
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]
        ),
        .testTarget(
            name: "AllConverterTests",
            dependencies: ["AllConverter"],
            path: "Tests/AllConverterTests",
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]
        )
    ]
)
