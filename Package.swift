// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rook",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "RookKit"),
        .testTarget(name: "RookKitTests", dependencies: ["RookKit"]),
    ]
)
