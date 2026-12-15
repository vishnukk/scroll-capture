// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ScrollCapture",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "ScrollCapture", targets: ["ScrollCapture"])],
    targets: [
        .target(name: "ScrollStitch"),
        .executableTarget(name: "ScrollCapture", dependencies: ["ScrollStitch"]),
        .executableTarget(name: "StitchChecks", dependencies: ["ScrollStitch"], path: "Checks")
    ]
)
