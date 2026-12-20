// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SinnohStudio",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SinnohStudio", path: "Sources")
    ]
)
