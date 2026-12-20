// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SideScroll",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [.library(name: "SideScroll", targets: ["SideScroll"])],
    targets: [
        .target(name: "SideScroll"),
        .testTarget(name: "SideScrollTests", dependencies: ["SideScroll"])
    ]
)
