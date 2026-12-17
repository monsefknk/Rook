// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Rook",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "rook", targets: ["rook"])],
    targets: [
        .target(name: "RookKit"),
        .executableTarget(name: "rook", dependencies: ["RookKit"]),
        .testTarget(name: "RookKitTests", dependencies: ["RookKit"]),
    ]
)
