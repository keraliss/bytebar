// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Bytebar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Bytebar", path: "Sources/Bytebar")
    ]
)
