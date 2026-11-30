// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SkiWatch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SkiWatch", path: "Sources/SkiWatch")
    ]
)
