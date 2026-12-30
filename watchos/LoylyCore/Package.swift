// swift-tools-version: 5.9
import PackageDescription

// Pure session logic for Löyly, shared by the watch app and unit tests.
// Foundation only: no HealthKit, no SwiftUI, so `swift test` works on a Mac
// without a watch or simulator.
let package = Package(
    name: "LoylyCore",
    platforms: [
        .iOS(.v17),
        .watchOS(.v10),
        .macOS(.v14)
    ],
    products: [
        .library(name: "LoylyCore", targets: ["LoylyCore"])
    ],
    targets: [
        .target(name: "LoylyCore"),
        .testTarget(name: "LoylyCoreTests", dependencies: ["LoylyCore"])
    ]
)
