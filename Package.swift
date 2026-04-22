// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OpenFlowCast",
    products: [
        .library(name: "OpenFlowCastCore", targets: ["OpenFlowCastCore"]),
        .executable(name: "OpenFlowCastApp", targets: ["OpenFlowCastApp"])
    ],
    targets: [
        .target(name: "OpenFlowCastCore"),
        .executableTarget(name: "OpenFlowCastApp", dependencies: ["OpenFlowCastCore"]),
        .testTarget(name: "OpenFlowCastCoreTests", dependencies: ["OpenFlowCastCore"])
    ]
)
