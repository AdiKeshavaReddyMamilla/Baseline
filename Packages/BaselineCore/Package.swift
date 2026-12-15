// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "BaselineCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "BaselineCore", targets: ["BaselineCore"])
    ],
    targets: [
        .target(name: "BaselineCore"),
        .testTarget(name: "BaselineCoreTests", dependencies: ["BaselineCore"])
    ]
)
