// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CozySceneStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CozySceneCore",
            targets: ["CozySceneCore"]
        ),
        .executable(
            name: "CozySceneStudio",
            targets: ["CozySceneStudio"]
        )
    ],
    targets: [
        .target(
            name: "CozySceneCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "CozySceneStudio",
            dependencies: ["CozySceneCore"]
        ),
        .testTarget(
            name: "CozySceneCoreTests",
            dependencies: ["CozySceneCore"]
        )
    ]
)
