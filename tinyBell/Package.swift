// swift-tools-version:5.5
import PackageDescription
let package = Package(name: "tinyBell", platforms: [.macOS(.v10_15)],
    products: [.library(name: "TinyBellCore", targets: ["TinyBellCore"])],
    targets: [.target(name: "TinyBellCore"), .testTarget(name: "TinyBellCoreTests", dependencies: ["TinyBellCore"])])
