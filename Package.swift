// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Glass",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Glass",
            path: "Sources/BrainDumpApp"
        )
    ]
)
