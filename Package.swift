// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OpenFlowCast",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "OpenFlowCast", targets: ["OpenFlowCast"])
    ],
    targets: [
        .executableTarget(
            name: "OpenFlowCast",
            path: "OpenFlowCast",
            exclude: ["Docs"],
            resources: [
                .process("Resources")
            ]
        )
    ]
)
